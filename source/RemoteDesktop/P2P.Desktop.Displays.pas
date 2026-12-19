unit P2P.Desktop.Displays;

interface

uses
  System.Types, Winapi.Windows;

const
  DESKTOP_PRIMARY_DISPLAY = 'primary';

type
  TDesktopDisplay = record
    Id, Name: string;
    Handle: HMONITOR;
    Bounds: TRect;
    Primary, FixedIdentity: Boolean;
  end;

function DesktopDisplays: TArray<TDesktopDisplay>;
function FindDesktopDisplay(const AId: string; out ADisplay: TDesktopDisplay): Boolean;
function DesktopDisplayBounds(AMonitor: HMONITOR; out ABounds: TRect): Boolean;

implementation

uses
  System.SysUtils, System.Generics.Collections, Winapi.MultiMon, P2P.Desktop.Types;

const
  MONITOR_INTERFACE_NAME = 1; // EDD_GET_DEVICE_INTERFACE_NAME

{作用：取选择显示器的 Windows 桌面坐标。使用位置：授权和键鼠定位。
 实现方法：通过 HMONITOR 查询当前挂接范围。写入时间：2026-12-10 11:50。}
function DesktopDisplayBounds(AMonitor: HMONITOR; out ABounds: TRect): Boolean;
var
  AInfo: TMonitorInfo;
begin
  AInfo := Default(TMonitorInfo);
  AInfo.cbSize := SizeOf(AInfo);
  Result := GetMonitorInfo(AMonitor, @AInfo);
  ABounds := AInfo.rcMonitor;
end;

{作用：收集可用于远程屏幕的显示器。使用位置：本机显示器枚举。
 实现方法：优先取得设备接口路径，对无法识别的设备只提供本次选择。
 写入时间：2026-12-10 11:50。}
function CollectDesktopDisplay(AMonitor: HMONITOR; ADC: HDC; ABounds: PRect;
  AData: LPARAM): BOOL; stdcall;
var
  AInfo: TMonitorInfoEx;
  ADevice: TDisplayDevice;
  ADisplay: TDesktopDisplay;
begin
  Result := True;
  AInfo := Default(TMonitorInfoEx);
  AInfo.cbSize := SizeOf(AInfo);
  if not GetMonitorInfo(AMonitor, PMonitorInfo(@AInfo)) or
    not DesktopSizeValid(AInfo.rcMonitor.Width, AInfo.rcMonitor.Height) then
    Exit;
  ADisplay := Default(TDesktopDisplay);
  ADisplay.Handle := AMonitor;
  ADisplay.Bounds := AInfo.rcMonitor;
  ADisplay.Primary := (AInfo.dwFlags and MONITORINFOF_PRIMARY) <> 0;
  ADisplay.Name := PChar(@AInfo.szDevice[0]);
  ADisplay.Id := 'gdi:' + ADisplay.Name;
  ADevice := Default(TDisplayDevice);
  ADevice.cb := SizeOf(ADevice);
  if EnumDisplayDevices(@AInfo.szDevice[0], 0, ADevice, MONITOR_INTERFACE_NAME) and
    (ADevice.DeviceID[0] <> #0) then
  begin
    ADisplay.Id := PChar(@ADevice.DeviceID[0]);
    ADisplay.FixedIdentity := True;
    if ADevice.DeviceString[0] <> #0 then
      ADisplay.Name := PChar(@ADevice.DeviceString[0]);
  end;
  TList<TDesktopDisplay>(Pointer(AData)).Add(ADisplay);
end;

{作用：列出当前可用桌面显示器。使用位置：本机选择和许可复核。
 实现方法：枚举当前输入桌面的捕获候选。写入时间：2026-12-10 11:50。}
function DesktopDisplays: TArray<TDesktopDisplay>;
var
  ADisplays: TList<TDesktopDisplay>;
begin
  ADisplays := TList<TDesktopDisplay>.Create;
  try
    EnumDisplayMonitors(0, nil, @CollectDesktopDisplay, LPARAM(ADisplays));
    Result := ADisplays.ToArray;
  finally
    ADisplays.Free;
  end;
end;

{作用：重新解析已选择的显示器。使用位置：开始媒体或持久授权前。
 实现方法：仅返回匹配的设备身份，主屏别名供未指定设备的调用方使用。
 写入时间：2026-12-10 11:50。}
function FindDesktopDisplay(const AId: string; out ADisplay: TDesktopDisplay): Boolean;
var
  AItem: TDesktopDisplay;
begin
  for AItem in DesktopDisplays do
    if SameText(AItem.Id, AId) or (SameText(AId, DESKTOP_PRIMARY_DISPLAY) and AItem.Primary) then
    begin
      ADisplay := AItem;
      Exit(True);
    end;
  ADisplay := Default(TDesktopDisplay);
  Result := False;
end;

end.
