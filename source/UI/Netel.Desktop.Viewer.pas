unit Netel.Desktop.Viewer;

interface

uses
  System.Classes, System.Types, System.SysUtils, Winapi.Windows, Vcl.Controls, Vcl.Forms, Vcl.Graphics,
  Vcl.ExtCtrls, Vcl.StdCtrls, Daisy.VCL.Button, P2P.Desktop.Types, P2P.Desktop.Input;

type
  TDesktopViewerInput = procedure(const AId: TGUID; AKind: TDesktopInputKind;
    AX, AY, AValue: Integer) of object;
  TDesktopViewerCommand = procedure(const AId: TGUID) of object;

  TNetelDesktopViewer = class(TForm)
    Toolbar, Viewport: TPanel;
    Video: TPaintBox;
    HorizontalScroll, VerticalScroll: TScrollBar;
    SizeButton, FullButton, ControlButton, DisconnectButton, RequestControlButton: TDaisyButton;
    procedure PaintVideo(ASender: TObject);
    procedure MoveVideo(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
    procedure DownVideo(ASender: TObject; AButton: TMouseButton; AShift: TShiftState; AX, AY: Integer);
    procedure UpVideo(ASender: TObject; AButton: TMouseButton; AShift: TShiftState; AX, AY: Integer);
    procedure WheelVideo(ASender: TObject; AShift: TShiftState; ADelta: Integer;
      AMousePos: TPoint; var AHandled: Boolean);
    procedure DownKey(ASender: TObject; var AKey: Word; AShift: TShiftState);
    procedure UpKey(ASender: TObject; var AKey: Word; AShift: TShiftState);
    procedure LoseFocus(ASender: TObject);
    procedure ClosingViewer(ASender: TObject; var AAction: TCloseAction);
    procedure ToggleSize(ASender: TObject);
    procedure ToggleFull(ASender: TObject);
    procedure EndControl(ASender: TObject);
    procedure RequestControl(ASender: TObject);
    procedure Disconnect(ASender: TObject);
    procedure FitViewerToMonitor(ASender: TObject);
    procedure ResizeViewport(ASender: TObject);
    procedure ScrollVideo(ASender: TObject);
    procedure LimitVideoScroll(ASender: TObject; ACode: TScrollCode; var APosition: Integer);
  private
    FFrame: TDesktopFrame;
    FPaintBuffer: Vcl.Graphics.TBitmap;
    FPaintBounds: TRect;
    FFrameDirty: Boolean;
    FUpdatingViewport: Boolean;
    FControl, FFocused, FOriginal, FFull: Boolean;
    FLastMove: UInt64;
    FNormalBounds: TRect;
    FNormalState: TWindowState;
    procedure UpdateViewport;
    procedure ConfigureScrollBar(AScrollBar: TScrollBar; AFrameSize, AViewSize: Integer);
    function PictureRect: TRect;
    function ContentRect: TRect;
    function PointerInput(AKind: TDesktopInputKind; AX, AY, AValue: Integer): Boolean;
  protected
    procedure Loaded; override;
  public
    LeaseId: TGUID;
    Source: TSize;
    GroupView: Boolean;
    OnInput: TDesktopViewerInput;
    OnRelease, OnEndControl, OnDisconnect, OnRequestControl: TDesktopViewerCommand;
    destructor Destroy; override;
    procedure Display(const AFrame: TDesktopFrame);
    procedure AllowControl(AAllowed: Boolean);
  end;

implementation

uses
  System.Math;

{$R *.dfm}

{作用：将画面设为不透明。使用位置：加载观看窗口后。
 实现方法：让 VCL 在视频区域逐帧失效时保留现有像素，等待合成画面提交。
 写入时间：2026-12-10 12:21。}
procedure TNetelDesktopViewer.Loaded;
begin
  inherited Loaded;
  Video.ControlStyle := Video.ControlStyle + [csOpaque];
end;

{作用：释放观看窗口的离屏位图。使用位置：窗口销毁。
 实现方法：在 VCL 线程结束位图资源的生命周期。写入时间：2026-12-10 12:21。}
destructor TNetelDesktopViewer.Destroy;
begin
  FPaintBuffer.Free;
  inherited Destroy;
end;

{作用：保证默认窗口能在本机显示器上完整显示。使用位置：打开观看窗口。
 实现方法：正常窗口的尺寸超过工作区时缩小，居中交给窗体原有定位。
 写入时间：2026-12-10 18:48。}
procedure TNetelDesktopViewer.FitViewerToMonitor(ASender: TObject);
var
  AWorkArea: TRect;
begin
  if WindowState <> wsNormal then
    Exit;
  AWorkArea := Monitor.WorkareaRect;
  if AWorkArea.IsEmpty then
    Exit;
  if (Width > AWorkArea.Width) or (Height > AWorkArea.Height) then
    SetBounds(Left, Top, Min(Width, AWorkArea.Width), Min(Height, AWorkArea.Height));
end;

{作用：在窗口尺寸变化时重算可见画面。使用位置：视口调整大小。
 实现方法：由视口统一重算滚动范围，覆盖缩放和全屏切换。
 写入时间：2026-12-10 18:48。}
procedure TNetelDesktopViewer.ResizeViewport(ASender: TObject);
begin
  UpdateViewport;
end;

{作用：配置一个方向的滚动范围。使用位置：视口完成滚动条布局后。
 实现方法：将滚动位置限制到画面末端，按可见像素数设置滚动条滑块大小。
 写入时间：2026-12-10 18:48。}
procedure TNetelDesktopViewer.ConfigureScrollBar(AScrollBar: TScrollBar; AFrameSize,
  AViewSize: Integer);
var
  AMaximum, APage, APosition: Integer;
begin
  if not AScrollBar.Visible then
  begin
    AScrollBar.Position := 0;
    Exit;
  end;
  AMaximum := Max(0, AFrameSize - 1);
  APage := EnsureRange(AViewSize, 0, AMaximum);
  APosition := Min(AScrollBar.Position, Max(0, AFrameSize - Max(1, AViewSize)));
  if AScrollBar.PageSize > AMaximum then
    AScrollBar.PageSize := 0;
  if AScrollBar.Max <> AMaximum then
    AScrollBar.SetParams(0, 0, AMaximum);
  AScrollBar.PageSize := APage;
  AScrollBar.Position := APosition;
  AScrollBar.LargeChange := EnsureRange(AViewSize, 1, High(TScrollBarInc));
end;

{作用：切换原始画面的可滚动方向。使用位置：画面尺寸、视口或显示模式变化。
 实现方法：先计算两根滚动条互相占用的空间，再按实际视频尺寸更新范围。
 写入时间：2026-12-10 18:48。}
procedure TNetelDesktopViewer.UpdateViewport;
var
  AShowHorizontal, AShowVertical: Boolean;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) or
    FUpdatingViewport or not Assigned(Video) then
    Exit;
  FUpdatingViewport := True;
  try
    AShowHorizontal := FOriginal and (FFrame.Width > Viewport.ClientWidth);
    AShowVertical := FOriginal and (FFrame.Height > Viewport.ClientHeight);
    if AShowHorizontal and (FFrame.Height > Viewport.ClientHeight - HorizontalScroll.Height) then
      AShowVertical := True;
    if AShowVertical and (FFrame.Width > Viewport.ClientWidth - VerticalScroll.Width) then
      AShowHorizontal := True;
    Viewport.DisableAlign;
    try
      HorizontalScroll.Visible := AShowHorizontal;
      VerticalScroll.Visible := AShowVertical;
    finally
      Viewport.EnableAlign;
    end;
    ConfigureScrollBar(HorizontalScroll, FFrame.Width, Video.Width);
    ConfigureScrollBar(VerticalScroll, FFrame.Height, Video.Height);
  finally
    FUpdatingViewport := False;
  end;
  Video.Invalidate;
end;

{作用：约束从鼠标或键盘得到的滚动位置。使用位置：原生滚动条处理滚动消息。
 实现方法：末端以最后一页为准，确保不会滚到画面之外。
 写入时间：2026-12-10 18:48。}
procedure TNetelDesktopViewer.LimitVideoScroll(ASender: TObject; ACode: TScrollCode;
  var APosition: Integer);
var
  AScrollBar: TScrollBar;
begin
  AScrollBar := TScrollBar(ASender);
  APosition := Min(APosition, AScrollBar.Max - Max(1, AScrollBar.PageSize) + 1);
end;

{作用：平移观看窗口中的画面。使用位置：用户拖动或点击本机滚动条。
 实现方法：释放远程输入焦点，再用当前偏移重绘已有帧。
 写入时间：2026-12-10 18:48。}
procedure TNetelDesktopViewer.ScrollVideo(ASender: TObject);
begin
  if FUpdatingViewport then
    Exit;
  LoseFocus(Self);
  Video.Invalidate;
end;

{作用：计算当前有效画面范围。使用位置：绘制和输入转换。
 实现方法：按等比适应或原始像素大小放置，并应用视口偏移。
 写入时间：2026-12-10 11:29。}
function TNetelDesktopViewer.PictureRect: TRect;
var
  AScale: Double;
  AWidth, AHeight, ALeft, ATop: Integer;
begin
  Result := TRect.Empty;
  if (FFrame.Width = 0) or (FFrame.Height = 0) then
    Exit;
  AScale := 1;
  if not FOriginal then
    AScale := Min(Video.Width / FFrame.Width, Video.Height / FFrame.Height);
  AWidth := Round(FFrame.Width * AScale);
  AHeight := Round(FFrame.Height * AScale);
  AWidth := Max(1, AWidth);
  AHeight := Max(1, AHeight);
  ALeft := Max(0, (Video.Width - AWidth) div 2) - HorizontalScroll.Position;
  ATop := Max(0, (Video.Height - AHeight) div 2) - VerticalScroll.Position;
  Result := Rect(ALeft, ATop, ALeft + AWidth, ATop + AHeight);
end;

{作用：排除 H.264 码流内的留边。使用位置：观看窗口的输入命中。
 实现方法：按发送端的等比缩放和偶数对齐规则反算实际画面范围。
 写入时间：2026-12-10 11:32。}
function TNetelDesktopViewer.ContentRect: TRect;
var
  AVideo: TRect;
  AWidth, AHeight, ALeft, ATop: Integer;
begin
  AVideo := PictureRect;
  Result := AVideo;
  if AVideo.IsEmpty or (Source.cx <= 0) or (Source.cy <= 0) or
    ((Source.cx = FFrame.Width) and (Source.cy = FFrame.Height)) then
    Exit;
  AWidth := Min(FFrame.Width, FFrame.Height * Source.cx div Source.cy) and not 1;
  AHeight := Min(FFrame.Height, FFrame.Width * Source.cy div Source.cx) and not 1;
  ALeft := ((FFrame.Width - AWidth) div 2) and not 1;
  ATop := ((FFrame.Height - AHeight) div 2) and not 1;
  Result := Rect(AVideo.Left + MulDiv(ALeft, AVideo.Width, FFrame.Width),
    AVideo.Top + MulDiv(ATop, AVideo.Height, FFrame.Height),
    AVideo.Left + MulDiv(ALeft + AWidth, AVideo.Width, FFrame.Width),
    AVideo.Top + MulDiv(ATop + AHeight, AVideo.Height, FFrame.Height));
end;

{作用：绘制已解码的完整 BGRA 画面。使用位置：VCL 画布重绘。
 实现方法：在复用的离屏位图合成留边和帧，最后一次提交到可见画布。
 写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.PaintVideo(ASender: TObject);
var
  ABounds: TRect;
  AInfo: TBitmapInfo;
  ASizeChanged: Boolean;
begin
  if (Video.Width <= 0) or (Video.Height <= 0) then
    Exit;
  if not Assigned(FPaintBuffer) then
    FPaintBuffer := Vcl.Graphics.TBitmap.Create;
  ASizeChanged := (FPaintBuffer.Width <> Video.Width) or (FPaintBuffer.Height <> Video.Height);
  if ASizeChanged then
    FPaintBuffer.SetSize(Video.Width, Video.Height);
  ABounds := TRect.Empty;
  if Length(FFrame.Updates) = 1 then
    ABounds := PictureRect;
  if ASizeChanged or not EqualRect(FPaintBounds, ABounds) then
  begin
    PatBlt(FPaintBuffer.Canvas.Handle, 0, 0, Video.Width, Video.Height, BLACKNESS);
    FPaintBounds := ABounds;
    FFrameDirty := True;
  end;
  if FFrameDirty then
  begin
    if not ABounds.IsEmpty then
    begin
      AInfo := Default(TBitmapInfo);
      AInfo.bmiHeader.biSize := SizeOf(AInfo.bmiHeader);
      AInfo.bmiHeader.biWidth := FFrame.Width;
      AInfo.bmiHeader.biHeight := -FFrame.Height;
      AInfo.bmiHeader.biPlanes := 1;
      AInfo.bmiHeader.biBitCount := 32;
      StretchDIBits(FPaintBuffer.Canvas.Handle, ABounds.Left, ABounds.Top, ABounds.Width,
        ABounds.Height, 0, 0, FFrame.Width, FFrame.Height, @FFrame.Updates[0].Pixels[0],
        AInfo, DIB_RGB_COLORS, SRCCOPY);
    end;
    FFrameDirty := False;
  end;
  BitBlt(Video.Canvas.Handle, 0, 0, Video.Width, Video.Height, FPaintBuffer.Canvas.Handle,
    0, 0, SRCCOPY);
end;

{作用：替换观看窗口的完整帧。使用位置：主线程合并媒体回调。
 实现方法：接管不可变像素引用，延迟到重绘时显示。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.Display(const AFrame: TDesktopFrame);
var
  ASizeChanged: Boolean;
begin
  ASizeChanged := (FFrame.Width <> AFrame.Width) or (FFrame.Height <> AFrame.Height);
  if AFrame.FrameId = 0 then
    LoseFocus(Self);
  FFrame := AFrame;
  FFrameDirty := True;
  if ASizeChanged then
    UpdateViewport
  else
    Video.Invalidate;
end;

{作用：刷新本窗口当前控制状态。使用位置：会话握手及降级通知。
 实现方法：权限关闭时释放本地焦点状态。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.AllowControl(AAllowed: Boolean);
begin
  if not AAllowed then
    FFocused := False;
  FControl := AAllowed;
  ControlButton.Visible := AAllowed;
  RequestControlButton.Visible := not AAllowed and not GroupView;
end;

{作用：将画面内指针映射到归一化屏幕坐标。使用位置：鼠标和滚轮输入。
 实现方法：滤掉留边，按同一个绘制矩形换算坐标。写入时间：2026-12-10 11:29。}
function TNetelDesktopViewer.PointerInput(AKind: TDesktopInputKind; AX, AY, AValue: Integer): Boolean;
var
  ABounds: TRect;
begin
  ABounds := ContentRect;
  Result := FControl and Active and Assigned(OnInput) and Video.ClientRect.Contains(Point(AX, AY)) and
    ABounds.Contains(Point(AX, AY));
  if Result then
    OnInput(LeaseId, AKind, MulDiv(AX - ABounds.Left, 65535, Max(1, ABounds.Width - 1)),
      MulDiv(AY - ABounds.Top, 65535, Max(1, ABounds.Height - 1)), AValue);
end;

{作用：合并高频鼠标移动。使用位置：视频区域 MouseMove。
 实现方法：控制焦点生效后每 30 毫秒最多提交一次坐标。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.MoveVideo(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
var
  ANow: UInt64;
begin
  ANow := GetTickCount64;
  if FFocused and (ANow - FLastMove >= 30) and PointerInput(diMove, AX, AY, 0) then
    FLastMove := ANow;
end;

{作用：在有效画面上启用输入并转发按下。使用位置：视频区域 MouseDown。
 实现方法：按左右中按钮映射协议类别，点击有效画面才获得控制焦点。
 写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.DownVideo(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
const
  Kinds: array[TMouseButton] of TDesktopInputKind = (diLeftDown, diRightDown, diMiddleDown);
begin
  FFocused := PointerInput(Kinds[AButton], AX, AY, 0);
  ActiveControl := nil;
end;

{作用：转发鼠标抬起或释放当前输入状态。使用位置：视频区域 MouseUp。
 实现方法：在画面内按按钮发送，画面外释放远程按下状态。
 写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.UpVideo(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
const
  Kinds: array[TMouseButton] of TDesktopInputKind = (diLeftUp, diRightUp, diMiddleUp);
begin
  if FFocused and not PointerInput(Kinds[AButton], AX, AY, 0) then
    LoseFocus(Self);
end;

{作用：发送画面中的滚动。使用位置：观看窗口 MouseWheel。
 实现方法：将屏幕坐标转到视频表面再检查有效范围。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.WheelVideo(ASender: TObject; AShift: TShiftState; ADelta: Integer;
  AMousePos: TPoint; var AHandled: Boolean);
var
  APoint: TPoint;
begin
  APoint := Video.ScreenToClient(AMousePos);
  AHandled := FFocused and PointerInput(diWheel, APoint.X, APoint.Y, ADelta);
end;

{作用：转发观看者按键。使用位置：窗口收到 KeyDown。
 实现方法：只在窗口和画面处于控制焦点时消费事件。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.DownKey(ASender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if FFocused and FControl and Active and Assigned(OnInput) then
  begin
    OnInput(LeaseId, diKeyDown, 0, 0, AKey);
    AKey := 0;
  end;
end;

{作用：转发观看者按键抬起。使用位置：窗口收到 KeyUp。
 实现方法：使用与按下相同的控制焦点和当前许可。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.UpKey(ASender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if FFocused and FControl and Active and Assigned(OnInput) then
  begin
    OnInput(LeaseId, diKeyUp, 0, 0, AKey);
    AKey := 0;
  end;
end;

{作用：丢失控制焦点时清理键鼠。使用位置：观看窗口失活和切换显示模式。
 实现方法：停止提交输入并向主机发送释放请求。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.LoseFocus(ASender: TObject);
begin
  if FFocused and Assigned(OnRelease) then
    OnRelease(LeaseId);
  FFocused := False;
end;

{作用：关闭观看窗口时断开画面。使用位置：用户关闭或远端停止。
 实现方法：通知组装层清理索引，随后让 VCL 释放窗体。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.ClosingViewer(ASender: TObject; var AAction: TCloseAction);
begin
  FFocused := False;
  if Assigned(OnDisconnect) then
    OnDisconnect(LeaseId);
  AAction := caFree;
end;

{作用：切换适应窗口和原始尺寸。使用位置：观看窗口尺寸按钮。
 实现方法：调整绘制比例并刷新。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.ToggleSize(ASender: TObject);
begin
  LoseFocus(Self);
  FOriginal := not FOriginal;
  if FOriginal then
    SizeButton.Caption := '适应窗口'
  else
    SizeButton.Caption := '原始大小';
  UpdateViewport;
end;

{作用：切换观看全屏。使用位置：观看窗口全屏按钮。
 实现方法：保留原有窗体尺寸和状态后覆盖当前显示器。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.ToggleFull(ASender: TObject);
begin
  LoseFocus(Self);
  FFull := not FFull;
  if FFull then
  begin
    FNormalState := WindowState;
    WindowState := wsNormal;
    FNormalBounds := BoundsRect;
    BorderStyle := bsNone;
    BoundsRect := Monitor.BoundsRect;
    FullButton.Caption := '退出全屏';
  end
  else
  begin
    BorderStyle := bsSizeable;
    BoundsRect := FNormalBounds;
    WindowState := FNormalState;
    FullButton.Caption := '全屏';
  end;
end;

{作用：保留画面并退出远程控制。使用位置：观看窗口按钮。
 实现方法：关闭本地控制，通知主机降级当前许可。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.EndControl(ASender: TObject);
begin
  AllowControl(False);
  if Assigned(OnEndControl) then
    OnEndControl(LeaseId);
end;

{作用：断开观看。使用位置：观看窗口工具条。
 实现方法：复用窗体关闭及会话清理路径。写入时间：2026-12-10 11:29。}
procedure TNetelDesktopViewer.Disconnect(ASender: TObject);
begin
  Close;
end;

{作用：从只读窗口请求控制。使用位置：私聊观看工具条。
 实现方法：交由桌面服务重新向分享者请求授权。写入时间：2026-12-10 11:45。}
procedure TNetelDesktopViewer.RequestControl(ASender: TObject);
begin
  if not FControl and not GroupView and Assigned(OnRequestControl) then
    OnRequestControl(LeaseId);
end;

end.
