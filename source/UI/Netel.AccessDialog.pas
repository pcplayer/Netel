unit Netel.AccessDialog;

interface

uses
  System.Classes, System.UITypes, Vcl.Forms, Vcl.ActnList, Vcl.StdCtrls, Daisy.VCL.Button,
  Daisy.VCL.Select, Daisy.VCL.Table, Daisy.VCL.TextInput, Netel.Accounts;

type
  TAccessDialog = class(TForm)
    GroupSelect: TDaisySelect;
    GroupName: TDaisyTextInput;
    Tip: TLabel;
    Choices: TDaisyTable;
    SaveButton, DeleteButton, CancelButton: TDaisyButton;
    Commands: TActionList;
    SaveAction, DeleteAction, CancelAction: TAction;
    procedure ChangeGroup(ASender: TObject);
    procedure Confirm(ASender: TObject);
    procedure Cancel(ASender: TObject);
  private
    FGroups: TArray<TAccessGroup>;
    FChoices: TArray<string>;
    FManager: Boolean;
    procedure AddChoice(const AId, AName: string);
    procedure CheckIds(const AIds: TArray<string>);
    function CheckedIds: TArray<string>;
  public
    function Edit(const AGroups: TArray<TAccessGroup>; const AContacts: TArray<TAccountContact>;
      const AOwner: string; AManager: Boolean; out AGroup: TAccessGroup): TModalResult;
  end;

implementation

uses
  System.SysUtils, Vcl.Dialogs, Daisy.Tables;

{$R *.dfm}

{作用：增加候选行。使用位置：群组成员选择。
 实现方法：显示名称并单独保留稳定标识。写入时间：2026-12-29 20:24。}
procedure TAccessDialog.AddChoice(const AId, AName: string);
var
  ARow: TDaisyTableRow;
begin
  ARow := Choices.Rows.Add;
  ARow.Cells.Add('');
  ARow.Cells.Add(AName);
  FChoices := FChoices + [AId];
end;

{作用：恢复勾选。使用位置：选择已有群组。
 实现方法：按标识匹配当前可用行。写入时间：2026-12-29 20:24。}
procedure TAccessDialog.CheckIds(const AIds: TArray<string>);
var
  AIndex: Integer;
  AId: string;
begin
  for AIndex := 0 to High(FChoices) do
  begin
    Choices.Rows[AIndex].Checked := False;
    for AId in AIds do
      if FChoices[AIndex] = AId then
        Choices.Rows[AIndex].Checked := True;
  end;
end;

{作用：收集选择。使用位置：确认并返回草稿。
 实现方法：只返回勾选行的标识。写入时间：2026-12-29 20:24。}
function TAccessDialog.CheckedIds: TArray<string>;
var
  AIndex: Integer;
begin
  Result := nil;
  for AIndex := 0 to High(FChoices) do
    if Choices.Rows[AIndex].Checked then
      Result := Result + [FChoices[AIndex]];
end;

{作用：显示成员。使用位置：群组切换。
 实现方法：首项留给新建，其余按快照下标读取。写入时间：2026-12-29 20:24。}
procedure TAccessDialog.ChangeGroup(ASender: TObject);
var
  AIndex: Integer;
begin
  AIndex := GroupSelect.ItemIndex - Ord(FManager);
  DeleteAction.Enabled := FManager and (AIndex >= 0);
  if (AIndex >= 0) and (AIndex < Length(FGroups)) then
  begin
    GroupName.Text := FGroups[AIndex].Name;
    CheckIds(FGroups[AIndex].Members);
  end
  else
  begin
    GroupName.Clear;
    CheckIds(nil);
  end;
end;

{作用：编辑群组或查看同步结果。使用位置：我的账号。
 实现方法：主控返回单组变更，其他设备只读。写入时间：2026-12-29 20:24。}
function TAccessDialog.Edit(const AGroups: TArray<TAccessGroup>; const AContacts: TArray<TAccountContact>;
  const AOwner: string; AManager: Boolean; out AGroup: TAccessGroup): TModalResult;
var
  AItem: TAccessGroup;
  AContact: TAccountContact;
begin
  FGroups := AGroups;
  FManager := AManager;
  Choices.Rows.Clear;
  for AContact in AContacts do
    if AContact.Active and (AContact.Id <> AOwner) then
      AddChoice(AContact.Id, AContact.Name + '   ' + AContact.Id);
  if FManager then
    GroupSelect.Items.Add('＋ 新建群组')
  else
    Tip.Caption := '同步自主控设备。请在主控设备上修改群组。';
  for AItem in AGroups do
    GroupSelect.Items.Add(AItem.Name);
  if GroupSelect.Items.Count > 0 then
    GroupSelect.ItemIndex := 0;
  ChangeGroup(nil);
  GroupName.Enabled := FManager;
  Choices.Enabled := FManager;
  DeleteButton.Visible := FManager;
  SaveButton.Visible := FManager;
  Result := ShowModal;
  if FManager and (Result in [mrOk, mrYes]) then
  begin
    if GroupSelect.ItemIndex > 0 then
      AGroup.Id := FGroups[GroupSelect.ItemIndex - 1].Id;
    AGroup.Name := Trim(GroupName.Text);
    AGroup.Members := CheckedIds;
  end;
end;

{作用：确认编辑。使用位置：保存或删除按钮。
 实现方法：删除前展示已保存名称及授权影响。写入时间：2026-12-29 20:24。}
procedure TAccessDialog.Confirm(ASender: TObject);
begin
  if ASender = DeleteAction then
  begin
    if FManager and (GroupSelect.ItemIndex > 0) and
      (MessageDlg('删除「' + FGroups[GroupSelect.ItemIndex - 1].Name +
      '」并撤销各设备上对此组的授权？好友、文章和文件将保留。', mtConfirmation, [mbYes, mbNo], 0) = mrYes) then
      ModalResult := mrYes;
    Exit;
  end;
  if FManager and (Trim(GroupName.Text) = '') then
    MessageDlg('请输入群组名称', mtInformation, [mbOK], 0)
  else
    ModalResult := mrOk;
end;

{作用：取消操作。使用位置：取消或 Esc。
 实现方法：关闭且不提交。写入时间：2026-12-29 20:24。}
procedure TAccessDialog.Cancel(ASender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
