unit P2P.StableReliableEngine;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections, P2P.Comm.Intf,
  P2P.Peer.Intf, P2P.StablePeer, P2P.StableFrames, P2P.Stable.Intf,
  P2P.StableDeliveryChannels.Intf;

type
  IStableEnginePeer = interface
    ['{EBB37D85-9D43-40FC-9FD2-314CB03A3070}']
    function GetState: TStablePeer;
    property State: TStablePeer read GetState;
  end;

  TStableReliableEngine = class(TInterfacedObject, ICommSender, ICommReceiver,
    IStableControl, IStableStats)
  private type
    TReceiveFrameHandler = procedure(APeer: TStablePeer; const ABytes: TBytes) of object;
    TDataArrival = record
      Tick, FirstSeenAge, RepeatInterval: Int64;
      ReceiveCount: UInt64;
      CountComplete, WasSeen: Boolean;
    end;
{$IFDEF STABLE_CREDIT_PROFILE}
    TCreditWait = record
      StartQpc, EndQpc: Int64;
      Channel, NextSend, DeliveredBefore, DeliveredAfter: UInt64;
      SourceFragments, PendingFragments: Int64;
    end;
{$ENDIF}
  private
    FPool: ICommDataPool;
{$IFDEF STABLE_CREDIT_PROFILE}
    FCreditWaits: TArray<TCreditWait>;
    FCreditWaitCount, FCreditWaitDropped: Integer;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
    FPoolDiagnostics: ICommDataPoolDiagnostics;
{$ENDIF}
    FPeer: IPeer;
    FPeers: TInterfaceList;
    FSendStateLock: TCriticalSection;
    FReceiveStateLock: TCriticalSection;
    // 来自通讯栈的共享工厂。每次收包独占借出的记录接口。
    FDeliveredChannelsPool: IDeliveredChannelsPool;
    FSendOutPin: ICommSender;
    FReceiveOutPin: ICommReceiver;
    FAcceptOnReceiveReturn: Boolean; // 启动前配置，正常返回即视为接收方接纳。
    FClock: TFunc<Int64>;
    FNextWakeValue: Int64;
    FPacingWakeStamp: Int64; // 发送轮次写入，等待查询原子读取 QPC 期限。
    FPumpActive: Integer;
    FOnSendResult: TStableSendEvent;
    FOnDelivery: TStableDeliveryEvent;
    FOnTrace: TStableTraceEvent;
    FOnPeerClosed: TStablePeerEvent;
    FOnTraceTag: TStableTraceTag;
    FOnDataSent: TStableDataSentEvent;
{$IFDEF STABLE_CREDIT_PROFILE}
    procedure RecordCreditRelease(APeer: TStablePeer; AChannel: TStableChannel;
      AChannelId, ADelivered: UInt64);
    procedure WriteCreditWaits;
{$ENDIF}
    procedure LogSchedule(APeer: TStablePeer; ANow, ADeadline: Int64;
      const AWait: string);
    procedure LogSummary(APeer: TStablePeer; ANow: Int64);
    function FindLease(const AId: string): IStableEnginePeer;
    function PeerSnapshot: TArray<IStableEnginePeer>;
    function FindChannel(APeer: TStablePeer; AId: UInt64;
      ACreate: Boolean): TStableChannel;
    function GetNextWake: Int64;
    procedure SetNextWake(AValue: Int64);
    procedure ScheduleWake(AValue: Int64);
    procedure SchedulePacingWake(AStamp: Int64);
    procedure SubmitFrame(const AData: ICommData);
    procedure QueueTrace(const APeer, ALine: string);
    procedure QueueDelivery(const AData: ICommData; AOffset: Integer);
    procedure QueueSendResult(const APeer: string; AChannel, AMessage: UInt64;
      AOutcome: TStableSendOutcome; const AData: ICommData);
    procedure QueuePeerClosed(const APeer: string);
    procedure QueueDataSent(const APeer, ATag: string; ABytes: Integer);
    property FNextWake: Int64 read GetNextWake write SetNextWake;
    function BuildFrame(APeer: TStablePeer; const AHeader; ASize: Integer;
      const AFragment: TBytes): ICommData;
    function FindMessage(APeer: TStablePeer; AChannelId, AMessageNo: UInt64): TStableMessage;
    function HasInFlightCopy(APeer: TStablePeer; const APacket: TStableSentPacket): Boolean;
    procedure SendFragment(APeer: TStablePeer; AMessage: TStableMessage;
      AIndex: Integer; ANow: Int64; AProbe: Boolean);
    procedure AcknowledgePacket(APeer: TStablePeer; APacket: TStableSentPacket;
      ANow: Int64; ALargest: UInt64;
      var ANewlyAcked, AMatched, ANewLogicalAck: Boolean);
    procedure RecordAckedHigherPacket(APeer: TStablePeer; APacketNo,
      AAckedAttemptNo, AAckThrough, ALargest, ADelivered: UInt64;
      ARangeCount: Word; const ASource: string);
    procedure PruneSentPacketHistory(APeer: TStablePeer);
    procedure CheckPersistentCongestion(APeer: TStablePeer; ANow: Int64);
    function StageNextForChannel(APeer: TStablePeer; AChannel: TStableChannel): Boolean;
    function StageNextForPeer(APeer: TStablePeer): Boolean;
    procedure QueueFragment(APeer: TStablePeer; AMessage: TStableMessage;
      AFragmentIndex: Integer);
    procedure Emit(APeer: TStablePeer; const AHeader; ASize: Integer;
      const AFragment: TBytes);
    function IsPacketReceived(APeer: TStablePeer; APacketNo: UInt64): Boolean;
    procedure TrackReceiveArrival(APeer: TStablePeer; APacketNo: UInt64;
      ANow: Int64; ACreateIfMissing, AIsDuplicate: Boolean;
      out AFirstAge, ARepeatInterval: Int64;
      out AReceiveCount: UInt64; out ACountComplete, AWasSeen: Boolean);
    procedure RecordReceivedPacket(APeer: TStablePeer; APacketNo: UInt64);
    procedure DrainReceivedFragments(APeer: TStablePeer;
      var ADeliveredChannels: IDeliveredChannels);
    procedure SendAck(APeer: TStablePeer; AChannelId, ADelivered: UInt64;
      const AReason: string = ''; ARelatedPacketNo: UInt64 = 0);
    // 当前线程须恰好持有一层接收锁且不持发送锁。调用接收 Pin 时临时解锁，返回前重新持锁。
    procedure DeliverReadyWithReceiveLock(APeer: TStablePeer; AChannelId: UInt64;
      AChannel: TStableChannel);
    procedure RecordDataArrival(APeer: TStablePeer; const AHeader: TStableDataHeader;
      out AArrival: TDataArrival);
    function FindDataChannel(APeer: TStablePeer;
      const AHeader: TStableDataHeader): TStableChannel;
    function HandleRepeatedData(APeer: TStablePeer; AChannel: TStableChannel;
      const AHeader: TStableDataHeader; const AArrival: TDataArrival): Boolean;
    function BufferDataFragment(APeer: TStablePeer; AChannel: TStableChannel;
      const AHeader: TStableDataHeader; const ABytes: TBytes): Boolean;
    procedure RecordBufferedData(APeer: TStablePeer; APacketNo: UInt64;
      AReceiveTick: Int64; APrevious, ALargestBefore: UInt64;
      AGapWasPresent, AWasOutOfOrder: Boolean; out AGapFilled: Boolean);
    procedure AckDeliveredChannel(APeer: TStablePeer; AChannelId: UInt64);
    procedure AckBufferedData(APeer: TStablePeer; AChannel: TStableChannel;
      AChannelId: UInt64; AGapFilled, AWasOutOfOrder: Boolean;
      const ADeliveredChannels: IDeliveredChannels);
    procedure HandleData(APeer: TStablePeer; const ABytes: TBytes);
    procedure HandleAck(APeer: TStablePeer; const ABytes: TBytes);
    procedure HandleProbe(APeer: TStablePeer; const ABytes: TBytes);
    procedure HandleClose(APeer: TStablePeer; const ABytes: TBytes);
    procedure HandleCloseAck(APeer: TStablePeer; const ABytes: TBytes);
    procedure Settle(APeer: TStablePeer; ANow: Int64);
    procedure SettlePendingPackets(APeer: TStablePeer; ANow: Int64);
    procedure SendDueAcks(APeer: TStablePeer; ANow: Int64);
    procedure PumpPendingPackets(APeer: TStablePeer; ANow: Int64);
    function SendProbe(APeer: TStablePeer; ANow: Int64): Boolean;
    function SendNext(APeer: TStablePeer; ANow: Int64): Boolean;
    function GetSendInPin: ICommSender;
    function GetReceiveInPin: ICommReceiver;
{$IFDEF STABLE_LOOPBACK_TRACE}
    function ReadRetainedPoolCount: Integer;
{$ENDIF}
  public
    constructor Create(const APeer: IPeer; const APool: ICommDataPool;
      const AClock: TFunc<Int64>;
      const ADeliveredChannelsPool: IDeliveredChannelsPool = nil);
    destructor Destroy; override;
    procedure PeerReady(const AId: string; ABudget, ADatagramSize: Integer); overload;
    procedure PeerReady(const APeer: IPeer; ABudget, ADatagramSize: Integer); overload;
    procedure PeerClosed(const AId: string);
    function NeedsReset(const AId: string): Boolean;
    function CanQueue(const AId: string; ACount: Integer): Boolean;
    function CanQueueChannel(const AId: string; AChannelId: UInt64;
      ACount, APending: Integer): Boolean;
    procedure Send(const AData: ICommData);
    procedure Receive(const AData: ICommData);
    function StageNextFragment(const APeerId: string; ATargetPending: Integer = 1): Boolean;
    procedure Pump;
    procedure PumpTransport;
    function Snapshot: TArray<TStableStats>;
    function WaitTime(AMaximum: Cardinal): Cardinal;
    property SendInPin: ICommSender read GetSendInPin;
    property ReceiveInPin: ICommReceiver read GetReceiveInPin;
    property SendOutPin: ICommSender write FSendOutPin;
    property ReceiveOutPin: ICommReceiver write FReceiveOutPin;
    property AcceptOnReceiveReturn: Boolean write FAcceptOnReceiveReturn;
    property OnTrace: TStableTraceEvent write FOnTrace;
    property OnPeerClosed: TStablePeerEvent write FOnPeerClosed;
    property OnTraceTag: TStableTraceTag write FOnTraceTag;
    property OnDataSent: TStableDataSentEvent write FOnDataSent;
    property OnDelivery: TStableDeliveryEvent write FOnDelivery;
    property OnSendResult: TStableSendEvent write FOnSendResult;
  end;

implementation

uses
  System.Math, System.Diagnostics, P2P.Protocol, P2P.StableReassembly,
  P2P.StableRecovery,
  P2P.StableDeliveryChannels
{$IFDEF STABLE_PTO_PATH_PROFILE}
  , P2PStablePtoTrace
{$ENDIF}
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE) OR DEFINED(STABLE_CREDIT_PROFILE)}
  , Winapi.Windows
{$IFEND}
  ;

type
  TStableEnginePeer = class(TInterfacedObject, IStableEnginePeer)
  private
    FState: TStablePeer;
  public
    constructor Create(APeer: TStablePeer);
    destructor Destroy; override;
    function GetState: TStablePeer;
  end;

  PStableEngineNoticeScope = ^TStableEngineNoticeScope;
  // 活动记录只留在当前栈帧内，不复制或跨线程传递。
  TStableEngineNoticeScope = record
  private
    FPrevious: PStableEngineNoticeScope;
    FItems: TList<TProc>;
  public
    procedure BeginScope;
    procedure Release;
    procedure Add(const AAction: TProc);
    procedure Flush;
  end;

threadvar
  ACurrentNoticeScope: PStableEngineNoticeScope;

const
  ProgressTimeout = 30000;
  ControlInterval = 500;
  StableReceiveArrivalHistoryLimit = 8192;
  PTO_MARGIN_MS = 15;

{作用：持有一个可靠代次的状态对象。
 使用位置：可靠引擎内部同步。
 实现方法：以接口引用计数延长状态对象的生命期。
 写入时间：2026-11-20 13:17。}
constructor TStableEnginePeer.Create(APeer: TStablePeer);
begin
  inherited Create;
  FState := APeer;
end;

{作用：释放最后一个使用者归还的代次状态。
 使用位置：可靠引擎内部同步。
 实现方法：接口引用归零后释放所持对象。
 写入时间：2026-11-20 13:17。}
destructor TStableEnginePeer.Destroy;
begin
  FState.Free;
  inherited Destroy;
end;

{作用：取得强引用租约所持的状态。
 使用位置：可靠引擎内部同步。
 实现方法：调用期间由接口租约防止状态对象释放。
 写入时间：2026-11-20 13:17。}
function TStableEnginePeer.GetState: TStablePeer;
begin
  Result := FState;
end;

{作用：创建本线程的锁外通知批次。
 使用位置：可靠引擎内部同步。
 实现方法：保存上一批次，支持不同引擎重入。
 写入时间：2026-11-20 13:17。}
procedure TStableEngineNoticeScope.BeginScope;
begin
  FItems := nil;
  FPrevious := ACurrentNoticeScope;
  ACurrentNoticeScope := @Self;
end;

{作用：释放未执行通知和线程批次上下文。
 使用位置：可靠引擎内部同步。
 实现方法：异常时也恢复线程上下文并释放接口强引用。
 写入时间：2026-11-20 13:17。}
procedure TStableEngineNoticeScope.Release;
begin
  if ACurrentNoticeScope = @Self then
    ACurrentNoticeScope := FPrevious;
  if Assigned(FItems) then
    FItems.Free;
end;

{作用：保存一个不可变通知快照。
 使用位置：可靠引擎内部同步。
 实现方法：创建线程在首次添加通知时分配列表。
 写入时间：2026-11-20 13:17。}
procedure TStableEngineNoticeScope.Add(const AAction: TProc);
begin
  if not Assigned(FItems) then
    FItems := TList<TProc>.Create;
  FItems.Add(AAction);
end;

{作用：在全部数据锁释放后执行通知。
 使用位置：公开处理入口返回前。
 实现方法：先恢复上一批次，有通知才遍历；异常由调用方接收。
 写入时间：2026-11-20 13:17。}
procedure TStableEngineNoticeScope.Flush;
var
  AAction: TProc;
begin
  ACurrentNoticeScope := FPrevious;
  if not Assigned(FItems) then
    Exit;
  for AAction in FItems do
    AAction();
end;

{作用：提交本轮锁外动作。
 使用位置：可靠引擎内部同步。
 实现方法：处理入口持锁时只保存动作，在数据锁外派发。
 写入时间：2026-11-20 13:17。}
procedure QueueEngineNotice(const AAction: TProc);
begin
  if ACurrentNoticeScope <> nil then
    ACurrentNoticeScope^.Add(AAction)
  else
    AAction();
end;

{作用：把 ACK 指纹格式化为固定宽度十六进制文本。
 使用位置：两端 ACK/Data 关联日志。
 实现方法：分别格式化 64 位指纹的高、低 32 位。
 写入时间：2026-11-19 22:20。}
function AckFingerprintText(AFingerprint: UInt64): string;
begin
  Result := IntToHex(Int64(AFingerprint shr 32), 8) +
    IntToHex(Int64(AFingerprint and $FFFFFFFF), 8);
end;

{作用：把重传触发原因转换为稳定日志标签。
 使用位置：输出同号重传 attempt 诊断时。
 实现方法：将内部原因枚举映射为协议诊断字段。
 写入时间：2026-11-19 22:20。}
function RetryCauseText(ACause: TStableRetryCause): string;
begin
  case ACause of
    srcPacketThreshold: Result := 'packet-threshold';
    srcTimeThreshold: Result := 'time-threshold';
    srcPto: Result := 'pto';
  else
    Result := 'unspecified';
  end;
end;

{作用：建立一条连接独有的可靠算法状态。
 使用位置：Connection 的可靠组件初始化时。
 实现方法：保存对象池和单调时钟，创建可靠 Peer 状态列表。
 写入时间：2026-11-19 00:30。}
constructor TStableReliableEngine.Create(const APeer: IPeer;
  const APool: ICommDataPool; const AClock: TFunc<Int64>;
  const ADeliveredChannelsPool: IDeliveredChannelsPool);
begin
  inherited Create;
  if APeer = nil then
    raise EArgumentNilException.Create('Reliable engine Peer is nil');
  FPeer := APeer;
  FPool := APool;
{$IFDEF STABLE_LOOPBACK_TRACE}
  Supports(FPool, ICommDataPoolDiagnostics, FPoolDiagnostics);
{$ENDIF}
  FClock := AClock;
  FPacingWakeStamp := High(Int64);
  FPeers := TInterfaceList.Create;
  FSendStateLock := TCriticalSection.Create;
  FReceiveStateLock := TCriticalSection.Create;
{$IFDEF STABLE_CREDIT_PROFILE}
  SetLength(FCreditWaits, 8192);
{$ENDIF}
  FDeliveredChannelsPool := ADeliveredChannelsPool;
  if not Assigned(FDeliveredChannelsPool) then
    FDeliveredChannelsPool := TDeliveredChannelsPool.Create;
end;

{作用：释放可靠引擎持有的消息与重组状态。
 使用位置：Connection 重置或销毁可靠组件时。
 实现方法：释放所属 Peer 状态和锁，工厂引用随引擎字段释放。
 写入时间：2026-11-19 00:30。}
destructor TStableReliableEngine.Destroy;
begin
{$IFDEF STABLE_CREDIT_PROFILE}
  WriteCreditWaits;
{$ENDIF}
  FPeers.Free;
  FReceiveStateLock.Free;
  FSendStateLock.Free;
  FPeer := nil;
  inherited Destroy;
end;

{$IFDEF STABLE_CREDIT_PROFILE}
{作用：记录本地业务在等待交付额度时遇到的慢区间。
 使用位置：有效交付 ACK 推进水位前。
 实现方法：已有发送域锁保护通道时间与固定长度的采样数组。
 写入时间：2026-12-07 17:00。}
procedure TStableReliableEngine.RecordCreditRelease(APeer: TStablePeer;
  AChannel: TStableChannel; AChannelId, ADelivered: UInt64);
var
  AStart, AEnd: Int64;
begin
  AStart := AChannel.CreditBlockedAt;
  if AStart = 0 then
    Exit;
  AChannel.CreditBlockedAt := 0;
  AEnd := TStopwatch.GetTimeStamp;
  if AEnd - AStart < TStopwatch.Frequency div 1000 then
    Exit;
  if FCreditWaitCount = Length(FCreditWaits) then
  begin
    Inc(FCreditWaitDropped);
    Exit;
  end;
  with FCreditWaits[FCreditWaitCount] do
  begin
    StartQpc := AStart;
    EndQpc := AEnd;
    Channel := AChannelId;
    NextSend := AChannel.NextSend;
    DeliveredBefore := AChannel.RemoteDelivered;
    DeliveredAfter := ADelivered;
    SourceFragments := APeer.SourceFragmentCount;
    PendingFragments := APeer.PendingFragmentCount;
  end;
  Inc(FCreditWaitCount);
end;

{作用：保存通道额度等待诊断。
 使用位置：可靠引擎销毁时，诊断构建专用。
 实现方法：按进程与时间戳生成文件名，再写出已收集的结构化记录。
 写入时间：2026-12-07 17:00。}
procedure TStableReliableEngine.WriteCreditWaits;
var
  AWriter: TStreamWriter;
  AIndex: Integer;
begin
  if FCreditWaitCount = 0 then
    Exit;
  AWriter := TStreamWriter.Create(Format('credit-waits-%d-%d.log',
    [GetCurrentProcessId, TStopwatch.GetTimeStamp]), False, TEncoding.UTF8);
  try
    AWriter.WriteLine(Format('frequency=%d count=%d dropped=%d',
      [TStopwatch.Frequency, FCreditWaitCount, FCreditWaitDropped]));
    for AIndex := 0 to FCreditWaitCount - 1 do
      with FCreditWaits[AIndex] do
        AWriter.WriteLine(Format(
          'credit_start_qpc=%d credit_end_qpc=%d channel=%d next_send=%d delivered_before=%d delivered_after=%d source=%d pending=%d',
          [StartQpc, EndQpc, Channel, NextSend, DeliveredBefore, DeliveredAfter,
           SourceFragments, PendingFragments]));
  finally
    AWriter.Free;
  end;
end;
{$ENDIF}

{作用：取得可靠引擎的发送输入 Pin。
 使用位置：Connection 适配器接线时。
 实现方法：返回本对象的发送接口。
 写入时间：2026-11-19 00:30。}
function TStableReliableEngine.GetSendInPin: ICommSender;
begin
  Result := Self;
end;

{作用：取得可靠引擎的接收输入 Pin。
 使用位置：Connection 适配器接线时。
 实现方法：返回本对象的接收接口。
 写入时间：2026-11-19 00:30。}
function TStableReliableEngine.GetReceiveInPin: ICommReceiver;
begin
  Result := Self;
end;
{ Purpose: Resolve a peer epoch. Usage: Dispatch a packet or queue a message.
  Method: Match the connection's peer ID after capability negotiation. }
{作用：按唯一 PeerID 查找可靠传输状态。
 使用位置：Connection 内部可靠组件或保留的旧诊断入口处理数据时。
 实现方法：在列表锁内按身份取得代次接口强引用，锁外处理时对象仍然有效。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.FindLease(const AId: string): IStableEnginePeer;
var
  AItem: IInterface;
  ALease: IStableEnginePeer;
begin
  Result := nil;
  // 保留锁：代次可能并发摘除；遍历或复制完整成员快照时维持索引与接口租约一致，协议处理在锁外。
  FPeers.Lock;
  try
    for AItem in FPeers do
    begin
      ALease := AItem as IStableEnginePeer;
      if ALease.State.Id = AId then
        Exit(ALease);
    end;
  finally
    FPeers.Unlock;
  end;
end;

{ Purpose: Start Stable for a peer. Usage: Connection capability is established.
  Method: Validate the lower-layer budget and keep the first state for the epoch. }
{作用：兼容按 PeerID 建立可靠传输代次的旧接口。
 使用位置：保留的独立 Stable 诊断入口。
 实现方法：核对父组件注入的 IPeer 身份后调用接口版入口。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.PeerReady(const AId: string; ABudget, ADatagramSize: Integer);
begin
  if AId <> FPeer.Id then
    raise EArgumentException.Create('Reliable engine Peer identity mismatch');
  PeerReady(FPeer, ABudget, ADatagramSize);
end;

{作用：用全局唯一 IPeer 建立一个可靠传输代次。
 使用位置：Connection 创建其独立可靠组件时。
 实现方法：校验接口属于 PeerList，再建立只引用该接口的状态对象。
 写入时间：2026-11-19 00:10。}
procedure TStableReliableEngine.PeerReady(const APeer: IPeer;
  ABudget, ADatagramSize: Integer);
var
  AState: TStablePeer;
  ALease: IStableEnginePeer;
  ACreatedAt: Int64;
begin
  if (APeer = nil) or (APeer <> FPeer) then
    raise EArgumentException.Create('Reliable engine Peer identity mismatch');
  if (ABudget <= SizeOf(TStableDataHeader)) or (ABudget > ADatagramSize) or
    (ADatagramSize > 65507) then
    raise EArgumentOutOfRangeException.Create('Invalid Stable datagram budget');
  if Assigned(FindLease(APeer.Id)) then
    Exit;
  ACreatedAt := FClock();
  // 先在列表锁外准备代次，锁内仅复查身份并发布接口。
  AState := TStablePeer.Create(APeer, ABudget, ADatagramSize);
  ALease := TStableEnginePeer.Create(AState);
  AState.RateAt := ACreatedAt;
  AState.LogAt := ACreatedAt;
  AState.LogPumpAt := ACreatedAt;
  // 保留锁：代次查重和发布需原子完成，避免创建相同身份的重复代次。
  FPeers.Lock;
  try
    if not Assigned(FindLease(APeer.Id)) then
      FPeers.Add(ALease);
  finally
    FPeers.Unlock;
  end;
end;

{ Purpose: End a Stable epoch. Usage: Connection loss or rotation.
  Method: Release outbound and reassembly state before the next epoch. }
{作用：结束当前可靠传输代次。
 使用位置：连接层报告离线时。
 实现方法：报告未确认消息并移除 Peer 状态。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.PeerClosed(const AId: string);
var
  ALease: IStableEnginePeer;
  APeer: TStablePeer;
  AMessage: TStableMessage;
  ANotices: TStableEngineNoticeScope;
begin
  // 保留锁：查找与摘除当前代次作为整体，保留局部接口租约供锁外结算和通知。
  FPeers.Lock;
  try
    ALease := FindLease(AId);
    if ALease = nil then
      Exit;
    FPeers.Remove(ALease);
  finally
    FPeers.Unlock;
  end;
  APeer := ALease.State;
  ANotices.BeginScope;
  try
    // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
    FSendStateLock.Enter;
    try
      // 保留锁：DATA 重组、延迟 ACK 和统计并发访问接收水位/通道/重组状态；维护关联状态一致，业务回调在锁外。
      FReceiveStateLock.Enter;
      try
        APeer.ResetPending := True;
        if Assigned(FOnSendResult) then
          for AMessage in APeer.Outgoing do
            QueueSendResult(AId, AMessage.ChannelId, AMessage.Number, ssoUnconfirmed, AMessage.Data);
        if Assigned(FOnPeerClosed) then
          QueuePeerClosed(AId);
      finally
        FReceiveStateLock.Leave;
      end;
    finally
      FSendStateLock.Leave;
    end;
  finally
    try
      ANotices.Flush;
    finally
      ANotices.Release;
    end;
  end;
end;

{ Purpose: Request a new connection generation. Usage: Connection pump.
  Method: Expose an expired reliable stream without mutating the active Stable loop. }
{作用：判断可靠传输状态是否请求重置。
 使用位置：连接层维护时。
 实现方法：查询 Peer 的待重置标记。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.NeedsReset(const AId: string): Boolean;
var
  APeer: TStablePeer;
  ALease: IStableEnginePeer;
begin
  ALease := FindLease(AId);
  if ALease = nil then
    Exit(False);
  APeer := ALease.State;
  Result := (APeer <> nil) and APeer.ResetPending;
end;

{ Purpose: Check connection-level send admission. Usage: Before session queueing.
  Method: Bound complete message length and reserved payload bytes. }
{作用：检查可靠块发送额度。
 使用位置：会话层提交前。
 实现方法：检查单消息长度和已排队字节。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.CanQueue(const AId: string; ACount: Integer): Boolean;
var
  APeer: TStablePeer;
  ALease: IStableEnginePeer;
begin
  // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
  if not FSendStateLock.TryEnter then
    Exit(False);
  try
    ALease := FindLease(AId);
    if ALease = nil then
      Exit(False);
    APeer := ALease.State;
    Result := (APeer <> nil) and not APeer.ResetPending and (ACount > 0) and (ACount <= StableMaxMessage);
  finally
    FSendStateLock.Leave;
  end;
end;

{ Purpose: Check per-channel send credit. Usage: Session admission.
  Method: Include messages still queued for the session OPEN handshake. }
{作用：检查可靠通道发送额度。
 使用位置：会话层提交前。
 实现方法：结合通道窗口和待发数量判断。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.CanQueueChannel(const AId: string; AChannelId: UInt64;
  ACount, APending: Integer): Boolean;
var
  APeer: TStablePeer;
  AChannel: TStableChannel;
  ALease: IStableEnginePeer;
begin
  // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
  if not FSendStateLock.TryEnter then
    Exit(False);
  try
    ALease := FindLease(AId);
    if ALease = nil then
      Exit(False);
    APeer := ALease.State;
    if APeer.ResetPending or (ACount <= 0) or (ACount > StableMaxMessage) or
      (APending < 0) or (APending >= StableChannelWindow) then
      Exit(False);
    AChannel := FindChannel(APeer, AChannelId, False);
    if AChannel = nil then
      Exit(True);
    Result := not AChannel.SendClosed and (AChannel.NextSend <= StableMaxNumber) and
      (AChannel.NextSend - AChannel.RemoteDelivered + UInt64(APending) <= StableChannelWindow);
{$IFDEF STABLE_CREDIT_PROFILE}
    if not Result and (APending = 0) and not AChannel.SendClosed and
      (AChannel.NextSend <= StableMaxNumber) and (AChannel.CreditBlockedAt = 0) then
      AChannel.CreditBlockedAt := TStopwatch.GetTimeStamp;
{$ENDIF}
  finally
    FSendStateLock.Leave;
  end;
end;

{作用：按可靠通道和消息编号查找待发业务块。
 使用位置：第二阶段从待发分片队列读取队列项时。
 实现方法：在 Peer 拥有的消息列表中匹配稳定消息身份。
 写入时间：2026-11-19 12:00。}
function TStableReliableEngine.FindMessage(APeer: TStablePeer;
  AChannelId, AMessageNo: UInt64): TStableMessage;
var
  AMessage: TStableMessage;
begin
  Result := nil;
  for AMessage in APeer.Outgoing do
    if (AMessage.ChannelId = AChannelId) and (AMessage.Number = AMessageNo) then
      Exit(AMessage);
end;

{作用：按单调传输包号查询发包历史。
 使用位置：ACK 结算和包级丢失检测。
 实现方法：通过 Peer 的包号字典常数时间定位一条传输尝试。
 写入时间：2026-11-19 13:45。}
{作用：判断同一逻辑分片是否仍有其他在途传输副本。
 使用位置：一个传输包丢失或确认后更新分片可重传状态时。
 实现方法：在有界包级历史中查找同消息、同分片的在途副本。
 写入时间：2026-11-19 13:45。}
function TStableReliableEngine.HasInFlightCopy(APeer: TStablePeer;
  const APacket: TStableSentPacket): Boolean;
var
  ASentPacket: TStableSentPacket;
begin
  for ASentPacket in APeer.SentPackets do
    if (ASentPacket <> APacket) and ASentPacket.InFlight and
      (ASentPacket.ChannelId = APacket.ChannelId) and
      (ASentPacket.MessageNo = APacket.MessageNo) and
      (ASentPacket.FragmentIndex = APacket.FragmentIndex) then
      Exit(True);
  Result := False;
end;

{作用：结算一条被 ACK 的传输尝试并确认其逻辑分片。
 使用位置：处理累计 ACK 或 Stable 单个选择确认范围时。
 实现方法：只为仍在途的数据包释放拥塞额度；迟到 ACK 仍可阻止冗余重传。
 写入时间：2026-11-19 13:45。}
procedure TStableReliableEngine.AcknowledgePacket(APeer: TStablePeer;
  APacket: TStableSentPacket; ANow: Int64; ALargest: UInt64;
  var ANewlyAcked, AMatched, ANewLogicalAck: Boolean);
var
  AMessage: TStableMessage;
  AFragment: TStableFragment;
  ASentPacket: TStableSentPacket;
  AWasRetransmitted: Boolean;
  ASamplePacket: TStableSentPacket;
  AAttemptCount: Integer;
begin
  ANewLogicalAck := False;
  if (APacket = nil) or APacket.Acked then
    Exit;
  APeer.LargestAck := Max(APeer.LargestAck, APacket.PacketNo);
  AMessage := FindMessage(APeer, APacket.ChannelId, APacket.MessageNo);
  if (AMessage = nil) or
    (APacket.FragmentIndex < 0) or
    (APacket.FragmentIndex >= Length(AMessage.Fragments)) then
  begin
    APacket.Acked := True;
    AMatched := True;
    Exit;
  end;
  AFragment := AMessage.Fragments[APacket.FragmentIndex];
  AMatched := True;
  if AFragment.Acked then
  begin
    APacket.Acked := True;
    Exit;
  end;
  AWasRetransmitted := AFragment.Retries > 0;
  ASamplePacket := nil;
  AAttemptCount := 0;
  for ASentPacket in APeer.SentPackets do
    if (ASentPacket.PacketNo = APacket.PacketNo) and
      (ASentPacket.ChannelId = APacket.ChannelId) and
      (ASentPacket.MessageNo = APacket.MessageNo) and
      (ASentPacket.FragmentIndex = APacket.FragmentIndex) then
    begin
      Inc(AAttemptCount);
      if ASentPacket.Lost and not AWasRetransmitted then
        Inc(APeer.SpuriousLosses);
      if ASentPacket.InFlight then
      begin
        if ASamplePacket = nil then
        begin
          ASamplePacket := ASentPacket;
          APeer.Congestion.Acknowledged(ASentPacket.WireBytes, ASentPacket.SentAt)
        end
        else
          APeer.Congestion.Expired(ASentPacket.WireBytes);
        ASentPacket.InFlight := False;
      end;
      ASentPacket.Acked := True;
    end;
  if not AWasRetransmitted and (ASamplePacket <> nil) and
    (ASamplePacket.PacketNo = ALargest) then
    APeer.Recovery.Acknowledge(ANow - ASamplePacket.SentAt);
  AFragment.Acked := True;
  AFragment.Queued := False;
  AFragment.InFlight := False;
  AMessage.Fragments[APacket.FragmentIndex] := AFragment;
  Dec(AMessage.Unacked);
  AMessage.LastProgress := ANow;
  ANewlyAcked := True;
  ANewLogicalAck := True;
  Inc(APeer.Stats.Acknowledged);
  if AWasRetransmitted and Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'ack-after-retry packet=%d channel=%d message=%d fragment=%d attempts=%d retries=%d ack_rx_id=%d ack_fp=%s rtt_sample=%d flight=%d',
      [APacket.PacketNo, APacket.ChannelId, APacket.MessageNo,
       APacket.FragmentIndex, AAttemptCount, AFragment.Retries,
       APeer.AckReceiveNo, AckFingerprintText(APeer.LastAckFingerprint),
       0,
       APeer.Congestion.InFlight]));
end;

{作用：把新确认且确实在候选 attempt 后发送的逻辑包号计入快速丢失证据。
 使用位置：处理 ACK 范围并首次确认逻辑分片时。
 实现方法：只为仍在途且更低的 attempt 累计发送顺序更晚的不同逻辑包号，上限为阈值 3。
 写入时间：2026-11-20 00:18。}
procedure TStableReliableEngine.RecordAckedHigherPacket(APeer: TStablePeer;
  APacketNo, AAckedAttemptNo, AAckThrough, ALargest,
  ADelivered: UInt64; ARangeCount: Word; const ASource: string);
var
  ASentPacket: TStableSentPacket;
begin
  for ASentPacket in APeer.SentPackets do
    if ASentPacket.InFlight and (ASentPacket.PacketNo < APacketNo) and
      (AAckedAttemptNo > ASentPacket.AttemptNo) and
      (ASentPacket.AckedHigherPackets < 3) then
    begin
      if (APacketNo = ASentPacket.AckedHigherPacketNo1) or
        (APacketNo = ASentPacket.AckedHigherPacketNo2) then
        Continue;
      case ASentPacket.AckedHigherPackets of
        0:
          begin
            ASentPacket.AckedHigherPacketNo1 := APacketNo;
            ASentPacket.AckedHigherAttemptNo1 := AAckedAttemptNo;
          end;
        1:
          begin
            ASentPacket.AckedHigherPacketNo2 := APacketNo;
            ASentPacket.AckedHigherAttemptNo2 := AAckedAttemptNo;
          end;
        2:
          begin
            ASentPacket.AckedHigherPacketNo3 := APacketNo;
            ASentPacket.AckedHigherAttemptNo3 := AAckedAttemptNo;
          end;
      end;
      Inc(ASentPacket.AckedHigherPackets);
      if ASentPacket.AckedHigherPackets = 3 then
        if Assigned(FOnTrace) then
          QueueTrace(APeer.Id, Format(
            'loss-ack-evidence packet=%d attempt=%d retry_no=%d higher_pn_1=%d higher_attempt_1=%d higher_pn_2=%d higher_attempt_2=%d higher_pn_3=%d higher_attempt_3=%d ack_rx_id=%d ack_progress_id=%d ack_fp=%s ack_through=%d ack_largest=%d ack_range_count=%d ack_delivered=%d ack_source=%s',
            [ASentPacket.PacketNo, ASentPacket.AttemptNo,
             ASentPacket.Retries, ASentPacket.AckedHigherPacketNo1,
             ASentPacket.AckedHigherAttemptNo1,
             ASentPacket.AckedHigherPacketNo2,
             ASentPacket.AckedHigherAttemptNo2,
             ASentPacket.AckedHigherPacketNo3,
             ASentPacket.AckedHigherAttemptNo3,
             APeer.AckReceiveNo, APeer.AckProgressNo + 1,
             AckFingerprintText(APeer.LastAckFingerprint), AAckThrough,
             ALargest, ARangeCount, ADelivered, ASource]));
    end;
end;

{作用：立即清理已确认的传输包历史并淘汰过旧丢包记录。
 使用位置：每次处理 ACK 后。
 实现方法：ACK 范围结算后删除所有终态 ACK 记录，保留在途和持续拥塞检测所需的丢失记录。
 写入时间：2026-11-19 16:45。}
procedure TStableReliableEngine.PruneSentPacketHistory(APeer: TStablePeer);
var
  AIndex: Integer;
  ASentPacket: TStableSentPacket;
begin
  for AIndex := APeer.SentPackets.Count - 1 downto 0 do
  begin
    ASentPacket := APeer.SentPackets[AIndex];
    if ASentPacket.Acked then
    begin
      if APeer.SentPacketByNo.ContainsKey(ASentPacket.PacketNo) and
        (APeer.SentPacketByNo[ASentPacket.PacketNo] = ASentPacket) then
        APeer.SentPacketByNo.Remove(ASentPacket.PacketNo);
      APeer.SentPackets.Delete(AIndex);
      Inc(APeer.AckedHistoryPruned);
    end
    else if not ASentPacket.InFlight and
      (APeer.LargestAck > StablePacketSpan) and
      (ASentPacket.PacketNo < APeer.LargestAck - StablePacketSpan) then
    begin
      if APeer.SentPacketByNo.ContainsKey(ASentPacket.PacketNo) and
        (APeer.SentPacketByNo[ASentPacket.PacketNo] = ASentPacket) then
        APeer.SentPacketByNo.Remove(ASentPacket.PacketNo);
      APeer.SentPackets.Delete(AIndex);
    end;
  end;
end;

{作用：检测一段连续发送 attempt 均丢失且跨度达到三倍 PTO 的持续拥塞。
 使用位置：判丢之后。
 实现方法：检查包号连续的丢失记录，中间 ACK 或未决包都会打断区间。
 写入时间：2026-11-19 13:45。}
procedure TStableReliableEngine.CheckPersistentCongestion(
  APeer: TStablePeer; ANow: Int64);
var
  AIndex, APreviousIndex: Integer;
  ANewest, APrevious: TStableSentPacket;
  APreviousNo: UInt64;
  APto, AThreshold: Int64;
begin
  APto := APeer.Recovery.ProbeDelay div
    (Int64(1) shl APeer.Recovery.ProbeCount);
  AThreshold := 3 * APto;
  for AIndex := APeer.SentPackets.Count - 1 downto 0 do
  begin
    ANewest := APeer.SentPackets[AIndex];
    if not ANewest.Lost or
      (ANewest.AttemptNo <= APeer.LastPersistentCongestionAttempt) then
      Continue;
    APreviousNo := ANewest.AttemptNo;
    for APreviousIndex := AIndex - 1 downto 0 do
    begin
      APrevious := APeer.SentPackets[APreviousIndex];
      if (APrevious.AttemptNo + 1 <> APreviousNo) or not APrevious.Lost then
        Break;
      APreviousNo := APrevious.AttemptNo;
      if ANewest.SentAt - APrevious.SentAt >= AThreshold then
      begin
        APeer.Congestion.OnPersistentCongestion(ANow);
        APeer.LastPersistentCongestionAttempt := ANewest.AttemptNo;
        Inc(APeer.PersistentCongestionEvents);
        if Assigned(FOnTrace) then
          QueueTrace(APeer.Id, Format(
            'persistent-congestion first_attempt=%d last_attempt=%d duration_ms=%d threshold_ms=%d cwnd=%d',
            [APrevious.AttemptNo, ANewest.AttemptNo,
             ANewest.SentAt - APrevious.SentAt, AThreshold,
             APeer.Congestion.Window]));
        Exit;
      end;
    end;
  end;
end;

{作用：把一个分片描述排入该 Peer 的第二阶段待发缓冲区。
 使用位置：公平提取新分片或判丢后安排重传时。
 实现方法：记录消息编号和分片索引；只在首次排队时扣减来源分片计数。
 写入时间：2026-11-19 12:00。}
procedure TStableReliableEngine.QueueFragment(APeer: TStablePeer;
  AMessage: TStableMessage; AFragmentIndex: Integer);
var
  AFragment: TStableFragment;
  APending: TStablePendingFragment;
begin
  AFragment := AMessage.Fragments[AFragmentIndex];
  if AFragment.Queued or AFragment.Acked or AFragment.InFlight then
    Exit;
  AFragment.Queued := True;
  AMessage.Fragments[AFragmentIndex] := AFragment;
  APending.ChannelId := AMessage.ChannelId;
  APending.MessageNo := AMessage.Number;
  APending.FragmentIndex := AFragmentIndex;
  APending.FragmentBytes := AFragment.Count;
{$IF DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
  APending.QueuedQpc := 0;
  if Assigned(FOnTrace) then
    APending.QueuedQpc := TStopwatch.GetTimeStamp;
{$IFEND}
  APeer.PendingFragments.Enqueue(APending);
  Inc(APeer.PendingFragmentCount);
  Inc(APeer.PendingFragmentBytes, AFragment.Count);
  if AFragment.PacketNo = 0 then
  begin
    Dec(APeer.SourceFragmentCount);
    Dec(APeer.SourceFragmentBytes, AFragment.Count);
  end;
end;

{作用：从一个 Session 轮转选取一个新分片。
 使用位置：Peer 选中该业务后。
 实现方法：同一消息最多连续取得 64 个分片机会，再轮到同一 Session 的下一条消息。
 写入时间：2026-11-22 23:52。}
function TStableReliableEngine.StageNextForChannel(APeer: TStablePeer;
  AChannel: TStableChannel): Boolean;
const
  MESSAGE_FRAGMENT_QUANTUM = 64;
var
  AScan, AMessageIndex, AFragmentIndex: Integer;
  AMessage: TStableMessage;
  AFragment: TStableFragment;
begin
  Result := False;
  for AScan := 0 to AChannel.SendMessages.Count - 1 do
  begin
    AMessageIndex := AChannel.MessageCursor mod AChannel.SendMessages.Count;
    AChannel.MessageCursor := (AMessageIndex + 1) mod AChannel.SendMessages.Count;
    AMessage := AChannel.SendMessages[AMessageIndex];
    while AMessage.Cursor < Length(AMessage.Fragments) do
    begin
      AFragmentIndex := AMessage.Cursor;
      Inc(AMessage.Cursor);
      AFragment := AMessage.Fragments[AFragmentIndex];
      if (AFragment.PacketNo = 0) and not AFragment.Queued and
        not AFragment.Acked and not AFragment.InFlight then
      begin
        if (AMessage.Cursor < Length(AMessage.Fragments)) and
          (AMessage.Cursor mod MESSAGE_FRAGMENT_QUANTUM <> 0) then
          AChannel.MessageCursor := AMessageIndex;
        QueueFragment(APeer, AMessage, AFragmentIndex);
        Exit(True);
      end;
    end;
  end;
end;

{作用：按 Peer 内 Session 轮转挑选下一个发送业务。
 使用位置：Stable 为一个 Connection 提取首次发送分片时。
 实现方法：每次只从一个能供料的 Session 取一个分片；空队列跳过。
 写入时间：2026-11-19 12:00。}
function TStableReliableEngine.StageNextForPeer(APeer: TStablePeer): Boolean;
var
  AScan, AChannelIndex: Integer;
begin
  Result := False;
  if not Assigned(APeer) then
    Exit;
  for AScan := 0 to APeer.SendChannels.Count - 1 do
  begin
    AChannelIndex := APeer.SendChannelCursor mod APeer.SendChannels.Count;
    APeer.SendChannelCursor := (AChannelIndex + 1) mod APeer.SendChannels.Count;
    if StageNextForChannel(APeer, APeer.SendChannels[AChannelIndex]) then
      Exit(True);
  end;
end;

{作用：向 Stable 级公平调度器提供该 Peer 的待发分片。
 使用位置：Stable 发送调度线程按 Peer 轮转时。
 实现方法：查找 Peer，一次持锁按会话及消息轮转补到待发目标；单片调用维持原行为。
 写入时间：2026-11-19 12:00。}
function TStableReliableEngine.StageNextFragment(const APeerId: string;
  ATargetPending: Integer): Boolean;
var
  ALease: IStableEnginePeer;
begin
  ALease := FindLease(APeerId);
  if ALease = nil then
    Exit(False);
  // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
  if not FSendStateLock.TryEnter then
  begin
{$IFDEF STABLE_LOOPBACK_TRACE}
    if Assigned(FOnTrace) then
      QueueTrace(APeerId, Format('lock-skip operation=StageNextFragment domain=send qpc=%d',
        [TStopwatch.GetTimeStamp]));
{$ENDIF}
    Exit(False);
  end;
  try
    Result := False;
    if ALease.State.ResetPending then
      Exit;
    if ATargetPending <= 1 then
      Exit(StageNextForPeer(ALease.State));
    while ALease.State.PendingFragmentCount < ATargetPending do
    begin
      if not StageNextForPeer(ALease.State) then
        Break;
      Result := True;
    end;
  finally
    FSendStateLock.Leave;
  end;
end;

{ Purpose: Submit data from the inner pin. Usage: A framed session message.
  Method: Forward ordinary data directly or retain a bounded reliable message. }
{作用：处理本连接的完整可靠业务块。
 使用位置：会话层发送 Pin 调用时。
 实现方法：按通道建立消息和分片状态，由后续 Pump 调度。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.Send(const AData: ICommData);
var
  APeer: TStablePeer;
  AChannel: TStableChannel;
  AMessage: TStableMessage;
  AChannelId: UInt64;
  ACount, AHeaderSize, ACapacity, AIndex: Integer;
  ABytes: TBytes;
  ALease: IStableEnginePeer;
  ATraceTag: string;
  ANotices: TStableEngineNoticeScope;
begin
  if not AData.RequiresStable then
  begin
    FSendOutPin.Send(AData);
    Exit;
  end;
  ALease := FindLease(AData.Context.PeerId);
  if ALease = nil then
    raise EInvalidOpException.Create('Stable send not admitted');
  APeer := ALease.State;
  AData.BorrowDatagram(ABytes, ACount);
  if not ReadVarInt(ABytes, AChannelId, AHeaderSize) or (AHeaderSize >= ACount) then
    raise EArgumentException.Create('Stable message has no session payload');
  ATraceTag := '';
  if Assigned(FOnTraceTag) then
    ATraceTag := FOnTraceTag(AData, ABytes, AHeaderSize, ACount - AHeaderSize);
  ANotices.BeginScope;
  try
    // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
    FSendStateLock.Enter;
    try
      if APeer.ResetPending or (ACount <= 0) or (ACount > StableMaxMessage) then
        raise EInvalidOpException.Create('Stable send not admitted');
      AChannel := FindChannel(APeer, AChannelId, True);
      if (AChannel = nil) or AChannel.SendClosed or (AChannel.NextSend > StableMaxNumber) or
        (AChannel.NextSend - AChannel.RemoteDelivered > StableChannelWindow) then
        raise EInvalidOpException.Create('Stable send channel has no credit');
      ACapacity := APeer.Budget - SizeOf(TStableDataHeader);
      AMessage := TStableMessage.Create;
      try
        AMessage.Data := AData;
        AMessage.Bytes := ABytes;
        AMessage.Count := ACount;
        AMessage.TraceTag := ATraceTag;
        AMessage.ChannelId := AChannelId;
        AMessage.Number := AChannel.NextSend;
        AMessage.LastProgress := FClock();
        SetLength(AMessage.Fragments, (ACount + ACapacity - 1) div ACapacity);
        for AIndex := 0 to High(AMessage.Fragments) do
        begin
          AMessage.Fragments[AIndex].Offset := AIndex * ACapacity;
          AMessage.Fragments[AIndex].Count := Min(ACapacity, ACount - AIndex * ACapacity);
        end;
        AMessage.Unacked := Length(AMessage.Fragments);
        FNextWake := FClock();
        if AChannel.SendMessages.Count = 0 then
          APeer.SendChannels.Add(AChannel);
        AChannel.SendMessages.Add(AMessage);
        APeer.Outgoing.Add(AMessage);
      except
        AChannel.SendMessages.Remove(AMessage);
        if AChannel.SendMessages.Count = 0 then
          APeer.SendChannels.Remove(AChannel);
        AMessage.Free;
        raise;
      end;
      Inc(APeer.SourceFragmentCount, Length(AMessage.Fragments));
      Inc(APeer.SourceFragmentBytes, ACount);
      Inc(AChannel.NextSend);
      Inc(APeer.QueuedBytes, ACount);
    finally
      FSendStateLock.Leave;
    end;
  finally
    try
      ANotices.Flush;
    finally
      ANotices.Release;
    end;
  end;
end;

{ Purpose: Send a Stable frame. Usage: Data, acknowledgments and channel control.
  Method: Allocate a separate pooled envelope and attach the frame header. }
{作用：构造 Stable 帧数据对象。
 使用位置：发送控制帧或分片时。
 实现方法：从对象池取得数据并附加帧头。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.BuildFrame(APeer: TStablePeer; const AHeader; ASize: Integer;
  const AFragment: TBytes): ICommData;
var
  AData: ICommData;
  AContext: TCommContext;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, AAcquired, AEnd: Int64;
  ATraceAck: Boolean;
  APoolCount: Integer;
  APoolTiming: TCommDataAcquireTiming;
{$ENDIF}
begin
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart := 0;
  AAcquired := 0;
  APoolCount := -1;
  ATraceAck := Assigned(FOnTrace) and (ASize > 0) and
    (PByte(@AHeader)^ = StableAckFrame);
  if ATraceAck then
  begin
    APoolCount := ReadRetainedPoolCount;
    AStart := TStopwatch.GetTimeStamp;
  end;
{$ENDIF}
  AData := FPool.Acquire;
{$IFDEF STABLE_LOOPBACK_TRACE}
  if ATraceAck then
    AAcquired := TStopwatch.GetTimeStamp;
{$ENDIF}
  AContext := Default(TCommContext);
  AContext.PeerId := APeer.Id;
  AData.Context := AContext;
  AData.RequiresStable := True;
  AData.SharePayload(AFragment);
  AData.PushHeader(AHeader, ASize);
  Result := AData;
{$IFDEF STABLE_LOOPBACK_TRACE}
  if ATraceAck then
  begin
    AEnd := TStopwatch.GetTimeStamp;
    if AEnd - AStart >= TStopwatch.Frequency div 500 then
    begin
      APoolTiming := Default(TCommDataAcquireTiming);
      if Assigned(FPoolDiagnostics) then
        APoolTiming := FPoolDiagnostics.LastAcquireTiming;
      QueueTrace(APeer.Id, Format(
        'ack-slow-build start_qpc=%d acquired_qpc=%d end_qpc=%d pool_count_start=%d pool_count_end=%d pool_start_qpc=%d pool_local_qpc=%d pool_scan_qpc=%d pool_work_qpc=%d scanned=%d reused=%d',
        [AStart, AAcquired, AEnd, APoolCount, ReadRetainedPoolCount,
         APoolTiming.StartQpc, APoolTiming.LocalQpc, APoolTiming.ScanQpc,
         APoolTiming.WorkQpc, APoolTiming.Scanned, Ord(APoolTiming.Reused)]));
    end;
  end;
{$ENDIF}
end;

{ Purpose: Submit one control frame. Usage: ACK, probe or close.
  Method: Build a short-lived object and send it through the connection pin. }
{作用：向本 Connection 发送控制帧。
 使用位置：发送 ACK 探测或关闭时。
 实现方法：构造数据对象后调用外侧发送 Pin。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.Emit(APeer: TStablePeer; const AHeader; ASize: Integer;
  const AFragment: TBytes);
begin
  SubmitFrame(BuildFrame(APeer, AHeader, ASize, AFragment));
end;

{作用：发送一次逻辑分片 attempt 并登记本机发送历史。
 使用位置：新数据发送、判丢重传或 PTO 探测时。
 实现方法：首次发送分配固定 PacketNo，后续 attempt 复用该号。
 写入时间：2026-11-19 21:21。}
procedure TStableReliableEngine.SendFragment(APeer: TStablePeer;
  AMessage: TStableMessage; AIndex: Integer; ANow: Int64; AProbe: Boolean);
var
  AHeader: TStableDataHeader;
  AFragment: TStableFragment;
  ASentPacket: TStableSentPacket;
  AData: ICommData;
  AWireBytes: Integer;
  AWasRetransmitted: Boolean;
  ARetryCause: TStableRetryCause;
begin
  AFragment := AMessage.Fragments[AIndex];
  if AFragment.Acked then
    Exit;
  AWasRetransmitted := AFragment.PacketNo <> 0;
  if AProbe then
  begin
    AFragment.RetryCause := srcPto;
    AFragment.RetryAckRxId := APeer.AckReceiveNo;
    AFragment.RetryAckProgressNo := APeer.AckProgressNo;
    AFragment.RetryLargestAck := APeer.LargestAck;
    AFragment.RetryAckFingerprint := APeer.LastAckFingerprint;
  end;
  ARetryCause := AFragment.RetryCause;
  if not AWasRetransmitted then
  begin
    if APeer.LastPacket >= StableMaxNumber then
    begin
      APeer.ResetPending := True;
      FNextWake := ANow;
      Exit;
    end;
    Inc(APeer.LastPacket);
    AFragment.PacketNo := APeer.LastPacket;
  end;
  AWireBytes := AFragment.Count + SizeOf(AHeader) + APeer.HeaderOverhead;
  AHeader.Kind := StableDataFrame;
  AHeader.PacketNo := AFragment.PacketNo;
  AHeader.ChannelId := AMessage.ChannelId;
  AHeader.MessageNo := AMessage.Number;
  AHeader.TotalLength := AMessage.Count;
  AData := BuildFrame(APeer, AHeader, SizeOf(AHeader),
    Copy(AMessage.Bytes, AFragment.Offset, AFragment.Count));
  if AWasRetransmitted then
  begin
    Inc(AFragment.Retries);
    Inc(APeer.Stats.Retransmitted);
  end;
  AFragment.InFlight := True;
  AMessage.Fragments[AIndex] := AFragment;
  ASentPacket := TStableSentPacket.Create;
  ASentPacket.PacketNo := AHeader.PacketNo;
  Inc(APeer.LastAttempt);
  ASentPacket.AttemptNo := APeer.LastAttempt;
  ASentPacket.LargestAckAtSend := APeer.LargestAck;
  ASentPacket.AckProgressAtSend := APeer.AckProgressNo;
  ASentPacket.ChannelId := AMessage.ChannelId;
  ASentPacket.MessageNo := AMessage.Number;
  ASentPacket.FragmentIndex := AIndex;
  ASentPacket.SentAt := ANow;
  ASentPacket.WireBytes := AWireBytes;
  ASentPacket.Retries := AFragment.Retries;
  ASentPacket.InFlight := True;
  APeer.SentPackets.Add(ASentPacket);
  APeer.SentPacketByNo.AddOrSetValue(ASentPacket.PacketNo, ASentPacket);
  APeer.Congestion.Sent(AWireBytes);
  APeer.Recovery.OnSend(APeer.Congestion.Window,
    APeer.Congestion.DatagramSize);
  APeer.PtoBase := ANow;
  if AProbe then
    Inc(APeer.Stats.Probes);
  if {$IF NOT (DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE))}(AHeader.PacketNo <= 8) and {$IFEND}
    Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'data-engine-send packet=%d channel=%d message=%d fragment=%d retry=%d tick=%d',
      [AHeader.PacketNo, AHeader.ChannelId, AHeader.MessageNo, AIndex,
       AFragment.Retries, ANow]));
  if AWasRetransmitted and Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'data-retry packet=%d attempt=%d retry_no=%d cause=%s trigger_ack_rx_id=%d trigger_progress_id=%d trigger_largest_ack=%d trigger_ack_fp=%s current_ack_rx_id=%d current_progress_id=%d current_largest_ack=%d current_ack_fp=%s cwnd=%d flight=%d rtt_latest_ms=%d rtt_smoothed_ms=%d',
      [AHeader.PacketNo, ASentPacket.AttemptNo, AFragment.Retries,
       RetryCauseText(ARetryCause), AFragment.RetryAckRxId,
       AFragment.RetryAckProgressNo, AFragment.RetryLargestAck,
       AckFingerprintText(AFragment.RetryAckFingerprint),
       APeer.AckReceiveNo, APeer.AckProgressNo, APeer.LargestAck,
       AckFingerprintText(APeer.LastAckFingerprint),
       APeer.Congestion.Window, APeer.Congestion.InFlight,
       APeer.Recovery.LatestRtt, APeer.Recovery.SmoothedRtt]));
  SubmitFrame(AData);
  Inc(APeer.Stats.Sent);
  Inc(APeer.WireBytes, AWireBytes);
  if Assigned(FOnDataSent) and (AMessage.TraceTag <> '') then
    QueueDataSent(APeer.Id, AMessage.TraceTag, AWireBytes);
  if Assigned(FOnTrace) then
  begin
    APeer.LogSendAt := FClock();
  end;
end;

// 作用：判断包号是否已收到或已落在接收滑动窗口之外。
// 使用位置：处理 DATA 重复包及过旧包时。
// 实现方法：在有界、升序合并的接收范围表中查询，并识别窗口外旧包。
// 写入时间：2026-11-19 17:30。
function TStableReliableEngine.IsPacketReceived(APeer: TStablePeer;
  APacketNo: UInt64): Boolean;
var
  ARange: TStablePacketRange;
begin
  if (APacketNo <= APeer.ReceivedThrough) or
    APeer.PendingReceive.ContainsKey(APacketNo) then
    Exit(True);
  for ARange in APeer.ReceivedRanges do
  begin
    if APacketNo < ARange.First then
      Exit(False);
    if APacketNo <= ARange.Last then
      Exit(True);
  end;
  Result := False;
end;

{作用：维护有界的逻辑包首次到达诊断时间。
 使用位置：新 DATA 接收及重复/旧消息 DATA 诊断。
 实现方法：按 PacketNo 累计到达次数与首次/重复时间；首次记录被淘汰后重遇的包标记计数不完整。
 写入时间：2026-11-19 23:15。}
procedure TStableReliableEngine.TrackReceiveArrival(APeer: TStablePeer;
  APacketNo: UInt64; ANow: Int64; ACreateIfMissing,
  AIsDuplicate: Boolean;
  out AFirstAge,
  ARepeatInterval: Int64; out AReceiveCount: UInt64;
  out ACountComplete, AWasSeen: Boolean);
var
  AArrival: TStableReceiveArrival;
  AOldPacketNo: UInt64;
begin
  AFirstAge := -1;
  ARepeatInterval := -1;
  AReceiveCount := 0;
  ACountComplete := False;
  AWasSeen := APeer.ReceiveArrivals.TryGetValue(APacketNo, AArrival);
  if AWasSeen then
  begin
    if AArrival.CountComplete then
      AFirstAge := Max(Int64(0), ANow - AArrival.FirstSeenAt);
    if AArrival.LastDuplicateAt >= 0 then
      ARepeatInterval := Max(Int64(0), ANow - AArrival.LastDuplicateAt);
    Inc(AArrival.ReceiveCount);
    if AIsDuplicate then
      AArrival.LastDuplicateAt := ANow;
    APeer.ReceiveArrivals[APacketNo] := AArrival;
    AReceiveCount := AArrival.ReceiveCount;
    ACountComplete := AArrival.CountComplete;
    Exit;
  end;
  if not ACreateIfMissing then
    Exit;
  if AIsDuplicate then
  begin
    AArrival.FirstSeenAt := ANow;
    AArrival.LastDuplicateAt := ANow;
    AArrival.ReceiveCount := 2;
    AArrival.CountComplete := False;
  end
  else
  begin
    AFirstAge := 0;
    AArrival.FirstSeenAt := ANow;
    AArrival.LastDuplicateAt := -1;
    AArrival.ReceiveCount := 1;
    AArrival.CountComplete := True;
  end;
  AReceiveCount := AArrival.ReceiveCount;
  ACountComplete := AArrival.CountComplete;
  APeer.ReceiveArrivals.Add(APacketNo, AArrival);
  APeer.ReceiveArrivalOrder.Enqueue(APacketNo);
  while APeer.ReceiveArrivalOrder.Count > StableReceiveArrivalHistoryLimit do
  begin
    AOldPacketNo := APeer.ReceiveArrivalOrder.Dequeue;
    APeer.ReceiveArrivals.Remove(AOldPacketNo);
  end;
end;

{作用：登记已进入安全缓存的逻辑分片编号。
 使用位置：接收 DATA 已加入乱序缓存或顺序组装后。
 实现方法：合并完整内部范围并推进连续接收水位，不因 ACK 帧范围上限删状态。
 写入时间：2026-11-19 21:21。}
procedure TStableReliableEngine.RecordReceivedPacket(APeer: TStablePeer;
  APacketNo: UInt64);
var
  ARange, ANewRange: TStablePacketRange;
  AIndex: Integer;
begin
  APeer.LargestReceived := Max(APeer.LargestReceived, APacketNo);
  ANewRange.First := APacketNo;
  ANewRange.Last := APacketNo;
  AIndex := 0;
  while (AIndex < APeer.ReceivedRanges.Count) and
    (APeer.ReceivedRanges[AIndex].Last + 1 < ANewRange.First) do
    Inc(AIndex);
  while AIndex < APeer.ReceivedRanges.Count do
  begin
    ARange := APeer.ReceivedRanges[AIndex];
    if ARange.First > ANewRange.Last + 1 then
      Break;
    ANewRange.First := Min(ANewRange.First, ARange.First);
    ANewRange.Last := Max(ANewRange.Last, ARange.Last);
    APeer.ReceivedRanges.Delete(AIndex);
  end;
  APeer.ReceivedRanges.Insert(AIndex, ANewRange);

  while (APeer.ReceivedRanges.Count > 0) and
    (APeer.ReceivedRanges[0].First <= APeer.ReceivedThrough + 1) do
  begin
    APeer.ReceivedThrough := Max(APeer.ReceivedThrough,
      APeer.ReceivedRanges[0].Last);
    APeer.ReceivedRanges.Delete(0);
  end;

end;

// 作用：发送累计确认和所有保留的选择确认范围。
// 使用位置：ACK 延迟期限到达、乱序数据、重复包或消息交付进度变化时。
// 实现方法：把选中的范围按包号降序直接写入栈上编码记录，只复制有效字节到池化数据。
// 写入时间：2026-11-19 18:20。
procedure TStableReliableEngine.SendAck(APeer: TStablePeer;
  AChannelId, ADelivered: UInt64; const AReason: string;
  ARelatedPacketNo: UInt64);
type
  TAckFrameBuffer = packed record
    Header: TStableAckHeader;
    Ranges: array[0..StableAckRangeLimit - 1] of TStablePacketRange;
  end;
var
  AFrame: TAckFrameBuffer;
  ARange: TStablePacketRange;
  AIndex, ARelatedRangeIndex, ARecentStart, ASelectedCount, ASize: Integer;
  ARelatedOutsideRecent: Boolean;
  AFingerprint: UInt64;
{$IFDEF STABLE_LOOPBACK_TRACE}
  ANow, AEncoded, ALogged, AEmitted: Int64;
{$ENDIF}
begin
  AFrame.Header.Kind := StableAckFrame;
  AFrame.Header.AckThrough := APeer.ReceivedThrough;
  AFrame.Header.ChannelId := AChannelId;
  AFrame.Header.DeliveredThrough := ADelivered;
  ARelatedRangeIndex := -1;
  if ARelatedPacketNo > 0 then
    for AIndex := 0 to APeer.ReceivedRanges.Count - 1 do
    begin
      ARange := APeer.ReceivedRanges[AIndex];
      if (ARelatedPacketNo >= ARange.First) and
        (ARelatedPacketNo <= ARange.Last) then
      begin
        ARelatedRangeIndex := AIndex;
        Break;
      end;
    end;
  ARelatedOutsideRecent :=
    (ARelatedRangeIndex >= 0) and
    (ARelatedRangeIndex < APeer.ReceivedRanges.Count - StableAckRangeLimit);
  ARecentStart := Max(0, APeer.ReceivedRanges.Count - StableAckRangeLimit);
  if ARelatedOutsideRecent then
    Inc(ARecentStart);
  ASelectedCount := 0;
  for AIndex := APeer.ReceivedRanges.Count - 1 downto 0 do
    if (AIndex >= ARecentStart) or
      (ARelatedOutsideRecent and (AIndex = ARelatedRangeIndex)) then
    begin
      AFrame.Ranges[ASelectedCount] := APeer.ReceivedRanges[AIndex];
      Inc(ASelectedCount);
    end;
  AFrame.Header.RangeCount := ASelectedCount;
  Inc(APeer.AckRangesOmitted,
    APeer.ReceivedRanges.Count - AFrame.Header.RangeCount);
  ASize := SizeOf(AFrame.Header) + ASelectedCount * SizeOf(TStablePacketRange);
  AFingerprint := StableAckFingerprint(@AFrame, ASize);
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEncoded := TStopwatch.GetTimeStamp;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
  if Assigned(FOnTrace) and (APeer.AckDue <> 0) then
  begin
    ANow := FClock();
    if ANow - APeer.AckDue >= StableAckDelay then
      QueueTrace(APeer.Id, Format(
        'ack-delay-overrun ack_fp=%s through=%d pending=%d cause=%s due_ms=%d now_ms=%d late_ms=%d',
        [AckFingerprintText(AFingerprint), AFrame.Header.AckThrough, APeer.PendingAckPackets,
         AReason, APeer.AckDue, ANow, ANow - APeer.AckDue]));
  end;
{$ENDIF}
  if {$IF NOT (DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE))}(AReason <> '') and {$IFEND}Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'ack-send cause=%s packet=%d ack_fp=%s through=%d largest=%d range_count=%d channel=%d delivered=%d qpc=%d',
      [AReason, ARelatedPacketNo, AckFingerprintText(AFingerprint),
       AFrame.Header.AckThrough, APeer.LargestReceived, AFrame.Header.RangeCount,
       AChannelId, ADelivered, TStopwatch.GetTimeStamp]));
{$IFDEF STABLE_LOOPBACK_TRACE}
  ALogged := TStopwatch.GetTimeStamp;
{$ENDIF}
{$IFDEF STABLE_PTO_PATH_PROFILE}
  RecordPtoStage(ptsMakeAck, AFrame.Header.AckThrough);
{$ENDIF}
  Emit(APeer, AFrame, ASize, nil);
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEmitted := TStopwatch.GetTimeStamp;
  if Assigned(FOnTrace) and (AEmitted - AEncoded >= TStopwatch.Frequency div 500) then
    QueueTrace(APeer.Id, Format(
      'ack-slow-emit ack_fp=%s through=%d encoded_qpc=%d logged_qpc=%d emitted_qpc=%d',
      [AckFingerprintText(AFingerprint), AFrame.Header.AckThrough, AEncoded, ALogged, AEmitted]));
{$ENDIF}
  Inc(APeer.AckFramesSent);
  Inc(APeer.AckRangesSent, AFrame.Header.RangeCount);
  APeer.LastAckRangeCount := AFrame.Header.RangeCount;
  APeer.PendingAckPackets := 0;
  APeer.AckDue := 0;
end;

{ Purpose: Deliver contiguous messages. Usage: New fragments or a delivery probe.
  Method: Advance the watermark only after the inner receiver accepts a complete message. }
{作用：按通道顺序交付完整消息。
 使用位置：接收重组完成后。
 实现方法：构造完整数据并推进交付水位。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.DeliverReadyWithReceiveLock(APeer: TStablePeer; AChannelId: UInt64;
  AChannel: TStableChannel);
var
  AMessage: TStableReassembly;
  AData: ICommData;
  AContext: TCommContext;
  AMessageBytes: TBytes;
  ASessionId: UInt64;
  AHeaderSize: Integer;
  ADeliveredBefore: UInt64;
begin
  if AChannel.DeliveryInProgress or AChannel.ReceiveClosed then
    Exit;
  while AChannel.Incoming.TryGetValue(AChannel.Delivered + 1, AMessage) and
    AMessage.Complete do
  begin
    if Assigned(AChannel.PendingDelivery) then
    begin
      if AChannel.PendingDelivery.ReceivePending then
        Break;
      AChannel.PendingDelivery := nil;
      APeer.PendingDeliveryChannels.Remove(AChannelId);
    end
    else
    begin
      AMessageBytes := AMessage.CompletedBytes;
      if not ReadVarInt(AMessageBytes, ASessionId, AHeaderSize) or
        (ASessionId <> AChannelId) or (AHeaderSize >= Length(AMessageBytes)) then
        Exit;
      AData := FPool.Acquire;
      AContext := Default(TCommContext);
      AContext.PeerId := APeer.Id;
      AData.Context := AContext;
      AData.RequiresStable := True;
      AData.SharePayload(AMessageBytes);
      ADeliveredBefore := AChannel.Delivered;
      AChannel.DeliveryInProgress := True;
      FReceiveStateLock.Leave;
      try
        FReceiveOutPin.Receive(AData);
      finally
        // 保留锁：回调前释放接收域锁，回调后重新取得锁以核对代次和交付水位。
        FReceiveStateLock.Enter;
        AChannel.DeliveryInProgress := False;
      end;
      if AChannel.ReceiveClosed or APeer.ResetPending or
        (AChannel.Delivered <> ADeliveredBefore) then
        Break;
      if FAcceptOnReceiveReturn then
      begin
        // 仅查看原子标志。业务完成交给通讯所有者，后续调度、DATA 或 PROBE 核对结果。
        if AData.ReceivePending then
        begin
          if APeer.PendingDeliveryChannels = nil then
            APeer.PendingDeliveryChannels := TList<UInt64>.Create;
          APeer.PendingDeliveryChannels.Add(AChannelId);
          AChannel.PendingDelivery := AData;
          Break;
        end;
      end
      else if not AData.DeliveryAccepted then
        Break;
    end;
    Inc(AChannel.Delivered);
    AChannel.Incoming.Remove(AChannel.Delivered);
  end;
end;

{作用：按连续 PacketNo 顺序追加并交付已缓存分片。
 使用位置：收到新 DATA 并推进连续接收水位后。
 实现方法：逐号追加缓存载荷，首次推进交付水位时借用对象记录通道。
 写入时间：2026-11-19 21:21。}
procedure TStableReliableEngine.DrainReceivedFragments(APeer: TStablePeer;
  var ADeliveredChannels: IDeliveredChannels);
var
  APacketNo: UInt64;
  AReceived: TStableReceivedFragment;
  AChannel: TStableChannel;
  AMessage: TStableReassembly;
  ADeliveredBefore: UInt64;
begin
  while APeer.AssembledThrough < APeer.ReceivedThrough do
  begin
    APacketNo := APeer.AssembledThrough + 1;
    if not APeer.PendingReceive.TryGetValue(APacketNo, AReceived) then
      Break;
    AChannel := FindChannel(APeer, AReceived.ChannelId, False);
    if (AChannel = nil) or AChannel.ReceiveClosed then
    begin
      APeer.ResetPending := True;
      Exit;
    end;
    if not AChannel.Incoming.TryGetValue(AReceived.MessageNo, AMessage) then
    begin
      AMessage := TStableReassembly.Create(AReceived.TotalLength);
      AChannel.Incoming.Add(AReceived.MessageNo, AMessage);
    end;
    if (AMessage.TotalLength <> Integer(AReceived.TotalLength)) or
      not AMessage.Append(AReceived.Bytes, 0, Length(AReceived.Bytes)) then
    begin
      if Assigned(FOnTrace) then
        QueueTrace(APeer.Id, Format(
          'reassembly-error packet=%d channel=%d message=%d total=%d appended=%d fragment_bytes=%d',
          [APacketNo, AReceived.ChannelId, AReceived.MessageNo,
           AReceived.TotalLength, AMessage.TotalLength,
           Length(AReceived.Bytes)]));
      APeer.ResetPending := True;
      Exit;
    end;
    ADeliveredBefore := AChannel.Delivered;
    APeer.PendingReceive.Remove(APacketNo);
    Dec(APeer.PendingReceiveBytes, Length(AReceived.Bytes));
    APeer.AssembledThrough := APacketNo;
    DeliverReadyWithReceiveLock(APeer, AReceived.ChannelId, AChannel);
    if AChannel.Delivered > ADeliveredBefore then
    begin
      if not Assigned(ADeliveredChannels) then
        ADeliveredChannels := FDeliveredChannelsPool.Acquire;
      ADeliveredChannels.Add(AReceived.ChannelId);
    end;
    if Assigned(FOnTrace) and (APacketNo <= 8) then
      QueueTrace(APeer.Id, Format(
        'data-assembled packet=%d channel=%d message=%d assembled_through=%d buffer_bytes=%d',
        [APacketNo, AReceived.ChannelId, AReceived.MessageNo,
         APeer.AssembledThrough, APeer.PendingReceiveBytes]));
  end;
end;

{作用：记录 DATA 的到达时间、重复状态和诊断信息。
 使用位置：HandleData 解析帧头后。
 实现方法：沿用 Peer 的到达历史，返回本次到达的统计快照。
 写入时间：2026-11-23 06:52。}
procedure TStableReliableEngine.RecordDataArrival(APeer: TStablePeer;
  const AHeader: TStableDataHeader; out AArrival: TDataArrival);
var
  AAlreadyReceived, AIsDuplicate: Boolean;
begin
  AArrival.Tick := FClock();
  AAlreadyReceived := IsPacketReceived(APeer, AHeader.PacketNo);
  AIsDuplicate := AAlreadyReceived or
    APeer.ReceiveArrivals.ContainsKey(AHeader.PacketNo);
  TrackReceiveArrival(APeer, AHeader.PacketNo, AArrival.Tick, True,
    AIsDuplicate, AArrival.FirstSeenAge, AArrival.RepeatInterval, AArrival.ReceiveCount,
    AArrival.CountComplete, AArrival.WasSeen);
  if AIsDuplicate then
    Inc(APeer.DuplicateDataPackets);
  if AIsDuplicate and not AAlreadyReceived and Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'duplicate-data packet=%d state=not-recorded arrival_history_hit=%d receive_count=%d receive_count_complete=%d duplicate_count=%d first_age_ms=%d repeat_interval_ms=%d receive_tick=%d total_duplicates=%d',
      [AHeader.PacketNo, Ord(AArrival.WasSeen), AArrival.ReceiveCount, Ord(AArrival.CountComplete),
       AArrival.ReceiveCount - 1, AArrival.FirstSeenAge, AArrival.RepeatInterval, AArrival.Tick,
       APeer.DuplicateDataPackets]));
  if {$IF NOT (DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE))}(AHeader.PacketNo <= 8) and {$IFEND}
    Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'data-engine-rx packet=%d message=%d channel=%d receive_through_before=%d largest_before=%d tick=%d duplicate=%d',
      [AHeader.PacketNo, AHeader.MessageNo, AHeader.ChannelId,
       APeer.ReceivedThrough, APeer.LargestReceived, AArrival.Tick, Ord(AIsDuplicate)]));
end;

{作用：查找允许接收该 DATA 的通道。
 使用位置：HandleData 核对包号和通道时。
 实现方法：检查接收包号跨度，再按消息编号决定是否创建通道。
 写入时间：2026-11-23 06:52。}
function TStableReliableEngine.FindDataChannel(APeer: TStablePeer;
  const AHeader: TStableDataHeader): TStableChannel;
begin
  if (AHeader.PacketNo > APeer.ReceivedThrough) and
    (AHeader.PacketNo - APeer.ReceivedThrough > StablePacketSpan) then
  begin
    if (AHeader.PacketNo <= 8) and Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format(
        'data-engine-drop packet=%d reason=receive_window through=%d',
        [AHeader.PacketNo, APeer.ReceivedThrough]));
    Exit(nil);
  end;
  Result := FindChannel(APeer, AHeader.ChannelId, AHeader.MessageNo <= StableChannelWindow);
  if not Assigned(Result) or Result.ReceiveClosed then
  begin
    if (AHeader.PacketNo <= 8) and Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format('data-engine-drop packet=%d reason=channel_unavailable channel=%d',
        [AHeader.PacketNo, AHeader.ChannelId]));
    Exit(nil);
  end;
end;

{作用：应答已接收的包或已交付消息的旧分片。
 使用位置：HandleData 通过通道检查后。
 实现方法：按两种重复状态分别记录诊断并发送原有的即时 ACK。
 写入时间：2026-11-23 06:52。}
function TStableReliableEngine.HandleRepeatedData(APeer: TStablePeer;
  AChannel: TStableChannel; const AHeader: TStableDataHeader;
  const AArrival: TDataArrival): Boolean;
var
  AReceiveTick: Int64;
  ADuplicateState: string;
begin
  if IsPacketReceived(APeer, AHeader.PacketNo) then
  begin
    Inc(APeer.AckImmediateDuplicateData);
    if AHeader.PacketNo <= APeer.AssembledThrough then
      ADuplicateState := 'assembled'
    else if APeer.PendingReceive.ContainsKey(AHeader.PacketNo) then
      ADuplicateState := 'buffered'
    else
      ADuplicateState := 'recorded';
    AReceiveTick := FClock();
    if Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format(
        'duplicate-data packet=%d state=%s arrival_history_hit=%d receive_count=%d receive_count_complete=%d duplicate_count=%d first_age_ms=%d repeat_interval_ms=%d receive_tick=%d through=%d assembled_through=%d largest=%d total_duplicates=%d',
        [AHeader.PacketNo, ADuplicateState, Ord(AArrival.WasSeen), AArrival.ReceiveCount,
         Ord(AArrival.CountComplete), AArrival.ReceiveCount - 1, AArrival.FirstSeenAge, AArrival.RepeatInterval,
         AReceiveTick, APeer.ReceivedThrough,
         APeer.AssembledThrough, APeer.LargestReceived,
         APeer.DuplicateDataPackets]));
    DeliverReadyWithReceiveLock(APeer, AHeader.ChannelId, AChannel);
    SendAck(APeer, AHeader.ChannelId, AChannel.Delivered,
      'duplicate-data', AHeader.PacketNo);
    Exit(True);
  end;
  if AHeader.MessageNo <= AChannel.Delivered then
  begin
    Inc(APeer.AckImmediateDuplicateData);
    AReceiveTick := FClock();
    if Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format(
        'duplicate-data packet=%d state=message-delivered arrival_history_hit=%d receive_count=%d receive_count_complete=%d duplicate_count=%d first_age_ms=%d repeat_interval_ms=%d receive_tick=%d through=%d assembled_through=%d largest=%d total_duplicates=%d',
        [AHeader.PacketNo, Ord(AArrival.WasSeen), AArrival.ReceiveCount,
         Ord(AArrival.CountComplete), AArrival.ReceiveCount - 1, AArrival.FirstSeenAge, AArrival.RepeatInterval,
         AReceiveTick, APeer.ReceivedThrough, APeer.AssembledThrough,
         APeer.LargestReceived, APeer.DuplicateDataPackets]));
    SendAck(APeer, AHeader.ChannelId, AChannel.Delivered,
      'old-message', AHeader.PacketNo);
    Exit(True);
  end;
  Result := False;
end;

{作用：校验和缓存首次接收的 DATA 分片。
 使用位置：HandleData 处理完重复包后。
 实现方法：检查消息窗口和总长度，按包号保留分片以供后续按序重组。
 写入时间：2026-11-23 06:52。}
function TStableReliableEngine.BufferDataFragment(APeer: TStablePeer;
  AChannel: TStableChannel; const AHeader: TStableDataHeader;
  const ABytes: TBytes): Boolean;
var
  AMessage: TStableReassembly;
  AReceived: TStableReceivedFragment;
  AFragmentBytes: Integer;
begin
  // 交付水位不超过 StableMaxNumber，累加窗口宽度仍在 UInt64 范围内。
  if (AHeader.MessageNo <= AChannel.Delivered) or
    (AHeader.MessageNo > AChannel.Delivered + StableChannelWindow) then
  begin
    if (AHeader.PacketNo <= 8) and Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format(
        'data-engine-drop packet=%d reason=channel_window message=%d delivered=%d',
        [AHeader.PacketNo, AHeader.MessageNo, AChannel.Delivered]));
    Exit(False);
  end;
  AFragmentBytes := Length(ABytes) - SizeOf(AHeader);
  if AChannel.Incoming.TryGetValue(AHeader.MessageNo, AMessage) then
  begin
    if AMessage.TotalLength <> Integer(AHeader.TotalLength) then
    begin
      if Assigned(FOnTrace) then
        QueueTrace(APeer.Id, Format(
          'data-drop packet=%d reason=message_length_conflict message=%d expected=%d actual=%d',
          [AHeader.PacketNo, AHeader.MessageNo, AMessage.TotalLength,
           AHeader.TotalLength]));
      Exit(False);
    end;
  end
  else
  begin
    AMessage := TStableReassembly.Create(AHeader.TotalLength);
    AChannel.Incoming.Add(AHeader.MessageNo, AMessage);
  end;
  AReceived.ChannelId := AHeader.ChannelId;
  AReceived.MessageNo := AHeader.MessageNo;
  AReceived.TotalLength := AHeader.TotalLength;
  AReceived.Bytes := Copy(ABytes, SizeOf(AHeader), AFragmentBytes);
  APeer.PendingReceive.Add(AHeader.PacketNo, AReceived);
  Inc(APeer.PendingReceiveBytes, AFragmentBytes);
  Result := True;
end;

{作用：登记已缓存的 DATA 并记录接收缺口变化。
 使用位置：HandleData 将分片放入缓存之后。
 实现方法：推进接收范围，返回是否补上缺口，诊断时保存变化前后的范围。
 写入时间：2026-11-23 06:52。}
procedure TStableReliableEngine.RecordBufferedData(APeer: TStablePeer;
  APacketNo: UInt64; AReceiveTick: Int64; APrevious, ALargestBefore: UInt64;
  AGapWasPresent, AWasOutOfOrder: Boolean; out AGapFilled: Boolean);
var
  ARange: TStablePacketRange;
  AGapRangesBefore, AGapRangesAfter, AGapEvent: string;
  ARangeIndex: Integer;
begin
  AGapRangesBefore := '';
  if Assigned(FOnTrace) and AGapWasPresent and
    (AWasOutOfOrder or (APacketNo = APrevious + 1)) then
  begin
    for ARangeIndex := 0 to APeer.ReceivedRanges.Count - 1 do
    begin
      ARange := APeer.ReceivedRanges[ARangeIndex];
      if AGapRangesBefore <> '' then
        AGapRangesBefore := AGapRangesBefore + ',';
      AGapRangesBefore := AGapRangesBefore + Format('%d-%d',
        [ARange.First, ARange.Last]);
    end;
  end;
  RecordReceivedPacket(APeer, APacketNo);
  if (APacketNo <= 8) and Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'data-recorded packet=%d receive_through=%d largest_received=%d ranges=%d buffer_bytes=%d',
      [APacketNo, APeer.ReceivedThrough, APeer.LargestReceived,
       APeer.ReceivedRanges.Count, APeer.PendingReceiveBytes]));
  AGapFilled := AGapWasPresent and (APeer.ReceivedThrough > APrevious);
  if (AWasOutOfOrder or AGapFilled) and Assigned(FOnTrace) then
  begin
    AGapRangesAfter := '';
    for ARangeIndex := 0 to APeer.ReceivedRanges.Count - 1 do
    begin
      ARange := APeer.ReceivedRanges[ARangeIndex];
      if AGapRangesAfter <> '' then
        AGapRangesAfter := AGapRangesAfter + ',';
      AGapRangesAfter := AGapRangesAfter + Format('%d-%d',
        [ARange.First, ARange.Last]);
    end;
    if AGapFilled then
      AGapEvent := 'filled'
    else
      AGapEvent := 'opened_or_changed';
    QueueTrace(APeer.Id, Format(
      'rx-gap-change packet=%d receive_tick=%d event=%s receive_through_before=%d receive_through_after=%d largest_before=%d largest_after=%d ranges_before=[%s] ranges_after=[%s] pending_bytes=%d',
      [APacketNo, AReceiveTick, AGapEvent, APrevious,
       APeer.ReceivedThrough, ALargestBefore, APeer.LargestReceived,
       AGapRangesBefore, AGapRangesAfter, APeer.PendingReceiveBytes]));
  end;
end;

{作用：为已推进交付水位的通道发送 ACK。
 使用位置：AckBufferedData 依次处理本次重组涉及的通道。
 实现方法：回调返回后按通道编号重新查找，使用当前交付水位生成 ACK。
 写入时间：2026-11-23 06:53。}
procedure TStableReliableEngine.AckDeliveredChannel(APeer: TStablePeer;
  AChannelId: UInt64);
var
  AChannel: TStableChannel;
begin
  AChannel := FindChannel(APeer, AChannelId, False);
  if Assigned(AChannel) then
    SendAck(APeer, AChannelId, AChannel.Delivered);
end;

{作用：按优先级安排新 DATA 的 ACK。
 使用位置：HandleData 完成连续分片重组后。
 实现方法：先确认交付进展、补缺和乱序，再按包数或期限确认普通顺序包。
 写入时间：2026-11-23 06:52。}
procedure TStableReliableEngine.AckBufferedData(APeer: TStablePeer;
  AChannel: TStableChannel; AChannelId: UInt64; AGapFilled, AWasOutOfOrder: Boolean;
  const ADeliveredChannels: IDeliveredChannels);
var
  AIndex: NativeInt;
begin
  if Assigned(ADeliveredChannels) then
  begin
    Inc(APeer.AckImmediateDeliveryProgress, UInt64(ADeliveredChannels.Count));
    for AIndex := 0 to ADeliveredChannels.Count - 1 do
      AckDeliveredChannel(APeer, ADeliveredChannels.ChannelIdAt(AIndex));
  end
  else if AGapFilled then
  begin
    Inc(APeer.AckImmediateGapFilled);
    SendAck(APeer, AChannelId, AChannel.Delivered);
  end
  else if AWasOutOfOrder then
  begin
    Inc(APeer.AckImmediateOutOfOrder);
    SendAck(APeer, AChannelId, AChannel.Delivered);
  end
  else
  begin
    Inc(APeer.PendingAckPackets);
    if APeer.PendingAckPackets >= 2 then
    begin
      Inc(APeer.AckByPacketThreshold);
      SendAck(APeer, AChannelId, AChannel.Delivered);
    end
    else
    begin
      APeer.AckChannel := AChannelId;
      APeer.AckDue := FClock() + StableAckDelay;
    end;
  end;
end;

{作用：协调可靠 DATA 的接收、重组与确认。
 使用位置：Receive 识别 DATA 帧并取得接收域锁后。
 实现方法：依次登记到达、处理重复包、缓存分片、推进重组并安排 ACK。
 写入时间：2026-11-19 21:21。}
procedure TStableReliableEngine.HandleData(APeer: TStablePeer; const ABytes: TBytes);
var
  AHeader: TStableDataHeader;
  AChannel: TStableChannel;
  AArrival: TDataArrival;
  ADeliveredChannels: IDeliveredChannels;
  APrevious, ALargestBefore: UInt64;
  AGapWasPresent, AWasOutOfOrder, AGapFilled: Boolean;
begin
  if not ReadStableData(ABytes, AHeader) then
    Exit;
{$IFDEF STABLE_PTO_PATH_PROFILE}
  RecordPtoStage(ptsProcessData, AHeader.PacketNo);
{$ENDIF}
  RecordDataArrival(APeer, AHeader, AArrival);
  AChannel := FindDataChannel(APeer, AHeader);
  if not Assigned(AChannel) then
    Exit;
  if HandleRepeatedData(APeer, AChannel, AHeader, AArrival) then
    Exit;
  if not BufferDataFragment(APeer, AChannel, AHeader, ABytes) then
    Exit;
  APrevious := APeer.ReceivedThrough;
  ALargestBefore := APeer.LargestReceived;
  AGapWasPresent := APeer.ReceivedRanges.Count > 0;
  AWasOutOfOrder := AHeader.PacketNo <> ALargestBefore + 1;
  RecordBufferedData(APeer, AHeader.PacketNo, AArrival.Tick, APrevious,
    ALargestBefore, AGapWasPresent, AWasOutOfOrder, AGapFilled);
  DrainReceivedFragments(APeer, ADeliveredChannels);
  if APeer.ResetPending then
    Exit;
  AckBufferedData(APeer, AChannel, AHeader.ChannelId, AGapFilled,
    AWasOutOfOrder, ADeliveredChannels);
end;

{ Purpose: Settle acknowledgments. Usage: A valid ACK from the current peer.
  Method: Check its range and delivery watermark before returning flight credit. }
{作用：处理本连接的可靠传输 ACK。
 使用位置：收到 ACK 帧时。
 实现方法：结算分片在途额度和通道交付水位。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.HandleAck(APeer: TStablePeer; const ABytes: TBytes);
var
  AHeader: TStableAckHeader;
  ARange: TStablePacketRange;
  AChannel: TStableChannel;
  AMessage: TStableMessage;
  ASentPacket: TStableSentPacket;
  ASamplePacket: TStableSentPacket;
  AIndex, AFragmentIndex, ARangeIndex, ASentIndex, AAttemptCount: Integer;
  AChannelMessageIndex, AChannelIndex: Integer;
  APart: TStableFragment;
  ANow: Int64;
  AMatched, APacketAcked, ANewlyAcked: Boolean;
  ALargest: UInt64;
  AFlightBefore: Int64;
  AWindowBefore: Int64;
  AWindowBlocked: Boolean;
  APreviousAckThrough, APreviousLargestAck, APreviousDelivered: UInt64;
  AProbeStampAtAck, AQpcNow, AAckAfterPtoUs: Int64;
  AProbeCountAtAck: Integer;
  AFingerprint, AOldFingerprint: UInt64;
  ARecentCount: Integer;
  AExactDuplicate, ASemanticDuplicate, AProgressed: Boolean;
  ANewLogicalAck: Boolean;
  AAckSource: string;
  AAcknowledgedBefore, ANewlyAckedCount, AAckedAttemptNo: UInt64;
{$IFDEF STABLE_ACK_PROFILE}
  AEntry, AReady, ASettled, ADeliveredAt, APruneStart, APruned: Int64;
  AHistoryCount: Integer;
{$ENDIF}
begin
{$IFDEF STABLE_ACK_PROFILE}
  AEntry := TStopwatch.GetTimeStamp;
  AHistoryCount := APeer.SentPackets.Count;
{$ENDIF}
  if not TryReadStableAck(ABytes, AHeader) or
    (AHeader.AckThrough > APeer.LastPacket) then
    Exit;
  for ARangeIndex := 0 to AHeader.RangeCount - 1 do
    if GetStableAckRange(ABytes, ARangeIndex).Last > APeer.LastPacket then
      Exit;
  AChannel := FindChannel(APeer, AHeader.ChannelId, False);
  if ((AChannel = nil) and (AHeader.DeliveredThrough <> 0)) or
    ((AChannel <> nil) and (AHeader.DeliveredThrough >= AChannel.NextSend)) then
    Exit;
  APreviousAckThrough := APeer.RemoteAckThrough;
  APreviousLargestAck := APeer.LargestAck;
  APreviousDelivered := 0;
  if AChannel <> nil then
    APreviousDelivered := AChannel.RemoteDelivered;
  for AMessage in APeer.Outgoing do
    if (AMessage.ChannelId = AHeader.ChannelId) and
      (AMessage.Number <= AHeader.DeliveredThrough) then
      for APart in AMessage.Fragments do
        if APart.PacketNo = 0 then
          Exit;
  Inc(APeer.AckFramesReceived);
  Inc(APeer.AckReceiveNo);
  AFingerprint := StableAckFingerprint(ABytes);
  APeer.LastAckFingerprint := AFingerprint;
  ARecentCount := 0;
  AExactDuplicate := APeer.RecentAckFingerprintCounts.TryGetValue(
    AFingerprint, ARecentCount) and (ARecentCount > 0);
  if AExactDuplicate then
    Inc(APeer.ExactDuplicateAckFrames);
  if ARecentCount > 0 then
    APeer.RecentAckFingerprintCounts[AFingerprint] := ARecentCount + 1
  else
    APeer.RecentAckFingerprintCounts.Add(AFingerprint, 1);
  APeer.RecentAckFingerprints.Enqueue(AFingerprint);
  if APeer.RecentAckFingerprints.Count > StableAckFingerprintHistoryLimit then
  begin
    AOldFingerprint := APeer.RecentAckFingerprints.Dequeue;
    if APeer.RecentAckFingerprintCounts.TryGetValue(AOldFingerprint,
      ARecentCount) then
      if ARecentCount <= 1 then
        APeer.RecentAckFingerprintCounts.Remove(AOldFingerprint)
      else
        APeer.RecentAckFingerprintCounts[AOldFingerprint] := ARecentCount - 1;
  end;
  ANow := FClock();
  AQpcNow := TStopwatch.GetTimeStamp;
  AProbeCountAtAck := APeer.Recovery.ProbeCount;
  AProbeStampAtAck := APeer.Recovery.LastProbeStamp;
  AMatched := False;
  ANewlyAcked := False;
  AFlightBefore := APeer.Congestion.InFlight;
  AWindowBefore := APeer.Congestion.Window;
  AAcknowledgedBefore := APeer.Stats.Acknowledged;
  AWindowBlocked := Pos('window=1', APeer.LogWait) > 0;
  ALargest := AHeader.AckThrough;
  if AHeader.RangeCount > 0 then
  begin
    ARange := GetStableAckRange(ABytes, 0);
    ALargest := Max(ALargest, ARange.Last);
  end;
  APeer.LargestAck := Max(APeer.LargestAck, ALargest);
{$IFDEF STABLE_ACK_PROFILE}
  AReady := TStopwatch.GetTimeStamp;
{$ENDIF}
  for AIndex := APeer.SentPackets.Count - 1 downto 0 do
  begin
    ASentPacket := APeer.SentPackets[AIndex];
    APacketAcked := ASentPacket.PacketNo <= AHeader.AckThrough;
    ARangeIndex := 0;
    while not APacketAcked and (ARangeIndex < AHeader.RangeCount) do
    begin
      ARange := GetStableAckRange(ABytes, ARangeIndex);
      APacketAcked := (ASentPacket.PacketNo >= ARange.First) and
        (ASentPacket.PacketNo <= ARange.Last);
      Inc(ARangeIndex);
    end;
    if APacketAcked then
    begin
      ANewLogicalAck := False;
      AcknowledgePacket(APeer, ASentPacket, ANow, ALargest,
        ANewlyAcked, AMatched, ANewLogicalAck);
      if ANewLogicalAck then
      begin
        if ASentPacket.PacketNo <= AHeader.AckThrough then
          AAckSource := 'cumulative'
        else
          AAckSource := 'range';
        { SentPackets is append ordered; this reverse walk reaches the latest
          attempt for this newly acknowledged logical PacketNo first. }
        RecordAckedHigherPacket(APeer, ASentPacket.PacketNo,
          ASentPacket.AttemptNo, AHeader.AckThrough, ALargest,
          AHeader.DeliveredThrough, AHeader.RangeCount, AAckSource);
      end;
      if Assigned(FOnTrace) and (ASentPacket.Retries <> 0) and
        (ASentPacket.SentAt = APeer.LastPto) then
        QueueTrace(APeer.Id, Format('ack-probe packet=%d channel=%d flight=%d',
          [ASentPacket.PacketNo, AHeader.ChannelId, APeer.Congestion.InFlight]));
    end;
  end;
{$IFDEF STABLE_ACK_PROFILE}
  ASettled := TStopwatch.GetTimeStamp;
{$ENDIF}
  APeer.RemoteAckThrough := Max(APeer.RemoteAckThrough, AHeader.AckThrough);
{$IFDEF STABLE_PTO_PATH_PROFILE}
  RecordPtoStage(ptsProcessAck, AHeader.AckThrough);
{$ENDIF}
  if (AChannel <> nil) and (AHeader.DeliveredThrough > AChannel.RemoteDelivered) then
  begin
{$IFDEF STABLE_CREDIT_PROFILE}
    RecordCreditRelease(APeer, AChannel, AHeader.ChannelId, AHeader.DeliveredThrough);
{$ENDIF}
    AChannel.RemoteDelivered := AHeader.DeliveredThrough;
  end;
  for AIndex := APeer.Outgoing.Count - 1 downto 0 do
  begin
    AMessage := APeer.Outgoing[AIndex];
    if (AMessage.ChannelId = AHeader.ChannelId) and
      (AMessage.Number <= AHeader.DeliveredThrough) then
    begin
      for AFragmentIndex := 0 to High(AMessage.Fragments) do
      begin
        APart := AMessage.Fragments[AFragmentIndex];
        if not APart.Acked then
        begin
          APart.Acked := True;
          APart.Queued := False;
          AMessage.Fragments[AFragmentIndex] := APart;
          Dec(AMessage.Unacked);
          AMatched := True;
          AAckedAttemptNo := 0;
          if APart.PacketNo > 0 then
          begin
            APeer.LargestAck := Max(APeer.LargestAck, APart.PacketNo);
            ALargest := Max(ALargest, APart.PacketNo);
            Inc(APeer.Stats.Acknowledged);
            ANewlyAcked := True;
          end;
          ASamplePacket := nil;
          AAttemptCount := 0;
          for ASentIndex := APeer.SentPackets.Count - 1 downto 0 do
          begin
            ASentPacket := APeer.SentPackets[ASentIndex];
            if (ASentPacket.ChannelId = AMessage.ChannelId) and
              (ASentPacket.MessageNo = AMessage.Number) and
              (ASentPacket.FragmentIndex = AFragmentIndex) then
            begin
              if ASentPacket.AttemptNo > AAckedAttemptNo then
                AAckedAttemptNo := ASentPacket.AttemptNo;
              Inc(AAttemptCount);
              if ASentPacket.InFlight then
              begin
                if ASamplePacket = nil then
                begin
                  ASamplePacket := ASentPacket;
                  APeer.Congestion.Acknowledged(ASentPacket.WireBytes,
                    ASentPacket.SentAt);
                end
                else
                  APeer.Congestion.Expired(ASentPacket.WireBytes);
                ASentPacket.InFlight := False;
              end;
              ASentPacket.Acked := True;
            end;
          end;
          if APart.PacketNo > 0 then
            RecordAckedHigherPacket(APeer, APart.PacketNo,
              AAckedAttemptNo, AHeader.AckThrough, ALargest,
              AHeader.DeliveredThrough, AHeader.RangeCount,
              'delivered-through');
          if (APart.Retries > 0) and Assigned(FOnTrace) then
            QueueTrace(APeer.Id, Format(
              'ack-after-retry packet=%d channel=%d message=%d fragment=%d attempts=%d retries=%d ack_rx_id=%d ack_fp=%s rtt_sample=0 ack_source=delivered-through flight=%d',
              [APart.PacketNo, AMessage.ChannelId, AMessage.Number,
               AFragmentIndex, AAttemptCount, APart.Retries,
               APeer.AckReceiveNo,
               AckFingerprintText(APeer.LastAckFingerprint),
               APeer.Congestion.InFlight]));
        end;
      end;
      Inc(APeer.Stats.Delivered);
      Inc(APeer.DeliveredBytes, AMessage.Count);
      Dec(APeer.QueuedBytes, AMessage.Count);
      if Assigned(FOnDelivery) then
        QueueDelivery(AMessage.Data, VarIntSize(AMessage.ChannelId));
      if Assigned(FOnSendResult) then
        QueueSendResult(APeer.Id, AMessage.ChannelId, AMessage.Number, ssoDelivered, AMessage.Data);
      AChannelMessageIndex := AChannel.SendMessages.Remove(AMessage);
      if (AChannelMessageIndex >= 0) and (AChannelMessageIndex < AChannel.MessageCursor) then
        Dec(AChannel.MessageCursor);
      if AChannel.SendMessages.Count = 0 then
      begin
        AChannelIndex := APeer.SendChannels.Remove(AChannel);
        if (AChannelIndex >= 0) and (AChannelIndex < APeer.SendChannelCursor) then
          Dec(APeer.SendChannelCursor);
      end;
      APeer.Outgoing.Delete(AIndex);
    end;
  end;
{$IFDEF STABLE_ACK_PROFILE}
  ADeliveredAt := TStopwatch.GetTimeStamp;
{$ENDIF}
  if ANewlyAcked then
  begin
    APeer.PtoBase := ANow;
    APeer.Recovery.OnAckProgress;
  end;
  if not ANewlyAcked then
    Inc(APeer.AckFramesWithoutNewPacket);
  ASemanticDuplicate := not ANewlyAcked and
    (AHeader.AckThrough <= APreviousAckThrough) and
    (ALargest <= APreviousLargestAck) and
    (AHeader.DeliveredThrough <= APreviousDelivered);
  if ASemanticDuplicate then
    Inc(APeer.DuplicateAckFrames);
  ANewlyAckedCount := APeer.Stats.Acknowledged - AAcknowledgedBefore;
  AProgressed := ANewlyAcked or (AHeader.AckThrough > APreviousAckThrough) or
    (ALargest > APreviousLargestAck) or
    (AHeader.DeliveredThrough > APreviousDelivered);
  if AProgressed then
  begin
    Inc(APeer.AckProgressNo);
    APeer.LastAckProgressFingerprint := AFingerprint;
  end;
  if AProbeCountAtAck > 0 then
  begin
    AAckAfterPtoUs := Max(Int64(0),
      (AQpcNow - AProbeStampAtAck) * 1000000 div TStopwatch.Frequency);
    if Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format(
        'ack-after-pto ack_rx_id=%d ack_tick=%d ack_qpc=%d pto_tick=%d pto_qpc=%d ack_after_pto_ms=%d ack_after_pto_us=%d probe_count=%d progressed=%d newly_acked=%d progress_id=%d ack_fp=%s through=%d largest=%d range_count=%d channel=%d delivered=%d flight_before=%d flight_after=%d rtt_latest_ms=%d rtt_smoothed_ms=%d rttvar_ms=%d',
        [APeer.AckReceiveNo, ANow, AQpcNow, APeer.LastPto,
         AProbeStampAtAck, ANow - APeer.LastPto, AAckAfterPtoUs,
         AProbeCountAtAck, Ord(AProgressed), ANewlyAckedCount,
         APeer.AckProgressNo, AckFingerprintText(AFingerprint),
         AHeader.AckThrough, ALargest, AHeader.RangeCount,
         AHeader.ChannelId, AHeader.DeliveredThrough, AFlightBefore,
         APeer.Congestion.InFlight, APeer.Recovery.LatestRtt,
         APeer.Recovery.SmoothedRtt, APeer.Recovery.RttVariation]));
  end;
{$IFDEF STABLE_ACK_PROFILE}
  APruneStart := TStopwatch.GetTimeStamp;
{$ENDIF}
  PruneSentPacketHistory(APeer);
{$IFDEF STABLE_ACK_PROFILE}
  APruned := TStopwatch.GetTimeStamp;
  if Assigned(FOnTrace) and (APruned - AEntry >= TStopwatch.Frequency div 200) then
    QueueTrace(APeer.Id, Format(
      'ack-slow-processing ack_rx_id=%d largest=%d new=%d history=%d ranges=%d entry_qpc=%d ready_qpc=%d settled_qpc=%d delivered_qpc=%d prune_qpc=%d pruned_qpc=%d',
      [APeer.AckReceiveNo, ALargest, ANewlyAckedCount, AHistoryCount, AHeader.RangeCount,
       AEntry, AReady, ASettled, ADeliveredAt, APruneStart, APruned]));
{$ENDIF}
  if Assigned(FOnTrace) then
  begin
    APeer.LogAckAt := ANow;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
    QueueTrace(APeer.Id, Format(
      'ack-applied ack_rx_id=%d ack_fp=%s through=%d largest=%d newly_acked=%d start_qpc=%d end_qpc=%d',
      [APeer.AckReceiveNo, AckFingerprintText(AFingerprint), AHeader.AckThrough,
       ALargest, ANewlyAckedCount, AQpcNow, TStopwatch.GetTimeStamp]));
{$IFEND}
    if ASemanticDuplicate or AExactDuplicate then
      QueueTrace(APeer.Id, Format(
        'ack-duplicate ack_rx_id=%d semantic=%d exact_repeat=%d ack_fp=%s through=%d largest=%d range_count=%d channel=%d delivered=%d newly_acked=%d progress_id=%d',
        [APeer.AckReceiveNo, Ord(ASemanticDuplicate), Ord(AExactDuplicate),
         AckFingerprintText(AFingerprint), AHeader.AckThrough, ALargest,
         AHeader.RangeCount, AHeader.ChannelId, AHeader.DeliveredThrough,
         ANewlyAckedCount, APeer.AckProgressNo]));
    if ((ALargest <> 0) and not AMatched) or
      ((AWindowBlocked or (AFlightBefore >= AWindowBefore)) and
       (APeer.Congestion.InFlight < AFlightBefore)) then
      QueueTrace(APeer.Id, Format(
        'ack through=%d largest=%d range_count=%d channel=%d delivered=%d matched=%d flight_before=%d flight_after=%d',
        [AHeader.AckThrough, ALargest, AHeader.RangeCount, AHeader.ChannelId,
         AHeader.DeliveredThrough, Ord(AMatched), AFlightBefore, APeer.Congestion.InFlight]));
  end;
end;

{作用：尝试交付已组装数据并应答探测。
 使用位置：接收域收到 PROBE。
 实现方法：按当前交付水位回复 ACK。}
procedure TStableReliableEngine.HandleProbe(APeer: TStablePeer; const ABytes: TBytes);
var
  AHeader: TStableChannelHeader;
  AChannel: TStableChannel;
begin
  if not ReadStableChannel(ABytes, AHeader) then
    Exit;
  AChannel := FindChannel(APeer, AHeader.ChannelId, False);
  if AChannel = nil then
    Exit;
  DeliverReadyWithReceiveLock(APeer, AHeader.ChannelId, AChannel);
  Inc(APeer.AckImmediateControl);
  SendAck(APeer, AHeader.ChannelId, AChannel.Delivered);
end;

{作用：关闭通道的接收方向。
 使用位置：接收域收到 CLOSE。
 实现方法：清除未交付的重组状态，并对已知或未知通道应答 CLOSE_ACK。}
procedure TStableReliableEngine.HandleClose(APeer: TStablePeer; const ABytes: TBytes);
var
  AHeader: TStableChannelHeader;
  AChannel: TStableChannel;
begin
  if not ReadStableChannel(ABytes, AHeader) then
    Exit;
  AChannel := FindChannel(APeer, AHeader.ChannelId, False);
  if AChannel <> nil then
  begin
    AChannel.ReceiveClosed := True;
    AChannel.Incoming.Clear;
    if Assigned(AChannel.PendingDelivery) then
    begin
      AChannel.PendingDelivery := nil;
      APeer.PendingDeliveryChannels.Remove(AHeader.ChannelId);
    end;
  end;
  AHeader.Kind := StableCloseAckFrame;
  Emit(APeer, AHeader, SizeOf(AHeader), nil);
end;

{作用：确认通道发送方向已关闭。
 使用位置：发送域收到 CLOSE_ACK。
 实现方法：清除已知通道的关闭等待标记。}
procedure TStableReliableEngine.HandleCloseAck(APeer: TStablePeer; const ABytes: TBytes);
var
  AHeader: TStableChannelHeader;
  AChannel: TStableChannel;
begin
  if not ReadStableChannel(ABytes, AHeader) then
    Exit;
  AChannel := FindChannel(APeer, AHeader.ChannelId, False);
  if AChannel <> nil then
    AChannel.ClosePending := False;
end;

{ Purpose: Receive a packet from the outer pin. Usage: Connection dispatch.
  Method: Bypass ordinary packets and validate the type of Stable frames. }
{作用：处理统一网络侧接收 Pin 的数据报。
 使用位置：Connection 收到可靠帧时。
 实现方法：按可靠帧类型交给本引擎的分片、ACK 或控制处理。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.Receive(const AData: ICommData);
var
  ALease: IStableEnginePeer;
  APeer: TStablePeer;
  ABytes: TBytes;
  AStateLock: TCriticalSection;
  AHandleFrame: TReceiveFrameHandler;
  ANotices: TStableEngineNoticeScope;
{$IFDEF STABLE_ACK_PROFILE}
  AEntry, APrepared, AAcquired, AProcessed, ADone: Int64;
  AProfileAck, AHasCycles: Boolean;
  ACyclesStart, ACyclesEnd: UInt64;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
  ALockStart, ALockAcquired, ALockReleased, AFinished: Int64;
  ADataHeader: TStableDataHeader;
  APacketNo: UInt64;
{$ENDIF}
begin
{$IFDEF STABLE_ACK_PROFILE}
  AEntry := TStopwatch.GetTimeStamp;
{$ENDIF}
  if not AData.RequiresStable then
  begin
    FReceiveOutPin.Receive(AData);
    Exit;
  end;
  ALease := FindLease(AData.Context.PeerId);
  if ALease = nil then
    Exit;
  APeer := ALease.State;
  if (AData.PayloadSize < 1) or (AData.PayloadSize > APeer.Budget) then
    Exit;
  ABytes := AData.CopyPayload;
{$IFDEF STABLE_ACK_PROFILE}
  AProfileAck := (ABytes[0] = StableAckFrame) and Assigned(FOnTrace);
  APrepared := AEntry;
  AAcquired := AEntry;
  AProcessed := AEntry;
  AHasCycles := False;
  if AProfileAck then
  begin
    APrepared := TStopwatch.GetTimeStamp;
    AHasCycles := QueryThreadCycleTime(GetCurrentThread, ACyclesStart);
  end;
{$ENDIF}
  case ABytes[0] of
    StableDataFrame:
      begin
        AStateLock := FReceiveStateLock;
        AHandleFrame := HandleData;
      end;
    StableAckFrame:
      begin
        AStateLock := FSendStateLock;
        AHandleFrame := HandleAck;
      end;
    StableProbeFrame:
      begin
        AStateLock := FReceiveStateLock;
        AHandleFrame := HandleProbe;
      end;
    StableCloseFrame:
      begin
        AStateLock := FReceiveStateLock;
        AHandleFrame := HandleClose;
      end;
    StableCloseAckFrame:
      begin
        AStateLock := FSendStateLock;
        AHandleFrame := HandleCloseAck;
      end;
  else
    Exit;
  end;
  ANotices.BeginScope;
  try
    // 保留锁：按帧类型只保护发送域 ACK 状态或接收域重组状态；不能丢弃已取出的包，完成协议更新后解锁派发通知。
{$IFDEF STABLE_LOOPBACK_TRACE}
    ALockStart := TStopwatch.GetTimeStamp;
{$ENDIF}
    AStateLock.Enter;
    try
{$IFDEF STABLE_ACK_PROFILE}
      if AProfileAck then
        AAcquired := TStopwatch.GetTimeStamp;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
      ALockAcquired := TStopwatch.GetTimeStamp;
{$ENDIF}
      if APeer.ResetPending then
        Exit;
      AHandleFrame(APeer, ABytes);
    finally
      AStateLock.Leave;
{$IFDEF STABLE_ACK_PROFILE}
      if AProfileAck then
        AProcessed := TStopwatch.GetTimeStamp;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
      ALockReleased := TStopwatch.GetTimeStamp;
{$ENDIF}
    end;
  finally
    try
      ANotices.Flush;
    finally
      ANotices.Release;
    end;
  end;
{$IFDEF STABLE_ACK_PROFILE}
  if AProfileAck then
  begin
    ADone := TStopwatch.GetTimeStamp;
    if ADone - AEntry >= TStopwatch.Frequency div 200 then
    begin
      if AHasCycles and QueryThreadCycleTime(GetCurrentThread, ACyclesEnd) then
        Dec(ACyclesEnd, ACyclesStart)
      else
        ACyclesEnd := 0;
      QueueTrace(APeer.Id, Format(
        'ack-slow-receive entry_qpc=%d prepared_qpc=%d acquired_qpc=%d processed_qpc=%d done_qpc=%d frequency=%d cpu_cycles=%d',
        [AEntry, APrepared, AAcquired, AProcessed, ADone, TStopwatch.Frequency,
         ACyclesEnd]));
    end;
  end;
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
  AFinished := TStopwatch.GetTimeStamp;
  if Assigned(FOnTrace) and
    (AFinished - ALockStart >= TStopwatch.Frequency div 500) then
  begin
    APacketNo := 0;
    if (ABytes[0] = StableDataFrame) and (Length(ABytes) >= SizeOf(ADataHeader)) then
    begin
      Move(ABytes[0], ADataHeader, SizeOf(ADataHeader));
      APacketNo := ADataHeader.PacketNo;
    end;
    QueueTrace(APeer.Id, Format(
      'engine-slow-receive kind=%d packet=%d start_qpc=%d acquired_qpc=%d released_qpc=%d end_qpc=%d',
      [ABytes[0], APacketNo, ALockStart, ALockAcquired, ALockReleased, AFinished]));
  end;
{$ENDIF}
end;

{ Purpose: Detect threshold losses. Usage: Scheduler after ACK progress.
  Method: Release in-flight credit before making the missing range eligible again. }
{作用：检查在途分片判丢。
 使用位置：发送调度前。
实现方法：三个合格新高号 ACK 触发 packet-threshold；一个合格新高号 ACK 且期限到达触发 time-threshold。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.Settle(APeer: TStablePeer; ANow: Int64);
var
  AIndex: Integer;
  AReason: string;
  ASentPacket: TStableSentPacket;
  AMessage: TStableMessage;
  AFragment: TStableFragment;
  AWindowBefore, AFlightBefore: Int64;
  ALossDeadline, AWakeLateness: Int64;
begin
  for AIndex := 0 to APeer.SentPackets.Count - 1 do
  begin
    ASentPacket := APeer.SentPackets[AIndex];
    if not ASentPacket.InFlight or (ASentPacket.PacketNo > APeer.LargestAck) then
      Continue;
    if ASentPacket.AckedHigherPackets < 3 then
    begin
      if (ASentPacket.AckedHigherPackets = 0) or
        (ANow - ASentPacket.SentAt < APeer.Recovery.LossDelay) then
        Continue;
    end;
    if ASentPacket.AckedHigherPackets >= 3 then
    begin
      AReason := 'packet-threshold';
    end
    else
    begin
      AReason := 'time-threshold';
    end;
    AWindowBefore := APeer.Congestion.Window;
    AFlightBefore := APeer.Congestion.InFlight;
    ALossDeadline := ASentPacket.SentAt + APeer.Recovery.LossDelay;
    if AReason = 'time-threshold' then
      AWakeLateness := Max(Int64(0), ANow - ALossDeadline)
    else
      AWakeLateness := -1;
    APeer.Congestion.Lost(ASentPacket.WireBytes, ASentPacket.SentAt, ANow);
    ASentPacket.InFlight := False;
    ASentPacket.Lost := True;
    Inc(APeer.Stats.Lost);
    AMessage := FindMessage(APeer, ASentPacket.ChannelId, ASentPacket.MessageNo);
    if (AMessage <> nil) and
      (ASentPacket.FragmentIndex >= 0) and
      (ASentPacket.FragmentIndex < Length(AMessage.Fragments)) then
    begin
      AFragment := AMessage.Fragments[ASentPacket.FragmentIndex];
      if ASentPacket.AckedHigherPackets >= 3 then
        AFragment.RetryCause := srcPacketThreshold
      else
        AFragment.RetryCause := srcTimeThreshold;
      AFragment.RetryAckRxId := APeer.AckReceiveNo;
      AFragment.RetryAckProgressNo := APeer.AckProgressNo;
      AFragment.RetryLargestAck := APeer.LargestAck;
      AFragment.RetryAckFingerprint := APeer.LastAckFingerprint;
      AFragment.InFlight := HasInFlightCopy(APeer, ASentPacket);
      AMessage.Fragments[ASentPacket.FragmentIndex] := AFragment;
      if not AFragment.Acked and not AFragment.InFlight then
        QueueFragment(APeer, AMessage, ASentPacket.FragmentIndex);
    end;
    if Assigned(FOnTrace) then
    begin
      QueueTrace(APeer.Id, Format(
        'loss reason=%s packet=%d attempt=%d largest=%d largest_at_send=%d acked_higher_after_send=%d higher_ack_pn_1=%d higher_ack_attempt_1=%d higher_ack_pn_2=%d higher_ack_attempt_2=%d higher_ack_pn_3=%d higher_ack_attempt_3=%d ack_progress_at_send=%d ack_progress_now=%d ack_rx_id=%d ack_fp=%s age_ms=%d loss_delay_ms=%d loss_deadline_tick=%d settle_tick=%d wake_lateness_ms=%d cwnd_before=%d cwnd_after=%d flight_before=%d flight_after=%d rtt_latest_ms=%d rtt_smoothed_ms=%d channel=%d message=%d fragment=%d',
        [AReason, ASentPacket.PacketNo, ASentPacket.AttemptNo,
         APeer.LargestAck, ASentPacket.LargestAckAtSend,
         ASentPacket.AckedHigherPackets,
         ASentPacket.AckedHigherPacketNo1,
         ASentPacket.AckedHigherAttemptNo1,
         ASentPacket.AckedHigherPacketNo2,
         ASentPacket.AckedHigherAttemptNo2,
         ASentPacket.AckedHigherPacketNo3,
         ASentPacket.AckedHigherAttemptNo3,
         ASentPacket.AckProgressAtSend, APeer.AckProgressNo,
         APeer.AckReceiveNo, AckFingerprintText(APeer.LastAckFingerprint),
         ANow - ASentPacket.SentAt, APeer.Recovery.LossDelay,
         ALossDeadline, ANow, AWakeLateness,
         AWindowBefore, APeer.Congestion.Window, AFlightBefore,
         APeer.Congestion.InFlight, APeer.Recovery.LatestRtt,
         APeer.Recovery.SmoothedRtt,
         ASentPacket.ChannelId, ASentPacket.MessageNo,
         ASentPacket.FragmentIndex]));
      if (AReason = 'packet-threshold') and
        ((ANow - ASentPacket.SentAt) < 2) then
      begin
        QueueTrace(APeer.Id, Format(
          'loss-fast-threshold packet=%d attempt=%d retry_no=%d now_tick=%d sent_tick=%d age_ms=%d loss_delay_ms=%d was_in_flight=1 packet_le_largest=%d packet_threshold_met=%d time_threshold_met=%d threshold_count=%d threshold_required=3 largest_ack=%d largest_ack_at_send=%d ack_progress_at_send=%d ack_progress_now=%d ack_rx_id=%d ack_fp=%s higher_pn_1=%d higher_attempt_1=%d higher_pn_2=%d higher_attempt_2=%d higher_pn_3=%d higher_attempt_3=%d cwnd_before=%d cwnd_after=%d flight_before=%d flight_after=%d wire_bytes=%d channel=%d message=%d fragment=%d',
          [ASentPacket.PacketNo, ASentPacket.AttemptNo,
           ASentPacket.Retries, ANow, ASentPacket.SentAt,
           ANow - ASentPacket.SentAt, APeer.Recovery.LossDelay,
           Ord(ASentPacket.PacketNo <= APeer.LargestAck),
           Ord(ASentPacket.AckedHigherPackets >= 3),
           Ord((ANow - ASentPacket.SentAt) >= APeer.Recovery.LossDelay),
           ASentPacket.AckedHigherPackets, APeer.LargestAck,
           ASentPacket.LargestAckAtSend,
           ASentPacket.AckProgressAtSend, APeer.AckProgressNo,
           APeer.AckReceiveNo, AckFingerprintText(APeer.LastAckFingerprint),
           ASentPacket.AckedHigherPacketNo1,
           ASentPacket.AckedHigherAttemptNo1,
           ASentPacket.AckedHigherPacketNo2,
           ASentPacket.AckedHigherAttemptNo2,
           ASentPacket.AckedHigherPacketNo3,
           ASentPacket.AckedHigherAttemptNo3,
           AWindowBefore, APeer.Congestion.Window, AFlightBefore,
           APeer.Congestion.InFlight, ASentPacket.WireBytes,
           ASentPacket.ChannelId, ASentPacket.MessageNo,
           ASentPacket.FragmentIndex]));
      end;
    end;
  end;
  CheckPersistentCongestion(APeer, ANow);
end;

{作用：处理超时探测发送。
 使用位置：恢复期限到达时。
实现方法：只为有当前 attempt 后新高号 ACK 证据的包安排 loss deadline；否则等待 PTO 并探测最旧在途分片。
 写入时间：2026-11-19 14:20。}
function TStableReliableEngine.SendProbe(APeer: TStablePeer; ANow: Int64): Boolean;
var
  AMessage: TStableMessage;
  ASentPacket, ASelected: TStableSentPacket;
  ASelectedIndex: Integer;
  ALossAt, AProbeAt, AProbeDelay, AProbeLate, AQpcNow: Int64;
begin
  Result := False;
  if APeer.Congestion.InFlight = 0 then
    Exit;
  AProbeDelay := APeer.Recovery.ProbeDelay(PTO_MARGIN_MS);
  AProbeAt := APeer.PtoBase + AProbeDelay;
  ALossAt := High(Int64);
  ASelected := nil;
  for ASentPacket in APeer.SentPackets do
    if ASentPacket.InFlight then
    begin
      if (ASentPacket.PacketNo <= APeer.LargestAck) and
        (ASentPacket.AckedHigherPackets > 0) then
        ALossAt := Min(ALossAt,
          ASentPacket.SentAt + APeer.Recovery.LossDelay);
      if (ASelected = nil) or (ASentPacket.PacketNo < ASelected.PacketNo) then
      begin
        ASelected := ASentPacket;
      end;
    end;
  if ASelected = nil then
    Exit;
  if ALossAt <> High(Int64) then
  begin
    ScheduleWake(ALossAt);
    Exit;
  end;
  if ANow < AProbeAt then
  begin
    ScheduleWake(AProbeAt);
    Exit;
  end;
  AMessage := FindMessage(APeer, ASelected.ChannelId, ASelected.MessageNo);
  if (AMessage = nil) or (ASelected.FragmentIndex < 0) or
    (ASelected.FragmentIndex >= Length(AMessage.Fragments)) then
    Exit;
  ASelectedIndex := ASelected.FragmentIndex;
  if not APeer.Recovery.Ready(APeer.Congestion.Window,
    APeer.Congestion.DatagramSize) then
  begin
    SchedulePacingWake(APeer.Recovery.NextSendStamp);
    Exit;
  end;
  APeer.Recovery.OnProbe;
  APeer.LastPto := ANow;
  AQpcNow := APeer.Recovery.LastProbeStamp;
{$IFDEF STABLE_PTO_PATH_PROFILE}
  RecordPtoStage(ptsProbe, ASelected.PacketNo, AQpcNow);
{$ENDIF}
  AProbeLate := Max(Int64(0), ANow - AProbeAt);
  if Assigned(FOnTrace) then
    QueueTrace(APeer.Id, Format(
      'pto packet=%d retry=%d attempt=%d channel=%d message=%d fragment=%d now_tick=%d now_qpc=%d pto_base_tick=%d pto_deadline_tick=%d deadline_lateness_ms=%d delay_ms=%d rtt_latest_ms=%d rtt_smoothed_ms=%d rttvar_ms=%d ack_delay_ms=%d backoff=%d consecutive=%d ack_rx_id=%d ack_progress_id=%d largest_ack=%d last_ack_fp=%s selected_attempt=%d selected_sent_tick=%d selected_age_ms=%d flight=%d',
      [ASelected.PacketNo, ASelected.Retries + 1, APeer.LastAttempt + 1,
       ASelected.ChannelId, ASelected.MessageNo, ASelected.FragmentIndex,
       ANow, AQpcNow, APeer.PtoBase, AProbeAt, AProbeLate,
       AProbeDelay, APeer.Recovery.LatestRtt,
       APeer.Recovery.SmoothedRtt, APeer.Recovery.RttVariation,
       StableAckDelay, APeer.Recovery.ProbeCount - 1,
       APeer.Recovery.ProbeCount, APeer.AckReceiveNo,
       APeer.AckProgressNo, APeer.LargestAck,
       AckFingerprintText(APeer.LastAckFingerprint), ASelected.AttemptNo,
       ASelected.SentAt, ANow - ASelected.SentAt,
       APeer.Congestion.InFlight]));
  SendFragment(APeer, AMessage, ASelectedIndex, ANow, True);
  Result := True;
end;

{ Purpose: Send at most one data frame. Usage: The current peer's scheduler turn.
  Method: Rotate messages and fragments, using PTO for outstanding tail packets. }
{作用：选择下一片可发数据。
 使用位置：发送轮转时。
 实现方法：考虑拥塞窗口、节奏和消息游标。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.SendNext(APeer: TStablePeer; ANow: Int64): Boolean;
{$IF DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
const
{$IFDEF STABLE_UDP_SEND_PROFILE}
  TRACE_DATA_GAP_MS = 2;
{$ELSE}
  TRACE_DATA_GAP_MS = 5;
{$ENDIF}
{$IFEND}
var
  AIndex: Integer;
  AMessage: TStableMessage;
  AFragment: TStableFragment;
  APending: TStablePendingFragment;
  AFlight, AWindow, APacing: Boolean;
  AWait: string;
  ADeadline: Int64;
{$IF DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
  ASelectedQpc: Int64;
{$IFEND}
begin
  Result := False;
  ADeadline := High(Int64);
  AFlight := APeer.Congestion.InFlight > 0;
  if not AFlight and (APeer.Outgoing.Count = 0) and
    (APeer.PendingFragments.Count = 0) then
  begin
    if Assigned(FOnTrace) then
      LogSchedule(APeer, ANow, -1, 'window=0 pacing=0 waiting_ack=0 messages=0');
    Exit;
  end;
  AWindow := False;
  APacing := False;
  while APeer.PendingFragments.Count > 0 do
  begin
    APending := APeer.PendingFragments.Peek;
    AMessage := FindMessage(APeer, APending.ChannelId, APending.MessageNo);
    if (AMessage = nil) or
      (APending.FragmentIndex < 0) or
      (APending.FragmentIndex >= Length(AMessage.Fragments)) then
    begin
      APeer.PendingFragments.Dequeue;
      Dec(APeer.PendingFragmentCount);
      Dec(APeer.PendingFragmentBytes, APending.FragmentBytes);
      Continue;
    end;
    AIndex := APending.FragmentIndex;
    AFragment := AMessage.Fragments[AIndex];
    if not AFragment.Queued or AFragment.Acked or AFragment.InFlight then
    begin
      APeer.PendingFragments.Dequeue;
      Dec(APeer.PendingFragmentCount);
      Dec(APeer.PendingFragmentBytes, APending.FragmentBytes);
      if AFragment.Queued then
      begin
        AFragment.Queued := False;
        AMessage.Fragments[AIndex] := AFragment;
      end;
      Continue;
    end;
    if not APeer.Congestion.CanSend(AFragment.Count +
      SizeOf(TStableDataHeader) + APeer.HeaderOverhead) then
    begin
      Inc(APeer.WindowBlockedTurns);
      AWindow := True;
      Break;
    end;
    if not APeer.Recovery.Ready(APeer.Congestion.Window,
      APeer.Congestion.DatagramSize) then
    begin
      Inc(APeer.PacingBlockedTurns);
      APacing := True;
      ADeadline := Min(ADeadline, APeer.Recovery.NextSend);
      SchedulePacingWake(APeer.Recovery.NextSendStamp);
      Break;
    end;
    if (AFragment.PacketNo = 0) and
      (APeer.LastPacket >= StableMaxNumber) then
    begin
      APeer.ResetPending := True;
      FNextWake := ANow;
      Exit;
    end;
    if (AFragment.PacketNo = 0) and
      (APeer.LastPacket - APeer.RemoteAckThrough >= StablePacketSpan) then
      Break;

    APeer.PendingFragments.Dequeue;
    Dec(APeer.PendingFragmentCount);
    Dec(APeer.PendingFragmentBytes, APending.FragmentBytes);
    AFragment.Queued := False;
    AMessage.Fragments[AIndex] := AFragment;
{$IF DEFINED(STABLE_ACK_PROFILE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
    if Assigned(FOnTrace) and (AFragment.PacketNo = 0) then
    begin
      ASelectedQpc := TStopwatch.GetTimeStamp;
      if (APeer.LastFirstSendQpc > 0) and
        (ASelectedQpc - APeer.LastFirstSendQpc >=
          TStopwatch.Frequency * TRACE_DATA_GAP_MS div 1000) then
        QueueTrace(APeer.Id, Format(
          'data-submit-gap packet=%d channel=%d message=%d previous_qpc=%d queued_qpc=%d selected_qpc=%d ' +
          'frequency=%d previous_source_fragments=%d previous_pending_fragments=%d window_blocks=%d pacing_blocks=%d thread_id=%d',
          [APeer.LastPacket + 1, AMessage.ChannelId, AMessage.Number,
           APeer.LastFirstSendQpc, APending.QueuedQpc, ASelectedQpc,
           TStopwatch.Frequency, APeer.LastFirstSendSourceFragments,
           APeer.LastFirstSendPendingFragments,
           APeer.WindowBlockedTurns - APeer.LastFirstSendWindowBlocks,
           APeer.PacingBlockedTurns - APeer.LastFirstSendPacingBlocks, GetCurrentThreadId]));
      APeer.LastFirstSendQpc := ASelectedQpc;
      APeer.LastFirstSendSourceFragments := APeer.SourceFragmentCount;
      APeer.LastFirstSendPendingFragments := APeer.PendingFragmentCount;
      APeer.LastFirstSendWindowBlocks := APeer.WindowBlockedTurns;
      APeer.LastFirstSendPacingBlocks := APeer.PacingBlockedTurns;
    end;
{$IFEND}
    SendFragment(APeer, AMessage, AIndex, ANow, False);
    if Assigned(FOnTrace) and (ANow - APeer.LogWaitAt >= 100) then
      APeer.LogWait := '';
    Exit(True);
  end;
  if Assigned(FOnTrace) then
  begin
    AWait := Format('window=%d pacing=%d waiting_ack=%d messages=%d',
      [Ord(AWindow), Ord(APacing), Ord(AFlight), APeer.Outgoing.Count]);
    if ADeadline = High(Int64) then
      ADeadline := -1;
    LogSchedule(APeer, ANow, ADeadline, AWait);
  end;
end;

{ Purpose: Capture a scheduling transition. Usage: An unsuccessful send turn.
  Method: Retain eligibility and deadline without repeating an unchanged state. }
{作用：记录发送调度现场。
 使用位置：启用异常日志时。
 实现方法：保存等待原因和期限。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.LogSchedule(APeer: TStablePeer; ANow, ADeadline: Int64;
  const AWait: string);
begin
  if AWait = APeer.LogWait then
    Exit;
  if (APeer.LogWait <> '') and (ANow - APeer.LogWaitAt < 100) then
    Exit;
  APeer.LogWait := AWait;
  APeer.LogWaitAt := ANow;
  QueueTrace(APeer.Id, Format('schedule %s pump_ms=%d deadline_ms=%d cwnd=%d flight=%d',
    [AWait, ANow, ADeadline, APeer.Congestion.Window, APeer.Congestion.InFlight]));
end;

{ Purpose: Retain a rate sample. Usage: Each peer scheduling round.
  Method: Sample independent deltas and the worst observed Pump interval. }
{作用：汇总 Peer 传输指标。
 使用位置：启用异常日志时。
 实现方法：采集速率和恢复状态。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.LogSummary(APeer: TStablePeer; ANow: Int64);
var
  AElapsed: Int64;
  ACurrent, APrevious: TStableStats;
  AAckAge, ASendAge: Int64;
begin
  // 调用方已持发送状态锁；仅生成汇总时再读取接收域。
  APeer.LogPumpGap := Max(APeer.LogPumpGap, ANow - APeer.LogPumpAt);
  APeer.LogPumpAt := ANow;
  AElapsed := ANow - APeer.LogAt;
  if AElapsed < 1000 then
    Exit;
  // 保留锁：DATA 重组、延迟 ACK 和统计并发访问接收水位/通道/重组状态；维护关联状态一致，业务回调在锁外。
  if not FReceiveStateLock.TryEnter then
    Exit;
  try
    ACurrent := APeer.Stats;
    APrevious := APeer.LogStats;
    if APeer.LogAckAt = 0 then
      AAckAge := -1
    else
      AAckAge := ANow - APeer.LogAckAt;
    if APeer.LogSendAt = 0 then
      ASendAge := -1
    else
      ASendAge := ANow - APeer.LogSendAt;
    QueueTrace(APeer.Id, Format(
      'summary interval_ms=%d send_Bps=%d delivered_Bps=%d data=%d packet_ack=%d loss=%d spurious_loss=%d retransmit=%d pto=%d rtt_ms=%d cwnd=%d flight=%d queued=%d ack_through=%d largest_ack=%d ack_history_pruned=%d largest_received=%d receive_through=%d assembled_through=%d receive_buffer_bytes=%d packet_span=%d ack_ranges=%d ack_range_drops=%d ack_ranges_omitted=%d ack_frames_sent=%d ack_ranges_sent=%d ack_ranges_per_frame=%d ack_frames_rx=%d ack_no_new_packet=%d duplicate_ack=%d duplicate_ack_exact=%d duplicate_data=%d pending_ack_packets=%d ack_by_packet_threshold=%d ack_by_delay=%d ack_immediate_ooo=%d ack_immediate_gap_filled=%d ' +
      'ack_immediate_duplicate_data=%d ack_immediate_delivery=%d ack_immediate_control=%d pacing_rate_Bps=%d pacing_bucket_bytes=%d pacing_burst_bytes=%d pacing_blocked=%d window_blocked=%d recovery_epoch_ms=%d persistent_congestion=%d packet_history=%d source_fragments=%d source_bytes=%d pending_fragments=%d pending_bytes=%d feeder_empty_with_source=%d max_pump_gap_ms=%d ack_age_ms=%d data_age_ms=%d %s',
      [AElapsed, (Int64(APeer.WireBytes) - APeer.LogWire) * 1000 div AElapsed,
       (Int64(APeer.DeliveredBytes) - APeer.LogDelivered) * 1000 div AElapsed,
       ACurrent.Sent - APrevious.Sent, ACurrent.Acknowledged - APrevious.Acknowledged,
       ACurrent.Lost - APrevious.Lost, APeer.SpuriousLosses,
       ACurrent.Retransmitted - APrevious.Retransmitted,
       ACurrent.Probes - APrevious.Probes, APeer.Recovery.SmoothedRtt,
       APeer.Congestion.Window, APeer.Congestion.InFlight, APeer.QueuedBytes,
       APeer.RemoteAckThrough, APeer.LargestAck, APeer.AckedHistoryPruned,
       APeer.LargestReceived, APeer.ReceivedThrough, APeer.AssembledThrough,
       APeer.PendingReceiveBytes, APeer.LastPacket - APeer.LargestAck,
       APeer.ReceivedRanges.Count, APeer.ReceivedRangeDrops,
       APeer.AckRangesOmitted,
       APeer.AckFramesSent, APeer.AckRangesSent, APeer.LastAckRangeCount,
       APeer.AckFramesReceived, APeer.AckFramesWithoutNewPacket,
       APeer.DuplicateAckFrames, APeer.ExactDuplicateAckFrames,
       APeer.DuplicateDataPackets,
       APeer.PendingAckPackets, APeer.AckByPacketThreshold,
       APeer.AckByDelay, APeer.AckImmediateOutOfOrder,
       APeer.AckImmediateGapFilled, APeer.AckImmediateDuplicateData,
       APeer.AckImmediateDeliveryProgress, APeer.AckImmediateControl,
       APeer.Recovery.PacingRateBytesPerSecond, APeer.Recovery.BucketBytes,
       APeer.Recovery.BurstBytes, APeer.PacingBlockedTurns,
       APeer.WindowBlockedTurns, APeer.Congestion.RecoveryStart,
       APeer.PersistentCongestionEvents, APeer.SentPackets.Count,
       APeer.SourceFragmentCount, APeer.SourceFragmentBytes,
       APeer.PendingFragmentCount, APeer.PendingFragmentBytes,
       APeer.FeederEmptyWithSource, APeer.LogPumpGap, AAckAge, ASendAge,
       APeer.LogWait]));
    APeer.LogAt := ANow;
    APeer.LogStats := ACurrent;
    APeer.LogWire := APeer.WireBytes;
    APeer.LogDelivered := APeer.DeliveredBytes;
    APeer.LogPumpGap := 0;
  finally
    FReceiveStateLock.Leave;
  end;
end;

{ Purpose: Advance one scheduling round. Usage: Communications worker.
  Method: Detect losses, enforce channel progress and give each peer one send turn. }
{作用：推进本连接的可靠传输调度。
 使用位置：通讯线程循环中。
 实现方法：逐次锁定发送数据域填充分片，传输阶段分别处理发送和接收状态。
 写入时间：2026-11-18 13:46（补注）。}
procedure TStableReliableEngine.Pump;
var
  ALeases: TArray<IStableEnginePeer>;
  ALease: IStableEnginePeer;
  AProgress: Boolean;
begin
  ALeases := PeerSnapshot;
  repeat
    AProgress := False;
    for ALease in ALeases do
      if StageNextFragment(ALease.State.Id) then
        AProgress := True;
  until not AProgress;
  PumpTransport;
end;

{作用：仅驱动已排队分片的可靠传输状态。
 使用位置：Connection 发送阶段从待发分片缓冲读取时。
 实现方法：取得唯一 Peer 的接口租约，分别同步发送与 ACK 状态，锁外输出帧及通知。
 写入时间：2026-11-19 12:00。}
procedure TStableReliableEngine.PumpTransport;
var
  ANow: Int64;
  ALease: IStableEnginePeer;
  APeer: TStablePeer;
  ANotices: TStableEngineNoticeScope;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, ASettled, AAcksDone, AFinished: Int64;
  AEntry, AGateDone, APoolDone, ACycleDone, AReady: Int64;
  AWorkDone, ANotifyDone, AExit, ALeaseDone: Int64;
  ANoteCount, APoolCount, APeerCount: Integer;
  AStartCycles, AEndCycles: UInt64;
  AHasCycles: Boolean;
{$ENDIF}
begin
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEntry := TStopwatch.GetTimeStamp;
{$ENDIF}
  // 保留非阻塞调度门闩：并发或回调重入时跳过本轮，避免两个调度者重复推进同一状态。
  if TInterlocked.CompareExchange(FPumpActive, 1, 0) <> 0 then
    Exit;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AGateDone := TStopwatch.GetTimeStamp;
  APoolCount := ReadRetainedPoolCount;
  APoolDone := TStopwatch.GetTimeStamp;
  AHasCycles := QueryThreadCycleTime(GetCurrentThread, AStartCycles);
  ACycleDone := TStopwatch.GetTimeStamp;
  ANoteCount := 0;
{$ENDIF}
  ANotices.BeginScope;
  try
    try
      ANow := FClock();
      // PeerReady 只发布本引擎的唯一 Peer。读数量和取得强引用必须与摘除互斥。
      FPeers.Lock;
      try
        if FPeers.Count <> 0 then
          ALease := FPeers[0] as IStableEnginePeer;
      finally
        FPeers.Unlock;
      end;
      FNextWake := High(Int64);
      TInterlocked.Exchange(FPacingWakeStamp, High(Int64));
{$IFDEF STABLE_LOOPBACK_TRACE}
      AReady := TStopwatch.GetTimeStamp;
{$ENDIF}
      if Assigned(ALease) then
      begin
        APeer := ALease.State;
{$IFDEF STABLE_LOOPBACK_TRACE}
        AStart := TStopwatch.GetTimeStamp;
{$ENDIF}
        SettlePendingPackets(APeer, ANow);
{$IFDEF STABLE_LOOPBACK_TRACE}
        ASettled := TStopwatch.GetTimeStamp;
{$ENDIF}
        SendDueAcks(APeer, ANow);
{$IFDEF STABLE_LOOPBACK_TRACE}
        AAcksDone := TStopwatch.GetTimeStamp;
{$ENDIF}
        PumpPendingPackets(APeer, ANow);
{$IFDEF STABLE_LOOPBACK_TRACE}
        AFinished := TStopwatch.GetTimeStamp;
        if Assigned(FOnTrace) and
          (AFinished - AStart >= TStopwatch.Frequency div 500) then
          QueueTrace(APeer.Id, Format(
            'engine-slow-pump start_qpc=%d settled_qpc=%d acks_end_qpc=%d end_qpc=%d',
            [AStart, ASettled, AAcksDone, AFinished]));
{$ENDIF}
      end;
{$IFDEF STABLE_LOOPBACK_TRACE}
      AWorkDone := TStopwatch.GetTimeStamp;
{$ENDIF}
    finally
      TInterlocked.Exchange(FPumpActive, 0);
    end;
  finally
    try
{$IFDEF STABLE_LOOPBACK_TRACE}
      if Assigned(ANotices.FItems) then
        ANoteCount := ANotices.FItems.Count;
{$ENDIF}
      ANotices.Flush;
{$IFDEF STABLE_LOOPBACK_TRACE}
      ANotifyDone := TStopwatch.GetTimeStamp;
{$ENDIF}
    finally
      ANotices.Release;
    end;
  end;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AExit := TStopwatch.GetTimeStamp;
  APeerCount := Ord(Assigned(ALease));
  // 追踪版显式释放本轮租约，将其耗时计入轮次。
  ALease := nil;
  ALeaseDone := TStopwatch.GetTimeStamp;
  if Assigned(FOnTrace) and (ALeaseDone - AEntry >= TStopwatch.Frequency div 500) then
  begin
    AHasCycles := AHasCycles and QueryThreadCycleTime(GetCurrentThread, AEndCycles);
    if not AHasCycles then
    begin
      AStartCycles := 0;
      AEndCycles := 0;
    end;
    QueueTrace('', Format(
      'engine-slow-envelope start_qpc=%d gate_end_qpc=%d pool_end_qpc=%d cycle_end_qpc=%d ready_qpc=%d work_end_qpc=%d notify_end_qpc=%d end_qpc=%d lease_end_qpc=%d cycles_valid=%d cycles=%d peers=%d notices=%d pool_count_start=%d pool_count_end=%d',
      [AEntry, AGateDone, APoolDone, ACycleDone, AReady, AWorkDone,
       ANotifyDone, AExit, ALeaseDone, Ord(AHasCycles), AEndCycles - AStartCycles,
       APeerCount, ANoteCount, APoolCount, ReadRetainedPoolCount]));
  end;
{$ENDIF}
end;

{ Purpose: Collect Stable metrics. Usage: On the communications owner.
  Method: Compute rates over elapsed time and return independent value records. }
{作用：生成 Stable 指标快照。
 使用位置：通讯线程向界面取数时。
 实现方法：按发送域再接收域顺序取锁，更新采样并返回独立记录。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.Snapshot: TArray<TStableStats>;
var
  APeer: TStablePeer;
  AIndex: Integer;
  ANow, AElapsed: Int64;
  ALeases: TArray<IStableEnginePeer>;
begin
  // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
  FSendStateLock.Enter;
  try
    // 保留锁：DATA 重组、延迟 ACK 和统计并发访问接收水位/通道/重组状态；维护关联状态一致，业务回调在锁外。
    FReceiveStateLock.Enter;
    try
      ANow := FClock();
      ALeases := PeerSnapshot;
      SetLength(Result, Length(ALeases));
      for AIndex := 0 to High(ALeases) do
      begin
        APeer := ALeases[AIndex].State;
        AElapsed := ANow - APeer.RateAt;
        if AElapsed >= 1000 then
        begin
          APeer.Stats.WireBytesPerSecond := Round((APeer.WireBytes - APeer.LastWireBytes) *
            (1000.0 / AElapsed));
          APeer.Stats.DeliveredBytesPerSecond :=
            Round((APeer.DeliveredBytes - APeer.LastDeliveredBytes) * (1000.0 / AElapsed));
          APeer.LastWireBytes := APeer.WireBytes;
          APeer.LastDeliveredBytes := APeer.DeliveredBytes;
          APeer.RateAt := ANow;
        end;
        APeer.Stats.PeerId := APeer.Id;
        APeer.Stats.RttMs := APeer.Recovery.SmoothedRtt;
        APeer.Stats.AckThrough := APeer.RemoteAckThrough;
        APeer.Stats.LargestAck := APeer.LargestAck;
        APeer.Stats.AckedHistoryPruned := APeer.AckedHistoryPruned;
        APeer.Stats.LargestReceived := APeer.LargestReceived;
        APeer.Stats.ReceiveThrough := APeer.ReceivedThrough;
        APeer.Stats.AssembledThrough := APeer.AssembledThrough;
        APeer.Stats.ReceiveBufferBytes := APeer.PendingReceiveBytes;
        APeer.Stats.PacketNumberSpan := APeer.LastPacket - APeer.RemoteAckThrough;
        APeer.Stats.ReceivedRangeCount := APeer.ReceivedRanges.Count;
        APeer.Stats.ReceivedRangeDrops := APeer.ReceivedRangeDrops;
        APeer.Stats.AckRangesOmitted := APeer.AckRangesOmitted;
        APeer.Stats.AckFramesSent := APeer.AckFramesSent;
        APeer.Stats.AckRangesSent := APeer.AckRangesSent;
        APeer.Stats.LastAckRangeCount := APeer.LastAckRangeCount;
        APeer.Stats.PendingAckPackets := APeer.PendingAckPackets;
        APeer.Stats.DuplicateDataPackets := APeer.DuplicateDataPackets;
        APeer.Stats.AckFramesReceived := APeer.AckFramesReceived;
        APeer.Stats.AckFramesWithoutNewPacket := APeer.AckFramesWithoutNewPacket;
        APeer.Stats.DuplicateAckFrames := APeer.DuplicateAckFrames;
        APeer.Stats.ExactDuplicateAckFrames := APeer.ExactDuplicateAckFrames;
        APeer.Stats.AckByPacketThreshold := APeer.AckByPacketThreshold;
        APeer.Stats.AckByDelay := APeer.AckByDelay;
        APeer.Stats.AckImmediateOutOfOrder := APeer.AckImmediateOutOfOrder;
        APeer.Stats.AckImmediateGapFilled := APeer.AckImmediateGapFilled;
        APeer.Stats.AckImmediateDuplicateData := APeer.AckImmediateDuplicateData;
        APeer.Stats.AckImmediateDeliveryProgress :=
          APeer.AckImmediateDeliveryProgress;
        APeer.Stats.AckImmediateControl := APeer.AckImmediateControl;
        APeer.Stats.SpuriousLosses := APeer.SpuriousLosses;
        APeer.Stats.WindowBytes := APeer.Congestion.Window;
        APeer.Stats.InFlightBytes := APeer.Congestion.InFlight;
        APeer.Stats.QueuedBytes := APeer.QueuedBytes;
        APeer.Stats.SourceFragmentCount := APeer.SourceFragmentCount;
        APeer.Stats.SourceFragmentBytes := APeer.SourceFragmentBytes;
        APeer.Stats.PendingFragmentCount := APeer.PendingFragmentCount;
        APeer.Stats.PendingFragmentBytes := APeer.PendingFragmentBytes;
        APeer.Stats.FeederEmptyWithSource := APeer.FeederEmptyWithSource;
        APeer.Recovery.UpdatePacer(APeer.Congestion.Window,
          APeer.Congestion.DatagramSize);
        APeer.Stats.PacingRateBps := APeer.Recovery.PacingRateBytesPerSecond;
        APeer.Stats.PacingBucketBytes := APeer.Recovery.BucketBytes;
        APeer.Stats.PacingBurstBytes := APeer.Recovery.BurstBytes;
        APeer.Stats.RecoveryEpoch := APeer.Congestion.RecoveryStart;
        APeer.Stats.PacingBlockedTurns := APeer.PacingBlockedTurns;
        APeer.Stats.WindowBlockedTurns := APeer.WindowBlockedTurns;
        APeer.Stats.PersistentCongestionEvents := APeer.PersistentCongestionEvents;
        APeer.Stats.SentPacketHistoryCount := APeer.SentPackets.Count;
        Result[AIndex] := APeer.Stats;
      end;
    finally
      FReceiveStateLock.Leave;
    end;
  finally
    FSendStateLock.Leave;
  end;
end;

{ Purpose: Bound the owner thread's wait by pacing and recovery deadlines.
  Usage: After a scheduling round. Method: An emitted packet permits a new turn. }
{作用：取得下次调度等待时长。
 使用位置：发送线程等待前。
 实现方法：合并毫秒协议期限、QPC pacing 剩余时间及调用方上限。
 写入时间：2026-11-18 13:46（补注）。}
function TStableReliableEngine.WaitTime(AMaximum: Cardinal): Cardinal;
var
  APacingStamp: Int64;
begin
  Result := Cardinal(Min(Int64(AMaximum), Max(Int64(0), FNextWake - FClock())));
  if Result = 0 then
    Exit;
  APacingStamp := TInterlocked.Read(FPacingWakeStamp);
  if APacingStamp <> High(Int64) then
    Result := TStableRecovery.PacingWaitTime(APacingStamp,
      TStopwatch.GetTimeStamp, Result);
end;

{作用：取得可靠代次列表的强引用快照。
 使用位置：发送轮次与统计查询。
 实现方法：列表锁内仅复制接口，协议处理在列表锁外执行。
 写入时间：2026-11-20 13:17。}
function TStableReliableEngine.PeerSnapshot: TArray<IStableEnginePeer>;
var
  AIndex: Integer;
begin
  // 保留锁：代次可能并发摘除；遍历或复制完整成员快照时维持索引与接口租约一致，协议处理在锁外。
  FPeers.Lock;
  try
    SetLength(Result, FPeers.Count);
    for AIndex := 0 to FPeers.Count - 1 do
      Result[AIndex] := FPeers[AIndex] as IStableEnginePeer;
  finally
    FPeers.Unlock;
  end;
end;

{作用：保护通道字典的查找和创建。
 使用位置：可靠引擎内部同步。
 实现方法：直接调用 Peer 的公开方法，由 Peer 自己保护通道字典；代次租约维持生命期。
 写入时间：2026-11-20 13:17。}
function TStableReliableEngine.FindChannel(APeer: TStablePeer; AId: UInt64;
  ACreate: Boolean): TStableChannel;
begin
  Result := APeer.FindChannel(AId, ACreate);
end;

{作用：原子读取调度期限。
 使用位置：可靠引擎内部同步。
 实现方法：跨发送和接收数据域读取六十四位期限。
 写入时间：2026-11-20 13:17。}
function TStableReliableEngine.GetNextWake: Int64;
begin
  Result := TInterlocked.Read(FNextWakeValue);
end;

{作用：原子发布调度期限。
 使用位置：可靠引擎内部同步。
 实现方法：避免六十四位期限的撕裂读写。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.SetNextWake(AValue: Int64);
begin
  TInterlocked.Exchange(FNextWakeValue, AValue);
end;

{作用：原子保留更早的调度期限。
 使用位置：发送调度和延迟 ACK 共同缩短等待期限时。
 实现方法：比较交换循环，避免两个数据域的最小期限更新互相覆盖。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.ScheduleWake(AValue: Int64);
var
  APrevious: Int64;
begin
  repeat
    APrevious := TInterlocked.Read(FNextWakeValue);
    if APrevious <= AValue then
      Exit;
  until TInterlocked.CompareExchange(FNextWakeValue, AValue, APrevious) = APrevious;
end;

{作用：保留本轮最早的 pacing 期限。
 使用位置：DATA 或 PTO 探测被 pacing 阻塞时。
 实现方法：由独占发送轮次的线程更新，原子发布供等待查询读取。
 写入时间：2026-12-17 21:26。}
procedure TStableReliableEngine.SchedulePacingWake(AStamp: Int64);
begin
  TInterlocked.Exchange(FPacingWakeStamp,
    Min(TInterlocked.Read(FPacingWakeStamp), AStamp));
end;

{作用：保存锁外输出或通知所需的值快照。
 使用位置：协议处理产生输出时。
 实现方法：捕获参数和回调，在本轮所有数据锁释放后执行。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.SubmitFrame(const AData: ICommData);
var
  APin: ICommSender;
begin
  APin := FSendOutPin;
  {作用：派发已保存的输出或通知快照。
   使用位置：本轮数据处理完成、数据锁释放之后。
   实现方法：仅使用捕获的参数和接口，不访问可变协议对象。
   写入时间：2026-11-20 13:58。}
  QueueEngineNotice(
    procedure
    begin
      APin.Send(AData);
    end);
end;

{作用：保存锁外输出或通知所需的值快照。
 使用位置：协议处理产生输出时。
 实现方法：捕获参数和回调，在本轮所有数据锁释放后执行。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.QueueTrace(const APeer, ALine: string);
var
  AHandler: TStableTraceEvent;
begin
  AHandler := FOnTrace;
  {作用：派发已保存的输出或通知快照。
   使用位置：本轮数据处理完成、数据锁释放之后。
   实现方法：仅使用捕获的参数和接口，不访问可变协议对象。
   写入时间：2026-11-20 13:58。}
  QueueEngineNotice(
    procedure
    begin
      AHandler(APeer, ALine);
    end);
end;

{作用：保存锁外输出或通知所需的值快照。
 使用位置：协议处理产生输出时。
 实现方法：捕获参数和回调，在本轮所有数据锁释放后执行。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.QueueDelivery(const AData: ICommData; AOffset: Integer);
var
  AHandler: TStableDeliveryEvent;
begin
  AHandler := FOnDelivery;
  {作用：派发已保存的输出或通知快照。
   使用位置：本轮数据处理完成、数据锁释放之后。
   实现方法：仅使用捕获的参数和接口，不访问可变协议对象。
   写入时间：2026-11-20 13:58。}
  QueueEngineNotice(
    procedure
    begin
      AHandler(AData, AOffset);
    end);
end;

{作用：保存锁外输出或通知所需的值快照。
 使用位置：协议处理产生输出时。
 实现方法：捕获参数和回调，在本轮所有数据锁释放后执行。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.QueueSendResult(const APeer: string; AChannel, AMessage: UInt64;
  AOutcome: TStableSendOutcome; const AData: ICommData);
var
  AHandler: TStableSendEvent;
begin
  AHandler := FOnSendResult;
  {作用：派发已保存的输出或通知快照。
   使用位置：本轮数据处理完成、数据锁释放之后。
   实现方法：仅使用捕获的参数和接口，不访问可变协议对象。
   写入时间：2026-11-20 13:58。}
  QueueEngineNotice(
    procedure
    begin
      AHandler(APeer, AChannel, AMessage, AOutcome, AData);
    end);
end;

{作用：保存锁外输出或通知所需的值快照。
 使用位置：协议处理产生输出时。
 实现方法：捕获参数和回调，在本轮所有数据锁释放后执行。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.QueuePeerClosed(const APeer: string);
var
  AHandler: TStablePeerEvent;
begin
  AHandler := FOnPeerClosed;
  {作用：派发已保存的输出或通知快照。
   使用位置：本轮数据处理完成、数据锁释放之后。
   实现方法：仅使用捕获的参数和接口，不访问可变协议对象。
   写入时间：2026-11-20 13:58。}
  QueueEngineNotice(
    procedure
    begin
      AHandler(APeer);
    end);
end;

{作用：保存锁外输出或通知所需的值快照。
 使用位置：协议处理产生输出时。
 实现方法：捕获参数和回调，在本轮所有数据锁释放后执行。
 写入时间：2026-11-20 13:17。}
procedure TStableReliableEngine.QueueDataSent(const APeer, ATag: string; ABytes: Integer);
var
  AHandler: TStableDataSentEvent;
begin
  AHandler := FOnDataSent;
  {作用：派发已保存的输出或通知快照。
   使用位置：本轮数据处理完成、数据锁释放之后。
   实现方法：仅使用捕获的参数和接口，不访问可变协议对象。
   写入时间：2026-11-20 13:58。}
  QueueEngineNotice(
    procedure
    begin
      AHandler(APeer, ATag, ABytes);
    end);
end;

{作用：尝试处理本数据域的当前任务。
 使用位置：可靠引擎发送轮次。
 实现方法：数据锁暂不可取得则跳过并安排后续检查，不阻塞其他任务。
 写入时间：2026-11-20 13:40。}
procedure TStableReliableEngine.SettlePendingPackets(APeer: TStablePeer; ANow: Int64);
begin
  // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
  if not FSendStateLock.TryEnter then
  begin
{$IFDEF STABLE_LOOPBACK_TRACE}
    if Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format('lock-skip operation=SettlePendingPackets domain=send qpc=%d',
        [TStopwatch.GetTimeStamp]));
{$ENDIF}
    ScheduleWake(ANow + 1);
    Exit;
  end;
  try
    if APeer.ResetPending then
      Exit;
    if (APeer.PendingFragmentCount = 0) and
      (APeer.SourceFragmentCount > 0) then
      Inc(APeer.FeederEmptyWithSource);
    Settle(APeer, ANow);
  finally
    FSendStateLock.Leave;
  end;
end;

{作用：尝试处理本数据域的当前任务。
 使用位置：可靠引擎发送轮次。
 实现方法：数据锁暂不可取得则跳过并安排后续检查，不阻塞其他任务。
 写入时间：2026-11-20 13:40。}
procedure TStableReliableEngine.SendDueAcks(APeer: TStablePeer; ANow: Int64);
var
  AChannel: TStableChannel;
  AChannelId, ADeliveredBefore: UInt64;
  APendingChannels: TArray<UInt64>;
begin
  // 保留锁：DATA 重组、延迟 ACK 和统计并发访问接收水位/通道/重组状态；维护关联状态一致，业务回调在锁外。
  if not FReceiveStateLock.TryEnter then
  begin
{$IFDEF STABLE_LOOPBACK_TRACE}
    if Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format('lock-skip operation=SendDueAcks domain=receive qpc=%d',
        [TStopwatch.GetTimeStamp]));
{$ENDIF}
    ScheduleWake(ANow + 1);
    Exit;
  end;
  try
    if APeer.ResetPending then
      Exit;
    if Assigned(APeer.PendingDeliveryChannels) and
      (APeer.PendingDeliveryChannels.Count > 0) then
    begin
      // 业务回调可能临时释放接收锁，使用快照遍历并重新检查通道状态。
      APendingChannels := APeer.PendingDeliveryChannels.ToArray;
      for AChannelId in APendingChannels do
      begin
        if APeer.ResetPending then
          Exit;
        AChannel := FindChannel(APeer, AChannelId, False);
        if (AChannel = nil) or not Assigned(AChannel.PendingDelivery) or
          AChannel.PendingDelivery.ReceivePending then
          Continue;
        ADeliveredBefore := AChannel.Delivered;
        DeliverReadyWithReceiveLock(APeer, AChannelId, AChannel);
        if (AChannel.Delivered > ADeliveredBefore) and
          not APeer.ResetPending and not AChannel.ReceiveClosed then
        begin
          Inc(APeer.AckImmediateDeliveryProgress);
          SendAck(APeer, AChannelId, AChannel.Delivered, 'delivery-complete');
        end;
      end;
    end;
    if APeer.AckDue <> 0 then
      if ANow >= APeer.AckDue then
      begin
        AChannel := FindChannel(APeer, APeer.AckChannel, False);
        Inc(APeer.AckByDelay);
        SendAck(APeer, APeer.AckChannel, AChannel.Delivered);
      end
      else
        ScheduleWake(APeer.AckDue);
  finally
    FReceiveStateLock.Leave;
  end;
end;

{作用：尝试处理本数据域的当前任务。
 使用位置：可靠引擎发送轮次。
 实现方法：数据锁暂不可取得则跳过并安排后续检查，不阻塞其他任务。
 写入时间：2026-11-20 13:40。}
procedure TStableReliableEngine.PumpPendingPackets(APeer: TStablePeer; ANow: Int64);
var
  AIndex: Integer;
  AMessage: TStableMessage;
  AHeader: TStableChannelHeader;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, AChecked, APrepared, AFinished: Int64;
  ACyclesStart, ACyclesEnd: UInt64;
  AHasCycles: Boolean;
  AOutgoing, APending: Integer;
  AInFlight: Int64;
{$ENDIF}
begin
  // 保留锁：发送、ACK 结算及统计访问同一消息/包号/在途额度关联状态；容器单操作锁不能保护协议一致性。
  if not FSendStateLock.TryEnter then
  begin
{$IFDEF STABLE_LOOPBACK_TRACE}
    if Assigned(FOnTrace) then
      QueueTrace(APeer.Id, Format('lock-skip operation=PumpPendingPackets domain=send qpc=%d',
        [TStopwatch.GetTimeStamp]));
{$ENDIF}
    ScheduleWake(ANow + 1);
    Exit;
  end;
  try
    if APeer.ResetPending then
      Exit;
{$IFDEF STABLE_LOOPBACK_TRACE}
    AHasCycles := QueryThreadCycleTime(GetCurrentThread, ACyclesStart);
    AStart := TStopwatch.GetTimeStamp;
    AOutgoing := APeer.Outgoing.Count;
    APending := APeer.PendingFragmentCount;
    AInFlight := APeer.Congestion.InFlight;
{$ENDIF}
    for AIndex := 0 to APeer.Outgoing.Count - 1 do
    begin
      AMessage := APeer.Outgoing[AIndex];
      if ANow - AMessage.LastProgress >= ProgressTimeout then
      begin
        APeer.ResetPending := True;
        FNextWake := ANow;
        Break;
      end
      else if (AMessage.Unacked = 0) and (ANow - AMessage.LastProbe >= ControlInterval) then
      begin
        AMessage.LastProbe := ANow;
        AHeader.Kind := StableProbeFrame;
        AHeader.ChannelId := AMessage.ChannelId;
        Emit(APeer, AHeader, SizeOf(AHeader), nil);
      end;
    end;
    if APeer.ResetPending then
      Exit;
{$IFDEF STABLE_LOOPBACK_TRACE}
    AChecked := TStopwatch.GetTimeStamp;
{$ENDIF}
    if SendProbe(APeer, ANow) or SendNext(APeer, ANow) then
      FNextWake := ANow;
{$IFDEF STABLE_LOOPBACK_TRACE}
    APrepared := TStopwatch.GetTimeStamp;
{$ENDIF}
    if Assigned(FOnTrace) then
      LogSummary(APeer, ANow);
{$IFDEF STABLE_LOOPBACK_TRACE}
    AFinished := TStopwatch.GetTimeStamp;
    AHasCycles := AHasCycles and QueryThreadCycleTime(GetCurrentThread, ACyclesEnd);
    if not AHasCycles then
    begin
      ACyclesStart := 0;
      ACyclesEnd := 0;
    end;
{$ENDIF}
  finally
    FSendStateLock.Leave;
  end;
{$IFDEF STABLE_LOOPBACK_TRACE}
  if Assigned(FOnTrace) and (AFinished - AStart >= TStopwatch.Frequency div 500) then
    QueueTrace(APeer.Id, Format(
      'engine-slow-send start_qpc=%d checked_qpc=%d prepared_qpc=%d end_qpc=%d cycles_valid=%d cycles=%d outgoing=%d pending=%d flight=%d',
      [AStart, AChecked, APrepared, AFinished, Ord(AHasCycles),
       ACyclesEnd - ACyclesStart, AOutgoing, APending, AInFlight]));
{$ENDIF}
end;

{$IFDEF STABLE_LOOPBACK_TRACE}
{作用：取得对象池保留计数。
 使用位置：慢调用追踪采样。
 实现方法：使用可选诊断接口；未提供接口时返回 -1。
 写入时间：2026-11-22 20:13。}
function TStableReliableEngine.ReadRetainedPoolCount: Integer;
begin
  if Assigned(FPoolDiagnostics) then
    Result := FPoolDiagnostics.RetainedCount
  else
    Result := -1;
end;
{$ENDIF}

end.
