unit P2P.StablePeer;

interface

uses
  System.SysUtils, System.SyncObjs, System.Generics.Collections, P2P.Comm.Intf,
  P2P.Peer.Intf,
  P2P.StableFrames, P2P.StableCongestion, P2P.StableRecovery,
  P2P.StableReassembly, P2P.Stable.Intf;

type
  TStableRetryCause = (srcNone, srcPacketThreshold, srcTimeThreshold, srcPto);

  TStablePendingFragment = record
    ChannelId, MessageNo: UInt64;
    FragmentIndex: Integer;
    FragmentBytes: Integer;
{$IF DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
    QueuedQpc: Int64;
{$IFEND}
  end;

  TStableFragment = record
    Offset, Count: Integer;
    PacketNo: UInt64;
    Acked, InFlight, Queued: Boolean;
    Retries: UInt64;
    RetryCause: TStableRetryCause;
    RetryAckRxId, RetryAckProgressNo, RetryLargestAck,
      RetryAckFingerprint: UInt64;
  end;

  TStableReceivedFragment = record
    ChannelId, MessageNo: UInt64;
    TotalLength: UInt32;
    Bytes: TBytes;
  end;

  TStableReceiveArrival = record
    FirstSeenAt, LastDuplicateAt: Int64;
    ReceiveCount: UInt64;
    CountComplete: Boolean;
  end;

  TStableSentPacket = class
  public
    PacketNo, ChannelId, MessageNo: UInt64;
    AttemptNo, LargestAckAtSend, AckProgressAtSend: UInt64;
    AckedHigherPackets: Byte;
    AckedHigherPacketNo1, AckedHigherPacketNo2, AckedHigherPacketNo3: UInt64;
    AckedHigherAttemptNo1, AckedHigherAttemptNo2,
      AckedHigherAttemptNo3: UInt64;
    FragmentIndex: Integer;
    SentAt: Int64;
    WireBytes: Integer;
    Retries: UInt64;
    InFlight, Acked, Lost: Boolean;
  end;

  TStableMessage = class
  public
    Data: ICommData;
    Bytes: TBytes;
    Count: Integer;
    TraceTag: string;
    ChannelId, Number: UInt64;
    Fragments: TArray<TStableFragment>;
    Cursor: Integer;
    Unacked: Integer;
    LastProgress: Int64;
    LastProbe: Int64;
  end;

  TStableChannel = class
  public
    NextSend, Delivered, RemoteDelivered: UInt64;
{$IFDEF STABLE_CREDIT_PROFILE}
    CreditBlockedAt: Int64;
{$ENDIF}
    SendClosed, ReceiveClosed, ClosePending: Boolean;
    DeliveryInProgress: Boolean;
    PendingDelivery: ICommData;
    LastClose: Int64;
    CloseAttempts: Integer;
    Incoming: TObjectDictionary<UInt64, TStableReassembly>;
    SendMessages: TList<TStableMessage>; // 借用 Outgoing 持有的消息，由发送域管理。
    MessageCursor: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  TStablePeer = class
  private
    FPeer: IPeer;
    FResetPending: Integer;
    FChannelLock: TCriticalSection;
    function GetResetPending: Boolean;
    procedure SetResetPending(AValue: Boolean);
    function GetId: string;
  public
    Channels: TObjectDictionary<UInt64, TStableChannel>;
    Outgoing: TObjectList<TStableMessage>;
    SendChannels: TList<TStableChannel>; // 按首次发送顺序轮转，通道由 Channels 持有。
    PendingFragments: TQueue<TStablePendingFragment>;
    SentPackets: TObjectList<TStableSentPacket>;
    SentPacketByNo: TDictionary<UInt64, TStableSentPacket>;
    PendingReceive: TDictionary<UInt64, TStableReceivedFragment>;
    PendingDeliveryChannels: TList<UInt64>; // 由接收域管理。
    ReceiveArrivals: TDictionary<UInt64, TStableReceiveArrival>;
    ReceiveArrivalOrder: TQueue<UInt64>;
    RecentAckFingerprintCounts: TDictionary<UInt64, Integer>;
    RecentAckFingerprints: TQueue<UInt64>;
    Congestion: TStableCongestion;
    Recovery: TStableRecovery;
    Budget, HeaderOverhead: Integer;
    LastPacket, LastAttempt, LargestAck, RemoteAckThrough, ReceivedThrough,
      AssembledThrough, AckChannel, AckReceiveNo, AckProgressNo,
      LastAckFingerprint, LastAckProgressFingerprint: UInt64;
    LargestReceived, ReceivedRangeDrops, AckRangesOmitted,
      AckFramesSent: UInt64;
    AckRangesSent, LastAckRangeCount: UInt64;
    PendingAckPackets, DuplicateDataPackets, AckFramesReceived,
      AckFramesWithoutNewPacket, DuplicateAckFrames,
      ExactDuplicateAckFrames: UInt64;
    AckByPacketThreshold, AckByDelay, AckImmediateOutOfOrder,
      AckImmediateGapFilled, AckImmediateDuplicateData,
      AckImmediateDeliveryProgress, AckImmediateControl: UInt64;
    SpuriousLosses: UInt64;
    LastPersistentCongestionAttempt: UInt64;
    AckedHistoryPruned: UInt64;
    ReceivedRanges: TList<TStablePacketRange>;
    AckDue: Int64;
    Cursor, SendChannelCursor, QueuedBytes: Integer;
    SourceFragmentCount, SourceFragmentBytes: Int64;
    PendingFragmentCount, PendingFragmentBytes, FeederEmptyWithSource: Int64;
    PendingReceiveBytes: Int64;
    PacingBlockedTurns, WindowBlockedTurns, PersistentCongestionEvents: Int64;
    PtoBase, LastPto, RateAt: Int64;
    WireBytes, DeliveredBytes, LastWireBytes, LastDeliveredBytes: UInt64;
    Stats, LogStats: TStableStats;
    LogAt, LogWire, LogDelivered, LogPumpAt, LogPumpGap: Int64;
    LogAckAt, LogSendAt, LogWaitAt: Int64;
{$IF DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
    LastFirstSendQpc, LastFirstSendWindowBlocks, LastFirstSendPacingBlocks: Int64;
    LastFirstSendSourceFragments, LastFirstSendPendingFragments: Int64;
{$IFEND}
    LogWait: string;
    constructor Create(const APeer: IPeer; ABudget, ADatagramSize: Integer);
    destructor Destroy; override;
    function FindChannel(AId: UInt64; ACreate: Boolean): TStableChannel;
    property ResetPending: Boolean read GetResetPending write SetResetPending;
    property Peer: IPeer read FPeer;
    property Id: string read GetId;
  end;

implementation

{作用：原子查询可靠代次的退出标志。
 使用位置：发送和接收数据域共同判断是否继续处理时。
 实现方法：只共享整数标志，不跨域获取数据锁。
 写入时间：2026-11-20 13:17。}
function TStablePeer.GetResetPending: Boolean;
begin
  Result := TInterlocked.CompareExchange(FResetPending, 0, 0) <> 0;
end;

{作用：原子设置可靠代次的退出标志。
 使用位置：接收校验失败、发送超时或结束代次时。
 实现方法：使用原子交换发布标志。
 写入时间：2026-11-20 13:17。}
procedure TStablePeer.SetResetPending(AValue: Boolean);
begin
  TInterlocked.Exchange(FResetPending, Ord(AValue));
end;

{ Purpose: Initialize a channel. Usage: First send or valid fragment.
  Method: Start message numbers at one and own the reassembly records. }
{作用：创建可靠传输通道状态。
 使用位置：首次发送或收到有效分片时。
 实现方法：从消息编号一开始并持有重组记录。
 写入时间：2026-11-19 00:10（补注）。}
constructor TStableChannel.Create;
begin
  inherited Create;
  NextSend := 1;
  Incoming := TObjectDictionary<UInt64, TStableReassembly>.Create([doOwnsValues]);
  SendMessages := TList<TStableMessage>.Create;
end;

{ Purpose: Release incoming messages. Usage: Closing a connection.
  Method: Destroy all retained reassembly records. }
{作用：释放通道中的接收重组状态。
 使用位置：连接代次结束时。
 实现方法：销毁该通道拥有的重组记录。
 写入时间：2026-11-19 00:10（补注）。}
destructor TStableChannel.Destroy;
begin
  SendMessages.Free;
  Incoming.Free;
  inherited Destroy;
end;

{ Purpose: Initialize one connection's Stable state. Usage: Negotiated connection.
  Method: Keep a fixed datagram budget and a controller for this path. }
{作用：创建关联唯一 IPeer 的可靠传输状态。
 使用位置：Connection 绑定身份后建立可靠组件时。
 实现方法：持有原 IPeer 接口并初始化分片预算、通道和拥塞状态。
 写入时间：2026-11-19 00:10（补注）。}
constructor TStablePeer.Create(const APeer: IPeer; ABudget, ADatagramSize: Integer);
begin
  inherited Create;
  if APeer = nil then
    raise EArgumentNilException.Create('Stable Peer identity is nil');
  FChannelLock := TCriticalSection.Create;
  FPeer := APeer;
  Budget := ABudget;
  HeaderOverhead := ADatagramSize - ABudget;
  Channels := TObjectDictionary<UInt64, TStableChannel>.Create([doOwnsValues]);
  Outgoing := TObjectList<TStableMessage>.Create;
  SendChannels := TList<TStableChannel>.Create;
  PendingFragments := TQueue<TStablePendingFragment>.Create;
  SentPackets := TObjectList<TStableSentPacket>.Create(True);
  SentPacketByNo := TDictionary<UInt64, TStableSentPacket>.Create;
  PendingReceive := TDictionary<UInt64, TStableReceivedFragment>.Create;
  ReceiveArrivals := TDictionary<UInt64, TStableReceiveArrival>.Create;
  ReceiveArrivalOrder := TQueue<UInt64>.Create;
  RecentAckFingerprintCounts := TDictionary<UInt64, Integer>.Create;
  RecentAckFingerprints := TQueue<UInt64>.Create;
  ReceivedRanges := TList<TStablePacketRange>.Create;
  Congestion := TStableCongestion.Create(ADatagramSize);
end;

{ Purpose: Release connection state. Usage: Disconnect or shutdown.
  Method: Free buffered sends and receives and their owned references. }
{作用：释放一个连接代次的可靠传输状态。
 使用位置：Connection 重连或销毁时。
 实现方法：释放拥塞、消息、接收和通道状态，再释放 IPeer 引用。
 写入时间：2026-11-19 00:10（补注）。}
destructor TStablePeer.Destroy;
begin
  Congestion.Free;
  PendingFragments.Free;
  PendingReceive.Free;
  PendingDeliveryChannels.Free;
  ReceiveArrivalOrder.Free;
  ReceiveArrivals.Free;
  RecentAckFingerprints.Free;
  RecentAckFingerprintCounts.Free;
  SentPacketByNo.Free;
  SentPackets.Free;
  SendChannels.Free;
  Outgoing.Free;
  ReceivedRanges.Free;
  Channels.Free;
  FChannelLock.Free;
  FPeer := nil;
  inherited Destroy;
end;

{作用：读取可靠传输状态对应的唯一 PeerID。
 使用位置：Stable 查找、统计和生成可靠帧时。
 实现方法：从持有的 IPeer 读取身份，不维护第二份字符串。
 写入时间：2026-11-19 00:10。}
function TStablePeer.GetId: string;
begin
  Result := FPeer.Id;
end;

{ Purpose: Look up a directional channel pair. Usage: Valid DATA or local submission.
  Method: Add channel records on demand. }
{作用：按通道号查找或创建可靠传输通道。
 使用位置：发送消息或处理有效分片时。
 实现方法：复用已有状态，按实际 SessionID 动态创建。
 写入时间：2026-11-19 00:10（补注）。}
function TStablePeer.FindChannel(AId: UInt64; ACreate: Boolean): TStableChannel;
begin
  // 保留锁：发送和接收都能创建通道，普通字典的查找与创建必须由所属 Peer 内部保护。
  FChannelLock.Enter;
  try
    if Channels.TryGetValue(AId, Result) then
      Exit;
    if ACreate then
    begin
      Result := TStableChannel.Create;
      Channels.Add(AId, Result);
    end;
  finally
    FChannelLock.Leave;
  end;
end;

end.
