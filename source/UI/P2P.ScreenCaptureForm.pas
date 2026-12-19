unit P2P.ScreenCaptureForm;

interface

uses
  System.Classes, System.Types, System.SysUtils, Winapi.Windows, Vcl.Controls,
  Vcl.Forms, Vcl.Graphics;

type
  TScreenCaptureForm = class(TForm)
    procedure CaptureKeyDown(ASender: TObject; var AKey: Word; AShift: TShiftState);
    procedure CaptureMouseDown(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure CaptureMouseMove(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
    procedure CaptureMouseUp(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure PaintCapture(ASender: TObject);
    procedure ShowCapture(ASender: TObject);
  private
    FDesktop: TBitmap;
    FDesktopBounds, FSelection: TRect;
    FAnchor: TPoint;
    FDragging: Boolean;
    class function SelectDesktopImage(out AImage: TBytes): Boolean; static;
    procedure TakeSnapshot;
    procedure UpdateSelection(AX, AY: Integer);
  public
    class function TryCapture(out AImage: TBytes): Boolean;
  end;

implementation

uses
  System.Math, Winapi.DwmApi, P2P.ChatImageForm;

{$R *.dfm}

const
  CAPTUREBLT = $40000000; // Win32 BitBlt 标志，包含分层窗口。

{作用：为截图使用物理像素坐标。使用位置：Chat 和画板截图按钮。
 实现方法：临时切换线程 DPI 上下文，返回时还原。写入时间：2026-12-04 04:06。}
class function TScreenCaptureForm.TryCapture(out AImage: TBytes): Boolean;
var
  ADpiContext: DPI_AWARENESS_CONTEXT;
begin
  ADpiContext := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try
    Result := SelectDesktopImage(AImage);
  finally
    if Assigned(ADpiContext) then
      SetThreadDpiAwarenessContext(ADpiContext);
  end;
end;

{作用：隐藏本程序窗口并打开共享截图界面。使用位置：截图入口。
 实现方法：以 Win32 临时隐藏可见窗体，退出选择后恢复窗口及焦点。写入时间：2026-12-04 04:01。}
class function TScreenCaptureForm.SelectDesktopImage(out AImage: TBytes): Boolean;
var
  AOverlay: TScreenCaptureForm;
  AHidden: TArray<HWND>;
  AIndex, ACount: Integer;
  AWindow, AActive, AFocus: HWND;
  ACrop: TBitmap;
  ASelection: TRect;
begin
  AImage := nil;
  AActive := GetActiveWindow;
  AFocus := GetFocus;
  SetLength(AHidden, Screen.CustomFormCount);
  ACount := 0;
  for AIndex := 0 to Screen.CustomFormCount - 1 do
    if Screen.CustomForms[AIndex].HandleAllocated then
    begin
      AWindow := Screen.CustomForms[AIndex].Handle;
      if IsWindowVisible(AWindow) and not IsIconic(AWindow) then
      begin
        AHidden[ACount] := AWindow;
        Inc(ACount);
      end;
    end;

  AOverlay := TScreenCaptureForm.Create(nil);
  try
    AOverlay.FDesktop := TBitmap.Create;
    try
      try
        for AIndex := 0 to ACount - 1 do
          ShowWindow(AHidden[AIndex], SW_HIDE);
        RedrawWindow(GetDesktopWindow, nil, 0, RDW_UPDATENOW or RDW_ALLCHILDREN);
        if DwmFlush < 0 then
          raise EInvalidGraphic.Create('等待桌面刷新失败');
        AOverlay.TakeSnapshot;
        Result := AOverlay.ShowModal = mrOk;
      finally
        for AIndex := ACount - 1 downto 0 do
          if IsWindow(AHidden[AIndex]) then
            ShowWindow(AHidden[AIndex], SW_SHOWNA);
        if IsWindowVisible(AActive) then
        begin
          SetForegroundWindow(AActive);
          if IsWindow(AFocus) and IsWindowEnabled(AFocus) and IsWindowVisible(AFocus) then
            Winapi.Windows.SetFocus(AFocus);
        end;
      end;
      if Result then
      begin
        ASelection := AOverlay.FSelection;
        ACrop := TBitmap.Create;
        try
          ACrop.PixelFormat := pf24bit;
          ACrop.SetSize(ASelection.Width, ASelection.Height);
          if not BitBlt(ACrop.Canvas.Handle, 0, 0, ACrop.Width, ACrop.Height,
            AOverlay.FDesktop.Canvas.Handle, ASelection.Left, ASelection.Top, SRCCOPY) then
            RaiseLastOSError;
          AImage := EncodeChatImage(ACrop);
        finally
          ACrop.Free;
        end;
      end;
    finally
      AOverlay.FDesktop.Free;
    end;
  finally
    AOverlay.Free;
  end;
end;

{作用：冻结虚拟桌面的像素。使用位置：遮罩窗口显示前。
 实现方法：使用虚拟桌面原点及尺寸抓取所有显示器。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.TakeSnapshot;
var
  ADC: HDC;
begin
  FDesktopBounds := Bounds(GetSystemMetrics(SM_XVIRTUALSCREEN),
    GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CXVIRTUALSCREEN),
    GetSystemMetrics(SM_CYVIRTUALSCREEN));
  if FDesktopBounds.IsEmpty then
    raise EInvalidGraphic.Create('无法读取桌面尺寸');
  FDesktop.PixelFormat := pf32bit;
  FDesktop.SetSize(FDesktopBounds.Width, FDesktopBounds.Height);
  ADC := GetDC(0);
  if ADC = 0 then
    RaiseLastOSError;
  try
    if not BitBlt(FDesktop.Canvas.Handle, 0, 0, FDesktop.Width, FDesktop.Height,
      ADC, FDesktopBounds.Left, FDesktopBounds.Top, SRCCOPY or CAPTUREBLT) then
      RaiseLastOSError;
  finally
    ReleaseDC(0, ADC);
  end;
  SetBounds(FDesktopBounds.Left, FDesktopBounds.Top, FDesktop.Width, FDesktop.Height);
end;

{作用：对齐截图遮罩和桌面快照。使用位置：截图窗体显示时。
 实现方法：以物理像素设置窗体边界及置顶顺序。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.ShowCapture(ASender: TObject);
begin
  SetWindowPos(Handle, HWND_TOPMOST, FDesktopBounds.Left, FDesktopBounds.Top,
    FDesktop.Width, FDesktop.Height, SWP_NOACTIVATE);
end;

{作用：按 Esc 结束框选。使用位置：截图窗口。
 实现方法：消耗按键并关闭模态窗口。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.CaptureKeyDown(ASender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    ModalResult := mrCancel;
  end;
end;

{作用：开始框选。使用位置：截图遮罩左键按下。
 实现方法：记录客户区起点并捕获鼠标，允许反向拖动。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.CaptureMouseDown(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
begin
  if AButton <> mbLeft then
    Exit;
  FAnchor := Point(AX, AY);
  FDragging := True;
  MouseCapture := True;
  UpdateSelection(AX, AY);
end;

{作用：预览选区。使用位置：截图遮罩鼠标移动。
 实现方法：仅拖动期间刷新选区。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.CaptureMouseMove(ASender: TObject; AShift: TShiftState;
  AX, AY: Integer);
begin
  if FDragging then
    UpdateSelection(AX, AY);
end;

{作用：确认框选。使用位置：截图遮罩左键抬起。
 实现方法：释放鼠标并仅接受非空选区。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.CaptureMouseUp(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
begin
  if (AButton <> mbLeft) or not FDragging then
    Exit;
  FDragging := False;
  MouseCapture := False;
  UpdateSelection(AX, AY);
  if not FSelection.IsEmpty then
    ModalResult := mrOk;
end;

{作用：规范化选区。使用位置：截图手势。
 实现方法：按快照边界裁切两端并排序坐标。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.UpdateSelection(AX, AY: Integer);
begin
  AX := EnsureRange(AX, 0, FDesktop.Width);
  AY := EnsureRange(AY, 0, FDesktop.Height);
  FSelection := Rect(Min(FAnchor.X, AX), Min(FAnchor.Y, AY),
    Max(FAnchor.X, AX), Max(FAnchor.Y, AY));
  Invalidate;
end;

{作用：显示冻结快照及选区。使用位置：截图遮罩重绘。
 实现方法：以原尺寸绘制快照，加框提示选区边界。写入时间：2026-12-04 04:01。}
procedure TScreenCaptureForm.PaintCapture(ASender: TObject);
begin
  Canvas.Draw(0, 0, FDesktop);
  if not FSelection.IsEmpty then
  begin
    Canvas.Brush.Style := bsClear;
    Canvas.Pen.Color := clWhite;
    Canvas.Pen.Mode := pmNot;
    Canvas.Rectangle(FSelection);
    Canvas.Pen.Mode := pmCopy;
  end;
end;

end.
