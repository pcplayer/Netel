unit Netel.Rdp.Service;

interface

uses
  System.SysUtils, P2P.Application, P2P.Rdp.Tcp, P2P.Rdp.Wire, P2P.Desktop.Access;

type
  TRdpNoticeKind = (rnRequest, rnLaunch, rnChat, rnStatus);

  TRdpNotice = record
    Kind: TRdpNoticeKind;
    Peer, ChatId, Text: string;
    Id: TGUID;
    Port: Word;
  end;

  TRdpNoticeHandler = procedure(const ANotice: TRdpNotice) of object;

  // 所有会话、字节计数及 TCP 端点都归 Netel 通讯线程。
  TNetelRdpService = class
  private type
    TStage = (rsApproval, rsReply, rsHostConnecting, rsHostWaitingClient, rsClientListening,
      rsActive, rsRetryClient, rsRetryHost);
    TRdpSession = class
      Stage: TStage;
      Peer: string;
      Id: TGUID;
      Proof, Deadline, LastPeer, LastPing, FinishDeadline: UInt64;
      Received, Delivered, Credited, Sent, Acknowledged, PeerFinish: UInt64;
      RateStartedAt, RateDuration, RateSent, RateDelivered: UInt64;
      PeerFinished, FinishSent, WriteFinished: Boolean;
      IsClient, RetrySent: Boolean;
      Attempt: Byte;
      LoginDeadline: UInt64;
      AutomaticKey: string;
      AutomaticExpiresUtc: TDateTime;
      Endpoint: TRdpTcpEndpoint;
      Incoming, Outgoing: TBytes;
      procedure AccumulateRate(ANow: UInt64);
      procedure ResetStream;
      destructor Destroy; override;
    end;
  private
    FCore: TP2PApplication;
    FNotify: TRdpNoticeHandler;
    FSession: TRdpSession;
    FPaused: Boolean;
    function TrustedProof(const APeer: string): UInt64;
    function ReadAutomaticGrant(const APeer: string; out AGrant: TDesktopAccessGrant;
      AReport: Boolean = False): Boolean;
    procedure Notice(AKind: TRdpNoticeKind; const AText: string; APort: Word = 0;
      const APeer: string = '');
    procedure SetStage(AStage: TStage; ANow, ATimeout: UInt64);
    function Send(AKind: TRdpCommand; AOffset: UInt64 = 0; ADetail: Byte = 0): Boolean;
    procedure Reject(const APeer: string; AProof: UInt64; const AId: TGUID;
      AReason: TRdpRejectReason);
    procedure Finish(const AText: string; AContactPeer: Boolean);
    procedure Receive(const APeer: string; AProof: UInt64; AData: Boolean; const APayload: TBytes);
    procedure ReceiveData(const AHeader: TRdpHeader; const APayload: TBytes);
    procedure OpenListener(ANow: UInt64);
    function CanRetry(ANow: UInt64): Boolean;
    procedure RetryStream(ANow: UInt64);
    procedure ReceiveRetry(AAttempt: Byte; ANow: UInt64);
    procedure PumpWrites;
    procedure PumpReads;
    procedure PumpStream(ANow: UInt64);
    procedure LogAverage(ANow: UInt64);
  public
    constructor Create(const ACore: TP2PApplication; ANotify: TRdpNoticeHandler);
    destructor Destroy; override;
    procedure Request(const APeer: string);
    procedure Respond(const AId: TGUID; AAccept: Boolean);
    procedure ClientLaunchFailed(const AId: TGUID);
    procedure GrantChanged(const APeer: string);
    procedure Stop;
    procedure Pause(APause: Boolean);
    procedure Pump;
  end;

implementation

uses
  System.Math, System.DateUtils, Winapi.Windows, P2P.DirectChatSession, P2P.Desktop.Grants,
  P2P.Settings;

const
  RDP_HOST_PORT = 3389;
  RDP_REQUEST_TIMEOUT_MS = 30000;
  RDP_CONNECT_TIMEOUT_MS = 10000;
  RDP_CLIENT_TIMEOUT_MS = 30000;
  RDP_PING_INTERVAL_MS = 1500;
  RDP_PEER_TIMEOUT_MS = 12000;
  RDP_FINISH_TIMEOUT_MS = 15000;
  RDP_PUMP_BUDGET = 8;
  RDP_LOGIN_RETRY_MS = 120000;
  RDP_MAX_ATTEMPTS = 4;

{作用：汇总本次已活动的 TCP 尝试。使用位置：重连或结束会话前。
 实现方法：累加有效转发时长和两向字节，清除已结算的计时起点。
 写入时间：2026-12-10 23:32。}
procedure TNetelRdpService.TRdpSession.AccumulateRate(ANow: UInt64);
begin
  if RateStartedAt = 0 then
    Exit;
  Inc(RateDuration, ANow - RateStartedAt);
  Inc(RateSent, Sent);
  Inc(RateDelivered, Delivered);
  RateStartedAt := 0;
end;

{作用：清空单次 TCP 转发的状态。使用位置：已批准会话重建 TCP。
 实现方法：重置偏移和结束状态，复用入站缓冲。写入时间：2026-12-10 20:20。}
procedure TNetelRdpService.TRdpSession.ResetStream;
begin
  Received := 0;
  Delivered := 0;
  Credited := 0;
  Sent := 0;
  Acknowledged := 0;
  PeerFinish := 0;
  FinishDeadline := 0;
  PeerFinished := False;
  FinishSent := False;
  WriteFinished := False;
  Outgoing := nil;
end;

{作用：释放连接和排队字节。使用位置：停止、到期或退出 Netel。
 实现方法：关闭 TCP 端点并释放所有入站数据。写入时间：2026-12-10 19:15。}
destructor TNetelRdpService.TRdpSession.Destroy;
begin
  Endpoint.Free;
  inherited Destroy;
end;

{作用：装配 RDP 业务。使用位置：通讯所有者初始化。
 实现方法：登记专用网络接收回调和界面通知回调。写入时间：2026-12-10 19:15。}
constructor TNetelRdpService.Create(const ACore: TP2PApplication; ANotify: TRdpNoticeHandler);
begin
  inherited Create;
  FCore := ACore;
  FNotify := ANotify;
  FCore.SessionNode.RdpReceiver := Receive;
end;

{作用：停止 RDP 业务。使用位置：通讯所有者退出。
 实现方法：撤回网络回调并结束现有 TCP 连接。写入时间：2026-12-10 19:15。}
destructor TNetelRdpService.Destroy;
begin
  FCore.SessionNode.RdpReceiver := nil;
  if Assigned(FSession) then
  begin
    LogAverage(GetTickCount64);
    Send(rcClose);
  end;
  FSession.Free;
  inherited Destroy;
end;

{作用：取得已验证好友的加密连接代次。使用位置：建立和推进 RDP。
 实现方法：同时检查好友身份关系和当前会话的加密认证证明。写入时间：2026-12-10 19:15。}
function TNetelRdpService.TrustedProof(const APeer: string): UInt64;
var
  AKey: string;
begin
  if not FCore.IsVerifiedFriend(APeer) then
    Exit(0);
  Result := FCore.SessionNode.DesktopProof(APeer, AKey);
end;

{作用：查询本机明确保存的 RDP 无人值守规则。使用位置：收到请求和授权变更。
 实现方法：对照当前加密连接的公钥、好友关系及 UTC 有效期。写入时间：2026-12-10 22:13。}
function TNetelRdpService.ReadAutomaticGrant(const APeer: string;
  out AGrant: TDesktopAccessGrant; AReport: Boolean): Boolean;
var
  AKey, AReason: string;
begin
  if not FCore.IsVerifiedFriend(APeer) or (FCore.SessionNode.DesktopProof(APeer, AKey) = 0) then
    AReason := 'identity_unverified'
  else if not ReadDesktopGrant(FCore.StateStore, StringToGUID(APeer), AGrant) then
    AReason := 'no_rule'
  else if AKey <> AGrant.PublicKey then
    AReason := 'identity_changed'
  else if AGrant.Disabled then
    AReason := 'rule_disabled'
  else if not AGrant.Rdp then
    AReason := 'rdp_not_enabled'
  else if (AGrant.ExpiresUtc <> 0) and (AGrant.ExpiresUtc <= TTimeZone.Local.ToUniversalTime(Now)) then
    AReason := 'rule_expired';
  Result := AReason = '';
  if AReport then
    if Result then
      FCore.LogDesktopDiagnostic('rdp auto_grant=allowed peer=' + APeer)
    else
      FCore.LogDesktopDiagnostic('rdp auto_grant=manual reason=' + AReason + ' peer=' + APeer);
end;

{作用：处理本机对无人值守规则的调整。使用位置：保存、除名或删除规则。
 实现方法：重查依赖该规则的活动 RDP，许可仍在时同步到期时间。
 写入时间：2026-12-10 22:13。}
procedure TNetelRdpService.GrantChanged(const APeer: string);
var
  AGrant: TDesktopAccessGrant;
begin
  if not Assigned(FSession) or (FSession.AutomaticKey = '') or not SameText(APeer, FSession.Peer) then
    Exit;
  if not ReadAutomaticGrant(APeer, AGrant) or (AGrant.PublicKey <> FSession.AutomaticKey) then
    Finish('本机无人值守授权已撤销，RDP 通道已结束', True)
  else
    FSession.AutomaticExpiresUtc := AGrant.ExpiresUtc;
end;

{作用：将 RDP 状态交给宿主。使用位置：授权、启动客户端和会话结束。
 实现方法：构造指向私聊的值快照，服务本身不访问 VCL。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Notice(AKind: TRdpNoticeKind; const AText: string; APort: Word;
  const APeer: string);
var
  ANotice: TRdpNotice;
begin
  if not Assigned(FNotify) then
    Exit;
  ANotice := Default(TRdpNotice);
  ANotice.Kind := AKind;
  ANotice.Text := AText;
  ANotice.Port := APort;
  ANotice.Peer := APeer;
  if (APeer = '') and Assigned(FSession) then
  begin
    ANotice.Peer := FSession.Peer;
    ANotice.Id := FSession.Id;
  end;
  if ANotice.Peer <> '' then
    ANotice.ChatId := TDirectChatSession.SharedId(FCore.Chat.LocalId, ANotice.Peer);
  FNotify(ANotice);
end;

{作用：更新建立或传输阶段。使用位置：准备端点或收到握手响应。
 实现方法：用同一单调时钟记录本阶段截止点及收包活动。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.SetStage(AStage: TStage; ANow, ATimeout: UInt64);
begin
  FSession.Stage := AStage;
  FSession.Deadline := ANow + ATimeout;
  FSession.LastPeer := ANow;
  FSession.LastPing := ANow;
  if AStage = rsActive then
    FSession.RateStartedAt := ANow;
  FCore.LogDesktopDiagnostic(Format('rdp stage=%d peer=%s', [Ord(AStage), FSession.Peer]));
end;

{作用：提交一条当前 RDP 会话的控制消息。使用位置：握手、信用回执及结束。
 实现方法：发到 Session 0 的 RDP 控制入口并返回 Stable 准入结果。写入时间：2026-12-10 19:15。}
function TNetelRdpService.Send(AKind: TRdpCommand; AOffset: UInt64; ADetail: Byte): Boolean;
begin
  Result := FCore.SessionNode.TrySendDesktop(FSession.Peer, FSession.Proof, False,
    EncodeRdpPacket(AKind, FSession.Id, AOffset, ADetail, nil), True);
end;

{作用：拒绝无法受理的 RDP 请求。使用位置：本机暂停、占用或拒绝授权。
 实现方法：对已认证连接回复固定原因，无需分配 TCP 端点。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Reject(const APeer: string; AProof: UInt64; const AId: TGUID;
  AReason: TRdpRejectReason);
begin
  FCore.SessionNode.TrySendDesktop(APeer, AProof, False,
    EncodeRdpPacket(rcReject, AId, 0, Ord(AReason), nil), True);
end;

{作用：从好友私聊发起 Windows 登录。使用位置：RDP 菜单。
 实现方法：建立一次性待批准请求，只向当前已认证好友发送。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Request(const APeer: string);
var
  AProof: UInt64;
begin
  if Assigned(FSession) then
  begin
    Notice(rnChat, '已有 Windows 远程登录请求或连接', 0, APeer);
    Exit;
  end;
  AProof := TrustedProof(APeer);
  FSession := TRdpSession.Create;
  FSession.Peer := APeer;
  FSession.Proof := AProof;
  FSession.IsClient := True;
  if FPaused or (AProof = 0) or (CreateGUID(FSession.Id) <> 0) then
    Finish('Windows 远程登录需要在线且已验证的好友，并且本机远程访问已开启', False)
  else if Send(rcRequest, 0, RDP_FIRST_ATTEMPT) then
  begin
    FCore.LogDesktopDiagnostic(Format('rdp request_sent attempt=%d', [RDP_FIRST_ATTEMPT]));
    SetStage(rsReply, GetTickCount64, RDP_REQUEST_TIMEOUT_MS);
    Notice(rnChat, '已请求 Windows 远程登录，等待对方确认');
    Notice(rnStatus, '正在等待 RDP 授权');
  end
  else
    Finish('连接暂时无法提交 Windows 远程登录请求', False);
end;

{作用：应用本机用户对 RDP 的一次性决定。使用位置：分享端确认窗口。
 实现方法：重新核对身份、期限和请求标识，批准后才连接固定本机端口。
 写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Respond(const AId: TGUID; AAccept: Boolean);
begin
  if not Assigned(FSession) or (FSession.Stage <> rsApproval) or
    not IsEqualGUID(FSession.Id, AId) or (FSession.Deadline <= GetTickCount64) then
    Exit;
  if FPaused or (TrustedProof(FSession.Peer) <> FSession.Proof) then
  begin
    Finish('RDP 请求已失效', False);
    Exit;
  end;
  if not AAccept then
  begin
    Reject(FSession.Peer, FSession.Proof, AId, rrDeclined);
    Finish('已拒绝 Windows 远程登录请求', False);
    Exit;
  end;
  try
    FSession.Endpoint := TRdpTcpEndpoint.Create;
    FSession.Endpoint.ConnectLocal(RDP_HOST_PORT);
  except
    on AError: Exception do
    begin
      Reject(FSession.Peer, FSession.Proof, AId, rrUnavailable);
      Finish('无法初始化本机 RDP TCP 端点', False);
      Exit;
    end;
  end;
  FSession.LoginDeadline := GetTickCount64 + RDP_LOGIN_RETRY_MS;
  SetStage(rsHostConnecting, GetTickCount64, RDP_CONNECT_TIMEOUT_MS);
  Notice(rnChat, '已允许本次 Windows 远程登录，正在连接本机 RDP 服务');
  Notice(rnStatus, 'RDP 正在连接本机服务');
end;

{作用：准备观看端本机端口。使用位置：远端 Windows RDP 服务已就绪。
 实现方法：打开回环监听后通知界面启动标准 Windows 客户端。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.OpenListener(ANow: UInt64);
var
  APort: Word;
begin
  APort := NetelSettings.RdpListenPort;
  FSession.Endpoint := TRdpTcpEndpoint.Create;
  FSession.Endpoint.ListenLocal(APort);
  FCore.LogDesktopDiagnostic(Format('rdp listen configured_tcp_port=%d actual_tcp_port=%d tcp_error=%d',
    [APort, FSession.Endpoint.Port, FSession.Endpoint.LastError]));
  if FSession.Endpoint.State <> rtListening then
  begin
    Finish(Format('无法监听本机 RDP TCP 端口（配置 %d，Windows 错误 %d）',
      [APort, FSession.Endpoint.LastError]), True);
    Exit;
  end;
  FSession.LoginDeadline := ANow + RDP_LOGIN_RETRY_MS;
  SetStage(rsClientListening, ANow, RDP_CLIENT_TIMEOUT_MS);
  Notice(rnChat, 'RDP 通道已准备，Windows 将提示登录和验证远端身份');
  Notice(rnStatus, '等待 Windows 远程桌面客户端');
  Notice(rnLaunch, '', FSession.Endpoint.Port);
end;

{作用：处理系统 RDP 客户端启动失败。使用位置：主线程的启动结果回送。
 实现方法：只取消仍在等待该客户端的同一会话。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.ClientLaunchFailed(const AId: TGUID);
begin
  if Assigned(FSession) and IsEqualGUID(FSession.Id, AId) and
    (FSession.Stage = rsClientListening) then
    Finish('无法启动 Windows 远程桌面客户端', True);
end;

{作用：校验并排入一段 RDP 字节。使用位置：已认证的专用数据通道。
 实现方法：只接受连续偏移和窗口内的数据，EOF 声明也限制后续包范围。
 写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.ReceiveData(const AHeader: TRdpHeader; const APayload: TBytes);
var
  ACount: Cardinal;
  AIndex, AHead: Integer;
begin
  if not (FSession.Stage in [rsHostWaitingClient, rsActive]) then
    Exit;
  ACount := Length(APayload) - SizeOf(AHeader);
  if (AHeader.Offset <> FSession.Received) or
    (FSession.Received - FSession.Delivered + ACount > RDP_WINDOW_SIZE) or
    (FSession.PeerFinished and (FSession.Received + ACount > FSession.PeerFinish)) then
  begin
    Finish('RDP 字节流超出窗口或顺序不符', True);
    Exit;
  end;
  if Length(FSession.Incoming) = 0 then
    SetLength(FSession.Incoming, RDP_WINDOW_SIZE);
  AIndex := Integer(FSession.Received mod RDP_WINDOW_SIZE);
  AHead := Min(Integer(ACount), RDP_WINDOW_SIZE - AIndex);
  Move(APayload[SizeOf(AHeader)], FSession.Incoming[AIndex], AHead);
  if AHead < Integer(ACount) then
    Move(APayload[SizeOf(AHeader) + AHead], FSession.Incoming[0], Integer(ACount) - AHead);
  Inc(FSession.Received, ACount);
end;

{作用：分派已认证的 RDP 请求、控制和数据。使用位置：SessionManager 的 RDP 回调。
 实现方法：每条报文绑定好友、许可 ID、加密连接和有效阶段。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Receive(const APeer: string; AProof: UInt64; AData: Boolean;
  const APayload: TBytes);
var
  AHeader: TRdpHeader;
  AKind: TRdpCommand;
  ANow: UInt64;
  AGrant: TDesktopAccessGrant;
begin
  if not DecodeRdpPacket(APayload, AData, AHeader) or (AProof = 0) or
    (TrustedProof(APeer) <> AProof) then
    Exit;
  AKind := TRdpCommand(AHeader.Kind);
  ANow := GetTickCount64;
  if AKind = rcRequest then
  begin
    if FPaused then
      Reject(APeer, AProof, AHeader.Id, rrPaused)
    else if Assigned(FSession) then
      Reject(APeer, AProof, AHeader.Id, rrBusy)
    else
    begin
      FSession := TRdpSession.Create;
      FSession.Peer := APeer;
      FSession.Proof := AProof;
      FSession.Id := AHeader.Id;
      if AHeader.Detail = RDP_FIRST_ATTEMPT then
        FSession.Attempt := RDP_FIRST_ATTEMPT;
      FCore.LogDesktopDiagnostic(Format('rdp request_received remote_attempt=%d local_attempt=%d',
        [AHeader.Detail, FSession.Attempt]));
      SetStage(rsApproval, ANow, RDP_REQUEST_TIMEOUT_MS);
      Notice(rnChat, '对方请求 Windows 远程登录');
      if ReadAutomaticGrant(APeer, AGrant, True) then
      begin
        FSession.AutomaticKey := AGrant.PublicKey;
        FSession.AutomaticExpiresUtc := AGrant.ExpiresUtc;
        Notice(rnChat, '已按无人值守授权允许本次 Windows 远程登录');
        Respond(AHeader.Id, True);
      end
      else
      begin
        Notice(rnStatus, 'RDP 等待本机批准');
        Notice(rnRequest, '');
      end;
    end;
    Exit;
  end;
  if not Assigned(FSession) or not SameText(APeer, FSession.Peer) or (AProof <> FSession.Proof) or
    not IsEqualGUID(AHeader.Id, FSession.Id) then
    Exit;
  if (FSession.Stage <> rsActive) and (ANow >= FSession.Deadline) then
    Exit;
  if (AKind in [rcData, rcCredit, rcFinish, rcClientReady]) and
    (AHeader.Detail <> FSession.Attempt) then
    Exit;
  FSession.LastPeer := ANow;
  try
    case AKind of
      rcHostReady:
        if (FSession.Stage = rsReply) and (AHeader.Detail <= RDP_FIRST_ATTEMPT) then
        begin
          FSession.Attempt := AHeader.Detail;
          FCore.LogDesktopDiagnostic(Format('rdp host_ready_received attempt=%d', [FSession.Attempt]));
          OpenListener(ANow);
        end
        else if (FSession.Stage = rsRetryClient) and
          (AHeader.Detail = FSession.Attempt) and FSession.RetrySent then
          SetStage(rsClientListening, ANow, FSession.LoginDeadline - ANow);
      rcRetry:
        ReceiveRetry(AHeader.Detail, ANow);
      rcClientReady:
        if FSession.Stage = rsHostWaitingClient then
        begin
          SetStage(rsActive, ANow, 0);
          Notice(rnChat, 'RDP 转发已开始，Windows 正在处理登录');
          Notice(rnStatus, 'Windows 远程登录通道已连接');
        end;
      rcReject:
        if FSession.Stage in [rsReply, rsClientListening, rsRetryClient] then
          case AHeader.Detail of
            Ord(rrDeclined): Finish('对方拒绝了 Windows 远程登录请求', False);
            Ord(rrBusy): Finish('对方正在处理另一个 RDP 请求或连接', False);
            Ord(rrPaused): Finish('对方已暂停 Windows 远程登录', False);
          else
            Finish('对方的 RDP 服务不可用，请确认已启用 Windows 远程桌面', False);
          end;
      rcClose:
        Finish('对方已结束 Windows 远程登录通道', False);
      rcData:
        ReceiveData(AHeader, APayload);
      rcCredit:
        if FSession.Stage = rsActive then
        begin
          if (AHeader.Offset < FSession.Acknowledged) or (AHeader.Offset > FSession.Sent) then
            Finish('RDP 流量回执无效', True)
          else
            FSession.Acknowledged := AHeader.Offset;
        end;
      rcFinish:
        if FSession.Stage in [rsHostWaitingClient, rsActive] then
        begin
          if FSession.PeerFinished or (AHeader.Offset < FSession.Received) or
            (AHeader.Offset - FSession.Delivered > RDP_WINDOW_SIZE) then
            Finish('RDP 结束偏移无效', True)
          else
          begin
            FSession.PeerFinished := True;
            FSession.PeerFinish := AHeader.Offset;
            if FSession.FinishDeadline = 0 then
              FSession.FinishDeadline := ANow + RDP_FINISH_TIMEOUT_MS;
          end;
        end;
    end;
  except
    on AError: Exception do
      Finish('RDP 通道处理失败', True);
  end;
end;

{作用：推进入站数据写往本机 TCP。使用位置：活动 RDP 通道的一轮调度。
 实现方法：保留部分写入位置，只有写入成功的字节才计入回执。
 写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.PumpWrites;
var
  AIndex, ACount, AOffset, AAvailable: Integer;
begin
  for AIndex := 1 to RDP_PUMP_BUDGET do
  begin
    AAvailable := Integer(FSession.Received - FSession.Delivered);
    if AAvailable = 0 then
      Break;
    AOffset := Integer(FSession.Delivered mod RDP_WINDOW_SIZE);
    ACount := FSession.Endpoint.Write(FSession.Incoming, AOffset,
      Min(AAvailable, RDP_WINDOW_SIZE - AOffset));
    if ACount = 0 then
      Break;
    Inc(FSession.Delivered, Cardinal(ACount));
  end;
  if (FSession.Credited <> FSession.Delivered) and Send(rcCredit, FSession.Delivered, FSession.Attempt) then
    FSession.Credited := FSession.Delivered;
  if FSession.PeerFinished and not FSession.WriteFinished and
    (FSession.Delivered = FSession.PeerFinish) then
  begin
    FSession.Endpoint.FinishWrite;
    FSession.WriteFinished := True;
  end;
end;

{作用：推进本机 TCP 数据发送。使用位置：活动 RDP 通道的一轮调度。
 实现方法：按对端已确认量分配额度，Stable 拒绝时保留同一待发块。
 写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.PumpReads;
var
  AIndex, AAvailable: Integer;
begin
  for AIndex := 1 to RDP_PUMP_BUDGET do
  begin
    if Length(FSession.Outgoing) = 0 then
    begin
      AAvailable := RDP_WINDOW_SIZE - Integer(FSession.Sent - FSession.Acknowledged);
      if (AAvailable <= 0) or
        (FSession.Endpoint.Read(Min(AAvailable, RDP_CHUNK_SIZE), FSession.Outgoing) = 0) then
        Break;
    end;
    if not FCore.SessionNode.TrySendDesktop(FSession.Peer, FSession.Proof, True,
      EncodeRdpPacket(rcData, FSession.Id, FSession.Sent, FSession.Attempt, FSession.Outgoing), True) then
      Break;
    Inc(FSession.Sent, UInt64(Length(FSession.Outgoing)));
    FSession.Outgoing := nil;
  end;
  if FSession.Endpoint.ReadEnded and not FSession.FinishSent and
    (Length(FSession.Outgoing) = 0) and Send(rcFinish, FSession.Sent, FSession.Attempt) then
    FSession.FinishSent := True;
end;

{作用：检查同一次批准能否再建立 TCP。使用位置：登录期间的传输收尾。
 实现方法：检查能力协商、尝试次数和批准后的固定期限。写入时间：2026-12-10 20:20。}
function TNetelRdpService.CanRetry(ANow: UInt64): Boolean;
begin
  Result := (FSession.Attempt >= RDP_FIRST_ATTEMPT) and (FSession.Attempt < RDP_MAX_ATTEMPTS) and
    (ANow < FSession.LoginDeadline);
end;

{作用：关闭旧流并等待下一次 TCP 连接。使用位置：套接字失败或正常收尾。
 实现方法：客户端推进连接序号，被控端提醒客户端重试。写入时间：2026-12-10 20:20。}
procedure TNetelRdpService.RetryStream(ANow: UInt64);
begin
  FCore.LogDesktopDiagnostic(Format('rdp retry attempt=%d tcp_error=%d tx_bytes=%d rx_bytes=%d',
    [FSession.Attempt, FSession.Endpoint.LastError, FSession.Sent, FSession.Delivered]));
  FSession.AccumulateRate(ANow);
  FSession.ResetStream;
  FSession.RetrySent := False;
  if FSession.IsClient then
  begin
    Inc(FSession.Attempt);
    FSession.Endpoint.ResumeListening;
    SetStage(rsRetryClient, ANow, FSession.LoginDeadline - ANow);
  end
  else
  begin
    FSession.Endpoint.Close;
    SetStage(rsRetryHost, ANow, FSession.LoginDeadline - ANow);
  end;
  Notice(rnStatus, 'RDP 等待 Windows 客户端重新接入');
end;

{作用：同步下一次 TCP 连接。使用位置：收到对方的重试控制消息。
 实现方法：客户端统一分配连接序号，被控端只接受紧邻的下一序号。
 写入时间：2026-12-10 20:20。}
procedure TNetelRdpService.ReceiveRetry(AAttempt: Byte; ANow: UInt64);
begin
  if not CanRetry(ANow) then
    Exit;
  if FSession.IsClient then
  begin
    if (FSession.Stage = rsActive) and (AAttempt = FSession.Attempt) then
      RetryStream(ANow);
  end
  else if (FSession.Stage in [rsHostWaitingClient, rsActive, rsRetryHost]) and
    (AAttempt = FSession.Attempt + 1) then
  begin
    FSession.AccumulateRate(ANow);
    FSession.ResetStream;
    FSession.Attempt := AAttempt;
    FSession.Endpoint.ConnectLocal(RDP_HOST_PORT);
    SetStage(rsHostConnecting, ANow, Min(UInt64(RDP_CONNECT_TIMEOUT_MS), FSession.LoginDeadline - ANow));
  end;
end;

{作用：调度活动字节桥接。使用位置：双方 TCP 已就绪之后。
 实现方法：处理双向数据、半关闭和收尾超时。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.PumpStream(ANow: UInt64);
var
  AProgress: UInt64;
begin
  AProgress := FSession.Sent + FSession.Delivered;
  PumpWrites;
  PumpReads;
  if FSession.Endpoint.State = rtFailed then
  begin
    if CanRetry(ANow) then
      RetryStream(ANow)
    else
      Finish(Format('本机 RDP TCP 连接已中断（%d）', [FSession.Endpoint.LastError]), True);
  end
  else if FSession.FinishSent and FSession.WriteFinished and
    (FSession.Acknowledged = FSession.Sent) and (FSession.Credited = FSession.Delivered) then
  begin
    if CanRetry(ANow) then
      RetryStream(ANow)
    else
      Finish('Windows 远程登录通道已结束', False);
  end
  else if FSession.Endpoint.ReadEnded or FSession.PeerFinished then
    if (FSession.FinishDeadline = 0) or (FSession.Sent + FSession.Delivered <> AProgress) then
      FSession.FinishDeadline := ANow + RDP_FINISH_TIMEOUT_MS
    else if ANow >= FSession.FinishDeadline then
      Finish('Windows 远程登录通道收尾超时，连接已关闭', True);
end;

{作用：推进 RDP 请求和本机桥接。使用位置：Netel 通讯线程每轮。
 实现方法：重验身份、执行非阻塞 TCP 状态机并限制单次工作。
 写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Pump;
var
  ANow: UInt64;
begin
  if not Assigned(FSession) then
    Exit;
  ANow := GetTickCount64;
  if FPaused or (TrustedProof(FSession.Peer) <> FSession.Proof) then
  begin
    Finish('RDP 连接或授权已失效', False);
    Exit;
  end;
  if (FSession.AutomaticExpiresUtc <> 0) and
    (FSession.AutomaticExpiresUtc <= TTimeZone.Local.ToUniversalTime(Now)) then
  begin
    Finish('本机无人值守授权已过期，RDP 通道已结束', True);
    Exit;
  end;
  if ((FSession.Stage <> rsActive) and (ANow >= FSession.Deadline)) or
    ((FSession.Stage = rsActive) and (ANow - FSession.LastPeer >= RDP_PEER_TIMEOUT_MS)) then
  begin
    Finish('Windows 远程登录请求或连接已超时', True);
    Exit;
  end;
  try
    if FSession.Stage in [rsHostConnecting, rsClientListening] then
    begin
      FSession.Endpoint.Poll;
      if FSession.Endpoint.State = rtFailed then
      begin
        if FSession.Stage = rsHostConnecting then
        begin
          Reject(FSession.Peer, FSession.Proof, FSession.Id, rrUnavailable);
          Finish(Format('本机 RDP TCP 不可用（%d）。请确认 Windows 远程桌面已启用。',
            [FSession.Endpoint.LastError]), False);
        end
        else
          Finish('本机 RDP 客户端 TCP 连接失败', True);
        Exit;
      end;
    end;
    case FSession.Stage of
      rsHostConnecting:
        if (FSession.Endpoint.State = rtConnected) and Send(rcHostReady, 0, FSession.Attempt) then
        begin
          FCore.LogDesktopDiagnostic(Format('rdp host_ready_sent attempt=%d', [FSession.Attempt]));
          if FSession.Attempt > RDP_FIRST_ATTEMPT then
            SetStage(rsHostWaitingClient, ANow, FSession.LoginDeadline - ANow)
          else
            SetStage(rsHostWaitingClient, ANow, RDP_CLIENT_TIMEOUT_MS);
        end;
      rsClientListening:
        if (FSession.Endpoint.State = rtConnected) and Send(rcClientReady, 0, FSession.Attempt) then
        begin
          SetStage(rsActive, ANow, 0);
          Notice(rnStatus, 'Windows 远程登录通道已连接');
        end;
      rsRetryClient, rsRetryHost:
        if not FSession.RetrySent then
          FSession.RetrySent := Send(rcRetry, 0, FSession.Attempt);
      rsActive:
        begin
          if (ANow - FSession.LastPing >= RDP_PING_INTERVAL_MS) and Send(rcPing) then
            FSession.LastPing := ANow;
          PumpStream(ANow);
        end;
    end;
  except
    on AError: Exception do
      Finish('无法推进 Windows 远程登录通道', True);
  end;
end;

{作用：记录 RDP 会话的实际平均传输速率。使用位置：关闭通道或正常退出。
 实现方法：合并实际活动的 TCP 尝试，按总字节和总毫秒分别计算两向 kb/s。
 写入时间：2026-12-10 23:32。}
procedure TNetelRdpService.LogAverage(ANow: UInt64);
var
  ASide: string;
begin
  FSession.AccumulateRate(ANow);
  if FSession.RateDuration = 0 then
    Exit;
  if FSession.IsClient then
    ASide := 'client'
  else
    ASide := 'host';
  FCore.LogDesktopDiagnostic(Format(
    'rdp average side=%s peer=%s duration_ms=%d tx_bytes=%d rx_bytes=%d tx_kbps=%d rx_kbps=%d',
    [ASide, FSession.Peer, FSession.RateDuration, FSession.RateSent, FSession.RateDelivered,
     FSession.RateSent * 8 div FSession.RateDuration,
     FSession.RateDelivered * 8 div FSession.RateDuration]));
end;

{作用：结束本次 RDP 通道及本地状态。使用位置：TCP 关闭、权限变化和显式停止。
 实现方法：通知对应私聊，释放本地端点并清空状态条。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Finish(const AText: string; AContactPeer: Boolean);
begin
  if not Assigned(FSession) then
    Exit;
  if AContactPeer then
    Send(rcClose);
  LogAverage(GetTickCount64);
  FCore.LogDesktopDiagnostic(Format('rdp closed stage=%d peer=%s tx_bytes=%d rx_bytes=%d attempt=%d',
    [Ord(FSession.Stage), FSession.Peer, FSession.Sent, FSession.Delivered, FSession.Attempt]));
  Notice(rnChat, AText);
  FreeAndNil(FSession);
  Notice(rnStatus, '');
end;

{作用：主动结束当前 RDP 请求或连接。使用位置：本机菜单。
 实现方法：走现有取消与清理路径。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Stop;
begin
  Finish('已结束 Windows 远程登录通道', True);
end;

{作用：暂停或恢复本机 RDP 访问。使用位置：远程访问暂停入口。
 实现方法：暂停时清理当前会话，恢复后可以重新申请。写入时间：2026-12-10 19:15。}
procedure TNetelRdpService.Pause(APause: Boolean);
begin
  FPaused := APause;
  if APause then
    Finish('本机远程访问已暂停，RDP 通道已结束', True);
end;

end.
