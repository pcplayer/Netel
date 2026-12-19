unit P2P.SharedFilePath;

interface

uses
  System.SysUtils, Winapi.Windows;

type
  TSharedFilePath = class
  private
    FHandles: TArray<THandle>;
    procedure Hold(const APath: string; ADirectory: Boolean);
  public
    constructor Create(const AFolder: string; const AName: string = '');
    destructor Destroy; override;
    class function ValidName(const AName: string): Boolean; static;
  end;

implementation

{作用：验证收到的单层文件名。使用位置：共享文件查询与发送。
 实现方法：排除路径、数据流、设备名和 Win32 会归一化的名称。
 写入时间：2026-12-01 10:00。}
class function TSharedFilePath.ValidName(const AName: string): Boolean;
var
  AChar: Char;
  AStem: string;
  ADot: Integer;
begin
  Result := False;
  if (AName = '') or (Length(AName) > 255) or (AName <> Trim(AName)) or
    AName.EndsWith('.') then
    Exit;
  for AChar in AName do
    if (Ord(AChar) < 32) or CharInSet(AChar, ['\', '/', ':', '*', '?', '"', '<', '>', '|']) then
      Exit;
  ADot := Pos('.', AName);
  AStem := AName;
  if ADot > 0 then
    AStem := Copy(AName, 1, ADot - 1);
  AStem := UpperCase(Trim(AStem));
  if (AStem = 'CON') or (AStem = 'PRN') or (AStem = 'AUX') or (AStem = 'NUL') or
    (AStem = 'CONIN$') or (AStem = 'CONOUT$') then
    Exit;
  Result := not ((Length(AStem) = 4) and
    (AStem.StartsWith('COM') or AStem.StartsWith('LPT')) and
    CharInSet(AStem[4], ['0'..'9', #$B9, #$B2, #$B3]));
end;

{作用：锁定一个目录或文件路径。使用位置：共享文件路径检查。
 实现方法：不跟随重解析点并禁止在此句柄存续期间删除或移动。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilePath.Hold(const APath: string; ADirectory: Boolean);
var
  AHandle: THandle;
  AInfo: TByHandleFileInformation;
const
  OpenReparsePoint = $00200000;
begin
  AHandle := CreateFile(PChar(APath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING,
    FILE_FLAG_BACKUP_SEMANTICS or OpenReparsePoint, 0);
  if AHandle = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
  try
    if not GetFileInformationByHandle(AHandle, AInfo) then
      RaiseLastOSError;
    if ((AInfo.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0) or
      (((AInfo.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0) <> ADirectory) then
      raise EInOutError.Create('共享路径包含链接或文件类型不符');
    FHandles := FHandles + [AHandle];
  except
    CloseHandle(AHandle);
    raise;
  end;
end;

{作用：逐级固定源路径。使用位置：目录枚举和共享任务打开源文件前。
 实现方法：从本机盘符逐项打开路径并检查，最后打开指定直属文件。
 写入时间：2026-12-01 10:00。}
constructor TSharedFilePath.Create(const AFolder, AName: string);
var
  AFolderPath, APart, ACurrent: string;
begin
  inherited Create;
  AFolderPath := ExcludeTrailingPathDelimiter(AFolder);
  if (Length(AFolderPath) < 2) or
    not CharInSet(AFolderPath[1], ['A'..'Z', 'a'..'z']) or
    (AFolderPath[2] <> ':') or (Length(AFolder) < 3) or (AFolder[3] <> '\') then
    raise EArgumentException.Create('请选择本机盘符上的共享文件夹');
  ACurrent := Copy(AFolderPath, 1, 2) + '\';
  if not (GetDriveType(PChar(ACurrent)) in [DRIVE_FIXED, DRIVE_REMOVABLE, DRIVE_CDROM, DRIVE_RAMDISK]) then
    raise EArgumentException.Create('共享文件夹须位于本机磁盘');
  Hold(ACurrent, True);
  if Length(AFolderPath) > 3 then
    for APart in Copy(AFolderPath, 4, MaxInt).Split(['\']) do
    begin
      if not ValidName(APart) then
        raise EArgumentException.Create('共享目录名无效');
      ACurrent := IncludeTrailingPathDelimiter(ACurrent) + APart;
      Hold(ACurrent, True);
    end;
  if AName <> '' then
  begin
    if not ValidName(AName) then
      raise EArgumentException.Create('共享文件名无效');
    Hold(IncludeTrailingPathDelimiter(ACurrent) + AName, False);
  end;
end;

{作用：释放路径锁。使用位置：枚举或源文件打开完成。
 实现方法：按取得的相反顺序关闭句柄。写入时间：2026-12-01 10:00。}
destructor TSharedFilePath.Destroy;
var
  AIndex: Integer;
begin
  for AIndex := High(FHandles) downto 0 do
    CloseHandle(FHandles[AIndex]);
  inherited Destroy;
end;

end.
