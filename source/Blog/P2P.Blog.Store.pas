unit P2P.Blog.Store;

interface

uses
  System.SysUtils, MdNetelLocal, P2P.Blog.Intf, Netel.Accounts;

type
  TResolveSubject = MdNetelLocal.TResolveSubject;

  TBlogStore = class
  private
    FLocal: TMdNetelLocal;
    FLocalId: string;
    FAccounts: TNetelAccounts;
    FResolveSubject: TResolveSubject;
  public
    constructor Create(ALocal: TMdNetelLocal; const ALocalId: string);
    property Accounts: TNetelAccounts write FAccounts;
    property ResolveSubject: TResolveSubject write FResolveSubject;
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
      AProof: UInt64 = 0): TBlogPage;
    function OpenArticle(const APeerId, AArticleId: string;
      AProof: UInt64 = 0): TBlogArticleInfo;
    function ReadChunk(const APeerId, AArticleId, ARevisionId, AImageId: string;
      AOffset: Integer; AProof: UInt64 = 0): string;
    function Execute(const ARequest: TBlogQuery): TBlogReply;
  end;

implementation


{作用：绑定本机 Blog 存储。使用位置：应用初始化。
 实现方法：借用通讯所有者的本机数据模块并记住本机标识。写入时间：2026-12-01 16:34。}
constructor TBlogStore.Create(ALocal: TMdNetelLocal; const ALocalId: string);
begin
  inherited Create;
  FLocal := ALocal;
  FLocalId := ALocalId;
end;

{作用：转交 EnsureBlogSchema 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TBlogStore.EnsureSchema;
begin
  FLocal.EnsureBlogSchema;
end;

{作用：转交 ReadLocal 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.ReadLocal: TBlogLocalView;
begin
  Result := FLocal.ReadLocal;
end;

{作用：转交 ReadLocalArticle 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.ReadLocalArticle(const AArticleId: string): TBlogArticle;
begin
  Result := FLocal.ReadLocalArticle(AArticleId);
end;

{作用：转交 SaveCategory 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.SaveCategory(const ACategory: TBlogCategory): string;
begin
  var AOwner := '';
  if (ACategory.Visibility = bvAccessGroups) and Assigned(FAccounts) then
    AOwner := FAccounts.AccessOwner;
  Result := FLocal.SaveCategory(ACategory, AOwner);
end;

{作用：转交 DeleteCategory 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TBlogStore.DeleteCategory(const ACategoryId: string);
begin
  FLocal.DeleteCategory(ACategoryId);
end;

{作用：转交 SaveArticle 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.SaveArticle(const AArticle: TBlogArticle): string;
begin
  Result := FLocal.SaveArticle(AArticle);
end;

{作用：转交 DeleteArticle 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TBlogStore.DeleteArticle(const AArticleId: string);
begin
  FLocal.DeleteArticle(AArticleId);
end;

{作用：转交 SetBlocked 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TBlogStore.SetBlocked(const APeerId: string; ABlocked: Boolean);
begin
  FLocal.SetBlocked(APeerId, ABlocked, FLocalId);
end;

{作用：转交 Probe 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.Probe(const APeerId: string): TBlogStatus;
begin
  Result := FLocal.Probe(APeerId);
end;

{作用：转交 Subscribe 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.Subscribe(const APeerId: string; ASubscribe: Boolean): TBlogStatus;
begin
  Result := FLocal.Subscribe(APeerId, ASubscribe, FLocalId);
end;

{作用：转交 ListArticles 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.ListArticles(const APeerId: string; AOffset: Integer;
  AProof: UInt64): TBlogPage;
begin
  Result := FLocal.ListArticles(APeerId, AOffset, AProof, FResolveSubject);
end;

{作用：转交 OpenArticle 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.OpenArticle(const APeerId, AArticleId: string;
  AProof: UInt64): TBlogArticleInfo;
begin
  Result := FLocal.OpenArticle(APeerId, AArticleId, AProof, FResolveSubject);
end;

{作用：转交 ReadChunk 请求。使用位置：TBlogStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TBlogStore.ReadChunk(const APeerId, AArticleId, ARevisionId, AImageId: string;
  AOffset: Integer; AProof: UInt64): string;
begin
  Result := FLocal.ReadChunk(APeerId, AArticleId, ARevisionId, AImageId, AOffset, AProof, FResolveSubject);
end;

{作用：执行一个入站 Blog 请求。使用位置：通讯所有者的 Blog 队列。
 实现方法：按类型调用数据库入口，使用请求携带的已核验来源。写入时间：2026-12-01 16:34。}
function TBlogStore.Execute(const ARequest: TBlogQuery): TBlogReply;
begin
  Result := Default(TBlogReply);
  case ARequest.Kind of
    bqProbe: Result.Status := Probe(ARequest.PeerId);
    bqSubscribe: Result.Status := Subscribe(ARequest.PeerId, ARequest.Subscribe);
    bqList: Result.Page := ListArticles(ARequest.PeerId, ARequest.Offset, ARequest.RpcProof);
    bqOpen: Result.Info := OpenArticle(ARequest.PeerId, ARequest.ArticleId, ARequest.RpcProof);
    bqRead: Result.Chunk := ReadChunk(ARequest.PeerId, ARequest.ArticleId,
      ARequest.RevisionId, ARequest.ImageId, ARequest.Offset, ARequest.RpcProof);
  end;
end;

end.
