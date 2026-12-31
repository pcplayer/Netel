unit P2P.PeerDiscovery.Service;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.FirebirdStore, P2P.PeerDiscovery.Intf;

type
  TPeerDiscoveryDirectory = class
  private type
    TObservation = record
      Value: TWanPeerObservation;
      AtTick, Generation: UInt64;
    end;
  private
    FObservations: TDictionary<string, TObservation>;
    FEntries: TWanPeerEndpoints;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Observe(const APeerId, ABootId, AIP: string; APort: Word;
      AGeneration: UInt64 = 0);
    function RecentPeer(const APeerId: string; AGeneration: UInt64 = 0): TWanPeerObservation;
    procedure Publish(const AEntries: TWanPeerEndpoints);
    function Snapshot: TWanPeerEndpoints;
  end;

  TLanWanEntry = record
    Peer: TWanDirectPeer;
    ObservedAt: UInt64;
  end;

  TLanDirectoryCaller = record
    PeerId: string;
    Proof: UInt64;
  end;

  TLanWanDirectory = class
  private
    FAllowed: TArray<TLanDirectoryCaller>;
    FEntries: TArray<TLanWanEntry>;
  public
    procedure Publish(const AAllowed: TArray<TLanDirectoryCaller>; const AEntries: TArray<TLanWanEntry>);
    function ReadFor(const APeerId: string; AProof: UInt64; out AEntries: TArray<TLanWanEntry>): Boolean;
  end;

  TLanPeerDiscoveryService = class(TInterfacedObject, ILanPeerDiscoveryService)
  private
    FEntries: TArray<TLanWanEntry>;
  public
    constructor Create(const AEntries: TArray<TLanWanEntry>);
    function WanDirectPeers(const ATargetPeerId, AAfterPeerId: string): TWanDirectPeersPage;
  end;

  TPeerDiscoveryService = class(TInterfacedObject, IPeerDiscoveryService)
  private
    FDirectory: TWanPeerEndpoints;
    FRelayEnabled: Boolean;
    FObservations: TPeerDiscoveryDirectory;
    FCheckPeer: TDirectoryPeerCheck;
  public
    class function BuildDirectory(const APeers: TArray<TStoredPeer>;
      const ALocalId: TGUID): TWanPeerEndpoints; static;
    constructor Create(const ADirectory: TWanPeerEndpoints; ARelayEnabled: Boolean = False;
      AObservations: TPeerDiscoveryDirectory = nil; ACheckPeer: TDirectoryPeerCheck = nil);
    function SupportsRelay: Boolean;
    function RecentPeer(const APeerId: string): TWanPeerObservation;
    function PeerList(AOffset: Integer): TWanPeerEndpoints;
    function FindPeer(const APeerId: string): TWanPeerEndpoints;
    function ResolvePeer(const APeerId, ASourceId: string): TWanPeerRoute;
  end;

implementation

uses
  System.Math, IdGlobal, Winapi.Windows, P2P.Json;

{作用：建立内存 WAN 观察表。使用位置：目录服务启动。
 实现方法：观察记录与磁盘历史分开保存。写入时间：2026-12-12 22:19。}
constructor TPeerDiscoveryDirectory.Create;
begin
  inherited;
  FObservations := TDictionary<string, TObservation>.Create;
end;

{作用：销毁内存 WAN 观察表。使用位置：RPC 工作线程停止后。
 实现方法：释放目录持有的字典。写入时间：2026-12-12 22:19。}
destructor TPeerDiscoveryDirectory.Destroy;
begin
  FObservations.Free;
  inherited;
end;

{作用：登记当前实际直收 WAN 映射。使用位置：Stable 握手与心跳观察。
 实现方法：按 GUID 替换或续租观察值。写入时间：2026-12-12 22:19。}
procedure TPeerDiscoveryDirectory.Observe(const APeerId, ABootId, AIP: string;
  APort: Word; AGeneration: UInt64);
var
  ARecord: TObservation;
begin
  ARecord.Value.IP := AIP;
  ARecord.Value.Port := APort;
  ARecord.Value.BootId := ABootId;
  ARecord.Value.AgeMs := 0;
  ARecord.AtTick := GetTickCount64;
  ARecord.Generation := AGeneration;
  TMonitor.Enter(Self);
  try
    FObservations.AddOrSetValue(APeerId, ARecord);
  finally
    TMonitor.Exit(Self);
  end;
end;

{作用：读取仍有效的 WAN 观察。使用位置：目录 RecentPeer RPC。
 实现方法：返回实际观察端点、启动代次与毫秒年龄。写入时间：2026-12-12 22:19。}
function TPeerDiscoveryDirectory.RecentPeer(const APeerId: string;
  AGeneration: UInt64): TWanPeerObservation;
var
  ARecord: TObservation;
  AAge: UInt64;
begin
  Result := Default(TWanPeerObservation);
  TMonitor.Enter(Self);
  try
    if not FObservations.TryGetValue(UpperCase(APeerId), ARecord) or
      ((AGeneration <> 0) and (ARecord.Generation <> AGeneration)) then
      Exit;
    AAge := GetTickCount64 - ARecord.AtTick;
    if AAge > WAN_DIRECT_OBSERVATION_MS then
      Exit;
    Result := ARecord.Value;
    Result.AgeMs := Integer(AAge);
  finally
    TMonitor.Exit(Self);
  end;
end;

{作用：发布新的广域网目录。使用位置：通讯所有者线程完成读库后。
 实现方法：在锁内替换数组引用，既有请求继续持有原快照。写入时间：2026-11-25 16:30。}
procedure TPeerDiscoveryDirectory.Publish(const AEntries: TWanPeerEndpoints);
begin
  TMonitor.Enter(Self);
  try
    FEntries := AEntries;
  finally
    TMonitor.Exit(Self);
  end;
end;

{作用：取得当前只读目录。使用位置：RPC 工作线程创建服务时。
 实现方法：在锁内复制数组引用。写入时间：2026-11-25 16:30。}
function TPeerDiscoveryDirectory.Snapshot: TWanPeerEndpoints;
begin
  TMonitor.Enter(Self);
  try
    Result := FEntries;
  finally
    TMonitor.Exit(Self);
  end;
end;

{作用：构建广域网目录。
 使用位置：应用启动及 WAN 端点更新后。
 实现方法：按数据库顺序复制有效 WAN 端点，不读取 LAN 字段。
 写入时间：2026-11-25 16:00。}
class function TPeerDiscoveryService.BuildDirectory(const APeers: TArray<TStoredPeer>;
  const ALocalId: TGUID): TWanPeerEndpoints;
var
  APeer: TStoredPeer;
  ACount: Integer;
begin
  SetLength(Result, Length(APeers));
  ACount := 0;
  for APeer in APeers do
  begin
    if IsEqualGUID(APeer.Id, ALocalId) or IsEqualGUID(APeer.Id, TGUID.Empty) or
      (APeer.Wan.Port = 0) or (APeer.Wan.IP = '') or
      (APeer.Wan.IP = '0.0.0.0') or (APeer.Wan.IP = '255.255.255.255') or
      (MakeCanonicalIPv4Address(APeer.Wan.IP) <> APeer.Wan.IP) then
      Continue;
    Result[ACount].PeerId := GUIDToString(APeer.Id);
    Result[ACount].IP := APeer.Wan.IP;
    Result[ACount].Port := APeer.Wan.Port;
    Inc(ACount);
  end;
  SetLength(Result, ACount);
end;

{作用：发布可查询的 LAN 节点和 WAN 直连端点。使用位置：通讯所有者。
 实现方法：原子交接同一版快照，调用方保留不可变数组。写入时间：2026-12-13 00:20。}
procedure TLanWanDirectory.Publish(const AAllowed: TArray<TLanDirectoryCaller>;
  const AEntries: TArray<TLanWanEntry>);
begin
  TMonitor.Enter(Self);
  try
    FAllowed := AAllowed;
    FEntries := AEntries;
  finally
    TMonitor.Exit(Self);
  end;
end;

{作用：按调用方身份读取 LAN 服务快照。使用位置：RPC 实例工厂。
 实现方法：在同一把锁内核对授权并获取值快照。写入时间：2026-12-13 00:20。}
function TLanWanDirectory.ReadFor(const APeerId: string; AProof: UInt64;
  out AEntries: TArray<TLanWanEntry>): Boolean;
var
  AAllowedPeer: TLanDirectoryCaller;
begin
  AEntries := nil;
  TMonitor.Enter(Self);
  try
    for AAllowedPeer in FAllowed do
      if (AProof <> 0) and (AAllowedPeer.Proof = AProof) and SameText(AAllowedPeer.PeerId, APeerId) then
      begin
        AEntries := FEntries;
        Exit(True);
      end;
  finally
    TMonitor.Exit(Self);
  end;
  Result := False;
end;

{作用：为已获许可的请求建立 LAN 目录代理。使用位置：RPC 工作线程。
 实现方法：持有只读端点快照。写入时间：2026-12-13 00:20。}
constructor TLanPeerDiscoveryService.Create(const AEntries: TArray<TLanWanEntry>);
begin
  inherited Create;
  FEntries := AEntries;
end;

{作用：按 GUID 查找或分页读取近期实测 WAN 端点。使用位置：LAN Session 0 RPC。
 实现方法：验证 GUID，按已排序的快照过滤过期项并限制页长。写入时间：2026-12-13 00:20。}
function TLanPeerDiscoveryService.WanDirectPeers(const ATargetPeerId,
  AAfterPeerId: string): TWanDirectPeersPage;
var
  AEntry: TLanWanEntry;
  ANow, AAge: UInt64;
  ARow: TWanDirectPeer;
begin
  Result := Default(TWanDirectPeersPage);
  if ((ATargetPeerId <> '') and ((AAfterPeerId <> '') or
    not ValidId(ATargetPeerId))) or
    ((AAfterPeerId <> '') and not ValidId(AAfterPeerId)) then
    raise EArgumentException.Create('Invalid Peer GUID or cursor');
  ANow := GetTickCount64;
  for AEntry in FEntries do
  begin
    if ((ATargetPeerId <> '') and not SameText(ATargetPeerId, AEntry.Peer.PeerId)) or
      ((AAfterPeerId <> '') and (CompareText(AEntry.Peer.PeerId, AAfterPeerId) <= 0)) then
      Continue;
    if AEntry.ObservedAt > ANow then
      Continue;
    AAge := ANow - AEntry.ObservedAt;
    if AAge > WAN_DIRECT_OBSERVATION_MS then
      Continue;
    if Length(Result.Rows) = PEER_LIST_PAGE_SIZE then
    begin
      Result.NextPeerId := Result.Rows[High(Result.Rows)].PeerId;
      Exit;
    end;
    ARow := AEntry.Peer;
    ARow.AgeMs := Integer(AAge);
    Result.Rows := Result.Rows + [ARow];
    if ATargetPeerId <> '' then
      Exit;
  end;
end;

{作用：建立独立的 RPC 服务实例。
 使用位置：RPC 工作线程的实例工厂。
 实现方法：持有由宿主发布的只读目录引用。
 写入时间：2026-11-25 16:00。}
constructor TPeerDiscoveryService.Create(const ADirectory: TWanPeerEndpoints;
  ARelayEnabled: Boolean; AObservations: TPeerDiscoveryDirectory; ACheckPeer: TDirectoryPeerCheck);
begin
  inherited Create;
  FDirectory := ADirectory;
  FRelayEnabled := ARelayEnabled;
  FObservations := AObservations;
  FCheckPeer := ACheckPeer;
end;

{作用：声明节点提供的转发能力。使用位置：发现端口验证 RPC。
 实现方法：目录 RPC 注册本身证明目录已启用，再返回转发服务的启动配置。
 写入时间：2026-12-07 03:48。}
function TPeerDiscoveryService.SupportsRelay: Boolean;
begin
  Result := FRelayEnabled;
end;

{作用：提供与历史端点独立的近期登记。使用位置：新版客户端按 GUID 查询。
 实现方法：沿用既有请求准入，从宿主读取仍有效的观察。写入时间：2026-12-12 22:19。}
function TPeerDiscoveryService.RecentPeer(const APeerId: string): TWanPeerObservation;
begin
  Result := Default(TWanPeerObservation);
  if Assigned(FObservations) then
    Result := FObservations.RecentPeer(APeerId);
end;

{作用：取得当前可用的双方映射。使用位置：自动按 GUID 寻址的目录 RPC。
 实现方法：仅对本目录所知端点复核。无即时直收应答时只返回直连候选。
 写入时间：2026-12-31 16:30。}
function TPeerDiscoveryService.ResolvePeer(const APeerId, ASourceId: string): TWanPeerRoute;
var
  AEntries: TWanPeerEndpoints;
begin
  Result := Default(TWanPeerRoute);
  AEntries := FindPeer(APeerId);
  if Length(AEntries) <> 1 then
    Exit;
  Result.Target := AEntries[0];
  if not Assigned(FCheckPeer) or (Result.Target.Port < 1) or (Result.Target.Port > High(Word)) then
    Exit;
  Result.TargetBootId := FCheckPeer(Result.Target.PeerId, Result.Target.IP, Result.Target.Port, True);
  if (Result.TargetBootId = '') or not FRelayEnabled or SameText(APeerId, ASourceId) then
    Exit;
  AEntries := FindPeer(ASourceId);
  if (Length(AEntries) = 1) and (AEntries[0].Port >= 1) and (AEntries[0].Port <= High(Word)) and
    (FCheckPeer(AEntries[0].PeerId, AEntries[0].IP, AEntries[0].Port, False) <> '') then
    Result.Source := AEntries[0];
end;

{作用：读取一页广域网端点。
 使用位置：Session 0 RPC 请求。
 实现方法：检查偏移并复制有界的目录区间。
 写入时间：2026-11-25 16:00。}
function TPeerDiscoveryService.PeerList(AOffset: Integer): TWanPeerEndpoints;
begin
  if AOffset < 0 then
    raise EArgumentOutOfRangeException.Create('PeerList offset must be nonnegative');
  if AOffset >= Length(FDirectory) then
    Exit(nil);
  Result := Copy(FDirectory, AOffset,
    Min(PEER_LIST_PAGE_SIZE, Length(FDirectory) - AOffset));
end;

{作用：查询指定 GUID 的 WAN 端点。使用位置：Session 0 RPC。
 实现方法：在当前目录中匹配 GUID，返回零条或一条。写入时间：2026-11-28 17:30。}
function TPeerDiscoveryService.FindPeer(const APeerId: string): TWanPeerEndpoints;
var
  AEntry: TWanPeerEndpoint;
  ARecent: TWanPeerObservation;
begin
  ARecent := RecentPeer(APeerId);
  for AEntry in FDirectory do
    if SameText(AEntry.PeerId, APeerId) then
    begin
      SetLength(Result, 1);
      Result[0] := AEntry;
      if ARecent.Port <> 0 then
      begin
        Result[0].IP := ARecent.IP;
        Result[0].Port := ARecent.Port;
      end;
      Exit;
    end;
  Result := nil;
  if ARecent.Port <> 0 then
  begin
    SetLength(Result, 1);
    Result[0].PeerId := UpperCase(APeerId);
    Result[0].IP := ARecent.IP;
    Result[0].Port := ARecent.Port;
  end;
end;

end.
