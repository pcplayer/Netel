unit P2P.StableConnection;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  P2P.Comm.Intf, P2P.Peer.Intf, P2P.Protocol,
  P2P.ConnectionReliable, P2P.ConnectionReliable.Intf, P2P.Stable.Intf,
  P2P.StableConnection.Intf, P2P.StableDeliveryChannels.Intf;

const
  STABLE_PROBE_KIND = ProbePacket;
  STABLE_PROBE_VERSION = 1;
  STABLE_CHALLENGE_MS = 3000;
  STABLE_CHALLENGE_RETRY_MS = 450;

{$MINENUMSIZE 1}
type
  TStableProbeCommand = (spPing = 1, spPong = 2, spChallenge = 3, spKeep = 4, spReset = 5);

  TStableProbe = packed record
    Header: TConnectionHeader;
    Version: Byte;
    Command: TStableProbeCommand;
    Nonce, PeerId, BootId: TGUID;
    OldId, NewId: UInt64;
    class function Decode(const AData: ICommData; out AValue: TStableProbe): Boolean; static;
    class function Create(ACommand: TStableProbeCommand; ATarget: UInt64): TStableProbe; static;
    procedure Send(const APool: ICommDataPool; const AOutput: ICommSender;
      const AEndpoint: TPeerEndpoint; ALocalSocketId: Cardinal = PRIMARY_SOCKET_ID);
  end;

  TStableChallenge = record
    Probe: TStableProbe;
    Revision, Deadline, LastSent: UInt64;
    ViaRelay: Boolean;
    Hello: TBytes;
  end;

  TStableConnectionShared = record
    State: TStableConnectionState;
    InboundId: UInt64;
    OutboundId: UInt64;
    PeerId: string;
    Peer: IPeer;
    StableReady: Boolean;
    DirectHandshakeConfirmed: Boolean;
    ViaRelay: Boolean;
    VerifiedSource: TPeerEndpoint;
    VerifiedGeneration: UInt64;
    SendOutPin: ICommSender;
    ReceiveOutPin: ICommReceiver;
    WakeHandler: TProc;
    Engine: IConnectionReliable;
    Pool: ICommDataPool;
    RemoteBoot: string;
    RetiredRemoteIds: TArray<UInt64>;
    LifecycleRevision: UInt64;
    RotationReply: UInt64;
    DeliveryHandler: TProc<ICommData>;
    SendFailureHandler: TStableSendFailureEvent;
    StatusHandler: TProc<TStableConnectionStatus>;
    TraceHandler: TStableTraceEvent;
    TraceTag: TStableTraceTag;
    DataSent: TStableDataSentEvent;
    ResolvePeer: TFunc<string, TPeerEndpoint, IPeer>;
  end;

  TStableBusinessItem = record
    Data: ICommData;
    Attempted: Boolean;
  end;

  TStableSessionBusiness = class
  public
    SessionId: UInt64;
    Items: TList<TStableBusinessItem>;
    Submitted: Integer;
    constructor Create(ASessionId: UInt64);
    destructor Destroy; override;
  end;

  TStableConnection = class(TInterfacedObject, IStableConnection, ICommReceiver)
  private
    // FProtocolLock: TCriticalSection;
    FCloseRequested: Integer;
    FCloseInProgress: Boolean;
    FResetInProgress: Boolean;
    FChallenge: TStableChallenge;
    FSharedLock: TCriticalSection;
    FShared: TStableConnectionShared;
    FEndpoint: TPeerEndpoint;
    FLocalSocketId: Cardinal;
    // 借出发布前注入，Connection 工厂独占实例时清除，握手期间只读。
    FDeliveredChannelsPool: IDeliveredChannelsPool;
    FLocalId: string;
    FBootId: string;
    FLastReceivedAt: Int64;
    FLastHelloSentAt: Int64;
    FBusinessLock: TCriticalSection;
    FSessionBusiness: TObjectList<TStableSessionBusiness>;
    FSessionBusinessById: TDictionary<UInt64, TStableSessionBusiness>;
    FSendFragments: TInterfaceList;
    FAwaitingAck: TInterfaceList;
    FReceiveFragments: TInterfaceList;
    FControlQueue: TInterfaceList;
    FAckQueue: TInterfaceList;
    FOutboundQueue: TInterfaceList;
    FHelloRequests: Integer;
    FResetRequested: Integer;
    FStableDataTraceCount: Integer;
    FSendPacketsSent: Int64;
    FSendRejected: TStableSendRejectCounts;
    FSenderWorkDone: Int64;
    FReportedSenderWork: Int64;
    function ReadState: TStableConnectionState;
    procedure WriteState(const AValue: TStableConnectionState);
    function ReadInboundId: UInt64;
    procedure WriteInboundId(const AValue: UInt64);
    function ReadOutboundId: UInt64;
    procedure WriteOutboundId(const AValue: UInt64);
    function ReadPeerId: string;
    procedure WritePeerId(const AValue: string);
    function ReadPeer: IPeer;
    procedure WritePeer(const AValue: IPeer);
    function ReadStableReady: Boolean;
    function ReadSendOutPin: ICommSender;
    procedure WriteSendOutPin(const AValue: ICommSender);
    function ReadReceiveOutPin: ICommReceiver;
    procedure WriteReceiveOutPin(const AValue: ICommReceiver);
    function ReadWakeHandler: TProc;
    procedure WriteWakeHandler(const AValue: TProc);
    function ReadEngine: IConnectionReliable;
    procedure WriteEngine(const AValue: IConnectionReliable);
    function ReadShared(AEntered: PInt64 = nil; AAcquired: PInt64 = nil): TStableConnectionShared;
    function IsCurrentGeneration(AGeneration, ARemoteGeneration: UInt64;
      ARevision: UInt64 = 0): Boolean;
    property FState: TStableConnectionState read ReadState write WriteState;
    property FInboundId: UInt64 read ReadInboundId write WriteInboundId;
    property FOutboundId: UInt64 read ReadOutboundId write WriteOutboundId;
    property FPeerId: string read ReadPeerId write WritePeerId;
    property FPeer: IPeer read ReadPeer write WritePeer;
    property FStableReady: Boolean read ReadStableReady;
    property FSendOutPin: ICommSender read ReadSendOutPin write WriteSendOutPin;
    property FReceiveOutPin: ICommReceiver read ReadReceiveOutPin write WriteReceiveOutPin;
    property FOnSchedulerWake: TProc read ReadWakeHandler write WriteWakeHandler;
    property FReliable: IConnectionReliable read ReadEngine write WriteEngine;
    function ReadPool: ICommDataPool;
    procedure WritePool(const AValue: ICommDataPool);
    function ReadRemoteBoot: string;
    function ReadDeliveryHandler: TProc<ICommData>;
    procedure WriteDeliveryHandler(const AValue: TProc<ICommData>);
    function ReadStatusHandler: TProc<TStableConnectionStatus>;
    procedure WriteStatusHandler(const AValue: TProc<TStableConnectionStatus>);
    function ReadResolvePeer: TFunc<string, TPeerEndpoint, IPeer>;
    procedure WriteResolvePeer(const AValue: TFunc<string, TPeerEndpoint, IPeer>);
    property FPool: ICommDataPool read ReadPool write WritePool;
    property FOnDelivery: TProc<ICommData> read ReadDeliveryHandler write WriteDeliveryHandler;
    property FOnStatus: TProc<TStableConnectionStatus> read ReadStatusHandler write WriteStatusHandler;
    property FResolvePeer: TFunc<string, TPeerEndpoint, IPeer> read ReadResolvePeer write WriteResolvePeer;
    function GetEndpoint: TPeerEndpoint;
    function GetLocalSocketId: Cardinal;
    function UseVerifiedSource(AGeneration: UInt64; const ASource: TPeerEndpoint): Boolean;
    function IsVerifiedSource(const ASource: TPeerEndpoint): Boolean;
    function GetState: TStableConnectionState;
    function GetInboundId: UInt64;
    function GetOutboundId: UInt64;
    function GetPeerId: string;
    function GetStableReady: Boolean;
    procedure SendHandshake(AKind: Byte; ATarget: UInt64; ARevision: UInt64 = 0);
    procedure SendHelloForEpoch(ARevision: UInt64);
    procedure ReadHandshake(const AData: ICommData; AConfirmedRevision: UInt64 = 0);
    procedure ChallengeHello(const AData: ICommData; const AState: TStableConnectionShared;
      const AHello: THandshakeHeader; const ABytes: TBytes);
    procedure ReadProbe(const AData: ICommData);
    procedure TraceRecovery(const AState: TStableConnectionShared;
      const AAction: string; ARemoteId: UInt64);
    procedure TraceHandshakeRejection(const AData: ICommData;
      const AState: TStableConnectionShared; const AStage, AReason: string);
    function ResetEpoch(const AExpected: TStableConnectionShared;
      AInboundId, ARotationReply: UInt64; out ARevision: UInt64): Boolean;
    function MatchesLifecycle(const AState: TStableConnectionShared;
      ARevision: UInt64): Boolean;
    procedure AddEpochPacket(AQueue: TInterfaceList; const AData: ICommData;
      ARevision: UInt64);
    procedure ReportBusinessFailure(const AHandler: TStableSendFailureEvent;
      const AData: ICommData; AReason: TStableSendFailureReason);
    procedure ClearClosedBusiness(const AState: TStableConnectionShared);
    procedure ClearFragments(const AState: TStableConnectionShared; AClosing: Boolean);
    procedure HandleAcks;
    procedure TraceSlowCall(const AState: TStableConnectionShared;
      const AOperation: string; AStarted: Int64);
    procedure HandleReliableTransport;
    function FindSessionBusiness(ASessionId: UInt64): TStableSessionBusiness;
    function BusinessSessionCount: Integer;
    function ReadBusinessSession(AIndex: Integer; out ASessionId: UInt64): Boolean;
    procedure RemoveSessionBusiness(AQueue: TStableSessionBusiness);
    function PeekBusiness(ASessionId, ALocalEpoch, ARemoteEpoch: UInt64): ICommData;
    procedure SubmitReliableBusiness;
    procedure HandleResetRequest(AEngineResetRevision: UInt64 = 0);
    procedure HandleReliableReset;
    procedure HandleHelloRequest;
    procedure HandleOutboundFrames;
    procedure ReliableDelivered(const AData: ICommData;
      AGeneration, ARemoteGeneration, ARevision: UInt64;
      const AHandler: TProc<ICommData>);
    procedure SendPacketNow(const AData: ICommData; AGeneration: UInt64 = 0;
      ARemoteGeneration: UInt64 = 0;
      AEngineFrame: Boolean = False; ARevision: UInt64 = 0);
    procedure WakeScheduler;
    procedure ReportStatus(const AState: TStableConnectionShared;
      AOnline: Boolean; const AObservation: ICommData = nil);
    procedure ReportOffline(const AState: TStableConnectionShared);
    procedure TraceLifecycleFailure(const AState: TStableConnectionShared;
      const AStage: string; AError: Exception);
    function QueueCount(AQueue: TInterfaceList): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Initialize(const AEndpoint: TPeerEndpoint;
      const ADeliveredChannelsPool: IDeliveredChannelsPool = nil;
      ALocalSocketId: Cardinal = PRIMARY_SOCKET_ID);
    procedure Configure(const ALocalId, ABootId: string;
      const APool: ICommDataPool; const AOutput: ICommSender);
    procedure BindPeer(const APeer: IPeer);
    procedure SetReceiveOutPin(const APin: ICommReceiver);
    procedure SetPeerResolver(
      const AResolver: TFunc<string, TPeerEndpoint, IPeer>);
    procedure SetStatusHandler(const AHandler: TProc<TStableConnectionStatus>);
    procedure SetDeliveryHandler(const AHandler: TProc<ICommData>);
    procedure SetSendFailureHandler(const AHandler: TStableSendFailureEvent);
    procedure SetTraceHandlers(const ATrace: TStableTraceEvent;
      const ATraceTag: TStableTraceTag;
      const ADataSent: TStableDataSentEvent);
    procedure SetSchedulerWake(const AHandler: TProc);
    procedure QueueBusiness(const AData: ICommData);
    procedure SendPacket(const AData: ICommData);
    procedure SendHello;
    procedure PumpControl(AMaxPackets: Integer);
    procedure PumpReliable;
    procedure FlushReliableOutput;
    function PumpSender: Boolean;
    function StageNextFragment(ATargetPending: Integer = 1): Boolean;
    function SenderWaitTime(AMaximum: Cardinal): Cardinal;
    procedure RequestReset;
    function PendingControlCount: Integer;
    function PendingAckCount: Integer;
    procedure Receive(const AData: ICommData);
    procedure ResetSameEndpoint;
    procedure ResetForReuse;
    function ReadClosePath(out APath: TClosePath): Boolean;
    function CloseEpoch(ALocalId, ARemoteId: UInt64): Boolean;
    procedure Close;
    function PendingBusinessCount: Integer;
    function PendingSessionBusinessCount(ASessionId: UInt64): Integer;
    function GetLastReceivedAt: Int64;
    function HeartbeatDue(ANow, AInterval: Int64): Boolean;
    function GetStats: TStableStats;
    function PendingSendFragmentCount: Integer;
    function AwaitingAckCount: Integer;
    function IncompleteReceiveCount: Integer;
  end;

implementation

uses
  Winapi.Windows, System.Diagnostics, System.Math,
  P2P.StableFrames;

const
  SLOW_CONNECTION_CALL_US = 1000;

function StableSystemRandom(AAlgorithm: THandle; ABuffer: PByte; ASize, AFlags: Cardinal): Longint;
  stdcall; external 'bcrypt.dll' name 'BCryptGenRandom';

{作用：生成一次性探测包。使用位置：发起探测及换代挑战。
 实现方法：随机源失效时保留零值，由调用方放弃本次探测。
 写入时间：2026-12-28 22:58。}
class function TStableProbe.Create(ACommand: TStableProbeCommand; ATarget: UInt64): TStableProbe;
const
  SYSTEM_PREFERRED_RNG = 2;
begin
  Result := Default(TStableProbe);
  Result.Header.Version := ProtocolVersion;
  Result.Header.Kind := STABLE_PROBE_KIND;
  Result.Header.Target := ATarget;
  Result.Version := STABLE_PROBE_VERSION;
  Result.Command := ACommand;
  if StableSystemRandom(0, @Result.Nonce, SizeOf(Result.Nonce), SYSTEM_PREFERRED_RNG) <> 0 then
    Result.Nonce := TGUID.Empty;
end;

{作用：校验探测线格式。使用位置：Transport 与 Connection 的控制入口。
 实现方法：先检查尺寸和原始命令值，非法组合不交给状态机。
 写入时间：2026-12-28 22:58。}
class function TStableProbe.Decode(const AData: ICommData; out AValue: TStableProbe): Boolean;
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  Result := False;
  AData.BorrowPayload(ABytes, AOffset, ACount);
  if (ACount <> SizeOf(AValue)) or
    not (ABytes[AOffset + SizeOf(TConnectionHeader) + SizeOf(Byte)] in
    [Ord(spPing)..Ord(spReset)]) then
    Exit;
  Move(ABytes[AOffset], AValue, SizeOf(AValue));
  if (AValue.Header.Version <> ProtocolVersion) or (AValue.Header.Kind <> STABLE_PROBE_KIND) or
    (AValue.Header.Target = 0) or (AValue.Version <> STABLE_PROBE_VERSION) or
    IsEqualGUID(AValue.Nonce, TGUID.Empty) then
    Exit;
  if AValue.Command in [spPing, spPong] then
    Result := (AValue.OldId = 0) and (AValue.NewId = 0)
  else
    Result := (AValue.OldId <> 0) and (AValue.NewId <> 0) and (AValue.OldId <> AValue.NewId);
  Result := Result and (IsEqualGUID(AValue.PeerId, TGUID.Empty) = (AValue.Command = spPing))
    and (IsEqualGUID(AValue.BootId, TGUID.Empty) = (AValue.Command = spPing));
end;

{作用：提交一个完整的探测报文。使用位置：Stable 外侧发送 PIN。
 实现方法：复用握手包的头和载荷布局，不分配 Session。
 写入时间：2026-12-28 22:58。}
procedure TStableProbe.Send(const APool: ICommDataPool; const AOutput: ICommSender;
  const AEndpoint: TPeerEndpoint; ALocalSocketId: Cardinal);
var
  AData: ICommData;
  ABytes: TBytes;
begin
  AData := APool.Acquire;
  SetLength(ABytes, SizeOf(TStableProbe) - SizeOf(Header));
  Move(Version, ABytes[0], Length(ABytes));
  AData.SharePayload(ABytes);
  AData.SetConnectionHeader(Header, SizeOf(Header));
  AData.Endpoint := AEndpoint;
  AData.LocalSocketId := ALocalSocketId;
  AOutput.Send(AData);
end;

{作用：为一个连接代次生成非零入站编号。
 使用位置：首次初始化或同端点重连时。
 实现方法：从新 GUID 取 64 位，若为零则重试。
 写入时间：2026-11-18 16:40。}
function NewConnectionId: UInt64;
var
  AId: TGUID;
begin
  repeat
    CreateGUID(AId);
    Move(AId.D4[0], Result, SizeOf(Result));
  until Result <> 0;
end;

{作用：建立一个会话的独立业务队列。
 使用位置：单一发送 Pin 首次收到该 SessionID 时。
 实现方法：保存 SessionID 并创建持有业务接口的列表。
 写入时间：2026-11-22 23:53。}
constructor TStableSessionBusiness.Create(ASessionId: UInt64);
begin
  inherited Create;
  SessionId := ASessionId;
  Items := TList<TStableBusinessItem>.Create;
end;

{作用：释放会话队列持有的消息。
 使用位置：该队列交付完毕、连接关闭或被销毁时。
 实现方法：释放接口列表，由列表释放各消息引用。
 写入时间：2026-11-22 23:53。}
destructor TStableSessionBusiness.Destroy;
begin
  Items.Free;
  inherited Destroy;
end;

{作用：读取可靠业务在统一 Pin 上携带的 SessionID。
 使用位置：Connection 分派完整消息或处理该消息的交付回调。
 实现方法：借用有效范围并解码既有 VarInt 前缀，验证前缀后仍有业务内容。
 写入时间：2026-11-22 23:53。}
function BusinessSessionId(const AData: ICommData): UInt64;
var
  ABytes: TBytes;
  ACount, AHeaderSize: Integer;
begin
  AData.BorrowDatagram(ABytes, ACount);
  if not ReadVarInt(ABytes, Result, AHeaderSize) or (AHeaderSize >= ACount) then
    raise EArgumentException.Create('Stable message has no session payload');
end;

{作用：创建连接对象的四类接口缓冲区。
 使用位置：接口对象类工厂首次创建 Connection 时。
 实现方法：为完整业务块、待发分片、待 ACK 分片和接收分片分别建立列表。
 写入时间：2026-11-18 13:25。}
constructor TStableConnection.Create;
begin
  inherited Create;
  FSharedLock := TCriticalSection.Create;
  FBusinessLock := TCriticalSection.Create;
  FSessionBusiness := TObjectList<TStableSessionBusiness>.Create;
  FSessionBusinessById := TDictionary<UInt64, TStableSessionBusiness>.Create;
  // FProtocolLock := TCriticalSection.Create;
  FSendFragments := TInterfaceList.Create;
  FAwaitingAck := TInterfaceList.Create;
  FReceiveFragments := TInterfaceList.Create;
  FControlQueue := TInterfaceList.Create;
  FAckQueue := TInterfaceList.Create;
  FOutboundQueue := TInterfaceList.Create;
  FState := scClosed;
end;

{作用：释放连接对象及其缓冲区。
 使用位置：类工厂和其他持有者均释放接口后。
 实现方法：释放列表所持的接口引用，再调用父类析构。
 写入时间：2026-11-18 13:25。}
destructor TStableConnection.Destroy;
begin
  FReliable := nil;
  FOutboundQueue.Free;
  FAckQueue.Free;
  FControlQueue.Free;
  FReceiveFragments.Free;
  FAwaitingAck.Free;
  FSendFragments.Free;
  FSessionBusinessById.Free;
  FSessionBusiness.Free;
  FBusinessLock.Free;
  // FProtocolLock.Free;
  FSharedLock.Free;
  inherited Destroy;
end;

{作用：为借出的连接对象设置唯一网络端点。
 使用位置：Stable 为首次 HELLO 创建 Connection 时。
 实现方法：发布前保存端点与共享工厂引用，并进入等待握手状态。
 写入时间：2026-11-18 13:25。}
procedure TStableConnection.Initialize(const AEndpoint: TPeerEndpoint;
  const ADeliveredChannelsPool: IDeliveredChannelsPool; ALocalSocketId: Cardinal);
var
  AInboundId: UInt64;
begin
  AInboundId := NewConnectionId;
  FSharedLock.Enter;
  try
    if (FShared.State <> scClosed) or FCloseInProgress or FResetInProgress or
      (AEndpoint.IP = '') or (AEndpoint.Port = 0) then
      raise EArgumentException.Create('Invalid Stable connection endpoint or state');
    TInterlocked.Exchange(FCloseRequested, 0);
    Inc(FShared.LifecycleRevision);
    FEndpoint := AEndpoint;
    FLocalSocketId := ALocalSocketId;
    FDeliveredChannelsPool := ADeliveredChannelsPool;
    FShared.InboundId := AInboundId;
    FStableDataTraceCount := 0;
    TInterlocked.Exchange(FLastHelloSentAt, 0);
    TInterlocked.Exchange(FLastReceivedAt, Int64(GetTickCount64));
    FShared.State := scHandshaking;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：给连接配置本机身份和统一网络发送 Pin。
 使用位置：Stable 建立 Connection 并开始发握手前。
 实现方法：保存身份、启动代次、数据池和下层发送接口。
 写入时间：2026-11-18 16:40。}
procedure TStableConnection.Configure(const ALocalId, ABootId: string;
  const APool: ICommDataPool; const AOutput: ICommSender);
begin
  if (FState = scClosed) or (ALocalId = '') or (ABootId = '') or
    (APool = nil) or (AOutput = nil) then
    raise EArgumentException.Create('Invalid Stable handshake configuration');
  StringToGUID(ALocalId);
  StringToGUID(ABootId);
  FLocalId := ALocalId;
  FBootId := ABootId;
  FPool := APool;
  FSendOutPin := AOutput;
end;

{作用：把已确认的逻辑 Peer 引用绑定到 Connection。
 使用位置：Stable 根据握手身份取得 Peer 接口后。
 实现方法：要求连接已经得到相同的 Peer ID，保存强接口引用。
 写入时间：2026-11-18 16:57。}
procedure TStableConnection.BindPeer(const APeer: IPeer);
begin
  if (APeer = nil) or (FPeerId = '') or (APeer.Id <> FPeerId) then
    raise EArgumentException.Create('Stable connection Peer identity mismatch');
  FPeer := APeer;
  FPeer.Endpoint := FEndpoint;
end;

{作用：连接完整承载数据到统一内侧接收 Pin。
 使用位置：Stable 在完成内部接线时。
 实现方法：保存接收接口；关闭时解除引用。
 写入时间：2026-11-18 16:57。}
procedure TStableConnection.SetReceiveOutPin(const APin: ICommReceiver);
begin
  FReceiveOutPin := APin;
end;

{作用：设置通过父节点解析 Peer 身份的接口。
 使用位置：Stable 创建 Connection 并接线时。
 实现方法：保存回调，握手解码后向父节点取得唯一 IPeer。
 写入时间：2026-11-19 00:36。}
procedure TStableConnection.SetPeerResolver(
  const AResolver: TFunc<string, TPeerEndpoint, IPeer>);
begin
  FResolvePeer := AResolver;
end;

{作用：设置本连接的状态事件接收者。
 使用位置：Stable 创建 Connection 并开始发送线程前。
 实现方法：保存只负责入队的回调，关闭时解除引用。
 写入时间：2026-11-18 21:43。}
procedure TStableConnection.SetStatusHandler(
  const AHandler: TProc<TStableConnectionStatus>);
begin
  FOnStatus := AHandler;
end;

{作用：设置可靠完整块交付事件接收者。
 使用位置：Stable 创建 Connection 并开始发送线程前。
 实现方法：保存只负责入队的回调，业务处理由 Stable 的通讯线程执行。
 写入时间：2026-11-18 21:43。}
procedure TStableConnection.SetDeliveryHandler(
  const AHandler: TProc<ICommData>);
begin
  FOnDelivery := AHandler;
end;

{作用：发布失败回调。使用位置：Stable 创建 Connection 时。
 实现方法：在共享锁内保存回调。写入时间：2026-12-17 21:00。}
procedure TStableConnection.SetSendFailureHandler(const AHandler: TStableSendFailureEvent);
begin
  FSharedLock.Enter;
  try
    FShared.SendFailureHandler := AHandler;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：配置本连接的可靠传输诊断回调。
 使用位置：Stable 创建 Connection 时。
 实现方法：保存日志入队和文件标签回调，交给本连接独有的可靠组件。
 写入时间：2026-11-18 22:40。}
procedure TStableConnection.SetTraceHandlers(const ATrace: TStableTraceEvent;
  const ATraceTag: TStableTraceTag;
  const ADataSent: TStableDataSentEvent);
begin
  FSharedLock.Enter;
  try
    FShared.TraceHandler := ATrace;
    FShared.TraceTag := ATraceTag;
    FShared.DataSent := ADataSent;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：设置 Stable 级调度线程的唤醒回调。
 使用位置：Stable 创建或复用 Connection 时。
 实现方法：保存只置位事件的回调，关闭时解除引用。
 写入时间：2026-11-19 12:00。}
procedure TStableConnection.SetSchedulerWake(const AHandler: TProc);
begin
  FOnSchedulerWake := AHandler;
end;

{作用：通知 Stable 级调度器存在新的发送或接收工作。
 使用位置：业务块、ACK、握手、重置或状态变化入队后。
 实现方法：调用已配置的事件唤醒回调，不在调用方执行发送调度。
 写入时间：2026-11-19 12:00。}
procedure TStableConnection.WakeScheduler;
var
  AHandler: TProc;
begin
  AHandler := FOnSchedulerWake;
  if Assigned(AHandler) then
    AHandler();
end;

{作用：报告本连接的握手或离线状态。
 使用位置：Connection 握手确认、同端点重置及关闭时。
 实现方法：形成值类型快照，经 Stable 提供的线程安全入队回调交接。
 写入时间：2026-11-18 21:43。}
procedure TStableConnection.ReportStatus(const AState: TStableConnectionShared;
  AOnline: Boolean; const AObservation: ICommData);
var
  AStatus: TStableConnectionStatus;
begin
  if not Assigned(AState.StatusHandler) or (AState.PeerId = '') then
    Exit;
  AStatus.PeerId := AState.PeerId;
  AStatus.RemoteBoot := AState.RemoteBoot;
  AStatus.Generation := AState.InboundId;
  AStatus.RemoteGeneration := AState.OutboundId;
  AStatus.Endpoint := FEndpoint;
  AStatus.Online := AOnline;
  AStatus.ViaRelay := Assigned(AObservation) and AObservation.Context.ViaRelay;
  if Assigned(AObservation) then
    AStatus.ObservedEndpoint := AObservation.Endpoint
  else
    AStatus.ObservedEndpoint := FEndpoint;
  AStatus.StableReady := AOnline and AState.StableReady;
  AStatus.DirectHandshakeConfirmed := AStatus.StableReady and AState.DirectHandshakeConfirmed;
  AState.StatusHandler(AStatus);
end;

{作用：报告连接生命周期处理失败。
 使用位置：重置、关闭和离线通知的异常收尾。
 实现方法：通过已有诊断回调记录快照，回调不可用时写调试输出。
 写入时间：2026-12-17 18:35。}
procedure TStableConnection.TraceLifecycleFailure(const AState: TStableConnectionShared;
  const AStage: string; AError: Exception);
var
  AMessage: string;
begin
  AMessage := Format('connection.lifecycle_failure stage=%s endpoint=%s:%d local_id=%s %s: %s',
    [AStage, FEndpoint.IP, FEndpoint.Port, UIntToStr(AState.InboundId),
     AError.ClassName, AError.Message]);
  if Assigned(AState.TraceHandler) then
  begin
    try
      AState.TraceHandler(AState.PeerId, AMessage);
      Exit;
    except
      // 诊断失败不能中断生命周期收尾。
    end;
  end;
  OutputDebugString(PChar(AMessage));
end;

{作用：报告上一代连接离线。
 使用位置：重置或关闭取得旧就绪状态后。
 实现方法：锁外通知，单独处理通知失败，保留生命周期操作结果。
 写入时间：2026-12-17 18:35。}
procedure TStableConnection.ReportOffline(const AState: TStableConnectionShared);
begin
  if AState.State <> scReady then
    Exit;
  try
    ReportStatus(AState, False);
  except
    on AError: Exception do
      TraceLifecycleFailure(AState, 'offline_notification', AError);
  end;
end;

{作用：登记经打洞验证的入站源。使用位置：Stable 原地切换路径。
 实现方法：在共享锁内校验连接代次并设置来源。写入时间：2026-12-12 16:50。}
function TStableConnection.UseVerifiedSource(AGeneration: UInt64;
  const ASource: TPeerEndpoint): Boolean;
begin
  FSharedLock.Enter;
  try
    Result := (FShared.State = scReady) and FShared.StableReady and
      (FShared.InboundId = AGeneration);
    if Result then
    begin
      FShared.VerifiedSource := ASource;
      FShared.VerifiedGeneration := AGeneration;
    end;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：检查新直连源是否属于本连接。使用位置：Stable 入站分派。
 实现方法：在共享快照中比较端点及代次。写入时间：2026-12-12 16:50。}
function TStableConnection.IsVerifiedSource(const ASource: TPeerEndpoint): Boolean;
var
  AState: TStableConnectionShared;
begin
  AState := ReadShared;
  Result := (AState.State = scReady) and (AState.VerifiedGeneration = AState.InboundId) and
    (AState.VerifiedSource.Port <> 0) and (AState.VerifiedSource.Port = ASource.Port) and
    (AState.VerifiedSource.IP = ASource.IP);
end;

{作用：读取本连接的端点键。
 使用位置：Stable 循环查找 Connection 接口列表时。
 实现方法：返回初始化后固定的端点记录。
 写入时间：2026-11-18 13:25。}
function TStableConnection.GetEndpoint: TPeerEndpoint;
begin
  Result := FEndpoint;
end;

{作用：读取连接固定的本地路径。使用位置：发送、索引和回收。
  实现方法：借出后至归还前只读。写入时间：2026-12-29 11:08。}
function TStableConnection.GetLocalSocketId: Cardinal;
begin
  Result := FLocalSocketId;
end;

{作用：读取连接当前生命周期状态。
 使用位置：Stable 管理连接创建、超时及重置时。
 实现方法：返回本对象持有的状态值。
 写入时间：2026-11-18 13:25。}
function TStableConnection.GetState: TStableConnectionState;
begin
  Result := FState;
end;

{作用：读取当前代次的本机入站连接编号。
 使用位置：握手包编码和独立线格式诊断。
 实现方法：返回初始化或重连时生成的非零编号。
 写入时间：2026-11-18 16:40。}
function TStableConnection.GetInboundId: UInt64;
begin
  Result := FInboundId;
end;

{作用：读取对端公布的入站连接编号。
 使用位置：握手诊断和后续业务包封装。
 实现方法：返回已验证握手中保存的编号。
 写入时间：2026-11-18 16:49。}
function TStableConnection.GetOutboundId: UInt64;
begin
  Result := FOutboundId;
end;

{作用：读取握手确认的对端 Peer 身份。
 使用位置：后续 Stable 向内侧标记数据身份时。
 实现方法：返回握手保存的 GUID 文本。
 写入时间：2026-11-18 16:49。}
function TStableConnection.GetPeerId: string;
begin
  Result := FPeerId;
end;

{作用：读取 Stable 版本握手是否完成。
 使用位置：后续可靠分片发送资格判断。
 实现方法：返回收到有效 Stable HELLO_ACK 后的标记。
 写入时间：2026-11-18 16:49。}
function TStableConnection.GetStableReady: Boolean;
begin
  Result := FStableReady;
end;

{作用：读取本代连接最近收到有效报文的时间。
 使用位置：Stable 通讯线程检查连接失活时。
 实现方法：原子读取单调毫秒时间戳。
 写入时间：2026-11-18 21:43。}
function TStableConnection.GetLastReceivedAt: Int64;
begin
  Result := TInterlocked.Read(FLastReceivedAt);
end;

{作用：判断已就绪连接是否需要主动心跳。使用位置：Stable 检查空闲连接时。
 实现方法：分别检查最近收到报文和上次发出 HELLO 的时间，两个间隔都满足时才发送。
 写入时间：2026-12-01 18:20。}
function TStableConnection.HeartbeatDue(ANow, AInterval: Int64): Boolean;
begin
  Result := (ANow - GetLastReceivedAt >= AInterval) and
    (ANow - TInterlocked.Read(FLastHelloSentAt) >= AInterval);
end;

{作用：读取本连接可靠状态的指标快照。
 使用位置：Stable 生成运行期逐 Peer 统计时。
 实现方法：保护可靠对象的生命周期，再读取其独立指标。
 写入时间：2026-11-18 22:20。}
function TStableConnection.GetStats: TStableStats;
var
  AState: TStableConnectionShared;
  AStable: Boolean;
  AReason: TStableSendReject;
begin
  AState := ReadShared;
  Result := Default(TStableStats);
  if AState.Engine <> nil then
    Result := AState.Engine.Snapshot;
  Result.PeerId := AState.PeerId;
  for AStable := False to True do
    for AReason := Low(TStableSendReject) to High(TStableSendReject) do
      Result.SendRejected[AStable, AReason] := TInterlocked.Read(FSendRejected[AStable, AReason]);
end;

{作用：构造一个 Connection 握手数据报。
 使用位置：首次和周期 HELLO，以及后续握手应答。
 实现方法：沿用现有包头、启动代次、编号和版本，经统一网络发送 Pin 输出。
 写入时间：2026-11-18 16:40。}
procedure TStableConnection.SendHandshake(AKind: Byte; ATarget, ARevision: UInt64);
var
  AHandshake: THandshakeHeader;
  AHeader: TConnectionHeader;
  AData: ICommData;
  AVersion: Byte;
  AState: TStableConnectionShared;
begin
  AState := ReadShared;
  if not MatchesLifecycle(AState, ARevision) then
    Exit;
  if (AState.Pool = nil) or (AState.SendOutPin = nil) then
    raise EInvalidOpException.Create('Stable handshake is not configured');
  AHandshake.PeerId := StringToGUID(FLocalId);
  AHandshake.BootId := StringToGUID(FBootId);
  AHandshake.InboundId := AState.InboundId;
  AHandshake.RotationReply := AState.RotationReply;
  AData := AState.Pool.Acquire;
  if AKind in [StableHelloPacket, StableHelloAckPacket] then
  begin
    AVersion := StableVersion;
    AData.PushHeader(AVersion, SizeOf(AVersion));
  end;
  AData.PushHeader(AHandshake, SizeOf(AHandshake));
  AHeader.Version := ProtocolVersion;
  AHeader.Kind := AKind;
  AHeader.Target := ATarget;
  AData.SetConnectionHeader(AHeader, SizeOf(AHeader));
  AData.LocalSocketId := FLocalSocketId;
  AData.Endpoint := FEndpoint;
  AState.SendOutPin.Send(AData);
  if AKind = HelloPacket then
    TInterlocked.Exchange(FLastHelloSentAt, Int64(GetTickCount64));
  TInterlocked.Increment(FSendPacketsSent);
end;

{作用：向对端发起普通和 Stable 两种连接握手。
 使用位置：Connection 发送状态执行者决定发起 HELLO 时。
 实现方法：两类报文都使用相同的外侧数据发送 Pin 和当前端点。
 写入时间：2026-11-18 16:40。}
procedure TStableConnection.SendHello;
begin
  SendHelloForEpoch(0);
end;

{作用：为仍有效的代次请求发送 HELLO。
 使用位置：主动握手和对端换代完成后。
 实现方法：短锁内登记请求或取得代次，锁外唤醒或直接发送。
 写入时间：2026-12-17 18:35。}
procedure TStableConnection.SendHelloForEpoch(ARevision: UInt64);
var
  AHandler: TProc;
begin
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, ARevision) then
      Exit;
    ARevision := FShared.LifecycleRevision;
    AHandler := FShared.WakeHandler;
    if Assigned(AHandler) then
      TInterlocked.Increment(FHelloRequests);
  finally
    FSharedLock.Leave;
  end;
  if Assigned(AHandler) then
    AHandler()
  else
  begin
    SendHandshake(HelloPacket, 0, ARevision);
    SendHandshake(StableHelloPacket, 0, ARevision);
  end;
end;

{作用：在队列锁内查找 Session 对应的可靠业务队列。
 使用位置：入队、提交结算和交付回调。
 实现方法：按实际 SessionID 查字典，不为业务类型设分支。
 写入时间：2026-11-22 23:53。}
function TStableConnection.FindSessionBusiness(ASessionId: UInt64): TStableSessionBusiness;
begin
  if not FSessionBusinessById.TryGetValue(ASessionId, Result) then
    Result := nil;
end;

{作用：记录一次扫描所包含的会话数量。
 使用位置：Connection 开始一次业务调度时。
 实现方法：加锁读取当前队列数，后来追加的会话留到下一轮。
 写入时间：2026-11-23 00:04。}
function TStableConnection.BusinessSessionCount: Integer;
begin
  FBusinessLock.Enter;
  try
    Result := FSessionBusiness.Count;
  finally
    FBusinessLock.Leave;
  end;
end;

{作用：移除已发完且已交付的队列。
 使用位置：交付和普通发送完成后，调用者已持有业务注册表锁。
 实现方法：先移除非所有者的字典索引，再由队列列表销毁对象。
 写入时间：2026-11-23 00:04。}
procedure TStableConnection.RemoveSessionBusiness(AQueue: TStableSessionBusiness);
begin
  FSessionBusinessById.Remove(AQueue.SessionId);
  FSessionBusiness.Remove(AQueue);
end;

{作用：读取当前队列位置对应的 SessionID。
 使用位置：调度轮次扫描业务队列时。
 实现方法：在队列锁内检查位置，只把编号带到锁外。
 写入时间：2026-11-22 23:57。}
function TStableConnection.ReadBusinessSession(AIndex: Integer;
  out ASessionId: UInt64): Boolean;
begin
  FBusinessLock.Enter;
  try
    Result := AIndex < FSessionBusiness.Count;
    if Result then
      ASessionId := FSessionBusiness[AIndex].SessionId;
  finally
    FBusinessLock.Leave;
  end;
end;

{作用：借用一个会话队列尚未提交的队首。
 使用位置：普通发送与可靠业务准入。
 实现方法：队列锁内取得消息强引用，调用者在锁外发送。
 写入时间：2026-11-22 23:57。}
function TStableConnection.PeekBusiness(ASessionId, ALocalEpoch, ARemoteEpoch: UInt64): ICommData;
var
  AQueue: TStableSessionBusiness;
  AContext: TCommContext;
  AItem: TStableBusinessItem;
  ARejected: ICommData;
  AReason: TStableSendFailureReason;
  AState: TStableConnectionShared;
begin
  Result := nil;
  AReason := sfrStaleContext;
  AState := ReadShared;
  FBusinessLock.Enter;
  try
    AQueue := FindSessionBusiness(ASessionId);
    if not IsCurrentGeneration(ALocalEpoch, ARemoteEpoch, AState.LifecycleRevision) then
      Exit;
    if Assigned(AQueue) and (AQueue.Submitted < AQueue.Items.Count) then
    begin
      AItem := AQueue.Items[AQueue.Submitted];
      Result := AItem.Data;
      AContext := Result.Context;
      if Assigned(AContext.SendTicket) and AContext.SendTicket.Cancelled then
        AReason := sfrCancelled;
      if (AReason = sfrCancelled) or
        ((AContext.LocalEpoch <> 0) and ((AContext.LocalEpoch <> ALocalEpoch) or
        (AContext.RemoteEpoch <> ARemoteEpoch))) then
      begin
        if not AItem.Attempted then
          ARejected := Result;
        AQueue.Items.Delete(AQueue.Submitted);
        if AQueue.Items.Count = 0 then
          RemoveSessionBusiness(AQueue);
        TInterlocked.Increment(FSenderWorkDone);
        Result := nil;
      end;
    end;
  finally
    FBusinessLock.Leave;
  end;
  if Assigned(ARejected) then
    ReportBusinessFailure(AState.SendFailureHandler, ARejected, AReason);
end;

{作用：缓冲一个完整待发业务数据块。
 使用位置：Stable 依据目标端点分派内侧输入后。
 实现方法：非 Stable 数据当场发送，只有 Stable 块按 SessionID 加入队列。
 写入时间：2026-11-18 13:25。}
procedure TStableConnection.QueueBusiness(const AData: ICommData);
var
  ASessionId: UInt64;
  AQueue: TStableSessionBusiness;
  AItem: TStableBusinessItem;
begin
  if not Assigned(AData) then
    raise EArgumentException.Create('Stable connection cannot queue business data');
  if not AData.RequiresStable then
  begin
    SendPacket(AData);
    Exit;
  end;
  ASessionId := BusinessSessionId(AData);
  // 注册表、提交游标与关闭清理共用此锁；协议解码与唤醒放在锁外。
  FBusinessLock.Enter;
  try
    if (FState = scClosed) or
      (TInterlocked.CompareExchange(FCloseRequested, 0, 0) <> 0) then
      raise EArgumentException.Create('Stable connection cannot queue business data');
    AQueue := FindSessionBusiness(ASessionId);
    if not Assigned(AQueue) then
    begin
      AQueue := TStableSessionBusiness.Create(ASessionId);
      try
        FSessionBusinessById.Add(ASessionId, AQueue);
        FSessionBusiness.Add(AQueue);
      except
        FSessionBusinessById.Remove(ASessionId);
        AQueue.Free;
        raise;
      end;
    end;
    AItem.Data := AData;
    AItem.Attempted := False;
    AQueue.Items.Add(AItem);
  finally
    FBusinessLock.Leave;
  end;
  WakeScheduler;
end;

{作用：为普通或可靠承载包写入 Connection 外层头。
 使用位置：Stable 发送线程选中本连接待发报文时。
 实现方法：核对连接与目标身份，按可靠标记选包类别并经统一 UDP 发送 Pin 输出。
 写入时间：2026-11-18 16:57。}
procedure TStableConnection.SendPacket(const AData: ICommData);
begin
  if AData = nil then
    raise EArgumentNilException.Create('Stable connection send data is nil');
  if not AData.RequiresStable then
    AData.DeliveryAccepted := False;
  SendPacketNow(AData);
end;

{作用：在调用线程直发数据报或由调度线程输出可靠帧。
 使用位置：发送线程处理业务或可靠帧队列时。
 实现方法：校验连接身份和长度，写连接头后调用统一 UDP 发送 Pin。
 写入时间：2026-11-18 20:41。}
procedure TStableConnection.SendPacketNow(const AData: ICommData;
  AGeneration, ARemoteGeneration: UInt64; AEngineFrame: Boolean; ARevision: UInt64);
var
  AHeader: TConnectionHeader;
  AContext: TCommContext;
  AStableBytes: TBytes;
  AStableDataHeader: TStableDataHeader;
  AStablePacketNo: UInt64;
  AState: TStableConnectionShared;
  AReason: TStableSendReject;
begin
  AState := ReadShared;
  if not Assigned(AData) then
    raise EArgumentNilException.Create('Stable connection send data is nil');
  if (AGeneration <> 0) and ((AGeneration <> AState.InboundId) or
    (ARemoteGeneration <> AState.OutboundId)) then
  begin
    TInterlocked.Increment(FSendRejected[AData.RequiresStable, ssrEngineEpoch]);
    Exit;
  end;
  AContext := AData.Context;
  if (AContext.LocalEpoch <> 0) and ((AContext.LocalEpoch <> AState.InboundId) or
    (AContext.RemoteEpoch <> AState.OutboundId)) then
  begin
    TInterlocked.Increment(FSendRejected[AData.RequiresStable, ssrDataEpoch]);
    Exit;
  end;
  AStablePacketNo := 0;
  if AData.RequiresStable and (FStableDataTraceCount < 8) then
  begin
    AStableBytes := AData.CopyPayload;
    if ReadStableData(AStableBytes, AStableDataHeader) and
      (AStableDataHeader.PacketNo <= 8) then
    begin
      AStablePacketNo := AStableDataHeader.PacketNo;
      Inc(FStableDataTraceCount);
    end;
  end;
  AReason := ssrNone;
  if not MatchesLifecycle(AState, ARevision) then
    AReason := ssrLifecycle
  else if (AState.State <> scReady) and not AEngineFrame then
    AReason := ssrConnectionNotReady
  else if (AState.OutboundId = 0) or not Assigned(AState.Peer) then
    AReason := ssrBindingMissing
  else if not Assigned(AState.SendOutPin) then
    AReason := ssrPinMissing
  else if (AData.InnerSize <= 0) or (AData.InnerSize > 1200 - SizeOf(AHeader)) then
    AReason := ssrInvalidLength
  else if AContext.PeerId <> AState.PeerId then
    AReason := ssrPeerMismatch
  else if AData.RequiresStable and not AState.StableReady and not AEngineFrame then
    AReason := ssrStableNotReady;
  if AReason <> ssrNone then
  begin
    TInterlocked.Increment(FSendRejected[AData.RequiresStable, AReason]);
    if (AStablePacketNo <> 0) and Assigned(AState.TraceHandler) then
      AState.TraceHandler(AState.PeerId, Format(
        'data-wire-drop packet=%d reason=%d state=%d context_peer=%s',
        [AStablePacketNo, Ord(AReason), Ord(AState.State), AContext.PeerId]));
    Exit;
  end;
  if AData.RequiresStable then
    AHeader.Kind := StablePacket
  else
  begin
    AHeader.Kind := DataPacket;
    AContext.RealtimeDatagram := True;
    AData.Context := AContext;
  end;
  AHeader.Version := ProtocolVersion;
  AHeader.Target := AState.OutboundId;
  AData.Peer := AState.Peer;
  AData.SetConnectionHeader(AHeader, SizeOf(AHeader));
  AData.LocalSocketId := FLocalSocketId;
  AData.Endpoint := FEndpoint;
  if (AStablePacketNo <> 0) and Assigned(AState.TraceHandler) then
    AState.TraceHandler(AState.PeerId, Format(
      'data-wire-submit packet=%d stable_ready=%d endpoint=%s:%d',
      [AStablePacketNo, Ord(AState.StableReady), FEndpoint.IP, FEndpoint.Port]));
  AState.SendOutPin.Send(AData);
  TInterlocked.Increment(FSendPacketsSent);
end;

{作用：接收并分类 Connection 网络报文。
 使用位置：后续 Stable 按端点分派网络数据时。
 实现方法：握手报文入控制队列；已建立连接的数据包校验后剥离外层头并送内侧 Pin。
 写入时间：2026-11-18 13:25。}
procedure TStableConnection.Receive(const AData: ICommData);
var
  ABytes: TBytes;
  AStableBytes: TBytes;
  AHeader: TConnectionHeader;
  AStableHeader: TStableDataHeader;
  AContext: TCommContext;
  AAck: TStableAckHeader;
  ARange: TStablePacketRange;
  AReceiveResult: string;
  AReceiveEntryStamp, ALockAcquiredStamp, ALockWaitUs: Int64;
  AAckFingerprint, AAckLargest: UInt64;
  AAckQueueDepth: Integer;
  AState: TStableConnectionShared;
begin
  AState := ReadShared(@AReceiveEntryStamp, @ALockAcquiredStamp);
  ALockWaitUs := Max(Int64(0),
    (ALockAcquiredStamp - AReceiveEntryStamp) * 1000000 div
      TStopwatch.Frequency);
  if AData = nil then
    raise EArgumentException.Create('Stable connection cannot receive data');
  if AState.State = scClosed then
  begin
    TraceHandshakeRejection(AData, AState, 'receive', 'closed');
    Exit;
  end;
  if not MatchesLifecycle(AState, 0) then
    Exit;
  if AState.Pool <> nil then
  begin
    if ((AData.Endpoint.IP <> FEndpoint.IP) or (AData.Endpoint.Port <> FEndpoint.Port)) and
      (AData.Context.ViaRelay or (AState.VerifiedGeneration <> AState.InboundId) or
       (AData.Endpoint.IP <> AState.VerifiedSource.IP) or
       (AData.Endpoint.Port <> AState.VerifiedSource.Port)) then
    begin
      TraceHandshakeRejection(AData, AState, 'receive', 'source_endpoint_mismatch');
      Exit;
    end;
    ABytes := AData.CopyPayload;
    if (Length(ABytes) < SizeOf(AHeader)) or (Length(ABytes) > 1200) then
    begin
      TraceHandshakeRejection(AData, AState, 'receive', 'invalid_length');
      Exit;
    end;
    Move(ABytes[0], AHeader, SizeOf(AHeader));
    if AHeader.Version <> ProtocolVersion then
    begin
      TraceHandshakeRejection(AData, AState, 'receive', 'connection_version_mismatch');
      Exit;
    end;
    if (AHeader.Kind = StablePacket) and
      (Length(ABytes) >= SizeOf(AHeader) + SizeOf(AStableHeader)) and
      (ABytes[SizeOf(AHeader)] = StableDataFrame) then
    begin
      Move(ABytes[SizeOf(AHeader)], AStableHeader, SizeOf(AStableHeader));
      if AStableHeader.PacketNo <= 8 then
      begin
        AStableBytes := Copy(ABytes, SizeOf(AHeader),
          Length(ABytes) - SizeOf(AHeader));
        if ReadStableData(AStableBytes, AStableHeader) then
        begin
          if AState.State <> scReady then
            AReceiveResult := 'connection_not_ready'
          else if AHeader.Target <> AState.InboundId then
            AReceiveResult := 'target_mismatch'
          else if AState.Peer = nil then
            AReceiveResult := 'peer_not_bound'
          else if not AState.StableReady then
            AReceiveResult := 'stable_not_ready'
          else if AState.ReceiveOutPin = nil then
            AReceiveResult := 'receive_pin_missing'
          else if AState.Engine = nil then
            AReceiveResult := 'reliable_engine_missing'
          else
            AReceiveResult := 'admitted';
          if Assigned(AState.TraceHandler) then
            AState.TraceHandler(AState.PeerId, Format(
              'data-ingress packet=%d message=%d channel=%d result=%s state=%d stable_ready=%d reliable=%d',
              [AStableHeader.PacketNo, AStableHeader.MessageNo,
               AStableHeader.ChannelId, AReceiveResult, Ord(AState.State),
               Ord(AState.StableReady), Ord(Assigned(AState.Engine))]));
        end;
      end;
    end;
    if AHeader.Kind in [HelloPacket, HelloAckPacket, STABLE_PROBE_KIND,
      StableHelloPacket, StableHelloAckPacket] then
    begin
      AddEpochPacket(FControlQueue, AData, AState.LifecycleRevision);
      WakeScheduler;
      Exit;
    end;
    if AHeader.Kind in [DataPacket, StablePacket] then
    begin
      if (Length(ABytes) <= SizeOf(AHeader)) or
        (AHeader.Target <> AState.InboundId) or not Assigned(AState.Peer) or
        ((AHeader.Kind = StablePacket) and not Assigned(AState.Engine)) then
        Exit;
      if (AHeader.Kind = StablePacket) and
        (Length(ABytes) > SizeOf(AHeader)) and
        (ABytes[SizeOf(AHeader)] = StableAckFrame) then
      begin
        AStableBytes := Copy(ABytes, SizeOf(AHeader),
          Length(ABytes) - SizeOf(AHeader));
        if not TryReadStableAck(AStableBytes, AAck) then
          Exit;
        TInterlocked.Exchange(FLastReceivedAt, Int64(GetTickCount64));
        AddEpochPacket(FAckQueue, AData, AState.LifecycleRevision);
        if (ALockWaitUs >= SLOW_CONNECTION_CALL_US) and Assigned(AState.TraceHandler) then
        begin
          AAckFingerprint := StableAckFingerprint(AStableBytes);
          AAckLargest := AAck.AckThrough;
          if AAck.RangeCount > 0 then
          begin
            ARange := GetStableAckRange(AStableBytes, 0);
            AAckLargest := Max(AAckLargest, ARange.Last);
          end;
          AAckQueueDepth := FAckQueue.Count;
          AState.TraceHandler(AState.PeerId, Format(
            'ack-lock-wait ack_fp=%s receive_entry_qpc=%d lock_acquired_qpc=%d lock_wait_us=%d queue_depth=%d through=%d largest=%d range_count=%d channel=%d delivered=%d',
            [IntToHex(Int64(AAckFingerprint shr 32), 8) +
             IntToHex(Int64(AAckFingerprint and $FFFFFFFF), 8),
             AReceiveEntryStamp,
             ALockAcquiredStamp, ALockWaitUs, AAckQueueDepth,
             AAck.AckThrough, AAckLargest, AAck.RangeCount,
             AAck.ChannelId, AAck.DeliveredThrough]));
        end;
        WakeScheduler;
        Exit;
      end;
      if AState.ReceiveOutPin = nil then
        Exit;
      if not AData.Consume(SizeOf(AHeader)) then
        Exit;
      TInterlocked.Exchange(FLastReceivedAt, Int64(GetTickCount64));
      AContext := Default(TCommContext);
      AContext.PeerId := AState.PeerId;
      AContext.LocalEpoch := AState.InboundId;
      AContext.RemoteEpoch := AState.OutboundId;
      AData.Context := AContext;
      AData.Peer := AState.Peer;
      AData.RequiresStable := AHeader.Kind = StablePacket;
      if AData.RequiresStable then
      begin
        if AState.Engine <> nil then
        begin
          AState.Engine.Receive(AData);
          WakeScheduler;
        end;
      end
      else
        AState.ReceiveOutPin.Receive(AData);
      Exit;
    end;
    Exit;
  end;
  AddEpochPacket(FReceiveFragments, AData, AState.LifecycleRevision);
end;

{作用：在发送状态执行者上处理收到的握手控制包。
 使用位置：后续 Connection 发送线程轮次，当前供独立诊断。
 实现方法：锁内取出强引用，锁外校验握手并按需输出应答。
 写入时间：2026-11-18 16:49。}
procedure TStableConnection.PumpControl(AMaxPackets: Integer);
var
  AIndex: Integer;
  AData: ICommData;
begin
  if AMaxPackets <= 0 then
    Exit;
  for AIndex := 1 to AMaxPackets do
  begin
    // 保留锁：控制包消费与关闭/重置的 Clear 可能并发；检查、取得强引用和删除作为一个短操作。
    FControlQueue.Lock;
    try
      if FControlQueue.Count = 0 then
        Exit;
      AData := FControlQueue[0] as ICommData;
      FControlQueue.Delete(0);
      TInterlocked.Increment(FSenderWorkDone);
    finally
      FControlQueue.Unlock;
    end;
    ReadHandshake(AData);
  end;
end;

{作用：读取待处理的握手控制包数量。
 使用位置：握手诊断和后续发送唤醒。
 实现方法：复用加锁队列计数方法。
 写入时间：2026-11-18 16:49。}
function TStableConnection.PendingControlCount: Integer;
begin
  Result := QueueCount(FControlQueue);
end;

{作用：读取待发送线程处理的 ACK 数量。
 使用位置：Connection 发送状态执行者和独立诊断。
 实现方法：读取 ACK 接口队列的加锁计数。
 写入时间：2026-11-18 19:46。}
function TStableConnection.PendingAckCount: Integer;
begin
  Result := QueueCount(FAckQueue);
end;

{作用：在发送侧推进本连接的 ACK、分片及恢复状态。
 使用位置：Stable 发送线程轮次。
 实现方法：先处理接收线程交来的 ACK，再提交待发业务块，最后运行本连接的可靠调度。
 写入时间：2026-11-18 19:57。}
procedure TStableConnection.PumpReliable;
begin
  HandleAcks;
  HandleReliableTransport;
end;

{作用：按第一阶段顺序提交业务块并准备待发分片。
 使用位置：Stable 级发送调度线程的公平 Peer 轮次。
 实现方法：先受通道/字节额度约束地提交完整块，再按目标水位排入分片描述。
 写入时间：2026-11-19 12:00。}
function TStableConnection.StageNextFragment(ATargetPending: Integer): Boolean;
var
  AState: TStableConnectionShared;
  AStarted: Int64;
begin
  AState := ReadShared;
  Result := False;
  if (AState.State <> scReady) or not AState.StableReady or (AState.Engine = nil) then
    Exit;
  HandleAcks;
  SubmitReliableBusiness;
  AStarted := 0;
  if Assigned(AState.TraceHandler) then
    AStarted := TStopwatch.GetTimeStamp;
  Result := AState.Engine.StageNextFragment(AState.PeerId, ATargetPending);
  if Assigned(AState.TraceHandler) then
    TraceSlowCall(AState, 'stage-fragment', AStarted);
end;

{作用：从通讯线程请求同端点连接重新握手。
 使用位置：Stable 检测已建立连接长时间失活时。
 实现方法：只设置原子请求标记并唤醒专属发送线程，不跨线程直接清理分片状态。
 写入时间：2026-11-18 21:43。}
procedure TStableConnection.RequestReset;
begin
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, 0) then
      Exit;
    TInterlocked.Exchange(FResetRequested, 1);
  finally
    FSharedLock.Leave;
  end;
  WakeScheduler;
end;

{作用：执行本 Connection 的第二阶段发送轮次。
 使用位置：Stable 级发送调度线程按 Peer 轮转时。
 实现方法：处理重置/握手、ACK 和可靠发送；汇总实际发包及队列消费/提交进展。
 写入时间：2026-11-19 12:00。}
function TStableConnection.PumpSender: Boolean;
var
  ASentBefore: Int64;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, AControlDone, AAckDone, ABusinessDone, AReliableDone, AEnd: Int64;
  AState: TStableConnectionShared;
{$ENDIF}
begin
  ASentBefore := TInterlocked.Read(FSendPacketsSent);
  if FState = scClosed then
    Exit(False);
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart := TStopwatch.GetTimeStamp;
{$ENDIF}
  HandleResetRequest;
  HandleHelloRequest;
  PumpControl(64);
  HandleReliableReset;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AControlDone := TStopwatch.GetTimeStamp;
{$ENDIF}
  HandleAcks;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AAckDone := TStopwatch.GetTimeStamp;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
  ABusinessDone := TStopwatch.GetTimeStamp;
{$ENDIF}
  HandleReliableTransport;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AReliableDone := TStopwatch.GetTimeStamp;
{$ENDIF}
  HandleOutboundFrames;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEnd := TStopwatch.GetTimeStamp;
  if AEnd - AStart >= TStopwatch.Frequency div 500 then
  begin
    AState := ReadShared;
    if Assigned(AState.TraceHandler) then
      AState.TraceHandler(AState.PeerId, Format(
        'connection-slow-pump start_qpc=%d control_end_qpc=%d ack_end_qpc=%d business_end_qpc=%d reliable_end_qpc=%d end_qpc=%d',
        [AStart, AControlDone, AAckDone, ABusinessDone, AReliableDone, AEnd]));
  end;
{$ENDIF}
  // 本轮 ACK、控制包和提交也算工作；包含第一阶段在本次 PumpSender 前完成的进展。
  Result := (TInterlocked.Read(FSendPacketsSent) <> ASentBefore) or
    (TInterlocked.Read(FSenderWorkDone) <> FReportedSenderWork);
  FReportedSenderWork := TInterlocked.Read(FSenderWorkDone);
end;

{作用：取得本连接下一次可靠发送的等待期限。
 使用位置：统一调度轮次没有立即发包时。
 实现方法：转发可靠引擎按 pacing/ACK/PTO 计算的既有最早期限。
 写入时间：2026-11-19 12:00。}
function TStableConnection.SenderWaitTime(AMaximum: Cardinal): Cardinal;
var
  AState: TStableConnectionShared;
begin
  AState := ReadShared;
  if AState.Engine <> nil then
    Result := AState.Engine.WaitTime(AMaximum)
  else
    Result := AMaximum;
end;

{作用：释放已经由对端确认交付的完整待发块。
 使用位置：本连接可靠传输对象报告交付时。
 实现方法：在接口列表中删除对应强引用并调整已提交游标。
 写入时间：2026-11-18 19:57。}
procedure TStableConnection.ReliableDelivered(const AData: ICommData;
  AGeneration, ARemoteGeneration, ARevision: UInt64; const AHandler: TProc<ICommData>);
var
  AIndex: Integer;
  ASessionId: UInt64;
  AQueue: TStableSessionBusiness;
begin
  ASessionId := BusinessSessionId(AData);
  // 删除与游标调整必须和提交、重置及关闭互斥。
  FBusinessLock.Enter;
  try
    if IsCurrentGeneration(AGeneration, ARemoteGeneration, ARevision) then
    begin
      AQueue := FindSessionBusiness(ASessionId);
      if Assigned(AQueue) then
        for AIndex := 0 to AQueue.Submitted - 1 do
          if AQueue.Items[AIndex].Data = AData then
          begin
            AQueue.Items.Delete(AIndex);
            Dec(AQueue.Submitted);
            if AQueue.Items.Count = 0 then
              RemoveSessionBusiness(AQueue);
            Break;
          end;
    end;
  finally
    FBusinessLock.Leave;
  end;
  if Assigned(AHandler) then
    AHandler(AData);
end;

{作用：记录握手被拒绝的阶段和原因。使用位置：Connection 接收与握手校验。
 实现方法：只读取握手头元数据，交给已有诊断回调。写入时间：2026-12-12 16:28。}
procedure TStableConnection.TraceHandshakeRejection(const AData: ICommData;
  const AState: TStableConnectionShared; const AStage, AReason: string);
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
  AHeader: TConnectionHeader;
  AHandshake: THandshakeHeader;
  APeerId: string;
begin
  if not Assigned(AState.TraceHandler) then
    Exit;
  AData.BorrowPayload(ABytes, AOffset, ACount);
  if (ACount < 2) or not (ABytes[AOffset + 1] in
    [HelloPacket, HelloAckPacket, StableHelloPacket, StableHelloAckPacket]) then
    Exit;
  AHeader := Default(TConnectionHeader);
  if ACount >= SizeOf(AHeader) then
    Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  AHandshake := Default(THandshakeHeader);
  APeerId := 'unknown';
  if ACount >= SizeOf(AHeader) + SizeOf(AHandshake) then
  begin
    Move(ABytes[AOffset + SizeOf(AHeader)], AHandshake, SizeOf(AHandshake));
    APeerId := GUIDToString(AHandshake.PeerId);
  end;
  AState.TraceHandler(APeerId, Format(
    'connection.handshake_rejected stage=%s reason=%s endpoint=%s:%d kind=%d version=%d bytes=%d peer=%s remote_id=%s target_id=%s local_id=%s',
    [AStage, AReason, AData.Endpoint.IP, AData.Endpoint.Port, ABytes[AOffset + 1],
     ABytes[AOffset], ACount, APeerId, UIntToStr(AHandshake.InboundId),
     UIntToStr(AHeader.Target), UIntToStr(AState.InboundId)]));
end;

{作用：记录换代裁决。使用位置：握手和挑战控制路径。
 实现方法：只记录端点、编号和原因，省略挑战值。
 写入时间：2026-12-28 22:58。}
procedure TStableConnection.TraceRecovery(const AState: TStableConnectionShared;
  const AAction: string; ARemoteId: UInt64);
begin
  if Assigned(AState.TraceHandler) then
    AState.TraceHandler(AState.PeerId, Format(
      'connection.recovery action=%s endpoint=%s:%d peer=%s local_id=%s old_id=%s new_id=%s',
      [AAction, FEndpoint.IP, FEndpoint.Port, AState.PeerId, UIntToStr(AState.InboundId),
       UIntToStr(AState.OutboundId), UIntToStr(ARemoteId)]));
end;

{作用：验证已有连接收到的冲突握手。使用位置：ReadHandshake。
 实现方法：保留原引擎，只缓存一个有固定期限的请求，重传时沿用随机值。
 写入时间：2026-12-28 22:58。}
procedure TStableConnection.ChallengeHello(const AData: ICommData;
  const AState: TStableConnectionShared; const AHello: THandshakeHeader; const ABytes: TBytes);
var
  AProbe: TStableProbe;
  ANow: UInt64;
  AViaRelay: Boolean;
begin
  ANow := GetTickCount64;
  AViaRelay := AData.Context.ViaRelay;
  AProbe := TStableProbe.Create(spChallenge, AState.InboundId);
  if IsEqualGUID(AProbe.Nonce, TGUID.Empty) then
    Exit;
  AProbe.PeerId := AHello.PeerId;
  AProbe.BootId := AHello.BootId;
  AProbe.OldId := AState.OutboundId;
  AProbe.NewId := AHello.InboundId;
  // 关闭和本地换代可并发取消挑战。锁内只认领当前代的候选。
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, AState.LifecycleRevision) or
      (FShared.OutboundId <> AState.OutboundId) then
      Exit;
    if ANow < FChallenge.Deadline then
    begin
      if (FChallenge.Probe.NewId <> AProbe.NewId) or
        not IsEqualGUID(FChallenge.Probe.PeerId, AProbe.PeerId) or
        not IsEqualGUID(FChallenge.Probe.BootId, AProbe.BootId) or
        (FChallenge.ViaRelay <> AViaRelay) or
        (ANow < FChallenge.LastSent + STABLE_CHALLENGE_RETRY_MS) then
        Exit;
      AProbe := FChallenge.Probe;
    end
    else
    begin
      FChallenge.Probe := AProbe;
      FChallenge.Deadline := ANow + STABLE_CHALLENGE_MS;
      FChallenge.Revision := AState.LifecycleRevision;
      FChallenge.ViaRelay := AViaRelay;
      FChallenge.Hello := ABytes;
    end;
    FChallenge.LastSent := ANow;
  finally
    FSharedLock.Leave;
  end;
  AProbe.Send(AState.Pool, AState.SendOutPin, FEndpoint, FLocalSocketId);
  TraceRecovery(AState, 'challenge_sent', AProbe.NewId);
end;

{作用：按当前真实连接编号回答或消费挑战。使用位置：Stable 发送调度的控制队列。
 实现方法：旧编号仍在则保留，仅完整匹配的一次性 RESET 可重新提交候选握手。
 写入时间：2026-12-28 22:58。}
procedure TStableConnection.ReadProbe(const AData: ICommData);
var
  AState: TStableConnectionShared;
  AProbe, AExpected: TStableProbe;
  AHello: TBytes;
  ARequest: ICommData;
  AAccepted, AViaRelay: Boolean;
begin
  if (AData.Endpoint.IP <> FEndpoint.IP) or (AData.Endpoint.Port <> FEndpoint.Port) or
    not TStableProbe.Decode(AData, AProbe) then
    Exit;
  AState := ReadShared;
  if not MatchesLifecycle(AState, 0) then
    Exit;
  if AProbe.Command = spChallenge then
  begin
    if AState.InboundId = AProbe.OldId then
      AProbe.Command := spKeep
    else if (AState.InboundId = AProbe.NewId) and
      IsEqualGUID(AProbe.PeerId, StringToGUID(FLocalId)) and
      IsEqualGUID(AProbe.BootId, StringToGUID(FBootId)) and
      ((AState.OutboundId = 0) or (AState.OutboundId = AProbe.Header.Target)) then
      AProbe.Command := spReset
    else
      Exit;
    AProbe.Send(AState.Pool, AState.SendOutPin, FEndpoint, FLocalSocketId);
    if AProbe.Command = spReset then
      TraceRecovery(AState, 'reset_sent', AProbe.NewId)
    else
      TraceRecovery(AState, 'keep_sent', AProbe.NewId);
    Exit;
  end;
  if not (AProbe.Command in [spKeep, spReset]) then
    Exit;
  AViaRelay := AData.Context.ViaRelay;
  // 只消费一次。随后再次检查生命周期，旧回应不能覆盖正在关闭或已换代的连接。
  FSharedLock.Enter;
  try
    AExpected := FChallenge.Probe;
    AExpected.Command := AProbe.Command;
    AAccepted := MatchesLifecycle(FShared, AState.LifecycleRevision) and
      (FChallenge.Revision = AState.LifecycleRevision) and
      (FShared.InboundId = AProbe.Header.Target) and (FShared.OutboundId = AProbe.OldId) and
      (FChallenge.ViaRelay = AViaRelay) and
      (GetTickCount64 < FChallenge.Deadline) and
      CompareMem(@AExpected, @AProbe, SizeOf(AProbe));
    if AAccepted then
    begin
      AHello := FChallenge.Hello;
      FChallenge := Default(TStableChallenge);
    end;
  finally
    FSharedLock.Leave;
  end;
  if not AAccepted then
  begin
    TraceRecovery(AState, 'stale_or_unmatched', AProbe.NewId);
    Exit;
  end;
  if AProbe.Command = spKeep then
  begin
    TraceRecovery(AState, 'old_alive', AProbe.NewId);
    Exit;
  end;
  ARequest := AState.Pool.Acquire;
  ARequest.SharePayload(AHello);
  ARequest.LocalSocketId := FLocalSocketId;
  ARequest.Endpoint := FEndpoint;
  ARequest.Context := AData.Context;
  ReadHandshake(ARequest, AState.LifecycleRevision);
end;

{作用：校验对端握手并推进本连接的发送状态。
 使用位置：发送状态执行者从控制队列取出 HELLO 或 HELLO_ACK 后。
 实现方法：检查格式、版本、身份及旧编号；同端点新代次清空旧分片并按需发送应答。
 写入时间：2026-11-18 16:49。}
procedure TStableConnection.ReadHandshake(const AData: ICommData; AConfirmedRevision: UInt64);
var
  ABytes: TBytes;
  AHeader: TConnectionHeader;
  AHandshake: THandshakeHeader;
  AId, ABoot: string;
  ARemoteId, AOldId, ALocalId, ARevision: UInt64;
  ASend, AReceive, ADelivered, ADeliveryHandler: TProc<ICommData>;
  AReplyStableHello, AReset, AAckForCurrentId: Boolean;
  AStableHandshake, AStableAck, ADirect: Boolean;
  AGeneration: UInt64;
  AInitial, ACurrent: TStableConnectionShared;
  AResolvedPeer, APreviousPeer: IPeer;
  AEngine: IConnectionReliable;
begin
  AInitial := ReadShared;
  if AInitial.State = scClosed then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'closed');
    Exit;
  end;
  if not MatchesLifecycle(AInitial, AConfirmedRevision) then
    Exit;
  ARevision := AInitial.LifecycleRevision;
  ABytes := AData.CopyPayload;
  if (Length(ABytes) >= SizeOf(AHeader)) and (ABytes[1] = STABLE_PROBE_KIND) then
  begin
    ReadProbe(AData);
    Exit;
  end;
  if Length(ABytes) < SizeOf(AHeader) + SizeOf(AHandshake) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'invalid_length');
    Exit;
  end;
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if AHeader.Version <> ProtocolVersion then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'connection_version_mismatch');
    Exit;
  end;
  if ((AHeader.Kind in [HelloPacket, StableHelloPacket]) and
    (AHeader.Target <> 0)) or
    ((AHeader.Kind in [HelloAckPacket, StableHelloAckPacket]) and
    (AHeader.Target <> AInitial.InboundId)) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'target_id_mismatch');
    Exit;
  end;
  if AHeader.Kind in [StableHelloPacket, StableHelloAckPacket] then
  begin
    if (Length(ABytes) <> SizeOf(AHeader) + SizeOf(AHandshake) + SizeOf(Byte)) or
      (ABytes[SizeOf(AHeader) + SizeOf(AHandshake)] <> StableVersion) then
    begin
      TraceHandshakeRejection(AData, AInitial, 'validate', 'stable_version_or_length');
      Exit;
    end;
  end
  else if not (AHeader.Kind in [HelloPacket, HelloAckPacket]) or
    (Length(ABytes) <> SizeOf(AHeader) + SizeOf(AHandshake)) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'invalid_length');
    Exit;
  end;
  Move(ABytes[SizeOf(AHeader)], AHandshake, SizeOf(AHandshake));
  AId := GUIDToString(AHandshake.PeerId);
  ABoot := GUIDToString(AHandshake.BootId);
  ARemoteId := AHandshake.InboundId;
  if (AId = FLocalId) or (ARemoteId = 0) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'self_peer_or_zero_id');
    Exit;
  end;
  for AOldId in AInitial.RetiredRemoteIds do
    if AOldId = ARemoteId then
    begin
      TraceHandshakeRejection(AData, AInitial, 'validate', 'retired_remote_id');
      Exit;
    end;
  if (AInitial.OutboundId = ARemoteId) and ((AInitial.RemoteBoot <> ABoot) or
    ((AInitial.PeerId <> '') and (AInitial.PeerId <> AId))) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'remote_identity_or_boot_mismatch');
    Exit;
  end;
  AReset := (AInitial.OutboundId <> 0) and (AInitial.OutboundId <> ARemoteId);
  if AReset and ((AData.Endpoint.IP <> FEndpoint.IP) or
    (AData.Endpoint.Port <> FEndpoint.Port)) then
    Exit;
  if AReset then
  begin
    if (AInitial.StableReady or (AInitial.State = scReady)) and (AConfirmedRevision = 0) then
    begin
      if AHeader.Kind in [HelloPacket, StableHelloPacket] then
        ChallengeHello(AData, AInitial, AHandshake, ABytes)
      else
        TraceHandshakeRejection(AData, AInitial, 'validate', 'new_id_requires_hello');
      Exit;
    end;
    if (AInitial.PeerId <> '') and not SameText(AInitial.PeerId, AId) then
    begin
      TraceRecovery(AInitial, 'peer_changed', ARemoteId);
      if AConfirmedRevision <> 0 then
        Close;
      Exit;
    end;
    if not AInitial.StableReady and (AHandshake.RotationReply = AInitial.InboundId) and
      (AInitial.PeerId = AId) and (AInitial.RemoteBoot = ABoot) then
      ALocalId := AInitial.InboundId
    else
      ALocalId := NewConnectionId;
    if not ResetEpoch(AInitial, ALocalId, ARemoteId, ARevision) then
    begin
      TraceRecovery(AInitial, 'reset_skipped', ARemoteId);
      Exit;
    end;
    TraceRecovery(AInitial, 'reset_committed', ARemoteId);
  end;
  if not Assigned(AInitial.ResolvePeer) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'peer_resolver_missing');
    Exit;
  end;
  AResolvedPeer := AInitial.ResolvePeer(AId, FEndpoint);
  if (AResolvedPeer = nil) or (AResolvedPeer.Id <> AId) then
  begin
    TraceHandshakeRejection(AData, AInitial, 'validate', 'peer_resolution_failed');
    Exit;
  end;
  ACurrent := ReadShared;
  if not MatchesLifecycle(ACurrent, ARevision) then
    Exit;
  AReplyStableHello := AHeader.Kind = StableHelloPacket;
  AStableHandshake := AHeader.Kind in [StableHelloPacket, StableHelloAckPacket];
  AAckForCurrentId := AHeader.Target = ACurrent.InboundId;
  AStableAck := (AHeader.Kind = StableHelloAckPacket) and AAckForCurrentId;
  ADirect := AStableAck and not AData.Context.ViaRelay;
  if AStableHandshake and not Assigned(ACurrent.Engine) then
  begin
    AGeneration := ACurrent.InboundId;
    {作用：把本连接生成的可靠帧交给统一外侧 Pin。
     使用位置：本连接创建可靠传输组件时。
     实现方法：调用 Connection 的连接头封装方法。
     写入时间：2026-11-18 19:57。}
    ASend := procedure(AFrame: ICommData)
      begin
        SendPacketNow(AFrame, AGeneration, ARemoteId, True, ARevision);
      end;
    {作用：把重组完成的业务块交给内侧 Pin。
     使用位置：可靠传输组件完成接收重组时。
     实现方法：附上当前 Peer 后调用内侧接收接口。
     写入时间：2026-11-18 19:57。}
    AReceive := procedure(ABlock: ICommData)
      var
        AReceiverState: TStableConnectionShared;
        ABlockContext: TCommContext;
      begin
        AReceiverState := ReadShared;
        if not MatchesLifecycle(AReceiverState, ARevision) or
          (AReceiverState.InboundId <> AGeneration) or
          (AReceiverState.OutboundId <> ARemoteId) then
          Exit;
        if AReceiverState.ReceiveOutPin = nil then
          Exit;
        ABlockContext := ABlock.Context;
        ABlockContext.LocalEpoch := AGeneration;
        ABlockContext.RemoteEpoch := ARemoteId;
        ABlock.Context := ABlockContext;
        ABlock.Peer := AReceiverState.Peer;
        AReceiverState.ReceiveOutPin.Receive(ABlock);
      end;
    {作用：移除已由对端确认交付的完整待发块。
     使用位置：可靠传输组件结算交付 ACK 时。
     实现方法：调用 Connection 的完整块队列维护方法。
     写入时间：2026-11-18 19:57。}
    ADeliveryHandler := ACurrent.DeliveryHandler;
    ADelivered := procedure(ABlock: ICommData)
      begin
        ReliableDelivered(ABlock, AGeneration, ARemoteId, ARevision, ADeliveryHandler);
      end;
    AEngine := TConnectionReliable.Create(AResolvedPeer, ACurrent.Pool,
      ASend, AReceive, ADelivered, ACurrent.TraceHandler, ACurrent.TraceTag, ACurrent.DataSent,
      FDeliveredChannelsPool, ACurrent.SendFailureHandler, AGeneration, ARemoteId);
  end;
  // 对端、引擎和就绪状态属于同一次握手，只在代次仍有效时一起发布。
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, ARevision) or
      (FShared.OutboundId <> ACurrent.OutboundId) then
      Exit;
    APreviousPeer := FShared.Peer;
    FShared.OutboundId := ARemoteId;
    FShared.RemoteBoot := ABoot;
    FShared.PeerId := AId;
    FShared.Peer := AResolvedPeer;
    if Assigned(AEngine) and not Assigned(FShared.Engine) then
      FShared.Engine := AEngine;
    if AStableAck then
    begin
      FShared.StableReady := True;
      FShared.DirectHandshakeConfirmed := ADirect;
    end;
    if AAckForCurrentId and (AHeader.Kind in [HelloAckPacket, StableHelloAckPacket]) then
    begin
      FShared.State := scReady;
      FShared.ViaRelay := AData.Context.ViaRelay;
    end;
    TInterlocked.Exchange(FLastReceivedAt, Int64(GetTickCount64));
    ACurrent := FShared;
  finally
    FSharedLock.Leave;
  end;
  if AHeader.Kind = HelloPacket then
    SendHandshake(HelloAckPacket, ARemoteId, ARevision);
  if AReplyStableHello then
  begin
    if Assigned(ACurrent.TraceHandler) then
      ACurrent.TraceHandler(ACurrent.PeerId, Format(
        'handshake-rx kind=stable_hello state=%d stable_ready=%d reliable=%d reply=stable_hello_ack',
        [Ord(ACurrent.State), Ord(ACurrent.StableReady), Ord(Assigned(ACurrent.Engine))]));
    SendHandshake(StableHelloAckPacket, ARemoteId, ARevision);
  end
  else if (AHeader.Kind = StableHelloAckPacket) and Assigned(ACurrent.TraceHandler) then
    ACurrent.TraceHandler(ACurrent.PeerId, Format(
      'handshake-rx kind=stable_hello_ack state=%d stable_ready=%d reliable=%d',
      [Ord(ACurrent.State), Ord(ACurrent.StableReady), Ord(Assigned(ACurrent.Engine))]));
  if AReplyStableHello or (AAckForCurrentId and
    (AHeader.Kind in [HelloAckPacket, StableHelloAckPacket])) then
  begin
    ACurrent := ReadShared;
    if MatchesLifecycle(ACurrent, ARevision) then
      ReportStatus(ACurrent, True, AData);
  end;
  if AReset then
    SendHelloForEpoch(ARevision);
end;

{作用：清空与当前连接代次相关的分片与控制包引用。
 使用位置：同端点重连、关闭及工厂复用前。
 实现方法：锁内摘下强引用，锁外释放；关闭时记录单个异常并接着清理其他引用。
 写入时间：2026-11-18 13:25。}
procedure TStableConnection.ClearFragments(const AState: TStableConnectionShared;
  AClosing: Boolean);
var
  AQueues: array[0..5] of TInterfaceList;
  AQueue: TInterfaceList;
  AItem: IInterface;
  AIndex: Integer;
begin
  AQueues[0] := FSendFragments;
  AQueues[1] := FAwaitingAck;
  AQueues[2] := FReceiveFragments;
  AQueues[3] := FControlQueue;
  AQueues[4] := FAckQueue;
  AQueues[5] := FOutboundQueue;
  for AQueue in AQueues do
    while True do
    begin
      AQueue.Lock;
      try
        AIndex := AQueue.Count - 1;
        if AIndex < 0 then
          Break;
        AItem := AQueue[AIndex];
        AQueue.Delete(AIndex);
      finally
        AQueue.Unlock;
      end;
      try
        AItem := nil;
      except
        on AError: Exception do
        begin
          if not AClosing then
            raise;
          TraceLifecycleFailure(AState, 'close_fragment_release', AError);
        end;
      end;
    end;
end;

{作用：报告未由引擎结算的本地业务拒绝。
 使用位置：Connection 丢弃完整待发块时。
 实现方法：在锁外附上原会话及上下文代次并交接。
 写入时间：2026-12-17 21:00。}
procedure TStableConnection.ReportBusinessFailure(const AHandler: TStableSendFailureEvent;
  const AData: ICommData; AReason: TStableSendFailureReason);
var
  AFailure: TStableSendFailure;
  AContext: TCommContext;
begin
  if not Assigned(AHandler) then
    Exit;
  AContext := AData.Context;
  AFailure.Data := AData;
  AFailure.PeerId := AContext.PeerId;
  AFailure.ChannelId := BusinessSessionId(AData);
  AFailure.MessageNo := 0;
  AFailure.LocalEpoch := AContext.LocalEpoch;
  AFailure.RemoteEpoch := AContext.RemoteEpoch;
  AFailure.Reason := AReason;
  AHandler(AFailure);
end;

{作用：释放关闭连接保留的完整待发业务。
 使用位置：Close 发布终态后。
 实现方法：逐条从所属队列摘除，在业务锁外释放并记录异常。
 写入时间：2026-12-17 18:35。}
procedure TStableConnection.ClearClosedBusiness(const AState: TStableConnectionShared);
var
  AQueue: TStableSessionBusiness;
  AItem: TStableBusinessItem;
begin
  while True do
  begin
    FBusinessLock.Enter;
    try
      if FSessionBusiness.Count = 0 then
        Exit;
      AQueue := FSessionBusiness.Last;
      FSessionBusinessById.Remove(AQueue.SessionId);
      FSessionBusiness.ExtractAt(FSessionBusiness.Count - 1);
    finally
      FBusinessLock.Leave;
    end;
    try
      try
        for AItem in AQueue.Items do
          if not AItem.Attempted then
            ReportBusinessFailure(AState.SendFailureHandler, AItem.Data, sfrConnectionClosed);
      finally
        AQueue.Free;
      end;
    except
      on AError: Exception do
        TraceLifecycleFailure(AState, 'close_business_release', AError);
    end;
  end;
end;

{作用：重置同端点连接并保留待发完整业务块。
 使用位置：同一 PeerIP/PeerPort 的连接代次重新握手时。
 实现方法：清空旧分片和 ACK 状态，保持端点与业务缓冲区。
 写入时间：2026-11-18 13:25。}
procedure TStableConnection.ResetSameEndpoint;
var
  AState: TStableConnectionShared;
  ARevision: UInt64;
begin
  AState := ReadShared;
  if MatchesLifecycle(AState, 0) then
    ResetEpoch(AState, NewConnectionId, 0, ARevision);
end;

{作用：判断快照能否处理指定生命周期的工作。
 使用位置：重置、握手和旧代入队之前。
 实现方法：只检查传入的状态和内部代次，零表示使用当前快照。
 写入时间：2026-12-17 18:35。}
function TStableConnection.MatchesLifecycle(const AState: TStableConnectionShared;
  ARevision: UInt64): Boolean;
begin
  Result := (AState.State in [scReady, scHandshaking]) and
    ((ARevision = 0) or (AState.LifecycleRevision = ARevision));
end;

{作用：仅为有效代次交接入站包。
 使用位置：入站握手、ACK 和兼容分片队列。
 实现方法：持队列锁核对生命周期，关闭或重置发布状态后可安全清理队列。
 写入时间：2026-12-17 18:35。}
procedure TStableConnection.AddEpochPacket(AQueue: TInterfaceList;
  const AData: ICommData; ARevision: UInt64);
begin
  AQueue.Lock;
  try
    FSharedLock.Enter;
    try
      if not MatchesLifecycle(FShared, ARevision) then
        Exit;
    finally
      FSharedLock.Leave;
    end;
    AQueue.Add(AData);
  finally
    AQueue.Unlock;
  end;
end;

{作用：清空旧连接代次并进入握手。使用位置：同端点重置及交叉握手。
 实现方法：短锁内认领与提交，锁外清理和报告，关闭或过年代次显式取消。
 写入时间：2026-12-01 18:16。}
function TStableConnection.ResetEpoch(const AExpected: TStableConnectionShared;
  AInboundId, ARotationReply: UInt64; out ARevision: UInt64): Boolean;
var
  APrevious: TStableConnectionShared;
  ARetired: TArray<UInt64>;
  AQueue: TStableSessionBusiness;
begin
  Result := False;
  ARevision := 0;
  ARetired := AExpected.RetiredRemoteIds;
  if ARotationReply <> 0 then
  begin
    if Length(ARetired) >= 64 then
      ARetired := Copy(ARetired, 1, 63);
    ARetired := ARetired + [AExpected.OutboundId];
  end;
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, AExpected.LifecycleRevision) or FResetInProgress or
      (FShared.OutboundId <> AExpected.OutboundId) then
      Exit;
    APrevious := FShared;
    FResetInProgress := True;
    FChallenge := Default(TStableChallenge);
    Inc(FShared.LifecycleRevision);
    ARevision := FShared.LifecycleRevision;
    FShared.State := scResetting;
    FShared.Engine := nil;
    FShared.StableReady := False;
    FShared.DirectHandshakeConfirmed := False;
    TInterlocked.Exchange(FHelloRequests, 0);
    TInterlocked.Exchange(FResetRequested, 0);
  finally
    FSharedLock.Leave;
  end;
  try
    try
      if Assigned(APrevious.Engine) then
        APrevious.Engine.Retire(APrevious.PeerId);
      ReportOffline(APrevious);
      if FState = scClosed then
        Exit;
      // 已提交游标由业务锁保护，旧引擎的回调在重置中不能提交。
      FBusinessLock.Enter;
      try
        for AQueue in FSessionBusiness do
          AQueue.Submitted := 0;
      finally
        FBusinessLock.Leave;
      end;
      ClearFragments(APrevious, False);
      FSharedLock.Enter;
      try
        if (FShared.State <> scResetting) or (FShared.LifecycleRevision <> ARevision) then
          Exit;
        FShared.OutboundId := 0;
        FShared.RemoteBoot := '';
        FShared.PeerId := '';
        FShared.Peer := nil;
        FShared.RotationReply := ARotationReply;
        FShared.RetiredRemoteIds := ARetired;
        FShared.InboundId := AInboundId;
        FStableDataTraceCount := 0;
        TInterlocked.Exchange(FLastReceivedAt, Int64(GetTickCount64));
        FShared.State := scHandshaking;
        Result := True;
      finally
        FSharedLock.Leave;
      end;
    except
      on AError: Exception do
      begin
        Close;
        TraceLifecycleFailure(APrevious, 'reset_cleanup', AError);
      end;
    end;
  finally
    FSharedLock.Enter;
    try
      FResetInProgress := False;
    finally
      FSharedLock.Leave;
    end;
  end;
end;

{作用：读取已就绪路径的关闭凭据。使用位置：调度线程发起或验证连接关闭。
 实现方法：一次读取共享快照，避免混用两个代次。写入时间：2026-12-31 00:19。}
function TStableConnection.ReadClosePath(out APath: TClosePath): Boolean;
var
  AState: TStableConnectionShared;
begin
  AState := ReadShared;
  Result := (AState.State = scReady) and (AState.InboundId <> 0) and (AState.OutboundId <> 0);
  if not Result then
    Exit;
  APath.LocalId := AState.InboundId;
  APath.RemoteId := AState.OutboundId;
  APath.Endpoint := FEndpoint;
  if AState.VerifiedGeneration = AState.InboundId then
    APath.VerifiedSource := AState.VerifiedSource
  else
    APath.VerifiedSource := Default(TPeerEndpoint);
  APath.SocketId := FLocalSocketId;
  APath.ViaRelay := AState.ViaRelay;
end;

{作用：本地无条件关闭。使用位置：超时和对象释放。
 实现方法：零编号仅限本地调用。写入时间：2026-12-31 00:19。}
procedure TStableConnection.Close;
begin
  CloseEpoch(0, 0);
end;

{作用：关闭连接并释放全部待发和接收引用。
 使用位置：握手超时、端点退出或 Stable 停止时。
 实现方法：先发布关闭终态和摘下共享引用，锁外收尾及通知。
 写入时间：2026-11-18 13:25。}
function TStableConnection.CloseEpoch(ALocalId, ARemoteId: UInt64): Boolean;
var
  APrevious: TStableConnectionShared;
begin
  Result := False;
  FSharedLock.Enter;
  try
    if (ALocalId <> 0) and ((FShared.State <> scReady) or
      (FShared.InboundId <> ALocalId) or (FShared.OutboundId <> ARemoteId)) then
      Exit;
    if TInterlocked.CompareExchange(FCloseRequested, 1, 0) <> 0 then
      Exit;
    Result := True;
    FCloseInProgress := True;
    APrevious := FShared;
    FChallenge := Default(TStableChallenge);
    FShared := Default(TStableConnectionShared);
    FShared.State := scClosed;
    FShared.LifecycleRevision := APrevious.LifecycleRevision + 1;
    FShared.InboundId := APrevious.InboundId;
    TInterlocked.Exchange(FHelloRequests, 0);
    TInterlocked.Exchange(FResetRequested, 0);
  finally
    FSharedLock.Leave;
  end;
  try
    try
      if Assigned(APrevious.Engine) then
        APrevious.Engine.Retire(APrevious.PeerId);
    except
      on AError: Exception do
        TraceLifecycleFailure(APrevious, 'retire_engine', AError);
    end;
    try
      ClearClosedBusiness(APrevious);
    except
      on AError: Exception do
        TraceLifecycleFailure(APrevious, 'close_business_cleanup', AError);
    end;
    ClearFragments(APrevious, True);
    ReportOffline(APrevious);
  finally
    FSharedLock.Enter;
    try
      FCloseInProgress := False;
    finally
      FSharedLock.Leave;
    end;
  end;
end;

{作用：清除可复用对象的前次端点和引用。
 使用位置：接口对象类工厂借出空闲实例之前。
 实现方法：先关闭，再归零端点和生命周期状态。
 写入时间：2026-11-18 13:25。}
procedure TStableConnection.ResetForReuse;
begin
  Close;
  FDeliveredChannelsPool := nil;
  FEndpoint := Default(TPeerEndpoint);
  FLocalSocketId := 0;
  FLocalId := '';
  FBootId := '';
  FInboundId := 0;
  FStableDataTraceCount := 0;
  FSendRejected := Default(TStableSendRejectCounts);
end;

{作用：安全读取一个接口缓冲区的当前数量。
 使用位置：独立诊断和后续调度状态查询。
 实现方法：直接读取接口列表自带线程保护的 Count。
 写入时间：2026-11-18 13:25。}
function TStableConnection.QueueCount(AQueue: TInterfaceList): Integer;
begin
  Result := AQueue.Count;
end;

{作用：读取待发完整业务块数量。
 使用位置：连接重置诊断和后续发送调度。
 实现方法：复用加锁的队列计数方法。
 写入时间：2026-11-18 13:25。}
function TStableConnection.PendingBusinessCount: Integer;
var
  AQueue: TStableSessionBusiness;
begin
  FBusinessLock.Enter;
  try
    Result := 0;
    for AQueue in FSessionBusiness do
      Inc(Result, AQueue.Items.Count);
  finally
    FBusinessLock.Leave;
  end;
end;

{作用：读取指定会话还未提交给引擎的完整业务块数。
 使用位置：SessionManager 判断是否继续填充本地发送缓冲。
 实现方法：持列表锁读取总数与提交游标之差，已进入可靠引擎的块不占供料额度。
 写入时间：2026-11-23 00:17。}
function TStableConnection.PendingSessionBusinessCount(ASessionId: UInt64): Integer;
var
  AQueue: TStableSessionBusiness;
begin
  FBusinessLock.Enter;
  try
    AQueue := FindSessionBusiness(ASessionId);
    Result := 0;
    if Assigned(AQueue) then
      Result := AQueue.Items.Count - AQueue.Submitted;
  finally
    FBusinessLock.Leave;
  end;
end;

{作用：读取待发分片数量。
 使用位置：连接重置诊断和后续发送调度。
 实现方法：复用加锁的队列计数方法。
 写入时间：2026-11-18 13:25。}
function TStableConnection.PendingSendFragmentCount: Integer;
begin
  Result := QueueCount(FSendFragments);
end;

{作用：读取等待 ACK 的分片数量。
 使用位置：连接重置诊断和后续 ACK 调度。
 实现方法：复用加锁的队列计数方法。
 写入时间：2026-11-18 13:25。}
function TStableConnection.AwaitingAckCount: Integer;
begin
  Result := QueueCount(FAwaitingAck);
end;

{作用：读取尚未重组完成的接收条目数量。
 使用位置：连接重置诊断和后续接收调度。
 实现方法：复用加锁的队列计数方法。
 写入时间：2026-11-18 13:25。}
function TStableConnection.IncompleteReceiveCount: Integer;
begin
  Result := QueueCount(FReceiveFragments);
end;

{作用：记录 Connection 慢调用。
 使用位置：ACK 交给可靠引擎及准备分片后。
 实现方法：只在已配置诊断且达到阈值时格式化日志。
 写入时间：2026-11-22 11:02。}
procedure TStableConnection.TraceSlowCall(const AState: TStableConnectionShared;
  const AOperation: string; AStarted: Int64);
var
  AElapsedUs: Int64;
begin
  AElapsedUs := (TStopwatch.GetTimeStamp - AStarted) * 1000000 div
    TStopwatch.Frequency;
  if AElapsedUs >= SLOW_CONNECTION_CALL_US then
    AState.TraceHandler(AState.PeerId, Format('connection-slow-call operation=%s elapsed_us=%d',
      [AOperation, AElapsedUs]));
end;

{作用：处理已到达的 ACK，空队列直接返回。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.HandleAcks;
var
  AData: ICommData;
  AContext: TCommContext;
  AIndex, ACount: Integer;
  AState: TStableConnectionShared;
  AStarted: Int64;
  AHeader: TConnectionHeader;
  ABytes: TBytes;
begin
  AState := ReadShared;
  if AState.State <> scReady then
    Exit;
  ACount := Min(FAckQueue.Count, 64);
  if (ACount = 0) or (AState.Engine = nil) then
    Exit;
  for AIndex := 1 to ACount do
  begin
    // 保留锁：ACK 消费与关闭/重置的 Clear 可能并发；检查、取得强引用和删除作为一个短操作，协议处理在锁外。
    FAckQueue.Lock;
    try
      if FAckQueue.Count = 0 then
        Exit;
      AData := FAckQueue[0] as ICommData;
      FAckQueue.Delete(0);
      TInterlocked.Increment(FSenderWorkDone);
    finally
      FAckQueue.Unlock;
    end;
    if not IsCurrentGeneration(AState.InboundId, AState.OutboundId) then
      Exit;
    ABytes := AData.CopyPayload;
    if Length(ABytes) < SizeOf(AHeader) then
      Continue;
    Move(ABytes[0], AHeader, SizeOf(AHeader));
    if AHeader.Target <> AState.InboundId then
      Continue;
    if AData.Consume(SizeOf(TConnectionHeader)) then
    begin
      AContext := Default(TCommContext);
      AContext.PeerId := AState.PeerId;
      AData.Context := AContext;
      AData.Peer := AState.Peer;
      AData.RequiresStable := True;
      AStarted := 0;
      if Assigned(AState.TraceHandler) then
        AStarted := TStopwatch.GetTimeStamp;
      AState.Engine.Receive(AData);
      if Assigned(AState.TraceHandler) then
        TraceSlowCall(AState, 'receive-ack', AStarted);
    end;
  end;
end;

{作用：提交各个 Session 当前额度允许的完整可靠业务块。
 使用位置：Stable 为 Connection 准备新分片前。
 实现方法：逐队列提交；某个 Session 暂不可提交时继续推进其余业务。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.SubmitReliableBusiness;
var
  AData: ICommData;
  AState: TStableConnectionShared;
  AQueue: TStableSessionBusiness;
  AQueueIndex, AQueueCount, AItemIndex: Integer;
  ASessionId: UInt64;
  AItem: TStableBusinessItem;
  ATicket: ICommSendTicket;
  ACurrent, APreviousAttempt: Boolean;
begin
  AState := ReadShared;
  if (AState.State <> scReady) or not AState.StableReady or not Assigned(AState.Engine) then
    Exit;
  AQueueCount := BusinessSessionCount;
  for AQueueIndex := 0 to AQueueCount - 1 do
  begin
    if not ReadBusinessSession(AQueueIndex, ASessionId) then
      Break;
    while True do
    begin
      AData := PeekBusiness(ASessionId, AState.InboundId, AState.OutboundId);
      if not Assigned(AData) or not AData.RequiresStable then
        Break;
      if not AState.Engine.CanQueueChannel(AState.PeerId, ASessionId, AData.PayloadSize) then
        Break;
      // 先认领本次提交，关闭清理不会再报告已认领的块。
      FBusinessLock.Enter;
      try
        if not IsCurrentGeneration(AState.InboundId, AState.OutboundId,
          AState.LifecycleRevision) then
          Exit;
        AQueue := FindSessionBusiness(ASessionId);
        if not Assigned(AQueue) or (AQueue.Submitted >= AQueue.Items.Count) then
          Break;
        AItemIndex := AQueue.Submitted;
        AItem := AQueue.Items[AItemIndex];
        if AItem.Data <> AData then
          Break;
        // 读取消标志是提交认领点。此后才取消的块按可靠已提交块结算。
        ATicket := AData.Context.SendTicket;
        if Assigned(ATicket) and ATicket.Cancelled then
          Continue;
        APreviousAttempt := AItem.Attempted;
        AItem.Attempted := True;
        AQueue.Items[AItemIndex] := AItem;
        Inc(AQueue.Submitted);
      finally
        FBusinessLock.Leave;
      end;
      try
        AState.Engine.Send(AData);
      except
        FBusinessLock.Enter;
        try
          ACurrent := IsCurrentGeneration(AState.InboundId, AState.OutboundId,
            AState.LifecycleRevision);
          if ACurrent then
          begin
            AQueue := FindSessionBusiness(ASessionId);
            if Assigned(AQueue) and (AQueue.Submitted > 0) then
            begin
              AItemIndex := AQueue.Submitted - 1;
              AItem := AQueue.Items[AItemIndex];
              if AItem.Data = AData then
              begin
                AItem.Attempted := APreviousAttempt;
                AQueue.Items[AItemIndex] := AItem;
                Dec(AQueue.Submitted);
              end;
            end;
          end;
        finally
          FBusinessLock.Leave;
        end;
        if not ACurrent then
          ReportBusinessFailure(AState.SendFailureHandler, AData, sfrAdmissionRejected);
        raise;
      end;
      TInterlocked.Increment(FSenderWorkDone);
    end;
  end;
end;

{作用：处理连接重置请求。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.HandleResetRequest(AEngineResetRevision: UInt64);
var
  AState: TStableConnectionShared;
  ARevision: UInt64;
begin
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, AEngineResetRevision) then
      Exit;
    if TInterlocked.Exchange(FResetRequested, 0) = 0 then
      if AEngineResetRevision = 0 then
        Exit;
    AState := FShared;
  finally
    FSharedLock.Leave;
  end;
  if ResetEpoch(AState, NewConnectionId, 0, ARevision) then
  begin
    SendHandshake(HelloPacket, 0, ARevision);
    SendHandshake(StableHelloPacket, 0, ARevision);
  end;
end;

{作用：消费当前可靠引擎的换代请求。
 使用位置：生产发送轮次处理入站握手之后、推进可靠发送之前。
 实现方法：锁外查询引擎，复核代次和关闭状态，复用同端点重握手。
 写入时间：2026-12-16 11:30。}
procedure TStableConnection.HandleReliableReset;
var
  AState, ACurrent: TStableConnectionShared;
begin
  AState := ReadShared;
  if not Assigned(AState.Engine) or not AState.Engine.NeedsReset(AState.PeerId) then
    Exit;

  ACurrent := ReadShared;
  if (ACurrent.State = scClosed) or
    (TInterlocked.CompareExchange(FCloseRequested, 0, 0) <> 0) or
    (ACurrent.InboundId <> AState.InboundId) or
    (ACurrent.OutboundId <> AState.OutboundId) or
    (ACurrent.Engine <> AState.Engine) then
    Exit;

  HandleResetRequest(AState.LifecycleRevision);
  ACurrent := ReadShared;
  if (ACurrent.InboundId <> AState.InboundId) and Assigned(AState.TraceHandler) then
    AState.TraceHandler(AState.PeerId, Format(
      'connection.reliable_reset endpoint=%s:%d old_local=%d old_remote=%d new_local=%d reason=engine_reset_pending',
      [FEndpoint.IP, FEndpoint.Port, AState.InboundId, AState.OutboundId,
       ACurrent.InboundId]));
end;

{作用：处理主动握手请求。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.HandleHelloRequest;
var
  ARevision: UInt64;
begin
  FSharedLock.Enter;
  try
    if not MatchesLifecycle(FShared, 0) then
      Exit;
    if TInterlocked.Exchange(FHelloRequests, 0) = 0 then
      Exit;
    ARevision := FShared.LifecycleRevision;
  finally
    FSharedLock.Leave;
  end;
  SendHandshake(HelloPacket, 0, ARevision);
  SendHandshake(StableHelloPacket, 0, ARevision);
end;

{作用：输出已排队的 Connection 帧。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.HandleOutboundFrames;
var
  AData: ICommData;
  AIndex, ACount: Integer;
begin
  if FState = scClosed then
    Exit;
  ACount := Min(FOutboundQueue.Count, 64);
  for AIndex := 1 to ACount do
  begin
    // 保留锁：出站帧消费与关闭/重置的 Clear 可能并发；仅保护取得引用及删除，不覆盖网络发送。
    FOutboundQueue.Lock;
    try
      if FOutboundQueue.Count = 0 then
        Break;
      AData := FOutboundQueue[0] as ICommData;
      FOutboundQueue.Delete(0);
      TInterlocked.Increment(FSenderWorkDone);
    finally
      FOutboundQueue.Unlock;
    end;
    SendPacketNow(AData);
  end;
end;

{作用：取得State的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadState: TStableConnectionState;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.State;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布State的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteState(const AValue: TStableConnectionState);
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    if (AValue = scClosed) or
      (TInterlocked.CompareExchange(FCloseRequested, 0, 0) = 0) then
      FShared.State := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得InboundId的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadInboundId: UInt64;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.InboundId;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布InboundId的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteInboundId(const AValue: UInt64);
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    FShared.InboundId := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得OutboundId的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadOutboundId: UInt64;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.OutboundId;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布OutboundId的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteOutboundId(const AValue: UInt64);
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    FShared.OutboundId := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得PeerId的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadPeerId: string;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.PeerId;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布PeerId的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WritePeerId(const AValue: string);
var
  APrevious: string;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.PeerId;
    FShared.PeerId := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得Peer的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadPeer: IPeer;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.Peer;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布Peer的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WritePeer(const AValue: IPeer);
var
  APrevious: IPeer;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.Peer;
    FShared.Peer := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得StableReady的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadStableReady: Boolean;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.StableReady;
  finally
    FSharedLock.Leave;
  end;
end;



{作用：取得SendOutPin的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadSendOutPin: ICommSender;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.SendOutPin;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布SendOutPin的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteSendOutPin(const AValue: ICommSender);
var
  APrevious: ICommSender;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.SendOutPin;
    FShared.SendOutPin := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得ReceiveOutPin的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadReceiveOutPin: ICommReceiver;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.ReceiveOutPin;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布ReceiveOutPin的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteReceiveOutPin(const AValue: ICommReceiver);
var
  APrevious: ICommReceiver;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.ReceiveOutPin;
    FShared.ReceiveOutPin := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得WakeHandler的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadWakeHandler: TProc;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.WakeHandler;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布WakeHandler的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteWakeHandler(const AValue: TProc);
var
  APrevious: TProc;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.WakeHandler;
    FShared.WakeHandler := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得Engine的值或强引用。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadEngine: IConnectionReliable;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.Engine;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：发布Engine的新值。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteEngine(const AValue: IConnectionReliable);
var
  APrevious: IConnectionReliable;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.Engine;
    if (AValue = nil) or
      (TInterlocked.CompareExchange(FCloseRequested, 0, 0) = 0) then
      FShared.Engine := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：取得身份和可靠对象的一致值快照。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadShared(AEntered, AAcquired: PInt64): TStableConnectionShared;
begin
  // 收包、调度和关闭共享状态和接口引用，锁外执行协议及回调。
  if Assigned(AEntered) then
    AEntered^ := TStopwatch.GetTimeStamp;
  FSharedLock.Enter;
  try
    if Assigned(AAcquired) then
      AAcquired^ := TStopwatch.GetTimeStamp;
    Result := FShared;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：判断回调是否仍属于当前可用代次。
 使用位置：Connection 的跨线程字段访问。
 实现方法：短锁内只读写数据或取得强引用，实际协议处理在锁外执行。
 写入时间：2026-11-20 13:40。}
function TStableConnection.IsCurrentGeneration(AGeneration, ARemoteGeneration,
  ARevision: UInt64): Boolean;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := (FShared.State = scReady) and MatchesLifecycle(FShared, ARevision) and
      (FShared.InboundId = AGeneration) and (FShared.OutboundId = ARemoteGeneration);
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadPool: ICommDataPool;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.Pool;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WritePool(const AValue: ICommDataPool);
var
  APrevious: ICommDataPool;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.Pool;
    FShared.Pool := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadRemoteBoot: string;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.RemoteBoot;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadDeliveryHandler: TProc<ICommData>;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.DeliveryHandler;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteDeliveryHandler(const AValue: TProc<ICommData>);
var
  APrevious: TProc<ICommData>;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.DeliveryHandler;
    FShared.DeliveryHandler := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadStatusHandler: TProc<TStableConnectionStatus>;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.StatusHandler;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteStatusHandler(const AValue: TProc<TStableConnectionStatus>);
var
  APrevious: TProc<TStableConnectionStatus>;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.StatusHandler;
    FShared.StatusHandler := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
function TStableConnection.ReadResolvePeer: TFunc<string, TPeerEndpoint, IPeer>;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    Result := FShared.ResolvePeer;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：管理共享字段的值或强引用。
 使用位置：Connection 跨线程访问自己的数据时。
 实现方法：短锁内只复制或更换值，锁外处理协议和回调。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.WriteResolvePeer(const AValue: TFunc<string, TPeerEndpoint, IPeer>);
var
  APrevious: TFunc<string, TPeerEndpoint, IPeer>;
begin
  // 保留锁：收包、发送和关闭并发访问连接状态及接口引用；在本模块内部复制或发布共享快照，协议与回调在锁外。
  FSharedLock.Enter;
  try
    APrevious := FShared.ResolvePeer;
    FShared.ResolvePeer := AValue;
  finally
    FSharedLock.Leave;
  end;
end;

{作用：推进已就绪连接的可靠传输任务。
 使用位置：Connection 发送轮次及兼容的显式推进入口。
 实现方法：取得引擎强引用后在短引用锁外调用，未就绪则直接返回。
 写入时间：2026-11-20 13:40。}
procedure TStableConnection.HandleReliableTransport;
var
  AState: TStableConnectionShared;
begin
  AState := ReadShared;
  if (AState.State = scClosed) or not Assigned(AState.Engine) then
    Exit;
  AState.Engine.Pump;
end;

{作用：发送入站处理已生成的可靠帧。
 使用位置：Stable 调度线程投递一个网络报文后。
 实现方法：取得当前引擎强引用，仅输出待发送帧，不推进超时。
 写入时间：2026-11-22 18:30。}
procedure TStableConnection.FlushReliableOutput;
var
  AEngine: IConnectionReliable;
begin
  AEngine := ReadEngine;
  if Assigned(AEngine) then
    AEngine.FlushOutput;
end;

end.
