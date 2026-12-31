unit P2P.FirebirdStore;

interface

uses
  System.SysUtils, MdNetelLocal, P2P.Storage.Intf, P2P.Comm.Intf,
  P2P.SharedFiles.Intf, P2P.Blog.Store, P2P.Identity, Netel.Accounts;

type
  TPeerEndpointScope = MdNetelLocal.TPeerEndpointScope;
  TStoredPeer = MdNetelLocal.TStoredPeer;

const
  pesLan = MdNetelLocal.pesLan;
  pesWan = MdNetelLocal.pesWan;

type
  // 索引持有主数据模块引用，队列不打开或关闭自己的数据库连接。
  TFileRemovalIndex = class
  private
    FLocal: TMdNetelLocal;
  public
{$IFDEF FILE_REMOVAL_DIAGNOSTICS}
    class var BeforeArchive: TProc;
{$ENDIF}
    constructor Create(ALocal: TMdNetelLocal);
    destructor Destroy; override;
    procedure OpenAndImport(const APath: string; const AStopping: TFunc<Boolean>);
    function Contains(const AId: string): Boolean;
    procedure Archive(const AId: string);
  end;

  TFirebirdStore = class(TInterfacedObject, IChatStore)
  private
    FLocal: TMdNetelLocal;
  public
    constructor Create(const ADatabasePath, AVendorLibrary: string);
    destructor Destroy; override;
    procedure SavePeerEndpoint(const APeerId: TGUID; const AName: string;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
    function SaveObservedPeerEndpoint(const APeerId: TGUID;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope): Boolean;
    procedure ImportWanPeers(const APeers: TArray<TStoredPeer>; const ALocalId: TGUID);
    function CreateBlogStore(const ALocalId: string): TBlogStore;
    function IsAccountTransfer(const AId: string): Boolean;
    function OpenAccounts(const APeer: TPeerPublicIdentity; AKey: TPeerIdentity): TNetelAccounts;
    function CreateFileRemovalIndex: TFileRemovalIndex;
    function ReadShares: TLocalShares;
    procedure SaveShare(const AShare: TLocalShare; const AOwner: string = '');
    procedure DeleteShare(const AShareId: string);
    function ReadPeers(AOnlySuperNodes: Boolean = False;
      const APeerId: string = ''): TArray<TStoredPeer>;
    procedure SaveSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
    procedure SetPeerSuperNode(const APeerId: TGUID; AEnabled: Boolean);
    function SaveAutoSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint): Boolean;
    procedure ClearAutoSuperNode(const APeerId: TGUID);
    procedure ResetAutoSuperNodes;
    function ReadPeerPublicKey(const APeerId: TGUID): string;
    procedure SavePeerPublicKey(const APeerId: TGUID; const AName, AKey, AExpected: string);
    function ReadState(const AKey: string): string;
    procedure MarkFriend(const APeerId: string);
    procedure SaveApprovedFriend(const APeerId, AFriendRequests: string);
    procedure RemoveFriend(const APeerId, AFriendRequests: string);
    procedure WriteState(const AKey, AValue: string);
    procedure DeleteChatHistory(const AChatId, AChatState: string);
    function ChatEpoch(const AChat: string; AMember: Integer): Int64;
    function SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
      const ASign: TFunc<TChatMessage, string>): Boolean;
    function SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
      ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
    function HasChatStreams(const AChat: string): Boolean;
    function NeededRanges(const AChat, APage: string): TArray<string>;
    function ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
      const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
    function NextMessageSequence: Int64;
    function AddMessage(const AChatId: string; const AMessage: TChatMessage): Boolean;
    function ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
    function ReadHistory(const AChatId: string; ABefore: Int64;
      ALimit: Integer): TArray<TChatMessage>;
    function ReadImage(const AChatId: string; ASequence: Int64): TBytes;
    function ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
  end;

implementation

{作用：初始化本机存储。使用位置：应用与诊断。
 实现方法：保持 IChatStore 引用计数并持有数据模块。写入时间：2026-12-30 18:26。}
constructor TFirebirdStore.Create(const ADatabasePath, AVendorLibrary: string);
begin
  inherited Create;
  FLocal := TMdNetelLocal.OpenDatabase(ADatabasePath, AVendorLibrary);
end;

{作用：释放本机数据模块。使用位置：通讯关闭。
 实现方法：在存储的最后一个引用释放时关闭。写入时间：2026-12-30 18:26。}
destructor TFirebirdStore.Destroy;
begin
  TMdNetelLocal.ReleaseDatabase(FLocal);
  inherited Destroy;
end;

{作用：建立共享本机数据模块的删除索引。使用位置：应用接线。
 实现方法：交给删除队列现有模块的引用。写入时间：2026-12-18 18:30。}
function TFirebirdStore.CreateFileRemovalIndex: TFileRemovalIndex;
begin
  Result := TFileRemovalIndex.Create(FLocal);
end;

{作用：保存删除索引的数据模块引用。使用位置：创建文件模块。
 实现方法：增加引用以保护后台操作期间的连接寿命。写入时间：2026-12-18 18:30。}
constructor TFileRemovalIndex.Create(ALocal: TMdNetelLocal);
begin
  inherited Create;
  FLocal := ALocal.Retain;
end;

{作用：归还删除索引所持引用。使用位置：删除队列退出。
 实现方法：主存储仍在使用时保持连接打开。写入时间：2026-12-18 18:30。}
destructor TFileRemovalIndex.Destroy;
begin
  TMdNetelLocal.ReleaseDatabase(FLocal);
  inherited Destroy;
end;

{作用：创建共享数据库连接的 Blog 存储。使用位置：通讯所有者初始化。
 实现方法：返回绑定现有连接的存储，调用者负责释放。写入时间：2026-12-01 16:34。}
function TFirebirdStore.CreateBlogStore(const ALocalId: string): TBlogStore;
begin
  Result := TBlogStore.Create(FLocal, ALocalId);
end;

{作用：接通账号业务。使用位置：正式 Netel 的通讯所有者启动。
 实现方法：用同一 Firebird 连接装载账号数据。写入时间：2026-12-26 23:31。}
function TFirebirdStore.OpenAccounts(const APeer: TPeerPublicIdentity;
  AKey: TPeerIdentity): TNetelAccounts;
begin
  Result := TNetelAccounts.Create(FLocal, APeer, AKey);
end;

{作用：转交 ReadShares 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadShares: TLocalShares;
begin
  Result := FLocal.ReadShares;
end;

{作用：转交 SaveShare 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.SaveShare(const AShare: TLocalShare; const AOwner: string);
begin
  FLocal.SaveShare(AShare, AOwner);
end;

{作用：转交 DeleteShare 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.DeleteShare(const AShareId: string);
begin
  FLocal.DeleteShare(AShareId);
end;

{作用：转交 NextMessageSequence 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.NextMessageSequence: Int64;
begin
  Result := FLocal.NextMessageSequence;
end;

{作用：转交 ReadState 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadState(const AKey: string): string;
begin
  Result := FLocal.ReadAppState(AKey);
end;

{作用：转交 WriteState 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.WriteState(const AKey, AValue: string);
begin
  FLocal.WriteAppState(AKey, AValue);
end;

{作用：转交 DeleteChatHistory 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.DeleteChatHistory(const AChatId, AChatState: string);
begin
  FLocal.DeleteChatHistory(AChatId, AChatState);
end;

{作用：转交 AddMessage 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.AddMessage(const AChatId: string;
  const AMessage: TChatMessage): Boolean;
begin
  Result := FLocal.AddMessage(AChatId, AMessage);
end;

{作用：转交 ReadIncomingSequences 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
begin
  Result := FLocal.ReadIncomingSequences(AChatId);
end;

{作用：转交 ReadHistory 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadHistory(const AChatId: string; ABefore: Int64;
  ALimit: Integer): TArray<TChatMessage>;
begin
  Result := FLocal.ReadHistory(AChatId, ABefore, ALimit);
end;

{作用：转交 ReadImage 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadImage(const AChatId: string; ASequence: Int64): TBytes;
begin
  Result := FLocal.ReadImage(AChatId, ASequence);
end;

{作用：转交 ReadVoice 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
begin
  Result := FLocal.ReadVoice(AChatId, ASequence);
end;

{作用：转交 SetPeerSuperNode 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.SetPeerSuperNode(const APeerId: TGUID; AEnabled: Boolean);
begin
  FLocal.SetPeerSuperNode(APeerId, AEnabled);
end;

{作用：转交 SaveAutoSuperNode 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.SaveAutoSuperNode(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint): Boolean;
begin
  Result := FLocal.SaveAutoSuperNode(APeerId, AEndpoint);
end;

{作用：转交 ClearAutoSuperNode 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.ClearAutoSuperNode(const APeerId: TGUID);
begin
  FLocal.ClearAutoSuperNode(APeerId);
end;

{作用：转交 ResetAutoSuperNodes 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.ResetAutoSuperNodes;
begin
  FLocal.ResetAutoSuperNodes;
end;

{作用：转交 SaveSuperNode 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.SaveSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
begin
  FLocal.SaveSuperNode(APeerId, AEndpoint);
end;

{作用：转交 ReadPeerPublicKey 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadPeerPublicKey(const APeerId: TGUID): string;
begin
  Result := FLocal.ReadPeerPublicKey(APeerId);
end;

{作用：转交 SavePeerPublicKey 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.SavePeerPublicKey(const APeerId: TGUID;
  const AName, AKey, AExpected: string);
begin
  FLocal.SavePeerPublicKey(APeerId, AName, AKey, AExpected);
end;

{作用：转交 MarkFriend 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.MarkFriend(const APeerId: string);
begin
  FLocal.MarkFriend(APeerId);
end;

{作用：转交 SaveApprovedFriend 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.SaveApprovedFriend(const APeerId, AFriendRequests: string);
begin
  FLocal.SaveApprovedFriend(APeerId, AFriendRequests);
end;

{作用：转交 RemoveFriend 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.RemoveFriend(const APeerId, AFriendRequests: string);
begin
  FLocal.RemoveFriend(APeerId, AFriendRequests);
end;

{作用：转交 SavePeerEndpoint 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.SavePeerEndpoint(const APeerId: TGUID; const AName: string;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
begin
  FLocal.SavePeerEndpoint(APeerId, AName, AEndpoint, AScope, AIsFriend);
end;

{作用：转交 SaveObservedPeerEndpoint 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.SaveObservedPeerEndpoint(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope): Boolean;
begin
  Result := FLocal.SaveObservedPeerEndpoint(APeerId, AEndpoint, AScope);
end;

{作用：转交 ImportWanPeers 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFirebirdStore.ImportWanPeers(const APeers: TArray<TStoredPeer>; const ALocalId: TGUID);
begin
  FLocal.ImportWanPeers(APeers, ALocalId);
end;

{作用：转交 ReadPeers 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ReadPeers(AOnlySuperNodes: Boolean;
  const APeerId: string): TArray<TStoredPeer>;
begin
  Result := FLocal.ReadPeers(AOnlySuperNodes, APeerId);
end;

{作用：转交 IsAccountTransfer 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.IsAccountTransfer(const AId: string): Boolean;
begin
  Result := FLocal.IsAccountTransfer(AId);
end;

{作用：转交 ChatEpoch 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ChatEpoch(const AChat: string; AMember: Integer): Int64;
begin
  Result := FLocal.ChatEpoch(AChat, AMember);
end;

{作用：转交 SaveOutgoing 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
      const ASign: TFunc<TChatMessage, string>): Boolean;
begin
  Result := FLocal.SaveOutgoing(AChat, AMessage, ASign);
end;

{作用：转交 SyncPage 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
  ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
begin
  Result := FLocal.SyncPage(AChat, AMode, ARanges, AAfter, AMax, ALimit, AViewer, ANext, AUpper);
end;

{作用：转交 HasChatStreams 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.HasChatStreams(const AChat: string): Boolean;
begin
  Result := FLocal.HasChatStreams(AChat);
end;

{作用：转交 NeededRanges 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.NeededRanges(const AChat, APage: string): TArray<string>;
begin
  Result := FLocal.NeededRanges(AChat, APage);
end;

{作用：转交 ImportPage 请求。使用位置：TFirebirdStore。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFirebirdStore.ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
  const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
begin
  Result := FLocal.ImportPage(AChat, ALocal, APage, AMembers, AValidate);
end;

{作用：转交 OpenAndImport 请求。使用位置：TFileRemovalIndex。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFileRemovalIndex.OpenAndImport(const APath: string; const AStopping: TFunc<Boolean>);
begin
  FLocal.OpenAndImport(APath, AStopping);
end;

{作用：转交 Contains 请求。使用位置：TFileRemovalIndex。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
function TFileRemovalIndex.Contains(const AId: string): Boolean;
begin
  Result := FLocal.Contains(AId);
end;

{作用：转交 Archive 请求。使用位置：TFileRemovalIndex。
 实现方法：保留现有接口，由本机数据模块完成访问。写入时间：2026-12-30 18:26。}
procedure TFileRemovalIndex.Archive(const AId: string);
begin
{$IFDEF FILE_REMOVAL_DIAGNOSTICS}
  if Assigned(BeforeArchive) then
    BeforeArchive();
{$ENDIF}
  FLocal.Archive(AId);
end;

end.
