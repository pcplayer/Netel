unit NetelV.Lan;

interface

uses
  System.SysUtils, NetelV.Protocol;

type
  TNetelVLanMode = (lmOff, lmClient, lmGateway);
  TNetelVLan = record
    Mode: TNetelVLanMode;
    ReservedIp, Network: TNetelVAddress;
    Prefix: Byte;
    class function Pending(AMode: TNetelVLanMode; const APrefix: string): TNetelVLan; static;
    function ClientAddressText(const AStart: TNetelVStart): string;
    class function Parse(AMode: TNetelVLanMode; const AText: string): TNetelVLan; static;
    procedure Validate(const AStart: TNetelVStart);
    function Contains(const AAddress: TNetelVAddress): Boolean;
    function ConflictsWithRoute(const AStart: TNetelVStart; const AAddress: TNetelVAddress;
      ALength: Byte): Boolean;
    function Overlaps(const AAddress: TNetelVAddress; ALength: Byte): Boolean;
    function Allows(const APacket: TBytes; const AStart: TNetelVStart; AOutbound: Boolean; AP2PPort: Word = 0): Boolean;
  end;

implementation

{作用：计算主机序地址。使用位置：前缀比较。实现方法：从高位逐字节组合。
 写入时间：2026-12-11 12:11。}
function IpNumber(const AAddress: TNetelVAddress): Cardinal;
begin
  Result := (Cardinal(AAddress[0]) shl 24) or (Cardinal(AAddress[1]) shl 16) or
    (Cardinal(AAddress[2]) shl 8) or AAddress[3];
end;

{作用：计算子网掩码。使用位置：网段及路由校验。实现方法：保留高位前缀。
 写入时间：2026-12-11 12:11。}
function PrefixMask(ALength: Byte): Cardinal;
begin
  if ALength = 0 then
    Exit(0);
  Result := High(Cardinal) shl (32 - ALength);
end;

{作用：准备监听参数。使用位置：启动监听。实现方法：仅检查前缀，地址等待本机 Netel 下发。
 写入时间：2026-12-11 17:42。}
class function TNetelVLan.Pending(AMode: TNetelVLanMode; const APrefix: string): TNetelVLan;
var
  AValue: Integer;
begin
  Result := Default(TNetelVLan);
  Result.Mode := AMode;
  if AMode = lmOff then
    Exit;
  if not TryStrToInt(APrefix, AValue) or (IntToStr(AValue) <> APrefix) or
    (AValue < 8) or (AValue > 30) then
    raise EArgumentException.Create('局域网前缀长度应为 8 到 30，例如 24。');
  Result.Prefix := AValue;
end;

{作用：取得访问端地址。使用位置：本机 Start。实现方法：按局域网角色选取端点，与发起方向无关。
 写入时间：2026-12-11 17:42。}
function TNetelVLan.ClientAddressText(const AStart: TNetelVStart): string;
var
  AAddress: TNetelVAddress;
begin
  if Mode = lmOff then
    Exit('');
  if Mode = lmClient then
    AAddress := AStart.LocalAddress
  else
    AAddress := AStart.PeerAddress;
  Result := Format('%d.%d.%d.%d', [AAddress[0], AAddress[1], AAddress[2], AAddress[3]]);
end;

{作用：读取管理员预留的主机和前缀。使用位置：收到 Start 后。实现方法：严格检查十进制格式及私网边界。
 写入时间：2026-12-11 12:11。}
class function TNetelVLan.Parse(AMode: TNetelVLanMode; const AText: string): TNetelVLan;
var
  AParts: TArray<string>;
  I, AValue: Integer;
  ANetwork: Cardinal;
begin
  Result := Default(TNetelVLan);
  Result.Mode := AMode;
  if AMode = lmOff then
    Exit;
  AParts := AText.Split(['.', '/']);
  if (Length(AParts) <> 5) or (AText.CountChar('/') <> 1) or
    (AText.LastIndexOf('/') < AText.LastIndexOf('.')) then
    raise EArgumentException.Create('请填写预留地址和前缀，例如 192.168.50.240/24。');
  for I := 0 to 4 do
  begin
    if not TryStrToInt(AParts[I], AValue) or (AValue < 0) or (AValue > 255) or
      (IntToStr(AValue) <> AParts[I]) then
      raise EArgumentException.Create('预留 IPv4 地址或前缀格式错误。');
    if I < 4 then
      Result.ReservedIp[I] := AValue
    else
      Result.Prefix := AValue;
  end;
  if (Result.Prefix > 30) or not (
    ((Result.ReservedIp[0] = 10) and (Result.Prefix >= 8)) or
    ((Result.ReservedIp[0] = 172) and (Result.ReservedIp[1] in [16..31]) and (Result.Prefix >= 12)) or
    ((Result.ReservedIp[0] = 192) and (Result.ReservedIp[1] = 168) and (Result.Prefix >= 16))) then
    raise EArgumentException.Create('只支持完整的私有 IPv4 网段，前缀最长为 /30。');
  ANetwork := IpNumber(Result.ReservedIp) and PrefixMask(Result.Prefix);
  for I := 0 to 3 do
    Result.Network[I] := Byte(ANetwork shr ((3 - I) * 8));
  if not Result.Contains(Result.ReservedIp) then
    raise EArgumentException.Create('预留地址不能是网络地址或广播地址。');
end;

{作用：识别网段重叠。使用位置：查路由。实现方法：按较短前缀比较。
 写入时间：2026-12-11 12:11。}
function TNetelVLan.Overlaps(const AAddress: TNetelVAddress; ALength: Byte): Boolean;
begin
  if ALength > Prefix then
    ALength := Prefix;
  Result := ((IpNumber(AAddress) xor IpNumber(Network)) and PrefixMask(ALength)) = 0;
end;

{作用：判断既有路由是否占用隧道端点。使用位置：Wintun 建链前。
 实现方法：只保护端点主机路由，允许不同接口共用网段。
 写入时间：2026-12-11 16:45。}
function TNetelVLan.ConflictsWithRoute(const AStart: TNetelVStart;
  const AAddress: TNetelVAddress; ALength: Byte): Boolean;
const
  IPV4_HOST_PREFIX = 32;
begin
  if ALength = IPV4_HOST_PREFIX then
    Exit((IpNumber(AAddress) = IpNumber(AStart.LocalAddress)) or
      (IpNumber(AAddress) = IpNumber(AStart.PeerAddress)));
  Result := False;
end;

{作用：限定可访问的 LAN 主机。使用位置：双向过滤。实现方法：排除网络和广播地址。
 写入时间：2026-12-11 12:11。}
function TNetelVLan.Contains(const AAddress: TNetelVAddress): Boolean;
var
  AValue: Cardinal;
begin
  AValue := IpNumber(AAddress);
  Result := (AValue > IpNumber(Network)) and
    (AValue < (IpNumber(Network) or not PrefixMask(Prefix)));
end;

{作用：绑定角色与虚拟 IP。使用位置：处理 Start。实现方法：A 必须用预留地址，B 使用独立地址。
 写入时间：2026-12-11 12:11。}
procedure TNetelVLan.Validate(const AStart: TNetelVStart);
var
  AClient, AGateway: TNetelVAddress;
begin
  if Mode = lmOff then
    Exit;
  AClient := AStart.LocalAddress;
  AGateway := AStart.PeerAddress;
  if Mode = lmGateway then
  begin
    AClient := AStart.PeerAddress;
    AGateway := AStart.LocalAddress;
  end;
  if (IpNumber(AClient) <> IpNumber(ReservedIp)) or Overlaps(AGateway, 32) then
    raise EArgumentException.Create('A 虚拟 IP 必须为预留地址，B 虚拟 IP 必须在该网段外。');
end;

{作用：检查请求和回包。使用位置：加密前与解密后。实现方法：固定 A 端，仅扩展 B 侧单播范围。
 写入时间：2026-12-11 12:11。}
function TNetelVLan.Allows(const APacket: TBytes; const AStart: TNetelVStart;
  AOutbound: Boolean; AP2PPort: Word): Boolean;
const
  UDP_PROTOCOL = 17;
  IPV4_FRAGMENT_OFFSET = $1FFF;
  UDP_PACKET_MIN = 28;
var
  ASource, ADestination, AHost: TNetelVAddress;
begin
  if AOutbound then
  begin
    ASource := AStart.LocalAddress;
    ADestination := AStart.PeerAddress;
  end
  else
  begin
    ASource := AStart.PeerAddress;
    ADestination := AStart.LocalAddress;
  end;
  if Mode = lmOff then
    Exit(MatchesNetelVIpv4(APacket, ASource, ADestination));
  if (Length(APacket) < 20) or (APacket[0] <> $45) then
    Exit(False);
  // Netel 发送到局域网候选地址的握手不能经本隧道再次到达对方。
  if AOutbound and (AP2PPort <> 0) and (APacket[9] = UDP_PROTOCOL) and
    CompareMem(@APacket[12], @AStart.LocalAddress, SizeOf(AStart.LocalAddress)) and
    (Length(APacket) >= UDP_PACKET_MIN) and
    ((((Word(APacket[6]) shl 8) or APacket[7]) and IPV4_FRAGMENT_OFFSET) = 0) and
    (((Word(APacket[20]) shl 8) or APacket[21]) = AP2PPort) then
    Exit(False);
  if MatchesNetelVIpv4(APacket, ASource, ADestination) then
    Exit(True);
  if (Mode = lmClient) = AOutbound then
  begin
    Move(APacket[16], AHost, SizeOf(AHost));
    ADestination := AHost;
  end
  else
  begin
    Move(APacket[12], AHost, SizeOf(AHost));
    ASource := AHost;
  end;
  Result := Contains(AHost) and (IpNumber(AHost) <> IpNumber(ReservedIp)) and
    MatchesNetelVIpv4(APacket, ASource, ADestination);
end;

end.
