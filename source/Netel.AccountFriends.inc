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
  Result := VarToStr(FConnection.ExecSQLScalar('select ACCOUNT_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?',
    [APeer]));
end;

{作用：读取单方关系版本。使用位置：关系合并。实现方法：删除时返回负版本，缺失返回零。写入时间：2026-12-29 00:56。}
function TNetelAccounts.Edge(const AOwner, AOther: string): Int64;
begin
  Result := StrToInt64Def(VarToStr(FConnection.ExecSQLScalar(
    'select case when IS_DELETED or IS_BLOCKED then -REVISION else REVISION end from NETEL_FRIEND_EDGE ' +
    'where OWNER_ID=? and OTHER_ID=?', [AOwner, AOther])), 0);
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
    (FConnection.ExecSQLScalar('select count(*) from P2P_PEER where PEER_ID=? and PUBLIC_KEY=? ' +
      'and IS_FRIEND=true', [APeer, AKey]) = 1);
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
      if (ARevision = ACurrent) and (VarToStr(FConnection.ExecSQLScalar(
        'select WIRE from NETEL_FRIEND_EDGE where OWNER_ID=? and OTHER_ID=?', [AOwner, AOther])) <> AWire) then
        raise EConvertError.Create('同版本好友状态冲突');
      Exit;
    end;
    FConnection.ExecSQL('update or insert into NETEL_FRIEND_EDGE ' +
      '(OWNER_ID,OTHER_ID,REVISION,IS_DELETED,IS_BLOCKED,WIRE) values (?,?,?,?,?,?) matching (OWNER_ID,OTHER_ID)',
      [AOwner, AOther, ARevision, AState <> 'active', AState = 'blocked', AWire]);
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
      AWire := VarToStr(FConnection.ExecSQLScalar('select WIRE from NETEL_FRIEND_EDGE ' +
        'where OWNER_ID=? and OTHER_ID=?', [FRoster.AccountId, AOther]))
    else
      AWire := VarToStr(FConnection.ExecSQLScalar('select WIRE from NETEL_FRIEND_EDGE ' +
        'where OWNER_ID=? and OTHER_ID=?', [AOther, FRoster.AccountId]));
    if AWire <> '' then
      ASend(APeer, AKey, FRIEND_CHANGE + '{"wire":"' + AWire + '"}}');
  end;
end;

{作用：找出仍需首次关联的设备好友。使用位置：通讯线程周期任务。
 实现方法：先发一次性挑战，双端均为已确认好友才交换签名资料。写入时间：2026-12-29 00:57。}
procedure TNetelAccounts.PumpFriends(ANow: UInt64; const ASend: TAccountTransport);
var
  AQuery: TFDQuery;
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
    AQuery := TFDQuery.Create(nil);
    try
      AQuery.Connection := FConnection;
      AQuery.SQL.Text := 'select PEER_ID,PUBLIC_KEY from P2P_PEER where IS_FRIEND=true and PUBLIC_KEY is not null';
      AQuery.Open;
      while not AQuery.Eof do
      begin
        APeer := AQuery.Fields[0].AsString;
        AKey := AQuery.Fields[1].AsString;
        AQuery.Next;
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
    finally
      AQuery.Free;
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
          AHash := VarToStr(FConnection.ExecSQLScalar('select TICKET_HASH from NETEL_HANDOFF ' +
            'where LOCAL_PEER=? and REMOTE_PEER=? and OTHER_PEER=?', [ALocal, ADevice.PeerId, APeer]));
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
        FConnection.ExecSQL('update or insert into NETEL_HANDOFF (LOCAL_PEER,REMOTE_PEER,OTHER_PEER,TICKET_HASH) ' +
          'values (?,?,?,?) matching (LOCAL_PEER,REMOTE_PEER,OTHER_PEER)', [ALocal, APeer, ATarget, AHash]);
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
