unit P2P.PeerConnection;

interface

uses
  P2P.Connection.Intf;

type
  TPeerConnection = class
  public
    Contact: TConnectionPeer;
    StableReady: Boolean;
    InboundId: UInt64;
    OutboundId: UInt64;
    RemoteBoot: string;
    LastAck: UInt64;
    RetiredIds: TArray<UInt64>;
    LocalRetiredIds: TArray<UInt64>;
    RotationReply: UInt64;
  end;

implementation

end.
