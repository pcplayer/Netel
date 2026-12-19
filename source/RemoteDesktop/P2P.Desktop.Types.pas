unit P2P.Desktop.Types;

interface

uses
  System.Types, System.SysUtils;

const
  DESKTOP_PIXEL_BYTES = 4;
  DESKTOP_MAX_EDGE = 3840;
  DESKTOP_MAX_PIXELS = 3840 * 2160;
  DESKTOP_MAX_RECTS = 512;

type
  TDesktopUpdate = record
    Bounds: TRect;
    Pixels: TBytes;
  end;

  TDesktopFrame = record
    Width, Height: Integer;
    FrameId, BaseFrameId: UInt64;
    Updates: TArray<TDesktopUpdate>;
  end;

function DesktopSizeValid(AWidth, AHeight: Integer): Boolean;
function DesktopRectBytes(const ARect: TRect; AWidth, AHeight: Integer): Integer;
function DesktopFrameValid(const AFrame: TDesktopFrame): Boolean;

implementation

{作用：限制画布尺寸及分配量。
 使用位置：捕获、编解码与画布。
 实现方法：检查边长及总像素数。
 写入时间：2026-12-08 01:20。}
function DesktopSizeValid(AWidth, AHeight: Integer): Boolean;
begin
  Result := (AWidth > 0) and (AHeight > 0) and
    (AWidth <= DESKTOP_MAX_EDGE) and (AHeight <= DESKTOP_MAX_EDGE) and
    (Int64(AWidth) * AHeight <= DESKTOP_MAX_PIXELS);
end;

{作用：获取矩形的紧凑 BGRA 字节数。
 使用位置：复制矩形或检查载荷前。
 实现方法：先校验坐标再计算面积，非法矩形返回零。
 写入时间：2026-12-08 01:20。}
function DesktopRectBytes(const ARect: TRect; AWidth, AHeight: Integer): Integer;
begin
  Result := 0;
  if DesktopSizeValid(AWidth, AHeight) and
    (ARect.Left >= 0) and (ARect.Top >= 0) and
    (ARect.Right <= AWidth) and (ARect.Bottom <= AHeight) and
    (ARect.Right > ARect.Left) and (ARect.Bottom > ARect.Top) then
    Result := ARect.Width * ARect.Height * DESKTOP_PIXEL_BYTES;
end;

{作用：验证更新帧可完整写入画布。
 使用位置：编码和应用画面更新之前。
 实现方法：先检查版本和矩形，再检查字节预算和全幅基线合同。
 写入时间：2026-12-08 01:20。}
function DesktopFrameValid(const AFrame: TDesktopFrame): Boolean;
var
  AUpdate: TDesktopUpdate;
  ABytes, ARemaining: Integer;
begin
  Result := False;
  if not DesktopSizeValid(AFrame.Width, AFrame.Height) or
    (AFrame.FrameId <= AFrame.BaseFrameId) or
    (Length(AFrame.Updates) = 0) or
    (Length(AFrame.Updates) > DESKTOP_MAX_RECTS) then
    Exit;
  ARemaining := AFrame.Width * AFrame.Height * DESKTOP_PIXEL_BYTES;
  if (AFrame.BaseFrameId = 0) and ((Length(AFrame.Updates) <> 1) or
    (AFrame.Updates[0].Bounds <> Rect(0, 0, AFrame.Width, AFrame.Height))) then
    Exit;
  for AUpdate in AFrame.Updates do
  begin
    ABytes := DesktopRectBytes(AUpdate.Bounds, AFrame.Width, AFrame.Height);
    if (ABytes = 0) or (ABytes > ARemaining) or (ABytes <> Length(AUpdate.Pixels)) then
      Exit;
    Dec(ARemaining, ABytes);
  end;
  Result := True;
end;

end.
