unit P2P.Desktop.Grants;

interface

uses
  System.SysUtils, P2P.Storage.Intf, P2P.Desktop.Access;

type
  TDesktopGrantRow = record
    PeerId: TGUID;
    Name, VerifiedKey: string;
    Saved: Boolean;
    Grant: TDesktopAccessGrant;
  end;

function ReadDesktopGrant(const AStore: IChatStore; const APeer: TGUID;
  out AGrant: TDesktopAccessGrant): Boolean;
procedure WriteDesktopGrant(const AStore: IChatStore; const AGrant: TDesktopAccessGrant);
procedure DeleteDesktopGrant(const AStore: IChatStore; const APeer: TGUID);

implementation

uses
  System.DateUtils, System.JSON;

{作用：生成远程访问的本地状态键。使用位置：保存、读取及撤销。
 实现方法：用业务前缀加完整 GUID，保持在 APP_STATE 的 40 字符限制内。
 写入时间：2026-12-10 11:25。}
function GrantKey(const APeer: TGUID): string;
begin
  Result := 'D:' + GUIDToString(APeer);
end;

{作用：读取本机保存的访问授权。使用位置：建立预授权会话前。
 实现方法：验证版本、权限、公钥、显示器和 UTC 到期时间。写入时间：2026-12-10 11:25。}
function ReadDesktopGrant(const AStore: IChatStore; const APeer: TGUID;
  out AGrant: TDesktopAccessGrant): Boolean;
var
  AValue: TJSONValue;
  AObject: TJSONObject;
  AVersion, AMode: Integer;
  AExpiry, AText: string;
begin
  AGrant := Default(TDesktopAccessGrant);
  Result := False;
  AText := AStore.ReadState(GrantKey(APeer));
  if (AText = '') or (Length(AText) > 1024) then
    Exit;
  AValue := TJSONObject.ParseJSONValue(AText);
  try
    if not (AValue is TJSONObject) then
      Exit;
    AObject := TJSONObject(AValue);
    if not AObject.TryGetValue<Integer>('v', AVersion) or ((AVersion <> 1) and (AVersion <> 2)) or
      not AObject.TryGetValue<Integer>('mode', AMode) or (AMode < 0) or
      (AMode > Ord(High(TDesktopAccessMode))) or
      not AObject.TryGetValue<string>('key', AGrant.PublicKey) or
      not AObject.TryGetValue<string>('display', AGrant.DisplayId) or
      not AObject.TryGetValue<string>('expiry', AExpiry) or
      (AGrant.PublicKey = '') then
      Exit;
    if (AVersion = 1) and (AGrant.DisplayId = '') then
      Exit;
    if (AVersion = 2) and (not AObject.TryGetValue<Boolean>('disabled', AGrant.Disabled) or
      not AObject.TryGetValue<Boolean>('rdp', AGrant.Rdp)) then
      Exit;
    if (AExpiry <> '') and not TryISO8601ToDate(AExpiry, AGrant.ExpiresUtc, True) then
      Exit;
    AGrant.PeerId := APeer;
    AGrant.Mode := TDesktopAccessMode(AMode);
    Result := True;
  finally
    AValue.Free;
  end;
end;

{作用：保存本机确认的访问授权。使用位置：好友授权设置。
 实现方法：用版本化 JSON 和 ISO 8601 UTC 时间写入账户状态。
 写入时间：2026-12-10 11:25。}
procedure WriteDesktopGrant(const AStore: IChatStore; const AGrant: TDesktopAccessGrant);
var
  AObject: TJSONObject;
  AExpiry: string;
begin
  AExpiry := '';
  if AGrant.ExpiresUtc <> 0 then
    AExpiry := DateToISO8601(AGrant.ExpiresUtc, True);
  AObject := TJSONObject.Create;
  try
    AObject.AddPair('v', TJSONNumber.Create(2));
    AObject.AddPair('disabled', TJSONBool.Create(AGrant.Disabled));
    AObject.AddPair('rdp', TJSONBool.Create(AGrant.Rdp));
    AObject.AddPair('mode', TJSONNumber.Create(Ord(AGrant.Mode)));
    AObject.AddPair('key', AGrant.PublicKey);
    AObject.AddPair('display', AGrant.DisplayId);
    AObject.AddPair('expiry', TJSONString.Create(AExpiry));
    AStore.WriteState(GrantKey(AGrant.PeerId), AObject.ToJSON);
  finally
    AObject.Free;
  end;
end;

{作用：撤销一位好友的保存授权。使用位置：本机撤销命令。
 实现方法：清空该 Peer 的独立状态记录。写入时间：2026-12-10 11:25。}
procedure DeleteDesktopGrant(const AStore: IChatStore; const APeer: TGUID);
begin
  AStore.WriteState(GrantKey(APeer), '');
end;

end.
