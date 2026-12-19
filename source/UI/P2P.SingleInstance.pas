unit P2P.SingleInstance;

interface

uses
  Winapi.Windows, Winapi.Messages, Vcl.Forms;

type
  TP2PSingleInstance = class
  private
    FMutex, FIdentityMutex: THandle;
    FWindow, FIdentityWindow: HWND;
    FWindowName, FIdentityName: string;
    FActivationMessage: UINT;
    FMainForm: TForm;
    FIsPrimary: Boolean;
    function AcquireInstance(const AName: string; AActivate: Boolean; out AMutex: THandle): Boolean;
    function HasActivePathAlias(const APath: string; AActivate: Boolean): Boolean;
    function TryActivatePrimary(const AName: string): Boolean;
    procedure DispatchActivation(AWindow: HWND; var AMessage: TMessage);
    procedure WindowProc(var AMessage: TMessage);
    procedure IdentityWindowProc(var AMessage: TMessage);
    procedure RestoreMainForm;
  public
    constructor Create(const ADatabasePath: string; AActivate: Boolean);
    destructor Destroy; override;
    procedure AttachMainForm(AMainForm: TForm);
    procedure DetachMainForm;
    property IsPrimary: Boolean read FIsPrimary;
  end;

implementation

uses
  System.Classes, System.SysUtils, System.Hash;

const
  INSTANCE_PREFIX = 'DelphiP2P.Database.';
  ACTIVATE_MESSAGE_NAME = 'DelphiP2P.ActivateMainForm';
  HANDOFF_TIMEOUT_MS = 2000;
  HANDOFF_POLL_MS = 40;

type
  TDatabaseFileId = record
    VolumeSerial: UInt64;
    Identifier: array[0..15] of Byte;
  end;

const
  FILE_ID_INFO_CLASS = 18;

function GetFileInformationByHandleEx(AHandle: THandle; AClass: Integer;
  AInfo: Pointer; ASize: DWORD): BOOL; stdcall; external 'kernel32.dll';

function FindFirstFileNameW(APath: PWideChar; AFlags: DWORD; var ASize: DWORD;
  AName: PWideChar): THandle; stdcall; external 'kernel32.dll';
function FindNextFileNameW(AFind: THandle; var ASize: DWORD;
  AName: PWideChar): BOOL; stdcall; external 'kernel32.dll';

{作用：读取文件或目录的实际 Windows 路径。使用位置：计算数据库的单实例键。
 实现方法：从只读元数据句柄查询最终名称，保留本地与 UNC 的普通路径表示。
 写入时间：2026-12-20 02:10。}
function FinalDatabasePath(AHandle: THandle): string;
const
  EXTENDED_PREFIX = '\\?\';
  EXTENDED_UNC_PREFIX = '\\?\UNC\';
var
  ASize, ALength: DWORD;
begin
  Result := '';
  ASize := GetFinalPathNameByHandle(AHandle, nil, 0, FILE_NAME_NORMALIZED);
  if ASize = 0 then
    Exit;
  SetLength(Result, ASize);
  ALength := GetFinalPathNameByHandle(AHandle, PChar(Result), ASize, FILE_NAME_NORMALIZED);
  if (ALength = 0) or (ALength >= ASize) then
    Exit('');
  SetLength(Result, ALength);
  if Result.StartsWith(EXTENDED_UNC_PREFIX) then
    Result := '\\' + Result.Substring(Length(EXTENDED_UNC_PREFIX))
  else if Result.StartsWith(EXTENDED_PREFIX) and (Length(Result) > 5) and
    (Result[6] = ':') then
    Result := Result.Substring(Length(EXTENDED_PREFIX));
end;

{作用：读取已存在数据库文件的标识。使用位置：识别指向同一文件的不同名称。
 实现方法：优先使用 128 位文件 ID，新接口不可用时查询旧文件索引。
 写入时间：2026-12-20 02:10。}
function DatabaseFileId(AHandle: THandle): string;
var
  AId: TDatabaseFileId;
  AInfo: TByHandleFileInformation;
  AByte: Byte;
begin
  Result := '';
  if GetFileInformationByHandleEx(AHandle, FILE_ID_INFO_CLASS, @AId, SizeOf(AId)) then
  begin
    Result := 'file-id:' + IntToHex(AId.VolumeSerial, 16) + ':';
    for AByte in AId.Identifier do
      Result := Result + IntToHex(AByte, 2);
  end
  else if GetFileInformationByHandle(AHandle, AInfo) and
    ((AInfo.nFileIndexHigh <> 0) or (AInfo.nFileIndexLow <> 0)) then
    Result := 'file-index:' + IntToHex(AInfo.dwVolumeSerialNumber, 8) + ':' +
      IntToHex(AInfo.nFileIndexHigh, 8) + IntToHex(AInfo.nFileIndexLow, 8);
end;

{作用：解析数据库的路径键和物理文件键。使用位置：取得单实例互斥体前。
 实现方法：打开文件或逐层回退到现存父目录，保留未创建的路径段。
 写入时间：2026-12-20 02:10。}
procedure ResolveDatabaseKeys(const ADatabasePath: string; out APath, AFileId: string;
  out AHasHardLinks: Boolean);
var
  AHandle: THandle;
  AInfo: TByHandleFileInformation;
  AProbe, AParent, ASuffix, AResolved: string;
begin
  APath := ExpandFileName(ADatabasePath);
  AFileId := '';
  AHasHardLinks := False;
  AProbe := APath;
  ASuffix := '';
  while AProbe <> '' do
  begin
    AHandle := CreateFile(PChar(AProbe), 0, FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
    if AHandle <> INVALID_HANDLE_VALUE then
    begin
      try
        AResolved := FinalDatabasePath(AHandle);
        if ASuffix = '' then
        begin
          AFileId := DatabaseFileId(AHandle);
          AHasHardLinks := GetFileInformationByHandle(AHandle, AInfo) and
            (AInfo.nNumberOfLinks > 1);
        end;
        if AResolved <> '' then
        begin
          if ASuffix <> '' then
            AResolved := IncludeTrailingPathDelimiter(AResolved) + ASuffix;
          APath := AResolved;
          Exit;
        end;
      finally
        CloseHandle(AHandle);
      end;
    end;
    AParent := ExtractFileDir(AProbe);
    if (AParent = '') or SameText(AParent, AProbe) then
      Break;
    if ASuffix = '' then
      ASuffix := ExtractFileName(AProbe)
    else
      ASuffix := IncludeTrailingPathDelimiter(ExtractFileName(AProbe)) + ASuffix;
    AProbe := AParent;
  end;
end;

{作用：决定由哪个进程打开数据库。使用位置：桌面入口启动前。
 实现方法：持有最终路径键，已有数据库再持有物理文件键。
 写入时间：2026-12-01 17:40。}
constructor TP2PSingleInstance.Create(const ADatabasePath: string; AActivate: Boolean);
var
  APath, AFileId: string;
  AHasHardLinks: Boolean;
begin
  inherited Create;
  ResolveDatabaseKeys(ADatabasePath, APath, AFileId, AHasHardLinks);
  FWindowName := INSTANCE_PREFIX + THashSHA2.GetHashString(APath.ToUpperInvariant);
  if AFileId <> '' then
    FIdentityName := INSTANCE_PREFIX + THashSHA2.GetHashString(AFileId);
  FActivationMessage := RegisterWindowMessage(PChar(ACTIVATE_MESSAGE_NAME));
  if FActivationMessage = 0 then
    RaiseLastOSError;
  if (FIdentityName <> '') and not AcquireInstance(FIdentityName, AActivate, FIdentityMutex) then
    Exit;
  if not AcquireInstance(FWindowName, AActivate, FMutex) then
    Exit;
  FIsPrimary := not AHasHardLinks or not HasActivePathAlias(APath, AActivate);
end;

{作用：取得单个数据库互斥体。使用位置：解析路径和物理文件键后。
 实现方法：只保存已持有的句柄，重复打开时通知对应的消息窗口。
 写入时间：2026-12-20 02:10。}
function TP2PSingleInstance.AcquireInstance(const AName: string; AActivate: Boolean;
  out AMutex: THandle): Boolean;
var
  ACandidate: THandle;
  AError, AWait: DWORD;
  ADeadline: UInt64;
begin
  AMutex := 0;
  ACandidate := CreateMutex(nil, True, PChar('Local\' + AName));
  AError := GetLastError;
  if ACandidate = 0 then
    RaiseLastOSError(AError);
  try
    if AError = ERROR_ALREADY_EXISTS then
    begin
      ADeadline := GetTickCount64 + HANDOFF_TIMEOUT_MS;
      repeat
        AWait := WaitForSingleObject(ACandidate, 0);
        if (AWait = WAIT_OBJECT_0) or (AWait = WAIT_ABANDONED) then
          Break;
        if AWait = WAIT_FAILED then
          RaiseLastOSError;
        if not AActivate or TryActivatePrimary(AName) or (GetTickCount64 >= ADeadline) then
          Exit(False);
        Sleep(HANDOFF_POLL_MS);
      until False;
    end;
    AMutex := ACandidate;
    ACandidate := 0;
    Result := True;
  finally
    if ACandidate <> 0 then
      CloseHandle(ACandidate);
  end;
end;

{作用：识别以其他硬链接路径启动的旧实例。使用位置：已创建且有多个本地链接的数据库。
 实现方法：在持有文件标识互斥体时，查询其他链接的原路径锁，以处理首次建库时只持有路径锁的实例。
 写入时间：2026-12-20 02:10。}
function TP2PSingleInstance.HasActivePathAlias(const APath: string; AActivate: Boolean): Boolean;
const
  LINK_BUFFER_CHARS = 32768;
var
  AHandle, AAliasMutex: THandle;
  ASize: DWORD;
  ADrive, ALink, AAlias, AName: string;
begin
  Result := False;
  ADrive := ExtractFileDrive(APath);
  if (Length(ADrive) <> 2) or (ADrive[2] <> ':') then
    Exit;
  SetLength(ALink, LINK_BUFFER_CHARS);
  ASize := Length(ALink);
  AHandle := FindFirstFileNameW(PChar(APath), 0, ASize, PChar(ALink));
  if AHandle = INVALID_HANDLE_VALUE then
    Exit;
  try
    repeat
      AAlias := ADrive + string(PChar(ALink));
      if not SameText(AAlias, APath) then
      begin
        AName := INSTANCE_PREFIX + THashSHA2.GetHashString(AAlias.ToUpperInvariant);
        if not AcquireInstance(AName, AActivate, AAliasMutex) then
          Exit(True);
        ReleaseMutex(AAliasMutex);
        CloseHandle(AAliasMutex);
      end;
      ASize := Length(ALink);
    until not FindNextFileNameW(AHandle, ASize, PChar(ALink));
  finally
    Winapi.Windows.FindClose(AHandle);
  end;
end;

{作用：查找并通知使用同一数据库的进程。使用位置：重复启动路径。
 实现方法：给窗口所在进程前台激活权限，然后发布异步唤回消息。
 写入时间：2026-12-01 17:40。}
function TP2PSingleInstance.TryActivatePrimary(const AName: string): Boolean;
var
  AWindow: HWND;
  AProcessId: DWORD;
begin
  Result := False;
  AWindow := FindWindow(nil, PChar(AName));
  if AWindow = 0 then
    Exit;
  AProcessId := 0;
  if GetWindowThreadProcessId(AWindow, @AProcessId) = 0 then
    Exit;
  AllowSetForegroundWindow(AProcessId);
  Result := PostMessage(AWindow, FActivationMessage, 0, 0);
end;

{作用：发布唤回入口。使用位置：主窗体创建后、通讯启动前。
 实现方法：创建独立的隐藏消息窗口，生命周期由 VCL 主线程管理。
 写入时间：2026-12-01 17:40。}
procedure TP2PSingleInstance.AttachMainForm(AMainForm: TForm);
begin
  FMainForm := AMainForm;
  FWindow := AllocateHWnd(WindowProc);
  if FWindow = 0 then
    RaiseLastOSError;
  if not SetWindowText(FWindow, PChar(FWindowName)) then
    RaiseLastOSError;
  if FIdentityMutex <> 0 then
  begin
    FIdentityWindow := AllocateHWnd(IdentityWindowProc);
    if (FIdentityWindow = 0) or not SetWindowText(FIdentityWindow, PChar(FIdentityName)) then
      RaiseLastOSError;
  end;
end;

{作用：停止接收唤回请求。使用位置：主窗体释放前。
 实现方法：先移除消息窗口和窗体引用，再由桌面入口关闭通讯和数据库。
 写入时间：2026-12-01 17:40。}
procedure TP2PSingleInstance.DetachMainForm;
begin
  if FIdentityWindow <> 0 then
  begin
    DeallocateHWnd(FIdentityWindow);
    FIdentityWindow := 0;
  end;
  if FWindow <> 0 then
  begin
    DeallocateHWnd(FWindow);
    FWindow := 0;
  end;
  FMainForm := nil;
end;

{作用：执行唤回消息。使用位置：主实例的 VCL 消息循环。
 实现方法：只处理应用注册的消息，其他消息使用系统默认过程。
 写入时间：2026-12-01 17:40。}
procedure TP2PSingleInstance.WindowProc(var AMessage: TMessage);
begin
  DispatchActivation(FWindow, AMessage);
end;

{作用：接收按物理文件标识发来的唤回。使用位置：文件标识的隐藏消息窗口。
 实现方法：沿用路径窗口的同一唤回处理。写入时间：2026-12-20 02:10。}
procedure TP2PSingleInstance.IdentityWindowProc(var AMessage: TMessage);
begin
  DispatchActivation(FIdentityWindow, AMessage);
end;

{作用：处理数据库单实例唤回。使用位置：两个隐藏消息窗口。
 实现方法：只消费已注册的唤回消息，其他消息交给对应窗口默认过程。
 写入时间：2026-12-20 02:10。}
procedure TP2PSingleInstance.DispatchActivation(AWindow: HWND; var AMessage: TMessage);
begin
  if (AMessage.Msg = FActivationMessage) and Assigned(FMainForm) then
  begin
    RestoreMainForm;
    AMessage.Result := 0;
  end
  else
    AMessage.Result := DefWindowProc(AWindow, AMessage.Msg, AMessage.WParam, AMessage.LParam);
end;

{作用：恢复并激活原主窗口。使用位置：收到第二个进程的唤回请求。
 实现方法：恢复最小化状态，尝试切到前台，受系统限制时闪烁任务栏。
 写入时间：2026-12-01 17:40。}
procedure TP2PSingleInstance.RestoreMainForm;
begin
  Application.Restore;
  if not FMainForm.Visible then
    FMainForm.Show;
  if IsIconic(FMainForm.Handle) then
    ShowWindow(FMainForm.Handle, SW_RESTORE);
  if not SetForegroundWindow(FMainForm.Handle) then
    FlashWindow(FMainForm.Handle, True);
end;

{作用：释放实例保护。使用位置：主窗体及通讯 Worker 退出后。
 实现方法：撤销窗口登记并释放本进程持有的互斥体。
 写入时间：2026-12-01 17:40。}
destructor TP2PSingleInstance.Destroy;
begin
  DetachMainForm;
  if FIdentityMutex <> 0 then
  begin
    ReleaseMutex(FIdentityMutex);
    CloseHandle(FIdentityMutex);
  end;
  if FMutex <> 0 then
  begin
    ReleaseMutex(FMutex);
    CloseHandle(FMutex);
  end;
  inherited Destroy;
end;

end.
