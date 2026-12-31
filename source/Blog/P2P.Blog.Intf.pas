unit P2P.Blog.Intf;

interface

uses
  System.SysUtils, mormot.core.base, P2P.Protocol;

const
  BLOG_PRIVATE_ID = '{E5B42011-A713-488C-8AD3-058234FC37F1}';
  BLOG_PRIVATE_NAME = '私密（Private）';
  BLOG_PAGE_SIZE = 16;
  BLOG_CHUNK_BYTES = 9 * 1024;
  BLOG_MAX_BODY_BYTES = 256 * 1024;
  BLOG_MAX_IMAGE_BYTES = CHAT_IMAGE_MAX_BYTES;
  BLOG_MAX_IMAGES = 8;
  BLOG_MAX_TITLE = 160;
  BLOG_MAX_CATEGORY = 80;
  BLOG_IMAGE_URL = 'https://p2p-blog.invalid/';

type
  TBlogStatus = record
    HasBlog, Subscribed, Blocked: Boolean;
  end;

  TBlogVisibility = (bvPrivate = 0, bvAuthenticatedFriends = 1, bvEveryone = 2, bvAccessGroups = 3);

  TBlogCategory = record
    Id, Name: string;
    Visibility: TBlogVisibility;
    GroupIds: TArray<string>;
  end;

  TBlogSubscriber = record
    PeerId: string;
    Subscribed, Blocked: Boolean;
  end;

  TBlogSummary = record
    Id, CategoryId, CategoryName, Title: string;
  end;

  TBlogSummaries = TArray<TBlogSummary>;

  TBlogPage = record
    Allowed, HasMore: Boolean;
    Articles: TBlogSummaries;
  end;

  TBlogImageInfo = record
    Id: string;
    ByteCount: Integer;
  end;

  TBlogImageInfos = array of TBlogImageInfo;

  TBlogArticleInfo = record
    Allowed: Boolean;
    Summary: TBlogSummary;
    RevisionId: string;
    BodyBytes: Integer;
    Images: TBlogImageInfos;
  end;

  TBlogImage = record
    Id: string;
    Data: TBytes;
  end;

  TBlogArticle = record
    Summary: TBlogSummary;
    Markdown: string;
    Images: TArray<TBlogImage>;
  end;

  TBlogLocalView = record
    Categories: TArray<TBlogCategory>;
    Articles: TBlogSummaries;
    Subscribers: TArray<TBlogSubscriber>;
  end;

  TBlogQueryKind = (bqProbe, bqSubscribe, bqList, bqOpen, bqRead);

  TBlogQuery = record
    Kind: TBlogQueryKind;
    PeerId, ArticleId, RevisionId, ImageId: string;
    Offset: Integer;
    // Set only by the server from the inbound Session 0 request context.
    RpcProof: UInt64;
    Subscribe: Boolean;
  end;

  TBlogReply = record
    Status: TBlogStatus;
    Page: TBlogPage;
    Info: TBlogArticleInfo;
    Article: TBlogArticle;
    Chunk: string;
    ErrorText: string;
  end;

  IBlogService = interface(IInvokable)
    ['{F881BFF4-1750-4351-9F0D-E2A86998C930}']
    function BlogProbe(out ASubscribed, ABlocked: Boolean): Boolean;
    function BlogSubscribe(ASubscribe: Boolean; out ASubscribed, ABlocked: Boolean): Boolean;
    function BlogList(AOffset: Integer): TBlogPage;
    function BlogOpen(const AArticleId: string): TBlogArticleInfo;
    function BlogRead(const AArticleId, ARevisionId, AImageId: string;
      AOffset: Integer): string;
  end;

implementation

end.
