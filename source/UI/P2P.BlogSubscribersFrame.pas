unit P2P.BlogSubscribersFrame;

interface

uses
  System.Classes, System.Actions, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ActnList,
  Daisy.Tables, Daisy.VCL.Button, Daisy.VCL.Table, Daisy.VCL.TextInput,
  System.SysUtils, P2P.Blog.Intf, P2P.BlogPin, P2P.Comm.Intf, P2P.CommWorker;

type
  TBlogSubscribersFrame = class(TFrame, IBlogPage)
    SubscriberPanel: TPanel;
    SubscriberIdLabel: TLabel;
    SubscriberHint: TLabel;
    SubscriberId: TDaisyTextInput;
    BlockButton: TDaisyButton;
    UnblockButton: TDaisyButton;
    ReloadSubscribersButton: TDaisyButton;
    Subscribers: TDaisyTable;
    StatusLine: TLabel;
    PageActions: TActionList;
    BlockAction: TAction;
    UnblockAction: TAction;
    RefreshLocalAction: TAction;

    procedure PickSubscriber(ASender: TObject; ARow: Integer);
    procedure RefreshLocal(ASender: TObject);
    procedure Block(ASender: TObject);
    procedure Unblock(ASender: TObject);
    procedure UpdateActions(ASender: TObject);
  private
    FOutputPin: IBlogPagePin;
    FBusy: Boolean;
    procedure RequestLocal(AKind: TBlogPinKind; const AId: string = ''; ABlocked: Boolean = False);
    procedure Receive(const AData: ICommData);
  protected
    procedure Loaded; override;
  public
    procedure EnterPage(AWorker: TCommWorker);
    procedure LeavePage;
    destructor Destroy; override;
  end;

implementation

uses
  P2P.Blog.Data;

{$R *.dfm}

{作用：初始化空订阅表。使用位置：Frame 载入完成。
 实现方法：清除 DaisyTable 的示例行。写入时间：2026-12-05 17:10。}
procedure TBlogSubscribersFrame.Loaded;
begin
  inherited;
  Subscribers.Rows.Clear;
end;

{作用：把订阅行 Peer ID 放入管理输入框。使用位置：订阅列表选择。
 实现方法：设置唯一激活行，并使用该行的完整 GUID。写入时间：2026-12-01 16:34。}
procedure TBlogSubscribersFrame.PickSubscriber(ASender: TObject; ARow: Integer);
var
  AIndex: Integer;
begin
  for AIndex := 0 to Subscribers.Rows.Count - 1 do
    Subscribers.Rows[AIndex].Active := AIndex = ARow;
  SubscriberId.Text := Subscribers.Rows[ARow].Cells[0];
end;

{作用：刷新本机 Blog。使用位置：写作和管理动作。
 实现方法：经 PIN 请求本机分类、文章、订阅者及在线 Peer。写入时间：2026-12-01 16:34。}
procedure TBlogSubscribersFrame.RefreshLocal(ASender: TObject);
begin
  RequestLocal(blRefresh);
end;

{作用：屏蔽指定 Peer。使用位置：屏蔽动作。
 实现方法：通过 PIN 提交屏蔽设置。写入时间：2026-12-01 16:34。}
procedure TBlogSubscribersFrame.Block(ASender: TObject);
begin
  RequestLocal(blBlock, BlogId(Trim(SubscriberId.Text)), True);
end;

{作用：解除指定 Peer 的屏蔽。使用位置：解除屏蔽动作。
 实现方法：通过 PIN 更新该 Peer 的屏蔽标志。写入时间：2026-12-01 16:34。}
procedure TBlogSubscribersFrame.Unblock(ASender: TObject);
begin
  RequestLocal(blBlock, BlogId(Trim(SubscriberId.Text)), False);
end;

{作用：提交订阅者管理操作。使用位置：管理页 Action。
 实现方法：检查当前 PIN 和忙碌状态后发送请求。写入时间：2026-12-05 17:10（补注）。}
procedure TBlogSubscribersFrame.RequestLocal(AKind: TBlogPinKind; const AId: string;
  ABlocked: Boolean);
var
  AUpdate: TBlogPinData;
  AData: ICommData;
begin
  if FBusy or not Assigned(FOutputPin) or ((AKind = blBlock) and (AId = '')) then
    Exit;
  AUpdate := TBlogPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := AKind;
  AUpdate.Id := AId;
  AUpdate.Blocked := ABlocked;
  FBusy := True;
  StatusLine.Caption := '正在读取或更新订阅者…';
  FOutputPin.Receive(AData);
end;

{作用：更新订阅者管理操作的可用状态。使用位置：VCL Action 更新。
 实现方法：检查 PIN、忙碌状态和手动输入的 GUID。写入时间：2026-12-05 17:10（补注）。}
procedure TBlogSubscribersFrame.UpdateActions(ASender: TObject);
var
  AAction: TAction;
begin
  AAction := ASender as TAction;
  AAction.Enabled := Assigned(FOutputPin) and not FBusy and
    ((AAction = RefreshLocalAction) or (BlogId(Trim(SubscriberId.Text)) <> ''));
end;

{作用：呈现订阅者与屏蔽状态。使用位置：Blog PIN 应答。
 实现方法：将快照中的 GUID、订阅和屏蔽状态分别填入表格。写入时间：2026-12-05 17:10（补注）。}
procedure TBlogSubscribersFrame.Receive(const AData: ICommData);
var
  AUpdate: TBlogPinData;
  ASubscriber: TBlogSubscriber;
  ARow: TDaisyTableRow;
begin
  AUpdate := AData as TBlogPinData;
  FBusy := False;
  StatusLine.Caption := AUpdate.ErrorText;
  if AUpdate.ErrorText <> '' then
    Exit;
  Subscribers.Rows.BeginUpdate;
  try
    Subscribers.Rows.Clear;
    for ASubscriber in AUpdate.LocalView.Subscribers do
    begin
      ARow := Subscribers.Rows.Add;
      ARow.Cells.Add(ASubscriber.PeerId);
      if ASubscriber.Subscribed then
        ARow.Cells.Add('已订阅')
      else
        ARow.Cells.Add('未订阅');
      if ASubscriber.Blocked then
        ARow.Cells.Add('已屏蔽')
      else
        ARow.Cells.Add('未屏蔽');
    end;
  finally
    Subscribers.Rows.EndUpdate;
  end;
  if AUpdate.Kind = blBlock then
    StatusLine.Caption := '已保存';
end;

{作用：进入订阅者管理。使用位置：Blog 导航。
 实现方法：接通 PIN、刷新快照，并聚焦 Peer ID 输入框。写入时间：2026-12-05 17:10（补注）。}
procedure TBlogSubscribersFrame.EnterPage(AWorker: TCommWorker);
begin
  if not Assigned(FOutputPin) then
    FOutputPin := ConnectBlogPin(AWorker, Receive);
  RefreshLocal(Self);
  if SubscriberId.CanFocus then
    SubscriberId.SetFocus;
end;

{作用：离开订阅者管理。使用位置：Blog 导航。
 实现方法：保留当前输入和页面实例。写入时间：2026-12-05 17:10（补注）。}
procedure TBlogSubscribersFrame.LeavePage;
begin
end;

{作用：断开管理页应答入口。使用位置：窗体销毁。
 实现方法：在释放控件前断开 PIN。写入时间：2026-12-05 17:10（补注）。}
destructor TBlogSubscribersFrame.Destroy;
begin
  if Assigned(FOutputPin) then
    FOutputPin.Disconnect;
  inherited;
end;

initialization
  System.Classes.RegisterClass(TBlogSubscribersFrame);

end.
