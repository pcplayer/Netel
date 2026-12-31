unit P2P.BlogPin;

interface

uses
  P2P.Comm.Intf, P2P.CommData, P2P.CommWorker, P2P.Chat.Intf, P2P.Blog.Intf, Netel.Accounts;

type
  TBlogPinKind = (blRefresh, blSaveCategory, blDeleteCategory, blOpen, blSaveArticle,
    blDeleteArticle, blBlock, blContacts, blRemote, blPeerCheck, blPickGroups);

  TBlogPinData = class(TCommData)
  public
    Kind: TBlogPinKind;
    Id, ErrorText: string;
    Blocked: Boolean;
    Category: TBlogCategory;
    Article: TBlogArticle;
    LocalView: TBlogLocalView;
    Groups: TArray<TAccessGroup>;
    Contacts: TArray<TContact>;
    Query: TBlogQuery;
    Reply: TBlogReply;
    Generation: UInt64;
  end;

  IBlogPage = interface
    ['{F45CB63A-81EB-4467-A850-A85A4E45F14B}']
    procedure EnterPage(AWorker: TCommWorker);
    procedure LeavePage;
  end;

  TBlogPinResult = procedure(const AData: ICommData) of object;

  IBlogPagePin = interface(ICommReceiver)
    ['{9281F242-40F7-4A08-A834-44F884B608AC}']
    procedure Disconnect;
    procedure Deliver(const AData: ICommData);
  end;

function ConnectBlogPin(AWorker: TCommWorker; AResult: TBlogPinResult): IBlogPagePin;

implementation

uses
  System.Classes, System.SysUtils, P2P.Application, P2P.Blog.Store;

type
  TBlogPagePin = class(TInterfacedObject, IBlogPagePin)
  private
    FWorker: TCommWorker;
    // 结果入口只在 VCL 主线程读取和断开。
    FResult: TBlogPinResult;
    procedure Receive(const AData: ICommData);
    procedure Disconnect;
    procedure Deliver(const AData: ICommData);
  public
    constructor Create(AWorker: TCommWorker; AResult: TBlogPinResult);
  end;

{作用：绑定 Blog 页面的回包入口。使用位置：业务页首次进入。}
function ConnectBlogPin(AWorker: TCommWorker; AResult: TBlogPinResult): IBlogPagePin;
begin
  Result := TBlogPagePin.Create(AWorker, AResult);
end;

{作用：保存命令线程及结果接收入口。使用位置：连接页面 PIN。}
constructor TBlogPagePin.Create(AWorker: TCommWorker; AResult: TBlogPinResult);
begin
  inherited Create;
  FWorker := AWorker;
  FResult := AResult;
end;

{作用：关闭页面的结果入口。使用位置：页面销毁。}
procedure TBlogPagePin.Disconnect;
begin
  FResult := nil;
end;

{作用：将结果交给仍在使用的页面。使用位置：VCL 主线程。}
procedure TBlogPagePin.Deliver(const AData: ICommData);
begin
  if Assigned(FResult) then
    FResult(AData);
end;

{作用：在 VCL 主线程交付 Blog 结果。使用位置：Worker 完成请求。}
procedure PostBlogResult(AWorker: TCommWorker; const APin: IBlogPagePin;
  const AData: ICommData);
begin
  TThread.Queue(AWorker,
    procedure
    begin
      APin.Deliver(AData);
    end);
end;

{作用：派发 Blog 操作。使用位置：三个页面的输出 PIN。
 实现方法：Worker 执行数据库及 RPC 操作，结果持有可断开的 PIN，回 VCL 后才访问页面。}
procedure TBlogPagePin.Receive(const AData: ICommData);
var
  AUpdate: TBlogPinData;
  ARequest: ICommData;
  APin: IBlogPagePin;
  AWorker: TCommWorker;

begin
  AUpdate := AData as TBlogPinData;
  ARequest := AData;
  APin := Self;
  AWorker := FWorker;
  try
    AWorker.Submit(
      procedure(const ACore: TP2PApplication)
      var
        AStore: TBlogStore;
      begin
        try
          case AUpdate.Kind of
            blPickGroups:
              if Assigned(ACore.Accounts) then
                AUpdate.Groups := ACore.Accounts.AccessGroups;
            blContacts:
              AUpdate.Contacts := ACore.Chat.Contacts;
            blRemote, blPeerCheck:
              begin
                ACore.BeginBlogQuery(AUpdate.Query,
                  procedure(const AReply: TBlogReply)
                  begin
                    AUpdate.Reply := AReply;
                    PostBlogResult(AWorker, APin, ARequest);
                  end);
                Exit;
              end;
          else
            AStore := ACore.Blog;
            if not Assigned(AStore) then
              raise EInvalidOpException.Create('Blog 尚未就绪');
            case AUpdate.Kind of
              blSaveCategory: AUpdate.Category.Id := AStore.SaveCategory(AUpdate.Category);
              blDeleteCategory: AStore.DeleteCategory(AUpdate.Id);
              blOpen: AUpdate.Article := AStore.ReadLocalArticle(AUpdate.Id);
              blSaveArticle: AUpdate.Article := AStore.ReadLocalArticle(AStore.SaveArticle(AUpdate.Article));
              blDeleteArticle: AStore.DeleteArticle(AUpdate.Id);
              blBlock: AStore.SetBlocked(AUpdate.Id, AUpdate.Blocked);
            end;
            AUpdate.LocalView := AStore.ReadLocal;
            if (AUpdate.Kind = blRefresh) and Assigned(ACore.Accounts) then
              AUpdate.Groups := ACore.Accounts.AccessGroups;
          end;
        except
          on AError: Exception do
          begin
            AUpdate.ErrorText := AError.Message;
            AUpdate.Reply.ErrorText := AError.Message;
          end;
        end;
        PostBlogResult(AWorker, APin, ARequest);
      end);
  except
    on AError: Exception do
    begin
      AUpdate.ErrorText := AError.Message;
      AUpdate.Reply.ErrorText := AError.Message;
      APin.Deliver(ARequest);
    end;
  end;
end;

end.
