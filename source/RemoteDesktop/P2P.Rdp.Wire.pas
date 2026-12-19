unit P2P.Rdp.Wire;

interface

uses
  System.SysUtils;

const
  RDP_CHUNK_SIZE = 30 * 1024;
  RDP_WINDOW_SIZE = 256 * 1024;
  RDP_FIRST_ATTEMPT = 1;

type
  TRdpCommand = (rcRequest, rcHostReady, rcClientReady, rcReject, rcClose, rcCredit, rcPing,
    rcFinish, rcData, rcRetry);
  TRdpRejectReason = (rrDeclined, rrUnavailable, rrBusy, rrPaused);

  TRdpHeader = packed record
    Version, Kind, Detail, Reserved: Byte;
    Id: TGUID;
    Offset: UInt64;
  end;

function EncodeRdpPacket(AKind: TRdpCommand; const AId: TGUID; AOffset: UInt64;
  ADetail: Byte; const AData: TBytes): TBytes;
function DecodeRdpPacket(const APacket: TBytes; AStreamData: Boolean;
  out AHeader: TRdpHeader): Boolean;

implementation

const
  RDP_WIRE_VERSION = 1;

{作用：封装 RDP 控制或数据。使用位置：Stable 专用会话。
 实现方法：添加版本、许可标识、累计字节位置和有界载荷。写入时间：2026-12-10 19:15。}
function EncodeRdpPacket(AKind: TRdpCommand; const AId: TGUID; AOffset: UInt64;
  ADetail: Byte; const AData: TBytes): TBytes;
var
  AHeader: TRdpHeader;
begin
  AHeader := Default(TRdpHeader);
  AHeader.Version := RDP_WIRE_VERSION;
  AHeader.Kind := Ord(AKind);
  AHeader.Detail := ADetail;
  AHeader.Id := AId;
  AHeader.Offset := AOffset;
  SetLength(Result, SizeOf(AHeader) + Length(AData));
  Move(AHeader, Result[0], SizeOf(AHeader));
  if Length(AData) <> 0 then
    Move(AData[0], Result[SizeOf(AHeader)], Length(AData));
end;

{作用：校验 RDP 包头与消息通道。使用位置：认证的 Stable 回调。
 实现方法：检查版本、命令、许可标识和数据长度，业务层再校验阶段和字节顺序。
 写入时间：2026-12-10 19:15。}
function DecodeRdpPacket(const APacket: TBytes; AStreamData: Boolean;
  out AHeader: TRdpHeader): Boolean;
var
  ASize: Integer;
begin
  ASize := Length(APacket) - SizeOf(AHeader);
  if (ASize < 0) or (ASize > RDP_CHUNK_SIZE) then
    Exit(False);
  Move(APacket[0], AHeader, SizeOf(AHeader));
  if (AHeader.Version <> RDP_WIRE_VERSION) or (AHeader.Kind > Byte(High(TRdpCommand))) or
    (AHeader.Reserved <> 0) or IsEqualGUID(AHeader.Id, TGUID.Empty) then
    Exit(False);
  if AStreamData then
    Result := (AHeader.Kind = Byte(rcData)) and (ASize <> 0)
  else
    Result := (AHeader.Kind <> Byte(rcData)) and (ASize = 0);
end;

end.
