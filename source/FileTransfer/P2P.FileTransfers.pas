unit P2P.FileTransfers;

interface

uses
  System.SysUtils, System.SyncObjs, System.Generics.Collections, P2P.Comm.Intf, P2P.Connection.Intf,
  P2P.Session.Intf, P2P.FileTransfers.Intf, P2P.FileTransferService, P2P.FileProtocol,
  P2P.FileIo, P2P.StableAnomalies, P2P.FirebirdStore;

type
  TFileInviteTrace = procedure(const ALine: string) of object;
  TFileRemovalState = (frsPending, frsArchived);

  TExpectedDownload = record
    PeerId, Name, Path, Digest: string;
    ExpectedSize: Int64;
    Expires: UInt64;
  end;

  TFileRemovalLookup = record
    Admission: TFileSessionAdmission;
    Expires: UInt64;
  end;

  TFileRemovalIo = class(TFileIo)
  private
    FIndex: TFileRemovalIndex;
    function GetStopping: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwnerWake: TEvent; AIndex: TFileRemovalIndex);
    destructor Destroy; override;
    property Index: TFileRemovalIndex read FIndex;
    property Stopping: Boolean read GetStopping;
  end;

  TGroupFileReady = function(const APeer, AId, AFolder, AName: string): Boolean of object;

  TFileTask = class
  public
    View: TFileTaskSnapshot;
    ShareFolder, GroupShareId: string;
    NextGroupCheck: UInt64;
    GroupPaused: Boolean;
    Offer: TFileOfferHeader;
    Service: TFileTransferService;
    ServiceRef: IFileSessionReceiver;
    RateAt, AverageStartedAt, StartedTick: UInt64;
    RateBytes, AverageStartBytes: Int64;
    // 通讯线程持有初始化状态，取回完成结果后才允许调度或清理。
    DeclinePending, InitPending, Initializing, Restoring, IndexChecked: Boolean;
    Removing, RemovalQueued, RemovalMarked, RemovalCleaned, AllowOverwrite: Boolean;
    RetainedFiles: string;
    procedure UpdateTiming;
  end;

  TFileTransfers = class(TInterfacedObject, IFileSessionReceiver, IFileSessionAdmission,
    IFileSessionOpenFailure, IFileTransfers)
  private
    FTasks: TObjectDictionary<string, TFileTask>;
    FFolder: string;
    FExpected: TDictionary<string, TExpectedDownload>;
    FRemoved: TDictionary<string, TFileRemovalState>;
    // 连接恢复时载入一次，运行期间仅删除队列推进索引偏移。
    FRemovalIndexSize: Int64;
    FRemovalIndexError: string;
    FIndexed, FIndexReady, FRestoreQueued: Boolean;
    FLookups: TDictionary<string, TFileRemovalLookup>;
    FSendInitIo, FSendIo, FReceiveIo: TFileIo;
    FRemovalIo: TFileRemovalIo;
    FPin: ICommSender;
    FPool: ICommDataPool;
    FSessions: ISessionManager;
    FAnomalies: TStableAnomalies;
    FOnInviteTrace: TFileInviteTrace;
    FGroupFileReady: TGroupFileReady;
    FAllowSend, FReadyToSend: TFunc<string, string, Boolean>;
    FOnRemovalNotice: TFileRemovalNotice;
    procedure TraceInvite(const AEvent: string; ATask: TFileTask);
    procedure AddSend(const APeerId, APath, AId, AShareFolder: string; const AGroupShareId: string = '');
    function TaskIo(ATask: TFileTask): TFileIo;
    procedure StopIo;
    procedure SetAnomalies(AValue: TStableAnomalies);
    procedure Bind(ATask: TFileTask);
    procedure SaveTask(ATask: TFileTask);
    procedure RestoreTasks;
    procedure RestoreTaskPaths(const AMarkers, ATasks: TArray<string>);
    procedure QueueIndexedRestore;
    procedure ReportIndexFailure(const AError: string; ARestoring: Boolean);
    function LookupRemoval(const AId: string): TFileSessionAdmission;
    procedure InitializeTask(ATask: TFileTask);
    procedure UpdateAverageRate(ATask: TFileTask; ANow: UInt64);
    procedure MarkTaskRemoved(ATask: TFileTask);
    procedure QueueRemovalMarker(ATask: TFileTask);
    procedure WriteRemovalMarker(const ATask: TFileTaskSnapshot);
    procedure QueueRemovalArchive(ATask: TFileTask);
    procedure RemovalFailed(ATask: TFileTask; const AError: string);
    procedure RequireRemovalIndex;
    procedure LoadRemovalIndex;
    procedure FinalizeRemoval(const APath, AId: string; var AArchived: Boolean);
    procedure DeleteTaskMetadata(const AId: string);
    procedure RestoreRemoval(const APath, AId: string);
    procedure CleanTaskFiles(ATask: TFileTask; out AWarning, ARetained: string);
    procedure LogFileWarning(const APeerId, AWarning: string);
    procedure QueueTaskRelease(ATask: TFileTask);
  public
    constructor Create(const AFolder: string; AOwnerWake: TEvent; AIndex: TFileRemovalIndex = nil);
    destructor Destroy; override;
    procedure Attach(const APin: ICommSender; const APool: ICommDataPool;
      const ASessions: ISessionManager);
    function Pump: Boolean;
    property Anomalies: TStableAnomalies write SetAnomalies;
    property OnInviteTrace: TFileInviteTrace write FOnInviteTrace;
    function Snapshot: TArray<TFileTaskSnapshot>;
    procedure SendFile(const APeerId, APath: string);
    property GroupFileReady: TGroupFileReady write FGroupFileReady;
    property AllowSend: TFunc<string, string, Boolean> write FAllowSend;
    property ReadyToSend: TFunc<string, string, Boolean> write FReadyToSend;
    procedure SendWithId(const APeerId, APath, AId: string);
    procedure SendSharedFile(const APeerId, AFolder, AName, AId: string; const AGroupShareId: string = '');
    procedure ExpectDownload(const APeerId, AName, APath, AId: string;
      const ADigest: string = ''; ASize: Int64 = 0);
    procedure CancelDownload(const AId: string);
    procedure Accept(const AId, APath: string; AAllowOverwrite: Boolean = False);
    procedure Decline(const AId: string);
    procedure DeleteTask(const AId: string);
    procedure ClearFinishedTasks;
    procedure SetRemovalNotice(AHandler: TFileRemovalNotice);
    procedure FilePeerChanged(const APeer: TConnectionPeer);
    procedure FileSessionOpenFailed(const APeerId, ATransferId: string;
      AReason: TFileSessionOpenFailure);
    function TraceTag(const AData: ICommData; const ABytes: TBytes;
      AOffset, ACount: Integer): string;
    function OpenFileSession(const APeerId, ATransferId: string): Boolean;
    function CheckFileSession(const APeerId, ATransferId: string): TFileSessionAdmission;
    procedure Receive(const AData: ICommData);
  end;

implementation

uses
  System.IOUtils, System.Classes, System.JSON, System.NetEncoding, Winapi.Windows,
  P2P.Json, P2P.FileCheckpoint, P2P.SharedFilePath;

const
  REMOVAL_INDEX_NAME = 'removed.ids';
  FILE_LOOKUP_MAX = 512;
  FILE_LOOKUP_TTL_MS = 30000;
  REMOVAL_ID_LENGTH = 38;
  REMOVAL_RECORD_LENGTH = REMOVAL_ID_LENGTH + 1;

type
  TPartialIdentity = packed record
    Volume, IndexHigh, IndexLow: DWORD;
    Created: TFileTime;
  end;

{作用：检查清理文件是否存在。使用位置：删除断点文件。
 实现方法：仅将文件或目录不存在视为缺失。写入时间：2026-12-17 17:17。}
function CleanupFileExists(const APath: string): Boolean;
var
  AAttributes, AError: DWORD;
begin
  AAttributes := GetFileAttributes(PChar(APath));
  if AAttributes = INVALID_FILE_ATTRIBUTES then
  begin
    AError := GetLastError;
    if (AError = ERROR_FILE_NOT_FOUND) or (AError = ERROR_PATH_NOT_FOUND) then
      Exit(False);
    RaiseLastOSError(AError);
  end;
  if (AAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
    raise EInOutError.CreateFmt('Expected a transfer file at %s', [APath]);
  Result := True;
end;

{作用：取得当前分片的文件身份。使用位置：接收初始化和清理。
 实现方法：按卷序列号、文件编号和创建时间识别分片。写入时间：2026-12-17 17:17。}
function ReadPartialIdentity(const APath: string; out AIdentity: TPartialIdentity): Boolean;
var
  AHandle: THandle;
  AInfo: TByHandleFileInformation;
  AError: DWORD;
begin
  AHandle := CreateFile(PChar(APath), FILE_READ_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT, 0);
  if AHandle = INVALID_HANDLE_VALUE then
  begin
    AError := GetLastError;
    if (AError = ERROR_FILE_NOT_FOUND) or (AError = ERROR_PATH_NOT_FOUND) then
      Exit(False);
    RaiseLastOSError(AError);
  end;
  try
    if not GetFileInformationByHandle(AHandle, AInfo) then
      RaiseLastOSError;
    if ((AInfo.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0) or
      ((AInfo.nFileIndexHigh = 0) and (AInfo.nFileIndexLow = 0)) then
      Exit(False);
    AIdentity.Volume := AInfo.dwVolumeSerialNumber;
    AIdentity.IndexHigh := AInfo.nFileIndexHigh;
    AIdentity.IndexLow := AInfo.nFileIndexLow;
    AIdentity.Created := AInfo.ftCreationTime;
    Result := True;
  finally
    CloseHandle(AHandle);
  end;
end;

{作用：更新删除标记或分片身份。使用位置：接收初始化和任务删除。
 实现方法：先刷新临时文件再原子发布，失败时清理本次临时文件。
 写入时间：2026-12-17 17:17。}
procedure StoreCleanupMetadata(const APath: string; const ABytes: TBytes);
var
  ATemp: string;
  AStream: TFileStream;
begin
  ATemp := APath + '.' + NewId + '.tmp';
  try
    AStream := TFileStream.Create(ATemp, fmCreate or fmShareExclusive);
    try
      if Length(ABytes) <> 0 then
        AStream.WriteBuffer(ABytes[0], Length(ABytes));
      if not FlushFileBuffers(AStream.Handle) then
        RaiseLastOSError;
    finally
      AStream.Free;
    end;
    if not MoveFileEx(PChar(ATemp), PChar(APath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
  except
    Winapi.Windows.DeleteFile(PChar(ATemp));
    raise;
  end;
end;

{作用：记录传输计时。使用位置：通讯所有者处理服务及终态后。
 实现方法：首次开始和首次结束各取一次时间，时长按单调计时计算。}
procedure TFileTask.UpdateTiming;
var
  ATick: UInt64;
begin
  if View.FinishedAt <> 0 then
    Exit;
  ATick := GetTickCount64;
  if (View.StartedAt = 0) and (((Service <> nil) and Service.Started) or
    (View.Status = ftsComplete)) then
  begin
    View.StartedAt := Now;
    StartedTick := ATick;
  end;
  if View.Status in [ftsComplete, ftsDeclined, ftsError] then
  begin
    View.FinishedAt := Now;
    if View.StartedAt <> 0 then
      View.ElapsedMilliseconds := ATick - StartedTick;
  end;
end;

{作用：接管删除索引。使用位置：文件模块创建删除队列。
 实现方法：在启动工作线程前保存索引对象。写入时间：2026-12-18 18:30。}
constructor TFileRemovalIo.Create(AOwnerWake: TEvent; AIndex: TFileRemovalIndex);
begin
  FIndex := AIndex;
  inherited Create(AOwnerWake, Assigned(AIndex));
end;

{作用：释放删除队列。使用位置：关闭文件模块。
 实现方法：等待工作线程，释放未启动的队列所持有的索引。
 写入时间：2026-12-18 18:30。}
destructor TFileRemovalIo.Destroy;
begin
  inherited Destroy;
  FIndex.Free;
end;

{作用：检查删除线程退出请求。使用位置：旧索引的导入循环。
 实现方法：提供线程终止状态，使导入可以回滚。写入时间：2026-12-18 18:30。}
function TFileRemovalIo.GetStopping: Boolean;
begin
  Result := Terminated;
end;

{作用：运行删除队列并释放索引。使用位置：删除工作线程。
 实现方法：退出队列循环后在同一线程归还数据模块引用。写入时间：2026-12-18 18:30。}
procedure TFileRemovalIo.Execute;
begin
  try
    inherited Execute;
  finally
    FreeAndNil(FIndex);
  end;
end;

{作用：建立文件任务和队列。使用位置：应用创建文件模块时。
 实现方法：分别启动发送初始化、发送读块和接收队列。写入时间：本次补注 2026-12-18 00:09。}
constructor TFileTransfers.Create(const AFolder: string; AOwnerWake: TEvent; AIndex: TFileRemovalIndex);
begin
  inherited Create;
  FRemovalIo := TFileRemovalIo.Create(AOwnerWake, AIndex);
  FIndexed := Assigned(AIndex);
  FIndexReady := not FIndexed;
  FFolder := AFolder;
  if FIndexed then
    FLookups := TDictionary<string, TFileRemovalLookup>.Create;
  FTasks := TObjectDictionary<string, TFileTask>.Create([doOwnsValues]);
  FExpected := TDictionary<string, TExpectedDownload>.Create;
  FRemoved := TDictionary<string, TFileRemovalState>.Create;
  FSendInitIo := TFileIo.Create(AOwnerWake);
  FSendIo := TFileIo.Create(AOwnerWake);
  FReceiveIo := TFileIo.Create(AOwnerWake);
  FRemovalIo.Start;
  FSendInitIo.Start;
  FSendIo.Start;
  FReceiveIo.Start;
end;

{ Purpose: Release tasks. Usage: After disconnecting session pins.
  Method: Free the task table and its managed service references. }
destructor TFileTransfers.Destroy;
begin
  StopIo;
  FExpected.Free;
  FLookups.Free;
  FRemoved.Free;
  FTasks.Free;
  inherited Destroy;
end;

{ Purpose: Route file trace events. Usage: Application wiring and teardown.
  Method: Install the diagnostics callback on the communications owner. }
procedure TFileTransfers.SetAnomalies(AValue: TStableAnomalies);
begin
  FAnomalies := AValue;
  if FSendIo = nil then
    Exit;
  if AValue = nil then
  begin
    FSendIo.OnTrace := nil;
    FReceiveIo.OnTrace := nil;
  end
  else
  begin
    FSendIo.OnTrace := AValue.Event;
    FReceiveIo.OnTrace := AValue.Event;
  end;
end;

{ Purpose: Resolve worker ownership. Usage: Bind and initialize a file task.
  Method: Select the queue by the persistent transfer direction. }
function TFileTransfers.TaskIo(ATask: TFileTask): TFileIo;
begin
  if ATask.View.Outgoing then
    Result := FSendIo
  else
    Result := FReceiveIo;
end;

{作用：停止文件工作线程。使用位置：应用解绑和析构。
 实现方法：通知所有队列停止，再等待线程退出。写入时间：本次补注 2026-12-18 00:09。}
procedure TFileTransfers.StopIo;
begin
  if Assigned(FRemovalIo) then
    FRemovalIo.Stop;
  if Assigned(FSendInitIo) then
    FSendInitIo.Stop;
  if FSendIo <> nil then
    FSendIo.Stop;
  if FReceiveIo <> nil then
    FReceiveIo.Stop;
  FRemovalIo.Free;
  FRemovalIo := nil;
  FreeAndNil(FSendInitIo);
  FreeAndNil(FSendIo);
  FreeAndNil(FReceiveIo);
end;

{ Purpose: Bind a task to the shared session infrastructure. Usage: New or restored task.
  Method: Keep a strong reference and reuse the session send pin. }
procedure TFileTransfers.Bind(ATask: TFileTask);
begin
  ATask.Service := TFileTransferService.Create(ATask.View.PeerId, '');
  ATask.ServiceRef := ATask.Service;
  ATask.Service.EnableNamedOffer;
  ATask.Service.FileIo := TaskIo(ATask);
  ATask.Service.Attach(FPin, FPool, FSessions);
end;

{ Purpose: Connect the file manager. Usage: Startup and shutdown.
  Method: Restore persisted tasks once connected and release pins before teardown. }
procedure TFileTransfers.Attach(const APin: ICommSender; const APool: ICommDataPool;
  const ASessions: ISessionManager);
var
  ATask: TFileTask;
begin
  if APin = nil then
  begin
    StopIo;
    for ATask in FTasks.Values do
      if ATask.Service <> nil then
        ATask.Service.Attach(nil, nil, nil);
  end;
  FPin := APin;
  FPool := APool;
  FSessions := ASessions;
  if Assigned(FPin) then
    if FIndexed then
      QueueIndexedRestore
    else
      RestoreTasks;
end;

{ Purpose: Persist user-approved paths. Usage: Start or accept a task.
  Method: Flush task metadata and atomically publish it in the instance directory. }
procedure TFileTransfers.SaveTask(ATask: TFileTask);
var
  AObject: TJSONObject;
  ABytes, ADigest: TBytes;
  APath, ATemp: string;
  AStream: TFileStream;
begin
  TDirectory.CreateDirectory(FFolder);
  APath := TPath.Combine(FFolder, ATask.View.Id + '.json');
  ATemp := APath + '.' + NewId + '.tmp';
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('id', ATask.View.Id);
    AObject.AddPair('peer', ATask.View.PeerId);
    AObject.AddPair('name', ATask.View.DisplayName);
    AObject.AddPair('path', ATask.View.LocalPath);
    if ATask.AllowOverwrite then
      AObject.AddPair('allowOverwrite', TJSONBool.Create(True));
    if ATask.ShareFolder <> '' then
      AObject.AddPair('shareFolder', ATask.ShareFolder);
    if ATask.GroupShareId <> '' then
      AObject.AddPair('groupShareId', ATask.GroupShareId);
    AObject.AddPair('out', TJSONBool.Create(ATask.View.Outgoing));
    if ATask.View.Outgoing then
      AObject.AddPair('size', IntToStr(ATask.Service.TotalBytes))
    else
      AObject.AddPair('size', IntToStr(ATask.View.TotalBytes));
    SetLength(ADigest, SizeOf(ATask.Offer.Digest));
    Move(ATask.Offer.Digest, ADigest[0], Length(ADigest));
    AObject.AddPair('digest', TNetEncoding.Base64.EncodeBytesToString(ADigest));
    ABytes := TEncoding.UTF8.GetBytes(AObject.ToJSON);
  finally
    AObject.Free;
  end;
  AStream := TFileStream.Create(ATemp, fmCreate or fmShareExclusive);
  try
    AStream.WriteBuffer(ABytes[0], Length(ABytes));
    if not FlushFileBuffers(AStream.Handle) then
      RaiseLastOSError;
  finally
    AStream.Free;
  end;
  if not MoveFileEx(PChar(ATemp), PChar(APath), MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
end;

{ Purpose: Recover accepted tasks. Usage: Startup after pins are connected.
  Method: Reopen each local checkpoint and expose failures as task state. }
procedure TFileTransfers.RestoreTasks;
begin
  if not TDirectory.Exists(FFolder) then
    Exit;
  try
    LoadRemovalIndex;
  except
    on AError: Exception do
    begin
      FRemoved.Clear;
      ReportIndexFailure(AError.Message, True);
      Exit;
    end;
  end;
  RestoreTaskPaths(TDirectory.GetFiles(FFolder, '*.removed'), TDirectory.GetFiles(FFolder, '*.json'));
end;

{作用：恢复经过索引核对的任务。使用位置：文件模块恢复。
 实现方法：先登记删除标记，再绑定仍有效的任务元数据。写入时间：2026-12-18 18:30。}
procedure TFileTransfers.RestoreTaskPaths(const AMarkers, ATasks: TArray<string>);
var
  APath, ASize, ADigestText, AId: string;
  AObject: TJSONObject;
  ATask: TFileTask;
  ADigest: TBytes;
begin
  for APath in AMarkers do
  begin
    AId := UpperCase(TPath.GetFileNameWithoutExtension(APath));
    if ValidId(AId) then
    begin
      FRemoved.TryAdd(AId, frsPending);
      RestoreRemoval(APath, AId);
    end;
  end;
  for APath in ATasks do
  begin
    AId := UpperCase(TPath.GetFileNameWithoutExtension(APath));
    if FRemoved.ContainsKey(AId) then
      Continue;
    AObject := ParseObject(TFile.ReadAllText(APath, TEncoding.UTF8));
    if AObject = nil then
      Continue;
    ATask := TFileTask.Create;
    try
      if not AObject.TryGetValue<string>('id', ATask.View.Id) or
        not ValidId(ATask.View.Id) or (FIndexed and not SameText(AId, ATask.View.Id)) or
        FTasks.ContainsKey(ATask.View.Id) or
        FRemoved.ContainsKey(UpperCase(ATask.View.Id)) or
        not AObject.TryGetValue<string>('peer', ATask.View.PeerId) or
        not ValidId(ATask.View.PeerId) or
        not AObject.TryGetValue<string>('name', ATask.View.DisplayName) or
        not AObject.TryGetValue<string>('path', ATask.View.LocalPath) or
        not AObject.TryGetValue<Boolean>('out', ATask.View.Outgoing) or
        not AObject.TryGetValue<string>('size', ASize) or
        not TryStrToInt64(ASize, ATask.View.TotalBytes) or (ATask.View.TotalBytes < 0) or
        not AObject.TryGetValue<string>('digest', ADigestText) then
        Continue;
      AObject.TryGetValue<string>('shareFolder', ATask.ShareFolder);
      AObject.TryGetValue<string>('groupShareId', ATask.GroupShareId);
      AObject.TryGetValue<Boolean>('allowOverwrite', ATask.AllowOverwrite);
      ATask.View.Status := ftsOffline;
      if not ATask.View.Outgoing then
      begin
        ADigest := TNetEncoding.Base64.DecodeStringToBytes(ADigestText);
        if Length(ADigest) <> SizeOf(ATask.Offer.Digest) then
          Continue;
        ATask.Offer.Kind := FileNamedOffer;
        ATask.Offer.FileSize := ATask.View.TotalBytes;
        Move(ADigest[0], ATask.Offer.Digest, Length(ADigest));
      end;
      Bind(ATask);
      ATask.Restoring := True;
      ATask.IndexChecked := True;
      ATask.InitPending := True;
      FTasks.Add(ATask.View.Id, ATask);
      ATask := nil;
    finally
      ATask.Free;
      AObject.Free;
    end;
  end;
end;

{作用：在后台初始化持久拒绝索引和恢复清单。使用位置：文件服务接线。
 实现方法：一次性导入旧索引，逐键检查遗留标记和现有任务。
 写入时间：2026-12-18 18:30。}
procedure TFileTransfers.QueueIndexedRestore;
var
  AMarkers, ATasks, AArchived: TArray<string>;
begin
  if FRestoreQueued or FIndexReady or (FRemovalIndexError <> '') then
    Exit;
  FRestoreQueued := FRemovalIo.Submit(
    procedure
    var
      APath, AId: string;
      AActive, ADeletedMarkers: TList<string>;
    begin
      FRemovalIo.Index.OpenAndImport(TPath.Combine(FFolder, REMOVAL_INDEX_NAME),
        function: Boolean
        begin
          Result := FRemovalIo.Stopping;
        end);
      if not TDirectory.Exists(FFolder) then
        Exit;
      AActive := TList<string>.Create;
      ADeletedMarkers := TList<string>.Create;
      try
        AMarkers := TDirectory.GetFiles(FFolder, '*.removed');
        for APath in AMarkers do
        begin
          AId := UpperCase(TPath.GetFileNameWithoutExtension(APath));
          if ValidId(AId) and FRemovalIo.Index.Contains(AId) then
            ADeletedMarkers.Add(AId);
        end;
        for APath in TDirectory.GetFiles(FFolder, '*.json') do
        begin
          AId := UpperCase(TPath.GetFileNameWithoutExtension(APath));
          if ValidId(AId) and not FRemovalIo.Index.Contains(AId) then
            AActive.Add(APath);
        end;
        ATasks := AActive.ToArray;
        AArchived := ADeletedMarkers.ToArray;
      finally
        ADeletedMarkers.Free;
        AActive.Free;
      end;
    end,
    procedure(const AError: string)
    var
      AId: string;
    begin
      FRestoreQueued := False;
      if AError <> '' then
      begin
        ReportIndexFailure(AError, True);
        Exit;
      end;
      try
        for AId in AArchived do
          FRemoved.AddOrSetValue(AId, frsArchived);
        RestoreTaskPaths(AMarkers, ATasks);
        FIndexReady := True;
      except
        on ARestoreError: Exception do
          ReportIndexFailure(ARestoreError.Message, True);
      end;
    end);
end;

{作用：隔离删除索引故障。使用位置：恢复或拒绝查询失败。
 实现方法：关闭文件准入，按故障阶段报告原因及旧索引恢复方法。写入时间：2026-12-18 18:30。}
procedure TFileTransfers.ReportIndexFailure(const AError: string; ARestoring: Boolean);
begin
  if FRemovalIndexError <> '' then
    Exit;
  if ARestoring then
    FRemovalIndexError := Format('文件传输已暂停。无法恢复删除索引。%s旧索引路径 %s%s%s%s' +
      '若旧索引记录损坏，请保留原文件。仅在可信备份或独立记录能补齐历史编号时，' +
      '用核对后的完整索引恢复，再重启重试。',
      [sLineBreak, TPath.Combine(FFolder, REMOVAL_INDEX_NAME), sLineBreak, AError, sLineBreak])
  else
    FRemovalIndexError := '文件传输已暂停。无法查询 Firebird 删除索引。' + sLineBreak + AError;
  LogFileWarning('', FRemovalIndexError);
  if Assigned(FOnRemovalNotice) then
    FOnRemovalNotice(FRemovalIndexError);
end;

{作用：获取编号的持久拒绝结果。使用位置：文件会话准入和新发送。
 实现方法：在删除队列查主键，通讯线程短时缓存结果并合并在途请求。
 写入时间：2026-12-18 18:30。}
function TFileTransfers.LookupRemoval(const AId: string): TFileSessionAdmission;
var
  AKey: string;
  ALookup: TFileRemovalLookup;
  APair: TPair<string, TFileRemovalLookup>;
  AExists: Boolean;
  ANow: UInt64;
begin
  if (FRemovalIndexError <> '') or FRemoved.ContainsKey(AId) then
    Exit(fsaRejected);
  if not FIndexed then
    Exit(fsaAllowed);
  Result := fsaPending;
  if not FIndexReady then
    Exit;
  ANow := GetTickCount64;
  if FLookups.TryGetValue(AId, ALookup) then
  begin
    if (ALookup.Admission = fsaPending) or (ALookup.Expires > ANow) then
      Exit(ALookup.Admission);
    FLookups.Remove(AId);
  end;
  if FLookups.Count >= FILE_LOOKUP_MAX then
  begin
    AKey := '';
    for APair in FLookups do
      if APair.Value.Admission <> fsaPending then
      begin
        AKey := APair.Key;
        Break;
      end;
    if AKey = '' then
      Exit;
    FLookups.Remove(AKey);
  end;
  AKey := AId;
  if FRemovalIo.Submit(
    procedure
    begin
      AExists := FRemovalIo.Index.Contains(AKey);
    end,
    procedure(const AError: string)
    var
      AResult: TFileRemovalLookup;
    begin
      if AError <> '' then
      begin
        FLookups.Remove(AKey);
        ReportIndexFailure(AError, False);
        Exit;
      end;
      AResult.Admission := fsaAllowed;
      if AExists then
        AResult.Admission := fsaRejected;
      AResult.Expires := GetTickCount64 + FILE_LOOKUP_TTL_MS;
      FLookups.AddOrSetValue(AKey, AResult);
    end, 'removal-lookup', '', AKey, -1, True) then
  begin
    ALookup.Admission := fsaPending;
    ALookup.Expires := 0;
    FLookups.Add(AId, ALookup);
  end;
end;

{作用：记录文件任务阶段。使用位置：通讯线程创建任务或取回初始化结果时。
 实现方法：输出对端和传输编号，不读取文件内容。写入时间：2026-12-18 01:05。}
procedure TFileTransfers.TraceInvite(const AEvent: string; ATask: TFileTask);
begin
  if Assigned(FOnInviteTrace) then
    FOnInviteTrace(Format('file.invite.%s peer=%s transfer=%s',
      [AEvent, ATask.View.PeerId, ATask.View.Id]));
end;

{ Purpose: Offer a selected file. Usage: The sender chooses a peer and path.
  Method: Allocate the transfer identity and save restart metadata before sending. }
procedure TFileTransfers.SendFile(const APeerId, APath: string);
begin
  AddSend(APeerId, APath, NewId, '');
end;

{作用：按预留编号发送。使用位置：应用层需要关联授权的文件任务。
 实现方法：复用普通发送和检查点。写入时间：2026-12-28 02:55。}
procedure TFileTransfers.SendWithId(const APeerId, APath, AId: string);
begin
  AddSend(APeerId, APath, AId, '');
end;

{作用：以下载方提供的关联编号启动普通发送。使用位置：授权下载队列。
 实现方法：已有同编号任务不重复发送，源路径由共享目录和单层文件名组成。
 写入时间：2026-12-01 10:00。}
procedure TFileTransfers.SendSharedFile(const APeerId, AFolder, AName, AId: string;
  const AGroupShareId: string);
begin
  AddSend(APeerId, IncludeTrailingPathDelimiter(AFolder) + AName, AId, AFolder, AGroupShareId);
end;

{作用：建立发送任务。使用位置：主动发送和授权下载。
 实现方法：在通讯所有者创建任务并交给现有磁盘初始化流程。
 写入时间：2026-12-01 10:00。}
procedure TFileTransfers.AddSend(const APeerId, APath, AId, AShareFolder: string;
  const AGroupShareId: string);
var
  ATask: TFileTask;
begin
  RequireRemovalIndex;
  if not FSessions.IsOnline(APeerId) then
    raise EInvalidOpException.Create('Selected peer is offline');
  if FTasks.ContainsKey(AId) or FExpected.ContainsKey(AId) or
    FRemoved.ContainsKey(UpperCase(AId)) then
    raise EInvalidOpException.Create('文件任务编号已存在');
  ATask := TFileTask.Create;
  try
    ATask.View.Id := AId;
    ATask.ShareFolder := AShareFolder;
    ATask.GroupShareId := AGroupShareId;
    ATask.View.PeerId := APeerId;
    ATask.View.LocalPath := ExpandFileName(APath);
    ATask.View.DisplayName := ExtractFileName(APath);
    ATask.View.Outgoing := True;
    ATask.View.Status := ftsWaiting;
    Bind(ATask);
    ATask.InitPending := True;
    FTasks.Add(ATask.View.Id, ATask);
    TraceInvite('send_created', ATask);
    ATask := nil;
  finally
    ATask.Free;
  end;
end;

{作用：登记用户已选定的下载保存路径。使用位置：发起下载 RPC 前。
 实现方法：用唯一传输编号保留来源和文件名，并清理过期登记。
 写入时间：2026-12-01 10:00。}
procedure TFileTransfers.ExpectDownload(const APeerId, AName, APath, AId: string;
  const ADigest: string; ASize: Int64);
var
  AIdItem: string;
  AExpected: TExpectedDownload;
  ANow: UInt64;
begin
  RequireRemovalIndex;
  ANow := GetTickCount64;
  for AIdItem in FExpected.Keys.ToArray do
    if FExpected[AIdItem].Expires <= ANow then
      FExpected.Remove(AIdItem);
  if FExpected.Count >= 64 then
    raise EInvalidOpException.Create('等待发起的下载过多');
  AExpected.PeerId := APeerId;
  AExpected.Name := AName;
  AExpected.Path := ExpandFileName(APath);
  AExpected.Digest := ADigest;
  AExpected.ExpectedSize := ASize;
  AExpected.Expires := ANow + 600000;
  FExpected.Add(AId, AExpected);
end;

{作用：作废没有受理的下载登记。使用位置：下载 RPC 返回拒绝。
 实现方法：按请求编号取消匹配。写入时间：2026-12-01 10:00。}
procedure TFileTransfers.CancelDownload(const AId: string);
begin
  FExpected.Remove(AId);
end;

{ Purpose: Approve a pending offer. Usage: Receiver selected an unused local path.
  Method: Persist the selected path before permitting a durable progress reply. }
procedure TFileTransfers.Accept(const AId, APath: string; AAllowOverwrite: Boolean);
var
  ATask: TFileTask;
begin
  if not FTasks.TryGetValue(AId, ATask) or (ATask.View.Status <> ftsPending) then
    Exit;
  ATask.View.LocalPath := ExpandFileName(APath);
  ATask.AllowOverwrite := AAllowOverwrite;
  Bind(ATask);
  ATask.View.Status := ftsWaiting;
  ATask.InitPending := True;
end;

{ Purpose: Reject a pending offer. Usage: Receiver clicks Decline.
  Method: Queue an explicit decision on the same reliable file session. }
procedure TFileTransfers.Decline(const AId: string);
var
  ATask: TFileTask;
begin
  if not FTasks.TryGetValue(AId, ATask) or (ATask.View.Status <> ftsPending) then
    Exit;
  Bind(ATask);
  ATask.Service.PrepareDecline(AId);
  ATask.DeclinePending := True;
  ATask.View.Status := ftsDeclined;
  ATask.UpdateTiming;
end;

{作用：删除任意状态的文件任务。使用位置：任务行右键请求。
 实现方法：在通讯所有者线程按编号查找任务并持久化删除。写入时间：2026-12-08 00:08。}
procedure TFileTransfers.DeleteTask(const AId: string);
var
  ATask: TFileTask;
begin
  if not FTasks.TryGetValue(AId, ATask) or ATask.Removing then
    Exit;
  MarkTaskRemoved(ATask);
end;

{作用：清除已有终态的文件任务。使用位置：两个文件列表的清除按钮。
 实现方法：在通讯所有者线程检查最新状态并逐项持久化。写入时间：2026-12-08 00:16。}
procedure TFileTransfers.ClearFinishedTasks;
var
  ATask: TFileTask;
begin
  for ATask in FTasks.Values do
    if not ATask.Removing and (ATask.View.Status in FILE_TASK_FINISHED) then
      MarkTaskRemoved(ATask);
end;

{作用：持久化任务删除。使用位置：单项删除和批量清除。
 实现方法：停止调度，由删除队列持久化任务标记。写入时间：2026-12-08 00:16。}
procedure TFileTransfers.MarkTaskRemoved(ATask: TFileTask);
begin
  FRemoved.TryAdd(UpperCase(ATask.View.Id), frsPending);
  ATask.DeclinePending := False;
  ATask.InitPending := False;
  ATask.Removing := True;
end;

{作用：保存待清理的删除标记。使用位置：提交删除任务。
 实现方法：原子保存重启后继续清理所需的信息。写入时间：2026-12-17 17:17。}
procedure TFileTransfers.WriteRemovalMarker(const ATask: TFileTaskSnapshot);
var
  APath: string;
  AObject: TJSONObject;
  ABytes: TBytes;
begin
  TDirectory.CreateDirectory(FFolder);
  APath := TPath.Combine(FFolder, UpperCase(ATask.Id) + '.removed');
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('id', ATask.Id);
    AObject.AddPair('peer', ATask.PeerId);
    AObject.AddPair('path', ATask.LocalPath);
    AObject.AddPair('out', TJSONBool.Create(ATask.Outgoing));
    AObject.AddPair('name', ATask.DisplayName);
    ABytes := TEncoding.UTF8.GetBytes(AObject.ToJSON);
  finally
    AObject.Free;
  end;
  StoreCleanupMetadata(APath, ABytes);
end;

{作用：载入已归档的拒绝编号。使用位置：启动恢复任务前。
 实现方法：读取完整记录，并留下安全的追加偏移。写入时间：2026-12-17 23:50。}
procedure TFileTransfers.LoadRemovalIndex;
var
  APath, AId: string;
  AStream: TFileStream;
  ARecord: TBytes;
  ARecordCount: Int64;
begin
  FRemovalIndexSize := 0;
  APath := TPath.Combine(FFolder, REMOVAL_INDEX_NAME);
  if not CleanupFileExists(APath) then
    Exit;
  AStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(ARecord, REMOVAL_RECORD_LENGTH);
    ARecordCount := AStream.Size div REMOVAL_RECORD_LENGTH;
    while ARecordCount > 0 do
    begin
      AStream.ReadBuffer(ARecord[0], Length(ARecord));
      AId := TEncoding.ASCII.GetString(ARecord, 0, REMOVAL_ID_LENGTH);
      if (ARecord[REMOVAL_ID_LENGTH] <> Ord(#10)) or not ValidId(AId) then
        raise EInOutError.CreateFmt('删除索引记录非法，零基字节偏移 %d',
          [FRemovalIndexSize]);
      FRemoved.AddOrSetValue(AId, frsArchived);
      Inc(FRemovalIndexSize, REMOVAL_RECORD_LENGTH);
      Dec(ARecordCount);
    end;
  finally
    AStream.Free;
  end;
end;

{作用：归档已清理的任务编号。使用位置：独立删除队列。
 实现方法：追加并刷盘，确认索引可用于重启拒绝后才删除标记。写入时间：2026-12-17 23:50。}
procedure TFileTransfers.FinalizeRemoval(const APath, AId: string; var AArchived: Boolean);
var
  AIndexPath: string;
  AStream: TFileStream;
  ARecord: TBytes;
begin
  if not AArchived and FIndexed then
  begin
    FRemovalIo.Index.Archive(AId);
    AArchived := True;
  end;
  if not AArchived then
  begin
    AIndexPath := TPath.Combine(FFolder, REMOVAL_INDEX_NAME);
    ARecord := TEncoding.ASCII.GetBytes(AId + #10);
    if CleanupFileExists(AIndexPath) then
    begin
      AStream := TFileStream.Create(AIndexPath, fmOpenReadWrite or fmShareExclusive);
      try
        if AStream.Size < FRemovalIndexSize then
          raise EInOutError.CreateFmt('Removal index is truncated: %s', [AIndexPath]);
        if AStream.Size > FRemovalIndexSize then
          AStream.Size := FRemovalIndexSize;
        AStream.Position := FRemovalIndexSize;
        AStream.WriteBuffer(ARecord[0], Length(ARecord));
        if not FlushFileBuffers(AStream.Handle) then
          RaiseLastOSError;
      finally
        AStream.Free;
      end;
    end
    else if FRemovalIndexSize = 0 then
      StoreCleanupMetadata(AIndexPath, ARecord)
    else
      raise EInOutError.CreateFmt('Removal index is missing: %s', [AIndexPath]);
    Inc(FRemovalIndexSize, REMOVAL_RECORD_LENGTH);
    AArchived := True;
  end;
  if CleanupFileExists(APath) then
    TFile.Delete(APath);
end;

{作用：清除已删除任务的 JSON。使用位置：磁盘清理及旧空标记迁移。
 实现方法：仅操作实例目录内同编号的元数据。写入时间：2026-12-17 23:50。}
procedure TFileTransfers.DeleteTaskMetadata(const AId: string);
var
  APath: string;
begin
  APath := TPath.Combine(FFolder, AId + '.json');
  if CleanupFileExists(APath) then
    TFile.Delete(APath);
end;

{作用：恢复未完成的清理。使用位置：通讯线程启动扫描删除标记。
 实现方法：重建清理任务，迁移旧空标记及已归档的残留标记。写入时间：2026-12-17 17:17。}
procedure TFileTransfers.RestoreRemoval(const APath, AId: string);
var
  AObject: TJSONObject;
  ATask: TFileTask;
  AState: TFileRemovalState;
begin
  if (FRemoved.TryGetValue(AId, AState) and (AState = frsArchived)) or
    (TFile.GetSize(APath) = 0) then
  begin
    ATask := TFileTask.Create;
    ATask.View.Id := AId;
    ATask.Removing := True;
    ATask.RemovalMarked := True;
    FTasks.Add(AId, ATask);
    Exit;
  end;
  AObject := ParseObject(TFile.ReadAllText(APath, TEncoding.UTF8));
  if not Assigned(AObject) then
    Exit;
  ATask := TFileTask.Create;
  try
    if not AObject.TryGetValue<string>('id', ATask.View.Id) or
      not SameText(AId, ATask.View.Id) or FTasks.ContainsKey(ATask.View.Id) or
      not AObject.TryGetValue<string>('peer', ATask.View.PeerId) or
      not ValidId(ATask.View.PeerId) or
      not AObject.TryGetValue<string>('path', ATask.View.LocalPath) or
      not AObject.TryGetValue<Boolean>('out', ATask.View.Outgoing) or
      not AObject.TryGetValue<string>('name', ATask.View.DisplayName) then
      Exit;
    ATask.Removing := True;
    ATask.RemovalMarked := True;
    FTasks.Add(ATask.View.Id, ATask);
    ATask := nil;
  finally
    ATask.Free;
    AObject.Free;
  end;
end;

{作用：清理归属于已删除任务的磁盘文件。使用位置：同方向文件 I/O 队列。
 实现方法：核对检查点编号或分片文件身份，保留发送源文件和接收成品。
 写入时间：2026-12-17 17:17。}
procedure TFileTransfers.CleanTaskFiles(ATask: TFileTask; out AWarning, ARetained: string);
var
  ACheckpoint, APartial, AIdentityPath: string;
  AState: TFileCheckpoint;
  ATransferId, APeerId: TGUID;
  AIdentity: TPartialIdentity;
  ABytes: TBytes;
  AExists, AHasOwner, AHasPartial, AHasIdentity, APartialMatches: Boolean;
begin
  AWarning := '';
  ARetained := '';
  if ATask.View.Outgoing then
    ACheckpoint := TPath.Combine(FFolder, ATask.View.Id + '.send')
  else
  begin
    if ATask.View.LocalPath = '' then
      Exit;
    ACheckpoint := ATask.View.LocalPath + '.checkpoint';
    APartial := ATask.View.LocalPath + '.part';
    AIdentityPath := TPath.Combine(FFolder, ATask.View.Id + '.receive-owner');
  end;
  AExists := CleanupFileExists(ACheckpoint);
  AHasOwner := False;
  if AExists then
  begin
    try
      AHasOwner := LoadFileCheckpoint(ACheckpoint, AState);
      if AHasOwner then
      begin
        ATransferId := AState.TransferId;
        APeerId := AState.PeerId;
      end;
    except
      on AError: EFileCheckpointFormatError do
      begin
        AWarning := Format('forget-task transfer=%s checkpoint=%s error=%s',
          [ATask.View.Id, ACheckpoint, AError.Message]);
        if not ATask.View.Outgoing then
          AHasOwner := ReadFileCheckpointOwner(ACheckpoint, ATransferId, APeerId);
      end;
    end;
  end;
  if AHasOwner and
    (not IsEqualGUID(ATransferId, StringToGUID(ATask.View.Id)) or
     not IsEqualGUID(APeerId, StringToGUID(ATask.View.PeerId))) then
  begin
    ARetained := Format('检查点属于其他任务，已保留文件：%s', [ACheckpoint]);
    if (APartial <> '') and TFile.Exists(APartial) then
      ARetained := ARetained + sLineBreak + APartial;
    Exit;
  end;
  if ATask.View.Outgoing then
  begin
    if AExists then
      TFile.Delete(ACheckpoint);
    Exit;
  end;
  AHasPartial := CleanupFileExists(APartial);
  AHasIdentity := CleanupFileExists(AIdentityPath);
  APartialMatches := False;
  if AHasPartial and AHasIdentity then
  begin
    ABytes := TFile.ReadAllBytes(AIdentityPath);
    APartialMatches := (Length(ABytes) = SizeOf(AIdentity)) and
      ReadPartialIdentity(APartial, AIdentity) and
      CompareMem(@AIdentity, @ABytes[0], SizeOf(AIdentity));
    if not APartialMatches then
    begin
      ARetained := Format('分片身份与任务记录不符，已保留文件：%s', [APartial]);
      if AExists then
        ARetained := ARetained + sLineBreak + ACheckpoint;
      Exit;
    end;
  end;
  if AHasOwner then
  begin
    if AHasPartial then
      TFile.Delete(APartial);
    TFile.Delete(ACheckpoint);
  end
  else if APartialMatches then
  begin
    if AExists then
      TFile.Delete(ACheckpoint);
    TFile.Delete(APartial);
  end
  else if AExists or AHasPartial then
  begin
    if AExists then
      ARetained := Format('无法确认检查点归属，已保留文件：%s', [ACheckpoint]);
    if AHasPartial then
    begin
      if AExists then
        ARetained := ARetained + sLineBreak + APartial
      else
        ARetained := Format('无法确认分片归属，已保留文件：%s', [APartial]);
    end;
    Exit;
  end;
  if AHasIdentity then
    TFile.Delete(AIdentityPath);
end;

{作用：记录文件任务警告。使用位置：磁盘任务完成回调。
 实现方法：输出调试信息并尝试写入已启用的诊断日志。写入时间：2026-12-18 14:10。}
procedure TFileTransfers.LogFileWarning(const APeerId, AWarning: string);
begin
  if AWarning = '' then
    Exit;
  OutputDebugString(PChar(AWarning));
  if Assigned(FAnomalies) then
    try
      FAnomalies.Event(APeerId, AWarning);
    except
      on AError: Exception do
        OutputDebugString(PChar(AError.Message));
    end;
end;

{作用：接收删除清理提示。使用位置：通讯工作者接入时。
 实现方法：登记在通讯线程调用的提示处理器。写入时间：2026-12-18 14:10。}
procedure TFileTransfers.SetRemovalNotice(AHandler: TFileRemovalNotice);
begin
  FOnRemovalNotice := AHandler;
  if Assigned(AHandler) and (FRemovalIndexError <> '') then
    AHandler(FRemovalIndexError);
end;

{作用：安全释放已标记删除的任务。使用位置：通讯线程文件轮询。
 实现方法：取回初始化结果后，在同方向队列末尾清理任务文件。写入时间：2026-12-08 00:16。}
procedure TFileTransfers.QueueTaskRelease(ATask: TFileTask);
var
  AWarning, ARetained: string;
begin
  if ATask.RemovalQueued then
    Exit;
  if not ATask.RemovalMarked then
  begin
    QueueRemovalMarker(ATask);
    Exit;
  end;
  if ATask.Initializing then
    Exit;
  if ATask.RemovalCleaned then
  begin
    QueueRemovalArchive(ATask);
    Exit;
  end;
  ATask.RemovalQueued := TaskIo(ATask).Submit(
    procedure
    begin
      CleanTaskFiles(ATask, AWarning, ARetained);
      DeleteTaskMetadata(ATask.View.Id);
    end,
    procedure(const AError: string)
    begin
      LogFileWarning(ATask.View.PeerId, AWarning);
      if ARetained <> '' then
        LogFileWarning(ATask.View.PeerId, 'forget-task transfer=' + ATask.View.Id + ' ' + ARetained);
      ATask.RemovalQueued := False;
      if AError <> '' then
        RemovalFailed(ATask, AError)
      else
      begin
        ATask.RetainedFiles := ARetained;
        ATask.RemovalCleaned := True;
      end;
    end, 'forget-task', ATask.View.PeerId, ATask.View.Id, 0);
end;

{作用：阻止在索引不可用时发起文件传输。使用位置：新发送和共享下载。
 实现方法：报告启动时记下的索引错误。写入时间：2026-12-18 15:30。}
procedure TFileTransfers.RequireRemovalIndex;
begin
  if FRemovalIndexError <> '' then
    raise EInvalidOpException.Create(FRemovalIndexError);
  if not FIndexReady then
    raise EInvalidOpException.Create('正在恢复文件删除索引，请稍后重试');
end;

{作用：登记删除失败。使用位置：通讯线程取回后台删除结果后。
 实现方法：恢复错误行，已经持久化的阶段保留供重试。写入时间：2026-12-18 15:30。}
procedure TFileTransfers.RemovalFailed(ATask: TFileTask; const AError: string);
begin
  ATask.RemovalQueued := False;
  ATask.Removing := False;
  if not ATask.RemovalMarked then
    FRemoved.Remove(UpperCase(ATask.View.Id));
  ATask.View.Status := ftsError;
  ATask.View.ErrorText := AError;
  ATask.UpdateTiming;
end;

{作用：写入待清理记录。使用位置：通讯线程推进删除的第一阶段。
 实现方法：后台只读取提交时的值快照，刷盘后发布完成结果。写入时间：2026-12-18 15:30。}
procedure TFileTransfers.QueueRemovalMarker(ATask: TFileTask);
var
  AView: TFileTaskSnapshot;
begin
  AView := ATask.View;
  ATask.RemovalQueued := FRemovalIo.Submit(
    procedure
    begin
      WriteRemovalMarker(AView);
    end,
    procedure(const AError: string)
    begin
      ATask.RemovalQueued := False;
      if AError <> '' then
        RemovalFailed(ATask, AError)
      else
        ATask.RemovalMarked := True;
    end);
end;

{作用：持久归档编号并发布删除结果。使用位置：断点和任务元数据清理成功后。
 实现方法：后台串行归档，通讯线程记录成功或保留失败重试。写入时间：2026-12-18 15:30。}
procedure TFileTransfers.QueueRemovalArchive(ATask: TFileTask);
var
  AId, APath: string;
  AState: TFileRemovalState;
  AArchived: Boolean;
begin
  AId := UpperCase(ATask.View.Id);
  APath := TPath.Combine(FFolder, AId + '.removed');
  AArchived := FRemoved.TryGetValue(AId, AState) and (AState = frsArchived);
  ATask.RemovalQueued := FRemovalIo.Submit(
    procedure
    begin
      FinalizeRemoval(APath, AId, AArchived);
    end,
    procedure(const AError: string)
    var
      ARetained: string;
    begin
      if AArchived then
        FRemoved.AddOrSetValue(UpperCase(AId), frsArchived);
      if AError <> '' then
      begin
        RemovalFailed(ATask, AError);
        Exit;
      end;
      ARetained := ATask.RetainedFiles;
      if FIndexed then
      begin
        FRemoved.Remove(AId);
        FLookups.Remove(AId);
      end;
      FTasks.Remove(ATask.View.Id);
      if (ARetained <> '') and Assigned(FOnRemovalNotice) then
        FOnRemovalNotice('任务已删除。' + ARetained);
    end);
end;

{ Purpose: Sample average throughput. Usage: Communications owner after updating a task.
  Method: Divide bytes saved since the initial offset by elapsed monotonic time. }
procedure TFileTransfers.UpdateAverageRate(ATask: TFileTask; ANow: UInt64);
var
  AElapsed: UInt64;
  ATransferred: Int64;
begin
  if not ATask.View.HasAverageRate then
  begin
    if ATask.View.Status <> ftsTransferring then
      Exit;
    ATask.View.HasAverageRate := True;
    ATask.AverageStartedAt := ANow;
    if ATask.Restoring then
      ATask.AverageStartBytes := ATask.View.SavedBytes;
    Exit;
  end;
  AElapsed := ANow - ATask.AverageStartedAt;
  if AElapsed = 0 then
    Exit;
  ATransferred := ATask.View.SavedBytes - ATask.AverageStartBytes;
  if ATransferred < 0 then
    ATransferred := 0;
  ATask.View.AverageBytesPerSecond := Round(ATransferred * (1000.0 / AElapsed));
end;

{ Purpose: Drive file tasks. Usage: Communications owner.
  Method: Advance each service and derive progress and rates from durable counters. }
function TFileTransfers.Pump: Boolean;
var
  ATask: TFileTask;
  ANow: UInt64;
  AWasComplete, AActive: Boolean;
  ASubmitted, ASaved: Int64;
  AWait: string;
begin
  Result := False;
  FRemovalIo.Drain;
  if FIndexed and not FIndexReady then
    QueueIndexedRestore;
  FSendIo.SampleReads;
  FSendIo.Drain;
  FReceiveIo.Drain;
  FSendInitIo.Drain;
  ANow := GetTickCount64;
  for ATask in FTasks.Values do
  begin
    if ATask.Removing then
    begin
      QueueTaskRelease(ATask);
      Continue;
    end;
    if ATask.View.Status <> ftsTransferring then
    begin
      ATask.RateAt := 0;
      ATask.View.BytesPerSecond := 0;
    end;
    if (ATask.ShareFolder <> '') and
      not (ATask.View.Status in [ftsComplete, ftsError, ftsDeclined]) then
    begin
      if ANow >= ATask.NextGroupCheck then
      begin
        ATask.GroupPaused := not Assigned(FGroupFileReady) or
          not FGroupFileReady(ATask.View.PeerId, ATask.GroupShareId, ATask.ShareFolder, ATask.View.DisplayName);
        ATask.NextGroupCheck := ANow + 1000;
      end;
      if ATask.GroupPaused then
      begin
        ATask.View.Status := ftsOffline;
        Continue;
      end;
    end;
    if ATask.View.Outgoing and Assigned(FAllowSend) and
      not (ATask.View.Status in [ftsComplete, ftsError, ftsDeclined]) and
      not FAllowSend(ATask.View.Id, ATask.View.PeerId) then
    begin
      ATask.View.Status := ftsError;
      ATask.View.ErrorText := '设备归属已变化，文件发送已停止';
      ATask.InitPending := False;
      Continue;
    end;
    if ATask.View.Outgoing and Assigned(FReadyToSend) and
      not (ATask.View.Status in [ftsComplete, ftsError, ftsDeclined]) and
      not FReadyToSend(ATask.View.Id, ATask.View.PeerId) then
    begin
      ATask.View.Status := ftsOffline;
      Continue;
    end;
    if ATask.InitPending then
      InitializeTask(ATask);
    if ATask.InitPending or ATask.Initializing or (ATask.Service = nil) then
      Continue;
    try
      if ATask.DeclinePending then
      begin
        ATask.Service.Reject;
        ATask.DeclinePending := not ATask.Service.Declined;
        Continue;
      end;
      if ATask.Service.PumpFailureNotice then
        Result := True;
      if ATask.View.Status in [ftsError, ftsDeclined] then
        Continue;
      AWasComplete := ATask.View.Status = ftsComplete;
      if ATask.Service.Pump then
        Result := True;
      ATask.View.SavedBytes := ATask.Service.SavedBytes;
      if ATask.Service.Declined then
        ATask.View.Status := ftsDeclined
      else if ATask.Service.Done then
        ATask.View.Status := ftsComplete
      else if not FSessions.IsOnline(ATask.View.PeerId) then
        ATask.View.Status := ftsOffline
      else if ATask.Service.AwaitingResume then
        ATask.View.Status := ftsResuming
      else if ATask.Service.Started then
        ATask.View.Status := ftsTransferring
      else
        ATask.View.Status := ftsWaiting;
      if not AWasComplete then
        UpdateAverageRate(ATask, ANow);
      if ATask.View.Status <> ftsTransferring then
        ATask.View.BytesPerSecond := 0
      else if (ATask.RateAt = 0) or (ATask.View.SavedBytes < ATask.RateBytes) then
      begin
        ATask.View.BytesPerSecond := 0;
        ATask.RateAt := ANow;
        ATask.RateBytes := ATask.View.SavedBytes;
      end
      else if ANow - ATask.RateAt >= 1000 then
      begin
        ATask.View.BytesPerSecond := Round((ATask.View.SavedBytes - ATask.RateBytes) *
          (1000.0 / (ANow - ATask.RateAt)));
        ATask.RateAt := ANow;
        ATask.RateBytes := ATask.View.SavedBytes;
      end;
    except
      on AError: Exception do
      begin
        ATask.View.Status := ftsError;
        ATask.View.ErrorText := AError.Message;
      end;
    end;
    ATask.UpdateTiming;
    if FAnomalies <> nil then
    begin
      AActive := ATask.Service.SendLogState(ASubmitted, ASaved, AWait);
      FAnomalies.ObserveFile(ATask.View.PeerId, ATask.Service.TransferId, AWait,
        AActive and (ATask.View.Status = ftsTransferring), ASubmitted, ASaved);
    end;
  end;
end;

{ Purpose: Read task state. Usage: Presentation refresh.
  Method: Copy only value snapshots from the owner-thread task table. }
function TFileTransfers.Snapshot: TArray<TFileTaskSnapshot>;
var
  ATask: TFileTask;
  AIndex: Integer;
begin
  SetLength(Result, FTasks.Count);
  AIndex := 0;
  for ATask in FTasks.Values do
  begin
    if ATask.Removing and ATask.RemovalMarked then
      Continue;
    Result[AIndex] := ATask.View;
    if (ATask.View.StartedAt <> 0) and (ATask.View.FinishedAt = 0) then
      Result[AIndex].ElapsedMilliseconds := GetTickCount64 - ATask.StartedTick;
    Inc(AIndex);
  end;
  SetLength(Result, AIndex);
end;

{ Purpose: Route connection changes. Usage: Shared session manager.
  Method: Invalidate volatile state of tasks belonging to the changed peer. }
procedure TFileTransfers.FilePeerChanged(const APeer: TConnectionPeer);
var
  ATask: TFileTask;
begin
  for ATask in FTasks.Values do
    if (ATask.Service <> nil) and (ATask.View.PeerId = APeer.Id) then
      ATask.Service.FilePeerChanged(APeer);
end;

{作用：把会话打开失败交给对应发送任务。使用位置：通讯线程会话通知。
 实现方法：核对任务归属和生命周期，再由文件服务处理。写入时间：2026-12-18 01:42。}
procedure TFileTransfers.FileSessionOpenFailed(const APeerId, ATransferId: string;
  AReason: TFileSessionOpenFailure);
var
  ATask: TFileTask;
begin
  if FTasks.TryGetValue(ATransferId, ATask) and (ATask.View.PeerId = APeerId) and
    ATask.View.Outgoing and not (ATask.InitPending or ATask.Initializing or ATask.Removing) and
    Assigned(ATask.Service) then
    ATask.Service.FileSessionOpenFailed(APeerId, ATransferId, AReason);
end;

{ Purpose: Associate a file task with a transport trace. Usage: Stable enqueue callback.
  Method: Recognize file DATA using its business header and return the transfer ID. }
function TFileTransfers.TraceTag(const AData: ICommData; const ABytes: TBytes;
  AOffset, ACount: Integer): string;
var
  AHeader: TFileBlockHeader;
begin
  Result := '';
  if AData.Context.IsFile and ReadFileBlock(ABytes, AOffset, ACount, AHeader) then
    Result := AData.Context.ChatId;
end;

{ Purpose: Admit a file session for metadata. Usage: Session OPEN.
  Method: Bind existing IDs to their original peer and bound pending invitations. }
function TFileTransfers.OpenFileSession(const APeerId, ATransferId: string): Boolean;
begin
  Result := CheckFileSession(APeerId, ATransferId) = fsaAllowed;
end;

{作用：判断当前文件会话的准入结果。使用位置：文件 OPEN 和接收分派。
 实现方法：先核对本机任务与对端身份，未知编号等待后台索引查询。
 写入时间：2026-12-18 18:30。}
function TFileTransfers.CheckFileSession(const APeerId, ATransferId: string): TFileSessionAdmission;
var
  AId: string;
  ATask: TFileTask;
  AExpected: TExpectedDownload;
begin
  AId := UpperCase(ATransferId);
  Result := fsaRejected;
  if (FRemovalIndexError <> '') or FRemoved.ContainsKey(AId) or
    not ValidId(APeerId) or not ValidId(ATransferId) then
    Exit;
  if FExpected.TryGetValue(ATransferId, AExpected) and
    (AExpected.Expires > GetTickCount64) and (AExpected.PeerId <> APeerId) then
    Exit;
  if FTasks.TryGetValue(ATransferId, ATask) then
  begin
    if (ATask.View.PeerId <> APeerId) or (ATask.View.Outgoing and Assigned(FAllowSend) and
      not FAllowSend(ATransferId, APeerId)) then
      Exit;
    if (ATask.ShareFolder <> '') and (not Assigned(FGroupFileReady) or
      not FGroupFileReady(APeerId, ATask.GroupShareId, ATask.ShareFolder, ATask.View.DisplayName)) then
      Exit;
    if ATask.View.Outgoing and Assigned(FReadyToSend) and not FReadyToSend(ATransferId, APeerId) then
      Exit;
    if ATask.IndexChecked then
      Exit(fsaAllowed);
  end
  else if FTasks.Count >= 256 then
    Exit;
  Result := LookupRemoval(AId);
end;

{ Purpose: Route a file frame. Usage: Shared session receive pin.
  Method: Record offers as metadata only and deliver blocks to accepted tasks. }
procedure TFileTransfers.Receive(const AData: ICommData);
var
  ATask: TFileTask;
  ABytes: TBytes;
  AOffer: TFileOfferHeader;
  AName: string;
  AExpected: TExpectedDownload;
begin
  if not OpenFileSession(AData.Context.PeerId, AData.Context.ChatId) then
    Exit;
  if FTasks.TryGetValue(AData.Context.ChatId, ATask) then
  begin
    if ATask.InitPending or ATask.Initializing then
      Exit;
    if ATask.View.Status = ftsError then
    begin
      // 任务已进入终态，接纳传输层残留包，无需再交付给磁盘任务。
      AData.DeliveryAccepted := True;
      Exit;
    end;
    if ATask.View.Status = ftsDeclined then
    begin
      if not ATask.View.Outgoing then
        ATask.DeclinePending := True;
      AData.DeliveryAccepted := True;
      Exit;
    end;
    if ATask.Service <> nil then
    begin
      try
        ATask.Service.Receive(AData);
        ATask.UpdateTiming;
      except
        on AError: Exception do
        begin
          ATask.View.Status := ftsError;
          ATask.View.ErrorText := AError.Message;
          ATask.UpdateTiming;
        end;
      end;
      Exit;
    end;
  end;
  ABytes := AData.CopyPayload;
  if Assigned(ATask) and (ATask.View.Status = ftsPending) and
    (Length(ABytes) = 1) and (ABytes[0] = FileAbort) then
  begin
    ATask.View.Status := ftsError;
    ATask.View.ErrorText := '发送端终止了文件传输';
    ATask.UpdateTiming;
    AData.DeliveryAccepted := True;
    Exit;
  end;
  if not ReadNamedFileOffer(ABytes, AOffer, AName) then
    Exit;
  if ATask = nil then
  begin
    var OfferDigestText := '';
    if FExpected.TryGetValue(AData.Context.ChatId, AExpected) and (AExpected.Digest <> '') then
    begin
      SetLength(OfferDigestText, SizeOf(AOffer.Digest) * 2);
      BinToHex(PByte(@AOffer.Digest), PChar(OfferDigestText), SizeOf(AOffer.Digest));
    end;
    if FExpected.TryGetValue(AData.Context.ChatId, AExpected) and
      (AExpected.Expires > GetTickCount64) and
      ((AName <> AExpected.Name) or (AExpected.PeerId <> AData.Context.PeerId) or
      ((AExpected.Digest <> '') and ((AOffer.FileSize <> AExpected.ExpectedSize) or
      not SameText(AExpected.Digest, OfferDigestText)))) then
      Exit;
    ATask := TFileTask.Create;
    ATask.View.Id := AData.Context.ChatId;
    ATask.View.PeerId := AData.Context.PeerId;
    ATask.View.DisplayName := AName;
    ATask.View.TotalBytes := AOffer.FileSize;
    ATask.View.Status := ftsPending;
    ATask.IndexChecked := True;
    ATask.Offer := AOffer;
    FTasks.Add(ATask.View.Id, ATask);
    TraceInvite('pending_created', ATask);
    if FExpected.TryGetValue(ATask.View.Id, AExpected) then
    begin
      FExpected.Remove(ATask.View.Id);
      if AExpected.Expires > GetTickCount64 then
        Accept(ATask.View.Id, AExpected.Path);
    end;
  end;
  AData.DeliveryAccepted := True;
end;

{作用：打开新建或恢复任务。使用位置：通讯线程文件轮询。
 实现方法：独立处理发送摘要和检查点，完成后将任务交回通讯线程。写入时间：本次补注 2026-12-18 00:09。}
procedure TFileTransfers.InitializeTask(ATask: TFileTask);
var
  AIo: TFileIo;
  AIdentityWarning: string;
begin
  if not ATask.IndexChecked then
  begin
    case LookupRemoval(UpperCase(ATask.View.Id)) of
      fsaPending: Exit;
      fsaRejected:
        begin
          ATask.InitPending := False;
          ATask.View.Status := ftsError;
          if FRemovalIndexError <> '' then
            ATask.View.ErrorText := FRemovalIndexError
          else
            ATask.View.ErrorText := '文件任务编号已删除';
          ATask.UpdateTiming;
          Exit;
        end;
    end;
    ATask.IndexChecked := True;
  end;
  if ATask.View.Outgoing then
    AIo := FSendInitIo
  else
    AIo := FReceiveIo;
  ATask.Initializing := AIo.Submit(
    procedure
    var
      AJournal, APath: string;
      AGuard: TSharedFilePath;
      AIdentity: TPartialIdentity;
      AIdentityBytes: TBytes;
    begin
      APath := ATask.View.LocalPath;
      if ATask.View.Outgoing then
      begin
        TDirectory.CreateDirectory(FFolder);
        AJournal := TPath.Combine(FFolder, ATask.View.Id + '.send');
        if ATask.Restoring and not TFile.Exists(AJournal) then
          raise EInOutError.Create('Send checkpoint is missing');
        AIo.MarkStage('send-initialize');
        AGuard := nil;
        try
          if ATask.ShareFolder <> '' then
          begin
            if not SameText(APath, IncludeTrailingPathDelimiter(ATask.ShareFolder) +
              ATask.View.DisplayName) then
              raise EInOutError.Create('共享发送路径和检查点不一致');
            AGuard := TSharedFilePath.Create(ATask.ShareFolder, ATask.View.DisplayName);
          end;
          ATask.Service.BeginSend(APath, AJournal, ATask.View.Id);
        finally
          AGuard.Free;
        end;
        if ATask.Service.TransferId <> ATask.View.Id then
          raise EInOutError.Create('Send checkpoint ID differs');
        if not ATask.Restoring then
          SaveTask(ATask);
      end
      else
      begin
        if not ATask.Restoring then
        begin
          if (TFile.Exists(APath) and not ATask.AllowOverwrite) or
            TFile.Exists(APath + '.part') or
            TFile.Exists(APath + '.checkpoint') then
            raise EInOutError.Create('The destination has existing transfer data');
          SaveTask(ATask);
        end;
        AIo.MarkStage('receive-initialize');
        ATask.Service.PrepareReceive(ATask.View.Id, APath, ATask.Offer,
          ATask.Restoring, ATask.AllowOverwrite);
        try
          if ReadPartialIdentity(APath + '.part', AIdentity) then
          begin
            SetLength(AIdentityBytes, SizeOf(AIdentity));
            Move(AIdentity, AIdentityBytes[0], SizeOf(AIdentity));
            StoreCleanupMetadata(TPath.Combine(FFolder, ATask.View.Id + '.receive-owner'),
              AIdentityBytes);
          end
          else if TFile.Exists(APath + '.part') then
            AIdentityWarning := Format('Transfer %s partial identity unavailable: %s',
              [ATask.View.Id, APath + '.part']);
        except
          on AError: Exception do
            AIdentityWarning := Format('Transfer %s partial identity %s: %s',
              [ATask.View.Id, APath + '.part', AError.Message]);
        end;
      end;
    end,
    procedure(const AError: string)
    begin
      ATask.Initializing := False;
      LogFileWarning(ATask.View.PeerId, AIdentityWarning);
      if ATask.Removing then
        Exit;
      if AError <> '' then
      begin
        if ATask.View.Outgoing then
          TraceInvite('send_init_failed', ATask);
        ATask.View.Status := ftsError;
        ATask.View.ErrorText := AError;
        if not ATask.View.Outgoing then
          ATask.Service.FailReceive(ATask.View.Id, AError);
        ATask.UpdateTiming;
        Exit;
      end;
      ATask.View.TotalBytes := ATask.Service.TotalBytes;
      if ATask.View.Outgoing then
        TraceInvite('send_init_ready', ATask);
      if not ATask.View.Outgoing and not ATask.Restoring then
        ATask.Service.ReplyToOffer;
    end, 'initialize', ATask.View.PeerId, ATask.View.Id);
  ATask.InitPending := not ATask.Initializing;
end;

end.
