unit P2P.ConversationSidebar;

interface

uses
  System.Classes, Vcl.ActnList, Vcl.Controls, Vcl.ExtCtrls, Vcl.Forms, Vcl.StdCtrls,
  P2P.Comm.Intf, P2P.CommData;

type
  TSidebarPinKind = (spLists, spShowMessages, spShowContacts, spGroupActions,
    spSelectPeer, spSelectChat, spOpenPrivate, spNewGroup, spInvite, spRemove, spLeave,
    spToggleChatPin, spDeleteChat);

  TSidebarRow = record
    Id, Caption, SortCaption, Subtitle, TimeText, AvatarId: string;
    AvatarContent: string;
    LastIncomingSequence: Int64;
    HasAvatar, IsFriend, PeerAuthenticated, Pinned, IsAccountChat: Boolean;
  end;

  TSidebarPinData = class(TCommData)
  public
    Kind: TSidebarPinKind;
    PeerId, ChatId: string;
    Contacts, Chats: TArray<TSidebarRow>;
    GroupActions: Boolean;
  end;

  TConversationSidebar = class(TFrame, ICommReceiver)
    ButtonActions: TActionList;
    PrivateAction, NewGroupAction, InviteAction, RemoveAction, LeaveAction: TAction;
    FContactsPanel: TPanel;
    ContactHeader, ContactDetails: TLabel;
    FContactList, FChatList: TListBox;
    PrivateButton, NewGroupButton: TButton;
    FInviteButton, FRemoveButton, FLeaveButton: TButton;
    procedure ContactSelected(ASender: TObject);
    procedure ChatSelected(ASender: TObject);
    procedure ActionClicked(ASender: TObject);
  private
    FContacts, FChats: TArray<TSidebarRow>;
    FUpdating: Boolean;
    procedure Receive(const AData: ICommData);
    procedure UpdateList(AList: TListBox; const ARows: TArray<TSidebarRow>;
      const ASelectedId: string);
    procedure Publish(AKind: TSidebarPinKind);
    procedure UpdateContactDetails;
  public
    OutputPin: ICommReceiver;
  end;

implementation

{$R *.dfm}

{作用：更新可见列表。使用位置：侧栏输入 PIN。
 实现方法：按 ID 恢复选中项并保留滚动位置。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.UpdateList(AList: TListBox;
  const ARows: TArray<TSidebarRow>; const ASelectedId: string);
var
  ARow: TSidebarRow;
  AIndex, ASelected, ATop, AWidth, AMaxWidth: Integer;
begin
  ATop := AList.TopIndex;
  ASelected := -1;
  AMaxWidth := 0;
  AList.Items.BeginUpdate;
  try
    AList.Clear;
    for ARow in ARows do
    begin
      AIndex := AList.Items.Add(ARow.Caption);
      if ARow.Id = ASelectedId then
        ASelected := AIndex;
      AWidth := AList.Canvas.TextWidth(ARow.Caption) + 12;
      if AWidth > AMaxWidth then
        AMaxWidth := AWidth;
    end;
    AList.ItemIndex := ASelected;
    if (ATop >= 0) and (ATop < AList.Items.Count) then
      AList.TopIndex := ATop;
    AList.ScrollWidth := AMaxWidth;
  finally
    AList.Items.EndUpdate;
  end;
end;

{作用：接收侧栏快照和页面命令。使用位置：宿主输入 PIN。
 实现方法：应用列表、可用操作或当前页面。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.Receive(const AData: ICommData);
var
  AUpdate: TSidebarPinData;
begin
  if not (AData is TSidebarPinData) then
    Exit;
  AUpdate := AData as TSidebarPinData;
  case AUpdate.Kind of
    spLists:
      begin
        FUpdating := True;
        try
          FContacts := AUpdate.Contacts;
          FChats := AUpdate.Chats;
          UpdateList(FContactList, FContacts, AUpdate.PeerId);
          UpdateList(FChatList, FChats, AUpdate.ChatId);
          UpdateContactDetails;
        finally
          FUpdating := False;
        end;
      end;
    spShowContacts:
      begin
        FChatList.Hide;
        FContactsPanel.Show;
      end;
    spShowMessages:
      begin
        FContactsPanel.Hide;
        FChatList.Show;
      end;
    spGroupActions:
      begin
        InviteAction.Enabled := AUpdate.GroupActions;
        RemoveAction.Enabled := AUpdate.GroupActions;
        LeaveAction.Enabled := AUpdate.GroupActions;
      end;
  end;
end;

{作用：发布侧栏操作。使用位置：列表或按钮事件。
 实现方法：将当前行的业务标识写入输出载荷。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.Publish(AKind: TSidebarPinKind);
var
  ARequest: TSidebarPinData;
  AData: ICommData;
begin
  if FUpdating or not Assigned(OutputPin) then
    Exit;
  ARequest := TSidebarPinData.Create;
  AData := ARequest;
  ARequest.Kind := AKind;
  if FContactList.ItemIndex >= 0 then
    ARequest.PeerId := FContacts[FContactList.ItemIndex].Id;
  if FChatList.ItemIndex >= 0 then
    ARequest.ChatId := FChats[FChatList.ItemIndex].Id;
  OutputPin.Receive(AData);
end;

{作用：显示选中联系人的资料。使用位置：联系人点击或快照刷新。
 实现方法：取该行名称、状态和 Peer ID。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.UpdateContactDetails;
var
  AIndex: Integer;
begin
  AIndex := FContactList.ItemIndex;
  ContactDetails.Visible := (AIndex >= 0) and (AIndex < Length(FContacts));
  if ContactDetails.Visible then
    ContactDetails.Caption := FContacts[AIndex].Caption + sLineBreak +
      'Peer ID  ' + FContacts[AIndex].Id;
end;

{作用：记录选中的联系人。使用位置：联系人列表。
 实现方法：向宿主发送联系人 ID。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.ContactSelected(ASender: TObject);
begin
  UpdateContactDetails;
  Publish(spSelectPeer);
end;

{作用：切换选中的会话。使用位置：会话列表。
 实现方法：向宿主发送会话 ID。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.ChatSelected(ASender: TObject);
begin
  Publish(spSelectChat);
end;

{作用：触发侧栏业务操作。使用位置：联系人列表及操作按钮。
 实现方法：根据触发控件发送对应的请求。写入时间：2026-11-29 12:00。}
procedure TConversationSidebar.ActionClicked(ASender: TObject);
begin
  if ASender = NewGroupAction then
    Publish(spNewGroup)
  else if ASender = InviteAction then
    Publish(spInvite)
  else if ASender = RemoveAction then
    Publish(spRemove)
  else if ASender = LeaveAction then
    Publish(spLeave)
  else
    Publish(spOpenPrivate);
end;

initialization
  RegisterClass(TConversationSidebar);

end.
