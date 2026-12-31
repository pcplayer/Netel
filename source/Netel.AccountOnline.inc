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
  AQuery: TFDQuery;
  APeer, AId: string;
  AHome: TAccountRoster;
  AIndex: Integer;
begin
  APeer := GUIDToString(FPeer.Id);
  FHomeId := VarToStr(FConnection.ExecSQLScalar(
    'select HOME_ACCOUNT_ID from NETEL_LOCAL_IDENTITY where PEER_ID=?', [APeer]));
  if FHomeId <> '' then
    Exit;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select ACCOUNT_ID from NETEL_LOCAL_ACCOUNT_KEY';
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AId := AQuery.Fields[0].AsString;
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
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
  if FHomeId = '' then
    raise ELocalAccountProofError.Create('未找到本机独立账号，请核对原账号');
  FConnection.ExecSQL('insert into NETEL_LOCAL_IDENTITY (PEER_ID,HOME_ACCOUNT_ID) values (?,?)',
    [APeer, FHomeId]);
end;

{作用：核对老库的转出证明。使用位置：回填本机归属。
 实现方法：验证已完成的本机申请及原账号签名。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.CheckTransferHistory(const AHome: TAccountRoster);
var
  ARequest, ARelease: TJSONObject;
  AText: string;
begin
  AText := VarToStr(FConnection.ExecSQLScalar('select first 1 JOIN_REQUEST from NETEL_ACCOUNT_PAIRING ' +
    'where ACCOUNT_ID=? and DIRECTION=? and octet_length(RECEIPT)>0 order by EXPIRES_AT desc',
    [AHome.AccountId, PAIR_OUTGOING]));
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
  Result := VarToStr(FConnection.ExecSQLScalar('select ACCOUNT_NAME from NETEL_ACCOUNT where ACCOUNT_ID=?',
    [FHomeId]));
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
  FConnection.StartTransaction;
  try
    SaveRoster(ARoster);
    SaveRoster(AHome);
    FConnection.ExecSQL('update NETEL_ACCOUNT_OPERATION set PHASE=? where PHASE in (?,?)',
      ['closed', 'confirm', 'begin']);
    FConnection.ExecSQL('delete from NETEL_ACCOUNT_OPERATION where OP_ID=? and PHASE=?', [AOp.Id, 'restore']);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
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
var
  AQuery: TFDQuery;
begin
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.Open('select TRANSFER_ID,ACCOUNT_ID,SENDER_CERTIFICATE_ID,TARGET_CERTIFICATE_ID from NETEL_ACCOUNT_FILE_TARGET');
    while not AQuery.Eof do
    begin
      FFileRules.Add(AQuery.Fields[0].AsString, AQuery.Fields[1].AsString +
        AQuery.Fields[2].AsString + AQuery.Fields[3].AsString);
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：登记账号文件任务。使用位置：设备发送。
 实现方法：先核对用户选择时的范围再持久化。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.BindFile(const AId, APeer, AToken: string);
begin
  if (AToken = '') or (AToken <> DeviceToken(APeer)) then
    raise EInvalidOpException.Create('设备归属已变化，请重新选择');
  FConnection.ExecSQL('insert into NETEL_ACCOUNT_FILE_TARGET ' +
    '(TRANSFER_ID,ACCOUNT_ID,SENDER_CERTIFICATE_ID,TARGET_CERTIFICATE_ID) values (?,?,?,?)',
    [AId, FRoster.AccountId, Copy(AToken, 39, 38), Copy(AToken, 77, 38)]);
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
var
  AQuery: TFDQuery;
begin
  Result := Default(TOperation);
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.Open('select PEER_ID,PEER_KEY,PHASE,EXPIRES_AT,PAYLOAD from NETEL_ACCOUNT_OPERATION where OP_ID=?',[AId]);
    if AQuery.Eof then
      Exit;
    Result.Id := AId;
    Result.Peer := AQuery.Fields[0].AsString;
    Result.Key := AQuery.Fields[1].AsString;
    Result.Phase := AQuery.Fields[2].AsString;
    Result.Expires := AQuery.Fields[3].AsLargeInt;
    Result.Data := AQuery.Fields[4].AsString;
  finally
    AQuery.Free;
  end;
end;

{作用：读取在途控制任务。使用位置：启动和重试。
 实现方法：排除终态，收发双方按同一事务编号重放结果。写入时间：2026-12-28 02:50。}
function TNetelAccounts.Operations: TArray<TOperation>;
var
  AQuery: TFDQuery;
begin
  Result := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.Open('select OP_ID from NETEL_ACCOUNT_OPERATION where PHASE not in (''closed'',''active'',''acked'')');
    while not AQuery.Eof do
    begin
      Result := Result + [Operation(AQuery.Fields[0].AsString)];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

{作用：持久化配对阶段。使用位置：账号控制入口。
 实现方法：更新后唤醒通讯线程下一次投递。写入时间：2026-12-28 02:50。}
procedure TNetelAccounts.SaveOperation(const AOp: TOperation);
begin
  FConnection.ExecSQL('update or insert into NETEL_ACCOUNT_OPERATION ' +
    '(OP_ID,PEER_ID,PEER_KEY,PHASE,EXPIRES_AT,PAYLOAD) values (?,?,?,?,?,?) matching (OP_ID)',
    [AOp.Id, AOp.Peer, AOp.Key, AOp.Phase, AOp.Expires, AOp.Data]);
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
    AName := VarToStr(FConnection.ExecSQLScalar('select PEER_NAME from P2P_PEER where PEER_ID=?',[APeer]));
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
