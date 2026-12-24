unit Netel.UpdateClient;

interface

uses
  System.SysUtils, System.Classes, Netel.Update, P2P.FileTransfers, P2P.Rpc.Channel;

type
  TUpdateDone = reference to procedure(const APackage: TUpdatePackage; const AMessage: string);
  TUpdateProof = function(const APeer: string): UInt64 of object;
  TUpdateSource = record
    Peer: string;
    Proof: UInt64;
    Package: TUpdatePackage;
  end;

  TUpdateClient = class
  private
    FChannel: TP2PRpcChannel;
    FFiles: TFileTransfers;
    FProof: TUpdateProof;
    FPeers: TArray<string>;
    FDone: TUpdateDone;
    FThread: TThread;
    FActive, FReady: TUpdateSource;
    FChoices: TArray<TUpdateSource>;
    FIndex: Integer;
    FId, FFolder, FError, FReply: string;
    FNext, FDeadline: UInt64;
    FLastBytes: Int64;
    FStage: (usQuery, usRequest, usReceive, usVerify);
    function Exchange(const ARequest: string): string;
    procedure Execute;
    procedure StartJob;
    procedure Next;
    procedure Finish(const AMessage: string);
    procedure Advance;
  public
    constructor Create(AChannel: TP2PRpcChannel; AFiles: TFileTransfers; AProof: TUpdateProof);
    destructor Destroy; override;
    procedure Check(const APeers: TArray<string>; const ADone: TUpdateDone);
    procedure Pump;
    function Authorized(const ADigest: string): Boolean;
  end;

implementation

uses
  Winapi.Windows, P2P.Rpc.Client, P2P.SharedFiles.Intf, P2P.FileTransfers.Intf;

{作用：接入通讯所有者。使用位置：首次检查。实现方法：借用已有通道与文件服务。写入时间：2026-12-24 17:41。}
constructor TUpdateClient.Create(AChannel: TP2PRpcChannel; AFiles: TFileTransfers; AProof: TUpdateProof);
begin
  inherited Create;
  FChannel := AChannel;
  FFiles := AFiles;
  FProof := AProof;
end;

{作用：等待在途任务。使用位置：通讯退出。实现方法：通道停止后回收线程。写入时间：2026-12-24 17:41。}
destructor TUpdateClient.Destroy;
begin
  FThread.Free;
  inherited;
end;

{作用：验证安装来源。使用位置：安装交接前。实现方法：要求当前认证会话与下载一致。写入时间：2026-12-24 17:41。}
function TUpdateClient.Authorized(const ADigest: string): Boolean;
begin
  Result := (ADigest <> '') and (FReady.Package.Digest = ADigest) and
    (FReady.Proof <> 0) and (FProof(FReady.Peer) = FReady.Proof);
end;

{作用：开始查询。使用位置：托盘命令。实现方法：保留有序好友列表及结果回调。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.Check(const APeers: TArray<string>; const ADone: TUpdateDone);
begin
  if Assigned(FDone) then
    raise EInvalidOpException.Create('更新检查正在进行');
  FPeers := APeers;
  FChoices := nil;
  FIndex := 0;
  FNext := 0;
  FStage := usQuery;
  FId := '';
  FError := '';
  FReply := '';
  FDone := ADone;
end;

{作用：发送受限 RPC。使用位置：后台代理。实现方法：绑定已验证会话代次。写入时间：2026-12-24 17:41。}
function TUpdateClient.Exchange(const ARequest: string): string;
begin
  Result := FChannel.ExchangeWith(FActive.Peer, ARequest, 5000, FActive.Proof);
end;

{作用：执行阻塞操作。使用位置：独立线程。实现方法：RPC 与校验结果在线程结束后读取。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.Execute;
var
  AClient: TP2PRpcClient;
  AProxy: ISharedFilesService;
  AFields: TArray<string>;
begin
  try
    if FStage = usVerify then
    begin
      try
        FActive.Package.Cache(FFolder);
      except
        on E: EReadError do
        begin
          if (FId = '') and FileExists(FFolder + UpdateFile) then
            RenameFile(FFolder + UpdateFile, FFolder + TGUID.NewGuid.ToString + '.bad');
          raise;
        end;
      end;
      Exit;
    end;
    AClient := TP2PRpcClient.Create(Exchange);
    try
      AProxy := AClient.CreateProxy<ISharedFilesService>;
      if FStage = usQuery then
      begin
        AFields := AProxy.GetLatestVersion.Split([';']);
        if Length(AFields) <> 3 then
          raise EConvertError.Create('好友未提供版本信息');
        FReply := '未找到更高版本的正式包';
        if AFields[2] <> '' then
          FActive.Package := TUpdatePackage.Parse(AFields[2], 0)
        else if StrToIntDef(AFields[1], 0) > NETEL_BUILD_NUMBER then
          FReply := '好友运行 ' + AFields[0] + '，但没有可转发的正式包';
      end
      else if not AProxy.RequestUpdate(FActive.Package.Digest, FId) then
        FError := '好友拒绝下载或版本已改变';
    finally
      AProxy := nil;
      AClient.Free;
    end;
  except
    on E: Exception do
      FError := E.Message;
  end;
end;

{作用：派发工作。使用位置：状态推进。实现方法：同一时刻只运行一项后台工作。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.StartJob;
begin
  FError := '';
  FThread := TThread.CreateAnonymousThread(Execute);
  FThread.FreeOnTerminate := False;
  FThread.Start;
end;

{作用：选择来源。使用位置：查询或失败切换。实现方法：优先首选好友，再选最高有效构建。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.Next;
var
  I, ABest: Integer;
begin
  if FId <> '' then
  begin
    FFiles.CancelDownload(FId);
    FFiles.DeleteTask(FId);
    FId := '';
  end;
  while FIndex < Length(FPeers) do
  begin
    FActive := Default(TUpdateSource);
    FActive.Peer := FPeers[FIndex];
    Inc(FIndex);
    FActive.Proof := FProof(FActive.Peer);
    if FActive.Proof = 0 then
      Continue;
    FStage := usQuery;
    StartJob;
    Exit;
  end;
  ABest := -1;
  for I := 0 to High(FChoices) do
    if (FChoices[I].Package.Build > NETEL_BUILD_NUMBER) and
      ((ABest < 0) or (FChoices[I].Package.Build > FChoices[ABest].Package.Build)) and
      (FProof(FChoices[I].Peer) = FChoices[I].Proof) then
      ABest := I;
  if ABest < 0 then
  begin
    if FError <> '' then
      Finish('检查或下载失败：' + FError)
    else if FReply <> '' then
      Finish(FReply)
    else
      Finish('当前没有可用的已认证在线好友');
    Exit;
  end;
  FActive := FChoices[ABest];
  Delete(FChoices, ABest, 1);
  FFolder := UpdateFolder(FActive.Package.Digest);
  if FileExists(FFolder + UpdateFile) then
    FStage := usVerify
  else
  begin
    FStage := usRequest;
    FId := TGUID.NewGuid.ToString;
    FFolder := UpdateRoot + FId + '\';
    ForceDirectories(FFolder);
    FFiles.ExpectDownload(FActive.Peer, UpdateFile, FFolder + UpdateFile, FId,
      FActive.Package.Digest, FActive.Package.Size);
  end;
  StartJob;
end;

{作用：交付结果。使用位置：完成或终止。实现方法：清空回调后通知界面。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.Finish(const AMessage: string);
var
  ADone: TUpdateDone;
begin
  ADone := FDone;
  FDone := nil;
  if AMessage = '' then
  begin
    FReady := FActive;
    ADone(FReady.Package, '');
  end
  else
    ADone(Default(TUpdatePackage), AMessage);
end;

{作用：推进下载。使用位置：通讯线程。实现方法：按阶段校验来源与文件任务。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.Advance;
var
  ATask: TFileTaskSnapshot;
begin
  if Assigned(FThread) then
  begin
    if not FThread.Finished then
      Exit;
    FreeAndNil(FThread);
  end
  else if FStage = usQuery then
  begin
    Next;
    Exit;
  end;
  if FProof(FActive.Peer) <> FActive.Proof then
    FError := '好友认证已失效';
  if FError <> '' then
  begin
    Next;
    Exit;
  end;
  case FStage of
    usQuery:
      begin
        if FActive.Package.Build > NETEL_BUILD_NUMBER then
          FChoices := FChoices + [FActive];
        Next;
      end;
    usRequest:
      begin
        FDeadline := GetTickCount64 + 60000;
        FLastBytes := -1;
        FStage := usReceive;
      end;
    usReceive:
      begin
        for ATask in FFiles.Snapshot do
          if ATask.Id = FId then
          begin
            if ATask.Status = ftsComplete then
            begin
              FStage := usVerify;
              StartJob;
              Exit;
            end;
            if not (ATask.Status in [ftsError, ftsDeclined]) then
            begin
              if ATask.SavedBytes > FLastBytes then
              begin
                FLastBytes := ATask.SavedBytes;
                FDeadline := GetTickCount64 + 60000;
              end;
              Break;
            end;
            FError := '下载失败 ' + ATask.ErrorText;
            Next;
            Exit;
          end;
        if GetTickCount64 > FDeadline then
        begin
          FError := '等待文件超时';
          Next;
        end;
      end;
    usVerify:
      begin
        FActive.Package.Announce;
        if FId <> '' then
          FFiles.DeleteTask(FId);
        FId := '';
        Finish('');
      end;
  end;
end;

{作用：限制检查频率。使用位置：通讯循环。实现方法：隔离更新错误并释放等待项。写入时间：2026-12-24 17:41。}
procedure TUpdateClient.Pump;
begin
  if not Assigned(FDone) or (GetTickCount64 < FNext) then
    Exit;
  FNext := GetTickCount64 + 200;
  try
    Advance;
  except
    on E: Exception do
    begin
      if FId <> '' then
      begin
        FFiles.CancelDownload(FId);
        FFiles.DeleteTask(FId);
      end;
      if Assigned(FDone) then
        Finish(E.Message);
    end;
  end;
end;

end.
