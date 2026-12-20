unit P2P.Peer.Intf;

interface

uses
  System.SysUtils;

type
  TPeerEndpoint = record
    IP: string;
    Port: Word;
  end;

  TPeerProfile = record
    PeerId, Name, Slogan, Encoded: string;
  end;
  TPeerProfileField = (pfName, pfSlogan, pfAvatar);
  TPeerProfileFields = set of TPeerProfileField;
  TPeerProfileNotice = procedure(const APeerId: string) of object;

  IPeer = interface
    ['{E49D1606-AF63-457B-9BB3-5D25061F9A51}']
    procedure Initialize(const AId: string; const AEndpoint: TPeerEndpoint);
    function GetId: string;
    function GetEndpoint: TPeerEndpoint;
    procedure SetEndpoint(const AValue: TPeerEndpoint);
    function GetProfile: TPeerProfile;
    function UpdateProfile(const AProfile: TPeerProfile; AFields: TPeerProfileFields;
      const APersist: TProc<TPeerProfile> = nil): Boolean;
    procedure ConfigureProfileNotices(const AFriends: TFunc<TArray<string>>;
      const AOnline: TFunc<string, Boolean>; ANotify: TPeerProfileNotice);
    procedure PumpProfileNotices;
    property Profile: TPeerProfile read GetProfile;
    property Id: string read GetId;
    property Endpoint: TPeerEndpoint read GetEndpoint write SetEndpoint;
  end;

implementation

end.
