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
  AIP := VarToStr(FConnection.ExecSQLScalar('select coalesce(LAN_IP,WAN_IP) from P2P_PEER where PEER_ID=?',
    [AHint]));
  APort := VarToStr(FConnection.ExecSQLScalar('select coalesce(LAN_PORT,WAN_PORT) from P2P_PEER where PEER_ID=?',
    [AHint]));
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
      AStored := VarToStr(FConnection.ExecSQLScalar('select ACCOUNT_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?',
        [APeer]));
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
    APrevious := VarToStr(FConnection.ExecSQLScalar('select TICKET from NETEL_PEER_INTRO where LOCAL_PEER=? ' +
      'and REMOTE_PEER=?', [ALocal, Result.Peer]));
    if APrevious <> Result.Ticket then
    begin
      FConnection.ExecSQL('update or insert into NETEL_PEER_INTRO (LOCAL_PEER,REMOTE_PEER,TICKET) ' +
        'values (?,?,?) matching (LOCAL_PEER,REMOTE_PEER)', [ALocal, Result.Peer, Result.Ticket]);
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
  ATicket := VarToStr(FConnection.ExecSQLScalar('select TICKET from NETEL_PEER_INTRO ' +
    'where LOCAL_PEER=? and REMOTE_PEER=?', [GUIDToString(FPeer.Id), APeer]));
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
  AKey := VarToStr(FConnection.ExecSQLScalar('select PUBLIC_KEY from NETEL_ACCOUNT where ACCOUNT_ID=?',
    [AAccount]));
  if AKey = '' then
    Exit;
  AData := VarToStr(FConnection.ExecSQLScalar('select SIGNED_ROSTER from NETEL_ACCOUNT_ROSTER where ACCOUNT_ID=?',
    [AAccount]));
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
var
  AQuery: TFDQuery;
begin
  Result := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select PEER_ID from NETEL_ACCOUNT_DEVICE where ACCOUNT_ID=:account';
    AQuery.ParamByName('account').AsString := AAccount;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      Result := Result + [AQuery.Fields[0].AsString];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：读取证书声明的设备公钥。使用位置：账号归属检查和撤销通知。
 实现方法：通过本地归属从表定位账号并核认证书。写入时间：2026-12-27 00:53。}
function TNetelAccounts.CertifiedPeerKey(const APeer: string): string;
var
  AAccount: string;
begin
  AAccount := VarToStr(FConnection.ExecSQLScalar('select ACCOUNT_ID from NETEL_ACCOUNT_DEVICE ' +
    'where PEER_ID=?', [APeer]));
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
  FConnection.StartTransaction;
  try
    SaveRoster(ARoster);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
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
  AQuery: TFDQuery;
  AContact: TAccountContact;
begin
  Result := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select A.ACCOUNT_ID,A.ACCOUNT_NAME,L.REVISION,L.IS_DELETED,L.IS_BLOCKED,' +
      'R.REVISION,R.IS_DELETED from NETEL_ACCOUNT A left join NETEL_FRIEND_EDGE L ' +
      'on L.OWNER_ID=:me and L.OTHER_ID=A.ACCOUNT_ID left join NETEL_FRIEND_EDGE R ' +
      'on R.OWNER_ID=A.ACCOUNT_ID and R.OTHER_ID=:local where (A.ACCOUNT_ID=:self or L.REVISION is not null ' +
      'or R.REVISION is not null) and exists (select 1 from NETEL_ACCOUNT_DEVICE D ' +
      'where D.ACCOUNT_ID=A.ACCOUNT_ID) order by A.ACCOUNT_NAME,A.ACCOUNT_ID';
    AQuery.Params[0].AsString := FRoster.AccountId;
    AQuery.Params[1].AsString := FRoster.AccountId;
    AQuery.Params[2].AsString := FRoster.AccountId;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AContact.Id := AQuery.Fields[0].AsString;
      AContact.Name := AQuery.Fields[1].AsString;
      AContact.Revision := AQuery.Fields[2].AsLargeInt;
      AContact.Deleted := AQuery.Fields[3].AsBoolean;
      AContact.Blocked := AQuery.Fields[4].AsBoolean;
      AContact.Active := (AContact.Id = FRoster.AccountId) or
        ((AContact.Revision > 0) and not AContact.Deleted and not AQuery.Fields[5].IsNull and
        not AQuery.Fields[6].AsBoolean);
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
      else if AQuery.Fields[6].AsBoolean then
        AContact.Status := '对方已停止联系'
      else if not AContact.Active then
        AContact.Status := '待确认';
      if AIncludeInactive or AContact.Active then
        Result := Result + [AContact];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：读取一个账号会话的近期文字。使用位置：刷新账号聊天。
 实现方法：按当前账号和对方账号过滤最近 100 条。写入时间：2026-12-27 00:53。}
function TNetelAccounts.ReadTexts(const AAccount: string): TArray<TAccountText>;
var
  AQuery: TFDQuery;
  AMessage: TAccountText;
begin
  Result := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select first 100 MESSAGE_ID,AUTHOR_ACCOUNT,TARGET_ACCOUNT,BODY,SENT_AT ' +
      'from NETEL_ACCOUNT_MESSAGE where GROUP_ID is null and ((AUTHOR_ACCOUNT=:me1 and TARGET_ACCOUNT=:target1) ' +
      'or (AUTHOR_ACCOUNT=:target2 and TARGET_ACCOUNT=:me2)) order by SENT_AT desc,MESSAGE_ID desc';
    AQuery.Params[0].AsString := FRoster.AccountId;
    AQuery.Params[1].AsString := AAccount;
    AQuery.Params[2].AsString := AAccount;
    AQuery.Params[3].AsString := FRoster.AccountId;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AMessage.Id := AQuery.Fields[0].AsString;
      AMessage.Sender := AQuery.Fields[1].AsString;
      AMessage.Target := AQuery.Fields[2].AsString;
      AMessage.Body := AQuery.Fields[3].AsString;
      AMessage.SentAt := AQuery.Fields[4].AsLargeInt;
      Result := Result + [AMessage];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：按原始消息身份提交。使用位置：消息发送及接收。
 实现方法：相同签名只保存一次，拒绝相同标识下的另一份内容。写入时间：2026-12-27 00:53。}
procedure TNetelAccounts.StoreText(const AMessage: TAccountText; const AAuthor, AWire: string);
var
  AStored: string;
  AGroup: Variant;
begin
  AStored := VarToStr(FConnection.ExecSQLScalar('select WIRE from NETEL_ACCOUNT_MESSAGE where MESSAGE_ID=?',
    [AMessage.Id]));
  if AStored = AWire then
    Exit;
  if AStored <> '' then
    raise EInvalidOpException.Create('账号消息标识冲突');
  AGroup := Null;
  if AMessage.GroupId <> '' then
    AGroup := AMessage.GroupId;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('insert into NETEL_ACCOUNT_MESSAGE ' +
      '(MESSAGE_ID,AUTHOR_ACCOUNT,TARGET_ACCOUNT,AUTHOR_PEER,SENT_AT,BODY,WIRE,LOCAL_SEQ,GROUP_ID,GROUP_REVISION) ' +
      'values (?,?,?,?,?,?,?,next value for CHAT_SEND_SEQUENCE,?,?)',
      [AMessage.Id, AMessage.Sender, AMessage.Target, AAuthor, AMessage.SentAt, AMessage.Body, AWire,
        AGroup, AMessage.GroupRevision]);
    if AMessage.GroupId = '' then
      SaveScope(AMessage, AAuthor);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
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
  AQuery: TFDQuery;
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
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select first ' + IntToStr(ALimit) +
      ' LOCAL_SEQ,MESSAGE_ID,AUTHOR_ACCOUNT,AUTHOR_PEER,BODY,SENT_AT from NETEL_ACCOUNT_MESSAGE ' +
      'where GROUP_ID is null and LOCAL_SEQ<:before and ((AUTHOR_ACCOUNT=:me1 and TARGET_ACCOUNT=:target1) ' +
      'or (AUTHOR_ACCOUNT=:target2 and TARGET_ACCOUNT=:me2)) order by LOCAL_SEQ desc';
    AQuery.Params[0].AsLargeInt := ABefore;
    AQuery.Params[1].AsString := FRoster.AccountId;
    AQuery.Params[2].AsString := ATarget;
    AQuery.Params[3].AsString := ATarget;
    AQuery.Params[4].AsString := FRoster.AccountId;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      ARow := Default(TChatMessage);
      ARow.Sequence := AQuery.Fields[0].AsLargeInt;
      ARow.Id := AQuery.Fields[1].AsString;
      ARow.Outgoing := AQuery.Fields[2].AsString = FRoster.AccountId;
      ARow.Sender := AQuery.Fields[3].AsString;
      ARow.Body := AQuery.Fields[4].AsString;
      ARow.StoredAt := UnixToDateTime(AQuery.Fields[5].AsLargeInt, False);
      Result := [ARow] + Result;
      AQuery.Next;
    end;
  finally
    AQuery.Free;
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
  AAccount := VarToStr(FConnection.ExecSQLScalar('select ACCOUNT_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?',
    [APeer]));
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
        if FConnection.ExecSQL('update NETEL_CHAT_SCOPE set IS_READ=true where MESSAGE_ID=? ' +
          'and OWNER_ID=? and IS_READ=false', [AMessage.Id, FRoster.AccountId]) > 0 then
          Inc(FChatVersion);
        ATransport(APeer, AKey, ACCOUNT_READ_ACK + '{"id":"' + AMessage.Id + '"}}');
      end
      else
        FConnection.ExecSQL('update NETEL_CHAT_TARGET set READ_ACK=true where MESSAGE_ID=? and PEER_ID=? ' +
          'and COPY_ONLY=true and CERT_ID=(select CERTIFICATE_ID from NETEL_ACCOUNT_DEVICE where PEER_ID=?)',
          [AMessage.Id, APeer, APeer]);
      Exit;
    end;
    if not AReceive then
    begin
      AMessage.Id := TAccountProof.Id(AParams, 'id');
      AGroupId := VarToStr(FConnection.ExecSQLScalar('select GROUP_ID from NETEL_ACCOUNT_MESSAGE ' +
        'where MESSAGE_ID=? and AUTHOR_PEER=? and AUTHOR_ACCOUNT=?', [AMessage.Id, ALocal, FRoster.AccountId]));
      if AGroupId = '' then
      begin
        ProcessReceipt(APeer, AAccount, AMessage.Id);
        Exit;
      end;
      ATarget := VarToStr(FConnection.ExecSQLScalar('select TARGET_ACCOUNT from NETEL_ACCOUNT_MESSAGE ' +
        'where MESSAGE_ID=? and AUTHOR_PEER=? and AUTHOR_ACCOUNT=?',
        [AMessage.Id, ALocal, FRoster.AccountId]));
      if (ATarget <> '') and (((AGroupId = '') and ((AAccount = FRoster.AccountId) or (AAccount = ATarget))) or
        ((AGroupId <> '') and (GroupMemberKey(ReadGroup(AGroupId), AAccount) <> ''))) then
        FConnection.ExecSQL('update or insert into NETEL_ACCOUNT_DELIVERY (MESSAGE_ID,PEER_ID) values (?,?) ' +
          'matching (MESSAGE_ID,PEER_ID)', [AMessage.Id, APeer]);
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
