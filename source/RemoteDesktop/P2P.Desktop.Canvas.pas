unit P2P.Desktop.Canvas;

interface

uses
  System.SysUtils, P2P.Desktop.Types;

type
  TDesktopCanvas = class
  private
    FPixels: TBytes;
    FWidth, FHeight: Integer;
    FFrameId: UInt64;
  public
    function Apply(const AFrame: TDesktopFrame): Boolean;
    function HasPixelChanges(const AFrame: TDesktopFrame): Boolean;
    procedure Reset;
    function Snapshot: TDesktopFrame;
    property FrameId: UInt64 read FFrameId;
  end;

implementation

uses
  System.Types;

{作用：识别仅报告更新但像素相同的采集结果。使用位置：连续桌面采集。
 实现方法：检查尺寸后在采集线程比较各矩形的更新像素。写入时间：2026-12-19 01:41。}
function TDesktopCanvas.HasPixelChanges(const AFrame: TDesktopFrame): Boolean;
var
  AUpdate: TDesktopUpdate;
  ARow, ARowBytes, AOffset: Integer;
begin
  if not DesktopFrameValid(AFrame) or (AFrame.Width <> FWidth) or (AFrame.Height <> FHeight) then
    Exit(True);
  for AUpdate in AFrame.Updates do
  begin
    ARowBytes := AUpdate.Bounds.Width * DESKTOP_PIXEL_BYTES;
    for ARow := 0 to AUpdate.Bounds.Height - 1 do
    begin
      AOffset := ((AUpdate.Bounds.Top + ARow) * FWidth + AUpdate.Bounds.Left) *
        DESKTOP_PIXEL_BYTES;
      if not CompareMem(@FPixels[AOffset], @AUpdate.Pixels[ARow * ARowBytes], ARowBytes) then
        Exit(True);
    end;
  end;
  Result := False;
end;

{作用：提交一个完整的画面更新。
 使用位置：解码线程独占的接收画布。
 实现方法：先检查整帧及基线，随后只逐行复制已验证的矩形。
 写入时间：2026-12-08 01:20。}
function TDesktopCanvas.Apply(const AFrame: TDesktopFrame): Boolean;
var
  AUpdate: TDesktopUpdate;
  ARow, ARowBytes, AOffset: Integer;
begin
  Result := False;
  if not DesktopFrameValid(AFrame) or (AFrame.FrameId <= FFrameId) then
    Exit;
  if AFrame.BaseFrameId = 0 then
  begin
    FPixels := Copy(AFrame.Updates[0].Pixels);
    FWidth := AFrame.Width;
    FHeight := AFrame.Height;
  end
  else
  begin
    if (AFrame.BaseFrameId <> FFrameId) or
      (AFrame.Width <> FWidth) or (AFrame.Height <> FHeight) then
      Exit;
    for AUpdate in AFrame.Updates do
    begin
      ARowBytes := AUpdate.Bounds.Width * DESKTOP_PIXEL_BYTES;
      for ARow := 0 to AUpdate.Bounds.Height - 1 do
      begin
        AOffset := ((AUpdate.Bounds.Top + ARow) * FWidth + AUpdate.Bounds.Left) *
          DESKTOP_PIXEL_BYTES;
        Move(AUpdate.Pixels[ARow * ARowBytes], FPixels[AOffset], ARowBytes);
      end;
    end;
  end;
  FFrameId := AFrame.FrameId;
  Result := True;
end;

{作用：释放当前画面及基线。
 使用位置：观看结束或源代次切换。
 实现方法：由同一画布所有者清除帧号、尺寸和像素缓冲。
 写入时间：2026-12-08 01:20。}
procedure TDesktopCanvas.Reset;
begin
  FPixels := nil;
  FWidth := 0;
  FHeight := 0;
  FFrameId := 0;
end;

{作用：取可独立消费的完整画面。
 使用位置：显示或为新观看者生成基线时。
 实现方法：从画布复制一次像素，交给调用方持有。
 写入时间：2026-12-08 01:20。}
function TDesktopCanvas.Snapshot: TDesktopFrame;
begin
  Result := Default(TDesktopFrame);
  if FFrameId = 0 then
    Exit;
  Result.FrameId := FFrameId;
  Result.Width := FWidth;
  Result.Height := FHeight;
  SetLength(Result.Updates, 1);
  Result.Updates[0].Bounds := Rect(0, 0, FWidth, FHeight);
  Result.Updates[0].Pixels := Copy(FPixels);
end;

end.
