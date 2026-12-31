unit P2P.ChatService;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Chat.Intf, P2P.Storage.Intf,
  P2P.Connection.Intf, P2P.Session.Intf, P2P.Comm.Intf, P2P.Board.Data,
  P2P.SessionManager, P2P.Peer.Intf, P2P.PeerList, P2P.GroupSecurity;

type
  TAllowDirectPeer = function(const APeer: string): Boolean of object;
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
    TSyncRequest = record
      Peer, Chat, Mode, Ranges, Fragment, Digest: string;
      Cursor, Upper: Int64;
      Proof: UInt64;
      Revision: Integer;
    end;
  private
    FSyncQueue: TQueue<TSyncRequest>;
    FSync: TSyncRequest;
    FSyncDeadline, FSyncPoll: UInt64;
    FSyncId: Integer;
    FSyncSession: TSessionManager;
    FSignChat: TFunc<TBytes, string>;
    FVerifyChat: TFunc<TBytes, string, string, Boolean>;
    procedure PumpSync(ANow: UInt64);
    function SyncAllowed(const APeer, AChat: string; AProof: UInt64; out AInfo: TChatInfo): Boolean;
    procedure AnswerPull(const APeer: string; AProof: UInt64; const AText: string);
    procedure AcceptPage(const AText: string);
    function MemberNumber(const AChat: TChatInfo; const APeer: string): Integer;
    function MemberList(const AChat: TChatInfo): TArray<string>;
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
    FLastSync, FLastSecurityPoll: UInt64;
    FGroupSecurity: TObjectDictionary<string, TGroupSecurity>;
    FReadGroupLink: TReadGroupLink;
    FContacts: TDictionary<string, TContact>;
    FFriends: TDictionary<string, TFriendRequest>;
    FPeers: TPeerList;
    FProfilePeers: TDictionary<string, IPeer>;
    FProfileVersion: UInt64;
    FOnFriendConfirmed: TSessionFriendConfirmed;
    FOnPeerOffline: TSessionFriendConfirmed;
    FAllowDirect: TAllowDirectPeer;
    FChats: TDictionary<string, TChatInfo>;
    FLastIncoming: TDictionary<string, Int64>;
    FLastMessages: TDictionary<string, TChatMessage>;
    FStore: IChatStore;
    FSessions: ISessionManager;
    FPool: ICommDataPool;
    FOutbound: ICommSender;
    function LastIncoming(const AId: string; const ALast: TChatMessage): Int64;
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
    function ContactDisplayName(const AContact: TContact): string;
    function AttachmentChat(const AChatId, ADraftPeer: string; out ANewChat: Boolean): TChatInfo;
    function SendChatMessage(const AChat: TChatInfo; AMessage: TChatMessage;
      ANewChat: Boolean): Integer;
    function DirectInfo(const APeerId: string): TChatInfo;
    procedure SaveChat(const AChanged: TChatInfo; ADeleteHistory: Boolean = False);
    function Monitor(const AChat: TChatInfo): TGroupSecurity;
    procedure RefreshGroupSecurity(ANow: UInt64);
    procedure ReceiveSecurity(const APeerId: string; const APayload: TBytes);
    procedure SyncGroups;
    procedure SyncFriends;
    procedure SendFriendState(const ARequest: TFriendRequest; ADecision: Integer);
    procedure ReceiveFriend(const APeerId: string; const APayload: TBytes);
    procedure SaveFriend(const ARequest: TFriendRequest);
    procedure RestoreFriends;
    function OwnedGroup(const AChatId: string): TChatInfo;
  public
    constructor Create(const AId: string; const AStore: IChatStore;
      const ASessions: ISessionManager; APeers: TPeerList);
    destructor Destroy; override;
    procedure Pump;
    property OnReadGroupLink: TReadGroupLink write FReadGroupLink;
    procedure AllowProfilePeer(const APeerId: string);
    function ProfilePeerIds: TArray<string>;
    function IsProfilePeer(const APeerId: string): Boolean;
    function ReceiveProfile(const APeerId, AText: string): Boolean;
    property OnFriendConfirmed: TSessionFriendConfirmed write FOnFriendConfirmed;
    property OnPeerOffline: TSessionFriendConfirmed write FOnPeerOffline;
    property AllowDirect: TAllowDirectPeer write FAllowDirect;
    function FriendProfiles: TArray<TPeerProfile>;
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
    procedure PeerChanged(const APeer: TConnectionPeer);
    function OpenChat(const APeerId, AChatId: string; AIsGroup: Boolean): Boolean;
    function GetReceiveInPin: ICommReceiver;
    property ReceiveInPin: ICommReceiver read GetReceiveInPin;
    property SendOutPin: ICommSender write FOutbound;
    procedure SyncReady;
    function LocalEpoch(const AChat: string): Int64;
    function ChatRpc(const APeer: string; AProof: UInt64; const AText: string): Boolean;
    property SyncSession: TSessionManager write FSyncSession;
    property SignChat: TFunc<TBytes, string> write FSignChat;
    property VerifyChat: TFunc<TBytes, string, string, Boolean> write FVerifyChat;
    property DataPool: ICommDataPool write FPool;
    procedure Receive(const AData: ICommData);
  end;

implementation

uses
  System.JSON, System.Hash, System.NetEncoding, Winapi.Windows, P2P.Json, P2P.Protocol,
  P2P.DirectChatSession, P2P.GroupChatSession, P2P.Peer;

const
  GroupSyncInterval = 1500;
  SECURITY_POLL_MS = 500;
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

function VoiceSummary(const AVoice: TBytes): string; forward;

{$REGION '聊天记录同步'}

{作用：绑定签名内容。使用位置：群原作者签名及历史核验。实现方法：固定域、身份、代次、序号、类型和原始载荷。写入时间：2026-12-23 22:26。}
function ChatProofBytes(const AChat: string; const ARow: TChatMessage): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(Format('Netel.Chat.1/%s/%s/%d/%d/%d/%d/%d/',
    [AChat, ARow.Sender, ARow.MemberId, ARow.Epoch, ARow.MessageSeq, ARow.Audience, Ord(ARow.Kind)]));
  case ARow.Kind of
    cmImage: Result := Result + ARow.ImageData;
    cmVoice: Result := Result + ARow.VoiceData;
  else
    Result := Result + TEncoding.UTF8.GetBytes(ARow.Body);
  end;
end;

{作用：还原成员映射。使用位置：消息导入。实现方法：群主名册或双方规范 GUID 顺序。写入时间：2026-12-23 22:26。}
function TChatService.MemberList(const AChat: TChatInfo): TArray<string>;
begin
  if AChat.IsGroup then
    Exit(AChat.MemberHistory);
  Result := AChat.Members;
  if (Length(Result) = 2) and (CompareStr(Result[0], Result[1]) > 0) then
    Result := [AChat.Members[1], AChat.Members[0]];
end;

{作用：查发送人的编号。使用位置：收发入口。实现方法：从最近加入记录反查。写入时间：2026-12-23 22:26。}
function TChatService.MemberNumber(const AChat: TChatInfo; const APeer: string): Integer;
var
  AList: TArray<string>;
  AIndex: Integer;
begin
  AList := MemberList(AChat);
  for AIndex := High(AList) downto 0 do
    if AList[AIndex] = APeer then
      Exit(AIndex + 1);
  raise EArgumentException.Create('Missing chat member');
end;

{作用：绑定发送代。使用位置：会话打开。实现方法：从当前可写序列读取。写入时间：2026-12-23 22:26。}
function TChatService.LocalEpoch(const AChat: string): Int64;
begin
  Result := FStore.ChatEpoch(AChat, MemberNumber(FChats[AChat], FId));
end;

{作用：授权拉取。使用位置：发起、应答和导入前。实现方法：逐页验证来源与当前双方成员资格。写入时间：2026-12-23 22:26。}
function TChatService.SyncAllowed(const APeer, AChat: string; AProof: UInt64;
  out AInfo: TChatInfo): Boolean;
begin
  Result := Assigned(FSyncSession) and FSyncSession.MatchesRpcProof(APeer, AProof) and
    (APeer <> FId) and FContacts.ContainsKey(APeer);
  if not Result then
    Exit;
  if not FChats.TryGetValue(AChat, AInfo) then
  begin
    if not IsProfilePeer(APeer) or (AChat <> TDirectChatSession.SharedId(FId, APeer)) then
      Exit(False);
    AInfo := DirectInfo(APeer);
  end;
  Result := not AInfo.Closed and TGroupChatSession.HasMember(AInfo.Members, APeer) and
    TGroupChatSession.HasMember(AInfo.Members, FId) and
    (AInfo.IsGroup or (IsProfilePeer(APeer) and (AChat = TDirectChatSession.SharedId(FId, APeer)) and
      (not Assigned(FAllowDirect) or FAllowDirect(APeer))));
end;

{作用：唤醒同步。使用位置：好友及通道就绪。实现方法：合并短时间内的上线通知。写入时间：2026-12-23 22:44。}
procedure TChatService.SyncReady;
var
  ADue: UInt64;
begin
  ADue := GetTickCount64 + 500;
  if (FSyncPoll = 0) or (FSyncPoll > ADue) then
    FSyncPoll := ADue;
end;

{作用：安排增量轮询。使用位置：聊天 Pump。实现方法：单个在途请求，按认证代次丢弃过期任务。写入时间：2026-12-23 22:26。}
procedure TChatService.PumpSync(ANow: UInt64);
var
  AContact: TContact;
  AInfo: TChatInfo;
  AItem: TSyncRequest;
  AParams, ARequest: TJSONObject;
  AText: string;
begin
  if not Assigned(FSyncSession) or (ANow < FSyncDeadline) then
    Exit;
  FSyncDeadline := 0;
  if (FSyncQueue.Count = 0) and (ANow >= FSyncPoll) then
  begin
    FSyncPoll := ANow + 30000;
    for AContact in FContacts.Values do
    begin
      if not AContact.Online then
        Continue;
      AItem := Default(TSyncRequest);
      AItem.Peer := AContact.Id;
      AItem.Proof := FSyncSession.ReadGroupLink(AItem.Peer).Generation;
      if not FSyncSession.MatchesRpcProof(AItem.Peer, AItem.Proof) then
        Continue;
      AItem.Mode := 'streams';
      if IsProfilePeer(AItem.Peer) then
      begin
        AItem.Chat := TDirectChatSession.SharedId(FId, AItem.Peer);
        FSyncQueue.Enqueue(AItem);
      end;
      for AInfo in FChats.Values do
        if AInfo.IsGroup and not AInfo.Closed and TGroupChatSession.HasMember(AInfo.Members, AItem.Peer) then
        begin
          AItem.Chat := AInfo.Id;
          AItem.Revision := AInfo.Revision;
          FSyncQueue.Enqueue(AItem);
        end;
    end;
  end;
  if FSyncQueue.Count = 0 then
    Exit;
  FSync := FSyncQueue.Dequeue;
  if not SyncAllowed(FSync.Peer, FSync.Chat, FSync.Proof, AInfo) or
    (AInfo.Revision <> FSync.Revision) then
    Exit;
  if FSyncId = High(Integer) then
    FSyncId := 0;
  Inc(FSyncId);
  ARequest := TJSONObject.Create;
  try
    ARequest.AddPair('jsonrpc', '2.0');
    ARequest.AddPair('method', 'PullMessages');
    ARequest.AddPair('id', TJSONNumber.Create(-FSyncId));
    AParams := TJSONObject.Create;
    ARequest.AddPair('params', AParams);
    AParams.AddPair('chat', FSync.Chat);
    AParams.AddPair('revision', IntToStr(FSync.Revision));
    AParams.AddPair('mode', FSync.Mode);
    AParams.AddPair('ranges', FSync.Ranges);
    AParams.AddPair('after', IntToStr(FSync.Cursor));
    AParams.AddPair('upper', IntToStr(FSync.Upper));
    AParams.AddPair('limit', '32');
    AParams.AddPair('offset', IntToStr(Length(FSync.Fragment)));
    AText := ARequest.ToJSON;
  finally
    ARequest.Free;
  end;
  {$IFDEF CHAT_SYNC_VERIFY}
  Writeln('request ', FSync.Mode, ' ', FSync.Ranges, ' cursor ', FSync.Cursor);
  Flush(Output);
  {$ENDIF}
  FSyncDeadline := ANow + 5000;
  try
    FSyncSession.SendRpc(FSync.Peer, srkRequest, AText, FSync.Proof);
  except
    on AError: EInvalidOpException do
      OutputDebugString(PChar('chat.pull_queue ' + AError.Message));
  end;
end;

{作用：响应查询。使用位置：Session 0 请求。实现方法：按授权和上限查询一页。写入时间：2026-12-23 22:26。}
procedure TChatService.AnswerPull(const APeer: string; AProof: UInt64; const AText: string);
var
  AJson: TJSONValue;
  AParams, AReply, AResult: TJSONObject;
  AInfo: TChatInfo;
  AId, ALimit, AOffset, ALength: Integer;
  ANext, AUpper: Int64;
  APage, AChat, AWire, ADigest: string;
begin
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    if not (AJson is TJSONObject) then
      Exit;
    AId := AJson.GetValue<Integer>('id');
    AParams := AJson.GetValue<TJSONObject>('params');
    AChat := AParams.GetValue<string>('chat');
    if (AId >= 0) or not SyncAllowed(APeer, AChat, AProof, AInfo) or
      (AInfo.Revision <> StrToInt(AParams.GetValue<string>('revision'))) then
      Exit;
    ALimit := StrToInt(AParams.GetValue<string>('limit'));
    AOffset := StrToInt(AParams.GetValue<string>('offset'));
    APage := FStore.SyncPage(AChat, AParams.GetValue<string>('mode'), AParams.GetValue<string>('ranges'),
        StrToInt64(AParams.GetValue<string>('after')), StrToInt64(AParams.GetValue<string>('upper')),
        ALimit, MemberNumber(AInfo, APeer), ANext, AUpper);
    if (AOffset < 0) or (AOffset >= Length(APage)) then
      Exit;
    ALength := Length(APage) - AOffset;
    repeat
      if (AOffset > 0) or (ALength < Length(APage)) then
        ADigest := THashSHA2.GetHashString(APage);
      if CharInSet(APage[AOffset + ALength], [#13]) or
        ((Ord(APage[AOffset + ALength]) >= $D800) and (Ord(APage[AOffset + ALength]) <= $DBFF)) then
        Dec(ALength);
      AReply := TJSONObject.Create;
      try
        AReply.AddPair('jsonrpc', '2.0');
        AReply.AddPair('id', TJSONNumber.Create(AId));
        AResult := TJSONObject.Create;
        AReply.AddPair('result', AResult);
        AResult.AddPair('next', IntToStr(ANext));
        AResult.AddPair('upper', IntToStr(AUpper));
        AResult.AddPair('digest', ADigest);
        AResult.AddPair('total', IntToStr(Length(APage)));
        AResult.AddPair('page', Copy(APage, AOffset + 1, ALength));
        AWire := AReply.ToJSON;
      finally
        AReply.Free;
      end;
      if TEncoding.UTF8.GetByteCount(AWire) <= 136 * 1024 then
        Break;
      ALength := ALength div 2;
    until ALength = 0;
    if ALength > 0 then
      FSyncSession.SendRpc(APeer, srkResponse, AWire, AProof);
  finally
    AJson.Free;
  end;
end;

{作用：限制导入的记录。使用位置：收到数据页。实现方法：逐行比对本次请求的闭区间。写入时间：2026-12-23 22:42。}
function RequestedChatRow(const ARanges: string; const ARow: TChatMessage): Boolean;
var
  ARange: string;
  AParts: TArray<string>;
begin
  for ARange in ARanges.Split([';']) do
  begin
    AParts := ARange.Split([',']);
    if (Length(AParts) = 4) and (StrToInt(AParts[0]) = ARow.MemberId) and
      (StrToInt64(AParts[1]) = ARow.Epoch) and (ARow.MessageSeq >= StrToInt64(AParts[2])) and
      (ARow.MessageSeq <= StrToInt64(AParts[3])) then
      Exit(True);
  end;
  Result := False;
end;

{作用：处理匹配的响应。使用位置：通讯所有者线程。实现方法：检查代次、会话和作者后推进游标。写入时间：2026-12-23 22:28。}
procedure TChatService.AcceptPage(const AText: string);
var
  AJson: TJSONValue;
  AResult: TJSONObject;
  AInfo: TChatInfo;
  AItem: TSyncRequest;
  APage, ABatch: string;
  ANext, AUpper: Int64;
begin
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    if not (AJson is TJSONObject) or (AJson.GetValue<Integer>('id') <> -FSyncId) then
      Exit;
    FSyncDeadline := 0;
    if not SyncAllowed(FSync.Peer, FSync.Chat, FSync.Proof, AInfo) or
      (AInfo.Revision <> FSync.Revision) then
      Exit;
    AResult := AJson.GetValue<TJSONObject>('result');
    ANext := StrToInt64(AResult.GetValue<string>('next'));
    AUpper := StrToInt64(AResult.GetValue<string>('upper'));
    if ((ANext <> 0) and (ANext <= FSync.Cursor)) or (AUpper < 0) or
      ((FSync.Upper <> 0) and (AUpper <> FSync.Upper)) then
      Exit;
    APage := AResult.GetValue<string>('page');
    var ATotal := StrToInt(AResult.GetValue<string>('total'));
    var ADigest := AResult.GetValue<string>('digest');
    if (ATotal > 620000) or (APage = '') or (Length(APage) + Length(FSync.Fragment) > ATotal) or
      ((FSync.Fragment <> '') and (FSync.Digest <> ADigest)) then
      Exit;
    APage := FSync.Fragment + APage;
    if Length(APage) < ATotal then
    begin
      if (Length(ADigest) <> 64) or (FSyncQueue.Count > 256) then
        Exit;
      AItem := FSync;
      AItem.Upper := AUpper;
      AItem.Fragment := APage;
      AItem.Digest := ADigest;
      FSyncQueue.Enqueue(AItem);
      Exit;
    end;
    if (ADigest <> '') and (ADigest <> THashSHA2.GetHashString(APage)) then
      Exit;
    FSync.Fragment := '';
    FSync.Digest := '';
    if FSync.Mode = 'streams' then
    begin
      var ABatches := FStore.NeededRanges(FSync.Chat, APage);
      if (Length(ABatches) > 0) and (FSync.Cursor = 0) and not FStore.HasChatStreams(FSync.Chat) then
      begin
        AItem := FSync;
        AItem.Mode := 'all';
        AItem.Upper := AUpper;
        FSyncQueue.Enqueue(AItem);
        Exit;
      end;
      for ABatch in ABatches do
      begin
        AItem := FSync;
        AItem.Mode := 'ranges';
        AItem.Cursor := 0;
        AItem.Upper := 0;
        AItem.Ranges := ABatch;
        if FSyncQueue.Count < 1024 then
          FSyncQueue.Enqueue(AItem);
      end;
    end
    else
    begin
      if FStore.ImportPage(AInfo.Id, FId, APage, MemberList(AInfo),
        {作用：校验单行。使用位置：历史导入。实现方法：比对范围、成员边界和第三方签名。写入时间：2026-12-23 22:44。}
        function(ARow: TChatMessage): Boolean
        begin
          Result := False;
          if ((FSync.Mode <> 'all') and not RequestedChatRow(FSync.Ranges, ARow)) or
            (ARow.Audience < MemberNumber(AInfo, FId)) or (ARow.Audience < ARow.MemberId) or
            (ARow.Audience > Length(MemberList(AInfo))) then
            Exit;
          case ARow.Kind of
            cmImage: Result := (Length(ARow.VoiceData) = 0) and (ARow.Body = '[图片]') and IsChatJpeg(ARow.ImageData);
            cmVoice: Result := (Length(ARow.ImageData) = 0) and (VoiceSummary(ARow.VoiceData) <> '');
            cmText: Result := (Trim(ARow.Body) <> '') and (Length(ARow.ImageData) = 0) and (Length(ARow.VoiceData) = 0);
          end;
          {$IFDEF CHAT_SYNC_VERIFY}
          Writeln('row ', ARow.MemberId, ' proof ', Length(ARow.AuthorProof), ' bytes ', Length(ARow.Body));
          {$ENDIF}
          if Result and AInfo.IsGroup and (ARow.Sender <> FSync.Peer) then
            Result := Assigned(FVerifyChat) and FVerifyChat(ChatProofBytes(AInfo.Id, ARow),
              ARow.Sender, ARow.AuthorProof);
        end) then
      begin
        if not FChats.ContainsKey(AInfo.Id) then
          SaveChat(AInfo);
        FLastMessages.Remove(AInfo.Id);
        FLastIncoming.AddOrSetValue(AInfo.Id, -1);
        Inc(FVersion);
        if Assigned(FIncomingChatHandler) then
          FIncomingChatHandler(AInfo.Id);
      end;
    end;
    if (ANext = 0) and (FSync.Mode = 'all') then
      SyncReady;
    if ANext > 0 then
    begin
      AItem := FSync;
      AItem.Cursor := ANext;
      AItem.Upper := AUpper;
      FSyncQueue.Enqueue(AItem);
    end;
  finally
    AJson.Free;
  end;
end;

{作用：分派历史同步。使用位置：Session 0。实现方法：匹配方法或负请求号，异常隔离在单页内。写入时间：2026-12-23 22:28。}
function TChatService.ChatRpc(const APeer: string; AProof: UInt64; const AText: string): Boolean;
var
  ARequest: Boolean;
begin
  ARequest := AText.StartsWith('{"jsonrpc":"2.0","method":"PullMessages"');
  Result := ARequest or AText.StartsWith('{"jsonrpc":"2.0","id":-');
  if not Result then
    Exit;
  try
    {$IFDEF CHAT_SYNC_VERIFY}
    Writeln('received ', ARequest, ' ', Length(AText));
    {$ENDIF}
    if ARequest then
      AnswerPull(APeer, AProof, AText)
    else if (FSyncDeadline <> 0) and (APeer = FSync.Peer) and (AProof = FSync.Proof) then
      AcceptPage(AText);
  except
    on AError: Exception do
    begin
      {$IFDEF CHAT_SYNC_VERIFY}
      Writeln('chat.pull ', AError.ClassName, ' ', AError.Message);
      Flush(Output);
      {$ENDIF}
      OutputDebugString(PChar('chat.pull ' + AError.Message));
    end;
  end;
end;

{$ENDREGION}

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
    else if (Length(APayload) > 0) and (APayload[0] = Byte(Ord(GroupSecurityCommand))) then
      ReceiveSecurity(AContext.PeerId, APayload)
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
  const ASessions: ISessionManager; APeers: TPeerList);
var
  AIncoming: TIncomingSequence;
begin
  inherited Create;
  FId := AId;
  FStore := AStore;
  FSessions := ASessions;
  FContacts := TDictionary<string, TContact>.Create;
  FGroupSecurity := TObjectDictionary<string, TGroupSecurity>.Create([doOwnsValues]);
  FChats := TDictionary<string, TChatInfo>.Create;
  FLastIncoming := TDictionary<string, Int64>.Create;
  FLastMessages := TDictionary<string, TChatMessage>.Create;
  FFriends := TDictionary<string, TFriendRequest>.Create;
  FPeers := APeers;
  FProfilePeers := TDictionary<string, IPeer>.Create;
  FSyncQueue := TQueue<TSyncRequest>.Create;
  FBoardQueue := TQueue<TPendingBoard>.Create;
  FChatWrites := TQueue<TPendingChatWrite>.Create;
  Restore;
  RestoreFriends;
  for AIncoming in FStore.ReadIncomingSequences('') do
    FLastIncoming.AddOrSetValue(AIncoming.ChatId, AIncoming.Sequence);
end;

{ Purpose: Release local state. Usage: Shutdown after the event loop stops.
  Method: Free dictionaries and let managed references finalize. }
destructor TChatService.Destroy;
begin
  FSyncQueue.Free;
  FBoardQueue.Free;
  FChatWrites.Free;
  FProfilePeers.Free;
  FFriends.Free;
  FLastIncoming.Free;
  FLastMessages.Free;
  FGroupSecurity.Free;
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
  if AChanged.IsGroup then
    FSyncPoll := GetTickCount64 + 800;
  if AChanged.IsGroup and (AChanged.Closed or not FChats.TryGetValue(AChanged.Id, AChat) or
    (AChanged.Revision <> AChat.Revision)) then
  begin
    FGroupSecurity.Remove(AChanged.Id);
    FLastSecurityPoll := 0;
  end;
  FChats.AddOrSetValue(AChanged.Id, AChanged);
  Inc(FVersion);
end;

{作用：取得当前群版本的报告缓存。使用位置：群控制接收和轮询。
 实现方法：只为包含本机的活动群创建对象。写入时间：2026-12-21 20:30。}
function TChatService.Monitor(const AChat: TChatInfo): TGroupSecurity;
begin
  if not AChat.IsGroup or AChat.Closed or (Length(AChat.Members) > GROUP_MEMBER_LIMIT) or
    not TGroupChatSession.HasMember(AChat.Members, FId) then
    Exit(nil);
  if not FGroupSecurity.TryGetValue(AChat.Id, Result) then
  begin
    Result := TGroupSecurity.Create(AChat.Id, FId, AChat.Revision, AChat.Members);
    FGroupSecurity.Add(AChat.Id, Result);
  end;
end;

{作用：接收群链路状态。使用位置：可靠 Session 0。
 实现方法：仅向已知群转交本群成员的当前连接报告。写入时间：2026-12-21 20:30。}
procedure TChatService.ReceiveSecurity(const APeerId: string; const APayload: TBytes);
var
  AChat: TChatInfo;
  AMonitor: TGroupSecurity;
begin
  if not Assigned(FReadGroupLink) or not FChats.TryGetValue(TGroupSecurity.ReadId(APayload), AChat) or
    not TGroupChatSession.HasMember(AChat.Members, APeerId) then
    Exit;
  AMonitor := Monitor(AChat);
  if Assigned(AMonitor) then
    AMonitor.Receive(APeerId, APayload, FReadGroupLink(APeerId), GetTickCount64);
end;

{作用：同步群加密状态。使用位置：通讯线程 Pump。
 实现方法：变更时通知快照，复用同一份载荷逐成员提交。写入时间：2026-12-21 20:30。}
procedure TChatService.RefreshGroupSecurity(ANow: UInt64);
var
  AChat: TChatInfo;
  AMonitor: TGroupSecurity;
  APayload: TBytes;
  AIndex: Integer;
begin
  if not Assigned(FReadGroupLink) then
    Exit;
  for AChat in FChats.Values do
  begin
    AMonitor := Monitor(AChat);
    if not Assigned(AMonitor) then
      Continue;
    if AMonitor.Refresh(FReadGroupLink, ANow, APayload) then
      Inc(FVersion);
    if Length(APayload) > 0 then
      for AIndex := 0 to High(AChat.Members) do
        if AMonitor.CanReport(AIndex) then
          Submit(AChat.Members[AIndex], '', True, APayload, True);
  end;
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
  PumpSync(ANow);
  if (FLastSecurityPoll = 0) or (ANow - FLastSecurityPoll >= SECURITY_POLL_MS) then
  begin
    FLastSecurityPoll := ANow;
    RefreshGroupSecurity(ANow);
  end;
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

{作用：在业务层解析联系人显示名。使用位置：联系人快照和新建私聊。
 实现方法：优先采用已授权的好友资料，缺省沿用本地联系人名称或节点标识。写入时间：2026-12-30 21:36。}
function TChatService.ContactDisplayName(const AContact: TContact): string;
var
  APeer: IPeer;
begin
  Result := '';
  TMonitor.Enter(FProfilePeers);
  try
    FProfilePeers.TryGetValue(AContact.Id, APeer);
  finally
    TMonitor.Exit(FProfilePeers);
  end;
  if Assigned(APeer) then
    Result := APeer.Profile.Name;
  if Result = '' then
    Result := AContact.Name;
  if Result = '' then
    Result := AContact.Id;
end;

{ Purpose: Present contacts. Usage: The UI renders Peer choices.
  Method: Return a snapshot of the contact values. }
function TChatService.Contacts: TArray<TContact>;
begin
  Result := FContacts.Values.ToArray;
  for var AI := 0 to High(Result) do
    Result[AI].Name := ContactDisplayName(Result[AI]);
end;

{作用：保持收信排名独立于发信摘要。使用位置：会话快照。
 实现方法：新增收信标为 -1，优先复用最新消息序号，同一轮又发信时才单独回查。写入时间：2026-12-21 23:07。}
function TChatService.LastIncoming(const AId: string; const ALast: TChatMessage): Int64;
var
  AItem: TIncomingSequence;
begin
  if not FLastIncoming.TryGetValue(AId, Result) then
    Exit(0);
  if Result >= 0 then
    Exit;
  Result := ALast.Sequence;
  if ALast.Outgoing then
  begin
    Result := 0;
    for AItem in FStore.ReadIncomingSequences(AId) do
      Result := AItem.Sequence;
  end;
  FLastIncoming.AddOrSetValue(AId, Result);
end;

{作用：发布会话及最近一条消息。使用位置：通讯所有者发布快照。
 实现方法：复制成员数组并在会话缓存缺失时查询一条历史。写入时间：2026-12-05 00:55（补注）。}
function TChatService.Chats: TArray<TChatInfo>;
var
  AIndex, AVisibleCount: Integer;
  AHistory: TArray<TChatMessage>;
  ALast: TChatMessage;
  AMonitor: TGroupSecurity;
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
    Result[AVisibleCount].MemberHistory := Copy(Result[AIndex].MemberHistory);
    Result[AVisibleCount].Recipients := nil;
    if FGroupSecurity.TryGetValue(Result[AIndex].Id, AMonitor) then
      Result[AVisibleCount].GroupSecurity := AMonitor.Summary;
    Result[AVisibleCount].LastMessage := ALast;
    Result[AVisibleCount].LastIncomingSequence := LastIncoming(Result[AIndex].Id, ALast);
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
  FLastIncoming.Remove(AChatId);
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
  Result.Title := ContactDisplayName(AContact);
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
  AChat.MemberHistory := [FId];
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
  if AKnown then
  begin
    if Length(AOld.MemberHistory) > Length(AChat.MemberHistory) then
      Exit;
    for var AHistoryIndex := 0 to High(AOld.MemberHistory) do
      if AOld.MemberHistory[AHistoryIndex] <> AChat.MemberHistory[AHistoryIndex] then
        Exit;
  end;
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

{作用：合并连接状态与业务联系人。使用位置：会话层通知端点或在线状态变化。
 实现方法：只更新连接字段，保留已有资料，名称由好友资料流程维护。补注时间：2026-12-30 21:31。}
procedure TChatService.PeerChanged(const APeer: TConnectionPeer);
var
  APrevious, AContact: TContact;
  AChanged: Boolean;
begin
  AChanged := not FContacts.TryGetValue(APeer.Id, APrevious) or
    (APrevious.Endpoint.IP <> APeer.Endpoint.IP) or (APrevious.Endpoint.Port <> APeer.Endpoint.Port);
  AContact := APrevious;
  AContact.Id := APeer.Id;
  AContact.Endpoint := APeer.Endpoint;
  AContact.Online := APeer.Online;
  if AChanged then
    SaveContact(AContact);
  FContacts.AddOrSetValue(APeer.Id, AContact);
  if APeer.Online and not APrevious.Online then
    SyncReady;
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
  Result := (AChatId = TDirectChatSession.SharedId(FId, APeerId)) and
    (not Assigned(FAllowDirect) or FAllowDirect(APeerId));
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
  if not AChat.IsGroup and Assigned(FAllowDirect) then
    for APeerId in AChat.Members do
      if (APeerId <> FId) and not FAllowDirect(APeerId) then
        raise EInvalidOpException.Create('账号好友关系已停止，无法发送设备私聊');
  AMessage.MemberId := MemberNumber(AChat, FId);
  AMessage.Audience := Length(MemberList(AChat));
  AMessage.Sender := FId;
  AMessage.Outgoing := True;
  if ANewChat then
    SaveChat(AChat);
  if FStore.SaveOutgoing(AChat.Id, AMessage,
    {作用：签署群消息。使用位置：提交事务。实现方法：用分配后的代次和序号生成签名。写入时间：2026-12-23 22:44。}
    function(ARow: TChatMessage): string
    begin
      Result := '';
      if AChat.IsGroup and Assigned(FSignChat) then
        Result := FSignChat(ChatProofBytes(AChat.Id, ARow));
    end) then
    FSessions.CloseChat(AChat.Id);
  FLastMessages.Remove(AChat.Id);
  Inc(FVersion);
  case AMessage.Kind of
    cmImage:
      APayload := EncodeChatMessage(AMessage.MessageSeq, cmImage, AMessage.ImageData);
    cmVoice:
      APayload := EncodeChatMessage(AMessage.MessageSeq, cmVoice, AMessage.VoiceData);
  else
    APayload := EncodeChatMessage(AMessage.MessageSeq, cmText, TEncoding.UTF8.GetBytes(AMessage.Body));
  end;
  if AChat.IsGroup then
    APayload := TBytes.Create(0, 254, Byte(AMessage.Audience), Byte(AMessage.Audience shr 8),
      Byte(Length(AMessage.AuthorProof))) + TNetEncoding.Base64.DecodeStringToBytes(AMessage.AuthorProof) + APayload;
  ASize := Length(APayload);
  for APeerId in AChat.Members do
    if (APeerId <> FId) and
      FSessions.CanQueueText(APeerId, AChat.Id, ASize, True) then
      ATargets := ATargets + [APeerId];
  for ATarget := 0 to High(ATargets) do
  begin
    APeerId := ATargets[ATarget];
    Submit(APeerId, AChat.Id, AChat.IsGroup, APayload, True);
  end;
  Result := Length(ATargets);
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
  AMessage.Epoch := AContext.ChatEpoch;
  AMessage.MemberId := MemberNumber(FChats[AContext.ChatId], AContext.PeerId);
  AMessage.Audience := 2;
  if AContext.IsGroup and (Length(APayload) > 5) and (APayload[0] = 0) and (APayload[1] = 254) then
  begin
    AMessage.Audience := APayload[2] + Integer(APayload[3]) * 256;
    if (AMessage.Audience > Length(FChats[AContext.ChatId].MemberHistory)) or
      (AMessage.Audience < MemberNumber(FChats[AContext.ChatId], FId)) or
      (AMessage.Audience < AMessage.MemberId) or not (APayload[4] in [0, 88]) then
      Exit;
    AOffset := 5;
    if APayload[4] = 88 then
    begin
      if Length(APayload) <= 69 then
        Exit;
      AMessage.AuthorProof := TNetEncoding.Base64String.EncodeBytesToString(Copy(APayload, 5, 64));
      Inc(AOffset, 64);
    end;
    APayload := Copy(APayload, AOffset, Length(APayload) - AOffset);
  end
  else if AContext.IsGroup and ((Length(APayload) < 2) or (APayload[0] <> 0) or
    (APayload[1] <> Byte(Ord(cmBoard)))) then
    Exit;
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
    TGroupChatSession.HasMember(AChat.Members, APeerId) and
    (AChat.IsGroup or not Assigned(FAllowDirect) or FAllowDirect(APeerId));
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
    FLastIncoming.AddOrSetValue(AWrite.ChatId, -1);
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
  if Assigned(FAllowDirect) and not FAllowDirect(APeerId) then
    raise EInvalidOpException.Create('请先在账号好友中恢复关系');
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
  APeer: IPeer;
begin
  AId := UpperCase(APeerId);
  TMonitor.Enter(FProfilePeers);
  try
    if not FProfilePeers.TryGetValue(AId, APeer) then
      Exit;
  finally
    TMonitor.Exit(FProfilePeers);
  end;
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
  APeer.UpdateProfile(Default(TPeerProfile), [pfName, pfSlogan, pfAvatar]);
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

{作用：登记已确认好友。使用位置：加载好友表或通过申请。
 实现方法：把原数据库缓存加载至连接使用的 Peer。写入时间：2026-12-20。}
procedure TChatService.AllowProfilePeer(const APeerId: string);
var
  AId: string;
  APeer: IPeer;
  AProfile: TPeerProfile;
begin
  AId := UpperCase(APeerId);
  if not ValidId(AId) or SameText(AId, FId) or IsProfilePeer(AId) then
    Exit;
  APeer := FPeers.Ensure(AId, Default(TPeerEndpoint), False);
  if not DecodePeerProfile(AId, FStore.ReadState('P:' + AId), AProfile) then
  begin
    AProfile := Default(TPeerProfile);
    AProfile.Encoded := FStore.ReadState('R:' + AId);
  end;
  if APeer.UpdateProfile(AProfile, [pfName, pfSlogan, pfAvatar]) then
    Inc(FProfileVersion);
  TMonitor.Enter(FProfilePeers);
  try
    FProfilePeers.Add(AId, APeer);
  finally
    TMonitor.Exit(FProfilePeers);
  end;
end;

{作用：取得已确认好友列表。使用位置：本机 Peer 筛选通知目标。
 实现方法：在关系索引的短锁内复制 GUID。写入时间：2026-12-20。}
function TChatService.ProfilePeerIds: TArray<string>;
begin
  TMonitor.Enter(FProfilePeers);
  try
    Result := FProfilePeers.Keys.ToArray;
  finally
    TMonitor.Exit(FProfilePeers);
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

{作用：提交对端资料。使用位置：通讯所有者取回有效的好友资料响应。
 实现方法：按好友关系取同一 Peer，持久化成功后更新快照版本。写入时间：2026-12-20。}
function TChatService.ReceiveProfile(const APeerId, AText: string): Boolean;
var
  AId: string;
  AProfile: TPeerProfile;
  APeer: IPeer;
begin
  AId := UpperCase(APeerId);
  TMonitor.Enter(FProfilePeers);
  try
    FProfilePeers.TryGetValue(AId, APeer);
  finally
    TMonitor.Exit(FProfilePeers);
  end;
  Result := Assigned(APeer) and DecodePeerProfile(AId, AText, AProfile);
  if not Result then
    Exit;
  if APeer.UpdateProfile(AProfile, [pfName, pfSlogan, pfAvatar],
    procedure(ACommitted: TPeerProfile)
    begin
      FStore.WriteState('P:' + ACommitted.PeerId, AText);
    end) then
    Inc(FProfileVersion);
end;

{作用：发布好友资料的只读视图。使用位置：通讯 Worker。
 实现方法：从好友索引持有的 Peer 读取快照，由 Worker 按版本发布。写入时间：2026-12-20。}
function TChatService.FriendProfiles: TArray<TPeerProfile>;
var
  APeer: IPeer;
  AProfile: TPeerProfile;
  ACount: Integer;
begin
  ACount := 0;
  SetLength(Result, FProfilePeers.Count);
  for APeer in FProfilePeers.Values do
  begin
    AProfile := APeer.Profile;
    if (AProfile.Name = '') and (AProfile.Encoded = '') then
      Continue;
    Result[ACount] := AProfile;
    Inc(ACount);
  end;
  SetLength(Result, ACount);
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
  if not FContacts.ContainsKey(APeerId) or (Length(APayload) > 1800) or
    (Assigned(FAllowDirect) and not FAllowDirect(APeerId)) then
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
