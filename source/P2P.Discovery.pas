unit P2P.Discovery;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Comm.Intf, P2P.HolePunch, P2P.Peer.Intf;

type
  TPunchRequest = record
    Server, Source, Candidate, Verified: TPeerEndpoint;
    Alternates: TArray<TPeerEndpoint>;
    PeerId: TGUID;
    Generation, Round, NextCheck, DirectUntil, VerificationUntil, VerifiedAt: UInt64;
    Initial, LookupOnFailure: Boolean;
  end;

  TDiscoveryLookup = record
  private
    FTried: TArray<string>;
    FDeadline, FRetryAt: UInt64;
  public
    procedure BeginRound(ANow, ABudget: UInt64);
    function TakeNext(const ASourceId: string): Boolean;
    procedure WaitForCandidate(ANow, ADelay: UInt64);
    function InBackoff(ANow: UInt64): Boolean;
    function CanSelect(ANow: UInt64): Boolean;
    function HasTriedSource: Boolean;
  end;

  TDiscoveryPathKind = (dpkMissing, dpkExpired, dpkConnecting, dpkReady);
  TDiscoveryPath = record
    Kind: TDiscoveryPathKind;
    Generation, CheckDelay: UInt64;
    VerifiedSource: Boolean;
  end;

  TDiscoveryPathReader = function(const ARequest: TPunchRequest): TDiscoveryPath of object;
  TDiscoveryPathVerified = function(const ARequest: TPunchRequest;
    AGeneration: UInt64): Boolean of object;
  TDiscoveryPathExpired = procedure(const ARequest: TPunchRequest) of object;
  TDiscoveryRelayRefresh = procedure(const ARequest: TPunchRequest) of object;

  TPeerDiscovery = class
  private type
    TObservation = record
      Server, Target: TPeerEndpoint;
      AtTick: UInt64;
      BootId: string;
    end;
    TCandidateHint = record
      Endpoint: TPeerEndpoint;
      UntilTick: UInt64;
    end;
  private
    // 仅由通讯 Worker 访问。路径和代次以值快照从组装层取得。
    FChecks: TDictionary<TGUID, TPunchRequest>;
    FObservations: TDictionary<TGUID, TArray<TObservation>>;
    FHints: TDictionary<TGUID, TCandidateHint>;
    FNextCheckSweep: UInt64;
    FPunch: THolePunch;
    FReadPath: TDiscoveryPathReader;
    FOnVerified: TDiscoveryPathVerified;
    FOnExpired: TDiscoveryPathExpired;
    FOnRelayRefresh: TDiscoveryRelayRefresh;
    FOnInitialResult: TDiscoveryRelayRefresh;
    function PreferredEndpoint(const APeerId: TGUID; ANow: UInt64): TPeerEndpoint;
    procedure PublishVerified(var ARequest: TPunchRequest; const APath: TDiscoveryPath;
      ANow: UInt64);
    procedure PunchCompleted(const APeerId: TGUID; const AServer, ASource, ACandidate,
      AVerified: TPeerEndpoint; AGeneration: UInt64);
    function FindDirectInvite(const APeerId: TGUID; const AActual: TPeerEndpoint;
      out AServer, ASource, ACandidate: TPeerEndpoint; out AGeneration: UInt64): Boolean;
  public
    constructor Create(const ALocalId: TGUID; const ALocalPeer: IPeer;
      const AReadPath: TDiscoveryPathReader; const AOnVerified: TDiscoveryPathVerified;
      const AOnExpired: TDiscoveryPathExpired);
    destructor Destroy; override;
    procedure BeginRelayCheck(const ARequest: TPunchRequest; ANow: UInt64;
      AImmediate: Boolean = True);
    procedure BeginInitialCheck(const ARequest: TPunchRequest; ANow: UInt64);
    procedure CancelPeer(const APeerId: TGUID);
    procedure OfferObservedEndpoint(const APeerId: TGUID; const AEndpoint: TPeerEndpoint;
      ANow, AValidFor: UInt64);
    function ReadVerifiedEndpoint(const APeerId: TGUID; out AEndpoint: TPeerEndpoint;
      out AVerifiedAt: UInt64): Boolean;
    procedure Pump(ANow: UInt64);
    function PredictEndpoints(const ARequest: TPunchRequest; const ABootId: string;
      AAgeMs: Integer): TArray<TPeerEndpoint>;
    property HolePunch: THolePunch read FPunch;
    property OnRelayRefresh: TDiscoveryRelayRefresh write FOnRelayRefresh;
    property OnInitialResult: TDiscoveryRelayRefresh write FOnInitialResult;
  end;

implementation

uses
  Winapi.Windows, System.Math;

const
  PUNCH_SWEEP_MS = 250;
  PUNCH_RETRY_MS = 15000;
  PUNCH_DIRECT_LEASE_MS = 10000;
  PUNCH_PENDING_READY_MS = 4000;
  PORT_OBSERVATION_MS = 30000;
  MAX_PORT_STEP = 4;
  PREDICTED_PORT_COUNT = 2;
  MAX_OBSERVED_ALTERNATES = 2;

{作用：比较两个 UDP 端点。使用位置：候选去重和探测验证。
 实现方法：比较 IPv4 地址及端口。写入时间：2026-12-13 00:20。}
function SameEndpoint(const AFirst, ASecond: TPeerEndpoint): Boolean;
begin
  Result := (AFirst.Port = ASecond.Port) and (AFirst.IP = ASecond.IP);
end;

{作用：初始化本轮候选查询预算。使用位置：自动查询开始。
 实现方法：清理策略进度及等待期限。写入时间：2026-12-13 00:20。}
procedure TDiscoveryLookup.BeginRound(ANow, ABudget: UInt64);
begin
  FTried := nil;
  FDeadline := ANow + ABudget;
  FRetryAt := 0;
end;

{作用：认领本轮尚未尝试的候选来源。使用位置：候选提供方选择。
 实现方法：按来源标识去重并推进进度。写入时间：2026-12-13 00:20。}
function TDiscoveryLookup.TakeNext(const ASourceId: string): Boolean;
var
  AId: string;
begin
  for AId in FTried do
    if SameText(AId, ASourceId) then
      Exit(False);
  FTried := FTried + [ASourceId];
  Result := True;
end;

{作用：为候选验证预留时间。使用位置：目录返回可用端点后。
 实现方法：记录下一次选源时刻。写入时间：2026-12-13 00:20。}
procedure TDiscoveryLookup.WaitForCandidate(ANow, ADelay: UInt64);
begin
  FRetryAt := ANow + ADelay;
end;

{作用：判断是否还在等待候选验证。使用位置：Worker 查询调度。
 实现方法：比较当前时刻和候选验证期限。写入时间：2026-12-13 00:20。}
function TDiscoveryLookup.InBackoff(ANow: UInt64): Boolean;
begin
  Result := ANow < FRetryAt;
end;

{作用：判断本轮是否仍可选择来源。使用位置：Worker 查询调度。
 实现方法：检查整轮预算。写入时间：2026-12-13 00:20。}
function TDiscoveryLookup.CanSelect(ANow: UInt64): Boolean;
begin
  Result := ANow < FDeadline;
end;

{作用：判断本轮是否已经发过查询。使用位置：目录就绪等待。
 实现方法：读取尝试记录。写入时间：2026-12-13 00:20。}
function TDiscoveryLookup.HasTriedSource: Boolean;
begin
  Result := Length(FTried) > 0;
end;

{作用：创建独立寻址和探测模块。使用位置：通讯栈组装。
 实现方法：保存值接口与打洞回调。写入时间：2026-12-13 00:20。}
constructor TPeerDiscovery.Create(const ALocalId: TGUID; const ALocalPeer: IPeer;
  const AReadPath: TDiscoveryPathReader; const AOnVerified: TDiscoveryPathVerified;
  const AOnExpired: TDiscoveryPathExpired);
begin
  inherited Create;
  FReadPath := AReadPath;
  FOnVerified := AOnVerified;
  FOnExpired := AOnExpired;
  FChecks := TDictionary<TGUID, TPunchRequest>.Create;
  FObservations := TDictionary<TGUID, TArray<TObservation>>.Create;
  FHints := TDictionary<TGUID, TCandidateHint>.Create;
  FPunch := THolePunch.Create(ALocalId, ALocalPeer);
  FPunch.OnCompleted := PunchCompleted;
  FPunch.OnDirectInvite := FindDirectInvite;
end;

{作用：释放探测任务。使用位置：通讯停止后。
 实现方法：释放模块拥有的事务和候选。写入时间：2026-12-13 00:20。}
destructor TPeerDiscovery.Destroy;
begin
  FPunch.Free;
  FHints.Free;
  FObservations.Free;
  FChecks.Free;
  inherited Destroy;
end;

{作用：在首次转发前验证打洞路径。使用位置：公网握手超时后。
 实现方法：沿用非 Stable 握手流程，将结果交给栈安排直发或转发。
 写入时间：2026-12-18 22:49。}
procedure TPeerDiscovery.BeginInitialCheck(const ARequest: TPunchRequest; ANow: UInt64);
var
  ACheck: TPunchRequest;
begin
  if FChecks.ContainsKey(ARequest.PeerId) then
    Exit;
  ACheck := ARequest;
  ACheck.Initial := True;
  if FPunch.StartFlow(ACheck.PeerId, ACheck.Server, ACheck.Source, ACheck.Candidate,
    Default(TPeerEndpoint), ACheck.Alternates, ANow, 0, PreferredEndpoint(ACheck.PeerId, ANow)) then
    FChecks.Add(ACheck.PeerId, ACheck)
  else if Assigned(FOnInitialResult) then
    FOnInitialResult(ACheck);
end;

{作用：结束指定 Peer 的寻址探测。使用位置：已验证直连成为主路径。
 实现方法：移除该目标续跑状态和事务。写入时间：2026-12-18 22:49。}
procedure TPeerDiscovery.CancelPeer(const APeerId: TGUID);
begin
  FPunch.CancelPeer(APeerId);
  FChecks.Remove(APeerId);
  FHints.Remove(APeerId);
end;

{作用：在中继建连期间启动独立打洞。使用位置：直接握手超时后。
 实现方法：按目标 GUID 保存本轮地址，由非 Stable Session 0 发探测。
 写入时间：2026-12-13 00:20。}
procedure TPeerDiscovery.BeginRelayCheck(const ARequest: TPunchRequest; ANow: UInt64;
  AImmediate: Boolean);
var
  ACheck: TPunchRequest;
begin
  if FChecks.TryGetValue(ARequest.PeerId, ACheck) and
    SameEndpoint(ACheck.Server, ARequest.Server) and SameEndpoint(ACheck.Candidate, ARequest.Candidate) and
    ((ARequest.Generation = 0) or (ACheck.Generation = ARequest.Generation) or
     (ACheck.Generation = 0)) then
  begin
    if (ACheck.Generation = 0) and (ARequest.Generation <> 0) then
    begin
      ACheck.Generation := ARequest.Generation;
      FChecks[ARequest.PeerId] := ACheck;
    end;
    Exit;
  end;
  ACheck := ARequest;
  ACheck.NextCheck := ANow + PUNCH_RETRY_MS;
  FChecks.AddOrSetValue(ACheck.PeerId, ACheck);
  if AImmediate then
    FPunch.StartFlow(ACheck.PeerId, ACheck.Server, ACheck.Source, ACheck.Candidate,
      Default(TPeerEndpoint), ACheck.Alternates, ANow, ACheck.Generation,
      PreferredEndpoint(ACheck.PeerId, ANow));
end;

{作用：加入 LAN 邻居提供的近期实测候选。使用位置：应用回交 R10 结果。
 实现方法：按目标登记有期端点，在下一轮优先试探。写入时间：2026-12-13 00:20。}
procedure TPeerDiscovery.OfferObservedEndpoint(const APeerId: TGUID; const AEndpoint: TPeerEndpoint;
  ANow, AValidFor: UInt64);
var
  AHint: TCandidateHint;
  ARequest: TPunchRequest;
begin
  AHint.Endpoint := AEndpoint;
  AHint.UntilTick := ANow + AValidFor;
  FHints.AddOrSetValue(APeerId, AHint);
  if FChecks.TryGetValue(APeerId, ARequest) and (ARequest.DirectUntil = 0) then
  begin
    ARequest.NextCheck := ANow;
    FChecks[APeerId] := ARequest;
  end;
end;

{作用：读取下一次试探优先端点。使用位置：启动目标探测。
 实现方法：过期时回收，只使用仍有效的 LAN 观察。写入时间：2026-12-13 00:20。}
function TPeerDiscovery.PreferredEndpoint(const APeerId: TGUID; ANow: UInt64): TPeerEndpoint;
var
  AHint: TCandidateHint;
begin
  Result := Default(TPeerEndpoint);
  if not FHints.TryGetValue(APeerId, AHint) then
    Exit;
  if ANow < AHint.UntilTick then
    Result := AHint.Endpoint
  else
    FHints.Remove(APeerId);
end;

{作用：读取本轮已验证直连地址。使用位置：本地 WAN 观察快照。
 实现方法：返回有有效复核期限的端点值。写入时间：2026-12-13 00:20。}
function TPeerDiscovery.ReadVerifiedEndpoint(const APeerId: TGUID; out AEndpoint: TPeerEndpoint;
  out AVerifiedAt: UInt64): Boolean;
var
  ARequest: TPunchRequest;
begin
  Result := FChecks.TryGetValue(APeerId, ARequest) and (ARequest.DirectUntil > GetTickCount64);
  if Result then
  begin
    AEndpoint := ARequest.Verified;
    AVerifiedAt := ARequest.VerifiedAt;
  end;
end;

{作用：推进每个目标的后台打洞和直连复核。使用位置：通讯 Worker。
 实现方法：根据路径值快照推进，不持有连接对象。写入时间：2026-12-13 00:20。}
procedure TPeerDiscovery.Pump(ANow: UInt64);
var
  ARequest: TPunchRequest;
  APath: TDiscoveryPath;
  APeerId: TGUID;
begin
  FPunch.Pump(ANow);
  if ANow < FNextCheckSweep then
    Exit;
  FNextCheckSweep := ANow + PUNCH_SWEEP_MS;
  for APeerId in FChecks.Keys.ToArray do
  begin
    ARequest := FChecks[APeerId];
    if ARequest.Initial then
      Continue;
    APath := FReadPath(ARequest);
    if (APath.Kind = dpkMissing) and (ANow < ARequest.NextCheck) then
      Continue;
    if (APath.Kind in [dpkMissing, dpkExpired]) or
      ((ARequest.Generation <> 0) and (ARequest.Generation <> APath.Generation)) then
    begin
      FChecks.Remove(APeerId);
      Continue;
    end;
    if (ARequest.Verified.Port <> 0) and (ARequest.Generation = 0) and
      (ANow < ARequest.VerificationUntil) then
      PublishVerified(ARequest, APath, ANow);
    if (ARequest.DirectUntil <> 0) and (ANow >= ARequest.DirectUntil) then
    begin
      FOnExpired(ARequest);
      ARequest.DirectUntil := 0;
      ARequest.Verified := Default(TPeerEndpoint);
    end;
    if ANow >= ARequest.NextCheck then
    begin
      if APath.Kind = dpkReady then
      begin
        ARequest.Generation := APath.Generation;
        if ARequest.DirectUntil <> 0 then
          FPunch.StartFlow(APeerId, ARequest.Server, ARequest.Source, ARequest.Candidate,
            ARequest.Verified, nil, ANow, ARequest.Generation, Default(TPeerEndpoint))
        else
          FPunch.StartFlow(APeerId, ARequest.Server, ARequest.Source, ARequest.Candidate,
            Default(TPeerEndpoint), ARequest.Alternates, ANow, ARequest.Generation,
            PreferredEndpoint(APeerId, ANow));
      end;
      if ARequest.DirectUntil <> 0 then
        ARequest.NextCheck := ANow + APath.CheckDelay
      else
        ARequest.NextCheck := ANow + PUNCH_RETRY_MS;
    end;
    FChecks[APeerId] := ARequest;
  end;
end;

{作用：将验证结果交给路径所有者。使用位置：收到挑战回应或路径就绪。
 实现方法：快照代次匹配后回调，成功即停止继续测试其它候选。
 写入时间：2026-12-13 00:20。}
procedure TPeerDiscovery.PublishVerified(var ARequest: TPunchRequest;
  const APath: TDiscoveryPath; ANow: UInt64);
begin
  if (APath.Kind <> dpkReady) or
    ((ARequest.Generation <> 0) and (ARequest.Generation <> APath.Generation)) or
    not FOnVerified(ARequest, APath.Generation) then
    Exit;
  ARequest.Generation := APath.Generation;
  ARequest.VerifiedAt := ANow;
  FHints.Remove(ARequest.PeerId);
  FPunch.CancelPeer(ARequest.PeerId, True);
  ARequest.NextCheck := ANow + APath.CheckDelay;
  ARequest.DirectUntil := ANow + Min(UInt64(PUNCH_DIRECT_LEASE_MS), 2 * APath.CheckDelay);
end;

{作用：收取打洞验证结果。使用位置：独立 Session 0 事务完成。
 实现方法：核对活动目标及代次，已有中继就绪时交外层应用。
 写入时间：2026-12-13 00:20。}
procedure TPeerDiscovery.PunchCompleted(const APeerId: TGUID; const AServer, ASource,
  ACandidate, AVerified: TPeerEndpoint; AGeneration: UInt64);
var
  ARequest: TPunchRequest;
  APath: TDiscoveryPath;
  ANow: UInt64;
begin
  if FChecks.TryGetValue(APeerId, ARequest) and ARequest.Initial and
    SameEndpoint(ARequest.Server, AServer) and SameEndpoint(ARequest.Candidate, ACandidate) and
    (AGeneration = 0) then
  begin
    FChecks.Remove(APeerId);
    ARequest.Verified := AVerified;
    if Assigned(FOnInitialResult) then
      FOnInitialResult(ARequest);
    Exit;
  end;
  if AVerified.Port = 0 then
  begin
    if Assigned(FOnRelayRefresh) and FChecks.TryGetValue(APeerId, ARequest) and
      SameEndpoint(ARequest.Server, AServer) and SameEndpoint(ARequest.Candidate, ACandidate) and
      ((AGeneration = 0) or (ARequest.Generation = AGeneration)) and
      (FReadPath(ARequest).Kind = dpkReady) then
      FOnRelayRefresh(ARequest);
    Exit;
  end;
  if FChecks.TryGetValue(APeerId, ARequest) then
  begin
    if not SameEndpoint(ARequest.Server, AServer) or
      not SameEndpoint(ARequest.Candidate, ACandidate) or
      ((ARequest.Generation <> 0) and (AGeneration <> 0) and
       (ARequest.Generation <> AGeneration)) then
      Exit;
  end
  else
    ARequest := Default(TPunchRequest);
  ARequest.PeerId := APeerId;
  ARequest.Server := AServer;
  ARequest.Source := ASource;
  ARequest.Candidate := ACandidate;
  ARequest.Verified := AVerified;
  if AGeneration <> 0 then
    ARequest.Generation := AGeneration;
  APath := FReadPath(ARequest);
  if (APath.Kind = dpkMissing) and (AGeneration = 0) and Assigned(FOnInitialResult) then
  begin
    FOnInitialResult(ARequest);
    Exit;
  end;
  if APath.Kind in [dpkMissing, dpkExpired] then
    Exit;
  ANow := GetTickCount64;
  PublishVerified(ARequest, APath, ANow);
  if ARequest.Generation = 0 then
  begin
    ARequest.VerificationUntil := ANow + PUNCH_PENDING_READY_MS;
    ARequest.NextCheck := ARequest.VerificationUntil;
  end;
  FChecks.AddOrSetValue(APeerId, ARequest);
end;

{作用：验证来自当前直连路径的复核邀请。使用位置：打洞协议入站。
 实现方法：核对实际源和路径快照，从探测任务返回已知路由参数。
 写入时间：2026-12-13 00:20。}
function TPeerDiscovery.FindDirectInvite(const APeerId: TGUID; const AActual: TPeerEndpoint;
  out AServer, ASource, ACandidate: TPeerEndpoint; out AGeneration: UInt64): Boolean;
var
  ARequest: TPunchRequest;
  APath: TDiscoveryPath;
begin
  Result := False;
  if not FChecks.TryGetValue(APeerId, ARequest) or (ARequest.DirectUntil = 0) or
    not SameEndpoint(ARequest.Verified, AActual) then
    Exit;
  APath := FReadPath(ARequest);
  if (APath.Kind <> dpkReady) or (APath.Generation <> ARequest.Generation) or
    not APath.VerifiedSource then
    Exit;
  AServer := ARequest.Server;
  ASource := ARequest.Source;
  ACandidate := ARequest.Candidate;
  AGeneration := ARequest.Generation;
  Result := True;
end;

{作用：根据同一目标的近期观察推算少量端口。使用位置：目录返回双方地址后。
 实现方法：三个不同服务器、同 IP、两个同向小步长才启用两个预测。
 写入时间：2026-12-12 16:50。}
function TPeerDiscovery.PredictEndpoints(const ARequest: TPunchRequest; const ABootId: string;
  AAgeMs: Integer): TArray<TPeerEndpoint>;
var
  AHistory, ASamples: TArray<TObservation>;
  ASample: TObservation;
  ANow: UInt64;
  ADelta, AIndex, APort: Integer;
  AKnown: Boolean;
  AEndpoint: TPeerEndpoint;
begin
  Result := nil;
  if IsEqualGUID(ARequest.PeerId, TGUID.Empty) or (ABootId = '') or (AAgeMs < 0) or
    (AAgeMs > PORT_OBSERVATION_MS) then
    Exit;
  ANow := GetTickCount64;
  if UInt64(AAgeMs) >= ANow then
    Exit;
  Dec(ANow, UInt64(AAgeMs));
  FObservations.TryGetValue(ARequest.PeerId, AHistory);
  for ASample in AHistory do
    if (ASample.AtTick <= ANow) and (ANow - ASample.AtTick <= PORT_OBSERVATION_MS) and
      (ASample.BootId = ABootId) and not SameEndpoint(ASample.Server, ARequest.Server) then
    begin
      if (Length(Result) < MAX_OBSERVED_ALTERNATES) and
        not SameEndpoint(ASample.Target, ARequest.Candidate) then
      begin
        AKnown := False;
        for AEndpoint in Result do
          if SameEndpoint(AEndpoint, ASample.Target) then
          begin
            AKnown := True;
            Break;
          end;
        if not AKnown then
          Result := Result + [ASample.Target];
      end;
      if ASample.Target.IP = ARequest.Candidate.IP then
        ASamples := ASamples + [ASample];
    end;
  ASample.Server := ARequest.Server;
  ASample.Target := ARequest.Candidate;
  ASample.AtTick := ANow;
  ASample.BootId := ABootId;
  ASamples := ASamples + [ASample];
  if Length(ASamples) > 3 then
    ASamples := Copy(ASamples, Length(ASamples) - 3);
  FObservations.AddOrSetValue(ARequest.PeerId, ASamples);
  if Length(ASamples) < 3 then
    Exit;
  ADelta := Integer(ASamples[2].Target.Port) - ASamples[1].Target.Port;
  if (ADelta = 0) or (Abs(ADelta) > MAX_PORT_STEP) or
    (Integer(ASamples[1].Target.Port) - ASamples[0].Target.Port <> ADelta) then
    Exit;
  AEndpoint := ARequest.Candidate;
  for AIndex := 1 to PREDICTED_PORT_COUNT do
  begin
    APort := Integer(ARequest.Candidate.Port) + ADelta * AIndex;
    if (APort < 1) or (APort > High(Word)) then
      Break;
    AEndpoint.Port := APort;
    Result := Result + [AEndpoint];
  end;
end;

end.
