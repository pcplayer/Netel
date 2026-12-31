unit P2P.Application;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.Generics.Collections,
  P2P.Discovery, P2P.Chat.Intf, P2P.Stable.Intf, P2P.PeerConnect, P2P.Stack, P2P.Connection.Intf, P2P.Comm.Intf,
  P2P.Session.Intf, P2P.SessionManager, P2P.ChatService, P2P.StableTransport, P2P.FileTransfers.Intf, P2P.FileTransfers,
  P2P.StableAnomalies, P2P.Settings, P2P.FirebirdStore, P2P.Storage.Intf, P2P.Rpc.Channel,
  P2P.StableConnection.Intf, P2P.PeerDiscovery.Service, P2P.SharedFiles.Intf,
  P2P.SharedFiles.Service, P2P.Blog.Intf, P2P.Blog.Store, P2P.Blog.Service,
  P2P.Blog.Client, P2P.Identity, P2P.SecureChannel, P2P.SuperNode.Verification,
  P2P.Peer.Intf, P2P.PeerList, Netel.Update, Netel.UpdateClient, Netel.Accounts;

type
  TPeerRowsReady = reference to procedure(const ARows: TArray<TStoredPeer>; const AError: string);
  TSuperNodeIdentified = reference to procedure(const APeerId, AError: string);

  TShareQueryKind = (sqFolders, sqFiles, sqDownload);
  TShareQuery = record
    Kind: TShareQueryKind;
    PeerId, ShareId, Name, Path: string;
    Offset: Integer;
  end;
  TShareQueryReady = reference to procedure(const AEntries: TSharedEntries;
    const AError: string);

  TPeerLinkKind = (plOffline, plLanDirect, plWanDirect, plRelayed, plDetecting);
  TPeerConnectionStage = (pcsLanBroadcast, pcsLanProbe, pcsWanProbe, pcsDirectoryWait,
    pcsDirectoryRead, pcsLanDirectoryRead, pcsPunchStart, pcsPunchInvite, pcsHandshake,
    pcsRelayHandshake, pcsRetry);
  TPeerConnectionStages = set of TPeerConnectionStage;
  TPeerProbeDeadlines = array[TPeerEndpointScope] of UInt64;
  TPeerLink = record
    Kind: TPeerLinkKind;
    Stages: TPeerConnectionStages;
    RetrySeconds: Integer;
    HolePunched: Boolean;
    Security: TPeerSecurityMode;
    HandshakeFailure: TSecureHandshakeFailure;
    PeerAuthenticated, ForcePlain, IsFriend: Boolean;
    AccountWarning: Boolean;
  end;

  TWorkingParameters = record
    AppVersion: string;
    ConfiguredPort, BoundPort, RdpListenPort: Word;
    DiscoveryConnected: Boolean;
    RelayServerEnabled, DirectoryServiceEnabled: Boolean;
  end;

  TP2PApplication = class
  private type
    TProfilePeer = record
      Id, RemoteBoot: string;
      LocalEpoch, RemoteEpoch: UInt64;
      Notify: Boolean;
      function SameCall(const AOther: TProfilePeer): Boolean;
    end;

    TProfileNotice = record
      PeerId: string;
      RpcProof: UInt64;
    end;

    TProfileCall = class(TThread)
    private
      FChannel: TP2PRpcChannel;
      FPeer: TProfilePeer;
      FText, FError: string;
      FNoticeAccepted: Boolean;
      function Exchange(const ARequest: string): string;
    protected
      procedure Execute; override;
    public
      constructor Create(AChannel: TP2PRpcChannel; const APeer: TProfilePeer);
    end;
  private
    FStack: TP2PStack;
    FLocalSettings: TAppSettings;
    FStartupPort: Word;
    FStartupDatabasePath: string;
    FStartupRelayEnabled, FStartupPeerListEnabled: Boolean;
    FAppVersion: string;
    FConfigPath: string;
    FStore: TFirebirdStore;
    FBlog: TBlogStore;
    FBlogServices: TBlogServiceQueue;
    FBlogClient: TBlogClient;
    FPeerDirectory: TPeerDiscoveryDirectory;
    FLanDirectory: TLanWanDirectory;
    FLanSources: TArray<string>;
    FNextLanSnapshot: UInt64;
    FQueryThread: TThread;
    FRelayObservationThread: TThread;
    FRelayObservationPeer: string;
    FNextRelayObservationAt: UInt64;
    FQueryPeer: string;
    FQueryTarget: string;
    FQueryEndpoint: TPeerEndpoint;
    FQueryLocalWan: TPeerEndpoint;
    FQueryRemoteBoot: string;
    FQueryRemoteAgeMs: Integer;
    FQueryDeadline, FQuerySearchRound: UInt64;
    FQueryRows: TArray<TStoredPeer>;
    FQueryError: string;
    FQueryDone: TPeerRowsReady;
    FQueryActive: Boolean;
    FSuperNodeIdentification: TSuperNodeIdentified;
    FSuperNodeEndpoint: TPeerEndpoint;
    FSuperNodeDeadline: UInt64;
    FSuperNodeVerification: TSuperNodeVerification;
    FStartupPeers: TArray<TStoredPeer>;
    FCachedWanPunches: TQueue<TPunchRequest>;
    FRecoveryQueue, FDirectoryQueue: TQueue<TDirectoryTicket>;
    FQueryTicket: TDirectoryTicket;
    FRecoveryBurst: Integer;
    FQueryCachedWan, FQueryPreferredRelay: TPeerEndpoint;
    FNextFriendLookup: UInt64;
    FOfflineLookupPeers: TArray<TStoredPeer>;
    FNextOfflineLookup: UInt64;
    FOfflineLookupIndex: Integer;
    FFriendLookupIndex: Integer;
    FStartupPeerIndex: Integer;
    FStartupWanAt: UInt64;
    FDiscoveryBase, FDiscoveryActual, FDiscoveryProbeEndpoint: TPeerEndpoint;
    FPortTarget: TPeerEndpoint;
    FPortProbe: TLocalPortProbe;
    FPortProbePin: ICommReceiver;
    FPortTrial: Cardinal;
    FPortNumber: Word;
    FPortSlots: array[0..1] of Cardinal;
    FPortDeadline, FPortNextPing, FPortCleanupAt: UInt64;
    FPortAttempts: Integer;
    FPortTried, FTrialHandshakeStarted: Boolean;
    FDiscoveryPeer, FDiscoveryProbePeer, FDiscoveryTrustedPeer: string;
    FDiscoveryGeneration, FDiscoveryProbeGeneration, FQueryDiscoveryGeneration: UInt64;
    FDiscoveryUntil, FDiscoveryNextProbeAt: UInt64;
    FDiscoveryCandidates: TArray<TPeerEndpoint>;
    FDiscoveryProbedCount: Integer;
    FDiscoveryFirstPort, FDiscoveryNextPort, FDiscoveryLastPort: Integer;
    FDiscoveryPortKey: string;
    FDiscoverySavedPort: Word;
    FDiscoveryChecked: TArray<UInt64>;
    FDiscoveryThread: TThread;
    FDiscoveryProbeAccepted, FQueryUsesDiscovery: Boolean;
    FQueryAutomatic, FQueryRelaySupported, FHasMarkedDirectory: Boolean;
    FManualRelayPeers: TArray<TStoredPeer>;
    FNextRelayPermitAt: UInt64;
    FQueryDirectories: TArray<TStoredPeer>;
    FReadyDirectories: TArray<UInt64>;
    FQueryLookup: TDiscoveryLookup;
    FQuerySourceIsLan, FQueryHasCandidate: Boolean;
    FQueryAutoSuperNode: Boolean;
    FStartupDetection: TDictionary<string, UInt64>;
    FPeerProbeUntil: TDictionary<string, TPeerProbeDeadlines>;
    FStartupQuery: Boolean;
    FPeerListRpc: TP2PRpcChannel;
    FProfileQueue: TQueue<TProfilePeer>;
    FProfileCalls: TObjectList<TProfileCall>;
    FProfileNotices: TThreadedQueue<TProfileNotice>;
    FProfilePresence: TDictionary<string, string>;
    FSharedRequests: TThreadedQueue<TSharedDownload>;
    FAccessRequests: TThreadedQueue<IInterface>;
    FShareSnapshot: TLocalShares;
    FUpdates: TUpdateClient;
    FPublisherChecked: Boolean;
    FSharedThread: TThread;
    FSharedDone: TShareQueryReady;
    FSharedRows: TSharedEntries;
    FSharedError, FSharedTransferId, FSharedPeerId: string;
    FStoreRef: IChatStore;
    FLocalId: TGUID;
    FLocalPeer: IPeer;
    FPeers: TPeerList;
    FSettingsAttached: Boolean;
    FIdentity: TPeerIdentity;
    FAccounts: TNetelAccounts;
    FLocalAccountError: string;
    FNetwork: IConnections;
    FSessions: ISessionManager;
    FSessionNode: TSessionManager;
    FChatNode: TChatService;
    FChat: IChatService;
    FStableNode: TStableTransport;
    FFileNode: TFileTransfers;
    FFiles: IFileTransfers;
    FAnomalies: TStableAnomalies;
    FConnectionLog: TStableLogWriter;
    FFileInviteLog: TStableLogWriter;
{$IFDEF NETEL_RATE_TEST}
    FRateLines: TStringList;
    FRatePath: string;
    FRateCompleted: TDictionary<string, Byte>;
    FRateStart, FRateAt: UInt64;
    FRateSent, FRateReceived: Int64;
    FRateSawFile: Boolean;
{$ENDIF}
    procedure TrackPeerProbe(const APeerId: TGUID; AScope: TPeerEndpointScope);
    function PeerProbeStages(const APeerId: string; ANow: UInt64): TPeerConnectionStages;
    procedure EnqueueDirectory(const ATicket: TDirectoryTicket);
    procedure EndDirectory(AExhausted: Boolean);
    procedure QueueRelayPunchRefresh(const ARequest: TPunchRequest);
    procedure PumpCachedWanPunch;
    function ResolveSubject(const APeer: string; AProof: UInt64): TAccessSubject;
    function ResolveShareAccess(const APeer: string; AProof: UInt64): TShareAccess;
    function RequestShareAccess(const APeer: string; AProof: UInt64): TShareAccess;
    function GroupFileReady(const APeer, AId, AFolder, AName: string): Boolean;
    procedure PumpAccessRequests;
    procedure PublishShares;
    function ShareSnapshot: TLocalShares;
    function QueueSharedDownload(const ARequest: TSharedDownload): Boolean;
    function CreateShareService(const APeerId: string; ARpcProof: UInt64): IInterface;
    function UpdateProof(const APeerId: string): UInt64;
    procedure SendUpdate(const ARequest: TSharedDownload);
    procedure PumpSharedFiles;
    function ExchangeSharedQuery(const ARequest: string): string;
    procedure RunSharedQuery(const AQuery: TShareQuery; const ATransferId: string);
    procedure LogConnection(const ALine: string);
    procedure LogFileInvite(const ALine: string);
    procedure ObservePeerEndpoint(const AStatus: TStableConnectionStatus);
    procedure RenewPeerObservation(const AStatus: TStableConnectionStatus);
    function IsCurrentObservation(const AStatus: TStableConnectionStatus): Boolean;
    procedure RefreshPeerList;
    function CheckDirectoryPeer(const APeerId, AIP: string; APort: Word; AProbe: Boolean): string;
    procedure InstallPeerListService(const APeers: TArray<TStoredPeer>;
      AEnableClient, AEnableProfile: Boolean);
    function CreateProfileService(const APeerId: string; ARpcProof: UInt64): IInterface;
    function SendAccountFrame(const APeer, AKey, AText: string): Boolean;
    procedure ReceiveIntroduction(const AData: ICommData);
    procedure PresentIntroduction(const APeer: string);
    procedure RegisterIntroduction(const AManager, AKey, AText: string);
    function AccountRpc(const APeer: string; AProof: UInt64; const AText: string): Boolean;
    procedure QueueFriendProfile(const APeerId: string);
    procedure QueueProfileCall(const APeerId: string; ANotify, ARefresh: Boolean);
    procedure QueueProfileNotice(const APeerId: string);
    procedure FriendProfileOffline(const APeerId: string);
    procedure PumpFriendProfiles;
    function IsCurrentProfilePeer(const APeer: TProfilePeer): Boolean;
    procedure FetchPeerList;
    function FetchAutoRelayCandidate: Boolean;
    function OnlineDirectoryPeer(const AEndpoint: TPeerEndpoint): string;
    function DirectoryConnection(const AEndpoint: TPeerEndpoint): IStableConnection;
    procedure PumpDiscoveryEndpoint;
    procedure StartPortProbe(ANow: UInt64);
    procedure PumpPortProbe(ANow: UInt64);
    procedure FinishPortProbe(ASelected: Cardinal);
    procedure ReleaseIdlePorts(ANow: UInt64);
    procedure LoadDiscoveryPort;
    procedure SaveDiscoveryPort;
    procedure BeginDiscoveryBatch(ANow: UInt64; APreferredPort: Word = 0);
    procedure BeginDiscoveryProbe(const AConnection: IStableConnection);
    function ExchangeDiscoveryProbe(const ARequest: string): string;
    procedure TraceRelayOffer(const ATransactionId, APeerId: TGUID;
      const ARelay, AOffered: TPeerEndpoint);
    function ExchangeRelayObservation(const ARequest: string): string;
    procedure FetchRelayObservation(const APrefix, ATargetId: string; const AOffered: TPeerEndpoint);
    function TrustedDiscoveryPeer(const APeers: TArray<TStoredPeer>): string;
    procedure PumpStartupWanPeers;
    procedure DiscoverWanPaths;
    procedure QueueWanRecovery(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
    procedure PumpWanRecovery;
    procedure PumpFriendDiscovery;
    procedure PumpOfflinePeerDiscovery;
    procedure CompletePeerList;
    function HasAutomaticDirectory: Boolean;
    function SelectQueryDirectory: Boolean;
    procedure UpdatePermittedRelays;
    procedure PumpSuperNodeIdentification;
    procedure ReceiveDiscoveryCommand(const AData: ICommData);
    function SuperNodePeer(const AId: string): TSuperNodePeer;
    function SuperNodePeers: TArray<TSuperNodePeer>;
    function SuperNodePeerSnapshot(const APeer: TStoredPeer): TSuperNodePeer;
    function ExchangeSuperNode(const APeer, ARequest: string): string;
    function SignSuperNode(const AData: TBytes): string;
    function VerifySuperNode(const AData: TBytes; const AKey, ASignature: string): Boolean;
    function CreateSuperNodeService(const APeerId: string; ARpcProof: UInt64): IInterface;
    function ApplyAutoSuperNode(const APeer: TSuperNodePeer; AAvailable: Boolean): Boolean;
    procedure RefreshMarkedDirectories(const APeers: TArray<TStoredPeer>);
    function CanUseMarkedNode(const APeer: TStoredPeer; const AEndpoint: TPeerEndpoint): Boolean;
    procedure UpdateLanDirectory(ANow: UInt64);
    function CreateLanDirectoryService(const APeerId: string; ARpcProof: UInt64): IInterface;
    procedure FetchLanCandidate;
    function NeedsDirectSearch(const APeerId: string; APunchRefresh: Boolean = False): Boolean;
    function ExchangePeerList(const ARequest: string): string;
    procedure StartLanDiscoveryWindow;
    procedure ObserveLanCandidate(const APeerId: TGUID;
      const AEndpoint: TPeerEndpoint);
    procedure StableDelivered(const AData: ICommData; APayloadOffset: Integer);
    function IdentityStateKey: string;
    function GetLocalAvatar: string;
    procedure PersistLocalProfile(AProfile: TPeerProfile);
    function GetSettings: TAppSettings;
    function SigningIdentity: TPeerIdentity;
    function ReadSecurityKey(const APeerId: string): string;
    function SecurityEpoch(const APeerId: string; out ALocal, ARemote: UInt64): Boolean;
    function SecurityConnection(const APeerId: string): IStableConnection;
    procedure RestartPeerSecurity(const APeerId: string);
  public
    constructor Create(const AConfigPath: string; const AFileReceiver: IFileSessionReceiver = nil;
      AEnableFiles: Boolean = False; AOwnerWake: TEvent = nil; AEnablePeerListClient: Boolean = False;
      AEnableBlog: Boolean = False; AEnableProfile: Boolean = False; const AAppVersion: string = '';
      AEnableAccounts: Boolean = False);
    procedure BeginPeerListQuery(const APeerId: string; const AEndpoint: TPeerEndpoint;
      const ADone: TPeerRowsReady);
    procedure BeginSuperNodeIdentification(const AEndpoint: TPeerEndpoint;
      const ADone: TSuperNodeIdentified);
    function SetSuperNode(const APeerId: string; const AEndpoint: TPeerEndpoint;
      AEnabled: Boolean): TArray<TStoredPeer>;
    procedure PumpPeerList;
{$IFDEF NETEL_RATE_TEST}
    procedure SampleTestRates(const AFiles: TArray<TFileTaskSnapshot>; AFinal: Boolean = False);
{$ENDIF}
    function DiscoveryServerEndpoint: TPeerEndpoint;
    function WorkingParameters: TWorkingParameters;
    procedure NotifyDisconnect;
    procedure SaveRuntimeParameters;
    function LocalProfile: TPeerProfile;
    property Settings: TAppSettings read GetSettings;
    function LocalName: string;
    function LocalSlogan: string;
    property LocalAvatar: string read GetLocalAvatar;
    function FriendProfiles: TArray<TPeerProfile>;
    function ProfileVersion: UInt64;
    procedure RemoveFriend(const APeerId: string);
    procedure SaveLocalAvatar(const AEncoded: string);
    procedure SaveLocalProfile(const AName, ASlogan: string);
    function LoadNetelUiState(const AConfig: string): string;
    procedure SaveNetelUiState(const AText: string);
    function LocalIdentity(out AIdentity: TPeerPublicIdentity): Boolean;
    property Accounts: TNetelAccounts read FAccounts;
    property LocalAccountError: string read FLocalAccountError;
    function ConversationViews: TArray<TChatInfo>;
    function ConversationVersion: UInt64;
    function ConversationHistory(const AChat: string; ABefore: Int64; ALimit: Integer): TArray<TChatMessage>;
    function SendConversationText(const AChat, ADraftPeer, AText: string): Integer;
    function CreateConversationGroup(const ATitle: string): string;
    procedure InviteConversationMember(const AChat, APeer: string);
    procedure RemoveConversationMember(const AChat, AMember: string);
    procedure RenameConversationGroup(const AChat, AName: string);
    procedure LeaveConversationGroup(const AChat: string);
    function ApproveAccountDevice(const ARequest: string): string;
    procedure ImportAccountContact(const AData, AAnchor: string);
    procedure RevokeAccountDevice(const APeer: string);
    procedure InviteDevice(const APeer: string);
    function DeviceOnline(const APeer: string): Boolean;
    function SendDeviceFile(const APeer, AToken, APath: string): string;
    procedure GenerateIdentity(AReplace: Boolean);
    function ImportPeerIdentity(const AIdentity: TPeerPublicIdentity;
      const AConfirmedKey: string; out APrevious: TPeerPublicIdentity): Boolean;
    function PeerLink(const AContact: TContact): TPeerLink;
    procedure SetPeerPlainMode(const APeerId: string; AEnabled: Boolean);
    function ReadShares: TLocalShares;
    procedure BeginBlogQuery(const AQuery: TBlogQuery; const ADone: TBlogQueryReady);
    property Blog: TBlogStore read FBlog;
    procedure SaveShare(const AShare: TLocalShare);
    procedure DeleteShare(const AShareId: string);
    procedure CheckUpdates(const ADone: TUpdateDone);
    function UpdateAuthorized(const ADigest: string): Boolean;
    function CanPublishUpdate: Boolean;
    procedure PublishUpdate;
    procedure BeginSharedQuery(const AQuery: TShareQuery; const ADone: TShareQueryReady);
    function ReadPeerRows: TArray<TStoredPeer>;
    procedure SavePeerEndpoint(const APeerId: TGUID; const AName: string;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean = False);
    procedure WakeOnReceive(AWake: TEvent);
    function WaitTime(AMaximum: Cardinal): Cardinal;
    function StableStats: IStableStats;
    function FileSendPin: ICommSender;
    function DataPool: ICommDataPool;
    property Sessions: ISessionManager read FSessions;
    property SessionNode: TSessionManager read FSessionNode;
    property StateStore: IChatStore read FStoreRef;
    function IsVerifiedFriend(const APeerId: string): Boolean;
    function VerifiedFriendKey(const APeerId: string): string;
    procedure LogVpnDiagnostic(const ALine: string);
    procedure LogDesktopDiagnostic(const ALine: string);
    destructor Destroy; override;
    property Files: IFileTransfers read FFiles;
    property Chat: IChatService read FChat;
  end;

implementation

uses
  System.IOUtils, System.Diagnostics, System.TypInfo, System.NetEncoding, System.Math,
  System.Hash,
  Winapi.Windows,
  P2P.Json, P2P.Protocol, P2P.Peer,
  System.Generics.Defaults, P2P.PeerDiscovery.Intf, P2P.Relay.Protocol, P2P.Rpc.Client,
  P2P.SharedFilePath, IdGlobal, P2P.SuperNode.Intf, P2P.SuperNode.Protocol, P2P.HolePunch,
  mormot.crypt.core, mormot.crypt.ecc256r1;

const
  PEER_LIST_CONNECT_TIMEOUT_MS = 12000;
  AUTOMATIC_DIRECTORY_RPC_TIMEOUT_MS = 3000;
  AUTOMATIC_DIRECTORY_ROUND_MS = 30000;
  RELAY_PERMIT_INTERVAL_MS = 1000;
  LAN_DIRECTORY_SNAPSHOT_MS = 1000;
  RELAY_OBSERVATION_INTERVAL_MS = 5000;
  RELAY_OBSERVATION_RPC_MS = 1500;
  LOCAL_PROBE_INTERVAL_MS = 600;
  LOCAL_PROBE_ATTEMPTS = 3;
  DISCOVERY_BATCH_SIZE = 8;
  DISCOVERY_BATCH_TIMEOUT_MS = 4800;
  DISCOVERY_PROBE_SPACING_MS = 125;
  DISCOVERY_PROBE_RPC_TIMEOUT_MS = 2200;
  DISCOVERY_RETRY_INTERVAL_MS = 15000;
  DISCOVERY_LOOKUP_TIMEOUT_MS = 90000;
  FRIEND_LOOKUP_INTERVAL_MS = 20000;
  OFFLINE_PEER_LOOKUP_SPACING_MS = 2000;
  OFFLINE_PEER_SWEEP_INTERVAL_MS = 30000;
  PEER_LIST_MAX_ROWS = 4096;
  STARTUP_LAN_DISCOVERY_TIMEOUT_MS = 4000;
  STARTUP_DIRECT_DETECTION_MS = 5000;
  PEER_PROBE_DISPLAY_MS = 4000;
  STARTUP_WAN_ROUTE_DETECTION_MS = 16000;
  MAX_PROFILE_CALLS = 4;
  MAX_PROFILE_NOTICES = 128;
  PROFILE_NOTICE_BATCH = 24;

type
  TFriendProfileService = class(TInterfacedObject, IFriendProfileService)
  private
    FText: string;
    FNotify: TFunc<Boolean>;
  public
    constructor Create(const AText: string; const ANotify: TFunc<Boolean>);
    function FriendProfileGet: string;
    function FriendProfileChanged: Boolean;
  end;

{作用：绑定本次调用允许访问的资料。使用位置：RPC 服务工厂。
 实现方法：持有值快照和本次请求的通知接收入口。写入时间：2026-12-04。}
constructor TFriendProfileService.Create(const AText: string; const ANotify: TFunc<Boolean>);
begin
  inherited Create;
  FText := AText;
  FNotify := ANotify;
end;

{作用：返回本机完整资料。使用位置：好友上线拉取。
 实现方法：将授权后的快照作为一次响应返回。写入时间：2026-12-04。}
function TFriendProfileService.FriendProfileGet: string;
begin
  Result := FText;
end;

{作用：接收好友资料变更通知。使用位置：资料 RPC 工作线程。
 实现方法：通过请求绑定的入口提交轻量通知。写入时间：2026-12-20 22:59。}
function TFriendProfileService.FriendProfileChanged: Boolean;
begin
  Result := Assigned(FNotify) and FNotify();
end;

{作用：判断两项资料任务是否访问同一代连接。使用位置：资料任务排队和发起。
 实现方法：比较好友、调用类型及两端连接代次。写入时间：2026-12-20 22:59。}
function TP2PApplication.TProfilePeer.SameCall(const AOther: TProfilePeer): Boolean;
begin
  Result := (Id = AOther.Id) and (Notify = AOther.Notify) and (RemoteBoot = AOther.RemoteBoot) and
    (LocalEpoch = AOther.LocalEpoch) and (RemoteEpoch = AOther.RemoteEpoch);
end;

{作用：建立一次资料 RPC 调用。使用位置：通讯所有者启动调用前。
 实现方法：保留目标连接代次及调用类型。写入时间：2026-12-04。}
constructor TP2PApplication.TProfileCall.Create(AChannel: TP2PRpcChannel;
  const APeer: TProfilePeer);
begin
  inherited Create(True);
  FChannel := AChannel;
  FPeer := APeer;
end;

{作用：在共享通道上向指定好友发出调用。使用位置：类型化代理。
 实现方法：只在独立线程等待协议响应。写入时间：2026-12-04。}
function TP2PApplication.TProfileCall.Exchange(const ARequest: string): string;
begin
  Result := FChannel.ExchangeWith(FPeer.Id, ARequest);
end;

{作用：执行一次资料 RPC。使用位置：独立调用线程。
 实现方法：按任务类型通知或拉取，保存响应供通讯所有者处理。写入时间：2026-12-04。}
procedure TP2PApplication.TProfileCall.Execute;
var
  AClient: TP2PRpcClient;
  AService: IFriendProfileService;
begin
  try
    AClient := TP2PRpcClient.Create(Exchange);
    try
      AService := AClient.CreateProxy<IFriendProfileService>;
      if FPeer.Notify then
        FNoticeAccepted := AService.FriendProfileChanged
      else
        FText := AService.FriendProfileGet;
    finally
      AService := nil;
      AClient.Free;
    end;
  except
    on AError: Exception do
      FError := AError.Message;
  end;
end;

{作用：校验手动查询及响应的 IPv4 端点。使用位置：目录客户端。
 实现方法：检查规范 IPv4 格式和可用的单播地址范围。
 写入时间：2026-11-25 17:00。}
function ValidPeerListEndpoint(const AEndpoint: TPeerEndpoint): Boolean;
var
  AFirst: Integer;
begin
  Result := (AEndpoint.Port <> 0) and (AEndpoint.IP <> '') and
    (MakeCanonicalIPv4Address(AEndpoint.IP) = AEndpoint.IP) and
    TryStrToInt(Copy(AEndpoint.IP, 1, Pos('.', AEndpoint.IP) - 1), AFirst) and
    (AFirst > 0) and (AFirst < 224);
end;

{作用：按本机显示名给连接日志命名。使用位置：启动连接日志。
 实现方法：替换 Windows 文件名禁用字符，空名称使用本机 Peer ID 前八位。
 写入时间：2026-12-10 20:24。}
function ConnectionLogPath(const AConfigPath, AName, ALocalId: string): string;
var
  AIndex: Integer;
  ALabel: string;
begin
  ALabel := Trim(AName);
  for AIndex := 1 to Length(ALabel) do
    if CharInSet(ALabel[AIndex], [#0..#31, '<', '>', ':', '"', '/', '\', '|', '?', '*']) then
      ALabel[AIndex] := '_';
  if (ALabel = '') or (ALabel = '.') or (ALabel = '..') then
    ALabel := Copy(ALocalId, 2, 8);
  Result := ChangeFileExt(AConfigPath, '.Connection.' + ALabel + '.log');
end;

{作用：组装应用通讯与业务节点。
 使用位置：应用启动时。
 实现方法：加载配置与身份，建立通讯栈、会话、聊天和文件的直接接线。
 写入时间：2026-11-18 01:46（补注）。}
constructor TP2PApplication.Create(const AConfigPath: string;
  const AFileReceiver: IFileSessionReceiver; AEnableFiles: Boolean; AOwnerWake: TEvent;
  AEnablePeerListClient, AEnableBlog, AEnableProfile: Boolean; const AAppVersion: string;
  AEnableAccounts: Boolean);
var
  APeer: TStoredPeer;
  APeers: TArray<TStoredPeer>;
  ADiscoveryEndpoint: TPeerEndpoint;
  AId: string;
  AClock: TStopwatch;
  AMonotonic: TFunc<Int64>;
  ALogId: TGUID;
  ALocalProfile: TPeerProfile;
  AOldBitrate: Integer;
  AExeHash, ARecoveredPeer: string;
  AProfile: TPeerProfile;
  AIdentity: TPeerPublicIdentity;
begin
  inherited Create;
  FConfigPath := ExpandFileName(AConfigPath);
  FAppVersion := AAppVersion;
  // 兼容客户端和多节点诊断各自使用独立路径，按原有入口创建参数对象。
  if not SameFileName(NetelSettings.FileName, FConfigPath) then
  begin
    FLocalSettings := TAppSettings.Create;
    FLocalSettings.LoadFromFile(FConfigPath, False);
  end;
  AId := Settings.PeerId;
  if AId = '' then
    AId := NewId;
  if not ValidId(AId) then
    raise EInOutError.Create('Invalid local PeerId GUID');
  FLocalId := StringToGUID(AId);
  if IsEqualGUID(FLocalId, TGUID.Empty) then
    raise EInOutError.Create('Invalid local PeerId GUID');
  AId := GUIDToString(FLocalId);
  FStartupDatabasePath := Settings.ResolvedDatabasePath;
  FStartupPort := Settings.Port;
  FStartupRelayEnabled := Settings.RelayServerEnabled;
  FStartupPeerListEnabled := Settings.PeerListEnabled;
  FStore := TFirebirdStore.Create(FStartupDatabasePath, Settings.ResolvedFirebirdLibrary);
  FStoreRef := FStore;
  if AEnableAccounts then
  begin
    ARecoveredPeer := FStore.ReadState('netel-recovered-peer');
    if ARecoveredPeer <> '' then
    begin
      if not ValidId(ARecoveredPeer) then
        raise EInOutError.Create('恢复的主控 PeerID 无效');
      FLocalId := StringToGUID(ARecoveredPeer);
      if IsEqualGUID(FLocalId, TGUID.Empty) then
        raise EInOutError.Create('恢复的主控 PeerID 无效');
      AId := GUIDToString(FLocalId);
    end;
  end;
  if not Settings.DesktopH264BitrateConfigured then
  begin
    AOldBitrate := StrToIntDef(FStore.ReadState('desktop-bitrate'), 0);
    if (AOldBitrate >= MIN_DESKTOP_H264_BITRATE_KBPS * 1000) and
      (AOldBitrate <= MAX_DESKTOP_H264_BITRATE_KBPS * 1000) then
      Settings.DesktopH264BitrateKbps := AOldBitrate div 1000;
  end;
  Settings.CompleteFile(FConfigPath);
  if (Settings.PeerId = '') or (AEnableAccounts and (Settings.PeerId <> AId)) then
    Settings.SaveCurrentValues(['PeerId=' + AId]);
  FPeers := TPeerList.Create;
  FLocalPeer := FPeers.Ensure(AId, Default(TPeerEndpoint), False);
  AProfile := Settings.Profile;
  if DecodePeerProfile(AId, FStore.ReadState('L:' + AId), ALocalProfile) then
  begin
    AProfile.Encoded := ALocalProfile.Encoded;
    if not Settings.ProfileInConfig then
    begin
      AProfile.Name := ALocalProfile.Name;
      AProfile.Slogan := ALocalProfile.Slogan;
    end;
  end
  else
  begin
    AProfile.Encoded := FStore.ReadState('A:' + AId);
    if not ValidPeerAvatar(AProfile.Encoded) then
      AProfile.Encoded := '';
  end;
  FLocalPeer.UpdateProfile(AProfile, [pfName, pfSlogan, pfAvatar]);
  Settings.AttachProfilePeer(FLocalPeer);
  FSettingsAttached := True;
  if AEnableAccounts then
  begin
    if not LocalIdentity(AIdentity) then
    begin
      GenerateIdentity(False);
      LocalIdentity(AIdentity);
    end;
  end;
  if AEnableBlog then
  begin
    FBlog := FStore.CreateBlogStore(AId);
    FBlog.EnsureSchema;
    FBlogServices := TBlogServiceQueue.Create(AOwnerWake);
    FBlogClient := TBlogClient.Create;
  end;
  AClock := TStopwatch.StartNew;
  {作用：返回单调毫秒时钟。
   使用位置：Stable 定时调度和诊断。
   实现方法：读取本次应用启动的秒表耗时。
   写入时间：2026-11-18 01:46（补注）。}
  AMonotonic := function: Int64
    begin
      Result := AClock.ElapsedMilliseconds;
    end;
  FStack := TP2PStack.Create(FLocalSettings, AId, AMonotonic, FPeers);
  FCachedWanPunches := TQueue<TPunchRequest>.Create;
  FRecoveryQueue := TQueue<TDirectoryTicket>.Create;
  FDirectoryQueue := TQueue<TDirectoryTicket>.Create;
  FStack.OnDirectoryNeeded := EnqueueDirectory;
  FStack.OnWanRecovery := QueueWanRecovery;
  FStack.OnRelayRefresh := QueueRelayPunchRefresh;
  FStack.OnLanDiscoveryStarted := StartLanDiscoveryWindow;
  FStack.OnLanFound := ObserveLanCandidate;
  FStack.OnWanDiscovery := DiscoverWanPaths;
  FNetwork := FStack.NetworkControl;
  FStableNode := FStack.StableNode;
{$IFDEF NETEL_RATE_TEST}
  CreateGUID(ALogId);
  FRatePath := ChangeFileExt(ExpandFileName(AConfigPath),
    '.rates-' + GUIDToString(ALogId) + '.log');
  FRateLines := TStringList.Create;
  FRateCompleted := TDictionary<string, Byte>.Create;
  FRateStart := GetTickCount64;
  FRateAt := FRateStart;
  FStack.UdpNode.ReadLinkRateBytes(FRateSent, FRateReceived);
{$ELSE}
  if Settings.ConnectionLogEnabled
{$IFDEF RELEASE}
    and (FAppVersion <> '')
{$ENDIF}
  then
  begin
    FConnectionLog := TStableLogWriter.Create(
      ConnectionLogPath(FConfigPath, Settings.Name, AId), True);
    FConnectionLog.Start;
{$IFNDEF RELEASE}
    FStack.OnConnectionLog := LogConnection;
    FStack.HolePunch.OnTrace := LogConnection;
{$ENDIF}
    if FAppVersion = '' then
      LogConnection(Format('startup local=%s udp_port=%d', [AId, FStack.UdpNode.BoundPort]))
    else
    begin
      try
        AExeHash := THashSHA2.GetHashStringFromFile(ParamStr(0));
      except
        on AError: EStreamError do
          AExeHash := 'unavailable';
      end;
      LogConnection(Format(
        'startup local=%s version=%s exe_sha256=%s configured_udp_port=%d udp_port=%d rdp_listen_port=%d',
        [AId, FAppVersion, AExeHash, Settings.Port, FStack.UdpNode.BoundPort, Settings.RdpListenPort]));
    end;
  end;
{$ENDIF}
  FSessionNode := TSessionManager.Create(AId, FNetwork);
  FSessions := FSessionNode;
  FSessionNode.ConfigureSecurity(ReadSecurityKey, SigningIdentity, SecurityEpoch);
{$IFNDEF NETEL_RATE_TEST}
  if Assigned(FConnectionLog) then
  begin
    FSessionNode.OnSecurityFailureTrace := LogConnection;
{$IFNDEF RELEASE}
    FSessionNode.OnSecurityTrace := LogConnection;
{$ENDIF}
  end;
{$IFEND}
  FChatNode := TChatService.Create(AId, FStoreRef, FSessions, FPeers);
  FChatNode.OnReadGroupLink := FSessionNode.ReadGroupLink;
  FChatNode.SyncSession := FSessionNode;
  FSessionNode.OnPeerReady := QueueFriendProfile;
  FSessionNode.ChatEpoch := FChatNode.LocalEpoch;
  FSessionNode.ChatRpc := FChatNode.ChatRpc;
  if AEnableAccounts then
  begin
    try
      FAccounts := FStore.OpenAccounts(AIdentity, FIdentity);
    except
      on AError: ELocalAccountProofError do
        FLocalAccountError := AError.Message + '。账号功能已暂停，设备通信仍可使用。';
    end;
    if Assigned(FAccounts) then
    begin
      if Assigned(FBlog) then
      begin
        FBlog.Accounts := FAccounts;
        FBlog.ResolveSubject := ResolveSubject;
      end;
      FAccounts.OnRemovePeer := RemoveFriend;
      FChatNode.AllowDirect := FAccounts.DirectAllowed;
      FSessionNode.OnIntroduction := ReceiveIntroduction;
      FSessionNode.ApplicationRequest := AccountRpc;
    end
    else
      LogConnection('account.local_proof_invalid peer=' + AId);
  end;
  {作用：签名。使用位置：群聊保存。实现方法：复用本机身份并去掉编码换行。写入时间：2026-12-23 22:44。}
  FChatNode.SignChat :=
    function(AData: TBytes): string
    begin
      Result := '';
      if SigningIdentity <> nil then
        Result := SignSuperNode(AData).Replace(#13, '').Replace(#10, '');
    end;
  {作用：核验历史原作者。使用位置：组装聊天服务。实现方法：使用已绑定公钥。写入时间：2026-12-23 22:44。}
  FChatNode.VerifyChat :=
    function(AData: TBytes; AAuthor, AProof: string): Boolean
    var
      AKey: string;
      AIdentity: TPeerPublicIdentity;
    begin
      if AAuthor = GUIDToString(FLocalId) then
      begin
        if not LocalIdentity(AIdentity) then
          Exit(False);
        AKey := AIdentity.KeyText;
      end
      else
        AKey := ReadSecurityKey(AAuthor);
      Result := (AKey <> '') and VerifySuperNode(AData, AKey, AProof);
    end;
  FChat := FChatNode;

  // Shared services and control callbacks used independently of the data pins.
  FChatNode.DataPool := FStack.DataPool;
  FSessionNode.DataPool := FStack.DataPool;
  FStableNode.Events := FSessionNode;
  FStableNode.OnPeerEndpoint := ObservePeerEndpoint;
  FSessionNode.Application := FChatNode;
  FSessionNode.EchoAllowed := IsVerifiedFriend;
  FSessionNode.FileReceiver := AFileReceiver;

  // Outgoing ICommData: chat -> session -> Stable -> connection -> UDP.
  FChatNode.SendOutPin := FSessionNode.SendInPin;
{$IFNDEF NETEL_RATE_TEST}
  if Settings.StableAnomalyLog or Settings.StableDiagnostics then
  begin
    CreateGUID(ALogId);
    FAnomalies := TStableAnomalies.Create(ChangeFileExt(ExpandFileName(AConfigPath),
      '.stable-' + GUIDToString(ALogId) + '.log'), AMonotonic,
      Settings.StableDiagnostics);
    FStableNode.OnTrace := FAnomalies.Event;
    FStableNode.OnPeerClosed := FAnomalies.ClosePeer;
  end;
{$ENDIF}
  FStableNode.OnDelivery := StableDelivered;
  FStableNode.OnSendFailure := FSessionNode.StableSendFailed;
  FSessionNode.OnStableSendTrace := LogConnection;
  FSessionNode.StableAdmission := FStableNode;
  FSessionNode.SendOutPin := FStack.SessionSendInPin;
  FSessionNode.OnHolePunchPacket := ReceiveDiscoveryCommand;
  FStack.HolePunch.OnSend := FSessionNode.SendHolePunch;
{$IF NOT (DEFINED(NETEL_RATE_TEST) OR DEFINED(RELEASE))}
  FStack.HolePunch.OnRelayOffer := TraceRelayOffer;
{$IFEND}

  // Incoming ICommData: UDP -> connection -> Stable -> session -> chat.
  // To insert a node, replace the affected link in each direction with two links.
  FStack.SessionReceiveOutPin := FSessionNode.ReceiveInPin;
  FSessionNode.ReceiveOutPin := FChatNode.ReceiveInPin;
  if AEnableFiles and (AFileReceiver = nil) then
  begin
    // File transfers share the session pin; their UI is a separate consumer.
    FFileNode := TFileTransfers.Create(ChangeFileExt(FStartupDatabasePath, '.transfers'),
      AOwnerWake, FStore.CreateFileRemovalIndex);
    FFiles := FFileNode;
    if AEnableAccounts then
      FFileNode.AllowSend :=
        {作用：复查文件任务范围。使用位置：调度和恢复。
         实现方法：普通文件不受账号切换影响。写入时间：2026-12-28 02:57。}
        function(AId, APeer: string): Boolean
        begin
          if Assigned(FAccounts) then
            Result := FAccounts.FileAllowed(AId, APeer)
          else
            Result := not FStore.IsAccountTransfer(AId);
        end;
    if Assigned(FAccounts) then
      FFileNode.ReadyToSend :=
        {作用：等待对端重连并认证。使用位置：同账号文件任务。
         实现方法：只对已登记任务核对当前认证连接。写入时间：2026-12-28 03:13。}
        function(AId, APeer: string): Boolean
        begin
          Result := not FAccounts.IsDeviceTransfer(AId) or DeviceOnline(APeer);
        end;
    FFileInviteLog := TStableLogWriter.Create(ChangeFileExt(FConfigPath, '.FileInvites.log'), True);
    FFileInviteLog.Start;
    FFileNode.OnInviteTrace := LogFileInvite;
    FSessionNode.OnFileInviteTrace := LogFileInvite;
    FFileNode.Anomalies := FAnomalies;
    if FAnomalies <> nil then
    begin
      FStableNode.OnTraceTag := FFileNode.TraceTag;
      FStableNode.OnDataSent := FAnomalies.FileData;
    end;
    FSessionNode.FileReceiver := FFileNode;
    FFileNode.Attach(FileSendPin, DataPool, FSessions);
  end;
  if Assigned(FFileNode) then
  begin
    FSharedRequests := TThreadedQueue<TSharedDownload>.Create(32, 0, 0);
    FAccessRequests := TThreadedQueue<IInterface>.Create(16, 0, 0);
    FFileNode.GroupFileReady := GroupFileReady;
    if Assigned(FAccounts) then
      FAccounts.OnGroupsRemoved := PublishShares;
    PublishShares;
  end;
  FStore.ResetAutoSuperNodes;
  APeers := FStore.ReadPeers;
  FPeerProbeUntil := TDictionary<string, TPeerProbeDeadlines>.Create;
  for APeer in APeers do
    if APeer.IsFriend then
      FChatNode.AllowProfilePeer(GUIDToString(APeer.Id));
  if AEnablePeerListClient or Settings.RelayServerEnabled then
  begin
    if Settings.RelayServerEnabled then
      FStack.UdpNode.EnableOutboundHistory;
    FSuperNodeVerification := TSuperNodeVerification.Create(AId, AEnablePeerListClient,
      Settings.RelayServerEnabled, SuperNodePeer, SuperNodePeers, FSessionNode.MatchesRpcProof,
      ExchangeSuperNode, FSessionNode.SendConnectionCommand, ApplyAutoSuperNode,
      FStack.UdpNode.CanConfirmUncontacted, LogConnection, SignSuperNode, VerifySuperNode,
      CheckDirectoryPeer);
  end;
  if AEnableProfile then
  begin
    FProfileQueue := TQueue<TProfilePeer>.Create;
    FProfileCalls := TObjectList<TProfileCall>.Create;
    FProfilePresence := TDictionary<string, string>.Create;
    FProfileNotices := TThreadedQueue<TProfileNotice>.Create(MAX_PROFILE_NOTICES, 0, 0);
    FChatNode.OnFriendConfirmed := QueueFriendProfile;
    FLocalPeer.ConfigureProfileNotices(
      function: TArray<string>
      begin
        Result := FChatNode.ProfilePeerIds;
      end,
      function(APeerId: string): Boolean
      begin
        Result := FSessions.IsOnline(APeerId);
      end, QueueProfileNotice);
    FChatNode.OnPeerOffline := FriendProfileOffline;
  end;
  InstallPeerListService(APeers, AEnablePeerListClient, AEnableProfile);
  for APeer in APeers do
  begin
    if IsEqualGUID(APeer.Id, FLocalId) then
      Continue;
    if APeer.Lan.Port <> 0 then
    begin
      LogConnection(Format('lan.cached_candidate peer=%s endpoint=%s:%d',
        [GUIDToString(APeer.Id), APeer.Lan.IP, APeer.Lan.Port]));
      FStack.AddLanCandidate(APeer.Id, APeer.Lan);
      TrackPeerProbe(APeer.Id, pesLan);
    end;
    if APeer.Wan.Port <> 0 then
    begin
      LogConnection(Format('wan.cached_candidate peer=%s endpoint=%s:%d',
        [GUIDToString(APeer.Id), APeer.Wan.IP, APeer.Wan.Port]));
      FStack.TrackCachedWan(APeer.Id, APeer.Wan, AEnablePeerListClient and Assigned(FPeerListRpc), True);
      TrackPeerProbe(APeer.Id, pesWan);
    end;
  end;
  FDiscoveryBase.IP := Settings.DiscoveryServerIP;
  FDiscoveryBase.Port := Settings.DiscoveryServerPort;
  FDiscoveryLastPort := Min(High(Word), Integer(FDiscoveryBase.Port) +
    Settings.DiscoveryServerPortCount - 1);
{$IF NOT (DEFINED(NETEL_RATE_TEST) OR DEFINED(RELEASE))}
  FStack.UdpNode.ConfigureHandshakeTrace(FDiscoveryBase, FDiscoveryLastPort, LogConnection);
{$IFEND}
  ADiscoveryEndpoint := FDiscoveryBase;
  if ADiscoveryEndpoint.IP <> '' then
  begin
    if not ValidPeerListEndpoint(ADiscoveryEndpoint) then
      raise EArgumentException.Create('Invalid discovery server UDP endpoint');
    LogConnection(Format('wan.directory_candidate endpoint=%s:%d',
      [ADiscoveryEndpoint.IP, ADiscoveryEndpoint.Port]));
    if AEnablePeerListClient and Assigned(FPeerListRpc) then
    begin
      FDiscoveryTrustedPeer := TrustedDiscoveryPeer(APeers);
      LoadDiscoveryPort;
      FDiscoveryNextPort := FDiscoveryBase.Port;
      BeginDiscoveryBatch(GetTickCount64, FDiscoverySavedPort);
    end
    else
      FStableNode.AddCandidateEndpoint(ADiscoveryEndpoint);
  end;
  FStartupDetection := TDictionary<string, UInt64>.Create;
  for APeer in APeers do
    if APeer.IsSuperNode and not IsEqualGUID(APeer.Id, FLocalId) then
      FHasMarkedDirectory := True;
  if AEnablePeerListClient and Assigned(FPeerListRpc) then
    FStartupPeers := APeers;
  for APeer in APeers do
  begin
    if IsEqualGUID(APeer.Id, FLocalId) or IsEqualGUID(APeer.Id, TGUID.Empty) then
      Continue;
    if (Length(FStartupPeers) > 0) and HasAutomaticDirectory then
      FStartupDetection.AddOrSetValue(GUIDToString(APeer.Id),
        GetTickCount64 + STARTUP_LAN_DISCOVERY_TIMEOUT_MS + DISCOVERY_LOOKUP_TIMEOUT_MS)
    else if (APeer.Lan.Port <> 0) or (APeer.Wan.Port <> 0) then
      FStartupDetection.AddOrSetValue(GUIDToString(APeer.Id),
        GetTickCount64 + STARTUP_DIRECT_DETECTION_MS);
  end;
  FStack.ActivateConnections;
end;

{作用：为超级节点安装 PeerList RPC 服务。
 使用位置：通讯栈启动前。
 实现方法：校验允许查询的 GUID，发布只读目录并注册实例工厂。
 写入时间：2026-11-25 16:00。}
procedure TP2PApplication.InstallPeerListService(const APeers: TArray<TStoredPeer>;
  AEnableClient, AEnableProfile: Boolean);
var
  ADiscoveryType, AShareType, ABlogType, AProfileType, ALanType, AProbeType: PTypeInfo;
  ADiscoveryFactory: TRpcServiceFactory;
  AShareFactory, ABlogFactory, AProfileFactory, ALanFactory, AProbeFactory: TRpcContextFactory;
begin
  ADiscoveryType := nil;
  AShareType := nil;
  ABlogType := nil;
  AProfileType := nil;
  ALanType := nil;
  AProbeType := nil;
  if Assigned(FSuperNodeVerification) then
  begin
    AProbeType := TypeInfo(ISuperNodeProbeService);
    AProbeFactory := CreateSuperNodeService;
  end;
  if AEnableClient then
  begin
    FLanDirectory := TLanWanDirectory.Create;
    ALanType := TypeInfo(ILanPeerDiscoveryService);
    ALanFactory := CreateLanDirectoryService;
  end;
  if AEnableProfile then
  begin
    AProfileType := TypeInfo(IFriendProfileService);
    AProfileFactory := CreateProfileService;
  end;
  if Assigned(FBlogServices) then
  begin
    ABlogType := TypeInfo(IBlogService);
    ABlogFactory :=
      function(const APeerId: string; ARpcProof: UInt64): IInterface
      begin
        Result := FBlogServices.CreateService(APeerId, ARpcProof);
      end;
  end;
  if Assigned(FSharedRequests) then
  begin
    AShareType := TypeInfo(ISharedFilesService);
    AShareFactory := CreateShareService;
  end;
  if FStartupPeerListEnabled or Assigned(FLanDirectory) then
  begin
    FPeerDirectory := TPeerDiscoveryDirectory.Create;
    FStableNode.OnPeerObservation := RenewPeerObservation;
  end;
  if FStartupPeerListEnabled then
  begin
    FPeerDirectory.Publish(TPeerDiscoveryService.BuildDirectory(APeers, FLocalId));
    ADiscoveryType := TypeInfo(IPeerDiscoveryService);
    ADiscoveryFactory :=
      {作用：创建请求专用的服务。使用位置：RPC 工作线程。
       实现方法：共享只读目录。写入时间：2026-11-25 16:00。}
      function: IInterface
      begin
        Result := TPeerDiscoveryService.Create(FPeerDirectory.Snapshot, FStartupRelayEnabled,
          FPeerDirectory, CheckDirectoryPeer);
      end;
  end;
  if not AEnableClient and not Assigned(ADiscoveryFactory) and
    not Assigned(AShareFactory) and not Assigned(ABlogFactory) and not AEnableProfile and
    not Assigned(AProbeFactory) then
    Exit;
  FPeerListRpc := TP2PRpcChannel.Create(FSessionNode, '', ADiscoveryType, ADiscoveryFactory,
    {作用：检查来源 Peer 的连接。使用位置：RPC 请求进入队列前。
     实现方法：检查既有握手状态。写入时间：2026-11-28 17:30。}
    function(const ASourcePeerId: string): Boolean
    begin
      Result := FSessions.IsOnline(ASourcePeerId);
    end, 4, 32, AShareType, AShareFactory, ABlogType, ABlogFactory,
    AProfileType, AProfileFactory, ALanType, ALanFactory, AProbeType, AProbeFactory);
end;

{作用：创建单次好友资料服务。使用位置：已在线来源的 RPC 请求。
 实现方法：向确认好友提供快照和通知入队入口。写入时间：2026-12-04。}
function TP2PApplication.CreateProfileService(const APeerId: string; ARpcProof: UInt64): IInterface;
var
  AText: string;
  ANotify: TFunc<Boolean>;
begin
  if FChatNode.IsProfilePeer(APeerId) then
    AText := EncodePeerProfile(FLocalPeer.Profile);
  if (AText <> '') and Assigned(FProfileNotices) then
    ANotify :=
      {作用：将入站通知交给通讯线程。使用位置：RPC 请求执行。
       实现方法：入队来源好友 ID 和会话凭据。写入时间：2026-12-20 22:59。}
      function: Boolean
      var
        ANotice: TProfileNotice;
      begin
        ANotice.PeerId := APeerId;
        ANotice.RpcProof := ARpcProof;
        Result := FProfileNotices.PushItem(ANotice) = wrSignaled;
      end;
  Result := TFriendProfileService.Create(AText, ANotify);
end;

{作用：绑定上线事件与资料拉取。使用位置：Session 0 就绪及好友确认。
 实现方法：沿用一次上线周期的拉取去重。写入时间：2026-12-04。}
procedure TP2PApplication.QueueFriendProfile(const APeerId: string);
begin
  FChatNode.SyncReady;
  if Assigned(FAccounts) then
    FAccounts.ConnectionReady;
  QueueProfileCall(APeerId, False, False);
end;

{作用：安排资料拉取或通知。使用位置：好友上线、保存本机资料及收到变更通知。
 实现方法：核对好友及连接代次，并合并尚未开始的同类任务。
 写入时间：2026-12-20 22:59。}
procedure TP2PApplication.QueueProfileCall(const APeerId: string; ANotify, ARefresh: Boolean);
var
  APeer, APending: TProfilePeer;
  ACall: TProfileCall;
  AConnection: IStableConnection;
  ADispatchedBoot: string;
  AStalePull: Boolean;
begin
  if not Assigned(FProfileQueue) or not FSessions.IsOnline(APeerId) then
    Exit;
  if not FChatNode.IsProfilePeer(APeerId) then
  begin
    LogConnection('profile.pull_skipped peer=' + APeerId + ' reason=friend_not_confirmed');
    Exit;
  end;
  AConnection := SecurityConnection(APeerId);
  if not Assigned(AConnection) or not AConnection.StableReady then
    Exit;
  APeer.Id := APeerId;
  APeer.LocalEpoch := AConnection.InboundId;
  APeer.RemoteEpoch := AConnection.OutboundId;
  APeer.RemoteBoot := AConnection.RemoteBoot;
  APeer.Notify := ANotify;
  if (APeer.LocalEpoch = 0) or (APeer.RemoteEpoch = 0) or (APeer.RemoteBoot = '') then
    Exit;
  for APending in FProfileQueue do
    if APending.SameCall(APeer) then
      Exit;
  if not ANotify and not ARefresh then
  begin
    AStalePull := False;
    for ACall in FProfileCalls do
    begin
      if ACall.FPeer.Notify or (ACall.FPeer.Id <> APeer.Id) or
        (ACall.FPeer.RemoteBoot <> APeer.RemoteBoot) then
        Continue;
      if ACall.FPeer.SameCall(APeer) then
        Exit;
      AStalePull := True;
    end;
    if FProfilePresence.TryGetValue(APeer.Id, ADispatchedBoot) and
      (ADispatchedBoot = APeer.RemoteBoot) and not AStalePull then
      Exit;
  end;
  FProfileQueue.Enqueue(APeer);
end;

{作用：接入业务对象发起的资料变更事件。使用位置：通讯所有者线程。
 实现方法：提交当前好友连接上的 RPC 通知任务。写入时间：2026-12-20。}
procedure TP2PApplication.QueueProfileNotice(const APeerId: string);
begin
  QueueProfileCall(APeerId, True, False);
end;

{作用：结束好友的本轮在线周期。使用位置：联系人由在线转为离线。
 实现方法：清除一次性上线触发标识，已缓存资料仍可查看。写入时间：2026-12-04。}
procedure TP2PApplication.FriendProfileOffline(const APeerId: string);
begin
  FProfilePresence.Remove(APeerId);
end;

{作用：核对拉取目标仍是原连接。使用位置：发出调用及接收结果前。
 实现方法：比较 Stable 本地和远端连接代次。写入时间：2026-12-04。}
function TP2PApplication.IsCurrentProfilePeer(const APeer: TProfilePeer): Boolean;
var
  ALocal, ARemote: UInt64;
begin
  Result := FChatNode.IsProfilePeer(APeer.Id) and FSessions.IsOnline(APeer.Id) and
    SecurityEpoch(APeer.Id, ALocal, ARemote) and
    (APeer.LocalEpoch = ALocal) and (APeer.RemoteEpoch = ARemote);
end;

{作用：处理好友资料通知及调用结果。使用位置：通讯所有者循环。
 实现方法：先消费入站通知，再回收响应并启动待处理任务。同一连接的同类调用顺序执行。
 写入时间：2026-12-04。}
procedure TP2PApplication.PumpFriendProfiles;
var
  AIndex, APendingCount: Integer;
  APeer: TProfilePeer;
  ACall: TProfileCall;
  ANotice: TProfileNotice;
  AInFlight: Boolean;
begin
  if not Assigned(FProfileQueue) then
    Exit;
  for AIndex := 1 to PROFILE_NOTICE_BATCH do
  begin
    if FProfileNotices.PopItem(ANotice) <> wrSignaled then
      Break;
    if (ANotice.RpcProof = 0) or FSessionNode.MatchesRpcProof(ANotice.PeerId, ANotice.RpcProof) then
      QueueProfileCall(ANotice.PeerId, False, True);
  end;
  for AIndex := FProfileCalls.Count - 1 downto 0 do
  begin
    ACall := FProfileCalls[AIndex];
    if not ACall.Finished then
      Continue;
    try
      if not IsCurrentProfilePeer(ACall.FPeer) then
        Continue;
      if ACall.FPeer.Notify then
      begin
        if ACall.FNoticeAccepted then
          LogConnection('profile.notify_ok peer=' + ACall.FPeer.Id)
        else
          LogConnection('profile.notify_failed peer=' + ACall.FPeer.Id + ' ' + ACall.FError);
        Continue;
      end;
      try
        if ACall.FError <> '' then
          LogConnection('profile.pull_failed peer=' + ACall.FPeer.Id + ' ' + ACall.FError)
        else if ACall.FText = '' then
          LogConnection('profile.pull_rejected peer=' + ACall.FPeer.Id + ' reason=no_profile_returned')
        else if FChatNode.ReceiveProfile(ACall.FPeer.Id, ACall.FText) then
          LogConnection('profile.pull_ok peer=' + ACall.FPeer.Id)
        else
          LogConnection('profile.pull_rejected peer=' + ACall.FPeer.Id + ' reason=invalid_profile');
      except
        on AError: Exception do
          LogConnection('profile.store_failed peer=' + ACall.FPeer.Id + ' ' + AError.Message);
      end;
    finally
      FProfileCalls.Delete(AIndex);
    end;
  end;
  APendingCount := FProfileQueue.Count;
  while (FProfileCalls.Count < MAX_PROFILE_CALLS) and (APendingCount > 0) do
  begin
    Dec(APendingCount);
    APeer := FProfileQueue.Dequeue;
    if not IsCurrentProfilePeer(APeer) then
      Continue;
    AInFlight := False;
    for ACall in FProfileCalls do
      if ACall.FPeer.SameCall(APeer) then
      begin
        AInFlight := True;
        Break;
      end;
    if AInFlight then
    begin
      FProfileQueue.Enqueue(APeer);
      Continue;
    end;
    ACall := TProfileCall.Create(FPeerListRpc, APeer);
    FProfileCalls.Add(ACall);
    if not APeer.Notify then
    begin
      FProfilePresence.AddOrSetValue(APeer.Id, APeer.RemoteBoot);
      LogConnection('profile.pull_start peer=' + APeer.Id);
    end;
    ACall.Start;
  end;
end;

{作用：打开在线 Peer 的 Blog 查询。使用位置：VCL 窗体提交给通讯所有者。
 实现方法：核对在线状态，再交独立线程通过 Session 0 调用。写入时间：2026-12-01 16:34。}
procedure TP2PApplication.BeginBlogQuery(const AQuery: TBlogQuery; const ADone: TBlogQueryReady);
begin
  if not Assigned(FBlogClient) or not FSessions.IsOnline(AQuery.PeerId) then
    raise EInvalidOpException.Create('请先选择在线的 Peer');
  FBlogClient.BeginQuery(FPeerListRpc, AQuery, ADone);
end;

type
  TGroupRequest = class(TInterfacedObject)
    Peer: string;
    Proof: UInt64;
    Done: TEvent;
    Access: TShareAccess;
    destructor Destroy; override;
  end;

{作用：释放查询事件。使用位置：工作池与通讯线程均放弃引用后。
 实现方法：请求独立持有等待句柄，允许调用方提前超时。写入时间：2026-12-29 20:14。}
destructor TGroupRequest.Destroy;
begin
  Done.Free;
  inherited;
end;

{作用：核对当次会话的账号归属。使用位置：博客和共享鉴权。
 实现方法：只接受当前证明对应的公钥，账号异常拒绝好友和分组访问。写入时间：2026-12-29 20:14。}
function TP2PApplication.ResolveSubject(const APeer: string; AProof: UInt64): TAccessSubject;
var
  AKey: string;
begin
  Result := Default(TAccessSubject);
  if Assigned(FAccounts) and (AProof <> 0) and (FSessionNode.DesktopProof(APeer, AKey) = AProof) then
    try
      Result := FAccounts.AccessSubject(APeer, AKey);
    except
      on AError: Exception do
        LogConnection('access.subject_failed ' + AError.ClassName);
    end;
end;

{作用：取得来访账号的好友关系和分组。使用位置：通信线程。
 实现方法：复用当前会话主体，只有有效好友账号才能取得组列表。写入时间：2026-12-30 01:28。}
function TP2PApplication.ResolveShareAccess(const APeer: string; AProof: UInt64): TShareAccess;
var
  ASubject: TAccessSubject;
begin
  Result := Default(TShareAccess);
  ASubject := ResolveSubject(APeer, AProof);
  Result.FriendAccount := ASubject.Link <> '';
  if Result.FriendAccount then
    try
      Result.Groups := FAccounts.MemberGroups(ASubject);
    except
      on AError: Exception do
        LogConnection('access.groups_failed ' + AError.ClassName);
    end;
end;

{作用：取得单次共享请求的授权。使用位置：RPC 工作池。
 实现方法：存在受限目录时向通信线程查询，超时只允许公开资源。写入时间：2026-12-30 01:28。}
function TP2PApplication.RequestShareAccess(const APeer: string; AProof: UInt64): TShareAccess;
var
  AItem: TLocalShare;
  AJob: TGroupRequest;
  ARef: IInterface;
begin
  Result := Default(TShareAccess);
  if (AProof = 0) or not Assigned(FAccounts) then
    Exit;
  for AItem in ShareSnapshot do
    if AItem.Scope in [ssFriends, ssAccessGroups] then
    begin
      AJob := TGroupRequest.Create;
      ARef := AJob;
      AJob.Peer := APeer;
      AJob.Proof := AProof;
      AJob.Done := TEvent.Create(nil, True, False, '');
      if (FAccessRequests.PushItem(ARef) = wrSignaled) and (AJob.Done.WaitFor(1500) = wrSignaled) then
        Result := AJob.Access;
      Exit;
    end;
end;

{作用：交付本次共享权限结果。使用位置：共享轮询。
 实现方法：仅通讯所有者读账号库，事件发布后不再改动结果。写入时间：2026-12-29 20:14。}
procedure TP2PApplication.PumpAccessRequests;
var
  ARef: IInterface;
  AJob: TGroupRequest;
begin
  if FAccessRequests.PopItem(ARef) <> wrSignaled then
    Exit;
  AJob := ARef as TGroupRequest;
  try
    AJob.Access := ResolveShareAccess(AJob.Peer, AJob.Proof);
  finally
    AJob.Done.SetEvent;
  end;
end;

{作用：复核共享文件权限。使用位置：发送调度和续传。
 实现方法：用当前会话、原共享编号和路径重新核对。写入时间：2026-12-29 20:14。}
function TP2PApplication.GroupFileReady(const APeer, AId, AFolder, AName: string): Boolean;
var
  AKey: string;
  AShare: TLocalShare;
  AProof: UInt64;
begin
  AProof := FSessionNode.DesktopProof(APeer, AKey);
  if AId = '' then
  begin
    // 旧版未记录目录编号的任务不可继承原 Peer 名单。更新服务另行验证签名缓存。
    for AShare in FShareSnapshot do
      if (AShare.Folder = AFolder) and (AShare.Scope = ssPublic) then
        Exit(True);
    Result := False;
    if (AName = UpdateFile) and (UpdateProof(APeer) <> 0) then
      try
        Result := SameText(UpdateFolder(TUpdatePackage.Parse(CachedTicket, 0).Digest), AFolder);
      except
        on AError: Exception do
          LogConnection('update.resume_failed ' + AError.ClassName);
      end;
    Exit;
  end;
  Result := TSharedFilesService.FindAllowed(FShareSnapshot, AId,
    ResolveShareAccess(APeer, AProof), AShare) and (AShare.Folder = AFolder);
end;

{作用：发布已提交的共享配置。使用位置：启动及共享配置变更后。
 实现方法：在锁外读库，用短锁替换供 RPC 工厂读取的快照。
 写入时间：2026-12-01 10:00。}
procedure TP2PApplication.PublishShares;
var
  AShares: TLocalShares;
begin
  AShares := nil;
  try
    AShares := FStore.ReadShares;
  finally
    TMonitor.Enter(FSharedRequests);
    try
      FShareSnapshot := AShares;
    finally
      TMonitor.Exit(FSharedRequests);
    end;
  end;
end;

{作用：取得共享许可快照。使用位置：RPC 工作池。
 实现方法：复制不可变值数组的引用，目录 I/O 在锁外执行。
 写入时间：2026-12-01 10:00。}
function TP2PApplication.ShareSnapshot: TLocalShares;
begin
  TMonitor.Enter(FSharedRequests);
  try
    Result := FShareSnapshot;
  finally
    TMonitor.Exit(FSharedRequests);
  end;
end;

{作用：创建带有实际来源的共享服务。使用位置：RPC 工作池工厂。
 实现方法：使用当前配置快照和现有通讯队列。写入时间：2026-12-01 10:00。}
function TP2PApplication.CreateShareService(const APeerId: string; ARpcProof: UInt64): IInterface;
begin
  Result := TSharedFilesService.Create(ShareSnapshot, APeerId, ARpcProof,
    RequestShareAccess(APeerId, ARpcProof), (ARpcProof <> 0) and FChatNode.IsProfilePeer(APeerId),
    QueueSharedDownload, FAppVersion);
end;

{作用：把远端请求送给文件任务所有者。使用位置：下载 RPC。
 实现方法：向有界队列非阻塞投递，繁忙时拒绝。写入时间：2026-12-01 10:00。}
function TP2PApplication.QueueSharedDownload(const ARequest: TSharedDownload): Boolean;
begin
  Result := FSharedRequests.PushItem(ARequest) = wrSignaled;
end;

{作用：返回本机共享配置。使用位置：通讯所有者响应窗口或诊断。
 实现方法：返回最近一次提交发布的值快照。写入时间：2026-12-01 10:00。}
function TP2PApplication.ReadShares: TLocalShares;
begin
  Result := FShareSnapshot;
end;

{作用：持久化一个共享。使用位置：共享管理窗口。
 实现方法：校验名称、路径及范围，仅发布公开、好友账号或好友分组范围。}
procedure TP2PApplication.SaveShare(const AShare: TLocalShare);
var
  AItem: TLocalShare;
  AChar: Char;
  AGuard: TSharedFilePath;
  AOwner: string;
begin
  AItem := AShare;
  if not (AItem.Scope in [ssPublic, ssFriends, ssAccessGroups]) then
    raise EArgumentException.Create('请选择共享范围');
  AItem.Name := Trim(AShare.Name);
  if (AItem.Name = '') or (Length(AItem.Name) > 120) then
    raise EArgumentException.Create('共享名称须为 1 到 120 个字符');
  for AChar in AItem.Name do
    if Ord(AChar) < 32 then
      raise EArgumentException.Create('共享名称含控制字符');
  if AItem.Id = '' then
    AItem.Id := NewId;
  if not ValidId(AItem.Id) then
    raise EArgumentException.Create('共享编号无效');
  if AShare.Folder = '' then
    raise EArgumentException.Create('请选择共享文件夹');
  AItem.Folder := IncludeTrailingPathDelimiter(ExpandFileName(AShare.Folder));
  try
    AGuard := TSharedFilePath.Create(AItem.Folder);
    AGuard.Free;
  except
    on AError: EOSError do
      if AError.ErrorCode in [ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND] then
        raise EInOutError.Create('共享目录不存在，请重新选择目录后保存。')
      else
        raise;
  end;
  if AItem.Scope <> ssAccessGroups then
    AItem.GroupIds := nil;
  AOwner := '';
  if AItem.Scope = ssAccessGroups then
  begin
    if Assigned(FAccounts) then
      AOwner := FAccounts.AccessOwner;
    if AOwner = '' then
      raise EInvalidOpException.Create('当前账号无法授权群组');
  end;
  FStore.SaveShare(AItem, AOwner);
  PublishShares;
end;

{作用：取消一个目录共享。使用位置：共享管理窗口。
 实现方法：删除已保存的配置并立即发布新许可。写入时间：2026-12-01 10:00。}
procedure TP2PApplication.DeleteShare(const AShareId: string);
begin
  FStore.DeleteShare(AShareId);
  PublishShares;
end;

{作用：启动一次远端共享操作。使用位置：通讯所有者收到窗口命令。
 实现方法：先登记下载路径，再启动独立 RPC 调用线程。
 写入时间：2026-12-01 10:00。}
procedure TP2PApplication.BeginSharedQuery(const AQuery: TShareQuery;
  const ADone: TShareQueryReady);
var
  ARequest: TShareQuery;
  ATransferId: string;
begin
  if Assigned(FSharedThread) then
    raise EInvalidOpException.Create('已有共享请求正在处理');
  if not Assigned(FFileNode) or not FSessions.IsOnline(AQuery.PeerId) then
    raise EInvalidOpException.Create('所选 Peer 当前离线');
  ARequest := AQuery;
  if AQuery.Kind = sqDownload then
  begin
    if not TSharedFilePath.ValidName(AQuery.Name) then
      raise EArgumentException.Create('远端文件名无效');
    ATransferId := NewId;
    FFileNode.ExpectDownload(AQuery.PeerId, AQuery.Name, AQuery.Path, ATransferId);
  end;
  FSharedTransferId := ATransferId;
  FSharedPeerId := AQuery.PeerId;
  FSharedDone := ADone;
  FSharedRows := nil;
  FSharedError := '';
  FSharedThread := TThread.CreateAnonymousThread(
    {作用：执行远端请求。使用位置：共享 RPC 独立线程。
     实现方法：保持请求参数不变，结果交通讯所有者回收。写入时间：2026-12-01 10:00。}
    procedure
    begin
      RunSharedQuery(ARequest, ATransferId);
    end);
  FSharedThread.FreeOnTerminate := False;
  FSharedThread.Start;
end;

{作用：交换一次 RPC 消息。使用位置：共享接口代理。
 实现方法：使用现有通道与选定的 Peer 通讯。写入时间：2026-12-01 10:00。}
function TP2PApplication.ExchangeSharedQuery(const ARequest: string): string;
begin
  Result := FPeerListRpc.ExchangeWith(FSharedPeerId, ARequest);
end;

{作用：调用远端共享接口。使用位置：共享 RPC 独立线程。
 实现方法：绑定目标 Peer，同步等待后保存结果或简短错误。
 写入时间：2026-12-01 10:00。}
procedure TP2PApplication.RunSharedQuery(const AQuery: TShareQuery; const ATransferId: string);
var
  AClient: TP2PRpcClient;
  AProxy: ISharedFilesService;
begin
  try
    AClient := TP2PRpcClient.Create(ExchangeSharedQuery);
    try
      AProxy := AClient.CreateProxy<ISharedFilesService>;
      case AQuery.Kind of
        sqFolders: FSharedRows := AProxy.SharedFolders(AQuery.Offset);
        sqFiles:
          if not AProxy.SharedFiles(AQuery.ShareId, AQuery.Offset, FSharedRows) then
            FSharedError := '共享不可访问，可能已取消或撤销权限';
        sqDownload:
          if not AProxy.RequestSharedFile(AQuery.ShareId, AQuery.Name, ATransferId) then
            FSharedError := '下载请求被拒绝，文件或授权可能已变化';
      end;
    finally
      AProxy := nil;
      AClient.Free;
    end;
  except
    on E: Exception do
      FSharedError := '共享请求失败：' + E.Message;
  end;
end;

{作用：提交获准发送并交付查询结果。使用位置：通讯所有者轮询。
 实现方法：每轮处理一个远端任务并复核最新许可，查询完成后释放线程。
 写入时间：2026-12-01 10:00。}
procedure TP2PApplication.PumpSharedFiles;
var
  ARequest: TSharedDownload;
  AShare: TLocalShare;
  ADone: TShareQueryReady;
begin
  if not Assigned(FSharedRequests) then
    Exit;
  PumpAccessRequests;
  if FSharedRequests.PopItem(ARequest) = wrSignaled then
  begin
    if ARequest.UpdateDigest <> '' then
      SendUpdate(ARequest)
    else if FSessions.IsOnline(ARequest.PeerId) and
      TSharedFilesService.FindAllowed(FShareSnapshot, ARequest.ShareId,
        ResolveShareAccess(ARequest.PeerId, ARequest.RpcProof), AShare) and
      (AShare.Folder = ARequest.Folder) then
      try
        FFileNode.SendSharedFile(ARequest.PeerId, AShare.Folder, ARequest.Name, ARequest.TransferId, AShare.Id);
      except
        on E: EInvalidOpException do
          LogConnection('share.send_rejected ' + ARequest.TransferId + ' ' + E.Message);
      end;
  end;
  if Assigned(FSharedThread) and FSharedThread.Finished then
  begin
    FreeAndNil(FSharedThread);
    if (FSharedError <> '') and (FSharedTransferId <> '') then
      FFileNode.CancelDownload(FSharedTransferId);
    ADone := FSharedDone;
    FSharedDone := nil;
    if Assigned(ADone) then
      ADone(FSharedRows, FSharedError);
  end;
end;

{作用：写入发现和建连阶段日志。使用位置：应用、通讯及 Stable 线程。
 实现方法：添加时间戳后提交已有异步写入器。写入时间：2026-11-29 02:15。}
procedure TP2PApplication.LogConnection(const ALine: string);
begin
  if Assigned(FConnectionLog) then
    FConnectionLog.Submit(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) +
      ' ' + ALine + sLineBreak);
end;

{作用：提交文件邀约日志。使用位置：通讯线程的文件和会话诊断回调。
 实现方法：加本机时间后交后台写入。写入时间：2026-12-18 01:05。}
procedure TP2PApplication.LogFileInvite(const ALine: string);
begin
  FFileInviteLog.Submit(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + ALine);
end;

{作用：记录 VPN 控制阶段。使用位置：通讯线程的 VPN 桥。
 实现方法：复用异步连接日志，传入阶段与关联标识。写入时间：2026-12-11 13:55。}
procedure TP2PApplication.LogVpnDiagnostic(const ALine: string);
begin
  LogConnection('vpn.' + ALine);
end;

{作用：写入远程桌面的统计日志。使用位置：Netel 桌面服务。
 实现方法：使用连接日志的异步写入器和独立业务前缀。写入时间：2026-12-10 11:43。}
procedure TP2PApplication.LogDesktopDiagnostic(const ALine: string);
begin
  LogConnection('desktop.' + ALine);
end;

{$IFDEF NETEL_RATE_TEST}
{作用：记录双机文件验收的两类速率。使用位置：通讯线程发布文件任务快照时。
 实现方法：约每秒采集链路字节增量和任务速率，每个完成任务追加一次平均值，记录留在有界内存中。
 写入时间：2026-12-07 22:25。}
procedure TP2PApplication.SampleTestRates(const AFiles: TArray<TFileTaskSnapshot>;
  AFinal: Boolean);
const
  RATE_INTERVAL_MS = 1000;
  RATE_LINE_LIMIT = 32768;
  RATE_BITS_PER_MEGABIT = 1000000.0;
var
  AFile: TFileTaskSnapshot;
  ANow, AInterval, AElapsed: UInt64;
  ASent, AReceived: Int64;
  APeriodic, AComplete, AFinished: Boolean;
  ADirection: string;
begin
  if FRateLines.Count >= RATE_LINE_LIMIT then
    Exit;
  ANow := GetTickCount64;
  AInterval := ANow - FRateAt;
  AElapsed := ANow - FRateStart;
  APeriodic := AInterval >= RATE_INTERVAL_MS;
  AFinished := False;
  for AFile in AFiles do
  begin
    if AFile.Status = ftsTransferring then
      FRateSawFile := True;
    AComplete := (AFile.Status = ftsComplete) and not FRateCompleted.ContainsKey(AFile.Id);
    if not AComplete and ((AFile.Status <> ftsTransferring) or not APeriodic) then
      Continue;
    if FRateLines.Count >= RATE_LINE_LIMIT then
      Break;
    if AFile.Outgoing then
      ADirection := 'send'
    else
      ADirection := 'receive';
    if AComplete then
    begin
      FRateCompleted.Add(AFile.Id, 0);
      AFinished := True;
      FRateLines.Add(Format('file_rate elapsed_ms=%d transfer=%s direction=%s phase=complete average_mbps=%.3f',
        [AElapsed, AFile.Id, ADirection, AFile.AverageBytesPerSecond * 8 / RATE_BITS_PER_MEGABIT],
        TFormatSettings.Invariant));
    end
    else
      FRateLines.Add(Format('file_rate elapsed_ms=%d transfer=%s direction=%s phase=sample mbps=%.3f',
        [AElapsed, AFile.Id, ADirection, AFile.BytesPerSecond * 8 / RATE_BITS_PER_MEGABIT],
        TFormatSettings.Invariant));
  end;
  if (AInterval = 0) or not (APeriodic or AFinished or AFinal) then
    Exit;
  FStack.UdpNode.ReadLinkRateBytes(ASent, AReceived);
  if (FRateSawFile or AFinished) and (FRateLines.Count < RATE_LINE_LIMIT) then
    FRateLines.Add(Format('link_rate elapsed_ms=%d interval_ms=%d tx_mbps=%.3f rx_mbps=%.3f',
      [AElapsed, AInterval, (ASent - FRateSent) * 8000 / (AInterval * RATE_BITS_PER_MEGABIT),
       (AReceived - FRateReceived) * 8000 / (AInterval * RATE_BITS_PER_MEGABIT)],
      TFormatSettings.Invariant));
  FRateAt := ANow;
  FRateSent := ASent;
  FRateReceived := AReceived;
  FRateSawFile := False;
end;
{$ENDIF}

{作用：读取已配置的超级节点端点。使用位置：启动及查询。
 实现方法：组合已校验的 IPv4 和 UDP 端口。写入时间：2026-11-28 17:30。}
function TP2PApplication.DiscoveryServerEndpoint: TPeerEndpoint;
begin
  Result := FDiscoveryActual;
  if Result.Port = 0 then
    Result := FDiscoveryBase;
end;
{作用：读取当前实例的端口与服务状态。使用位置：通讯所有者发布视图。
 实现方法：读取启动配置、UDP 套接字的绑定端口和目录服务实例。写入时间：2026-12-07 03:15。}
function TP2PApplication.WorkingParameters: TWorkingParameters;
begin
  Result.AppVersion := FAppVersion;
  Result.ConfiguredPort := FStartupPort;
  Result.RdpListenPort := Settings.RdpListenPort;
  Result.BoundPort := FStack.UdpNode.BoundPort;
  Result.DiscoveryConnected := FDiscoveryActual.Port <> 0;
  Result.RelayServerEnabled := FStartupRelayEnabled;
  Result.DirectoryServiceEnabled := Assigned(FPeerDirectory);
end;

{作用：通知在线连接本端正常退出。使用位置：Worker 结束业务循环后。
 实现方法：在拆除业务、路径和网络依赖前调用通讯栈。写入时间：2026-12-31 00:24。}
procedure TP2PApplication.NotifyDisconnect;
begin
  FStack.NotifyDisconnect;
end;

{作用：记录本次运行的程序版本和 UDP 端口。使用位置：Netel 通讯线程启动和正常退出。
 实现方法：读取磁盘上最新的配置，仅合并运行记录并沿用原子替换。写入时间：2026-12-10 21:55。}
procedure TP2PApplication.SaveRuntimeParameters;
begin
  if FAppVersion = '' then
    Exit;
  try
    Settings.SaveCurrentValues([NETEL_VERSION_KEY + '=' + FAppVersion,
      ACTUAL_UDP_PORT_KEY + '=' + IntToStr(FStack.UdpNode.BoundPort)]);
  except
    on AError: Exception do
      LogConnection('runtime_config_write_failed ' + AError.Message);
  end;
end;

{作用：取得本机 Peer 的一次资料快照。使用位置：通讯 Worker 和应用读取入口。
 实现方法：通过 Peer 接口读取整组资料。写入时间：2026-12-20。}
function TP2PApplication.LocalProfile: TPeerProfile;
begin
  Result := FLocalPeer.Profile;
end;

{作用：取得应用实际使用的配置。使用位置：配置读取及独立多节点诊断。
 实现方法：独立实例使用自己的配置，Netel 正常运行直接使用共享对象。
 写入时间：2026-12-20 20:43。}
function TP2PApplication.GetSettings: TAppSettings;
begin
  Result := FLocalSettings;
  if not Assigned(Result) then
    Result := NetelSettings;
end;

{作用：提供配置中的本机用户名。使用位置：通讯视图快照。
 实现方法：读取本机 Peer 的 Name。写入时间：2026-12-20。}
function TP2PApplication.LocalName: string;
begin
  Result := FLocalPeer.Profile.Name;
end;

{作用：提供当前个性签名。使用位置：个人资料页面快照。
 实现方法：读取已提交的运行时值。写入时间：2026-12-04。}
function TP2PApplication.LocalSlogan: string;
begin
  Result := FLocalPeer.Profile.Slogan;
end;

{作用：取得已提交的本机头像。使用位置：通讯视图快照。
 实现方法：读取本机资料所属对象发布的头像。写入时间：2026-12-20。}
function TP2PApplication.GetLocalAvatar: string;
begin
  Result := FLocalPeer.Profile.Encoded;
end;

{作用：写入本机资料块。使用位置：Peer 提交头像和旧版资料时。
 实现方法：保留数据库键和 JSON 格式。写入时间：2026-12-20。}
procedure TP2PApplication.PersistLocalProfile(AProfile: TPeerProfile);
begin
  FStore.WriteState('L:' + AProfile.PeerId, EncodePeerProfile(AProfile));
end;

{作用：保存本机用户头像。使用位置：通讯所有者线程。
 实现方法：写入资料块成功后才替换用于界面快照的头像。写入时间：2026-12-04 22:00。}
procedure TP2PApplication.SaveLocalAvatar(const AEncoded: string);
var
  AProfile: TPeerProfile;
begin
  if (AEncoded = '') or not ValidPeerAvatar(AEncoded) then
    raise EArgumentException.Create('头像数据无效或超出大小限制');
  AProfile.Encoded := AEncoded;
  FLocalPeer.UpdateProfile(AProfile, [pfAvatar], PersistLocalProfile);
end;

{作用：提交本机名字及签名。使用位置：兼容客户端及诊断的独立应用实例。
 实现方法：沿用该实例的资料持久化方式，随后刷新聊天快照。写入时间：2026-12-04。}
procedure TP2PApplication.SaveLocalProfile(const AName, ASlogan: string);
var
  AProfile: TPeerProfile;
  ASnapshot: TSettingsSnapshot;
begin
  AProfile.Name := Trim(AName);
  AProfile.Slogan := Trim(ASlogan);
  if (AProfile.Name = '') or
    (TEncoding.UTF8.GetByteCount(AProfile.Name) > FRIEND_PROFILE_NAME_MAX_BYTES) then
    raise EArgumentException.Create('名字不能为空，最多为 120 个 UTF-8 字节');
  if TEncoding.UTF8.GetByteCount(AProfile.Slogan) > FRIEND_PROFILE_SLOGAN_MAX_BYTES then
    raise EArgumentException.Create('个性签名最多为 240 个 UTF-8 字节');
  if not Assigned(FLocalSettings) or Settings.ProfileInConfig then
  begin
    ASnapshot := Settings.EditSnapshot;
    Settings.SaveEdits(ASnapshot,
      ['Name=' + AProfile.Name, 'Slogan=' + AProfile.Slogan]);
    Exit;
  end;
  FLocalPeer.UpdateProfile(AProfile, [pfName, pfSlogan], PersistLocalProfile);
end;

{作用：提供好友头像列表。使用位置：Worker 快照发布。
 实现方法：返回通讯所有者的只读头像数组。写入时间：2026-12-04 22:00。}
function TP2PApplication.FriendProfiles: TArray<TPeerProfile>;
begin
  Result := FChatNode.FriendProfiles;
end;

{作用：提供好友头像版本。使用位置：Worker 快照发布。
 实现方法：仅在好友头像改变时让 UI 刷新。写入时间：2026-12-04 22:00。}
function TP2PApplication.ProfileVersion: UInt64;
begin
  Result := FChatNode.ProfileVersion;
end;

{作用：删除已确认好友。使用位置：通讯所有者线程处理界面命令。
 实现方法：提交好友删除，并清除资料同步的上线标识。写入时间：2026-12-06 22:16。}
procedure TP2PApplication.RemoveFriend(const APeerId: string);
begin
  FChatNode.RemoveFriend(APeerId);
  if Assigned(FProfilePresence) then
    FriendProfileOffline(APeerId);
end;

{作用：定位身份凭据。使用位置：读取或写入当前身份密钥。
 实现方法：使用数据库内按本机 GUID 区分的状态键。写入时间：2026-12-02 00:57。}
function TP2PApplication.IdentityStateKey: string;
begin
  Result := 'K:' + GUIDToString(FLocalId);
end;

{作用：加载长期签名密钥。使用位置：身份握手。
 实现方法：复用本机身份缓存，无法加载时让认证失败。写入时间：2026-12-02 01:02。}
function TP2PApplication.SigningIdentity: TPeerIdentity;
var
  AUnused: TPeerPublicIdentity;
begin
  Result := nil;
  try
    if LocalIdentity(AUnused) then
      Result := FIdentity;
  except
    on AError: Exception do
      LogConnection('security.local_identity_unavailable');
  end;
end;

{作用：读取对端公钥。使用位置：新建安全会话。
 实现方法：从本地绑定表查询，网络握手不能提供此绑定。写入时间：2026-12-02 01:02。}
function TP2PApplication.ReadSecurityKey(const APeerId: string): string;
begin
  Result := FStore.ReadPeerPublicKey(StringToGUID(APeerId));
end;

{作用：提交账号聊天通知。使用位置：账号服务投递与回执。
 实现方法：连接公钥必须等于已验签设备公钥，沿用可靠 Session 0。写入时间：2026-12-27 00:53。}
function TP2PApplication.SendAccountFrame(const APeer, AKey, AText: string): Boolean;
var
  AConnected: string;
  AProof: UInt64;
begin
  AProof := FSessionNode.DesktopProof(APeer, AConnected);
  Result := (AProof <> 0) and (AConnected = AKey);
  if not Result or (AText = '') then
    Exit;
  try
    if TEncoding.UTF8.GetByteCount(AText) > 16 * 1024 then
      Result := FAccounts.SendParts(APeer, AKey, AText, SendAccountFrame)
    else
      FSessionNode.SendRpc(APeer, srkRequest, AText, AProof);
  except
    on EInvalidOpException do
      Result := False;
    on EArgumentException do
      Result := False;
  end;
end;

function ObservedScope(const AEndpoint: TPeerEndpoint; out AScope: TPeerEndpointScope): Boolean; forward;

{作用：向已连通的好友出示介绍。使用位置：通讯线程投递前。
 实现方法：使用当前双向连接代次，单份失效介绍不影响其他设备投递。写入时间：2026-12-28 22:56。}
procedure TP2PApplication.PresentIntroduction(const APeer: string);
var
  ALocal, ARemote: UInt64;
  AText: string;
begin
  if not SecurityEpoch(APeer, ALocal, ARemote) then
    Exit;
  try
    AText := FAccounts.Presentation(APeer, ALocal, ARemote);
    if AText <> '' then
      FSessionNode.SendIntroduction(APeer, AText);
  except
    on AError: Exception do
      LogConnection('peer.introduction_unavailable peer=' + APeer + ' error=' + AError.ClassName);
  end;
end;

{作用：处理定向介绍。使用位置：通讯线程已认证主控通知。
 实现方法：登记首次设备公钥并加入现有查址流程，不设置好友和额外权限。写入时间：2026-12-28 22:50。}
procedure TP2PApplication.RegisterIntroduction(const AManager, AKey, AText: string);
var
  AIntro: TPeerIntroduction;
  AStored: TArray<TStoredPeer>;
  AEndpoint: TPeerEndpoint;
  AScope: TPeerEndpointScope;
  AId: TGUID;
  AConnection: IStableConnection;
begin
  AIntro := FAccounts.ReceiveIntroduction(AManager, AKey, AText);
  if AIntro.Key = '' then
    Exit;
  AId := StringToGUID(AIntro.Peer);
  AStored := FStore.ReadPeers(False, AIntro.Peer);
  if Length(AStored) <> 1 then
    Exit;
  if AStored[0].PublicKey = '' then
  begin
    FStore.SavePeerPublicKey(AId, AStored[0].Name, AIntro.Key, '');
    // 局域网探测可能早于介绍，旧握手没有对端公钥。只重建本设备的认证上下文。
    FSessionNode.ResetSecurity(AIntro.Peer);
    FAccounts.ConnectionReady;
  end;
  FAccounts.AckIntroduction(AManager, AKey, AIntro, SendAccountFrame);
  if Assigned(SecurityConnection(AIntro.Peer)) or (AIntro.Port <= 0) or (AIntro.Port > 65535) then
    Exit;
  AEndpoint.IP := AIntro.IP;
  AEndpoint.Port := AIntro.Port;
  if not ValidPeerListEndpoint(AEndpoint) then
    Exit;
  if not ObservedScope(AEndpoint, AScope) then
  begin
    AConnection := SecurityConnection(AManager);
    if (AEndpoint.IP <> '127.0.0.1') or not Assigned(AConnection) or
      (AConnection.Endpoint.IP <> '127.0.0.1') then
      Exit;
    AScope := pesLan;
  end;
  if ((AScope = pesLan) and (AStored[0].Lan.Port = 0)) or
    ((AScope = pesWan) and (AStored[0].Wan.Port = 0)) then
    SavePeerEndpoint(AId, '', AEndpoint, AScope, False);
end;

{作用：接收首次介绍及确认。使用位置：Session 0 独立受限入口。
 实现方法：双向签名通过才登记新公钥和重建加密上下文，异常不影响 Stable。写入时间：2026-12-28 22:50。}
procedure TP2PApplication.ReceiveIntroduction(const AData: ICommData);
var
  APeer, AKey, AReply, AName: string;
  AStored: TArray<TStoredPeer>;
  ALocal, ARemote: UInt64;
  AChanged: Boolean;
begin
  APeer := AData.Context.PeerId;
  if not Assigned(FAccounts) or not SecurityEpoch(APeer, ALocal, ARemote) then
    Exit;
  try
    AChanged := FAccounts.VerifyIntroduction(APeer, TEncoding.UTF8.GetString(AData.CopyPayload),
      ALocal, ARemote, AKey, AReply);
    if AReply <> '' then
    begin
      if AChanged then
      begin
        AName := '';
        AStored := FStore.ReadPeers(False, APeer);
        if Length(AStored) = 1 then
          AName := AStored[0].Name;
        FStore.SavePeerPublicKey(StringToGUID(APeer), AName, AKey, '');
      end;
      FSessionNode.SendIntroduction(APeer, AReply);
    end;
    if AChanged then
      FSessionNode.ResetSecurity(APeer);
  except
    on AError: Exception do
      LogConnection('peer.introduction_rejected peer=' + APeer + ' error=' + AError.ClassName);
  end;
end;

{作用：分派账号通知。使用位置：Session 0 已认证消息。
 实现方法：绑定接收时的认证代次，再把数据交账号服务。写入时间：2026-12-27 00:53。}
function TP2PApplication.AccountRpc(const APeer: string; AProof: UInt64; const AText: string): Boolean;
var
  AKey, APayload: string;
begin
  Result := AText.StartsWith('{"jsonrpc":"2.0","method":"AccountPart",') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountFriend') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountSettings') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountPair') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountDeviceRevoke') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountMessage",') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountReceipt",') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountRead') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountIntroduce",') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountRoster",') or
    AText.StartsWith('{"jsonrpc":"2.0","method":"AccountGroup');
  if not Result or (AProof = 0) or (FSessionNode.DesktopProof(APeer, AKey) <> AProof) then
    Exit;
  try
    APayload := AText;
    if AText.StartsWith('{"jsonrpc":"2.0","method":"AccountPart",') or
      AText.StartsWith('{"jsonrpc":"2.0","method":"AccountPair') or
      AText.StartsWith('{"jsonrpc":"2.0","method":"AccountDeviceRevoke') then
      APayload := FAccounts.HandleControl(APeer, AKey, AText, SendAccountFrame);
    if APayload = '' then
      Exit;
    if APayload.StartsWith('{"jsonrpc":"2.0","method":"AccountSettings') then
      FAccounts.HandleSettings(APeer, AKey, APayload, SendAccountFrame)
    else if APayload.StartsWith('{"jsonrpc":"2.0","method":"AccountFriend') then
      FAccounts.HandleFriend(APeer, AKey, APayload, SendAccountFrame)
    else if APayload.StartsWith('{"jsonrpc":"2.0","method":"AccountIntroduce",') then
      RegisterIntroduction(APeer, AKey, APayload)
    else
      FAccounts.HandleText(APeer, AKey, APayload, SendAccountFrame);
  except
    on AError: Exception do
    begin
      if AError is EConvertError then
        FAccounts.RejectProof(APeer);
      LogConnection('account.message_rejected peer=' + APeer + ' error=' + AError.ClassName);
    end;
  end;
end;

{作用：发布原聊天界面的会话。使用位置：通讯 Worker。
 实现方法：将账号会话和有各自标识的既有会话一起交给界面。写入时间：2026-12-27 01:29。}
function TP2PApplication.ConversationViews: TArray<TChatInfo>;
begin
  Result := FChat.Chats;
  if Assigned(FAccounts) then
    Result := FAccounts.ChatViews + Result;
end;

{作用：读取会话快照代次。使用位置：原消息列表和历史刷新。
 实现方法：同时考虑账号消息和旧聊天服务的变动。写入时间：2026-12-27 01:29。}
function TP2PApplication.ConversationVersion: UInt64;
begin
  Result := FChat.Version;
  if Assigned(FAccounts) then
    Inc(Result, FAccounts.ChatVersion);
end;

{作用：读取一个聊天历史页。使用位置：原聊天界面。
 实现方法：按会话标识归属调用账号或现有 Peer 存储。写入时间：2026-12-27 01:29。}
function TP2PApplication.ConversationHistory(const AChat: string; ABefore: Int64;
  ALimit: Integer): TArray<TChatMessage>;
begin
  if Assigned(FAccounts) and TNetelAccounts.IsAccountMessage(AChat) then
    Exit(FAccounts.ChatHistory(AChat, ABefore, ALimit));
  Result := FChat.History(AChat, ABefore, ALimit);
end;

{作用：提交原聊天输入框的文字。使用位置：原消息界面发送操作。
 实现方法：账号消息先落库，再由账号业务向全体有效设备投递。写入时间：2026-12-27 01:29。}
function TP2PApplication.SendConversationText(const AChat, ADraftPeer, AText: string): Integer;
begin
  if Assigned(FAccounts) and FAccounts.Joining and TNetelAccounts.IsAccountChat(AChat) then
    raise EInvalidOpException.Create('正在同步设备归属，请稍后再发');
  if Assigned(FAccounts) and TNetelAccounts.IsAccountGroup(AChat) then
  begin
    FAccounts.SendGroupText(AChat, AText);
    Exit(1);
  end;
  if Assigned(FAccounts) and TNetelAccounts.IsAccountChat(AChat) then
  begin
    FAccounts.SendText(FAccounts.ChatTarget(AChat), AText);
    Exit(1);
  end;
  if ADraftPeer = '' then
    Result := FChat.SendText(AChat, AText)
  else
    Result := FChat.SendDirectText(ADraftPeer, AText);
end;

{作用：新建当前版本的群。使用位置：原消息列表的新建群聊。
 实现方法：正式账号版写入账号群，兼容工程沿用 Peer 群。写入时间：2026-12-27 01:50。}
function TP2PApplication.CreateConversationGroup(const ATitle: string): string;
begin
  if FLocalAccountError <> '' then
    raise EInvalidOpException.Create(FLocalAccountError);
  if Assigned(FAccounts) then
    Exit(FAccounts.CreateGroup(ATitle));
  Result := FChat.CreateGroup(ATitle);
end;

{作用：向群加入所选联系人。使用位置：通讯 Worker 邀请命令。
 实现方法：账号群映射到已验证账号席位。写入时间：2026-12-27 01:50。}
procedure TP2PApplication.InviteConversationMember(const AChat, APeer: string);
begin
  if Assigned(FAccounts) and TNetelAccounts.IsAccountGroup(AChat) then
    FAccounts.AddGroupPeer(AChat, APeer)
  else
    FChat.Invite(AChat, APeer);
end;

{作用：移除群成员。使用位置：群主管理成员。
 实现方法：账号群删除账号席位，原会话仍用 Peer 标识。写入时间：2026-12-27 01:50。}
procedure TP2PApplication.RemoveConversationMember(const AChat, AMember: string);
begin
  if Assigned(FAccounts) and TNetelAccounts.IsAccountGroup(AChat) then
    FAccounts.RemoveGroupAccount(AChat, AMember)
  else
    FChat.RemoveMember(AChat, AMember);
end;

{作用：改群名。使用位置：原聊天标题编辑。
 实现方法：分派到拥有该会话的聊天服务。写入时间：2026-12-27 01:50。}
procedure TP2PApplication.RenameConversationGroup(const AChat, AName: string);
begin
  if Assigned(FAccounts) and TNetelAccounts.IsAccountGroup(AChat) then
    FAccounts.RenameGroup(AChat, AName)
  else
    FChat.RenameGroup(AChat, AName);
end;

{作用：结束群聊。使用位置：原群主确认入口。
 实现方法：账号群保存结束状态，旧群沿用原服务。写入时间：2026-12-27 01:50。}
procedure TP2PApplication.LeaveConversationGroup(const AChat: string);
begin
  if Assigned(FAccounts) and TNetelAccounts.IsAccountGroup(AChat) then
    FAccounts.LeaveGroup(AChat, SendAccountFrame)
  else
    FChat.LeaveGroup(AChat);
end;

{作用：确认好友的账号名单。使用位置：账号页导入。
 实现方法：使用用户已确认的好友关系以及固定 Peer 公钥。写入时间：2026-12-27 00:53。}
procedure TP2PApplication.ImportAccountContact(const AData, AAnchor: string);
var
  AId, AKey: string;
begin
  AId := GUIDToString(StringToGUID(Trim(AAnchor)));
  AKey := VerifiedFriendKey(AId);
  if not Assigned(FAccounts) or (AKey = '') then
    raise EInvalidOpException.Create('请先确认这个 Peer 的好友关系和公钥');
  try
    FAccounts.ImportContact(AData, AId, AKey);
  except
    on AError: Exception do
    begin
      if (AError is EConvertError) or (AError is EInvalidOpException) then
        FAccounts.RejectProof(AId);
      raise;
    end;
  end;
end;

{作用：撤销设备并通知当前连接。使用位置：账号管理页。
 实现方法：先提交新名单，再通过原已认证连接交接撤销结果。写入时间：2026-12-27 01:00。}
procedure TP2PApplication.RevokeAccountDevice(const APeer: string);
begin
  if not Assigned(FAccounts) then
    raise EInvalidOpException.Create('账号管理尚未启动');
  FAccounts.RevokeDevice(APeer);
end;

{作用：发起定向邀请。使用位置：主控账号页。
 实现方法：绑定当前已认证设备公钥。写入时间：2026-12-28 02:57。}
procedure TP2PApplication.InviteDevice(const APeer: string);
var
  AKey: string;
begin
  if not Assigned(FAccounts) or (FSessionNode.DesktopProof(APeer, AKey) = 0) then
    raise EInvalidOpException.Create('请确认对方在线且已相互认证设备公钥');
  FAccounts.InviteOnline(APeer, AKey);
end;

{作用：核验在线设备。使用位置：同账号设备选择。
 实现方法：匹配连接、设备证书与当前名单。写入时间：2026-12-28 02:57。}
function TP2PApplication.DeviceOnline(const APeer: string): Boolean;
var
  AKey: string;
begin
  Result := Assigned(FAccounts) and (FAccounts.DeviceToken(APeer) <> '') and
    (FSessionNode.DesktopProof(APeer, AKey) <> 0) and (FAccounts.ActiveDeviceKey(APeer) = AKey);
end;

{作用：发送同账号文件。使用位置：设备操作。
 实现方法：先固定授权范围再创建任务。写入时间：2026-12-28 02:57。}
function TP2PApplication.SendDeviceFile(const APeer, AToken, APath: string): string;
begin
  if not Assigned(FFileNode) or not DeviceOnline(APeer) then
    raise EInvalidOpException.Create('目标设备离线或未通过认证');
  Result := NewId;
  FAccounts.BindFile(Result, APeer, AToken);
  FFileNode.SendWithId(APeer, APath, Result);
end;

{作用：查询本机好友登记。使用位置：通讯线程的远程桌面授权。
 实现方法：复用好友资料业务的同一份关系记录。写入时间：2026-12-10 11:30。}
function TP2PApplication.IsVerifiedFriend(const APeerId: string): Boolean;
begin
  Result := FChatNode.IsProfilePeer(APeerId);
end;

{作用：读取已登记好友的固定公钥。使用位置：本机离线授权设置。
 实现方法：只对好友条目读取本机身份记录，连接时仍需通过双向认证。
 写入时间：2026-12-10 11:37。}
function TP2PApplication.VerifiedFriendKey(const APeerId: string): string;
begin
  Result := '';
  if IsVerifiedFriend(APeerId) then
    Result := ReadSecurityKey(APeerId);
end;

{作用：读取 Peer 的当前连接。使用位置：认证代次和换钥处理。
 实现方法：按 Peer 关联端点查找，并确认连接声明的 PeerId。写入时间：2026-12-02 01:02。}
function TP2PApplication.SecurityConnection(const APeerId: string): IStableConnection;
var
  AStatus: TStableConnectionStatus;
begin
  Result := nil;
  if FStableNode.SelectedPath(APeerId, AStatus) = sppNone then
    Exit;
  Result := FStableNode.FindConnection(AStatus.Endpoint);
  if Assigned(Result) and ((Result.PeerId <> APeerId) or (Result.InboundId <> AStatus.Generation)) then
    Result := nil;
end;

{作用：读取当前可靠连接的代次。使用位置：会话加密层。
 实现方法：Stable 就绪后返回本地和远端连接编号。写入时间：2026-12-02 01:02。}
function TP2PApplication.SecurityEpoch(const APeerId: string; out ALocal, ARemote: UInt64): Boolean;
var
  AConnection: IStableConnection;
begin
  AConnection := SecurityConnection(APeerId);
  if not Assigned(AConnection) or not AConnection.StableReady then
    Exit(False);
  ALocal := AConnection.InboundId;
  ARemote := AConnection.OutboundId;
  Result := (ALocal <> 0) and (ARemote <> 0);
end;

{作用：使旧密钥停止使用。使用位置：导入新公钥或更换本机密钥后。
 实现方法：清理安全会话并请求连接层重建。写入时间：2026-12-02 01:02。}
procedure TP2PApplication.RestartPeerSecurity(const APeerId: string);
var
  AConnection: IStableConnection;
begin
  FSessionNode.ResetSecurity(APeerId);
  AConnection := SecurityConnection(APeerId);
  if Assigned(AConnection) then
    AConnection.RequestReset;
end;

{作用：切换指定 Peer 的通信模式。使用位置：私聊界面提交用户选择。
 实现方法：保存本次运行的选择，重新建立该 Peer 连接。写入时间：2026-12-02 02:00。}
procedure TP2PApplication.SetPeerPlainMode(const APeerId: string; AEnabled: Boolean);
var
  AId: string;
begin
  AId := GUIDToString(StringToGUID(APeerId));
  if (AId = GUIDToString(FLocalId)) or (AId = GUIDToString(TGUID.Empty)) then
    raise EArgumentException.Create('请选择有效的对端');
  if FSessionNode.PlainOverride(AId) = AEnabled then
    Exit;
  FSessionNode.SetPlainOverride(AId, AEnabled);
  RestartPeerSecurity(AId);
end;

{作用：读取当前公开身份。使用位置：身份管理界面和身份认证。
 实现方法：按需加载已保护的私钥，只返回公开信息。写入时间：2026-12-02 00:57。}
function TP2PApplication.LocalIdentity(out AIdentity: TPeerPublicIdentity): Boolean;
var
  AStored: string;
  AIdentityKey: TPeerIdentity;
begin
  AIdentity := Default(TPeerPublicIdentity);
  AIdentity.Id := FLocalId;
  AIdentity.Name := LocalName;
  if not Assigned(FIdentity) then
  begin
    AStored := FStore.ReadState(IdentityStateKey);
    if AStored = '' then
      Exit(False);
    AIdentityKey := TPeerIdentity.Create;
    try
      AIdentityKey.Restore(TNetEncoding.Base64.DecodeStringToBytes(AStored), FLocalId);
      FIdentity := AIdentityKey;
      AIdentityKey := nil;
    finally
      AIdentityKey.Free;
    end;
  end;
  AIdentity.Key := FIdentity.PublicKey;
  Result := True;
end;

{作用：生成并保存本机密钥。使用位置：通讯线程处理界面申请时。
 实现方法：先保护私钥并写库，再替换内存身份。写入时间：2026-12-02 00:57。}
procedure TP2PApplication.GenerateIdentity(AReplace: Boolean);
var
  AIdentityKey: TPeerIdentity;
  AContact: TContact;
begin
  if Assigned(FAccounts) or (FLocalAccountError <> '') then
    raise EInvalidOpException.Create('已绑定账号的设备需通过账号换证更换密钥');
  if (FStore.ReadState(IdentityStateKey) <> '') and not AReplace then
    raise EInvalidOpException.Create('已存在身份密钥，请明确确认换钥');
  AIdentityKey := TPeerIdentity.Create;
  try
    AIdentityKey.Generate;
    FStore.WriteState(IdentityStateKey,
      TNetEncoding.Base64.EncodeBytesToString(AIdentityKey.Protect(FLocalId)));
    FIdentity.Free;
    FIdentity := AIdentityKey;
    AIdentityKey := nil;
  finally
    AIdentityKey.Free;
  end;
  if AReplace then
    for AContact in FChatNode.Contacts do
      if AContact.Online then
        RestartPeerSecurity(AContact.Id);
end;

{作用：批准设备加入本账号。使用位置：VCL 设备管理页确认后。
 实现方法：核对申请与当前已认证 Peer 公钥，再由账号服务签发。写入时间：2026-12-26 23:31。}
function TP2PApplication.ApproveAccountDevice(const ARequest: string): string;
var
  APeer: TPeerPublicIdentity;
  AKey: string;
begin
  if not Assigned(FAccounts) then
    raise EInvalidOpException.Create('账号管理尚未启动');
  APeer := FAccounts.InspectRequest(ARequest);
  if FSessionNode.DesktopProof(GUIDToString(APeer.Id), AKey) = 0 then
    raise EInvalidOpException.Create('设备需要在线并通过加密认证');
  Result := FAccounts.Approve(ARequest, AKey);
end;

{作用：导入对端公钥。使用位置：通讯线程处理公钥文件。
 实现方法：首次导入直接写库，换钥须匹配用户所确认的旧公钥。写入时间：2026-12-02 00:57。}
function TP2PApplication.ImportPeerIdentity(const AIdentity: TPeerPublicIdentity;
  const AConfirmedKey: string; out APrevious: TPeerPublicIdentity): Boolean;
var
  AStored, AIncoming: string;
begin
  APrevious := Default(TPeerPublicIdentity);
  if IsEqualGUID(AIdentity.Id, FLocalId) or IsEqualGUID(AIdentity.Id, TGUID.Empty) or
    not ValidPeerPublicKey(AIdentity.Key) then
    raise EArgumentException.Create('请选择有效的远端 Peer 公钥');
  AStored := FStore.ReadPeerPublicKey(AIdentity.Id);
  AIncoming := AIdentity.KeyText;
  if (AStored <> '') and (AStored <> AIncoming) and (AStored <> AConfirmedKey) then
  begin
    APrevious.Id := AIdentity.Id;
    APrevious.Key := DecodePeerPublicKey(AStored);
    Exit(False);
  end;
  FStore.SavePeerPublicKey(AIdentity.Id, AIdentity.Name, AIncoming, AStored);
  if Assigned(FConnectionLog) then
    LogConnection(Format('security.key_import peer=%s peer_fp=%s changed=%d',
      [GUIDToString(AIdentity.Id), AIdentity.Fingerprint, Ord(AIncoming <> AStored)]));
  if AIncoming <> AStored then
    RestartPeerSecurity(GUIDToString(AIdentity.Id));
  RefreshPeerList;
  Result := True;
end;

const
  NETEL_UI_STATE_KEY = 'Netel.UiState';

{作用：读取或导入界面状态。使用位置：Netel Worker 首次发布快照前。
 实现方法：优先读取当前库，首次缺少记录时读取同库的旧文件。写入时间：2026-12-06 00:04。}
function TP2PApplication.LoadNetelUiState(const AConfig: string): string;
var
  APath, ALegacyConfig: string;
  ALegacy: TAppSettings;
begin
  Result := FStore.ReadState(NETEL_UI_STATE_KEY);
  if Result <> '' then
    Exit;
  APath := AConfig + '.ui.ini';
  if not FileExists(APath) and SameText(ExtractFileName(AConfig), 'Netel.txt') then
  begin
    ALegacyConfig := ExtractFilePath(AConfig) + 'DelphiP2P.txt';
    if FileExists(ALegacyConfig) and FileExists(ALegacyConfig + '.ui.ini') then
    begin
      ALegacy := TAppSettings.Create;
      try
        try
          ALegacy.LoadFromFile(ALegacyConfig, False);
          if SameFileName(ALegacy.ResolvedDatabasePath, FStartupDatabasePath) then
            APath := ALegacyConfig + '.ui.ini';
        except
          on AError: Exception do
            LogConnection('ui.legacy_config_skipped ' + AError.Message);
        end;
      finally
        ALegacy.Free;
      end;
    end;
  end;
  if FileExists(APath) then
    Result := TFile.ReadAllText(APath, TEncoding.UTF8);
  if Result = '' then
    Result := '[Window]' + sLineBreak;
  SaveNetelUiState(Result);
end;

{作用：保存界面状态。使用位置：Netel Worker 处理备注或关闭。
 实现方法：将完整状态写入当前数据库的 APP_STATE。写入时间：2026-12-06 00:04。}
procedure TP2PApplication.SaveNetelUiState(const AText: string);
begin
  FStore.WriteState(NETEL_UI_STATE_KEY, AText);
end;

{作用：记录已提交候选的握手显示期限。
 使用位置：通讯所有者登记 LAN 或 WAN 端点之后。
 实现方法：同一 GUID 的两个作用域各记一个期限，匹配普通握手的等待时长。
 写入时间：2026-12-14 02:20。}
procedure TP2PApplication.TrackPeerProbe(const APeerId: TGUID; AScope: TPeerEndpointScope);
var
  AId: string;
  ADeadlines: TPeerProbeDeadlines;
begin
  AId := GUIDToString(APeerId);
  FPeerProbeUntil.TryGetValue(AId, ADeadlines);
  ADeadlines[AScope] := GetTickCount64 + PEER_PROBE_DISPLAY_MS;
  FPeerProbeUntil.AddOrSetValue(AId, ADeadlines);
end;

{作用：读取好友目前仍在进行的连接步骤。
 使用位置：通讯所有者生成离线好友的快照。
 实现方法：合并首轮广播和按 GUID 登记的探测，读取正在执行的目录请求并清理过期记录。
 写入时间：2026-12-14 02:20。}
function TP2PApplication.PeerProbeStages(const APeerId: string;
  ANow: UInt64): TPeerConnectionStages;
var
  ADeadlines: TPeerProbeDeadlines;
begin
  Result := [];
  if FPeerProbeUntil.TryGetValue(APeerId, ADeadlines) then
  begin
    if ANow < ADeadlines[pesLan] then
      Include(Result, pcsLanProbe);
    if ANow < ADeadlines[pesWan] then
      Include(Result, pcsWanProbe);
    if Result = [] then
      FPeerProbeUntil.Remove(APeerId);
  end;
  if (FStartupWanAt <> 0) and (ANow < FStartupWanAt) and
    FStartupDetection.ContainsKey(APeerId) then
    Include(Result, pcsLanBroadcast);
  if FQueryActive and (FQueryTarget = APeerId) then
  begin
    if Assigned(FQueryThread) then
    begin
      if FQuerySourceIsLan then
        Include(Result, pcsLanDirectoryRead)
      else
        Include(Result, pcsDirectoryRead);
    end
    else if (Result = []) and
      (not FQueryAutomatic or not FQueryLookup.InBackoff(ANow)) then
      Include(Result, pcsDirectoryWait);
  end;
end;

{作用：报告好友的连接阶段或当前连接类型。使用位置：通讯视图快照。
 实现方法：确认当前握手和传输路径后显示在线，探测和打洞沿用运行状态。
 写入时间：2026-11-29 00:00。}
function TP2PApplication.PeerLink(const AContact: TContact): TPeerLink;
var
  ADeadline, ANow: UInt64;
  APeerId: TGUID;
  ADirectConfirmed, AHasConnection: Boolean;
  AStage: TConnectStage;
  AStatus: TStableConnectionStatus;
begin
  Result := Default(TPeerLink);
  ANow := GetTickCount64;
  Result.IsFriend := FChatNode.IsProfilePeer(AContact.Id);
  Result.ForcePlain := FSessionNode.PlainOverride(AContact.Id);
  Result.AccountWarning := Assigned(FAccounts) and FAccounts.AccountWarning(AContact.Id);
  AHasConnection := False;
  if AContact.Online then
  begin
    FStableNode.ReadReadyPeerPath(AContact.Id, AContact.Endpoint, ADirectConfirmed, AHasConnection);
    case FStableNode.SelectedPath(AContact.Id, AStatus) of
      sppLan: Result.Kind := plLanDirect;
      sppWan: Result.Kind := plWanDirect;
      sppPunched:
        begin
          Result.Kind := plWanDirect;
          Result.HolePunched := True;
        end;
      sppRelay: Result.Kind := plRelayed;
    end;
  end;
  if Result.Kind in [plLanDirect, plWanDirect, plRelayed] then
  begin
    FStartupDetection.Remove(AContact.Id);
    FPeerProbeUntil.Remove(AContact.Id);
    Result.Security := FSessionNode.SecurityStatus(AContact.Id, Result.PeerAuthenticated,
      Result.HandshakeFailure);
    if Result.Kind <> plRelayed then
      Exit;
  end
  else
  begin
    Result.Stages := PeerProbeStages(AContact.Id, ANow);
    if AHasConnection then
    begin
      Result.Kind := plDetecting;
      Include(Result.Stages, pcsHandshake);
    end;
    if FStartupDetection.TryGetValue(AContact.Id, ADeadline) then
    begin
      if (ANow < ADeadline) or
        (FStartupQuery and FQueryActive and SameText(FQueryTarget, AContact.Id)) then
        Result.Kind := plDetecting
      else
        FStartupDetection.Remove(AContact.Id);
    end;
  end;
  if ValidId(AContact.Id) then
  begin
    APeerId := StringToGUID(AContact.Id);
    if not (Result.Kind in [plLanDirect, plWanDirect, plRelayed]) then
    begin
      AStage := FStack.ConnectStage(APeerId, ADeadline);
      case AStage of
        cpWaitSource, cpQuery:
          if Result.Stages * [pcsDirectoryRead, pcsLanDirectoryRead] = [] then
            Include(Result.Stages, pcsDirectoryWait);
        cpWaitLan: Include(Result.Stages, pcsLanProbe);
        cpWaitWan: Include(Result.Stages, pcsWanProbe);
        cpWaitRelay: Result.Stages := [pcsRelayHandshake];
        cpRetry:
          begin
            Result.Stages := [pcsRetry];
            if ADeadline > ANow then
              Result.RetrySeconds := (ADeadline - ANow + 999) div 1000;
          end;
      end;
      if AStage in [cpWaitSource, cpQuery, cpWaitLan, cpWaitWan, cpWaitRelay] then
        Result.Kind := plDetecting;
    end;
    if Result.Kind <> plRelayed then
      Exit;
    case FStack.HolePunch.PeerActivity(APeerId, ANow) of
      hpaInitiating: Include(Result.Stages, pcsPunchStart);
      hpaInvited: Include(Result.Stages, pcsPunchInvite);
    end;
  end;
end;

{作用：登记一次目录查询。使用位置：通讯所有者处理窗口请求或启动发现时。
 实现方法：校验目标，再把输入端点登记为候选并设置握手期限。
 写入时间：2026-11-25 17:00。}
procedure TP2PApplication.BeginPeerListQuery(const APeerId: string;
  const AEndpoint: TPeerEndpoint; const ADone: TPeerRowsReady);
begin
  if FQueryActive then
    raise EInvalidOpException.Create('已有 PeerList 查询正在运行');
  if not Assigned(FPeerListRpc) then
    raise EInvalidOpException.Create('PeerList 客户端未启用');
  FQueryTarget := UpperCase(Trim(APeerId));
  if (FQueryTarget <> '') and (not ValidId(FQueryTarget) or
    IsEqualGUID(StringToGUID(FQueryTarget), TGUID.Empty) or
    SameText(FQueryTarget, GUIDToString(FLocalId))) then
    raise EArgumentException.Create('请输入有效的目标 Peer GUID，或留空查询列表');
  FQueryLocalWan := Default(TPeerEndpoint);
  FQueryCachedWan := Default(TPeerEndpoint);
  FQueryPreferredRelay := Default(TPeerEndpoint);
  FQueryAutomatic := not Assigned(ADone) and (FQueryTarget <> '');
  FQueryTicket := Default(TDirectoryTicket);
  FQueryDiscoveryGeneration := 0;
  FQueryRelaySupported := False;
  FQueryRemoteBoot := '';
  FQueryRemoteAgeMs := 0;
  FQueryDirectories := nil;
  FQuerySourceIsLan := False;
  FQueryAutoSuperNode := False;
  FQueryHasCandidate := False;
  FQueryLookup.BeginRound(GetTickCount64, AUTOMATIC_DIRECTORY_ROUND_MS);
  if FQueryAutomatic then
  begin
    FQuerySearchRound := FStack.SearchRound(StringToGUID(FQueryTarget));
    FQueryDirectories := FStore.ReadPeers(True);
  end;
  FQueryEndpoint := AEndpoint;
  if FQueryEndpoint.IP = '' then
    FQueryEndpoint := DiscoveryServerEndpoint;
  if not FQueryAutomatic and not ValidPeerListEndpoint(FQueryEndpoint) then
    raise EArgumentException.Create('请填写或配置超级节点 IPv4 和 UDP 端口');
  FQueryPeer := '';
  FQueryUsesDiscovery := SameRelayEndpoint(FQueryEndpoint, FDiscoveryBase) or
    SameRelayEndpoint(FQueryEndpoint, FDiscoveryActual);
  if FQueryUsesDiscovery and (FDiscoveryActual.Port = 0) then
    FQueryDeadline := GetTickCount64 + DISCOVERY_LOOKUP_TIMEOUT_MS
  else
    FQueryDeadline := GetTickCount64 + PEER_LIST_CONNECT_TIMEOUT_MS;
  if not FQueryAutomatic and not FQueryUsesDiscovery then
    FStableNode.AddCandidateEndpoint(FQueryEndpoint);
  FQueryDone := ADone;
  FQueryActive := True;
  LogConnection(Format('wan.query_start peer=%s server=%s:%d manual=%s',
    [FQueryTarget, FQueryEndpoint.IP, FQueryEndpoint.Port, BoolToStr(Assigned(ADone), True)]));
end;

{作用：与当前查询目标交换 RPC。使用位置：独立调用线程的类型化代理。
 实现方法：请求按目标 GUID 经应用通道发出。写入时间：2026-11-25 17:00。}
function TP2PApplication.ExchangePeerList(const ARequest: string): string;
begin
  if FQueryAutomatic then
    Result := FPeerListRpc.ExchangeWith(FQueryPeer, ARequest, AUTOMATIC_DIRECTORY_RPC_TIMEOUT_MS)
  else
    Result := FPeerListRpc.ExchangeWith(FQueryPeer, ARequest);
end;

{作用：向在线 LAN Peer 读取目标 WAN 实测地址。使用位置：候选查询线程。
 实现方法：复用 Session 0 RPC 并验证返回的 GUID、年龄和公网地址。
 写入时间：2026-12-13 00:20。}
procedure TP2PApplication.FetchLanCandidate;
var
  AClient: TP2PRpcClient;
  AProxy: ILanPeerDiscoveryService;
  APage: TWanDirectPeersPage;
  ARow: TWanDirectPeer;
  APeer: TStoredPeer;
  AScope: TPeerEndpointScope;
begin
  AClient := TP2PRpcClient.Create(ExchangePeerList);
  try
    AProxy := AClient.CreateProxy<ILanPeerDiscoveryService>;
    APage := AProxy.WanDirectPeers(FQueryTarget, '');
    if Length(APage.Rows) = 0 then
      raise EInvalidOpException.Create('LAN Peer 没有目标的 WAN 直连记录');
    if (Length(APage.Rows) <> 1) or (APage.NextPeerId <> '') then
      raise EConvertError.Create('LAN Peer 返回错误的查询条数');
    ARow := APage.Rows[0];
    if not SameText(ARow.PeerId, FQueryTarget) or (ARow.Port < 1) or
      (ARow.Port > High(Word)) or (ARow.AgeMs < 0) or
      (ARow.AgeMs >= WAN_DIRECT_OBSERVATION_MS) then
      raise EConvertError.Create('LAN Peer 返回无效或过期的端点');
    APeer := Default(TStoredPeer);
    APeer.Id := StringToGUID(ARow.PeerId);
    APeer.Wan.IP := ARow.IP;
    APeer.Wan.Port := ARow.Port;
    if not ValidPeerListEndpoint(APeer.Wan) or not ObservedScope(APeer.Wan, AScope) or
      (AScope <> pesWan) then
      raise EConvertError.Create('LAN Peer 返回的端点不在 WAN');
    FQueryRows := [APeer];
    FQueryRemoteAgeMs := ARow.AgeMs;
  finally
    AProxy := nil;
    AClient.Free;
  end;
end;

{作用：从远端读取并校验所有目录页。使用位置：独立 RPC 调用线程。
 实现方法：使用目标 GUID 发起同步 RPC，把有效记录交给通讯所有者入库。
 写入时间：2026-11-25 17:00。}
procedure TP2PApplication.FetchPeerList;
var
  AClient: TP2PRpcClient;
  AProxy: IPeerDiscoveryService;
  APage: TWanPeerEndpoints;
  AEntry: TWanPeerEndpoint;
  ALocal, ARemote: TWanPeerObservation;
  ARoute: TWanPeerRoute;
  AResolved: Boolean;
  ALocalEndpoint, ARemoteEndpoint: TPeerEndpoint;
  APeer: TStoredPeer;
  AOffset, ACount: Integer;
begin
  if FQuerySourceIsLan then
  begin
    FetchLanCandidate;
    Exit;
  end;
  if FQueryAutoSuperNode and FetchAutoRelayCandidate then
    Exit;
  AClient := TP2PRpcClient.Create(ExchangePeerList);
  try
    AProxy := AClient.CreateProxy<IPeerDiscoveryService>;
    AResolved := False;
    if (FQueryTarget <> '') and (FQueryAutomatic or FQueryUsesDiscovery) then
    begin
      try
        ARoute := AProxy.ResolvePeer(FQueryTarget, GUIDToString(FLocalId));
        AResolved := True;
      except
        // 旧目录把未知方法统一映射为 RPC execution failed。超时等错误交给下一来源。
        on AError: EInvalidOpException do
          if (AError.Message <> 'RPC execution failed') and (AError.Message <> 'RPC method unavailable') then
            raise;
      end;
    end;
    AOffset := 0;
    repeat
      if FQueryTarget = '' then
        APage := AProxy.PeerList(AOffset)
      else
      begin
        if AResolved then
        begin
          if ARoute.Target.Port = 0 then
            raise EInvalidOpException.Create('超级节点没有该 Peer 的 WAN 端点');
          APage := [ARoute.Target];
          if ValidId(ARoute.TargetBootId) and not IsEqualGUID(StringToGUID(ARoute.TargetBootId), TGUID.Empty) then
          begin
            FQueryRemoteBoot := ARoute.TargetBootId;
            if SameText(ARoute.Source.PeerId, GUIDToString(FLocalId)) and
              (ARoute.Source.Port >= 1) and (ARoute.Source.Port <= High(Word)) then
            begin
              ALocalEndpoint.IP := ARoute.Source.IP;
              ALocalEndpoint.Port := ARoute.Source.Port;
              if ValidPeerListEndpoint(ALocalEndpoint) then
              begin
                FQueryLocalWan := ALocalEndpoint;
                FQueryRelaySupported := True;
              end;
            end;
          end;
        end
        else
          APage := AProxy.FindPeer(FQueryTarget);
        if Length(APage) = 0 then
          raise EInvalidOpException.Create('超级节点没有该 Peer 的 WAN 端点');
        if (Length(APage) <> 1) or not SameText(APage[0].PeerId, FQueryTarget) then
          raise EConvertError.Create('超级节点返回了非目标 Peer');
      end;
      ACount := Length(APage);
      if (ACount > PEER_LIST_PAGE_SIZE) or (AOffset + ACount > PEER_LIST_MAX_ROWS) then
        raise EInvalidOpException.Create('PeerList 数据量超出查询上限');
      SetLength(FQueryRows, AOffset + ACount);
      for AEntry in APage do
      begin
        APeer := Default(TStoredPeer);
        if not ValidId(AEntry.PeerId) or (AEntry.Port < 1) or (AEntry.Port > High(Word)) then
          raise EConvertError.Create('远端返回了无效的 Peer GUID 或 UDP 端口');
        APeer.Id := StringToGUID(AEntry.PeerId);
        APeer.Wan.IP := AEntry.IP;
        APeer.Wan.Port := AEntry.Port;
        if IsEqualGUID(APeer.Id, TGUID.Empty) or not ValidPeerListEndpoint(APeer.Wan) then
          raise EConvertError.Create('远端返回了无效的 Peer 端点');
        FQueryRows[AOffset] := APeer;
        Inc(AOffset);
      end;
    until ACount < PEER_LIST_PAGE_SIZE;
    if not AResolved and (FQueryTarget <> '') and (FQueryAutomatic or FQueryUsesDiscovery) then
    begin
      try
        FQueryRelaySupported := AProxy.SupportsRelay;
        APage := nil;
        if FQueryRelaySupported then
        begin
          ARemote := Default(TWanPeerObservation);
          try
            ARemote := AProxy.RecentPeer(FQueryTarget);
          except
            on Exception do
              ARemote := Default(TWanPeerObservation);
          end;
          if (ARemote.Port >= 1) and (ARemote.Port <= High(Word)) then
          begin
            ARemoteEndpoint.IP := ARemote.IP;
            ARemoteEndpoint.Port := ARemote.Port;
            if ValidPeerListEndpoint(ARemoteEndpoint) then
            begin
              FQueryRows[0].Wan := ARemoteEndpoint;
              FQueryRemoteBoot := ARemote.BootId;
              FQueryRemoteAgeMs := ARemote.AgeMs;
            end;
          end;
          ALocal := Default(TWanPeerObservation);
          try
            ALocal := AProxy.RecentPeer(GUIDToString(FLocalId));
          except
            on Exception do
              ALocal := Default(TWanPeerObservation);
          end;
          if (ALocal.Port >= 1) and (ALocal.Port <= High(Word)) then
          begin
            ALocalEndpoint.IP := ALocal.IP;
            ALocalEndpoint.Port := ALocal.Port;
            if ValidPeerListEndpoint(ALocalEndpoint) then
              FQueryLocalWan := ALocalEndpoint;
          end;
          if FQueryLocalWan.Port = 0 then
            APage := AProxy.FindPeer(GUIDToString(FLocalId));
        end;
      except
        on Exception do
          APage := nil;
      end;
      if (Length(APage) = 1) and SameText(APage[0].PeerId, GUIDToString(FLocalId)) and
        (APage[0].Port >= 1) and (APage[0].Port <= High(Word)) then
      begin
        FQueryLocalWan.IP := APage[0].IP;
        FQueryLocalWan.Port := APage[0].Port;
      end;
    end;
  finally
    AProxy := nil;
    AClient.Free;
  end;
end;

{作用：查询自动发现的转发节点当前所见的两端地址。使用位置：目录查询线程。
 实现方法：只查已认证且同时在线的一对 Peer，再沿现有路径尝试直连、转发与后台打洞。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.FetchAutoRelayCandidate: Boolean;
var
  AClient: TP2PRpcClient;
  AProxy: ISuperNodeProbeService;
  ARequest: TSuperNodeRequest;
  AResponse: TSuperNodeResponse;
  ARound: TGUID;
  APeer: TStoredPeer;
  AObserver: TPeerEndpoint;
begin
  Result := False;
  if not ValidId(FQueryTarget) or (CreateGUID(ARound) <> 0) then
    Exit;
  AClient := TP2PRpcClient.Create(ExchangePeerList);
  try
    AProxy := AClient.CreateProxy<ISuperNodeProbeService>;
    ARequest := Default(TSuperNodeRequest);
    ARequest.Operation := SUPER_NODE_ROUTE;
    ARequest.RoundId := GUIDToString(ARound);
    ARequest.CandidateId := FQueryTarget;
    try
      AResponse := AProxy.VerifySuperNode(ARequest);
    except
      on Exception do
        Exit;
    end;
    if not AResponse.Accepted or not AResponse.RelayEnabled or
      not ValidId(AResponse.TargetBootId) or
      (AResponse.Observer.Port < 1) or (AResponse.Observer.Port > High(Word)) or
      (AResponse.First.Address.Port < 1) or (AResponse.First.Address.Port > High(Word)) then
      Exit;
    AObserver.IP := AResponse.Observer.IP;
    AObserver.Port := AResponse.Observer.Port;
    APeer := Default(TStoredPeer);
    APeer.Id := StringToGUID(FQueryTarget);
    APeer.Wan.IP := AResponse.First.Address.IP;
    APeer.Wan.Port := AResponse.First.Address.Port;
    if not IsPublicProbeEndpoint(AObserver) or not IsPublicProbeEndpoint(APeer.Wan) then
      Exit;
    FQueryRows := [APeer];
    FQueryRelaySupported := True;
    FQueryLocalWan := AObserver;
    FQueryRemoteBoot := AResponse.TargetBootId;
    FQueryRemoteAgeMs := 0;
    Result := True;
  finally
    AProxy := nil;
    AClient.Free;
  end;
end;

{作用：取得在线目录服务的 Peer GUID。使用位置：目录查询调度。
 实现方法：按当前联系记录匹配服务器端点，并检查会话可用性。
 写入时间：2026-11-29 00:00。}
function TP2PApplication.OnlineDirectoryPeer(const AEndpoint: TPeerEndpoint): string;
var
  AContact: TContact;
begin
  for AContact in FChat.Contacts do
    if AContact.Online and (AContact.Endpoint.IP = AEndpoint.IP) and
      (AContact.Endpoint.Port = AEndpoint.Port) and FSessions.IsOnline(AContact.Id) then
      Exit(AContact.Id);
  Result := '';
end;

{作用：找出已有本地公钥绑定的发现节点。使用位置：加载 Peer 缓存后。
 实现方法：优先匹配配置端点；顺延范围只有一条已绑定记录时采用该 GUID。
 写入时间：2026-12-07 03:48。}
function TP2PApplication.TrustedDiscoveryPeer(const APeers: TArray<TStoredPeer>): string;
var
  APeer: TStoredPeer;
  ACount: Integer;
begin
  Result := '';
  ACount := 0;
  for APeer in APeers do
    if (APeer.PublicKey <> '') and (APeer.Wan.IP = FDiscoveryBase.IP) and
      (APeer.Wan.Port >= FDiscoveryBase.Port) and
      (APeer.Wan.Port <= FDiscoveryLastPort) then
    begin
      if APeer.Wan.Port = FDiscoveryBase.Port then
        Exit(GUIDToString(APeer.Id));
      Result := GUIDToString(APeer.Id);
      Inc(ACount);
    end;
  if ACount <> 1 then
    Result := '';
end;

{作用：取得能承载目录查询的指定端点连接。使用位置：探测候选和确认已选节点。
 实现方法：仅采用与会话当前 Peer 和地址匹配的 Stable 代次。
 写入时间：2026-12-07 03:48。}
function TP2PApplication.DirectoryConnection(const AEndpoint: TPeerEndpoint): IStableConnection;
var
  ACurrent: IStableConnection;
  APeerId: string;
begin
  Result := FStableNode.FindConnection(AEndpoint);
  if not Assigned(Result) or not Result.StableReady or (Result.State <> scReady) or
    FStack.HasRelayBinding(AEndpoint) then
    Exit(nil);
  APeerId := Result.PeerId;
  if not ValidId(APeerId) or not FSessions.IsOnline(APeerId) then
    Exit(nil);
  ACurrent := SecurityConnection(APeerId);
  if not Assigned(ACurrent) or (ACurrent.InboundId <> Result.InboundId) or
    not SameRelayEndpoint(ACurrent.Endpoint, AEndpoint) then
    Result := nil;
end;

{作用：查询中继邀请中发起方的当前目录端点。使用位置：新打洞事务的诊断通知。
 实现方法：检查同一中继的目录连接，限频发起独立异步诊断。
 写入时间：2026-12-13 01:25。}
procedure TP2PApplication.TraceRelayOffer(const ATransactionId, APeerId: TGUID;
  const ARelay, AOffered: TPeerEndpoint);
var
  ADirectory: IStableConnection;
  APrefix, ATargetId: string;
  AOfferedSnapshot: TPeerEndpoint;
  ANow: UInt64;
begin
  if not Assigned(FConnectionLog) or not Assigned(FPeerListRpc) then
    Exit;
  ANow := GetTickCount64;
  if ANow < FNextRelayObservationAt then
    Exit;
  if Assigned(FRelayObservationThread) then
  begin
    if not FRelayObservationThread.Finished then
      Exit;
    FreeAndNil(FRelayObservationThread);
  end;
  FNextRelayObservationAt := ANow + RELAY_OBSERVATION_INTERVAL_MS;
  ATargetId := GUIDToString(APeerId);
  AOfferedSnapshot := AOffered;
  APrefix := Format('punch.directory_observation tx=%s peer=%s server=%s:%d offered=%s:%d',
    [GUIDToString(ATransactionId), ATargetId, ARelay.IP, ARelay.Port, AOffered.IP, AOffered.Port]);
  ADirectory := DirectoryConnection(ARelay);
  if not Assigned(ADirectory) then
  begin
    LogConnection(APrefix + ' status=directory_not_ready');
    Exit;
  end;
  FRelayObservationPeer := ADirectory.PeerId;
  APrefix := APrefix + ' server_peer=' + FRelayObservationPeer;
  FRelayObservationThread := TThread.CreateAnonymousThread(
    {作用：执行只读查询。使用位置：打洞诊断 RPC 工作线程。
     实现方法：使用候选值快照并直接交接日志。写入时间：2026-12-13 01:25。}
    procedure
    begin
      FetchRelayObservation(APrefix, ATargetId, AOfferedSnapshot);
    end);
  FRelayObservationThread.FreeOnTerminate := False;
  FRelayObservationThread.Start;
end;

{作用：向同一中继发送查询请求。使用位置：独立打洞诊断 RPC。
 实现方法：复用 Session 0 通道和短超时，服务器 GUID 在调用期内由 Worker 保持不变。
 写入时间：2026-12-13 01:25。}
function TP2PApplication.ExchangeRelayObservation(const ARequest: string): string;
begin
  Result := FPeerListRpc.ExchangeWith(FRelayObservationPeer, ARequest, RELAY_OBSERVATION_RPC_MS);
end;

{作用：记录目录端点与邀请端点的比较。使用位置：独立打洞诊断 RPC。
 实现方法：优先短租期观察，兼容旧目录的历史地址。
 写入时间：2026-12-13 01:25。}
procedure TP2PApplication.FetchRelayObservation(const APrefix, ATargetId: string;
  const AOffered: TPeerEndpoint);
var
  AClient: TP2PRpcClient;
  AProxy: IPeerDiscoveryService;
  ARecent: TWanPeerObservation;
  APage: TWanPeerEndpoints;
  AObserved: TPeerEndpoint;
  ASource: string;
  AAgeMs: Integer;
begin
  AClient := TP2PRpcClient.Create(ExchangeRelayObservation);
  try
    try
      AProxy := AClient.CreateProxy<IPeerDiscoveryService>;
      ARecent := Default(TWanPeerObservation);
      try
        ARecent := AProxy.RecentPeer(ATargetId);
      except
        on Exception do
          ARecent := Default(TWanPeerObservation);
      end;
      ASource := 'recent';
      AAgeMs := ARecent.AgeMs;
      AObserved := Default(TPeerEndpoint);
      if (ARecent.Port >= 1) and (ARecent.Port <= High(Word)) and
        (AAgeMs >= 0) and (AAgeMs <= WAN_DIRECT_OBSERVATION_MS) then
      begin
        AObserved.IP := ARecent.IP;
        AObserved.Port := ARecent.Port;
      end;
      if not ValidPeerListEndpoint(AObserved) then
      begin
        ASource := 'last_known';
        AAgeMs := -1;
        APage := AProxy.FindPeer(ATargetId);
        if Length(APage) = 0 then
        begin
          LogConnection(APrefix + ' status=not_found');
          Exit;
        end;
        if (Length(APage) <> 1) or not SameText(APage[0].PeerId, ATargetId) or
          (APage[0].Port < 1) or (APage[0].Port > High(Word)) then
          raise EConvertError.Create('Invalid directory observation');
        AObserved.IP := APage[0].IP;
        AObserved.Port := APage[0].Port;
      end;
      if not ValidPeerListEndpoint(AObserved) then
        raise EConvertError.Create('Invalid observed UDP endpoint');
      LogConnection(APrefix + Format(' status=ok source=%s observed=%s:%d age_ms=%d matches_offer=%s',
        [ASource, AObserved.IP, AObserved.Port, AAgeMs, BoolToStr(SameRelayEndpoint(AObserved, AOffered), True)]));
    except
      on AError: Exception do
        LogConnection(APrefix + ' status=rpc_failed error=' + AError.Message);
    end;
  finally
    AProxy := nil;
    AClient.Free;
  end;
end;

{作用：恢复上次验证成功的目录端口。使用位置：通讯所有者启动发现前。
 实现方法：按服务器 IPv4 和配置起点读本机状态，仅接受当前范围内的端口。
 写入时间：2026-12-30 23:11。}
procedure TP2PApplication.LoadDiscoveryPort;
var
  APort: Integer;
begin
  FDiscoveryPortKey := Format('discovery:%s:%d', [FDiscoveryBase.IP, FDiscoveryBase.Port]);
  try
    APort := StrToIntDef(FStore.ReadState(FDiscoveryPortKey), 0);
    if (APort >= FDiscoveryBase.Port) and (APort <= FDiscoveryLastPort) then
      FDiscoverySavedPort := APort;
  except
    on AError: Exception do
      LogConnection('wan.directory_cache_read_failed error=' + AError.Message);
  end;
end;

{作用：记住已选目录端口。使用位置：通讯所有者完成目录能力与代次复核后。
 实现方法：只在端口变化时写入本机状态，写入异常不影响当前连接。
 写入时间：2026-12-30 23:11。}
procedure TP2PApplication.SaveDiscoveryPort;
begin
  if FDiscoverySavedPort = FDiscoveryActual.Port then
    Exit;
  try
    FStore.WriteState(FDiscoveryPortKey, IntToStr(FDiscoveryActual.Port));
    FDiscoverySavedPort := FDiscoveryActual.Port;
  except
    on AError: Exception do
      LogConnection('wan.directory_cache_write_failed error=' + AError.Message);
  end;
end;

{作用：发布一组发现端口。使用位置：启动、上一组到期或重新查找。
 实现方法：优先单试上次成功端口，失败后从配置起点分批查找，范围用尽后退避。
 写入时间：2026-12-07 03:48。}
procedure TP2PApplication.BeginDiscoveryBatch(ANow: UInt64; APreferredPort: Word);
var
  ACount, AIndex: Integer;
  AEndpoint: TPeerEndpoint;
begin
  FDiscoveryProbedCount := 0;
  FDiscoveryCandidates := nil;
  FDiscoveryChecked := nil;
  if FDiscoveryNextPort = FDiscoveryBase.Port then
    FPortTried := False;
  if FDiscoveryNextPort > FDiscoveryLastPort then
  begin
    FDiscoveryNextPort := FDiscoveryBase.Port;
    FStableNode.SetDiscoveryCandidates(nil);
    FDiscoveryUntil := ANow + DISCOVERY_RETRY_INTERVAL_MS;
    LogConnection(Format('wan.directory_not_ready endpoint=%s:%d checked_through=%d retry_ms=%d',
      [FDiscoveryBase.IP, FDiscoveryBase.Port, FDiscoveryLastPort, DISCOVERY_RETRY_INTERVAL_MS]));
    Exit;
  end;
  ACount := 1;
  if APreferredPort > FDiscoveryBase.Port then
  begin
    FDiscoveryFirstPort := APreferredPort;
    LogConnection(Format('wan.directory_cached_port endpoint=%s:%d configured_port=%d',
      [FDiscoveryBase.IP, APreferredPort, FDiscoveryBase.Port]));
  end
  else
  begin
    if FDiscoveryNextPort <> FDiscoveryBase.Port then
      ACount := Min(DISCOVERY_BATCH_SIZE, FDiscoveryLastPort - FDiscoveryNextPort + 1);
    FDiscoveryFirstPort := FDiscoveryNextPort;
    Inc(FDiscoveryNextPort, ACount);
  end;
  SetLength(FDiscoveryChecked, ACount);
  SetLength(FDiscoveryCandidates, ACount);
  AEndpoint.IP := FDiscoveryBase.IP;
  for AIndex := 0 to High(FDiscoveryCandidates) do
  begin
    AEndpoint.Port := FDiscoveryFirstPort + AIndex;
    FDiscoveryCandidates[AIndex] := AEndpoint;
  end;
  FStableNode.SetDiscoveryCandidates(nil);
  FDiscoveryNextProbeAt := ANow;
  FDiscoveryUntil := ANow + DISCOVERY_BATCH_TIMEOUT_MS;
  LogConnection(Format('wan.directory_batch ip=%s first_port=%d last_port=%d spacing_ms=%d wait_ms=%d',
    [FDiscoveryBase.IP, FDiscoveryFirstPort, FDiscoveryFirstPort + ACount - 1,
     DISCOVERY_PROBE_SPACING_MS, DISCOVERY_BATCH_TIMEOUT_MS]));
end;

{作用：向正验证的候选发送能力 RPC。使用位置：发现探测线程。
 实现方法：复用按请求编号和 Peer GUID 匹配应答的会话通道。写入时间：2026-12-07 03:48。}
function TP2PApplication.ExchangeDiscoveryProbe(const ARequest: string): string;
begin
  Result := FPeerListRpc.ExchangeWith(FDiscoveryProbePeer, ARequest, DISCOVERY_PROBE_RPC_TIMEOUT_MS);
end;

{作用：核实候选提供的目录和转发服务。使用位置：通讯所有者发现候选已经握手。
 实现方法：异步查询能力，配置端口兼容旧目录 RPC。写入时间：2026-12-07 03:48。}
procedure TP2PApplication.BeginDiscoveryProbe(const AConnection: IStableConnection);
var
  AConfigured: Boolean;
begin
  FDiscoveryProbeEndpoint := AConnection.Endpoint;
  FDiscoveryProbePeer := AConnection.PeerId;
  FDiscoveryProbeGeneration := AConnection.InboundId;
  FDiscoveryProbeAccepted := False;
  LogConnection(Format('wan.directory_rpc_start endpoint=%s:%d peer=%s timeout_ms=%d',
    [FDiscoveryProbeEndpoint.IP, FDiscoveryProbeEndpoint.Port, FDiscoveryProbePeer,
     DISCOVERY_PROBE_RPC_TIMEOUT_MS]));
  AConfigured := SameRelayEndpoint(FDiscoveryProbeEndpoint, FDiscoveryBase);
  FDiscoveryThread := TThread.CreateAnonymousThread(
    {作用：执行服务能力查询。使用位置：独立探测线程。
     实现方法：仅配置端口可在能力接口不可用时使用原目录接口。
     写入时间：2026-12-07 03:48。}
    procedure
    var
      AClient: TP2PRpcClient;
      AProxy: IPeerDiscoveryService;
    begin
      AClient := TP2PRpcClient.Create(ExchangeDiscoveryProbe);
      try
        try
          AProxy := AClient.CreateProxy<IPeerDiscoveryService>;
          try
            FDiscoveryProbeAccepted := AProxy.SupportsRelay or AConfigured;
          except
            on AError: EInvalidOpException do
            begin
              LogConnection('wan.directory_rpc_supports_relay_failed peer=' +
                FDiscoveryProbePeer + ' error=' + AError.Message);
              if AConfigured then
              begin
                LogConnection('wan.directory_rpc_peer_list_fallback peer=' + FDiscoveryProbePeer);
                FDiscoveryProbeAccepted := Length(AProxy.PeerList(0)) <= PEER_LIST_PAGE_SIZE;
              end;
            end;
          end;
        except
          on AError: Exception do
          begin
            FDiscoveryProbeAccepted := False;
            LogConnection('wan.directory_rpc_failed peer=' + FDiscoveryProbePeer +
              ' error=' + AError.ClassName + ': ' + AError.Message);
          end;
        end;
      finally
        AProxy := nil;
        AClient.Free;
      end;
    end);
  FDiscoveryThread.FreeOnTerminate := False;
  FDiscoveryThread.Start;
end;

{作用：回收已退出选路的附加端口。使用位置：发现定时器。
  实现方法：先阻止新连接使用，再待已有发送完成后关闭。写入时间：2026-12-29 11:08。}
procedure TP2PApplication.ReleaseIdlePorts(ANow: UInt64);
var
  I: Integer;
  AId: Cardinal;
begin
  if ANow < FPortCleanupAt then
    Exit;
  FPortCleanupAt := ANow + 1000;
  for I := Low(FPortSlots) to High(FPortSlots) do
  begin
    AId := FPortSlots[I];
    if (AId = 0) or (AId = FPortTrial) then
      Continue;
    if not FStack.HolePunch.UsesSocket(AId) and FStableNode.DetachIdleSocket(AId) and
      FStack.UdpNode.TryReleaseSocket(AId) then
    begin
      FPortSlots[I] := 0;
      LogConnection(Format('wan.local_port_released socket_id=%d', [AId]));
    end;
  end;
end;

{作用：结算候选端口。使用位置：发现成功、探测到期或被原路径抢先恢复时。
  实现方法：只提交实际通过目录检查的本地实例。写入时间：2026-12-29 11:08。}
procedure TP2PApplication.FinishPortProbe(ASelected: Cardinal);
begin
  if FPortTrial = 0 then
    Exit;
  FStableNode.FinishSocketTrial(FPortTrial, ASelected = FPortTrial);
  LogConnection(Format('wan.local_port_finish socket_id=%d local_port=%d selected=%d',
    [FPortTrial, FPortNumber, Ord(ASelected = FPortTrial)]));
  FPortProbe := nil;
  FPortProbePin := nil;
  FPortTrial := 0;
  FPortCleanupAt := 0;
end;

{作用：在另一个本地端口探测同一目标。使用位置：配置端点握手超时。
  实现方法：每轮只启动一个独立探测，保留原端口和远端候选查找。写入时间：2026-12-29 11:08。}
procedure TP2PApplication.StartPortProbe(ANow: UInt64);
var
  ACurrent: IStableConnection;
  AReach: TStableReachability;
  I: Integer;
begin
  if FPortTried or (FPortTrial <> 0) or (FDiscoveryFirstPort <> FDiscoveryBase.Port) or
    (FDiscoveryProbedCount = 0) or (FDiscoveryChecked[0] <> 0) then
    Exit;
  FPortTried := True;
  if FPortTarget.Port = 0 then
    FPortTarget := FDiscoveryBase;
  ACurrent := FStableNode.FindConnection(FPortTarget);
  if Assigned(ACurrent) and (ACurrent.State = scReady) then
    Exit;
  if FStableNode.ReadReachability(FPortTarget, AReach) and not AReach.ViaRelay then
    LogConnection('wan.local_port_old_udp_reachable');
  for I := Low(FPortSlots) to High(FPortSlots) do
    if FPortSlots[I] = 0 then
    begin
      FPortDeadline := ANow + LOCAL_PROBE_INTERVAL_MS * LOCAL_PROBE_ATTEMPTS;
      FPortAttempts := 0;
      FPortNextPing := ANow;
      FPortProbe := TLocalPortProbe.Create(FPortTarget, FLocalId, FPortDeadline);
      FPortProbePin := FPortProbe;
      try
        FPortTrial := FStack.UdpNode.OpenProbeSocket(FPortProbePin, FPortNumber);
      except
        on AError: Exception do
          LogConnection('wan.local_port_bind_failed error=' + AError.Message);
      end;
      FPortSlots[I] := FPortTrial;
      if FPortTrial = 0 then
      begin
        FPortProbe := nil;
        FPortProbePin := nil;
      end;
      Exit;
    end;
  LogConnection('wan.local_port_deferred reason=all_sockets_in_use');
end;

{作用：处理备用端口的直接往返。使用位置：通信线程轮询，避开目录 RPC 进行期。
  实现方法：匹配成功后将同一 Socket 接到正常握手，保留后续候选进度。写入时间：2026-12-29 11:08。}
procedure TP2PApplication.PumpPortProbe(ANow: UInt64);
var
  ACurrent: IStableConnection;
  ARecovered: Boolean;
begin
  if not Assigned(FPortProbe) then
    Exit;
  ACurrent := FStableNode.FindConnection(FPortTarget);
  ARecovered := Assigned(ACurrent) and (ACurrent.State = scReady);
  if ARecovered or FPortProbe.Answered then
  begin
    if ARecovered then
      FinishPortProbe(0)
    else
    begin
      LogConnection(Format('wan.local_port_pong endpoint=%s:%d socket_id=%d local_port=%d probe_id=%s',
        [FPortTarget.IP, FPortTarget.Port, FPortTrial, FPortNumber, UIntToStr(FPortProbe.ProbeId)]));
      if not FStableNode.StartSocketTrial(FPortTarget, FPortTrial) or
        not FStack.UdpNode.PromoteSocket(FPortTrial) then
        FinishPortProbe(0);
      FPortProbe := nil;
      FPortProbePin := nil;
    end;
    // 暂停远端轮询。若候选最终未就绪，从被打断的整批重新开始。
    if FDiscoveryFirstPort > FDiscoveryBase.Port then
      FDiscoveryNextPort := FDiscoveryFirstPort;
    FTrialHandshakeStarted := False;
    FDiscoveryCandidates := TArray<TPeerEndpoint>.Create(FPortTarget);
    FDiscoveryFirstPort := FPortTarget.Port;
    FDiscoveryChecked := TArray<UInt64>.Create(0);
    FDiscoveryProbedCount := 1;
    FDiscoveryUntil := ANow + DISCOVERY_BATCH_TIMEOUT_MS;
    FStableNode.SetDiscoveryCandidates(FDiscoveryCandidates);
    Exit;
  end;
  if ANow >= FPortDeadline then
  begin
    LogConnection(Format('wan.local_port_timeout socket_id=%d local_port=%d', [FPortTrial, FPortNumber]));
    FinishPortProbe(0);
    Exit;
  end;
  if (ANow < FPortNextPing) or (FPortAttempts >= LOCAL_PROBE_ATTEMPTS) then
    Exit;
  Inc(FPortAttempts);
  FPortNextPing := ANow + LOCAL_PROBE_INTERVAL_MS;
  FPortProbe.Ping(FPortTrial, FStack.DataPool, FStack.UdpNode.GetSendInPin);
  LogConnection(Format('wan.local_port_ping endpoint=%s:%d socket_id=%d local_port=%d probe_id=%s try=%d',
    [FPortTarget.IP, FPortTarget.Port, FPortTrial, FPortNumber, UIntToStr(FPortProbe.ProbeId), FPortAttempts]));
end;

{作用：推进发现端口查找和已选节点检查。使用位置：通讯所有者目录轮询。
 实现方法：分批候选、验签与能力确认后发布端点，掉线后从配置端口重新查找。
 写入时间：2026-12-07 03:48。}
procedure TP2PApplication.PumpDiscoveryEndpoint;
var
  AConnection: IStableConnection;
  AEndpoint: TPeerEndpoint;
  ANow: UInt64;
  AIndex: Integer;
  AAuthenticated: Boolean;
  AMode: TPeerSecurityMode;
begin
  if FDiscoveryUntil = 0 then
    Exit;
  ANow := GetTickCount64;
  ReleaseIdlePorts(ANow);
  if FDiscoveryActual.Port <> 0 then
  begin
    AConnection := DirectoryConnection(FDiscoveryActual);
    if Assigned(AConnection) and (AConnection.InboundId = FDiscoveryGeneration) and
      SameText(AConnection.PeerId, FDiscoveryPeer) then
      Exit;
    LogConnection(Format('wan.directory_lost endpoint=%s:%d',
      [FDiscoveryActual.IP, FDiscoveryActual.Port]));
    FPortTarget := FDiscoveryActual;
    FDiscoveryActual := Default(TPeerEndpoint);
    FDiscoveryPeer := '';
    FDiscoveryGeneration := 0;
    FStack.SetRelayEndpoint(FDiscoveryBase);
    FStartupPeers := FStore.ReadPeers;
    FStartupPeerIndex := 0;
    FDiscoveryNextPort := FDiscoveryBase.Port;
    BeginDiscoveryBatch(ANow, FPortTarget.Port);
  end;
  if (FDiscoveryProbedCount < Length(FDiscoveryCandidates)) and (ANow >= FDiscoveryNextProbeAt) then
  begin
    Inc(FDiscoveryProbedCount);
    FStableNode.SetDiscoveryCandidates(Copy(FDiscoveryCandidates, 0, FDiscoveryProbedCount));
    FDiscoveryNextProbeAt := ANow + DISCOVERY_PROBE_SPACING_MS;
    FDiscoveryUntil := Max(FDiscoveryUntil, ANow + DISCOVERY_BATCH_TIMEOUT_MS);
  end;
  if Assigned(FDiscoveryThread) then
  begin
    if not FDiscoveryThread.Finished then
      Exit;
    FreeAndNil(FDiscoveryThread);
    AConnection := DirectoryConnection(FDiscoveryProbeEndpoint);
    if FDiscoveryProbeAccepted and Assigned(AConnection) and
      (AConnection.InboundId = FDiscoveryProbeGeneration) and
      SameText(AConnection.PeerId, FDiscoveryProbePeer) then
    begin
      FinishPortProbe(AConnection.LocalSocketId);
      FDiscoveryActual := FDiscoveryProbeEndpoint;
      FDiscoveryPeer := FDiscoveryProbePeer;
      FDiscoveryGeneration := FDiscoveryProbeGeneration;
      FSessionNode.SecurityStatus(FDiscoveryPeer, AAuthenticated);
      if AAuthenticated then
        FDiscoveryTrustedPeer := FDiscoveryPeer;
      FStack.SetRelayEndpoint(FDiscoveryActual);
      FStack.DirectoryAvailable;
      FStableNode.SetDiscoveryCandidates(TArray<TPeerEndpoint>.Create(FDiscoveryActual));
      SaveDiscoveryPort;
      LogConnection(Format('wan.directory_selected endpoint=%s:%d configured_port=%d peer=%s',
        [FDiscoveryActual.IP, FDiscoveryActual.Port, FDiscoveryBase.Port, FDiscoveryPeer]));
      Exit;
    end;
    LogConnection(Format('wan.directory_rejected endpoint=%s:%d peer=%s',
      [FDiscoveryProbeEndpoint.IP, FDiscoveryProbeEndpoint.Port, FDiscoveryProbePeer]));
  end;
  PumpPortProbe(ANow);
  // 试用端口只发起一轮握手。连接本身负责重发，摘除候选防止超时后重复创建。
  if (FPortTrial <> 0) and not Assigned(FPortProbe) and not FTrialHandshakeStarted then
  begin
    AConnection := FStableNode.FindConnection(FPortTarget);
    if Assigned(AConnection) and (AConnection.LocalSocketId = FPortTrial) then
    begin
      FStableNode.SetDiscoveryCandidates(nil);
      FTrialHandshakeStarted := True;
    end;
  end;
  AEndpoint.IP := FDiscoveryBase.IP;
  for AIndex := 0 to FDiscoveryProbedCount - 1 do
  begin
    AEndpoint.Port := FDiscoveryFirstPort + AIndex;
    AConnection := DirectoryConnection(AEndpoint);
    if not Assigned(AConnection) or (AConnection.InboundId = FDiscoveryChecked[AIndex]) then
      Continue;
    if (FDiscoveryTrustedPeer <> '') and
      not SameText(AConnection.PeerId, FDiscoveryTrustedPeer) then
      Continue;
    AMode := FSessionNode.SecurityStatus(AConnection.PeerId, AAuthenticated);
    if not (AMode in [psPlain, psEncrypted]) then
      Continue;
    FDiscoveryChecked[AIndex] := AConnection.InboundId;
    if not AAuthenticated and ((FDiscoveryTrustedPeer <> '') or
      (ReadSecurityKey(AConnection.PeerId) <> '')) then
      Continue;
    BeginDiscoveryProbe(AConnection);
    Exit;
  end;
  if ANow >= FDiscoveryUntil then
  begin
    if (FPortTrial <> 0) and not Assigned(FPortProbe) then
      FinishPortProbe(0)
    else
      StartPortProbe(ANow);
    BeginDiscoveryBatch(ANow);
  end;
end;

{作用：启动时经目录发现仍离线的已知 Peer。使用位置：通讯所有者空闲查询轮次。
 实现方法：已选定服务器时并行寻址，各 Peer 的 LAN 候选仍由选路策略保护。
 写入时间：2026-11-29 00:00。}
procedure TP2PApplication.PumpStartupWanPeers;
var
  APeer: TStoredPeer;
  AId: string;
begin
  if (FStartupPeerIndex >= Length(FStartupPeers)) or
    (FStartupWanAt = 0) or ((FDiscoveryActual.Port = 0) and (GetTickCount64 < FStartupWanAt)) then
    Exit;
  if not HasAutomaticDirectory then
    Exit;
  while FStartupPeerIndex < Length(FStartupPeers) do
  begin
    APeer := FStartupPeers[FStartupPeerIndex];
    Inc(FStartupPeerIndex);
    if IsEqualGUID(APeer.Id, FLocalId) or IsEqualGUID(APeer.Id, TGUID.Empty) then
      Continue;
    AId := GUIDToString(APeer.Id);
    if not NeedsDirectSearch(AId) then
      Continue;
    FStack.RequestDirectory(APeer.Id);
    Exit;
  end;
  FStartupPeers := nil;
end;

{作用：接收自动查证请求。使用位置：Worker 推进目标状态机时。
 实现方法：恢复与普通票据分队，任务内负责去重和过期。写入时间：2026-12-31 20:21。}
procedure TP2PApplication.EnqueueDirectory(const ATicket: TDirectoryTicket);
begin
  if not HasAutomaticDirectory then
    FStack.CompleteDirectory(ATicket, Default(TDiscoveryLookup), True)
  else if ATicket.Recovery then
    FRecoveryQueue.Enqueue(ATicket)
  else
    FDirectoryQueue.Enqueue(ATicket);
end;

{作用：交还一次自动查询的执行槽。使用位置：目录线程结束、无来源或票据失效。
 实现方法：先解除占用，再把游标交还对应任务，过期结果由栈忽略。写入时间：2026-12-31 20:21。}
procedure TP2PApplication.EndDirectory(AExhausted: Boolean);
var
  ATicket: TDirectoryTicket;
begin
  ATicket := FQueryTicket;
  FQueryTicket := Default(TDirectoryTicket);
  FQueryActive := False;
  FStartupQuery := False;
  FQueryRows := nil;
  FQueryError := '';
  if ATicket.Serial <> 0 then
    FStack.CompleteDirectory(ATicket, FQueryLookup, AExhausted);
end;

{作用：记录主路径丢失。使用位置：WAN 策略开始恢复时。
 实现方法：恢复需求保存在本轮状态机，日志只记录触发点。写入时间：2026-12-31 20:21。}
procedure TP2PApplication.QueueWanRecovery(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
begin
  if Assigned(FPeerListRpc) then
    LogConnection('wan.recovery_pending peer=' + GUIDToString(APeerId));
end;

{作用：分配单个自动目录 RPC。使用位置：Worker 每轮调度。
 实现方法：最多连续处理三次恢复后给普通任务一次机会，旧票据不占次数。
 写入时间：2026-12-31 20:21。}
procedure TP2PApplication.PumpWanRecovery;
var
  ATicket: TDirectoryTicket;
  ALookup: TDiscoveryLookup;
  AFailed: TPeerEndpoint;
  AId: string;
begin
  if FQueryActive then
    Exit;
  while (FRecoveryQueue.Count <> 0) or (FDirectoryQueue.Count <> 0) do
  begin
    if (FRecoveryQueue.Count <> 0) and ((FRecoveryBurst < 3) or (FDirectoryQueue.Count = 0)) then
      ATicket := FRecoveryQueue.Dequeue
    else
      ATicket := FDirectoryQueue.Dequeue;
    if not FStack.AcquireDirectory(ATicket, ALookup, AFailed) then
      Continue;
    AId := GUIDToString(ATicket.PeerId);
    if IsEqualGUID(ATicket.PeerId, FLocalId) or SameText(AId, FDiscoveryPeer) or
      not HasAutomaticDirectory or not NeedsDirectSearch(AId) then
    begin
      FStack.CompleteDirectory(ATicket, ALookup, True);
      Continue;
    end;
    try
      BeginPeerListQuery(AId, FDiscoveryActual, nil);
    except
      on E: Exception do
      begin
        FQueryActive := False;
        FStack.CompleteDirectory(ATicket, ALookup, True);
        LogConnection('wan.query_failed peer=' + AId + ' error=' + E.Message);
        Exit;
      end;
    end;
    FQueryTicket := ATicket;
    FQueryLookup := ALookup;
    FQueryCachedWan := AFailed;
    FStartupQuery := FStartupDetection.ContainsKey(AId);
    if ATicket.Recovery then
    begin
      FRecoveryBurst := Min(3, FRecoveryBurst + 1);
      LogConnection('wan.recovery_query peer=' + AId);
    end
    else
      FRecoveryBurst := 0;
    if AFailed.Port <> 0 then
      LogConnection(Format('punch.cache_fallback peer=%s endpoint=%s:%d',
        [AId, AFailed.IP, AFailed.Port]));
    Exit;
  end;
end;

{作用：转发上的打洞失败时申请重新读取两端地址。
 使用位置：缓存超时和寻址模块报告失败时。
 实现方法：按好友 GUID 合并查询，保留原中转节点以优先向它核对观察值。
 写入时间：2026-12-14 03:08。}
procedure TP2PApplication.QueueRelayPunchRefresh(const ARequest: TPunchRequest);
var
  APending, AQueued: TPunchRequest;
  AId: string;
begin
  AId := GUIDToString(ARequest.PeerId);
  if not Assigned(FPeerListRpc) or ((ARequest.Server.Port <> 0) and not FChatNode.IsProfilePeer(AId)) or
    not NeedsDirectSearch(AId, ARequest.Server.Port <> 0) then
    Exit;
  if FQueryActive and (FQueryCachedWan.Port <> 0) and (FQueryTarget = AId) then
    Exit;
  for APending in FCachedWanPunches do
    if IsEqualGUID(APending.PeerId, ARequest.PeerId) then
      Exit;
  AQueued := ARequest;
  AQueued.Round := FStack.SearchRound(ARequest.PeerId);
  FCachedWanPunches.Enqueue(AQueued);
end;

{作用：优先通过中转节点补齐缓存候选缺少的打洞参数。
 使用位置：通讯所有者的自动目录查询调度。
 实现方法：跳过已有直连的目标，复用单一查询槽并保留失败的缓存端点。
 写入时间：2026-12-14 03:08。}
procedure TP2PApplication.PumpCachedWanPunch;
var
  ARequest: TPunchRequest;
  AId: string;
begin
  if not HasAutomaticDirectory then
    Exit;
  while FCachedWanPunches.Count <> 0 do
  begin
    ARequest := FCachedWanPunches.Dequeue;
    AId := GUIDToString(ARequest.PeerId);
    if (ARequest.Round <> FStack.SearchRound(ARequest.PeerId)) or
      not NeedsDirectSearch(AId, ARequest.Server.Port <> 0) then
      Continue;
    BeginPeerListQuery(AId, FDiscoveryActual, nil);
    FQueryCachedWan := ARequest.Candidate;
    FQueryPreferredRelay := ARequest.Server;
    if ARequest.Server.Port <> 0 then
      LogConnection(Format('punch.relay_refresh peer=%s server=%s:%d',
        [AId, ARequest.Server.IP, ARequest.Server.Port]))
    else
      LogConnection(Format('punch.cache_fallback peer=%s endpoint=%s:%d',
        [AId, ARequest.Candidate.IP, ARequest.Candidate.Port]));
    Exit;
  end;
end;

{作用：发现等待同步的离线好友申请对端。使用位置：目录查询空闲轮次。
 实现方法：限速轮转待同步 GUID，复用目录查询和路由流程。写入时间：2026-12-06 23:05。}
procedure TP2PApplication.PumpFriendDiscovery;
var
  ANow: UInt64;
  APeers: TArray<string>;
begin
  ANow := GetTickCount64;
  if ANow < FNextFriendLookup then
    Exit;
  FNextFriendLookup := ANow + FRIEND_LOOKUP_INTERVAL_MS;
  if not HasAutomaticDirectory then
    Exit;
  APeers := FChatNode.OfflineFriendSyncPeers;
  if Length(APeers) = 0 then
    Exit;
  FFriendLookupIndex := FFriendLookupIndex mod Length(APeers);
  FStack.RequestDirectory(StringToGUID(APeers[FFriendLookupIndex]));
  Inc(FFriendLookupIndex);
end;

{作用：经目录定时复查本机已知的离线 Peer。使用位置：目录查询空闲轮次。
 实现方法：每轮读一次本地快照，依次查询仍离线的好友及已有 WAN 记录的 Peer。
 写入时间：2026-12-12 16:40。}
procedure TP2PApplication.PumpOfflinePeerDiscovery;
var
  ANow: UInt64;
  APeer: TStoredPeer;
  AId: string;
begin
  ANow := GetTickCount64;
  if not HasAutomaticDirectory or (ANow < FNextOfflineLookup) then
    Exit;
  if FNextOfflineLookup = 0 then
  begin
    FNextOfflineLookup := ANow + OFFLINE_PEER_SWEEP_INTERVAL_MS;
    Exit;
  end;
  if Length(FOfflineLookupPeers) = 0 then
  begin
    FNextOfflineLookup := ANow + OFFLINE_PEER_SWEEP_INTERVAL_MS;
    FOfflineLookupPeers := FStore.ReadPeers;
    FOfflineLookupIndex := 0;
  end;
  while FOfflineLookupIndex < Length(FOfflineLookupPeers) do
  begin
    APeer := FOfflineLookupPeers[FOfflineLookupIndex];
    Inc(FOfflineLookupIndex);
    if IsEqualGUID(APeer.Id, FLocalId) or IsEqualGUID(APeer.Id, TGUID.Empty) then
      Continue;
    AId := GUIDToString(APeer.Id);
    if SameText(AId, FDiscoveryPeer) or not NeedsDirectSearch(AId) then
      Continue;
    FStack.RequestDirectory(APeer.Id);
    FNextOfflineLookup := ANow + OFFLINE_PEER_LOOKUP_SPACING_MS;
    Exit;
  end;
  FOfflineLookupPeers := nil;
  FNextOfflineLookup := ANow + OFFLINE_PEER_SWEEP_INTERVAL_MS;
end;

{作用：判断是否存在自动查询入口。使用位置：启动和后台复查。
 实现方法：兼顾旧配置和本地标记的节点，查询时另行验证在线身份。
 写入时间：2026-12-12 16:50。}
function TP2PApplication.HasAutomaticDirectory: Boolean;
begin
  Result := Assigned(FPeerListRpc) and (FHasMarkedDirectory or (Length(FLanSources) > 0) or
    (FDiscoveryActual.Port <> 0) or (FDiscoveryBase.IP <> ''));
end;

{作用：选择本轮尚未查询的在线超级节点。使用位置：后台目录查询。
 实现方法：先复用已选目录，之后按本地标记和当前会话代次选择节点。
 写入时间：2026-12-12 16:50。}
function TP2PApplication.SelectQueryDirectory: Boolean;
var
  APeer: TStoredPeer;
  AConnection: IStableConnection;
  APeerId: string;
  AAuthenticated: Boolean;

  {作用：认领一条可用目录连接。使用位置：自动查询选点。
   实现方法：按 GUID 去重并保存端点和代次。写入时间：2026-12-12 16:50。}
  function SelectConnection(const ACandidate: IStableConnection; ALan: Boolean = False;
    AAutoSuperNode: Boolean = False): Boolean;
  begin
    if not Assigned(ACandidate) or SameText(ACandidate.PeerId, FQueryTarget) then
      Exit(False);
    if not FQueryLookup.TakeNext(BoolToStr(ALan, True) + ACandidate.PeerId +
      '/' + UIntToStr(ACandidate.InboundId)) then
      Exit(False);
    FQuerySourceIsLan := ALan;
    FQueryAutoSuperNode := AAutoSuperNode;
    FQueryPeer := ACandidate.PeerId;
    FQueryEndpoint := ACandidate.Endpoint;
    FQueryDiscoveryGeneration := ACandidate.InboundId;
    Result := True;
  end;

begin
  for APeerId in FLanSources do
  begin
    if FQueryCachedWan.Port <> 0 then
      Break;
    AConnection := SecurityConnection(APeerId);
    if Assigned(AConnection) and Assigned(DirectoryConnection(AConnection.Endpoint)) and
      SelectConnection(AConnection, True) then
      Exit(True);
  end;
  if FQueryPreferredRelay.Port <> 0 then
    if SelectConnection(DirectoryConnection(FQueryPreferredRelay)) then
      Exit(True);
  if FDiscoveryActual.Port <> 0 then
    if SelectConnection(DirectoryConnection(FDiscoveryActual)) then
      Exit(True);
  for APeer in FQueryDirectories do
  begin
    if IsEqualGUID(APeer.Id, FLocalId) then
      Continue;
    APeerId := GUIDToString(APeer.Id);
    AConnection := SecurityConnection(APeerId);
    if not Assigned(AConnection) or not SameText(AConnection.PeerId, APeerId) or
      not Assigned(DirectoryConnection(AConnection.Endpoint)) or
      not CanUseMarkedNode(APeer, AConnection.Endpoint) then
      Continue;
    FSessionNode.SecurityStatus(APeerId, AAuthenticated);
    if (APeer.PublicKey <> '') and not AAuthenticated then
      Continue;
    if SelectConnection(AConnection, False, APeer.AutoSuperVerifiedAt <> 0) then
      Exit(True);
  end;
  Result := False;
end;

{作用：更新允许接收转发的本地超级节点。使用位置：通讯线程目录轮询。
 实现方法：核验当前连接及资格，读库失败时只复核已读取的手动节点。
 写入时间：2026-12-12 16:50。}
procedure TP2PApplication.UpdatePermittedRelays;
var
  APeer: TStoredPeer;
  APeers, AManualPeers: TArray<TStoredPeer>;
  AConnection: IStableConnection;
  APeerId: string;
  AAuthenticated: Boolean;
  AEndpoints: TArray<TPeerEndpoint>;
  AReady: TArray<UInt64>;
  AChanged: Boolean;
  ANow: UInt64;
begin
  if not FHasMarkedDirectory then
    Exit;
  ANow := GetTickCount64;
  if ANow < FNextRelayPermitAt then
    Exit;
  FNextRelayPermitAt := ANow + RELAY_PERMIT_INTERVAL_MS;
  try
    APeers := FStore.ReadPeers(True);
  except
    on AError: Exception do
    begin
      LogConnection('supernode.read_failed stage=relay_permit error=' + AError.Message);
      APeers := FManualRelayPeers;
    end;
  end;
  AChanged := False;
  for APeer in APeers do
  begin
    if IsEqualGUID(APeer.Id, FLocalId) then
      Continue;
    if APeer.AutoSuperVerifiedAt = 0 then
      AManualPeers := AManualPeers + [APeer];
    APeerId := GUIDToString(APeer.Id);
    AConnection := SecurityConnection(APeerId);
    if not Assigned(AConnection) or not Assigned(DirectoryConnection(AConnection.Endpoint)) or
      not CanUseMarkedNode(APeer, AConnection.Endpoint) then
      Continue;
    FSessionNode.SecurityStatus(APeerId, AAuthenticated);
    if (APeer.PublicKey = '') or AAuthenticated then
    begin
      AEndpoints := AEndpoints + [AConnection.Endpoint];
      AReady := AReady + [AConnection.InboundId];
      if TArray.IndexOf<UInt64>(FReadyDirectories, AConnection.InboundId) < 0 then
        AChanged := True;
    end;
  end;
  FReadyDirectories := AReady;
  if AChanged then
    FStack.DirectoryAvailable;
  FManualRelayPeers := AManualPeers;
  FStack.SetPermittedRelays(AEndpoints);
end;

{作用：推进握手或收取目录结果。使用位置：通讯所有者循环。
 实现方法：记录超时仍未就绪的目录连接；连接好后启动 RPC 线程，在线程结束后读取结果。
 写入时间：2026-11-25 17:00。}
procedure TP2PApplication.PumpPeerList;
begin
  if Assigned(FAccounts) then
  begin
    try
      FAccounts.PumpControl(GetTickCount64, SendAccountFrame);
    except
      on AError: Exception do
        LogConnection('account.control_failed error=' + AError.ClassName);
    end;
    FAccounts.PumpTexts(GetTickCount64, SendAccountFrame, PresentIntroduction);
  end;
  PumpDiscoveryEndpoint;
  PumpSuperNodeIdentification;
  if Assigned(FSuperNodeVerification) then
    FSuperNodeVerification.Pump(GetTickCount64);
  UpdateLanDirectory(GetTickCount64);
  UpdatePermittedRelays;
  FLocalPeer.PumpProfileNotices;
  PumpFriendProfiles;
  PumpSharedFiles;
  if Assigned(FUpdates) then
    FUpdates.Pump;
  if Assigned(FBlogServices) then
    FBlogServices.Pump(FBlog);
  if Assigned(FBlogClient) then
    FBlogClient.Pump;
  FStack.DiscoverPaths;
  FStack.PumpHolePunch(GetTickCount64);
  if not FQueryActive then
    Exit;
  if Assigned(FQueryThread) then
  begin
    if FQueryThread.Finished then
    begin
      FreeAndNil(FQueryThread);
      CompletePeerList;
    end;
    Exit;
  end;
  if FQueryAutomatic then
  begin
    if ((FQueryTicket.Serial <> 0) and not FStack.IsCurrentQuery(FQueryTicket)) or
      (FQuerySearchRound <> FStack.SearchRound(StringToGUID(FQueryTarget))) or
      not NeedsDirectSearch(FQueryTarget, FQueryPreferredRelay.Port <> 0) then
    begin
      EndDirectory(True);
      Exit;
    end;
    FQueryPeer := '';
    if not FQueryLookup.CanSelect(GetTickCount64) or not SelectQueryDirectory then
    begin
      EndDirectory(True);
      Exit;
    end;
  end
  else if FQueryUsesDiscovery then
  begin
    FQueryEndpoint := FDiscoveryActual;
    FQueryPeer := FDiscoveryPeer;
    FQueryDiscoveryGeneration := FDiscoveryGeneration;
  end
  else
    FQueryPeer := OnlineDirectoryPeer(FQueryEndpoint);
  if FQueryPeer = '' then
  begin
    if GetTickCount64 >= FQueryDeadline then
    begin
      FQueryError := '连接超级节点超时，请检查 IPv4 和 UDP 端口';
      CompletePeerList;
    end;
    Exit;
  end;
  LogConnection('wan.query_sent peer=' + FQueryTarget + ' server_peer=' + FQueryPeer);
  try
    FQueryThread := TThread.CreateAnonymousThread(
      {作用：执行一次目录读取。使用位置：RPC 调用线程。
       实现方法：保存错误供通讯所有者报告。写入时间：2026-11-25 17:00。}
      procedure
      begin
        try
          FetchPeerList;
        except
          on AError: Exception do
            FQueryError := AError.Message;
        end;
      end);
    FQueryThread.FreeOnTerminate := False;
    FQueryThread.Start;
  except
    on E: Exception do
    begin
      FreeAndNil(FQueryThread);
      FQueryError := E.Message;
      CompletePeerList;
    end;
  end;
end;

{作用：推进 WAN 策略的目录查询。使用位置：WAN 策略轮询。
 实现方法：所有离线需求交给各自任务，只有实际查询占用 RPC 槽。
 写入时间：2026-12-18 23:38。}
procedure TP2PApplication.DiscoverWanPaths;
begin
  PumpStartupWanPeers;
  if Assigned(FPeerListRpc) then
    PumpFriendDiscovery;
  PumpOfflinePeerDiscovery;
  PumpWanRecovery;
  if not FQueryActive then
    PumpCachedWanPunch;
end;

{作用：入库并返回表格快照。使用位置：通讯所有者收取一轮结果时。
 实现方法：使用事务持久化，成功后登记候选并刷新目录和本地列表。
 写入时间：2026-11-25 17:00。}
procedure TP2PApplication.CompletePeerList;
var
  ARows: TArray<TStoredPeer>;
  APeer: TStoredPeer;
  ADone: TPeerRowsReady;
  AErrorText: string;
  AStartupRoute: Boolean;
  ASelected: TStableConnectionStatus;
  ADirectory: IStableConnection;
begin
  AStartupRoute := False;
  if FQueryAutomatic and (((FQueryTicket.Serial <> 0) and not FStack.IsCurrentQuery(FQueryTicket)) or
    (FQuerySearchRound <> FStack.SearchRound(StringToGUID(FQueryTarget)))) then
  begin
    EndDirectory(True);
    Exit;
  end;
  if FQueryAutomatic and (FQueryError = '') and
    NeedsDirectSearch(FQueryTarget, FQueryPreferredRelay.Port <> 0) then
  begin
    ADirectory := DirectoryConnection(FQueryEndpoint);
    if not Assigned(ADirectory) or (ADirectory.InboundId <> FQueryDiscoveryGeneration) or
      not SameText(ADirectory.PeerId, FQueryPeer) then
      FQueryError := '目录连接代次已变化';
    if FQueryAutoSuperNode and ((not Assigned(FSuperNodeVerification)) or
      not FSuperNodeVerification.HasLease(FQueryPeer, FQueryEndpoint)) then
      FQueryError := '自动超级节点资格已失效';
  end;
  if not FQueryAutomatic and FQueryUsesDiscovery and (FQueryError = '') and
    ((FDiscoveryActual.Port = 0) or (FQueryDiscoveryGeneration <> FDiscoveryGeneration)) then
    FQueryError := '发现节点已更换，请重试查询';
  FQueryHasCandidate := False;
  try
    if (FQueryError = '') and FQueryAutomatic and
      not NeedsDirectSearch(FQueryTarget, FQueryPreferredRelay.Port <> 0) then
      FQueryRows := nil;
    if FQueryError = '' then
    begin
      LogConnection(Format('wan.query_result peer=%s rows=%d local_endpoint=%s:%d',
        [FQueryTarget, Length(FQueryRows), FQueryLocalWan.IP, FQueryLocalWan.Port]));
      if not FQueryAutomatic then
        FStore.ImportWanPeers(FQueryRows, FLocalId);
      for APeer in FQueryRows do
        if not IsEqualGUID(APeer.Id, FLocalId) and
          (Assigned(FQueryDone) or NeedsDirectSearch(GUIDToString(APeer.Id), FQueryPreferredRelay.Port <> 0)) then
        begin
          if FQueryAutomatic and not FQuerySourceIsLan and not FQueryRelaySupported and
            SameRelayEndpoint(FQueryCachedWan, APeer.Wan) then
          begin
            LogConnection('wan.no_relay_for_failed_endpoint peer=' + FQueryTarget);
            Continue;
          end;
          if FStartupQuery and SameText(GUIDToString(APeer.Id), FQueryTarget) then
            AStartupRoute := True;
          FQueryHasCandidate := True;
          if FQuerySourceIsLan then
          begin
            LogConnection(Format('lan.wan_candidate peer=%s source_peer=%s endpoint=%s:%d',
              [FQueryTarget, FQueryPeer, APeer.Wan.IP, APeer.Wan.Port]));
            FStack.OfferObservedEndpoint(APeer.Id, APeer.Wan,
              WAN_DIRECT_OBSERVATION_MS - FQueryRemoteAgeMs);
          end
          else if FStableNode.SelectedPath(GUIDToString(APeer.Id), ASelected) <> sppNone then
            FStack.OfferObservedEndpoint(APeer.Id, APeer.Wan, WAN_DIRECT_OBSERVATION_MS)
          else if FQueryRelaySupported and ValidPeerListEndpoint(FQueryLocalWan) then
            FStack.TryDirectThenRelay(FQueryEndpoint, FQueryLocalWan, APeer.Wan, APeer.Id,
              FQueryRemoteBoot, FQueryRemoteAgeMs, SameRelayEndpoint(FQueryCachedWan, APeer.Wan),
              FQueryDiscoveryGeneration)
          else
          begin
            LogConnection(Format('punch.skipped reason=no_local_wan_endpoint peer=%s endpoint=%s:%d',
              [GUIDToString(APeer.Id), APeer.Wan.IP, APeer.Wan.Port]));
            FStack.TrackCachedWan(APeer.Id, APeer.Wan, False);
          end;
          TrackPeerProbe(APeer.Id, pesWan);
        end;
      if Assigned(FQueryDone) then
      begin
        RefreshPeerList;
        ARows := FStore.ReadPeers;
      end;
    end;
  except
    on AError: Exception do
      FQueryError := AError.Message;
  end;
  if FStartupQuery and FStartupDetection.ContainsKey(FQueryTarget) then
  begin
    if AStartupRoute and (FQueryError = '') then
      FStartupDetection.AddOrSetValue(FQueryTarget,
        GetTickCount64 + STARTUP_WAN_ROUTE_DETECTION_MS)
    else
      FStartupDetection.Remove(FQueryTarget);
  end;
  if FQueryAutomatic then
  begin
    if FQueryError <> '' then
      LogConnection('wan.query_failed peer=' + FQueryTarget + ' server_peer=' + FQueryPeer +
        ' error=' + FQueryError);
    if (FQueryTicket.Serial <> 0) or FQueryHasCandidate then
      EndDirectory(False);
    FQueryLocalWan := Default(TPeerEndpoint);
    FQueryRelaySupported := False;
    FQueryRemoteBoot := '';
    FQueryRows := nil;
    FQueryError := '';
    Exit;
  end;
  FStartupQuery := False;
  ADone := FQueryDone;
  FQueryActive := False;
  AErrorText := FQueryError;
  if AErrorText <> '' then
    LogConnection('wan.query_failed peer=' + FQueryTarget + ' error=' + AErrorText);
  FQueryDone := nil;
  FQueryRows := nil;
  FQueryError := '';
  if Assigned(ADone) then
    ADone(ARows, AErrorText);
end;

{作用：读取本地 Peer 表快照。使用位置：通讯所有者响应窗口刷新。
 实现方法：复用 Firebird 的读取和排序。写入时间：2026-11-25 17:00。}
function TP2PApplication.ReadPeerRows: TArray<TStoredPeer>;
begin
  Result := FStore.ReadPeers;
end;

{作用：登记用户指定的超级节点识别请求。使用位置：通讯所有者命令队列。
 实现方法：使用指定 IPv4 端点发起普通 UDP 握手，等待当前直连会话就绪。
 写入时间：2026-12-13 06:01。}
procedure TP2PApplication.BeginSuperNodeIdentification(const AEndpoint: TPeerEndpoint;
  const ADone: TSuperNodeIdentified);
begin
  if Assigned(FSuperNodeIdentification) then
    raise EInvalidOpException.Create('已有超级节点识别正在运行');
  if not ValidPeerListEndpoint(AEndpoint) then
    raise EArgumentException.Create('请输入有效的超级节点 IPv4 和 UDP 端口');
  FStableNode.AddCandidateEndpoint(AEndpoint);
  FSuperNodeEndpoint := AEndpoint;
  FSuperNodeDeadline := GetTickCount64 + PEER_LIST_CONNECT_TIMEOUT_MS;
  FSuperNodeIdentification := ADone;
end;

{作用：返回通过当前端点握手取得的 GUID。使用位置：通讯所有者轮询。
 实现方法：按直连会话代次读取已就绪连接，成功或超时后释放回调。
 写入时间：2026-12-13 06:01。}
procedure TP2PApplication.PumpSuperNodeIdentification;
var
  AConnection: IStableConnection;
  ADone: TSuperNodeIdentified;
  APeerId, AError: string;
  AAuthenticated: Boolean;
begin
  if not Assigned(FSuperNodeIdentification) then
    Exit;
  AConnection := DirectoryConnection(FSuperNodeEndpoint);
  if Assigned(AConnection) then
  begin
    APeerId := AConnection.PeerId;
    if not (FSessionNode.SecurityStatus(APeerId, AAuthenticated) in [psPlain, psEncrypted]) then
      APeerId := ''
    else if (ReadSecurityKey(APeerId) <> '') and not AAuthenticated then
    begin
      APeerId := '';
      AError := '超级节点身份未通过已保存公钥的认证';
    end;
  end;
  if (APeerId = '') and (AError = '') then
  begin
    if GetTickCount64 < FSuperNodeDeadline then
      Exit;
    AError := '识别超级节点超时，请检查 IPv4 和 UDP 端口';
  end;
  ADone := FSuperNodeIdentification;
  FSuperNodeIdentification := nil;
  ADone(APeerId, AError);
end;

{作用：保存或取消本机超级节点标记。使用位置：通讯所有者命令队列。
 实现方法：验证用户输入，持久化后更新目录候选及中继准入，返回本地表。
 写入时间：2026-12-13 06:01。}
function TP2PApplication.SetSuperNode(const APeerId: string; const AEndpoint: TPeerEndpoint;
  AEnabled: Boolean): TArray<TStoredPeer>;
var
  AId: TGUID;
  AText: string;
begin
  AText := UpperCase(Trim(APeerId));
  if Length(AText) = 36 then
    AText := '{' + AText + '}';
  if not ValidId(AText) then
    raise EArgumentException.Create('请输入有效的对端 GUID');
  AId := StringToGUID(AText);
  if IsEqualGUID(AId, TGUID.Empty) or IsEqualGUID(AId, FLocalId) then
    raise EArgumentException.Create('请输入有效的对端 GUID');
  if AEnabled then
  begin
    if not ValidPeerListEndpoint(AEndpoint) then
      raise EArgumentException.Create('请输入有效的超级节点 IPv4 和 UDP 端口');
    FStore.SaveSuperNode(AId, AEndpoint);
    FStableNode.AddCandidateEndpoint(AEndpoint);
    RefreshPeerList;
  end
  else
    FStore.SetPeerSuperNode(AId, False);
  Result := FStore.ReadPeers;
  RefreshMarkedDirectories(Result);
end;

{作用：更新候选目录和转发准入快照。使用位置：手动保存与自动资格变化后。
 实现方法：用最新名册同步手动节点，已有路由继续由转发客户端管理。
 写入时间：2026-12-13 13:35。}
procedure TP2PApplication.RefreshMarkedDirectories(const APeers: TArray<TStoredPeer>);
var
  APeer: TStoredPeer;
  ADirectories: TArray<TStoredPeer>;
begin
  FManualRelayPeers := nil;
  for APeer in APeers do
    if APeer.IsSuperNode and not IsEqualGUID(APeer.Id, FLocalId) then
    begin
      ADirectories := ADirectories + [APeer];
      if APeer.AutoSuperVerifiedAt = 0 then
        FManualRelayPeers := FManualRelayPeers + [APeer];
    end;
  FHasMarkedDirectory := Length(ADirectories) > 0;
  if FQueryActive and FQueryAutomatic then
    FQueryDirectories := ADirectories;
  FNextRelayPermitAt := 0;
  if FHasMarkedDirectory then
    UpdatePermittedRelays
  else
    FStack.SetPermittedRelays(nil);
end;

{作用：按建连前命令版本交给相应寻址功能。使用位置：Session 0 入站。
 实现方法：R13 使用独立的协议和对象，原有打洞包仍交给既有事务。
 写入时间：2026-12-13 13:35。}
procedure TP2PApplication.ReceiveDiscoveryCommand(const AData: ICommData);
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
  AProbe: TSuperNodeProbe;
  AContext: TCommContext;
begin
  AData.BorrowPayload(ABytes, AOffset, ACount);
  if ReadSuperNodeProbe(ABytes, AOffset, ACount, AProbe) then
  begin
    if Assigned(FSuperNodeVerification) then
    begin
      AContext := AData.Context;
      FSuperNodeVerification.Receive(AProbe, AData.Endpoint, AContext.RelaySource,
        AContext.RelayServer);
    end;
  end
  else
    FStack.HolePunch.Receive(AData);
end;

{作用：生成验证器可用的身份和路径信息。使用位置：通讯所有者适配层。
 实现方法：仅从已绑定的 Peer 与当前直接会话生成值快照。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.SuperNodePeerSnapshot(const APeer: TStoredPeer): TSuperNodePeer;
var
  AConnection: IStableConnection;
begin
  Result := Default(TSuperNodePeer);
  Result.Id := GUIDToString(APeer.Id);
  Result.Key := APeer.PublicKey;
  Result.Stored := APeer.Wan;
  Result.Manual := APeer.IsSuperNode and (APeer.AutoSuperVerifiedAt = 0);
  Result.Suppressed := APeer.AutoSuperSuppressed;
  Result.Trusted := APeer.IsFriend or Result.Manual or SameText(Result.Id, FDiscoveryTrustedPeer);
  if (Result.Key = '') or IsEqualGUID(APeer.Id, FLocalId) then
    Exit;
  FSessionNode.SecurityStatus(Result.Id, Result.Authenticated);
  if not Result.Authenticated then
    Exit;
  AConnection := SecurityConnection(Result.Id);
  if Assigned(AConnection) and not FStack.IsRelayed(AConnection.Endpoint) and
    Assigned(DirectoryConnection(AConnection.Endpoint)) and ValidId(AConnection.RemoteBoot) then
  begin
    Result.Generation := AConnection.InboundId;
    Result.Direct := AConnection.Endpoint;
    Result.BootId := AConnection.RemoteBoot;
  end;
end;

{作用：按 GUID 读取本机已知 Peer。使用位置：自动验证的身份复核。
 实现方法：单行查询，附上当前连接代次。写入时间：2026-12-13 13:35。}
function TP2PApplication.SuperNodePeer(const AId: string): TSuperNodePeer;
var
  APeers: TArray<TStoredPeer>;
begin
  Result := Default(TSuperNodePeer);
  if not ValidId(AId) then
    Exit;
  APeers := FStore.ReadPeers(False, UpperCase(AId));
  if Length(APeers) = 1 then
    Result := SuperNodePeerSnapshot(APeers[0]);
end;

{作用：读取一轮的候选和协作者。使用位置：验证器选点。
 实现方法：一次读取 Firebird 名册，只返回已认证的公网直连快照。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.SuperNodePeers: TArray<TSuperNodePeer>;
var
  AStored: TStoredPeer;
  APeer: TSuperNodePeer;
  APeers: TList<TSuperNodePeer>;
begin
  APeers := TList<TSuperNodePeer>.Create;
  try
    for AStored in FStore.ReadPeers do
    begin
      APeer := SuperNodePeerSnapshot(AStored);
      if APeer.Authenticated and IsPublicProbeEndpoint(APeer.Direct) then
        APeers.Add(APeer);
    end;
    Result := APeers.ToArray;
  finally
    APeers.Free;
  end;
end;

{作用：传送自动验证控制 RPC。使用位置：验证器后台线程。
 实现方法：复用现有 Session 0 RPC 和单次超时。写入时间：2026-12-13 13:35。}
function TP2PApplication.ExchangeSuperNode(const APeer, ARequest: string): string;
begin
  Result := FPeerListRpc.ExchangeWith(APeer, ARequest, DISCOVERY_PROBE_RPC_TIMEOUT_MS);
end;

{作用：签发仅用于本轮的转发许可。使用位置：候选的验证控制服务。
 实现方法：沿用本机 Netel 身份并在 RPC 中传输 Base64 签名。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.SignSuperNode(const AData: TBytes): string;
var
  ASignature: TEccSignature;
  ABytes: TBytes;
begin
  ASignature := SigningIdentity.Sign(AData);
  SetLength(ABytes, SizeOf(ASignature));
  Move(ASignature, ABytes[0], SizeOf(ASignature));
  Result := TNetEncoding.Base64.EncodeBytesToString(ABytes);
end;

{作用：验证候选签发的转发目的端点。使用位置：探测协作者发包前。
 实现方法：用本地已绑定公钥校验定长 ECC 签名及事务内容。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.VerifySuperNode(const AData: TBytes; const AKey, ASignature: string): Boolean;
var
  AProof: TEccSignature;
  ABytes: TBytes;
  APublicKey: TEccPublicKey;
  AHash: TEccHash;
begin
  Result := False;
  if Length(ASignature) <> ((SizeOf(AProof) + 2) div 3) * 4 then
    Exit;
  try
    ABytes := TNetEncoding.Base64.DecodeStringToBytes(ASignature);
    if Length(ABytes) <> SizeOf(AProof) then
      Exit;
    APublicKey := DecodePeerPublicKey(AKey);
    Move(ABytes[0], AProof, SizeOf(AProof));
    AHash := Sha256Digest(Pointer(AData), Length(AData));
    Result := Ecc256r1Verify(APublicKey, AHash, AProof);
  except
    on EConvertError do
      Exit;
    on EArgumentException do
      Exit;
  end;
end;

{作用：创建绑定调用者的验证服务。使用位置：RPC 池。
 实现方法：委托独立验证器生成请求适配器。写入时间：2026-12-13 13:35。}
function TP2PApplication.CreateSuperNodeService(const APeerId: string;
  ARpcProof: UInt64): IInterface;
begin
  Result := FSuperNodeVerification.CreateService(APeerId, ARpcProof);
end;

{作用：保存自动角色的变化。使用位置：验证器反馈时。
 实现方法：更新 Firebird 及目录快照，沿用手动角色的选路接线。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.ApplyAutoSuperNode(const APeer: TSuperNodePeer;
  AAvailable: Boolean): Boolean;
var
  AId: TGUID;
begin
  AId := StringToGUID(APeer.Id);
  if AAvailable then
    Result := FStore.SaveAutoSuperNode(AId, APeer.Direct)
  else
  begin
    FStore.ClearAutoSuperNode(AId);
    Result := True;
  end;
  if Result then
  begin
    RefreshMarkedDirectories(FStore.ReadPeers(True));
    RefreshPeerList;
  end;
end;

{作用：过滤历史自动标记。使用位置：新目录查询与中继准入。
 实现方法：手动标记按原规则；自动标记须有当前端点的进程内资格。
 写入时间：2026-12-13 13:35。}
function TP2PApplication.CanUseMarkedNode(const APeer: TStoredPeer;
  const AEndpoint: TPeerEndpoint): Boolean;
begin
  Result := APeer.IsSuperNode and ((APeer.AutoSuperVerifiedAt = 0) or
    (Assigned(FSuperNodeVerification) and
      FSuperNodeVerification.HasLease(GUIDToString(APeer.Id), AEndpoint)));
end;

{作用：按实际 IPv4 来源判定 LAN 或 WAN。使用位置：上线登记及续租。
 实现方法：排除回环、广播等来源，沿用 LAN 私有地址范围。写入时间：2026-12-12 22:19。}
function ObservedScope(const AEndpoint: TPeerEndpoint; out AScope: TPeerEndpointScope): Boolean;
var
  AOctets: TArray<string>;
  AFirst, ASecond: Integer;
begin
  AOctets := AEndpoint.IP.Split(['.']);
  Result := (AEndpoint.Port <> 0) and (Length(AOctets) = 4) and
    TryStrToInt(AOctets[0], AFirst) and TryStrToInt(AOctets[1], ASecond) and
    (AFirst > 0) and (AFirst <> 127) and (AFirst < 224);
  if not Result then
    Exit;
  AScope := pesWan;
  if (AFirst = 10) or ((AFirst = 172) and (ASecond >= 16) and (ASecond <= 31)) or
    ((AFirst = 192) and (ASecond = 168)) or ((AFirst = 169) and (ASecond = 254)) or
    ((AFirst = 100) and (ASecond >= 64) and (ASecond <= 127)) then
    AScope := pesLan;
end;

{作用：判断握手观察是否仍属当前连接。使用位置：登记和续租。
 实现方法：核对固定端点、Peer GUID 和 Stable 代次。写入时间：2026-12-12 22:40。}
function TP2PApplication.IsCurrentObservation(const AStatus: TStableConnectionStatus): Boolean;
var
  AConnection: IStableConnection;
begin
  AConnection := SecurityConnection(AStatus.PeerId);
  Result := Assigned(AConnection) and (AConnection.InboundId = AStatus.Generation) and
    SameRelayEndpoint(AConnection.Endpoint, AStatus.Endpoint);
end;

{作用：判断目标是否仍需要寻址或直连升级。使用位置：自动查询调度。
 实现方法：比较该查询对应的候选优先级，首次握手和打洞按原轮次推进。
 写入时间：2026-12-13 00:20。}
function TP2PApplication.NeedsDirectSearch(const APeerId: string; APunchRefresh: Boolean): Boolean;
var
  AId: TGUID;
begin
  AId := StringToGUID(APeerId);
  if FStack.PeerPhase(AId) = pcpConnectingRelay then
    Exit(False);
  if APunchRefresh then
    Exit(FStack.CanDiscoverPath(AId, sppPunched));
  Result := FStack.CanDiscoverPath(AId, sppWan);
end;

{作用：组装 R10 可读快照。使用位置：通讯 Worker 周期维护。
 实现方法：取已认证 LAN 好友与当前代次的 WAN 好友实测路径。
 写入时间：2026-12-13 00:20。}
procedure TP2PApplication.UpdateLanDirectory(ANow: UInt64);
var
  AContact: TContact;
  AConnection: IStableConnection;
  AAllowed: TArray<TLanDirectoryCaller>;
  ACaller: TLanDirectoryCaller;
  ASources: TArray<string>;
  APublicKey: string;
  AEntries: TArray<TLanWanEntry>;
  AEntry: TLanWanEntry;
  AObservation: TWanPeerObservation;
  AEndpoint: TPeerEndpoint;
  AScope: TPeerEndpointScope;
begin
  if not Assigned(FLanDirectory) or (ANow < FNextLanSnapshot) then
    Exit;
  FNextLanSnapshot := ANow + LAN_DIRECTORY_SNAPSHOT_MS;
  for AContact in FChat.Contacts do
  begin
    if not AContact.Online or not FChatNode.IsProfilePeer(AContact.Id) then
      Continue;
    AConnection := SecurityConnection(AContact.Id);
    if not Assigned(AConnection) or not AConnection.StableReady or
      FStack.IsRelayed(AConnection.Endpoint) then
      Continue;
    if not ObservedScope(AConnection.Endpoint, AScope) then
      Continue;
    if (AScope = pesLan) and not FStack.HasRelayBinding(AConnection.Endpoint) then
    begin
      ACaller.PeerId := AContact.Id;
      ACaller.Proof := FSessionNode.DesktopProof(AContact.Id, APublicKey);
      if ACaller.Proof <> 0 then
      begin
        AAllowed := AAllowed + [ACaller];
        ASources := ASources + [AContact.Id];
      end;
      Continue;
    end;
    AEntry := Default(TLanWanEntry);
    if FStack.ReadVerifiedEndpoint(StringToGUID(AContact.Id), AEndpoint, AEntry.ObservedAt) then
    begin
      if not ObservedScope(AEndpoint, AScope) or (AScope <> pesWan) then
        Continue;
    end
    else
    begin
      AObservation := FPeerDirectory.RecentPeer(AContact.Id, AConnection.InboundId);
      if (AObservation.Port = 0) or (UInt64(AObservation.AgeMs) >= ANow) then
        Continue;
      AEndpoint.IP := AObservation.IP;
      AEndpoint.Port := AObservation.Port;
      AEntry.ObservedAt := ANow - UInt64(AObservation.AgeMs);
    end;
    AEntry.Peer.PeerId := AContact.Id;
    AEntry.Peer.IP := AEndpoint.IP;
    AEntry.Peer.Port := AEndpoint.Port;
    AEntries := AEntries + [AEntry];
  end;
  TArray.Sort<TLanWanEntry>(AEntries, TComparer<TLanWanEntry>.Construct(
    {作用：确定分页的固定顺序。使用位置：发布 LAN 目录。
     实现方法：按 Peer GUID 比较。写入时间：2026-12-13 00:20。}
    function(const AFirst, ASecond: TLanWanEntry): Integer
    begin
      Result := CompareText(AFirst.Peer.PeerId, ASecond.Peer.PeerId);
    end));
  if Length(ASources) > Length(FLanSources) then
    FStack.DirectoryAvailable;
  FLanSources := ASources;
  FLanDirectory.Publish(AAllowed, AEntries);
end;

{作用：校验 LAN 查询并创建类型化服务。使用位置：Session 0 RPC 工作线程。
 实现方法：核对会话证明及只读 LAN 准入快照，权限失效即返回空目录。
 写入时间：2026-12-13 00:20。}
function TP2PApplication.CreateLanDirectoryService(const APeerId: string;
  ARpcProof: UInt64): IInterface;
var
  AEntries: TArray<TLanWanEntry>;
begin
  if FLanDirectory.ReadFor(APeerId, ARpcProof, AEntries) then
    Exit(TLanPeerDiscoveryService.Create(AEntries));
  Result := TLanPeerDiscoveryService.Create(nil);
end;

{作用：核实目录公布的端点仍属当前直连。使用位置：目录服务 RPC 线程。
 实现方法：只使用带锁的 Peer、连接及路由查询，目标还须本次 PONG 匹配。
 持有连接接口，等待返回后复查选中端点、代次及绑定。写入时间：2026-12-31 16:31。}
function TP2PApplication.CheckDirectoryPeer(const APeerId, AIP: string; APort: Word;
  AProbe: Boolean): string;
var
  AEndpoint: TPeerEndpoint;
  AConnection: IStableConnection;
  APeer: IPeer;
  AGeneration: UInt64;
begin
  Result := '';
  AEndpoint.IP := AIP;
  AEndpoint.Port := APort;
  APeer := FStableNode.GetPeer(APeerId);
  if not Assigned(APeer) or not SameRelayEndpoint(APeer.Endpoint, AEndpoint) or
    FStack.HasRelayBinding(AEndpoint) then
    Exit;
  AConnection := FStableNode.FindConnection(AEndpoint);
  if not Assigned(AConnection) or not AConnection.StableReady or
    not SameText(AConnection.PeerId, APeerId) then
    Exit;
  AGeneration := AConnection.InboundId;
  if AProbe and not FStableNode.ConfirmDirectPeer(AConnection) then
    Exit;
  if SameRelayEndpoint(APeer.Endpoint, AEndpoint) and not FStack.HasRelayBinding(AEndpoint) and
    (FStableNode.FindConnection(AEndpoint) = AConnection) and AConnection.StableReady and
    (AConnection.InboundId = AGeneration) then
    Result := AConnection.RemoteBoot;
end;

{作用：续租 WAN 直收端点。使用位置：通讯线程处理已经确认的握手或有效心跳。
 实现方法：更新内存目录中的同一启动代次，不写磁盘。写入时间：2026-12-12 22:19。}
procedure TP2PApplication.RenewPeerObservation(const AStatus: TStableConnectionStatus);
var
  AScope: TPeerEndpointScope;
begin
  if not AStatus.ViaRelay and ValidId(AStatus.PeerId) and ValidId(AStatus.RemoteBoot) and
    ObservedScope(AStatus.ObservedEndpoint, AScope) and (AScope = pesWan) and
    IsCurrentObservation(AStatus) then
    FPeerDirectory.Observe(AStatus.PeerId, AStatus.RemoteBoot, AStatus.ObservedEndpoint.IP,
      AStatus.ObservedEndpoint.Port, AStatus.Generation);
end;

{作用：持久化握手确认的源端点变化。
 使用位置：通讯所有者线程消费 Stable 就绪状态时。
 实现方法：按源 IPv4 的作用域选择列，写入成功后更新 WAN 目录。
 写入时间：2026-11-25 16:30。}
procedure TP2PApplication.ObservePeerEndpoint(const AStatus: TStableConnectionStatus);
var
  AId: TGUID;
  APath: string;
  AScope: TPeerEndpointScope;
  ASelected: TStableConnectionStatus;
begin
  if not ValidId(AStatus.PeerId) or (AStatus.Endpoint.Port = 0) or
    not IsCurrentObservation(AStatus) then
    Exit;
  case FStableNode.SelectedPath(AStatus.PeerId, ASelected) of
    sppRelay: APath := 'relay';
    sppPunched: APath := 'punched_direct';
    sppWan: APath := 'wan_direct';
    sppLan: APath := 'lan_direct';
  else
    Exit;
  end;
  if APath = 'relay' then
    FStack.TrackRelayedPeer(AStatus);
  LogConnection(Format('connection.ready peer=%s path=%s endpoint=%s:%d local_id=%s',
    [AStatus.PeerId, APath, AStatus.Endpoint.IP, AStatus.Endpoint.Port,
     UIntToStr(AStatus.Generation)]));
  AId := StringToGUID(AStatus.PeerId);
  if IsEqualGUID(AId, FLocalId) or IsEqualGUID(AId, TGUID.Empty) or AStatus.ViaRelay then
    Exit;

  if not ObservedScope(AStatus.ObservedEndpoint, AScope) then
    Exit;

  if FStore.SaveObservedPeerEndpoint(AId, AStatus.ObservedEndpoint, AScope) then
    if AScope = pesWan then
      RefreshPeerList;
end;

{作用：刷新 RPC 广域网目录。
 使用位置：通讯所有者线程完成 WAN 端点写入后。
 实现方法：使用 Firebird 的稳定排序构建新快照，再替换发布引用。
 写入时间：2026-11-25 16:30。}
procedure TP2PApplication.RefreshPeerList;
begin
  if FStartupPeerListEnabled and Assigned(FPeerDirectory) then
    FPeerDirectory.Publish(TPeerDiscoveryService.BuildDirectory(FStore.ReadPeers, FLocalId));
end;

{作用：处理可靠业务交付确认。
 使用位置：Stable 交付回调时。
 实现方法：通知会话管理器回收普通可靠业务的重连记录。
 写入时间：2026-11-18 01:46（补注）。}
procedure TP2PApplication.StableDelivered(const AData: ICommData; APayloadOffset: Integer);
begin
  if not AData.Context.IsFile then
    FSessionNode.StableDelivered(AData);
end;

{作用：绑定通讯线程唤醒事件。
 使用位置：Worker 开始循环前。
 实现方法：把事件交给 UDP 接收队列。
 写入时间：2026-11-18 01:46（补注）。}
procedure TP2PApplication.WakeOnReceive(AWake: TEvent);
begin
  FStack.Transport.WakeOnReceive(AWake);
end;

{作用：取得 Stable 统计接口。
 使用位置：界面查询运行状态时。
 实现方法：返回已有 Stable 对象接口。
 写入时间：2026-11-18 01:46（补注）。}
function TP2PApplication.StableStats: IStableStats;
begin
  Result := FStableNode;
end;

{作用：为首次 LAN 发现预留等待时间。使用位置：LAN 策略发出第一轮广播前。
 实现方法：记录 WAN 目录查询可以开始的时间并写入诊断。写入时间：2026-12-18 23:38。}
procedure TP2PApplication.StartLanDiscoveryWindow;
begin
  FStartupWanAt := GetTickCount64 + STARTUP_LAN_DISCOVERY_TIMEOUT_MS;
  LogConnection('lan.discovery_start');
end;

{作用：保存 LAN 策略发现的 Peer 端点。使用位置：LAN 广播回执通过匹配后。
 实现方法：沿用本地存储和查找进度，连接验证由 LAN 策略提交。
 写入时间：2026-12-18 23:38。}
procedure TP2PApplication.ObserveLanCandidate(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint);
begin
  if not FSessions.IsOnline(GUIDToString(APeerId)) then
    LogConnection(Format('lan.candidate peer=%s endpoint=%s:%d',
      [GUIDToString(APeerId), AEndpoint.IP, AEndpoint.Port]));
  FStore.SaveObservedPeerEndpoint(APeerId, AEndpoint, pesLan);
  TrackPeerProbe(APeerId, pesLan);
end;
{作用：计算通讯线程等待时间。
 使用位置：Worker 等待下一轮时。
 实现方法：委托 Stable 返回发送调度期限。
 写入时间：2026-11-18 01:46（补注）。}
function TP2PApplication.WaitTime(AMaximum: Cardinal): Cardinal;
begin
  if (FSessionNode <> nil) and FSessionNode.HasPendingInbound then
    Exit(0);
  Result := FStableNode.WaitTime(AMaximum);
end;

{作用：取得文件发送入口。
 使用位置：文件任务接线时。
 实现方法：返回会话管理器的发送输入 Pin。
 写入时间：2026-11-18 01:46（补注）。}
function TP2PApplication.FileSendPin: ICommSender;
begin
  Result := FSessionNode.SendInPin;
end;

{作用：取得共享通讯数据池。
 使用位置：文件任务建立数据对象时。
 实现方法：返回通讯栈持有的池接口。
 写入时间：2026-11-18 01:46（补注）。}
function TP2PApplication.DataPool: ICommDataPool;
begin
  Result := FStack.DataPool;
end;

{作用：停止应用并断开接口引用。
 使用位置：Worker 退出时。
 实现方法：先停止 RPC 并等待服务线程退出，再释放依赖和 RPC 通道，最后清理通讯节点。
 写入时间：2026-11-18 01:46（补注）。}
destructor TP2PApplication.Destroy;
begin
  if Assigned(FPeerListRpc) then
    FPeerListRpc.Stop;
  if Assigned(FLocalPeer) then
    FLocalPeer.ConfigureProfileNotices(nil, nil, nil);
  if FSettingsAttached then
    Settings.AttachProfilePeer(nil);
  if Assigned(FChatNode) then
  begin
    FChatNode.AllowDirect := nil;
    FChatNode.OnPeerOffline := nil;
  end;
  FProfilePresence.Free;
  FProfileCalls.Free;
  FProfileQueue.Free;
  FQueryThread.Free;
  FRelayObservationThread.Free;
  FDiscoveryThread.Free;
  FUpdates.Free;
  FSharedThread.Free;
  FBlogClient.Free;
  if Assigned(FBlogServices) then
    FBlogServices.Stop;
  if Assigned(FPeerListRpc) then
    FPeerListRpc.WaitForServerStop;
  FProfileNotices.Free;
  // 验证器析构还要等待使用 FPeerListRpc 的出站验证线程退出。
  FreeAndNil(FSuperNodeVerification);
  FStartupDetection.Free;
  FCachedWanPunches.Free;
  FRecoveryQueue.Free;
  FDirectoryQueue.Free;
  FPeerProbeUntil.Free;
  FQueryDone := nil;
  FPeerListRpc.Free;
  FBlogServices.Free;
  FBlog.Free;
  FAccessRequests.Free;
  FSharedRequests.Free;
  FLanDirectory.Free;
  FPeerDirectory.Free;
  if Assigned(FStack) then
  begin
    FStack.ShutdownConnections;
    if Assigned(FStack.Transport) then
      FStack.Transport.StopSending;
  end;
  if FFileNode <> nil then
  begin
    FFileNode.GroupFileReady := nil;
    FFileNode.AllowSend := nil;
    FFileNode.ReadyToSend := nil;
    FFileNode.OnInviteTrace := nil;
    FFileNode.Anomalies := nil;
    FFileNode.Attach(nil, nil, nil);
  end;
  // Break interface reference cycles while the application still owns the nodes.
  if FStack <> nil then
    FStack.Transport.ReceiveOutPin := nil;
  if FChatNode <> nil then
    FChatNode.SendOutPin := nil;
  if FSessionNode <> nil then
  begin
    FSessionNode.OnFileInviteTrace := nil;
    FSessionNode.OnHolePunchPacket := nil;
    FSessionNode.OnPeerReady := nil;
    FStack.HolePunch.OnSend := nil;
    FStack.HolePunch.OnRelayOffer := nil;
    FSessionNode.SendOutPin := nil;
    FSessionNode.ReceiveOutPin := nil;
    FSessionNode.OnIntroduction := nil;
    FSessionNode.ApplicationRequest := nil;
    FSessionNode.ChatRpc := nil;
    FSessionNode.ChatEpoch := nil;
    FSessionNode.Application := nil;
    FSessionNode.FileReceiver := nil;
    FSessionNode.StableAdmission := nil;
  end;
  if FStableNode <> nil then
  begin
    FStableNode.OnTrace := nil;
    FStableNode.OnPeerClosed := nil;
    FStableNode.OnPeerEndpoint := nil;
    FStableNode.OnTraceTag := nil;
    FStableNode.OnDataSent := nil;
    FStableNode.OnDelivery := nil;
    FStableNode.OnSendFailure := nil;
    FStableNode.Events := nil;
    FStableNode.SendOutPin := nil;
    FStableNode.ReceiveOutPin := nil;
  end;
  FStack.Free;
  FFileInviteLog.Free;
  FConnectionLog.Free;
{$IFDEF NETEL_RATE_TEST}
  try
    if Assigned(FRateLines) and (FRateLines.Count > 0) then
      FRateLines.SaveToFile(FRatePath, TEncoding.UTF8);
  except
    on AError: Exception do
      OutputDebugString(PChar(AError.Message));
  end;
  FRateCompleted.Free;
  FRateLines.Free;
{$ENDIF}
  FAccounts.Free;
  FIdentity.Free;
  FLocalSettings.Free;
  FAnomalies.Free;
  FFiles := nil;
  FChat := nil;
  FSessions := nil;
  // 文件队列先归还索引引用，最后由通讯线程释放本机数据模块。
  FStoreRef := nil;
  FNetwork := nil;
  FLocalPeer := nil;
  FPeers.Free;
  inherited Destroy;
end;

{作用：持久化并注册一个 Peer 候选端点。
 使用位置：通讯所有者线程处理手工添加和发现结果时。
 实现方法：先按 GUID 写入存储，再向通讯栈登记端点。
 写入时间：2026-11-24 19:04。}
procedure TP2PApplication.SavePeerEndpoint(const APeerId: TGUID; const AName: string;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
begin
  if IsEqualGUID(APeerId, FLocalId) then
    Exit;
  FStore.SavePeerEndpoint(APeerId, AName, AEndpoint, AScope, AIsFriend);
  if AIsFriend then
    FChatNode.AllowProfilePeer(GUIDToString(APeerId));
  if AScope = pesWan then
  begin
    RefreshPeerList;
    FStack.TrackCachedWan(APeerId, AEndpoint, False);
  end
  else
    FStack.AddLanCandidate(APeerId, AEndpoint);
  TrackPeerProbe(APeerId, AScope);
end;

{作用：识别升级好友。使用位置：查询、发送与安装前。实现方法：比对认证会话和当前好友公钥。写入时间：2026-12-24 17:45。}
function TP2PApplication.UpdateProof(const APeerId: string): UInt64;
var
  AKey: string;
begin
  Result := 0;
  if not FSessions.IsOnline(APeerId) then
    Exit;
  Result := FSessionNode.DesktopProof(APeerId, AKey);
  if (Result <> 0) and (VerifiedFriendKey(APeerId) <> AKey) then
    Result := 0;
end;

{作用：开始版本查询。使用位置：托盘菜单。实现方法：按首选编号调整好友顺序。写入时间：2026-12-24 17:45。}
procedure TP2PApplication.CheckUpdates(const ADone: TUpdateDone);
var
  AList: TArray<string>;
  APeer: TStoredPeer;
  AId, APreferred: string;
begin
  if not Assigned(FFileNode) or not Assigned(FPeerListRpc) then
    raise EInvalidOpException.Create('文件或 RPC 服务不可用');
  APreferred := Settings.UpdatePeerId;
  for APeer in ReadPeerRows do
  begin
    AId := GUIDToString(APeer.Id);
    if not APeer.IsFriend or (APeer.PublicKey = '') or not FSessions.IsOnline(AId) then
      Continue;
    if SameText(AId, APreferred) then
      AList := [AId] + AList
    else
      AList := AList + [AId];
  end;
  if not Assigned(FUpdates) then
    FUpdates := TUpdateClient.Create(FPeerListRpc, FFileNode, UpdateProof);
  FUpdates.Check(AList, ADone);
end;

{作用：复核安装来源。使用位置：用户确认后。实现方法：重新验证最近下载任务。写入时间：2026-12-24 17:45。}
function TP2PApplication.UpdateAuthorized(const ADigest: string): Boolean;
begin
  Result := Assigned(FUpdates) and FUpdates.Authorized(ADigest);
end;

{作用：识别开发者。使用位置：托盘可见性。实现方法：只比较已加载的身份公钥。写入时间：2026-12-24 17:49。}
function TP2PApplication.CanPublishUpdate: Boolean;
begin
  if not FPublisherChecked and (NETEL_BUILD_NUMBER > 0) then
  begin
    FPublisherChecked := True;
    SigningIdentity;
  end;
  Result := (NETEL_BUILD_NUMBER > 0) and IsPublisher(FIdentity);
end;

{作用：发布当前程序。使用位置：本机开发者命令。实现方法：从本机身份签发当前构建。写入时间：2026-12-24 17:45。}
procedure TP2PApplication.PublishUpdate;
begin
  TUpdatePackage.Publish(SigningIdentity, FAppVersion, UpdateRoot + NewId + '\');
end;

{作用：发送缓存包。使用位置：通讯线程共享队列。实现方法：复核签名与身份后只发送固定文件。写入时间：2026-12-24 17:45。}
procedure TP2PApplication.SendUpdate(const ARequest: TSharedDownload);
var
  APackage: TUpdatePackage;
begin
  try
    if (ARequest.RpcProof = 0) or (UpdateProof(ARequest.PeerId) <> ARequest.RpcProof) then
      Exit;
    APackage := TUpdatePackage.Parse(CachedTicket, 0);
    if ARequest.UpdateDigest = APackage.Digest then
      FFileNode.SendSharedFile(ARequest.PeerId, UpdateFolder(APackage.Digest), UpdateFile, ARequest.TransferId);
  except
    on E: Exception do
      LogConnection('update.send_failed ' + E.Message);
  end;
end;

end.
