unit P2P.Stack;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Comm.Intf, P2P.Udp.Intf, P2P.Settings,
  P2P.Connection.Intf, P2P.Stable.Intf, P2P.StableConnection.Intf, P2P.StableDeliveryChannels.Intf,
  P2P.StableTransport, P2P.UdpTransport, P2P.Relay.Client, P2P.HolePunch, P2P.Discovery,
  P2P.Peer.Intf, P2P.PeerList;

type
  TCachedWanTimeout = procedure(const APeerId: TGUID; const AEndpoint: TPeerEndpoint) of object;
  TPeerPathDiscovery = procedure of object;
  TPeerLanFound = procedure(const APeerId: TGUID; const AName: string;
    const AEndpoint: TPeerEndpoint) of object;
  TPeerConnectionPhase = (pcpDiscoveringLan, pcpConnectingWan, pcpPunchingWan,
    pcpConnectingPunchedWan, pcpConnectingRelay, pcpLanDirect, pcpWanDirect,
    pcpPunchedDirect, pcpRelayed);

  TP2PStack = class
  private type
    TPeerSearch = record
      Lan: TPeerEndpoint;
      CachedWanPending: TPeerEndpoint;
      Wan: TPunchRequest;
      Round: UInt64;
      Phase: TPeerConnectionPhase;
      Pending: array[TStablePeerPath] of TPunchRequest;
      HoldUntil: array[TStablePeerPath] of UInt64;
    end;
    THandshakeAttempt = record
      Path: TStablePeerPath;
      Endpoint: TPeerEndpoint;
      Request: TPunchRequest;
    end;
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
      procedure HandshakeEnded(const ARequest: TPunchRequest); virtual;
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
      procedure HandshakeEnded(const ARequest: TPunchRequest); override;
      procedure SelectionChanged(const APeerId: TGUID; ASelected: TStablePeerPath;
        const AEndpoint: TPeerEndpoint; APathLost: Boolean); override;
    end;
    TPunchPathStrategy = class(TPathStrategy)
    private
      procedure StartInitial(const ARequest: TPunchRequest; ANow: UInt64);
    public
      function Matches(const AStatus: TStableConnectionStatus): Boolean; override;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); override;
      procedure HandshakeEnded(const ARequest: TPunchRequest); override;
      procedure InitialResult(const ARequest: TPunchRequest);
      procedure SelectionChanged(const APeerId: TGUID; ASelected: TStablePeerPath;
        const AEndpoint: TPeerEndpoint; APathLost: Boolean); override;
    end;
    TRelayPathStrategy = class(TPathStrategy)
    public
      procedure HandshakeEnded(const ARequest: TPunchRequest); override;
      function Matches(const AStatus: TStableConnectionStatus): Boolean; override;
      procedure Start(const ARequest: TPunchRequest; ANow: UInt64); override;
    end;
  private
    FPool: ICommDataPool;
    FDeliveredChannelsPool: IDeliveredChannelsPool;
    FTransport: IUdpTransport;
    FUdpNode: TUdpTransport;
    FNetwork: IConnections;
    FLocalPeer: IPeer;
    FStableNode: TStableTransport;
    FRelayNode: TRelayClient;
    FRelayLifetime: ICommReceiver;
    FDiscovery: TPeerDiscovery;
    FFallback: TDictionary<string, THandshakeAttempt>;
    FVerifiedPunch: TDictionary<string, Boolean>;
    FHandshakeResults: TThreadList<THandshakeAttempt>;
    // 仅由通讯 Worker 写入和读取，发送线程只提交原请求快照。
    FPeerSearches: TDictionary<TGUID, TPeerSearch>;
    FPathStrategies: TObjectList<TPathStrategy>;
    FPathWork: TDictionary<TGUID, UInt64>;
    FOnLanDiscoveryStarted, FOnWanDiscovery: TPeerPathDiscovery;
    FOnLanFound: TPeerLanFound;
    FOnConnectionLog: TConnectionLogEvent;
    FOnCachedWanTimeout: TCachedWanTimeout;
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
    procedure TrackHandshake(APath: TStablePeerPath; const AEndpoint: TPeerEndpoint;
      const ARequest: TPunchRequest);
    function PeerPath(const APeerId: TGUID): TStablePeerPath;
    procedure ChangePhase(const APeerId: TGUID; APhase: TPeerConnectionPhase;
      AAdvanceRound: Boolean = False);
    procedure PathSelected(const AStatus: TStableConnectionStatus);
    function MayAcceptPunch(const APeerId: TGUID): Boolean;
    function CurrentSearch(const ARequest: TPunchRequest): Boolean;
    procedure Log(const AEvent: string; const AEndpoint: P2P.Comm.Intf.TPeerEndpoint);
    procedure LogHandshakeReject(const APeer, ALine: string);
    procedure ConnectionEnded(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint;
      AHandshakeTimeout: Boolean);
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
      ADirectFailed: Boolean = False); overload;
    procedure TrackCachedWan(const APeerId: TGUID; const AEndpoint: TPeerEndpoint;
      ALookupOnFailure: Boolean = True; AStartupCache: Boolean = False);
    procedure AddLanCandidate(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
    procedure DiscoverPaths;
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
    property OnCachedWanTimeout: TCachedWanTimeout write FOnCachedWanTimeout;
    property OnWanRecovery: TCachedWanTimeout write FOnWanRecovery;
    property OnRelayRefresh: TDiscoveryRelayRefresh write SetRelayRefresh;
    property OnLanDiscoveryStarted: TPeerPathDiscovery write FOnLanDiscoveryStarted;
    property OnLanFound: TPeerLanFound write FOnLanFound;
    property OnWanDiscovery: TPeerPathDiscovery write FOnWanDiscovery;
    function IsRelayed(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint): Boolean;
    procedure ActivateConnections;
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
  LAN_CANDIDATE_WAIT_MS = 4000;
  LAN_REQUEST = 7;
  LAN_RESPONSE = 8;
  LAN_PORT_COUNT = 20;
  LAN_DISCOVERY_INTERVAL_MS = 10000;
  LAN_NAME_LIMIT = 480;
  LAN_RECEIVE_BATCH = 32;

type
  TLanDiscoveryHeader = packed record
    Connection: TConnectionHeader;
    PeerId: TGUID;
  end;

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

{作用：向原策略交还握手失败。使用位置：通讯 Worker 消费队列。
 实现方法：无后续策略的路径由常规发现重试。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPathStrategy.HandshakeEnded(const ARequest: TPunchRequest);
begin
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
 实现方法：写入标准连接头、请求标识、本机 GUID 和 UTF-8 名称。
 写入时间：2026-11-25 12:00。}
procedure TP2PStack.TLanPathStrategy.SendDiscovery(AKind: Byte; AToken: UInt64;
  const ATarget: TPeerEndpoint);
var
  AHeader: TLanDiscoveryHeader;
  ABytes, AName: TBytes;
  AData: ICommData;
begin
  AHeader.Connection.Version := ProtocolVersion;
  AHeader.Connection.Kind := AKind;
  AHeader.Connection.Target := AToken;
  AHeader.PeerId := FLocalId;
  AName := TEncoding.UTF8.GetBytes(FStack.FLocalPeer.Profile.Name);
  SetLength(ABytes, SizeOf(AHeader) + Length(AName));
  Move(AHeader, ABytes[0], SizeOf(AHeader));
  if Length(AName) > 0 then
    Move(AName[0], ABytes[SizeOf(AHeader)], Length(AName));
  AData := FStack.DataPool.Acquire;
  AData.Endpoint := ATarget;
  AData.SetPayload(ABytes);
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
    SendDiscovery(LAN_REQUEST, FDiscoveryToken, ATarget);
    APort := FPort + AIndex;
    if (APort <= High(Word)) and
      ((APort < DEFAULT_UDP_PORT) or (APort >= DEFAULT_UDP_PORT + LAN_PORT_COUNT)) then
    begin
      ATarget.Port := APort;
      SendDiscovery(LAN_REQUEST, FDiscoveryToken, ATarget);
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
  AName: string;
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
    BroadcastCandidates;
  end;
  for AIndex := 1 to LAN_RECEIVE_BATCH do
  begin
    if not FStack.UdpNode.TakeLanPacket(AData) then
      Break;
    AData.BorrowPayload(ABytes, AOffset, ACount);
    if (ACount < SizeOf(AHeader)) or (ACount > SizeOf(AHeader) + LAN_NAME_LIMIT) then
      Continue;
    Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
    if IsEqualGUID(AHeader.PeerId, FLocalId) or IsEqualGUID(AHeader.PeerId, TGUID.Empty) then
      Continue;
    if AHeader.Connection.Kind = LAN_REQUEST then
      SendDiscovery(LAN_RESPONSE, AHeader.Connection.Target, AData.Endpoint)
    else if (FDiscoveryToken <> 0) and (AHeader.Connection.Target = FDiscoveryToken) and
      FStack.CanTryPath(AHeader.PeerId, Path) then
    begin
      AName := TEncoding.UTF8.GetString(ABytes, AOffset + SizeOf(AHeader), ACount - SizeOf(AHeader));
      if Length(AName) > 120 then
        Continue;
      FStack.AddLanCandidate(AHeader.PeerId, AData.Endpoint);
      if Assigned(FStack.FOnLanFound) then
        FStack.FOnLanFound(AHeader.PeerId, AName, AData.Endpoint);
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
    ASearch.HoldUntil[Path] := ANow + LAN_CANDIDATE_WAIT_MS;
    FStack.FPeerSearches[ARequest.PeerId] := ASearch;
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
    ASearch.HoldUntil[Path] := 0;
    FStack.FPeerSearches[APeerId] := ASearch;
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
var
  ASearch: TPeerSearch;
begin
  Result := inherited CanDiscover(APeerId) and
    (not FStack.FPeerSearches.TryGetValue(APeerId, ASearch) or (ASearch.CachedWanPending.Port = 0));
end;

{作用：处理普通 WAN 验证超时。使用位置：发送线程回报端点握手结果后。
 实现方法：缺少路径时补查目录地址或提交打洞候选。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TWanPathStrategy.HandshakeEnded(const ARequest: TPunchRequest);
var
  ASearch: TPeerSearch;
begin
  if FStack.FPeerSearches.TryGetValue(ARequest.PeerId, ASearch) and
    SameRelayEndpoint(ASearch.CachedWanPending, ARequest.Candidate) then
  begin
    ASearch.CachedWanPending := Default(TPeerEndpoint);
    FStack.FPeerSearches[ARequest.PeerId] := ASearch;
  end;
  if FStack.PeerPath(ARequest.PeerId) <> sppNone then
    Exit;
  if ARequest.Server.Port <> 0 then
    FStack.QueuePath(sppPunched, ARequest)
  else if ARequest.LookupOnFailure and Assigned(FStack.FOnCachedWanTimeout) then
    FStack.FOnCachedWanTimeout(ARequest.PeerId, ARequest.Candidate);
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
  if (ASelected <> sppNone) and (ASearch.CachedWanPending.Port <> 0) then
  begin
    ASearch.CachedWanPending := Default(TPeerEndpoint);
    FStack.FPeerSearches[APeerId] := ASearch;
  end;
  if APathLost then
  begin
    ARequest := ASearch.Pending[Path];
    if ARequest.Candidate.Port = 0 then
      ARequest := ASearch.Wan;
    ASearch.CachedWanPending := ARequest.Candidate;
    FStack.FPeerSearches[APeerId] := ASearch;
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

{作用：推进首次互探或中继上的原地升级。使用位置：调度器选中打洞候选。
 实现方法：使用选定代次的中继绑定，初次连接使用独立打洞事务。
 写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPunchPathStrategy.Start(const ARequest: TPunchRequest; ANow: UInt64);
var
  AStatus: TStableConnectionStatus;
begin
  if ARequest.Generation = 0 then
    StartInitial(ARequest, ANow)
  else if (FStack.FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus) <> sppNone) and
    (AStatus.Generation = ARequest.Generation) and SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) then
    FStack.FDiscovery.BeginRelayCheck(ARequest, ANow, False);
end;

{作用：处理实测端点的 Stable 握手超时。使用位置：首次打洞验证之后。
 实现方法：仍未建立连接时将可用中继提交给下一策略。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TPunchPathStrategy.HandshakeEnded(const ARequest: TPunchRequest);
begin
  if FStack.PeerPath(ARequest.PeerId) <> sppNone then
    Exit;
  if ARequest.Server.Port <> 0 then
    FStack.QueuePath(sppRelay, ARequest)
  else
    FStack.ChangePhase(ARequest.PeerId, pcpDiscoveringLan);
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

{作用：确认未就绪的中继建连已失败。使用位置：收到握手失败结果后。
 实现方法：映射退出后重新进入可寻址状态。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TRelayPathStrategy.HandshakeEnded(const ARequest: TPunchRequest);
begin
  if (FStack.PeerPhase(ARequest.PeerId) = pcpConnectingRelay) and not FStack.IsRelayed(ARequest.Candidate) then
    FStack.ChangePhase(ARequest.PeerId, pcpDiscoveringLan);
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
  APunchStrategy: TPunchPathStrategy;
  AUseSharedSettings: Boolean;
begin
  inherited Create;
  AUseSharedSettings := not Assigned(ASettings);
  if AUseSharedSettings then
    ASettings := NetelSettings;
  if not Assigned(APeers) then
    APeers := TPeerList.Instance;
  FLocalPeer := APeers.Ensure(AId, Default(TPeerEndpoint), False);

  FFallback := TDictionary<string, THandshakeAttempt>.Create;
  FVerifiedPunch := TDictionary<string, Boolean>.Create;
  FHandshakeResults := TThreadList<THandshakeAttempt>.Create;
  FHandshakeResults.Duplicates := dupAccept;
  FPeerSearches := TDictionary<TGUID, TPeerSearch>.Create;
  FPathWork := TDictionary<TGUID, UInt64>.Create;
  // 这张表从高到低排列，同时提供调度器所执行的策略实例。
  FPathStrategies := TObjectList<TPathStrategy>.Create;
  FPathStrategies.Add(TLanPathStrategy.Create(Self, StringToGUID(AId), ASettings.Port));
  FPathStrategies.Add(TWanPathStrategy.Create(Self, sppWan, pcpWanDirect));
  APunchStrategy := TPunchPathStrategy.Create(Self, sppPunched, pcpPunchedDirect);
  FPathStrategies.Add(APunchStrategy);
  FPathStrategies.Add(TRelayPathStrategy.Create(Self, sppRelay, pcpRelayed));
  FDiscovery := TPeerDiscovery.Create(StringToGUID(AId), FLocalPeer,
    ReadDiscoveryPath, ApplyVerifiedRoute, RestoreDiscoveryRelay);
  FDiscovery.OnInitialResult := APunchStrategy.InitialResult;
  FDiscovery.HolePunch.OnRelayOfferAllowed := MayAcceptPunch;
  FPool := TCommDataPool.Create;
  FDeliveredChannelsPool := TDeliveredChannelsPool.Create;
  FStableNode := TStableTransport.Create(FPool, AClock, FDeliveredChannelsPool, APeers);
  FDiscovery.HolePunch.OnSocket := FStableNode.SocketForPath;
  FStableNode.OnHandshakeReject := LogHandshakeReject;
  FNetwork := FStableNode;
  FStableNode.OnConnectionEnded := ConnectionEnded;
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
  FStableNode.ConfigureConnectionHandshake(AId, ASettings.Name,
    GUIDToString(ABootId));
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
 实现方法：保存同一服务器的映射，尝试已知端点，失败后同时启用转发和互探。
 写入时间：2026-12-12 16:50。}
procedure TP2PStack.TryDirectThenRelay(
  const AServer, ASource, APeer: P2P.Comm.Intf.TPeerEndpoint; const APeerId: TGUID;
  const ABootId: string; AAgeMs: Integer; ADirectFailed: Boolean);
var
  ARequest: TPunchRequest;
begin
  ARequest := Default(TPunchRequest);
  ARequest.Server := AServer;
  ARequest.Source := ASource;
  ARequest.Candidate := APeer;
  ARequest.PeerId := APeerId;
  ARequest.Alternates := FDiscovery.PredictEndpoints(ARequest, ABootId, AAgeMs);
  if ADirectFailed then
    QueuePath(sppPunched, ARequest)
  else
    QueuePath(sppWan, ARequest);
end;

{作用：关联好友的缓存公网候选和超时回调。
 使用位置：通讯所有者恢复本地 Peer 表。
 实现方法：保存不含中转参数的回退条目，等待实际握手超时再查询目录。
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
  ARequest.LookupOnFailure := ALookupOnFailure;
  if AStartupCache and CanTryPath(APeerId, sppWan) then
  begin
    FPeerSearches.TryGetValue(APeerId, ASearch);
    ASearch.CachedWanPending := AEndpoint;
    ASearch.Wan := ARequest;
    FPeerSearches.AddOrSetValue(APeerId, ASearch);
  end;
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
  FPeerSearches.TryGetValue(ARequest.PeerId, ASearch);
  ASearch.Pending[APath] := ARequest;
  FPeerSearches.AddOrSetValue(ARequest.PeerId, ASearch);
  FPathWork.AddOrSetValue(ARequest.PeerId, 0);
end;

{作用：关联待完成握手的策略和快照。使用位置：策略启动直连尝试。
 实现方法：向发送线程可消费的端点索引登记不可变请求。写入时间：2026-12-18 23:38。}
procedure TP2PStack.TrackHandshake(APath: TStablePeerPath; const AEndpoint: TPeerEndpoint;
  const ARequest: TPunchRequest);
var
  AAttempt: THandshakeAttempt;
begin
  AAttempt.Path := APath;
  AAttempt.Endpoint := AEndpoint;
  AAttempt.Request := ARequest;
  TMonitor.Enter(FFallback);
  try
    FFallback.AddOrSetValue(AEndpoint.IP + ':' + IntToStr(AEndpoint.Port), AAttempt);
  finally
    TMonitor.Exit(FFallback);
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
  ARequest: TPunchRequest;
  AStrategy: TPathStrategy;
  AHoldUntil, AWaitUntil: UInt64;
begin
  for AId in FPathWork.Keys.ToArray do
  begin
    if ANow < FPathWork[AId] then
      Continue;
    FPathWork.Remove(AId);
    AHoldUntil := 0;
    AWaitUntil := 0;
    for AStrategy in FPathStrategies do
    begin
      ASearch := FPeerSearches[AId];
      ARequest := ASearch.Pending[AStrategy.Path];
      if ARequest.Candidate.Port <> 0 then
      begin
        if ANow >= AHoldUntil then
        begin
          ASearch.Pending[AStrategy.Path] := Default(TPunchRequest);
          FPeerSearches[AId] := ASearch;
          if CanTryPath(AId, AStrategy.Path) then
            AStrategy.Start(ARequest, ANow);
        end
        else if AWaitUntil = 0 then
          AWaitUntil := AHoldUntil;
      end;
      if (PeerPath(AId) = sppNone) and CanTryPath(AId, AStrategy.Path) then
      begin
        ASearch := FPeerSearches[AId];
        AHoldUntil := Max(AHoldUntil, ASearch.HoldUntil[AStrategy.Path]);
      end;
    end;
    if (AWaitUntil <> 0) and not FPathWork.ContainsKey(AId) then
      FPathWork.Add(AId, AWaitUntil);
  end;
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
  if FPeerSearches.TryGetValue(APeerId, ASearch) then
    Result := ASearch.Phase;
end;

{作用：提交逐 Peer 的状态迁移。使用位置：通讯 Worker 处理路径与任务结果。
 实现方法：同时更新状态和用于使旧异步结果失效的轮次。
 写入时间：2026-12-18 23:12。}
procedure TP2PStack.ChangePhase(const APeerId: TGUID; APhase: TPeerConnectionPhase;
  AAdvanceRound: Boolean);
var
  ASearch: TPeerSearch;
begin
  FPeerSearches.TryGetValue(APeerId, ASearch);
  ASearch.Phase := APhase;
  if AAdvanceRound then
    Inc(ASearch.Round);
  FPeerSearches.AddOrSetValue(APeerId, ASearch);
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
  AKey: string;
  AAttempt: THandshakeAttempt;
  ACancelled: TArray<TPeerEndpoint>;
  AEndpoint: TPeerEndpoint;
  AStrategy: TPathStrategy;
  APreviousPhase: TPeerConnectionPhase;
  APathLost: Boolean;
begin
  if AStatus.Online and not AStatus.StableReady then
    Exit;
  APeerId := StringToGUID(AStatus.PeerId);
  APath := sppNone;
  if AStatus.Online then
    APath := ClassifyPath(AStatus);
  APathLost := False;
  if not AStatus.Online then
  begin
    APreviousPhase := PeerPhase(APeerId);
    for AStrategy in FPathStrategies do
      if AStrategy.ReadyPhase = APreviousPhase then
      begin
        APathLost := True;
        Break;
      end;
  end;
  ChangePhase(APeerId, ReadyPhase(APath), (APath <> sppNone) or APathLost);
  ASearch := FPeerSearches[APeerId];
  for AStrategy in FPathStrategies do
    if not FStableNode.HigherPeerPath(AStrategy.Path, APath) then
    begin
      ASearch.Pending[AStrategy.Path] := Default(TPunchRequest);
      ASearch.HoldUntil[AStrategy.Path] := 0;
    end;
  FPeerSearches[APeerId] := ASearch;
  if APath <> sppNone then
  begin
    TMonitor.Enter(FFallback);
    try
      for AKey in FFallback.Keys.ToArray do
      begin
        AAttempt := FFallback[AKey];
        if IsEqualGUID(AAttempt.Request.PeerId, APeerId) and
          not FStableNode.HigherPeerPath(AAttempt.Path, APath) then
        begin
          ACancelled := ACancelled + [AAttempt.Endpoint];
          FFallback.Remove(AKey);
        end;
      end;
    finally
      TMonitor.Exit(FFallback);
    end;
    for AEndpoint in ACancelled do
      CancelCandidate(AEndpoint, AStatus.Endpoint);
  end;
  for AStrategy in FPathStrategies do
    AStrategy.SelectionChanged(APeerId, APath, AStatus.Endpoint, APathLost);
  FPathWork.AddOrSetValue(APeerId, 0);
end;

{作用：判断是否仍接受候选打洞邀请。使用位置：独立打洞报文入站。
 实现方法：候选打洞须高于当前路径，已进入打洞端点握手时继续该次验证。
 写入时间：2026-12-18 22:49。}
function TP2PStack.MayAcceptPunch(const APeerId: TGUID): Boolean;
begin
  Result := CanTryPath(APeerId, sppPunched) and (PeerPhase(APeerId) <> pcpConnectingPunchedWan);
end;

{作用：识别已取消的跨线程回退。使用位置：通讯线程消费旧握手超时。
 实现方法：比对请求进入队列前记录的选路轮次。写入时间：2026-12-18 22:49。}
function TP2PStack.CurrentSearch(const ARequest: TPunchRequest): Boolean;
begin
  Result := ARequest.Round = SearchRound(ARequest.PeerId);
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
 实现方法：等待当前 LAN 候选的有限时窗，并登记超时回退快照。
 写入时间：2026-12-18 22:49。}
procedure TP2PStack.TWanPathStrategy.Start(const ARequest: TPunchRequest; ANow: UInt64);
var
  ASearch: TPeerSearch;
  APending: TPunchRequest;
  AStatus: TStableConnectionStatus;
  APath: TStablePeerPath;
  AConnection: IStableConnection;
begin
  APath := FStack.FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus);
  if not FStack.FStableNode.HigherPeerPath(sppWan, APath) then
    Exit;
  if APath = sppNone then
  begin
    if not (FStack.PeerPhase(ARequest.PeerId) in [pcpDiscoveringLan, pcpConnectingWan]) then
      Exit;
  end
  else
  begin
    // 新连接的端点索引不能占用当前连接的逻辑端点或已验证直收地址。
    if SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) or
      FStack.FRelayNode.HasRelayBinding(ARequest.Candidate) then
      Exit;
    AConnection := FStack.FStableNode.FindConnection(AStatus.Endpoint);
    if Assigned(AConnection) and AConnection.IsVerifiedSource(ARequest.Candidate) then
      Exit;
  end;
  ASearch := Default(TPeerSearch);
  FStack.FPeerSearches.TryGetValue(ARequest.PeerId, ASearch);
  APending := ARequest;
  APending.Round := ASearch.Round;
  APending.Initial := False;
  APending.Verified := Default(TPeerEndpoint);
  if (ASearch.Wan.Candidate.Port <> 0) and
    not SameRelayEndpoint(ASearch.Wan.Candidate, APending.Candidate) then
    FStack.FStableNode.RemoveCandidateEndpoint(ASearch.Wan.Candidate);
  if (ASearch.CachedWanPending.Port <> 0) and
    not SameRelayEndpoint(ASearch.CachedWanPending, APending.Candidate) then
    ASearch.CachedWanPending := Default(TPeerEndpoint);
  ASearch.Wan := APending;
  FStack.FPeerSearches.AddOrSetValue(ARequest.PeerId, ASearch);
  if APath = sppNone then
    FStack.ChangePhase(ARequest.PeerId, pcpConnectingWan);
  if APending.LookupOnFailure or (APending.Server.Port <> 0) or
    SameRelayEndpoint(ASearch.CachedWanPending, APending.Candidate) then
    FStack.TrackHandshake(Path, APending.Candidate, APending);
  FStack.Log('direct.candidate peer=' + GUIDToString(APending.PeerId), APending.Candidate);
  FStack.FStableNode.AddCandidateEndpoint(APending.Candidate);
end;

{作用：在转发兜底前进行首轮打洞。使用位置：公网握手超时后。
 实现方法：保持业务未建连状态，邀请沿现有中转控制流发出。
 写入时间：2026-12-18 22:49。}
procedure TP2PStack.TPunchPathStrategy.StartInitial(const ARequest: TPunchRequest; ANow: UInt64);
var
  ASearch: TPeerSearch;
  APending: TPunchRequest;
begin
  if not FStack.CanTryPath(ARequest.PeerId, sppPunched) or
    not (FStack.PeerPhase(ARequest.PeerId) in [pcpDiscoveringLan, pcpConnectingWan]) or
    (FStack.PeerPath(ARequest.PeerId) <> sppNone) then
    Exit;
  if IsEqualGUID(ARequest.PeerId, TGUID.Empty) then
    FStack.QueuePath(sppRelay, ARequest)
  else
  begin
    ASearch := Default(TPeerSearch);
    FStack.FPeerSearches.TryGetValue(ARequest.PeerId, ASearch);
    APending := ARequest;
    APending.Round := ASearch.Round;
    APending.Initial := True;
    ASearch.Wan := APending;
    FStack.FPeerSearches.AddOrSetValue(ARequest.PeerId, ASearch);
    FStack.ChangePhase(ARequest.PeerId, pcpPunchingWan);
    FStack.FDiscovery.BeginInitialCheck(APending, ANow);
  end;
end;

{作用：用首轮打洞结果推进建连。使用位置：寻址模块完成挑战验证或超时。
 实现方法：成功后用实测地址做 Stable 握手，失败或该握手超时后启用原转发。
 写入时间：2026-12-18 22:49。}
procedure TP2PStack.TPunchPathStrategy.InitialResult(const ARequest: TPunchRequest);
var
  AKey: string;
  ASearch: TPeerSearch;
  APending: TPunchRequest;
begin
  if not FStack.MayAcceptPunch(ARequest.PeerId) or (FStack.PeerPath(ARequest.PeerId) <> sppNone) then
    Exit;
  if ARequest.Verified.Port = 0 then
  begin
    if FStack.CurrentSearch(ARequest) then
      FStack.QueuePath(sppRelay, ARequest);
    Exit;
  end;
  ASearch := Default(TPeerSearch);
  FStack.FPeerSearches.TryGetValue(ARequest.PeerId, ASearch);
  APending := ARequest;
  APending.Round := ASearch.Round;
  APending.Initial := True;
  FStack.ChangePhase(ARequest.PeerId, pcpConnectingPunchedWan);
  AKey := APending.Verified.IP + ':' + IntToStr(APending.Verified.Port);
  FStack.FRelayNode.SelectDirectPeer(APending.Verified);
  TMonitor.Enter(FStack.FFallback);
  try
    FStack.FVerifiedPunch.AddOrSetValue(AKey, True);
  finally
    TMonitor.Exit(FStack.FFallback);
  end;
  FStack.TrackHandshake(Path, APending.Verified, APending);
  FStack.FStableNode.AddObservedCandidate(APending.Verified, APending.Server);
end;

{作用：为已就绪的转发 Connection 登记后续直连重试。
 使用位置：通讯所有者观察当前连接代次。
 实现方法：使用当前中转绑定和端点，交给寻址模块去重并处理重启后的新代次。
 写入时间：2026-12-14 03:08。}
procedure TP2PStack.TrackRelayedPeer(const AStatus: TStableConnectionStatus);
var
  ARequest: TPunchRequest;
begin
  if not CanTryPath(StringToGUID(AStatus.PeerId), sppPunched) then
    Exit;
  ARequest := Default(TPunchRequest);
  if not FRelayNode.ReadRelayBinding(AStatus.Endpoint, ARequest.Server, ARequest.Source) then
    Exit;
  ARequest.Candidate := AStatus.Endpoint;
  ARequest.PeerId := StringToGUID(AStatus.PeerId);
  ARequest.Generation := AStatus.Generation;
  QueuePath(sppPunched, ARequest);
end;

{作用：兼容只带端点的建连调用。使用位置：调试及显式连接。
 实现方法：缺少对端身份时保留既有转发退路。写入时间：2026-11-29 01:00。}
procedure TP2PStack.TryDirectThenRelay(const ASource, APeer: P2P.Comm.Intf.TPeerEndpoint);
begin
  TryDirectThenRelay(ASource, APeer, TGUID.Empty);
end;

{作用：向打洞模块移交已超时的直连候选。使用位置：通讯所有者轮询。
 实现方法：消费发送线程递交的请求并推进事务。写入时间：2026-11-29 01:00。}
procedure TP2PStack.PumpHolePunch(ANow: UInt64);
var
  AAttempt: THandshakeAttempt;
  AStrategy: TPathStrategy;
  ABuffer: TList<THandshakeAttempt>;
  AResults: TArray<THandshakeAttempt>;
begin
  ABuffer := FHandshakeResults.LockList;
  try
    AResults := ABuffer.ToArray;
    ABuffer.Clear;
  finally
    FHandshakeResults.UnlockList;
  end;
  for AAttempt in AResults do
  begin
    if not CurrentSearch(AAttempt.Request) or not CanTryPath(AAttempt.Request.PeerId, AAttempt.Path) then
      Continue;
    for AStrategy in FPathStrategies do
      if AStrategy.Path = AAttempt.Path then
      begin
        AStrategy.HandshakeEnded(AAttempt.Request);
        Break;
      end;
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
var
  ASearch: TPeerSearch;
  APending: TPunchRequest;
begin
  if not FStack.CanTryPath(ARequest.PeerId, sppRelay) then
    Exit;
  FStack.FPeerSearches.TryGetValue(ARequest.PeerId, ASearch);
  ASearch.Wan := ARequest;
  ASearch.Phase := pcpConnectingRelay;
  FStack.FPeerSearches.AddOrSetValue(ARequest.PeerId, ASearch);
  FStack.FRelayNode.SetRoute(ARequest.Server, ARequest.Source, ARequest.Candidate);
  if not FStack.IsRelayed(ARequest.Candidate) then
  begin
    HandshakeEnded(ARequest);
    Exit;
  end;
  APending := ARequest;
  APending.Round := ASearch.Round;
  FStack.TrackHandshake(Path, ARequest.Candidate, APending);
  FStack.Log('relay.selected server=' + ARequest.Server.IP + ':' + IntToStr(ARequest.Server.Port),
    ARequest.Candidate);
  FStack.FStableNode.AddObservedCandidate(ARequest.Candidate, ARequest.Server);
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
  if not FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server) then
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
begin
  Result := False;
  APath := FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus);
  if (APath = sppNone) or (not FStableNode.HigherPeerPath(sppPunched, APath) and
      ((APath <> sppPunched) or (ARequest.DirectUntil = 0))) or
    (AStatus.Generation <> AGeneration) or not SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) then
    Exit;
  AConnection := FStableNode.FindConnection(ARequest.Candidate);
  if not Assigned(AConnection) or not AConnection.StableReady or
    (AConnection.InboundId <> AGeneration) or
    not SameText(AConnection.PeerId, GUIDToString(ARequest.PeerId)) or
    not FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server) or
    not FStableNode.RegisterVerifiedSource(AConnection, AGeneration, ARequest.Verified) or
    not FRelayNode.SwitchToDirect(ARequest.Candidate, ARequest.Verified) then
    Exit;
  if ARequest.DirectUntil = 0 then
    Log('punch.route_direct inbound=' + UIntToStr(AGeneration), ARequest.Verified);
  AKey := ARequest.Candidate.IP + ':' + IntToStr(ARequest.Candidate.Port);
  TMonitor.Enter(FFallback);
  try
    FVerifiedPunch.AddOrSetValue(AKey, True);
  finally
    TMonitor.Exit(FFallback);
  end;
  if ARequest.DirectUntil = 0 then
    ChangePhase(ARequest.PeerId, pcpPunchedDirect, True);
  Result := True;
end;

{作用：恢复原 Connection 的中继出口。使用位置：直连复核失败。
 实现方法：保留原连接，清除显示用的打洞结果。写入时间：2026-12-13 00:20。}
procedure TP2PStack.RestoreDiscoveryRelay(const ARequest: TPunchRequest);
var
  AStatus: TStableConnectionStatus;
begin
  if (FStableNode.SelectedPath(GUIDToString(ARequest.PeerId), AStatus) <> sppPunched) or
    (AStatus.Generation <> ARequest.Generation) or
    not SameRelayEndpoint(AStatus.Endpoint, ARequest.Candidate) or
    not FRelayNode.IsRouteServer(ARequest.Candidate, ARequest.Server) then
    Exit;
  if not FRelayNode.RestoreRelay(ARequest.Candidate) then
    Exit;
  TMonitor.Enter(FFallback);
  try
    FVerifiedPunch.Remove(ARequest.Candidate.IP + ':' + IntToStr(ARequest.Candidate.Port));
  finally
    TMonitor.Exit(FFallback);
  end;
  ChangePhase(ARequest.PeerId, pcpRelayed, True);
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
  TMonitor.Enter(FFallback);
  try
    Result := FVerifiedPunch.ContainsKey(AEndpoint.IP + ':' + IntToStr(AEndpoint.Port));
  finally
    TMonitor.Exit(FFallback);
  end;
end;

{作用：切换或清理单个端点的转发状态。使用位置：Connection 生命周期通知。
 实现方法：首次直连超时消费一次回退机会，转发超时则撤销候选和转发路由。
 写入时间：2026-11-28 12:00。}
procedure TP2PStack.ConnectionEnded(const AEndpoint: P2P.Comm.Intf.TPeerEndpoint;
  AHandshakeTimeout: Boolean);
var
  ARequest: TPunchRequest;
  AAttempt: THandshakeAttempt;
  AKey: string;
  APending: Boolean;
begin
  AKey := AEndpoint.IP + ':' + IntToStr(AEndpoint.Port);
  TMonitor.Enter(FFallback);
  try
    APending := FFallback.TryGetValue(AKey, AAttempt);
    if APending then
      ARequest := AAttempt.Request;
    FVerifiedPunch.Remove(AKey);
    FFallback.Remove(AKey);
  finally
    TMonitor.Exit(FFallback);
  end;
  if FRelayNode.RemoveRoute(AEndpoint) then
  begin
    if AHandshakeTimeout then
      Log('relay.handshake_timeout', AEndpoint)
    else
      Log('relay.closed', AEndpoint);
    FStableNode.RemoveCandidateEndpoint(AEndpoint);
  end;
  if AHandshakeTimeout and APending then
  begin
    FStableNode.RemoveCandidateEndpoint(AEndpoint);
    Log('direct.handshake_timeout peer=' + GUIDToString(ARequest.PeerId), AEndpoint);
  end;
  if APending then
    FHandshakeResults.Add(AAttempt);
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

{作用：在解除 Pin 前停止全部 Connection 发送线程。
 使用位置：应用和 Stack 停机时。
 实现方法：委托 Stable 关闭连接，重复调用保持安全。
 写入时间：2026-11-18 21:43。}
procedure TP2PStack.ShutdownConnections;
begin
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
  FFallback.Free;
  FPool := nil;
  inherited Destroy;
end;

end.
