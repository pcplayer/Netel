unit P2P.ChatService;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Chat.Intf, P2P.Storage.Intf,
  P2P.Connection.Intf, P2P.Session.Intf, P2P.Comm.Intf, P2P.Board.Data;

type
  TSessionFriendConfirmed = procedure(const APeerId: string) of object;

  TChatService = class(TInterfacedObject, IChatService, ISessionApplication, ICommReceiver)
  private type
    TPendingBoard = record
      PeerId, ChatId: string;
      Payload: TBytes;
      Expires: UInt64;
    end;
    TPendingChatWrite = record
      ChatId: string;
      Message: TChatMessage;
      Data: ICommData;
    end;
  private
    FBoardQueue: TQueue<TPendingBoard>;
    FChatWrites: TQueue<TPendingChatWrite>;
    FNextChatWrite, FNextChatWriteReport: UInt64;
    FBoardQueuedBytes: Int64;
    FIncomingBoardHandler: TIncomingBoardHandler;
    FId: string;
    FVersion: UInt64;
    FIncomingChatHandler: TIncomingChatHandler;
    FGroupJoinedHandler: TGroupJoinedHandler;
    FLastSync: UInt64;
    FContacts: TDictionary<string, TContact>;
    FFriends: TDictionary<string, TFriendRequest>;
    FProfilePeers: TDictionary<string, Byte>;
    FFriendProfiles: TDictionary<string, TFriendProfile>;
    FProfileSnapshot: TArray<TFriendProfile>;
    FProfileVersion: UInt64;
    FLocalProfileText: string;
    FOnFriendConfirmed: TSessionFriendConfirmed;
    FOnPeerOffline: TSessionFriendConfirmed;
    FChats: TDictionary<string, TChatInfo>;
    FLastMessages: TDictionary<string, TChatMessage>;
    FStore: IChatStore;
    FSessions: ISessionManager;
    FPool: ICommDataPool;
    FOutbound: ICommSender;
    procedure PumpBoard;
    function BoardPeerOnline(const APeerId: string): Boolean;
    procedure Submit(const APeerId, AChatId: string; AIsGroup: Boolean;
      const APayload: TBytes; ARequiresStable: Boolean = False);
    function ReceiveMessage(const AData: ICommData; out AWaitingForStore: Boolean): Boolean;
    function TryStoreIncoming(const AWrite: TPendingChatWrite): Boolean;
    function AllowsIncoming(const AChatId, APeerId: string): Boolean;
    procedure RetryChatWrites;
    procedure ReceiveGroup(const APeerId: string; const APayload: TBytes);
    procedure Restore;
    procedure SaveContact(const AChanged: TContact);
    function AttachmentChat(const AChatId, ADraftPeer: string; out ANewChat: Boolean): TChatInfo;
    function SendChatMessage(const AChat: TChatInfo; AMessage: TChatMessage;
      ANewChat: Boolean): Integer;
    function DirectInfo(const APeerId: string): TChatInfo;
    procedure SaveChat(const AChanged: TChatInfo; ADeleteHistory: Boolean = False);
    procedure SyncGroups;
    procedure SyncFriends;
    procedure SendFriendState(const ARequest: TFriendRequest; ADecision: Integer);
    procedure ReceiveFriend(const APeerId: string; const APayload: TBytes);
    procedure SaveFriend(const ARequest: TFriendRequest);
    procedure RestoreFriends;
    function OwnedGroup(const AChatId: string): TChatInfo;
  public
    constructor Create(const AId: string; const AStore: IChatStore;
      const ASessions: ISessionManager);
    destructor Destroy; override;
    procedure Pump;
    procedure AllowProfilePeer(const APeerId: string);
    procedure SetLocalProfile(const AName, ASlogan, AEncoded: string; ASave: Boolean);
    function IsProfilePeer(const APeerId: string): Boolean;
    function ReadLocalProfileFor(const APeerId: string): string;
    function ReceiveProfile(const APeerId, AText: string): Boolean;
    property OnFriendConfirmed: TSessionFriendConfirmed write FOnFriendConfirmed;
    property OnPeerOffline: TSessionFriendConfirmed write FOnPeerOffline;
    function FriendProfiles: TArray<TFriendProfile>;
    property ProfileVersion: UInt64 read FProfileVersion;
    procedure SetIncomingBoardHandler(AHandler: TIncomingBoardHandler);
    procedure SendBoard(const AChatId, ADraftPeer: string;
      const AOperations: TArray<TBoardOperation>);
    procedure SetIncomingChatHandler(AHandler: TIncomingChatHandler);
    procedure SetGroupJoinedHandler(AHandler: TGroupJoinedHandler);
    function LocalId: string;
    function Version: UInt64;
    function Contacts: TArray<TContact>;
    function FriendRequests: TArray<TFriendRequest>;
    function OfflineFriendSyncPeers: TArray<string>;
    procedure RequestFriend(const APeerId, AMessage: string);
    procedure DecideFriend(const AId: string; AAccept: Boolean);
    procedure RemoveFriend(const APeerId: string);
    function Chats: TArray<TChatInfo>;
    function OpenDirect(const APeerId: string): string;
    procedure ToggleChatPin(const AChatId: string);
    procedure DeleteChat(const AChatId: string);
    function CreateGroup(const ATitle: string): string;
    procedure RenameGroup(const AChatId, ATitle: string);
    procedure Invite(const AChatId, APeerId: string);
    procedure RemoveMember(const AChatId, APeerId: string);
    procedure LeaveGroup(const AChatId: string);
    function SendDirectText(const APeerId, AText: string): Integer;
    function SendText(const AChatId, AText: string): Integer;
    function SendImage(const AChatId, ADraftPeer: string; const AImage: TBytes): Integer;
    function ReadImage(const AChatId: string; ASequence: Int64): TBytes;
    function SendVoice(const AChatId, ADraftPeer: string; const AVoice: TBytes): Integer;
    function ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
    function History(const AChatId: string; ABefore: Int64;
      ALimit: Integer): TArray<TChatMessage>;
    procedure PeerChanged(const APeer: TContact);
    function OpenChat(const APeerId, AChatId: string; AIsGroup: Boolean): Boolean;
    function GetReceiveInPin: ICommReceiver;
    property ReceiveInPin: ICommReceiver read GetReceiveInPin;
    property SendOutPin: ICommSender write FOutbound;
    property DataPool: ICommDataPool write FPool;
    procedure Receive(const AData: ICommData);
  end;

function DecodeFriendProfile(const AId, AText: string; out AProfile: TFriendProfile): Boolean;

implementation

uses
  System.JSON, System.NetEncoding, Winapi.Windows, P2P.Json, P2P.Protocol, P2P.DirectChatSession, P2P.GroupChatSession;

const
  GroupSyncInterval = 1500;
  // 队列及入站画板回调仅由通讯所有者线程访问。
  BOARD_QUEUE_MAX_BYTES = 64 * 1024 * 1024;
  BOARD_QUEUE_MAX_OPERATIONS = 16384;
  BOARD_SEND_TIMEOUT_MS = 30000;
  BOARD_PUMP_BUDGET = 32;
  CHAT_WRITE_LIMIT = 64;
  CHAT_WRITE_BATCH = 8;
  CHAT_WRITE_RETRY_MS = 250;
  CHAT_WRITE_REPORT_MS = 5000;
  FriendPending = 0;
  FriendApproved = 1;
  FriendRejected = 2;
  FriendAcknowledged = 3;
  FriendMessageMaxBytes = 240;

{ Purpose: Expose the chat receive input. Usage: Application wiring.
  Method: Return the service's existing receiver interface. }
function TChatService.GetReceiveInPin: ICommReceiver;
begin
  Result := Self;
end;

{ Purpose: Submit outgoing data. Usage: Accepted text and group state.
  Method: Fill a pool object and pass it to the adjacent sender. }
procedure TChatService.Submit(const APeerId, AChatId: string; AIsGroup: Boolean;
  const APayload: TBytes; ARequiresStable: Boolean);
var
  AData: ICommData;
  AContext: TCommContext;
begin
  AData := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := APeerId;
  AContext.ChatId := AChatId;
  AContext.IsGroup := AIsGroup;
  AData.Context := AContext;
  AData.SharePayload(APayload);
  AData.RequiresStable := ARequiresStable;
  FOutbound.Send(AData);
end;

{ Purpose: Deliver received business data. Usage: The adjacent data node.
  Method: Route session-zero group state or text for a bound chat. }
procedure TChatService.Receive(const AData: ICommData);
var
  AContext: TCommContext;
  APayload: TBytes;
  AWaitingForStore: Boolean;
begin
  AContext := AData.Context;
  if AContext.ChatId = '' then
  begin
    APayload := AData.CopyPayload;
    if (Length(APayload) > 0) and (APayload[0] = Byte(Ord(FriendStateCommand))) then
      ReceiveFriend(AContext.PeerId, APayload)
    else if (Length(APayload) = 0) or (APayload[0] <> Byte(Ord(FriendProfileCommand))) then
      ReceiveGroup(AContext.PeerId, APayload);
  end
  else
  begin
    AWaitingForStore := False;
    try
      AData.DeliveryAccepted := ReceiveMessage(AData, AWaitingForStore);
    finally
      if not AWaitingForStore and AData.ReceivePending then
        AData.SetReceivePending(False);
    end;
  end;
end;

{ Purpose: Open chat state. Usage: Application composition.
  Method: Restore contacts and sessions from the configured store. }
constructor TChatService.Create(const AId: string; const AStore: IChatStore;
  const ASessions: ISessionManager);
begin
  inherited Create;
  FId := AId;
  FStore := AStore;
  FSessions := ASessions;
  FContacts := TDictionary<string, TContact>.Create;
  FChats := TDictionary<string, TChatInfo>.Create;
  FLastMessages := TDictionary<string, TChatMessage>.Create;
  FFriends := TDictionary<string, TFriendRequest>.Create;
  FProfilePeers := TDictionary<string, Byte>.Create;
  FFriendProfiles := TDictionary<string, TFriendProfile>.Create;
  FBoardQueue := TQueue<TPendingBoard>.Create;
  FChatWrites := TQueue<TPendingChatWrite>.Create;
  Restore;
  RestoreFriends;
end;

{ Purpose: Release local state. Usage: Shutdown after the event loop stops.
  Method: Free dictionaries and let managed references finalize. }
destructor TChatService.Destroy;
begin
  FBoardQueue.Free;
  FChatWrites.Free;
  FFriendProfiles.Free;
  FProfilePeers.Free;
  FFriends.Free;
  FLastMessages.Free;
  FChats.Free;
  FContacts.Free;
  inherited Destroy;
end;

{ Purpose: Restore persistent metadata. Usage: Application startup.
  Method: Rebuild offline contacts and read each saved session snapshot. }
procedure TChatService.Restore;
var
  ARoot: TJSONObject;
  AItems: TJSONArray;
  AItem: TJSONValue;
  AContact: TContact;
  AChat: TChatInfo;
  APort: Integer;
begin
  ARoot := ParseObject(FStore.ReadState('contacts'));
  if ARoot <> nil then
  try
    if ARoot.TryGetValue<TJSONArray>('items', AItems) then
      for AItem in AItems do
      begin
        AContact := Default(TContact);
        if AItem.TryGetValue<string>('id', AContact.Id) and ValidId(AContact.Id) and
          AItem.TryGetValue<string>('name', AContact.Name) and
          AItem.TryGetValue<string>('ip', AContact.Endpoint.IP) and
          AItem.TryGetValue<Integer>('port', APort) and (APort > 0) and (APort <= High(Word)) then
        begin
          AContact.Endpoint.Port := APort;
          FContacts.AddOrSetValue(AContact.Id, AContact);
        end;
      end;
  finally
    ARoot.Free;
  end;
  ARoot := ParseObject(FStore.ReadState('chats'));
  if ARoot <> nil then
  try
    if ARoot.TryGetValue<TJSONArray>('items', AItems) then
      for AItem in AItems do
        if (AItem is TJSONObject) and TGroupChatSession.Decode(TJSONObject(AItem), AChat) then
          FChats.AddOrSetValue(AChat.Id, AChat);
  finally
    ARoot.Free;
  end;
end;

{ Purpose: Store contact metadata. Usage: A connection identifies a Peer.
  Method: Save only long-lived fields and keep online state in memory. }
procedure TChatService.SaveContact(const AChanged: TContact);
var
  ARoot, AItem: TJSONObject;
  AItems: TJSONArray;
  AContact: TContact;
  ASnapshot: TArray<TContact>;
begin
  ASnapshot := [AChanged];
  for AContact in FContacts.Values do
    if AContact.Id <> AChanged.Id then
      ASnapshot := ASnapshot + [AContact];
  ARoot := TJSONObject.Create;
  try
    AItems := TJSONArray.Create;
    ARoot.AddPair('items', AItems);
    for AContact in ASnapshot do
    begin
      AItem := TJSONObject.Create;
      AItems.Add(AItem);
      AItem.AddPair('id', AContact.Id);
      AItem.AddPair('name', AContact.Name);
      AItem.AddPair('ip', AContact.Endpoint.IP);
      AItem.AddPair('port', TJSONNumber.Create(AContact.Endpoint.Port));
    end;
    FStore.WriteState('contacts', ARoot.ToJSON);
  finally
    ARoot.Free;
  end;
end;

{ Purpose: Persist session metadata. Usage: Open, membership change or close.
  Method: Save the local snapshot including the owner's prior recipients. }
procedure TChatService.SaveChat(const AChanged: TChatInfo; ADeleteHistory: Boolean);
var
  ARoot: TJSONObject;
  AItems: TJSONArray;
  AChat: TChatInfo;
begin
  ARoot := TJSONObject.Create;
  try
    AItems := TJSONArray.Create;
    ARoot.AddPair('items', AItems);
    for AChat in FChats.Values do
      if AChat.Id <> AChanged.Id then
        AItems.Add(TGroupChatSession.Encode(AChat, True));
    AItems.Add(TGroupChatSession.Encode(AChanged, True));
    if ADeleteHistory then
      FStore.DeleteChatHistory(AChanged.Id, ARoot.ToJSON)
    else
      FStore.WriteState('chats', ARoot.ToJSON);
  finally
    ARoot.Free;
  end;
  FChats.AddOrSetValue(AChanged.Id, AChanged);
  Inc(FVersion);
end;

{ Purpose: Process networking. Usage: The application's owner thread.
  Method: Pump session work and periodically resend current owner state. }
procedure TChatService.Pump;
var
  ANow: UInt64;
begin
  FSessions.Pump;
  RetryChatWrites;
  PumpBoard;
  ANow := GetTickCount64;
  if (FLastSync = 0) or (ANow - FLastSync >= GroupSyncInterval) then
  begin
    FLastSync := ANow;
    SyncGroups;
    SyncFriends;
  end;
end;

{作用：接入新入站消息回调。使用位置：通讯 Worker 初始化。
 实现方法：仅由通讯所有者线程登记。写入时间：2026-11-30 12:00。}
procedure TChatService.SetIncomingChatHandler(AHandler: TIncomingChatHandler);
begin
  FIncomingChatHandler := AHandler;
end;

{作用：登记入群事件。使用位置：通讯 Worker 初始化。
 实现方法：由通讯线程保存有效群状态后调用。写入时间：2026-12-12 01:07。}
procedure TChatService.SetGroupJoinedHandler(AHandler: TGroupJoinedHandler);
begin
  FGroupJoinedHandler := AHandler;
end;

{ Purpose: Get the local identity. Usage: UI and owner checks.
  Method: Return the persisted Peer GUID. }
function TChatService.LocalId: string;
begin
  Result := FId;
end;

{ Purpose: Signal UI changes. Usage: The owner thread polls the service.
  Method: Return the revision incremented by metadata and message updates. }
function TChatService.Version: UInt64;
begin
  Result := FVersion;
end;

{ Purpose: Present contacts. Usage: The UI renders Peer choices.
  Method: Return a snapshot of the contact values. }
function TChatService.Contacts: TArray<TContact>;
begin
  Result := FContacts.Values.ToArray;
end;

{作用：发布会话及最近一条消息。使用位置：通讯所有者发布快照。
 实现方法：复制成员数组并在会话缓存缺失时查询一条历史。写入时间：2026-12-05 00:55（补注）。}
function TChatService.Chats: TArray<TChatInfo>;
var
  AIndex, AVisibleCount: Integer;
  AHistory: TArray<TChatMessage>;
  ALast: TChatMessage;
begin
  Result := FChats.Values.ToArray;
  AVisibleCount := 0;
  for AIndex := 0 to High(Result) do
  begin
    if not FLastMessages.TryGetValue(Result[AIndex].Id, ALast) then
    begin
      ALast := Default(TChatMessage);
      AHistory := FStore.ReadHistory(Result[AIndex].Id, 0, 1);
      if Length(AHistory) > 0 then
      begin
        ALast := AHistory[0];
        ALast.Body := Copy(ALast.Body, 1, 160);
        ALast.ImageData := nil;
        ALast.VoiceData := nil;
      end;
      FLastMessages.Add(Result[AIndex].Id, ALast);
    end;
    if Result[AIndex].Hidden and (ALast.Sequence = 0) then
      Continue;
    Result[AVisibleCount] := Result[AIndex];
    Result[AVisibleCount].Members := Copy(Result[AIndex].Members);
    Result[AVisibleCount].Recipients := nil;
    Result[AVisibleCount].LastMessage := ALast;
    Inc(AVisibleCount);
  end;
  SetLength(Result, AVisibleCount);
end;

{ Purpose: Open a private conversation. Usage: UI selection or remote OPEN.
  Method: Derive the shared ID and reuse or persist the local conversation. }
function TChatService.OpenDirect(const APeerId: string): string;
var
  AChat: TChatInfo;
begin
  AChat := DirectInfo(APeerId);
  Result := AChat.Id;
  if not FChats.ContainsKey(Result) then
    SaveChat(AChat);
end;

{作用：切换本机会话的置顶状态。使用位置：聊天列表右键菜单。
 实现方法：按会话 ID 更新本地持久化状态，由新版本快照刷新列表。写入时间：2026-12-06 22:29。}
procedure TChatService.ToggleChatPin(const AChatId: string);
var
  AChat: TChatInfo;
begin
  if not FChats.TryGetValue(AChatId, AChat) then
    Exit;
  AChat.Pinned := not AChat.Pinned;
  SaveChat(AChat);
end;

{作用：从本机删除聊天列表项和历史。使用位置：聊天列表右键菜单。
 实现方法：事务内删除历史并隐藏列表项，保留后续收发所需的会话信息。写入时间：2026-12-06 22:29。}
procedure TChatService.DeleteChat(const AChatId: string);
var
  AChat: TChatInfo;
begin
  if not FChats.TryGetValue(AChatId, AChat) then
    Exit;
  AChat.Pinned := False;
  AChat.Hidden := True;
  SaveChat(AChat, True);
  FLastMessages.Remove(AChatId);
end;

{作用：生成私聊资料。使用位置：打开私聊及首次发送。
 实现方法：按双方 ID 计算共享 ID，并取对端名称。写入时间：2026-11-29 12:00。}
function TChatService.DirectInfo(const APeerId: string): TChatInfo;
var
  AContact: TContact;
begin
  if not FContacts.TryGetValue(APeerId, AContact) then
    raise EArgumentException.Create('Unknown Peer');
  Result := Default(TChatInfo);
  Result.Id := TDirectChatSession.SharedId(FId, APeerId);
  Result.Title := AContact.Name;
  Result.Members := [FId, APeerId];
end;

{ Purpose: Create a group. Usage: The local user enters a group title.
  Method: Allocate a GUID and save the owner as its initial member. }
function TChatService.CreateGroup(const ATitle: string): string;
var
  AChat: TChatInfo;
begin
  AChat := Default(TChatInfo);
  AChat.Title := Trim(ATitle);
  if (AChat.Title = '') or (TEncoding.UTF8.GetByteCount(AChat.Title) > 120) then
    raise EArgumentException.Create('Group title must be between 1 and 120 UTF-8 bytes');
  AChat.Id := NewId;
  AChat.Owner := FId;
  AChat.IsGroup := True;
  AChat.Revision := 1;
  AChat.Members := [FId];
  SaveChat(AChat);
  Result := AChat.Id;
end;

{ Purpose: Authorize a group mutation. Usage: Invite, remove and dissolve.
  Method: Require an active local group owned by this Peer. }
function TChatService.OwnedGroup(const AChatId: string): TChatInfo;
begin
  if not FChats.TryGetValue(AChatId, Result) or not Result.IsGroup or
    Result.Closed or (Result.Owner <> FId) then
    raise EArgumentException.Create('This action requires the active group owner');
end;

{作用：重命名群聊。使用位置：聊天标题编辑。
 实现方法：核对群主权限，保存修订并同步群资料。写入时间：2026-11-29 12:00。}
procedure TChatService.RenameGroup(const AChatId, ATitle: string);
var
  AChat: TChatInfo;
  AName: string;
begin
  AChat := OwnedGroup(AChatId);
  AName := Trim(ATitle);
  if (AName = '') or (TEncoding.UTF8.GetByteCount(AName) > 120) then
    raise EArgumentException.Create('Group title must be between 1 and 120 UTF-8 bytes');
  if AChat.Title = AName then
    Exit;
  AChat.Title := AName;
  Inc(AChat.Revision);
  SaveChat(AChat);
  SyncGroups;
end;

{ Purpose: Invite a contact. Usage: The owner adds a configured Peer.
  Method: Update and persist membership before sending the new snapshot. }
procedure TChatService.Invite(const AChatId, APeerId: string);
var
  AChat: TChatInfo;
begin
  AChat := OwnedGroup(AChatId);
  if not FContacts.ContainsKey(APeerId) then
    raise EArgumentException.Create('Unknown Peer');
  TGroupChatSession.ChangeMember(AChat, APeerId, True);
  SaveChat(AChat);
  SyncGroups;
end;

{ Purpose: Remove a member. Usage: The owner selects an existing contact.
  Method: Publish a newer membership revision including a removal notice. }
procedure TChatService.RemoveMember(const AChatId, APeerId: string);
var
  AChat: TChatInfo;
begin
  AChat := OwnedGroup(AChatId);
  if APeerId = FId then
    raise EArgumentException.Create('Use leave and dissolve for the group owner');
  TGroupChatSession.ChangeMember(AChat, APeerId, False);
  SaveChat(AChat);
  FSessions.ClosePeerChat(AChatId, APeerId);
  SyncGroups;
end;

{ Purpose: Dissolve a group. Usage: Its creator leaves or ends the group.
  Method: Persist a terminal revision, broadcast it and close bindings. }
procedure TChatService.LeaveGroup(const AChatId: string);
var
  AChat: TChatInfo;
begin
  AChat := OwnedGroup(AChatId);
  AChat.Closed := True;
  Inc(AChat.Revision);
  SaveChat(AChat);
  SyncGroups;
  FSessions.CloseChat(AChatId);
end;

{ Purpose: Send owner state. Usage: Group changes and periodic resync.
  Method: Share the revision only with current and former invitees. }
procedure TChatService.SyncGroups;
var
  AChat, ASnapshot: TChatInfo;
  APeerId: string;
begin
  for AChat in FChats.Values do
    if AChat.IsGroup and (AChat.Owner = FId) and (Length(AChat.Recipients) <> 0) then
    begin
      for APeerId in AChat.Recipients do
        if FSessions.IsOnline(APeerId) then
        begin
          ASnapshot := AChat;
          if not TGroupChatSession.HasMember(AChat.Members, APeerId) then
          begin
            ASnapshot.Closed := True;
            ASnapshot.Members := [FId];
          end;
          Submit(APeerId, '', True, TGroupChatSession.EncodeState(ASnapshot), True);
        end;
    end;
end;

{ Purpose: Apply a remote group snapshot. Usage: Session-zero group control.
  Method: Require the creator, a newer revision and local membership or history. }
procedure TChatService.ReceiveGroup(const APeerId: string; const APayload: TBytes);
var
  AChat, AOld: TChatInfo;
  AKnown, AJoined: Boolean;
  AMember: string;
begin
  if not TGroupChatSession.DecodeState(APeerId, APayload, AChat) then
    Exit;
  AKnown := FChats.TryGetValue(AChat.Id, AOld);
  if AKnown and (not AOld.IsGroup or (AOld.Owner <> AChat.Owner) or
    (AOld.Revision >= AChat.Revision)) then
    Exit;
  AChat.Recipients := nil;
  if AKnown then
  begin
    AChat.Pinned := AOld.Pinned;
    AChat.Hidden := AOld.Hidden;
  end;
  AChat.Closed := AChat.Closed or not TGroupChatSession.HasMember(AChat.Members, FId);
  if AChat.Closed and not AKnown then
    Exit;
  AJoined := not AChat.Closed and (not AKnown or AOld.Closed);
  if AJoined then
    AChat.Hidden := False;
  SaveChat(AChat);
  if AJoined and Assigned(FGroupJoinedHandler) then
    FGroupJoinedHandler(AChat.Id, AChat.Title);
  if AChat.Closed then
    FSessions.CloseChat(AChat.Id)
  else if AKnown then
    for AMember in AOld.Members do
      if not TGroupChatSession.HasMember(AChat.Members, AMember) then
        FSessions.ClosePeerChat(AChat.Id, AMember);
end;

{ Purpose: Update a known contact. Usage: Connection establishment or timeout.
  Method: Refresh runtime state and persist changed names or endpoints. }
procedure TChatService.PeerChanged(const APeer: TContact);
var
  APrevious: TContact;
  AChanged: Boolean;
begin
  AChanged := not FContacts.TryGetValue(APeer.Id, APrevious) or
    (APrevious.Name <> APeer.Name) or (APrevious.Endpoint.IP <> APeer.Endpoint.IP) or
    (APrevious.Endpoint.Port <> APeer.Endpoint.Port);
  if AChanged then
    SaveContact(APeer);
  FContacts.AddOrSetValue(APeer.Id, APeer);
  if APrevious.Online and not APeer.Online and Assigned(FOnPeerOffline) then
    FOnPeerOffline(APeer.Id);
  Inc(FVersion);
end;

{ Purpose: Authorize a session OPEN. Usage: Session manager validates the Peer.
  Method: Check shared private ID or verify active group membership. }
function TChatService.OpenChat(const APeerId, AChatId: string; AIsGroup: Boolean): Boolean;
var
  AChat: TChatInfo;
begin
  if AIsGroup then
    Exit(FChats.TryGetValue(AChatId, AChat) and AChat.IsGroup and not AChat.Closed and
      TGroupChatSession.HasMember(AChat.Members, APeerId));
  Result := AChatId = TDirectChatSession.SharedId(FId, APeerId);
  if Result then
    OpenDirect(APeerId);
end;

{ Purpose: Send chat text. Usage: A user submits a message.
  Method: Check admission for the complete binary message, store once, then queue. }
function TChatService.SendText(const AChatId, AText: string): Integer;
var
  AChat: TChatInfo;
  AMessage: TChatMessage;
begin
  if not FChats.TryGetValue(AChatId, AChat) or AChat.Closed then
    raise EArgumentException.Create('Select an active conversation');
  AMessage := Default(TChatMessage);
  AMessage.Body := AText;
  Result := SendChatMessage(AChat, AMessage, False);
end;

{作用：发送新私聊的第一条消息。使用位置：未入列表的私聊。
 实现方法：复用共享会话 ID，已有会话沿用常规发送入口。写入时间：2026-11-29 12:00。}
function TChatService.SendDirectText(const APeerId, AText: string): Integer;
var
  AChat: TChatInfo;
  AMessage: TChatMessage;
begin
  AChat := DirectInfo(APeerId);
  if FChats.ContainsKey(AChat.Id) then
    Exit(SendText(AChat.Id, AText));
  AMessage := Default(TChatMessage);
  AMessage.Body := AText;
  Result := SendChatMessage(AChat, AMessage, True);
end;

{作用：提交聊天图片。使用位置：现有会话和私聊草稿。
 实现方法：核对图片格式和大小后进入通用消息提交。写入时间：2026-12-01 02:39。}
function TChatService.SendImage(const AChatId, ADraftPeer: string;
  const AImage: TBytes): Integer;
var
  AChat: TChatInfo;
  AMessage: TChatMessage;
  ANewChat: Boolean;
begin
  if not IsChatJpeg(AImage) then
    raise EArgumentException.Create('图片无效或超出聊天消息大小限制');
  AChat := AttachmentChat(AChatId, ADraftPeer, ANewChat);
  AMessage := Default(TChatMessage);
  AMessage.Kind := cmImage;
  AMessage.Body := '[图片]';
  AMessage.ImageData := AImage;
  Result := SendChatMessage(AChat, AMessage, ANewChat);
end;

{作用：定位附件会话。使用位置：图片和语音发送。
 实现方法：已有会话直接复用，首条私聊校验草稿标识。写入时间：2026-12-12 00:30。}
function TChatService.AttachmentChat(const AChatId, ADraftPeer: string;
  out ANewChat: Boolean): TChatInfo;
begin
  ANewChat := not FChats.TryGetValue(AChatId, Result);
  if ANewChat then
  begin
    if ADraftPeer = '' then
      raise EArgumentException.Create('请选择有效的会话');
    Result := DirectInfo(ADraftPeer);
    if not SameText(Result.Id, AChatId) then
      raise EArgumentException.Create('私聊标识不匹配');
  end;
  if Result.Closed then
    raise EArgumentException.Create('请选择有效的会话');
end;

{作用：生成可直接显示的语音摘要。使用位置：入站及出站语音入库。
 实现方法：验证正文边界并将时长精确到百分之一秒。写入时间：2026-12-12 00:30。}
function VoiceSummary(const AVoice: TBytes): string;
var
  ADuration: Integer;
begin
  Result := '';
  ADuration := ChatVoiceDurationMs(AVoice);
  if ADuration > 0 then
    Result := Format('播放语音 · %.2f 秒', [ADuration / 1000]);
end;

{作用：提交聊天语音。使用位置：完整录音交给通讯线程后。
 实现方法：校验正文并沿用可靠聊天附件的准入和保存路径。写入时间：2026-12-12 00:30。}
function TChatService.SendVoice(const AChatId, ADraftPeer: string;
  const AVoice: TBytes): Integer;
var
  AChat: TChatInfo;
  AMessage: TChatMessage;
  ANewChat: Boolean;
begin
  AMessage := Default(TChatMessage);
  AMessage.Kind := cmVoice;
  AMessage.Body := VoiceSummary(AVoice);
  if AMessage.Body = '' then
    raise EArgumentException.Create('语音消息无效或超过大小限制');
  AMessage.VoiceData := AVoice;
  AChat := AttachmentChat(AChatId, ADraftPeer, ANewChat);
  Result := SendChatMessage(AChat, AMessage, ANewChat);
end;

{作用：提交并持久化聊天消息。使用位置：已有会话及新私聊。
 实现方法：按 Stable 准入筛选目标，持久化一次后为每个目标提交可靠消息。写入时间：2026-11-29 12:00。}
function TChatService.SendChatMessage(const AChat: TChatInfo; AMessage: TChatMessage;
  ANewChat: Boolean): Integer;
var
  APeerId: string;
  APayload: TBytes;
  ATargets: TArray<string>;
  ATarget: Integer;
  ASize: Integer;
begin
  if (AMessage.Kind = cmText) and (Trim(AMessage.Body) = '') then
    raise EArgumentException.Create('Chat text must not be empty');
  AMessage.MessageSeq := FStore.NextMessageSequence;
  AMessage.Sender := FId;
  AMessage.Outgoing := True;
  case AMessage.Kind of
    cmImage:
      APayload := EncodeChatMessage(AMessage.MessageSeq, cmImage, AMessage.ImageData);
    cmVoice:
      APayload := EncodeChatMessage(AMessage.MessageSeq, cmVoice, AMessage.VoiceData);
  else
    APayload := EncodeChatMessage(AMessage.MessageSeq, cmText, TEncoding.UTF8.GetBytes(AMessage.Body));
  end;
  ASize := Length(APayload);
  for APeerId in AChat.Members do
    if (APeerId <> FId) and
      FSessions.CanQueueText(APeerId, AChat.Id, ASize, True) then
      ATargets := ATargets + [APeerId];
  if Length(ATargets) = 0 then
    Exit(0);
  if ANewChat then
    SaveChat(AChat);
  if not FStore.AddMessage(AChat.Id, AMessage) then
    raise EInOutError.Create('Cannot record a new outgoing message');
  FLastMessages.Remove(AChat.Id);
  for ATarget := 0 to High(ATargets) do
  begin
    APeerId := ATargets[ATarget];
    Submit(APeerId, AChat.Id, AChat.IsGroup, APayload, True);
  end;
  Result := Length(ATargets);
  Inc(FVersion);
end;

{作用：登记画板操作回调。使用位置：通讯 Worker 初始化。
 实现方法：由通讯所有者线程维护回调。写入时间：2026-12-01 14:10。}
procedure TChatService.SetIncomingBoardHandler(AHandler: TIncomingBoardHandler);
begin
  FIncomingBoardHandler := AHandler;
end;

{作用：判断画板目标是否在线。使用位置：画板发送与重试。
 实现方法：查询连接事件更新的联系人快照。写入时间：2026-12-01 14:10。}
function TChatService.BoardPeerOnline(const APeerId: string): Boolean;
var
  AContact: TContact;
begin
  Result := FContacts.TryGetValue(APeerId, AContact) and AContact.Online;
end;

{作用：接受画板操作批次。使用位置：画板输出 PIN 的通讯命令。
 实现方法：封装并检查整批额度，记录提交时在线的会话成员。写入时间：2026-12-01 14:10。}
procedure TChatService.SendBoard(const AChatId, ADraftPeer: string;
  const AOperations: TArray<TBoardOperation>);
var
  AChat: TChatInfo;
  APeerId: string;
  ATargets: TArray<string>;
  APayloads: TArray<TBytes>;
  AIndex: Integer;
  APending: TPendingBoard;
  ABytes: Int64;
  ASequence: Int64;
  ANewChat: Boolean;
begin
  if Length(AOperations) = 0 then
    Exit;
  ANewChat := not FChats.TryGetValue(AChatId, AChat);
  if ANewChat then
  begin
    if ADraftPeer = '' then
      raise EArgumentException.Create('请选择有效的会话');
    AChat := DirectInfo(ADraftPeer);
    if AChat.Id <> AChatId then
      raise EArgumentException.Create('私聊标识不匹配');
  end;
  if AChat.Closed or not TGroupChatSession.HasMember(AChat.Members, FId) then
    raise EArgumentException.Create('会话已关闭，画板改动仅保留在本机');
  for APeerId in AChat.Members do
    if (APeerId <> FId) and BoardPeerOnline(APeerId) then
      ATargets := ATargets + [APeerId];
  if Length(ATargets) = 0 then
    Exit;
  if Int64(Length(AOperations)) * Length(ATargets) >
    BOARD_QUEUE_MAX_OPERATIONS - FBoardQueue.Count then
    raise EInvalidOpException.Create('画板发送队列已满，改动仅保留在本机');
  ABytes := 0;
  SetLength(APayloads, Length(AOperations));
  for AIndex := 0 to High(AOperations) do
  begin
    ASequence := AOperations[AIndex].Clock;
    if AOperations[AIndex].Kind = bkNewBoard then
      ASequence := 1;
    APayloads[AIndex] := EncodeChatMessage(ASequence, cmBoard,
      EncodeBoardMessage(AOperations[AIndex]));
    Inc(ABytes, Int64(Length(APayloads[AIndex])) * Length(ATargets));
    if ABytes > BOARD_QUEUE_MAX_BYTES - FBoardQueuedBytes then
      raise EInvalidOpException.Create('画板发送队列已满，改动仅保留在本机');
  end;
  if ANewChat then
    SaveChat(AChat);
  APending.ChatId := AChat.Id;
  APending.Expires := GetTickCount64 + BOARD_SEND_TIMEOUT_MS;
  for AIndex := 0 to High(APayloads) do
  begin
    APending.Payload := APayloads[AIndex];
    for APeerId in ATargets do
    begin
      APending.PeerId := APeerId;
      FBoardQueue.Enqueue(APending);
    end;
  end;
  Inc(FBoardQueuedBytes, ABytes);
  PumpBoard;
end;

{作用：推进在线画板发送。使用位置：通讯线程轮询及批次入队。
 实现方法：核对在线、会话成员资格和可靠通道额度，拥塞时重新排队。写入时间：2026-12-01 14:10。}
procedure TChatService.PumpBoard;
var
  AIndex, ABudget: Integer;
  ANow: UInt64;
  APending: TPendingBoard;
  AChat: TChatInfo;
begin
  ABudget := FBoardQueue.Count;
  if ABudget = 0 then
    Exit;
  if ABudget > BOARD_PUMP_BUDGET then
    ABudget := BOARD_PUMP_BUDGET;
  ANow := GetTickCount64;
  for AIndex := 1 to ABudget do
  begin
    APending := FBoardQueue.Dequeue;
    if (ANow < APending.Expires) and BoardPeerOnline(APending.PeerId) and
      FChats.TryGetValue(APending.ChatId, AChat) and not AChat.Closed and
      TGroupChatSession.HasMember(AChat.Members, APending.PeerId) then
    begin
      if not FSessions.CanQueueText(APending.PeerId, APending.ChatId,
        Length(APending.Payload), True) then
      begin
        FBoardQueue.Enqueue(APending);
        Continue;
      end;
      Submit(APending.PeerId, APending.ChatId, AChat.IsGroup, APending.Payload, True);
    end;
    Dec(FBoardQueuedBytes, Length(APending.Payload));
  end;
end;

{作用：接收并保存入站消息。使用位置：会话数据入口。
 实现方法：验证成员、类型及正文，按原有消息序号去重。补注时间：2026-12-01 02:39。}
function TChatService.ReceiveMessage(const AData: ICommData; out AWaitingForStore: Boolean): Boolean;
var
  AContext: TCommContext;
  APayload: TBytes;
  AMessage: TChatMessage;
  AWrite: TPendingChatWrite;
  AOffset: Integer;
  AOperation: TBoardOperation;
begin
  Result := False;
  AWaitingForStore := False;
  AContext := AData.Context;
  if not AllowsIncoming(AContext.ChatId, AContext.PeerId) then
    Exit;
  APayload := AData.CopyPayload;
  AMessage := Default(TChatMessage);
  if not DecodeChatMessage(APayload, AMessage.MessageSeq, AMessage.Kind, AOffset) then
    Exit;
  if AMessage.Kind = cmBoard then
  begin
    Result := DecodeBoardMessage(APayload, AOffset, AOperation);
    if Result and (AOperation.Kind = bkNewBoard) then
      Result := SameText(AContext.PeerId, GUIDToString(AOperation.Generation.Creator));
    if Result and Assigned(FIncomingBoardHandler) then
      FIncomingBoardHandler(AContext.ChatId, AOperation);
    Exit;
  end;
  case AMessage.Kind of
    cmText:
      if not TryReadUtf8(APayload, AOffset, AMessage.Body) or (Trim(AMessage.Body) = '') then
        Exit;
    cmImage:
      begin
        if Length(APayload) - AOffset > CHAT_IMAGE_MAX_BYTES then
          Exit;
        AMessage.ImageData := Copy(APayload, AOffset, Length(APayload) - AOffset);
        if not IsChatJpeg(AMessage.ImageData) then
          Exit;
        AMessage.Body := '[图片]';
      end;
    cmVoice:
      begin
        if Length(APayload) - AOffset > CHAT_VOICE_MAX_BYTES then
          Exit;
        AMessage.VoiceData := Copy(APayload, AOffset, Length(APayload) - AOffset);
        AMessage.Body := VoiceSummary(AMessage.VoiceData);
        if AMessage.Body = '' then
          Exit;
      end;
  end;
  AMessage.Sender := AContext.PeerId;
  AWrite.ChatId := AContext.ChatId;
  AWrite.Message := AMessage;
  AWrite.Data := AData;
  AWaitingForStore := AData.ReceivePending;
  Result := TryStoreIncoming(AWrite);
  if Result then
    AWaitingForStore := False
  else if FChatWrites.Count < CHAT_WRITE_LIMIT then
  begin
    if FChatWrites.Count = 0 then
      FNextChatWrite := GetTickCount64 + CHAT_WRITE_RETRY_MS;
    FChatWrites.Enqueue(AWrite);
  end;
end;

{作用：核对聊天仍接受指定成员的消息。使用位置：首次接收及入库重试。
 实现方法：沿用会话存在、未关闭及成员资格规则。
 写入时间：2026-12-20 02:10。}
function TChatService.AllowsIncoming(const AChatId, APeerId: string): Boolean;
var
  AChat: TChatInfo;
begin
  Result := FChats.TryGetValue(AChatId, AChat) and not AChat.Closed and
    TGroupChatSession.HasMember(AChat.Members, APeerId);
end;

{作用：将一条已验证的消息写入数据库。使用位置：首次接收及入库重试。
 实现方法：提交或去重完成后释放可靠交付，写入异常时保留待处理引用。
 写入时间：2026-12-20 02:10。}
function TChatService.TryStoreIncoming(const AWrite: TPendingChatWrite): Boolean;
var
  AAdded: Boolean;
  ANow: UInt64;
begin
  try
    AAdded := FStore.AddMessage(AWrite.ChatId, AWrite.Message);
  except
    on AError: Exception do
    begin
      if not AWrite.Data.ReceivePending then
        raise;
      ANow := GetTickCount64;
      if ANow >= FNextChatWriteReport then
      begin
        FNextChatWriteReport := ANow + CHAT_WRITE_REPORT_MS;
        OutputDebugString(PChar('chat.store_pending ' + AError.ClassName + ': ' + AError.Message));
      end;
      Exit(False);
    end;
  end;
  if AWrite.Data.ReceivePending then
    AWrite.Data.SetReceivePending(False);
  if AAdded then
  begin
    FLastMessages.Remove(AWrite.ChatId);
    Inc(FVersion);
    if Assigned(FIncomingChatHandler) then
      FIncomingChatHandler(AWrite.ChatId);
  end;
  Result := True;
end;

{作用：重试暂未入库的聊天消息。使用位置：通讯所有者的聊天 Pump。
 实现方法：按固定期限处理小批次，失败项移至队尾，失效会话结束交付。
 写入时间：2026-12-20 02:10。}
procedure TChatService.RetryChatWrites;
var
  AWrite: TPendingChatWrite;
  ANow: UInt64;
  AIndex, ACount: Integer;
begin
  if FChatWrites.Count = 0 then
    Exit;
  ANow := GetTickCount64;
  if ANow < FNextChatWrite then
    Exit;
  FNextChatWrite := ANow + CHAT_WRITE_RETRY_MS;
  ACount := FChatWrites.Count;
  if ACount > CHAT_WRITE_BATCH then
    ACount := CHAT_WRITE_BATCH;
  for AIndex := 1 to ACount do
  begin
    AWrite := FChatWrites.Dequeue;
    if not AllowsIncoming(AWrite.ChatId, AWrite.Message.Sender) then
      AWrite.Data.SetReceivePending(False)
    else if not TryStoreIncoming(AWrite) then
      FChatWrites.Enqueue(AWrite);
  end;
end;

{ Purpose: Retrieve a history page. Usage: Initial display or upward scrolling.
  Method: Delegate the bounded keyset query to local storage. }
function TChatService.History(const AChatId: string; ABefore: Int64;
  ALimit: Integer): TArray<TChatMessage>;
begin
  Result := FStore.ReadHistory(AChatId, ABefore, ALimit);
end;

{作用：读取历史图片。使用位置：聊天界面请求缩略图或原图。
 实现方法：在通讯所有者线程委托存储按会话和行序号读取。写入时间：2026-12-01 02:39。}
function TChatService.ReadImage(const AChatId: string; ASequence: Int64): TBytes;
begin
  Result := FStore.ReadImage(AChatId, ASequence);
end;

{作用：读取历史语音正文。使用位置：客户端请求点播。
 实现方法：通讯所有者按会话和行主键查询一个语音 BLOB。写入时间：2026-12-12 00:30。}
function TChatService.ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
begin
  Result := FStore.ReadVoice(AChatId, ASequence);
end;

{作用：恢复好友申请。使用位置：通讯服务启动。
 实现方法：读取本地状态中保存的申请与决定。写入时间：2026-11-30 12:00。}
procedure TChatService.RestoreFriends;
var
  ARoot: TJSONValue;
  AItem: TJSONValue;
  ARequest: TFriendRequest;
begin
  ARoot := TJSONObject.ParseJSONValue(FStore.ReadState('friend-requests'));
  try
    if not (ARoot is TJSONArray) then
      Exit;
    for AItem in TJSONArray(ARoot) do
      if AItem.TryGetValue<string>('id', ARequest.Id) and ValidId(ARequest.Id) and
        AItem.TryGetValue<string>('peer', ARequest.PeerId) and ValidId(ARequest.PeerId) and
        AItem.TryGetValue<string>('text', ARequest.MessageText) and
        AItem.TryGetValue<Boolean>('outgoing', ARequest.Outgoing) and
        AItem.TryGetValue<Integer>('decision', ARequest.Decision) and
        (ARequest.Decision in [FriendPending, FriendApproved, FriendRejected]) then
      begin
        ARequest.Acknowledged := False;
        AItem.TryGetValue<Boolean>('acknowledged', ARequest.Acknowledged);
        FFriends.AddOrSetValue(ARequest.Id, ARequest);
      end;
  finally
    ARoot.Free;
  end;
end;

{作用：序列化一条好友申请。使用位置：保存申请及删除好友。
 实现方法：向状态数组写入当前协议字段。写入时间：2026-12-06 22:16。}
procedure AppendFriendRequest(AItems: TJSONArray; const ARequest: TFriendRequest);
var
  AItem: TJSONObject;
begin
  AItem := TJSONObject.Create;
  AItems.AddElement(AItem);
  AItem.AddPair('id', ARequest.Id);
  AItem.AddPair('peer', ARequest.PeerId);
  AItem.AddPair('text', ARequest.MessageText);
  AItem.AddPair('outgoing', TJSONBool.Create(ARequest.Outgoing));
  AItem.AddPair('decision', TJSONNumber.Create(ARequest.Decision));
  AItem.AddPair('acknowledged', TJSONBool.Create(ARequest.Acknowledged));
end;

{作用：保存一个申请或决定。使用位置：好友命令及网络接收。
 实现方法：持久化状态并通知快照刷新。写入时间：2026-11-30 12:00。}
procedure TChatService.SaveFriend(const ARequest: TFriendRequest);
var
  AItems: TJSONArray;
  AStored: TFriendRequest;
begin
  AItems := TJSONArray.Create;
  try
    for AStored in FFriends.Values do
      if (AStored.Id <> ARequest.Id) and
        ((AStored.PeerId <> ARequest.PeerId) or (AStored.Outgoing <> ARequest.Outgoing)) then
        AppendFriendRequest(AItems, AStored);
    AppendFriendRequest(AItems, ARequest);
    if ARequest.Decision = FriendApproved then
      FStore.SaveApprovedFriend(ARequest.PeerId, AItems.ToJSON)
    else
      FStore.WriteState('friend-requests', AItems.ToJSON);
  finally
    AItems.Free;
  end;
  for AStored in FFriends.Values.ToArray do
    if (AStored.PeerId = ARequest.PeerId) and (AStored.Outgoing = ARequest.Outgoing) and
      (AStored.Id <> ARequest.Id) then
      FFriends.Remove(AStored.Id);
  FFriends.AddOrSetValue(ARequest.Id, ARequest);
  if ARequest.Decision = FriendApproved then
    AllowProfilePeer(ARequest.PeerId);
  Inc(FVersion);
end;

{作用：返回好友申请快照。使用位置：通讯 Worker。
 实现方法：复制所有同行申请和审核结果。写入时间：2026-11-30 12:00。}
function TChatService.FriendRequests: TArray<TFriendRequest>;
begin
  Result := FFriends.Values.ToArray;
end;

{作用：发起好友申请。使用位置：添加好友命令。
 实现方法：校验已发现的 Peer，保存待发请求。写入时间：2026-11-30 12:00。}
procedure TChatService.RequestFriend(const APeerId, AMessage: string);
var
  ARequest: TFriendRequest;
begin
  if (APeerId = FId) or not ValidId(APeerId) or (APeerId = GUIDToString(TGUID.Empty)) then
    raise EArgumentException.Create('请选择有效的其他联系人');
  if TEncoding.UTF8.GetByteCount(AMessage) > FriendMessageMaxBytes then
    raise EArgumentException.Create('验证消息最多 240 个 UTF-8 字节');
  for ARequest in FFriends.Values do
    if (ARequest.PeerId = APeerId) and ((ARequest.Decision = FriendApproved) or
      (ARequest.Outgoing and (ARequest.Decision = FriendPending))) then
      Exit;
  ARequest := Default(TFriendRequest);
  ARequest.Id := NewId;
  ARequest.PeerId := APeerId;
  ARequest.MessageText := AMessage;
  ARequest.Outgoing := True;
  SaveFriend(ARequest);
end;

{作用：审核入站申请。使用位置：新的好友。
 实现方法：只接受对当前待处理请求的决定。写入时间：2026-11-30 12:00。}
procedure TChatService.DecideFriend(const AId: string; AAccept: Boolean);
var
  ARequest: TFriendRequest;
begin
  if not FFriends.TryGetValue(AId, ARequest) or ARequest.Outgoing or
    (ARequest.Decision <> FriendPending) then
    Exit;
  if AAccept then
    ARequest.Decision := FriendApproved
  else
    ARequest.Decision := FriendRejected;
  SaveFriend(ARequest);
end;

{作用：删除本机好友。使用位置：通讯所有者处理删除好友命令。
 实现方法：先提交数据库事务，再更新申请、资料权限和列表快照。写入时间：2026-12-06 22:16。}
procedure TChatService.RemoveFriend(const APeerId: string);
var
  AId: string;
  AItems: TJSONArray;
  ARequest: TFriendRequest;
  ARequests: TArray<TFriendRequest>;
begin
  AId := UpperCase(APeerId);
  if not IsProfilePeer(AId) then
    Exit;
  ARequests := FFriends.Values.ToArray;
  AItems := TJSONArray.Create;
  try
    for ARequest in ARequests do
      if not SameText(ARequest.PeerId, AId) then
        AppendFriendRequest(AItems, ARequest);
    FStore.RemoveFriend(AId, AItems.ToJSON);
  finally
    AItems.Free;
  end;
  for ARequest in ARequests do
    if SameText(ARequest.PeerId, AId) then
      FFriends.Remove(ARequest.Id);
  TMonitor.Enter(FProfilePeers);
  try
    FProfilePeers.Remove(AId);
  finally
    TMonitor.Exit(FProfilePeers);
  end;
  FFriendProfiles.Remove(AId);
  FProfileSnapshot := nil;
  Inc(FProfileVersion);
  Inc(FVersion);
end;

{作用：判断本端是否仍需重发好友状态。使用位置：好友同步及离线发现。
 实现方法：重发发出的待批准申请和收到的未确认决定。写入时间：2026-12-06 23:05。}
function NeedsFriendSync(const ARequest: TFriendRequest): Boolean;
begin
  Result := not ARequest.Acknowledged and
    (ARequest.Outgoing = (ARequest.Decision = FriendPending));
end;

{作用：取得待同步的离线 Peer。使用位置：通讯所有者后台发现。
 实现方法：按 GUID 去重，复用好友命令的重发条件。写入时间：2026-12-06 23:05。}
function TChatService.OfflineFriendSyncPeers: TArray<string>;
var
  ARequest: TFriendRequest;
  APeers: TList<string>;
begin
  APeers := TList<string>.Create;
  try
    for ARequest in FFriends.Values do
      if NeedsFriendSync(ARequest) and not FSessions.IsOnline(ARequest.PeerId) and
        not APeers.Contains(ARequest.PeerId) then
        APeers.Add(ARequest.PeerId);
    Result := APeers.ToArray;
  finally
    APeers.Free;
  end;
end;

{作用：重发尚需同步的申请和决定。使用位置：会话所有者轮询。
 实现方法：仅向在线对端发送 Session 0 好友状态。写入时间：2026-11-30 12:00。}
procedure TChatService.SyncFriends;
var
  ARequest: TFriendRequest;
begin
  for ARequest in FFriends.Values do
    if NeedsFriendSync(ARequest) and FSessions.IsOnline(ARequest.PeerId) then
      SendFriendState(ARequest, ARequest.Decision);
end;

{作用：解码并校验好友资料。使用位置：启动和零号会话收包。
 实现方法：限制字段长度和 JPEG 尺寸，归属已校验的来源 GUID。写入时间：2026-12-04 22:15。}
function DecodeFriendProfile(const AId, AText: string; out AProfile: TFriendProfile): Boolean;
var
  AJson: TJSONValue;
  AImage: TBytes;
begin
  Result := False;
  AProfile := Default(TFriendProfile);
  if (AText = '') or (TEncoding.UTF8.GetByteCount(AText) >= FRIEND_PROFILE_MAX_BYTES) then
    Exit;
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    if not (AJson is TJSONObject) or
      not AJson.TryGetValue<string>('name', AProfile.Name) or
      not AJson.TryGetValue<string>('slogan', AProfile.Slogan) or
      not AJson.TryGetValue<string>('avatar', AProfile.Encoded) then
      Exit;
    if (Trim(AProfile.Name) = '') or
      (TEncoding.UTF8.GetByteCount(AProfile.Name) > FRIEND_PROFILE_NAME_MAX_BYTES) or
      (TEncoding.UTF8.GetByteCount(AProfile.Slogan) > FRIEND_PROFILE_SLOGAN_MAX_BYTES) or
      AProfile.Name.Contains(#13) or AProfile.Name.Contains(#10) or
      AProfile.Slogan.Contains(#13) or AProfile.Slogan.Contains(#10) or
      (Length(AProfile.Encoded) > 65536) then
      Exit;
    if AProfile.Encoded <> '' then
    begin
      try
        AImage := TNetEncoding.Base64.DecodeStringToBytes(AProfile.Encoded);
      except
        on EConvertError do
          Exit;
      end;
      if (Length(AImage) > FRIEND_AVATAR_MAX_BYTES) or
        not IsChatJpeg(AImage, FRIEND_AVATAR_PIXELS) then
        Exit;
    end;
    AProfile.PeerId := AId;
    Result := True;
  finally
    AJson.Free;
  end;
end;

{作用：登记已确认好友。使用位置：加载好友表或通过申请。
 实现方法：恢复完整资料块，兼容仅有旧头像缓存的数据库。写入时间：2026-12-04 22:15。}
procedure TChatService.AllowProfilePeer(const APeerId: string);
var
  AId: string;
  AProfile: TFriendProfile;
begin
  AId := UpperCase(APeerId);
  if not ValidId(AId) or SameText(AId, FId) or IsProfilePeer(AId) then
    Exit;
  if not DecodeFriendProfile(AId, FStore.ReadState('P:' + AId), AProfile) then
  begin
    AProfile := Default(TFriendProfile);
    AProfile.PeerId := AId;
    AProfile.Encoded := FStore.ReadState('R:' + AId);
  end;
  TMonitor.Enter(FProfilePeers);
  try
    FProfilePeers.Add(AId, 0);
  finally
    TMonitor.Exit(FProfilePeers);
  end;
  if (AProfile.Name <> '') or (AProfile.Encoded <> '') then
  begin
    FFriendProfiles.Add(AId, AProfile);
    FProfileSnapshot := nil;
    Inc(FProfileVersion);
  end;
end;

{作用：发布本机资料。使用位置：启动和保存。
 实现方法：校验并按需写库，提交成功后以短锁替换 RPC 快照。写入时间：2026-12-04。}
procedure TChatService.SetLocalProfile(const AName, ASlogan, AEncoded: string; ASave: Boolean);
var
  AProfile: TFriendProfile;
  AJson: TJSONObject;
  AText: string;
begin
  AJson := TJSONObject.Create;
  try
    AJson.AddPair('name', AName);
    AJson.AddPair('slogan', TJSONString.Create(ASlogan));
    AJson.AddPair('avatar', TJSONString.Create(AEncoded));
    AText := AJson.ToJSON;
    if not DecodeFriendProfile(FId, AText, AProfile) then
    begin
      if ASave then
        raise EArgumentException.Create('资料格式无效，请检查名字、签名或头像');
      AJson.RemovePair('avatar').Free;
      AJson.AddPair('avatar', TJSONString.Create(''));
      AText := AJson.ToJSON;
    end;
    if ASave then
      FStore.WriteState('L:' + FId, AText);
    // 通讯所有者写入，RPC 工作池只在同一短锁内取字符串引用。
    TMonitor.Enter(FProfilePeers);
    try
      FLocalProfileText := AText;
    finally
      TMonitor.Exit(FProfilePeers);
    end;
  finally
    AJson.Free;
  end;
end;

{作用：检查资料访问资格。使用位置：通讯所有者和 RPC 快照读者。
 实现方法：与好友登记共用短锁。写入时间：2026-12-04。}
function TChatService.IsProfilePeer(const APeerId: string): Boolean;
begin
  TMonitor.Enter(FProfilePeers);
  try
    Result := FProfilePeers.ContainsKey(UpperCase(APeerId));
  finally
    TMonitor.Exit(FProfilePeers);
  end;
end;

{作用：应答好友的资料拉取。使用位置：RPC 服务工厂。
 实现方法：在同一短锁内检查好友关系并读取已提交的快照。写入时间：2026-12-04。}
function TChatService.ReadLocalProfileFor(const APeerId: string): string;
begin
  Result := '';
  TMonitor.Enter(FProfilePeers);
  try
    if FProfilePeers.ContainsKey(UpperCase(APeerId)) then
      Result := FLocalProfileText;
  finally
    TMonitor.Exit(FProfilePeers);
  end;
end;

{作用：持久保存好友资料。使用位置：通讯所有者消费 RPC 响应。
 实现方法：核对好友关系及内容，把三项资料作为同一个块提交。写入时间：2026-12-04 22:15。}
function TChatService.ReceiveProfile(const APeerId, AText: string): Boolean;
var
  AId: string;
  AProfile, APrevious: TFriendProfile;
begin
  AId := UpperCase(APeerId);
  Result := IsProfilePeer(AId) and DecodeFriendProfile(AId, AText, AProfile);
  if not Result then
    Exit;
  if FFriendProfiles.TryGetValue(AId, APrevious) and (AProfile.Name = APrevious.Name) and
    (AProfile.Slogan = APrevious.Slogan) and (AProfile.Encoded = APrevious.Encoded) then
    Exit;
  FStore.WriteState('P:' + AId, AText);
  FFriendProfiles.AddOrSetValue(AId, AProfile);
  FProfileSnapshot := nil;
  Inc(FProfileVersion);
end;

{作用：读取好友头像快照。使用位置：Worker 发布。
 实现方法：头像变化时重建数组，发布后仅供读取。写入时间：2026-12-04 22:00。}
function TChatService.FriendProfiles: TArray<TFriendProfile>;
var
  AEntry: TPair<string, TFriendProfile>;
  AIndex: Integer;
begin
  if not Assigned(FProfileSnapshot) then
  begin
    SetLength(FProfileSnapshot, FFriendProfiles.Count);
    AIndex := 0;
    for AEntry in FFriendProfiles do
    begin
      FProfileSnapshot[AIndex] := AEntry.Value;
      Inc(AIndex);
    end;
  end;
  Result := FProfileSnapshot;
end;

{作用：发送好友状态或确认。使用位置：轮询及处理远端决定。
 实现方法：将请求 ID 与状态编码为 Session 0 消息。写入时间：2026-11-30 12:00。}
procedure TChatService.SendFriendState(const ARequest: TFriendRequest; ADecision: Integer);
var
  AJson: TJSONObject;
  APayload: TBytes;
begin
  AJson := TJSONObject.Create;
  try
    AJson.AddPair('id', ARequest.Id);
    AJson.AddPair('decision', TJSONNumber.Create(ADecision));
    if ADecision = FriendPending then
      AJson.AddPair('text', ARequest.MessageText);
    APayload := [Byte(Ord(FriendStateCommand))] + TEncoding.UTF8.GetBytes(AJson.ToJSON);
  finally
    AJson.Free;
  end;
  Submit(ARequest.PeerId, '', False, APayload, True);
end;

{作用：接收并关联好友状态。使用位置：Session 0 好友消息。
 实现方法：按已连接 Peer、申请 ID 和方向校验，幂等保存。写入时间：2026-11-30 12:00。}
procedure TChatService.ReceiveFriend(const APeerId: string; const APayload: TBytes);
var
  AJson: TJSONValue;
  AId, AText: string;
  ADecision: Integer;
  ARequest: TFriendRequest;
begin
  if not FContacts.ContainsKey(APeerId) or (Length(APayload) > 1800) then
    Exit;
  AJson := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(APayload, 1, Length(APayload) - 1));
  try
    if not Assigned(AJson) or not AJson.TryGetValue<string>('id', AId) or
      not ValidId(AId) or not AJson.TryGetValue<Integer>('decision', ADecision) or
      not (ADecision in [FriendPending, FriendApproved, FriendRejected, FriendAcknowledged]) then
      Exit;
    if FFriends.TryGetValue(AId, ARequest) then
    begin
      if ARequest.PeerId <> APeerId then
        Exit;
      if ARequest.Outgoing and (ADecision in [FriendApproved, FriendRejected]) then
      begin
        if ARequest.Decision = FriendPending then
        begin
          ARequest.Decision := ADecision;
          SaveFriend(ARequest);
          if (ADecision = FriendApproved) and Assigned(FOnFriendConfirmed) then
            FOnFriendConfirmed(APeerId);
        end;
        if ARequest.Decision = ADecision then
          SendFriendState(ARequest, FriendAcknowledged);
      end
      else if not ARequest.Outgoing and (ADecision = FriendAcknowledged) and
        (ARequest.Decision <> FriendPending) and not ARequest.Acknowledged then
      begin
        ARequest.Acknowledged := True;
        SaveFriend(ARequest);
        if (ARequest.Decision = FriendApproved) and Assigned(FOnFriendConfirmed) then
          FOnFriendConfirmed(APeerId);
      end;
      Exit;
    end;
    if (ADecision <> FriendPending) or not AJson.TryGetValue<string>('text', AText) or
      (TEncoding.UTF8.GetByteCount(AText) > FriendMessageMaxBytes) then
      Exit;
    for ARequest in FFriends.Values do
      if (ARequest.PeerId = APeerId) and not ARequest.Outgoing and
        (ARequest.Decision = FriendPending) then
        Exit;
    ARequest := Default(TFriendRequest);
    ARequest.Id := AId;
    ARequest.PeerId := APeerId;
    ARequest.MessageText := AText;
    SaveFriend(ARequest);
  finally
    AJson.Free;
  end;
end;

end.
