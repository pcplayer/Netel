unit Netel.UpdateHost;

interface

uses
  System.SysUtils, Netel.Update;

procedure RegisterUpdateInstance;
procedure SignalUpdateReady;
procedure LaunchUpdater(const ADigest: string; ARestart: Boolean);

implementation

uses
  Winapi.Windows, System.Classes;

var
  ActiveHandle: THandle = INVALID_HANDLE_VALUE;

{作用：登记运行实例。使用位置：客户端启动。实现方法：同目录进程共享读取锁，安装时独占。写入时间：2026-12-24 17:47。}
procedure RegisterUpdateInstance;
begin
  if not FileExists(ExtractFilePath(ParamStr(0)) + 'NetelUpdater.exe') then
    Exit;
  try
    if not ForceDirectories(UpdateRoot) then
      Exit;
  except
    on E: EInOutError do
      Exit;
    on E: EOSError do
      Exit;
  end;
  ActiveHandle := CreateFile(PChar(UpdateRoot + 'active.lock'), GENERIC_READ,
    FILE_SHARE_READ, nil, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
  if (ActiveHandle = INVALID_HANDLE_VALUE) and (GetLastError = ERROR_SHARING_VIOLATION) then
    raise EInvalidOpException.Create('正在安装升级，请稍后启动');
end;

{作用：通知启动完成。使用位置：首次通讯快照。实现方法：只响应升级器创建的就绪事件。写入时间：2026-12-24 17:47。}
procedure SignalUpdateReady;
var
  AName: string;
  AEvent: THandle;
begin
  AName := System.SysUtils.GetEnvironmentVariable('NETEL_READY');
  if not AName.StartsWith('Local\Netel.Ready.') then
    Exit;
  Winapi.Windows.SetEnvironmentVariable('NETEL_READY', nil);
  AEvent := OpenEvent(EVENT_MODIFY_STATE, False, PChar(AName));
  if AEvent <> 0 then
  begin
    SetEvent(AEvent);
    CloseHandle(AEvent);
  end;
end;

{作用：启动独立安装进程。使用位置：确认安装或退出时。实现方法：传递进程编号并等待接管事件。写入时间：2026-12-24 17:47。}
procedure LaunchUpdater(const ADigest: string; ARestart: Boolean);
var
  AExe, AEventName, ACommand, AMode: string;
  AStartup: TStartupInfo;
  AProcess: TProcessInformation;
  AHandles: array[0..1] of THandle;
begin
  AExe := ExtractFilePath(ParamStr(0)) + 'NetelUpdater.exe';
  if not FileExists(AExe) or (ActiveHandle = INVALID_HANDLE_VALUE) then
    raise EInvalidOpException.Create('升级器缺失或更新目录不可写，请检查安装目录');
  CloseHandle(ActiveHandle);
  ActiveHandle := CreateFile(PChar(UpdateRoot + 'active.lock'), GENERIC_READ or GENERIC_WRITE,
    0, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if ActiveHandle = INVALID_HANDLE_VALUE then
  begin
    RegisterUpdateInstance;
    raise EInvalidOpException.Create('同一目录还有其他实例在运行或无法独占更新目录，请稍后重试');
  end;
  try
    AEventName := 'Local\Netel.Handoff.' + TGUID.NewGuid.ToString;
    AHandles[0] := CreateEvent(nil, True, False, PChar(AEventName));
    Win32Check(AHandles[0] <> 0);
    try
      AStartup := Default(TStartupInfo);
      AStartup.cb := SizeOf(AStartup);
      AMode := 'later';
      if ARestart then
        AMode := 'restart';
      ACommand := Format('"%s" %d %s %s %d %s "%s"', [AExe, GetCurrentProcessId,
        AEventName, ADigest, NETEL_BUILD_NUMBER, AMode, ParamStr(1)]);
      UniqueString(ACommand);
      Win32Check(CreateProcess(PChar(AExe), PChar(ACommand), nil, nil, False, 0,
        nil, nil, AStartup, AProcess));
      CloseHandle(AProcess.hThread);
      AHandles[1] := AProcess.hProcess;
      try
        if WaitForMultipleObjects(2, @AHandles[0], False, 5000) <> WAIT_OBJECT_0 then
          raise EInvalidOpException.Create('升级器未就绪，当前版本继续运行');
      finally
        CloseHandle(AHandles[1]);
      end;
    finally
      CloseHandle(AHandles[0]);
    end;
  except
    CloseHandle(ActiveHandle);
    ActiveHandle := INVALID_HANDLE_VALUE;
    RegisterUpdateInstance;
    raise;
  end;
end;

initialization
finalization
  if ActiveHandle <> INVALID_HANDLE_VALUE then
    CloseHandle(ActiveHandle);

end.
