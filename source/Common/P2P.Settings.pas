unit P2P.Settings;

interface

uses
  P2P.Config, P2P.Comm.Intf;

const
  DEFAULT_UDP_PORT = 49152;
  DEFAULT_NETELV_UDP_PORT = 42860;
  NETEL_VERSION_KEY = 'Version';
  ACTUAL_UDP_PORT_KEY = 'ActualUdpPort';
  DEFAULT_DESKTOP_H264_BITRATE_KBPS = 2000;
  MIN_DESKTOP_H264_BITRATE_KBPS = 250;
  MAX_DESKTOP_H264_BITRATE_KBPS = 20000;
  DESKTOP_H264_BITRATE_KEY = 'DesktopH264BitrateKbps';
  DESKTOP_H264_RATE_MODE_KEY = 'DesktopH264RateMode';
  DESKTOP_H264_QUALITY_KEY = 'DesktopH264Quality';
  DESKTOP_H264_RATE_CBR = 'CBR';
  DESKTOP_H264_RATE_QVBR = 'QVBR';
  DEFAULT_DESKTOP_H264_QUALITY = 70;

type
  TNetelVpnParameters = record
    Port: Integer;
    PeerId, LocalIp, PeerIp: string;
  end;

  TDesktopH264Parameters = record
    BitrateKbps, Quality: Integer;
    RateMode: string;
  end;

  TChatBubbleVariants = record
    Incoming, Outgoing: string;
  end;

  TAppSettings = class(TBaseConfig)
  private
    FConfigDirectory: string;
    FPeerListEnabled: Boolean;
    FRelayServerEnabled: Boolean;
    FRelaySource, FRelayPeer: string;
    FWanHeartbeatSeconds: Integer;
    FLanHeartbeatSeconds: Integer;
    FDiscoveryServerIP: string;
    FDiscoveryServerPort: Integer;
    FName: string;
    FSlogan: string;
    FPeerId: string;
    FIP: string;
    FPort, FRdpListenPort: Integer;
    FNetelVpn: TNetelVpnParameters;
    FDatabasePath: string;
    FFirebirdLibrary: string;
    FConnectionLogEnabled: Boolean;
    FStableAnomalyLog: Boolean;
    FStableDiagnostics: Boolean;
    FDesktopH264: TDesktopH264Parameters;
    FDesktopH264BitrateConfigured: Boolean;
    FChatBubbleVariants: TChatBubbleVariants;
    function GetLocal: TPeerEndpoint;
    function ResolvePath(const AValue: string): string;
    function GetResolvedDatabasePath: string;
    function GetResolvedFirebirdLibrary: string;
    procedure SetDesktopH264BitrateKbps(AValue: Integer);
    procedure SetDesktopH264RateMode(const AValue: string);
    procedure SetDesktopH264Quality(AValue: Integer);
  public
    constructor Create;
    procedure LoadFromFile(const AFileName: string; AWriteDefaults: Boolean = True);
    procedure Validate; override;
    class function SaveEditedValues(const APath, AOriginalText: string;
      const AChanges: TArray<string>; out ADesktop: TDesktopH264Parameters;
      out ADesktopChanges: Integer): string;
    property ResolvedDatabasePath: string read GetResolvedDatabasePath;
    property ResolvedFirebirdLibrary: string read GetResolvedFirebirdLibrary;
    property Local: TPeerEndpoint read GetLocal;
    property ChatBubbleVariants: TChatBubbleVariants read FChatBubbleVariants;
    property DesktopH264BitrateConfigured: Boolean read FDesktopH264BitrateConfigured;
    property DesktopH264: TDesktopH264Parameters read FDesktopH264;
    property NetelVpn: TNetelVpnParameters read FNetelVpn;
  published
    property RelayServerEnabled: Boolean read FRelayServerEnabled write FRelayServerEnabled;
    [ConfigProperty('显式中继路由的本机观察端点，格式为 IPv4:端口，须与 RelayPeer 一起填写或一起留空')]
    property RelaySource: string read FRelaySource write FRelaySource;
    [ConfigProperty('显式中继路由的对端观察端点，格式为 IPv4:端口，须与 RelaySource 一起填写或一起留空')]
    property RelayPeer: string read FRelayPeer write FRelayPeer;
    [ConfigProperty('是否启用 Peer 列表功能')]
    property WanHeartbeatSeconds: Integer read FWanHeartbeatSeconds write FWanHeartbeatSeconds;
    property LanHeartbeatSeconds: Integer read FLanHeartbeatSeconds write FLanHeartbeatSeconds;
    property PeerListEnabled: Boolean read FPeerListEnabled write FPeerListEnabled;
    [ConfigProperty('发现服务器的 IPv4 地址，留空表示未指定')]
    property DiscoveryServerIP: string read FDiscoveryServerIP write FDiscoveryServerIP;
    [ConfigProperty('发现服务器的 UDP 端口，范围 1 至 65535')]
    property DiscoveryServerPort: Integer read FDiscoveryServerPort write FDiscoveryServerPort;
    [ConfigProperty('本机显示名称，最多 120 个 UTF-8 字节')]
    property Name: string read FName write FName;
    [ConfigProperty('本机个性签名，可留空，最多 240 个 UTF-8 字节')]
    property Slogan: string read FSlogan write FSlogan;
    [ConfigProperty('本机 Peer GUID，留空时由应用取得或生成')]
    property PeerId: string read FPeerId write FPeerId;
    [ConfigProperty('本机 IPv4 地址，默认 127.0.0.1 用于本机通信')]
    property IP: string read FIP write FIP;
    [ConfigProperty('本机配置的 UDP 起始端口，范围 1 至 65535')]
    property Port: Integer read FPort write FPort;
    [ConfigProperty('发起 RDP 的本机 TCP 监听端口，0 自动分配，1 至 65535 指定端口，重启生效')]
    property RdpListenPort: Integer read FRdpListenPort write FRdpListenPort;
    [ConfigProperty('本机 NetelV 的 UDP 服务端口，重启生效')]
    property NetelVPort: Integer read FNetelVpn.Port write FNetelVpn.Port;
    [ConfigProperty('旧版兼容字段，已停用。请在 VPN 访问权限中授权')]
    property NetelVpnPeer: string read FNetelVpn.PeerId write FNetelVpn.PeerId;
    [ConfigProperty('本机 Wintun 的固定私有 IPv4 地址，重启生效')]
    property NetelVpnLocalIp: string read FNetelVpn.LocalIp write FNetelVpn.LocalIp;
    [ConfigProperty('对端 Wintun 的固定私有 IPv4 地址，重启生效')]
    property NetelVpnPeerIp: string read FNetelVpn.PeerIp write FNetelVpn.PeerIp;
    [ConfigProperty('Firebird 数据库路径，相对路径以配置文件目录为基准')]
    property DatabasePath: string read FDatabasePath write FDatabasePath;
    [ConfigProperty('Firebird 客户端库路径，留空时优先查找程序目录下的 Firebird-x64')]
    property FirebirdLibrary: string read FFirebirdLibrary write FFirebirdLibrary;
    [ConfigProperty('是否写入连接日志文件，默认 True，重启生效')]
    property ConnectionLogEnabled: Boolean read FConnectionLogEnabled write FConnectionLogEnabled;
    [ConfigProperty('是否启用 Stable 异常日志')]
    property StableAnomalyLog: Boolean read FStableAnomalyLog write FStableAnomalyLog;
    [ConfigProperty('是否启用 Stable 详细诊断')]
    property StableDiagnostics: Boolean read FStableDiagnostics write FStableDiagnostics;
    [ConfigProperty('收到的聊天气泡配色，默认 Primary')]
    property ChatIncomingBubbleVariant: string read FChatBubbleVariants.Incoming
      write FChatBubbleVariants.Incoming;
    [ConfigProperty('发出的聊天气泡配色，默认 Secondary')]
    property ChatOutgoingBubbleVariant: string read FChatBubbleVariants.Outgoing
      write FChatBubbleVariants.Outgoing;
    [ConfigProperty('屏幕分享 H.264 目标码率，单位 kb/s，范围 250 至 20000，保存后在下一次编码时生效')]
    property DesktopH264BitrateKbps: Integer read FDesktopH264.BitrateKbps
      write SetDesktopH264BitrateKbps;
    [ConfigProperty('H.264 码率控制模式：CBR（默认）或 QVBR（质量优先）。保存后在下一次编码时生效')]
    property DesktopH264RateMode: string read FDesktopH264.RateMode write SetDesktopH264RateMode;
    [ConfigProperty('H.264 QVBR 的目标质量，0 至 100，默认 70。保存后在下一次编码时生效')]
    property DesktopH264Quality: Integer read FDesktopH264.Quality write SetDesktopH264Quality;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Generics.Collections,
  Winapi.Windows, IdGlobal, P2P.Protocol;

{作用：初始化运行参数默认值。
 使用位置：应用加载文件前。
 实现方法：设置缺省显示名、IPv4、UDP 端口、数据库文件名和聊天配色。
 写入时间：2026-11-24 19:04。}
constructor TAppSettings.Create;
begin
  inherited Create;
  FNetelVpn.Port := DEFAULT_NETELV_UDP_PORT;
  FName := 'Delphi P2P';
  FIP := '127.0.0.1';
  FDatabasePath := 'Netel.fdb';
  FFirebirdLibrary := 'Firebird-x64/fbClient.dll';
  FPort := DEFAULT_UDP_PORT;
  FConnectionLogEnabled := True;
  FPeerListEnabled := False;
  FWanHeartbeatSeconds := 25;
  FLanHeartbeatSeconds := 300;
  FDiscoveryServerPort := DEFAULT_UDP_PORT;
  FChatBubbleVariants.Incoming := 'Primary';
  FChatBubbleVariants.Outgoing := 'Secondary';
  FDesktopH264.BitrateKbps := DEFAULT_DESKTOP_H264_BITRATE_KBPS;
  FDesktopH264.RateMode := DESKTOP_H264_RATE_CBR;
  FDesktopH264.Quality := DEFAULT_DESKTOP_H264_QUALITY;
end;

{作用：更新 H.264 目标码率。使用位置：读取配置和应用运行期编辑。
 实现方法：校验范围并登记已经提供了明确的参数值。写入时间：2026-12-10 13:27。}
procedure TAppSettings.SetDesktopH264BitrateKbps(AValue: Integer);
begin
  if (AValue < MIN_DESKTOP_H264_BITRATE_KBPS) or (AValue > MAX_DESKTOP_H264_BITRATE_KBPS) then
    raise EArgumentOutOfRangeException.Create('DesktopH264BitrateKbps 须在 250 至 20000 kb/s 之间');
  FDesktopH264.BitrateKbps := AValue;
  FDesktopH264BitrateConfigured := True;
end;

{作用：选择 H.264 的码率控制模式。使用位置：载入和保存程序参数。
 实现方法：规范化字符串后只接受程序支持的模式。写入时间：2026-12-10 13:40。}
procedure TAppSettings.SetDesktopH264RateMode(const AValue: string);
var
  AMode: string;
begin
  AMode := UpperCase(Trim(AValue));
  if (AMode <> DESKTOP_H264_RATE_CBR) and (AMode <> DESKTOP_H264_RATE_QVBR) then
    raise EArgumentException.Create('DesktopH264RateMode 须为 CBR 或 QVBR');
  FDesktopH264.RateMode := AMode;
end;

{作用：设置 QVBR 目标质量。使用位置：载入和保存程序参数。
 实现方法：校验 Windows 编码器的 0 至 100 取值范围。写入时间：2026-12-10 13:40。}
procedure TAppSettings.SetDesktopH264Quality(AValue: Integer);
begin
  if (AValue < 0) or (AValue > 100) then
    raise EArgumentOutOfRangeException.Create('DesktopH264Quality 须在 0 至 100 之间');
  FDesktopH264.Quality := AValue;
end;

{作用：取得本机 UDP 端点。
 使用位置：建立通讯栈时。
 实现方法：组合配置对象中的地址和端口。
 写入时间：2026-11-24 19:04。}
function TAppSettings.GetLocal: TPeerEndpoint;
begin
  Result.IP := FIP;
  Result.Port := FPort;
end;

{作用：检查业务参数。
 使用位置：正常应用启动加载之后。
 实现方法：验证名称和本机 IPv4 端点。
 写入时间：2026-11-24 19:04。}
procedure TAppSettings.Validate;
begin
  FName := Trim(FName);
  FSlogan := Trim(FSlogan);
  FIP := Trim(FIP);
  if (FWanHeartbeatSeconds < 1) or (FWanHeartbeatSeconds > 86400) or
    (FLanHeartbeatSeconds < 1) or (FLanHeartbeatSeconds > 86400) then
    raise EArgumentException.Create('Heartbeat seconds must be between 1 and 86400');
  FDiscoveryServerIP := Trim(FDiscoveryServerIP);
  if (FDiscoveryServerIP <> '') and ((FDiscoveryServerIP = '0.0.0.0') or
    (MakeCanonicalIPv4Address(FDiscoveryServerIP) <> FDiscoveryServerIP)) then
    raise EArgumentException.Create('Invalid DiscoveryServerIP');
  if (FDiscoveryServerPort < 1) or (FDiscoveryServerPort > High(Word)) then
    raise EArgumentException.Create('Invalid DiscoveryServerPort');
  if (FName = '') or (TEncoding.UTF8.GetByteCount(FName) > FRIEND_PROFILE_NAME_MAX_BYTES) then
    raise EArgumentException.Create('Name must be between 1 and 120 UTF-8 bytes');
  if FSlogan.Contains(#13) or FSlogan.Contains(#10) or
    (TEncoding.UTF8.GetByteCount(FSlogan) > FRIEND_PROFILE_SLOGAN_MAX_BYTES) then
    raise EArgumentException.Create('个性签名须为一行，最多 240 个 UTF-8 字节');
  if (FIP = '') or (FIP = '0.0.0.0') or
    (MakeCanonicalIPv4Address(FIP) <> FIP) then
    raise EArgumentException.Create('Invalid configuration IP');
  if (FPort < 1) or (FPort > High(Word)) then
    raise EArgumentException.Create('Invalid configuration Port');
  if (FRdpListenPort < 0) or (FRdpListenPort > High(Word)) then
    raise EArgumentOutOfRangeException.Create('RdpListenPort 须在 0 至 65535 之间');
  if (FNetelVpn.Port < 1) or (FNetelVpn.Port > High(Word)) then
    raise EArgumentOutOfRangeException.Create('NetelVPort 须在 1 至 65535 之间');
end;

{作用：装入并校验运行参数。
 使用位置：应用和诊断程序启动时。
 实现方法：由基类加载并校验，按需补全文件，随后记录路径解析基准。
 写入时间：2026-11-24 19:04。}
procedure TAppSettings.LoadFromFile(const AFileName: string; AWriteDefaults: Boolean);
begin
  FDesktopH264BitrateConfigured := False;
  inherited LoadFromFile(AFileName, AWriteDefaults);
  FConfigDirectory := ExtractFilePath(ExpandFileName(AFileName));
end;

{作用：保存参数页编辑并返回已校验的热更新值。使用位置：通讯线程。
 实现方法：合并更改，保留未知键和注释，核对保存基线后用临时文件替换。
 写入时间：2026-12-10 13:27。}
class function TAppSettings.SaveEditedValues(const APath, AOriginalText: string;
  const AChanges: TArray<string>; out ADesktop: TDesktopH264Parameters;
  out ADesktopChanges: Integer): string;
var
  ALines: TStringList;
  APositions: TDictionary<string, Integer>;
  ASettings: TAppSettings;
  AIndex, ASeparator, ALineIndex: Integer;
  ALine, AKey, AValue, AChange, ATemporary: string;
  AId: TGUID;
begin
  ADesktop := Default(TDesktopH264Parameters);
  ADesktopChanges := 0;
  ATemporary := '';
  ALines := TStringList.Create;
  APositions := TDictionary<string, Integer>.Create;
  ASettings := TAppSettings.Create;
  try
    ALines.Text := AOriginalText;
    for AIndex := 0 to ALines.Count - 1 do
    begin
      ALine := TrimLeft(ALines[AIndex]);
      if (ALine = '') or CharInSet(ALine[1], ['#', ';']) then
        Continue;
      ASeparator := Pos('=', ALine);
      if ASeparator > 1 then
        APositions.AddOrSetValue(UpperCase(Trim(Copy(ALine, 1, ASeparator - 1))), AIndex);
    end;
    for AChange in AChanges do
    begin
      ASeparator := Pos('=', AChange);
      if ASeparator <= 1 then
        raise EConvertError.Create('程序参数须使用 Key=Value');
      AKey := Trim(Copy(AChange, 1, ASeparator - 1));
      AValue := Copy(AChange, ASeparator + 1, MaxInt);
      if (Pos(#13, AValue) <> 0) or (Pos(#10, AValue) <> 0) then
        raise EConvertError.CreateFmt('%s 的值不能跨行', [AKey]);
      if APositions.TryGetValue(UpperCase(AKey), ALineIndex) then
      begin
        ALine := ALines[ALineIndex];
        ALines[ALineIndex] := Copy(ALine, 1, Pos('=', ALine)) + AValue;
      end
      else
        ALines.Add(AKey + '=' + AValue);
      if SameText(AKey, DESKTOP_H264_BITRATE_KEY) or SameText(AKey, DESKTOP_H264_RATE_MODE_KEY) or
        SameText(AKey, DESKTOP_H264_QUALITY_KEY) then
        Inc(ADesktopChanges);
    end;
    CreateGUID(AId);
    ATemporary := APath + '.' + GUIDToString(AId) + '.tmp';
    ALines.SaveToFile(ATemporary, TEncoding.UTF8);
    ASettings.LoadFromFile(ATemporary, False);
    if TFile.ReadAllText(APath, TEncoding.UTF8) <> AOriginalText then
      raise EInvalidOpException.Create('配置已在外部修改，请从「程序参数」重新加载后再保存');
    if not MoveFileEx(PChar(ATemporary), PChar(APath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
    ATemporary := '';
    ADesktop := ASettings.DesktopH264;
    Result := ALines.Text;
  finally
    if ATemporary <> '' then
      Winapi.Windows.DeleteFile(PChar(ATemporary));
    ASettings.Free;
    APositions.Free;
    ALines.Free;
  end;
end;

{作用：解析配置中的路径。
 使用位置：应用打开数据库或客户端库时。
 实现方法：以配置文件目录为基准求绝对路径。
 写入时间：2026-11-24 19:04。}
function TAppSettings.ResolvePath(const AValue: string): string;
begin
  if TPath.IsPathRooted(AValue) then
    Result := TPath.GetFullPath(AValue)
  else
    Result := TPath.GetFullPath(TPath.Combine(FConfigDirectory, AValue));
end;

{作用：取得数据库绝对路径。
 使用位置：数据库打开前。
 实现方法：解析配置属性中的路径。
 写入时间：2026-11-24 19:04。}
function TAppSettings.GetResolvedDatabasePath: string;
begin
  Result := ResolvePath(FDatabasePath);
end;

{作用：取得 Firebird 客户端库路径。
 使用位置：数据库打开前。
 实现方法：优先用显式配置。留空时检查 EXE 旁的嵌入式运行目录，再由驱动查找。
 写入时间：2026-11-24 19:04。}
function TAppSettings.GetResolvedFirebirdLibrary: string;
var
  ABundledLibrary: string;
begin
  Result := Trim(FFirebirdLibrary);
  if Result <> '' then
  begin
    Result := ResolvePath(Result);
    Exit;
  end;
  ABundledLibrary := TPath.Combine(ExtractFilePath(ParamStr(0)),
    'Firebird-x64\fbclient.dll');
  if TFile.Exists(ABundledLibrary) then
    Result := ABundledLibrary;
end;

end.
