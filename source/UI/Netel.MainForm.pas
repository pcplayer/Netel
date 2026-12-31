unit Netel.MainForm;

interface

uses
  System.Classes, System.Types, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics, P2P.Chat.Intf,
  P2P.Storage.Intf, P2P.Connection.Intf, Vcl.Controls, System.Generics.Collections, System.IniFiles,
  P2P.FileTransfers.Intf, P2P.FileTransferForm, P2P.CommWorker, P2P.StableForm,
  Netel.Update, Winapi.Messages, P2P.PeerDatabaseForm, P2P.Application, P2P.ConversationSidebar,
  P2P.ChatFrame, P2P.Comm.Intf, P2P.FriendRequestsFrame, Daisy.VCL.Dock, P2P.Settings,
  P2P.ErrorForm, Vcl.ActnList, P2P.SharedFilesForm, P2P.BoardFrame, P2P.BoardForm,
  P2P.Board.Data, Netel.Navigation, Netel.Content, Netel.ChatList, Netel.ContactList,
  Netel.ContactPage, Netel.PeerSpeed.Intf, Netel.ModuleMenu, Netel.BlogMenu, Netel.ToolsMenu, Netel.SettingsPage,
  P2P.BlogWriterFrame, P2P.BlogRemoteFrame, P2P.BlogSubscribersFrame, P2P.BlogPin,
  Netel.SharesPage, Netel.IdentityPage, Netel.AccessPage, Netel.TransfersPage,
  Netel.StablePage, Netel.PeerDatabasePage, Daisy.VCL.FormStyler, Vcl.Menus,
  Netel.Desktop.Service, Netel.Desktop.Viewer, Netel.Desktop.AccessPage,
  P2P.Desktop.Access, P2P.Desktop.Grants,
  P2P.Desktop.Types, P2P.Desktop.Input, P2P.Desktop.Stream.Intf, Netel.Rdp.Service,
  Netel.Voice.Intf, Netel.Voice.Dialog,
  Netel.Vpn.Bridge, Netel.Vpn.Commands, Netel.Vpn.AccessPage, Netel.OwnerServices, P2P.Peer.Intf;

type
  TP2PMainForm = class(TForm, ICommReceiver)
    MenuActions: TActionList;
    ShowMessagesAction, NewGroupAction, ShowContactsAction: TAction;
    SendChatFileAction, ShowFileTransfersAction, ShowStableStatsAction, ShowPeerDatabaseAction: TAction;
    ShowSharedFilesAction, ShowBoardAction, ShowBlogAction: TAction;
    GroupVoiceAction: TAction;
    ContactMessageAction, ContactVoiceAction, ContactSendFileAction: TAction;
    ContactViewBlogAction, ContactViewSharesAction, ContactShareScreenAction, ContactDeleteFriendAction: TAction;
    ContactSecurityAction: TAction;
    VpnConnectAction, VpnDisconnectAction, VpnConfigureAction, VpnStatusAction: TAction;
    Navigation: TNetelNavigation;
    Content: TNetelContent;
    FormStyler: TDaisyFormStyler;
    TrayIcon: TTrayIcon;
    TrayMenu: TPopupMenu;
    TrayHeaderItem, TrayLine1Item, TrayOpenItem: TMenuItem;
    TrayMessagesItem, TrayFilesItem, TrayLine2Item: TMenuItem;
    TrayCopyItem, TrayFolderItem, TrayLine3Item: TMenuItem;
    TrayWarningItem, TrayEndItem, TrayStopItem: TMenuItem;
    TrayPauseItem, TrayVpnItem, TrayStatusItem: TMenuItem;
    TrayDisconnectItem, TrayLine4Item, TrayConfigureItem: TMenuItem;
    TrayAccessItem, TrayLine5Item, TraySettingsItem: TMenuItem;
    TrayUpdateItem, TrayPublishItem, TrayAboutItem, TrayLine6Item, TrayExitItem: TMenuItem;
    TrayHeaderAction, TrayOpenAction, TrayMessagesAction: TAction;
    TrayFilesAction, TrayCopyAction, TrayFolderAction: TAction;
    TrayWarningAction, TrayPauseAction, TrayStatusAction: TAction;
    TrayDisconnectAction, TrayConfigureAction, TrayAccessAction: TAction;
    TrayUpdateAction, TrayPublishAction, TraySettingsAction, TrayAboutAction, TrayExitAction: TAction;
    DesktopMenu: TPopupMenu;
    DesktopOfferItem, DesktopAssistItem, DesktopWatchItem, DesktopRequestItem,
    DesktopGroupOfferItem, DesktopGroupWatchItem,
    DesktopStopItem,
    DesktopPauseItem, DesktopEndControlItem,
    DesktopRemoveViewerItem: TMenuItem;
    DesktopJpegOfferItem, DesktopJpegAssistItem, DesktopJpegWatchItem, DesktopJpegControlItem,
    DesktopJpegGroupItem, DesktopRdpItem, DesktopRdpStopItem: TMenuItem;
    DesktopOfferAction, DesktopAssistAction, DesktopWatchAction, DesktopRequestAction: TAction;
    DesktopGroupOfferAction, DesktopGroupWatchAction, DesktopStopAction, DesktopPauseAction: TAction;
    DesktopEndControlAction, DesktopRemoveViewerAction: TAction;
    DesktopJpegOfferAction, DesktopJpegAssistAction, DesktopJpegWatchAction, DesktopJpegControlAction,
    DesktopJpegGroupAction, DesktopRdpAction, DesktopRdpStopAction: TAction;
    InviteAction, RemoveAction, LeaveAction, OpenTransfersWindowAction: TAction;
    procedure TrayPopup(ASender: TObject);
    procedure TrayExecute(ASender: TObject);
    procedure GroupVoiceClick(ASender: TObject);
    procedure ContactVoiceClick(ASender: TObject);
    procedure ContactVpnClick(ASender: TObject);
    procedure DesktopActionExecute(ASender: TObject);
    procedure OpenContactDesktop(ASender: TObject);
    procedure RestoreFromTray(ASender: TObject);
    procedure OpenPrivate(ASender: TObject);
    procedure Invite(ASender: TObject);
    procedure Remove(ASender: TObject);
    procedure Leave(ASender: TObject);
    procedure ShowMessages(ASender: TObject);
    procedure ShowContacts(ASender: TObject);
    procedure Navigate(ASender: TObject; AIndex: Integer);
    procedure AddFriend(ASender: TObject);
    procedure OpenIdentityPage(const AImportPeerId: string);
    procedure OpenDevice(const ADevice: TDeviceChoice; AFile: Boolean);
    procedure ShowAccountInvitation(const AId, ANote: string);
    procedure ChooseSelfFile;
    procedure AddSelectedPeer(ASender: TObject);
    procedure ImportSelectedKey(ASender: TObject);
    procedure ShowGroups(ASender: TObject);
    procedure ShowIdentity(ASender: TObject);
    procedure ToggleContactSecurity(ASender: TObject);
    procedure ShowFriendRequests(ASender: TObject);
    procedure NewGroup(ASender: TObject);
    procedure ShowPeerDatabase(ASender: TObject);
    procedure ShowStableStats(ASender: TObject);
    procedure ShowFileTransfers(ASender: TObject);
    procedure ShowTransfersWindow(ASender: TObject);
    procedure SendChatFile(ASender: TObject);
    procedure SendContactFile(ASender: TObject);
    procedure ViewContactBlog(ASender: TObject);
    procedure ViewContactShares(ASender: TObject);
    procedure DeleteContactFriend(ASender: TObject);
    procedure ShowSharedFiles(ASender: TObject);
    procedure ShowBlog(ASender: TObject);
    procedure ShowBoard(ASender: TObject);
  private
    FWorker: TCommWorker;
    FSelectedPeerStatus: string;
    FPendingUpdate: string;
    FCheckingExit, FUpdateLaunched, FUpdateReady: Boolean;
    FTrayVersion, FReceiveFolder, FTrayVpnPeer, FDesktopController: string;
    FTrayPause: Boolean;
    FServices: TNetelOwnerServices; // 借用 Worker 持有的服务，只在通讯线程读取。
    FVoiceDialog: TNetelVoiceDialog;
    FVoiceBusy: Boolean;
    FDesktopStatusText, FRdpStatusText: string;
    FVpnStatusText: string;
    FVpnUi: TNetelVpnParameters;
    FVpnAccessPage: TNetelVpnAccessPage;
    FVpnLastPeer: string;
    FVpnOutgoing: Boolean;
    FVpnPending: Boolean;
    FDesktopFrames: TDictionary<TGUID, TDesktopFrame>;
    FDesktopViewers: TDictionary<TGUID, TNetelDesktopViewer>;
    FDesktopFrameQueued, FDesktopPaused, FDesktopPausePending, FDesktopHotKey: Boolean;
    FDesktopMenuPeer, FDesktopMenuGroup: string;
    FDesktopActiveGroup: TGUID;
    FSelectedPeerOnline: Boolean;
    FSelectedFriendState: TContactFriendState;
    FStatus: TLabel;
    FActiveMenu: TFrame;
    FActivePage: TControl;
    FChatList: TNetelChatList;
    FContactList: TNetelContactList;
    FContactPage: TNetelContactPage;
    FFilesMenu: TNetelModuleMenu;
    FBlogMenu: TNetelBlogMenu;
    FToolsMenu: TNetelToolsMenu;
    FTransfersPage: TNetelTransfersPage;
    FSettingsPage: TNetelSettingsPage;
    FDesktopAccessPage: TNetelDesktopAccessPage;
    FFileSelection, FBlogSelection, FToolSelection: Integer;
    FTitleOrigin, FWindowOrigin: TPoint;
    FTitleMoved: Boolean;
    FLocalProfile: TPeerProfile;
    FFriendProfileVersion: UInt64;
    FFriendProfiles: TArray<TPeerProfile>;
    FFriendProfileIndex: TDictionary<string, Integer>;
    FChatAvatarPictures: TObjectDictionary<string, TPicture>;
    FLastInvitation, FLastDeviceStatus: string;
    FAccessPage: TNetelAccessPage;
    FIdentityForm: TNetelIdentityPage;
    FFriendFrame: TFriendRequestsFrame;
    FPeerDatabaseForm: TNetelPeerDatabasePage;
    FCheckStartup: Boolean;
    FNavigationPage: Integer;
    FSelectedPeer: string;
    FSelectedPeerForcePlain: Boolean;
    FChatBubbleVariants: TChatBubbleVariants;
    FFileForm: TFileTransferForm;
    FSharedFilesForm: TNetelSharesPage;
    FBlogPages: array[0..2] of TFrame;
    FStableForm: TNetelStablePage;
    FErrorForm: TErrorForm;
    FLastStableRefresh: UInt64;
    FLastFileRefresh: UInt64;
    FShownOffers: TArray<string>;
    FContacts: TArray<TContact>;
    FPeerLinks: TArray<TPeerLink>;
    FChats: TArray<TChatInfo>;
    FSelectedAccount: TChatInfo;
    FNextAccountRead: UInt64;
    FSelected: string;
    FRestoreSelection: Boolean;
    FUiState: TMemIniFile;
    FClosing: Boolean;
    FChatFrames: TObjectDictionary<string, TChatFrame>;
    FBoardForms: TObjectDictionary<string, TBoardForm>;
    FVersion: UInt64;
    function CanSubmitUiCommand(AShowFailure: Boolean): Boolean;
    function SubmitUiCommand(const ACommand: TCommCommand; AShowFailure: Boolean): Boolean;
    procedure QueueDesktopNotice(const ANotice: TDesktopNotice);
    procedure QueueRdpNotice(const ANotice: TRdpNotice);
    procedure SubmitVpnGrant(AAction: TVpnGrantAction; const ARow: TVpnGrantRow);
    procedure RefreshTray(const AView: TCommView);
    function ChooseTrayVpnPeer: string;
    procedure RunVpnAction(ASender: TObject; const ATarget: string);
    procedure RefreshVpnActions;
    procedure QueueVpnParameters(const AParameters: TNetelVpnParameters);
    procedure SubmitVpn(AOperation: TVpnOperation; const APeer: string; const AOriginal: TSettingsSnapshot;
      const AInput: TNetelVpnParameters);
    procedure QueueVoiceNotice(const ANotice: TVoiceNotice);
    procedure SubmitVoice(AAction: TVoiceAction; const APeer, ACallId: string);
    procedure RefreshVoiceAction;
    procedure QueueVpnNotice(const AText: string);
    procedure ShowRdpNotice(const ANotice: TRdpNotice);
    procedure RefreshDesktopStatus;
    procedure ExecuteDesktopCommand(ACommand: Integer);
    procedure SubmitDesktopPause(APause: Boolean);
    procedure QueueDesktopFrame(const AId: TGUID; const AFrame: TDesktopFrame);
    procedure ShowDesktopNotice(const ANotice: TDesktopNotice);
    procedure ShowDesktopChatNotice(const ANotice: TDesktopNotice; const APeerName: string);
    procedure DisplayDesktopFrames;
    procedure OpenDesktopMenu(ASender: TObject);
    procedure PopupDesktopMenu(const APeer, AGroup: string; const APoint: TPoint);
    function ChooseDesktopDisplay(const APrompt: string; ASaved: Boolean;
      out ADisplayId: string): Boolean;
    procedure DesktopInputEvent(const AId: TGUID; AKind: TDesktopInputKind; AX, AY, AValue: Integer);
    procedure RecoverDesktopInput(const AId: TGUID; ADisconnect: Boolean);
    procedure DesktopRelease(const AId: TGUID);
    procedure DesktopEndControl(const AId: TGUID);
    procedure DesktopRequestControl(const AId: TGUID);
    procedure DesktopDisconnect(const AId: TGUID);
    procedure DesktopEmergencyPause(var AMessage: TMessage); message WM_HOTKEY;
    procedure Mount(AFrame: TFrame; AHost: TWinControl);
    procedure ActivateModule(AIndex: Integer; AMenu: TFrame);
    procedure ActivatePage(APage: TControl);
    procedure RefreshContactPage;
    function StartPeerSpeedTest(const APeerId: string; const AId: TGUID;
      ADirection: TPeerSpeedDirection): Boolean;
    procedure SendPeerEcho(const APeerId, AText: string; const ARequestId: TGUID;
      ADeadline: UInt64);
    procedure ContactFriendClick(ASender: TObject);
    function PeerName(const AId, AProfileName: string): string;
    procedure ChooseFile(ASender: TObject; AIndex: Integer);
    procedure ChooseBlog(ASender: TObject; AIndex: Integer);
    procedure ChooseTool(ASender: TObject; AIndex: Integer);
    procedure ApplyLocalProfile(const AProfile: TPeerProfile);
    procedure ApplyFriendProfiles(const AView: TCommView);
    function TryGetFriendProfile(const APeerId: string; out AProfile: TPeerProfile): Boolean;
    procedure RefreshChatAvatars;
    function ResolveChatAvatar(const APeerId: string; AOutgoing: Boolean): TPicture;
    procedure SaveLocalAvatar(const AEncoded: string);
    procedure SubmitDesktopGrant(AAction: TGrantAction; const AGrant: TDesktopAccessGrant);
    procedure TitleMouseDown(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure TitleMouseMove(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
    procedure TitleMouseUp(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure ToggleMaximize(ASender: TObject);
    procedure ToggleTopmost(ASender: TObject);
    procedure MinimizeWindow(ASender: TObject);
    procedure CloseWindow(ASender: TObject);
    procedure RepaintTitleButtons(ASender: TObject);
    procedure WMNCHitTest(var AMessage: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMGetMinMaxInfo(var AMessage: TWMGetMinMaxInfo); message WM_GETMINMAXINFO;
    procedure WMSize(var AMessage: TWMSize); message WM_SIZE;
  protected
    function CloseQuery: Boolean; override;
    procedure CreateParams(var AParams: TCreateParams); override;
  private
    procedure RunUpdate(APublish: Boolean);
    procedure UpdateResult(const APackage: TUpdatePackage; const AMessage: string);
    procedure InstallUpdate(ARestart: Boolean);
    function ChooseGroupPeer(AInvite: Boolean): string;
    function SelectedPeer: string;
    function DescribePeer(const AId: string): string;
    function PeerLabel(const AId: string; AIncludeName: Boolean; out AOriginalLabel: string): string;
    function PeerSecurityCaption(const AId: string): string;
    procedure Receive(const AData: ICommData);
    procedure RefreshLists;
    procedure SetSidebarAvatar(var ARow: TSidebarRow; const APeerId: string);
    function ChatSidebarRow(const AChat: TChatInfo): TSidebarRow;
    procedure RefreshFriends(const AView: TCommView);
    procedure ConfirmFriend(const AId, AName: string);
    procedure RefreshHeader;
    function PeerChat(const APeer: string): TChatInfo;
    function AccountAnchor(const AChat: TChatInfo): string;
    function OnlineDevices(const AChat: TChatInfo): Integer;
    procedure MarkAccountRead(const AId: string; ASequence: Int64);
    function ChatPeer(const AChat: TChatInfo): string;
    function ChatTitle(const AChat: TChatInfo; AIncludeName: Boolean = False): string;
    procedure RenameChat(const AId: string);
    procedure SavePeerRemark(const APeerId, ARemark: string);
    procedure RestoreChatSelection;
    procedure LoadUiState(const AText: string);
    procedure SaveChatSelection(AOnExit: Boolean = False);
    procedure DeleteChat(const AChatId: string);
    procedure SelectChat(const AId: string; const ADraftPeer: string = '');
    function ChatFrameFor(const AId, ADraftPeer: string): TChatFrame;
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
    procedure ReadChatAttachment(const AId: string; ASequence: Int64; AKind: TChatPinKind);
    procedure RefreshFileTransfers;
  public
    constructor Create(AOwner: TComponent); override;
    procedure StartCommunications(ACheckStartup: Boolean; const AAppVersion: string);
    procedure BeforeDestruction; override;
    destructor Destroy; override;
  end;

implementation

uses
  System.SysUtils, System.StrUtils, System.DateUtils, System.UITypes, Vcl.Dialogs,
  Netel.UpdateHost, System.IOUtils, Vcl.Clipbrd, Netel.Vpn.Dialog, Netel.Voice.Windows,
  Winapi.Windows, P2P.DirectChatSession, P2P.Json, P2P.FirebirdStore,
  P2P.SecureChannel, P2P.Protocol, Winapi.MultiMon, Daisy.Theme, Netel.Avatar,
  Netel.GroupPeerDialog, Netel.Desktop.DisplayDialog, P2P.Desktop.Displays, Winapi.ShellAPI;

{$R *.dfm}

const
  DESKTOP_EMERGENCY_HOTKEY = $4E54;
  PageSize = 50;
  NAV_MESSAGES = 0;
  NAV_CONTACTS = 1;
  NAV_FILES = 2;
  NAV_BLOG = 3;
  NAV_TOOLS = 4;
  ACCOUNT_WARNING_CAPTION = '对方的账号可能不可信';

{作用：显示对端认证与加密状态。使用位置：联系人与私聊标题。
 实现方法：将会话快照状态转换为用户可读文案。写入时间：2026-12-02 01:02。}
function SecurityCaption(const ALink: TPeerLink): string;
const
  FAILURE_CAPTIONS: array[TSecureHandshakeFailure] of string = (
    '设备协商失败', '对端拒绝握手 · 请查看对端连接日志', '设备握手版本不兼容',
    '对端通信模式无效', '双方通信模式冲突', '本机设备签名身份不可用',
    '设备验签失败 · 请核对对方 PeerID 和公钥指纹', '会话密钥建立失败', '会话密钥确认失败');
begin
  case ALink.Security of
    psPlain: Result := '明文 · 设备未认证';
    psEncrypted:
      if ALink.PeerAuthenticated then
        Result := '已加密 · 设备已认证'
      else
        Result := '已加密 · 设备未认证';
    psFailed, psSignatureFailed: Result := FAILURE_CAPTIONS[ALink.HandshakeFailure];
  else
    Result := '正在协商';
  end;
  if ALink.AccountWarning then
    Result := Result + ' · ' + ACCOUNT_WARNING_CAPTION;
end;

{作用：生成好友资料中的连接阶段文字。
 使用位置：VCL 主线程刷新好友状态行时。
 实现方法：按发现步骤排列活动阶段，只拼接当前快照包含的项目。
 写入时间：2026-12-14 02:20。}
function PeerConnectionStageCaption(AStages: TPeerConnectionStages): string;
const
  STAGE_CAPTIONS: array[TPeerConnectionStage] of string = (
    '局域网广播', '局域网探测', '广域网探测', '等待连接服务节点',
    '从服务节点读取对方广域网 IP/PORT', '从局域网好友读取对方广域网 IP/PORT',
    '发起打洞', '收到打洞通知', '等待连接握手确认', '正在建立转发连接', '等待重试');
var
  AStage: TPeerConnectionStage;
begin
  Result := '';
  for AStage := Low(TPeerConnectionStage) to High(TPeerConnectionStage) do
    if AStage in AStages then
    begin
      if Result <> '' then
        Result := Result + ' · ';
      Result := Result + STAGE_CAPTIONS[AStage];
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
        Exit(' · ' + SecurityCaption(FPeerLinks[AIndex]));
      Break;
    end;
  Result := ' · 离线';
end;

{作用：初始化客户端窗口。使用位置：Application.CreateForm。
 实现方法：载入主窗体 DFM 并连接各 Frame 的业务入口与头像解析。
 写入时间：2026-12-05 00:24（补注）。}
constructor TP2PMainForm.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FChatFrames := TObjectDictionary<string, TChatFrame>.Create([doOwnsValues]);
  FFriendProfileIndex := TDictionary<string, Integer>.Create;
  FChatAvatarPictures := TObjectDictionary<string, TPicture>.Create([doOwnsValues]);
  FBoardForms := TObjectDictionary<string, TBoardForm>.Create([doOwnsValues]);
  FDesktopFrames := TDictionary<TGUID, TDesktopFrame>.Create;
  FDesktopViewers := TDictionary<TGUID, TNetelDesktopViewer>.Create;
  FStatus := Content.StatusLabel;
  Content.TitlePanel.OnMouseDown := TitleMouseDown;
  Content.TitlePanel.OnMouseMove := TitleMouseMove;
  Content.TitlePanel.OnMouseUp := TitleMouseUp;
  Content.TitlePanel.OnDblClick := ToggleMaximize;
  DisplayAvatar(Navigation.AvatarImage, '');
  Navigation.AvatarImage.OnMouseDown := TitleMouseDown;
  Navigation.AvatarImage.OnMouseMove := TitleMouseMove;
  Navigation.AvatarImage.OnMouseUp := TitleMouseUp;
  Navigation.AvatarImage.OnDblClick := ToggleMaximize;
  Content.PinButton.OnClick := ToggleTopmost;
  Content.MinimizeButton.OnClick := MinimizeWindow;
  Content.MaximizeButton.OnClick := ToggleMaximize;
  Content.CloseButton.OnClick := CloseWindow;
  Content.PinButton.OnMouseLeave := RepaintTitleButtons;
  Content.MinimizeButton.OnMouseLeave := RepaintTitleButtons;
  Content.MaximizeButton.OnMouseLeave := RepaintTitleButtons;
  Content.CloseButton.OnMouseLeave := RepaintTitleButtons;
  Content.FileButton.Action := SendChatFileAction;
  Content.BoardButton.Action := ShowBoardAction;
  Content.DesktopButton.OnClick := OpenDesktopMenu;
  Content.DesktopStatus.OnClick := OpenDesktopMenu;
  Content.InviteButton.Action := InviteAction;
  Content.RemoveButton.Action := RemoveAction;
  Content.LeaveButton.Action := LeaveAction;
  Navigation.OnNavigate := Navigate;
  FChatList := Content.ChatList;
  FChatList.OutputPin := Self;
  FChatList.NewGroupButton.Action := NewGroupAction;
  FChatList.Rows.OnResolveAvatar := ResolveChatAvatar;
  FContactList := TNetelContactList.Create(Self);
  Mount(FContactList, Content.MenuHost);
  FContactList.OutputPin := Self;
  FContactList.OnAddFriend := AddFriend;
  FContactList.OnShowRequests := ShowFriendRequests;
  FContactList.OnShowGroups := ShowGroups;
  FContactList.OnShowIdentity := ShowIdentity;
  FContactList.OnOpenPrivate := OpenPrivate;
  FContactList.Rows.OnResolveAvatar := ResolveChatAvatar;
  FContactPage := TNetelContactPage.Create(Self);
  FContactPage.OnSaveRemark := SavePeerRemark;
  FContactPage.OnSendEcho := SendPeerEcho;
  FContactPage.SpeedFrame.OnStart := StartPeerSpeedTest;
  FContactList.AddPeerAction.OnExecute := AddSelectedPeer;
  FContactList.ImportKeyAction.OnExecute := ImportSelectedKey;
  FContactPage.ImportKeyAction.OnExecute := ImportSelectedKey;
  FContactPage.SecurityDebugButton.Action := ContactSecurityAction;
  Mount(FContactPage, Content.PageHost);
  FContactPage.BindFriendActions(ContactMessageAction, ContactVoiceAction, ContactSendFileAction,
    ContactViewBlogAction, ContactViewSharesAction, ContactShareScreenAction, ContactDeleteFriendAction);
  FContactList.BindFriendActions(ContactMessageAction, ContactVoiceAction, ContactSendFileAction,
    ContactViewBlogAction, ContactViewSharesAction, ContactShareScreenAction, ContactDeleteFriendAction);
  FContactList.VpnConnectItem.Action := VpnConnectAction;
  FContactList.VpnDisconnectItem.Action := VpnDisconnectAction;
  FContactList.VpnConfigureItem.Action := VpnConfigureAction;
  FContactList.VpnStatusItem.Action := VpnStatusAction;
  FContactPage.FriendButton.OnClick := ContactFriendClick;
  FFilesMenu := TNetelModuleMenu.Create(Self);
  Mount(FFilesMenu, Content.MenuHost);
  FFilesMenu.OnChoose := ChooseFile;
  FFilesMenu.PopupButton.Action := OpenTransfersWindowAction;
  FBlogMenu := TNetelBlogMenu.Create(Self);
  Mount(FBlogMenu, Content.MenuHost);
  FBlogMenu.OnChoose := ChooseBlog;
  FToolsMenu := TNetelToolsMenu.Create(Self);
  Mount(FToolsMenu, Content.MenuHost);
  FToolsMenu.OnChoose := ChooseTool;
  ShowMessages(Self);
end;

{作用：启动 Netel 通讯。使用位置：配置加载及主窗体创建之后。
 实现方法：订阅通讯快照，启动相应配置的 Worker。写入时间：2026-12-20 20:23（补注）。}
procedure TP2PMainForm.StartCommunications(ACheckStartup: Boolean; const AAppVersion: string);
var
  AOwner: ICommOwner;
begin
  FCheckStartup := ACheckStartup;
  FTrayVersion := AAppVersion;
  FRestoreSelection := not ACheckStartup;
  HandleNeeded;
  FServices := TNetelOwnerServices.Create(QueueDesktopNotice, QueueDesktopFrame,
    QueueRdpNotice, QueueVpnNotice, QueueVpnParameters, QueueVoiceNotice);
  AOwner := FServices;
  FWorker := TCommWorker.Create(NetelSettings.FileName, not ACheckStartup, AAppVersion, AOwner, True);
  FWorker.OnView := RefreshView;
  FWorker.OnError := ShowWorkerError;
  if not ACheckStartup then
    FWorker.OnFileNotice := ShowWorkerError;
  FWorker.OnIncomingChat := NotifyIncomingChat;
  FWorker.OnGroupJoined := NotifyGroupJoined;
  FWorker.OnIncomingBoard := ReceiveBoardOperation;
  FWorker.Start;
end;

{作用：把通讯线程的初始授权交给界面。使用位置：首次创建桥。
 实现方法：复制参数记录并随 Worker 排队，避免跨线程访问桥。写入时间：2026-12-11 10:09。}
procedure TP2PMainForm.QueueVpnParameters(const AParameters: TNetelVpnParameters);
var
  ASnapshot: TNetelVpnParameters;
begin
  ASnapshot := AParameters;
  TThread.Queue(FServices.Worker,
    {作用：初始化菜单。使用位置：VCL 主线程。
     实现方法：接收参数快照。写入时间：2026-12-11 10:09。}
    procedure
    begin
      if not FClosing then
      begin
        FVpnUi := ASnapshot;
        RefreshVpnActions;
      end;
    end);
end;

{作用：处理 VPN 权限表请求。使用位置：设置页。
 实现方法：通讯线程串行修改授权，使用快照刷新列表。写入时间：2026-12-11 10:42。}
procedure TP2PMainForm.SubmitVpnGrant(AAction: TVpnGrantAction; const ARow: TVpnGrantRow);
var
  ARequest: TVpnGrantRow;
begin
  ARequest := ARow;
  FWorker.Submit(
    {作用：操作授权。使用位置：通讯线程。实现方法：复核并读回。写入时间：2026-12-11 10:42。}
    procedure(const ACore: TP2PApplication)
    var
      ARows: TArray<TVpnGrantRow>;
      AErrorText: string;
    begin
      try
        if AAction <> vgRefresh then
          FServices.Vpn.ChangeGrant(ARequest, AAction = vgAllow);
        ARows := FServices.Vpn.GrantRows;
      except
        on AError: Exception do
          AErrorText := AError.Message;
      end;
      TThread.Queue(FServices.Worker,
        {作用：展示授权。使用位置：主线程。实现方法：应用快照。写入时间：2026-12-11 10:42。}
        procedure
        begin
          if not FClosing then
            FVpnAccessPage.ApplyRows(ARows, ARequest.Peer, AErrorText);
        end);
    end);
end;

{作用：限定可用的好友操作。使用位置：选择好友和命令完成时。
 实现方法：根据授权对象和待处理状态启用菜单。写入时间：2026-12-11 10:09。}
procedure TP2PMainForm.RefreshVpnActions;
var
  AReady, ACurrent: Boolean;
begin
  AReady := (FSelectedFriendState = cfsConfirmed) and (FSelectedPeer <> '') and
    (FLocalProfile.PeerId <> '') and (FVpnUi.Port > 0) and not FVpnPending and not FClosing;
  ACurrent := SameText(FSelectedPeer, FVpnUi.PeerId);
  VpnConnectAction.Enabled := AReady and (FVpnUi.PeerId = '');
  VpnDisconnectAction.Enabled := AReady and ACurrent;
  VpnConfigureAction.Enabled := AReady and (FVpnUi.PeerId = '');
  VpnStatusAction.Enabled := AReady;
end;

{作用：处理右键选中的好友。使用位置：联系人 VPN 子菜单。
 实现方法：弹窗前固定身份和配置版本，只提交经过确认的命令。写入时间：2026-12-11 10:09。}
procedure TP2PMainForm.ContactVpnClick(ASender: TObject);
begin
  if FSelectedFriendState = cfsConfirmed then
    RunVpnAction(ASender, FSelectedPeer);
end;

{作用：执行指定好友的 VPN 操作。使用位置：联系人和托盘菜单。
 实现方法：固定目标后沿用现有授权查询和通讯线程校验。写入时间：2026-12-24 00:23。}
procedure TP2PMainForm.RunVpnAction(ASender: TObject; const ATarget: string);
var
  APeer, AName, AText: string;
  AParams: TNetelVpnParameters;
  AOriginal: TSettingsSnapshot;
  AOperation: TVpnOperation;
  ADialog: TNetelVpnDialog;
begin
  APeer := ATarget;
  if FClosing or FVpnPending or (APeer = '') or not Assigned(FWorker) then
    Exit;
  AName := PeerName(APeer, '');
  AParams := FVpnUi;
  if ASender = VpnStatusAction then
  begin
    AText := '未连接';
    if SameText(APeer, FVpnLastPeer) then
      AText := FVpnStatusText;
    if SameText(APeer, AParams.PeerId) then
      AText := IfThen(FVpnOutgoing, '本机发起 · ', '对方发起 · ') + AText;
    AText := AName + sLineBreak + APeer + sLineBreak + AText + sLineBreak +
      '本机虚拟 IP：' + AParams.LocalIp + sLineBreak + '对方虚拟 IP：' + AParams.PeerIp +
      sLineBreak + '本机 NetelV 端口：' + IntToStr(AParams.Port);
    FWorker.Submit(
      {作用：查询授权。使用位置：通讯线程。实现方法：按选中身份读取。写入时间：2026-12-11 10:42。}
      procedure(const ACore: TP2PApplication)
      var
        AInfo: string;
      begin
        AInfo := AText + sLineBreak + '允许对方接入：' + IfThen(FServices.Vpn.Allowed(APeer), '是', '否');
        TThread.Queue(FServices.Worker,
          {作用：显示状态。使用位置：主线程。实现方法：显示独立快照。写入时间：2026-12-11 10:42。}
          procedure
          begin
            if not FClosing then
              MessageDlg(AInfo, mtInformation, [mbOK], 0);
          end);
      end);
    Exit;
  end;
  AOriginal := Default(TSettingsSnapshot);
  if ASender = VpnDisconnectAction then
    AOperation := voDisconnect
  else
  begin
    if ASender = VpnConnectAction then
      AOperation := voConnect
    else
      AOperation := voConfigure;
    if AParams.PeerId = '' then
    begin
      AParams := NetelSettings.NetelVpn;
      AParams.PeerId := '';
    end;
    if (AOperation = voConfigure) or (AParams.LocalIp = '') or (AParams.PeerIp = '') then
    begin
      AOriginal := NetelSettings.EditSnapshot;
      SuggestVpnAddresses(AParams, FLocalProfile.PeerId, APeer);
      ADialog := TNetelVpnDialog.Create(Self);
      try
        if not ADialog.Edit(AName, APeer, AOperation = voConnect,
          FWorker.Snapshot.WorkingParameters.BoundPort, AParams) then
          Exit;
      finally
        ADialog.Free;
      end;
    end;
  end;
  SubmitVpn(AOperation, APeer, AOriginal, AParams);
end;

{作用：提交 VPN 变更。使用位置：好友菜单确认后。
 实现方法：Worker 串行保存和换桥，主线程更新参数页与菜单。写入时间：2026-12-11 10:09。}
procedure TP2PMainForm.SubmitVpn(AOperation: TVpnOperation; const APeer: string; const AOriginal: TSettingsSnapshot;
  const AInput: TNetelVpnParameters);
begin
  FWorker.Submit(
    {作用：复核并执行操作。使用位置：通讯线程。
     实现方法：使用现有会话管理器和好友证明。写入时间：2026-12-11 10:09。}
    procedure(const ACore: TP2PApplication)
    var
      ASaved: TSettingsSnapshot;
      AErrorText: string;
      AChanges: TArray<string>;
      AUpdated: TNetelVpnParameters;
    begin
      try
        ASaved := FServices.ApplyVpn(ACore, AOperation, APeer, AOriginal, AInput, AChanges);
        AUpdated := FServices.Vpn.Parameters;
      except
        on AError: Exception do
          AErrorText := AError.Message;
      end;
      TThread.Queue(FServices.Worker,
        {作用：完成菜单操作。使用位置：主线程接收执行结果。
         实现方法：只在成功时更新已保存参数。写入时间：2026-12-11 10:09。}
        procedure
        begin
          if FClosing then
            Exit;
          FVpnPending := False;
          if AErrorText = '' then
          begin
            FVpnUi := AUpdated;
            if Assigned(FSettingsPage) and (Length(AChanges) > 0) then
              FSettingsPage.RefreshSavedParameters(AOriginal, ASaved);
          end;
          RefreshVpnActions;
          if AErrorText <> '' then
            MessageDlg(AErrorText, mtError, [mbOK], 0)
          else if AOperation = voConfigure then
            MessageDlg('VPN 参数已保存。接收方在设置中允许接入后，由发起方选择「建立 VPN」。', mtInformation, [mbOK], 0);
        end);
    end);
  FVpnPending := True;
  RefreshVpnActions;
end;

{作用：在界面发布 VPN 状态。使用位置：通讯线程的 VPN 通知。
 实现方法：在 VCL 主线程更新共享状态区域。写入时间：2026-12-11 03:10。}
procedure TP2PMainForm.QueueVpnNotice(const AText: string);
var
  ASnapshot, APeer: string;
  AOutgoing: Boolean;
begin
  ASnapshot := AText;
  APeer := FServices.Vpn.LastPeer;
  AOutgoing := FServices.Vpn.Initiator;
  QueueVpnParameters(FServices.Vpn.Parameters);
  TThread.Queue(FServices.Worker,
    {作用：显示最近的 VPN 状态。使用位置：VCL 消费通知时。
     实现方法：窗体仍可用时刷新界面。写入时间：2026-12-11 03:10。}
    procedure
    begin
      if not FClosing then
      begin
        FVpnLastPeer := APeer;
        FVpnOutgoing := AOutgoing;
        FVpnStatusText := ASnapshot;
        RefreshDesktopStatus;
      end;
    end);
end;

{作用：更新好友语音入口。使用位置：主线程刷新联系人或通话状态。
 实现方法：仅在线好友且当前空闲时允许呼叫。写入时间：2026-12-11 21:39。}
procedure TP2PMainForm.RefreshVoiceAction;
begin
  ContactVoiceAction.Enabled := not FClosing and not FVoiceBusy and
    (FSelectedFriendState = cfsConfirmed) and FSelectedPeerOnline and Assigned(FWorker);
end;

{作用：发起呼叫。使用位置：好友详情和右键菜单。
 实现方法：共用当前选中好友。写入时间：2026-12-11 21:39。}
procedure TP2PMainForm.ContactVoiceClick(ASender: TObject);
begin
  SubmitVoice(vaCall, FSelectedPeer, '');
end;

{作用：进入当前群语音。使用位置：聊天工具栏。
 实现方法：将群 ID 提交给通讯所有者。写入时间：2026-12-12 01:00。}
procedure TP2PMainForm.GroupVoiceClick(ASender: TObject);
begin
  SubmitVoice(vaGroup, FSelected, '');
end;

{作用：提交语音操作。使用位置：主线程动作。
 实现方法：复制标识后经工作者队列交给通讯所有者。写入时间：2026-12-11 21:39。}
procedure TP2PMainForm.SubmitVoice(AAction: TVoiceAction; const APeer, ACallId: string);
var
  ATarget, AId: string;
begin
  if FClosing or not Assigned(FWorker) then
    Exit;
  ATarget := APeer;
  AId := ACallId;
  FWorker.Submit(
    {作用：调用语音服务。使用位置：通讯线程。
     实现方法：使用提交时捕获的参数。写入时间：2026-12-11 21:39。}
    procedure(const ACore: TP2PApplication)
    begin
      case AAction of
        vaGroup: FServices.Voice.Group(ATarget);
        vaFloor: FServices.Voice.Floor(AId, ATarget);
        vaLeaveGroup: FServices.Voice.LeaveGroup(AId);
        vaCall: FServices.Voice.Call(ATarget);
        vaAccept: FServices.Voice.Accept(AId);
        vaReject: FServices.Voice.Reject(AId);
        vaHangUp: FServices.Voice.HangUp(AId);
        vaEcho, vaNoise, vaGain: FServices.Voice.Toggle(AId, AAction);
      end;
    end);
end;

{作用：转交语音状态。使用位置：通讯服务回调。
 实现方法：只将快照交给 VCL，退出时由工作者移除排队通知。写入时间：2026-12-11 21:39。}
procedure TP2PMainForm.QueueVoiceNotice(const ANotice: TVoiceNotice);
var
  AView: TVoiceNotice;
begin
  AView := ANotice;
  TThread.Queue(FServices.Worker,
    {作用：展示当前通话。使用位置：主线程。
     实现方法：按需创建非模态窗口。写入时间：2026-12-11 21:39。}
    procedure
    begin
      if FClosing then
        Exit;
      FVoiceBusy := AView.State <> vsIdle;
      RefreshVoiceAction;
      RefreshHeader;
      if AView.GroupCall and (AView.State = vsConnected) and (AView.Speaker <> '') and not AView.Speaking then
        AView.Text := PeerName(AView.Speaker, '') + ' 正在发言';
      if not Assigned(FVoiceDialog) then
      begin
        FVoiceDialog := TNetelVoiceDialog.Create(Self);
        FVoiceDialog.OnCommand := SubmitVoice;
      end;
      FVoiceDialog.Display(PeerName(AView.Peer, ''), AView);
    end);
end;

{作用：发布桌面会话变化。使用位置：通讯线程的服务回调。
 实现方法：将事件快照交给 VCL 线程。写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.QueueDesktopNotice(const ANotice: TDesktopNotice);
var
  ASnapshot: TDesktopNotice;
begin
  ASnapshot := ANotice;
  TThread.Queue(FServices.Worker,
    procedure
    begin
      if not FClosing then
        ShowDesktopNotice(ASnapshot);
    end);
end;

{作用：把通讯线程的 RDP 状态送至界面。使用位置：RDP 会话通知。
 实现方法：排队不可变快照，主窗体关闭时跳过交付。写入时间：2026-12-10 19:15。}
procedure TP2PMainForm.QueueRdpNotice(const ANotice: TRdpNotice);
var
  ASnapshot: TRdpNotice;
begin
  ASnapshot := ANotice;
  TThread.Queue(FServices.Worker,
    procedure
    begin
      if not FClosing then
        ShowRdpNotice(ASnapshot);
    end);
end;

{作用：显示 RDP 授权和启动结果。使用位置：VCL 收到来自通讯线程的通知。
 实现方法：本机确认后提交决定，申请端调用系统 mstsc 并使用回环端口。
 写入时间：2026-12-10 19:15。}
procedure TP2PMainForm.ShowRdpNotice(const ANotice: TRdpNotice);
var
  AId: TGUID;
  AAccept: Boolean;
  AChatNotice: TDesktopNotice;
  ASystemPath: array[0..MAX_PATH] of Char;
  APath, AParameters: string;
  ALength: Cardinal;
  ALaunched: Boolean;
begin
  AId := ANotice.Id;
  case ANotice.Kind of
    rnRequest:
      begin
        AAccept := MessageDlg(DescribePeer(ANotice.Peer) + ' 请求通过 Windows 远程桌面登录本机。' +
          sLineBreak + 'Windows 会验证登录账户，本地桌面可能锁定。是否允许本次连接？',
          mtConfirmation, [mbYes, mbNo], 0, mbNo) = mrYes;
        if Assigned(FWorker) and not FClosing then
          FWorker.Submit(
            procedure(const ACore: TP2PApplication)
            begin
              FServices.Rdp.Respond(AId, AAccept);
            end);
      end;
    rnLaunch:
      begin
        ALength := GetSystemDirectory(ASystemPath, Length(ASystemPath));
        ALaunched := False;
        if (ALength > 0) and (ALength < Cardinal(Length(ASystemPath))) then
        begin
          APath := IncludeTrailingPathDelimiter(PChar(@ASystemPath[0])) + 'mstsc.exe';
          AParameters := Format('/v:127.0.0.1:%d /prompt /public', [ANotice.Port]);
          ALaunched := NativeInt(ShellExecute(Handle, 'open', PChar(APath), PChar(AParameters),
            nil, SW_SHOWNORMAL)) > 32;
        end;
        if not ALaunched and Assigned(FWorker) and not FClosing then
          FWorker.Submit(
            procedure(const ACore: TP2PApplication)
            begin
              FServices.Rdp.ClientLaunchFailed(AId);
            end);
      end;
    rnChat:
      begin
        AChatNotice := Default(TDesktopNotice);
        AChatNotice.ChatId := ANotice.ChatId;
        AChatNotice.Peer := ANotice.Peer;
        AChatNotice.Text := ANotice.Text;
        ShowDesktopChatNotice(AChatNotice, DescribePeer(ANotice.Peer));
      end;
    rnStatus:
      begin
        FRdpStatusText := ANotice.Text;
        RefreshDesktopStatus;
      end;
  end;
end;

{作用：汇总同屏分享和 Windows 登录的状态。使用位置：桌面状态更新。
 实现方法：共用状态入口与紧急暂停热键。写入时间：2026-12-10 19:15。}
procedure TP2PMainForm.RefreshDesktopStatus;
var
  AText: string;
  ARemoteDesktopActive: Boolean;
begin
  ARemoteDesktopActive := (FDesktopStatusText <> '') or (FRdpStatusText <> '');
  AText := FDesktopStatusText;
  if FRdpStatusText <> '' then
  begin
    if AText <> '' then
      AText := AText + ' · ';
    AText := AText + FRdpStatusText;
  end;
  if FVpnStatusText <> '' then
  begin
    if AText <> '' then
      AText := AText + ' / ';
    AText := AText + FVpnStatusText;
  end;
  Content.DesktopStatus.Caption := AText;
  Content.DesktopStatus.Visible := AText <> '';
  if ARemoteDesktopActive and not FDesktopPaused and not FDesktopHotKey then
    FDesktopHotKey := RegisterHotKey(Handle, DESKTOP_EMERGENCY_HOTKEY, MOD_CONTROL or MOD_ALT, VK_F12)
  else if FDesktopHotKey and (not ARemoteDesktopActive or FDesktopPaused) then
  begin
    UnregisterHotKey(Handle, DESKTOP_EMERGENCY_HOTKEY);
    FDesktopHotKey := False;
  end;
  Content.DesktopStatus.ShowHint := FDesktopHotKey;
  if FDesktopHotKey then
    Content.DesktopStatus.Hint := 'Ctrl+Alt+F12 暂停本机远程访问';
end;

{作用：把解码帧合并交给 VCL。使用位置：通讯线程收到后台媒体结果。
 实现方法：按许可只保留最近一帧，主线程排队最多一次。
 写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.QueueDesktopFrame(const AId: TGUID; const AFrame: TDesktopFrame);
var
  AQueue: Boolean;
begin
  System.TMonitor.Enter(FDesktopFrames);
  try
    FDesktopFrames.AddOrSetValue(AId, AFrame);
    AQueue := not FDesktopFrameQueued;
    FDesktopFrameQueued := True;
  finally
    System.TMonitor.Exit(FDesktopFrames);
  end;
  if AQueue then
    TThread.Queue(FServices.Worker, DisplayDesktopFrames);
end;

{作用：绘制各观看窗口的最新完整帧。使用位置：VCL 合并通知。
 实现方法：先取出帧快照并释放锁，再按当前仍打开的许可更新窗口。
 写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.DisplayDesktopFrames;
var
  AFrames: TArray<TPair<TGUID, TDesktopFrame>>;
  APair: TPair<TGUID, TDesktopFrame>;
  AViewer: TNetelDesktopViewer;
begin
  if FClosing then
    Exit;
  System.TMonitor.Enter(FDesktopFrames);
  try
    AFrames := FDesktopFrames.ToArray;
    FDesktopFrames.Clear;
    FDesktopFrameQueued := False;
  finally
    System.TMonitor.Exit(FDesktopFrames);
  end;
  for APair in AFrames do
    if FDesktopViewers.TryGetValue(APair.Key, AViewer) then
      AViewer.Display(APair.Value);
end;

{作用：展示桌面邀请、访问决定和观看状态。使用位置：VCL 线程。
 实现方法：本机对话框产生一次性决定，独立窗口按许可编号显示。
 写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.ShowDesktopNotice(const ANotice: TDesktopNotice);
var
  AViewer: TNetelDesktopViewer;
  AId: TGUID;
  AMode: TDesktopAccessMode;
  AAccept: Boolean;
  AReply: TModalResult;
  APeerName, AText, ADisplayId, ACodecName: string;
begin
  AId := ANotice.Id;
  ADisplayId := DESKTOP_PRIMARY_DISPLAY;
  APeerName := DescribePeer(ANotice.Peer);
  ACodecName := 'H.264';
  if ANotice.Codec = dcJpeg then
    ACodecName := 'JPEG';
  case ANotice.Kind of
    dnOffer, dnRequest:
      begin
        AMode := ANotice.Mode;
        if ANotice.Kind = dnOffer then
        begin
          if AMode = damControl then
            AText := APeerName + ' 邀请你观看并远程控制其屏幕。是否接受？'
          else
            AText := APeerName + ' 邀请你观看屏幕。是否接受？';
          AAccept := MessageDlg(ACodecName + ' · ' + AText, mtConfirmation, [mbYes, mbNo], 0,
            mbNo) = mrYes;
        end
        else if AMode = damControl then
        begin
          AReply := MessageDlg(APeerName +
            ' 请求控制本机屏幕。选择「是」允许键鼠控制，「否」仅允许观看。',
            mtConfirmation, [mbYes, mbNo, mbCancel], 0, mbCancel);
          AAccept := AReply in [mrYes, mrNo];
          if AReply = mrNo then
            AMode := damView;
        end
        else
          AAccept := True;
        if AAccept and (ANotice.Kind = dnRequest) then
        begin
          if AMode = damControl then
            AText := '选择允许 ' + APeerName + ' 观看和操作的显示器。'
          else
            AText := '选择允许 ' + APeerName + ' 观看的显示器。';
          AAccept := ChooseDesktopDisplay(ACodecName + ' · ' + AText, False, ADisplayId);
        end;
        if (FWorker <> nil) and not FClosing then
          FWorker.Submit(
            procedure(const ACore: TP2PApplication)
            begin
              FServices.Desktop.Respond(AId, AAccept, AMode, ADisplayId);
            end);
      end;
    dnWatching:
      begin
        if FDesktopViewers.ContainsKey(AId) then
          Exit;
        AViewer := TNetelDesktopViewer.Create(Self);
        AViewer.LeaseId := AId;
        AViewer.Source := ANotice.Source;
        AViewer.GroupView := not IsEqualGUID(ANotice.Group, TGUID.Empty);
        AViewer.Caption := APeerName + ' 的屏幕 · ' + ACodecName;
        AViewer.OnInput := DesktopInputEvent;
        AViewer.OnRelease := DesktopRelease;
        AViewer.OnEndControl := DesktopEndControl;
        AViewer.OnRequestControl := DesktopRequestControl;
        AViewer.OnDisconnect := DesktopDisconnect;
        AViewer.AllowControl(ANotice.Mode = damControl);
        FDesktopViewers.Add(AId, AViewer);
        AViewer.Show;
      end;
    dnEnded:
      begin
        if FDesktopViewers.TryGetValue(AId, AViewer) then
        begin
          FDesktopViewers.Remove(AId);
          AViewer.OnDisconnect := nil;
          AViewer.OnRelease := nil;
          AViewer.Close;
        end;
        AText := ANotice.Text;
        if (AText <> '') and (ANotice.Peer <> '') then
          AText := APeerName + ' · ' + AText;
        if AText <> '' then
          FStatus.Caption := AText;
      end;
    dnStatus:
      begin
        FDesktopActiveGroup := AId;
        FDesktopController := ANotice.Peer;
        FDesktopStatusText := ANotice.Text;
        if ANotice.Peer <> '' then
          FDesktopStatusText := FDesktopStatusText + '，控制者 ' + APeerName;
        RefreshDesktopStatus;
      end;
    dnMode:
      if FDesktopViewers.TryGetValue(AId, AViewer) then
        AViewer.AllowControl(ANotice.Mode = damControl);
    dnChat: ShowDesktopChatNotice(ANotice, APeerName);
    dnGrant: MessageDlg(APeerName + ' · ' + ANotice.Text, mtInformation, [mbOK], 0);
  end;
end;

{作用：把桌面系统提示投递到实际私聊或群聊。使用位置：桌面通知进入 VCL 后。
 实现方法：用已有会话 ID 和 PIN 追加本机行，保持当前导航与聊天选择。
 写入时间：2026-12-10 18:16。}
procedure TP2PMainForm.ShowDesktopChatNotice(const ANotice: TDesktopNotice; const APeerName: string);
var
  AChatId, ADraftPeer, AText: string;
  AChat: TChatInfo;
  AFrame: TChatFrame;
  AUpdate: TChatPinData;
  AData: ICommData;
  AInput: ICommReceiver;
begin
  AText := ANotice.Text;
  if ANotice.PeerActs then
    AText := APeerName + ' ' + AText
  else if (ANotice.Peer <> '') and not IsEqualGUID(ANotice.Group, TGUID.Empty) then
    AText := APeerName + ' · ' + AText;
  AChatId := ANotice.ChatId;
  if AChatId = '' then
  begin
    FStatus.Caption := AText;
    Exit;
  end;
  if IsEqualGUID(ANotice.Group, TGUID.Empty) then
  begin
    ADraftPeer := ANotice.Peer;
    for AChat in FChats do
      if SameText(AChat.Id, AChatId) then
      begin
        ADraftPeer := '';
        Break;
      end;
  end;
  AFrame := ChatFrameFor(AChatId, ADraftPeer);
  AUpdate := TChatPinData.Create;
  AData := AUpdate;
  AUpdate.ChatId := AChatId;
  AUpdate.Kind := cpSystemNotice;
  AUpdate.Text := AText;
  AInput := AFrame;
  AInput.Receive(AData);
end;

{作用：让用户选取并预览本机显示器。使用位置：主动分享、同意访问和保存授权。
 实现方法：从本机模态窗取得选定设备，取消时结束当前操作。
 写入时间：2026-12-10 11:52。}
function TP2PMainForm.ChooseDesktopDisplay(const APrompt: string; ASaved: Boolean;
  out ADisplayId: string): Boolean;
var
  ADialog: TNetelDesktopDisplayDialog;
begin
  ADialog := TNetelDesktopDisplayDialog.Create(Self);
  try
    Result := ADialog.Choose(APrompt, ASaved, ADisplayId);
  finally
    ADialog.Free;
  end;
end;

{作用：打开当前聊天或本机状态的屏幕菜单。使用位置：DaisyUI 屏幕入口。
 实现方法：从当前聊天快照区分私聊好友和群聊。写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.OpenDesktopMenu(ASender: TObject);
var
  AChat: TChatInfo;
  APeer, AGroup: string;
  AAnchor: TControl;
begin
  AAnchor := TControl(ASender);
  APeer := '';
  AGroup := '';
  if AAnchor = Content.DesktopButton then
    for AChat in FChats do
      if (AChat.Id = FSelected) and not AChat.Closed then
      begin
        if AChat.IsGroup then
          AGroup := AChat.Id
        else
          APeer := ChatPeer(AChat);
        Break;
      end;
  PopupDesktopMenu(APeer, AGroup, AAnchor.ClientToScreen(Point(0, AAnchor.Height)));
end;

{作用：打开好友详情的远程权限入口。使用位置：联系人屏幕操作。
 实现方法：以当前已确认好友为菜单上下文。写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.OpenContactDesktop(ASender: TObject);
var
  APoint: TPoint;
begin
  if FSelectedFriendState <> cfsConfirmed then
    Exit;
  GetCursorPos(APoint);
  PopupDesktopMenu(FSelectedPeer, '', APoint);
end;

{作用：按会话类型显示适用的桌面命令。使用位置：聊天、联系人和状态条。
 实现方法：保留本机安全入口，同时显示当前私聊或群聊的操作。
 写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.PopupDesktopMenu(const APeer, AGroup: string; const APoint: TPoint);
var
  APrivate, AGroupChat: Boolean;
begin
  FDesktopMenuPeer := APeer;
  FDesktopMenuGroup := AGroup;
  APrivate := APeer <> '';
  AGroupChat := AGroup <> '';
  DesktopOfferAction.Visible := APrivate;
  DesktopAssistAction.Visible := APrivate;
  DesktopWatchAction.Visible := APrivate;
  DesktopRequestAction.Visible := APrivate;

  DesktopRemoveViewerAction.Visible := not IsEqualGUID(FDesktopActiveGroup, TGUID.Empty);
  DesktopGroupOfferAction.Visible := AGroupChat;
  DesktopGroupWatchAction.Visible := AGroupChat;
  DesktopJpegOfferAction.Visible := APrivate;
  DesktopJpegAssistAction.Visible := APrivate;
  DesktopJpegWatchAction.Visible := APrivate;
  DesktopJpegControlAction.Visible := APrivate;
  DesktopJpegGroupAction.Visible := AGroupChat;
  DesktopRdpAction.Visible := APrivate;
  DesktopRdpStopAction.Visible := FRdpStatusText <> '';
  if FDesktopPaused then
  begin
    DesktopPauseAction.Caption := '恢复本机远程访问';
    DesktopPauseAction.Hint := '恢复按好友权限接受远程访问请求';
  end
  else
  begin
    DesktopPauseAction.Caption := '暂停本机远程访问';
    DesktopPauseAction.Hint := '暂停本机的 H.264、JPEG 和 RDP 远程访问';
  end;
  DesktopMenu.Popup(APoint.X, APoint.Y);
end;

{作用：转发屏幕菜单动作。使用位置：桌面菜单所有 TAction 的 OnExecute。
 实现方法：将动作编号交给桌面命令处理方法。写入时间：2026-12-10 19:15。}
procedure TP2PMainForm.DesktopActionExecute(ASender: TObject);
begin
  ExecuteDesktopCommand(TAction(ASender).Tag);
end;

{作用：按所选协议执行远程桌面操作。使用位置：私聊、群聊及状态菜单。
 实现方法：保留原有本机确认流程，由通讯线程推进所选会话。写入时间：2026-12-10 19:15。}
procedure TP2PMainForm.ExecuteDesktopCommand(ACommand: Integer);
var
  AValue: Integer;
  APeer, AGroup, AText, APrompt, ADisplayId: string;
  AMember: string;
  AChat: TChatInfo;
  AMode: TDesktopAccessMode;
  ACodec: TDesktopStreamCodec;
begin
  if (FWorker = nil) or FClosing then
    Exit;
  if ACommand = 11 then
  begin
    SubmitDesktopPause(not FDesktopPaused);
    Exit;
  end;
  ACodec := dcH264;
  if ACommand in [21, 22, 23, 24, 26] then
  begin
    ACodec := dcJpeg;
    Dec(ACommand, 20);
  end;
  APeer := FDesktopMenuPeer;
  AGroup := FDesktopMenuGroup;
  ADisplayId := DESKTOP_PRIMARY_DISPLAY;
  AMode := damView;
  AValue := 0;
  if ACommand in [2, 4] then
    AMode := damControl;
  if ACommand in [1, 2, 5] then
  begin
    case ACommand of
      1: APrompt := '选择要分享给 ' + DescribePeer(APeer) + ' 的显示器。';
      2: APrompt := '选择允许 ' + DescribePeer(APeer) + ' 观看和操作的显示器。';
    else
      APrompt := '选择向当前群成员开放观看的显示器。';
    end;
    if not ChooseDesktopDisplay(APrompt, False, ADisplayId) then
      Exit;
  end;
  if ACommand = 15 then
  begin
    AText := '';
    APeer := '';
    for AChat in FChats do
      if AChat.Id = GUIDToString(FDesktopActiveGroup) then
      begin
        AValue := 0;
        for AMember in AChat.Members do
        begin
          AText := AText + sLineBreak + Format('%d. %s', [AValue + 1, DescribePeer(AMember)]);
          Inc(AValue);
        end;
        APrompt := '';
        if not InputQuery('移除群观看者', '输入群成员编号' + AText, APrompt) or
          not TryStrToInt(Trim(APrompt), AValue) or (AValue < 1) or
          (AValue > Length(AChat.Members)) then
          Exit;
        APeer := AChat.Members[AValue - 1];
        Break;
      end;
    if (APeer = '') or (APeer = FLocalProfile.PeerId) then
      Exit;
  end;
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    begin
      case ACommand of
        1, 2: FServices.Desktop.Offer(APeer, AMode, ADisplayId, ACodec);
        3, 4: FServices.Desktop.Request(APeer, AMode, ACodec);
        5: FServices.Desktop.ShareGroup(AGroup, ADisplayId);
        6: FServices.Desktop.WatchGroup(AGroup, ACodec);
        10: FServices.Desktop.StopSharing;
        13: FServices.Desktop.EndHostControl;
        15: FServices.Desktop.RemoveGroupViewer(APeer);
        31: FServices.Rdp.Request(APeer);
        32: FServices.Rdp.Stop;
      end;
    end);
end;

{作用：检查界面能否提交通讯命令。使用位置：Netel 界面事件。
 实现方法：关闭时停止提交，必要时提示通讯不可用。写入时间：2026-12-16 23:31。}
function TP2PMainForm.CanSubmitUiCommand(AShowFailure: Boolean): Boolean;
begin
  Result := not FClosing and Assigned(FWorker) and FWorker.AcceptingCommands;
  if not Result and not FClosing and AShowFailure then
    ShowMessage('通讯服务尚未就绪，暂时无法执行此操作。');
end;

{作用：在主线程提交命令并处理拒绝。使用位置：群操作和远程输入。
 实现方法：高频移动静默处理拥堵，其余失败按界面操作语义提示。写入时间：2026-12-16 23:31。}
function TP2PMainForm.SubmitUiCommand(const ACommand: TCommCommand;
  AShowFailure: Boolean): Boolean;
begin
  Result := False;
  if not CanSubmitUiCommand(AShowFailure) then
    Exit;
  try
    FWorker.Submit(ACommand);
    Result := True;
  except
    on AError: Exception do
    begin
      if not (AError is EInvalidOpException) then
        OutputDebugString(PChar(AError.Message));
      if AShowFailure and not FClosing then
        ShowMessage('通讯服务繁忙或已停止，操作未提交。');
    end;
  end;
end;

{作用：向通讯所有者提交一条观看输入。使用位置：观看窗口。
 实现方法：复制会话标识及坐标，在线程自身执行权限查询。
 写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.DesktopInputEvent(const AId: TGUID; AKind: TDesktopInputKind;
  AX, AY, AValue: Integer);
var
  ALease: TGUID;
begin
  if not CanSubmitUiCommand(False) then
    Exit;
  ALease := AId;
  if AKind = diMove then
  begin
    try
      FWorker.SubmitMove(ALease,
        procedure(const ACore: TP2PApplication)
        begin
          FServices.Desktop.SendInputEvent(ALease, AKind, AX, AY, AValue);
        end);
    except
      on AError: Exception do
        OutputDebugString(PChar(AError.Message));
    end;
    Exit;
  end;
  if not SubmitUiCommand(
    procedure(const ACore: TP2PApplication)
    begin
      FServices.Desktop.SendInputEvent(ALease, AKind, AX, AY, AValue);
    end, False) then
    RecoverDesktopInput(ALease, False);
end;

{作用：在关键输入未入队时安排撤控或断开观看。使用位置：观看窗口。
 实现方法：先禁用本地输入，再提交保留队列。写入时间：2026-12-16 23:36。}
procedure TP2PMainForm.RecoverDesktopInput(const AId: TGUID; ADisconnect: Boolean);
var
  ALease: TGUID;
  AViewer: TNetelDesktopViewer;
begin
  if not CanSubmitUiCommand(False) then
    Exit;
  ALease := AId;
  if FDesktopViewers.TryGetValue(ALease, AViewer) then
    AViewer.AllowControl(False);
  try
    FWorker.SubmitRecovery(ALease,
      procedure(const ACore: TP2PApplication)
      begin
        if ADisconnect then
          FServices.Desktop.CloseViewer(ALease)
        else
          FServices.Desktop.EndViewerControl(ALease);
      end);
  except
    on AError: Exception do
      OutputDebugString(PChar(AError.Message));
  end;
end;

{作用：通知主机释放观看窗口发出的输入。使用位置：观看失焦。
 实现方法：复制许可并交由通讯线程有序发送。写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.DesktopRelease(const AId: TGUID);
var
  ALease: TGUID;
begin
  ALease := AId;
  if not SubmitUiCommand(
    procedure(const ACore: TP2PApplication)
    begin
      FServices.Desktop.ReleaseInput(ALease);
    end, False) then
    RecoverDesktopInput(ALease, False);
end;

{作用：退出指定观看窗口的控制权限。使用位置：观看工具条。
 实现方法：交由通讯线程请求主机降级。写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.DesktopEndControl(const AId: TGUID);
var
  ALease: TGUID;
begin
  ALease := AId;
  if not SubmitUiCommand(
    procedure(const ACore: TP2PApplication)
    begin
      FServices.Desktop.EndViewerControl(ALease);
    end, False) then
    RecoverDesktopInput(ALease, False);
end;

{作用：申请私聊观看的控制权限。使用位置：观看窗口的请求控制操作。
 实现方法：将正在观看的本机许可交给通讯服务关联。写入时间：2026-12-10 11:45。}
procedure TP2PMainForm.DesktopRequestControl(const AId: TGUID);
var
  ALease: TGUID;
begin
  ALease := AId;
  if (FWorker <> nil) and not FClosing then
    FWorker.Submit(
      procedure(const ACore: TP2PApplication)
      begin
        FServices.Desktop.RequestViewerControl(ALease);
      end);
end;

{作用：移除本机观看窗口并断开媒体。使用位置：用户关闭观看窗口。
 实现方法：先从 VCL 许可表移除，再提交服务关闭命令。
 写入时间：2026-12-10 11:29。}
procedure TP2PMainForm.DesktopDisconnect(const AId: TGUID);
var
  ALease: TGUID;
begin
  ALease := AId;
  FDesktopViewers.Remove(ALease);
  if not SubmitUiCommand(
    procedure(const ACore: TP2PApplication)
    begin
      FServices.Desktop.CloseViewer(ALease);
    end, False) then
    RecoverDesktopInput(ALease, True);
end;

{作用：从 Windows 紧急快捷键暂停本机远程访问。
 使用位置：本机处于分享状态且收到 Ctrl+Alt+F12。
 实现方法：请求通讯所有者撤销所有主机许可并结束键鼠状态。
 写入时间：2026-12-10 11:25。}
procedure TP2PMainForm.DesktopEmergencyPause(var AMessage: TMessage);
begin
  if (AMessage.WParam = DESKTOP_EMERGENCY_HOTKEY) and not FDesktopPaused then
    SubmitDesktopPause(True);
end;

{作用：提交本机远程访问暂停或恢复。使用位置：屏幕菜单和紧急快捷键。
 实现方法：暂停使用保留队列位置，由通讯线程确认执行结果后统一更新界面。
 写入时间：2026-12-19 21:35。}
procedure TP2PMainForm.SubmitDesktopPause(APause: Boolean);
var
  AWorker: TCommWorker;
  ACommand: TCommCommand;
begin
  if FClosing or FDesktopPausePending or (APause = FDesktopPaused) then
    Exit;
  if not CanSubmitUiCommand(True) then
    Exit;
  AWorker := FWorker;
  {作用：应用桌面和 RDP 的暂停状态。使用位置：通讯所有者线程。
   实现方法：两个服务都尝试更新，再把成功或失败交回当前 Worker 对应的界面。
   写入时间：2026-12-19 21:35。}
  ACommand :=
    procedure(const ACore: TP2PApplication)
    var
      AApplied: Boolean;
    begin
      AApplied := False;
      try
        try
          FServices.Desktop.Pause(APause);
        finally
          FServices.Rdp.Pause(APause);
        end;
        AApplied := True;
      except
        on AError: Exception do
          OutputDebugString(PChar(AError.Message));
      end;
      TThread.Queue(AWorker,
        {作用：结算本次暂停或恢复。使用位置：VCL 主线程。
         实现方法：完成后恢复菜单操作，只有成功才改变已暂停标志。
         写入时间：2026-12-19 21:35。}
        procedure
        begin
          if FClosing then
            Exit;
          FDesktopPausePending := False;
          DesktopPauseAction.Enabled := True;
          if AApplied then
          begin
            FDesktopPaused := APause;
            RefreshDesktopStatus;
          end
          else if APause then
            ShowMessage('未能完成暂停远程访问，请重试。')
          else
            ShowMessage('未能恢复远程访问，请重试。');
        end);
    end;
  if APause then
    try
      AWorker.SubmitPause(ACommand);
    except
      on AError: Exception do
      begin
        OutputDebugString(PChar(AError.Message));
        ShowMessage('通讯服务不可用，未能提交暂停远程访问。');
        Exit;
      end;
    end
  else if not SubmitUiCommand(ACommand, True) then
    Exit;
  FDesktopPausePending := True;
  DesktopPauseAction.Enabled := False;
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
  FToolsMenu.ChooseItem(2);
end;

{作用：停止后台通讯。使用位置：主窗体退出。
 实现方法：先解绑回调并等待 Worker 释放数据模块，再让 VCL 取得 GlobalNameSpace 写锁。
 写入时间：2026-12-30 19:15。}
procedure TP2PMainForm.BeforeDestruction;
begin
  FClosing := True;
  if FDesktopHotKey and HandleAllocated then
    UnregisterHotKey(Handle, DESKTOP_EMERGENCY_HOTKEY);
  try
    SaveChatSelection(True);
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
    FWorker.OnGroupJoined := nil;
    FWorker.OnIncomingBoard := nil;
    FreeAndNil(FWorker);
    FServices := nil;
  end;
  inherited BeforeDestruction;
end;

{作用：释放主窗体资源。使用位置：通讯线程结束后。
 实现方法：断开页面接线并释放窗体持有的对象。写入时间：2026-12-30 19:15（补注）。}
destructor TP2PMainForm.Destroy;
var
  AViewer: TNetelDesktopViewer;
begin
  FUiState.Free;
  if Assigned(FChatList) then
    FChatList.OutputPin := nil;
  if Assigned(FContactList) then
    FContactList.OutputPin := nil;
  if Assigned(FFriendFrame) then
    FFriendFrame.OutputPin := nil;
  FBoardForms.Free;
  if Assigned(FDesktopViewers) then
    for AViewer in FDesktopViewers.Values do
    begin
      AViewer.OnRelease := nil;
      AViewer.OnDisconnect := nil;
      AViewer.Free;
    end;
  FDesktopViewers.Free;
  FDesktopFrames.Free;
  FChatFrames.Free;
  FChatAvatarPictures.Free;
  FFriendProfileIndex.Free;
  inherited Destroy;
end;

{作用：显示后台异常。使用位置：VCL 主线程回调。
 实现方法：复用独立窗口显示正文，非交互启动检查以退出码报告失败。
 补注时间：2026-12-01 00:05。}
procedure TP2PMainForm.ShowWorkerError(const AText: string);
var
  AOutput: THandle;
  ABytes: TBytes;
  AWritten: DWORD;
begin
  if FClosing then
    Exit;
  if FCheckStartup then
  begin
    AOutput := GetStdHandle(STD_ERROR_HANDLE);
    if (AOutput <> 0) and (AOutput <> INVALID_HANDLE_VALUE) then
    begin
      ABytes := TEncoding.UTF8.GetBytes(AText + sLineBreak);
      WriteFile(AOutput, ABytes[0], Length(ABytes), AWritten, nil);
    end;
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
{作用：设置无标题框架的窗口样式。使用位置：窗口句柄创建。
 实现方法：保留系统缩放、任务栏和键盘窗口命令。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.CreateParams(var AParams: TCreateParams);
begin
  inherited CreateParams(AParams);
  AParams.Style := AParams.Style or WS_THICKFRAME or WS_SYSMENU or WS_MINIMIZEBOX or WS_MAXIMIZEBOX;
end;

{作用：在窗口边缘启用系统缩放。使用位置：非客户区命中测试。
 实现方法：用可缩放留边返回对应边和角的命中值。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.WMNCHitTest(var AMessage: TWMNCHitTest);
var
  APoint: TPoint;
  ALeft, ATop, ARight, ABottom: Boolean;
begin
  inherited;
  if (AMessage.Result <> HTCLIENT) or (WindowState <> wsNormal) then
    Exit;
  APoint := ScreenToClient(Point(AMessage.XPos, AMessage.YPos));
  ALeft := APoint.X < Padding.Left;
  ARight := APoint.X >= ClientWidth - Padding.Right;
  ATop := APoint.Y < Padding.Top;
  ABottom := APoint.Y >= ClientHeight - Padding.Bottom;
  if ATop then
  begin
    if ALeft then
      AMessage.Result := HTTOPLEFT
    else if ARight then
      AMessage.Result := HTTOPRIGHT
    else
      AMessage.Result := HTTOP;
  end
  else if ABottom then
  begin
    if ALeft then
      AMessage.Result := HTBOTTOMLEFT
    else if ARight then
      AMessage.Result := HTBOTTOMRIGHT
    else
      AMessage.Result := HTBOTTOM;
  end
  else if ALeft then
    AMessage.Result := HTLEFT
  else if ARight then
    AMessage.Result := HTRIGHT;
end;

{作用：最大化至所在屏幕工作区。使用位置：Windows 窗口大小查询。
 实现方法：取当前显示器工作区域，留出任务栏。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.WMGetMinMaxInfo(var AMessage: TWMGetMinMaxInfo);
var
  AInfo: TMonitorInfo;
  ASize: Integer;
begin
  inherited;
  if not HandleAllocated then
    Exit;
  AInfo.cbSize := SizeOf(AInfo);
  if not GetMonitorInfo(MonitorFromWindow(Handle, MONITOR_DEFAULTTONEAREST), @AInfo) then
    Exit;
  ASize := GetSystemMetrics(SM_CXSIZEFRAME) + GetSystemMetrics(SM_CXPADDEDBORDER);
  AMessage.MinMaxInfo^.ptMaxPosition := Point(AInfo.rcWork.Left - AInfo.rcMonitor.Left - ASize,
    AInfo.rcWork.Top - AInfo.rcMonitor.Top - ASize);
  AMessage.MinMaxInfo^.ptMaxSize := Point(AInfo.rcWork.Width + ASize * 2,
    AInfo.rcWork.Height + ASize * 2);
end;

{作用：同步最大化按钮。使用位置：窗口尺寸变化。
 实现方法：用对应的 SVG 和提示反映系统窗口状态。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.WMSize(var AMessage: TWMSize);
const
  ICON_MAXIMIZE = 'M5 5h14v14H5z';
  ICON_RESTORE = 'M8 5h11v11h-3M5 8h11v11H5z';
var
  APath: string;
begin
  inherited;
  if not Assigned(Content) or not Assigned(Content.MaximizeButton) then
    Exit;
  if AMessage.SizeType = SIZE_MAXIMIZED then
  begin
    APath := ICON_RESTORE;
    Content.MaximizeButton.Hint := '还原';
  end
  else if AMessage.SizeType = SIZE_RESTORED then
  begin
    APath := ICON_MAXIMIZE;
    Content.MaximizeButton.Hint := '最大化';
  end
  else
    Exit;
  Content.MaximizeButton.SVG.Text := '<svg viewBox="0 0 24 24"><path d="' + APath +
    '" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>';
end;

{作用：记录拖动起点。使用位置：标题栏空白处。
 实现方法：捕获鼠标并记住初始窗口位置。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.TitleMouseDown(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
begin
  if (AButton <> mbLeft) or (ssDouble in AShift) then
    Exit;
  FTitleOrigin := Mouse.CursorPos;
  FWindowOrigin := Point(Left, Top);
  FTitleMoved := False;
  SetCaptureControl(TControl(ASender));
end;

{作用：移动窗口。使用位置：标题栏拖动。
 实现方法：超过系统拖动阈值后，按屏幕坐标差更新窗口位置。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.TitleMouseMove(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
var
  APoint: TPoint;
  ARatio: Double;
begin
  if (GetCaptureControl <> ASender) or not (ssLeft in AShift) then
    Exit;
  APoint := Mouse.CursorPos;
  if not FTitleMoved then
  begin
    if (Abs(APoint.X - FTitleOrigin.X) < GetSystemMetrics(SM_CXDRAG)) and
      (Abs(APoint.Y - FTitleOrigin.Y) < GetSystemMetrics(SM_CYDRAG)) then
      Exit;
    FTitleMoved := True;
    if WindowState = wsMaximized then
    begin
      ARatio := (FTitleOrigin.X - Left) / Width;
      WindowState := wsNormal;
      FTitleOrigin := APoint;
      FWindowOrigin := Point(APoint.X - Round(Width * ARatio),
        APoint.Y - Content.TitlePanel.Height div 2);
    end;
  end;
  SetWindowPos(Handle, 0, FWindowOrigin.X + APoint.X - FTitleOrigin.X,
    FWindowOrigin.Y + APoint.Y - FTitleOrigin.Y, 0, 0, SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
end;

{作用：结束标题栏拖动。使用位置：释放鼠标左键。
 实现方法：归还标题控件的鼠标捕获。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.TitleMouseUp(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
begin
  if (AButton = mbLeft) and (GetCaptureControl = ASender) then
    SetCaptureControl(nil);
end;

{作用：切换最大化。使用位置：标题空白处双击和右上角按钮。
 实现方法：切换系统窗口状态。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.ToggleMaximize(ASender: TObject);
begin
  if WindowState = wsMaximized then
    WindowState := wsNormal
  else
    WindowState := wsMaximized;
end;

{作用：切换窗口置顶。使用位置：标题栏置顶按钮。
 实现方法：修改系统 Z 顺序及按钮状态。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.ToggleTopmost(ASender: TObject);
begin
  if (GetWindowLongPtr(Handle, GWL_EXSTYLE) and WS_EX_TOPMOST) <> 0 then
  begin
    SetWindowPos(Handle, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE);
    Content.PinButton.Variant := dvNeutral;
    Content.PinButton.Hint := '置顶';
  end
  else
  begin
    SetWindowPos(Handle, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE);
    Content.PinButton.Variant := dvSuccess;
    Content.PinButton.Hint := '取消置顶';
  end;
end;

{作用：汇总实例信息。使用位置：主线程收到通讯快照时。
 实现方法：只统计在线好友和活动传输，按完成时间定位入站目录。写入时间：2026-12-24 00:23。}
procedure TP2PMainForm.RefreshTray(const AView: TCommView);
var
  AIndex, AOnline, ACount: Integer;
  ATask: TFileTaskSnapshot;
  ALast: TDateTime;
  ATitle: string;
begin
  AOnline := 0;
  for AIndex := 0 to High(AView.Contacts) do
    if AView.Contacts[AIndex].Online and (AIndex < Length(AView.PeerLinks)) and
      AView.PeerLinks[AIndex].IsFriend then
      Inc(AOnline);
  ACount := 0;
  ALast := 0;
  FReceiveFolder := '';
  for ATask in AView.Files do
  begin
    if ATask.Status in [ftsTransferring, ftsResuming] then
      Inc(ACount);
    if not ATask.Outgoing and (ATask.Status = ftsComplete) and
      (ATask.LocalPath <> '') and (ATask.FinishedAt >= ALast) then
    begin
      ALast := ATask.FinishedAt;
      FReceiveFolder := ExtractFileDir(ATask.LocalPath);
    end;
  end;
  ATitle := 'Netel';
  if AView.LocalProfile.Name <> '' then
    ATitle := ATitle + ' - ' + Copy(AView.LocalProfile.Name, 1, 64);
  TrayIcon.Hint := Format('%s%s在线好友 %d · 传输任务 %d', [ATitle, sLineBreak, AOnline, ACount]);
  TrayHeaderAction.Caption := '● ' + StringReplace(ATitle, '&', '&&', [rfReplaceAll]);
  if ACount > 0 then
    TrayFilesAction.Caption := Format('文件传输 (%d)', [ACount])
  else
    TrayFilesAction.Caption := '文件传输';
end;

{作用：准备托盘菜单。使用位置：右键弹出前。
 实现方法：固定当前连接和暂停方向，避免菜单打开期间反向操作。写入时间：2026-12-24 00:23。}
procedure TP2PMainForm.TrayPopup(ASender: TObject);
var
  AReady, AVpnReady: Boolean;
begin
  AReady := CanSubmitUiCommand(False);
  TrayMessagesAction.Enabled := AReady;
  TrayFilesAction.Enabled := AReady;
  TraySettingsAction.Enabled := AReady;
  TrayCopyAction.Enabled := FLocalProfile.PeerId <> '';
  TrayFolderAction.Enabled := FReceiveFolder <> '';
  TrayWarningAction.Visible := FDesktopController <> '';
  TrayEndItem.Visible := TrayWarningAction.Visible;
  TrayStopItem.Visible := TrayWarningAction.Visible;
  FTrayPause := not FDesktopPaused;
  TrayPauseAction.Enabled := AReady and not FDesktopPausePending;
  if FTrayPause then
  begin
    TrayPauseAction.Caption := '暂停本机远程访问';
    TrayPauseAction.Hint := '暂停本机的 H.264、JPEG 和 RDP 远程访问';
    if FDesktopHotKey then
      TrayPauseAction.Caption := TrayPauseAction.Caption + #9'Ctrl+Alt+F12';
  end
  else
  begin
    TrayPauseAction.Caption := '恢复本机远程访问';
    TrayPauseAction.Hint := '恢复按好友权限接受远程访问请求';
  end;
  FTrayVpnPeer := FVpnUi.PeerId;
  AVpnReady := AReady and not FVpnPending and (FVpnUi.Port > 0);
  TrayStatusAction.Enabled := AVpnReady;
  TrayDisconnectAction.Enabled := AVpnReady and (FTrayVpnPeer <> '');
  TrayConfigureAction.Enabled := AVpnReady and (FTrayVpnPeer = '') and (FLocalProfile.PeerId <> '');
  TrayAccessAction.Enabled := AReady;
end;

{作用：选取 VPN 参数对应的好友。使用位置：托盘参数设置。
 实现方法：复制好友身份和名称供搜索，取消返回空串。写入时间：2026-12-24 00:23。}
function TP2PMainForm.ChooseTrayVpnPeer: string;
var
  AIds, ALabels, ANames: TArray<string>;
  AIndex, ACount: Integer;
  ADialog: TNetelGroupPeerDialog;
begin
  Result := '';
  ACount := 0;
  SetLength(AIds, Length(FContacts));
  for AIndex := 0 to High(FContacts) do
    if FPeerLinks[AIndex].IsFriend then
    begin
      AIds[ACount] := FContacts[AIndex].Id;
      Inc(ACount);
    end;
  if ACount = 0 then
  begin
    ShowMessage('请先添加好友，再设置 VPN 参数。');
    Exit;
  end;
  SetLength(ALabels, ACount);
  SetLength(ANames, ACount);
  for AIndex := 0 to ACount - 1 do
  begin
    ANames[AIndex] := DescribePeer(AIds[AIndex]);
    ALabels[AIndex] := ANames[AIndex] + ' · ' + AIds[AIndex];
  end;
  ADialog := TNetelGroupPeerDialog.Create(Self);
  try
    AIndex := ADialog.Choose('VPN 参数设置 · 选择好友', ALabels, ANames);
    if AIndex >= 0 then
      Result := AIds[AIndex];
  finally
    ADialog.Free;
  end;
end;

{作用：执行托盘命令。使用位置：托盘菜单动作。
 实现方法：页面操作先恢复窗口，后台操作复用通讯命令和现有关闭流程。写入时间：2026-12-24 00:25。}
procedure TP2PMainForm.TrayExecute(ASender: TObject);
var
  APeer, AFolder: string;
begin
  if FClosing then
    Exit;
  if ASender = TrayOpenAction then
    RestoreFromTray(ASender)
  else if ASender = TrayExitAction then
    CloseWindow(ASender)
  else if ASender = TrayCopyAction then
  begin
    if FLocalProfile.PeerId <> '' then
      try
        Clipboard.AsText := FLocalProfile.PeerId;
      except
        on AError: EClipboardException do
          ShowMessage('无法复制本机 ID，请稍后重试。' + sLineBreak + AError.Message);
      end;
  end
  else if ASender = TrayFolderAction then
  begin
    AFolder := FReceiveFolder;
    if (AFolder = '') or not DirectoryExists(AFolder) or
      (ShellExecute(Handle, 'open', PChar(AFolder), nil, nil, SW_SHOWNORMAL) <= 32) then
      ShowMessage('无法打开文件接收目录，请检查目录是否存在或可访问。');
  end
  else if (ASender = TrayUpdateAction) or (ASender = TrayPublishAction) then
    RunUpdate(ASender = TrayPublishAction)
  else if ASender = TrayAboutAction then
    MessageDlg('Netel ' + FTrayVersion + sLineBreak +
      '原创部分版权归相应权利人所有，采用 Apache License 2.0。' + sLineBreak +
      'https://github.com/pcplayer/Netel', mtInformation, [mbOK], 0)
  else if not CanSubmitUiCommand(True) then
    Exit
  else if ASender = TrayPauseAction then
    SubmitDesktopPause(FTrayPause)
  else if ASender = TrayStatusAction then
  begin
    if FVpnUi.PeerId = '' then
      ShowMessage('VPN 未连接')
    else
      RunVpnAction(VpnStatusAction, FVpnUi.PeerId);
  end
  else if ASender = TrayDisconnectAction then
  begin
    if (FTrayVpnPeer <> '') and SameText(FTrayVpnPeer, FVpnUi.PeerId) then
      RunVpnAction(VpnDisconnectAction, FTrayVpnPeer)
    else
      ShowMessage('VPN 状态已变化，请重新打开菜单。');
  end
  else if ASender = TrayConfigureAction then
  begin
    APeer := ChooseTrayVpnPeer;
    if APeer = '' then
      Exit;
    if FVpnUi.PeerId = '' then
      RunVpnAction(VpnConfigureAction, APeer)
    else
      ShowMessage('请先断开已有 VPN。');
  end
  else
  begin
    RestoreFromTray(ASender);
    if ASender = TrayMessagesAction then
      Navigate(ASender, NAV_MESSAGES)
    else if ASender = TrayFilesAction then
      ShowFileTransfers(ASender)
    else if ASender = TraySettingsAction then
      Navigate(ASender, NAV_TOOLS)
    else if ASender = TrayAccessAction then
      FToolsMenu.ChooseItem(TOOL_VPN_ACCESS);
  end;
end;

{作用：从系统托盘恢复并激活主窗口。使用位置：托盘图标的单击事件。}
procedure TP2PMainForm.RestoreFromTray(ASender: TObject);
begin
  Application.Restore;
  if IsIconic(Handle) then
    ShowWindow(Handle, SW_RESTORE);
  SetForegroundWindow(Handle);
end;

{作用：最小化主窗体。使用位置：标题栏最小化按钮。
 实现方法：交由 VCL 切换窗口状态。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.MinimizeWindow(ASender: TObject);
begin
  WindowState := wsMinimized;
end;

{作用：退出主窗体。使用位置：标题栏关闭按钮。
 实现方法：沿用主窗体原关闭和 Worker 清理流程。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.CloseWindow(ASender: TObject);
begin
  Close;
end;

{作用：清除图标悬停背景。使用位置：标题按钮鼠标离开。
 实现方法：重绘同色标题 Panel 及其按钮。写入时间：2026-12-04 21:30。}
procedure TP2PMainForm.RepaintTitleButtons(ASender: TObject);
begin
  RedrawWindow(Content.TitlePanel.Handle, nil, 0,
    RDW_INVALIDATE or RDW_ERASE or RDW_ALLCHILDREN);
end;

{作用：装配 Frame。使用位置：主窗体。
 实现方法：将 Frame 放入指定宿主。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.Mount(AFrame: TFrame; AHost: TWinControl);
begin
  AFrame.Visible := False;
  AFrame.Parent := AHost;
  AFrame.Align := alClient;
end;

{作用：切换中栏。使用位置：一级导航。
 实现方法：隐藏旧菜单并显示新菜单。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ActivateModule(AIndex: Integer; AMenu: TFrame);
begin
  if Assigned(FActiveMenu) and (FActiveMenu <> AMenu) then
    FActiveMenu.Hide;
  FActiveMenu := AMenu;
  FActiveMenu.Show;
  FNavigationPage := AIndex;
  Content.ChatActions.Visible := (AIndex = NAV_MESSAGES) and (FSelected <> '');
  Navigation.SelectModule(AIndex);
end;

{作用：切换右栏。使用位置：模块和条目选择。
 实现方法：重用 Frame，结束离开的远端浏览。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ActivatePage(APage: TControl);
var
  ABlogPage: IBlogPage;
  AChanged: Boolean;
begin
  AChanged := FActivePage <> APage;
  if Assigned(FActivePage) and AChanged then
  begin
    if FActivePage = FSharedFilesForm then
      FSharedFilesForm.ResetBrowse;
    if Supports(FActivePage, IBlogPage, ABlogPage) then
    begin
      ABlogPage.LeavePage;
      FActivePage.Enabled := False;
    end
    else
      FActivePage.Hide;
  end;
  FActivePage := APage;
  FActivePage.Show;
  FActivePage.BringToFront;
  if AChanged and Supports(FActivePage, IBlogPage, ABlogPage) then
  begin
    FActivePage.Enabled := True;
    ABlogPage.EnterPage(FWorker);
  end;
end;

{作用：选择模块。使用位置：左侧导航。
 实现方法：定位上次选中的业务页。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.Navigate(ASender: TObject; AIndex: Integer);
begin
  if not Assigned(FWorker) then
    Exit;
  case AIndex of
    NAV_MESSAGES: ShowMessages(ASender);
    NAV_CONTACTS: ShowContacts(ASender);
    NAV_FILES: FFilesMenu.ChooseItem(FFileSelection);
    NAV_BLOG: FBlogMenu.ChooseItem(FBlogSelection);
    NAV_TOOLS: FToolsMenu.ChooseItem(FToolSelection);
  end;
end;

{作用：显示当前会话。使用位置：消息导航。
 实现方法：复用已选聊天或显示空页。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ShowMessages(ASender: TObject);
var
  AChat: TChatFrame;
begin
  ActivateModule(NAV_MESSAGES, FChatList);
  if FChatFrames.TryGetValue(FSelected, AChat) then
    ActivatePage(AChat)
  else
    ActivatePage(Content.EmptyConversation);
end;

{作用：显示联系人。使用位置：联系人导航。
 实现方法：按选中的 Peer 显示右侧资料。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ShowContacts(ASender: TObject);
begin
  ActivateModule(NAV_CONTACTS, FContactList);
  FContactList.ClearMenuSelection;
  ActivatePage(FContactPage);
  RefreshContactPage;
end;

{作用：更新联系资料。使用位置：选择和快照刷新。
 实现方法：复用列表快照的连接与认证文案。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.RefreshContactPage;
var
  AProfile: TPeerProfile;
  AName, ARemark: string;
begin
  if FSelectedFriendState = cfsConfirmed then
    FContactPage.SpeedFrame.ShowPeer(FSelectedPeer, FSelectedPeerOnline)
  else
    FContactPage.SpeedFrame.ShowPeer('', False);
  if FSelectedPeer = '' then
  begin
    FContactPage.ShowProfile('', '', '', '', '', '', cfsUnconfirmed, False);
    Exit;
  end;
  TryGetFriendProfile(FSelectedPeer, AProfile);
  AName := PeerName(FSelectedPeer, AProfile.Name);
  ARemark := '';
  if Assigned(FUiState) then
    ARemark := FUiState.ReadString('PeerRemarks', FSelectedPeer, '');
  FContactPage.ShowProfile(FSelectedPeer, AName, AProfile.Slogan, ARemark,
    AProfile.Encoded, FSelectedPeerStatus, FSelectedFriendState, AProfile.Name <> '');
  if FSelectedAccount.Id <> '' then
  begin
    FContactPage.FriendButton.Visible := False;
    FContactPage.NameLabel.Caption := ChatTitle(FSelectedAccount) + ' · 设备 ' + AName;
  end;
end;

{作用：提交当前好友的测速。使用位置：资料页测速 Frame。
 实现方法：拷贝命令参数交给 Worker，完成结果关联同一 Worker 回到 VCL。写入时间：2026-12-19 17:14。}
function TP2PMainForm.StartPeerSpeedTest(const APeerId: string; const AId: TGUID;
  ADirection: TPeerSpeedDirection): Boolean;
var
  ATarget: string;
  ARequestId: TGUID;
  AWorker: TCommWorker;
begin
  ATarget := APeerId;
  ARequestId := AId;
  AWorker := FWorker;
  Result := SubmitUiCommand(
    {作用：开始测速服务任务。使用位置：通讯所有者。
     实现方法：用已捕获的好友、方向和编号启动。写入时间：2026-12-19 17:14。}
    procedure(const ACore: TP2PApplication)
    begin
      FServices.PeerSpeed.BeginTest(ATarget, ARequestId, ADirection,
        {作用：转交测速结果。使用位置：测速完成回调。
         实现方法：将本轮结果排队给 VCL。写入时间：2026-12-19 17:14。}
        procedure(AOutcome: TPeerSpeedOutcome; ARate: Double)
        begin
          TThread.Queue(AWorker,
            {作用：交付当前好友的测速结果。使用位置：VCL 主线程。
             实现方法：检查关闭状态，由 Frame 校验目标好友和请求编号。写入时间：2026-12-19 17:14。}
            procedure
            begin
              if not FClosing then
                FContactPage.SpeedFrame.Complete(ATarget, ARequestId, AOutcome, ARate);
            end);
        end);
    end, False);
end;

{作用：连接好友资料 Echo 与通讯所有者。使用位置：发送 Echo 动作。
 实现方法：经 Worker 提交，匹配回复或发送失败返回 VCL 线程。写入时间：2026-12-14 04:42。}
procedure TP2PMainForm.SendPeerEcho(const APeerId, AText: string; const ARequestId: TGUID;
  ADeadline: UInt64);
var
  ATarget, AInput: string;
  AId: TGUID;
  AWorker: TCommWorker;
begin
  if FClosing or not Assigned(FWorker) then
    Exit;
  ATarget := APeerId;
  AInput := AText;
  AId := ARequestId;
  AWorker := FWorker;
  AWorker.Submit(
    {作用：发送 Echo 并接收完成通知。使用位置：通讯所有者。
     实现方法：在会话层使用现有 Stable 连接。写入时间：2026-12-14 04:42。}
    procedure(const ACore: TP2PApplication)
    begin
      if not ACore.SessionNode.BeginEcho(ATarget, AInput, AId, ADeadline,
        {作用：将匹配的回复交给界面。使用位置：会话层收到 Echo 回复。
         实现方法：通过 Worker 关联队列转到主线程。写入时间：2026-12-14 04:42。}
        procedure(const ATextReply: string)
        var
          AReply: string;
        begin
          AReply := ATextReply;
          TThread.Queue(AWorker,
            {作用：显示回显原文。使用位置：VCL 主线程。
             实现方法：由好友资料页核对当前请求。写入时间：2026-12-14 04:42。}
            procedure
            begin
              if not FClosing then
                FContactPage.CompleteEcho(ATarget, AId, AReply, '');
            end);
        end) then
        TThread.Queue(AWorker,
          {作用：显示发送失败。使用位置：VCL 主线程。
           实现方法：将失败交回同一好友的本轮检测。写入时间：2026-12-14 04:42。}
          procedure
          begin
            if not FClosing then
              FContactPage.CompleteEcho(ATarget, AId, '', '当前没有可用的 Stable 链路，无法发送 Echo。');
          end);
    end);
end;

{作用：打开所选联系人的好友入口。使用位置：联系人详情。
 实现方法：沿用已有的好友申请及审核流程。写入时间：2026-12-05。}
procedure TP2PMainForm.ContactFriendClick(ASender: TObject);
begin
  if FSelectedPeer = '' then
    Exit;
  case FSelectedFriendState of
    cfsPending: FContactList.OpenFriendRequests;
    cfsUnconfirmed: AddFriend(ASender);
  end;
end;

{作用：切换文件页。使用位置：文件二级菜单。
 实现方法：显示任务或定位共享业务页。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ChooseFile(ASender: TObject; AIndex: Integer);
begin
  if not Assigned(FWorker) then
    Exit;
  ActivateModule(NAV_FILES, FFilesMenu);
  FFileSelection := AIndex;
  if AIndex = 0 then
  begin
    if not Assigned(FTransfersPage) then
    begin
      FTransfersPage := TNetelTransfersPage.CreateForTransfers(Self, FWorker);
      Mount(FTransfersPage, Content.PageHost);
    end;
    ActivatePage(FTransfersPage);
    FTransfersPage.Refresh;
  end
  else
  begin
    if not Assigned(FSharedFilesForm) then
    begin
      FSharedFilesForm := TNetelSharesPage.Create(Self);
      Mount(FSharedFilesForm, Content.PageHost);
      FSharedFilesForm.SharedFrame.ManagePage.TabVisible := False;
      FSharedFilesForm.SharedFrame.BrowsePage.TabVisible := False;
    end;
    if AIndex = 1 then
    begin
      FSharedFilesForm.ResetBrowse;
      FSharedFilesForm.SharedFrame.Pages.ActivePage := FSharedFilesForm.SharedFrame.ManagePage;
    end
    else
      FSharedFilesForm.SharedFrame.Pages.ActivePage := FSharedFilesForm.SharedFrame.BrowsePage;
    ActivatePage(FSharedFilesForm);
    FSharedFilesForm.ShowFor(FWorker, ShowFileTransfers);
  end;
end;

{作用：切换 Blog 页。使用位置：Blog 二级菜单。
 实现方法：保留文章编辑 Frame 和临时草稿。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ChooseBlog(ASender: TObject; AIndex: Integer);
begin
  if not Assigned(FWorker) or (AIndex < Low(FBlogPages)) or (AIndex > High(FBlogPages)) then
    Exit;
  ActivateModule(NAV_BLOG, FBlogMenu);
  FBlogSelection := AIndex;
  if not Assigned(FBlogPages[AIndex]) then
  begin
    case AIndex of
      0: FBlogPages[AIndex] := TBlogWriterFrame.Create(Self);
      1: FBlogPages[AIndex] := TBlogRemoteFrame.Create(Self);
      2: FBlogPages[AIndex] := TBlogSubscribersFrame.Create(Self);
    end;
    Mount(FBlogPages[AIndex], Content.PageHost);
  end;
  ActivatePage(FBlogPages[AIndex]);
end;

{作用：切换工具页。使用位置：齿轮菜单。
 实现方法：装配设置、当前工作参数、统计和数据库业务页。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ChooseTool(ASender: TObject; AIndex: Integer);
var
  AView: TCommView;
begin
  if not Assigned(FWorker) then
    Exit;
  ActivateModule(NAV_TOOLS, FToolsMenu);
  FToolSelection := AIndex;
  case AIndex of
    0, 3, TOOL_WORKING_PARAMETERS:
      begin
        if not Assigned(FSettingsPage) then
        begin
          FSettingsPage := TNetelSettingsPage.Create(Self);
          Mount(FSettingsPage, Content.PageHost);
          FSettingsPage.OnSaveAvatar := SaveLocalAvatar;
          FSettingsPage.SetAvatar(FLocalProfile.Encoded);
          AView := FWorker.Snapshot;
          if AView.LocalProfile.PeerId <> '' then
            FSettingsPage.RefreshProfile;
        end;
        ActivatePage(FSettingsPage);
        if AIndex = TOOL_WORKING_PARAMETERS then
        begin
          AView := FWorker.Snapshot;
          FSettingsPage.OpenWorkingParameters(AView.WorkingParameters,
            AView.DiscoveryServer);
        end
        else
          FSettingsPage.OpenFor(AIndex = 0);
      end;
    1:
      begin
        if not Assigned(FStableForm) then
        begin
          FStableForm := TNetelStablePage.Create(Self);
          Mount(FStableForm, Content.PageHost);
        end;
        FLastStableRefresh := GetTickCount64;
        FStableForm.RefreshStats(FWorker.Snapshot);
        ActivatePage(FStableForm);
      end;
    2:
      begin
        if not Assigned(FPeerDatabaseForm) then
        begin
          FPeerDatabaseForm := TNetelPeerDatabasePage.Create(Self);
          Mount(FPeerDatabaseForm, Content.PageHost);
        end;
        ActivatePage(FPeerDatabaseForm);
        FPeerDatabaseForm.ShowFor(FWorker);
      end;
    TOOL_VPN_ACCESS:
      begin
        if not Assigned(FVpnAccessPage) then
        begin
          FVpnAccessPage := TNetelVpnAccessPage.Create(Self);
          FVpnAccessPage.OnCommand := SubmitVpnGrant;
          Mount(FVpnAccessPage, Content.PageHost);
        end;
        ActivatePage(FVpnAccessPage);
        FVpnAccessPage.Choose(FVpnAccessPage.RefreshButton);
      end;
    TOOL_UNATTENDED_DESKTOP:
      begin
        if not Assigned(FDesktopAccessPage) then
        begin
          FDesktopAccessPage := TNetelDesktopAccessPage.Create(Self);
          FDesktopAccessPage.OnCommand := SubmitDesktopGrant;
          Mount(FDesktopAccessPage, Content.PageHost);
        end;
        ActivatePage(FDesktopAccessPage);
        FDesktopAccessPage.Reload;
      end;
  end;
end;

{作用：同步本机 Peer 的资料快照。使用位置：通讯快照及保存成功回调。
 实现方法：一次替换整组资料，头像有变化时刷新有关控件。写入时间：2026-12-20。}
procedure TP2PMainForm.ApplyLocalProfile(const AProfile: TPeerProfile);
var
  AAvatarChanged: Boolean;
begin
  AAvatarChanged := AProfile.Encoded <> FLocalProfile.Encoded;
  FLocalProfile := AProfile;
  if not AAvatarChanged then
    Exit;
  DisplayAvatar(Navigation.AvatarImage, AProfile.Encoded);
  if Assigned(FSettingsPage) then
    FSettingsPage.SetAvatar(AProfile.Encoded);
  RefreshChatAvatars;
end;

{作用：接收好友头像列表。使用位置：Worker 快照刷新。
 实现方法：只在版本变化时替换缓存并重绑已打开的聊天行。写入时间：2026-12-04 22:00。}
procedure TP2PMainForm.ApplyFriendProfiles(const AView: TCommView);
var
  AIndex: Integer;
begin
  if FFriendProfileVersion = AView.ProfileVersion then
    Exit;
  FFriendProfileVersion := AView.ProfileVersion;
  FFriendProfiles := AView.FriendProfiles;
  FFriendProfileIndex.Clear;
  for AIndex := 0 to High(FFriendProfiles) do
    FFriendProfileIndex.Add(FFriendProfiles[AIndex].PeerId, AIndex);
  RefreshChatAvatars;
end;

{作用：按 GUID 读取已发布的好友资料。使用位置：联系人详情和头像显示。
 实现方法：索引指向同一个 Worker 快照。写入时间：2026-12-20。}
function TP2PMainForm.TryGetFriendProfile(const APeerId: string;
  out AProfile: TPeerProfile): Boolean;
var
  AIndex: Integer;
begin
  Result := FFriendProfileIndex.TryGetValue(UpperCase(APeerId), AIndex);
  if Result then
    AProfile := FFriendProfiles[AIndex]
  else
    AProfile := Default(TPeerProfile);
end;

{作用：刷新聊天头像缓存。使用位置：本机或好友资料变化。
 实现方法：重新按需解码，保留各会话历史与滚动位置。写入时间：2026-12-04 22:00。}
procedure TP2PMainForm.RefreshChatAvatars;
var
  AFrame: TChatFrame;
begin
  FChatAvatarPictures.Clear;
  for AFrame in FChatFrames.Values do
    AFrame.RefreshAvatars;
end;

{作用：解析消息头像。使用位置：气泡和图片行。
 实现方法：按 Peer GUID 复用已解码图片，缺失时共用默认头像。写入时间：2026-12-04 22:00。}
function TP2PMainForm.ResolveChatAvatar(const APeerId: string; AOutgoing: Boolean): TPicture;
const
  MAX_AVATAR_PICTURES = 128;
var
  AKey, AEncoded: string;
  AProfile: TPeerProfile;
begin
  if AOutgoing then
  begin
    AKey := FLocalProfile.PeerId;
    AEncoded := FLocalProfile.Encoded;
  end
  else
  begin
    AKey := UpperCase(APeerId);
    if TryGetFriendProfile(AKey, AProfile) then
      AEncoded := AProfile.Encoded;
  end;
  if AEncoded = '' then
    AKey := '';
  if FChatAvatarPictures.TryGetValue(AKey, Result) then
    Exit;
  if FChatAvatarPictures.Count >= MAX_AVATAR_PICTURES then
    FChatAvatarPictures.Clear;
  Result := TPicture.Create;
  try
    LoadAvatarPicture(Result, AEncoded);
    FChatAvatarPictures.Add(AKey, Result);
  except
    Result.Free;
    raise;
  end;
end;

{作用：提交头像保存请求。使用位置：程序设置。
 实现方法：通过 Worker 写入用户资料，返回主线程后显示保存结果。写入时间：2026-12-04 22:00。}
procedure TP2PMainForm.SaveLocalAvatar(const AEncoded: string);
begin
  if not Assigned(FWorker) or (FLocalProfile.PeerId = '') then
  begin
    FSettingsPage.AvatarSaved('通讯尚未就绪，请在启动完成后重试');
    Exit;
  end;
  FWorker.Submit(
    {作用：写入本机资料块。使用位置：通讯所有者。
     实现方法：记录成功或异常文本，排队通知设置页。写入时间：2026-12-04 22:00。}
    procedure(const ACore: TP2PApplication)
    var
      AErrorText: string;
      AProfile: TPeerProfile;
    begin
      try
        ACore.SaveLocalAvatar(AEncoded);
        AProfile := ACore.LocalProfile;
      except
        on AError: Exception do
          AErrorText := AError.Message;
      end;
      TThread.Queue(FWorker,
        {作用：交回头像保存结果。使用位置：VCL 主线程。
         实现方法：成功时刷新两个预览，显示结果。写入时间：2026-12-04 22:00。}
        procedure
        begin
          if FClosing then
            Exit;
          if AErrorText = '' then
            ApplyLocalProfile(AProfile);
          FSettingsPage.AvatarSaved(AErrorText);
        end);
    end);
end;

{作用：提交无人值守授权表的操作。使用位置：设置页。
 实现方法：通讯线程负责读取或变更权限，VCL 接收完成后的快照。写入时间：2026-12-10 22:14。}
procedure TP2PMainForm.SubmitDesktopGrant(AAction: TGrantAction; const AGrant: TDesktopAccessGrant);
var
  ARequest: TDesktopAccessGrant;
begin
  if not Assigned(FWorker) or FClosing then
    raise EInvalidOpException.Create('通讯尚未就绪，请重试');
  ARequest := AGrant;
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    var
      ARows: TArray<TDesktopGrantRow>;
      AErrorText: string;
    begin
      try
        case AAction of
          gaSave: FServices.Desktop.SaveUnattendedGrant(ARequest);
          gaRemove: FServices.Desktop.RevokeGrant(GUIDToString(ARequest.PeerId));
        end;
        ARows := FServices.Desktop.GrantRows;
      except
        on AError: Exception do
          AErrorText := AError.Message;
      end;
      TThread.Queue(FServices.Worker,
        procedure
        begin
          if not FClosing then
            FDesktopAccessPage.ApplyRows(ARows, ARequest.PeerId, AErrorText);
        end);
    end);
end;

{作用：打开身份管理窗口。使用位置：联系人菜单。
 实现方法：复用主窗口持有的身份窗口及通讯所有者。写入时间：2026-12-02 01:00。}
procedure TP2PMainForm.ShowIdentity(ASender: TObject);
begin
  OpenIdentityPage('');
end;

{作用：直接显示好友分组。使用位置：联系人二级菜单。
 实现方法：复用右侧业务页，每次进入读取当前账号快照。写入时间：2026-12-30 00:18。}
procedure TP2PMainForm.ShowGroups(ASender: TObject);
begin
  if not Assigned(FAccessPage) then
  begin
    FAccessPage := TNetelAccessPage.Create(Self);
    Mount(FAccessPage, Content.PageHost);
  end;
  ActivatePage(FAccessPage);
  FAccessPage.ShowFor(FWorker);
end;

{作用：打开身份页并按需导入公钥。使用位置：联系人模块。
 实现方法：把目标 ID 随读取请求传递，刷新完成后再选择文件。写入时间：2026-12-11 23:34。}
procedure TP2PMainForm.OpenIdentityPage(const AImportPeerId: string);
begin
  if not Assigned(FWorker) then
    Exit;
  ActivateModule(NAV_CONTACTS, FContactList);
  if not Assigned(FIdentityForm) then
  begin
    FIdentityForm := TNetelIdentityPage.Create(Self);
    FIdentityForm.AccountFrame.OnDevice := OpenDevice;
    Mount(FIdentityForm, Content.PageHost);
  end;
  ActivatePage(FIdentityForm);
  FIdentityForm.ShowFor(FWorker, AImportPeerId);
end;

{作用：申请添加右键选中的联系人。使用位置：联系人菜单。
 实现方法：复核目标并复用验证消息或待处理申请页。写入时间：2026-12-11 23:33。}
procedure TP2PMainForm.AddSelectedPeer(ASender: TObject);
var
  APeer: string;
begin
  APeer := FContactList.MenuPeerId;
  if not Assigned(FWorker) or (APeer = '') or not SameText(APeer, FSelectedPeer) or
    (FLocalProfile.PeerId = '') or SameText(APeer, FLocalProfile.PeerId) then
    Exit;
  case FSelectedFriendState of
    cfsPending: FContactList.OpenFriendRequests;
    cfsUnconfirmed: ConfirmFriend(APeer, PeerName(APeer, ''));
  end;
end;

{作用：导入所选联系人的公钥。使用位置：用户名右键菜单和资料页。
 实现方法：固定当前 GUID，复用身份页的文件选择和结果反馈。写入时间：2026-12-11 23:33。}
procedure TP2PMainForm.ImportSelectedKey(ASender: TObject);
var
  APeer: string;
begin
  APeer := FSelectedPeer;
  if not Assigned(FWorker) or (APeer = '') then
    Exit;
  if (ASender = FContactList.ImportKeyAction) and
    not SameText(APeer, FContactList.MenuPeerId) then
    Exit;
  OpenIdentityPage(APeer);
end;

{作用：提交添加好友申请。使用位置：联系人菜单。
 实现方法：校验 GUID 后允许为已知或尚未发现的 Peer 提交验证消息。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.AddFriend(ASender: TObject);
var
  AId: string;
  AContact: TContact;
begin
  AId := FSelectedPeer;
  if not InputQuery('添加好友', '请输入对方的 Peer GUID', AId) then
    Exit;
  if not Assigned(FWorker) or (FLocalProfile.PeerId = '') then
  begin
    MessageDlg('通讯尚未就绪，请在启动完成后重试。', mtInformation, [mbOK], 0);
    Exit;
  end;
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
  FContactList.OpenFriendRequests;
end;

{作用：展示好友申请及结果。使用位置：联系人菜单。
 实现方法：用独立 Frame 展示申请列表，保留当前聊天。写入时间：2026-11-30 12:00。}
procedure TP2PMainForm.ShowFriendRequests(ASender: TObject);
begin
  if not Assigned(FWorker) then
    Exit;
  ActivateModule(NAV_CONTACTS, FContactList);
  if not Assigned(FFriendFrame) then
  begin
    FFriendFrame := TFriendRequestsFrame.Create(Self);
    FFriendFrame.OutputPin := Self;
    Mount(FFriendFrame, Content.PageHost);
  end;
  ActivatePage(FFriendFrame);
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
  FContactList.SetPendingRequests(APending);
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

{作用：取得备注优先的 Peer 称呼。使用位置：聊天消息及其他现有称呼入口。
 实现方法：复用 PeerLabel 返回原有称呼。补注时间：2026-12-07 11:38。}
function TP2PMainForm.DescribePeer(const AId: string): string;
var
  AOriginalLabel: string;
begin
  Result := PeerLabel(AId, False, AOriginalLabel);
end;

{作用：生成 Peer 的显示文字及原有称呼。使用位置：联系人列表、私聊标题及现有称呼入口。
 实现方法：沿用原称呼的回退顺序，按调用位置在备注前加上用户名。写入时间：2026-12-07 11:38。}
function TP2PMainForm.PeerLabel(const AId: string; AIncludeName: Boolean;
  out AOriginalLabel: string): string;
var
  AProfile: TPeerProfile;
  ARemark: string;
begin
  AOriginalLabel := '我';
  if AId = FLocalProfile.PeerId then
    Exit(AOriginalLabel);

  ARemark := '';
  if Assigned(FUiState) then
    ARemark := FUiState.ReadString('PeerRemarks', AId, '');
  AOriginalLabel := ARemark;
  if (ARemark <> '') and not AIncludeName then
    Exit(ARemark);

  TryGetFriendProfile(AId, AProfile);
  Result := PeerName(AId, AProfile.Name);
  if ARemark = '' then
    AOriginalLabel := Result
  else
  begin
    if Result = '' then
      Result := AId;
    Result := Result + ' - ' + ARemark;
  end;
end;

{作用：取得好友资料中的名字。使用位置：联系人资料与列表称呼。
 实现方法：优先使用已同步的名字，缺省时读取发现名称。写入时间：2026-12-04。}
function TP2PMainForm.PeerName(const AId, AProfileName: string): string;
var
  AContact: TContact;
begin
  if AProfileName <> '' then
    Exit(AProfileName);
  for AContact in FContacts do
    if AContact.Id = AId then
      Exit(AContact.Name);
  Result := AId;
end;

{作用：提供侧栏头像来源。使用位置：好友行与私聊行。
 实现方法：检查当前已同步的头像，并发布供共用控件查图的 GUID。
 写入时间：2026-12-05 00:55。}
procedure TP2PMainForm.SetSidebarAvatar(var ARow: TSidebarRow; const APeerId: string);
var
  AProfile: TPeerProfile;
begin
  ARow.AvatarId := APeerId;
  ARow.HasAvatar := TryGetFriendProfile(APeerId, AProfile) and
    (AProfile.Encoded <> '');
  if ARow.HasAvatar then
    ARow.AvatarContent := AProfile.Encoded;
end;

{作用：生成会话列表行。使用位置：主窗体发布侧栏快照。
 实现方法：从会话与最新消息快照生成标题、单行摘要和本地时间。
 写入时间：2026-12-05 00:55。}
function TP2PMainForm.ChatSidebarRow(const AChat: TChatInfo): TSidebarRow;
var
  AStoredAt: TDateTime;
begin
  Result := Default(TSidebarRow);
  Result.Id := AChat.Id;
  Result.Caption := ChatTitle(AChat);
  if AChat.UnreadCount > 0 then
    Result.Caption := Format('[%d] %s', [AChat.UnreadCount, Result.Caption]);
  Result.Pinned := AChat.Pinned;
  Result.IsAccountChat := AChat.IsAccount;
  Result.LastIncomingSequence := AChat.LastIncomingSequence;
  if AChat.Closed then
    Result.Caption := Result.Caption + '  · 已结束';
  if not AChat.IsGroup then
    SetSidebarAvatar(Result, ChatPeer(AChat));
  if AChat.LastMessage.Sequence <= 0 then
    Exit;
  if AChat.LastMessage.Kind = cmVoice then
    Result.Subtitle := '[语音]'
  else if AChat.LastMessage.Kind = cmImage then
    Result.Subtitle := '[图片]'
  else
    Result.Subtitle := Trim(AChat.LastMessage.Body.Replace(#13#10, ' ')
      .Replace(#13, ' ').Replace(#10, ' ').Replace(#9, ' '));
  if AChat.LastMessage.Outgoing then
    Result.Subtitle := '我：' + Result.Subtitle
  else if AChat.LastMessage.SenderName <> '' then
    Result.Subtitle := AChat.LastMessage.SenderName + '：' + Result.Subtitle
  else if AChat.IsGroup then
    Result.Subtitle := DescribePeer(AChat.LastMessage.Sender) + '：' + Result.Subtitle;
  if AChat.DeliveryText <> '' then
    Result.Subtitle := '[' + AChat.DeliveryText + '] ' + Result.Subtitle;
  AStoredAt := AChat.LastMessage.StoredAt;
  if AStoredAt <= 0 then
    Exit;
  if DateOf(AStoredAt) = Date then
    Result.TimeText := FormatDateTime('hh:nn', AStoredAt)
  else if DateOf(AStoredAt) = Date - 1 then
    Result.TimeText := '昨天'
  else if YearOf(AStoredAt) = YearOf(Date) then
    Result.TimeText := FormatDateTime('m/d', AStoredAt)
  else
    Result.TimeText := FormatDateTime('yyyy/m/d', AStoredAt);
end;

{作用：定位设备所属的好友账号。使用位置：联系人和旧会话入口。
 实现方法：只匹配已关联的账号私聊，排除群成员及本人设备。写入时间：2026-12-29 01:21。}
function TP2PMainForm.PeerChat(const APeer: string): TChatInfo;
var
  AChat: TChatInfo;
begin
  for AChat in FChats do
    if AChat.IsAccount and not AChat.IsGroup and (AChat.FriendRevision > 0) and
      (IndexText(APeer, AChat.Members) >= 0) then
      Exit(AChat);
  Result := Default(TChatInfo);
end;

{作用：选择联系人资料所对应的设备。使用位置：联系人聚合。
 实现方法：优先保留原设备好友，其次按稳定标识选择，不随在线状态改换操作对象。写入时间：2026-12-29 01:21。}
function TP2PMainForm.AccountAnchor(const AChat: TChatInfo): string;
var
  AIndex: Integer;
  AFriend: Boolean;
begin
  Result := '';
  AFriend := False;
  for AIndex := 0 to High(FContacts) do
    if (IndexText(FContacts[AIndex].Id, AChat.Members) >= 0) and
      ((Result = '') or (not AFriend and FPeerLinks[AIndex].IsFriend) or
      ((AFriend = FPeerLinks[AIndex].IsFriend) and (CompareStr(FContacts[AIndex].Id, Result) < 0))) then
    begin
      Result := FContacts[AIndex].Id;
      AFriend := FPeerLinks[AIndex].IsFriend;
    end;
end;

{作用：统计可用于账号聊天的在线设备。使用位置：联系人和会话标题。
 实现方法：只计入已认证、无账号告警的有效名单成员。写入时间：2026-12-29 01:21。}
function TP2PMainForm.OnlineDevices(const AChat: TChatInfo): Integer;
var
  AIndex: Integer;
begin
  Result := 0;
  for AIndex := 0 to High(FContacts) do
    if FContacts[AIndex].Online and FPeerLinks[AIndex].PeerAuthenticated and
      not FPeerLinks[AIndex].AccountWarning and (IndexText(FContacts[AIndex].Id, AChat.Members) >= 0) then
      Inc(Result);
end;

{作用：同步已显示的账号消息。使用位置：前台会话刷新。
 实现方法：捕获本次会话和已加载上界，通讯线程按原消息编号同步。写入时间：2026-12-29 01:21。}
procedure TP2PMainForm.MarkAccountRead(const AId: string; ASequence: Int64);
begin
  FNextAccountRead := GetTickCount64 + 500;
  SubmitUiCommand(
    {作用：本机标读。使用位置：通讯线程。
     实现方法：仅处理当前账号仍可读取的会话。写入时间：2026-12-29 01:21。}
    procedure(const ACore: TP2PApplication)
    begin
      if Assigned(ACore.Accounts) then
        ACore.Accounts.ReadThrough(AId, ASequence);
    end, False);
end;

{作用：更新会话和联系人列表快照。使用位置：启动、选择改变或 Worker 快照更新。
 实现方法：发布好友和在线用户的列表行，按 GUID 恢复选择并更新右侧详情。
 写入时间：2026-12-05 00:24（补注）。}
procedure TP2PMainForm.RefreshLists;
var
  AStatus: string;
  AIndex, AVisibleCount, AOnline: Integer;
  AAccount: TChatInfo;
  AView: TCommView;
  ALink: TPeerLink;
  ARequest: TFriendRequest;
  AUpdate: TSidebarPinData;
  AData: ICommData;
  APin: ICommReceiver;
begin
  AView := FWorker.Snapshot;
  FContacts := AView.Contacts;
  FPeerLinks := AView.PeerLinks;
  FChats := Copy(AView.Chats);
  for AIndex := 0 to High(FChats) do
    if not FChats[AIndex].IsAccount and not FChats[AIndex].IsGroup and
      (IndexText(ChatPeer(FChats[AIndex]), AView.InactivePeers) >= 0) then
      FChats[AIndex].Closed := True;
  FSelectedAccount := Default(TChatInfo);
  FSelectedFriendState := cfsUnconfirmed;
  FSelectedPeerOnline := False;
  FSelectedPeerForcePlain := False;
  AUpdate := TSidebarPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := spLists;
  AUpdate.ChatId := FSelected;
  SetLength(AUpdate.Contacts, Length(FContacts));
  SetLength(AUpdate.Chats, Length(FChats));
  AVisibleCount := 0;
  for AIndex := 0 to High(FContacts) do
  begin
    ALink := FPeerLinks[AIndex];
    if IndexText(FContacts[AIndex].Id, AView.InactivePeers) >= 0 then
      Continue;
    AAccount := PeerChat(FContacts[AIndex].Id);
    if AAccount.Id <> '' then
    begin
      if AccountAnchor(AAccount) <> FContacts[AIndex].Id then
        Continue;
    end
    else if not ALink.IsFriend and not FContacts[AIndex].Online then
      Continue;
    if ALink.Kind in [plLanDirect, plWanDirect, plRelayed] then
    begin
      AStatus := '在线';
      case ALink.Kind of
        plLanDirect: AStatus := AStatus + ' · 局域网直连';
        plWanDirect: AStatus := AStatus + ' · 广域网直连';
        plRelayed: AStatus := AStatus + ' · 转发';
      end;
      if ALink.Kind in [plLanDirect, plWanDirect] then
        if ALink.HolePunched then
          AStatus := AStatus + '（已打洞）'
        else
          AStatus := AStatus + '（未打洞）';
      AStatus := AStatus + ' · ' + SecurityCaption(ALink);
      if ALink.Stages <> [] then
        AStatus := AStatus + ' · ' + PeerConnectionStageCaption(ALink.Stages);
    end
    else if (pcsRetry in ALink.Stages) and (ALink.RetrySeconds > 0) then
      AStatus := Format('离线 · %d 秒后重试', [ALink.RetrySeconds])
    else if ALink.Stages <> [] then
      AStatus := PeerConnectionStageCaption(ALink.Stages)
    else if ALink.Kind = plDetecting then
      AStatus := '检测中'
    else
      AStatus := '离线';
    AUpdate.Contacts[AVisibleCount].Id := FContacts[AIndex].Id;
    AUpdate.Contacts[AVisibleCount].Caption := PeerLabel(FContacts[AIndex].Id, True,
      AUpdate.Contacts[AVisibleCount].SortCaption);
    AUpdate.Contacts[AVisibleCount].IsFriend := ALink.IsFriend;
    AUpdate.Contacts[AVisibleCount].PeerAuthenticated :=
      FContacts[AIndex].Online and ALink.PeerAuthenticated;
    if AAccount.Id <> '' then
    begin
      AOnline := OnlineDevices(AAccount);
      AUpdate.Contacts[AVisibleCount].SortCaption := ChatTitle(AAccount);
      AUpdate.Contacts[AVisibleCount].Caption := ChatTitle(AAccount) +
        Format(' · %d/%d 在线', [AOnline, Length(AAccount.Members)]);
      AUpdate.Contacts[AVisibleCount].IsFriend := True;
      AUpdate.Contacts[AVisibleCount].PeerAuthenticated := AOnline > 0;
      AStatus := Format('账号 %d/%d 在线 · 当前设备 ', [AOnline, Length(AAccount.Members)]) + AStatus;
    end;
    SetSidebarAvatar(AUpdate.Contacts[AVisibleCount], FContacts[AIndex].Id);
    Inc(AVisibleCount);
    if FContacts[AIndex].Id = FSelectedPeer then
    begin
      AUpdate.PeerId := FSelectedPeer;
      FSelectedAccount := AAccount;
      FSelectedPeerStatus := AStatus;
      FSelectedPeerOnline := FContacts[AIndex].Online;
      FSelectedPeerForcePlain := ALink.ForcePlain;
      if ALink.IsFriend then
        FSelectedFriendState := cfsConfirmed;
    end;
  end;
  SetLength(AUpdate.Contacts, AVisibleCount);
  FSelectedPeer := AUpdate.PeerId;
  if (FSelectedPeer <> '') and (FSelectedFriendState = cfsUnconfirmed) then
    for ARequest in AView.FriendRequests do
      if SameText(ARequest.PeerId, FSelectedPeer) and (ARequest.Decision = 0) then
      begin
        FSelectedFriendState := cfsPending;
        Break;
      end;
  for AIndex := 0 to High(FChats) do
    AUpdate.Chats[AIndex] := ChatSidebarRow(FChats[AIndex]);
  APin := FChatList;
  APin.Receive(AData);
  APin := FContactList;
  APin.Receive(AData);
  if FSelectedFriendState = cfsPending then
  begin
    FContactList.AddPeerAction.Caption := '查看好友申请';
    FContactList.AddPeerAction.Hint := '查看待处理的好友申请';
  end
  else
  begin
    FContactList.AddPeerAction.Caption := '添加好友';
    FContactList.AddPeerAction.Hint := '向选中的联系人发送好友申请';
  end;
  ContactMessageAction.Enabled := FSelectedPeer <> '';
  RefreshVoiceAction;
  ContactSendFileAction.Enabled := FSelectedFriendState = cfsConfirmed;
  ContactViewBlogAction.Enabled := ContactSendFileAction.Enabled;
  ContactViewSharesAction.Enabled := ContactSendFileAction.Enabled;
  ContactShareScreenAction.Enabled := ContactSendFileAction.Enabled;
  RefreshVpnActions;
  ContactDeleteFriendAction.Enabled := ((FSelectedAccount.Id = '') and (FSelectedFriendState = cfsConfirmed)) or
    ((FSelectedAccount.Id <> '') and AView.AccountManager);
  ContactSecurityAction.Enabled := FSelectedFriendState = cfsConfirmed;
  if FSelectedPeerForcePlain then
    ContactSecurityAction.Caption := '调试：恢复自动协商'
  else
    ContactSecurityAction.Caption := '调试：切换为明文…';
  RefreshContactPage;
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
  AOwner, APeerFound, AGroupVoice, ACanLeave: Boolean;
  AMember, APeer: string;
  AIndex: Integer;
begin
  AOwner := False;
  ACanLeave := False;
  ShowBoardAction.Enabled := False;
  AGroupVoice := False;
  Content.DesktopButton.Enabled := False;
  SendChatFileAction.Enabled := False;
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
    ShowBoardAction.Enabled := not AChat.Closed and not AChat.IsAccount;
    AGroupVoice := AChat.IsGroup and not AChat.Closed and not AChat.IsAccount;
    Content.DesktopButton.Enabled := not AChat.Closed and not AChat.IsAccount;
    AOwner := not AChat.Closed and AChat.IsGroup and
      (AChat.CanManageAccountGroup or ((not AChat.IsAccount) and (AChat.Owner = FLocalProfile.PeerId)));
    ACanLeave := AOwner or AChat.CanLeaveAccountGroup;
    AUpdate := TChatPinData.Create;
    AData := AUpdate;
    AUpdate.Kind := cpHeader;
    AUpdate.BubbleVariants := FChatBubbleVariants;
    AUpdate.ChatId := AChat.Id;
    AUpdate.Text := '  ' + ChatTitle(AChat, True);
    AUpdate.Accepted := not AChat.Closed;
    AUpdate.TextOnly := AChat.IsAccount;
    AUpdate.CanRename := AUpdate.Accepted and (AFrame.DraftPeer = '') and
      (AOwner or (not AChat.IsGroup and not AChat.IsAccount));
    if AChat.IsGroup then
    begin
      AUpdate.Text := AUpdate.Text + Format('  · %d 位成员', [Length(AChat.Members)]);
      if AChat.IsAccount then
      begin
        SetLength(AUpdate.GroupMembers, Length(AChat.Members));
        for AIndex := 0 to High(AChat.Members) do
        begin
          AUpdate.GroupMembers[AIndex].Guid := AChat.Members[AIndex];
          AUpdate.GroupMembers[AIndex].Name := AChat.AccountMemberNames[AIndex];
        end;
      end
      else if not AChat.Closed then
      begin
        AUpdate.GroupSecurity := AChat.GroupSecurity;
        AUpdate.GroupMembers := GroupMemberRows(AChat.Members, FContacts,
          FLocalProfile.PeerId, FLocalProfile.Name, DescribePeer);
      end;
      if not AChat.IsAccount then
        for AMember in AChat.Members do
          AUpdate.Hint := AUpdate.Hint + DescribePeer(AMember) +
            PeerSecurityCaption(AMember) + sLineBreak;
    end
    else if AChat.IsAccount then
    begin
      if AChat.FriendRevision > 0 then
        AUpdate.Text := AUpdate.Text + Format(' · %d/%d 设备在线', [OnlineDevices(AChat), Length(AChat.Members)]);
      if AChat.DeliveryText <> '' then
        AUpdate.Text := AUpdate.Text + ' · ' + AChat.DeliveryText;
      for AMember in AChat.Members do
        AUpdate.Hint := AUpdate.Hint + DescribePeer(AMember) + '  ' + AMember + sLineBreak;
      SendChatFileAction.Enabled := not AChat.Closed and
        (IndexText(FLocalProfile.PeerId, AChat.Members) >= 0) and (Length(AChat.Members) > 1);
      for AIndex := 0 to High(FPeerLinks) do
        if FPeerLinks[AIndex].AccountWarning and (IndexText(FContacts[AIndex].Id, AChat.Members) >= 0) then
        begin
          AUpdate.Text := AUpdate.Text + ' · ' + ACCOUNT_WARNING_CAPTION;
          Break;
        end;
    end
    else
    begin
      APeer := ChatPeer(AChat);
      APeerFound := False;
      for AIndex := 0 to High(FContacts) do
        if FContacts[AIndex].Id = APeer then
        begin
          APeerFound := True;
          if (AIndex < Length(FPeerLinks)) and
            (FPeerLinks[AIndex].Kind in [plLanDirect, plWanDirect, plRelayed]) then
          begin
            AUpdate.HasConnectionDetails := True;
            SendChatFileAction.Enabled := not AChat.Closed and (AFrame.DraftPeer = '') and
              (AIndex < Length(FPeerLinks)) and (FPeerLinks[AIndex].Security in [psPlain, psEncrypted]);
            AUpdate.Text := AUpdate.Text + '  · 在线';
            if AIndex < Length(FPeerLinks) then
            begin
              AUpdate.Text := AUpdate.Text + ' · ' + SecurityCaption(FPeerLinks[AIndex]);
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
              AUpdate.Hint := AUpdate.Hint + SecurityCaption(FPeerLinks[AIndex]);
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
    AFrame.GroupVoiceButton.Visible := AGroupVoice;
  end;
  GroupVoiceAction.Enabled := AGroupVoice and not FVoiceBusy and not FClosing;
  InviteAction.Enabled := AOwner;
  RemoveAction.Enabled := AOwner;
  LeaveAction.Enabled := ACanLeave;
  Content.InviteButton.Visible := AOwner;
  Content.RemoveButton.Visible := AOwner;
  Content.LeaveButton.Visible := ACanLeave;
end;

{作用：临时切换所选好友的通信模式。使用位置：好友资料页的调试按钮。
 实现方法：明确确认明文后交给通讯所有者重连。写入时间：2026-12-02 02:00。}
procedure TP2PMainForm.ToggleContactSecurity(ASender: TObject);
var
  APeer: string;
  AForcePlain: Boolean;
begin
  APeer := FSelectedPeer;
  if (APeer = '') or not ContactSecurityAction.Enabled or not Assigned(FWorker) then
    Exit;
  AForcePlain := not FSelectedPeerForcePlain;
  if AForcePlain and (MessageDlg('仅为调试：与「' + DescribePeer(APeer) +
    '」重新连接，并请求使用未加密的通信？' + sLineBreak +
    '待发消息也可能以未加密的方式发送。若对方要求认证，对方也须允许明文。' +
    sLineBreak + '此设置仅在本次运行期间有效。',
    mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes) then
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
 实现方法：私聊按调用位置组合用户名和备注，群聊使用群名。写入时间：2026-11-29 12:00。}
function TP2PMainForm.ChatTitle(const AChat: TChatInfo; AIncludeName: Boolean): string;
var
  APeer, AName, AOriginalLabel: string;
begin
  Result := AChat.Title;
  if AChat.IsAccount and not AChat.IsGroup and (AChat.FriendRevision > 0) and Assigned(FUiState) then
  begin
    AName := FUiState.ReadString('PeerRemarks', AccountAnchor(AChat), '');
    if AName <> '' then
      Result := AName;
  end;
  if AChat.IsGroup or AChat.IsAccount then
    Exit;
  APeer := ChatPeer(AChat);
  AName := PeerLabel(APeer, AIncludeName, AOriginalLabel);
  if (AName <> '') and (AName <> APeer) then
    Result := AName;
  if PeerChat(APeer).Id <> '' then
    Result := '设备 · ' + Result;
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
        if not AChat.CanManageAccountGroup and (AChat.IsAccount or (AChat.Owner <> FLocalProfile.PeerId)) then
          Exit;
        AName := AChat.Title;
        if InputQuery('编辑群名', '群名', AName) then
          FWorker.Submit(
            procedure(const ACore: TP2PApplication)
            begin
              ACore.RenameConversationGroup(AId, AName);
            end);
      end
      else if Assigned(FUiState) then
      begin
        APeer := ChatPeer(AChat);
        if APeer = '' then
          Exit;
        AName := FUiState.ReadString('PeerRemarks', APeer, '');
        if InputQuery('编辑好友备注', '备注', AName) then
          SavePeerRemark(APeer, AName);
      end;
      Exit;
    end;
end;

{作用：保存好友的本机备注。使用位置：联系人资料和私聊标题编辑。
 实现方法：更新对应 GUID 的备注，提交界面状态并刷新称呼。写入时间：2026-12-07 11:24。}
procedure TP2PMainForm.SavePeerRemark(const APeerId, ARemark: string);
var
  AValue: string;
begin
  if not Assigned(FUiState) then
    Exit;
  AValue := Trim(ARemark);
  if AValue = '' then
    FUiState.DeleteKey('PeerRemarks', APeerId)
  else
    FUiState.WriteString('PeerRemarks', APeerId, AValue);
  SaveChatSelection;
  RefreshLists;
  RefreshHeader;
end;

{作用：装载主窗体界面状态。使用位置：首个有效通讯快照。
 实现方法：将数据库状态读入无文件名的内存对象。写入时间：2026-12-06 00:04。}
procedure TP2PMainForm.LoadUiState(const AText: string);
var
  ALines: TStringList;
begin
  ALines := TStringList.Create;
  try
    ALines.Text := AText;
    FUiState := TMemIniFile.Create('');
    FUiState.SetStrings(ALines);
  finally
    ALines.Free;
  end;
end;

{作用：恢复上次选中的会话。使用位置：首个有效的通讯快照。
 实现方法：读取当前数据库对应的界面状态，并按 ID 匹配可用会话。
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

{作用：保存会话及本机备注。使用位置：备注编辑和主窗体退出。
 实现方法：快照经 Worker 写库，退出时提交最终快照。
 写入时间：2026-11-29 12:00。}
procedure TP2PMainForm.SaveChatSelection(AOnExit: Boolean);
var
  ALines: TStringList;
  AText: string;
begin
  if not Assigned(FUiState) or not Assigned(FWorker) or FRestoreSelection then
    Exit;
  ALines := TStringList.Create;
  try
    FUiState.WriteString('Window', 'SelectedChat', FSelected);
    FUiState.GetStrings(ALines);
    AText := ALines.Text;
  finally
    ALines.Free;
  end;
  if AOnExit then
    FWorker.SetFinalUiState(AText)
  else
    try
      FWorker.Submit(
        {作用：提交当前界面状态。使用位置：Worker 命令队列。
         实现方法：只将文本值交给数据库所有者。写入时间：2026-12-06 00:04。}
        procedure(const ACore: TP2PApplication)
        begin
          ACore.SaveNetelUiState(AText);
        end);
    except
      on AError: EInvalidOpException do
        ShowWorkerError(AError.Message);
    end;
end;

{作用：确认并删除本机会话历史。使用位置：聊天列表的删除 PIN。
 实现方法：后台事务成功后清理旧 Frame，聊天版本快照负责刷新列表。写入时间：2026-12-06 22:29。}
procedure TP2PMainForm.DeleteChat(const AChatId: string);
var
  AChat: TChatInfo;
begin
  for AChat in FChats do
    if (AChat.Id = AChatId) and not AChat.IsAccount then
    begin
      if MessageDlg('删除「' + ChatTitle(AChat) + '」及该会话在本机的聊天记录？',
        mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes then
        Exit;
      FWorker.Submit(
        procedure(const ACore: TP2PApplication)
        begin
          ACore.Chat.DeleteChat(AChatId);
          TThread.Queue(FWorker,
            procedure
            begin
              if FClosing then
                Exit;
              if FSelected = AChatId then
                SelectChat('');
              FChatFrames.Remove(AChatId);
            end);
        end);
      Exit;
    end;
end;

{作用：取得指定会话的聊天页面。使用位置：选择会话或后台收到本机系统提示。
 实现方法：首次访问时挂载隐藏页面，保留现有输入与通知 PIN。
 写入时间：2026-12-10 18:16。}
function TP2PMainForm.ChatFrameFor(const AId, ADraftPeer: string): TChatFrame;
begin
  if FChatFrames.TryGetValue(AId, Result) then
    Exit;
  Result := TChatFrame.Create(nil);
  Result.GroupVoiceButton.Action := GroupVoiceAction;
  Result.Name := '';
  FChatFrames.Add(AId, Result);
  Result.ChatId := AId;
  Result.DraftPeer := ADraftPeer;
  Result.OutputPin := Self;
  Result.OnResolveAvatar := ResolveChatAvatar;
  Result.OnResolveSenderName := DescribePeer;
  Result.ConfigureVoice(TWindowsVoiceFactory.Create([veCapture]),
    TWindowsVoiceFactory.Create([veRender]));
  Mount(Result, Content.PageHost);
  Result.HistoryPanel.Color := $00F5F5F5;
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
  if AId <> '' then
    ChatFrameFor(AId, ADraftPeer);
  if FNavigationPage = NAV_MESSAGES then
    ShowMessages(Self);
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
  AChat: TChatInfo;
  AAccountName: string;
begin
  if FClosing or not FChatFrames.TryGetValue(AId, AFrame) or AFrame.Pending then
    Exit;
  AAfter := AFrame.Newest;
  for AChat in FChats do
    if (AChat.Id = AId) and AChat.IsAccount and not AChat.IsGroup then
    begin
      AAccountName := AChat.Title;
      Break;
    end;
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
        AReadVersion := ACore.ConversationVersion;
        ACursor := ABefore;
        repeat
          APage := ACore.ConversationHistory(AId, ACursor, PageSize);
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
            AUpdate.Rows[ARow].SenderId := AItems[ARow].Sender;
            AUpdate.Rows[ARow].SenderName := DescribePeer(AItems[ARow].Sender);
            if AItems[ARow].SenderName <> '' then
              AUpdate.Rows[ARow].SenderName := AItems[ARow].SenderName;
            if AAccountName <> '' then
              if AItems[ARow].Outgoing then
                AUpdate.Rows[ARow].SenderName := '我'
              else
                AUpdate.Rows[ARow].SenderName := AAccountName;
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

{作用：为聊天历史读取单条附件。使用位置：缩略图、原图预览或语音点播。
 实现方法：通讯所有者读库，主线程按原会话和行序号回送。写入时间：2026-12-01 02:45。}
procedure TP2PMainForm.ReadChatAttachment(const AId: string; ASequence: Int64; AKind: TChatPinKind);
begin
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    var
      AAttachment: TBytes;
    begin
      try
        if AKind = cpPlayVoice then
          AAttachment := ACore.Chat.ReadVoice(AId, ASequence)
        else
          AAttachment := ACore.Chat.ReadImage(AId, ASequence);
      except
        on AError: Exception do
          AAttachment := nil;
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
          if AKind = cpPlayVoice then
            AUpdate.VoiceData := AAttachment
          else
            AUpdate.ImageData := AAttachment;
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
  APeer, AId, ADevice: string;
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
    if AChat.IsAccount and not AChat.IsGroup then
      for ADevice in AChat.Members do
        if ADevice = APeer then
        begin
          SelectChat(AChat.Id);
          Exit;
        end;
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
  AWorker: TCommWorker;
begin
  if not CanSubmitUiCommand(True) then
    Exit;
  ATitle := '';
  if not InputQuery('创建群聊', '群聊名称', ATitle) then
    Exit;
  AWorker := FWorker;
  SubmitUiCommand(
    procedure(const ACore: TP2PApplication)
    var
      AId: string;
    begin
      AId := ACore.CreateConversationGroup(ATitle);
      TThread.Queue(AWorker,
        procedure
        begin
          if FClosing then
            Exit;
          ShowMessages(nil);
          SelectChat(AId);
        end);
    end, True);
end;

{作用：选择群操作的联系人。使用位置：聊天操作区。
 实现方法：按成员资格筛选 Peer，显示空提示或打开选择窗。写入时间：2026-12-04 16:00。}
function TP2PMainForm.ChooseGroupPeer(AInvite: Boolean): string;
var
  ADialog: TNetelGroupPeerDialog;
  AChat, ASelectedChat: TChatInfo;
  APeer: TContact;
  AId, ATitle, AEmptyText, ADisplayName: string;
  AOptions, ALabels, ASearchNames, AMembers: TArray<string>;
  AIndex: Integer;
begin
  Result := '';
  ASelectedChat := Default(TChatInfo);
  for AChat in FChats do
    if AChat.Id = FSelected then
    begin
      AMembers := AChat.Members;
      ASelectedChat := AChat;
      Break;
    end;

  if ASelectedChat.IsAccount then
  begin
    if AInvite then
    begin
      ATitle := '选择要邀请的账号';
      AEmptyText := '没有可邀请的账号。请先导入好友的账号资料。';
      for AChat in FChats do
        if AChat.IsAccount and not AChat.IsGroup and (Length(AChat.Members) > 0) and
          (IndexText(AChat.OtherAccountId, AMembers) < 0) then
        begin
          AOptions := AOptions + [AChat.Members[0]];
          ALabels := ALabels + [AChat.Title + ' · ' + AChat.OtherAccountId];
        end;
    end
    else
    begin
      ATitle := '选择要移除的账号';
      AEmptyText := '群里没有可移除的账号。';
      for AIndex := 0 to High(AMembers) do
        if AMembers[AIndex] <> ASelectedChat.Owner then
        begin
          AOptions := AOptions + [AMembers[AIndex]];
          ALabels := ALabels + [ASelectedChat.AccountMemberNames[AIndex] + ' · ' + AMembers[AIndex]];
        end;
    end;
    ASearchNames := ALabels;
  end
  else if AInvite then
  begin
    ATitle := '选择要邀请的联系人';
    AEmptyText := '没有可邀请的联系人。请先添加联系人，或确认联系人是否已在群里。';
    for APeer in FContacts do
      if (APeer.Id <> FLocalProfile.PeerId) and (IndexText(APeer.Id, AMembers) < 0) then
        AOptions := AOptions + [APeer.Id];
  end
  else
  begin
    ATitle := '选择要移除的成员';
    AEmptyText := '群里目前没有可移除的成员。';
    for AId in AMembers do
      if AId <> FLocalProfile.PeerId then
        AOptions := AOptions + [AId];
  end;
  if Length(AOptions) = 0 then
  begin
    MessageDlg(AEmptyText, mtInformation, [mbOK], 0);
    Exit;
  end;

  if not ASelectedChat.IsAccount then
  begin
    SetLength(ALabels, Length(AOptions));
    if AInvite then
      SetLength(ASearchNames, Length(AOptions));
    for AIndex := 0 to High(AOptions) do
    begin
      AId := AOptions[AIndex];
      if AInvite then
        ASearchNames[AIndex] := PeerLabel(AId, True, ADisplayName)
      else
        ADisplayName := DescribePeer(AId);
      ALabels[AIndex] := ADisplayName + ' · ' + AId;
    end;
  end;
  ADialog := TNetelGroupPeerDialog.Create(Self);
  try
    AIndex := ADialog.Choose(ATitle, ALabels, ASearchNames);
    if AIndex >= 0 then
      Result := AOptions[AIndex];
  finally
    ADialog.Free;
  end;
end;

{ Purpose: Invite a peer. Usage: Group owner action.
  Method: Submit captured identifiers. }
procedure TP2PMainForm.Invite(ASender: TObject);
var
  AId, APeer: string;
begin
  AId := FSelected;
  APeer := ChooseGroupPeer(True);
  if APeer = '' then
    Exit;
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
  if not CanSubmitUiCommand(True) then
    Exit;
  AId := FSelected;
  APeer := ChooseGroupPeer(False);
  if APeer <> '' then
    SubmitUiCommand(
      procedure(const ACore: TP2PApplication)
      begin
        ACore.RemoveConversationMember(AId, APeer);
      end, True);
end;

{ Purpose: Dissolve a group. Usage: Group owner confirmation.
  Method: Submit the selected ID after the local dialog. }
procedure TP2PMainForm.Leave(ASender: TObject);
var
  AId, AQuestion: string;
  AChat: TChatInfo;
begin
  if not CanSubmitUiCommand(True) then
    Exit;
  AId := FSelected;
  AQuestion := '离群将解散此群聊。继续吗？';
  for AChat in FChats do
    if (AChat.Id = AId) and AChat.CanLeaveAccountGroup then
      AQuestion := '本账号的所有设备都将退出此群。继续吗？';
  if MessageDlg(AQuestion, mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    SubmitUiCommand(
      procedure(const ACore: TP2PApplication)
      begin
        ACore.LeaveConversationGroup(AId);
      end, True);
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
  AIsImage, AIsVoice: Boolean;
  AAttachment: TBytes;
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
    case ASidebar.Kind of
      spSelectPeer:
        begin
          FSelectedPeer := ASidebar.PeerId;
          RefreshLists;
          ShowContacts(Self);
        end;
      spSelectChat: SelectChat(ASidebar.ChatId);
      spToggleChatPin:
        begin
          AId := ASidebar.ChatId;
          FWorker.Submit(
            procedure(const ACore: TP2PApplication)
            begin
              ACore.Chat.ToggleChatPin(AId);
            end);
        end;
      spDeleteChat: DeleteChat(ASidebar.ChatId);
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
  if ARequest.Kind in [cpThumbnail, cpPreviewImage, cpPlayVoice] then
  begin
    ReadChatAttachment(AId, ARequest.Sequence, ARequest.Kind);
    Exit;
  end;
  if not (ARequest.Kind in [cpSend, cpSendImage, cpSendVoice]) then
    Exit;
  AText := ARequest.Text;
  AIsImage := ARequest.Kind = cpSendImage;
  AIsVoice := ARequest.Kind = cpSendVoice;
  if AIsVoice then
    AAttachment := ARequest.VoiceData
  else
    AAttachment := ARequest.ImageData;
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
          ACount := ACore.Chat.SendImage(AId, ADraftPeer, AAttachment)
        else if AIsVoice then
          ACount := ACore.Chat.SendVoice(AId, ADraftPeer, AAttachment)
        else
          ACount := ACore.SendConversationText(AId, ADraftPeer, AText);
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
          AResult.IsVoice := AIsVoice;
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
  AFound, AWasOpen, AProfileChanged, ARefreshHeader: Boolean;
  ABubbleVariants: TChatBubbleVariants;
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
  ApplyLocalProfile(AView.LocalProfile);
  RefreshTray(AView);
  if Assigned(FIdentityForm) and FIdentityForm.AccountFrame.Showing then
    FIdentityForm.AccountFrame.UpdateDevices(AView);
  if AView.AccountStatus <> FLastDeviceStatus then
  begin
    FLastDeviceStatus := AView.AccountStatus;
    if FLastDeviceStatus <> '' then
      FStatus.Caption := FLastDeviceStatus;
  end;
  if (AView.InviteId <> '') and (AView.InviteId <> FLastInvitation) and (Application.ModalLevel = 0) then
  begin
    FLastInvitation := AView.InviteId;
    ShowAccountInvitation(AView.InviteId, AView.InviteNote);
    Exit;
  end;
  if not FUpdateReady then
  begin
    FUpdateReady := True;
    SignalUpdateReady;
  end;
  TrayPublishAction.Visible := AView.CanPublishUpdate;
  if not Assigned(FUiState) and (FLocalProfile.PeerId <> '') then
    LoadUiState(AView.UiState);
  if Assigned(FSettingsPage) then
  begin
    if AView.LocalProfile.PeerId <> '' then
      FSettingsPage.RefreshProfile;
    FSettingsPage.RefreshWorkingParameters(AView.WorkingParameters, AView.DiscoveryServer);
  end;
  AProfileChanged := FFriendProfileVersion <> AView.ProfileVersion;
  ApplyFriendProfiles(AView);
  ABubbleVariants := NetelSettings.ChatBubbleVariants;
  ARefreshHeader := (FChatBubbleVariants.Incoming <> ABubbleVariants.Incoming) or
    (FChatBubbleVariants.Outgoing <> ABubbleVariants.Outgoing);
  FChatBubbleVariants := ABubbleVariants;
  if (FLocalProfile.Name <> '') and (Caption <> 'Netel - ' + FLocalProfile.Name) then
    Caption := 'Netel - ' + FLocalProfile.Name;
  if FRestoreSelection or (FVersion <> AView.Version) or AProfileChanged then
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
    ARefreshHeader := False;
    AppendNewHistory;
  end
  else if Length(FPeerLinks) <> Length(AView.PeerLinks) then
  begin
    RefreshLists;
    ARefreshHeader := True;
  end
  else
    for AIndex := 0 to High(FPeerLinks) do
      if (FPeerLinks[AIndex].Kind <> AView.PeerLinks[AIndex].Kind) or
        (FPeerLinks[AIndex].Stages <> AView.PeerLinks[AIndex].Stages) or
        (FPeerLinks[AIndex].HolePunched <> AView.PeerLinks[AIndex].HolePunched) or
        (FPeerLinks[AIndex].Security <> AView.PeerLinks[AIndex].Security) or
        (FPeerLinks[AIndex].HandshakeFailure <> AView.PeerLinks[AIndex].HandshakeFailure) or
        (FPeerLinks[AIndex].PeerAuthenticated <> AView.PeerLinks[AIndex].PeerAuthenticated) or
        (FPeerLinks[AIndex].AccountWarning <> AView.PeerLinks[AIndex].AccountWarning) or
        (FPeerLinks[AIndex].IsFriend <> AView.PeerLinks[AIndex].IsFriend) or
        (FPeerLinks[AIndex].ForcePlain <> AView.PeerLinks[AIndex].ForcePlain) then
      begin
        RefreshLists;
        ARefreshHeader := True;
        Break;
      end;
  if ARefreshHeader then
    RefreshHeader;
  if Application.Active and (GetTickCount64 >= FNextAccountRead) and
    FChatFrames.TryGetValue(FSelected, AFrame) and AFrame.Showing and not AFrame.Pending and
    (AFrame.Newest > 0) then
    for AChat in FChats do
      if (AChat.Id = FSelected) and (AChat.UnreadCount > 0) then
      begin
        MarkAccountRead(AChat.Id, AFrame.Newest);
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
  FToolsMenu.ChooseItem(1);
end;


{作用：显示主窗口的文件传输页。使用位置：文件菜单、下载和新邀约。
 实现方法：通过二级菜单切换到文件传输页。写入时间：本次补注 2026-12-18 01:29。}
procedure TP2PMainForm.ShowFileTransfers(ASender: TObject);
begin
  FFilesMenu.ChooseItem(0);
end;

{作用：显示独立文件窗口。使用位置：手动选择在独立窗口查看。
 实现方法：复用非模态窗口而不切走当前页。写入时间：2026-12-04 16:00。}
procedure TP2PMainForm.ShowTransfersWindow(ASender: TObject);
begin
  if not Assigned(FWorker) then
    Exit;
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
  FFilesMenu.ChooseItem(1);
end;

{作用：打开 P2P Blog 窗口。使用位置：主菜单 Blog 动作。
 实现方法：复用主窗体持有的窗口并连接通讯 Worker。写入时间：2026-12-01 16:34。}
procedure TP2PMainForm.ShowBlog(ASender: TObject);
begin
  FBlogMenu.ChooseItem(0);
end;

{作用：提示目标用户确认邀请。使用位置：主界面收到新邀请时。
 实现方法：捕获邀请编号，关闭窗口保留账号页的待处理项。写入时间：2026-12-28 03:02。}
procedure TP2PMainForm.ShowAccountInvitation(const AId, ANote: string);
var
  ADialog: TForm;
  AIndex, AResult: Integer;
  AButton: TButton;
  AAccept: Boolean;
  AInvite: string;
begin
  AInvite := AId;
  ADialog := CreateMessageDialog(ANote + sLineBreak + '保留本机账号及历史，不合并聊天记录。',
    mtConfirmation, [mbYes, mbNo, mbCancel], mbCancel);
  try
    ADialog.Caption := '加入账号';
    for AIndex := 0 to ADialog.ComponentCount - 1 do
      if ADialog.Components[AIndex] is TButton then
      begin
        AButton := TButton(ADialog.Components[AIndex]);
        case AButton.ModalResult of
          mrYes: AButton.Caption := '加入';
          mrNo: AButton.Caption := '拒绝';
          mrCancel: AButton.Caption := '稍后';
        end;
      end;
    AResult := ADialog.ShowModal;
  finally
    ADialog.Free;
  end;
  if not (AResult in [mrYes, mrNo]) or not CanSubmitUiCommand(True) then
    Exit;
  AAccept := AResult = mrYes;
  SubmitUiCommand(
    {作用：提交单次决定。使用位置：邀请提示。
     实现方法：由通讯线程复查邀请。写入时间：2026-12-28 03:02。}
    procedure(const ACore: TP2PApplication)
    begin
      if Assigned(ACore.Accounts) then
        ACore.Accounts.DecideOnline(AInvite, AAccept);
    end, True);
end;

{作用：向本账号其他设备发送文件或打开独立私聊。使用位置：我的设备。
 实现方法：保存选定设备及其授权，投递使用原 Peer 和文件服务。写入时间：2026-12-28 03:02。}
procedure TP2PMainForm.OpenDevice(const ADevice: TDeviceChoice; AFile: Boolean);
var
  ADialog: TOpenDialog;
  APath, APeer, AToken: string;
begin
  if not CanSubmitUiCommand(True) then
    Exit;
  if not ADevice.Online then
  begin
    MessageDlg('目标设备离线或未认证。', mtInformation, [mbOK], 0);
    Exit;
  end;
  APeer := ADevice.Peer;
  AToken := ADevice.Token;
  if not AFile then
  begin
    ShowMessages(nil);
    SelectChat(TDirectChatSession.SharedId(FLocalProfile.PeerId, APeer), APeer);
    Exit;
  end;
  ADialog := TOpenDialog.Create(Self);
  try
    ADialog.Title := '发送文件给 ' + ADevice.LabelText;
    ADialog.Options := ADialog.Options + [ofFileMustExist, ofPathMustExist];
    if not ADialog.Execute(Handle) then
      Exit;
    APath := ADialog.FileName;
  finally
    ADialog.Free;
  end;
  if SubmitUiCommand(
    {作用：创建指定设备任务。使用位置：文件选择完成后。
     实现方法：重查证书及当前连接。写入时间：2026-12-28 03:02。}
    procedure(const ACore: TP2PApplication)
    begin
      ACore.SendDeviceFile(APeer, AToken, APath);
    end, True) then
    ShowFileTransfers(nil);
end;

{作用：选择本账号收件设备。使用位置：发给自己的文件按钮。
 实现方法：持有一份快照，单目标直接选择。写入时间：2026-12-28 03:02。}
procedure TP2PMainForm.ChooseSelfFile;
var
  AChoices: TArray<TDeviceChoice>;
  AChoice: TDeviceChoice;
  ALabels: TArray<string>;
  ADialog: TNetelGroupPeerDialog;
  AIndex: Integer;
begin
  if not CanSubmitUiCommand(True) then
    Exit;
  AChoices := FWorker.Snapshot.AccountDevices;
  if Length(AChoices) = 0 then
    Exit;
  AIndex := 0;
  if Length(AChoices) > 1 then
  begin
    for AChoice in AChoices do
      ALabels := ALabels + [AChoice.LabelText];
    ADialog := TNetelGroupPeerDialog.Create(Self);
    try
      AIndex := ADialog.Choose('选择收件设备', ALabels, ALabels);
    finally
      ADialog.Free;
    end;
  end;
  if AIndex >= 0 then
    OpenDevice(AChoices[AIndex], True);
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
      if AChat.IsAccount then
      begin
        ChooseSelfFile;
        Exit;
      end;
      APeer := ChatPeer(AChat);
      if APeer <> '' then
      begin
        ShowFileTransfers(ASender);
        if Assigned(FTransfersPage) then
          FTransfersPage.SendToPeer(APeer);
      end;
      Exit;
    end;
end;

{作用：给选中好友发送文件。使用位置：好友详情按钮及右键菜单。
 实现方法：先进入文件任务页，在线时复用文件选择器，离线时显示提示。写入时间：2026-12-06 21:43。}
procedure TP2PMainForm.SendContactFile(ASender: TObject);
var
  APeerId: string;
  AOnline: Boolean;
begin
  if not ContactSendFileAction.Enabled then
    Exit;
  APeerId := FSelectedPeer;
  AOnline := FSelectedPeerOnline;
  FFilesMenu.ChooseItem(0);
  if AOnline then
  begin
    FStatus.Caption := '';
    FTransfersPage.SendToPeer(APeerId);
  end
  else
    FStatus.Caption := '好友「' + DescribePeer(APeerId) + '」当前不在线，无法发送文件';
end;

{作用：查看选中好友的 Blog。使用位置：好友详情按钮及右键菜单。
 实现方法：切换远端 Blog 页并请求按 GUID 定位。写入时间：2026-12-06 21:43。}
procedure TP2PMainForm.ViewContactBlog(ASender: TObject);
var
  APeerId: string;
begin
  if not ContactViewBlogAction.Enabled then
    Exit;
  APeerId := FSelectedPeer;
  FBlogMenu.ChooseItem(1);
  TBlogRemoteFrame(FBlogPages[1]).OpenPeer(APeerId);
end;

{作用：查看选中好友的共享文件。使用位置：好友详情按钮及右键菜单。
 实现方法：切换远端共享页并请求按 GUID 浏览目录。写入时间：2026-12-06 21:43。}
procedure TP2PMainForm.ViewContactShares(ASender: TObject);
var
  APeerId: string;
begin
  if not ContactViewSharesAction.Enabled then
    Exit;
  APeerId := FSelectedPeer;
  FFilesMenu.ChooseItem(2);
  FSharedFilesForm.SharedFrame.OpenPeer(APeerId);
end;

{作用：删除选中的好友。使用位置：好友详情按钮及右键菜单。
 实现方法：确认后把目标 GUID 交给通讯所有者，由新快照刷新列表。写入时间：2026-12-06 22:16。}
procedure TP2PMainForm.DeleteContactFriend(ASender: TObject);
var
  APeerId, AOwner, AQuestion: string;
  AAccount: TChatInfo;
begin
  if not ContactDeleteFriendAction.Enabled or not Assigned(FWorker) then
    Exit;
  APeerId := FSelectedPeer;
  AAccount := FSelectedAccount;
  AOwner := FWorker.Snapshot.AccountId;
  if AAccount.Id <> '' then
    AQuestion := '删除账号好友「' + ChatTitle(AAccount) + '」？将停止所有设备的账号私聊和自动介绍，' +
      '保留历史。可从账号好友菜单手动恢复。'
  else
    AQuestion := '确定删除好友「' + DescribePeer(APeerId) + '」吗？';
  if MessageDlg(AQuestion,
    mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes then
    Exit;
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    begin
      if AAccount.Id <> '' then
        ACore.Accounts.ChangeFriend(AOwner, AAccount.OtherAccountId, AAccount.FriendRevision, True, False)
      else
        ACore.RemoveFriend(APeerId);
      FServices.Desktop.RevokeGrant(APeerId, False);
    end);
end;

{作用：刷新文件任务并提示新邀约。使用位置：主窗口快照刷新。
 实现方法：按传输编号去重，有新邀约时切换到主窗口传输页。写入时间：本次补注 2026-12-18 01:29。}
procedure TP2PMainForm.RefreshFileTransfers;
var
  ANow: UInt64;
  ATask: TFileTaskSnapshot;
  AOfferId: string;
  ASeen, AHasNewOffer: Boolean;
begin
  ANow := GetTickCount64;
  if ANow - FLastFileRefresh < 250 then
    Exit;
  FLastFileRefresh := ANow;
  AHasNewOffer := False;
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
        AHasNewOffer := True;
      end;
    end;
  if AHasNewOffer then
    ShowFileTransfers(Self)
  else if Assigned(FTransfersPage) and FTransfersPage.Visible then
    FTransfersPage.Refresh;
  if (FFileForm <> nil) and FFileForm.Visible then
    FFileForm.Refresh;
end;

{作用：提交升级操作。使用位置：托盘。实现方法：由通讯所有者查询或确认后发布。写入时间：2026-12-24 17:49。}
procedure TP2PMainForm.RunUpdate(APublish: Boolean);
begin
  if not CanSubmitUiCommand(True) or FCheckingExit then
    Exit;
  if APublish and (MessageDlg('用本机 Netel 身份签名并向可信好友发布当前版本？',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  FWorker.Submit(
    {作用：提交任务。使用位置：通讯线程。实现方法：按用户选择分派。写入时间：2026-12-24 17:49。}
    procedure(const ACore: TP2PApplication)
    begin
      try
        if APublish then
        begin
          ACore.PublishUpdate;
          UpdateResult(Default(TUpdatePackage), '当前版本已签名，可供可信好友下载');
        end
        else
          ACore.CheckUpdates(UpdateResult);
      except
        on E: Exception do
          UpdateResult(Default(TUpdatePackage), E.Message);
      end;
    end);
  TrayUpdateAction.Enabled := False;
  TrayPublishAction.Enabled := False;
  TrayUpdateAction.Caption := '正在处理更新…';
end;

{作用：交付升级结果。使用位置：通讯回调。实现方法：复制结果并切回界面线程。写入时间：2026-12-24 17:49。}
procedure TP2PMainForm.UpdateResult(const APackage: TUpdatePackage; const AMessage: string);
var
  ACopy: TUpdatePackage;
  AText: string;
begin
  ACopy := APackage;
  AText := AMessage;
  TThread.Queue(FWorker,
    {作用：选择安装时机。使用位置：主线程。实现方法：只处理已验证的包。写入时间：2026-12-24 17:49。}
    procedure
    var
      AChoice: Integer;
    begin
      if FClosing then
        Exit;
      TrayUpdateAction.Enabled := True;
      TrayPublishAction.Enabled := True;
      TrayUpdateAction.Caption := '检查更新';
      if AText <> '' then
      begin
        ShowMessage(AText);
        Exit;
      end;
      AChoice := MessageDlg(Format('Netel %s (Build %d) 已下载并验证。现在重启升级？',
        [ACopy.Version, ACopy.Build]) + sLineBreak + '选择“否”将在退出时安装，选择“取消”保留当前版本。',
        mtConfirmation, [mbYes, mbNo, mbCancel], 0);
      FPendingUpdate := '';
      if AChoice in [mrYes, mrNo] then
        FPendingUpdate := ACopy.Digest;
      if AChoice = mrYes then
        InstallUpdate(True);
    end);
end;

{作用：安装前检查。使用位置：立即或延迟退出。实现方法：复核来源，升级器接管后才关闭。写入时间：2026-12-24 17:49。}
procedure TP2PMainForm.InstallUpdate(ARestart: Boolean);
var
  ADigest: string;
begin
  ADigest := FPendingUpdate;
  FWorker.Submit(
    {作用：检查来源。使用位置：通讯线程。实现方法：核对最近的下载授权。写入时间：2026-12-24 17:49。}
    procedure(const ACore: TP2PApplication)
    var
      AAllowed: Boolean;
    begin
      AAllowed := False;
      try
        AAllowed := ACore.UpdateAuthorized(ADigest);
      except
        on E: Exception do
          OutputDebugString(PChar(E.Message));
      end;
      TThread.Queue(FWorker,
        {作用：交接进程。使用位置：VCL。实现方法：失败时保留当前程序。写入时间：2026-12-24 17:49。}
        procedure
        begin
          FCheckingExit := False;
          FPendingUpdate := '';
          if FClosing then
            Exit;
          if not AAllowed then
          begin
            ShowMessage('升级来源认证已失效，已取消安装。');
            if not ARestart then
              Close;
            Exit;
          end;
          try
            LaunchUpdater(ADigest, ARestart);
          except
            on E: Exception do
            begin
              ShowMessage(E.Message);
              Exit;
            end;
          end;
          FUpdateLaunched := True;
          Close;
        end);
    end);
  FCheckingExit := True;
end;

{作用：延迟升级。使用位置：正常退出。实现方法：授权未返回时暂停关闭。写入时间：2026-12-24 17:49。}
function TP2PMainForm.CloseQuery: Boolean;
begin
  Result := inherited CloseQuery;
  if not Result or FUpdateLaunched then
    Exit;
  if (FPendingUpdate <> '') and not FCheckingExit then
    InstallUpdate(False);
  Result := not FCheckingExit;
end;

end.
