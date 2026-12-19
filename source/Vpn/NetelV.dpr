program NetelV;

{$APPTYPE GUI}
{$R NetelVIcon.res}

uses
  Vcl.Forms,
  NetelV.MainForm in 'NetelV.MainForm.pas',
  NetelV.Listener in 'NetelV.Listener.pas',
  NetelV.Settings in 'NetelV.Settings.pas',
  NetelV.Protocol in 'NetelV.Protocol.pas',
  NetelV.IpConfig in 'NetelV.IpConfig.pas',
  NetelV.Wintun in 'NetelV.Wintun.pas',
  NetelV.Loopback in 'NetelV.Loopback.pas';

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'NetelV';
  Application.CreateForm(TNetelVMainForm, NetelVMainForm);
  Application.Run;
end.
