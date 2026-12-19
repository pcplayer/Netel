unit Netel.SettingsPage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ValEdit, Vcl.ExtCtrls,
  Vcl.Dialogs, Daisy.VCL.Button, Daisy.VCL.TextInput, P2P.Application, P2P.Comm.Intf;

type
  TNetelAvatarSave = procedure(const AEncoded: string) of object;
  TNetelProfileSave = procedure(const AName, ASlogan: string) of object;
  TNetelParametersSave = procedure(const AOriginalText: string;
    const AChanges: TArray<string>) of object;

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
    FPath: string;
    FLoaded: Boolean;
    FSavePending: Boolean;
    FProfileLoaded: Boolean;
    FOriginalText: string;
    FOriginalValues: TStrings;
    FWorking: TWorkingParameters;
    procedure UpdateRuntimeRows;
    procedure ReadSettings;
    procedure SaveProfile;
  public
    OnSaveAvatar: TNetelAvatarSave;
    OnSaveProfile: TNetelProfileSave;
    OnSaveParameters: TNetelParametersSave;
    procedure SetAvatar(const AEncoded: string);
    procedure AvatarSaved(const AError: string);
    procedure SetProfile(const AName, ASlogan: string);
    procedure ProfileSaved(const AName, ASlogan, AError: string);
    procedure SyncVpnValues(const AOriginal, ASaved: string; const AChanges: TArray<string>);
    procedure ParametersSaved(const AChanges: TArray<string>; const ASavedText, AError: string;
      AH264Changes: Integer);
    destructor Destroy; override;
    procedure OpenFor(const APath: string; AShowProfile: Boolean);
    procedure OpenWorkingParameters(const APath: string; const AParameters: TWorkingParameters;
      const ADiscoveryServer: TPeerEndpoint);
    procedure RefreshWorkingParameters(const AParameters: TWorkingParameters;
      const ADiscoveryServer: TPeerEndpoint);
  end;

implementation

uses
  System.SysUtils, System.Rtti, System.IOUtils,
  Vcl.Grids, Winapi.Windows, P2P.Settings, Netel.Avatar;

{$R *.dfm}

const
{$IFDEF NETEL_NUMBERED_BUILD}
{$I NetelBuildNumber.inc}
{$ELSE}
  NETEL_BUILD_NUMBER = 0;
{$ENDIF}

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

{作用：初始化可编辑的个人资料。使用位置：首次收到本机快照。
 实现方法：加载一次，后续通讯视图刷新不覆盖草稿。写入时间：2026-12-04。}
procedure TNetelSettingsPage.SetProfile(const AName, ASlogan: string);
begin
  if FProfileLoaded or (AName = '') then
    Exit;
  FProfileLoaded := True;
  NameEdit.Text := AName;
  SloganEdit.Text := ASlogan;
  ProfileSaveButton.Enabled := True;
end;

{作用：提交名字和签名。使用位置：个人资料的保存按钮。
 实现方法：等数据库提交完成后才反馈成功。写入时间：2026-12-04。}
procedure TNetelSettingsPage.SaveProfile;
begin
  if not FProfileLoaded or not Assigned(OnSaveProfile) or not ProfileSaveButton.Enabled then
    Exit;
  ProfileSaveButton.Enabled := False;
  NameEdit.ReadOnly := True;
  SloganEdit.ReadOnly := True;
  ProfileStatus.Caption := '正在保存资料';
  try
    OnSaveProfile(Trim(NameEdit.Text), Trim(SloganEdit.Text));
  except
    on AError: Exception do
      ProfileSaved('', '', AError.Message);
  end;
end;

{作用：反馈资料保存结果。使用位置：Worker 回调或提交失败。
 实现方法：恢复编辑，失败时保留输入。写入时间：2026-12-04。}
procedure TNetelSettingsPage.ProfileSaved(const AName, ASlogan, AError: string);
begin
  NameEdit.ReadOnly := False;
  SloganEdit.ReadOnly := False;
  ProfileSaveButton.Enabled := True;
  if AError = '' then
  begin
    NameEdit.Text := AName;
    SloganEdit.Text := ASlogan;
    ProfileStatus.Caption := '资料已保存';
  end
  else
    ProfileStatus.Caption := AError;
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

{作用：更新参数表中的只读运行记录。使用位置：打开参数表及通讯快照首次就绪。
 实现方法：保留原来的编辑项，通过项目名更新版本与实际端口。写入时间：2026-12-10 21:55。}
procedure TNetelSettingsPage.UpdateRuntimeRows;
begin
  if FWorking.AppVersion = '' then
    Parameters.Values[NETEL_VERSION_KEY] := '尚未就绪'
  else
    Parameters.Values[NETEL_VERSION_KEY] := FWorking.AppVersion;
  if FWorking.BoundPort = 0 then
    Parameters.Values[ACTUAL_UDP_PORT_KEY] := '尚未就绪'
  else
    Parameters.Values[ACTUAL_UDP_PORT_KEY] := IntToStr(FWorking.BoundPort);
end;

{作用：读取可编辑参数。使用位置：首次打开和重新加载。
 实现方法：用现有参数对象解析配置并展示发布属性。写入时间：2026-12-04 16:00。}
procedure TNetelSettingsPage.ReadSettings;
var
  ASettings: TAppSettings;
  AContext: TRttiContext;
  AProperty: TRttiProperty;
begin
  FLoaded := False;
  SaveButton.Enabled := False;
  ASettings := TAppSettings.Create;
  AContext := TRttiContext.Create;
  try
    FOriginalText := TFile.ReadAllText(FPath, TEncoding.UTF8);
    ASettings.LoadFromFile(FPath, False);
    Parameters.Strings.Clear;
    for AProperty in TAppSettings.ConfigProperties(AContext) do
    begin
      Parameters.InsertRow(AProperty.Name, ASettings.ConfigValue(AProperty), True);
      Parameters.ItemProps[AProperty.Name].ReadOnly :=
        SameText(AProperty.Name, 'PeerId') or SameText(AProperty.Name, 'Name') or
        SameText(AProperty.Name, 'Slogan');
      if AProperty.Name = DESKTOP_H264_RATE_MODE_KEY then
      begin
        Parameters.ItemProps[AProperty.Name].EditStyle := esPickList;
        Parameters.ItemProps[AProperty.Name].PickList.Text :=
          DESKTOP_H264_RATE_CBR + sLineBreak + DESKTOP_H264_RATE_QVBR;
      end;
    end;
    Parameters.InsertRow(NETEL_VERSION_KEY, '', True);
    Parameters.ItemProps[NETEL_VERSION_KEY].ReadOnly := True;
    Parameters.InsertRow(ACTUAL_UDP_PORT_KEY, '', True);
    Parameters.ItemProps[ACTUAL_UDP_PORT_KEY].ReadOnly := True;
    UpdateRuntimeRows;
    if not Assigned(FOriginalValues) then
      FOriginalValues := TStringList.Create;
    FOriginalValues.Assign(Parameters.Strings);
    FLoaded := True;
    SaveButton.Enabled := True;
    StatusLabel.Caption := 'H.264 参数保存后在下一次编码生效。CBR 使用目标码率（kb/s），QVBR 使用目标质量（0～100）';
  finally
    AContext.Free;
    ASettings.Free;
  end;
end;

{作用：定位当前实例的配置。使用位置：工具菜单。
 实现方法：保留暂未保存的表格内容。写入时间：2026-12-04 16:00。}
procedure TNetelSettingsPage.OpenFor(const APath: string; AShowProfile: Boolean);
begin
  WorkingParametersPanel.Visible := False;
  ProfilePanel.Visible := AShowProfile;
  ParameterPanel.Visible := not AShowProfile;
  if FLoaded and SameFileName(FPath, APath) then
    Exit;
  if not SameFileName(FPath, APath) then
    FreeAndNil(FOriginalValues);
  FPath := APath;
  PathLabel.Caption := FPath;
  PathLabel.Hint := FPath;
  ReloadClick(Self);
end;

{作用：显示只读运行参数。使用位置：设置菜单。
 实现方法：切到专用面板并显示最近一次通讯快照。写入时间：2026-12-07 03:15。}
procedure TNetelSettingsPage.OpenWorkingParameters(const APath: string; const AParameters: TWorkingParameters;
  const ADiscoveryServer: TPeerEndpoint);
begin
  ProfilePanel.Visible := False;
  ParameterPanel.Visible := False;
  WorkingParametersPanel.Visible := True;
  WorkingConfigEdit.Text := APath;
  ProcessIdEdit.Text := UIntToStr(GetCurrentProcessId);
  RefreshWorkingParameters(AParameters, ADiscoveryServer);
end;

{作用：刷新当前工作参数。使用位置：打开面板和收到通讯快照时。
 实现方法：显示实际端口、启动配置及差异提示，等待首份有效快照。
 写入时间：2026-12-07 03:15。}
procedure TNetelSettingsPage.RefreshWorkingParameters(const AParameters: TWorkingParameters;
  const ADiscoveryServer: TPeerEndpoint);
begin
  if (FWorking.AppVersion <> AParameters.AppVersion) or (FWorking.BoundPort <> AParameters.BoundPort) then
  begin
    FWorking := AParameters;
    if FLoaded then
      UpdateRuntimeRows;
  end;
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

{作用：恢复磁盘参数。使用位置：工具设置页。
 实现方法：重新校验并显示文件中的值。写入时间：2026-12-04 16:00。}
procedure TNetelSettingsPage.ReloadClick(ASender: TObject);
begin
  if FSavePending then
    Exit;
  try
    ReadSettings;
  except
    on AError: Exception do
      StatusLabel.Caption := AError.Message;
  end;
end;

{作用：保存当前页的编辑。使用位置：设置页保存按钮。
 实现方法：只收集当前页已修改的键，成功后推进这些键的基线。写入时间：2026-12-04。}
procedure TNetelSettingsPage.SaveClick(ASender: TObject);
var
  AChanges: TStringList;
  AIndex: Integer;
  AKey, AValue: string;
begin
  if ASender = ProfileSaveButton then
  begin
    SaveProfile;
    Exit;
  end;
  if not FLoaded or FSavePending or not Assigned(OnSaveParameters) then
    Exit;
  AChanges := TStringList.Create;
  try
    try
      Parameters.EditorMode := False;
      for AIndex := 0 to Parameters.Strings.Count - 1 do
      begin
        AKey := Parameters.Strings.Names[AIndex];
        AValue := Parameters.Strings.ValueFromIndex[AIndex];
        if not Parameters.ItemProps[AKey].ReadOnly and (AValue <> FOriginalValues.Values[AKey]) then
          AChanges.Add(AKey + '=' + AValue);
      end;
      if AChanges.Count = 0 then
      begin
        StatusLabel.Caption := '没有需要保存的更改';
        Exit;
      end;
      FSavePending := True;
      SaveButton.Enabled := False;
      ReloadButton.Enabled := False;
      StatusLabel.Caption := '正在保存参数';
      OnSaveParameters(FOriginalText, AChanges.ToStringArray);
    except
      on AError: Exception do
        ParametersSaved(nil, '', AError.Message, 0);
    end;
  finally
    AChanges.Free;
  end;
end;

{作用：同步好友菜单保存的参数。使用位置：VPN 命令成功返回。
 实现方法：只刷新未编辑的键，保留其他草稿；旧基线冲突沿用原重载提示。
 写入时间：2026-12-11 10:09。}
procedure TNetelSettingsPage.SyncVpnValues(const AOriginal, ASaved: string;
  const AChanges: TArray<string>);
var
  ALine, AKey, AValue: string;
  ASeparator: Integer;
begin
  if not FLoaded or FSavePending or (FOriginalText <> AOriginal) then
    Exit;
  for ALine in AChanges do
  begin
    ASeparator := Pos('=', ALine);
    AKey := Copy(ALine, 1, ASeparator - 1);
    AValue := Copy(ALine, ASeparator + 1, MaxInt);
    if Parameters.Values[AKey] = FOriginalValues.Values[AKey] then
      Parameters.Values[AKey] := AValue;
    FOriginalValues.Values[AKey] := AValue;
  end;
  FOriginalText := ASaved;
end;

{作用：显示程序参数的保存结果。使用位置：通讯线程回复到达 VCL 后。
 实现方法：成功时推进编辑基线，按已保存的参数提示生效时间。写入时间：2026-12-10 13:28。}
procedure TNetelSettingsPage.ParametersSaved(const AChanges: TArray<string>;
  const ASavedText, AError: string; AH264Changes: Integer);
var
  AChange: string;
  ASeparator: Integer;
begin
  FSavePending := False;
  SaveButton.Enabled := FLoaded;
  ReloadButton.Enabled := True;
  if AError <> '' then
  begin
    StatusLabel.Caption := AError;
    Exit;
  end;
  FOriginalText := ASavedText;
  for AChange in AChanges do
  begin
    ASeparator := Pos('=', AChange);
    FOriginalValues.Values[Copy(AChange, 1, ASeparator - 1)] := Copy(AChange, ASeparator + 1, MaxInt);
  end;
  if (AH264Changes > 0) and (AH264Changes = Length(AChanges)) then
    StatusLabel.Caption := 'H.264 参数已保存，下一帧编码生效'
  else if AH264Changes > 0 then
    StatusLabel.Caption := 'H.264 参数在下一帧编码生效，其他参数下次启动生效'
  else
    StatusLabel.Caption := '已保存，下次启动 Netel 时生效';
end;

{作用：释放编辑基线。使用位置：窗口关闭。
 实现方法：销毁保存前的值列表。写入时间：2026-12-04 16:00。}
destructor TNetelSettingsPage.Destroy;
begin
  FOriginalValues.Free;
  inherited Destroy;
end;

initialization
  System.Classes.RegisterClass(TNetelSettingsPage);

end.
