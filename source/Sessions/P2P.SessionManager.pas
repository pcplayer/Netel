unit P2P.SessionManager;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, P2P.Comm.Intf, P2P.Connection.Intf,
  P2P.Session.Intf, P2P.SessionBinding, P2P.Stable.Intf, P2P.Protocol, P2P.GroupSecurity,
  P2P.Identity, P2P.SecureChannel, mormot.crypt.ecc256r1;

const
  DESKTOP_CONTROL_MAX = 1024;
  DESKTOP_MEDIA_MAX = 32 * 1024;
  VPN_DATAGRAM_MAX = 1140;
  GROUP_VOICE_DATAGRAM_CHANNEL: UInt64 = (UInt64(1) shl 61) + 7;
  VOICE_DATAGRAM_CHANNEL: UInt64 = (UInt64(1) shl 61) + 6;
  VPN_DATAGRAM_CHANNEL: UInt64 = (UInt64(1) shl 61) + 4;

type
  TChatEpochLookup = function(const AChat: string): Int64 of object;
  TSessionDesktopReceiver = procedure(const APeerId: string;
    AProof: UInt64; AMedia: Boolean; const APayload: TBytes) of object;
  THolePunchPacketEvent = procedure(const AData: ICommData) of object;
  TSessionRpcKind = (srkRequest = 1, srkResponse = 2);
  TSessionRpcReceiver = procedure(const APeerId: string; AKind: TSessionRpcKind;
    const AText: string) of object;
  TSessionRequest = function(const APeerId: string; AProof: UInt64;
    const AText: string): Boolean of object;
  TSessionVpnControl = TSessionRequest;
  TSessionSpeedTestReceiver = procedure(const APeerId: string; AProof: UInt64;
    const APayload: TBytes) of object;
  TSessionDatagramReceiver = procedure(const APeerId: string; AProof: UInt64;
    const APayload: TBytes) of object;
  TSessionKeyLookup = function(const APeerId: string): string of object;
  TSessionIdentityLookup = function: TPeerIdentity of object;
  TSessionEpochLookup = function(const APeerId: string; out ALocal, ARemote: UInt64): Boolean of object;
  TSessionSecurityTrace = procedure(const ALine: string) of object;
  TSessionPeerReady = procedure(const APeerId: string) of object;
  TSessionEchoAllowed = function(const APeerId: string): Boolean of object;
  TSessionEchoReply = reference to procedure(const AText: string);

  TSessionEchoPending = record
    PeerId, Text: string;
    RequestId: TGUID;
    Deadline: UInt64;
    OnReply: TSessionEchoReply;
  end;

  TSessionPeerSecurity = class(TSecureChannel)
  public
    LocalEpoch, RemoteEpoch, RpcProof: UInt64;
    PeerKeyText: string;
    LocalFingerprint, ExpectedPeerFingerprint: string;
    LocalPublicKey: TEccPublicKey;
  end;

  TSessionDatagramBinding = record
    PeerId: string;
    Channel, Proof, LocalEpoch, RemoteEpoch: UInt64;
    Receiver: TSessionDatagramReceiver;
  end;

  TSessionQueuedRpc = record
    Data: ICommData;
    Deadline, RpcProof: UInt64;
    TraceTag: string;
  end;
  TSessionManager = class(TInterfacedObject, ISessionManager, IConnectionReceiver,
    ICommSender, ICommReceiver)
  private
    FOnHolePunchPacket: THolePunchPacketEvent;
    FOnIntroduction: THolePunchPacketEvent;
    FRpcReceiver: TSessionRpcReceiver;
    FDesktopReceiver: TSessionDesktopReceiver;
    FRdpReceiver: TSessionDesktopReceiver;
    FVpnControl: TSessionVpnControl;
    FChatRpc: TSessionVpnControl;
    FApplicationRequest: TSessionRequest;
    FChatEpoch: TChatEpochLookup;
    FVoiceControl: TSessionVpnControl;
    FVpnTrace: TSessionSecurityTrace;
    FDatagramBindings: TList<TSessionDatagramBinding>;
    FNextRpcProof, FInboundRpcProof: UInt64;
    FLocalId: string;
    FConnections: IConnections;
    FApp: ISessionApplication;
    FFileReceiver: IFileSessionReceiver;
    FStableAdmission: IStableAdmission;
    FPool: ICommDataPool;
    FOutbound: ICommSender;
    FSpeedTestReceiver: TSessionSpeedTestReceiver;
    FInbound: ICommReceiver;
    FLocalReadEvent: THandle;
    FInboundQueue: TInterfaceList; // Pin 只追加，通讯线程独占消费。
    FBindings: TObjectList<TSessionBinding>;
    FInboundChatChannels: TObjectDictionary<string, TList<UInt64>>;
    FNextIds: TDictionary<string, UInt64>;
    FReplay: TList<ICommData>;
    FSecurePeers: TObjectDictionary<string, TSessionPeerSecurity>;
    FOnlinePeers: TDictionary<string, Byte>;
    FPlainOverrides: TDictionary<string, Byte>;
    FPlainByWire: TDictionary<ICommData, ICommData>;
    FRpcQueue: TThreadedQueue<TSessionQueuedRpc>;
    FOnPeerKey: TSessionKeyLookup;
    FOnLocalIdentity: TSessionIdentityLookup;
    FOnEpoch: TSessionEpochLookup;
    FOnSecurityTrace: TSessionSecurityTrace;
    FOnSecurityFailureTrace: TSessionSecurityTrace;
    FOnStableSendTrace: TSessionSecurityTrace;
    FOnFileInviteTrace: TSessionSecurityTrace;
    FOnPeerReady: TSessionPeerReady;
    FEchoAllowed: TSessionEchoAllowed;
    FEchoPending: TSessionEchoPending;
    function SecurityChannel(const APeerId: string): TSessionPeerSecurity;
    procedure PumpSecurity;
    procedure PumpRpc;
    procedure QueueControl(const AData: ICommData; ARpcProof: UInt64 = 0;
      const ATraceTag: string = '');
    procedure ReceiveSecurity(const AData: ICommData);
    procedure SendSecurity(const APeerId: string; const AFrame: TBytes);
    procedure ClearSent(ABinding: TSessionBinding);
    function ProtectedSize(const APeerId: string; var ASize: Integer;
      var ARequiresStable: Boolean): Boolean;
    procedure ProcessInboundBatch;
    procedure ProcessInboundData(const AData: ICommData; out ALeavePending: Boolean);
    procedure TrackInboundChat(ABinding: TSessionBinding; AOpen: Boolean);
    function TracksInboundChat(const APeer: string; AChannel: UInt64): Boolean;
    procedure ReplayMessages;
    procedure RetainForReplay(ABinding: TSessionBinding);
    function Find(const APeerId: string; AId: UInt64): TSessionBinding;
    function FindChat(const APeerId, AChatId: string): TSessionBinding;
    procedure DispatchControl(const AData: ICommData; const ABytes: TBytes; ACount: Integer;
      ARpcProof: UInt64);
    procedure Control(const AData: ICommData);
    function SendEchoFrame(const APeerId: string; const AFrame: TBytes): Boolean;
    procedure ReceiveEcho(const AData: ICommData; ACount: Integer);
    function Forward(const AData: ICommData; AId: UInt64; AHandshake: Boolean = False;
      AProtectedDatagram: Boolean = False): ICommData;
    procedure SendControl(const APeerId: string; ACommand: TSessionCommand; AId: UInt64;
      const AChatId: string = ''; AIsGroup: Boolean = False);
    procedure HandleOpen(const APeerId, AChatId: string; AId: UInt64; AIsGroup, AIsFile: Boolean; ARemoteEpoch: Int64);
    procedure TraceFileInvite(const AEvent, APeerId, ATransferId: string; AId: UInt64);
    procedure NotifyFileOpenFailure(ABinding: TSessionBinding; AReason: TFileSessionOpenFailure);
    function IsTracedFileOffer(const AData: ICommData): Boolean;
    function NextSessionId(const APeerId: string): UInt64;
    procedure QueueConnectionCommand(const ABytes: TBytes; const AEndpoint, ARelaySource,
      ARelayServer: TPeerEndpoint; ALocalSocketId: Cardinal);
  public
    constructor Create(const ALocalId: string; const AConnections: IConnections);
    destructor Destroy; override;
    function GetSendInPin: ICommSender;
    function GetReceiveInPin: ICommReceiver;
    property SendInPin: ICommSender read GetSendInPin;
    property ReceiveInPin: ICommReceiver read GetReceiveInPin;
    property SendOutPin: ICommSender write FOutbound;
    procedure SendIntroduction(const APeerId, AText: string);
    property OnIntroduction: THolePunchPacketEvent write FOnIntroduction;
    property OnHolePunchPacket: THolePunchPacketEvent write FOnHolePunchPacket;
    procedure SendHolePunch(const ABytes: TBytes; const AEndpoint, ARelaySource,
      ARelayServer: TPeerEndpoint; ALocalSocketId: Cardinal = 0);
    procedure SendConnectionCommand(const ABytes: TBytes; const AEndpoint, ARelaySource,
      ARelayServer: TPeerEndpoint);
    property ReceiveOutPin: ICommReceiver write FInbound;
    property DataPool: ICommDataPool write FPool;
    property StableAdmission: IStableAdmission write FStableAdmission;
    property FileReceiver: IFileSessionReceiver write FFileReceiver;
    property Application: ISessionApplication write FApp;
    procedure SendRpc(const APeerId: string; AKind: TSessionRpcKind; const AText: string;
      ARpcProof: UInt64 = 0; const ATraceTag: string = '');
    function MatchesRpcProof(const APeerId: string; ARpcProof: UInt64): Boolean;
    function DesktopProof(const APeerId: string; out APublicKey: string): UInt64;
    function TrySendDesktop(const APeerId: string; AProof: UInt64;
      AMedia: Boolean; const APayload: TBytes; ARdp: Boolean = False;
      const ATicket: ICommSendTicket = nil): Boolean;
    function SpeedTestProof(const APeerId: string): UInt64;
    function TrySendSpeedTest(const APeerId: string; AProof: UInt64;
      const APayload: TBytes): Boolean;
    property SpeedTestReceiver: TSessionSpeedTestReceiver write FSpeedTestReceiver;
    property DesktopReceiver: TSessionDesktopReceiver write FDesktopReceiver;
    property RdpReceiver: TSessionDesktopReceiver write FRdpReceiver;
    property VpnTrace: TSessionSecurityTrace write FVpnTrace;
    property VpnControl: TSessionVpnControl write FVpnControl;
    property ChatRpc: TSessionVpnControl write FChatRpc;
    property ApplicationRequest: TSessionRequest write FApplicationRequest;
    property ChatEpoch: TChatEpochLookup write FChatEpoch;
    property VoiceControl: TSessionVpnControl write FVoiceControl;
    procedure BindDatagram(const APeerId: string; AChannel, AProof: UInt64;
      AReceiver: TSessionDatagramReceiver);
    procedure UnbindDatagram(const APeerId: string; AChannel: UInt64);
    function TrySendProtectedDatagram(const APeerId: string; AChannel, AProof: UInt64;
      const APayload: TBytes): Boolean;
    function TrySendVpnDatagram(const APeerId: string; AProof: UInt64;
      const APayload: TBytes): Boolean;
    // Only valid during the synchronous RpcReceiver callback on the communications owner.
    property InboundRpcProof: UInt64 read FInboundRpcProof;
    property RpcReceiver: TSessionRpcReceiver read FRpcReceiver write FRpcReceiver;
    procedure ConfigureSecurity(AOnKey: TSessionKeyLookup; AOnIdentity: TSessionIdentityLookup;
      AOnEpoch: TSessionEpochLookup);
    procedure ResetSecurity(const APeerId: string);
    function ReadGroupLink(const APeerId: string): TGroupLink;
    function SecurityMode(const APeerId: string): TPeerSecurityMode;
    function SecurityStatus(const APeerId: string; out APeerAuthenticated: Boolean): TPeerSecurityMode; overload;
    function SecurityStatus(const APeerId: string; out APeerAuthenticated: Boolean;
      out AFailure: TSecureHandshakeFailure): TPeerSecurityMode; overload;
    function PlainOverride(const APeerId: string): Boolean;
    procedure SetPlainOverride(const APeerId: string; AEnabled: Boolean);
    property OnSecurityTrace: TSessionSecurityTrace write FOnSecurityTrace;
    property OnSecurityFailureTrace: TSessionSecurityTrace write FOnSecurityFailureTrace;
    property OnStableSendTrace: TSessionSecurityTrace write FOnStableSendTrace;
    property OnFileInviteTrace: TSessionSecurityTrace write FOnFileInviteTrace;
    property OnPeerReady: TSessionPeerReady write FOnPeerReady;
    property EchoAllowed: TSessionEchoAllowed write FEchoAllowed;
    function BeginEcho(const APeerId, AText: string; const ARequestId: TGUID;
      ADeadline: UInt64; const AOnReply: TSessionEchoReply): Boolean;
    procedure Pump;
    property LocalReadEvent: THandle read FLocalReadEvent write FLocalReadEvent;
    function HasPendingInbound: Boolean;
    procedure PeerChanged(const APeer: TConnectionPeer);
    procedure StableDelivered(const AData: ICommData);
    procedure StableSendFailed(const AFailure: TStableSendFailure);
    procedure Receive(const AData: ICommData);
    function CanQueueText(const APeerId, AChatId: string; APayloadSize: Integer; ARequiresStable: Boolean = False): Boolean;
    procedure Send(const AData: ICommData);
    procedure CloseChat(const AChatId: string);
    procedure ClosePeerChat(const AChatId, APeerId: string);
    function IsOnline(const APeerId: string): Boolean;
  end;

implementation

uses
  P2P.HolePunch.Protocol, Winapi.Windows, System.Math, System.JSON, System.NetEncoding,
  System.SyncObjs, P2P.SessionDispatch, P2P.StableFrames, P2P.FileProtocol;

const
  INBOUND_BUSINESS_BATCH_LIMIT = 64;
  RPC_CONTROL_TAG = 128;
  RPC_SECURITY_TAG = 129;
  INTRODUCTION_TAG = 132;
  INTRODUCTION_MAX_BYTES = 4096;
  DESKTOP_CONTROL_TAG = 130;
  DESKTOP_MEDIA_CHANNEL: UInt64 = UInt64(1) shl 61;
  DESKTOP_MEDIA_LOCAL_TAG = 'desktop-media';
  RDP_CONTROL_TAG = 131;
  RDP_CHANNEL: UInt64 = (UInt64(1) shl 61) + 2;
  RDP_LOCAL_TAG = 'rdp-stream';
  SPEED_TEST_CHANNEL: UInt64 = (UInt64(1) shl 61) + 8;
  SPEED_TEST_LOCAL_TAG = 'peer-speed-test';
  SPEED_TEST_MAX_PAYLOAD = 64 * 1024;
  RPC_HEADER_SIZE = 2;
  RPC_MAX_TEXT_BYTES = 16 * 1024;
  // 完整资料响应含头像及 JSON 转义，仍须装入一个 Stable 消息。
  RPC_MAX_RESPONSE_BYTES = 2 * FRIEND_PROFILE_MAX_BYTES + 1024;
  RPC_SECURITY_MAX_BYTES = 512;
  RPC_QUEUE_LIMIT = 128;
  RPC_QUEUE_TIMEOUT_MS = 10000;

{作用：建立会话状态。
 使用位置：应用组装时。
 实现方法：持有连接接口并创建绑定、编号游标和重投列表。
 写入时间：2026-11-18 01:40（补注）。}
constructor TSessionManager.Create(const ALocalId: string;
  const AConnections: IConnections);
begin
  inherited Create;
  FLocalId := ALocalId;
  FConnections := AConnections;
  FDatagramBindings := TList<TSessionDatagramBinding>.Create;
  FInboundQueue := TInterfaceList.Create;
  FBindings := TObjectList<TSessionBinding>.Create;
  FInboundChatChannels := TObjectDictionary<string, TList<UInt64>>.Create([doOwnsValues]);
  FNextIds := TDictionary<string, UInt64>.Create;
  FReplay := TList<ICommData>.Create;
  FSecurePeers := TObjectDictionary<string, TSessionPeerSecurity>.Create([doOwnsValues]);
  FOnlinePeers := TDictionary<string, Byte>.Create;
  FPlainOverrides := TDictionary<string, Byte>.Create;
  FPlainByWire := TDictionary<ICommData, ICommData>.Create;
end;

{作用：释放会话状态。
 使用位置：会话管理器停机时。
 实现方法：释放重投引用、游标和绑定列表。
 写入时间：2026-11-18 01:40（补注）。}
destructor TSessionManager.Destroy;
begin
  FRpcQueue.Free;
  FPlainByWire.Free;
  FPlainOverrides.Free;
  FOnlinePeers.Free;
  FSecurePeers.Free;
  FInboundQueue.Free;
  FInboundChatChannels.Free;
  FDatagramBindings.Free;
  FReplay.Free;
  FNextIds.Free;
  FBindings.Free;
  inherited Destroy;
end;

{作用：查询本次运行的明文选择。使用位置：安全协商和界面状态快照。
 实现方法：在通讯所有者线程读取按 Peer 保存的选择。写入时间：2026-12-02 02:00。}
function TSessionManager.PlainOverride(const APeerId: string): Boolean;
begin
  Result := FPlainOverrides.ContainsKey(APeerId);
end;

{作用：切换本次运行的明文选择。使用位置：用户确认后或恢复自动协商时。
 实现方法：按 Peer 设置或移除选择。写入时间：2026-12-02 02:00。}
procedure TSessionManager.SetPlainOverride(const APeerId: string; AEnabled: Boolean);
begin
  if AEnabled then
    FPlainOverrides.AddOrSetValue(APeerId, 0)
  else
    FPlainOverrides.Remove(APeerId);
end;

{作用：安装会话认证。使用位置：应用组装。
 实现方法：绑定通讯所有者可调用的密钥和连接代次查询。写入时间：2026-12-02 01:02。}
procedure TSessionManager.ConfigureSecurity(AOnKey: TSessionKeyLookup;
  AOnIdentity: TSessionIdentityLookup; AOnEpoch: TSessionEpochLookup);
begin
  FOnPeerKey := AOnKey;
  FOnLocalIdentity := AOnIdentity;
  FOnEpoch := AOnEpoch;
  FRpcQueue := TThreadedQueue<TSessionQueuedRpc>.Create(RPC_QUEUE_LIMIT, 0, 0);
end;

{作用：重置 Peer 密钥协商。使用位置：连接离线或密钥变更时。
 实现方法：销毁旧代次的加密状态。写入时间：2026-12-02 01:02。}
procedure TSessionManager.ResetSecurity(const APeerId: string);
begin
  UnbindDatagram(APeerId, 0);
  FSecurePeers.Remove(APeerId);
end;

{作用：查找当前连接加密状态。使用位置：业务准入和握手轮询。
 实现方法：按连接编号隔离旧状态，从本地绑定初始化新代次。写入时间：2026-12-02 01:02。}
function TSessionManager.SecurityChannel(const APeerId: string): TSessionPeerSecurity;
var
  ALocal, ARemote: UInt64;
  AKeyText, AFingerprint: string;
  AKey: TEccPublicKey;
  AIdentity: TPeerPublicIdentity;
begin
  Result := nil;
  if not Assigned(FOnEpoch) or not FOnEpoch(APeerId, ALocal, ARemote) then
  begin
    ResetSecurity(APeerId);
    Exit;
  end;
  if FSecurePeers.TryGetValue(APeerId, Result) and
    (Result.LocalEpoch = ALocal) and (Result.RemoteEpoch = ARemote) then
    Exit;
  UnbindDatagram(APeerId, 0);
  AKeyText := FOnPeerKey(APeerId);
  AKey := Default(TEccPublicKey);
  AFingerprint := 'none';
  if AKeyText <> '' then
    try
      AKey := DecodePeerPublicKey(AKeyText);
      if Assigned(FOnSecurityFailureTrace) then
      begin
        AIdentity.Key := AKey;
        AFingerprint := AIdentity.Fingerprint;
      end;
    except
      on EConvertError do
      begin
        AKey := Default(TEccPublicKey);
        AFingerprint := 'invalid';
      end;
    end;
  Result := TSessionPeerSecurity.Create(StringToGUID(FLocalId), StringToGUID(APeerId),
    AKey, AKeyText <> '', PlainOverride(APeerId));
  Result.LocalEpoch := ALocal;
  Result.RemoteEpoch := ARemote;
  Result.PeerKeyText := AKeyText;
  Result.ExpectedPeerFingerprint := AFingerprint;
  Result.LocalFingerprint := 'not_requested';
  Inc(FNextRpcProof);
  Result.RpcProof := FNextRpcProof;
  FSecurePeers.AddOrSetValue(APeerId, Result);
end;

{作用：复核已验签 RPC 的会话代次。使用位置：通讯所有者发送响应或启动下载。
 实现方法：只接受当前已验签且代次一致的通道。}
function TSessionManager.MatchesRpcProof(const APeerId: string; ARpcProof: UInt64): Boolean;
var
  AChannel: TSessionPeerSecurity;
begin
  if ARpcProof = 0 then
    Exit(False);
  AChannel := SecurityChannel(APeerId);
  Result := Assigned(AChannel) and AChannel.PeerAuthenticated and
    (AChannel.RpcProof = ARpcProof);
end;

{作用：读取当前桌面连接的身份凭据。使用位置：Netel 桌面服务。
 实现方法：验证协商状态并从本地身份记录读取公钥。写入时间：2026-12-10 11:20。}
function TSessionManager.DesktopProof(const APeerId: string;
  out APublicKey: string): UInt64;
var
  AChannel: TSessionPeerSecurity;
begin
  Result := 0;
  APublicKey := '';
  if not Assigned(FOnPeerKey) then
    Exit;
  AChannel := SecurityChannel(APeerId);
  if not Assigned(AChannel) or (AChannel.Mode <> psEncrypted) or
    not AChannel.PeerAuthenticated then
    Exit;
  APublicKey := AChannel.PeerKeyText;
  if APublicKey <> '' then
    Result := AChannel.RpcProof;
end;

{作用：读取测速当前连接代次。使用位置：测速服务收发和推进。
 实现方法：复用已就绪的会话代次，好友权限由测速服务检查。写入时间：2026-12-19 17:14。}
function TSessionManager.SpeedTestProof(const APeerId: string): UInt64;
var
  AChannel: TSessionPeerSecurity;
begin
  Result := 0;
  if not IsOnline(APeerId) then
    Exit;
  AChannel := SecurityChannel(APeerId);
  if Assigned(AChannel) and (AChannel.Mode in [psPlain, psEncrypted]) then
    Result := AChannel.RpcProof;
end;

{作用：提交一条可靠测速报文。使用位置：测速服务。
 实现方法：核对代次及 Stable 准入，沿用现有会话保护和发送 PIN。写入时间：2026-12-19 17:14。}
function TSessionManager.TrySendSpeedTest(const APeerId: string; AProof: UInt64;
  const APayload: TBytes): Boolean;
var
  ASize: Integer;
  AStable: Boolean;
  AData: ICommData;
  AContext: TCommContext;
begin
  ASize := Length(APayload);
  AStable := True;
  if (ASize = 0) or (ASize > SPEED_TEST_MAX_PAYLOAD) or (AProof = 0) or
    (SpeedTestProof(APeerId) <> AProof) or not Assigned(FStableAdmission) or
    not Assigned(FOutbound) or not ProtectedSize(APeerId, ASize, AStable) or
    not FStableAdmission.CanQueueChannel(APeerId, SPEED_TEST_CHANNEL, ASize, 0,
      SPEED_TEST_LOCAL_TAG) then
    Exit(False);
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AContext.ChatId := SPEED_TEST_LOCAL_TAG;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(APayload);
  Result := Assigned(Forward(AData, SPEED_TEST_CHANNEL));
end;

{作用：提交当前代次的桌面控制或媒体。使用位置：通讯线程。
 实现方法：先核对认证和 Stable 额度，再经加密发送入口提交。写入时间：2026-12-10 11:20。}
function TSessionManager.TrySendDesktop(const APeerId: string; AProof: UInt64;
  AMedia: Boolean; const APayload: TBytes; ARdp: Boolean;
  const ATicket: ICommSendTicket): Boolean;
var
  AId: UInt64;
  ASize: Integer;
  AStable: Boolean;
  APublicKey: string;
  AData: ICommData;
  AContext: TCommContext;
  AFrame: TBytes;
  ALocalTag: string;
begin
  Result := False;
  ASize := Length(APayload);
  if (ASize = 0) or (AProof = 0) or (DesktopProof(APeerId, APublicKey) <> AProof) or
    (FStableAdmission = nil) or (FOutbound = nil) then
    Exit;
  if AMedia then
  begin
    if ASize > DESKTOP_MEDIA_MAX then
      Exit;
    AId := DESKTOP_MEDIA_CHANNEL;
    ALocalTag := DESKTOP_MEDIA_LOCAL_TAG;
    if ARdp then
    begin
      AId := RDP_CHANNEL;
      ALocalTag := RDP_LOCAL_TAG;
    end;
  end
  else
  begin
    if ASize > DESKTOP_CONTROL_MAX then
      Exit;
    AId := 0;
    Inc(ASize);
  end;
  AStable := True;
  if not ProtectedSize(APeerId, ASize, AStable) or
    not FStableAdmission.CanQueueChannel(APeerId, AId, ASize, 0, ALocalTag) then
    Exit;
  if AMedia then
    AFrame := APayload
  else
  begin
    SetLength(AFrame, Length(APayload) + 1);
    AFrame[0] := DESKTOP_CONTROL_TAG;
    if ARdp then
      AFrame[0] := RDP_CONTROL_TAG;
    Move(APayload[0], AFrame[1], Length(APayload));
  end;
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AContext.ChatId := ALocalTag;
  AContext.SendTicket := ATicket;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(AFrame);
  Result := Forward(AData, AId) <> nil;
end;

{作用：查询界面用的状态。使用位置：通讯所有者发布快照。
 实现方法：返回当前代次的业务保护模式。写入时间：2026-12-02 01:02。}
function TSessionManager.SecurityMode(const APeerId: string): TPeerSecurityMode;
var
  APeerAuthenticated: Boolean;
begin
  Result := SecurityStatus(APeerId, APeerAuthenticated);
end;

{作用：提交已经加密的 VPN 数据报。使用位置：VPN 本机转发线程。
 实现方法：核对 Peer 认证代次，通过非 Stable 路径直接提交，返回本机 UDP 发送结果。
 写入时间：2026-12-11 03:06。}
function TSessionManager.TrySendVpnDatagram(const APeerId: string; AProof: UInt64;
  const APayload: TBytes): Boolean;
begin
  Result := (Length(APayload) <= VPN_DATAGRAM_MAX) and
    TrySendProtectedDatagram(APeerId, VPN_DATAGRAM_CHANNEL, AProof, APayload);
end;

{作用：提交由业务独立保护的实时数据报。使用位置：通讯线程的实时业务入口。
 实现方法：验证保留通道、认证代次及单包预算，不创建聊天会话或等待额度。
 写入时间：2026-12-11。}
function TSessionManager.TrySendProtectedDatagram(const APeerId: string; AChannel, AProof: UInt64;
  const APayload: TBytes): Boolean;
var
  APublicKey: string;
  AData: ICommData;
  AContext: TCommContext;
begin
  Result := False;
  if (AChannel < VPN_DATAGRAM_CHANNEL) or (AChannel >= (UInt64(1) shl 62)) or
    (AProof = 0) or (Length(APayload) = 0) or (Length(APayload) > MaxInt - 8) or
    not Assigned(FOutbound) or (DesktopProof(APeerId, APublicKey) <> AProof) or
    not FConnections.CanSendPacket(APeerId, Length(APayload) + SessionHeaderSize(AChannel)) then
    Exit;
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AData.Context := AContext;
  AData.RequiresStable := False;
  AData.SharePayload(APayload);
  Result := Assigned(Forward(AData, AChannel, False, True)) and AData.DeliveryAccepted;
end;

{作用：取得同一连接的模式与验签结果。使用位置：通讯所有者发布界面快照。
 实现方法：一次读取当前代次的两项状态。写入时间：2026-12-02 02:00。}
function TSessionManager.SecurityStatus(const APeerId: string;
  out APeerAuthenticated: Boolean): TPeerSecurityMode;
var
  AFailure: TSecureHandshakeFailure;
begin
  Result := SecurityStatus(APeerId, APeerAuthenticated, AFailure);
end;

{作用：读取当前握手的具体失败原因。使用位置：通讯线程生成联系人状态快照。
 实现方法：同一次查找读取同一代次的模式、认证结果与失败原因。写入时间：2026-12-28 01:50。}
function TSessionManager.SecurityStatus(const APeerId: string; out APeerAuthenticated: Boolean;
  out AFailure: TSecureHandshakeFailure): TPeerSecurityMode;
var
  AChannel: TSessionPeerSecurity;
begin
  AFailure := shfNone;
  AChannel := SecurityChannel(APeerId);
  if Assigned(AChannel) then
  begin
    Result := AChannel.Mode;
    APeerAuthenticated := AChannel.PeerAuthenticated;
    AFailure := AChannel.Failure;
  end
  else
  begin
    Result := psPending;
    APeerAuthenticated := False;
  end;
end;

{作用：读取群成员的链路快照。使用位置：群状态同步和接收。
 实现方法：只观察当前在线通道，以本机凭据编号区分连接。写入时间：2026-12-21 20:30。}
function TSessionManager.ReadGroupLink(const APeerId: string): TGroupLink;
var
  AChannel: TSessionPeerSecurity;
begin
  Result := Default(TGroupLink);
  if not IsOnline(APeerId) then
  begin
    Result.State := glOffline;
    Exit;
  end;
  AChannel := SecurityChannel(APeerId);
  if not Assigned(AChannel) then
    Exit;
  Result.Generation := AChannel.RpcProof;
  Result.Verified := AChannel.PeerAuthenticated;
  case AChannel.Mode of
    psPlain: Result.State := glPlain;
    psEncrypted: Result.State := glEncrypted;
  end;
end;

{作用：推进新建连接的安全协商。使用位置：通讯线程循环。
 实现方法：逐 Peer 检查 Stable 状态、发送首帧并处理超时。写入时间：2026-12-02 01:02。}
procedure TSessionManager.PumpSecurity;
var
  AId: string;
  AChannel: TSessionPeerSecurity;
  AFrame: TBytes;
begin
  if not Assigned(FOnEpoch) then
    Exit;
  for AId in FOnlinePeers.Keys do
  begin
    AChannel := SecurityChannel(AId);
    if not Assigned(AChannel) then
      Continue;
    AFrame := AChannel.PollHandshake(GetTickCount64);
    if Length(AFrame) > 0 then
      SendSecurity(AId, AFrame);
  end;
end;

{作用：提交设备介绍。使用位置：通讯线程的首次身份交换。
 实现方法：独立限长标记走有序 Stable，仅传递应用签名的介绍和应答。写入时间：2026-12-28 22:46。}
procedure TSessionManager.SendIntroduction(const APeerId, AText: string);
var
  AData: ICommData;
  AContext: TCommContext;
  ABytes: TBytes;
begin
  ABytes := TEncoding.UTF8.GetBytes(AText);
  if (Length(ABytes) = 0) or (Length(ABytes) > INTRODUCTION_MAX_BYTES) then
    Exit;
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(TBytes.Create(INTRODUCTION_TAG) + ABytes);
  Forward(AData, 0, True);
end;

{作用：发送 Session 0 密钥协商调用。使用位置：当前代次的安全握手。
 实现方法：按握手阶段构造 JSON-RPC 请求、响应或错误。写入时间：2026-12-02 01:02。}
procedure TSessionManager.SendSecurity(const APeerId: string; const AFrame: TBytes);
var
  AWire, ATextBytes: TBytes;
  AData: ICommData;
  AContext: TCommContext;
  AText, ABody: string;
begin
  ABody := TNetEncoding.Base64.EncodeBytesToString(AFrame);
  case AFrame[0] of
    1: AText := Format('{"jsonrpc":"2.0","id":1,"method":"p2p.identity.open","params":["%s"]}', [ABody]);
    2: AText := Format('{"jsonrpc":"2.0","id":1,"result":"%s"}', [ABody]);
    3: AText := Format('{"jsonrpc":"2.0","id":2,"method":"p2p.identity.finish","params":["%s"]}', [ABody]);
    4: AText := Format('{"jsonrpc":"2.0","id":2,"result":"%s"}', [ABody]);
  else
    AText := '{"jsonrpc":"2.0","id":null,"error":{"code":-32001,"message":"Peer authentication failed"}}';
  end;
  ATextBytes := TEncoding.UTF8.GetBytes(AText);
  SetLength(AWire, Length(ATextBytes) + 1);
  AWire[0] := RPC_SECURITY_TAG;
  Move(ATextBytes[0], AWire[1], Length(ATextBytes));
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(AWire);
  if Assigned(FOnSecurityTrace) then
    FOnSecurityTrace(Format('security.send peer=%s step=%d', [APeerId, AFrame[0]]));
  Forward(AData, 0, True);
end;

{作用：解析并处理认证 RPC。使用位置：Session 0 的安全分支。
 实现方法：只接收有界 Stable 报文，校验阶段后交密码状态机。写入时间：2026-12-02 01:02。}
procedure TSessionManager.ReceiveSecurity(const AData: ICommData);
var
  AFrame, AReply: TBytes;
  AId: string;
  AValue, ABody, AField: TJSONValue;
  AJson: TJSONObject;
  AChannel: TSessionPeerSecurity;
  AIdentity: TPeerIdentity;
  APublic: TPeerPublicIdentity;
  AMode: TPeerSecurityMode;
  AOperation: string;
  ANumber: Integer;
begin
  if not AData.RequiresStable then
    Exit;
  AId := AData.Context.PeerId;
  AChannel := SecurityChannel(AId);
  if not Assigned(AChannel) then
    Exit;
  AFrame := AData.CopyPayload;
  if (Length(AFrame) <= 1) or (Length(AFrame) > RPC_SECURITY_MAX_BYTES) then
    Exit;
  AValue := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(AFrame, 1, Length(AFrame) - 1));
  try
    if not (AValue is TJSONObject) then
      Exit;
    AJson := TJSONObject(AValue);
    AField := AJson.GetValue('jsonrpc');
    if not (AField is TJSONString) or (AField.Value <> '2.0') then
      Exit;
    if Assigned(AJson.GetValue('error')) then
      AFrame := TBytes.Create(5)
    else
    begin
      AField := AJson.GetValue('method');
      if Assigned(AField) and not (AField is TJSONString) then
        Exit;
      AOperation := '';
      if Assigned(AField) then
        AOperation := AField.Value;
      AField := AJson.GetValue('id');
      if not (AField is TJSONNumber) or not TryStrToInt(AField.Value, ANumber) then
        Exit;
      if AOperation = '' then
        ABody := AJson.GetValue('result')
      else
      begin
        AField := AJson.GetValue('params');
        if not (AField is TJSONArray) or (TJSONArray(AField).Count <> 1) then
          Exit;
        ABody := TJSONArray(AField).Items[0];
      end;
      if not (ABody is TJSONString) then
        Exit;
      try
        AFrame := TNetEncoding.Base64.DecodeStringToBytes(ABody.Value);
      except
        on EConvertError do
          Exit;
      end;
      if (Length(AFrame) = 0) or not ((AFrame[0] = 1) and (ANumber = 1) and
        (AOperation = 'p2p.identity.open') or (AFrame[0] = 2) and (ANumber = 1) and (AOperation = '') or
        (AFrame[0] = 3) and (ANumber = 2) and (AOperation = 'p2p.identity.finish') or
        (AFrame[0] = 4) and (ANumber = 2) and (AOperation = '')) then
        Exit;
    end;
    AIdentity := nil;
    if (AChannel.Mode = psPending) and (AFrame[0] in [1, 2]) then
    begin
      AIdentity := FOnLocalIdentity;
      if Assigned(FOnSecurityFailureTrace) then
        if Assigned(AIdentity) then
        begin
          AChannel.LocalPublicKey := AIdentity.PublicKey;
          APublic.Key := AChannel.LocalPublicKey;
          AChannel.LocalFingerprint := APublic.Fingerprint;
        end
        else
          AChannel.LocalFingerprint := 'unavailable';
    end;
    AMode := AChannel.Mode;
    try
      AReply := AChannel.HandleHandshake(AFrame, AIdentity);
    except
      on AError: Exception do
      begin
        if Assigned(FOnSecurityFailureTrace) then
          FOnSecurityFailureTrace(Format('security.exception peer=%s step=%d local_epoch=%u remote_epoch=%u class=%s',
            [AId, AFrame[0], AChannel.LocalEpoch, AChannel.RemoteEpoch, AError.ClassName]));
        raise;
      end;
    end;
    if Assigned(FOnSecurityFailureTrace) and (AMode = psPending) and (AChannel.Failure <> shfNone) then
      FOnSecurityFailureTrace(Format('security.failed peer=%s step=%d mode=%d local_epoch=%u remote_epoch=%u %s ' +
        'local_fp=%s expected_peer_fp=%s', [AId, AFrame[0], Ord(AChannel.Mode), AChannel.LocalEpoch,
        AChannel.RemoteEpoch, AChannel.FailureDetails, AChannel.LocalFingerprint, AChannel.ExpectedPeerFingerprint]) +
        AChannel.SignatureDiagnostics(AChannel.LocalPublicKey));
    if Assigned(FOnSecurityTrace) then
      FOnSecurityTrace(Format('security.received peer=%s step=%d mode=%d authenticated=%d',
        [AId, AFrame[0], Ord(AChannel.Mode), Ord(AChannel.PeerAuthenticated)]));
    if Length(AReply) <> 0 then
      SendSecurity(AId, AReply);
    if Assigned(FOnPeerReady) and (AMode = psPending) and
      (AChannel.Mode in [psPlain, psEncrypted]) then
      FOnPeerReady(AId);
  finally
    AValue.Free;
  end;
end;

{作用：计算实际业务准入大小。使用位置：聊天与文件排队和发送时。
 实现方法：要求完成模式协商，将密文开销并入 Stable 容量。写入时间：2026-12-02 01:02。}
function TSessionManager.ProtectedSize(const APeerId: string; var ASize: Integer;
  var ARequiresStable: Boolean): Boolean;
var
  AMode: TPeerSecurityMode;
begin
  if not Assigned(FOnEpoch) then
    Exit(True);
  AMode := SecurityMode(APeerId);
  if AMode = psEncrypted then
  begin
    if ASize > MaxInt - SECURE_RECORD_OVERHEAD then
      Exit(False);
    Inc(ASize, SECURE_RECORD_OVERHEAD);
    ARequiresStable := True;
  end;
  Result := AMode in [psPlain, psEncrypted];
end;

{作用：按 Peer 与短编号查找绑定。
 使用位置：收包和控制处理时。
 实现方法：只在对应 Peer 的现有绑定中匹配短编号。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.Find(const APeerId: string; AId: UInt64): TSessionBinding;
var
  ABinding: TSessionBinding;
begin
  for ABinding in FBindings do
    if (ABinding.PeerId = APeerId) and (ABinding.Id = AId) then
      Exit(ABinding);
  Result := nil;
end;

{作用：取得发送输入接口。
 使用位置：应用接线时。
 实现方法：返回本对象的发送接口。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.GetSendInPin: ICommSender;
begin
  Result := Self;
end;

{作用：取得接收输入接口。
 使用位置：应用接线时。
 实现方法：返回本对象的接收接口。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.GetReceiveInPin: ICommReceiver;
begin
  Result := Self;
end;

{作用：转发带短编号的会话包。
 使用位置：控制报文与已排队业务数据发送时。
 实现方法：按目标身份补充 Peer 引用，加 VarInt 短编号后交外侧发送 Pin。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.Forward(const AData: ICommData; AId: UInt64;
  AHandshake, AProtectedDatagram: Boolean): ICommData;
var
  AHeader: array[0..7] of Byte;
  AChannel: TSessionPeerSecurity;
  AContext: TCommContext;
begin
  Result := AData;
  if Assigned(FOnEpoch) then
  begin
    AChannel := SecurityChannel(AData.Context.PeerId);
    if not Assigned(AChannel) or (not AHandshake and not (AChannel.Mode in [psPlain, psEncrypted])) then
      Exit(nil);
    AContext := AData.Context;
    AContext.LocalEpoch := AChannel.LocalEpoch;
    AContext.RemoteEpoch := AChannel.RemoteEpoch;
    if not AHandshake and (AChannel.Mode = psEncrypted) and
      not AProtectedDatagram then
    begin
      Result := FPool.Acquire;
      Result.RequiresStable := True;
      Result.SharePayload(AChannel.Seal(AId, AData.CopyPayload));
    end;
    Result.Context := AContext;
  end;
  if (AId <> 0) and not Result.RequiresStable and not AHandshake then
  begin
    AContext := Result.Context;
    AContext.RealtimeDatagram := True;
    Result.Context := AContext;
    Result.DeliveryAccepted := False;
  end;
  Result.Peer := FConnections.GetPeer(AData.Context.PeerId);
  WriteVarInt(AId, AHeader);
  Result.PushHeader(AHeader, SessionHeaderSize(AId));
  FOutbound.Send(Result);
end;

{作用：构造会话生命周期控制报文。
 使用位置：打开、确认、拒绝或关闭会话时。
 实现方法：编码命令与会话信息，使用零号会话转发。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.SendControl(const APeerId: string; ACommand: TSessionCommand;
  AId: UInt64; const AChatId: string; AIsGroup: Boolean);
var
  AEpoch: Int64;
  AHeader: TSessionOpenHeader;
  APayload: TBytes;
  AData: ICommData;
  AContext: TCommContext;
begin
  AHeader.Control.Command := ACommand;
  AHeader.Control.SessionId := AId;
  if ACommand in [OpenCommand, OpenFileCommand] then
  begin
    AHeader.ChatId := StringToGUID(AChatId);
    AHeader.IsGroup := Ord(AIsGroup);
    SetLength(APayload, SizeOf(AHeader));
    Move(AHeader, APayload[0], SizeOf(AHeader));
  end
  else
  begin
    SetLength(APayload, SizeOf(AHeader.Control));
    Move(AHeader.Control, APayload[0], SizeOf(AHeader.Control));
  end;
  if Assigned(FChatEpoch) and (AChatId <> '') and (ACommand in [OpenCommand, OpenOkCommand]) then
  begin
    AEpoch := FChatEpoch(AChatId);
    SetLength(APayload, Length(APayload) + SizeOf(AEpoch));
    Move(AEpoch, APayload[Length(APayload) - SizeOf(AEpoch)], SizeOf(AEpoch));
  end;
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AData.Context := AContext;
  AData.SharePayload(APayload);
  Forward(AData, 0);
end;

{作用：记录文件邀约会话阶段。使用位置：通讯线程收发会话控制和业务消息。
 实现方法：输出 Peer、传输编号与短会话号。写入时间：2026-12-18 01:05。}
procedure TSessionManager.TraceFileInvite(const AEvent, APeerId, ATransferId: string;
  AId: UInt64);
begin
  if Assigned(FOnFileInviteTrace) then
    FOnFileInviteTrace(Format('file.invite.%s peer=%s transfer=%s session=%d',
      [AEvent, APeerId, ATransferId, AId]));
end;

{作用：通知文件会话打开失败。使用位置：通讯线程关闭打开失败的发送绑定后。
 实现方法：按绑定的 Peer 和传输编号回报原因。写入时间：2026-12-18 01:42。}
procedure TSessionManager.NotifyFileOpenFailure(ABinding: TSessionBinding;
  AReason: TFileSessionOpenFailure);
var
  AReceiver: IFileSessionOpenFailure;
begin
  if Supports(FFileReceiver, IFileSessionOpenFailure, AReceiver) then
    AReceiver.FileSessionOpenFailed(ABinding.PeerId, ABinding.ChatId, AReason);
end;

{作用：识别需跟踪的具名邀约。使用位置：文件会话交接业务包时。
 实现方法：只借用可能为具名邀约的短载荷并核对命令字节。写入时间：2026-12-18 01:05。}
function TSessionManager.IsTracedFileOffer(const AData: ICommData): Boolean;
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  if not Assigned(FOnFileInviteTrace) or
    (AData.PayloadSize > SizeOf(TFileOfferHeader) + 1024) then
    Exit(False);
  AData.BorrowPayload(ABytes, AOffset, ACount);
  Result := (ACount > 0) and (ABytes[AOffset] = FileNamedOffer);
end;

{作用：处理远端打开请求。
 使用位置：零号会话收到 OPEN 时。
 实现方法：核对绑定和业务会话并发送确认或拒绝。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.HandleOpen(const APeerId, AChatId: string;
  AId: UInt64; AIsGroup, AIsFile: Boolean; ARemoteEpoch: Int64);
var
  AAllowed: Boolean;
  AAdmission: IFileSessionAdmission;
  ABinding: TSessionBinding;
begin
  if AIsFile then
    TraceFileInvite('open_received', APeerId, AChatId, AId);
  if (AId = DESKTOP_MEDIA_CHANNEL) or (AId = RDP_CHANNEL) or
    ((AId and 1 = 0) <> (CompareStr(APeerId, FLocalId) < 0)) then
  begin
    if AIsFile then
      TraceFileInvite('open_invalid_session', APeerId, AChatId, AId);
    Exit;
  end;
  ABinding := Find(APeerId, AId);
  if ABinding = nil then
  begin
    if AIsFile then
    begin
      if Supports(FFileReceiver, IFileSessionAdmission, AAdmission) then
        case AAdmission.CheckFileSession(APeerId, AChatId) of
          fsaPending: Exit;
          fsaAllowed: AAllowed := True;
        else
          AAllowed := False;
        end
      else
        AAllowed := Assigned(FFileReceiver) and FFileReceiver.OpenFileSession(APeerId, AChatId);
    end
    else
      AAllowed := FApp.OpenChat(APeerId, AChatId, AIsGroup);
    ABinding := TSessionBinding.Create;
    FBindings.Add(ABinding);
    ABinding.PeerId := APeerId;
    ABinding.ChatId := AChatId;
    ABinding.Id := AId;
    ABinding.IsGroup := AIsGroup;
    ABinding.IsFile := AIsFile;
    ABinding.RemoteChatEpoch := ARemoteEpoch;
    ABinding.Opened := AAllowed;
    ABinding.Closed := not ABinding.Opened;
    TrackInboundChat(ABinding, ABinding.Opened);
  end;
  if ABinding.Opened and not ABinding.Closed and (ABinding.ChatId = AChatId) and
    (ABinding.IsGroup = AIsGroup) and (ABinding.IsFile = AIsFile) then
  begin
    if ABinding.RemoteChatEpoch <> ARemoteEpoch then
      Exit;
    if AIsFile then
      SendControl(APeerId, OpenOkCommand, AId)
    else
      SendControl(APeerId, OpenOkCommand, AId, AChatId);
    if AIsFile then
      TraceFileInvite('open_ok_attempt', APeerId, AChatId, AId);
  end
  else
  begin
    SendControl(APeerId, RejectCommand, AId);
    if AIsFile then
      TraceFileInvite('open_reject_attempt', APeerId, AChatId, AId);
  end;
end;

{作用：分派会话控制命令。
 使用位置：零号会话入站时。
 实现方法：解析命令并更新绑定状态及应答。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.Control(const AData: ICommData);
var
  APeerId: string;
  APayload: TBytes;
  AHeader: TSessionControlHeader;
  ARemoteEpoch: Int64;
  AOpenHeader: TSessionOpenHeader;
  AId: UInt64;
  ABinding: TSessionBinding;
  AFileOpenFailed: Boolean;
begin
  APeerId := AData.Context.PeerId;
  APayload := AData.CopyPayload;
  if Length(APayload) = 0 then
    Exit;
  if (APayload[0] = Byte(Ord(GroupStateCommand))) or
    (APayload[0] = Byte(Ord(GroupSecurityCommand))) or
    (APayload[0] = Byte(Ord(FriendStateCommand))) or
    (APayload[0] = Byte(Ord(FriendProfileCommand))) then
  begin
    FInbound.Receive(AData);
    Exit;
  end;
  if (Length(APayload) < SizeOf(AHeader)) or
    (APayload[0] < Byte(Ord(Low(TSessionCommand)))) or
    (APayload[0] > Byte(Ord(High(TSessionCommand)))) then
    Exit;
  Move(APayload[0], AHeader, SizeOf(AHeader));
  AId := AHeader.SessionId;
  if (AId = 0) or (AId >= (UInt64(1) shl 62)) then
    Exit;
  ARemoteEpoch := 0;
  if Assigned(FChatEpoch) and (((AHeader.Command = OpenCommand) and
    (Length(APayload) = SizeOf(AOpenHeader) + 8)) or ((AHeader.Command = OpenOkCommand) and
    (Length(APayload) = SizeOf(AHeader) + 8))) then
  begin
    Move(APayload[Length(APayload) - 8], ARemoteEpoch, 8);
    SetLength(APayload, Length(APayload) - 8);
  end;
  if (AHeader.Command = OpenCommand) and Assigned(FChatEpoch) and (ARemoteEpoch = 0) then
  begin
    SendControl(APeerId, RejectCommand, AId);
    Exit;
  end;
  if AHeader.Command in [OpenCommand, OpenFileCommand] then
  begin
    if Length(APayload) <> SizeOf(AOpenHeader) then
      Exit;
    Move(APayload[0], AOpenHeader, SizeOf(AOpenHeader));
    if (AOpenHeader.IsGroup <= 1) and
      ((AHeader.Command = OpenCommand) or (AOpenHeader.IsGroup = 0)) then
      HandleOpen(APeerId, GUIDToString(AOpenHeader.ChatId), AId,
        AOpenHeader.IsGroup = 1, AHeader.Command = OpenFileCommand, ARemoteEpoch);
    Exit;
  end;
  if (Length(APayload) <> SizeOf(AHeader)) or
    not (AHeader.Command in [OpenOkCommand, RejectCommand, CloseCommand, CloseOkCommand]) then
    Exit;
  ABinding := Find(APeerId, AId);
  if (ABinding = nil) and (AHeader.Command = CloseCommand) then
  begin
    ABinding := TSessionBinding.Create;
    FBindings.Add(ABinding);
    ABinding.PeerId := APeerId;
    ABinding.Id := AId;
  end;
  if ABinding = nil then
    Exit;
  if (AHeader.Command = OpenOkCommand) and (ABinding.Attempts > 0) and not ABinding.Closed then
  begin
    if Assigned(FChatEpoch) and (ABinding.IsFile <> (ARemoteEpoch = 0)) then
      Exit;
    if ABinding.Opened and (ABinding.RemoteChatEpoch <> ARemoteEpoch) then
      Exit;
    ABinding.RemoteChatEpoch := ARemoteEpoch;
    if ABinding.IsFile and not ABinding.Opened then
      TraceFileInvite('open_ok_received', APeerId, ABinding.ChatId, AId);
    ABinding.Opened := True;
    TrackInboundChat(ABinding, True);
  end
  else if AHeader.Command = CloseOkCommand then
    ABinding.ClosePending := False
  else if (AHeader.Command = CloseCommand) or
    ((AHeader.Command = RejectCommand) and (ABinding.Attempts > 0) and not ABinding.Opened) then
  begin
    AFileOpenFailed := ABinding.IsFile and not ABinding.Opened and not ABinding.Closed and
      (ABinding.Attempts > 0) and (ABinding.Pending.Count > 0);
    ABinding.Closed := True;
    TrackInboundChat(ABinding, False);
    ABinding.Pending.Clear;
    ClearSent(ABinding);
    if AFileOpenFailed then
      if AHeader.Command = RejectCommand then
      begin
        TraceFileInvite('open_reject_received', APeerId, ABinding.ChatId, AId);
        NotifyFileOpenFailure(ABinding, fsofRejected);
      end
      else
      begin
        TraceFileInvite('open_close_received', APeerId, ABinding.ChatId, AId);
        NotifyFileOpenFailure(ABinding, fsofClosed);
      end;
    if AHeader.Command = CloseCommand then
      SendControl(APeerId, CloseOkCommand, AId);
  end;
end;

{作用：登记已认证的实时接收入口。使用位置：双方就绪时。
 实现方法：通讯线程发布只读代次快照，接收线程不读取认证表。写入时间：2026-12-11。}
procedure TSessionManager.BindDatagram(const APeerId: string; AChannel, AProof: UInt64;
  AReceiver: TSessionDatagramReceiver);
var
  AKey: string;
  ASecurity: TSessionPeerSecurity;
  ABinding: TSessionDatagramBinding;
begin
  if (AChannel < VPN_DATAGRAM_CHANNEL) or (AChannel >= (UInt64(1) shl 62)) or
    (AProof = 0) or not Assigned(AReceiver) or
    (DesktopProof(APeerId, AKey) <> AProof) or not FSecurePeers.TryGetValue(APeerId, ASecurity) then
    raise EInvalidOpException.Create('实时通道认证失效。');
  ABinding.PeerId := APeerId;
  ABinding.Channel := AChannel;
  ABinding.Proof := AProof;
  ABinding.LocalEpoch := ASecurity.LocalEpoch;
  ABinding.RemoteEpoch := ASecurity.RemoteEpoch;
  ABinding.Receiver := AReceiver;
  UnbindDatagram(APeerId, AChannel);
  TMonitor.Enter(FDatagramBindings);
  try
    FDatagramBindings.Add(ABinding);
  finally
    TMonitor.Exit(FDatagramBindings);
  end;
end;

{作用：撤销实时接收入口。使用位置：断开、认证换代和退出。
 实现方法：等待在途回调返回，通道零撤销该好友全部绑定。写入时间：2026-12-11。}
procedure TSessionManager.UnbindDatagram(const APeerId: string; AChannel: UInt64);
var
  I: Integer;
begin
  TMonitor.Enter(FDatagramBindings);
  try
    for I := FDatagramBindings.Count - 1 downto 0 do
      if (FDatagramBindings[I].PeerId = APeerId) and
        ((AChannel = 0) or (FDatagramBindings[I].Channel = AChannel)) then
        FDatagramBindings.Delete(I);
  finally
    TMonitor.Exit(FDatagramBindings);
  end;
end;

{作用：发布已开放的聊天短会话。使用位置：通讯所有者处理会话打开和关闭。
 实现方法：在独立短锁内维护 Peer 到短会话编号的只读查询数据。
 写入时间：2026-12-20 02:10。}
procedure TSessionManager.TrackInboundChat(ABinding: TSessionBinding; AOpen: Boolean);
var
  AChannels: TList<UInt64>;
begin
  if ABinding.IsFile then
    Exit;
  TMonitor.Enter(FInboundChatChannels);
  try
    if AOpen then
    begin
      if not FInboundChatChannels.TryGetValue(ABinding.PeerId, AChannels) then
      begin
        AChannels := TList<UInt64>.Create;
        FInboundChatChannels.Add(ABinding.PeerId, AChannels);
      end;
      if not AChannels.Contains(ABinding.Id) then
        AChannels.Add(ABinding.Id);
    end
    else if FInboundChatChannels.TryGetValue(ABinding.PeerId, AChannels) then
    begin
      AChannels.Remove(ABinding.Id);
      if AChannels.Count = 0 then
        FInboundChatChannels.Remove(ABinding.PeerId);
    end;
  finally
    TMonitor.Exit(FInboundChatChannels);
  end;
end;

{作用：识别需要等待持久化的入站通道。使用位置：可靠业务输入 Pin。
 实现方法：查询聊天短会话快照，锁外完成入队。
 写入时间：2026-12-20 02:10。}
function TSessionManager.TracksInboundChat(const APeer: string; AChannel: UInt64): Boolean;
var
  AChannels: TList<UInt64>;
begin
  TMonitor.Enter(FInboundChatChannels);
  try
    Result := FInboundChatChannels.TryGetValue(APeer, AChannels) and AChannels.Contains(AChannel);
  finally
    TMonitor.Exit(FInboundChatChannels);
  end;
end;

{作用：同步交付非 Stable 数据。使用位置：Connection 接收 Pin。
 实现方法：只读绑定并同步调用短回调，撤销期间丢弃。可靠业务和零号控制仍归通讯线程。
 写入时间：2026-12-11。}
procedure TSessionManager.Receive(const AData: ICommData);
var
  ABytes: TBytes;
  ACount, AHeader: Integer;
  AId: UInt64;
  AContext: TCommContext;
  ABinding: TSessionDatagramBinding;
begin
  if not AData.RequiresStable and not AData.Context.BeforeConnection then
  begin
    AData.BorrowDatagram(ABytes, ACount);
    if (ACount = 0) or not ReadVarInt(ABytes, AId, AHeader) or (AHeader >= ACount) then
      Exit;
    if AId <> 0 then
    begin
      AContext := AData.Context;
      if not TMonitor.TryEnter(FDatagramBindings) then
        Exit;
      try
        for ABinding in FDatagramBindings do
          if (ABinding.Channel = AId) and (ABinding.PeerId = AContext.PeerId) and
            (ABinding.LocalEpoch = AContext.LocalEpoch) and (ABinding.RemoteEpoch = AContext.RemoteEpoch) then
          begin
            ABinding.Receiver(ABinding.PeerId, ABinding.Proof, Copy(ABytes, AHeader, ACount - AHeader));
            Break;
          end;
      finally
        TMonitor.Exit(FDatagramBindings);
      end;
      Exit;
    end;
  end;
  if AData.RequiresStable then
  begin
    AData.BorrowDatagram(ABytes, ACount);
    if (ACount > 1) and ReadVarInt(ABytes, AId, AHeader) and (AId <> 0) and
      TracksInboundChat(AData.Context.PeerId, AId) then
      AData.SetReceivePending(True);
  end;
  FInboundQueue.Add(AData);
end;

{作用：判断是否有会话入站数据待处理。
 使用位置：组装层汇总通讯线程的空闲条件时。
 实现方法：读取线程安全列表的数量。
 写入时间：2026-11-22 07:33。}
function TSessionManager.HasPendingInbound: Boolean;
begin
  Result := FInboundQueue.Count > 0;
end;

{作用：处理通讯线程本轮的会话入站数据。
 使用位置：TSessionManager.Pump 开始时。
 实现方法：独占删除队首，按固定批次取出数据，在列表锁外解析和分派。
 写入时间：2026-11-22 07:33。}
procedure TSessionManager.ProcessInboundBatch;
var
  AData: ICommData;
  ACount, ATurn: Integer;
  ALeavePending: Boolean;
begin
  ACount := Min(FInboundQueue.Count, INBOUND_BUSINESS_BATCH_LIMIT);
  for ATurn := 1 to ACount do
  begin
    AData := FInboundQueue[0] as ICommData;
    FInboundQueue.Delete(0);
    ProcessInboundData(AData, ALeavePending);
    if not ALeavePending and AData.ReceivePending then
      AData.SetReceivePending(False);
  end;
end;

{作用：分流零号命令。使用位置：会话接收。
 实现方法：按首字节区分 RPC 和现有二进制命令。写入时间：2026-11-25 09:00。}
procedure TSessionManager.DispatchControl(const AData: ICommData;
  const ABytes: TBytes; ACount: Integer; ARpcProof: UInt64);
var
  AKind: Byte;
  APreviousProof: UInt64;
  AText: string;
begin
  if not Assigned(FRpcReceiver) and not Assigned(FVpnControl) and not Assigned(FVoiceControl) and
    not Assigned(FChatRpc) and not Assigned(FApplicationRequest) then
  begin
    Control(AData);
    Exit;
  end;
  if ACount = 0 then
    Exit;
  if ABytes[0] <> RPC_CONTROL_TAG then
  begin
    Control(AData);
    Exit;
  end;
  if (ACount <= RPC_HEADER_SIZE) or (ACount > RPC_HEADER_SIZE + RPC_MAX_RESPONSE_BYTES) then
    Exit;
  AKind := ABytes[1];
  if (AKind < Byte(Ord(Low(TSessionRpcKind)))) or (AKind > Byte(Ord(High(TSessionRpcKind)))) then
    Exit;
  if (AKind = Byte(srkRequest)) and (ACount > RPC_HEADER_SIZE + RPC_MAX_TEXT_BYTES) then
    Exit;
  AText := TEncoding.UTF8.GetString(ABytes, RPC_HEADER_SIZE, ACount - RPC_HEADER_SIZE);
  if (AKind = Byte(srkRequest)) and (ARpcProof <> 0) and Assigned(FApplicationRequest) and
    FApplicationRequest(AData.Context.PeerId, ARpcProof, AText) then
    Exit;
  if Assigned(FChatRpc) and (ARpcProof <> 0) and
    ((AKind = Byte(srkRequest)) = AText.StartsWith('{"jsonrpc":"2.0","method":"PullMessages"')) and
    FChatRpc(AData.Context.PeerId, ARpcProof, AText) then
    Exit;
  if (AKind = Byte(srkRequest)) and (ARpcProof <> 0) and Assigned(FVoiceControl) and
    FVoiceControl(AData.Context.PeerId, ARpcProof, AText) then
    Exit;
  if (AKind = Byte(srkRequest)) and (ARpcProof <> 0) and Assigned(FVpnControl) and
    FVpnControl(AData.Context.PeerId, ARpcProof, AText) then
    Exit;
  if not Assigned(FRpcReceiver) then
    Exit;
  APreviousProof := FInboundRpcProof;
  FInboundRpcProof := ARpcProof;
  try
    FRpcReceiver(AData.Context.PeerId, TSessionRpcKind(AKind), AText);
  finally
    FInboundRpcProof := APreviousProof;
  end;
end;

{作用：提交可靠 Echo 报文。使用位置：通讯所有者发送请求或自动回包。
 实现方法：检查现有 Session 0 可靠发送资格，沿用会话安全封装。写入时间：2026-12-14 04:42。}
function TSessionManager.SendEchoFrame(const APeerId: string; const AFrame: TBytes): Boolean;
var
  ASize: Integer;
  ARequiresStable: Boolean;
  AData: ICommData;
  AContext: TCommContext;
begin
  ASize := Length(AFrame);
  ARequiresStable := True;
  if not Assigned(FStableAdmission) or not ProtectedSize(APeerId, ASize, ARequiresStable) or
    not FStableAdmission.CanQueueChannel(APeerId, 0, ASize, 0) then
    Exit(False);
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(AFrame);
  Result := Assigned(Forward(AData, 0));
end;

{作用：开始一次用户发起的 Echo。使用位置：通讯所有者处理好友资料动作。
 实现方法：编码请求并记住本轮要核验的好友、标识和原文。写入时间：2026-12-14 04:42。}
function TSessionManager.BeginEcho(const APeerId, AText: string; const ARequestId: TGUID;
  ADeadline: UInt64; const AOnReply: TSessionEchoReply): Boolean;
var
  AHeader: TSessionEchoHeader;
  ATextBytes, AFrame: TBytes;
begin
  FEchoPending := Default(TSessionEchoPending);
  if not Assigned(FEchoAllowed) or not FEchoAllowed(APeerId) or not Assigned(AOnReply) or
    IsEqualGUID(ARequestId, TGUID.Empty) or (GetTickCount64 >= ADeadline) or (Trim(AText) = '') then
    Exit(False);
  ATextBytes := TEncoding.UTF8.GetBytes(AText);
  if Length(ATextBytes) > ECHO_MAX_TEXT_BYTES then
    Exit(False);
  AHeader.Command := EchoRequestCommand;
  AHeader.RequestId := ARequestId;
  SetLength(AFrame, SizeOf(AHeader) + Length(ATextBytes));
  Move(AHeader, AFrame[0], SizeOf(AHeader));
  Move(ATextBytes[0], AFrame[SizeOf(AHeader)], Length(ATextBytes));
  Result := SendEchoFrame(APeerId, AFrame);
  if Result then
  begin
    FEchoPending.PeerId := APeerId;
    FEchoPending.Text := AText;
    FEchoPending.RequestId := ARequestId;
    FEchoPending.Deadline := ADeadline;
    FEchoPending.OnReply := AOnReply;
  end;
end;

{作用：回送 Echo 请求或确认本机测试结果。使用位置：已解封的可靠 Session 0 入站。
 实现方法：校验好友和载荷，回送原文字节，仅通知匹配且未超时的请求。写入时间：2026-12-14 04:42。}
procedure TSessionManager.ReceiveEcho(const AData: ICommData; ACount: Integer);
var
  AHeader: TSessionEchoHeader;
  AFrame: TBytes;
  APeerId, AText: string;
  AOnReply: TSessionEchoReply;
begin
  APeerId := AData.Context.PeerId;
  if not AData.RequiresStable or (ACount <= SizeOf(AHeader)) or
    (ACount > SizeOf(AHeader) + ECHO_MAX_TEXT_BYTES) or
    not Assigned(FEchoAllowed) or not FEchoAllowed(APeerId) then
    Exit;
  AFrame := AData.CopyPayload;
  Move(AFrame[0], AHeader, SizeOf(AHeader));
  if IsEqualGUID(AHeader.RequestId, TGUID.Empty) then
    Exit;
  if AHeader.Command = EchoRequestCommand then
  begin
    AFrame[0] := Ord(EchoReplyCommand);
    SendEchoFrame(APeerId, AFrame);
    Exit;
  end;
  if not Assigned(FEchoPending.OnReply) or (GetTickCount64 >= FEchoPending.Deadline) or
    (APeerId <> FEchoPending.PeerId) or not IsEqualGUID(AHeader.RequestId, FEchoPending.RequestId) then
    Exit;
  AText := TEncoding.UTF8.GetString(AFrame, SizeOf(AHeader), ACount - SizeOf(AHeader));
  if AText <> FEchoPending.Text then
    Exit;
  AOnReply := FEchoPending.OnReply;
  FEchoPending := Default(TSessionEchoPending);
  AOnReply(AText);
end;

{作用：发送零号 RPC 帧。使用位置：RPC 通道。
 实现方法：编码方向及 UTF-8 载荷，经现有可靠发送入口提交。写入时间：2026-11-25 09:00。}
procedure TSessionManager.SendRpc(const APeerId: string; AKind: TSessionRpcKind;
  const AText: string; ARpcProof: UInt64; const ATraceTag: string);
var
  APayload: TBytes;
  AFrame: TBytes;
  AData: ICommData;
  AContext: TCommContext;
begin
  APayload := TEncoding.UTF8.GetBytes(AText);
  if (Length(APayload) = 0) or (Length(APayload) > RPC_MAX_RESPONSE_BYTES) or
    ((AKind = srkRequest) and (Length(APayload) > RPC_MAX_TEXT_BYTES)) then
    raise EArgumentException.Create('Invalid RPC payload size');
  SetLength(AFrame, RPC_HEADER_SIZE + Length(APayload));
  AFrame[0] := RPC_CONTROL_TAG;
  AFrame[1] := Ord(AKind);
  Move(APayload[0], AFrame[RPC_HEADER_SIZE], Length(APayload));
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(AFrame);
  if Assigned(FRpcQueue) then
    QueueControl(AData, ARpcProof, ATraceTag)
  else
    Forward(AData, 0);
end;

{作用：有界排队零号业务。使用位置：RPC 线程或等待认证的应用控制消息。
 实现方法：为业务记录保留原始数据与有效期。写入时间：2026-12-02 01:22。}
procedure TSessionManager.QueueControl(const AData: ICommData; ARpcProof: UInt64;
  const ATraceTag: string);
var
  AQueued: TSessionQueuedRpc;
begin
  AQueued.Data := AData;
  AQueued.TraceTag := ATraceTag;
  AQueued.RpcProof := ARpcProof;
  AQueued.Deadline := GetTickCount64 + RPC_QUEUE_TIMEOUT_MS;
  if FRpcQueue.PushItem(AQueued) <> wrSignaled then
    raise EInvalidOpException.Create('Session 0 control queue is full');
end;

{作用：转发工作线程提交的 RPC。使用位置：通讯所有者循环。
 实现方法：等待协商完成，再使用与其他业务相同的加密入口。写入时间：2026-12-02 01:02。}
procedure TSessionManager.PumpRpc;
var
  ARpc: TSessionQueuedRpc;
  AMode: TPeerSecurityMode;
  ATurn, ACount: Integer;

  {作用：记录带标签的 VPN 控制命令去向。使用位置：通讯线程出队时。
   实现方法：只记录调用方提供的阶段标识，不读取 RPC 正文。写入时间：2026-12-11 17:35。}
  procedure TraceQueue(const AStage: string);
  begin
    if (ARpc.TraceTag <> '') and Assigned(FVpnTrace) then
      FVpnTrace(AStage + ' ' + ARpc.TraceTag + ' peer=' + ARpc.Data.Context.PeerId);
  end;

begin
  if not Assigned(FRpcQueue) then
    Exit;
  ACount := Min(FRpcQueue.QueueSize, INBOUND_BUSINESS_BATCH_LIMIT);
  for ATurn := 1 to ACount do
  begin
    if FRpcQueue.PopItem(ARpc) <> wrSignaled then
      Break;
    if GetTickCount64 >= ARpc.Deadline then
      TraceQueue('rpc_expired')
    else if (ARpc.RpcProof <> 0) and not MatchesRpcProof(ARpc.Data.Context.PeerId, ARpc.RpcProof) then
      TraceQueue('rpc_proof_changed')
    else
    begin
      AMode := SecurityMode(ARpc.Data.Context.PeerId);
      if AMode = psPending then
      begin
        if FRpcQueue.PushItem(ARpc) <> wrSignaled then
          TraceQueue('rpc_requeue_failed');
      end
      else if not (AMode in [psPlain, psEncrypted]) then
        TraceQueue('rpc_security_unavailable')
      else if Assigned(Forward(ARpc.Data, 0)) then
        TraceQueue('rpc_forwarded')
      else
        TraceQueue('rpc_forward_failed');
    end;
  end;
end;

{作用：提交建连前 Session 0 命令。使用位置：打洞模块。
 实现方法：附加零号 VarInt，经既有 Stable 发送 Pin 交给 Connection 层。
 写入时间：2026-11-29 01:00。}
procedure TSessionManager.SendHolePunch(const ABytes: TBytes;
  const AEndpoint, ARelaySource, ARelayServer: TPeerEndpoint; ALocalSocketId: Cardinal);
begin
  QueueConnectionCommand(ABytes, AEndpoint, ARelaySource, ARelayServer, ALocalSocketId);
end;

{作用：提交独立的 Session 0 非 Stable 命令。使用位置：打洞与超级节点验证。
 实现方法：附加零号 VarInt，沿已有发送 PIN 传送建连前命令。
 写入时间：2026-12-13 13:35。}
procedure TSessionManager.SendConnectionCommand(const ABytes: TBytes;
  const AEndpoint, ARelaySource, ARelayServer: TPeerEndpoint);
begin
  QueueConnectionCommand(ABytes, AEndpoint, ARelaySource, ARelayServer, 0);
end;

{作用：封装建连前 Session 0 命令。使用位置：打洞和节点验证共用入口。
  实现方法：本地路径仅写入 ICommData 属性，不写入载荷。写入时间：2026-12-29 11:31。}
procedure TSessionManager.QueueConnectionCommand(const ABytes: TBytes;
  const AEndpoint, ARelaySource, ARelayServer: TPeerEndpoint; ALocalSocketId: Cardinal);
var
  AData: ICommData;
  AContext: TCommContext;
  AHeader: Byte;
begin
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.BeforeConnection := True;
  AContext.RelaySource := ARelaySource;
  AContext.RelayServer := ARelayServer;
  AData.Context := AContext;
  AData.Endpoint := AEndpoint;
  AData.LocalSocketId := ALocalSocketId;
  AData.SharePayload(ABytes);
  AHeader := 0;
  AData.PushHeader(AHeader, SizeOf(AHeader));
  FOutbound.Send(AData);
end;

{作用：分派入站会话数据。
 使用位置：内侧通讯线程取出完整业务包后。
 实现方法：消费短编号，验证绑定后交聊天或文件入口。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.ProcessInboundData(const AData: ICommData; out ALeavePending: Boolean);
var
  AId: UInt64;
  ABytes: TBytes;
  ACount, AHeaderSize: Integer;
  ABinding: TSessionBinding;
  AContext: TCommContext;
  AChannel: TSessionPeerSecurity;
  APlain: TBytes;
  AMode: TPeerSecurityMode;
  ARpcProof: UInt64;
begin
  ALeavePending := False;
  ARpcProof := 0;
  AData.BorrowDatagram(ABytes, ACount);
  if (ACount = 0) or not ReadVarInt(ABytes, AId, AHeaderSize) or
    (AHeaderSize >= ACount) then
    Exit;
  AData.Consume(AHeaderSize);
  if AData.Context.BeforeConnection then
  begin
    if (AId = 0) and (ABytes[AHeaderSize] = HOLE_PUNCH_TAG) and Assigned(FOnHolePunchPacket) then
      FOnHolePunchPacket(AData);
    Exit;
  end;
  if Assigned(FOnEpoch) then
  begin
    AContext := AData.Context;
    AChannel := SecurityChannel(AContext.PeerId);
    if not Assigned(AChannel) or (AContext.LocalEpoch <> AChannel.LocalEpoch) or
      (AContext.RemoteEpoch <> AChannel.RemoteEpoch) then
    begin
      ALeavePending := True;
      Exit;
    end;
    if (AId = VPN_DATAGRAM_CHANNEL) or (AId = VOICE_DATAGRAM_CHANNEL) or
      (AId = GROUP_VOICE_DATAGRAM_CHANNEL) then
      Exit;
    if (AId = 0) and (ABytes[AHeaderSize] = INTRODUCTION_TAG) then
    begin
      if AData.RequiresStable and (ACount > AHeaderSize + 1) and
        (ACount <= AHeaderSize + 1 + INTRODUCTION_MAX_BYTES) and Assigned(FOnIntroduction) then
      begin
        AData.Consume(1);
        FOnIntroduction(AData);
      end;
      Exit;
    end;
    if (AId = 0) and (ABytes[AHeaderSize] = RPC_SECURITY_TAG) then
    begin
      ReceiveSecurity(AData);
      Exit;
    end;
    if not AChannel.AllowsInboundPlain then
    begin
      AMode := AChannel.Mode;
      if not AData.RequiresStable or not AChannel.Open(AId, AData.CopyPayload, APlain) then
        Exit;
      AData.SharePayload(APlain);
      if (AChannel.Mode = psEncrypted) and AChannel.PeerAuthenticated then
        ARpcProof := AChannel.RpcProof;
      if Assigned(FOnPeerReady) and (AMode = psPending) and (AChannel.Mode = psEncrypted) then
        FOnPeerReady(AContext.PeerId);
    end;
  end;
  if AId = 0 then
  begin
    AData.BorrowDatagram(ABytes, ACount);
    if (ACount > 0) and (ABytes[0] in [Ord(EchoRequestCommand), Ord(EchoReplyCommand)]) then
    begin
      ReceiveEcho(AData, ACount);
      Exit;
    end;
    if (ACount > 0) and (ABytes[0] = RDP_CONTROL_TAG) then
    begin
      if (ARpcProof <> 0) and Assigned(FRdpReceiver) and (ACount > 1) and
        (ACount <= DESKTOP_CONTROL_MAX + 1) then
        FRdpReceiver(AData.Context.PeerId, ARpcProof, False, Copy(ABytes, 1, ACount - 1));
      Exit;
    end;
    if (ACount > 0) and (ABytes[0] = DESKTOP_CONTROL_TAG) then
    begin
      if (ARpcProof <> 0) and Assigned(FDesktopReceiver) and (ACount > 1) and
        (ACount <= DESKTOP_CONTROL_MAX + 1) then
        FDesktopReceiver(AData.Context.PeerId, ARpcProof, False, Copy(ABytes, 1, ACount - 1));
      Exit;
    end;
    DispatchControl(AData, ABytes, ACount, ARpcProof);
    Exit;
  end;
  if AId = DESKTOP_MEDIA_CHANNEL then
  begin
    if (ARpcProof <> 0) and Assigned(FDesktopReceiver) and
      (AData.PayloadSize > 0) and (AData.PayloadSize <= DESKTOP_MEDIA_MAX) then
      FDesktopReceiver(AData.Context.PeerId, ARpcProof, True, AData.CopyPayload);
    Exit;
  end;
  if AId = SPEED_TEST_CHANNEL then
  begin
    if Assigned(FSpeedTestReceiver) and AData.RequiresStable and
      (AData.PayloadSize > 0) and (AData.PayloadSize <= SPEED_TEST_MAX_PAYLOAD) then
      FSpeedTestReceiver(AData.Context.PeerId, SpeedTestProof(AData.Context.PeerId),
        AData.CopyPayload);
    Exit;
  end;
  if AId = RDP_CHANNEL then
  begin
    if (ARpcProof <> 0) and Assigned(FRdpReceiver) and
      (AData.PayloadSize > 0) and (AData.PayloadSize <= DESKTOP_MEDIA_MAX) then
      FRdpReceiver(AData.Context.PeerId, ARpcProof, True, AData.CopyPayload);
    Exit;
  end;
  AContext := AData.Context;
  ABinding := Find(AContext.PeerId, AId);
  if (ABinding <> nil) and ABinding.Opened and not ABinding.Closed then
  begin
    AContext.ChatId := ABinding.ChatId;
    AContext.ChatEpoch := ABinding.RemoteChatEpoch;
    AContext.IsGroup := ABinding.IsGroup;
    AContext.IsFile := ABinding.IsFile;
    AData.Context := AContext;
    if ABinding.IsFile then
    begin
      if (FFileReceiver <> nil) and AData.RequiresStable then
      begin
        if IsTracedFileOffer(AData) then
          TraceFileInvite('offer_received', ABinding.PeerId, ABinding.ChatId, AId);
        FFileReceiver.Receive(AData);
      end;
    end
    else
    begin
      ALeavePending := True;
      FInbound.Receive(AData);
    end;
  end;
end;

{作用：处理 Peer 上下线变化。
 使用位置：连接层状态通知时。
 实现方法：离线时保存可重投数据并清理连接内绑定。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.PeerChanged(const APeer: TConnectionPeer);
var
  AIndex: Integer;
begin
  if Assigned(FOnEpoch) then
    if APeer.Online then
      FOnlinePeers.AddOrSetValue(APeer.Id, 0)
    else
    begin
      FOnlinePeers.Remove(APeer.Id);
      ResetSecurity(APeer.Id);
    end;
  if not APeer.Online then
  begin
    for AIndex := FBindings.Count - 1 downto 0 do
      if FBindings[AIndex].PeerId = APeer.Id then
      begin
        TrackInboundChat(FBindings[AIndex], False);
        RetainForReplay(FBindings[AIndex]);
        FBindings.Delete(AIndex);
      end;
    FNextIds.Remove(APeer.Id);
  end;
  if FFileReceiver <> nil then
    FFileReceiver.FilePeerChanged(APeer);
  FApp.PeerChanged(APeer);
end;

{作用：保存待重投可靠数据。
 使用位置：连接断开或绑定失效时。
 实现方法：按原顺序保留未确认的业务对象。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.RetainForReplay(ABinding: TSessionBinding);
var
  AData, AReplay, APlain: ICommData;
  ABytes: TBytes;
  ACount, APrefix, AInsertAt: Integer;
begin
  if ABinding.Closed or ABinding.IsFile then
    Exit;
  APrefix := SessionHeaderSize(ABinding.Id);
  AInsertAt := 0;
  for AData in ABinding.ReliableSent do
  begin
    if FPlainByWire.TryGetValue(AData, APlain) then
      AReplay := APlain
    else
    begin
      AData.BorrowDatagram(ABytes, ACount);
      AReplay := FPool.Acquire;
      AReplay.Context := AData.Context;
      AReplay.RequiresStable := True;
      AReplay.SharePayload(Copy(ABytes, APrefix, ACount - APrefix));
    end;
    FReplay.Insert(AInsertAt, AReplay);
    Inc(AInsertAt);
  end;
  ClearSent(ABinding);
  while ABinding.Pending.Count <> 0 do
  begin
    AData := ABinding.Pending.Dequeue;
    if AData.RequiresStable then
    begin
      FReplay.Insert(AInsertAt, AData);
      Inc(AInsertAt);
    end;
  end;
end;

{作用：移除已确认业务数据。
 使用位置：Stable 报告交付时。
 实现方法：从相应绑定的可靠发送表中移除对象。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.StableDelivered(const AData: ICommData);
var
  ABinding: TSessionBinding;
  AContext: TCommContext;
begin
  AContext := AData.Context;
  if Assigned(AContext.SendTicket) then
    AContext.SendTicket.Complete(True);
  ABinding := FindChat(AContext.PeerId, AContext.ChatId);
  if ABinding <> nil then
    ABinding.ReliableSent.Remove(AData);
  FPlainByWire.Remove(AData);
end;

{作用：记录本地拒绝或旧代次未确认。使用位置：通讯线程消费 Stable 发送结果时。
 实现方法：记录提交所属代次和消息号，保留原有重投流程。写入时间：2026-12-17 21:00。}
procedure TSessionManager.StableSendFailed(const AFailure: TStableSendFailure);
const
  REASONS: array[TStableSendFailureReason] of string = ('epoch_unconfirmed',
    'connection_closed', 'stale_context', 'missing_peer', 'missing_endpoint',
    'connection_unavailable', 'admission_rejected', 'transport_stopped', 'cancelled');
var
  ATicket: ICommSendTicket;
begin
  if Assigned(AFailure.Data) then
  begin
    ATicket := AFailure.Data.Context.SendTicket;
    if Assigned(ATicket) then
      ATicket.Complete(False);
  end;
  if Assigned(FOnStableSendTrace) then
    FOnStableSendTrace(Format(
      'stable.send_result reason=%s peer=%s channel=%d message=%d local_epoch=%d remote_epoch=%d',
      [REASONS[AFailure.Reason], AFailure.PeerId, AFailure.ChannelId, AFailure.MessageNo,
       AFailure.LocalEpoch, AFailure.RemoteEpoch]));
end;

{作用：释放绑定的重投引用。使用位置：关闭或连接重置时。
 实现方法：同时删除密文到原始业务块的映射。写入时间：2026-12-02 01:02。}
procedure TSessionManager.ClearSent(ABinding: TSessionBinding);
var
  AData: ICommData;
begin
  for AData in ABinding.ReliableSent do
    FPlainByWire.Remove(AData);
  ABinding.ReliableSent.Clear;
end;

{作用：重投保留的可靠消息。
 使用位置：连接恢复后的通讯循环时。
 实现方法：按会话顺序重新排队并延迟额度不足的 Peer。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.ReplayMessages;
var
  AIndex: Integer;
  AData: ICommData;
  AContext: TCommContext;
  ADeferred: TDictionary<string, Byte>;
  AKey: string;
begin
  if FReplay.Count = 0 then
    Exit;
  ADeferred := TDictionary<string, Byte>.Create;
  try
    AIndex := 0;
    while AIndex < FReplay.Count do
    begin
      AData := FReplay[AIndex];
      AContext := AData.Context;
      AKey := AContext.PeerId + AContext.ChatId;
      if not ADeferred.ContainsKey(AKey) and
        CanQueueText(AContext.PeerId, AContext.ChatId, AData.PayloadSize, True) then
      begin
        Send(AData);
        FReplay.Delete(AIndex);
      end
      else
      begin
        ADeferred.AddOrSetValue(AKey, 0);
        Inc(AIndex);
      end;
    end;
  finally
    ADeferred.Free;
  end;
end;

{作用：按 Peer 和聊天身份查找绑定。
 使用位置：业务发送与交付确认时。
 实现方法：遍历当前绑定并比较 Peer 和聊天 ID。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.FindChat(const APeerId, AChatId: string): TSessionBinding;
var
  ABinding: TSessionBinding;
begin
  Result := nil;
  for ABinding in FBindings do
    if not ABinding.Closed and (ABinding.PeerId = APeerId) and (ABinding.ChatId = AChatId) then
    begin
      Result := ABinding;
      if ABinding.Opened then
        Exit;
    end;
end;

{作用：分配连接内短会话编号。
 使用位置：新建业务绑定时。
 实现方法：按 Peer 的奇偶序列取下一个编号。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.NextSessionId(const APeerId: string): UInt64;
begin
  if FNextIds.TryGetValue(APeerId, Result) then
    Exit;
  if CompareStr(FLocalId, APeerId) < 0 then
    Result := 2
  else
    Result := 1;
end;

{作用：判断业务数据能否排队。
 使用位置：聊天与文件提交前。
 实现方法：结合绑定状态、数据长度和 Stable 或普通包额度。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.CanQueueText(const APeerId, AChatId: string;
  APayloadSize: Integer; ARequiresStable: Boolean): Boolean;
var
  ABinding: TSessionBinding;
  AId: UInt64;
  APending: Integer;
begin
  APending := 0;
  ABinding := FindChat(APeerId, AChatId);
  if ABinding <> nil then
  begin
    if ABinding.Pending.Count >= 32 then
      Exit(False);
    AId := ABinding.Id;
    APending := ABinding.Pending.Count;
  end
  else
    AId := NextSessionId(APeerId);
  if (AId >= (UInt64(1) shl 62)) or (APayloadSize <= 0) or
    (APayloadSize > MaxInt - SessionHeaderSize(AId)) then
    Exit(False);
  Inc(APayloadSize, SessionHeaderSize(AId));
  if Assigned(FOnEpoch) and FConnections.IsOnline(APeerId) and
    (SecurityMode(APeerId) = psPending) then
  begin
    // 已在线的消息可先入会话队列，Pump 在协商成功前不提交给 Stable。
    if ARequiresStable then
      Exit(APayloadSize <= StableMaxMessage - SECURE_RECORD_OVERHEAD);
    Exit(FConnections.CanSendPacket(APeerId, APayloadSize));
  end;
  if not ProtectedSize(APeerId, APayloadSize, ARequiresStable) then
    Exit(False);
  if ARequiresStable then
    Result := (FStableAdmission <> nil) and FStableAdmission.CanQueueChannel(APeerId, AId, APayloadSize, APending, AChatId)
  else
    Result := FConnections.CanSendPacket(APeerId, APayloadSize);
end;

{作用：接收业务出站数据。
 使用位置：聊天与文件发送 Pin 调用时。
 实现方法：检查目标与会话，建立绑定或放入待发队列。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.Send(const AData: ICommData);
var
  ASelected: TSessionBinding;
  AContext: TCommContext;
  AId: UInt64;
begin
  AContext := AData.Context;
  if AContext.ChatId = '' then
  begin
    if Assigned(FRpcQueue) and (SecurityMode(AContext.PeerId) = psPending) then
      QueueControl(AData)
    else
      Forward(AData, 0);
    Exit;
  end;
  // 聊天和文件只接收可靠业务。实时业务直接调用 TrySendProtectedDatagram。
  if not AData.RequiresStable then
    Exit;
  // 文件生产者已检查本地待发量。Pin 已收到的块入队等待 Stable 容量。
  if not AContext.IsFile and not CanQueueText(AContext.PeerId, AContext.ChatId,
    AData.PayloadSize, AData.RequiresStable) then
    Exit;
  ASelected := FindChat(AContext.PeerId, AContext.ChatId);
  if (ASelected <> nil) and (ASelected.IsFile <> AContext.IsFile) then
    Exit;
  if ASelected = nil then
  begin
    AId := NextSessionId(AContext.PeerId);
    FNextIds.AddOrSetValue(AContext.PeerId, AId + 2);
    ASelected := TSessionBinding.Create;
    FBindings.Add(ASelected);
    ASelected.PeerId := AContext.PeerId;
    ASelected.ChatId := AContext.ChatId;
    ASelected.IsGroup := AContext.IsGroup;
    ASelected.IsFile := AContext.IsFile;
    ASelected.Id := AId;
  end;
  ASelected.Pending.Enqueue(AData);
  if AContext.IsFile and IsTracedFileOffer(AData) then
    TraceFileInvite('offer_queued', ASelected.PeerId, ASelected.ChatId, ASelected.Id);
end;

{作用：推进会话和连接工作。
 使用位置：通讯线程每轮循环时。
 实现方法：处理入站批次和连接通知，再推进可靠重投及会话打开关闭重试。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.Pump;
var
  ABinding: TSessionBinding;
  ANow: UInt64;
  AData, AWire: ICommData;
  ASize: Integer;
  AStable, AFileOffer: Boolean;
begin
  if Assigned(FOnEpoch) then
  begin
    FConnections.Pump;
    PumpSecurity;
    ProcessInboundBatch;
    PumpRpc;
  end
  else
  begin
    ProcessInboundBatch;
    FConnections.Pump;
  end;
  ReplayMessages;
  ANow := GetTickCount64;
  if Assigned(FEchoPending.OnReply) and (ANow >= FEchoPending.Deadline) then
    FEchoPending := Default(TSessionEchoPending);
  for ABinding in FBindings do
  begin
    ASize := 0;
    AStable := False;
    if not ProtectedSize(ABinding.PeerId, ASize, AStable) then
      Continue;
    if ABinding.ClosePending and
      ((ABinding.CloseAttempts = 0) or (ANow - ABinding.LastClose >= 350)) then
    begin
      if ABinding.CloseAttempts >= 8 then
        ABinding.ClosePending := False
      else
      begin
        SendControl(ABinding.PeerId, CloseCommand, ABinding.Id);
        ABinding.LastClose := ANow;
        Inc(ABinding.CloseAttempts);
      end;
    end;
    if ABinding.Closed or (ABinding.Pending.Count = 0) then
      Continue;
    if ABinding.Opened then
    begin
      while ABinding.Pending.Count <> 0 do
      begin
        AData := ABinding.Pending.Peek;
        ASize := AData.PayloadSize + SessionHeaderSize(ABinding.Id);
        AStable := AData.RequiresStable;
        if not ProtectedSize(ABinding.PeerId, ASize, AStable) then
          Break;
        if AStable and ((FStableAdmission = nil) or
          not FStableAdmission.CanQueueChannel(ABinding.PeerId, ABinding.Id,
            ASize, 0, ABinding.ChatId)) then
          Break;
        AFileOffer := ABinding.IsFile and IsTracedFileOffer(AData);
        AWire := Forward(AData, ABinding.Id);
        if not Assigned(AWire) then
          Break;
        ABinding.Pending.Dequeue;
        if AFileOffer then
          TraceFileInvite('offer_submitted', ABinding.PeerId, ABinding.ChatId, ABinding.Id);
        if AWire.RequiresStable and not ABinding.IsFile then
        begin
          ABinding.ReliableSent.Add(AWire);
          if AWire <> AData then
            FPlainByWire.Add(AWire, AData);
        end;
      end;
    end
    else if (not ABinding.IsFile or IsOnline(ABinding.PeerId)) and
      ((ABinding.Attempts = 0) or (ANow - ABinding.LastOpen >= 350)) then
    begin
      if ABinding.Attempts >= 8 then
      begin
        ABinding.Closed := True;
        ABinding.Pending.Clear;
        if ABinding.IsFile then
        begin
          TraceFileInvite('open_timeout', ABinding.PeerId, ABinding.ChatId, ABinding.Id);
          NotifyFileOpenFailure(ABinding, fsofTimeout);
        end;
        Continue;
      end;
      if ABinding.IsFile then
      begin
        SendControl(ABinding.PeerId, OpenFileCommand, ABinding.Id, ABinding.ChatId);
        TraceFileInvite('open_attempt', ABinding.PeerId, ABinding.ChatId, ABinding.Id);
      end
      else
        SendControl(ABinding.PeerId, OpenCommand, ABinding.Id, ABinding.ChatId, ABinding.IsGroup);
      ABinding.LastOpen := ANow;
      Inc(ABinding.Attempts);
    end;
  end;
end;

{作用：关闭指定聊天的各 Peer 绑定。
 使用位置：业务请求关闭会话时。
 实现方法：遍历聊天绑定并启动关闭流程。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.CloseChat(const AChatId: string);
begin
  ClosePeerChat(AChatId, '');
end;

{作用：关闭指定 Peer 的聊天绑定。
 使用位置：成员关系变化时。
 实现方法：只对匹配的 Peer 与聊天绑定发送关闭。
 写入时间：2026-11-18 01:40（补注）。}
procedure TSessionManager.ClosePeerChat(const AChatId, APeerId: string);
var
  ABinding: TSessionBinding;
  AIndex: Integer;
  AContext: TCommContext;
begin
  for AIndex := FReplay.Count - 1 downto 0 do
  begin
    AContext := FReplay[AIndex].Context;
    if (AContext.ChatId = AChatId) and ((APeerId = '') or (AContext.PeerId = APeerId)) then
      FReplay.Delete(AIndex);
  end;
  for ABinding in FBindings do
    if (ABinding.ChatId = AChatId) and not ABinding.Closed and
      ((APeerId = '') or (ABinding.PeerId = APeerId)) then
    begin
      ABinding.Closed := True;
      TrackInboundChat(ABinding, False);
      ABinding.Pending.Clear;
      ClearSent(ABinding);
      ABinding.ClosePending := ABinding.Opened or (ABinding.Attempts > 0);
    end;
end;

{作用：查询目标 Peer 在线状态。
 使用位置：业务层检查发送对象时。
 实现方法：委托连接层返回当前状态。
 写入时间：2026-11-18 01:40（补注）。}
function TSessionManager.IsOnline(const APeerId: string): Boolean;
begin
  Result := FConnections.IsOnline(APeerId);
end;

end.
