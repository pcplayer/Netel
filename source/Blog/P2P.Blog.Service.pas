unit P2P.Blog.Service;

interface

uses
  System.SysUtils, System.SyncObjs, System.Generics.Collections, P2P.Blog.Intf,
  P2P.Blog.Store;

type
  TBlogFriendAllowed = function(const APeerId: string; ARpcProof: UInt64): Boolean of object;

  IBlogJob = interface
    ['{227B18BE-344E-4BCB-95C2-EB9769DF7AAE}']
    procedure Complete(AStore: TBlogStore; AFriendAllowed: TBlogFriendAllowed);
  end;

  TBlogServiceQueue = class
  private
    FQueue: TThreadedQueue<IBlogJob>;
    FWake: TEvent;
    FStopping: Boolean;
    function ExecuteRemote(const ARequest: TBlogQuery): TBlogReply;
  public
    constructor Create(AWake: TEvent);
    destructor Destroy; override;
    function CreateService(const APeerId: string; ARpcProof: UInt64): IInterface;
    procedure Pump(AStore: TBlogStore; AFriendAllowed: TBlogFriendAllowed);
    procedure Stop;
  end;

implementation

uses
  Winapi.Windows;

const
  BLOG_JOB_TIMEOUT_MS = 3500;
  BLOG_JOB_CAPACITY = 32;
  BLOG_JOBS_PER_PUMP = 4;

type
  TBlogJob = class(TInterfacedObject, IBlogJob)
  private
    FDone: TEvent;
    FDeadline: UInt64;
    FRequest: TBlogQuery;
    FReply: TBlogReply;
  public
    constructor Create(const ARequest: TBlogQuery);
    destructor Destroy; override;
    procedure Complete(AStore: TBlogStore; AFriendAllowed: TBlogFriendAllowed);
    function WaitReply: TBlogReply;
  end;

  TBlogService = class(TInterfacedObject, IBlogService)
  private
    FQueue: TBlogServiceQueue;
    FPeerId: string;
    FRpcProof: UInt64;
  public
    constructor Create(AQueue: TBlogServiceQueue; const APeerId: string;
      ARpcProof: UInt64);
    function BlogProbe(out ASubscribed, ABlocked: Boolean): Boolean;
    function BlogSubscribe(ASubscribe: Boolean; out ASubscribed, ABlocked: Boolean): Boolean;
    function BlogList(AOffset: Integer): TBlogPage;
    function BlogOpen(const AArticleId: string): TBlogArticleInfo;
    function BlogRead(const AArticleId, ARevisionId, AImageId: string;
      AOffset: Integer): string;
  end;

{作用：创建有超时的 RPC 工作项。使用位置：RPC 服务池。
 实现方法：保留请求与结果事件，队列和发起方分别持有接口引用。写入时间：2026-12-01 16:34。}
constructor TBlogJob.Create(const ARequest: TBlogQuery);
begin
  inherited Create;
  FRequest := ARequest;
  FDeadline := GetTickCount64 + BLOG_JOB_TIMEOUT_MS;
  FDone := TEvent.Create(nil, True, False, '');
end;

{作用：释放工作项。使用位置：队列和发起方都释放以后。
 实现方法：释放不再被等待的结果事件。写入时间：2026-12-01 16:34。}
destructor TBlogJob.Destroy;
begin
  FDone.Free;
  inherited Destroy;
end;

{作用：执行或结束工作项。使用位置：通讯所有者轮询与停机。
 实现方法：执行未过期请求时核对当前好友权限并发布结果，任何失败都结束等待。写入时间：2026-12-01 16:34。}
procedure TBlogJob.Complete(AStore: TBlogStore; AFriendAllowed: TBlogFriendAllowed);
begin
  try
    if Assigned(AStore) and (GetTickCount64 < FDeadline) then
      FReply := AStore.Execute(FRequest, (FRequest.RpcProof <> 0) and
        Assigned(AFriendAllowed) and AFriendAllowed(FRequest.PeerId, FRequest.RpcProof))
    else
      FReply.ErrorText := 'Blog request expired';
  except
    on AError: Exception do
      FReply.ErrorText := 'Blog request failed';
  end;
  FDone.SetEvent;
end;

{作用：等待数据库结果。使用位置：Session 0 RPC 工作线程。
 实现方法：只在事件已发出时读取响应，超时保持调用失败。写入时间：2026-12-01 16:34。}
function TBlogJob.WaitReply: TBlogReply;
begin
  if FDone.WaitFor(BLOG_JOB_TIMEOUT_MS) <> wrSignaled then
    raise EInvalidOpException.Create('Blog request timed out');
  Result := FReply;
  if Result.ErrorText <> '' then
    raise EInvalidOpException.Create(Result.ErrorText);
end;

{作用：初始化 Blog 工作队列。使用位置：应用装配。
 实现方法：以无阻塞容量上限接受 RPC 请求。写入时间：2026-12-01 16:34。}
constructor TBlogServiceQueue.Create(AWake: TEvent);
begin
  inherited Create;
  FWake := AWake;
  FQueue := TThreadedQueue<IBlogJob>.Create(BLOG_JOB_CAPACITY, 0, 0);
end;

{作用：释放 Blog 工作队列。使用位置：所有 RPC 池线程结束后。
 实现方法：在已停止接单后释放队列。写入时间：2026-12-01 16:34。}
destructor TBlogServiceQueue.Destroy;
begin
  FQueue.Free;
  inherited Destroy;
end;

{作用：提交 Blog 请求并等待结果。使用位置：RPC 服务代理。
 实现方法：短锁协调接单和停机，释放锁后等待通讯所有者。写入时间：2026-12-01 16:34。}
function TBlogServiceQueue.ExecuteRemote(const ARequest: TBlogQuery): TBlogReply;
var
  AJob: TBlogJob;
  ARef: IBlogJob;
begin
  AJob := TBlogJob.Create(ARequest);
  ARef := AJob;
  TMonitor.Enter(Self);
  try
    if FStopping or (FQueue.PushItem(ARef) <> wrSignaled) then
      raise EInvalidOpException.Create('Blog is busy');
  finally
    TMonitor.Exit(Self);
  end;
  if Assigned(FWake) then
    FWake.SetEvent;
  Result := AJob.WaitReply;
end;

{作用：建立带来源上下文的服务。使用位置：RPC 工厂。
 实现方法：每个入站请求创建实例，来源 Peer 和认证证明由会话通道传入。写入时间：2026-12-01 16:34。}
function TBlogServiceQueue.CreateService(const APeerId: string; ARpcProof: UInt64): IInterface;
begin
  Result := TBlogService.Create(Self, APeerId, ARpcProof);
end;

{作用：处理入站 Blog 工作项。使用位置：通讯所有者轮询。
 实现方法：每轮只处理有限数量，所有数据库访问归当前线程。写入时间：2026-12-01 16:34。}
procedure TBlogServiceQueue.Pump(AStore: TBlogStore; AFriendAllowed: TBlogFriendAllowed);
var
  AJob: IBlogJob;
  AIndex: Integer;
begin
  for AIndex := 1 to BLOG_JOBS_PER_PUMP do
  begin
    if FQueue.PopItem(AJob) <> wrSignaled then
      Exit;
    AJob.Complete(AStore, AFriendAllowed);
  end;
end;

{作用：停止 Blog 接单。使用位置：释放 RPC 池之前。
 实现方法：短锁标记停止，随后清理尚未执行的请求并唤醒等待者。写入时间：2026-12-01 16:34。}
procedure TBlogServiceQueue.Stop;
var
  AJob: IBlogJob;
begin
  TMonitor.Enter(Self);
  try
    FStopping := True;
  finally
    TMonitor.Exit(Self);
  end;
  while FQueue.PopItem(AJob) = wrSignaled do
    AJob.Complete(nil, nil);
end;

{作用：记录来访者上下文。使用位置：RPC 请求工厂。
 实现方法：使用会话绑定的来源 GUID 和认证证明。写入时间：2026-12-01 16:34。}
constructor TBlogService.Create(AQueue: TBlogServiceQueue; const APeerId: string;
  ARpcProof: UInt64);
begin
  inherited Create;
  FQueue := AQueue;
  FPeerId := APeerId;
  FRpcProof := ARpcProof;
end;

{作用：查询对端 Blog 的状态。使用位置：BlogProbe。
 实现方法：把上下文标识交给数据库所有者处理。写入时间：2026-12-01 16:34。}
function TBlogService.BlogProbe(out ASubscribed, ABlocked: Boolean): Boolean;
var
  ARequest: TBlogQuery;
  AStatus: TBlogStatus;
begin
  ARequest := Default(TBlogQuery);
  ARequest.Kind := bqProbe;
  ARequest.PeerId := FPeerId;
  AStatus := FQueue.ExecuteRemote(ARequest).Status;
  ASubscribed := AStatus.Subscribed;
  ABlocked := AStatus.Blocked;
  Result := AStatus.HasBlog;
end;

{作用：修改来访者订阅。使用位置：BlogSubscribe。
 实现方法：提交自身会话 ID 和目标订阅标志。写入时间：2026-12-01 16:34。}
function TBlogService.BlogSubscribe(ASubscribe: Boolean; out ASubscribed, ABlocked: Boolean): Boolean;
var
  ARequest: TBlogQuery;
  AStatus: TBlogStatus;
begin
  ARequest := Default(TBlogQuery);
  ARequest.Kind := bqSubscribe;
  ARequest.PeerId := FPeerId;
  ARequest.Subscribe := ASubscribe;
  AStatus := FQueue.ExecuteRemote(ARequest).Status;
  ASubscribed := AStatus.Subscribed;
  ABlocked := AStatus.Blocked;
  Result := AStatus.HasBlog;
end;

{作用：列出来访者可读的文章。使用位置：BlogList。
 实现方法：提交来源及页偏移量。写入时间：2026-12-01 16:34。}
function TBlogService.BlogList(AOffset: Integer): TBlogPage;
var
  ARequest: TBlogQuery;
begin
  ARequest := Default(TBlogQuery);
  ARequest.Kind := bqList;
  ARequest.PeerId := FPeerId;
  ARequest.RpcProof := FRpcProof;
  ARequest.Offset := AOffset;
  Result := FQueue.ExecuteRemote(ARequest).Page;
end;

{作用：读取文章头和清单。使用位置：BlogOpen。
 实现方法：提交来源以及目标文章 ID。写入时间：2026-12-01 16:34。}
function TBlogService.BlogOpen(const AArticleId: string): TBlogArticleInfo;
var
  ARequest: TBlogQuery;
begin
  ARequest := Default(TBlogQuery);
  ARequest.Kind := bqOpen;
  ARequest.PeerId := FPeerId;
  ARequest.RpcProof := FRpcProof;
  ARequest.ArticleId := AArticleId;
  Result := FQueue.ExecuteRemote(ARequest).Info;
end;

{作用：读取文章的正文或图块。使用位置：BlogRead。
 实现方法：提交来源、文章、修订及分块坐标。写入时间：2026-12-01 16:34。}
function TBlogService.BlogRead(const AArticleId, ARevisionId, AImageId: string;
  AOffset: Integer): string;
var
  ARequest: TBlogQuery;
begin
  ARequest := Default(TBlogQuery);
  ARequest.Kind := bqRead;
  ARequest.PeerId := FPeerId;
  ARequest.RpcProof := FRpcProof;
  ARequest.ArticleId := AArticleId;
  ARequest.RevisionId := ARevisionId;
  ARequest.ImageId := AImageId;
  ARequest.Offset := AOffset;
  Result := FQueue.ExecuteRemote(ARequest).Chunk;
end;

end.
