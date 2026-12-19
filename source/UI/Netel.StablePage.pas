unit Netel.StablePage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ComCtrls, P2P.CommWorker;

type
  TNetelStablePage = class(TFrame)
    MonitorPages: TPageControl;
    StablePage: TTabSheet;
    FList: TListView;
  public
    procedure RefreshStats(const AView: TCommView);
  end;

implementation

uses
  System.SysUtils, P2P.Connection.Intf, P2P.Stable.Intf;

{$R *.dfm}

{ Purpose: Present Stable counters and rates. Usage: VCL snapshot callback.
  Method: Format value records without contacting the protocol stack. }
procedure TNetelStablePage.RefreshStats(const AView: TCommView);
var
  AStats: TStableStats;
  AContact: TContact;
  AItem: TListItem;
begin
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    for AStats in AView.Stable do
    begin
      AItem := FList.Items.Add;
      AItem.Caption := AStats.PeerId;
      for AContact in AView.Contacts do
        if AContact.Id = AStats.PeerId then
        begin
          AItem.Caption := AContact.Name;
          Break;
        end;
      AItem.SubItems.Add(FormatFloat('0.0', AStats.WireBytesPerSecond / 1024));
      AItem.SubItems.Add(FormatFloat('0.0', AStats.DeliveredBytesPerSecond / 1024));
      AItem.SubItems.Add(UIntToStr(AStats.Sent));
      AItem.SubItems.Add(UIntToStr(AStats.Acknowledged));
      AItem.SubItems.Add(UIntToStr(AStats.Lost));
      AItem.SubItems.Add(UIntToStr(AStats.Retransmitted));
      AItem.SubItems.Add(UIntToStr(AStats.Probes));
      AItem.SubItems.Add(UIntToStr(AStats.Delivered));
      AItem.SubItems.Add(UIntToStr(AStats.Unconfirmed));
      if AStats.RttMs > 0 then
        AItem.SubItems.Add(IntToStr(AStats.RttMs))
      else
        AItem.SubItems.Add('—');
      AItem.SubItems.Add(IntToStr(AStats.WindowBytes));
      AItem.SubItems.Add(IntToStr(AStats.InFlightBytes));
      AItem.SubItems.Add(IntToStr(AStats.QueuedBytes));
    end;
  finally
    FList.Items.EndUpdate;
  end;
end;

initialization
  RegisterClass(TNetelStablePage);

end.
