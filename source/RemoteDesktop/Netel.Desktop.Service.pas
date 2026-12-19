unit Netel.Desktop.Service;

interface

uses
  System.SysUtils, System.Types, System.Generics.Collections, System.SyncObjs, Winapi.Windows,
  P2P.Application, P2P.Comm.Intf,
  P2P.Desktop.Access, P2P.Desktop.Grants, P2P.Desktop.Wire, P2P.Desktop.MediaWorker, P2P.Desktop.Types,
  P2P.Desktop.Input, P2P.Desktop.Displays, P2P.Desktop.Stream.Intf;

type
  TDesktopNoticeKind = (dnOffer, dnRequest, dnWatching, dnEnded, dnStatus, dnMode, dnGroupAvailable,
    dnGrant, dnChat);
  TDesktopNotice = record
    Kind: TDesktopNoticeKind;
    Peer, Text, ChatId: string;
    Id: TGUID;
    Group: TGUID;
    Mode: TDesktopAccessMode;
    Codec: TDesktopStreamCodec;
    Source: TSize;
    PeerActs: Boolean;
  end;

  TDesktopNoticeHandler = procedure(const ANotice: TDesktopNotice) of object;
  TDesktopGrantChanged = procedure(const APeer: string) of object;
  TDesktopFrameHandler = procedure(const AId: TGUID; const AFrame: TDesktopFrame) of object;

  TNetelDesktopService = class
  private type
    TPendingKind = (dpOffered, dpOfferReceived, dpRequested, dpRequestReceived, dpGroup);
    TPending = record
      Peer, DisplayId: string;
      Proof, Expires: UInt64;
      Kind: TPendingKind;
      Group: TGUID;
      Upgrade: TGUID;
      Mode: TDesktopAccessMode;
      Codec: TDesktopStreamCodec;
      Continuous: Boolean;
    end;
    IMediaGeneration = interface
      procedure Cancel;
      function Cancelled: Boolean;
    end;
    TMediaGeneration = class(TInterfacedObject, IMediaGeneration)
    private
      FCancelled: Integer;
    public
      procedure Cancel;
      function Cancelled: Boolean;
    end;
    TMediaTicket = class(TInterfacedObject, ICommSendTicket)
    private
      FGeneration: IMediaGeneration;
      FState: Integer;
    public
      constructor Create(const AGeneration: IMediaGeneration);
      function Cancelled: Boolean;
      function State: TCommSendState;
      procedure Complete(ADelivered: Boolean);
    end;
    TMediaSubmission = record
      Ticket: ICommSendTicket;
      Bytes: Integer;
      EnqueuedAt: UInt64;
    end;
    TReceivedMedia = record
      Payload: TBytes;
      EnqueuedAt: UInt64;
    end;
    TStream = class
      Peer: string;
      Proof, LastSeen, LastSent, LastWork, FrameDeadline: UInt64;
      LastSource, ControlDeadline: UInt64;
      LastRefinementSource: UInt64;
      StatSince, MediaBytes, WorkUs, WorkCount, FrameCount: UInt64;
      RateStartedAt, TotalMediaBytes: UInt64;
      Group: TGUID;
      Lease: TDesktopAccessLease;
      MediaId: TGUID;
      Worker: TDesktopMediaWorker;
      Input: TDesktopInput;
      Assembly: TDesktopAssembly;
      Payload: TBytes;
      Sequence, InputSequence: Cardinal;
      RefinementSequence: Cardinal;
      InputWindow: UInt64;
      InputCount: Integer;
      RecoveryCount: Integer;
      AppliedSettings: TDesktopEncoderParameters;
      Source: TSize;
      Display: TDesktopDisplay;
      Offset: Integer;
      Awaiting, AckPending, Recovering, RecoveryPending: Boolean;
      StartedNotified: Boolean;
      Codec: TDesktopStreamCodec;
      Continuous, MediaStartPending, PictureReady: Boolean;
      KeyOnly, KeyInProgress, KeySubmitted: Boolean;
      FastKeys: Integer;
      Generation: IMediaGeneration;
      StartTicket: ICommSendTicket;
      Outstanding: TList<TMediaSubmission>;
      OutstandingBytes: Integer;
      KeyStarted, LastMediaProgress, PayloadSince, DecodeStarted: UInt64;
      DecodeQueue: TQueue<TReceivedMedia>;
      DecodeBytes: Integer;
      LiveSettings, AppliedLiveSettings, RejectedLiveSettings: TDesktopEncoderParameters;
      destructor Destroy; override;
    end;
  private
    FCore: TP2PApplication;
    FOwnerWake: TEvent;
    FAccess: TDesktopAccess;
    FPending: TDictionary<TGUID, TPending>;
    FHosted, FWatching: TObjectDictionary<TGUID, TStream>;
    FRetired: TObjectList<TDesktopMediaWorker>;
    FLoaded: TDictionary<TGUID, Byte>;
    FGrantChanged: TDesktopGrantChanged;
    FGroupAnnounced: TDictionary<string, UInt64>;
    FNotice: TDesktopNoticeHandler;
    FFrame: TDesktopFrameHandler;
    FGroup: TGUID;
    FGroupDisplayId: string;
    FHostedDisplay: TDesktopDisplay;
    FCapture: TDesktopMediaWorker;
    FLastFrame: TDesktopFrame;
    FLastDelta: TDesktopFrame;
    FLastCapture: UInt64;
    FLastCaptureTime: Int64;
    FLastChange: UInt64;
    FIdleConfirmed: Boolean;
    FLastGroupNotice: UInt64;
    FCaptureStatSince, FCaptureReadback, FCaptureFrames, FCaptureWorkUs: UInt64;
    FAvailable, FPaused: Boolean;
    procedure Receive(const APeer: string; AProof: UInt64; AMedia: Boolean; const APayload: TBytes);
    procedure ReceiveControl(const APeer: string; AProof: UInt64; const AControl: TDesktopControl);
    procedure ReceiveMedia(const APeer: string; AProof: UInt64; const APayload: TBytes);
    function GetProof(const APeer: string; out AProof: TDesktopPeerProof): Boolean;
    function InGroup(const AGroup: TGUID; const APeer: string): Boolean;
    function Send(const APeer: string; AProof: UInt64; AKind: TDesktopCommand;
      const AId, AGroup: TGUID; AMode: TDesktopAccessMode; ASeq: Cardinal = 0;
      AX: Integer = 0; AY: Integer = 0; AStopReason: TDesktopStopReason = dsUnspecified;
      AValue: Integer = 0; const ATicket: ICommSendTicket = nil): Boolean;
    procedure Notify(AKind: TDesktopNoticeKind; const APeer, AText: string;
      const AId: TGUID; AMode: TDesktopAccessMode = damView; AX: Integer = 0; AY: Integer = 0;
      ACodec: TDesktopStreamCodec = dcH264);
    procedure NotifyChat(const APeer, AText: string; const AGroup: TGUID; APeerActs: Boolean = False);
    procedure Status;
    function BeginRequest(const APeer: string; AKind: TPendingKind;
      const AGroup: TGUID; AMode: TDesktopAccessMode;
      const ADisplayId: string = DESKTOP_PRIMARY_DISPLAY;
      ACodec: TDesktopStreamCodec = dcH264): TGUID;
    procedure Approve(const AId: TGUID; const APending: TPending; AMode: TDesktopAccessMode);
    procedure StartHost(const AId: TGUID; const APending: TPending; const ALease: TDesktopAccessLease);
    procedure StartViewer(const APending: TPending; const AControl: TDesktopControl);
    function IsLegacyViewReplacement(AStream: TStream): Boolean;
    procedure StopStream(ATable: TObjectDictionary<TGUID, TStream>; const AId: TGUID;
      const AReason: string; AContactRemote: Boolean = True;
      AStopReason: TDesktopStopReason = dsUnspecified; APeerActs: Boolean = False);
    procedure PumpStream(AStream: TStream; AHost: Boolean; ANow: UInt64);
    procedure PumpContinuousHost(AStream: TStream; ANow: UInt64);
    procedure PumpContinuousViewer(AStream: TStream; ANow: UInt64);
    procedure BeginContinuousMedia(AStream: TStream; const AMediaId: TGUID);
    procedure ResetContinuousHost(AStream: TStream; ANow: UInt64; const AReason: string = '');
    procedure ReceiveContinuousPart(AStream: TStream; const APayload: TBytes);
    function QueueMedia(AStream: TStream; const APayload: TBytes; ANow: UInt64): Boolean;
    function SettleMedia(AStream: TStream; ANow: UInt64; out AOldest: UInt64): Boolean;
    procedure NotifyHostStarted(AStream: TStream);
    procedure QueueRefinement(AStream: TStream; var AResult: TDesktopMediaResult);
    procedure RequestRecovery(AStream: TStream);
    procedure ResetHostMedia(AStream: TStream);
    procedure ResetViewerMedia(AStream: TStream; const AMediaId: TGUID);
    procedure PumpCapture(ANow: UInt64);
    procedure AnnounceGroup(ANow: UInt64);
    procedure AnnounceGroupEnd;
    procedure FinishGroupWatchRequest(const AGroup: TGUID);
    procedure LogStream(AStream: TStream; AHost: Boolean; ANow: UInt64; AFinal: Boolean);
    procedure LogCapture(ANow: UInt64; AFinal: Boolean);
    procedure Retire(var AWorker: TDesktopMediaWorker);
    procedure ReceiveInput(AStream: TStream; const AControl: TDesktopControl);
    procedure Downgrade(AStream: TStream; AViewerEnded: Boolean = False);
    procedure SaveGrantRecord(const AGrant: TDesktopAccessGrant);
  public
    constructor Create(const ACore: TP2PApplication; ANotice: TDesktopNoticeHandler;
      AFrame: TDesktopFrameHandler; AOwnerWake: TEvent = nil);
    destructor Destroy; override;
    procedure Offer(const APeer: string; AMode: TDesktopAccessMode;
      const ADisplayId: string = DESKTOP_PRIMARY_DISPLAY; ACodec: TDesktopStreamCodec = dcH264);
    procedure Request(const APeer: string; AMode: TDesktopAccessMode;
      ACodec: TDesktopStreamCodec = dcH264);
    procedure Respond(const AId: TGUID; AAccept: Boolean; AMode: TDesktopAccessMode;
      const ADisplayId: string = DESKTOP_PRIMARY_DISPLAY);
    procedure ShareGroup(const AGroup: string;
      const ADisplayId: string = DESKTOP_PRIMARY_DISPLAY);
    procedure WatchGroup(const AGroup: string; ACodec: TDesktopStreamCodec = dcH264);
    procedure RemoveGroupViewer(const APeer: string);
    procedure CloseViewer(const AId: TGUID);
    procedure RequestViewerControl(const AId: TGUID);
    procedure SendInputEvent(const AId: TGUID; AKind: TDesktopInputKind; AX, AY, AValue: Integer);
    procedure ReleaseInput(const AId: TGUID);
    procedure EndViewerControl(const AId: TGUID);
    procedure EndHostControl;
    procedure StopSharing(AStopReason: TDesktopStopReason = dsHostStopped);
    procedure Pause(APause: Boolean);
    function GrantRows: TArray<TDesktopGrantRow>;
    procedure SaveUnattendedGrant(const AGrant: TDesktopAccessGrant);
    property OnGrantChanged: TDesktopGrantChanged write FGrantChanged;
    procedure SaveGrant(const APeer: string; AMode: TDesktopAccessMode; AHours: Integer;
      const ADisplayId: string = DESKTOP_PRIMARY_DISPLAY);
    procedure DescribeGrant(const APeer: string);
    procedure RevokeGrant(const APeer: string; ANotify: Boolean = True);
    procedure Pump;
  end;

implementation

uses
  System.DateUtils, P2P.Chat.Intf, P2P.DirectChatSession, P2P.FirebirdStore, P2P.Settings,
  P2P.Desktop.H264.Encoder, P2P.Desktop.H264, System.Math;

const
  H264_NATIVE_DETAIL = 1;
  MAX_DESKTOP_STREAMS = 8;
  MAX_DESKTOP_PENDING = 32;
  DESKTOP_INVITE_MS = 30000;
  DESKTOP_HEARTBEAT_MS = 1000;
  DESKTOP_TIMEOUT_MS = 6000;
  DESKTOP_FRAME_TIMEOUT_MS = 12000;
  DESKTOP_RECOVERY_LIMIT = 2;
  DESKTOP_STATS_INTERVAL_MS = 5000;
  DESKTOP_CAPTURE_INTERVAL_MS = 100;
  DESKTOP_IDLE_REFRESH_MS = 1000;
  DESKTOP_IDLE_REFRESH_MAX_BYTES = 512 * 1024;
  DESKTOP_CONTROL_MS = 15 * 60 * 1000;
  DESKTOP_LIVE_CAPTURE_WAIT_MS = 50;
  DESKTOP_LIVE_FEED_BYTES = 128 * 1024;
  DESKTOP_LIVE_WINDOW_BYTES = 256 * 1024;
  DESKTOP_LIVE_DELAY_MS = 600;
  DESKTOP_LIVE_STALL_MS = 4000;
  DESKTOP_LIVE_FAST_KEYS = 2;
  DESKTOP_LIVE_DECODE_FRAMES = 4;
  DESKTOP_LIVE_DECODE_BYTES = 2 * 1024 * 1024;
  DESKTOP_LIVE_RESYNC_INTERVAL_MS = 1000;

{作用：读取项目使用的 GUID 字符串。使用位置：本机及当前连接的标识转换。
 实现方法：将 Delphi 转换失败作为无效标识。写入时间：2026-12-10 11:27。}
function TryStringToGUID(const AText: string; out AValue: TGUID): Boolean;
begin
  AValue := TGUID.Empty;
  try
    AValue := StringToGUID(AText);
    Result := not IsEqualGUID(AValue, TGUID.Empty);
  except
    on EConvertError do
      Result := False;
  end;
end;

{作用：查询当前输入桌面。使用位置：批准、发送以及本机锁屏检测。
 实现方法：确认可打开当前输入桌面且名称为 Default。写入时间：2026-12-10 11:27。}
function InteractiveDesktopAvailable: Boolean;
var
  ADesktop: HDESK;
  AName: array[0..127] of Char;
  ALength: DWORD;
begin
  Result := False;
  ADesktop := OpenInputDesktop(0, False, DESKTOP_READOBJECTS);
  if ADesktop = 0 then
    Exit;
  try
    Result := GetUserObjectInformation(ADesktop, UOI_NAME, @AName[0],
      SizeOf(AName), ALength) and SameText(PChar(@AName[0]), 'Default');
  finally
    CloseDesktop(ADesktop);
  end;
end;

{作用：撤销旧代次待提交的可靠业务块。使用位置：切换媒体代次或关闭分享。
 实现方法：发布取消标记，由 Stable 调度在认领前检查。写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.TMediaGeneration.Cancel;
begin
  TInterlocked.Exchange(FCancelled, 1);
end;

{作用：读取代次取消状态。使用位置：Stable 入口及可靠认领边界。
 实现方法：原子读取通讯线程发布的取消标记。写入时间：2026-12-19 01:41。}
function TNetelDesktopService.TMediaGeneration.Cancelled: Boolean;
begin
  Result := TInterlocked.CompareExchange(FCancelled, 0, 0) <> 0;
end;

{作用：创建一份传输结算凭据。使用位置：连续画面分片或开始命令提交前。
 实现方法：持有取消代次引用，凭据本身只结算一次。写入时间：2026-12-19 01:41。}
constructor TNetelDesktopService.TMediaTicket.Create(const AGeneration: IMediaGeneration);
begin
  inherited Create;
  FGeneration := AGeneration;
end;

{作用：判断完整块能否被取消。使用位置：Stable 认领之前。
 实现方法：读取对应媒体代次的取消标记。写入时间：2026-12-19 01:41。}
function TNetelDesktopService.TMediaTicket.Cancelled: Boolean;
begin
  Result := Assigned(FGeneration) and FGeneration.Cancelled;
end;

{作用：读取业务块的可靠交付结算。使用位置：通讯线程回收媒体额度。
 实现方法：原子读取待定、成功或失败状态。写入时间：2026-12-19 01:41。}
function TNetelDesktopService.TMediaTicket.State: TCommSendState;
begin
  Result := TCommSendState(TInterlocked.CompareExchange(FState, 0, 0));
end;

{作用：发布完整块的发送结果。使用位置：会话管理器消费 Stable 的交付或失败事件。
 实现方法：首个终态生效，避免退役与迟到的交付重复结算。写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.TMediaTicket.Complete(ADelivered: Boolean);
var
  AState: TCommSendState;
begin
  if ADelivered then
    AState := cssDelivered
  else
    AState := cssFailed;
  TInterlocked.CompareExchange(FState, Ord(AState), Ord(cssPending));
end;

{作用：释放会话持有的媒体资源。使用位置：通讯服务清除流状态。
 实现方法：撤销待发代次并释放仍由本对象拥有的工作者及缓冲。写入时间：2026-12-10 11:27。}
destructor TNetelDesktopService.TStream.Destroy;
begin
  if Assigned(Generation) then
    Generation.Cancel;
  Outstanding.Free;
  DecodeQueue.Free;
  Input.Free;
  Worker.Free;
  Assembly.Free;
  inherited Destroy;
end;

{作用：装配 Netel 远程桌面业务。使用位置：通讯线程首次运行。
 实现方法：接线认证收包回调，建立按会话分离的有界工作表。写入时间：2026-12-10 11:27。}
constructor TNetelDesktopService.Create(const ACore: TP2PApplication;
  ANotice: TDesktopNoticeHandler; AFrame: TDesktopFrameHandler; AOwnerWake: TEvent);
begin
  inherited Create;
  FCore := ACore;
  FOwnerWake := AOwnerWake;
  FNotice := ANotice;
  FFrame := AFrame;
  FAccess := TDesktopAccess.Create;
  FPending := TDictionary<TGUID, TPending>.Create;
  FHosted := TObjectDictionary<TGUID, TStream>.Create([doOwnsValues]);
  FWatching := TObjectDictionary<TGUID, TStream>.Create([doOwnsValues]);
  FRetired := TObjectList<TDesktopMediaWorker>.Create;
  FLoaded := TDictionary<TGUID, Byte>.Create;
  FGroupAnnounced := TDictionary<string, UInt64>.Create;
  FCore.SessionNode.DesktopReceiver := Receive;
end;

{作用：结束所有本机桌面业务。使用位置：Netel 通讯线程退出。
 实现方法：先断开收包，再释放流、后台任务及权限表。写入时间：2026-12-10 11:27。}
destructor TNetelDesktopService.Destroy;
var
  AStream: TStream;
  ANow: UInt64;
begin
  FCore.SessionNode.DesktopReceiver := nil;
  ANow := GetTickCount64;
  if Assigned(FHosted) then
    for AStream in FHosted.Values do
    begin
      FreeAndNil(AStream.Input);
      LogStream(AStream, True, ANow, True);
    end;
  if Assigned(FWatching) then
    for AStream in FWatching.Values do
      LogStream(AStream, False, ANow, True);
  LogCapture(ANow, True);
  FCapture.Free;
  FPending.Free;
  FWatching.Free;
  FHosted.Free;
  FRetired.Free;
  FLoaded.Free;
  FGroupAnnounced.Free;
  FAccess.Free;
  inherited Destroy;
end;

{作用：形成当前 Peer 的本地认证事实。使用位置：所有桌面会话的准入与运行时复核。
 实现方法：从现有身份通道提取连接代次并查询本机好友登记。写入时间：2026-12-10 11:27。}
function TNetelDesktopService.GetProof(const APeer: string; out AProof: TDesktopPeerProof): Boolean;
begin
  AProof := Default(TDesktopPeerProof);
  if not TryStringToGUID(APeer, AProof.PeerId) then
    Exit(False);
  AProof.ConnectionProof := FCore.SessionNode.DesktopProof(APeer, AProof.PublicKey);
  Result := AProof.ConnectionProof <> 0;
  AProof.Authenticated := Result;
  AProof.Encrypted := Result;
  AProof.IsFriend := Result and FCore.IsVerifiedFriend(APeer);
end;

{作用：核对群聊当前成员。使用位置：加入和发送前。
 实现方法：读取通讯所有者持有的群快照并同时确认本机仍在群中。
 写入时间：2026-12-10 11:27。}
function TNetelDesktopService.InGroup(const AGroup: TGUID; const APeer: string): Boolean;
var
  AChat: TChatInfo;
  AMember: string;
  AHasLocal, AHasPeer: Boolean;
begin
  for AChat in FCore.Chat.Chats do
    if AChat.IsGroup and not AChat.Closed and SameText(AChat.Id, GUIDToString(AGroup)) then
    begin
      AHasLocal := False;
      AHasPeer := False;
      for AMember in AChat.Members do
      begin
        AHasLocal := AHasLocal or SameText(AMember, FCore.Chat.LocalId);
        AHasPeer := AHasPeer or SameText(AMember, APeer);
      end;
      Exit(AHasLocal and AHasPeer);
    end;
  Result := False;
end;

{作用：发送与身份绑定的桌面控制消息。使用位置：桌面业务状态转换。
 实现方法：用固定版本编码交给 Session 0。写入时间：2026-12-10 11:27。}
function TNetelDesktopService.Send(const APeer: string; AProof: UInt64;
  AKind: TDesktopCommand; const AId, AGroup: TGUID; AMode: TDesktopAccessMode;
  ASeq: Cardinal; AX, AY: Integer; AStopReason: TDesktopStopReason; AValue: Integer;
  const ATicket: ICommSendTicket): Boolean;
var
  AControl: TDesktopControl;
begin
  AControl := Default(TDesktopControl);
  AControl.Kind := Ord(AKind);
  AControl.Detail := Ord(AStopReason);
  if AKind in [dwOffer, dwAccept, dwRequest, dwWatchGroup, dwStarted] then
    AControl.Detail := H264_NATIVE_DETAIL;
  AControl.Id := AId;
  AControl.GroupId := AGroup;
  AControl.Mode := Ord(AMode);
  AControl.Sequence := ASeq;
  AControl.X := AX;
  AControl.Y := AY;
  AControl.Value := AValue;
  Result := FCore.SessionNode.TrySendDesktop(APeer, AProof, False, EncodeDesktopControl(AControl),
    False, ATicket);
end;

{作用：发送本机会话提示。使用位置：分享、观看与授权的状态变化。
 实现方法：将文字和对应的 Peer 或群快照交给 VCL，不经过聊天通讯。
 写入时间：2026-12-10 18:16。}
procedure TNetelDesktopService.NotifyChat(const APeer, AText: string; const AGroup: TGUID;
  APeerActs: Boolean);
var
  ANotice: TDesktopNotice;
begin
  ANotice := Default(TDesktopNotice);
  ANotice.Kind := dnChat;
  ANotice.Peer := APeer;
  ANotice.Text := AText;
  ANotice.Group := AGroup;
  ANotice.PeerActs := APeerActs;
  if not IsEqualGUID(AGroup, TGUID.Empty) then
    ANotice.ChatId := GUIDToString(AGroup)
  else if APeer <> '' then
    ANotice.ChatId := TDirectChatSession.SharedId(FCore.Chat.LocalId, APeer);
  if Assigned(FNotice) then
    FNotice(ANotice);
end;

{作用：把桌面状态交给组装层。使用位置：邀请、会话和错误状态变化。
 实现方法：以值快照发送带 Peer 和会话 ID 的事件。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Notify(AKind: TDesktopNoticeKind; const APeer, AText: string;
  const AId: TGUID; AMode: TDesktopAccessMode; AX, AY: Integer; ACodec: TDesktopStreamCodec);
var
  ANotice: TDesktopNotice;
begin
  ANotice := Default(TDesktopNotice);
  ANotice.Kind := AKind;
  ANotice.Peer := APeer;
  ANotice.Text := AText;
  ANotice.Id := AId;
  ANotice.Mode := AMode;
  ANotice.Codec := ACodec;
  ANotice.Source.cx := AX;
  ANotice.Source.cy := AY;
  if Assigned(FNotice) then
    FNotice(ANotice);
end;

{作用：发布本机分享状态。使用位置：建立、关闭、暂停和恢复。
 实现方法：从本机实际流数和群分享状态生成主窗体所需快照。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Status;
var
  AText, ADisplayName: string;
  AStream: TStream;
  AController: string;
begin
  AText := '';
  AController := '';
  if FPaused then
    AText := '远程访问已暂停'
  else if (FHosted.Count > 0) or not IsEqualGUID(FGroup, TGUID.Empty) then
  begin
    ADisplayName := FHostedDisplay.Name;
    if ADisplayName = '' then
      ADisplayName := '已选显示器';
    AText := Format('正在分享 %s，%d 位观看者', [ADisplayName, FHosted.Count]);
    for AStream in FHosted.Values do
      if AStream.Lease.Mode = damControl then
      begin
        AController := AStream.Peer;
        Break;
      end;
  end;
  Notify(dnStatus, AController, AText, FGroup);
end;

{作用：向指定 Peer 创建邀请或访问请求。使用位置：本机菜单。
 实现方法：记录随机请求、当前认证代次及期限后发送。写入时间：2026-12-10 11:27。}
function TNetelDesktopService.BeginRequest(const APeer: string; AKind: TPendingKind;
  const AGroup: TGUID; AMode: TDesktopAccessMode; const ADisplayId: string;
  ACodec: TDesktopStreamCodec): TGUID;
var
  AProof: TDesktopPeerProof;
  AId: TGUID;
  ACommand: TDesktopCommand;
  APending: TPending;
begin
  Result := TGUID.Empty;
  APending := Default(TPending);
  if (FPending.Count >= MAX_DESKTOP_PENDING) or not GetProof(APeer, AProof) or
    ((AKind <> dpGroup) and not AProof.IsFriend) then
  begin
    if AKind <> dpGroup then
      NotifyChat(APeer, '需要在线且身份已验证的好友', AGroup);
    Exit;
  end;
  if CreateGUID(AId) <> 0 then
    Exit;
  case AKind of
    dpOffered: ACommand := dwOffer;
    dpGroup: ACommand := dwWatchGroup;
  else
    ACommand := dwRequest;
  end;
  if ACodec = dcJpeg then
    case ACommand of
      dwOffer: ACommand := dwOfferJpeg;
      dwWatchGroup: ACommand := dwWatchGroupJpeg;
      dwRequest: ACommand := dwRequestJpeg;
    end;
  APending.Continuous := ACodec in [dcH264, dcJpeg];
  if not Send(APeer, AProof.ConnectionProof, ACommand, AId, AGroup, AMode,
    0, 0, 0, dsUnspecified, Ord(APending.Continuous) * DESKTOP_CONTINUOUS_MEDIA) then
  begin
    if AKind <> dpGroup then
      NotifyChat(APeer, '连接暂时无法提交桌面请求', AGroup);
    Exit;
  end;
  APending.Peer := APeer;
  APending.Proof := AProof.ConnectionProof;
  APending.Expires := GetTickCount64 + DESKTOP_INVITE_MS;
  APending.Kind := AKind;
  APending.Group := AGroup;
  APending.DisplayId := ADisplayId;
  APending.Mode := AMode;
  APending.Codec := ACodec;
  FPending.Add(AId, APending);
  Result := AId;
  if (ACodec = dcJpeg) and (AKind <> dpGroup) then
    NotifyChat(APeer, '已发出 JPEG 桌面会话请求', AGroup)
  else case AKind of
    dpOffered:
      if AMode = damControl then
        NotifyChat(APeer, '已发出远程协助邀请', AGroup)
      else
        NotifyChat(APeer, '已发出屏幕分享邀请', AGroup);
    dpRequested:
      if AMode = damControl then
        NotifyChat(APeer, '已请求远程控制', AGroup)
      else
        NotifyChat(APeer, '已请求观看对方的屏幕', AGroup);
  end;
end;

{作用：邀请好友观看本机屏幕。使用位置：私聊屏幕菜单。
 实现方法：仅在本机桌面开放时发送一次有期限的邀请。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Offer(const APeer: string; AMode: TDesktopAccessMode;
  const ADisplayId: string; ACodec: TDesktopStreamCodec);
begin
  if not FAvailable or FPaused then
    NotifyChat(APeer, '当前桌面无法分享', TGUID.Empty)
  else
    BeginRequest(APeer, dpOffered, TGUID.Empty, AMode, ADisplayId, ACodec);
end;

{作用：请求观看好友屏幕。使用位置：私聊屏幕菜单。
 实现方法：把申请交给远端本机授权状态机。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Request(const APeer: string; AMode: TDesktopAccessMode;
  ACodec: TDesktopStreamCodec);
begin
  BeginRequest(APeer, dpRequested, TGUID.Empty, AMode, DESKTOP_PRIMARY_DISPLAY, ACodec);
end;

{作用：处理本机用户对邀请或申请的决定。使用位置：本机确认对话框。
 实现方法：检查关联 ID、方向和期限，一次性消费本机决定。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Respond(const AId: TGUID; AAccept: Boolean; AMode: TDesktopAccessMode;
  const ADisplayId: string);
var
  APending: TPending;
begin
  if not FPending.TryGetValue(AId, APending) or
    not (APending.Kind in [dpOfferReceived, dpRequestReceived]) or
    (APending.Expires <= GetTickCount64) then
    Exit;
  FPending.Remove(AId);
  if not AAccept then
  begin
    Send(APending.Peer, APending.Proof, dwStop, AId, TGUID.Empty, damView, 0, 0, 0, dsDeclined);
    if APending.Kind = dpOfferReceived then
      NotifyChat(APending.Peer, '已拒绝桌面邀请', APending.Group)
    else
      NotifyChat(APending.Peer, '已拒绝远程桌面请求', APending.Group);
  end
  else if APending.Kind = dpRequestReceived then
  begin
    APending.DisplayId := ADisplayId;
    if Ord(AMode) <= Ord(APending.Mode) then
      Approve(AId, APending, AMode);
  end
  else if Send(APending.Peer, APending.Proof, dwAccept, AId, TGUID.Empty, APending.Mode,
    0, 0, 0, dsUnspecified, Ord(APending.Continuous) * DESKTOP_CONTINUOUS_MEDIA) then
  begin
    APending.Kind := dpRequested;
    FPending.Add(AId, APending);
    NotifyChat(APending.Peer, '已接受桌面邀请，等待对方开始分享', APending.Group);
  end
  else
    NotifyChat(APending.Peer, '连接暂时无法提交接受结果', APending.Group);
end;

{作用：开通当前群聊分享。使用位置：群聊屏幕菜单。
 实现方法：向本机权限核心登记只读群分享，在线成员从群入口主动加入。
 写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.ShareGroup(const AGroup, ADisplayId: string);
var
  AId: TGUID;
  ADisplay: TDesktopDisplay;
begin
  if not TryStringToGUID(AGroup, AId) or not InGroup(AId, FCore.Chat.LocalId) then
    Exit;
  if not FindDesktopDisplay(ADisplayId, ADisplay) or
    ((FHosted.Count > 0) and (FHostedDisplay.Handle <> ADisplay.Handle)) or
    not FAccess.TryStartGroup(AId, ADisplay.Id, TTimeZone.Local.ToUniversalTime(Now)) then
  begin
    NotifyChat('', '当前桌面无法开始群分享', AId);
    Exit;
  end;
  FGroup := AId;
  FGroupDisplayId := ADisplay.Id;
  FHostedDisplay := ADisplay;
  FLastGroupNotice := 0;
  NotifyChat('', '已开始向本群分享屏幕', AId);
  Status;
end;

{作用：通知当前已验证的群成员有屏幕可看。使用位置：群分享和新连接出现时。
 实现方法：按当前群成员和当前连接代次交付一次，拥塞时下轮重试。
 写入时间：2026-12-10 11:36。}
procedure TNetelDesktopService.AnnounceGroup(ANow: UInt64);
var
  AChat: TChatInfo;
  AMember: string;
  AOldProof: UInt64;
  AProof: TDesktopPeerProof;
begin
  if IsEqualGUID(FGroup, TGUID.Empty) or (ANow - FLastGroupNotice < DESKTOP_HEARTBEAT_MS) then
    Exit;
  FLastGroupNotice := ANow;
  for AChat in FCore.Chat.Chats do
    if AChat.IsGroup and not AChat.Closed and SameText(AChat.Id, GUIDToString(FGroup)) then
    begin
      for AMember in AChat.Members do
        if not SameText(AMember, FCore.Chat.LocalId) and GetProof(AMember, AProof) and
          (not FGroupAnnounced.TryGetValue(AMember, AOldProof) or
            (AOldProof <> AProof.ConnectionProof)) and
          Send(AMember, AProof.ConnectionProof, dwGroupAvailable, FGroup, TGUID.Empty, damView) then
          FGroupAnnounced.AddOrSetValue(AMember, AProof.ConnectionProof);
      Break;
    end;
end;

{作用：告知尚未加入的群成员屏幕分享已结束。使用位置：关闭群分享前。
 实现方法：按原公告检查成员和连接，活动观看者随后通过各自的停止消息获知。
 写入时间：2026-12-10 18:16。}
procedure TNetelDesktopService.AnnounceGroupEnd;
var
  APair: TPair<string, UInt64>;
  AStream: TStream;
  AWatching: Boolean;
  AProof: TDesktopPeerProof;
begin
  for APair in FGroupAnnounced do
  begin
    AWatching := False;
    for AStream in FHosted.Values do
      if SameText(AStream.Peer, APair.Key) and IsEqualGUID(AStream.Group, FGroup) then
      begin
        AWatching := True;
        Break;
      end;
    if not AWatching and InGroup(FGroup, APair.Key) and GetProof(APair.Key, AProof) and
      (AProof.ConnectionProof = APair.Value) then
      Send(APair.Key, APair.Value, dwGroupEnded, FGroup, TGUID.Empty, damView);
  end;
end;

{作用：仅撤销一位群观看者。使用位置：本机选择移除观看者。
 实现方法：登记本场分享的排除项，再结束其活跃群观看。
 写入时间：2026-12-10 11:36。}
procedure TNetelDesktopService.RemoveGroupViewer(const APeer: string);
var
  APeerId, AId: TGUID;
  AStream: TStream;
begin
  if IsEqualGUID(FGroup, TGUID.Empty) or not TryStringToGUID(APeer, APeerId) then
    Exit;
  FAccess.RemoveGroupViewer(APeerId);
  for AId in FHosted.Keys.ToArray do
    if FHosted.TryGetValue(AId, AStream) and IsEqualGUID(AStream.Group, FGroup) and
      SameText(AStream.Peer, APeer) then
      StopStream(FHosted, AId, '已被你移出本次群屏幕分享', True, dsGroupRemoved, True);
end;

{作用：在当前群中寻找开放的屏幕。使用位置：群聊观看菜单。
 实现方法：向可认证的群成员发送按请求关联的加入消息。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.WatchGroup(const AGroup: string; ACodec: TDesktopStreamCodec);
var
  AChat: TChatInfo;
  AMember: string;
  AId: TGUID;
  ARequested: Boolean;
begin
  if not TryStringToGUID(AGroup, AId) or not InGroup(AId, FCore.Chat.LocalId) then
    Exit;
  for AChat in FCore.Chat.Chats do
    if AChat.IsGroup and not AChat.Closed and SameText(AChat.Id, AGroup) then
    begin
      ARequested := False;
      for AMember in AChat.Members do
        if not SameText(AMember, FCore.Chat.LocalId) then
          if not IsEqualGUID(BeginRequest(AMember, dpGroup, AId, damView, DESKTOP_PRIMARY_DISPLAY,
            ACodec), TGUID.Empty) then
            ARequested := True;
      if ARequested then
        NotifyChat('', '已请求观看群内屏幕分享', AId)
      else
        NotifyChat('', '当前没有可联系的群成员', AId);
      Break;
    end;
end;

{作用：汇总本轮群观看申请未连上任何分享的结果。使用位置：群观看请求被拒绝或到期。
 实现方法：等本群其余响应结束，同时确认没有活动的群观看流。
 写入时间：2026-12-10 18:16。}
procedure TNetelDesktopService.FinishGroupWatchRequest(const AGroup: TGUID);
var
  APending: TPending;
  AStream: TStream;
begin
  for APending in FPending.Values do
    if (APending.Kind = dpGroup) and IsEqualGUID(APending.Group, AGroup) then
      Exit;
  for AStream in FWatching.Values do
    if IsEqualGUID(AStream.Group, AGroup) then
      Exit;
  NotifyChat('', '当前没有可观看的群屏幕分享', AGroup);
end;

{作用：把本机已批准的流程转换为活动许可。使用位置：接受邀请、批准请求或加入群聊。
 实现方法：复核连接及范围，向权限核心申请随机许可。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Approve(const AId: TGUID; const APending: TPending;
  AMode: TDesktopAccessMode);
var
  AProof: TDesktopPeerProof;
  ALease: TDesktopAccessLease;
  ANow, AExpiry: TDateTime;
  AMember: Boolean;
begin
  if not GetProof(APending.Peer, AProof) or (AProof.ConnectionProof <> APending.Proof) then
  begin
    NotifyChat(APending.Peer, '连接已变更，无法开始屏幕分享', APending.Group);
    Exit;
  end;
  ANow := TTimeZone.Local.ToUniversalTime(Now);
  AExpiry := IncHour(ANow);
  if AMode = damControl then
    AExpiry := IncMinute(ANow, 15);
  AMember := False;
  if not IsEqualGUID(APending.Group, TGUID.Empty) then
  begin
    AMember := InGroup(APending.Group, APending.Peer);
    AExpiry := 0;
  end
  else if not AProof.IsFriend then
    Exit;
  if FAccess.OpenApproved(AProof, APending.DisplayId, AMode, APending.Group, AMember,
    AExpiry, ANow, ALease) = dadAllowed then
    StartHost(AId, APending, ALease)
  else
  begin
    Send(APending.Peer, APending.Proof, dwStop, AId, TGUID.Empty, damView, 0, 0, 0, dsUnavailable);
    NotifyChat(APending.Peer, '无法批准本次桌面访问', APending.Group);
  end;
end;

{作用：向观看者签发会话并准备画面。使用位置：许可已建立后。
 实现方法：先发送关联响应，再等待观看端确认，避免媒体早于握手。
 写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.StartHost(const AId: TGUID; const APending: TPending;
  const ALease: TDesktopAccessLease);
var
  AStream: TStream;
  ADisplay: TDesktopDisplay;
  AFailure: string;
  ACommand: TDesktopCommand;
  AGeneration: IMediaGeneration;
  ATicket: ICommSendTicket;
begin
  ACommand := dwStarted;
  if APending.Codec = dcJpeg then
    ACommand := dwStartedJpeg;
  if APending.Continuous then
  begin
    AGeneration := TMediaGeneration.Create;
    ATicket := TMediaTicket.Create(AGeneration);
  end;
  AFailure := '';
  if FHosted.Count >= MAX_DESKTOP_STREAMS then
    AFailure := 'hosted_limit'
  else if FRetired.Count >= MAX_DESKTOP_STREAMS then
    AFailure := 'retired_limit'
  else if not InteractiveDesktopAvailable then
    AFailure := 'interactive_desktop_unavailable'
  else if not FindDesktopDisplay(ALease.DisplayId, ADisplay) then
    AFailure := 'display_unavailable'
  else if (FHosted.Count > 0) and (FHostedDisplay.Handle <> ADisplay.Handle) then
    AFailure := 'hosted_display_mismatch'
  else if not IsEqualGUID(FGroup, TGUID.Empty) and (FGroupDisplayId <> ADisplay.Id) then
    AFailure := 'group_display_mismatch'
  else if not Send(APending.Peer, APending.Proof, ACommand, AId, ALease.Id,
    ALease.Mode, 0, ADisplay.Bounds.Width, ADisplay.Bounds.Height, dsUnspecified,
    Ord(APending.Continuous) * DESKTOP_CONTINUOUS_MEDIA, ATicket) then
    AFailure := 'start_response_not_queued';
  if AFailure <> '' then
  begin
    FCore.LogDesktopDiagnostic(Format('host_start_failed peer=%s request=%s codec=%d reason=%s',
      [APending.Peer, GUIDToString(AId), Ord(APending.Codec), AFailure]));
    FAccess.StopSession(ALease.Id);
    Send(APending.Peer, APending.Proof, dwStop, AId, TGUID.Empty, damView, 0, 0, 0, dsUnavailable);
    NotifyChat(APending.Peer, '无法开始屏幕分享', APending.Group);
    Exit;
  end;
  FHostedDisplay := ADisplay;
  if APending.Codec = dcH264 then
    FCore.LogDesktopDiagnostic(Format('h264_native source=%dx%d coded=%dx%d',
      [ADisplay.Bounds.Width, ADisplay.Bounds.Height, H264AlignedSize(ADisplay.Bounds.Width),
       H264AlignedSize(ADisplay.Bounds.Height)]));
  AStream := TStream.Create;
  AStream.Lease := ALease;
  AStream.MediaId := ALease.Id;
  AStream.Peer := APending.Peer;
  AStream.Proof := APending.Proof;
  AStream.Group := APending.Group;
  AStream.Codec := APending.Codec;
  AStream.Display := ADisplay;
  AStream.LastSeen := GetTickCount64;
  AStream.StatSince := AStream.LastSeen;
  AStream.RateStartedAt := AStream.LastSeen;
  AStream.ControlDeadline := AStream.LastSeen + DESKTOP_CONTROL_MS;
  AStream.Awaiting := True;
  AStream.FrameDeadline := AStream.LastSeen + DESKTOP_FRAME_TIMEOUT_MS;
  AStream.Continuous := APending.Continuous;
  if AStream.Continuous then
  begin
    AStream.Awaiting := False;
    AStream.FrameDeadline := 0;
    AStream.Generation := AGeneration;
    AStream.StartTicket := ATicket;
    AStream.Outstanding := TList<TMediaSubmission>.Create;
    AStream.MediaStartPending := True;
    AStream.KeyInProgress := True;
  end;
  FHosted.Add(ALease.Id, AStream);
  FCore.LogDesktopDiagnostic(Format('host_started peer=%s request=%s session=%s codec=%d',
    [APending.Peer, GUIDToString(AId), GUIDToString(ALease.Id), Ord(APending.Codec)]));
  if APending.Kind = dpRequestReceived then
    if ALease.Mode = damControl then
      NotifyChat(APending.Peer, '已批准本次远程控制请求', APending.Group)
    else
      NotifyChat(APending.Peer, '已批准本次观看请求', APending.Group);
  Status;
end;

{作用：为已主动申请的观看建立接收流。使用位置：收到匹配的许可响应。
 实现方法：绑定随机许可、Peer 和连接，分片完整后才解码。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.StartViewer(const APending: TPending; const AControl: TDesktopControl);
var
  AStream: TStream;
  ANotice: TDesktopNotice;
begin
  if IsEqualGUID(AControl.GroupId, TGUID.Empty) or
    not DesktopSizeValid(AControl.X, AControl.Y) or
    (Integer(AControl.Mode) > Ord(APending.Mode)) or FWatching.ContainsKey(AControl.GroupId) or
    FHosted.ContainsKey(AControl.GroupId) or
    (FWatching.Count >= MAX_DESKTOP_STREAMS) or (FRetired.Count >= MAX_DESKTOP_STREAMS) then
  begin
    if APending.Kind <> dpGroup then
      NotifyChat(APending.Peer, '无法打开本次桌面观看', APending.Group);
    Exit;
  end;
  if (APending.Kind = dpGroup) and not InGroup(APending.Group, APending.Peer) then
    Exit;
  if not IsEqualGUID(APending.Upgrade, TGUID.Empty) and (AControl.Mode = Byte(damView)) then
  begin
    Send(APending.Peer, APending.Proof, dwStop, AControl.GroupId, TGUID.Empty, damView,
      0, 0, 0, dsViewReplaced);
    NotifyChat(APending.Peer, '对方仅允许观看，保留了当前观看', APending.Group);
    Exit;
  end;
  AStream := TStream.Create;
  try
    AStream.Lease.Id := AControl.GroupId;
    AStream.MediaId := AControl.GroupId;
    AStream.Lease.Mode := TDesktopAccessMode(AControl.Mode);
    AStream.Peer := APending.Peer;
    AStream.Proof := APending.Proof;
    AStream.Group := APending.Group;
    AStream.Codec := APending.Codec;
    AStream.Source.cx := AControl.X;
    AStream.Source.cy := AControl.Y;
    AStream.LastSeen := GetTickCount64;
    AStream.StatSince := AStream.LastSeen;
    AStream.RateStartedAt := AStream.LastSeen;
    AStream.FrameDeadline := AStream.LastSeen + DESKTOP_FRAME_TIMEOUT_MS;
    AStream.Assembly := TDesktopAssembly.Create;
    AStream.Continuous := APending.Continuous and ((AControl.Value and DESKTOP_CONTINUOUS_MEDIA) <> 0);
    if AStream.Continuous then
    begin
      AStream.MediaId := TGUID.Empty;
      AStream.FrameDeadline := 0;
      AStream.DecodeQueue := TQueue<TReceivedMedia>.Create;
    end
    else
    begin
      AStream.Worker := TDesktopMediaWorker.Create(dmDecode, 0);
      AStream.Worker.Start;
      AStream.AckPending := True;
    end;
    FWatching.Add(AStream.Lease.Id, AStream);
  except
    AStream.Free;
    raise;
  end;
  if not IsEqualGUID(APending.Upgrade, TGUID.Empty) then
    StopStream(FWatching, APending.Upgrade, '', True, dsViewReplaced);
  ANotice := Default(TDesktopNotice);
  ANotice.Kind := dnWatching;
  ANotice.Id := AStream.Lease.Id;
  ANotice.Group := AStream.Group;
  ANotice.Peer := AStream.Peer;
  if AStream.Codec = dcJpeg then
    ANotice.Source := AStream.Source;
  ANotice.Mode := AStream.Lease.Mode;
  ANotice.Codec := AStream.Codec;
  if Assigned(FNotice) then
    FNotice(ANotice);
  if AStream.Lease.Mode = damControl then
    NotifyChat(AStream.Peer, '已连接到对方的屏幕，可以使用键鼠控制', AStream.Group)
  else
    NotifyChat(AStream.Peer, '已开始观看对方的屏幕', AStream.Group);
end;

{作用：识别旧端切换观看流时的通用关闭消息。使用位置：分享者收到无原因的停止消息。
 实现方法：只比较同一连接与群归属的流，匹配接替控制流或已在观看时丢弃尚未启动的流。
 写入时间：2026-12-10 18:36。}
function TNetelDesktopService.IsLegacyViewReplacement(AStream: TStream): Boolean;
var
  AOther: TStream;
begin
  for AOther in FHosted.Values do
    if (AOther <> AStream) and SameText(AOther.Peer, AStream.Peer) and
      (AOther.Proof = AStream.Proof) and IsEqualGUID(AOther.Group, AStream.Group) and
      (((AStream.Lease.Mode = damView) and (AOther.Lease.Mode = damControl)) or
        (not AStream.StartedNotified and AOther.StartedNotified)) then
      Exit(True);
  Result := False;
end;

{作用：按连接分派经过认证的桌面控制和媒体。使用位置：Session 收包回调。
 实现方法：先校验固定格式，再交给相应的状态机。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Receive(const APeer: string; AProof: UInt64; AMedia: Boolean;
  const APayload: TBytes);
var
  AControl: TDesktopControl;
begin
  try
    if AMedia then
      ReceiveMedia(APeer, AProof, APayload)
    else if DecodeDesktopControl(APayload, AControl) then
      ReceiveControl(APeer, AProof, AControl);
  except
    on E: Exception do
      NotifyChat(APeer, E.Message, TGUID.Empty);
  end;
end;

{作用：处理从当前身份连接收到的协议控制。使用位置：Session 分派后。
 实现方法：只匹配已有请求或许可，对新请求执行本机好友、群和保存授权检查。
 写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.ReceiveControl(const APeer: string; AProof: UInt64;
  const AControl: TDesktopControl);
var
  APending: TPending;
  ACurrent: TDesktopPeerProof;
  AGrant: TDesktopAccessGrant;
  ALease: TDesktopAccessLease;
  AMode: TDesktopAccessMode;
  AStream: TStream;
  AKind: TDesktopCommand;
  ADecision: TDesktopAccessDecision;
  ACodec: TDesktopStreamCodec;
  AText: string;
begin
  AKind := TDesktopCommand(AControl.Kind);
  ACodec := dcH264;
  if AKind in [dwOfferJpeg, dwRequestJpeg, dwWatchGroupJpeg, dwStartedJpeg] then
  begin
    ACodec := dcJpeg;
    case AKind of
      dwOfferJpeg: AKind := dwOffer;
      dwRequestJpeg: AKind := dwRequest;
      dwWatchGroupJpeg: AKind := dwWatchGroup;
      dwStartedJpeg: AKind := dwStarted;
    end;
  end;
  AMode := TDesktopAccessMode(AControl.Mode);
  if AKind in [dwGroupAvailable, dwGroupEnded] then
  begin
    if InGroup(AControl.Id, APeer) and GetProof(APeer, ACurrent) and
      (ACurrent.ConnectionProof = AProof) then
      if AKind = dwGroupAvailable then
      begin
        Notify(dnGroupAvailable, APeer, '', AControl.Id);
        NotifyChat(APeer, '正在向本群分享屏幕', AControl.Id, True);
      end
      else
        NotifyChat(APeer, '已结束群屏幕分享', AControl.Id, True);
    Exit;
  end;
  if FHosted.TryGetValue(AControl.Id, AStream) and (AStream.Peer = APeer) and
    (AStream.Proof = AProof) then
  begin
    case AKind of
      dwStop:
        begin
          FCore.LogDesktopDiagnostic(Format('stop_received peer=%s reason=%d', [APeer, AControl.Detail]));
          AText := '';
          case AControl.Detail of
            Ord(dsViewerClosed): AText := '已停止观看你的屏幕';
            Ord(dsUnspecified):
              if not IsLegacyViewReplacement(AStream) then
                AText := '已停止观看你的屏幕';
            Ord(dsUnavailable): AText := '观看连接已结束';
          end;
          StopStream(FHosted, AControl.Id, AText, False, dsUnspecified,
            (AText <> '') and (AControl.Detail <> Byte(dsUnavailable)));
        end;
      dwHeartbeat: AStream.LastSeen := GetTickCount64;
      dwInput: ReceiveInput(AStream, AControl);
      dwRelease:
        if Assigned(AStream.Input) then
          AStream.Input.ReleaseAll;
      dwViewOnly: Downgrade(AStream, True);
      dwResync:
        if not AStream.Continuous then
          ResetHostMedia(AStream)
        else if not AStream.MediaStartPending and IsEqualGUID(AControl.GroupId, AStream.MediaId) then
          ResetContinuousHost(AStream, GetTickCount64, 'viewer_request');
      dwApplied:
        if AStream.Awaiting and (AControl.Sequence = AStream.Sequence) and
          (AStream.Payload = nil) and not AStream.RecoveryPending then
        begin
          AStream.LastSeen := GetTickCount64;
          AStream.Awaiting := False;
          AStream.Recovering := False;
          NotifyHostStarted(AStream);
          if (AStream.RefinementSequence <> 0) and (AStream.RefinementSequence = AControl.Sequence) then
          begin
            FCore.LogDesktopDiagnostic(Format('refine status=applied peer=%s sequence=%d',
              [AStream.Peer, AControl.Sequence]));
            AStream.RefinementSequence := 0;
          end;
        end;
    end;
    Exit;
  end;
  if FWatching.TryGetValue(AControl.Id, AStream) and (AStream.Peer = APeer) and
    (AStream.Proof = AProof) then
  begin
    case AKind of
      dwStop:
        case AControl.Detail of
          Ord(dsHostStopped):
            StopStream(FWatching, AControl.Id, '已停止屏幕分享', False, dsUnspecified, True);
          Ord(dsGroupRemoved):
            StopStream(FWatching, AControl.Id, '已将你移出本次群屏幕分享', False, dsUnspecified, True);
          Ord(dsAccessEnded):
            StopStream(FWatching, AControl.Id, '本次远程访问权限已结束', False);
          Ord(dsUnavailable):
            StopStream(FWatching, AControl.Id, '对方的桌面或连接当前不可用，观看已结束', False);
        else
          StopStream(FWatching, AControl.Id, '屏幕分享已结束', False);
        end;
      dwHeartbeat: AStream.LastSeen := GetTickCount64;
      dwReset:
        if not AStream.Continuous then
          ResetViewerMedia(AStream, AControl.GroupId);
      dwViewOnly:
        if AStream.Lease.Mode = damControl then
        begin
          AStream.Lease.Mode := damView;
          Notify(dnMode, APeer, '', AControl.Id);
          NotifyChat(APeer, '远程控制已结束，仍可观看屏幕', AStream.Group);
        end;
    end;
    Exit;
  end;
  if FPending.TryGetValue(AControl.Id, APending) then
  begin
    if (APending.Peer <> APeer) or (APending.Proof <> AProof) or
      (APending.Expires <= GetTickCount64) then
      Exit;
    case AKind of
      dwAccept:
        if APending.Kind = dpOffered then
        begin
          FPending.Remove(AControl.Id);
          if (APending.Codec = dcH264) and (AControl.Detail <> H264_NATIVE_DETAIL) then
          begin
            Send(APeer, AProof, dwStop, AControl.Id, TGUID.Empty, damView, 0, 0, 0, dsUnavailable);
            NotifyChat(APeer, '对端不支持原分辨率 H.264，请更新 Netel 或使用 JPEG', APending.Group);
            Exit;
          end;
          NotifyChat(APeer, '已接受桌面邀请', APending.Group, True);
          APending.Continuous := APending.Continuous and
            ((AControl.Value and DESKTOP_CONTINUOUS_MEDIA) <> 0);
          Approve(AControl.Id, APending, APending.Mode);
        end;
      dwStarted:
        if (APending.Kind in [dpRequested, dpGroup]) and (APending.Codec = ACodec) then
        begin
          FPending.Remove(AControl.Id);
          if (ACodec = dcH264) and (AControl.Detail <> H264_NATIVE_DETAIL) then
          begin
            Send(APeer, AProof, dwStop, AControl.GroupId, TGUID.Empty, damView, 0, 0, 0, dsUnavailable);
            NotifyChat(APeer, '对端不支持原分辨率 H.264，请更新 Netel 或使用 JPEG', APending.Group);
            Exit;
          end;
          StartViewer(APending, AControl);
          if APending.Kind = dpGroup then
            FinishGroupWatchRequest(APending.Group);
        end;
      dwStop:
        begin
          FCore.LogDesktopDiagnostic(Format('pending_stop_received peer=%s request=%s reason=%d',
            [APeer, GUIDToString(AControl.Id), AControl.Detail]));
          FPending.Remove(AControl.Id);
          if APending.Kind = dpGroup then
            FinishGroupWatchRequest(APending.Group)
          else
            case AControl.Detail of
              Ord(dsDeclined):
                begin
                  if APending.Kind = dpOffered then
                    AText := '已拒绝桌面邀请'
                  else
                    AText := '已拒绝远程桌面请求';
                  NotifyChat(APeer, AText, APending.Group, True);
                end;
              Ord(dsHostStopped): NotifyChat(APeer, '已取消本次桌面邀请或请求', APending.Group, True);
              Ord(dsUnavailable): NotifyChat(APeer, '无法建立本次桌面会话', APending.Group);
            else
              NotifyChat(APeer, '桌面邀请或请求已结束', APending.Group);
            end;
        end;
    end;
    Exit;
  end;
  if not (AKind in [dwOffer, dwRequest, dwWatchGroup]) or
    not GetProof(APeer, ACurrent) or (ACurrent.ConnectionProof <> AProof) then
    Exit;
  APending := Default(TPending);
  if (ACodec = dcH264) and (AControl.Detail <> H264_NATIVE_DETAIL) then
  begin
    Send(APeer, AProof, dwStop, AControl.Id, TGUID.Empty, damView, 0, 0, 0, dsUnavailable);
    NotifyChat(APeer, '对端不支持原分辨率 H.264，请更新 Netel 或使用 JPEG', AControl.GroupId);
    Exit;
  end;
  APending.Peer := APeer;
  APending.Proof := AProof;
  APending.Expires := GetTickCount64 + DESKTOP_INVITE_MS;
  APending.Group := TGUID.Empty;
  APending.DisplayId := DESKTOP_PRIMARY_DISPLAY;
  APending.Upgrade := TGUID.Empty;
  APending.Mode := AMode;
  APending.Codec := ACodec;
  APending.Continuous := (AControl.Value and DESKTOP_CONTINUOUS_MEDIA) <> 0;
  if AKind = dwWatchGroup then
  begin
    if not IsEqualGUID(FGroup, TGUID.Empty) and IsEqualGUID(FGroup, AControl.GroupId) then
    begin
      APending.Kind := dpGroup;
      APending.Group := FGroup;
      APending.DisplayId := FGroupDisplayId;
      Approve(AControl.Id, APending, damView);
    end
    else
      Send(APeer, AProof, dwStop, AControl.Id, TGUID.Empty, damView);
    Exit;
  end;
  if not ACurrent.IsFriend or (FPending.Count >= MAX_DESKTOP_PENDING) then
    Exit;
  if AKind = dwOffer then
  begin
    APending.Kind := dpOfferReceived;
    FPending.Add(AControl.Id, APending);
    if AMode = damControl then
      NotifyChat(APeer, '邀请你提供远程协助', TGUID.Empty, True)
    else
      NotifyChat(APeer, '邀请你观看屏幕', TGUID.Empty, True);
    Notify(dnOffer, APeer, '', AControl.Id, AMode, 0, 0, ACodec);
    Exit;
  end;
  APending.Kind := dpRequested;
  if not FLoaded.ContainsKey(ACurrent.PeerId) then
  begin
    if ReadDesktopGrant(FCore.StateStore, ACurrent.PeerId, AGrant) and
      not AGrant.Disabled and (AGrant.DisplayId <> '') then
      FAccess.SaveGrant(AGrant);
    FLoaded.Add(ACurrent.PeerId, 0);
  end;
  ADecision := FAccess.OpenGranted(ACurrent, AMode, TTimeZone.Local.ToUniversalTime(Now), ALease);
  FCore.LogDesktopDiagnostic(Format('unattended_decision peer=%s request=%s codec=%d decision=%d',
    [APeer, GUIDToString(AControl.Id), Ord(ACodec), Ord(ADecision)]));
  case ADecision of
    dadAllowed:
      begin
        NotifyChat(APeer, '已按无人值守授权允许访问本机屏幕', TGUID.Empty);
        StartHost(AControl.Id, APending, ALease);
      end;
    dadNeedsApproval:
      begin
        APending.Kind := dpRequestReceived;
        FPending.Add(AControl.Id, APending);
        if AMode = damControl then
          NotifyChat(APeer, '请求远程控制你的屏幕', TGUID.Empty, True)
        else
          NotifyChat(APeer, '请求观看你的屏幕', TGUID.Empty, True);
        Notify(dnRequest, APeer, '', AControl.Id, AMode, 0, 0, ACodec);
      end;
  else
    Send(APeer, AProof, dwStop, AControl.Id, TGUID.Empty, damView, 0, 0, 0, dsUnavailable);
  end;
end;

{作用：接收已建立观看流的下一片媒体。使用位置：专用 Stable 画面通道。
 实现方法：核对连接、许可和顺序后交给后台解码。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.ReceiveMedia(const APeer: string; AProof: UInt64;
  const APayload: TBytes);
var
  AId, AMediaId: TGUID;
  AStream, AItem: TStream;
  AComplete: TBytes;
  AInfo: TH264FrameInfo;
begin
  if DecodeDesktopMediaStart(APayload, AId, AMediaId) then
  begin
    if FWatching.TryGetValue(AId, AStream) and AStream.Continuous and (AStream.Peer = APeer) and
      (AStream.Proof = AProof) then
      BeginContinuousMedia(AStream, AMediaId);
    Exit;
  end;
  if not ReadDesktopPartLease(APayload, AId) then
    Exit;
  AStream := nil;
  for AItem in FWatching.Values do
    if IsEqualGUID(AItem.MediaId, AId) and (AItem.Peer = APeer) and (AItem.Proof = AProof) then
    begin
      AStream := AItem;
      Break;
    end;
  if not Assigned(AStream) then
    Exit;
  if AStream.Continuous then
  begin
    ReceiveContinuousPart(AStream, APayload);
    Exit;
  end;
  if AStream.Awaiting or AStream.AckPending or AStream.Recovering then
    Exit;
  if not AStream.Assembly.Receive(APayload, AId, AStream.Sequence + 1, AComplete) then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  AStream.LastSeen := GetTickCount64;
  Inc(AStream.MediaBytes, Length(APayload));
  if AStream.FrameDeadline = 0 then
    AStream.FrameDeadline := AStream.LastSeen + DESKTOP_FRAME_TIMEOUT_MS;
  if AComplete = nil then
    Exit;
  if (IsDesktopH264(AComplete) <> (AStream.Codec = dcH264)) or
    ((AStream.Codec = dcH264) and (not ReadDesktopH264Packet(AComplete, AInfo) or
      (AInfo.HeaderSize <> SizeOf(TH264NativeHeader)))) then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  if not AStream.Worker.Submit(AComplete, Default(TDesktopFrame)) then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  Inc(AStream.Sequence);
  AStream.Awaiting := True;
end;

{作用：开启观看端的新媒体代次。使用位置：有序媒体通道收到开始标记。
 实现方法：淘汰旧组帧和解码结果，保留最后已经显示的画面。写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.BeginContinuousMedia(AStream: TStream; const AMediaId: TGUID);
begin
  if IsEqualGUID(AStream.MediaId, AMediaId) then
    Exit;
  Retire(AStream.Worker);
  AStream.Assembly.Reset;
  AStream.DecodeQueue.Clear;
  AStream.DecodeBytes := 0;
  AStream.MediaId := AMediaId;
  AStream.Sequence := 0;
  AStream.Recovering := False;
  AStream.Awaiting := False;
  AStream.DecodeStarted := 0;
  AStream.FrameDeadline := GetTickCount64 + DESKTOP_FRAME_TIMEOUT_MS;
end;

{作用：接纳连续码流的一块画面。使用位置：当前观看代次的 Stable 媒体入口。
 实现方法：按序组帧并检查协商编码，H.264 首帧检查 IDR，JPEG 由空画布核对完整基线。
 写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.ReceiveContinuousPart(AStream: TStream; const APayload: TBytes);
var
  AComplete: TBytes;
  AInfo: TH264FrameInfo;
  AFrame: TReceivedMedia;
begin
  if AStream.Recovering then
    Exit;
  if (AStream.Sequence = High(Cardinal)) or not AStream.Assembly.Receive(APayload,
    AStream.MediaId, AStream.Sequence + 1, AComplete) then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  Inc(AStream.MediaBytes, Length(APayload));
  if not Assigned(AComplete) then
  begin
    AStream.FrameDeadline := GetTickCount64 + DESKTOP_FRAME_TIMEOUT_MS;
    Exit;
  end;
  AStream.FrameDeadline := 0;
  if (IsDesktopH264(AComplete) <> (AStream.Codec = dcH264)) or
    ((AStream.Codec = dcH264) and (not ReadDesktopH264Packet(AComplete, AInfo) or
    (AInfo.SampleTime = 0) or ((AStream.Sequence = 0) and not DesktopH264IsIndependent(AComplete)))) or
    (AStream.DecodeQueue.Count >= DESKTOP_LIVE_DECODE_FRAMES) or
    ((AStream.DecodeBytes <> 0) and (AStream.DecodeBytes + Length(AComplete) > DESKTOP_LIVE_DECODE_BYTES)) then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  AFrame.Payload := AComplete;
  AFrame.EnqueuedAt := GetTickCount64;
  AStream.DecodeQueue.Enqueue(AFrame);
  Inc(AStream.DecodeBytes, Length(AComplete));
  Inc(AStream.Sequence);
end;

{作用：推进连续观看和解码。使用位置：通讯线程调度。
 实现方法：逐帧交给解码线程，过期或解码错误时按当前代次请求关键帧。写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.PumpContinuousViewer(AStream: TStream; ANow: UInt64);
var
  AResult: TDesktopMediaResult;
  AFrame: TReceivedMedia;
begin
  if AStream.Recovering then
  begin
    if ANow - AStream.LastSent >= DESKTOP_LIVE_RESYNC_INTERVAL_MS then
    begin
      Send(AStream.Peer, AStream.Proof, dwResync, AStream.Lease.Id, AStream.MediaId, damView);
      AStream.LastSent := ANow;
    end;
    Exit;
  end;
  if Assigned(AStream.Worker) and AStream.Worker.Take(AResult) then
  begin
    AStream.Awaiting := False;
    if (AResult.ErrorText <> '') or (AResult.Frame.FrameId = 0) then
    begin
      FCore.LogDesktopDiagnostic(Format('media_decode_failed peer=%s error=%s',
        [AStream.Peer, AResult.ErrorText]));
      RequestRecovery(AStream);
      Exit;
    end;
    Inc(AStream.WorkCount);
    Inc(AStream.WorkUs, AResult.ElapsedUs);
    Inc(AStream.FrameCount);
    AStream.PictureReady := True;
    if Assigned(FFrame) then
      FFrame(AStream.Lease.Id, AResult.Frame);
  end;
  if ((AStream.FrameDeadline <> 0) and (ANow >= AStream.FrameDeadline)) or
    (AStream.Awaiting and (ANow - AStream.DecodeStarted >= DESKTOP_LIVE_STALL_MS)) then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  LogStream(AStream, False, ANow, False);
  if AStream.DecodeQueue.Count = 0 then
    Exit;
  AFrame := AStream.DecodeQueue.Peek;
  if ANow - AFrame.EnqueuedAt >= DESKTOP_LIVE_DELAY_MS then
  begin
    RequestRecovery(AStream);
    Exit;
  end;
  if AStream.Awaiting then
    Exit;
  if not Assigned(AStream.Worker) then
  begin
    if FRetired.Count >= MAX_DESKTOP_STREAMS then
      Exit;
    AStream.Worker := TDesktopMediaWorker.Create(dmDecode, 0, False, True, FOwnerWake);
    AStream.Worker.Start;
  end;
  if AStream.Worker.Submit(AFrame.Payload, Default(TDesktopFrame)) then
  begin
    AStream.DecodeQueue.Dequeue;
    Dec(AStream.DecodeBytes, Length(AFrame.Payload));
    AStream.DecodeStarted := ANow;
    AStream.Awaiting := True;
  end;
end;

{作用：从同一许可请求新的画面基线。使用位置：观看端检测到画面错误或超时。
 实现方法：丢弃旧组装和解码器，保持当前认证，限制会话内恢复次数。
 写入时间：2026-12-10 11:55。}
procedure TNetelDesktopService.RequestRecovery(AStream: TStream);
begin
  if AStream.Recovering then
    Exit;
  if AStream.Continuous then
  begin
    if AStream.PictureReady and (AStream.Lease.Mode = damControl) then
      Send(AStream.Peer, AStream.Proof, dwRelease, AStream.Lease.Id, TGUID.Empty, damView);
    AStream.Recovering := True;
    AStream.PictureReady := False;
    AStream.FrameDeadline := 0;
    AStream.DecodeStarted := 0;
    AStream.Awaiting := False;
    AStream.Assembly.Reset;
    AStream.DecodeQueue.Clear;
    AStream.DecodeBytes := 0;
    Retire(AStream.Worker);
    Exit;
  end;
  if AStream.RecoveryCount >= DESKTOP_RECOVERY_LIMIT then
  begin
    StopStream(FWatching, AStream.Lease.Id, '画面重同步失败', True, dsUnavailable);
    Exit;
  end;
  Inc(AStream.RecoveryCount);
  AStream.Recovering := True;
  AStream.RecoveryPending := True;
  AStream.Awaiting := False;
  AStream.AckPending := False;
  AStream.FrameDeadline := GetTickCount64 + DESKTOP_FRAME_TIMEOUT_MS;
  AStream.Assembly.Reset;
  Retire(AStream.Worker);
  if Assigned(FFrame) then
    FFrame(AStream.Lease.Id, Default(TDesktopFrame));
end;

{作用：为有效许可重置发送端连续码流。使用位置：收到观看端已认证的恢复请求。
 实现方法：暂停按键，切换独立媒体代次，重新等待观看端应用回执。
 写入时间：2026-12-10 11:55。}
procedure TNetelDesktopService.ResetHostMedia(AStream: TStream);
var
  AMediaId: TGUID;
begin
  if AStream.Recovering then
    Exit;
  if (AStream.RecoveryCount >= DESKTOP_RECOVERY_LIMIT) or (CreateGUID(AMediaId) <> 0) then
  begin
    StopStream(FHosted, AStream.Lease.Id, '画面重同步失败，分享已结束', True, dsUnavailable);
    Exit;
  end;
  Inc(AStream.RecoveryCount);
  AStream.Recovering := True;
  AStream.RecoveryPending := True;
  AStream.Awaiting := True;
  AStream.FrameDeadline := GetTickCount64 + DESKTOP_FRAME_TIMEOUT_MS;
  AStream.MediaId := AMediaId;
  AStream.Sequence := 0;
  AStream.LastSource := 0;
  AStream.LastRefinementSource := 0;
  AStream.RefinementSequence := 0;
  AStream.Payload := nil;
  AStream.Offset := 0;
  if Assigned(AStream.Input) then
    AStream.Input.ReleaseAll;
  Retire(AStream.Worker);
end;

{作用：接受发送端给出的新媒体代次。使用位置：观看端等待重同步响应时。
 实现方法：以新标识启动空解码器并回复接收确认，旧代次分片直接忽略。
 写入时间：2026-12-10 11:55。}
procedure TNetelDesktopService.ResetViewerMedia(AStream: TStream; const AMediaId: TGUID);
begin
  if not AStream.Recovering or AStream.RecoveryPending or IsEqualGUID(AMediaId, TGUID.Empty) or
    IsEqualGUID(AMediaId, AStream.MediaId) then
    Exit;
  AStream.Worker := TDesktopMediaWorker.Create(dmDecode, 0);
  AStream.Worker.Start;
  AStream.MediaId := AMediaId;
  AStream.Sequence := 0;
  AStream.Recovering := False;
  AStream.AckPending := True;
  AStream.LastSeen := GetTickCount64;
  AStream.FrameDeadline := AStream.LastSeen + DESKTOP_FRAME_TIMEOUT_MS;
end;

{作用：关闭一条桌面流并撤销本机许可。使用位置：停止、错误、超时及锁屏。
 实现方法：先移除会话数据，再异步结束媒体资源并通知界面。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.StopStream(ATable: TObjectDictionary<TGUID, TStream>;
  const AId: TGUID; const AReason: string; AContactRemote: Boolean;
  AStopReason: TDesktopStopReason; APeerActs: Boolean);
var
  AStream: TStream;
  APeer: string;
  AProof: UInt64;
  AGroup: TGUID;
begin
  if not ATable.TryGetValue(AId, AStream) then
    Exit;
  if ATable = FHosted then
    FAccess.StopSession(AId);
  APeer := AStream.Peer;
  AProof := AStream.Proof;
  AGroup := AStream.Group;
  LogStream(AStream, ATable = FHosted, GetTickCount64, True);
  Retire(AStream.Worker);
  ATable.Remove(AId);
  if AContactRemote and not Send(APeer, AProof, dwStop, AId, TGUID.Empty, damView, 0, 0, 0, AStopReason) then
    FCore.LogDesktopDiagnostic(Format('stop_not_queued peer=%s reason=%d', [APeer, Ord(AStopReason)]));
  if ATable = FWatching then
    Notify(dnEnded, APeer, '', AId)
  else
  begin
    if FHosted.Count = 0 then
    begin
      Retire(FCapture);
      FLastFrame := Default(TDesktopFrame);
      FLastDelta := Default(TDesktopFrame);
      FIdleConfirmed := False;
      LogCapture(GetTickCount64, True);
      if IsEqualGUID(FGroup, TGUID.Empty) then
        FHostedDisplay := Default(TDesktopDisplay);
    end;
    Status;
  end;
  if AReason <> '' then
    NotifyChat(APeer, AReason, AGroup, APeerActs);
end;

{作用：记录媒体吞吐与工作时间。使用位置：周期统计和会话结束。
 实现方法：只输出活动方向、帧数、载荷字节和平均工作时间。
 写入时间：2026-12-10 11:43。}
procedure TNetelDesktopService.LogStream(AStream: TStream; AHost: Boolean; ANow: UInt64;
  AFinal: Boolean);
var
  AFlow, ACodec: string;
  AElapsed, AAverage: UInt64;
begin
  AElapsed := ANow - AStream.StatSince;
  if not AFinal and (AElapsed < DESKTOP_STATS_INTERVAL_MS) then
    Exit;
  if AHost then
    AFlow := 'tx'
  else
    AFlow := 'rx';
  AAverage := 0;
  if AStream.WorkCount <> 0 then
    AAverage := AStream.WorkUs div AStream.WorkCount;
  FCore.LogDesktopDiagnostic(Format('%s peer=%s interval_ms=%d frames=%d payload_bytes=%d work_avg_us=%d',
    [AFlow, AStream.Peer, AElapsed, AStream.FrameCount, AStream.MediaBytes, AAverage]));
  Inc(AStream.TotalMediaBytes, AStream.MediaBytes);
  if AFinal and (ANow > AStream.RateStartedAt) then
  begin
    AElapsed := ANow - AStream.RateStartedAt;
    if AStream.Codec = dcH264 then
      ACodec := 'h264'
    else
      ACodec := 'jpeg';
    FCore.LogDesktopDiagnostic(Format(
      'average codec=%s direction=%s peer=%s duration_ms=%d payload_bytes=%d payload_kbps=%d',
      [ACodec, AFlow, AStream.Peer, AElapsed, AStream.TotalMediaBytes,
       AStream.TotalMediaBytes * 8 div AElapsed]));
  end;
  AStream.StatSince := ANow;
  AStream.WorkCount := 0;
  AStream.WorkUs := 0;
  AStream.FrameCount := 0;
  AStream.MediaBytes := 0;
end;

{作用：记录共享采集实际提交的像素量。使用位置：捕获周期和关闭时。
 实现方法：记录实际 BGRA 更新字节与采集工作时间。写入时间：2026-12-10 11:43。}
procedure TNetelDesktopService.LogCapture(ANow: UInt64; AFinal: Boolean);
begin
  if FCaptureStatSince = 0 then
    Exit;
  if not AFinal and (ANow - FCaptureStatSince < DESKTOP_STATS_INTERVAL_MS) then
    Exit;
  FCore.LogDesktopDiagnostic(Format('capture interval_ms=%d frames=%d readback_bytes=%d work_us=%d',
    [ANow - FCaptureStatSince, FCaptureFrames, FCaptureReadback, FCaptureWorkUs]));
  FCaptureStatSince := ANow;
  if AFinal then
    FCaptureStatSince := 0;
  FCaptureFrames := 0;
  FCaptureReadback := 0;
  FCaptureWorkUs := 0;
end;

{作用：异步回收桌面工作者。使用位置：媒体、采集或观看关闭。
 实现方法：先取消工作，退出后在调度轮次清理，通讯线程不等编码。
 写入时间：2026-12-10 11:36。}
procedure TNetelDesktopService.Retire(var AWorker: TDesktopMediaWorker);
begin
  if AWorker = nil then
    Exit;
  AWorker.Cancel;
  FRetired.Add(AWorker);
  AWorker := nil;
end;

{作用：为全部本机观看者维持一份 DXGI 基线。
 使用位置：通讯调度确认所有许可之后。
 实现方法：单次采集和画布合成后，将最近完整画面交给可编码的观看者。
 写入时间：2026-12-10 11:36。}
procedure TNetelDesktopService.PumpCapture(ANow: UInt64);
var
  AStream: TStream;
  AResult: TDesktopMediaResult;
  AReady, AContinuous: Boolean;
  AWaitMs: Cardinal;
begin
  AReady := False;
  AContinuous := False;
  for AStream in FHosted.Values do
  begin
    AContinuous := AContinuous or AStream.Continuous;
    AReady := AReady or AStream.Continuous or not AStream.Awaiting or
      ((AStream.RefinementSequence <> 0) and (AStream.Offset = 0));
  end;
  if not AReady then
    Exit;
  if FCapture = nil then
  begin
    FCapture := TDesktopMediaWorker.Create(dmCapture, FHostedDisplay.Handle, False, False, FOwnerWake);
    FCapture.Start;
    FCaptureStatSince := ANow;
  end;
  if FCapture.Take(AResult) then
  begin
    if AResult.ErrorText <> '' then
      raise EInvalidOpException.Create(AResult.ErrorText);
    Inc(FCaptureWorkUs, AResult.ElapsedUs);
    if AResult.Frame.FrameId <> 0 then
    begin
      FLastFrame := AResult.Frame;
      FLastDelta := AResult.DeltaFrame;
      FLastCaptureTime := AResult.CaptureTime;
      FLastChange := ANow;
      FIdleConfirmed := False;
      Inc(FCaptureFrames);
      Inc(FCaptureReadback, AResult.ReadbackBytes);
    end
    else
      FIdleConfirmed := (FLastFrame.FrameId <> 0) and
        (FLastCapture >= FLastChange + DESKTOP_IDLE_REFRESH_MS);
  end;
  AWaitMs := 0;
  if AContinuous then
    AWaitMs := DESKTOP_LIVE_CAPTURE_WAIT_MS;
  if (AContinuous or (ANow - FLastCapture >= DESKTOP_CAPTURE_INTERVAL_MS)) and
    FCapture.Submit(nil, Default(TDesktopFrame), 0, dhmCbr, DESKTOP_H264_DEFAULT_QUALITY,
      0, 0, AWaitMs) then
    FLastCapture := ANow;
  LogCapture(ANow, False);
end;

{作用：筛选一次静止补帧的编码结果。使用位置：发送端取走编码结果后。
 实现方法：只排队当前画面且大小合规的高质量帧，并按分片帧号关联后续回执。
 写入时间：2026-12-10 17:41。}
procedure TNetelDesktopService.QueueRefinement(AStream: TStream; var AResult: TDesktopMediaResult);
var
  AReason: string;
begin
  AReason := AResult.RefinementError;
  if AStream.LastRefinementSource <> FLastFrame.FrameId then
    AReason := 'source_changed'
  else if Length(AResult.Payload) > DESKTOP_IDLE_REFRESH_MAX_BYTES then
    AReason := 'size_limit';
  if AReason <> '' then
  begin
    FCore.LogDesktopDiagnostic(Format('refine status=skipped peer=%s source_frame=%d bytes=%d reason=%s',
      [AStream.Peer, AStream.LastRefinementSource, Length(AResult.Payload), AReason]));
    AResult.Payload := nil;
    Exit;
  end;
  AStream.RefinementSequence := AStream.Sequence + 1;
  FCore.LogDesktopDiagnostic(Format(
    'refine status=queued peer=%s sequence=%d source_frame=%d idle_ms=%d quality=%d bytes=%d',
    [AStream.Peer, AStream.RefinementSequence, AStream.LastRefinementSource,
      GetTickCount64 - FLastChange, AResult.RefinementQuality, Length(AResult.Payload)]));
end;

{作用：驱动一条流的心跳、画面和回执。使用位置：通讯线程调度。
 实现方法：每次发送少量分片，等待应用回执后才提交下一次编码。
 写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.PumpStream(AStream: TStream; AHost: Boolean; ANow: UInt64);
var
  AResult: TDesktopMediaResult;
  AFrame: TDesktopFrame;
  APart: TBytes;
  AIndex, ANext: Integer;
  ASettings: TDesktopH264Parameters;
  AMode: TDesktopH264RateMode;
  ARefinement: Boolean;
  ARefinementLimit: Integer;
begin
  if AStream.Continuous then
  begin
    if AHost then
      PumpContinuousHost(AStream, ANow)
    else
      PumpContinuousViewer(AStream, ANow);
    Exit;
  end;
  if (ANow - AStream.LastSent >= DESKTOP_HEARTBEAT_MS) and
    Send(AStream.Peer, AStream.Proof, dwHeartbeat, AStream.Lease.Id, TGUID.Empty, damView) then
    AStream.LastSent := ANow;
  if AStream.RecoveryPending then
  begin
    if AHost then
      AStream.RecoveryPending := not Send(AStream.Peer, AStream.Proof, dwReset,
        AStream.Lease.Id, AStream.MediaId, damView)
    else
      AStream.RecoveryPending := not Send(AStream.Peer, AStream.Proof, dwResync,
        AStream.Lease.Id, TGUID.Empty, damView);
    Exit;
  end;
  if Assigned(AStream.Worker) and AStream.Worker.Take(AResult) then
  begin
    if AResult.ErrorText <> '' then
      raise EInvalidOpException.Create(AResult.ErrorText);
    Inc(AStream.WorkCount);
    Inc(AStream.WorkUs, AResult.ElapsedUs);
    if AHost then
    begin
      if AResult.SettingsError <> '' then
      begin
        FCore.LogDesktopDiagnostic(Format('encoder_settings_rejected peer=%s error=%s',
          [AStream.Peer, AResult.SettingsError]));
        NotifyChat(AStream.Peer, 'H.264 编码器拒绝新参数，当前分享沿用此前设置', AStream.Group);
      end;
      if AResult.RefinementQuality <> 0 then
        QueueRefinement(AStream, AResult)
      else if (AStream.AppliedSettings.Bitrate <> AResult.AppliedSettings.Bitrate) or
        (AStream.AppliedSettings.Mode <> AResult.AppliedSettings.Mode) or
        (AStream.AppliedSettings.Quality <> AResult.AppliedSettings.Quality) then
      begin
        AStream.AppliedSettings := AResult.AppliedSettings;
        FCore.LogDesktopDiagnostic(Format('bitrate peer=%s mode=%s target_kbps=%d quality=%d encoder_restarted=%d',
          [AStream.Peer, DESKTOP_H264_RATE_MODE_NAMES[AStream.AppliedSettings.Mode],
            AStream.AppliedSettings.Bitrate div 1000, AStream.AppliedSettings.Quality,
            Ord(AResult.EncoderRestarted)]));
      end;
      AStream.Payload := AResult.Payload;
      AStream.Offset := 0;
      if AStream.Payload <> nil then
      begin
        Inc(AStream.Sequence);
        if AStream.RefinementSequence = 0 then
          Inc(AStream.FrameCount);
        AStream.Awaiting := True;
        AStream.FrameDeadline := ANow + DESKTOP_FRAME_TIMEOUT_MS;
      end;
    end
    else
    begin
      AStream.Awaiting := False;
      AStream.AckPending := True;
      AStream.FrameDeadline := 0;
      if (AResult.Frame.FrameId <> 0) and Assigned(FFrame) then
      begin
        Inc(AStream.FrameCount);
        FFrame(AStream.Lease.Id, AResult.Frame);
      end;
    end;
  end;
  LogStream(AStream, AHost, ANow, False);
  if not AHost then
  begin
    if AStream.AckPending and Send(AStream.Peer, AStream.Proof, dwApplied,
      AStream.Lease.Id, TGUID.Empty, damView, AStream.Sequence) then
      AStream.AckPending := False;
    Exit;
  end;
  if (AStream.Lease.Mode = damControl) and (ANow >= AStream.ControlDeadline) then
    Downgrade(AStream);
  if (AStream.RefinementSequence <> 0) and (AStream.Offset = 0) and
    (AStream.LastRefinementSource <> FLastFrame.FrameId) then
  begin
    FCore.LogDesktopDiagnostic(Format('refine status=skipped peer=%s sequence=%d reason=source_changed',
      [AStream.Peer, AStream.RefinementSequence]));
    AStream.Payload := nil;
    AStream.RefinementSequence := 0;
    AStream.Awaiting := False;
    Dec(AStream.Sequence);
  end;
  ARefinement := (AStream.Codec = dcH264) and FIdleConfirmed and
    (FLastFrame.FrameId = AStream.LastSource) and
    (FLastFrame.FrameId > AStream.LastRefinementSource);
  if not AStream.Awaiting and ((FLastFrame.FrameId > AStream.LastSource) or ARefinement) and
    (ANow - AStream.LastWork >= DESKTOP_CAPTURE_INTERVAL_MS) then
  begin
    if AStream.Worker = nil then
    begin
      if AStream.Codec = dcJpeg then
        AStream.Worker := TDesktopMediaWorker.Create(dmEncodeJpeg, 0)
      else
        AStream.Worker := TDesktopMediaWorker.Create(dmEncode, 0, True);
      AStream.Worker.Start;
    end;
    ASettings := FCore.DesktopH264Parameters;
    AMode := dhmCbr;
    if ASettings.RateMode = DESKTOP_H264_RATE_QVBR then
      AMode := dhmQvbr;
    ARefinementLimit := 0;
    if ARefinement then
      ARefinementLimit := DESKTOP_IDLE_REFRESH_MAX_BYTES;
    AFrame := FLastFrame;
    if (AStream.Codec = dcJpeg) and (AStream.LastSource <> 0) and
      (FLastDelta.BaseFrameId = AStream.LastSource) then
      AFrame := FLastDelta;
    if AStream.Worker.Submit(nil, AFrame, Cardinal(ASettings.BitrateKbps) * 1000,
      AMode, ASettings.Quality, ARefinementLimit) then
    begin
      AStream.LastWork := ANow;
      AStream.LastSource := FLastFrame.FrameId;
      if ARefinement then
        AStream.LastRefinementSource := FLastFrame.FrameId;
    end;
  end;
  for AIndex := 1 to 4 do
  begin
    if AStream.Payload = nil then
      Break;
    APart := EncodeDesktopPart(AStream.MediaId, AStream.Sequence, AStream.Payload, AStream.Offset, ANext);
    if APart = nil then
      raise EInvalidOpException.Create('画面压缩数据超过会话限制');
    if not FCore.SessionNode.TrySendDesktop(AStream.Peer, AStream.Proof, True, APart) then
      Break;
    if (AStream.Offset = 0) and (AStream.RefinementSequence <> 0) then
      Inc(AStream.FrameCount);
    Inc(AStream.MediaBytes, Length(APart));
    AStream.Offset := ANext;
    if ANext = Length(AStream.Payload) then
      AStream.Payload := nil;
  end;
end;

{作用：报告已经建立的桌面分享。使用位置：确认当前许可首帧时。
 实现方法：每个许可只通知一次，沿用观看及控制提示。写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.NotifyHostStarted(AStream: TStream);
begin
  if AStream.StartedNotified then
    Exit;
  AStream.StartedNotified := True;
  if AStream.Lease.Mode = damControl then
    NotifyChat(AStream.Peer, '已连接并获得本次远程控制权限', AStream.Group, True)
  else
    NotifyChat(AStream.Peer, '已开始观看你的屏幕', AStream.Group, True);
end;

{作用：交接连续媒体块并预留字节额度。使用位置：媒体标记及画面分片提交。
 实现方法：同一凭据跨越发送入口和可靠引擎，等 Stable 结算才释放额度。
 写入时间：2026-12-19 01:41。}
function TNetelDesktopService.QueueMedia(AStream: TStream; const APayload: TBytes;
  ANow: UInt64): Boolean;
var
  AItem: TMediaSubmission;
begin
  AItem.Bytes := Length(APayload);
  if (AItem.Bytes = 0) or (AStream.OutstandingBytes + AItem.Bytes > DESKTOP_LIVE_WINDOW_BYTES) then
    Exit(False);
  AItem.Ticket := TMediaTicket.Create(AStream.Generation);
  AItem.EnqueuedAt := ANow;
  Result := FCore.SessionNode.TrySendDesktop(AStream.Peer, AStream.Proof, True, APayload,
    False, AItem.Ticket);
  if Result then
  begin
    AStream.Outstanding.Add(AItem);
    Inc(AStream.OutstandingBytes, AItem.Bytes);
  end;
end;

{作用：回收可靠交付或撤销后的媒体额度。使用位置：连续发送调度。
 实现方法：从未结算块计算当前代次最旧提交时间，已废弃代次也要结清额度。
 写入时间：2026-12-19 01:41。}
function TNetelDesktopService.SettleMedia(AStream: TStream; ANow: UInt64;
  out AOldest: UInt64): Boolean;
var
  AIndex: Integer;
  AItem: TMediaSubmission;
  AState: TCommSendState;
begin
  Result := True;
  AOldest := 0;
  for AIndex := AStream.Outstanding.Count - 1 downto 0 do
  begin
    AItem := AStream.Outstanding[AIndex];
    AState := AItem.Ticket.State;
    if AState = cssPending then
    begin
      if not AItem.Ticket.Cancelled then
        AOldest := AItem.EnqueuedAt;
      Continue;
    end;
    Dec(AStream.OutstandingBytes, AItem.Bytes);
    AStream.Outstanding.Delete(AIndex);
    if not AItem.Ticket.Cancelled then
      if AState = cssDelivered then
        AStream.LastMediaProgress := ANow
      else
        Result := False;
  end;
end;

{作用：从最新画面开启一个独立可解码的新媒体代次。使用位置：丢弃压缩帧或仅发送关键帧时。
 实现方法：撤销旧代次的未提交分片，退休参考链，保留在途额度到 Stable 结算。
 写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.ResetContinuousHost(AStream: TStream; ANow: UInt64;
  const AReason: string);
var
  AMediaId: TGUID;
begin
  if CreateGUID(AMediaId) <> 0 then
    raise EInvalidOpException.Create('无法创建 H.264 媒体代次');
  AStream.Generation.Cancel;
  AStream.Generation := TMediaGeneration.Create;
  AStream.MediaId := AMediaId;
  AStream.MediaStartPending := True;
  AStream.Sequence := 0;
  AStream.Payload := nil;
  AStream.Offset := 0;
  AStream.LastSource := 0;
  AStream.PayloadSince := 0;
  AStream.KeyInProgress := True;
  AStream.KeySubmitted := False;
  AStream.KeyStarted := 0;
  AStream.LastMediaProgress := ANow;
  AStream.Awaiting := False;
  Retire(AStream.Worker);
  if AReason <> '' then
  begin
    AStream.KeyOnly := True;
    AStream.FastKeys := 0;
    AStream.PictureReady := False;
    if Assigned(AStream.Input) then
      AStream.Input.ReleaseAll;
    FCore.LogDesktopDiagnostic(Format('media_reset peer=%s reason=%s pending_bytes=%d',
      [AStream.Peer, AReason, AStream.OutstandingBytes]));
  end;
end;

{作用：比较 H.264 编码设置。使用位置：连续发送的参数切换与回退。
 实现方法：逐项比较码率模式、码率和质量，判断是否需要重建编码参考链。
 写入时间：2026-12-19 01:41。}
function SameEncoderSettings(const ALeft, ARight: TDesktopEncoderParameters): Boolean;
begin
  Result := (ALeft.Bitrate = ARight.Bitrate) and (ALeft.Mode = ARight.Mode) and
    (ALeft.Quality = ARight.Quality);
end;

{作用：按采集变化和 Stable 额度推进连续画面。使用位置：通讯线程调度。
 实现方法：限量送片，压缩帧过期时重建基线，H.264 停稳后按额度补一次高质量关键帧。
 写入时间：2026-12-19 01:41。}
procedure TNetelDesktopService.PumpContinuousHost(AStream: TStream; ANow: UInt64);
var
  AResult: TDesktopMediaResult;
  ASettings: TDesktopH264Parameters;
  AParameters: TDesktopEncoderParameters;
  AFrame: TDesktopFrame;
  APart: TBytes;
  AOldest: UInt64;
  AIndex, ANext, ARefinementLimit: Integer;
  ARefinement: Boolean;
begin
  if (AStream.Lease.Mode = damControl) and (ANow >= AStream.ControlDeadline) then
    Downgrade(AStream);
  if Assigned(AStream.StartTicket) then
  begin
    case AStream.StartTicket.State of
      cssPending: Exit;
      cssFailed: raise EInvalidOpException.Create('无法提交桌面会话开始消息');
    end;
    AStream.StartTicket := nil;
  end;
  if not SettleMedia(AStream, ANow, AOldest) then
  begin
    ResetContinuousHost(AStream, ANow, 'stable_rejected');
    Exit;
  end;
  if ((AOldest <> 0) and (ANow - Max(AOldest, AStream.LastMediaProgress) >= DESKTOP_LIVE_STALL_MS)) or
    (not AStream.KeyInProgress and
      (((AOldest <> 0) and (ANow - AOldest >= DESKTOP_LIVE_DELAY_MS)) or
      ((AStream.PayloadSince <> 0) and (ANow - AStream.PayloadSince >= DESKTOP_LIVE_DELAY_MS)))) or
    (AStream.MediaStartPending and (AStream.PayloadSince <> 0) and
      (FLastFrame.FrameId > AStream.LastSource) and (ANow - AStream.PayloadSince >= DESKTOP_LIVE_DELAY_MS)) then
  begin
    ResetContinuousHost(AStream, ANow, 'media_backlog');
    Exit;
  end;
  if AStream.KeySubmitted and (AStream.OutstandingBytes = 0) then
  begin
    AStream.KeySubmitted := False;
    AStream.KeyInProgress := False;
    if ANow - AStream.KeyStarted >= DESKTOP_LIVE_DELAY_MS then
    begin
      AStream.KeyOnly := True;
      AStream.FastKeys := 0;
    end
    else if AStream.KeyOnly then
    begin
      Inc(AStream.FastKeys);
      if AStream.FastKeys >= DESKTOP_LIVE_FAST_KEYS then
        AStream.KeyOnly := False;
    end;
    NotifyHostStarted(AStream);
  end;
  if Assigned(AStream.Worker) and AStream.Worker.Take(AResult) then
  begin
    AStream.Awaiting := False;
    if AResult.RefinementQuality <> 0 then
    begin
      if (AResult.RefinementError <> '') or (AResult.Payload = nil) or
        (Length(AResult.Payload) > DESKTOP_IDLE_REFRESH_MAX_BYTES) or
        not DesktopH264IsIndependent(AResult.Payload) then
      begin
        FCore.LogDesktopDiagnostic(Format('refine status=skipped peer=%s reason=encoder_output',
          [AStream.Peer]));
        Exit;
      end;
      FCore.LogDesktopDiagnostic(Format('refine status=queued peer=%s source=%d quality=%d bytes=%d',
        [AStream.Peer, AStream.LastSource, AResult.RefinementQuality, Length(AResult.Payload)]));
    end;
    if AResult.ErrorText <> '' then
    begin
      if (AStream.AppliedLiveSettings.Bitrate = 0) or
        SameEncoderSettings(AStream.LiveSettings, AStream.AppliedLiveSettings) then
        raise EInvalidOpException.Create(AResult.ErrorText);
      AStream.RejectedLiveSettings := AStream.LiveSettings;
      FCore.LogDesktopDiagnostic(Format('encoder_settings_rejected peer=%s error=%s',
        [AStream.Peer, AResult.ErrorText]));
      NotifyChat(AStream.Peer, 'H.264 编码器拒绝新参数，当前分享沿用此前设置', AStream.Group);
      ResetContinuousHost(AStream, ANow);
      Exit;
    end;
    if not Assigned(AResult.Payload) then
    begin
      ResetContinuousHost(AStream, ANow, 'no_encoder_output');
      Exit;
    end;
    if (AStream.Codec = dcH264) and AStream.MediaStartPending and
      not DesktopH264IsIndependent(AResult.Payload) then
      raise EInvalidOpException.Create('H.264 编码器未输出可独立解码的关键帧');
    AStream.AppliedLiveSettings := AStream.LiveSettings;
    AStream.Payload := AResult.Payload;
    AStream.PayloadSince := ANow;
    AStream.Offset := 0;
    Inc(AStream.Sequence);
    Inc(AStream.FrameCount);
    Inc(AStream.WorkCount);
    Inc(AStream.WorkUs, AResult.ElapsedUs);
  end;
  LogStream(AStream, True, ANow, False);
  if Assigned(AStream.Payload) and AStream.MediaStartPending and
    (AStream.LastSource = AStream.LastRefinementSource) and
    (AStream.LastSource <> FLastFrame.FrameId) then
  begin
    FCore.LogDesktopDiagnostic(Format('refine status=skipped peer=%s reason=source_changed',
      [AStream.Peer]));
    ResetContinuousHost(AStream, ANow);
  end;
  if Assigned(AStream.Payload) then
  begin
    if AStream.MediaStartPending then
    begin
      if not QueueMedia(AStream, EncodeDesktopMediaStart(AStream.Lease.Id, AStream.MediaId), ANow) then
        Exit;
      AStream.MediaStartPending := False;
      AStream.KeyStarted := ANow;
    end;
    for AIndex := 1 to 4 do
    begin
      APart := EncodeDesktopPart(AStream.MediaId, AStream.Sequence, AStream.Payload,
        AStream.Offset, ANext);
      if not Assigned(APart) then
        raise EInvalidOpException.Create('画面压缩数据超过会话限制');
      if not QueueMedia(AStream, APart, ANow) then
        Exit;
      Inc(AStream.MediaBytes, Length(APart));
      AStream.Offset := ANext;
      if ANext = Length(AStream.Payload) then
      begin
        AStream.Payload := nil;
        AStream.PayloadSince := 0;
        AStream.PictureReady := True;
        AStream.KeySubmitted := AStream.KeyInProgress;
        Break;
      end;
    end;
    if Assigned(AStream.Payload) then
      Exit;
  end;
  ARefinement := (AStream.Codec = dcH264) and FIdleConfirmed and
    (AStream.OutstandingBytes = 0) and (FRetired.Count < MAX_DESKTOP_STREAMS - 1) and
    (FLastFrame.FrameId = AStream.LastSource) and
    (FLastFrame.FrameId > AStream.LastRefinementSource);
  if AStream.Awaiting or AStream.KeySubmitted or
    ((FLastFrame.FrameId <= AStream.LastSource) and not ARefinement) or
    (AStream.OutstandingBytes >= DESKTOP_LIVE_FEED_BYTES) then
    Exit;
  AParameters := Default(TDesktopEncoderParameters);
  if AStream.Codec = dcH264 then
  begin
    ASettings := FCore.DesktopH264Parameters;
    AParameters.Bitrate := Cardinal(ASettings.BitrateKbps) * 1000;
    AParameters.Mode := dhmCbr;
    if ASettings.RateMode = DESKTOP_H264_RATE_QVBR then
      AParameters.Mode := dhmQvbr;
    AParameters.Quality := ASettings.Quality;
    if SameEncoderSettings(AParameters, AStream.RejectedLiveSettings) then
      AParameters := AStream.AppliedLiveSettings
    else
      AStream.RejectedLiveSettings := Default(TDesktopEncoderParameters);
  end;
  if Assigned(AStream.Worker) and (ARefinement or
    ((AStream.LastSource <> 0) and (AStream.LastSource = AStream.LastRefinementSource)) or
    (AStream.KeyOnly and not AStream.KeyInProgress) or
    (AStream.Sequence = High(Cardinal)) or not SameEncoderSettings(AParameters, AStream.LiveSettings)) then
    ResetContinuousHost(AStream, ANow);
  if not Assigned(AStream.Worker) then
  begin
    if FRetired.Count >= MAX_DESKTOP_STREAMS then
      Exit;
    if AStream.Codec = dcJpeg then
      AStream.Worker := TDesktopMediaWorker.Create(dmEncodeJpeg, 0, False, True, FOwnerWake)
    else
      AStream.Worker := TDesktopMediaWorker.Create(dmEncode, 0, True, True, FOwnerWake);
    AStream.Worker.Start;
    AStream.LiveSettings := AParameters;
  end;
  AFrame := FLastFrame;
  if (AStream.Codec = dcJpeg) and (AStream.LastSource <> 0) and
    (FLastDelta.BaseFrameId = AStream.LastSource) then
    AFrame := FLastDelta;
  ARefinementLimit := 0;
  if ARefinement then
    ARefinementLimit := DESKTOP_IDLE_REFRESH_MAX_BYTES;
  if AStream.Worker.Submit(nil, AFrame, AParameters.Bitrate, AParameters.Mode,
    AParameters.Quality, ARefinementLimit, FLastCaptureTime) then
  begin
    AStream.LastSource := FLastFrame.FrameId;
    if ARefinement then
      AStream.LastRefinementSource := FLastFrame.FrameId;
    AStream.Awaiting := True;
  end;
end;

{作用：关闭当前观看。使用位置：观看窗口关闭或断开。
 实现方法：只移除指定的接收会话。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.CloseViewer(const AId: TGUID);
begin
  StopStream(FWatching, AId, '已停止观看对方的屏幕', True, dsViewerClosed);
end;

{作用：从正在观看的私聊屏幕申请控制。使用位置：观看窗口工具条。
 实现方法：重新走现有授权流程，获准控制后替换原只读会话。
 写入时间：2026-12-10 11:45。}
procedure TNetelDesktopService.RequestViewerControl(const AId: TGUID);
var
  AStream: TStream;
  ARequest: TGUID;
  APending: TPending;
begin
  if not FWatching.TryGetValue(AId, AStream) or (AStream.Lease.Mode <> damView) or
    not IsEqualGUID(AStream.Group, TGUID.Empty) then
    Exit;
  ARequest := BeginRequest(AStream.Peer, dpRequested, TGUID.Empty, damControl, DESKTOP_PRIMARY_DISPLAY,
    AStream.Codec);
  if FPending.TryGetValue(ARequest, APending) then
  begin
    APending.Upgrade := AId;
    FPending.AddOrSetValue(ARequest, APending);
  end;
end;

{作用：在主机执行经过复核的远程输入。使用位置：已认证控制消息分派。
 实现方法：校验连接、许可、顺序和频率，失败时立即撤销控制。
 写入时间：2026-12-10 11:28。}
procedure TNetelDesktopService.ReceiveInput(AStream: TStream; const AControl: TDesktopControl);
var
  AProof: TDesktopPeerProof;
  ANow: UInt64;
  ABounds: TRect;
begin
  if (AStream.Lease.Mode <> damControl) or
    (AStream.Continuous and not AStream.PictureReady) or
    (not AStream.Continuous and (AStream.Sequence = 0)) then
    Exit;
  if (GetTickCount64 >= AStream.ControlDeadline) or
    not DesktopDisplayBounds(AStream.Display.Handle, ABounds) or
    not EqualRect(ABounds, AStream.Display.Bounds) or
    not InteractiveDesktopAvailable or not GetProof(AStream.Peer, AProof) or
    not FAccess.IsAllowed(AStream.Lease.Id, AProof, AStream.Lease.DisplayId,
      damControl, False, TTimeZone.Local.ToUniversalTime(Now)) or
    (Integer(AControl.Detail) > Ord(High(TDesktopInputKind))) or
    (AControl.Sequence <= AStream.InputSequence) then
  begin
    Downgrade(AStream);
    Exit;
  end;
  ANow := GetTickCount64;
  if ANow - AStream.InputWindow >= 1000 then
  begin
    AStream.InputWindow := ANow;
    AStream.InputCount := 0;
  end;
  Inc(AStream.InputCount);
  AStream.InputSequence := AControl.Sequence;
  if AStream.InputCount > 240 then
  begin
    Downgrade(AStream);
    Exit;
  end;
  try
    if AStream.Input = nil then
      AStream.Input := TDesktopInput.Create(AStream.Display.Handle);
    if not AStream.Input.Apply(TDesktopInputKind(AControl.Detail), AControl.X,
      AControl.Y, AControl.Value) then
      Downgrade(AStream);
  except
    on E: Exception do
      Downgrade(AStream);
  end;
end;

{作用：降级一个本机控制会话。使用位置：按键注入失败或本机撤销控制。
 实现方法：撤销许可、释放键鼠、保留画面，再通知观看端。写入时间：2026-12-10 11:28。}
procedure TNetelDesktopService.Downgrade(AStream: TStream; AViewerEnded: Boolean);
begin
  if AStream.Lease.Mode <> damControl then
    Exit;
  FAccess.DropControl(AStream.Lease.Id);
  FreeAndNil(AStream.Input);
  AStream.Lease.Mode := damView;
  Send(AStream.Peer, AStream.Proof, dwViewOnly, AStream.Lease.Id, TGUID.Empty, damView);
  Status;
  if AViewerEnded then
    NotifyChat(AStream.Peer, '已退出远程控制，仍可观看屏幕', AStream.Group, True)
  else
    NotifyChat(AStream.Peer, '远程控制已结束，屏幕分享继续', AStream.Group);
end;

{作用：提交观看窗口产生的输入。使用位置：VCL 输入通过通讯命令进入服务。
 实现方法：只向当前控制流发送有序、小尺寸的输入消息。写入时间：2026-12-10 11:28。}
procedure TNetelDesktopService.SendInputEvent(const AId: TGUID; AKind: TDesktopInputKind;
  AX, AY, AValue: Integer);
var
  AStream: TStream;
  AControl: TDesktopControl;
begin
  if not FWatching.TryGetValue(AId, AStream) or (AStream.Lease.Mode <> damControl) or
    AStream.Recovering or (AStream.Continuous and not AStream.PictureReady) or
    (not AStream.Continuous and (AStream.Sequence = 0)) then
    Exit;
  Inc(AStream.InputSequence);
  AControl := Default(TDesktopControl);
  AControl.Id := AId;
  AControl.Kind := Ord(dwInput);
  AControl.Detail := Ord(AKind);
  AControl.Sequence := AStream.InputSequence;
  AControl.X := AX;
  AControl.Y := AY;
  AControl.Value := AValue;
  if not FCore.SessionNode.TrySendDesktop(AStream.Peer, AStream.Proof, False,
    EncodeDesktopControl(AControl)) and (AKind <> diMove) then
    EndViewerControl(AId);
end;

{作用：请求释放本窗口产生的所有按下状态。使用位置：窗口失去焦点。
 实现方法：释放消息走同一有序通道，失败时结束观看从而停止控制保活。
 写入时间：2026-12-10 11:28。}
procedure TNetelDesktopService.ReleaseInput(const AId: TGUID);
var
  AStream: TStream;
begin
  if FWatching.TryGetValue(AId, AStream) and (AStream.Lease.Mode = damControl) and
    not Send(AStream.Peer, AStream.Proof, dwRelease, AId, TGUID.Empty, damView) then
    StopStream(FWatching, AId, '连接阻塞，控制已结束', True, dsUnavailable);
end;

{作用：结束观看窗口的控制并继续观看。使用位置：观看者主动退出控制。
 实现方法：请求主机降级，更新本机窗口。写入时间：2026-12-10 11:28。}
procedure TNetelDesktopService.EndViewerControl(const AId: TGUID);
var
  AStream: TStream;
begin
  if not FWatching.TryGetValue(AId, AStream) or (AStream.Lease.Mode <> damControl) then
    Exit;
  if not Send(AStream.Peer, AStream.Proof, dwViewOnly, AId, TGUID.Empty, damView) then
    StopStream(FWatching, AId, '连接阻塞，控制已结束', True, dsUnavailable)
  else
  begin
    AStream.Lease.Mode := damView;
    Notify(dnMode, AStream.Peer, '', AId);
    NotifyChat(AStream.Peer, '已退出远程控制，仍可观看屏幕', AStream.Group);
  end;
end;

{作用：停止本机屏幕的远程控制。使用位置：本机状态条。
 实现方法：立即撤掉控制许可，已有观看可以继续。写入时间：2026-12-10 11:28。}
procedure TNetelDesktopService.EndHostControl;
var
  AStream: TStream;
begin
  for AStream in FHosted.Values do
    if AStream.Lease.Mode = damControl then
    begin
      Downgrade(AStream);
      Break;
    end;
end;

{作用：关闭本机所有分享和未完成邀请。使用位置：状态条紧急停止或锁屏。
 实现方法：移除本机授权和待建立会话，保留对其他 Peer 的观看。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.StopSharing(AStopReason: TDesktopStopReason);
var
  AId: TGUID;
  APending: TPending;
  AStream: TStream;
  AText: string;
begin
  if AStopReason = dsHostStopped then
    AText := '已停止向对方分享屏幕'
  else if AStopReason = dsAccessEnded then
    AText := '已暂停远程访问，屏幕分享已结束'
  else
    AText := '本机桌面不可用，屏幕分享已结束';
  if not IsEqualGUID(FGroup, TGUID.Empty) then
  begin
    AnnounceGroupEnd;
    NotifyChat('', '已结束群屏幕分享', FGroup);
  end;
  FAccess.StopGroup;
  FGroup := TGUID.Empty;
  FGroupDisplayId := '';
  FGroupAnnounced.Clear;
  for AId in FHosted.Keys.ToArray do
    if FHosted.TryGetValue(AId, AStream) then
      if IsEqualGUID(AStream.Group, TGUID.Empty) then
        StopStream(FHosted, AId, AText, True, AStopReason)
      else
        StopStream(FHosted, AId, '', True, AStopReason);
  for AId in FPending.Keys.ToArray do
    if FPending.TryGetValue(AId, APending) and (APending.Kind in [dpOffered, dpRequestReceived]) then
    begin
      FPending.Remove(AId);
      Send(APending.Peer, APending.Proof, dwStop, AId, TGUID.Empty, damView, 0, 0, 0, AStopReason);
      NotifyChat(APending.Peer, '已结束本次桌面邀请或请求', APending.Group);
    end;
  Status;
end;

{作用：切换本机的全局远程访问暂停。使用位置：桌面状态入口。
 实现方法：暂停立即撤销本机许可，并关闭媒体和待处理分享。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Pause(APause: Boolean);
begin
  FPaused := APause;
  FAccess.SetPaused(APause);
  if APause then
  begin
    StopSharing(dsAccessEnded);
    NotifyChat('', '已暂停本机远程访问', TGUID.Empty);
  end
  else
  begin
    Status;
    NotifyChat('', '已恢复本机远程访问', TGUID.Empty);
  end;
end;

{作用：生成无人值守设置表。使用位置：打开页面或完成修改。
 实现方法：列出有保存记录的 Peer 和具备本机身份绑定的好友。写入时间：2026-12-10 22:12。}
function TNetelDesktopService.GrantRows: TArray<TDesktopGrantRow>;
var
  APeer: TStoredPeer;
  ARow: TDesktopGrantRow;
  ARows: TList<TDesktopGrantRow>;
begin
  ARows := TList<TDesktopGrantRow>.Create;
  try
    for APeer in FCore.ReadPeerRows do
    begin
      ARow := Default(TDesktopGrantRow);
      ARow.PeerId := APeer.Id;
      ARow.Name := APeer.Name;
      ARow.Saved := ReadDesktopGrant(FCore.StateStore, APeer.Id, ARow.Grant);
      if APeer.IsFriend and FCore.IsVerifiedFriend(GUIDToString(APeer.Id)) then
        ARow.VerifiedKey := APeer.PublicKey;
      if ARow.Saved or (ARow.VerifiedKey <> '') then
        ARows.Add(ARow);
    end;
    Result := ARows.ToArray;
  finally
    ARows.Free;
  end;
end;

{作用：持久化单个好友的无人值守授权。使用位置：设置表的添加与保存。
 实现方法：复核当前固定密钥和授权显示器，再更新双方的运行许可。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopService.SaveUnattendedGrant(const AGrant: TDesktopAccessGrant);
var
  ADisplay: TDesktopDisplay;
  AGrantKey: string;
begin
  AGrantKey := FCore.VerifiedFriendKey(GUIDToString(AGrant.PeerId));
  if (AGrantKey = '') or (AGrant.PublicKey <> AGrantKey) then
    raise EArgumentException.Create('此好友的身份绑定已变化，请重新登记后再添加');
  if not AGrant.Disabled then
  begin
    if not AGrant.Rdp and (AGrant.DisplayId = '') then
      raise EArgumentException.Create('请至少允许一种访问方式');
    if (AGrant.DisplayId <> '') and
      (not FindDesktopDisplay(AGrant.DisplayId, ADisplay) or not ADisplay.FixedIdentity) then
      raise EArgumentException.Create('请为同屏访问选择可保存的显示器');
  end;
  SaveGrantRecord(AGrant);
end;

{作用：写入规则并更新正在运行的授权。使用位置：设置表和已有好友授权。
 实现方法：只在同屏范围变化时替换同屏许可，另通知 RDP 复核。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopService.SaveGrantRecord(const AGrant: TDesktopAccessGrant);
var
  APrevious: TDesktopAccessGrant;
  ASameScreen: Boolean;
begin
  ASameScreen := ReadDesktopGrant(FCore.StateStore, AGrant.PeerId, APrevious) and
    (AGrant.PublicKey = APrevious.PublicKey) and (AGrant.Disabled = APrevious.Disabled) and
    (AGrant.DisplayId = APrevious.DisplayId) and (AGrant.Mode = APrevious.Mode) and
    (AGrant.ExpiresUtc = APrevious.ExpiresUtc);
  WriteDesktopGrant(FCore.StateStore, AGrant);
  if not ASameScreen or not FLoaded.ContainsKey(AGrant.PeerId) then
  begin
    if AGrant.Disabled or (AGrant.DisplayId = '') then
      FAccess.RevokeGrant(AGrant.PeerId)
    else
      FAccess.SaveGrant(AGrant);
    FLoaded.AddOrSetValue(AGrant.PeerId, 0);
  end;
  if Assigned(FGrantChanged) then
    FGrantChanged(GUIDToString(AGrant.PeerId));
end;

{作用：保存用户明确授予的访问权限。使用位置：本机好友授权。
 实现方法：锁定当前身份公钥、主显示器和到期时间，先写库再更新内存。
 写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.SaveGrant(const APeer: string; AMode: TDesktopAccessMode;
  AHours: Integer; const ADisplayId: string);
var
  AGrant, APrevious: TDesktopAccessGrant;
  ADisplay: TDesktopDisplay;
begin
  AGrant := Default(TDesktopAccessGrant);
  if not TryStringToGUID(APeer, AGrant.PeerId) or (AHours < 0) or (AHours > 720) then
    raise EArgumentException.Create('好友或授权期限无效');
  AGrant.PublicKey := FCore.VerifiedFriendKey(APeer);
  if AGrant.PublicKey = '' then
    raise EArgumentException.Create('需要已登记身份公钥的好友');
  if not FindDesktopDisplay(ADisplayId, ADisplay) then
    raise EArgumentException.Create('选择的显示器当前不可用');
  if not ADisplay.FixedIdentity then
    raise EArgumentException.Create('此显示器缺少可保存的设备标识，仅可用于本次分享');
  AGrant.DisplayId := ADisplay.Id;
  AGrant.Mode := AMode;
  if AHours > 0 then
    AGrant.ExpiresUtc := IncHour(TTimeZone.Local.ToUniversalTime(Now), AHours);
  if ReadDesktopGrant(FCore.StateStore, AGrant.PeerId, APrevious) and
    (APrevious.PublicKey = AGrant.PublicKey) and not APrevious.Disabled then
    AGrant.Rdp := APrevious.Rdp and ((APrevious.ExpiresUtc = 0) or
      ((AGrant.ExpiresUtc <> 0) and (AGrant.ExpiresUtc <= APrevious.ExpiresUtc)));
  SaveGrantRecord(AGrant);
  NotifyChat(APeer, '已保存远程访问权限', TGUID.Empty);
end;

{作用：查询当前好友的保存授权范围和期限。使用位置：本机权限菜单。
 实现方法：识别缺失、密钥变化和过期状态，回传本地可读说明。
 写入时间：2026-12-10 11:37。}
procedure TNetelDesktopService.DescribeGrant(const APeer: string);
var
  AId: TGUID;
  AGrant: TDesktopAccessGrant;
  AText: string;
  ADisplay: TDesktopDisplay;
begin
  if not TryStringToGUID(APeer, AId) then
    Exit;
  if not ReadDesktopGrant(FCore.StateStore, AId, AGrant) then
    AText := '未授予主动访问本机屏幕的权限'
  else if AGrant.Disabled then
    AText := '已关闭此好友的无人值守访问'
  else if AGrant.PublicKey <> FCore.VerifiedFriendKey(APeer) then
    AText := '好友身份已变化，保存的授权已失效'
  else if (AGrant.ExpiresUtc <> 0) and (AGrant.ExpiresUtc <= TTimeZone.Local.ToUniversalTime(Now)) then
    AText := '保存的远程访问权限已过期'
  else if AGrant.DisplayId = '' then
    AText := '仅允许 Windows 远程登录（RDP）'
  else
  begin
    if AGrant.Mode = damControl then
      AText := '可以主动观看和控制已选显示器'
    else
      AText := '可以主动观看已选显示器';
    if FindDesktopDisplay(AGrant.DisplayId, ADisplay) then
      AText := AText + '（' + ADisplay.Name + '）'
    else
      AText := AText + '（当前不可用）';
    if AGrant.ExpiresUtc = 0 then
      AText := AText + '，有效至撤销'
    else
      AText := AText + '，有效至 ' + DateTimeToStr(TTimeZone.Local.ToLocalTime(AGrant.ExpiresUtc));
  end;
  Notify(dnGrant, APeer, AText, TGUID.Empty);
end;

{作用：撤销好友的预授权。使用位置：本机授权菜单。
 实现方法：先清除持久授权，再撤销由该授权建立的当前访问。写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.RevokeGrant(const APeer: string; ANotify: Boolean);
var
  AId: TGUID;
begin
  if not TryStringToGUID(APeer, AId) then
    Exit;
  DeleteDesktopGrant(FCore.StateStore, AId);
  FAccess.RevokeGrant(AId);
  FLoaded.AddOrSetValue(AId, 0);
  if Assigned(FGrantChanged) then
    FGrantChanged(APeer);
  if ANotify then
    NotifyChat(APeer, '已撤销保存的远程访问权限', TGUID.Empty);
end;

{作用：推进桌面会话并复核运行期权限。使用位置：通讯线程每轮。
 实现方法：清退超时或身份更换的会话，分方向调度有界媒体任务。
 写入时间：2026-12-10 11:27。}
procedure TNetelDesktopService.Pump;
var
  AId: TGUID;
  AHostedIds: TArray<TGUID>;
  APending: TPending;
  AStream: TStream;
  AProof: TDesktopPeerProof;
  ANow: UInt64;
  AUtc: TDateTime;
  AAvailable: Boolean;
  AIndex: Integer;
  ABounds: TRect;
  ADisplayAvailable: Boolean;
begin
  ANow := GetTickCount64;
  AUtc := TTimeZone.Local.ToUniversalTime(Now);
  AAvailable := InteractiveDesktopAvailable;
  ADisplayAvailable := (FHostedDisplay.Handle <> 0) and
    DesktopDisplayBounds(FHostedDisplay.Handle, ABounds) and EqualRect(ABounds, FHostedDisplay.Bounds);
  if AAvailable <> FAvailable then
  begin
    FAvailable := AAvailable;
    FAccess.SetDesktopAvailable(AAvailable);
    if not AAvailable then
      StopSharing(dsUnavailable);
  end;
  if not IsEqualGUID(FGroup, TGUID.Empty) and
    (not ADisplayAvailable or not InGroup(FGroup, FCore.Chat.LocalId)) then
    StopSharing(dsUnavailable);
  AnnounceGroup(ANow);
  FAccess.ExpireSessions(AUtc);
  for AId in FPending.Keys.ToArray do
    if FPending.TryGetValue(AId, APending) and (APending.Expires <= ANow) then
    begin
      FPending.Remove(AId);
      if APending.Kind = dpGroup then
        FinishGroupWatchRequest(APending.Group)
      else if APending.Kind in [dpOffered, dpRequested] then
        if APending.Codec = dcJpeg then
          NotifyChat(APending.Peer, 'JPEG 桌面邀请或请求已超时，请确认对方版本支持 JPEG', APending.Group)
        else
          NotifyChat(APending.Peer, '桌面邀请或请求已超时', APending.Group);
    end;
  AHostedIds := FHosted.Keys.ToArray;
  for AId in AHostedIds do
    if FHosted.TryGetValue(AId, AStream) then
      if not ADisplayAvailable then
        StopStream(FHosted, AId, '本机显示器不可用，屏幕分享已结束', True, dsUnavailable)
      else if not GetProof(AStream.Peer, AProof) or
        (not AStream.Continuous and ((ANow - AStream.LastSeen > DESKTOP_TIMEOUT_MS) or
        (AStream.Awaiting and (ANow > AStream.FrameDeadline)))) then
        StopStream(FHosted, AId, '连接中断或超时，该路观看已结束', True, dsUnavailable)
      else if not FAccess.IsAllowed(AId, AProof, AStream.Lease.DisplayId, damView,
        IsEqualGUID(AStream.Group, TGUID.Empty) or InGroup(AStream.Group, AStream.Peer), AUtc) then
        StopStream(FHosted, AId, '本次远程访问权限已结束', True, dsAccessEnded);
  try
    PumpCapture(ANow);
  except
    on E: Exception do
    begin
      NotifyChat('', E.Message, TGUID.Empty);
      StopSharing(dsUnavailable);
    end;
  end;
  for AId in AHostedIds do
    if FHosted.TryGetValue(AId, AStream) then
      try
        PumpStream(AStream, True, ANow);
      except
        on E: Exception do
          StopStream(FHosted, AId, E.Message, True, dsUnavailable);
      end;
  for AId in FWatching.Keys.ToArray do
    if FWatching.TryGetValue(AId, AStream) then
      if not GetProof(AStream.Peer, AProof) or (AProof.ConnectionProof <> AStream.Proof) or
        (not IsEqualGUID(AStream.Group, TGUID.Empty) and not InGroup(AStream.Group, AStream.Peer)) or
        (not AStream.Continuous and (ANow - AStream.LastSeen > DESKTOP_TIMEOUT_MS)) then
        StopStream(FWatching, AId, '连接或访问权限已失效，观看已结束', True, dsUnavailable)
      else if not AStream.Continuous and (AStream.FrameDeadline <> 0) and
        (ANow > AStream.FrameDeadline) then
      begin
        if AStream.Recovering then
          StopStream(FWatching, AId, '画面重同步超时', True, dsUnavailable)
        else
          RequestRecovery(AStream);
      end
      else
        try
          PumpStream(AStream, False, ANow);
        except
          on E: Exception do
            RequestRecovery(AStream);
        end;
  for AIndex := FRetired.Count - 1 downto 0 do
    if FRetired[AIndex].Finished then
      FRetired.Delete(AIndex);
end;

end.
