unit Netel.Update;

interface

uses
  System.SysUtils, P2P.Identity;

const
{$IFDEF NETEL_NUMBERED_BUILD}
{$I NetelBuildNumber.inc}
{$ELSE}
  NETEL_BUILD_NUMBER = 0;
{$ENDIF}
{$IFDEF NETEL_RELEASE_KEY}
{$I NetelReleaseKey.inc}
{$ELSE}
  PublisherKey = 'AhQTeOHR9qw905efUQjnsxl8690CAzpKmSTtFYdRkqeZ';    //如果你是开发者，你想用户通过你自己的 Netel 作为升级新程序的发布节点，你可以把这个 key 替换为你自己的 Netel 创建的公钥。
{$ENDIF}
  UpdateFile = 'Netel.zip';

type
  TUpdatePackage = record
    Build: Integer;
    Size: Int64;
    Version, Digest, ImageHash, Ticket: string;
    class function Parse(const AText: string; AMinimum: Integer): TUpdatePackage; static;
    class function Publish(AIdentity: TPeerIdentity; const AVersion, AFolder: string): TUpdatePackage; static;
    function Image(const AFolder: string): TBytes;
    procedure Cache(const AFolder: string);
    procedure Announce;
  end;

function UpdateRoot: string;
function CachedTicket: string;
function UpdateFolder(const ADigest: string): string;
function IsPublisher(AIdentity: TPeerIdentity): Boolean;

implementation

uses
  Winapi.Windows, System.IOUtils, System.Hash, System.NetEncoding, System.Zip, System.Classes,
  mormot.core.base, mormot.crypt.core, mormot.crypt.ecc256r1;

const
  MaxSize = 256 * 1024 * 1024;

{作用：定位更新区。使用位置：下载与安装。实现方法：固定在程序同卷。写入时间：2026-12-24 17:32。}
function UpdateRoot: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'Update\';
end;

{作用：定位缓存。使用位置：分发。实现方法：按已验签的摘要分目录。写入时间：2026-12-24 17:32。}
function UpdateFolder(const ADigest: string): string;
begin
  Result := UpdateRoot + ADigest + '\';
end;

{作用：读取签名清单。使用位置：查询服务。实现方法：发布指针只保存一个清单。写入时间：2026-12-24 17:32。}
function CachedTicket: string;
begin
  Result := '';
  if FileExists(UpdateRoot + 'release.txt') then
    Result := TFile.ReadAllText(UpdateRoot + 'release.txt', TEncoding.UTF8);
end;

{作用：确认发布身份。使用位置：本机发布。实现方法：比较内置公钥。写入时间：2026-12-24 17:32。}
function IsPublisher(AIdentity: TPeerIdentity): Boolean;
var
  AId: TPeerPublicIdentity;
begin
  Result := False;
  if not Assigned(AIdentity) or (PublisherKey = '') then
    Exit;
  AId.Key := AIdentity.PublicKey;
  Result := AId.KeyText = PublisherKey;
end;

{作用：构造签名输入。使用位置：发布与验证。实现方法：固定用途前缀和原始清单。写入时间：2026-12-24 17:32。}
function SignedBytes(const AText: string): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes('Netel.Update.v1'#0 + AText);
end;

{作用：校验发布清单。使用位置：选源、下载和安装。实现方法：固定公钥验签后解析固定字段。写入时间：2026-12-24 17:32。}
class function TUpdatePackage.Parse(const AText: string; AMinimum: Integer): TUpdatePackage;
var
  AParts: TArray<string>;
  ABytes: TBytes;
  ASignature: TEccSignature;
  AHash: TEccHash;
  AKey: TEccPublicKey;
  C: Char;
begin
  if (PublisherKey = '') or (Length(AText) > 1024) then
    raise EInvalidOpException.Create('未配置发布公钥或清单过长');
  AParts := AText.Split(['|']);
  if (Length(AParts) <> 7) or (AParts[0] <> 'Netel.Win64.Netel.exe') then
    raise EConvertError.Create('升级清单格式错误');
  ABytes := TNetEncoding.Base64.DecodeStringToBytes(AParts[6]);
  if Length(ABytes) <> SizeOf(ASignature) then
    raise EConvertError.Create('签名长度错误');
  Move(ABytes[0], ASignature, SizeOf(ASignature));
  ABytes := SignedBytes(Copy(AText, 1, LastDelimiter('|', AText) - 1));
  AHash := Sha256Digest(Pointer(ABytes), Length(ABytes));
  AKey := DecodePeerPublicKey(PublisherKey);
  if not Ecc256r1Verify(AKey, AHash, ASignature) then
    raise EInvalidOpException.Create('开发者签名无效');
  Result.Version := AParts[1];
  Result.Build := StrToInt(AParts[2]);
  Result.Size := StrToInt64(AParts[3]);
  Result.Digest := AParts[4];
  Result.ImageHash := AParts[5];
  Result.Ticket := AText;
  if (Result.Build <= AMinimum) or (Result.Size <= 0) or (Result.Size > MaxSize) or
    (Length(Result.Digest) <> 64) or (Length(Result.ImageHash) <> 64) then
    raise EConvertError.Create('版本或文件信息不符合要求');
  for C in Result.Digest + Result.ImageHash do
    if not CharInSet(C, ['0'..'9', 'a'..'f', 'A'..'F']) then
      raise EConvertError.Create('摘要格式错误');
end;

{作用：计算映像摘要。使用位置：签发和解包。实现方法：使用 RTL 同一种十六进制格式。写入时间：2026-12-24 17:34。}
function BytesHash(const ABytes: TBytes): string;
var
  AHash: THashSHA2;
begin
  AHash := THashSHA2.Create;
  AHash.Update(ABytes);
  Result := AHash.HashAsString;
end;

{作用：生成正式包。使用位置：开发者手动发布。实现方法：只打包当前进程映像并签名。写入时间：2026-12-24 17:32。}
class function TUpdatePackage.Publish(AIdentity: TPeerIdentity;
  const AVersion, AFolder: string): TUpdatePackage;
var
  AZip: TZipFile;
  ABytes, AImage: TBytes;
  AText: string;
  ASignature: TEccSignature;
begin
  if not IsPublisher(AIdentity) or (NETEL_BUILD_NUMBER <= 0) then
    raise EInvalidOpException.Create('仅开发者身份可发布带 Build 编号的版本');
  ForceDirectories(AFolder);
  AImage := TFile.ReadAllBytes(ParamStr(0));
  AZip := TZipFile.Create;
  try
    AZip.Open(AFolder + UpdateFile, zmWrite);
    AZip.Add(AImage, 'Netel.exe');
  finally
    AZip.Free;
  end;
  ABytes := TFile.ReadAllBytes(AFolder + UpdateFile);
  AText := Format('Netel.Win64.Netel.exe|%s|%d|%d|%s|%s', [AVersion, NETEL_BUILD_NUMBER,
    Length(ABytes), BytesHash(ABytes), BytesHash(AImage)]);
  ASignature := AIdentity.Sign(SignedBytes(AText));
  SetLength(ABytes, SizeOf(ASignature));
  Move(ASignature, ABytes[0], Length(ABytes));
  Result := Parse(AText + '|' + TNetEncoding.Base64.EncodeBytesToString(ABytes), 0);
  Result.Cache(AFolder);
  Result.Announce;
end;

{作用：验证程序映像。使用位置：下载完成与安装。实现方法：从同一内存副本验包和读取唯一允许项。写入时间：2026-12-24 17:32。}
function TUpdatePackage.Image(const AFolder: string): TBytes;
var
  AData: TMemoryStream;
  AZip: TZipFile;
  AFile: TFileStream;
begin
  AData := TMemoryStream.Create;
  try
    AFile := TFileStream.Create(AFolder + UpdateFile, fmOpenRead or fmShareDenyWrite);
    try
      if AFile.Size <> Size then
        raise EReadError.Create('升级包长度不符');
      AData.CopyFrom(AFile, Size);
    finally
      AFile.Free;
    end;
    AData.Position := 0;
    if THashSHA2.GetHashString(AData) <> Digest then
      raise EReadError.Create('升级包摘要不符');
    AData.Position := 0;
    AZip := TZipFile.Create;
    try
      AZip.Open(AData, zmRead);
      if (AZip.FileCount <> 1) or (AZip.FileNames[0] <> 'Netel.exe') or
        (AZip.FileInfo[0].UncompressedSize > MaxSize) then
        raise EReadError.Create('升级包包含不允许的文件');
      AZip.Read(0, Result);
    finally
      AZip.Free;
    end;
    if BytesHash(Result) <> ImageHash then
      raise EReadError.Create('程序摘要不符');
  finally
    AData.Free;
  end;
end;

{作用：登记转发包。使用位置：本地发布和下载完成。实现方法：先验证再写指针。写入时间：2026-12-24 17:32。}
procedure TUpdatePackage.Cache(const AFolder: string);
var
  ADest: string;
begin
  Image(AFolder);
  ADest := UpdateFolder(Digest);
  ForceDirectories(ADest);
  if not FileExists(ADest + UpdateFile) then
    TFile.Move(AFolder + UpdateFile, ADest + UpdateFile)
  else
    Image(ADest);
  TFile.WriteAllText(ADest + 'ticket.txt', Ticket, TEncoding.UTF8);
end;

{作用：公开已授权缓存。使用位置：发布或来源复核后。实现方法：同卷原子更新转发清单。写入时间：2026-12-24 17:52。}
procedure TUpdatePackage.Announce;
var
  ATemp: string;
begin
  ATemp := UpdateRoot + TGUID.NewGuid.ToString + '.tmp';
  TFile.WriteAllText(ATemp, Ticket, TEncoding.UTF8);
  Win32Check(MoveFileEx(PChar(ATemp), PChar(UpdateRoot + 'release.txt'),
    MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH));
end;

end.
