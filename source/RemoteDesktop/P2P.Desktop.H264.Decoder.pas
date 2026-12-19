unit P2P.Desktop.H264.Decoder;

interface

uses
  System.SysUtils, P2P.Desktop.Types, P2P.Desktop.H264;

type
  TDesktopH264Decoder = class(TDesktopH264Transform)
  private
    FWidth, FHeight: Integer;
  protected
    procedure SelectOutput; override;
  public
    constructor Create(AWidth: Integer = DESKTOP_H264_WIDTH; AHeight: Integer = DESKTOP_H264_HEIGHT);
    property Width: Integer read FWidth;
    property Height: Integer read FHeight;
    function Decode(const APacket: TBytes; out AFrame: TDesktopFrame): Boolean;
  end;

implementation

uses
  System.Types, System.Math, System.Win.ComObj, Winapi.Windows,
  P2P.Desktop.MediaFoundation;

{作用：创建单向的 H.264 解码器。
 使用位置：接收新的完整视频流时。
 实现方法：配置 AVC 输入并协商 NV12 输出。
 写入时间：2026-12-10 10:33。}
constructor TDesktopH264Decoder.Create(AWidth, AHeight: Integer);
begin
  inherited Create(CLSID_H264_DECODER);
  FWidth := AWidth;
  FHeight := AHeight;
  OleCheck(Transform.SetInputType(0, CreateDesktopH264Type(MF_H264, 0, FWidth, FHeight), 0));
  SelectOutput;
  StartStreaming;
end;

{作用：从解码器提供的格式中选择 NV12。
 使用位置：解码初始化和媒体格式重新协商。
 实现方法：核对格式和受支持的画面大小。
 写入时间：2026-12-08 02:48。}
procedure TDesktopH264Decoder.SelectOutput;
var
  AType: IMFAttributes;
  ASubtype: TGUID;
  ASize: UInt64;
  AIndex: Cardinal;
  AResult: HRESULT;
begin
  AIndex := 0;
  repeat
    AResult := Transform.GetOutputAvailableType(0, AIndex, AType);
    if AResult = MF_NO_MORE_TYPES then
      Break;
    OleCheck(AResult);
    if Succeeded(AType.GetGUID(MF_SUBTYPE, ASubtype)) and IsEqualGUID(ASubtype, MF_NV12) and
      Succeeded(AType.GetUINT64(MF_SIZE, ASize)) and
      (ASize shr 32 = UInt64(FWidth)) and
      ((UInt32(ASize) = Cardinal(FHeight)) or (UInt32(ASize) = Cardinal(H264AlignedSize(FHeight)))) then
    begin
      OleCheck(Transform.SetOutputType(0, AType, 0));
      Exit;
    end;
    Inc(AIndex);
  until False;
  raise ENotSupportedException.CreateFmt('H.264 decoder did not offer %dx%d NV12', [FWidth, FHeight]);
end;

{作用：将解码器的紧凑 NV12 画面转换为 BGRA。
 使用位置：H.264 显示前。
 实现方法：按有限范围 BT.601 转色，忽略解码器为宏块对齐追加的底部行。
 写入时间：2026-12-08 02:48。}
function FromNv12(const ABytes: TBytes; const AInfo: TH264FrameInfo; AFrameId: UInt64): TDesktopFrame;
var
  APixels: TBytes;
  AX, AY, AOffset, AUV, ALuma, AU, AV, AChromaStart: Integer;
begin
  AChromaStart := AInfo.EncodedWidth * AInfo.EncodedHeight;
  if Length(ABytes) <> AChromaStart * 3 div 2 then
  begin
    AChromaStart := AInfo.EncodedWidth * H264AlignedSize(AInfo.EncodedHeight);
    if Length(ABytes) <> AChromaStart * 3 div 2 then
      raise ENotSupportedException.CreateFmt('Unexpected NV12 sample size: %d', [Length(ABytes)]);
  end;
  Result := Default(TDesktopFrame);
  Result.Width := AInfo.Width;
  Result.Height := AInfo.Height;
  Result.FrameId := AFrameId;
  SetLength(APixels, AInfo.Width * AInfo.Height * DESKTOP_PIXEL_BYTES);
  for AY := 0 to AInfo.Height - 1 do
    for AX := 0 to AInfo.Width - 1 do
    begin
      AOffset := AY * AInfo.EncodedWidth + AX;
      AUV := AChromaStart + (AY div 2) * AInfo.EncodedWidth + (AX and not 1);
      ALuma := (Integer(ABytes[AOffset]) - 16) * 298;
      AU := Integer(ABytes[AUV]) - 128;
      AV := Integer(ABytes[AUV + 1]) - 128;
      AOffset := (AY * AInfo.Width + AX) * DESKTOP_PIXEL_BYTES;
      APixels[AOffset] := EnsureRange((ALuma + 516 * AU + 128) div 256, 0, 255);
      APixels[AOffset + 1] := EnsureRange((ALuma - 100 * AU - 208 * AV + 128) div 256, 0, 255);
      APixels[AOffset + 2] := EnsureRange((ALuma + 409 * AV + 128) div 256, 0, 255);
      APixels[AOffset + 3] := 255;
    end;
  SetLength(Result.Updates, 1);
  Result.Updates[0].Bounds := Rect(0, 0, Result.Width, Result.Height);
  Result.Updates[0].Pixels := APixels;
end;

{作用：解码单个 H.264 样本。
 使用位置：观看者持有的 H.264 解码实例。
 实现方法：先检查帧头，再将有界解码结果还原为完整画面。
 写入时间：2026-12-08 02:48。}
function TDesktopH264Decoder.Decode(const APacket: TBytes; out AFrame: TDesktopFrame): Boolean;
var
  AInfo: TH264FrameInfo;
  AData: TBytes;
  AFrameId: UInt64;
begin
  AFrame := Default(TDesktopFrame);
  if not ReadDesktopH264Packet(APacket, AInfo) or (AInfo.EncodedWidth <> FWidth) or
    (AInfo.EncodedHeight <> FHeight) then
    raise EInOutError.Create('Invalid H.264 packet or frame dimensions');
  Result := Process(Copy(APacket, AInfo.HeaderSize, MaxInt), AInfo.FrameId, AData, AFrameId,
    AInfo.SampleTime);
  if Result then
    AFrame := FromNv12(AData, AInfo, AFrameId);
end;

end.
