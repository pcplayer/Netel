unit P2P.BlogWriterFrame;

interface

uses
  System.Classes, System.Actions, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ActnList,
  Vcl.Dialogs, Daisy.VCL.Button, Daisy.VCL.Table, Daisy.VCL.Select, Daisy.VCL.TextInput,
  System.SysUtils, Netel.GrantScope, Daisy.VCL.CheckBox, Netel.GroupChecklist, P2P.Blog.Intf, P2P.BlogPin, P2P.BlogReaderFrame, P2P.Comm.Intf, P2P.CommWorker;

type
  TBlogWriterFrame = class(TFrame, IBlogPage)
    PublishCheck: TDaisyCheckBox;
    PrivateNote: TLabel;
    GroupPanel: TPanel;
    GroupHint: TLabel;
    GroupRows: TDaisyTable;
    CategoryPanel: TPanel;
    CategoriesLabel: TLabel;
    CategoryNameLabel: TLabel;
    CategoryList: TDaisySelect;
    NewCategoryButton: TDaisyButton;
    RefreshLocalButton: TDaisyButton;
    CategoryName: TDaisyTextInput;
    CategoryVisibility: TNetelGrantScope;
    SaveCategoryButton: TDaisyButton;
    DeleteCategoryButton: TDaisyButton;
    AuthorSidebar: TPanel;
    AuthorListTools: TPanel;
    NewArticleButton: TDaisyButton;
    OpenLocalButton: TDaisyButton;
    DeleteArticleButton: TDaisyButton;
    LocalArticles: TDaisyTable;
    AuthorEditor: TPanel;
    ArticleFields: TPanel;
    TitleLabel: TLabel;
    ArticleCategoryLabel: TLabel;
    ArticleTitle: TDaisyTextInput;
    ArticleCategory: TDaisySelect;
    InsertImageButton: TDaisyButton;
    SaveArticleButton: TDaisyButton;
    PreviewButton: TDaisyButton;
    PreviewAction: TAction;
    Editor: TMemo;
    StatusLine: TLabel;
    PageActions: TActionList;
    NewCategoryAction: TAction;
    RefreshLocalAction: TAction;
    SaveCategoryAction: TAction;
    DeleteCategoryAction: TAction;
    NewArticleAction: TAction;
    OpenLocalAction: TAction;
    DeleteArticleAction: TAction;
    InsertImageAction: TAction;
    SaveArticleAction: TAction;
    ImageDialog: TOpenDialog;

    procedure SelectLocalArticle(ASender: TObject; ARow: Integer);
    procedure VisibilityChanged(ASender: TObject);
    procedure PublishChanged(ASender: TObject);
    procedure ChooseCategory(ASender: TObject);
    procedure EditChanged(ASender: TObject);
    procedure RefreshLocal(ASender: TObject);
    procedure NewCategory(ASender: TObject);
    procedure SaveCategory(ASender: TObject);
    procedure DeleteCategory(ASender: TObject);
    procedure NewArticle(ASender: TObject);
    procedure OpenLocal(ASender: TObject);
    procedure SaveArticle(ASender: TObject);
    procedure DeleteArticle(ASender: TObject);
    procedure TogglePreview(ASender: TObject);
    procedure InsertImage(ASender: TObject);
    procedure UpdateActions(ASender: TObject);
  private
    FOutputPin: IBlogPagePin;
    FGroups: TGroupChecklist;
    FLocal: TBlogLocalView;
    FDraftImages: TArray<TBlogImage>;
    FEditingId, FCategoryId: string;
    FLocalBusy, FLoading, FDirty, FLoaded: Boolean;
    FPreview: TBlogReaderFrame;
    procedure SetPreview(AVisible: Boolean);
    procedure DisplayVisibility(AValue: TBlogVisibility);
    function SelectedArticleId: string;
    function SelectedArticleCategory: string;
    function CanReplaceDraft: Boolean;
    procedure SetDraft(const AArticle: TBlogArticle);
    procedure RequestLocal(AKind: TBlogPinKind; const AId: string = '');
    procedure RefreshLocalView(const AData: TBlogPinData);
    procedure Receive(const AData: ICommData);
  protected
    procedure Loaded; override;
    procedure Resize; override;
  public
    procedure EnterPage(AWorker: TCommWorker);
    procedure LeavePage;
    destructor Destroy; override;
  end;

implementation

uses
  System.UITypes, Daisy.Tables, P2P.Blog.Data, P2P.ChatImageForm;

{$R *.dfm}

{作用：取得编辑器选择的分类。使用位置：正文保存与列表重载。
 实现方法：用编辑器的独立下拉框定位分类主键。写入时间：2026-12-01 16:34。}
function TBlogWriterFrame.SelectedArticleCategory: string;
begin
  Result := '';
  if (ArticleCategory.ItemIndex >= 0) and (ArticleCategory.ItemIndex < Length(FLocal.Categories)) then
    Result := FLocal.Categories[ArticleCategory.ItemIndex].Id;
end;

{作用：保护未保存的稿件。使用位置：新建或打开另一篇文章。
 实现方法：有改动时请用户确认放弃。写入时间：2026-12-01 16:34。}
function TBlogWriterFrame.CanReplaceDraft: Boolean;
begin
  Result := not FDirty or
    (MessageDlg('放弃当前文章未保存的修改？', mtConfirmation, [mbYes, mbNo], 0) = mrYes);
end;

{作用：载入稿件到编辑器。使用位置：新建、打开和保存返回。
 实现方法：填充正文、标题和图片，按持久化 ID 选择分类。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.SetDraft(const AArticle: TBlogArticle);
var
  AIndex: Integer;
begin
  FLoading := True;
  try
    SetPreview(False);
    FEditingId := AArticle.Summary.Id;
    FDraftImages := AArticle.Images;
    ArticleTitle.Text := AArticle.Summary.Title;
    Editor.Text := AArticle.Markdown;
    ArticleCategory.ItemIndex := -1;
    for AIndex := 0 to High(FLocal.Categories) do
      if FLocal.Categories[AIndex].Id = AArticle.Summary.CategoryId then
        ArticleCategory.ItemIndex := AIndex;
    if (ArticleCategory.ItemIndex < 0) and (Length(FLocal.Categories) = 1) then
      ArticleCategory.ItemIndex := 0;
    FDirty := False;
  finally
    FLoading := False;
  end;
end;

{作用：发出本机管理请求。使用位置：写作和订阅者管理动作。
 实现方法：构造值数据，临时冻结编辑区域直到数据库返回。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.RequestLocal(AKind: TBlogPinKind; const AId: string);
var
  AUpdate: TBlogPinData;
  AData: ICommData;
begin
  if FLocalBusy or not Assigned(FOutputPin) then
    Exit;
  AUpdate := TBlogPinData.Create;
  AData := AUpdate;
  AUpdate.Kind := AKind;
  AUpdate.Id := AId;
  if AKind = blSaveCategory then
  begin
    AUpdate.Category.Id := FCategoryId;
    AUpdate.Category.Name := CategoryName.Text;
    if FCategoryId = BLOG_PRIVATE_ID then
      Exit;
    if not PublishCheck.Checked then
      AUpdate.Category.Visibility := bvPrivate
    else
      case CategoryVisibility.Value of
        grPublic: AUpdate.Category.Visibility := bvEveryone;
        grFriends: AUpdate.Category.Visibility := bvAuthenticatedFriends;
        grGroups: AUpdate.Category.Visibility := bvAccessGroups;
      else
        StatusLine.Caption := '请选择对外发布的范围';
        Exit;
      end;
    if AUpdate.Category.Visibility = bvAccessGroups then
    begin
      AUpdate.Category.GroupIds := FGroups.CheckedIds;
      if Length(AUpdate.Category.GroupIds) = 0 then
      begin
        StatusLine.Caption := '请至少勾选一个好友分组，再保存分类。';
        Exit;
      end;
    end;
  end;
  if AKind = blSaveArticle then
  begin
    AUpdate.Article.Summary.Id := FEditingId;
    AUpdate.Article.Summary.Title := ArticleTitle.Text;
    AUpdate.Article.Summary.CategoryId := SelectedArticleCategory;
    AUpdate.Article.Markdown := Editor.Text;
    AUpdate.Article.Images := FDraftImages;
  end;
  FLocalBusy := True;
  CategoryPanel.Enabled := False;
  ArticleTitle.Enabled := False;
  ArticleCategory.Enabled := False;
  Editor.ReadOnly := True;
  StatusLine.Caption := '正在读取或保存本机 Blog…';
  FOutputPin.Receive(AData);
end;

{作用：刷新本机列表和在线 Peer。使用位置：本机 PIN 结果。
 实现方法：按 GUID 重新选择并保留未保存的作者稿件。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.RefreshLocalView(const AData: TBlogPinData);
var
  ACategoryId: string;
  AIndex: Integer;
  AArticle: TBlogSummary;
  ARow: TDaisyTableRow;
begin
  ACategoryId := SelectedArticleCategory;
  FLocal := AData.LocalView;
  FLoading := True;
  try
    CategoryList.Items.Clear;
    ArticleCategory.Items.Clear;
    for AIndex := 0 to High(FLocal.Categories) do
    begin
      CategoryList.Items.Add(FLocal.Categories[AIndex].Name);
      ArticleCategory.Items.Add(FLocal.Categories[AIndex].Name);
      if FLocal.Categories[AIndex].Id = FCategoryId then
        CategoryList.ItemIndex := AIndex;
      if FLocal.Categories[AIndex].Id = ACategoryId then
        ArticleCategory.ItemIndex := AIndex;
    end;
    if (ArticleCategory.ItemIndex < 0) and (Length(FLocal.Categories) = 1) then
      ArticleCategory.ItemIndex := 0;
    LocalArticles.Rows.BeginUpdate;
    try
      LocalArticles.Rows.Clear;
      for AArticle in FLocal.Articles do
      begin
        ARow := LocalArticles.Rows.Add;
        ARow.Cells.Add(AArticle.Title);
        ARow.Cells.Add(AArticle.CategoryName);
        ARow.Active := AArticle.Id = FEditingId;
      end;
    finally
      LocalArticles.Rows.EndUpdate;
    end;
  finally
    FLoading := False;
  end;
end;

{作用：重置分类编辑控件。使用位置：新分类和删除后的刷新。
 实现方法：清空名称及分类标识，默认选为私密。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.NewCategory(ASender: TObject);
begin
  FGroups.Select(nil);
  FCategoryId := '';
  CategoryList.ItemIndex := -1;
  CategoryName.Clear;
  DisplayVisibility(bvPrivate);
end;

{作用：适配分类授权区。使用位置：写作页尺寸变化。
 实现方法：宽窗口并排显示，窄窗口把名单放在可见性下方。写入时间：2026-12-30 00:57。}
procedure TBlogWriterFrame.Resize;
begin
  inherited;
  if Assigned(GroupPanel) and not (csLoading in ComponentState) then
    VisibilityChanged(nil);
end;

{作用：显示分类授权区。使用位置：切换可见性、刷新候选及调整宽度。
 实现方法：按当前范围展开分组表，不改变其他范围的草稿。写入时间：2026-12-30 00:57。}
procedure TBlogWriterFrame.VisibilityChanged(ASender: TObject);
var
  AHeight: Integer;
begin
  if not Assigned(GroupPanel) then
    Exit;
  if ASender = CategoryVisibility then
    PublishCheck.Checked := True;
  GroupPanel.Visible := CategoryVisibility.Value = grGroups;
  AHeight := ScaleValue(116);
  if GroupPanel.Visible then
  begin
    if GroupRows.Rows.Count = 0 then
      GroupHint.Caption := '请先在主控「联系人 → 好友分组」创建分组'
    else
      GroupHint.Caption := '勾选后保存分类，任一组均可阅读';
    if ClientWidth >= ScaleValue(744) then
      GroupPanel.SetBounds(ScaleValue(464), ScaleValue(6), ClientWidth - ScaleValue(474), ScaleValue(104))
    else
    begin
      GroupPanel.SetBounds(ScaleValue(10), AHeight, ClientWidth - ScaleValue(20), ScaleValue(104));
      Inc(AHeight, ScaleValue(110));
    end;
  end;
  CategoryPanel.Height := AHeight;
end;

{作用：切换发布状态。使用位置：普通分类对外发布复选框。
 实现方法：取消发布清空范围，勾选本身不授予访问权限。写入时间：2026-12-30 01:33。}
procedure TBlogWriterFrame.PublishChanged(ASender: TObject);
begin
  if not PublishCheck.Checked then
    CategoryVisibility.Value := grUnset;
  VisibilityChanged(nil);
  if PublishCheck.Checked and (CategoryVisibility.Value = grUnset) then
    StatusLine.Caption := '请选择对外发布的范围'
  else
    StatusLine.Caption := '';
end;

{作用：回显分类发布状态。使用位置：切换分类和新建。
 实现方法：按数据库范围设置单选项，固定私密分类不提供授权操作。写入时间：2026-12-30 01:33。}
procedure TBlogWriterFrame.DisplayVisibility(AValue: TBlogVisibility);
var
  APrivate: Boolean;
begin
  APrivate := FCategoryId = BLOG_PRIVATE_ID;
  CategoryName.ReadOnly := APrivate;
  PrivateNote.Visible := APrivate;
  PublishCheck.Visible := not APrivate;
  CategoryVisibility.Visible := not APrivate;
  if APrivate then
    AValue := bvPrivate;
  case AValue of
    bvEveryone: CategoryVisibility.Value := grPublic;
    bvAuthenticatedFriends: CategoryVisibility.Value := grFriends;
    bvAccessGroups: CategoryVisibility.Value := grGroups;
  else
    CategoryVisibility.Value := grUnset;
  end;
  PublishCheck.Checked := AValue <> bvPrivate;
  VisibilityChanged(nil);
end;

{作用：读取选中的分类属性。使用位置：分类下拉框。
 实现方法：按行读取本机分类快照及公开状态。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.ChooseCategory(ASender: TObject);
var
  ACategory: TBlogCategory;
begin
  if FLoading or (CategoryList.ItemIndex < 0) then
    Exit;
  ACategory := FLocal.Categories[CategoryList.ItemIndex];
  FCategoryId := ACategory.Id;
  FGroups.Select(ACategory.GroupIds);
  CategoryName.Text := ACategory.Name;
  DisplayVisibility(ACategory.Visibility);
end;

{作用：标记正文有未保存更改。使用位置：编辑器、标题和分类控件。
 实现方法：载入稿件期间跳过 OnChange。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.EditChanged(ASender: TObject);
begin
  if not FLoading then
    FDirty := True;
end;

{作用：切换草稿显示方式。使用位置：写作页预览动作。
 实现方法：根据阅读器是否存在切换模式。写入时间：2026-12-11 23:46。}
procedure TBlogWriterFrame.TogglePreview(ASender: TObject);
begin
  SetPreview(not Assigned(FPreview));
end;

{作用：原位预览当前稿件。使用位置：预览动作及载入稿件。
 实现方法：将正文和附件交给阅读页，保留原编辑控件及其选择。写入时间：2026-12-11 23:46。}
procedure TBlogWriterFrame.SetPreview(AVisible: Boolean);
var
  AArticle: TBlogArticle;
begin
  if AVisible = Assigned(FPreview) then
    Exit;
  if AVisible then
  begin
    try
      AArticle.Markdown := Editor.Text;
      AArticle.Images := FDraftImages;
      FPreview := TBlogReaderFrame.Create(AuthorEditor);
      FPreview.Parent := AuthorEditor;
      FPreview.Align := alClient;
      FPreview.ShowArticle(AArticle);
    except
      on AError: Exception do
      begin
        FreeAndNil(FPreview);
        StatusLine.Caption := '预览失败：' + AError.Message;
        Exit;
      end;
    end;
    Editor.Hide;
    PreviewAction.Caption := '返回编辑';
    PreviewAction.Hint := '返回 Markdown 源文继续编辑';
  end
  else
  begin
    FreeAndNil(FPreview);
    Editor.Show;
    PreviewAction.Caption := '预览';
    PreviewAction.Hint := '预览当前草稿的 Markdown 排版和插图';
    if not FLoading and Editor.CanFocus then
      Editor.SetFocus;
  end;
  UpdateActions(InsertImageAction);
end;

{作用：插入本机图片到 Markdown。使用位置：插入图片动作。
 实现方法：调用聊天图片标准化并插入专用 URL，移除稿件未使用的图。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.InsertImage(ASender: TObject);
var
  AImage: TBlogImage;
  AReferences: TArray<string>;
  AExisting: TBlogImage;
  AReferenced: string;
  AKeep: TArray<TBlogImage>;
begin
  try
    AReferences := BlogImageReferences(Editor.Text);
    if Length(AReferences) >= BLOG_MAX_IMAGES then
      raise EArgumentException.Create('一篇文章最多嵌入 8 张图片');
    if not ImageDialog.Execute then
      Exit;
    AImage.Id := NewBlogId;
    AImage.Data := ReadChatImageFile(ImageDialog.FileName, True);
    AKeep := nil;
    for AExisting in FDraftImages do
      for AReferenced in AReferences do
        if AExisting.Id = AReferenced then
        begin
          AKeep := AKeep + [AExisting];
          Break;
        end;
    FDraftImages := AKeep + [AImage];
    Editor.SelText := sLineBreak + '![图片](' + BLOG_IMAGE_URL + AImage.Id + ')' + sLineBreak;
    FDirty := True;
    if Editor.CanFocus then
      Editor.SetFocus;
  except
    on AError: Exception do
      StatusLine.Caption := AError.Message;
  end;
end;

{作用：刷新本机 Blog。使用位置：写作和管理动作。
 实现方法：经 PIN 请求本机分类、文章、订阅者及在线 Peer。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.RefreshLocal(ASender: TObject);
begin
  RequestLocal(blRefresh);
end;

{作用：保存分类项。使用位置：保存分类动作。
 实现方法：使用编辑中的分类 ID、名称及公开状态。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.SaveCategory(ASender: TObject);
begin
  RequestLocal(blSaveCategory);
end;

{作用：删除选定分类。使用位置：删除分类动作。
 实现方法：确认后请求删除，非空保护由存储层执行。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.DeleteCategory(ASender: TObject);
begin
  if (FCategoryId <> '') and
    (MessageDlg('删除选定分类？', mtConfirmation, [mbYes, mbNo], 0) = mrYes) then
    RequestLocal(blDeleteCategory, FCategoryId);
end;

{作用：新建 Markdown 稿件。使用位置：新文章动作。
 实现方法：确认是否放弃现有修改后清空编辑器。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.NewArticle(ASender: TObject);
begin
  if CanReplaceDraft then
    SetDraft(Default(TBlogArticle));
end;

{作用：编辑选定文章。使用位置：编辑选中动作。
 实现方法：确认草稿处理后按文章 ID 读取正文和附件。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.OpenLocal(ASender: TObject);
begin
  if (SelectedArticleId <> '') and CanReplaceDraft then
    RequestLocal(blOpen, SelectedArticleId);
end;

{作用：保存当前 Markdown 文章。使用位置：保存文章动作。
 实现方法：将标题、所选分类、正文和图片交给 Firebird。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.SaveArticle(ASender: TObject);
begin
  RequestLocal(blSaveArticle);
end;

{作用：删除选定文章。使用位置：删除文章动作。
 实现方法：确认删除并提交文章 ID。写入时间：2026-12-01 16:34。}
procedure TBlogWriterFrame.DeleteArticle(ASender: TObject);
begin
  if (SelectedArticleId <> '') and
    (MessageDlg('删除选定文章及图片？', mtConfirmation, [mbYes, mbNo], 0) = mrYes) then
    RequestLocal(blDeleteArticle, SelectedArticleId);
end;

{作用：更新写作操作。使用位置：写作页 Action。
 实现方法：按编辑状态和当前选择启用对应动作。}
procedure TBlogWriterFrame.UpdateActions(ASender: TObject);
var
  AAction: TAction;
  AEnabled: Boolean;
begin
  AAction := ASender as TAction;
  AEnabled := not FLocalBusy and (Assigned(FOutputPin) or (AAction = PreviewAction));
  if AEnabled then
    if AAction = InsertImageAction then
      AEnabled := not Assigned(FPreview)
    else if (AAction = OpenLocalAction) or (AAction = DeleteArticleAction) then
      AEnabled := SelectedArticleId <> ''
    else if AAction = DeleteCategoryAction then
      AEnabled := (FCategoryId <> '') and (FCategoryId <> BLOG_PRIVATE_ID)
    else if AAction = SaveCategoryAction then
      AEnabled := (FCategoryId <> BLOG_PRIVATE_ID) and (Trim(CategoryName.Text) <> '') and
        (not PublishCheck.Checked or (CategoryVisibility.Value <> grUnset))
    else if AAction = SaveArticleAction then
      AEnabled := (SelectedArticleCategory <> '') and (Trim(ArticleTitle.Text) <> '');
  AAction.Enabled := AEnabled;
end;

{作用：更新写作页。使用位置：本机 Blog 应答。
 实现方法：恢复编辑控件，刷新列表，并应用已完成的稿件操作。}
procedure TBlogWriterFrame.Receive(const AData: ICommData);
var
  AUpdate: TBlogPinData;
  ASelected: TArray<string>;
begin
  AUpdate := AData as TBlogPinData;
  FLocalBusy := False;
  CategoryPanel.Enabled := True;
  ArticleTitle.Enabled := True;
  ArticleCategory.Enabled := True;
  Editor.ReadOnly := False;
  StatusLine.Caption := AUpdate.ErrorText;
  if AUpdate.ErrorText <> '' then
    Exit;
  if AUpdate.Kind in [blRefresh, blPickGroups] then
  begin
    ASelected := FGroups.CheckedIds;
    FGroups.Load(GroupRows, AUpdate.Groups);
    FGroups.Select(ASelected);
    VisibilityChanged(nil);
    if AUpdate.Kind = blPickGroups then
      Exit;
  end;
  FLoaded := True;
  if AUpdate.Kind = blSaveCategory then
    FCategoryId := AUpdate.Category.Id
  else if AUpdate.Kind = blDeleteCategory then
    NewCategory(Self);
  RefreshLocalView(AUpdate);
  if AUpdate.Kind = blSaveCategory then
    ChooseCategory(Self);
  if AUpdate.Kind in [blOpen, blSaveArticle] then
    SetDraft(AUpdate.Article)
  else if (AUpdate.Kind = blDeleteArticle) and (AUpdate.Id = FEditingId) then
    SetDraft(Default(TBlogArticle));
  if AUpdate.Kind in [blSaveArticle, blSaveCategory] then
    StatusLine.Caption := '已保存';
end;

{作用：进入本机写作。使用位置：Blog 导航。
 实现方法：首次加载作者数据，后续进入沿用已有草稿。}
procedure TBlogWriterFrame.EnterPage(AWorker: TCommWorker);
begin
  if not Assigned(FOutputPin) then
    FOutputPin := ConnectBlogPin(AWorker, Receive);
  if not FLoaded then
    RefreshLocal(Self)
  else
    RequestLocal(blPickGroups);
  if Editor.Showing and Editor.CanFocus then
    Editor.SetFocus;
end;

{作用：离开本机写作。使用位置：Blog 导航。
 实现方法：保留编辑状态以便返回。}
procedure TBlogWriterFrame.LeavePage;
begin
end;

{作用：断开写作页应答入口。使用位置：窗体销毁。}
destructor TBlogWriterFrame.Destroy;
begin
  if Assigned(FOutputPin) then
    FOutputPin.Disconnect;
  inherited;
end;

{作用：定位当前选中的本机文章。使用位置：编辑、删除和动作状态检查。}
function TBlogWriterFrame.SelectedArticleId: string;
var
  AIndex: Integer;
begin
  Result := '';
  for AIndex := 0 to High(FLocal.Articles) do
    if LocalArticles.Rows[AIndex].Active then
      Exit(FLocal.Articles[AIndex].Id);
end;

{作用：标记唯一选中的本机文章。使用位置：目录行点击。}
procedure TBlogWriterFrame.SelectLocalArticle(ASender: TObject; ARow: Integer);
var
  AIndex: Integer;
begin
  if (ARow < 0) or (ARow >= LocalArticles.Rows.Count) then
    Exit;
  LocalArticles.Rows.BeginUpdate;
  try
    for AIndex := 0 to LocalArticles.Rows.Count - 1 do
      LocalArticles.Rows[AIndex].Active := AIndex = ARow;
  finally
    LocalArticles.Rows.EndUpdate;
  end;
end;

{作用：初始化目录。使用位置：窗口加载。
 实现方法：运行期清掉 DaisyUI 默认的示例行。}
procedure TBlogWriterFrame.Loaded;
begin
  inherited;
  if not (csDesigning in ComponentState) then
  begin
    LocalArticles.Rows.Clear;
    GroupRows.Rows.Clear;
    CategoryVisibility.OnChange := VisibilityChanged;
  end;
end;

initialization
  System.Classes.RegisterClass(TBlogWriterFrame);

end.
