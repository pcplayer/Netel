unit Netel.Accounts;

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections, MdNetelLocal, P2P.Identity, Netel.AccountProof,
  P2P.Chat.Intf, P2P.Storage.Intf;

type
  ELocalAccountProofError = class(EConvertError);

  TAccountContact = record
    Id, Name, Status, Details: string;
    Revision: Int64;
    Active, Deleted, Blocked: Boolean;
  end;

  TAccessGroup = record
    Id, Name: string;
    Members: TArray<string>;
  end;

  TAccessSubject = MdNetelLocal.TAccessSubject;

  TAccountText = record
    Id, Sender, Target, Body, GroupId: string;
    SentAt, GroupRevision: Int64;
  end;

  TAccountIntroductionEvent = procedure(const APeer: string) of object;
  TAccountTransport = reference to function(const APeer, AKey, AText: string): Boolean;

  TPeerIntroduction = record
    Peer, Key, Ticket, IP: string;
    Port: Integer;
  end;

  TAccountInvitation = record
    Id, Manager, AccountId, AccountName: string;
  end;

  TAccountGroupMember = record
    Id, PublicKey: string;
  end;

  TAccountGroup = record
    Id, Owner, Name, Wire: string;
    Revision: Int64;
    Closed: Boolean;
    Members: TArray<TAccountGroupMember>;
  end;

  TNetelAccounts = class
  private type
    TAccountWarning = (awInvalidProof, awDeviceMismatch);
    TAccountWarnings = set of TAccountWarning;
    TOperation = record
      Id, Peer, Key, Phase, Data: string;
      Expires: Int64;
    end;
    TFragment = record
      Id, Digest, Data: string;
      Next, Count: Integer;
      UntilTick: UInt64;
    end;
    TPairing = record
      Id, AccountId, PeerId, Request, Approval, Receipt: string;
      Direction: Integer;
      ExpiresAt, Revision: Int64;
    end;
  private
    FLocal: TMdNetelLocal;
    FDeviceKey: TPeerIdentity;
    FPeer: TPeerPublicIdentity;
    FRoster: TAccountRoster;
    FHomeId, FPendingId, FPendingNote, FStatus, FOutgoing: string;
    FNextControl: UInt64;
    FFragments: TDictionary<string, TFragment>;
    FFileRules: TDictionary<string, string>;
    FJoining: Boolean;

    FChallenges: TDictionary<string, string>;
    FNextFriends: UInt64;
    FNextIntroduction: UInt64;
    FPresentationCount: Integer;
    FIssued: TDictionary<string, TPair<string, string>>;
    FPresented: TDictionary<string, string>;
    FIntroduced: TDictionary<string, string>;
    FNextDelivery: UInt64;
    FNextRoster: UInt64;
    FNextGroup: UInt64;
    FNextGroupState: UInt64;
    FChatVersion: UInt64;
    FChatCacheVersion: UInt64;
    FChatCache: TArray<TChatInfo>;
    FInactivePeers: TArray<string>;
    FOnRemovePeer: TAccountIntroductionEvent;
    FOnGroupsRemoved: TProc;
    FWarnings: TDictionary<string, TAccountWarnings>;
    function SettingsRevision: Int64;
    procedure SignSettings;
    procedure StoreSettings(ARevision: Int64; const AWire: string);
    procedure ApplySettings(const AWire: string);
    procedure SendSettingsVersion(const APeer, AKey: string; const ASend: TAccountTransport);
    function PeerAccount(const APeer: string): string;
    function Edge(const AOwner, AOther: string): Int64;
    function LinkId(const AOther: string): string;
    function PeerFriend(const APeer, AKey: string): Boolean;
    procedure ApplyEdge(const AWire: string);
    procedure SendEdges(const APeer, AKey, AOther: string; AOwnDevice: Boolean; const ASend: TAccountTransport);
    procedure PumpFriends(ANow: UInt64; const ASend: TAccountTransport);
    procedure SaveScope(const AMsg: TAccountText; const AAuthor: string);
    procedure PlanTargets(const AMsg: TAccountText; const AAuthor, AAccount: string; ACopy: Boolean);
    procedure PumpDelivery(const APeer, AKey, AAccount: string; const ASend: TAccountTransport);
    procedure ProcessReceipt(const APeer, AAccount, AId: string);
    procedure FillChatState(var AChat: TChatInfo);
    function IssueIntroduction(const ADevice, AContact: string; const ARoster: TAccountRoster;
      AReverse: Boolean = False): string;
    function CheckTicket(const ATicket, APeer: string; ALocalDevice: Boolean): string;
    function SignIntroduction(const AKind, AData: string; ALocal, ARemote: UInt64): string;
    procedure CheckTransferHistory(const AHome: TAccountRoster);
    procedure LoadHome;
    procedure RestoreHome(const ARoster: TAccountRoster);
    function SignerFor(const ARoster: TAccountRoster): TPeerIdentity;
    function Operation(const AId: string): TOperation;
    procedure SaveOperation(const AOp: TOperation);
    function Operations: TArray<TOperation>;
    procedure QueueRevoke(const ARoster: TAccountRoster; const ADevice: TAccountDevice; ASigner: TPeerIdentity);
    procedure ApplyRevoke(const APeer, AKey, AId, AData: string; const ASend: TAccountTransport);
    procedure ProcessControl(const APeer, AKey, AId, AMethod, AStep, AData: string; const ASend: TAccountTransport);
    procedure LoadFileRules;
    procedure SetWarning(const APeer: string; AWarning: TAccountWarning; AEnabled: Boolean);
    function ReadRoster(const AAccount: string): TAccountRoster;
    function DeviceKey(const ARoster: TAccountRoster; const APeer: string): string;
    function DeviceIds(const AAccount: string): TArray<string>;
    procedure CommitRoster(const ARoster: TAccountRoster);
    procedure AcceptRoster(const ADocument, ASource, APeer, AKey: string);
    procedure StoreText(const AMessage: TAccountText; const AAuthor, AWire: string);
    function ReadGroup(const AId: string): TAccountGroup;
    function DecodeGroup(const AData, ATrustedKey: string): TAccountGroup;
    procedure WriteGroup(const AGroup: TAccountGroup);
    procedure SignGroup(var AGroup: TAccountGroup);
    function GroupMemberKey(const AGroup: TAccountGroup; const AAccount: string): string;
    function GroupIntroduces(const AOwner, AAccount, APublicKey: string): Boolean;
    function OwnedGroup(const AChat: string): TAccountGroup;
    function GroupHistory(const AChat: string; ABefore: Int64; ALimit: Integer): TArray<TChatMessage>;
    function GroupViews: TArray<TChatInfo>;
    function Groups: TArray<TAccountGroup>;
    procedure PumpGroups(ANow: UInt64; const ATransport: TAccountTransport);
    procedure PumpGroupRemovals(const ATransport: TAccountTransport);
    function HandleGroup(const APeer, AKey, AAccount, AText: string; const ATransport: TAccountTransport): Boolean;
    function TrustedKey(const APeerId: string): string;
    function ReadPairing(const AId: string): TPairing;
    procedure SavePairing(const APair: TPairing);
    procedure SaveRoster(const ARoster: TAccountRoster);
    procedure CommitAccountName(const ARoster: TAccountRoster);
    function HasPendingApproval: Boolean;
    function LoadSigner: TPeerIdentity;
    procedure LoadOrCreate;
    procedure CheckLocalDevice(const ARoster: TAccountRoster);
    function ReadRequest(const AData: string; out APeer: TPeerPublicIdentity): TJSONObject;
  public
    constructor Create(ALocal: TMdNetelLocal; const APeer: TPeerPublicIdentity;
      ADeviceKey: TPeerIdentity);
    destructor Destroy; override;
    property HomeId: string read FHomeId;
    property PendingId: string read FPendingId;
    property PendingNote: string read FPendingNote;
    property Outgoing: string read FOutgoing;
    property DeviceStatus: string read FStatus;
    function HomeName: string;
    function DeviceToken(const APeer: string): string;
    procedure BindFile(const AId, APeer, AToken: string);
    function FileAllowed(const AId, APeer: string): Boolean;
    function IsDeviceTransfer(const AId: string): Boolean;
    function ActiveDeviceKey(const APeer: string): string;
    property Joining: Boolean read FJoining;
    procedure InviteOnline(const APeer, AKey: string);
    procedure DecideOnline(const AId: string; AAccept: Boolean);
    function HandleControl(const APeer, AKey, AText: string; const ASend: TAccountTransport): string;
    function SendParts(const APeer, AKey, AText: string; const ASend: TAccountTransport): Boolean;
    procedure PumpControl(ANow: UInt64; const ASend: TAccountTransport);
    function AccountWarning(const APeer: string): Boolean;
    procedure RejectProof(const APeer: string);
    function Snapshot: TAccountRoster;
    function IsManager: Boolean;
    procedure RenameAccount(const AName: string);
    procedure RevokeDevice(const APeer: string);
    procedure ImportAccountName(const AData: string);
    function CertifiedPeerKey(const APeer: string): string;
    function PublicContact: string;
    procedure ImportContact(const AData, AAnchor, AKey: string);
    function Contacts(AIncludeInactive: Boolean = False): TArray<TAccountContact>;
    function Linked(const AOther: string): Boolean;
    procedure HandleSettings(const APeer, AKey, AText: string; const ASend: TAccountTransport);
    function AccessOwner: string;
    function AccessGroups(AMembers: Boolean = False): TArray<TAccessGroup>;
    function AccessSubject(const APeer, AKey: string): TAccessSubject;
    function MemberGroups(const ASubject: TAccessSubject): TArray<string>;
    function SaveAccessGroup(const AOwner: string; const AGroup: TAccessGroup): string;
    procedure DeleteAccessGroup(const AOwner, AId: string);
    function FriendDetails(const AContact: TAccountContact): string;
    procedure AckIntroduction(const AManager, AKey: string; const AIntro: TPeerIntroduction; const ASend: TAccountTransport);
    procedure ChangeFriend(const AOwner, AOther: string; AExpected: Int64; ADeleted, ABlocked: Boolean);
    procedure HandleFriend(const APeer, AKey, AText: string; const ASend: TAccountTransport);
    procedure ReadThrough(const AChat: string; ASequence: Int64);
    function ReadTexts(const AAccount: string): TArray<TAccountText>;
    function ChatViews: TArray<TChatInfo>;
    function ChatHistory(const AChat: string; ABefore: Int64; ALimit: Integer): TArray<TChatMessage>;
    function ChatTarget(const AChat: string): string;
    class function IsAccountChat(const AChat: string): Boolean; static;
    class function IsAccountGroup(const AChat: string): Boolean; static;
    function CreateGroup(const ATitle: string): string;
    procedure AddGroupPeer(const AChat, APeer: string);
    procedure RemoveGroupAccount(const AChat, AAccount: string);
    procedure RenameGroup(const AChat, AName: string);
    procedure CloseGroup(const AChat: string);
    procedure LeaveGroup(const AChat: string; const ATransport: TAccountTransport);
    procedure SendGroupText(const AChat, ABody: string);
    property ChatVersion: UInt64 read FChatVersion;
    property InactivePeers: TArray<string> read FInactivePeers;
    property OnGroupsRemoved: TProc write FOnGroupsRemoved;
    property OnRemovePeer: TAccountIntroductionEvent write FOnRemovePeer;
    function DirectAllowed(const APeer: string): Boolean;
    procedure SendText(const AAccount, AText: string);
    procedure ConnectionReady;
    procedure PumpTexts(ANow: UInt64; const ATransport: TAccountTransport;
      AIntroduce: TAccountIntroductionEvent);
    class function IsAccountMessage(const AChat: string): Boolean; static;
    function HandleText(const APeer, AKey, AText: string; const ATransport: TAccountTransport): Boolean;
    function CreateInvitation(const ATargetPeer: string): string;
    function ReceiveIntroduction(const AManager, AKey, AText: string): TPeerIntroduction;
    function Presentation(const APeer: string; ALocal, ARemote: UInt64): string;
    function VerifyIntroduction(const APeer, AText: string; ALocal, ARemote: UInt64;
      out AKey, AReply: string): Boolean;
    function InvitationCandidates: TArray<TAccountContact>;
    function InspectInvitation(const AData: string): TAccountInvitation;
    function AcceptInvitation(const AData: string): string;
    function ExportRecovery(const APassword: string): string;
    function RestoreRecovery(const AData, APassword: string): TAccountRoster;
    function CreateRequest(const AManagerPeer, ATargetAccount: string;
      const AInvitationId: string = ''): string;
    function InspectRequest(const AData: string): TPeerPublicIdentity;
    function Approve(const AData, ALivePeerKey: string): string;
    function Join(const AData: string): string;
    procedure Confirm(const AData: string);
  end;

implementation

uses
  System.Classes, System.DateUtils, System.NetEncoding, System.Hash, Winapi.Windows,
  P2P.DirectChatSession, P2P.Peer.Intf, P2P.Peer;

const
  ACCOUNT_REQUEST = 'netel.account.join-request.1';
  ACCOUNT_INVITATION = 'netel.account.desktop-invitation.1';
  ACCOUNT_RELEASE = 'netel.account.transfer-release.1';
  ACCOUNT_APPROVAL = 'netel.account.join-approval.1';
  ACCOUNT_RECEIPT = 'netel.account.join-receipt.1';
  PAIR_OUTGOING = 1;
  PAIR_INCOMING = 2;
  PAIR_LIFETIME_SECONDS = 3600;

{作用：建立当前账号服务。使用位置：通讯所有者启动。
 实现方法：借用 Firebird 连接和设备密钥，恢复或创建单设备账号。写入时间：2026-12-26 23:31。}
constructor TNetelAccounts.Create(ALocal: TMdNetelLocal; const APeer: TPeerPublicIdentity;
  ADeviceKey: TPeerIdentity);
begin
  inherited Create;
  FChallenges := TDictionary<string, string>.Create;
  FIssued := TDictionary<string, TPair<string, string>>.Create;
  FPresented := TDictionary<string, string>.Create;
  FIntroduced := TDictionary<string, string>.Create;
  FWarnings := TDictionary<string, TAccountWarnings>.Create;
  FLocal := ALocal;
  FDeviceKey := ADeviceKey;
  FPeer := APeer;
  if Trim(FPeer.Name) = '' then
    FPeer.Name := GUIDToString(FPeer.Id);
  FFragments := TDictionary<string, TFragment>.Create;
  FFileRules := TDictionary<string, string>.Create;
  FLocal.EnsureAccountSchema;
  try
    LoadOrCreate;
    LoadHome;
    LoadFileRules;
    FJoining := FLocal.PendingOperationCount > 0;
    if FJoining then
      FStatus := '正在恢复账号状态';
  except
    on ELocalAccountProofError do
      raise;
    on AError: Exception do
      raise ELocalAccountProofError.Create('无法核对本机账号：' + AError.Message);
  end;
end;

{作用：释放账号提示。使用位置：通讯所有者结束。
 实现方法：释放本实例的内存记录。写入时间：2026-12-28 01:19。}
destructor TNetelAccounts.Destroy;
begin
  FFileRules.Free;
  FFragments.Free;
  FChallenges.Free;
  FIssued.Free;
  FPresented.Free;
  FIntroduced.Free;
  FWarnings.Free;
  inherited;
end;

{作用：维护设备对应的账号风险提示。使用位置：账号证明和设备归属复核。
 实现方法：分别清除已恢复的原因，保留其余提示。写入时间：2026-12-28 01:19。}
procedure TNetelAccounts.SetWarning(const APeer: string; AWarning: TAccountWarning; AEnabled: Boolean);
var
  AReasons: TAccountWarnings;
begin
  if not FWarnings.TryGetValue(APeer, AReasons) then
    AReasons := [];
  if (AWarning in AReasons) = AEnabled then
    Exit;
  if AEnabled then
    Include(AReasons, AWarning)
  else
    Exclude(AReasons, AWarning);
  if AReasons = [] then
    FWarnings.Remove(APeer)
  else
    FWarnings.AddOrSetValue(APeer, AReasons);
end;

{作用：记录未通过的账号证明。使用位置：通讯线程处理账号通知和导入。
 实现方法：按已知 Peer 标记，不改变设备会话。写入时间：2026-12-28 01:19。}
procedure TNetelAccounts.RejectProof(const APeer: string);
begin
  SetWarning(APeer, awInvalidProof, True);
end;

{作用：读取账号风险。使用位置：生成联系人快照。
 实现方法：只读当前通讯线程的提示表。写入时间：2026-12-28 01:19。}
function TNetelAccounts.AccountWarning(const APeer: string): Boolean;
begin
  Result := FWarnings.ContainsKey(APeer);
end;

{作用：取得已确认的设备公钥。使用位置：文件配对。
 实现方法：读现有 Peer 身份表，不从传入文件立信。写入时间：2026-12-26 23:31。}
function TNetelAccounts.TrustedKey(const APeerId: string): string;
begin
  Result := FLocal.PeerKeyText(APeerId);
end;

{作用：加载本机账号签发密钥。使用位置：发出转出许可和签发名单。
 实现方法：用账号 GUID 解除本机保护并核对已存公钥。写入时间：2026-12-26 23:31。}
function TNetelAccounts.LoadSigner: TPeerIdentity;
begin
  Result := SignerFor(FRoster);
end;

{作用：读取指定账号的签发材料。使用位置：恢复固定账号及管理操作。
 实现方法：使用账号自身的保护范围和公钥校验。写入时间：2026-12-28 02:48。}
function TNetelAccounts.SignerFor(const ARoster: TAccountRoster): TPeerIdentity;
var
  AText: string;
begin
  AText := FLocal.ProtectedAccountKey(ARoster.AccountId);
  if AText = '' then
    raise EInvalidOpException.Create('此操作需要当前账号的管理设备');
  Result := TPeerIdentity.Create;
  try
    Result.Restore(TNetEncoding.Base64.DecodeStringToBytes(AText), StringToGUID(ARoster.AccountId));
    if TAccountProof.KeyText(Result) <> ARoster.PublicKey then
      raise EInvalidOpException.Create('本机账号签名密钥与账号公钥不一致');
  except
    Result.Free;
    raise;
  end;
end;

{作用：保存签名名单和有效设备。使用位置：账号事务。
 实现方法：校验已信任账号公钥和版本，聚合写入规范化表。写入时间：2026-12-26 23:31。}
procedure TNetelAccounts.SaveRoster(const ARoster: TAccountRoster);
var
  ADevice: TAccountDevice;
  AStored, AExisting: string;
  ACurrent: TAccountRoster;
begin
  AStored := FLocal.AccountPublicKey(ARoster.AccountId);
  if (AStored <> '') and (AStored <> ARoster.PublicKey) then
    raise EInvalidOpException.Create('此账号已有不同的可信公钥');
  AExisting := FLocal.SignedRoster(ARoster.AccountId);
  if AExisting = ARoster.SignedText then
    Exit;
  if AExisting <> '' then
  begin
    ACurrent := TAccountProof.ReadRoster(AExisting, AStored);
    if (ACurrent.Generation <> ARoster.Generation) or (ACurrent.Revision >= ARoster.Revision) then
      raise EInvalidOpException.Create('名单版本冲突');
  end;
  FLocal.WriteAccount(ARoster.AccountId, ARoster.Name, ARoster.PublicKey);
  FLocal.WriteRoster(ARoster.AccountId, ARoster.Generation, ARoster.Revision, ARoster.SignedText, UnixToDateTime(ARoster.ExpiresAt));
  FLocal.ClearDevices(ARoster.AccountId);
  for ADevice in ARoster.Devices do
  begin
    if FLocal.PeerCount(ADevice.PeerId) = 0 then
      FLocal.InsertPeer(ADevice.PeerId, ADevice.Name);
    AExisting := FLocal.SignedCertificate(ARoster.AccountId, ADevice.CertificateId);
    if AExisting = '' then
      FLocal.InsertCertificate(ARoster.AccountId, ADevice.PeerId, ADevice.CertificateId, ADevice.Certificate, UnixToDateTime(ADevice.JoinedAt), UnixToDateTime(ADevice.ExpiresAt))
    else if AExisting <> ADevice.Certificate then
      raise EInvalidOpException.Create('设备证书编号冲突');
    FLocal.InsertDevice(ADevice.PeerId, ARoster.AccountId, ADevice.CertificateId, UnixToDateTime(ADevice.JoinedAt), ADevice.Role);
  end;
end;

{作用：核对本机设备。使用位置：启动和账号导入。
 实现方法：账号必须授权当前 Peer 和设备公钥。写入时间：2026-12-26 23:31。}
procedure TNetelAccounts.CheckLocalDevice(const ARoster: TAccountRoster);
var
  AIndex: Integer;
begin
  AIndex := ARoster.FindDevice(GUIDToString(FPeer.Id));
  if (AIndex < 0) or (ARoster.Devices[AIndex].PublicKey <> FPeer.KeyText) then
    raise ELocalAccountProofError.Create('账号名单与本机设备身份不匹配');
end;

{作用：恢复本机账号或建立单设备账号。使用位置：VCL 通讯启动。
 实现方法：以归属从表定位账号，首次创建时原子保存账号及保护后的签名密钥。
 写入时间：2026-12-26 23:31。}
procedure TNetelAccounts.LoadOrCreate;
var
  AAccount: string;
  AId: TGUID;
  ASigner: TPeerIdentity;
  ARoster: TAccountRoster;
begin
  AAccount := FLocal.DeviceAccount(GUIDToString(FPeer.Id));
  if AAccount <> '' then
  begin
    try
      FRoster := TAccountProof.ReadRoster(FLocal.SignedRoster(AAccount),
        FLocal.AccountPublicKey(AAccount));
    except
      on EConvertError do
        raise ELocalAccountProofError.Create('本机账号名单或证书验签失败');
    end;
    if FRoster.AccountId <> AAccount then
      raise ELocalAccountProofError.Create('本机账号与登记的归属不符');
    CheckLocalDevice(FRoster);
    Exit;
  end;
  if FLocal.LocalKeyCount <> 0 then
    raise ELocalAccountProofError.Create('已有账号但本机归属缺失，请核对身份记录');
  ARoster := Default(TAccountRoster);
  CreateGUID(AId);
  ARoster.AccountId := GUIDToString(AId);
  CreateGUID(AId);
  ARoster.Generation := GUIDToString(AId);
  ARoster.Name := FPeer.Name;
  ASigner := TPeerIdentity.Create;
  try
    ASigner.Generate;
    ARoster.PublicKey := TAccountProof.KeyText(ASigner);
    TAccountProof.Issue(ARoster, ASigner, FPeer, ACCOUNT_DEVICE_MANAGER);
    FLocal.Transact(
      procedure
      begin
        SaveRoster(ARoster);
        FLocal.InsertAccountKey(ARoster.AccountId, TNetEncoding.Base64.EncodeBytesToString(ASigner.Protect(StringToGUID(ARoster.AccountId))));
        FLocal.WriteHomeAccount(GUIDToString(FPeer.Id), ARoster.AccountId);
      end);
    FRoster := ARoster;

  finally
    ASigner.Free;
  end;
end;

{作用：读取账号界面快照。使用位置：VCL 设备管理页。
 实现方法：复制可变数组，保留业务所有权。写入时间：2026-12-26 23:31。}
function TNetelAccounts.Snapshot: TAccountRoster;
begin
  Result := FRoster;
  Result.Devices := Copy(FRoster.Devices);
end;

{作用：核对本机设备角色。使用位置：账号名称的编辑和导入。
 实现方法：从已验签名单按本机 PeerID 读取角色。写入时间：2026-12-27 00:27。}
function TNetelAccounts.IsManager: Boolean;
var
  AIndex: Integer;
begin
  AIndex := FRoster.FindDevice(GUIDToString(FPeer.Id));
  Result := (AIndex >= 0) and (FRoster.Devices[AIndex].Role = ACCOUNT_DEVICE_MANAGER);
end;

{作用：检查本账号是否仍有已签发的配对。使用位置：签发和账号改名。
 实现方法：把空 BLOB 和空值都按未收到设备确认处理。写入时间：2026-12-27 00:27。}
function TNetelAccounts.HasPendingApproval: Boolean;
begin
  Result := FLocal.PendingPairCount(FRoster.AccountId, PAIR_INCOMING, FRoster.Revision) <> 0;
end;

{作用：提交当前名单版本。使用位置：账号名改动和导入。
 实现方法：成功提交账号和签名名单后才替换运行时快照。写入时间：2026-12-27 00:27。}
procedure TNetelAccounts.CommitAccountName(const ARoster: TAccountRoster);
begin
  FLocal.Transact(
    procedure
    begin
      if FLocal.AdvanceRoster(ARoster.Revision, ARoster.SignedText, ARoster.AccountId, FRoster.Revision) <> 1 then
        raise EInvalidOpException.Create('账号名单版本已变更，请重新打开账号页');
      if FLocal.UpdateAccountName(ARoster.Name, ARoster.AccountId) <> 1 then
        raise EInvalidOpException.Create('找不到本机账号');
    end);

  FRoster := ARoster;
  Inc(FChatVersion);
end;

{作用：独立修改账号显示名。使用位置：管理设备的账号页。
 实现方法：保留原设备数据并签署下一个名单版本。写入时间：2026-12-27 00:27。}
procedure TNetelAccounts.RenameAccount(const AName: string);
var
  ARoster: TAccountRoster;
  ASigner: TPeerIdentity;
  AChar: Char;
begin
  if not IsManager then
    raise EInvalidOpException.Create('请在账号的管理设备上修改账号名');
  ARoster := Snapshot;
  ARoster.Name := Trim(AName);
  if (ARoster.Name = '') or (TEncoding.UTF8.GetByteCount(ARoster.Name) > 120) then
    raise EArgumentException.Create('账号名不能为空，最多为 120 个 UTF-8 字节');
  for AChar in ARoster.Name do
    if Ord(AChar) < 32 then
      raise EArgumentException.Create('账号名不能包含控制字符');
  if ARoster.Name = FRoster.Name then
    Exit;
  if HasPendingApproval then
    raise EInvalidOpException.Create('请先导入待处理配对的设备确认，再修改账号名');
  if ARoster.Revision = High(Int64) then
    raise EInvalidOpException.Create('账号名单版本已达到上限');
  ASigner := LoadSigner;
  try
    Inc(ARoster.Revision);
    ARoster.SignedText := TAccountProof.SignRoster(ARoster, ASigner);
    CommitAccountName(ARoster);
    FNextRoster := 0;
  finally
    ASigner.Free;
  end;
end;

{作用：撤销一台普通设备。使用位置：管理端设备管理。
 实现方法：保留其余原证书，用同一账号签名下一版。写入时间：2026-12-27 01:00。}
procedure TNetelAccounts.RevokeDevice(const APeer: string);
var
  ARoster, APending: TAccountRoster;
  ASigner: TPeerIdentity;
  AIndex, AWaitingIndex: Integer;
  ARow, AOp: TOperation;
  APair: TPairing;
  AObject: TJSONObject;
  ARemoved, AWaiting: TAccountDevice;
begin
  if not IsManager then
    raise EInvalidOpException.Create('仅主控可撤销设备');
  ARoster := Snapshot;
  AIndex := ARoster.FindDevice(APeer);
  if (AIndex >= 0) and (ARoster.Devices[AIndex].Role <> ACCOUNT_DEVICE_MEMBER) then
    raise EInvalidOpException.Create('不能撤销管理设备');
  AOp := Default(TOperation);
  for ARow in Operations do
    if (ARow.Phase = 'invite') or (ARow.Phase = 'approve') then
      AOp := ARow;
  if (AIndex < 0) and (AOp.Peer <> APeer) then
    raise EInvalidOpException.Create('设备已不在当前名单');
  if AOp.Id <> '' then
    APair := ReadPairing(AOp.Id)
  else
    APair := Default(TPairing);
  if HasPendingApproval and (APair.Approval = '') then
    raise EInvalidOpException.Create('请先完成已签发的手动配对');
  if APair.Approval <> '' then
  begin
    AObject := TAccountProof.Verify(APair.Approval, FPeer.KeyText, ACCOUNT_APPROVAL);
    try
      APending := TAccountProof.ReadRoster(TAccountProof.Text(AObject, 'roster'), FRoster.PublicKey);
      AWaitingIndex := APending.FindDevice(AOp.Peer);
      if (AWaitingIndex < 0) or (APending.Revision <= ARoster.Revision) or
        (APending.AccountId <> ARoster.AccountId) then
        raise EInvalidOpException.Create('待确认设备与当前名单不一致');
      AWaiting := APending.Devices[AWaitingIndex];
      ARoster.Revision := APending.Revision;
    finally
      AObject.Free;
    end;
  end;
  if AIndex >= 0 then
  begin
    ARemoved := ARoster.Devices[AIndex];
    Delete(ARoster.Devices, AIndex, 1);
  end;
  ASigner := LoadSigner;
  try
    FLocal.Transact(
      procedure
      begin
        if AOp.Id <> '' then
        begin
          AOp.Phase := 'cancel';
          SaveOperation(AOp);
        end;
        if (AIndex >= 0) or (APair.Approval <> '') then
        begin
          if ARoster.Revision = High(Int64) then
            raise EInvalidOpException.Create('名单版本已达到上限');
          Inc(ARoster.Revision);
          ARoster.SignedText := TAccountProof.SignRoster(ARoster, ASigner);
          SaveRoster(ARoster);
          if AIndex >= 0 then
            QueueRevoke(ARoster, ARemoved, ASigner);
          if APair.Approval <> '' then
            QueueRevoke(ARoster, AWaiting, ASigner);
        end;
      end);

  finally
    ASigner.Free;
  end;
  FRoster := ARoster;
  FOutgoing := '';
  if AIndex >= 0 then
    FStatus := '已撤销 · 待对方同步'
  else
    FStatus := '已撤回邀请';
  Inc(FChatVersion);
  ConnectionReady;
end;

{作用：接收管理设备签署的账号名称。使用位置：账号页导入文件。
 实现方法：验证账号签名和版本，并限制此入口只能改名称。写入时间：2026-12-27 00:27。}
procedure TNetelAccounts.ImportAccountName(const AData: string);
var
  ARoster: TAccountRoster;
  ADevice, ACurrent: TAccountDevice;
  AIndex: Integer;
begin
  if AData = FRoster.SignedText then
    Exit;
  if IsManager then
    raise EInvalidOpException.Create('请在管理设备上直接修改账号名');
  ARoster := TAccountProof.ReadRoster(AData, FRoster.PublicKey);
  if (ARoster.AccountId <> FRoster.AccountId) or (ARoster.Generation <> FRoster.Generation) or
    (ARoster.Revision <= FRoster.Revision) or (ARoster.ExpiresAt <> FRoster.ExpiresAt) or
    (Length(ARoster.Devices) <> Length(FRoster.Devices)) then
    raise EInvalidOpException.Create('文件与当前账号、设备名单或版本不匹配');
  for ADevice in ARoster.Devices do
  begin
    AIndex := FRoster.FindDevice(ADevice.PeerId);
    if AIndex < 0 then
      raise EInvalidOpException.Create('账号名称文件不能修改设备名单');
    ACurrent := FRoster.Devices[AIndex];
    if (ADevice.Certificate <> ACurrent.Certificate) or (ADevice.Name <> ACurrent.Name) or
      (ADevice.Role <> ACurrent.Role) then
      raise EInvalidOpException.Create('账号名称文件不能修改设备资料或授权');
  end;
  CommitAccountName(ARoster);
end;

{作用：读取配对事务。使用位置：重试和验证配对文件。
 实现方法：按事务号读取申请、授权及已提交确认。写入时间：2026-12-26 23:31。}
function TNetelAccounts.ReadPairing(const AId: string): TPairing;
begin
  Result := Default(TPairing);
  var ARows := FLocal.Pairing(AId);
  if Length(ARows) = 0 then
    Exit;
  var AStoredRow := ARows[0];
  Result.Id := AId;
  Result.AccountId := AStoredRow.Account;
  Result.PeerId := AStoredRow.Peer;
  Result.Direction := AStoredRow.Direction;
  Result.ExpiresAt := AStoredRow.Expires;
  Result.Revision := AStoredRow.Revision;
  Result.Request := AStoredRow.Request;
  Result.Approval := AStoredRow.Approval;
  Result.Receipt := AStoredRow.Receipt;
end;

{作用：保存可恢复配对结果。使用位置：签发、接收和确认事务。
 实现方法：按事务身份写入原始签名材料。写入时间：2026-12-26 23:31。}
procedure TNetelAccounts.SavePairing(const APair: TPairing);
begin
  FLocal.WritePairing(APair.Id, APair.AccountId, APair.PeerId, APair.Direction, APair.ExpiresAt, APair.Revision, APair.Request, APair.Approval, APair.Receipt);
end;

{作用：生成定向加入申请。使用位置：目标电脑的设备管理页。
 实现方法：旧单设备账号签署转出，本机设备另签申请。写入时间：2026-12-26 23:31。}
function TNetelAccounts.CreateRequest(const AManagerPeer, ATargetAccount,
  AInvitationId: string): string;
var
  AManager, ATarget, AManagerKey, ARelease: string;
  AObject: TJSONObject;
  ASigner: TPeerIdentity;
  AId: TGUID;
  APair: TPairing;
begin
  AManager := GUIDToString(StringToGUID(Trim(AManagerPeer)));
  ATarget := GUIDToString(StringToGUID(Trim(ATargetAccount)));
  AManagerKey := TrustedKey(AManager);
  if not IsManager or (FRoster.AccountId <> FHomeId) or HasPendingApproval or
    (Length(FRoster.Devices) <> 1) or (AManager = GUIDToString(FPeer.Id)) or
    (ATarget = FRoster.AccountId) or (AManagerKey = '') or (ATarget = GUIDToString(TGUID.Empty)) then
    raise EInvalidOpException.Create('请选择已确认公钥的管理 Peer 和其他账号；本机须是单设备账号');
  APair := Default(TPairing);
  if AInvitationId <> '' then
  begin
    APair := ReadPairing(AInvitationId);
    if APair.Id <> '' then
    begin
      if (APair.AccountId <> FRoster.AccountId) or (APair.PeerId <> AManager) or
        (APair.Direction <> PAIR_OUTGOING) or (APair.ExpiresAt <= TAccountProof.UtcNow) then
        raise EInvalidOpException.Create('桌面邀请已使用或已过期');
      AObject := TAccountProof.Verify(APair.Request, FPeer.KeyText, ACCOUNT_REQUEST);
      try
        ARelease := TAccountProof.Text(AObject, 'release');
      finally
        AObject.Free;
      end;
      AObject := TAccountProof.Verify(ARelease, FRoster.PublicKey, ACCOUNT_RELEASE);
      try
        if TAccountProof.Id(AObject, 'target') <> ATarget then
          raise EInvalidOpException.Create('邀请编号与原账号不匹配');
      finally
        AObject.Free;
      end;
      Exit(APair.Request);
    end;
    APair.Id := AInvitationId;
  end
  else
  begin
    CreateGUID(AId);
    APair.Id := GUIDToString(AId);
  end;
  APair.AccountId := FRoster.AccountId;
  APair.PeerId := AManager;
  APair.Direction := PAIR_OUTGOING;
  APair.ExpiresAt := TAccountProof.UtcNow + PAIR_LIFETIME_SECONDS;
  ASigner := LoadSigner;
  try
    AObject := TJSONObject.Create;
    try
      AObject.AddPair('kind', ACCOUNT_RELEASE);
      AObject.AddPair('pair', APair.Id);
      AObject.AddPair('source', FRoster.AccountId);
      AObject.AddPair('target', ATarget);
      AObject.AddPair('manager', AManager);
      AObject.AddPair('managerKey', AManagerKey);
      AObject.AddPair('peer', GUIDToString(FPeer.Id));
      AObject.AddPair('peerKey', FPeer.KeyText);
      AObject.AddPair('expires', IntToStr(APair.ExpiresAt));
      ARelease := TAccountProof.Sign(AObject, ASigner);
    finally
      AObject.Free;
    end;
  finally
    ASigner.Free;
  end;
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACCOUNT_REQUEST);
    AObject.AddPair('peer', GUIDToString(FPeer.Id));
    AObject.AddPair('release', ARelease);
    AObject.AddPair('sourceRoster', FRoster.SignedText);
    AObject.AddPair('sourceKey', FRoster.PublicKey);
    APair.Request := TAccountProof.Sign(AObject, FDeviceKey);
    SavePairing(APair);
    Result := APair.Request;
  finally
    AObject.Free;
  end;
end;

{作用：读取定向加入申请。使用位置：主端预览和批准。
 实现方法：设备签名按既有 Peer 公钥核验，再验证原单设备账号转出。
 写入时间：2026-12-26 23:31。}
function TNetelAccounts.ReadRequest(const AData: string; out APeer: TPeerPublicIdentity): TJSONObject;
var
  AUntrusted, ARequest: TJSONObject;
  AText, AKey, AKnown: string;
  ASource: TAccountRoster;
begin
  AUntrusted := TAccountProof.ReadEnvelope(AData);
  try
    AText := TAccountProof.Id(AUntrusted, 'peer');
  finally
    AUntrusted.Free;
  end;
  AKey := TrustedKey(AText);
  if AKey = '' then
    raise EInvalidOpException.Create('请先确认申请设备的 Peer 公钥：' + AText);
  ARequest := TAccountProof.Verify(AData, AKey, ACCOUNT_REQUEST);
  try
    ASource := TAccountProof.ReadRoster(TAccountProof.Text(ARequest, 'sourceRoster'),
      TAccountProof.Text(ARequest, 'sourceKey'));
    Result := TAccountProof.Verify(TAccountProof.Text(ARequest, 'release'), ASource.PublicKey, ACCOUNT_RELEASE);
    try
      if (Length(ASource.Devices) <> 1) or (ASource.Devices[0].PeerId <> AText) or
        (ASource.Devices[0].PublicKey <> AKey) or (TAccountProof.Id(Result, 'source') <> ASource.AccountId) or
        (ASource.AccountId = FRoster.AccountId) or (TAccountProof.Id(Result, 'target') <> FRoster.AccountId) or
        (TAccountProof.Id(Result, 'peer') <> AText) or (TAccountProof.Text(Result, 'peerKey') <> AKey) or
        (TAccountProof.Id(Result, 'manager') <> GUIDToString(FPeer.Id)) or
        (TAccountProof.Text(Result, 'managerKey') <> FPeer.KeyText) then
        raise EInvalidOpException.Create('加入申请的设备、账号或管理设备不匹配');
      AKnown := FLocal.DeviceAccount(AText);
      if (AKnown <> '') and (AKnown <> FRoster.AccountId) and
        ((AKnown <> ASource.AccountId) or (ReadRoster(AKnown).PublicKey <> ASource.PublicKey)) then
        raise EInvalidOpException.Create('申请与原设备归属不匹配');
      APeer.Id := StringToGUID(AText);
      APeer.Key := DecodePeerPublicKey(AKey);
      APeer.Name := ASource.Devices[0].Name;
    except
      Result.Free;
      raise;
    end;
  finally
    ARequest.Free;
  end;
end;

{作用：预览申请身份。使用位置：主端批准提示。
 实现方法：走与签发相同的申请验证。写入时间：2026-12-26 23:31。}
function TNetelAccounts.InspectRequest(const AData: string): TPeerPublicIdentity;
begin
  ReadRequest(AData, Result).Free;
end;

{作用：批准并生成待确认的设备授权。使用位置：主端确认后。
 实现方法：核对在线认证，保存待确认名单，不提前更换已生效名单。
 写入时间：2026-12-26 23:31。}
function TNetelAccounts.Approve(const AData, ALivePeerKey: string): string;
var
  ARelease, AObject: TJSONObject;
  APeer: TPeerPublicIdentity;
  APair: TPairing;
  ARoster: TAccountRoster;
  ASigner: TPeerIdentity;
  AMax: Int64;
begin
  ARelease := ReadRequest(AData, APeer);
  try
    APair := ReadPairing(TAccountProof.Id(ARelease, 'pair'));
    if (ALivePeerKey = '') or (ALivePeerKey <> APeer.KeyText) then
      raise EInvalidOpException.Create('申请设备须已通过当前 Peer 加密认证');
    if APair.Id <> '' then
    begin
      if (APair.Direction <> PAIR_INCOMING) or (APair.Request <> AData) then
        raise EInvalidOpException.Create('配对编号冲突');
      Exit(APair.Approval);
    end;
    APair.ExpiresAt := TAccountProof.Number(ARelease, 'expires');
    if (APair.ExpiresAt <= TAccountProof.UtcNow) or
      (APair.ExpiresAt > TAccountProof.UtcNow + PAIR_LIFETIME_SECONDS + 60) then
      raise EInvalidOpException.Create('加入申请已到期或时钟不一致');
    if HasPendingApproval then
      raise EInvalidOpException.Create('请先导入上一次签发的设备确认，可用原申请重新导出授权');
    APair.Id := TAccountProof.Id(ARelease, 'pair');
    APair.AccountId := FRoster.AccountId;
    APair.PeerId := GUIDToString(APeer.Id);
    APair.Direction := PAIR_INCOMING;
    APair.Request := AData;
  finally
    ARelease.Free;
  end;
  ARoster := Snapshot;
  if FLocal.TryPairRevision(ARoster.AccountId, AMax) and (AMax > ARoster.Revision) then
    ARoster.Revision := AMax;
  ASigner := LoadSigner;
  try
    TAccountProof.Issue(ARoster, ASigner, APeer, ACCOUNT_DEVICE_MEMBER);
  finally
    ASigner.Free;
  end;
  APair.Revision := ARoster.Revision;
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACCOUNT_APPROVAL);
    AObject.AddPair('pair', APair.Id);
    AObject.AddPair('peer', APair.PeerId);
    AObject.AddPair('manager', GUIDToString(FPeer.Id));
    AObject.AddPair('publicKey', ARoster.PublicKey);
    AObject.AddPair('roster', ARoster.SignedText);
    APair.Approval := TAccountProof.Sign(AObject, FDeviceKey);
    SavePairing(APair);
    Result := APair.Approval;
  finally
    AObject.Free;
  end;
end;

{作用：接收已签授权。使用位置：目标电脑导入授权文件。
 实现方法：匹配既有申请与管理 Peer 签名，事务切换归属和生成确认。
 写入时间：2026-12-26 23:31。}
function TNetelAccounts.Join(const AData: string): string;
var
  AManagerKey: string;
  AObject, ARequest, ARelease, AReceipt: TJSONObject;
  APair: TPairing;
  ARoster: TAccountRoster;
  AManagerIndex: Integer;
begin
  AObject := TAccountProof.ReadEnvelope(AData);
  try
    APair := ReadPairing(TAccountProof.Id(AObject, 'pair'));
  finally
    AObject.Free;
  end;
  if (APair.Id = '') or (APair.Direction <> PAIR_OUTGOING) then
    raise EInvalidOpException.Create('没有找到对应的本机加入申请');
  if (APair.Approval = AData) and (APair.Receipt <> '') then
  begin
    AReceipt := TAccountProof.Verify(APair.Receipt, FPeer.KeyText, ACCOUNT_RECEIPT);
    try
      if TAccountProof.Id(AReceipt, 'account') = FRoster.AccountId then
        Exit(APair.Receipt);
    finally
      AReceipt.Free;
    end;
  end;
  AManagerKey := TrustedKey(APair.PeerId);
  if (APair.Receipt <> '') or (APair.AccountId <> FRoster.AccountId) or
    (APair.ExpiresAt <= TAccountProof.UtcNow) or (AManagerKey = '') then
    raise EInvalidOpException.Create('本机加入申请已失效或管理设备公钥未知');
  AObject := TAccountProof.Verify(AData, AManagerKey, ACCOUNT_APPROVAL);
  try
    if (Length(FRoster.Devices) <> 1) or (TAccountProof.Id(AObject, 'manager') <> APair.PeerId) or
      (TAccountProof.Id(AObject, 'peer') <> GUIDToString(FPeer.Id)) then
      raise EInvalidOpException.Create('授权与本机配对资料不符');
    ARoster := TAccountProof.ReadRoster(TAccountProof.Text(AObject, 'roster'),
      TAccountProof.Text(AObject, 'publicKey'));
    ARequest := TAccountProof.Verify(APair.Request, FPeer.KeyText, ACCOUNT_REQUEST);
    try
      ARelease := TAccountProof.Verify(TAccountProof.Text(ARequest, 'release'), FRoster.PublicKey, ACCOUNT_RELEASE);
      try
        if (ARoster.AccountId <> TAccountProof.Id(ARelease, 'target')) or
          (AManagerKey <> TAccountProof.Text(ARelease, 'managerKey')) or
          (ARoster.ExpiresAt <= TAccountProof.UtcNow) then
          raise EInvalidOpException.Create('授权账号或管理设备与原申请不符');
      finally
        ARelease.Free;
      end;
    finally
      ARequest.Free;
    end;
    CheckLocalDevice(ARoster);
    AManagerIndex := ARoster.FindDevice(APair.PeerId);
    if (AManagerIndex < 0) or (ARoster.Devices[AManagerIndex].Role <> ACCOUNT_DEVICE_MANAGER) or
      (ARoster.Devices[AManagerIndex].PublicKey <> AManagerKey) or
      (ARoster.Devices[AManagerIndex].ExpiresAt <= TAccountProof.UtcNow) then
      raise EInvalidOpException.Create('签发设备与名单的管理设备不匹配或已到期');
    AReceipt := TJSONObject.Create;
    try
      AReceipt.AddPair('kind', ACCOUNT_RECEIPT);
      AReceipt.AddPair('pair', APair.Id);
      AReceipt.AddPair('account', ARoster.AccountId);
      AReceipt.AddPair('revision', IntToStr(ARoster.Revision));
      AReceipt.AddPair('approvalDigest', THashSHA2.GetHashString(AData));
      APair.Receipt := TAccountProof.Sign(AReceipt, FDeviceKey);
    finally
      AReceipt.Free;
    end;
  finally
    AObject.Free;
  end;
  APair.Approval := AData;
  FLocal.Transact(
    procedure
    begin
      FLocal.DetachDevice(GUIDToString(FPeer.Id), FRoster.AccountId);
      SaveRoster(ARoster);
      if FLocal.DeviceAccount(GUIDToString(FPeer.Id)) <> ARoster.AccountId then
        raise EInvalidOpException.Create('未能建立本机账号归属');
      SavePairing(APair);
    end);
  FRoster := ARoster;

  Result := APair.Receipt;
  Inc(FChatVersion);
  ConnectionReady;
end;

{作用：确认加入完成并生效名单。使用位置：管理设备导入确认文件。
 实现方法：核对设备签名与持久化待确认事务，提交原签名名单。写入时间：2026-12-26 23:31。}
procedure TNetelAccounts.Confirm(const AData: string);
var
  AId: string;
  APair: TPairing;
  AObject, AApproval, ARelease: TJSONObject;
  AApplicant: TPeerPublicIdentity;
  ASourceId: string;
  ARoster: TAccountRoster;
  AIndex: Integer;
begin
  AObject := TAccountProof.ReadEnvelope(AData);
  try
    AId := TAccountProof.Id(AObject, 'pair');
  finally
    AObject.Free;
  end;
  APair := ReadPairing(AId);
  if (APair.Id = '') or (APair.AccountId <> FRoster.AccountId) or (APair.Direction <> PAIR_INCOMING) then
    raise EInvalidOpException.Create('当前账号没有这笔配对事务');
  AObject := TAccountProof.Verify(AData, TrustedKey(APair.PeerId), ACCOUNT_RECEIPT);
  try
    if (TAccountProof.Id(AObject, 'pair') <> APair.Id) or
      (TAccountProof.Id(AObject, 'account') <> FRoster.AccountId) or
      (TAccountProof.Number(AObject, 'revision') <> APair.Revision) or
      (TAccountProof.Text(AObject, 'approvalDigest') <> THashSHA2.GetHashString(APair.Approval)) then
      raise EInvalidOpException.Create('设备确认与待签发事务不匹配');
  finally
    AObject.Free;
  end;
  if APair.Receipt <> '' then
    Exit;
  AApproval := TAccountProof.Verify(APair.Approval, FPeer.KeyText, ACCOUNT_APPROVAL);
  try
    ARoster := TAccountProof.ReadRoster(TAccountProof.Text(AApproval, 'roster'), FRoster.PublicKey);
  finally
    AApproval.Free;
  end;
  AIndex := ARoster.FindDevice(APair.PeerId);
  if (AIndex < 0) or (ARoster.Devices[AIndex].PublicKey <> TrustedKey(APair.PeerId)) then
    raise EInvalidOpException.Create('确认设备的公钥与证书不匹配');
  ARelease := ReadRequest(APair.Request, AApplicant);
  try
    ASourceId := TAccountProof.Id(ARelease, 'source');
    if (GUIDToString(AApplicant.Id) <> APair.PeerId) or (TAccountProof.Id(ARelease, 'pair') <> AId) then
      raise EInvalidOpException.Create('配对目标与签名转出许可不符');
  finally
    ARelease.Free;
  end;
  APair.Receipt := AData;
  FLocal.Transact(
    procedure
    begin
      // 主控可能已导入申请设备的独立账号，只释放已验证的那条原归属。
      FLocal.DetachDevice(APair.PeerId, ASourceId);
      SaveRoster(ARoster);
      SavePairing(APair);
    end);
  FRoster := ARoster;

  Inc(FChatVersion);
  ConnectionReady;
end;

{$REGION '设备介绍、账号名单与私聊'}

const
  INTRO_KIND = 'netel.peer.introduction.1';
  INTRO_NOTICE = '{"jsonrpc":"2.0","method":"AccountIntroduce","params":';
  INTRO_SHOW = '{"jsonrpc":"2.0","method":"PeerIntroduction","params":{"proof":';
  INTRO_ACK = '{"jsonrpc":"2.0","method":"PeerIntroductionAck","params":{"proof":';
  ACCOUNT_READ = '{"jsonrpc":"2.0","method":"AccountRead","params":';
  ACCOUNT_READ_ACK = '{"jsonrpc":"2.0","method":"AccountReadAck","params":';
  ACCOUNT_TEXT_KIND = 'netel.account.text.1';
  ACCOUNT_TEXT_PUSH = '{"jsonrpc":"2.0","method":"AccountMessage","params":';
  ACCOUNT_TEXT_ACK = '{"jsonrpc":"2.0","method":"AccountReceipt","params":';
  ACCOUNT_ROSTER_NOTICE = '{"jsonrpc":"2.0","method":"AccountRoster","params":';
  ACCOUNT_TEXT_BYTES = 2048;
  ACCOUNT_TEXT_RETRY_MS = 3000;
  ACCOUNT_CHAT_PREFIX = 'account:';

{作用：主控介绍新设备和已确认好友。使用位置：向同账号设备同步好友后。
 实现方法：签名绑定双方设备、账号及版本，地址仅作为加密通道内的候选。写入时间：2026-12-28 22:47。}
function TNetelAccounts.IssueIntroduction(const ADevice, AContact: string; const ARoster: TAccountRoster;
      AReverse: Boolean): string;
var
  AObject: TJSONObject;
  AKey, ADeviceKey, AIP, APort, AData, AHint: string;
  APortNumber: Integer;
  ACached: TPair<string, string>;
  AExpires: Int64;
begin
  Result := '';
  AKey := DeviceKey(ARoster, AContact);
  ADeviceKey := DeviceKey(FRoster, ADevice);
  if not IsManager or (AKey = '') or (ADeviceKey = '') or (TrustedKey(AContact) <> AKey) or
    (TrustedKey(ADevice) <> ADeviceKey) or not Linked(ARoster.AccountId) then
    Exit;
  AHint := AContact;
  if AReverse then
    AHint := ADevice;
  AIP := FLocal.PeerAddress(AHint);
  APort := '';
  if FLocal.TryPeerPort(AHint, APortNumber) then
    APort := IntToStr(APortNumber);
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', INTRO_KIND);
    AObject.AddPair('manager', GUIDToString(FPeer.Id));
    AObject.AddPair('account', FRoster.AccountId);
    AObject.AddPair('generation', FRoster.Generation);
    AObject.AddPair('revision', IntToStr(FRoster.Revision));
    AObject.AddPair('device', ADevice);
    AObject.AddPair('deviceKey', ADeviceKey);
    AObject.AddPair('contact', AContact);
    AObject.AddPair('contactKey', AKey);
    AObject.AddPair('target', ARoster.AccountId);
    AObject.AddPair('link', LinkId(ARoster.AccountId));
    AExpires := FRoster.Devices[FRoster.FindDevice(ADevice)].ExpiresAt;
    if AExpires > FRoster.ExpiresAt then
      AExpires := FRoster.ExpiresAt;
    if AExpires > ARoster.Devices[ARoster.FindDevice(AContact)].ExpiresAt then
      AExpires := ARoster.Devices[ARoster.FindDevice(AContact)].ExpiresAt;
    AObject.AddPair('expires', IntToStr(AExpires));
    AData := AObject.ToJSON;
    if not FIssued.TryGetValue(ADevice + AContact, ACached) or (ACached.Key <> AData) then
    begin
      ACached := TPair<string, string>.Create(AData, TAccountProof.Sign(AObject, FDeviceKey));
      FIssued.AddOrSetValue(ADevice + AContact, ACached);
    end;
    Result := INTRO_NOTICE + '{"ticket":"' + ACached.Value +
      '","ip":"' + AIP + '","port":"' + APort + '"}}';
  finally
    AObject.Free;
  end;
end;

{作用：验证定向介绍。使用位置：接收主控通知、重启回读和好友首次接入。
 实现方法：只用已确认主控 Peer 公钥验签，检查本机、对端、批次、授权和撤销版本。写入时间：2026-12-28 22:47。}
function TNetelAccounts.CheckTicket(const ATicket, APeer: string; ALocalDevice: Boolean): string;
var
  AObject: TJSONObject;
  ARoster: TAccountRoster;
  AManager, AKey, ALocal, ADevice, AContact, ATarget, AStored: string;
  AIndex: Integer;
  ARevision: Int64;
begin
  Result := '';
  ALocal := GUIDToString(FPeer.Id);
  if FJoining or (APeer = ALocal) or (DeviceKey(FRoster, ALocal) <> FPeer.KeyText) then
    Exit;
  AObject := TAccountProof.ReadEnvelope(ATicket);
  try
    AManager := TAccountProof.Id(AObject, 'manager');
    ARoster := ReadRoster(TAccountProof.Id(AObject, 'account'));
  finally
    AObject.Free;
  end;
  AIndex := ARoster.FindDevice(AManager);
  AKey := TrustedKey(AManager);
  if (AIndex < 0) or (ARoster.Devices[AIndex].Role <> ACCOUNT_DEVICE_MANAGER) or
    (AKey = '') or (DeviceKey(ARoster, AManager) <> AKey) then
    Exit;
  AObject := TAccountProof.Verify(ATicket, AKey, INTRO_KIND);
  try
    ADevice := TAccountProof.Id(AObject, 'device');
    AContact := TAccountProof.Id(AObject, 'contact');
    ATarget := TAccountProof.Id(AObject, 'target');
    ARevision := TAccountProof.Number(AObject, 'revision');
    if (TAccountProof.Id(AObject, 'generation') <> ARoster.Generation) or
      (TAccountProof.Number(AObject, 'expires') <= TAccountProof.UtcNow) or
      (ADevice = AManager) or (ATarget = ARoster.AccountId) then
      Exit;
    if ALocalDevice then
    begin
      if not Linked(ATarget) or (AObject.GetValue<string>('link', '') <> LinkId(ATarget)) or
        (ADevice <> ALocal) or (AContact <> APeer) or (ARoster.AccountId <> FRoster.AccountId) or
        (ARevision > FRoster.Revision) or (TAccountProof.Text(AObject, 'deviceKey') <> FPeer.KeyText) then
        Exit;
      AKey := DeviceKey(ReadRoster(ATarget), APeer);
      if (AKey = '') or (TAccountProof.Text(AObject, 'contactKey') <> AKey) then
        Exit;
    end
    else
    begin
      if (AContact <> ALocal) or (ADevice <> APeer) or (ATarget <> FRoster.AccountId) or
        (TAccountProof.Text(AObject, 'contactKey') <> FPeer.KeyText) or
        not Linked(ARoster.AccountId) or (AObject.GetValue<string>('link', '') <> LinkId(ARoster.AccountId)) then
        Exit;
      AKey := TAccountProof.Text(AObject, 'deviceKey');
      if (ARevision <= ARoster.Revision) and (DeviceKey(ARoster, ADevice) <> AKey) then
        Exit;
      AStored := FLocal.DeviceAccount(APeer);
      if (AStored <> '') and (AStored <> ARoster.AccountId) then
        Exit;
    end;
    AStored := TrustedKey(APeer);
    if (AStored <> '') and (AStored <> AKey) then
    begin
      SetWarning(APeer, awDeviceMismatch, True);
      Exit;
    end;
    Result := AKey;
  finally
    AObject.Free;
  end;
end;

{作用：保存主控交付的介绍。使用位置：已认证的 AccountIntroduce 通知。
 实现方法：先核验来源再按设备对持久化，重启无需主控在线。写入时间：2026-12-28 22:47。}
function TNetelAccounts.ReceiveIntroduction(const AManager, AKey, AText: string): TPeerIntroduction;
var
  AObject, AParams, ABody: TJSONObject;
  ALocal, APrevious: string;
begin
  Result := Default(TPeerIntroduction);
  if (AKey = '') or (CertifiedPeerKey(AManager) <> AKey) or not AText.StartsWith(INTRO_NOTICE) then
    Exit;
  AObject := TJSONObject.ParseJSONValue(AText) as TJSONObject;
  try
    if not Assigned(AObject) then
      Exit;
    AParams := AObject.GetValue<TJSONObject>('params');
    if not Assigned(AParams) then
      Exit;
    Result.Ticket := TAccountProof.Text(AParams, 'ticket');
    ABody := TAccountProof.ReadEnvelope(Result.Ticket);
    try
      if TAccountProof.Id(ABody, 'manager') <> AManager then
        Exit;
      if PeerAccount(AManager) <> FRoster.AccountId then
      begin
        Result.Peer := TAccountProof.Id(ABody, 'device');
        Result.IP := AParams.GetValue<string>('ip', '');
        Result.Port := StrToIntDef(AParams.GetValue<string>('port', ''), 0);
        if (CertifiedPeerKey(Result.Peer) = TAccountProof.Text(ABody, 'deviceKey')) and
          (PeerAccount(Result.Peer) = PeerAccount(AManager)) then
          Result.Key := CheckTicket(Result.Ticket, Result.Peer, False);
        Exit;
      end;
      Result.Peer := TAccountProof.Id(ABody, 'contact');
    finally
      ABody.Free;
    end;
    Result.Key := CheckTicket(Result.Ticket, Result.Peer, True);
    if Result.Key = '' then
      Exit;
    ALocal := GUIDToString(FPeer.Id);
    APrevious := FLocal.PeerTicket(ALocal, Result.Peer);
    if APrevious <> Result.Ticket then
    begin
      FLocal.WritePeerTicket(ALocal, Result.Peer, Result.Ticket);
      FPresented.Remove(Result.Peer);
    end;
    Result.IP := AParams.GetValue<string>('ip', '');
    Result.Port := StrToIntDef(AParams.GetValue<string>('port', ''), 0);
  finally
    AObject.Free;
  end;
end;

{作用：签署连接上的设备证明。使用位置：介绍及应答。
 实现方法：把签名用途、两端 Stable 代次和定向资料绑定。写入时间：2026-12-28 22:48。}
function TNetelAccounts.SignIntroduction(const AKind, AData: string; ALocal, ARemote: UInt64): string;
var
  AObject: TJSONObject;
begin
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', AKind);
    AObject.AddPair('local', UIntToStr(ALocal));
    AObject.AddPair('remote', UIntToStr(ARemote));
    AObject.AddPair('data', AData);
    Result := TAccountProof.Sign(AObject, FDeviceKey);
  finally
    AObject.Free;
  end;
end;

{作用：为指定好友生成首次介绍。使用位置：已连通但未完成介绍的设备对。
 实现方法：按代次去重，重新核验持久化凭据和现有 Peer 绑定。写入时间：2026-12-28 22:48。}
function TNetelAccounts.Presentation(const APeer: string; ALocal, ARemote: UInt64): string;
var
  ATicket, AEpoch, ALast: string;
begin
  Result := '';
  AEpoch := UIntToStr(ALocal) + '/' + UIntToStr(ARemote);
  if FPresented.TryGetValue(APeer, ALast) and (ALast = AEpoch) then
    Exit;
  ATicket := FLocal.PeerTicket(GUIDToString(FPeer.Id), APeer);
  if (ATicket = '') or (TrustedKey(APeer) = '') or (CheckTicket(ATicket, APeer, True) = '') then
    Exit;
  Result := INTRO_SHOW + '"' + SignIntroduction('show', ATicket, ALocal, ARemote) + '"}}';
  FPresented.AddOrSetValue(APeer, '?' + AEpoch);
end;

{作用：校验介绍或对端确认。使用位置：受限的 Session 0 介绍入口。
 实现方法：只有签名和双端代次均正确才允许登记设备，重复应答不能重启认证。写入时间：2026-12-28 22:48。}
function TNetelAccounts.VerifyIntroduction(const APeer, AText: string; ALocal, ARemote: UInt64;
  out AKey, AReply: string): Boolean;
var
  AObject: TJSONObject;
  AWire, ATicket, AEpoch, ALast, AKind, AAccount: string;
  AShow: Boolean;
begin
  Result := False;
  AReply := '';
  AKey := '';
  AShow := AText.StartsWith(INTRO_SHOW);
  if not AShow and not AText.StartsWith(INTRO_ACK) then
    Exit;
  if GetTickCount64 >= FNextIntroduction then
  begin
    FNextIntroduction := GetTickCount64 + 1000;
    FPresentationCount := 0;
  end;
  if FPresentationCount >= 32 then
    Exit;
  Inc(FPresentationCount);
  AEpoch := UIntToStr(ALocal) + '/' + UIntToStr(ARemote);
  AObject := TJSONObject.ParseJSONValue(AText) as TJSONObject;
  try
    if not Assigned(AObject) then
      Exit;
    if not (AObject.GetValue('params') is TJSONObject) then
      Exit;
    AWire := TAccountProof.Text(TJSONObject(AObject.GetValue('params')), 'proof');
  finally
    AObject.Free;
  end;
  if AShow then
  begin
    AKind := 'show';
    AObject := TAccountProof.ReadEnvelope(AWire);
    try
      ATicket := TAccountProof.Text(AObject, 'data');
    finally
      AObject.Free;
    end;
    AKey := CheckTicket(ATicket, APeer, False);
    if AKey = '' then
      Exit;
    AObject := TAccountProof.ReadEnvelope(ATicket);
    try
      AAccount := TAccountProof.Id(AObject, 'account');
    finally
      AObject.Free;
    end;
  end
  else
  begin
    AKind := 'ack';
    if not FPresented.TryGetValue(APeer, ALast) or (ALast <> '?' + AEpoch) then
      Exit;
    AKey := TrustedKey(APeer);
    if AKey = '' then
      Exit;
  end;
  AObject := TAccountProof.Verify(AWire, AKey, AKind);
  try
    if (TAccountProof.Text(AObject, 'local') <> UIntToStr(ARemote)) or
      (TAccountProof.Text(AObject, 'remote') <> UIntToStr(ALocal)) then
      Exit;
    if AShow then
    begin
      if CertifiedPeerKey(APeer) = '' then
        FIntroduced.AddOrSetValue(APeer, AAccount);
      Result := TrustedKey(APeer) = '';
      AReply := INTRO_ACK + '"' + SignIntroduction('ack', BoolToStr(Result, True), ALocal, ARemote) + '"}}';
    end
    else
    begin
      FPresented.AddOrSetValue(APeer, AEpoch);
      Result := TAccountProof.Text(AObject, 'data') = 'True';
    end;
    ConnectionReady;
  finally
    AObject.Free;
  end;
end;

{作用：读取已信任名单。使用位置：账号聊天。
 实现方法：只使用本机库的账号公钥验签。写入时间：2026-12-27 00:53。}
function TNetelAccounts.ReadRoster(const AAccount: string): TAccountRoster;
var
  AKey, AData, APeer: string;
begin
  if AAccount = FRoster.AccountId then
    Exit(FRoster);
  Result := Default(TAccountRoster);
  AKey := FLocal.AccountPublicKey(AAccount);
  if AKey = '' then
    Exit;
  AData := FLocal.SignedRoster(AAccount);
  try
    Result := TAccountProof.ReadRoster(AData, AKey);
    if Result.AccountId <> AAccount then
      raise EConvertError.Create('名单与本地账号不符');
  except
    on EConvertError do
    begin
      Result := Default(TAccountRoster);
      for APeer in DeviceIds(AAccount) do
        SetWarning(APeer, awDeviceMismatch, True);
    end;
  end;
end;

{作用：解析当前设备公钥。使用位置：连接和投递。
 实现方法：核对名单和设备证书的期限。写入时间：2026-12-27 00:53。}
function TNetelAccounts.DeviceKey(const ARoster: TAccountRoster; const APeer: string): string;
var
  AIndex: Integer;
  ANow: Int64;
begin
  Result := '';
  ANow := TAccountProof.UtcNow;
  AIndex := ARoster.FindDevice(APeer);
  if (AIndex >= 0) and (ARoster.ExpiresAt > ANow) and
    (ARoster.Devices[AIndex].JoinedAt <= ANow) and (ARoster.Devices[AIndex].ExpiresAt > ANow) then
    Result := ARoster.Devices[AIndex].PublicKey;
end;

{作用：从本库查询该账号的投递候选。使用位置：账号消息分发。
 实现方法：按账号外键读取当前设备从表，后续再核验证书与在线连接。写入时间：2026-12-27 01:08。}
function TNetelAccounts.DeviceIds(const AAccount: string): TArray<string>;
begin
  Result := nil;
  Result := FLocal.DeviceIds(AAccount);
end;

{作用：读取证书声明的设备公钥。使用位置：账号归属检查和撤销通知。
 实现方法：通过本地归属从表定位账号并核认证书。写入时间：2026-12-27 00:53。}
function TNetelAccounts.CertifiedPeerKey(const APeer: string): string;
var
  AAccount: string;
begin
  AAccount := FLocal.DeviceAccount(APeer);
  if AAccount = '' then
    Exit('');
  Result := DeviceKey(ReadRoster(AAccount), APeer);
end;

{作用：编码公开账号及名单。使用位置：低频名单同步。
 实现方法：保留签名原文。写入时间：2026-12-27 01:00。}
function EncodeAccountRoster(const ARoster: TAccountRoster): string;
var
  AObject: TJSONObject;
begin
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('publicKey', ARoster.PublicKey);
    AObject.AddPair('roster', ARoster.SignedText);
    Result := AObject.ToJSON;
  finally
    AObject.Free;
  end;
end;

{作用：导出账号联系人资料。使用位置：账号页分享给已确认好友。
 实现方法：包装已签名的公开名单和账号公钥。写入时间：2026-12-27 00:53。}
function TNetelAccounts.PublicContact: string;
begin
  Result := EncodeAccountRoster(FRoster);
end;

{作用：写入签名名单更新。使用位置：撤销及名单同步。
 实现方法：事务内提交当前名单和从表，本机账号再刷新内存。写入时间：2026-12-27 01:00。}
procedure TNetelAccounts.CommitRoster(const ARoster: TAccountRoster);
begin
  FLocal.Transact(
    procedure
    begin
      SaveRoster(ARoster);
    end);

  if ARoster.AccountId = FRoster.AccountId then
    FRoster := ARoster;
  Inc(FChatVersion);
  ConnectionReady;
end;

{作用：安排一次账号通知投递。使用位置：加密连接就绪和名单提交。
 实现方法：唤醒下一轮账号任务。写入时间：2026-12-27 01:11。}
procedure TNetelAccounts.ConnectionReady;
begin
  FNextControl := 0;
  FNextFriends := 0;
  FNextRoster := 0;
  FNextDelivery := 0;
  FNextGroup := 0;
  FNextGroupState := 0;
end;

{作用：应用认证账号发来的名单。使用位置：名单同步。
 实现方法：检查来源关系和固定公钥，严格推进当前批次版本。写入时间：2026-12-27 01:00。}
procedure TNetelAccounts.AcceptRoster(const ADocument, ASource, APeer, AKey: string);
var
  AValue: TJSONValue;
  ARoster, ACurrent: TAccountRoster;
begin
  AValue := TJSONObject.ParseJSONValue(ADocument);
  try
    if not (AValue is TJSONObject) then
      raise EConvertError.Create('账号名单格式无效');
    ARoster := TAccountProof.ReadRoster(TAccountProof.Text(TJSONObject(AValue), 'roster'),
      TAccountProof.Text(TJSONObject(AValue), 'publicKey'));
  finally
    AValue.Free;
  end;
  if (ASource <> FRoster.AccountId) and (ASource <> ARoster.AccountId) and
    not GroupIntroduces(ASource, ARoster.AccountId, ARoster.PublicKey) then
    Exit;
  ACurrent := ReadRoster(ARoster.AccountId);
  if ACurrent.AccountId <> '' then
  begin
    if (ARoster.PublicKey <> ACurrent.PublicKey) or (ARoster.Generation <> ACurrent.Generation) then
      raise EConvertError.Create('账号公钥或名单批次冲突');
    if ARoster.Revision < ACurrent.Revision then
      Exit;
    if (ARoster.Revision = ACurrent.Revision) and (ARoster.SignedText <> ACurrent.SignedText) then
      raise EConvertError.Create('同版本账号名单内容冲突');
  end;
  if ARoster.ExpiresAt <= TAccountProof.UtcNow then
    raise EConvertError.Create('账号名单已过期');
  if ARoster.SignedText <> ACurrent.SignedText then
  begin
    if (ARoster.AccountId = FRoster.AccountId) and IsManager then
      Exit;
    if (ARoster.AccountId = FRoster.AccountId) and (ARoster.FindDevice(GUIDToString(FPeer.Id)) < 0) then
      RestoreHome(ARoster)
    else if (ARoster.AccountId <> FHomeId) or (FHomeId = FRoster.AccountId) then
      CommitRoster(ARoster);
  end;
  if (ARoster.AccountId = ASource) and (DeviceKey(ARoster, APeer) = AKey) then
    SetWarning(APeer, awInvalidProof, False);
end;

{作用：导入好友的账号名单。使用位置：用户确认已信任好友的 Peer。
 实现方法：用原设备公钥核对签名名单中的信任来源。写入时间：2026-12-27 00:53。}
procedure TNetelAccounts.ImportContact(const AData, AAnchor, AKey: string);
var
  AObject: TJSONValue;
  ARoster: TAccountRoster;
begin
  if (AKey = '') or (AAnchor = '') or (Length(AData) > ACCOUNT_MAX_FILE_BYTES) then
    raise EInvalidOpException.Create('需要已确认好友的 Peer 和公钥');
  AObject := TJSONObject.ParseJSONValue(AData);
  try
    if not (AObject is TJSONObject) then
      raise EConvertError.Create('无效的账号联系人文件');
    ARoster := TAccountProof.ReadRoster(TAccountProof.Text(TJSONObject(AObject), 'roster'),
      TAccountProof.Text(TJSONObject(AObject), 'publicKey'));
    if (ARoster.AccountId = FRoster.AccountId) or (DeviceKey(ARoster, AAnchor) <> AKey) then
      raise EInvalidOpException.Create('签名名单与已确认好友的 Peer 公钥不匹配');
  finally
    AObject.Free;
  end;
  CommitRoster(ARoster);
  FWarnings.Remove(AAnchor);
end;

{作用：读取账号选择列表。使用位置：账号聊天页。
 实现方法：使用账号主键，排除历史转出账号。写入时间：2026-12-27 00:53。}
function TNetelAccounts.Contacts(AIncludeInactive: Boolean): TArray<TAccountContact>;
var
  AContact: TAccountContact;
begin
  Result := nil;
  for var AStoredRow in FLocal.Contacts(FRoster.AccountId) do
  begin
    AContact.Id := AStoredRow.Id;
    AContact.Name := AStoredRow.Name;
    AContact.Revision := AStoredRow.Revision;
    AContact.Deleted := AStoredRow.Deleted;
    AContact.Blocked := AStoredRow.Blocked;
    AContact.Active := (AContact.Id = FRoster.AccountId) or
      ((AContact.Revision > 0) and not AContact.Deleted and AStoredRow.HasOther and
      not AStoredRow.OtherDeleted);
    AContact.Status := '已关联';
    if AContact.Id = FRoster.AccountId then
    begin
      AContact.Name := '发给自己';
      AContact.Status := '本人设备';
    end
    else if AContact.Blocked then
      AContact.Status := '已屏蔽'
    else if AContact.Deleted then
      AContact.Status := '已删除'
    else if AStoredRow.OtherDeleted then
      AContact.Status := '对方已停止联系'
    else if not AContact.Active then
      AContact.Status := '待确认';
    if AIncludeInactive or AContact.Active then
      Result := Result + [AContact];
  end;
end;

{作用：读取一个账号会话的近期文字。使用位置：刷新账号聊天。
 实现方法：按当前账号和对方账号过滤最近 100 条。写入时间：2026-12-27 00:53。}
function TNetelAccounts.ReadTexts(const AAccount: string): TArray<TAccountText>;
var
  AMessage: TAccountText;
begin
  Result := nil;
  for var AStoredRow in FLocal.RecentTexts(FRoster.AccountId, AAccount) do
  begin
    AMessage.Id := AStoredRow.Id;
    AMessage.Sender := AStoredRow.Sender;
    AMessage.Target := AStoredRow.Target;
    AMessage.Body := AStoredRow.Body;
    AMessage.SentAt := AStoredRow.SentAt;
    Result := Result + [AMessage];
  end;
end;

{作用：按原始消息身份提交。使用位置：消息发送及接收。
 实现方法：相同签名只保存一次，拒绝相同标识下的另一份内容。写入时间：2026-12-27 00:53。}
procedure TNetelAccounts.StoreText(const AMessage: TAccountText; const AAuthor, AWire: string);
var
  AStored: string;
begin
  AStored := FLocal.MessageWire(AMessage.Id);
  if AStored = AWire then
    Exit;
  if AStored <> '' then
    raise EInvalidOpException.Create('账号消息标识冲突');
  FLocal.Transact(
    procedure
    begin
      FLocal.InsertAccountMessage(AMessage.Id, AMessage.Sender, AMessage.Target, AAuthor,
        AMessage.SentAt, AMessage.Body, AWire, AMessage.GroupId, AMessage.GroupRevision);
      if AMessage.GroupId = '' then
        SaveScope(AMessage, AAuthor);
    end);

  Inc(FChatVersion);
end;

{作用：识别账号私聊命名空间。使用位置：主界面聊天业务入口。
 实现方法：与既有纯 GUID 会话隔离。写入时间：2026-12-27 01:29。}
class function TNetelAccounts.IsAccountChat(const AChat: string): Boolean;
begin
  Result := AChat.StartsWith(ACCOUNT_CHAT_PREFIX);
end;

{作用：识别账号聊天会话。使用位置：原消息页面分派。
 实现方法：同时接受账号私聊和账号群的会话前缀。写入时间：2026-12-27 01:50。}
class function TNetelAccounts.IsAccountMessage(const AChat: string): Boolean;
begin
  Result := IsAccountChat(AChat) or IsAccountGroup(AChat);
end;

{作用：读取账号私聊对应的账号。使用位置：原消息界面发送及分页。
 实现方法：从已提交账号会话中解析共享会话 ID。写入时间：2026-12-27 01:29。}
function TNetelAccounts.ChatTarget(const AChat: string): string;
var
  AContact: TAccountContact;
begin
  Result := '';
  if not IsAccountChat(AChat) then
    Exit;
  for AContact in Contacts do
    if AChat = ACCOUNT_CHAT_PREFIX + TDirectChatSession.SharedId(FRoster.AccountId, AContact.Id) then
      Exit(AContact.Id);
end;

{作用：读取原聊天界面的账号消息页。使用位置：原聊天历史 WebView 与增量刷新。
 实现方法：按本库序号查最近消息，保留每条消息的原作者。写入时间：2026-12-27 01:29。}
function TNetelAccounts.ChatHistory(const AChat: string; ABefore: Int64;
  ALimit: Integer): TArray<TChatMessage>;
var
  ATarget: string;
  ARow: TChatMessage;
begin
  Result := nil;
  if IsAccountGroup(AChat) then
    Exit(GroupHistory(AChat, ABefore, ALimit));
  ATarget := ChatTarget(AChat);
  if (ATarget = '') or (ALimit < 1) or (ALimit > 1000) then
    Exit;
  if ABefore = 0 then
    ABefore := High(Int64);
  for var AStoredRow in FLocal.DirectHistory(ABefore, FRoster.AccountId, ATarget, ALimit) do
  begin
    ARow := Default(TChatMessage);
    ARow.Sequence := AStoredRow.Sequence;
    ARow.Id := AStoredRow.Id;
    ARow.Outgoing := AStoredRow.Author = FRoster.AccountId;
    ARow.Sender := AStoredRow.Peer;
    ARow.Body := AStoredRow.Body;
    ARow.StoredAt := UnixToDateTime(AStoredRow.SentAt, False);
    Result := [ARow] + Result;
  end;
end;

{作用：发布原消息列表使用的账号会话。使用位置：通讯 Worker 快照。
 实现方法：一个已信任账号对应一项，实体设备只用于入口映射。写入时间：2026-12-27 01:29。}
function TNetelAccounts.ChatViews: TArray<TChatInfo>;
var
  AContact: TAccountContact;
  AChat: TChatInfo;
  AHistory: TArray<TChatMessage>;
  ALocal: string;
begin
  if (Length(FChatCache) > 0) and (FChatCacheVersion = FChatVersion) then
    Exit(FChatCache);
  Result := nil;
  ALocal := GUIDToString(FPeer.Id);
  FInactivePeers := nil;
  for AContact in Contacts(True) do
  begin
    if not AContact.Active then
    begin
      if AContact.Deleted or (Edge(AContact.Id, FRoster.AccountId) < 0) then
        FInactivePeers := FInactivePeers + DeviceIds(AContact.Id);
      Continue;
    end;
    AChat := Default(TChatInfo);
    AChat.FriendRevision := AContact.Revision;
    AChat.Id := ACCOUNT_CHAT_PREFIX + TDirectChatSession.SharedId(FRoster.AccountId, AContact.Id);
    AChat.Title := AContact.Name;
    AChat.OtherAccountId := AContact.Id;
    AChat.IsAccount := True;
    AChat.Members := DeviceIds(AContact.Id);
    AChat.Closed := DeviceKey(FRoster, ALocal) = '';
    AHistory := ChatHistory(AChat.Id, 0, 1);
    if Length(AHistory) <> 0 then
    begin
      AChat.LastMessage := AHistory[0];
      AChat.LastMessage.Body := Copy(AChat.LastMessage.Body, 1, 160);
      if not AChat.LastMessage.Outgoing then
        AChat.LastIncomingSequence := AChat.LastMessage.Sequence;
    end;
    FillChatState(AChat);
    Result := Result + [AChat];
  end;
  Result := Result + GroupViews;
  FChatCache := Result;
  FChatCacheVersion := FChatVersion;
end;

{作用：向一个账号发送文字。使用位置：账号聊天发送按钮。
 实现方法：用本设备私钥签署并先写本库，后续按已授权设备投递。写入时间：2026-12-27 00:53。}
procedure TNetelAccounts.SendText(const AAccount, AText: string);
var
  AMessage: TAccountText;
  AObject: TJSONObject;
  AId: TGUID;
  AAuthor: string;
begin
  AAuthor := GUIDToString(FPeer.Id);
  if FJoining or (DeviceKey(FRoster, AAuthor) = '') then
    raise EInvalidOpException.Create('本机账号设备授权已到期');
  if not Linked(AAccount) or (ReadRoster(AAccount).AccountId = '') then
    raise EInvalidOpException.Create('请选择已验证的账号');
  AMessage.Body := Trim(AText);
  if (AMessage.Body = '') or (TEncoding.UTF8.GetByteCount(AMessage.Body) > ACCOUNT_TEXT_BYTES) then
    raise EArgumentException.Create('请输入 1 至 2048 个 UTF-8 字节的文字');
  CreateGUID(AId);
  AMessage.Id := GUIDToString(AId);
  AMessage.Sender := FRoster.AccountId;
  AMessage.Target := AAccount;
  AMessage.SentAt := TAccountProof.UtcNow;
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACCOUNT_TEXT_KIND);
    AObject.AddPair('id', AMessage.Id);
    AObject.AddPair('sender', AMessage.Sender);
    AObject.AddPair('target', AMessage.Target);
    AObject.AddPair('author', AAuthor);
    AObject.AddPair('link', LinkId(AAccount));
    AObject.AddPair('sentAt', IntToStr(AMessage.SentAt));
    AObject.AddPair('body', AMessage.Body);
    StoreText(AMessage, AAuthor, TAccountProof.Sign(AObject, FDeviceKey));
  finally
    AObject.Free;
  end;
  FNextDelivery := 0;
end;

{作用：向所有已授权连接重试未确认的消息。使用位置：通讯所有者循环。
 实现方法：从本地归属从表展开 Peer，按目标分批读取未回执消息。写入时间：2026-12-27 00:53。}
procedure TNetelAccounts.PumpTexts(ANow: UInt64; const ATransport: TAccountTransport;
  AIntroduce: TAccountIntroductionEvent);
var
  AContact: TAccountContact;
  ARoster, AShared: TAccountRoster;
  AContacts: TArray<TAccountContact>;
  AShare: TAccountContact;
  ALocal, AKey, APeer, APeerKey, ANotice: string;
  ADevice: TAccountDevice;
  AShareNow: Boolean;
begin
  if FJoining or (ANow < FNextDelivery) then
    Exit;
  FNextDelivery := ANow + ACCOUNT_TEXT_RETRY_MS;
  ALocal := GUIDToString(FPeer.Id);
  if DeviceKey(FRoster, ALocal) = '' then
    Exit;
  PumpFriends(ANow, ATransport);
  PumpGroups(ANow, ATransport);
  AShareNow := ANow >= FNextRoster;
  if AShareNow then
    FNextRoster := ANow + 30000;
  AContacts := Contacts(True);
  for AContact in AContacts do
  begin
    if not AContact.Active then
      Continue;
    ARoster := ReadRoster(AContact.Id);
    for APeer in DeviceIds(AContact.Id) do
    begin
      if APeer = ALocal then
        Continue;
      AKey := DeviceKey(ARoster, APeer);
      APeerKey := TrustedKey(APeer);
      SetWarning(APeer, awDeviceMismatch, (AKey = '') or ((APeerKey <> '') and (APeerKey <> AKey)));
      if (AKey <> '') and not IsManager and (AContact.Id <> FRoster.AccountId) then
        AIntroduce(APeer);
      if (AKey = '') or not ATransport(APeer, AKey, '') then
        Continue;
      if AShareNow then
      begin
        ATransport(APeer, AKey, ACCOUNT_ROSTER_NOTICE + PublicContact + '}');
        if IsManager and (ARoster.AccountId <> FRoster.AccountId) then
          for ADevice in FRoster.Devices do
            if ADevice.PeerId <> ALocal then
            begin
              ANotice := IssueIntroduction(ADevice.PeerId, APeer, ARoster, True);
              if ANotice <> '' then
                ATransport(APeer, AKey, ANotice);
            end;
        if ARoster.AccountId = FRoster.AccountId then
          SendSettingsVersion(APeer, AKey, ATransport);
        if ARoster.AccountId = FRoster.AccountId then
          for AShare in AContacts do
            if AShare.Id <> FRoster.AccountId then
            begin
              AShared := ReadRoster(AShare.Id);
              if AShared.AccountId = '' then
                Continue;
              if not ATransport(APeer, AKey,
                ACCOUNT_ROSTER_NOTICE + EncodeAccountRoster(AShared) + '}') then
                Break;
              SendEdges(APeer, AKey, AShare.Id, True, ATransport);
              if IsManager and AShare.Active then
                for ADevice in AShared.Devices do
                begin
                  ANotice := IssueIntroduction(APeer, ADevice.PeerId, AShared);
                  if ANotice <> '' then
                    ATransport(APeer, AKey, ANotice);
                end;
            end;
      end;
      PumpDelivery(APeer, AKey, ARoster.AccountId, ATransport);
    end;
  end;
end;

{作用：接收账号消息及设备回执。使用位置：已认证的 Session 0。
 实现方法：核对归属、连接公钥和原消息签名，数据入库之后才发送回执。写入时间：2026-12-27 00:53。}
function TNetelAccounts.HandleText(const APeer, AKey, AText: string;
  const ATransport: TAccountTransport): Boolean;
var
  AWire, AAccount, ATarget, ALocal, AGroupId, AAuthor, AAuthorKey, AOther: string;
  AJson, AParams, AObject: TJSONObject;
  AMessage: TAccountText;
  ANewRoster: TAccountRoster;
  AReceive, ARosterNotice, AGroup: Boolean;
begin
  AReceive := AText.StartsWith(ACCOUNT_TEXT_PUSH);
  ARosterNotice := AText.StartsWith(ACCOUNT_ROSTER_NOTICE);
  AGroup := AText.StartsWith('{"jsonrpc":"2.0","method":"AccountGroup');
  Result := AGroup or AReceive or ARosterNotice or AText.StartsWith(ACCOUNT_TEXT_ACK) or
    AText.StartsWith(ACCOUNT_READ) or AText.StartsWith(ACCOUNT_READ_ACK);
  if not Result or (AKey = '') then
    Exit;
  AAccount := FLocal.DeviceAccount(APeer);
  if AAccount = '' then
  begin
    if not ARosterNotice or not FIntroduced.TryGetValue(APeer, AAccount) or (TrustedKey(APeer) <> AKey) then
      Exit;
    AJson := TJSONObject.ParseJSONValue(AText) as TJSONObject;
    try
      if not Assigned(AJson) then
        Exit;
      AParams := AJson.GetValue<TJSONObject>('params');
      if not Assigned(AParams) then
        Exit;
      ANewRoster := TAccountProof.ReadRoster(TAccountProof.Text(AParams, 'roster'), ReadRoster(AAccount).PublicKey);
      if (ANewRoster.AccountId = AAccount) and (DeviceKey(ANewRoster, APeer) = AKey) then
      begin
        AcceptRoster(AParams.ToJSON, AAccount, APeer, AKey);
        if CertifiedPeerKey(APeer) = AKey then
          FIntroduced.Remove(APeer);
      end;
    finally
      AJson.Free;
    end;
    Exit;
  end;
  if DeviceKey(ReadRoster(AAccount), APeer) <> AKey then
  begin
    SetWarning(APeer, awDeviceMismatch, True);
    Exit;
  end;
  SetWarning(APeer, awDeviceMismatch, False);
  if not AGroup and not Linked(AAccount) then
    Exit;
  if FJoining and not ARosterNotice then
    Exit;
  if AGroup then
    Exit(HandleGroup(APeer, AKey, AAccount, AText, ATransport));
  AJson := TJSONObject.ParseJSONValue(AText) as TJSONObject;
  try
    if not Assigned(AJson) then
      Exit;
    AParams := AJson.GetValue<TJSONObject>('params');
    if not Assigned(AParams) then
      Exit;
    ALocal := GUIDToString(FPeer.Id);
    if ARosterNotice then
    begin
      AcceptRoster(AParams.ToJSON, AAccount, APeer, AKey);
      Exit;
    end;
    if FJoining or (DeviceKey(FRoster, ALocal) = '') then
      Exit;
    if AText.StartsWith(ACCOUNT_READ) or AText.StartsWith(ACCOUNT_READ_ACK) then
    begin
      if AAccount <> FRoster.AccountId then
        Exit;
      AMessage.Id := TAccountProof.Id(AParams, 'id');
      if AText.StartsWith(ACCOUNT_READ) then
      begin
        if FLocal.MarkMessageRead(AMessage.Id, FRoster.AccountId) > 0 then
          Inc(FChatVersion);
        ATransport(APeer, AKey, ACCOUNT_READ_ACK + '{"id":"' + AMessage.Id + '"}}');
      end
      else
        FLocal.ConfirmRead(AMessage.Id, APeer);
      Exit;
    end;
    if not AReceive then
    begin
      AMessage.Id := TAccountProof.Id(AParams, 'id');
      AGroupId := FLocal.MessageGroup(AMessage.Id, ALocal, FRoster.AccountId);
      if AGroupId = '' then
      begin
        ProcessReceipt(APeer, AAccount, AMessage.Id);
        Exit;
      end;
      ATarget := FLocal.MessageRecipient(AMessage.Id, ALocal, FRoster.AccountId);
      if (ATarget <> '') and (((AGroupId = '') and ((AAccount = FRoster.AccountId) or (AAccount = ATarget))) or
        ((AGroupId <> '') and (GroupMemberKey(ReadGroup(AGroupId), AAccount) <> ''))) then
        FLocal.RecordDelivery(AMessage.Id, APeer);
      Exit;
    end;
    AWire := TAccountProof.Text(AParams, 'wire');
    AObject := TAccountProof.ReadEnvelope(AWire);
    try
      AAuthor := TAccountProof.Id(AObject, 'author');
    finally
      AObject.Free;
    end;
    if (AAuthor <> APeer) and (AAccount <> FRoster.AccountId) then
      Exit;
    AAuthorKey := CertifiedPeerKey(AAuthor);
    if AAuthorKey = '' then
      Exit;
    AObject := TAccountProof.Verify(AWire, AAuthorKey, ACCOUNT_TEXT_KIND);
    try
      AMessage := Default(TAccountText);
      AMessage.Id := TAccountProof.Id(AObject, 'id');
      AMessage.Sender := TAccountProof.Id(AObject, 'sender');
      AMessage.Target := TAccountProof.Id(AObject, 'target');
      AMessage.SentAt := TAccountProof.Number(AObject, 'sentAt');
      AMessage.Body := TAccountProof.Text(AObject, 'body');
      AOther := AMessage.Sender;
      if AOther = FRoster.AccountId then
        AOther := AMessage.Target;
      if (PeerAccount(AAuthor) <> AMessage.Sender) or not Linked(AOther) or
        (AObject.GetValue<string>('link', '') <> LinkId(AOther)) or
        ((AMessage.Target <> FRoster.AccountId) and (AMessage.Sender <> FRoster.AccountId)) or
        (ReadRoster(AMessage.Target).AccountId = '') or (Trim(AMessage.Body) = '') or
        (TEncoding.UTF8.GetByteCount(AMessage.Body) > ACCOUNT_TEXT_BYTES) or
        (AMessage.SentAt <= 0) or (AMessage.SentAt > TAccountProof.UtcNow + 300) then
        Exit;
      StoreText(AMessage, AAuthor, AWire);
    finally
      AObject.Free;
    end;
    ATransport(APeer, AKey, ACCOUNT_TEXT_ACK + '{"id":"' + AMessage.Id + '"}}');
  finally
    AJson.Free;
  end;
end;

{$ENDREGION}

{$REGION '账号好友与关系交接'}

const
  FRIEND_HANDOFF = '{"jsonrpc":"2.0","method":"AccountFriendHandoff","params":';
  FRIEND_ACK_KIND = 'netel.friend.handoff.1';
  FRIEND_HELLO = '{"jsonrpc":"2.0","method":"AccountFriendHello","params":';
  FRIEND_BIND = '{"jsonrpc":"2.0","method":"AccountFriendBind","params":';
  FRIEND_CHANGE = '{"jsonrpc":"2.0","method":"AccountFriendChange","params":';
  FRIEND_EDGE_KIND = 'netel.friend.edge.1';
  FRIEND_BIND_KIND = 'netel.friend.bind.1';

{作用：取当前归属。使用位置：好友和投递入口。实现方法：只读设备从表。写入时间：2026-12-29 00:56。}
function TNetelAccounts.PeerAccount(const APeer: string): string;
begin
  Result := FLocal.DeviceAccount(APeer);
end;

{作用：读取单方关系版本。使用位置：关系合并。实现方法：删除时返回负版本，缺失返回零。写入时间：2026-12-29 00:56。}
function TNetelAccounts.Edge(const AOwner, AOther: string): Int64;
begin
  Result := FLocal.FriendRevision(AOwner, AOther);
end;

{作用：标记有效关系期。使用位置：投递及介绍。实现方法：双方版本按账号顺序组合，撤销即失效。写入时间：2026-12-29 00:56。}
function TNetelAccounts.LinkId(const AOther: string): string;
var
  AFirst, ASecond: Int64;
begin
  Result := '';
  if (AOther = '') or (FRoster.AccountId = '') then
    Exit;
  if AOther = FRoster.AccountId then
    Exit(FRoster.Generation);
  AFirst := Edge(FRoster.AccountId, AOther);
  ASecond := Edge(AOther, FRoster.AccountId);
  if (AFirst <= 0) or (ASecond <= 0) then
    Exit;
  if CompareStr(FRoster.AccountId, AOther) < 0 then
    Result := IntToStr(AFirst) + '/' + IntToStr(ASecond)
  else
    Result := IntToStr(ASecond) + '/' + IntToStr(AFirst);
end;

{作用：确认双向账号关系。使用位置：账号业务。实现方法：要求当前关系期存在。写入时间：2026-12-29 00:56。}
function TNetelAccounts.Linked(const AOther: string): Boolean;
begin
  Result := LinkId(AOther) <> '';
end;

{作用：阻止旧设备入口绕过删除或屏蔽。使用位置：通讯线程的私聊及好友申请准入。
 实现方法：无账号关系的设备沿用原规则，任一方标记删除后停止私聊。写入时间：2026-12-29 01:28。}
function TNetelAccounts.DirectAllowed(const APeer: string): Boolean;
var
  AOther: string;
begin
  AOther := PeerAccount(APeer);
  Result := (AOther = '') or (AOther = FRoster.AccountId) or
    ((Edge(FRoster.AccountId, AOther) >= 0) and (Edge(AOther, FRoster.AccountId) >= 0));
end;

{作用：验证原设备好友。使用位置：首次交换。实现方法：核对实名单以外的独立好友标记和公钥。写入时间：2026-12-29 00:56。}
function TNetelAccounts.PeerFriend(const APeer, AKey: string): Boolean;
begin
  Result := (AKey <> '') and (APeer <> GUIDToString(FPeer.Id)) and
    (FLocal.FriendPeerCount(APeer, AKey) = 1);
end;

{作用：应用单方签名关系。使用位置：本机操作和接收同步。
 实现方法：两端账号密钥必须均已固定，按签发者单独比较版本，删除记录永久保留。写入时间：2026-12-29 00:56。}
procedure TNetelAccounts.ApplyEdge(const AWire: string);
var
  ABody: TJSONObject;
  AOwner, AOther, AState, APeer: string;
  ARevision, ACurrent: Int64;
  ASource, ATarget: TAccountRoster;
begin
  ABody := TAccountProof.ReadEnvelope(AWire);
  try
    AOwner := TAccountProof.Id(ABody, 'owner');
    AOther := TAccountProof.Id(ABody, 'other');
  finally
    ABody.Free;
  end;
  if (AOwner = AOther) or ((AOwner <> FRoster.AccountId) and (AOther <> FRoster.AccountId)) then
    Exit;
  ASource := ReadRoster(AOwner);
  ATarget := ReadRoster(AOther);
  if (ASource.AccountId = '') or (ATarget.AccountId = '') then
    Exit;
  ABody := TAccountProof.Verify(AWire, ASource.PublicKey, FRIEND_EDGE_KIND);
  try
    ARevision := TAccountProof.Number(ABody, 'revision');
    AState := TAccountProof.Text(ABody, 'state');
    if (TAccountProof.Text(ABody, 'otherKey') <> ATarget.PublicKey) or
      (TAccountProof.Id(ABody, 'generation') <> ASource.Generation) or
      ((AState <> 'active') and (AState <> 'deleted') and (AState <> 'blocked')) then
      raise EConvertError.Create('账号关系证明不匹配');
    ACurrent := Abs(Edge(AOwner, AOther));
    if ARevision <= ACurrent then
    begin
      if (ARevision = ACurrent) and (FLocal.FriendWire(AOwner, AOther) <> AWire) then
        raise EConvertError.Create('同版本好友状态冲突');
      Exit;
    end;
    FLocal.WriteFriendEdge(AOwner, AOther, ARevision, AState <> 'active', AState = 'blocked', AWire);
    FPresented.Clear;
    FIntroduced.Clear;
    Inc(FChatVersion);
    ConnectionReady;
    if (AOwner = FRoster.AccountId) and (AState <> 'active') and Assigned(FOnRemovePeer) then
      for APeer in DeviceIds(AOther) do
        FOnRemovePeer(APeer);
  finally
    ABody.Free;
  end;
end;

{作用：批准、软删除、屏蔽或恢复。使用位置：主控自动首次关联和明确用户操作。
 实现方法：核对 UI 原账号和原版本，首次调用不能覆盖任何旧行。写入时间：2026-12-29 00:56。}
procedure TNetelAccounts.ChangeFriend(const AOwner, AOther: string; AExpected: Int64; ADeleted, ABlocked: Boolean);
var
  ASigner: TPeerIdentity;
  ABody: TJSONObject;
  ATarget: TAccountRoster;
  AState: string;
begin
  if FJoining or not IsManager or (FRoster.AccountId <> AOwner) or (AOwner = AOther) or
    (DeviceKey(FRoster, GUIDToString(FPeer.Id)) <> FPeer.KeyText) or
    (Abs(Edge(AOwner, AOther)) <> AExpected) then
    raise EInvalidOpException.Create('请在主控机刷新好友状态后再操作');
  ATarget := ReadRoster(AOther);
  if ATarget.AccountId = '' then
    raise EInvalidOpException.Create('尚未核实好友账号');
  AState := 'active';
  if ADeleted then
    AState := 'deleted';
  if ABlocked then
    AState := 'blocked';
  ASigner := LoadSigner;
  try
    ABody := TJSONObject.Create;
    try
      ABody.AddPair('kind', FRIEND_EDGE_KIND);
      ABody.AddPair('owner', AOwner);
      ABody.AddPair('generation', FRoster.Generation);
      ABody.AddPair('other', AOther);
      ABody.AddPair('otherKey', ATarget.PublicKey);
      ABody.AddPair('revision', IntToStr(AExpected + 1));
      ABody.AddPair('state', AState);
      ApplyEdge(TAccountProof.Sign(ABody, ASigner));
    finally
      ABody.Free;
    end;
  finally
    ASigner.Free;
  end;
end;

{作用：传递已签名的关系变更。使用位置：主控及本人设备同步。
 实现方法：好友只能取得与自己有关的本方声明，本人设备可核验两端声明。写入时间：2026-12-29 00:57。}
procedure TNetelAccounts.SendEdges(const APeer, AKey, AOther: string; AOwnDevice: Boolean;
  const ASend: TAccountTransport);
var
  AWire: string;
  APass: Integer;
begin
  for APass := 0 to Ord(AOwnDevice) do
  begin
    if APass = 0 then
      AWire := FLocal.FriendWire(FRoster.AccountId, AOther)
    else
      AWire := FLocal.FriendWire(AOther, FRoster.AccountId);
    if AWire <> '' then
      ASend(APeer, AKey, FRIEND_CHANGE + '{"wire":"' + AWire + '"}}');
  end;
end;

{作用：找出仍需首次关联的设备好友。使用位置：通讯线程周期任务。
 实现方法：先发一次性挑战，双端均为已确认好友才交换签名资料。写入时间：2026-12-29 00:57。}
procedure TNetelAccounts.PumpFriends(ANow: UInt64; const ASend: TAccountTransport);
var
  APeer, AKey, AOther, ANonce: string;
  AId: TGUID;
  AContact: TAccountContact;
  ARoster: TAccountRoster;
begin
  if FJoining or (ANow < FNextFriends) or (DeviceKey(FRoster, GUIDToString(FPeer.Id)) <> FPeer.KeyText) then
    Exit;
  FNextFriends := ANow + 10000;
  if IsManager then
  begin
    for var AStoredRow in FLocal.TrustedFriends do
    begin
      APeer := AStoredRow.Peer;
      AKey := AStoredRow.Key;

      AOther := PeerAccount(APeer);
      if (AOther = FRoster.AccountId) or (AKey = '') or not ASend(APeer, AKey, '') then
        Continue;
      if (AOther <> '') and ((Edge(FRoster.AccountId, AOther) < 0) or
        (Edge(AOther, FRoster.AccountId) < 0) or Linked(AOther)) then
        Continue;
      if not FChallenges.TryGetValue(APeer, ANonce) then
      begin
        CreateGUID(AId);
        ANonce := GUIDToString(AId);
        FChallenges.Add(APeer, ANonce);
      end;
      ASend(APeer, AKey, FRIEND_HELLO + '{"nonce":"' + ANonce + '"}}');
    end;
  end;
  for AContact in Contacts(True) do
  begin
    if AContact.Id = FRoster.AccountId then
      Continue;
    ARoster := ReadRoster(AContact.Id);
    for APeer in DeviceIds(AContact.Id) do
    begin
      AKey := DeviceKey(ARoster, APeer);
      if (AKey <> '') and ASend(APeer, AKey, '') then
        SendEdges(APeer, AKey, AContact.Id, False, ASend);
    end;
  end;
end;

{作用：确认授权设备已落地介绍。使用位置：应用登记公钥之后。
 实现方法：签名限定主控、本人设备、目标和票据摘要。写入时间：2026-12-29 01:13。}
procedure TNetelAccounts.AckIntroduction(const AManager, AKey: string; const AIntro: TPeerIntroduction;
  const ASend: TAccountTransport);
var
  ABody: TJSONObject;
begin
  if (DeviceKey(FRoster, AManager) <> AKey) or (AKey = '') or
    (TrustedKey(AIntro.Peer) <> AIntro.Key) or (AIntro.Key = '') then
    Exit;
  ABody := TJSONObject.Create;
  try
    ABody.AddPair('kind', FRIEND_ACK_KIND);
    ABody.AddPair('manager', AManager);
    ABody.AddPair('device', GUIDToString(FPeer.Id));
    ABody.AddPair('contact', AIntro.Peer);
    ABody.AddPair('hash', THashSHA2.GetHashString(AIntro.Ticket));
    ASend(AManager, AKey, FRIEND_HANDOFF + '{"wire":"' + TAccountProof.Sign(ABody, FDeviceKey) + '"}}');
  finally
    ABody.Free;
  end;
end;

{作用：显示账号和交接进度。使用位置：账号好友详情。
 实现方法：仅统计当前仍有权使用且摘要一致的设备介绍。写入时间：2026-12-29 01:13。}
function TNetelAccounts.FriendDetails(const AContact: TAccountContact): string;
var
  APeer, ALocal, AHash: string;
  AContacts: TArray<string>;
  ARoster: TAccountRoster;
  ADevice: TAccountDevice;
  ATicket: TPair<string, string>;
  ACount: Integer;
begin
  ARoster := ReadRoster(AContact.Id);
  ALocal := GUIDToString(FPeer.Id);
  AContacts := DeviceIds(AContact.Id);
  Result := '账号名单版本 ' + IntToStr(ARoster.Revision) + ' · 有效设备 ' + IntToStr(Length(AContacts));
  for APeer in AContacts do
    Result := Result + sLineBreak + ARoster.Devices[ARoster.FindDevice(APeer)].Name + '  ' + APeer;
  if not IsManager then
    Exit(Result + sLineBreak + '删除、屏蔽和恢复请在主控机操作。');
  if (AContact.Id = FRoster.AccountId) or not AContact.Active then
    Exit;
  for ADevice in FRoster.Devices do
    if (ADevice.PeerId <> ALocal) and (DeviceKey(FRoster, ADevice.PeerId) <> '') then
    begin
      ACount := 0;
      for APeer in AContacts do
        if (IssueIntroduction(ADevice.PeerId, APeer, ARoster) <> '') and
          FIssued.TryGetValue(ADevice.PeerId + APeer, ATicket) then
        begin
          AHash := FLocal.HandoffHash(ALocal, ADevice.PeerId, APeer);
          if AHash = THashSHA2.GetHashString(ATicket.Value) then
            Inc(ACount);
        end;
      Result := Result + sLineBreak + ADevice.Name + ' · 已交接 ' + IntToStr(ACount) + '/' +
        IntToStr(Length(AContacts));
    end;
end;

{作用：受理账号好友 RPC。使用位置：已核对会话代次的应用入口。
 实现方法：先认证好友身份和挑战，后接受固定账号密钥签署的单方关系。写入时间：2026-12-29 00:58。}
procedure TNetelAccounts.HandleFriend(const APeer, AKey, AText: string; const ASend: TAccountTransport);
var
  AJson, AParams, ABody: TJSONObject;
  AOther, ALocal, ANonce, AWire, ASource, AOwner, ATarget, AHash: string;
  ATicket: TPair<string, string>;
  ARoster: TAccountRoster;
begin
  ALocal := GUIDToString(FPeer.Id);
  if FJoining or (AKey = '') or (DeviceKey(FRoster, ALocal) <> FPeer.KeyText) then
    Exit;
  ASource := PeerAccount(APeer);
  AJson := TJSONObject.ParseJSONValue(AText) as TJSONObject;
  try
    if not Assigned(AJson) then
      Exit;
    AParams := AJson.GetValue<TJSONObject>('params');
    if not Assigned(AParams) then
      Exit;
    if AText.StartsWith(FRIEND_HANDOFF) then
    begin
      if not IsManager or (ASource <> FRoster.AccountId) or (DeviceKey(FRoster, APeer) <> AKey) then
        Exit;
      ABody := TAccountProof.Verify(TAccountProof.Text(AParams, 'wire'), AKey, FRIEND_ACK_KIND);
      try
        ATarget := TAccountProof.Id(ABody, 'contact');
        AHash := TAccountProof.Text(ABody, 'hash');
        if (TAccountProof.Id(ABody, 'manager') <> ALocal) or (TAccountProof.Id(ABody, 'device') <> APeer) or
          not FIssued.TryGetValue(APeer + ATarget, ATicket) or (THashSHA2.GetHashString(ATicket.Value) <> AHash) or
          not Linked(PeerAccount(ATarget)) then
          Exit;
        FLocal.WriteHandoff(ALocal, APeer, ATarget, AHash);
      finally
        ABody.Free;
      end;
      Exit;
    end;
    if AText.StartsWith(FRIEND_CHANGE) then
    begin
      if (ASource = '') or (CertifiedPeerKey(APeer) <> AKey) then
        Exit;
      AWire := TAccountProof.Text(AParams, 'wire');
      ABody := TAccountProof.ReadEnvelope(AWire);
      try
        AOwner := TAccountProof.Id(ABody, 'owner');
        ATarget := TAccountProof.Id(ABody, 'other');
      finally
        ABody.Free;
      end;
      if ASource <> FRoster.AccountId then
      begin
        if (AOwner <> ASource) or (ATarget <> FRoster.AccountId) or
          ((Edge(FRoster.AccountId, ASource) = 0) and not PeerFriend(APeer, AKey)) then
          Exit;
      end
      else if IsManager and (AOwner = FRoster.AccountId) then
        Exit;
      ApplyEdge(AWire);
      Exit;
    end;
    if not IsManager or (ASource = FRoster.AccountId) or not PeerFriend(APeer, AKey) then
      Exit;
    if (ASource <> '') and ((Edge(FRoster.AccountId, ASource) < 0) or
      (Edge(ASource, FRoster.AccountId) < 0)) then
      Exit;
    if AText.StartsWith(FRIEND_HELLO) then
    begin
      ABody := TJSONObject.Create;
      try
        ABody.AddPair('kind', FRIEND_BIND_KIND);
        ABody.AddPair('nonce', TAccountProof.Id(AParams, 'nonce'));
        ABody.AddPair('from', ALocal);
        ABody.AddPair('to', APeer);
        ABody.AddPair('key', FRoster.PublicKey);
        ABody.AddPair('roster', FRoster.SignedText);
        ASend(APeer, AKey, FRIEND_BIND + '{"wire":"' + TAccountProof.Sign(ABody, FDeviceKey) + '"}}');
      finally
        ABody.Free;
      end;
      Exit;
    end;
    if not AText.StartsWith(FRIEND_BIND) or not FChallenges.TryGetValue(APeer, ANonce) then
      Exit;
    ABody := TAccountProof.Verify(TAccountProof.Text(AParams, 'wire'), AKey, FRIEND_BIND_KIND);
    try
      if (TAccountProof.Id(ABody, 'nonce') <> ANonce) or (TAccountProof.Id(ABody, 'from') <> APeer) or
        (TAccountProof.Id(ABody, 'to') <> ALocal) then
        Exit;
      ARoster := TAccountProof.ReadRoster(TAccountProof.Text(ABody, 'roster'), TAccountProof.Text(ABody, 'key'));
      AOther := ARoster.AccountId;
      if (AOther = FRoster.AccountId) or ((ASource <> '') and (ASource <> AOther)) or
        (DeviceKey(ARoster, APeer) <> AKey) or
        (ARoster.Devices[ARoster.FindDevice(APeer)].Role <> ACCOUNT_DEVICE_MANAGER) then
        raise EConvertError.Create('首次关联的设备归属冲突');
      FChallenges.Remove(APeer);
      AcceptRoster(EncodeAccountRoster(ARoster), AOther, APeer, AKey);
      if (PeerAccount(APeer) <> AOther) or (CertifiedPeerKey(APeer) <> AKey) then
        Exit;
      if (Edge(FRoster.AccountId, AOther) = 0) and (Edge(AOther, FRoster.AccountId) >= 0) then
        ChangeFriend(FRoster.AccountId, AOther, 0, False, False);
      SendEdges(APeer, AKey, AOther, False, ASend);
    finally
      ABody.Free;
    end;
  finally
    AJson.Free;
  end;
end;

{$ENDREGION}

{$REGION '好友分组与资源授权'}

{作用：确定本机授权人。使用位置：群组管理与鉴权。
 实现方法：拒绝加入中和本机证书失效状态。写入时间：2026-12-29 20:07。}
function TNetelAccounts.AccessOwner: string;
begin
  Result := '';
  if not FJoining and (DeviceKey(FRoster, GUIDToString(FPeer.Id)) = FPeer.KeyText) then
    Result := FRoster.AccountId;
end;

{作用：提取有效账号身份。使用位置：已核实会话的博客及共享请求。
 实现方法：校验双方设备、告警和双向关系期。写入时间：2026-12-29 20:07。}
function TNetelAccounts.AccessSubject(const APeer, AKey: string): TAccessSubject;
var
  AAccount, AOwner, ALink: string;
begin
  Result := Default(TAccessSubject);
  AOwner := AccessOwner;
  if (AOwner = '') or (AKey = '') or AccountWarning(APeer) then
    Exit;
  AAccount := PeerAccount(APeer);
  ALink := LinkId(AAccount);
  if (AAccount = AOwner) or (ALink = '') or (DeviceKey(ReadRoster(AAccount), APeer) <> AKey) then
    Exit;
  Result.Owner := AOwner;
  Result.Account := AAccount;
  Result.Link := ALink;
end;

{作用：列出当前账号的有效成员组。使用位置：共享授权检查。
 实现方法：关联本机组与当前好友关系期。写入时间：2026-12-29 20:07。}
function TNetelAccounts.MemberGroups(const ASubject: TAccessSubject): TArray<string>;
begin
  Result := nil;
  if ASubject.Link = '' then
    Exit;
  Result := FLocal.MemberGroupIds(ASubject.Owner, ASubject.Account, ASubject.Link);
end;

{作用：提供授权候选和管理快照。使用位置：账号、分类和目录页面。
 实现方法：只在管理时读取有效成员。写入时间：2026-12-29 20:07。}
function TNetelAccounts.AccessGroups(AMembers: Boolean): TArray<TAccessGroup>;
var
  AGroup: TAccessGroup;
  AId, AOwner: string;
begin
  Result := nil;
  AOwner := AccessOwner;
  if AOwner = '' then
    Exit;
  for var AStoredRow in FLocal.AccessMembers(Ord(AMembers), AOwner) do
  begin
    if AGroup.Id <> AStoredRow.GroupId then
    begin
      AGroup.Id := AStoredRow.GroupId;
      AGroup.Name := AStoredRow.Name;
      Result := Result + [AGroup];
    end;
    AId := AStoredRow.Account;
    if (AId <> '') and (LinkId(AId) = AStoredRow.Link) then
      Result[High(Result)].Members := Result[High(Result)].Members + [AId];
  end;
end;

{作用：跳过没有实际变化的成员选择。使用位置：主控保存前。
 实现方法：按账号集合比较，忽略界面行序。写入时间：2026-12-29 20:37。}
function SameAccessMembers(const ACurrent, ASelected: TArray<string>): Boolean;
var
  AId: string;
  ASet: TDictionary<string, Boolean>;
begin
  if Length(ACurrent) <> Length(ASelected) then
    Exit(False);
  ASet := TDictionary<string, Boolean>.Create;
  try
    for AId in ACurrent do
      ASet.Add(AId, True);
    for AId in ASelected do
      ASet.Remove(AId);
    Result := ASet.Count = 0;
  finally
    ASet.Free;
  end;
end;

{作用：保存本机好友群组。使用位置：账号页确认。
 实现方法：按账号核对组归属及成员，原子更新名称和成员关系期。写入时间：2026-12-29 20:07。}
function TNetelAccounts.SaveAccessGroup(const AOwner: string; const AGroup: TAccessGroup): string;
var
  AName, ALink: string;
  AGuid: TGUID;
  AExisting: TAccessGroup;
  AFound: Boolean;
begin
  AName := Trim(AGroup.Name);
  if not IsManager or (AOwner = '') or (AccessOwner <> AOwner) then
    raise EInvalidOpException.Create('账号已变化，请重新打开好友群组');
  if (AName = '') or (Length(AName) > 60) or (Pos(#1, AName) > 0) then
    raise EArgumentException.Create('群组名称须为 1 到 60 个字符');
  Result := AGroup.Id;
  if Result = '' then
  begin
    CreateGUID(AGuid);
    Result := GUIDToString(AGuid);
  end;
  AFound := AGroup.Id = '';
  for AExisting in AccessGroups(True) do
    if AExisting.Id = Result then
    begin
      AFound := True;
      if (AExisting.Name = AName) and SameAccessMembers(AExisting.Members, AGroup.Members) then
        Exit;
    end
    else if SameText(AExisting.Name, AName) then
      raise EArgumentException.Create('好友群组名称已存在');
  if not AFound then
    raise EArgumentException.Create('群组已失效');
  var ASaved := Result;
  FLocal.Transact(
    procedure
    begin
      FLocal.WriteAccessGroup(AOwner, ASaved, AName);
      FLocal.ClearAccessMembers(ASaved);
      for var AId in AGroup.Members do
      begin
        ALink := LinkId(AId);
        if (AId = AOwner) or (ALink = '') then
          raise EArgumentException.Create('好友关系已变化，请重新选择');
        FLocal.InsertAccessMember(ASaved, AId, ALink);
      end;
      SignSettings;
    end);

  FNextDelivery := 0;
  FNextRoster := 0;
end;

{作用：撤销整组授权。使用位置：账号页确认删除。
 实现方法：限定当前账号，外键级联删除成员和授权。写入时间：2026-12-29 20:07。}
procedure TNetelAccounts.DeleteAccessGroup(const AOwner, AId: string);
begin
  FLocal.Transact(
    procedure
    begin
      if not IsManager or (AOwner = '') or (AccessOwner <> AOwner) or
        (FLocal.DeleteAccessGroup(AOwner, AId) <> 1) then
        raise EInvalidOpException.Create('账号或群组已变化，请刷新');
      SignSettings;
    end);

  FNextDelivery := 0;
  FNextRoster := 0;
  if Assigned(FOnGroupsRemoved) then
    FOnGroupsRemoved;
end;

const
  SETTINGS_KIND = 'netel.account.settings.1';
  SETTINGS_VERSION = '{"jsonrpc":"2.0","method":"AccountSettingsVersion","params":';
  SETTINGS_GET = '{"jsonrpc":"2.0","method":"AccountSettingsGet","params":';
  SETTINGS_STATE = '{"jsonrpc":"2.0","method":"AccountSettingsState","params":';

{作用：读取本批次设置版本。使用位置：主控更新和设备同步。
 实现方法：无快照时返回零。写入时间：2026-12-29 20:19。}
function TNetelAccounts.SettingsRevision: Int64;
begin
  Result := FLocal.AccessRevision(FRoster.AccountId, FRoster.Generation);
end;

{作用：保存签名快照。使用位置：群组提交事务。
 实现方法：按账号保存当前版本和可转交的原文。写入时间：2026-12-29 20:19。}
procedure TNetelAccounts.StoreSettings(ARevision: Int64; const AWire: string);
begin
  FLocal.WriteAccessState(FRoster.AccountId, FRoster.Generation, ARevision, AWire);
end;

{作用：签发全量群组设置。使用位置：主控保存和删除。
 实现方法：组和成员按稳定标识编码，签名与数据同事务。写入时间：2026-12-29 20:19。}
procedure TNetelAccounts.SignSettings;
var
  ASigner: TPeerIdentity;
  ABody, ARow, APerson: TJSONObject;
  AItems, AMembers: TJSONArray;
  AGroup: TAccessGroup;
  AId: string;
  ARevision: Int64;
begin
  ARevision := SettingsRevision + 1;
  ASigner := LoadSigner;
  try
    ABody := TJSONObject.Create;
    try
      ABody.AddPair('kind', SETTINGS_KIND);
      ABody.AddPair('owner', FRoster.AccountId);
      ABody.AddPair('generation', FRoster.Generation);
      ABody.AddPair('revision', IntToStr(ARevision));
      AItems := TJSONArray.Create;
      ABody.AddPair('groups', AItems);
      for AGroup in AccessGroups(True) do
      begin
        ARow := TJSONObject.Create;
        AItems.AddElement(ARow);
        ARow.AddPair('id', AGroup.Id);
        ARow.AddPair('name', AGroup.Name);
        AMembers := TJSONArray.Create;
        ARow.AddPair('members', AMembers);
        for AId in AGroup.Members do
        begin
          APerson := TJSONObject.Create;
          AMembers.AddElement(APerson);
          APerson.AddPair('id', AId);
          APerson.AddPair('link', LinkId(AId));
        end;
      end;
      StoreSettings(ARevision, TAccountProof.Sign(ABody, ASigner));
    finally
      ABody.Free;
    end;
  finally
    ASigner.Free;
  end;
end;

{作用：提交主控签发的较新设置。使用位置：同账号同步。
 实现方法：先验签，事务内保留仍存在的组主键及授权，原子替换成员并清除已删组。写入时间：2026-12-29 20:19。}
procedure TNetelAccounts.ApplySettings(const AWire: string);
var
  ABody, ARow, APerson: TJSONObject;
  AItems, AMembers: TJSONArray;
  ARevision: Int64;
  AId, AName, AOwner: string;
  AOld: TArray<TAccessGroup>;
  AKeep: TList<string>;
  ARemoved: Boolean;
begin
  if IsManager then
    Exit;
  AOwner := AccessOwner;
  ABody := TAccountProof.Verify(AWire, FRoster.PublicKey, SETTINGS_KIND);
  try
    ARevision := TAccountProof.Number(ABody, 'revision');
    if (TAccountProof.Id(ABody, 'owner') <> AOwner) or
      (TAccountProof.Id(ABody, 'generation') <> FRoster.Generation) or (ARevision <= SettingsRevision) then
      Exit;
    AItems := ABody.GetValue<TJSONArray>('groups');
    if not Assigned(AItems) then
      raise EConvertError.Create('缺少授权组快照');
    AOld := AccessGroups;
    ARemoved := False;
    AKeep := TList<string>.Create;
    try
      FLocal.Transact(
        procedure
        begin
          // 暂存旧名称，允许离线期间发生改名、名称交换或同名重建。
          FLocal.ReserveGroupNames(AOwner);
          for var AValue in AItems do
          begin
            ARow := AValue as TJSONObject;
            AId := TAccountProof.Id(ARow, 'id');
            AName := TAccountProof.Text(ARow, 'name');
            AMembers := ARow.GetValue<TJSONArray>('members');
            if AKeep.Contains(AId) or (Trim(AName) = '') or (Length(AName) > 60) or
              (Pos(#1, AName) > 0) or not Assigned(AMembers) then
              raise EConvertError.Create('授权组数据无效');
            AKeep.Add(AId);
            FLocal.WriteAccessGroup(AOwner, AId, AName);
            FLocal.ClearAccessMembers(AId);
            for var AValueB in AMembers do
            begin
              APerson := AValueB as TJSONObject;
              FLocal.InsertAccessMember(AId, TAccountProof.Id(APerson, 'id'), TAccountProof.Text(APerson, 'link'));
            end;
          end;
          for var AGroup in AOld do
            if not AKeep.Contains(AGroup.Id) then
            begin
              FLocal.DeleteAccessGroup(AOwner, AGroup.Id);
              ARemoved := True;
            end;
          StoreSettings(ARevision, AWire);
        end);

    finally
      AKeep.Free;
    end;
    if ARemoved and Assigned(FOnGroupsRemoved) then
      FOnGroupsRemoved;
  finally
    ABody.Free;
  end;
end;

{作用：通知同账号设备核对设置。使用位置：上线、保存和周期轮询。
 实现方法：只公布非零版本，缺失设备按需领取。写入时间：2026-12-29 20:19。}
procedure TNetelAccounts.SendSettingsVersion(const APeer, AKey: string; const ASend: TAccountTransport);
var
  ARevision: Int64;
begin
  ARevision := SettingsRevision;
  if ARevision > 0 then
    ASend(APeer, AKey, SETTINGS_VERSION + '{"owner":"' + FRoster.AccountId + '","generation":"' +
      FRoster.Generation + '","revision":"' + IntToStr(ARevision) + '"}}');
end;

{作用：在有效设备间按需交换签名设置。使用位置：账号 RPC 分派。
 实现方法：核对名单、当前公钥、账号与批次，未收全的版本下轮再取。写入时间：2026-12-29 20:19。}
procedure TNetelAccounts.HandleSettings(const APeer, AKey, AText: string; const ASend: TAccountTransport);
var
  AJson: TJSONValue;
  AParams: TJSONObject;
  AWire: string;
begin
  if (AccessOwner = '') or (AKey = '') or (DeviceKey(FRoster, APeer) <> AKey) or
    (PeerAccount(APeer) <> FRoster.AccountId) then
    Exit;
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    if not (AJson is TJSONObject) then
      Exit;
    AParams := TJSONObject(AJson).GetValue<TJSONObject>('params');
    if not Assigned(AParams) then
      Exit;
    if AText.StartsWith(SETTINGS_STATE) then
    begin
      ApplySettings(TAccountProof.Text(AParams, 'wire'));
      Exit;
    end;
    if (TAccountProof.Id(AParams, 'owner') <> FRoster.AccountId) or
      (TAccountProof.Id(AParams, 'generation') <> FRoster.Generation) then
      Exit;
    if AText.StartsWith(SETTINGS_VERSION) and not IsManager and
      (TAccountProof.Number(AParams, 'revision') > SettingsRevision) then
      ASend(APeer, AKey, SETTINGS_GET + AParams.ToJSON + '}')
    else if AText.StartsWith(SETTINGS_GET) then
    begin
      AWire := FLocal.AccessWire(FRoster.AccountId, FRoster.Generation);
      if AWire <> '' then
        ASend(APeer, AKey, SETTINGS_STATE + '{"wire":"' + AWire + '"}}');
    end;
  finally
    AJson.Free;
  end;
end;

{$ENDREGION}

{$REGION '消息投递与已读同步'}

{作用：固定投递资格。使用位置：私聊入库事务。
 实现方法：记录设备原证书，撤销或重入不继承旧任务。写入时间：2026-12-29 01:00。}
procedure TNetelAccounts.PlanTargets(const AMsg: TAccountText; const AAuthor, AAccount: string; ACopy: Boolean);
var
  ADevice: TAccountDevice;
  ARoster: TAccountRoster;
begin
  ARoster := ReadRoster(AAccount);
  for ADevice in ARoster.Devices do
    if (ADevice.PeerId <> GUIDToString(FPeer.Id)) and (ADevice.PeerId <> AAuthor) and
      (DeviceKey(ARoster, ADevice.PeerId) <> '') and
      (not ACopy or (ADevice.JoinedAt <= AMsg.SentAt)) then
      FLocal.AddChatTarget(AMsg.Id, ADevice.PeerId, ADevice.CertificateId, ACopy);
end;

{作用：记录消息的本机账号、关系期和收件范围。使用位置：原文写入事务。
 实现方法：只有原发设备负责向对方送达，各端可给本人的其他设备转交原签名副本。写入时间：2026-12-29 01:00。}
procedure TNetelAccounts.SaveScope(const AMsg: TAccountText; const AAuthor: string);
var
  AOther, ALink: string;
begin
  AOther := AMsg.Sender;
  if AOther = FRoster.AccountId then
    AOther := AMsg.Target;
  ALink := LinkId(AOther);
  if ALink = '' then
    raise EInvalidOpException.Create('账号关系已失效');
  FLocal.WriteChatScope(AMsg.Id, FRoster.AccountId, AOther, ALink, AMsg.Sender = FRoster.AccountId);
  if (AAuthor = GUIDToString(FPeer.Id)) and (AOther <> FRoster.AccountId) then
    PlanTargets(AMsg, AAuthor, AOther, False);
  PlanTargets(AMsg, AAuthor, FRoster.AccountId, True);
end;

{作用：投递当前设备的私聊与已读状态。使用位置：账号投递轮询。
 实现方法：仅为账号尚未收到的信补建新设备目标，按证书过滤并分页重试。写入时间：2026-12-29 01:00。}
procedure TNetelAccounts.PumpDelivery(const APeer, AKey, AAccount: string; const ASend: TAccountTransport);
var
  ACert, ALocal, AOther, AId, AWire, ALink: string;
  ACopy: Boolean;
  ACount: Integer;
begin
  ALocal := GUIDToString(FPeer.Id);
  ACopy := AAccount = FRoster.AccountId;
  ACert := FLocal.DeviceCertificate(APeer, AAccount);
  if ACert = '' then
    Exit;
  if not ACopy then
  begin
    ALink := LinkId(AAccount);
    if ALink = '' then
      Exit;
    FLocal.AddMissingTargets(APeer, ACert, ALocal, FRoster.AccountId, AAccount, ALink);
  end;
  ACount := 0;
  var AOffset := 0;
  repeat
    var ARows := FLocal.DeliveryTargets(APeer, ACert, FRoster.AccountId, ACopy, AOffset);
    Inc(AOffset, Length(ARows));
    for var AStoredRow in ARows do
    begin
      if ACount >= 8 then
        Exit;
      AId := AStoredRow.Id;
      AOther := AStoredRow.Other;
      if (ACopy or (AOther = AAccount)) and (AStoredRow.Link = LinkId(AOther)) then
      begin
        if AStoredRow.Acked then
          AWire := ACCOUNT_READ + '{"id":"' + AId + '"}}'
        else
          AWire := ACCOUNT_TEXT_PUSH + '{"wire":"' + AStoredRow.Wire + '"}}';
        if not ASend(APeer, AKey, AWire) then
          Exit;
        Inc(ACount);
      end;
    end;
    if Length(ARows) < 8 then
      Break;
  until ACount >= 8;
end;

{作用：核实私聊回执。使用位置：认证后的 AccountReceipt。
 实现方法：核对当前目标、证书期及关系期，区分本人副本和对方送达。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.ProcessReceipt(const APeer, AAccount, AId: string);
var
  AOther, ALink: string;
  ACopy: Boolean;
begin
  AOther := FLocal.ChatPartner(AId, FRoster.AccountId);
  ALink := LinkId(AOther);
  ACopy := AAccount = FRoster.AccountId;
  if (ALink = '') or (not ACopy and (AAccount <> AOther)) then
    Exit;
  var AChanged := False;
  FLocal.Transact(
    procedure
    begin
      if FLocal.AcknowledgeTarget(AId, APeer, ACopy, ALink) = 1 then
      begin
        if not ACopy or (AOther = FRoster.AccountId) then
          FLocal.MarkDelivered(AId);
        FLocal.RecordDelivery(AId, APeer);
        AChanged := True;
      end;
    end);
  if AChanged then
    Inc(FChatVersion);

end;

{作用：本机阅读账号会话。使用位置：可见聊天页打开或刷新。
 实现方法：本机序号只用于选取已展示的记录，设备间按原消息编号确认。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.ReadThrough(const AChat: string; ASequence: Int64);
var
  AOther: string;
begin
  AOther := ChatTarget(AChat);
  if (AOther = '') or (ASequence <= 0) then
    Exit;
  if FLocal.MarkReadThrough(FRoster.AccountId, AOther, ASequence) > 0 then
  begin
    Inc(FChatVersion);
    FNextDelivery := 0;
  end;
end;

{作用：生成账号未读及回执状态。使用位置：会话列表快照。
 实现方法：按当前账号隔离，原发端只采信目标账号的收件回执。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.FillChatState(var AChat: TChatInfo);
var
  ADelivered: Boolean;
begin
  AChat.UnreadCount := FLocal.UnreadCount(FRoster.AccountId, AChat.OtherAccountId);
  if not AChat.LastMessage.Outgoing then
    Exit;
  if AChat.LastMessage.Sender <> GUIDToString(FPeer.Id) then
  begin
    AChat.DeliveryText := '本人设备同步';
    Exit;
  end;
  if not FLocal.TryDeliveryState(AChat.LastMessage.Id, LinkId(AChat.OtherAccountId), ADelivered) then
    Exit;
  if ADelivered then
    AChat.DeliveryText := '已送达'
  else
  begin
    AChat.DeliveryText := '待投递';
    if (AChat.OtherAccountId = FRoster.AccountId) and (Length(AChat.Members) = 1) then
      AChat.DeliveryText := '仅本机保存';
  end;
end;

{$ENDREGION}

{$REGION '设备邀请'}

{作用：签发桌面定向邀请。使用位置：管理端添加设备。
 实现方法：绑定目标 Peer 公钥及本账号名单，用管理设备身份签署。写入时间：2026-12-27 01:23。}
function TNetelAccounts.CreateInvitation(const ATargetPeer: string): string;
var
  ATarget, ATargetKey, AManager: string;
  AId: TGUID;
  AObject: TJSONObject;
begin
  ATarget := GUIDToString(StringToGUID(Trim(ATargetPeer)));
  AManager := GUIDToString(FPeer.Id);
  if not IsManager or (DeviceKey(FRoster, AManager) = '') then
    raise EInvalidOpException.Create('只能由当前管理设备发出邀请');
  if HasPendingApproval then
    raise EInvalidOpException.Create('请先导入已批准设备的确认');
  ATargetKey := TrustedKey(ATarget);
  if (ATargetKey = '') or (FRoster.FindDevice(ATarget) >= 0) then
    raise EInvalidOpException.Create('请选择已确认公钥且尚未加入的设备');
  CreateGUID(AId);
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACCOUNT_INVITATION);
    AObject.AddPair('id', GUIDToString(AId));
    AObject.AddPair('manager', AManager);
    AObject.AddPair('target', ATarget);
    AObject.AddPair('targetKey', ATargetKey);
    AObject.AddPair('accountKey', FRoster.PublicKey);
    AObject.AddPair('roster', FRoster.SignedText);
    AObject.AddPair('expires', IntToStr(TAccountProof.UtcNow + PAIR_LIFETIME_SECONDS));
    Result := TAccountProof.Sign(AObject, FDeviceKey);
  finally
    AObject.Free;
  end;
end;

{作用：读取可被邀请的桌面设备。使用位置：管理端设备选择窗。
 实现方法：从库中筛选已有公钥且未加入本账号的 Peer。写入时间：2026-12-27 01:31。}
function TNetelAccounts.InvitationCandidates: TArray<TAccountContact>;
var
  AContact: TAccountContact;
begin
  Result := nil;
  for var AStoredRow in FLocal.InvitationPeers(GUIDToString(FPeer.Id), FRoster.AccountId) do
  begin
    AContact.Id := AStoredRow.Peer;
    AContact.Name := AStoredRow.Name;
    Result := Result + [AContact];
  end;
end;

{作用：核对桌面邀请详情。使用位置：目标端确认前及实际接受时。
 实现方法：校验既有管理 Peer 公钥、账号证书、目标及时间。写入时间：2026-12-27 01:23。}
function TNetelAccounts.InspectInvitation(const AData: string): TAccountInvitation;
var
  AObject: TJSONObject;
  AKey: string;
  AExpires, ANow: Int64;
  ARoster: TAccountRoster;
  AIndex: Integer;
begin
  AObject := TAccountProof.ReadEnvelope(AData);
  try
    Result.Manager := TAccountProof.Id(AObject, 'manager');
  finally
    AObject.Free;
  end;
  AKey := TrustedKey(Result.Manager);
  if AKey = '' then
    raise EInvalidOpException.Create('请先确认管理电脑的 Peer 公钥');
  AObject := TAccountProof.Verify(AData, AKey, ACCOUNT_INVITATION);
  try
    if (TAccountProof.Id(AObject, 'target') <> GUIDToString(FPeer.Id)) or
      (TAccountProof.Text(AObject, 'targetKey') <> FPeer.KeyText) then
      raise EInvalidOpException.Create('此邀请的目标是另一台设备');
    AExpires := TAccountProof.Number(AObject, 'expires');
    ANow := TAccountProof.UtcNow;
    if (AExpires <= ANow) or (AExpires > ANow + PAIR_LIFETIME_SECONDS + 60) then
      raise EInvalidOpException.Create('邀请已过期或设备时间不一致');
    ARoster := TAccountProof.ReadRoster(TAccountProof.Text(AObject, 'roster'),
      TAccountProof.Text(AObject, 'accountKey'));
    AIndex := ARoster.FindDevice(Result.Manager);
    if (ARoster.AccountId = FRoster.AccountId) or (AIndex < 0) or
      (ARoster.Devices[AIndex].Role <> ACCOUNT_DEVICE_MANAGER) or
      (DeviceKey(ARoster, Result.Manager) <> AKey) then
      raise EInvalidOpException.Create('邀请所用的管理设备授权无效');
    Result.Id := TAccountProof.Id(AObject, 'id');
    Result.AccountId := ARoster.AccountId;
    Result.AccountName := ARoster.Name;
  finally
    AObject.Free;
  end;
end;

{作用：接受桌面邀请并产生申请。使用位置：目标机明确确认后。
 实现方法：用邀请编号关联原配对事务，重复接受返回同一份申请。写入时间：2026-12-27 01:23。}
function TNetelAccounts.AcceptInvitation(const AData: string): string;
var
  AInvitation: TAccountInvitation;
begin
  AInvitation := InspectInvitation(AData);
  Result := CreateRequest(AInvitation.Manager, AInvitation.AccountId, AInvitation.Id);
end;

{$ENDREGION}

{$REGION '账号恢复'}

{作用：导出主控账号恢复包。使用位置：管理设备换机。
 实现方法：按同一份已提交名单封装两个密钥，再通过口令保护。写入时间：2026-12-27 01:43。}
function TNetelAccounts.ExportRecovery(const APassword: string): string;
var
  ASigner: TPeerIdentity;
begin
  if not IsManager or HasPendingApproval then
    raise EInvalidOpException.Create('请在管理设备上完成待确认配对后导出');
  if DeviceKey(FRoster, GUIDToString(FPeer.Id)) <> FPeer.KeyText then
    raise EInvalidOpException.Create('管理设备授权已失效');
  ASigner := LoadSigner;
  try
    Result := ASigner.SealTransfer(FDeviceKey, PublicContact, APassword);
  finally
    ASigner.Free;
  end;
end;

{作用：在新安装保存原账号及主控设备。使用位置：账号页导入恢复包。
 实现方法：验密及验签后，在同一事务写入名单、本机受保护密钥和启动标识。写入时间：2026-12-27 01:43。}
function TNetelAccounts.RestoreRecovery(const AData, APassword: string): TAccountRoster;
var
  ASigner, ADevice: TPeerIdentity;
  AObject: TJSONValue;
  AKey, AManager, AManagerKey, AStored: string;
  AEntry: TAccountDevice;
  AProfile: TPeerProfile;
begin
  if not IsManager or (Length(FRoster.Devices) <> 1) or HasPendingApproval or
    (FLocal.AccountMessageCount <> 0) or
    (FLocal.ChatMessageCount <> 0) then
    raise EInvalidOpException.Create('请在尚未使用的新安装上导入恢复包');
  ASigner := TPeerIdentity.Create;
  ADevice := nil;
  try
    ADevice := TPeerIdentity.Create;
    AObject := TJSONObject.ParseJSONValue(ASigner.OpenTransfer(ADevice, AData, APassword));
    try
      if not (AObject is TJSONObject) then
        raise EConvertError.Create('恢复包没有账号资料');
      AKey := TAccountProof.KeyText(ASigner);
      if TAccountProof.Text(TJSONObject(AObject), 'publicKey') <> AKey then
        raise EConvertError.Create('账号签名密钥与恢复资料不匹配');
      Result := TAccountProof.ReadRoster(TAccountProof.Text(TJSONObject(AObject), 'roster'), AKey);
    finally
      AObject.Free;
    end;
    AManager := '';
    AProfile := Default(TPeerProfile);
    for AEntry in Result.Devices do
      if AEntry.Role = ACCOUNT_DEVICE_MANAGER then
      begin
        AManager := AEntry.PeerId;
        AManagerKey := AEntry.PublicKey;
        AProfile.PeerId := AManager;
        AProfile.Name := AEntry.Name;
      end;
    if (AManager = '') or (AManagerKey <> TAccountProof.KeyText(ADevice)) then
      raise EConvertError.Create('主控设备密钥和设备证书不匹配');
    if Result.AccountId = FRoster.AccountId then
      raise EInvalidOpException.Create('本机已经在使用恢复包里的账号');
    AStored := FLocal.ReadAppState('netel-recovered-peer');
    if (AStored <> '') and (AStored <> AManager) then
      raise EInvalidOpException.Create('此安装已导入另一个主控设备');
    var ASaved := Result;
    FLocal.Transact(
      procedure
      begin
        SaveRoster(ASaved);
        FLocal.RestoreAccountKey(ASaved.AccountId, TNetEncoding.Base64.EncodeBytesToString(ASigner.Protect(StringToGUID(ASaved.AccountId))));
        FLocal.WriteAppState('K:' + AManager, TNetEncoding.Base64.EncodeBytesToString(ADevice.Protect(StringToGUID(AManager))));
        FLocal.WriteHomeAccount(AManager, ASaved.AccountId);
        FLocal.WriteAppState('L:' + AManager, EncodePeerProfile(AProfile));
        FLocal.WriteAppState('netel-recovered-peer', AManager);
      end);

  finally
    ADevice.Free;
    ASigner.Free;
  end;
end;

{$ENDREGION}

{$REGION '账号群聊'}

const
  ACCOUNT_GROUP_PREFIX = 'account-group:';
  ACCOUNT_GROUP_STATE = '{"jsonrpc":"2.0","method":"AccountGroupState","params":';
  ACCOUNT_GROUP_TEXT = '{"jsonrpc":"2.0","method":"AccountGroupText","params":';
  ACCOUNT_GROUP_LEAVE = '{"jsonrpc":"2.0","method":"AccountGroupLeave","params":';
  GROUP_STATE_KIND = 'netel.account.group-state.1';
  GROUP_TEXT_KIND = 'netel.account.group-text.1';
  GROUP_MEMBER_LIMIT = 32;

{作用：识别账号群会话。使用位置：聊天路由和历史。
 实现方法：使用独立的账号群命名空间。写入时间：2026-12-27 01:50。}
class function TNetelAccounts.IsAccountGroup(const AChat: string): Boolean;
begin
  Result := AChat.StartsWith(ACCOUNT_GROUP_PREFIX);
end;

{作用：查找成员在群内已确认的账号公钥。使用位置：群授权。
 实现方法：只以账号 ID 查找签名群名册。写入时间：2026-12-27 01:50。}
function TNetelAccounts.GroupMemberKey(const AGroup: TAccountGroup; const AAccount: string): string;
var
  AMember: TAccountGroupMember;
begin
  Result := '';
  for AMember in AGroup.Members do
    if AMember.Id = AAccount then
      Exit(AMember.PublicKey);
end;

{作用：验证群的签名名册。使用位置：导入群状态及读取数据库。
 实现方法：校验群主签名、唯一成员和账号公钥。写入时间：2026-12-27 01:50。}
function TNetelAccounts.DecodeGroup(const AData, ATrustedKey: string): TAccountGroup;
var
  AJson: TJSONObject;
  AItems: TJSONArray;
  AItem: TJSONValue;
  AMember: TAccountGroupMember;
  AClosed: string;
begin
  Result := Default(TAccountGroup);
  AJson := TAccountProof.Verify(AData, ATrustedKey, GROUP_STATE_KIND);
  try
    Result.Id := TAccountProof.Id(AJson, 'group');
    Result.Owner := TAccountProof.Id(AJson, 'owner');
    Result.Name := TAccountProof.Text(AJson, 'name');
    Result.Revision := TAccountProof.Number(AJson, 'revision');
    AClosed := TAccountProof.Text(AJson, 'closed');
    AItems := AJson.GetValue<TJSONArray>('members');
    if (Result.Revision < 1) or ((AClosed <> '0') and (AClosed <> '1')) or
      (Trim(Result.Name) = '') or (TEncoding.UTF8.GetByteCount(Result.Name) > 120) or
      not Assigned(AItems) or (AItems.Count < 1) or (AItems.Count > GROUP_MEMBER_LIMIT) then
      raise EConvertError.Create('账号群名单格式无效');
    Result.Closed := AClosed = '1';
    for AItem in AItems do
    begin
      if not (AItem is TJSONObject) then
        raise EConvertError.Create('账号群成员格式无效');
      AMember.Id := TAccountProof.Id(TJSONObject(AItem), 'id');
      AMember.PublicKey := TAccountProof.Text(TJSONObject(AItem), 'key');
      DecodePeerPublicKey(AMember.PublicKey);
      if GroupMemberKey(Result, AMember.Id) <> '' then
        raise EConvertError.Create('账号群含有重复账号');
      Result.Members := Result.Members + [AMember];
    end;
    if GroupMemberKey(Result, Result.Owner) <> ATrustedKey then
      raise EConvertError.Create('群主公钥不匹配');
    Result.Wire := AData;
  finally
    AJson.Free;
  end;
end;

{作用：读取一个已核验账号群。使用位置：群聊天和成员操作。
 实现方法：从当前数据库及信任的群主账号读取。写入时间：2026-12-27 01:50。}
function TNetelAccounts.ReadGroup(const AId: string): TAccountGroup;
var
  AOwner, AWire, AOwnerKey: string;
begin
  Result := Default(TAccountGroup);
  AOwner := FLocal.GroupOwner(AId);
  if AOwner = '' then
    Exit;
  AWire := FLocal.GroupWire(AId);
  AOwnerKey := ReadRoster(AOwner).PublicKey;
  if AOwnerKey <> '' then
    Result := DecodeGroup(AWire, AOwnerKey);
end;

{作用：列出本库已知的账号群。使用位置：聊天视图和分发。
 实现方法：逐个加载经过验证的名单版本。写入时间：2026-12-27 01:50。}
function TNetelAccounts.Groups: TArray<TAccountGroup>;
var
  AGroup: TAccountGroup;
begin
  Result := nil;
  for var AStoredRow in FLocal.GroupIds do
  begin
    AGroup := ReadGroup(AStoredRow);
    if AGroup.Id <> '' then
      Result := Result + [AGroup];
  end;
end;

{作用：核对名单转交来源。使用位置：群内设备名单同步。
 实现方法：用已验证的群主和群成员账号公钥约束引荐。写入时间：2026-12-27 01:50。}
function TNetelAccounts.GroupIntroduces(const AOwner, AAccount, APublicKey: string): Boolean;
begin
  Result := FLocal.SharedGroupCount(AOwner, AAccount, APublicKey, FRoster.AccountId) <> 0;
end;

{作用：提交群状态和成员席位。使用位置：群主保存或接收群更新。
 实现方法：同一事务推进版本并替换成员从表。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.WriteGroup(const AGroup: TAccountGroup);
var
  AExisting: TAccountGroup;
begin
  AExisting := ReadGroup(AGroup.Id);
  if AExisting.Id <> '' then
  begin
    if (AExisting.Owner <> AGroup.Owner) or
      ((AExisting.Revision = AGroup.Revision) and (AExisting.Wire <> AGroup.Wire)) then
      raise EInvalidOpException.Create('账号群名单版本冲突');
    if AExisting.Revision >= AGroup.Revision then
      Exit;
  end;
  FLocal.Transact(
    procedure
    var
      AMember: TAccountGroupMember;
    begin
      FLocal.WriteAccountGroup(AGroup.Id, AGroup.Owner, AGroup.Name, AGroup.Revision, Ord(AGroup.Closed), AGroup.Wire);
      FLocal.ClearGroupMembers(AGroup.Id);
      if (AGroup.Owner = FRoster.AccountId) and IsManager then
        for AMember in AExisting.Members do
          if GroupMemberKey(AGroup, AMember.Id) = '' then
            FLocal.WriteRemoval(AGroup.Id, AMember.Id, AMember.PublicKey, AGroup.Wire);
      for AMember in AGroup.Members do
      begin
        FLocal.InsertGroupMember(AGroup.Id, AMember.Id, AMember.PublicKey);
        if AGroup.Owner = FRoster.AccountId then
          FLocal.CancelRemoval(AGroup.Id, AMember.Id);
      end;
    end);

  Inc(FChatVersion);
  FNextGroup := 0;
  FNextGroupState := 0;
end;

{作用：签署账号群名单。使用位置：群主新建或修改群。
 实现方法：用群主账号私钥签名并以验签通过的结构入库。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.SignGroup(var AGroup: TAccountGroup);
var
  AJson, AItem: TJSONObject;
  AItems: TJSONArray;
  ASigner: TPeerIdentity;
  AMember: TAccountGroupMember;
begin
  if AGroup.Revision = High(Int64) then
    raise EInvalidOpException.Create('群版本已达到上限');
  ASigner := LoadSigner;
  try
    AJson := TJSONObject.Create;
    try
      Inc(AGroup.Revision);
      AJson.AddPair('kind', GROUP_STATE_KIND);
      AJson.AddPair('group', AGroup.Id);
      AJson.AddPair('owner', AGroup.Owner);
      AJson.AddPair('name', AGroup.Name);
      AJson.AddPair('revision', IntToStr(AGroup.Revision));
      AJson.AddPair('closed', IntToStr(Ord(AGroup.Closed)));
      AItems := TJSONArray.Create;
      AJson.AddPair('members', AItems);
      for AMember in AGroup.Members do
      begin
        AItem := TJSONObject.Create;
        AItems.AddElement(AItem);
        AItem.AddPair('id', AMember.Id);
        AItem.AddPair('key', AMember.PublicKey);
      end;
      AGroup := DecodeGroup(TAccountProof.Sign(AJson, ASigner), FRoster.PublicKey);
      WriteGroup(AGroup);
    finally
      AJson.Free;
    end;
  finally
    ASigner.Free;
  end;
end;

{作用：读取本机可管理的群。使用位置：成员和群名操作。
 实现方法：校验会话、群主账号和主控角色。写入时间：2026-12-27 01:50。}
function TNetelAccounts.OwnedGroup(const AChat: string): TAccountGroup;
begin
  Result := ReadGroup(Copy(AChat, Length(ACCOUNT_GROUP_PREFIX) + 1, MaxInt));
  if not IsAccountGroup(AChat) or (Result.Owner <> FRoster.AccountId) or Result.Closed or not IsManager then
    raise EInvalidOpException.Create('此操作需要群主账号的主控设备');
end;

{作用：新建账号群。使用位置：普通消息界面的新建群聊。
 实现方法：生成新群 GUID，并以群主账号作为第一位成员。写入时间：2026-12-27 01:50。}
function TNetelAccounts.CreateGroup(const ATitle: string): string;
var
  AGroup: TAccountGroup;
  AMember: TAccountGroupMember;
  AId: TGUID;
begin
  if not IsManager then
    raise EInvalidOpException.Create('请在本账号的主控设备新建群聊');
  CreateGUID(AId);
  AGroup := Default(TAccountGroup);
  AGroup.Id := GUIDToString(AId);
  AGroup.Owner := FRoster.AccountId;
  AGroup.Name := Trim(ATitle);
  AMember.Id := FRoster.AccountId;
  AMember.PublicKey := FRoster.PublicKey;
  AGroup.Members := [AMember];
  SignGroup(AGroup);
  Result := ACCOUNT_GROUP_PREFIX + AGroup.Id;
end;

{作用：邀请一个已信任账号加入群。使用位置：聊天工具栏的邀请入口。
 实现方法：用选择的 Peer 找到账号，成员席位按账号去重。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.AddGroupPeer(const AChat, APeer: string);
var
  AGroup: TAccountGroup;
  AMember: TAccountGroupMember;
begin
  AGroup := OwnedGroup(AChat);
  AMember.Id := FLocal.DeviceAccount(APeer);
  AMember.PublicKey := ReadRoster(AMember.Id).PublicKey;
  if (AMember.PublicKey = '') or not Linked(AMember.Id) then
    raise EInvalidOpException.Create('请先完成该成员的双向账号好友关联');
  if GroupMemberKey(AGroup, AMember.Id) <> '' then
    Exit;
  AGroup.Members := AGroup.Members + [AMember];
  SignGroup(AGroup);
end;

{作用：从群里移除一个账号。使用位置：群主管理成员。
 实现方法：按账号移除整个席位并推进名单版本。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.RemoveGroupAccount(const AChat, AAccount: string);
var
  AGroup: TAccountGroup;
  AIndex: Integer;
begin
  AGroup := OwnedGroup(AChat);
  if AAccount = AGroup.Owner then
    raise EInvalidOpException.Create('群主须结束群聊');
  for AIndex := 0 to High(AGroup.Members) do
    if AGroup.Members[AIndex].Id = AAccount then
    begin
      Delete(AGroup.Members, AIndex, 1);
      SignGroup(AGroup);
      Exit;
    end;
end;

{作用：修改账号群名称。使用位置：群主修改标题。
 实现方法：保留成员，发布递增签名版本。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.RenameGroup(const AChat, AName: string);
var
  AGroup: TAccountGroup;
begin
  AGroup := OwnedGroup(AChat);
  if Trim(AName) = AGroup.Name then
    Exit;
  AGroup.Name := Trim(AName);
  SignGroup(AGroup);
end;

{作用：结束账号群。使用位置：群主退出群聊。
 实现方法：签署群结束版本并保留历史。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.CloseGroup(const AChat: string);
var
  AGroup: TAccountGroup;
begin
  AGroup := OwnedGroup(AChat);
  AGroup.Closed := True;
  SignGroup(AGroup);
end;

{作用：申请本账号离群。使用位置：群成员的原退出入口。
 实现方法：经当前已认证连接通知群主设备，由群主发布新版名单。写入时间：2026-12-27 02:15。}
procedure TNetelAccounts.LeaveGroup(const AChat: string; const ATransport: TAccountTransport);
var
  AGroup: TAccountGroup;
  AOwner: TAccountRoster;
  ADevice: TAccountDevice;
  AKey: string;
begin
  AGroup := ReadGroup(Copy(AChat, Length(ACCOUNT_GROUP_PREFIX) + 1, MaxInt));
  if AGroup.Owner = FRoster.AccountId then
  begin
    CloseGroup(AChat);
    Exit;
  end;
  if AGroup.Closed or (GroupMemberKey(AGroup, FRoster.AccountId) <> FRoster.PublicKey) then
    raise EInvalidOpException.Create('当前账号已不是群成员');
  AOwner := ReadRoster(AGroup.Owner);
  for ADevice in AOwner.Devices do
    if ADevice.Role = ACCOUNT_DEVICE_MANAGER then
    begin
      AKey := DeviceKey(AOwner, ADevice.PeerId);
      if (AKey <> '') and ATransport(ADevice.PeerId, AKey, ACCOUNT_GROUP_LEAVE + '{"group":"' + AGroup.Id + '"}}') then
        Exit;
    end;
  raise EInvalidOpException.Create('群主的主控设备当前未连接，请上线后重试退出');
end;

{作用：同步被移除账号的最后一份签名群名单。使用位置：群主管理设备的状态发送。
 实现方法：保留最后一个删除证据，待对方任一已验证设备上线后交付。写入时间：2026-12-27 02:15。}
procedure TNetelAccounts.PumpGroupRemovals(const ATransport: TAccountTransport);
var
  ARoster: TAccountRoster;
  APeer, AKey: string;
begin
  for var AStoredRow in FLocal.GroupRemovals do
  begin
    ARoster := ReadRoster(AStoredRow.Account);
    if ARoster.PublicKey = AStoredRow.Key then
      for APeer in DeviceIds(ARoster.AccountId) do
      begin
        AKey := DeviceKey(ARoster, APeer);
        if AKey <> '' then
          ATransport(APeer, AKey, ACCOUNT_GROUP_STATE + '{"wire":"' + AStoredRow.Wire + '"}}');
      end;
  end;
end;

{作用：保存待发送群文字。使用位置：账号群的原消息输入框。
 实现方法：签署群版本和作者，先在本机分配消息身份。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.SendGroupText(const AChat, ABody: string);
var
  AGroup: TAccountGroup;
  AMessage: TAccountText;
  AAuthor: string;
  AJson: TJSONObject;
  AId: TGUID;
begin
  AGroup := ReadGroup(Copy(AChat, Length(ACCOUNT_GROUP_PREFIX) + 1, MaxInt));
  AAuthor := GUIDToString(FPeer.Id);
  if (AGroup.Id = '') or AGroup.Closed or (GroupMemberKey(AGroup, FRoster.AccountId) <> FRoster.PublicKey) or
    (DeviceKey(FRoster, AAuthor) <> FPeer.KeyText) then
    raise EInvalidOpException.Create('当前账号没有群发言权限');
  AMessage := Default(TAccountText);
  AMessage.Body := Trim(ABody);
  if (AMessage.Body = '') or (TEncoding.UTF8.GetByteCount(AMessage.Body) > ACCOUNT_TEXT_BYTES) then
    raise EArgumentException.Create('请输入 1 至 2048 个 UTF-8 字节的文字');
  CreateGUID(AId);
  AMessage.Id := GUIDToString(AId);
  AMessage.Sender := FRoster.AccountId;
  AMessage.Target := FRoster.AccountId;
  AMessage.GroupId := AGroup.Id;
  AMessage.GroupRevision := AGroup.Revision;
  AMessage.SentAt := TAccountProof.UtcNow;
  AJson := TJSONObject.Create;
  try
    AJson.AddPair('kind', GROUP_TEXT_KIND);
    AJson.AddPair('id', AMessage.Id);
    AJson.AddPair('group', AGroup.Id);
    AJson.AddPair('revision', IntToStr(AGroup.Revision));
    AJson.AddPair('sender', AMessage.Sender);
    AJson.AddPair('author', AAuthor);
    AJson.AddPair('sentAt', IntToStr(AMessage.SentAt));
    AJson.AddPair('body', AMessage.Body);
    StoreText(AMessage, AAuthor, TAccountProof.Sign(AJson, FDeviceKey));
  finally
    AJson.Free;
  end;
  FNextGroup := 0;
end;

{作用：向账号群的有效设备分发状态和消息。使用位置：通讯所有者的周期任务。
 实现方法：先分发签名状态，再逐设备提交本机原发而未确认的消息。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.PumpGroups(ANow: UInt64; const ATransport: TAccountTransport);
var
  AGroup: TAccountGroup;
  AMember, AShared: TAccountGroupMember;
  ARoster, ADeclared: TAccountRoster;
  ALocal, APeer, AKey: string;
  AShareNow: Boolean;
begin
  if ANow < FNextGroup then
    Exit;
  FNextGroup := ANow + ACCOUNT_TEXT_RETRY_MS;
  ALocal := GUIDToString(FPeer.Id);
  if DeviceKey(FRoster, ALocal) <> FPeer.KeyText then
    Exit;
  AShareNow := ANow >= FNextGroupState;
  if AShareNow then
  begin
    FNextGroupState := ANow + 30000;
    if IsManager then
      PumpGroupRemovals(ATransport);
  end;
  for AGroup in Groups do
  begin
    if GroupMemberKey(AGroup, FRoster.AccountId) <> FRoster.PublicKey then
      Continue;
    for AMember in AGroup.Members do
    begin
      ARoster := ReadRoster(AMember.Id);
      if ARoster.PublicKey <> AMember.PublicKey then
        Continue;
      for APeer in DeviceIds(AMember.Id) do
      begin
        if APeer = ALocal then
          Continue;
        AKey := DeviceKey(ARoster, APeer);
        if (AKey = '') or not ATransport(APeer, AKey, '') then
          Continue;
        if AShareNow and ((AGroup.Owner = FRoster.AccountId) or (AMember.Id = FRoster.AccountId)) then
        begin
          ATransport(APeer, AKey, ACCOUNT_GROUP_STATE + '{"wire":"' + AGroup.Wire + '"}}');
          if AGroup.Owner = FRoster.AccountId then
            for AShared in AGroup.Members do
              if (AShared.Id <> AMember.Id) and (AShared.Id <> FRoster.AccountId) then
              begin
                ADeclared := ReadRoster(AShared.Id);
                if ADeclared.PublicKey = AShared.PublicKey then
                  ATransport(APeer, AKey, ACCOUNT_ROSTER_NOTICE + EncodeAccountRoster(ADeclared) + '}');
              end;
        end;
        if AGroup.Closed then
          Continue;
        for var AStoredRow in FLocal.PendingGroupTexts(AGroup.Id, AGroup.Revision, ALocal, APeer) do
          if not ATransport(APeer, AKey, ACCOUNT_GROUP_TEXT + '{"wire":"' + AStoredRow + '"}}') then
            Break;
      end;
    end;
  end;
end;

{作用：处理账号群状态和文字。使用位置：认证后的账号通知。
 实现方法：校验来源账号、签名和名单版本，再提交并回执。写入时间：2026-12-27 01:50。}
function TNetelAccounts.HandleGroup(const APeer, AKey, AAccount, AText: string;
  const ATransport: TAccountTransport): Boolean;
var
  AState, ALeave: Boolean;
  AJson, AParams, AObject: TJSONObject;
  AWire, AOwner: string;
  AGroup: TAccountGroup;
  AMessage: TAccountText;
  ARoster: TAccountRoster;
begin
  AState := AText.StartsWith(ACCOUNT_GROUP_STATE);
  ALeave := AText.StartsWith(ACCOUNT_GROUP_LEAVE);
  Result := AState or ALeave or AText.StartsWith(ACCOUNT_GROUP_TEXT);
  if not Result or (DeviceKey(FRoster, GUIDToString(FPeer.Id)) <> FPeer.KeyText) then
    Exit;
  AJson := TJSONObject.ParseJSONValue(AText) as TJSONObject;
  try
    if not Assigned(AJson) then
      Exit;
    AParams := AJson.GetValue<TJSONObject>('params');
    if not Assigned(AParams) then
      Exit;
    if ALeave then
    begin
      AGroup := ReadGroup(TAccountProof.Id(AParams, 'group'));
      if (AGroup.Owner = FRoster.AccountId) and not AGroup.Closed and IsManager and
        (AAccount <> FRoster.AccountId) and (GroupMemberKey(AGroup, AAccount) <> '') then
        RemoveGroupAccount(ACCOUNT_GROUP_PREFIX + AGroup.Id, AAccount);
      Exit;
    end;
    AWire := TAccountProof.Text(AParams, 'wire');
  finally
    AJson.Free;
  end;
  ARoster := ReadRoster(AAccount);
  if AState then
  begin
    AObject := TAccountProof.ReadEnvelope(AWire);
    try
      AOwner := TAccountProof.Id(AObject, 'owner');
    finally
      AObject.Free;
    end;
    if (AOwner <> AAccount) and (AAccount <> FRoster.AccountId) then
      Exit;
    AGroup := DecodeGroup(AWire, ReadRoster(AOwner).PublicKey);
    if ((GroupMemberKey(AGroup, FRoster.AccountId) = FRoster.PublicKey) or
      (ReadGroup(AGroup.Id).Id <> '')) then
      WriteGroup(AGroup);
    Exit;
  end;
  AObject := TAccountProof.Verify(AWire, AKey, GROUP_TEXT_KIND);
  try
    AMessage := Default(TAccountText);
    AMessage.Id := TAccountProof.Id(AObject, 'id');
    AMessage.GroupId := TAccountProof.Id(AObject, 'group');
    AMessage.GroupRevision := TAccountProof.Number(AObject, 'revision');
    AMessage.Sender := TAccountProof.Id(AObject, 'sender');
    AMessage.Target := AMessage.Sender;
    AMessage.Body := TAccountProof.Text(AObject, 'body');
    AMessage.SentAt := TAccountProof.Number(AObject, 'sentAt');
    AGroup := ReadGroup(AMessage.GroupId);
    if (AGroup.Id = '') or AGroup.Closed or (AGroup.Revision <> AMessage.GroupRevision) or
      (GroupMemberKey(AGroup, FRoster.AccountId) <> FRoster.PublicKey) or
      (AMessage.Sender <> AAccount) or (GroupMemberKey(AGroup, AAccount) <> ARoster.PublicKey) or
      (TAccountProof.Id(AObject, 'author') <> APeer) or (Trim(AMessage.Body) = '') or
      (TEncoding.UTF8.GetByteCount(AMessage.Body) > ACCOUNT_TEXT_BYTES) or
      (AMessage.SentAt <= 0) or (AMessage.SentAt > TAccountProof.UtcNow + 300) then
      Exit;
    StoreText(AMessage, APeer, AWire);
  finally
    AObject.Free;
  end;
  ATransport(APeer, AKey, ACCOUNT_TEXT_ACK + '{"id":"' + AMessage.Id + '"}}');
end;

{作用：读取群历史页。使用位置：原聊天消息窗口。
 实现方法：按本库接收顺序翻页，保留群原作者账号。写入时间：2026-12-27 01:50。}
function TNetelAccounts.GroupHistory(const AChat: string; ABefore: Int64; ALimit: Integer): TArray<TChatMessage>;
var
  ARow: TChatMessage;
begin
  Result := nil;
  if (ALimit < 1) or (ALimit > 1000) then
    Exit;
  if ABefore = 0 then
    ABefore := High(Int64);
  for var AStoredRow in FLocal.GroupHistory(Copy(AChat, Length(ACCOUNT_GROUP_PREFIX) + 1, MaxInt), ABefore, ALimit) do
  begin
    ARow := Default(TChatMessage);
    ARow.Sequence := AStoredRow.Sequence;
    ARow.Id := AStoredRow.Id;
    ARow.Outgoing := AStoredRow.Author = FRoster.AccountId;
    ARow.Sender := AStoredRow.Author;
    ARow.SenderName := AStoredRow.Name;
    ARow.Body := AStoredRow.Body;
    ARow.StoredAt := UnixToDateTime(AStoredRow.SentAt, False);
    Result := [ARow] + Result;
  end;
end;

{作用：发布账号群会话和成员名单。使用位置：原消息列表及标题。
 实现方法：按签名群名单显示账号席位。写入时间：2026-12-27 01:50。}
function TNetelAccounts.GroupViews: TArray<TChatInfo>;
var
  AGroup: TAccountGroup;
  AMember: TAccountGroupMember;
  AChat: TChatInfo;
  ARoster: TAccountRoster;
  AHistory: TArray<TChatMessage>;
begin
  Result := nil;
  for AGroup in Groups do
  begin
    AChat := Default(TChatInfo);
    AChat.Id := ACCOUNT_GROUP_PREFIX + AGroup.Id;
    AChat.Title := AGroup.Name;
    AChat.Owner := AGroup.Owner;
    AChat.IsAccount := True;
    AChat.IsGroup := True;
    AChat.Closed := AGroup.Closed or (GroupMemberKey(AGroup, FRoster.AccountId) <> FRoster.PublicKey);
    AChat.CanManageAccountGroup := not AChat.Closed and IsManager and (AGroup.Owner = FRoster.AccountId);
    AChat.CanLeaveAccountGroup := not AChat.Closed and (AGroup.Owner <> FRoster.AccountId);
    for AMember in AGroup.Members do
    begin
      ARoster := ReadRoster(AMember.Id);
      if ARoster.Name = '' then
        ARoster.Name := AMember.Id;
      if AMember.Id = FRoster.AccountId then
        ARoster.Name := ARoster.Name + ' · 我';
      AChat.Members := AChat.Members + [AMember.Id];
      AChat.AccountMemberNames := AChat.AccountMemberNames + [ARoster.Name];
    end;
    AHistory := GroupHistory(AChat.Id, 0, 1);
    if Length(AHistory) > 0 then
    begin
      AChat.LastMessage := AHistory[0];
      AChat.LastMessage.Body := Copy(AChat.LastMessage.Body, 1, 160);
      if not AChat.LastMessage.Outgoing then
        AChat.LastIncomingSequence := AChat.LastMessage.Sequence;
    end;
    Result := Result + [AChat];
  end;
end;

{$ENDREGION}

{$REGION '在线配对、设备撤销与控制消息'}

const
  INVITE_RPC = 'AccountPairInvite';
  BEGIN_RPC = 'AccountPairBegin';
  RESULT_RPC = 'AccountPairResult';
  CONFIRM_RPC = 'AccountPairConfirm';
  REVOKE_RPC = 'AccountDeviceRevoke';
  ACK_RPC = 'AccountDeviceRevokeAck';
  REVOKE_KIND = 'netel.account.revoke.1';
  ACK_KIND = 'netel.account.revoke-ack.1';
  CHUNK_SIZE = 10000;
  PART_RPC = 'AccountPart';
  MAX_PART_BYTES = 192 * 1024;

{作用：读取固定本机标记。使用位置：账号服务启动。
 实现方法：老库只回填能通过原主控签名和本机密钥核对的唯一账号。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.LoadHome;
var
  APeer, AId: string;
  AHome: TAccountRoster;
  AIndex: Integer;
begin
  APeer := GUIDToString(FPeer.Id);
  FHomeId := FLocal.HomeAccount(APeer);
  if FHomeId <> '' then
    Exit;
  for var AStoredRow in FLocal.LocalAccounts do
  begin
    AId := AStoredRow;
    AHome := ReadRoster(AId);
    AIndex := AHome.FindDevice(APeer);
    if (AIndex >= 0) and (AHome.Devices[AIndex].Role = ACCOUNT_DEVICE_MANAGER) and
      (AHome.Devices[AIndex].PublicKey = FPeer.KeyText) then
    begin
      if FHomeId <> '' then
        raise ELocalAccountProofError.Create('本机独立账号不唯一，请核对原账号');
      if AId <> FRoster.AccountId then
        CheckTransferHistory(AHome);
      SignerFor(AHome).Free;
      FHomeId := AId;
    end;
  end;
  if FHomeId = '' then
    raise ELocalAccountProofError.Create('未找到本机独立账号，请核对原账号');
  FLocal.WriteHomeAccount(APeer, FHomeId);
end;

{作用：核对老库的转出证明。使用位置：回填本机归属。
 实现方法：验证已完成的本机申请及原账号签名。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.CheckTransferHistory(const AHome: TAccountRoster);
var
  ARequest, ARelease: TJSONObject;
  AText: string;
begin
  AText := FLocal.LatestJoinRequest(AHome.AccountId, PAIR_OUTGOING);
  ARequest := TAccountProof.Verify(AText, FPeer.KeyText, ACCOUNT_REQUEST);
  try
    ARelease := TAccountProof.Verify(TAccountProof.Text(ARequest, 'release'), AHome.PublicKey, ACCOUNT_RELEASE);
    try
      if (TAccountProof.Id(ARelease, 'source') <> AHome.AccountId) or
        (TAccountProof.Id(ARelease, 'peer') <> GUIDToString(FPeer.Id)) then
        raise ELocalAccountProofError.Create('原本机账号转出记录不匹配');
    finally
      ARelease.Free;
    end;
  finally
    ARequest.Free;
  end;
end;

{作用：读取固定账号名称。使用位置：账号页。
 实现方法：仅使用本机标记关联的名称。写入时间：2026-12-28 02:50。}
function TNetelAccounts.HomeName: string;
begin
  Result := FLocal.AccountName(FHomeId);
end;

{作用：恢复本机主控。使用位置：已验证的撤销名单。
 实现方法：先记录撤销，再在同一事务切回原账号并更新其名单。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.RestoreHome(const ARoster: TAccountRoster);
var
  AHome: TAccountRoster;
  ASigner: TPeerIdentity;
  AOp: TOperation;
  AIndex: Integer;
begin
  if (FHomeId = FRoster.AccountId) or (ARoster.AccountId <> FRoster.AccountId) or
    (ARoster.Generation <> FRoster.Generation) or (ARoster.Revision <= FRoster.Revision) or
    (ARoster.FindDevice(GUIDToString(FPeer.Id)) >= 0) then
    raise EInvalidOpException.Create('撤销名单与当前归属不符');
  AIndex := FRoster.FindDevice(GUIDToString(FPeer.Id));
  if (AIndex < 0) or (FRoster.Devices[AIndex].Role <> ACCOUNT_DEVICE_MEMBER) then
    raise ELocalAccountProofError.Create('被撤销的设备不在原名单中');
  FJoining := True;
  FStatus := '正在恢复固定本机账号';
  AOp := Default(TOperation);
  AOp.Id := FRoster.Devices[AIndex].CertificateId;
  AOp.Peer := GUIDToString(FPeer.Id);
  AOp.Key := FPeer.KeyText;
  AOp.Data := ARoster.SignedText;
  AOp.Phase := 'restore';
  if Operation(AOp.Id).Id = '' then
    SaveOperation(AOp);
  AHome := ReadRoster(FHomeId);
  if (Length(AHome.Devices) <> 1) or (AHome.Devices[0].PeerId <> GUIDToString(FPeer.Id)) or
    (AHome.Devices[0].Role <> ACCOUNT_DEVICE_MANAGER) or (AHome.Devices[0].PublicKey <> FPeer.KeyText) then
    raise ELocalAccountProofError.Create('原本机账号无法核验，已暂停账号业务');
  ASigner := SignerFor(AHome);
  try
    AHome.Devices := nil;
    TAccountProof.Issue(AHome, ASigner, FPeer, ACCOUNT_DEVICE_MANAGER);
  finally
    ASigner.Free;
  end;
  FLocal.Transact(
    procedure
    begin
      SaveRoster(ARoster);
      SaveRoster(AHome);
      FLocal.CloseOperations('closed', 'confirm', 'begin');
      FLocal.DeleteOperation(AOp.Id, 'restore');
    end);

  FRoster := AHome;
  FJoining := False;
  FStatus := '已从 ' + ARoster.Name + ' 移除，已恢复本机账号 ' + AHome.Name;
  Inc(FChatVersion);
  ConnectionReady;
end;

{作用：固定选择的设备和双方授权。使用位置：设备操作及文件续传。
 实现方法：证书标识变化即使设备同名也不再匹配。写入时间：2026-12-28 02:50。}
function TNetelAccounts.DeviceToken(const APeer: string): string;
var
  AIndex, ALocal: Integer;
begin
  Result := '';
  if FJoining then
    Exit;
  AIndex := FRoster.FindDevice(APeer);
  ALocal := FRoster.FindDevice(GUIDToString(FPeer.Id));
  if (AIndex < 0) or (ALocal < 0) or (AIndex = ALocal) or
    (DeviceKey(FRoster, APeer) = '') or (DeviceKey(FRoster, GUIDToString(FPeer.Id)) = '') then
    Exit;
  Result := FRoster.AccountId + FRoster.Devices[ALocal].CertificateId + FRoster.Devices[AIndex].CertificateId;
end;

{作用：恢复文件发送范围。使用位置：启动。
 实现方法：一次加载业务关联，传输时不逐块查询。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.LoadFileRules;
begin
  for var AStoredRow in FLocal.FileTargets do
  begin
    FFileRules.Add(AStoredRow.Transfer, AStoredRow.Account +
      AStoredRow.SenderCert + AStoredRow.TargetCert);
  end;
end;

{作用：登记账号文件任务。使用位置：设备发送。
 实现方法：先核对用户选择时的范围再持久化。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.BindFile(const AId, APeer, AToken: string);
begin
  if (AToken = '') or (AToken <> DeviceToken(APeer)) then
    raise EInvalidOpException.Create('设备归属已变化，请重新选择');
  FLocal.WriteFileTarget(AId, FRoster.AccountId, Copy(AToken, 39, 38), Copy(AToken, 77, 38));
  FFileRules.Add(AId, AToken);
end;

{作用：复查发送授权。使用位置：文件任务调度。
 实现方法：普通文件任务不参与账号判断。写入时间：2026-12-28 02:50。}
function TNetelAccounts.FileAllowed(const AId, APeer: string): Boolean;
var
  AToken: string;
begin
  Result := not FFileRules.TryGetValue(AId, AToken) or (AToken = DeviceToken(APeer));
end;

{作用：识别本账号文件。使用位置：文件发送准备阶段。
 实现方法：用本地任务编号检查授权索引。写入时间：2026-12-28 03:12。}
function TNetelAccounts.IsDeviceTransfer(const AId: string): Boolean;
begin
  Result := FFileRules.ContainsKey(AId);
end;

{作用：读取本账号有效设备公钥。使用位置：已经认证的设备操作。
 实现方法：直接核对已验签的当前名单，不查询其他账号。写入时间：2026-12-28 03:12。}
function TNetelAccounts.ActiveDeviceKey(const APeer: string): string;
begin
  Result := DeviceKey(FRoster, APeer);
end;

{作用：读取在线事务。使用位置：控制消息处理。
 实现方法：按操作编号取回不可变的对端身份和签名材料。写入时间：2026-12-28 02:50。}
function TNetelAccounts.Operation(const AId: string): TOperation;
begin
  Result := Default(TOperation);
  var ARows := FLocal.Operation(AId);
  if Length(ARows) = 0 then
    Exit;
  var AStoredRow := ARows[0];
  Result.Id := AId;
  Result.Peer := AStoredRow.Peer;
  Result.Key := AStoredRow.Key;
  Result.Phase := AStoredRow.Phase;
  Result.Expires := AStoredRow.Expires;
  Result.Data := AStoredRow.Payload;
end;

{作用：读取在途控制任务。使用位置：启动和重试。
 实现方法：排除终态，收发双方按同一事务编号重放结果。写入时间：2026-12-28 02:50。}
function TNetelAccounts.Operations: TArray<TOperation>;
begin
  Result := nil;
  for var AStoredRow in FLocal.PendingOperations do
  begin
    Result := Result + [Operation(AStoredRow)];
  end;
end;

{作用：持久化配对阶段。使用位置：账号控制入口。
 实现方法：更新后唤醒通讯线程下一次投递。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.SaveOperation(const AOp: TOperation);
begin
  FLocal.StoreOperation(AOp.Id, AOp.Peer, AOp.Key, AOp.Phase, AOp.Expires, AOp.Data);
  FNextControl := 0;
end;

{作用：发起在线邀请。使用位置：主控设备列表。
 实现方法：限定对端固定公钥、事务和有效期。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.InviteOnline(const APeer, AKey: string);
var
  AOp: TOperation;
  AObject: TJSONObject;
begin
  if (AKey = '') or (TrustedKey(APeer) <> AKey) then
    raise EInvalidOpException.Create('请先完成设备公钥认证');
  for AOp in Operations do
    if (AOp.Phase = 'invite') or (AOp.Phase = 'approve') or (AOp.Phase = 'begin') or
      (AOp.Phase = 'pending') then
      raise EInvalidOpException.Create('已有设备正在配对，请先完成或取消');
  AOp := Default(TOperation);
  AOp.Data := CreateInvitation(APeer);
  AObject := TAccountProof.ReadEnvelope(AOp.Data);
  try
    AOp.Id := TAccountProof.Id(AObject, 'id');
    AOp.Expires := TAccountProof.Number(AObject, 'expires');
  finally
    AObject.Free;
  end;
  AOp.Peer := APeer;
  AOp.Key := AKey;
  AOp.Phase := 'invite';
  SaveOperation(AOp);
  FOutgoing := AOp.Id;
  FStatus := '等待对方同意';
end;

{作用：接受、拒绝或撤回。使用位置：待处理邀请卡。
 实现方法：仅推进用户当前看到的操作。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.DecideOnline(const AId: string; AAccept: Boolean);
var
  AOp: TOperation;
  AInvite: TAccountInvitation;
begin
  AOp := Operation(AId);
  if (AOp.Id = '') or (AOp.Key <> TrustedKey(AOp.Peer)) then
    raise EInvalidOpException.Create('邀请已失效或设备身份已变化');
  if not AAccept and ((AOp.Phase = 'invite') or (AOp.Phase = 'approve')) then
  begin
    RevokeDevice(AOp.Peer);
    Exit;
  end;
  if (AOp.Phase <> 'pending') or (AId <> FPendingId) then
    raise EInvalidOpException.Create('邀请状态已改变');
  if AAccept then
  begin
    AInvite := InspectInvitation(AOp.Data);
    if (AInvite.Id <> AId) or (AInvite.Manager <> AOp.Peer) or not IsManager or
      (FRoster.AccountId <> FHomeId) or HasPendingApproval then
      raise EInvalidOpException.Create('本机不能转出或邀请已变化');
    AcceptInvitation(AOp.Data);
    AOp.Phase := 'begin';
    FStatus := '正在加入 ' + AInvite.AccountName;
  end
  else
  begin
    AOp.Phase := 'reject';
    FStatus := '已拒绝邀请';
  end;
  SaveOperation(AOp);
  FPendingId := '';
  FPendingNote := '';
end;

{作用：发送配对材料。使用位置：账号业务通知。
 实现方法：仅分片已签署的 ASCII 对象，保留原始签名。写入时间：2026-12-28 02:50。}
function SendControl(const ASend: TAccountTransport; const APeer, AKey, AId, AMethod, AStep, AData: string): Boolean;
var
  AIndex, ACount: Integer;
  ADigest, APart: string;
begin
  Result := False;
  if not ASend(APeer, AKey, '') then
    Exit;
  ACount := 1 + (Length(AData) - 1) div CHUNK_SIZE;
  ADigest := THashSHA2.GetHashString(AData);
  for AIndex := 1 to ACount do
  begin
    APart := Copy(AData, (AIndex - 1) * CHUNK_SIZE + 1, CHUNK_SIZE);
    if not ASend(APeer, AKey, '{"jsonrpc":"2.0","method":"' + AMethod + '","params":{"v":"1","id":"' +
      AId + '","step":"' + AStep + '","index":"' + IntToStr(AIndex) + '","count":"' + IntToStr(ACount) +
      '","digest":"' + ADigest + '","data":"' + APart + '"}}') then
      Exit;
  end;
  Result := True;
end;

{作用：分片发送超限账号 RPC。使用位置：应用层认证发送入口。
 实现方法：原始 UTF-8 一次编码，沿用配对分片和完整性校验，不切分签名对象。写入时间：2026-12-29 01:24。}
function TNetelAccounts.SendParts(const APeer, AKey, AText: string; const ASend: TAccountTransport): Boolean;
var
  AId: TGUID;
  AData: string;
begin
  Result := False;
  if (TEncoding.UTF8.GetByteCount(AText) > MAX_PART_BYTES * 3 div 4) or
    not AText.StartsWith('{"jsonrpc":"2.0","method":"Account') then
    Exit;
  CreateGUID(AId);
  AData := TNetEncoding.Base64String.EncodeBytesToString(TEncoding.UTF8.GetBytes(AText));
  Result := SendControl(ASend, APeer, AKey, GUIDToString(AId), PART_RPC, 'rpc', AData);
end;

{作用：安全重组控制消息。使用位置：认证会话分派。
 实现方法：每个来源只允许一个顺序对象并限制长度、数量和超时。写入时间：2026-12-28 02:50。}
function TNetelAccounts.HandleControl(const APeer, AKey, AText: string; const ASend: TAccountTransport): string;
var
  AValue: TJSONValue;
  AObject: TJSONObject;
  AId, AStep, AMethod, APart, ADigest, ATag, AExpired: string;
  AIndex, ACount: Int64;
  AFragment: TFragment;
  ALimit: Integer;
begin
  Result := '';
  if (AKey = '') or (AKey <> TrustedKey(APeer)) then
    Exit;
  AValue := TJSONObject.ParseJSONValue(AText);
  try
    if not (AValue is TJSONObject) then
      Exit;
    AMethod := TAccountProof.Text(TJSONObject(AValue), 'method');
    if not (TJSONObject(AValue).GetValue('params') is TJSONObject) then
      Exit;
    AObject := TJSONObject(AValue).GetValue('params') as TJSONObject;
    if TAccountProof.Text(AObject, 'v') <> '1' then
      Exit;
    AId := TAccountProof.Id(AObject, 'id');
    AStep := TAccountProof.Text(AObject, 'step');
    AIndex := TAccountProof.Number(AObject, 'index');
    ACount := TAccountProof.Number(AObject, 'count');
    APart := TAccountProof.Text(AObject, 'data');
    ADigest := TAccountProof.Text(AObject, 'digest');
    ALimit := ACCOUNT_MAX_FILE_BYTES;
    if (AMethod = PART_RPC) and (AStep = 'rpc') then
      ALimit := MAX_PART_BYTES;
    if (AIndex < 1) or (AIndex > ACount) or (ACount > (ALimit + CHUNK_SIZE - 1) div CHUNK_SIZE) or
      (Length(APart) > CHUNK_SIZE) or
      (Length(ADigest) <> 64) or (Length(AStep) > 16) or (Length(AMethod) > 32) then
      Exit;
    ATag := AId + ':' + AMethod + ':' + AStep + ':' + AKey;
    if AIndex = 1 then
    begin
      AFragment := Default(TFragment);
      AFragment.Id := ATag;
      AFragment.Next := 1;
      AFragment.Count := ACount;
      AFragment.Digest := ADigest;
      AFragment.UntilTick := GetTickCount64 + 30000;
    end
    else if not FFragments.TryGetValue(APeer, AFragment) then
      Exit;
    if (AFragment.Id <> ATag) or (AFragment.Next <> AIndex) or (AFragment.Count <> ACount) or
      (AFragment.Digest <> ADigest) or (GetTickCount64 > AFragment.UntilTick) or
      (Length(AFragment.Data) + Length(APart) > ALimit) then
      Exit;
    AFragment.Data := AFragment.Data + APart;
    if AIndex < ACount then
    begin
      if FFragments.Count >= 32 then
        for AExpired in FFragments.Keys.ToArray do
          if FFragments[AExpired].UntilTick < GetTickCount64 then
            FFragments.Remove(AExpired);
      Inc(AFragment.Next);
      if (FFragments.Count < 32) or FFragments.ContainsKey(APeer) then
        FFragments.AddOrSetValue(APeer, AFragment);
      Exit;
    end;
    FFragments.Remove(APeer);
    if ADigest <> THashSHA2.GetHashString(AFragment.Data) then
      Exit;
    if (AMethod = PART_RPC) and (AStep = 'rpc') then
      Result := TEncoding.UTF8.GetString(TNetEncoding.Base64String.DecodeStringToBytes(AFragment.Data))
    else
      ProcessControl(APeer, AKey, AId, AMethod, AStep, AFragment.Data, ASend);
  finally
    AValue.Free;
  end;
end;

{作用：记录签名撤销。使用位置：主控撤销事务。
 实现方法：保留被撤销的证书编号与公钥，脱离成员表重试。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.QueueRevoke(const ARoster: TAccountRoster; const ADevice: TAccountDevice;
  ASigner: TPeerIdentity);
var
  AOp: TOperation;
  AId: TGUID;
  AObject: TJSONObject;
begin
  CreateGUID(AId);
  AOp := Default(TOperation);
  AOp.Id := GUIDToString(AId);
  AOp.Peer := ADevice.PeerId;
  AOp.Key := ADevice.PublicKey;
  AOp.Phase := 'revoke';
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', REVOKE_KIND);
    AObject.AddPair('id', AOp.Id);
    AObject.AddPair('peer', AOp.Peer);
    AObject.AddPair('cert', ADevice.CertificateId);
    AObject.AddPair('account', ARoster.AccountId);
    AObject.AddPair('roster', ARoster.SignedText);
    AOp.Data := TAccountProof.Sign(AObject, ASigner);
  finally
    AObject.Free;
  end;
  SaveOperation(AOp);
end;

{作用：应用撤销并回执。使用位置：已认证的管理设备通知。
 实现方法：验明固定账号签名、当前证书和名单版本，只恢复一次。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.ApplyRevoke(const APeer, AKey, AId, AData: string; const ASend: TAccountTransport);
var
  AObject: TJSONObject;
  AAccount, ACert, AReceipt, ALocal: string;
  AOld, ANew: TAccountRoster;
  AIndex: Integer;
begin
  ALocal := GUIDToString(FPeer.Id);
  AObject := TAccountProof.ReadEnvelope(AData);
  try
    AAccount := TAccountProof.Id(AObject, 'account');
  finally
    AObject.Free;
  end;
  AOld := ReadRoster(AAccount);
  if AOld.AccountId = '' then
    Exit;
  AObject := TAccountProof.Verify(AData, AOld.PublicKey, REVOKE_KIND);
  try
    if (TAccountProof.Id(AObject, 'id') <> AId) or (TAccountProof.Id(AObject, 'peer') <> ALocal) then
      Exit;
    ACert := TAccountProof.Id(AObject, 'cert');
    ANew := TAccountProof.ReadRoster(TAccountProof.Text(AObject, 'roster'), AOld.PublicKey);
    AIndex := ANew.FindDevice(APeer);
    if (ANew.AccountId <> AAccount) or (ANew.Generation <> AOld.Generation) or (AIndex < 0) or
      (ANew.Devices[AIndex].Role <> ACCOUNT_DEVICE_MANAGER) or (ANew.Devices[AIndex].PublicKey <> AKey) or
      (ANew.FindDevice(ALocal) >= 0) then
      Exit;
    AIndex := AOld.FindDevice(ALocal);
    if (AAccount = FRoster.AccountId) and (AIndex >= 0) and
      (AOld.Devices[AIndex].CertificateId = ACert) then
    begin
      if (ANew.Revision <= AOld.Revision) or (ANew.ExpiresAt <= TAccountProof.UtcNow) then
        Exit;
      RestoreHome(ANew);
    end
    else if AOld.Revision < ANew.Revision then
      Exit;
  finally
    AObject.Free;
  end;
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACK_KIND);
    AObject.AddPair('id', AId);
    AObject.AddPair('digest', THashSHA2.GetHashString(AData));
    AReceipt := TAccountProof.Sign(AObject, FDeviceKey);
  finally
    AObject.Free;
  end;
  SendControl(ASend, APeer, AKey, AId, ACK_RPC, 'ack', AReceipt);
end;

{作用：分派配对阶段。使用位置：在线控制消息。
 实现方法：只接受当前事务指定方向，自动复用原签名与落库流程。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.ProcessControl(const APeer, AKey, AId, AMethod, AStep, AData: string;
  const ASend: TAccountTransport);
var
  AOp, ARow: TOperation;
  AInvite: TAccountInvitation;
  AObject: TJSONObject;
  ADevice: TPeerPublicIdentity;
  APair: TPairing;
  AName: string;
begin
  if AMethod = REVOKE_RPC then
  begin
    ApplyRevoke(APeer, AKey, AId, AData, ASend);
    Exit;
  end;
  AOp := Operation(AId);
  if (AOp.Id <> '') and ((AOp.Peer <> APeer) or (AOp.Key <> AKey)) then
    Exit;
  if AMethod = INVITE_RPC then
  begin
    if AOp.Id <> '' then
    begin
      if AOp.Phase = 'closed' then
        SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'reject', '');
      Exit;
    end;
    AInvite := InspectInvitation(AData);
    if (AInvite.Id <> AId) or (AInvite.Manager <> APeer) then
      Exit;
    if not IsManager or (Length(FRoster.Devices) <> 1) or (FRoster.AccountId <> FHomeId) or
      (FPendingId <> '') or (FOutgoing <> '') or FJoining or HasPendingApproval then
    begin
      SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'busy', '');
      Exit;
    end;
    for ARow in Operations do
      if (ARow.Phase = 'begin') or (ARow.Phase = 'pending') or (ARow.Phase = 'invite') then
      begin
        SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'busy', '');
        Exit;
      end;
    AOp.Id := AId;
    AOp.Peer := APeer;
    AOp.Key := AKey;
    AOp.Data := AData;
    AOp.Phase := 'pending';
    AObject := TAccountProof.ReadEnvelope(AData);
    try
      AOp.Expires := TAccountProof.Number(AObject, 'expires');
    finally
      AObject.Free;
    end;
    SaveOperation(AOp);
    FPendingId := AId;
    AName := FLocal.PeerName(APeer);
    FPendingNote := AName + ' (' + Copy(APeer, 30, 8) + ') 邀请本机从 ' + FRoster.Name +
      ' 加入 ' + AInvite.AccountName;
    SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'pending', '');
    Exit;
  end;
  if AOp.Id = '' then
    Exit;
  if (AMethod = ACK_RPC) and (AOp.Phase = 'revoke') then
  begin
    AObject := TAccountProof.Verify(AData, AKey, ACK_KIND);
    try
      if (TAccountProof.Id(AObject, 'id') <> AId) or
        (TAccountProof.Text(AObject, 'digest') <> THashSHA2.GetHashString(AOp.Data)) then
        Exit;
    finally
      AObject.Free;
    end;
    AOp.Phase := 'acked';
    SaveOperation(AOp);
    FStatus := '已撤销 · 对方已同步';
    Exit;
  end;
  if (AMethod = BEGIN_RPC) and (AOp.Phase = 'invite') and (AOp.Expires > TAccountProof.UtcNow) then
  begin
    AObject := TAccountProof.Verify(AOp.Data, FPeer.KeyText, ACCOUNT_INVITATION);
    try
      if TAccountProof.Text(AObject, 'roster') <> FRoster.SignedText then
        raise EInvalidOpException.Create('邀请签发后名单发生变化');
    finally
      AObject.Free;
    end;
    AObject := ReadRequest(AData, ADevice);
    try
      if (TAccountProof.Id(AObject, 'pair') <> AId) or (GUIDToString(ADevice.Id) <> APeer) then
        Exit;
    finally
      AObject.Free;
    end;
    Approve(AData, AKey);
    AOp.Phase := 'approve';
    SaveOperation(AOp);
    FStatus := '已签发，等待设备确认';
    Exit;
  end;
  if (AMethod = RESULT_RPC) and (AStep = 'approval') and (AOp.Phase = 'begin') and
    (AOp.Expires > TAccountProof.UtcNow) then
  begin
    AObject := TAccountProof.ReadEnvelope(AOp.Data);
    try
      AName := TAccountProof.Text(AObject, 'accountKey');
    finally
      AObject.Free;
    end;
    AObject := TAccountProof.Verify(AData, AKey, ACCOUNT_APPROVAL);
    try
      if (TAccountProof.Id(AObject, 'pair') <> AId) or
        (TAccountProof.Text(AObject, 'publicKey') <> AName) then
        Exit;
    finally
      AObject.Free;
    end;
    Join(AData);
    FJoining := True;
    AOp.Phase := 'confirm';
    SaveOperation(AOp);
    FStatus := '正在同步账号';
    Exit;
  end;
  if (AMethod = CONFIRM_RPC) and ((AOp.Phase = 'approve') or (AOp.Phase = 'active')) then
  begin
    APair := ReadPairing(AId);
    if AOp.Phase = 'approve' then
    begin
      if AOp.Expires <= TAccountProof.UtcNow then
      begin
        RevokeDevice(AOp.Peer);
        Exit;
      end;
      AObject := TAccountProof.ReadEnvelope(AData);
      try
        if TAccountProof.Id(AObject, 'pair') <> AId then
          Exit;
      finally
        AObject.Free;
      end;
      Confirm(AData);
      AOp.Phase := 'active';
      SaveOperation(AOp);
      FOutgoing := '';
      FStatus := '设备已加入';
    end
    else if APair.Receipt <> AData then
      Exit;
    SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'active', THashSHA2.GetHashString(AData));
    Exit;
  end;
  if AMethod <> RESULT_RPC then
    Exit;
  if (AStep = 'active') and (AOp.Phase = 'confirm') then
  begin
    APair := ReadPairing(AId);
    if (APair.Receipt = '') or (AData <> THashSHA2.GetHashString(APair.Receipt)) then
      Exit;
    AOp.Phase := 'closed';
    SaveOperation(AOp);
    FJoining := False;
    FStatus := '已加入 ' + FRoster.Name;
    ConnectionReady;
  end
  else if ((AStep = 'reject') or (AStep = 'busy')) and (AOp.Phase = 'invite') then
  begin
    AOp.Phase := 'closed';
    SaveOperation(AOp);
    FOutgoing := '';
    FStatus := '对方已拒绝或不满足加入条件';
    SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'closed', '');
  end
  else if (AStep = 'cancel') and ((AOp.Phase = 'pending') or (AOp.Phase = 'begin')) then
  begin
    AOp.Phase := 'closed';
    SaveOperation(AOp);
    FPendingId := '';
    FPendingNote := '';
    FStatus := '主控已撤回邀请';
    SendControl(ASend, APeer, AKey, AId, RESULT_RPC, 'closed', '');
  end
  else if (AStep = 'closed') and ((AOp.Phase = 'reject') or (AOp.Phase = 'cancel')) then
  begin
    AOp.Phase := 'closed';
    SaveOperation(AOp);
  end;
end;

{作用：重试未结束的操作。使用位置：应用通讯循环。
 实现方法：按数据库阶段恢复，发送失败等待重连。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.PumpControl(ANow: UInt64; const ASend: TAccountTransport);
var
  ARow, AOp: TOperation;
  APair: TPairing;
  AInvite: TAccountInvitation;
  ATime: Int64;
begin
  if ANow < FNextControl then
    Exit;
  FNextControl := ANow + 5000;
  ATime := TAccountProof.UtcNow;
  for ARow in Operations do
  try
    AOp := ARow;
    if AOp.Phase = 'restore' then
    begin
      RestoreHome(TAccountProof.ReadRoster(AOp.Data, FRoster.PublicKey));
      Continue;
    end;
    if AOp.Phase = 'revoke' then
    begin
      if FStatus = '' then
        FStatus := '已撤销 · 待对方同步';
      SendControl(ASend, AOp.Peer, AOp.Key, AOp.Id, REVOKE_RPC, 'revoke', AOp.Data);
      Continue;
    end;
    APair := ReadPairing(AOp.Id);
    if (AOp.Phase = 'pending') and (APair.Request <> '') then
    begin
      AOp.Phase := 'begin';
      FPendingId := '';
      FPendingNote := '';
      SaveOperation(AOp);
    end;
    if (AOp.Phase = 'invite') and (APair.Approval <> '') then
    begin
      AOp.Phase := 'approve';
      SaveOperation(AOp);
    end;
    if (AOp.Phase = 'begin') and (APair.Receipt <> '') then
    begin
      AOp.Phase := 'confirm';
      SaveOperation(AOp);
    end;
    if (AOp.Phase = 'approve') and (APair.Receipt <> '') then
    begin
      AOp.Phase := 'active';
      SaveOperation(AOp);
      FOutgoing := '';
      Continue;
    end;
    if (AOp.Expires <= ATime) and (AOp.Phase <> 'confirm') then
    begin
      if AOp.Phase = 'approve' then
        RevokeDevice(AOp.Peer)
      else
      begin
        AOp.Phase := 'closed';
        SaveOperation(AOp);
        if FPendingId = AOp.Id then
        begin
          FPendingId := '';
          FPendingNote := '';
        end;
        if FOutgoing = AOp.Id then
          FOutgoing := '';
        FStatus := '邀请已结束';
      end;
      Continue;
    end;
    if AOp.Phase = 'invite' then
    begin
      FOutgoing := AOp.Id;
      if FStatus = '' then
        FStatus := '等待对方同意';
      SendControl(ASend, AOp.Peer, AOp.Key, AOp.Id, INVITE_RPC, 'invite', AOp.Data);
    end
    else if AOp.Phase = 'pending' then
    begin
      if FPendingId = '' then
      begin
        AInvite := InspectInvitation(AOp.Data);
        FPendingId := AOp.Id;
        FPendingNote := AOp.Peer + ' 邀请本机加入 ' + AInvite.AccountName;
      end;
    end
    else if AOp.Phase = 'begin' then
      SendControl(ASend, AOp.Peer, AOp.Key, AOp.Id, BEGIN_RPC, 'begin', APair.Request)
    else if AOp.Phase = 'approve' then
    begin
      FOutgoing := AOp.Id;
      SendControl(ASend, AOp.Peer, AOp.Key, AOp.Id, RESULT_RPC, 'approval', APair.Approval);
    end
    else if AOp.Phase = 'confirm' then
    begin
      FJoining := True;
      SendControl(ASend, AOp.Peer, AOp.Key, AOp.Id, CONFIRM_RPC, 'confirm', APair.Receipt);
    end
    else if (AOp.Phase = 'reject') or (AOp.Phase = 'cancel') then
      SendControl(ASend, AOp.Peer, AOp.Key, AOp.Id, RESULT_RPC, AOp.Phase, '');
  except
    on AError: Exception do
      FStatus := '设备同步失败：' + AError.Message;
  end;
end;

{$ENDREGION}

end.
