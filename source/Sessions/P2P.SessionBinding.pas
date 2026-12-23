unit P2P.SessionBinding;

interface

uses
  System.Generics.Collections, P2P.Comm.Intf;

type
  TSessionBinding = class
  public
    PeerId: string;
    ChatId: string;
    RemoteChatEpoch: Int64;
    Id: UInt64;
    IsGroup: Boolean;
    IsFile: Boolean;
    Opened: Boolean;
    Closed: Boolean;
    LastOpen: UInt64;
    Attempts: Integer;
    LastClose: UInt64;
    CloseAttempts: Integer;
    ClosePending: Boolean;
    Pending: TQueue<ICommData>;
    ReliableSent: TList<ICommData>;
    constructor Create;
    destructor Destroy; override;
  end;

implementation

{ Purpose: Initialize the send queue. Usage: Bind a short session ID.
  Method: Own a FIFO of pooled data references. }
constructor TSessionBinding.Create;
begin
  inherited Create;
  Pending := TQueue<ICommData>.Create;
  ReliableSent := TList<ICommData>.Create;
end;

{ Purpose: Release pending messages. Usage: Session teardown.
  Method: Drop all retained data references when the binding is freed. }
destructor TSessionBinding.Destroy;
begin
  ReliableSent.Free;
  Pending.Free;
  inherited Destroy;
end;

end.
