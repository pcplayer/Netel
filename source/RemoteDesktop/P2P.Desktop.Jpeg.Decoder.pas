unit P2P.Desktop.Jpeg.Decoder;

interface

uses
  System.SysUtils, P2P.Desktop.Codec.Intf;

type
  TDesktopJpegDecoder = class(TInterfacedObject, IDesktopJpegDecoder)
  public
    function Decode(const ABytes: TBytes; AWidth, AHeight: Integer;
      out APixels: TBytes): Boolean;
  end;

implementation

uses
  System.Classes, Vcl.Graphics, Vcl.Imaging.jpeg, P2P.Desktop.Types;

{作用：还原一个独立 JPEG 矩形。
 使用位置：矩形帧解析器已检查长度和边界之后。
 实现方法：先比较 JPEG 头声明的尺寸，再解码并读取 BGRA 行。
 写入时间：2026-12-08 02:48。}
function TDesktopJpegDecoder.Decode(const ABytes: TBytes; AWidth, AHeight: Integer;
  out APixels: TBytes): Boolean;
var
  ABitmap: TBitmap;
  AJpeg: TJPEGImage;
  AStream: TBytesStream;
  ARow, AStride: Integer;
begin
  Result := False;
  APixels := nil;
  if not DesktopSizeValid(AWidth, AHeight) or (Length(ABytes) < 4) or
    (Length(ABytes) > AWidth * AHeight * DESKTOP_PIXEL_BYTES) then
    Exit;
  AStream := TBytesStream.Create(ABytes);
  AJpeg := nil;
  ABitmap := nil;
  try
    AJpeg := TJPEGImage.Create;
    try
      AJpeg.LoadFromStream(AStream);
      if (AJpeg.Width <> AWidth) or (AJpeg.Height <> AHeight) then
        Exit;
      ABitmap := TBitmap.Create;
      ABitmap.Assign(AJpeg);
      ABitmap.PixelFormat := pf32bit;
    except
      on EInvalidGraphic do
        Exit;
    end;
    AStride := AWidth * DESKTOP_PIXEL_BYTES;
    SetLength(APixels, AStride * AHeight);
    for ARow := 0 to AHeight - 1 do
      Move(ABitmap.ScanLine[ARow]^, APixels[ARow * AStride], AStride);
    Result := True;
  finally
    ABitmap.Free;
    AJpeg.Free;
    AStream.Free;
  end;
end;

end.
