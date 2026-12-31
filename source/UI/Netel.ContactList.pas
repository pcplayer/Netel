unit Netel.ContactList;

interface

uses
  System.Classes, System.Types, Vcl.Forms, Vcl.ExtCtrls, Vcl.ActnList, Vcl.Menus, Daisy.VCL.Button, P2P.Comm.Intf,
  Netel.SidebarRows;

type
  TNetelContactList = class(TFrame, ICommReceiver)
    Toolbar: TPanel;
    AddButton, RequestsButton, GroupsButton, IdentityButton: TDaisyButton;
    ContactActions: TActionList;
    AddAction, RequestsAction, GroupsAction, IdentityAction: TAction;
    Rows: TNetelSidebarRows;
    FriendMenu: TPopupMenu;
    AddPeerItem, ImportKeyItem: TMenuItem;
    AddPeerAction, ImportKeyAction: TAction;
    VpnMenu, VpnConnectItem, VpnDisconnectItem, VpnConfigureItem, VpnStatusItem: TMenuItem;
    MessageMenuItem, VoiceMenuItem, SendFileMenuItem, ViewBlogMenuItem: TMenuItem;
    ViewSharesMenuItem, ShareScreenMenuItem, DeleteFriendMenuItem: TMenuItem;
    procedure OpenFriendMenu(ASender: TObject; AMousePos: TPoint; var AHandled: Boolean);
    procedure Choose(ASender: TObject);
    procedure SelectRow(ASender: TObject);
    procedure OpenRow(ASender: TObject);
  private
    FMenuPeerId: string;
    procedure Receive(const AData: ICommData);
    procedure SelectItem(AIndex: Integer);
  public
    OutputPin: ICommReceiver;
    OnOpenPrivate, OnAddFriend, OnShowRequests, OnShowGroups, OnShowIdentity: TNotifyEvent;
    property MenuPeerId: string read FMenuPeerId;
    procedure SetPendingRequests(ACount: Integer);
    procedure BindFriendActions(AMessage, AVoice, ASendFile,
      AViewBlog, AViewShares, AShareScreen, ADeleteFriend: TBasicAction);
    procedure OpenFriendRequests;
    procedure ClearMenuSelection;
  end;

implementation

uses
  System.SysUtils, Netel.Navigation, P2P.ConversationSidebar;

{$R *.dfm}

{作用：刷新列表。使用位置：主窗口输入 PIN。
 实现方法：交给共用控件更新数据并恢复选中项。写入时间：2026-12-04 16:00。}
procedure TNetelContactList.Receive(const AData: ICommData);
var
  AUpdate: TSidebarPinData;
begin
  if not (AData is TSidebarPinData) then
    Exit;
  AUpdate := AData as TSidebarPinData;
  if AUpdate.Kind = spLists then
    Rows.SetRows(AUpdate.Contacts, AUpdate.PeerId);
end;

{作用：发布当前条目。使用位置：列表选择事件。
 实现方法：通过原界面 PIN 发送稳定标识。写入时间：2026-12-04 16:00。}
procedure TNetelContactList.SelectRow(ASender: TObject);
var
  AData: ICommData;
  ASelection: TSidebarPinData;
  AId: string;
begin
  if not Assigned(OutputPin) then
    Exit;
  AId := Rows.SelectedId;
  if AId = '' then
    Exit;
  ASelection := TSidebarPinData.Create;
  AData := ASelection;
  ASelection.Kind := spSelectPeer;
  ASelection.PeerId := AId;
  OutputPin.Receive(AData);
end;

{作用：打开当前联系人的私聊。使用位置：列表双击。
 实现方法：复用主窗体现有私聊入口。写入时间：2026-12-05 00:19。}
procedure TNetelContactList.OpenRow(ASender: TObject);
begin
  if (Rows.SelectedId <> '') and Assigned(OnOpenPrivate) then
    OnOpenPrivate(Self);
end;

{作用：显示待处理好友申请数。使用位置：好友申请快照刷新。
 实现方法：更新「新的好友」Action 的完整标题。写入时间：2026-12-07 15:28。}
procedure TNetelContactList.SetPendingRequests(ACount: Integer);
begin
  if ACount > 0 then
    RequestsAction.Caption := Format('新的好友 (%d)', [ACount])
  else
    RequestsAction.Caption := '新的好友';
end;

{作用：选中联系人菜单并执行动作。使用位置：四个联系人菜单 Action。
 实现方法：先更新按钮颜色，再调用主窗体接入的对应入口。写入时间：2026-12-06 21:08。}
procedure TNetelContactList.Choose(ASender: TObject);
var
  AAction: TAction;
  AHandler: TNotifyEvent;
begin
  AAction := TAction(ASender);
  SelectItem(AAction.Tag);
  AHandler := nil;
  case AAction.Tag of
    0: AHandler := OnAddFriend;
    1: AHandler := OnShowRequests;
    2: AHandler := OnShowGroups;
    3: AHandler := OnShowIdentity;
  end;
  if Assigned(AHandler) then
    AHandler(Self);
end;

{作用：更新联系人菜单颜色。使用位置：按钮点击和联系人页跳转。
 实现方法：用公共过程标记同组按钮，传入 -1 清除选中。写入时间：2026-12-06 21:08。}
procedure TNetelContactList.SelectItem(AIndex: Integer);
begin
  SelectMenuButton([AddButton, RequestsButton, GroupsButton, IdentityButton], AIndex);
end;

{作用：打开好友申请页。使用位置：联系人详情和申请提交成功后。
 实现方法：复用「新的好友」按钮的选中及 Action 入口。写入时间：2026-12-06 21:15。}
procedure TNetelContactList.OpenFriendRequests;
begin
  RequestsAction.Execute;
end;

{作用：清除联系人菜单选中。使用位置：显示普通联系人详情前。
 实现方法：在 Frame 内清除四个按钮的选中颜色。写入时间：2026-12-06 21:15。}
procedure TNetelContactList.ClearMenuSelection;
begin
  SelectItem(-1);
end;

{作用：绑定好友动作。使用位置：主窗体初始化。
 实现方法：把主窗体 Action 绑定到本 Frame 的菜单项。写入时间：2026-12-06 21:43。}
procedure TNetelContactList.BindFriendActions(AMessage, AVoice, ASendFile,
  AViewBlog, AViewShares, AShareScreen, ADeleteFriend: TBasicAction);
begin
  MessageMenuItem.Action := AMessage;
  VoiceMenuItem.Action := AVoice;
  SendFileMenuItem.Action := ASendFile;
  ViewBlogMenuItem.Action := AViewBlog;
  ViewSharesMenuItem.Action := AViewShares;
  ShareScreenMenuItem.Action := AShareScreen;
  DeleteFriendMenuItem.Action := ADeleteFriend;
end;

{作用：准备好友右键菜单。使用位置：联系人列表的 OnContextPopup。
 实现方法：按命中行发布选择 PIN，非好友仅显示申请和公钥操作。写入时间：2026-12-06 21:43。}
procedure TNetelContactList.OpenFriendMenu(ASender: TObject; AMousePos: TPoint;
  var AHandled: Boolean);
var
  ARow: TSidebarRow;
  AIndex: Integer;
  AItem: TMenuItem;
begin
  FMenuPeerId := '';
  AIndex := Rows.ContextRow(AMousePos, ARow);
  AHandled := AIndex < 0;
  if AHandled then
    Exit;
  FMenuPeerId := ARow.Id;
  Rows.ItemIndex := AIndex;
  SelectRow(ASender);
  AHandled := not SameText(Rows.SelectedId, FMenuPeerId);
  AddPeerAction.Visible := not ARow.IsFriend;
  for AItem in FriendMenu.Items do
    if (AItem <> AddPeerItem) and (AItem <> ImportKeyItem) then
      AItem.Visible := ARow.IsFriend;
end;

initialization
  RegisterClass(TNetelContactList);

end.
