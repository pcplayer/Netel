unit P2P.HolePunch.Protocol;

interface

uses
  System.SysUtils;

const
  HOLE_PUNCH_TAG = 129;
  HOLE_PUNCH_VERSION = 1;
  HOLE_PUNCH_IN_PLACE_VERSION = 2;
  HOLE_PUNCH_CONNECTION_KIND = 9;
  HOLE_PUNCH_MAX_NAME_BYTES = 120;

{$MINENUMSIZE 1}
type
  THolePunchKind = (hpProbe = 1, hpReply = 2, hpOffer = 3, hpReady = 4);

  THolePunchFrame = record
    Kind: THolePunchKind;
    Version: Byte;
    TransactionId, SenderId, Challenge: TGUID;
    Name: string;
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
 实现方法：写入定长头，追加 UTF-8 名称。写入时间：2026-11-29 01:00。}
function EncodeHolePunch(const AFrame: THolePunchFrame): TBytes;
var
  AHeader: THolePunchHeader;
  AName: TBytes;
begin
  AName := TEncoding.UTF8.GetBytes(AFrame.Name);
  if (Length(AName) = 0) or (Length(AName) > HOLE_PUNCH_MAX_NAME_BYTES) or
    IsEqualGUID(AFrame.TransactionId, TGUID.Empty) or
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
  SetLength(Result, SizeOf(AHeader) + Length(AName));
  Move(AHeader, Result[0], SizeOf(AHeader));
  Move(AName[0], Result[SizeOf(AHeader)], Length(AName));
end;

{作用：读取 Session 0 打洞命令载荷。使用位置：会话层分派之后。
 实现方法：验证长度、标记、版本、类型、GUID 和 UTF-8 名称。
 写入时间：2026-11-29 01:00。}
function DecodeHolePunch(const ABytes: TBytes; out AFrame: THolePunchFrame): Boolean;
var
  AHeader: THolePunchHeader;
  ANameBytes: TBytes;
begin
  Result := False;
  AFrame := Default(THolePunchFrame);
  if (Length(ABytes) <= SizeOf(AHeader)) or
    (Length(ABytes) > SizeOf(AHeader) + HOLE_PUNCH_MAX_NAME_BYTES) then
    Exit;
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Tag <> HOLE_PUNCH_TAG) or not (AHeader.Version in [HOLE_PUNCH_VERSION, HOLE_PUNCH_IN_PLACE_VERSION]) or
    not (AHeader.Kind in [Ord(hpProbe), Ord(hpReply), Ord(hpOffer), Ord(hpReady)]) or
    ((AHeader.Kind = Byte(hpReady)) and (AHeader.Version <> HOLE_PUNCH_IN_PLACE_VERSION)) or
    IsEqualGUID(AHeader.TransactionId, TGUID.Empty) or
    IsEqualGUID(AHeader.SenderId, TGUID.Empty) or
    IsEqualGUID(AHeader.Challenge, TGUID.Empty) then
    Exit;
  try
    AFrame.Name := TEncoding.UTF8.GetString(ABytes, SizeOf(AHeader),
      Length(ABytes) - SizeOf(AHeader));
  except
    on EEncodingError do
      Exit;
  end;
  ANameBytes := TEncoding.UTF8.GetBytes(AFrame.Name);
  if (Length(ANameBytes) <> Length(ABytes) - SizeOf(AHeader)) or
    not CompareMem(@ANameBytes[0], @ABytes[SizeOf(AHeader)], Length(ANameBytes)) then
    Exit;
  AFrame.Kind := THolePunchKind(AHeader.Kind);
  AFrame.Version := AHeader.Version;
  AFrame.TransactionId := AHeader.TransactionId;
  AFrame.SenderId := AHeader.SenderId;
  AFrame.Challenge := AHeader.Challenge;
  Result := True;
end;

end.
