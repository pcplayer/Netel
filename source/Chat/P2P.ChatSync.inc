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
