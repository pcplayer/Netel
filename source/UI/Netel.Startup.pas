unit Netel.Startup;

interface

procedure RunNetel(const AVersion: string);

implementation

uses
  System.SysUtils, Winapi.Windows, Vcl.Forms, Netel.UpdateHost, Netel.MainForm, P2P.Settings, P2P.SingleInstance;

{作用：报告启动检查失败。使用位置：隔离启动验证。
 实现方法：将 UTF-8 错误写入测试进程的标准错误。写入时间：2026-12-20 20:23。}
procedure WriteStartupError(const AError: Exception);
var
  ABytes: TBytes;
  AWritten: DWORD;
  AOutputHandle: THandle;
begin
  AOutputHandle := GetStdHandle(STD_ERROR_HANDLE);
  if (AOutputHandle = 0) or (AOutputHandle = INVALID_HANDLE_VALUE) then
    Exit;
  ABytes := TEncoding.UTF8.GetBytes(AError.ClassName + ': ' + AError.Message + sLineBreak);
  WriteFile(AOutputHandle, ABytes[0], Length(ABytes), AWritten, nil);
end;

{作用：启动主窗体与通讯。使用位置：取得数据库单实例锁后。
 实现方法：完成配置迁移，挂接窗口，退出时等待并释放通讯服务。
 写入时间：2026-12-20 20:23。}
procedure RunMainWindow(AInstance: TP2PSingleInstance; ACheckStartup: Boolean;
  const AVersion: string);
var
  AMain: TP2PMainForm;
begin
  NetelSettings.MigrateLegacyConfig;
  Application.CreateForm(TP2PMainForm, AMain);
  try
    Application.ShowMainForm := not ACheckStartup;
    if not ACheckStartup then
    begin
      AInstance.AttachMainForm(AMain);
      AMain.TrayIcon.Icon.Assign(Application.Icon);
      AMain.TrayIcon.Visible := True;
    end;
    AMain.StartCommunications(ACheckStartup, AVersion);
    Application.Run;
  finally
    AInstance.DetachMainForm;
    AMain.Free;
  end;
end;

{作用：编排 Netel 启动与退出。使用位置：工程主入口。
 实现方法：读取启动选项并委托参数单元，按数据库路径处理单实例和启动检查。
 写入时间：2026-12-20 20:23。}
procedure RunNetel(const AVersion: string);
var
  AInstance: TP2PSingleInstance;
  AConfig: string;
  ACheckStartup: Boolean;
begin
  Application.Initialize;
  Application.Title := 'Netel';
  Application.MainFormOnTaskbar := True;
  AConfig := ParamStr(1);
  ACheckStartup := ParamStr(2) = '--check-startup';
  if AConfig = '--check-startup' then
  begin
    ACheckStartup := True;
    AConfig := '';
  end;
  try
    if not ACheckStartup then
      RegisterUpdateInstance;
    NetelSettings.PrepareNetelConfig(AConfig);
    AInstance := TP2PSingleInstance.Create(NetelSettings.ResolvedDatabasePath, not ACheckStartup);
    try
      if AInstance.IsPrimary then
        RunMainWindow(AInstance, ACheckStartup, AVersion)
      else if ACheckStartup then
        raise EInvalidOpException.Create('已存在使用此数据库的 Netel 实例');
    finally
      AInstance.Free;
    end;
  except
    on AError: Exception do
    begin
      if ACheckStartup then
        WriteStartupError(AError)
      else
        Application.ShowException(AError);
      ExitCode := 1;
    end;
  end;
end;

end.
