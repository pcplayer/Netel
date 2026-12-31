unit P2P.PeerConnect;

interface

uses
  System.SysUtils, P2P.Comm.Intf, P2P.StableTransport, P2P.Discovery;

type
  TConnectStage = (cpIdle, cpSelect, cpWaitSource, cpQuery, cpWaitLan, cpWaitWan,
    cpWaitRelay, cpRetry, cpOnline, cpStopped);
  TConnectAction = (caWait, caContinue, caLan, caWan, caRelay, caPunch, caQuery, caExpired);
  TDirectoryTicket = record
    PeerId: TGUID;
    Round, Serial: UInt64;
    Recovery: Boolean;
  end;
  TDirectoryNeeded = procedure(const ATicket: TDirectoryTicket) of object;

  // 实例及所有字段仅由通讯 Worker 持有，异步线程只能交付带编号的结果。
  TPendingPaths = array[TStablePeerPath] of TPunchRequest;
  TPeerConnectMachine = class
  private
    FStage: TConnectStage;
    FPrimary: TStablePeerPath;
    FQueued, FQuerying, FExhausted, FWanted, FRecovery, FLanTried: Boolean;
    FRetryCount: Integer;
    FRetryAt, FSerial, FQueryUntil, FActiveUntil, FLanUntil: UInt64;
    FLookup: TDiscoveryLookup;
    FActivePath: TStablePeerPath;
    FFailed: TPeerEndpoint;
    function StepIdle: TConnectAction;
    function StepSelect(ANow: UInt64): TConnectAction;
    function StepWaitSource(ANow: UInt64): TConnectAction;
    function StepQuery(ANow: UInt64): TConnectAction;
    function StepLan(ANow: UInt64): TConnectAction;
    function StepWan(ANow: UInt64): TConnectAction;
    function StepRelay(ANow: UInt64): TConnectAction;
    function StepRetry(ANow: UInt64): TConnectAction;
    function StepOnline(ANow: UInt64): TConnectAction;
    function StepStopped: TConnectAction;
    procedure Transition(AStage: TConnectStage);
    procedure RenewRound;
    procedure WaitUntil(ATick: UInt64);
  public
    PeerId: TGUID;
    Round, NextWake: UInt64;
    Lan: TPeerEndpoint;
    Wan: TPunchRequest;
    Pending: TPendingPaths;
    Active: TPathAttempt;
    constructor Create(const APeerId: TGUID);
    procedure SelectPath(APath: TStablePeerPath; ALost: Boolean);
    procedure SwitchRoute(APath: TStablePeerPath);
    procedure Stop;
    procedure Demand(ARecovery: Boolean);
    procedure SourceAvailable;
    procedure Offer(APath: TStablePeerPath; const ARequest: TPunchRequest);
    function Take(APath: TStablePeerPath): TPunchRequest;
    procedure StartLan(ANow: UInt64);
    procedure Started(APath: TStablePeerPath; const AAttempt: TPathAttempt;
      const ARequest: TPunchRequest; ANow: UInt64);
    procedure Finish(ANow: UInt64; ACanRelay: Boolean);
    procedure Retry(ANow: UInt64);
    function Ticket: TDirectoryTicket;
    function Acquire(const ATicket: TDirectoryTicket; ANow: UInt64;
      out ALookup: TDiscoveryLookup): Boolean;
    function Accepts(const ATicket: TDirectoryTicket): Boolean;
    procedure Complete(const ATicket: TDirectoryTicket; const ALookup: TDiscoveryLookup;
      AExhausted: Boolean);
    function Step(ANow: UInt64): TConnectAction;
    property Stage: TConnectStage read FStage;
    property ActivePath: TStablePeerPath read FActivePath;
    property Primary: TStablePeerPath read FPrimary;
    property RetryAt: UInt64 read FRetryAt;
    property Failed: TPeerEndpoint read FFailed;
  end;

implementation

uses
  P2P.Relay.Protocol;

const
  FIRST_LAN_MS = 4000;
  HANDSHAKE_WATCHDOG_MS = 4500;
  DIRECTORY_ROUND_MS = 30000;
  SOURCE_RECHECK_MS = 1000;
  MAX_RETRY_SHIFT = 3;

{作用：初始化单个目标。使用位置：收到首个有效需求或路径事件。
 实现方法：使用设备标识，初始没有连接需求。写入时间：2026-12-31 20:10。}
constructor TPeerConnectMachine.Create(const APeerId: TGUID);
begin
  inherited Create;
  PeerId := APeerId;
end;

{作用：统一提交主阶段。使用位置：每次状态决策。
 实现方法：终止后禁止重新激活。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Transition(AStage: TConnectStage);
begin
  if FStage <> cpStopped then
    FStage := AStage;
end;

{作用：清除原轮次的操作凭据。使用位置：换路及重试。
 实现方法：保留历史端点，废弃在途查询和已试来源。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.RenewRound;
begin
  Inc(Round);
  FLookup := Default(TDiscoveryLookup);
  FQueued := False;
  FQuerying := False;
  FExhausted := False;
  FRetryAt := 0;
  FQueryUntil := 0;
  FFailed := Default(TPeerEndpoint);
  FLanUntil := 0;
  Active := Default(TPathAttempt);
  FActivePath := sppNone;
  FActiveUntil := 0;
end;

{作用：提交已经验证的主路径。使用位置：Stable 选主及同代出口切换。
 实现方法：推进轮次，只在无备用的路径丢失时保持优先恢复。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.SelectPath(APath: TStablePeerPath; ALost: Boolean);
begin
  if (FStage = cpStopped) or ((APath = sppNone) and not ALost) then
    Exit;
  RenewRound;
  FPrimary := APath;
  Pending[sppRelay] := Default(TPunchRequest);
  Pending[sppPunched] := Default(TPunchRequest);
  FWanted := ALost;
  FRecovery := ALost;
  FLanTried := True;
  if APath = sppNone then
    Transition(cpSelect)
  else
  begin
    FRetryCount := 0;
    Transition(cpOnline);
  end;
end;

{作用：原地切换转发和打洞出口。使用位置：直收验证成功或租期届满。
 实现方法：同一连接只更新主路径和轮次，保留独立的后台 WAN 验证。写入时间：2026-12-31 20:40。}
procedure TPeerConnectMachine.SwitchRoute(APath: TStablePeerPath);
begin
  if (FStage <> cpOnline) or not (FPrimary in [sppRelay, sppPunched]) or
    not (APath in [sppRelay, sppPunched]) or (APath = FPrimary) then
    Exit;
  Inc(Round);
  FPrimary := APath;
  Pending[sppPunched] := Default(TPunchRequest);
end;

{作用：关闭任务。使用位置：通信栈退出。
 实现方法：拒绝旧票据并归还待发候选。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Stop;
begin
  RenewRound;
  FWanted := False;
  Pending := Default(TPendingPaths);
  Transition(cpStopped);
end;

{作用：合并自动连接需求。使用位置：启动、离线复查和丢失恢复。
 实现方法：周期性通知不能重置正在等待的期限。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Demand(ARecovery: Boolean);
begin
  if (FStage = cpStopped) or (FPrimary <> sppNone) then
    Exit;
  FWanted := True;
  FRecovery := FRecovery or ARecovery;
  if FStage = cpIdle then
    Transition(cpSelect);
end;

{作用：在新目录就绪时提前唤醒。使用位置：引导连接切换。
 实现方法：恢复并行查证，不改变已有握手的期限。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.SourceAvailable;
begin
  if not FWanted then
    Exit;
  if FStage in [cpWaitWan, cpWaitLan] then
    FExhausted := False
  else if FStage = cpRetry then
  begin
    RenewRound;
    Transition(cpSelect);
  end;
end;

{作用：合并候选及同一地址的目录证据。使用位置：Worker 收到新地址。
 实现方法：相同直连不延长握手，已失败地址有映射时直接转发。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Offer(APath: TStablePeerPath; const ARequest: TPunchRequest);
begin
  if FStage = cpStopped then
    Exit;
  if (APath = sppWan) and (FPrimary = sppNone) then
  begin
    if (FActivePath = sppWan) and SameRelayEndpoint(Active.Endpoint, ARequest.Candidate) then
    begin
      if ARequest.Server.Port <> 0 then
        Wan := ARequest;
      Exit;
    end;
    if SameRelayEndpoint(FFailed, ARequest.Candidate) then
    begin
      if ARequest.Server.Port = 0 then
        Exit;
      APath := sppRelay;
    end;
    if (APath = sppWan) and (ARequest.Server.Port = 0) and
      (Pending[sppWan].Server.Port <> 0) then
      Exit;
  end;
  if (FStage = cpRetry) and (((APath = sppLan) and not SameRelayEndpoint(Lan, ARequest.Candidate)) or
    ((APath = sppWan) and not SameRelayEndpoint(Wan.Candidate, ARequest.Candidate))) then
    SourceAvailable;
  Pending[APath] := ARequest;
  Pending[APath].Round := Round;
  if FStage = cpIdle then
    Transition(cpSelect);
end;

{作用：移交本轮唯一的待执行候选。使用位置：状态机分派执行器。
 实现方法：从 Worker 私有记录取出完整值。写入时间：2026-12-31 20:10。}
function TPeerConnectMachine.Take(APath: TStablePeerPath): TPunchRequest;
begin
  Result := Pending[APath];
  Pending[APath] := Default(TPunchRequest);
end;

{作用：限定首轮局域网窗口。使用位置：LAN 提交验证。
 实现方法：同一任务不因重复地址或多网卡交替重新计时。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.StartLan(ANow: UInt64);
begin
  if not FLanTried and (FPrimary = sppNone) and (FActivePath = sppNone) then
  begin
    FLanTried := True;
    FLanUntil := ANow + FIRST_LAN_MS;
    Transition(cpWaitLan);
  end;
end;

{作用：认领已受理的握手。使用位置：直连、转发或对方先发 HELLO。
 实现方法：保存独立标识和兜底期限，主路径在线时继续后台升级。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Started(APath: TStablePeerPath; const AAttempt: TPathAttempt;
  const ARequest: TPunchRequest; ANow: UInt64);
begin
  if (Active.Id <> AAttempt.Id) or (Active.Id = 0) then
    FActiveUntil := ANow + HANDSHAKE_WATCHDOG_MS;
  Active := AAttempt;
  FActivePath := APath;
  Wan := ARequest;
  Wan.Round := Round;
  if FPrimary <> sppNone then
    Exit;
  if APath = sppRelay then
    Transition(cpWaitRelay)
  else
    Transition(cpWaitWan);
end;

{作用：结算当前尝试。使用位置：匹配失败、拒绝和到期。
 实现方法：转发优先于新查询，未持有有效观察时选择其他来源。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Finish(ANow: UInt64; ACanRelay: Boolean);
var
  APath: TStablePeerPath;
begin
  APath := FActivePath;
  FActivePath := sppNone;
  Active := Default(TPathAttempt);
  FActiveUntil := 0;
  if FPrimary <> sppNone then
    Exit;
  Transition(cpSelect);
  FFailed := Wan.Candidate;
  if (APath = sppWan) and ACanRelay and (Wan.Server.Port <> 0) and
    ((Wan.ServerGeneration = 0) or (ANow < Wan.MappingUntil)) then
    Offer(sppRelay, Wan)
  else if (APath = sppWan) and not ACanRelay then
    FExhausted := False;
end;

{作用：为本 Peer 保留下一轮恢复。使用位置：来源耗尽或执行异常。
 实现方法：按 1、2、4、8 秒退避，每轮只登记一次。写入时间：2026-12-31 20:10。}
procedure TPeerConnectMachine.Retry(ANow: UInt64);
begin
  if (FPrimary <> sppNone) or not FWanted or (FStage in [cpStopped, cpRetry]) then
    Exit;
  FRetryAt := ANow + UInt64(SOURCE_RECHECK_MS shl FRetryCount);
  if FRetryCount < MAX_RETRY_SHIFT then
    Inc(FRetryCount);
  Transition(cpRetry);
end;

{作用：生成一次查询的排队票据。使用位置：状态机请求共享 RPC 槽。
 实现方法：按 GUID、轮次和请求序号去重。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.Ticket: TDirectoryTicket;
begin
  Inc(FSerial);
  Result.PeerId := PeerId;
  Result.Round := Round;
  Result.Serial := FSerial;
  Result.Recovery := FRecovery;
  FQueued := True;
end;

{作用：校验排队及回传的请求。使用位置：Worker 获取执行槽和回收结果。
 实现方法：过期或已在线任务不接受原查询。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.Accepts(const ATicket: TDirectoryTicket): Boolean;
begin
  Result := (FStage <> cpStopped) and (ATicket.Round = Round) and
    (ATicket.Serial = FSerial) and IsEqualGUID(ATicket.PeerId, PeerId) and
    (FQueued or FQuerying);
end;

{作用：取得本目标的选源进度。使用位置：共享查询槽开始执行时。
 实现方法：首次可执行时才初始化来源预算。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.Acquire(const ATicket: TDirectoryTicket; ANow: UInt64;
  out ALookup: TDiscoveryLookup): Boolean;
begin
  Result := FQueued and Accepts(ATicket);
  if not Result then
    Exit;
  FQueued := False;
  FQuerying := True;
  if not FLookup.HasTriedSource then
    FLookup.BeginRound(ANow, DIRECTORY_ROUND_MS);
  ALookup := FLookup;
  FQueryUntil := ANow + DIRECTORY_ROUND_MS;
  if (FActivePath = sppNone) and (FStage <> cpWaitLan) then
    Transition(cpQuery);
end;

{作用：归还 RPC 槽。使用位置：成功、拒绝、无来源和调用异常。
 实现方法：保留已试游标，由本目标下一次 Step 决定是否继续。写入时间：2026-12-31 20:11。}
procedure TPeerConnectMachine.Complete(const ATicket: TDirectoryTicket;
  const ALookup: TDiscoveryLookup; AExhausted: Boolean);
begin
  if not Accepts(ATicket) then
    Exit;
  FLookup := ALookup;
  FQuerying := False;
  FQueued := False;
  FExhausted := AExhausted;
  if FStage in [cpWaitSource, cpQuery] then
    Transition(cpSelect);
end;

{作用：合并等待期限。使用位置：各等待阶段。
 实现方法：始终保留最早的有效期限。写入时间：2026-12-31 20:11。}
procedure TPeerConnectMachine.WaitUntil(ATick: UInt64);
begin
  if (ATick <> 0) and ((NextWake = 0) or (ATick < NextWake)) then
    NextWake := ATick;
end;

{作用：按阶段分派独立函数。使用位置：Worker 就绪队列。
 实现方法：同一轮只返回一个动作，宿主执行后继续推进。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.Step(ANow: UInt64): TConnectAction;
begin
  NextWake := 0;
  if FQuerying then
  begin
    if ANow >= FQueryUntil then
    begin
      FQuerying := False;
      FExhausted := True;
    end
    else
      WaitUntil(FQueryUntil);
  end;
  if (FStage <> cpStopped) and (Pending[sppLan].Candidate.Port <> 0) then
    Exit(caLan);
  case FStage of
    cpIdle: Result := StepIdle;
    cpSelect: Result := StepSelect(ANow);
    cpWaitSource: Result := StepWaitSource(ANow);
    cpQuery: Result := StepQuery(ANow);
    cpWaitLan: Result := StepLan(ANow);
    cpWaitWan: Result := StepWan(ANow);
    cpWaitRelay: Result := StepRelay(ANow);
    cpRetry: Result := StepRetry(ANow);
    cpOnline: Result := StepOnline(ANow);
  else
    Result := StepStopped;
  end;
end;

{作用：保持空闲。使用位置：无需求目标。
 实现方法：新候选或显式发现需求负责唤醒。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepIdle: TConnectAction;
begin
  Result := caWait;
end;

{作用：决定缺少主路径时的下一步。使用位置：新任务及每次结算后。
 实现方法：先消化可用候选，缺少证据则申请查询，来源耗尽后定时重试。
 写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepSelect(ANow: UInt64): TConnectAction;
begin
  if Pending[sppRelay].Candidate.Port <> 0 then
    Exit(caRelay);
  if Pending[sppWan].Candidate.Port <> 0 then
    Exit(caWan);
  if not FWanted then
  begin
    Transition(cpIdle);
    Exit(caWait);
  end;
  if FQuerying then
    Transition(cpQuery)
  else if FExhausted then
    Retry(ANow)
  else
    Transition(cpWaitSource);
  Result := caContinue;
end;

{作用：请求或等待目录槽位。使用位置：无映射的待连目标。
 实现方法：只发一张有效票据，等待时不占执行槽。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepWaitSource(ANow: UInt64): TConnectAction;
begin
  if (Pending[sppWan].Candidate.Port <> 0) or (Pending[sppRelay].Candidate.Port <> 0) then
    Exit(StepSelect(ANow));
  if not FQueued then
    Exit(caQuery);
  WaitUntil(ANow + SOURCE_RECHECK_MS);
  Result := caWait;
end;

{作用：等待查询结果。使用位置：自动目录请求在途。
 实现方法：允许并行处理直接到达的候选。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepQuery(ANow: UInt64): TConnectAction;
begin
  if not FQuerying or (Pending[sppWan].Candidate.Port <> 0) or
    (Pending[sppRelay].Candidate.Port <> 0) then
    Exit(StepSelect(ANow));
  Result := caWait;
end;

{作用：限时等待首次 LAN。使用位置：初次验证。
 实现方法：有目录需求时允许先行查证。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepLan(ANow: UInt64): TConnectAction;
begin
  if ANow >= FLanUntil then
  begin
    Transition(cpSelect);
    Exit(caContinue);
  end;
  if FWanted and not (FQuerying or FQueued or FExhausted) and
    (Pending[sppWan].Server.Port = 0) then
    Exit(caQuery);
  WaitUntil(FLanUntil);
  Result := caWait;
end;

{作用：推进直连握手。使用位置：普通 WAN 验证期间。
 实现方法：缓存验证与查询并行，有新端点时交由策略替换。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepWan(ANow: UInt64): TConnectAction;
begin
  if Pending[sppRelay].Candidate.Port <> 0 then
    Exit(caRelay);
  if Pending[sppWan].Candidate.Port <> 0 then
    Exit(caWan);
  if FWanted and (Wan.Server.Port = 0) and not (FQuerying or FQueued or FExhausted) then
    Exit(caQuery);
  Result := StepRelay(ANow);
end;

{作用：等待当前握手。使用位置：直连或转发。
 实现方法：正常由 Stable 结果唤醒，未收到结果时独立核验。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepRelay(ANow: UInt64): TConnectAction;
begin
  if ANow >= FActiveUntil then
    Exit(caExpired);
  WaitUntil(FActiveUntil);
  Result := caWait;
end;

{作用：重开选源轮次。使用位置：无路径重试期限到达。
 实现方法：保留恢复优先级，清除旧查询和失效映射。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepRetry(ANow: UInt64): TConnectAction;
begin
  if ANow >= FRetryAt then
  begin
    RenewRound;
    Transition(cpSelect);
    Exit(caContinue);
  end;
  WaitUntil(FRetryAt);
  Result := caWait;
end;

{作用：选择后台升级任务。使用位置：已选路径继续承载业务时。
 实现方法：候选失败只结算后台尝试，不触发离线。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepOnline(ANow: UInt64): TConnectAction;
begin
  if Pending[sppWan].Candidate.Port <> 0 then
    Exit(caWan);
  if Pending[sppPunched].Candidate.Port <> 0 then
    Exit(caPunch);
  if Active.Id <> 0 then
    Exit(StepRelay(ANow));
  Result := caWait;
end;

{作用：停止调度。使用位置：任务退出后。
 实现方法：不再提交任何动作。写入时间：2026-12-31 20:11。}
function TPeerConnectMachine.StepStopped: TConnectAction;
begin
  Result := caWait;
end;

end.
