unit P2P.Relay.Protocol;

interface

uses
  P2P.Comm.Intf;

const
  RELAY_MARKER = $F1;
  RELAY_VERSION = 1;

type
  TRelayIPv4 = packed array[0..3] of Byte;
  TRelayHeader = packed record
    Marker, Version: Byte;
    SrcIP: TRelayIPv4;
    SrcPort: array[0..1] of Byte;
    DestIP: TRelayIPv4;
    DestPort: array[0..1] of Byte;
  end;

function RelayIPv4(const AIP: string): TRelayIPv4;
function RelayHeader(const ASource, ADestination: TPeerEndpoint): TRelayHeader;
function RelayEndpoint(const AIP: TRelayIPv4; APortHigh, APortLow: Byte): TPeerEndpoint;
function SameRelayEndpoint(const ALeft, ARight: TPeerEndpoint): Boolean;
function ReadRelayHeader(const AData: ICommData; out AHeader: TRelayHeader): Boolean;
function IsRelayPacket(const AData: ICommData): Boolean;

implementation

uses
  System.SysUtils;

{作用：编码 IPv4 地址。使用位置：转发客户端。实现方法：校验四段十进制字节后编码。
 写入时间：2026-11-28 12:00。}
function RelayIPv4(const AIP: string): TRelayIPv4;
var
  AParts: TArray<string>;
  AIndex, AOctet: Integer;
  ADigit: Char;
begin
  AParts := AIP.Split(['.']);
  if Length(AParts) <> Length(Result) then
    raise EConvertError.CreateFmt('Invalid relay IPv4 address: %s', [AIP]);
  for AIndex := Low(Result) to High(Result) do
  begin
    for ADigit in AParts[AIndex] do
      if not CharInSet(ADigit, ['0'..'9']) then
        raise EConvertError.CreateFmt('Invalid relay IPv4 address: %s', [AIP]);
    if not TryStrToInt(AParts[AIndex], AOctet) then
      raise EConvertError.CreateFmt('Invalid relay IPv4 address: %s', [AIP]);
    if (AOctet < Low(Byte)) or (AOctet > High(Byte)) then
      raise EConvertError.CreateFmt('Invalid relay IPv4 address: %s', [AIP]);
    Result[AIndex] := Byte(AOctet);
  end;
end;

{作用：建立转发头。使用位置：客户端发送。实现方法：校验非零端口并按网络字节序存储。
 写入时间：2026-11-28 12:00。}
function RelayHeader(const ASource, ADestination: TPeerEndpoint): TRelayHeader;
begin
  if (ASource.Port = 0) or (ADestination.Port = 0) then
    raise EConvertError.Create('Relay source and destination ports must be nonzero');
  Result.Marker := RELAY_MARKER;
  Result.Version := RELAY_VERSION;
  Result.SrcIP := RelayIPv4(ASource.IP);
  Result.SrcPort[0] := Byte(ASource.Port shr 8);
  Result.SrcPort[1] := Byte(ASource.Port and $FF);
  Result.DestIP := RelayIPv4(ADestination.IP);
  Result.DestPort[0] := Byte(ADestination.Port shr 8);
  Result.DestPort[1] := Byte(ADestination.Port and $FF);
end;

{作用：解码端点。使用位置：转发收包。实现方法：组合地址和端口。
 写入时间：2026-11-28 12:00。}
function RelayEndpoint(const AIP: TRelayIPv4; APortHigh, APortLow: Byte): TPeerEndpoint;
begin
  Result.IP := Format('%d.%d.%d.%d', [AIP[0], AIP[1], AIP[2], AIP[3]]);
  Result.Port := (Word(APortHigh) shl 8) or APortLow;
end;

{作用：比较两个端点。使用位置：转发选路和解封。实现方法：比较地址及端口。
 写入时间：2026-11-28 12:00。}
function SameRelayEndpoint(const ALeft, ARight: TPeerEndpoint): Boolean;
begin
  Result := (ALeft.Port = ARight.Port) and (ALeft.IP = ARight.IP);
end;

{作用：读取转发头。使用位置：客户端和服务端收包。实现方法：验证长度、标记、版本和端口。
 写入时间：2026-11-28 12:00。}
function ReadRelayHeader(const AData: ICommData; out AHeader: TRelayHeader): Boolean;
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  AData.BorrowPayload(ABytes, AOffset, ACount);
  Result := ACount > SizeOf(AHeader);
  if not Result then
    Exit;
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  Result := (AHeader.Marker = RELAY_MARKER) and (AHeader.Version = RELAY_VERSION) and
    ((AHeader.SrcPort[0] or AHeader.SrcPort[1]) <> 0) and
    ((AHeader.DestPort[0] or AHeader.DestPort[1]) <> 0);
end;

{作用：识别转发包。使用位置：UDP 上行 PIN。实现方法：检查独立标记。
 写入时间：2026-11-28 12:00。}
function IsRelayPacket(const AData: ICommData): Boolean;
var
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  AData.BorrowPayload(ABytes, AOffset, ACount);
  Result := (ACount > 0) and (ABytes[AOffset] = RELAY_MARKER);
end;

end.
