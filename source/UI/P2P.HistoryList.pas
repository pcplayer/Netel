unit P2P.HistoryList;

interface

uses
  System.Classes, Winapi.Messages, Vcl.StdCtrls;

type
  THistoryList = class(TListBox)
  private
    FOnOlder: TNotifyEvent;
  protected
    procedure WndProc(var AMessage: TMessage); override;
  public
    property OnOlder: TNotifyEvent read FOnOlder write FOnOlder;
  end;

implementation

uses
  Winapi.Windows;

{ Purpose: Detect a request for earlier history. Usage: Chat history scrolling.
  Method: Notify the form after an upward scroll reaches the oldest loaded row. }
procedure THistoryList.WndProc(var AMessage: TMessage);
var
  AScrollingUp: Boolean;
begin
  AScrollingUp := ((AMessage.Msg = WM_MOUSEWHEEL) and (SmallInt(AMessage.WParamHi) > 0)) or
    ((AMessage.Msg = WM_VSCROLL) and (AMessage.WParamLo <> SB_ENDSCROLL)) or
    ((AMessage.Msg = WM_KEYDOWN) and (AMessage.WParam in [VK_UP, VK_PRIOR, VK_HOME]));
  inherited WndProc(AMessage);
  if AScrollingUp and Assigned(FOnOlder) and (Items.Count <> 0) and (TopIndex = 0) then
    FOnOlder(Self);
end;

end.
