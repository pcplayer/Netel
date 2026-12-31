unit P2P.MainForm;

interface

uses
  System.Classes, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, P2P.Chat.Intf,
  P2P.Storage.Intf, P2P.Connection.Intf, Vcl.Controls, System.Generics.Collections, System.IniFiles,
  P2P.FileTransfers.Intf, P2P.FileTransferForm, P2P.CommWorker, P2P.StableForm,
  Vcl.Menus, P2P.PeerDatabaseForm, P2P.Application, P2P.ConversationSidebar,
  P2P.ChatFrame, P2P.Comm.Intf, P2P.FriendRequestsFrame, Daisy.VCL.Dock, P2P.Settings,
  P2P.ErrorForm, Vcl.ActnList, P2P.SharedFilesForm, P2P.BoardFrame, P2P.BoardForm,
  P2P.Board.Data, P2P.BlogForm, P2P.IdentityForm, P2P.Peer.Intf;

type
  TP2PMainForm = class(TForm, ICommReceiver)
    MainMenu: TMainMenu;
    MenuActions: TActionList;
    ShowMessagesAction, NewGroupAction, ShowContactsAction, AddFriendAction, ShowFriendRequestsAction: TAction;
    SendChatFileAction, ShowFileTransfersAction, ShowStableStatsAction, ShowPeerDatabaseAction: TAction;
    ShowSharedFilesAction, ShowBoardAction, ShowBlogAction: TAction;
    ShowIdentityAction: TAction;
    ChatSecurityAction: TAction;
    ChatSecurityMenu: TMenuItem;
    BlogMenu, OpenBlogMenu: TMenuItem;
    BoardMenu: TMenuItem;
    SharedFilesMenu: TMenuItem;
    NavigationBar: TDaisyDock;
    ConversationMenu, ContactsMenu, FilesMenu, MonitoringMenu, ToolsMenu: TMenuItem;
    MessagesMenu, GroupMenu, ContactListMenu: TMenuItem;
    FileTransfersMenu, SendFileMenu: TMenuItem;
    AddFriendMenu, FriendRequestsMenu: TMenuItem;
    IdentityMenu: TMenuItem;

    StableStatsMenu: TMenuItem;
    PeerDatabaseMenu: TMenuItem;
    ConversationSidebar: TConversationSidebar;
    ConversationPanel: TPanel;
    ConversationSplitter: TSplitter;
    FStatus, EmptyConversation: TLabel;
    procedure OpenPrivate(ASender: TObject);
    procedure Invite(ASender: TObject);
    procedure Remove(ASender: TObject);
    procedure Leave(ASender: TObject);
    procedure ShowMessages(ASender: TObject);
    procedure ShowContacts(ASender: TObject);
    procedure Navigate(ASender: TObject; AIndex: Integer);
    procedure AddFriend(ASender: TObject);
    procedure ShowIdentity(ASender: TObject);
    procedure ToggleChatSecurity(ASender: TObject);
    procedure ShowFriendRequests(ASender: TObject);
    procedure NewGroup(ASender: TObject);
    procedure ShowPeerDatabase(ASender: TObject);
    procedure ShowStableStats(ASender: TObject);
    procedure ShowFileTransfers(ASender: TObject);
    procedure SendChatFile(ASender: TObject);
    procedure ShowSharedFiles(ASender: TObject);
    procedure ShowBlog(ASender: TObject);
    procedure ShowBoard(ASender: TObject);
  private
    FWorker: TCommWorker;
    FIdentityForm: TIdentityForm;
    FFriendFrame: TFriendRequestsFrame;
    FPeerDatabaseForm: TPeerDatabaseForm;
    FCheckStartup: Boolean;
    FNavigationPage: Integer;
    FLocalProfile: TPeerProfile;
    FSelectedPeer: string;
    FSecurityPeer: string;
    FSecurityForcePlain: Boolean;
    FChatBubbleVariants: TChatBubbleVariants;
    FFileForm: TFileTransferForm;
    FSharedFilesForm: TSharedFilesForm;
    FBlogForm: TBlogForm;
    FStableForm: TStableForm;
    FErrorForm: TErrorForm;
    FLastStableRefresh: UInt64;
    FLastFileRefresh: UInt64;
    FShownOffers: TArray<string>;
    FContacts: TArray<TContact>;
    FPeerLinks: TArray<TPeerLink>;
    FChats: TArray<TChatInfo>;
    FSelected, FUiStatePath: string;
    FRestoreSelection: Boolean;
    FUiState: TMemIniFile;
    FClosing: Boolean;
    FChatFrames: TObjectDictionary<string, TChatFrame>;
    FBoardForms: TObjectDictionary<string, TBoardForm>;
    FVersion: UInt64;
    function SelectedPeer: string;
    function DescribePeer(const AId: string): string;
    function PeerSecurityCaption(const AId: string): string;
    procedure Receive(const AData: ICommData);
    procedure RefreshLists;
    procedure RefreshFriends(const AView: TCommView);
    procedure ConfirmFriend(const AId, AName: string);
    procedure HideFriendRequests;
    procedure RefreshHeader;
    function ChatPeer(const AChat: TChatInfo): string;
    function ChatTitle(const AChat: TChatInfo): string;
    procedure RenameChat(const AId: string);
    procedure RestoreChatSelection;
    procedure SaveChatSelection;
    procedure SelectChat(const AId: string; const ADraftPeer: string = '');
    procedure AppendNewHistory;
    procedure RefreshView(ASender: TObject);
    procedure NotifyIncomingChat(const AChatId: string);
    procedure NotifyGroupJoined(const AChatId, ATitle: string);
    procedure ReceiveBoardOperation(const AChatId: string; const AOperation: TBoardOperation);
    function BoardFor(const AChatId: string): TBoardForm;
    procedure RefreshBoardForms;
    procedure SendBoardOperations(APacket: TBoardPinData);
    procedure ShowWorkerError(const AText: string);
    procedure ReadHistory(const AId: string; ABefore: Int64; AOlder: Boolean);
    procedure ReadChatImage(const AId: string; ASequence: Int64; AKind: TChatPinKind);
    procedure RefreshFileTransfers;
  public
    constructor Create(AOwner: TComponent); override;
    procedure StartCommunications(const AConfig: string; ACheckStartup: Boolean);
    procedure BeforeDestruction; override;
    destructor Destroy; override;
  end;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.Dialogs,
  Vcl.Graphics, Winapi.Windows, P2P.DirectChatSession, P2P.Json, P2P.FirebirdStore,
  P2P.SecureChannel;

{$R *.dfm}

const
  PageSize = 50;
  NAV_MESSAGES = 0;
  NAV_CONTACTS = 1;
  NAV_FILES = 2;

{作用：显示对端认证与加密状态。使用位置：联系人与私聊标题。
 实现方法：将会话快照状态转换为用户可读文案。写入时间：2026-12-02 01:02。}
function SecurityCaption(AMode: TPeerSecurityMode; APeerAuthenticated: Boolean): string;
begin
  case AMode of
    psPlain: Result := '明文 · 对方未认证';
    psEncrypted:
      if APeerAuthenticated then
        Result := '已加密 · 对方已认证'
      else
        Result := '已加密 · 对方未认证';
    psFailed: Result := '协商失败 · 请核对公钥、通信模式或版本';
    psSignatureFailed: Result := '验签失败 · 请核对对方公钥';
  else
    Result := '正在协商';
  end;
end;

{作用：显示一名成员的连接状态。使用位置：群聊成员提示。
 实现方法：按成员查找在线与认证快照。写入时间：2026-12-02 02:00。}
function TP2PMainForm.PeerSecurityCaption(const AId: string): string;
var
  AIndex: Integer;
begin
  if AId = FLocalProfile.PeerId then
    Exit('');
  for AIndex := 0 to High(FPeerLinks) do
    if FContacts[AIndex].Id = AId then
    begin
      if FContacts[AIndex].Online then
        Exit(' · ' + SecurityCaption(FPeerLinks[AIndex].Security,
          FPeerLinks[AIndex].PeerAuthenticated));
      Break;
    end;
  Result := ' · 离线';
end;

{ Purpose: Initialize the window. Usage: Application.CreateForm.
  Method: Load the root form through the standard VCL main-form constructor,
  then attach the history scrolling handler. }
constructor TP2PMainForm.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FChatFrames := TObjectDictionary<string, TChatFrame>.Create([doOwnsValues]);
  FBoardForms := TObjectDictionary<string, TBoardForm>.Create([doOwnsValues]);
  ConversationSidebar.OutputPin := Self;
end;

{ Purpose: Start application services. Usage: After the main form is created.
  Method: Subscribe to queued snapshots and start the communications owner. }
procedure TP2PMainForm.StartCommunications(const AConfig: string; ACheckStartup: Boolean);
begin
  FCheckStartup := ACheckStartup;
  FUiStatePath := ExpandFileName(AConfig) + '.ui.ini';
  FRestoreSelection := not ACheckStartup;
  if not ACheckStartup then
    FUiState := TMemIniFile.Create(FUiStatePath, TEncoding.UTF8);
  HandleNeeded;
  FWorker := TCommWorker.Create(AConfig);
  FWorker.OnView := RefreshView;
  FWorker.OnError := ShowWorkerError;
  if not ACheckStartup then
    FWorker.OnFileNotice := ShowWorkerError;
  FWorker.OnIncomingChat := NotifyIncomingChat;
  FWorker.OnGroupJoined := NotifyGroupJoined;
  FWorker.OnIncomingBoard := ReceiveBoardOperation;
  FWorker.Start;
end;

{作用：查找或创建会话画板。使用位置：菜单及入站数据。
 实现方法：主窗体按 ChatId 保有非模态窗体并连接输出 PIN。写入时间：2026-12-01 14:20。}
function TP2PMainForm.BoardFor(const AChatId: string): TBoardForm;
begin
  if FBoardForms.TryGetValue(AChatId, Result) then
    Exit;
  Result := TBoardForm.Create(nil);
  Result.BoardFrame.ChatId := AChatId;
  Result.BoardFrame.OutputPin := Self;
  FBoardForms.Add(AChatId, Result);
end;

{作用：打开当前会话画板。使用位置：会话菜单。
 实现方法：按会话复用窗口并更新标题。写入时间：2026-12-01 14:20。}
procedure TP2PMainForm.ShowBoard(ASender: TObject);
var
  AForm: TBoardForm;
  AFrame: TChatFrame;
  AChat: TChatInfo;
begin
  if not ShowBoardAction.Enabled or not FChatFrames.TryGetValue(FSelected, AFrame) then
    Exit;
  AForm := BoardFor(FSelected);
  AForm.BoardFrame.LocalPeerId := FLocalProfile.PeerId;
  AForm.BoardFrame.DraftPeer := AFrame.DraftPeer;
  if AFrame.DraftPeer <> '' then
    AForm.Caption := '画板 · ' + DescribePeer(AFrame.DraftPeer);
  for AChat in FChats do
    if AChat.Id = FSelected then
    begin
      AForm.Caption := '画板 · ' + ChatTitle(AChat);
      Break;
    end;
  AForm.Show;
  AForm.BringToFront;
end;

{作用：更新打开过的画板。使用位置：会话快照变更。
 实现方法：以当前会话状态更新标题和编辑权限。写入时间：2026-12-01 14:20。}
procedure TP2PMainForm.RefreshBoardForms;
var
  AChat: TChatInfo;
  AForm: TBoardForm;
begin
  for AChat in FChats do
    if FBoardForms.TryGetValue(AChat.Id, AForm) then
    begin
      AForm.Caption := '画板 · ' + ChatTitle(AChat);
      AForm.BoardFrame.CanEdit := not AChat.Closed;
    end;
end;

{作用：按会话分派入站画板操作。使用位置：通讯 Worker 的 VCL 回调。
 实现方法：定位画板实例并送入其输入 PIN。写入时间：2026-12-01 14:20。}
procedure TP2PMainForm.ReceiveBoardOperation(const AChatId: string;
  const AOperation: TBoardOperation);
var
  APacket: TBoardPinData;
  AData: ICommData;
  APin: ICommReceiver;
begin
  if FClosing or FCheckStartup then
    Exit;
  APacket := TBoardPinData.Create;
  AData := APacket;
  APacket.ChatId := AChatId;
  APacket.Operations := [AOperation];
  APin := BoardFor(AChatId).BoardFrame;
  APin.Receive(AData);
end;

{作用：发送画板操作。使用位置：画板输出 PIN。
 实现方法：复制必要的参数引用，由通讯线程封装并发送。写入时间：2026-12-01 14:20。}
procedure TP2PMainForm.SendBoardOperations(APacket: TBoardPinData);
var
  AChatId, ADraftPeer: string;
  AOperations: TArray<TBoardOperation>;
begin
  AChatId := APacket.ChatId;
  ADraftPeer := APacket.DraftPeer;
  AOperations := APacket.Operations;
  FWorker.Submit(
    {作用：请求向在线成员发送。使用位置：通讯 Worker。
     实现方法：通过当前聊天服务发送画板操作。写入时间：2026-12-01 14:20。}
    procedure(const ACore: TP2PApplication)
    begin
      ACore.Chat.SendBoard(AChatId, ADraftPeer, AOperations);
    end);
end;

{作用：打开 Peer 数据库。使用位置：主窗体菜单。
 实现方法：复用数据库子窗体。写入时间：2026-11-25 17:00。}
procedure TP2PMainForm.ShowPeerDatabase(ASender: TObject);
begin
  if not Assigned(FPeerDatabaseForm) then
    FPeerDatabaseForm := TPeerDatabaseForm.Create(Self);
  FPeerDatabaseForm.ShowFor(FWorker);
end;

{作用：停止后台通讯。使用位置：主窗体退出。
 实现方法：先解绑回调并等待 Worker 释放数据模块，再让 VCL 取得 GlobalNameSpace 写锁。
 写入时间：2026-12-30 19:15。}
procedure TP2PMainForm.BeforeDestruction;
begin
  FClosing := True;
  try
    SaveChatSelection;
  except
    on AError: Exception do
      OutputDebugString(PChar(AError.Message));
  end;
  if Assigned(FWorker) then
  begin
    FWorker.OnView := nil;
    FWorker.OnError := nil;
    FWorker.OnFileNotice := nil;
    FWorker.OnIncomingChat := nil;
    FWorker.OnIncomingBoard := nil;
    FreeAndNil(FWorker);
  end;
  inherited BeforeDestruction;
end;

{作用：释放主窗体资源。使用位置：通讯线程结束后。
 实现方法：断开页面接线并释放窗体持有的对象。写入时间：2026-12-30 19:15（补注）。}
destructor TP2PMainForm.Destroy;
begin
  FUiState.Free;
  if Assigned(ConversationSidebar) then
    ConversationSidebar.OutputPin := nil;
  if Assigned(FFriendFrame) then
    FFriendFrame.OutputPin := nil;
  FBoardForms.Free;
  FChatFrames.Free;
  inherited Destroy;
end;

{作用：显示后台异常。使用位置：VCL 主线程回调。
 实现方法：复用独立窗口显示正文，非交互启动检查以退出码报告失败。
 补注时间：2026-12-01 00:05。}
procedure TP2PMainForm.ShowWorkerError(const AText: string);
begin
  if FClosing then
    Exit;
  if FCheckStartup then
  begin
    System.ExitCode := 1;
    Application.Terminate;
    Exit;
  end;
  if not Assigned(FErrorForm) then
  begin
    FErrorForm := TErrorForm.Create(Self);
    FErrorForm.PopupParent := Self;
  end;
  FErrorForm.ShowError(AText);
end;


{作用：分派导航项。使用位置：主窗体左侧导航栏。
 实现方法：复用主菜单处理方法，打开文件窗口前恢复当前页面选中项。
 写入时间：2026-11-30 23:46。}
procedure TP2PMainForm.Navigate(ASender: TObject; AIndex: Integer);
begin
  case AIndex of
    NAV_MESSAGES:
      ShowMessagesAction.Execute;
    NAV_CONTACTS:
      ShowContactsAction.Execute;
    NAV_FILES:
      begin
        NavigationBar.ItemIndex := FNavigationPage;
        ShowFileTransfersAction.Execute;
      end;
  end;
end;

{作用：切换至会话列表。使用位置：导航和菜单。
 实现方法：显示中间栏的会话列表。写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.ShowMessages(ASender: TObject);
var
  AData: ICommData;
  AUpdate: TSidebarPinData;
  APin: ICommReceiver;
begin
  FNavigationPage := NAV_MESSAGES;
  NavigationBar.ItemIndex := FNavigationPage;
  HideFriendRequests;
  AUpdate := TSidebarPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := spShowMessages;
  APin := ConversationSidebar;
  APin.Receive(AData);
end;

{作用：切换至联系人列表。使用位置：导航和菜单。
 实现方法：显示中间栏的联系人区。写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.ShowContacts(ASender: TObject);
var
  AData: ICommData;
  AUpdate: TSidebarPinData;
  APin: ICommReceiver;
begin
  FNavigationPage := NAV_CONTACTS;
  NavigationBar.ItemIndex := FNavigationPage;
  HideFriendRequests;
  AUpdate := TSidebarPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := spShowContacts;
  APin := ConversationSidebar;
  APin.Receive(AData);
end;

{作用：关闭申请页并恢复会话显示。使用位置：主导航。
 实现方法：切回当前会话实例或空状态。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.HideFriendRequests;
var
  AChat: TChatFrame;
begin
  if not Assigned(FFriendFrame) or not FFriendFrame.Visible then
    Exit;
  FFriendFrame.Hide;
  EmptyConversation.Visible := FSelected = '';
  if FChatFrames.TryGetValue(FSelected, AChat) then
    AChat.Show;
end;

{作用：打开身份管理窗口。使用位置：联系人菜单。
 实现方法：复用主窗口持有的身份窗口及通讯所有者。写入时间：2026-12-02 01:00。}
procedure TP2PMainForm.ShowIdentity(ASender: TObject);
begin
  if not Assigned(FWorker) or (FLocalProfile.PeerId = '') then
    Exit;
  if not Assigned(FIdentityForm) then
    FIdentityForm := TIdentityForm.Create(Self);
  FIdentityForm.ShowFor(FWorker);
end;

{作用：提交添加好友申请。使用位置：联系人菜单。
 实现方法：校验 GUID 后允许为已知或尚未发现的 Peer 提交验证消息。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.AddFriend(ASender: TObject);
var
  AId: string;
  AContact: TContact;
begin
  if not Assigned(FWorker) or (FLocalProfile.PeerId = '') then
    Exit;
  AId := FSelectedPeer;
  if not InputQuery('添加好友', '请输入对方的 Peer GUID', AId) then
    Exit;
  AId := UpperCase(Trim(AId));
  if Length(AId) = 36 then
    AId := '{' + AId + '}';
  if not ValidId(AId) or (AId = GUIDToString(TGUID.Empty)) then
  begin
    MessageDlg('请输入有效的 Peer GUID。', mtInformation, [mbOK], 0);
    Exit;
  end;
  if SameText(AId, FLocalProfile.PeerId) then
  begin
    MessageDlg('不能添加自己。', mtInformation, [mbOK], 0);
    Exit;
  end;
  for AContact in FContacts do
    if SameText(AContact.Id, AId) then
    begin
      ConfirmFriend(AContact.Id, AContact.Name);
      Exit;
    end;
  ConfirmFriend(AId, '');
end;

{作用：确认并保存好友申请。使用位置：添加好友对话框。
 实现方法：显示目标 GUID，将验证消息交给通讯所有者保存并随后补发。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.ConfirmFriend(const AId, AName: string);
var
  AText, ATitle: string;
begin
  AText := '';
  ATitle := '添加好友';
  if AName <> '' then
    ATitle := ATitle + ' · ' + AName;
  if not InputQuery(ATitle, '验证消息 · ' + AId, AText) then
    Exit;
  if TEncoding.UTF8.GetByteCount(AText) > 240 then
  begin
    MessageDlg('验证消息最多 240 个 UTF-8 字节。', mtInformation, [mbOK], 0);
    Exit;
  end;
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    begin
      ACore.Chat.RequestFriend(AId, AText);
    end);
  ShowFriendRequests(nil);
end;

{作用：展示好友申请及结果。使用位置：联系人菜单。
 实现方法：用独立 Frame 展示申请列表，保留当前聊天。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.ShowFriendRequests(ASender: TObject);
var
  AChat: TChatFrame;
begin
  if not Assigned(FWorker) then
    Exit;
  ShowContacts(nil);
  if not Assigned(FFriendFrame) then
  begin
    FFriendFrame := TFriendRequestsFrame.Create(Self);
    FFriendFrame.OutputPin := Self;
    FFriendFrame.Parent := ConversationPanel;
    FFriendFrame.Align := alClient;
  end;
  if FChatFrames.TryGetValue(FSelected, AChat) then
    AChat.Hide;
  EmptyConversation.Hide;
  FFriendFrame.Show;
  RefreshFriends(FWorker.Snapshot);
end;

{作用：发布好友申请和角标。使用位置：主窗口刷新。
 实现方法：向审核 Frame 投递快照并更新未处理数。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.RefreshFriends(const AView: TCommView);
var
  ARequest: TFriendRequest;
  APending, AIndex: Integer;
  AUpdate: TFriendPinData;
  AData: ICommData;
  APin: ICommReceiver;
begin
  APending := 0;
  for ARequest in AView.FriendRequests do
    if not ARequest.Outgoing and (ARequest.Decision = 0) then
      Inc(APending);
  ShowFriendRequestsAction.Caption := '新的好友';
  if APending > 0 then
    ShowFriendRequestsAction.Caption := Format('新的好友 (%d)', [APending]);
  if not Assigned(FFriendFrame) or not FFriendFrame.Visible then
    Exit;
  AUpdate := TFriendPinData.Create;
  AData := AUpdate;
  AUpdate.Requests := AView.FriendRequests;
  AUpdate.Version := AView.Version;
  SetLength(AUpdate.Names, Length(AUpdate.Requests));
  for AIndex := 0 to High(AUpdate.Requests) do
    AUpdate.Names[AIndex] := DescribePeer(AUpdate.Requests[AIndex].PeerId);
  APin := FFriendFrame;
  APin.Receive(AData);
end;

{ Purpose: Read the selected contact. Usage: UI commands.
  Method: Resolve the selected row against the current display snapshot. }
function TP2PMainForm.SelectedPeer: string;
begin
  Result := FSelectedPeer;
end;

{ Purpose: Format a Peer label. Usage: Chat title and message rendering.
  Method: Prefer the current contact name or use the GUID. }
function TP2PMainForm.DescribePeer(const AId: string): string;
var
  AContact: TContact;
begin
  if AId = FLocalProfile.PeerId then
    Exit('我');
  if Assigned(FUiState) then
  begin
    Result := FUiState.ReadString('PeerRemarks', AId, '');
    if Result <> '' then
      Exit;
  end;
  for AContact in FContacts do
    if AContact.Id = AId then
      Exit(AContact.Name);
  Result := AId;
end;

{ Purpose: Refresh sidebar snapshots. Usage: Service change or startup.
  Method: Restore selection by GUID while updating labels and availability. }
procedure TP2PMainForm.RefreshLists;
var
  AText: string;
  AIndex: Integer;
  AView: TCommView;
  ALink: TPeerLink;
  AUpdate: TSidebarPinData;
  AData: ICommData;
  APin: ICommReceiver;
begin
  AView := FWorker.Snapshot;
  FContacts := AView.Contacts;
  FPeerLinks := AView.PeerLinks;
  FChats := AView.Chats;
  AUpdate := TSidebarPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := spLists;
  AUpdate.ChatId := FSelected;
  SetLength(AUpdate.Contacts, Length(FContacts));
  SetLength(AUpdate.Chats, Length(FChats));
  for AIndex := 0 to High(FContacts) do
  begin
    AText := DescribePeer(FContacts[AIndex].Id);
    ALink := FPeerLinks[AIndex];
    if ALink.Kind in [plLanDirect, plWanDirect, plRelayed] then
    begin
      AText := AText + '  · 在线';
      case ALink.Kind of
        plLanDirect: AText := AText + ' · 局域网直连';
        plWanDirect: AText := AText + ' · 广域网直连';
        plRelayed: AText := AText + ' · 转发';
      end;
      if ALink.Kind in [plLanDirect, plWanDirect] then
        if ALink.HolePunched then
          AText := AText + '（已打洞）'
        else
          AText := AText + '（未打洞）';
      AText := AText + ' · ' + SecurityCaption(ALink.Security, ALink.PeerAuthenticated);
    end
    else if pcsRelayHandshake in ALink.Stages then
      AText := AText + '  · 正在建立转发连接'
    else if pcsRetry in ALink.Stages then
      AText := AText + Format('  · 离线 · %d 秒后重试', [ALink.RetrySeconds])
    else if pcsHandshake in ALink.Stages then
      AText := AText + '  · 等待连接握手确认'
    else if ALink.Kind = plDetecting then
      AText := AText + '  · 检测中'
    else
      AText := AText + '  · 离线';
    AUpdate.Contacts[AIndex].Id := FContacts[AIndex].Id;
    AUpdate.Contacts[AIndex].Caption := AText;
    if FContacts[AIndex].Id = FSelectedPeer then
      AUpdate.PeerId := FSelectedPeer;
  end;
  FSelectedPeer := AUpdate.PeerId;
  for AIndex := 0 to High(FChats) do
  begin
    AText := ChatTitle(FChats[AIndex]);
    if FChats[AIndex].IsGroup then
      AText := '群聊  ' + AText;
    if FChats[AIndex].Closed then
      AText := AText + '  · 已结束';
    AUpdate.Chats[AIndex].Id := FChats[AIndex].Id;
    AUpdate.Chats[AIndex].Caption := AText;
  end;
  APin := ConversationSidebar;
  APin.Receive(AData);
end;

{ Purpose: Update selected-chat actions. Usage: Selection or state change.
  Method: Render the snapshot and enable actions allowed for the selected role. }
procedure TP2PMainForm.RefreshHeader;
var
  AChat, AKnown: TChatInfo;
  AFrame: TChatFrame;
  AUpdate: TChatPinData;
  AData: ICommData;
  APin: ICommReceiver;
  AOwner, APeerFound: Boolean;
  ASidebar: TSidebarPinData;
  AMember, APeer: string;
  AIndex: Integer;
begin
  AOwner := False;
  ShowBoardAction.Enabled := False;
  SendChatFileAction.Enabled := False;
  ChatSecurityAction.Enabled := False;
  ChatSecurityAction.Caption := '切换为明文…';
  FSecurityPeer := '';
  FSecurityForcePlain := False;
  if FChatFrames.TryGetValue(FSelected, AFrame) then
  begin
    AChat := Default(TChatInfo);
    AChat.Id := FSelected;
    AChat.Members := [FLocalProfile.PeerId, AFrame.DraftPeer];
    AChat.Title := DescribePeer(AFrame.DraftPeer);
    for AKnown in FChats do
      if AKnown.Id = FSelected then
      begin
        AChat := AKnown;
        AFrame.DraftPeer := '';
        Break;
      end;
    ShowBoardAction.Enabled := not AChat.Closed;
    AOwner := not AChat.Closed and AChat.IsGroup and (AChat.Owner = FLocalProfile.PeerId);
    AUpdate := TChatPinData.Create;
    AData := AUpdate;
    AUpdate.Kind := cpHeader;
    AUpdate.BubbleVariants := FChatBubbleVariants;
    AUpdate.ChatId := AChat.Id;
    AUpdate.Text := '  ' + ChatTitle(AChat);
    AUpdate.Accepted := not AChat.Closed;
    AUpdate.CanRename := AUpdate.Accepted and (AFrame.DraftPeer = '') and
      (not AChat.IsGroup or AOwner);
    if AChat.IsGroup then
    begin
      AUpdate.Text := AUpdate.Text + Format('  · %d 位成员', [Length(AChat.Members)]);
      if not AChat.Closed then
      begin
        AUpdate.GroupSecurity := AChat.GroupSecurity;
        AUpdate.GroupMembers := GroupMemberRows(AChat.Members, FContacts,
          FLocalProfile.PeerId, FLocalProfile.Name, DescribePeer);
      end;
      for AMember in AChat.Members do
        AUpdate.Hint := AUpdate.Hint + DescribePeer(AMember) +
          PeerSecurityCaption(AMember) + sLineBreak;
    end
    else
    begin
      APeer := ChatPeer(AChat);
      FSecurityPeer := APeer;
      APeerFound := False;
      for AIndex := 0 to High(FContacts) do
        if FContacts[AIndex].Id = APeer then
        begin
          APeerFound := True;
          ChatSecurityAction.Enabled := not AChat.Closed and (APeer <> '');
          if AIndex < Length(FPeerLinks) then
          begin
            FSecurityForcePlain := FPeerLinks[AIndex].ForcePlain;
            if FSecurityForcePlain then
              ChatSecurityAction.Caption := '恢复自动加密';
          end;
          if (AIndex < Length(FPeerLinks)) and
            (FPeerLinks[AIndex].Kind in [plLanDirect, plWanDirect, plRelayed]) then
          begin
            AUpdate.HasConnectionDetails := True;
            SendChatFileAction.Enabled := not AChat.Closed and (AFrame.DraftPeer = '') and
              (AIndex < Length(FPeerLinks)) and (FPeerLinks[AIndex].Security in [psPlain, psEncrypted]);
            AUpdate.Text := AUpdate.Text + '  · 在线';
            if AIndex < Length(FPeerLinks) then
            begin
              AUpdate.Text := AUpdate.Text + ' · ' + SecurityCaption(FPeerLinks[AIndex].Security,
                FPeerLinks[AIndex].PeerAuthenticated);
              case FPeerLinks[AIndex].Kind of
                plLanDirect: AUpdate.Hint := '局域网直连';
                plWanDirect:
                  if FPeerLinks[AIndex].HolePunched then
                    AUpdate.Hint := '打洞直连'
                  else
                    AUpdate.Hint := '广域网直连';
                plRelayed: AUpdate.Hint := '转发';
              end;
              if AUpdate.Hint <> '' then
                AUpdate.Hint := AUpdate.Hint + sLineBreak;
              AUpdate.Hint := AUpdate.Hint + SecurityCaption(FPeerLinks[AIndex].Security,
                FPeerLinks[AIndex].PeerAuthenticated);
            end;
          end
          else if (AIndex < Length(FPeerLinks)) and
            (FPeerLinks[AIndex].Kind = plDetecting) then
            AUpdate.Text := AUpdate.Text + '  · 检测中'
          else
            AUpdate.Text := AUpdate.Text + '  · 离线';
          Break;
        end;
      if not APeerFound then
        AUpdate.Text := AUpdate.Text + '  · 离线';
    end;
    APin := AFrame;
    APin.Receive(AData);
  end;
  ASidebar := TSidebarPinData.Create;
  AData := ASidebar;
  ASidebar.Kind := spGroupActions;
  ASidebar.GroupActions := AOwner;
  APin := ConversationSidebar;
  APin.Receive(AData);
end;

{作用：切换当前私聊的通信模式。使用位置：会话菜单。
 实现方法：明确确认明文后交给通讯所有者重连。写入时间：2026-12-02 02:00。}
procedure TP2PMainForm.ToggleChatSecurity(ASender: TObject);
var
  APeer: string;
  AForcePlain: Boolean;
begin
  APeer := FSecurityPeer;
  if (APeer = '') or not Assigned(FWorker) then
    Exit;
  AForcePlain := not FSecurityForcePlain;
  if AForcePlain and (MessageDlg('将与 ' + DescribePeer(APeer) + ' 的通信切换为明文？' +
    sLineBreak + '待发消息也可能以明文发送。若对方要求认证，对方也须明确选择明文。',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  FWorker.Submit(
    {作用：提交指定 Peer 的模式选择。使用位置：通讯线程。
     实现方法：更新本次运行的选择并重新建连。写入时间：2026-12-02 02:00。}
    procedure(const ACore: TP2PApplication)
    begin
      ACore.SetPeerPlainMode(APeer, AForcePlain);
    end);
end;

{作用：定位私聊对端。使用位置：标题、备注和连接状态。
 实现方法：查找会话中非本机的成员。写入时间：2026-11-29 12:00。}
function TP2PMainForm.ChatPeer(const AChat: TChatInfo): string;
var
  AMember: string;
begin
  for AMember in AChat.Members do
    if AMember <> FLocalProfile.PeerId then
      Exit(AMember);
  Result := '';
end;

{作用：解析会话显示名称。使用位置：会话列表与标题区。
 实现方法：私聊优先使用本机备注和当前 Peer 名称。写入时间：2026-11-29 12:00。}
function TP2PMainForm.ChatTitle(const AChat: TChatInfo): string;
var
  APeer, AName: string;
begin
  Result := AChat.Title;
  if AChat.IsGroup then
    Exit;
  APeer := ChatPeer(AChat);
  AName := DescribePeer(APeer);
  if (AName <> '') and (AName <> APeer) then
    Result := AName;
end;

{作用：编辑群名或本机好友备注。使用位置：标题编辑请求。
 实现方法：群名提交给群业务，备注保存到本机界面状态。写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.RenameChat(const AId: string);
var
  AChat: TChatInfo;
  AName, APeer: string;
begin
  for AChat in FChats do
    if (AChat.Id = AId) and not AChat.Closed then
    begin
      if AChat.IsGroup then
      begin
        if AChat.Owner <> FLocalProfile.PeerId then
          Exit;
        AName := AChat.Title;
        if InputQuery('编辑群名', '群名', AName) then
          FWorker.Submit(
            procedure(const ACore: TP2PApplication)
            begin
              ACore.Chat.RenameGroup(AId, AName);
            end);
      end
      else if Assigned(FUiState) then
      begin
        APeer := ChatPeer(AChat);
        if APeer = '' then
          Exit;
        AName := FUiState.ReadString('PeerRemarks', APeer, '');
        if InputQuery('编辑好友备注', '备注', AName) then
        begin
          AName := Trim(AName);
          if AName = '' then
            FUiState.DeleteKey('PeerRemarks', APeer)
          else
            FUiState.WriteString('PeerRemarks', APeer, AName);
          SaveChatSelection;
          RefreshLists;
          RefreshHeader;
        end;
      end;
      Exit;
    end;
end;

{作用：恢复上次选中的会话。使用位置：首个有效的通讯快照。
 实现方法：读取当前配置对应的界面状态，并按 ID 匹配可用会话。
 写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.RestoreChatSelection;
var
  ALastChat: string;
  AChat: TChatInfo;
begin
  if not FRestoreSelection or (FLocalProfile.PeerId = '') then
    Exit;
  FRestoreSelection := False;
  ALastChat := FUiState.ReadString('Window', 'SelectedChat', '');
  if ALastChat = '' then
    Exit;
  for AChat in FChats do
    if (AChat.Id = ALastChat) and not AChat.Closed then
    begin
      SelectChat(AChat.Id);
      Exit;
    end;
end;

{作用：保存当前选中的会话。使用位置：主窗体退出。
 实现方法：把会话 ID 写入当前配置对应的独立界面状态文件。
 写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.SaveChatSelection;
begin
  if not Assigned(FUiState) or FRestoreSelection then
    Exit;
  try
    FUiState.WriteString('Window', 'SelectedChat', FSelected);
    FUiState.UpdateFile;
  except
    on AError: EFCreateError do
      OutputDebugString(PChar(AError.Message));
  end;
end;

{ Purpose: Display a selected conversation. Usage: Sidebar or open command.
  Method: Reset display cursors and request a page from the background owner. }
procedure TP2PMainForm.SelectChat(const AId, ADraftPeer: string);
var
  AFrame: TChatFrame;
begin
  if FClosing or (AId = FSelected) then
    Exit;
  if FChatFrames.TryGetValue(FSelected, AFrame) then
    AFrame.Hide;
  FSelected := AId;
  EmptyConversation.Visible := AId = '';
  if AId <> '' then
  begin
    if not FChatFrames.TryGetValue(AId, AFrame) then
    begin
      AFrame := TChatFrame.Create(nil);
      AFrame.Name := '';
      FChatFrames.Add(AId, AFrame);
      AFrame.ChatId := AId;
      AFrame.DraftPeer := ADraftPeer;
      AFrame.OutputPin := Self;
      AFrame.Parent := ConversationPanel;
      AFrame.Align := alClient;
    end;
    AFrame.Show;
  end;
  RefreshLists;
  RefreshHeader;
  ReadHistory(AId, 0, False);
end;

{ Purpose: Fetch and display a page. Usage: Selection, history or a new message.
  Method: Perform all queries on the owner and queue only message values. }
procedure TP2PMainForm.ReadHistory(const AId: string; ABefore: Int64; AOlder: Boolean);
var
  AAfter: Int64;
  AFrame: TChatFrame;
begin
  if FClosing or not FChatFrames.TryGetValue(AId, AFrame) or AFrame.Pending then
    Exit;
  AAfter := AFrame.Newest;
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    var
      APage, AItems: TArray<TChatMessage>;
      ACursor: Int64;
      AReadVersion: UInt64;
      AIndex: Integer;
      AErrorText: string;
    begin
      try
        AReadVersion := ACore.Chat.Version;
        ACursor := ABefore;
        repeat
          APage := ACore.Chat.History(AId, ACursor, PageSize);
          if AOlder or (AAfter = 0) then
          begin
            AItems := APage;
            Break;
          end;
          for AIndex := High(APage) downto 0 do
            if APage[AIndex].Sequence > AAfter then
              AItems := AItems + [APage[AIndex]];
          if Length(APage) < PageSize then
            Break;
          ACursor := APage[0].Sequence;
        until ACursor <= AAfter;
      except
        on AError: Exception do
          AErrorText := AError.Message;
      end;
      TThread.Queue(FWorker,
        procedure
        var
          AFrame: TChatFrame;
          AUpdate: TChatPinData;
          AData: ICommData;
          AInput: ICommReceiver;
          ARow: Integer;
        begin
          if FClosing or not FChatFrames.TryGetValue(AId, AFrame) then
            Exit;
          AFrame.Pending := False;
          if AErrorText <> '' then
          begin
            ShowWorkerError(AErrorText);
            Exit;
          end;
          AUpdate := TChatPinData.Create;
          AData := AUpdate;
          AUpdate.ChatId := AId;
          AUpdate.Kind := cpHistory;
          AUpdate.Older := AOlder;
          AUpdate.Initial := AAfter = 0;
          AUpdate.HasOlder := Length(AItems) = PageSize;
          SetLength(AUpdate.Rows, Length(AItems));
          for ARow := 0 to High(AItems) do
          begin
            AUpdate.Rows[ARow].Text := AItems[ARow].Body;
            AUpdate.Rows[ARow].SenderName := DescribePeer(AItems[ARow].Sender);
            AUpdate.Rows[ARow].Outgoing := AItems[ARow].Outgoing;
            AUpdate.Rows[ARow].Kind := AItems[ARow].Kind;
            if AItems[ARow].Outgoing then
              AUpdate.Rows[ARow].Footer := '已提交';
            AUpdate.Rows[ARow].Sequence := AItems[ARow].Sequence;
          end;
          AInput := AFrame;
          AInput.Receive(AData);
          if FVersion > AReadVersion then
            ReadHistory(AId, 0, False);
        end);
    end);
  AFrame.Pending := True;
end;

{作用：为聊天历史读取一张图片。使用位置：当前气泡或预览请求。
 实现方法：通讯所有者读库，主线程按原会话和行序号回送。写入时间：2026-12-01 02:45。}
procedure TP2PMainForm.ReadChatImage(const AId: string; ASequence: Int64; AKind: TChatPinKind);
begin
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    var
      AImage: TBytes;
    begin
      try
        AImage := ACore.Chat.ReadImage(AId, ASequence);
      except
        on AError: Exception do
          AImage := nil;
      end;
      TThread.Queue(FWorker,
        procedure
        var
          AFrame: TChatFrame;
          AUpdate: TChatPinData;
          AData: ICommData;
          APin: ICommReceiver;
        begin
          if FClosing or not FChatFrames.TryGetValue(AId, AFrame) then
            Exit;
          AUpdate := TChatPinData.Create;
          AData := AUpdate;
          AUpdate.ChatId := AId;
          AUpdate.Kind := AKind;
          AUpdate.Sequence := ASequence;
          AUpdate.ImageData := AImage;
          APin := AFrame;
          APin.Receive(AData);
        end);
    end);
end;

{ Purpose: Request new history. Usage: A changed worker snapshot.
  Method: Fetch only messages following the newest displayed sequence. }
procedure TP2PMainForm.AppendNewHistory;
var
  AId: string;
begin
  for AId in FChatFrames.Keys do
    ReadHistory(AId, 0, False);
end;


{ Purpose: Open a private conversation. Usage: Contact selection.
  Method: Pass a peer ID to the worker and select the resulting conversation. }
procedure TP2PMainForm.OpenPrivate(ASender: TObject);
var
  APeer, AId: string;
  AChat: TChatInfo;
begin
  APeer := SelectedPeer;
  if APeer = '' then
  begin
    FStatus.Caption := '请选择联系人';
    Exit;
  end;
  AId := TDirectChatSession.SharedId(FLocalProfile.PeerId, APeer);
  ShowMessages(nil);
  for AChat in FChats do
    if AChat.Id = AId then
    begin
      SelectChat(AId);
      Exit;
    end;
  SelectChat(AId, APeer);
end;

{ Purpose: Create a group. Usage: The group button.
  Method: Collect the title, then submit the operation to the owner. }
procedure TP2PMainForm.NewGroup(ASender: TObject);
var
  ATitle: string;
begin
  ATitle := '';
  if InputQuery('创建群聊', '群聊名称', ATitle) then
    FWorker.Submit(
      procedure(const ACore: TP2PApplication)
      var
        AId: string;
      begin
        AId := ACore.Chat.CreateGroup(ATitle);
        TThread.Queue(FWorker, procedure
      begin
        ShowMessages(nil);
        SelectChat(AId);
      end);
      end);
end;

{ Purpose: Invite a peer. Usage: Group owner action.
  Method: Submit captured identifiers. }
procedure TP2PMainForm.Invite(ASender: TObject);
var
  AId, APeer: string;
begin
  AId := FSelected;
  APeer := SelectedPeer;
  if APeer = '' then
    FStatus.Caption := '请在联系人中选择要邀请的成员'
  else
    FWorker.InviteToGroup(AId, APeer, DescribePeer(APeer),
      procedure(AText: string)
      begin
        if not FClosing then
          FStatus.Caption := AText;
      end);
end;

{ Purpose: Remove a peer. Usage: Group owner action.
  Method: Submit captured identifiers. }
procedure TP2PMainForm.Remove(ASender: TObject);
var
  AId, APeer: string;
begin
  AId := FSelected;
  APeer := SelectedPeer;
  if APeer = '' then
    FStatus.Caption := '请在联系人中选择要移除的成员'
  else
    FWorker.Submit(procedure(const ACore: TP2PApplication) begin ACore.Chat.RemoveMember(AId, APeer) end);
end;

{ Purpose: Dissolve a group. Usage: Group owner confirmation.
  Method: Submit the selected ID after the local dialog. }
procedure TP2PMainForm.Leave(ASender: TObject);
var
  AId: string;
begin
  AId := FSelected;
  if MessageDlg('离群将解散此群聊。继续吗？', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    FWorker.Submit(procedure(const ACore: TP2PApplication) begin ACore.Chat.LeaveGroup(AId) end);
end;

{作用：分派聊天实例请求。使用位置：聊天 Frame 输出 PIN。
 实现方法：校验会话实例并提交历史或发送命令。写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.Receive(const AData: ICommData);
var
  ARequest: TChatPinData;
  ASidebar: TSidebarPinData;
  AFriend: TFriendPinData;
  AFriendId: string;
  AAccept: Boolean;
  AFrame: TChatFrame;
  AId, AText, ADraftPeer: string;
  AIsImage: Boolean;
  AImage: TBytes;
  ASequence: Int64;
begin
  if FClosing then
    Exit;
  if AData is TBoardPinData then
  begin
    SendBoardOperations(AData as TBoardPinData);
    Exit;
  end;
  if AData is TFriendPinData then
  begin
    AFriend := AData as TFriendPinData;
    AFriendId := AFriend.DecisionId;
    AAccept := AFriend.Accepted;
    FWorker.Submit(
      procedure(const ACore: TP2PApplication)
      begin
        ACore.Chat.DecideFriend(AFriendId, AAccept);
      end);
    Exit;
  end;
  if AData is TSidebarPinData then
  begin
    ASidebar := AData as TSidebarPinData;
    FSelectedPeer := ASidebar.PeerId;
    case ASidebar.Kind of
      spSelectChat: SelectChat(ASidebar.ChatId);
      spOpenPrivate: OpenPrivate(nil);
      spNewGroup: NewGroup(nil);
      spInvite: Invite(nil);
      spRemove: Remove(nil);
      spLeave: Leave(nil);
    end;
    Exit;
  end;
  if not (AData is TChatPinData) then
    Exit;
  ARequest := AData as TChatPinData;
  AId := ARequest.ChatId;
  if not FChatFrames.TryGetValue(AId, AFrame) then
    Exit;
  if ARequest.Kind = cpLoadOlder then
  begin
    ReadHistory(AId, AFrame.Oldest, True);
    Exit;
  end;
  if ARequest.Kind = cpRename then
  begin
    RenameChat(AId);
    Exit;
  end;
  if ARequest.Kind in [cpThumbnail, cpPreviewImage] then
  begin
    ReadChatImage(AId, ARequest.Sequence, ARequest.Kind);
    Exit;
  end;
  if not (ARequest.Kind in [cpSend, cpSendImage]) then
    Exit;
  AText := ARequest.Text;
  AIsImage := ARequest.Kind = cpSendImage;
  AImage := ARequest.ImageData;
  ASequence := ARequest.Sequence;
  ADraftPeer := AFrame.DraftPeer;
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    var
      ACount: Integer;
      AFailure: string;
      AHasException: Boolean;
    begin
      AHasException := False;
      try
        if AIsImage then
          ACount := ACore.Chat.SendImage(AId, ADraftPeer, AImage)
        else if ADraftPeer = '' then
          ACount := ACore.Chat.SendText(AId, AText)
        else
          ACount := ACore.Chat.SendDirectText(ADraftPeer, AText);
        if ACount = 0 then
          AFailure := '已保存在本机，等待对方上线同步';
      except
        on AError: Exception do
        begin
          AFailure := AError.Message;
          AHasException := True;
        end;
      end;
      TThread.Queue(FWorker,
        procedure
        var
          ATarget: TChatFrame;
          AResult: TChatPinData;
          APayload: ICommData;
          APin: ICommReceiver;
        begin
          if FClosing then
            Exit;
          if AHasException then
            ShowWorkerError('消息发送失败：' + AFailure);
          if not FChatFrames.TryGetValue(AId, ATarget) then
            Exit;
          AResult := TChatPinData.Create;
          APayload := AResult;
          AResult.Kind := cpSendResult;
          AResult.ChatId := AId;
          AResult.Text := AText;
          AResult.IsImage := AIsImage;
          AResult.Sequence := ASequence;
          AResult.Accepted := not AHasException;
          AResult.Hint := AFailure;
          APin := ATarget;
          APin.Receive(APayload);
          if (FSelected = AId) and AResult.Accepted then
            if AFailure <> '' then
              FStatus.Caption := AFailure
            else
              FStatus.Caption := '消息已提交';
        end);
    end);
end;

{作用：预留后台新消息提醒。使用位置：Worker 的 VCL 回调。
 实现方法：保留空实现，等提醒方式确定。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.NotifyIncomingChat(const AChatId: string);
begin
end;

{作用：显示已入群提示。使用位置：通讯 Worker 的 VCL 入群回调。
 实现方法：在状态栏显示群名称，保留当前页面。写入时间：2026-12-12 01:07。}
procedure TP2PMainForm.NotifyGroupJoined(const AChatId, ATitle: string);
begin
  if not FClosing then
    FStatus.Caption := Format('已加入群聊「%s」', [ATitle]);
end;

{ Purpose: Render current snapshots. Usage: A queued worker notification.
  Method: Update VCL controls using value copies on the main thread. }
procedure TP2PMainForm.RefreshView(ASender: TObject);
var
  AView: TCommView;
  AIndex: Integer;
  AChat: TChatInfo;
  AFound, AWasOpen: Boolean;
  AFrame: TChatFrame;
begin
  if FClosing then
    Exit;
  AView := FWorker.Snapshot;
  if FCheckStartup then
  begin
    Application.Terminate;
    Exit;
  end;
  FLocalProfile := AView.LocalProfile;
  FChatBubbleVariants := AView.ChatBubbleVariants;
  if (AView.LocalProfile.Name <> '') and (Caption <> 'Delphi P2P - ' + AView.LocalProfile.Name) then
    Caption := 'Delphi P2P - ' + AView.LocalProfile.Name;
  if FRestoreSelection or (FVersion <> AView.Version) then
  begin
    FVersion := AView.Version;
    AWasOpen := False;
    for AChat in FChats do
      if AChat.Id = FSelected then
      begin
        AWasOpen := not AChat.Closed;
        Break;
      end;
    RefreshLists;
    RefreshBoardForms;
    RestoreChatSelection;
    if FSelected <> '' then
    begin
      AFound := False;
      for AChat in FChats do
        if AChat.Id = FSelected then
        begin
          AFound := not AChat.Closed or not AWasOpen;
          Break;
        end;
      if not AFound and (not FChatFrames.TryGetValue(FSelected, AFrame) or
        (AFrame.DraftPeer = '')) then
        SelectChat('');
    end;
    RefreshHeader;
    AppendNewHistory;
  end
  else if Length(FPeerLinks) <> Length(AView.PeerLinks) then
  begin
    RefreshLists;
    RefreshHeader;
  end
  else
    for AIndex := 0 to High(FPeerLinks) do
      if (FPeerLinks[AIndex].Kind <> AView.PeerLinks[AIndex].Kind) or
        (FPeerLinks[AIndex].HolePunched <> AView.PeerLinks[AIndex].HolePunched) or
        (FPeerLinks[AIndex].Security <> AView.PeerLinks[AIndex].Security) or
        (FPeerLinks[AIndex].PeerAuthenticated <> AView.PeerLinks[AIndex].PeerAuthenticated) or
        (FPeerLinks[AIndex].ForcePlain <> AView.PeerLinks[AIndex].ForcePlain) then
      begin
        RefreshLists;
        RefreshHeader;
        Break;
      end;
  RefreshFriends(AView);
  RefreshFileTransfers;
  if (FStableForm <> nil) and FStableForm.Visible and
    (GetTickCount64 - FLastStableRefresh >= 1000) then
  begin
    FLastStableRefresh := GetTickCount64;
    FStableForm.RefreshStats(AView);
  end;
end;

{ Purpose: Open the diagnostics view. Usage: Stable menu.
  Method: Populate the modeless form with the latest published snapshot. }
procedure TP2PMainForm.ShowStableStats(ASender: TObject);
begin
  if FStableForm = nil then
    FStableForm := TStableForm.Create(Self);
  FLastStableRefresh := GetTickCount64;
  FStableForm.RefreshStats(FWorker.Snapshot);
  FStableForm.MonitorPages.ActivePage := FStableForm.StablePage;
  FStableForm.Show;
  FStableForm.BringToFront;
end;


{ Purpose: Open the standalone transfer window. Usage: Menu or a new invitation.
  Method: Create one owned window and inject the read-only task view and commands. }
procedure TP2PMainForm.ShowFileTransfers(ASender: TObject);
begin
  if FFileForm = nil then
    FFileForm := TFileTransferForm.CreateForTransfers(Self, FWorker);
  FFileForm.Refresh;
  FFileForm.Show;
  FFileForm.BringToFront;
end;

{作用：打开共享文件窗口。使用位置：文件菜单动作。
 实现方法：复用已创建的窗体，连接通讯 Worker 和原传输窗口。
 写入时间：2026-12-01 10:00。}
procedure TP2PMainForm.ShowSharedFiles(ASender: TObject);
begin
  if not Assigned(FWorker) then
    Exit;
  if not Assigned(FSharedFilesForm) then
    FSharedFilesForm := TSharedFilesForm.Create(Self);
  FSharedFilesForm.ShowFor(FWorker, ShowFileTransfers);
end;

{作用：打开 P2P Blog 窗口。使用位置：主菜单 Blog 动作。
 实现方法：复用主窗体持有的窗口并连接通讯 Worker。写入时间：2026-12-01 16:34。}
procedure TP2PMainForm.ShowBlog(ASender: TObject);
begin
  if not Assigned(FWorker) then
    Exit;
  if not Assigned(FBlogForm) then
    FBlogForm := TBlogForm.Create(Self);
  FBlogForm.ShowFor(FWorker);
end;

{作用：发送文件给当前私聊对端。使用位置：文件菜单。
 实现方法：复用传输窗口的发送入口，并传入当前会话对端 ID。写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.SendChatFile(ASender: TObject);
var
  AChat: TChatInfo;
  APeer: string;
begin
  if not SendChatFileAction.Enabled then
    Exit;
  for AChat in FChats do
    if AChat.Id = FSelected then
    begin
      APeer := ChatPeer(AChat);
      if APeer <> '' then
      begin
        ShowFileTransfers(ASender);
        FFileForm.SendToPeer(APeer);
      end;
      Exit;
    end;
end;

{ Purpose: Refresh transfer display and announce new offers. Usage: Owner-thread tick.
  Method: Refresh at a limited rate and open the window once per incoming offer. }
procedure TP2PMainForm.RefreshFileTransfers;
var
  ANow: UInt64;
  ATask: TFileTaskSnapshot;
  AOfferId: string;
  ASeen: Boolean;
begin
  ANow := GetTickCount64;
  if ANow - FLastFileRefresh < 250 then
    Exit;
  FLastFileRefresh := ANow;
  for ATask in FWorker.Snapshot.Files do
    if ATask.Status = ftsPending then
    begin
      ASeen := False;
      for AOfferId in FShownOffers do
        if AOfferId = ATask.Id then
        begin
          ASeen := True;
          Break;
        end;
      if not ASeen then
      begin
        FShownOffers := FShownOffers + [ATask.Id];
        ShowFileTransfers(Self);
      end;
    end;
  if (FFileForm <> nil) and FFileForm.Visible then
    FFileForm.Refresh;
end;

end.
