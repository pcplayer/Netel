unit P2P.ConnectionReliable.Intf;

interface

uses
  P2P.Comm.Intf, P2P.Stable.Intf;

type
  IConnectionReliable = interface
    ['{E9292482-DCFC-4FB7-8C88-55ADF6AA8B78}']
    function CanQueue(const APeerId: string; ACount: Integer): Boolean;
    procedure Send(const AData: ICommData);
    function StageNextFragment(const APeerId: string; ATargetPending: Integer = 1): Boolean;
    procedure Receive(const AData: ICommData);
    procedure Pump;
    function WaitTime(AMaximum: Cardinal): Cardinal;
    function Snapshot: TStableStats;
    procedure FlushOutput;
    function CanQueueChannel(const APeerId: string; ASessionId: UInt64;
      ACount: Integer): Boolean;
    procedure Retire(const APeerId: string);
    function NeedsReset(const APeerId: string): Boolean;
  end;

implementation

end.
