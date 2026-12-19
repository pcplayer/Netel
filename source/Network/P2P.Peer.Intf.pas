unit P2P.Peer.Intf;

interface

type
  TPeerEndpoint = record
    IP: string;
    Port: Word;
  end;

  IPeer = interface
    ['{E49D1606-AF63-457B-9BB3-5D25061F9A51}']
    procedure Initialize(const AId: string; const AEndpoint: TPeerEndpoint);
    function GetId: string;
    function GetEndpoint: TPeerEndpoint;
    procedure SetEndpoint(const AValue: TPeerEndpoint);
    property Id: string read GetId;
    property Endpoint: TPeerEndpoint read GetEndpoint write SetEndpoint;
  end;

implementation

end.
