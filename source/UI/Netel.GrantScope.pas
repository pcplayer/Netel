unit Netel.GrantScope;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ActnList, Daisy.VCL.Radio;

type
  TGrantRange = (grUnset, grPublic, grFriends, grGroups);

  TNetelGrantScope = class(TFrame)
    PublicOption, FriendsOption, GroupsOption: TDaisyRadio;
    Commands: TActionList;
    procedure OptionChanged(ASender: TObject);
  private
    FLoading: Boolean;
    FOnChange: TNotifyEvent;
    function GetValue: TGrantRange;
    procedure SetValue(AValue: TGrantRange);
  public
    property Value: TGrantRange read GetValue write SetValue;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

implementation

{$R *.dfm}

{作用：读取用户选定的对外范围。使用位置：共享与写作表单。
 实现方法：未选择时返回独立空状态，避免误授公开。写入时间：2026-12-30 01:30。}
function TNetelGrantScope.GetValue: TGrantRange;
begin
  if PublicOption.Checked then
    Exit(grPublic);
  if FriendsOption.Checked then
    Exit(grFriends);
  if GroupsOption.Checked then
    Exit(grGroups);
  Result := grUnset;
end;

{作用：回显范围。使用位置：载入分类和共享目录。
 实现方法：批量设置时不触发用户操作回调。写入时间：2026-12-30 01:30。}
procedure TNetelGrantScope.SetValue(AValue: TGrantRange);
begin
  FLoading := True;
  try
    PublicOption.Checked := AValue = grPublic;
    FriendsOption.Checked := AValue = grFriends;
    GroupsOption.Checked := AValue = grGroups;
  finally
    FLoading := False;
  end;
end;

{作用：通知范围变化。使用位置：鼠标选择或方向键切换。
 实现方法：只转发选中的那一项，忽略同组取消事件。写入时间：2026-12-30 01:30。}
procedure TNetelGrantScope.OptionChanged(ASender: TObject);
begin
  if not FLoading and TDaisyRadio(ASender).Checked and Assigned(FOnChange) then
    FOnChange(Self);
end;

initialization
  RegisterClass(TNetelGrantScope);

end.
