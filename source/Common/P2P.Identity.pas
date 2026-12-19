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
    function Sign(const AData: TBytes): TEccSignature;
    property PublicKey: TEccPublicKey read FPublicKey;
  end;

function ValidPeerPublicKey(const AKey: TEccPublicKey): Boolean;
function DecodePeerPublicKey(const AText: string): TEccPublicKey;

implementation

uses
  System.Classes, System.JSON, System.NetEncoding, Winapi.Windows,
  mormot.core.base, mormot.crypt.core;

const
  PEER_KEY_VERSION = 1;
  PEER_KEY_ALGORITHM = 'ECDSA-P256';
  PEER_KEY_FIELD_COUNT = 5;
  PEER_NAME_MAX_LENGTH = 120;
  CRYPTPROTECT_UI_FORBIDDEN = 1;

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

end.
