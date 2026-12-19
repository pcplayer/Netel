unit P2P.BlogRemoteFrame;

interface

uses
  System.Classes, System.SysUtils, System.Actions, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ActnList,
  Daisy.VCL.Button, Daisy.VCL.Select, Daisy.VCL.Table, P2P.Blog.Intf, P2P.BlogPin,
  P2P.BlogReaderFrame, P2P.Comm.Intf, P2P.CommWorker, P2P.Connection.Intf;

type
  TBlogRemoteFrame = class(TFrame, IBlogPage)
    PeerPanel: TPanel;
    PeerLabel: TLabel;
    PeerState: TLabel;
    PeerList: TDaisySelect;
    RefreshPeersButton: TDaisyButton;
    ProbeButton: TDaisyButton;
    SubscribeButton: TDaisyButton;
    UnsubscribeButton: TDaisyButton;
    RefreshArticlesButton: TDaisyButton;
    RemoteBody: TPanel;
    RemoteSidebar: TPanel;
    RemoteListTools: TPanel;
    PreviousButton: TDaisyButton;
    NextButton: TDaisyButton;
    OpenRemoteButton: TDaisyButton;
    RemoteArticles: TDaisyTable;
    RemoteGap: TSplitter;
    ReaderPanel: TPanel;
    StatusLine: TLabel;
    PageActions: TActionList;
    RefreshPeersAction: TAction;
    ProbeAction: TAction;
    SubscribeAction: TAction;
    UnsubscribeAction: TAction;
    RefreshArticlesAction: TAction;
    PreviousAction: TAction;
    NextAction: TAction;
    OpenRemoteAction: TAction;
    procedure SelectRemoteArticle(ASender: TObject; ARow: Integer);
    procedure ResizeRemoteBody(ASender: TObject);
    procedure ResizeRemoteDirectory(ASender: TObject; var ANewSize: Integer;
      var AAccept: Boolean);
    procedure FitArticleGridColumns(ASender: TObject);
    procedure ChangePeer(ASender: TObject);
    procedure RefreshPeers(ASender: TObject);
    procedure Probe(ASender: TObject);
    procedure Subscribe(ASender: TObject);
    procedure Unsubscribe(ASender: TObject);
    procedure RefreshArticles(ASender: TObject);
    procedure Previous(ASender: TObject);
    procedure Next(ASender: TObject);
    procedure OpenRemote(ASender: TObject);
    procedure UpdateActions(ASender: TObject);
  private
    FOutputPin: IBlogPagePin;
    FRequestedPeer: string;
    FContacts, FOnlineContacts, FPeerCheckQueue: TArray<TContact>;
    FPeerSubscriptions: TArray<TBlogSubscriber>;
    FReader: TBlogReaderFrame;
    FArticles: TBlogSummaries;
    FActive, FContactsBusy, FRemoteBusy, FCheckingPeer, FLoading, FHasNext: Boolean;
    FViewGeneration, FPeerCheckGeneration, FGeneration: UInt64;
    FOffset, FNextPeerCheck: Integer;
    FPendingProbe: string;
    FStatus: TBlogStatus;
    function SelectedPeer: string;
    function SelectedArticleId: string;
    procedure SetArticles(const AArticles: TBlogSummaries; APreserveSelection: Boolean);
    procedure UpdateArticleHint;
    procedure RequestRemote(AKind: TBlogQueryKind; AOffset: Integer = 0;
      const AArticleId: string = ''; ASubscribe: Boolean = False);
    procedure ApplyRemote(const AData: TBlogPinData);
    function PeerGroup(const APeerId: string): Integer;
    procedure RememberSubscription(const APeerId: string; ASubscribed: Boolean);
    procedure RebuildPeerList(const ATargetPeer: string = '');
    procedure StartPeerChecks;
    procedure StopPeerChecks;
    procedure CheckNextPeer;
    procedure ApplyPeerCheck(const AData: TBlogPinData);
    procedure ClearReader;
    procedure ClearRemotePage;
    procedure ResetRemote;
    procedure Receive(const AData: ICommData);
  protected
    procedure Loaded; override;
  public
    procedure EnterPage(AWorker: TCommWorker);
    procedure LeavePage;
    procedure OpenPeer(const APeerId: string);
    destructor Destroy; override;
  end;

implementation

uses
  Winapi.Windows, System.Math, Daisy.Tables;

{$R *.dfm}

{作用：取得选中的远端标识。使用位置：所有远端操作。
 实现方法：用列表行读取上次在线 Peer 快照的 GUID。写入时间：2026-12-01 16:34。}
function TBlogRemoteFrame.SelectedPeer: string;
begin
  Result := '';
  if (PeerList.ItemIndex >= 0) and (PeerList.ItemIndex < Length(FContacts)) then
    Result := FContacts[PeerList.ItemIndex].Id;
end;

{作用：发出远端 Blog 请求。使用位置：访客操作动作。
 实现方法：快照选中 Peer、页码或文章及当前浏览代次。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.RequestRemote(AKind: TBlogQueryKind; AOffset: Integer;
  const AArticleId: string; ASubscribe: Boolean);
var
  AUpdate: TBlogPinData;
  AData: ICommData;
  APeerId: string;
begin
  APeerId := SelectedPeer;
  if not FActive or FRemoteBusy or (APeerId = '') or not Assigned(FOutputPin) then
    Exit;
  AUpdate := TBlogPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := blRemote;
  AUpdate.Query.Kind := AKind;
  AUpdate.Query.PeerId := APeerId;
  AUpdate.Query.Offset := AOffset;
  AUpdate.Query.ArticleId := AArticleId;
  AUpdate.Query.Subscribe := ASubscribe;
  AUpdate.Generation := FGeneration;
  FRemoteBusy := True;
  ClearReader;
  StatusLine.Caption := '正在请求远端 Blog…';
  FOutputPin.Receive(AData);
end;

{作用：读取远端操作结果。使用位置：Blog 输入 PIN。
 实现方法：核对浏览代次，并更新状态、标题列表或渲染文章。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.ApplyRemote(const AData: TBlogPinData);
begin
  FRemoteBusy := False;
  if not FActive or (AData.Generation <> FGeneration) or (AData.Query.PeerId <> SelectedPeer) then
    Exit;
  StatusLine.Caption := AData.Reply.ErrorText;
  if AData.Reply.ErrorText <> '' then
  begin
    ClearRemotePage;
    FStatus := Default(TBlogStatus);
    PeerState.Caption := '远端请求失败，请重新查询状态';
    Exit;
  end;
  case AData.Query.Kind of
    bqProbe, bqSubscribe:
      begin
        FStatus := AData.Reply.Status;
        RememberSubscription(AData.Query.PeerId, FStatus.Subscribed);
        RebuildPeerList;
        if FStatus.Blocked then
        begin
          ClearRemotePage;
          PeerState.Caption := '此 Peer 已屏蔽你的 Blog 访问';
        end
        else if not FStatus.HasBlog then
        begin
          ClearRemotePage;
          PeerState.Caption := '此 Peer 尚未创建 Blog';
        end
        else
        begin
          if FStatus.Subscribed then
            PeerState.Caption := '已订阅'
          else
            PeerState.Caption := '有 Blog，尚未订阅';
          RequestRemote(bqList);
        end;
      end;
    bqList:
      begin
        if not AData.Reply.Page.Allowed then
        begin
          ClearRemotePage;
          FStatus := Default(TBlogStatus);
          PeerState.Caption := '文章列表无法访问，请重新查询状态';
          Exit;
        end;
        SetArticles(AData.Reply.Page.Articles, FOffset = AData.Query.Offset);
        FOffset := AData.Query.Offset;
        FHasNext := AData.Reply.Page.HasMore;
        StatusLine.Caption := Format('第 %d 页，%d 篇', [FOffset div BLOG_PAGE_SIZE + 1, Length(AData.Reply.Page.Articles)]);
      end;
    bqOpen:
      begin
        try
          FReader := TBlogReaderFrame.Create(ReaderPanel);
          FReader.Parent := ReaderPanel;
          FReader.Align := alClient;
          FReader.ShowArticle(AData.Reply.Article);
        except
          on AError: Exception do
          begin
            ClearReader;
            StatusLine.Caption := '无法渲染文章：' + AError.Message;
          end;
        end;
      end;
  end;
end;

{作用：确定 Peer 的下拉排序。使用位置：重建下拉项。
 实现方法：已订阅、未订阅、待确认依次排列。写入日期：2026-12-05。}
function TBlogRemoteFrame.PeerGroup(const APeerId: string): Integer;
var
  ARow: TBlogSubscriber;
begin
  for ARow in FPeerSubscriptions do
    if ARow.PeerId = APeerId then
      Exit(Ord(not ARow.Subscribed));
  Result := 2;
end;

{作用：记录对方确认的订阅状态。使用位置：状态查询和订阅应答。
 实现方法：以 Peer GUID 更新当前界面的状态。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.RememberSubscription(const APeerId: string; ASubscribed: Boolean);
var
  AIndex: Integer;
  ARow: TBlogSubscriber;
begin
  for AIndex := 0 to High(FPeerSubscriptions) do
    if FPeerSubscriptions[AIndex].PeerId = APeerId then
    begin
      FPeerSubscriptions[AIndex].Subscribed := ASubscribed;
      Exit;
    end;
  ARow := Default(TBlogSubscriber);
  ARow.PeerId := APeerId;
  ARow.Subscribed := ASubscribed;
  FPeerSubscriptions := FPeerSubscriptions + [ARow];
end;

{作用：按订阅状态生成下拉项。使用位置：在线列表刷新和状态确认。
 实现方法：同步更新显示和 GUID 索引，同组保留快照顺序。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.RebuildPeerList(const ATargetPeer: string);
const
  GROUP_LABELS: array[0..2] of string = ('已订阅', '未订阅', '待确认');
var
  APeer: TContact;
  APeerId: string;
  AGroup, AIndex, ASelection: Integer;
begin
  APeerId := ATargetPeer;
  if APeerId = '' then
    APeerId := SelectedPeer;
  ASelection := -1;
  PeerList.CloseUp;
  FLoading := True;
  PeerList.Items.BeginUpdate;
  try
    PeerList.Items.Clear;
    FContacts := nil;
    for AGroup := Low(GROUP_LABELS) to High(GROUP_LABELS) do
      for APeer in FOnlineContacts do
        if PeerGroup(APeer.Id) = AGroup then
        begin
          FContacts := FContacts + [APeer];
          AIndex := PeerList.Items.Add(Format('%s · %s  %s',
            [GROUP_LABELS[AGroup], APeer.Name, APeer.Id]));
          if APeer.Id = APeerId then
            ASelection := AIndex;
        end;
    PeerList.ItemIndex := ASelection;
  finally
    PeerList.Items.EndUpdate;
    FLoading := False;
  end;
  if (APeerId <> '') and (SelectedPeer = '') then
    ResetRemote;
end;

{作用：启动一轮订阅状态查询。使用位置：远端页取得在线快照后。
 实现方法：在 VCL 线程快照在线 Peer，复用现有单请求 RPC 客户端。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.StartPeerChecks;
begin
  StopPeerChecks;
  FPeerSubscriptions := nil;
  FPeerCheckQueue := FOnlineContacts;
  CheckNextPeer;
end;

{作用：取消待发送的状态查询。使用位置：离开远端页或重新刷新。
 实现方法：推进状态查询代次，已发送请求的应答只解除忙状态。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.StopPeerChecks;
begin
  Inc(FPeerCheckGeneration);
  FPendingProbe := '';
  FPeerCheckQueue := nil;
  FNextPeerCheck := 0;
end;

{作用：发送下一条状态查询。使用位置：开始一轮查询或收到前一条应答。
 实现方法：一次仅提交一个 bqProbe，不加载文章。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.CheckNextPeer;
var
  AUpdate: TBlogPinData;
  AData: ICommData;
begin
  if not FActive or FRemoteBusy or (FNextPeerCheck >= Length(FPeerCheckQueue)) or
    not Assigned(FOutputPin) then
    Exit;
  AUpdate := TBlogPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := blPeerCheck;
  AUpdate.Generation := FPeerCheckGeneration;
  AUpdate.Query.Kind := bqProbe;
  AUpdate.Query.PeerId := FPeerCheckQueue[FNextPeerCheck].Id;
  Inc(FNextPeerCheck);
  FCheckingPeer := True;
  FRemoteBusy := True;
  StatusLine.Caption := Format('正在确认订阅状态（%d/%d）…',
    [FNextPeerCheck, Length(FPeerCheckQueue)]);
  FOutputPin.Receive(AData);
end;

{作用：处理单个 Peer 的状态应答。使用位置：Blog 输入 PIN。
 实现方法：跳过失败或过期的应答，一轮结束后更新排序。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.ApplyPeerCheck(const AData: TBlogPinData);
begin
  FCheckingPeer := False;
  FRemoteBusy := False;
  if not FActive then
    Exit;
  if AData.Generation = FPeerCheckGeneration then
  begin
    if AData.Reply.ErrorText = '' then
      RememberSubscription(AData.Query.PeerId, AData.Reply.Status.Subscribed);
    if FNextPeerCheck = Length(FPeerCheckQueue) then
    begin
      StatusLine.Caption := '';
      RebuildPeerList;
    end;
  end;
  if (FPendingProbe <> '') and (FPendingProbe = SelectedPeer) then
    RequestRemote(bqProbe);
  FPendingProbe := '';
  CheckNextPeer;
end;

{作用：清除阅读器。使用位置：切换文章、失败和关闭。
 实现方法：先移除 Markdown，再释放本篇内存图片。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.ClearReader;
begin
  FreeAndNil(FReader);
end;

{作用：清除远端页数据。使用位置：切换目标及请求失败。
 实现方法：重置列表、偏移量和阅读器。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.ClearRemotePage;
begin
  SetArticles(nil, False);
  FOffset := 0;
  FHasNext := False;
  ClearReader;
end;

{作用：结束当前远端浏览。使用位置：Peer 切换和窗体隐藏。
 实现方法：清空显示并递增代次以拒绝迟到响应。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.ResetRemote;
begin
  Inc(FGeneration);
  FPendingProbe := '';
  FStatus := Default(TBlogStatus);
  ClearRemotePage;
  if SelectedPeer = '' then
    PeerState.Caption := '请选择在线 Peer'
  else
    PeerState.Caption := '点击「查看 Blog」查询状态';
  StatusLine.Caption := '';
end;

{作用：结束原 Peer 的查看。使用位置：远端 Peer 下拉框。
 实现方法：清除原文章并使在途结果失效。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.ChangePeer(ASender: TObject);
begin
  if not FLoading then
    ResetRemote;
end;

{作用：检查目标 Blog 状态。使用位置：查看 Blog 动作。
 实现方法：把目标的状态查询经 PIN 提交给会话 RPC。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.Probe(ASender: TObject);
begin
  if FRemoteBusy then
    FPendingProbe := SelectedPeer
  else
    RequestRemote(bqProbe);
end;

{作用：订阅目标 Blog。使用位置：订阅动作。
 实现方法：将订阅标志设为真并刷新状态。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.Subscribe(ASender: TObject);
begin
  RequestRemote(bqSubscribe, 0, '', True);
end;

{作用：取消订阅目标 Blog。使用位置：取消订阅动作。
 实现方法：将订阅标志设为假并刷新状态。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.Unsubscribe(ASender: TObject);
begin
  RequestRemote(bqSubscribe);
end;

{作用：刷新远端第一页。使用位置：刷新列表动作。
 实现方法：用同一个在线查询刷新访问状态和第一页。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.RefreshArticles(ASender: TObject);
begin
  RequestRemote(bqProbe);
end;

{作用：读取前一页标题。使用位置：上一页动作。
 实现方法：从当前偏移减去一页。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.Previous(ASender: TObject);
begin
  if FOffset >= BLOG_PAGE_SIZE then
    RequestRemote(bqList, FOffset - BLOG_PAGE_SIZE);
end;

{作用：读取后一页标题。使用位置：下一页动作。
 实现方法：从当前偏移前进一页。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.Next(ASender: TObject);
begin
  RequestRemote(bqList, FOffset + BLOG_PAGE_SIZE);
end;

{作用：打开选中的远端文章。使用位置：打开文章动作。
 实现方法：按照远端摘要 ID 获取完整文章。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.OpenRemote(ASender: TObject);
begin
  if SelectedArticleId <> '' then
    RequestRemote(bqOpen, 0, SelectedArticleId);
end;

{作用：刷新动作可用状态。使用位置：VCL Action 更新周期。
 实现方法：根据选择、订阅和在途操作控制本机与远端动作。写入时间：2026-12-01 16:34。}
procedure TBlogRemoteFrame.UpdateActions(ASender: TObject);
var
  AAction: TAction;
  ACanUseRemote: Boolean;
begin
  AAction := ASender as TAction;
  ACanUseRemote := FActive and not FRemoteBusy and (PeerList.ItemIndex >= 0);
  if AAction = ProbeAction then
    AAction.Enabled := FActive and (not FRemoteBusy or FCheckingPeer) and (SelectedPeer <> '') and
      (FPendingProbe <> SelectedPeer)
  else if AAction = RefreshArticlesAction then
    AAction.Enabled := ACanUseRemote
  else if AAction = SubscribeAction then
    AAction.Enabled := ACanUseRemote and FStatus.HasBlog and not FStatus.Blocked and not FStatus.Subscribed
  else if AAction = UnsubscribeAction then
    AAction.Enabled := ACanUseRemote and FStatus.HasBlog and not FStatus.Blocked and FStatus.Subscribed
  else if AAction = PreviousAction then
    AAction.Enabled := ACanUseRemote and (FOffset > 0)
  else if AAction = NextAction then
    AAction.Enabled := ACanUseRemote and FHasNext
  else if AAction = OpenRemoteAction then
    AAction.Enabled := ACanUseRemote and (SelectedArticleId <> '')
  else
    AAction.Enabled := FActive and not FContactsBusy;
end;

{作用：保证缩小窗口后正文仍有可用宽度。使用位置：远端内容区调整大小。
 实现方法：复用拖动限制，收窄超出可用空间的目录。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.ResizeRemoteBody(ASender: TObject);
var
  AWidth: Integer;
  AAccept: Boolean;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) or
    not Assigned(RemoteGap) or not Assigned(RemoteSidebar) or not Assigned(RemoteArticles) or
    not RemoteBody.HandleAllocated then
    Exit;
  AWidth := RemoteSidebar.Width;
  ResizeRemoteDirectory(RemoteGap, AWidth, AAccept);
  if AAccept and (AWidth <> RemoteSidebar.Width) then
    RemoteSidebar.Width := AWidth;
end;

{作用：限制分隔条两侧的可用宽度。使用位置：远端目录分隔条拖动。
 实现方法：为目录工具按钮和正文分别留出空间。写入日期：2026-12-05。}
procedure TBlogRemoteFrame.ResizeRemoteDirectory(ASender: TObject; var ANewSize: Integer;
  var AAccept: Boolean);
var
  AMin, AMax: Integer;
begin
  AMin := MulDiv(280, RemoteSidebar.CurrentPPI, 96);
  AMax := RemoteBody.ClientWidth - RemoteGap.Width - RemoteGap.MinSize;
  AAccept := AMax >= AMin;
  if AAccept then
    ANewSize := EnsureRange(ANewSize, AMin, AMax);
end;

{作用：取得选择对应的文章编号。使用位置：目录动作和刷新。}
function TBlogRemoteFrame.SelectedArticleId: string;
var
  AIndex: Integer;
begin
  Result := '';
  for AIndex := 0 to High(FArticles) do
    if RemoteArticles.Rows[AIndex].Active then
      Exit(FArticles[AIndex].Id);
end;

{作用：填充目录。使用位置：远端文章列表应答。}
procedure TBlogRemoteFrame.SetArticles(const AArticles: TBlogSummaries; APreserveSelection: Boolean);
var
  ARow: TDaisyTableRow;
  AArticle: TBlogSummary;
  APreviousId: string;
begin
  APreviousId := '';
  if APreserveSelection then
    APreviousId := SelectedArticleId;
  RemoteArticles.Rows.BeginUpdate;
  try
    RemoteArticles.Rows.Clear;
    FArticles := AArticles;
    for AArticle in FArticles do
    begin
      ARow := RemoteArticles.Rows.Add;
      ARow.Cells.Add(AArticle.Title);
      ARow.Cells.Add(AArticle.CategoryName);
      ARow.Active := (APreviousId <> '') and (AArticle.Id = APreviousId);
    end;
  finally
    RemoteArticles.Rows.EndUpdate;
  end;
  UpdateArticleHint;
end;

{作用：选中一篇文章。使用位置：目录行点击。
 实现方法：行状态与悬停交给 DaisyUI 绘制。}
procedure TBlogRemoteFrame.SelectRemoteArticle(ASender: TObject; ARow: Integer);
var
  AIndex: Integer;
begin
  if (ARow < 0) or (ARow >= RemoteArticles.Rows.Count) then
    Exit;
  RemoteArticles.Rows.BeginUpdate;
  try
    for AIndex := 0 to RemoteArticles.Rows.Count - 1 do
      RemoteArticles.Rows[AIndex].Active := AIndex = ARow;
  finally
    RemoteArticles.Rows.EndUpdate;
  end;
  UpdateArticleHint;
end;

{作用：展示选中文章的完整名称。使用位置：目录选择变化。}
procedure TBlogRemoteFrame.UpdateArticleHint;
var
  AIndex: Integer;
begin
  RemoteArticles.Hint := '';
  for AIndex := 0 to High(FArticles) do
    if RemoteArticles.Rows[AIndex].Active then
    begin
      RemoteArticles.Hint := FArticles[AIndex].Title;
      if FArticles[AIndex].CategoryName <> '' then
        RemoteArticles.Hint := RemoteArticles.Hint + sLineBreak + '分类：' + FArticles[AIndex].CategoryName;
      Exit;
    end;
end;

{作用：按目录宽度分配两列。使用位置：目录及分隔条大小变化。}
procedure TBlogRemoteFrame.FitArticleGridColumns(ASender: TObject);
var
  AWidth, ACategory: Integer;
begin
  if not Assigned(RemoteArticles) or (RemoteArticles.Columns.Count <> 2) then
    Exit;
  AWidth := MulDiv(RemoteArticles.Width, 96, RemoteArticles.CurrentPPI) - 4;
  if AWidth < 204 then
    Exit;
  ACategory := EnsureRange(AWidth * 2 div 5, 84, AWidth - 120);
  RemoteArticles.Columns.BeginUpdate;
  try
    RemoteArticles.Columns[0].Width := AWidth - ACategory;
    RemoteArticles.Columns[1].Width := ACategory;
  finally
    RemoteArticles.Columns.EndUpdate;
  end;
end;

{作用：请求在线 Peer。使用位置：进入远端页及刷新。}
procedure TBlogRemoteFrame.RefreshPeers(ASender: TObject);
var
  AUpdate: TBlogPinData;
  AData: ICommData;
begin
  if not FActive or FContactsBusy or not Assigned(FOutputPin) then
    Exit;
  FContactsBusy := True;
  AUpdate := TBlogPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := blContacts;
  AUpdate.Generation := FViewGeneration;
  FOutputPin.Receive(AData);
end;

{作用：路由远端页的 PIN 回应。使用位置：VCL 主线程。
 实现方法：按页面和操作代次过滤过期结果，解除对应的在途状态。}
procedure TBlogRemoteFrame.Receive(const AData: ICommData);
var
  AUpdate: TBlogPinData;
  APeer: TContact;
  ATargetPeer: string;
begin
  AUpdate := AData as TBlogPinData;
  case AUpdate.Kind of
    blContacts:
      begin
        FContactsBusy := False;
        if not FActive then
          Exit;
        if AUpdate.Generation <> FViewGeneration then
        begin
          RefreshPeers(Self);
          Exit;
        end;
        ATargetPeer := FRequestedPeer;
        FRequestedPeer := '';
        StatusLine.Caption := AUpdate.ErrorText;
        if AUpdate.ErrorText <> '' then
          Exit;
        FOnlineContacts := nil;
        FPeerSubscriptions := nil;
        for APeer in AUpdate.Contacts do
          if APeer.Online then
            FOnlineContacts := FOnlineContacts + [APeer];
        RebuildPeerList(ATargetPeer);
        StartPeerChecks;
        if ATargetPeer <> '' then
        begin
          if SelectedPeer = ATargetPeer then
            Probe(Self)
          else
            PeerState.Caption := '该好友当前不在线';
        end;
      end;
    blPeerCheck: ApplyPeerCheck(AUpdate);
    blRemote:
      begin
        ApplyRemote(AUpdate);
        if (FPendingProbe <> '') and (FPendingProbe = SelectedPeer) then
          RequestRemote(bqProbe);
        FPendingProbe := '';
        CheckNextPeer;
      end;
  end;
end;

{作用：打开指定好友的 Blog。使用位置：好友详情和右键菜单。
 实现方法：等待在线快照，以 GUID 定位好友后调用现有查看动作。写入时间：2026-12-06 21:43。}
procedure TBlogRemoteFrame.OpenPeer(const APeerId: string);
begin
  FRequestedPeer := APeerId;
  ResetRemote;
  RefreshPeers(Self);
end;

{作用：进入远端阅读。使用位置：Blog 导航。}
procedure TBlogRemoteFrame.EnterPage(AWorker: TCommWorker);
begin
  if not Assigned(FOutputPin) then
    FOutputPin := ConnectBlogPin(AWorker, Receive);
  FActive := True;
  RefreshPeers(Self);
  if PeerList.CanFocus then
    PeerList.SetFocus;
end;

{作用：结束本次远端阅读。使用位置：切离远端页。
 实现方法：清理正文、待发查询和已失效的应答代次，保留 Frame 实例。}
procedure TBlogRemoteFrame.LeavePage;
begin
  FActive := False;
  FRequestedPeer := '';
  Inc(FViewGeneration);
  PeerList.CloseUp;
  StopPeerChecks;
  ResetRemote;
end;

{作用：清除设计器的目录示例。使用位置：DFM 加载。}
procedure TBlogRemoteFrame.Loaded;
begin
  inherited;
  if not (csDesigning in ComponentState) then
    RemoteArticles.Rows.Clear;
end;

{作用：断开远端页应答入口。使用位置：窗体销毁。}
destructor TBlogRemoteFrame.Destroy;
begin
  if Assigned(FOutputPin) then
    FOutputPin.Disconnect;
  inherited;
end;

initialization
  System.Classes.RegisterClass(TBlogRemoteFrame);

end.
