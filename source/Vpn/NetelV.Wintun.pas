unit NetelV.Wintun;

interface

uses
  Winapi.Windows, System.SysUtils, NetelV.Protocol, NetelV.IpConfig, NetelV.Lan;

type
  TNetelVWintun = class
  private type
    TWintunCreate = function(AName, ATunnelType: PWideChar; ARequestedGuid: PGUID): Pointer; stdcall;
    TWintunClose = procedure(AAdapter: Pointer); stdcall;
    TWintunGetLuid = procedure(AAdapter: Pointer; out ALuid: UInt64); stdcall;
    TWintunStart = function(AAdapter: Pointer; ACapacity: Cardinal): Pointer; stdcall;
    TWintunReadEvent = function(ASession: Pointer): THandle; stdcall;
    TWintunEnd = procedure(ASession: Pointer); stdcall;
    TWintunReceive = function(ASession: Pointer; out ASize: Cardinal): PByte; stdcall;
    TWintunRelease = procedure(ASession: Pointer; APacket: PByte); stdcall;
    TWintunAllocate = function(ASession: Pointer; ASize: Cardinal): PByte; stdcall;
    TWintunSend = procedure(ASession: Pointer; APacket: PByte); stdcall;
  private
    FDll: HMODULE;
    FAdapter: Pointer;
    FSession: Pointer;
    FReadEvent: THandle;
    FIp: TNetelVIpConfig;
    FCloseAdapter: TWintunClose;
    FEndSession: TWintunEnd;
    FReceivePacket: TWintunReceive;
    FReleasePacket: TWintunRelease;
    FAllocatePacket: TWintunAllocate;
    FSendPacket: TWintunSend;
    function FindExport(const AName: AnsiString): Pointer;
  public
    constructor Create(const AConfig: TNetelVStart; const ALan: TNetelVLan);
    destructor Destroy; override;
    property ReadEvent: THandle read FReadEvent;
    procedure CheckLan;
    function Receive(out APacket: TBytes): Boolean;
    procedure Send(const APacket: TBytes);
  end;

implementation

const
  RingCapacity = 256 * 1024;
  LoadLibrarySearchDllLoadDir = $00000100;
  LoadLibrarySearchSystem32 = $00000800;

{作用：解析官方 Wintun DLL 的 API。
 使用位置：创建虚拟网卡前。实现方法：缺少预期入口时返回包含入口名的错误。
 写入时间：2026-12-11 01:52。}
function TNetelVWintun.FindExport(const AName: AnsiString): Pointer;
begin
  Result := GetProcAddress(FDll, PAnsiChar(AName));
  if Result = nil then
    RaiseLastOSError(GetLastError, string(AName));
end;

{作用：创建并配置一张临时 Wintun 网卡。
 使用位置：回环 Start 命令。实现方法：仅从 EXE 目录加载 DLL，逐步接管资源。
 写入时间：2026-12-11 01:52。}
constructor TNetelVWintun.Create(const AConfig: TNetelVStart; const ALan: TNetelVLan);
var
  ACreate: TWintunCreate;
  AGetLuid: TWintunGetLuid;
  AStart: TWintunStart;
  AReadEvent: TWintunReadEvent;
  ALuid: UInt64;
  AName, APath: string;
begin
  inherited Create;
  ALan.Validate(AConfig);
  TNetelVIpConfig.CheckAvailability(AConfig, ALan);
  APath := ExtractFilePath(GetModuleName(0)) + 'wintun.dll';
  FDll := LoadLibraryEx(PChar(APath), 0,
    LoadLibrarySearchDllLoadDir or LoadLibrarySearchSystem32);
  if FDll = 0 then
    RaiseLastOSError(GetLastError, 'Could not load ' + APath);
  ACreate := TWintunCreate(FindExport('WintunCreateAdapter'));
  FCloseAdapter := TWintunClose(FindExport('WintunCloseAdapter'));
  AGetLuid := TWintunGetLuid(FindExport('WintunGetAdapterLUID'));
  AStart := TWintunStart(FindExport('WintunStartSession'));
  FEndSession := TWintunEnd(FindExport('WintunEndSession'));
  FReceivePacket := TWintunReceive(FindExport('WintunReceivePacket'));
  FReleasePacket := TWintunRelease(FindExport('WintunReleaseReceivePacket'));
  FAllocatePacket := TWintunAllocate(FindExport('WintunAllocateSendPacket'));
  FSendPacket := TWintunSend(FindExport('WintunSendPacket'));

  AName := Format('NetelV-%d', [GetCurrentProcessId]);
  FAdapter := ACreate(PWideChar(AName), 'NetelV', nil);
  if not Assigned(FAdapter) then
    RaiseLastOSError(GetLastError, 'WintunCreateAdapter');
  AGetLuid(FAdapter, ALuid);
  FSession := AStart(FAdapter, RingCapacity);
  if not Assigned(FSession) then
    RaiseLastOSError(GetLastError, 'WintunStartSession');
  // 事件归驱动会话所有，随 WintunEndSession 释放。
  AReadEvent := TWintunReadEvent(FindExport('WintunGetReadWaitEvent'));
  FReadEvent := AReadEvent(FSession);
  if (FReadEvent = 0) or (FReadEvent = INVALID_HANDLE_VALUE) then
    RaiseLastOSError(GetLastError, 'WintunGetReadWaitEvent');
  FIp := TNetelVIpConfig.Create(ALuid, AConfig, ALan);
end;

{作用：释放 Wintun 会话和虚拟网卡。
 使用位置：退出及部分初始化失败。实现方法：先移除专属路由与地址，再结束会话。
 写入时间：2026-12-11 01:52。}
destructor TNetelVWintun.Destroy;
begin
  FIp.Free;
  if Assigned(FSession) then
    FEndSession(FSession);
  if Assigned(FAdapter) then
    FCloseAdapter(FAdapter);
  if FDll <> 0 then
    FreeLibrary(FDll);
  inherited Destroy;
end;

{作用：检查网卡网络。使用位置：监听线程巡检。实现方法：委托接口配置对象。
 写入时间：2026-12-11 12:17。}
procedure TNetelVWintun.CheckLan;
begin
  FIp.CheckLan;
end;

{作用：从驱动读取一个完整 IP 包。
 使用位置：出站循环。实现方法：复制允许大小的包并归还驱动借用的内存。
 写入时间：2026-12-11 01:52。}
function TNetelVWintun.Receive(out APacket: TBytes): Boolean;
var
  AData: PByte;
  ASize, ACode: Cardinal;
begin
  APacket := nil;
  AData := FReceivePacket(FSession, ASize);
  if not Assigned(AData) then
  begin
    ACode := GetLastError;
    if ACode = ERROR_NO_MORE_ITEMS then
      Exit(False);
    RaiseLastOSError(ACode, 'WintunReceivePacket');
  end;
  try
    if (ASize > 0) and (ASize <= NetelVTunnelMtu) then
    begin
      SetLength(APacket, ASize);
      Move(AData^, APacket[0], ASize);
    end;
  finally
    FReleasePacket(FSession, AData);
  end;
  Result := True;
end;

{作用：将一个完整 IP 包交给驱动。
 使用位置：入站循环通过鉴权和地址检查后。实现方法：队满时丢包，成功时由驱动接管缓冲区。
 写入时间：2026-12-11 01:52。}
procedure TNetelVWintun.Send(const APacket: TBytes);
var
  AData: PByte;
  ACode: Cardinal;
begin
  AData := FAllocatePacket(FSession, Length(APacket));
  if not Assigned(AData) then
  begin
    ACode := GetLastError;
    if ACode = ERROR_BUFFER_OVERFLOW then
      Exit;
    RaiseLastOSError(ACode, 'WintunAllocateSendPacket');
  end;
  Move(APacket[0], AData^, Length(APacket));
  FSendPacket(FSession, AData);
end;

end.
