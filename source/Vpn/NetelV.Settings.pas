unit NetelV.Settings;

interface

uses
  System.SysUtils, NetelV.Protocol;

function DefaultNetelVConfigPath: string;
function ReadNetelVPort(const AConfigPath: string): string;
procedure SaveNetelVPort(const AConfigPath: string; APort: Word);
procedure GenerateNetelVKey(out AKey: TNetelVKey);
implementation

uses
  System.IniFiles, System.IOUtils, Winapi.Windows;

const
  DEFAULT_LISTEN_PORT = '42860';
  RNG_SYSTEM_PREFERRED = $00000002;

function BCryptGenRandom(AAlgorithm: THandle; ABuffer: PByte; ASize, AFlags: Cardinal): Longint;
  stdcall; external 'bcrypt.dll';

{作用：取得当前 Windows 用户的配置文件位置。
 使用位置：VCL 程序启动。实现方法：使用本地应用数据目录。
 写入时间：2026-12-11 02:52。}
function DefaultNetelVConfigPath: string;
var
  ALocalData: string;
begin
  ALocalData := GetEnvironmentVariable('LOCALAPPDATA');
  if ALocalData = '' then
    raise EInvalidOpException.Create('找不到当前用户的本地应用数据目录。');
  Result := TPath.Combine(TPath.Combine(ALocalData, 'NetelV'), 'NetelV.ini');
end;

{作用：读取输入框需要显示的监听端口。
 使用位置：窗体初始化。实现方法：读取用户 INI，首次使用显示默认值。
 写入时间：2026-12-11 02:52。}
function ReadNetelVPort(const AConfigPath: string): string;
var
  AIni: TIniFile;
begin
  AIni := TIniFile.Create(AConfigPath);
  try
    Result := AIni.ReadString('Udp', 'ListenPort', DEFAULT_LISTEN_PORT);
  finally
    AIni.Free;
  end;
end;

{作用：保存用户选择且已绑定的端口。
 使用位置：工作线程已成功启动监听后。实现方法：只写入对应 INI 键。
 写入时间：2026-12-11 02:52。}
procedure SaveNetelVPort(const AConfigPath: string; APort: Word);
var
  AIni: TIniFile;
begin
  ForceDirectories(ExtractFileDir(AConfigPath));
  AIni := TIniFile.Create(AConfigPath);
  try
    AIni.WriteInteger('Udp', 'ListenPort', APort);
  finally
    AIni.Free;
  end;
end;

{作用：为跨 Peer 隧道生成方向密钥。
 使用位置：Netel 发起隧道协商。实现方法：使用系统密码学随机源。
 写入时间：2026-12-11 02:52。}
procedure GenerateNetelVKey(out AKey: TNetelVKey);
var
  AStatus: Longint;
begin
  AStatus := BCryptGenRandom(0, @AKey[0], SizeOf(AKey), RNG_SYSTEM_PREFERRED);
  if AStatus < 0 then
    raise EInvalidOpException.CreateFmt('生成 VPN 隧道方向密钥失败（0x%.8x）。', [Cardinal(AStatus)]);
end;

end.
