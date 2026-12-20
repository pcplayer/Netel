unit Netel.SettingsPage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ValEdit, Vcl.ExtCtrls,
  Vcl.Dialogs, Daisy.VCL.Button, Daisy.VCL.TextInput, P2P.Application, P2P.Comm.Intf,
  Vcl.Grids, Daisy.VCL.Control, P2P.Settings, P2P.Peer.Intf;

type
  TNetelAvatarSave = procedure(const AEncoded: string) of object;

  TNetelSettingsPage = class(TFrame)
    ProfilePanel, ParameterPanel, WorkingParametersPanel: TPanel;
    WorkingPortEdit, ConfiguredPortEdit, DiscoveryServerEdit: TDaisyTextInput;
    RelayServerEdit, DirectoryServiceEdit, ProcessIdEdit, WorkingConfigEdit: TDaisyTextInput;
    WorkingVersionEdit, WorkingRdpPortEdit: TDaisyTextInput;
    WorkingPortStatus: TLabel;
    AvatarImage: TImage;
    AvatarDialog: TOpenDialog;
    AvatarButton: TDaisyButton;
    AvatarStatus, ProfileStatus: TLabel;
    NameEdit, SloganEdit: TDaisyTextInput;
    ProfileSaveButton: TDaisyButton;
    PathLabel, StatusLabel: TLabel;
    Parameters: TValueListEditor;
    SaveButton, ReloadButton: TDaisyButton;
    procedure SaveClick(ASender: TObject);
    procedure ReloadClick(ASender: TObject);
    procedure ChangeAvatar(ASender: TObject);
  private
    FLoaded, FReady: Boolean;
    FEditor: TSettingsEditor;
    procedure ReadSettings;
    procedure DisplayParameters(const AValues: TArray<string>);
    function ProfileInput: TPeerProfile;
    procedure DisplayProfile(const AProfile: TPeerProfile);
    procedure SaveProfile;
  public
    OnSaveAvatar: TNetelAvatarSave;
    procedure SetAvatar(const AEncoded: string);
    procedure AvatarSaved(const AError: string);
    procedure RefreshProfile;
    procedure RefreshSavedParameters(const AOriginal, ASaved: TSettingsSnapshot);
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure OpenFor(AShowProfile: Boolean);
    procedure OpenWorkingParameters(const AParameters: TWorkingParameters;
      const ADiscoveryServer: TPeerEndpoint);
    procedure RefreshWorkingParameters(const AParameters: TWorkingParameters;
      const ADiscoveryServer: TPeerEndpoint);
  end;

implementation

uses
  System.SysUtils,
  Winapi.Windows, Netel.Avatar;

{$R *.dfm}

const
{$IFDEF NETEL_NUMBERED_BUILD}
{$I NetelBuildNumber.inc}
{$ELSE}
  NETEL_BUILD_NUMBER = 0;
{$ENDIF}

{作用：建立本页配置编辑入口。使用位置：主窗体创建设置页。
 实现方法：向共享配置取得独立的编辑对象。写入时间：2026-12-20 21:34。}
constructor TNetelSettingsPage.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FEditor := NetelSettings.CreateEditor;
end;

{作用：选择头像图片。使用位置：程序设置头像按钮。
 实现方法：取消时不提交，读取成功后经宿主提交资料块。写入时间：2026-12-04 22:00。}
procedure TNetelSettingsPage.ChangeAvatar(ASender: TObject);
var
  AEncoded: string;
begin
  if not Assigned(OnSaveAvatar) or not AvatarDialog.Execute then
    Exit;
  try
    AEncoded := ReadAvatarFile(AvatarDialog.FileName);
    AvatarButton.Enabled := False;
    AvatarStatus.Caption := '正在保存头像';
    OnSaveAvatar(AEncoded);
  except
    on AError: Exception do
      AvatarSaved(AError.Message);
  end;
end;

{作用：读取个人资料控件。使用位置：刷新及保存个人资料。
 实现方法：从输入框取得本次界面的值。写入时间：2026-12-20 21:34。}
function TNetelSettingsPage.ProfileInput: TPeerProfile;
begin
  Result.Name := NameEdit.Text;
  Result.Slogan := SloganEdit.Text;
end;

{作用：在界面显示个人资料。使用位置：刷新及保存个人资料。
 实现方法：将配置层返回的值填入文本框。写入时间：2026-12-20 21:34。}
procedure TNetelSettingsPage.DisplayProfile(const AProfile: TPeerProfile);
begin
  if NameEdit.Text <> AProfile.Name then
    NameEdit.Text := AProfile.Name;
  if SloganEdit.Text <> AProfile.Slogan then
    SloganEdit.Text := AProfile.Slogan;
end;

{作用：刷新本机文字资料。使用位置：通讯就绪和界面刷新。
 实现方法：显示编辑对象返回的资料值。写入时间：2026-12-04。}
procedure TNetelSettingsPage.RefreshProfile;
var
  AWasReady: Boolean;
begin
  AWasReady := FReady;
  DisplayProfile(FEditor.RefreshProfile(ProfileInput));
  FReady := True;
  ProfileSaveButton.Enabled := True;
  if not AWasReady and ParameterPanel.Visible and not FLoaded then
    ReloadClick(Self);
end;

{作用：提交名字和签名。使用位置：个人资料的保存按钮。
 实现方法：提交控件值并显示配置层返回的结果。写入时间：2026-12-04。}
procedure TNetelSettingsPage.SaveProfile;
var
  AProfile: TPeerProfile;
  AParameters: TArray<string>;
begin
  if not FReady then
    Exit;
  try
    AProfile := FEditor.SaveProfile(ProfileInput, Parameters.Strings.ToStringArray, AParameters);
    DisplayProfile(AProfile);
    DisplayParameters(AParameters);
    ProfileStatus.Caption := '资料已保存';
  except
    on AError: Exception do
      ProfileStatus.Caption := AError.Message;
  end;
end;

{作用：显示当前头像。使用位置：首次加载和资料快照。
 实现方法：与导航图像共用解码和默认图绘制。写入时间：2026-12-04 22:00。}
procedure TNetelSettingsPage.SetAvatar(const AEncoded: string);
begin
  DisplayAvatar(AvatarImage, AEncoded);
end;

{作用：显示保存结果。使用位置：Worker 完成后的 VCL 回调。
 实现方法：恢复按钮并显示结果。写入时间：2026-12-04 22:00。}
procedure TNetelSettingsPage.AvatarSaved(const AError: string);
begin
  AvatarButton.Enabled := True;
  if AError = '' then
    AvatarStatus.Caption := '头像已保存'
  else
    AvatarStatus.Caption := AError;
end;

{作用：显示共享对象的可编辑参数。使用位置：首次打开和重新加载。
 实现方法：取得编辑对象返回的值并填入表格。写入时间：2026-12-04 16:00。}
procedure TNetelSettingsPage.ReadSettings;
var
  AValues: TArray<string>;
begin
  AValues := FEditor.ReadParameters;
  Parameters.Strings.Clear;
  DisplayParameters(AValues);
  Parameters.ItemProps[DESKTOP_H264_RATE_MODE_KEY].EditStyle := esPickList;
  Parameters.ItemProps[DESKTOP_H264_RATE_MODE_KEY].PickList.Text :=
    DESKTOP_H264_RATE_CBR + sLineBreak + DESKTOP_H264_RATE_QVBR;
  FLoaded := True;
  SaveButton.Enabled := True;
  StatusLabel.Caption := '';
end;

{作用：将配置值填入参数表。使用位置：读取、保存及跨入口刷新。
 实现方法：将键值行映射到表格，现有行保留位置。写入时间：2026-12-20 21:34。}
procedure TNetelSettingsPage.DisplayParameters(const AValues: TArray<string>);
var
  ALine, AKey, AValue: string;
  ASeparator: Integer;
begin
  for ALine in AValues do
  begin
    ASeparator := Pos('=', ALine);
    AKey := Copy(ALine, 1, ASeparator - 1);
    AValue := Copy(ALine, ASeparator + 1, MaxInt);
    if (Parameters.Strings.IndexOfName(AKey) < 0) or (Parameters.Values[AKey] <> AValue) then
      Parameters.Values[AKey] := AValue;
  end;
end;

{作用：定位当前实例的配置。使用位置：工具菜单。
 实现方法：保留暂未保存的表格内容。写入时间：2026-12-04 16:00。}
procedure TNetelSettingsPage.OpenFor(AShowProfile: Boolean);
begin
  WorkingParametersPanel.Visible := False;
  ProfilePanel.Visible := AShowProfile;
  ParameterPanel.Visible := not AShowProfile;
  PathLabel.Caption := NetelSettings.FileName;
  PathLabel.Hint := PathLabel.Caption;
  if not AShowProfile and not FLoaded then
    ReloadClick(Self);
end;

{作用：显示只读运行参数。使用位置：设置菜单。
 实现方法：切到专用面板并显示最近一次通讯快照。写入时间：2026-12-07 03:15。}
procedure TNetelSettingsPage.OpenWorkingParameters(const AParameters: TWorkingParameters;
  const ADiscoveryServer: TPeerEndpoint);
begin
  ProfilePanel.Visible := False;
  ParameterPanel.Visible := False;
  WorkingParametersPanel.Visible := True;
  WorkingConfigEdit.Text := NetelSettings.FileName;
  ProcessIdEdit.Text := UIntToStr(GetCurrentProcessId);
  RefreshWorkingParameters(AParameters, ADiscoveryServer);
end;

{作用：刷新当前工作参数。使用位置：打开面板和收到通讯快照时。
 实现方法：显示实际端口、启动配置及差异提示，等待首份有效快照。
 写入时间：2026-12-07 03:15。}
procedure TNetelSettingsPage.RefreshWorkingParameters(const AParameters: TWorkingParameters;
  const ADiscoveryServer: TPeerEndpoint);
begin
  if not WorkingParametersPanel.Visible then
    Exit;
  WorkingVersionEdit.Text := AParameters.AppVersion;
  WorkingPortStatus.Visible := False;
  if AParameters.BoundPort = 0 then
  begin
    WorkingPortEdit.Text := '尚未就绪';
    WorkingVersionEdit.Text := '尚未就绪';
    WorkingRdpPortEdit.Text := '';
    ConfiguredPortEdit.Text := '';
    DiscoveryServerEdit.Text := '';
    RelayServerEdit.Text := '';
    DirectoryServiceEdit.Text := '';
    Exit;
  end;
  if AParameters.AppVersion <> '' then
    WorkingVersionEdit.Text := Format('%s (Build %d)', [AParameters.AppVersion, NETEL_BUILD_NUMBER]);
  WorkingPortEdit.Text := IntToStr(AParameters.BoundPort);
  ConfiguredPortEdit.Text := IntToStr(AParameters.ConfiguredPort);
  if AParameters.RdpListenPort = 0 then
    WorkingRdpPortEdit.Text := '自动分配'
  else
    WorkingRdpPortEdit.Text := IntToStr(AParameters.RdpListenPort);
  WorkingPortStatus.Visible := AParameters.BoundPort <> AParameters.ConfiguredPort;
  if ADiscoveryServer.IP = '' then
    DiscoveryServerEdit.Text := '未配置'
  else if AParameters.DiscoveryConnected then
    DiscoveryServerEdit.Text := Format('%s:%d（已连接）', [ADiscoveryServer.IP, ADiscoveryServer.Port])
  else
    DiscoveryServerEdit.Text := Format('%s:%d（尚未连接）', [ADiscoveryServer.IP, ADiscoveryServer.Port]);
  if AParameters.DirectoryServiceEnabled then
    DirectoryServiceEdit.Text := '已启用'
  else
    DirectoryServiceEdit.Text := '已关闭';
  if AParameters.RelayServerEnabled then
    RelayServerEdit.Text := '已启用'
  else
    RelayServerEdit.Text := '已关闭';
end;

{作用：恢复共享对象的当前参数。使用位置：首次打开及取消编辑。
 实现方法：调用本页读取方法，失败时保留原表格和草稿。写入时间：2026-12-04 16:00。}
procedure TNetelSettingsPage.ReloadClick(ASender: TObject);
begin
  if not FReady then
  begin
    StatusLabel.Caption := '通讯尚未就绪';
    Exit;
  end;
  try
    ReadSettings;
  except
    on AError: Exception do
      StatusLabel.Caption := AError.Message;
  end;
end;

{作用：保存当前页的编辑。使用位置：设置页保存按钮。
 实现方法：提交完整表格并显示保存结果。写入时间：2026-12-04。}
procedure TNetelSettingsPage.SaveClick(ASender: TObject);
var
  AValues: TArray<string>;
begin
  if ASender = ProfileSaveButton then
  begin
    SaveProfile;
    Exit;
  end;
  if not FLoaded then
    Exit;
  try
    Parameters.EditorMode := False;
    AValues := FEditor.SaveParameters(Parameters.Strings.ToStringArray);
    if Length(AValues) = 0 then
    begin
      StatusLabel.Caption := '没有需要保存的更改';
      Exit;
    end;
    DisplayParameters(AValues);
    RefreshProfile;
    StatusLabel.Caption := '已保存。UDP 绑定、本机身份、数据库等启动项在下次启动时使用新值。';
  except
    on AError: Exception do
      StatusLabel.Caption := AError.Message;
  end;
end;

{作用：刷新其他入口保存的参数。使用位置：VPN 参数保存成功。
 实现方法：提交当前控件值，显示编辑对象返回的结果。写入时间：2026-12-11 10:09。}
procedure TNetelSettingsPage.RefreshSavedParameters(const AOriginal, ASaved: TSettingsSnapshot);
begin
  DisplayParameters(FEditor.MergeParameters(AOriginal, ASaved, Parameters.Strings.ToStringArray));
end;

{作用：释放本页编辑对象。使用位置：设置页销毁。
 实现方法：由编辑对象管理自己的配置基线。写入时间：2026-12-04 16:00。}
destructor TNetelSettingsPage.Destroy;
begin
  FEditor.Free;
  inherited Destroy;
end;

initialization
  System.Classes.RegisterClass(TNetelSettingsPage);

end.
