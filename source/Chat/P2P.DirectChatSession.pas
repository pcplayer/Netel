unit P2P.DirectChatSession;

interface

type
  TDirectChatSession = class
  public
    class function SharedId(const ALocal, ARemote: string): string; static;
  end;

implementation

uses
  System.SysUtils, System.Hash;

{ Purpose: Identify a private conversation. Usage: Both endpoints open a chat.
  Method: Hash the canonical pair in the same order on each Peer. }
class function TDirectChatSession.SharedId(const ALocal, ARemote: string): string;
var
  APair, AHash: string;
begin
  if CompareStr(ALocal, ARemote) < 0 then
    APair := ALocal + ARemote
  else
    APair := ARemote + ALocal;
  AHash := UpperCase(THashSHA2.GetHashString('private:' + APair));
  Result := '{' + Copy(AHash, 1, 8) + '-' + Copy(AHash, 9, 4) + '-' +
    Copy(AHash, 13, 4) + '-' + Copy(AHash, 17, 4) + '-' + Copy(AHash, 21, 12) + '}';
end;

end.
