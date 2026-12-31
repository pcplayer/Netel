unit P2P.Comm.Intf;

interface

uses
  System.SysUtils, P2P.Peer.Intf;

type
  TPeerEndpoint = P2P.Peer.Intf.TPeerEndpoint;

const
  PRIMARY_SOCKET_ID = 1;

type
  TCommSendState = (cssPending, cssDelivered, cssFailed);

  // 本地发送凭据。只有可靠引擎认领前允许取消，结果在通讯线程结算。
  ICommSendTicket = interface
    function Cancelled: Boolean;
    function State: TCommSendState;
    procedure Complete(ADelivered: Boolean);
  end;

  TCommContext = record
    PeerId: string;
    ChatId: string;
    ChatEpoch: Int64;
    IsGroup: Boolean;
    IsFile: Boolean;
    BeforeConnection, ViaRelay: Boolean;
    RealtimeDatagram: Boolean; // 仅限本地发送路径，不进入线格式。
    RelaySource, RelayServer: TPeerEndpoint;
    RelayRouteId: UInt64; // 本机的回程绑定编号，不写入 UDP 报文。
    LocalEpoch, RemoteEpoch: UInt64;
    SendTicket: ICommSendTicket;
  end;

  ICommData = interface
    ['{5176755D-D9B3-41C8-8243-B7D2B9569242}']
    function GetPeer: IPeer;
    procedure SetPeer(const AValue: IPeer);
    property Peer: IPeer read GetPeer write SetPeer;
    function GetEndpoint: TPeerEndpoint;
    procedure SetEndpoint(const AValue: TPeerEndpoint);
    function GetContext: TCommContext;
    procedure SetContext(const AValue: TCommContext);
    property Context: TCommContext read GetContext write SetContext;
    function GetRequiresStable: Boolean;
    procedure SetRequiresStable(AValue: Boolean);
    property RequiresStable: Boolean read GetRequiresStable write SetRequiresStable;
    function GetDeliveryAccepted: Boolean;
    procedure SetDeliveryAccepted(AValue: Boolean);
    property DeliveryAccepted: Boolean read GetDeliveryAccepted write SetDeliveryAccepted;
    procedure SetReceivePending(AValue: Boolean);
    function ReceivePending: Boolean;
    procedure SetPayload(const ABytes: TBytes);
    procedure SharePayload(const ABytes: TBytes);
    procedure PushHeader(const AHeader; ASize: Integer);
    procedure SetConnectionHeader(const AHeader; ASize: Integer);
    function InnerSize: Integer;
    function PayloadSize: Integer;
    procedure BorrowDatagram(out ABytes: TBytes; out ACount: Integer);
    procedure BorrowPayload(out ABytes: TBytes; out AOffset, ACount: Integer);
    function CopyPayload: TBytes;
    function Consume(ACount: Integer): Boolean;
    property Endpoint: TPeerEndpoint read GetEndpoint write SetEndpoint;
    // 仅在本机 PIN 间传递，不参与报文序列化。0 表示尚未指定。
    function GetLocalSocketId: Cardinal;
    procedure SetLocalSocketId(AValue: Cardinal);
    property LocalSocketId: Cardinal read GetLocalSocketId write SetLocalSocketId;
  end;

  ICommSender = interface
    ['{D716DC5B-605B-430C-8BCE-17230441E612}']
    procedure Send(const AData: ICommData);
  end;

  ICommReceiver = interface
    ['{960996FE-CDB3-4F36-96F1-A1028D11726B}']
    procedure Receive(const AData: ICommData);
  end;

{$IFDEF STABLE_LOOPBACK_TRACE}
  TCommDataAcquireTiming = record
    StartQpc, LocalQpc, ScanQpc, WorkQpc: Int64;
    Scanned: Integer;
    Reused: Boolean;
  end;

  ICommDataPoolDiagnostics = interface
    ['{93CC98F6-B542-467A-8217-C1BC77CC37C8}']
    function RetainedCount: Integer;
    function LastAcquireTiming: TCommDataAcquireTiming;
  end;
{$ENDIF}

  ICommDataPool = interface
    ['{1782C844-27C5-44D0-A49F-6F571FE7C252}']
    function Acquire: ICommData;
  end;

implementation

end.
