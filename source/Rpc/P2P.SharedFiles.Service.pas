unit P2P.SharedFiles.Service;

interface

uses
  System.SysUtils, P2P.SharedFiles.Intf;

type
  TSharedDownload = record
    PeerId, ShareId, Name, TransferId, Folder: string;
    RpcProof: UInt64;
    UpdateDigest: string;
  end;

  TQueueSharedDownload = reference to function(const ARequest: TSharedDownload): Boolean;

  TSharedFilesService = class(TInterfacedObject, ISharedFilesService)
  private
    FShares: TLocalShares;
    FPeerId: string;
    FRpcProof: UInt64;
    FUpdateFriend: Boolean;
    FVersion: string;
    FAccess: TShareAccess;
    FQueue: TQueueSharedDownload;
  public
    constructor Create(const AShares: TLocalShares; const APeerId: string;
      ARpcProof: UInt64; const AAccess: TShareAccess; AUpdateFriend: Boolean;
      const AQueue: TQueueSharedDownload; const AVersion: string = '');
    class function FindAllowed(const AShares: TLocalShares; const AShareId: string;
      const AAccess: TShareAccess; out AShare: TLocalShare): Boolean; static;
    function GetLatestVersion: string;
    function RequestUpdate(const ADigest, ATransferId: string): Boolean;
    function SharedFolders(AOffset: Integer): TSharedEntries;
    function SharedFiles(const AShareId: string; AOffset: Integer;
      out AEntries: TSharedEntries): Boolean;
    function RequestSharedFile(const AShareId, AName, ATransferId: string): Boolean;
  end;

implementation

uses
  System.Generics.Collections, System.Generics.Defaults, Winapi.Windows,
  P2P.Json, P2P.SharedFilePath, Netel.Update;

{作用：创建本次 RPC 专用服务。使用位置：RPC 池工厂。
 实现方法：保存只读快照、会话来源和下载队列入口。写入时间：2026-12-01 10:00。}
constructor TSharedFilesService.Create(const AShares: TLocalShares; const APeerId: string;
  ARpcProof: UInt64; const AAccess: TShareAccess; AUpdateFriend: Boolean;
      const AQueue: TQueueSharedDownload; const AVersion: string = '');
begin
  inherited Create;
  FShares := AShares;
  FPeerId := APeerId;
  FRpcProof := ARpcProof;
  FUpdateFriend := AUpdateFriend;
  FQueue := AQueue;
  FVersion := AVersion;
  FAccess := AAccess;
end;

{作用：定位来访者可访问的目录。使用位置：列表、下载和续传。
 实现方法：仅接受公开、有效好友账号及其授权组交集。写入时间：2026-12-30 01:25。}
class function TSharedFilesService.FindAllowed(const AShares: TLocalShares;
  const AShareId: string; const AAccess: TShareAccess; out AShare: TLocalShare): Boolean;
var
  AItem: TLocalShare;
  AAllowed, AGroup: string;
begin
  Result := False;
  for AItem in AShares do
  begin
    if not SameText(AItem.Id, AShareId) then
      Continue;
    AShare := AItem;
    case AItem.Scope of
      ssPublic: Exit(True);
      ssFriends: Exit(AAccess.FriendAccount);
      ssAccessGroups:
        if AAccess.FriendAccount then
          for AAllowed in AItem.GroupIds do
            for AGroup in AAccess.Groups do
              if AGroup = AAllowed then
                Exit(True);
    end;
    Exit;
  end;
end;

{作用：列出授权共享。使用位置：远端共享浏览。
 实现方法：按配置顺序分页，仅返回显示信息。写入时间：2026-12-01 10:00。}
function TSharedFilesService.SharedFolders(AOffset: Integer): TSharedEntries;
var
  AItem, AShare: TLocalShare;
  AEntry: TSharedEntry;
begin
  Result := nil;
  if AOffset < 0 then
    Exit;
  for AItem in FShares do
    if FindAllowed([AItem], AItem.Id, FAccess, AShare) then
    begin
      if AOffset > 0 then
      begin
        Dec(AOffset);
        Continue;
      end;
      AEntry := Default(TSharedEntry);
      AEntry.Id := AShare.Id;
      AEntry.Name := AShare.Name;
      Result := Result + [AEntry];
      if Length(Result) = SharedPageSize then
        Exit;
    end;
end;

{作用：列出一个共享的直属文件。使用位置：远端打开共享或翻页。
 实现方法：校验许可，固定目录安全枚举，按名称排序后取页。
 写入时间：2026-12-01 10:00。}
function TSharedFilesService.SharedFiles(const AShareId: string; AOffset: Integer;
  out AEntries: TSharedEntries): Boolean;
var
  AShare: TLocalShare;
  AGuard: TSharedFilePath;
  AFiles: TList<TSharedEntry>;
  AFound: TSearchRec;
  AEntry: TSharedEntry;
  AIndex: Integer;
begin
  AEntries := nil;
  Result := False;
  if (AOffset < 0) or not FindAllowed(FShares, AShareId, FAccess, AShare) then
    Exit;
  try
    AGuard := TSharedFilePath.Create(AShare.Folder);
    try
      AFiles := TList<TSharedEntry>.Create;
      try
        if FindFirst(IncludeTrailingPathDelimiter(AShare.Folder) + '*', faAnyFile, AFound) = 0 then
        try
          repeat
            if ((AFound.Attr and (faDirectory or FILE_ATTRIBUTE_REPARSE_POINT)) = 0) and
              TSharedFilePath.ValidName(AFound.Name) then
            begin
              AEntry := Default(TSharedEntry);
              AEntry.Name := AFound.Name;
              AEntry.Size := AFound.Size;
              AFiles.Add(AEntry);
            end;
          until FindNext(AFound) <> 0;
        finally
          System.SysUtils.FindClose(AFound);
        end;
        AFiles.Sort(TComparer<TSharedEntry>.Construct(
          {作用：按文件名排序。使用位置：共享文件分页。
           实现方法：名称不区分大小写比较。写入时间：2026-12-01 10:00。}
          function(const ALeft, ARight: TSharedEntry): Integer
          begin
            Result := CompareText(ALeft.Name, ARight.Name);
            if Result = 0 then
              Result := CompareStr(ALeft.Name, ARight.Name);
          end));
        for AIndex := AOffset to AFiles.Count - 1 do
        begin
          AEntries := AEntries + [AFiles[AIndex]];
          if Length(AEntries) = SharedPageSize then
            Break;
        end;
      finally
        AFiles.Free;
      end;
    finally
      AGuard.Free;
    end;
    Result := True;
  except
    on E: EOSError do
      Result := False;
    on E: EInOutError do
      Result := False;
    on E: EArgumentException do
      Result := False;
  end;
end;

{作用：申请发送授权文件。使用位置：对端下载 RPC。
 实现方法：校验身份、文件名和实际路径，将受理交给通讯所有者。
 写入时间：2026-12-01 10:00。}
function TSharedFilesService.RequestSharedFile(const AShareId, AName,
  ATransferId: string): Boolean;
var
  AShare: TLocalShare;
  ARequest: TSharedDownload;
  AGuard: TSharedFilePath;
begin
  Result := False;
  if not ValidId(ATransferId) or not TSharedFilePath.ValidName(AName) or
    not FindAllowed(FShares, AShareId, FAccess, AShare) then
    Exit;
  try
    AGuard := TSharedFilePath.Create(AShare.Folder, AName);
    AGuard.Free;
  except
    on E: EOSError do
      Exit;
    on E: EInOutError do
      Exit;
    on E: EArgumentException do
      Exit;
  end;
  ARequest.PeerId := FPeerId;
  ARequest.RpcProof := FRpcProof;
  ARequest.ShareId := AShare.Id;
  ARequest.Folder := AShare.Folder;
  ARequest.Name := AName;
  ARequest.TransferId := GUIDToString(StringToGUID(ATransferId));
  Result := FQueue(ARequest);
end;

{作用：报告运行版本和可转发清单。使用位置：共享 RPC。实现方法：仅对已认证好友返回。写入时间：2026-12-24 17:38。}
function TSharedFilesService.GetLatestVersion: string;
var
  APackage: TUpdatePackage;
  ATicket: string;
begin
  Result := '';
  if not FUpdateFriend or (FRpcProof = 0) or (FVersion = '') then
    Exit;
  Result := FVersion + ';' + IntToStr(NETEL_BUILD_NUMBER) + ';';
  ATicket := CachedTicket;
  if ATicket = '' then
    Exit;
  APackage := TUpdatePackage.Parse(ATicket, 0);
  if FileExists(UpdateFolder(APackage.Digest) + UpdateFile) then
    Result := Result + ATicket;
end;

{作用：受理升级下载。使用位置：共享 RPC。实现方法：固定包摘要和传输标识，发送前再次授权。写入时间：2026-12-24 17:38。}
function TSharedFilesService.RequestUpdate(const ADigest, ATransferId: string): Boolean;
var
  ARequest: TSharedDownload;
  APackage: TUpdatePackage;
begin
  Result := False;
  if not FUpdateFriend or (FRpcProof = 0) or not ValidId(ATransferId) or (FVersion = '') then
    Exit;
  APackage := TUpdatePackage.Parse(CachedTicket, 0);
  if APackage.Digest <> ADigest then
    Exit;
  ARequest.PeerId := FPeerId;
  ARequest.RpcProof := FRpcProof;
  ARequest.TransferId := GUIDToString(StringToGUID(ATransferId));
  ARequest.UpdateDigest := ADigest;
  Result := FQueue(ARequest);
end;

end.
