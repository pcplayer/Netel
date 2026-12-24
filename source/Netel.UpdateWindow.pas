unit Netel.UpdateWindow;

interface

uses
  Winapi.Windows;

procedure ShowUpdateWindow;
procedure UpdateStatus(const AText: string);
procedure CloseUpdateWindow;
function WaitForUpdate(AHandles: array of THandle; ATimeout: DWORD): DWORD;

implementation

uses
  System.SysUtils, Winapi.CommCtrl, Winapi.Messages;

const
  MWMO_INPUTAVAILABLE = $0004;

var
  WindowHandle: HWND;

{作用：阻止意外取消。使用位置：更新对话框。实现方法：忽略关闭和默认命令。写入时间：2026-12-25。}
function DialogProc(AWindow: HWND; AMsg: UINT; AWParam: WPARAM; ALParam: LPARAM): INT_PTR; stdcall;
begin
  Result := Ord((AMsg = WM_CLOSE) or (AMsg = WM_COMMAND));
end;

{作用：更新阶段说明。使用位置：交接、安装和重启。实现方法：直接刷新文本。写入时间：2026-12-25。}
procedure UpdateStatus(const AText: string);
begin
  if WindowHandle = 0 then
    Exit;
  SetDlgItemText(WindowHandle, 102, PChar(AText));
  UpdateWindow(GetDlgItem(WindowHandle, 102));
end;

{作用：先显示更新提示。使用位置：通知旧程序退出前。实现方法：创建居中无模式窗口并刷新。写入时间：2026-12-25。}
procedure ShowUpdateWindow;
begin
  InitCommonControls;
  WindowHandle := CreateDialogParam(HInstance, MakeIntResource(101), 0, @DialogProc, 0);
  Win32Check(WindowHandle <> 0);
  SendMessage(WindowHandle, WM_SETICON, ICON_BIG, LPARAM(LoadIcon(HInstance, 'MAINICON')));
  SetWindowText(WindowHandle, 'Netel 更新');
  UpdateStatus('Netel 正在退出，更新中…');
  SendDlgItemMessage(WindowHandle, 103, PBM_SETMARQUEE, 1, 35);
  ShowWindow(WindowHandle, SW_SHOWNORMAL);
  RedrawWindow(WindowHandle, nil, 0, RDW_INVALIDATE or RDW_ALLCHILDREN or RDW_UPDATENOW);
end;

{作用：释放提示窗口。使用位置：升级器退出前。实现方法：在窗口线程销毁。写入时间：2026-12-25。}
procedure CloseUpdateWindow;
begin
  if WindowHandle <> 0 then
    DestroyWindow(WindowHandle);
  WindowHandle := 0;
end;

{作用：等待交接并保持窗口响应。使用位置：退出与重启等待。实现方法：同时监听句柄和消息，按总耗时限制等待。写入时间：2026-12-25。}
function WaitForUpdate(AHandles: array of THandle; ATimeout: DWORD): DWORD;
var
  AStart, AElapsed: UInt64;
  AMessage: TMsg;
begin
  AStart := GetTickCount64;
  repeat
    AElapsed := GetTickCount64 - AStart;
    if AElapsed >= ATimeout then
      Exit(WAIT_TIMEOUT);
    Result := MsgWaitForMultipleObjectsEx(Length(AHandles), AHandles[0],
      ATimeout - DWORD(AElapsed), QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    if Result <> WAIT_OBJECT_0 + DWORD(Length(AHandles)) then
      Exit;
    if PeekMessage(AMessage, 0, 0, 0, PM_REMOVE) then
    begin
      TranslateMessage(AMessage);
      DispatchMessage(AMessage);
    end;
  until False;
end;

end.
