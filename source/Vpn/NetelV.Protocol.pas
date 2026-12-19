unit NetelV.Protocol;

interface

uses
  System.SysUtils;

const
  NetelVTunnelMtu = 1100;
  NetelVTunnelOverhead = SizeOf(UInt64) + 16;
  NetelVTunnelMaxDatagram = NetelVTunnelMtu + NetelVTunnelOverhead;
  NetelVLeaseMs = 15000;

type
  {$MINENUMSIZE 1}
  TNetelVCommand = (nvStart = 1, nvReady = 2, nvError = 3, nvKeepAlive = 4,
    nvStop = 5, nvDatagram = 6, nvProbe = 7);
  TNetelVDirection = (nvToHelper = 1, nvFromHelper = 2);

  TNetelVKey = array[0..31] of Byte;
  TNetelVAddress = array[0..3] of Byte;
  TNetelVBootstrap = packed record
    ControllerPort: Word;
  end;
  TNetelVStart = packed record
    LocalAddress: TNetelVAddress;
    PeerAddress: TNetelVAddress;
    SendKey: TNetelVKey;
    ReceiveKey: TNetelVKey;
  end;
  TNetelVLocalHeader = packed record
    Magic: Cardinal;
    Command: TNetelVCommand;
    Direction: TNetelVDirection;
  end;

  TNetelVReplayWindow = record
  private
    FHighest: UInt64;
    FSeen: UInt64;
  public
    function Allows(ASequence: UInt64): Boolean;
    procedure Accept(ASequence: UInt64);
  end;

const
  NetelVLocalMaxDatagram =
    SizeOf(TNetelVLocalHeader) + NetelVTunnelMaxDatagram;

function EncodeNetelVLocal(ADirection: TNetelVDirection;
  ACommand: TNetelVCommand; const APayload: TBytes): TBytes;
function DecodeNetelVLocal(ADirection: TNetelVDirection;
  const AFrame: TBytes;
  out ACommand: TNetelVCommand; out APayload: TBytes): Boolean;
function ValidNetelVStart(const AStart: TNetelVStart): Boolean;
function MatchesNetelVIpv4(const APacket: TBytes;
  const ASource, ADestination: TNetelVAddress): Boolean;
function SealNetelVTunnel(const AKey: TNetelVKey; var ASequence: UInt64;
  const APacket: TBytes): TBytes;
function OpenNetelVTunnel(const AKey: TNetelVKey; var AWindow: TNetelVReplayWindow;
  const ADatagram: TBytes; out APacket: TBytes): Boolean;

implementation

uses
  mormot.crypt.core;

const
  LocalMagic = $324C564E; // NVL2

type
  TNetelVNonce = packed record
    Prefix: Cardinal;
    Sequence: UInt64;
  end;

{作用：检查序号是否在防重放窗口内。
 使用位置：验证消息前。实现方法：按最高序号和 64 位位图检查。
 写入时间：2026-12-11 01:49。}
function TNetelVReplayWindow.Allows(ASequence: UInt64): Boolean;
var
  ADistance: UInt64;
begin
  if ASequence = 0 then
    Exit(False);
  if ASequence > FHighest then
    Exit(True);
  ADistance := FHighest - ASequence;
  if ADistance >= 64 then
    Exit(False);
  Result := (FSeen and (UInt64(1) shl Integer(ADistance))) = 0;
end;

{作用：记住已认证的序号。
 使用位置：验签成功后。实现方法：仅在看到更新的包时向前移动窗口。
 写入时间：2026-12-11 01:49。}
procedure TNetelVReplayWindow.Accept(ASequence: UInt64);
var
  ADistance: UInt64;
begin
  if ASequence > FHighest then
  begin
    ADistance := ASequence - FHighest;
    if ADistance >= 64 then
      FSeen := 0
    else
      FSeen := FSeen shl Integer(ADistance);
    FHighest := ASequence;
  end;
  FSeen := FSeen or (UInt64(1) shl Integer(FHighest - ASequence));
end;

{作用：分配单向消息序号。
 使用位置：跨 Peer 报文编码。实现方法：禁止回绕，当前会话耗尽时须关闭。
 写入时间：2026-12-11 01:49。}
function NextSequence(var ASequence: UInt64): UInt64;
begin
  if ASequence = High(UInt64) then
    raise EInvalidOpException.Create('NetelV sequence exhausted');
  Inc(ASequence);
  Result := ASequence;
end;

{作用：为本机 UDP 生成报文。
 使用位置：回环端点发送。实现方法：拼接固定包头与载荷。
 写入时间：2026-12-11 01:49。}
function EncodeNetelVLocal(ADirection: TNetelVDirection;
  ACommand: TNetelVCommand; const APayload: TBytes): TBytes;
var
  AHeader: TNetelVLocalHeader;
  ASize: Integer;
begin
  if (Length(APayload) > NetelVTunnelMaxDatagram) then
    raise EArgumentException.Create('Invalid NetelV local frame size');
  AHeader.Magic := LocalMagic;
  AHeader.Command := ACommand;
  AHeader.Direction := ADirection;
  ASize := SizeOf(AHeader) + Length(APayload);
  Result := nil;
  SetLength(Result, ASize);
  Move(AHeader, Result[0], SizeOf(AHeader));
  if Length(APayload) > 0 then
    Move(APayload[0], Result[SizeOf(AHeader)], Length(APayload));
end;

{作用：解析本机 UDP 消息。
 使用位置：回环收包。实现方法：检查版本、方向、命令和长度。
 写入时间：2026-12-11 01:49。}
function DecodeNetelVLocal(ADirection: TNetelVDirection;
  const AFrame: TBytes;
  out ACommand: TNetelVCommand; out APayload: TBytes): Boolean;
var
  AHeader: TNetelVLocalHeader;
  ASize, AKind: Integer;
begin
  Result := False;
  APayload := nil;
  ACommand := Low(TNetelVCommand);
  ASize := Length(AFrame);
  if (ASize < SizeOf(AHeader)) or
    (Length(AFrame) > NetelVLocalMaxDatagram) then
    Exit;
  Move(AFrame[0], AHeader, SizeOf(AHeader));
  AKind := PByte(@AHeader.Command)^;
  if (AHeader.Magic <> LocalMagic) or (Integer(PByte(@AHeader.Direction)^) <> Ord(ADirection)) or
    (AKind < Ord(Low(TNetelVCommand))) or (AKind > Ord(High(TNetelVCommand))) then
    Exit;
  ACommand := TNetelVCommand(AKind);
  APayload := Copy(AFrame, SizeOf(AHeader), ASize - SizeOf(AHeader));
  Result := True;
end;

{作用：限定第一批点对点地址。
 使用位置：配置校验。实现方法：接受 RFC 1918 单播地址。
 写入时间：2026-12-11 01:49。}
function IsPrivateIpv4(const AAddress: TNetelVAddress): Boolean;
begin
  Result := (AAddress[0] = 10) or
    ((AAddress[0] = 172) and (AAddress[1] >= 16) and (AAddress[1] <= 31)) or
    ((AAddress[0] = 192) and (AAddress[1] = 168));
end;

{作用：拒绝无效会话参数。
 使用位置：启动驱动前。实现方法：校验地址不同、方向密钥不同且非零。
 写入时间：2026-12-11 01:49。}
function ValidNetelVStart(const AStart: TNetelVStart): Boolean;
var
  AZeroKey: TNetelVKey;
begin
  FillChar(AZeroKey, SizeOf(AZeroKey), 0);
  Result := IsPrivateIpv4(AStart.LocalAddress) and IsPrivateIpv4(AStart.PeerAddress) and
    not CompareMem(@AStart.LocalAddress, @AStart.PeerAddress, SizeOf(TNetelVAddress)) and
    not CompareMem(@AStart.SendKey, @AStart.ReceiveKey, SizeOf(TNetelVKey)) and
    not CompareMem(@AStart.SendKey, @AZeroKey, SizeOf(TNetelVKey)) and
    not CompareMem(@AStart.ReceiveKey, @AZeroKey, SizeOf(TNetelVKey));
end;

{作用：校验 IP 包的边界和允许的端点。
 使用位置：Wintun 双向交付。实现方法：校验 IPv4 头长、总长、源及目的地址。
 写入时间：2026-12-11 01:49。}
function MatchesNetelVIpv4(const APacket: TBytes;
  const ASource, ADestination: TNetelVAddress): Boolean;
var
  AHeaderSize, APacketSize: Integer;
begin
  Result := False;
  if (Length(APacket) < 20) or (Length(APacket) > NetelVTunnelMtu) then
    Exit;
  AHeaderSize := (APacket[0] and $0F) * 4;
  APacketSize := (Integer(APacket[2]) shl 8) or APacket[3];
  Result := ((APacket[0] shr 4) = 4) and (AHeaderSize >= 20) and
    (AHeaderSize <= APacketSize) and (APacketSize = Length(APacket)) and
    CompareMem(@APacket[12], @ASource, SizeOf(ASource)) and
    CompareMem(@APacket[16], @ADestination, SizeOf(ADestination));
end;

{作用：把单个 IP 包加密为可转发的 UDP 数据报。
 使用位置：读取 Wintun 后。实现方法：复用现有 AES-GCM 引擎，认证序号和载荷。
 写入时间：2026-12-11 01:49。}
function SealNetelVTunnel(const AKey: TNetelVKey; var ASequence: UInt64;
  const APacket: TBytes): TBytes;
var
  ANonce: TNetelVNonce;
  ATag: TAesBlock;
  AEngine: TAesGcmEngine;
begin
  if (Length(APacket) < 20) or (Length(APacket) > NetelVTunnelMtu) then
    raise EArgumentException.Create('Invalid NetelV IPv4 packet size');
  ANonce.Prefix := 0;
  ANonce.Sequence := NextSequence(ASequence);
  Result := nil;
  SetLength(Result, Length(APacket) + NetelVTunnelOverhead);
  Move(ANonce.Sequence, Result[0], SizeOf(UInt64));
  if not AEngine.FullEncryptAndAuthenticate(AKey, SizeOf(AKey) * 8, @ANonce,
    @Result[0], Pointer(APacket), @Result[SizeOf(UInt64)], SizeOf(ANonce),
    SizeOf(UInt64), Length(APacket), ATag) then
    raise EInvalidOpException.Create('NetelV tunnel encryption failed');
  Move(ATag, Result[Length(APacket) + SizeOf(UInt64)], SizeOf(ATag));
end;

{作用：认证并解密单个隧道数据报。
 使用位置：写入 Wintun 前。实现方法：允许乱序，验证通过才提交序号。
 写入时间：2026-12-11 01:49。}
function OpenNetelVTunnel(const AKey: TNetelVKey; var AWindow: TNetelVReplayWindow;
  const ADatagram: TBytes; out APacket: TBytes): Boolean;
var
  ANonce: TNetelVNonce;
  ASize: Integer;
  AEngine: TAesGcmEngine;
begin
  Result := False;
  APacket := nil;
  ASize := Length(ADatagram) - NetelVTunnelOverhead;
  if (ASize < 20) or (ASize > NetelVTunnelMtu) then
    Exit;
  ANonce.Prefix := 0;
  Move(ADatagram[0], ANonce.Sequence, SizeOf(UInt64));
  if not AWindow.Allows(ANonce.Sequence) then
    Exit;
  SetLength(APacket, ASize);
  if not AEngine.FullDecryptAndVerify(AKey, SizeOf(AKey) * 8, @ANonce,
    @ADatagram[0], @ADatagram[SizeOf(UInt64)], Pointer(APacket),
    @ADatagram[SizeOf(UInt64) + ASize], SizeOf(ANonce), SizeOf(UInt64), ASize,
    SizeOf(TAesBlock)) then
  begin
    FillChar(APacket[0], ASize, 0);
    APacket := nil;
    Exit;
  end;
  AWindow.Accept(ANonce.Sequence);
  Result := True;
end;

end.
