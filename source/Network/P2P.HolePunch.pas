unit P2P.HolePunch;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Comm.Intf, P2P.HolePunch.Protocol,
  P2P.Peer.Intf;

type
  THolePunchResult = (hpIgnored, hpSendReply, hpEndpointVerified);
  THolePunchActivity = (hpaNone, hpaInitiating, hpaInvited);
  TConnectionLogEvent = procedure(const ALine: string) of object;
  THolePunchSend = procedure(const ABytes: TBytes; const AEndpoint,
    ARelaySource, ARelayServer: TPeerEndpoint; ALocalSocketId: Cardinal) of object;
  THolePunchSocket = function(const AServer, APeer: TPeerEndpoint): Cardinal of object;
  THolePunchRelayOffer = procedure(const ATransactionId, APeerId: TGUID;
    const ARelay, AOffered: TPeerEndpoint) of object;
  THolePunchCompleted = procedure(const APeerId: TGUID; const AServer, ASource, ACandidate,
    AVerified: TPeerEndpoint; AGeneration: UInt64) of object;
  THolePunchDirectInvite = function(const APeerId: TGUID; const AActual: TPeerEndpoint;
    out AServer, ASource, ACandidate: TPeerEndpoint; out AGeneration: UInt64): Boolean of object;
  THolePunchOfferAllowed = function(const APeerId: TGUID): Boolean of object;

  THolePunch = class
  private type
    TTransaction = class
    private
      FPeerId, FChallenge: TGUID;
      FDeadline: UInt64;
      FLocalSocketId: Cardinal;
      FVersion: Byte;
      FProbeIssued, FStarted, FVerified: Boolean;
      FInvited: Boolean;
      FServer, FSource, FCandidate, FProbeTarget, FDirectInvite: TPeerEndpoint;
      FAlternates: TArray<TPeerEndpoint>;
      FGeneration: UInt64;
      FNextProbe: UInt64;
      FReadyUntil: UInt64;
      FProbesSent, FProbesReceived: Integer;
    end;
  private
    FLocalId: TGUID;
    FLocalPeer: IPeer;
    FOnSend: THolePunchSend;
    FOnSocket: THolePunchSocket;
    FOnTrace: TConnectionLogEvent;
    FOnCompleted: THolePunchCompleted;
    FOnRelayOffer: THolePunchRelayOffer;
    FOnDirectInvite: THolePunchDirectInvite;
    FOnRelayOfferAllowed: THolePunchOfferAllowed;
    // 创建、收发验证及清理均由通讯所有者线程执行。
    FTransactions: TObjectDictionary<TGUID, TTransaction>;
    procedure Trace(const AEvent: string; const AId: TGUID;
      const ATransaction: TTransaction; const AEndpoint: TPeerEndpoint);
    function ActiveTransaction(const AId: TGUID; ANow: UInt64): TTransaction;
    function MakeFrame(const AId, AChallenge: TGUID; AKind: THolePunchKind;
      AVersion: Byte): TBytes;
  public
    constructor Create(const ALocalId: TGUID; const ALocalPeer: IPeer);
    destructor Destroy; override;
    function BeginTransaction(const AId, APeerId: TGUID; ADeadline: UInt64): Boolean;
    function MakeProbe(const AId: TGUID; ANow: UInt64): TBytes;
    function HandlePacket(const ABytes: TBytes; const ASource: TPeerEndpoint;
      ANow: UInt64; out AReply: TBytes; out AEndpoint: TPeerEndpoint): THolePunchResult;
    procedure EndTransaction(const AId: TGUID);
    procedure CancelPeer(const APeerId: TGUID; AKeepDirect: Boolean = False);
    procedure Expire(ANow: UInt64);
    function StartFlow(const APeerId: TGUID; const AServer, ASource, ACandidate,
      ADirectInvite: TPeerEndpoint;
      const AAlternates: TArray<TPeerEndpoint>; ANow, AGeneration: UInt64;
      const APreferred: TPeerEndpoint): Boolean;
    procedure Receive(const AData: ICommData);
    procedure Pump(ANow: UInt64);
    function PeerActivity(const APeerId: TGUID; ANow: UInt64): THolePunchActivity;
    procedure Reset;
    function UsesSocket(AId: Cardinal): Boolean;
    property OnSocket: THolePunchSocket write FOnSocket;
    property OnSend: THolePunchSend write FOnSend;
    property OnTrace: TConnectionLogEvent write FOnTrace;
    property OnCompleted: THolePunchCompleted write FOnCompleted;
    property OnRelayOffer: THolePunchRelayOffer write FOnRelayOffer;
    property OnDirectInvite: THolePunchDirectInvite write FOnDirectInvite;
    property OnRelayOfferAllowed: THolePunchOfferAllowed write FOnRelayOfferAllowed;
  end;

implementation

uses
  Winapi.Windows, P2P.Relay.Protocol;

const
  PUNCH_WINDOW_MS = 2500;
  PUNCH_INTERVAL_MS = 180;
  PUNCH_READY_WAIT_MS = 2 * PUNCH_INTERVAL_MS;

{作用：建立本栈的打洞模块。使用位置：通讯所有者组装。
 实现方法：保存本机身份声明及事务容器。写入时间：2026-11-29 01:00。}
constructor THolePunch.Create(const ALocalId: TGUID; const ALocalPeer: IPeer);
begin
  inherited Create;
  FLocalId := ALocalId;
  FLocalPeer := ALocalPeer;
  FTransactions := TObjectDictionary<TGUID, TTransaction>.Create([doOwnsValues]);
end;

{作用：释放活动事务。使用位置：打洞模块销毁时。
 实现方法：释放拥有事务对象的字典。写入时间：2026-11-29 01:00。}
destructor THolePunch.Destroy;
begin
  FTransactions.Free;
  inherited Destroy;
end;

{作用：登记已协商的独立事务。使用位置：双方取得协商结果后。
 实现方法：按事务 GUID 去重，为本方探测生成挑战。写入时间：2026-11-29 01:00。}
function THolePunch.BeginTransaction(const AId, APeerId: TGUID; ADeadline: UInt64): Boolean;
var
  ATransaction: TTransaction;
begin
  Result := False;
  if IsEqualGUID(AId, TGUID.Empty) or IsEqualGUID(APeerId, TGUID.Empty) or
    IsEqualGUID(APeerId, FLocalId) or FTransactions.ContainsKey(AId) then
    Exit;
  ATransaction := TTransaction.Create;
  try
    ATransaction.FPeerId := APeerId;
    ATransaction.FDeadline := ADeadline;
    ATransaction.FVersion := HOLE_PUNCH_VERSION;
    if CreateGUID(ATransaction.FChallenge) <> 0 then
      Exit;
    FTransactions.Add(AId, ATransaction);
    ATransaction := nil;
    Result := True;
  finally
    ATransaction.Free;
  end;
end;

{作用：取得仍在时窗内的事务。使用位置：收发探测前。
 实现方法：按协商事务标识和期限查找。写入时间：2026-11-29 01:00。}
function THolePunch.ActiveTransaction(const AId: TGUID; ANow: UInt64): TTransaction;
begin
  if not FTransactions.TryGetValue(AId, Result) or (ANow >= Result.FDeadline) then
    Result := nil;
end;

{作用：封装本机身份和待验证挑战。使用位置：创建探测及应答。
 实现方法：按约定生成 Session 0 命令载荷。写入时间：2026-11-29 01:00。}
function THolePunch.MakeFrame(const AId, AChallenge: TGUID; AKind: THolePunchKind;
  AVersion: Byte): TBytes;
var
  AFrame: THolePunchFrame;
begin
  AFrame.Kind := AKind;
  AFrame.Version := AVersion;
  AFrame.TransactionId := AId;
  AFrame.SenderId := FLocalId;
  AFrame.Challenge := AChallenge;
  AFrame.Name := FLocalPeer.Profile.Name;
  Result := EncodeHolePunch(AFrame);
end;

{作用：生成活动事务的探测。使用位置：调用方发送或重试。
 实现方法：同一事务的重试沿用挑战，允许接受对应应答。写入时间：2026-11-29 01:00。}
function THolePunch.MakeProbe(const AId: TGUID; ANow: UInt64): TBytes;
var
  ATransaction: TTransaction;
begin
  Result := nil;
  ATransaction := ActiveTransaction(AId, ANow);
  if not Assigned(ATransaction) then
    Exit;
  Result := MakeFrame(AId, ATransaction.FChallenge, hpProbe, ATransaction.FVersion);
  ATransaction.FProbeIssued := True;
end;

{作用：处理探测或验证应答。使用位置：Session 0 入站分派。
 实现方法：按事务和 Peer 匹配，回包端点来自 UDP 实际来源。
 写入时间：2026-11-29 01:00。}
function THolePunch.HandlePacket(const ABytes: TBytes; const ASource: TPeerEndpoint;
  ANow: UInt64; out AReply: TBytes; out AEndpoint: TPeerEndpoint): THolePunchResult;
var
  AFrame: THolePunchFrame;
  ATransaction: TTransaction;
begin
  Result := hpIgnored;
  AReply := nil;
  AEndpoint := Default(TPeerEndpoint);
  if (ASource.IP = '') or (ASource.Port = 0) or not DecodeHolePunch(ABytes, AFrame) then
    Exit;
  ATransaction := ActiveTransaction(AFrame.TransactionId, ANow);
  if not Assigned(ATransaction) or (ATransaction.FVersion <> AFrame.Version) or
    not IsEqualGUID(ATransaction.FPeerId, AFrame.SenderId) then
    Exit;
  if AFrame.Kind = hpProbe then
  begin
    AReply := MakeFrame(AFrame.TransactionId, AFrame.Challenge, hpReply, AFrame.Version);
    AEndpoint := ASource;
    Exit(hpSendReply);
  end;
  if (AFrame.Kind = hpReply) and ATransaction.FProbeIssued and
    IsEqualGUID(ATransaction.FChallenge, AFrame.Challenge) then
  begin
    AEndpoint := ASource;
    Result := hpEndpointVerified;
  end;
end;

{作用：结束成功或取消的事务。使用位置：调用方已接收事务结果。
 实现方法：移除并释放对应的事务。写入时间：2026-11-29 01:00。}
procedure THolePunch.EndTransaction(const AId: TGUID);
begin
  FTransactions.Remove(AId);
end;

{作用：停止指定 Peer 的候选探测。使用位置：通讯线程完成路径切换。
 实现方法：打洞就地升级时保留当前直连的复核和已验证事务的在途应答。
 写入时间：2026-12-18 22:49。}
procedure THolePunch.CancelPeer(const APeerId: TGUID; AKeepDirect: Boolean);
var
  AId: TGUID;
  ATransaction: TTransaction;
begin
  for AId in FTransactions.Keys.ToArray do
  begin
    ATransaction := FTransactions[AId];
    if IsEqualGUID(ATransaction.FPeerId, APeerId) and
      (not AKeepDirect or (not ATransaction.FVerified and (ATransaction.FDirectInvite.Port = 0))) then
      EndTransaction(AId);
  end;
end;

{作用：回收到期的事务。使用位置：通讯线程打洞轮询。
 实现方法：遍历键快照并按绝对期限删除。写入时间：2026-11-29 01:00。}
procedure THolePunch.Expire(ANow: UInt64);
var
  AId: TGUID;
begin
  for AId in FTransactions.Keys.ToArray do
    if ANow >= FTransactions[AId].FDeadline then
      EndTransaction(AId);
end;

{作用：记录事务关键事件。使用位置：打洞通讯线程。
 实现方法：附上事务、对端、实际端点及探测计数。写入时间：2026-11-29 02:15。}
procedure THolePunch.Trace(const AEvent: string; const AId: TGUID;
  const ATransaction: TTransaction; const AEndpoint: TPeerEndpoint);
begin
  if Assigned(FOnTrace) then
    FOnTrace(Format('%s tx=%s peer=%s endpoint=%s:%d probes_sent=%d probes_received=%d',
      [AEvent, GUIDToString(AId), GUIDToString(ATransaction.FPeerId),
       AEndpoint.IP, AEndpoint.Port, ATransaction.FProbesSent, ATransaction.FProbesReceived]));
end;

{作用：启动带转发兜底的打洞。使用位置：首次直连握手超时。
 实现方法：创建事务，保存候选和转发源，由 Pump 发邀请与探测。
 写入时间：2026-11-29 01:00。}
function THolePunch.StartFlow(const APeerId: TGUID;
  const AServer, ASource, ACandidate, ADirectInvite: TPeerEndpoint;
  const AAlternates: TArray<TPeerEndpoint>;
  ANow, AGeneration: UInt64; const APreferred: TPeerEndpoint): Boolean;
var
  AId: TGUID;
  ATransaction: TTransaction;
begin
  for ATransaction in FTransactions.Values do
    if ATransaction.FStarted and IsEqualGUID(ATransaction.FPeerId, APeerId) and
      (ANow < ATransaction.FDeadline) then
      Exit(False);
  Result := Assigned(FOnSend) and Assigned(FOnCompleted) and (CreateGUID(AId) = 0) and
    BeginTransaction(AId, APeerId, ANow + PUNCH_WINDOW_MS);
  if not Result then
    Exit;
  ATransaction := FTransactions[AId];
  ATransaction.FStarted := True;
  if Assigned(FOnSocket) then
    ATransaction.FLocalSocketId := FOnSocket(AServer, ACandidate);
  ATransaction.FVersion := HOLE_PUNCH_IN_PLACE_VERSION;
  ATransaction.FServer := AServer;
  ATransaction.FDirectInvite := ADirectInvite;
  if (ADirectInvite.Port = 0) and (AServer.Port <> 0) then
  begin
    ATransaction.FReadyUntil := ANow + PUNCH_READY_WAIT_MS;
    ATransaction.FDeadline := ATransaction.FReadyUntil + PUNCH_WINDOW_MS;
  end;
  ATransaction.FSource := ASource;
  ATransaction.FAlternates := AAlternates;
  ATransaction.FGeneration := AGeneration;
  ATransaction.FCandidate := ACandidate;
  ATransaction.FProbeTarget := ACandidate;
  if ADirectInvite.Port <> 0 then
    ATransaction.FProbeTarget := ADirectInvite
  else if (APreferred.Port <> 0) and
    ((APreferred.IP <> ACandidate.IP) or (APreferred.Port <> ACandidate.Port)) then
  begin
    ATransaction.FProbeTarget := APreferred;
    ATransaction.FAlternates := [ACandidate] + ATransaction.FAlternates;
  end;
  Trace('punch.start', AId, ATransaction, ACandidate);
end;

{作用：应用层接收打洞指令。使用位置：Session 0 分派。
 实现方法：中继送达的邀请建事务，直发探测或应答验证真实来源。
 写入时间：2026-11-29 01:00。}
procedure THolePunch.Receive(const AData: ICommData);
var
  AFrame: THolePunchFrame;
  ABytes, AReply: TBytes;
  AEndpoint, AServer, ASource, ACandidate: TPeerEndpoint;
  AGeneration: UInt64;
  ATransaction: TTransaction;
  ANow: UInt64;
begin
  if not Assigned(FOnSend) or not Assigned(FOnCompleted) then
    Exit;
  ABytes := AData.CopyPayload;
  if not DecodeHolePunch(ABytes, AFrame) then
    Exit;
  ANow := GetTickCount64;
  ATransaction := ActiveTransaction(AFrame.TransactionId, ANow);
  if Assigned(ATransaction) and (ATransaction.FLocalSocketId <> 0) and
    (ATransaction.FLocalSocketId <> AData.LocalSocketId) then
    Exit;
  if AFrame.Kind = hpReady then
  begin
    ATransaction := ActiveTransaction(AFrame.TransactionId, ANow);
    if Assigned(ATransaction) and ATransaction.FStarted and
      (ATransaction.FReadyUntil <> 0) and AData.Context.ViaRelay and
      SameRelayEndpoint(ATransaction.FServer, AData.Context.RelayServer) and
      IsEqualGUID(ATransaction.FPeerId, AFrame.SenderId) and
      IsEqualGUID(ATransaction.FChallenge, AFrame.Challenge) then
    begin
      ATransaction.FReadyUntil := 0;
      ATransaction.FDeadline := ANow + PUNCH_WINDOW_MS;
      ATransaction.FNextProbe := ANow;
      Trace('punch.ready_received', AFrame.TransactionId, ATransaction, AData.Endpoint);
    end;
    Exit;
  end;
  if AFrame.Kind = hpOffer then
  begin
    AGeneration := 0;
    if AData.Context.ViaRelay then
    begin
      if Assigned(FOnRelayOfferAllowed) and not FOnRelayOfferAllowed(AFrame.SenderId) then
        Exit;
      AServer := AData.Context.RelayServer;
      ASource := AData.Context.RelaySource;
      ACandidate := AData.Endpoint;
    end
    else if (AFrame.Version <> HOLE_PUNCH_IN_PLACE_VERSION) or not Assigned(FOnDirectInvite) or
      not FOnDirectInvite(AFrame.SenderId, AData.Endpoint, AServer, ASource, ACandidate, AGeneration) then
      Exit;
    if BeginTransaction(AFrame.TransactionId, AFrame.SenderId, ANow + PUNCH_WINDOW_MS) then
    begin
      ATransaction := FTransactions[AFrame.TransactionId];
      ATransaction.FInvited := True;
      ATransaction.FLocalSocketId := AData.LocalSocketId;
      ATransaction.FVersion := AFrame.Version;
      ATransaction.FServer := AServer;
      ATransaction.FSource := ASource;
      ATransaction.FCandidate := ACandidate;
      ATransaction.FGeneration := AGeneration;
      if not AData.Context.ViaRelay then
        ATransaction.FDirectInvite := AData.Endpoint;
      ATransaction.FProbeTarget := AData.Endpoint;
      Trace('punch.offer_received', AFrame.TransactionId, ATransaction, AData.Endpoint);
      if AData.Context.ViaRelay and Assigned(FOnRelayOffer) then
        FOnRelayOffer(AFrame.TransactionId, AFrame.SenderId, AServer, ACandidate);
    end;
    if AData.Context.ViaRelay and (AFrame.Version = HOLE_PUNCH_IN_PLACE_VERSION) then
    begin
      ATransaction := ActiveTransaction(AFrame.TransactionId, ANow);
      if Assigned(ATransaction) and ATransaction.FInvited and
        (ATransaction.FVersion = AFrame.Version) and
        IsEqualGUID(ATransaction.FPeerId, AFrame.SenderId) and
        SameRelayEndpoint(ATransaction.FServer, AServer) and
        SameRelayEndpoint(ATransaction.FCandidate, ACandidate) then
      begin
        if ATransaction.FProbesSent = 0 then
          Trace('punch.ready_sent', AFrame.TransactionId, ATransaction, ACandidate);
        FOnSend(MakeFrame(AFrame.TransactionId, AFrame.Challenge, hpReady, AFrame.Version),
          ACandidate, ASource, AServer, ATransaction.FLocalSocketId);
      end;
    end;
    Exit;
  end;
  if AData.Context.ViaRelay then
    Exit;
  ATransaction := ActiveTransaction(AFrame.TransactionId, ANow);
  if not Assigned(ATransaction) then
    Exit;
  case HandlePacket(ABytes, AData.Endpoint, ANow, AReply, AEndpoint) of
    hpSendReply:
      begin
        Inc(ATransaction.FProbesReceived);
        if (ATransaction.FProbesReceived = 1) or
          (ATransaction.FProbeTarget.IP <> AEndpoint.IP) or
          (ATransaction.FProbeTarget.Port <> AEndpoint.Port) then
          Trace('punch.probe_received', AFrame.TransactionId, ATransaction, AEndpoint);
        ATransaction.FProbeTarget := AEndpoint;
        FOnSend(AReply, AEndpoint, Default(TPeerEndpoint), Default(TPeerEndpoint),
          ATransaction.FLocalSocketId);
      end;
    hpEndpointVerified:
      if not ATransaction.FVerified then
      begin
        ATransaction.FVerified := True;
        Trace('punch.verified', AFrame.TransactionId, ATransaction, AEndpoint);
        if ATransaction.FVersion = HOLE_PUNCH_IN_PLACE_VERSION then
          FOnCompleted(ATransaction.FPeerId, ATransaction.FServer, ATransaction.FSource,
            ATransaction.FCandidate, AEndpoint, ATransaction.FGeneration);
      end;
  end;
end;

{作用：推进邀请、探测及超时。使用位置：通讯所有者轮询。
 实现方法：有界时窗内重试，主动事务超时后交还转发结果。
 写入时间：2026-11-29 01:00。}
procedure THolePunch.Pump(ANow: UInt64);
var
  AId: TGUID;
  ATransaction: TTransaction;
  AAlternate: TPeerEndpoint;
  AProbe, AOffer: TBytes;
begin
  if not Assigned(FOnSend) or not Assigned(FOnCompleted) then
    Exit;
  for AId in FTransactions.Keys.ToArray do
  begin
    if not FTransactions.TryGetValue(AId, ATransaction) then
      Continue;
    if ANow >= ATransaction.FDeadline then
    begin
      if not ATransaction.FVerified then
        Trace('punch.timeout', AId, ATransaction, ATransaction.FProbeTarget);
      if ATransaction.FStarted and not ATransaction.FVerified then
        FOnCompleted(ATransaction.FPeerId, ATransaction.FServer, ATransaction.FSource,
          ATransaction.FCandidate, Default(TPeerEndpoint), ATransaction.FGeneration);
      EndTransaction(AId);
    end
    else if not ATransaction.FVerified and (ANow >= ATransaction.FNextProbe) then
    begin
      if ATransaction.FStarted and (ATransaction.FNextProbe = 0) then
        Trace('punch.offer_sent', AId, ATransaction, ATransaction.FCandidate);
      ATransaction.FNextProbe := ANow + PUNCH_INTERVAL_MS;
      if (ATransaction.FReadyUntil > ANow) and (ATransaction.FNextProbe > ATransaction.FReadyUntil) then
        ATransaction.FNextProbe := ATransaction.FReadyUntil;
      if ATransaction.FStarted then
      begin
        AOffer := MakeFrame(AId, ATransaction.FChallenge, hpOffer, ATransaction.FVersion);
        if ATransaction.FDirectInvite.Port <> 0 then
          FOnSend(AOffer, ATransaction.FDirectInvite, Default(TPeerEndpoint), Default(TPeerEndpoint),
            ATransaction.FLocalSocketId)
        else
          FOnSend(AOffer, ATransaction.FCandidate, ATransaction.FSource, ATransaction.FServer,
            ATransaction.FLocalSocketId);
      end;
      if ATransaction.FReadyUntil > ANow then
        Continue;
      if ATransaction.FReadyUntil <> 0 then
      begin
        ATransaction.FReadyUntil := 0;
        Trace('punch.ready_timeout', AId, ATransaction, ATransaction.FCandidate);
      end;
      if ATransaction.FProbesSent = 0 then
        Trace('punch.probe_sent', AId, ATransaction, ATransaction.FProbeTarget);
      Inc(ATransaction.FProbesSent);
      AProbe := MakeProbe(AId, ANow);
      FOnSend(AProbe, ATransaction.FProbeTarget, Default(TPeerEndpoint), Default(TPeerEndpoint),
        ATransaction.FLocalSocketId);
      if ATransaction.FProbesReceived = 0 then
        for AAlternate in ATransaction.FAlternates do
          FOnSend(AProbe, AAlternate, Default(TPeerEndpoint), Default(TPeerEndpoint),
            ATransaction.FLocalSocketId);
    end;
  end;
end;


{作用：检查仍在使用的打洞路径。使用位置：通信线程回收端口前。
  实现方法：检查当前事务的固定标识。写入时间：2026-12-29 11:31。}
function THolePunch.UsesSocket(AId: Cardinal): Boolean;
var
  ATransaction: TTransaction;
begin
  for ATransaction in FTransactions.Values do
    if ATransaction.FLocalSocketId = AId then
      Exit(True);
  Result := False;
end;

{作用：取消由旧中继建立的打洞事务。使用位置：通讯所有者切换转发端点。
 实现方法：直接清空事务，避免旧公网映射被回退路径复用。写入时间：2026-12-07 03:48。}
procedure THolePunch.Reset;
begin
  FTransactions.Clear;
end;

{作用：读取指定 Peer 正在进行的打洞方向。
 使用位置：通讯所有者生成好友资料快照。
 实现方法：只查看已启动或已受理且尚未验证、未到期的事务，同时进行时优先显示对方的邀请。
 写入时间：2026-12-14 02:20。}
function THolePunch.PeerActivity(const APeerId: TGUID; ANow: UInt64): THolePunchActivity;
var
  ATransaction: TTransaction;
begin
  Result := hpaNone;
  for ATransaction in FTransactions.Values do
    if (ANow < ATransaction.FDeadline) and not ATransaction.FVerified and
      IsEqualGUID(ATransaction.FPeerId, APeerId) then
    begin
      if ATransaction.FInvited then
        Exit(hpaInvited);
      if ATransaction.FStarted then
        Result := hpaInitiating;
    end;
end;

end.
