unit P2P.CommWorker;

interface

uses
  Winapi.Windows, System.Classes, System.SysUtils, System.SyncObjs, System.Generics.Collections,
  Netel.AccountProof, P2P.Application, P2P.Chat.Intf, P2P.Connection.Intf, P2P.FileTransfers.Intf, P2P.Stable.Intf,
  P2P.Comm.Intf, P2P.FirebirdStore, P2P.Settings, P2P.Board.Data, P2P.Peer.Intf;

type
  TDeviceChoice = record
    Peer, LabelText, Token, Certificate: string;
    Online, Member: Boolean;
  end;

  TCommView = record
    AccountId, InviteId, InviteNote, SentInvite, AccountStatus: string;
    AccountRevision: Int64;
    AccountDevices: TArray<TDeviceChoice>;
    InactivePeers: TArray<string>;
    AccountManager: Boolean;
    LocalProfile: TPeerProfile;
    CanPublishUpdate: Boolean;
    UiState: string;
    FriendProfiles: TArray<TPeerProfile>;
    ProfileVersion: UInt64;
    ChatBubbleVariants: TChatBubbleVariants;
    DiscoveryServer: TPeerEndpoint;
    WorkingParameters: TWorkingParameters;
    Version: UInt64;
    Contacts: TArray<TContact>;
    PeerLinks: TArray<TPeerLink>;
    Chats: TArray<TChatInfo>;
    FriendRequests: TArray<TFriendRequest>;
    Files: TArray<TFileTaskSnapshot>;
    Stable: TArray<TStableStats>;
  end;

  TCommCommand = reference to procedure(const ACore: TP2PApplication);
  TCommWorker = class;

  ICommOwner = interface
    procedure Pump(const ACore: TP2PApplication; AWorker: TCommWorker);
    procedure Stop;
  end;
  TCommError = procedure(const AText: string) of object;

  TCommWorker = class(TThread)
  private type
    TCommandKind = (ckNormal, ckMove, ckRecovery, ckPause);
    TCommandItem = record
      Command: TCommCommand;
      Key: TGUID;
      Kind: TCommandKind;
    end;
  private
    FConfig, FAppVersion: string;
    FUseNetelUiState, FEnableAccounts: Boolean;
    FInitialUiState, FFinalUiState: string;
    FLock: TCriticalSection;
    FWake, FStopWake: TEvent;
    FCommands: TList<TCommandItem>;
    FRecoveryKeys: TDictionary<TGUID, Byte>;
    FView: TCommView;
    FOnError, FOnFileNotice: TCommError;
    FOnIncomingBoard: TIncomingBoardHandler;
    FOnIncomingChat: TIncomingChatHandler;
    FOnGroupJoined: TGroupJoinedHandler;
    FOnView: TNotifyEvent;
    FViewQueued: Boolean;
    FOwner: ICommOwner;
    procedure RequestStop;
    procedure Enqueue(const ACommand: TCommCommand; AKind: TCommandKind; const AKey: TGUID);
    procedure WaitForWork(ATimer, ALocalRead: THandle; ADelay: Cardinal);
    procedure Display;
    procedure DeliverPeerRows(const ADone: TPeerRowsReady;
      const ARows: TArray<TStoredPeer>; const AError: string);
    procedure DeliverSuperNode(const ADone: TSuperNodeIdentified; const APeerId, AError: string);
    procedure Publish(const ACore: TP2PApplication);
    procedure Report(const AText: string);
    procedure ReportFileNotice(const AText: string);
    procedure QueueIncomingBoard(const AChatId: string; const AOperation: TBoardOperation);
    procedure QueueIncomingChat(const AChatId: string);
    procedure QueueGroupJoined(const AChatId, ATitle: string);
  protected
    procedure Execute; override;
  public
    constructor Create(const AConfig: string; AUseNetelUiState: Boolean = False;
      const AAppVersion: string = ''; const AOwner: ICommOwner = nil;
      AEnableAccounts: Boolean = False);
    function AcceptingCommands: Boolean;
    procedure SetFinalUiState(const AText: string);
    destructor Destroy; override;
    procedure Submit(const ACommand: TCommCommand);
    procedure SubmitMove(const AKey: TGUID; const ACommand: TCommCommand);
    procedure SetRecoveryKeyActive(const AKey: TGUID; AActive: Boolean);
    procedure SubmitRecovery(const AKey: TGUID; const ACommand: TCommCommand);
    procedure SubmitPause(const ACommand: TCommCommand);
    procedure InviteToGroup(const AChatId, APeerId, APeerName: string;
      const ASaved: TProc<string>);
    procedure ReadPeerRows(const ADone: TPeerRowsReady);
    procedure QueryPeerList(const APeerId: string; const AEndpoint: TPeerEndpoint;
      const ADone: TPeerRowsReady);
    procedure IdentifySuperNode(const AEndpoint: TPeerEndpoint; const ADone: TSuperNodeIdentified);
    procedure SetSuperNode(const APeerId: string; const AEndpoint: TPeerEndpoint;
      AEnabled: Boolean; const ADone: TPeerRowsReady);
    function Snapshot: TCommView;
    property OnView: TNotifyEvent write FOnView;
    property OnError: TCommError write FOnError;
    property OnFileNotice: TCommError write FOnFileNotice;
    property OnIncomingBoard: TIncomingBoardHandler write FOnIncomingBoard;
    property OnIncomingChat: TIncomingChatHandler write FOnIncomingChat;
    property OnGroupJoined: TGroupJoinedHandler write FOnGroupJoined;
    // 工作者拥有事件，停止回调必须先结束借用该事件的音频线程。
    property OwnerWake: TEvent read FWake;
  end;

implementation

const
  WaitableTimerHighResolution = 2;
  TimerModifyState = 2;
  COMMAND_LIMIT = 128;
  WORKER_EXCEPTION_BACKOFF_MS = 25;
  WORKER_EXCEPTION_REPORT_MS = 5000;

{作用：创建通讯 Worker。使用位置：窗体启动通讯时。
 实现方法：初始化有界命令缓冲区，等待调用方启动。写入时间：2026-12-20 20:23（补注）。}
constructor TCommWorker.Create(const AConfig: string; AUseNetelUiState: Boolean;
  const AAppVersion: string; const AOwner: ICommOwner; AEnableAccounts: Boolean);
begin
  inherited Create(True);
  FOwner := AOwner;
  FConfig := AConfig;
  FUseNetelUiState := AUseNetelUiState;
  FEnableAccounts := AEnableAccounts;
  FAppVersion := AAppVersion;
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FStopWake := TEvent.Create(nil, True, False, '');
  FCommands := TList<TCommandItem>.Create;
  FRecoveryKeys := TDictionary<TGUID, Byte>.Create;
end;

{作用：检查 Worker 是否继续接收界面命令。使用位置：打开模态对话框前。
 实现方法：与关闭入口使用同一把锁，实际提交仍检查队列容量。写入时间：2026-12-16 23:44。}
function TCommWorker.AcceptingCommands: Boolean;
begin
  FLock.Acquire;
  try
    Result := not Terminated;
  finally
    FLock.Release;
  end;
end;

{作用：交接退出时的界面状态。使用位置：Netel 主窗体释放 Worker 前。
 实现方法：复制最终快照，由通讯所有者在线程退出前写库。写入时间：2026-12-06 00:04。}
procedure TCommWorker.SetFinalUiState(const AText: string);
begin
  FLock.Acquire;
  try
    FFinalUiState := AText;
  finally
    FLock.Release;
  end;
end;

{ Purpose: End communications. Usage: Before destroying the UI callbacks.
  Method: Wake and join the owner, then remove its pending VCL callbacks. }
destructor TCommWorker.Destroy;
begin
  RequestStop;
  TThread.RemoveQueuedEvents(Self);
  if not Suspended then
    WaitFor;
  TThread.RemoveQueuedEvents(Self);
  FRecoveryKeys.Free;
  FCommands.Free;
  FStopWake.Free;
  FWake.Free;
  FLock.Free;
  inherited Destroy;
end;

{作用：关闭通讯命令入口并唤醒线程。使用位置：退出和后台致命异常。
 实现方法：与入队共用锁，构造失败时允许部分字段尚未分配。写入时间：2026-12-16 23:42。}
procedure TCommWorker.RequestStop;
begin
  if Assigned(FLock) then
  begin
    FLock.Acquire;
    try
      Terminate;
    finally
      FLock.Release;
    end;
  end
  else
    Terminate;
  if Assigned(FStopWake) then
    FStopWake.SetEvent;
  if Assigned(FWake) then
    FWake.SetEvent;
end;

{ Purpose: Post one UI operation. Usage: Window event handlers.
  Method: Enqueue the command and wake the owner without waiting for results. }
procedure TCommWorker.Submit(const ACommand: TCommCommand);
begin
  FLock.Acquire;
  try
    if Terminated then
      raise EInvalidOpException.Create('Communications worker has stopped');
    if FCommands.Count >= COMMAND_LIMIT then
      raise EInvalidOpException.Create('Communications command queue is full');
    Enqueue(ACommand, ckNormal, TGUID.Empty);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

{作用：追加通讯命令。使用位置：持锁的提交入口。
 实现方法：保留命令类别和会话标识。写入时间：2026-12-16 23:36。}
procedure TCommWorker.Enqueue(const ACommand: TCommCommand; AKind: TCommandKind;
  const AKey: TGUID);
var
  AItem: TCommandItem;
begin
  AItem.Command := ACommand;
  AItem.Kind := AKind;
  AItem.Key := AKey;
  FCommands.Add(AItem);
end;

{作用：合并远程鼠标移动。使用位置：Netel 观看窗口。
 实现方法：只覆盖同会话紧邻队尾的移动。写入时间：2026-12-16 23:36。}
procedure TCommWorker.SubmitMove(const AKey: TGUID; const ACommand: TCommCommand);
var
  AIndex: Integer;
  AItem: TCommandItem;
begin
  FLock.Acquire;
  try
    if Terminated then
      Exit;
    AIndex := FCommands.Count - 1;
    if AIndex >= 0 then
    begin
      AItem := FCommands[AIndex];
      if (AItem.Kind = ckMove) and IsEqualGUID(AItem.Key, AKey) then
      begin
        AItem.Command := ACommand;
        FCommands[AIndex] := AItem;
        Exit;
      end;
    end;
    if FCommands.Count >= COMMAND_LIMIT then
      Exit;
    Enqueue(ACommand, ckMove, AKey);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

{作用：按观看会话管理恢复入口。使用位置：通讯线程创建或结束观看时。
 实现方法：结束会话时同时取消其尚未处理的清理命令。写入时间：2026-12-16 23:49。}
procedure TCommWorker.SetRecoveryKeyActive(const AKey: TGUID; AActive: Boolean);
var
  AIndex: Integer;
  AItem: TCommandItem;
begin
  FLock.Acquire;
  try
    if AActive then
      FRecoveryKeys.AddOrSetValue(AKey, 0)
    else
    begin
      FRecoveryKeys.Remove(AKey);
      for AIndex := FCommands.Count - 1 downto 0 do
      begin
        AItem := FCommands[AIndex];
        if (AItem.Kind = ckRecovery) and IsEqualGUID(AItem.Key, AKey) then
        begin
          FCommands.Delete(AIndex);
          Break;
        end;
      end;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：保证关键输入未入队时仍能清理观看。使用位置：Netel 观看回调。
 实现方法：每个仍有效的会话在普通容量之外最多保留一个清理命令。写入时间：2026-12-16 23:36。}
procedure TCommWorker.SubmitRecovery(const AKey: TGUID; const ACommand: TCommCommand);
var
  AIndex: Integer;
  AItem: TCommandItem;
begin
  FLock.Acquire;
  try
    if Terminated or not FRecoveryKeys.ContainsKey(AKey) then
      Exit;
    for AIndex := FCommands.Count - 1 downto 0 do
    begin
      AItem := FCommands[AIndex];
      if (AItem.Kind = ckRecovery) and IsEqualGUID(AItem.Key, AKey) then
      begin
        AItem.Command := ACommand;
        FCommands[AIndex] := AItem;
        Exit;
      end;
    end;
    Enqueue(ACommand, ckRecovery, AKey);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

{作用：保证紧急暂停可提交。使用位置：Netel 紧急暂停热键。
 实现方法：单独保留一个位置，保持与先前命令的执行顺序。写入时间：2026-12-16 23:36。}
procedure TCommWorker.SubmitPause(const ACommand: TCommCommand);
var
  AItem: TCommandItem;
begin
  FLock.Acquire;
  try
    if Terminated then
      raise EInvalidOpException.Create('Communications worker has stopped');
    for AItem in FCommands do
      if AItem.Kind = ckPause then
        Exit;
    Enqueue(ACommand, ckPause, TGUID.Empty);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

{作用：请求本地数据库快照。使用位置：Peer 窗体打开或刷新时。
 实现方法：在通讯线程读库，将快照或错误发送给窗体。
 写入时间：2026-11-25 17:00。}
procedure TCommWorker.ReadPeerRows(const ADone: TPeerRowsReady);
begin
  Submit(
    {作用：执行读表。使用位置：通讯命令队列。
     实现方法：只在数据库所有者线程访问 Firebird。写入时间：2026-11-25 17:00。}
    procedure(const ACore: TP2PApplication)
    begin
      try
        DeliverPeerRows(ADone, ACore.ReadPeerRows, '');
      except
        on AError: Exception do
          DeliverPeerRows(ADone, nil, AError.Message);
      end;
    end);
end;

{作用：提交手动 WAN 查询。使用位置：Peer 窗体查询按钮。
 实现方法：由通讯线程登记任务，完成后排队通知窗体。
 写入时间：2026-11-25 17:00。}
procedure TCommWorker.QueryPeerList(const APeerId: string; const AEndpoint: TPeerEndpoint;
  const ADone: TPeerRowsReady);
begin
  Submit(
    {作用：安装查询任务。使用位置：通讯命令队列。
     实现方法：验证参数并注册完成回调。写入时间：2026-11-25 17:00。}
    procedure(const ACore: TP2PApplication)
    begin
      try
        ACore.BeginPeerListQuery(APeerId, AEndpoint,
          {作用：交付查询结果。使用位置：通讯所有者完成任务后。
           实现方法：将值快照排队给窗体。写入时间：2026-11-25 17:00。}
          procedure(const ARows: TArray<TStoredPeer>; const AError: string)
          begin
            DeliverPeerRows(ADone, ARows, AError);
          end);
      except
        on AError: Exception do
          DeliverPeerRows(ADone, nil, AError.Message);
      end;
    end);
end;

{作用：交付 Peer 表结果。使用位置：通讯线程。
 实现方法：队列与 Worker 关联，关闭时一并取消。写入时间：2026-11-25 17:00。}
procedure TCommWorker.DeliverPeerRows(const ADone: TPeerRowsReady;
  const ARows: TArray<TStoredPeer>; const AError: string);
begin
  TThread.Queue(Self,
    {作用：更新 Peer 窗口。使用位置：VCL 线程。
     实现方法：调用提交方提供的完成过程。写入时间：2026-11-25 17:00。}
    procedure
    begin
      ADone(ARows, AError);
    end);
end;

{作用：识别用户输入地址的 Peer GUID。使用位置：超级节点管理界面。
 实现方法：委托通讯所有者推进普通握手，将识别结果排队给主线程。
 写入时间：2026-12-13 06:01。}
procedure TCommWorker.IdentifySuperNode(const AEndpoint: TPeerEndpoint;
  const ADone: TSuperNodeIdentified);
begin
  Submit(
    {作用：登记识别请求。使用位置：通讯命令队列。
     实现方法：接收握手结果或输入错误。写入时间：2026-12-13 06:01。}
    procedure(const ACore: TP2PApplication)
    begin
      try
        ACore.BeginSuperNodeIdentification(AEndpoint,
          {作用：传递识别结果。使用位置：通讯所有者完成请求后。
           实现方法：将结果排队给界面。写入时间：2026-12-13 06:01。}
          procedure(const APeerId, AError: string)
          begin
            DeliverSuperNode(ADone, APeerId, AError);
          end);
      except
        on AError: Exception do
          DeliverSuperNode(ADone, '', AError.Message);
      end;
    end);
end;

{作用：向界面交付识别结果。使用位置：通讯所有者。
 实现方法：使用与 Worker 绑定的 VCL 回调队列。写入时间：2026-12-13 06:01。}
procedure TCommWorker.DeliverSuperNode(const ADone: TSuperNodeIdentified;
  const APeerId, AError: string);
begin
  TThread.Queue(Self,
    {作用：填写识别结果。使用位置：VCL 主线程。
     实现方法：调用界面提交的回调。写入时间：2026-12-13 06:01。}
    procedure
    begin
      ADone(APeerId, AError);
    end);
end;

{作用：提交超级节点保存或取消操作。使用位置：超级节点管理界面。
 实现方法：由通讯所有者更新持久化角色，向界面返回本地快照。
 写入时间：2026-12-13 06:01。}
procedure TCommWorker.SetSuperNode(const APeerId: string; const AEndpoint: TPeerEndpoint;
  AEnabled: Boolean; const ADone: TPeerRowsReady);
begin
  Submit(
    {作用：更新超级节点。使用位置：通讯命令队列。
     实现方法：交付最新 Peer 表或错误。写入时间：2026-12-13 06:01。}
    procedure(const ACore: TP2PApplication)
    begin
      try
        DeliverPeerRows(ADone, ACore.SetSuperNode(APeerId, AEndpoint, AEnabled), '');
      except
        on AError: Exception do
          DeliverPeerRows(ADone, nil, AError.Message);
      end;
    end);
end;

{作用：保存邀请并提示离线待同步。使用位置：主窗体邀请群成员。
 实现方法：在通讯线程提交邀请，成功后按当前连接状态向 VCL 报告。写入时间：2026-12-12 01:15。}
procedure TCommWorker.InviteToGroup(const AChatId, APeerId, APeerName: string;
  const ASaved: TProc<string>);
begin
  Submit(
    procedure(const ACore: TP2PApplication)
    var
      AText: string;
    begin
      ACore.InviteConversationMember(AChatId, APeerId);
      if ACore.Sessions.IsOnline(APeerId) then
        AText := Format('已添加「%s」，正在同步群状态', [APeerName])
      else
        AText := Format('「%s」当前离线，建立连接后同步群状态', [APeerName]);
      TThread.Queue(Self,
        procedure
        begin
          ASaved(AText);
        end);
    end);
end;

{ Purpose: Collect display data. Usage: Communications worker.
  Method: Publish immutable value arrays under a short lock. }
procedure TCommWorker.Publish(const ACore: TP2PApplication);
var
  AView: TCommView;
  ANotify: Boolean;
  AIndex: Integer;
  ARoster: TAccountRoster;
  ADevice: TAccountDevice;
  AChoice: TDeviceChoice;
begin
  AView := Default(TCommView);
  AView.LocalProfile := ACore.LocalProfile;
  if Assigned(ACore.Accounts) then
  begin
    ARoster := ACore.Accounts.Snapshot;
    AView.AccountId := ARoster.AccountId;
    AView.AccountManager := ACore.Accounts.IsManager;
    AView.AccountRevision := ARoster.Revision;
    AView.InviteId := ACore.Accounts.PendingId;
    AView.InviteNote := ACore.Accounts.PendingNote;
    AView.SentInvite := ACore.Accounts.Outgoing;
    AView.AccountStatus := ACore.Accounts.DeviceStatus;
    for ADevice in ARoster.Devices do
      if ADevice.PeerId <> AView.LocalProfile.PeerId then
      begin
        AChoice.Peer := ADevice.PeerId;
        AChoice.Certificate := ADevice.CertificateId;
        AChoice.Token := ACore.Accounts.DeviceToken(AChoice.Peer);
        AChoice.Member := ADevice.Role = ACCOUNT_DEVICE_MEMBER;
        AChoice.Online := ACore.DeviceOnline(AChoice.Peer);
        AChoice.LabelText := ADevice.Name + '  ·  ' + Copy(AChoice.Peer, 31, 7);
        if AChoice.Online then
          AChoice.LabelText := AChoice.LabelText + '  ·  在线'
        else
          AChoice.LabelText := AChoice.LabelText + '  ·  离线或未认证';
        AView.AccountDevices := AView.AccountDevices + [AChoice];
      end;
  end;
  AView.CanPublishUpdate := ACore.CanPublishUpdate;
  AView.UiState := FInitialUiState;
  AView.ProfileVersion := ACore.ProfileVersion;
  if AView.ProfileVersion <> FView.ProfileVersion then
    AView.FriendProfiles := ACore.FriendProfiles
  else
    AView.FriendProfiles := FView.FriendProfiles;
  AView.ChatBubbleVariants := ACore.Settings.ChatBubbleVariants;
  AView.DiscoveryServer := ACore.DiscoveryServerEndpoint;
  AView.WorkingParameters := ACore.WorkingParameters;
  AView.Version := ACore.ConversationVersion;
  AView.Contacts := ACore.Chat.Contacts;
  SetLength(AView.PeerLinks, Length(AView.Contacts));
  for AIndex := 0 to High(AView.Contacts) do
    AView.PeerLinks[AIndex] := ACore.PeerLink(AView.Contacts[AIndex]);
  AView.Chats := ACore.ConversationViews;
  if Assigned(ACore.Accounts) then
    AView.InactivePeers := ACore.Accounts.InactivePeers;
  AView.FriendRequests := ACore.Chat.FriendRequests;
  AView.Files := ACore.Files.Snapshot;
{$IFDEF NETEL_RATE_TEST}
  ACore.SampleTestRates(AView.Files);
{$ENDIF}
  AView.Stable := ACore.StableStats.Snapshot;
  FLock.Acquire;
  try
    FView := AView;
    ANotify := not FViewQueued;
    FViewQueued := True;
  finally
    FLock.Release;
  end;
  if ANotify then
    TThread.Queue(Self, Display);
end;

{ Purpose: Refresh the subscriber. Usage: A queued VCL callback.
  Method: Clear the pending flag before invoking the current display handler. }
procedure TCommWorker.Display;
begin
  FLock.Acquire;
  try
    FViewQueued := False;
  finally
    FLock.Release;
  end;
  if Assigned(FOnView) then
    FOnView(Self);
end;

{ Purpose: Read the latest values. Usage: VCL snapshot callback.
  Method: Copy the snapshot references without touching protocol state. }
function TCommWorker.Snapshot: TCommView;
begin
  FLock.Acquire;
  try
    Result := FView;
  finally
    FLock.Release;
  end;
end;

{ Purpose: Deliver an error to the UI. Usage: A command or protocol step fails.
  Method: Queue a value-only callback owned by this worker. }
procedure TCommWorker.Report(const AText: string);
begin
  TThread.Queue(Self,
    procedure
    begin
      if Assigned(FOnError) then
        FOnError(AText);
    end);
end;

{作用：投递非致命文件提示。使用位置：文件模块报告索引故障或保留路径。
 实现方法：通过独立界面回调传递提示，保持通讯工作者运行。写入时间：2026-12-18 15:30。}
procedure TCommWorker.ReportFileNotice(const AText: string);
begin
  TThread.Queue(Self,
    procedure
    begin
      if Assigned(FOnFileNotice) then
        FOnFileNotice(AText);
    end);
end;

{作用：排队传递入站画板操作。使用位置：聊天服务画板回调。
 实现方法：以受管理的值记录交给 VCL 线程。写入时间：2026-12-01 14:10。}
procedure TCommWorker.QueueIncomingBoard(const AChatId: string;
  const AOperation: TBoardOperation);
begin
  TThread.Queue(Self,
    {作用：交付画板操作。使用位置：VCL 消息队列。
     实现方法：由当前订阅者按会话分发。写入时间：2026-12-01 14:10。}
    procedure
    begin
      if Assigned(FOnIncomingBoard) then
        FOnIncomingBoard(AChatId, AOperation);
    end);
end;

{作用：排队传递新入站消息。使用位置：聊天服务保存消息后的回调。
 实现方法：只交付会话 ID，由 Worker 管理队列生命周期。写入时间：2026-11-30 12:00。}
procedure TCommWorker.QueueIncomingChat(const AChatId: string);
begin
  TThread.Queue(Self,
    procedure
    begin
      if Assigned(FOnIncomingChat) then
        FOnIncomingChat(AChatId);
    end);
end;

{作用：排队传递入群事件。使用位置：群状态保存后的通讯线程回调。
 实现方法：将会话 ID 和群名交给 VCL 主线程。写入时间：2026-12-12 01:07。}
procedure TCommWorker.QueueGroupJoined(const AChatId, ATitle: string);
begin
  TThread.Queue(Self,
    procedure
    begin
      if Assigned(FOnGroupJoined) then
        FOnGroupJoined(AChatId, ATitle);
    end);
end;

{ Purpose: Wait for a command, UDP input or the next protocol deadline.
  Usage: Between communications rounds. Method: Use a local high-resolution timer when available. }
procedure TCommWorker.WaitForWork(ATimer, ALocalRead: THandle; ADelay: Cardinal);
var
  ADue: Int64;
  AHandles: array[0..2] of THandle;
  ACount: Cardinal;
begin
  if ADelay = 0 then
    Exit;
  ADue := -Int64(ADelay) * 10000;
  AHandles[0] := FWake.Handle;
  ACount := 1;
  if ALocalRead <> 0 then
  begin
    AHandles[ACount] := ALocalRead;
    Inc(ACount);
  end;
  if (ATimer <> 0) and SetWaitableTimer(ATimer, ADue, 0, nil, nil, False) then
  begin
    AHandles[ACount] := ATimer;
    Inc(ACount);
    ADelay := INFINITE;
  end;
  if WaitForMultipleObjects(ACount, @AHandles[0], False, ADelay) = WAIT_FAILED then
    RaiseLastOSError;
end;

{作用：推进通讯应用及业务。使用位置：通讯线程入口。
 实现方法：处理命令和网络任务，按界面刷新频率发布快照。写入时间：2026-12-20 20:23（补注）。}
procedure TCommWorker.Execute;
var
  ACore: TP2PApplication;
  ACommand: TCommCommand;
  AFinalUiState, AStage: string;
  ALastView, ANow, AReportAfter: UInt64;
  AIndex: Integer;
  AHasCommands, AFileSubmitted: Boolean;
  ATimer: THandle;
begin
  try
    ACore := TP2PApplication.Create(FConfig, nil, True, FWake, True, True, True, FAppVersion,
      FEnableAccounts);
    ATimer := CreateWaitableTimerEx(nil, nil, WaitableTimerHighResolution, Winapi.Windows.SYNCHRONIZE or TimerModifyState);
    try
      ACore.Files.SetRemovalNotice(ReportFileNotice);
      ACore.Chat.SetIncomingChatHandler(QueueIncomingChat);
      ACore.Chat.SetGroupJoinedHandler(QueueGroupJoined);
      ACore.Chat.SetIncomingBoardHandler(QueueIncomingBoard);
      ACore.WakeOnReceive(FWake);
      if Assigned(FOwner) and not Terminated then
        FOwner.Pump(ACore, Self);
      if FUseNetelUiState then
        FInitialUiState := ACore.LoadNetelUiState(FConfig);
      ACore.SaveRuntimeParameters;
      Publish(ACore);
      ALastView := GetTickCount64;
      AReportAfter := 0;
      while not Terminated do
      begin
        try
          AStage := '执行界面命令';
          for AIndex := 1 to 16 do
          begin
            FLock.Acquire;
            try
              if Terminated or (FCommands.Count = 0) then
                Break;
              ACommand := FCommands[0].Command;
              FCommands.Delete(0);
            finally
              FLock.Release;
            end;
            try
              ACommand(ACore);
            except
              on AError: Exception do
                Report(AError.Message);
            end;
            ACommand := nil;
          end;
          if Terminated then
            Break;
          AStage := '聊天与会话';
          ACore.Chat.Pump;
          AStage := 'Peer 寻址及共享服务';
          ACore.PumpPeerList;
          AStage := 'Netel 通讯服务';
          if Assigned(FOwner) then
            FOwner.Pump(ACore, Self);
          AStage := '文件传输';
          AFileSubmitted := ACore.Files.Pump;
          ANow := GetTickCount64;
          AStage := '发布界面快照';
          if ANow - ALastView >= 100 then
          begin
            Publish(ACore);
            ALastView := ANow;
          end;
          FLock.Acquire;
          try
            AHasCommands := FCommands.Count > 0;
          finally
            FLock.Release;
          end;
          AStage := '等待通讯事件';
          // 下轮 Session.Pump 会转发刚入队的文件块。
          if not AHasCommands and not AFileSubmitted and not Terminated then
            WaitForWork(ATimer, ACore.SessionNode.LocalReadEvent, ACore.WaitTime(50));
        except
          on AError: Exception do
          begin
            ANow := GetTickCount64;
            if ANow >= AReportAfter then
            begin
              AReportAfter := ANow + WORKER_EXCEPTION_REPORT_MS;
              try
                Report(Format('通讯线程在「%s」阶段出错（%s）：%s',
                  [AStage, AError.ClassName, AError.Message]));
              except
                // 诊断队列不可用时仍执行退避。
              end;
            end;
            FStopWake.WaitFor(WORKER_EXCEPTION_BACKOFF_MS);
          end;
        end;
      end; //while
      ACore.NotifyDisconnect;
      ACore.SaveRuntimeParameters;
{$IFDEF NETEL_RATE_TEST}
      ACore.SampleTestRates(ACore.Files.Snapshot, True);
{$ENDIF}
      FLock.Acquire;
      try
        AFinalUiState := FFinalUiState;
      finally
        FLock.Release;
      end;
      if AFinalUiState <> '' then
        try
          ACore.SaveNetelUiState(AFinalUiState);
        except
          on AError: Exception do
            OutputDebugString(PChar(AError.Message));
        end;
    finally
      try
        if Assigned(FOwner) then
          FOwner.Stop;
      finally
        FOwner := nil;
        if ATimer <> 0 then
          CloseHandle(ATimer);
        ACore.Free;
      end;
    end;
  except
    on AError: Exception do
    begin
      RequestStop;
      Report(AError.Message);
    end;
  end;
end;

end.
