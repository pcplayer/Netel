unit P2P.SharedFiles.Intf;

interface

uses
  mormot.core.base;

const
  SharedPageSize = 16;

type
  TSharedEntry = record
    Id, Name: string;
    Size: Int64;
  end;

  TSharedEntries = array of TSharedEntry;

  TShareScope = (ssLegacy, ssPublic, ssFriends, ssSelectedFriends, ssInvalid);

  TLocalShare = record
    Id, Name, Folder: string;
    Peers: TArray<string>;
    Scope: TShareScope;
  end;

  TLocalShares = array of TLocalShare;

  ISharedFilesService = interface(IInvokable)
    ['{D90AEDC3-0B08-4ACE-8231-BEF21E42C347}']
    function GetLatestVersion: string;
    function RequestUpdate(const ADigest, ATransferId: string): Boolean;
    function SharedFolders(AOffset: Integer): TSharedEntries;
    function SharedFiles(const AShareId: string; AOffset: Integer;
      out AEntries: TSharedEntries): Boolean;
    function RequestSharedFile(const AShareId, AName, ATransferId: string): Boolean;
  end;

implementation

end.
