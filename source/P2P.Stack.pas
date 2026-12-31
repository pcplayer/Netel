unit P2P.Stack;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Comm.Intf, P2P.Udp.Intf, P2P.Settings,
  P2P.Connection.Intf, P2P.Stable.Intf, P2P.StableConnection.Intf, P2P.StableDeliveryChannels.Intf,
  P2P.StableTransport, P2P.UdpTransport, P2P.Relay.Client, P2P.HolePunch, P2P.Discovery,
  P2P.Peer.Intf, P2P.PeerList, P2P.PeerConnect;

type
  TCachedWanTimeout = procedure(const APeerId: TGUID; const AEndpoint: TPeerEndpoint) of object;
  TPeerPathDiscovery = procedure of object;
  TPeerLanFound = procedure(const APeerId: TGUID;
    const AEndpoint: TPeerEndpoint) of object;
  TPeerConnectionPhase = (pcpDiscoveringLan, pcpConnectingWan, pcpConnectingRelay, pcpLanDirect, pcpWanDirect,
    pcpPunchedDirect, pcpRelayed);

  TP2PStack = class
  private type
    TPeerSearch = TPeerConnectMachine;
    TPathStrategy = class
    protected
      FStack: TP2PStack;
    public
      Path: TStablePeerPath;
      ReadyPhase: TPeerConnectionPhase;
      constructor Create(AStack: TP2PStack; APath: TStablePeerPath; AReadyPhase: TPeerConnectionPhase);
      procedure Discover; virtual;
      function CanDiscover(const APeerId: TGUID): Boolean; virtual;
      function Matches(const AStatus: TStableConnectionStatus): Boolean; virtual; abstract;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); virtual; abstract;
      procedure SelectionChanged(const APeerId: TGUID; ASelected: TStablePeerPath;
        const AEndpoint: TPeerEndpoint; APathLost: Boolean); virtual;
    end;
    TLanPathStrategy = class(TPathStrategy)
    private
      FLocalId: TGUID;
      FPort: Word;
      FDiscoveryAt, FDiscoveryToken: UInt64;
      procedure BroadcastCandidates;
      procedure SendDiscovery(AKind: Byte; AToken: UInt64; const ATarget: TPeerEndpoint);
    public
      constructor Create(AStack: TP2PStack; const ALocalId: TGUID; APort: Word);
      procedure Discover; override;
      function Matches(const AStatus: TStableConnectionStatus): Boolean; override;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); override;
      procedure SelectionChanged(const APeerId: TGUID; ASelected: TStablePeerPath;
        const AEndpoint: TPeerEndpoint; APathLost: Boolean); override;
    end;
    TWanPathStrategy = class(TPathStrategy)
    public
      procedure Discover; override;
      function CanDiscover(const APeerId: TGUID): Boolean; override;
      function Matches(const AStatus: TStableConnectionStatus): Boolean; override;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); override;
      procedure SelectionChanged(const APeerId: TGUID; ASelected: TStablePeerPath;
        const AEndpoint: TPeerEndpoint; APathLost: Boolean); override;
    end;
    TPunchPathStrategy = class(TPathStrategy)
    public
      function Matches(const AStatus: TStableConnectionStatus): Boolean; override;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); override;
      procedure SelectionChanged(const APeerId: TGUID; ASelected: TStablePeerPath;
        const AEndpoint: TPeerEndpoint; APathLost: Boolean); override;
    end;
    TRelayPathStrategy = class(TPathStrategy)
    public
      function Matches(const AStatus: TStableConnectionStatus): Boolean; override;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); override;
    end;
  private
    FPool: ICommDataPool;
    FDeliveredChannelsPool: IDeliveredChannelsPool;
    FTransport: IUdpTransport;
    FUdpNode: TUdpTransport;
    FNetwork: IConnections;
    FStableNode: TStableTransport;
    FRelayNode: TRelayClient;
    FRelayLifetime: ICommReceiver;
    FDiscovery: TPeerDiscovery;
    FAttemptOwners: TDictionary<UInt64, TGUID>;
    FVerifiedPunch: TDictionary<string, Boolean>;
    FHandshakeResults: TThreadList<TPathEvent>;
    // 仅由通讯 Worker 写入和读取，发送线程只提交原请求快照。
    FPeerSearches: TObjectDictionary<TGUID, TPeerSearch>;
    FOnDirectoryNeeded: TDirectoryNeeded;
    FPathStrategies: TObjectList<TPathStrategy>;
    FPathWork: TDictionary<TGUID, UInt64>;
    FOnLanDiscoveryStarted, FOnWanDiscovery: TPeerPathDiscovery;
    FOnLanFound: TPeerLanFound;
    FOnConnectionLog: TConnectionLogEvent;
    FOnWanRecovery: TCachedWanTimeout;
    function ReadDiscoveryPath(const ARequest: TPunchRequest): TDiscoveryPath;
    function ApplyVerifiedRoute(const ARequest: TPunchRequest; AGeneration: UInt64): Boolean;
    procedure RestoreDiscoveryRelay(const ARequest: TPunchRequest);
    function ClassifyPath(const AStatus: TStableConnectionStatus): TStablePeerPath;
    function IsLanEndpoint(const AStatus: TStableConnectionStatus): Boolean;
    function PathRank(APath: TStablePeerPath): Integer;
    function ReadyPhase(APath: TStablePeerPath): TPeerConnectionPhase;
    procedure QueuePath(APath: TStablePeerPath; const ARequest: TPunchRequest);
    procedure RunPathCandidates(ANow: UInt64);
    procedure CancelCandidate(const ACandidate, ASelected: TPeerEndpoint);
    function Machine(const APeerId: TGUID): TPeerSearch;
    procedure HandlePathEvent(const AEvent: TPathEvent);
    procedure StartPath(APath: TStablePeerPath; const ARequest: TPunchRequest; ANow: UInt64);
    procedure FinishPath(ASearch: TPeerSearch; ANow: UInt64);
    procedure RunMachine(ASearch: TPeerSearch; ANow: UInt64);
    function PeerPath(const APeerId: TGUID): TStablePeerPath;
    procedure PathSelected(const AStatus: TStableConnectionStatus);
    function MayAcceptPunch(const APeerId: TGUID; const AServer, ACandidate: TPeerEndpoint;
      out AGeneration: UInt64): Boolean;
    procedure Log(const AEvent: string; const AEndpoint: P2P.Comm.Intf.TPeerEndpoint);
    procedure LogHandshakeReject(const APeer, ALine: string);
    procedure PostPathEvent(const AEvent: TPathEvent);
    function GetHolePunch: THolePunch;
    procedure SetRelayRefresh(const AHandler: TDiscoveryRelayRefresh);
    function GetSessionSendInPin: ICommSender;
    procedure SetSessionReceiveOutPin(const APin: ICommReceiver);
  public
    constructor Create(ASettings: TAppSettings; const AId: string;
      const AClock: TFunc<Int64>; APeers: TPeerList = nil);
    destructor Destroy; override;
    procedure TryDirectThenRelay(const ASource, APeer: P2P.Comm.Intf.TPeerEndpoint;
      const APeerId: TGUID); overload;
    procedure TryDirectThenRelay(const ASource, APeer: P2P.Comm.Intf.TPeerEndpoint); overload;
    procedure TryDirectThenRelay(const AServer, ASource, APeer: P2P.Comm.Intf.TPeerEndpoint;
      const APeerId: TGUID; const ABootId: string = ''; AAgeMs: Integer = 0;
      ADirectFailed: Boolean = False; AServerGeneration: UInt64 = 0); overload;
    procedure TrackCachedWan(const APeerId: TGUID; const AEndpoint: TPeerEndpoint;
      ALookupOnFailure: Boolean = True; AStartupCache: Boolean = False);
    procedure AddLanCandidate(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
    procedure DiscoverPaths;
    procedure RequestDirectory(const APeerId: TGUID; ARecovery: Boolean = False);
    function AcquireDirectory(const ATicket: TDirectoryTicket; out ALookup: TDiscoveryLookup;
      out AFailed: TPeerEndpoint): Boolean;
    function IsCurrentQuery(const ATicket: TDirectoryTicket): Boolean;
    procedure CompleteDirectory(const ATicket: TDirectoryTicket; const ALookup: TDiscoveryLookup;
      AExhausted: Boolean);
    procedure DirectoryAvailable;
    function ConnectStage(const APeerId: TGUID; out ARetryAt: UInt64): TConnectStage;
    property OnDirectoryNeeded: TDirectoryNeeded write FOnDirectoryNeeded;
    function CanTryPath(const APeerId: TGUID; APath: TStablePeerPath): Boolean;
    function CanDiscoverPath(const APeerId: TGUID; APath: TStablePeerPath): Boolean;
    function SearchRound(const APeerId: TGUID): UInt64;
    function PeerPhase(const APeerId: TGUID): TPeerConnectionPhase;
    procedure TrackRelayedPeer(const AStatus: TStableConnectionStatus);
    procedure PumpHolePunch(ANow: UInt64);
    procedure OfferObservedEndpoint(const APeerId: TGUID; const AEndpoint: P2P.Comm.Intf.TPeerEndpoint;
      AValidFor: UInt64);
    function ReadVerifiedEndpoint(const APeerId: TGUID; out AEndpoint: P2P.Comm.Intf.TPeerEndpoint;
      out AVerifiedAt: UInt64): Boolean;
    procedure SetPermittedRelays(const AEndpoints: TArray<P2P.Comm.Intf.TPeerEndpoint>);
    function HasRelayBinding(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
    procedure SetRelayEndpoint(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint);
    function IsHolePunched(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
    property HolePunch: THolePunch read GetHolePunch;
    property OnConnectionLog: TConnectionLogEvent write FOnConnectionLog;
    property OnWanRecovery: TCachedWanTimeout write FOnWanRecovery;
    property OnRelayRefresh: TDiscoveryRelayRefresh write SetRelayRefresh;
    property OnLanDiscoveryStarted: TPeerPathDiscovery write FOnLanDiscoveryStarted;
    property OnLanFound: TPeerLanFound write FOnLanFound;
    property OnWanDiscovery: TPeerPathDiscovery write FOnWanDiscovery;
    function IsRelayed(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
    procedure ActivateConnections;
    procedure NotifyDisconnect;
    procedure ShutdownConnections;
    property DataPool: ICommDataPool read FPool;
    property UdpNode: TUdpTransport read FUdpNode;
    property Transport: IUdpTransport read FTransport;
    property NetworkControl: IConnections read FNetwork;
    property StableNode: TStableTransport read FStableNode;
    property SessionSendInPin: ICommSender read GetSessionSendInPin;
    property SessionReceiveOutPin: ICommReceiver write SetSessionReceiveOutPin;
  end;

implementation

uses
  Winapi.Windows, System.Math, P2P.CommDataPool, P2P.StableDeliveryChannels,
  P2P.Protocol, P2P.Relay.Protocol, IdGlobal, System.Classes;

const
  PUNCH_DIRECT_CHECK_MS = 5000;
  MAX_PEER_STEPS = 12;
  LAN_PORT_COUNT = 20;
  LAN_DISCOVERY_INTERVAL_MS = 10000;
  LAN_RECEIVE_BATCH = 32;

{作用：绑定连接策略与协议栈。使用位置：按优先级登记策略时。
 实现方法：记录本策略的路径及就绪状态。写入时间：2026-12-18 23:38。}
constructor TP2PStack.TPathStrategy.Create(AStack: TP2PStack; APath: TStablePeerPath;
  AReadyPhase: TPeerConnectionPhase);
begin
  inherited Create;
  FStack := AStack;
  Path := APath;
  ReadyPhase := AReadyPhase;
end;

{作用：提供周期发现入口。使用位置：调度器轮询。
 实现方法：只需要候选验证的策略使用空实现。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPathStrategy.Discover;
begin
end;

{作用：复核某个 Peer 是否需要该策略发现端点。使用位置：发现入口。
 实现方法：默认使用候选路径与当前主路径的优先级比较。写入时间：2026-12-18 23:38。}
function TP2PStack.TPathStrategy.CanDiscover(const APeerId: TGUID): Boolean;
begin
  Result := FStack.CanTryPath(APeerId, Path);
end;

{作用：通知策略当前主路径变化。使用位置：通讯 Worker 提交路径后。
 实现方法：无需维护在途任务的策略沿用空实现。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPathStrategy.SelectionChanged(const APeerId: TGUID;
  ASelected: TStablePeerPath; const AEndpoint: TPeerEndpoint; APathLost: Boolean);
begin
end;

{作用：初始化 LAN 广播发现。使用位置：通讯栈登记 LAN 策略。
 实现方法：保留现用 UDP 端口配置和本机 Peer 身份。写入时间：2026-12-18 23:38。}
constructor TP2PStack.TLanPathStrategy.Create(AStack: TP2PStack; const ALocalId: TGUID;
  APort: Word);
begin
  inherited Create(AStack, sppLan, pcpLanDirect);
  FLocalId := ALocalId;
  FPort := APort;
end;

{作用：通过实际通信端口发送发现报文。使用位置：LAN 策略的发现轮询。
 实现方法：仅写入标准连接头、请求标识及本机 GUID。
 写入时间：2026-11-25 12:00。}
procedure TP2PStack.TLanPathStrategy.SendDiscovery(AKind: Byte; AToken: UInt64;
  const ATarget: TPeerEndpoint);
var
  AHeader: TLanDiscoveryHeader;
  AData: ICommData;
begin
  AHeader.Connection.Version := ProtocolVersion;
  AHeader.Connection.Kind := AKind;
  AHeader.Connection.Target := AToken;
  AHeader.PeerId := FLocalId;
  AData := FStack.DataPool.Acquire;
  AData.Endpoint := ATarget;
  AData.PushHeader(AHeader, SizeOf(AHeader));
  FStack.Transport.SendInPin.Send(AData);
end;

{作用：发送一轮 LAN 候选广播。使用位置：LAN 策略的周期发现。
 实现方法：扫描默认端口和配置端口的窗口，重叠端口只发一次。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TLanPathStrategy.BroadcastCandidates;
var
  ATarget: TPeerEndpoint;
  APort, AIndex: Integer;
begin
  ATarget.IP := '255.255.255.255';
  for AIndex := 0 to LAN_PORT_COUNT - 1 do
  begin
    ATarget.Port := DEFAULT_UDP_PORT + AIndex;
    SendDiscovery(LanRequestPacket, FDiscoveryToken, ATarget);
    APort := FPort + AIndex;
    if (APort <= High(Word)) and
      ((APort < DEFAULT_UDP_PORT) or (APort >= DEFAULT_UDP_PORT + LAN_PORT_COUNT)) then
    begin
      ATarget.Port := APort;
      SendDiscovery(LanRequestPacket, FDiscoveryToken, ATarget);
    end;
  end;
end;

{作用：探测局域网并接纳应答的源端点。使用位置：通讯 Worker 的发现轮询。
 实现方法：按窗口广播，匹配令牌后登记 LAN 候选并通知持久化调用方。
 写入时间：2026-11-25 12:00。}
procedure TP2PStack.TLanPathStrategy.Discover;
var
  ANow: UInt64;
  AData: ICommData;
  AHeader: TLanDiscoveryHeader;
  ABytes: TBytes;
  AOffset, ACount, AIndex: Integer;
  ATokenId: TGUID;
begin
  ANow := GetTickCount64;
  if ANow >= FDiscoveryAt then
  begin
    if CreateGUID(ATokenId) <> 0 then
      Exit;
    if (FDiscoveryAt = 0) and Assigned(FStack.FOnLanDiscoveryStarted) then
      FStack.FOnLanDiscoveryStarted;
    FDiscoveryAt := ANow + LAN_DISCOVERY_INTERVAL_MS;
    Move(ATokenId, FDiscoveryToken, SizeOf(FDiscoveryToken));
{$IFNDEF NETEL_LOOPBACK_TEST}
    BroadcastCandidates;
{$ENDIF}
  end;
  for AIndex := 1 to LAN_RECEIVE_BATCH do
  begin
    if not FStack.UdpNode.TakeLanPacket(AData) then
      Break;
    AData.BorrowPayload(ABytes, AOffset, ACount);
    if not TryReadLanDiscovery(ABytes, AOffset, ACount, AHeader) or
      IsEqualGUID(AHeader.PeerId, FLocalId) then
      Continue;
    if AHeader.Connection.Kind = LanRequestPacket then
      SendDiscovery(LanResponsePacket, AHeader.Connection.Target, AData.Endpoint)
    else if (FDiscoveryToken <> 0) and (AHeader.Connection.Target = FDiscoveryToken) and
      FStack.CanTryPath(AHeader.PeerId, Path) then
    begin
      FStack.AddLanCandidate(AHeader.PeerId, AData.Endpoint);
      if Assigned(FStack.FOnLanFound) then
        FStack.FOnLanFound(AHeader.PeerId, AData.Endpoint);
    end;
  end;
end;

{作用：验证已发现的 LAN 端点。使用位置：调度器选中 LAN 候选。
 实现方法：保留本轮来源和等待时间，然后提交给 Stable 握手。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TLanPathStrategy.Start(const ARequest: TPunchRequest; ANow: UInt64);
var
  ASearch: TPeerSearch;
begin
  ASearch := FStack.FPeerSearches[ARequest.PeerId];
  if not SameRelayEndpoint(ASearch.Lan, ARequest.Candidate) then
  begin
    if ASearch.Lan.Port <> 0 then
      FStack.FStableNode.RemoveCandidateEndpoint(ASearch.Lan);
    ASearch.Lan := ARequest.Candidate;
    ASearch.StartLan(ANow);
  end;
  FStack.FStableNode.AddCandidateEndpoint(ARequest.Candidate);
end;

{作用：识别 LAN 直连。使用位置：握手结果分类。
 实现方法：按 LAN 来源或地址范围识别已直接握手的端点。写入时间：2026-12-18 23:38。}
function TP2PStack.TLanPathStrategy.Matches(const AStatus: TStableConnectionStatus): Boolean;
begin
  Result := AStatus.DirectHandshakeConfirmed and not FStack.IsHolePunched(AStatus.Endpoint) and
    FStack.IsLanEndpoint(AStatus);
end;

{作用：维护 LAN 策略登记的候选和出口。使用位置：主路径接管或失效。
 实现方法：主路径失效时重新验证已知 LAN 地址，优先级不足时撤销候选。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TLanPathStrategy.SelectionChanged(const APeerId: TGUID;
  ASelected: TStablePeerPath; const AEndpoint: TPeerEndpoint; APathLost: Boolean);
var
  ASearch: TPeerSearch;
begin
  if ASelected = Path then
    FStack.FRelayNode.SelectDirectPeer(AEndpoint);
  ASearch := FStack.FPeerSearches[APeerId];
  if ASearch.Lan.Port = 0 then
    Exit;
  if ASelected = Path then
    // 已在途的同级握手可在原期限内完成，两端随后比较同一对连接编号。
    FStack.FStableNode.RemoveCandidateEndpoint(ASearch.Lan)
  else if not FStack.FStableNode.HigherPeerPath(Path, ASelected) then
    FStack.CancelCandidate(ASearch.Lan, AEndpoint)
  else if APathLost and (ASearch.Pending[Path].Candidate.Port = 0) then
  begin
    // 刚失效的已知 LAN 端点可以复测，恢复时无需再为它独占首连窗口。
    FStack.AddLanCandidate(APeerId, ASearch.Lan);
  end;
end;

{作用：推进 WAN 目录发现。使用位置：策略轮询。
 实现方法：调用应用现有的异步目录查询入口。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TWanPathStrategy.Discover;
begin
  if Assigned(FStack.FOnWanDiscovery) then
    FStack.FOnWanDiscovery;
end;

{作用：在启动 WAN 缓存验证后开启目录发现。使用位置：目录轮询。
 实现方法：等缓存端点出结果，再按当前路径判断是否还需要 WAN 候选。
 写入时间：2026-12-18 23:38。}
function TP2PStack.TWanPathStrategy.CanDiscover(const APeerId: TGUID): Boolean;
begin
  Result := inherited CanDiscover(APeerId) and
    (FStack.PeerPhase(APeerId) <> pcpConnectingRelay);
end;

{作用：识别普通 WAN 直连。使用位置：握手结果分类。
 实现方法：要求公网来源分类和直接握手证据。写入时间：2026-12-18 23:38。}
function TP2PStack.TWanPathStrategy.Matches(const AStatus: TStableConnectionStatus): Boolean;
begin
  Result := AStatus.DirectHandshakeConfirmed and not FStack.IsHolePunched(AStatus.Endpoint) and
    not FStack.IsLanEndpoint(AStatus);
end;

{作用：维护普通 WAN 候选和出口。使用位置：主路径接管或失效。
 实现方法：仍然更优的候选重新登记，其余候选结束验证。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TWanPathStrategy.SelectionChanged(const APeerId: TGUID;
  ASelected: TStablePeerPath; const AEndpoint: TPeerEndpoint; APathLost: Boolean);
var
  ASearch: TPeerSearch;
  ARequest: TPunchRequest;
begin
  if ASelected = Path then
    FStack.FRelayNode.SelectDirectPeer(AEndpoint);
  ASearch := FStack.FPeerSearches[APeerId];
  if APathLost then
  begin
    ARequest := ASearch.Pending[Path];
    if ARequest.Candidate.Port = 0 then
      ARequest := ASearch.Wan;
    // 新轮次只复试已知地址，旧中继观察必须重新向目录核实。
    ARequest.Server := Default(TPeerEndpoint);
    ARequest.ServerGeneration := 0;
    ARequest.Source := Default(TPeerEndpoint);
    if ARequest.Candidate.Port <> 0 then
      FStack.QueuePath(Path, ARequest);
    if Assigned(FStack.FOnWanRecovery) then
      FStack.FOnWanRecovery(APeerId, ARequest.Candidate);
    Exit;
  end;
  if ASelected = sppNone then
    Exit;
  if ASearch.Wan.Candidate.Port = 0 then
    Exit;
  if FStack.FStableNode.HigherPeerPath(Path, ASelected) then
  begin
    if ASearch.Pending[Path].Candidate.Port = 0 then
      FStack.QueuePath(Path, ASearch.Wan);
  end
  else
    FStack.CancelCandidate(ASearch.Wan.Candidate, AEndpoint);
end;

{作用：在转发就绪后启动原地升级。使用位置：调度器选中打洞候选。
 实现方法：复核主路径、端点和代次，首轮立即探测，重复通知由寻址模块去重。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPunchPathStrategy.Start(const ARequest: TPunchRequest; ANow: UInt64);
var
  AGeneration: UInt64;
begin
  if FStack.MayAcceptPunch(ARequest.PeerId, ARequest.Server, ARequest.Candidate, AGeneration) and
    (AGeneration = ARequest.Generation) then
    FStack.FDiscovery.BeginRelayCheck(ARequest, ANow);
end;

{作用：识别打洞直连。使用位置：握手结果及原地切换后的分类。
 实现方法：读取由已验证打洞结果保存的标记。写入时间：2026-12-18 23:38。}
function TP2PStack.TPunchPathStrategy.Matches(const AStatus: TStableConnectionStatus): Boolean;
begin
  Result := FStack.IsHolePunched(AStatus.Endpoint);
end;

{作用：重绑定或结束 Peer 的打洞事务。使用位置：主路径接管或失效。
 实现方法：保留当前打洞直连的专用复核，其它旧事务按新路径处理。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPunchPathStrategy.SelectionChanged(const APeerId: TGUID;
  ASelected: TStablePeerPath; const AEndpoint: TPeerEndpoint; APathLost: Boolean);
var
  AHasRelay: Boolean;
begin
  AHasRelay := FStack.FRelayNode.HasRelayBinding(AEndpoint);
  if ASelected = Path then
  begin
    if AHasRelay then
      Exit;
    FStack.FRelayNode.SelectDirectPeer(AEndpoint);
  end;
  if (ASelected = sppNone) or AHasRelay or not FStack.FStableNode.HigherPeerPath(Path, ASelected) then
    FStack.FDiscovery.CancelPeer(APeerId);
end;

{作用：识别 UDP 转发连接。使用位置：握手结果分类。
 实现方法：根据转发收发证据判定当前连接。写入时间：2026-12-18 23:38。}
function TP2PStack.TRelayPathStrategy.Matches(const AStatus: TStableConnectionStatus): Boolean;
begin
  Result := not AStatus.DirectHandshakeConfirmed and not FStack.IsHolePunched(AStatus.Endpoint) and
    (AStatus.ViaRelay or FStack.IsRelayed(AStatus.Endpoint));
end;

{作用：返回独立打洞命令入口。使用位置：Session 0 PIN 接线。
 实现方法：委托寻址模块持有并暴露协议执行器。写入时间：2026-12-13 00:20。}
function TP2PStack.GetHolePunch: THolePunch;
begin
  Result := FDiscovery.HolePunch;
end;

{作用：接入转发打洞失败后的目录刷新通知。
 使用位置：通讯所有者组装应用回调。
 实现方法：通知由同一通讯线程上的寻址模块发出。
 写入时间：2026-12-14 03:08。}
procedure TP2PStack.SetRelayRefresh(const AHandler: TDiscoveryRelayRefresh);
begin
  FDiscovery.OnRelayRefresh := AHandler;
end;

{作用：提供通讯栈的业务侧发送输入 Pin。
 使用位置：应用将会话发送输出接入通讯栈时。
 实现方法：返回现有 Stable 节点的内侧发送输入接口。
 写入时间：2026-11-18 05:22。}
function TP2PStack.GetSessionSendInPin: ICommSender;
begin
  Result := FStableNode.SendInPin;
end;

{作用：连接通讯栈的业务侧接收输出 Pin。
 使用位置：应用将完整入站数据交给会话层时。
 实现方法：设置现有 Stable 节点的内侧接收输出接口。
 写入时间：2026-11-18 05:22。}
procedure TP2PStack.SetSessionReceiveOutPin(const APin: ICommReceiver);
begin
  FStableNode.ReceiveOutPin := APin;
end;

{作用：解析 IPv4 和端口。使用位置：通讯栈组装。
 实现方法：检查配置格式和地址有效性。写入时间：2026-11-28 12:00。}
function ParseRelayEndpoint(const AValue: string): P2P.Comm.Intf.TPeerEndpoint;
var
  AParts: TArray<string>;
  APort: Integer;
begin
  AParts := Trim(AValue).Split([':']);
  if (Length(AParts) <> 2) or (AParts[0] = '') or (AParts[0] = '0.0.0.0') or
    (MakeCanonicalIPv4Address(AParts[0]) <> AParts[0]) or
    not TryStrToInt(AParts[1], APort) or (APort < 1) or (APort > High(Word)) then
    raise EArgumentException.CreateFmt('Invalid relay endpoint: %s', [AValue]);
  Result.IP := AParts[0];
  Result.Port := APort;
end;

{作用：组装通讯主链路的外侧节点。
 使用位置：应用加载配置和身份之后。
 实现方法：创建共享对象池、UDP、连接适配层及现有 Stable，并连接两方向的外侧 Pin。
 写入时间：2026-11-18 01:46（补注）。}
constructor TP2PStack.Create(ASettings: TAppSettings; const AId: string;
  const AClock: TFunc<Int64>; APeers: TPeerList);
var
  ABootId: TGUID;
  ARelay, ASource, APeer: P2P.Comm.Intf.TPeerEndpoint;
  AUseSharedSettings: Boolean;
begin
  inherited Create;
  AUseSharedSettings := not Assigned(ASettings);
  if AUseSharedSettings then
    ASettings := NetelSettings;
  if not Assigned(APeers) then
    APeers := TPeerList.Instance;

  FAttemptOwners := TDictionary<UInt64, TGUID>.Create;
  FVerifiedPunch := TDictionary<string, Boolean>.Create;
  FHandshakeResults := TThreadList<TPathEvent>.Create;
  FHandshakeResults.Duplicates := dupAccept;
  FPeerSearches := TObjectDictionary<TGUID, TPeerSearch>.Create([doOwnsValues]);
  FPathWork := TDictionary<TGUID, UInt64>.Create;
  // 这张表从高到低排列，同时提供调度器所执行的策略实例。
  FPathStrategies := TObjectList<TPathStrategy>.Create;
  FPathStrategies.Add(TLanPathStrategy.Create(Self, StringToGUID(AId), ASettings.Port));
  FPathStrategies.Add(TWanPathStrategy.Create(Self, sppWan, pcpWanDirect));
  FPathStrategies.Add(TPunchPathStrategy.Create(Self, sppPunched, pcpPunchedDirect));
  FPathStrategies.Add(TRelayPathStrategy.Create(Self, sppRelay, pcpRelayed));
  FDiscovery := TPeerDiscovery.Create(StringToGUID(AId),
    ReadDiscoveryPath, ApplyVerifiedRoute, RestoreDiscoveryRelay);
  FDiscovery.HolePunch.OnRelayOfferAllowed := MayAcceptPunch;
  FPool := TCommDataPool.Create;
  FDeliveredChannelsPool := TDeliveredChannelsPool.Create;
  FStableNode := TStableTransport.Create(FPool, AClock, FDeliveredChannelsPool, APeers);
  FDiscovery.HolePunch.OnSocket := FStableNode.SocketForPath;
  FStableNode.OnHandshakeReject := LogHandshakeReject;
  FNetwork := FStableNode;
  FStableNode.OnPathEvent := PostPathEvent;
  FStableNode.PathClassifier := ClassifyPath;
  FStableNode.PathRank := PathRank;
  FStableNode.OnPathSelected := PathSelected;
  ARelay.IP := ASettings.DiscoveryServerIP;
  ARelay.Port := ASettings.DiscoveryServerPort;
  ASource := Default(P2P.Comm.Intf.TPeerEndpoint);
  APeer := Default(P2P.Comm.Intf.TPeerEndpoint);
  if (ASettings.RelaySource <> '') or (ASettings.RelayPeer <> '') then
  begin
    if ARelay.IP = '' then
      raise EArgumentException.Create('Relay route requires DiscoveryServerIP');
    ASource := ParseRelayEndpoint(ASettings.RelaySource);
    APeer := ParseRelayEndpoint(ASettings.RelayPeer);
  end;
  FRelayNode := TRelayClient.Create(FPool, ASettings.RelayServerEnabled,
    ARelay, ASource, APeer);
  FRelayLifetime := FRelayNode;
  FRelayNode.ReceiveOutPin := FStableNode.ReceiveInPin;
  FUdpNode := TUdpTransport.Create(ASettings.Local, FPool,
    FRelayLifetime, True
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
    , FStableNode.TraceUdpData
{$IFEND}
    );
  FTransport := FUdpNode;
  FRelayNode.SendOutPin := FTransport.SendInPin;
  FStableNode.SendOutPin := FRelayNode;
  CreateGUID(ABootId);
  FStableNode.ConfigureHeartbeats(ASettings.WanHeartbeatSeconds, ASettings.LanHeartbeatSeconds,
    ASettings.DiscoveryServerIP, ASettings.DiscoveryServerPort, AUseSharedSettings);
  FStableNode.ConfigureConnectionHandshake(AId, GUIDToString(ABootId));
end;

{作用：登记可回退的直连尝试。使用位置：广域网发现完成。
 实现方法：保存中继观察到的本机端点，经既有候选入口启动直连。
 写入时间：2026-11-28 12:00。}
procedure TP2PStack.TryDirectThenRelay(
  const ASource, APeer: P2P.Comm.Intf.TPeerEndpoint; const APeerId: TGUID);
begin
  TryDirectThenRelay(FRelayNode.RelayEndpoint, ASource, APeer, APeerId);
end;

{作用：为目录所见的两端地址发起连接。使用位置：目标 GUID 查询完成。
 实现方法：保存同一服务器的映射，尝试已知端点，已确认直连失败时直接排队转发。
 写入时间：2026-12-12 16:50。}
procedure TP2PStack.TryDirectThenRelay(
  const AServer, ASource, APeer: P2P.Comm.Intf.TPeerEndpoint; const APeerId: TGUID;
  const ABootId: string; AAgeMs: Integer; ADirectFailed: Boolean;
  AServerGeneration: UInt64);
var
  ARequest: TPunchRequest;
begin
  ARequest := Default(TPunchRequest);
  ARequest.Server := AServer;
  ARequest.Source := ASource;
  ARequest.Candidate := APeer;
  ARequest.PeerId := APeerId;
  ARequest.ServerGeneration := AServerGeneration;
  ARequest.MappingUntil := GetTickCount64 + 10000;
  ARequest.Alternates := FDiscovery.PredictEndpoints(ARequest, ABootId, AAgeMs);
  if ADirectFailed then
    QueuePath(sppRelay, ARequest)
  else
    QueuePath(sppWan, ARequest);
end;

{作用：关联已知 Peer 的缓存公网候选和超时回调。
 使用位置：通讯所有者恢复本地 Peer 表。
 实现方法：独立保存缓存候选，允许在握手期间并行查询目录。
 写入时间：2026-12-14 03:08。}
procedure TP2PStack.TrackCachedWan(const APeerId: TGUID; const AEndpoint: TPeerEndpoint;
  ALookupOnFailure, AStartupCache: Boolean);
var
  ARequest: TPunchRequest;
  ASearch: TPeerSearch;
begin
  ARequest := Default(TPunchRequest);
  ARequest.PeerId := APeerId;
  ARequest.Candidate := AEndpoint;
  if AStartupCache and CanTryPath(APeerId, sppWan) then
  begin
    ASearch := Machine(APeerId);
    ASearch.Wan := ARequest;
  end;
  if ALookupOnFailure then
    RequestDirectory(APeerId);
  QueuePath(sppWan, ARequest);
end;

{作用：登记已发现的局域网候选。使用位置：应用加载缓存及消费广播回执。
 实现方法：按优先级判断是否验证，并给新候选一个有限验证时窗。
 写入时间：2026-12-18 22:49。}
procedure TP2PStack.AddLanCandidate(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
var
  ARequest: TPunchRequest;
begin
  ARequest := Default(TPunchRequest);
  ARequest.PeerId := APeerId;
  ARequest.Candidate := AEndpoint;
  QueuePath(sppLan, ARequest);
end;

{作用：读取目标主路径。使用位置：通讯 Worker 的寻址和回退入口。
 实现方法：委托 Stable 检查已提交路径。写入时间：2026-12-18 22:49。}
function TP2PStack.PeerPath(const APeerId: TGUID): TStablePeerPath;
var
  AStatus: TStableConnectionStatus;
begin
  Result := FStableNode.SelectedPath(GUIDToString(APeerId), AStatus);
end;

{作用：判断候选路径是否值得验证。使用位置：发现、建连和升级调度。
 实现方法：使用 Stable 主路径提交所用的优先级表。写入时间：2026-12-18 23:30。}
function TP2PStack.CanTryPath(const APeerId: TGUID; APath: TStablePeerPath): Boolean;
begin
  Result := FStableNode.HigherPeerPath(APath, PeerPath(APeerId));
end;

{作用：将发现请求交给负责该路径的策略判断。使用位置：目录和广播入口。
 实现方法：从优先级表取得策略，复用其逐 Peer 约束。写入时间：2026-12-18 23:38。}
function TP2PStack.CanDiscoverPath(const APeerId: TGUID; APath: TStablePeerPath): Boolean;
var
  AStrategy: TPathStrategy;
begin
  for AStrategy in FPathStrategies do
    if AStrategy.Path = APath then
      Exit(AStrategy.CanDiscover(APeerId));
  Result := False;
end;

{作用：提供策略表的优先级。使用位置：调度器及 Stable 主路径比较。
 实现方法：按策略登记位置计算优先级，未连接的优先级最低。
 写入时间：2026-12-18 23:38。}
function TP2PStack.PathRank(APath: TStablePeerPath): Integer;
var
  AIndex: Integer;
begin
  for AIndex := 0 to FPathStrategies.Count - 1 do
    if FPathStrategies[AIndex].Path = APath then
      Exit(FPathStrategies.Count - AIndex);
  Result := 0;
end;

{作用：读取策略对应的就绪阶段。使用位置：主路径提交。
 实现方法：直接取表项所登记的阶段。写入时间：2026-12-18 23:38。}
function TP2PStack.ReadyPhase(APath: TStablePeerPath): TPeerConnectionPhase;
var
  AStrategy: TPathStrategy;
begin
  for AStrategy in FPathStrategies do
    if AStrategy.Path = APath then
      Exit(AStrategy.ReadyPhase);
  Result := pcpDiscoveringLan;
end;

{作用：暂存指定策略的候选。使用位置：缓存、发现应答或上一策略完成。
 实现方法：每个 Peer 按路径类型保留一项待验证候选。写入时间：2026-12-18 23:38。}
procedure TP2PStack.QueuePath(APath: TStablePeerPath; const ARequest: TPunchRequest);
var
  ASearch: TPeerSearch;
begin
  if (ARequest.Candidate.Port = 0) or not CanTryPath(ARequest.PeerId, APath) then
    Exit;
  ASearch := Machine(ARequest.PeerId);
  ASearch.Offer(APath, ARequest);
  FPathWork.AddOrSetValue(ARequest.PeerId, 0);
end;

{作用：根据目标取得唯一状态机。使用位置：发现、就绪或恢复事件。
 实现方法：在通讯 Worker 内按 GUID 延迟建立。写入时间：2026-12-31 20:13。}
function TP2PStack.Machine(const APeerId: TGUID): TPeerSearch;
begin
  if not FPeerSearches.TryGetValue(APeerId, Result) then
  begin
    Result := TPeerSearch.Create(APeerId);
    FPeerSearches.Add(APeerId, Result);
  end;
end;

{作用：提交连接意图。使用位置：应用层自动查找。
 实现方法：仅标记需求，实际请求由状态机决定。写入时间：2026-12-31 20:13。}
procedure TP2PStack.RequestDirectory(const APeerId: TGUID; ARecovery: Boolean);
begin
  if IsEqualGUID(APeerId, TGUID.Empty) or not Assigned(FOnDirectoryNeeded) then
    Exit;
  Machine(APeerId).Demand(ARecovery);
  FPathWork.AddOrSetValue(APeerId, 0);
end;

{作用：校验异步结果。使用位置：应用层消费目录答复前。
 实现方法：目标、轮次和请求编号同时匹配。写入时间：2026-12-31 20:13。}
function TP2PStack.IsCurrentQuery(const ATicket: TDirectoryTicket): Boolean;
var
  ASearch: TPeerSearch;
begin
  Result := FPeerSearches.TryGetValue(ATicket.PeerId, ASearch) and ASearch.Accepts(ATicket);
end;

{作用：取出该目标的目录进度。使用位置：应用取得 RPC 槽后。
 实现方法：旧票据直接丢弃，已失败端点按本轮实际结果返回。写入时间：2026-12-31 20:13。}
function TP2PStack.AcquireDirectory(const ATicket: TDirectoryTicket; out ALookup: TDiscoveryLookup;
  out AFailed: TPeerEndpoint): Boolean;
var
  ASearch: TPeerSearch;
begin
  Result := FPeerSearches.TryGetValue(ATicket.PeerId, ASearch) and
    ASearch.Acquire(ATicket, GetTickCount64, ALookup);
  if Result then
  begin
    AFailed := ASearch.Failed;
    FPathWork.AddOrSetValue(ATicket.PeerId, 0);
  end;
end;

{作用：结算一次查询。使用位置：释放自动执行槽。
 实现方法：只唤醒本轮仍在等待的目标。写入时间：2026-12-31 20:13。}
procedure TP2PStack.CompleteDirectory(const ATicket: TDirectoryTicket;
  const ALookup: TDiscoveryLookup; AExhausted: Boolean);
begin
  if not IsCurrentQuery(ATicket) then
    Exit;
  FPeerSearches[ATicket.PeerId].Complete(ATicket, ALookup, AExhausted);
  FPathWork.AddOrSetValue(ATicket.PeerId, 0);
end;

{作用：唤醒等待新来源的目标。使用位置：发现节点重新就绪。
 实现方法：唤醒等待查证的直连及已退避的任务，不重置握手。写入时间：2026-12-31 20:13。}
procedure TP2PStack.DirectoryAvailable;
var
  ASearch: TPeerSearch;
begin
  for ASearch in FPeerSearches.Values do
    if ASearch.Stage in [cpRetry, cpWaitLan, cpWaitWan] then
    begin
      ASearch.SourceAvailable;
      FPathWork.AddOrSetValue(ASearch.PeerId, 0);
    end;
end;

{作用：读取连接进度。使用位置：通讯线程发布只读快照。
 实现方法：未建任务返回空闲，不因查看而创建任务。写入时间：2026-12-31 20:13。}
function TP2PStack.ConnectStage(const APeerId: TGUID; out ARetryAt: UInt64): TConnectStage;
var
  ASearch: TPeerSearch;
begin
  ARetryAt := 0;
  Result := cpIdle;
  if FPeerSearches.TryGetValue(APeerId, ASearch) then
  begin
    Result := ASearch.Stage;
    ARetryAt := ASearch.RetryAt;
  end;
end;

{作用：结束一个已不再需要的端点候选。使用位置：主路径变化后的策略清理。
 实现方法：移除周期尝试并关闭尚未完成的握手，现用代次继续收发。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.CancelCandidate(const ACandidate, ASelected: TPeerEndpoint);
var
  AConnection: IStableConnection;
begin
  FStableNode.RemoveCandidateEndpoint(ACandidate);
  if SameRelayEndpoint(ACandidate, ASelected) then
    Exit;
  AConnection := FStableNode.FindConnection(ACandidate);
  if Assigned(AConnection) and (AConnection.State = scHandshaking) then
    AConnection.Close;
end;

{作用：按表推进已入队的 Peer 候选。使用位置：通讯 Worker。
 实现方法：分派已就绪事件，仅为等待更高候选的有限期限保留到期任务。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.RunPathCandidates(ANow: UInt64);
var
  AId: TGUID;
  ASearch: TPeerSearch;
begin
  for AId in FPathWork.Keys.ToArray do
  begin
    if ANow < FPathWork[AId] then
      Continue;
    FPathWork.Remove(AId);
    ASearch := FPeerSearches[AId];
    try
      RunMachine(ASearch, ANow);
    except
      on AError: Exception do
      begin
        FPathWork.AddOrSetValue(AId, ANow + 1000);
        ASearch.Retry(ANow);
        Log('connect.error peer=' + GUIDToString(AId) + ' error=' + AError.ClassName,
          ASearch.Wan.Candidate);
      end;
    end;
  end;
end;

{作用：执行一个目标的有限步调度。使用位置：到期或事件唤醒。
 实现方法：只执行状态机给出的动作，未完成时保留下一次调度时间。写入时间：2026-12-31 20:13。}
procedure TP2PStack.RunMachine(ASearch: TPeerSearch; ANow: UInt64);
var
  AIndex: Integer;
  AAction: TConnectAction;
  APath: TStablePeerPath;
  AStrategy: TPathStrategy;
  ARequest: TPunchRequest;
  ATicket: TDirectoryTicket;
  AStage: TConnectStage;
begin
  for AIndex := 1 to MAX_PEER_STEPS do
  begin
    AStage := ASearch.Stage;
    AAction := ASearch.Step(ANow);
    if (ASearch.Stage = cpRetry) and (AStage <> cpRetry) then
      Log('connect.retry peer=' + GUIDToString(ASearch.PeerId) +
        ' round=' + UIntToStr(ASearch.Round) + ' delay_ms=' + UIntToStr(ASearch.RetryAt - ANow),
        ASearch.Wan.Candidate);
    case AAction of
      caWait:
        begin
          if ASearch.NextWake <> 0 then
            FPathWork.AddOrSetValue(ASearch.PeerId, ASearch.NextWake);
          Exit;
        end;
      caContinue: Continue;
      caQuery:
        begin
          ATicket := ASearch.Ticket;
          if Assigned(FOnDirectoryNeeded) then
            FOnDirectoryNeeded(ATicket)
          else
            ASearch.Complete(ATicket, Default(TDiscoveryLookup), True);
          Continue;
        end;
      caExpired:
        begin
          Log('connect.watchdog peer=' + GUIDToString(ASearch.PeerId), ASearch.Active.Endpoint);
          FinishPath(ASearch, ANow);
          Continue;
        end;
      caLan: APath := sppLan;
      caWan: APath := sppWan;
      caRelay: APath := sppRelay;
      caPunch: APath := sppPunched;
    else
      Exit;
    end;
    ARequest := ASearch.Take(APath);
    if CanTryPath(ASearch.PeerId, APath) then
      for AStrategy in FPathStrategies do
        if AStrategy.Path = APath then
        begin
          AStrategy.Start(ARequest, ANow);
          Break;
        end;
  end;
  FPathWork.AddOrSetValue(ASearch.PeerId, 0);
end;

{作用：推进各策略的端点发现。使用位置：通讯 Worker 的空闲查询轮次。
 实现方法：按策略表轮询，协议各自负责限速和已有连接的过滤。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.DiscoverPaths;
var
  AStrategy: TPathStrategy;
begin
  for AStrategy in FPathStrategies do
    AStrategy.Discover;
end;

{作用：读取单个 Peer 的连接处理状态。使用位置：候选或目录任务入队前。
 实现方法：通讯 Worker 查询独立的状态记录，首次从 LAN 发现开始。
 写入时间：2026-12-18 23:12。}
function TP2PStack.PeerPhase(const APeerId: TGUID): TPeerConnectionPhase;
var
  ASearch: TPeerSearch;
begin
  Result := pcpDiscoveringLan;
  if not FPeerSearches.TryGetValue(APeerId, ASearch) then
    Exit;
  case ASearch.Stage of
    cpWaitWan: Result := pcpConnectingWan;
    cpWaitRelay: Result := pcpConnectingRelay;
    cpOnline: Result := ReadyPhase(ASearch.Primary);
  end;
end;

{作用：结合实际出口与候选来源识别路径。使用位置：Stable 提交状态前。
 实现方法：先检查打洞标记和直收握手，再以 LAN 来源与地址范围判断直连类别。
 写入时间：2026-12-18 22:49。}
function TP2PStack.ClassifyPath(const AStatus: TStableConnectionStatus): TStablePeerPath;
var
  AStrategy: TPathStrategy;
begin
  for AStrategy in FPathStrategies do
    if AStrategy.Matches(AStatus) then
      Exit(AStrategy.Path);
  Result := sppNone;
end;

{作用：区分直接握手的 LAN 与 WAN 候选。使用位置：两种直接握手策略。
 实现方法：优先使用候选来源，未知来源再按地址范围判定。写入时间：2026-12-18 23:38。}
function TP2PStack.IsLanEndpoint(const AStatus: TStableConnectionStatus): Boolean;
var
  APeerId: TGUID;
  ASearch: TPeerSearch;
begin
  APeerId := StringToGUID(AStatus.PeerId);
  if FPeerSearches.TryGetValue(APeerId, ASearch) then
  begin
    if SameRelayEndpoint(ASearch.Lan, AStatus.Endpoint) then
      Exit(True);
    if SameRelayEndpoint(ASearch.Wan.Candidate, AStatus.Endpoint) then
      Exit(False);
  end;
  Result := not FStableNode.IsWanHeartbeat(AStatus.Endpoint);
end;

{作用：停止新主路径不再需要的候选和事务。使用位置：Stable 提交主路径后。
 实现方法：按目标推进寻址轮次，保留缓存供实际失效后的新一轮使用。
 写入时间：2026-12-18 22:49。}
procedure TP2PStack.PathSelected(const AStatus: TStableConnectionStatus);
var
  APeerId: TGUID;
  ASearch: TPeerSearch;
  APath: TStablePeerPath;
  AStrategy: TPathStrategy;
  APathLost: Boolean;
  AOld, ACurrent: TPathAttempt;
begin
  if AStatus.Online and not AStatus.StableReady then
    Exit;
  APeerId := StringToGUID(AStatus.PeerId);
  ASearch := Machine(APeerId);
  APath := sppNone;
  if AStatus.Online then
    APath := ClassifyPath(AStatus);
  APathLost := not AStatus.Online and (ASearch.Primary <> sppNone);
  if (APath = sppNone) and not APathLost then
    Exit;
  AOld := ASearch.Active;
  if AOld.Id <> 0 then
    FAttemptOwners.Remove(AOld.Id);
  ASearch.SelectPath(APath, APathLost);
  if APathLost then
    FRelayNode.ForgetDirect(AStatus.Endpoint);
  for AStrategy in FPathStrategies do
    if not FStableNode.HigherPeerPath(AStrategy.Path, APath) then
      ASearch.Pending[AStrategy.Path] := Default(TPunchRequest);
  if (AOld.Id <> 0) and not SameRelayEndpoint(AOld.Endpoint, AStatus.Endpoint) and
    FStableNode.CurrentAttempt(AOld.Endpoint, ACurrent) and (ACurrent.Id = AOld.Id) then
    CancelCandidate(AOld.Endpoint, AStatus.Endpoint);
  FPathWork.AddOrSetValue(APeerId, 0);
  for AStrategy in FPathStrategies do
    AStrategy.SelectionChanged(APeerId, APath, AStatus.Endpoint, APathLost);
end;

{作用：核对允许互探的中继连接。使用位置：主动打洞及接收邀请。
 实现方法：只认当前已就绪的转发、原服务器和逻辑端点，交回本地连接代次。
 写入时间：2026-12-18 22:49。}
function TP2PStack.MayAcceptPunch(const APeerId: TGUID; const AServer, ACandidate: TPeerEndpoint;
  out AGeneration: UInt64): Boolean;
var
  AStatus: TStableConnectionStatus;
begin
  Result := (FStableNode.SelectedPath(GUIDToString(APeerId), AStatus) = sppRelay) and
    SameRelayEndpoint(AStatus.Endpoint, ACandidate) and FRelayNode.IsRouteServer(ACandidate, AServer);
  if Result then
    AGeneration := AStatus.Generation;
end;

{作用：提供逐 Peer 的选路轮次。使用位置：目录结果和超时回退验证。
 实现方法：由通讯 Worker 读取本地状态，未选路目标从第零轮开始。
 写入时间：2026-12-18 23:03。}
function TP2PStack.SearchRound(const APeerId: TGUID): UInt64;
var
  ASearch: TPeerSearch;
begin
  Result := 0;
  if FPeerSearches.TryGetValue(APeerId, ASearch) then
    Result := ASearch.Round;
end;

{作用：调度普通广域网直连。使用位置：缓存、目录或邻居给出 WAN 端点。
 实现方法：过滤已验证路径，在选定的本地套接字提交一次握手。
 写入时间：2026-12-18 22:49。}
procedure TP2PStack.TWanPathStrategy.Start(const ARequest: TPunchRequest; ANow: UInt64);
var
  AStatus: TStableConnectionStatus;
  AConnection: IStableConnection;
begin
  if FStack.FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus) <> sppNone then
  begin
    if SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) or
      FStack.FRelayNode.HasRelayBinding(ARequest.Candidate) then
      Exit;
    AConnection := FStack.FStableNode.FindConnection(AStatus.Endpoint);
    if Assigned(AConnection) and AConnection.IsVerifiedSource(ARequest.Candidate) then
      Exit;
  end;
  FStack.StartPath(Path, ARequest, ANow);
end;

{作用：为已就绪的转发 Connection 登记后续直连重试。
 使用位置：通讯所有者观察当前连接代次。
 实现方法：使用当前中转绑定和端点，交给寻址模块去重并处理重启后的新代次。
 写入时间：2026-12-14 03:08。}
procedure TP2PStack.TrackRelayedPeer(const AStatus: TStableConnectionStatus);
var
  ARequest: TPunchRequest;
  ASearch: TPeerSearch;
begin
  if not AStatus.StableReady or (PeerPath(StringToGUID(AStatus.PeerId)) <> sppRelay) then
    Exit;
  ARequest := Default(TPunchRequest);
  if not FRelayNode.ReadRelayBinding(AStatus.Endpoint, ARequest.Server, ARequest.Source) then
    Exit;
  ARequest.Candidate := AStatus.Endpoint;
  ARequest.PeerId := StringToGUID(AStatus.PeerId);
  ARequest.Generation := AStatus.Generation;
  ARequest.RouteId := FRelayNode.RouteId(AStatus.Endpoint);
  if FPeerSearches.TryGetValue(ARequest.PeerId, ASearch) and
    SameRelayEndpoint(ASearch.Wan.Server, ARequest.Server) and
    SameRelayEndpoint(ASearch.Wan.Candidate, ARequest.Candidate) then
    ARequest.Alternates := ASearch.Wan.Alternates;
  QueuePath(sppPunched, ARequest);
end;

{作用：兼容只带端点的建连调用。使用位置：调试及显式连接。
 实现方法：缺少对端身份时保留既有转发退路。写入时间：2026-11-29 01:00。}
procedure TP2PStack.TryDirectThenRelay(const ASource, APeer: P2P.Comm.Intf.TPeerEndpoint);
begin
  TryDirectThenRelay(ASource, APeer, TGUID.Empty);
end;

{作用：处理握手结果并调度各目标的下一步。使用位置：通讯所有者轮询。
 实现方法：消费发送线程递交的请求并推进事务。写入时间：2026-11-29 01:00。}
procedure TP2PStack.PumpHolePunch(ANow: UInt64);
var
  ABuffer: TList<TPathEvent>;
  AEvent: TPathEvent;
  AResults: TArray<TPathEvent>;
begin
  ABuffer := FHandshakeResults.LockList;
  try
    AResults := ABuffer.ToArray;
    ABuffer.Clear;
  finally
    FHandshakeResults.UnlockList;
  end;
  for AEvent in AResults do
    try
      HandlePathEvent(AEvent);
    except
      on AError: Exception do
        Log('connect.event_error error=' + AError.ClassName, AEvent.Attempt.Endpoint);
    end;
  RunPathCandidates(ANow);
  FDiscovery.Pump(ANow);
end;

{作用：提交目录或邻居提供的 WAN 实测候选。使用位置：应用回交查询结果。
 实现方法：按优先级分别验证独立 WAN 候选和现有中继上的打洞候选。
 写入时间：2026-12-13 00:20。}
procedure TP2PStack.OfferObservedEndpoint(const APeerId: TGUID;
  const AEndpoint: P2P.Comm.Intf.TPeerEndpoint; AValidFor: UInt64);
var
  AStatus: TStableConnectionStatus;
  APath: TStablePeerPath;
  ANow: UInt64;
begin
  APath := FStableNode.SelectedPath(GUIDToString(APeerId), AStatus);
  // 原端点的目录续查不改变打洞定时。只有新的实测地址才触发提前验证。
  if (APath = sppRelay) and SameRelayEndpoint(AStatus.Endpoint, AEndpoint) then
    Exit;
  if FStableNode.HigherPeerPath(sppWan, APath) then
    TrackCachedWan(APeerId, AEndpoint, False);
  if FStableNode.HigherPeerPath(sppPunched, APath) then
  begin
    ANow := GetTickCount64;
    FDiscovery.OfferObservedEndpoint(APeerId, AEndpoint, ANow, AValidFor);
    if APath <> sppNone then
      TrackRelayedPeer(AStatus);
  end;
end;

{作用：返回原地升级后的实测端点。使用位置：LAN 端点查询的快照。
 实现方法：从寻址模块读取已验证、未到期的端点。写入时间：2026-12-13 00:20。}
function TP2PStack.ReadVerifiedEndpoint(const APeerId: TGUID;
  out AEndpoint: P2P.Comm.Intf.TPeerEndpoint; out AVerifiedAt: UInt64): Boolean;
begin
  Result := FDiscovery.ReadVerifiedEndpoint(APeerId, AEndpoint, AVerifiedAt);
end;

{作用：更新可以转回打洞邀请的目录节点。使用位置：已知节点的会话确认。
 实现方法：将已经验证的实际端点快照交给转发节点。写入时间：2026-12-12 22:21。}
procedure TP2PStack.SetPermittedRelays(const AEndpoints: TArray<P2P.Comm.Intf.TPeerEndpoint>);
begin
  FRelayNode.SetPermittedRelays(AEndpoints);
end;

{作用：判断是否保留中继逻辑端点。使用位置：校验目录查询入口。
 实现方法：委托管理实际出站路由的转发客户端。写入时间：2026-12-12 22:21。}
function TP2PStack.HasRelayBinding(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
begin
  Result := FRelayNode.HasRelayBinding(AEndpoint);
end;

{作用：更新旧配置的默认发现节点。使用位置：通讯所有者选中或释放配置引导节点。
 实现方法：更新默认节点与探测端口，目标已绑定的转发路由继续使用原节点。
 写入时间：2026-12-07 03:48。}
procedure TP2PStack.SetRelayEndpoint(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint);
begin
  FRelayNode.SetRelayEndpoint(AEndpoint);
  FStableNode.SetDiscoveryPort(AEndpoint.Port);
end;

{作用：为指定请求启用转发。使用位置：直连握手未就绪。
 实现方法：保存该服务器看到的映射，并重试原逻辑候选。写入时间：2026-12-07 03:48。}
procedure TP2PStack.TRelayPathStrategy.Start(const ARequest: TPunchRequest; ANow: UInt64);
begin
  FStack.StartPath(Path, ARequest, ANow);
end;

{作用：向独立寻址模块提供路径快照。使用位置：Worker 周期调度与验证。
 实现方法：由组装层读取连接和转发路由，返回值类型。写入时间：2026-12-13 00:20。}
function TP2PStack.ReadDiscoveryPath(const ARequest: TPunchRequest): TDiscoveryPath;
var
  AConnection: IStableConnection;
  AStatus: TStableConnectionStatus;
  APath: TStablePeerPath;
begin
  Result := Default(TDiscoveryPath);
  APath := FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus);
  if (not FStableNode.HigherPeerPath(sppPunched, APath) and (APath <> sppPunched)) or
    ((APath <> sppNone) and not SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate)) then
  begin
    Result.Kind := dpkExpired;
    Exit;
  end;
  AConnection := FStableNode.FindConnection(ARequest.Candidate);
  if not Assigned(AConnection) then
    Exit;
  Result.RouteId := FRelayNode.RouteId(ARequest.Candidate);
  if ((ARequest.RouteId <> 0) and (Result.RouteId <> ARequest.RouteId)) or
    not FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server) then
  begin
    Result.Kind := dpkExpired;
    Exit;
  end;
  Result.Kind := dpkConnecting;
  Result.Generation := AConnection.InboundId;
  Result.CheckDelay := Min(UInt64(PUNCH_DIRECT_CHECK_MS),
    UInt64(FStableNode.HeartbeatInterval(ARequest.Candidate)));
  if AConnection.StableReady and SameText(AConnection.PeerId, GUIDToString(ARequest.PeerId)) then
  begin
    Result.Kind := dpkReady;
    Result.VerifiedSource := (ARequest.Verified.Port <> 0) and
      AConnection.IsVerifiedSource(ARequest.Verified);
  end;
end;

{作用：对现有连接应用已验证端点。使用位置：独立寻址模块的结果回调。
 实现方法：复核当前代次，由 Stable 接管入站别名并修改原路由的发送出口。
 写入时间：2026-12-13 00:20。}
function TP2PStack.ApplyVerifiedRoute(const ARequest: TPunchRequest; AGeneration: UInt64): Boolean;
var
  AConnection: IStableConnection;
  AStatus: TStableConnectionStatus;
  APath: TStablePeerPath;
  AKey: string;
  ARouteId: UInt64;
begin
  Result := False;
  APath := FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus);
  if (APath = sppNone) or (not FStableNode.HigherPeerPath(sppPunched, APath) and
      ((APath <> sppPunched) or (ARequest.DirectUntil = 0))) or
    (AStatus.Generation <> AGeneration) or not SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) then
    Exit;
  AConnection := FStableNode.FindConnection(ARequest.Candidate);
  ARouteId := FRelayNode.RouteId(ARequest.Candidate);
  if ((ARequest.RouteId <> 0) and (ARequest.RouteId <> ARouteId)) or
    not Assigned(AConnection) or not AConnection.StableReady or
    (AConnection.InboundId <> AGeneration) or
    not SameText(AConnection.PeerId, GUIDToString(ARequest.PeerId)) or
    not FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server) or
    not FStableNode.RegisterVerifiedSource(AConnection, AGeneration, ARequest.Verified) then
    Exit;
  if not FRelayNode.SwitchToDirect(ARequest.Candidate, ARequest.Verified, ARouteId) then
  begin
    FStableNode.RevokeVerifiedSource(AConnection, AGeneration, ARequest.Verified);
    Exit;
  end;
  if ARequest.DirectUntil = 0 then
    Log('punch.route_direct inbound=' + UIntToStr(AGeneration), ARequest.Verified);
  AKey := ARequest.Candidate.IP + ':' + IntToStr(ARequest.Candidate.Port);
  TMonitor.Enter(FVerifiedPunch);
  try
    FVerifiedPunch.AddOrSetValue(AKey, True);
  finally
    TMonitor.Exit(FVerifiedPunch);
  end;
  if ARequest.DirectUntil = 0 then
    Machine(ARequest.PeerId).SwitchRoute(sppPunched);
  Result := True;
end;

{作用：恢复原 Connection 的中继出口。使用位置：直连复核失败。
 实现方法：保留原连接，清除显示用的打洞结果。写入时间：2026-12-13 00:20。}
procedure TP2PStack.RestoreDiscoveryRelay(const ARequest: TPunchRequest);
var
  AStatus: TStableConnectionStatus;
  AConnection: IStableConnection;
  ARestored: Boolean;
begin
  if (FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus) <> sppPunched) or
    (AStatus.Generation <> ARequest.Generation) or
    not SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) then
    Exit;
  AConnection := FStableNode.FindConnection(ARequest.Candidate);
  if not Assigned(AConnection) or (AConnection.InboundId <> ARequest.Generation) then
    Exit;
  ARestored := FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server) and
    FRelayNode.RestoreRelay(ARequest.Candidate, ARequest.RouteId);
  FStableNode.RevokeVerifiedSource(AConnection, ARequest.Generation, ARequest.Verified);
  TMonitor.Enter(FVerifiedPunch);
  try
    FVerifiedPunch.Remove(ARequest.Candidate.IP + ':' + IntToStr(ARequest.Candidate.Port));
  finally
    TMonitor.Exit(FVerifiedPunch);
  end;
  if not ARestored then
  begin
    Log('punch.relay_unavailable', ARequest.Candidate);
    AConnection.CloseEpoch(ARequest.Generation, AStatus.RemoteGeneration);
    Exit;
  end;
  Machine(ARequest.PeerId).SwitchRoute(sppRelay);
  Log('punch.relay_restored', ARequest.Candidate);
end;

{作用：记录连接状态变化。使用位置：连接超时或路径切换。
 实现方法：将端点和阶段交给应用日志。写入时间：2026-11-29 02:15。}
procedure TP2PStack.Log(const AEvent: string; const AEndpoint: P2P.Comm.Intf.TPeerEndpoint);
begin
  if Assigned(FOnConnectionLog) then
    FOnConnectionLog(Format('%s endpoint=%s:%d', [AEvent, AEndpoint.IP, AEndpoint.Port]));
end;

{作用：记录 Connection 的握手拒绝原因。使用位置：Stable 将拒绝原因交回通讯栈。
 实现方法：直接提交带握手头元数据的连接日志。写入时间：2026-12-12 16:28。}
procedure TP2PStack.LogHandshakeReject(const APeer, ALine: string);
begin
  if Assigned(FOnConnectionLog) then
    FOnConnectionLog(ALine);
end;

{作用：读取已验证直连的来源。使用位置：联系人视图快照。
 实现方法：在短锁内按实际端点查询。写入时间：2026-11-29 01:00。}
function TP2PStack.IsHolePunched(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
begin
  TMonitor.Enter(FVerifiedPunch);
  try
    Result := FVerifiedPunch.ContainsKey(AEndpoint.IP + ':' + IntToStr(AEndpoint.Port));
  finally
    TMonitor.Exit(FVerifiedPunch);
  end;
end;

{作用：接收握手归属变更和结束。使用位置：UDP 或 Stable 发送线程。
 实现方法：只追加值记录，不操作主路径和路由。写入时间：2026-12-31 20:14。}
procedure TP2PStack.PostPathEvent(const AEvent: TPathEvent);
begin
  FHandshakeResults.Add(AEvent);
end;

{作用：结算本次握手。使用位置：Worker 消费结束事件或独立期限到达。
 实现方法：按尝试编号和映射标识释放，失败后立即交给状态机。写入时间：2026-12-31 20:14。}
procedure TP2PStack.FinishPath(ASearch: TPeerSearch; ANow: UInt64);
var
  ACurrent: TPathAttempt;
  AServer: IStableConnection;
  AValid: Boolean;
begin
  FAttemptOwners.Remove(ASearch.Active.Id);
  if (ASearch.Active.RouteId <> 0) and
    (not FStableNode.CurrentAttempt(ASearch.Active.Endpoint, ACurrent) or
    (ACurrent.Id = ASearch.Active.Id)) then
    FRelayNode.ReleaseRoute(ASearch.Active.Endpoint, ASearch.Active.RouteId);
  AValid := True;
  if ASearch.Wan.ServerGeneration <> 0 then
  begin
    AServer := FStableNode.FindConnection(ASearch.Wan.Server);
    AValid := Assigned(AServer) and AServer.StableReady and
      (AServer.InboundId = ASearch.Wan.ServerGeneration) and (ANow < ASearch.Wan.MappingUntil);
  end;
  ASearch.Finish(ANow, AValid);
  FPathWork.AddOrSetValue(ASearch.PeerId, 0);
end;

{作用：关联路径执行器和当前的握手。使用位置：WAN 及转发首次提交。
 实现方法：绑定路由后立即发包，套接字或映射被拒绝时同步结算。写入时间：2026-12-31 20:14。}
procedure TP2PStack.StartPath(APath: TStablePeerPath; const ARequest: TPunchRequest; ANow: UInt64);
var
  ASearch: TPeerSearch;
  AAttempt, ACurrent: TPathAttempt;
  AServer: IStableConnection;
  ARouteId, APreviousRoute: UInt64;
  AOwner: TGUID;
  AAccepted: Boolean;
begin
  ASearch := Machine(ARequest.PeerId);
  if ASearch.Active.Id <> 0 then
    FAttemptOwners.Remove(ASearch.Active.Id);
  ARouteId := 0;
  APreviousRoute := FRelayNode.RouteId(ARequest.Candidate);
  AAccepted := not (FStableNode.CurrentAttempt(ARequest.Candidate, ACurrent) and
    FAttemptOwners.TryGetValue(ACurrent.Id, AOwner) and not IsEqualGUID(AOwner, ARequest.PeerId));
  if AAccepted and (APath = sppRelay) then
  begin
    if ARequest.ServerGeneration <> 0 then
    begin
      AServer := FStableNode.FindConnection(ARequest.Server);
      AAccepted := Assigned(AServer) and AServer.StableReady and
        (AServer.InboundId = ARequest.ServerGeneration) and (ANow < ARequest.MappingUntil);
    end;
    if AAccepted then
    begin
      ARouteId := FRelayNode.BindRoute(ARequest.Server, ARequest.Source, ARequest.Candidate,
        APreviousRoute);
      AAccepted := (ARouteId <> 0) and FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server)
        and IsRelayed(ARequest.Candidate);
    end;
  end;
  if AAccepted then
    try
      AAccepted := FStableNode.BeginPath(ARequest.Candidate, ARequest.Server, ARouteId, AAttempt);
    except
      on E: Exception do
      begin
        AAccepted := False;
        Log('connect.submit_error peer=' + GUIDToString(ARequest.PeerId) +
          ' error=' + E.ClassName, ARequest.Candidate);
      end;
    end;
  if not AAccepted then
  begin
    if ARouteId <> APreviousRoute then
      FRelayNode.ReleaseRoute(ARequest.Candidate, ARouteId);
    ASearch.Started(APath, Default(TPathAttempt), ARequest, ANow);
    FinishPath(ASearch, ANow);
    Log('connect.rejected peer=' + GUIDToString(ARequest.PeerId), ARequest.Candidate);
    Exit;
  end;
  ASearch.Started(APath, AAttempt, ARequest, ANow);
  FAttemptOwners.AddOrSetValue(AAttempt.Id, ARequest.PeerId);
  if APath = sppRelay then
    Log('relay.selected server=' + ARequest.Server.IP + ':' + IntToStr(ARequest.Server.Port) +
      ' attempt=' + UIntToStr(AAttempt.Id) + ' route=' + UIntToStr(ARouteId), ARequest.Candidate)
  else
    Log('direct.candidate peer=' + GUIDToString(ARequest.PeerId) +
      ' attempt=' + UIntToStr(AAttempt.Id), ARequest.Candidate);
end;

{作用：防止迟到结束通知撤销新握手。使用位置：Worker 消费稳定传输事件。
 实现方法：先按尝试和目标匹配，入站转发只接管同一旧尝试，过期结果不能操作新路由。
 写入时间：2026-12-31 20:14。}
procedure TP2PStack.HandlePathEvent(const AEvent: TPathEvent);
var
  AOwner: TGUID;
  ASearch: TPeerSearch;
  ACurrent: TPathAttempt;
  AAttempt: TPathAttempt;
  ARequest: TPunchRequest;
  AKey: string;
begin
  AAttempt := AEvent.Attempt;
  if AEvent.Kind = pekTransferred then
  begin
    if not FAttemptOwners.TryGetValue(AEvent.PreviousId, AOwner) or
      not FPeerSearches.TryGetValue(AOwner, ASearch) or
      (ASearch.Active.Id <> AEvent.PreviousId) or (AAttempt.RouteId = 0) then
      Exit;
    FAttemptOwners.Remove(AEvent.PreviousId);
    ARequest := ASearch.Wan;
    FRelayNode.ReadRelayBinding(AAttempt.Endpoint, ARequest.Server, ARequest.Source);
    ASearch.Started(sppRelay, AAttempt, ARequest, GetTickCount64);
    FAttemptOwners.AddOrSetValue(AAttempt.Id, AOwner);
    FPathWork.AddOrSetValue(AOwner, 0);
    Log('relay.accepted attempt=' + UIntToStr(AAttempt.Id) +
      ' previous=' + UIntToStr(AEvent.PreviousId), AAttempt.Endpoint);
    Exit;
  end;
  if not FStableNode.CurrentAttempt(AAttempt.Endpoint, ACurrent) or (ACurrent.Id = AAttempt.Id) then
  begin
    if FRelayNode.ReleaseRoute(AAttempt.Endpoint, AAttempt.RouteId) then
    begin
      AKey := AAttempt.Endpoint.IP + ':' + IntToStr(AAttempt.Endpoint.Port);
      TMonitor.Enter(FVerifiedPunch);
      try
        FVerifiedPunch.Remove(AKey);
      finally
        TMonitor.Exit(FVerifiedPunch);
      end;
    end;
  end;
  if not FAttemptOwners.TryGetValue(AAttempt.Id, AOwner) or
    not FPeerSearches.TryGetValue(AOwner, ASearch) or (ASearch.Active.Id <> AAttempt.Id) then
    Exit;
  if AEvent.Kind = pekTimeout then
    if ASearch.ActivePath = sppRelay then
      Log('relay.handshake_timeout attempt=' + UIntToStr(AAttempt.Id), AAttempt.Endpoint)
    else
      Log('direct.handshake_timeout peer=' + GUIDToString(AOwner), AAttempt.Endpoint);
  FinishPath(ASearch, GetTickCount64);
end;

{作用：查询一个端点的转发状态。使用位置：应用生成状态快照。
 实现方法：交给负责出站选路的转发客户端。写入时间：2026-11-29 00:00。}
function TP2PStack.IsRelayed(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
begin
  Result := FRelayNode.HasRoute(AEndpoint);
end;

{作用：在业务接收 Pin 接好后启动 Connection 主链路。
 使用位置：应用完成会话和文件节点组装时。
 实现方法：让 Stable 为后续候选端点和陌生端点启动专属发送线程。
 写入时间：2026-11-18 21:43。}
procedure TP2PStack.ActivateConnections;
begin
  FStableNode.ActivateConnectionPath;
end;

{作用：在网络可用时主动通知对端。使用位置：应用正常退出。
 实现方法：启动调度线程的退出阶段并统一限时等待。写入时间：2026-12-31 00:24。}
procedure TP2PStack.NotifyDisconnect;
begin
  if Assigned(FStableNode) then
  begin
    FStableNode.BeginDisconnect;
    FStableNode.WaitForDisconnect;
  end;
end;

{作用：在解除 Pin 前停止全部 Connection 发送线程。
 使用位置：应用和 Stack 停机时。
 实现方法：委托 Stable 关闭连接，重复调用保持安全。
 写入时间：2026-11-18 21:43。}
procedure TP2PStack.ShutdownConnections;
var
  ASearch: TPeerSearch;
begin
  if Assigned(FPeerSearches) then
    for ASearch in FPeerSearches.Values do
      ASearch.Stop;
  if FStableNode <> nil then
    FStableNode.ShutdownConnectionPath;
end;

{作用：拆除外侧 Pin 并释放通讯节点。
 使用位置：应用停止并解除业务回调之后。
 实现方法：先断开接口引用环，再释放 Stable、连接适配层、UDP 和对象池。
 写入时间：2026-11-18 01:46（补注）。}
destructor TP2PStack.Destroy;
begin
  ShutdownConnections;
  if Assigned(FTransport) then
  begin
    FTransport.StopSending;
    FTransport.ReceiveOutPin := nil;
  end;
  if FStableNode <> nil then
  begin
    FStableNode.SendOutPin := nil;
    FStableNode.ReceiveOutPin := nil;
    FStableNode.Events := nil;
  end;
  if Assigned(FRelayNode) then
  begin
    FRelayNode.SendOutPin := nil;
    FRelayNode.ReceiveOutPin := nil;
  end;
  FRelayLifetime := nil;
  FTransport := nil;
  FNetwork := nil;
  FDeliveredChannelsPool := nil;
  FDiscovery.Free;
  FPathStrategies.Free;
  FPathWork.Free;
  FPeerSearches.Free;
  FHandshakeResults.Free;
  FVerifiedPunch.Free;
  FAttemptOwners.Free;
  FPool := nil;
  inherited Destroy;
end;

end.
