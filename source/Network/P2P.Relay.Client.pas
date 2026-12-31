unit P2P.Relay.Client;

interface

uses
  System.Generics.Collections, P2P.Comm.Intf, P2P.Relay.Protocol, P2P.Relay.Server;

type
  TRelayClient = class(TInterfacedObject, ICommSender, ICommReceiver)
  private type
    TRoute = record
      Header: TRelayHeader;
      Id: UInt64;
      Server, Direct: TPeerEndpoint;
    end;
  private
    FPool: ICommDataPool;
    FServer: TRelayServer;
    FRelay, FConfiguredRelay, FStaticPeer: TPeerEndpoint;
    FStaticHeader: TRelayHeader;
    FRoutes: TDictionary<string, TRoute>;
    FNextRouteId: UInt64;
    FDirectPeers: TDictionary<string, Boolean>;
    FPermitted: TDictionary<string, Boolean>;
    function FindRoute(const APeer: TPeerEndpoint; out ARoute: TRoute): Boolean;
    function AcceptRelay(const AServer, APeer: TPeerEndpoint): Boolean;
    function RememberRoute(const APeer: TPeerEndpoint; const AHeader: TRelayHeader; const ARelay: TPeerEndpoint): UInt64;
  public
    SendOutPin: ICommSender;
    ReceiveOutPin: ICommReceiver;
    constructor Create(const APool: ICommDataPool; AServe: Boolean;
      const ARelay, ASource, APeer: TPeerEndpoint);
    destructor Destroy; override;
    function RelayEndpoint: TPeerEndpoint;
    procedure SetRelayEndpoint(const ARelay: TPeerEndpoint);
    procedure SetRoute(const ASource, APeer: TPeerEndpoint); overload;
    procedure SetRoute(const AServer, ASource, APeer: TPeerEndpoint); overload;
    function BindRoute(const AServer, ASource, APeer: TPeerEndpoint; AExpected: UInt64): UInt64;
    procedure SetPermittedRelays(const AServers: TArray<TPeerEndpoint>);
    function SwitchToDirect(const APeer, AVerified: TPeerEndpoint;
      ARouteId: UInt64): Boolean;
    function RestoreRelay(const APeer: TPeerEndpoint; ARouteId: UInt64): Boolean;
    function RouteId(const APeer: TPeerEndpoint): UInt64;
    function ReleaseRoute(const APeer: TPeerEndpoint; ARouteId: UInt64): Boolean;
    procedure ForgetDirect(const APeer: TPeerEndpoint);
    function RemoveRoute(const APeer: TPeerEndpoint): Boolean;
    procedure SelectDirectPeer(const APeer: TPeerEndpoint);
    function HasRoute(const APeer: TPeerEndpoint): Boolean;
    function HasRelayBinding(const APeer: TPeerEndpoint): Boolean;
    function ReadRelayBinding(const APeer: TPeerEndpoint; out AServer, ASource: TPeerEndpoint): Boolean;
    function IsRouteServer(const APeer, AServer: TPeerEndpoint): Boolean;
    procedure Send(const AData: ICommData);
    procedure Receive(const AData: ICommData);
  end;

implementation

uses
  System.SysUtils, P2P.Protocol, P2P.HolePunch.Protocol, P2P.SuperNode.Protocol;

{作用：识别独立验证的转发回执。使用位置：UDP 转发解封入口。
 实现方法：只放行定长 Session 0 回执，由验证器检查活动轮次与实际服务地址。
 写入时间：2026-12-13 13:35。}
function IsSuperNodeTestReturn(const AData: ICommData): Boolean;
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
  AHeader: TConnectionHeader;
  AProbe: TSuperNodeProbe;
begin
  AData.BorrowPayload(ABytes, AOffset, ACount);
  Inc(AOffset, SizeOf(TRelayHeader));
  Dec(ACount, SizeOf(TRelayHeader));
  if ACount <> SizeOf(AHeader) + 1 + SizeOf(AProbe) then
    Exit(False);
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  Inc(AOffset, SizeOf(AHeader));
  Result := (AHeader.Version = ProtocolVersion) and
    (AHeader.Kind = HOLE_PUNCH_CONNECTION_KIND) and (AHeader.Target = 0) and
    (ABytes[AOffset] = 0) and
    ReadSuperNodeProbe(ABytes, AOffset + 1, SizeOf(AProbe), AProbe) and
    (AProbe.Kind = spForwarded);
end;

{作用：初始化转发接线。使用位置：通讯栈组装。实现方法：保存客户端路由并按配置创建服务。
 写入时间：2026-11-28 12:00。}
constructor TRelayClient.Create(const APool: ICommDataPool; AServe: Boolean;
  const ARelay, ASource, APeer: TPeerEndpoint);
begin
  inherited Create;
  FPool := APool;
  FRoutes := TDictionary<string, TRoute>.Create;
  FDirectPeers := TDictionary<string, Boolean>.Create;
  FPermitted := TDictionary<string, Boolean>.Create;
  FRelay := ARelay;
  FConfiguredRelay := ARelay;
  if (FRelay.IP <> '') and (ASource.IP <> '') and (APeer.IP <> '') and
    (ASource.Port <> 0) and (APeer.Port <> 0) then
  begin
    FStaticPeer := APeer;
    FStaticHeader := RelayHeader(ASource, APeer);
    RememberRoute(APeer, FStaticHeader, ARelay);
  end;
  if AServe then
    FServer := TRelayServer.Create;
end;

{作用：释放转发服务。使用位置：通讯栈关闭。实现方法：释放本节点所属对象。
 写入时间：2026-11-28 12:00。}
destructor TRelayClient.Destroy;
begin
  FServer.Free;
  FPermitted.Free;
  FDirectPeers.Free;
  FRoutes.Free;
  inherited Destroy;
end;

{作用：查找对端的回程或显式出站路由。使用位置：连接发送线程。
 实现方法：短暂锁定路由表并复制头，释放锁后再封包和下交。写入时间：2026-11-28 12:00。}
function TRelayClient.FindRoute(const APeer: TPeerEndpoint; out ARoute: TRoute): Boolean;
begin
  TMonitor.Enter(FRoutes);
  try
    Result := FRoutes.TryGetValue(APeer.IP + ':' + IntToStr(APeer.Port), ARoute);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：登记对端路由。使用位置：初始化或收到中继转来的握手时。
 实现方法：以对端端点保存头的值副本，使用与发送查找相同的锁。写入时间：2026-11-28 12:00。}
function TRelayClient.RememberRoute(const APeer: TPeerEndpoint; const AHeader: TRelayHeader; const ARelay: TPeerEndpoint): UInt64;
var
  AKey: string;
  ARoute: TRoute;
begin
  AKey := APeer.IP + ':' + IntToStr(APeer.Port);
  TMonitor.Enter(FRoutes);
  try
    if FDirectPeers.ContainsKey(AKey) then
      Exit(0);
    if FRoutes.TryGetValue(AKey, ARoute) and SameRelayEndpoint(ARoute.Server, ARelay) and
      CompareMem(@ARoute.Header, @AHeader, SizeOf(AHeader)) then
      Exit(ARoute.Id);
    ARoute := Default(TRoute);
    Inc(FNextRouteId);
    ARoute.Id := FNextRouteId;
    ARoute.Header := AHeader;
    ARoute.Server := ARelay;
    FRoutes.AddOrSetValue(AKey, ARoute);
    Result := ARoute.Id;
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：取得实际转发端点。使用位置：UDP 收发。
 实现方法：用路由锁复制端点。写入时间：2026-12-07 03:48。}
function TRelayClient.RelayEndpoint: TPeerEndpoint;
begin
  TMonitor.Enter(FRoutes);
  try
    Result := FRelay;
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：切换实际转发端点。使用位置：通讯所有者确认或释放发现节点。
 实现方法：同锁切换端点和清理旧映射，配置静态路由只用于原端点。
 写入时间：2026-12-07 03:48。}
procedure TRelayClient.SetRelayEndpoint(const ARelay: TPeerEndpoint);
begin
  TMonitor.Enter(FRoutes);
  try
    if SameRelayEndpoint(FRelay, ARelay) then
      Exit;
    FRelay := ARelay;
    if (FStaticPeer.Port <> 0) and SameRelayEndpoint(ARelay, FConfiguredRelay) then
      RememberRoute(FStaticPeer, FStaticHeader, ARelay);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：为指定对端启用中继。使用位置：主动直连超时后。
 实现方法：登记源与目的端点对应的转发头。写入时间：2026-11-28 12:00。}
procedure TRelayClient.SetRoute(const ASource, APeer: TPeerEndpoint);
begin
  RememberRoute(APeer, RelayHeader(ASource, APeer), RelayEndpoint);
end;

{作用：启用指定中继上观察到的双方映射。使用位置：目录查询建立可用路径。
 实现方法：将实际中继端点保存在该逻辑对端的路由中。写入时间：2026-12-12 16:50。}
procedure TRelayClient.SetRoute(const AServer, ASource, APeer: TPeerEndpoint);
begin
  RememberRoute(APeer, RelayHeader(ASource, APeer), AServer);
end;

{作用：有条件登记本次转发。使用位置：Worker 从普通直连进入转发。
 实现方法：同一把路由锁内检查原编号和静态路由，交还本次实际取得的编号。
 写入时间：2026-12-31 20:50。}
function TRelayClient.BindRoute(const AServer, ASource, APeer: TPeerEndpoint;
  AExpected: UInt64): UInt64;
var
  ARoute: TRoute;
  AHeader: TRelayHeader;
begin
  Result := 0;
  AHeader := RelayHeader(ASource, APeer);
  TMonitor.Enter(FRoutes);
  try
    if FindRoute(APeer, ARoute) then
    begin
      if (ARoute.Id <> AExpected) or (ARoute.Direct.Port <> 0) then
        Exit;
      if SameRelayEndpoint(APeer, FStaticPeer) and
        (not SameRelayEndpoint(ARoute.Server, AServer) or
        not CompareMem(@ARoute.Header, @AHeader, SizeOf(AHeader))) then
        Exit;
    end
    else if AExpected <> 0 then
      Exit;
    Result := RememberRoute(APeer, AHeader, AServer);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：允许已验证的目录节点转发报文。使用位置：通讯线程维护超级节点连接。
 实现方法：短锁内按服务器地址登记。写入时间：2026-12-12 16:50。}
procedure TRelayClient.SetPermittedRelays(const AServers: TArray<TPeerEndpoint>);
var
  AServer: TPeerEndpoint;
begin
  TMonitor.Enter(FRoutes);
  try
    FPermitted.Clear;
    for AServer in AServers do
      FPermitted.AddOrSetValue(AServer.IP + ':' + IntToStr(AServer.Port), True);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：验证中继报文的实际 UDP 来源。使用位置：UDP 接收入口。
 实现方法：现有对端固定使用已选中继，新对端可从已准入服务器建立路径。
 写入时间：2026-12-12 16:50。}
function TRelayClient.AcceptRelay(const AServer, APeer: TPeerEndpoint): Boolean;
var
  ARoute: TRoute;
  AKey: string;
begin
  AKey := APeer.IP + ':' + IntToStr(APeer.Port);
  TMonitor.Enter(FRoutes);
  try
    if FDirectPeers.ContainsKey(AKey) then
      Exit(False);
    if FRoutes.TryGetValue(AKey, ARoute) then
      Exit(SameRelayEndpoint(AServer, ARoute.Server));
    Result := SameRelayEndpoint(AServer, FRelay) or
      FPermitted.ContainsKey(AServer.IP + ':' + IntToStr(AServer.Port));
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：保护已选普通直连的 UDP 出口。使用位置：Stable 提交 LAN 或 WAN 直连。
 实现方法：与路由登记、入站中继判断使用同一锁，原连接关闭时撤销。
 写入时间：2026-12-18 22:49。}
procedure TRelayClient.SelectDirectPeer(const APeer: TPeerEndpoint);
var
  AKey: string;
begin
  AKey := APeer.IP + ':' + IntToStr(APeer.Port);
  TMonitor.Enter(FRoutes);
  try
    FDirectPeers.AddOrSetValue(AKey, True);
    FRoutes.Remove(AKey);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：切换同一逻辑连接的出口。使用位置：有效直连打洞结果。
 实现方法：更新实际 UDP 目标，保留原转发参数用于恢复。写入时间：2026-12-12 16:50。}
function TRelayClient.SwitchToDirect(const APeer, AVerified: TPeerEndpoint;
  ARouteId: UInt64): Boolean;
var
  AKey: string;
  ARoute: TRoute;
begin
  AKey := APeer.IP + ':' + IntToStr(APeer.Port);
  TMonitor.Enter(FRoutes);
  try
    Result := (ARouteId <> 0) and FRoutes.TryGetValue(AKey, ARoute) and (ARoute.Id = ARouteId);
    if Result then
    begin
      ARoute.Direct := AVerified;
      FRoutes[AKey] := ARoute;
    end;
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：恢复原中继。使用位置：直连路由退化后的检查。
 实现方法：清除直发覆盖地址并使用保留的中继。写入时间：2026-12-12 16:50。}
function TRelayClient.RestoreRelay(const APeer: TPeerEndpoint; ARouteId: UInt64): Boolean;
var
  ARoute: TRoute;
begin
  Result := FindRoute(APeer, ARoute) and (ARoute.Direct.Port <> 0) and
    SwitchToDirect(APeer, Default(TPeerEndpoint), ARouteId);
end;

{作用：取得当前转发绑定编号。使用位置：握手和原地升级。
 实现方法：在路由锁内取得快照。写入时间：2026-12-31 20:06。}
function TRelayClient.RouteId(const APeer: TPeerEndpoint): UInt64;
var
  ARoute: TRoute;
begin
  if FindRoute(APeer, ARoute) then
    Exit(ARoute.Id);
  Result := 0;
end;

{作用：仅回收握手实际使用的映射。使用位置：通讯线程结算尝试。
 实现方法：比较绑定编号，保留新回程及显式路由。写入时间：2026-12-31 20:06。}
function TRelayClient.ReleaseRoute(const APeer: TPeerEndpoint; ARouteId: UInt64): Boolean;
var
  AKey: string;
  ARoute: TRoute;
begin
  AKey := APeer.IP + ':' + IntToStr(APeer.Port);
  TMonitor.Enter(FRoutes);
  try
    Result := (ARouteId <> 0) and FRoutes.TryGetValue(AKey, ARoute) and
      (ARoute.Id = ARouteId) and not (SameRelayEndpoint(APeer, FStaticPeer) and
      SameRelayEndpoint(ARoute.Server, FConfiguredRelay));
    if Result then
      FRoutes.Remove(AKey);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：清除失效直连标记。使用位置：主路径确认丢失。
 实现方法：只释放直连准入限制，保留刚到达的回程。写入时间：2026-12-31 20:06。}
procedure TRelayClient.ForgetDirect(const APeer: TPeerEndpoint);
begin
  TMonitor.Enter(FRoutes);
  try
    FDirectPeers.Remove(APeer.IP + ':' + IntToStr(APeer.Port));
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：清除对应端点的转发路由。使用位置：通讯所有者回收连接。
 实现方法：短锁内查找并移除表项。写入时间：2026-11-28 12:00。}
function TRelayClient.RemoveRoute(const APeer: TPeerEndpoint): Boolean;
var
  AKey: string;
begin
  AKey := APeer.IP + ':' + IntToStr(APeer.Port);
  TMonitor.Enter(FRoutes);
  try
    Result := FRoutes.ContainsKey(AKey);
    FRoutes.Remove(AKey);
    FDirectPeers.Remove(AKey);
  finally
    TMonitor.Exit(FRoutes);
  end;
end;

{作用：报告当前端点是否走中继。使用位置：生成联系人界面快照。
 实现方法：复用发送路径的路由查询。写入时间：2026-11-29 00:00。}
function TRelayClient.HasRoute(const APeer: TPeerEndpoint): Boolean;
var
  ARoute: TRoute;
begin
  Result := FindRoute(APeer, ARoute) and (ARoute.Direct.Port = 0);
end;

{作用：判断逻辑端点是否仍绑定原中继。使用位置：目录节点的直接路径检查。
 实现方法：只查询现有路由，直连覆盖也保留绑定。写入时间：2026-12-12 22:21。}
function TRelayClient.HasRelayBinding(const APeer: TPeerEndpoint): Boolean;
var
  ARoute: TRoute;
begin
  Result := FindRoute(APeer, ARoute);
end;

{作用：读取现有转发路径的服务器和本机映射。使用位置：恢复后台直连探测。
 实现方法：从路由快照复制服务器和中继头中的来源端点。写入时间：2026-12-13 00:20。}
function TRelayClient.ReadRelayBinding(const APeer: TPeerEndpoint;
  out AServer, ASource: TPeerEndpoint): Boolean;
var
  ARoute: TRoute;
begin
  Result := FindRoute(APeer, ARoute) and (ARoute.Direct.Port = 0);
  if Result then
  begin
    AServer := ARoute.Server;
    ASource := P2P.Relay.Protocol.RelayEndpoint(ARoute.Header.SrcIP,
      ARoute.Header.SrcPort[0], ARoute.Header.SrcPort[1]);
  end;
end;

{作用：核对路由所绑定的服务器。使用位置：核验打洞结果。
 实现方法：比较当前路由快照中的实际服务器。写入时间：2026-12-12 16:50。}
function TRelayClient.IsRouteServer(const APeer, AServer: TPeerEndpoint): Boolean;
var
  ARoute: TRoute;
begin
  Result := FindRoute(APeer, ARoute) and SameRelayEndpoint(ARoute.Server, AServer);
end;

{作用：发出底层数据报。使用位置：Stable 下行 PIN。
 实现方法：仅为存在转发路由的对端封装外层头，其他报文直接下交。写入时间：2026-11-28 12:00。}
procedure TRelayClient.Send(const AData: ICommData);
var
  ABytes, APacket: TBytes;
  ASize: Integer;
  AForward: ICommData;
  AHeader: TRelayHeader;
  AContext: TCommContext;
  ARelay: TPeerEndpoint;
  ARoute: TRoute;
begin
  AContext := AData.Context;
  if AContext.BeforeConnection and (AContext.RelaySource.IP <> '') then
  begin
    ARelay := AContext.RelayServer;
    if ARelay.Port = 0 then
      Exit;
    AHeader := RelayHeader(AContext.RelaySource, AData.Endpoint);
  end
  else
  begin
    if AContext.BeforeConnection or not FindRoute(AData.Endpoint, ARoute) then
    begin
      SendOutPin.Send(AData);
      Exit;
    end;
    if ARoute.Direct.Port <> 0 then
    begin
      AData.Endpoint := ARoute.Direct;
      SendOutPin.Send(AData);
      Exit;
    end;
    AHeader := ARoute.Header;
    ARelay := ARoute.Server;
  end;
  AData.BorrowDatagram(ABytes, ASize);
  SetLength(APacket, SizeOf(AHeader) + ASize);
  Move(AHeader, APacket[0], SizeOf(AHeader));
  if ASize > 0 then
    Move(ABytes[0], APacket[SizeOf(AHeader)], ASize);
  AForward := FPool.Acquire;
  AForward.SharePayload(APacket);
  AForward.Endpoint := ARelay;
  AForward.LocalSocketId := AData.LocalSocketId;
  if AContext.RealtimeDatagram then
    AForward.Context := AContext;
  SendOutPin.Send(AForward);
  if AContext.RealtimeDatagram then
    AData.DeliveryAccepted := AForward.DeliveryAccepted;
end;

{作用：接收 UDP 数据报。使用位置：UDP 上行 PIN。
 实现方法：直连包上交；可信中继包解封；转发请求交服务模块。写入时间：2026-11-28 12:00。}
procedure TRelayClient.Receive(const AData: ICommData);
var
  AHeader: TRelayHeader;
  ASource, ALocal, ARelay: TPeerEndpoint;
  AContext: TCommContext;
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  if not IsRelayPacket(AData) then
  begin
    ReceiveOutPin.Receive(AData);
    Exit;
  end;
  if not ReadRelayHeader(AData, AHeader) then
    Exit;
  ARelay := AData.Endpoint;
  ASource := P2P.Relay.Protocol.RelayEndpoint(AHeader.SrcIP, AHeader.SrcPort[0], AHeader.SrcPort[1]);
  if AcceptRelay(ARelay, ASource) or
    (not SameRelayEndpoint(ARelay, ASource) and IsSuperNodeTestReturn(AData)) then
  begin
    ALocal := P2P.Relay.Protocol.RelayEndpoint(AHeader.DestIP, AHeader.DestPort[0], AHeader.DestPort[1]);
    if not AData.Consume(SizeOf(AHeader)) then
      Exit;
    AData.BorrowPayload(ABytes, AOffset, ACount);
    AContext := AData.Context;
    AContext.RelayRouteId := 0;
    if (ACount >= SizeOf(TConnectionHeader) + SizeOf(THandshakeHeader)) and
      (ABytes[AOffset] = ProtocolVersion) and (ABytes[AOffset + 1] = HelloPacket) and
      (ASource.Port <> 0) and (ALocal.Port <> 0) and
      not SameRelayEndpoint(ASource, ARelay) then
      AContext.RelayRouteId := RememberRoute(ASource, RelayHeader(ALocal, ASource), ARelay);
    AData.Endpoint := ASource;
    AContext.ViaRelay := True;
    AContext.RelaySource := ALocal;
    AContext.RelayServer := ARelay;
    AData.Context := AContext;
    ReceiveOutPin.Receive(AData);
    Exit;
  end;
  if Assigned(FServer) then
    FServer.ForwardPacket(AData, AHeader, SendOutPin);
end;

end.
