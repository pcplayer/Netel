unit Netel.Navigation;

interface

uses
  System.Classes, System.Types, Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls,
  Daisy.VCL.IconButton, Daisy.Theme, Daisy.SVG,
  Daisy.VCL.Button, Daisy.Navigation;

type
  TNetelNavButton = class(TDaisyCircleButton)
  private
    FIconLayers: TDaisySVGLayers;
  protected
    procedure Loaded; override;
    procedure DrawContent(const AColors: TDaisyColors; const ARect: TRect); override;
  end;

  TNetelNavigation = class(TFrame)
    AvatarImage: TImage;
    MessagesButton, ContactsButton, FilesButton, BlogButton, ToolsButton: TNetelNavButton;
    procedure Navigate(ASender: TObject);
    procedure RepaintBackground(ASender: TObject);
  public
    OnNavigate: TDaisyItemClickEvent;
    procedure SelectModule(AIndex: Integer);
  end;

procedure SelectMenuButton(const AButtons: array of TDaisyButton; AIndex: Integer);

implementation

uses
  Winapi.Windows;

{$R *.dfm}

{作用：载入导航图标。使用位置：导航 Frame 的 DFM 加载完成时。
 实现方法：解析按钮内嵌的 SVG 并保留分层描边数据。写入时间：2026-12-07 00:24。}
procedure TNetelNavButton.Loaded;
begin
  inherited Loaded;
  FIconLayers := TDaisySVG.Layers(SVG.Text);
end;

{作用：绘制主导航图标。使用位置：DaisyUI 导航按钮绘制内容时。
 实现方法：居中绘制按 DPI 缩放的 SVG，并使用当前按钮前景色。写入时间：2026-12-07 00:24。}
procedure TNetelNavButton.DrawContent(const AColors: TDaisyColors; const ARect: TRect);
const
  ICON_SIZE = 24;
var
  ASize, ALeft, ATop: Integer;
begin
  ASize := ScaleValue(ICON_SIZE);
  ALeft := ARect.Left + (ARect.Width - ASize) div 2;
  ATop := ARect.Top + (ARect.Height - ASize) div 2;
  DrawSVGLayers(FIconLayers, RectF(ALeft, ATop, ALeft + ASize, ATop + ASize), AColors.Text);
end;

{作用：发送模块选择。使用位置：导航按钮。
 实现方法：把按钮标记交给主窗口。写入时间：2026-12-04 16:00。}
procedure TNetelNavigation.Navigate(ASender: TObject);
begin
  if Assigned(OnNavigate) then
    OnNavigate(Self, TControl(ASender).Tag);
end;

{作用：更新活动按钮。使用位置：主窗口路由。
 实现方法：用参考程序的绿色风格标记当前模块。写入时间：2026-12-04 16:00。}
procedure TNetelNavigation.SelectModule(AIndex: Integer);
var
  AIndexControl: Integer;
  AButton: TDaisyCircleButton;
begin
  for AIndexControl := 0 to ControlCount - 1 do
    if Controls[AIndexControl] is TDaisyCircleButton then
    begin
      AButton := TDaisyCircleButton(Controls[AIndexControl]);
      if AButton.Tag = AIndex then
        AButton.Variant := dvSuccess
      else
        AButton.Variant := dvNeutral;
    end;
end;

{作用：清除悬停底色。使用位置：导航按钮离开事件。
 实现方法：重绘导航背景及子按钮。写入时间：2026-12-04 16:00。}
procedure TNetelNavigation.RepaintBackground(ASender: TObject);
begin
  RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_ERASE or RDW_ALLCHILDREN);
end;

{作用：标记二级菜单的选中按钮。使用位置：各二级菜单 Frame。
 实现方法：比较同组按钮的 Tag 并更新颜色。写入时间：2026-12-06 21:08。}
procedure SelectMenuButton(const AButtons: array of TDaisyButton; AIndex: Integer);
var
  AButton: TDaisyButton;
begin
  for AButton in AButtons do
    if AButton.Tag = AIndex then
      AButton.Variant := dvSuccess
    else
      AButton.Variant := dvNeutral;
end;

initialization
  System.Classes.RegisterClass(TNetelNavButton);
  System.Classes.RegisterClass(TNetelNavigation);

end.
