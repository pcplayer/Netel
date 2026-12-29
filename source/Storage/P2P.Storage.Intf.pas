unit P2P.Storage.Intf;

interface

uses
  System.SysUtils, P2P.Protocol;

type
  TChatMessage = record
    Sequence: Int64;
    Audience: Integer;
    AuthorProof: string;
    Epoch: Int64;
    MemberId: Integer;
    MessageSeq: Int64;
    StoredAt: TDateTime;
    Id: string;
    Sender: string;
    SenderName: string;
    Body: string;
    Kind: TChatMessageKind;
    ImageData, VoiceData: TBytes;
    Outgoing: Boolean;
  end;

  TIncomingSequence = record
    ChatId: string;
    Sequence: Int64;
  end;

  IChatStore = interface
    ['{B450670E-9525-4F4D-969A-2AE33424DF6A}']
    function ReadState(const AKey: string): string;
    procedure MarkFriend(const APeerId: string);
    procedure SaveApprovedFriend(const APeerId, AFriendRequests: string);
    procedure RemoveFriend(const APeerId, AFriendRequests: string);
    procedure WriteState(const AKey, AValue: string);
    procedure DeleteChatHistory(const AChatId, AChatState: string);
    function NextMessageSequence: Int64;
    function ChatEpoch(const AChat: string; AMember: Integer): Int64;
    function SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
      const ASign: TFunc<TChatMessage, string>): Boolean;
    function SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
      ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
    function HasChatStreams(const AChat: string): Boolean;
    function NeededRanges(const AChat, APage: string): TArray<string>;
    function ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
      const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
    function AddMessage(const AChatId: string; const AMessage: TChatMessage): Boolean;
    function ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
    function ReadHistory(const AChatId: string; ABefore: Int64;
      ALimit: Integer): TArray<TChatMessage>;
    function ReadImage(const AChatId: string; ASequence: Int64): TBytes;
    function ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
  end;

implementation

end.
