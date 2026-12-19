unit P2P.Blog.Store;

interface

uses
  System.SysUtils, FireDAC.Comp.Client, P2P.Blog.Intf;

type
  TBlogStore = class
  private
    FConnection: TFDConnection;
    FLocalId: string;
    function Query(const ASql: string): TFDQuery;
    function ReadSummary(AQuery: TFDQuery): TBlogSummary;
    function ReadSubscriber(const APeerId: string): TBlogSubscriber;
    procedure BindVisibility(AQuery: TFDQuery; AFriendAllowed: Boolean);
    function CanRead(const APeerId: string): Boolean;
  public
    constructor Create(AConnection: TFDConnection; const ALocalId: string);
    procedure EnsureSchema;
    function ReadLocal: TBlogLocalView;
    function ReadLocalArticle(const AArticleId: string): TBlogArticle;
    function SaveCategory(const ACategory: TBlogCategory): string;
    procedure DeleteCategory(const ACategoryId: string);
    function SaveArticle(const AArticle: TBlogArticle): string;
    procedure DeleteArticle(const AArticleId: string);
    procedure SetBlocked(const APeerId: string; ABlocked: Boolean);
    function Probe(const APeerId: string): TBlogStatus;
    function Subscribe(const APeerId: string; ASubscribe: Boolean): TBlogStatus;
    function ListArticles(const APeerId: string; AOffset: Integer;
      AFriendAllowed: Boolean = False): TBlogPage;
    function OpenArticle(const APeerId, AArticleId: string;
      AFriendAllowed: Boolean = False): TBlogArticleInfo;
    function ReadChunk(const APeerId, AArticleId, ARevisionId, AImageId: string;
      AOffset: Integer; AFriendAllowed: Boolean = False): string;
    function Execute(const ARequest: TBlogQuery;
      AFriendAllowed: Boolean = False): TBlogReply;
  end;

implementation

uses
  System.Classes, System.NetEncoding, System.Generics.Collections, Data.DB, FireDAC.Stan.Param,
  P2P.Blog.Data, P2P.Protocol;

const
  ARTICLE_COLUMNS = 'A.ARTICLE_ID, A.CATEGORY_ID, C.CATEGORY_NAME, A.TITLE';
  ARTICLE_SOURCE = ' from BLOG_ARTICLE A join BLOG_CATEGORY C on C.CATEGORY_ID = A.CATEGORY_ID';
  CATEGORY_VISIBILITY = 'coalesce(C.VISIBILITY, case when C.IS_PUBLIC then 1 else 0 end)';
  ARTICLE_VISIBLE = CATEGORY_VISIBILITY + ' in (2, :VISIBLE)';
  ARTICLE_ORDER = ' order by A.UPDATED_AT desc, A.ARTICLE_ID desc';

{作用：绑定本机 Blog 存储。使用位置：应用初始化。
 实现方法：借用通讯所有者的 Firebird 连接并记住本机标识。写入时间：2026-12-01 16:34。}
constructor TBlogStore.Create(AConnection: TFDConnection; const ALocalId: string);
begin
  inherited Create;
  FConnection := AConnection;
  FLocalId := ALocalId;
end;

{作用：为新旧数据库安装 Blog 模式。使用位置：应用初始化。
 实现方法：为新库创建四张表和分页索引，为旧分类表补可见性字段。写入时间：2026-12-01 16:34。}
procedure TBlogStore.EnsureSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''BLOG_CATEGORY''') <> 0 then
  begin
    if FConnection.ExecSQLScalar('select count(*) from rdb$relation_fields ' +
      'where rdb$relation_name = ''BLOG_CATEGORY'' and rdb$field_name = ''VISIBILITY''') = 0 then
      FConnection.ExecSQL('alter table BLOG_CATEGORY add VISIBILITY smallint');
    Exit;
  end;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('create table BLOG_CATEGORY (CATEGORY_ID varchar(38) not null primary key, ' +
      'CATEGORY_NAME varchar(80) character set UTF8 not null unique, ' +
      'IS_PUBLIC boolean not null, VISIBILITY smallint)');
    FConnection.ExecSQL('create table BLOG_ARTICLE (ARTICLE_ID varchar(38) not null primary key, ' +
      'CATEGORY_ID varchar(38) not null references BLOG_CATEGORY (CATEGORY_ID), ' +
      'TITLE varchar(160) character set UTF8 not null, ' +
      'MARKDOWN_BODY blob sub_type text character set UTF8 not null, ' +
      'REVISION_ID varchar(38) not null, ' +
      'UPDATED_AT timestamp not null)');
    FConnection.ExecSQL('create descending index BLOG_ARTICLE_ORDER on BLOG_ARTICLE (UPDATED_AT, ' +
      'ARTICLE_ID)');
    FConnection.ExecSQL('create table BLOG_IMAGE (ARTICLE_ID varchar(38) not null references BLOG_ARTICLE (ARTICLE_ID) on delete cascade, ' +
      'IMAGE_ID varchar(38) not null, ' +
      'IMAGE_DATA blob sub_type binary not null, ' +
      'primary key (ARTICLE_ID, ' +
      'IMAGE_ID))');
    FConnection.ExecSQL('create table BLOG_SUBSCRIBER (PEER_ID varchar(38) not null primary key, ' +
      'IS_SUBSCRIBED boolean not null, ' +
      'IS_BLOCKED boolean not null)');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：准备 Blog 查询。使用位置：存储各入口。
 实现方法：创建连接绑定的临时 FireDAC 查询。写入时间：2026-12-01 16:34。}
function TBlogStore.Query(const ASql: string): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  try
    Result.Connection := FConnection;
    Result.SQL.Text := ASql;
  except
    Result.Free;
    raise;
  end;
end;

{作用：读取文章摘要字段。使用位置：本机和公开文章查询。
 实现方法：按共同字段顺序提取主键、分类及标题。写入时间：2026-12-01 16:34。}
function TBlogStore.ReadSummary(AQuery: TFDQuery): TBlogSummary;
begin
  Result.Id := AQuery.Fields[0].AsString;
  Result.CategoryId := AQuery.Fields[1].AsString;
  Result.CategoryName := AQuery.Fields[2].AsString;
  Result.Title := AQuery.Fields[3].AsString;
end;

{作用：加载作者的管理视图。使用位置：本机 Blog 窗口。
 实现方法：读取分类列表、文章摘要和订阅者状态三份数据。写入时间：2026-12-01 16:34。}
function TBlogStore.ReadLocal: TBlogLocalView;
var
  AQuery: TFDQuery;
  ACategory: TBlogCategory;
  ASubscriber: TBlogSubscriber;
  AArticles: TList<TBlogSummary>;
begin
  Result := Default(TBlogLocalView);
  AQuery := Query('select CATEGORY_ID, CATEGORY_NAME, ' + CATEGORY_VISIBILITY +
    ' from BLOG_CATEGORY C order by CATEGORY_NAME');
  try
    AQuery.Open;
    while not AQuery.Eof do
    begin
      ACategory.Id := AQuery.Fields[0].AsString;
      ACategory.Name := AQuery.Fields[1].AsString;
      ACategory.Visibility := bvPrivate;
      if AQuery.Fields[2].AsInteger in [Ord(bvAuthenticatedFriends), Ord(bvEveryone)] then
        ACategory.Visibility := TBlogVisibility(AQuery.Fields[2].AsInteger);
      Result.Categories := Result.Categories + [ACategory];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
  AQuery := Query('select ' + ARTICLE_COLUMNS + ARTICLE_SOURCE + ARTICLE_ORDER);
  try
    AArticles := TList<TBlogSummary>.Create;
    try
      AQuery.Open;
      while not AQuery.Eof do
      begin
        AArticles.Add(ReadSummary(AQuery));
        AQuery.Next;
      end;
      Result.Articles := AArticles.ToArray;
    finally
      AArticles.Free;
    end;
  finally
    AQuery.Free;
  end;
  AQuery := Query('select PEER_ID, IS_SUBSCRIBED, IS_BLOCKED from BLOG_SUBSCRIBER order by PEER_ID');
  try
    AQuery.Open;
    while not AQuery.Eof do
    begin
      ASubscriber.PeerId := AQuery.Fields[0].AsString;
      ASubscriber.Subscribed := AQuery.Fields[1].AsBoolean;
      ASubscriber.Blocked := AQuery.Fields[2].AsBoolean;
      Result.Subscribers := Result.Subscribers + [ASubscriber];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：打开本机文章及图片。使用位置：作者编辑和预览。
 实现方法：根据文章 ID 读取全文和本文章的图片。写入时间：2026-12-01 16:34。}
function TBlogStore.ReadLocalArticle(const AArticleId: string): TBlogArticle;
var
  AQuery: TFDQuery;
  AImage: TBlogImage;
begin
  Result := Default(TBlogArticle);
  AQuery := Query('select ' + ARTICLE_COLUMNS + ', A.MARKDOWN_BODY' +
    ARTICLE_SOURCE + ' where A.ARTICLE_ID = :ID');
  try
    AQuery.ParamByName('ID').AsString := BlogId(AArticleId);
    AQuery.Open;
    if AQuery.Eof then
      raise EArgumentException.Create('文章已不存在');
    Result.Summary := ReadSummary(AQuery);
    Result.Markdown := AQuery.Fields[4].AsString;
  finally
    AQuery.Free;
  end;
  AQuery := Query('select IMAGE_ID, IMAGE_DATA from BLOG_IMAGE where ARTICLE_ID = :ID');
  try
    AQuery.ParamByName('ID').AsString := Result.Summary.Id;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AImage.Id := AQuery.Fields[0].AsString;
      AImage.Data := AQuery.Fields[1].AsBytes;
      Result.Images := Result.Images + [AImage];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：新增或修改平级分类。使用位置：作者分类表单。
 实现方法：验证名称后按 GUID 写入名称和公开状态。写入时间：2026-12-01 16:34。}
function TBlogStore.SaveCategory(const ACategory: TBlogCategory): string;
var
  AName: string;
begin
  AName := Trim(ACategory.Name);
  if not ValidBlogLabel(AName, BLOG_MAX_CATEGORY) then
    raise EArgumentException.Create('请输入有效的分类名称（最多 80 字）');
  Result := BlogId(ACategory.Id);
  if ACategory.Id = '' then
    Result := NewBlogId
  else if Result = '' then
    raise EArgumentException.Create('分类 ID 无效');
  FConnection.ExecSQL('update or insert into BLOG_CATEGORY (CATEGORY_ID, CATEGORY_NAME, IS_PUBLIC, VISIBILITY) ' +
    'values (:ID, :NAME, :PUBLIC, :VISIBLE) matching (CATEGORY_ID)',
    [Result, AName, ACategory.Visibility = bvEveryone, Ord(ACategory.Visibility)]);
end;

{作用：删除空分类。使用位置：作者分类动作。
 实现方法：先检查文章引用，再删除选定分类。写入时间：2026-12-01 16:34。}
procedure TBlogStore.DeleteCategory(const ACategoryId: string);
var
  AId: string;
begin
  AId := BlogId(ACategoryId);
  if AId = '' then
    raise EArgumentException.Create('分类 ID 无效');
  if FConnection.ExecSQLScalar('select count(*) from BLOG_ARTICLE where CATEGORY_ID = :ID',
    [AId]) <> 0 then
    raise EArgumentException.Create('请先将此分类中的文章移到其他分类，或删除文章');
  FConnection.ExecSQL('delete from BLOG_CATEGORY where CATEGORY_ID = :ID', [AId]);
end;

{作用：保存文章、修订和嵌入图。使用位置：作者保存。
 实现方法：过滤失去引用的图，在同一事务写入文章及引用的图。写入时间：2026-12-01 16:34。}
function TBlogStore.SaveArticle(const AArticle: TBlogArticle): string;
var
  ATitle, ACategoryId, ARevision, AImageId: string;
  AImage: TBlogImage;
  AImages: TDictionary<string, TBytes>;
  AReferences: TArray<string>;
  AQuery: TFDQuery;
  AStream: TBytesStream;
begin
  ATitle := Trim(AArticle.Summary.Title);
  ACategoryId := BlogId(AArticle.Summary.CategoryId);
  if not ValidBlogLabel(ATitle, BLOG_MAX_TITLE) or (ACategoryId = '') then
    raise EArgumentException.Create('请选择分类并输入有效的标题（最多 160 字）');
  if (Trim(AArticle.Markdown) = '') or
    (TEncoding.UTF8.GetByteCount(AArticle.Markdown) > BLOG_MAX_BODY_BYTES) then
    raise EArgumentException.Create('请输入正文，Markdown 最大 256 KiB');
  Result := BlogId(AArticle.Summary.Id);
  if AArticle.Summary.Id = '' then
    Result := NewBlogId
  else if Result = '' then
    raise EArgumentException.Create('文章 ID 无效');
  ARevision := NewBlogId;
  AReferences := BlogImageReferences(AArticle.Markdown);
  AImages := TDictionary<string, TBytes>.Create;
  try
    for AImage in AArticle.Images do
      AImages.AddOrSetValue(AImage.Id, AImage.Data);
    for AImageId in AReferences do
      if not AImages.ContainsKey(AImageId) or not IsChatJpeg(AImages[AImageId]) then
        raise EArgumentException.Create('图片无效或未添加，请重新插入图片');
    FConnection.StartTransaction;
    try
      AQuery := Query('update or insert into BLOG_ARTICLE ' +
        '(ARTICLE_ID, CATEGORY_ID, TITLE, MARKDOWN_BODY, REVISION_ID, UPDATED_AT) ' +
        'values (:ID, :CATEGORY, :TITLE, :BODY, :REVISION, current_timestamp) matching (ARTICLE_ID)');
      try
        AQuery.ParamByName('ID').AsString := Result;
        AQuery.ParamByName('CATEGORY').AsString := ACategoryId;
        AQuery.ParamByName('TITLE').AsWideString := ATitle;
        AQuery.ParamByName('BODY').AsWideMemo := AArticle.Markdown;
        AQuery.ParamByName('REVISION').AsString := ARevision;
        AQuery.ExecSQL;
      finally
        AQuery.Free;
      end;
      FConnection.ExecSQL('delete from BLOG_IMAGE where ARTICLE_ID = :ID', [Result]);
      AQuery := Query('insert into BLOG_IMAGE (ARTICLE_ID, IMAGE_ID, IMAGE_DATA) values (:ID, :IMAGE, :DATA)');
      try
        for AImageId in AReferences do
        begin
          AQuery.ParamByName('ID').AsString := Result;
          AQuery.ParamByName('IMAGE').AsString := AImageId;
          AStream := TBytesStream.Create(AImages[AImageId]);
          try
            AQuery.ParamByName('DATA').LoadFromStream(AStream, ftBlob);
          finally
            AStream.Free;
          end;
          AQuery.ExecSQL;
        end;
      finally
        AQuery.Free;
      end;
      FConnection.Commit;
    except
      FConnection.Rollback;
      raise;
    end;
  finally
    AImages.Free;
  end;
end;

{作用：删除指定文章。使用位置：作者删除动作。
 实现方法：按文章 GUID 删除，数据库级联清除图片。写入时间：2026-12-01 16:34。}
procedure TBlogStore.DeleteArticle(const AArticleId: string);
var
  AId: string;
begin
  AId := BlogId(AArticleId);
  if AId = '' then
    raise EArgumentException.Create('文章 ID 无效');
  FConnection.ExecSQL('delete from BLOG_ARTICLE where ARTICLE_ID = :ID', [AId]);
end;

{作用：取得指定 Peer 的订阅状态。使用位置：本机管理及远端权限判断。
 实现方法：按规范化 Peer ID 读取订阅和屏蔽默认值。写入时间：2026-12-01 16:34。}
function TBlogStore.ReadSubscriber(const APeerId: string): TBlogSubscriber;
var
  AQuery: TFDQuery;
begin
  Result := Default(TBlogSubscriber);
  Result.PeerId := BlogId(APeerId);
  if Result.PeerId = '' then
    Exit;
  AQuery := Query('select IS_SUBSCRIBED, IS_BLOCKED from BLOG_SUBSCRIBER where PEER_ID = :ID');
  try
    AQuery.ParamByName('ID').AsString := Result.PeerId;
    AQuery.Open;
    if not AQuery.Eof then
    begin
      Result.Subscribed := AQuery.Fields[0].AsBoolean;
      Result.Blocked := AQuery.Fields[1].AsBoolean;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：切换屏蔽状态。使用位置：订阅者管理。
 实现方法：保留该 Peer 的订阅标志，不存在时可预先屏蔽。写入时间：2026-12-01 16:34。}
procedure TBlogStore.SetBlocked(const APeerId: string; ABlocked: Boolean);
var
  ARow: TBlogSubscriber;
begin
  ARow := ReadSubscriber(APeerId);
  if (ARow.PeerId = '') or (ARow.PeerId = FLocalId) then
    raise EArgumentException.Create('请输入其他 Peer 的有效 ID（含大括号）');
  FConnection.ExecSQL('update or insert into BLOG_SUBSCRIBER ' +
    '(PEER_ID, IS_SUBSCRIBED, IS_BLOCKED) values (:ID, :SUB, :BLOCKED) matching (PEER_ID)',
    [ARow.PeerId, ARow.Subscribed, ABlocked]);
end;

{作用：查询 Blog 是否存在及请求方状态。使用位置：BlogProbe 及订阅结果。
 实现方法：分类存在即建有 Blog，只返回请求方自己的标志。写入时间：2026-12-01 16:34。}
function TBlogStore.Probe(const APeerId: string): TBlogStatus;
var
  ARow: TBlogSubscriber;
begin
  ARow := ReadSubscriber(APeerId);
  Result.HasBlog := FConnection.ExecSQLScalar('select count(*) from BLOG_CATEGORY') > 0;
  Result.Subscribed := ARow.Subscribed;
  Result.Blocked := ARow.Blocked;
end;

{作用：更新请求方自己的订阅。使用位置：BlogSubscribe。
 实现方法：只给未屏蔽的来源修改订阅标志。写入时间：2026-12-01 16:34。}
function TBlogStore.Subscribe(const APeerId: string; ASubscribe: Boolean): TBlogStatus;
var
  AId: string;
begin
  AId := BlogId(APeerId);
  Result := Probe(AId);
  if (AId = '') or (AId = FLocalId) or not Result.HasBlog or Result.Blocked or
    (Result.Subscribed = ASubscribe) then
    Exit;
  FConnection.ExecSQL('update or insert into BLOG_SUBSCRIBER ' +
    '(PEER_ID, IS_SUBSCRIBED, IS_BLOCKED) values (:ID, :SUB, false) matching (PEER_ID)',
    [AId, ASubscribe]);
  Result.Subscribed := ASubscribe;
end;

{作用：绑定远端可见性参数。使用位置：列表、文章清单和分块查询。
 实现方法：所有请求可匹配公开档，仅通过好友验证的请求可同时匹配好友档。写入时间：2026-12-07 00:52。}
procedure TBlogStore.BindVisibility(AQuery: TFDQuery; AFriendAllowed: Boolean);
begin
  if AFriendAllowed then
    AQuery.ParamByName('VISIBLE').AsInteger := Ord(bvAuthenticatedFriends)
  else
    AQuery.ParamByName('VISIBLE').AsInteger := Ord(bvEveryone);
end;

{作用：判断来源能否读取远端内容。使用位置：远端列表、正文和图片。
 实现方法：通过规范化的会话来源每次回查屏蔽标志。写入时间：2026-12-01 16:34。}
function TBlogStore.CanRead(const APeerId: string): Boolean;
var
  ARow: TBlogSubscriber;
begin
  ARow := ReadSubscriber(APeerId);
  Result := (ARow.PeerId <> '') and not ARow.Blocked;
end;

{作用：分页返回公开标题和分类。使用位置：BlogList。
 实现方法：先查屏蔽，然后稳定排序并限制每页结果数。写入时间：2026-12-01 16:34。}
function TBlogStore.ListArticles(const APeerId: string; AOffset: Integer;
  AFriendAllowed: Boolean): TBlogPage;
var
  AQuery: TFDQuery;
begin
  Result := Default(TBlogPage);
  if (AOffset < 0) or not CanRead(APeerId) then
    Exit;
  AQuery := Query('select first ' + IntToStr(BLOG_PAGE_SIZE + 1) + ' skip :OFFSET ' +
    ARTICLE_COLUMNS + ARTICLE_SOURCE + ' where ' + ARTICLE_VISIBLE + ARTICLE_ORDER);
  try
    BindVisibility(AQuery, AFriendAllowed);
    AQuery.ParamByName('OFFSET').AsInteger := AOffset;
    AQuery.Open;
    while not AQuery.Eof and (Length(Result.Articles) < BLOG_PAGE_SIZE) do
    begin
      Result.Articles := Result.Articles + [ReadSummary(AQuery)];
      AQuery.Next;
    end;
    Result.HasMore := not AQuery.Eof;
    Result.Allowed := True;
  finally
    AQuery.Free;
  end;
end;

{作用：返回公开文章的修订和下载清单。使用位置：BlogOpen。
 实现方法：在本机验证来源及分类后返回当前正文和各图片的字节数。写入时间：2026-12-01 16:34。}
function TBlogStore.OpenArticle(const APeerId, AArticleId: string;
  AFriendAllowed: Boolean): TBlogArticleInfo;
var
  AQuery: TFDQuery;
  AImage: TBlogImageInfo;
  AId: string;
begin
  Result := Default(TBlogArticleInfo);
  AId := BlogId(AArticleId);
  if (AId = '') or not CanRead(APeerId) then
    Exit;
  AQuery := Query('select ' + ARTICLE_COLUMNS + ', A.REVISION_ID, octet_length(A.MARKDOWN_BODY)' +
    ARTICLE_SOURCE + ' where A.ARTICLE_ID = :ID and ' + ARTICLE_VISIBLE);
  try
    BindVisibility(AQuery, AFriendAllowed);
    AQuery.ParamByName('ID').AsString := AId;
    AQuery.Open;
    if AQuery.Eof then
      Exit;
    Result.Summary := ReadSummary(AQuery);
    Result.RevisionId := AQuery.Fields[4].AsString;
    Result.BodyBytes := AQuery.Fields[5].AsInteger;
  finally
    AQuery.Free;
  end;
  AQuery := Query('select IMAGE_ID, octet_length(IMAGE_DATA) from BLOG_IMAGE where ARTICLE_ID = :ID');
  try
    AQuery.ParamByName('ID').AsString := AId;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AImage.Id := AQuery.Fields[0].AsString;
      AImage.ByteCount := AQuery.Fields[1].AsInteger;
      Result.Images := Result.Images + [AImage];
      AQuery.Next;
    end;
    Result.Allowed := True;
  finally
    AQuery.Free;
  end;
end;

{作用：返回可见文章的一个分块。使用位置：BlogRead。
 实现方法：复查来源、公开分类、文章修订及图片归属后编码该块。写入时间：2026-12-01 16:34。}
function TBlogStore.ReadChunk(const APeerId, AArticleId, ARevisionId, AImageId: string;
  AOffset: Integer; AFriendAllowed: Boolean): string;
var
  AQuery: TFDQuery;
  AId, ARevision, AImage: string;
  AData: TBytes;
begin
  Result := '';
  AId := BlogId(AArticleId);
  ARevision := BlogId(ARevisionId);
  AImage := BlogId(AImageId);
  if (AId = '') or (ARevision = '') or ((AImageId <> '') and (AImage = '')) or
    (AOffset < 0) or (AOffset >= BLOG_MAX_BODY_BYTES) or not CanRead(APeerId) then
    Exit;
  if AImage = '' then
    AQuery := Query('select A.MARKDOWN_BODY' + ARTICLE_SOURCE +
      ' where A.ARTICLE_ID = :ID and A.REVISION_ID = :REVISION and ' + ARTICLE_VISIBLE)
  else
    AQuery := Query('select I.IMAGE_DATA' + ARTICLE_SOURCE +
      ' join BLOG_IMAGE I on I.ARTICLE_ID = A.ARTICLE_ID' +
      ' where A.ARTICLE_ID = :ID and A.REVISION_ID = :REVISION and I.IMAGE_ID = :IMAGE and ' +
      ARTICLE_VISIBLE);
  try
    BindVisibility(AQuery, AFriendAllowed);
    AQuery.ParamByName('ID').AsString := AId;
    AQuery.ParamByName('REVISION').AsString := ARevision;
    if AImage <> '' then
      AQuery.ParamByName('IMAGE').AsString := AImage;
    AQuery.Open;
    if AQuery.Eof then
      Exit;
    if AImage = '' then
      AData := TEncoding.UTF8.GetBytes(AQuery.Fields[0].AsString)
    else
      AData := AQuery.Fields[0].AsBytes;
    if AOffset < Length(AData) then
      Result := TNetEncoding.Base64String.EncodeBytesToString(Copy(AData, AOffset, BLOG_CHUNK_BYTES));
  finally
    AQuery.Free;
  end;
end;

{作用：执行一个入站 Blog 请求。使用位置：通讯所有者的 Blog 队列。
 实现方法：按类型调用数据库入口，使用请求携带的已核验来源。写入时间：2026-12-01 16:34。}
function TBlogStore.Execute(const ARequest: TBlogQuery;
  AFriendAllowed: Boolean): TBlogReply;
begin
  Result := Default(TBlogReply);
  case ARequest.Kind of
    bqProbe: Result.Status := Probe(ARequest.PeerId);
    bqSubscribe: Result.Status := Subscribe(ARequest.PeerId, ARequest.Subscribe);
    bqList: Result.Page := ListArticles(ARequest.PeerId, ARequest.Offset, AFriendAllowed);
    bqOpen: Result.Info := OpenArticle(ARequest.PeerId, ARequest.ArticleId, AFriendAllowed);
    bqRead: Result.Chunk := ReadChunk(ARequest.PeerId, ARequest.ArticleId,
      ARequest.RevisionId, ARequest.ImageId, ARequest.Offset, AFriendAllowed);
  end;
end;

end.
