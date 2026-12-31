unit P2P.Settings;

interface

uses
  System.SyncObjs, P2P.Config, P2P.Comm.Intf, P2P.Peer.Intf;

const
  DEFAULT_UDP_PORT = 49152;
  DEFAULT_NETELV_UDP_PORT = 42860;
  NETEL_VERSION_KEY = 'Version';
  ACTUAL_UDP_PORT_KEY = 'ActualUdpPort';
  PROFILE_IN_CONFIG_MARKER = 'ProfileInConfig=True';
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

  TSettingsSnapshot = record
  private
    FFileText: string;
    FHasBaseline: Boolean;
  public
    Values: TArray<string>;
    function SameBaseline(const AOther: TSettingsSnapshot): Boolean;
    property HasBaseline: Boolean read FHasBaseline;
  end;

  TSettingsEditor = class;

  TAppSettings = class(TBaseConfig)
  private type
    TTextSetting = (
      stRelaySource, stRelayPeer, stUpdatePeerId, stDiscoveryServerIP, stName, stSlogan, stPeerId, stIP,
      stNetelVpnPeer, stNetelVpnLocalIp, stNetelVpnPeerIp, stDatabasePath, stFirebirdLibrary,
      stChatIncomingBubbleVariant, stChatOutgoingBubbleVariant, stDesktopH264RateMode);
    TNumberSetting = (
      siWanHeartbeatSeconds, siLanHeartbeatSeconds, siDiscoveryServerPort, siDiscoveryServerPortCount, siPort,
      siRdpListenPort, siNetelVPort, siDesktopH264BitrateKbps, siDesktopH264Quality);
    TFlagSetting = (
      sbRelayServerEnabled, sbPeerListEnabled, sbConnectionLogEnabled, sbStableAnomalyLog,
      sbStableDiagnostics);
    TValues = record
      Text: array[TTextSetting] of string;
      Number: array[TNumberSetting] of Integer;
      Flag: array[TFlagSetting] of Boolean;
      DesktopH264BitrateConfigured, ProfileInConfig: Boolean;
    end;
  private
    FValues: TValues;
    FProfilePeer: IPeer;
    FFileName, FLegacyFileName: string;
    FDataLock: TCriticalSection;
    // 写入和加载串行。普通读属性只取得 FDataLock。
    FWriteLock: TCriticalSection;
    function ReadValue<T>(var AValue: T): T;
    procedure WriteValue<T>(var ATarget: T; const AValue: T);
    function CreateSnapshot: TAppSettings;
    procedure LoadSnapshot(const AFileName: string; AWriteDefaults: Boolean);
    procedure WriteSnapshot(const AFileName: string; AComplete: Boolean);
    procedure WriteConfigFile(const AFileName: string; AComplete: Boolean);
    function CommitEdits(const AOriginalText: string; const AChanges: TArray<string>): string;
    class procedure ValidateValues(var AValues: TValues); static;
    function CurrentValues: TValues;
    procedure PublishValues(const AValues: TValues);
    procedure SetProfile(const AValue: TPeerProfile);
    function GetText(AIndex: Integer): string;
    procedure SetText(AIndex: Integer; const AValue: string);
    function GetNumber(AIndex: Integer): Integer;
    procedure SetNumber(AIndex, AValue: Integer);
    function GetFlag(AIndex: Integer): Boolean;
    procedure SetFlag(AIndex: Integer; AValue: Boolean);
    function GetChatBubbleVariants: TChatBubbleVariants;
    function GetDesktopH264BitrateConfigured: Boolean;
    function GetDesktopH264: TDesktopH264Parameters;
    function GetNetelVpn: TNetelVpnParameters;
    function GetProfile: TPeerProfile;
    function GetProfileInConfig: Boolean;
    function GetFileName: string;
    function GetLocal: TPeerEndpoint;
    class function ResolvePath(const AFileName, AValue: string): string; static;
    function GetResolvedDatabasePath: string;
    function GetResolvedFirebirdLibrary: string;
    procedure SetDesktopH264BitrateKbps(AValue: Integer);
    procedure SetDesktopH264RateMode(const AValue: string);
    procedure SetDesktopH264Quality(AValue: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFromFile(const AFileName: string; AWriteDefaults: Boolean = True); override;
    procedure CompleteFile(const AFileName: string); override;
    procedure SaveToFile(const AFileName: string); override;
    procedure PrepareNetelConfig(const APath: string);
    procedure MigrateLegacyConfig;
    procedure AttachProfilePeer(const APeer: IPeer);
    function CreateEditor: TSettingsEditor;
    function EditSnapshot: TSettingsSnapshot;
    function SaveEdits(const AOriginal: TSettingsSnapshot; const AChanges: TArray<string>): TSettingsSnapshot;
    procedure SaveCurrentValues(const AChanges: TArray<string>);
    property FileName: string read GetFileName;
    property Profile: TPeerProfile read GetProfile write SetProfile;
    property ProfileInConfig: Boolean read GetProfileInConfig;
    procedure Validate; override;
    function ParameterValues: TArray<string>; override;
    property ResolvedDatabasePath: string read GetResolvedDatabasePath;
    property ResolvedFirebirdLibrary: string read GetResolvedFirebirdLibrary;
    property Local: TPeerEndpoint read GetLocal;
    property ChatBubbleVariants: TChatBubbleVariants read GetChatBubbleVariants;
    property DesktopH264BitrateConfigured: Boolean read GetDesktopH264BitrateConfigured;
    property DesktopH264: TDesktopH264Parameters read GetDesktopH264;
    property NetelVpn: TNetelVpnParameters read GetNetelVpn;
  published
    property RelayServerEnabled: Boolean index Ord(sbRelayServerEnabled)
      read GetFlag write SetFlag;
    [ConfigProperty('显式中继路由的本机观察端点，格式为 IPv4:端口，须与 RelayPeer 一起填写或一起留空')]
    property RelaySource: string index Ord(stRelaySource)
      read GetText write SetText;
    [ConfigProperty('显式中继路由的对端观察端点，格式为 IPv4:端口，须与 RelaySource 一起填写或一起留空')]
    property RelayPeer: string index Ord(stRelayPeer)
      read GetText write SetText;
    [ConfigProperty('升级首选好友 PeerId，留空时查询所有已认证在线好友')]
    property UpdatePeerId: string index Ord(stUpdatePeerId)
      read GetText write SetText;
    [ConfigProperty('是否启用 Peer 列表功能')]
    property WanHeartbeatSeconds: Integer index Ord(siWanHeartbeatSeconds)
      read GetNumber write SetNumber;
    property LanHeartbeatSeconds: Integer index Ord(siLanHeartbeatSeconds)
      read GetNumber write SetNumber;
    property PeerListEnabled: Boolean index Ord(sbPeerListEnabled)
      read GetFlag write SetFlag;
    [ConfigProperty('发现服务器的 IPv4 地址，留空表示未指定')]
    property DiscoveryServerIP: string index Ord(stDiscoveryServerIP)
      read GetText write SetText;
    [ConfigProperty('发现服务器的 UDP 端口，范围 1 至 65535')]
    property DiscoveryServerPort: Integer index Ord(siDiscoveryServerPort)
      read GetNumber write SetNumber;
    [ConfigProperty('发现服务器的 UDP 端口探测数量，含起点，范围 1 至 65535，最高端口 65535')]
    property DiscoveryServerPortCount: Integer index Ord(siDiscoveryServerPortCount)
      read GetNumber write SetNumber;
    [ConfigProperty('本机显示名称，最多 120 个 UTF-8 字节')]
    property Name: string index Ord(stName)
      read GetText write SetText;
    [ConfigProperty('本机个性签名，可留空，最多 240 个 UTF-8 字节')]
    property Slogan: string index Ord(stSlogan)
      read GetText write SetText;
    [ConfigProperty('本机 Peer GUID，留空时由应用取得或生成')]
    property PeerId: string index Ord(stPeerId)
      read GetText write SetText;
    [ConfigProperty('本机 IPv4 地址，默认 127.0.0.1 用于本机通信')]
    property IP: string index Ord(stIP)
      read GetText write SetText;
    [ConfigProperty('本机配置的 UDP 起始端口，范围 1 至 65535')]
    property Port: Integer index Ord(siPort)
      read GetNumber write SetNumber;
    [ConfigProperty('发起 RDP 的本机 TCP 监听端口，0 自动分配，1 至 65535 指定端口，下一次建立 RDP 本地监听时使用')]
    property RdpListenPort: Integer index Ord(siRdpListenPort)
      read GetNumber write SetNumber;
    [ConfigProperty('本机 NetelV 的 UDP 服务端口，下一次建立 VPN 时使用')]
    property NetelVPort: Integer index Ord(siNetelVPort)
      read GetNumber write SetNumber;
    [ConfigProperty('旧版兼容字段，已停用。请在 VPN 访问权限中授权')]
    property NetelVpnPeer: string index Ord(stNetelVpnPeer)
      read GetText write SetText;
    [ConfigProperty('本机 Wintun 的固定私有 IPv4 地址，下一次建立 VPN 时使用')]
    property NetelVpnLocalIp: string index Ord(stNetelVpnLocalIp)
      read GetText write SetText;
    [ConfigProperty('对端 Wintun 的固定私有 IPv4 地址，下一次建立 VPN 时使用')]
    property NetelVpnPeerIp: string index Ord(stNetelVpnPeerIp)
      read GetText write SetText;
    [ConfigProperty('Firebird 数据库路径，相对路径以配置文件目录为基准')]
    property DatabasePath: string index Ord(stDatabasePath)
      read GetText write SetText;
    [ConfigProperty('Firebird 客户端库路径，留空时优先查找程序目录下的 Firebird-x64')]
    property FirebirdLibrary: string index Ord(stFirebirdLibrary)
      read GetText write SetText;
    [ConfigProperty('是否写入连接日志文件，默认 True，重启生效')]
    property ConnectionLogEnabled: Boolean index Ord(sbConnectionLogEnabled)
      read GetFlag write SetFlag;
    [ConfigProperty('是否启用 Stable 异常日志')]
    property StableAnomalyLog: Boolean index Ord(sbStableAnomalyLog)
      read GetFlag write SetFlag;
    [ConfigProperty('是否启用 Stable 详细诊断')]
    property StableDiagnostics: Boolean index Ord(sbStableDiagnostics)
      read GetFlag write SetFlag;
    [ConfigProperty('收到的聊天气泡配色，默认 Primary')]
    property ChatIncomingBubbleVariant: string index Ord(stChatIncomingBubbleVariant)
      read GetText write SetText;
    [ConfigProperty('发出的聊天气泡配色，默认 Secondary')]
    property ChatOutgoingBubbleVariant: string index Ord(stChatOutgoingBubbleVariant)
      read GetText write SetText;
    [ConfigProperty('屏幕分享 H.264 目标码率，单位 kb/s，范围 250 至 20000，保存后在下一次编码时生效')]
    property DesktopH264BitrateKbps: Integer index Ord(siDesktopH264BitrateKbps)
      read GetNumber write SetNumber;
    [ConfigProperty('H.264 码率控制模式：CBR（默认）或 QVBR（质量优先）。保存后在下一次编码时生效')]
    property DesktopH264RateMode: string index Ord(stDesktopH264RateMode)
      read GetText write SetText;
    [ConfigProperty('H.264 QVBR 的目标质量，0 至 100，默认 70。保存后在下一次编码时生效')]
    property DesktopH264Quality: Integer index Ord(siDesktopH264Quality)
      read GetNumber write SetNumber;
  end;

  // 每个设置页持有一个编辑对象，在界面线程使用。
  TSettingsEditor = class
  private
    FSettings: TAppSettings;
    FParameterBase: TSettingsSnapshot;
    FProfileBase: TPeerProfile;
    FProfileLoaded: Boolean;
    constructor Create(ASettings: TAppSettings);
  public
    function ReadParameters: TArray<string>;
    function SaveParameters(const AValues: TArray<string>): TArray<string>;
    function MergeParameters(const AOriginal, ASaved: TSettingsSnapshot;
      const ADraft: TArray<string>): TArray<string>;
    function RefreshProfile(const ADraft: TPeerProfile): TPeerProfile;
    function SaveProfile(const ADraft: TPeerProfile; const AParameterDraft: TArray<string>;
      out AParameterValues: TArray<string>): TPeerProfile;
  end;

var
  // 由本单元持有，进程退出前先停止仍在使用配置的线程。
  NetelSettings: TAppSettings;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils,
  Winapi.Windows, IdGlobal, P2P.Protocol, P2P.Json;

{作用：判断两次编辑是否基于同一份配置。使用位置：同步多个编辑入口。
 实现方法：比较内部基线，调用方只接收比较结果。写入时间：2026-12-20 21:05。}
function TSettingsSnapshot.SameBaseline(const AOther: TSettingsSnapshot): Boolean;
begin
  Result := FHasBaseline and AOther.FHasBaseline and (FFileText = AOther.FFileText);
end;

{作用：初始化运行参数默认值。
 使用位置：应用加载文件前。
 实现方法：设置缺省显示名、IPv4、UDP 端口、数据库文件名和聊天配色。
 写入时间：2026-11-24 19:04。}
constructor TAppSettings.Create;
begin
  inherited Create;
  FDataLock := TCriticalSection.Create;
  FWriteLock := TCriticalSection.Create;
  FValues.Number[siNetelVPort] := DEFAULT_NETELV_UDP_PORT;
  FValues.Text[stName] := 'Delphi P2P';
  FValues.Text[stIP] := '127.0.0.1';
  FValues.Text[stDatabasePath] := 'Netel.fdb';
  FValues.Text[stFirebirdLibrary] := 'Firebird-x64/fbClient.dll';
  FValues.Number[siPort] := DEFAULT_UDP_PORT;
  FValues.Flag[sbConnectionLogEnabled] := True;
  FValues.Number[siWanHeartbeatSeconds] := 25;
  FValues.Number[siLanHeartbeatSeconds] := 300;
  FValues.Number[siDiscoveryServerPort] := DEFAULT_UDP_PORT;
  FValues.Number[siDiscoveryServerPortCount] := 256;
  FValues.Text[stChatIncomingBubbleVariant] := 'Primary';
  FValues.Text[stChatOutgoingBubbleVariant] := 'Secondary';
  FValues.Number[siDesktopH264BitrateKbps] := DEFAULT_DESKTOP_H264_BITRATE_KBPS;
  FValues.Text[stDesktopH264RateMode] := DESKTOP_H264_RATE_CBR;
  FValues.Number[siDesktopH264Quality] := DEFAULT_DESKTOP_H264_QUALITY;
end;

{作用：释放参数对象。使用位置：配置单元终结及独立实例销毁。
 实现方法：释放两把私有锁。写入时间：2026-12-20 20:23。}
destructor TAppSettings.Destroy;
begin
  FWriteLock.Free;
  FDataLock.Free;
  inherited Destroy;
end;

{作用：读取一个配置值。使用位置：公开属性访问器。
 实现方法：取得短锁后才从字段复制值。写入时间：2026-12-20 20:23。}
function TAppSettings.ReadValue<T>(var AValue: T): T;
begin
  FDataLock.Acquire;
  try
    Result := AValue;
  finally
    FDataLock.Release;
  end;
end;

{作用：发布一个配置值。使用位置：公开属性访问器。
 实现方法：与保存串行，在数据锁内替换字段。写入时间：2026-12-20 20:23。}
procedure TAppSettings.WriteValue<T>(var ATarget: T; const AValue: T);
begin
  FWriteLock.Acquire;
  try
    FDataLock.Acquire;
    try
      ATarget := AValue;
    finally
      FDataLock.Release;
    end;
  finally
    FWriteLock.Release;
  end;
end;

{作用：取得配置的序列化快照。使用位置：校验和文件读写。
 实现方法：从本机 Peer 补入运行期名字和签名。写入时间：2026-12-20。}
function TAppSettings.CurrentValues: TValues;
var
  AProfile: TPeerProfile;
begin
  FDataLock.Acquire;
  try
    Result := FValues;
    if Assigned(FProfilePeer) then
    begin
      AProfile := FProfilePeer.Profile;
      Result.Text[stName] := AProfile.Name;
      Result.Text[stSlogan] := AProfile.Slogan;
    end;
  finally
    FDataLock.Release;
  end;
end;

{作用：发布已校验的整组配置。使用位置：文件读写和显式校验。
 实现方法：运行期间把文字资料交给 Peer，并清空启动配置的临时字段。
 写入时间：2026-12-20。}
procedure TAppSettings.PublishValues(const AValues: TValues);
var
  AProfile: TPeerProfile;
begin
  FDataLock.Acquire;
  try
    FValues := AValues;
    if Assigned(FProfilePeer) then
    begin
      AProfile.Name := AValues.Text[stName];
      AProfile.Slogan := AValues.Text[stSlogan];
      FProfilePeer.UpdateProfile(AProfile, [pfName, pfSlogan]);
      FValues.Text[stName] := '';
      FValues.Text[stSlogan] := '';
    end;
  finally
    FDataLock.Release;
  end;
end;

{作用：切换运行期资料来源。使用位置：应用启动与退出。
 实现方法：初始化期间使用文件值，绑定后转交给已经加载资料的 Peer。
 写入时间：2026-12-20。}
procedure TAppSettings.AttachProfilePeer(const APeer: IPeer);
var
  APrevious: TPeerProfile;
begin
  FWriteLock.Acquire;
  FDataLock.Acquire;
  try
    APrevious := GetProfile;
    FProfilePeer := APeer;
    if Assigned(APeer) then
    begin
      FValues.Text[stName] := '';
      FValues.Text[stSlogan] := '';
    end
    else
    begin
      FValues.Text[stName] := APrevious.Name;
      FValues.Text[stSlogan] := APrevious.Slogan;
    end;
  finally
    FDataLock.Release;
    FWriteLock.Release;
  end;
end;

{作用：一并发布本机名字和签名。使用位置：兼容资料读写。
 实现方法：启动使用配置暂存，运行期间写入同一个 Peer。写入时间：2026-12-20。}
procedure TAppSettings.SetProfile(const AValue: TPeerProfile);
begin
  FWriteLock.Acquire;
  FDataLock.Acquire;
  try
    if Assigned(FProfilePeer) then
      FProfilePeer.UpdateProfile(AValue, [pfName, pfSlogan])
    else
    begin
      FValues.Text[stName] := AValue.Name;
      FValues.Text[stSlogan] := AValue.Slogan;
    end;
  finally
    FDataLock.Release;
    FWriteLock.Release;
  end;
end;

{作用：读取字符串配置属性。使用位置：字符串属性及配置 RTTI。
 实现方法：按属性声明的索引从数据锁内读取。写入时间：2026-12-20 20:23。}
function TAppSettings.GetText(AIndex: Integer): string;
begin
  case TTextSetting(AIndex) of
    stName: Result := GetProfile.Name;
    stSlogan: Result := GetProfile.Slogan;
  else
    Result := ReadValue<string>(FValues.Text[TTextSetting(AIndex)]);
  end;
end;

{作用：写入字符串配置属性。使用位置：字符串属性及配置 RTTI。
 实现方法：码率模式走专用校验，其余按属性索引写入。写入时间：2026-12-20 20:23。}
procedure TAppSettings.SetText(AIndex: Integer; const AValue: string);
var
  AProfile: TPeerProfile;
begin
  case TTextSetting(AIndex) of
    stDesktopH264RateMode: SetDesktopH264RateMode(AValue);
    stName, stSlogan:
      begin
        FWriteLock.Acquire;
        try
          AProfile := GetProfile;
          if TTextSetting(AIndex) = stName then
            AProfile.Name := AValue
          else
            AProfile.Slogan := AValue;
          SetProfile(AProfile);
        finally
          FWriteLock.Release;
        end;
      end;
  else
    WriteValue<string>(FValues.Text[TTextSetting(AIndex)], AValue);
  end;
end;

{作用：读取整数配置属性。使用位置：整数属性及配置 RTTI。
 实现方法：按属性声明的索引从数据锁内读取。写入时间：2026-12-20 20:23。}
function TAppSettings.GetNumber(AIndex: Integer): Integer;
begin
  Result := ReadValue<Integer>(FValues.Number[TNumberSetting(AIndex)]);
end;

{作用：写入整数配置属性。使用位置：整数属性及配置 RTTI。
 实现方法：按索引写入，编码器参数沿用取值校验。写入时间：2026-12-20 20:23。}
procedure TAppSettings.SetNumber(AIndex, AValue: Integer);
begin
  case TNumberSetting(AIndex) of
    siDesktopH264BitrateKbps:
      SetDesktopH264BitrateKbps(AValue);
    siDesktopH264Quality:
      SetDesktopH264Quality(AValue);
  else
    WriteValue<Integer>(FValues.Number[TNumberSetting(AIndex)], AValue);
  end;
end;

{作用：读取布尔配置属性。使用位置：布尔属性及配置 RTTI。
 实现方法：按属性声明的索引从数据锁内读取。写入时间：2026-12-20 20:23。}
function TAppSettings.GetFlag(AIndex: Integer): Boolean;
begin
  Result := ReadValue<Boolean>(FValues.Flag[TFlagSetting(AIndex)]);
end;

{作用：写入布尔配置属性。使用位置：布尔属性及配置 RTTI。
 实现方法：按索引经内部写入入口更新。写入时间：2026-12-20 20:23。}
procedure TAppSettings.SetFlag(AIndex: Integer; AValue: Boolean);
begin
  WriteValue<Boolean>(FValues.Flag[TFlagSetting(AIndex)], AValue);
end;

{作用：读取 ChatBubbleVariants。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetChatBubbleVariants: TChatBubbleVariants;
begin
  FDataLock.Acquire;
  try
    Result.Incoming := FValues.Text[stChatIncomingBubbleVariant];
    Result.Outgoing := FValues.Text[stChatOutgoingBubbleVariant];
  finally
    FDataLock.Release;
  end;
end;

{作用：读取 DesktopH264BitrateConfigured。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetDesktopH264BitrateConfigured: Boolean;
begin
  Result := ReadValue<Boolean>(FValues.DesktopH264BitrateConfigured);
end;

{作用：读取 DesktopH264。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetDesktopH264: TDesktopH264Parameters;
begin
  FDataLock.Acquire;
  try
    Result.BitrateKbps := FValues.Number[siDesktopH264BitrateKbps];
    Result.RateMode := FValues.Text[stDesktopH264RateMode];
    Result.Quality := FValues.Number[siDesktopH264Quality];
  finally
    FDataLock.Release;
  end;
end;

{作用：读取 NetelVpn。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetNetelVpn: TNetelVpnParameters;
begin
  FDataLock.Acquire;
  try
    Result.Port := FValues.Number[siNetelVPort];
    Result.PeerId := FValues.Text[stNetelVpnPeer];
    Result.LocalIp := FValues.Text[stNetelVpnLocalIp];
    Result.PeerIp := FValues.Text[stNetelVpnPeerIp];
  finally
    FDataLock.Release;
  end;
end;

{作用：读取 Profile。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetProfile: TPeerProfile;
begin
  FDataLock.Acquire;
  try
    if Assigned(FProfilePeer) then
    begin
      Result := FProfilePeer.Profile;
      Result.Encoded := '';
    end
    else
    begin
      Result := Default(TPeerProfile);
      Result.Name := FValues.Text[stName];
      Result.Slogan := FValues.Text[stSlogan];
    end;
  finally
    FDataLock.Release;
  end;
end;

{作用：读取 ProfileInConfig。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetProfileInConfig: Boolean;
begin
  Result := ReadValue<Boolean>(FValues.ProfileInConfig);
end;

{作用：读取 FileName。使用位置：配置属性访问。
 实现方法：在数据锁内取得字段值。写入时间：2026-12-20 20:23。}
function TAppSettings.GetFileName: string;
begin
  Result := ReadValue<string>(FFileName);
end;
{作用：更新 H.264 目标码率。使用位置：读取配置和应用运行期编辑。
 实现方法：校验范围并登记已经提供了明确的参数值。写入时间：2026-12-10 13:27。}
procedure TAppSettings.SetDesktopH264BitrateKbps(AValue: Integer);
begin
  if (AValue < MIN_DESKTOP_H264_BITRATE_KBPS) or (AValue > MAX_DESKTOP_H264_BITRATE_KBPS) then
    raise EArgumentOutOfRangeException.Create('DesktopH264BitrateKbps 须在 250 至 20000 kb/s 之间');
  FWriteLock.Acquire;
  try
    FDataLock.Acquire;
    try
      FValues.Number[siDesktopH264BitrateKbps] := AValue;
      FValues.DesktopH264BitrateConfigured := True;
    finally
      FDataLock.Release;
    end;
  finally
    FWriteLock.Release;
  end;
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
  WriteValue<string>(FValues.Text[stDesktopH264RateMode], AMode);
end;

{作用：设置 QVBR 目标质量。使用位置：载入和保存程序参数。
 实现方法：校验 Windows 编码器的 0 至 100 取值范围。写入时间：2026-12-10 13:40。}
procedure TAppSettings.SetDesktopH264Quality(AValue: Integer);
begin
  if (AValue < 0) or (AValue > 100) then
    raise EArgumentOutOfRangeException.Create('DesktopH264Quality 须在 0 至 100 之间');
  WriteValue<Integer>(FValues.Number[siDesktopH264Quality], AValue);
end;

{作用：取得本机 UDP 端点。
 使用位置：建立通讯栈时。
 实现方法：组合配置对象中的地址和端口。
 写入时间：2026-11-24 19:04。}
function TAppSettings.GetLocal: TPeerEndpoint;
begin
  FDataLock.Acquire;
  try
    Result.IP := FValues.Text[stIP];
    Result.Port := FValues.Number[siPort];
  finally
    FDataLock.Release;
  end;
end;

{作用：检查业务参数。
 使用位置：正常应用启动加载之后。
 实现方法：验证名称和本机 IPv4 端点。
 写入时间：2026-11-24 19:04。}
procedure TAppSettings.Validate;
var
  AValues: TValues;
begin
  FWriteLock.Acquire;
  try
    AValues := CurrentValues;
    ValidateValues(AValues);
    PublishValues(AValues);
  finally
    FWriteLock.Release;
  end;
end;

{作用：规范化并校验一组参数。使用位置：反序列化及显式校验。
 实现方法：在独占值记录上校验，由调用方发布结果。写入时间：2026-12-20 20:23。}
class procedure TAppSettings.ValidateValues(var AValues: TValues);
begin
  AValues.Text[stPeerId] := UpperCase(Trim(AValues.Text[stPeerId]));
  if (AValues.Text[stPeerId] <> '') and
    (not ValidId(AValues.Text[stPeerId]) or (AValues.Text[stPeerId] = GUIDToString(TGUID.Empty))) then
    raise EArgumentException.Create('PeerId 须为有效的非零 GUID，可留空以在下次启动时生成');
  AValues.Text[stUpdatePeerId] := UpperCase(Trim(AValues.Text[stUpdatePeerId]));
  if (AValues.Text[stUpdatePeerId] <> '') and
    (not ValidId(AValues.Text[stUpdatePeerId]) or (AValues.Text[stUpdatePeerId] = GUIDToString(TGUID.Empty))) then
    raise EArgumentException.Create('UpdatePeerId 须为有效的非零好友 GUID 或留空');
  AValues.Text[stName] := Trim(AValues.Text[stName]);
  AValues.Text[stSlogan] := Trim(AValues.Text[stSlogan]);
  AValues.Text[stIP] := Trim(AValues.Text[stIP]);
  if (AValues.Number[siWanHeartbeatSeconds] < 1) or (AValues.Number[siWanHeartbeatSeconds] > 86400) or
    (AValues.Number[siLanHeartbeatSeconds] < 1) or (AValues.Number[siLanHeartbeatSeconds] > 86400) then
    raise EArgumentException.Create('Heartbeat seconds must be between 1 and 86400');
  AValues.Text[stDiscoveryServerIP] := Trim(AValues.Text[stDiscoveryServerIP]);
  if (AValues.Text[stDiscoveryServerIP] <> '') and ((AValues.Text[stDiscoveryServerIP] = '0.0.0.0') or
    (MakeCanonicalIPv4Address(AValues.Text[stDiscoveryServerIP]) <> AValues.Text[stDiscoveryServerIP])) then
    raise EArgumentException.Create('Invalid DiscoveryServerIP');
  if (AValues.Number[siDiscoveryServerPort] < 1) or (AValues.Number[siDiscoveryServerPort] > High(Word)) then
    raise EArgumentException.Create('Invalid DiscoveryServerPort');
  if (AValues.Number[siDiscoveryServerPortCount] < 1) or
    (AValues.Number[siDiscoveryServerPortCount] > High(Word)) then
    raise EArgumentOutOfRangeException.Create('DiscoveryServerPortCount 须在 1 至 65535 之间');
  if (AValues.Text[stName] = '') or (TEncoding.UTF8.GetByteCount(AValues.Text[stName]) > FRIEND_PROFILE_NAME_MAX_BYTES) then
    raise EArgumentException.Create('Name must be between 1 and 120 UTF-8 bytes');
  if AValues.Text[stSlogan].Contains(#13) or AValues.Text[stSlogan].Contains(#10) or
    (TEncoding.UTF8.GetByteCount(AValues.Text[stSlogan]) > FRIEND_PROFILE_SLOGAN_MAX_BYTES) then
    raise EArgumentException.Create('个性签名须为一行，最多 240 个 UTF-8 字节');
  if (AValues.Text[stIP] = '') or (AValues.Text[stIP] = '0.0.0.0') or
    (MakeCanonicalIPv4Address(AValues.Text[stIP]) <> AValues.Text[stIP]) then
    raise EArgumentException.Create('Invalid configuration IP');
  if (AValues.Number[siPort] < 1) or (AValues.Number[siPort] > High(Word)) then
    raise EArgumentException.Create('Invalid configuration Port');
  if (AValues.Number[siRdpListenPort] < 0) or (AValues.Number[siRdpListenPort] > High(Word)) then
    raise EArgumentOutOfRangeException.Create('RdpListenPort 须在 0 至 65535 之间');
  if (AValues.Number[siNetelVPort] < 1) or (AValues.Number[siNetelVPort] > High(Word)) then
    raise EArgumentOutOfRangeException.Create('NetelVPort 须在 1 至 65535 之间');
end;

{作用：装入并校验运行参数。
 使用位置：应用和诊断程序启动时。
 实现方法：由基类加载并校验，按需补全文件，随后记录路径解析基准。
 写入时间：2026-11-24 19:04。}
procedure TAppSettings.LoadFromFile(const AFileName: string; AWriteDefaults: Boolean);
var
  ASnapshot: TAppSettings;
begin
  FWriteLock.Acquire;
  try
    ASnapshot := CreateSnapshot;
    try
      ASnapshot.LoadSnapshot(AFileName, AWriteDefaults);
      FDataLock.Acquire;
      try
        PublishValues(ASnapshot.FValues);
        FFileName := ASnapshot.FFileName;
      finally
        FDataLock.Release;
      end;
    finally
      ASnapshot.Free;
    end;
  finally
    FWriteLock.Release;
  end;
end;

{作用：复制一组稳定的参数。使用位置：装入和完整保存。
 实现方法：短锁内复制值记录和路径，磁盘操作使用独占副本。写入时间：2026-12-20 20:23。}
function TAppSettings.CreateSnapshot: TAppSettings;
begin
  Result := TAppSettings.Create;
  FDataLock.Acquire;
  try
    Result.FValues := CurrentValues;
    Result.FFileName := FFileName;
  finally
    FDataLock.Release;
  end;
end;

{作用：加载独占副本。使用位置：反序列化或保存前验证。
 实现方法：读取路径和兼容标记，由基类映射属性。写入时间：2026-12-20 20:23。}
procedure TAppSettings.LoadSnapshot(const AFileName: string; AWriteDefaults: Boolean);
var
  ALine: string;
begin
  FValues.DesktopH264BitrateConfigured := False;
  FValues.ProfileInConfig := False;
  FFileName := ExpandFileName(AFileName);
  if TFile.Exists(FFileName) then
    for ALine in TFile.ReadAllLines(FFileName, TEncoding.UTF8) do
      if SameText(Trim(ALine), PROFILE_IN_CONFIG_MARKER) then
      begin
        FValues.ProfileInConfig := True;
        Break;
      end;
  inherited LoadFromFile(FFileName, AWriteDefaults);
end;

{作用：对独占副本执行文件写入。使用位置：完整保存和缺项补全。
 实现方法：调用基类的序列化入口。写入时间：2026-12-20 20:23。}
procedure TAppSettings.WriteSnapshot(const AFileName: string; AComplete: Boolean);
begin
  if AComplete then
    inherited CompleteFile(AFileName)
  else
    inherited SaveToFile(AFileName);
end;

{作用：将一致快照写入文件。使用位置：完整保存和缺项补全。
 实现方法：与其他写入串行，文件操作使用独占副本。写入时间：2026-12-20 20:23。}
procedure TAppSettings.WriteConfigFile(const AFileName: string; AComplete: Boolean);
var
  ASnapshot: TAppSettings;
begin
  FWriteLock.Acquire;
  try
    ASnapshot := CreateSnapshot;
    try
      ASnapshot.WriteSnapshot(AFileName, AComplete);
    finally
      ASnapshot.Free;
    end;
  finally
    FWriteLock.Release;
  end;
end;

{作用：补齐已有配置。使用位置：持有单实例锁后。
 实现方法：按同一组参数值补齐文本。写入时间：2026-12-20 20:23。}
procedure TAppSettings.CompleteFile(const AFileName: string);
begin
  WriteConfigFile(AFileName, True);
end;

{作用：完整序列化参数。使用位置：显式完整保存和诊断。
 实现方法：用一致快照生成文本。写入时间：2026-12-20 20:23。}
procedure TAppSettings.SaveToFile(const AFileName: string);
begin
  WriteConfigFile(AFileName, False);
end;

{作用：确定 Netel 配置路径并只读加载。使用位置：桌面启动取得单实例锁前。
 实现方法：按命令行或默认路径选择文件，记录需要迁移的同目录旧文件。
 写入时间：2026-12-20 20:23。}
procedure TAppSettings.PrepareNetelConfig(const APath: string);
var
  ATarget, ALegacy, ASource: string;
begin
  ATarget := APath;
  if ATarget = '' then
    ATarget := ExtractFilePath(ParamStr(0)) + 'Netel.txt';
  ATarget := ExpandFileName(ATarget);
  if SameText(ExtractFileName(ATarget), 'DelphiP2P.txt') then
    ATarget := ExtractFilePath(ATarget) + 'Netel.txt';
  ALegacy := '';
  if SameText(ExtractFileName(ATarget), 'Netel.txt') and not TFile.Exists(ATarget) then
  begin
    ALegacy := ExtractFilePath(ATarget) + 'DelphiP2P.txt';
    if not TFile.Exists(ALegacy) then
      ALegacy := '';
  end;
  ASource := ATarget;
  if ALegacy <> '' then
    ASource := ALegacy;
  FWriteLock.Acquire;
  try
    if not TFile.Exists(ASource) then
      Name := 'Netel';
    LoadFromFile(ASource, False);
    WriteValue<string>(FFileName, ATarget);
    FLegacyFileName := ALegacy;
  finally
    FWriteLock.Release;
  end;
end;

{作用：迁移旧默认配置。使用位置：持有数据库单实例锁后。
 实现方法：同目录完整复制原文，再以不覆盖方式提交新文件。写入时间：2026-12-06 00:03。}
procedure TAppSettings.MigrateLegacyConfig;
var
  AId: TGUID;
  ATemporary: string;
begin
  FWriteLock.Acquire;
  try
    if FLegacyFileName = '' then
      Exit;
    CreateGUID(AId);
    ATemporary := FFileName + GUIDToString(AId) + '.tmp';
    try
      if not CopyFile(PChar(FLegacyFileName), PChar(ATemporary), True) then
        RaiseLastOSError;
      if not MoveFileEx(PChar(ATemporary), PChar(FFileName), MOVEFILE_WRITE_THROUGH) then
        RaiseLastOSError;
      FLegacyFileName := '';
    finally
      if TFile.Exists(ATemporary) then
        Winapi.Windows.DeleteFile(PChar(ATemporary));
    end;
  finally
    FWriteLock.Release;
  end;
end;

{作用：取得一致的配置属性快照。使用位置：参数页读取及保存结果。
 实现方法：按配置序列化的属性顺序和格式生成键值。写入时间：2026-12-20 18:13。}
function TAppSettings.ParameterValues: TArray<string>;
begin
  FDataLock.Acquire;
  try
    Result := inherited ParameterValues;
  finally
    FDataLock.Release;
  end;
end;

{作用：创建独立的设置页编辑对象。使用位置：设置页创建。
 实现方法：绑定当前配置实例，基线由编辑对象持有。写入时间：2026-12-20 21:34。}
function TAppSettings.CreateEditor: TSettingsEditor;
begin
  Result := TSettingsEditor.Create(Self);
end;

{作用：获取当前编辑基线。使用位置：打开或取消编辑。
 实现方法：与保存串行取得文件文本和当前属性快照。写入时间：2026-12-20 20:23。}
function TAppSettings.EditSnapshot: TSettingsSnapshot;
begin
  FWriteLock.Acquire;
  try
    Result.FFileText := TFile.ReadAllText(FFileName, TEncoding.UTF8);
    Result.FHasBaseline := True;
    Result.Values := ParameterValues;
  finally
    FWriteLock.Release;
  end;
end;

{作用：保存编辑并立即发布。使用位置：参数页、个人资料及 VPN 设置。
 实现方法：填齐成组资料属性，原子写入后取得新的编辑基线。写入时间：2026-12-20 20:23。}
function TAppSettings.SaveEdits(const AOriginal: TSettingsSnapshot;
  const AChanges: TArray<string>): TSettingsSnapshot;
var
  AChange, AKey: string;
  AEdits: TArray<string>;
  ANameChanged, ASloganChanged: Boolean;
  AProfile: TPeerProfile;
begin
  FWriteLock.Acquire;
  try
    ANameChanged := False;
    ASloganChanged := False;
    for AChange in AChanges do
    begin
      AKey := Trim(Copy(AChange, 1, Pos('=', AChange) - 1));
      ANameChanged := ANameChanged or SameText(AKey, 'Name');
      ASloganChanged := ASloganChanged or SameText(AKey, 'Slogan');
    end;
    AEdits := AChanges;
    if ANameChanged or ASloganChanged then
    begin
      AProfile := GetProfile;
      if not ANameChanged then
        AEdits := AEdits + ['Name=' + AProfile.Name];
      if not ASloganChanged then
        AEdits := AEdits + ['Slogan=' + AProfile.Slogan];
      AEdits := AEdits + [PROFILE_IN_CONFIG_MARKER];
    end;
    if not AOriginal.HasBaseline then
      raise EInvalidOpException.Create('请先读取配置再保存');
    Result.FFileText := CommitEdits(AOriginal.FFileText, AEdits);
    Result.FHasBaseline := True;
    Result.Values := ParameterValues;
  finally
    FWriteLock.Release;
  end;
end;

{作用：合并程序生成的记录。使用位置：首次写入身份及运行状态记录。
 实现方法：从最新文件文本合并并保持其他参数。写入时间：2026-12-20 20:23。}
procedure TAppSettings.SaveCurrentValues(const AChanges: TArray<string>);
begin
  FWriteLock.Acquire;
  try
    CommitEdits(TFile.ReadAllText(FFileName, TEncoding.UTF8), AChanges);
  finally
    FWriteLock.Release;
  end;
end;

{作用：合并文件并发布已验证的编辑。使用位置：已持有写入锁的保存入口。
 实现方法：原子替换成功后，在数据锁内提交修改的属性。
 写入时间：2026-12-10 13:27。}
function TAppSettings.CommitEdits(const AOriginalText: string;
  const AChanges: TArray<string>): string;
var
  AValidated, AMerged: TAppSettings;
begin
  AValidated := TAppSettings.Create;
  AMerged := nil;
  try
    AMerged := CreateSnapshot;
    Result := SaveEditedFile(FFileName, AOriginalText, AChanges, AValidated);
    AMerged.AssignEditedProperties(AValidated, AChanges);
    AMerged.FValues.ProfileInConfig := AValidated.FValues.ProfileInConfig;
    PublishValues(AMerged.FValues);
  finally
    AMerged.Free;
    AValidated.Free;
  end;
end;

{作用：解析配置中的路径。
 使用位置：应用打开数据库或客户端库时。
 实现方法：以配置文件目录为基准求绝对路径。
 写入时间：2026-11-24 19:04。}
class function TAppSettings.ResolvePath(const AFileName, AValue: string): string;
begin
  if TPath.IsPathRooted(AValue) then
    Result := TPath.GetFullPath(AValue)
  else
    Result := TPath.GetFullPath(TPath.Combine(ExtractFilePath(AFileName), AValue));
end;

{作用：取得数据库绝对路径。
 使用位置：数据库打开前。
 实现方法：解析配置属性中的路径。
 写入时间：2026-11-24 19:04。}
function TAppSettings.GetResolvedDatabasePath: string;
var
  AFileName, ADatabasePath: string;
begin
  FDataLock.Acquire;
  try
    AFileName := FFileName;
    ADatabasePath := FValues.Text[stDatabasePath];
  finally
    FDataLock.Release;
  end;
  Result := ResolvePath(AFileName, ADatabasePath);
end;

{作用：取得 Firebird 客户端库路径。
 使用位置：数据库打开前。
 实现方法：优先用显式配置。留空时检查 EXE 旁的嵌入式运行目录，再由驱动查找。
 写入时间：2026-11-24 19:04。}
function TAppSettings.GetResolvedFirebirdLibrary: string;
var
  ABundledLibrary, AFileName: string;
begin
  FDataLock.Acquire;
  try
    Result := Trim(FValues.Text[stFirebirdLibrary]);
    AFileName := FFileName;
  finally
    FDataLock.Release;
  end;
  if Result <> '' then
    Exit(ResolvePath(AFileName, Result));
  ABundledLibrary := TPath.Combine(ExtractFilePath(ParamStr(0)),
    'Firebird-x64\fbclient.dll');
  if TFile.Exists(ABundledLibrary) then
    Result := ABundledLibrary;
end;

{作用：绑定要编辑的参数对象。使用位置：TAppSettings.CreateEditor。
 实现方法：借用参数对象，并为本页保留独立编辑状态。写入时间：2026-12-20 21:34。}
constructor TSettingsEditor.Create(ASettings: TAppSettings);
begin
  inherited Create;
  FSettings := ASettings;
end;

{作用：取得程序参数的显示值。使用位置：打开及取消参数编辑。
 实现方法：更新私有基线，返回供填表的值数组。写入时间：2026-12-20 21:34。}
function TSettingsEditor.ReadParameters: TArray<string>;
begin
  FParameterBase := FSettings.EditSnapshot;
  Result := Copy(FParameterBase.Values);
end;

{作用：提交完整参数表。使用位置：程序参数保存。
 实现方法：计算编辑差异，保存成功后更新基线。无改动时返回空数组。
 写入时间：2026-12-20 21:34。}
function TSettingsEditor.SaveParameters(const AValues: TArray<string>): TArray<string>;
var
  AOriginalValues: TStringList;
  AChanges: TArray<string>;
  ALine, AKey: string;
  ASeparator, AIndex: Integer;
begin
  Result := nil;
  AOriginalValues := TStringList.Create;
  try
    AOriginalValues.AddStrings(FParameterBase.Values);
    for ALine in AValues do
    begin
      ASeparator := Pos('=', ALine);
      AKey := Copy(ALine, 1, ASeparator - 1);
      AIndex := AOriginalValues.IndexOfName(AKey);
      if (AIndex < 0) or (AOriginalValues[AIndex] <> ALine) then
        AChanges := AChanges + [ALine];
    end;
  finally
    AOriginalValues.Free;
  end;
  if Length(AChanges) = 0 then
    Exit;
  FParameterBase := FSettings.SaveEdits(FParameterBase, AChanges);
  Result := Copy(FParameterBase.Values);
end;

{作用：吸收其他入口的保存结果。使用位置：资料页或 VPN 保存成功。
 实现方法：核对编辑基线，返回合并后的显示值，保留用户已改的行。
 写入时间：2026-12-20 21:34。}
function TSettingsEditor.MergeParameters(const AOriginal, ASaved: TSettingsSnapshot;
  const ADraft: TArray<string>): TArray<string>;
var
  AOriginalValues, ADraftValues: TStringList;
  ALine, AKey: string;
  AIndex, ADraftIndex, AOldIndex: Integer;
begin
  Result := nil;
  if not FParameterBase.SameBaseline(AOriginal) then
    Exit;
  AOriginalValues := TStringList.Create;
  ADraftValues := nil;
  try
    ADraftValues := TStringList.Create;
    AOriginalValues.AddStrings(FParameterBase.Values);
    ADraftValues.AddStrings(ADraft);
    Result := Copy(ASaved.Values);
    for AIndex := 0 to High(Result) do
    begin
      ALine := Result[AIndex];
      AKey := Copy(ALine, 1, Pos('=', ALine) - 1);
      AOldIndex := AOriginalValues.IndexOfName(AKey);
      ADraftIndex := ADraftValues.IndexOfName(AKey);
      if (AOldIndex >= 0) and (ADraftIndex >= 0) and
        (AOriginalValues[AOldIndex] <> ADraftValues[ADraftIndex]) then
        Result[AIndex] := ADraftValues[ADraftIndex];
    end;
    FParameterBase := ASaved;
  finally
    ADraftValues.Free;
    AOriginalValues.Free;
  end;
end;

{作用：取得个人资料的显示值。使用位置：界面刷新。
 实现方法：读取当前资料，并在返回值中保留本页未保存的字段。
 写入时间：2026-12-20 21:34。}
function TSettingsEditor.RefreshProfile(const ADraft: TPeerProfile): TPeerProfile;
var
  ACurrent: TPeerProfile;
begin
  ACurrent := FSettings.Profile;
  Result := ACurrent;
  if FProfileLoaded then
  begin
    if ADraft.Name <> FProfileBase.Name then
      Result.Name := ADraft.Name;
    if ADraft.Slogan <> FProfileBase.Slogan then
      Result.Slogan := ADraft.Slogan;
  end;
  FProfileBase := ACurrent;
  FProfileLoaded := True;
end;

{作用：保存个人资料。使用位置：个人资料页保存。
 实现方法：提交整组资料，并为已打开的参数表合并保存结果。
 写入时间：2026-12-20 21:34。}
function TSettingsEditor.SaveProfile(const ADraft: TPeerProfile;
  const AParameterDraft: TArray<string>; out AParameterValues: TArray<string>): TPeerProfile;
var
  AOriginal, ASaved: TSettingsSnapshot;
begin
  AOriginal := FSettings.EditSnapshot;
  ASaved := FSettings.SaveEdits(AOriginal,
    ['Name=' + Trim(ADraft.Name), 'Slogan=' + Trim(ADraft.Slogan)]);
  AParameterValues := MergeParameters(AOriginal, ASaved, AParameterDraft);
  FProfileBase := FSettings.Profile;
  FProfileLoaded := True;
  Result := FProfileBase;
end;

initialization
  NetelSettings := TAppSettings.Create;

finalization
  NetelSettings.Free;

end.
