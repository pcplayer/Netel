unit Netel.ChatList;

interface

uses
  System.Classes, System.Types, Vcl.Forms, Vcl.ExtCtrls, Vcl.ActnList, Vcl.Menus,
  Daisy.VCL.Button, P2P.Comm.Intf, P2P.ConversationSidebar, Netel.SidebarRows;

type
  TNetelChatList = class(TFrame, ICommReceiver)
    Toolbar: TPanel;
    NewGroupButton: TDaisyButton;
    Rows: TNetelSidebarRows;
    ChatActions: TActionList;
    PinChatAction, DeleteChatAction: TAction;
    ChatMenu: TPopupMenu;
    PinChatItem, DeleteChatItem: TMenuItem;
    procedure SelectRow(ASender: TObject);
    procedure OpenChatMenu(ASender: TObject; AMousePos: TPoint; var AHandled: Boolean);
    procedure TogglePin(ASender: TObject);
    procedure DeleteChat(ASender: TObject);
  private
    FMenuChatId: string;
    procedure Publish(AKind: TSidebarPinKind; const AId: string);
    procedure Receive(const AData: ICommData);
  public
    OutputPin: ICommReceiver;
  end;

implementation

uses
  System.SysUtils, System.Generics.Collections, System.Generics.Defaults;

{$R *.dfm}

{作用：刷新列表。使用位置：主窗口输入 PIN。
 实现方法：交给共用控件更新数据并恢复选中项。写入时间：2026-12-04 16:00。}
procedure TNetelChatList.Receive(const AData: ICommData);
var
  AUpdate: TSidebarPinData;
  AOrdered: TArray<TSidebarRow>;
begin
  if not (AData is TSidebarPinData) then
    Exit;
  AUpdate := AData as TSidebarPinData;
  if AUpdate.Kind <> spLists then
    Exit;
  AOrdered := Copy(AUpdate.Chats);
  TArray.Sort<TSidebarRow>(AOrdered, TComparer<TSidebarRow>.Construct(
    {作用：确定聊天显示次序。使用位置：列表快照排序。
     实现方法：先置顶再按本机收信序号倒序，无收信按 ID 固定顺序。写入时间：2026-12-21 23:08。}
    function(const ALeft, ARight: TSidebarRow): Integer
    begin
      if ALeft.Pinned <> ARight.Pinned then
        Exit(Ord(ARight.Pinned) - Ord(ALeft.Pinned));
      if ALeft.LastIncomingSequence > ARight.LastIncomingSequence then
        Exit(-1);
      if ALeft.LastIncomingSequence < ARight.LastIncomingSequence then
        Exit(1);
      Result := CompareStr(ALeft.Id, ARight.Id);
    end));
  Rows.SetRows(AOrdered, AUpdate.ChatId);
end;

{作用：发布当前条目。使用位置：列表选择事件。
 实现方法：通过原界面 PIN 发送稳定标识。写入时间：2026-12-04 16:00。}
procedure TNetelChatList.SelectRow(ASender: TObject);
begin
  Publish(spSelectChat, Rows.SelectedId);
end;

{作用：发布会话操作。使用位置：列表选择及聊天菜单 Action。
 实现方法：向主窗体发送会话 ID 和命令。写入时间：2026-12-06 22:29。}
procedure TNetelChatList.Publish(AKind: TSidebarPinKind; const AId: string);
var
  AData: ICommData;
  ASelection: TSidebarPinData;
begin
  if not Assigned(OutputPin) or (AId = '') then
    Exit;
  ASelection := TSidebarPinData.Create;
  AData := ASelection;
  ASelection.Kind := AKind;
  ASelection.ChatId := AId;
  OutputPin.Receive(AData);
end;

{作用：设置聊天菜单目标。使用位置：聊天列表的 OnContextPopup。
 实现方法：保留当前会话选择，按命中会话的置顶状态设置菜单标题。写入时间：2026-12-06 22:29。}
procedure TNetelChatList.OpenChatMenu(ASender: TObject; AMousePos: TPoint;
  var AHandled: Boolean);
var
  ARow: TSidebarRow;
begin
  AHandled := Rows.ContextRow(AMousePos, ARow) < 0;
  FMenuChatId := '';
  if AHandled then
    Exit;
  PinChatAction.Enabled := not ARow.IsAccountChat;
  DeleteChatAction.Enabled := not ARow.IsAccountChat;
  FMenuChatId := ARow.Id;
  if ARow.Pinned then
    PinChatAction.Caption := '取消置顶'
  else
    PinChatAction.Caption := '置顶';
end;

{作用：请求切换置顶。使用位置：聊天菜单置顶 Action。
 实现方法：沿用菜单打开时记录的会话 ID。写入时间：2026-12-06 22:29。}
procedure TNetelChatList.TogglePin(ASender: TObject);
begin
  Publish(spToggleChatPin, FMenuChatId);
end;

{作用：请求删除会话。使用位置：聊天菜单删除 Action。
 实现方法：沿用菜单打开时记录的会话 ID。写入时间：2026-12-06 22:29。}
procedure TNetelChatList.DeleteChat(ASender: TObject);
begin
  Publish(spDeleteChat, FMenuChatId);
end;

initialization
  RegisterClass(TNetelChatList);

end.
