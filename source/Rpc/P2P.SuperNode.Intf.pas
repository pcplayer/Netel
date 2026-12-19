unit P2P.SuperNode.Intf;

interface

uses
  mormot.core.base;

const
  SUPER_NODE_PREPARE = 1;
  SUPER_NODE_PROBE = 2;
  SUPER_NODE_READ = 3;
  SUPER_NODE_FORWARD = 4;
  SUPER_NODE_ROUTE = 5;

type
  TSuperNodeAddress = record
    IP: string;
    Port: Integer;
  end;

  TSuperNodeRequest = record
    Operation, Slot: Integer;
    RoundId, CandidateId, RelayAuthorization: string;
    Candidate, Source, Destination: TSuperNodeAddress;
  end;

  TSuperNodeReceipt = record
    Address: TSuperNodeAddress;
    Proof: string;
  end;

  TSuperNodeResponse = record
    Accepted: Boolean;
    RelayStatusKnown, RelayEnabled: Boolean;
    TargetBootId, RelayAuthorization: string;
    Observer: TSuperNodeAddress;
    First, Second: TSuperNodeReceipt;
  end;

  ISuperNodeProbeService = interface(IInvokable)
    ['{EB83E5AF-AC03-4040-BDC8-C86846805B84}']
    function VerifySuperNode(const ARequest: TSuperNodeRequest): TSuperNodeResponse;
  end;

implementation

end.
