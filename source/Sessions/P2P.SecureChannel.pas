unit P2P.SecureChannel;

interface

uses
  System.SysUtils, P2P.Identity, mormot.crypt.core, mormot.crypt.ecc256r1;

const
  SECURE_RECORD_TAG = 130;
  SECURE_RECORD_OVERHEAD = 25;

type
  TPeerSecurityMode = (psPending, psPlain, psEncrypted, psFailed, psSignatureFailed);
  TSecureHandshakeFailure = (shfNone, shfPeerRefused, shfVersionMismatch, shfInvalidPolicy,
    shfPolicyConflict, shfLocalIdentityUnavailable, shfSignatureInvalid, shfKeySetupFailed,
    shfKeyConfirmationFailed);

  TPeerChallenge = packed record
    Nonce: TSha256Digest;
    Key: TEccPublicKey;
  end;

  TSecureChannel = class
  private const
    REPLAY_WINDOW = 8192;
  private
    FInitiator: Boolean;
    FEncrypted: Boolean;
    FLocalPolicy, FFirstPolicy, FSecondPolicy: Byte;
    FRemoteKey: TEccPublicKey;
    FFirstId, FSecondId: TGUID;
    FFirst, FSecond: TPeerChallenge;
    FPrivate: TEccPrivateKey;
    FSendKey, FReceiveKey, FConfirmKey: TSha256Digest;
    FSendSequence, FReceiveHigh: UInt64;
    FReceived: TArray<UInt64>;
    FMode: TPeerSecurityMode;
    FFailure: TSecureHandshakeFailure;
    FPeerVersion, FPeerPolicy: Integer;
    FStage: Byte;
    FStartedAt, FSentAt: UInt64;
    FLastIncoming, FLastReply, FRejectedReply: TBytes;
    function Transcript(ARole: Byte): TBytes;
    procedure GenerateChallenge(out AChallenge: TPeerChallenge; AWithKey: Boolean);
    function NegotiatePolicy(ARemotePolicy: Byte): Boolean;
    function CheckNegotiation(AVersion, APolicy: Byte; AIdentity: TPeerIdentity): TSecureHandshakeFailure;
    function VerifyPeer(ARole: Byte; const ASignature: TEccSignature): Boolean;
    function GetPeerAuthenticated: Boolean;
    function DeriveKeys(const ARemote: TEccPublicKey): Boolean;
    function Confirmation(ARole: Byte): TSha256Digest;
    procedure Fail(AMode: TPeerSecurityMode = psFailed; AReason: TSecureHandshakeFailure = shfNone);
    function Refuse(AReason: TSecureHandshakeFailure): TBytes;
    function AdvanceHandshake(const AFrame: TBytes; AIdentity: TPeerIdentity): TBytes;
  public
    constructor Create(const ALocalId, ARemoteId: TGUID; const ARemoteKey: TEccPublicKey;
      ARequiresKey: Boolean; AForcePlain: Boolean = False);
    destructor Destroy; override;
    function BeginHandshake: TBytes;
    function PollHandshake(ANow: UInt64): TBytes;
    function HandleHandshake(const AFrame: TBytes; AIdentity: TPeerIdentity): TBytes;
    function Seal(AId: UInt64; const APlain: TBytes): TBytes;
    function Open(AId: UInt64; const ARecord: TBytes; out APlain: TBytes): Boolean;
    function AllowsInboundPlain: Boolean;
    function FailureDetails: string;
    function SignatureDiagnostics(const ALocalKey: TEccPublicKey): string;
    property Failure: TSecureHandshakeFailure read FFailure;
    property Mode: TPeerSecurityMode read FMode;
    property PeerAuthenticated: Boolean read GetPeerAuthenticated;
  end;

implementation

uses
  System.Classes, Winapi.Windows, mormot.core.base;

const
  HANDSHAKE_VERSION = 2;
  POLICY_VERIFY_PEER = 1;
  POLICY_FORCE_PLAIN = 2;
  HANDSHAKE_FAST_RETRY_WINDOW_MS = 10000;
  HANDSHAKE_RETRY_MS = 500;
  HANDSHAKE_SLOW_RETRY_MS = 5000;
  INITIATOR_ROLE = 1;
  RESPONDER_ROLE = 2;

type
  THandshakeKind = (shHello = 1, shReply = 2, shFinish = 3, shConfirm = 4, shRefuse = 5);
  TSecureHello = packed record
    Kind, Version, Policy: Byte;
    Challenge: TPeerChallenge;
  end;
  TSecureReply = packed record
    Kind, Version, Policy: Byte;
    Echo: TSha256Digest;
    Challenge: TPeerChallenge;
    Signature: TEccSignature;
  end;
  TSecureFinish = packed record
    Kind: Byte;
    Signature: TEccSignature;
    Confirmation: TSha256Digest;
  end;
  TSecureConfirm = packed record
    Kind: Byte;
    Confirmation: TSha256Digest;
  end;
  TSecureRecordHeader = packed record
    Tag: Byte;
    Sequence: UInt64;
  end;
  TSecureRecordAad = packed record
    SessionId: UInt64;
    RecordHeader: TSecureRecordHeader;
  end;
  TSecureNonce = packed record
    Prefix: Cardinal;
    Sequence: UInt64;
  end;

{作用：复制定长协议记录。使用位置：握手组帧。
 实现方法：拷贝到独立字节数组。写入时间：2026-12-02 01:02。}
function EncodeFrame(const AValue; ASize: Integer): TBytes;
begin
  SetLength(Result, ASize);
  Move(AValue, Result[0], ASize);
end;

{作用：比较确认值。使用位置：密钥持有证明。
 实现方法：完整遍历摘要再判断差异。写入时间：2026-12-02 01:02。}
function EqualDigest(const AValue, BValue: TSha256Digest): Boolean;
var
  AIndex, ADifference: Integer;
begin
  ADifference := 0;
  for AIndex := 0 to SizeOf(AValue) - 1 do
    ADifference := ADifference or (PByte(@AValue)[AIndex] xor PByte(@BValue)[AIndex]);
  Result := ADifference = 0;
end;

{作用：扩展 HKDF 密钥。使用位置：ECDH 握手完成后。
 实现方法：用不同标签扩展一个 32 字节块。写入时间：2026-12-02 01:02。}
procedure ExpandKey(const AKey: TSha256Digest; const ALabel: RawByteString;
  out ADigest: TSha256Digest);
begin
  HmacSha256(AKey, ALabel + #1, ADigest);
end;

{作用：创建连接密码状态。使用位置：Stable 连接开始协商时。
 实现方法：按 GUID 固定发起方及握手中的身份顺序。写入时间：2026-12-02 01:02。}
constructor TSecureChannel.Create(const ALocalId, ARemoteId: TGUID;
  const ARemoteKey: TEccPublicKey; ARequiresKey, AForcePlain: Boolean);
begin
  inherited Create;
  FPeerVersion := -1;
  FPeerPolicy := -1;
  FInitiator := CompareStr(GUIDToString(ALocalId), GUIDToString(ARemoteId)) < 0;
  if FInitiator then
  begin
    FFirstId := ALocalId;
    FSecondId := ARemoteId;
  end
  else
  begin
    FFirstId := ARemoteId;
    FSecondId := ALocalId;
  end;
  FRemoteKey := ARemoteKey;
  if AForcePlain then
    FLocalPolicy := POLICY_FORCE_PLAIN
  else if ARequiresKey then
    FLocalPolicy := POLICY_VERIFY_PEER;
  FStartedAt := GetTickCount64;
end;

{作用：清除会话秘密。使用位置：连接关闭或认证失败。
 实现方法：清零临时私钥、确认及传输密钥。写入时间：2026-12-02 01:02。}
procedure TSecureChannel.Fail(AMode: TPeerSecurityMode; AReason: TSecureHandshakeFailure);
begin
  FMode := AMode;
  FFailure := AReason;
  FillZero(FPrivate, SizeOf(FPrivate));
  FillZero(FSendKey);
  FillZero(FReceiveKey);
  FillZero(FConfirmKey);
end;

{作用：记录失败并返回现有拒绝报文。使用位置：握手对端检查未通过。
 实现方法：保留签名失败专用状态并清理会话秘密。写入时间：2026-12-28 00:42。}
function TSecureChannel.Refuse(AReason: TSecureHandshakeFailure): TBytes;
begin
  if AReason = shfSignatureInvalid then
    Fail(psSignatureFailed, AReason)
  else
    Fail(psFailed, AReason);
  Result := TBytes.Create(Ord(shRefuse));
end;

{作用：导出非敏感的失败详情。使用位置：通讯线程连接日志。
 实现方法：输出固定原因和版本、模式枚举值。写入时间：2026-12-28 00:42。}
function TSecureChannel.FailureDetails: string;
const
  AReasons: array[TSecureHandshakeFailure] of string = ('none', 'peer_refused',
    'protocol_version_mismatch', 'invalid_peer_policy', 'policy_conflict',
    'local_identity_unavailable', 'peer_signature_invalid', 'session_key_setup_failed',
    'key_confirmation_failed');
begin
  Result := Format('reason=%s expected_version=%d peer_version=%d local_policy=%d peer_policy=%d',
    [AReasons[FFailure], HANDSHAKE_VERSION, FPeerVersion, FLocalPolicy, FPeerPolicy]);
end;

{作用：提取公开握手数据的比对标记。使用位置：设备验签失败诊断。
 实现方法：取 SHA-256 摘要前 12 字节转成十六进制，仅用于日志关联。写入时间：2026-12-28 01:59。}
function DiagnosticTag(const ADigest: TSha256Digest): string;
const
  TAG_BYTES = 12;
begin
  SetLength(Result, TAG_BYTES * 2);
  BinToHex(@ADigest, PChar(Result), TAG_BYTES);
end;

{作用：核对被拒绝的设备签名。使用位置：握手失败后的本地日志。
 实现方法：匹配签名帧的角色和阶段，签名端用原设备公钥复核，诊断结果只用于显示。
 写入时间：2026-12-28 01:59。}
function TSecureChannel.SignatureDiagnostics(const ALocalKey: TEccPublicKey): string;
var
  AFrame, AInput: TBytes;
  AReply: TSecureReply;
  AFinish: TSecureFinish;
  ASignature: TEccSignature;
  AHash: TEccHash;
  ARole: Byte;
begin
  Result := '';
  case FFailure of
    shfPeerRefused: AFrame := FRejectedReply;
    shfSignatureInvalid: AFrame := FLastIncoming;
  else
    Exit;
  end;
  if (Length(AFrame) = 0) or not FEncrypted then
    Exit;
  try
    case AFrame[0] of
      Ord(shReply):
        begin
          if (Length(AFrame) <> SizeOf(AReply)) or (FFirstPolicy <> POLICY_VERIFY_PEER) then
            Exit;
          Move(AFrame[0], AReply, SizeOf(AReply));
          ASignature := AReply.Signature;
          ARole := RESPONDER_ROLE;
        end;
      Ord(shFinish):
        begin
          if (Length(AFrame) <> SizeOf(AFinish)) or (FSecondPolicy <> POLICY_VERIFY_PEER) then
            Exit;
          Move(AFrame[0], AFinish, SizeOf(AFinish));
          ASignature := AFinish.Signature;
          ARole := INITIATOR_ROLE;
        end;
    else
      Exit;
    end;
    AInput := Transcript(ARole);
    AHash := Sha256Digest(Pointer(AInput), Length(AInput));
    Result := Format(' signed_step=%d input_tag=%s signature_tag=%s',
      [AFrame[0], DiagnosticTag(AHash), DiagnosticTag(Sha256Digest(@ASignature, SizeOf(ASignature)))]);
    if FFailure = shfSignatureInvalid then
      Result := Result + ' direction=received'
    else if Ecc256r1Verify(ALocalKey, AHash, ASignature) then
      Result := Result + ' direction=sent self_check=pass'
    else
      Result := Result + ' direction=sent self_check=failed';
  except
    on Exception do
      Result := ' signature_check=unavailable';
  end;
end;

{作用：释放连接密码状态。使用位置：连接失效。
 实现方法：销毁前清除秘密。写入时间：2026-12-02 01:02。}
destructor TSecureChannel.Destroy;
begin
  Fail;
  inherited Destroy;
end;

{作用：组装签名输入。使用位置：双方握手签名及密钥确认。
 实现方法：固定域、版本、角色、GUID 和挑战顺序。写入时间：2026-12-02 01:02。}
function TSecureChannel.Transcript(ARole: Byte): TBytes;
var
  AValue: packed record
    Domain: array[0..14] of AnsiChar;
    Version, Role, FirstPolicy, SecondPolicy: Byte;
    FirstId, SecondId: TGUID;
    First, Second: TPeerChallenge;
  end;
begin
  AValue.Domain := 'DelphiP2PSecure';
  AValue.Version := HANDSHAKE_VERSION;
  AValue.Role := ARole;
  AValue.FirstPolicy := FFirstPolicy;
  AValue.SecondPolicy := FSecondPolicy;
  AValue.FirstId := FFirstId;
  AValue.SecondId := FSecondId;
  AValue.First := FFirst;
  AValue.Second := FSecond;
  Result := EncodeFrame(AValue, SizeOf(AValue));
end;

{作用：生成连接挑战。使用位置：初始化双方握手记录。
 实现方法：生成随机数，按通信模式决定是否另生临时密钥。写入时间：2026-12-02 01:02。}
procedure TSecureChannel.GenerateChallenge(out AChallenge: TPeerChallenge; AWithKey: Boolean);
begin
  AChallenge := Default(TPeerChallenge);
  TAesPrng.Main.FillRandom(AChallenge.Nonce);
  if AWithKey and not Ecc256r1MakeKey(AChallenge.Key, FPrivate) then
    raise EInvalidOpException.Create('无法生成临时会话密钥');
end;

{作用：协商通信模式。使用位置：处理对端的握手标志时。
 实现方法：按角色登记双方标志，拒绝明文选择与验签要求冲突。写入时间：2026-12-02 02:00。}
function TSecureChannel.NegotiatePolicy(ARemotePolicy: Byte): Boolean;
var
  APolicies: Byte;
begin
  if not (ARemotePolicy in [0, POLICY_VERIFY_PEER, POLICY_FORCE_PLAIN]) then
    Exit(False);
  if FInitiator then
  begin
    FFirstPolicy := FLocalPolicy;
    FSecondPolicy := ARemotePolicy;
  end
  else
  begin
    FFirstPolicy := ARemotePolicy;
    FSecondPolicy := FLocalPolicy;
  end;
  APolicies := FLocalPolicy or ARemotePolicy;
  Result := APolicies <> (POLICY_VERIFY_PEER or POLICY_FORCE_PLAIN);
  FEncrypted := APolicies = POLICY_VERIFY_PEER;
end;

{作用：检查首帧或应答的协商条件。使用位置：处理握手第 1、2 步。
 实现方法：按原顺序区分版本、模式和签名身份失败。写入时间：2026-12-28 00:42。}
function TSecureChannel.CheckNegotiation(AVersion, APolicy: Byte;
  AIdentity: TPeerIdentity): TSecureHandshakeFailure;
begin
  FPeerVersion := AVersion;
  FPeerPolicy := APolicy;
  if AVersion <> HANDSHAKE_VERSION then
    Exit(shfVersionMismatch);
  if not (APolicy in [0, POLICY_VERIFY_PEER, POLICY_FORCE_PLAIN]) then
    Exit(shfInvalidPolicy);
  if not NegotiatePolicy(APolicy) then
    Exit(shfPolicyConflict);
  if (APolicy = POLICY_VERIFY_PEER) and not Assigned(AIdentity) then
    Exit(shfLocalIdentityUnavailable);
  Result := shfNone;
end;

{作用：验证已绑定的对端身份。使用位置：加密握手。
 实现方法：按本地要求使用已存公钥进行角色签名验证。写入时间：2026-12-02 02:00。}
function TSecureChannel.VerifyPeer(ARole: Byte; const ASignature: TEccSignature): Boolean;
var
  ABytes: TBytes;
  AHash: TEccHash;
begin
  if FLocalPolicy <> POLICY_VERIFY_PEER then
    Exit(True);
  ABytes := Transcript(ARole);
  AHash := Sha256Digest(Pointer(ABytes), Length(ABytes));
  Result := Ecc256r1Verify(FRemoteKey, AHash, ASignature);
end;

{作用：返回对端身份认证结果。使用位置：已协商的连接状态。
 实现方法：加密模式下仅本地要求且已完成验签才报告已认证。写入时间：2026-12-02 02:00。}
function TSecureChannel.GetPeerAuthenticated: Boolean;
begin
  Result := (FMode = psEncrypted) and (FLocalPolicy = POLICY_VERIFY_PEER);
end;

{作用：派生会话密钥。使用位置：双方临时公钥已就绪后。
 实现方法：执行 ECDH 和 HKDF-SHA256，分离两方向及确认密钥。写入时间：2026-12-02 01:02。}
function TSecureChannel.DeriveKeys(const ARemote: TEccPublicKey): Boolean;
var
  ASecret: TEccSecretKey;
  APseudoKey, ASalt: TSha256Digest;
  ATranscript: TBytes;
begin
  try
    if not ValidPeerPublicKey(ARemote) or not Ecc256r1SharedSecret(ARemote, FPrivate, ASecret) then
      Exit(False);
    ATranscript := Transcript(0);
    ASalt := Sha256Digest(Pointer(ATranscript), Length(ATranscript));
    HmacSha256(@ASalt, @ASecret, SizeOf(ASalt), SizeOf(ASecret), APseudoKey);
    if FInitiator then
    begin
      ExpandKey(APseudoKey, 'DelphiP2P initiator record', FSendKey);
      ExpandKey(APseudoKey, 'DelphiP2P responder record', FReceiveKey);
    end
    else
    begin
      ExpandKey(APseudoKey, 'DelphiP2P responder record', FSendKey);
      ExpandKey(APseudoKey, 'DelphiP2P initiator record', FReceiveKey);
    end;
    ExpandKey(APseudoKey, 'DelphiP2P confirmation', FConfirmKey);
    SetLength(FReceived, REPLAY_WINDOW);
    Result := True;
  finally
    FillZero(FPrivate, SizeOf(FPrivate));
    FillZero(ASecret, SizeOf(ASecret));
    FillZero(APseudoKey);
  end;
end;

{作用：生成当前角色的密钥确认。使用位置：握手末尾。
 实现方法：以独立确认密钥认证带角色的握手全文。写入时间：2026-12-02 01:02。}
function TSecureChannel.Confirmation(ARole: Byte): TSha256Digest;
var
  ATranscript: TBytes;
begin
  ATranscript := Transcript(ARole);
  HmacSha256(@FConfirmKey, Pointer(ATranscript), SizeOf(FConfirmKey), Length(ATranscript), Result);
end;

{作用：创建协商请求。使用位置：Stable 就绪且本机为发起方。
 实现方法：分配新挑战并只发送一次。写入时间：2026-12-02 01:02。}
function TSecureChannel.BeginHandshake: TBytes;
var
  AHello: TSecureHello;
begin
  Result := nil;
  if not FInitiator or (FStage <> 0) or (FMode <> psPending) then
    Exit;
  GenerateChallenge(FFirst, FLocalPolicy <> POLICY_FORCE_PLAIN);
  AHello.Kind := Ord(shHello);
  AHello.Version := HANDSHAKE_VERSION;
  AHello.Policy := FLocalPolicy;
  AHello.Challenge := FFirst;
  FStage := Ord(shReply);
  Result := EncodeFrame(AHello, SizeOf(AHello));
  FLastReply := Result;
  FSentAt := GetTickCount64;
end;

{作用：定时提交认证报文。使用位置：Stable 就绪后的轮询。
 实现方法：复用当前步骤的报文，等待过久时降低重发频率。写入时间：2026-12-02 01:17。}
function TSecureChannel.PollHandshake(ANow: UInt64): TBytes;
var
  ARetryInterval: UInt64;
begin
  Result := nil;
  if FMode <> psPending then
    Exit;
  if FStage = 0 then
    Exit(BeginHandshake);
  ARetryInterval := HANDSHAKE_RETRY_MS;
  if ANow - FStartedAt >= HANDSHAKE_FAST_RETRY_WINDOW_MS then
    ARetryInterval := HANDSHAKE_SLOW_RETRY_MS;
  if (Length(FLastReply) > 0) and (ANow - FSentAt >= ARetryInterval) then
  begin
    FSentAt := ANow;
    Result := FLastReply;
  end;
end;

{作用：处理重复的认证请求。使用位置：Session 0 认证分支。
 实现方法：完全匹配上次请求时返回原应答，进度推进才更新缓存。写入时间：2026-12-02 01:17。}
function TSecureChannel.HandleHandshake(const AFrame: TBytes; AIdentity: TPeerIdentity): TBytes;
var
  AStage: Byte;
  AMode: TPeerSecurityMode;
begin
  if (Length(AFrame) > 0) and (Length(AFrame) = Length(FLastIncoming)) and
    CompareMem(Pointer(AFrame), Pointer(FLastIncoming), Length(AFrame)) then
    Exit(FLastReply);
  AStage := FStage;
  AMode := FMode;
  Result := AdvanceHandshake(AFrame, AIdentity);
  if (AMode <> FMode) or (AStage <> FStage) then
  begin
    FLastIncoming := AFrame;
    FLastReply := Result;
    FSentAt := GetTickCount64;
    FStartedAt := FSentAt;
  end;
end;

{作用：验证并推进身份与密钥握手。使用位置：Session 0 认证分支。
 实现方法：按时序核对版本、模式、签名和双方密钥确认。写入时间：2026-12-02 01:02。}
function TSecureChannel.AdvanceHandshake(const AFrame: TBytes; AIdentity: TPeerIdentity): TBytes;
var
  AHello: TSecureHello;
  AReply: TSecureReply;
  AFinish: TSecureFinish;
  AConfirm: TSecureConfirm;
  AFailure: TSecureHandshakeFailure;
begin
  Result := nil;
  if (FMode <> psPending) or (Length(AFrame) = 0) then
    Exit;
  if (Length(AFrame) = 1) and (AFrame[0] = Byte(shRefuse)) then
  begin
    FRejectedReply := FLastReply;
    Fail(psFailed, shfPeerRefused);
    Exit;
  end;
  case AFrame[0] of
    Ord(shHello):
      begin
        if FInitiator or (FStage <> 0) or (Length(AFrame) <> SizeOf(AHello)) then
          Exit;
        Move(AFrame[0], AHello, SizeOf(AHello));
        AFailure := CheckNegotiation(AHello.Version, AHello.Policy, AIdentity);
        if AFailure <> shfNone then
          Exit(Refuse(AFailure));
        FFirst := AHello.Challenge;
        GenerateChallenge(FSecond, FEncrypted);
        AReply := Default(TSecureReply);
        AReply.Kind := Ord(shReply);
        AReply.Version := HANDSHAKE_VERSION;
        AReply.Policy := FLocalPolicy;
        AReply.Echo := FFirst.Nonce;
        AReply.Challenge := FSecond;
        if FEncrypted then
        begin
          if not DeriveKeys(FFirst.Key) then
            Exit(Refuse(shfKeySetupFailed));
          if FFirstPolicy = POLICY_VERIFY_PEER then
            AReply.Signature := AIdentity.Sign(Transcript(RESPONDER_ROLE));
        end;
        FStage := Ord(shFinish);
        Result := EncodeFrame(AReply, SizeOf(AReply));
      end;
    Ord(shReply):
      begin
        if not FInitiator or (FStage <> Byte(shReply)) or (Length(AFrame) <> SizeOf(AReply)) then
          Exit;
        Move(AFrame[0], AReply, SizeOf(AReply));
        if not EqualDigest(AReply.Echo, FFirst.Nonce) then
          Exit;
        AFailure := CheckNegotiation(AReply.Version, AReply.Policy, AIdentity);
        if AFailure <> shfNone then
          Exit(Refuse(AFailure));
        FSecond := AReply.Challenge;
        AFinish := Default(TSecureFinish);
        AFinish.Kind := Ord(shFinish);
        if FEncrypted then
        begin
          if not VerifyPeer(RESPONDER_ROLE, AReply.Signature) then
            Exit(Refuse(shfSignatureInvalid));
          if not DeriveKeys(FSecond.Key) then
            Exit(Refuse(shfKeySetupFailed));
          if FSecondPolicy = POLICY_VERIFY_PEER then
            AFinish.Signature := AIdentity.Sign(Transcript(INITIATOR_ROLE));
          AFinish.Confirmation := Confirmation(INITIATOR_ROLE);
        end
        else
        begin
          FillZero(FPrivate, SizeOf(FPrivate));
          AFinish.Confirmation := FSecond.Nonce;
        end;
        FStage := Ord(shConfirm);
        Result := EncodeFrame(AFinish, SizeOf(AFinish));
      end;
    Ord(shFinish):
      begin
        if FInitiator or (FStage <> Byte(shFinish)) or (Length(AFrame) <> SizeOf(AFinish)) then
          Exit;
        Move(AFrame[0], AFinish, SizeOf(AFinish));
        AConfirm.Kind := Ord(shConfirm);
        if FEncrypted then
        begin
          if not EqualDigest(AFinish.Confirmation, Confirmation(INITIATOR_ROLE)) then
            Exit(Refuse(shfKeyConfirmationFailed));
          if not VerifyPeer(INITIATOR_ROLE, AFinish.Signature) then
            Exit(Refuse(shfSignatureInvalid));
          AConfirm.Confirmation := Confirmation(RESPONDER_ROLE);
          FillZero(FConfirmKey);
          FMode := psEncrypted;
        end
        else
        begin
          if not EqualDigest(AFinish.Confirmation, FSecond.Nonce) then
            Exit;
          AConfirm.Confirmation := FFirst.Nonce;
          FMode := psPlain;
        end;
        Result := EncodeFrame(AConfirm, SizeOf(AConfirm));
      end;
    Ord(shConfirm):
      begin
        if not FInitiator or (FStage <> Byte(shConfirm)) or (Length(AFrame) <> SizeOf(AConfirm)) then
          Exit;
        Move(AFrame[0], AConfirm, SizeOf(AConfirm));
        if FEncrypted then
        begin
          if not EqualDigest(AConfirm.Confirmation, Confirmation(RESPONDER_ROLE)) then
          begin
            Fail(psFailed, shfKeyConfirmationFailed);
            Exit;
          end;
          FillZero(FConfirmKey);
          FMode := psEncrypted;
        end
        else if EqualDigest(AConfirm.Confirmation, FFirst.Nonce) then
          FMode := psPlain;
      end;
  end;
end;

{作用：加密一块业务记录。使用位置：Stable 分片前。
 实现方法：以序号为 nonce，以短编号和记录头为关联数据。写入时间：2026-12-02 01:02。}
function TSecureChannel.Seal(AId: UInt64; const APlain: TBytes): TBytes;
var
  AHeader: TSecureRecordHeader;
  AAad: TSecureRecordAad;
  ANonce: TSecureNonce;
  ATag: TAesBlock;
  AEngine: TAesGcmEngine;
begin
  if (FMode <> psEncrypted) or (Length(APlain) = 0) or (FSendSequence = High(UInt64)) then
    raise EInvalidOpException.Create('当前无法加密业务记录');
  Inc(FSendSequence);
  AHeader.Tag := SECURE_RECORD_TAG;
  AHeader.Sequence := FSendSequence;
  AAad.SessionId := AId;
  AAad.RecordHeader := AHeader;
  ANonce.Prefix := 0;
  ANonce.Sequence := FSendSequence;
  SetLength(Result, SizeOf(AHeader) + Length(APlain) + SizeOf(ATag));
  Move(AHeader, Result[0], SizeOf(AHeader));
  if not AEngine.FullEncryptAndAuthenticate(FSendKey, SizeOf(FSendKey) * 8, @ANonce, @AAad,
    Pointer(APlain), @Result[SizeOf(AHeader)], SizeOf(ANonce), SizeOf(AAad), Length(APlain), ATag) then
    raise EInvalidOpException.Create('业务记录加密失败');
  Move(ATag, Result[SizeOf(AHeader) + Length(APlain)], SizeOf(ATag));
end;

{作用：验证并解密业务记录。使用位置：Stable 重组后。
 实现方法：检查有限乱序窗口，仅在标签通过后更新防重放状态。写入时间：2026-12-02 01:02。}
function TSecureChannel.Open(AId: UInt64; const ARecord: TBytes; out APlain: TBytes): Boolean;
var
  AHeader: TSecureRecordHeader;
  AAad: TSecureRecordAad;
  ANonce: TSecureNonce;
  ASize, ASlot: Integer;
  AEngine: TAesGcmEngine;
begin
  Result := False;
  APlain := nil;
  if ((FMode <> psEncrypted) and not (FInitiator and FEncrypted and (FMode = psPending) and
    (FStage = Byte(shConfirm)))) or (Length(ARecord) <= SECURE_RECORD_OVERHEAD) then
    Exit;
  Move(ARecord[0], AHeader, SizeOf(AHeader));
  if (AHeader.Tag <> SECURE_RECORD_TAG) or (AHeader.Sequence = 0) or
    ((AHeader.Sequence <= FReceiveHigh) and (FReceiveHigh - AHeader.Sequence >= REPLAY_WINDOW)) then
    Exit;
  ASlot := Integer(AHeader.Sequence mod REPLAY_WINDOW);
  if FReceived[ASlot] = AHeader.Sequence then
    Exit;
  AAad.SessionId := AId;
  AAad.RecordHeader := AHeader;
  ANonce.Prefix := 0;
  ANonce.Sequence := AHeader.Sequence;
  ASize := Length(ARecord) - SECURE_RECORD_OVERHEAD;
  SetLength(APlain, ASize);
  if not AEngine.FullDecryptAndVerify(FReceiveKey, SizeOf(FReceiveKey) * 8, @ANonce, @AAad,
    @ARecord[SizeOf(AHeader)], Pointer(APlain), @ARecord[SizeOf(AHeader) + ASize],
    SizeOf(ANonce), SizeOf(AAad), ASize, SizeOf(TAesBlock)) then
  begin
    FillZero(APlain[0], ASize);
    APlain := nil;
    Exit;
  end;
  if AHeader.Sequence > FReceiveHigh then
    FReceiveHigh := AHeader.Sequence;
  FReceived[ASlot] := AHeader.Sequence;
  FMode := psEncrypted;
  FillZero(FConfirmKey);
  Result := True;
end;

{作用：判断明文收包是否已获双方同意。使用位置：会话数据分派。
 实现方法：双方已声明明文且末帧在途时也接受。写入时间：2026-12-02 01:02。}
function TSecureChannel.AllowsInboundPlain: Boolean;
begin
  Result := (FMode = psPlain) or ((FMode = psPending) and not FEncrypted and
    (FStage in [Ord(shFinish), Ord(shConfirm)]));
end;

end.
