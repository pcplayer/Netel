unit P2P.SharedFilesFrame;

interface

uses
  Daisy.Tables, Daisy.VCL.Select, Daisy.VCL.Table,
  Daisy.VCL.TextInput,
  System.Classes, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls,
  Vcl.ActnList, Vcl.Dialogs, Daisy.VCL.Button, P2P.Comm.Intf, P2P.CommData, P2P.Application,
  P2P.SharedFiles.Intf, P2P.FirebirdStore, P2P.Connection.Intf;

type
  TSharePinKind = (shRead, shSave, shDelete, shRemote);
  TSharePinData = class(TCommData)
  public
    Kind: TSharePinKind;
    Share: TLocalShare;
    Query: TShareQuery;
    BrowseGeneration: UInt64;
    Shares: TLocalShares;
    Known: TArray<TStoredPeer>;
    Contacts: TArray<TContact>;
    Entries: TSharedEntries;
    ErrorText: string;
  end;

  TSharedFilesFrame = class(TFrame, ICommReceiver)
    Pages: TPageControl;
    ManagePage, BrowsePage: TTabSheet;
    LocalList, RemoteList, Peers: TDaisyTable;
    FolderName, FolderPath: TDaisyTextInput;
    RemotePeer, ShareScope: TDaisySelect;
    LocalStatus, RemoteStatus: TLabel;
    NameLabel, PathLabel, ScopeLabel, AclLabel, PeerLabel: TLabel;
    NewButton, ChooseButton, SaveButton, DeleteButton, RefreshButton: TDaisyButton;
    BrowseButton, OpenButton, BackButton, PreviousButton, NextButton, DownloadButton: TDaisyButton;
    RefreshPeersButton, SelectFriendsButton: TDaisyButton;
    SelectFriendsAction: TAction;
    Commands: TActionList;
    NewShareAction, ChooseFolderAction, SaveShareAction, DeleteShareAction: TAction;
    RefreshAction, BrowseAction, OpenShareAction, BackAction: TAction;
    PreviousAction, NextAction, DownloadAction: TAction;
    SaveDialog: TSaveDialog;
    procedure NewShare(ASender: TObject);
    procedure ChooseFolder(ASender: TObject);
    procedure SaveShare(ASender: TObject);
    procedure DeleteShare(ASender: TObject);
    procedure RefreshLocal(ASender: TObject);
    procedure PickShare(ASender: TObject; ARow: Integer);
    procedure ChangePeer(ASender: TObject);
    procedure SelectFriends(ASender: TObject);
    procedure ChangeScope(ASender: TObject);
    procedure SelectEntry(ASender: TObject; ARow: Integer);
    procedure BrowsePeer(ASender: TObject);
    procedure OpenShare(ASender: TObject);
    procedure BackToShares(ASender: TObject);
    procedure PreviousPage(ASender: TObject);
    procedure NextPage(ASender: TObject);
    procedure Download(ASender: TObject);
  private
    FShares: TLocalShares;
    FKnown: TArray<TStoredPeer>;
    FOnlineIds: TArray<string>;
    FEntries: TSharedEntries;
    FShareId, FShareName, FBrowsedPeer, FRequestedPeer: string;
    FOffset: Integer;
    FBrowseGeneration: UInt64;
    FRemoteBusy, FLocalBusy: Boolean;
    procedure Receive(const AData: ICommData);
    procedure Publish(AKind: TSharePinKind; const AShare: TLocalShare;
      const AQuery: TShareQuery);
    procedure LoadLocal(const AUpdate: TSharePinData);
    procedure LoadRemote(const AUpdate: TSharePinData);
    procedure SelectShare;
    function ActiveRow(ATable: TDaisyTable): Integer;
    procedure SetActiveRow(ATable: TDaisyTable; ARow: Integer);
    procedure RefreshCommandState;
    procedure ListRemote(const AShareId, AShareName: string; AOffset: Integer);
  protected
    procedure Loaded; override;
  public
    OutputPin: ICommReceiver;
    procedure ResetRemoteBrowse;
    procedure OpenPeer(const APeerId: string);
  end;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.FileCtrl, P2P.SharedFilePath;

{$R *.dfm}

const
  ACL_PEER_ID_COLUMN = 2;
  ScopeNames: array[TShareScope] of string =
    ('旧授权', '公开', '好友', '指定的好友', '未知');

{作用：初始化空共享表。使用位置：Frame 载入完成。
 实现方法：清除 DaisyTable 的示例行。写入时间：2026-12-05 17:10。}
procedure TSharedFilesFrame.Loaded;
begin
  inherited;
  LocalList.Rows.Clear;
  RemoteList.Rows.Clear;
  Peers.Rows.Clear;
end;

{作用：查找表格当前行。使用位置：共享配置和浏览操作。
 实现方法：返回第一个激活行的索引。写入时间：2026-12-05 17:10。}
function TSharedFilesFrame.ActiveRow(ATable: TDaisyTable): Integer;
var
  AIndex: Integer;
begin
  for AIndex := 0 to ATable.Rows.Count - 1 do
    if ATable.Rows[AIndex].Active then
      Exit(AIndex);
  Result := -1;
end;

{作用：设置表格当前行。使用位置：共享选择和清空选择。
 实现方法：仅将目标行标记为激活，无有效索引时清除选择。写入时间：2026-12-05 17:10。}
procedure TSharedFilesFrame.SetActiveRow(ATable: TDaisyTable; ARow: Integer);
var
  AIndex: Integer;
begin
  for AIndex := 0 to ATable.Rows.Count - 1 do
    ATable.Rows[AIndex].Active := AIndex = ARow;
end;

{作用：接收共享数据。使用位置：窗体连接的输入 PIN。
 实现方法：按操作类型派发并更新动作状态。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.Receive(const AData: ICommData);
var
  AUpdate: TSharePinData;
begin
  if not (AData is TSharePinData) then
    Exit;
  AUpdate := AData as TSharePinData;
  if AUpdate.Kind = shRemote then
    LoadRemote(AUpdate)
  else
    LoadLocal(AUpdate);
  RefreshCommandState;
end;

{作用：提交动作参数。使用位置：共享窗口的操作入口。
 实现方法：通过输出 PIN 向宿主交付类型化请求。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.Publish(AKind: TSharePinKind; const AShare: TLocalShare;
  const AQuery: TShareQuery);
var
  ARequest: TSharePinData;
  AData: ICommData;
begin
  if not Assigned(OutputPin) then
    Exit;
  ARequest := TSharePinData.Create;
  AData := ARequest;
  ARequest.Kind := AKind;
  ARequest.Share := AShare;
  ARequest.Query := AQuery;
  if AKind = shRemote then
  begin
    ARequest.BrowseGeneration := FBrowseGeneration;
    FRemoteBusy := True;
    RemoteStatus.Caption := '正在请求…';
  end
  else
    FLocalBusy := True;
  RefreshCommandState;
  OutputPin.Receive(AData);
end;

{作用：载入目录和 Peer 快照。使用位置：本机配置操作返回。
 实现方法：刷新列表并重新选中之前的共享或显示空编辑。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.LoadLocal(const AUpdate: TSharePinData);
var
  AItem: TLocalShare;
  APeer: TContact;
  AIndex: Integer;
  ALocalId, ARemoteId, AName, ATargetPeer: string;
  ARow: TDaisyTableRow;
begin
  FLocalBusy := False;
  ATargetPeer := FRequestedPeer;
  FRequestedPeer := '';
  if AUpdate.ErrorText <> '' then
  begin
    if Pages.ActivePage = BrowsePage then
      RemoteStatus.Caption := AUpdate.ErrorText
    else
      LocalStatus.Caption := AUpdate.ErrorText;
    Exit;
  end;
  AIndex := ActiveRow(LocalList);
  if AIndex >= 0 then
    ALocalId := FShares[AIndex].Id;
  if RemotePeer.ItemIndex >= 0 then
    ARemoteId := FOnlineIds[RemotePeer.ItemIndex];
  if ATargetPeer <> '' then
    ARemoteId := ATargetPeer;
  FShares := AUpdate.Shares;
  FKnown := AUpdate.Known;
  LocalList.Rows.BeginUpdate;
  try
    LocalList.Rows.Clear;
    for AItem in FShares do
    begin
      ARow := LocalList.Rows.Add;
      ARow.Cells.Add(AItem.Name);
      ARow.Cells.Add(ScopeNames[AItem.Scope]);
      ARow.Active := AItem.Id = ALocalId;
    end;
  finally
    LocalList.Rows.EndUpdate;
  end;
  // DaisyUI 的程序化选中也会触发 OnChange，由下方按 GUID 判定是否确实换了对象。
  RemotePeer.OnChange := nil;
  try
    RemotePeer.Items.Clear;
    RemotePeer.ItemIndex := -1;
    FOnlineIds := nil;
    for APeer in AUpdate.Contacts do
      if APeer.Online then
      begin
        AName := APeer.Name;
        if AName = '' then
          AName := APeer.Id;
        AIndex := RemotePeer.Items.Add(AName + '  ' + APeer.Id);
        FOnlineIds := FOnlineIds + [APeer.Id];
        if APeer.Id = ARemoteId then
          RemotePeer.ItemIndex := AIndex;
      end;
    if (ATargetPeer = '') and (RemotePeer.ItemIndex < 0) and (RemotePeer.Items.Count > 0) then
      RemotePeer.ItemIndex := 0;
  finally
    RemotePeer.OnChange := ChangePeer;
  end;
  if (RemotePeer.ItemIndex < 0) or
    (FOnlineIds[RemotePeer.ItemIndex] <> ARemoteId) then
    ChangePeer(Self);
  if ATargetPeer <> '' then
  begin
    if RemotePeer.ItemIndex >= 0 then
      BrowsePeer(Self)
    else
      RemoteStatus.Caption := '该好友当前不在线';
  end;
  SelectShare;
  LocalStatus.Caption := '';
  case AUpdate.Kind of
    shSave: LocalStatus.Caption := '共享已保存';
    shDelete: LocalStatus.Caption := '已取消共享';
  end;
end;

{作用：刷新远端列表或下载反馈。使用位置：Session 0 查询返回。
 实现方法：按 Peer 和浏览代次丢弃迟到结果，查询失败时清除旧条目。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.LoadRemote(const AUpdate: TSharePinData);
var
  AEntry: TSharedEntry;
  ARow: TDaisyTableRow;
begin
  if (AUpdate.BrowseGeneration <> FBrowseGeneration) or (RemotePeer.ItemIndex < 0) or
    (FOnlineIds[RemotePeer.ItemIndex] <> AUpdate.Query.PeerId) then
    Exit;
  FRemoteBusy := False;
  if AUpdate.ErrorText <> '' then
  begin
    if AUpdate.Query.Kind <> sqDownload then
    begin
      RemoteList.Rows.Clear;
      FEntries := nil;
    end;
    RemoteStatus.Caption := AUpdate.ErrorText;
    Exit;
  end;
  if AUpdate.Query.Kind = sqDownload then
  begin
    RemoteStatus.Caption := '下载请求已提交，进度见文件传输';
    Exit;
  end;
  FEntries := AUpdate.Entries;
  FBrowsedPeer := AUpdate.Query.PeerId;
  FShareId := AUpdate.Query.ShareId;
  FShareName := AUpdate.Query.Name;
  FOffset := AUpdate.Query.Offset;
  RemoteList.Rows.BeginUpdate;
  try
    RemoteList.Rows.Clear;
    for AEntry in FEntries do
    begin
      ARow := RemoteList.Rows.Add;
      ARow.Cells.Add(AEntry.Name);
      if FShareId <> '' then
        ARow.Cells.Add(FormatFloat('#,##0', AEntry.Size) + ' 字节');
    end;
  finally
    RemoteList.Rows.EndUpdate;
  end;
  if (FShareId = '') and (FOffset = 0) and (Length(FEntries) = 0) then
  begin
    RemoteStatus.Caption := '暂无可访问的共享。请让对方检查共享范围、授权名单和好友身份。';
    Exit;
  end;
  if FShareId = '' then
    RemoteStatus.Caption := '可访问的共享目录'
  else
    RemoteStatus.Caption := FShareName;
  if Length(FEntries) = 0 then
    RemoteStatus.Caption := RemoteStatus.Caption + ' · 本页没有项目'
  else
    RemoteStatus.Caption := Format('%s · 第 %d 页', [RemoteStatus.Caption, FOffset div SharedPageSize + 1]);
end;

{作用：管理操作可用状态。使用位置：选择改变及请求开始或结束。
 实现方法：按选择、请求状态、列表类型和页边界设置 TAction。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.RefreshCommandState;
var
  ASelected, AReady: Boolean;
begin
  LocalList.Enabled := not FLocalBusy;
  NewShareAction.Enabled := not FLocalBusy;
  ChooseFolderAction.Enabled := not FLocalBusy;
  ShareScope.Enabled := not FLocalBusy;
  Peers.Enabled := not FLocalBusy and (ShareScope.ItemIndex = Ord(ssSelectedFriends) - 1);
  SelectFriendsAction.Enabled := not FLocalBusy;
  if ShareScope.ItemIndex = Ord(ssSelectedFriends) - 1 then
  begin
    if Peers.Rows.Count = 0 then
      AclLabel.Caption := '暂无好友，请先添加好友'
    else
      AclLabel.Caption := '勾选可访问的好友，然后保存共享';
  end
  else if ShareScope.ItemIndex = Ord(ssFriends) - 1 then
    AclLabel.Caption := '所有通过身份验证的好友均可访问'
  else
    AclLabel.Caption := '可通过「选择授权好友」指定访问人';
  SaveShareAction.Enabled := not FLocalBusy and (ShareScope.ItemIndex >= 0);
  DeleteShareAction.Enabled := not FLocalBusy and (ActiveRow(LocalList) >= 0);
  RefreshAction.Enabled := not FLocalBusy;
  RemotePeer.Enabled := not FRemoteBusy;
  AReady := not FRemoteBusy and (FBrowsedPeer <> '');
  ASelected := AReady and (ActiveRow(RemoteList) >= 0);
  BrowseAction.Enabled := not FRemoteBusy and (RemotePeer.ItemIndex >= 0);
  if FShareId = '' then
    BrowseAction.Caption := '查看共享'
  else
    BrowseAction.Caption := '刷新目录';
  BrowseButton.Caption := BrowseAction.Caption;
  OpenShareAction.Enabled := ASelected and (FShareId = '');
  DownloadAction.Enabled := ASelected and (FShareId <> '');
  BackAction.Enabled := AReady and (FShareId <> '');
  PreviousAction.Enabled := AReady and (FOffset > 0);
  NextAction.Enabled := AReady and (Length(FEntries) = SharedPageSize);
end;

{作用：开始新增共享。使用位置：新建动作。
 实现方法：清除当前选择并载入空编辑。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.NewShare(ASender: TObject);
begin
  SetActiveRow(LocalList, -1);
  SelectShare;
  FolderName.SetFocus;
end;

{作用：选择本机共享目录。使用位置：选择目录动作。
 实现方法：打开目录选择器，并在名称为空时填入目录名。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.ChooseFolder(ASender: TObject);
var
  AFolder: string;
begin
  AFolder := FolderPath.Text;
  if not SelectDirectory('选择共享目录', '', AFolder) then
    Exit;
  FolderPath.Text := AFolder;
  if FolderName.Text = '' then
    FolderName.Text := ExtractFileName(ExcludeTrailingPathDelimiter(AFolder));
end;

{作用：读取编辑并保存共享。使用位置：保存动作。
 实现方法：取所选共享 ID 和已勾选的 Peer GUID，发送给宿主。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.SaveShare(ASender: TObject);
var
  AShare: TLocalShare;
  AIndex, APeerIndex: Integer;
begin
  AShare := Default(TLocalShare);
  AIndex := ActiveRow(LocalList);
  if AIndex >= 0 then
    AShare.Id := FShares[AIndex].Id;
  AShare.Name := FolderName.Text;
  AShare.Folder := FolderPath.Text;
  if ShareScope.ItemIndex < 0 then
    Exit;
  AShare.Scope := TShareScope(ShareScope.ItemIndex + 1);
  if AShare.Scope = ssSelectedFriends then
    for APeerIndex := 0 to Peers.Rows.Count - 1 do
      if Peers.Rows[APeerIndex].Checked then
        AShare.Peers := AShare.Peers + [Peers.Rows[APeerIndex].Cells[ACL_PEER_ID_COLUMN]];
  if (AShare.Scope = ssSelectedFriends) and (Length(AShare.Peers) = 0) then
  begin
    LocalStatus.Caption := '请至少勾选一位授权好友，再保存共享。';
    Exit;
  end;
  Publish(shSave, AShare, Default(TShareQuery));
end;

{作用：取消当前共享。使用位置：取消共享动作。
 实现方法：向宿主提交所选共享 ID。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.DeleteShare(ASender: TObject);
var
  AIndex: Integer;
begin
  AIndex := ActiveRow(LocalList);
  if AIndex >= 0 then
    Publish(shDelete, FShares[AIndex], Default(TShareQuery));
end;

{作用：刷新共享与 Peer。使用位置：窗口打开及刷新动作。
 实现方法：向宿主请求配置和联系人快照。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.RefreshLocal(ASender: TObject);
begin
  if not FLocalBusy then
    Publish(shRead, Default(TLocalShare), Default(TShareQuery));
end;

{作用：选择本机共享。使用位置：共享名称表 OnRowClick。
 实现方法：设置单选行并载入相应共享的配置。写入时间：2026-12-05 17:10。}
procedure TSharedFilesFrame.PickShare(ASender: TObject; ARow: Integer);
begin
  SetActiveRow(LocalList, ARow);
  SelectShare;
end;

{作用：进入指定好友授权。使用位置：本机共享的选择授权好友按钮。
 实现方法：切换共享范围并将焦点移至好友名单。写入时间：2026-12-12 00:00。}
procedure TSharedFilesFrame.SelectFriends(ASender: TObject);
begin
  ShareScope.ItemIndex := Ord(ssSelectedFriends) - 1;
  RefreshCommandState;
  if (Peers.Rows.Count > 0) and Peers.CanFocus then
    Peers.SetFocus;
end;

{作用：更新范围编辑状态。使用位置：选择共享范围。
 实现方法：只有指定好友范围启用名单勾选。}
procedure TSharedFilesFrame.ChangeScope(ASender: TObject);
begin
  RefreshCommandState;
end;

{作用：展示所选共享的配置。使用位置：共享列表选择。
 实现方法：按范围设置下拉框，仅在当前好友中按 GUID 恢复勾选。}
procedure TSharedFilesFrame.SelectShare;
var
  AShare: TLocalShare;
  APeer: TStoredPeer;
  AId, APeerId: string;
  AIndex: Integer;
  ARow: TDaisyTableRow;
begin
  AShare := Default(TLocalShare);
  AIndex := ActiveRow(LocalList);
  if AIndex >= 0 then
    AShare := FShares[AIndex];
  FolderName.Text := AShare.Name;
  FolderPath.Text := AShare.Folder;
  if AShare.Scope in [ssPublic, ssFriends, ssSelectedFriends] then
    ShareScope.ItemIndex := Ord(AShare.Scope) - 1
  else
    ShareScope.ItemIndex := -1;
  Peers.Rows.BeginUpdate;
  try
    Peers.Rows.Clear;
    for APeer in FKnown do
      if APeer.IsFriend then
      begin
        APeerId := GUIDToString(APeer.Id);
        ARow := Peers.Rows.Add;
        ARow.Cells.Add('');
        ARow.Cells.Add(APeer.Name);
        ARow.Cells.Add(APeerId);
        for AId in AShare.Peers do
          if SameText(AId, APeerId) then
          begin
            ARow.Checked := True;
            Break;
          end;
      end;
  finally
    Peers.Rows.EndUpdate;
  end;
  RefreshCommandState;
end;

{作用：打开指定好友的共享目录。使用位置：好友详情和右键菜单。
 实现方法：结束原浏览，取得在线快照后按 GUID 选择好友并请求共享根目录。写入时间：2026-12-06 21:43。}
procedure TSharedFilesFrame.OpenPeer(const APeerId: string);
begin
  ResetRemoteBrowse;
  FRequestedPeer := APeerId;
  RefreshLocal(Self);
end;

{作用：切换远端 Peer。使用位置：在线 Peer 下拉框选择。
 实现方法：清空上一 Peer 的浏览状态。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.ChangePeer(ASender: TObject);
begin
  ResetRemoteBrowse;
end;

{作用：释放远端浏览页。使用位置：切换 Peer 或隐藏共享窗口。
 实现方法：清除条目并更新代次，使尚未返回的结果失效。
 写入时间：2026-12-01 13:40。}
procedure TSharedFilesFrame.ResetRemoteBrowse;
begin
  Inc(FBrowseGeneration);
  FRemoteBusy := False;
  FRequestedPeer := '';
  FBrowsedPeer := '';
  FShareId := '';
  FShareName := '';
  FOffset := 0;
  FEntries := nil;
  RemoteList.Rows.Clear;
  RemoteStatus.Caption := '选择在线 Peer 后查看共享';
  RefreshCommandState;
end;

{作用：响应远端列表选择。使用位置：文件与共享列表。
 实现方法：设置单选行并刷新打开和下载动作的可用状态。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.SelectEntry(ASender: TObject; ARow: Integer);
begin
  SetActiveRow(RemoteList, ARow);
  RefreshCommandState;
end;

{作用：请求共享或文件列表的一页。使用位置：查看、返回和翻页动作。
 实现方法：从当前选择构造 RPC 查询并提交宿主。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.ListRemote(const AShareId, AShareName: string; AOffset: Integer);
var
  AQuery: TShareQuery;
begin
  if FRemoteBusy or (RemotePeer.ItemIndex < 0) then
    Exit;
  AQuery := Default(TShareQuery);
  AQuery.PeerId := FOnlineIds[RemotePeer.ItemIndex];
  AQuery.ShareId := AShareId;
  AQuery.Name := AShareName;
  AQuery.Offset := AOffset;
  if AShareId = '' then
    AQuery.Kind := sqFolders
  else
    AQuery.Kind := sqFiles;
  Publish(shRemote, Default(TLocalShare), AQuery);
end;

{作用：查看远端共享或刷新当前目录。使用位置：远端浏览动作。
 实现方法：从 Session 0 重新请求当前位置的第一页。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.BrowsePeer(ASender: TObject);
begin
  ListRemote(FShareId, FShareName, 0);
end;

{作用：打开选中的共享。使用位置：打开动作。
 实现方法：以当前目录的 ID 请求直属文件。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.OpenShare(ASender: TObject);
var
  AItem: TSharedEntry;
  AIndex: Integer;
begin
  AIndex := ActiveRow(RemoteList);
  if (FShareId <> '') or (AIndex < 0) then
    Exit;
  AItem := FEntries[AIndex];
  ListRemote(AItem.Id, AItem.Name, 0);
end;

{作用：返回共享列表。使用位置：返回动作。
 实现方法：从同一 Peer 重新请求第一页。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.BackToShares(ASender: TObject);
begin
  ListRemote('', '', 0);
end;

{作用：查看上一页。使用位置：上一页动作。
 实现方法：按固定页大小减少页偏移。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.PreviousPage(ASender: TObject);
begin
  if FOffset > 0 then
    ListRemote(FShareId, FShareName, FOffset - SharedPageSize);
end;

{作用：查看下一页。使用位置：下一页动作。
 实现方法：按固定页大小增加页偏移。写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.NextPage(ASender: TObject);
begin
  if Length(FEntries) = SharedPageSize then
    ListRemote(FShareId, FShareName, FOffset + SharedPageSize);
end;

{作用：选择保存位置并开始下载。使用位置：下载动作。
 实现方法：验证选中名称并使用窗口的保存对话框，取消时不发 RPC。
 写入时间：2026-12-01 10:00。}
procedure TSharedFilesFrame.Download(ASender: TObject);
var
  AQuery: TShareQuery;
  AIndex: Integer;
begin
  AIndex := ActiveRow(RemoteList);
  if FRemoteBusy or (FShareId = '') or (AIndex < 0) then
    Exit;
  AQuery := Default(TShareQuery);
  AQuery.Kind := sqDownload;
  AQuery.PeerId := FBrowsedPeer;
  AQuery.ShareId := FShareId;
  AQuery.Name := FEntries[AIndex].Name;
  if not TSharedFilePath.ValidName(AQuery.Name) then
  begin
    RemoteStatus.Caption := '远端文件名无效';
    Exit;
  end;
  SaveDialog.FileName := AQuery.Name;
  if not SaveDialog.Execute then
    Exit;
  AQuery.Path := SaveDialog.FileName;
  if FileExists(AQuery.Path) then
  begin
    RemoteStatus.Caption := '请选择尚不存在的保存文件名';
    Exit;
  end;
  Publish(shRemote, Default(TLocalShare), AQuery);
end;

initialization
  RegisterClass(TSharedFilesFrame);

end.
