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
      FLocal.AddChatTarget(AMsg.Id, ADevice.PeerId, ADevice.CertificateId, ACopy);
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
  FLocal.WriteChatScope(AMsg.Id, FRoster.AccountId, AOther, ALink, AMsg.Sender = FRoster.AccountId);
  if (AAuthor = GUIDToString(FPeer.Id)) and (AOther <> FRoster.AccountId) then
    PlanTargets(AMsg, AAuthor, AOther, False);
  PlanTargets(AMsg, AAuthor, FRoster.AccountId, True);
end;

{作用：投递当前设备的私聊与已读状态。使用位置：账号投递轮询。
 实现方法：仅为账号尚未收到的信补建新设备目标，按证书过滤并分页重试。写入时间：2026-12-29 01:00。}
procedure TNetelAccounts.PumpDelivery(const APeer, AKey, AAccount: string; const ASend: TAccountTransport);
var
  ACert, ALocal, AOther, AId, AWire, ALink: string;
  ACopy: Boolean;
  ACount: Integer;
begin
  ALocal := GUIDToString(FPeer.Id);
  ACopy := AAccount = FRoster.AccountId;
  ACert := FLocal.DeviceCertificate(APeer, AAccount);
  if ACert = '' then
    Exit;
  if not ACopy then
  begin
    ALink := LinkId(AAccount);
    if ALink = '' then
      Exit;
    FLocal.AddMissingTargets(APeer, ACert, ALocal, FRoster.AccountId, AAccount, ALink);
  end;
  ACount := 0;
  var AOffset := 0;
  repeat
    var ARows := FLocal.DeliveryTargets(APeer, ACert, FRoster.AccountId, ACopy, AOffset);
    Inc(AOffset, Length(ARows));
    for var AStoredRow in ARows do
    begin
      if ACount >= 8 then
        Exit;
      AId := AStoredRow.Id;
      AOther := AStoredRow.Other;
      if (ACopy or (AOther = AAccount)) and (AStoredRow.Link = LinkId(AOther)) then
      begin
        if AStoredRow.Acked then
          AWire := ACCOUNT_READ + '{"id":"' + AId + '"}}'
        else
          AWire := ACCOUNT_TEXT_PUSH + '{"wire":"' + AStoredRow.Wire + '"}}';
        if not ASend(APeer, AKey, AWire) then
          Exit;
        Inc(ACount);
      end;
    end;
    if Length(ARows) < 8 then
      Break;
  until ACount >= 8;
end;

{作用：核实私聊回执。使用位置：认证后的 AccountReceipt。
 实现方法：核对当前目标、证书期及关系期，区分本人副本和对方送达。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.ProcessReceipt(const APeer, AAccount, AId: string);
var
  AOther, ALink: string;
  ACopy: Boolean;
begin
  AOther := FLocal.ChatPartner(AId, FRoster.AccountId);
  ALink := LinkId(AOther);
  ACopy := AAccount = FRoster.AccountId;
  if (ALink = '') or (not ACopy and (AAccount <> AOther)) then
    Exit;
  var AChanged := False;
  FLocal.Transact(
    procedure
    begin
      if FLocal.AcknowledgeTarget(AId, APeer, ACopy, ALink) = 1 then
      begin
        if not ACopy or (AOther = FRoster.AccountId) then
          FLocal.MarkDelivered(AId);
        FLocal.RecordDelivery(AId, APeer);
        AChanged := True;
      end;
    end);
  if AChanged then
    Inc(FChatVersion);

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
  if FLocal.MarkReadThrough(FRoster.AccountId, AOther, ASequence) > 0 then
  begin
    Inc(FChatVersion);
    FNextDelivery := 0;
  end;
end;

{作用：生成账号未读及回执状态。使用位置：会话列表快照。
 实现方法：按当前账号隔离，原发端只采信目标账号的收件回执。写入时间：2026-12-29 01:01。}
procedure TNetelAccounts.FillChatState(var AChat: TChatInfo);
var
  ADelivered: Boolean;
begin
  AChat.UnreadCount := FLocal.UnreadCount(FRoster.AccountId, AChat.OtherAccountId);
  if not AChat.LastMessage.Outgoing then
    Exit;
  if AChat.LastMessage.Sender <> GUIDToString(FPeer.Id) then
  begin
    AChat.DeliveryText := '本人设备同步';
    Exit;
  end;
  if not FLocal.TryDeliveryState(AChat.LastMessage.Id, LinkId(AChat.OtherAccountId), ADelivered) then
    Exit;
  if ADelivered then
    AChat.DeliveryText := '已送达'
  else
  begin
    AChat.DeliveryText := '待投递';
    if (AChat.OtherAccountId = FRoster.AccountId) and (Length(AChat.Members) = 1) then
      AChat.DeliveryText := '仅本机保存';
  end;
end;
