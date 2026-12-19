unit P2P.BlogForm;

interface

uses
  System.Classes, System.Actions, Vcl.Forms, Vcl.ExtCtrls, Vcl.ActnList, Daisy.VCL.Button,
  P2P.CommWorker;

type
  TBlogForm = class(TForm)
    Navigation: TPanel;
    PageHost: TPanel;
    WriterButton, RemoteButton, SubscribersButton: TDaisyButton;
    PageActions: TActionList;
    WriterAction, RemoteAction, SubscribersAction: TAction;
    procedure ChoosePage(ASender: TObject);
  private
    FWorker: TCommWorker;
    FPages: array[0..2] of TFrame;
    FCurrentPage: TFrame;
    FSelection: Integer;
    procedure ActivatePage(AIndex: Integer);
    procedure LeaveCurrentPage;
  protected
    procedure DoHide; override;
  public
    procedure ShowFor(AWorker: TCommWorker);
  end;

implementation

uses
  System.SysUtils, Vcl.Controls, P2P.BlogPin, P2P.BlogWriterFrame, P2P.BlogRemoteFrame,
  P2P.BlogSubscribersFrame;

{$R *.dfm}

{作用：打开独立 Blog 窗口。使用位置：旧工程菜单入口。}
procedure TBlogForm.ShowFor(AWorker: TCommWorker);
begin
  FWorker := AWorker;
  Show;
  BringToFront;
  ActivatePage(FSelection);
end;

{作用：切换独立 Blog 窗口的业务页。使用位置：导航动作。}
procedure TBlogForm.ChoosePage(ASender: TObject);
begin
  ActivatePage((ASender as TAction).Tag);
end;

{作用：按需创建并置顶业务页。使用位置：独立窗口导航。}
procedure TBlogForm.ActivatePage(AIndex: Integer);
var
  APage: IBlogPage;
begin
  if not Assigned(FWorker) or (AIndex < Low(FPages)) or (AIndex > High(FPages)) then
    Exit;
  if not Assigned(FPages[AIndex]) then
  begin
    case AIndex of
      0: FPages[AIndex] := TBlogWriterFrame.Create(Self);
      1: FPages[AIndex] := TBlogRemoteFrame.Create(Self);
      2: FPages[AIndex] := TBlogSubscribersFrame.Create(Self);
    end;
    FPages[AIndex].Parent := PageHost;
    FPages[AIndex].Align := alClient;
  end;
  if FCurrentPage = FPages[AIndex] then
    Exit;
  LeaveCurrentPage;
  FSelection := AIndex;
  FCurrentPage := FPages[AIndex];
  FCurrentPage.BringToFront;
  FCurrentPage.Enabled := True;
  if Supports(FCurrentPage, IBlogPage, APage) then
    APage.EnterPage(FWorker);
end;

{作用：结束现行业务页交互。使用位置：窗口隐藏或换页。}
procedure TBlogForm.LeaveCurrentPage;
var
  APage: IBlogPage;
begin
  if not Assigned(FCurrentPage) then
    Exit;
  if Supports(FCurrentPage, IBlogPage, APage) then
    APage.LeavePage;
  FCurrentPage.Enabled := False;
  FCurrentPage := nil;
end;

{作用：隐藏独立窗口并结束本次浏览。使用位置：窗体隐藏。}
procedure TBlogForm.DoHide;
begin
  LeaveCurrentPage;
  inherited;
end;

end.
