unit P2P.Blog.Data;

interface

uses
  System.SysUtils;

function BlogId(const AValue: string): string;
function NewBlogId: string;
function BlogImageReferences(const AMarkdown: string): TArray<string>;
function ValidBlogLabel(const AValue: string; AMaxLength: Integer): Boolean;

implementation

uses
  System.RegularExpressions, System.Generics.Collections, P2P.Blog.Intf, P2P.Json;

{作用：标准化 Blog 标识。使用位置：本机命令与 RPC 查询。
 实现方法：仅接受非零 GUID，统一转为 Firebird 主键格式。写入时间：2026-12-01 16:34。}
function BlogId(const AValue: string): string;
var
  AId: string;
begin
  AId := UpperCase(AValue);
  Result := '';
  if ValidId(AId) and not IsEqualGUID(StringToGUID(AId), TGUID.Empty) then
    Result := AId;
end;

{作用：生成分类、文章、图片或修订标识。使用位置：保存与图片插入。
 实现方法：从系统生成 GUID 并转为主键字符串。写入时间：2026-12-01 16:34。}
function NewBlogId: string;
begin
  Result := NewId;
end;

{作用：提取文章内所引用的图片。使用位置：文章保存。
 实现方法：提取专用地址中的合法标识并按首次出现顺序去重。写入时间：2026-12-01 16:34。}
function BlogImageReferences(const AMarkdown: string): TArray<string>;
var
  AFound: TMatch;
  AId: string;
  AIds: TList<string>;
  APattern: string;
begin
  AIds := TList<string>.Create;
  try
    APattern := TRegEx.Escape(BLOG_IMAGE_URL) +
      '(\{[0-9a-f-]{36}\})(?![a-z0-9/_-])';
    for AFound in TRegEx.Matches(AMarkdown, APattern, [roIgnoreCase]) do
    begin
      AId := BlogId(AFound.Groups[1].Value);
      if (AId <> '') and not AIds.Contains(AId) then
        AIds.Add(AId);
      if AIds.Count > BLOG_MAX_IMAGES then
        raise EArgumentException.Create('一篇文章最多嵌入 8 张图片');
    end;
    Result := AIds.ToArray;
  finally
    AIds.Free;
  end;
end;

{作用：检查标题或分类名。使用位置：本机保存。
 实现方法：限制长度并拒绝不可见控制字符，使标题可以安全分页展示。写入时间：2026-12-01 16:34。}
function ValidBlogLabel(const AValue: string; AMaxLength: Integer): Boolean;
var
  AChar: Char;
begin
  Result := False;
  if (Trim(AValue) = '') or (Length(AValue) > AMaxLength) then
    Exit;
  for AChar in AValue do
    if Ord(AChar) < 32 then
      Exit;
  Result := True;
end;

end.
