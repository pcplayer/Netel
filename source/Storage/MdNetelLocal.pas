unit MdNetelLocal;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  FireDAC.Comp.Client, FireDAC.Phys.FB, FireDAC.Stan.Param, FireDAC.Stan.Intf,
  FireDAC.Stan.Option, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Comp.DataSet, Data.DB, P2P.Storage.Intf, P2P.Comm.Intf,
  P2P.SharedFiles.Intf, P2P.Blog.Intf, FireDAC.UI.Intf, FireDAC.Stan.Def,
  FireDAC.Stan.Pool, FireDAC.Stan.Async, FireDAC.Phys, FireDAC.Phys.FBDef,
  FireDAC.VCLUI.Wait, FireDAC.DApt;

type
  TPeerEndpointScope = (pesLan, pesWan);

  TStoredPeer = record
    Id: TGUID;
    Name: string;
    PublicKey: string;
    Lan: TPeerEndpoint;
    Wan: TPeerEndpoint;
    AddedAt: TDateTime;
    IsFriend: Boolean;
    IsSuperNode: Boolean;
    AutoSuperVerifiedAt: TDateTime;
    AutoSuperSuppressed: Boolean;
  end;

  TAccessSubject = record
    Owner, Account, Link: string;
  end;
  TResolveSubject = function(const APeer: string; AProof: UInt64): TAccessSubject of object;

  TAccessMembersRow = record
    GroupId: string;
    Name: string;
    Account: string;
    Link: string;
  end;

  TContactsRow = record
    Id: string;
    Name: string;
    Revision: Int64;
    Deleted: Boolean;
    Blocked: Boolean;
    OtherRevision: Int64;
    OtherDeleted: Boolean;
    HasOther: Boolean;
  end;

  TRecentTextsRow = record
    Id: string;
    Sender: string;
    Target: string;
    Body: string;
    SentAt: Int64;
  end;

  TDirectHistoryRow = record
    Sequence: Int64;
    Id: string;
    Author: string;
    Peer: string;
    Body: string;
    SentAt: Int64;
  end;

  TDeliveryTargetsRow = record
    Id: string;
    Wire: string;
    Other: string;
    Link: string;
    Acked: Boolean;
  end;

  TTrustedFriendsRow = record
    Peer: string;
    Key: string;
  end;

  TGroupRemovalsRow = record
    Account: string;
    Key: string;
    Wire: string;
  end;

  TGroupHistoryRow = record
    Sequence: Int64;
    Id: string;
    Author: string;
    Name: string;
    Body: string;
    SentAt: Int64;
  end;

  TInvitationPeersRow = record
    Peer: string;
    Name: string;
  end;

  TFileTargetsRow = record
    Transfer: string;
    Account: string;
    SenderCert: string;
    TargetCert: string;
  end;

  TOperationRow = record
    Peer: string;
    Key: string;
    Phase: string;
    Expires: Int64;
    Payload: string;
  end;

  TPairingRow = record
    Account: string;
    Peer: string;
    Direction: SmallInt;
    Expires: Int64;
    Revision: Int64;
    Request: string;
    Approval: string;
    Receipt: string;
  end;

  // 正式客户端只建立一个实例。通讯线程与删除队列通过同一临界区访问唯一连接。
  TMdNetelLocal = class(TDataModule)
    LocalConnection: TFDConnection;
    QryInsertAccountMessage: TFDQuery;
    QryWriteAccountGroup: TFDQuery;
    QryWriteAccount: TFDQuery;
    QryInsertPeer: TFDQuery;
    QryUpdateAccountName: TFDQuery;
    QryWriteCategory: TFDQuery;
    QryCategories: TFDQuery;
    QryCategoriesCATEGORY_ID: TWideStringField;
    QryCategoriesCATEGORY_NAME: TWideStringField;
    QryCategoriesDISPLAY_SCOPE: TIntegerField;
  private type
    TAccessResource = (arCategory = 1, arShare = 2);
  private
    class var FInstance: TMdNetelLocal;
    class var FInstanceLock: TCriticalSection;
    class var FOpeningThread: TThreadID;
    class constructor Initialize;
    class destructor Finalize;
  private
    FLock: TCriticalSection;
    FUsers: Integer;
    FDatabaseKey: string;
    FDriver: TFDPhysFBDriverLink;
    procedure OpenMain(const ADatabasePath, AVendorLibrary, AMode: string; AInitialize: Boolean);
    function Query(const ASql: string): TFDQuery; overload;
    function Query(const ASql: string; const AValues: array of Variant): TFDQuery; overload;
    procedure BindValues(AQuery: TFDQuery; const AValues: array of Variant);
  protected
    // 仅隔离多节点验证程序登记不同库。正式客户端始终为 nil。
    class var FTestNodes: TDictionary<string, TMdNetelLocal>;
    class function OpenConnection(const ADatabasePath, AVendorLibrary, AMode: string; AInitialize: Boolean): TMdNetelLocal; static;
    function Scalar(const ASql: string; const AValues: array of Variant): Variant; overload;
    function Scalar(const ASql: string): Variant; overload;
    function RunSQL(const ASql: string; const AValues: array of Variant): Integer; overload;
    function RunSQL(const ASql: string): Integer; overload;
  private
    function NumberOrZero(const ASql: string; const AValues: array of Variant): Int64;
    function TextValue(const ASql: string; const AValues: array of Variant): string;
    function ExecuteFixed(AQuery: TFDQuery; const AValues: array of Variant): Integer;
    procedure EnsureAccessSchema;
    function Grants(AKind: TAccessResource;
      const AId: string): TArray<string>;
    procedure ReplaceGrants(AKind: TAccessResource;
      const AId, AOwner: string; const AGroups: TArray<string>);
    procedure DeleteResource(AKind: TAccessResource;
      const AId: string);
    procedure EnsurePrivateCategory;
    function BlobLength(ALength: Int64): Integer;
    procedure BindChatAttachment(AParam: TFDParam; AInclude: Boolean; const ABytes: TBytes);
    procedure LoadChatPage(ATable: TFDMemTable; const APage: string);
    function ChatFilter(const ARanges: string): string;
    function ReadSummary(AQuery: TFDQuery): TBlogSummary;
    procedure WriteCategory(const AId, AName: string; AVisibility: TBlogVisibility);
    function ReadSubscriber(const APeerId: string): TBlogSubscriber;
    procedure BindVisibility(AQuery: TFDQuery; const APeer: string; AProof: UInt64; AResolve: TResolveSubject);
    function CanRead(const APeerId: string): Boolean;
    procedure EnsureSchema;
    procedure EnsureMessageSequenceSchema;
    procedure EnsureMessageImageSchema;
    procedure EnsureMessageVoiceSchema;
    procedure EnsureMessageTimeSchema;
    procedure EnsureShareSchema;
    function ReadAttachment(const AChatId, AColumn: string; ASequence: Int64;
      AKind, AMaxBytes: Integer): TBytes;
    procedure EnsurePeerSchema;
    procedure EnsurePeerPublicKeySchema;
    procedure EnsurePeerSuperNodeSchema;
    procedure EnsureAutoSuperNodeSchema;
    procedure CheckDuplicate(AStream: Int64; const AMessage: TChatMessage);
    function StreamId(const AChat: string; AMember: Integer; AEpoch: Int64): Int64;
  public
    class function OpenDatabase(const ADatabasePath, AVendorLibrary: string): TMdNetelLocal; static;
    constructor Create(AOwner: TComponent); override;
    function Retain: TMdNetelLocal;
    class procedure ReleaseDatabase(var ALocal: TMdNetelLocal); static;
    procedure BeforeDestruction; override;
    procedure Transact(const AWork: TProc);
    procedure ClearAccessMembers(const AGroup: string);
    procedure InsertAccessMember(const AGroup, AAccount, ALink: string);
    function DeleteAccessGroup(const AOwner, AGroup: string): Integer;
    function AccessRevision(const AOwner, AGeneration: string): Int64;
    procedure WriteAccessState(const AOwner, AGeneration: string; ARevision: Int64; const AWire: string);
    procedure ReserveGroupNames(const AOwner: string);
    function AccessWire(const AOwner, AGeneration: string): string;
    function PeerAddress(const APeer: string): string;
    function TryPeerPort(const APeer: string; out APort: Integer): Boolean;
    function DeviceAccount(const APeer: string): string;
    function PeerTicket(const ALocal, ARemote: string): string;
    procedure WritePeerTicket(const ALocal, ARemote, ATicket: string);
    function AccountPublicKey(const AAccount: string): string;
    function SignedRoster(const AAccount: string): string;
    function MessageWire(const AMessage: string): string;
    procedure InsertAccountMessage(const AMessage, ASender, ATarget, AAuthor: string;
      ASentAt: Int64; const ABody, AWire, AGroup: string; ARevision: Int64);
    function MarkMessageRead(const AMessage, AOwner: string): Integer;
    procedure ConfirmRead(const AMessage, APeer: string);
    function MessageGroup(const AMessage, APeer, AAccount: string): string;
    function MessageRecipient(const AMessage, APeer, AAccount: string): string;
    procedure RecordDelivery(const AMessage, APeer: string);
    procedure AddChatTarget(const AMessage, APeer, ACert: string; ACopyOnly: Boolean);
    procedure WriteChatScope(const AMessage, AOwner, AOther, ALink: string; AIsRead: Boolean);
    function DeviceCertificate(const APeer, AAccount: string): string;
    procedure AddMissingTargets(const APeer, ACert, ALocal, AOwner, AAccount, ALink: string);
    function ChatPartner(const AMessage, AOwner: string): string;
    function AcknowledgeTarget(const AMessage, APeer: string; ACopyOnly: Boolean; const ALink: string): Integer;
    procedure MarkDelivered(const AMessage: string);
    function MarkReadThrough(const AOwner, AOther: string; ASequence: Int64): Integer;
    function UnreadCount(const AOwner, AOther: string): Int64;
    function TryDeliveryState(const AMessage, ALink: string; out ADelivered: Boolean): Boolean;
    function FriendRevision(const AOwner, AOther: string): Int64;
    function FriendPeerCount(const APeer, AKey: string): Int64;
    function FriendWire(const AOwner, AOther: string): string;
    procedure WriteFriendEdge(const AOwner, AOther: string; ARevision: Int64; ADeleted, ABlocked: Boolean; const AWire: string);
    function HandoffHash(const ALocal, ARemote, AOther: string): string;
    procedure WriteHandoff(const ALocal, ARemote, AOther, AHash: string);
    function GroupOwner(const AGroup: string): string;
    function GroupWire(const AGroup: string): string;
    function SharedGroupCount(const AOwner, AAccount, AKey, ALocal: string): Int64;
    procedure WriteAccountGroup(const AGroup, AOwner, AName: string; ARevision: Int64; AClosed: SmallInt; const AWire: string);
    procedure ClearGroupMembers(const AGroup: string);
    procedure WriteRemoval(const AGroup, AAccount, AKey, AWire: string);
    procedure InsertGroupMember(const AGroup, AAccount, AKey: string);
    procedure CancelRemoval(const AGroup, AAccount: string);
    function HomeAccount(const APeer: string): string;
    procedure WriteHomeAccount(const APeer, AAccount: string);
    function LatestJoinRequest(const AAccount: string; ADirection: SmallInt): string;
    function AccountName(const AAccount: string): string;
    procedure CloseOperations(const AClosed, AConfirm, ABeginPhase: string);
    procedure DeleteOperation(const AOperation, APhase: string);
    procedure WriteFileTarget(const ATransfer, AAccount, ASenderCert, ATargetCert: string);
    procedure StoreOperation(const AOperation, APeer, AKey, APhase: string; AExpires: Int64; const APayload: string);
    function PeerName(const APeer: string): string;
    function AccountMessageCount: Int64;
    function ChatMessageCount: Int64;
    procedure RestoreAccountKey(const AAccount, ASecret: string);
    function PendingOperationCount: Int64;
    function PeerKeyText(const APeer: string): string;
    function ProtectedAccountKey(const AAccount: string): string;
    procedure WriteAccount(const AAccount, AName, AKey: string);
    procedure WriteRoster(const AAccount, AGeneration: string; ARevision: Int64; const ASignedText: string; AExpires: TDateTime);
    procedure ClearDevices(const AAccount: string);
    function PeerCount(const APeer: string): Int64;
    procedure InsertPeer(const APeer, AName: string);
    function SignedCertificate(const AAccount, ACert: string): string;
    procedure InsertCertificate(const AAccount, APeer, ACert, ASignedText: string; AJoined, AExpires: TDateTime);
    procedure InsertDevice(const APeer, AAccount, ACert: string; AJoined: TDateTime; ARole: SmallInt);
    function LocalKeyCount: Int64;
    procedure InsertAccountKey(const AAccount, ASecret: string);
    function PendingPairCount(const AAccount: string; ADirection: SmallInt; ARevision: Int64): Int64;
    function AdvanceRoster(ARevision: Int64; const ASignedText, AAccount: string; AExpected: Int64): Integer;
    function UpdateAccountName(const AName, AAccount: string): Integer;
    procedure WritePairing(const APair, AAccount, APeer: string; ADirection: SmallInt;
      AExpires, ARevision: Int64; const ARequest, AApproval, AReceipt: string);
    function TryPairRevision(const AAccount: string; out ARevision: Int64): Boolean;
    procedure DetachDevice(const APeer, AAccount: string);
    function MemberGroupIds(const AOwner, AAccount, ALink: string): TArray<string>;
    function AccessMembers(AIncludeMembers: SmallInt; const AOwner: string): TArray<TAccessMembersRow>;
    function DeviceIds(const AAccount: string): TArray<string>;
    function Contacts(const AOwner: string): TArray<TContactsRow>;
    function RecentTexts(const AOwner, AOther: string): TArray<TRecentTextsRow>;
    function DirectHistory(ABefore: Int64; const AOwner, AOther: string; ALimit: Integer): TArray<TDirectHistoryRow>;
    function DeliveryTargets(const APeer, ACert, AOwner: string; ACopyOnly: Boolean;
      AOffset: Integer): TArray<TDeliveryTargetsRow>;
    function TrustedFriends: TArray<TTrustedFriendsRow>;
    function GroupIds: TArray<string>;
    function GroupRemovals: TArray<TGroupRemovalsRow>;
    function PendingGroupTexts(const AGroup: string; ARevision: Int64; const ALocal, APeer: string): TArray<string>;
    function GroupHistory(const AGroup: string; ABefore: Int64; ALimit: Integer): TArray<TGroupHistoryRow>;
    function InvitationPeers(const ALocal, AAccount: string): TArray<TInvitationPeersRow>;
    function LocalAccounts: TArray<string>;
    function FileTargets: TArray<TFileTargetsRow>;
    function Operation(const AId: string): TArray<TOperationRow>;
    function PendingOperations: TArray<string>;
    function Pairing(const AId: string): TArray<TPairingRow>;
    procedure EnsureAccountSchema;
    procedure WriteAccessGroup(const AOwner, AId, AName: string);
    procedure EnsureBlogSchema;
    function ReadLocal: TBlogLocalView;
    function ReadLocalArticle(const AArticleId: string): TBlogArticle;
    function SaveCategory(const ACategory: TBlogCategory; const AAccessOwner: string): string;
    procedure DeleteCategory(const ACategoryId: string);
    function SaveArticle(const AArticle: TBlogArticle): string;
    procedure DeleteArticle(const AArticleId: string);
    procedure SetBlocked(const APeerId: string; ABlocked: Boolean; const ALocalId: string);
    function Probe(const APeerId: string): TBlogStatus;
    function Subscribe(const APeerId: string; ASubscribe: Boolean; const ALocalId: string): TBlogStatus;
    function ListArticles(const APeerId: string; AOffset: Integer;
      AProof: UInt64; AResolve: TResolveSubject): TBlogPage;
    function OpenArticle(const APeerId, AArticleId: string;
      AProof: UInt64; AResolve: TResolveSubject): TBlogArticleInfo;
    function ReadChunk(const APeerId, AArticleId, ARevisionId, AImageId: string;
      AOffset: Integer; AProof: UInt64; AResolve: TResolveSubject): string;
    function ReadShares: TLocalShares;
    procedure SaveShare(const AShare: TLocalShare; const AOwner: string);
    procedure DeleteShare(const AShareId: string);
    function NextMessageSequence: Int64;
    function ReadAppState(const AKey: string): string;
    procedure WriteAppState(const AKey, AValue: string);
    procedure DeleteChatHistory(const AChatId, AChatState: string);
    function AddMessage(const AChatId: string;
      const AMessage: TChatMessage): Boolean;
    function ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
    function ReadHistory(const AChatId: string; ABefore: Int64;
      ALimit: Integer): TArray<TChatMessage>;
    function ReadImage(const AChatId: string; ASequence: Int64): TBytes;
    function ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
    procedure SetPeerSuperNode(const APeerId: TGUID; AEnabled: Boolean);
    function SaveAutoSuperNode(const APeerId: TGUID;
      const AEndpoint: TPeerEndpoint): Boolean;
    procedure ClearAutoSuperNode(const APeerId: TGUID);
    procedure ResetAutoSuperNodes;
    procedure SaveSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
    function ReadPeerPublicKey(const APeerId: TGUID): string;
    procedure SavePeerPublicKey(const APeerId: TGUID;
      const AName, AKey, AExpected: string);
    procedure MarkFriend(const APeerId: string);
    procedure SaveApprovedFriend(const APeerId, AFriendRequests: string);
    procedure RemoveFriend(const APeerId, AFriendRequests: string);
    procedure SavePeerEndpoint(const APeerId: TGUID; const AName: string;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
    function SaveObservedPeerEndpoint(const APeerId: TGUID;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope): Boolean;
    procedure ImportWanPeers(const APeers: TArray<TStoredPeer>; const ALocalId: TGUID);
    function ReadPeers(AOnlySuperNodes: Boolean;
      const APeerId: string): TArray<TStoredPeer>;
    function IsAccountTransfer(const AId: string): Boolean;
    function ChatEpoch(const AChat: string; AMember: Integer): Int64;
    function SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
          const ASign: TFunc<TChatMessage, string>): Boolean;
    function SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
      ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
    function HasChatStreams(const AChat: string): Boolean;
    function NeededRanges(const AChat, APage: string): TArray<string>;
    function ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
      const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
    procedure OpenAndImport(const APath: string; const AStopping: TFunc<Boolean>);
    function Contains(const AId: string): Boolean;
    procedure Archive(const AId: string);
  end;

implementation

{$R *.dfm}

uses
  System.NetEncoding, System.Variants, System.JSON, System.DateUtils, System.StrUtils,
  FireDAC.Stan.StorageJSON,
  FireDAC.ConsoleUI.Wait, IdGlobal, Winapi.Windows, P2P.Json, P2P.Protocol, P2P.Blog.Data;

{$REGION '连接、事务与查询管理'}

{作用：建立生命周期锁。使用位置：数据模块首次使用。
 实现方法：串行管理实例的取得与最后一次归还。写入时间：2026-12-30 18:30。}
class constructor TMdNetelLocal.Initialize;
begin
  FInstanceLock := TCriticalSection.Create;
end;

{作用：释放生命周期锁。使用位置：进程退出。
 实现方法：模块由持有方关闭，测试登记表不拥有对象。写入时间：2026-12-30 18:30。}
class destructor TMdNetelLocal.Finalize;
begin
  FTestNodes.Free;
  FInstanceLock.Free;
end;

{作用：限制直接创建。使用位置：Delphi 设计器及运行期构造入口。
 实现方法：运行期只允许工厂线程构造，调用方从 OpenDatabase 取得引用。写入时间：2026-12-30 20:14。}
constructor TMdNetelLocal.Create(AOwner: TComponent);
begin
  if (FOpeningThread <> GetCurrentThreadId) and
    not (Assigned(AOwner) and (csDesigning in AOwner.ComponentState)) then
    raise EInvalidOpException.Create('请通过 OpenDatabase 获取本机数据模块');
  inherited Create(AOwner);
end;

{作用：取得主库。使用位置：通讯线程及本机验证。
 实现方法：同一文件复用现有数据模块及连接。写入时间：2026-12-30 18:30。}
class function TMdNetelLocal.OpenDatabase(const ADatabasePath, AVendorLibrary: string): TMdNetelLocal;
begin
  Result := OpenConnection(ADatabasePath, AVendorLibrary, 'OpenOrCreate', True);
end;

{作用：串行取得或首次打开本机库。使用位置：主存储及隔离验证。
 实现方法：初始化成功才登记，生产进程仅有一个槽位。多节点诊断显式登记不同的测试库。
 写入时间：2026-12-30 18:50。}
class function TMdNetelLocal.OpenConnection(const ADatabasePath, AVendorLibrary, AMode: string;
  AInitialize: Boolean): TMdNetelLocal;
var
  AKey: string;
begin
  AKey := UpperCase(ExpandFileName(ADatabasePath));
  FInstanceLock.Acquire;
  try
    Result := FInstance;
    if Assigned(FTestNodes) then
      FTestNodes.TryGetValue(AKey, Result);
    if Assigned(Result) then
    begin
      if Result.FDatabaseKey <> AKey then
        raise EInvalidOpException.Create('本机数据模块已连接其他数据库');
      if AMode = 'Create' then
        raise EInvalidOpException.Create('不能重新创建已打开的数据库');
      Inc(Result.FUsers);
      Exit;
    end;

    FOpeningThread := GetCurrentThreadId;
    try
      Result := TMdNetelLocal.Create(nil);
    finally
      FOpeningThread := 0;
    end;
    try
      Result.FDatabaseKey := AKey;
      Result.FLock := TCriticalSection.Create;
      Result.FLock.Acquire;
      try
        Result.OpenMain(ADatabasePath, AVendorLibrary, AMode, AInitialize);
      finally
        Result.FLock.Release;
      end;
      Result.FUsers := 1;
      if Assigned(FTestNodes) then
        FTestNodes.Add(AKey, Result)
      else
        FInstance := Result;
    except
      Result.Free;
      raise;
    end;
  finally
    FInstanceLock.Release;
  end;
end;

{作用：共享本机数据模块。使用位置：文件删除索引。
 实现方法：仅增加当前实例的持有计数，不复制连接或参数。写入时间：2026-12-30 20:14。}
function TMdNetelLocal.Retain: TMdNetelLocal;
begin
  FInstanceLock.Acquire;
  try
    Inc(FUsers);
    Result := Self;
  finally
    FInstanceLock.Release;
  end;
end;

{作用：归还模块引用。使用位置：主存储、删除索引和验证程序退出。
 实现方法：最后一个引用关闭连接，关闭完成前阻止再次打开。写入时间：2026-12-30 20:14。}
class procedure TMdNetelLocal.ReleaseDatabase(var ALocal: TMdNetelLocal);
var
  AInstance: TMdNetelLocal;
begin
  FInstanceLock.Acquire;
  try
    AInstance := ALocal;
    ALocal := nil;
    if not Assigned(AInstance) then
      Exit;
    Dec(AInstance.FUsers);
    if AInstance.FUsers <> 0 then
      Exit;
    if Assigned(FTestNodes) then
      FTestNodes.Remove(AInstance.FDatabaseKey)
    else
      FInstance := nil;
    AInstance.Free;
  finally
    FInstanceLock.Release;
  end;
end;

{作用：关闭唯一连接。使用位置：最后一次归还或打开失败。
 实现方法：持数据库锁断开连接，随后释放驱动和临界区。写入时间：2026-12-30 18:30。}
procedure TMdNetelLocal.BeforeDestruction;
begin
  try
    if Assigned(FLock) then
    begin
      FLock.Acquire;
      try
        LocalConnection.Close;
      finally
        FLock.Release;
      end;
    end;
  finally
    FDriver.Free;
    FLock.Free;
    inherited;
  end;
end;

{作用：串行执行一笔业务变更。使用位置：账号和授权操作。
 实现方法：同线程可重入数据方法，异常回滚后释放库锁。写入时间：2026-12-30 18:30。}
procedure TMdNetelLocal.Transact(const AWork: TProc);
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      AWork();
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：创建临时查询。使用位置：持锁的数据模块方法。
 实现方法：参数赋值前取得当前 SQL 的实际类型和长度。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.Query(const ASql: string): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  try
    Result.DisableControls;
    try
      Result.Connection := LocalConnection;
      Result.SQL.Text := ASql;
      Result.Prepare;
      for var AIndex := 0 to Result.Params.Count - 1 do
        if Result.Params[AIndex].DataType = ftUnknown then
          raise EDatabaseError.CreateFmt('无法确定参数 %d 的类型', [AIndex + 1]);
    finally
      Result.EnableControls;
    end;
  except
    Result.Free;
    raise;
  end;
end;

{作用：绑定已知类型参数。使用位置：模块内的固定和动态 SQL。
 实现方法：核对参数数量，保留驱动返回的类型和空值语义。写入时间：2026-12-30 18:30。}
procedure TMdNetelLocal.BindValues(AQuery: TFDQuery; const AValues: array of Variant);
var
  AIndex: Integer;
  AParam: TFDParam;
begin
  AQuery.DisableControls;
  try
    if AQuery.Params.Count <> Length(AValues) then
      raise EDatabaseError.Create('本机数据库语句与参数数量不一致');
    for AIndex := 0 to High(AValues) do
    begin
      AParam := AQuery.Params[AIndex];
      if AParam.DataType = ftUnknown then
        raise EDatabaseError.CreateFmt('无法确定参数 %d 的类型', [AIndex + 1]);
      if VarIsNull(AValues[AIndex]) then
        AParam.Clear
      else
        AParam.Value := AValues[AIndex];
    end;
  finally
    AQuery.EnableControls;
  end;
end;

{作用：创建带实参查询。使用位置：持锁的读写操作。
 实现方法：准备和赋值分开，绑定失败立即回收。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.Query(const ASql: string; const AValues: array of Variant): TFDQuery;
begin
  Result := Query(ASql);
  try
    Result.DisableControls;
    try
      BindValues(Result, AValues);
    finally
      Result.EnableControls;
    end;
  except
    Result.Free;
    raise;
  end;
end;

{作用：读取单值。使用位置：存在性检查和业务标量读取。
 实现方法：字段按 FireDAC 自动创建的类型取值，未命中返回 NULL。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.Scalar(const ASql: string; const AValues: array of Variant): Variant;
begin
  FLock.Acquire;
  try
    var AQuery := Query(ASql, AValues);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        if AQuery.Eof or AQuery.Fields[0].IsNull then
          Result := Null
        else if AQuery.Fields[0].DataType in [ftWideString, ftFixedWideChar, ftWideMemo] then
          Result := AQuery.Fields[0].AsWideString
        else
          Result := AQuery.Fields[0].Value;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取无参标量。使用位置：模式检查。实现方法：沿用统一读取。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.Scalar(const ASql: string): Variant;
begin
  Result := Scalar(ASql, []);
end;

{作用：读取可空数值。使用位置：关系版本。实现方法：空值按零处理。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.NumberOrZero(const ASql: string; const AValues: array of Variant): Int64;
begin
  var AValue := Scalar(ASql, AValues);
  if VarIsNull(AValue) then
    Exit(0);
  Result := AValue;
end;

{作用：读取可空文本。使用位置：账号资料。实现方法：空值按空串处理。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.TextValue(const ASql: string; const AValues: array of Variant): string;
begin
  Result := VarToStr(Scalar(ASql, AValues));
end;

{作用：执行动态变更。使用位置：增删改操作。
 实现方法：在库锁内完成准备、绑定、执行和回收。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.RunSQL(const ASql: string; const AValues: array of Variant): Integer;
begin
  FLock.Acquire;
  try
    var AQuery := Query(ASql, AValues);
    try
      AQuery.DisableControls;
      try
        AQuery.ExecSQL;
        Result := AQuery.RowsAffected;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：执行无参变更。使用位置：数据库迁移。
 实现方法：无外来参数，交给连接直接执行。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.RunSQL(const ASql: string): Integer;
begin
  FLock.Acquire;
  try
    Result := LocalConnection.ExecSQL(ASql);
  finally
    FLock.Release;
  end;
end;

{作用：执行设计器中的写入语句。使用位置：名称与账号正文。
 实现方法：先准备再赋值，锁覆盖查询整个生命周期。写入时间：2026-12-30 18:30。}
function TMdNetelLocal.ExecuteFixed(AQuery: TFDQuery; const AValues: array of Variant): Integer;
begin
  FLock.Acquire;
  try
    AQuery.DisableControls;
    try
      AQuery.Prepare;
      BindValues(AQuery, AValues);
      AQuery.ExecSQL;
      Result := AQuery.RowsAffected;
    finally
      AQuery.EnableControls;
    end;
  finally
    FLock.Release;
  end;
end;

{$ENDREGION}

{$REGION '基础存储'}

{作用：打开数据库并升级业务表结构。
 使用位置：应用组装与存储测试。
 实现方法：默认按本地路径打开或创建。显式指定测试服务器时通过 TCP 打开既有库。
 写入时间：2026-12-07 16:40（补注）。}
procedure TMdNetelLocal.OpenMain(const ADatabasePath, AVendorLibrary, AMode: string; AInitialize: Boolean);
var
  ATestServer, ATestPassword: string;
begin
  FDriver := TFDPhysFBDriverLink.Create(nil);
  FDriver.VendorLib := AVendorLibrary;
  LocalConnection.LoginPrompt := False;
  LocalConnection.Params.Values['DriverID'] := 'FB';
  LocalConnection.Params.Values['Database'] := ADatabasePath;
  LocalConnection.Params.Values['User_Name'] := 'SYSDBA';
  LocalConnection.Params.Values['CharacterSet'] := 'UTF8';
  LocalConnection.Params.Values['OpenMode'] := AMode;
  ATestServer := GetEnvironmentVariable('NETEL_TEST_FIREBIRD_SERVER');
  if AInitialize and (ATestServer <> '') then
  begin
    ATestPassword := GetEnvironmentVariable('NETEL_TEST_FIREBIRD_PASSWORD');
    if ATestPassword = '' then
      raise EArgumentException.Create('NETEL_TEST_FIREBIRD_PASSWORD is required for Firebird TCP tests');
    LocalConnection.Params.Values['Protocol'] := 'TCPIP';
    LocalConnection.Params.Values['Server'] := ATestServer;
    LocalConnection.Params.Values['Password'] := ATestPassword;
    LocalConnection.Params.Values['OpenMode'] := 'Open';
  end;
  LocalConnection.Open;
  if not AInitialize then
    Exit;
  EnsureSchema;
  EnsureMessageSequenceSchema;
  EnsureMessageImageSchema;
  EnsureMessageVoiceSchema;
  EnsureMessageTimeSchema;
  if Scalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''CHAT_STREAM''') = 0 then
  begin
    LocalConnection.StartTransaction;
    try
      RunSQL('create table CHAT_STREAM (STREAM_ID bigint generated by default as identity primary key, CHAT_ID varchar(38) not null, MEMBER_ID integer not null, EPOCH bigint not null, unique (CHAT_ID, MEMBER_ID, EPOCH))');
      RunSQL('create table CHAT_LOCAL_SEND (CHAT_ID varchar(38) not null, MEMBER_ID integer not null, STREAM_ID bigint not null references CHAT_STREAM, LAST_SEQ bigint not null, primary key (CHAT_ID, MEMBER_ID))');
      RunSQL('alter table CHAT_MESSAGE add AUDIENCE integer');
      RunSQL('alter table CHAT_MESSAGE add AUTHOR_PROOF varchar(96)');
      RunSQL('alter table CHAT_MESSAGE add STREAM_ID bigint references CHAT_STREAM');
      RunSQL('create unique index CHAT_STREAM_SEQ on CHAT_MESSAGE (STREAM_ID, MESSAGE_SEQ)');
      RunSQL('create table CHAT_REMOVED (STREAM_ID bigint not null, MESSAGE_SEQ bigint not null, primary key (STREAM_ID, MESSAGE_SEQ))');
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  end;
  EnsurePeerSchema;
  EnsurePeerPublicKeySchema;
  EnsurePeerSuperNodeSchema;
  EnsureAutoSuperNodeSchema;
  EnsureShareSchema;
  EnsureAccessSchema;
end;

{作用：在现有连接上初始化持久索引并一次性导入旧记录。使用位置：删除队列启动。
 实现方法：校验每条完整旧记录，将导入和完成状态作为同一事务提交。
 写入时间：2026-12-18 18:30。}
procedure TMdNetelLocal.OpenAndImport(const APath: string; const AStopping: TFunc<Boolean>);
const
  AIdLength = 38;
  ARecordLength = AIdLength + 1;
  AImportKey = 'file-removal-index-v1';
  AUpsert = 'update or insert into FILE_REMOVAL_IDS (TRANSFER_ID) values (:ID) matching (TRANSFER_ID)';
var
  AImported, AHasTable: Boolean;
  AStream: TFileStream;
  AQuery: TFDQuery;
  ARecord: TBytes;
  AId: string;
  AAttributes, AError: DWORD;
begin
  FLock.Acquire;
  try
    AImported := Scalar(
      'select count(*) from APP_STATE where STATE_KEY = ?', [AImportKey]) <> 0;
    AHasTable := Scalar(
      'select count(*) from rdb$relations where rdb$relation_name = ''FILE_REMOVAL_IDS''') <> 0;
    if AImported then
    begin
      if not AHasTable then
        raise EInOutError.Create('FILE_REMOVAL_IDS is missing after migration');
      Exit;
    end;
    if not AHasTable then
      RunSQL('create table FILE_REMOVAL_IDS (' +
        'TRANSFER_ID varchar(38) character set ASCII not null primary key)');

    AStream := nil;
    AQuery := Query(AUpsert);
    try
      AQuery.DisableControls;
      try
        AAttributes := GetFileAttributes(PChar(APath));
        if AAttributes <> INVALID_FILE_ATTRIBUTES then
          AStream := TBufferedFileStream.Create(APath, fmOpenRead or fmShareDenyWrite)
        else
        begin
          AError := GetLastError;
          if (AError <> ERROR_FILE_NOT_FOUND) and (AError <> ERROR_PATH_NOT_FOUND) then
            RaiseLastOSError(AError);
        end;
        LocalConnection.StartTransaction;
        try
          SetLength(ARecord, ARecordLength);
          if Assigned(AStream) then
            while AStream.Size - AStream.Position >= ARecordLength do
            begin
              if AStopping() then
                Abort;
              AStream.ReadBuffer(ARecord[0], ARecordLength);
              AId := TEncoding.ASCII.GetString(ARecord, 0, AIdLength);
              if (ARecord[AIdLength] <> Ord(#10)) or not ValidId(AId) then
                raise EInOutError.CreateFmt('删除索引记录非法，零基字节偏移 %d',
                  [AStream.Position - ARecordLength]);
              AQuery.ParamByName('ID').Value := UpperCase(AId);
              AQuery.ExecSQL;
            end;
          if AStopping() then
            Abort;
          RunSQL('insert into APP_STATE (STATE_KEY, CONTENT) values (?, null)', [AImportKey]);
          LocalConnection.Commit;
        except
          LocalConnection.Rollback;
          raise;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
      AStream.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：按编号检查持久拒绝记录。使用位置：删除队列处理恢复或准入查询。
 实现方法：按唯一键查询，不读取其他编号。写入时间：2026-12-18 18:30。}
function TMdNetelLocal.Contains(const AId: string): Boolean;
begin
  FLock.Acquire;
  try
    Result := Scalar('select count(*) from FILE_REMOVAL_IDS where TRANSFER_ID = ?',
      [AId]) <> 0;
  finally
    FLock.Release;
  end;
end;

{作用：永久登记已删除编号。使用位置：删除队列归档阶段。
 实现方法：提交可重试的主键写入后，允许调用方移除独立标记。
 写入时间：2026-12-18 18:30。}
procedure TMdNetelLocal.Archive(const AId: string);
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      RunSQL('update or insert into FILE_REMOVAL_IDS (TRANSFER_ID) ' +
        'values (?) matching (TRANSFER_ID)', [AId]);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;


{作用：初始化本机基础表。使用位置：首次打开库。
 实现方法：检查 APP_STATE，缺失时在同一事务内建表。写入时间：2026-12-30 19:01（补注）。}
procedure TMdNetelLocal.EnsureSchema;
begin
  if Scalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''APP_STATE''') <> 0 then
    Exit;
  LocalConnection.StartTransaction;
  try
    RunSQL('create table APP_STATE (' +
      'STATE_KEY varchar(40) not null primary key, CONTENT blob sub_type text character set UTF8)');
    RunSQL('create table CHAT_MESSAGE (' +
      'SEQ_ID bigint generated by default as identity primary key, ' +
      'CHAT_ID varchar(38) not null, MESSAGE_ID varchar(38) not null, ' +
      'SENDER_ID varchar(38) not null, OUTGOING boolean not null, ' +
      'BODY blob sub_type text character set UTF8 not null, unique (CHAT_ID, MESSAGE_ID))');
    RunSQL('create index CHAT_MESSAGE_HISTORY on CHAT_MESSAGE (CHAT_ID, SEQ_ID)');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：升级消息结构。使用位置：存储启动。
 实现方法：在同一事务内补齐发送序号和唯一约束。写入时间：2026-12-30 19:01（补注）。}
procedure TMdNetelLocal.EnsureMessageSequenceSchema;
begin
  if Scalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''MESSAGE_SEQ''') <> 0 then
    Exit;
  LocalConnection.StartTransaction;
  try
    RunSQL('alter table CHAT_MESSAGE add MESSAGE_SEQ bigint');
    RunSQL('create sequence CHAT_SEND_SEQUENCE');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：为历史增加图片存储。使用位置：数据库启动升级。
 实现方法：同一事务中增加类型和二进制数据列，旧记录缺省为文字。
 写入时间：2026-12-01 02:39。}
procedure TMdNetelLocal.EnsureMessageImageSchema;
begin
  if Scalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''MESSAGE_KIND''') <> 0 then
    Exit;
  LocalConnection.StartTransaction;
  try
    RunSQL('alter table CHAT_MESSAGE add MESSAGE_KIND smallint default 0 not null');
    RunSQL('alter table CHAT_MESSAGE add IMAGE_DATA blob sub_type binary');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：增加语音消息正文列。使用位置：新建数据库和启动升级。
 实现方法：只添加可空列，保留已有历史。写入时间：2026-12-12 00:30。}
procedure TMdNetelLocal.EnsureMessageVoiceSchema;
begin
  if Scalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''VOICE_DATA''') <> 0 then
    Exit;
  LocalConnection.StartTransaction;
  try
    RunSQL('alter table CHAT_MESSAGE add VOICE_DATA blob sub_type binary');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：为会话摘要提供消息保存时间。使用位置：数据库启动升级。
 实现方法：增加可空时间列，原有消息保留未知时间。写入时间：2026-12-05 00:55。}
procedure TMdNetelLocal.EnsureMessageTimeSchema;
begin
  if Scalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''STORED_AT''') <> 0 then
    Exit;
  RunSQL('alter table CHAT_MESSAGE add STORED_AT timestamp');
end;

{作用：安装及升级共享配置。使用位置：Firebird 打开时。
 实现方法：旧库添加范围列并保留许可；新库在同一事务创建两表。}
procedure TMdNetelLocal.EnsureShareSchema;
begin
  if Scalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''FILE_SHARE''') <> 0 then
  begin
    if Scalar(
      'select count(*) from rdb$relation_fields where rdb$relation_name = ''FILE_SHARE'' ' +
      'and rdb$field_name = ''SHARE_SCOPE''') = 0 then
      RunSQL('alter table FILE_SHARE add SHARE_SCOPE smallint default 0 not null');
    Exit;
  end;
  LocalConnection.StartTransaction;
  try
    RunSQL('create table FILE_SHARE (' +
      'SHARE_ID varchar(38) not null primary key, ' +
      'SHARE_NAME varchar(120) character set UTF8 not null, ' +
      'LOCAL_FOLDER varchar(2048) character set UTF8 not null, ' +
      'SHARE_SCOPE smallint default 0 not null)');
    RunSQL('create table FILE_SHARE_PEER (' +
      'SHARE_ID varchar(38) not null references FILE_SHARE (SHARE_ID) on delete cascade, ' +
      'PEER_ID varchar(38) not null, primary key (SHARE_ID, PEER_ID))');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：读取共享快照。使用位置：共享管理与 RPC 服务。
 实现方法：只识别三种对外范围，旧单独授权及未知范围一律暂停。写入时间：2026-12-30 01:25。}
function TMdNetelLocal.ReadShares: TLocalShares;
var
  AQuery: TFDQuery;
  AShare: TLocalShare;
begin
  FLock.Acquire;
  try
    Result := nil;
    AQuery := Query('select SHARE_ID, SHARE_NAME, LOCAL_FOLDER, SHARE_SCOPE from FILE_SHARE order by SHARE_ID');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        while not AQuery.Eof do
        begin
          AShare := Default(TLocalShare);
          AShare.Id := AQuery.Fields[0].AsWideString;
          AShare.Name := AQuery.Fields[1].AsWideString;
          AShare.Folder := AQuery.Fields[2].AsWideString;
          case AQuery.Fields[3].AsInteger of
            Ord(ssPublic): AShare.Scope := ssPublic;
            Ord(ssFriends): AShare.Scope := ssFriends;
            Ord(ssAccessGroups):
              begin
                AShare.Scope := ssAccessGroups;
                AShare.GroupIds := Grants(arShare, AShare.Id);
              end;
          else
            AShare.Scope := ssPaused;
          end;
          Result := Result + [AShare];
          AQuery.Next;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：保存共享及完整许可。使用位置：通讯所有者执行保存操作。
 实现方法：显式绑定 Unicode 名称和路径，事务内更新共享和授权记录。
 写入时间：2026-12-01 10:00。}
procedure TMdNetelLocal.SaveShare(const AShare: TLocalShare; const AOwner: string);
var
  AQuery: TFDQuery;
begin
  FLock.Acquire;
  try
    if not (AShare.Scope in [ssPublic, ssFriends, ssAccessGroups]) or
      ((AShare.Scope = ssAccessGroups) and (AOwner = '')) then
      raise EArgumentException.Create('请选择有效的共享范围');
    LocalConnection.StartTransaction;
    try
      AQuery := Query('update or insert into FILE_SHARE (SHARE_ID, SHARE_NAME, LOCAL_FOLDER, SHARE_SCOPE) ' +
        'values (:ID, :NAME, :FOLDER, :SCOPE) matching (SHARE_ID)');
      try
        AQuery.DisableControls;
        try
          AQuery.ParamByName('ID').Value := AShare.Id;
          AQuery.ParamByName('NAME').Value := AShare.Name;
          AQuery.ParamByName('FOLDER').Value := AShare.Folder;
          AQuery.ParamByName('SCOPE').Value := Ord(AShare.Scope);
          AQuery.ExecSQL;
        finally
          AQuery.EnableControls;
        end;
      finally
        AQuery.Free;
      end;
      RunSQL('delete from FILE_SHARE_PEER where SHARE_ID = :ID', [AShare.Id]);
      ReplaceGrants(arShare, AShare.Id, AOwner, AShare.GroupIds);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：删除共享和许可。使用位置：通讯所有者执行取消共享。
 实现方法：删除父行，由外键级联删除许可。写入时间：2026-12-01 10:00。}
procedure TMdNetelLocal.DeleteShare(const AShareId: string);
begin
  FLock.Acquire;
  try
    DeleteResource(arShare, AShareId);
  finally
    FLock.Release;
  end;
end;

{$REGION '聊天记录入库与同步'}

const
  CHAT_LAST_NUMBER = (Int64(1) shl 62) - 1;

function ChatRandom(AAlgorithm: Pointer; ABuffer: Pointer; ASize, AFlags: Cardinal): Integer;
  stdcall; external 'bcrypt.dll' name 'BCryptGenRandom';

{作用：识别同键异文。使用位置：重复入库。实现方法：与原始载荷比对，保留首次提交并记录冲突。写入时间：2026-12-23 22:46。}
procedure TMdNetelLocal.CheckDuplicate(AStream: Int64; const AMessage: TChatMessage);
var
  AData: TFDQuery;
  ASame: Boolean;
  AStored, AIncoming: TBytes;
begin
  AData := Query('select MESSAGE_KIND,BODY,IMAGE_DATA,VOICE_DATA from CHAT_MESSAGE ' +
    'where STREAM_ID=:S and MESSAGE_SEQ=:N');
  try
    AData.DisableControls;
    try
      AData.ParamByName('S').Value := AStream;
      AData.ParamByName('N').Value := AMessage.MessageSeq;
      AData.Open;
      ASame := not AData.Eof and (AData.Fields[0].AsInteger = Ord(AMessage.Kind));
      if ASame then
        case AMessage.Kind of
          cmText: ASame := AData.Fields[1].AsWideString = AMessage.Body;
          cmImage:
            begin
              AStored := AData.Fields[2].AsBytes;
              AIncoming := AMessage.ImageData;
            end;
          cmVoice:
            begin
              AStored := AData.Fields[3].AsBytes;
              AIncoming := AMessage.VoiceData;
            end;
        end;
      if ASame and (AMessage.Kind <> cmText) then
        ASame := (Length(AStored) = Length(AIncoming)) and CompareMem(Pointer(AStored), Pointer(AIncoming), Length(AStored));
      if not ASame then
        OutputDebugString(PChar(Format('chat.conflict stream=%d seq=%d', [AStream, AMessage.MessageSeq])));
    finally
      AData.EnableControls;
    end;
  finally
    AData.Free;
  end;
end;

{作用：映射消息代。使用位置：实时与历史入库。实现方法：按三元组查找或创建。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.StreamId(const AChat: string; AMember: Integer; AEpoch: Int64): Int64;
const
  LOOKUP = 'select coalesce(max(STREAM_ID),0) from CHAT_STREAM where CHAT_ID=? and MEMBER_ID=? and EPOCH=?';
begin
  if (AMember <= 0) or (AEpoch = 0) then
    raise EArgumentException.Create('Invalid chat stream');
  Result := Scalar(LOOKUP, [AChat, AMember, AEpoch]);
  if Result <> 0 then
    Exit;
  RunSQL('insert into CHAT_STREAM(CHAT_ID,MEMBER_ID,EPOCH) values(?,?,?)',
    [AChat, AMember, AEpoch]);
  Result := Scalar(LOOKUP, [AChat, AMember, AEpoch]);
end;

{作用：取得或新建当前代。使用位置：开会话和发信。实现方法：仅信任本机写游标。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.ChatEpoch(const AChat: string; AMember: Integer): Int64;
var
  AOwn: Boolean;
  AStream: Int64;
begin
  FLock.Acquire;
  try
    AOwn := not LocalConnection.InTransaction;
    if AOwn then
      LocalConnection.StartTransaction;
    try
      Result := Scalar('select coalesce(max(S.EPOCH),0) from CHAT_LOCAL_SEND L ' +
        'join CHAT_STREAM S on S.STREAM_ID=L.STREAM_ID where L.CHAT_ID=? and L.MEMBER_ID=?',
        [AChat, AMember]);
      if Result = 0 then
      begin
        repeat
          if ChatRandom(nil, @Result, SizeOf(Result), 2) <> 0 then
            raise EInOutError.Create('Cannot generate chat epoch');
        until (Result <> 0) and (Scalar('select count(*) from CHAT_STREAM ' +
          'where CHAT_ID=? and MEMBER_ID=? and EPOCH=?', [AChat, AMember, Result]) = 0);
        AStream := StreamId(AChat, AMember, Result);
        RunSQL('insert into CHAT_LOCAL_SEND(CHAT_ID,MEMBER_ID,STREAM_ID,LAST_SEQ) ' +
          'values(?,?,?,0)', [AChat, AMember, AStream]);
      end;
      if AOwn then
        LocalConnection.Commit;
    except
      if AOwn then
        LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：提交本机消息。使用位置：发送入口。实现方法：同事务增加计数并写入，返回是否换代。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
      const ASign: TFunc<TChatMessage, string>): Boolean;
var
  ALast: Int64;
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      AMessage.Epoch := ChatEpoch(AChat, AMessage.MemberId);
      ALast := Scalar('select LAST_SEQ from CHAT_LOCAL_SEND where CHAT_ID=? and MEMBER_ID=?',
        [AChat, AMessage.MemberId]);
      Result := ALast >= CHAT_LAST_NUMBER;
      if Result then
      begin
        RunSQL('delete from CHAT_LOCAL_SEND where CHAT_ID=? and MEMBER_ID=?', [AChat, AMessage.MemberId]);
        AMessage.Epoch := ChatEpoch(AChat, AMessage.MemberId);
        ALast := 0;
      end;
      AMessage.MessageSeq := ALast + 1;
      RunSQL('update CHAT_LOCAL_SEND set LAST_SEQ=? where CHAT_ID=? and MEMBER_ID=?',
        [AMessage.MessageSeq, AChat, AMessage.MemberId]);
      if Assigned(ASign) then
        AMessage.AuthorProof := ASign(AMessage);
      if not AddMessage(AChat, AMessage) then
        raise EInOutError.Create('Duplicate outgoing message');
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：还原一页。使用位置：同步接收。实现方法：只加载 FireDAC 原生 JSON。写入时间：2026-12-23 22:20。}
procedure TMdNetelLocal.LoadChatPage(ATable: TFDMemTable; const APage: string);
var
  AStream: TStringStream;
begin
  ATable.DisableControls;
  try
    AStream := TStringStream.Create(APage, TEncoding.UTF8);
    try
      ATable.LoadFromStream(AStream, sfJSON);
      ATable.First;
      if ATable.RecordCount > 64 then
        raise EArgumentException.Create('Too many rows');
    finally
      AStream.Free;
    end;
  finally
    ATable.EnableControls;
  end;
end;

{作用：规范化区间。使用位置：RPC 查询。实现方法：只允许有限的十进制数值。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.ChatFilter(const ARanges: string): string;
var
  ARange: string;
  AParts: TArray<string>;
  AMember: Integer;
  AEpoch, AFirst, ALast: Int64;
begin
  Result := '';
  if (ARanges = '') or (Length(ARanges) > 4096) or (Length(ARanges.Split([';'])) > 32) then
    raise EArgumentException.Create('Invalid ranges');
  for ARange in ARanges.Split([';']) do
  begin
    AParts := ARange.Split([',']);
    if Length(AParts) <> 4 then
      raise EArgumentException.Create('Invalid range');
    AMember := StrToInt(AParts[0]);
    AEpoch := StrToInt64(AParts[1]);
    AFirst := StrToInt64(AParts[2]);
    ALast := StrToInt64(AParts[3]);
    if ALast = 0 then
      ALast := CHAT_LAST_NUMBER;
    if (AMember < 1) or (AEpoch = 0) or (AFirst < 1) or (ALast < AFirst) or (ALast > CHAT_LAST_NUMBER) then
      raise EArgumentException.Create('Invalid range bounds');
    if Result <> '' then
      Result := Result + ' or ';
    Result := Result + Format('(S.MEMBER_ID=%d and S.EPOCH=%d and M.MESSAGE_SEQ between %d and %d)',
      [AMember, AEpoch, AFirst, ALast]);
  end;
  Result := ' and (' + Result + ')';
end;

{作用：导出目录或数据。使用位置：PullMessages。实现方法：固定本地行上界，按键翻页，按序列化大小缩页。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
  ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
var
  ASql, AFilter: string;
  AData: TFDQuery;
  ATable: TFDMemTable;
  AStream: TStringStream;
  ALast: Int64;
begin
  FLock.Acquire;
  try
    if (ALimit < 1) or (ALimit > 64) or (AAfter < 0) or (AMax < 0) then
      raise EArgumentException.Create('Invalid chat page');
    AUpper := AMax;
    if AUpper = 0 then
      AUpper := Scalar('select coalesce(max(SEQ_ID),0) from CHAT_MESSAGE where CHAT_ID=?', [AChat]);
    if AMode = 'ranges' then
      AFilter := ChatFilter(ARanges)
    else if not ((AMode = 'streams') or (AMode = 'all')) or (ARanges <> '') then
      raise EArgumentException.Create('Invalid chat query');
    repeat
      if AMode = 'streams' then
        ASql := 'S.STREAM_ID as PAGE_KEY,S.MEMBER_ID,S.EPOCH,min(M.MESSAGE_SEQ) as MIN_SEQ,max(M.MESSAGE_SEQ) as MAX_SEQ ' +
          'from CHAT_STREAM S join CHAT_MESSAGE M on M.STREAM_ID=S.STREAM_ID ' +
          'where S.CHAT_ID=:C and M.AUDIENCE>=:V and M.SEQ_ID<=:U and S.STREAM_ID>:P ' +
          'group by S.STREAM_ID,S.MEMBER_ID,S.EPOCH order by S.STREAM_ID'
      else
        ASql := 'M.SEQ_ID as PAGE_KEY,S.MEMBER_ID,S.EPOCH,M.MESSAGE_SEQ,M.MESSAGE_KIND,M.BODY,M.AUDIENCE,M.AUTHOR_PROOF,' +
          'M.IMAGE_DATA,M.VOICE_DATA from CHAT_MESSAGE M join CHAT_STREAM S on M.STREAM_ID=S.STREAM_ID ' +
          'where M.CHAT_ID=:C and M.AUDIENCE>=:V and M.SEQ_ID<=:U and M.SEQ_ID>:P' + AFilter + ' order by M.SEQ_ID';
      AData := Query(Format('select first %d ', [ALimit]) + ASql);
      try
        AData.DisableControls;
        try
          AData.ParamByName('C').Value := AChat;
          AData.ParamByName('V').Value := AViewer;
          AData.ParamByName('U').Value := AUpper;
          AData.ParamByName('P').Value := AAfter;
          AData.Open;
          ATable := TFDMemTable.Create(nil);
          try
            ATable.DisableControls;
            try
              ATable.CopyDataSet(AData, [coStructure, coRestart, coAppend]);
              ATable.Last;
              ANext := 0;
              if ATable.RecordCount = ALimit then
                ANext := ATable.Fields[0].AsLargeInt;
              AStream := TStringStream.Create('', TEncoding.UTF8);
              try
                ATable.SaveToStream(AStream, sfJSON);
                Result := AStream.DataString;
                ALast := AStream.Size;
              finally
                AStream.Free;
              end;
              if ALast <= 620000 then
                Exit;
              if ALimit = 1 then
                raise EInOutError.CreateFmt('Oversized chat row %d', [ATable.Fields[0].AsLargeInt]);
              ALimit := ALimit div 2;
            finally
              ATable.EnableControls;
            end;
          finally
            ATable.Free;
          end;
        finally
          AData.EnableControls;
        end;
      finally
        AData.Free;
      end;
    until False;
  finally
    FLock.Release;
  end;
end;

{作用：判断是否首次恢复。使用位置：目录查询后。实现方法：主动删除保留发送序列，因此不会触发全量恢复。写入时间：2026-12-23 22:47。}
function TMdNetelLocal.HasChatStreams(const AChat: string): Boolean;
begin
  FLock.Acquire;
  try
    Result := Scalar('select count(*) from CHAT_STREAM where CHAT_ID=?', [AChat]) <> 0;
  finally
    FLock.Release;
  end;
end;

{作用：计算缺口。使用位置：目录入库前。实现方法：合并实收与主动删除的有序区间。写入时间：2026-12-23 22:24。}
function TMdNetelLocal.NeededRanges(const AChat, APage: string): TArray<string>;
var
  ATable: TFDMemTable;
  AData: TFDQuery;
  AFirst, ALast, AValue, AEpoch: Int64;
  AMember: Integer;
  ABatch: string;
  ACount: Integer;

  {作用：加入一个缺口。使用位置：区间扫描。实现方法：每批最多 32 段。写入时间：2026-12-23 22:24。}
  procedure AddGap(AEnd: Int64);
  begin
    if Length(Result) >= 128 then
      Exit;
    if ABatch <> '' then
      ABatch := ABatch + ';';
    ABatch := ABatch + Format('%d,%d,%d,%d', [AMember, AEpoch, AFirst, AEnd]);
    Inc(ACount);
    if ACount = 32 then
    begin
      Result := Result + [ABatch];
      ABatch := '';
      ACount := 0;
    end;
  end;

begin
  FLock.Acquire;
  try
    Result := nil;
    ACount := 0;
    ATable := TFDMemTable.Create(nil);
    try
      ATable.DisableControls;
      try
        LoadChatPage(ATable, APage);
        while not ATable.Eof do
        begin
          AMember := ATable.FieldByName('MEMBER_ID').AsInteger;
          AEpoch := ATable.FieldByName('EPOCH').AsLargeInt;
          ALast := ATable.FieldByName('MAX_SEQ').AsLargeInt;
          if (ALast < 1) or (ALast > CHAT_LAST_NUMBER) or (AMember < 1) or (AEpoch = 0) then
            raise EArgumentException.Create('Invalid chat directory');
          AData := Query('select M.MESSAGE_SEQ from CHAT_MESSAGE M join CHAT_STREAM S on S.STREAM_ID=M.STREAM_ID ' +
            'where S.CHAT_ID=:C and S.MEMBER_ID=:N and S.EPOCH=:E union all ' +
            'select R.MESSAGE_SEQ from CHAT_REMOVED R join CHAT_STREAM S on S.STREAM_ID=R.STREAM_ID ' +
            'where S.CHAT_ID=:C and S.MEMBER_ID=:N and S.EPOCH=:E order by 1');
          try
            AData.DisableControls;
            try
              AData.ParamByName('C').Value := AChat;
              AData.ParamByName('N').Value := AMember;
              AData.ParamByName('E').Value := AEpoch;
              AData.Open;
              AFirst := ATable.FieldByName('MIN_SEQ').AsLargeInt;
              if (AFirst < 1) or (AFirst > ALast) then
                raise EArgumentException.Create('Invalid chat lower bound');
              while not AData.Eof and (AFirst <= ALast) do
              begin
                AValue := AData.Fields[0].AsLargeInt;
                if AValue < AFirst then
                begin
                  AData.Next;
                  Continue;
                end;
                if AValue > ALast then
                  Break;
                if AValue > AFirst then
                  AddGap(AValue - 1);
                AFirst := AValue + 1;
                AData.Next;
              end;
              if AFirst <= ALast then
                AddGap(ALast);
            finally
              AData.EnableControls;
            end;
          finally
            AData.Free;
          end;
          ATable.Next;
        end;
        if ABatch <> '' then
          Result := Result + [ABatch];
      finally
        ATable.EnableControls;
      end;
    finally
      ATable.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：批量导入。使用位置：历史 RPC 响应。实现方法：按原作者映射本地状态并整页提交。写入时间：2026-12-23 22:24。}
function TMdNetelLocal.ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
  const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
var
  ATable: TFDMemTable;
  ARow: TChatMessage;
  AKind: Integer;
begin
  FLock.Acquire;
  try
    Result := False;
    ATable := TFDMemTable.Create(nil);
    try
      ATable.DisableControls;
      try
        LoadChatPage(ATable, APage);
        LocalConnection.StartTransaction;
        try
          while not ATable.Eof do
          begin
            ARow := Default(TChatMessage);
            ARow.MemberId := ATable.FieldByName('MEMBER_ID').AsInteger;
            ARow.Epoch := ATable.FieldByName('EPOCH').AsLargeInt;
            ARow.MessageSeq := ATable.FieldByName('MESSAGE_SEQ').AsLargeInt;
            AKind := ATable.FieldByName('MESSAGE_KIND').AsInteger;
            if (ARow.MemberId < 1) or (ARow.MemberId > Length(AMembers)) or (ARow.Epoch = 0) or
              (ARow.MessageSeq < 1) or (ARow.MessageSeq > CHAT_LAST_NUMBER) or
              ((AKind <> Ord(cmText)) and (AKind <> Ord(cmVoice)) and (AKind <> Ord(cmImage))) then
              raise EArgumentException.Create('Invalid chat record');
            ARow.Sender := AMembers[ARow.MemberId - 1];
            ARow.Outgoing := ARow.Sender = ALocal;
            ARow.Kind := TChatMessageKind(AKind);
            ARow.Audience := ATable.FieldByName('AUDIENCE').AsInteger;
            ARow.AuthorProof := ATable.FieldByName('AUTHOR_PROOF').AsWideString;
            ARow.Body := ATable.FieldByName('BODY').AsWideString;
            ARow.ImageData := ATable.FieldByName('IMAGE_DATA').AsBytes;
            ARow.VoiceData := ATable.FieldByName('VOICE_DATA').AsBytes;
            if not AValidate(ARow) then
            begin
              OutputDebugString('chat.pull rejected row');
              ATable.Next;
              Continue;
            end;
            if AddMessage(AChat, ARow) then
              Result := True;
            ATable.Next;
          end;
          LocalConnection.Commit;
        except
          LocalConnection.Rollback;
          raise;
        end;
      finally
        ATable.EnableControls;
      end;
    finally
      ATable.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{$ENDREGION}

{作用：预留本机消息编号。使用位置：发送消息。
 实现方法：使用 Firebird 序列取得下一个不可循环的值。写入时间：2026-12-30 19:01（补注）。}
function TMdNetelLocal.NextMessageSequence: Int64;
begin
  FLock.Acquire;
  try
    Result := Scalar('select next value for CHAT_SEND_SEQUENCE from RDB$DATABASE');
    if (Result <= 0) or (Result >= (Int64(1) shl 62)) then
      raise EInOutError.Create('Outgoing message sequence is exhausted');
  finally
    FLock.Release;
  end;
end;

{作用：生成消息唯一键。使用位置：保存和去重。
 实现方法：将发送者 GUID 的 16 字节与序号的 8 字节一起做 Base64 编码。写入时间：2026-12-30 19:01（补注）。}
function SequenceMessageKey(const ASender: string; ASequence: Int64): string;
var
  AId: TGUID;
  ABytes: TBytes;
begin
  AId := StringToGUID(ASender);
  SetLength(ABytes, SizeOf(AId) + SizeOf(ASequence));
  Move(AId, ABytes[0], SizeOf(AId));
  Move(ASequence, ABytes[SizeOf(AId)], SizeOf(ASequence));
  Result := TNetEncoding.Base64.EncodeBytesToString(ABytes);
end;

{作用：恢复状态。使用位置：应用启动。
 实现方法：按键读取状态文档。写入时间：2026-12-30 19:01（补注）。}
function TMdNetelLocal.ReadAppState(const AKey: string): string;
var
  AData: TFDQuery;
begin
  FLock.Acquire;
  try
    AData := Query('select CONTENT from APP_STATE where STATE_KEY = :K');
    try
      AData.DisableControls;
      try
        AData.ParamByName('K').Value := AKey;
        AData.Open;
        Result := AData.Fields[0].AsWideString;
      finally
        AData.EnableControls;
      end;
    finally
      AData.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：保存状态。使用位置：身份、联系人与会话更新。
 实现方法：按主键插入或更新完整文档。写入时间：2026-12-30 19:01（补注）。}
procedure TMdNetelLocal.WriteAppState(const AKey, AValue: string);
var
  AData: TFDQuery;
begin
  FLock.Acquire;
  try
    AData := Query('update or insert into APP_STATE (STATE_KEY, CONTENT) ' +
      'values (:K, :V) matching (STATE_KEY)');
    try
      AData.DisableControls;
      try
        AData.ParamByName('K').Value := AKey;
        AData.ParamByName('V').Value := AValue;
        AData.ExecSQL;
      finally
        AData.EnableControls;
      end;
    finally
      AData.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：删除本机会话消息。使用位置：通讯所有者删除聊天列表项时。
 实现方法：在同一事务删除消息及图片，并保存更新后的会话列表状态。写入时间：2026-12-06 22:29。}
procedure TMdNetelLocal.DeleteChatHistory(const AChatId, AChatState: string);
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      RunSQL('insert into CHAT_REMOVED select STREAM_ID, MESSAGE_SEQ from CHAT_MESSAGE ' +
        'where CHAT_ID = ? and STREAM_ID is not null', [AChatId]);
      RunSQL('delete from CHAT_MESSAGE where CHAT_ID = ?', [AChatId]);
      WriteAppState('chats', AChatState);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：绑定聊天附件参数。使用位置：插入消息行。
 实现方法：为适用类型绑定二进制流，其余类型保持 NULL。写入时间：2026-12-12 00:30。}
procedure TMdNetelLocal.BindChatAttachment(AParam: TFDParam; AInclude: Boolean; const ABytes: TBytes);
var
  AStream: TBytesStream;
begin
  if AParam.DataType <> ftBlob then
    raise EDatabaseError.Create('聊天附件参数应为二进制 BLOB');
  if not AInclude then
  begin
    AParam.Clear;
    Exit;
  end;
  AStream := TBytesStream.Create(ABytes);
  try
    AParam.LoadFromStream(AStream, AParam.DataType);
  finally
    AStream.Free;
  end;
end;


{作用：保存聊天消息。使用位置：本机发送或接收消息。
 实现方法：用唯一约束判重并处理冲突。写入时间：2026-12-30 19:01（补注）。}
function TMdNetelLocal.AddMessage(const AChatId: string;
  const AMessage: TChatMessage): Boolean;
var
  AData: TFDQuery;
  AKey: string;
  AStream: Int64;
begin
  FLock.Acquire;
  try
    AStream := 0;
    if AMessage.Epoch <> 0 then
    begin
      AStream := StreamId(AChatId, AMessage.MemberId, AMessage.Epoch);
      if Scalar('select count(*) from CHAT_REMOVED where STREAM_ID=? and MESSAGE_SEQ=?',
        [AStream, AMessage.MessageSeq]) <> 0 then
        Exit(False);
      AKey := IntToHex(AStream, 16) + IntToHex(AMessage.MessageSeq, 16);
    end
    else if AMessage.MessageSeq > 0 then
      AKey := SequenceMessageKey(AMessage.Sender, AMessage.MessageSeq)
    else
      AKey := AMessage.Id;
    AData := Query('insert into CHAT_MESSAGE (CHAT_ID, MESSAGE_ID, SENDER_ID, OUTGOING, BODY, ' +
      'AUDIENCE, AUTHOR_PROOF, STREAM_ID, MESSAGE_SEQ, MESSAGE_KIND, IMAGE_DATA, VOICE_DATA, STORED_AT) ' +
      'values (:CHAT, :MID, :SENDER, :OUTGOING, :BODY, :AUDIENCE, :PROOF, :STREAM, :MSEQ, :KIND, :PIC, :VOICE, ' +
      'cast(current_timestamp as timestamp))');
    try
      AData.DisableControls;
      try
        AData.ParamByName('CHAT').Value := AChatId;
        AData.ParamByName('MID').Value := AKey;
        AData.ParamByName('AUDIENCE').Value := AMessage.Audience;
        AData.ParamByName('PROOF').Value := AMessage.AuthorProof;
        AData.ParamByName('STREAM').Value := AStream;
        if AStream = 0 then
          AData.ParamByName('STREAM').Clear;
        AData.ParamByName('MSEQ').Value := AMessage.MessageSeq;
        if AMessage.MessageSeq = 0 then
          AData.ParamByName('MSEQ').Clear;
        AData.ParamByName('SENDER').Value := AMessage.Sender;
        AData.ParamByName('OUTGOING').Value := AMessage.Outgoing;
        AData.ParamByName('BODY').Value := AMessage.Body;
        AData.ParamByName('KIND').Value := Ord(AMessage.Kind);
        BindChatAttachment(AData.ParamByName('PIC'), AMessage.Kind = cmImage, AMessage.ImageData);
        BindChatAttachment(AData.ParamByName('VOICE'), AMessage.Kind = cmVoice, AMessage.VoiceData);
        try
          AData.ExecSQL;
          Result := True;
        except
          on AError: EFDDBEngineException do
          begin
            if AError.Kind <> ekUKViolated then
              raise;
            if AStream <> 0 then
              CheckDuplicate(AStream, AMessage);
            Result := False;
          end;
        end;
      finally
        AData.EnableControls;
      end;
    finally
      AData.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取各会话最后一次收信的本机入库序号。使用位置：聊天服务恢复与收发交错后的刷新。
 实现方法：空 ID 一次汇总全部会话，指定 ID 时只查询该会话，不读取消息正文。写入时间：2026-12-21 23:07。}
function TMdNetelLocal.ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
var
  ASql: string;
  AData: TFDQuery;
  AItems: TList<TIncomingSequence>;
  AItem: TIncomingSequence;
begin
  FLock.Acquire;
  try
    ASql := 'select CHAT_ID, max(SEQ_ID) from CHAT_MESSAGE where OUTGOING = false';
    if AChatId <> '' then
      ASql := ASql + ' and CHAT_ID = :CHAT';
    AItems := TList<TIncomingSequence>.Create;
    try
      AData := Query(ASql + ' group by CHAT_ID');
      try
        AData.DisableControls;
        try
          if AChatId <> '' then
            AData.ParamByName('CHAT').Value := AChatId;
          AData.Open;
          while not AData.Eof do
          begin
            AItem.ChatId := AData.Fields[0].AsWideString;
            AItem.Sequence := AData.Fields[1].AsLargeInt;
            AItems.Add(AItem);
            AData.Next;
          end;
          Result := AItems.ToArray;
        finally
          AData.EnableControls;
        end;
      finally
        AData.Free;
      end;
    finally
      AItems.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取消息分页。使用位置：打开会话或加载历史。
 实现方法：限制返回行数，按序号读取并恢复为显示顺序。写入时间：2026-12-30 19:01（补注）。}
function TMdNetelLocal.ReadHistory(const AChatId: string; ABefore: Int64;
  ALimit: Integer): TArray<TChatMessage>;
var
  AData: TFDQuery;
  AMessages: TList<TChatMessage>;
  AItem: TChatMessage;
begin
  FLock.Acquire;
  try
    if (ALimit < 1) or (ALimit > 200) then
      raise EArgumentOutOfRangeException.Create('History page limit must be 1..200');
    if ABefore = 0 then
      ABefore := High(Int64);
    AMessages := TList<TChatMessage>.Create;
    try
      AData := Query(Format('select first %d SEQ_ID, MESSAGE_ID, SENDER_ID, OUTGOING, BODY, MESSAGE_SEQ, MESSAGE_KIND, STORED_AT, ' +
        '(select EPOCH from CHAT_STREAM S where S.STREAM_ID=CHAT_MESSAGE.STREAM_ID), ' +
        '(select MEMBER_ID from CHAT_STREAM S where S.STREAM_ID=CHAT_MESSAGE.STREAM_ID) ' +
        'from CHAT_MESSAGE where CHAT_ID = :CHAT and SEQ_ID < :BEFORE order by SEQ_ID desc', [ALimit]));
      try
        AData.DisableControls;
        try
          AData.ParamByName('CHAT').Value := AChatId;
          AData.ParamByName('BEFORE').Value := ABefore;
          AData.Open;
          while not AData.Eof do
          begin
            AItem := Default(TChatMessage);
            AItem.Sequence := AData.Fields[0].AsLargeInt;
            AItem.Id := AData.Fields[1].AsWideString;
            AItem.Sender := AData.Fields[2].AsWideString;
            AItem.Outgoing := AData.Fields[3].AsBoolean;
            AItem.Body := AData.Fields[4].AsWideString;
            AItem.MessageSeq := AData.Fields[5].AsLargeInt;
            case AData.Fields[6].AsInteger of
              Ord(cmImage): AItem.Kind := cmImage;
              Ord(cmVoice): AItem.Kind := cmVoice;
            end;
            if not AData.Fields[7].IsNull then
              AItem.StoredAt := AData.Fields[7].AsDateTime;
            AItem.Epoch := AData.Fields[8].AsLargeInt;
            AItem.MemberId := AData.Fields[9].AsInteger;
            AMessages.Add(AItem);
            AData.Next;
          end;
        finally
          AData.EnableControls;
        end;
      finally
        AData.Free;
      end;
      AMessages.Reverse;
      Result := AMessages.ToArray;
    finally
      AMessages.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：按会话及行序号读取 JPEG。使用位置：缩略图及大图请求。
 实现方法：通过主键读取一个 BLOB，限制返回的字节数。写入时间：2026-12-01 02:39。}
function TMdNetelLocal.ReadImage(const AChatId: string; ASequence: Int64): TBytes;
begin
  FLock.Acquire;
  try
    Result := ReadAttachment(AChatId, 'IMAGE_DATA', ASequence, Ord(cmImage), CHAT_IMAGE_MAX_BYTES);
  finally
    FLock.Release;
  end;
end;

{作用：读取点播的录音。使用位置：聊天历史点击。
 实现方法：按本地行序号和会话查找有界语音 BLOB。写入时间：2026-12-12 00:30。}
function TMdNetelLocal.ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
begin
  FLock.Acquire;
  try
    Result := ReadAttachment(AChatId, 'VOICE_DATA', ASequence, Ord(cmVoice), CHAT_VOICE_MAX_BYTES);
  finally
    FLock.Release;
  end;
end;

{作用：读取指定附件。使用位置：缩略图、大图及语音点播。
 实现方法：列名只来自内部常量，匹配会话、行和类型后读取有界 BLOB。
 写入时间：2026-12-12 00:30。}
function TMdNetelLocal.ReadAttachment(const AChatId, AColumn: string; ASequence: Int64;
  AKind, AMaxBytes: Integer): TBytes;
var
  AData: TFDQuery;
  AStream: TStream;
begin
  Result := nil;
  AData := Query('select ' + AColumn + ' from CHAT_MESSAGE where CHAT_ID = :CHAT ' +
    'and SEQ_ID = :SEQ and MESSAGE_KIND = :KIND');
  try
    AData.DisableControls;
    try
      AData.ParamByName('CHAT').Value := AChatId;
      AData.ParamByName('SEQ').Value := ASequence;
      AData.ParamByName('KIND').Value := AKind;
      AData.Open;
      if AData.Eof or AData.Fields[0].IsNull then
        Exit;
      AStream := AData.CreateBlobStream(AData.Fields[0], bmRead);
      try
        if (AStream.Size <= 0) or (AStream.Size > AMaxBytes) then
          Exit;
        SetLength(Result, AStream.Size);
        AStream.ReadBuffer(Result[0], Length(Result));
      finally
        AStream.Free;
      end;
    finally
      AData.EnableControls;
    end;
  finally
    AData.Free;
  end;
end;

{作用：为新库和旧库创建 Peer 表。
 使用位置：Firebird 存储启动时。
 实现方法：检查表是否存在，并在事务中添加表和端点约束。
 写入时间：2026-11-24 19:04。}
procedure TMdNetelLocal.EnsurePeerSchema;
begin
  if Scalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''P2P_PEER''') <> 0 then
    Exit;
  LocalConnection.StartTransaction;
  try
    RunSQL('create table P2P_PEER (' +
      'PEER_ID char(38) character set ASCII not null primary key, ' +
      'PEER_NAME varchar(120) character set UTF8, ' +
      'LAN_IP varchar(15), LAN_PORT integer, WAN_IP varchar(15), WAN_PORT integer, ' +
      'ADDED_AT timestamp default current_timestamp not null, ' +
      'IS_FRIEND boolean default false not null, ' +
      'IS_SUPER_NODE boolean default false not null, ' +
      'check ((LAN_IP is null and LAN_PORT is null) or ' +
      '(LAN_IP is not null and LAN_PORT is not null and LAN_PORT between 1 and 65535)), ' +
      'check ((WAN_IP is null and WAN_PORT is null) or ' +
      '(WAN_IP is not null and WAN_PORT is not null and WAN_PORT between 1 and 65535)))');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

const
  ENDPOINT_COLUMNS: array[TPeerEndpointScope] of string = ('LAN', 'WAN');

{作用：迁移公钥列。使用位置：打开 Firebird 库后。
 实现方法：检查元数据，首次添加可空字段。写入时间：2026-12-02 00:56。}
procedure TMdNetelLocal.EnsurePeerPublicKeySchema;
begin
  if Scalar('select count(*) from rdb$relation_fields ' +
    'where rdb$relation_name = ''P2P_PEER'' and rdb$field_name = ''PUBLIC_KEY''') = 0 then
    RunSQL('alter table P2P_PEER add PUBLIC_KEY varchar(44) character set ASCII');
end;

{作用：升级超级节点字段。使用位置：Firebird 启动。
 实现方法：旧库在一个事务中添加默认关闭的布尔列。写入时间：2026-12-12 16:50。}
procedure TMdNetelLocal.EnsurePeerSuperNodeSchema;
begin
  if Scalar('select count(*) from rdb$relation_fields ' +
    'where rdb$relation_name = ''P2P_PEER'' and rdb$field_name = ''IS_SUPER_NODE''') <> 0 then
    Exit;
  LocalConnection.StartTransaction;
  try
    RunSQL('alter table P2P_PEER add IS_SUPER_NODE boolean default false not null');
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：添加自动资格状态。使用位置：打开 Firebird 后。
 实现方法：分列检查元数据，旧记录保留为手动来源。写入时间：2026-12-13 13:35。}
procedure TMdNetelLocal.EnsureAutoSuperNodeSchema;
const
  FIND_COLUMN = 'select count(*) from rdb$relation_fields ' +
    'where rdb$relation_name = ''P2P_PEER'' and rdb$field_name = ?';
begin
  if Scalar(FIND_COLUMN, ['AUTO_SUPER_VERIFIED_AT']) = 0 then
    RunSQL('alter table P2P_PEER add AUTO_SUPER_VERIFIED_AT timestamp');
  if Scalar(FIND_COLUMN, ['AUTO_SUPER_SUPPRESSED']) = 0 then
    RunSQL('alter table P2P_PEER add AUTO_SUPER_SUPPRESSED ' +
      'boolean default false not null');
end;

{作用：设置已知节点的本地目录角色。使用位置：本地管理入口。
 实现方法：仅更新指定 GUID 的角色字段。写入时间：2026-12-12 16:50。}
procedure TMdNetelLocal.SetPeerSuperNode(const APeerId: TGUID; AEnabled: Boolean);
begin
  FLock.Acquire;
  try
    RunSQL('update P2P_PEER set IS_SUPER_NODE = ?, ' +
      'AUTO_SUPER_VERIFIED_AT = null, AUTO_SUPER_SUPPRESSED = ? where PEER_ID = ?',
      [AEnabled, not AEnabled, GUIDToString(APeerId)]);
  finally
    FLock.Release;
  end;
end;

{作用：写入刚完成验证的自动超级节点。使用位置：通讯所有者。
 实现方法：单条更新保存 WAN 端点及资格，保留手动来源及用户取消决定。
 写入时间：2026-12-13 13:35。}
function TMdNetelLocal.SaveAutoSuperNode(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint): Boolean;
begin
  FLock.Acquire;
  try
    Result := RunSQL('update P2P_PEER set WAN_IP = ?, WAN_PORT = ?, ' +
      'IS_SUPER_NODE = true, AUTO_SUPER_VERIFIED_AT = localtimestamp where PEER_ID = ? ' +
      'and not AUTO_SUPER_SUPPRESSED and (not IS_SUPER_NODE or AUTO_SUPER_VERIFIED_AT is not null)',
      [AEndpoint.IP, AEndpoint.Port, GUIDToString(APeerId)]) > 0;
  finally
    FLock.Release;
  end;
end;

{作用：清除失效的自动资格。使用位置：后台复核或地址变化。
 实现方法：仅改变曾自动验证的行，保留 Peer 和手动标记。写入时间：2026-12-13 13:35。}
procedure TMdNetelLocal.ClearAutoSuperNode(const APeerId: TGUID);
begin
  FLock.Acquire;
  try
    RunSQL('update P2P_PEER set IS_SUPER_NODE = false, AUTO_SUPER_VERIFIED_AT = null ' +
      'where PEER_ID = ? and AUTO_SUPER_VERIFIED_AT is not null', [GUIDToString(APeerId)]);
  finally
    FLock.Release;
  end;
end;

{作用：使上次进程验证的资格失效。使用位置：Netel 读取启动名册前。
 实现方法：清除自动资格，手动标记和主动取消状态继续持久化。
 写入时间：2026-12-13 13:35。}
procedure TMdNetelLocal.ResetAutoSuperNodes;
begin
  FLock.Acquire;
  try
    RunSQL('update P2P_PEER set IS_SUPER_NODE = false, AUTO_SUPER_VERIFIED_AT = null ' +
      'where AUTO_SUPER_VERIFIED_AT is not null');
  finally
    FLock.Release;
  end;
end;

{作用：保存超级节点地址和角色。使用位置：本地管理入口。
 实现方法：在同一事务中复用端点更新和角色写入，保留其它 Peer 字段。
 写入时间：2026-12-13 06:01。}
procedure TMdNetelLocal.SaveSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      SavePeerEndpoint(APeerId, '', AEndpoint, pesWan, False);
      SetPeerSuperNode(APeerId, True);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取已绑定的公钥。使用位置：导入及身份协商。
 实现方法：按 GUID 查找可空列。写入时间：2026-12-02 00:56。}
function TMdNetelLocal.ReadPeerPublicKey(const APeerId: TGUID): string;
var
  AQuery: TFDQuery;
begin
  FLock.Acquire;
  try
    AQuery := Query('select PUBLIC_KEY from P2P_PEER where PEER_ID = :ID');
    try
      AQuery.DisableControls;
      try
        AQuery.ParamByName('ID').Value := GUIDToString(APeerId);
        AQuery.Open;
        Result := AQuery.Fields[0].AsWideString;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：保存已确认的远端身份。使用位置：公钥导入。
 实现方法：在事务内比较原绑定，只更新身份字段。写入时间：2026-12-02 00:56。}
procedure TMdNetelLocal.SavePeerPublicKey(const APeerId: TGUID;
  const AName, AKey, AExpected: string);
var
  AQuery: TFDQuery;
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      if ReadPeerPublicKey(APeerId) <> AExpected then
        raise EInvalidOpException.Create('已保存的公钥发生变化，请重新导入');
      AQuery := Query('update or insert into P2P_PEER (PEER_ID, PEER_NAME, PUBLIC_KEY) ' +
        'values (:ID, :NAME, :PUBKEY) matching (PEER_ID)');
      try
        AQuery.DisableControls;
        try
          AQuery.ParamByName('ID').Value := GUIDToString(APeerId);
          AQuery.ParamByName('NAME').Value := AName;
          AQuery.ParamByName('PUBKEY').Value := AKey;
          AQuery.ExecSQL;
        finally
          AQuery.EnableControls;
        end;
      finally
        AQuery.Free;
      end;
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：持久化已批准好友。使用位置：好友决定处理。
 实现方法：按 Peer ID 更新标记并保留端点。写入时间：2026-11-30 12:00。}
procedure TMdNetelLocal.MarkFriend(const APeerId: string);
var
  AQuery: TFDQuery;
begin
  FLock.Acquire;
  try
    AQuery := Query('update or insert into P2P_PEER (PEER_ID, IS_FRIEND) ' +
      'values (:ID, true) matching (PEER_ID)');
    try
      AQuery.DisableControls;
      try
        AQuery.ParamByName('ID').Value := APeerId;
        AQuery.ExecSQL;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：保存批准的好友关系。使用位置：通讯所有者处理批准和回执。
 实现方法：同一事务保存好友标记和申请状态。写入时间：2026-12-06 23:05。}
procedure TMdNetelLocal.SaveApprovedFriend(const APeerId, AFriendRequests: string);
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      MarkFriend(APeerId);
      WriteAppState('friend-requests', AFriendRequests);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：从数据库移除好友关系。使用位置：通讯所有者处理删除好友时。
 实现方法：在同一事务清除好友标记和旧申请，保留 Peer 身份。写入时间：2026-12-06 22:16。}
procedure TMdNetelLocal.RemoveFriend(const APeerId, AFriendRequests: string);
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      RunSQL('update P2P_PEER set IS_FRIEND = false where PEER_ID = ?', [APeerId]);
      WriteAppState('friend-requests', AFriendRequests);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：保存一个已识别的 Peer 端点。
 使用位置：通讯所有者线程处理手工添加或发现结果时。
 实现方法：按 GUID 更新本次提供的端点，首次写入由数据库生成添加时间。
 写入时间：2026-11-24 19:04。}
procedure TMdNetelLocal.SavePeerEndpoint(const APeerId: TGUID; const AName: string;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
var
  AQuery: TFDQuery;
  AColumns, AValues, APrefix: string;
  AStoreName: Boolean;
begin
  FLock.Acquire;
  try
    if IsEqualGUID(APeerId, TGUID.Empty) then
      raise EArgumentException.Create('Peer GUID must be nonzero');
    if (AEndpoint.IP = '') or (AEndpoint.IP = '0.0.0.0') or
      (MakeCanonicalIPv4Address(AEndpoint.IP) <> AEndpoint.IP) or (AEndpoint.Port = 0) then
      raise EArgumentException.Create('Invalid Peer IPv4 endpoint');
    APrefix := ENDPOINT_COLUMNS[AScope];
    AStoreName := (AName <> '') and (ReadPeerPublicKey(APeerId) = '');
    AColumns := 'PEER_ID, ' + APrefix + '_IP, ' + APrefix + '_PORT';
    AValues := ':ID, :IP, :PORT';
    if AStoreName then
    begin
      AColumns := AColumns + ', PEER_NAME';
      AValues := AValues + ', :NAME';
    end;
    if AIsFriend then
    begin
      AColumns := AColumns + ', IS_FRIEND';
      AValues := AValues + ', true';
    end;
    AQuery := Query('update or insert into P2P_PEER (' + AColumns +
      ') values (' + AValues + ') matching (PEER_ID)');
    try
      AQuery.DisableControls;
      try
        AQuery.ParamByName('ID').Value := GUIDToString(APeerId);
        AQuery.ParamByName('IP').Value := AEndpoint.IP;
        AQuery.ParamByName('PORT').Value := AEndpoint.Port;
        if AStoreName then
          AQuery.ParamByName('NAME').Value := AName;
        AQuery.ExecSQL;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：按身份和作用域保存有变化的 UDP 源端点。
 使用位置：通讯所有者线程处理 LAN、目录和已就绪的 Stable 连接。
 实现方法：仅比较和写入地址与端口，保留业务层维护的名称。
 写入时间：2026-11-25 16:30。}
function TMdNetelLocal.SaveObservedPeerEndpoint(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope): Boolean;
var
  APrefix, ASql: string;
begin
  FLock.Acquire;
  try
    APrefix := ENDPOINT_COLUMNS[AScope];
    ASql := 'select count(*) from P2P_PEER where PEER_ID = ?' +
      ' and ' + APrefix + '_IP = ? and ' + APrefix + '_PORT = ?';
    Result := Scalar(ASql,
      [GUIDToString(APeerId), AEndpoint.IP, Integer(AEndpoint.Port)]) = 0;
    if Result then
      SavePeerEndpoint(APeerId, '', AEndpoint, AScope, False);
  finally
    FLock.Release;
  end;
end;

{作用：原子导入一次目录查询。使用位置：通讯所有者完成所有 RPC 页之后。
 实现方法：事务中按 GUID 写入 WAN 地址，保留已有其他字段并跳过本机。
 写入时间：2026-11-25 17:00。}
procedure TMdNetelLocal.ImportWanPeers(const APeers: TArray<TStoredPeer>; const ALocalId: TGUID);
var
  APeer: TStoredPeer;
begin
  FLock.Acquire;
  try
    if Length(APeers) = 0 then
      Exit;
    LocalConnection.StartTransaction;
    try
      for APeer in APeers do
        if not IsEqualGUID(APeer.Id, ALocalId) then
          SaveObservedPeerEndpoint(APeer.Id, APeer.Wan, pesWan);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取已保存的 Peer。
 使用位置：应用启动恢复候选端点或查询名单时。
 实现方法：一次查询读取身份、地址、添加日期和好友状态。
 写入时间：2026-11-24 19:04。}
function TMdNetelLocal.ReadPeers(AOnlySuperNodes: Boolean;
  const APeerId: string): TArray<TStoredPeer>;
var
  AQuery: TFDQuery;
  AItems: TList<TStoredPeer>;
  APeer: TStoredPeer;
  ASql: string;
begin
  FLock.Acquire;
  try
    AItems := TList<TStoredPeer>.Create;
    try
      ASql := 'select PEER_ID, PEER_NAME, LAN_IP, LAN_PORT, WAN_IP, WAN_PORT, ' +
        'ADDED_AT, IS_FRIEND, PUBLIC_KEY, IS_SUPER_NODE, AUTO_SUPER_VERIFIED_AT, ' +
        'AUTO_SUPER_SUPPRESSED from P2P_PEER where 1 = 1';
      if AOnlySuperNodes then
        ASql := ASql + ' and IS_SUPER_NODE = true';
      if APeerId <> '' then
        ASql := ASql + ' and PEER_ID = :ID';
      AQuery := Query(ASql + ' order by ADDED_AT, PEER_ID');
      try
        AQuery.DisableControls;
        try
          if APeerId <> '' then
            AQuery.ParamByName('ID').Value := APeerId;
          AQuery.Open;
          while not AQuery.Eof do
          begin
            APeer.Id := StringToGUID(AQuery.Fields[0].AsWideString);
            APeer.Name := AQuery.Fields[1].AsWideString;
            APeer.Lan.IP := AQuery.Fields[2].AsWideString;
            APeer.Lan.Port := AQuery.Fields[3].AsInteger;
            APeer.Wan.IP := AQuery.Fields[4].AsWideString;
            APeer.Wan.Port := AQuery.Fields[5].AsInteger;
            APeer.AddedAt := AQuery.Fields[6].AsDateTime;
            APeer.IsFriend := AQuery.Fields[7].AsBoolean;
            APeer.PublicKey := AQuery.Fields[8].AsWideString;
            APeer.IsSuperNode := AQuery.Fields[9].AsBoolean;
            APeer.AutoSuperVerifiedAt := AQuery.Fields[10].AsDateTime;
            APeer.AutoSuperSuppressed := AQuery.Fields[11].AsBoolean;
            AItems.Add(APeer);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AQuery.EnableControls;
        end;
      finally
        AQuery.Free;
      end;
    finally
      AItems.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：识别依赖账号的文件任务。使用位置：账号服务不可用时的文件恢复。
 实现方法：仅检查原任务编号，查询失败不放行。写入时间：2026-12-28 02:58。}
function TMdNetelLocal.IsAccountTransfer(const AId: string): Boolean;
begin
  FLock.Acquire;
  try
    try
      Result := Scalar('select count(*) from NETEL_ACCOUNT_FILE_TARGET where TRANSFER_ID=?',
        [AId]) <> 0;
    except
      on Exception do
        Result := True;
    end;
  finally
    FLock.Release;
  end;
end;

{$ENDREGION}

{$REGION 'Blog 分类与文章存储'}

const
  ARTICLE_COLUMNS = 'A.ARTICLE_ID, A.CATEGORY_ID, C.CATEGORY_NAME, A.TITLE';
  ARTICLE_SOURCE = ' from BLOG_ARTICLE A join BLOG_CATEGORY C on C.CATEGORY_ID = A.CATEGORY_ID';
  CATEGORY_VISIBILITY = 'coalesce(C.VISIBILITY, case when C.IS_PUBLIC then 1 else 0 end)';
  ARTICLE_VISIBLE = 'C.CATEGORY_ID <> ''' + BLOG_PRIVATE_ID + ''' and (' + CATEGORY_VISIBILITY + ' in (2, :VISIBLE) or (C.VISIBILITY=3 and exists (' +
    'select 1 from NETEL_ACCESS_GRANT R join NETEL_ACCESS_GROUP G on G.GROUP_ID=R.GROUP_ID ' +
    'join NETEL_ACCESS_MEMBER M on M.GROUP_ID=G.GROUP_ID where R.RESOURCE_KIND=1 ' +
    'and R.RESOURCE_ID=C.CATEGORY_ID and G.OWNER_ID=:OWNER_ID and M.ACCOUNT_ID=:READER_ID ' +
    'and M.LINK_ID=:LINK_ID)))';
  ARTICLE_ORDER = ' order by A.UPDATED_AT desc, A.ARTICLE_ID desc';

{作用：读取正文或图片的字节数。使用位置：远端文章目录。
 实现方法：OCTET_LENGTH 对 BLOB 返回 BIGINT，校验后再交给协议 Integer 字段。写入时间：2026-12-30 18:45。}
function TMdNetelLocal.BlobLength(ALength: Int64): Integer;
begin
  if (ALength < 0) or (ALength > High(Integer)) then
    raise ERangeError.Create('文章或图片的字节数超出协议范围');
  Result := Integer(ALength);
end;

{作用：确保内置私密分类存在。使用位置：新旧库初始化。
 实现方法：使用固定编号，名称冲突时换后缀，不接管原分类。写入时间：2026-12-30 01:30。}
procedure TMdNetelLocal.EnsurePrivateCategory;
var
  AName: string;
  AIndex: Integer;
  AQuery: TFDQuery;
begin
  if Scalar('select count(*) from BLOG_CATEGORY where CATEGORY_ID=?',
    [BLOG_PRIVATE_ID]) <> 0 then
    Exit;
  AName := BLOG_PRIVATE_NAME;
  AIndex := 1;
  AQuery := Query('select CATEGORY_ID from BLOG_CATEGORY where CATEGORY_NAME=:NAME');
  try
    AQuery.DisableControls;
    try
      repeat
        AQuery.ParamByName('NAME').Value := AName;
        AQuery.Open;
        if AQuery.Eof then
          Break;
        AQuery.Close;
        Inc(AIndex);
        AName := BLOG_PRIVATE_NAME + ' ' + IntToStr(AIndex);
      until False;
    finally
      AQuery.EnableControls;
    end;
  finally
    AQuery.Free;
  end;
  WriteCategory(BLOG_PRIVATE_ID, AName, bvPrivate);
end;

{作用：为新旧数据库安装 Blog 模式。使用位置：应用初始化。
 实现方法：为新库创建四张表和分页索引，为旧分类表补可见性字段。写入时间：2026-12-01 16:34。}
procedure TMdNetelLocal.EnsureBlogSchema;
begin
  FLock.Acquire;
  try
    EnsureAccessSchema;
    if Scalar(
      'select count(*) from rdb$relations where rdb$relation_name = ''BLOG_CATEGORY''') <> 0 then
    begin
      if Scalar('select count(*) from rdb$relation_fields ' +
        'where rdb$relation_name = ''BLOG_CATEGORY'' and rdb$field_name = ''VISIBILITY''') = 0 then
        RunSQL('alter table BLOG_CATEGORY add VISIBILITY smallint');
      EnsurePrivateCategory;
      Exit;
    end;
    LocalConnection.StartTransaction;
    try
      RunSQL('create table BLOG_CATEGORY (CATEGORY_ID varchar(38) not null primary key, ' +
        'CATEGORY_NAME varchar(80) character set UTF8 not null unique, ' +
        'IS_PUBLIC boolean not null, VISIBILITY smallint)');
      RunSQL('create table BLOG_ARTICLE (ARTICLE_ID varchar(38) not null primary key, ' +
        'CATEGORY_ID varchar(38) not null references BLOG_CATEGORY (CATEGORY_ID), ' +
        'TITLE varchar(160) character set UTF8 not null, ' +
        'MARKDOWN_BODY blob sub_type text character set UTF8 not null, ' +
        'REVISION_ID varchar(38) not null, ' +
        'UPDATED_AT timestamp not null)');
      RunSQL('create descending index BLOG_ARTICLE_ORDER on BLOG_ARTICLE (UPDATED_AT, ' +
        'ARTICLE_ID)');
      RunSQL('create table BLOG_IMAGE (ARTICLE_ID varchar(38) not null references BLOG_ARTICLE (ARTICLE_ID) on delete cascade, ' +
        'IMAGE_ID varchar(38) not null, ' +
        'IMAGE_DATA blob sub_type binary not null, ' +
        'primary key (ARTICLE_ID, ' +
        'IMAGE_ID))');
      RunSQL('create table BLOG_SUBSCRIBER (PEER_ID varchar(38) not null primary key, ' +
        'IS_SUBSCRIBED boolean not null, ' +
        'IS_BLOCKED boolean not null)');
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
    EnsurePrivateCategory;
  finally
    FLock.Release;
  end;
end;

{作用：读取文章摘要字段。使用位置：本机和公开文章查询。
 实现方法：按共同字段顺序提取主键、分类及标题。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.ReadSummary(AQuery: TFDQuery): TBlogSummary;
begin
  AQuery.DisableControls;
  try
    Result.Id := AQuery.Fields[0].AsWideString;
    Result.CategoryId := AQuery.Fields[1].AsWideString;
    Result.CategoryName := AQuery.Fields[2].AsWideString;
    Result.Title := AQuery.Fields[3].AsWideString;
  finally
    AQuery.EnableControls;
  end;
end;

{作用：加载作者的管理视图。使用位置：本机 Blog 窗口。
 实现方法：读取分类列表、文章摘要和订阅者状态三份数据。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.ReadLocal: TBlogLocalView;
var
  AQuery: TFDQuery;
  ACategory: TBlogCategory;
  ASubscriber: TBlogSubscriber;
  AArticles: TList<TBlogSummary>;
begin
  FLock.Acquire;
  try
    Result := Default(TBlogLocalView);
    QryCategories.DisableControls;
    try
      QryCategories.Prepare;
      BindValues(QryCategories, [BLOG_PRIVATE_ID]);
      try
        QryCategories.Open;
        while not QryCategories.Eof do
        begin
          ACategory.Id := QryCategoriesCATEGORY_ID.AsWideString;
          ACategory.Name := QryCategoriesCATEGORY_NAME.AsWideString;
          ACategory.Visibility := bvPrivate;
          var AScope := QryCategoriesDISPLAY_SCOPE.AsInteger;
          if AScope in [Ord(bvAuthenticatedFriends), Ord(bvEveryone), Ord(bvAccessGroups)] then
            ACategory.Visibility := TBlogVisibility(AScope);
          ACategory.GroupIds := nil;
          if ACategory.Visibility = bvAccessGroups then
            ACategory.GroupIds := Grants(arCategory, ACategory.Id);
          Result.Categories := Result.Categories + [ACategory];
          QryCategories.Next;
        end;
      finally
        QryCategories.Close;
      end;
    finally
      QryCategories.EnableControls;
    end;
    AQuery := Query('select ' + ARTICLE_COLUMNS + ARTICLE_SOURCE + ARTICLE_ORDER);
    try
      AQuery.DisableControls;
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
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
    AQuery := Query('select PEER_ID, IS_SUBSCRIBED, IS_BLOCKED from BLOG_SUBSCRIBER order by PEER_ID');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        while not AQuery.Eof do
        begin
          ASubscriber.PeerId := AQuery.Fields[0].AsWideString;
          ASubscriber.Subscribed := AQuery.Fields[1].AsBoolean;
          ASubscriber.Blocked := AQuery.Fields[2].AsBoolean;
          Result.Subscribers := Result.Subscribers + [ASubscriber];
          AQuery.Next;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：打开本机文章及图片。使用位置：作者编辑和预览。
 实现方法：根据文章 ID 读取全文和本文章的图片。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.ReadLocalArticle(const AArticleId: string): TBlogArticle;
var
  AQuery: TFDQuery;
  AImage: TBlogImage;
begin
  FLock.Acquire;
  try
    Result := Default(TBlogArticle);
    AQuery := Query('select ' + ARTICLE_COLUMNS + ', A.MARKDOWN_BODY' +
      ARTICLE_SOURCE + ' where A.ARTICLE_ID = :ID');
    try
      AQuery.DisableControls;
      try
        AQuery.ParamByName('ID').Value := BlogId(AArticleId);
        AQuery.Open;
        if AQuery.Eof then
          raise EArgumentException.Create('文章已不存在');
        Result.Summary := ReadSummary(AQuery);
        Result.Markdown := AQuery.Fields[4].AsWideString;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
    AQuery := Query('select IMAGE_ID, IMAGE_DATA from BLOG_IMAGE where ARTICLE_ID = :ID');
    try
      AQuery.DisableControls;
      try
        AQuery.ParamByName('ID').Value := Result.Summary.Id;
        AQuery.Open;
        while not AQuery.Eof do
        begin
          AImage.Id := AQuery.Fields[0].AsWideString;
          AImage.Data := AQuery.Fields[1].AsBytes;
          Result.Images := Result.Images + [AImage];
          AQuery.Next;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：写入分类名称和可见性。使用位置：私密分类初始化及分类保存。
 实现方法：按 DFM 中由 Prepare 得到的四个参数类型绑定，保持列序。写入时间：2026-12-30 18:51。}
procedure TMdNetelLocal.WriteCategory(const AId, AName: string; AVisibility: TBlogVisibility);
begin
  ExecuteFixed(QryWriteCategory, [AId, AName, AVisibility = bvEveryone, Ord(AVisibility)]);
end;

{作用：新增或修改平级分类。使用位置：作者分类表单。
 实现方法：验证名称后按 GUID 写入名称和公开状态。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.SaveCategory(const ACategory: TBlogCategory; const AAccessOwner: string): string;
var
  AName, AOwner: string;
begin
  FLock.Acquire;
  try
    AName := Trim(ACategory.Name);
    if not ValidBlogLabel(AName, BLOG_MAX_CATEGORY) then
      raise EArgumentException.Create('请输入有效的分类名称（最多 80 字）');
    Result := BlogId(ACategory.Id);
    if Result = BLOG_PRIVATE_ID then
      raise EArgumentException.Create('内置私密分类不能修改或发布');
    if ACategory.Id = '' then
      Result := NewBlogId
    else if Result = '' then
      raise EArgumentException.Create('分类 ID 无效');
    AOwner := '';
    if ACategory.Visibility = bvAccessGroups then
    begin
      AOwner := AAccessOwner;
      if AOwner = '' then
        raise EInvalidOpException.Create('当前账号无法授权群组');
    end;
    LocalConnection.StartTransaction;
    try
      WriteCategory(Result, AName, ACategory.Visibility);
      ReplaceGrants(arCategory, Result, AOwner, ACategory.GroupIds);
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：删除空分类。使用位置：作者分类动作。
 实现方法：先检查文章引用，再删除选定分类。写入时间：2026-12-01 16:34。}
procedure TMdNetelLocal.DeleteCategory(const ACategoryId: string);
var
  AId: string;
begin
  FLock.Acquire;
  try
    AId := BlogId(ACategoryId);
    if AId = BLOG_PRIVATE_ID then
      raise EArgumentException.Create('内置私密分类不能删除');
    if AId = '' then
      raise EArgumentException.Create('分类 ID 无效');
    if Scalar('select count(*) from BLOG_ARTICLE where CATEGORY_ID = :ID',
      [AId]) <> 0 then
      raise EArgumentException.Create('请先将此分类中的文章移到其他分类，或删除文章');
    DeleteResource(arCategory, AId);
  finally
    FLock.Release;
  end;
end;

{作用：保存文章、修订和嵌入图。使用位置：作者保存。
 实现方法：过滤失去引用的图，在同一事务写入文章及引用的图。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.SaveArticle(const AArticle: TBlogArticle): string;
var
  ATitle, ACategoryId, ARevision, AImageId: string;
  AImage: TBlogImage;
  AImages: TDictionary<string, TBytes>;
  AReferences: TArray<string>;
  AQuery: TFDQuery;
  AStream: TBytesStream;
begin
  FLock.Acquire;
  try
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
      LocalConnection.StartTransaction;
      try
        AQuery := Query('update or insert into BLOG_ARTICLE ' +
          '(ARTICLE_ID, CATEGORY_ID, TITLE, MARKDOWN_BODY, REVISION_ID, UPDATED_AT) ' +
          'values (:ID, :CATEGORY, :TITLE, :BODY, :REVISION, current_timestamp) matching (ARTICLE_ID)');
        try
          AQuery.DisableControls;
          try
            AQuery.ParamByName('ID').Value := Result;
            AQuery.ParamByName('CATEGORY').Value := ACategoryId;
            AQuery.ParamByName('TITLE').Value := ATitle;
            AQuery.ParamByName('BODY').Value := AArticle.Markdown;
            AQuery.ParamByName('REVISION').Value := ARevision;
            AQuery.ExecSQL;
          finally
            AQuery.EnableControls;
          end;
        finally
          AQuery.Free;
        end;
        RunSQL('delete from BLOG_IMAGE where ARTICLE_ID = :ID', [Result]);
        AQuery := Query('insert into BLOG_IMAGE (ARTICLE_ID, IMAGE_ID, IMAGE_DATA) values (:ID, :IMAGE, :DATA)');
        try
          AQuery.DisableControls;
          try
            for AImageId in AReferences do
            begin
              AQuery.ParamByName('ID').Value := Result;
              AQuery.ParamByName('IMAGE').Value := AImageId;
              AStream := TBytesStream.Create(AImages[AImageId]);
              try
                var AData := AQuery.ParamByName('DATA');
                if AData.DataType <> ftBlob then
                  raise EDatabaseError.Create('博客图片参数应为二进制 BLOB');
                AData.LoadFromStream(AStream, AData.DataType);
              finally
                AStream.Free;
              end;
              AQuery.ExecSQL;
            end;
          finally
            AQuery.EnableControls;
          end;
        finally
          AQuery.Free;
        end;
        LocalConnection.Commit;
      except
        LocalConnection.Rollback;
        raise;
      end;
    finally
      AImages.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：删除指定文章。使用位置：作者删除动作。
 实现方法：按文章 GUID 删除，数据库级联清除图片。写入时间：2026-12-01 16:34。}
procedure TMdNetelLocal.DeleteArticle(const AArticleId: string);
var
  AId: string;
begin
  FLock.Acquire;
  try
    AId := BlogId(AArticleId);
    if AId = '' then
      raise EArgumentException.Create('文章 ID 无效');
    RunSQL('delete from BLOG_ARTICLE where ARTICLE_ID = :ID', [AId]);
  finally
    FLock.Release;
  end;
end;

{作用：取得指定 Peer 的订阅状态。使用位置：本机管理及远端权限判断。
 实现方法：按规范化 Peer ID 读取订阅和屏蔽默认值。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.ReadSubscriber(const APeerId: string): TBlogSubscriber;
var
  AQuery: TFDQuery;
begin
  Result := Default(TBlogSubscriber);
  Result.PeerId := BlogId(APeerId);
  if Result.PeerId = '' then
    Exit;
  AQuery := Query('select IS_SUBSCRIBED, IS_BLOCKED from BLOG_SUBSCRIBER where PEER_ID = :ID');
  try
    AQuery.DisableControls;
    try
      AQuery.ParamByName('ID').Value := Result.PeerId;
      AQuery.Open;
      if not AQuery.Eof then
      begin
        Result.Subscribed := AQuery.Fields[0].AsBoolean;
        Result.Blocked := AQuery.Fields[1].AsBoolean;
      end;
    finally
      AQuery.EnableControls;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：切换屏蔽状态。使用位置：订阅者管理。
 实现方法：保留该 Peer 的订阅标志，不存在时可预先屏蔽。写入时间：2026-12-01 16:34。}
procedure TMdNetelLocal.SetBlocked(const APeerId: string; ABlocked: Boolean; const ALocalId: string);
var
  ARow: TBlogSubscriber;
begin
  FLock.Acquire;
  try
    ARow := ReadSubscriber(APeerId);
    if (ARow.PeerId = '') or (ARow.PeerId = ALocalId) then
      raise EArgumentException.Create('请输入其他 Peer 的有效 ID（含大括号）');
    RunSQL('update or insert into BLOG_SUBSCRIBER ' +
      '(PEER_ID, IS_SUBSCRIBED, IS_BLOCKED) values (:ID, :SUB, :BLOCKED) matching (PEER_ID)',
      [ARow.PeerId, ARow.Subscribed, ABlocked]);
  finally
    FLock.Release;
  end;
end;

{作用：查询 Blog 是否存在及请求方状态。使用位置：BlogProbe 及订阅结果。
 实现方法：排除新库默认内置的私密分类，只返回请求方自己的标志。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.Probe(const APeerId: string): TBlogStatus;
var
  ARow: TBlogSubscriber;
begin
  FLock.Acquire;
  try
    ARow := ReadSubscriber(APeerId);
    Result.HasBlog := Scalar('select count(*) from BLOG_CATEGORY where CATEGORY_ID <> ?',
      [BLOG_PRIVATE_ID]) > 0;
    Result.Subscribed := ARow.Subscribed;
    Result.Blocked := ARow.Blocked;
  finally
    FLock.Release;
  end;
end;

{作用：更新请求方自己的订阅。使用位置：BlogSubscribe。
 实现方法：只给未屏蔽的来源修改订阅标志。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.Subscribe(const APeerId: string; ASubscribe: Boolean; const ALocalId: string): TBlogStatus;
var
  AId: string;
begin
  FLock.Acquire;
  try
    AId := BlogId(APeerId);
    Result := Probe(AId);
    if (AId = '') or (AId = ALocalId) or not Result.HasBlog or Result.Blocked or
      (Result.Subscribed = ASubscribe) then
      Exit;
    RunSQL('update or insert into BLOG_SUBSCRIBER ' +
      '(PEER_ID, IS_SUBSCRIBED, IS_BLOCKED) values (:ID, :SUB, false) matching (PEER_ID)',
      [AId, ASubscribe]);
    Result.Subscribed := ASubscribe;
  finally
    FLock.Release;
  end;
end;

{作用：绑定远端可见性参数。使用位置：列表、文章清单和分块查询。
 实现方法：所有请求可匹配公开档，仅通过好友验证的请求可同时匹配好友档。写入时间：2026-12-07 00:52。}
procedure TMdNetelLocal.BindVisibility(AQuery: TFDQuery; const APeer: string; AProof: UInt64; AResolve: TResolveSubject);
var
  ASubject: TAccessSubject;
begin
  AQuery.DisableControls;
  try
    ASubject := Default(TAccessSubject);
    if (AProof <> 0) and Assigned(AResolve) then
      ASubject := AResolve(APeer, AProof);
    AQuery.ParamByName('OWNER_ID').Value := ASubject.Owner;
    AQuery.ParamByName('READER_ID').Value := ASubject.Account;
    AQuery.ParamByName('LINK_ID').Value := ASubject.Link;
    if ASubject.Link <> '' then
      AQuery.ParamByName('VISIBLE').Value := Ord(bvAuthenticatedFriends)
    else
      AQuery.ParamByName('VISIBLE').Value := Ord(bvEveryone);
  finally
    AQuery.EnableControls;
  end;
end;

{作用：判断来源能否读取远端内容。使用位置：远端列表、正文和图片。
 实现方法：通过规范化的会话来源每次回查屏蔽标志。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.CanRead(const APeerId: string): Boolean;
var
  ARow: TBlogSubscriber;
begin
  ARow := ReadSubscriber(APeerId);
  Result := (ARow.PeerId <> '') and not ARow.Blocked;
end;

{作用：分页返回公开标题和分类。使用位置：BlogList。
 实现方法：先查屏蔽，然后稳定排序并限制每页结果数。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.ListArticles(const APeerId: string; AOffset: Integer;
  AProof: UInt64; AResolve: TResolveSubject): TBlogPage;
var
  AQuery: TFDQuery;
begin
  FLock.Acquire;
  try
    Result := Default(TBlogPage);
    if (AOffset < 0) or not CanRead(APeerId) then
      Exit;
    AQuery := Query('select first ' + IntToStr(BLOG_PAGE_SIZE + 1) + ' skip :OFFSET ' +
      ARTICLE_COLUMNS + ARTICLE_SOURCE + ' where ' + ARTICLE_VISIBLE + ARTICLE_ORDER);
    try
      AQuery.DisableControls;
      try
        BindVisibility(AQuery, APeerId, AProof, AResolve);
        AQuery.ParamByName('OFFSET').Value := AOffset;
        AQuery.Open;
        while not AQuery.Eof and (Length(Result.Articles) < BLOG_PAGE_SIZE) do
        begin
          Result.Articles := Result.Articles + [ReadSummary(AQuery)];
          AQuery.Next;
        end;
        Result.HasMore := not AQuery.Eof;
        Result.Allowed := True;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：返回公开文章的修订和下载清单。使用位置：BlogOpen。
 实现方法：在本机验证来源及分类后返回当前正文和各图片的字节数。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.OpenArticle(const APeerId, AArticleId: string;
  AProof: UInt64; AResolve: TResolveSubject): TBlogArticleInfo;
var
  AQuery: TFDQuery;
  AImage: TBlogImageInfo;
  AId: string;
begin
  FLock.Acquire;
  try
    Result := Default(TBlogArticleInfo);
    AId := BlogId(AArticleId);
    if (AId = '') or not CanRead(APeerId) then
      Exit;
    AQuery := Query('select ' + ARTICLE_COLUMNS + ', A.REVISION_ID, octet_length(A.MARKDOWN_BODY)' +
      ARTICLE_SOURCE + ' where A.ARTICLE_ID = :ID and ' + ARTICLE_VISIBLE);
    try
      AQuery.DisableControls;
      try
        BindVisibility(AQuery, APeerId, AProof, AResolve);
        AQuery.ParamByName('ID').Value := AId;
        AQuery.Open;
        if AQuery.Eof then
          Exit;
        Result.Summary := ReadSummary(AQuery);
        Result.RevisionId := AQuery.Fields[4].AsWideString;
        Result.BodyBytes := BlobLength(AQuery.Fields[5].AsLargeInt);
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
    AQuery := Query('select IMAGE_ID, octet_length(IMAGE_DATA) from BLOG_IMAGE where ARTICLE_ID = :ID');
    try
      AQuery.DisableControls;
      try
        AQuery.ParamByName('ID').Value := AId;
        AQuery.Open;
        while not AQuery.Eof do
        begin
          AImage.Id := AQuery.Fields[0].AsWideString;
          AImage.ByteCount := BlobLength(AQuery.Fields[1].AsLargeInt);
          Result.Images := Result.Images + [AImage];
          AQuery.Next;
        end;
        Result.Allowed := True;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：返回可见文章的一个分块。使用位置：BlogRead。
 实现方法：复查来源、公开分类、文章修订及图片归属后编码该块。写入时间：2026-12-01 16:34。}
function TMdNetelLocal.ReadChunk(const APeerId, AArticleId, ARevisionId, AImageId: string;
  AOffset: Integer; AProof: UInt64; AResolve: TResolveSubject): string;
var
  AQuery: TFDQuery;
  AId, ARevision, AImage: string;
  AData: TBytes;
begin
  FLock.Acquire;
  try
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
      AQuery.DisableControls;
      try
        BindVisibility(AQuery, APeerId, AProof, AResolve);
        AQuery.ParamByName('ID').Value := AId;
        AQuery.ParamByName('REVISION').Value := ARevision;
        if AImage <> '' then
          AQuery.ParamByName('IMAGE').Value := AImage;
        AQuery.Open;
        if AQuery.Eof then
          Exit;
        if AImage = '' then
          AData := TEncoding.UTF8.GetBytes(AQuery.Fields[0].AsWideString)
        else
          AData := AQuery.Fields[0].AsBytes;
        if AOffset < Length(AData) then
          Result := TNetEncoding.Base64String.EncodeBytesToString(Copy(AData, AOffset, BLOG_CHUNK_BYTES));
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{$ENDREGION}

{$REGION '账号、设备与资源授权存储'}

{作用：补齐群组授权表。使用位置：账号、共享和博客初始化。
 实现方法：按外键顺序检查并创建缺失表。写入时间：2026-12-29 20:07。}
procedure TMdNetelLocal.EnsureAccessSchema;
begin
  if Scalar('select count(*) from rdb$relations where rdb$relation_name=?',
    ['NETEL_ACCESS_STATE']) = 0 then
    RunSQL('create table NETEL_ACCESS_STATE (OWNER_ID varchar(38) not null primary key, ' +
      'GENERATION_ID varchar(38) not null, REVISION bigint not null, ' +
      'WIRE blob sub_type text character set ASCII not null)');
  if Scalar('select count(*) from rdb$relations where rdb$relation_name=?',
    ['NETEL_ACCESS_GROUP']) = 0 then
    RunSQL('create table NETEL_ACCESS_GROUP (' +
      'GROUP_ID varchar(38) not null primary key, ' +
      'OWNER_ID varchar(38) not null, ' +
      'GROUP_NAME varchar(60) character set UTF8 not null, ' +
      'unique (OWNER_ID,GROUP_NAME))');
  if Scalar('select count(*) from rdb$relations where rdb$relation_name=?',
    ['NETEL_ACCESS_MEMBER']) = 0 then
    RunSQL('create table NETEL_ACCESS_MEMBER (' +
      'GROUP_ID varchar(38) not null references NETEL_ACCESS_GROUP on delete cascade, ' +
      'ACCOUNT_ID varchar(38) not null, ' +
      'LINK_ID varchar(48) not null, ' +
      'primary key (GROUP_ID,ACCOUNT_ID))');
  if Scalar('select count(*) from rdb$relations where rdb$relation_name=?',
    ['NETEL_ACCESS_GRANT']) = 0 then
    RunSQL('create table NETEL_ACCESS_GRANT (' +
      'RESOURCE_KIND smallint not null, ' +
      'RESOURCE_ID varchar(38) not null, ' +
      'GROUP_ID varchar(38) not null references NETEL_ACCESS_GROUP on delete cascade, ' +
      'primary key (RESOURCE_KIND,RESOURCE_ID,GROUP_ID))');
end;

{作用：读取授权组编号。使用位置：本机分类和共享配置回显。
 实现方法：以资源类型和编号查询。写入时间：2026-12-29 20:07。}
function TMdNetelLocal.Grants(AKind: TAccessResource;
  const AId: string): TArray<string>;
var
  AQuery: TFDQuery;
begin
  Result := nil;
  AQuery := Query('select GROUP_ID from NETEL_ACCESS_GRANT where RESOURCE_KIND=? and RESOURCE_ID=?',
      [Ord(AKind), AId]);
  try
    AQuery.DisableControls;
    try
      AQuery.Open;
      while not AQuery.Eof do
      begin
        Result := Result + [AQuery.Fields[0].AsWideString];
        AQuery.Next;
      end;
    finally
      AQuery.EnableControls;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：原子替换资源授权。使用位置：资源保存事务。
 实现方法：在同一事务内核对组归属并拒绝空名单。写入时间：2026-12-29 20:07。}
procedure TMdNetelLocal.ReplaceGrants(AKind: TAccessResource;
  const AId, AOwner: string; const AGroups: TArray<string>);
var
  AGroup: string;
begin
  RunSQL('delete from NETEL_ACCESS_GRANT where RESOURCE_KIND=? and RESOURCE_ID=?',
    [Ord(AKind), AId]);
  if AOwner = '' then
    Exit;
  if Length(AGroups) = 0 then
    raise EArgumentException.Create('请至少选择一个好友群组');
  for AGroup in AGroups do
    if RunSQL('insert into NETEL_ACCESS_GRANT (RESOURCE_KIND,RESOURCE_ID,GROUP_ID) ' +
      'select cast(? as smallint),cast(? as varchar(38)),GROUP_ID from NETEL_ACCESS_GROUP ' +
      'where OWNER_ID=? and GROUP_ID=?', [Ord(AKind), AId, AOwner, AGroup]) <> 1 then
      raise EArgumentException.Create('群组已失效，请刷新后重新选择');
end;

{作用：撤销授权并删除资源。使用位置：删除分类或共享。
 实现方法：同一事务提交，失败回滚。写入时间：2026-12-29 20:07。}
procedure TMdNetelLocal.DeleteResource(AKind: TAccessResource;
  const AId: string);
begin
  LocalConnection.StartTransaction;
  try
    ReplaceGrants(AKind, AId, '', nil);
    if AKind = arCategory then
      RunSQL('delete from BLOG_CATEGORY where CATEGORY_ID=?', [AId])
    else
      RunSQL('delete from FILE_SHARE where SHARE_ID=?', [AId]);
    LocalConnection.Commit;
  except
    LocalConnection.Rollback;
    raise;
  end;
end;

{作用：准备账号表。使用位置：正式 Netel 首次打开当前库。
 实现方法：按表检查并事务创建缺失结构。写入时间：2026-12-26 23:31。}
procedure TMdNetelLocal.EnsureAccountSchema;
const
  ANames: array[0..18] of string = ('NETEL_ACCOUNT', 'NETEL_ACCOUNT_ROSTER',
    'NETEL_DEVICE_CERT', 'NETEL_ACCOUNT_DEVICE', 'NETEL_LOCAL_ACCOUNT_KEY', 'NETEL_ACCOUNT_PAIRING',
    'NETEL_ACCOUNT_MESSAGE', 'NETEL_ACCOUNT_DELIVERY', 'NETEL_ACCOUNT_GROUP', 'NETEL_ACCOUNT_GROUP_MEMBER',
    'NETEL_ACCOUNT_GROUP_REMOVAL',
    'NETEL_LOCAL_IDENTITY', 'NETEL_ACCOUNT_OPERATION', 'NETEL_ACCOUNT_FILE_TARGET', 'NETEL_PEER_INTRO',
    'NETEL_FRIEND_EDGE', 'NETEL_CHAT_SCOPE', 'NETEL_CHAT_TARGET', 'NETEL_HANDOFF');
  ADefinitions: array[0..18] of string = (
    'ACCOUNT_ID char(38) character set ASCII primary key, ' +
    'ACCOUNT_NAME varchar(120) character set UTF8 not null, PUBLIC_KEY varchar(44) character set ASCII not null',
    'ACCOUNT_ID char(38) character set ASCII primary key references NETEL_ACCOUNT, ' +
    'ROSTER_GENERATION char(38) character set ASCII not null, REVISION bigint not null, ' +
    'SIGNED_ROSTER blob sub_type text character set UTF8 not null, EXPIRES_AT timestamp not null',
    'ACCOUNT_ID char(38) character set ASCII not null references NETEL_ACCOUNT, ' +
    'PEER_ID char(38) character set ASCII not null references P2P_PEER, ' +
    'CERTIFICATE_ID char(38) character set ASCII not null, SIGNED_CERT blob sub_type text character set UTF8 not null, ' +
    'NOT_BEFORE timestamp not null, EXPIRES_AT timestamp not null, primary key (ACCOUNT_ID,CERTIFICATE_ID), ' +
    'unique (ACCOUNT_ID,PEER_ID,CERTIFICATE_ID)',
    'PEER_ID char(38) character set ASCII primary key references P2P_PEER, ' +
    'ACCOUNT_ID char(38) character set ASCII not null references NETEL_ACCOUNT, ' +
    'CERTIFICATE_ID char(38) character set ASCII not null, JOINED_AT timestamp not null, ' +
    'ACCOUNT_ROLE smallint not null check (ACCOUNT_ROLE in (1,2)), ' +
    'foreign key (ACCOUNT_ID,PEER_ID,CERTIFICATE_ID) references NETEL_DEVICE_CERT (ACCOUNT_ID,PEER_ID,CERTIFICATE_ID)',
    'ACCOUNT_ID char(38) character set ASCII primary key references NETEL_ACCOUNT, ' +
    'PROTECTED_SIGNING_KEY blob sub_type text character set ASCII not null',
    'PAIR_ID char(38) character set ASCII primary key, ACCOUNT_ID char(38) character set ASCII not null, ' +
    'PEER_ID char(38) character set ASCII not null, DIRECTION smallint not null, EXPIRES_AT bigint not null, ' +
    'REVISION bigint not null, JOIN_REQUEST blob sub_type text character set UTF8 not null, ' +
    'APPROVAL blob sub_type text character set UTF8, RECEIPT blob sub_type text character set UTF8',
    'MESSAGE_ID char(38) character set ASCII primary key, ' +
    'AUTHOR_ACCOUNT char(38) character set ASCII not null references NETEL_ACCOUNT, ' +
    'TARGET_ACCOUNT char(38) character set ASCII not null references NETEL_ACCOUNT, ' +
    'AUTHOR_PEER char(38) character set ASCII not null references P2P_PEER, SENT_AT bigint not null, LOCAL_SEQ bigint, ' +
    'BODY blob sub_type text character set UTF8 not null, WIRE blob sub_type text character set ASCII not null, ' +
    'GROUP_ID char(38) character set ASCII, GROUP_REVISION bigint',
    'MESSAGE_ID char(38) character set ASCII not null references NETEL_ACCOUNT_MESSAGE, ' +
    'PEER_ID char(38) character set ASCII not null references P2P_PEER, primary key (MESSAGE_ID, PEER_ID)',
    'GROUP_ID char(38) character set ASCII primary key, OWNER_ID char(38) character set ASCII not null ' +
    'references NETEL_ACCOUNT, GROUP_NAME varchar(120) character set UTF8 not null, ' +
    'REVISION bigint not null, CLOSED smallint not null, WIRE blob sub_type text character set ASCII not null',
    'GROUP_ID char(38) character set ASCII not null references NETEL_ACCOUNT_GROUP, ' +
    'ACCOUNT_ID char(38) character set ASCII not null, PUBLIC_KEY varchar(44) character set ASCII not null, ' +
    'primary key (GROUP_ID,ACCOUNT_ID)',
    'GROUP_ID char(38) character set ASCII not null references NETEL_ACCOUNT_GROUP, ' +
    'ACCOUNT_ID char(38) character set ASCII not null, PUBLIC_KEY varchar(44) character set ASCII not null, ' +
    'WIRE blob sub_type text character set ASCII not null, primary key (GROUP_ID,ACCOUNT_ID)',
    'PEER_ID char(38) character set ASCII primary key references P2P_PEER, ' +
    'HOME_ACCOUNT_ID char(38) character set ASCII not null unique references NETEL_LOCAL_ACCOUNT_KEY',
    'OP_ID char(38) character set ASCII primary key, ' +
    'PEER_ID char(38) character set ASCII not null, ' +
    'PEER_KEY varchar(44) character set ASCII not null, ' +
    'PHASE varchar(16) character set ASCII not null, ' +
    'EXPIRES_AT bigint not null, ' +
    'PAYLOAD blob sub_type text character set ASCII not null',
    'TRANSFER_ID varchar(64) character set ASCII primary key, ' +
    'ACCOUNT_ID char(38) character set ASCII not null, ' +
    'SENDER_CERTIFICATE_ID char(38) character set ASCII not null, ' +
    'TARGET_CERTIFICATE_ID char(38) character set ASCII not null, ' +
    'foreign key (ACCOUNT_ID,SENDER_CERTIFICATE_ID) references NETEL_DEVICE_CERT (ACCOUNT_ID,CERTIFICATE_ID), ' +
    'foreign key (ACCOUNT_ID,TARGET_CERTIFICATE_ID) references NETEL_DEVICE_CERT (ACCOUNT_ID,CERTIFICATE_ID)',
    'LOCAL_PEER char(38) character set ASCII not null, REMOTE_PEER char(38) character set ASCII not null, ' +
    'TICKET blob sub_type text character set ASCII not null, primary key (LOCAL_PEER,REMOTE_PEER)',
    'OWNER_ID char(38) character set ASCII not null, OTHER_ID char(38) character set ASCII not null, ' +
    'REVISION bigint not null, IS_DELETED boolean not null, IS_BLOCKED boolean not null, ' +
    'WIRE blob sub_type text character set ASCII not null, primary key (OWNER_ID,OTHER_ID)',
    'MESSAGE_ID char(38) character set ASCII primary key references NETEL_ACCOUNT_MESSAGE, ' +
    'OWNER_ID char(38) character set ASCII not null, OTHER_ID char(38) character set ASCII not null, ' +
    'LINK_ID varchar(96) character set ASCII not null, IS_READ boolean not null, DELIVERED boolean not null',
    'MESSAGE_ID char(38) character set ASCII not null references NETEL_ACCOUNT_MESSAGE, ' +
    'PEER_ID char(38) character set ASCII not null, CERT_ID char(38) character set ASCII not null, ' +
    'COPY_ONLY boolean not null, ACKED boolean not null, READ_ACK boolean not null, ' +
    'primary key (MESSAGE_ID,PEER_ID)',
    'LOCAL_PEER char(38) character set ASCII not null, REMOTE_PEER char(38) character set ASCII not null, ' +
    'OTHER_PEER char(38) character set ASCII not null, TICKET_HASH varchar(64) character set ASCII not null, ' +
    'primary key (LOCAL_PEER,REMOTE_PEER,OTHER_PEER)');
var
  AIndex: Integer;
begin
  FLock.Acquire;
  try
    EnsureAccessSchema;
    LocalConnection.StartTransaction;
    try
      for AIndex := Low(ANames) to High(ANames) do
        if Scalar('select count(*) from rdb$relations where rdb$relation_name=?',
          [ANames[AIndex]]) = 0 then
          RunSQL('create table ' + ANames[AIndex] + ' (' + ADefinitions[AIndex] + ')')
        else if ANames[AIndex] = 'NETEL_ACCOUNT_MESSAGE' then
        begin
          if Scalar('select count(*) from rdb$relation_fields where rdb$relation_name=? ' +
            'and rdb$field_name=?', [ANames[AIndex], 'LOCAL_SEQ']) = 0 then
            RunSQL('alter table NETEL_ACCOUNT_MESSAGE add LOCAL_SEQ bigint');
          if Scalar('select count(*) from rdb$relation_fields where rdb$relation_name=? ' +
            'and rdb$field_name=?', [ANames[AIndex], 'GROUP_ID']) = 0 then
          begin
            RunSQL('alter table NETEL_ACCOUNT_MESSAGE add GROUP_ID char(38) character set ASCII');
            RunSQL('alter table NETEL_ACCOUNT_MESSAGE add GROUP_REVISION bigint');
          end;
        end;
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
    RunSQL('update NETEL_ACCOUNT_MESSAGE set LOCAL_SEQ=next value for CHAT_SEND_SEQUENCE ' +
      'where LOCAL_SEQ is null');
  finally
    FLock.Release;
  end;
end;

{作用：按稳定编号写入授权组名。使用位置：保存与应用授权。
 实现方法：按有效 SQL 预处理。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteAccessGroup(const AOwner, AId, AName: string);
begin
  RunSQL('update or insert into NETEL_ACCESS_GROUP (GROUP_ID,OWNER_ID,GROUP_NAME) ' +
    'values (:ID,:OWNER_ID,:GROUP_NAME) matching (GROUP_ID,OWNER_ID)', [AId, AOwner, AName]);
end;

{作用：更新NETEL_ACCESS_MEMBER。使用位置：TNetelAccounts.SaveAccessGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.ClearAccessMembers(const AGroup: string);
begin
  RunSQL('delete from NETEL_ACCESS_MEMBER where GROUP_ID=?', [AGroup]);
end;

{作用：更新NETEL_ACCESS_MEMBER。使用位置：TNetelAccounts.SaveAccessGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertAccessMember(const AGroup, AAccount, ALink: string);
begin
  RunSQL('insert into NETEL_ACCESS_MEMBER (GROUP_ID,ACCOUNT_ID,LINK_ID) values (?,?,?)', [AGroup, AAccount, ALink]);
end;

{作用：更新NETEL_ACCESS_GROUP。使用位置：TNetelAccounts.DeleteAccessGroup。
 实现方法：按数据库参数元数据传值并返回受影响行数。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.DeleteAccessGroup(const AOwner, AGroup: string): Integer;
begin
  Result := RunSQL('delete from NETEL_ACCESS_GROUP where OWNER_ID=? and GROUP_ID=?', [AOwner, AGroup]);
end;

{作用：读取NETEL_ACCESS_STATE。使用位置：TNetelAccounts.SettingsRevision。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AccessRevision(const AOwner, AGeneration: string): Int64;
begin
  Result := NumberOrZero('select REVISION from NETEL_ACCESS_STATE ' +
    'where OWNER_ID=? and GENERATION_ID=?', [AOwner, AGeneration]);
end;

{作用：更新NETEL_ACCESS_STATE。使用位置：TNetelAccounts.StoreSettings。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteAccessState(const AOwner, AGeneration: string; ARevision: Int64; const AWire: string);
begin
  RunSQL('update or insert into NETEL_ACCESS_STATE (OWNER_ID,GENERATION_ID,REVISION,WIRE) ' +
    'values (?,?,?,?) matching (OWNER_ID)', [AOwner, AGeneration, ARevision, AWire]);
end;

{作用：更新NETEL_ACCESS_GROUP。使用位置：TNetelAccounts.ApplySettings。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.ReserveGroupNames(const AOwner: string);
begin
  RunSQL('update NETEL_ACCESS_GROUP set GROUP_NAME=ascii_char(1)||GROUP_ID where OWNER_ID=?', [AOwner]);
end;

{作用：读取NETEL_ACCESS_STATE。使用位置：TNetelAccounts.HandleSettings。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AccessWire(const AOwner, AGeneration: string): string;
begin
  Result := TextValue('select WIRE from NETEL_ACCESS_STATE ' +
    'where OWNER_ID=? and GENERATION_ID=?', [AOwner, AGeneration]);
end;

{作用：读取P。使用位置：TNetelAccounts.IssueIntroduction。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PeerAddress(const APeer: string): string;
begin
  Result := TextValue('select coalesce(LAN_IP,WAN_IP) from P2P_PEER where PEER_ID=?', [APeer]);
end;

{作用：读取P。使用位置：TNetelAccounts.IssueIntroduction。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.TryPeerPort(const APeer: string; out APort: Integer): Boolean;
begin
  var AValue := Scalar('select coalesce(LAN_PORT,WAN_PORT) from P2P_PEER where PEER_ID=?', [APeer]);
  Result := not VarIsNull(AValue);
  if Result then
    APort := AValue;
end;

{作用：读取NETEL_ACCOUNT_DEVICE。使用位置：TNetelAccounts.CheckTicket。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.DeviceAccount(const APeer: string): string;
begin
  Result := TextValue('select ACCOUNT_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?', [APeer]);
end;

{作用：读取NETEL_PEER_INTRO。使用位置：TNetelAccounts.ReceiveIntroduction。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PeerTicket(const ALocal, ARemote: string): string;
begin
  Result := TextValue('select TICKET from NETEL_PEER_INTRO where LOCAL_PEER=? ' +
    'and REMOTE_PEER=?', [ALocal, ARemote]);
end;

{作用：更新NETEL_PEER_INTRO。使用位置：TNetelAccounts.ReceiveIntroduction。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WritePeerTicket(const ALocal, ARemote, ATicket: string);
begin
  RunSQL('update or insert into NETEL_PEER_INTRO (LOCAL_PEER,REMOTE_PEER,TICKET) ' +
    'values (?,?,?) matching (LOCAL_PEER,REMOTE_PEER)', [ALocal, ARemote, ATicket]);
end;

{作用：读取NETEL_ACCOUNT。使用位置：TNetelAccounts.ReadRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AccountPublicKey(const AAccount: string): string;
begin
  Result := TextValue('select PUBLIC_KEY from NETEL_ACCOUNT where ACCOUNT_ID=?', [AAccount]);
end;

{作用：读取NETEL_ACCOUNT_ROSTER。使用位置：TNetelAccounts.ReadRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.SignedRoster(const AAccount: string): string;
begin
  Result := TextValue('select SIGNED_ROSTER from NETEL_ACCOUNT_ROSTER where ACCOUNT_ID=?', [AAccount]);
end;

{作用：读取NETEL_ACCOUNT_MESSAGE。使用位置：TNetelAccounts.StoreText。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.MessageWire(const AMessage: string): string;
begin
  Result := TextValue('select WIRE from NETEL_ACCOUNT_MESSAGE where MESSAGE_ID=?', [AMessage]);
end;

{作用：更新NETEL_ACCOUNT_MESSAGE。使用位置：TNetelAccounts.StoreText。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertAccountMessage(const AMessage, ASender, ATarget, AAuthor: string;
  ASentAt: Int64; const ABody, AWire, AGroup: string; ARevision: Int64);
begin
  var AGroupId: Variant := Null;
  if AGroup <> '' then
    AGroupId := AGroup;
  ExecuteFixed(QryInsertAccountMessage, [AMessage, ASender, ATarget, AAuthor, ASentAt,
    ABody, AWire, AGroupId, ARevision]);
end;

{作用：更新NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.HandleText。
 实现方法：按数据库参数元数据传值并返回受影响行数。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.MarkMessageRead(const AMessage, AOwner: string): Integer;
begin
  Result := RunSQL('update NETEL_CHAT_SCOPE set IS_READ=true where MESSAGE_ID=? ' +
    'and OWNER_ID=? and IS_READ=false', [AMessage, AOwner]);
end;

{作用：更新NETEL_CHAT_TARGET。使用位置：TNetelAccounts.HandleText。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.ConfirmRead(const AMessage, APeer: string);
begin
  RunSQL('update NETEL_CHAT_TARGET set READ_ACK=true where MESSAGE_ID=? and PEER_ID=? ' +
    'and COPY_ONLY=true and CERT_ID=(select CERTIFICATE_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?)', [AMessage, APeer, APeer]);
end;

{作用：读取NETEL_ACCOUNT_MESSAGE。使用位置：TNetelAccounts.HandleText。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.MessageGroup(const AMessage, APeer, AAccount: string): string;
begin
  Result := TextValue('select GROUP_ID from NETEL_ACCOUNT_MESSAGE ' +
    'where MESSAGE_ID=? and AUTHOR_PEER=? and AUTHOR_ACCOUNT=?', [AMessage, APeer, AAccount]);
end;

{作用：读取NETEL_ACCOUNT_MESSAGE。使用位置：TNetelAccounts.HandleText。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.MessageRecipient(const AMessage, APeer, AAccount: string): string;
begin
  Result := TextValue('select TARGET_ACCOUNT from NETEL_ACCOUNT_MESSAGE ' +
    'where MESSAGE_ID=? and AUTHOR_PEER=? and AUTHOR_ACCOUNT=?', [AMessage, APeer, AAccount]);
end;

{作用：更新NETEL_ACCOUNT_DELIVERY。使用位置：TNetelAccounts.HandleText。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.RecordDelivery(const AMessage, APeer: string);
begin
  RunSQL('update or insert into NETEL_ACCOUNT_DELIVERY (MESSAGE_ID,PEER_ID) values (?,?) ' +
    'matching (MESSAGE_ID,PEER_ID)', [AMessage, APeer]);
end;

{作用：更新NETEL_CHAT_TARGET。使用位置：TNetelAccounts.PlanTargets。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.AddChatTarget(const AMessage, APeer, ACert: string; ACopyOnly: Boolean);
begin
  RunSQL('insert into NETEL_CHAT_TARGET (MESSAGE_ID,PEER_ID,CERT_ID,COPY_ONLY,ACKED,READ_ACK) ' +
    'values (?,?,?,?,false,false)', [AMessage, APeer, ACert, ACopyOnly]);
end;

{作用：更新NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.SaveScope。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteChatScope(const AMessage, AOwner, AOther, ALink: string; AIsRead: Boolean);
begin
  RunSQL('insert into NETEL_CHAT_SCOPE (MESSAGE_ID,OWNER_ID,OTHER_ID,LINK_ID,IS_READ,DELIVERED) ' +
    'values (?,?,?,?,?,false)', [AMessage, AOwner, AOther, ALink, AIsRead]);
end;

{作用：读取NETEL_ACCOUNT_DEVICE。使用位置：TNetelAccounts.PumpDelivery。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.DeviceCertificate(const APeer, AAccount: string): string;
begin
  Result := TextValue('select CERTIFICATE_ID from NETEL_ACCOUNT_DEVICE ' +
    'where PEER_ID=? and ACCOUNT_ID=?', [APeer, AAccount]);
end;

{作用：更新NETEL_CHAT_TARGET。使用位置：TNetelAccounts.PumpDelivery。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.AddMissingTargets(const APeer, ACert, ALocal, AOwner, AAccount, ALink: string);
begin
  RunSQL('insert into NETEL_CHAT_TARGET (MESSAGE_ID,PEER_ID,CERT_ID,COPY_ONLY,ACKED,READ_ACK) ' +
    'select M.MESSAGE_ID,cast(? as char(38)),cast(? as char(38)),false,false,false ' +
    'from NETEL_ACCOUNT_MESSAGE M join NETEL_CHAT_SCOPE S on S.MESSAGE_ID=M.MESSAGE_ID ' +
    'where M.AUTHOR_PEER=? and M.AUTHOR_ACCOUNT=? and M.TARGET_ACCOUNT=? and S.OWNER_ID=? ' +
    'and S.LINK_ID=? and S.DELIVERED=false and not exists ' +
    '(select 1 from NETEL_CHAT_TARGET T where T.MESSAGE_ID=M.MESSAGE_ID and T.PEER_ID=?)', [APeer, ACert, ALocal, AOwner, AAccount, AOwner, ALink, APeer]);
end;

{作用：读取NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.ProcessReceipt。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.ChatPartner(const AMessage, AOwner: string): string;
begin
  Result := TextValue('select OTHER_ID from NETEL_CHAT_SCOPE ' +
    'where MESSAGE_ID=? and OWNER_ID=?', [AMessage, AOwner]);
end;

{作用：更新NETEL_CHAT_TARGET。使用位置：TNetelAccounts.ProcessReceipt。
 实现方法：按数据库参数元数据传值并返回受影响行数。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AcknowledgeTarget(const AMessage, APeer: string; ACopyOnly: Boolean; const ALink: string): Integer;
begin
  Result := RunSQL('update NETEL_CHAT_TARGET set ACKED=true where MESSAGE_ID=? and PEER_ID=? ' +
    'and COPY_ONLY=? and ACKED=false and CERT_ID=(select CERTIFICATE_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?) ' +
    'and exists(select 1 from NETEL_CHAT_SCOPE where MESSAGE_ID=? and LINK_ID=?)', [AMessage, APeer, ACopyOnly, APeer, AMessage, ALink]);
end;

{作用：更新NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.ProcessReceipt。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.MarkDelivered(const AMessage: string);
begin
  RunSQL('update NETEL_CHAT_SCOPE set DELIVERED=true where MESSAGE_ID=?', [AMessage]);
end;

{作用：更新NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.ReadThrough。
 实现方法：按数据库参数元数据传值并返回受影响行数。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.MarkReadThrough(const AOwner, AOther: string; ASequence: Int64): Integer;
begin
  Result := RunSQL('update NETEL_CHAT_SCOPE set IS_READ=true where OWNER_ID=? and OTHER_ID=? ' +
    'and IS_READ=false and MESSAGE_ID in (select MESSAGE_ID from NETEL_ACCOUNT_MESSAGE where LOCAL_SEQ<=?)', [AOwner, AOther, ASequence]);
end;

{作用：读取NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.FillChatState。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.UnreadCount(const AOwner, AOther: string): Int64;
begin
  Result := Scalar('select count(*) from NETEL_CHAT_SCOPE ' +
    'where OWNER_ID=? and OTHER_ID=? and IS_READ=false', [AOwner, AOther]);
end;

{作用：读取NETEL_CHAT_SCOPE。使用位置：TNetelAccounts.FillChatState。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.TryDeliveryState(const AMessage, ALink: string; out ADelivered: Boolean): Boolean;
begin
  var AValue := Scalar('select DELIVERED from NETEL_CHAT_SCOPE where MESSAGE_ID=? and LINK_ID=?',
    [AMessage, ALink]);
  Result := not VarIsNull(AValue);
  if Result then
    ADelivered := AValue;
end;

{作用：读取NETEL_FRIEND_EDGE。使用位置：TNetelAccounts.Edge。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.FriendRevision(const AOwner, AOther: string): Int64;
begin
  Result := NumberOrZero(
    'select case when IS_DELETED or IS_BLOCKED then -REVISION else REVISION end from NETEL_FRIEND_EDGE ' +
    'where OWNER_ID=? and OTHER_ID=?', [AOwner, AOther]);
end;

{作用：读取P。使用位置：TNetelAccounts.PeerFriend。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.FriendPeerCount(const APeer, AKey: string): Int64;
begin
  Result := Scalar('select count(*) from P2P_PEER where PEER_ID=? and PUBLIC_KEY=? ' +
    'and IS_FRIEND=true', [APeer, AKey]);
end;

{作用：读取NETEL_FRIEND_EDGE。使用位置：TNetelAccounts.ApplyEdge。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.FriendWire(const AOwner, AOther: string): string;
begin
  Result := TextValue(
    'select WIRE from NETEL_FRIEND_EDGE where OWNER_ID=? and OTHER_ID=?', [AOwner, AOther]);
end;

{作用：更新NETEL_FRIEND_EDGE。使用位置：TNetelAccounts.ApplyEdge。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteFriendEdge(const AOwner, AOther: string; ARevision: Int64; ADeleted, ABlocked: Boolean; const AWire: string);
begin
  RunSQL('update or insert into NETEL_FRIEND_EDGE ' +
    '(OWNER_ID,OTHER_ID,REVISION,IS_DELETED,IS_BLOCKED,WIRE) values (?,?,?,?,?,?) matching (OWNER_ID,OTHER_ID)', [AOwner, AOther, ARevision, ADeleted, ABlocked, AWire]);
end;

{作用：读取NETEL_HANDOFF。使用位置：TNetelAccounts.FriendDetails。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.HandoffHash(const ALocal, ARemote, AOther: string): string;
begin
  Result := TextValue('select TICKET_HASH from NETEL_HANDOFF ' +
    'where LOCAL_PEER=? and REMOTE_PEER=? and OTHER_PEER=?', [ALocal, ARemote, AOther]);
end;

{作用：更新NETEL_HANDOFF。使用位置：TNetelAccounts.HandleFriend。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteHandoff(const ALocal, ARemote, AOther, AHash: string);
begin
  RunSQL('update or insert into NETEL_HANDOFF (LOCAL_PEER,REMOTE_PEER,OTHER_PEER,TICKET_HASH) ' +
    'values (?,?,?,?) matching (LOCAL_PEER,REMOTE_PEER,OTHER_PEER)', [ALocal, ARemote, AOther, AHash]);
end;

{作用：读取NETEL_ACCOUNT_GROUP。使用位置：TNetelAccounts.ReadGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.GroupOwner(const AGroup: string): string;
begin
  Result := TextValue('select OWNER_ID from NETEL_ACCOUNT_GROUP where GROUP_ID=?', [AGroup]);
end;

{作用：读取NETEL_ACCOUNT_GROUP。使用位置：TNetelAccounts.ReadGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.GroupWire(const AGroup: string): string;
begin
  Result := TextValue('select WIRE from NETEL_ACCOUNT_GROUP where GROUP_ID=?', [AGroup]);
end;

{作用：读取NETEL_ACCOUNT_GROUP。使用位置：TNetelAccounts.GroupIntroduces。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.SharedGroupCount(const AOwner, AAccount, AKey, ALocal: string): Int64;
begin
  Result := Scalar('select count(*) from NETEL_ACCOUNT_GROUP G ' +
    'join NETEL_ACCOUNT_GROUP_MEMBER M on M.GROUP_ID=G.GROUP_ID ' +
    'join NETEL_ACCOUNT_GROUP_MEMBER L on L.GROUP_ID=G.GROUP_ID ' +
    'where G.OWNER_ID=? and G.CLOSED=0 and M.ACCOUNT_ID=? and M.PUBLIC_KEY=? and L.ACCOUNT_ID=?', [AOwner, AAccount, AKey, ALocal]);
end;

{作用：更新NETEL_ACCOUNT_GROUP。使用位置：TNetelAccounts.WriteGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteAccountGroup(const AGroup, AOwner, AName: string; ARevision: Int64; AClosed: SmallInt; const AWire: string);
begin
  ExecuteFixed(QryWriteAccountGroup, [AGroup, AOwner, AName, ARevision, AClosed, AWire]);
end;

{作用：更新NETEL_ACCOUNT_GROUP_MEMBER。使用位置：TNetelAccounts.WriteGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.ClearGroupMembers(const AGroup: string);
begin
  RunSQL('delete from NETEL_ACCOUNT_GROUP_MEMBER where GROUP_ID=?', [AGroup]);
end;

{作用：更新NETEL_ACCOUNT_GROUP_REMOVAL。使用位置：TNetelAccounts.WriteGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteRemoval(const AGroup, AAccount, AKey, AWire: string);
begin
  RunSQL('update or insert into NETEL_ACCOUNT_GROUP_REMOVAL ' +
    '(GROUP_ID,ACCOUNT_ID,PUBLIC_KEY,WIRE) values (?,?,?,?) matching (GROUP_ID,ACCOUNT_ID)', [AGroup, AAccount, AKey, AWire]);
end;

{作用：更新NETEL_ACCOUNT_GROUP_MEMBER。使用位置：TNetelAccounts.WriteGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertGroupMember(const AGroup, AAccount, AKey: string);
begin
  RunSQL('insert into NETEL_ACCOUNT_GROUP_MEMBER (GROUP_ID,ACCOUNT_ID,PUBLIC_KEY) values (?,?,?)', [AGroup, AAccount, AKey]);
end;

{作用：更新NETEL_ACCOUNT_GROUP_REMOVAL。使用位置：TNetelAccounts.WriteGroup。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.CancelRemoval(const AGroup, AAccount: string);
begin
  RunSQL('delete from NETEL_ACCOUNT_GROUP_REMOVAL where GROUP_ID=? and ACCOUNT_ID=?', [AGroup, AAccount]);
end;

{作用：读取NETEL_LOCAL_IDENTITY。使用位置：TNetelAccounts.LoadHome。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.HomeAccount(const APeer: string): string;
begin
  Result := TextValue(
    'select HOME_ACCOUNT_ID from NETEL_LOCAL_IDENTITY where PEER_ID=?', [APeer]);
end;

{作用：更新NETEL_LOCAL_IDENTITY。使用位置：TNetelAccounts.LoadHome。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteHomeAccount(const APeer, AAccount: string);
begin
  RunSQL('insert into NETEL_LOCAL_IDENTITY (PEER_ID,HOME_ACCOUNT_ID) values (?,?)', [APeer, AAccount]);
end;

{作用：读取NETEL_ACCOUNT_PAIRING。使用位置：TNetelAccounts.CheckTransferHistory。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.LatestJoinRequest(const AAccount: string; ADirection: SmallInt): string;
begin
  Result := TextValue('select first 1 JOIN_REQUEST from NETEL_ACCOUNT_PAIRING ' +
    'where ACCOUNT_ID=? and DIRECTION=? and octet_length(RECEIPT)>0 order by EXPIRES_AT desc', [AAccount, ADirection]);
end;

{作用：读取NETEL_ACCOUNT。使用位置：TNetelAccounts.HomeName。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AccountName(const AAccount: string): string;
begin
  Result := TextValue('select ACCOUNT_NAME from NETEL_ACCOUNT where ACCOUNT_ID=?', [AAccount]);
end;

{作用：更新NETEL_ACCOUNT_OPERATION。使用位置：TNetelAccounts.RestoreHome。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.CloseOperations(const AClosed, AConfirm, ABeginPhase: string);
begin
  RunSQL('update NETEL_ACCOUNT_OPERATION set PHASE=? where PHASE in (?,?)', [AClosed, AConfirm, ABeginPhase]);
end;

{作用：更新NETEL_ACCOUNT_OPERATION。使用位置：TNetelAccounts.RestoreHome。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.DeleteOperation(const AOperation, APhase: string);
begin
  RunSQL('delete from NETEL_ACCOUNT_OPERATION where OP_ID=? and PHASE=?', [AOperation, APhase]);
end;

{作用：更新NETEL_ACCOUNT_FILE_TARGET。使用位置：TNetelAccounts.BindFile。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteFileTarget(const ATransfer, AAccount, ASenderCert, ATargetCert: string);
begin
  RunSQL('insert into NETEL_ACCOUNT_FILE_TARGET ' +
    '(TRANSFER_ID,ACCOUNT_ID,SENDER_CERTIFICATE_ID,TARGET_CERTIFICATE_ID) values (?,?,?,?)', [ATransfer, AAccount, ASenderCert, ATargetCert]);
end;

{作用：更新NETEL_ACCOUNT_OPERATION。使用位置：TNetelAccounts.SaveOperation。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.StoreOperation(const AOperation, APeer, AKey, APhase: string; AExpires: Int64; const APayload: string);
begin
  RunSQL('update or insert into NETEL_ACCOUNT_OPERATION ' +
    '(OP_ID,PEER_ID,PEER_KEY,PHASE,EXPIRES_AT,PAYLOAD) values (?,?,?,?,?,?) matching (OP_ID)', [AOperation, APeer, AKey, APhase, AExpires, APayload]);
end;

{作用：读取P。使用位置：TNetelAccounts.ProcessControl。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PeerName(const APeer: string): string;
begin
  Result := TextValue('select PEER_NAME from P2P_PEER where PEER_ID=?', [APeer]);
end;

{作用：读取NETEL_ACCOUNT_MESSAGE。使用位置：TNetelAccounts.RestoreRecovery。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AccountMessageCount: Int64;
begin
  Result := Scalar('select count(*) from NETEL_ACCOUNT_MESSAGE', []);
end;

{作用：读取CHAT_MESSAGE。使用位置：TNetelAccounts.RestoreRecovery。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.ChatMessageCount: Int64;
begin
  Result := Scalar('select count(*) from CHAT_MESSAGE', []);
end;

{作用：更新NETEL_LOCAL_ACCOUNT_KEY。使用位置：TNetelAccounts.RestoreRecovery。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.RestoreAccountKey(const AAccount, ASecret: string);
begin
  RunSQL('update or insert into NETEL_LOCAL_ACCOUNT_KEY ' +
    '(ACCOUNT_ID,PROTECTED_SIGNING_KEY) values (?,?) matching (ACCOUNT_ID)', [AAccount, ASecret]);
end;

{作用：读取NETEL_ACCOUNT_OPERATION。使用位置：TNetelAccounts.Create。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PendingOperationCount: Int64;
begin
  Result := Scalar('select count(*) from NETEL_ACCOUNT_OPERATION ' +
    'where PHASE in (''confirm'',''restore'')', []);
end;

{作用：读取P。使用位置：TNetelAccounts.TrustedKey。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PeerKeyText(const APeer: string): string;
begin
  Result := TextValue('select PUBLIC_KEY from P2P_PEER where PEER_ID=?', [APeer]);
end;

{作用：读取NETEL_LOCAL_ACCOUNT_KEY。使用位置：TNetelAccounts.SignerFor。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.ProtectedAccountKey(const AAccount: string): string;
begin
  Result := TextValue('select PROTECTED_SIGNING_KEY from NETEL_LOCAL_ACCOUNT_KEY ' +
    'where ACCOUNT_ID=?', [AAccount]);
end;

{作用：更新NETEL_ACCOUNT。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteAccount(const AAccount, AName, AKey: string);
begin
  ExecuteFixed(QryWriteAccount, [AAccount, AName, AKey]);
end;

{作用：更新NETEL_ACCOUNT_ROSTER。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WriteRoster(const AAccount, AGeneration: string; ARevision: Int64; const ASignedText: string; AExpires: TDateTime);
begin
  RunSQL('update or insert into NETEL_ACCOUNT_ROSTER ' +
    '(ACCOUNT_ID,ROSTER_GENERATION,REVISION,SIGNED_ROSTER,EXPIRES_AT) values (?,?,?,?,?) matching (ACCOUNT_ID)', [AAccount, AGeneration, ARevision, ASignedText, AExpires]);
end;

{作用：更新NETEL_ACCOUNT_DEVICE。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.ClearDevices(const AAccount: string);
begin
  RunSQL('delete from NETEL_ACCOUNT_DEVICE where ACCOUNT_ID=?', [AAccount]);
end;

{作用：读取P。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PeerCount(const APeer: string): Int64;
begin
  Result := Scalar('select count(*) from P2P_PEER where PEER_ID=?', [APeer]);
end;

{作用：更新P。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertPeer(const APeer, AName: string);
begin
  ExecuteFixed(QryInsertPeer, [APeer, AName]);
end;

{作用：读取NETEL_DEVICE_CERT。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.SignedCertificate(const AAccount, ACert: string): string;
begin
  Result := TextValue('select SIGNED_CERT from NETEL_DEVICE_CERT ' +
    'where ACCOUNT_ID=? and CERTIFICATE_ID=?', [AAccount, ACert]);
end;

{作用：更新NETEL_DEVICE_CERT。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertCertificate(const AAccount, APeer, ACert, ASignedText: string; AJoined, AExpires: TDateTime);
begin
  RunSQL('insert into NETEL_DEVICE_CERT ' +
    '(ACCOUNT_ID,PEER_ID,CERTIFICATE_ID,SIGNED_CERT,NOT_BEFORE,EXPIRES_AT) values (?,?,?,?,?,?)', [AAccount, APeer, ACert, ASignedText, AJoined, AExpires]);
end;

{作用：更新NETEL_ACCOUNT_DEVICE。使用位置：TNetelAccounts.SaveRoster。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertDevice(const APeer, AAccount, ACert: string; AJoined: TDateTime; ARole: SmallInt);
begin
  RunSQL('insert into NETEL_ACCOUNT_DEVICE ' +
    '(PEER_ID,ACCOUNT_ID,CERTIFICATE_ID,JOINED_AT,ACCOUNT_ROLE) values (?,?,?,?,?)', [APeer, AAccount, ACert, AJoined, ARole]);
end;

{作用：读取NETEL_LOCAL_ACCOUNT_KEY。使用位置：TNetelAccounts.LoadOrCreate。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.LocalKeyCount: Int64;
begin
  Result := Scalar('select count(*) from NETEL_LOCAL_ACCOUNT_KEY', []);
end;

{作用：更新NETEL_LOCAL_ACCOUNT_KEY。使用位置：TNetelAccounts.LoadOrCreate。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.InsertAccountKey(const AAccount, ASecret: string);
begin
  RunSQL('insert into NETEL_LOCAL_ACCOUNT_KEY (ACCOUNT_ID,PROTECTED_SIGNING_KEY) values (?,?)', [AAccount, ASecret]);
end;

{作用：读取NETEL_ACCOUNT_PAIRING。使用位置：TNetelAccounts.HasPendingApproval。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PendingPairCount(const AAccount: string; ADirection: SmallInt; ARevision: Int64): Int64;
begin
  Result := Scalar('select count(*) from NETEL_ACCOUNT_PAIRING where ACCOUNT_ID=? and ' +
    'DIRECTION=? and coalesce(octet_length(RECEIPT),0)=0 and REVISION>?', [AAccount, ADirection, ARevision]);
end;

{作用：更新NETEL_ACCOUNT_ROSTER。使用位置：TNetelAccounts.CommitAccountName。
 实现方法：按数据库参数元数据传值并返回受影响行数。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AdvanceRoster(ARevision: Int64; const ASignedText, AAccount: string; AExpected: Int64): Integer;
begin
  Result := RunSQL('update NETEL_ACCOUNT_ROSTER set REVISION=?, SIGNED_ROSTER=? ' +
    'where ACCOUNT_ID=? and REVISION=?', [ARevision, ASignedText, AAccount, AExpected]);
end;

{作用：更新NETEL_ACCOUNT。使用位置：TNetelAccounts.CommitAccountName。
 实现方法：按数据库参数元数据传值并返回受影响行数。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.UpdateAccountName(const AName, AAccount: string): Integer;
begin
  Result := ExecuteFixed(QryUpdateAccountName, [AName, AAccount]);
end;

{作用：更新NETEL_ACCOUNT_PAIRING。使用位置：TNetelAccounts.SavePairing。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.WritePairing(const APair, AAccount, APeer: string; ADirection: SmallInt;
  AExpires, ARevision: Int64; const ARequest, AApproval, AReceipt: string);
begin
  RunSQL('update or insert into NETEL_ACCOUNT_PAIRING ' +
    '(PAIR_ID,ACCOUNT_ID,PEER_ID,DIRECTION,EXPIRES_AT,REVISION,JOIN_REQUEST,APPROVAL,RECEIPT) ' +
    'values (?,?,?,?,?,?,?,?,?) matching (PAIR_ID)', [APair, AAccount, APeer, ADirection, AExpires, ARevision, ARequest, AApproval, AReceipt]);
end;

{作用：读取NETEL_ACCOUNT_PAIRING。使用位置：TNetelAccounts.Approve。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.TryPairRevision(const AAccount: string; out ARevision: Int64): Boolean;
begin
  var AValue := Scalar('select max(REVISION) from NETEL_ACCOUNT_PAIRING where ACCOUNT_ID=?', [AAccount]);
  Result := not VarIsNull(AValue);
  if Result then
    ARevision := AValue;
end;

{作用：更新NETEL_ACCOUNT_DEVICE。使用位置：TNetelAccounts.Join。
 实现方法：按数据库参数元数据传值。写入时间：2026-12-30 18:26。}
procedure TMdNetelLocal.DetachDevice(const APeer, AAccount: string);
begin
  RunSQL('delete from NETEL_ACCOUNT_DEVICE where PEER_ID=? and ACCOUNT_ID=?', [APeer, AAccount]);
end;

{作用：读取NETEL_ACCESS_GROUP快照。使用位置：TNetelAccounts.MemberGroups。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.MemberGroupIds(const AOwner, AAccount, ALink: string): TArray<string>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select G.GROUP_ID from NETEL_ACCESS_GROUP G join NETEL_ACCESS_MEMBER M ' +
      'on G.GROUP_ID=M.GROUP_ID where G.OWNER_ID=? and M.ACCOUNT_ID=? and M.LINK_ID=?', [AOwner, AAccount, ALink]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<string>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: string;
            AItem := AQuery.Fields[0].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCESS_GROUP快照。使用位置：TNetelAccounts.AccessGroups。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.AccessMembers(AIncludeMembers: SmallInt; const AOwner: string): TArray<TAccessMembersRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select G.GROUP_ID,G.GROUP_NAME,M.ACCOUNT_ID,M.LINK_ID from NETEL_ACCESS_GROUP G ' +
      'left join NETEL_ACCESS_MEMBER M on G.GROUP_ID=M.GROUP_ID and cast(? as smallint)=1 ' +
      'where G.OWNER_ID=? order by G.GROUP_NAME,G.GROUP_ID', [AIncludeMembers, AOwner]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TAccessMembersRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TAccessMembersRow;
            AItem.GroupId := AQuery.Fields[0].AsWideString;
            AItem.Name := AQuery.Fields[1].AsWideString;
            AItem.Account := AQuery.Fields[2].AsWideString;
            AItem.Link := AQuery.Fields[3].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_DEVICE快照。使用位置：TNetelAccounts.DeviceIds。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.DeviceIds(const AAccount: string): TArray<string>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select PEER_ID from NETEL_ACCOUNT_DEVICE where ACCOUNT_ID=:account', [AAccount]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<string>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: string;
            AItem := AQuery.Fields[0].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT快照。使用位置：TNetelAccounts.Contacts。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.Contacts(const AOwner: string): TArray<TContactsRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select A.ACCOUNT_ID,A.ACCOUNT_NAME,L.REVISION,L.IS_DELETED,L.IS_BLOCKED,' +
      'R.REVISION,R.IS_DELETED from NETEL_ACCOUNT A left join NETEL_FRIEND_EDGE L ' +
      'on L.OWNER_ID=:me and L.OTHER_ID=A.ACCOUNT_ID left join NETEL_FRIEND_EDGE R ' +
      'on R.OWNER_ID=A.ACCOUNT_ID and R.OTHER_ID=:local where (A.ACCOUNT_ID=:self or L.REVISION is not null ' +
      'or R.REVISION is not null) and exists (select 1 from NETEL_ACCOUNT_DEVICE D ' +
      'where D.ACCOUNT_ID=A.ACCOUNT_ID) order by A.ACCOUNT_NAME,A.ACCOUNT_ID', [AOwner, AOwner, AOwner]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TContactsRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TContactsRow;
            AItem.Id := AQuery.Fields[0].AsWideString;
            AItem.Name := AQuery.Fields[1].AsWideString;
            AItem.Revision := AQuery.Fields[2].AsLargeInt;
            AItem.Deleted := AQuery.Fields[3].AsBoolean;
            AItem.Blocked := AQuery.Fields[4].AsBoolean;
            AItem.OtherRevision := AQuery.Fields[5].AsLargeInt;
            AItem.OtherDeleted := AQuery.Fields[6].AsBoolean;
            AItem.HasOther := not AQuery.Fields[5].IsNull;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_MESSAGE快照。使用位置：TNetelAccounts.ReadTexts。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.RecentTexts(const AOwner, AOther: string): TArray<TRecentTextsRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select first 100 MESSAGE_ID,AUTHOR_ACCOUNT,TARGET_ACCOUNT,BODY,SENT_AT ' +
      'from NETEL_ACCOUNT_MESSAGE where GROUP_ID is null and ((AUTHOR_ACCOUNT=:me1 and TARGET_ACCOUNT=:target1) ' +
      'or (AUTHOR_ACCOUNT=:target2 and TARGET_ACCOUNT=:me2)) order by SENT_AT desc,MESSAGE_ID desc', [AOwner, AOther, AOther, AOwner]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TRecentTextsRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TRecentTextsRow;
            AItem.Id := AQuery.Fields[0].AsWideString;
            AItem.Sender := AQuery.Fields[1].AsWideString;
            AItem.Target := AQuery.Fields[2].AsWideString;
            AItem.Body := AQuery.Fields[3].AsWideString;
            AItem.SentAt := AQuery.Fields[4].AsLargeInt;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_MESSAGE快照。使用位置：TNetelAccounts.ChatHistory。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.DirectHistory(ABefore: Int64; const AOwner, AOther: string; ALimit: Integer): TArray<TDirectHistoryRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select first ' + IntToStr(ALimit) +
      ' LOCAL_SEQ,MESSAGE_ID,AUTHOR_ACCOUNT,AUTHOR_PEER,BODY,SENT_AT from NETEL_ACCOUNT_MESSAGE ' +
      'where GROUP_ID is null and LOCAL_SEQ<:before and ((AUTHOR_ACCOUNT=:me1 and TARGET_ACCOUNT=:target1) ' +
      'or (AUTHOR_ACCOUNT=:target2 and TARGET_ACCOUNT=:me2)) order by LOCAL_SEQ desc', [ABefore, AOwner, AOther, AOther, AOwner]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TDirectHistoryRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TDirectHistoryRow;
            AItem.Sequence := AQuery.Fields[0].AsLargeInt;
            AItem.Id := AQuery.Fields[1].AsWideString;
            AItem.Author := AQuery.Fields[2].AsWideString;
            AItem.Peer := AQuery.Fields[3].AsWideString;
            AItem.Body := AQuery.Fields[4].AsWideString;
            AItem.SentAt := AQuery.Fields[5].AsLargeInt;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_CHAT_TARGET快照。使用位置：TNetelAccounts.PumpDelivery。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.DeliveryTargets(const APeer, ACert, AOwner: string; ACopyOnly: Boolean;
  AOffset: Integer): TArray<TDeliveryTargetsRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select first 8 skip :page_offset M.MESSAGE_ID,M.WIRE,S.OTHER_ID,S.LINK_ID,T.ACKED from NETEL_CHAT_TARGET T ' +
      'join NETEL_CHAT_SCOPE S on S.MESSAGE_ID=T.MESSAGE_ID join NETEL_ACCOUNT_MESSAGE M on M.MESSAGE_ID=T.MESSAGE_ID ' +
      'where T.PEER_ID=:peer and T.CERT_ID=:cert and S.OWNER_ID=:owner and T.COPY_ONLY=:iscopy and ' +
      '(T.ACKED=false or (T.COPY_ONLY=true and S.IS_READ=true and T.READ_ACK=false and M.AUTHOR_ACCOUNT<>S.OWNER_ID)) ' +
      'order by M.LOCAL_SEQ', [AOffset, APeer, ACert, AOwner, ACopyOnly]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TDeliveryTargetsRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TDeliveryTargetsRow;
            AItem.Id := AQuery.Fields[0].AsWideString;
            AItem.Wire := AQuery.Fields[1].AsWideString;
            AItem.Other := AQuery.Fields[2].AsWideString;
            AItem.Link := AQuery.Fields[3].AsWideString;
            AItem.Acked := AQuery.Fields[4].AsBoolean;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取P2P_PEER快照。使用位置：TNetelAccounts.PumpFriends。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.TrustedFriends: TArray<TTrustedFriendsRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select PEER_ID,PUBLIC_KEY from P2P_PEER where IS_FRIEND=true and PUBLIC_KEY is not null');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TTrustedFriendsRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TTrustedFriendsRow;
            AItem.Peer := AQuery.Fields[0].AsWideString;
            AItem.Key := AQuery.Fields[1].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_GROUP快照。使用位置：TNetelAccounts.Groups。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.GroupIds: TArray<string>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select GROUP_ID from NETEL_ACCOUNT_GROUP order by GROUP_ID');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<string>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: string;
            AItem := AQuery.Fields[0].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_GROUP_REMOVAL快照。使用位置：TNetelAccounts.PumpGroupRemovals。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.GroupRemovals: TArray<TGroupRemovalsRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select ACCOUNT_ID,PUBLIC_KEY,WIRE from NETEL_ACCOUNT_GROUP_REMOVAL');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TGroupRemovalsRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TGroupRemovalsRow;
            AItem.Account := AQuery.Fields[0].AsWideString;
            AItem.Key := AQuery.Fields[1].AsWideString;
            AItem.Wire := AQuery.Fields[2].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_MESSAGE快照。使用位置：TNetelAccounts.PumpGroups。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PendingGroupTexts(const AGroup: string; ARevision: Int64; const ALocal, APeer: string): TArray<string>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select first 4 M.WIRE from NETEL_ACCOUNT_MESSAGE M where M.GROUP_ID=:group ' +
      'and M.GROUP_REVISION=:revision and M.AUTHOR_PEER=:me and not exists ' +
      '(select 1 from NETEL_ACCOUNT_DELIVERY D where D.MESSAGE_ID=M.MESSAGE_ID and D.PEER_ID=:peer) ' +
      'order by M.LOCAL_SEQ', [AGroup, ARevision, ALocal, APeer]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<string>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: string;
            AItem := AQuery.Fields[0].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_MESSAGE快照。使用位置：TNetelAccounts.GroupHistory。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.GroupHistory(const AGroup: string; ABefore: Int64; ALimit: Integer): TArray<TGroupHistoryRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select first ' + IntToStr(ALimit) +
      ' M.LOCAL_SEQ,M.MESSAGE_ID,M.AUTHOR_ACCOUNT,A.ACCOUNT_NAME,M.BODY,M.SENT_AT ' +
      'from NETEL_ACCOUNT_MESSAGE M join NETEL_ACCOUNT A on M.AUTHOR_ACCOUNT=A.ACCOUNT_ID ' +
      'where M.GROUP_ID=:group and M.LOCAL_SEQ<:before order by M.LOCAL_SEQ desc', [AGroup, ABefore]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TGroupHistoryRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TGroupHistoryRow;
            AItem.Sequence := AQuery.Fields[0].AsLargeInt;
            AItem.Id := AQuery.Fields[1].AsWideString;
            AItem.Author := AQuery.Fields[2].AsWideString;
            AItem.Name := AQuery.Fields[3].AsWideString;
            AItem.Body := AQuery.Fields[4].AsWideString;
            AItem.SentAt := AQuery.Fields[5].AsLargeInt;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取P2P_PEER快照。使用位置：TNetelAccounts.InvitationCandidates。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.InvitationPeers(const ALocal, AAccount: string): TArray<TInvitationPeersRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select P.PEER_ID,P.PEER_NAME from P2P_PEER P ' +
      'where P.PUBLIC_KEY is not null and char_length(P.PUBLIC_KEY)>0 and P.PEER_ID<>:local ' +
      'and not exists (select 1 from NETEL_ACCOUNT_DEVICE D where D.PEER_ID=P.PEER_ID ' +
      'and D.ACCOUNT_ID=:account) order by P.PEER_NAME,P.PEER_ID', [ALocal, AAccount]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TInvitationPeersRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TInvitationPeersRow;
            AItem.Peer := AQuery.Fields[0].AsWideString;
            AItem.Name := AQuery.Fields[1].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_LOCAL_ACCOUNT_KEY快照。使用位置：TNetelAccounts.LoadHome。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.LocalAccounts: TArray<string>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select ACCOUNT_ID from NETEL_LOCAL_ACCOUNT_KEY');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<string>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: string;
            AItem := AQuery.Fields[0].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_FILE_TARGET快照。使用位置：TNetelAccounts.LoadFileRules。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.FileTargets: TArray<TFileTargetsRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select TRANSFER_ID,ACCOUNT_ID,SENDER_CERTIFICATE_ID,TARGET_CERTIFICATE_ID from NETEL_ACCOUNT_FILE_TARGET');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TFileTargetsRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TFileTargetsRow;
            AItem.Transfer := AQuery.Fields[0].AsWideString;
            AItem.Account := AQuery.Fields[1].AsWideString;
            AItem.SenderCert := AQuery.Fields[2].AsWideString;
            AItem.TargetCert := AQuery.Fields[3].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_OPERATION快照。使用位置：TNetelAccounts.Operation。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.Operation(const AId: string): TArray<TOperationRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select PEER_ID,PEER_KEY,PHASE,EXPIRES_AT,PAYLOAD from NETEL_ACCOUNT_OPERATION where OP_ID=?', [AId]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TOperationRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TOperationRow;
            AItem.Peer := AQuery.Fields[0].AsWideString;
            AItem.Key := AQuery.Fields[1].AsWideString;
            AItem.Phase := AQuery.Fields[2].AsWideString;
            AItem.Expires := AQuery.Fields[3].AsLargeInt;
            AItem.Payload := AQuery.Fields[4].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_OPERATION快照。使用位置：TNetelAccounts.Operations。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.PendingOperations: TArray<string>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select OP_ID from NETEL_ACCOUNT_OPERATION where PHASE not in (''closed'',''active'',''acked'')');
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<string>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: string;
            AItem := AQuery.Fields[0].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：读取NETEL_ACCOUNT_PAIRING快照。使用位置：TNetelAccounts.ReadPairing。
 实现方法：在锁内完成参数绑定和读取，返回独立值。写入时间：2026-12-30 18:26。}
function TMdNetelLocal.Pairing(const AId: string): TArray<TPairingRow>;
begin
  FLock.Acquire;
  try
    var AQuery := Query('select ACCOUNT_ID,PEER_ID,DIRECTION,EXPIRES_AT,REVISION,JOIN_REQUEST,APPROVAL,RECEIPT ' +
      'from NETEL_ACCOUNT_PAIRING where PAIR_ID=:ID', [AId]);
    try
      AQuery.DisableControls;
      try
        AQuery.Open;
        var AItems := TList<TPairingRow>.Create;
        try
          while not AQuery.Eof do
          begin
            var AItem: TPairingRow;
            AItem.Account := AQuery.Fields[0].AsWideString;
            AItem.Peer := AQuery.Fields[1].AsWideString;
            AItem.Direction := AQuery.Fields[2].AsInteger;
            AItem.Expires := AQuery.Fields[3].AsLargeInt;
            AItem.Revision := AQuery.Fields[4].AsLargeInt;
            AItem.Request := AQuery.Fields[5].AsWideString;
            AItem.Approval := AQuery.Fields[6].AsWideString;
            AItem.Receipt := AQuery.Fields[7].AsWideString;
            AItems.Add(AItem);
            AQuery.Next;
          end;
          Result := AItems.ToArray;
        finally
          AItems.Free;
        end;
      finally
        AQuery.EnableControls;
      end;
    finally
      AQuery.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{$ENDREGION}

end.
