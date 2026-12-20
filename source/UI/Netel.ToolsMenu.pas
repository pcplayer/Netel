unit Netel.ToolsMenu;

interface

uses
  System.Classes, Vcl.Controls, Vcl.Forms, Vcl.ActnList, Daisy.VCL.Button, Daisy.Navigation,
  System.Actions, Daisy.VCL.Control;

const
  TOOL_WORKING_PARAMETERS = 4;
  TOOL_UNATTENDED_DESKTOP = 5;
  TOOL_VPN_ACCESS = 6;

type
  TNetelToolsMenu = class(TFrame)
    ProfileButton, ParametersButton, StableButton, PeerDatabaseButton: TDaisyButton;
    WorkingParametersButton, UnattendedButton, VpnAccessButton: TDaisyButton;
    ToolActions: TActionList;
    ProfileAction, ParametersAction, WorkingParametersAction: TAction;
    StableAction, PeerDatabaseAction, UnattendedAction, VpnAccessAction: TAction;
    procedure ChooseActionExecute(ASender: TObject);
  public
    OnChoose: TDaisyItemClickEvent;
    procedure ChooseItem(AIndex: Integer);
    procedure SelectItem(AIndex: Integer);
  end;

implementation

uses
  Netel.Navigation;

{$R *.dfm}

{作用：转发设置菜单动作。使用位置：设置菜单的 OnExecute。
 实现方法：把动作的页号交给菜单导航方法。写入时间：2026-12-10 23:13。}
procedure TNetelToolsMenu.ChooseActionExecute(ASender: TObject);
begin
  ChooseItem(TAction(ASender).Tag);
end;

{作用：切换二级条目。使用位置：菜单按钮及程序跳转。
 实现方法：先更新本 Frame 的选中状态，再发送业务页选择。写入时间：2026-12-06 21:08。}
procedure TNetelToolsMenu.ChooseItem(AIndex: Integer);
begin
  SelectItem(AIndex);
  if Assigned(OnChoose) then
    OnChoose(Self, AIndex);
end;

{作用：标记当前页面。使用位置：本 Frame 的条目选择。
 实现方法：用公共过程更新导航按钮颜色。写入时间：2026-12-04 16:00。}
procedure TNetelToolsMenu.SelectItem(AIndex: Integer);
begin
  SelectMenuButton([ProfileButton, ParametersButton, WorkingParametersButton,
    StableButton, PeerDatabaseButton, UnattendedButton, VpnAccessButton], AIndex);
end;

initialization
  RegisterClass(TNetelToolsMenu);

end.
