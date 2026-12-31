unit P2P.StableConnection.Intf;

interface

uses
  System.SysUtils, P2P.Comm.Intf, P2P.Peer.Intf, P2P.Stable.Intf,
  P2P.StableDeliveryChannels.Intf;

type
  TStableConnectionState = (scHandshaking, scReady, scResetting, scClosed);

  TClosePath = record
    LocalId, RemoteId: UInt64;
    Endpoint, VerifiedSource: TPeerEndpoint;
    SocketId: Cardinal;
    ViaRelay: Boolean;
  end;

  TStableConnectionStatus = record
    PeerId: string;
    RemoteBoot: string;
    Generation, RemoteGeneration: UInt64;
    Endpoint: TPeerEndpoint;
    ObservedEndpoint: TPeerEndpoint;
    Online: Boolean;
    StableReady: Boolean;
    ViaRelay: Boolean;
    DirectHandshakeConfirmed: Boolean;
  end;

  IStableConnection = interface(ICommReceiver)
    ['{9E083E86-6E93-44AF-98ED-5D696A0C620F}']
    procedure Initialize(const AEndpoint: TPeerEndpoint;
      const ADeliveredChannelsPool: IDeliveredChannelsPool = nil;
      ALocalSocketId: Cardinal = PRIMARY_SOCKET_ID);
    procedure Configure(const ALocalId, ABootId: string;
      const APool: ICommDataPool; const AOutput: ICommSender);
    function GetEndpoint: TPeerEndpoint;
    function GetLocalSocketId: Cardinal;
    function UseVerifiedSource(AGeneration: UInt64; const ASource: TPeerEndpoint): Boolean;
    function IsVerifiedSource(const ASource: TPeerEndpoint): Boolean;
    function GetState: TStableConnectionState;
    function GetInboundId: UInt64;
    function GetOutboundId: UInt64;
    function GetPeerId: string;
    function ReadRemoteBoot: string;
    function GetStableReady: Boolean;
    procedure BindPeer(const APeer: IPeer);
    procedure SetReceiveOutPin(const APin: ICommReceiver);
    procedure SetPeerResolver(
      const AResolver: TFunc<string, TPeerEndpoint, IPeer>);
    procedure SetStatusHandler(const AHandler: TProc<TStableConnectionStatus>);
    procedure SetDeliveryHandler(const AHandler: TProc<ICommData>);
    procedure SetSendFailureHandler(const AHandler: TStableSendFailureEvent);
    procedure SetTraceHandlers(const ATrace: TStableTraceEvent;
      const ATraceTag: TStableTraceTag;
      const ADataSent: TStableDataSentEvent);
    procedure SetSchedulerWake(const AHandler: TProc);
    procedure QueueBusiness(const AData: ICommData);
    procedure SendPacket(const AData: ICommData);
    procedure SendHello;
    procedure PumpControl(AMaxPackets: Integer);
    procedure PumpReliable;
    function PumpSender: Boolean;
    function StageNextFragment(ATargetPending: Integer = 1): Boolean;
    function SenderWaitTime(AMaximum: Cardinal): Cardinal;
    procedure RequestReset;
    function PendingControlCount: Integer;
    function PendingAckCount: Integer;
    function PendingBusinessCount: Integer;
    function GetLastReceivedAt: Int64;
    function HeartbeatDue(ANow, AInterval: Int64): Boolean;
    function GetStats: TStableStats;
    procedure ResetSameEndpoint;
    procedure Close;
    procedure FlushReliableOutput;
    function PendingSessionBusinessCount(ASessionId: UInt64): Integer;
    function ReadClosePath(out APath: TClosePath): Boolean;
    function CloseEpoch(ALocalId, ARemoteId: UInt64): Boolean;
    property Endpoint: TPeerEndpoint read GetEndpoint;
    property LocalSocketId: Cardinal read GetLocalSocketId;
    property State: TStableConnectionState read GetState;
    property InboundId: UInt64 read GetInboundId;
    property OutboundId: UInt64 read GetOutboundId;
    property PeerId: string read GetPeerId;
    property RemoteBoot: string read ReadRemoteBoot;
    property StableReady: Boolean read GetStableReady;
  end;

implementation

end.
