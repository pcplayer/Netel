unit P2P.ConnectionReliable;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, P2P.Comm.Intf,
  P2P.Stable.Intf, P2P.Peer.Intf, P2P.ConnectionReliable.Intf,
  P2P.StableDeliveryChannels.Intf;

type

  TConnectionReliable = class(TInterfacedObject, IConnectionReliable)
  private
    FNode: TObject;
    FOwner: IStableControl;
    FStats: IStableStats;
    FSender: ICommSender;
    FReceiver: ICommReceiver;
    // FLock: TCriticalSection;
    FOutputQueue: TInterfaceList;
    FOutputPumpActive: Integer;
    FOnSend: TProc<ICommData>;
    FOnDelivered: TProc<ICommData>;
    FOnSendFailure: TStableSendFailureEvent;
    FLocalEpoch, FRemoteEpoch: UInt64;
{$IFDEF STABLE_LOOPBACK_TRACE}
    FOnTrace: TStableTraceEvent;
    FTracePeerId: string;
{$ENDIF}
    procedure QueueFrame(const AData: ICommData);
    procedure PumpOutput(AAdvanceEngine: Boolean);
    procedure Delivered(const AData: ICommData; APayloadOffset: Integer);
    procedure SendResult(const APeer: string; AChannel, AMessage: UInt64;
      AOutcome: TStableSendOutcome; const AData: ICommData);
  public
    constructor Create(const APeer: IPeer; const APool: ICommDataPool;
      const ASend: TProc<ICommData>; const AReceive: TProc<ICommData>;
      const ADelivered: TProc<ICommData>; const AOnTrace: TStableTraceEvent;
      const AOnTraceTag: TStableTraceTag;
      const AOnDataSent: TStableDataSentEvent;
      const ADeliveredChannelsPool: IDeliveredChannelsPool = nil;
      const AOnSendFailure: TStableSendFailureEvent = nil;
      ALocalEpoch: UInt64 = 0; ARemoteEpoch: UInt64 = 0);
    destructor Destroy; override;
    function CanQueue(const APeerId: string; ACount: Integer): Boolean;
    procedure Send(const AData: ICommData);
    function StageNextFragment(const APeerId: string; ATargetPending: Integer = 1): Boolean;
    procedure Receive(const AData: ICommData);
    procedure Pump;
    procedure FlushOutput;
    function WaitTime(AMaximum: Cardinal): Cardinal;
    function Snapshot: TStableStats;
    function CanQueueChannel(const APeerId: string; ASessionId: UInt64;
      ACount: Integer): Boolean;
    procedure Retire(const APeerId: string);
    function NeedsReset(const APeerId: string): Boolean;
  end;

implementation

uses
{$IFDEF STABLE_LOOPBACK_TRACE}
  Winapi.Windows,
{$ENDIF}
  System.Diagnostics, System.Math, P2P.Protocol, P2P.StableReliableEngine;

type
  TConnectionSenderPin = class(TInterfacedObject, ICommSender)
  private
    FSend: TProc<ICommData>;
  public
    constructor Create(const ASend: TProc<ICommData>);
    procedure Send(const AData: ICommData);
  end;

  TConnectionReceiverPin = class(TInterfacedObject, ICommReceiver)
  private
    FReceive: TProc<ICommData>;
  public
    constructor Create(const AReceive: TProc<ICommData>);
    procedure Receive(const AData: ICommData);
  end;

{作用：建立可靠帧到 Connection 发送方法的适配 Pin。
 使用位置：每条 Connection 创建可靠传输对象时。
 实现方法：保存由 Connection 提供的发送回调。
 写入时间：2026-11-18 19:50。}
constructor TConnectionSenderPin.Create(const ASend: TProc<ICommData>);
begin
  inherited Create;
  FSend := ASend;
end;

{作用：将可靠帧交给 Connection 加外层包头。
 使用位置：可靠传输对象输出帧时。
 实现方法：调用配置的发送回调。
 写入时间：2026-11-18 19:50。}
procedure TConnectionSenderPin.Send(const AData: ICommData);
begin
  FSend(AData);
end;

{作用：建立完整业务块的内侧适配 Pin。
 使用位置：每条 Connection 创建可靠传输对象时。
 实现方法：保存由 Connection 提供的业务接收回调。
 写入时间：2026-11-18 19:50。}
constructor TConnectionReceiverPin.Create(const AReceive: TProc<ICommData>);
begin
  inherited Create;
  FReceive := AReceive;
end;

{作用：将重组完成的数据块交给业务 Pin。
 使用位置：可靠传输对象完成重组后。
 实现方法：调用业务接收入口。正常返回表示已接纳，由可靠引擎推进交付水位。
 写入时间：2026-11-18 19:50。}
procedure TConnectionReceiverPin.Receive(const AData: ICommData);
begin
  FReceive(AData);
end;

{作用：为一条 Connection 创建独立可靠传输状态。
 使用位置：Connection 获得对端身份后。
 实现方法：实例化现有可靠传输类，分别接出站和内侧 Pin，并建立该连接代次。
 写入时间：2026-11-18 19:50。}
constructor TConnectionReliable.Create(const APeer: IPeer;
  const APool: ICommDataPool; const ASend, AReceive,
  ADelivered: TProc<ICommData>; const AOnTrace: TStableTraceEvent;
  const AOnTraceTag: TStableTraceTag;
  const AOnDataSent: TStableDataSentEvent;
  const ADeliveredChannelsPool: IDeliveredChannelsPool;
  const AOnSendFailure: TStableSendFailureEvent; ALocalEpoch, ARemoteEpoch: UInt64);
begin
  inherited Create;
  // FLock := TCriticalSection.Create;
  FOutputQueue := TInterfaceList.Create;
  FOnSend := ASend;
  FOnDelivered := ADelivered;
  FOnSendFailure := AOnSendFailure;
  FLocalEpoch := ALocalEpoch;
  FRemoteEpoch := ARemoteEpoch;
{$IFDEF STABLE_LOOPBACK_TRACE}
  FOnTrace := AOnTrace;
  FTracePeerId := APeer.Id;
{$ENDIF}
  {作用：为每条连接提供独立单调时钟。
   使用位置：可靠传输实例计算节奏与恢复期限时。
   实现方法：使用高精度计数器换算毫秒，避免系统粗粒度时钟跳过短 RTT 的发送机会。
   写入时间：2026-11-18 19:50。}
  FNode := TStableReliableEngine.Create(APeer, APool,
    function: Int64
    begin
      Result := (TStopwatch.GetTimeStamp * 1000) div TStopwatch.Frequency;
    end, ADeliveredChannelsPool);
  FOwner := TStableReliableEngine(FNode);
  FStats := TStableReliableEngine(FNode);
  FSender := TStableReliableEngine(FNode);
  FReceiver := TStableReliableEngine(FNode);
  {作用：将可靠传输帧放入本连接的发送队列。
   使用位置：可靠传输实例创建外侧发送适配 Pin 时。
   实现方法：回调只入队，由发送轮次统一输出。
   写入时间：2026-11-18 20:05。}
  TStableReliableEngine(FNode).SendOutPin := TConnectionSenderPin.Create(
    procedure(AFrame: ICommData)
    begin
      QueueFrame(AFrame);
    end);
  TStableReliableEngine(FNode).AcceptOnReceiveReturn := True;
  TStableReliableEngine(FNode).ReceiveOutPin := TConnectionReceiverPin.Create(AReceive);
  TStableReliableEngine(FNode).OnDelivery := Delivered;
  if Assigned(FOnSendFailure) then
    TStableReliableEngine(FNode).OnSendResult := SendResult;
  TStableReliableEngine(FNode).OnTrace := AOnTrace;
  TStableReliableEngine(FNode).OnTraceTag := AOnTraceTag;
  TStableReliableEngine(FNode).OnDataSent := AOnDataSent;
  TStableReliableEngine(FNode).PeerReady(APeer,
    1200 - SizeOf(TConnectionHeader), 1200);
end;

{作用：释放本 Connection 持有的可靠传输状态。
 使用位置：连接代次重置、关闭或销毁时。
 实现方法：断开双向 Pin 与回调后释放接口引用。
 写入时间：2026-11-18 19:50。}
destructor TConnectionReliable.Destroy;
begin
  if Assigned(FNode) then
  begin
    TStableReliableEngine(FNode).OnDelivery := nil;
    TStableReliableEngine(FNode).OnSendResult := nil;
    TStableReliableEngine(FNode).OnTrace := nil;
    TStableReliableEngine(FNode).OnTraceTag := nil;
    TStableReliableEngine(FNode).OnDataSent := nil;
    TStableReliableEngine(FNode).SendOutPin := nil;
    TStableReliableEngine(FNode).ReceiveOutPin := nil;
  end;
  FSender := nil;
  FReceiver := nil;
  FOwner := nil;
  FStats := nil;
  FNode := nil;
  FOutputQueue.Free;
  // FLock.Free;
  inherited Destroy;
end;

{作用：暂存本连接可靠算法生成的外侧帧。
 使用位置：发送调度或接收重组产生 DATA／ACK／控制帧时。
 实现方法：直接调用接口列表自带保护的 Add，发送由单消费者 Pump 执行。
 写入时间：2026-11-18 20:05。}
procedure TConnectionReliable.QueueFrame(const AData: ICommData);
begin
  FOutputQueue.Add(AData);
end;

{作用：将未确认结果交给 Stable 的跨线程队列。
 使用位置：旧引擎完成退役结算时。
 实现方法：保留完整块引用、消息编号与创建引擎时的代次。
 写入时间：2026-12-17 21:00。}
procedure TConnectionReliable.SendResult(const APeer: string;
  AChannel, AMessage: UInt64; AOutcome: TStableSendOutcome; const AData: ICommData);
var
  AFailure: TStableSendFailure;
begin
  if AOutcome <> ssoUnconfirmed then
    Exit;
  AFailure.Data := AData;
  AFailure.PeerId := APeer;
  AFailure.ChannelId := AChannel;
  AFailure.MessageNo := AMessage;
  AFailure.LocalEpoch := FLocalEpoch;
  AFailure.RemoteEpoch := FRemoteEpoch;
  AFailure.Reason := sfrEpochRetired;
  FOnSendFailure(AFailure);
end;

{作用：显式结束旧引擎的发送状态。
 使用位置：Connection 宣布换代或关闭后。
 实现方法：复用引擎的 ACK 与退役结算锁，在锁外提交未确认通知。
 写入时间：2026-12-17 21:00。}
procedure TConnectionReliable.Retire(const APeerId: string);
begin
  FOwner.PeerClosed(APeerId);
end;

{作用：通知 Connection 某个完整业务块已经得到对端交付确认。
 使用位置：可靠传输对象处理交付 ACK 时。
 实现方法：把原始数据接口交给 Connection 的待发队列维护回调。
 写入时间：2026-11-18 19:50。}
procedure TConnectionReliable.Delivered(const AData: ICommData;
  APayloadOffset: Integer);
begin
  if Assigned(FOnDelivered) then
    FOnDelivered(AData);
end;

{作用：判断旧可靠算法是否允许提交完整业务块。
 使用位置：Connection 发送轮次从完整块队列取数时。
 实现方法：复用该连接独有状态的现有额度判断。
 写入时间：2026-11-18 19:50。}
function TConnectionReliable.CanQueue(const APeerId: string;
  ACount: Integer): Boolean;
begin
  Result := FOwner.CanQueue(APeerId, ACount);
end;

{作用：查询当前可靠引擎是否要求换代。
 使用位置：Connection 的生产发送轮次。
 实现方法：通过已有控制接口查询本引擎的 Peer 租约和重置标记。
 写入时间：2026-12-16 11:30。}
function TConnectionReliable.NeedsReset(const APeerId: string): Boolean;
begin
  Result := FOwner.NeedsReset(APeerId);
end;

{作用：检查指定 Session 能否提交下一块完整消息。
 使用位置：Connection 从独立会话队列提取消息前。
 实现方法：委托可靠引擎检查会话窗口，未提交的块由 Connection 自己保留。
 写入时间：2026-11-22 23:53。}
function TConnectionReliable.CanQueueChannel(const APeerId: string;
  ASessionId: UInt64; ACount: Integer): Boolean;
begin
  Result := FOwner.CanQueueChannel(APeerId, ASessionId, ACount, 0);
end;

{作用：提交一块业务数据供本连接分片发送。
 使用位置：Connection 发送轮次。
 实现方法：调用本连接独有的可靠发送入口。
 写入时间：2026-11-18 19:50。}
procedure TConnectionReliable.Send(const AData: ICommData);
begin
  FSender.Send(AData);
end;

{作用：把本连接一个公平选中的分片排入传输待发缓冲区。
 使用位置：Stable 级第一阶段按 Peer 轮转提取时。
 实现方法：由引擎内部同步分片容器及关联状态，适配层不持有状态锁。
 写入时间：2026-11-19 12:00。}
function TConnectionReliable.StageNextFragment(const APeerId: string;
  ATargetPending: Integer): Boolean;
begin
  Result := TStableReliableEngine(FNode).StageNextFragment(APeerId, ATargetPending);
end;

{作用：处理本连接收到的可靠帧。
 使用位置：Connection 数据接收和 ACK 发送轮次。
 实现方法：调用本连接独有的可靠接收入口。
 写入时间：2026-11-18 19:50。}
procedure TConnectionReliable.Receive(const AData: ICommData);
begin
  FReceiver.Receive(AData);
end;

{作用：推进本连接分片、拥塞与超时恢复。
 使用位置：Connection 发送线程轮次。
 实现方法：非阻塞门闩保证单消费者，固定本批数量，锁外输出后倒序删除已取前缀。
 写入时间：2026-11-18 19:50。}
procedure TConnectionReliable.Pump;
begin
  PumpOutput(True);
end;

{作用：输出收到报文后已经生成的可靠帧。
 使用位置：Stable 调度线程分派网络输入之后。
 实现方法：复用同一出队门闩与批次，仅发送已排队的帧。
 写入时间：2026-11-22 18:30。}
procedure TConnectionReliable.FlushOutput;
begin
  PumpOutput(False);
end;

{作用：消费一个可靠帧输出批次。
 使用位置：常规发送轮次及入站应答发送。
 实现方法：按调用者选择是否先推进引擎，锁外输出后删除已取前缀。
 写入时间：2026-11-22 18:30。}
procedure TConnectionReliable.PumpOutput(AAdvanceEngine: Boolean);
var
  AFrame: ICommData;
  AIndex, ACount, AConsumed: Integer;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AStart, AEngineDone, ACountDone, AFramesDone, ADeleteDone, AFinish: Int64;
  AReadDone, AFrameStart, ASendTicks, AReadTicks: Int64;
  AStartCycles, AEndCycles: UInt64;
  ACyclesValid: Boolean;
{$ENDIF}
begin
  // 保留非阻塞消费门闩：并发或回调重入 Pump 时直接返回，保证只有一个删除者。
  if TInterlocked.CompareExchange(FOutputPumpActive, 1, 0) <> 0 then
    Exit;
{$IFDEF STABLE_LOOPBACK_TRACE}
  ACyclesValid := QueryThreadCycleTime(GetCurrentThread, AStartCycles);
  AStart := TStopwatch.GetTimeStamp;
  AReadTicks := 0;
  ASendTicks := 0;
{$ENDIF}
  try
    if AAdvanceEngine then
      TStableReliableEngine(FNode).PumpTransport;
{$IFDEF STABLE_LOOPBACK_TRACE}
    AEngineDone := TStopwatch.GetTimeStamp;
{$ENDIF}
    ACount := Min(FOutputQueue.Count, 64);
{$IFDEF STABLE_LOOPBACK_TRACE}
    ACountDone := TStopwatch.GetTimeStamp;
    AFrameStart := ACountDone;
{$ENDIF}
    AConsumed := 0;
    try
      for AIndex := 0 to Pred(ACount) do
      begin
        AFrame := FOutputQueue[AIndex] as ICommData;
        Inc(AConsumed);
{$IFDEF STABLE_LOOPBACK_TRACE}
        AReadDone := TStopwatch.GetTimeStamp;
        Inc(AReadTicks, AReadDone - AFrameStart);
{$ENDIF}
        FOnSend(AFrame);
{$IFDEF STABLE_LOOPBACK_TRACE}
        AFrameStart := TStopwatch.GetTimeStamp;
        Inc(ASendTicks, AFrameStart - AReadDone);
{$ENDIF}
      end;
    finally
      // 只倒序移除本批已取出的前缀，保留并发追加项；异常也沿用原来的已取出语义。
{$IFDEF STABLE_LOOPBACK_TRACE}
      AFramesDone := TStopwatch.GetTimeStamp;
{$ENDIF}
      for AIndex := Pred(AConsumed) downto 0 do
        FOutputQueue.Delete(AIndex);
{$IFDEF STABLE_LOOPBACK_TRACE}
      ADeleteDone := TStopwatch.GetTimeStamp;
{$ENDIF}
    end;
  finally
    TInterlocked.Exchange(FOutputPumpActive, 0);
  end;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AFinish := TStopwatch.GetTimeStamp;
  if Assigned(FOnTrace) and (AFinish - AStart >= TStopwatch.Frequency div 500) then
  begin
    ACyclesValid := ACyclesValid and QueryThreadCycleTime(GetCurrentThread, AEndCycles);
    if not ACyclesValid then
    begin
      AStartCycles := 0;
      AEndCycles := 0;
    end;
    FOnTrace(FTracePeerId, Format(
      'reliable-output-slow advance=%d count=%d start_qpc=%d engine_end_qpc=%d count_end_qpc=%d frames_end_qpc=%d delete_end_qpc=%d end_qpc=%d read_ticks=%d callback_ticks=%d cycles_valid=%d cycles=%d',
      [Ord(AAdvanceEngine), ACount, AStart, AEngineDone, ACountDone,
       AFramesDone, ADeleteDone, AFinish, AReadTicks, ASendTicks,
       Ord(ACyclesValid), AEndCycles - AStartCycles]));
  end;
{$ENDIF}
end;
{作用：读取可靠发送器下一个 pacing/恢复截止时间。
 使用位置：Stable 统一发送循环没有立即发送进展时。
 实现方法：调用引擎内部原子读取的期限查询，不在适配层加锁。
 写入时间：2026-11-19 12:00。}
function TConnectionReliable.WaitTime(AMaximum: Cardinal): Cardinal;
begin
  if FOutputQueue.Count > 0 then
    Exit(0);

  Result := TStableReliableEngine(FNode).WaitTime(AMaximum);
end;

{作用：取得本连接可靠传输的独立指标快照。
 使用位置：Stable 为主界面生成逐 Peer 传输状态时。
 实现方法：调用引擎内部同步的数据快照入口，不在适配层加锁。
 写入时间：2026-11-18 22:13。}
function TConnectionReliable.Snapshot: TStableStats;
var
  AItems: TArray<TStableStats>;
begin
  Result := Default(TStableStats);
  AItems := FStats.Snapshot;
  if Length(AItems) > 0 then
    Result := AItems[0];
end;

end.
