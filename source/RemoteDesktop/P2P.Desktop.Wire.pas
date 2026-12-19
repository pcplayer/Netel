unit P2P.Desktop.Wire;

interface

{$MINENUMSIZE 1}

uses
  System.SysUtils;

const
  DESKTOP_WIRE_VERSION = 1;
  DESKTOP_PART_LIMIT = 32 * 1024;
  DESKTOP_FRAME_LIMIT = 10 * 1024 * 1024;
  DESKTOP_CONTINUOUS_MEDIA = 1; // H.264 和 JPEG 握手命令的 Value 位。

type
  TDesktopCommand = (dwOffer = 0, dwAccept = 1, dwRequest = 2, dwStarted = 3,
    dwStop = 4, dwWatchGroup = 5, dwApplied = 6, dwHeartbeat = 7, dwInput = 8,
    dwRelease = 9, dwViewOnly = 10, dwGroupAvailable = 11, dwResync = 12, dwReset = 13,
    dwGroupEnded = 14, dwOfferJpeg = 15, dwRequestJpeg = 16, dwWatchGroupJpeg = 17,
    dwStartedJpeg = 18);

  // 仅用于 dwStop.Detail，零兼容旧端与普通内部清理。
  TDesktopStopReason = (dsUnspecified, dsViewerClosed, dsHostStopped, dsDeclined,
    dsUnavailable, dsAccessEnded, dsGroupRemoved, dsViewReplaced);

  // 本协议使用小端整数和 Windows GUID 的内存布局。
  TDesktopControl = packed record
    Version: Byte;
    Kind: Byte;
    Mode: Byte;
    Detail: Byte;
    Id: TGUID;
    GroupId: TGUID;
    Sequence: Cardinal;
    X, Y, Value: Integer;
  end;

  TDesktopAssembly = class
  private
    FBuffer: TBytes;
    FOffset: Integer;
    FSequence: Cardinal;
  public
    function Receive(const AData: TBytes; const ALease: TGUID;
      AExpectedSequence: Cardinal; out AFrame: TBytes): Boolean;
    procedure Reset;
  end;

function EncodeDesktopControl(const AControl: TDesktopControl): TBytes;
function DecodeDesktopControl(const AData: TBytes; out AControl: TDesktopControl): Boolean;
function EncodeDesktopPart(const ALease: TGUID; ASequence: Cardinal;
  const AFrame: TBytes; AOffset: Integer; out ANext: Integer): TBytes;
function ReadDesktopPartLease(const AData: TBytes; out ALease: TGUID): Boolean;
function EncodeDesktopMediaStart(const ALease, AMediaId: TGUID): TBytes;
function DecodeDesktopMediaStart(const AData: TBytes; out ALease, AMediaId: TGUID): Boolean;

implementation

const
  DESKTOP_MEDIA_START_VERSION = 2;

type
  TDesktopMediaStart = packed record
    Version: Byte;
    Lease, MediaId: TGUID;
  end;

  TDesktopPartHeader = packed record
    Version: Byte;
    Lease: TGUID;
    Sequence: Cardinal;
    Total, Offset: Integer;
  end;

{作用：编码固定长度的桌面控制消息。使用位置：桌面服务发送。
 实现方法：填入协议版本并复制固定布局控制字段。写入时间：2026-12-10 11:30。}
function EncodeDesktopControl(const AControl: TDesktopControl): TBytes;
begin
  SetLength(Result, SizeOf(AControl));
  Move(AControl, Result[0], SizeOf(AControl));
  Result[0] := DESKTOP_WIRE_VERSION;
end;

{作用：验证桌面控制消息。使用位置：桌面服务收包。
 实现方法：检查固定长度、版本、权限与命令范围后才由服务处理语义。写入时间：2026-12-10 11:30。}
function DecodeDesktopControl(const AData: TBytes; out AControl: TDesktopControl): Boolean;
begin
  AControl := Default(TDesktopControl);
  if Length(AData) <> SizeOf(AControl) then
    Exit(False);
  Move(AData[0], AControl, SizeOf(AControl));
  Result := (AControl.Version = DESKTOP_WIRE_VERSION) and
    (Integer(AControl.Kind) <= Ord(High(TDesktopCommand))) and (AControl.Mode <= 1) and
    not IsEqualGUID(AControl.Id, TGUID.Empty);
end;

{作用：生成一块有界的压缩画面。使用位置：Stable 画面分批发送。
 实现方法：先验证帧大小和偏移，再按单条消息的可用容量形成分片。写入时间：2026-12-10 11:30。}
function EncodeDesktopPart(const ALease: TGUID; ASequence: Cardinal;
  const AFrame: TBytes; AOffset: Integer; out ANext: Integer): TBytes;
var
  AHeader: TDesktopPartHeader;
  ACount: Integer;
begin
  Result := nil;
  ANext := AOffset;
  if (ASequence = 0) or IsEqualGUID(ALease, TGUID.Empty) or (AOffset < 0) or
    (AOffset >= Length(AFrame)) or (Length(AFrame) > DESKTOP_FRAME_LIMIT) then
    Exit;
  AHeader.Version := DESKTOP_WIRE_VERSION;
  AHeader.Lease := ALease;
  AHeader.Sequence := ASequence;
  AHeader.Total := Length(AFrame);
  AHeader.Offset := AOffset;
  ACount := Length(AFrame) - AOffset;
  if ACount > DESKTOP_PART_LIMIT - SizeOf(AHeader) then
    ACount := DESKTOP_PART_LIMIT - SizeOf(AHeader);
  SetLength(Result, SizeOf(AHeader) + ACount);
  Move(AHeader, Result[0], SizeOf(AHeader));
  Move(AFrame[AOffset], Result[SizeOf(AHeader)], ACount);
  ANext := AOffset + ACount;
end;

{作用：验证分片边界。使用位置：查找许可和组装前。
 实现方法：限定累计大小、序号及当前片段的长度。写入时间：2026-12-10 11:30。}
function ReadDesktopPart(const AData: TBytes; out AHeader: TDesktopPartHeader): Boolean;
begin
  AHeader := Default(TDesktopPartHeader);
  if (Length(AData) <= SizeOf(AHeader)) or (Length(AData) > DESKTOP_PART_LIMIT) then
    Exit(False);
  Move(AData[0], AHeader, SizeOf(AHeader));
  Result := (AHeader.Version = DESKTOP_WIRE_VERSION) and (AHeader.Sequence <> 0) and
    not IsEqualGUID(AHeader.Lease, TGUID.Empty) and (AHeader.Total > 0) and
    (AHeader.Total <= DESKTOP_FRAME_LIMIT) and (AHeader.Offset >= 0) and
    (AHeader.Offset < AHeader.Total) and
    (Length(AData) - SizeOf(AHeader) <= AHeader.Total - AHeader.Offset);
end;

{作用：提取分片所属许可。使用位置：媒体接收入口。
 实现方法：先校验报头和大小，返回许可标识以查找当前观看。写入时间：2026-12-10 11:30。}
function ReadDesktopPartLease(const AData: TBytes; out ALease: TGUID): Boolean;
var
  AHeader: TDesktopPartHeader;
begin
  Result := ReadDesktopPart(AData, AHeader);
  ALease := AHeader.Lease;
end;

{作用：开始一个连续视频代次。使用位置：新 IDR 的第一个分片之前。
 实现方法：同一 Stable 媒体通道按序交付许可及新代次。写入时间：2026-12-19 01:41。}
function EncodeDesktopMediaStart(const ALease, AMediaId: TGUID): TBytes;
var
  AHeader: TDesktopMediaStart;
begin
  AHeader.Version := DESKTOP_MEDIA_START_VERSION;
  AHeader.Lease := ALease;
  AHeader.MediaId := AMediaId;
  SetLength(Result, SizeOf(AHeader));
  Move(AHeader, Result[0], SizeOf(AHeader));
end;

{作用：区分新媒体代次标记与普通画面分片。使用位置：媒体通道接收。
 实现方法：验证固定布局及新代次标识，许可由调用方核对。写入时间：2026-12-19 01:41。}
function DecodeDesktopMediaStart(const AData: TBytes; out ALease, AMediaId: TGUID): Boolean;
var
  AHeader: TDesktopMediaStart;
begin
  if (Length(AData) <> SizeOf(AHeader)) or (AData[0] <> DESKTOP_MEDIA_START_VERSION) then
    Exit(False);
  Move(AData[0], AHeader, SizeOf(AHeader));
  ALease := AHeader.Lease;
  AMediaId := AHeader.MediaId;
  Result := not IsEqualGUID(ALease, TGUID.Empty) and not IsEqualGUID(AMediaId, TGUID.Empty);
end;

{作用：顺序恢复一条完整编解码载荷。使用位置：单观看者媒体接收。
 实现方法：只为第一个匹配片分配缓冲，完成后转移缓冲所有权。写入时间：2026-12-10 11:30。}
function TDesktopAssembly.Receive(const AData: TBytes; const ALease: TGUID;
  AExpectedSequence: Cardinal; out AFrame: TBytes): Boolean;
var
  AHeader: TDesktopPartHeader;
  ACount: Integer;
begin
  AFrame := nil;
  Result := False;
  if not ReadDesktopPart(AData, AHeader) or not IsEqualGUID(AHeader.Lease, ALease) or
    (AHeader.Sequence <> AExpectedSequence) or (AHeader.Offset <> FOffset) then
    Exit;
  if FOffset = 0 then
  begin
    FSequence := AHeader.Sequence;
    SetLength(FBuffer, AHeader.Total);
  end
  else if (AHeader.Sequence <> FSequence) or (Length(FBuffer) <> AHeader.Total) then
    Exit;
  ACount := Length(AData) - SizeOf(AHeader);
  Move(AData[SizeOf(AHeader)], FBuffer[FOffset], ACount);
  Inc(FOffset, ACount);
  if FOffset = Length(FBuffer) then
  begin
    AFrame := FBuffer;
    Reset;
  end;
  Result := True;
end;

{作用：清理待组装媒体。使用位置：交付完成、超时或观看结束。
 实现方法：释放分配并重置顺序校验。写入时间：2026-12-10 11:30。}
procedure TDesktopAssembly.Reset;
begin
  FBuffer := nil;
  FOffset := 0;
  FSequence := 0;
end;

end.
