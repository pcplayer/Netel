unit P2P.HolePunch.Protocol;

interface

uses
  System.SysUtils;

const
  HOLE_PUNCH_TAG = 129;
  HOLE_PUNCH_VERSION = 1;
  HOLE_PUNCH_IN_PLACE_VERSION = 2;
  HOLE_PUNCH_CONNECTION_KIND = 9;

{$MINENUMSIZE 1}
type
  THolePunchKind = (hpProbe = 1, hpReply = 2, hpOffer = 3, hpReady = 4);

  THolePunchFrame = record
    Kind: THolePunchKind;
    Version: Byte;
    TransactionId, SenderId, Challenge: TGUID;
  end;

function EncodeHolePunch(const AFrame: THolePunchFrame): TBytes;
function DecodeHolePunch(const ABytes: TBytes; out AFrame: THolePunchFrame): Boolean;

implementation

type
  THolePunchHeader = packed record
    Tag, Version, Kind: Byte;
    TransactionId, SenderId, Challenge: TGUID;
  end;

{作用：生成 Session 0 打洞命令载荷。使用位置：发送探测或应答时。
 实现方法：写入固定长度的命令头和三个 GUID。写入时间：2026-11-29 01:00。}
function EncodeHolePunch(const AFrame: THolePunchFrame): TBytes;
var
  AHeader: THolePunchHeader;
begin
  if IsEqualGUID(AFrame.TransactionId, TGUID.Empty) or
    IsEqualGUID(AFrame.SenderId, TGUID.Empty) or
    IsEqualGUID(AFrame.Challenge, TGUID.Empty) then
    raise EArgumentException.Create('Invalid hole-punch frame');
  AHeader.Tag := HOLE_PUNCH_TAG;
  AHeader.Version := AFrame.Version;
  if AHeader.Version = 0 then
    AHeader.Version := HOLE_PUNCH_VERSION;
  if not (AHeader.Version in [HOLE_PUNCH_VERSION, HOLE_PUNCH_IN_PLACE_VERSION]) or
    ((AFrame.Kind = hpReady) and (AHeader.Version <> HOLE_PUNCH_IN_PLACE_VERSION)) then
    raise EArgumentException.Create('Invalid hole-punch version');
  AHeader.Kind := Ord(AFrame.Kind);
  AHeader.TransactionId := AFrame.TransactionId;
  AHeader.SenderId := AFrame.SenderId;
  AHeader.Challenge := AFrame.Challenge;
  SetLength(Result, SizeOf(AHeader));
  Move(AHeader, Result[0], SizeOf(AHeader));
end;

{作用：读取 Session 0 打洞命令载荷。使用位置：会话层分派之后。
 实现方法：验证固定长度、标记、版本、类型和 GUID。
 写入时间：2026-11-29 01:00。}
function DecodeHolePunch(const ABytes: TBytes; out AFrame: THolePunchFrame): Boolean;
var
  AHeader: THolePunchHeader;
begin
  Result := False;
  AFrame := Default(THolePunchFrame);
  if Length(ABytes) <> SizeOf(AHeader) then
    Exit;
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Tag <> HOLE_PUNCH_TAG) or not (AHeader.Version in [HOLE_PUNCH_VERSION, HOLE_PUNCH_IN_PLACE_VERSION]) or
    not (AHeader.Kind in [Ord(hpProbe), Ord(hpReply), Ord(hpOffer), Ord(hpReady)]) or
    ((AHeader.Kind = Byte(hpReady)) and (AHeader.Version <> HOLE_PUNCH_IN_PLACE_VERSION)) or
    IsEqualGUID(AHeader.TransactionId, TGUID.Empty) or
    IsEqualGUID(AHeader.SenderId, TGUID.Empty) or
    IsEqualGUID(AHeader.Challenge, TGUID.Empty) then
    Exit;
  AFrame.Kind := THolePunchKind(AHeader.Kind);
  AFrame.Version := AHeader.Version;
  AFrame.TransactionId := AHeader.TransactionId;
  AFrame.SenderId := AHeader.SenderId;
  AFrame.Challenge := AHeader.Challenge;
  Result := True;
end;

end.
