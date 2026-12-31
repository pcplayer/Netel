unit P2P.SuperNode.Verification;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.Generics.Collections,
  P2P.Comm.Intf, P2P.SuperNode.Intf, P2P.SuperNode.Protocol, P2P.PeerDiscovery.Intf;

type
  TSuperNodePeer = record
    Id, Key, BootId: string;
    Generation: UInt64;
    Direct, Stored: TPeerEndpoint;
    Authenticated, Trusted, Manual, Suppressed: Boolean;
  end;

  TSuperNodePeerReader = function(const AId: string): TSuperNodePeer of object;
  TSuperNodePeerList = function: TArray<TSuperNodePeer> of object;
  TSuperNodeRpcProof = function(const AId: string; AProof: UInt64): Boolean of object;
  TSuperNodeExchange = function(const APeer, ARequest: string): string of object;
  TSuperNodeSend = procedure(const ABytes: TBytes; const ADestination,
    ARelaySource, ARelayServer: TPeerEndpoint) of object;
  TSuperNodeApply = function(const APeer: TSuperNodePeer; AAvailable: Boolean): Boolean of object;
  TSuperNodeUncontacted = function(const AIP: string): Boolean of object;
  TSuperNodeTrace = procedure(const ALine: string) of object;
  TSuperNodeSign = function(const AData: TBytes): string of object;
  TSuperNodeVerify = function(const AData: TBytes; const AKey, ASignature: string): Boolean of object;

  TSuperNodeVerification = class
  private type
    IJob = interface
      function WaitForResult: TSuperNodeResponse;
      procedure Run(AOwner: TSuperNodeVerification);
    end;

    TJob = class(TInterfacedObject, IJob)
    private
      FFinished: TEvent;
      FDeadline: UInt64;
      FPeer: string;
      FRpcProof: UInt64;
      FRequest: TSuperNodeRequest;
      FResponse: TSuperNodeResponse;
    public
      constructor Create(const APeer: string; AProof: UInt64;
        const ARequest: TSuperNodeRequest);
      destructor Destroy; override;
      function WaitForResult: TSuperNodeResponse;
      procedure Run(AOwner: TSuperNodeVerification);
    end;

    TService = class(TInterfacedObject, ISuperNodeProbeService)
    private
      FOwner: TSuperNodeVerification;
      FPeer: string;
      FProof: UInt64;
    public
      constructor Create(AOwner: TSuperNodeVerification; const APeer: string;
        AProof: UInt64);
      function VerifySuperNode(const ARequest: TSuperNodeRequest): TSuperNodeResponse;
    end;

    TInboundRound = record
      Controller: TSuperNodePeer;
      UntilTick: UInt64;
      Candidate: TSuperNodePeer;
      Slot: Integer;
      Receipts: array[0..1] of TSuperNodeReceipt;
    end;

    TLease = record
      Peer: TSuperNodePeer;
      UntilTick, NextCheck: UInt64;
    end;

    TForwardReceipt = record
      Source, Observer: TPeerEndpoint;
      Proof: TGUID;
    end;

    TAttempt = class(TThread)
    private
      FExchange: TSuperNodeExchange;
      FRound: TGUID;
      FPeer: TSuperNodePeer;
      FWitness: array[0..1] of TSuperNodePeer;
      FObserver: TPeerEndpoint;
      FDirect, FForwarded: array[0..1] of TSuperNodeReceipt;
      FReady, FRelayDeclined: Boolean;
      FError, FExchangeTarget: string;
      function Exchange(const AText: string): string;
      function Call(const AId: string; const ARequest: TSuperNodeRequest): TSuperNodeResponse;
    protected
      procedure Execute; override;
    public
      constructor Create(const AExchange: TSuperNodeExchange; const APeer, AFirst,
        ASecond: TSuperNodePeer);
    end;
  private
    FJobs: TThreadedQueue<IJob>;
    FInbound, FWitness: TDictionary<TGUID, TInboundRound>;
    FLeases: TDictionary<string, TLease>;
    FExpiredRevokes: TDictionary<string, TSuperNodePeer>;
    FNextTry: TDictionary<string, UInt64>;
    FAttempt: TAttempt;
    FAttemptUntil, FNextSweep: UInt64;
    FNextCandidateAt, FNextExpiredRevokeAt: UInt64;
    FNextWitness: Integer;
    FReceived: array[0..1] of TForwardReceipt;
    FEnabled, FRelayEnabled: Boolean;
    FLocalId: string;
    FReadPeer: TSuperNodePeerReader;
    FReadPeers: TSuperNodePeerList;
    FMatchesRpc: TSuperNodeRpcProof;
    FExchange: TSuperNodeExchange;
    FSend: TSuperNodeSend;
    FApply: TSuperNodeApply;
    FUncontacted: TSuperNodeUncontacted;
    FTrace: TSuperNodeTrace;
    FSign: TSuperNodeSign;
    FVerify: TSuperNodeVerify;
    FCheckPeer: TDirectoryPeerCheck;
    function HandleRequest(const ACaller: string; AProof: UInt64;
      const ARequest: TSuperNodeRequest): TSuperNodeResponse;
    function TryApply(const APeer: TSuperNodePeer; AAvailable: Boolean): Boolean;
    function TryReadPeer(const APeerId, AStage: string; out APeer: TSuperNodePeer): Boolean;
    procedure RetryExpiredRevokes(ANow: UInt64);
    function CheckAttempt(ANow: UInt64): Boolean;
    procedure StartAttempt(ANow: UInt64; const APeers: TArray<TSuperNodePeer>);
  public
    constructor Create(const ALocalId: string; AEnabled, ARelayEnabled: Boolean;
      AReadPeer: TSuperNodePeerReader; AReadPeers: TSuperNodePeerList;
      AMatchesRpc: TSuperNodeRpcProof; AExchange: TSuperNodeExchange; ASend: TSuperNodeSend;
      AApply: TSuperNodeApply; AUncontacted: TSuperNodeUncontacted; ATrace: TSuperNodeTrace;
      ASign: TSuperNodeSign; AVerify: TSuperNodeVerify; ACheckPeer: TDirectoryPeerCheck = nil);
    destructor Destroy; override;
    function CreateService(const APeer: string; AProof: UInt64): IInterface;
    procedure Receive(const AProbe: TSuperNodeProbe; const ASource, AObserver,
      ARelay: TPeerEndpoint);
    procedure Pump(ANow: UInt64);
    function HasLease(const AId: string; const AEndpoint: TPeerEndpoint): Boolean;
  end;

implementation

uses
  Winapi.Windows, P2P.Relay.Protocol, P2P.Rpc.Client;

const
  RPC_JOB_WAIT_MS = 750;
  RPC_QUEUE_LIMIT = 16;
  ROUND_LIMIT = 16;
  ROUND_WINDOW_MS = 15000;
  SWEEP_MS = 1000;
  CANDIDATE_SWEEP_MS = 5000;
  EXPIRED_REVOKE_RETRY_MS = 5000;
  FAILED_RETRY_MS = 30000;
  LEASE_MS = 600000;
  REFRESH_MS = 300000;
  RECEIPT_WAIT_MS = 200;
  RECEIPT_ATTEMPTS = 4;

{作用：解析线协议端点。使用位置：RPC 和探测发包边界。
 实现方法：检查端口范围及公网 IPv4。写入时间：2026-12-13 13:35。}
function Endpoint(const AAddress: TSuperNodeAddress): TPeerEndpoint;
begin
  Result := Default(TPeerEndpoint);
  if (AAddress.Port < 1) or (AAddress.Port > High(Word)) then
    Exit;
  Result.IP := AAddress.IP;
  Result.Port := AAddress.Port;
  if not IsPublicProbeEndpoint(Result) then
    Result := Default(TPeerEndpoint);
end;

{作用：编码内部端点。使用位置：RPC 参数与观察结果。
 实现方法：复制规范 IP 和 UDP 端口。写入时间：2026-12-13 13:35。}
function Address(const AEndpoint: TPeerEndpoint): TSuperNodeAddress;
begin
  Result.IP := AEndpoint.IP;
  Result.Port := AEndpoint.Port;
end;

{作用：生成转发目的端点的签名内容。使用位置：候选发放授权及协作者发包前。
 实现方法：绑定协议、轮次、请求者、候选与实测目的端点。
 写入时间：2026-12-13 13:35。}
function RelayAuthorizationData(const ARound: TGUID; const AController, ACandidate: string;
  const ATarget, ADestination: TPeerEndpoint): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(Format('Netel/R13/1/%s/%s/%s/%s:%d/%s:%d',
    [GUIDToString(ARound), UpperCase(AController), UpperCase(ACandidate),
     ATarget.IP, ATarget.Port, ADestination.IP, ADestination.Port]));
end;

{作用：比较连接及身份代次。使用位置：请求、续租和入库前。
 实现方法：比对 GUID、公钥、启动标识、当前路径和连接编号。
 写入时间：2026-12-13 13:35。}
function CurrentPeer(const ASaved, ALive: TSuperNodePeer): Boolean;
begin
  Result := ALive.Authenticated and (ALive.Generation <> 0) and
    SameText(ALive.Id, ASaved.Id) and (ALive.Key = ASaved.Key) and
    (ALive.BootId = ASaved.BootId) and (ALive.Generation = ASaved.Generation) and
    SameRelayEndpoint(ALive.Direct, ASaved.Direct);
end;

{作用：解析非空事务标识。使用位置：控制请求及回执。
 实现方法：限制 GUID 格式并拒绝零值。写入时间：2026-12-13 13:35。}
function ReadId(const AText: string; out AId: TGUID): Boolean;
begin
  Result := False;
  AId := TGUID.Empty;
  if Length(AText) <> 38 then
    Exit;
  try
    AId := StringToGUID(AText);
    Result := not IsEqualGUID(AId, TGUID.Empty);
  except
    on EConvertError do
      Exit;
  end;
end;

{作用：封装 RPC 任务。使用位置：RPC 服务线程。
 实现方法：保存认证证明和请求值，使用引用计数跨线程交接。
 写入时间：2026-12-13 13:35。}
constructor TSuperNodeVerification.TJob.Create(const APeer: string; AProof: UInt64;
  const ARequest: TSuperNodeRequest);
begin
  inherited Create;
  FFinished := TEvent.Create;
  FDeadline := GetTickCount64 + RPC_JOB_WAIT_MS;
  FPeer := APeer;
  FRpcProof := AProof;
  FRequest := ARequest;
end;

{作用：释放单次请求的事件。使用位置：最后一个线程释放引用时。
 实现方法：释放完成事件。写入时间：2026-12-13 13:35。}
destructor TSuperNodeVerification.TJob.Destroy;
begin
  FFinished.Free;
  inherited Destroy;
end;

{作用：等待通讯所有者完成本次控制请求。使用位置：RPC 服务线程。
 实现方法：仅在有界等待期内读已发布结果。写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.TJob.WaitForResult: TSuperNodeResponse;
begin
  Result := Default(TSuperNodeResponse);
  if FFinished.WaitFor(RPC_JOB_WAIT_MS) = wrSignaled then
    Result := FResponse;
end;

{作用：执行认证的控制命令。使用位置：通讯所有者。
 实现方法：忽略过期请求，完成后唤醒服务线程。写入时间：2026-12-13 13:35。}
procedure TSuperNodeVerification.TJob.Run(AOwner: TSuperNodeVerification);
begin
  try
    try
      if GetTickCount64 < FDeadline then
        FResponse := AOwner.HandleRequest(FPeer, FRpcProof, FRequest);
    except
      on AError: Exception do
        AOwner.FTrace('supernode.control_failed peer=' + FPeer + ' error=' + AError.Message);
    end;
  finally
    FFinished.SetEvent;
  end;
end;

{作用：绑定服务调用者的身份。使用位置：RPC 工厂。
 实现方法：保存通讯层提供的 Peer 和会话证明。写入时间：2026-12-13 13:35。}
constructor TSuperNodeVerification.TService.Create(AOwner: TSuperNodeVerification;
  const APeer: string; AProof: UInt64);
begin
  inherited Create;
  FOwner := AOwner;
  FPeer := APeer;
  FProof := AProof;
end;

{作用：把控制操作交给独立验证器。使用位置：Session 0 RPC 池。
 实现方法：使用有界队列和应答事件，不在 RPC 线程操作 Peer 表。
 写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.TService.VerifySuperNode(
  const ARequest: TSuperNodeRequest): TSuperNodeResponse;
var
  AJob: IJob;
begin
  Result := Default(TSuperNodeResponse);
  if FProof = 0 then
    Exit;
  AJob := TJob.Create(FPeer, FProof, ARequest);
  if FOwner.FJobs.PushItem(AJob) = wrSignaled then
    Result := AJob.WaitForResult;
  // 自动转发同样要即时核实映射。只在 RPC 线程等待，通讯 Worker 已交回资格检查结果。
  if Result.Accepted and (ARequest.Operation = SUPER_NODE_ROUTE) and Assigned(FOwner.FCheckPeer) then
    if (Result.TargetBootId = '') or
      not SameText(FOwner.FCheckPeer(ARequest.CandidateId, Result.First.Address.IP,
        Result.First.Address.Port, True), Result.TargetBootId) or
      (FOwner.FCheckPeer(FPeer, Result.Observer.IP, Result.Observer.Port, False) = '') then
      Result := Default(TSuperNodeResponse);
end;

{作用：创建一个公网验证轮次。使用位置：通讯所有者选择两个协作者后。
 实现方法：只复制值快照，后台线程执行 RPC。写入时间：2026-12-13 13:35。}
constructor TSuperNodeVerification.TAttempt.Create(const AExchange: TSuperNodeExchange;
  const APeer, AFirst, ASecond: TSuperNodePeer);
begin
  inherited Create(True);
  FExchange := AExchange;
  FPeer := APeer;
  FWitness[0] := AFirst;
  FWitness[1] := ASecond;
  if CreateGUID(FRound) <> 0 then
    raise EInvalidOpException.Create('Unable to create a supernode verification round');
end;

{作用：将 RPC 请求发送给当前协作者。使用位置：本轮的类型化代理。
 实现方法：单个验证线程顺序使用同一个活动目标。写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.TAttempt.Exchange(const AText: string): string;
begin
  Result := FExchange(FExchangeTarget, AText);
end;

{作用：执行一次低频控制 RPC。使用位置：验证轮次线程。
 实现方法：在认证会话上发送类型化请求。写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.TAttempt.Call(const AId: string;
  const ARequest: TSuperNodeRequest): TSuperNodeResponse;
var
  AClient: TP2PRpcClient;
  AProxy: ISuperNodeProbeService;
begin
  FExchangeTarget := AId;
  AClient := TP2PRpcClient.Create(Exchange);
  try
    AProxy := AClient.CreateProxy<ISuperNodeProbeService>;
    Result := AProxy.VerifySuperNode(ARequest);
  finally
    AProxy := nil;
    AClient.Free;
  end;
end;

{作用：推进候选的一轮两来源验证。使用位置：后台 RPC 线程。
 实现方法：分阶段授权、投递首包、读取收据及安排实包转发。
 写入时间：2026-12-13 13:35。}
procedure TSuperNodeVerification.TAttempt.Execute;
var
  ARequest: TSuperNodeRequest;
  AResponse: TSuperNodeResponse;
  ASlot, ARead: Integer;
begin
  try
    ARequest := Default(TSuperNodeRequest);
    ARequest.Operation := SUPER_NODE_PREPARE;
    ARequest.RoundId := GUIDToString(FRound);
    ARequest.CandidateId := FPeer.Id;
    ARequest.Candidate := Address(FPeer.Direct);
    AResponse := Call(FPeer.Id, ARequest);
    FObserver := Endpoint(AResponse.Observer);
    FRelayDeclined := AResponse.RelayStatusKnown and not AResponse.RelayEnabled;
    if not AResponse.Accepted or (FObserver.Port = 0) or (AResponse.RelayAuthorization = '') then
    begin
      FError := 'candidate unavailable for verification';
      Exit;
    end;
    ARequest.Destination := AResponse.Observer;
    ARequest.RelayAuthorization := AResponse.RelayAuthorization;
    ARequest.Operation := SUPER_NODE_PROBE;
    for ASlot := 0 to 1 do
    begin
      ARequest.Slot := ASlot;
      AResponse := Call(FWitness[ASlot].Id, ARequest);
      if not AResponse.Accepted or (AResponse.First.Proof = '') then
      begin
        FError := 'witness rejected direct probe: ' + FWitness[ASlot].Id;
        Exit;
      end;
      FDirect[ASlot] := AResponse.First;
    end;
    ARequest.Operation := SUPER_NODE_READ;
    for ARead := 1 to RECEIPT_ATTEMPTS do
    begin
      if Terminated then
        Exit;
      AResponse := Call(FPeer.Id, ARequest);
      if not AResponse.Accepted then
      begin
        FRelayDeclined := AResponse.RelayStatusKnown and not AResponse.RelayEnabled;
        Exit;
      end;
      if (AResponse.First.Proof = FDirect[0].Proof) and
        (AResponse.Second.Proof = FDirect[1].Proof) then
        Break;
      if ARead = RECEIPT_ATTEMPTS then
      begin
        FError := 'missing independent inbound receipts';
        Exit;
      end;
      Sleep(RECEIPT_WAIT_MS);
    end;
    FDirect[0] := AResponse.First;
    FDirect[1] := AResponse.Second;
    if (Endpoint(FDirect[0].Address).Port = 0) or
      (Endpoint(FDirect[1].Address).Port = 0) or
      (FDirect[0].Address.IP = FDirect[1].Address.IP) or
      (FDirect[0].Address.IP = FPeer.Direct.IP) or
      (FDirect[1].Address.IP = FPeer.Direct.IP) then
    begin
      FError := 'inbound probes do not have two distinct external origins';
      Exit;
    end;
    ARequest.Operation := SUPER_NODE_FORWARD;
    for ASlot := 0 to 1 do
    begin
      ARequest.Slot := ASlot;
      ARequest.Source := FDirect[ASlot].Address;
      AResponse := Call(FWitness[ASlot].Id, ARequest);
      if not AResponse.Accepted or (AResponse.First.Proof = '') then
      begin
        FError := 'witness rejected relay test: ' + FWitness[ASlot].Id;
        Exit;
      end;
      FForwarded[ASlot] := AResponse.First;
    end;
    FReady := True;
  except
    on AError: Exception do
      FError := AError.Message;
  end;
end;

{作用：组装独立超级节点验证模块。使用位置：通讯所有者初始化。
 实现方法：接收身份、收发、持久化及日志的窄接口，内部保存验证状态。
 写入时间：2026-12-13 13:35。}
constructor TSuperNodeVerification.Create(const ALocalId: string;
  AEnabled, ARelayEnabled: Boolean; AReadPeer: TSuperNodePeerReader;
  AReadPeers: TSuperNodePeerList; AMatchesRpc: TSuperNodeRpcProof;
  AExchange: TSuperNodeExchange; ASend: TSuperNodeSend; AApply: TSuperNodeApply;
  AUncontacted: TSuperNodeUncontacted; ATrace: TSuperNodeTrace; ASign: TSuperNodeSign;
  AVerify: TSuperNodeVerify; ACheckPeer: TDirectoryPeerCheck);
begin
  inherited Create;
  FLocalId := ALocalId;
  FEnabled := AEnabled;
  FRelayEnabled := ARelayEnabled;
  FReadPeer := AReadPeer;
  FReadPeers := AReadPeers;
  FMatchesRpc := AMatchesRpc;
  FExchange := AExchange;
  FSend := ASend;
  FApply := AApply;
  FUncontacted := AUncontacted;
  FTrace := ATrace;
  FSign := ASign;
  FVerify := AVerify;
  FCheckPeer := ACheckPeer;
  FJobs := TThreadedQueue<IJob>.Create(RPC_QUEUE_LIMIT, 0, 0);
  FInbound := TDictionary<TGUID, TInboundRound>.Create;
  FWitness := TDictionary<TGUID, TInboundRound>.Create;
  FLeases := TDictionary<string, TLease>.Create;
  FExpiredRevokes := TDictionary<string, TSuperNodePeer>.Create;
  FNextTry := TDictionary<string, UInt64>.Create;
end;

{作用：释放验证轮次和队列。使用位置：RPC 通道停止后。
 实现方法：等待尚在退出的后台线程并释放值状态。
 写入时间：2026-12-13 13:35。}
destructor TSuperNodeVerification.Destroy;
begin
  FAttempt.Free;
  FNextTry.Free;
  FExpiredRevokes.Free;
  FLeases.Free;
  FWitness.Free;
  FInbound.Free;
  FJobs.Free;
  inherited Destroy;
end;

{作用：创建调用者专用 RPC 实例。使用位置：现有 Session 0 RPC 工厂。
 实现方法：保留会话证明，由所有者在执行前复核。写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.CreateService(const APeer: string; AProof: UInt64): IInterface;
begin
  Result := TService.Create(Self, APeer, AProof);
end;

{作用：验证并处理探测控制命令。使用位置：通讯所有者消费控制队列。
 实现方法：每轮绑定已认证发起者、固定端点和槽位，发送次数和活动轮次有界。
 写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.HandleRequest(const ACaller: string; AProof: UInt64;
  const ARequest: TSuperNodeRequest): TSuperNodeResponse;
var
  AId, AProofId: TGUID;
  AController, ACandidate: TSuperNodePeer;
  ARound: TInboundRound;
  AEndpoint, ASource, ADestination: TPeerEndpoint;
  ANow: UInt64;
begin
  Result := Default(TSuperNodeResponse);
  if not ReadId(ARequest.RoundId, AId) or (ARequest.Slot < 0) or (ARequest.Slot > 1) or
    not FMatchesRpc(ACaller, AProof) then
    Exit;
  AController := FReadPeer(ACaller);
  if not AController.Authenticated or not AController.Trusted then
    Exit;
  ANow := GetTickCount64;
  Result.RelayStatusKnown := True;
  Result.RelayEnabled := FRelayEnabled;
  case ARequest.Operation of
    SUPER_NODE_PREPARE:
      begin
        AEndpoint := Endpoint(ARequest.Candidate);
        if not FRelayEnabled or not SameText(ARequest.CandidateId, FLocalId) or
          (AEndpoint.Port = 0) or
          not IsPublicProbeEndpoint(AController.Direct) or FInbound.ContainsKey(AId) or
          (FInbound.Count >= ROUND_LIMIT) then
          Exit;
        for ARound in FInbound.Values do
          if SameText(ARound.Controller.Id, ACaller) then
            Exit;
        ARound := Default(TInboundRound);
        ARound.Controller := AController;
        ARound.Candidate.Stored := AEndpoint;
        ARound.UntilTick := ANow + ROUND_WINDOW_MS;
        Result.Observer := Address(AController.Direct);
        Result.RelayAuthorization := FSign(RelayAuthorizationData(AId, ACaller, FLocalId,
          AEndpoint, AController.Direct));
        if Result.RelayAuthorization = '' then
          Exit;
        FInbound.Add(AId, ARound);
      end;
    SUPER_NODE_READ:
      begin
        if not FRelayEnabled or not FInbound.TryGetValue(AId, ARound) or
          (ANow >= ARound.UntilTick) or not CurrentPeer(ARound.Controller, AController) then
          Exit;
        Result.First := ARound.Receipts[0];
        Result.Second := ARound.Receipts[1];
      end;
    SUPER_NODE_PROBE:
      begin
        if FWitness.ContainsKey(AId) or (FWitness.Count >= ROUND_LIMIT) then
          Exit;
        for ARound in FWitness.Values do
          if SameText(ARound.Controller.Id, ACaller) then
            Exit;
        ACandidate := FReadPeer(ARequest.CandidateId);
        AEndpoint := Endpoint(ARequest.Candidate);
        if (AEndpoint.Port = 0) or SameText(ACandidate.Id, FLocalId) or
          (ACandidate.Key = '') or not SameRelayEndpoint(ACandidate.Stored, AEndpoint) or
          (CreateGUID(AProofId) <> 0) then
          Exit;
        ARound := Default(TInboundRound);
        ARound.Controller := AController;
        ARound.Candidate := ACandidate;
        ARound.Slot := ARequest.Slot;
        ARound.UntilTick := ANow + ROUND_WINDOW_MS;
        FWitness.Add(AId, ARound);
        FSend(MakeSuperNodeProbe(spReachability, ARequest.Slot, AId, AProofId),
          AEndpoint, Default(TPeerEndpoint), Default(TPeerEndpoint));
        Result.First.Proof := GUIDToString(AProofId);
      end;
    SUPER_NODE_FORWARD:
      begin
        if not FWitness.TryGetValue(AId, ARound) or (ANow >= ARound.UntilTick) or
          not SameText(ARound.Controller.Id, ACaller) or
          not CurrentPeer(ARound.Controller, AController) or
          not SameText(ARound.Candidate.Id, ARequest.CandidateId) or
          (ARound.Slot <> ARequest.Slot) then
          Exit;
        AEndpoint := Endpoint(ARequest.Candidate);
        ASource := Endpoint(ARequest.Source);
        ADestination := Endpoint(ARequest.Destination);
        ACandidate := FReadPeer(ARound.Candidate.Id);
        if (AEndpoint.Port = 0) or (ASource.Port = 0) or (ADestination.Port = 0) or
          not SameRelayEndpoint(ARound.Candidate.Stored, AEndpoint) or
          not SameRelayEndpoint(ACandidate.Stored, AEndpoint) or
          (ACandidate.Key <> ARound.Candidate.Key) or
          not FVerify(RelayAuthorizationData(AId, ACaller, ARound.Candidate.Id,
            AEndpoint, ADestination), ARound.Candidate.Key, ARequest.RelayAuthorization) or
          (CreateGUID(AProofId) <> 0) then
          Exit;
        ARound.Slot := -1;
        FWitness.AddOrSetValue(AId, ARound);
        FSend(MakeSuperNodeProbe(spForwarded, ARequest.Slot, AId, AProofId),
          ADestination, ASource, AEndpoint);
        Result.First.Proof := GUIDToString(AProofId);
      end;
    SUPER_NODE_ROUTE:
      begin
        ACandidate := FReadPeer(ARequest.CandidateId);
        if not FRelayEnabled or SameText(ACandidate.Id, ACaller) or
          not ACandidate.Authenticated or not IsPublicProbeEndpoint(ACandidate.Direct) or
          not IsPublicProbeEndpoint(AController.Direct) then
          Exit;
        Result.Observer := Address(AController.Direct);
        Result.First.Address := Address(ACandidate.Direct);
        Result.TargetBootId := ACandidate.BootId;
      end
  else
    Exit;
  end;
  Result.Accepted := True;
end;

{作用：记录未经过业务路由的实际 UDP 收据。使用位置：非 Stable Session 0 输入。
 实现方法：首包验证不回 UDP，转发证据保留外层服务地址。
 写入时间：2026-12-13 13:35。}
procedure TSuperNodeVerification.Receive(const AProbe: TSuperNodeProbe;
  const ASource, AObserver, ARelay: TPeerEndpoint);
var
  ARound: TInboundRound;
begin
  if not IsPublicProbeEndpoint(ASource) then
    Exit;
  if AProbe.Kind = spReachability then
  begin
    if (ARelay.Port <> 0) or not FInbound.TryGetValue(AProbe.RoundId, ARound) or
      (GetTickCount64 >= ARound.UntilTick) or (ARound.Receipts[AProbe.Slot].Proof <> '') or
      (ASource.IP = ARound.Candidate.Stored.IP) or not FUncontacted(ASource.IP) then
      Exit;
    ARound.Receipts[AProbe.Slot].Address := Address(ASource);
    ARound.Receipts[AProbe.Slot].Proof := GUIDToString(AProbe.Proof);
    FInbound.AddOrSetValue(AProbe.RoundId, ARound);
  end
  else if Assigned(FAttempt) and IsEqualGUID(AProbe.RoundId, FAttempt.FRound) and
    SameRelayEndpoint(ARelay, FAttempt.FPeer.Direct) then
  begin
    FReceived[AProbe.Slot].Source := ASource;
    FReceived[AProbe.Slot].Observer := AObserver;
    FReceived[AProbe.Slot].Proof := AProbe.Proof;
  end;
end;

{作用：尝试写入自动资格变更。使用位置：轮次结算和租约扫描。
 实现方法：把持久化异常转为失败结果并记录诊断，由调用处清理状态。
 写入时间：2026-12-18 20:02。}
function TSuperNodeVerification.TryApply(const APeer: TSuperNodePeer;
  AAvailable: Boolean): Boolean;
begin
  try
    Result := FApply(APeer, AAvailable);
  except
    on AError: Exception do
    begin
      Result := False;
      FTrace('supernode.persist_failed peer=' + APeer.Id + ' error=' + AError.Message);
    end;
  end;
end;

{作用：读取自动资格所需的节点状态。使用位置：结算、扫描和直接资格检查。
 实现方法：记录读取阶段及错误，交由调用方按当前状态收尾。
 写入时间：2026-12-19 12:58。}
function TSuperNodeVerification.TryReadPeer(const APeerId, AStage: string;
  out APeer: TSuperNodePeer): Boolean;
begin
  try
    APeer := FReadPeer(APeerId);
    Result := True;
  except
    on AError: Exception do
    begin
      FTrace('supernode.read_failed stage=' + AStage + ' peer=' + APeerId +
        ' error=' + AError.Message);
      Result := False;
    end;
  end;
end;

{作用：补撤销已过期的自动标记。使用位置：通讯所有者扫描。
 实现方法：按固定间隔尝试条件写入，只保留仍然失败的条目。
 写入时间：2026-12-19 12:58。}
procedure TSuperNodeVerification.RetryExpiredRevokes(ANow: UInt64);
var
  APeer: TSuperNodePeer;
begin
  if (FExpiredRevokes.Count = 0) or (ANow < FNextExpiredRevokeAt) then
    Exit;
  FNextExpiredRevokeAt := ANow + EXPIRED_REVOKE_RETRY_MS;
  for APeer in FExpiredRevokes.Values.ToArray do
    if TryApply(APeer, False) then
      FExpiredRevokes.Remove(APeer.Id);
end;

{作用：检查一轮的外部投递和转发证据。使用位置：通讯所有者轮询。
 实现方法：核对两个实际转发来源与响应，查询失败时结束本轮。
 写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.CheckAttempt(ANow: UInt64): Boolean;
var
  ASlot: Integer;
  AProof: TGUID;
  ALease: TLease;
  ACurrent, AWitness: TSuperNodePeer;
begin
  Result := False;
  if not FAttempt.Finished then
    Exit;
  if not TryReadPeer(FAttempt.FPeer.Id, 'candidate', ACurrent) then
    Exit(True);
  if FAttempt.FReady and CurrentPeer(FAttempt.FPeer, ACurrent) and
    not ACurrent.Suppressed and not ACurrent.Manual then
  begin
    for ASlot := 0 to 1 do
    begin
      if not TryReadPeer(FAttempt.FWitness[ASlot].Id, 'witness', AWitness) then
        Exit(True);
      if not AWitness.Trusted or not CurrentPeer(FAttempt.FWitness[ASlot], AWitness) or
        not SameRelayEndpoint(FReceived[ASlot].Observer, FAttempt.FObserver) or
        not SameRelayEndpoint(FReceived[ASlot].Source, Endpoint(FAttempt.FDirect[ASlot].Address)) or
        not ReadId(FAttempt.FForwarded[ASlot].Proof, AProof) or
        not IsEqualGUID(FReceived[ASlot].Proof, AProof) then
      begin
        if ANow >= FAttemptUntil then
          FTrace('supernode.verification_failed peer=' + ACurrent.Id +
            ' error=missing or invalid forwarded receipt');
        Exit(ANow >= FAttemptUntil);
      end;
    end;
    ALease.Peer := ACurrent;
    ALease.UntilTick := ANow + LEASE_MS;
    ALease.NextCheck := ANow + REFRESH_MS;
    FLeases.AddOrSetValue(ACurrent.Id, ALease);
    if TryApply(ACurrent, True) then
    begin
      FExpiredRevokes.Remove(ACurrent.Id);
      FTrace('supernode.verified peer=' + ACurrent.Id);
    end
    else
      FLeases.Remove(ACurrent.Id);
  end
  else
  begin
    if FAttempt.FRelayDeclined and FLeases.ContainsKey(ACurrent.Id) then
    begin
      FLeases.Remove(ACurrent.Id);
      TryApply(ACurrent, False);
    end;
    if FAttempt.FError <> '' then
      FTrace('supernode.verification_failed peer=' + FAttempt.FPeer.Id + ' error=' +
        FAttempt.FError);
  end;
  Result := True;
end;

{作用：选择待验证的节点及两个可信来源。使用位置：空闲轮次调度。
 实现方法：只用已认证公网控制路径，隔离不同发起方地址，实际出口由首包再核对。
 写入时间：2026-12-13 13:35。}
procedure TSuperNodeVerification.StartAttempt(ANow: UInt64;
  const APeers: TArray<TSuperNodePeer>);
var
  APeer, AWitness, AFirst: TSuperNodePeer;
  ALease: TLease;
  ANext: UInt64;
  AIndex, ACount: Integer;
begin
  ACount := Length(APeers);
  if ACount < 3 then
    Exit;
  for APeer in APeers do
  begin
    if APeer.Manual or APeer.Suppressed or not APeer.Authenticated or
      not IsPublicProbeEndpoint(APeer.Direct) or
      (FNextTry.TryGetValue(APeer.Id, ANext) and (ANow < ANext)) or
      (FLeases.TryGetValue(APeer.Id, ALease) and (ANow < ALease.NextCheck)) then
      Continue;
    AFirst := Default(TSuperNodePeer);
    for AIndex := 0 to ACount - 1 do
    begin
      AWitness := APeers[(AIndex + FNextWitness) mod ACount];
      if not AWitness.Authenticated or not AWitness.Trusted or
        not IsPublicProbeEndpoint(AWitness.Direct) or
        SameText(APeer.Id, AWitness.Id) or (APeer.Direct.IP = AWitness.Direct.IP) then
        Continue;
      if AFirst.Id = '' then
        AFirst := AWitness
      else if AFirst.Direct.IP <> AWitness.Direct.IP then
      begin
        FNextWitness := (FNextWitness + 1) mod ACount;
        FNextTry.AddOrSetValue(APeer.Id, ANow + FAILED_RETRY_MS);
        FAttempt := TAttempt.Create(FExchange, APeer, AFirst, AWitness);
        FAttemptUntil := ANow + ROUND_WINDOW_MS;
        FReceived[0] := Default(TForwardReceipt);
        FReceived[1] := Default(TForwardReceipt);
        FAttempt.Start;
        Exit;
      end;
    end;
  end;
end;

{作用：消费 RPC 任务和推进验证资格。使用位置：通讯所有者轮询。
 实现方法：有界处理队列，按本地时钟收回过期资格并隔离读取异常。
 写入时间：2026-12-13 13:35。}
procedure TSuperNodeVerification.Pump(ANow: UInt64);
var
  AJob: IJob;
  AId: TGUID;
  APeerId: string;
  ALease: TLease;
  ACurrent: TSuperNodePeer;
  APeers: TArray<TSuperNodePeer>;
  AIndex: Integer;
begin
  for AIndex := 1 to RPC_QUEUE_LIMIT do
  begin
    if FJobs.PopItem(AJob) <> wrSignaled then
      Break;
    AJob.Run(Self);
    AJob := nil;
  end;
  if Assigned(FAttempt) and CheckAttempt(ANow) then
    FreeAndNil(FAttempt);
  if ANow < FNextSweep then
    Exit;
  FNextSweep := ANow + SWEEP_MS;
  for AId in FInbound.Keys.ToArray do
    if ANow >= FInbound[AId].UntilTick then
      FInbound.Remove(AId);
  for AId in FWitness.Keys.ToArray do
    if ANow >= FWitness[AId].UntilTick then
      FWitness.Remove(AId);
  for APeerId in FNextTry.Keys.ToArray do
    if ANow >= FNextTry[APeerId] then
      FNextTry.Remove(APeerId);
  RetryExpiredRevokes(ANow);
  for APeerId in FLeases.Keys.ToArray do
  begin
    ALease := FLeases[APeerId];
    if ANow >= ALease.UntilTick then
    begin
      FLeases.Remove(APeerId);
      if not TryApply(ALease.Peer, False) then
      begin
        if FExpiredRevokes.Count = 0 then
          FNextExpiredRevokeAt := ANow + EXPIRED_REVOKE_RETRY_MS;
        FExpiredRevokes.AddOrSetValue(APeerId, ALease.Peer);
      end;
      FTrace('supernode.expired peer=' + APeerId);
      Continue;
    end;
    if not TryReadPeer(APeerId, 'lease_sweep', ACurrent) then
      Continue;
    if ACurrent.Suppressed or ACurrent.Manual or not CurrentPeer(ALease.Peer, ACurrent) then
    begin
      FLeases.Remove(APeerId);
      if not ACurrent.Manual then
        TryApply(ALease.Peer, False);
      FTrace('supernode.expired peer=' + APeerId);
    end;
  end;
  if FEnabled and not Assigned(FAttempt) and (ANow >= FNextCandidateAt) then
  begin
    FNextCandidateAt := ANow + CANDIDATE_SWEEP_MS;
    try
      APeers := FReadPeers();
    except
      on AError: Exception do
      begin
        FTrace('supernode.read_failed stage=candidate_list error=' + AError.Message);
        Exit;
      end;
    end;
    StartAttempt(ANow, APeers);
  end;
end;

{作用：判断自动节点能否接受新任务。使用位置：目录选择与中继准入。
 实现方法：核对当前套接字观测和进程内资格时限。写入时间：2026-12-13 13:35。}
function TSuperNodeVerification.HasLease(const AId: string;
  const AEndpoint: TPeerEndpoint): Boolean;
var
  ALease: TLease;
  ACurrent: TSuperNodePeer;
begin
  if not FLeases.TryGetValue(AId, ALease) or (GetTickCount64 >= ALease.UntilTick) or
    not SameRelayEndpoint(AEndpoint, ALease.Peer.Direct) then
    Exit(False);
  if not TryReadPeer(AId, 'lease_check', ACurrent) then
    Exit(False);
  Result := not ACurrent.Suppressed and CurrentPeer(ALease.Peer, ACurrent);
end;

end.
