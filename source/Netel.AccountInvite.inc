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
  AQuery: TFDQuery;
  AContact: TAccountContact;
begin
  Result := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := 'select P.PEER_ID,P.PEER_NAME from P2P_PEER P ' +
      'where P.PUBLIC_KEY is not null and char_length(P.PUBLIC_KEY)>0 and P.PEER_ID<>:local ' +
      'and not exists (select 1 from NETEL_ACCOUNT_DEVICE D where D.PEER_ID=P.PEER_ID ' +
      'and D.ACCOUNT_ID=:account) order by P.PEER_NAME,P.PEER_ID';
    AQuery.Params[0].AsString := GUIDToString(FPeer.Id);
    AQuery.Params[1].AsString := FRoster.AccountId;
    AQuery.Open;
    while not AQuery.Eof do
    begin
      AContact.Id := AQuery.Fields[0].AsString;
      AContact.Name := AQuery.Fields[1].AsString;
      Result := Result + [AContact];
      AQuery.Next;
    end;
  finally
    AQuery.Free;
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
