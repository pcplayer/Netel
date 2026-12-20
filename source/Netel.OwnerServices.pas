unit Netel.OwnerServices;

interface

uses
  P2P.Application, P2P.CommWorker, P2P.Settings, Netel.Desktop.Service,
  Netel.Rdp.Service, Netel.Vpn.Bridge, Netel.Vpn.Commands, Netel.Voice.Intf,
  Netel.PeerSpeed.Service;

type
  TVpnParametersReady = procedure(const AParameters: TNetelVpnParameters) of object;

  TNetelOwnerServices = class(TInterfacedObject, ICommOwner)
  private
    FWorker: TCommWorker;
    FDesktop: TNetelDesktopService;
    FRdp: TNetelRdpService;
    FPeerSpeed: TNetelPeerSpeedService;
    FVpn: TNetelVpnBridge;
    FVoice: IVoiceService;
    FDesktopNotice: TDesktopNoticeHandler;
    FDesktopFrame: TDesktopFrameHandler;
    FRdpNotice: TRdpNoticeHandler;
    FVpnNotice: TNetelVpnNotice;
    FVpnParameters: TVpnParametersReady;
    FVoiceNotice: TVoiceNotify;
    procedure DesktopNotice(const ANotice: TDesktopNotice);
  public
    constructor Create(ADesktopNotice: TDesktopNoticeHandler;
      ADesktopFrame: TDesktopFrameHandler; ARdpNotice: TRdpNoticeHandler;
      AVpnNotice: TNetelVpnNotice; AVpnParameters: TVpnParametersReady; AVoiceNotice: TVoiceNotify);
    procedure Pump(const ACore: TP2PApplication; AWorker: TCommWorker);
    procedure Stop;
    function ApplyVpn(const ACore: TP2PApplication; AOperation: TVpnOperation;
      const APeer: string; const AOriginal: TSettingsSnapshot; const AInput: TNetelVpnParameters;
      out AChanges: TArray<string>): TSettingsSnapshot;
    // 以下入口只供通讯线程中的命令与通知读取。
    property Worker: TCommWorker read FWorker;
    property Desktop: TNetelDesktopService read FDesktop;
    property Rdp: TNetelRdpService read FRdp;
    property Vpn: TNetelVpnBridge read FVpn;
    property PeerSpeed: TNetelPeerSpeedService read FPeerSpeed;
    property Voice: IVoiceService read FVoice;
  end;

implementation

uses
  System.SysUtils, Netel.Voice.Service, Netel.Voice.Windows;

{作用：记录 Netel 服务的通知接线。使用位置：主窗体启动 Worker 前。
 实现方法：只记录回调，服务实例由通讯线程创建。写入时间：2026-12-16 23:44。}
constructor TNetelOwnerServices.Create(ADesktopNotice: TDesktopNoticeHandler;
  ADesktopFrame: TDesktopFrameHandler; ARdpNotice: TRdpNoticeHandler;
  AVpnNotice: TNetelVpnNotice; AVpnParameters: TVpnParametersReady; AVoiceNotice: TVoiceNotify);
begin
  inherited Create;
  FDesktopNotice := ADesktopNotice;
  FDesktopFrame := ADesktopFrame;
  FRdpNotice := ARdpNotice;
  FVpnNotice := AVpnNotice;
  FVpnParameters := AVpnParameters;
  FVoiceNotice := AVoiceNotice;
end;

{作用：初始化并推进 Netel 服务。使用位置：通讯所有者循环。
 实现方法：显式借用 Worker 的唤醒事件，按既有顺序推进各服务。写入时间：2026-12-16 23:44。}
procedure TNetelOwnerServices.Pump(const ACore: TP2PApplication; AWorker: TCommWorker);
var
  AVpnSettings, ABridgeSettings: TNetelVpnParameters;
begin
  FWorker := AWorker;
  if not Assigned(FDesktop) then
    FDesktop := TNetelDesktopService.Create(ACore, DesktopNotice, FDesktopFrame, AWorker.OwnerWake);
  if not Assigned(FRdp) then
  begin
    FRdp := TNetelRdpService.Create(ACore, FRdpNotice);
    FDesktop.OnGrantChanged := FRdp.GrantChanged;
  end;
  FDesktop.Pump;
  FRdp.Pump;
  AVpnSettings := NetelSettings.NetelVpn;
  if Assigned(FVpn) then
  begin
    ABridgeSettings := FVpn.Parameters;
    if (ABridgeSettings.PeerId = '') and
      ((ABridgeSettings.Port <> AVpnSettings.Port) or
       (ABridgeSettings.LocalIp <> AVpnSettings.LocalIp) or
       (ABridgeSettings.PeerIp <> AVpnSettings.PeerIp)) then
      FreeAndNil(FVpn);
  end;
  if not Assigned(FVpn) then
  begin
    FVpn := TNetelVpnBridge.Create(ACore, AVpnSettings, FVpnNotice);
    if Assigned(FVpnParameters) then
      FVpnParameters(FVpn.Parameters);
  end;
  FVpn.Pump;
  if not Assigned(FVoice) then
    FVoice := TNetelVoiceService.Create(ACore, TWindowsVoiceFactory.Create,
      AWorker.OwnerWake, FVoiceNotice, TWindowsVoiceFactory.Create([veCapture]),
      TWindowsVoiceFactory.Create([veRender]));
  FVoice.Pump;
  if not Assigned(FPeerSpeed) then
    FPeerSpeed := TNetelPeerSpeedService.Create(ACore);
  FPeerSpeed.Pump;
end;

{作用：随观看会话注册和移除输入恢复入口。使用位置：桌面服务通知。
 实现方法：先调整通讯队列，再将通知交给界面回调。写入时间：2026-12-16 23:49。}
procedure TNetelOwnerServices.DesktopNotice(const ANotice: TDesktopNotice);
begin
  case ANotice.Kind of
    dnWatching: FWorker.SetRecoveryKeyActive(ANotice.Id, True);
    dnEnded: FWorker.SetRecoveryKeyActive(ANotice.Id, False);
  end;
  if Assigned(FDesktopNotice) then
    FDesktopNotice(ANotice);
end;

{作用：执行 VPN 操作并持有替换后的桥。使用位置：通讯线程中的 VPN 命令。
 实现方法：将桥字段和已注册通知交给原有 VPN 命令。写入时间：2026-12-16 23:45。}
function TNetelOwnerServices.ApplyVpn(const ACore: TP2PApplication; AOperation: TVpnOperation;
  const APeer: string; const AOriginal: TSettingsSnapshot; const AInput: TNetelVpnParameters;
  out AChanges: TArray<string>): TSettingsSnapshot;
begin
  Result := ApplyVpnOperation(ACore, FVpn, AOperation, APeer, AOriginal, AInput,
    FVpnNotice, AChanges);
end;

{作用：释放 Netel 服务。使用位置：通讯线程退出时。
 实现方法：先停止借用唤醒事件的音频线程，再解除其他服务接线。写入时间：2026-12-16 23:44。}
procedure TNetelOwnerServices.Stop;
begin
  try
    FreeAndNil(FPeerSpeed);
    FVoice := nil;
  finally
    try
      FreeAndNil(FVpn);
    finally
      try
        if Assigned(FDesktop) then
          FDesktop.OnGrantChanged := nil;
        FreeAndNil(FRdp);
      finally
        FreeAndNil(FDesktop);
      end;
    end;
  end;
end;

end.
