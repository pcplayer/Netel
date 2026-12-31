const
  CHAT_LAST_NUMBER = (Int64(1) shl 62) - 1;

function ChatRandom(AAlgorithm: Pointer; ABuffer: Pointer; ASize, AFlags: Cardinal): Integer;
  stdcall; external 'bcrypt.dll' name 'BCryptGenRandom';

{作用：识别同键异文。使用位置：重复入库。实现方法：与原始载荷比对，保留首次提交并记录冲突。写入时间：2026-12-23 22:46。}
procedure TMdNetelLocal.CheckDuplicate(AStream: Int64; const AMessage: TChatMessage);
var
  AData: TFDQuery;
  ASame: Boolean;
  AStored, AIncoming: TBytes;
begin
  AData := Query('select MESSAGE_KIND,BODY,IMAGE_DATA,VOICE_DATA from CHAT_MESSAGE ' +
    'where STREAM_ID=:S and MESSAGE_SEQ=:N');
  try
    AData.DisableControls;
    try
      AData.ParamByName('S').Value := AStream;
      AData.ParamByName('N').Value := AMessage.MessageSeq;
      AData.Open;
      ASame := not AData.Eof and (AData.Fields[0].AsInteger = Ord(AMessage.Kind));
      if ASame then
        case AMessage.Kind of
          cmText: ASame := AData.Fields[1].AsWideString = AMessage.Body;
          cmImage:
            begin
              AStored := AData.Fields[2].AsBytes;
              AIncoming := AMessage.ImageData;
            end;
          cmVoice:
            begin
              AStored := AData.Fields[3].AsBytes;
              AIncoming := AMessage.VoiceData;
            end;
        end;
      if ASame and (AMessage.Kind <> cmText) then
        ASame := (Length(AStored) = Length(AIncoming)) and CompareMem(Pointer(AStored), Pointer(AIncoming), Length(AStored));
      if not ASame then
        OutputDebugString(PChar(Format('chat.conflict stream=%d seq=%d', [AStream, AMessage.MessageSeq])));
    finally
      AData.EnableControls;
    end;
  finally
    AData.Free;
  end;
end;

{作用：映射消息代。使用位置：实时与历史入库。实现方法：按三元组查找或创建。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.StreamId(const AChat: string; AMember: Integer; AEpoch: Int64): Int64;
const
  LOOKUP = 'select coalesce(max(STREAM_ID),0) from CHAT_STREAM where CHAT_ID=? and MEMBER_ID=? and EPOCH=?';
begin
  if (AMember <= 0) or (AEpoch = 0) then
    raise EArgumentException.Create('Invalid chat stream');
  Result := Scalar(LOOKUP, [AChat, AMember, AEpoch]);
  if Result <> 0 then
    Exit;
  RunSQL('insert into CHAT_STREAM(CHAT_ID,MEMBER_ID,EPOCH) values(?,?,?)',
    [AChat, AMember, AEpoch]);
  Result := Scalar(LOOKUP, [AChat, AMember, AEpoch]);
end;

{作用：取得或新建当前代。使用位置：开会话和发信。实现方法：仅信任本机写游标。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.ChatEpoch(const AChat: string; AMember: Integer): Int64;
var
  AOwn: Boolean;
  AStream: Int64;
begin
  FLock.Acquire;
  try
    AOwn := not LocalConnection.InTransaction;
    if AOwn then
      LocalConnection.StartTransaction;
    try
      Result := Scalar('select coalesce(max(S.EPOCH),0) from CHAT_LOCAL_SEND L ' +
        'join CHAT_STREAM S on S.STREAM_ID=L.STREAM_ID where L.CHAT_ID=? and L.MEMBER_ID=?',
        [AChat, AMember]);
      if Result = 0 then
      begin
        repeat
          if ChatRandom(nil, @Result, SizeOf(Result), 2) <> 0 then
            raise EInOutError.Create('Cannot generate chat epoch');
        until (Result <> 0) and (Scalar('select count(*) from CHAT_STREAM ' +
          'where CHAT_ID=? and MEMBER_ID=? and EPOCH=?', [AChat, AMember, Result]) = 0);
        AStream := StreamId(AChat, AMember, Result);
        RunSQL('insert into CHAT_LOCAL_SEND(CHAT_ID,MEMBER_ID,STREAM_ID,LAST_SEQ) ' +
          'values(?,?,?,0)', [AChat, AMember, AStream]);
      end;
      if AOwn then
        LocalConnection.Commit;
    except
      if AOwn then
        LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：提交本机消息。使用位置：发送入口。实现方法：同事务增加计数并写入，返回是否换代。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
      const ASign: TFunc<TChatMessage, string>): Boolean;
var
  ALast: Int64;
begin
  FLock.Acquire;
  try
    LocalConnection.StartTransaction;
    try
      AMessage.Epoch := ChatEpoch(AChat, AMessage.MemberId);
      ALast := Scalar('select LAST_SEQ from CHAT_LOCAL_SEND where CHAT_ID=? and MEMBER_ID=?',
        [AChat, AMessage.MemberId]);
      Result := ALast >= CHAT_LAST_NUMBER;
      if Result then
      begin
        RunSQL('delete from CHAT_LOCAL_SEND where CHAT_ID=? and MEMBER_ID=?', [AChat, AMessage.MemberId]);
        AMessage.Epoch := ChatEpoch(AChat, AMessage.MemberId);
        ALast := 0;
      end;
      AMessage.MessageSeq := ALast + 1;
      RunSQL('update CHAT_LOCAL_SEND set LAST_SEQ=? where CHAT_ID=? and MEMBER_ID=?',
        [AMessage.MessageSeq, AChat, AMessage.MemberId]);
      if Assigned(ASign) then
        AMessage.AuthorProof := ASign(AMessage);
      if not AddMessage(AChat, AMessage) then
        raise EInOutError.Create('Duplicate outgoing message');
      LocalConnection.Commit;
    except
      LocalConnection.Rollback;
      raise;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：还原一页。使用位置：同步接收。实现方法：只加载 FireDAC 原生 JSON。写入时间：2026-12-23 22:20。}
procedure TMdNetelLocal.LoadChatPage(ATable: TFDMemTable; const APage: string);
var
  AStream: TStringStream;
begin
  ATable.DisableControls;
  try
    AStream := TStringStream.Create(APage, TEncoding.UTF8);
    try
      ATable.LoadFromStream(AStream, sfJSON);
      ATable.First;
      if ATable.RecordCount > 64 then
        raise EArgumentException.Create('Too many rows');
    finally
      AStream.Free;
    end;
  finally
    ATable.EnableControls;
  end;
end;

{作用：规范化区间。使用位置：RPC 查询。实现方法：只允许有限的十进制数值。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.ChatFilter(const ARanges: string): string;
var
  ARange: string;
  AParts: TArray<string>;
  AMember: Integer;
  AEpoch, AFirst, ALast: Int64;
begin
  Result := '';
  if (ARanges = '') or (Length(ARanges) > 4096) or (Length(ARanges.Split([';'])) > 32) then
    raise EArgumentException.Create('Invalid ranges');
  for ARange in ARanges.Split([';']) do
  begin
    AParts := ARange.Split([',']);
    if Length(AParts) <> 4 then
      raise EArgumentException.Create('Invalid range');
    AMember := StrToInt(AParts[0]);
    AEpoch := StrToInt64(AParts[1]);
    AFirst := StrToInt64(AParts[2]);
    ALast := StrToInt64(AParts[3]);
    if ALast = 0 then
      ALast := CHAT_LAST_NUMBER;
    if (AMember < 1) or (AEpoch = 0) or (AFirst < 1) or (ALast < AFirst) or (ALast > CHAT_LAST_NUMBER) then
      raise EArgumentException.Create('Invalid range bounds');
    if Result <> '' then
      Result := Result + ' or ';
    Result := Result + Format('(S.MEMBER_ID=%d and S.EPOCH=%d and M.MESSAGE_SEQ between %d and %d)',
      [AMember, AEpoch, AFirst, ALast]);
  end;
  Result := ' and (' + Result + ')';
end;

{作用：导出目录或数据。使用位置：PullMessages。实现方法：固定本地行上界，按键翻页，按序列化大小缩页。写入时间：2026-12-23 22:20。}
function TMdNetelLocal.SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
  ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
var
  ASql, AFilter: string;
  AData: TFDQuery;
  ATable: TFDMemTable;
  AStream: TStringStream;
  ALast: Int64;
begin
  FLock.Acquire;
  try
    if (ALimit < 1) or (ALimit > 64) or (AAfter < 0) or (AMax < 0) then
      raise EArgumentException.Create('Invalid chat page');
    AUpper := AMax;
    if AUpper = 0 then
      AUpper := Scalar('select coalesce(max(SEQ_ID),0) from CHAT_MESSAGE where CHAT_ID=?', [AChat]);
    if AMode = 'ranges' then
      AFilter := ChatFilter(ARanges)
    else if not ((AMode = 'streams') or (AMode = 'all')) or (ARanges <> '') then
      raise EArgumentException.Create('Invalid chat query');
    repeat
      if AMode = 'streams' then
        ASql := 'S.STREAM_ID as PAGE_KEY,S.MEMBER_ID,S.EPOCH,min(M.MESSAGE_SEQ) as MIN_SEQ,max(M.MESSAGE_SEQ) as MAX_SEQ ' +
          'from CHAT_STREAM S join CHAT_MESSAGE M on M.STREAM_ID=S.STREAM_ID ' +
          'where S.CHAT_ID=:C and M.AUDIENCE>=:V and M.SEQ_ID<=:U and S.STREAM_ID>:P ' +
          'group by S.STREAM_ID,S.MEMBER_ID,S.EPOCH order by S.STREAM_ID'
      else
        ASql := 'M.SEQ_ID as PAGE_KEY,S.MEMBER_ID,S.EPOCH,M.MESSAGE_SEQ,M.MESSAGE_KIND,M.BODY,M.AUDIENCE,M.AUTHOR_PROOF,' +
          'M.IMAGE_DATA,M.VOICE_DATA from CHAT_MESSAGE M join CHAT_STREAM S on M.STREAM_ID=S.STREAM_ID ' +
          'where M.CHAT_ID=:C and M.AUDIENCE>=:V and M.SEQ_ID<=:U and M.SEQ_ID>:P' + AFilter + ' order by M.SEQ_ID';
      AData := Query(Format('select first %d ', [ALimit]) + ASql);
      try
        AData.DisableControls;
        try
          AData.ParamByName('C').Value := AChat;
          AData.ParamByName('V').Value := AViewer;
          AData.ParamByName('U').Value := AUpper;
          AData.ParamByName('P').Value := AAfter;
          AData.Open;
          ATable := TFDMemTable.Create(nil);
          try
            ATable.DisableControls;
            try
              ATable.CopyDataSet(AData, [coStructure, coRestart, coAppend]);
              ATable.Last;
              ANext := 0;
              if ATable.RecordCount = ALimit then
                ANext := ATable.Fields[0].AsLargeInt;
              AStream := TStringStream.Create('', TEncoding.UTF8);
              try
                ATable.SaveToStream(AStream, sfJSON);
                Result := AStream.DataString;
                ALast := AStream.Size;
              finally
                AStream.Free;
              end;
              if ALast <= 620000 then
                Exit;
              if ALimit = 1 then
                raise EInOutError.CreateFmt('Oversized chat row %d', [ATable.Fields[0].AsLargeInt]);
              ALimit := ALimit div 2;
            finally
              ATable.EnableControls;
            end;
          finally
            ATable.Free;
          end;
        finally
          AData.EnableControls;
        end;
      finally
        AData.Free;
      end;
    until False;
  finally
    FLock.Release;
  end;
end;

{作用：判断是否首次恢复。使用位置：目录查询后。实现方法：主动删除保留发送序列，因此不会触发全量恢复。写入时间：2026-12-23 22:47。}
function TMdNetelLocal.HasChatStreams(const AChat: string): Boolean;
begin
  FLock.Acquire;
  try
    Result := Scalar('select count(*) from CHAT_STREAM where CHAT_ID=?', [AChat]) <> 0;
  finally
    FLock.Release;
  end;
end;

{作用：计算缺口。使用位置：目录入库前。实现方法：合并实收与主动删除的有序区间。写入时间：2026-12-23 22:24。}
function TMdNetelLocal.NeededRanges(const AChat, APage: string): TArray<string>;
var
  ATable: TFDMemTable;
  AData: TFDQuery;
  AFirst, ALast, AValue, AEpoch: Int64;
  AMember: Integer;
  ABatch: string;
  ACount: Integer;

  {作用：加入一个缺口。使用位置：区间扫描。实现方法：每批最多 32 段。写入时间：2026-12-23 22:24。}
  procedure AddGap(AEnd: Int64);
  begin
    if Length(Result) >= 128 then
      Exit;
    if ABatch <> '' then
      ABatch := ABatch + ';';
    ABatch := ABatch + Format('%d,%d,%d,%d', [AMember, AEpoch, AFirst, AEnd]);
    Inc(ACount);
    if ACount = 32 then
    begin
      Result := Result + [ABatch];
      ABatch := '';
      ACount := 0;
    end;
  end;

begin
  FLock.Acquire;
  try
    Result := nil;
    ACount := 0;
    ATable := TFDMemTable.Create(nil);
    try
      ATable.DisableControls;
      try
        LoadChatPage(ATable, APage);
        while not ATable.Eof do
        begin
          AMember := ATable.FieldByName('MEMBER_ID').AsInteger;
          AEpoch := ATable.FieldByName('EPOCH').AsLargeInt;
          ALast := ATable.FieldByName('MAX_SEQ').AsLargeInt;
          if (ALast < 1) or (ALast > CHAT_LAST_NUMBER) or (AMember < 1) or (AEpoch = 0) then
            raise EArgumentException.Create('Invalid chat directory');
          AData := Query('select M.MESSAGE_SEQ from CHAT_MESSAGE M join CHAT_STREAM S on S.STREAM_ID=M.STREAM_ID ' +
            'where S.CHAT_ID=:C and S.MEMBER_ID=:N and S.EPOCH=:E union all ' +
            'select R.MESSAGE_SEQ from CHAT_REMOVED R join CHAT_STREAM S on S.STREAM_ID=R.STREAM_ID ' +
            'where S.CHAT_ID=:C and S.MEMBER_ID=:N and S.EPOCH=:E order by 1');
          try
            AData.DisableControls;
            try
              AData.ParamByName('C').Value := AChat;
              AData.ParamByName('N').Value := AMember;
              AData.ParamByName('E').Value := AEpoch;
              AData.Open;
              AFirst := ATable.FieldByName('MIN_SEQ').AsLargeInt;
              if (AFirst < 1) or (AFirst > ALast) then
                raise EArgumentException.Create('Invalid chat lower bound');
              while not AData.Eof and (AFirst <= ALast) do
              begin
                AValue := AData.Fields[0].AsLargeInt;
                if AValue < AFirst then
                begin
                  AData.Next;
                  Continue;
                end;
                if AValue > ALast then
                  Break;
                if AValue > AFirst then
                  AddGap(AValue - 1);
                AFirst := AValue + 1;
                AData.Next;
              end;
              if AFirst <= ALast then
                AddGap(ALast);
            finally
              AData.EnableControls;
            end;
          finally
            AData.Free;
          end;
          ATable.Next;
        end;
        if ABatch <> '' then
          Result := Result + [ABatch];
      finally
        ATable.EnableControls;
      end;
    finally
      ATable.Free;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：批量导入。使用位置：历史 RPC 响应。实现方法：按原作者映射本地状态并整页提交。写入时间：2026-12-23 22:24。}
function TMdNetelLocal.ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
  const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
var
  ATable: TFDMemTable;
  ARow: TChatMessage;
  AKind: Integer;
begin
  FLock.Acquire;
  try
    Result := False;
    ATable := TFDMemTable.Create(nil);
    try
      ATable.DisableControls;
      try
        LoadChatPage(ATable, APage);
        LocalConnection.StartTransaction;
        try
          while not ATable.Eof do
          begin
            ARow := Default(TChatMessage);
            ARow.MemberId := ATable.FieldByName('MEMBER_ID').AsInteger;
            ARow.Epoch := ATable.FieldByName('EPOCH').AsLargeInt;
            ARow.MessageSeq := ATable.FieldByName('MESSAGE_SEQ').AsLargeInt;
            AKind := ATable.FieldByName('MESSAGE_KIND').AsInteger;
            if (ARow.MemberId < 1) or (ARow.MemberId > Length(AMembers)) or (ARow.Epoch = 0) or
              (ARow.MessageSeq < 1) or (ARow.MessageSeq > CHAT_LAST_NUMBER) or
              ((AKind <> Ord(cmText)) and (AKind <> Ord(cmVoice)) and (AKind <> Ord(cmImage))) then
              raise EArgumentException.Create('Invalid chat record');
            ARow.Sender := AMembers[ARow.MemberId - 1];
            ARow.Outgoing := ARow.Sender = ALocal;
            ARow.Kind := TChatMessageKind(AKind);
            ARow.Audience := ATable.FieldByName('AUDIENCE').AsInteger;
            ARow.AuthorProof := ATable.FieldByName('AUTHOR_PROOF').AsWideString;
            ARow.Body := ATable.FieldByName('BODY').AsWideString;
            ARow.ImageData := ATable.FieldByName('IMAGE_DATA').AsBytes;
            ARow.VoiceData := ATable.FieldByName('VOICE_DATA').AsBytes;
            if not AValidate(ARow) then
            begin
              OutputDebugString('chat.pull rejected row');
              ATable.Next;
              Continue;
            end;
            if AddMessage(AChat, ARow) then
              Result := True;
            ATable.Next;
          end;
          LocalConnection.Commit;
        except
          LocalConnection.Rollback;
          raise;
        end;
      finally
        ATable.EnableControls;
      end;
    finally
      ATable.Free;
    end;
  finally
    FLock.Release;
  end;
end;
