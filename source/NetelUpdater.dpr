program NetelUpdater;

{$IFDEF NETEL_PROJECT_RES}
{$R *.res}
{$R NetelUpdaterDialog.res}
{$ELSE}
{$R NetelUpdaterIcon.res}
{$ENDIF}

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.IOUtils,
  P2P.Identity in 'Common\P2P.Identity.pas',
  Netel.UpdateWindow in 'Netel.UpdateWindow.pas',
  Netel.Update in 'Netel.Update.pas';

{作用：记录升级结果。使用位置：安装和恢复。实现方法：追加到本程序更新区。写入时间：2026-12-24 17:34。}
procedure Report(const AMessage: string);
begin
  try
    TFile.AppendAllText(UpdateRoot + 'Update.log', DateTimeToStr(Now) + ' ' +
      AMessage + sLineBreak, TEncoding.UTF8);
  except
    on E: Exception do
      OutputDebugString(PChar(E.Message));
  end;
end;

{作用：启动替换后的程序。使用位置：安装和恢复。实现方法：继承工作目录和原配置参数。写入时间：2026-12-24 17:34。}
function StartClient(const AExe: string): THandle;
var
  AStartup: TStartupInfo;
  AProcess: TProcessInformation;
  ACommand: string;
begin
  AStartup := Default(TStartupInfo);
  AStartup.cb := SizeOf(AStartup);
  ACommand := '"' + AExe + '"';
  if ParamStr(6) <> '' then
    ACommand := ACommand + ' "' + ParamStr(6) + '"';
  UniqueString(ACommand);
  Win32Check(CreateProcess(PChar(AExe), PChar(ACommand), nil, nil, False, 0,
    nil, nil, AStartup, AProcess));
  CloseHandle(AProcess.hThread);
  Result := AProcess.hProcess;
end;

{作用：安装已验证版本。使用位置：主进程交接后。实现方法：同卷替换并监测新进程启动信号。写入时间：2026-12-24 17:34。}
procedure Install(const APackage: TUpdatePackage; const AFolder: string);
var
  AExe, ATemp, ABackup, AReady: string;
  AHandles: array[0..1] of THandle;
  AResult: DWORD;
  AGuard: TFileStream;
  AStream: THandleStream;
  AImage: TBytes;
begin
  AExe := ExtractFilePath(ParamStr(0)) + 'Netel.exe';
  ATemp := UpdateRoot + TGUID.NewGuid.ToString + '.new';
  ABackup := UpdateRoot + TGUID.NewGuid.ToString + '.bak';
  AReady := 'Local\Netel.Ready.' + TGUID.NewGuid.ToString;
  AHandles[0] := CreateEvent(nil, True, False, PChar(AReady));
  Win32Check(AHandles[0] <> 0);
  try
    UpdateStatus('正在安装 Netel，更新中…');
    AImage := APackage.Image(AFolder);
    AGuard := TFileStream.Create(UpdateRoot + 'active.lock', fmOpenReadWrite or fmShareExclusive);
    try
      AStream := THandleStream.Create(CreateFile(PChar(ATemp), GENERIC_WRITE, 0,
        nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0));
      try
        Win32Check(AStream.Handle <> INVALID_HANDLE_VALUE);
        AStream.WriteBuffer(AImage[0], Length(AImage));
        Win32Check(FlushFileBuffers(AStream.Handle));
      finally
        CloseHandle(AStream.Handle);
        AStream.Free;
      end;
      Report('Preparing ' + ATemp + ' backup ' + ABackup);
      if not ReplaceFile(PChar(AExe), PChar(ATemp), PChar(ABackup), 0, nil, nil) then
      begin
        var ALastError := GetLastError;
        if not FileExists(AExe) and FileExists(ABackup) then
          Win32Check(MoveFile(PChar(ABackup), PChar(AExe)));
        RaiseLastOSError(ALastError);
      end;
    finally
      AGuard.Free;
    end;
    if ParamStr(5) = 'later' then
    begin
      Report('Installed on exit. Backup ' + ABackup);
      Exit;
    end;
    try
      Win32Check(Winapi.Windows.SetEnvironmentVariable('NETEL_READY', PChar(AReady)));
      UpdateStatus('更新已安装，正在启动 Netel…');
      AHandles[1] := StartClient(AExe);
      try
        AResult := WaitForUpdate(AHandles, 60000);
        if AResult = WAIT_OBJECT_0 + 1 then
          raise EInvalidOpException.Create('新版未完成启动');
        if AResult <> WAIT_OBJECT_0 then
        begin
          Report('Startup unconfirmed. Backup ' + ABackup);
          Exit;
        end;
        Report('Ready ' + APackage.Version);
      finally
        CloseHandle(AHandles[1]);
      end;
    except
      Winapi.Windows.SetEnvironmentVariable('NETEL_READY', nil);
      UpdateStatus('新版启动失败，正在恢复原版本…');
      Win32Check(ReplaceFile(PChar(AExe), PChar(ABackup), nil, 0, nil, nil));
      Report('Rolled back');
      CloseHandle(StartClient(AExe));
      raise;
    end;
  finally
    CloseHandle(AHandles[0]);
  end;
end;

{作用：接管安装。使用位置：升级器入口。实现方法：固定目标和摘要路径，先验签再通知主程序退出。写入时间：2026-12-24 17:34。}
procedure Run;
var
  AParent, AEvent: THandle;
  ADigest, AFolder: string;
  AClientBuild: Integer;
  APackage: TUpdatePackage;
  C: Char;
  ALock: TFileStream;
begin
  ADigest := ParamStr(3);
  if (Length(ADigest) <> 64) or (PublisherKey = '') then
    raise EArgumentException.Create('缺少有效的升级参数');
  for C in ADigest do
    if not CharInSet(C, ['0'..'9', 'a'..'f', 'A'..'F']) then
      raise EArgumentException.Create('摘要无效');
  ALock := TFileStream.Create(UpdateRoot + 'install.lock', fmCreate or fmShareExclusive);
  try
    AParent := OpenProcess(SYNCHRONIZE, False, StrToInt(ParamStr(1)));
    Win32Check(AParent <> 0);
    try
      AClientBuild := StrToInt(ParamStr(4));
      if AClientBuild < 0 then
        raise EArgumentException.Create('主程序 Build 无效');
      AFolder := UpdateFolder(ADigest);
      APackage := TUpdatePackage.Parse(TFile.ReadAllText(AFolder + 'ticket.txt',
        TEncoding.UTF8), AClientBuild);
      if APackage.Digest <> ADigest then
        raise EArgumentException.Create('更新包摘要与请求不一致');
      APackage.Image(AFolder);
      AEvent := OpenEvent(EVENT_MODIFY_STATE, False, PChar(ParamStr(2)));
      Win32Check(AEvent <> 0);
      try
        ShowUpdateWindow;
        Win32Check(SetEvent(AEvent));
      finally
        CloseHandle(AEvent);
      end;
      if WaitForUpdate([AParent], 90000) <> WAIT_OBJECT_0 then
        raise EInvalidOpException.Create('旧进程未退出，已取消安装');
    finally
      CloseHandle(AParent);
    end;
    Install(APackage, AFolder);
  finally
    ALock.Free;
  end;
end;

begin
  try
    try
      Run;
    finally
      CloseUpdateWindow;
    end;
  except
    on E: Exception do
    begin
      Report(E.Message);
{$IFNDEF NETEL_UPDATE_TEST}
      MessageBox(0, PChar(E.Message), 'Netel 更新失败', MB_ICONERROR);
{$ENDIF}
      ExitCode := 1;
    end;
  end;
end.
