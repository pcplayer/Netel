unit Netel.Vpn.Bridge;

interface

uses
  System.SysUtils, System.JSON, NetelV.Protocol, Netel.Vpn.Client,
  P2P.Settings, P2P.SessionManager, P2P.Application;

type
  TVpnGrantRow = record
    Peer, Name, Key, SavedKey: string;
  end;
  TNetelVpnNotice = procedure(const AText: string) of object;

  TNetelVpnBridge = class
  private
    // Netel 通讯线程独占本对象和 UDP 客户端。
    FSession: TSessionManager;
    FCore: TP2PApplication;
    FConfigured, FProbing: Boolean;
    FNextProbe, FNextReady, FNextOffer, FNextAlive, FPeerDeadline: UInt64;
    FPeerLease: Boolean;
    FP2PPort: Word;
    FRecentIds: array[0..63] of TGUID;
    FRecentIndex, FAttempt: Integer;
    FSent, FReceived, FSkipped: UInt64;
    FBound: Boolean;
    FFirstReceived, FReceiveError: Integer;
    FLastPeer: string;
    FNotice: TNetelVpnNotice;
    FParams: TNetelVpnParameters;
    FClient: TNetelVpnClient;
    FLocalAddress, FPeerAddress: TNetelVAddress;
    FStart: TNetelVStart;
    FId: TGUID;
    FProof, FDeadline, FNextLocalSend, FLocalDeadline: UInt64;
    FInitiator, FLocalReady, FRemoteReady, FOfferAcked: Boolean;
    FStatus: string;
    procedure Trace(const AStage: string);
    procedure SetStatus(const AText: string);
    function TrustedProof: UInt64;
    procedure Notify(const AMethod: string; const AId: TGUID; AProof: UInt64);
    procedure NotifyClose(const AId: TGUID; AProof: UInt64);
    procedure ReadOffer(const AParams: TJSONObject; const AId: TGUID; AProof: UInt64);
    function ReceiveControl(const APeerId: string; AProof: UInt64;
      const AText: string): Boolean;
    procedure ReceiveDatagram(const APeerId: string; AProof: UInt64; const APayload: TBytes);
    procedure BeginTunnel(const AId: TGUID; AProof: UInt64; const ASetup: TNetelVStart);
    procedure TryOffer(AProof: UInt64);
    procedure Finish(const AText: string; ANotifyPeer: Boolean);
    procedure PumpLocal(ANow: UInt64);
    procedure RelayLocalDatagram(const APayload: TBytes);
  protected
    procedure SendReady; virtual;
    procedure SendOffer; virtual;
    procedure SendOfferAck; virtual;
    procedure SendAlive; virtual;
  public
    constructor Create(ACore: TP2PApplication; const AParams: TNetelVpnParameters;
      ANotice: TNetelVpnNotice);
    procedure Connect(const APeer: string);
    procedure Disconnect;
    function GrantRows: TArray<TVpnGrantRow>;
    procedure ChangeGrant(const ARow: TVpnGrantRow; AAllow: Boolean);
    function Allowed(const APeer: string): Boolean;
    property LastPeer: string read FLastPeer;
    property Initiator: Boolean read FInitiator;
    destructor Destroy; override;
    procedure Pump;
    property Parameters: TNetelVpnParameters read FParams;
  end;

function ValidVpnEndpoints(const AParams: TNetelVpnParameters; AP2PPort: Word;
  out ACheck: TNetelVStart): Boolean;

implementation

uses
  System.NetEncoding, System.SyncObjs, Winapi.Windows, NetelV.Settings, P2P.Json, P2P.FirebirdStore, System.Generics.Collections;

const
  VPN_OFFER = 'netel.vpn.offer';
  VPN_OFFER_ACK = 'netel.vpn.offerAck';
  VPN_READY = 'netel.vpn.ready';
  VPN_CLOSE = 'netel.vpn.close';
  VPN_ALIVE = 'netel.vpn.alive';
  VPN_OFFER_RETRY_MS = 5000;
  VPN_TIMEOUT_MS = 20000;
  VPN_PROBE_TIMEOUT_MS = 2000;
  VPN_LOCAL_RETRY_MS = 500;
  VPN_READY_RETRY_MS = 2000;
  VPN_KEEPALIVE_MS = 4000;
  VPN_REJECT = 'netel.vpn.reject';
  VPN_PUMP_BATCH = 16;
  VPN_MIN_DATAGRAM = 20 + NetelVTunnelOverhead;

{作用：读取四段规范 IPv4 地址。使用位置：本机 VPN 参数校验。
 实现方法：拒绝越界或具有歧义表示的地址。写入时间：2026-12-11 03:09。}
function ReadIPv4(const AText: string; out AAddress: TNetelVAddress): Boolean;
var
  AParts: TArray<string>;
  AIndex, AValue: Integer;
begin
  AParts := AText.Split(['.']);
  if Length(AParts) <> Length(AAddress) then
    Exit(False);
  for AIndex := 0 to High(AAddress) do
  begin
    if not TryStrToInt(AParts[AIndex], AValue) or (AValue < 0) or (AValue > 255) or
      (IntToStr(AValue) <> AParts[AIndex]) then
      Exit(False);
    AAddress[AIndex] := Byte(AValue);
  end;
  Result := True;
end;

{作用：统一检查本机端口及虚拟地址。使用位置：菜单提交前及桥初始化。
 实现方法：复用 NetelV 的地址检查，不传递真实密钥。写入时间：2026-12-11 10:07。}
function ValidVpnEndpoints(const AParams: TNetelVpnParameters; AP2PPort: Word;
  out ACheck: TNetelVStart): Boolean;
begin
  ACheck := Default(TNetelVStart);
  ACheck.SendKey[0] := 1;
  ACheck.ReceiveKey[0] := 2;
  Result := (AParams.Port >= 1) and (AParams.Port <= High(Word)) and (AParams.Port <> AP2PPort) and
    ReadIPv4(AParams.LocalIp, ACheck.LocalAddress) and
    ReadIPv4(AParams.PeerIp, ACheck.PeerAddress) and ValidNetelVStart(ACheck);
end;

{作用：序列化临时密钥。使用位置：可靠且已加密的 VPN 邀请。
 实现方法：按固定 32 字节编码 Base64。写入时间：2026-12-11 03:09。}
function EncodeKey(const AKey: TNetelVKey): string;
var
  ABytes: TBytes;
begin
  SetLength(ABytes, SizeOf(AKey));
  Move(AKey, ABytes[0], SizeOf(AKey));
  try
    Result := TNetEncoding.Base64.EncodeBytesToString(ABytes);
  finally
    FillChar(ABytes[0], Length(ABytes), 0);
  end;
end;

{作用：读取邀请中的临时密钥。使用位置：授权 Peer 的控制通知。
 实现方法：限制编码和字节长度。写入时间：2026-12-11 03:09。}
function DecodeKey(const AText: string; out AKey: TNetelVKey): Boolean;
var
  ABytes: TBytes;
begin
  if Length(AText) <> 44 then
    Exit(False);
  ABytes := TNetEncoding.Base64.DecodeStringToBytes(AText);
  try
    Result := Length(ABytes) = SizeOf(AKey);
    if Result then
      Move(ABytes[0], AKey, SizeOf(AKey));
  finally
    if Length(ABytes) <> 0 then
      FillChar(ABytes[0], Length(ABytes), 0);
  end;
end;

{作用：注册收发入口。使用位置：启动和保存参数后。
 实现方法：忽略旧自动连接字段，无地址时也能拒绝请求。写入时间：2026-12-11 03:09。}
constructor TNetelVpnBridge.Create(ACore: TP2PApplication; const AParams: TNetelVpnParameters;
  ANotice: TNetelVpnNotice);
var
  ACheck: TNetelVStart;
begin
  inherited Create;
  FCore := ACore;
  FNotice := ANotice;
  FParams := AParams;
  FParams.PeerId := '';
  FP2PPort := ACore.WorkingParameters.BoundPort;
  FConfigured := ValidVpnEndpoints(FParams, FP2PPort, ACheck);
  FLocalAddress := ACheck.LocalAddress;
  FPeerAddress := ACheck.PeerAddress;
  FSession := ACore.SessionNode;
  FSession.VpnTrace := FCore.LogVpnDiagnostic;
  FSession.VpnControl := ReceiveControl;
end;

{作用：生成权限快照。使用位置：设置页。
 实现方法：按好友枚举已绑定身份和授权。写入时间：2026-12-11 10:35。}
function TNetelVpnBridge.GrantRows: TArray<TVpnGrantRow>;
var
  AList: TList<TVpnGrantRow>;
  APeer: TStoredPeer;
  ARow: TVpnGrantRow;
begin
  AList := TList<TVpnGrantRow>.Create;
  try
    for APeer in FCore.ReadPeerRows do
    begin
      ARow.Peer := GUIDToString(APeer.Id);
      ARow.Name := APeer.Name;
      ARow.SavedKey := FCore.StateStore.ReadState('V:' + ARow.Peer);
      ARow.Key := FCore.VerifiedFriendKey(ARow.Peer);
      if (ARow.SavedKey <> '') or (APeer.IsFriend and (ARow.Peer <> FCore.Chat.LocalId)) then
        AList.Add(ARow);
    end;
    Result := AList.ToArray;
  finally
    AList.Free;
  end;
end;

{作用：检查接入权限。使用位置：接收邀请和查询。
 实现方法：核对好友身份与保存的公钥。写入时间：2026-12-11 10:35。}
function TNetelVpnBridge.Allowed(const APeer: string): Boolean;
var
  AKey: string;
begin
  AKey := FCore.VerifiedFriendKey(APeer);
  Result := (AKey <> '') and (FCore.StateStore.ReadState('V:' + APeer) = AKey);
end;

{作用：修改好友接入权限。使用位置：通讯线程执行设置页操作。
 实现方法：核对快照，撤销时只停止入站隧道。写入时间：2026-12-11 10:35。}
procedure TNetelVpnBridge.ChangeGrant(const ARow: TVpnGrantRow; AAllow: Boolean);
var
  AKey: string;
begin
  if not ValidId(ARow.Peer) or SameText(ARow.Peer, FCore.Chat.LocalId) then
    raise EArgumentException.Create('无效的好友身份。');
  AKey := 'V:' + ARow.Peer;
  if FCore.StateStore.ReadState(AKey) <> ARow.SavedKey then
    raise EInvalidOpException.Create('权限已变化，请刷新。');
  if AAllow then
  begin
    if (ARow.Key = '') or (ARow.Key <> FCore.VerifiedFriendKey(ARow.Peer)) or
      (ARow.SavedKey <> '') then
      raise EInvalidOpException.Create('请核对好友公钥，移除旧授权后再添加。');
    FCore.StateStore.WriteState(AKey, ARow.Key);
  end
  else
  begin
    FCore.StateStore.WriteState(AKey, '');
    if not FInitiator and (FParams.PeerId = ARow.Peer) then
      Finish('VPN 已撤销接入权限。', True);
  end;
end;

{作用：主动连接选定好友。使用位置：建立 VPN 命令。
 实现方法：使用当前认证会话，无需本机入站权限。写入时间：2026-12-11 10:35。}
procedure TNetelVpnBridge.Connect(const APeer: string);
var
  AProof: UInt64;
begin
  if Assigned(FClient) or not FConfigured then
    raise EInvalidOpException.Create('请先断开当前连接并确认 VPN 参数。');
  FParams.PeerId := APeer;
  FInitiator := True;
  try
    AProof := TrustedProof;
    if AProof = 0 then
      raise EInvalidOpException.Create('好友尚未建立已认证的 P2P 连接。');
    TryOffer(AProof);
  except
    on AError: Exception do
    begin
      Finish('VPN：' + AError.Message, True);
      raise;
    end;
  end;
end;

{作用：结束本次会话。使用位置：好友菜单。
 实现方法：保留长期许可和地址。写入时间：2026-12-11 10:35。}
procedure TNetelVpnBridge.Disconnect;
begin
  Finish('VPN 已断开。', True);
end;

{作用：撤销回调并关闭本机 VPN。使用位置：通讯所有者停止。
 实现方法：先结束本轮会话，再解绑两个协议入口。写入时间：2026-12-11 03:09。}
destructor TNetelVpnBridge.Destroy;
begin
  FNotice := nil;
  if Assigned(FSession) then
  begin
    Finish('', True);
    FSession.VpnTrace := nil;
    FSession.VpnControl := nil;
  end;
  inherited Destroy;
end;

{作用：通过轮次关联两端事件。使用位置：握手和收尾。实现方法：只记录状态位和隧道标识。
 写入时间：2026-12-11 13:55。}
procedure TNetelVpnBridge.Trace(const AStage: string);
begin
  FCore.LogVpnDiagnostic(Format('%s tunnel=%s initiator=%d local=%d remote=%d peer=%s',
    [AStage, GUIDToString(FId), Ord(FInitiator), Ord(FLocalReady), Ord(FRemoteReady), FParams.PeerId]));
end;

{作用：提交邀请。使用位置：发起端首次请求或等待重试。实现方法：同轮复用编号和方向密钥。
 写入时间：2026-12-11 17:12。}
procedure TNetelVpnBridge.SendOffer;
begin
  Inc(FAttempt);
  Notify(VPN_OFFER, FId, FProof);
  Trace('offer_queued attempt=' + IntToStr(FAttempt));
end;

{作用：确认本轮邀请已受理。使用位置：接收邀请和同轮补邀。
 实现方法：在 Wintun 启动前回送编号，回执入队失败仍可由 Ready 确认。
 写入时间：2026-12-11 17:22。}
procedure TNetelVpnBridge.SendOfferAck;
begin
  try
    Notify(VPN_OFFER_ACK, FId, FProof);
    Trace('offer_ack_queued attempt=' + IntToStr(FAttempt));
  except
    on AError: Exception do
      Trace('offer_ack_queue_failed ' + AError.ClassName);
  end;
end;

{作用：报告本轮仍在线。使用位置：双方声明支持租约后。实现方法：通过认证控制通道传送编号。
 写入时间：2026-12-11 17:12。}
procedure TNetelVpnBridge.SendAlive;
begin
  Notify(VPN_ALIVE, FId, FProof);
end;

{作用：提交本机就绪通知。使用位置：首次就绪及等待对方时的补发。
 实现方法：沿用同一隧道与认证代次。写入时间：2026-12-11 13:55。}
procedure TNetelVpnBridge.SendReady;
begin
  Notify(VPN_READY, FId, FProof);
  Trace('ready_queued');
end;

{作用：发布状态变化。使用位置：VPN 控制和本机驱动状态处理。
 实现方法：只提交与上次不同的文字快照。写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.SetStatus(const AText: string);
begin
  if FParams.PeerId <> '' then
    FLastPeer := FParams.PeerId;
  if (FStatus = AText) and Assigned(FClient) then
    Exit;
  FStatus := AText;
  if Assigned(FNotice) then
    FNotice(AText);
end;

{作用：核对配置好友及当前加密会话。使用位置：VPN 协商与轮询。
 实现方法：复用已绑定公钥的身份校验。写入时间：2026-12-11 03:09。}
function TNetelVpnBridge.TrustedProof: UInt64;
var
  APublicKey: string;
begin
  if not FCore.IsVerifiedFriend(FParams.PeerId) then
    Exit(0);
  Result := FSession.DesktopProof(FParams.PeerId, APublicKey);
end;

{作用：发送 VPN 可靠控制通知。使用位置：本轮会话建立和结束。
 实现方法：编码 JSON-RPC 通知并交给既有 Session 0 队列。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.Notify(const AMethod: string; const AId: TGUID; AProof: UInt64);
var
  AMessage, AValues: TJSONObject;
  ATag: string;
begin
  AMessage := TJSONObject.Create;
  try
    AMessage.AddPair('jsonrpc', '2.0');
    AMessage.AddPair('method', AMethod);
    AValues := TJSONObject.Create;
    AMessage.AddPair('params', AValues);
    AValues.AddPair('tunnel', GUIDToString(AId));
    if (AMethod = VPN_OFFER) or (AMethod = VPN_OFFER_ACK) then
    begin
      AValues.AddPair('attempt', IntToStr(FAttempt));
      ATag := AMethod + ' tunnel=' + GUIDToString(AId) + ' attempt=' + IntToStr(FAttempt);
    end;
    if AMethod = VPN_READY then
      AValues.AddPair('lease', '1');
    if AMethod = VPN_OFFER then
    begin
      AValues.AddPair('ack', '1');
      AValues.AddPair('local', FParams.LocalIp);
      AValues.AddPair('remote', FParams.PeerIp);
      AValues.AddPair('send', EncodeKey(FStart.SendKey));
      AValues.AddPair('receive', EncodeKey(FStart.ReceiveKey));
    end;
    try
      FSession.SendRpc(FParams.PeerId, srkRequest, AMessage.ToJSON, AProof, ATag);
    except
      if ATag <> '' then
        FCore.LogVpnDiagnostic('rpc_queue_failed ' + ATag);
      raise;
    end;
  finally
    AMessage.Free;
  end;
end;

{作用：尽力通知对端关闭本轮 VPN。使用位置：拒绝、故障或退出。
 实现方法：发送失败时由对端超时处理。写入时间：2026-12-11 03:15。}
procedure TNetelVpnBridge.NotifyClose(const AId: TGUID; AProof: UInt64);
begin
  if (AProof = 0) or not FSession.MatchesRpcProof(FParams.PeerId, AProof) then
    Exit;
  try
    Notify(VPN_CLOSE, AId, AProof);
  except
    // 控制队列已关闭或满载时，由对端超时收尾。
  end;
end;

{作用：绑定 UDP 客户端与本轮参数。使用位置：认证邀请发送或接收时。
 实现方法：创建专用回环端点并记录连接代次和截止时间。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.BeginTunnel(const AId: TGUID; AProof: UInt64;
  const ASetup: TNetelVStart);
begin
  FClient := TNetelVpnClient.Create(Word(FParams.Port));
  FSession.LocalReadEvent := FClient.ReadEvent;
  FProof := AProof;
  FId := AId;
  FStart := ASetup;
  FDeadline := GetTickCount64 + VPN_TIMEOUT_MS;
  FNextLocalSend := 0;
  FNextReady := 0;
  FNextOffer := 0;
  FOfferAcked := False;
  FAttempt := 0;
  FNextAlive := 0;
  FPeerDeadline := 0;
  FPeerLease := False;
  FSent := 0;
  FReceived := 0;
  FFirstReceived := 0;
  FReceiveError := 0;
  FSkipped := 0;
  Trace('begin');
  SetStatus('VPN 等待两端 Wintun 就绪。');
end;

{作用：发起一轮全新的 VPN 会话。使用位置：发起端发现对端已认证。
 实现方法：分别生成方向密钥，并用新的 GUID 关联控制与数据。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.TryOffer(AProof: UInt64);
var
  AId: TGUID;
  ASetup: TNetelVStart;
begin
  AId := StringToGUID(NewId);
  ASetup.LocalAddress := FLocalAddress;
  ASetup.PeerAddress := FPeerAddress;
  try
    GenerateNetelVKey(ASetup.SendKey);
    GenerateNetelVKey(ASetup.ReceiveKey);
    BeginTunnel(AId, AProof, ASetup);
    FProbing := True;
    FNextProbe := 0;
    FDeadline := GetTickCount64 + VPN_PROBE_TIMEOUT_MS;
    SetStatus('VPN 正在检查本机 NetelV 监听。');
  finally
    FillChar(ASetup, SizeOf(ASetup), 0);
  end;
end;

{作用：接收已授权对端的邀请。使用位置：VPN 控制通知。
 实现方法：校验镜像地址，使用与邀请相反的收发密钥方向。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.ReadOffer(const AParams: TJSONObject; const AId: TGUID;
  AProof: UInt64);
var
  ASetup: TNetelVStart;
  ALocal, ARemote, ASendKey, AReceiveKey: string;
begin
  if FInitiator or Assigned(FClient) then
    Exit;
  ASetup.LocalAddress := FLocalAddress;
  ASetup.PeerAddress := FPeerAddress;
  try
    if not AParams.TryGetValue<string>('local', ALocal) or (ALocal <> FParams.PeerIp) or
      not AParams.TryGetValue<string>('remote', ARemote) or (ARemote <> FParams.LocalIp) or
      not AParams.TryGetValue<string>('send', ASendKey) or
      not AParams.TryGetValue<string>('receive', AReceiveKey) or
      not DecodeKey(ASendKey, ASetup.ReceiveKey) or not DecodeKey(AReceiveKey, ASetup.SendKey) or
      not ValidNetelVStart(ASetup) then
      raise EArgumentException.Create('两端 VPN 地址或密钥参数不匹配。');
    BeginTunnel(AId, AProof, ASetup);
  finally
    FillChar(ASetup, SizeOf(ASetup), 0);
  end;
end;

{作用：分派 VPN 专用控制通知。使用位置：Session 0 同步分派。
 实现方法：仅消费 VPN 方法并复核配置 Peer、代次和隧道编号。
 写入时间：2026-12-11 03:09。}
function TNetelVpnBridge.ReceiveControl(const APeerId: string; AProof: UInt64;
  const AText: string): Boolean;
var
  AMessage, AParams: TJSONObject;
  AMethod, AVersion, AIdText, AKey, AReason: string;
  AReject: TJSONObject;
  AId, ARecent: TGUID;
  ALease, AAck, AAttemptText, ATag: string;
  AAttempt: Integer;
  AWantsAck: Boolean;
begin
  Result := False;
  if not AText.Contains('netel.vpn.') then
    Exit;
  AMessage := ParseObject(AText);
  if not Assigned(AMessage) then
    Exit;
  try
    if not AMessage.TryGetValue<string>('method', AMethod) or
      ((AMethod <> VPN_OFFER) and (AMethod <> VPN_READY) and (AMethod <> VPN_CLOSE) and
       (AMethod <> VPN_ALIVE) and (AMethod <> VPN_OFFER_ACK) and (AMethod <> VPN_REJECT)) then
      Exit;
    Result := True;
    if not AMessage.TryGetValue<string>('jsonrpc', AVersion) or (AVersion <> '2.0') or
      not AMessage.TryGetValue<TJSONObject>('params', AParams) or not Assigned(AParams) or
      not AParams.TryGetValue<string>('tunnel', AIdText) or not ValidId(AIdText) then
    begin
      if AMethod = VPN_OFFER then
        FCore.LogVpnDiagnostic('offer_invalid_envelope peer=' + APeerId);
      Exit;
    end;
    AId := StringToGUID(AIdText);
    AAttempt := 0;
    if (AMethod = VPN_OFFER) or (AMethod = VPN_OFFER_ACK) or (AMethod = VPN_REJECT) then
    begin
      if AParams.TryGetValue<string>('attempt', AAttemptText) then
        AAttempt := StrToIntDef(AAttemptText, 0);
      ATag := ' tunnel=' + GUIDToString(AId) + ' attempt=' + IntToStr(AAttempt);
      FCore.LogVpnDiagnostic('rpc_received ' + AMethod + ATag + ' peer=' + APeerId);
    end;
    if (AProof = 0) or (FSession.DesktopProof(APeerId, AKey) <> AProof) then
    begin
      if ATag <> '' then
        FCore.LogVpnDiagnostic('rpc_invalid_proof ' + AMethod + ATag + ' peer=' + APeerId);
      Exit;
    end;
    if AMethod = VPN_OFFER then
    begin
      FCore.LogVpnDiagnostic('offer_received' + ATag + ' peer=' + APeerId);
      AWantsAck := AParams.TryGetValue<string>('ack', AAck) and (AAck = '1');
      for ARecent in FRecentIds do
        if IsEqualGUID(ARecent, AId) then
        begin
          FCore.LogVpnDiagnostic('offer_already_closed' + ATag);
          Exit;
        end;
      if not Allowed(APeerId) or (AKey <> FCore.VerifiedFriendKey(APeerId)) then
        AReason := 'denied'
      else if Assigned(FClient) and not FInitiator and (APeerId = FParams.PeerId) and
        (FProof = AProof) and IsEqualGUID(FId, AId) then
      begin
        // 已有同一轮，不重开网卡。等待中的 Ready 由原定时器负责补发。
        FAttempt := AAttempt;
        Trace('offer_duplicate attempt=' + IntToStr(AAttempt));
        if AWantsAck then
          SendOfferAck;
        Exit;
      end
      else if Assigned(FClient) then
        AReason := 'busy'
      else if not FConfigured then
        AReason := 'address'
      else
      begin
        FInitiator := False;
        FParams.PeerId := APeerId;
        try
          ReadOffer(AParams, AId, AProof);
          FAttempt := AAttempt;
          Trace('offer_accepted attempt=' + IntToStr(AAttempt));
          if AWantsAck then
            SendOfferAck;
          Exit;
        except
          on AError: Exception do
          begin
            if AError is EArgumentException then
              AReason := 'address'
            else
              AReason := 'listener';
            Finish('VPN：' + AError.Message, False);
          end;
        end;
      end;
      AReject := TJSONObject.Create;
      try
        AReject.AddPair('jsonrpc', '2.0');
        AReject.AddPair('method', VPN_REJECT);
        AReject.AddPair('params', TJSONObject.Create.AddPair('tunnel', AIdText)
          .AddPair('attempt', IntToStr(AAttempt)).AddPair('reason', AReason));
        FCore.LogVpnDiagnostic('offer_rejected' + ATag + ' reason=' + AReason);
        FSession.SendRpc(APeerId, srkRequest, AReject.ToJSON, AProof, VPN_REJECT + ATag);
      finally
        AReject.Free;
      end;
      Exit;
    end;
    if not Assigned(FClient) or (APeerId <> FParams.PeerId) or (FProof <> AProof) or
      (TrustedProof <> AProof) or not IsEqualGUID(FId, AId) then
      Exit;
    if AMethod = VPN_OFFER_ACK then
    begin
      if FInitiator and not FProbing and not FRemoteReady and not FOfferAcked then
      begin
        FOfferAcked := True;
        Trace('offer_ack_received attempt=' + IntToStr(AAttempt));
      end;
      Exit;
    end;
    if AMethod = VPN_ALIVE then
    begin
      if FPeerLease and FLocalReady and FRemoteReady then
        FPeerDeadline := GetTickCount64 + NetelVLeaseMs;
      Exit;
    end;
    if AMethod = VPN_REJECT then
    begin
      if not FInitiator or FRemoteReady then
        Exit;
      AParams.TryGetValue<string>('reason', AReason);
      if AReason = 'busy' then
        Finish('VPN 对方已有连接。', False)
      else if AReason = 'address' then
        Finish('VPN 请检查双方虚拟地址是否互换。', False)
      else if AReason = 'listener' then
        Finish('VPN 请检查对方 NetelV 监听。', False)
      else
        Finish('VPN 对方未允许本机接入。', False);
      Exit;
    end;
    if AMethod = VPN_READY then
    begin
      Trace('ready_received');
      if AParams.TryGetValue<string>('lease', ALease) and (ALease = '1') then
        FPeerLease := True;
      if FInitiator and FRemoteReady and FLocalReady then
        FNextReady := 0;
      FRemoteReady := True;
    end
    else
      Finish('VPN 已由对端结束。', False);
  finally
    AMessage.Free;
  end;
end;

{作用：把已授权对端的数据报交给本机 NetelV。使用位置：VPN 数据回调。
 实现方法：检查当前会话和报文尺寸，剥离 16 字节隧道编号。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.ReceiveDatagram(const APeerId: string; AProof: UInt64;
  const APayload: TBytes);
begin
  // 仅在已授权且双方就绪期间注册。回调只做本地非阻塞转发，不进入数据库或 UI。
  if (APeerId <> FParams.PeerId) or (AProof <> FProof) or
    (Length(APayload) < SizeOf(FId) + VPN_MIN_DATAGRAM) or
    (Length(APayload) > SizeOf(FId) + NetelVTunnelMaxDatagram) or
    not CompareMem(@FId, @APayload[0], SizeOf(FId)) then
    Exit;
  try
    FClient.Send(nvDatagram, Copy(APayload, SizeOf(FId)));
    Inc(FReceived);
    if FReceived = 1 then
      TInterlocked.Exchange(FFirstReceived, 1);
  except
    on AError: EOSError do
      TInterlocked.Exchange(FReceiveError, AError.ErrorCode);
  end;
end;

{作用：把本机密文交给对端。使用位置：本机 UDP 接收。
 实现方法：保留原始负载，只附加当前的隧道编号。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.RelayLocalDatagram(const APayload: TBytes);
var
  AFrame: TBytes;
begin
  if not FLocalReady or not FRemoteReady or (Length(APayload) < VPN_MIN_DATAGRAM) or
    (Length(APayload) > NetelVTunnelMaxDatagram) then
    Exit;
  SetLength(AFrame, SizeOf(FId) + Length(APayload));
  Move(FId, AFrame[0], SizeOf(FId));
  Move(APayload[0], AFrame[SizeOf(FId)], Length(APayload));
  if FSession.TrySendVpnDatagram(FParams.PeerId, FProof, AFrame) then
  begin
    Inc(FSent);
    if FSent = 1 then
      Trace('first_local_datagram');
  end
  else
    Inc(FSkipped);
end;

{作用：停止本轮 VPN 并清理资源。使用位置：异常、撤销或退出。
 实现方法：尽力通知两端，再清理本机套接字及密钥。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.Finish(const AText: string; ANotifyPeer: Boolean);
begin
  if FBound then
  begin
    FSession.UnbindDatagram(FParams.PeerId, VPN_DATAGRAM_CHANNEL);
    FBound := False;
  end;
  if Assigned(FClient) then
    FSession.LocalReadEvent := 0;
  if Assigned(FClient) then
  begin
    FRecentIds[FRecentIndex] := FId;
    FRecentIndex := (FRecentIndex + 1) mod Length(FRecentIds);
    Trace(Format('finish %s sent=%d received=%d skipped=%d', [AText, FSent, FReceived, FSkipped]));
  end;
  if ANotifyPeer and not FProbing then
    NotifyClose(FId, FProof);
  try
    if Assigned(FClient) and (FNextLocalSend <> 0) then
      FClient.Send(nvStop);
  except
    // 本机监听可能已退出，NetelV 也会按租约收尾。
  end;
  FreeAndNil(FClient);
  FillChar(FStart, SizeOf(FStart), 0);
  FProof := 0;
  FProbing := False;
  FLocalReady := False;
  FRemoteReady := False;
  FNextLocalSend := 0;
  FLastPeer := FParams.PeerId;
  FParams.PeerId := '';
  FInitiator := False;
  SetStatus(AText);
end;

{作用：维护本机启动、心跳和收发。使用位置：通讯线程每轮。
 实现方法：有界读取回复，定时发送 Start 或 KeepAlive。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.PumpLocal(ANow: UInt64);
var
  ACommand: TNetelVCommand;
  APayload: TBytes;
  AIndex: Integer;
begin
  FClient.BeginRead;
  for AIndex := 1 to VPN_PUMP_BATCH do
  begin
    if not FClient.Receive(ACommand, APayload) then
      Break;
    if FProbing then
    begin
      if (ACommand = nvProbe) and (Length(APayload) = 0) then
      begin
        FProbing := False;
        FDeadline := ANow + VPN_TIMEOUT_MS;
        Trace('probe_ok');
        SendOffer;
        FNextOffer := ANow + VPN_OFFER_RETRY_MS;
      end;
      Continue;
    end;
    case ACommand of
      nvReady:
        if Length(APayload) = 0 then
        begin
          FLocalDeadline := ANow + NetelVLeaseMs;
          if not FLocalReady then
          begin
            FLocalReady := True;
            Trace('local_ready');
            SendReady;
            FNextReady := ANow + VPN_READY_RETRY_MS;
          end;
        end;
      nvKeepAlive:
        if FLocalReady and (Length(APayload) = 0) then
          FLocalDeadline := ANow + NetelVLeaseMs;
      nvError:
        raise EInvalidOpException.Create(TEncoding.UTF8.GetString(APayload));
      nvDatagram:
        RelayLocalDatagram(APayload);
    end;
  end;
  if FProbing then
  begin
    if ANow >= FDeadline then
      raise EInvalidOpException.CreateFmt('本机 NetelV 未响应，请检查端口 %d', [FParams.Port]);
    if ANow >= FNextProbe then
    begin
      FClient.Send(nvProbe);
      FNextProbe := ANow + VPN_LOCAL_RETRY_MS;
    end;
    Exit;
  end;
  if FLocalReady and FRemoteReady then
  begin
    if not FBound then
    begin
      FSession.BindDatagram(FParams.PeerId, VPN_DATAGRAM_CHANNEL, FProof, ReceiveDatagram);
      FBound := True;
    end;
    if TInterlocked.Exchange(FFirstReceived, 0) <> 0 then
      Trace('first_peer_datagram');
    if TInterlocked.CompareExchange(FReceiveError, 0, 0) <> 0 then
      RaiseLastOSError(FReceiveError, 'Netel VPN UDP send');
    if FInitiator and (FNextReady = 0) then
    begin
      SendReady;
      FNextReady := ANow + VPN_READY_RETRY_MS;
    end;
    if FPeerLease then
    begin
      if FPeerDeadline = 0 then
        FPeerDeadline := ANow + NetelVLeaseMs;
      if ANow >= FPeerDeadline then
        raise EInvalidOpException.Create('对方 VPN 已停止响应，已释放本机隧道。');
      if ANow >= FNextAlive then
      begin
        SendAlive;
        FNextAlive := ANow + VPN_KEEPALIVE_MS;
      end;
    end;
    SetStatus('VPN 已连接 ' + FParams.PeerIp);
  end
  else if ANow >= FDeadline then
  begin
    if FInitiator and not FRemoteReady then
    begin
      if not FOfferAcked then
        raise EInvalidOpException.Create('未收到对方回执，无法确认 VPN 邀请是否送达。');
      raise EInvalidOpException.Create('对方已收到 VPN 邀请，等待对方就绪超时。');
    end;
    if not FLocalReady then
      raise EInvalidOpException.CreateFmt('等待本机 NetelV 就绪超时，请检查端口 %d。', [FParams.Port]);
    raise EInvalidOpException.Create('本机 Wintun 已就绪，等待对方确认超时。');
  end
  else if FLocalReady and not FInitiator and (ANow >= FNextReady) then
  begin
    SendReady;
    FNextReady := ANow + VPN_READY_RETRY_MS;
  end;
  if FLocalReady and (ANow >= FLocalDeadline) then
    raise EInvalidOpException.Create('本机 NetelV 心跳超时。');
  if FInitiator and not FRemoteReady then
  begin
    if not FOfferAcked and (ANow >= FNextOffer) then
    begin
      SendOffer;
      FNextOffer := ANow + VPN_OFFER_RETRY_MS;
    end;
    if FOfferAcked then
      SetStatus('VPN 对方已收到邀请，等待对方 NetelV 就绪。')
    else
      SetStatus('VPN 等待对方确认收到邀请。');
    Exit;
  end;
  if ANow < FNextLocalSend then
    Exit;
  if FLocalReady then
  begin
    FClient.Send(nvKeepAlive);
    FNextLocalSend := ANow + VPN_KEEPALIVE_MS;
  end
  else
  begin
    if FNextLocalSend = 0 then
    begin
      Trace('local_start');
      SetStatus('VPN 等待本机 NetelV 就绪。');
    end;
    SetLength(APayload, SizeOf(FStart) + SizeOf(FP2PPort));
    Move(FStart, APayload[0], SizeOf(FStart));
    Move(FP2PPort, APayload[SizeOf(FStart)], SizeOf(FP2PPort));
    try
      FClient.Send(nvStart, APayload);
    finally
      FillChar(APayload[0], Length(APayload), 0);
    end;
    FNextLocalSend := ANow + VPN_LOCAL_RETRY_MS;
  end;
end;

{作用：推进入站和出站 VPN 会话。使用位置：Netel 通讯所有者。
 实现方法：核对身份代次，通知接线错误而不停止其它业务。
 写入时间：2026-12-11 03:09。}
procedure TNetelVpnBridge.Pump;
var
  AProof, ANow: UInt64;
begin
  if not Assigned(FClient) then
    Exit;
  try
    AProof := TrustedProof;
    ANow := GetTickCount64;
    if AProof <> FProof then
    begin
      if AProof = 0 then
        Trace('proof_unavailable')
      else
        Trace('proof_changed');
      Finish('VPN 对端连接失效。', False);
    end
    else
      PumpLocal(ANow);
  except
    on AError: Exception do
      Finish('VPN：' + AError.Message, True);
  end;
end;

end.
