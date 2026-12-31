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

{$I Netel.AccountChat.inc}
{$I Netel.AccountFriends.inc}
{$I Netel.AccessGroups.inc}
{$I Netel.AccountDelivery.inc}
{$I Netel.AccountInvite.inc}
{$I Netel.AccountRecovery.inc}
{$I Netel.AccountGroup.inc}
{$I Netel.AccountOnline.inc}

end.
