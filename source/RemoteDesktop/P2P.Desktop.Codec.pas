unit P2P.Desktop.Codec;

interface

uses
  System.SysUtils, P2P.Desktop.Types, P2P.Desktop.Codec.Intf;

function EncodeDesktopFrame(const AFrame: TDesktopFrame;
  const AJpeg: IDesktopJpegEncoder = nil): TBytes;
function TryDecodeDesktopFrame(const ABytes: TBytes; out AFrame: TDesktopFrame;
  const AJpeg: IDesktopJpegDecoder = nil): Boolean;

implementation

uses
  System.Classes, System.Types, System.ZLib;

const
  DESKTOP_SIGNATURE = $4B534544;
  DESKTOP_VERSION = 1;
  DESKTOP_JPEG_MIN_PIXEL_BYTES = 16 * 1024;

{$MINENUMSIZE 1}
type
  TRectEncoding = (reRaw = 0, reSolid = 1, reZlib = 2, reJpeg = 3);

  TFrameHeader = packed record
    Signature: UInt32;
    FrameId, BaseFrameId: UInt64;
    Width, Height, RectCount: UInt16;
    Version, Reserved: Byte;
  end;

  TRectHeader = packed record
    Left, Top, Width, Height: UInt16;
    PayloadSize: UInt32;
    Encoding: Byte;
  end;

{作用：检查矩形是否只含一种像素。
 使用位置：矩形编码前。
 实现方法：逐像素比较，发现差异立即返回。
 写入时间：2026-12-08 01:20。}
function IsSolid(const APixels: TBytes): Boolean;
var
  AIndex: Integer;
  AColor: Cardinal;
begin
  Move(APixels[0], AColor, SizeOf(AColor));
  for AIndex := 1 to Length(APixels) div DESKTOP_PIXEL_BYTES - 1 do
    if PCardinal(@APixels[AIndex * DESKTOP_PIXEL_BYTES])^ <> AColor then
      Exit(False);
  Result := True;
end;

{作用：将完整基线或增量编码为可分段的字节序列。
 使用位置：屏幕模块的出站边界。
 实现方法：写入小端头并逐矩形选择纯色、快速压缩或原始像素。
 写入时间：2026-12-08 01:20。}
function EncodeDesktopFrame(const AFrame: TDesktopFrame; const AJpeg: IDesktopJpegEncoder): TBytes;
var
  AStream: TMemoryStream;
  AHeader: TFrameHeader;
  ARect: TRectHeader;
  AUpdate: TDesktopUpdate;
  APayload: TBytes;
begin
  if not DesktopFrameValid(AFrame) then
    raise EArgumentException.Create('Invalid desktop update');
  AHeader := Default(TFrameHeader);
  AHeader.Signature := DESKTOP_SIGNATURE;
  AHeader.Version := DESKTOP_VERSION;
  AHeader.Width := AFrame.Width;
  AHeader.Height := AFrame.Height;
  AHeader.FrameId := AFrame.FrameId;
  AHeader.BaseFrameId := AFrame.BaseFrameId;
  AHeader.RectCount := Length(AFrame.Updates);
  AStream := TMemoryStream.Create;
  try
    AStream.WriteBuffer(AHeader, SizeOf(AHeader));
    for AUpdate in AFrame.Updates do
    begin
      ARect.Left := AUpdate.Bounds.Left;
      ARect.Top := AUpdate.Bounds.Top;
      ARect.Width := AUpdate.Bounds.Width;
      ARect.Height := AUpdate.Bounds.Height;
      if IsSolid(AUpdate.Pixels) then
      begin
        ARect.Encoding := Ord(reSolid);
        APayload := Copy(AUpdate.Pixels, 0, DESKTOP_PIXEL_BYTES);
      end
      else
      begin
        if Assigned(AJpeg) and (Length(AUpdate.Pixels) >= DESKTOP_JPEG_MIN_PIXEL_BYTES) then
        begin
          ARect.Encoding := Ord(reJpeg);
          APayload := AJpeg.Encode(AUpdate.Pixels, ARect.Width, ARect.Height);
        end
        else
        begin
          ARect.Encoding := Ord(reZlib);
          ZCompress(AUpdate.Pixels, APayload, zcFastest);
        end;
        if Length(APayload) >= Length(AUpdate.Pixels) then
        begin
          ARect.Encoding := Ord(reRaw);
          APayload := AUpdate.Pixels;
        end;
      end;
      ARect.PayloadSize := Length(APayload);
      AStream.WriteBuffer(ARect, SizeOf(ARect));
      AStream.WriteBuffer(APayload[0], ARect.PayloadSize);
    end;
    SetLength(Result, AStream.Size);
    Move(AStream.Memory^, Result[0], Length(Result));
  finally
    AStream.Free;
  end;
end;

{作用：将已校验边界的矩形载荷解为指定长度的像素。
 使用位置：帧解码过程中。
 实现方法：直接写入有界缓冲，压缩路径要求完整消耗输入及精确输出长度。
 写入时间：2026-12-08 01:20。}
function DecodeRect(const AHeader: TRectHeader; AInput: PByte;
  APixelBytes: Integer; out APixels: TBytes; const AJpeg: IDesktopJpegDecoder): Boolean;
var
  AIndex: Integer;
  AStream: z_stream;
  AColor: Cardinal;
  AJpegBytes: TBytes;
begin
  Result := False;
  case AHeader.Encoding of
    Ord(reRaw):
      begin
        if AHeader.PayloadSize <> UInt32(APixelBytes) then
          Exit;
        SetLength(APixels, APixelBytes);
        Move(AInput^, APixels[0], APixelBytes);
      end;
    Ord(reSolid):
      begin
        if AHeader.PayloadSize <> DESKTOP_PIXEL_BYTES then
          Exit;
        SetLength(APixels, APixelBytes);
        Move(AInput^, AColor, SizeOf(AColor));
        for AIndex := 0 to APixelBytes div DESKTOP_PIXEL_BYTES - 1 do
          PCardinal(@APixels[AIndex * DESKTOP_PIXEL_BYTES])^ := AColor;
      end;
    Ord(reZlib):
      begin
        SetLength(APixels, APixelBytes);
        AStream := Default(z_stream);
        if inflateInit(AStream) <> Z_OK then
          Exit;
        try
          AStream.next_in := AInput;
          AStream.avail_in := AHeader.PayloadSize;
          AStream.next_out := @APixels[0];
          AStream.avail_out := APixelBytes;
          if (inflate(AStream, Z_FINISH) <> Z_STREAM_END) or
            (AStream.avail_in <> 0) or (AStream.avail_out <> 0) then
            Exit;
        finally
          inflateEnd(AStream);
        end;
      end;
    Ord(reJpeg):
      begin
        if not Assigned(AJpeg) then
          Exit;
        SetLength(AJpegBytes, AHeader.PayloadSize);
        Move(AInput^, AJpegBytes[0], Length(AJpegBytes));
        Exit(AJpeg.Decode(AJpegBytes, AHeader.Width, AHeader.Height, APixels) and
          (Length(APixels) = APixelBytes));
      end;
  else
    Exit;
  end;
  Result := True;
end;

{作用：从不可信字节中完整还原一个独立更新帧。
 使用位置：收端组好了完整的帧字节后。
 实现方法：逐段校验坐标和预算，全部通过才发布解码结果。
 写入时间：2026-12-08 01:20。}
function TryDecodeDesktopFrame(const ABytes: TBytes; out AFrame: TDesktopFrame;
  const AJpeg: IDesktopJpegDecoder): Boolean;
var
  AHeader: TFrameHeader;
  ARect: TRectHeader;
  ADecoded: TDesktopFrame;
  AIndex, AOffset, APixelBytes, ARemaining: Integer;
begin
  Result := False;
  AFrame := Default(TDesktopFrame);
  if (Length(ABytes) < SizeOf(AHeader)) or
    (Length(ABytes) > SizeOf(AHeader) + DESKTOP_MAX_RECTS * SizeOf(ARect) +
      DESKTOP_MAX_PIXELS * DESKTOP_PIXEL_BYTES) then
    Exit;
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Signature <> DESKTOP_SIGNATURE) or (AHeader.Version <> DESKTOP_VERSION) or
    (AHeader.Reserved <> 0) or (AHeader.FrameId <= AHeader.BaseFrameId) or
    not DesktopSizeValid(AHeader.Width, AHeader.Height) or (AHeader.RectCount = 0) or
    (AHeader.RectCount > DESKTOP_MAX_RECTS) then
    Exit;
  ADecoded.Width := AHeader.Width;
  ADecoded.Height := AHeader.Height;
  ADecoded.FrameId := AHeader.FrameId;
  ADecoded.BaseFrameId := AHeader.BaseFrameId;
  SetLength(ADecoded.Updates, AHeader.RectCount);
  ARemaining := ADecoded.Width * ADecoded.Height * DESKTOP_PIXEL_BYTES;
  AOffset := SizeOf(AHeader);
  for AIndex := 0 to High(ADecoded.Updates) do
  begin
    if Length(ABytes) - AOffset < SizeOf(ARect) then
      Exit;
    Move(ABytes[AOffset], ARect, SizeOf(ARect));
    Inc(AOffset, SizeOf(ARect));
    ADecoded.Updates[AIndex].Bounds := Rect(ARect.Left, ARect.Top,
      ARect.Left + ARect.Width, ARect.Top + ARect.Height);
    APixelBytes := DesktopRectBytes(ADecoded.Updates[AIndex].Bounds,
      ADecoded.Width, ADecoded.Height);
    if (APixelBytes = 0) or (APixelBytes > ARemaining) or (ARect.PayloadSize = 0) or
      (ARect.PayloadSize > UInt32(APixelBytes)) or
      (ARect.PayloadSize > UInt32(Length(ABytes) - AOffset)) then
      Exit;
    if not DecodeRect(ARect, @ABytes[AOffset], APixelBytes,
      ADecoded.Updates[AIndex].Pixels, AJpeg) then
      Exit;
    Dec(ARemaining, APixelBytes);
    Inc(AOffset, ARect.PayloadSize);
  end;
  if (AOffset <> Length(ABytes)) or not DesktopFrameValid(ADecoded) then
    Exit;
  AFrame := ADecoded;
  Result := True;
end;

end.
