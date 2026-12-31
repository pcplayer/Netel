unit P2P.PeerDiscovery.Intf;

interface

uses
  mormot.core.base;

const
  PEER_LIST_PAGE_SIZE = 16;
  WAN_DIRECT_OBSERVATION_MS = 60000;

type
  TWanPeerEndpoint = record
    PeerId: string;
    IP: string;
    Port: Integer;
  end;

  TWanPeerEndpoints = array of TWanPeerEndpoint;

  TDirectoryPeerCheck = function(const APeerId, AIP: string; APort: Word;
    AProbe: Boolean): string of object;

  TWanPeerRoute = record
    Target, Source: TWanPeerEndpoint;
    TargetBootId: string;
  end;

  TWanPeerObservation = record
    IP: string;
    Port: Integer;
    BootId: string;
    AgeMs: Integer;
  end;

  TWanDirectPeer = record
    PeerId: string;
    IP: string;
    Port: Integer;
    AgeMs: Integer;
  end;

  TWanDirectPeersPage = record
    Rows: TArray<TWanDirectPeer>;
    NextPeerId: string;
  end;

  ILanPeerDiscoveryService = interface(IInvokable)
    ['{3D3C3AEA-9BE4-4CD5-A5F6-350EB77C66C8}']
    function WanDirectPeers(const ATargetPeerId, AAfterPeerId: string): TWanDirectPeersPage;
  end;

  IPeerDiscoveryService = interface(IInvokable)
    ['{AC2EDC2D-D8AF-4258-B166-85CD19DE8914}']
    function PeerList(AOffset: Integer): TWanPeerEndpoints;
    function FindPeer(const APeerId: string): TWanPeerEndpoints;
    function SupportsRelay: Boolean;
    function RecentPeer(const APeerId: string): TWanPeerObservation;
    function ResolvePeer(const APeerId, ASourceId: string): TWanPeerRoute;
  end;

implementation

end.
