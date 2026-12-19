unit P2P.Desktop.Jpeg;

interface

uses
  System.SysUtils, System.Classes, Vcl.Imaging.jpeg, P2P.Desktop.Codec.Intf;

type
  TDesktopJpegEncoder = class(TInterfacedObject, IDesktopJpegEncoder)
  private
    FJpeg: TJPEGImage;
    FStream: TMemoryStream;
  public
    constructor Create;
    destructor Destroy; override;
    function Encode(const APixels: TBytes; AWidth, AHeight: Integer): TBytes;
  end;

implementation

uses
  Vcl.Graphics, P2P.Desktop.Types;

const
  DESKTOP_JPEG_QUALITY = 82;

type
  TDesktopJpegImage = class(TJPEGImage)
  public
    constructor Create; override;
    property Bitmap;
  end;

{作用：创建整次编码会话共用的输入位图。
 使用位置：编码器初始化 JPEG 对象时。
 实现方法：由 JPEG 对象管理位图，让后续压缩直接读取它。
 写入时间：2026-12-10 10:46。}
constructor TDesktopJpegImage.Create;
begin
  inherited Create;
  NewBitmap;
  Bitmap.PixelFormat := pf32bit;
end;

{作用：准备 JPEG 编码器独占的资源。
 使用位置：创建发送流时。
 实现方法：一次分配 JPEG 对象、工作位图和可增长输出流。
 写入时间：2026-12-10 10:46。}
constructor TDesktopJpegEncoder.Create;
begin
  inherited Create;
  FJpeg := TDesktopJpegImage.Create;
  FJpeg.CompressionQuality := DESKTOP_JPEG_QUALITY;
  FStream := TMemoryStream.Create;
end;

{作用：释放编码器的工作资源。
 使用位置：发送流结束且编码线程归还接口时。
 实现方法：输出流和 JPEG 对象由本类释放，工作位图随 JPEG 对象释放。
 写入时间：2026-12-10 10:46。}
destructor TDesktopJpegEncoder.Destroy;
begin
  FStream.Free;
  FJpeg.Free;
  inherited Destroy;
end;

{作用：压缩一个 BGRA 矩形。
 使用位置：JPEG 矩形编码。
 实现方法：复用位图和输出缓冲，仅复制本次压缩的有效字节。
 写入时间：2026-12-08 02:48。}
function TDesktopJpegEncoder.Encode(const APixels: TBytes; AWidth, AHeight: Integer): TBytes;
var
  ABitmap: TBitmap;
  ARow, AStride: Integer;
begin
  if not DesktopSizeValid(AWidth, AHeight) or
    (Length(APixels) <> AWidth * AHeight * DESKTOP_PIXEL_BYTES) then
    raise EArgumentException.Create('Invalid JPEG rectangle pixels');
  ABitmap := TDesktopJpegImage(FJpeg).Bitmap;
  if (ABitmap.Width <> AWidth) or (ABitmap.Height <> AHeight) then
    ABitmap.SetSize(AWidth, AHeight);
  AStride := AWidth * DESKTOP_PIXEL_BYTES;
  for ARow := 0 to AHeight - 1 do
    Move(APixels[ARow * AStride], ABitmap.ScanLine[ARow]^, AStride);
  FJpeg.Compress;
  FStream.Position := 0;
  FJpeg.SaveToStream(FStream);
  SetLength(Result, FStream.Position);
  if Length(Result) > 0 then
    Move(FStream.Memory^, Result[0], Length(Result));
end;

end.
