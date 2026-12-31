unit P2P.Protocol;

interface

uses
  System.SysUtils;

const
  ProtocolVersion = 4;
  HelloPacket = 1;
  HelloAckPacket = 2;
  DataPacket = 3;
  StablePacket = 4;
  StableHelloPacket = 5;
  StableHelloAckPacket = 6;
  LanRequestPacket = 7;
  LanResponsePacket = 8;
  ProbePacket = 10;
  ConnectionClosePacket = 11;
  ConnectionCloseAckPacket = 12;
  CHAT_TYPED_MARKER = 0;
  CHAT_IMAGE_MAX_BYTES = 240 * 1024;
  CHAT_IMAGE_MAX_DIMENSION = 1600;
  CHAT_VOICE_MAX_BYTES = 240 * 1024;
  CHAT_VOICE_VERSION = 1;
  CHAT_VOICE_PACKET_BYTES = 400;
  CHAT_VOICE_FRAME_MS = 20;
  CHAT_VOICE_MAX_FRAMES = 3000;
  FRIEND_AVATAR_MAX_BYTES = 48 * 1024;
  FRIEND_AVATAR_PIXELS = 160;
  FRIEND_PROFILE_NAME_MAX_BYTES = 120;
  FRIEND_PROFILE_SLOGAN_MAX_BYTES = 240;
  FRIEND_PROFILE_MAX_BYTES = 70 * 1024;
  ECHO_MAX_TEXT_BYTES = 1024;
  ECHO_TIMEOUT_MS = 5000;

{$MINENUMSIZE 1}
type
  TChatMessageKind = (cmText = 0, cmImage = 1, cmBoard = 2, cmVoice = 3);

  TChatMessageHeader = packed record
    Marker: Byte;
    Kind: Byte;
  end;

  TSessionCommand = (
    OpenCommand = 1,
    OpenOkCommand = 2,
    RejectCommand = 3,
    CloseCommand = 4,
    CloseOkCommand = 5,
    GroupStateCommand = 6,
    OpenFileCommand = 7,
    FriendStateCommand = 8,
    FriendAvatarCommand = 9,
    FriendProfileCommand = 10,
    EchoRequestCommand = 11,
    EchoReplyCommand = 12,
    GroupSecurityCommand = 13
  );

  TSessionEchoHeader = packed record
    Command: TSessionCommand;
    RequestId: TGUID;
  end;

  TConnectionHeader = packed record
    Version: Byte;
    Kind: Byte;
    Target: UInt64;
  end;

  TLanDiscoveryHeader = packed record
    Connection: TConnectionHeader;
    PeerId: TGUID;
  end;

  THandshakeHeader = packed record
    PeerId: TGUID;
    BootId: TGUID;
    InboundId: UInt64;
    RotationReply: UInt64;
  end;

  TSessionControlHeader = packed record
    Command: TSessionCommand;
    SessionId: UInt64;
  end;

  TSessionOpenHeader = packed record
    Control: TSessionControlHeader;
    ChatId: TGUID;
    IsGroup: Byte;
  end;

  TGroupStateHeader = packed record
    Command: TSessionCommand;
    ChatId: TGUID;
    OwnerId: TGUID;
    Revision: Integer;
    Closed: Byte;
    MemberCount: Byte;
  end;

function TryReadLanDiscovery(const ABytes: TBytes; AOffset, ACount: Integer;
  out AHeader: TLanDiscoveryHeader): Boolean;
function VarIntSize(AId: UInt64): Integer;
procedure WriteVarInt(AId: UInt64; out ABytes: array of Byte);
function ReadVarInt(const ABytes: TBytes; out AId: UInt64; out ACount: Integer): Boolean;
function TryReadUtf8(const ABytes: TBytes; AOffset: Integer; out AValue: string): Boolean;
function DecodeChatText(const ABytes: TBytes; out AMessageSeq: Int64; out AValue: string): Boolean;
function EncodeChatMessage(AMessageSeq: Int64; AKind: TChatMessageKind;
  const ABody: TBytes): TBytes;
function DecodeChatMessage(const ABytes: TBytes; out AMessageSeq: Int64;
  out AKind: TChatMessageKind; out ABodyOffset: Integer): Boolean;
function IsChatJpeg(const ABytes: TBytes;
  AMaxDimension: Integer = CHAT_IMAGE_MAX_DIMENSION): Boolean;

function ReadChatVoicePacket(const ABytes: TBytes; var AOffset: Integer;
  out ACount: Integer): Boolean;
function ChatVoiceDurationMs(const ABytes: TBytes): Integer;

implementation

{作用：读取固定长度的 LAN 请求或应答。使用位置：LAN 策略处理 UDP 队列。
 实现方法：校验缓冲区范围、协议版本、报文种类和节点标识。写入时间：2026-12-30 21:56。}
function TryReadLanDiscovery(const ABytes: TBytes; AOffset, ACount: Integer;
  out AHeader: TLanDiscoveryHeader): Boolean;
begin
  if (ACount <> SizeOf(AHeader)) or (AOffset < 0) or (AOffset > Length(ABytes) - ACount) then
    Exit(False);
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  Result := (AHeader.Connection.Version = ProtocolVersion) and
    (AHeader.Connection.Kind in [LanRequestPacket, LanResponsePacket]) and
    not IsEqualGUID(AHeader.PeerId, TGUID.Empty);
end;

{作用：读取语音消息的单包边界。使用位置：入站校验和历史解码。
 实现方法：读取小端长度，返回包起点，调用方负责推进到下一帧。写入时间：2026-12-12 00:30。}
function ReadChatVoicePacket(const ABytes: TBytes; var AOffset: Integer;
  out ACount: Integer): Boolean;
begin
  Result := False;
  ACount := 0;
  if (AOffset < SizeOf(Byte)) or (AOffset > Length(ABytes) - SizeOf(Word)) then
    Exit;
  ACount := Integer(ABytes[AOffset]) or (Integer(ABytes[AOffset + 1]) shl 8);
  Inc(AOffset, SizeOf(Word));
  Result := (ACount > 0) and (ACount <= CHAT_VOICE_PACKET_BYTES) and
    (ACount <= Length(ABytes) - AOffset);
end;

{作用：校验语音消息封装并计算时长。使用位置：发送、接收和播放。
 实现方法：检查版本、帧边界、长度和时限，零表示无效。写入时间：2026-12-12 00:30。}
function ChatVoiceDurationMs(const ABytes: TBytes): Integer;
var
  AOffset, ACount, AFrames: Integer;
begin
  Result := 0;
  if (Length(ABytes) <= SizeOf(Byte)) or (Length(ABytes) > CHAT_VOICE_MAX_BYTES) then
    Exit;
  if ABytes[0] <> CHAT_VOICE_VERSION then
    Exit;
  AOffset := SizeOf(Byte);
  AFrames := 0;
  while AOffset < Length(ABytes) do
  begin
    Inc(AFrames);
    if (AFrames > CHAT_VOICE_MAX_FRAMES) or not ReadChatVoicePacket(ABytes, AOffset, ACount) then
      Exit;
    Inc(AOffset, ACount);
  end;
  Result := AFrames * CHAT_VOICE_FRAME_MS;
end;

{ Purpose: Size a session prefix. Usage: Admission and binary framing.
  Method: Choose the shortest representation that fits the unsigned ID. }
function VarIntSize(AId: UInt64): Integer;
begin
  if AId < 64 then
    Result := 1
  else if AId < 16384 then
    Result := 2
  else if AId < (UInt64(1) shl 30) then
    Result := 4
  else if AId < (UInt64(1) shl 62) then
    Result := 8
  else
    raise EArgumentOutOfRangeException.Create('Protocol integer is too large');
end;

{ Purpose: Encode an integer. Usage: Outgoing session prefixes.
  Method: Write the shortest form to caller-owned storage. }
procedure WriteVarInt(AId: UInt64; out ABytes: array of Byte);
var
  ACount, ATag, AIndex: Integer;
begin
  ACount := VarIntSize(AId);
  case ACount of
    1: ATag := 0;
    2: ATag := 1;
    4: ATag := 2;
  else
    ATag := 3;
  end;
  if Length(ABytes) < ACount then
    raise EArgumentOutOfRangeException.Create('Varint buffer is too small');
  for AIndex := 0 to ACount - 1 do
    ABytes[AIndex] := Byte(AId shr ((ACount - AIndex - 1) * 8));
  ABytes[0] := ABytes[0] or (ATag shl 6);
end;

{ Purpose: Parse a canonical integer prefix. Usage: Session and chat decoders.
  Method: Validate the encoded byte count and require the shortest form. }
function ReadVarInt(const ABytes: TBytes; out AId: UInt64; out ACount: Integer): Boolean;
var
  AIndex: Integer;
begin
  AId := 0;
  ACount := 0;
  if Length(ABytes) = 0 then
    Exit(False);
  ACount := 1 shl (ABytes[0] shr 6);
  if Length(ABytes) < ACount then
    Exit(False);
  AId := ABytes[0] and $3F;
  for AIndex := 1 to ACount - 1 do
    AId := (AId shl 8) or ABytes[AIndex];
  Result := ACount = VarIntSize(AId);
end;

{ Purpose: Read a trailing UTF-8 field. Usage: Binary payload decoders.
  Method: Require a nonempty, valid UTF-8 suffix before converting to a string. }
function TryReadUtf8(const ABytes: TBytes; AOffset: Integer; out AValue: string): Boolean;
var
  ACount: Integer;
begin
  AValue := '';
  ACount := Length(ABytes) - AOffset;
  if (AOffset < 0) or (ACount <= 0) or
    not TEncoding.UTF8.IsBufferValid(@ABytes[AOffset], ACount) then
    Exit(False);
  AValue := TEncoding.UTF8.GetString(ABytes, AOffset, ACount);
  Result := True;
end;

{ Purpose: Read a sequence-based chat message. Usage: An open chat receives text.
  Method: Read the canonical sequence, then decode the remaining UTF-8 body. }
function DecodeChatText(const ABytes: TBytes; out AMessageSeq: Int64;
  out AValue: string): Boolean;
var
  AKind: TChatMessageKind;
  ABodyOffset: Integer;
begin
  AValue := '';
  Result := DecodeChatMessage(ABytes, AMessageSeq, AKind, ABodyOffset) and
    (AKind = cmText) and TryReadUtf8(ABytes, ABodyOffset, AValue);
  if not Result then
    AMessageSeq := 0;
end;

{作用：编码聊天消息。使用位置：聊天服务提交。
 实现方法：文字保持兼容帧，其他类别在序号前写入类型头。写入时间：2026-12-01 02:38。}
function EncodeChatMessage(AMessageSeq: Int64; AKind: TChatMessageKind;
  const ABody: TBytes): TBytes;
var
  AHeader: TChatMessageHeader;
  ASequence: array[0..7] of Byte;
  AHeaderSize, ASequenceSize, AOffset: Integer;
begin
  AHeaderSize := 0;
  if AKind <> cmText then
    AHeaderSize := SizeOf(AHeader);
  ASequenceSize := VarIntSize(UInt64(AMessageSeq));
  AOffset := AHeaderSize + ASequenceSize;
  SetLength(Result, AOffset + Length(ABody));
  if AHeaderSize > 0 then
  begin
    AHeader.Marker := CHAT_TYPED_MARKER;
    AHeader.Kind := Ord(AKind);
    Move(AHeader, Result[0], AHeaderSize);
  end;
  WriteVarInt(UInt64(AMessageSeq), ASequence);
  Move(ASequence[0], Result[AHeaderSize], ASequenceSize);
  if Length(ABody) > 0 then
    Move(ABody[0], Result[AOffset], Length(ABody));
end;

{作用：解析消息类型及序号。使用位置：入站聊天 PIN。
 实现方法：识别零标记，校验类型和规范 VarInt，返回正文起始位置。
 写入时间：2026-12-01 02:38。}
function DecodeChatMessage(const ABytes: TBytes; out AMessageSeq: Int64;
  out AKind: TChatMessageKind; out ABodyOffset: Integer): Boolean;
var
  AHeaderSize, ACount, AIndex: Integer;
  AId: UInt64;
begin
  Result := False;
  AMessageSeq := 0;
  AKind := cmText;
  ABodyOffset := 0;
  AHeaderSize := 0;
  if Length(ABytes) = 0 then
    Exit;
  if ABytes[0] = CHAT_TYPED_MARKER then
  begin
    AHeaderSize := SizeOf(TChatMessageHeader);
    if (Length(ABytes) <= AHeaderSize) or (ABytes[1] > Byte(High(TChatMessageKind))) then
      Exit;
    AKind := TChatMessageKind(ABytes[1]);
  end;
  ACount := 1 shl (ABytes[AHeaderSize] shr 6);
  ABodyOffset := AHeaderSize + ACount;
  if Length(ABytes) <= ABodyOffset then
    Exit;
  AId := ABytes[AHeaderSize] and $3F;
  for AIndex := AHeaderSize + 1 to ABodyOffset - 1 do
    AId := (AId shl 8) or ABytes[AIndex];
  if (AId = 0) or (ACount <> VarIntSize(AId)) then
    Exit;
  AMessageSeq := Int64(AId);
  Result := True;
end;

{作用：限制聊天 JPEG 大小与尺寸。使用位置：图片存入历史前。
 实现方法：有界读取 JPEG 段并验证帧头尺寸。写入时间：2026-12-01 02:38。}
function IsChatJpeg(const ABytes: TBytes; AMaxDimension: Integer): Boolean;
var
  AIndex, ALength, AMarker, AWidth, AHeight, ASize: Integer;
begin
  Result := False;
  ASize := Length(ABytes);
  if (ASize < 10) or (ASize > CHAT_IMAGE_MAX_BYTES) or
    (ABytes[0] <> $FF) or (ABytes[1] <> $D8) or
    (ABytes[ASize - 2] <> $FF) or (ABytes[ASize - 1] <> $D9) then
    Exit;
  AIndex := 2;
  while (AIndex + 3 < ASize) and (ABytes[AIndex] = $FF) do
  begin
    Inc(AIndex);
    AMarker := ABytes[AIndex];
    if AMarker = $FF then
      Continue;
    Inc(AIndex);
    ALength := (Integer(ABytes[AIndex]) shl 8) or ABytes[AIndex + 1];
    if (ALength < 2) or (AIndex + ALength > ASize) or (AMarker = $DA) then
      Exit;
    if AMarker in [$C0, $C1, $C2] then
    begin
      if ALength < 8 then
        Exit;
      AHeight := (Integer(ABytes[AIndex + 3]) shl 8) or ABytes[AIndex + 4];
      AWidth := (Integer(ABytes[AIndex + 5]) shl 8) or ABytes[AIndex + 6];
      Exit((AWidth > 0) and (AWidth <= AMaxDimension) and
        (AHeight > 0) and (AHeight <= AMaxDimension));
    end;
    Inc(AIndex, ALength);
  end;
end;

end.
