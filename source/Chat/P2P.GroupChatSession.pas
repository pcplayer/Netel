unit P2P.GroupChatSession;

interface

uses
  System.SysUtils, System.JSON, P2P.Chat.Intf;

type
  TGroupChatSession = class
  public
    class function HasMember(const AMembers: TArray<string>; const AId: string): Boolean; static;
    class function Encode(const AChat: TChatInfo; AIncludeRecipients: Boolean): TJSONObject; static;
    class function Decode(AValue: TJSONObject; out AChat: TChatInfo): Boolean; static;
    class function EncodeState(const AChat: TChatInfo): TBytes; static;
    class function DecodeState(const AOwnerId: string; const APayload: TBytes;
      out AChat: TChatInfo): Boolean; static;
    class procedure ChangeMember(var AChat: TChatInfo; const APeerId: string;
      AAdd: Boolean); static;
  end;

implementation

uses
  P2P.Json, P2P.Protocol;

{ Purpose: Check membership. Usage: Group controls and text authorization.
  Method: Match canonical Peer GUIDs. }
class function TGroupChatSession.HasMember(const AMembers: TArray<string>;
  const AId: string): Boolean;
var
  AMember: string;
begin
  for AMember in AMembers do
    if AMember = AId then
      Exit(True);
  Result := False;
end;

{ Purpose: Encode a group snapshot. Usage: Local persistence.
  Method: Serialize membership and keep the recipient history local. }
class function TGroupChatSession.Encode(const AChat: TChatInfo;
  AIncludeRecipients: Boolean): TJSONObject;
var
  AItems: TJSONArray;
  AMember: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('chat', AChat.Id);
  Result.AddPair('title', AChat.Title);
  Result.AddPair('owner', AChat.Owner);
  Result.AddPair('revision', TJSONNumber.Create(AChat.Revision));
  Result.AddPair('closed', TJSONBool.Create(AChat.Closed));
  Result.AddPair('group', TJSONBool.Create(AChat.IsGroup));
  AItems := TJSONArray.Create;
  Result.AddPair('members', AItems);
  for AMember in AChat.Members do
    AItems.Add(AMember);
  AItems := TJSONArray.Create;
  Result.AddPair('memberHistory', AItems);
  for AMember in AChat.MemberHistory do
    AItems.Add(AMember);
  if AIncludeRecipients then
  begin
    Result.AddPair('pinned', TJSONBool.Create(AChat.Pinned));
    Result.AddPair('hidden', TJSONBool.Create(AChat.Hidden));
    AItems := TJSONArray.Create;
    Result.AddPair('recipients', AItems);
    for AMember in AChat.Recipients do
      AItems.Add(AMember);
  end;
end;

{ Purpose: Read a snapshot. Usage: Local restore.
  Method: Validate IDs and fields, then copy the member and recipient lists. }
class function TGroupChatSession.Decode(AValue: TJSONObject;
  out AChat: TChatInfo): Boolean;
var
  AItems, AAudience: TJSONArray;
  AItem: TJSONValue;
begin
  AChat := Default(TChatInfo);
  Result := AValue.TryGetValue<string>('chat', AChat.Id) and ValidId(AChat.Id) and
    AValue.TryGetValue<string>('title', AChat.Title) and (AChat.Title <> '') and
    (TEncoding.UTF8.GetByteCount(AChat.Title) <= 120) and
    AValue.TryGetValue<string>('owner', AChat.Owner) and
    AValue.TryGetValue<Integer>('revision', AChat.Revision) and (AChat.Revision >= 0) and
    AValue.TryGetValue<Boolean>('closed', AChat.Closed) and
    AValue.TryGetValue<Boolean>('group', AChat.IsGroup) and
    AValue.TryGetValue<TJSONArray>('members', AItems) and (AItems.Count <= 12);
  if not Result then
    Exit;
  for AItem in AItems do
  begin
    if not (AItem is TJSONString) or not ValidId(AItem.Value) or
      HasMember(AChat.Members, AItem.Value) then
      Exit(False);
    AChat.Members := AChat.Members + [AItem.Value];
  end;
  if AChat.IsGroup and (not ValidId(AChat.Owner) or not HasMember(AChat.Members, AChat.Owner)) then
    Exit(False);
  if AValue.TryGetValue<TJSONArray>('memberHistory', AAudience) then
    for AItem in AAudience do
    begin
      if not ValidId(AItem.Value) then
        Exit(False);
      AChat.MemberHistory := AChat.MemberHistory + [AItem.Value];
    end;
  if Length(AChat.MemberHistory) = 0 then
    AChat.MemberHistory := Copy(AChat.Members);
  AValue.TryGetValue<Boolean>('pinned', AChat.Pinned);
  AValue.TryGetValue<Boolean>('hidden', AChat.Hidden);
  if AValue.TryGetValue<TJSONArray>('recipients', AAudience) then
    for AItem in AAudience do
    begin
      if not (AItem is TJSONString) or not ValidId(AItem.Value) then
        Exit(False);
      AChat.Recipients := AChat.Recipients + [AItem.Value];
    end;
end;

{ Purpose: Encode a group update. Usage: Owner broadcasts.
  Method: Append member GUIDs and the UTF-8 title to the packed state header. }
class function TGroupChatSession.EncodeState(const AChat: TChatInfo): TBytes;
var
  AHeader: TGroupStateHeader;
  ATitle: TBytes;
  AMember: string;
  AId: TGUID;
  AOffset: Integer;
begin
  AHeader.Command := GroupStateCommand;
  AHeader.ChatId := StringToGUID(AChat.Id);
  AHeader.OwnerId := StringToGUID(AChat.Owner);
  AHeader.Revision := AChat.Revision;
  AHeader.Closed := $80;
  if AChat.Closed then
    AHeader.Closed := $81;
  AHeader.MemberCount := Byte(Length(AChat.Members));
  ATitle := TEncoding.UTF8.GetBytes(AChat.Title);
  SetLength(Result, SizeOf(AHeader) + Integer(AHeader.MemberCount) * SizeOf(TGUID) + Length(ATitle) +
    SizeOf(Word) + Length(AChat.MemberHistory) * SizeOf(TGUID));
  Move(AHeader, Result[0], SizeOf(AHeader));
  AOffset := SizeOf(AHeader);
  for AMember in AChat.Members do
  begin
    AId := StringToGUID(AMember);
    Move(AId, Result[AOffset], SizeOf(AId));
    Inc(AOffset, SizeOf(AId));
  end;
  PWord(@Result[AOffset])^ := Length(AChat.MemberHistory);
  Inc(AOffset, SizeOf(Word));
  for AMember in AChat.MemberHistory do
  begin
    AId := StringToGUID(AMember);
    Move(AId, Result[AOffset], SizeOf(AId));
    Inc(AOffset, SizeOf(AId));
  end;
  if Length(ATitle) <> 0 then
    Move(ATitle[0], Result[AOffset], Length(ATitle));
end;

{ Purpose: Decode a group update. Usage: Incoming session-zero group control.
  Method: Check the raw command, field bounds and unique members before binding the owner. }
class function TGroupChatSession.DecodeState(const AOwnerId: string;
  const APayload: TBytes; out AChat: TChatInfo): Boolean;
var
  AHeader: TGroupStateHeader;
  AId: TGUID;
  AMember: string;
  AOffset, ATitleOffset, AIndex: Integer;
begin
  AChat := Default(TChatInfo);
  if (Length(APayload) < SizeOf(AHeader)) or
    (APayload[0] <> Byte(Ord(GroupStateCommand))) then
    Exit(False);
  Move(APayload[0], AHeader, SizeOf(AHeader));
  if AHeader.Closed < $80 then
    Exit(False);
  AHeader.Closed := AHeader.Closed and $7F;
  if (AHeader.Closed > 1) or
    (AHeader.Revision <= 0) or (AHeader.MemberCount < 1) or (AHeader.MemberCount > 12) then
    Exit(False);
  ATitleOffset := SizeOf(AHeader) + AHeader.MemberCount * SizeOf(TGUID);
  if Length(APayload) < ATitleOffset + SizeOf(Word) then
    Exit(False);
  AOffset := PWord(@APayload[ATitleOffset])^;
  if (AOffset < 1) or (AOffset > 2048) then
    Exit(False);
  Inc(ATitleOffset, SizeOf(Word) + AOffset * SizeOf(TGUID));
  if (Length(APayload) <= ATitleOffset) or (Length(APayload) > ATitleOffset + 120) or
    not TryReadUtf8(APayload, ATitleOffset, AChat.Title) then
    Exit(False);
  AOffset := SizeOf(AHeader);
  for AIndex := 1 to AHeader.MemberCount do
  begin
    Move(APayload[AOffset], AId, SizeOf(AId));
    Inc(AOffset, SizeOf(AId));
    AMember := GUIDToString(AId);
    if HasMember(AChat.Members, AMember) then
      Exit(False);
    AChat.Members := AChat.Members + [AMember];
  end;
  Inc(AOffset, SizeOf(Word));
  while AOffset < ATitleOffset do
  begin
    Move(APayload[AOffset], AId, SizeOf(AId));
    Inc(AOffset, SizeOf(AId));
    AChat.MemberHistory := AChat.MemberHistory + [GUIDToString(AId)];
  end;
  for AMember in AChat.Members do
    if not HasMember(AChat.MemberHistory, AMember) then
      Exit(False);
  if (AChat.MemberHistory[0] <> AOwnerId) or (GUIDToString(AHeader.OwnerId) <> AOwnerId) or
    not HasMember(AChat.Members, AOwnerId) then
    Exit(False);
  AChat.Id := GUIDToString(AHeader.ChatId);
  AChat.Owner := AOwnerId;
  AChat.Revision := AHeader.Revision;
  AChat.Closed := AHeader.Closed = 1;
  AChat.IsGroup := True;
  Result := True;
end;

{ Purpose: Change active membership. Usage: An owner invites or removes a Peer.
  Method: Update the revision and keep former recipients for removal notices. }
class procedure TGroupChatSession.ChangeMember(var AChat: TChatInfo;
  const APeerId: string; AAdd: Boolean);
var
  AIndex: Integer;
begin
  if AAdd then
  begin
    if HasMember(AChat.Members, APeerId) then
      Exit;
    if Length(AChat.Members) >= 12 then
      raise EArgumentOutOfRangeException.Create('A group can have at most 12 members');
    if Length(AChat.MemberHistory) >= 2048 then
      raise EArgumentOutOfRangeException.Create('Group member history limit');
    AChat.MemberHistory := AChat.MemberHistory + [APeerId];
    AChat.Members := AChat.Members + [APeerId];
    if not HasMember(AChat.Recipients, APeerId) then
      AChat.Recipients := AChat.Recipients + [APeerId];
  end
  else
  begin
    for AIndex := 0 to High(AChat.Members) do
      if AChat.Members[AIndex] = APeerId then
      begin
        AChat.Members := Copy(AChat.Members, 0, AIndex) + Copy(AChat.Members, AIndex + 1);
        Inc(AChat.Revision);
        Exit;
      end;
    Exit;
  end;
  Inc(AChat.Revision);
end;

end.
