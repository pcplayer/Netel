unit P2P.SessionDispatch;

interface

uses
  System.SysUtils, P2P.Protocol;

function SessionHeaderSize(AId: UInt64): Integer;
function ReadSessionPacket(const ABytes: TBytes; out AId: UInt64;
  out APayload: TBytes): Boolean;

implementation

{ Purpose: Size a session prefix. Usage: Admission and binary framing.
  Method: Use the shared protocol integer encoding. }
function SessionHeaderSize(AId: UInt64): Integer;
begin
  Result := VarIntSize(AId);
end;

{ Purpose: Unwrap session data. Usage: After connection validation.
  Method: Check the encoded length and decode the short ID and payload. }
function ReadSessionPacket(const ABytes: TBytes; out AId: UInt64;
  out APayload: TBytes): Boolean;
var
  ACount: Integer;
begin
  Result := ReadVarInt(ABytes, AId, ACount) and (Length(ABytes) > ACount);
  if Result then
    APayload := Copy(ABytes, ACount);
end;

end.
