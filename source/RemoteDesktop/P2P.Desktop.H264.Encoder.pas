unit P2P.Desktop.H264.Encoder;

interface

uses
  System.SysUtils, P2P.Desktop.Types, P2P.Desktop.H264;

type
  TDesktopH264RateMode = (dhmSystem, dhmCbr, dhmQvbr);

const
  DESKTOP_H264_DEFAULT_QUALITY = 70;
  DESKTOP_H264_RATE_MODE_NAMES: array[TDesktopH264RateMode] of string =
    ('System', 'CBR', 'QVBR');

type
  TDesktopH264Encoder = class(TDesktopH264Transform)
  private
    FBitrate, FQuality: Cardinal;
    FRateMode: TDesktopH264RateMode;
    FWidth, FHeight, FEncodedWidth, FEncodedHeight: Integer;
    FLive: Boolean;
    FTimeOrigin: Int64;
    function ToNv12(const AFrame: TDesktopFrame): TBytes;
    function SetCodecValue(const AKey: TGUID; AValue: Cardinal): HRESULT;
    procedure CheckRateMode(ARateMode: TDesktopH264RateMode);
  public
    constructor Create(ABitrate: Cardinal = DESKTOP_H264_BITRATE;
      ARateMode: TDesktopH264RateMode = dhmSystem; AQuality: Cardinal = DESKTOP_H264_DEFAULT_QUALITY;
      AWidth: Integer = 0; AHeight: Integer = 0; ALive: Boolean = False);
    function Encode(const AFullFrame: TDesktopFrame; out APacket: TBytes;
      ACaptureTime: Int64 = 0): Boolean;
    function TrySetBitrate(ABitrate: Cardinal): Boolean;
    property Bitrate: Cardinal read FBitrate;
    property RateMode: TDesktopH264RateMode read FRateMode;
    property Quality: Cardinal read FQuality;
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
  end;

implementation

uses
  System.Math, System.Win.ComObj, Winapi.Windows, Winapi.DirectShow9,
  P2P.Desktop.MediaFoundation;

const
  H264_MEAN_BITRATE: TGUID = '{F7222374-2144-4815-B550-A37F8E12EE52}';
  H264_RATE_CONTROL_MODE: TGUID = '{1C0608E9-370C-4710-8A58-CB6181C42423}';
  H264_COMMON_QUALITY: TGUID = '{FCBF57A3-7EA5-4B0C-9644-69B40C39C391}';
  MF_RATE_CONTROL_MODES: array[TDesktopH264RateMode] of Cardinal = (0, 0, 3);

{作用：创建单向 H.264 编码器。
 使用位置：新屏幕发送流开始时。
 实现方法：设置码率控制模式及目标，协商 AVC 输出和 NV12 输入。
 写入时间：2026-12-10 10:33。}
constructor TDesktopH264Encoder.Create(ABitrate: Cardinal; ARateMode: TDesktopH264RateMode;
  AQuality: Cardinal; AWidth, AHeight: Integer; ALive: Boolean);
var
  AFps: Cardinal;
begin
  if ((AWidth <> 0) or (AHeight <> 0)) and not DesktopSizeValid(AWidth, AHeight) then
    raise EArgumentOutOfRangeException.Create('H.264 desktop dimensions are outside the supported range');
  FWidth := AWidth;
  FHeight := AHeight;
  FLive := ALive;
  if FWidth = 0 then
  begin
    FEncodedWidth := DESKTOP_H264_WIDTH;
    FEncodedHeight := DESKTOP_H264_HEIGHT;
  end
  else
  begin
    FEncodedWidth := H264AlignedSize(FWidth);
    FEncodedHeight := H264AlignedSize(FHeight);
  end;
  if (ABitrate < DESKTOP_H264_MIN_BITRATE) or (ABitrate > DESKTOP_H264_MAX_BITRATE) then
    raise EArgumentOutOfRangeException.Create('H.264 bitrate is outside 250000..20000000 bit/s');
  if AQuality > 100 then
    raise EArgumentOutOfRangeException.Create('H.264 QVBR quality is outside 0..100');
  inherited Create(CLSID_H264_ENCODER);
  if ARateMode <> dhmSystem then
  begin
    OleCheck(SetCodecValue(H264_RATE_CONTROL_MODE, MF_RATE_CONTROL_MODES[ARateMode]));
    if ARateMode = dhmQvbr then
      OleCheck(SetCodecValue(H264_COMMON_QUALITY, AQuality))
    else
      OleCheck(SetCodecValue(H264_MEAN_BITRATE, ABitrate));
  end;
  AFps := DESKTOP_H264_FPS;
  if FLive then
    AFps := DESKTOP_H264_LIVE_FPS;
  OleCheck(Transform.SetOutputType(0,
    CreateDesktopH264Type(MF_H264, ABitrate, FEncodedWidth, FEncodedHeight, AFps), 0));
  OleCheck(Transform.SetInputType(0,
    CreateDesktopH264Type(MF_NV12, 0, FEncodedWidth, FEncodedHeight, AFps), 0));
  StartStreaming;
  if ARateMode <> dhmSystem then
    CheckRateMode(ARateMode);
  FRateMode := ARateMode;
  FBitrate := ABitrate;
  if FRateMode = dhmQvbr then
  begin
    FBitrate := 0;
    FQuality := AQuality;
  end;
end;

{作用：复核传输类型确定后的码率控制模式。使用位置：创建显式模式的编码器时。
 实现方法：读取 ICodecAPI 实际模式，拒绝未经编码器确认的参数。
 写入时间：2026-12-10 13:44。}
procedure TDesktopH264Encoder.CheckRateMode(ARateMode: TDesktopH264RateMode);
var
  ACodec: ICodecAPI;
  AMode: OleVariant;
begin
  if not Supports(Transform, ICodecAPI, ACodec) then
    OleCheck(E_NOINTERFACE);
  OleCheck(ACodec.GetValue(H264_RATE_CONTROL_MODE, AMode));
  if Cardinal(AMode) <> MF_RATE_CONTROL_MODES[ARateMode] then
    OleCheck(E_FAIL);
end;

{作用：设置 Windows H.264 编码器属性。使用位置：初始化或热更新。
 实现方法：通过 ICodecAPI 写入约定的无符号 32 位值并返回 HRESULT。
 写入时间：2026-12-10 13:41。}
function TDesktopH264Encoder.SetCodecValue(const AKey: TGUID; AValue: Cardinal): HRESULT;
var
  ACodec: ICodecAPI;
  AVariant: OleVariant;
begin
  if not Supports(Transform, ICodecAPI, ACodec) then
    Exit(E_NOINTERFACE);
  TVarData(AVariant).VType := varLongWord;
  TVarData(AVariant).VLongWord := AValue;
  Result := ACodec.SetValue(AKey, AVariant);
end;

{作用：调整编码器的平均目标码率。
 使用位置：同一编码线程两次提交画面之间。
 实现方法：由 Media Foundation 编码器确认更新后记录新设置。
 写入时间：2026-12-10 09:57。}
function TDesktopH264Encoder.TrySetBitrate(ABitrate: Cardinal): Boolean;
begin
  Result := False;
  if (FRateMode = dhmQvbr) or (ABitrate < DESKTOP_H264_MIN_BITRATE) or
    (ABitrate > DESKTOP_H264_MAX_BITRATE) then
    Exit;
  if ABitrate = FBitrate then
    Exit(True);
  Result := SetCodecValue(H264_MEAN_BITRATE, ABitrate) = S_OK;
  if Result then
    FBitrate := ABitrate;
end;

{作用：生成编码器使用的 NV12 帧。
 使用位置：完整 DXGI 画面送入 H.264 前。
 实现方法：原尺寸路径保留像素并填充边缘，旧接口使用 1080p 画布。
 写入时间：2026-12-08 02:48。}
function TDesktopH264Encoder.ToNv12(const AFrame: TDesktopFrame): TBytes;
var
  APixels: TBytes;
  AW, AH, ALeft, ATop, AX, AY, ASource, AC: Integer;
  AR, AG, AB, ASumU, ASumV, AOffset, APixelCount: Integer;
  ANativeSize: Boolean;
begin
  if not DesktopFrameValid(AFrame) or (AFrame.BaseFrameId <> 0) then
    raise EArgumentException.Create('H.264 input must be a complete desktop frame');
  APixels := AFrame.Updates[0].Pixels;
  if FWidth = 0 then
  begin
    AW := Min(FEncodedWidth, FEncodedHeight * AFrame.Width div AFrame.Height) and not 1;
    AH := Min(FEncodedHeight, FEncodedWidth * AFrame.Height div AFrame.Width) and not 1;
    ALeft := ((FEncodedWidth - AW) div 2) and not 1;
    ATop := ((FEncodedHeight - AH) div 2) and not 1;
  end
  else
  begin
    if (AFrame.Width <> FWidth) or (AFrame.Height <> FHeight) then
      raise EArgumentException.Create('H.264 frame dimensions changed');
    AW := (FWidth + 1) and not 1;
    AH := (FHeight + 1) and not 1;
    ALeft := 0;
    ATop := 0;
  end;
  ANativeSize := (AFrame.Width = AW) and (AFrame.Height = AH);
  APixelCount := FEncodedWidth * FEncodedHeight;
  SetLength(Result, APixelCount * 3 div 2);
  if (AW <> FEncodedWidth) or (AH <> FEncodedHeight) then
  begin
    FillChar(Result[0], APixelCount, 16);
    FillChar(Result[APixelCount], APixelCount div 2, 128);
  end;
  for AY := 0 to AH div 2 - 1 do
    for AX := 0 to AW div 2 - 1 do
    begin
      ASumU := 0;
      ASumV := 0;
      for AC := 0 to 3 do
      begin
        if ANativeSize then
          ASource := ((AY * 2 + AC div 2) * AFrame.Width + AX * 2 + AC mod 2) *
            DESKTOP_PIXEL_BYTES
        else if FWidth <> 0 then
          ASource := (Min(AY * 2 + AC div 2, FHeight - 1) * FWidth +
            Min(AX * 2 + AC mod 2, FWidth - 1)) * DESKTOP_PIXEL_BYTES
        else
          ASource := (((AY * 2 + AC div 2) * AFrame.Height div AH) * AFrame.Width +
            (AX * 2 + AC mod 2) * AFrame.Width div AW) * DESKTOP_PIXEL_BYTES;
        AB := APixels[ASource];
        AG := APixels[ASource + 1];
        AR := APixels[ASource + 2];
        ASumU := ASumU - 38 * AR - 74 * AG + 112 * AB;
        ASumV := ASumV + 112 * AR - 94 * AG - 18 * AB;
        AOffset := (ATop + AY * 2 + AC div 2) * FEncodedWidth + ALeft + AX * 2 + AC mod 2;
        Result[AOffset] := 16 + (66 * AR + 129 * AG + 25 * AB + 128) div 256;
      end;
      AOffset := APixelCount + (ATop div 2 + AY) * FEncodedWidth + ALeft + AX * 2;
      Result[AOffset] := 128 + ASumU div 1024;
      Result[AOffset + 1] := 128 + ASumV div 1024;
    end;
end;

{作用：将一张桌面快照编码为独立传输的 AVC 样本。
 使用位置：发送者持有的 H.264 编码实例。
 实现方法：保留编码器参考状态并封装实际输出帧号。
 写入时间：2026-12-08 02:48。}
function TDesktopH264Encoder.Encode(const AFullFrame: TDesktopFrame; out APacket: TBytes;
  ACaptureTime: Int64): Boolean;
var
  AData: TBytes;
  AHeader: TH264LiveHeader;
  AHeaderSize: Integer;
  ATime: Int64;
begin
  AHeader.Native.Header.Magic := H264_MAGIC;
  AHeaderSize := SizeOf(AHeader.Native.Header);
  ATime := 0;
  if FWidth <> 0 then
  begin
    AHeader.Native.Header.Magic := H264_NATIVE_MAGIC;
    AHeader.Native.Width := FWidth;
    AHeader.Native.Height := FHeight;
    AHeaderSize := SizeOf(AHeader.Native);
  end;
  if FLive then
  begin
    if (ACaptureTime <= 0) or (FWidth = 0) then
      raise EArgumentException.Create('Live H.264 requires a native frame and capture time');
    if FTimeOrigin = 0 then
      FTimeOrigin := ACaptureTime - 1;
    ATime := ACaptureTime - FTimeOrigin;
    AHeader.Native.Header.Magic := H264_LIVE_MAGIC;
    AHeaderSize := SizeOf(AHeader);
  end;
  Result := Process(ToNv12(AFullFrame), AFullFrame.FrameId, AData, AHeader.Native.Header.FrameId, ATime);
  if not Result then
    Exit;
  AHeader.SampleTime := OutputTime;
  SetLength(APacket, AHeaderSize + Length(AData));
  Move(AHeader, APacket[0], AHeaderSize);
  Move(AData[0], APacket[AHeaderSize], Length(AData));
end;

end.
