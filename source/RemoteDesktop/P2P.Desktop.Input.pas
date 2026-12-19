unit P2P.Desktop.Input;

interface

{$MINENUMSIZE 1}

uses
  System.Types, Winapi.Windows;

type
  TDesktopInputKind = (diMove = 0, diLeftDown = 1, diLeftUp = 2,
    diRightDown = 3, diRightUp = 4, diMiddleDown = 5, diMiddleUp = 6,
    diWheel = 7, diKeyDown = 8, diKeyUp = 9);

  TDesktopMouseFilter = function(AWindow: HWND): Boolean;

  TDesktopInput = class
  private
    FMonitor: HMONITOR;
    FBounds: TRect;
    FKeys: array[0..255] of Boolean;
    FButtons: array[0..2] of Boolean;
    function ApplyKey(AKind: TDesktopInputKind; AKey: Integer): Boolean;
    function ApplyMouse(AKind: TDesktopInputKind; AX, AY, AWheel: Integer): Boolean;
  public
    // 宿主界面线程在启动通讯前安装，停止通讯后卸载。
    class procedure SetLocalMouseFilter(AFilter: TDesktopMouseFilter); static;
    constructor Create(AMonitor: HMONITOR);
    destructor Destroy; override;
    function Apply(AKind: TDesktopInputKind; AX, AY, AValue: Integer): Boolean;
    procedure ReleaseAll;
  end;

implementation

uses
  System.SysUtils, Winapi.MultiMon, P2P.Desktop.Displays;

const
  MOUSE_VIRTUAL_DESKTOP = $4000;
  DESKTOP_MOUSE_MARKER = $4E544D53; // NTMS
  BUTTON_DOWN_FLAGS: array[0..2] of DWORD =
    (MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_MIDDLEDOWN);
  BUTTON_UP_FLAGS: array[0..2] of DWORD =
    (MOUSEEVENTF_LEFTUP, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_MIDDLEUP);
  BUTTON_KEYS: array[0..2] of Integer = (VK_LBUTTON, VK_RBUTTON, VK_MBUTTON);

var
  // 仅宿主界面线程持有钩子与回调。通讯线程运行期间线程号只读。
  LocalMouseHook: HHOOK;
  LocalMouseThread: DWORD;
  LocalMouseFilter: TDesktopMouseFilter;

{作用：在接收线程按实际窗口过滤本模块的鼠标消息。使用位置：宿主界面消息循环。
 实现方法：只检查带本地标记的鼠标事件，转交宿主核对目标。写入时间：2026-12-11 19:53。}
function FilterDesktopMouse(ACode: Integer; AMessage: WPARAM; AData: LPARAM): LRESULT; stdcall;
var
  AMouse: PMouseHookStruct;
begin
  if ACode >= 0 then
  begin
    AMouse := PMouseHookStruct(AData);
    if (AMouse.dwExtraInfo = DESKTOP_MOUSE_MARKER) and
      (not Assigned(LocalMouseFilter) or not LocalMouseFilter(AMouse.hwnd)) then
      Exit(1);
  end;
  Result := CallNextHookEx(LocalMouseHook, ACode, AMessage, AData);
end;

{作用：为本进程的界面线程登记远程鼠标策略。使用位置：宿主初始化和退出。
 实现方法：仅在本线程安装过滤器，安装失败保留本进程输入限制。写入时间：2026-12-11 19:53。}
class procedure TDesktopInput.SetLocalMouseFilter(AFilter: TDesktopMouseFilter);
begin
  LocalMouseThread := 0;
  if LocalMouseHook <> 0 then
  begin
    UnhookWindowsHookEx(LocalMouseHook);
    LocalMouseHook := 0;
  end;
  LocalMouseFilter := AFilter;
  if Assigned(AFilter) then
  begin
    LocalMouseHook := SetWindowsHookEx(WH_MOUSE, FilterDesktopMouse, 0, GetCurrentThreadId);
    if LocalMouseHook <> 0 then
      LocalMouseThread := GetCurrentThreadId;
  end;
end;

{作用：检查输入目标。使用位置：鼠标和键盘注入前。
 实现方法：本进程只允许已安装目标过滤器的线程接收远程鼠标。写入时间：2026-12-10 11:28。}
function InputWindowAllowed(AWindow: HWND; AMouse: Boolean): Boolean;
var
  APid, AThread: DWORD;
begin
  APid := 0;
  AThread := GetWindowThreadProcessId(AWindow, @APid);
  Result := (AThread <> 0) and (APid <> 0) and
    ((APid <> GetCurrentProcessId) or (AMouse and (AThread = LocalMouseThread)));
end;

{作用：绑定输入到本机分享的显示器。使用位置：控制许可建立之后。
 实现方法：保存初始显示器矩形供运行期检测拓扑改变。写入时间：2026-12-10 11:28。}
constructor TDesktopInput.Create(AMonitor: HMONITOR);
begin
  inherited Create;
  if AMonitor = 0 then
    AMonitor := MonitorFromPoint(Point(0, 0), MONITOR_DEFAULTTOPRIMARY);
  FMonitor := AMonitor;
  if not DesktopDisplayBounds(FMonitor, FBounds) then
    raise EInvalidOpException.Create('当前控制显示器不可用');
end;

{作用：释放远端输入状态。使用位置：控制结束。
 实现方法：清除远端已成功按下的键与按钮。写入时间：2026-12-10 11:28。}
destructor TDesktopInput.Destroy;
begin
  ReleaseAll;
  inherited Destroy;
end;

{作用：构造虚拟键输入。使用位置：执行键事件和释放时。
 实现方法：区分增强键与抬起标志，只设置 Win32 INPUT 所需字段。
 写入时间：2026-12-10 11:28。}
function KeyInput(AKey: Integer; AUp: Boolean): TInput;
begin
  Result := Default(TInput);
  Result.Itype := INPUT_KEYBOARD;
  Result.ki.wVk := Word(AKey);
  if AKey in [VK_INSERT, VK_DELETE, VK_HOME, VK_END, VK_PRIOR, VK_NEXT,
    VK_LEFT, VK_RIGHT, VK_UP, VK_DOWN, VK_RCONTROL, VK_RMENU, VK_DIVIDE] then
    Result.ki.dwFlags := KEYEVENTF_EXTENDEDKEY;
  if AUp then
    Result.ki.dwFlags := Result.ki.dwFlags or KEYEVENTF_KEYUP;
end;

{作用：转发经过授权的普通键盘事件。使用位置：控制流接收。
 实现方法：跟踪本流成功按下的键，跳过本地已按下的键和系统专用键。
 写入时间：2026-12-10 11:28。}
function TDesktopInput.ApplyKey(AKind: TDesktopInputKind; AKey: Integer): Boolean;
var
  AInput: TInput;
  AUp: Boolean;
  AWindow: HWND;
begin
  if (AKey < VK_BACK) or (AKey >= 255) or
    (AKey in [VK_LWIN, VK_RWIN, VK_APPS, VK_SLEEP, VK_PACKET, VK_PROCESSKEY]) then
    Exit(True);
  AUp := AKind = diKeyUp;
  if AUp and not FKeys[AKey] then
    Exit(True);
  AWindow := GetForegroundWindow;
  if not InputWindowAllowed(AWindow, False) or
    (MonitorFromWindow(AWindow, MONITOR_DEFAULTTONULL) <> FMonitor) then
  begin
    ReleaseAll;
    Exit(True);
  end;
  if not AUp and not FKeys[AKey] and (GetAsyncKeyState(AKey) < 0) then
    Exit(True);
  AInput := KeyInput(AKey, AUp);
  Result := SendInput(1, AInput, SizeOf(AInput)) = 1;
  if Result then
    FKeys[AKey] := not AUp;
end;

{作用：将画面归一化坐标转换为 Windows 虚拟桌面输入。
 使用位置：鼠标移动、按钮和滚轮。实现方法：处理负坐标与留边，跟踪远程按钮。
 写入时间：2026-12-10 11:28。}
function TDesktopInput.ApplyMouse(AKind: TDesktopInputKind; AX, AY, AWheel: Integer): Boolean;
var
  AInput: TInput;
  APoint: TPoint;
  AWidth, AHeight, AButton: Integer;
  AUp: Boolean;
begin
  if (AX < 0) or (AX > 65535) or (AY < 0) or (AY > 65535) then
    Exit(False);
  APoint.X := FBounds.Left + MulDiv(AX, FBounds.Width - 1, 65535);
  APoint.Y := FBounds.Top + MulDiv(AY, FBounds.Height - 1, 65535);
  if not InputWindowAllowed(WindowFromPoint(APoint), True) then
  begin
    ReleaseAll;
    Exit(True);
  end;
  AWidth := GetSystemMetrics(SM_CXVIRTUALSCREEN);
  AHeight := GetSystemMetrics(SM_CYVIRTUALSCREEN);
  if (AWidth <= 1) or (AHeight <= 1) then
    Exit(False);
  AInput := Default(TInput);
  AInput.Itype := INPUT_MOUSE;
  AInput.mi.dwExtraInfo := DESKTOP_MOUSE_MARKER;
  AInput.mi.dx := MulDiv(APoint.X - GetSystemMetrics(SM_XVIRTUALSCREEN), 65535, AWidth - 1);
  AInput.mi.dy := MulDiv(APoint.Y - GetSystemMetrics(SM_YVIRTUALSCREEN), 65535, AHeight - 1);
  AInput.mi.dwFlags := MOUSEEVENTF_MOVE or MOUSEEVENTF_ABSOLUTE or MOUSE_VIRTUAL_DESKTOP;
  AButton := -1;
  AUp := False;
  if AKind in [diLeftDown..diMiddleUp] then
  begin
    AButton := (Ord(AKind) - Ord(diLeftDown)) div 2;
    AUp := AKind in [diLeftUp, diRightUp, diMiddleUp];
    if (AUp and not FButtons[AButton]) or
      (not AUp and (FButtons[AButton] or (GetAsyncKeyState(BUTTON_KEYS[AButton]) < 0))) then
      Exit(True);
    if AUp then
      AInput.mi.dwFlags := AInput.mi.dwFlags or BUTTON_UP_FLAGS[AButton]
    else
      AInput.mi.dwFlags := AInput.mi.dwFlags or BUTTON_DOWN_FLAGS[AButton];
  end
  else if AKind = diWheel then
  begin
    if (AWheel < -1200) or (AWheel > 1200) then
      Exit(False);
    AInput.mi.dwFlags := AInput.mi.dwFlags or MOUSEEVENTF_WHEEL;
    Move(AWheel, AInput.mi.mouseData, SizeOf(AWheel));
  end;
  Result := SendInput(1, AInput, SizeOf(AInput)) = 1;
  if Result and (AButton >= 0) then
    FButtons[AButton] := not AUp;
end;

{作用：执行一条当前许可的输入。使用位置：桌面服务的最终授权边界。
 实现方法：先核对显示器拓扑，再按类别调用标准 Windows 输入接口。
 写入时间：2026-12-10 11:28。}
function TDesktopInput.Apply(AKind: TDesktopInputKind; AX, AY, AValue: Integer): Boolean;
var
  ABounds: TRect;
begin
  if not DesktopDisplayBounds(FMonitor, ABounds) or not EqualRect(ABounds, FBounds) then
    Exit(False);
  if AKind in [diKeyDown, diKeyUp] then
    Result := ApplyKey(AKind, AValue)
  else
    Result := ApplyMouse(AKind, AX, AY, AValue);
end;

{作用：结束当前流的鼠标和键盘按下状态。使用位置：撤权、失焦或断线。
 实现方法：只对本流登记的按下事件发送对应抬起，再清空登记。
 写入时间：2026-12-10 11:28。}
procedure TDesktopInput.ReleaseAll;
var
  AInput: TInput;
  AIndex: Integer;
begin
  for AIndex := Low(FKeys) to High(FKeys) do
    if FKeys[AIndex] then
    begin
      AInput := KeyInput(AIndex, True);
      SendInput(1, AInput, SizeOf(AInput));
      FKeys[AIndex] := False;
    end;
  for AIndex := Low(FButtons) to High(FButtons) do
    if FButtons[AIndex] then
    begin
      AInput := Default(TInput);
      AInput.Itype := INPUT_MOUSE;
      AInput.mi.dwExtraInfo := DESKTOP_MOUSE_MARKER;
      AInput.mi.dwFlags := BUTTON_UP_FLAGS[AIndex];
      SendInput(1, AInput, SizeOf(AInput));
      FButtons[AIndex] := False;
    end;
end;

end.
