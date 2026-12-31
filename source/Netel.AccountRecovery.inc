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
    (FConnection.ExecSQLScalar('select count(*) from NETEL_ACCOUNT_MESSAGE') <> 0) or
    (FConnection.ExecSQLScalar('select count(*) from CHAT_MESSAGE') <> 0) then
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
    AStored := VarToStr(FConnection.ExecSQLScalar('select CONTENT from APP_STATE where STATE_KEY=?',
      ['netel-recovered-peer']));
    if (AStored <> '') and (AStored <> AManager) then
      raise EInvalidOpException.Create('此安装已导入另一个主控设备');
    FConnection.StartTransaction;
    try
      SaveRoster(Result);
      FConnection.ExecSQL('update or insert into NETEL_LOCAL_ACCOUNT_KEY ' +
        '(ACCOUNT_ID,PROTECTED_SIGNING_KEY) values (?,?) matching (ACCOUNT_ID)', [Result.AccountId,
          TNetEncoding.Base64.EncodeBytesToString(ASigner.Protect(StringToGUID(Result.AccountId)))]);
      FConnection.ExecSQL('update or insert into APP_STATE (STATE_KEY,CONTENT) values (?,?) matching (STATE_KEY)',
        ['K:' + AManager, TNetEncoding.Base64.EncodeBytesToString(ADevice.Protect(StringToGUID(AManager)))]);
      FConnection.ExecSQL('insert into NETEL_LOCAL_IDENTITY (PEER_ID,HOME_ACCOUNT_ID) values (?,?)',
        [AManager, Result.AccountId]);
      FConnection.ExecSQL('update or insert into APP_STATE (STATE_KEY,CONTENT) values (?,?) matching (STATE_KEY)',
        ['L:' + AManager, EncodePeerProfile(AProfile)]);
      FConnection.ExecSQL('update or insert into APP_STATE (STATE_KEY,CONTENT) values (?,?) matching (STATE_KEY)',
        ['netel-recovered-peer', AManager]);
      FConnection.Commit;
    except
      FConnection.Rollback;
      raise;
    end;
  finally
    ADevice.Free;
    ASigner.Free;
  end;
end;
