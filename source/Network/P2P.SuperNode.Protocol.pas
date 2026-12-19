unit P2P.SuperNode.Protocol;

interface

uses
  System.SysUtils, P2P.Comm.Intf;

const
  SUPER_NODE_PROBE_VERSION = $53;

{$MINENUMSIZE 1}
type
  TSuperNodeProbeKind = (spReachability = 1, spForwarded = 2);

  TSuperNodeProbe = packed record
    Tag, Version: Byte;
    Kind: TSuperNodeProbeKind;
    Slot: Byte;
    RoundId, Proof: TGUID;
  end;

function MakeSuperNodeProbe(AKind: TSuperNodeProbeKind; ASlot: Byte;
  const ARoundId, AProof: TGUID): TBytes;
function ReadSuperNodeProbe(const ABytes: TBytes; AOffset, ACount: Integer;
  out AProbe: TSuperNodeProbe): Boolean;
function IsPublicProbeEndpoint(const AEndpoint: TPeerEndpoint): Boolean;

implementation

uses
  IdGlobal, P2P.HolePunch.Protocol;

{作用：编码验证报文。使用位置：协作者通过 Session 0 直发或转发。
 实现方法：沿用建连前命令族，以独立版本字节和定长载荷分派。
 写入时间：2026-12-13 13:35。}
function MakeSuperNodeProbe(AKind: TSuperNodeProbeKind; ASlot: Byte;
  const ARoundId, AProof: TGUID): TBytes;
var
  AProbe: TSuperNodeProbe;
begin
  AProbe.Tag := HOLE_PUNCH_TAG;
  AProbe.Version := SUPER_NODE_PROBE_VERSION;
  AProbe.Kind := AKind;
  AProbe.Slot := ASlot;
  AProbe.RoundId := ARoundId;
  AProbe.Proof := AProof;
  SetLength(Result, SizeOf(AProbe));
  Move(AProbe, Result[0], SizeOf(AProbe));
end;

{作用：验证独立命令布局。使用位置：转发及 Session 0 输入分派。
 实现方法：检查精确长度、命令类型、槽位和两个挑战标识。
 写入时间：2026-12-13 13:35。}
function ReadSuperNodeProbe(const ABytes: TBytes; AOffset, ACount: Integer;
  out AProbe: TSuperNodeProbe): Boolean;
begin
  if (ACount <> SizeOf(AProbe)) or (AOffset < 0) or (AOffset > Length(ABytes) - ACount) then
    Exit(False);
  if (ABytes[AOffset] <> HOLE_PUNCH_TAG) or
    (ABytes[AOffset + 1] <> SUPER_NODE_PROBE_VERSION) or
    not (ABytes[AOffset + 2] in [Ord(spReachability), Ord(spForwarded)]) then
    Exit(False);
  Move(ABytes[AOffset], AProbe, SizeOf(AProbe));
  Result := (AProbe.Slot <= 1) and not IsEqualGUID(AProbe.RoundId, TGUID.Empty) and
    not IsEqualGUID(AProbe.Proof, TGUID.Empty);
end;

{作用：限制外部探测目标。使用位置：RPC 输入和 UDP 来源检查。
 实现方法：只接受规范 IPv4 单播并排除本地、共享、文档及保留地址。
 写入时间：2026-12-13 13:35。}
function IsPublicProbeEndpoint(const AEndpoint: TPeerEndpoint): Boolean;
var
  AOctets: TArray<string>;
  AFirst, ASecond, AThird: Integer;
begin
  if (AEndpoint.Port = 0) or (Length(AEndpoint.IP) < 7) or (Length(AEndpoint.IP) > 15) or
    (MakeCanonicalIPv4Address(AEndpoint.IP) <> AEndpoint.IP) then
    Exit(False);
  AOctets := AEndpoint.IP.Split(['.']);
  AFirst := StrToInt(AOctets[0]);
  ASecond := StrToInt(AOctets[1]);
  AThird := StrToInt(AOctets[2]);
  Result := not (AFirst in [0, 10, 127, 224..255]) and
    not ((AFirst = 100) and (ASecond in [64..127])) and
    not ((AFirst = 169) and (ASecond = 254)) and
    not ((AFirst = 172) and (ASecond in [16..31])) and
    not ((AFirst = 192) and ((ASecond = 168) or (ASecond = 0) or
      ((ASecond = 88) and (AThird = 99)))) and
    not ((AFirst = 198) and ((ASecond in [18, 19]) or
      ((ASecond = 51) and (AThird = 100)))) and
    not ((AFirst = 203) and (ASecond = 0) and (AThird = 113));
end;

end.
