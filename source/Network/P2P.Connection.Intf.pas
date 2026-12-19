unit P2P.Connection.Intf;

interface

uses
  P2P.Comm.Intf, P2P.Peer.Intf;

type
  TContact = record
    Id: string;
    Name: string;
    Endpoint: TPeerEndpoint;
    Online: Boolean;
  end;

  IConnectionReceiver = interface
    ['{15E31C0D-4BB8-4D72-9B1E-FC0A16523624}']
    procedure PeerChanged(const APeer: TContact);
  end;

  IConnections = interface
    ['{C3C7FAD8-AD69-46E5-B5B8-B61B75E92DEA}']
    function GetPeer(const APeerId: string): IPeer;
    procedure Pump;
    function CanSendPacket(const APeerId: string; APayloadSize: Integer): Boolean;
    function IsOnline(const APeerId: string): Boolean;
  end;

implementation

end.
