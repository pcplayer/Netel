unit Netel.AccountFrame;

interface

uses
  System.Classes, Vcl.Menus, Vcl.Forms, Vcl.Controls, Vcl.ActnList, Vcl.StdCtrls, Vcl.Dialogs,
  Vcl.ExtCtrls, Daisy.VCL.Button, Daisy.VCL.TextInput, P2P.CommWorker, P2P.Identity,
  Netel.AccountProof, Netel.Accounts;

type
  TDeviceAction = procedure(const ADevice: TDeviceChoice; AFile: Boolean) of object;

  TNetelAccountFrame = class(TFrame)
    DeviceList: TComboBox;
    StatusLabel: TLabel;
    AccessAction: TAction;
    AccessItem: TMenuItem;
    FriendMenu: TPopupMenu;
    FriendButton: TDaisyButton;
    FriendAction, FriendDetailsAction, SyncFriendAction, DeleteFriendAction: TAction;
    BlockFriendAction, UnblockFriendAction, RestoreFriendAction: TAction;
    FriendDetailsItem, SyncFriendItem, DeleteFriendItem, BlockFriendItem: TMenuItem;
    UnblockFriendItem, RestoreFriendItem: TMenuItem;
    MoreMenu: TPopupMenu;
    AcceptInvitationItem, RequestItem, ApproveItem, JoinItem, ConfirmItem, ExportAccountNameItem, ImportAccountNameItem: TMenuItem;
    OnlineJoinAction, OnlineRejectAction, WithdrawAction, DeviceChatAction, DeviceFileAction, MoreAction: TAction;
    OnlineJoinButton, OnlineRejectButton, WithdrawButton, DeviceChatButton, DeviceFileButton, MoreButton: TDaisyButton;
    AccountActions: TActionList;
    RefreshAction, RequestAction, ApproveAction, JoinAction, ConfirmAction: TAction;
    RenameAccountAction, ExportAccountNameAction, ImportAccountNameAction: TAction;
    RefreshButton, RequestButton, ApproveButton, JoinButton, ConfirmButton: TDaisyButton;
    RenameAccountButton, ExportAccountNameButton, ImportAccountNameButton: TDaisyButton;
    ChatAction, AccountShareAction, AccountAddAction, AccountSendAction: TAction;
    RevokeAction: TAction;
    InviteDeviceAction, AcceptInvitationAction: TAction;
    ExportRecoveryAction, RestoreRecoveryAction: TAction;
    ChatButton, AccountShareButton, AccountAddButton, AccountSendButton: TDaisyButton;
    RevokeButton: TDaisyButton;
    InviteDeviceButton, AcceptInvitationButton: TDaisyButton;
    ExportRecoveryButton, RestoreRecoveryButton: TDaisyButton;
    ChatPanel: TPanel;
    AccountList: TComboBox;
    AccountHistory: TMemo;
    AccountInput: TDaisyTextInput;
    ChatTimer: TTimer;
    SummaryMemo: TMemo;
    OpenPairFile: TOpenDialog;
    SavePairFile: TSaveDialog;
    procedure AccessClick(ASender: TObject);
    procedure FriendClick(ASender: TObject);
    procedure DeviceClick(ASender: TObject);
    procedure DeviceChanged(ASender: TObject);
    procedure RefreshClick(ASender: TObject);
    procedure RequestClick(ASender: TObject);
    procedure ApproveClick(ASender: TObject);
    procedure JoinClick(ASender: TObject);
    procedure ConfirmClick(ASender: TObject);
    procedure RenameAccountClick(ASender: TObject);
    procedure ExportAccountNameClick(ASender: TObject);
    procedure ImportAccountNameClick(ASender: TObject);
    procedure ChatClick(ASender: TObject);
    procedure AccountShareClick(ASender: TObject);
    procedure AccountAddClick(ASender: TObject);
    procedure AccountSendClick(ASender: TObject);
    procedure AccountChange(ASender: TObject);
    procedure ChatTick(ASender: TObject);
    procedure RevokeClick(ASender: TObject);
    procedure InviteDeviceClick(ASender: TObject);
    procedure AcceptInvitationClick(ASender: TObject);
    procedure ExportRecoveryClick(ASender: TObject);
    procedure RestoreRecoveryClick(ASender: TObject);
  private type
    TOperation = (aoGroups, aoSaveGroup, aoDeleteGroup, aoRefresh, aoRequest, aoPreview, aoApprove, aoJoin, aoConfirm,
      aoRenameAccount, aoExportAccountName, aoImportAccountName,
      aoChat, aoShareContact, aoAddContact, aoSendText, aoRevoke,
      aoDeleteFriend, aoRestoreFriend, aoBlockFriend, aoUnblockFriend, aoSyncFriend,
      aoChooseInvite, aoInviteDevice, aoPreviewInvitation, aoAcceptInvitation,
      aoExportRecovery, aoRestoreRecovery, aoOnlineJoin, aoOnlineReject);
  private
    FGroupEdit: TAccessGroup;
    FWorker: TCommWorker;
    FBusy, FManaging, FCanRenameAccount: Boolean;
    FAccountName, FHome, FPending, FSent, FAccountId: string;
    FRevision: Int64;
    FDevices: TArray<TDeviceChoice>;
    FOnDevice: TDeviceAction;
    FChatAccount: string;
    FContacts: TArray<TAccountContact>;
    procedure EditAccessGroups(const AGroups: TArray<TAccessGroup>; const AContacts: TArray<TAccountContact>);
    procedure SetBusy(AValue: Boolean);
    procedure Run(AOperation: TOperation; const AData: string = '';
      const AFileName: string = ''; const ATargetAccount: string = ''; AExpected: Int64 = 0);
    procedure Render(const ARoster: TAccountRoster; const ALocal: TPeerPublicIdentity);
    procedure RenderChat(const ALocal: string; const AContacts: TArray<TAccountContact>;
      const AMessages: TArray<TAccountText>);
    procedure ShowInviteDevices(const AContacts: TArray<TAccountContact>);
    function ReadPairFile(out AData: string): Boolean;
    function ChooseOutput(const ADefault: string; out AFileName: string): Boolean;
    procedure SaveResult(const AFileName, AData: string);
    procedure Finish(AOperation: TOperation; const ARoster: TAccountRoster;
      const AData, AOutput, AFileName, AError: string;
      const ALocal, AApplicant: TPeerPublicIdentity; const AInvitation: TAccountInvitation);
  public
    procedure UpdateDevices(const AView: TCommView);
    property OnDevice: TDeviceAction write FOnDevice;
    procedure ShowFor(AWorker: TCommWorker);
  end;

implementation

uses
  System.SysUtils, System.DateUtils, System.IOUtils, System.UITypes, Winapi.Windows, Winapi.Messages,
  P2P.Application, Netel.GroupPeerDialog, Netel.AccessDialog;

{$R *.dfm}

{作用：接入账号页面。使用位置：身份页的账号选项卡。
 实现方法：保存由宿主控制生命周期的通讯 Worker 并读取快照。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.ShowFor(AWorker: TCommWorker);
begin
  if not Assigned(AWorker) then
    Exit;
  FWorker := AWorker;
  UpdateDevices(AWorker.Snapshot);
  if not FBusy then
    Run(aoRefresh);
end;

{作用：更新动作状态。使用位置：提交和返回界面命令时。
 实现方法：同一页面同时只处理一个请求。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.SetBusy(AValue: Boolean);
var
  AContact: TAccountContact;
  AValid, AManage: Boolean;
begin
  FBusy := AValue;
  RefreshAction.Enabled := not AValue;
  RequestAction.Enabled := not AValue;
  ApproveAction.Enabled := not AValue;
  JoinAction.Enabled := not AValue;
  ConfirmAction.Enabled := not AValue;
  RenameAccountAction.Enabled := not AValue and FCanRenameAccount;
  ExportAccountNameAction.Enabled := RenameAccountAction.Enabled;
  ImportAccountNameAction.Enabled := not AValue and not FCanRenameAccount and (FAccountName <> '');
  AccountShareAction.Enabled := not AValue;
  AccountAddAction.Enabled := not AValue;
  AContact := Default(TAccountContact);
  if (AccountList.ItemIndex >= 0) and (AccountList.ItemIndex < Length(FContacts)) then
    AContact := FContacts[AccountList.ItemIndex];
  AValid := not AValue and (FChatAccount <> '') and (FChatAccount = AContact.Id);
  AManage := AValid and FCanRenameAccount and (FChatAccount <> FAccountId) and (AContact.Revision > 0);
  AccessAction.Enabled := not AValue and (FAccountId <> '');
  FriendAction.Enabled := not AValue;
  FriendDetailsAction.Enabled := AValid and (AContact.Details <> '');
  SyncFriendAction.Enabled := not AValue;
  DeleteFriendAction.Enabled := AManage and not AContact.Deleted;
  BlockFriendAction.Enabled := AManage and not AContact.Blocked;
  RestoreFriendAction.Enabled := AManage and AContact.Deleted and not AContact.Blocked;
  UnblockFriendAction.Enabled := AManage and AContact.Blocked;
  AccountSendAction.Enabled := AValid and AContact.Active;
  AccountInput.Enabled := AContact.Active;
  InviteDeviceAction.Enabled := not AValue and FCanRenameAccount and (FSent = '') and (FPending = '');
  DeviceChanged(nil);
  AcceptInvitationAction.Enabled := not AValue and (FAccountName <> '');
  ExportRecoveryAction.Enabled := InviteDeviceAction.Enabled;
  RestoreRecoveryAction.Enabled := not AValue and (FAccountName <> '');
end;

{作用：显示账号及设备资料。使用位置：通讯线程交付快照后。
 实现方法：按实际 PeerID 标记本机，按名单角色展示各设备。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.Render(const ARoster: TAccountRoster; const ALocal: TPeerPublicIdentity);
var
  ADevice: TAccountDevice;
  ARole, AMarker, AName, ALocalPeer: string;
begin
  if ARoster.AccountId = '' then
    Exit;
  FAccountName := ARoster.Name;
  FCanRenameAccount := False;
  ALocalPeer := GUIDToString(ALocal.Id);
  SummaryMemo.Lines.BeginUpdate;
  try
    SummaryMemo.Clear;
    SummaryMemo.Lines.Add('当前账号  ' + ARoster.Name);
    SummaryMemo.Lines.Add('固定本机账号  ' + FHome);
    SummaryMemo.Lines.Add('AccountID  ' + ARoster.AccountId);
    SummaryMemo.Lines.Add('账号公钥指纹  ' + TAccountProof.Fingerprint(ARoster.PublicKey));
    SummaryMemo.Lines.Add('名单版本  ' + IntToStr(ARoster.Revision));
    SummaryMemo.Lines.Add('');
    for ADevice in ARoster.Devices do
    begin
      ARole := '普通设备';
      if ADevice.Role = ACCOUNT_DEVICE_MANAGER then
        ARole := '管理设备';
      AName := ADevice.Name;
      AMarker := '';
      if ADevice.PeerId = ALocalPeer then
      begin
        AMarker := ' · 本机';
        FCanRenameAccount := ADevice.Role = ACCOUNT_DEVICE_MANAGER;
        if ALocal.Name <> '' then
          AName := ALocal.Name;
      end;
      SummaryMemo.Lines.Add(AName + ' · ' + ARole + AMarker);
      SummaryMemo.Lines.Add('  PeerID  ' + ADevice.PeerId);
      SummaryMemo.Lines.Add('  加入时间  ' + DateTimeToStr(UnixToDateTime(ADevice.JoinedAt, False)));
    end;
  finally
    SummaryMemo.Lines.EndUpdate;
  end;
end;

{作用：加载用户选择的资料。使用位置：导入申请、授权或确认。
 实现方法：打开后检查同一文件流的大小并读取有限字节。写入时间：2026-12-26 23:31。}
function TNetelAccountFrame.ReadPairFile(out AData: string): Boolean;
var
  AStream: TFileStream;
  ABytes: TBytes;
begin
  Result := False;
  if FBusy or not Assigned(FWorker) or not FWorker.AcceptingCommands or not OpenPairFile.Execute then
    Exit;
  try
    AStream := TFileStream.Create(OpenPairFile.FileName, fmOpenRead or fmShareDenyWrite);
    try
      if (AStream.Size < 1) or (AStream.Size > ACCOUNT_MAX_FILE_BYTES) then
        raise EInOutError.Create('账号配对文件大小无效');
      SetLength(ABytes, Integer(AStream.Size));
      AStream.ReadBuffer(ABytes[0], Length(ABytes));
      AData := TEncoding.ASCII.GetString(ABytes);
      Result := True;
    finally
      AStream.Free;
    end;
  except
    on AError: Exception do
      MessageDlg(AError.Message, mtError, [mbOK], 0);
  end;
end;

{作用：选择配对资料输出路径。使用位置：生成已确认的文件之前。
 实现方法：交给现有系统保存对话框。写入时间：2026-12-26 23:31。}
function TNetelAccountFrame.ChooseOutput(const ADefault: string; out AFileName: string): Boolean;
begin
  SavePairFile.FileName := ADefault;
  Result := SavePairFile.Execute;
  if Result then
    AFileName := SavePairFile.FileName;
end;

{作用：保存签名配对资料。使用位置：业务持久化成功后。
 实现方法：先写同目录临时文件，再原子发布到确认的路径。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.SaveResult(const AFileName, AData: string);
var
  ATemporary: string;
begin
  ATemporary := AFileName + '.' + TPath.GetRandomFileName;
  try
    TFile.WriteAllBytes(ATemporary, TEncoding.ASCII.GetBytes(AData));
    if not MoveFileEx(PChar(ATemporary), PChar(AFileName), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
  finally
    if TFile.Exists(ATemporary) then
      TFile.Delete(ATemporary);
  end;
end;

{作用：读取群组。使用位置：好友管理菜单。
 实现方法：通过账号命令取得成员快照。写入时间：2026-12-29 20:29。}
procedure TNetelAccountFrame.AccessClick(ASender: TObject);
begin
  Run(aoGroups);
end;

{作用：编辑当前账号的授权组。使用位置：账号命令回调。
 实现方法：对话框只编辑快照，确认后再次核对页面和 Worker。写入时间：2026-12-29 20:29。}
procedure TNetelAccountFrame.EditAccessGroups(const AGroups: TArray<TAccessGroup>;
  const AContacts: TArray<TAccountContact>);
var
  ADialog: TAccessDialog;
  AResult: TModalResult;
  AOwner: string;
begin
  if not Showing or not Assigned(FWorker) or not FWorker.AcceptingCommands then
    Exit;
  AOwner := FAccountId;
  FManaging := True;
  try
    try
      ADialog := TAccessDialog.Create(Self);
      try
        AResult := ADialog.Edit(AGroups, AContacts, AOwner, FCanRenameAccount, FGroupEdit);
      finally
        ADialog.Free;
      end;
      if not (AResult in [mrOk, mrYes]) then
        Exit;
      if not Showing or (FAccountId <> AOwner) or not Assigned(FWorker) or
        not FWorker.AcceptingCommands or FBusy then
        raise EInvalidOpException.Create('账号状态已变化，请重新打开好友群组');
      if AResult = mrYes then
        Run(aoDeleteGroup)
      else
        Run(aoSaveGroup);
    except
      on AError: Exception do
        MessageDlg(AError.Message, mtError, [mbOK], 0);
    end;
  finally
    FManaging := False;
  end;
end;

{作用：提交账号命令。使用位置：账号页 Action。
 实现方法：在通讯所有者执行，结果通过关联 Worker 的队列返回界面。
 写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.Run(AOperation: TOperation; const AData, AFileName, ATargetAccount: string;
  AExpected: Int64);
var
  AWorker: TCommWorker;
  AOwner: string;
  AGroup: TAccessGroup;
begin
  if FBusy or not Assigned(FWorker) or not FWorker.AcceptingCommands then
    Exit;
  AWorker := FWorker;
  AOwner := FAccountId;
  AGroup := FGroupEdit;
  SetBusy(True);
  try
    AWorker.Submit(
      {作用：执行账号业务。使用位置：通讯所有者。
       实现方法：捕获本次动作参数并产生值类型结果。写入时间：2026-12-26 23:31。}
      procedure(const ACore: TP2PApplication)
      var
        ARoster: TAccountRoster;
        AApplicant, ALocal: TPeerPublicIdentity;
        AInvitation: TAccountInvitation;
        AOutput, AErrorText, AHome, AKey: string;
        AIndex: Integer;
        AGroups: TArray<TAccessGroup>;
        AContacts: TArray<TAccountContact>;
        AMessages: TArray<TAccountText>;
      begin
        ARoster := Default(TAccountRoster);
        AApplicant := Default(TPeerPublicIdentity);
        ALocal := Default(TPeerPublicIdentity);
        try
          if ACore.LocalAccountError <> '' then
            raise EInvalidOpException.Create(ACore.LocalAccountError);
          if not Assigned(ACore.Accounts) then
            raise EInvalidOpException.Create('本机账号服务尚未启动');
          case AOperation of
            aoGroups:
              begin
                AGroups := ACore.Accounts.AccessGroups(True);
                AContacts := ACore.Accounts.Contacts(False);
              end;
            aoSaveGroup: ACore.Accounts.SaveAccessGroup(AOwner, AGroup);
            aoDeleteGroup: ACore.Accounts.DeleteAccessGroup(AOwner, AGroup.Id);
            aoRequest: AOutput := ACore.Accounts.CreateRequest(AData, ATargetAccount);
            aoPreview: AApplicant := ACore.Accounts.InspectRequest(AData);
            aoApprove: AOutput := ACore.ApproveAccountDevice(AData);
            aoJoin: AOutput := ACore.Accounts.Join(AData);
            aoConfirm: ACore.Accounts.Confirm(AData);
            aoRenameAccount: ACore.Accounts.RenameAccount(AData);
            aoImportAccountName: ACore.Accounts.ImportAccountName(AData);
            aoShareContact: AOutput := ACore.Accounts.PublicContact;
            aoAddContact: ACore.ImportAccountContact(AData, ATargetAccount);
            aoSendText:
              begin
                if ACore.Accounts.Snapshot.AccountId <> AOwner then
                  raise EInvalidOpException.Create('当前账号已切换，请重新选择聊天对象');
                ACore.Accounts.SendText(ATargetAccount, AData);
              end;
            aoSyncFriend: ACore.Accounts.ConnectionReady;
            aoDeleteFriend, aoRestoreFriend, aoBlockFriend, aoUnblockFriend:
              ACore.Accounts.ChangeFriend(AData, ATargetAccount, AExpected,
                AOperation <> aoRestoreFriend, AOperation = aoBlockFriend);
            aoRevoke:
              begin
                ARoster := ACore.Accounts.Snapshot;
                if (ARoster.AccountId + ':' + IntToStr(ARoster.Revision) <> ATargetAccount) or
                  (ARoster.FindDevice(AData) < 0) or
                  (ARoster.Devices[ARoster.FindDevice(AData)].CertificateId <> AFileName) then
                  raise EInvalidOpException.Create('设备名单已变化，请重新选择');
                ACore.RevokeAccountDevice(AData);
              end;
            aoOnlineJoin: ACore.Accounts.DecideOnline(AData, True);
            aoOnlineReject: ACore.Accounts.DecideOnline(AData, False);
            aoChooseInvite:
              begin
                AContacts := ACore.Accounts.InvitationCandidates;
                for AIndex := 0 to High(AContacts) do
                  if ACore.SessionNode.DesktopProof(AContacts[AIndex].Id, AKey) <> 0 then
                    AContacts[AIndex].Name := AContacts[AIndex].Name + ' · 在线'
                  else
                    AContacts[AIndex].Name := AContacts[AIndex].Name + ' · 离线或未认证';
              end;
            aoInviteDevice: ACore.InviteDevice(AData);
            aoPreviewInvitation: AInvitation := ACore.Accounts.InspectInvitation(AData);
            aoAcceptInvitation: AOutput := ACore.Accounts.AcceptInvitation(AData);
            aoExportRecovery: AOutput := ACore.Accounts.ExportRecovery(ATargetAccount);
            aoRestoreRecovery: AOutput := ACore.Accounts.RestoreRecovery(AData, ATargetAccount).AccountId;
          end;
          ARoster := ACore.Accounts.Snapshot;
          AHome := ACore.Accounts.HomeName + '  ' + ACore.Accounts.HomeId;
          if aoExportAccountName = AOperation then
            AOutput := ARoster.SignedText;
          ACore.LocalIdentity(ALocal);
          if AOperation in [aoChat, aoAddContact, aoSendText, aoSyncFriend,
              aoDeleteFriend, aoBlockFriend, aoRestoreFriend, aoUnblockFriend] then
          begin
            AContacts := ACore.Accounts.Contacts(True);
            for AIndex := 0 to High(AContacts) do
              if AContacts[AIndex].Id = ATargetAccount then
              begin
                AContacts[AIndex].Details := ACore.Accounts.FriendDetails(AContacts[AIndex]);
                Break;
              end;
            if AOperation <> aoAddContact then
              AMessages := ACore.Accounts.ReadTexts(ATargetAccount);
          end;
        except
          on AError: Exception do
            AErrorText := AError.Message;
        end;
        TThread.Queue(AWorker,
          {作用：交付账号命令结果。使用位置：VCL 主线程。
           实现方法：宿主仍持有该页时刷新。写入时间：2026-12-26 23:31。}
          procedure
          begin
            if FWorker = AWorker then
            begin
              FHome := AHome;
              Finish(AOperation, ARoster, AData, AOutput, AFileName, AErrorText, ALocal, AApplicant, AInvitation);
              if (AErrorText = '') and (AOperation = aoGroups) and (AOwner = FAccountId) then
                EditAccessGroups(AGroups, AContacts);
              if (AErrorText = '') and (AOperation = aoChooseInvite) and Showing then
                ShowInviteDevices(AContacts);
              if (AErrorText = '') and (AOperation in [aoChat, aoAddContact, aoSendText, aoSyncFriend,
                aoDeleteFriend, aoBlockFriend, aoRestoreFriend, aoUnblockFriend]) then
              begin
                if (AOperation = aoSendText) and (FChatAccount = ATargetAccount) and
                  (FAccountId = AOwner) and (AccountInput.Text = AData) then
                  AccountInput.Text := '';
                if (AOperation = aoAddContact) or (FChatAccount = ATargetAccount) then
                  RenderChat(ARoster.AccountId, AContacts, AMessages);
              end;
            end;
          end);
      end);
  except
    on AError: Exception do
    begin
      SetBusy(False);
      MessageDlg(AError.Message, mtError, [mbOK], 0);
    end;
  end;
end;

{作用：处理返回结果。使用位置：账号命令完成通知。
 实现方法：刷新设备名单，并按动作保存资料或确认批准。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.Finish(AOperation: TOperation; const ARoster: TAccountRoster;
  const AData, AOutput, AFileName, AError: string; const ALocal, AApplicant: TPeerPublicIdentity;
  const AInvitation: TAccountInvitation);
var
  APath: string;
begin
  if AError <> '' then
  begin
    SetBusy(False);
    MessageDlg(AError, mtError, [mbOK], 0);
    Exit;
  end;
  Render(ARoster, ALocal);
  SetBusy(False);
  if AOperation = aoRestoreRecovery then
  begin
    MessageDlg('已恢复账号 ' + AOutput + '。请关闭旧主控电脑上的 Netel，然后重启本机。', mtInformation, [mbOK], 0);
    Exit;
  end;
  if AOperation = aoPreviewInvitation then
  begin
    if (MessageDlg('向这个账号申请加入？' + sLineBreak + AInvitation.AccountName + sLineBreak +
      'AccountID  ' + AInvitation.AccountId + sLineBreak + '管理 Peer  ' + AInvitation.Manager,
      mtConfirmation, [mbYes, mbNo], 0) = mrYes) and ChooseOutput('加入申请.netelpair', APath) then
      Run(aoAcceptInvitation, AData, APath);
    Exit;
  end;
  if AOperation = aoPreview then
  begin
    if (MessageDlg('批准以下设备加入当前账号？' + sLineBreak + AApplicant.Name + sLineBreak +
      GUIDToString(AApplicant.Id) + sLineBreak + AApplicant.Fingerprint,
      mtConfirmation, [mbYes, mbNo], 0) = mrYes) and ChooseOutput('设备授权.netelpair', APath) then
      Run(aoApprove, AData, APath);
    Exit;
  end;
  if AOutput <> '' then
  begin
    try
      SaveResult(AFileName, AOutput);
      if AOperation = aoExportRecovery then
        MessageDlg('已保存加密恢复包。请分别保存恢复包和口令，换机时关闭旧主控的 Netel。', mtInformation, [mbOK], 0)
      else if AOperation = aoAcceptInvitation then
        MessageDlg('加入申请已保存。请交回管理电脑，由管理者打开「批准申请」。', mtInformation, [mbOK], 0)
      else if AOperation = aoShareContact then
        MessageDlg('已保存账号联系人资料。请把它发给已确认的好友。', mtInformation, [mbOK], 0)
      else if AOperation = aoExportAccountName then
        MessageDlg('已保存签名的账号名称。请通过文件传输交给本账号的其他设备。', mtInformation, [mbOK], 0)
      else
        MessageDlg('配对资料已保存。请通过文件传输交给指定设备。', mtInformation, [mbOK], 0);
    except
      on AWriteError: Exception do
        MessageDlg('保存文件失败。请重试此操作。' + sLineBreak + AWriteError.Message, mtError, [mbOK], 0);
    end;
  end;
end;

{作用：选择另一台电脑并在线邀请。使用位置：账号页的添加设备入口。
 实现方法：先在通讯所有者查询已确认身份的候选。写入时间：2026-12-27 01:23。}
procedure TNetelAccountFrame.InviteDeviceClick(ASender: TObject);
begin
  if FCanRenameAccount then
    Run(aoChooseInvite);
end;

{作用：确认桌面邀请目标。使用位置：异步候选结果返回主线程后。
 实现方法：沿用可按名称与 PeerID 搜索的选择窗。写入时间：2026-12-27 01:31。}
procedure TNetelAccountFrame.ShowInviteDevices(const AContacts: TArray<TAccountContact>);
var
  AContact: TAccountContact;
  ALabels: TArray<string>;
  ADialog: TNetelGroupPeerDialog;
  AIndex: Integer;
begin
  if FBusy or not FCanRenameAccount or not Assigned(FWorker) or not FWorker.AcceptingCommands then
    Exit;
  for AContact in AContacts do
    ALabels := ALabels + [Trim(AContact.Name + '  ·  ' + Copy(AContact.Id, 31, 7))];
  if Length(AContacts) = 0 then
  begin
    MessageDlg('请先确认目标设备的 Peer 公钥。', mtInformation, [mbOK], 0);
    Exit;
  end;
  ADialog := TNetelGroupPeerDialog.Create(Self);
  try
    ADialog.ConfirmAction.Caption := '邀请加入';
    AIndex := ADialog.Choose('邀请设备加入 ' + FAccountName, ALabels, ALabels);
  finally
    ADialog.Free;
  end;
  if AIndex >= 0 then
    Run(aoInviteDevice, AContacts[AIndex].Id);
end;

{作用：载入管理设备发来的定向邀请。使用位置：目标端账号页。
 实现方法：读取文件后先验签并预览，再要求用户明确接受。写入时间：2026-12-27 01:23。}
procedure TNetelAccountFrame.AcceptInvitationClick(ASender: TObject);
var
  AData: string;
begin
  if ReadPairFile(AData) then
    Run(aoPreviewInvitation, AData);
end;

{作用：选择账号恢复包并设置口令。使用位置：主控电脑账号页。
 实现方法：用掩码输入确认口令，只由后台生成加密文件内容。写入时间：2026-12-27 01:43。}
procedure TNetelAccountFrame.ExportRecoveryClick(ASender: TObject);
var
  APasswords: array[0..1] of string;
  APath: string;
begin
  if FBusy or not FCanRenameAccount or not Assigned(FWorker) or not FWorker.AcceptingCommands then
    Exit;
  if not InputQuery('导出账号', [#1'恢复包口令', #1'再输入一次口令'], APasswords) then
    Exit;
  if (Length(APasswords[0]) < 12) or (APasswords[0] <> APasswords[1]) then
  begin
    MessageDlg('请输入两次相同且至少 12 个字符的口令。', mtError, [mbOK], 0);
    Exit;
  end;
  SavePairFile.DefaultExt := 'netelaccount';
  SavePairFile.Filter := 'Netel (*.netelaccount)|*.netelaccount';
  try
    if ChooseOutput('Netel账号恢复.netelaccount', APath) then
      Run(aoExportRecovery, '', APath, APasswords[0]);
  finally
    SavePairFile.DefaultExt := 'netelpair';
    SavePairFile.Filter := 'Netel (*.netelpair)|*.netelpair';
  end;
end;

{作用：导入原主控账号。使用位置：新安装账号页。
 实现方法：读取密文和掩码口令，确认换机后在后台校验并提交。写入时间：2026-12-27 01:43。}
procedure TNetelAccountFrame.RestoreRecoveryClick(ASender: TObject);
var
  AData: string;
  APasswords: array[0..0] of string;
begin
  OpenPairFile.DefaultExt := 'netelaccount';
  OpenPairFile.Filter := 'Netel (*.netelaccount)|*.netelaccount';
  try
    if not ReadPairFile(AData) then
      Exit;
  finally
    OpenPairFile.DefaultExt := 'netelpair';
    OpenPairFile.Filter := 'Netel (*.netelpair)|*.netelpair';
  end;
  if (MessageDlg('导入后本机会在下次启动接替原主控设备。请确认旧主控已退出 Netel。',
    mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes) then
    Exit;
  if InputQuery('导入账号', [#1'恢复包口令'], APasswords) then
    Run(aoRestoreRecovery, AData, '', APasswords[0]);
end;

{作用：刷新设备列表。使用位置：刷新按钮。实现方法：读取快照。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.RefreshClick(ASender: TObject);
begin
  Run(aoRefresh);
end;

{作用：准备加入申请。使用位置：目标设备。实现方法：选择账号及管理 Peer 后提交。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.RequestClick(ASender: TObject);
var
  AValues: array[0..1] of string;
  AName: string;
begin
  if FBusy or not Assigned(FWorker) or not FWorker.AcceptingCommands then
    Exit;
  if InputQuery('申请加入账号', ['管理电脑的 PeerID', '要加入的 AccountID'], AValues) and
    ChooseOutput('加入申请.netelpair', AName) then
    Run(aoRequest, AValues[0], AName, AValues[1]);
end;

{作用：选择加入申请。使用位置：当前管理设备。实现方法：先读取并预览申请。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.ApproveClick(ASender: TObject);
var
  AData: string;
begin
  if ReadPairFile(AData) then
    Run(aoPreview, AData);
end;

{作用：选择授权文件。使用位置：待加入设备。实现方法：验证授权并保存本机确认。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.JoinClick(ASender: TObject);
var
  AData, AName: string;
begin
  if ReadPairFile(AData) and
    (MessageDlg('导入授权将把本机切换到申请中指定的账号。继续？', mtConfirmation, [mbYes, mbNo], 0) = mrYes) and
    ChooseOutput('设备确认.netelpair', AName) then
    Run(aoJoin, AData, AName);
end;

{作用：确认新成员上线资格。使用位置：当前管理设备。实现方法：导入目标签名确认。写入时间：2026-12-26 23:31。}
procedure TNetelAccountFrame.ConfirmClick(ASender: TObject);
var
  AData: string;
begin
  if ReadPairFile(AData) then
    Run(aoConfirm, AData);
end;

{作用：编辑本账号的显示名。使用位置：管理设备的账号页。
 实现方法：用当前账号名初始化输入，确认后提交签名更新。写入时间：2026-12-27 00:27。}
procedure TNetelAccountFrame.RenameAccountClick(ASender: TObject);
var
  AName: string;
begin
  if FBusy or not Assigned(FWorker) or not FWorker.AcceptingCommands or not FCanRenameAccount then
    Exit;
  AName := FAccountName;
  if InputQuery('修改账号名', '账号名称', AName) then
    Run(aoRenameAccount, AName);
end;

{作用：导出供其他设备读取的账号名。使用位置：管理设备的账号页。
 实现方法：保存已经签名并提交的公开名单。写入时间：2026-12-27 00:27。}
procedure TNetelAccountFrame.ExportAccountNameClick(ASender: TObject);
var
  AFileName: string;
begin
  if FBusy or not Assigned(FWorker) or not FWorker.AcceptingCommands or not FCanRenameAccount then
    Exit;
  if ChooseOutput('账号名称.netelpair', AFileName) then
    Run(aoExportAccountName, '', AFileName);
end;

{作用：导入本账号的新名称。使用位置：普通设备的账号页。
 实现方法：读取签名文件并交给通讯所有者验证。写入时间：2026-12-27 00:27。}
procedure TNetelAccountFrame.ImportAccountNameClick(ASender: TObject);
var
  AData: string;
begin
  if not FCanRenameAccount and ReadPairFile(AData) then
    Run(aoImportAccountName, AData);
end;

{作用：切换账号聊天页。使用位置：账号界面。
 实现方法：打开会话选择并开始刷新可见历史。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.ChatClick(ASender: TObject);
begin
  ChatPanel.Visible := not ChatPanel.Visible;
  SummaryMemo.Visible := not ChatPanel.Visible;
  ChatTimer.Enabled := ChatPanel.Visible;
  if ChatPanel.Visible then
    ChatTick(Self);
end;

{作用：管理账号好友。使用位置：账号好友工具栏。
 实现方法：弹出菜单期间冻结选择，确认后按原账号和原关系版本提交。写入时间：2026-12-29 01:12。}
procedure TNetelAccountFrame.FriendClick(ASender: TObject);
var
  APoint: TPoint;
  AContact: TAccountContact;
  AOwner, AQuestion: string;
  AOperation: TOperation;
begin
  if FBusy then
    Exit;
  if ASender = FriendAction then
  begin
    FManaging := True;
    try
      APoint := FriendButton.ClientToScreen(Point(0, FriendButton.Height));
      FriendMenu.Popup(APoint.X, APoint.Y);
    finally
      FManaging := False;
    end;
    Exit;
  end;
  if ASender = SyncFriendAction then
  begin
    Run(aoSyncFriend, '', '', FChatAccount);
    Exit;
  end;
  if (AccountList.ItemIndex < 0) or (AccountList.ItemIndex >= Length(FContacts)) then
    Exit;
  AContact := FContacts[AccountList.ItemIndex];
  AOwner := FAccountId;
  if ASender = FriendDetailsAction then
  begin
    MessageDlg(AContact.Name + ' · ' + AContact.Status + sLineBreak + AContact.Id +
      sLineBreak + AContact.Details, mtInformation, [mbOK], 0);
    Exit;
  end;
  if ASender = BlockFriendAction then
  begin
    AOperation := aoBlockFriend;
    AQuestion := '屏蔽此账号及其所有设备？将停止私聊和设备介绍，保留历史记录。';
  end
  else if ASender = UnblockFriendAction then
  begin
    AOperation := aoUnblockFriend;
    AQuestion := '解除屏蔽？好友仍处于已删除状态，需另行恢复。';
  end
  else if ASender = RestoreFriendAction then
  begin
    AOperation := aoRestoreFriend;
    AQuestion := '恢复此好友？双方均同意后将重新同步授权设备并允许私聊。';
  end
  else if ASender = DeleteFriendAction then
  begin
    AOperation := aoDeleteFriend;
    AQuestion := '删除此账号好友？本人设备同步后将停止私聊和介绍。保留历史，只有手动恢复才能重新联系。';
  end
  else
    Exit;
  if MessageDlg(AContact.Name + '  ' + AContact.Id + sLineBreak + AQuestion,
    mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    Run(AOperation, AOwner, '', AContact.Id, AContact.Revision);
end;

{作用：分享本账号公开名单。使用位置：账号聊天工具栏。
 实现方法：用现有文件交接发送名单和公钥。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.AccountShareClick(ASender: TObject);
var
  APath: string;
begin
  if not FBusy and Assigned(FWorker) and FWorker.AcceptingCommands and
    ChooseOutput('账号联系人.netelpair', APath) then
    Run(aoShareContact, '', APath);
end;

{作用：确认好友账号。使用位置：账号聊天工具栏。
 实现方法：选择签名名单并键入已经确认的好友 PeerID。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.AccountAddClick(ASender: TObject);
var
  AData, AAnchor: string;
begin
  AAnchor := '';
  if ReadPairFile(AData) and InputQuery('导入好友账号', '已确认好友的 PeerID', AAnchor) then
    Run(aoAddContact, AData, '', AAnchor);
end;

{作用：提交当前账号和文字。使用位置：账号聊天发送。
 实现方法：保存本机消息，持久化后才清除输入。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.AccountSendClick(ASender: TObject);
begin
  if AccountSendAction.Enabled then
    Run(aoSendText, AccountInput.Text, '', FChatAccount);
end;

{作用：切换会话。使用位置：账号列表。
 实现方法：取选中账号标识，清除原历史显示。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.AccountChange(ASender: TObject);
var
  AIndex: Integer;
begin
  if AccountList.ItemIndex < 0 then
    Exit;
  if (FChatAccount <> FContacts[AccountList.ItemIndex].Id) and (AccountInput.Text <> '') then
  begin
    if MessageDlg('切换账号将丢弃未发送的文字，继续吗？', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      AccountList.ItemIndex := -1;
      for AIndex := 0 to High(FContacts) do
        if FContacts[AIndex].Id = FChatAccount then
          AccountList.ItemIndex := AIndex;
      Exit;
    end;
    AccountInput.Text := '';
  end;
  FChatAccount := FContacts[AccountList.ItemIndex].Id;
  SetBusy(FBusy);
  AccountHistory.Clear;
  ChatTick(Self);
end;

{作用：刷新当前会话。使用位置：页内定时器。
 实现方法：在页面可见时提交同一个账号快照命令。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.ChatTick(ASender: TObject);
begin
  if Showing and ChatPanel.Visible and not FManaging and not AccountList.DroppedDown then
    Run(aoChat, '', '', FChatAccount);
end;

{作用：刷新设备与邀请。使用位置：主窗体交付通讯快照。
 实现方法：按标识保持选择，名单变更后再读账号详情。写入时间：2026-12-28 03:01。}
procedure TNetelAccountFrame.UpdateDevices(const AView: TCommView);
var
  ASelected, AText: string;
  AIndex: Integer;
  AChanged, AReload: Boolean;
begin
  FPending := AView.InviteId;
  FSent := AView.SentInvite;
  AText := AView.AccountStatus;
  if FPending <> '' then
    AText := AView.InviteNote;
  StatusLabel.Caption := AText;
  StatusLabel.Hint := AText;
  AReload := (FAccountId <> AView.AccountId) or (FRevision <> AView.AccountRevision);
  if (FAccountId <> '') and (FAccountId <> AView.AccountId) then
  begin
    AccountInput.Text := '';
    AccountHistory.Clear;
    FChatAccount := '';
  end;
  AChanged := AReload or (Length(FDevices) <> Length(AView.AccountDevices));
  if not AChanged then
    for AIndex := 0 to High(FDevices) do
      if (FDevices[AIndex].LabelText <> AView.AccountDevices[AIndex].LabelText) or
        (FDevices[AIndex].Token <> AView.AccountDevices[AIndex].Token) then
        AChanged := True;
  if AChanged and not DeviceList.DroppedDown then
  begin
    if (DeviceList.ItemIndex >= 0) and (DeviceList.ItemIndex < Length(FDevices)) then
      ASelected := FDevices[DeviceList.ItemIndex].Peer;
    FDevices := AView.AccountDevices;
    DeviceList.Items.BeginUpdate;
    try
      DeviceList.Clear;
      for AIndex := 0 to High(FDevices) do
      begin
        DeviceList.Items.Add(FDevices[AIndex].LabelText);
        if ASelected = FDevices[AIndex].Peer then
          DeviceList.ItemIndex := AIndex;
      end;
      if Length(FDevices) = 0 then
        DeviceList.Items.Add('暂无其他设备');
      if (DeviceList.ItemIndex < 0) and (ASelected = '') then
        DeviceList.ItemIndex := 0;
    finally
      DeviceList.Items.EndUpdate;
    end;
  end;
  if AReload and not FBusy and not DeviceList.DroppedDown then
  begin
    FAccountId := AView.AccountId;
    FRevision := AView.AccountRevision;
    if Showing then
      Run(aoRefresh);
  end;
  SetBusy(FBusy);
end;

{作用：更新设备按钮。使用位置：设备选择或快照刷新。
 实现方法：按角色和连接状态分别启用。写入时间：2026-12-28 03:01。}
procedure TNetelAccountFrame.DeviceChanged(ASender: TObject);
var
  AIndex: Integer;
  AValid: Boolean;
begin
  AIndex := DeviceList.ItemIndex;
  AValid := not FBusy and (AIndex >= 0) and (AIndex < Length(FDevices));
  DeviceChatAction.Enabled := AValid and FDevices[AIndex].Online;
  DeviceFileAction.Enabled := DeviceChatAction.Enabled;
  RevokeAction.Enabled := AValid and FCanRenameAccount and FDevices[AIndex].Member;
  OnlineJoinAction.Enabled := not FBusy and (FPending <> '');
  OnlineRejectAction.Enabled := OnlineJoinAction.Enabled;
  WithdrawAction.Enabled := not FBusy and (FSent <> '');
end;

{作用：提交一次设备操作。使用位置：账号页按钮。
 实现方法：捕获目标或邀请编号，文件与私聊交给宿主。写入时间：2026-12-28 03:01。}
procedure TNetelAccountFrame.DeviceClick(ASender: TObject);
var
  APoint: TPoint;
  ADevice: TDeviceChoice;
begin
  if FBusy then
    Exit;
  if ASender = MoreAction then
  begin
    APoint := MoreButton.ClientToScreen(Point(0, MoreButton.Height));
    MoreMenu.Popup(APoint.X, APoint.Y);
  end
  else if ASender = OnlineJoinAction then
    Run(aoOnlineJoin, FPending)
  else if ASender = OnlineRejectAction then
    Run(aoOnlineReject, FPending)
  else if ASender = WithdrawAction then
    Run(aoOnlineReject, FSent)
  else if Assigned(FOnDevice) and DeviceChatAction.Enabled then
  begin
    ADevice := FDevices[DeviceList.ItemIndex];
    FOnDevice(ADevice, ASender = DeviceFileAction);
  end;
end;

{作用：撤销选定设备。使用位置：主控账号页。
 实现方法：确认前捕获名单版本、设备和证书，通讯线程再次核验。写入时间：2026-12-27 01:00。}
procedure TNetelAccountFrame.RevokeClick(ASender: TObject);
var
  ADevice: TDeviceChoice;
  AVersion: string;
begin
  if not RevokeAction.Enabled then
    Exit;
  ADevice := FDevices[DeviceList.ItemIndex];
  AVersion := FAccountId + ':' + IntToStr(FRevision);
  if MessageDlg('将 ' + ADevice.LabelText + ' 从 ' + FAccountName + ' 移除？' + sLineBreak +
    '设备将恢复本机账号，已保存的内容会保留。', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    Run(aoRevoke, ADevice.Peer, ADevice.Certificate, AVersion);
end;

{作用：显示账号和消息历史。使用位置：通讯线程交付账号聊天结果。
 实现方法：按账号标识保持选择，保留编辑中的文字。写入时间：2026-12-27 00:53。}
procedure TNetelAccountFrame.RenderChat(const ALocal: string; const AContacts: TArray<TAccountContact>;
  const AMessages: TArray<TAccountText>);
var
  AIndex, ASelected: Integer;
  AText, ASender: string;
  AMessage: TAccountText;
begin
  if FManaging or AccountList.DroppedDown or (ALocal <> FAccountId) then
    Exit;
  FContacts := AContacts;
  AccountList.Perform(CB_SETDROPPEDWIDTH, ChatPanel.Width, 0);
  ASelected := -1;
  AccountList.Items.BeginUpdate;
  try
    AccountList.Clear;
    for AIndex := 0 to High(FContacts) do
    begin
      AccountList.Items.Add(FContacts[AIndex].Name + ' · ' + FContacts[AIndex].Status +
        '  ' + Copy(FContacts[AIndex].Id, 31, 7));
      if FContacts[AIndex].Id = FChatAccount then
        ASelected := AIndex;
    end;
    if (ASelected < 0) and (Length(FContacts) > 0) then
    begin
      for AIndex := 0 to High(FContacts) do
        if FContacts[AIndex].Id = ALocal then
          ASelected := AIndex;
      if ASelected >= 0 then
      begin
        FChatAccount := FContacts[ASelected].Id;
        AccountInput.Text := '';
      end;
    end;
    AccountList.ItemIndex := ASelected;
  finally
    AccountList.Items.EndUpdate;
  end;
  AText := '';
  for AIndex := High(AMessages) downto 0 do
  begin
    AMessage := AMessages[AIndex];
    ASender := '我';
    if (AMessage.Sender <> ALocal) and (ASelected >= 0) then
      ASender := FContacts[ASelected].Name;
    AText := AText + ASender + '  ' + DateTimeToStr(UnixToDateTime(AMessage.SentAt, False)) +
      sLineBreak + AMessage.Body + sLineBreak + sLineBreak;
  end;
  if AccountHistory.Text <> AText then
  begin
    AccountHistory.Text := AText;
    AccountHistory.SelStart := Length(AText);
    AccountHistory.Perform(EM_SCROLLCARET, 0, 0);
  end;
  SetBusy(FBusy);
end;

initialization
  System.Classes.RegisterClass(TNetelAccountFrame);

end.
