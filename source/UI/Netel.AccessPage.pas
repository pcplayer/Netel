unit Netel.AccessPage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ActnList, Vcl.StdCtrls, Daisy.VCL.Button,
  Daisy.VCL.Select, Daisy.VCL.Table, Daisy.VCL.TextInput, Netel.Accounts, P2P.CommWorker;

type
  TAccessSnapshot = record
    Owner: string;
    Manager: Boolean;
    Groups: TArray<TAccessGroup>;
    Contacts: TArray<TAccountContact>;
  end;

  TNetelAccessPage = class(TFrame)
    Title, Tip: TLabel;
    GroupSelect: TDaisySelect;
    GroupName: TDaisyTextInput;
    Choices: TDaisyTable;
    SaveButton, DeleteButton, RefreshButton: TDaisyButton;
    Commands: TActionList;
    SaveAction, DeleteAction, RefreshAction: TAction;
    procedure ChangeGroup(ASender: TObject);
    procedure Confirm(ASender: TObject);
    procedure RefreshGroups(ASender: TObject);
  private
    FWorker: TCommWorker;
    FData: TAccessSnapshot;
    FIds: TArray<string>;
    FBusy: Boolean;
    FSerial: Integer;
    procedure SetBusy(AValue: Boolean);
    procedure Request(AAction: TAction; const ADraft: TAccessGroup);
  public
    procedure ShowFor(AWorker: TCommWorker);
    procedure Display(const AData: TAccessSnapshot; const ASelected: string);
  end;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.Dialogs, Daisy.Tables, Daisy.Widgets, P2P.Application;

{$R *.dfm}

{作用：限制编辑权限。使用位置：读取和提交前后。
 实现方法：按设备角色及选中项更新动作。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.SetBusy(AValue: Boolean);
begin
  FBusy := AValue;
  GroupSelect.Enabled := not FBusy and (GroupSelect.Items.Count > 0);
  GroupName.Enabled := not FBusy and FData.Manager;
  Choices.Enabled := not FBusy and (FData.Owner <> '');
  SaveAction.Visible := FData.Manager;
  DeleteAction.Visible := FData.Manager;
  SaveAction.Enabled := GroupName.Enabled;
  DeleteAction.Enabled := GroupName.Enabled and (GroupSelect.ItemIndex > 0);
  RefreshAction.Enabled := not FBusy;
end;

{作用：切换分组草稿。使用位置：选择器及快照加载。
 实现方法：按好友账号标识恢复勾选，主控首项留给新建。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.ChangeGroup(ASender: TObject);
var
  AGroup: TAccessGroup;
  AIndex: Integer;
  AId: string;
begin
  if FBusy then
    Exit;
  AIndex := GroupSelect.ItemIndex - Ord(FData.Manager);
  if (AIndex >= 0) and (AIndex < Length(FData.Groups)) then
    AGroup := FData.Groups[AIndex]
  else
    AGroup := Default(TAccessGroup);
  GroupName.Text := AGroup.Name;
  for AIndex := 0 to High(FIds) do
  begin
    Choices.Rows[AIndex].Cells[0] := '';
    Choices.Rows[AIndex].Checked := False;
    for AId in AGroup.Members do
      if AId = FIds[AIndex] then
      begin
        if FData.Manager then
          Choices.Rows[AIndex].Checked := True
        else
          Choices.Rows[AIndex].Cells[0] := '✓';
        Break;
      end;
  end;
  SetBusy(False);
end;

{作用：显示好友分组和成员。使用位置：通信结果回调。
 实现方法：重建有效好友行并按稳定组标识恢复选择。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.Display(const AData: TAccessSnapshot; const ASelected: string);
var
  AContact: TAccountContact;
  ARow: TDaisyTableRow;
  AGroup: TAccessGroup;
  AIndex: Integer;
begin
  SetBusy(True);
  FData := AData;
  FIds := nil;
  Choices.Rows.Clear;
  if FData.Manager then
    Choices.Columns[0].Kind := ckCheckbox
  else
    Choices.Columns[0].Kind := ckText;
  GroupSelect.ItemIndex := -1;
  GroupSelect.Items.Clear;
  if FData.Owner = '' then
    Tip.Caption := '请先在「我的身份」中创建或加入账号。'
  else if FData.Manager then
  begin
    GroupSelect.Items.Add('＋ 新建分组');
    Tip.Caption := '填写分组名称，勾选好友账号，保存后自动同步到其他设备。';
  end
  else
    Tip.Caption := '分组已从主控设备同步。请在主控设备上修改。';
  AIndex := 0;
  for AGroup in FData.Groups do
  begin
    if AGroup.Id = ASelected then
      AIndex := GroupSelect.Items.Count;
    GroupSelect.Items.Add(AGroup.Name);
  end;
  for AContact in FData.Contacts do
    if AContact.Active and (AContact.Id <> FData.Owner) then
    begin
      ARow := Choices.Rows.Add;
      ARow.Cells.Add('');
      ARow.Cells.Add(AContact.Name + '   ' + AContact.Id);
      FIds := FIds + [AContact.Id];
    end;
  if GroupSelect.Items.Count > 0 then
    GroupSelect.ItemIndex := AIndex;
  FBusy := False;
  ChangeGroup(nil);
end;

{作用：打开分组页。使用位置：主窗体联系人菜单。
 实现方法：清除上一账号内容并异步读取。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.ShowFor(AWorker: TCommWorker);
begin
  FWorker := AWorker;
  Inc(FSerial);
  Display(Default(TAccessSnapshot), '');
  RefreshGroups(nil);
end;

{作用：重载当前名单。使用位置：进入页面或刷新按钮。
 实现方法：按当前组标识重新查询。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.RefreshGroups(ASender: TObject);
var
  ADraft: TAccessGroup;
  AIndex: Integer;
begin
  ADraft := Default(TAccessGroup);
  AIndex := GroupSelect.ItemIndex - Ord(FData.Manager);
  if (AIndex >= 0) and (AIndex < Length(FData.Groups)) then
    ADraft.Id := FData.Groups[AIndex].Id;
  Request(RefreshAction, ADraft);
end;

{作用：提交分组变更。使用位置：保存或删除。
 实现方法：采集勾选的账号标识，删除前确认授权影响。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.Confirm(ASender: TObject);
var
  ADraft: TAccessGroup;
  AIndex: Integer;
begin
  if FBusy or not FData.Manager then
    Exit;
  ADraft := Default(TAccessGroup);
  if GroupSelect.ItemIndex > 0 then
    ADraft.Id := FData.Groups[GroupSelect.ItemIndex - 1].Id;
  if ASender = DeleteAction then
  begin
    if ADraft.Id = '' then
      Exit;
    if MessageDlg('删除分组「' + FData.Groups[GroupSelect.ItemIndex - 1].Name +
      '」并撤销该组的访问权限？', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
  end
  else
  begin
    ADraft.Name := Trim(GroupName.Text);
    for AIndex := 0 to High(FIds) do
      if Choices.Rows[AIndex].Checked then
        ADraft.Members := ADraft.Members + [FIds[AIndex]];
  end;
  Request(TAction(ASender), ADraft);
end;

{作用：调度分组操作。使用位置：打开、刷新及确认。
 实现方法：复制草稿到通信线程，提交后读取最新账号状态。写入时间：2026-12-30 00:19。}
procedure TNetelAccessPage.Request(AAction: TAction; const ADraft: TAccessGroup);
var
  AWorker: TCommWorker;
  AOwner: string;
  AGroup: TAccessGroup;
  ASave, ADelete: Boolean;
  ASerial: Integer;
begin
  if FBusy then
    Exit;
  AWorker := FWorker;
  if not Assigned(AWorker) or not AWorker.AcceptingCommands then
  begin
    Tip.Caption := '账号服务尚未启动，请稍后刷新。';
    Exit;
  end;
  AOwner := FData.Owner;
  AGroup := ADraft;
  ASave := AAction = SaveAction;
  ADelete := AAction = DeleteAction;
  ASerial := FSerial;
  SetBusy(True);
  Tip.Caption := '正在更新好友分组…';
  try
    AWorker.Submit(
      {作用：操作账号名单。使用位置：通信线程。
       实现方法：复用账号服务权限校验和设备同步。写入时间：2026-12-30 00:19。}
      procedure(const ACore: TP2PApplication)
      var
        AData: TAccessSnapshot;
        AErrorText, ASelected: string;
      begin
        AData := Default(TAccessSnapshot);
        ASelected := AGroup.Id;
        try
          if ACore.LocalAccountError <> '' then
            raise EInvalidOpException.Create(ACore.LocalAccountError);
          if not Assigned(ACore.Accounts) then
            raise EInvalidOpException.Create('本机账号服务尚未启动');
          if ASave then
            ASelected := ACore.Accounts.SaveAccessGroup(AOwner, AGroup)
          else if ADelete then
            ACore.Accounts.DeleteAccessGroup(AOwner, AGroup.Id);
          AData.Owner := ACore.Accounts.AccessOwner;
          if AData.Owner <> '' then
          begin
            AData.Manager := ACore.Accounts.IsManager;
            AData.Groups := ACore.Accounts.AccessGroups(True);
            AData.Contacts := ACore.Accounts.Contacts(False);
          end;
        except
          on AError: Exception do
            AErrorText := AError.Message;
        end;
        TThread.Queue(AWorker,
          {作用：更新分组页。使用位置：主线程回调。
           实现方法：忽略旧请求，错误时保留草稿。写入时间：2026-12-30 00:19。}
          procedure
          begin
            if ASerial <> FSerial then
              Exit;
            if AErrorText = '' then
            begin
              Display(AData, ASelected);
              if ASave then
                Tip.Caption := '分组已保存。'
              else if ADelete then
                Tip.Caption := '分组已删除。';
            end
            else
            begin
              SetBusy(False);
              Tip.Caption := AErrorText;
            end;
          end);
      end);
  except
    on AError: Exception do
    begin
      SetBusy(False);
      Tip.Caption := AError.Message;
    end;
  end;
end;

end.
