unit P2P.ChatImageForm;

interface

uses
  System.SysUtils, System.Classes, Winapi.Windows, Vcl.Controls, Vcl.Forms, Vcl.ExtCtrls,
  Vcl.Graphics, Vcl.Imaging.Jpeg;

type
  TChatImageForm = class(TForm)
    PreviewImage: TImage;
  public
    class procedure Preview(AOwner: TComponent; const AImage: TBytes);
  end;

function ReadChatImageFile(const AFileName: string; AAllowBitmap: Boolean = False): TBytes;
function EncodeChatImage(AGraphic: TGraphic): TBytes;
function TryReadClipboardChatImage(out AImage: TBytes): Boolean;
procedure DecodeChatJpeg(const ABytes: TBytes; AJpeg: TJPEGImage);
procedure ScaleChatBitmap(AGraphic: TGraphic; ABitmap: TBitmap; AMaxWidth, AMaxHeight: Integer);

implementation

uses
  System.Math, System.Types, Vcl.Clipbrd, Vcl.Imaging.PngImage, P2P.Protocol;

{$R *.dfm}

const
  CHAT_SOURCE_MAX_BYTES = 32 * 1024 * 1024;
  CHAT_PREVIEW_DEFAULT_QUALITY = 85;
  CHAT_PREVIEW_LOW_QUALITY = 55;

{作用：生成等比位图。使用位置：发送前转换和会话缩略图。
 实现方法：按较小比例缩小尺寸，在白底上绘制。写入时间：2026-12-01 02:41。}
procedure ScaleChatBitmap(AGraphic: TGraphic; ABitmap: TBitmap; AMaxWidth, AMaxHeight: Integer);
var
  ARatio: Double;
  ARect: TRect;
begin
  if (AGraphic.Width <= 0) or (AGraphic.Height <= 0) then
    raise EInvalidGraphic.Create('图片尺寸无效');
  ARatio := Min(1.0, Min(AMaxWidth / AGraphic.Width, AMaxHeight / AGraphic.Height));
  ABitmap.PixelFormat := pf24bit;
  ABitmap.SetSize(Max(1, Round(AGraphic.Width * ARatio)), Max(1, Round(AGraphic.Height * ARatio)));
  ARect := Rect(0, 0, ABitmap.Width, ABitmap.Height);
  ABitmap.Canvas.Brush.Color := clWhite;
  ABitmap.Canvas.FillRect(ARect);
  ABitmap.Canvas.StretchDraw(ARect, AGraphic);
end;

{作用：将本地图片转换为聊天负载。使用位置：聊天窗口选图。
 实现方法：限制源文件，逐步缩小尺寸并编码为有界 JPEG。写入时间：2026-12-01 02:41。}
function ReadChatImageFile(const AFileName: string; AAllowBitmap: Boolean): TBytes;
var
  AFile: TFileStream;
  APicture: TPicture;
begin
  AFile := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    if AFile.Size > CHAT_SOURCE_MAX_BYTES then
      raise EInvalidGraphic.Create('图片源文件不能超过 32 MiB');
    APicture := TPicture.Create;
    try
      APicture.LoadFromStream(AFile);
      if not (APicture.Graphic is TJPEGImage) and not (APicture.Graphic is TPngImage) and
        not (AAllowBitmap and (APicture.Graphic is TBitmap)) then
      begin
        if AAllowBitmap then
          raise EInvalidGraphic.Create('请选择 JPG、PNG 或 BMP 图片');
        raise EInvalidGraphic.Create('请选择 JPEG 或 PNG 图片');
      end;
      Result := EncodeChatImage(APicture.Graphic);
    finally
      APicture.Free;
    end;
  finally
    AFile.Free;
  end;
end;

{作用：编码内存图片。使用位置：文件、截图与剪贴板。
 实现方法：按现有尺寸与字节限制生成 JPEG。写入时间：2026-12-04 10:00。}
function EncodeChatImage(AGraphic: TGraphic): TBytes;
var
  ABitmap: TBitmap;
  AJpeg: TJPEGImage;
  AEncoded: TBytesStream;
  ADimension: Integer;
begin
  ABitmap := TBitmap.Create;
  try
    AJpeg := TJPEGImage.Create;
    try
      AEncoded := TBytesStream.Create;
      try
        ADimension := CHAT_IMAGE_MAX_DIMENSION;
        repeat
          ScaleChatBitmap(AGraphic, ABitmap, ADimension, ADimension);
          AJpeg.Assign(ABitmap);
          if ADimension = CHAT_IMAGE_MAX_DIMENSION then
            AJpeg.CompressionQuality := CHAT_PREVIEW_DEFAULT_QUALITY
          else
            AJpeg.CompressionQuality := CHAT_PREVIEW_LOW_QUALITY;
          AEncoded.Size := 0;
          AEncoded.Position := 0;
          AJpeg.SaveToStream(AEncoded);
          if AEncoded.Size <= CHAT_IMAGE_MAX_BYTES then
            Exit(Copy(AEncoded.Bytes, 0, AEncoded.Size));
          ADimension := ADimension * 3 div 4;
        until ADimension < 256;
        raise EInvalidGraphic.Create('无法将图片缩小到聊天消息大小限制');
      finally
        AEncoded.Free;
      end;
    finally
      AJpeg.Free;
    end;
  finally
    ABitmap.Free;
  end;
end;

{作用：读取剪贴板中的图片。使用位置：聊天输入框和画板主动粘贴。
 实现方法：复制 PNG 或位图，关闭剪贴板后编码。写入时间：2026-12-04 10:00。}
function TryReadClipboardChatImage(out AImage: TBytes): Boolean;
var
  APngFormat: Word;
  AData: HGLOBAL;
  ASource: Pointer;
  ASize: NativeUInt;
  AStream: TMemoryStream;
  AGraphic: TGraphic;
begin
  Result := False;
  APngFormat := RegisterClipboardFormat('PNG');
  if not IsClipboardFormatAvailable(CF_BITMAP) and
    ((APngFormat = 0) or not IsClipboardFormatAvailable(APngFormat)) then
    Exit;
  AGraphic := nil;
  AStream := TMemoryStream.Create;
  try
    Clipboard.Open;
    try
      if (APngFormat <> 0) and Clipboard.HasFormat(APngFormat) then
      begin
        AData := Clipboard.GetAsHandle(APngFormat);
        ASize := GlobalSize(AData);
        if (ASize = 0) or (ASize > CHAT_SOURCE_MAX_BYTES) then
          raise EInvalidGraphic.Create('剪贴板 PNG 图片无效或超过 32 MiB');
        ASource := GlobalLock(AData);
        if not Assigned(ASource) then
          RaiseLastOSError;
        try
          AStream.WriteBuffer(ASource^, ASize);
        finally
          GlobalUnlock(AData);
        end;
      end
      else if Clipboard.HasFormat(CF_BITMAP) then
      begin
        AGraphic := TBitmap.Create;
        AGraphic.LoadFromClipboardFormat(CF_BITMAP, Clipboard.GetAsHandle(CF_BITMAP), 0);
      end
      else
        Exit;
    finally
      Clipboard.Close;
    end;
    if not Assigned(AGraphic) then
    begin
      AGraphic := TPngImage.Create;
      AStream.Position := 0;
      AGraphic.LoadFromStream(AStream);
    end;
    AImage := EncodeChatImage(AGraphic);
    Result := True;
  finally
    AGraphic.Free;
    AStream.Free;
  end;
end;

{作用：解码已有聊天 JPEG。使用位置：缩略图和大图预览。
 实现方法：先核对编码长度和帧头尺寸，再加载。写入时间：2026-12-01 02:41。}
procedure DecodeChatJpeg(const ABytes: TBytes; AJpeg: TJPEGImage);
var
  AStream: TBytesStream;
begin
  if not IsChatJpeg(ABytes) then
    raise EInvalidGraphic.Create('聊天图片无效或无法读取');
  AStream := TBytesStream.Create(ABytes);
  try
    AJpeg.LoadFromStream(AStream);
  finally
    AStream.Free;
  end;
end;

{作用：打开聊天大图窗口。使用位置：点击历史缩略图。
 实现方法：加载发送版本的 JPEG，并按预览窗口大小等比显示。写入时间：2026-12-01 02:41。}
class procedure TChatImageForm.Preview(AOwner: TComponent; const AImage: TBytes);
var
  AForm: TChatImageForm;
  AJpeg: TJPEGImage;
  ABitmap: TBitmap;
begin
  AForm := TChatImageForm.Create(AOwner);
  try
    AJpeg := TJPEGImage.Create;
    ABitmap := TBitmap.Create;
    try
      DecodeChatJpeg(AImage, AJpeg);
      ScaleChatBitmap(AJpeg, ABitmap, CHAT_IMAGE_MAX_DIMENSION, CHAT_IMAGE_MAX_DIMENSION);
      AForm.PreviewImage.Picture.Assign(ABitmap);
    finally
      ABitmap.Free;
      AJpeg.Free;
    end;
    AForm.ShowModal;
  finally
    AForm.Free;
  end;
end;

end.
