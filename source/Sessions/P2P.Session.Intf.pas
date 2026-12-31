unit P2P.Session.Intf;

interface

uses
  P2P.Connection.Intf, P2P.Comm.Intf;

type
  ISessionApplication = interface
    ['{AFF10EA7-6792-48E6-AC12-99E713695522}']
    procedure PeerChanged(const APeer: TConnectionPeer);
    function OpenChat(const APeerId, AChatId: string; AIsGroup: Boolean): Boolean;
  end;

  IFileSessionReceiver = interface
    ['{1C60643B-670E-4F32-A113-0E8B82A3B8F4}']
    procedure FilePeerChanged(const APeer: TConnectionPeer);
    function OpenFileSession(const APeerId, ATransferId: string): Boolean;
    procedure Receive(const AData: ICommData);
  end;

  TFileSessionAdmission = (fsaPending, fsaAllowed, fsaRejected);

  IFileSessionAdmission = interface
    ['{F12D97DB-A8EC-4EA1-969F-714815FC0C0E}']
    function CheckFileSession(const APeerId, ATransferId: string): TFileSessionAdmission;
  end;

  TFileSessionOpenFailure = (fsofRejected, fsofClosed, fsofTimeout);

  IFileSessionOpenFailure = interface
    ['{DEA92224-89DF-4C18-A559-37978AB91A33}']
    procedure FileSessionOpenFailed(const APeerId, ATransferId: string;
      AReason: TFileSessionOpenFailure);
  end;

  ISessionManager = interface
    ['{AF09F1A6-D714-450C-8C2B-A4344A3282FC}']
    procedure Pump;
    function CanQueueText(const APeerId, AChatId: string; APayloadSize: Integer; ARequiresStable: Boolean = False): Boolean;
    procedure CloseChat(const AChatId: string);
    procedure ClosePeerChat(const AChatId, APeerId: string);
    function IsOnline(const APeerId: string): Boolean;
  end;

implementation

end.
