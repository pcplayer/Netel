unit Netel.Vpn.AccessPage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.StdCtrls, Vcl.ComCtrls, Daisy.VCL.Button, Netel.Vpn.Bridge;

type
  TVpnGrantAction = (vgRefresh, vgAllow, vgRemove);
  TVpnGrantCommand = procedure(AAction: TVpnGrantAction; const ARow: TVpnGrantRow) of object;
  TNetelVpnAccessPage = class(TFrame)
    TitleLabel, NoteLabel, StatusLabel: TLabel;
    Friends: TListView;
    AllowButton, RemoveButton, RefreshButton: TDaisyButton;
    procedure Choose(ASender: TObject);
    procedure SelectFriend(ASender: TObject; AItem: TListItem; ASelected: Boolean);
  private
    FRows: TArray<TVpnGrantRow>;
    FBusy: Boolean;
  public
    OnCommand: TVpnGrantCommand;
    procedure ApplyRows(const ARows: TArray<TVpnGrantRow>; const APeer, AError: string);
  end;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.Dialogs;

{$R *.dfm}

{作用：限制授权操作。使用位置：选中好友和命令提交后。
 实现方法：按当前公钥及存储状态启用按钮。写入时间：2026-12-11 10:41。}
procedure TNetelVpnAccessPage.SelectFriend(ASender: TObject; AItem: TListItem; ASelected: Boolean);
var
  AIndex: Integer;
begin
  RefreshButton.Enabled := not FBusy;
  AllowButton.Enabled := False;
  RemoveButton.Enabled := False;
  if FBusy or not ASelected or not Assigned(AItem) then
    Exit;
  AIndex := AItem.Index;
  if (AIndex < 0) or (AIndex > High(FRows)) then
    Exit;
  RemoveButton.Enabled := FRows[AIndex].SavedKey <> '';
  AllowButton.Enabled := not RemoveButton.Enabled and (FRows[AIndex].Key <> '');
end;

{作用：请求授权表或修改一条权限。使用位置：设置页按钮。
 实现方法：按选中行固定公钥快照，确认后交给主窗口。写入时间：2026-12-11 10:41。}
procedure TNetelVpnAccessPage.Choose(ASender: TObject);
var
  AAction: TVpnGrantAction;
  ARow: TVpnGrantRow;
  AText: string;
begin
  if FBusy or not Assigned(OnCommand) then
    Exit;
  ARow := Default(TVpnGrantRow);
  AAction := vgRefresh;
  if ASender <> RefreshButton then
  begin
    if not Assigned(Friends.Selected) then
      Exit;
    ARow := FRows[Friends.Selected.Index];
    if ASender = AllowButton then
    begin
      AAction := vgAllow;
      AText := '允许该好友以后自动接入本机 VPN？';
    end
    else
    begin
      AAction := vgRemove;
      AText := '移除权限并结束该好友发起的 VPN 连接？';
    end;
    if MessageDlg(AText + sLineBreak + ARow.Name + sLineBreak + ARow.Peer,
      mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes then
      Exit;
  end;
  OnCommand(AAction, ARow);
  FBusy := True;
  SelectFriend(Self, nil, False);
end;

{作用：展示访问权限。使用位置：通讯线程返回主线程后。
 实现方法：按 GUID 恢复选择，区分未授权、公钥异常和已允许。写入时间：2026-12-11 10:41。}
procedure TNetelVpnAccessPage.ApplyRows(const ARows: TArray<TVpnGrantRow>; const APeer, AError: string);
var
  ARow: TVpnGrantRow;
  AItem: TListItem;
  AText: string;
begin
  FBusy := False;
  StatusLabel.Caption := AError;
  if AError = '' then
  begin
    Friends.Items.BeginUpdate;
    try
      Friends.Items.Clear;
      FRows := ARows;
      for ARow in FRows do
      begin
        AItem := Friends.Items.Add;
        AItem.Caption := ARow.Name;
        AText := '未允许';
        if ARow.Key = '' then
          AText := '身份未验证';
        if ARow.SavedKey <> '' then
          if ARow.Key = ARow.SavedKey then
            AText := '允许自动接入'
          else
            AText := '身份变更，需移除';
        AItem.SubItems.Add(AText);
        AItem.SubItems.Add(ARow.Peer);
        if ARow.Peer = APeer then
          AItem.Selected := True;
      end;
      if Length(FRows) = 0 then
        StatusLabel.Caption := '请先添加好友并验证身份。';
    finally
      Friends.Items.EndUpdate;
    end;
  end;
  SelectFriend(Self, Friends.Selected, Assigned(Friends.Selected));
end;

end.
