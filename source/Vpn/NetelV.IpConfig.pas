unit NetelV.IpConfig;

interface

uses
  Winapi.Windows, System.SysUtils, NetelV.Protocol, NetelV.Lan;

type
  TNetelVIpConfig = class
  private
    FLuid: UInt64;
    FLocalAddress: TNetelVAddress;
    FPeerAddress: TNetelVAddress;
    FAddressAdded: Boolean;
    FRouteAdded: Boolean;
    FLan: TNetelVLan;
    FLanLuid: UInt64;
    FLanIndex, FProxyIp: Cardinal;
    FLanAddress: TNetelVAddress;
    FLanChanged, FTunnelChanged, FProxyAdded, FNetworkAdded: Boolean;
    procedure SelectLan;
    procedure EnableProxy;
  public
    class procedure CheckAvailability(const AStart: TNetelVStart; const ALan: TNetelVLan); static;
    constructor Create(ALuid: UInt64; const AStart: TNetelVStart; const ALan: TNetelVLan);
    destructor Destroy; override;
    procedure CheckLan;
    class function CleanupError: Cardinal; static;
  end;

implementation

uses
  Winapi.WinSock2;

{$ALIGN 8}
type
  // Windows SDK: SOCKADDR_INET, IP_ADDRESS_PREFIX and MIB_*_ROW from netioapi.h.
  TNetelVSockAddr = record
    Family: Word;
    Port: Word;
    V4: TNetelVAddress;
    Reserved: array[0..4] of Cardinal;
  end;

  TNetelVIpPrefix = record
    Address: TNetelVSockAddr;
    Length: Byte;
  end;

  TNetelVUnicastRow = record
    Address: TNetelVSockAddr;
    InterfaceLuid: UInt64;
    InterfaceIndex: Cardinal;
    PrefixOrigin: Integer;
    SuffixOrigin: Integer;
    ValidLifetime: Cardinal;
    PreferredLifetime: Cardinal;
    OnLinkPrefixLength: Byte;
    SkipAsSource: Byte;
    DadState: Integer;
    ScopeId: Cardinal;
    CreationTimeStamp: Int64;
  end;

  TNetelVRouteRow = record
    InterfaceLuid: UInt64;
    InterfaceIndex: Cardinal;
    DestinationPrefix: TNetelVIpPrefix;
    NextHop: TNetelVSockAddr;
    SitePrefixLength: Byte;
    ValidLifetime: Cardinal;
    PreferredLifetime: Cardinal;
    Metric: Cardinal;
    Protocol: Integer;
    Loopback: Byte;
    AutoconfigureAddress: Byte;
    Publish: Byte;
    Immortal: Byte;
    Age: Cardinal;
    Origin: Integer;
  end;
  PNetelVRouteRow = ^TNetelVRouteRow;

  TNetelVRouteTable = record
    Count: Cardinal;
    FirstRow: TNetelVRouteRow;
  end;
  PNetelVRouteTable = ^TNetelVRouteTable;

  TNetelVInterfaceRow = record
    Family: Word;
    InterfaceLuid: UInt64;
    InterfaceIndex: Cardinal;
    MaxReassemblySize: Cardinal;
    InterfaceIdentifier: UInt64;
    MinRouterAdvertisementInterval: Cardinal;
    MaxRouterAdvertisementInterval: Cardinal;
    AdvertisingEnabled: Byte;
    ForwardingEnabled: Byte;
    WeakHostSend: Byte;
    WeakHostReceive: Byte;
    UseAutomaticMetric: Byte;
    UseNeighborUnreachabilityDetection: Byte;
    ManagedAddressConfigurationSupported: Byte;
    OtherStatefulConfigurationSupported: Byte;
    AdvertiseDefaultRoute: Byte;
    RouterDiscoveryBehavior: Integer;
    DadTransmits: Cardinal;
    BaseReachableTime: Cardinal;
    RetransmitTime: Cardinal;
    PathMtuDiscoveryTimeout: Cardinal;
    LinkLocalAddressBehavior: Integer;
    LinkLocalAddressTimeout: Cardinal;
    ZoneIndices: array[0..15] of Cardinal;
    SitePrefixLength: Cardinal;
    Metric: Cardinal;
    NlMtu: Cardinal;
    Connected: Byte;
    SupportsWakeUpPatterns: Byte;
    SupportsNeighborDiscovery: Byte;
    SupportsRouterDiscovery: Byte;
    ReachableTime: Cardinal;
    TransmitOffload: Byte;
    ReceiveOffload: Byte;
    DisableDefaultRoutes: Byte;
  end;

{$IF (SizeOf(TNetelVSockAddr) <> 28) or (SizeOf(TNetelVIpPrefix) <> 32) or
     (SizeOf(TNetelVUnicastRow) <> 80) or (SizeOf(TNetelVRouteRow) <> 104) or
     (SizeOf(TNetelVRouteTable) <> 112) or (SizeOf(TNetelVInterfaceRow) <> 168)}
  {$MESSAGE FATAL 'NetelV IP Helper structure alignment differs from the Windows SDK'}
{$IFEND}

procedure InitializeUnicastIpAddressEntry(var ARow: TNetelVUnicastRow); stdcall;
  external 'iphlpapi.dll';
function CreateUnicastIpAddressEntry(const [ref] ARow: TNetelVUnicastRow): Cardinal; stdcall;
  external 'iphlpapi.dll';
function GetUnicastIpAddressEntry(var ARow: TNetelVUnicastRow): Cardinal; stdcall;
  external 'iphlpapi.dll';
function DeleteUnicastIpAddressEntry(const [ref] ARow: TNetelVUnicastRow): Cardinal; stdcall;
  external 'iphlpapi.dll';
procedure InitializeIpForwardEntry(var ARow: TNetelVRouteRow); stdcall;
  external 'iphlpapi.dll';
function CreateIpForwardEntry2(const [ref] ARow: TNetelVRouteRow): Cardinal; stdcall;
  external 'iphlpapi.dll';
function DeleteIpForwardEntry2(const [ref] ARow: TNetelVRouteRow): Cardinal; stdcall;
  external 'iphlpapi.dll';
function GetIpForwardTable2(AFamily: Word; out ATable: PNetelVRouteTable): Cardinal; stdcall;
  external 'iphlpapi.dll';
procedure FreeMibTable(ATable: Pointer); stdcall;
  external 'iphlpapi.dll';
procedure InitializeIpInterfaceEntry(var ARow: TNetelVInterfaceRow); stdcall;
  external 'iphlpapi.dll';
function GetIpInterfaceEntry(var ARow: TNetelVInterfaceRow): Cardinal; stdcall;
  external 'iphlpapi.dll';
function SetIpInterfaceEntry(var ARow: TNetelVInterfaceRow): Cardinal; stdcall;
  external 'iphlpapi.dll';

const
  // 同前缀的 Wi-Fi / OpenVPN 通常优先，避免抢走现有 P2P 连接。
  LAN_ROUTE_METRIC = 9999;
  IpDadStatePreferred = 4;
  IpRouteProtocolNetMgmt = 3;

{作用：创建 Windows IPv4 地址结构。
 使用位置：地址和路由 API。实现方法：按网络字节序原样保留地址。
 写入时间：2026-12-11 01:51。}
function SocketAddress(const AAddress: TNetelVAddress): TNetelVSockAddr;
begin
  Result := Default(TNetelVSockAddr);
  Result.Family := AF_INET;
  Result.V4 := AAddress;
end;

{作用：拒绝占用两个虚拟端点。
 使用位置：创建 Wintun 前。实现方法：逐项匹配 IPv4 路由，报告冲突前缀和接口。
 写入时间：2026-12-11 01:51。}
class procedure TNetelVIpConfig.CheckAvailability(const AStart: TNetelVStart; const ALan: TNetelVLan);
var
  ATable: PNetelVRouteTable;
  ARoute: PNetelVRouteRow;
  AAddress: TNetelVAddress;
  ACode, AIndex: Cardinal;
begin
  ACode := GetIpForwardTable2(AF_INET, ATable);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'GetIpForwardTable2');
  try
    ARoute := @ATable.FirstRow;
    for AIndex := 1 to ATable.Count do
    begin
      AAddress := ARoute.DestinationPrefix.Address.V4;
      if ALan.ConflictsWithRoute(AStart, AAddress, ARoute.DestinationPrefix.Length) then
        raise EArgumentException.CreateFmt(
          'VPN 路由冲突：本机已有 %d.%d.%d.%d/%d 路由（接口索引 %d）。',
          [AAddress[0], AAddress[1], AAddress[2], AAddress[3],
           ARoute.DestinationPrefix.Length, ARoute.InterfaceIndex]);
      Inc(ARoute);
    end;
  finally
    FreeMibTable(ATable);
  end
end;

type
  TNetelVUnicastTable = record
    Count: Cardinal;
    FirstRow: TNetelVUnicastRow;
  end;
  PNetelVUnicastTable = ^TNetelVUnicastTable;
  PNetelVUnicastRow = ^TNetelVUnicastRow;

function GetUnicastIpAddressTable(AFamily: Word; out ATable: PNetelVUnicastTable): Cardinal;
  stdcall; external 'iphlpapi.dll';
function SendARP(ADest, ASource: Cardinal; AMac: Pointer; var ASize: Cardinal): Cardinal;
  stdcall; external 'iphlpapi.dll';
function CreateProxyArpEntry(AIp, AMask, AIndex: Cardinal): Cardinal;
  stdcall; external 'iphlpapi.dll';
function DeleteProxyArpEntry(AIp, AMask, AIndex: Cardinal): Cardinal;
  stdcall; external 'iphlpapi.dll';

{作用：读取接口。使用位置：筛选局域网和调整转发。实现方法：指定 IPv4 和 LUID。
 写入时间：2026-12-11 12:14。}
function ReadInterface(ALuid: UInt64; out ARow: TNetelVInterfaceRow): Cardinal;
begin
  InitializeIpInterfaceEntry(ARow);
  ARow.Family := AF_INET;
  ARow.InterfaceLuid := ALuid;
  Result := GetIpInterfaceEntry(ARow);
end;

{作用：检查地址占用并选定接口。使用位置：添加对端路由之前。实现方法：唯一匹配后从该地址发送 ARP。
 写入时间：2026-12-11 12:14。}
procedure TNetelVIpConfig.SelectLan;
const
  IF_TYPE_ETHERNET = 6;
  IF_TYPE_WIFI = 71;
var
  ATable: PNetelVUnicastTable;
  ARow: PNetelVUnicastRow;
  AInterface: TNetelVInterfaceRow;
  ACode, I, ASource, ASize: Cardinal;
  AMac: UInt64;
begin
  ASource := 0;
  ACode := GetUnicastIpAddressTable(AF_INET, ATable);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'GetUnicastIpAddressTable');
  try
    ARow := @ATable.FirstRow;
    for I := 1 to ATable.Count do
    begin
      if (ARow.DadState = IpDadStatePreferred) and
        (ARow.OnLinkPrefixLength = FLan.Prefix) and FLan.Contains(ARow.Address.V4) and
        ((ARow.InterfaceLuid shr 48) in [IF_TYPE_ETHERNET, IF_TYPE_WIFI]) then
      begin
        ACode := ReadInterface(ARow.InterfaceLuid, AInterface);
        if ACode <> NO_ERROR then
          RaiseLastOSError(ACode, 'GetIpInterfaceEntry(LAN)');
        if AInterface.Connected <> 0 then
        begin
          if (FLanLuid <> 0) and (FLanLuid <> ARow.InterfaceLuid) then
            raise EArgumentException.Create('多个接口匹配该局域网，已取消代理。');
          FLanLuid := ARow.InterfaceLuid;
          FLanIndex := ARow.InterfaceIndex;
          FLanAddress := ARow.Address.V4;
          Move(ARow.Address.V4, ASource, SizeOf(ASource));
        end;
      end;
      Inc(ARow);
    end;
  finally
    FreeMibTable(ATable);
  end;
  if FLanLuid = 0 then
    raise EArgumentException.Create('未找到匹配的在线以太网或 Wi-Fi 接口，请检查预留地址和前缀。');
  Move(FPeerAddress, FProxyIp, SizeOf(FProxyIp));
  ASize := SizeOf(AMac);
  ACode := SendARP(FProxyIp, ASource, @AMac, ASize);
  if ACode = NO_ERROR then
    raise EArgumentException.Create('预留地址已有设备回应 ARP，请更换地址。');
  if ACode <> Cardinal(ERROR_BAD_NET_NAME) then
    RaiseLastOSError(ACode, 'SendARP');
end;

{作用：发现代理网卡断线或换网。使用位置：活动代理巡检。实现方法：核对原 LUID、地址和前缀。
 写入时间：2026-12-11 12:17。}
procedure TNetelVIpConfig.CheckLan;
var
  ARow: TNetelVUnicastRow;
  AInterface: TNetelVInterfaceRow;
begin
  if not FProxyAdded then
    Exit;
  InitializeUnicastIpAddressEntry(ARow);
  ARow.InterfaceLuid := FLanLuid;
  ARow.Address := SocketAddress(FLanAddress);
  if (GetUnicastIpAddressEntry(ARow) <> NO_ERROR) or (ARow.DadState <> IpDadStatePreferred) or
    (ARow.OnLinkPrefixLength <> FLan.Prefix) or (ReadInterface(FLanLuid, AInterface) <> NO_ERROR) or
    (AInterface.Connected = 0) or (AInterface.ForwardingEnabled = 0) then
    raise EInvalidOpException.Create('代理接口或地址已变更，已停止监听，请检查局域网。');
end;

{作用：仅变更必要的 IPv4 转发位。使用位置：代理建立与回收。实现方法：每次读取最新配置，保留其他字段。
 写入时间：2026-12-11 12:14。}
function ChangeForwarding(ALuid: UInt64; AEnable: Boolean; out AChanged: Boolean): Cardinal;
var
  ARow: TNetelVInterfaceRow;
begin
  AChanged := False;
  Result := ReadInterface(ALuid, ARow);
  if Result <> NO_ERROR then
    Exit;
  if (ARow.ForwardingEnabled <> 0) = AEnable then
    Exit;
  ARow.SitePrefixLength := 0;
  ARow.ForwardingEnabled := Byte(AEnable);
  Result := SetIpInterfaceEntry(ARow);
  AChanged := Result = NO_ERROR;
end;

{作用：启用 B 的双向转发与单地址代理。使用位置：主机路由添加后。实现方法：逐项登记成功状态。
 写入时间：2026-12-11 12:14。}
procedure TNetelVIpConfig.EnableProxy;
var
  ACode: Cardinal;
begin
  ACode := ChangeForwarding(FLuid, True, FTunnelChanged);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'Wintun IPv4 forwarding');
  ACode := ChangeForwarding(FLanLuid, True, FLanChanged);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'LAN IPv4 forwarding');
  ACode := CreateProxyArpEntry(FProxyIp, High(Cardinal), FLanIndex);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'CreateProxyArpEntry');
  FProxyAdded := True;
end;

{作用：调整本次新建网卡的 IPv4 MTU。
 使用位置：创建 Wintun 后。实现方法：仅更新该 LUID 所属接口。
 写入时间：2026-12-11 01:51。}
procedure SetInterfaceMtu(ALuid: UInt64);
var
  AInterface: TNetelVInterfaceRow;
  ACode: Cardinal;
begin
  InitializeIpInterfaceEntry(AInterface);
  AInterface.Family := AF_INET;
  AInterface.InterfaceLuid := ALuid;
  ACode := GetIpInterfaceEntry(AInterface);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'GetIpInterfaceEntry');
  // IPv4 查询可能返回 64，SetIpInterfaceEntry 要求写回时必须为 0。
  AInterface.SitePrefixLength := 0;
  AInterface.NlMtu := NetelVTunnelMtu;
  AInterface.DisableDefaultRoutes := 1;
  ACode := SetIpInterfaceEntry(AInterface);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'SetIpInterfaceEntry');
end;

{作用：构造一条本地 /32 地址记录。
 使用位置：添加与移除本机地址。实现方法：以 LUID 标记本次创建的网卡。
 写入时间：2026-12-11 01:51。}
procedure FillAddress(out ARow: TNetelVUnicastRow; ALuid: UInt64;
  const AAddress: TNetelVAddress);
begin
  InitializeUnicastIpAddressEntry(ARow);
  ARow.Address := SocketAddress(AAddress);
  ARow.InterfaceLuid := ALuid;
  ARow.OnLinkPrefixLength := 32;
  ARow.DadState := IpDadStatePreferred;
end;

{作用：构造到对端的连接内 /32 路由。
 使用位置：添加与移除会话路由。实现方法：指定虚拟网卡和零下一跳。
 写入时间：2026-12-11 01:51。}
procedure FillRoute(out ARow: TNetelVRouteRow; ALuid: UInt64;
  const AAddress: TNetelVAddress);
begin
  InitializeIpForwardEntry(ARow);
  ARow.InterfaceLuid := ALuid;
  ARow.DestinationPrefix.Address := SocketAddress(AAddress);
  ARow.DestinationPrefix.Length := 32;
  ARow.NextHop.Family := AF_INET;
  ARow.Metric := 0;
  ARow.Protocol := IpRouteProtocolNetMgmt;
end;

{作用：配置隧道所用的 IPv4 地址和路由。
 使用位置：收到合法 Start 后。实现方法：记录本次添加成功的条目以便回收。
 写入时间：2026-12-11 01:51。}
constructor TNetelVIpConfig.Create(ALuid: UInt64; const AStart: TNetelVStart; const ALan: TNetelVLan);
var
  AAddress: TNetelVUnicastRow;
  ARoute: TNetelVRouteRow;
  ACode: Cardinal;
begin
  inherited Create;
  FLuid := ALuid;
  FLocalAddress := AStart.LocalAddress;
  FPeerAddress := AStart.PeerAddress;
  FLan := ALan;
  if FLan.Mode = lmGateway then
    SelectLan;
  SetInterfaceMtu(FLuid);
  FillAddress(AAddress, FLuid, FLocalAddress);
  ACode := CreateUnicastIpAddressEntry(AAddress);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'CreateUnicastIpAddressEntry');
  FAddressAdded := True;
  FillRoute(ARoute, FLuid, FPeerAddress);
  ACode := CreateIpForwardEntry2(ARoute);
  if ACode <> NO_ERROR then
    RaiseLastOSError(ACode, 'CreateIpForwardEntry2');
  FRouteAdded := True;
  if FLan.Mode = lmGateway then
    EnableProxy
  else if FLan.Mode = lmClient then
  begin
    FillRoute(ARoute, FLuid, FLan.Network);
    ARoute.DestinationPrefix.Length := FLan.Prefix;
    ARoute.Metric := LAN_ROUTE_METRIC;
    ACode := CreateIpForwardEntry2(ARoute);
    if ACode <> NO_ERROR then
      RaiseLastOSError(ACode, 'CreateIpForwardEntry2(LAN)');
    FNetworkAdded := True;
  end;
end;

threadvar
  LastCleanupError: Cardinal;

{作用：保存清理失败。使用位置：代理回收。实现方法：保留线程首个错误，继续执行其余清理。
 写入时间：2026-12-11 12:17。}
procedure RecordCleanup(ACode: Cardinal);
begin
  if (ACode <> NO_ERROR) and (LastCleanupError = NO_ERROR) then
    LastCleanupError := ACode;
end;

{作用：记录系统条目的撤销结果。使用位置：释放 Wintun 地址和路由。
 实现方法：条目已不存在视为完成，其余结果沿用清理错误报告。
 写入时间：2026-12-20 02:10。}
procedure RecordDeletion(ACode: Cardinal);
const
  ERROR_NOT_FOUND = 1168;
begin
  if (ACode <> ERROR_NOT_FOUND) and (ACode <> ERROR_FILE_NOT_FOUND) then
    RecordCleanup(ACode);
end;

{作用：取得清理结果。使用位置：监听线程退出或重建。实现方法：只读当前线程的错误码。
 写入时间：2026-12-11 12:17。}
class function TNetelVIpConfig.CleanupError: Cardinal;
begin
  Result := LastCleanupError;
end;

{作用：撤销已经添加的 IPv4 条目。
 使用位置：正常退出或配置中途失败。实现方法：按创建顺序的逆序撤销，随后网卡也会关闭。
 写入时间：2026-12-11 01:51。}
destructor TNetelVIpConfig.Destroy;
var
  AAddress: TNetelVUnicastRow;
  ARoute: TNetelVRouteRow;
  AChanged: Boolean;
begin
  if FProxyAdded then
    RecordCleanup(DeleteProxyArpEntry(FProxyIp, High(Cardinal), FLanIndex));
  if FLanChanged then
    RecordCleanup(ChangeForwarding(FLanLuid, False, AChanged));
  if FTunnelChanged then
    RecordCleanup(ChangeForwarding(FLuid, False, AChanged));
  if FNetworkAdded then
  begin
    FillRoute(ARoute, FLuid, FLan.Network);
    ARoute.DestinationPrefix.Length := FLan.Prefix;
    ARoute.Metric := LAN_ROUTE_METRIC;
    RecordDeletion(DeleteIpForwardEntry2(ARoute));
  end;
  if FRouteAdded then
  begin
    FillRoute(ARoute, FLuid, FPeerAddress);
    RecordDeletion(DeleteIpForwardEntry2(ARoute));
  end;
  if FAddressAdded then
  begin
    FillAddress(AAddress, FLuid, FLocalAddress);
    RecordDeletion(DeleteUnicastIpAddressEntry(AAddress));
  end;
  inherited Destroy;
end;

end.
