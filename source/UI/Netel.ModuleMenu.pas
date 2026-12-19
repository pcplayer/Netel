unit Netel.ModuleMenu;

interface

uses
  System.Classes, Vcl.Controls, Vcl.Forms, Daisy.VCL.Button, Daisy.Navigation;

type
  TNetelModuleMenu = class(TFrame)
    FirstButton, SecondButton, ThirdButton, PopupButton: TDaisyButton;
    procedure Choose(ASender: TObject);
  public
    OnChoose: TDaisyItemClickEvent;
    procedure ChooseItem(AIndex: Integer);
    procedure SelectItem(AIndex: Integer);
  end;

implementation

uses
  Netel.Navigation;

{$R *.dfm}

{作用：接收按钮点击。使用位置：二级菜单按钮。
 实现方法：按按钮 Tag 选中条目。写入时间：2026-12-04 16:00。}
procedure TNetelModuleMenu.Choose(ASender: TObject);
begin
  ChooseItem(TControl(ASender).Tag);
end;

{作用：切换二级条目。使用位置：菜单按钮及程序跳转。
 实现方法：先更新本 Frame 的选中状态，再发送业务页选择。写入时间：2026-12-06 21:08。}
procedure TNetelModuleMenu.ChooseItem(AIndex: Integer);
begin
  SelectItem(AIndex);
  if Assigned(OnChoose) then
    OnChoose(Self, AIndex);
end;

{作用：标记当前页面。使用位置：本 Frame 的条目选择。
 实现方法：用公共过程更新导航按钮颜色。写入时间：2026-12-04 16:00。}
procedure TNetelModuleMenu.SelectItem(AIndex: Integer);
begin
  SelectMenuButton([FirstButton, SecondButton, ThirdButton], AIndex);
end;

initialization
  RegisterClass(TNetelModuleMenu);

end.
