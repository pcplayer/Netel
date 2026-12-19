unit Netel.Desktop.AccessPage;

interface

uses
  System.Classes, System.SysUtils, Vcl.Controls, Vcl.Forms, Vcl.ActnList, Vcl.ComCtrls, Vcl.StdCtrls,
  Daisy.VCL.Button, Daisy.VCL.CheckBox, Daisy.VCL.Select, Daisy.VCL.TextInput,
  P2P.Desktop.Access, P2P.Desktop.Grants;

type
  TGrantAction = (gaLoad, gaSave, gaRemove);
  TGrantCommand = procedure(AAction: TGrantAction; const AGrant: TDesktopAccessGrant) of object;

  TNetelDesktopAccessPage = class(TFrame)
    ScrollArea: TScrollBox;
    IntroLabel, StatusLabel: TLabel;
    GrantList: TListView;
    CandidateSelect, ScreenSelect: TDaisySelect;
    AllowAutomatic, AllowRdp: TDaisyCheckBox;
    DisplayEdit: TDaisyTextInput;
    AddButton, SaveButton, RemoveButton, DisplayButton: TDaisyButton;
    Actions: TActionList;
    AddAction, SaveAction, RemoveAction, DisplayAction: TAction;
    procedure AddActionExecute(ASender: TObject);
    procedure SaveActionExecute(ASender: TObject);
    procedure RemoveActionExecute(ASender: TObject);
    procedure DisplayActionExecute(ASender: TObject);
    procedure SelectGrant(ASender: TObject; AItem: TListItem; ASelected: Boolean);
    procedure UpdateEditor(ASender: TObject);
    procedure ArrangeViewport(ASender: TObject);
  private
    FRows: TArray<TDesktopGrantRow>;
    FCandidates: TArray<Integer>;
    FDisplayId: string;
    FBusy, FArranging: Boolean;
    FOnCommand: TGrantCommand;
    function SelectedIndex: Integer;
    function RowEditable(AIndex: Integer): Boolean;
    procedure ShowSelected;
    procedure ShowDisplay;
    procedure AddGrant;
    procedure SaveGrant;
    procedure RemoveGrant;
    procedure ChooseDisplay;
    procedure Submit(AAction: TGrantAction; const AGrant: TDesktopAccessGrant);
  public
    procedure Reload;
    procedure ApplyRows(const ARows: TArray<TDesktopGrantRow>; const APeer: TGUID; const AError: string);
    property OnCommand: TGrantCommand write FOnCommand;
  end;

implementation

uses
  System.DateUtils, System.Math, System.UITypes, Vcl.Dialogs, Netel.Desktop.DisplayDialog,
  P2P.Desktop.Displays;

{$R *.dfm}

{作用：按页面视口摆放固定控件。使用位置：设置页装载、窗口缩放或拖动分隔条。
 实现方法：窄视口中把按钮与其关联输入框依次放置，垂直滚动保持可达。
 写入时间：2026-12-10 23:15。}
procedure TNetelDesktopAccessPage.ArrangeViewport(ASender: TObject);
var
  AWidth, AInnerWidth, AMargin, ARightColumn, AScreenWidth, ADisplayLeft: Integer;

  {作用：设置单个控件的布局位置。使用位置：本页窄布局。
   实现方法：统一缩放垂直坐标，保留控件由 VCL 缩放过的高度。
   写入时间：2026-12-10 23:15。}
  procedure Place(AControl: TControl; AX, AY, AControlWidth: Integer);
  begin
    AControl.SetBounds(AX, ScaleValue(AY), AControlWidth, AControl.Height);
  end;

begin
  if FArranging or not Assigned(StatusLabel) then
    Exit;
  FArranging := True;
  try
    AWidth := ScrollArea.ClientWidth;
    AMargin := ScaleValue(18);
    AInnerWidth := AWidth - 2 * AMargin;
    if AInnerWidth <= 0 then
      Exit;
    ScrollArea.VertScrollBar.Position := 0;
    IntroLabel.Width := AInnerWidth;
    StatusLabel.Width := AInnerWidth;
    GrantList.Width := AInnerWidth;
    ARightColumn := AWidth - AMargin - AddButton.Width;
    if AWidth < ScaleValue(460) then
    begin
      IntroLabel.Height := ScaleValue(48);
      Place(CandidateSelect, AMargin, 68, AInnerWidth);
      Place(AddButton, AMargin, 112, AddButton.Width);
      Place(GrantList, AMargin, 162, AInnerWidth);
      Place(AllowAutomatic, AMargin, 328, AInnerWidth);
      Place(AllowRdp, AMargin, 362, AInnerWidth);
      Place(ScreenSelect, AMargin, 398, AInnerWidth);
      Place(DisplayEdit, AMargin, 462, AInnerWidth);
      Place(DisplayButton, AMargin, 533, DisplayButton.Width);
      Place(SaveButton, AMargin, 585, SaveButton.Width);
      Place(RemoveButton, AMargin, 632, RemoveButton.Width);
      Place(StatusLabel, AMargin, 682, AInnerWidth);
    end
    else
    begin
      IntroLabel.Height := ScaleValue(38);
      Place(CandidateSelect, AMargin, 59, ARightColumn - AMargin - ScaleValue(16));
      Place(AddButton, ARightColumn, 59, AddButton.Width);
      Place(GrantList, AMargin, 110, AInnerWidth);
      Place(AllowAutomatic, AMargin, 277, ScaleValue(190));
      Place(AllowRdp, ScaleValue(222), 277, AWidth - ScaleValue(222) - AMargin);
      AScreenWidth := Min(ScaleValue(204), AWidth - ScaleValue(310));
      ADisplayLeft := AMargin + AScreenWidth + ScaleValue(14);
      Place(ScreenSelect, AMargin, 317, AScreenWidth);
      Place(DisplayEdit, ADisplayLeft, 317, ARightColumn - ADisplayLeft - ScaleValue(16));
      Place(DisplayButton, ARightColumn, 333, DisplayButton.Width);
      Place(SaveButton, AMargin, 388, SaveButton.Width);
      Place(RemoveButton, ScaleValue(166), 388, RemoveButton.Width);
      Place(StatusLabel, AMargin, 438, AInnerWidth);
    end;
  finally
    FArranging := False;
  end;
end;

{作用：取得表中选中条目。使用位置：编辑和移除规则。
 实现方法：用条目中保存的快照索引定位。写入时间：2026-12-10 22:12。}
function TNetelDesktopAccessPage.SelectedIndex: Integer;
begin
  if not Assigned(GrantList.Selected) then
    Exit(-1);
  Result := NativeInt(GrantList.Selected.Data) - 1;
end;

{作用：识别仍可编辑的已认证好友。使用位置：启用编辑控件。
 实现方法：核对快照内的当前固定公钥与规则公钥。写入时间：2026-12-10 22:12。}
function TNetelDesktopAccessPage.RowEditable(AIndex: Integer): Boolean;
begin
  Result := (AIndex >= 0) and (FRows[AIndex].VerifiedKey <> '') and
    (FRows[AIndex].VerifiedKey = FRows[AIndex].Grant.PublicKey);
end;

{作用：提交设置操作。使用位置：页面打开及按钮动作。
 实现方法：等待通讯线程结果时停用其他写入。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.Submit(AAction: TGrantAction; const AGrant: TDesktopAccessGrant);
begin
  if FBusy or not Assigned(FOnCommand) then
    Exit;
  FBusy := True;
  StatusLabel.Caption := '正在处理…';
  UpdateEditor(Self);
  try
    FOnCommand(AAction, AGrant);
  except
    on AError: Exception do
      ApplyRows(nil, AGrant.PeerId, AError.Message);
  end;
end;

{作用：重新读取规则及好友选项。使用位置：进入设置页。
 实现方法：在通讯线程读取快照，本机保留当前选中人。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.Reload;
var
  AGrant: TDesktopAccessGrant;
  AIndex: Integer;
begin
  ArrangeViewport(Self);
  AGrant := Default(TDesktopAccessGrant);
  AIndex := SelectedIndex;
  if AIndex >= 0 then
    AGrant.PeerId := FRows[AIndex].PeerId;
  Submit(gaLoad, AGrant);
end;

{作用：呈现规则表和可添加的认证好友。使用位置：收到通讯线程快照。
 实现方法：表格保留选中 Peer，候选项只包含尚未登记的固定身份。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.ApplyRows(const ARows: TArray<TDesktopGrantRow>;
  const APeer: TGUID; const AError: string);
var
  AIndex: Integer;
  ARow: TDesktopGrantRow;
  AItem, ASelected: TListItem;
  AName: string;
begin
  if AError <> '' then
  begin
    FBusy := False;
    StatusLabel.Caption := AError;
    UpdateEditor(Self);
    Exit;
  end;
  FBusy := True;
  FRows := ARows;
  FCandidates := nil;
  ASelected := nil;
  GrantList.Items.BeginUpdate;
  CandidateSelect.Items.BeginUpdate;
  try
    GrantList.Items.Clear;
    CandidateSelect.Items.Clear;
    for AIndex := 0 to High(FRows) do
    begin
      ARow := FRows[AIndex];
      AName := ARow.Name;
      if AName = '' then
        AName := GUIDToString(ARow.PeerId);
      if not ARow.Saved then
      begin
        CandidateSelect.Items.Add(AName + ' · ' + GUIDToString(ARow.PeerId));
        FCandidates := FCandidates + [AIndex];
        Continue;
      end;
      AItem := GrantList.Items.Add;
      AItem.Caption := AName;
      AItem.Data := Pointer(NativeInt(AIndex + 1));
      if not RowEditable(AIndex) then
        AItem.SubItems.Add('身份失效')
      else if ARow.Grant.Disabled then
        AItem.SubItems.Add('关闭')
      else if (ARow.Grant.ExpiresUtc <> 0) and
        (ARow.Grant.ExpiresUtc <= TTimeZone.Local.ToUniversalTime(Now)) then
        AItem.SubItems.Add('已过期')
      else
        AItem.SubItems.Add('启用');
      if ARow.Grant.DisplayId = '' then
        AItem.SubItems.Add('无')
      else if ARow.Grant.Mode = damControl then
        AItem.SubItems.Add('观看和控制')
      else
        AItem.SubItems.Add('仅观看');
      if ARow.Grant.Rdp then
        AItem.SubItems.Add('允许')
      else
        AItem.SubItems.Add('无');
      if IsEqualGUID(ARow.PeerId, APeer) then
        ASelected := AItem;
    end;
    if not Assigned(ASelected) and (GrantList.Items.Count > 0) then
      ASelected := GrantList.Items[0];
    GrantList.Selected := ASelected;
    if Length(FCandidates) > 0 then
      CandidateSelect.ItemIndex := 0;
  finally
    CandidateSelect.Items.EndUpdate;
    GrantList.Items.EndUpdate;
    FBusy := False;
  end;
  StatusLabel.Caption := '';
  ShowSelected;
end;

{作用：显示选中规则的当前值。使用位置：选中表格或刷新页面。
 实现方法：把选项和显示器绑定填回编辑区。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.ShowSelected;
var
  AIndex: Integer;
  AGrant: TDesktopAccessGrant;
begin
  AGrant := Default(TDesktopAccessGrant);
  AGrant.Disabled := True;
  AIndex := SelectedIndex;
  if AIndex >= 0 then
    AGrant := FRows[AIndex].Grant;
  FDisplayId := AGrant.DisplayId;
  AllowAutomatic.Checked := not AGrant.Disabled;
  AllowRdp.Checked := AGrant.Rdp;
  ScreenSelect.ItemIndex := 0;
  if FDisplayId <> '' then
    ScreenSelect.ItemIndex := Ord(AGrant.Mode) + 1;
  ShowDisplay;
  UpdateEditor(Self);
end;

{作用：读取选中行。使用位置：设置表选择事件。
 实现方法：忽略正在应用快照的选择变化。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.SelectGrant(ASender: TObject; AItem: TListItem; ASelected: Boolean);
begin
  if not FBusy then
    ShowSelected;
end;

{作用：同步编辑区与可用动作。使用位置：条目、候选和权限变化。
 实现方法：只让公钥仍匹配的好友编辑，失效记录仍可移除。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.UpdateEditor(ASender: TObject);
var
  AIndex: Integer;
  ACanEdit: Boolean;
begin
  AIndex := SelectedIndex;
  ACanEdit := not FBusy and RowEditable(AIndex);
  GrantList.Enabled := not FBusy;
  CandidateSelect.Enabled := not FBusy and (Length(FCandidates) > 0);
  AddAction.Enabled := CandidateSelect.Enabled and (CandidateSelect.ItemIndex >= 0);
  SaveAction.Enabled := ACanEdit;
  RemoveAction.Enabled := not FBusy and (AIndex >= 0);
  AllowAutomatic.Enabled := ACanEdit;
  AllowRdp.Enabled := ACanEdit;
  ScreenSelect.Enabled := ACanEdit;
  DisplayAction.Enabled := ACanEdit and (ScreenSelect.ItemIndex > 0);
end;

{作用：显示同屏授权选中的显示器。使用位置：切换或选定显示器。
 实现方法：从稳定设备标识查找显示名称并显示不可用状态。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.ShowDisplay;
var
  ADisplay: TDesktopDisplay;
begin
  if FDisplayId = '' then
    DisplayEdit.Text := '未选择'
  else if FindDesktopDisplay(FDisplayId, ADisplay) then
    DisplayEdit.Text := ADisplay.Name
  else
    DisplayEdit.Text := '已选显示器当前不可用';
end;

{作用：选定同屏授权显示器。使用位置：选择显示器动作。
 实现方法：复用本机预览对话框，只接受稳定设备标识。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.ChooseDisplay;
var
  ADialog: TNetelDesktopDisplayDialog;
  ADisplayId: string;
begin
  ADialog := TNetelDesktopDisplayDialog.Create(Self);
  try
    if ADialog.Choose('请选择同屏访问时允许观看的显示器。', True, ADisplayId) then
    begin
      FDisplayId := ADisplayId;
      ShowDisplay;
    end;
  finally
    ADialog.Free;
  end;
end;

{作用：将合格好友加入授权表。使用位置：添加动作。
 实现方法：默认关闭且不勾选任何访问方式。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.AddGrant;
var
  AGrant: TDesktopAccessGrant;
  AIndex: Integer;
begin
  if not AddAction.Enabled then
    Exit;
  AIndex := FCandidates[CandidateSelect.ItemIndex];
  AGrant := Default(TDesktopAccessGrant);
  AGrant.PeerId := FRows[AIndex].PeerId;
  AGrant.PublicKey := FRows[AIndex].VerifiedKey;
  AGrant.Disabled := True;
  Submit(gaSave, AGrant);
end;

{作用：保存选择的自动访问权限。使用位置：保存动作。
 实现方法：读取单行勾选和显示器，保留原有效期。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.SaveGrant;
var
  AGrant: TDesktopAccessGrant;
begin
  if not SaveAction.Enabled then
    Exit;
  AGrant := FRows[SelectedIndex].Grant;
  AGrant.Disabled := not AllowAutomatic.Checked;
  AGrant.Rdp := AllowRdp.Checked;
  AGrant.DisplayId := '';
  if ScreenSelect.ItemIndex > 0 then
  begin
    if (FDisplayId = '') and not AGrant.Disabled then
    begin
      ChooseDisplay;
      if FDisplayId = '' then
        Exit;
    end;
    AGrant.DisplayId := FDisplayId;
    AGrant.Mode := TDesktopAccessMode(ScreenSelect.ItemIndex - 1);
  end;
  Submit(gaSave, AGrant);
end;

{作用：移除选中的无人值守条目。使用位置：移除动作。
 实现方法：交给通讯线程同时撤销运行许可。写入时间：2026-12-10 22:12。}
procedure TNetelDesktopAccessPage.RemoveGrant;
begin
  if RemoveAction.Enabled and
    (MessageDlg('移除此好友的无人值守授权并结束相关访问？', mtConfirmation,
      [mbYes, mbNo], 0, mbNo) = mrYes) then
    Submit(gaRemove, FRows[SelectedIndex].Grant);
end;

{作用：执行添加好友的动作。使用位置：添加动作的 OnExecute。
 实现方法：调用页面的添加方法。写入时间：2026-12-10 23:13。}
procedure TNetelDesktopAccessPage.AddActionExecute(ASender: TObject);
begin
  AddGrant;
end;

{作用：执行保存权限的动作。使用位置：保存动作的 OnExecute。
 实现方法：调用页面的保存方法。写入时间：2026-12-10 23:13。}
procedure TNetelDesktopAccessPage.SaveActionExecute(ASender: TObject);
begin
  SaveGrant;
end;

{作用：执行移除好友授权的动作。使用位置：移除动作的 OnExecute。
 实现方法：调用页面的移除方法。写入时间：2026-12-10 23:13。}
procedure TNetelDesktopAccessPage.RemoveActionExecute(ASender: TObject);
begin
  RemoveGrant;
end;

{作用：执行选择显示器的动作。使用位置：显示器动作的 OnExecute。
 实现方法：调用页面的显示器选择方法。写入时间：2026-12-10 23:13。}
procedure TNetelDesktopAccessPage.DisplayActionExecute(ASender: TObject);
begin
  ChooseDisplay;
end;

end.
