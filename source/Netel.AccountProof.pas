unit Netel.AccountProof;

interface

uses
  System.SysUtils, System.JSON, P2P.Identity;

const
  ACCOUNT_MAX_FILE_BYTES = 131072;
  ACCOUNT_MAX_DEVICES = 16;
  ACCOUNT_DEVICE_MEMBER = 1;
  ACCOUNT_DEVICE_MANAGER = 2;

type
  TAccountDevice = record
    PeerId, PublicKey, Name, CertificateId, Certificate: string;
    JoinedAt, ExpiresAt: Int64;
    Role: Integer;
  end;

  TAccountRoster = record
    AccountId, Name, PublicKey, Generation, SignedText: string;
    Revision, ExpiresAt: Int64;
    Devices: TArray<TAccountDevice>;
    function FindDevice(const APeerId: string): Integer;
  end;

  TAccountProof = class
  private
    class function Encode(const ABytes: TBytes): string; static;
    class function Decode(const AText: string): TBytes; static;
    class function SignCertificate(const ARoster: TAccountRoster;
      const ADevice: TAccountDevice; ASigner: TPeerIdentity): string; static;
    class function ReadDevice(const ARoster: TAccountRoster;
      const AEntry: TJSONObject): TAccountDevice; static;
  public
    class function UtcNow: Int64; static;
    class function KeyText(ASigner: TPeerIdentity): string; static;
    class function Fingerprint(const AKey: string): string; static;
    class function Text(const AObject: TJSONObject; const AName: string): string; static;
    class function Id(const AObject: TJSONObject; const AName: string): string; static;
    class function Number(const AObject: TJSONObject; const AName: string): Int64; static;
    class function Sign(const AObject: TJSONObject; ASigner: TPeerIdentity): string; static;
    class function ReadEnvelope(const AData: string): TJSONObject; static;
    class function Verify(const AData, AKey, AKind: string): TJSONObject; static;
    class function SignRoster(const ARoster: TAccountRoster; ASigner: TPeerIdentity): string; static;
    class function Issue(var ARoster: TAccountRoster; ASigner: TPeerIdentity;
      const APeer: TPeerPublicIdentity; ARole: Integer): string; static;
    class function ReadRoster(const AData, ATrustedKey: string): TAccountRoster; static;
  end;

implementation

uses
  System.DateUtils, System.NetEncoding, System.Hash,
  mormot.crypt.core, mormot.crypt.ecc256r1, mormot.core.base;

const
  // RFC 7515 Compact Serialization, fixed protected {"alg":"ES256"} header.
  ACCOUNT_JWS_HEADER = 'eyJhbGciOiJFUzI1NiJ9';
  ACCOUNT_ROSTER_KIND = 'netel.account.roster.1';
  ACCOUNT_CERT_KIND = 'netel.account.device.1';
  ACCOUNT_CERT_VALID_SECONDS = 365 * 24 * 60 * 60;

{作用：按 Peer 定位设备。使用位置：名单授权和确认。
 实现方法：逐项匹配规范 GUID。写入时间：2026-12-26 23:31。}
function TAccountRoster.FindDevice(const APeerId: string): Integer;
var
  AIndex: Integer;
begin
  for AIndex := 0 to High(Devices) do
    if Devices[AIndex].PeerId = APeerId then
      Exit(AIndex);
  Result := -1;
end;

{作用：取得 UTC 时间。使用位置：签发和校验证书。
 实现方法：使用 RTL Unix 秒转换。写入时间：2026-12-26 23:31。}
class function TAccountProof.UtcNow: Int64;
begin
  Result := DateTimeToUnix(Now, False);
end;

{作用：编码 JWS 字段。使用位置：签名输入及签名。
 实现方法：用无填充的 URL 安全 Base64。写入时间：2026-12-26 23:31。}
class function TAccountProof.Encode(const ABytes: TBytes): string;
begin
  Result := TNetEncoding.Base64.EncodeBytesToString(ABytes).Replace('+', '-').
    Replace('/', '_').Replace('=', '');
end;

{作用：解码 JWS 字段。使用位置：验签。
 实现方法：回编码检查规范表示。写入时间：2026-12-26 23:31。}
class function TAccountProof.Decode(const AText: string): TBytes;
var
  AValue: string;
begin
  AValue := AText.Replace('-', '+').Replace('_', '/');
  AValue := AValue + StringOfChar('=', (4 - Length(AValue) mod 4) mod 4);
  Result := TNetEncoding.Base64.DecodeStringToBytes(AValue);
  if Encode(Result) <> AText then
    raise EConvertError.Create('账号签名数据编码无效');
end;

{作用：读取公钥编码。使用位置：保存账号及核对指纹。
 实现方法：复用现有设备公钥格式。写入时间：2026-12-26 23:31。}
class function TAccountProof.KeyText(ASigner: TPeerIdentity): string;
var
  AIdentity: TPeerPublicIdentity;
begin
  AIdentity := Default(TPeerPublicIdentity);
  AIdentity.Key := ASigner.PublicKey;
  Result := AIdentity.KeyText;
end;

{作用：生成账号或设备指纹。使用位置：管理页。
 实现方法：先验证公钥，再沿用现有身份指纹。写入时间：2026-12-26 23:31。}
class function TAccountProof.Fingerprint(const AKey: string): string;
var
  AIdentity: TPeerPublicIdentity;
begin
  AIdentity := Default(TPeerPublicIdentity);
  AIdentity.Key := DecodePeerPublicKey(AKey);
  Result := AIdentity.Fingerprint;
end;

{作用：读取签名载荷的字符串字段。使用位置：账号文件和名单校验。
 实现方法：要求恰好一个同名字符串字段。写入时间：2026-12-26 23:31。}
class function TAccountProof.Text(const AObject: TJSONObject; const AName: string): string;
var
  APair: TJSONPair;
  AFound: Boolean;
begin
  AFound := False;
  Result := '';
  for APair in AObject do
    if APair.JsonString.Value = AName then
    begin
      if AFound or not (APair.JsonValue is TJSONString) then
        raise EConvertError.Create('账号字段无效：' + AName);
      AFound := True;
      Result := APair.JsonValue.Value;
    end;
  if not AFound then
    raise EConvertError.Create('缺少账号字段：' + AName);
end;

{作用：读取规范标识。使用位置：设备及账号引用。
 实现方法：拒绝空 GUID 和非规范表示。写入时间：2026-12-26 23:31。}
class function TAccountProof.Id(const AObject: TJSONObject; const AName: string): string;
var
  AId: TGUID;
begin
  Result := Text(AObject, AName);
  AId := StringToGUID(Result);
  if IsEqualGUID(AId, TGUID.Empty) or (GUIDToString(AId) <> Result) then
    raise EConvertError.Create('账号标识无效：' + AName);
end;

{作用：读取版本及时间。使用位置：验收签名对象。
 实现方法：保留完整 Int64 十进制表示。写入时间：2026-12-26 23:31。}
class function TAccountProof.Number(const AObject: TJSONObject; const AName: string): Int64;
var
  AText: string;
begin
  AText := Text(AObject, AName);
  if not TryStrToInt64(AText, Result) or (Result <= 0) or (AText <> IntToStr(Result)) then
    raise EConvertError.Create('账号数值无效：' + AName);
end;

{作用：签署账号业务对象。使用位置：名单及配对文件生成。
 实现方法：以现有 P-256 签名接口生成 ES256 JWS。写入时间：2026-12-26 23:31。}
class function TAccountProof.Sign(const AObject: TJSONObject; ASigner: TPeerIdentity): string;
var
  ASignature: TEccSignature;
  ABytes: TBytes;
begin
  Result := ACCOUNT_JWS_HEADER + '.' + Encode(TEncoding.UTF8.GetBytes(AObject.ToJSON));
  ASignature := ASigner.Sign(TEncoding.ASCII.GetBytes(Result));
  SetLength(ABytes, SizeOf(ASignature));
  Move(ASignature, ABytes[0], SizeOf(ASignature));
  Result := Result + '.' + Encode(ABytes);
  if Length(Result) > ACCOUNT_MAX_FILE_BYTES then
    raise EConvertError.Create('账号签名资料超出限制');
end;

{作用：读取未认证的路由字段。使用位置：按 Peer 或配对编号查找已信任的验签依据。
 实现方法：限制长度并解析 JWS 载荷。业务使用前仍需验签。写入时间：2026-12-26 23:31。}
class function TAccountProof.ReadEnvelope(const AData: string): TJSONObject;
var
  AParts: TArray<string>;
  AValue: TJSONValue;
begin
  if (AData = '') or (Length(AData) > ACCOUNT_MAX_FILE_BYTES) then
    raise EConvertError.Create('账号签名资料长度无效');
  AParts := AData.Split(['.']);
  if (Length(AParts) <> 3) or (AParts[0] <> ACCOUNT_JWS_HEADER) then
    raise EConvertError.Create('账号签名格式无效');
  AValue := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(Decode(AParts[1])));
  if not (AValue is TJSONObject) then
  begin
    AValue.Free;
    raise EConvertError.Create('账号签名内容无效');
  end;
  Result := TJSONObject(AValue);
end;

{作用：用已确定的公钥核对账号对象。使用位置：签名文件导入。
 实现方法：对原 JWS 字节验签，再核对用途。写入时间：2026-12-26 23:31。}
class function TAccountProof.Verify(const AData, AKey, AKind: string): TJSONObject;
var
  AParts: TArray<string>;
  ASignature: TEccSignature;
  ABytes, AInput: TBytes;
  AHash: TEccHash;
  AObject: TJSONObject;
begin
  if (AData = '') or (Length(AData) > ACCOUNT_MAX_FILE_BYTES) then
    raise EConvertError.Create('账号签名资料长度无效');
  AParts := AData.Split(['.']);
  if (Length(AParts) <> 3) or (AParts[0] <> ACCOUNT_JWS_HEADER) then
    raise EConvertError.Create('账号签名格式无效');
  ABytes := Decode(AParts[2]);
  if Length(ABytes) <> SizeOf(ASignature) then
    raise EConvertError.Create('账号签名长度无效');
  Move(ABytes[0], ASignature, SizeOf(ASignature));
  AInput := TEncoding.ASCII.GetBytes(AParts[0] + '.' + AParts[1]);
  AHash := Sha256Digest(Pointer(AInput), Length(AInput));
  if not Ecc256r1Verify(DecodePeerPublicKey(AKey), AHash, ASignature) then
    raise EConvertError.Create('账号签名验证失败');
  AObject := ReadEnvelope(AData);
  try
    if Text(AObject, 'kind') <> AKind then
      raise EConvertError.Create('账号资料用途无效');
    Result := AObject;
    AObject := nil;
  finally
    AObject.Free;
  end;
end;

{作用：签发设备证书。使用位置：名单首次建立或增加设备。
 实现方法：绑定账号、名单批次和设备公钥。写入时间：2026-12-26 23:31。}
class function TAccountProof.SignCertificate(const ARoster: TAccountRoster;
  const ADevice: TAccountDevice; ASigner: TPeerIdentity): string;
var
  AObject: TJSONObject;
begin
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACCOUNT_CERT_KIND);
    AObject.AddPair('account', ARoster.AccountId);
    AObject.AddPair('generation', ARoster.Generation);
    AObject.AddPair('certificate', ADevice.CertificateId);
    AObject.AddPair('peer', ADevice.PeerId);
    AObject.AddPair('publicKey', ADevice.PublicKey);
    AObject.AddPair('notBefore', IntToStr(ADevice.JoinedAt));
    AObject.AddPair('expires', IntToStr(ADevice.ExpiresAt));
    Result := Sign(AObject, ASigner);
  finally
    AObject.Free;
  end;
end;

{作用：生成新增设备及整份名单。使用位置：建立账号和批准配对。
 实现方法：保留已有证书，对新名单独立签名。写入时间：2026-12-26 23:31。}
class function TAccountProof.Issue(var ARoster: TAccountRoster; ASigner: TPeerIdentity;
  const APeer: TPeerPublicIdentity; ARole: Integer): string;
var
  ADevice: TAccountDevice;
  AId: TGUID;
begin
  if (Length(ARoster.Devices) >= ACCOUNT_MAX_DEVICES) or
    (ARoster.FindDevice(GUIDToString(APeer.Id)) >= 0) then
    raise EInvalidOpException.Create('设备已加入或已达到名单上限');
  if ARoster.Revision = High(Int64) then
    raise EInvalidOpException.Create('账号名单版本已达到上限');
  ADevice := Default(TAccountDevice);
  ADevice.PeerId := GUIDToString(APeer.Id);
  ADevice.PublicKey := APeer.KeyText;
  ADevice.Name := APeer.Name;
  if ADevice.Name = '' then
    ADevice.Name := ADevice.PeerId;
  ADevice.Role := ARole;
  ADevice.JoinedAt := UtcNow;
  ADevice.ExpiresAt := ADevice.JoinedAt + ACCOUNT_CERT_VALID_SECONDS;
  CreateGUID(AId);
  ADevice.CertificateId := GUIDToString(AId);
  ADevice.Certificate := SignCertificate(ARoster, ADevice, ASigner);
  ARoster.Devices := ARoster.Devices + [ADevice];
  Inc(ARoster.Revision);
  ARoster.ExpiresAt := ADevice.ExpiresAt;
  Result := SignRoster(ARoster, ASigner);
  ARoster.SignedText := Result;
end;

{作用：签署当前账号名单。使用位置：设备签发和账号改名。
 实现方法：编码当前版本和原设备证书，再由账号私钥签署。写入时间：2026-12-27 00:27。}
class function TAccountProof.SignRoster(const ARoster: TAccountRoster; ASigner: TPeerIdentity): string;
var
  AObject, AEntry: TJSONObject;
  AEntries: TJSONArray;
  ADevice: TAccountDevice;
begin
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('kind', ACCOUNT_ROSTER_KIND);
    AObject.AddPair('account', ARoster.AccountId);
    AObject.AddPair('name', ARoster.Name);
    AObject.AddPair('generation', ARoster.Generation);
    AObject.AddPair('revision', IntToStr(ARoster.Revision));
    AObject.AddPair('expires', IntToStr(ARoster.ExpiresAt));
    AEntries := TJSONArray.Create;
    AObject.AddPair('devices', AEntries);
    for ADevice in ARoster.Devices do
    begin
      AEntry := TJSONObject.Create;
      AEntries.AddElement(AEntry);
      AEntry.AddPair('name', ADevice.Name);
      AEntry.AddPair('role', IntToStr(ADevice.Role));
      AEntry.AddPair('joined', IntToStr(ADevice.JoinedAt));
      AEntry.AddPair('certificate', ADevice.Certificate);
    end;
    Result := Sign(AObject, ASigner);
  finally
    AObject.Free;
  end;
end;

{作用：验证名单内的证书。使用位置：读入账号名单。
 实现方法：验签后核对归属、日期、设备公钥和角色。写入时间：2026-12-26 23:31。}
class function TAccountProof.ReadDevice(const ARoster: TAccountRoster;
  const AEntry: TJSONObject): TAccountDevice;
var
  ACert: TJSONObject;
  ARole: Int64;
begin
  Result := Default(TAccountDevice);
  Result.Certificate := Text(AEntry, 'certificate');
  ACert := Verify(Result.Certificate, ARoster.PublicKey, ACCOUNT_CERT_KIND);
  try
    if (Id(ACert, 'account') <> ARoster.AccountId) or
      (Id(ACert, 'generation') <> ARoster.Generation) then
      raise EConvertError.Create('设备证书的账号或批次不匹配');
    Result.PeerId := Id(ACert, 'peer');
    Result.CertificateId := Id(ACert, 'certificate');
    Result.PublicKey := Text(ACert, 'publicKey');
    DecodePeerPublicKey(Result.PublicKey);
    Result.JoinedAt := Number(AEntry, 'joined');
    Result.ExpiresAt := Number(ACert, 'expires');
    Result.Name := Text(AEntry, 'name');
    ARole := Number(AEntry, 'role');
    if (Number(ACert, 'notBefore') <> Result.JoinedAt) or
      (Result.JoinedAt > Result.ExpiresAt) or
      (TEncoding.UTF8.GetByteCount(Result.Name) > 120) or
      ((ARole <> ACCOUNT_DEVICE_MEMBER) and (ARole <> ACCOUNT_DEVICE_MANAGER)) then
      raise EConvertError.Create('设备名单内容无效');
    Result.Role := Integer(ARole);
  finally
    ACert.Free;
  end;
end;

{作用：验证并装载签名名单。使用位置：读取或提交设备绑定。
 实现方法：只用调用方提供的信任公钥，校验唯一设备和管理角色。写入时间：2026-12-26 23:31。}
class function TAccountProof.ReadRoster(const AData, ATrustedKey: string): TAccountRoster;
var
  AObject: TJSONObject;
  AEntries, AEntry: TJSONValue;
  ADevice, APrevious: TAccountDevice;
  AManagers: Integer;
begin
  Result := Default(TAccountRoster);
  AObject := Verify(AData, ATrustedKey, ACCOUNT_ROSTER_KIND);
  try
    Result.AccountId := Id(AObject, 'account');
    Result.Generation := Id(AObject, 'generation');
    Result.Name := Text(AObject, 'name');
    Result.PublicKey := ATrustedKey;
    Result.Revision := Number(AObject, 'revision');
    Result.ExpiresAt := Number(AObject, 'expires');
    Result.SignedText := AData;
    AEntries := AObject.GetValue('devices');
    if not (AEntries is TJSONArray) or (TJSONArray(AEntries).Count < 1) or
      (TJSONArray(AEntries).Count > ACCOUNT_MAX_DEVICES) or (System.SysUtils.Trim(Result.Name) = '') or
      (TEncoding.UTF8.GetByteCount(Result.Name) > 120) or (AObject.Count <> 7) then
      raise EConvertError.Create('账号名单内容无效');
    AManagers := 0;
    for AEntry in TJSONArray(AEntries) do
    begin
      if not (AEntry is TJSONObject) then
        raise EConvertError.Create('账号设备记录无效');
      ADevice := ReadDevice(Result, TJSONObject(AEntry));
      for APrevious in Result.Devices do
        if (APrevious.PeerId = ADevice.PeerId) or
          (APrevious.CertificateId = ADevice.CertificateId) then
          raise EConvertError.Create('账号名单包含重复设备');
      if ADevice.Role = ACCOUNT_DEVICE_MANAGER then
        Inc(AManagers);
      Result.Devices := Result.Devices + [ADevice];
    end;
    if AManagers <> 1 then
      raise EConvertError.Create('账号名单的管理设备无效');
  finally
    AObject.Free;
  end;
end;

end.
