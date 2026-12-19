unit Netel.Vpn.Dialog;

interface

uses
  System.Classes, Vcl.Forms, Vcl.StdCtrls, Daisy.VCL.Button, Daisy.VCL.TextInput, P2P.Settings;

type
  TNetelVpnDialog = class(TForm)
    PeerLabel, LocalLabel, RemoteLabel, PortLabel, InfoLabel, IdentityLabel: TLabel;
    LocalEdit, RemoteEdit, PortEdit: TDaisyTextInput;
    ConfirmButton, CancelButton: TDaisyButton;
    procedure ConfirmClick(ASender: TObject);
    procedure CancelClick(ASender: TObject);
  private
    FParams: TNetelVpnParameters;
    FP2PPort: Word;
  public
    function Edit(const AName, APeer: string; AConnect: Boolean; AP2PPort: Word;
      var AParams: TNetelVpnParameters): Boolean;
  end;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.Dialogs, NetelV.Protocol, Netel.Vpn.Bridge;

{$R *.dfm}

{作用：展示选定好友和单条隧道参数。使用位置：联系人建立和配置 VPN。
 实现方法：保存编辑副本，确认前不改动运行配置。写入时间：2026-12-11 10:08。}
function TNetelVpnDialog.Edit(const AName, APeer: string; AConnect: Boolean; AP2PPort: Word;
  var AParams: TNetelVpnParameters): Boolean;
begin
  FP2PPort := AP2PPort;
  FParams := AParams;
  PeerLabel.Caption := AName;
  IdentityLabel.Caption := APeer;
  LocalEdit.Text := AParams.LocalIp;
  RemoteEdit.Text := AParams.PeerIp;
  PortEdit.Text := IntToStr(AParams.Port);
  if AConnect then
  begin
    Caption := '建立 VPN';
    ConfirmButton.Caption := '建立 VPN';
    InfoLabel.Caption := '两端启动 NetelV 监听，虚拟地址互换。' + sLineBreak +
      '对方须在「设置 → VPN 访问权限」允许本机接入。';
  end
  else
    InfoLabel.Caption := '请与对方互换虚拟 IP。保存仅更新参数，允许对方接入请到「设置 → VPN 访问权限」。';
  Result := ShowModal = mrOk;
  if Result then
    AParams := FParams;
end;

{作用：校验表单。使用位置：确认按钮。
 实现方法：检查十进制端口并复用桥的 IPv4 校验。写入时间：2026-12-11 10:08。}
procedure TNetelVpnDialog.ConfirmClick(ASender: TObject);
var
  ACheck: TNetelVStart;
begin
  FParams.LocalIp := Trim(LocalEdit.Text);
  FParams.PeerIp := Trim(RemoteEdit.Text);
  if not TryStrToInt(Trim(PortEdit.Text), FParams.Port) or
    (IntToStr(FParams.Port) <> Trim(PortEdit.Text)) or (FParams.Port < 1) or
    (FParams.Port > High(Word)) or (FParams.Port = FP2PPort) then
  begin
    MessageDlg('端口应为 1 至 65535 的整数，且不能与本机 P2P 端口相同。', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not ValidVpnEndpoints(FParams, FP2PPort, ACheck) then
  begin
    MessageDlg('请填写两个不同的私有 IPv4 地址。', mtWarning, [mbOK], 0);
    Exit;
  end;
  ModalResult := mrOk;
end;

{作用：放弃编辑。使用位置：取消按钮。
 实现方法：关闭模态窗并丢弃副本。写入时间：2026-12-11 10:08。}
procedure TNetelVpnDialog.CancelClick(ASender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
