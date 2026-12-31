unit Netel.PeerSpeed.Intf;

interface

type
  TPeerSpeedDirection = (psdUpload, psdDownload);
  TPeerSpeedOutcome = (psoSuccess, psoUnavailable, psoBusy, psoNoReply,
    psoTimeout, psoDisconnected, psoFailed, psoProgress);
  TPeerSpeedComplete = reference to procedure(AOutcome: TPeerSpeedOutcome; ARate: Double);
  TPeerSpeedStart = function(const APeerId: string; const AId: TGUID;
    ADirection: TPeerSpeedDirection): Boolean of object;

implementation

end.
