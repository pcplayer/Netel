unit NetelV.MainForm;

interface

uses
  System.Classes, System.SysUtils, Vcl.Forms, Vcl.StdCtrls, Vcl.ActnList, Vcl.Menus,
  Vcl.ExtCtrls, NetelV.Listener;

type
  TNetelVMainForm = class(TForm)
    ServiceActions: TActionList;
    ServiceMenuAction: TAction;
    StartAction: TAction;
    StopAction: TAction;
    ServiceMenu: TMainMenu;
    ServiceMenuItem: TMenuItem;
    StartMenuItem: TMenuItem;
    StopMenuItem: TMenuItem;
    ListenPortLabel: TLabel;
    ListenPortEdit: TEdit;
    StartButton: TButton;
    StopButton: TButton;
    EndpointLabel: TLabel;
    TunnelLabel: TLabel;
    ErrorLabel: TLabel;
    ModeLabel, ReservedLabel, PrefixLabel: TLabel;
    ModeCombo: TComboBox;
    ReservedEdit, PrefixEdit: TEdit;
    RefreshTimer: TTimer;
    procedure ModeComboChange(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure StartActionExecute(Sender: TObject);
    procedure StopActionExecute(Sender: TObject);
    procedure RefreshTimerTimer(Sender: TObject);
  private
    FConfigPath: string;
    FListener: TNetelVListener;
    procedure StartListening;
    procedure StopListening;
    procedure RefreshStatus;
  end;

var
  NetelVMainForm: TNetelVMainForm;

implementation

uses
  NetelV.Settings, NetelV.Lan;

{$R *.dfm}

{作用：初始化监听参数和界面状态。
 使用位置：应用创建窗体。实现方法：从本机配置读取端口，并允许指定联调配置路径。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.FormCreate(Sender: TObject);
begin
  if (ParamCount = 2) and SameText(ParamStr(1), '--config') then
    FConfigPath := ExpandFileName(ParamStr(2))
  else
    FConfigPath := DefaultNetelVConfigPath;
  ModeCombo.ItemIndex := 0;
  ListenPortEdit.Text := ReadNetelVPort(FConfigPath);
  RefreshStatus;
end;

{作用：更新地址输入状态。使用位置：模式选择。实现方法：监听期间冻结参数。
 写入时间：2026-12-11 12:12。}
procedure TNetelVMainForm.ModeComboChange(Sender: TObject);
begin
  ReservedEdit.Enabled := ModeCombo.ItemIndex > 0;
  PrefixEdit.Enabled := ModeCombo.Enabled and ReservedEdit.Enabled;
end;

{作用：在关闭应用时回收监听。
 使用位置：窗体销毁。实现方法：先停掉刷新，再结束并释放工作线程。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.FormDestroy(Sender: TObject);
begin
  RefreshTimer.Enabled := False;
  FreeAndNil(FListener);
end;

{作用：触发监听启动。
 使用位置：按钮或菜单动作。实现方法：调用统一的启动入口。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.StartActionExecute(Sender: TObject);
begin
  StartListening;
end;

{作用：触发监听停止。
 使用位置：按钮或菜单动作。实现方法：调用统一的停止入口。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.StopActionExecute(Sender: TObject);
begin
  StopListening;
end;

{作用：定时更新运行状态。
 使用位置：VCL 定时器。实现方法：从工作线程读取快照。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.RefreshTimerTimer(Sender: TObject);
begin
  RefreshStatus;
end;

{作用：启动指定端口的本机 UDP 监听。
 使用位置：用户执行启动动作。实现方法：校验端口后将其交给独立工作线程。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.StartListening;
var
  APort: Integer;
  ALan: TNetelVLan;
begin
  if Assigned(FListener) then
    Exit;
  if not TryStrToInt(Trim(ListenPortEdit.Text), APort) or (APort < 1) or (APort > High(Word)) then
  begin
    ErrorLabel.Caption := '监听端口必须在 1 到 65535 之间。';
    Exit;
  end;
  ErrorLabel.Caption := '';
  try
    ALan := TNetelVLan.Pending(TNetelVLanMode(ModeCombo.ItemIndex), Trim(PrefixEdit.Text));
  except
    on E: EArgumentException do
    begin
      ErrorLabel.Caption := E.Message;
      Exit;
    end;
  end;
  FListener := TNetelVListener.Create(Word(APort), FConfigPath, ALan);
  FListener.Start;
  RefreshStatus;
end;

{作用：请求停止本机监听及隧道。
 使用位置：用户执行停止动作。实现方法：通知工作线程退出，定时刷新负责回收线程。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.StopListening;
begin
  if not Assigned(FListener) then
    Exit;
  FListener.Terminate;
  RefreshStatus;
end;

{作用：同步动作状态和实际端点状态。
 使用位置：启动、停止和定时刷新。实现方法：以最近的线程快照更新标签及控件启用态。
 写入时间：2026-12-11 02:53。}
procedure TNetelVMainForm.RefreshStatus;
var
  AStatus: TNetelVListenerStatus;
begin
  if Assigned(FListener) then
  begin
    AStatus := FListener.Status;
    ErrorLabel.Caption := AStatus.LastError;
    if FListener.Finished then
    begin
      AStatus := FListener.Status;
      ErrorLabel.Caption := AStatus.LastError;
      FreeAndNil(FListener);
    end;
  end;

  StartAction.Enabled := not Assigned(FListener);
  StopAction.Enabled := Assigned(FListener) and not FListener.ShouldStop;
  ListenPortEdit.Enabled := StartAction.Enabled;
  ModeCombo.Enabled := StartAction.Enabled;
  ModeComboChange(nil);
  RefreshTimer.Enabled := Assigned(FListener);
  if not Assigned(FListener) then
  begin
    ReservedEdit.Clear;
    EndpointLabel.Caption := '监听状态：已停止';
    TunnelLabel.Caption := 'VPN 状态：未连接';
    Exit;
  end;
  if ReservedEdit.Text <> AStatus.ReservedAddress then
    ReservedEdit.Text := AStatus.ReservedAddress;
  if FListener.ShouldStop then
    EndpointLabel.Caption := '监听状态：正在停止'
  else if AStatus.Port = 0 then
    EndpointLabel.Caption := '监听状态：正在启动'
  else
    EndpointLabel.Caption := Format('监听地址：127.0.0.1:%d', [AStatus.Port]);
  if AStatus.TunnelReady then
  begin
    TunnelLabel.Caption := 'VPN 状态：Wintun 已就绪';
    if ModeCombo.ItemIndex = Ord(lmGateway) then
      TunnelLabel.Caption := TunnelLabel.Caption + '，Proxy ARP 已启用';
  end
  else if AStatus.ControllerPort <> 0 then
    TunnelLabel.Caption := Format('VPN 状态：本机 Netel 端口 %d 已认证', [AStatus.ControllerPort])
  else
    TunnelLabel.Caption := 'VPN 状态：等待本机 Netel';
end;

end.
