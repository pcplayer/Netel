unit P2P.Stable.Intf;

interface

uses
  System.SysUtils, P2P.Comm.Intf;

type
  TStableTraceEvent = procedure(const APeer, ALine: string) of object;
  TStablePeerEvent = procedure(const APeer: string) of object;
  TStableTraceTag = function(const AData: ICommData; const ABytes: TBytes;
    AOffset, ACount: Integer): string of object;
  TStableDataSentEvent = procedure(const APeer, ATag: string;
    AWireBytes: Integer) of object;

  TStableDeliveryEvent = procedure(const AData: ICommData; APayloadOffset: Integer) of object;
  TStableSendOutcome = (ssoDelivered, ssoUnconfirmed);
  TStableSendEvent = procedure(const APeerId: string; AChannelId, AMessageNo: UInt64;
    AOutcome: TStableSendOutcome; const AData: ICommData) of object;

  TStableSendReject = (ssrNone, ssrEngineEpoch, ssrDataEpoch, ssrLifecycle,
    ssrConnectionNotReady, ssrBindingMissing, ssrPinMissing, ssrInvalidLength,
    ssrPeerMismatch, ssrStableNotReady);
  TStableSendRejectCounts = array[Boolean, TStableSendReject] of Int64;

  TStableSendFailureReason = (sfrEpochRetired, sfrConnectionClosed, sfrStaleContext,
    sfrMissingPeer, sfrMissingEndpoint, sfrConnectionUnavailable, sfrAdmissionRejected,
    sfrTransportStopped, sfrCancelled);
  TStableSendFailure = record
    Data: ICommData;
    PeerId: string;
    ChannelId, MessageNo, LocalEpoch, RemoteEpoch: UInt64;
    Reason: TStableSendFailureReason;
  end;
  TStableSendFailureEvent = procedure(const AFailure: TStableSendFailure) of object;

  TStableStats = record
    // First index is RequiresStable. Lifetime of the Connection, across epochs.
    SendRejected: TStableSendRejectCounts;
    PeerId: string;
    Sent, Acknowledged, Lost, Retransmitted, Probes, Delivered, Unconfirmed: UInt64;
    WireBytesPerSecond, DeliveredBytesPerSecond: Int64;
    RttMs, WindowBytes, InFlightBytes, QueuedBytes: Int64;
    PacingRateBps, PacingBucketBytes, PacingBurstBytes: Int64;
    RecoveryEpoch: Int64;
    AckThrough, LargestAck, AckedHistoryPruned, LargestReceived,
      ReceiveThrough, AssembledThrough: UInt64;
    PacketNumberSpan, ReceivedRangeCount, ReceivedRangeDrops,
      AckRangesOmitted, AckFramesSent, AckRangesSent, LastAckRangeCount,
      SpuriousLosses: UInt64;
    PendingAckPackets, DuplicateDataPackets, AckFramesReceived,
      AckFramesWithoutNewPacket, DuplicateAckFrames,
      ExactDuplicateAckFrames: UInt64;
    AckByPacketThreshold, AckByDelay, AckImmediateOutOfOrder,
      AckImmediateGapFilled, AckImmediateDuplicateData,
      AckImmediateDeliveryProgress, AckImmediateControl: UInt64;
    PacingBlockedTurns, WindowBlockedTurns, PersistentCongestionEvents: Int64;
    SentPacketHistoryCount: Int64;
    ReceiveBufferBytes: Int64;
    SourceFragmentCount, SourceFragmentBytes: Int64;
    PendingFragmentCount, PendingFragmentBytes: Int64;
    FeederEmptyWithSource: Int64;
  end;

  IStableStats = interface
    ['{846A222F-A331-4D0F-AD55-6F5CEED1E629}']
    function Snapshot: TArray<TStableStats>;
  end;

  IStableAdmission = interface
    ['{1C014EC4-644A-46AD-8942-AB8519A27FC0}']
    function CanQueueChannel(const AId: string; AChannelId: UInt64;
      ACount, APending: Integer; const AChatId: string = ''): Boolean;
  end;

  IStableControl = interface
    ['{793F032C-2CFA-43CE-8B1F-F6769EC53727}']
    procedure PeerReady(const AId: string; ABudget, ADatagramSize: Integer);
    procedure PeerClosed(const AId: string);
    function NeedsReset(const AId: string): Boolean;
    procedure Pump;
    function CanQueue(const AId: string; ACount: Integer): Boolean;
    function CanQueueChannel(const AId: string; AChannelId: UInt64;
      ACount, APending: Integer): Boolean;
  end;

implementation

end.
