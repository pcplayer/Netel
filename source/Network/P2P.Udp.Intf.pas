unit P2P.Udp.Intf;

interface

uses
  System.SyncObjs, P2P.Comm.Intf;

type
  IUdpTransport = interface(ICommSender)
    ['{B01543BE-59B0-4CF2-8181-9E7AA7D803E5}']
    function GetSendInPin: ICommSender;
    procedure SetReceiveOutPin(const APin: ICommReceiver);
    property SendInPin: ICommSender read GetSendInPin;
    property ReceiveOutPin: ICommReceiver write SetReceiveOutPin;
    procedure StopSending;
    procedure WakeOnReceive(AWake: TEvent);
    procedure Pump(AMaxDatagrams: Integer);
    function DroppedDatagrams: UInt64;
    function InboundQueueDepth: Integer;
    function InboundQueueHighWaterMark: Integer;
  end;

implementation

end.
