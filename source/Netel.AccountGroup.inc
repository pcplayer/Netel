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
  AOwner := VarToStr(FConnection.ExecSQLScalar('select OWNER_ID from NETEL_ACCOUNT_GROUP where GROUP_ID=?',
    [AId]));
  if AOwner = '' then
    Exit;
  AWire := VarToStr(FConnection.ExecSQLScalar('select WIRE from NETEL_ACCOUNT_GROUP where GROUP_ID=?',
    [AId]));
  AOwnerKey := ReadRoster(AOwner).PublicKey;
  if AOwnerKey <> '' then
    Result := DecodeGroup(AWire, AOwnerKey);
end;

{作用：列出本库已知的账号群。使用位置：聊天视图和分发。
 实现方法：逐个加载经过验证的名单版本。写入时间：2026-12-27 01:50。}
function TNetelAccounts.Groups: TArray<TAccountGroup>;
var
  AQuery: TFDQuery;
  AGroup: TAccountGroup;
begin
  Result := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select GROUP_ID from NETEL_ACCOUNT_GROUP order by GROUP_ID';
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AGroup := ReadGroup(AQuery.Fields[0].AsString);
      if AGroup.Id <> '' then
        Result := Result + [AGroup];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：核对名单转交来源。使用位置：群内设备名单同步。
 实现方法：用已验证的群主和群成员账号公钥约束引荐。写入时间：2026-12-27 01:50。}
function TNetelAccounts.GroupIntroduces(const AOwner, AAccount, APublicKey: string): Boolean;
begin
  Result := FConnection.ExecSQLScalar('select count(*) from NETEL_ACCOUNT_GROUP G ' +
    'join NETEL_ACCOUNT_GROUP_MEMBER M on M.GROUP_ID=G.GROUP_ID ' +
    'join NETEL_ACCOUNT_GROUP_MEMBER L on L.GROUP_ID=G.GROUP_ID ' +
    'where G.OWNER_ID=? and G.CLOSED=0 and M.ACCOUNT_ID=? and M.PUBLIC_KEY=? and L.ACCOUNT_ID=?',
    [AOwner, AAccount, APublicKey, FRoster.AccountId]) <> 0;
end;

{作用：提交群状态和成员席位。使用位置：群主保存或接收群更新。
 实现方法：同一事务推进版本并替换成员从表。写入时间：2026-12-27 01:50。}
procedure TNetelAccounts.WriteGroup(const AGroup: TAccountGroup);
var
  AExisting: TAccountGroup;
  AMember: TAccountGroupMember;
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
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('update or insert into NETEL_ACCOUNT_GROUP ' +
      '(GROUP_ID,OWNER_ID,GROUP_NAME,REVISION,CLOSED,WIRE) values (?,?,?,?,?,?) matching (GROUP_ID)',
      [AGroup.Id, AGroup.Owner, AGroup.Name, AGroup.Revision, Ord(AGroup.Closed), AGroup.Wire]);
    FConnection.ExecSQL('delete from NETEL_ACCOUNT_GROUP_MEMBER where GROUP_ID=?', [AGroup.Id]);
    if (AGroup.Owner = FRoster.AccountId) and IsManager then
      for AMember in AExisting.Members do
        if GroupMemberKey(AGroup, AMember.Id) = '' then
          FConnection.ExecSQL('update or insert into NETEL_ACCOUNT_GROUP_REMOVAL ' +
            '(GROUP_ID,ACCOUNT_ID,PUBLIC_KEY,WIRE) values (?,?,?,?) matching (GROUP_ID,ACCOUNT_ID)',
            [AGroup.Id, AMember.Id, AMember.PublicKey, AGroup.Wire]);
    for AMember in AGroup.Members do
    begin
      FConnection.ExecSQL('insert into NETEL_ACCOUNT_GROUP_MEMBER (GROUP_ID,ACCOUNT_ID,PUBLIC_KEY) values (?,?,?)',
        [AGroup.Id, AMember.Id, AMember.PublicKey]);
      if AGroup.Owner = FRoster.AccountId then
        FConnection.ExecSQL('delete from NETEL_ACCOUNT_GROUP_REMOVAL where GROUP_ID=? and ACCOUNT_ID=?',
          [AGroup.Id, AMember.Id]);
    end;
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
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
  AMember.Id := VarToStr(FConnection.ExecSQLScalar('select ACCOUNT_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?',
    [APeer]));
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
  AQuery: TFDQuery;
  ARoster: TAccountRoster;
  APeer, AKey: string;
begin
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select ACCOUNT_ID,PUBLIC_KEY,WIRE from NETEL_ACCOUNT_GROUP_REMOVAL';
    AQuery.Open;
    while not AQuery.Eof do
    begin
      ARoster := ReadRoster(AQuery.Fields[0].AsString);
      if ARoster.PublicKey = AQuery.Fields[1].AsString then
        for APeer in DeviceIds(ARoster.AccountId) do
        begin
          AKey := DeviceKey(ARoster, APeer);
          if AKey <> '' then
            ATransport(APeer, AKey, ACCOUNT_GROUP_STATE + '{"wire":"' + AQuery.Fields[2].AsString + '"}}');
        end;
      AQuery.Next;
    end;
  finally
    AQuery.Free;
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
  AQuery: TFDQuery;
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
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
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
          AQuery.SQL.Text := 'select first 4 M.WIRE from NETEL_ACCOUNT_MESSAGE M where M.GROUP_ID=:group ' +
            'and M.GROUP_REVISION=:revision and M.AUTHOR_PEER=:me and not exists ' +
            '(select 1 from NETEL_ACCOUNT_DELIVERY D where D.MESSAGE_ID=M.MESSAGE_ID and D.PEER_ID=:peer) ' +
            'order by M.LOCAL_SEQ';
          AQuery.Params[0].AsString := AGroup.Id;
          AQuery.Params[1].AsLargeInt := AGroup.Revision;
          AQuery.Params[2].AsString := ALocal;
          AQuery.Params[3].AsString := APeer;
          AQuery.Open;
          try
            while not AQuery.Eof do
            begin
              if not ATransport(APeer, AKey, ACCOUNT_GROUP_TEXT + '{"wire":"' +
                AQuery.Fields[0].AsString + '"}}') then
                Break;
              AQuery.Next;
            end;
          finally
            AQuery.Close;
          end;
        end;
      end;
    end;
  finally
    AQuery.Free;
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
  AQuery: TFDQuery;
  ARow: TChatMessage;
begin
  Result := nil;
  if (ALimit < 1) or (ALimit > 1000) then
    Exit;
  if ABefore = 0 then
    ABefore := High(Int64);
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select first ' + IntToStr(ALimit) +
      ' M.LOCAL_SEQ,M.MESSAGE_ID,M.AUTHOR_ACCOUNT,A.ACCOUNT_NAME,M.BODY,M.SENT_AT ' +
      'from NETEL_ACCOUNT_MESSAGE M join NETEL_ACCOUNT A on M.AUTHOR_ACCOUNT=A.ACCOUNT_ID ' +
      'where M.GROUP_ID=:group and M.LOCAL_SEQ<:before order by M.LOCAL_SEQ desc';
    AQuery.Params[0].AsString := Copy(AChat, Length(ACCOUNT_GROUP_PREFIX) + 1, MaxInt);
    AQuery.Params[1].AsLargeInt := ABefore;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      ARow := Default(TChatMessage);
      ARow.Sequence := AQuery.Fields[0].AsLargeInt;
      ARow.Id := AQuery.Fields[1].AsString;
      ARow.Outgoing := AQuery.Fields[2].AsString = FRoster.AccountId;
      ARow.Sender := AQuery.Fields[2].AsString;
      ARow.SenderName := AQuery.Fields[3].AsString;
      ARow.Body := AQuery.Fields[4].AsString;
      ARow.StoredAt := UnixToDateTime(AQuery.Fields[5].AsLargeInt, False);
      Result := [ARow] + Result;
      AQuery.Next;
    end;
  finally
    AQuery.Free;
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
