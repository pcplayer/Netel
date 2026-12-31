unit P2P.Chat.Intf;

interface

uses
  System.SysUtils, P2P.Comm.Intf, P2P.Storage.Intf, P2P.Board.Data, P2P.GroupSecurity, mormot.core.base;

type
  TContact = record
    Id: string;
    Name: string;
    Endpoint: TPeerEndpoint;
    Online: Boolean;
  end;

  TChatInfo = record
    Id: string;
    Title: string;
    Owner: string;
    OtherAccountId, DeliveryText: string;
    UnreadCount: Integer;
    FriendRevision: Int64;
    IsGroup: Boolean;
    IsAccount: Boolean;
    CanManageAccountGroup: Boolean;
    CanLeaveAccountGroup: Boolean;
    Closed: Boolean;
    Pinned, Hidden: Boolean;
    Revision: Integer;
    Members: TArray<string>;
    AccountMemberNames: TArray<string>;
    MemberHistory: TArray<string>;
    Recipients: TArray<string>;
    LastMessage: TChatMessage;
    LastIncomingSequence: Int64;
    GroupSecurity: TGroupSummary;
  end;

  TFriendRequest = record
    Id, PeerId, MessageText: string;
    Outgoing, Acknowledged: Boolean;
    Decision: Integer;
  end;

  IFriendProfileService = interface(IInvokable)
    ['{5A720CE7-9C9D-40E2-919A-2FA133F71CDC}']
    function FriendProfileGet: string;
    function FriendProfileChanged: Boolean;
  end;

  TIncomingChatHandler = procedure(const AChatId: string) of object;

  TGroupJoinedHandler = procedure(const AChatId, ATitle: string) of object;
  TIncomingBoardHandler = procedure(const AChatId: string;
    const AOperation: TBoardOperation) of object;

  IChatService = interface
    ['{2969FBE3-8DB2-454A-B4C8-FF287F963568}']
    procedure Pump;
    procedure SetIncomingBoardHandler(AHandler: TIncomingBoardHandler);
    procedure SendBoard(const AChatId, ADraftPeer: string;
      const AOperations: TArray<TBoardOperation>);
    procedure SetIncomingChatHandler(AHandler: TIncomingChatHandler);
    procedure SetGroupJoinedHandler(AHandler: TGroupJoinedHandler);
    function LocalId: string;
    function Version: UInt64;
    function Contacts: TArray<TContact>;
    function FriendRequests: TArray<TFriendRequest>;
    procedure RequestFriend(const APeerId, AMessage: string);
    procedure DecideFriend(const AId: string; AAccept: Boolean);
    function Chats: TArray<TChatInfo>;
    function OpenDirect(const APeerId: string): string;
    procedure ToggleChatPin(const AChatId: string);
    procedure DeleteChat(const AChatId: string);
    function CreateGroup(const ATitle: string): string;
    procedure RenameGroup(const AChatId, ATitle: string);
    procedure Invite(const AChatId, APeerId: string);
    procedure RemoveMember(const AChatId, APeerId: string);
    procedure LeaveGroup(const AChatId: string);
    function SendDirectText(const APeerId, AText: string): Integer;
    function SendText(const AChatId, AText: string): Integer;
    function History(const AChatId: string; ABefore: Int64;
      ALimit: Integer): TArray<TChatMessage>;
    function SendImage(const AChatId, ADraftPeer: string; const AImage: TBytes): Integer;
    function ReadImage(const AChatId: string; ASequence: Int64): TBytes;
    function SendVoice(const AChatId, ADraftPeer: string; const AVoice: TBytes): Integer;
    function ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
  end;

implementation

end.
