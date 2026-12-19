unit Netel.Avatar;

interface

uses
  System.SysUtils, Vcl.Graphics, Vcl.ExtCtrls;

procedure DisplayAvatar(AImage: TImage; const AEncoded: string);
procedure LoadAvatarPicture(APicture: TPicture; const AEncoded: string);
function ReadAvatarFile(const AFileName: string): string;

implementation

uses
  System.Classes, System.Types, System.Math, System.NetEncoding, Vcl.Imaging.jpeg,
  Vcl.Imaging.pngimage, Winapi.Windows, Winapi.GDIPAPI, Winapi.GDIPOBJ, P2P.ChatImageForm,
  P2P.Protocol;

const
  AVATAR_PIXELS = FRIEND_AVATAR_PIXELS;
  AVATAR_BACKGROUND = $00F7F7F7;
  MAX_SOURCE_BYTES = 32 * 1024 * 1024;
  MAX_SOURCE_DIMENSION = 8192;
  MAX_SOURCE_PIXELS = 24 * 1024 * 1024;

{作用：绘制默认猫头像。使用位置：未保存头像的界面。
 实现方法：沿用参考程序 WeChat.Graphics 的 akCat 颜色及轮廓。写入时间：2026-12-04 22:00。}
procedure DrawDefaultAvatar(ABitmap: Vcl.Graphics.TBitmap);
const
  RADIUS = 40;
var
  AGraphics: TGPGraphics;
  AClip: TGPGraphicsPath;
  AGradient: TGPLinearGradientBrush;
  AColor: TGPSolidBrush;
  ALeftEar, ARightEar, ANose: array[0..2] of TGPPointF;
begin
  ABitmap.SetSize(AVATAR_PIXELS, AVATAR_PIXELS);
  ABitmap.Canvas.Brush.Color := AVATAR_BACKGROUND;
  ABitmap.Canvas.FillRect(Rect(0, 0, AVATAR_PIXELS, AVATAR_PIXELS));
  AGraphics := TGPGraphics.Create(ABitmap.Canvas.Handle);
  try
    AGraphics.SetSmoothingMode(SmoothingModeAntiAlias);
    AClip := TGPGraphicsPath.Create;
    try
      AClip.AddArc(0, 0, RADIUS * 2, RADIUS * 2, 180, 90);
      AClip.AddArc(AVATAR_PIXELS - RADIUS * 2, 0, RADIUS * 2, RADIUS * 2, 270, 90);
      AClip.AddArc(AVATAR_PIXELS - RADIUS * 2, AVATAR_PIXELS - RADIUS * 2,
        RADIUS * 2, RADIUS * 2, 0, 90);
      AClip.AddArc(0, AVATAR_PIXELS - RADIUS * 2, RADIUS * 2, RADIUS * 2, 90, 90);
      AClip.CloseFigure;
      AGradient := TGPLinearGradientBrush.Create(MakeRect(0, 0, AVATAR_PIXELS, AVATAR_PIXELS),
        MakeColor(255, 250, 196, 120), MakeColor(255, 232, 124, 78), LinearGradientModeVertical);
      try
        AGraphics.FillPath(AGradient, AClip);
      finally
        AGradient.Free;
      end;
    finally
      AClip.Free;
    end;
    ALeftEar[0] := MakePoint(35.2, 83.2);
    ALeftEar[1] := MakePoint(41.6, 35.2);
    ALeftEar[2] := MakePoint(73.6, 64.0);
    ARightEar[0] := MakePoint(124.8, 83.2);
    ARightEar[1] := MakePoint(118.4, 35.2);
    ARightEar[2] := MakePoint(86.4, 64.0);
    ANose[0] := MakePoint(73.6, 100.8);
    ANose[1] := MakePoint(86.4, 100.8);
    ANose[2] := MakePoint(80.0, 108.8);
    AColor := TGPSolidBrush.Create(MakeColor(255, 255, 255, 255));
    try
      AGraphics.FillPolygon(AColor, PGPPointF(@ALeftEar[0]), Length(ALeftEar));
      AGraphics.FillPolygon(AColor, PGPPointF(@ARightEar[0]), Length(ARightEar));
      AGraphics.FillEllipse(AColor, 28.8, 51.2, 102.4, 86.4);
      AColor.SetColor(MakeColor(255, 70, 60, 50));
      AGraphics.FillEllipse(AColor, 54.4, 86.4, 9.6, 11.2);
      AGraphics.FillEllipse(AColor, 96.0, 86.4, 9.6, 11.2);
      AColor.SetColor(MakeColor(255, 240, 150, 150));
      AGraphics.FillPolygon(AColor, PGPPointF(@ANose[0]), Length(ANose));
    finally
      AColor.Free;
    end;
  finally
    AGraphics.Free;
  end;
end;

{作用：显示已保存头像。使用位置：导航栏和程序设置。
 实现方法：读取标准化 JPEG，缺失或损坏时绘制默认猫头像。写入时间：2026-12-04 22:00。}
procedure DisplayAvatar(AImage: TImage; const AEncoded: string);
begin
  LoadAvatarPicture(AImage.Picture, AEncoded);
end;

{作用：生成头像图片。使用位置：导航、设置及聊天缓存。
 实现方法：读取有界图片，缺失或无法解码时生成默认头像。写入时间：2026-12-04 22:00。}
procedure LoadAvatarPicture(APicture: TPicture; const AEncoded: string);
var
  AStream: TBytesStream;
  AJpeg: TJPEGImage;
  ADefault: Vcl.Graphics.TBitmap;
begin
  if (AEncoded <> '') and (Length(AEncoded) <= 65536) then
  begin
    try
      AStream := TBytesStream.Create(TNetEncoding.Base64.DecodeStringToBytes(AEncoded));
      try
        AJpeg := TJPEGImage.Create;
        try
          AJpeg.LoadFromStream(AStream);
          if (AJpeg.Width = AVATAR_PIXELS) and (AJpeg.Height = AVATAR_PIXELS) then
          begin
            AJpeg.DIBNeeded;
            APicture.Assign(AJpeg);
            Exit;
          end;
        finally
          AJpeg.Free;
        end;
      finally
        AStream.Free;
      end;
    except
      on EInvalidGraphic do
      begin
      end;
      on EConvertError do
      begin
      end;
    end;
  end;
  ADefault := Vcl.Graphics.TBitmap.Create;
  try
    DrawDefaultAvatar(ADefault);
    APicture.Assign(ADefault);
  finally
    ADefault.Free;
  end;
end;

{作用：读取并标准化头像。使用位置：程序设置选图。
 实现方法：验证格式和尺寸，中心裁成方形并生成数据库文本块。写入时间：2026-12-04 22:00。}
function ReadAvatarFile(const AFileName: string): string;
var
  AFile: TFileStream;
  APicture: TPicture;
  ABitmap: Vcl.Graphics.TBitmap;
  ASize, AWidth, AHeight, ALeft, ATop: Integer;
begin
  AFile := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    if AFile.Size > MAX_SOURCE_BYTES then
      raise EInvalidGraphic.Create('头像源文件不能超过 32 MiB');
    APicture := TPicture.Create;
    try
      APicture.LoadFromStream(AFile);
      if not (APicture.Graphic is TJPEGImage) and not (APicture.Graphic is TPngImage) and
        not (APicture.Graphic is Vcl.Graphics.TBitmap) then
        raise EInvalidGraphic.Create('请选择 JPEG、PNG 或 BMP 图片');
      ASize := Min(APicture.Width, APicture.Height);
      if (ASize <= 0) or (Max(APicture.Width, APicture.Height) > MAX_SOURCE_DIMENSION) or
        (Int64(APicture.Width) * APicture.Height > MAX_SOURCE_PIXELS) then
        raise EInvalidGraphic.Create('头像图片尺寸超出支持范围');
      AWidth := MulDiv(APicture.Width, AVATAR_PIXELS, ASize);
      AHeight := MulDiv(APicture.Height, AVATAR_PIXELS, ASize);
      ALeft := (AVATAR_PIXELS - AWidth) div 2;
      ATop := (AVATAR_PIXELS - AHeight) div 2;
      ABitmap := Vcl.Graphics.TBitmap.Create;
      try
        ABitmap.SetSize(AVATAR_PIXELS, AVATAR_PIXELS);
        ABitmap.Canvas.Brush.Color := clWhite;
        ABitmap.Canvas.FillRect(Rect(0, 0, AVATAR_PIXELS, AVATAR_PIXELS));
        SetStretchBltMode(ABitmap.Canvas.Handle, HALFTONE);
        ABitmap.Canvas.StretchDraw(Rect(ALeft, ATop, ALeft + AWidth, ATop + AHeight), APicture.Graphic);
        Result := TNetEncoding.Base64.EncodeBytesToString(EncodeChatImage(ABitmap));
      finally
        ABitmap.Free;
      end;
    finally
      APicture.Free;
    end;
  finally
    AFile.Free;
  end;
end;

end.
