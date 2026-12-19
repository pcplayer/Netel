unit P2P.Json;

interface

uses
  System.JSON;

function ParseObject(const AText: string): TJSONObject;
function NewId: string;
function ValidId(const AValue: string): Boolean;

implementation

uses
  System.SysUtils;

{ Purpose: Read an object. Usage: Protocol and storage boundaries.
  Method: Transfer ownership only if the parsed JSON value is an object. }
function ParseObject(const AText: string): TJSONObject;
var
  AValue: TJSONValue;
begin
  AValue := TJSONObject.ParseJSONValue(AText);
  if AValue is TJSONObject then
    Exit(TJSONObject(AValue));
  AValue.Free;
  Result := nil;
end;

{ Purpose: Create a stable identifier. Usage: Peers, groups and messages.
  Method: Generate a GUID and use a canonical uppercase representation. }
function NewId: string;
var
  AId: TGUID;
begin
  if CreateGUID(AId) <> 0 then
    raise EInOutError.Create('Cannot generate GUID');
  Result := GUIDToString(AId);
end;

{ Purpose: Validate a canonical GUID. Usage: Read received identifiers.
  Method: Check braces, hyphens and uppercase hexadecimal characters. }
function ValidId(const AValue: string): Boolean;
var
  AIndex: Integer;
begin
  if (Length(AValue) <> 38) or (AValue[1] <> '{') or (AValue[38] <> '}') then
    Exit(False);
  for AIndex := 2 to 37 do
    if AIndex in [10, 15, 20, 25] then
    begin
      if AValue[AIndex] <> '-' then
        Exit(False);
    end
    else if not CharInSet(AValue[AIndex], ['0'..'9', 'A'..'F']) then
      Exit(False);
  Result := True;
end;

end.
