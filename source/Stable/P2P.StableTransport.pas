unit P2P.StableTransport;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  P2P.Comm.Intf, P2P.InterfaceFactory, P2P.Peer.Intf,
  P2P.Connection.Intf, P2P.StableConnection.Intf,
  P2P.StableConnection, P2P.Stable.Intf, P2P.StableDeliveryChannels.Intf,
  P2P.HolePunch.Protocol, P2P.PeerList;

type
  TStableReachability = record
    PeerId, BootId: TGUID;
    ReceivedAt, RoundTripMs: Int64;
    ViaRelay: Boolean;
  end;

  TStablePeerPath = (sppNone, sppRelay, sppPunched, sppWan, sppLan);
  TStablePathRank = function(APath: TStablePeerPath): Integer of object;
  TStablePathClassifier = function(const AStatus: TStableConnectionStatus): TStablePeerPath of object;
  TStablePeerEndpointEvent = procedure(const AStatus: TStableConnectionStatus) of object;
  TStableConnectionEndedEvent = procedure(const AEndpoint: TPeerEndpoint;
    AHandshakeTimeout: Boolean) of object;

  TPathEventKind = (pekTransferred, pekClosed, pekTimeout);
  TPathAttempt = record
    Endpoint: TPeerEndpoint;
    SocketId: Cardinal;
    Id, Generation, RouteId: UInt64;
  end;
  TPathEvent = record
    Kind: TPathEventKind;
    Attempt: TPathAttempt;
    PreviousId: UInt64;
  end;
  TPathEventHandler = procedure(const AEvent: TPathEvent) of object;

  TConnectionDiagnosticKind = (cdTrace, cdDataSent, cdSendFailure
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
    , cdInboundTrace
{$IFEND}
    );

  TConnectionDiagnostic = record
    Kind: TConnectionDiagnosticKind;
    PeerId: string;
    Detail: string;
    WireBytes: Integer;
    SendFailure: TStableSendFailure;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
    FrameBytes: TBytes;
    CaptureTick: UInt64;
    CaptureQpc: Int64;
{$IFEND}
  end;

  // 单次本地端口尝试。通信线程发出请求，Indy 回调只验证并原子发布结果。
  TLocalPortProbe = class(TInterfacedObject, ICommReceiver)
  private
    FEndpoint: TPeerEndpoint;
    FLocalId: TGUID;
    FRequest: TStableProbe;
    FSocketId: Cardinal;
    FDeadline: UInt64;
    FAnswered: Integer;
  public
    constructor Create(const AEndpoint: TPeerEndpoint; const ALocalId: TGUID; ADeadline: UInt64);
    procedure Ping(ASocketId: Cardinal; const APool: ICommDataPool; const AUdp: ICommSender);
    procedure Receive(const AData: ICommData);
    function Answered: Boolean;
    function ProbeId: UInt64;
  end;

  TStableTransport = class(TInterfacedObject, ICommSender, ICommReceiver,
    IStableAdmission, IStableStats, IConnections)
  private type
    TProbeSlot = record
      Endpoint: TPeerEndpoint;
      Generation: UInt64;
      Nonce: TGUID;
      StartedAt: Int64;
      Answered: Boolean;
      Waiter: TEvent;
      Result: TStableReachability;
    end;
    THandshakeStart = record
      Attempt: TPathAttempt;
      AtMilliseconds: Int64;
    end;
  private
    FPool: ICommDataPool;
    FProbes: array[0..255] of TProbeSlot;
    FProbeCursor, FProbeReplies: Integer;
    FReplyWindow: Int64;
{$IFDEF STABLE_LOOPBACK_TRACE}
    FPoolDiagnostics: ICommDataPoolDiagnostics;
{$ENDIF}
    FConnections: TInterfaceList;
    FConnectionsByEndpoint: TDictionary<string, IStableConnection>;
    FConnectionsByPath: TDictionary<string, IStableConnection>;
    FSocketIds: array[0..1] of Cardinal;
    FTrialEndpoint: TPeerEndpoint;
    FTrialSocketId, FWanSocketId: Cardinal;
    FDirectConnections: TDictionary<string, IStableConnection>;
    FConnectionFactory: TInterfaceFactory<TStableConnection>;
    FDeliveredChannelsPool: IDeliveredChannelsPool;
    FSendWake: TEvent;
    FSendThread: TThread;
    FSendStopRequested: Integer;
    FClosing: Integer; // Worker 发起，调度线程结束；两个路径表和过期队列只由调度线程维护。
    FCloseDone: TEvent;
    FClosePending: TDictionary<UInt64, TClosePath>;
    FRecentCloses: TDictionary<UInt64, TClosePath>;
    FCloseExpiry: TQueue<TPair<UInt64, UInt64>>;
    FSendCursor: Integer;
    FHandshakeStarted: TDictionary<string, THandshakeStart>;
    FPendingBusiness: TInterfaceList;
    FDispatchActive: Integer;
    FStatusLock: TCriticalSection;
    FStatusQueue: TQueue<TStableConnectionStatus>;
    FDiagnosticQueue: TQueue<TConnectionDiagnostic>;
    FDeliveryQueue: TInterfaceList;
    // 由通讯线程提交主路径，备用状态按端点保存供主路径失效后重新选择。
    FContacts: TDictionary<string, TStableConnectionStatus>;
    FReadyPaths: TDictionary<string, TStableConnectionStatus>;
    FCandidates: TList<TPeerEndpoint>;
    FNetworkInbound: TInterfaceList;
    FNetworkInputOpen: Boolean;
    FEvents: IConnectionReceiver;
    FLastHelloAt: UInt64;
    FHeartbeatMs: array[Boolean] of Int64;
    FUseSharedHeartbeat: Boolean; // 调度启动前确定，供独立通讯栈保留自己的周期。
    FDiscoveryIP: string;
    FDiscoveryPort: Integer;
    FDiscoveryCandidates: TArray<TPeerEndpoint>;
    FLocalId: string;
    FPeerList: TPeerList;
    FBootId: string;
    FSendOutPin: ICommSender;
    FReceiveOutPin: ICommReceiver;
    FConnectionPathActive: Boolean;
    FClock: TFunc<Int64>;
    FOnDelivery: TStableDeliveryEvent;
    FOnSendFailure: TStableSendFailureEvent;
    FOnTrace: TStableTraceEvent;
    FOnHandshakeReject: TStableTraceEvent;
    FOnPeerClosed: TStablePeerEvent;
    FOnPeerEndpoint: TStablePeerEndpointEvent;
    FOnPeerObservation: TStablePeerEndpointEvent;
    FOnPathSelected: TStablePeerEndpointEvent;
    FClassifyPath: TStablePathClassifier;
    FPathRank: TStablePathRank;
    FOnConnectionEnded: TStableConnectionEndedEvent;
    FOnPathEvent: TPathEventHandler;
    FOnTraceTag: TStableTraceTag;
    FOnDataSent: TStableDataSentEvent;
    FNextAttempt: UInt64;
    function BindAttempt(const AConnection: IStableConnection; ARouteId: UInt64;
      out AAttempt: TPathAttempt): Boolean;
    procedure ReportPathEnd(const AAttempt: TPathAttempt; ATimeout: Boolean);
    function AcceptHandshakePath(const AConnection: IStableConnection; const AData: ICommData;
      AKind: Byte): Boolean;
    function FindReceiveConnection(const AData: ICommData): IStableConnection;
    procedure RemoveVerifiedSources(const AConnection: IStableConnection);
    function GetSendInPin: ICommSender;
    function GetReceiveInPin: ICommReceiver;
    function SocketAllowed(AId: Cardinal): Boolean;
    function SelectSocketLocked(const AEndpoint: TPeerEndpoint; AWan: Boolean): Cardinal;
    function PathKey(const AEndpoint: TPeerEndpoint; AId: Cardinal): string;
    function EndpointKey(const AEndpoint: TPeerEndpoint): string;
    function ReserveProbe(const AEndpoint: TPeerEndpoint; const AProbe: TStableProbe;
      AWaiter: TEvent): Integer;
    procedure BeginProbe(const AConnection: IStableConnection);
    procedure AcceptProbe(const AData: ICommData);
    procedure SetReceiveOutPin(const APin: ICommReceiver);
    procedure QueueConnectionStatus(const AStatus: TStableConnectionStatus);
    procedure QueueConnectionDelivery(const AData: ICommData);
    procedure QueueSendFailure(const AFailure: TStableSendFailure);
    procedure RejectPendingBusiness(const AData: ICommData; AReason: TStableSendFailureReason);
    procedure QueueConnectionTrace(const APeer, ALine: string);
    procedure QueueConnectionDataSent(const APeer, ATag: string;
      AWireBytes: Integer);
    procedure ProcessConnectionEvents;
    procedure CaptureConnectionEventCounts(out AStatusCount, ADiagnosticCount,
      ADeliveryCount: Integer);
    procedure ProcessConnectionStatuses(ACount: Integer);
    function ClassifyPath(const AStatus: TStableConnectionStatus): TStablePeerPath;
    function CurrentStatus(const AStatus: TStableConnectionStatus): Boolean;
    function PreferLanConnection(const ACandidate, ACurrent: TStableConnectionStatus): Boolean;
    function BestReadyStatus(const APeerId: string; var AStatus: TStableConnectionStatus): Boolean;
    procedure ApplyConnectionStatus(const AStatus: TStableConnectionStatus);
    procedure ProcessConnectionDiagnostics(ACount: Integer);
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
    function CaptureInboundTrace(const AData: ICommData; const AStage: string;
      out ATrace: TConnectionDiagnostic): Boolean;
    procedure QueueInboundTraces(const ATraces: array of TConnectionDiagnostic);
    procedure RenderInboundTrace(const ATrace: TConnectionDiagnostic);
{$IFEND}
    procedure ProcessConnectionDeliveries(ABatchCount: Integer);
    function PumpNetworkInput: Boolean;
    function PumpActiveConnections: Boolean;
    procedure SendLoop;
    function CollectSendConnections: TList<IStableConnection>;
    function StageSendConnections(AConnections: TList<IStableConnection>): Boolean;
    function PumpSendConnections(AConnections: TList<IStableConnection>): Boolean;
    function GetSendWaitTime(AConnections: TList<IStableConnection>;
      AProgress: Boolean): Cardinal;
    procedure WaitForSendWork(AWait: Cardinal; ATimer: THandle);
    function WaitForSendSignal(AWait: Cardinal; ATimer: THandle): TWaitResult;

    procedure SendClosePacket(const APath: TClosePath; const ARequest: ICommData = nil);
    procedure AcceptClose(const AData: ICommData; const ABytes: TBytes; AOffset, ACount: Integer);
    procedure DrainConnections;
    procedure ExpireCloses;
    procedure StopSendLoop;
    function ResolvePeer(const AId: string;
      const AEndpoint: TPeerEndpoint): IPeer;
    function CanQueue(const AId: string; ACount: Integer): Boolean;
    function PendingIngressForSession(const AId, AChatId: string): Integer;
{$IFDEF STABLE_LOOPBACK_TRACE}
    function ReadRetainedPoolCount: Integer;
{$ENDIF}
  public
    constructor Create(const APool: ICommDataPool; const AClock: TFunc<Int64>;
      const ADeliveredChannelsPool: IDeliveredChannelsPool = nil; APeers: TPeerList = nil);
    destructor Destroy; override;
    function GetPeer(const APeerId: string): IPeer;
    function CanSendPacket(const APeerId: string; APayloadSize: Integer): Boolean;
    function IsOnline(const APeerId: string): Boolean;
    function ConfirmDirectPeer(const AConnection: IStableConnection): Boolean;
    function ReadReachability(const AEndpoint: TPeerEndpoint;
      out AValue: TStableReachability): Boolean;
    function SelectedPath(const APeerId: string; out AStatus: TStableConnectionStatus): TStablePeerPath;
    function HigherPeerPath(ACandidate, ACurrent: TStablePeerPath): Boolean;
    function ReadReadyPeerPath(const APeerId: string; const AEndpoint: TPeerEndpoint;
      out ADirectConfirmed, AHasConnection: Boolean): Boolean;
    function IsWanHeartbeat(const AEndpoint: TPeerEndpoint): Boolean;
    function HeartbeatInterval(const AEndpoint: TPeerEndpoint): Int64;
    function CanQueueChannel(const AId: string; AChannelId: UInt64;
      ACount, APending: Integer; const AChatId: string = ''): Boolean;
    procedure Pump;
    function Snapshot: TArray<TStableStats>;
    function WaitTime(AMaximum: Cardinal): Cardinal;
    function FindConnection(const AEndpoint: TPeerEndpoint): IStableConnection;
    procedure RevokeVerifiedSource(const AConnection: IStableConnection;
      AGeneration: UInt64; const ASource: TPeerEndpoint);
    function RegisterVerifiedSource(const AConnection: IStableConnection;
      AGeneration: UInt64; const ASource: TPeerEndpoint): Boolean;
    function EnsureConnectionForEndpoint(const AEndpoint: TPeerEndpoint;
      ALocalSocketId: Cardinal = 0): IStableConnection;
    function StartSocketTrial(const AEndpoint: TPeerEndpoint; AId: Cardinal): Boolean;
    procedure FinishSocketTrial(AId: Cardinal; AAccepted: Boolean);
    function DetachIdleSocket(AId: Cardinal): Boolean;
    function SocketForPath(const AServer, APeer: TPeerEndpoint): Cardinal;
    procedure ExpireHandshakes(ATimeout: Int64);
    function ConnectionCount: Integer;
    procedure QueuePendingBusiness(const AData: ICommData);
    function PendingBusinessCount: Integer;
    procedure ConfigureHeartbeats(AWanSeconds, ALanSeconds: Integer;
      const ADiscoveryIP: string; ADiscoveryPort: Word; AUseSharedSettings: Boolean = False);
    procedure ConfigureConnectionHandshake(const ALocalId, ABootId: string);
    procedure AcceptNetworkData(const AData: ICommData;
      AFlushOutput: Boolean = False);
    procedure PumpConnectionControls(AMaxPerConnection: Integer);
    procedure ActivateConnectionPath;
    procedure BeginDisconnect;
    function WaitForDisconnect: Boolean;
    procedure ShutdownConnectionPath;
    procedure AddCandidateEndpoint(const AEndpoint: TPeerEndpoint);
    procedure AddObservedCandidate(const AEndpoint, AObserver: TPeerEndpoint);
    procedure SetDiscoveryCandidates(const AEndpoints: TArray<TPeerEndpoint>);
    procedure SetDiscoveryPort(APort: Word);
    procedure RemoveCandidateEndpoint(const AEndpoint: TPeerEndpoint);
    property OnPathEvent: TPathEventHandler read FOnPathEvent write FOnPathEvent;
    function BeginPath(const AEndpoint, AObserver: TPeerEndpoint; ARouteId: UInt64;
      out AAttempt: TPathAttempt): Boolean;
    function CurrentAttempt(const AEndpoint: TPeerEndpoint; out AAttempt: TPathAttempt): Boolean;
    property OnConnectionEnded: TStableConnectionEndedEvent write FOnConnectionEnded;
    function DispatchPendingBusiness(AMaxPackets: Integer): Boolean;
    procedure Send(const AData: ICommData);
    procedure Receive(const AData: ICommData);
    property Events: IConnectionReceiver write FEvents;
    property OnTrace: TStableTraceEvent write FOnTrace;
    property OnHandshakeReject: TStableTraceEvent write FOnHandshakeReject;
    property OnPeerEndpoint: TStablePeerEndpointEvent write FOnPeerEndpoint;
    property OnPeerObservation: TStablePeerEndpointEvent write FOnPeerObservation;
    property OnPathSelected: TStablePeerEndpointEvent write FOnPathSelected;
    property PathClassifier: TStablePathClassifier write FClassifyPath;
    property PathRank: TStablePathRank write FPathRank;
    property OnPeerClosed: TStablePeerEvent write FOnPeerClosed;
    property OnTraceTag: TStableTraceTag write FOnTraceTag;
    property OnDataSent: TStableDataSentEvent write FOnDataSent;
    property OnDelivery: TStableDeliveryEvent write FOnDelivery;
    property OnSendFailure: TStableSendFailureEvent write FOnSendFailure;
    property SendInPin: ICommSender read GetSendInPin;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
    procedure TraceUdpData(const ALine: string);
{$IFEND}
    property ReceiveInPin: ICommReceiver read GetReceiveInPin;
    property SendOutPin: ICommSender write FSendOutPin;
    property ReceiveOutPin: ICommReceiver write SetReceiveOutPin;
  end;

implementation

uses
  Winapi.Windows, System.Math, System.Diagnostics, P2P.Protocol,
  P2P.StableFrames, P2P.StableDeliveryChannels, P2P.Settings;

const
  DISCONNECT_IDLE = 0;
  DISCONNECT_PENDING = 1;
  DISCONNECT_DONE = 2;
  DISCONNECT_WAIT_MS = 500;
  DISCONNECT_RETRY_MS = 200;
  CLOSE_HISTORY_MS = 2000;
  NETWORK_RECEIVE_BATCH_LIMIT = 64;
  PENDING_BUSINESS_PUMP_BATCH_LIMIT = 64;
  HANDSHAKE_TIMEOUT_MS = 4000;
  PROBE_TIMEOUT_MS = 2000;
  DIRECT_CONFIRM_MS = 900;
  REACHABLE_MS = 5000;
  PROBE_REPLIES_PER_SECOND = 256;
  CONNECTION_IDLE_TIMEOUT_MS = 4000;
  HEARTBEAT_MISSES = 3;
  HELLO_INTERVAL_MS = 500;
  SEND_IDLE_WAIT_MS = 10;
  HIGH_RESOLUTION_TIMER_FLAG = $00000002;
  TIMER_MODIFY_STATE_ACCESS = $0002;
  TIMER_TICKS_PER_MS = 10000;
  INNER_POLL_WAIT_LIMIT_MS = 10;
  SEND_EXCEPTION_WAIT_MS = 10;
  SESSION_SUPPLY_TARGET = 4;
  CONNECTION_DATAGRAM_BUDGET_BYTES = 1200;
  INVALID_ENDPOINT_PORT = 0;
  SEND_STOP_NOT_REQUESTED = 0;
  SEND_STOP_REQUESTED = 1;
  BUSINESS_DISPATCH_IDLE = 0;
  BUSINESS_DISPATCH_BUSY = 1;

{作用：建立只管理 Connection 与 PIN 的 Stable 节点。
 使用位置：Stack 组装通讯链路时。
 实现方法：创建端点列表、接口工厂、业务缓冲和事件队列。
 写入时间：2026-11-19 00:40。}
constructor TStableTransport.Create(const APool: ICommDataPool;
  const AClock: TFunc<Int64>; const ADeliveredChannelsPool: IDeliveredChannelsPool;
  APeers: TPeerList);
begin
  inherited Create;
  FPeerList := APeers;
  if not Assigned(FPeerList) then
    FPeerList := TPeerList.Instance;
  FPool := APool;
  FDeliveredChannelsPool := ADeliveredChannelsPool;
  if not Assigned(FDeliveredChannelsPool) then
    FDeliveredChannelsPool := TDeliveredChannelsPool.Create;
{$IFDEF STABLE_LOOPBACK_TRACE}
  Supports(FPool, ICommDataPoolDiagnostics, FPoolDiagnostics);
{$ENDIF}
  FClock := AClock;
  FSendWake := TEvent.Create(nil, False, False, '');
  FCloseDone := TEvent.Create(nil, True, False, '');
  FClosePending := TDictionary<UInt64, TClosePath>.Create;
  FRecentCloses := TDictionary<UInt64, TClosePath>.Create;
  FCloseExpiry := TQueue<TPair<UInt64, UInt64>>.Create;
  FConnections := TInterfaceList.Create;
  FNetworkInbound := TInterfaceList.Create;
  FNetworkInputOpen := True;
  FWanSocketId := PRIMARY_SOCKET_ID;
  FConnectionsByPath := TDictionary<string, IStableConnection>.Create;
  FConnectionsByEndpoint := TDictionary<string, IStableConnection>.Create;
  FDirectConnections := TDictionary<string, IStableConnection>.Create;
  {作用：在工厂重新借出连接前清理旧代次。
   使用位置：Connection 工厂的复用入口。
   实现方法：调用对象自己的公开重置方法。
   写入时间：2026-11-20 13:58（补注）。}
  FConnectionFactory := TInterfaceFactory<TStableConnection>.Create(
    procedure(AConnection: TStableConnection)
    begin
      AConnection.ResetForReuse;
    end);
  FHandshakeStarted := TDictionary<string, THandshakeStart>.Create;
  FPendingBusiness := TInterfaceList.Create;
  FStatusLock := TCriticalSection.Create;
  FStatusQueue := TQueue<TStableConnectionStatus>.Create;
  FDiagnosticQueue := TQueue<TConnectionDiagnostic>.Create;
  FDeliveryQueue := TInterfaceList.Create;
  FContacts := TDictionary<string, TStableConnectionStatus>.Create;
  FReadyPaths := TDictionary<string, TStableConnectionStatus>.Create;
  FCandidates := TList<TPeerEndpoint>.Create;
end;

{作用：释放 Connection 管理节点与持有的接口引用。
 使用位置：Stack 停止发送线程并断开 PIN 后。
 实现方法：先关闭 Connection，再释放队列、工厂和同步对象。
 写入时间：2026-11-19 00:40。}
destructor TStableTransport.Destroy;
begin
  ShutdownConnectionPath;
  FCloseExpiry.Free;
  FRecentCloses.Free;
  FClosePending.Free;
  FCloseDone.Free;
  FSendWake.Free;
  FCandidates.Free;
  FReadyPaths.Free;
  FContacts.Free;
  FDeliveryQueue.Free;
  FDiagnosticQueue.Free;
  FStatusQueue.Free;
  FStatusLock.Free;
  FPendingBusiness.Free;
  FHandshakeStarted.Free;
  FDirectConnections.Free;
  FConnectionsByEndpoint.Free;
  FConnectionsByPath.Free;
  FConnections.Free;
  FNetworkInbound.Free;
  FConnectionFactory.Free;
  inherited Destroy;
end;
{ Purpose: Expose the send pin. Usage: Composition root.
  Method: Return the existing sender interface. }
{作用：取得内侧发送输入 Pin。
 使用位置：组装层接线时。
 实现方法：返回当前对象的发送接口。
 写入时间：2026-11-18 13:46（补注）。}
function TStableTransport.GetSendInPin: ICommSender;
begin
  Result := Self;
end;

{ Purpose: Expose the receive pin. Usage: Composition root.
  Method: Return the existing receiver interface. }
{作用：取得网络接收输入 Pin。
 使用位置：组装层接线时。
 实现方法：返回当前对象的接收接口。
 写入时间：2026-11-18 13:46（补注）。}
function TStableTransport.GetReceiveInPin: ICommReceiver;
begin
  Result := Self;
end;

{作用：连接用于接纳完整入站业务块的内侧 Pin。
 使用位置：组装层在线程启动前接线，或在线程停止后断开接线时。
 实现方法：保存接收接口并传播给已创建的 Connection，在连接列表锁外完成接线。
 写入时间：2026-11-18 21:02。}
procedure TStableTransport.SetReceiveOutPin(const APin: ICommReceiver);
var
  AConnections: TList<IStableConnection>;
  AConnection: IStableConnection;
begin
  FReceiveOutPin := APin;
  AConnections := CollectSendConnections;
  try
    for AConnection in AConnections do
      AConnection.SetReceiveOutPin(APin);
  finally
    AConnections.Free;
  end;
end;

{作用：缓存 Connection 发送线程报告的状态快照。
 使用位置：Connection 握手、重置或关闭状态变化时。
 实现方法：只在短锁内向值队列追加，不直接调用会话或界面。
 写入时间：2026-11-18 21:43。}
procedure TStableTransport.QueueConnectionStatus(
  const AStatus: TStableConnectionStatus);
begin
  // 保留锁：状态/诊断值队列是普通 TQueue，没有内部线程保护；只在所属 Transport 内交接值记录，回调在锁外。
  FStatusLock.Enter;
  try
    FStatusQueue.Enqueue(AStatus);
  finally
    FStatusLock.Leave;
  end;
end;

{作用：缓存 Connection 的可靠业务交付通知。
 使用位置：Connection 发送线程完成交付 ACK 结算时。
 实现方法：用接口列表持有原完整块，业务回调留给通讯线程执行。
 写入时间：2026-11-18 21:43。}
procedure TStableTransport.QueueConnectionDelivery(const AData: ICommData);
begin
  FDeliveryQueue.Add(AData);
end;

{作用：缓存可靠发送失败结果。使用位置：Connection 退役、清理或入口分派拒绝时。
 实现方法：复用诊断队列，持有完整块引用供通讯线程消费。写入时间：2026-12-17 21:00。}
procedure TStableTransport.QueueSendFailure(const AFailure: TStableSendFailure);
var
  ADiagnostic: TConnectionDiagnostic;
begin
  if not Assigned(FOnSendFailure) then
    Exit;
  ADiagnostic.Kind := cdSendFailure;
  ADiagnostic.SendFailure := AFailure;
  FStatusLock.Enter;
  try
    FDiagnosticQueue.Enqueue(ADiagnostic);
  finally
    FStatusLock.Leave;
  end;
end;

{作用：报告 Stable 入口无法交接的完整块。使用位置：业务分派及停机清理时。
 实现方法：读取原上下文及会话号，经事件队列交接。写入时间：2026-12-17 21:00。}
procedure TStableTransport.RejectPendingBusiness(const AData: ICommData;
  AReason: TStableSendFailureReason);
var
  AContext: TCommContext;
  AFailure: TStableSendFailure;
  ABytes: TBytes;
  ACount, AOffset: Integer;
begin
  if not Assigned(FOnSendFailure) then
    Exit;
  AContext := AData.Context;
  AFailure.Data := AData;
  AFailure.PeerId := AContext.PeerId;
  AFailure.LocalEpoch := AContext.LocalEpoch;
  AFailure.RemoteEpoch := AContext.RemoteEpoch;
  AFailure.ChannelId := 0;
  AFailure.MessageNo := 0;
  AFailure.Reason := AReason;
  AData.BorrowDatagram(ABytes, ACount);
  if not ReadVarInt(ABytes, AFailure.ChannelId, AOffset) then
    AFailure.ChannelId := 0;
  QueueSendFailure(AFailure);
end;

{作用：把 Connection 可靠调度日志交给通讯线程。
 使用位置：每条 Connection 内部可靠组件报告诊断事件时。
 实现方法：在状态锁内排入值记录，不跨线程调用异常记录器。
 写入时间：2026-11-18 22:40。}
procedure TStableTransport.QueueConnectionTrace(const APeer, ALine: string);
var
  ADiagnostic: TConnectionDiagnostic;
begin
  if ALine.StartsWith('connection.recovery ') or ALine.StartsWith('connection.probe ') or
    ALine.StartsWith('connection.handshake_rejected ') or
    ALine.StartsWith('connection.handshake_timeout ') then
  begin
    if Assigned(FOnHandshakeReject) then
      FOnHandshakeReject(APeer, ALine);
    Exit;
  end;
  ADiagnostic.Kind := cdTrace;
  ADiagnostic.PeerId := APeer;
  ADiagnostic.Detail := ALine;
  ADiagnostic.WireBytes := 0;
  // 保留锁：状态/诊断值队列是普通 TQueue，没有内部线程保护；只在所属 Transport 内交接值记录，回调在锁外。
  FStatusLock.Enter;
  try
    FDiagnosticQueue.Enqueue(ADiagnostic);
  finally
    FStatusLock.Leave;
  end;
end;

{作用：把文件 DATA 实际发包计数交给通讯线程。
 使用位置：Connection 内部可靠组件完成 UDP 发送时。
 实现方法：保存 Peer、文件标签和字节数，延后交给异常记录器。
 写入时间：2026-11-18 22:40。}
procedure TStableTransport.QueueConnectionDataSent(const APeer, ATag: string;
  AWireBytes: Integer);
var
  ADiagnostic: TConnectionDiagnostic;
begin
  ADiagnostic.Kind := cdDataSent;
  ADiagnostic.PeerId := APeer;
  ADiagnostic.Detail := ATag;
  ADiagnostic.WireBytes := AWireBytes;
  // 保留锁：状态/诊断值队列是普通 TQueue，没有内部线程保护；只在所属 Transport 内交接值记录，回调在锁外。
  FStatusLock.Enter;
  try
    FDiagnosticQueue.Enqueue(ADiagnostic);
  finally
    FStatusLock.Leave;
  end;
end;

{作用：在通讯线程处理连接状态和可靠交付事件。
 使用位置：新路径每轮处理 UDP 输入之后。
 实现方法：入口固定各队列本批数量，短锁内取引用，锁外处理；期间新增通知留待下轮。
 写入时间：2026-11-18 21:43。}
procedure TStableTransport.ProcessConnectionEvents;
var
  AStatusCount, ADiagnosticCount, ADeliveryCount: Integer;
begin
  CaptureConnectionEventCounts(AStatusCount, ADiagnosticCount, ADeliveryCount);
  ProcessConnectionStatuses(AStatusCount);
  ProcessConnectionDiagnostics(ADiagnosticCount);
  ProcessConnectionDeliveries(ADeliveryCount);
end;

{作用：取得本轮处理的连接事件数量。
 使用位置：ProcessConnectionEvents 开始处理各事件队列前。
 实现方法：按现有队列的同步方式读取状态、诊断和交付数量。
 写入时间：2026-11-23 07:53（补注，原始时间未考证）。}
procedure TStableTransport.CaptureConnectionEventCounts(out AStatusCount,
  ADiagnosticCount, ADeliveryCount: Integer);
begin
  // 保留锁：普通值队列没有内部保护，整轮入口在同一短锁内取得各批数量，锁外处理。
  FStatusLock.Enter;
  try
    AStatusCount := FStatusQueue.Count;
    ADiagnosticCount := FDiagnosticQueue.Count;
  finally
    FStatusLock.Leave;
  end;
  ADeliveryCount := FDeliveryQueue.Count;
end;

{作用：处理本轮连接状态通知并更新 Peer 状态缓存。
 使用位置：通讯线程通过 ProcessConnectionEvents 处理连接事件时。
 实现方法：短锁内逐条出队，锁外忽略不匹配的离线通知、更新缓存并通知上层。
 写入时间：2026-11-22 05:36（本次补注，原始时间未考证）。}
procedure TStableTransport.ProcessConnectionStatuses(ACount: Integer);
var
  AStatus: TStableConnectionStatus;
  ATurn: Integer;
begin
  for ATurn := 1 to ACount do
  begin
    // 保留锁：状态/诊断值队列是普通 TQueue，没有内部线程保护；只在所属 Transport 内交接值记录，回调在锁外。
    FStatusLock.Enter;
    try
      if FStatusQueue.Count = 0 then
        Break;
      AStatus := FStatusQueue.Dequeue;
    finally
      FStatusLock.Leave;
    end;
    ApplyConnectionStatus(AStatus);
  end;
end;

{作用：判定已就绪路径的优先级。使用位置：通讯线程选路。
 实现方法：由组装层提供实际路由，独立 Stable 沿用握手证据。
 写入时间：2026-12-18 22:49。}
function TStableTransport.ClassifyPath(const AStatus: TStableConnectionStatus): TStablePeerPath;
begin
  if not AStatus.StableReady then
    Exit(sppNone);
  if Assigned(FClassifyPath) then
    Exit(FClassifyPath(AStatus));
  if not AStatus.DirectHandshakeConfirmed then
    Exit(sppRelay);
  if IsWanHeartbeat(AStatus.Endpoint) then
    Exit(sppWan);
  Result := sppLan;
end;

{作用：比较两条 Peer 路径的优先级。使用位置：调度候选、提交结果及选择备用路径。
 实现方法：生产通讯栈提供统一策略顺序，独立 Stable 诊断沿用枚举顺序。
 写入时间：2026-12-18 23:30。}
function TStableTransport.HigherPeerPath(ACandidate, ACurrent: TStablePeerPath): Boolean;
begin
  if Assigned(FPathRank) then
    Exit(FPathRank(ACandidate) > FPathRank(ACurrent));
  Result := Ord(ACandidate) > Ord(ACurrent);
end;

{作用：核对排队的连接状态。使用位置：状态消费和路径读取。
 实现方法：比对仍在端点索引中的实例、身份和代次。写入时间：2026-12-18 22:49。}
function TStableTransport.CurrentStatus(const AStatus: TStableConnectionStatus): Boolean;
var
  AConnection: IStableConnection;
begin
  AConnection := FindConnection(AStatus.Endpoint);
  Result := Assigned(AConnection) and (AConnection.InboundId = AStatus.Generation) and
    (AConnection.OutboundId = AStatus.RemoteGeneration) and
    (AConnection.PeerId = AStatus.PeerId) and (AConnection.State <> scClosed) and
    (not AStatus.StableReady or AConnection.StableReady);
end;

{作用：在两条已就绪的 LAN 连接中确定相同的选择。使用位置：主路径提交和备用路径选择。
 实现方法：按 Peer GUID 顺序比较两端入站编号，使不同的握手到达顺序得出同一结果。
 写入时间：2026-12-19 21:35。}
function TStableTransport.PreferLanConnection(const ACandidate,
  ACurrent: TStableConnectionStatus): Boolean;
begin
  if CompareStr(FLocalId, ACandidate.PeerId) < 0 then
  begin
    if ACandidate.Generation <> ACurrent.Generation then
      Exit(ACandidate.Generation < ACurrent.Generation);
    Exit(ACandidate.RemoteGeneration < ACurrent.RemoteGeneration);
  end;
  if ACandidate.RemoteGeneration <> ACurrent.RemoteGeneration then
    Exit(ACandidate.RemoteGeneration < ACurrent.RemoteGeneration);
  Result := ACandidate.Generation < ACurrent.Generation;
end;

{作用：选择仍可用的备用路径。使用位置：主路径离线时。
 实现方法：在该 Peer 已就绪的路径中选择最高优先级。写入时间：2026-12-18 22:49。}
function TStableTransport.BestReadyStatus(const APeerId: string;
  var AStatus: TStableConnectionStatus): Boolean;
var
  ACandidate: TStableConnectionStatus;
  ABest, APath: TStablePeerPath;
begin
  ABest := sppNone;
  for ACandidate in FReadyPaths.Values do
    if (ACandidate.PeerId = APeerId) and CurrentStatus(ACandidate) then
    begin
      APath := ClassifyPath(ACandidate);
      if not HigherPeerPath(APath, ABest) and
        ((APath <> sppLan) or (ABest <> sppLan) or
          not PreferLanConnection(ACandidate, AStatus)) then
        Continue;
      ABest := APath;
      AStatus := ACandidate;
    end;
  Result := ABest <> sppNone;
end;

{作用：提交同一 Peer 的主连接。使用位置：通讯线程消费握手和离线通知。
 实现方法：候选先记录，主路径按状态选择，并从同一提交点更新业务端点与联系人。
 写入时间：2026-12-18 22:49。}
procedure TStableTransport.ApplyConnectionStatus(const AStatus: TStableConnectionStatus);
var
  ASelected, APrevious, AStored: TStableConnectionStatus;
  AContact: TConnectionPeer;
  APeer: IPeer;
  AKey: string;
  APath, ACurrentPath: TStablePeerPath;
  AHadStatus, ASamePath, APathChanged: Boolean;
begin
  ASelected := AStatus;
  AKey := EndpointKey(AStatus.Endpoint);
  AHadStatus := FContacts.TryGetValue(AStatus.PeerId, APrevious);
  ASamePath := AHadStatus and (APrevious.Generation = AStatus.Generation) and
    (APrevious.RemoteGeneration = AStatus.RemoteGeneration) and
    (EndpointKey(APrevious.Endpoint) = AKey);
  if AStatus.Online then
  begin
    if not CurrentStatus(AStatus) then
      Exit;
    APath := ClassifyPath(AStatus);
    if APath <> sppNone then
      FReadyPaths.AddOrSetValue(AKey, AStatus);
    if AHadStatus and APrevious.Online and CurrentStatus(APrevious) then
    begin
      ACurrentPath := ClassifyPath(APrevious);
      if HigherPeerPath(ACurrentPath, APath) then
        Exit;
      if not ASamePath and (ACurrentPath <> sppNone) and
        not HigherPeerPath(APath, ACurrentPath) and
        ((APath <> sppLan) or (ACurrentPath <> sppLan) or
          not PreferLanConnection(AStatus, APrevious)) then
        Exit;
    end;
  end
  else
  begin
    if FReadyPaths.TryGetValue(AKey, AStored) and (AStored.Generation = AStatus.Generation) and
      (AStored.RemoteGeneration = AStatus.RemoteGeneration) then
      FReadyPaths.Remove(AKey);
    if not ASamePath then
      Exit;
    BestReadyStatus(AStatus.PeerId, ASelected);
  end;
  APathChanged := not AHadStatus or (APrevious.Online <> ASelected.Online) or
    (APrevious.Generation <> ASelected.Generation) or
    (APrevious.RemoteGeneration <> ASelected.RemoteGeneration) or
    (EndpointKey(APrevious.Endpoint) <> EndpointKey(ASelected.Endpoint)) or
    (APrevious.StableReady <> ASelected.StableReady) or
    (ClassifyPath(APrevious) <> ClassifyPath(ASelected));
  FContacts.AddOrSetValue(ASelected.PeerId, ASelected);
  APeer := GetPeer(ASelected.PeerId);
  if Assigned(APeer) and ASelected.Online then
    APeer.Endpoint := ASelected.Endpoint;
  if APathChanged and Assigned(FOnPathSelected) then
    FOnPathSelected(ASelected);
  if AStatus.Online and ASelected.StableReady and not ASelected.ViaRelay and Assigned(FOnPeerObservation) then
    FOnPeerObservation(ASelected);
  if ASelected.StableReady and (APathChanged or (APrevious.ViaRelay and not ASelected.ViaRelay) or
    (EndpointKey(APrevious.ObservedEndpoint) <> EndpointKey(ASelected.ObservedEndpoint))) and
    Assigned(FOnPeerEndpoint) then
    FOnPeerEndpoint(ASelected);
  if APathChanged and not ASelected.Online and Assigned(FOnPeerClosed) then
    FOnPeerClosed(ASelected.PeerId);
  if APathChanged and Assigned(FEvents) then
  begin
    AContact.Id := ASelected.PeerId;
    AContact.Endpoint := ASelected.Endpoint;
    AContact.Online := ASelected.Online;
    FEvents.PeerChanged(AContact);
  end;
end;

{作用：转发本轮连接诊断通知。
 使用位置：通讯线程通过 ProcessConnectionEvents 处理完状态通知后。
 实现方法：短锁内逐条出队，锁外按通知类型调用跟踪或发送统计回调。
 写入时间：2026-11-22 05:36（本次补注，原始时间未考证）。}
procedure TStableTransport.ProcessConnectionDiagnostics(ACount: Integer);
var
  ADiagnostic: TConnectionDiagnostic;
  ATurn: Integer;
begin
  for ATurn := 1 to ACount do
  begin
    // 保留锁：状态/诊断值队列是普通 TQueue，没有内部线程保护；只在所属 Transport 内交接值记录，回调在锁外。
    FStatusLock.Enter;
    try
      if FDiagnosticQueue.Count = 0 then
        Break;
      ADiagnostic := FDiagnosticQueue.Dequeue;
    finally
      FStatusLock.Leave;
    end;
    case ADiagnostic.Kind of
      cdSendFailure:
        if Assigned(FOnSendFailure) then
          FOnSendFailure(ADiagnostic.SendFailure);
      cdTrace:
        if Assigned(FOnTrace) then
          FOnTrace(ADiagnostic.PeerId, ADiagnostic.Detail);
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
      cdInboundTrace:
        RenderInboundTrace(ADiagnostic);
{$IFEND}
      cdDataSent:
        if Assigned(FOnDataSent) then
          FOnDataSent(ADiagnostic.PeerId, ADiagnostic.Detail,
            ADiagnostic.WireBytes);
    end;
  end;
end;

{作用：转发本轮可靠传输交付确认。
 使用位置：通讯线程通过 ProcessConnectionEvents 处理完诊断通知后。
 实现方法：短锁内取得业务块强引用并出队，锁外读取通道编号并将载荷偏移传给交付回调。
 写入时间：2026-11-22 05:36（本次补注，原始时间未考证）。}
procedure TStableTransport.ProcessConnectionDeliveries(ABatchCount: Integer);
var
  AData: ICommData;
  ABytes: TBytes;
  ACount, AOffset: Integer;
  AChannelId: UInt64;
  ATurn: Integer;
begin
  for ATurn := 1 to ABatchCount do
  begin
    // 保留锁：交付消费与关闭清理可能并发；检查、取得强引用和删除必须一致，业务回调在锁外。
    FDeliveryQueue.Lock;
    try
      if FDeliveryQueue.Count = 0 then
        Break;
      AData := FDeliveryQueue[0] as ICommData;
      FDeliveryQueue.Delete(0);
    finally
      FDeliveryQueue.Unlock;
    end;
    if Assigned(FOnDelivery) then
    begin
      AData.BorrowDatagram(ABytes, ACount);
      if (ACount > 0) and ReadVarInt(ABytes, AChannelId, AOffset) then
        FOnDelivery(AData, AOffset);
    end;
  end;
end;

{作用：推进生产 Connection 路径的 UDP 输入和连接维护。
 使用位置：Stable 内部线程每轮调度时。
 实现方法：清理超时握手，并周期检查候选端点和现有连接。
 写入时间：2026-11-18 21:43。}
function TStableTransport.PumpActiveConnections: Boolean;
var
  AConnections: TList<IStableConnection>;
  AConnection: IStableConnection;
  AEndpoint, ASelectedEndpoint: TPeerEndpoint;
  APeer: IPeer;
  AIndex: Integer;
  ANow, AIdleTimeout, AHeartbeatInterval: Int64;
  ACandidates: TArray<TPeerEndpoint>;
  AStandby: Boolean;
begin
  Result := False;
  ExpireHandshakes(HANDSHAKE_TIMEOUT_MS);
  ANow := Int64(GetTickCount64);
  if ANow - Int64(FLastHelloAt) < HELLO_INTERVAL_MS then
    Exit;
  FLastHelloAt := UInt64(ANow);
  // 应用线程登记候选，发送线程只在锁内复制本轮快照。
  TMonitor.Enter(FCandidates);
  try
    ACandidates := FCandidates.ToArray + FDiscoveryCandidates;
  finally
    TMonitor.Exit(FCandidates);
  end;
  for AEndpoint in ACandidates do
    EnsureConnectionForEndpoint(AEndpoint);
  AConnections := TList<IStableConnection>.Create;
  try
    // 保留锁：连接创建/过期摘除可能与快照读取并发；短锁内仅复制接口引用，子对象方法在锁外调用。
    FConnections.Lock;
    try
      for AIndex := 0 to FConnections.Count - 1 do
        AConnections.Add(FConnections[AIndex] as IStableConnection);
    finally
      FConnections.Unlock;
    end;
    for AConnection in AConnections do
    begin
      if AConnection.State = scReady then
      begin
        AHeartbeatInterval := HeartbeatInterval(AConnection.Endpoint);
        AIdleTimeout := HEARTBEAT_MISSES * AHeartbeatInterval;
        if AIdleTimeout = 0 then
        begin
          AIdleTimeout := CONNECTION_IDLE_TIMEOUT_MS;
          AHeartbeatInterval := HELLO_INTERVAL_MS;
        end;
        AStandby := False;
        APeer := GetPeer(AConnection.PeerId);
        if Assigned(APeer) and AConnection.StableReady then
        begin
          ASelectedEndpoint := APeer.Endpoint;
          AStandby := (ASelectedEndpoint.Port <> 0) and
            (EndpointKey(ASelectedEndpoint) <> EndpointKey(AConnection.Endpoint));
        end;
        if AStandby then
        begin
          if ANow - AConnection.GetLastReceivedAt >= AIdleTimeout then
            AConnection.Close;
          Continue;
        end;
        if ANow - AConnection.GetLastReceivedAt >= AIdleTimeout then
        begin
          var ACurrentAttempt: TPathAttempt;
          if CurrentAttempt(AConnection.Endpoint, ACurrentAttempt) and
            (ACurrentAttempt.Generation = AConnection.InboundId) then
            ReportPathEnd(ACurrentAttempt, False);
          AConnection.RequestReset;
          if Assigned(FOnConnectionEnded) then
            FOnConnectionEnded(AConnection.Endpoint, False);
          Result := True;
          Continue;
        end;
        // 普通握手可先于 Stable 确认，重连时在可靠路径就绪前继续握手。
        if AConnection.StableReady and
          not AConnection.HeartbeatDue(ANow, AHeartbeatInterval) then
          Continue;
      end;
      if AConnection.State <> scClosed then
      begin
        if AConnection.State = scHandshaking then
          BeginProbe(AConnection);
        AConnection.SendHello;
        Result := True;
      end;
    end;
  finally
    AConnections.Free;
  end;
end;

{作用：准备独立探测。使用位置：发现端点握手超时后。
  实现方法：每个候选一组随机探测编号和随机值，不创建连接。写入时间：2026-12-29 11:08。}
constructor TLocalPortProbe.Create(const AEndpoint: TPeerEndpoint; const ALocalId: TGUID;
  ADeadline: UInt64);
var
  AId: TGUID;
  ATarget: UInt64;
begin
  inherited Create;
  FEndpoint := AEndpoint;
  FDeadline := ADeadline;
  FLocalId := ALocalId;
  CreateGUID(AId);
  Move(AId.D4, ATarget, SizeOf(ATarget));
  FRequest := TStableProbe.Create(spPing, ATarget);
end;

{作用：取探测编号。使用位置：诊断日志。
  实现方法：读取本轮固定 Target。写入时间：2026-12-29 11:08。}
function TLocalPortProbe.ProbeId: UInt64;
begin
  Result := FRequest.Header.Target;
end;

{作用：探测指定本地出口。使用位置：发现重试定时器。
  实现方法：按原二进制格式直接交给 UDP，不使用中继。写入时间：2026-12-29 11:08。}
procedure TLocalPortProbe.Ping(ASocketId: Cardinal; const APool: ICommDataPool;
  const AUdp: ICommSender);
begin
  if (ASocketId <= PRIMARY_SOCKET_ID) or (GetTickCount64 >= FDeadline) or
    IsEqualGUID(FRequest.Nonce, TGUID.Empty) or (ProbeId = 0) then
    Exit;
  TInterlocked.CompareExchange(FSocketId, ASocketId, Cardinal(0));
  if (FSocketId = ASocketId) and not Answered then
    FRequest.Send(APool, AUdp, FEndpoint, ASocketId);
end;

{作用：验证新端口的直接 PONG。使用位置：独立 UDP 探测接收 PIN。
  实现方法：校验端点、实例、编号、随机值、时限，忽略其余报文。写入时间：2026-12-29 11:08。}
procedure TLocalPortProbe.Receive(const AData: ICommData);
var
  AProbe: TStableProbe;
begin
  if (AData.LocalSocketId <= PRIMARY_SOCKET_ID) or
    (TInterlocked.CompareExchange(FSocketId, Cardinal(0), Cardinal(0)) <> AData.LocalSocketId) or
    (GetTickCount64 >= FDeadline) or AData.Context.ViaRelay or
    (AData.Endpoint.Port <> FEndpoint.Port) or (AData.Endpoint.IP <> FEndpoint.IP) or
    not TStableProbe.Decode(AData, AProbe) or (AProbe.Command <> spPong) or
    (AProbe.Header.Target <> ProbeId) or not IsEqualGUID(AProbe.Nonce, FRequest.Nonce) or
    IsEqualGUID(AProbe.PeerId, FLocalId) then
    Exit;
  TInterlocked.CompareExchange(FAnswered, 1, 0);
end;

{作用：读取探测结果。使用位置：通信线程检查本轮应答。
  实现方法：原子读取成功标记。写入时间：2026-12-29 11:08。}
function TLocalPortProbe.Answered: Boolean;
begin
  Result := TInterlocked.CompareExchange(FAnswered, 0, 0) <> 0;
end;

{作用：主动握手前独立探测 UDP。使用位置：PumpActiveConnections。
 实现方法：每个接收编号先发一次，固定环形表限制占用，超额不阻塞 HELLO。
 写入时间：2026-12-28 23:00。}
procedure TStableTransport.BeginProbe(const AConnection: IStableConnection);
var
  AEndpoint: TPeerEndpoint;
  AGeneration: UInt64;
  AProbe: TStableProbe;
  I: Integer;
begin
  AGeneration := AConnection.InboundId;
  AEndpoint := AConnection.Endpoint;
  // 主动候选和待发队列共用同一个端点，避免每个 HELLO 重复发 PING。
  FStatusLock.Enter;
  try
    for I := Low(FProbes) to High(FProbes) do
      if FProbes[I].Generation = AGeneration then
        Exit;
  finally
    FStatusLock.Leave;
  end;
  AProbe := TStableProbe.Create(spPing, AGeneration);
  if ReserveProbe(AEndpoint, AProbe, nil) < 0 then
    Exit;
  AProbe.Send(FPool, FSendOutPin, AEndpoint, AConnection.LocalSocketId);
  QueueConnectionTrace('', Format('connection.probe action=ping endpoint=%s:%d local_id=%s',
    [AEndpoint.IP, AEndpoint.Port, UIntToStr(AGeneration)]));
end;

{作用：为一次 PING 分配有界应答槽。使用位置：初次握手和按需核对直收路径。
 实现方法：状态锁保护随机数及等待事件。定时握手按代次去重，主动复核独立匹配。
 写入时间：2026-12-31 16:30。}
function TStableTransport.ReserveProbe(const AEndpoint: TPeerEndpoint; const AProbe: TStableProbe;
  AWaiter: TEvent): Integer;
var
  ANow: Int64;
  AIndex: Integer;
begin
  Result := -1;
  if IsEqualGUID(AProbe.Nonce, TGUID.Empty) then
    Exit;
  ANow := FClock();
  FStatusLock.Enter;
  try
    if not Assigned(AWaiter) then
      for AIndex := Low(FProbes) to High(FProbes) do
        if FProbes[AIndex].Generation = AProbe.Header.Target then
          Exit;
    AIndex := FProbeCursor;
    if Assigned(FProbes[AIndex].Waiter) or ((FProbes[AIndex].Generation <> 0) and
      (ANow - FProbes[AIndex].StartedAt < PROBE_TIMEOUT_MS)) then
      Exit;
    FProbeCursor := (AIndex + 1) mod Length(FProbes);
    FProbes[AIndex] := Default(TProbeSlot);
    FProbes[AIndex].Endpoint := AEndpoint;
    FProbes[AIndex].Generation := AProbe.Header.Target;
    FProbes[AIndex].Nonce := AProbe.Nonce;
    FProbes[AIndex].StartedAt := ANow;
    FProbes[AIndex].Waiter := AWaiter;
    Result := AIndex;
  finally
    FStatusLock.Leave;
  end;
end;

{作用：即时复核当前代次的直接 UDP 往返。使用位置：目录 RPC 工作线程。
 实现方法：独立随机数排除先前握手的回应。只在请求线程限时等待接收线程，
 状态锁内摘除事件后再释放。收发、关闭和心跳均不等待本次查询。
 写入时间：2026-12-31 16:30。}
function TStableTransport.ConfirmDirectPeer(const AConnection: IStableConnection): Boolean;
var
  AEndpoint: TPeerEndpoint;
  AProbe: TStableProbe;
  AReply: TStableReachability;
  AWaiter: TEvent;
  AIndex: Integer;
begin
  Result := False;
  if not Assigned(AConnection) or not AConnection.StableReady or not Assigned(FSendOutPin) then
    Exit;
  AEndpoint := AConnection.Endpoint;
  AProbe := TStableProbe.Create(spPing, AConnection.InboundId);
  AWaiter := TEvent.Create;
  try
    AIndex := ReserveProbe(AEndpoint, AProbe, AWaiter);
    if AIndex < 0 then
      Exit;
    try
      AProbe.Send(FPool, FSendOutPin, AEndpoint, AConnection.LocalSocketId);
      if AWaiter.WaitFor(DIRECT_CONFIRM_MS) <> wrSignaled then
        Exit;
    finally
      FStatusLock.Enter;
      try
        AReply := FProbes[AIndex].Result;
        FProbes[AIndex] := Default(TProbeSlot);
      finally
        FStatusLock.Leave;
      end;
    end;
    Result := not AReply.ViaRelay and (AReply.RoundTripMs < DIRECT_CONFIRM_MS) and
      (FindConnection(AEndpoint) = AConnection) and AConnection.StableReady and
      SameText(GUIDToString(AReply.PeerId), AConnection.PeerId) and
      SameText(GUIDToString(AReply.BootId), AConnection.RemoteBoot) and
      (AConnection.InboundId = AProbe.Header.Target);
  finally
    AWaiter.Free;
  end;
end;

{作用：处理握手前控制命令。使用位置：AcceptNetworkData 在创建连接之前。
 实现方法：等长限速应答，仅匹配现用编号和实际来源的 PONG 写入短时快照。
 写入时间：2026-12-28 23:00。}
procedure TStableTransport.AcceptProbe(const AData: ICommData);
var
  AProbe: TStableProbe;
  AConnection: IStableConnection;
  AEndpoint: TPeerEndpoint;
  ANow, AElapsed: Int64;
  AViaRelay, AMatched: Boolean;
  I: Integer;
begin
  if not TStableProbe.Decode(AData, AProbe) then
    Exit;
  AEndpoint := AData.Endpoint;
  ANow := FClock();
  if AProbe.Command = spPing then
  begin
    FStatusLock.Enter;
    try
      if (ANow - FReplyWindow >= 1000) or (ANow < FReplyWindow) then
      begin
        FReplyWindow := ANow;
        FProbeReplies := 0;
      end;
      if FProbeReplies >= PROBE_REPLIES_PER_SECOND then
        Exit;
      Inc(FProbeReplies);
    finally
      FStatusLock.Leave;
    end;
    AProbe.Command := spPong;
    AProbe.PeerId := StringToGUID(FLocalId);
    AProbe.BootId := StringToGUID(FBootId);
    AProbe.Send(FPool, FSendOutPin, AEndpoint, AData.LocalSocketId);
    if Assigned(FOnHandshakeReject) then
      QueueConnectionTrace('', Format(
        'connection.probe action=pong_queued endpoint=%s:%d socket_id=%d target_id=%s',
        [AEndpoint.IP, AEndpoint.Port, AData.LocalSocketId, UIntToStr(AProbe.Header.Target)]));
    Exit;
  end;
  AConnection := FindReceiveConnection(AData);
  if (AConnection = nil) or (AConnection.State = scClosed) then
    Exit;
  if AProbe.Command <> spPong then
  begin
    AConnection.Receive(AData);
    Exit;
  end;
  if (AConnection.InboundId <> AProbe.Header.Target) or
    IsEqualGUID(AProbe.PeerId, StringToGUID(FLocalId)) then
    Exit;
  AViaRelay := AData.Context.ViaRelay;
  AMatched := False;
  AElapsed := 0;
  FStatusLock.Enter;
  try
    for I := Low(FProbes) to High(FProbes) do
      if (FProbes[I].Generation = AProbe.Header.Target) and
        IsEqualGUID(FProbes[I].Nonce, AProbe.Nonce) then
      begin
        AElapsed := ANow - FProbes[I].StartedAt;
        if FProbes[I].Answered or (AElapsed < 0) or (AElapsed >= PROBE_TIMEOUT_MS) or
          (FProbes[I].Endpoint.IP <> AEndpoint.IP) or (FProbes[I].Endpoint.Port <> AEndpoint.Port) or
          (Assigned(FProbes[I].Waiter) and AViaRelay) then
          Exit;
        FProbes[I].Result.PeerId := AProbe.PeerId;
        FProbes[I].Result.BootId := AProbe.BootId;
        FProbes[I].Result.ReceivedAt := ANow;
        FProbes[I].Result.RoundTripMs := AElapsed;
        FProbes[I].Result.ViaRelay := AViaRelay;
        FProbes[I].Answered := True;
        if Assigned(FProbes[I].Waiter) then
          FProbes[I].Waiter.SetEvent;
        AMatched := True;
        Break;
      end;
  finally
    FStatusLock.Leave;
  end;
  if AMatched then
    QueueConnectionTrace(GUIDToString(AProbe.PeerId), Format(
      'connection.probe action=pong endpoint=%s:%d peer=%s local_id=%s rtt_ms=%d relay=%d',
      [AEndpoint.IP, AEndpoint.Port, GUIDToString(AProbe.PeerId),
       UIntToStr(AProbe.Header.Target), AElapsed, Ord(AViaRelay)]));
end;

{作用：读取当前代的短时 UDP 可达性。使用位置：本层诊断或外部只读查询。
 实现方法：不改变连接状态，过期、已关闭或换代均返回未知。
 写入时间：2026-12-28 23:00。}
function TStableTransport.ReadReachability(const AEndpoint: TPeerEndpoint;
  out AValue: TStableReachability): Boolean;
var
  AConnection: IStableConnection;
  AGeneration: UInt64;
  ANow: Int64;
  I: Integer;
begin
  AValue := Default(TStableReachability);
  Result := False;
  AConnection := FindConnection(AEndpoint);
  if (AConnection = nil) or (AConnection.State = scClosed) then
    Exit;
  AGeneration := AConnection.InboundId;
  ANow := FClock();
  FStatusLock.Enter;
  try
    for I := Low(FProbes) to High(FProbes) do
      if (FProbes[I].Generation = AGeneration) and not Assigned(FProbes[I].Waiter) and
        FProbes[I].Answered and
        (FProbes[I].Endpoint.IP = AEndpoint.IP) and (FProbes[I].Endpoint.Port = AEndpoint.Port) and
        (ANow >= FProbes[I].Result.ReceivedAt) and
        (ANow - FProbes[I].Result.ReceivedAt < REACHABLE_MS) then
      begin
        AValue := FProbes[I].Result;
        Exit(True);
      end;
  finally
    FStatusLock.Leave;
  end;
end;

{作用：组合本地路径和远端。使用位置：入站查找和握手期限索引。
  实现方法：固定端口复用原键，附加端口使用独立后缀。写入时间：2026-12-29 11:08。}
function TStableTransport.PathKey(const AEndpoint: TPeerEndpoint; AId: Cardinal): string;
begin
  Result := EndpointKey(AEndpoint);
  if AId > PRIMARY_SOCKET_ID then
    Result := Result + '#' + UIntToStr(AId);
end;

{作用：判断本地路径是否有效。使用位置：持连接锁创建或回收时。
  实现方法：只接受固定监听和已通过探测的实例。写入时间：2026-12-29 11:08。}
function TStableTransport.SocketAllowed(AId: Cardinal): Boolean;
begin
  Result := (AId = PRIMARY_SOCKET_ID) or ((AId <> 0) and
    ((AId = FSocketIds[0]) or (AId = FSocketIds[1])));
end;

{作用：选择新连接出口。使用位置：连接索引锁内。
  实现方法：试用仅针对指定目标，其他新 WAN 连接沿用已确认出口。写入时间：2026-12-29 11:08。}
function TStableTransport.SelectSocketLocked(const AEndpoint: TPeerEndpoint;
  AWan: Boolean): Cardinal;
begin
  if (FTrialSocketId <> 0) and (FTrialEndpoint.Port = AEndpoint.Port) and
    (FTrialEndpoint.IP = AEndpoint.IP) then
    Exit(FTrialSocketId);
  if AWan then
    Exit(FWanSocketId);
  Result := PRIMARY_SOCKET_ID;
end;

{作用：保留新路径供握手试用。使用位置：收到独立 PONG 后。
  实现方法：连接锁内登记目标，不替换已就绪连接。写入时间：2026-12-29 11:08。}
function TStableTransport.StartSocketTrial(const AEndpoint: TPeerEndpoint;
  AId: Cardinal): Boolean;
var
  I: Integer;
  AConnection: IStableConnection;
begin
  Result := False;
  if (AId <= PRIMARY_SOCKET_ID) or (AEndpoint.Port = 0) then
    Exit;
  AConnection := FindConnection(AEndpoint);
  if Assigned(AConnection) and (AConnection.State = scReady) then
    Exit;
  FConnections.Lock;
  try
    if FTrialSocketId <> 0 then
      Exit;
    for I := Low(FSocketIds) to High(FSocketIds) do
      if FSocketIds[I] = 0 then
      begin
        FSocketIds[I] := AId;
        FTrialEndpoint := AEndpoint;
        FTrialSocketId := AId;
        Exit(True);
      end;
  finally
    FConnections.Unlock;
  end;
end;

{作用：结算临时路由。使用位置：通信线程完成发现验证或取消。
  实现方法：只对本次实例发布后续 WAN 首选，现有连接维持原绑定。写入时间：2026-12-29 11:08。}
procedure TStableTransport.FinishSocketTrial(AId: Cardinal; AAccepted: Boolean);
begin
  FConnections.Lock;
  try
    if (AId = 0) or (FTrialSocketId <> AId) then
      Exit;
    if AAccepted then
      FWanSocketId := AId;
    FTrialSocketId := 0;
    FTrialEndpoint := Default(TPeerEndpoint);
  finally
    FConnections.Unlock;
  end;
end;

{作用：确定打洞或中继路径的出口。使用位置：事务创建或控制包发送。
  实现方法：优先沿用已有目标或观察服务器端口，缺少连接时取当前 WAN 首选。写入时间：2026-12-29 11:31。}
function TStableTransport.SocketForPath(const AServer, APeer: TPeerEndpoint): Cardinal;
var
  AConnection: IStableConnection;
begin
  FConnections.Lock;
  try
    if (APeer.Port <> 0) and FConnectionsByEndpoint.TryGetValue(EndpointKey(APeer), AConnection) then
      Exit(AConnection.LocalSocketId);
    if (AServer.Port <> 0) and FConnectionsByEndpoint.TryGetValue(EndpointKey(AServer), AConnection) then
      Exit(AConnection.LocalSocketId);
    Result := FWanSocketId;
  finally
    FConnections.Unlock;
  end;
end;

{作用：摘除已无引用的旧端口。使用位置：附加端口回收前。
  实现方法：在创建路径使用的锁内排除在用、试用和首选实例。写入时间：2026-12-29 11:08。}
function TStableTransport.DetachIdleSocket(AId: Cardinal): Boolean;
var
  I: Integer;
begin
  Result := False;
  FConnections.Lock;
  try
    if (AId <= PRIMARY_SOCKET_ID) or (AId = FWanSocketId) or (AId = FTrialSocketId) then
      Exit;
    for I := 0 to FConnections.Count - 1 do
      if (FConnections[I] as IStableConnection).LocalSocketId = AId then
        Exit;
    for I := Low(FSocketIds) to High(FSocketIds) do
      if FSocketIds[I] = AId then
        FSocketIds[I] := 0;
    Result := True;
  finally
    FConnections.Unlock;
  end;
end;

{作用：把网络端点转换成握手期限表的唯一键。
 使用位置：创建或超时检查内部 Connection 时。
 实现方法：组合 IP 文本与端口；端点比较仍使用两个原始字段。
 写入时间：2026-11-18 13:46。}
function TStableTransport.EndpointKey(const AEndpoint: TPeerEndpoint): string;
begin
  Result := AEndpoint.IP + ':' + IntToStr(AEndpoint.Port);
end;

{作用：按来源端点查找内部 Connection 接口。
 使用位置：后续接收分派和独立连接诊断。
 实现方法：内部短锁保护端点索引并取得接口强引用，不持锁调用子 Connection。
 写入时间：2026-11-18 13:46。}
function TStableTransport.FindConnection(
  const AEndpoint: TPeerEndpoint): IStableConnection;
var
  AKey: string;
begin
  AKey := EndpointKey(AEndpoint);
  // 保留锁：端点普通字典可能与连接创建/摘除并发；在所属 Transport 内部取得接口强引用。
  FConnections.Lock;
  try
    FConnectionsByEndpoint.TryGetValue(AKey, Result);
  finally
    FConnections.Unlock;
  end;
end;
{作用：查找普通来源或已验证的直连别名。使用位置：两条 UDP 入站分派路径。
 实现方法：优先固定端点，直收才查别名，随后验证别名仍属当前代次。
 写入时间：2026-12-12 16:50。}
function TStableTransport.FindReceiveConnection(const AData: ICommData): IStableConnection;
var
  AEndpoint: TPeerEndpoint;
begin
  AEndpoint := AData.Endpoint;
  var AKey := PathKey(AEndpoint, AData.LocalSocketId);
  FConnections.Lock;
  try
    if FConnectionsByPath.TryGetValue(AKey, Result) or AData.Context.ViaRelay then
      Exit;
    FDirectConnections.TryGetValue(AKey, Result);
  finally
    FConnections.Unlock;
  end;
  if Assigned(Result) and not Result.IsVerifiedSource(AEndpoint) then
    Result := nil;
end;

{作用：回收指定连接的直连别名。使用位置：别名替换、连接摘除。
 实现方法：调用者持列表锁，更新所属字典。写入时间：2026-12-12 16:50。}
procedure TStableTransport.RemoveVerifiedSources(const AConnection: IStableConnection);
var
  AKey: string;
begin
  for AKey in FDirectConnections.Keys.ToArray do
    if FDirectConnections[AKey] = AConnection then
      FDirectConnections.Remove(AKey);
end;

{作用：把直连源归入原 Connection。使用位置：打洞验证后的路由切换。
 实现方法：事务结果只对当前代次有效，不覆盖其它连接的端点。
 写入时间：2026-12-12 16:50。}
function TStableTransport.RegisterVerifiedSource(const AConnection: IStableConnection;
  AGeneration: UInt64; const ASource: TPeerEndpoint): Boolean;
var
  AExisting: IStableConnection;
  AKey: string;
begin
  AKey := PathKey(ASource, AConnection.LocalSocketId);
  Result := False;
  FConnections.Lock;
  try
    if FConnections.IndexOf(AConnection) < 0 then
      Exit;
    if FConnectionsByPath.TryGetValue(AKey, AExisting) and (AExisting <> AConnection) then
      Exit;
    if FDirectConnections.TryGetValue(AKey, AExisting) and (AExisting <> AConnection) then
      Exit;
    if not AConnection.UseVerifiedSource(AGeneration, ASource) then
      Exit;
    RemoveVerifiedSources(AConnection);
    FDirectConnections.Add(AKey, AConnection);
    Result := True;
  finally
    FConnections.Unlock;
  end;
end;

{作用：撤销本次直收别名。使用位置：出口切换失败或原地恢复转发。
 实现方法：只移除同一连接、套接字、来源及代次的登记。写入时间：2026-12-31 20:38。}
procedure TStableTransport.RevokeVerifiedSource(const AConnection: IStableConnection;
  AGeneration: UInt64; const ASource: TPeerEndpoint);
var
  AKey: string;
  AOwner: IStableConnection;
begin
  if not Assigned(AConnection) then
    Exit;
  AKey := PathKey(ASource, AConnection.LocalSocketId);
  FConnections.Lock;
  try
    if FDirectConnections.TryGetValue(AKey, AOwner) and (AOwner = AConnection) and
      AConnection.IsVerifiedSource(ASource) and
      AConnection.UseVerifiedSource(AGeneration, Default(TPeerEndpoint)) then
      FDirectConnections.Remove(AKey);
  finally
    FConnections.Unlock;
  end;
end;

{作用：取得来源端点唯一的 Connection。
 使用位置：Stable 网络接收分派及独立诊断。
 实现方法：先查现有列表，缺失时从工厂借出；锁内复查以避免重复创建。
 写入时间：2026-11-18 13:46。}
function TStableTransport.EnsureConnectionForEndpoint(
  const AEndpoint: TPeerEndpoint; ALocalSocketId: Cardinal): IStableConnection;
var
  AKey, APathKey: string;
  AConnection: IStableConnection;
  AStarted: THandshakeStart;
  AId: Cardinal;
  AWan: Boolean;
begin
  if TInterlocked.CompareExchange(FClosing, 0, 0) <> 0 then
    Exit(nil);
  // 同一远端只发布一条业务路径。其他本地端口的来包不能接管该连接。
  Result := FindConnection(AEndpoint);
  if Assigned(Result) then
  begin
    if (ALocalSocketId <> 0) and (Result.LocalSocketId <> ALocalSocketId) then
      Result := nil;
    Exit;
  end;
  AWan := IsWanHeartbeat(AEndpoint);
  FConnections.Lock;
  try
    AId := ALocalSocketId;
    if AId = 0 then
      AId := SelectSocketLocked(AEndpoint, AWan);
    if not SocketAllowed(AId) then
      Exit(nil);
  finally
    FConnections.Unlock;
  end;
  if (AEndpoint.IP = '') or (AEndpoint.Port = INVALID_ENDPOINT_PORT) then
    raise EArgumentException.Create('Invalid connection source endpoint');
  AConnection := FConnectionFactory.GetInstance as IStableConnection;
  AConnection.Initialize(AEndpoint, FDeliveredChannelsPool, AId);
  if FLocalId <> '' then
    AConnection.Configure(FLocalId, FBootId, FPool, FSendOutPin);
  AConnection.SetReceiveOutPin(FReceiveOutPin);
  {作用：把子 Connection 的 Peer 身份请求交给父 Stable。
   使用位置：Stable 初始化一条端点连接时。
   实现方法：闭包仅调用本层的身份解析方法。
   写入时间：2026-11-19 00:36。}
  AConnection.SetPeerResolver(
    function(AId: string; APeerEndpoint: TPeerEndpoint): IPeer
    begin
      Result := ResolvePeer(AId, APeerEndpoint);
    end);
  {作用：把连接状态事件交给 Stable 的线程安全队列。
   使用位置：Stable 初始化一个新的 Connection 时。
   实现方法：只入队值快照，业务回调留在通讯线程。
   写入时间：2026-11-18 21:43。}
  AConnection.SetStatusHandler(
    procedure(AStatus: TStableConnectionStatus)
    begin
      QueueConnectionStatus(AStatus);
    end);
  {作用：把可靠交付通知交给 Stable 的线程安全队列。
   使用位置：Stable 初始化一个新的 Connection 时。
   实现方法：保留完整业务对象的接口引用，通讯线程再通知业务层。
   写入时间：2026-11-18 21:43。}
  AConnection.SetDeliveryHandler(
    procedure(AData: ICommData)
    begin
      QueueConnectionDelivery(AData);
    end);
  AConnection.SetSendFailureHandler(QueueSendFailure);
  AConnection.SetTraceHandlers(QueueConnectionTrace, FOnTraceTag,
    QueueConnectionDataSent);
  AKey := EndpointKey(AEndpoint);
  APathKey := PathKey(AEndpoint, AId);
  AStarted := Default(THandshakeStart);
  AStarted.Attempt.Endpoint := AEndpoint;
  AStarted.Attempt.SocketId := AId;
  AStarted.Attempt.Generation := AConnection.InboundId;
  AStarted.AtMilliseconds := FClock();
  // 保留锁：端点查重、接口列表加入和握手期限登记必须一致，避免并发创建重复连接；构造和接线在锁外。
  FConnections.Lock;
  try
    if FConnectionsByEndpoint.TryGetValue(AKey, Result) then
    begin
      if (ALocalSocketId <> 0) and (Result.LocalSocketId <> AId) then
        Result := nil;
    end
    else if (TInterlocked.CompareExchange(FClosing, 0, 0) = 0) and SocketAllowed(AId) and
      ((ALocalSocketId <> 0) or (AId = SelectSocketLocked(AEndpoint, AWan))) then
    begin
      FConnections.Add(AConnection);
      FConnectionsByEndpoint.Add(AKey, AConnection);
      FConnectionsByPath.Add(APathKey, AConnection);
      Inc(FNextAttempt);
      AStarted.Attempt.Id := FNextAttempt;
      FHandshakeStarted.AddOrSetValue(APathKey, AStarted);
      Result := AConnection;
    end;
  finally
    FConnections.Unlock;
  end;
  if Result <> AConnection then
    AConnection.Close;
end;

{作用：启用 Stable 级统一公平发送调度器。
 使用位置：统一 Pin 接线和握手配置完成后。
 实现方法：创建唯一调度线程，由其先跨 Peer 填充分片队列，再驱动各 Connection 发送。
 写入时间：2026-11-19 12:00。}
procedure TStableTransport.ActivateConnectionPath;
begin
  if (FLocalId = '') or (FSendOutPin = nil) or (FReceiveOutPin = nil) then
    raise EInvalidOpException.Create('Stable connection path is not configured');
  FNetworkInbound.Lock;
  try
    FNetworkInputOpen := True;
  finally
    FNetworkInbound.Unlock;
  end;
  FConnectionPathActive := True;
  FLastHelloAt := GetTickCount64 - HELLO_INTERVAL_MS;
  if FSendThread = nil then
  begin
    FCloseDone.ResetEvent;
    FClosePending.Clear;
    FCloseExpiry.Clear;
    FRecentCloses.Clear;
    TInterlocked.Exchange(FClosing, DISCONNECT_IDLE);
    TInterlocked.Exchange(FSendStopRequested, SEND_STOP_NOT_REQUESTED);
    FSendThread := TThread.CreateAnonymousThread(
      {作用：运行统一发送循环。
       使用位置：启用连接发送路径时。
       实现方法：在线程内调用 SendLoop，整轮空闲才等待。
       写入时间：2026-11-20 17:46（本次补注，原始时间未考证）。}
      procedure
      begin
        SendLoop;
      end);
    FSendThread.FreeOnTerminate := False;
    FSendThread.Start;
  end;
end;

{作用：进入只处理关闭报文的阶段。使用位置：正常退出，网络仍然可用时。
 实现方法：通知唯一调度线程接管关闭流程。写入时间：2026-12-31 00:22。}
procedure TStableTransport.BeginDisconnect;
begin
  if Assigned(FSendThread) and (TInterlocked.CompareExchange(FClosing, DISCONNECT_PENDING, DISCONNECT_IDLE) = DISCONNECT_IDLE) then
    FSendWake.SetEvent;
end;

{作用：限制退出等待时间。使用位置：通讯 Worker 正常退出。
 实现方法：所有路径共享完成事件，收发由独立调度线程继续推进。写入时间：2026-12-31 00:22。}
function TStableTransport.WaitForDisconnect: Boolean;
begin
  Result := not Assigned(FSendThread) or (FCloseDone.WaitFor(DISCONNECT_WAIT_MS) = wrSignaled);
end;

{作用：投递连接级关闭控制包。使用位置：首次发送、重发及确认。
 实现方法：复用握手的封装路径和 UDP 队列，隔离单个路径的投递异常。写入时间：2026-12-31 00:22。}
procedure TStableTransport.SendClosePacket(const APath: TClosePath; const ARequest: ICommData);
var
  AData: ICommData;
  AContext: TCommContext;
  AHeader: TConnectionHeader;
begin
  try
    AData := FPool.Acquire;
    AHeader.Version := ProtocolVersion;
    AHeader.Kind := ConnectionClosePacket;
    AData.Endpoint := APath.Endpoint;
    if Assigned(ARequest) then
    begin
      // 按实际入站路径回复，路由被摘除后重复 CLOSE 仍能回到原中继或已验证直连源。
      AHeader.Kind := ConnectionCloseAckPacket;
      AData.Endpoint := ARequest.Endpoint;
      AContext := Default(TCommContext);
      AContext.BeforeConnection := True;
      if ARequest.Context.ViaRelay then
      begin
        AContext.RelaySource := ARequest.Context.RelaySource;
        AContext.RelayServer := ARequest.Context.RelayServer;
      end;
      AData.Context := AContext;
    end;
    AHeader.Target := APath.RemoteId;
    AData.PushHeader(APath.LocalId, SizeOf(UInt64));
    AData.SetConnectionHeader(AHeader, SizeOf(AHeader));
    AData.LocalSocketId := APath.SocketId;
    FSendOutPin.Send(AData);
  except
    on AError: Exception do
      QueueConnectionTrace(FLocalId, 'connection.close_send_failed ' + AError.Message);
  end;
end;

{作用：清理已确认关闭的代次。使用位置：正常调度轮次。
 实现方法：按到期顺序移除，仅保留短期重发确认所需的路径信息。写入时间：2026-12-31 00:22。}
procedure TStableTransport.ExpireCloses;
begin
  while (FCloseExpiry.Count > 0) and (FCloseExpiry.Peek.Key <= GetTickCount64) do
    FRecentCloses.Remove(FCloseExpiry.Dequeue.Value);
end;

{作用：验证请求或确认。使用位置：稳定层入站分派，早于创建新连接。
 实现方法：按双向代次、来源、本地端口和中继标志匹配，重复请求只重发确认。写入时间：2026-12-31 00:22。}
procedure TStableTransport.AcceptClose(const AData: ICommData; const ABytes: TBytes;
  AOffset, ACount: Integer);
var
  AHeader: TConnectionHeader;
  ARemoteId: UInt64;
  AConnection: IStableConnection;
  APath: TClosePath;
  ADuplicate: Boolean;
begin
  if ACount <> SizeOf(AHeader) + SizeOf(ARemoteId) then
    Exit;
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  Move(ABytes[AOffset + SizeOf(AHeader)], ARemoteId, SizeOf(ARemoteId));
  if (AHeader.Version <> ProtocolVersion) or (AHeader.Target = 0) or (ARemoteId = 0) then
    Exit;
  ADuplicate := False;
  if AHeader.Kind = ConnectionCloseAckPacket then
  begin
    if not FClosePending.TryGetValue(AHeader.Target, APath) then
      Exit;
  end
  else
  begin
    ADuplicate := FRecentCloses.TryGetValue(AHeader.Target, APath);
    if not ADuplicate then
    begin
      AConnection := FindReceiveConnection(AData);
      if not Assigned(AConnection) or not AConnection.ReadClosePath(APath) then
        Exit;
    end;
  end;
  if (APath.LocalId <> AHeader.Target) or (APath.RemoteId <> ARemoteId) or
    (APath.SocketId <> Max(PRIMARY_SOCKET_ID, AData.LocalSocketId)) then
    Exit;
  if not (((APath.ViaRelay = AData.Context.ViaRelay) and
    (APath.Endpoint.IP = AData.Endpoint.IP) and (APath.Endpoint.Port = AData.Endpoint.Port)) or
    (not AData.Context.ViaRelay and (APath.VerifiedSource.Port <> 0) and
    (APath.VerifiedSource.IP = AData.Endpoint.IP) and (APath.VerifiedSource.Port = AData.Endpoint.Port))) then
    Exit;
  if AHeader.Kind = ConnectionCloseAckPacket then
  begin
    FClosePending.Remove(AHeader.Target);
    Exit;
  end;
  SendClosePacket(APath, AData);
  if not ADuplicate and AConnection.CloseEpoch(AHeader.Target, ARemoteId) then
  begin
    FRecentCloses.Add(AHeader.Target, APath);
    FCloseExpiry.Enqueue(TPair<UInt64, UInt64>.Create(GetTickCount64 + CLOSE_HISTORY_MS, AHeader.Target));
  end;
end;

{作用：集中完成正常退出握手。使用位置：Stable 发送调度线程最后一轮。
 实现方法：快照锁外提交，持续消费关闭包，所有连接共用一次重试和一个期限。写入时间：2026-12-31 00:22。}
procedure TStableTransport.DrainConnections;
var
  AConnections: TList<IStableConnection>;
  AConnection: IStableConnection;
  APath: TClosePath;
  AStart, AElapsed: UInt64;
  ARetried: Boolean;
begin
  AStart := GetTickCount64;
  AConnections := CollectSendConnections;
  try
    for AConnection in AConnections do
      if AConnection.ReadClosePath(APath) then
      begin
        FClosePending.AddOrSetValue(APath.LocalId, APath);
        SendClosePacket(APath);
      end;
  finally
    AConnections.Free;
  end;
  ARetried := False;
  while (FClosePending.Count > 0) and
    (TInterlocked.CompareExchange(FSendStopRequested, 0, 0) = SEND_STOP_NOT_REQUESTED) do
  begin
    AElapsed := GetTickCount64 - AStart;
    if AElapsed >= DISCONNECT_WAIT_MS then
      Break;
    if not ARetried and (AElapsed >= DISCONNECT_RETRY_MS) then
    begin
      ARetried := True;
      for APath in FClosePending.Values do
        SendClosePacket(APath);
    end;
    if not PumpNetworkInput then
      FSendWake.WaitFor(SEND_IDLE_WAIT_MS);
  end;
end;

{作用：公平驱动 Stable 的两阶段发送。
 使用位置：Connection 路径启用后。
 实现方法：轮询 UDP 入站、维护连接、分派完整业务块后再准备分片及发送，整轮无进展才等待。
 写入时间：2026-11-19 12:00。}
procedure TStableTransport.SendLoop;
var
  AConnections: TList<IStableConnection>;
  AExceptionWait: TEvent;
  ATimer: THandle;
  AProgress: Boolean;
  AWait: Cardinal;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, AInputDone, ADispatchDone, AStageDone: Int64;
  ACatchupDone, ASendDone, AEnd: Int64;
  APoolCount: Integer;
{$ENDIF}
begin
  // 独立事件不会被正常发送通知唤醒，持续异常时仍能让出 CPU。
  AExceptionWait := TEvent.Create(nil, False, False, '');
  ATimer := 0;
  try
    ATimer := CreateWaitableTimerEx(nil, nil, HIGH_RESOLUTION_TIMER_FLAG,
      TIMER_MODIFY_STATE_ACCESS or SYNCHRONIZE);
    while TInterlocked.CompareExchange(FSendStopRequested, SEND_STOP_NOT_REQUESTED, SEND_STOP_NOT_REQUESTED) = SEND_STOP_NOT_REQUESTED do
    begin
      try
{$IFDEF STABLE_LOOPBACK_TRACE}
        APoolCount := ReadRetainedPoolCount;
        AStart := TStopwatch.GetTimeStamp;
{$ENDIF}
        if TInterlocked.CompareExchange(FClosing, 0, 0) <> 0 then
        begin
          try
            DrainConnections;
          except
            on AError: Exception do
              QueueConnectionTrace(FLocalId, 'connection.close_failed ' + AError.Message);
          end;
          TInterlocked.Exchange(FClosing, DISCONNECT_DONE);
          FCloseDone.SetEvent;
          Break;
        end;
        ExpireCloses;
        AProgress := PumpNetworkInput;
{$IFDEF STABLE_LOOPBACK_TRACE}
        AInputDone := TStopwatch.GetTimeStamp;
{$ENDIF}
        if PumpActiveConnections then
          AProgress := True;
        if DispatchPendingBusiness(PENDING_BUSINESS_PUMP_BATCH_LIMIT) then
          AProgress := True;
{$IFDEF STABLE_LOOPBACK_TRACE}
        ADispatchDone := TStopwatch.GetTimeStamp;
{$ENDIF}
        AConnections := CollectSendConnections;
        try
          if StageSendConnections(AConnections) then
            AProgress := True;
{$IFDEF STABLE_LOOPBACK_TRACE}
          AStageDone := TStopwatch.GetTimeStamp;
{$ENDIF}
          // 分片准备期间新到的 ACK 先进入 Connection，随后发送轮次才检查恢复期限。
          if PumpNetworkInput then
            AProgress := True;
{$IFDEF STABLE_LOOPBACK_TRACE}
          ACatchupDone := TStopwatch.GetTimeStamp;
{$ENDIF}
          if PumpSendConnections(AConnections) then
            AProgress := True;
          AWait := GetSendWaitTime(AConnections, AProgress);
        finally
          AConnections.Free;
        end;
{$IFDEF STABLE_LOOPBACK_TRACE}
        ASendDone := TStopwatch.GetTimeStamp;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
        AEnd := TStopwatch.GetTimeStamp;
        if Assigned(FOnTrace) and (AEnd - AStart >= TStopwatch.Frequency div 500) then
          QueueConnectionTrace(FLocalId, Format(
            'sender-slow-turn start_qpc=%d input_end_qpc=%d dispatch_end_qpc=%d stage_end_qpc=%d catchup_end_qpc=%d send_end_qpc=%d end_qpc=%d pool_count_start=%d pool_count_end=%d',
            [AStart, AInputDone, ADispatchDone, AStageDone, ACatchupDone, ASendDone, AEnd, APoolCount, ReadRetainedPoolCount]));
{$ENDIF}
        if not AProgress then
          WaitForSendWork(AWait, ATimer);
      except
        AExceptionWait.WaitFor(SEND_EXCEPTION_WAIT_MS);
      end;
    end;
  finally
    if ATimer <> 0 then
      CloseHandle(ATimer);
    AExceptionWait.Free;
  end;
end;

{作用：停止并等待 Stable 级发送调度线程。
 使用位置：关闭 Connection 路径之前。
 实现方法：设置停止标记、唤醒等待并等待线程退出。
 写入时间：2026-11-19 12:00。}
procedure TStableTransport.StopSendLoop;
begin
  if FSendThread = nil then
    Exit;
  TInterlocked.Exchange(FSendStopRequested, SEND_STOP_REQUESTED);
  FSendWake.SetEvent;
  // 必须同步：确认发送线程退出后才能关闭 Connection 并释放它仍可能使用的队列。
  FSendThread.WaitFor;
  FreeAndNil(FSendThread);
end;

{作用：读取端点当前握手的归属。使用位置：关闭、超时及旧结果校验。
 实现方法：在连接索引锁内复制不可变标识。写入时间：2026-12-31 20:07。}
function TStableTransport.CurrentAttempt(const AEndpoint: TPeerEndpoint;
  out AAttempt: TPathAttempt): Boolean;
var
  AConnection: IStableConnection;
  AStart: THandshakeStart;
begin
  AAttempt := Default(TPathAttempt);
  FConnections.Lock;
  try
    Result := FConnectionsByEndpoint.TryGetValue(EndpointKey(AEndpoint), AConnection) and
      FHandshakeStarted.TryGetValue(PathKey(AEndpoint, AConnection.LocalSocketId), AStart);
    if Result then
      AAttempt := AStart.Attempt;
  finally
    FConnections.Unlock;
  end;
end;

{作用：认领当前握手并在直连交给转发时重计期限。使用位置：主动提交及被动收包。
 实现方法：与过期摘除使用同一把锁，重复 HELLO 沿用原期限，锁外发布交接。
 写入时间：2026-12-31 20:07。}
function TStableTransport.BindAttempt(const AConnection: IStableConnection; ARouteId: UInt64;
  out AAttempt: TPathAttempt): Boolean;
var
  AKey: string;
  AStart: THandshakeStart;
  AIndexed: IStableConnection;
  AEvent: TPathEvent;
  ANow: Int64;
begin
  Result := False;
  AAttempt := Default(TPathAttempt);
  if not Assigned(AConnection) then
    Exit;
  AEvent := Default(TPathEvent);
  AKey := PathKey(AConnection.Endpoint, AConnection.LocalSocketId);
  ANow := FClock();
  FConnections.Lock;
  try
    if not FConnectionsByPath.TryGetValue(AKey, AIndexed) or (AIndexed <> AConnection) or
      not FHandshakeStarted.TryGetValue(AKey, AStart) or (AConnection.State = scClosed) then
      Exit;
    if (AStart.Attempt.Generation <> AConnection.InboundId) or
      ((ARouteId <> 0) and (AStart.Attempt.RouteId <> ARouteId) and not AConnection.StableReady) then
    begin
      AEvent.PreviousId := AStart.Attempt.Id;
      Inc(FNextAttempt);
      AStart.Attempt.Id := FNextAttempt;
      AStart.Attempt.Generation := AConnection.InboundId;
      AStart.Attempt.RouteId := ARouteId;
      AStart.AtMilliseconds := ANow;
      FHandshakeStarted[AKey] := AStart;
    end;
    AAttempt := AStart.Attempt;
    Result := AAttempt.RouteId = ARouteId;
  finally
    FConnections.Unlock;
  end;
  if (AEvent.PreviousId <> 0) and Assigned(FOnPathEvent) then
  begin
    AEvent.Kind := pekTransferred;
    AEvent.Attempt := AAttempt;
    FOnPathEvent(AEvent);
  end;
end;

{作用：按实际来路核对握手。使用位置：Stable 将握手交给 Connection 前。
 实现方法：转发 HELLO 先认领，转发建连期间不接受旧直连 ACK 作为完成凭据。
 写入时间：2026-12-31 20:07。}
function TStableTransport.AcceptHandshakePath(const AConnection: IStableConnection;
  const AData: ICommData; AKind: Byte): Boolean;
var
  AAttempt: TPathAttempt;
begin
  Result := True;
  if AConnection.StableReady then
    Exit;
  if AData.Context.ViaRelay and (AData.Context.RelayRouteId <> 0) and (AKind = HelloPacket) then
    Exit(BindAttempt(AConnection, AData.Context.RelayRouteId, AAttempt));
  if not AData.Context.ViaRelay and (AKind in [HelloAckPacket, StableHelloAckPacket]) and
    CurrentAttempt(AData.Endpoint, AAttempt) and (AAttempt.RouteId <> 0) and
    (AAttempt.Generation = AConnection.InboundId) then
    Result := False;
end;

{作用：上报结束的具体握手。使用位置：发送线程摘除或空闲重置。
 实现方法：在连接锁外只交付值记录。写入时间：2026-12-31 20:07。}
procedure TStableTransport.ReportPathEnd(const AAttempt: TPathAttempt; ATimeout: Boolean);
var
  AEvent: TPathEvent;
begin
  if not Assigned(FOnPathEvent) then
    Exit;
  AEvent := Default(TPathEvent);
  AEvent.Attempt := AAttempt;
  if ATimeout then
    AEvent.Kind := pekTimeout
  else
    AEvent.Kind := pekClosed;
  FOnPathEvent(AEvent);
end;

{作用：提交带归属的握手。使用位置：逐 Peer 直连与转发策略。
 实现方法：复用观察套接字，登记成功后发包，无法使用原套接字时明确返回失败。
 写入时间：2026-12-31 20:07。}
function TStableTransport.BeginPath(const AEndpoint, AObserver: TPeerEndpoint; ARouteId: UInt64;
  out AAttempt: TPathAttempt): Boolean;
var
  ASocketId: Cardinal;
  AConnection, AServer: IStableConnection;
begin
  ASocketId := 0;
  if AObserver.Port <> 0 then
  begin
    AServer := FindConnection(AObserver);
    if Assigned(AServer) and AServer.StableReady then
      ASocketId := AServer.LocalSocketId;
  end;
  AConnection := EnsureConnectionForEndpoint(AEndpoint, ASocketId);
  Result := BindAttempt(AConnection, ARouteId, AAttempt);
  if Result and not AConnection.StableReady then
  begin
    BeginProbe(AConnection);
    AConnection.SendHello;
  end;
end;

{作用：为新中继连接沿用观测出口。使用位置：Stack 发布已查到的路径时。
 实现方法：优先固定观察服务器的实际端口。转发初次握手立即提交，后续仍按原节奏重试。
 写入时间：2026-12-29 11:31。}
procedure TStableTransport.AddObservedCandidate(const AEndpoint, AObserver: TPeerEndpoint);
var
  AConnection, AServer: IStableConnection;
  ASocketId: Cardinal;
begin
  ASocketId := 0;
  if AObserver.Port <> 0 then
  begin
    AServer := FindConnection(AObserver);
    if Assigned(AServer) and (AServer.State = scReady) then
      ASocketId := AServer.LocalSocketId;
  end;
  AConnection := EnsureConnectionForEndpoint(AEndpoint, ASocketId);
  AddCandidateEndpoint(AEndpoint);
  if Assigned(AConnection) and (AConnection.State = scHandshaking) then
  begin
    BeginProbe(AConnection);
    AConnection.SendHello;
  end;
end;

{作用：登记需要主动建立连接的候选 UDP 端点。
 使用位置：Stack 读取 ini 候选 Peer 配置后。
 实现方法：校验端点并按 IP/Port 去重，身份仍由 Connection 握手确认。
 写入时间：2026-11-18 21:43。}
procedure TStableTransport.AddCandidateEndpoint(
  const AEndpoint: TPeerEndpoint);
var
  AExisting: TPeerEndpoint;
begin
  if (AEndpoint.IP = '') or (AEndpoint.Port = INVALID_ENDPOINT_PORT) then
    raise EArgumentException.Create('Invalid candidate endpoint');
  TMonitor.Enter(FCandidates);
  try
    for AExisting in FCandidates do
      if (AExisting.IP = AEndpoint.IP) and
        (AExisting.Port = AEndpoint.Port) then
        Exit;
    FCandidates.Add(AEndpoint);
  finally
    TMonitor.Exit(FCandidates);
  end;
end;

{作用：停止 Stable 管理的全部 Connection 发送线程。
 使用位置：Stack 断开 UDP Pin 和释放 UDP 对象前。
 实现方法：列表锁内取强引用快照并清空，锁外逐条关闭并清空待处理事件。
 写入时间：2026-11-18 21:43。}
procedure TStableTransport.ShutdownConnectionPath;
var
  AConnections: TList<IStableConnection>;
  AConnection: IStableConnection;
  AIndex, AStatusCount, ADiagnosticCount, ADeliveryCount: Integer;
  AData: ICommData;
begin
  if FNetworkInbound <> nil then
  begin
    // 与 UDP 监听线程的检查和入队互斥，关闭后已在途的 Pin 调用直接返回。
    FNetworkInbound.Lock;
    try
      FNetworkInputOpen := False;
    finally
      FNetworkInbound.Unlock;
    end;
  end;
  StopSendLoop;
  if FNetworkInbound <> nil then
    FNetworkInbound.Clear;
  AConnections := TList<IStableConnection>.Create;
  try
    // 保留锁：连接列表、端点索引和握手期限的摘除必须一致；关闭子对象在锁外。
    FConnections.Lock;
    try
      for AIndex := 0 to FConnections.Count - 1 do
        AConnections.Add(FConnections[AIndex] as IStableConnection);
      FConnections.Clear;
      FConnectionsByEndpoint.Clear;
      FConnectionsByPath.Clear;
      FDirectConnections.Clear;
      FHandshakeStarted.Clear;
      FConnectionPathActive := False;
    finally
      FConnections.Unlock;
    end;
    for AConnection in AConnections do
      AConnection.Close;
  finally
    AConnections.Free;
  end;
  // 调度线程和应用的业务生产者此时均已停止。
  while FPendingBusiness.Count > 0 do
  begin
    AData := FPendingBusiness[0] as ICommData;
    FPendingBusiness.Delete(0);
    RejectPendingBusiness(AData, sfrTransportStopped);
  end;
  if Assigned(FOnSendFailure) or Assigned(FOnDelivery) then
  begin
    CaptureConnectionEventCounts(AStatusCount, ADiagnosticCount, ADeliveryCount);
    ProcessConnectionDeliveries(ADeliveryCount);
    ProcessConnectionDiagnostics(ADiagnosticCount);
  end;
  // 保留锁：状态/诊断值队列是普通 TQueue，没有内部线程保护；只在所属 Transport 内交接值记录，回调在锁外。
  FStatusLock.Enter;
  try
    FStatusQueue.Clear;
    FDiagnosticQueue.Clear;
  finally
    FStatusLock.Leave;
  end;
  FDeliveryQueue.Clear;
  FContacts.Clear;
  FReadyPaths.Clear;
  FEvents := nil;
end;

{作用：从唯一 PeerList 取得业务目标身份对象。
 使用位置：SessionManager 构造出站业务块时。
 实现方法：按 PeerID 查询全局管理器，不创建未知身份。
 写入时间：2026-11-18 21:43。}
function TStableTransport.GetPeer(const APeerId: string): IPeer;
begin
  Result := FPeerList.Find(APeerId);
end;

{作用：为子 Connection 解析握手声明的 Peer 身份。
 使用位置：Connection 在内部解码 HELLO 后回调父节点时。
 实现方法：取得唯一 IPeer，业务端点由通讯线程选路后提交。
 写入时间：2026-11-19 00:36。}
function TStableTransport.ResolvePeer(const AId: string;
  const AEndpoint: TPeerEndpoint): IPeer;
begin
  Result := FPeerList.Ensure(AId, Default(TPeerEndpoint), False);
end;

{作用：查询 Peer 是否已经完成 Connection 握手。
 使用位置：会话发送资格和用户界面状态判断时。
 实现方法：读取通讯线程处理过的连接状态值快照。
 写入时间：2026-11-18 21:43。}
function TStableTransport.IsOnline(const APeerId: string): Boolean;
var
  AStatus: TStableConnectionStatus;
begin
  Result := FContacts.TryGetValue(APeerId, AStatus) and AStatus.Online;
end;

{作用：读取已提交的目标路径。使用位置：通讯线程调度寻址及业务安全代次。
 实现方法：检查所选状态仍对应索引中的 Connection。写入时间：2026-12-18 22:49。}
function TStableTransport.SelectedPath(const APeerId: string;
  out AStatus: TStableConnectionStatus): TStablePeerPath;
begin
  Result := sppNone;
  if FContacts.TryGetValue(APeerId, AStatus) and AStatus.Online and CurrentStatus(AStatus) then
    Result := ClassifyPath(AStatus);
end;

{作用：读取当前可靠连接的握手路径确认。使用位置：通讯所有者生成联系人显示快照。
 实现方法：核对已处理状态的联系人、端点和当前 Connection 代次。写入时间：2026-12-14 04:09。}
function TStableTransport.ReadReadyPeerPath(const APeerId: string; const AEndpoint: TPeerEndpoint;
  out ADirectConfirmed, AHasConnection: Boolean): Boolean;
var
  AStatus: TStableConnectionStatus;
  AConnection: IStableConnection;
begin
  Result := False;
  ADirectConfirmed := False;
  AHasConnection := False;
  if not FContacts.TryGetValue(APeerId, AStatus) or not AStatus.Online or
    (AStatus.Endpoint.IP <> AEndpoint.IP) or (AStatus.Endpoint.Port <> AEndpoint.Port) then
    Exit;
  AConnection := FindConnection(AEndpoint);
  AHasConnection := Assigned(AConnection) and (AConnection.State <> scClosed) and
    (AConnection.InboundId = AStatus.Generation);
  if not AHasConnection or not AStatus.StableReady or not AConnection.StableReady then
    Exit;
  ADirectConfirmed := AStatus.DirectHandshakeConfirmed;
  Result := True;
end;

{作用：判断普通会话包是否可由连接直接发送。
 使用位置：会话管理器发送普通控制数据前。
 实现方法：核对在线状态和 1200 字节连接报文预算。
 写入时间：2026-11-18 21:43。}
function TStableTransport.CanSendPacket(const APeerId: string;
  APayloadSize: Integer): Boolean;
begin
  Result := IsOnline(APeerId) and (APayloadSize >= 0) and
    (APayloadSize <= CONNECTION_DATAGRAM_BUDGET_BYTES - SizeOf(TConnectionHeader));
end;

{作用：接入 LAN 与 WAN 心跳参数。使用位置：应用组装通讯栈时。
 实现方法：登记发现地址，独立实例保留传入的周期。写入时间：2026-11-28 20:00。}
procedure TStableTransport.ConfigureHeartbeats(AWanSeconds, ALanSeconds: Integer;
  const ADiscoveryIP: string; ADiscoveryPort: Word; AUseSharedSettings: Boolean);
begin
  FUseSharedHeartbeat := AUseSharedSettings;
  FHeartbeatMs[True] := Int64(AWanSeconds) * 1000;
  FHeartbeatMs[False] := Int64(ALanSeconds) * 1000;
  FDiscoveryIP := ADiscoveryIP;
  FDiscoveryPort := ADiscoveryPort;
end;

{作用：发布本轮端口探测候选。使用位置：通讯所有者推进发现端口查找时。
 实现方法：用候选锁与 Stable 调度交接独立数组，保留常规候选。写入时间：2026-12-07 03:48。}
procedure TStableTransport.SetDiscoveryCandidates(const AEndpoints: TArray<TPeerEndpoint>);
begin
  TMonitor.Enter(FCandidates);
  try
    FDiscoveryCandidates := AEndpoints;
  finally
    TMonitor.Exit(FCandidates);
  end;
end;

{作用：更新发现节点的心跳端口。使用位置：发现端点确认或失效时。
 实现方法：原子发布端口，IP 与心跳周期仍取启动配置。写入时间：2026-12-07 03:48。}
procedure TStableTransport.SetDiscoveryPort(APort: Word);
begin
  TInterlocked.Exchange(FDiscoveryPort, APort);
end;

{作用：读取远端端点当前适用的心跳周期。使用位置：连接维护及打洞检测。
 实现方法：Netel 直接读共享配置，独立通讯栈使用各自的启动值。
 写入时间：2026-12-20 20:43。}
function TStableTransport.HeartbeatInterval(const AEndpoint: TPeerEndpoint): Int64;
var
  AWan: Boolean;
begin
  AWan := IsWanHeartbeat(AEndpoint);
  if not FUseSharedHeartbeat then
    Exit(FHeartbeatMs[AWan]);
  if AWan then
    Result := Int64(NetelSettings.WanHeartbeatSeconds) * 1000
  else
    Result := Int64(NetelSettings.LanHeartbeatSeconds) * 1000;
end;

{作用：按远端地址选择心跳周期。使用位置：维护就绪连接时。
 实现方法：发现服务器优先走 WAN 周期，其他连接按 IPv4 来源分类。
 写入时间：2026-11-28 20:00。}
function TStableTransport.IsWanHeartbeat(const AEndpoint: TPeerEndpoint): Boolean;
var
  AParts: TArray<string>;
  AFirst, ASecond: Integer;
begin
  if (AEndpoint.IP = FDiscoveryIP) and (AEndpoint.Port = TInterlocked.CompareExchange(FDiscoveryPort, 0, 0)) then
    Exit(True);
  AParts := AEndpoint.IP.Split(['.']);
  if (Length(AParts) <> 4) or not TryStrToInt(AParts[0], AFirst) or
    not TryStrToInt(AParts[1], ASecond) then
    Exit(False);
  Result := not ((AFirst = 10) or (AFirst = 127) or
    ((AFirst = 172) and (ASecond >= 16) and (ASecond <= 31)) or
    ((AFirst = 192) and (ASecond = 168)) or
    ((AFirst = 169) and (ASecond = 254)) or
    ((AFirst = 100) and (ASecond >= 64) and (ASecond <= 127)));
end;

{作用：设置新 Connection 所需的本机握手身份。
 使用位置：后续栈组装，当前供独立网络交接诊断。
 实现方法：验证 GUID 及网络输出 Pin，保存并同步配置已建对象和以后新建对象。
 写入时间：2026-11-18 17:15。}
procedure TStableTransport.ConfigureConnectionHandshake(
  const ALocalId, ABootId: string);
var
  AConnections: TList<IStableConnection>;
  AConnection: IStableConnection;
begin
  if FSendOutPin = nil then
    raise EArgumentException.Create('Invalid Stable connection output configuration');
  StringToGUID(ALocalId);
  StringToGUID(ABootId);
  FLocalId := ALocalId;
  FBootId := ABootId;
  AConnections := CollectSendConnections;
  try
    for AConnection in AConnections do
      AConnection.Configure(FLocalId, FBootId, FPool, FSendOutPin);
  finally
    AConnections.Free;
  end;
end;
{作用：按来源端点将原始网络报文交给内部 Connection。
 使用位置：后续 UDP 网络侧 Pin，当前供独立诊断。
 实现方法：按端点查找或创建 Connection，不解析报文，直接交其 Receive。
 写入时间：2026-11-18 17:15。}
procedure TStableTransport.AcceptNetworkData(const AData: ICommData;
  AFlushOutput: Boolean);
var
  AConnection: IStableConnection;
  AHeader: TConnectionHeader;
  AHandshake: THandshakeHeader;
  AContext: TCommContext;
  ABytes: TBytes;
  AOffset, ACount: Integer;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, AFound, AReceived, AEnd: Int64;
{$ENDIF}
begin
  if (AData = nil) or (FLocalId = '') or
    (AData.Endpoint.IP = '') or (AData.Endpoint.Port = INVALID_ENDPOINT_PORT) then
    Exit;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart := TStopwatch.GetTimeStamp;
{$ENDIF}
  AData.BorrowPayload(ABytes, AOffset, ACount);
  if (ACount >= SizeOf(AHeader)) and
    (ABytes[AOffset + 1] in [ConnectionClosePacket, ConnectionCloseAckPacket]) then
  begin
    AcceptClose(AData, ABytes, AOffset, ACount);
    Exit;
  end;
  if TInterlocked.CompareExchange(FClosing, 0, 0) <> 0 then
    Exit;
  if (ACount >= SizeOf(AHeader)) and (ABytes[AOffset + 1] = STABLE_PROBE_KIND) then
  begin
    AcceptProbe(AData);
    Exit;
  end;
  if (ACount >= SizeOf(AHeader)) and
    (ABytes[AOffset + 1] = HOLE_PUNCH_CONNECTION_KIND) then
  begin
    Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
    if (AHeader.Version = ProtocolVersion) and (AHeader.Target = 0) and
      Assigned(FReceiveOutPin) and AData.Consume(SizeOf(AHeader)) then
    begin
      AContext := AData.Context;
      AContext.BeforeConnection := True;
      AData.Context := AContext;
      FReceiveOutPin.Receive(AData);
    end;
    Exit;
  end;
  AConnection := FindReceiveConnection(AData);
  if not Assigned(AConnection) then
  begin
    // 未验证来源的早到 Stable 帧不得占用新地址的固定端点槽。
    if (ACount < SizeOf(AHeader)) or (ABytes[AOffset] <> ProtocolVersion) then
      Exit;
    Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
    if AHeader.Kind in [HelloAckPacket, StableHelloAckPacket] then
    begin
      if Assigned(FOnHandshakeReject) and (ACount >= SizeOf(AHeader) + SizeOf(AHandshake)) then
      begin
        Move(ABytes[AOffset + SizeOf(AHeader)], AHandshake, SizeOf(AHandshake));
        QueueConnectionTrace(GUIDToString(AHandshake.PeerId), Format(
          'connection.handshake_rejected stage=dispatch reason=no_active_connection ' +
          'endpoint=%s:%d kind=%d peer=%s remote_id=%s target_id=%s',
          [AData.Endpoint.IP, AData.Endpoint.Port, AHeader.Kind, GUIDToString(AHandshake.PeerId),
           UIntToStr(AHandshake.InboundId), UIntToStr(AHeader.Target)]));
      end;
      Exit;
    end;
    if not (AHeader.Kind in [HelloPacket, StableHelloPacket]) then
      Exit;
    if AHeader.Target <> 0 then
      Exit;
    AConnection := EnsureConnectionForEndpoint(AData.Endpoint, Max(PRIMARY_SOCKET_ID, AData.LocalSocketId));
    if not Assigned(AConnection) then
      Exit;
  end;
  if (ACount >= SizeOf(TConnectionHeader) + SizeOf(THandshakeHeader)) and
    (ABytes[AOffset] = ProtocolVersion) and (ABytes[AOffset + 1] in
    [HelloPacket, StableHelloPacket, HelloAckPacket, StableHelloAckPacket]) and
    not AcceptHandshakePath(AConnection, AData, ABytes[AOffset + 1]) then
    Exit;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AFound := TStopwatch.GetTimeStamp;
{$ENDIF}
  AConnection.Receive(AData);
{$IFDEF STABLE_LOOPBACK_TRACE}
  AReceived := TStopwatch.GetTimeStamp;
{$ENDIF}
  if AFlushOutput then
    AConnection.FlushReliableOutput;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEnd := TStopwatch.GetTimeStamp;
  if Assigned(FOnTrace) and (AEnd - AStart >= TStopwatch.Frequency div 500) then
    QueueConnectionTrace(FLocalId, Format(
      'input-slow-dispatch start_qpc=%d found_qpc=%d received_qpc=%d end_qpc=%d',
      [AStart, AFound, AReceived, AEnd]));
{$ENDIF}
end;

{作用：推进内部 Connection 的握手控制队列。
 使用位置：后续 Stable 发送状态执行者，当前供独立诊断。
 实现方法：锁内取得连接接口快照，锁外逐连接解析并应答控制包。
 写入时间：2026-11-18 17:15。}
procedure TStableTransport.PumpConnectionControls(AMaxPerConnection: Integer);
var
  AConnections: TList<IStableConnection>;
  AIndex: Integer;
begin
  if AMaxPerConnection <= 0 then
    Exit;
  AConnections := TList<IStableConnection>.Create;
  try
    // 保留锁：连接创建/过期摘除可能与快照读取并发；短锁内仅复制接口引用，子对象方法在锁外调用。
    FConnections.Lock;
    try
      for AIndex := 0 to FConnections.Count - 1 do
        AConnections.Add(FConnections[AIndex] as IStableConnection);
    finally
      FConnections.Unlock;
    end;
    for AIndex := 0 to AConnections.Count - 1 do
      AConnections[AIndex].PumpControl(AMaxPerConnection);
  finally
    AConnections.Free;
  end;
end;

{作用：释放超过握手期限的未建立 Connection。
 使用位置：后续 Stable 接收维护，当前供可控时钟诊断。
 实现方法：锁内从列表移除并保留临时引用，锁外关闭清理。
 写入时间：2026-11-18 13:46。}
procedure TStableTransport.ExpireHandshakes(ATimeout: Int64);
type
  TExpiredHandshake = record
    Connection: IStableConnection;
    Started: THandshakeStart;
    TimedOut, Superseded: Boolean;
  end;
var
  AConnections: TList<IStableConnection>;
  AExpired: TList<TExpiredHandshake>;
  AUnanswered: Boolean;
  AEntry: TExpiredHandshake;
  AEndpoint: TPeerEndpoint;
  AIndex, ARemoveIndex: Integer;
  ANow: Int64;
  AStarted: THandshakeStart;
  AState: TStableConnectionState;
  AIndexed: IStableConnection;
  AInboundId: UInt64;
  AConnection: IStableConnection;
  AKey: string;
begin
  if ATimeout < 0 then
    raise EArgumentOutOfRangeException.Create('Handshake timeout must be nonnegative');
  ANow := FClock();
  AConnections := CollectSendConnections;
  try
    AExpired := TList<TExpiredHandshake>.Create;
    try
      for AIndex := AConnections.Count - 1 downto 0 do
      begin
        AConnection := AConnections[AIndex];
        // 调用另一个模块的公开方法前不持本层列表锁。
        AState := AConnection.State;
        // 普通 ACK 可先把 State 置为 scReady，可靠路径仍须在原期限内收到 Stable ACK。
        if (AState = scReady) and not AConnection.StableReady then
          AState := scHandshaking;
        if not (AState in [scClosed, scHandshaking]) then
          Continue;
        AEndpoint := AConnection.Endpoint;
        AKey := PathKey(AEndpoint, AConnection.LocalSocketId);
        AInboundId := AConnection.InboundId;
        AUnanswered := (AState = scHandshaking) and (AConnection.OutboundId = 0) and
          (AConnection.PeerId = '') and (AConnection.PendingBusinessCount = 0);
        // 保留锁：连接列表、端点索引和握手期限的摘除必须一致；关闭子对象在锁外。
        FConnections.Lock;
        try
          if not FConnectionsByPath.TryGetValue(AKey, AIndexed) or
            (AIndexed <> AConnection) then
            Continue;
          if not FHandshakeStarted.TryGetValue(AKey, AStarted) or
            (AConnection.InboundId <> AInboundId) or
            ((AState = scHandshaking) and AConnection.StableReady) then
            Continue;
          if AState = scHandshaking then
          begin
            // 同端点的连接对象跨代保留，新编号从本轮重新计时。
            if AStarted.Attempt.Generation <> AInboundId then
            begin
              Inc(FNextAttempt);
              AStarted.Attempt.Id := FNextAttempt;
              AStarted.Attempt.Generation := AInboundId;
              AStarted.Attempt.RouteId := 0;
              AStarted.AtMilliseconds := ANow;
              FHandshakeStarted[AKey] := AStarted;
              Continue;
            end;
          end;
          // 探测完成时可能已自动启动下一轮空握手。调度线程只摘除未认领的重试。
          AEntry.Superseded := AUnanswered and (FTrialSocketId <> 0) and
            (FTrialSocketId <> AConnection.LocalSocketId) and
            (FTrialEndpoint.Port = AEndpoint.Port) and (FTrialEndpoint.IP = AEndpoint.IP);
          if AEntry.Superseded or (AState = scClosed) or (ANow - AStarted.AtMilliseconds >= ATimeout) then
          begin
            ARemoveIndex := FConnections.IndexOf(AConnection);
            if ARemoveIndex >= 0 then
            begin
              AEntry.Connection := AConnection;
              AEntry.Started := AStarted;
              AEntry.TimedOut := (AState = scHandshaking) and not AEntry.Superseded;
              AExpired.Add(AEntry);
              FConnections.Delete(ARemoveIndex);
              FConnectionsByPath.Remove(AKey);
              FConnectionsByEndpoint.Remove(EndpointKey(AConnection.Endpoint));
              RemoveVerifiedSources(AConnection);
              FHandshakeStarted.Remove(AKey);
            end;
          end;
        finally
          FConnections.Unlock;
        end;
      end;
      for AEntry in AExpired do
      begin
        AConnection := AEntry.Connection;
        AEndpoint := AConnection.Endpoint;
        if AEntry.TimedOut and Assigned(FOnHandshakeReject) then
          QueueConnectionTrace(AConnection.PeerId, Format(
            'connection.handshake_timeout endpoint=%s:%d local_id=%s budget_ms=%d elapsed_ms=%d',
            [AEndpoint.IP, AEndpoint.Port, UIntToStr(AEntry.Started.Attempt.Generation), ATimeout,
             ANow - AEntry.Started.AtMilliseconds]));
        AConnection.Close;
        ReportPathEnd(AEntry.Started.Attempt, AEntry.TimedOut);
        if not AEntry.Superseded and Assigned(FOnConnectionEnded) then
          FOnConnectionEnded(AEndpoint, AEntry.TimedOut);
      end;
    finally
      AExpired.Free;
    end;
  finally
    AConnections.Free;
  end;
end;
{作用：取消该端点的周期建连。使用位置：通讯所有者结束路由尝试。
 实现方法：从已有候选列表删除相同端点。写入时间：2026-11-28 12:00。}
procedure TStableTransport.RemoveCandidateEndpoint(const AEndpoint: TPeerEndpoint);
var
  AIndex: Integer;
begin
  TMonitor.Enter(FCandidates);
  try
    for AIndex := FCandidates.Count - 1 downto 0 do
      if (FCandidates[AIndex].IP = AEndpoint.IP) and
        (FCandidates[AIndex].Port = AEndpoint.Port) then
        FCandidates.Delete(AIndex);
  finally
    TMonitor.Exit(FCandidates);
  end;
end;

{作用：读取当前 Connection 接口数量。
 使用位置：独立诊断和后续状态监测。
 实现方法：在接口列表锁内读取 Count。
 写入时间：2026-11-18 13:46。}
function TStableTransport.ConnectionCount: Integer;
begin
  Result := FConnections.Count;
end;

{作用：暂存来自内侧的完整业务数据块。
 使用位置：内侧 Send 提交完整业务块时。
 实现方法：短锁内追加接口引用，队列从空变为非空时在锁外唤醒调度线程。
 写入时间：2026-11-18 13:46。}
procedure TStableTransport.QueuePendingBusiness(const AData: ICommData);
var
  AShouldWake: Boolean;
begin
  if not Assigned(AData) then
    raise EArgumentNilException.Create('Business data is nil');
  if not AData.RequiresStable then
  begin
    Send(AData);
    Exit;
  end;
  FPendingBusiness.Lock;
  try
    AShouldWake := FPendingBusiness.Count = 0;
    FPendingBusiness.Add(AData);
  finally
    FPendingBusiness.Unlock;
  end;
  if AShouldWake then
    FSendWake.SetEvent;
end;

{作用：读取 Stable 入口待发业务块数量。
 使用位置：独立诊断和后续发送唤醒。
 实现方法：在列表锁内读取 Count。
 写入时间：2026-11-18 13:46。}
function TStableTransport.PendingBusinessCount: Integer;
begin
  Result := FPendingBusiness.Count;
end;

{作用：统计会话从统一 Pin 到 Connection 之间的待发块。
 使用位置：内侧生产者计算本地供料数量时。
 实现方法：在入口列表锁内按原有 PeerID 与业务 ID 计数，不读取报文内容。
 写入时间：2026-11-23 00:17。}
function TStableTransport.PendingIngressForSession(const AId, AChatId: string): Integer;
var
  AIndex: Integer;
  AData: ICommData;
  AContext: TCommContext;
begin
  Result := 0;
  FPendingBusiness.Lock;
  try
    for AIndex := 0 to FPendingBusiness.Count - 1 do
    begin
      AData := FPendingBusiness[AIndex] as ICommData;
      AContext := AData.Context;
      if (AContext.PeerId = AId) and (AContext.ChatId = AChatId) then
        Inc(Result);
    end;
  finally
    FPendingBusiness.Unlock;
  end;
end;

{作用：把 Stable 待发完整业务块交给目标端点的 Connection。
 使用位置：独立 Connection 路径的发送调度轮次。
 实现方法：非阻塞门闩保证单消费者，投递成功后才删除队首；不持锁调用其他对象。
 写入时间：2026-11-18 21:02。}
function TStableTransport.DispatchPendingBusiness(AMaxPackets: Integer): Boolean;
var
  AIndex, ACount: Integer;
  AData: ICommData;
  APeer: IPeer;
  AEndpoint: TPeerEndpoint;
  AConnection: IStableConnection;
  ATicket: ICommSendTicket;
begin
  if not FConnectionPathActive then
    raise EInvalidOpException.Create('Stable connection path is not active');
  Result := False;
  if AMaxPackets <= 0 then
    Exit;
  // 保留非阻塞消费门闩：避免两个调用者同时分派或回调重入，忙时返回，不持临界区调用其它对象。
  if TInterlocked.CompareExchange(FDispatchActive, BUSINESS_DISPATCH_BUSY, BUSINESS_DISPATCH_IDLE) <> BUSINESS_DISPATCH_IDLE then
    Exit;
  try
    ACount := Min(FPendingBusiness.Count, AMaxPackets);
    for AIndex := 1 to ACount do
    begin
      // 先摘除队首，单条失败时继续下一条。
      AData := FPendingBusiness[0] as ICommData;
      FPendingBusiness.Delete(0);     //取出后马上删除，避免后继出错后循环回来它还在队列里面，永远堵死后继的包。pcplayer 2026-12-15
      ATicket := AData.Context.SendTicket;
      if Assigned(ATicket) and ATicket.Cancelled then
      begin
        RejectPendingBusiness(AData, sfrCancelled);
        Result := True;
        Continue;
      end;
      APeer := AData.Peer;
      if not Assigned(APeer) then
        APeer := FPeerList.Find(AData.Context.PeerId);
      if not Assigned(APeer) or (APeer.Id <> AData.Context.PeerId) then
      begin
        RejectPendingBusiness(AData, sfrMissingPeer);
        Result := True;
        Continue;
      end;
      AEndpoint := APeer.Endpoint;
      if (AEndpoint.IP = '') or (AEndpoint.Port = INVALID_ENDPOINT_PORT) then
      begin
        RejectPendingBusiness(AData, sfrMissingEndpoint);
        Result := True;
        Continue;
      end;
      AConnection := EnsureConnectionForEndpoint(AEndpoint);
      if not Assigned(AConnection) then
      begin
        RejectPendingBusiness(AData, sfrConnectionUnavailable);
        Result := True;
        Continue;
      end;
      
      if AConnection.State = scHandshaking then
      begin
        BeginProbe(AConnection);
        AConnection.SendHello;
      end;
      try
        AConnection.QueueBusiness(AData);
      except
        RejectPendingBusiness(AData, sfrAdmissionRejected);
      end;

      Result := True;
      AData := nil;
    end;
  finally
    TInterlocked.Exchange(FDispatchActive, BUSINESS_DISPATCH_IDLE);
  end;
end;
{作用：检查 Connection 可靠完整块的发送资格。
 使用位置：会话层入队前。
 实现方法：根据已处理的连接状态与消息长度上限判断。
 写入时间：2026-11-19 00:40。}
function TStableTransport.CanQueue(const AId: string; ACount: Integer): Boolean;
var
  AStatus: TStableConnectionStatus;
begin
  Result := FContacts.TryGetValue(AId, AStatus) and AStatus.Online and
    AStatus.StableReady and (ACount > 0) and (ACount <= StableMaxMessage);
end;

{作用：检查会话通道的发送资格。
 使用位置：SessionManager 准备提交可靠块时。
 实现方法：只计会话暂存、统一入口和 Connection 未提交的本地业务块。
 写入时间：2026-11-19 00:40。}
function TStableTransport.CanQueueChannel(const AId: string; AChannelId: UInt64;
  ACount, APending: Integer; const AChatId: string): Boolean;
var
  ABuffered: Integer;
  APeer: IPeer;
  AConnection: IStableConnection;
begin
  Result := False;
  if not CanQueue(AId, ACount) or (APending < 0) or
    (APending >= SESSION_SUPPLY_TARGET) or (AChannelId > StableMaxNumber) then
    Exit;
  if AChatId = '' then
    Exit(True);
  // 先统计入口，再统计 Connection，入队交接期间允许短暂多计，避免遗漏。
  ABuffered := APending + PendingIngressForSession(AId, AChatId);
  if ABuffered >= SESSION_SUPPLY_TARGET then
    Exit;
  APeer := GetPeer(AId);
  if not Assigned(APeer) then
    Exit;
  AConnection := FindConnection(APeer.Endpoint);
  Result := Assigned(AConnection) and
    (AConnection.PendingSessionBusinessCount(AChannelId) < SESSION_SUPPLY_TARGET - ABuffered);
end;

{作用：把内侧完整业务块交给目标 Connection。
 使用位置：SessionManager 通过 Stable 唯一发送 PIN 提交时。
 实现方法：实时数据直接交给现有连接，其他业务沿用调度队列。
 写入时间：2026-11-19 00:40。}
procedure TStableTransport.Send(const AData: ICommData);
var
  AHeader: TConnectionHeader;
  AConnection: IStableConnection;
  APeer: IPeer;
  AContext: TCommContext;
begin
  if not FConnectionPathActive then
    raise EInvalidOpException.Create('Stable connection path is not active');
  if TInterlocked.CompareExchange(FClosing, 0, 0) <> 0 then
  begin
    AData.DeliveryAccepted := False;
    Exit;
  end;
  if AData.Context.BeforeConnection and not AData.RequiresStable then
  begin
    AHeader.Version := ProtocolVersion;
    if AData.LocalSocketId = 0 then
      AData.LocalSocketId := SocketForPath(AData.Context.RelayServer, AData.Endpoint);
    AHeader.Kind := HOLE_PUNCH_CONNECTION_KIND;
    AHeader.Target := 0;
    AData.SetConnectionHeader(AHeader, SizeOf(AHeader));
    FSendOutPin.Send(AData);
    Exit;
  end;
  if not AData.RequiresStable then
  begin
    // 实时包只使用已建立的连接。SendPacket 再按共享快照核对连接代次和身份。
    AData.DeliveryAccepted := False;
    AContext := AData.Context;
    APeer := AData.Peer;
    if not Assigned(APeer) then
      APeer := GetPeer(AContext.PeerId);
    if Assigned(APeer) and (APeer.Id = AContext.PeerId) then
    begin
      AConnection := FindConnection(APeer.Endpoint);
      if Assigned(AConnection) then
      begin
        AContext.RealtimeDatagram := True;
        AData.Context := AContext;
        AConnection.SendPacket(AData);
      end;
    end;
    Exit;
  end;
  QueuePendingBusiness(AData);

end;

{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
{作用：转交 UDP DATA 边界和发送耗时诊断。
 使用位置：UDP 接收与发送跟踪回调。
 实现方法：通过现有诊断队列交给通讯线程。
 写入时间：2026-11-22 16:46。}
procedure TStableTransport.TraceUdpData(const ALine: string);
begin
  if Assigned(FOnTrace) then
    QueueConnectionTrace(FLocalId, ALine);
end;
{$IFEND}

{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
{作用：保存入站报文的诊断快照。
 使用位置：UDP 交接及 Stable 出队处。
 实现方法：只采时间和复制有效载荷，协议处理后再交诊断线程。
 写入时间：2026-11-22 19:40。}
function TStableTransport.CaptureInboundTrace(const AData: ICommData; const AStage: string;
  out ATrace: TConnectionDiagnostic): Boolean;
begin
  Result := Assigned(FOnTrace);
  if not Result then
    Exit;
  ATrace.Kind := cdInboundTrace;
  ATrace.PeerId := FLocalId;
  ATrace.Detail := AStage;
  ATrace.CaptureTick := GetTickCount64;
  ATrace.CaptureQpc := TStopwatch.GetTimeStamp;
  ATrace.FrameBytes := AData.CopyPayload;
end;

{作用：合并提交入站诊断记录。
 使用位置：UDP 报文已交接或 Stable 入站批次已处理后。
 实现方法：只在状态队列锁内追加快照，解析及格式化在消费线程。
 写入时间：2026-11-22 19:40。}
procedure TStableTransport.QueueInboundTraces(const ATraces: array of TConnectionDiagnostic);
var
  ATrace: TConnectionDiagnostic;
begin
  if Length(ATraces) = 0 then
    Exit;
  FStatusLock.Enter;
  try
    for ATrace in ATraces do
      FDiagnosticQueue.Enqueue(ATrace);
  finally
    FStatusLock.Leave;
  end;
end;

{作用：在诊断消费线程解析并记录已捕获的报文。
 使用位置：诊断消费线程处理入站记录时。
 实现方法：使用生产处的时间戳，解析 DATA 包号或 ACK 覆盖范围。
 写入时间：2026-11-22 16:12。}
procedure TStableTransport.RenderInboundTrace(const ATrace: TConnectionDiagnostic);
var
  ABytes: TBytes;
  AHeader: TConnectionHeader;
  AAck: TStableAckHeader;
  ADataHeader: TStableDataHeader;
  ARange: TStablePacketRange;
  AIndex: Integer;
  ARanges: string;
begin
  if not Assigned(FOnTrace) then
    Exit;
  ABytes := ATrace.FrameBytes;
  if Length(ABytes) <= SizeOf(AHeader) then
    Exit;
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Version <> ProtocolVersion) or (AHeader.Kind <> StablePacket) then
    Exit;
  if (ABytes[SizeOf(AHeader)] = StableDataFrame) and
    (Length(ABytes) >= SizeOf(AHeader) + SizeOf(ADataHeader)) then
  begin
    Move(ABytes[SizeOf(AHeader)], ADataHeader, SizeOf(ADataHeader));
    FOnTrace(ATrace.PeerId, Format(
      'data-boundary stage=%s generation=%s packet=%d qpc=%d',
      [ATrace.Detail, IntToHex(AHeader.Target, 16), ADataHeader.PacketNo, ATrace.CaptureQpc]));
    Exit;
  end;
  if ABytes[SizeOf(AHeader)] <> StableAckFrame then
    Exit;
  ABytes := Copy(ABytes, SizeOf(AHeader), Length(ABytes) - SizeOf(AHeader));
  if not TryReadStableAck(ABytes, AAck) then
    Exit;
  ARanges := '-';
  for AIndex := 0 to AAck.RangeCount - 1 do
  begin
    ARange := GetStableAckRange(ABytes, AIndex);
    if AIndex = 0 then
      ARanges := ''
    else
      ARanges := ARanges + ',';
    ARanges := ARanges + Format('%d-%d', [ARange.First, ARange.Last]);
  end;
  FOnTrace(ATrace.PeerId, Format(
    'ack-inbound stage=%s tick=%d qpc=%d generation=%s ack_fp=%s through=%d ranges=%s',
    [ATrace.Detail, ATrace.CaptureTick, ATrace.CaptureQpc, IntToHex(AHeader.Target, 16),
     IntToHex(StableAckFingerprint(ABytes), 16), AAck.AckThrough, ARanges]));
end;
{$IFEND}

{作用：接收外侧模块通过 Pin 交来的网络数据报。
 使用位置：UDP 监听线程通过接收输出 Pin 调用时。
 实现方法：DataPacket 直接交已有连接，其余报文入队并唤醒调度线程。
 写入时间：2026-11-19 00:40。}
procedure TStableTransport.Receive(const AData: ICommData);
var
  AShouldWake: Boolean;
  ABytes: TBytes;
  AOffset, ACount: Integer;
  AConnection: IStableConnection;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
  ATrace: TConnectionDiagnostic;
  ATraceReady: Boolean;
{$IFEND}
begin
  if AData = nil then
    Exit;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
  ATraceReady := CaptureInboundTrace(AData, 'udp-handoff', ATrace);
{$IFEND}
  // 已建连接的 DataPacket 在当前调用内分派，禁止等待调度线程。
  AData.BorrowPayload(ABytes, AOffset, ACount);
  case TInterlocked.CompareExchange(FClosing, 0, 0) of
    DISCONNECT_PENDING:
      if (ACount < SizeOf(TConnectionHeader)) or
        not (ABytes[AOffset + 1] in [ConnectionClosePacket, ConnectionCloseAckPacket]) then
        Exit;
    DISCONNECT_DONE: Exit;
  end;
  if (ACount >= SizeOf(TConnectionHeader)) and (ABytes[AOffset + 1] = DataPacket) then
  begin
    if (ABytes[AOffset] <> ProtocolVersion) or (ACount > CONNECTION_DATAGRAM_BUDGET_BYTES) then
      Exit;
    FNetworkInbound.Lock;
    try
      if not FNetworkInputOpen then
        Exit;
    finally
      FNetworkInbound.Unlock;
    end;
    AConnection := FindReceiveConnection(AData);
    if Assigned(AConnection) then
      AConnection.Receive(AData);
    Exit;
  end;
  AShouldWake := False;
  FNetworkInbound.Lock;
  try
    if FNetworkInputOpen then
    begin
      AShouldWake := FNetworkInbound.Count = 0;
      FNetworkInbound.Add(AData);
    end;
  finally
    FNetworkInbound.Unlock;
  end;
  if AShouldWake then
    FSendWake.SetEvent;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
  if ATraceReady then
    QueueInboundTraces([ATrace]);
{$IFEND}
end;

{作用：消费本轮 Stable 网络入站缓冲区中的数据报。
 使用位置：Stable 内部线程每轮调度开始时。
 实现方法：独占删除队首，按批取出接口引用，在列表锁外分派给 Connection。
 写入时间：2026-11-22 06:53。}
function TStableTransport.PumpNetworkInput: Boolean;
var
  AData: ICommData;
  ACount, ATurn: Integer;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, ADequeued, ATraced, AEnd: Int64;
  ACyclesStart, ACyclesEnd: UInt64;
  AHasCycles: Boolean;
  APoolCount: Integer;
{$IFDEF STABLE_PACKET_TRACE}
  ATraces: array[0..NETWORK_RECEIVE_BATCH_LIMIT - 1] of TConnectionDiagnostic;
  ATraceCount: Integer;
{$ENDIF}
{$ENDIF}
begin
  ACount := Min(FNetworkInbound.Count, NETWORK_RECEIVE_BATCH_LIMIT);
  Result := ACount > 0;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
  ATraceCount := 0;
  try
{$IFEND}
  for ATurn := 1 to ACount do
  begin
{$IFDEF STABLE_LOOPBACK_TRACE}
    APoolCount := ReadRetainedPoolCount;
    AHasCycles := QueryThreadCycleTime(GetCurrentThread, ACyclesStart);
    AStart := TStopwatch.GetTimeStamp;
{$ENDIF}
    AData := FNetworkInbound[0] as ICommData;
    FNetworkInbound.Delete(0);
{$IFDEF STABLE_LOOPBACK_TRACE}
    ADequeued := TStopwatch.GetTimeStamp;
{$IFDEF STABLE_PACKET_TRACE}
    if CaptureInboundTrace(AData, 'stable-dequeue', ATraces[ATraceCount]) then
      Inc(ATraceCount);
    ATraced := TStopwatch.GetTimeStamp;
{$ELSE}
    ATraced := ADequeued;
{$ENDIF}
{$ENDIF}
    AcceptNetworkData(AData, True);
{$IFDEF STABLE_LOOPBACK_TRACE}
    AEnd := TStopwatch.GetTimeStamp;
    if Assigned(FOnTrace) and (AEnd - AStart >= TStopwatch.Frequency div 500) then
    begin
      AHasCycles := AHasCycles and QueryThreadCycleTime(GetCurrentThread, ACyclesEnd);
      if not AHasCycles then
      begin
        ACyclesStart := 0;
        ACyclesEnd := 0;
      end;
      QueueConnectionTrace(FLocalId, Format(
        'input-slow-item start_qpc=%d dequeue_end_qpc=%d trace_end_qpc=%d end_qpc=%d cycles_valid=%d cycles=%d batch_item=%d batch_count=%d pool_count_start=%d pool_count_end=%d',
        [AStart, ADequeued, ATraced, AEnd, Ord(AHasCycles), ACyclesEnd - ACyclesStart, ATurn, ACount, APoolCount, ReadRetainedPoolCount]));
    end;
{$ENDIF}
  end;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
  finally
    QueueInboundTraces(Slice(ATraces, ATraceCount));
  end;
{$IFEND}
end;

{作用：处理交给内侧通讯线程的连接通知。
 使用位置：会话管理器通讯线程调用 IConnections.Pump 时。
 实现方法：转发状态、诊断和出站交付确认。
 写入时间：2026-11-19 00:40。}
procedure TStableTransport.Pump;
begin
  ProcessConnectionEvents;
end;

{作用：汇总各 Connection 的可靠传输指标。
 使用位置：通讯线程给界面提供 IStableStats 快照时。
 实现方法：复制接口列表后逐连接读取各自可靠引擎的统计。
 写入时间：2026-11-19 00:40。}
function TStableTransport.Snapshot: TArray<TStableStats>;
var
  AConnections: TList<IStableConnection>;
  AIndex: Integer;
begin
  AConnections := TList<IStableConnection>.Create;
  try
    // 保留锁：连接创建/过期摘除可能与快照读取并发；短锁内仅复制接口引用，子对象方法在锁外调用。
    FConnections.Lock;
    try
      for AIndex := 0 to FConnections.Count - 1 do
        AConnections.Add(FConnections[AIndex] as IStableConnection);
    finally
      FConnections.Unlock;
    end;
    SetLength(Result, AConnections.Count);
    for AIndex := 0 to AConnections.Count - 1 do
      Result[AIndex] := AConnections[AIndex].GetStats;
  finally
    AConnections.Free;
  end;
end;

{作用：计算内侧通讯线程下一轮轮询前的等待上限。
 使用位置：通讯线程处理完本轮会话任务后。
 实现方法：有待处理连接通知时立即继续，否则按调用方上限和轮询间隔取较小值。
 写入时间：2026-11-19 00:40。}
function TStableTransport.WaitTime(AMaximum: Cardinal): Cardinal;
var
  AStatusCount, ADiagnosticCount, ADeliveryCount: Integer;
begin
  if AMaximum = 0 then
    Exit(0);

  CaptureConnectionEventCounts(AStatusCount, ADiagnosticCount, ADeliveryCount);
  if (AStatusCount > 0) or (ADiagnosticCount > 0) or (ADeliveryCount > 0) then
    Exit(0);

  Result := AMaximum;
  if Result > INNER_POLL_WAIT_LIMIT_MS then
    Result := INNER_POLL_WAIT_LIMIT_MS;
end;

{作用：取得当前连接强引用快照。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
function TStableTransport.CollectSendConnections: TList<IStableConnection>;
var
  AIndex: Integer;
begin
  Result := TList<IStableConnection>.Create;
  try
    // 保留锁：连接创建/过期摘除可能与快照读取并发；短锁内仅复制接口引用，子对象方法在锁外调用。
    FConnections.Lock;
    try
      for AIndex := 0 to FConnections.Count - 1 do
        Result.Add(FConnections[AIndex] as IStableConnection);
    finally
      FConnections.Unlock;
    end;
  except
    Result.Free;
    raise;
  end;
end;

{作用：轮转准备各连接的分片。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
function TStableTransport.StageSendConnections(AConnections: TList<IStableConnection>): Boolean;
const
  PENDING_FRAGMENT_TARGET = 8;
var
  AIndex, AOffset: Integer;
begin
  Result := False;
  if AConnections.Count = 0 then
    Exit;

  // 每轮只扫一遍，让发送阶段及时处理已准备的分片及协议任务。
  for AOffset := 0 to AConnections.Count - 1 do
  begin
    AIndex := (FSendCursor + AOffset) mod AConnections.Count;
    if AConnections[AIndex].StageNextFragment(PENDING_FRAGMENT_TARGET) then
      Result := True;
  end;
  FSendCursor := (FSendCursor + 1) mod AConnections.Count;
end;

{作用：轮转推进各连接的发送任务。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
function TStableTransport.PumpSendConnections(AConnections: TList<IStableConnection>): Boolean;
var
  AIndex, AOffset: Integer;
  ASentAny: Boolean;
begin
  ASentAny := False;
  for AOffset := 0 to AConnections.Count - 1 do
  begin
    AIndex := (FSendCursor + AOffset) mod AConnections.Count;
    if AConnections[AIndex].PumpSender then
      ASentAny := True;
  end;
  Result := ASentAny;
end;

{作用：按整轮实际进展决定是否空闲等待。
 使用位置：Stable 发送轮次。
 实现方法：有进展不等待，空闲时由最早可靠期限和最大轮询间隔共同限制。
 写入时间：2026-11-20 13:40。}
function TStableTransport.GetSendWaitTime(AConnections: TList<IStableConnection>;
  AProgress: Boolean): Cardinal;
var
  AConnection: IStableConnection;
begin
  if AProgress then
    Exit(0);
  Result := SEND_IDLE_WAIT_MS;
  for AConnection in AConnections do
  begin
    Result := AConnection.SenderWaitTime(Result);
    if Result = 0 then
      Exit;
  end;
end;
{作用：等待入站或业务信号，或等待可靠期限到达。
 使用位置：Stable 调度线程空闲时。
 实现方法：短期限使用线程自有的高分辨率定时器，兼容失败时用事件超时。
 写入时间：2026-11-22 18:41。}
function TStableTransport.WaitForSendSignal(AWait: Cardinal; ATimer: THandle): TWaitResult;
var
  ADue: TLargeInteger;
  AHandles: array[0..1] of THandle;
  AWaitCode: DWORD;
begin
  if (ATimer <> 0) and (AWait < SEND_IDLE_WAIT_MS) then
  begin
    ADue := -Int64(AWait) * TIMER_TICKS_PER_MS;
    if SetWaitableTimer(ATimer, ADue, 0, nil, nil, False) then
    begin
      AHandles[0] := FSendWake.Handle;
      AHandles[1] := ATimer;
      AWaitCode := WaitForMultipleObjects(Length(AHandles), @AHandles, False, INFINITE);
      if AWaitCode = WAIT_OBJECT_0 then
      begin
        CancelWaitableTimer(ATimer);
        Exit(wrSignaled);
      end;
      if AWaitCode = WAIT_OBJECT_0 + 1 then
        Exit(wrTimeout);
      CancelWaitableTimer(ATimer);
    end;
  end;
  Result := FSendWake.WaitFor(AWait);
end;

{作用：整轮空闲时有界等待并让出 CPU。
 使用位置：Stable 发送轮次。
 实现方法：仅处理本职责，条件不满足即返回；所属队列锁外调用其他对象。
 写入时间：2026-11-20 13:40。}
procedure TStableTransport.WaitForSendWork(AWait: Cardinal; ATimer: THandle);
{$IFDEF STABLE_LOOPBACK_TRACE}
var
  AStarted, AFinished: UInt64;
  AStartQpc, AElapsedUs: Int64;
  AWaitResult: TWaitResult;
{$ENDIF}
begin
  // 只用于整轮空闲让出 CPU，自动复位事件可被生产者或退出请求提前唤醒，不依赖通知才能超时返回。
  if (AWait > 0) and (TInterlocked.CompareExchange(FSendStopRequested, SEND_STOP_NOT_REQUESTED, SEND_STOP_NOT_REQUESTED) = SEND_STOP_NOT_REQUESTED) then
  begin
{$IFDEF STABLE_LOOPBACK_TRACE}
    AStarted := GetTickCount64;
    AStartQpc := TStopwatch.GetTimeStamp;
    AWaitResult := WaitForSendSignal(AWait, ATimer);
    AElapsedUs := (TStopwatch.GetTimeStamp - AStartQpc) * 1000000 div
      TStopwatch.Frequency;
    AFinished := GetTickCount64;
    if ((AElapsedUs >= 1000) or (AWaitResult = wrSignaled)) and Assigned(FOnTrace) then
      QueueConnectionTrace(FLocalId, Format('sender-wait start_tick=%d requested_ms=%d elapsed_ms=%d signaled=%d elapsed_us=%d',
        [AStarted, AWait, AFinished - AStarted, Ord(AWaitResult = wrSignaled), AElapsedUs]));
{$ELSE}
    WaitForSendSignal(AWait, ATimer);
{$ENDIF}
  end;
end;

{$IFDEF STABLE_LOOPBACK_TRACE}
{作用：取得对象池保留计数。
 使用位置：慢调用追踪采样。
 实现方法：使用可选诊断接口；未提供接口时返回 -1。
 写入时间：2026-11-22 20:13。}
function TStableTransport.ReadRetainedPoolCount: Integer;
begin
  if Assigned(FPoolDiagnostics) then
    Result := FPoolDiagnostics.RetainedCount
  else
    Result := -1;
end;
{$ENDIF}

end.
