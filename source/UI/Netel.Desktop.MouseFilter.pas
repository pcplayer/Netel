unit Netel.Desktop.MouseFilter;

interface

implementation

uses
  Winapi.Windows, Vcl.Controls, Vcl.Forms, P2P.Desktop.Input, Netel.Desktop.AccessPage,
  Netel.Vpn.AccessPage, Netel.IdentityPage, P2P.BoardForm;

{作用：限定远程鼠标可操作的本机界面。使用位置：VCL 主线程投递鼠标消息时。
 实现方法：沿实际子窗口向上检查授权页，仅放行主窗体、画板及普通菜单。
 写入时间：2026-12-11 19:53。}
function AllowDesktopMouse(AWindow: HWND): Boolean;
var
  AControl: TWinControl;
  AClass: array[0..31] of Char;
begin
  Result := False;
  if not Assigned(Application.MainForm) or not Application.MainForm.HandleAllocated or
    not IsWindowEnabled(Application.MainForm.Handle) then
    Exit;
  while AWindow <> 0 do
  begin
    AControl := FindControl(AWindow);
    if (AControl is TNetelDesktopAccessPage) or (AControl is TNetelVpnAccessPage) or
      (AControl is TNetelIdentityPage) then
      Exit;
    if (AControl = Application.MainForm) or (AControl is TBoardForm) then
      Exit(True);
    if (GetWindowLong(AWindow, GWL_STYLE) and WS_CHILD) = 0 then
    begin
      if GetClassName(AWindow, AClass, Length(AClass)) > 0 then
        Result := (string(AClass) = '#32768') or (string(AClass) = 'ComboLBox');
      Exit;
    end;
    AWindow := GetAncestor(AWindow, GA_PARENT);
  end;
end;

initialization
  TDesktopInput.SetLocalMouseFilter(AllowDesktopMouse);

finalization
  TDesktopInput.SetLocalMouseFilter(nil);

end.
