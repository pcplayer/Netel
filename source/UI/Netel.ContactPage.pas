unit Netel.ContactPage;

interface

uses
  System.Classes, System.Types, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ActnList,
  Daisy.VCL.Button, Daisy.VCL.TextArea, Daisy.VCL.TextInput, Daisy.VCL.PageControl,
  Netel.PeerSpeedFrame;

type
  TContactFriendState = (cfsUnconfirmed, cfsPending, cfsConfirmed);

  TSavePeerRemarkEvent = procedure(const APeerId, ARemark: string) of object;
  TSendPeerEchoEvent = procedure(const APeerId, AText: string; const ARequestId: TGUID;
    ADeadline: UInt64) of object;

  TNetelContactPageControl = class(TDaisyPageControl)
  protected
    function GetClientRect: TRect; override;
  end;

  TNetelContactPage = class(TFrame)
    EmptyLabel, NameLabel, Details, StatusLabel: TLabel;
    ProfilePanel: TScrollBox;
    AvatarImage: TImage;
    SloganText: TDaisyTextArea;
    NetworkTests: TNetelContactPageControl;
    EchoTab, SpeedTab: TDaisyTabSheet;
    EchoResult: TDaisyTextArea;
    RemarkText: TDaisyTextInput;
    EchoText: TDaisyTextInput;
    EchoButton: TDaisyButton;
    EchoTimer: TTimer;
    SpeedFrame: TNetelPeerSpeedFrame;
    CopyPeerIdButton, SaveRemarkButton, SecurityDebugButton: TDaisyButton;
    ImportKeyButton: TDaisyButton;
    ProfileActions: TActionList;
    ImportKeyAction, CopyPeerIdAction, SaveRemarkAction: TAction;
    EchoAction: TAction;
    MessageButton, VoiceButton, SendFileButton, ViewBlogButton: TDaisyButton;
    ViewSharesButton, ShareScreenButton, DeleteFriendButton, FriendButton: TDaisyButton;
    procedure CopyPeerIdActionExecute(ASender: TObject);
    procedure SaveRemarkActionExecute(ASender: TObject);
    procedure SaveRemarkActionUpdate(ASender: TObject);
    procedure EchoActionExecute(ASender: TObject);
    procedure EchoActionUpdate(ASender: TObject);
    procedure EchoTimerTimer(ASender: TObject);
  private
    FAvatar: string;
    FPeerId: string;
    FSavedRemark: string;
    FOnSaveRemark: TSavePeerRemarkEvent;
    FOnSendEcho: TSendPeerEchoEvent;
    FEchoRequestId: TGUID;
    FEchoDeadline: UInt64;
  public
    property OnSaveRemark: TSavePeerRemarkEvent read FOnSaveRemark write FOnSaveRemark;
    property OnSendEcho: TSendPeerEchoEvent read FOnSendEcho write FOnSendEcho;
    procedure CompleteEcho(const APeerId: string; const ARequestId: TGUID;
      const AReply, AError: string);
    procedure BindFriendActions(AMessage, AVoice, ASendFile,
      AViewBlog, AViewShares, AShareScreen, ADeleteFriend: TBasicAction);
    procedure ShowProfile(const APeerId, AName, ASlogan, ARemark, AAvatar, AStatus: string;
      AFriendState: TContactFriendState; AHasProfile: Boolean);
  end;

implementation

uses
  System.SysUtils, Winapi.Windows, Vcl.Clipbrd, Netel.Avatar, P2P.Protocol;

{$R *.dfm}

{作用：为尚未挂载的资料 Frame 提供页签布局尺寸。使用位置：DaisyUI 页签加载和调整布局。
 实现方法：窗口建立前采用已有控件尺寸，建立后使用实际客户区。写入时间：2026-12-19 17:24。}
function TNetelContactPageControl.GetClientRect: TRect;
begin
  if HandleAllocated then
    Result := inherited GetClientRect
  else
    Result := Rect(0, 0, Width, Height);
end;

{作用：展示选中好友的资料。使用位置：主窗体切换联系人或收到新快照。
 实现方法：只在头像内容变化时解码，空选择时隐藏详情。写入时间：2026-12-04。}
procedure TNetelContactPage.ShowProfile(
  const APeerId, AName, ASlogan, ARemark, AAvatar, AStatus: string;
  AFriendState: TContactFriendState; AHasProfile: Boolean);
begin
  EmptyLabel.Visible := APeerId = '';
  ProfilePanel.Visible := APeerId <> '';
  CopyPeerIdAction.Enabled := APeerId <> '';
  if (FPeerId <> APeerId) or (AFriendState <> cfsConfirmed) then
  begin
    EchoTimer.Enabled := False;
    FEchoRequestId := TGUID.Empty;
    EchoText.Text := '';
    EchoResult.Text := '';
  end;
  NetworkTests.Visible := (APeerId <> '') and (AFriendState = cfsConfirmed);
  if (FPeerId <> APeerId) or (FSavedRemark <> ARemark) then
  begin
    FPeerId := APeerId;
    FSavedRemark := ARemark;
    RemarkText.Text := ARemark;
  end;
  RemarkText.ReadOnly := AFriendState <> cfsConfirmed;
  SaveRemarkActionUpdate(SaveRemarkAction);
  if APeerId = '' then
    Exit;
  if (AvatarImage.Picture.Graphic = nil) or (FAvatar <> AAvatar) then
  begin
    DisplayAvatar(AvatarImage, AAvatar);
    FAvatar := AAvatar;
  end;
  NameLabel.Caption := AName;
  FriendButton.Visible := AFriendState <> cfsConfirmed;
  if AFriendState = cfsPending then
    FriendButton.Caption := '查看好友申请'
  else
    FriendButton.Caption := '添加好友';
  case AFriendState of
    cfsUnconfirmed: SloganText.Placeholder := '成为好友后自动同步资料';
    cfsPending: SloganText.Placeholder := '好友申请通过后自动同步资料';
    cfsConfirmed:
      if AHasProfile then
        SloganText.Placeholder := '暂无个性签名'
      else
        SloganText.Placeholder := '尚未收到好友资料';
  end;
  SloganText.Text := ASlogan;
  Details.Caption := 'Peer GUID  ' + APeerId;
  StatusLabel.Caption := AStatus;
end;

{作用：发起当前好友的 Echo。使用位置：好友资料按钮 Action。
 实现方法：保留本次请求编号，通知 Worker 并启动超时计时。写入时间：2026-12-14 04:42。}
procedure TNetelContactPage.EchoActionExecute(ASender: TObject);
begin
  EchoActionUpdate(EchoAction);
  if not EchoAction.Enabled or (CreateGUID(FEchoRequestId) <> 0) then
    Exit;
  FEchoDeadline := GetTickCount64 + ECHO_TIMEOUT_MS;
  EchoResult.Text := '等待对方回复…';
  EchoTimer.Interval := ECHO_TIMEOUT_MS;
  EchoTimer.Enabled := True;
  FOnSendEcho(FPeerId, EchoText.Text, FEchoRequestId, FEchoDeadline);
end;

{作用：控制 Echo 按钮的可用状态。使用位置：Action 更新。
 实现方法：依据好友关系和文本输入，等待期间只保留本次请求。写入时间：2026-12-14 04:42。}
procedure TNetelContactPage.EchoActionUpdate(ASender: TObject);
begin
  EchoAction.Enabled := NetworkTests.Visible and (NetworkTests.ActivePage = EchoTab) and
    (FPeerId <> '') and Assigned(FOnSendEcho) and
    not EchoTimer.Enabled and (Trim(EchoText.Text) <> '');
end;

{作用：显示本轮 Echo 的超时结果。使用位置：五秒等待结束。
 实现方法：清除活动编号，允许再次测试。写入时间：2026-12-14 04:42。}
procedure TNetelContactPage.EchoTimerTimer(ASender: TObject);
begin
  EchoTimer.Enabled := False;
  FEchoRequestId := TGUID.Empty;
  EchoResult.Text := '未收到回复，在线状态未确认。';
end;

{作用：显示异步 Echo 结果。使用位置：主窗体收到通讯线程反馈。
 实现方法：只接受当前好友和请求编号，忽略过期和切换前的结果。写入时间：2026-12-14 04:42。}
procedure TNetelContactPage.CompleteEcho(const APeerId: string; const ARequestId: TGUID;
  const AReply, AError: string);
begin
  if not EchoTimer.Enabled or (FPeerId <> APeerId) or
    not IsEqualGUID(FEchoRequestId, ARequestId) then
    Exit;
  if GetTickCount64 >= FEchoDeadline then
  begin
    EchoTimerTimer(EchoTimer);
    Exit;
  end;
  EchoTimer.Enabled := False;
  FEchoRequestId := TGUID.Empty;
  if AError <> '' then
    EchoResult.Text := AError
  else
    EchoResult.Text := '收到对方回复' + sLineBreak + AReply;
end;

{作用：绑定好友动作。使用位置：主窗体初始化。
 实现方法：把主窗体 Action 绑定到本 Frame 的详情按钮。写入时间：2026-12-06 21:43。}
procedure TNetelContactPage.BindFriendActions(AMessage, AVoice, ASendFile,
  AViewBlog, AViewShares, AShareScreen, ADeleteFriend: TBasicAction);
begin
  MessageButton.Action := AMessage;
  VoiceButton.Action := AVoice;
  SendFileButton.Action := ASendFile;
  ViewBlogButton.Action := AViewBlog;
  ViewSharesButton.Action := AViewShares;
  ShareScreenButton.Action := AShareScreen;
  DeleteFriendButton.Action := ADeleteFriend;
end;

{作用：复制当前联系人的 GUID。使用位置：资料页复制动作。
 实现方法：把当前 GUID 原样写入系统剪贴板。写入时间：2026-12-07 11:24。}
procedure TNetelContactPage.CopyPeerIdActionExecute(ASender: TObject);
begin
  if FPeerId <> '' then
    Clipboard.AsText := FPeerId;
end;

{作用：提交本机备注。使用位置：资料页保存备注动作。
 实现方法：把当前联系人 GUID 和单行输入交给主窗体。写入时间：2026-12-07 11:24。}
procedure TNetelContactPage.SaveRemarkActionExecute(ASender: TObject);
begin
  if SaveRemarkAction.Enabled and Assigned(FOnSaveRemark) then
    FOnSaveRemark(FPeerId, RemarkText.Text);
end;

{作用：更新保存按钮状态。使用位置：资料刷新和 Action 更新。
 实现方法：选中已确认好友且输入与已保存备注不同时允许保存。写入时间：2026-12-07 11:24。}
procedure TNetelContactPage.SaveRemarkActionUpdate(ASender: TObject);
begin
  SaveRemarkAction.Enabled := (FPeerId <> '') and not RemarkText.ReadOnly and
    Assigned(FOnSaveRemark) and (Trim(RemarkText.Text) <> FSavedRemark);
end;

initialization
  System.Classes.RegisterClasses([TNetelContactPageControl, TDaisyTabSheet, TNetelContactPage]);

end.
