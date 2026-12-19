unit P2P.StableFrames;

interface

uses
  System.SysUtils;

const
  StableVersion = 4;
  StableAckDelay = 2;
  StablePacketSpan = 65536;
  StableAckRangeLimit = 64;
  StableAckFingerprintHistoryLimit = 8192;
  StableDataFrame = 1;
  StableAckFrame = 2;
  StableProbeFrame = 3;
  StableCloseFrame = 4;
  StableCloseAckFrame = 5;
  StableMaxMessage = 256 * 1024;
  StableChannelWindow = 4;
  StableMaxNumber = (UInt64(1) shl 62) - 1;

type
  TStablePacketRange = packed record
    First, Last: UInt64;
  end;

  TStableDataHeader = packed record
    Kind: Byte;
    PacketNo: UInt64;
    ChannelId: UInt64;
    MessageNo: UInt64;
    TotalLength: UInt32;
  end;

  TStableAckHeader = packed record
    Kind: Byte;
    AckThrough: UInt64;
    ChannelId: UInt64;
    DeliveredThrough: UInt64;
    RangeCount: Word;
  end;

  TStableChannelHeader = packed record
    Kind: Byte;
    ChannelId: UInt64;
  end;

function ReadStableData(const ABytes: TBytes; out AHeader: TStableDataHeader): Boolean;
{作用：校验包含多个确认范围的 ACK 帧。
 使用位置：Connection 入队校验及 ReliableEngine 结算前。
 实现方法：验证头部、长度、范围边界、降序及范围间的未确认缺口。
 写入时间：2026-11-19 18:20。}
function TryReadStableAck(const ABytes: TBytes; out AHeader: TStableAckHeader): Boolean;
{作用：读取已验证 ACK 帧中的指定确认范围。
 使用位置：ReliableEngine 校验包号范围并结算时。
 实现方法：按固定头长度与范围索引复制范围记录。
 写入时间：2026-11-19 18:20。}
function GetStableAckRange(const ABytes: TBytes; AIndex: Integer): TStablePacketRange;
function StableAckFingerprint(const ABytes: TBytes): UInt64; overload;
function StableAckFingerprint(ABytes: PByte; ACount: Integer): UInt64; overload;
function ReadStableChannel(const ABytes: TBytes; out AHeader: TStableChannelHeader): Boolean;

implementation

{作用：校验 Stable 逻辑分片数据帧。
 使用位置：可靠引擎缓存或组装入站分片前。
 实现方法：验证编号和消息字段，并限制载荷不超过消息总长。
 写入时间：2026-11-19 21:21。}
function ReadStableData(const ABytes: TBytes; out AHeader: TStableDataHeader): Boolean;
begin
  if Length(ABytes) <= SizeOf(AHeader) then
    Exit(False);
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  Result := (AHeader.Kind = StableDataFrame) and
    (AHeader.PacketNo > 0) and (AHeader.PacketNo <= StableMaxNumber) and
    (AHeader.ChannelId <= StableMaxNumber) and
    (AHeader.MessageNo > 0) and (AHeader.MessageNo <= StableMaxNumber) and
    (AHeader.TotalLength <= StableMaxMessage) and
    (UInt32(Length(ABytes) - SizeOf(AHeader)) <= AHeader.TotalLength);
end;

function TryReadStableAck(const ABytes: TBytes; out AHeader: TStableAckHeader): Boolean;
var
  AIndex: Integer;
  AOffset: Integer;
  ARange: TStablePacketRange;
  APrevious: TStablePacketRange;
begin
  AHeader := Default(TStableAckHeader);
  if Length(ABytes) < SizeOf(AHeader) then
    Exit(False);
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Kind <> StableAckFrame) or
    (AHeader.RangeCount > StableAckRangeLimit) or
    (Length(ABytes) <> SizeOf(AHeader) +
      AHeader.RangeCount * SizeOf(TStablePacketRange)) or
    (AHeader.AckThrough > StableMaxNumber) or
    (AHeader.ChannelId > StableMaxNumber) or
    (AHeader.DeliveredThrough > StableMaxNumber) then
    Exit(False);
  AOffset := SizeOf(AHeader);
  for AIndex := 0 to AHeader.RangeCount - 1 do
  begin
    Move(ABytes[AOffset], ARange, SizeOf(ARange));
    if (ARange.First <= AHeader.AckThrough) or
      (ARange.First > ARange.Last) or (ARange.Last > StableMaxNumber) then
      Exit(False);
    if AIndex > 0 then
      if (APrevious.First <= ARange.Last) or
        (APrevious.First - ARange.Last <= 1) then
        Exit(False);
    APrevious := ARange;
    Inc(AOffset, SizeOf(ARange));
  end;
  Result := True;
end;

{作用：读取已校验 ACK 帧内指定的逻辑分片序号范围。
 使用位置：发送端逐项结算被确认的逻辑分片。
 实现方法：按固定头长和范围索引复制范围记录。
 写入时间：2026-11-19 21:21。}
function GetStableAckRange(const ABytes: TBytes; AIndex: Integer): TStablePacketRange;
var
  AOffset: Integer;
  AHeader: TStableAckHeader;
begin
  if (AIndex < 0) or (Length(ABytes) < SizeOf(TStableAckHeader)) then
    raise EArgumentOutOfRangeException.Create('Invalid Stable ACK range index');
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.RangeCount > StableAckRangeLimit) or
    (AIndex >= AHeader.RangeCount) or
    (Length(ABytes) <> SizeOf(AHeader) +
      AHeader.RangeCount * SizeOf(TStablePacketRange)) then
    raise EArgumentOutOfRangeException.Create('Stable ACK range is outside the frame');
  AOffset := SizeOf(TStableAckHeader) + AIndex * SizeOf(TStablePacketRange);
  Move(ABytes[AOffset], Result, SizeOf(Result));
end;

{作用：为完整 ACK 帧编码计算稳定的诊断指纹。
 使用位置：关联接收端重复 DATA 回复 ACK 与发送端收到的 ACK。
 实现方法：将动态数组的指针和有效字节数交给共同的哈希实现。
 写入时间：2026-11-19 22:20。}
function StableAckFingerprint(const ABytes: TBytes): UInt64;
begin
  Result := StableAckFingerprint(PByte(Pointer(ABytes)), Length(ABytes));
end;

{作用：为指定有效范围内的 ACK 字节计算指纹。
 使用位置：固定 ACK 编码记录及接收端的动态字节数组。
 实现方法：按有效字节数计算双模 32 位滚动哈希并组合为 64 位值。
 写入时间：2026-11-22 21:23。}
function StableAckFingerprint(ABytes: PByte; ACount: Integer): UInt64;
var
  AIndex: Integer;
  AHash1, AHash2: UInt64;
begin
  AHash1 := 2166136261;
  AHash2 := 2246822519;
  for AIndex := 0 to ACount - 1 do
  begin
    AHash1 := (AHash1 * 16777619 + ABytes^ + 1) mod 4294967291;
    AHash2 := (AHash2 * 65599 + ABytes^ + 1) mod 4294967279;
    Inc(ABytes);
  end;
  Result := (AHash1 shl 32) or AHash2;
end;

{作用：校验 Stable 通道控制帧。
 使用位置：可靠引擎处理探测和关闭命令前。
 实现方法：检查帧长、类型和通道编号上界。
 写入时间：2026-11-19 21:21。}
function ReadStableChannel(const ABytes: TBytes; out AHeader: TStableChannelHeader): Boolean;
begin
  if Length(ABytes) <> SizeOf(AHeader) then
    Exit(False);
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  Result := (AHeader.Kind in [StableProbeFrame, StableCloseFrame, StableCloseAckFrame]) and
    (AHeader.ChannelId <= StableMaxNumber);
end;

end.
