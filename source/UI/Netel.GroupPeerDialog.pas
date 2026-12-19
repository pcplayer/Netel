unit Netel.GroupPeerDialog;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ActnList, Vcl.ExtCtrls, Daisy.VCL.Button,
  Daisy.VCL.Select, Daisy.VCL.TextInput;

type
  TNetelGroupPeerDialog = class(TForm)
    SearchPanel: TPanel;
    SearchEdit: TDaisyTextInput;
    PeerSelect: TDaisySelect;
    ConfirmButton: TDaisyButton;
    CancelButton: TDaisyButton;
    Actions: TActionList;
    ConfirmAction: TAction;
    CancelAction: TAction;
    procedure SearchChanged(ASender: TObject);
    procedure Confirm(ASender: TObject);
    procedure Cancel(ASender: TObject);
  private
    FLabels, FSearchNames: TArray<string>;
    FVisibleIndexes: TArray<Integer>;
  public
    function Choose(const ATitle: string; const ALabels, ASearchNames: TArray<string>): Integer;
  end;

implementation

uses
  System.SysUtils, System.StrUtils, System.UITypes;

{$R *.dfm}

{作用：显示候选人并返回所选索引。使用位置：群聊邀请和移除。
 实现方法：有搜索名称时启用搜索，按当前下拉项映射回原候选索引。
 写入时间：2026-12-07 13:11。}
function TNetelGroupPeerDialog.Choose(const ATitle: string;
  const ALabels, ASearchNames: TArray<string>): Integer;
begin
  Caption := ATitle;
  FLabels := ALabels;
  FSearchNames := ASearchNames;
  if Length(FSearchNames) = 0 then
  begin
    SearchPanel.Visible := False;
    ClientHeight := ClientHeight - SearchPanel.Height;
    ActiveControl := PeerSelect;
  end
  else
    ActiveControl := SearchEdit;
  SearchChanged(SearchEdit);
  Result := -1;
  if (ShowModal = mrOk) and (PeerSelect.ItemIndex >= 0) then
    Result := FVisibleIndexes[PeerSelect.ItemIndex];
end;

{作用：筛选邀请候选人。使用位置：搜索框内容变化或打开选择窗。
 实现方法：按原顺序匹配名称子串，保留仍匹配的选中项并记录原索引。
 写入时间：2026-12-07 13:29。}
procedure TNetelGroupPeerDialog.SearchChanged(ASender: TObject);
var
  AQuery: string;
  AIndex, ACount, APrevious, ASelected: Integer;
begin
  AQuery := Trim(SearchEdit.Text);
  APrevious := -1;
  if PeerSelect.ItemIndex >= 0 then
    APrevious := FVisibleIndexes[PeerSelect.ItemIndex];

  ACount := 0;
  ASelected := 0;
  SetLength(FVisibleIndexes, Length(FLabels));
  PeerSelect.Items.BeginUpdate;
  try
    PeerSelect.Items.Clear;
    for AIndex := 0 to High(FLabels) do
      if (Length(FSearchNames) = 0) or (AQuery = '') or
        ContainsText(FSearchNames[AIndex], AQuery) then
      begin
        if AIndex = APrevious then
          ASelected := ACount;
        PeerSelect.Items.Add(FLabels[AIndex]);
        FVisibleIndexes[ACount] := AIndex;
        Inc(ACount);
      end;
  finally
    PeerSelect.Items.EndUpdate;
  end;
  SetLength(FVisibleIndexes, ACount);

  if ACount > 0 then
    PeerSelect.ItemIndex := ASelected
  else
  begin
    PeerSelect.ItemIndex := -1;
    PeerSelect.Placeholder := '没有匹配的联系人';
  end;
  PeerSelect.Enabled := ACount > 0;
  ConfirmAction.Enabled := ACount > 0;
end;

{作用：确认群成员选择。使用位置：确定按钮的 Action。
 实现方法：有选中项时以 mrOk 关闭选择窗。写入时间：2026-12-07 13:11。}
procedure TNetelGroupPeerDialog.Confirm(ASender: TObject);
begin
  if PeerSelect.ItemIndex >= 0 then
    ModalResult := mrOk;
end;

{作用：取消群成员选择。使用位置：取消按钮的 Action。
 实现方法：以 mrCancel 关闭选择窗。写入时间：2026-12-07 13:11。}
procedure TNetelGroupPeerDialog.Cancel(ASender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
