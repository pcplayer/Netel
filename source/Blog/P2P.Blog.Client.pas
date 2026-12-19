unit P2P.Blog.Client;

interface

uses
  System.Classes, System.SysUtils, P2P.Blog.Intf, P2P.Rpc.Channel;

type
  TBlogQueryReady = reference to procedure(const AReply: TBlogReply);

  TBlogClientThread = class(TThread)
  private
    FChannel: TP2PRpcChannel;
    FQuery: TBlogQuery;
    FReply: TBlogReply;
    FStopAt: UInt64;
    function Exchange(const AText: string): string;
    function ReadBlob(const AProxy: IBlogService; const ARevision, AImage: string;
      ASize: Integer): TBytes;
    procedure RunQuery(const AProxy: IBlogService);
  protected
    procedure Execute; override;
  public
    constructor Create(AChannel: TP2PRpcChannel; const AQuery: TBlogQuery);
    property Reply: TBlogReply read FReply;
  end;

  TBlogClient = class
  private
    FThread: TBlogClientThread;
    FDone: TBlogQueryReady;
  public
    destructor Destroy; override;
    procedure BeginQuery(AChannel: TP2PRpcChannel; const AQuery: TBlogQuery;
      const ADone: TBlogQueryReady);
    procedure Pump;
  end;

implementation

uses
  Winapi.Windows, System.Math, System.NetEncoding, System.Generics.Collections,
  P2P.Rpc.Client, P2P.Blog.Data, P2P.Protocol;

const
  BLOG_DOWNLOAD_TIMEOUT_MS = 60000;

{作用：绑定一次远端查询。使用位置：通讯所有者提交。
 实现方法：保留固定目标与请求内容，等所有者启动。写入时间：2026-12-01 16:34。}
constructor TBlogClientThread.Create(AChannel: TP2PRpcChannel; const AQuery: TBlogQuery);
begin
  inherited Create(True);
  FChannel := AChannel;
  FQuery := AQuery;
end;

{作用：交换一次 RPC 调用。使用位置：Blog 代理。
 实现方法：使用固定 Peer 与现有通道，在整页超时后结束调用。写入时间：2026-12-01 16:34。}
function TBlogClientThread.Exchange(const AText: string): string;
begin
  if Terminated or (GetTickCount64 >= FStopAt) then
    raise EInvalidOpException.Create('读取 Blog 已取消或超时');
  Result := FChannel.ExchangeWith(FQuery.PeerId, AText);
end;

{作用：读取并核验一个完整字段。使用位置：远端文章正文与图片。
 实现方法：逐块请求并检查字节数，任何失败都丢弃不完整内容。写入时间：2026-12-01 16:34。}
function TBlogClientThread.ReadBlob(const AProxy: IBlogService; const ARevision,
  AImage: string; ASize: Integer): TBytes;
var
  AOffset, ACount: Integer;
  AText: string;
  AChunk: TBytes;
begin
  SetLength(Result, ASize);
  AOffset := 0;
  while AOffset < ASize do
  begin
    ACount := Min(BLOG_CHUNK_BYTES, ASize - AOffset);
    AText := AProxy.BlogRead(FQuery.ArticleId, ARevision, AImage, AOffset);
    if Length(AText) <> ((ACount + 2) div 3) * 4 then
      raise EInvalidOpException.Create('读取中断，文章、分类或访问权限可能已变化');
    AChunk := TNetEncoding.Base64String.DecodeStringToBytes(AText);
    if Length(AChunk) <> ACount then
      raise EInvalidOpException.Create('Blog 分块长度无效');
    Move(AChunk[0], Result[AOffset], ACount);
    Inc(AOffset, ACount);
  end;
end;

{作用：执行类型化远端查询。使用位置：Blog 调用线程。
 实现方法：列表状态直接回传，阅读时先读取清单再拼接完整文章。写入时间：2026-12-01 16:34。}
procedure TBlogClientThread.RunQuery(const AProxy: IBlogService);
var
  AInfo: TBlogArticleInfo;
  AImageInfo: TBlogImageInfo;
  AImage: TBlogImage;
  AImages: TDictionary<string, Byte>;
  ABody: TBytes;
begin
  case FQuery.Kind of
    bqProbe: FReply.Status.HasBlog := AProxy.BlogProbe(FReply.Status.Subscribed, FReply.Status.Blocked);
    bqSubscribe: FReply.Status.HasBlog := AProxy.BlogSubscribe(FQuery.Subscribe,
      FReply.Status.Subscribed, FReply.Status.Blocked);
    bqList: FReply.Page := AProxy.BlogList(FQuery.Offset);
    bqOpen:
      begin
        AInfo := AProxy.BlogOpen(FQuery.ArticleId);
        if not AInfo.Allowed then
          raise EInvalidOpException.Create('文章无法读取，可能已删除、转为私密或撤销访问');
        if (AInfo.Summary.Id <> FQuery.ArticleId) or (BlogId(AInfo.RevisionId) = '') or
          (AInfo.BodyBytes < 1) or (AInfo.BodyBytes > BLOG_MAX_BODY_BYTES) or
          (Length(AInfo.Images) > BLOG_MAX_IMAGES) then
          raise EInvalidOpException.Create('Blog 文章清单无效');
        AImages := TDictionary<string, Byte>.Create;
        try
          for AImageInfo in AInfo.Images do
          begin
            if (AImageInfo.Id = '') or (BlogId(AImageInfo.Id) <> AImageInfo.Id) or
              AImages.ContainsKey(AImageInfo.Id) or (AImageInfo.ByteCount < 3) or
              (AImageInfo.ByteCount > BLOG_MAX_IMAGE_BYTES) then
              raise EInvalidOpException.Create('Blog 图片清单无效');
            AImages.Add(AImageInfo.Id, 0);
          end;
        finally
          AImages.Free;
        end;
        FReply.Article.Summary := AInfo.Summary;
        ABody := ReadBlob(AProxy, AInfo.RevisionId, '', AInfo.BodyBytes);
        if not TEncoding.UTF8.IsBufferValid(@ABody[0], Length(ABody)) then
          raise EInvalidOpException.Create('Blog 正文编码无效');
        FReply.Article.Markdown := TEncoding.UTF8.GetString(ABody);
        for AImageInfo in AInfo.Images do
        begin
          AImage.Id := AImageInfo.Id;
          AImage.Data := ReadBlob(AProxy, AInfo.RevisionId, AImage.Id, AImageInfo.ByteCount);
          if not IsChatJpeg(AImage.Data) then
            raise EInvalidOpException.Create('Blog 图片无效');
          FReply.Article.Images := FReply.Article.Images + [AImage];
        end;
      end;
  end;
end;

{作用：运行 Blog 查询线程。使用位置：远端浏览。
 实现方法：在线程上创建代理并将完整结果或错误交回所有者。写入时间：2026-12-01 16:34。}
procedure TBlogClientThread.Execute;
var
  AClient: TP2PRpcClient;
begin
  try
    FStopAt := GetTickCount64 + BLOG_DOWNLOAD_TIMEOUT_MS;
    AClient := TP2PRpcClient.Create(Exchange);
    try
      RunQuery(AClient.CreateProxy<IBlogService>);
    finally
      AClient.Free;
    end;
  except
    on AError: Exception do
    begin
      FReply := Default(TBlogReply);
      FReply.ErrorText := AError.Message;
    end;
  end;
end;

{作用：回收远端调用。使用位置：应用停机。
 实现方法：RPC 通道先停止并唤醒线程，随后释放调用者与回调。写入时间：2026-12-01 16:34。}
destructor TBlogClient.Destroy;
begin
  FThread.Free;
  inherited Destroy;
end;

{作用：发起一次后台 Blog 查询。使用位置：通讯所有者。
 实现方法：最多允许本窗口的一条在途调用。写入时间：2026-12-01 16:34。}
procedure TBlogClient.BeginQuery(AChannel: TP2PRpcChannel; const AQuery: TBlogQuery;
  const ADone: TBlogQueryReady);
begin
  if Assigned(FThread) then
    raise EInvalidOpException.Create('上一条 Blog 查询尚未结束');
  FDone := ADone;
  FThread := TBlogClientThread.Create(AChannel, AQuery);
  FThread.Start;
end;

{作用：取回已结束的查询。使用位置：通讯所有者轮询。
 实现方法：释放线程并将值结果传给请求方。写入时间：2026-12-01 16:34。}
procedure TBlogClient.Pump;
var
  AReply: TBlogReply;
  ADone: TBlogQueryReady;
begin
  if not Assigned(FThread) or not FThread.Finished then
    Exit;
  AReply := FThread.Reply;
  FreeAndNil(FThread);
  ADone := FDone;
  FDone := nil;
  if Assigned(ADone) then
    ADone(AReply);
end;

end.
