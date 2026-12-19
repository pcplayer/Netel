unit Netel.Content;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ExtCtrls, Vcl.StdCtrls, Daisy.VCL.Button, Netel.ChatList,
  Daisy.VCL.IconButton;

type
  TNetelContent = class(TFrame)
    MenuHost, PageHost, ChatActions: TPanel;
    FileButton, BoardButton, InviteButton, RemoveButton, LeaveButton: TDaisyButton;
    DesktopButton, DesktopStatus: TDaisyButton;
    MenuSplitter: TSplitter;
    NavigationDivider: TPanel;
    StatusLabel, EmptyConversation: TLabel;
    ChatList: TNetelChatList;
    TitlePanel: TPanel;
    PinButton, MinimizeButton, MaximizeButton, CloseButton: TDaisySquareButton;
  end;

implementation

{$R *.dfm}

initialization
  RegisterClass(TNetelContent);

end.
