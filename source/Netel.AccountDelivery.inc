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
      FConnection.ExecSQL('insert into NETEL_CHAT_TARGET (MESSAGE_ID,PEER_ID,CERT_ID,COPY_ONLY,ACKED,READ_ACK) ' +
        'values (?,?,?,?,false,false)', [AMsg.Id, ADevice.PeerId, ADevice.CertificateId, ACopy]);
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
  FConnection.ExecSQL('insert into NETEL_CHAT_SCOPE (MESSAGE_ID,OWNER_ID,OTHER_ID,LINK_ID,IS_READ,DELIVERED) ' +
    'values (?,?,?,?,?,false)', [AMsg.Id, FRoster.AccountId, AOther, ALink, AMsg.Sender = FRoster.AccountId]);
  if (AAuthor = GUIDToString(FPeer.Id)) and (AOther <> FRoster.AccountId) then
    PlanTargets(AMsg, AAuthor, AOther, False);
  PlanTargets(AMsg, AAuthor, FRoster.AccountId, True);
end;

{作用：投递当前设备的私聊与已读状态。使用位置：账号投递轮询。
 实现方法：仅为账号尚未收到的信补建新设备目标，按证书过滤并分页重试。写入时间：2026-12-29 01:00。}
procedure TNetelAccounts.PumpDelivery(const APeer, AKey, AAccount: string; const ASend: TAccountTransport);
var
  AQuery: TFDQuery;
  ACert, ALocal, AOther, AId, AWire, ALink: string;
  ACopy: Boolean;
  ACount: Integer;
begin
  ALocal := GUIDToString(FPeer.Id);
  ACopy := AAccount = FRoster.AccountId;
  ACert := VarToStr(FConnection.ExecSQLScalar('select CERTIFICATE_ID from NETEL_ACCOUNT_DEVICE ' +
    'where PEER_ID=? and ACCOUNT_ID=?', [APeer, AAccount]));
  if ACert = '' then
    Exit;
  if not ACopy then
  begin
    ALink := LinkId(AAccount);
    if ALink = '' then
      Exit;
    FConnection.ExecSQL('insert into NETEL_CHAT_TARGET (MESSAGE_ID,PEER_ID,CERT_ID,COPY_ONLY,ACKED,READ_ACK) ' +
      'select M.MESSAGE_ID,cast(? as char(38)),cast(? as char(38)),false,false,false ' +
      'from NETEL_ACCOUNT_MESSAGE M join NETEL_CHAT_SCOPE S on S.MESSAGE_ID=M.MESSAGE_ID ' +
      'where M.AUTHOR_PEER=? and M.AUTHOR_ACCOUNT=? and M.TARGET_ACCOUNT=? and S.OWNER_ID=? ' +
      'and S.LINK_ID=? and S.DELIVERED=false and not exists ' +
      '(select 1 from NETEL_CHAT_TARGET T where T.MESSAGE_ID=M.MESSAGE_ID and T.PEER_ID=?)',
      [APeer, ACert, ALocal, FRoster.AccountId, AAccount, FRoster.AccountId, ALink, APeer]);
  end;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select M.MESSAGE_ID,M.WIRE,S.OTHER_ID,S.LINK_ID,T.ACKED from NETEL_CHAT_TARGET T ' +
      'join NETEL_CHAT_SCOPE S on S.MESSAGE_ID=T.MESSAGE_ID join NETEL_ACCOUNT_MESSAGE M on M.MESSAGE_ID=T.MESSAGE_ID ' +
      'where T.PEER_ID=:peer and T.CERT_ID=:cert and S.OWNER_ID=:owner and T.COPY_ONLY=:iscopy and ' +
      '(T.ACKED=false or (T.COPY_ONLY=true and S.IS_READ=true and T.READ_ACK=false and M.AUTHOR_ACCOUNT<>S.OWNER_ID)) ' +
      'order by M.LOCAL_SEQ';
    AQuery.Params[0].AsString := APeer;
    AQuery.Params[1].AsString := ACert;
    AQuery.Params[2].AsString := FRoster.AccountId;
    AQuery.Params[3].AsBoolean := ACopy;
    AQuery.Open;
    ACount := 0;
    while not AQuery.Eof and (ACount < 8) do
    begin
      AId := AQuery.Fields[0].AsString;
      AOther := AQuery.Fields[2].AsString;
      if (ACopy or (AOther = AAccount)) and (AQuery.Fields[3].AsString = LinkId(AOther)) then
      begin
        if AQuery.Fields[4].AsBoolean then
          AWire := ACCOUNT_READ + '{"id":"' + AId + '"}}'
        else
          AWire := ACCOUNT_TEXT_PUSH + '{"wire":"' + AQuery.Fields[1].AsString + '"}}';
        if not ASend(APeer, AKey, AWire) then
          Break;
        Inc(ACount);
      end;
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：核实私聊回执。使用位置：认证后的 AccountReceipt。
 实现方法：核对当前目标、证书期及关系期，区分本人副本和对方送达。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.ProcessReceipt(const APeer, AAccount, AId: string);
var
  AOther, ALink: string;
  ACopy: Boolean;
begin
  AOther := VarToStr(FConnection.ExecSQLScalar('select OTHER_ID from NETEL_CHAT_SCOPE ' +
    'where MESSAGE_ID=? and OWNER_ID=?', [AId, FRoster.AccountId]));
  ALink := LinkId(AOther);
  ACopy := AAccount = FRoster.AccountId;
  if (ALink = '') or (not ACopy and (AAccount <> AOther)) then
    Exit;
  FConnection.StartTransaction;
  try
    if FConnection.ExecSQL('update NETEL_CHAT_TARGET set ACKED=true where MESSAGE_ID=? and PEER_ID=? ' +
      'and COPY_ONLY=? and ACKED=false and CERT_ID=(select CERTIFICATE_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?) ' +
      'and exists(select 1 from NETEL_CHAT_SCOPE where MESSAGE_ID=? and LINK_ID=?)',
      [AId, APeer, ACopy, APeer, AId, ALink]) = 1 then
    begin
      if not ACopy or (AOther = FRoster.AccountId) then
        FConnection.ExecSQL('update NETEL_CHAT_SCOPE set DELIVERED=true where MESSAGE_ID=?', [AId]);
      FConnection.ExecSQL('update or insert into NETEL_ACCOUNT_DELIVERY (MESSAGE_ID,PEER_ID) values (?,?) ' +
        'matching (MESSAGE_ID,PEER_ID)', [AId, APeer]);
      Inc(FChatVersion);
    end;
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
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
  if FConnection.ExecSQL('update NETEL_CHAT_SCOPE set IS_READ=true where OWNER_ID=? and OTHER_ID=? ' +
    'and IS_READ=false and MESSAGE_ID in (select MESSAGE_ID from NETEL_ACCOUNT_MESSAGE where LOCAL_SEQ<=?)',
    [FRoster.AccountId, AOther, ASequence]) > 0 then
  begin
    Inc(FChatVersion);
    FNextDelivery := 0;
  end;
end;

{作用：生成账号未读及回执状态。使用位置：会话列表快照。
 实现方法：按当前账号隔离，原发端只采信目标账号的收件回执。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.FillChatState(var AChat: TChatInfo);
var
  AState: string;
begin
  AChat.UnreadCount := FConnection.ExecSQLScalar('select count(*) from NETEL_CHAT_SCOPE ' +
    'where OWNER_ID=? and OTHER_ID=? and IS_READ=false', [FRoster.AccountId, AChat.OtherAccountId]);
  if not AChat.LastMessage.Outgoing then
    Exit;
  if AChat.LastMessage.Sender <> GUIDToString(FPeer.Id) then
  begin
    AChat.DeliveryText := '本人设备同步';
    Exit;
  end;
  AState := VarToStr(FConnection.ExecSQLScalar('select case when DELIVERED then 1 else 0 end ' +
    'from NETEL_CHAT_SCOPE where MESSAGE_ID=? and LINK_ID=?', [AChat.LastMessage.Id, LinkId(AChat.OtherAccountId)]));
  if AState = '1' then
    AChat.DeliveryText := '已送达'
  else if AState = '0' then
  begin
    AChat.DeliveryText := '待投递';
    if (AChat.OtherAccountId = FRoster.AccountId) and (Length(AChat.Members) = 1) then
      AChat.DeliveryText := '仅本机保存';
  end;
end;
