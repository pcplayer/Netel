unit P2P.Identity;

interface

uses
  System.SysUtils, mormot.crypt.ecc256r1;

const
  PEER_KEY_FILE_EXTENSION = '.p2pkey';

type
  TPeerPublicIdentity = record
    Id: TGUID;
    Name: string;
    Key: TEccPublicKey;
    function KeyText: string;
    function Fingerprint: string;
    function Encode: string;
    function SaveVerified(const AFileName: string): TDateTime;
    class function Decode(const AText: string): TPeerPublicIdentity; static;
  end;

  TPeerIdentity = class
  private
    FPrivateKey: TEccPrivateKey;
    FPublicKey: TEccPublicKey;
  public
    destructor Destroy; override;
    procedure Generate;
    procedure Restore(const AProtected: TBytes; const AId: TGUID);
    function Protect(const AId: TGUID): TBytes;
    function SealTransfer(ADevice: TPeerIdentity; const ADocument, APassword: string): string;
    function OpenTransfer(ADevice: TPeerIdentity; const APackage, APassword: string): string;
    function Sign(const AData: TBytes): TEccSignature;
    property PublicKey: TEccPublicKey read FPublicKey;
  end;

function ValidPeerPublicKey(const AKey: TEccPublicKey): Boolean;
function DecodePeerPublicKey(const AText: string): TEccPublicKey;

implementation

uses
  System.Classes, System.JSON, System.NetEncoding, System.IOUtils, Winapi.Windows,
  mormot.core.base, mormot.crypt.core;

const
  PEER_KEY_VERSION = 1;
  PEER_KEY_ALGORITHM = 'ECDSA-P256';
  PEER_KEY_FIELD_COUNT = 5;
  PEER_NAME_MAX_LENGTH = 120;
  CRYPTPROTECT_UI_FORBIDDEN = 1;
  TRANSFER_PREFIX = 'NetelRecovery1.';
  TRANSFER_SALT_SIZE = 16;
  TRANSFER_ROUNDS = 600000;
  TRANSFER_MAX_BYTES = 131072;

type
  TIdentityBlob = record
    Size: DWORD;
    Data: PByte;
  end;
  PIdentityBlob = ^TIdentityBlob;

function CryptProtectData(const AInput: TIdentityBlob; ADescription: PWideChar;
  AEntropy: PIdentityBlob; AReserved, APrompt: Pointer; AFlags: DWORD;
  out AOutput: TIdentityBlob): BOOL; stdcall; external 'crypt32.dll';
function CryptUnprotectData(const AInput: TIdentityBlob; ADescription: Pointer;
  AEntropy: PIdentityBlob; AReserved, APrompt: Pointer; AFlags: DWORD;
  out AOutput: TIdentityBlob): BOOL; stdcall; external 'crypt32.dll';

{作用：检查压缩公钥。使用位置：导入文件及接收临时公钥时。
 实现方法：检查压缩点标志并由 mORMot 解压验证曲线点。
 写入时间：2026-12-02 00:53。}
function ValidPeerPublicKey(const AKey: TEccPublicKey): Boolean;
var
  APoint: TEccPublicKeyUncompressed;
  AZero: TEccPublicKeyUncompressed;
begin
  if not (AKey[0] in [2, 3]) then
    Exit(False);
  Ecc256r1Uncompress(AKey, APoint);
  AZero := Default(TEccPublicKeyUncompressed);
  Result := not CompareMem(@APoint, @AZero, SizeOf(APoint));
end;

{作用：解码并验证压缩公钥。使用位置：文件导入和读取持久化绑定。
 实现方法：要求标准 Base64 编码及有效 P-256 曲线点。写入时间：2026-12-02 00:53。}
function DecodePeerPublicKey(const AText: string): TEccPublicKey;
var
  ABytes: TBytes;
begin
  ABytes := TNetEncoding.Base64.DecodeStringToBytes(AText);
  if (Length(ABytes) <> SizeOf(Result)) or
    (TNetEncoding.Base64.EncodeBytesToString(ABytes) <> AText) then
    raise EConvertError.Create('公钥编码无效');
  Move(ABytes[0], Result, SizeOf(Result));
  if not ValidPeerPublicKey(Result) then
    raise EConvertError.Create('公钥曲线点无效');
end;

{作用：编码压缩公钥。使用位置：文件导出和数据库绑定。
 实现方法：把压缩点转换为标准 Base64。写入时间：2026-12-02 00:53。}
function TPeerPublicIdentity.KeyText: string;
var
  ABytes: TBytes;
begin
  SetLength(ABytes, SizeOf(Key));
  Move(Key, ABytes[0], SizeOf(Key));
  Result := TNetEncoding.Base64.EncodeBytesToString(ABytes);
end;

{作用：计算公钥指纹。使用位置：身份与换钥界面。
 实现方法：对压缩点做 SHA-256 并编码为十六进制。
 写入时间：2026-12-02 00:53。}
function TPeerPublicIdentity.Fingerprint: string;
var
  AHash: TSha256Digest;
begin
  AHash := Sha256Digest(@Key, SizeOf(Key));
  SetLength(Result, SizeOf(AHash) * 2);
  BinToHex(@AHash, PChar(Result), SizeOf(AHash));
end;

{作用：序列化公开身份。使用位置：导出公钥文件。
 实现方法：只写出版本、GUID、名称、算法和压缩公钥。
 写入时间：2026-12-02 00:53。}
function TPeerPublicIdentity.Encode: string;
var
  AJson: TJSONObject;
begin
  AJson := TJSONObject.Create;
  try
    AJson.AddPair('version', TJSONNumber.Create(PEER_KEY_VERSION));
    AJson.AddPair('peerId', GUIDToString(Id));
    AJson.AddPair('name', Name);
    AJson.AddPair('algorithm', PEER_KEY_ALGORITHM);
    AJson.AddPair('publicKey', KeyText);
    Result := AJson.ToJSON;
  finally
    AJson.Free;
  end;
end;

{作用：验证并读取公开身份。使用位置：公钥文件导入。
 实现方法：核对字段、GUID、名称和压缩曲线点，再返回值对象。
 写入时间：2026-12-02 00:53。}
class function TPeerPublicIdentity.Decode(const AText: string): TPeerPublicIdentity;
var
  AJson: TJSONValue;
  AObject: TJSONObject;
  AVersion: Integer;
  AId, AAlgorithm: string;
begin
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    if not (AJson is TJSONObject) then
      raise EConvertError.Create('无效的公钥文件');
    AObject := TJSONObject(AJson);
    if (AObject.Count <> PEER_KEY_FIELD_COUNT) or
      not AObject.TryGetValue<Integer>('version', AVersion) or (AVersion <> PEER_KEY_VERSION) or
      not (AObject.GetValue('peerId') is TJSONString) or
      not (AObject.GetValue('name') is TJSONString) or
      not (AObject.GetValue('algorithm') is TJSONString) or
      not (AObject.GetValue('publicKey') is TJSONString) then
      raise EConvertError.Create('公钥文件字段或版本无效');
    AId := AObject.GetValue('peerId').Value;
    Result.Name := AObject.GetValue('name').Value;
    AAlgorithm := AObject.GetValue('algorithm').Value;
    Result.Id := StringToGUID(AId);
    if IsEqualGUID(Result.Id, TGUID.Empty) or
      (Length(Result.Name) > PEER_NAME_MAX_LENGTH) or (AAlgorithm <> PEER_KEY_ALGORITHM) then
      raise EConvertError.Create('公钥文件中的 GUID、名称或算法无效');
    Result.Key := DecodePeerPublicKey(AObject.GetValue('publicKey').Value);
  finally
    AJson.Free;
  end;
end;

{作用：保存并核对公开身份。使用位置：本机公钥导出。
 实现方法：同目录暂存后替换，回读最终文件并返回实际修改时间。写入时间：2026-12-28 01:55。}
function TPeerPublicIdentity.SaveVerified(const AFileName: string): TDateTime;
var
  ATemporary: string;
  ABytes: TBytes;
  AExpected: TPeerPublicIdentity;

  {作用：核对已写入的文件。使用位置：替换前后。
   实现方法：限制读取长度并复用原公钥解码器。写入时间：2026-12-28 01:55。}
  procedure CheckFile(const APath: string);
  var
    AStream: TFileStream;
    ARead: TBytes;
    AActual: TPeerPublicIdentity;
  begin
    AStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
    try
      if AStream.Size <> Length(ABytes) then
        raise EInOutError.Create('公钥文件回读长度不符');
      SetLength(ARead, Length(ABytes));
      AStream.ReadBuffer(ARead[0], Length(ARead));
      AActual := TPeerPublicIdentity.Decode(TEncoding.UTF8.GetString(ARead));
      if not IsEqualGUID(AActual.Id, AExpected.Id) or (AActual.Name <> AExpected.Name) or
        (AActual.KeyText <> AExpected.KeyText) then
        raise EInOutError.Create('公钥文件与本机设备身份不符');
    finally
      AStream.Free;
    end;
  end;

begin
  AExpected := Self;
  ABytes := TEncoding.UTF8.GetBytes(Encode);
  ATemporary := TPath.Combine(ExtractFilePath(AFileName), TPath.GetRandomFileName);
  try
    TFile.WriteAllBytes(ATemporary, ABytes);
    CheckFile(ATemporary);
    if not MoveFileEx(PChar(ATemporary), PChar(AFileName), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
  finally
    if TFile.Exists(ATemporary) then
      TFile.Delete(ATemporary);
  end;
  CheckFile(AFileName);
  Result := TFile.GetLastWriteTime(AFileName);
end;

{作用：清除私钥。使用位置：身份服务释放或换钥时。
 实现方法：销毁对象前清零私钥缓冲区。
 写入时间：2026-12-02 00:53。}
destructor TPeerIdentity.Destroy;
begin
  FillZero(FPrivateKey, SizeOf(FPrivateKey));
  inherited Destroy;
end;

{作用：生成身份密钥。使用位置：新建身份凭据时。
 实现方法：由 mORMot 生成 P-256 密钥对。
 写入时间：2026-12-02 00:53。}
procedure TPeerIdentity.Generate;
begin
  if not Ecc256r1MakeKey(FPublicKey, FPrivateKey) then
    raise EInvalidOpException.Create('无法生成身份密钥');
end;

{作用：加密持久化私钥。使用位置：保存本机身份前。
 实现方法：使用当前 Windows 用户范围的 DPAPI，并把 GUID 纳入保护。
 写入时间：2026-12-02 00:53。}
function TPeerIdentity.Protect(const AId: TGUID): TBytes;
var
  AInput, AEntropy, AOutput: TIdentityBlob;
begin
  AInput.Size := SizeOf(FPrivateKey);
  AInput.Data := @FPrivateKey;
  AEntropy.Size := SizeOf(AId);
  AEntropy.Data := @AId;
  if not CryptProtectData(AInput, nil, @AEntropy, nil, nil, CRYPTPROTECT_UI_FORBIDDEN, AOutput) then
    RaiseLastOSError;
  try
    SetLength(Result, AOutput.Size);
    Move(AOutput.Data^, Result[0], AOutput.Size);
  finally
    LocalFree(HLOCAL(AOutput.Data));
  end;
end;

{作用：恢复已保存的身份密钥。使用位置：打开本机身份存储时。
 实现方法：通过 DPAPI 解封私钥，并重新计算相应的公钥。
 写入时间：2026-12-02 00:53。}
procedure TPeerIdentity.Restore(const AProtected: TBytes; const AId: TGUID);
var
  AInput, AEntropy, AOutput: TIdentityBlob;
begin
  if Length(AProtected) = 0 then
    raise EConvertError.Create('没有可恢复的私钥');
  AInput.Size := Length(AProtected);
  AInput.Data := @AProtected[0];
  AEntropy.Size := SizeOf(AId);
  AEntropy.Data := @AId;
  if not CryptUnprotectData(AInput, nil, @AEntropy, nil, nil, CRYPTPROTECT_UI_FORBIDDEN, AOutput) then
    RaiseLastOSError;
  try
    if AOutput.Size <> SizeOf(FPrivateKey) then
      raise EConvertError.Create('私钥数据长度无效');
    Move(AOutput.Data^, FPrivateKey, SizeOf(FPrivateKey));
    Ecc256r1PublicFromPrivate(FPrivateKey, FPublicKey);
    if not ValidPeerPublicKey(FPublicKey) then
      raise EConvertError.Create('私钥数据无效');
  finally
    FillZero(AOutput.Data^, AOutput.Size);
    LocalFree(HLOCAL(AOutput.Data));
  end;
end;

{作用：签署握手数据。使用位置：本机发出身份认证报文时。
 实现方法：用 SHA-256 生成握手摘要，再用本机私钥签名。
 写入时间：2026-12-02 00:53。}
function TPeerIdentity.Sign(const AData: TBytes): TEccSignature;
var
  AHash: TEccHash;
begin
  AHash := Sha256Digest(Pointer(AData), Length(AData));
  if not Ecc256r1Sign(FPrivateKey, AHash, Result) then
    raise EInvalidOpException.Create('无法签署握手数据');
end;

{作用：封装可携带的账号和主控密钥。使用位置：账号换机导出。
 实现方法：用 mORMot 的随机盐、PBKDF2 和 AES-GCM 认证加密。写入时间：2026-12-27 01:43。}
function TPeerIdentity.SealTransfer(ADevice: TPeerIdentity; const ADocument, APassword: string): string;
var
  ASalt, APasswordBytes, ADoc, APlain, ACipher: RawByteString;
  ABytes: TBytes;
  AKey: TSha256Digest;
  AAes: TAesGcm;
  AKeysSize: Integer;
begin
  if Length(APassword) < 12 then
    raise EArgumentException.Create('恢复包口令至少需要 12 个字符');
  ADoc := UTF8String(ADocument);
  if (ADoc = '') or (Length(ADoc) > TRANSFER_MAX_BYTES div 2) then
    raise EArgumentException.Create('账号恢复资料大小无效');
  ASalt := TAesPrng.Main.FillRandom(TRANSFER_SALT_SIZE);
  APasswordBytes := UTF8String(APassword);
  AKeysSize := SizeOf(FPrivateKey) + SizeOf(ADevice.FPrivateKey);
  SetLength(APlain, AKeysSize + Length(ADoc));
  Move(FPrivateKey, APlain[1], SizeOf(FPrivateKey));
  Move(ADevice.FPrivateKey, APlain[SizeOf(FPrivateKey) + 1], SizeOf(ADevice.FPrivateKey));
  Move(ADoc[1], APlain[AKeysSize + 1], Length(ADoc));
  AAes := nil;
  try
    Pbkdf2HmacSha256(APasswordBytes, ASalt, TRANSFER_ROUNDS, AKey);
    AAes := TAesGcm.Create(AKey, 256);
    ACipher := AAes.MacAndCrypt(APlain, True, True, TRANSFER_PREFIX);
    if ACipher = '' then
      raise EInvalidOpException.Create('无法加密账号恢复包');
    ACipher := ASalt + ACipher;
    SetLength(ABytes, Length(ACipher));
    Move(ACipher[1], ABytes[0], Length(ACipher));
    Result := TRANSFER_PREFIX + TNetEncoding.Base64.EncodeBytesToString(ABytes);
  finally
    AAes.Free;
    FillZero(AKey, SizeOf(AKey));
    if APasswordBytes <> '' then
      FillZero(APasswordBytes[1], Length(APasswordBytes));
    FillZero(APlain[1], Length(APlain));
  end;
end;

{作用：解开账号和主控密钥。使用位置：账号换机导入。
 实现方法：先核对认证标签，再加载私钥并推导对应公钥。写入时间：2026-12-27 01:43。}
function TPeerIdentity.OpenTransfer(ADevice: TPeerIdentity; const APackage, APassword: string): string;
var
  ABytes: TBytes;
  ASalt, APasswordBytes, ACipher, APlain: RawByteString;
  ADoc: UTF8String;
  AKey: TSha256Digest;
  AAes: TAesGcm;
  AKeysSize: Integer;
begin
  if (Length(APackage) > TRANSFER_MAX_BYTES) or not APackage.StartsWith(TRANSFER_PREFIX) or
    (APassword = '') then
    raise EConvertError.Create('账号恢复包格式无效');
  ABytes := TNetEncoding.Base64.DecodeStringToBytes(Copy(APackage, Length(TRANSFER_PREFIX) + 1, MaxInt));
  if Length(ABytes) <= TRANSFER_SALT_SIZE + 48 then
    raise EConvertError.Create('账号恢复包不完整');
  SetString(ASalt, PAnsiChar(@ABytes[0]), TRANSFER_SALT_SIZE);
  SetString(ACipher, PAnsiChar(@ABytes[TRANSFER_SALT_SIZE]), Length(ABytes) - TRANSFER_SALT_SIZE);
  APasswordBytes := UTF8String(APassword);
  AKeysSize := SizeOf(FPrivateKey) + SizeOf(ADevice.FPrivateKey);
  AAes := nil;
  try
    Pbkdf2HmacSha256(APasswordBytes, ASalt, TRANSFER_ROUNDS, AKey);
    AAes := TAesGcm.Create(AKey, 256);
    APlain := AAes.MacAndCrypt(ACipher, False, True, TRANSFER_PREFIX);
    if Length(APlain) <= AKeysSize then
      raise EConvertError.Create('恢复包口令不正确或文件已损坏');
    Move(APlain[1], FPrivateKey, SizeOf(FPrivateKey));
    Move(APlain[SizeOf(FPrivateKey) + 1], ADevice.FPrivateKey, SizeOf(ADevice.FPrivateKey));
    Ecc256r1PublicFromPrivate(FPrivateKey, FPublicKey);
    Ecc256r1PublicFromPrivate(ADevice.FPrivateKey, ADevice.FPublicKey);
    if not ValidPeerPublicKey(FPublicKey) or not ValidPeerPublicKey(ADevice.FPublicKey) then
      raise EConvertError.Create('恢复包密钥无效');
    SetString(ADoc, PAnsiChar(@APlain[AKeysSize + 1]), Length(APlain) - AKeysSize);
    Result := string(ADoc);
  finally
    AAes.Free;
    FillZero(AKey, SizeOf(AKey));
    if APasswordBytes <> '' then
      FillZero(APasswordBytes[1], Length(APasswordBytes));
    if APlain <> '' then
      FillZero(APlain[1], Length(APlain));
  end;
end;

end.
