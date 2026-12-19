unit P2P.StableAnomalies;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.Generics.Collections;

type
  TStableLogEvent = record
    At: Int64;
    Line: string;
  end;

  TStableLogWriter = class(TThread)
  private
    FPath: string;
    FLock: TCriticalSection;
    FWake: TEvent;
    FQueue: TQueue<string>;
    FDropped: Integer;
    FStopped: Boolean;
    FContinueInNewFile: Boolean;
    function OpenNextLogFile(var AFileNumber: Integer): TStream;
  protected
    procedure Execute; override;
  public
    constructor Create(const APath: string; AContinueInNewFile: Boolean = False);
    destructor Destroy; override;
    procedure Submit(const AReport: string);
  end;

  TStableFileWatch = class
  public
    LastData, SampleAt, SampleBytes, Rate, RateBeforeDrop: Int64;
    TriggerAt, ResumedAt, LastBeforeGap: Int64;
    Capturing, Reported: Boolean;
    Reason, Before, FileState: string;
  end;

  TStablePeerWatch = class
  public
    Epoch: UInt64;
    History: TQueue<TStableLogEvent>;
    Files: TObjectDictionary<string, TStableFileWatch>;
    constructor Create;
    destructor Destroy; override;
    procedure Add(ANow: Int64; const ALine: string);
    function Context(AFrom: Int64): string;
  end;

  TStableAnomalies = class
  private
    FClock: TFunc<Int64>;
    FWriter: TStableLogWriter;
    FPeers: TObjectDictionary<string, TStablePeerWatch>;
    FContinuous: Boolean;
    FEpoch: UInt64;
    function Peer(const AId: string): TStablePeerWatch;
    procedure BeginCapture(AWatch: TStablePeerWatch; AFileWatch: TStableFileWatch;
      ANow: Int64; const AReason: string);
    procedure Report(const APeer, AFile, APhase: string; AWatch: TStablePeerWatch;
      AFileWatch: TStableFileWatch; ANow: Int64);
  public
    constructor Create(const APath: string; const AClock: TFunc<Int64>;
      AContinuous: Boolean);
    destructor Destroy; override;
    procedure ClosePeer(const APeer: string);
    procedure Event(const APeer, ALine: string);
    procedure FileData(const APeer, AFile: string; ABytes: Integer);
    procedure ObserveFile(const APeer, AFile, AWait: string; AActive: Boolean;
      ASubmitted, ASaved: Int64);
  end;

implementation

uses
  Winapi.Windows;

type
  TLogFileStream = class(THandleStream)
  public
    destructor Destroy; override;
  end;

const
  LeadInMs = 3000;
  HistoryMs = 8000;
  HistoryLimit = 256;
  QueueLimit = 32;
  FileLimit = 4 * 1024 * 1024;

{作用：关闭日志文件句柄。
 使用位置：日志线程更换文件或结束时。
 实现方法：由日志流释放其持有的 Windows 句柄。
 写入时间：2026-12-14 01:39。}
destructor TLogFileStream.Destroy;
begin
  CloseHandle(Handle);
  inherited;
end;

{ Purpose: Start the log consumer. Usage: Instance startup.
  Method: Allocate an event and a bounded queue before starting the thread. }
{作用：建立日志消费线程。
 使用位置：应用初始化。
 实现方法：先创建队列和空闲事件，再由调用方启动线程。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
constructor TStableLogWriter.Create(const APath: string; AContinueInNewFile: Boolean);
begin
  inherited Create(True);
  FPath := APath;
  FContinueInNewFile := AContinueInNewFile;
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FQueue := TQueue<string>.Create;
end;

{ Purpose: Flush enqueued reports. Usage: Instance shutdown.
  Method: Signal termination and join before freeing synchronization objects. }
{作用：停止并释放日志消费线程。
 使用位置：应用关闭。
 实现方法：请求退出并唤醒，等待消费线程退出后释放资源。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
destructor TStableLogWriter.Destroy;
begin
  Terminate;
  if Assigned(FWake) then
    FWake.SetEvent;
  // 必须同步：日志线程结束写盘后，才允许释放它使用的队列与事件。
  if not Suspended then
    WaitFor;
  FQueue.Free;
  FWake.Free;
  FLock.Free;
  inherited;
end;

{ Purpose: Hand off a report. Usage: Communications owner.
  Method: Bound the queue and summarize skipped reports on the next enqueue. }
{作用：提交待写入的诊断报告。
 使用位置：通讯线程生成诊断报告。
 实现方法：内部短锁保护容量和丢弃计数，消费者在锁外写盘。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableLogWriter.Submit(const AReport: string);
begin
  // 保留锁：日志队列是普通 TQueue；容量、丢弃数和停止状态需与入队/出队一致；编码及磁盘写入在锁外。
  FLock.Acquire;
  try
    if FStopped then
      Exit;
    if FQueue.Count >= QueueLimit then
    begin
      Inc(FDropped);
      Exit;
    end;
    if FDropped > 0 then
      FQueue.Enqueue(Format('dropped_reports=%d', [FDropped]) + sLineBreak + AReport)
    else
      FQueue.Enqueue(AReport);
    FDropped := 0;
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

{作用：创建下一份连接日志。
 使用位置：首次写入和单文件容量不足时，由日志线程调用。
 实现方法：从基准路径起按序尝试原子创建文件，跳过已经存在的路径。
 写入时间：2026-12-14 01:39。}
function TStableLogWriter.OpenNextLogFile(var AFileNumber: Integer): TStream;
var
  AFilePath: string;
  AHandle: THandle;
  AError: DWORD;
begin
  while True do
  begin
    AFilePath := FPath;
    if AFileNumber > 0 then
      AFilePath := ChangeFileExt(FPath, Format('.%.6d%s',
        [AFileNumber, ExtractFileExt(FPath)]));
    Inc(AFileNumber);
    AHandle := CreateFile(PChar(AFilePath), GENERIC_WRITE, FILE_SHARE_READ, nil,
      CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
    if AHandle <> INVALID_HANDLE_VALUE then
    begin
      try
        Result := TLogFileStream.Create(AHandle);
      except
        CloseHandle(AHandle);
        raise;
      end;
      Exit;
    end;
    AError := GetLastError;
    if AError <> ERROR_FILE_EXISTS then
      RaiseLastOSError(AError);
  end;
end;

{作用：轮询报告并写入日志。
 使用位置：专用日志线程。
 实现方法：短锁内取出报告，锁外编码和写盘，连接日志达到单文件容量后续写新文件。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableLogWriter.Execute;
var
  AReport: string;
  AStream: TStream;
  ABytes: TBytes;
  ANextFileNumber: Integer;
  AFileSize: Int64;
begin
  AStream := nil;
  ANextFileNumber := 0;
  try
    try
      while True do
      begin
        AReport := '';
        // 保留锁：日志队列是普通 TQueue；容量、丢弃数和停止状态需与入队/出队一致；编码及磁盘写入在锁外。
        FLock.Acquire;
        try
          if FQueue.Count <> 0 then
            AReport := FQueue.Dequeue;
        finally
          FLock.Release;
        end;
        if AReport = '' then
        begin
          if Terminated then
            Break;
          // 整轮没有报告可写时才休息；有报告就直接继续消费。
          FWake.WaitFor(10);
          Continue;
        end;
        ABytes := TEncoding.UTF8.GetBytes(AReport);
        if FContinueInNewFile then
        begin
          if Assigned(AStream) then
          begin
            AFileSize := AStream.Size;
            if (AFileSize > 0) and (AFileSize + Length(ABytes) > FileLimit) then
              FreeAndNil(AStream);
          end;
          if not Assigned(AStream) then
            AStream := OpenNextLogFile(ANextFileNumber);
        end
        else
        begin
          if not Assigned(AStream) then
            AStream := TFileStream.Create(FPath, fmCreate or fmShareDenyWrite);
          if AStream.Size + Length(ABytes) > FileLimit then
          begin
            OutputDebugString('Stable anomaly log reached its output limit');
            Break;
          end;
        end;
        AStream.WriteBuffer(ABytes, Length(ABytes));
      end;
    except
      on AError: Exception do
        OutputDebugString(PChar('Stable anomaly log: ' + AError.Message));
    end;
  finally
    // 保留锁：日志队列是普通 TQueue；容量、丢弃数和停止状态需与入队/出队一致；编码及磁盘写入在锁外。
    FLock.Acquire;
    try
      FStopped := True;
      FQueue.Clear;
    finally
      FLock.Release;
    end;
    AStream.Free;
  end;
end;

{ Purpose: Allocate the per-connection context. Usage: First observation.
  Method: Own the rolling history and active file monitors. }
{作用：建立诊断上下文。
 使用位置：首次观察连接。
 实现方法：创建单通讯线程拥有的历史和文件状态容器。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
constructor TStablePeerWatch.Create;
begin
  inherited;
  History := TQueue<TStableLogEvent>.Create;
  Files := TObjectDictionary<string, TStableFileWatch>.Create([doOwnsValues]);
end;

{ Purpose: Release diagnostic state. Usage: Disconnect or shutdown.
  Method: Free retained events and active file monitors. }
{作用：释放诊断上下文。
 使用位置：连接离线或应用关闭。
 实现方法：释放单线程拥有的历史及文件状态。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
destructor TStablePeerWatch.Destroy;
begin
  Files.Free;
  History.Free;
  inherited;
end;

{ Purpose: Retain a recent event. Usage: Communications owner.
  Method: Keep both a time bound and a count bound. }
{作用：保留近期事件。
 使用位置：通讯线程记录事件。
 实现方法：按时间和数量上限淘汰后追加事件。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStablePeerWatch.Add(ANow: Int64; const ALine: string);
var
  AEvent: TStableLogEvent;
begin
  while (History.Count > 0) and
    ((History.Count >= HistoryLimit) or (ANow - History.Peek.At > HistoryMs)) do
    History.Dequeue;
  AEvent.At := ANow;
  AEvent.Line := ALine;
  History.Enqueue(AEvent);
end;

{ Purpose: Copy the retained timeline. Usage: Anomaly start and report.
  Method: Render monotonic timestamps and event fields in FIFO order. }
{作用：生成近期事件文本。
 使用位置：异常报告生成。
 实现方法：在通讯线程按时间过滤并格式化历史。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
function TStablePeerWatch.Context(AFrom: Int64): string;
var
  ABuilder: TStringBuilder;
  AEvent: TStableLogEvent;
begin
  ABuilder := TStringBuilder.Create;
  try
    for AEvent in History do
      if AEvent.At >= AFrom then
        ABuilder.Append(AEvent.At).Append(' ').AppendLine(AEvent.Line);
    Result := ABuilder.ToString;
  finally
    ABuilder.Free;
  end;
end;

{ Purpose: Own Stable diagnostics. Usage: Optional application wiring.
  Method: Share the transport clock and start the dedicated writer. }
{作用：建立异常记录器。
 使用位置：应用组装。
 实现方法：保存时钟和配置并启动日志线程。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
constructor TStableAnomalies.Create(const APath: string; const AClock: TFunc<Int64>;
  AContinuous: Boolean);
begin
  inherited Create;
  FClock := AClock;
  FContinuous := AContinuous;
  FPeers := TObjectDictionary<string, TStablePeerWatch>.Create([doOwnsValues]);
  FWriter := TStableLogWriter.Create(APath);
  FWriter.Start;
end;

{ Purpose: Release diagnostics. Usage: After producers are disconnected.
  Method: Close open captures and drain the background queue. }
{作用：关闭异常记录器。
 使用位置：生产者解除连接后。
 实现方法：汇总未完成捕获，再等待日志线程完成退出。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
destructor TStableAnomalies.Destroy;
var
  AId: string;
begin
  if (FWriter <> nil) and (FPeers <> nil) then
    for AId in FPeers.Keys.ToArray do
      ClosePeer(AId);
  FWriter.Free;
  FPeers.Free;
  inherited;
end;

{ Purpose: Resolve diagnostic state. Usage: First event or file observation.
  Method: Assign a process-local connection generation. }
{作用：取得连接诊断状态。
 使用位置：通讯线程处理事件。
 实现方法：查找或创建本线程拥有的状态记录。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
function TStableAnomalies.Peer(const AId: string): TStablePeerWatch;
begin
  if not FPeers.TryGetValue(AId, Result) then
  begin
    Result := TStablePeerWatch.Create;
    Inc(FEpoch);
    Result.Epoch := FEpoch;
    FPeers.Add(AId, Result);
  end;
end;

{ Purpose: Seal active captures. Usage: Stable peer teardown.
  Method: Report unfinished captures before discarding connection history. }
{作用：封存离线连接的捕获。
 使用位置：通讯线程处理离线。
 实现方法：提交未完成报告并移除该连接历史。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableAnomalies.ClosePeer(const APeer: string);
var
  AWatch: TStablePeerWatch;
  APair: TPair<string, TStableFileWatch>;
begin
  if not FPeers.TryGetValue(APeer, AWatch) then
    Exit;
  for APair in AWatch.Files do
    if APair.Value.Capturing then
      Report(APeer, APair.Key, 'connection-ended', AWatch, APair.Value, FClock());
  FPeers.Remove(APeer);
end;

{ Purpose: Retain an event. Usage: Transport or file diagnostics.
  Method: Timestamp it on the same clock as the send scheduler. }
{作用：记录可靠传输事件。
 使用位置：通讯线程处理诊断队列。
 实现方法：以统一时钟保存历史，按配置提交连续日志。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableAnomalies.Event(const APeer, ALine: string);
var
  ANow: Int64;
begin
  ANow := FClock();
  Peer(APeer).Add(ANow, ALine);
  if FContinuous then
    FWriter.Submit(Format('t_ms=%d peer=%s %s', [ANow, APeer, ALine]) + sLineBreak);
end;

{ Purpose: Track actual file DATA progress. Usage: Stable after the lower send returns.
  Method: Update the active file monitor without recording every DATA packet. }
{作用：更新文件数据发送进度。
 使用位置：通讯线程处理发送通知。
 实现方法：更新文件状态并捕获长时间停顿。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableAnomalies.FileData(const APeer, AFile: string; ABytes: Integer);
var
  AWatch: TStablePeerWatch;
  AFileWatch: TStableFileWatch;
  ANow, AGap: Int64;
begin
  if not FPeers.TryGetValue(APeer, AWatch) or
    not AWatch.Files.TryGetValue(AFile, AFileWatch) then
    Exit;
  ANow := FClock();
  AGap := ANow - AFileWatch.LastData;
  if AGap >= 1000 then
  begin
    if not AFileWatch.Capturing then
      BeginCapture(AWatch, AFileWatch, ANow, 'data-gap');
    AFileWatch.ResumedAt := -1;
    AWatch.Add(ANow, Format('file-data-resumed file=%s gap_ms=%d', [AFile, AGap]));
  end;
  if AFileWatch.Capturing and (AFileWatch.Reason = 'data-gap') and
    (AFileWatch.ResumedAt < 0) then
    AFileWatch.ResumedAt := ANow;
  AFileWatch.LastData := ANow;
  Inc(AFileWatch.SampleBytes, ABytes);
end;

{ Purpose: Freeze the lead-up. Usage: Either trigger detects an anomaly.
  Method: Retain the last DATA timestamp and rolling history. }
{作用：保存异常发生前的上下文。
 使用位置：检测到吞吐下降或数据停顿。
 实现方法：记录触发时间并冻结历史文本。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableAnomalies.BeginCapture(AWatch: TStablePeerWatch;
  AFileWatch: TStableFileWatch; ANow: Int64; const AReason: string);
begin
  AFileWatch.Capturing := True;
  AFileWatch.Reported := False;
  AFileWatch.ResumedAt := -1;
  AFileWatch.TriggerAt := ANow;
  AFileWatch.LastBeforeGap := AFileWatch.LastData;
  AFileWatch.Reason := AReason;
  AFileWatch.Before := AWatch.Context(ANow - LeadInMs);
end;

{ Purpose: Write one episode phase. Usage: Recovery, long pause or teardown.
  Method: Combine frozen context with the current rolling timeline. }
{作用：提交异常阶段报告。
 使用位置：异常持续或恢复及关闭。
 实现方法：组合状态和前后历史后交给日志线程。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableAnomalies.Report(const APeer, AFile, APhase: string;
  AWatch: TStablePeerWatch; AFileWatch: TStableFileWatch; ANow: Int64);
begin
  FWriter.Submit(Format(
    'stable-anomaly peer=%s epoch=%d file=%s phase=%s reason=%s trigger_ms=%d prior_data_ms=%d last_data_ms=%d resumed_ms=%d end_ms=%d',
    [APeer, AWatch.Epoch, AFile, APhase, AFileWatch.Reason, AFileWatch.TriggerAt,
    AFileWatch.LastBeforeGap, AFileWatch.LastData, AFileWatch.ResumedAt, ANow]) + sLineBreak +
    AFileWatch.FileState + sLineBreak + AFileWatch.Before +
    AWatch.Context(AFileWatch.TriggerAt + 1) + sLineBreak);
end;

{ Purpose: Detect and consolidate pauses. Usage: File task pump after updating state.
  Method: Compare actual send timestamps and one-second rate samples per task. }
{作用：检查文件传输停顿。
 使用位置：通讯线程维护文件状态。
 实现方法：按采样速率及进度检测异常并合并报告。
 写入时间：2026-11-20 17:37（本次补注，原始时间未考证）。}
procedure TStableAnomalies.ObserveFile(const APeer, AFile, AWait: string;
  AActive: Boolean; ASubmitted, ASaved: Int64);
var
  AWatch: TStablePeerWatch;
  AFileWatch: TStableFileWatch;
  ANow, AInterval, ARate: Int64;
  AReason, AState: string;
begin
  ANow := FClock();
  if not AActive then
  begin
    if FPeers.TryGetValue(APeer, AWatch) and AWatch.Files.TryGetValue(AFile, AFileWatch) then
    begin
      if AFileWatch.Capturing then
        Report(APeer, AFile, 'file-ended', AWatch, AFileWatch, ANow);
      AWatch.Files.Remove(AFile);
    end;
    Exit;
  end;
  AWatch := Peer(APeer);
  if not AWatch.Files.TryGetValue(AFile, AFileWatch) then
  begin
    AFileWatch := TStableFileWatch.Create;
    AFileWatch.LastData := ANow;
    AFileWatch.SampleAt := ANow;
    AWatch.Files.Add(AFile, AFileWatch);
  end;
  AState := Format('file=%s submitted=%d saved=%d wait=%s',
    [AFile, ASubmitted, ASaved, AWait]);
  if AState <> AFileWatch.FileState then
  begin
    AFileWatch.FileState := AState;
    AWatch.Add(ANow, AState);
    if FContinuous then
      FWriter.Submit(Format('t_ms=%d peer=%s %s', [ANow, APeer, AState]) + sLineBreak);
  end;
  AReason := '';
  AInterval := ANow - AFileWatch.SampleAt;
  if AInterval >= 1000 then
  begin
    ARate := AFileWatch.SampleBytes * 1000 div AInterval;
    if (AFileWatch.Rate >= 65536) and (ARate < AFileWatch.Rate div 10) then
    begin
      AReason := 'rate-drop';
      if not AFileWatch.Capturing then
        AFileWatch.RateBeforeDrop := AFileWatch.Rate;
    end;
    if AFileWatch.Capturing and (AFileWatch.Reason = 'rate-drop') then
    begin
      if ARate < AFileWatch.RateBeforeDrop div 10 then
        AFileWatch.ResumedAt := -1
      else if AFileWatch.ResumedAt < 0 then
        AFileWatch.ResumedAt := ANow;
    end;
    AWatch.Add(ANow, Format('file-rate file=%s interval_ms=%d previous_Bps=%d Bps=%d',
      [AFile, AInterval, AFileWatch.Rate, ARate]));
    if FContinuous then
      FWriter.Submit(Format(
        't_ms=%d peer=%s file-rate transfer=%s interval_ms=%d file_Bps=%d stable_data_Bps=sampled_by_summary',
        [ANow, APeer, AFile, AInterval, ARate]) + sLineBreak);
    AFileWatch.Rate := ARate;
    AFileWatch.SampleAt := ANow;
    AFileWatch.SampleBytes := 0;
  end;
  if ANow - AFileWatch.LastData >= 1000 then
  begin
    AReason := 'data-gap';
    AFileWatch.ResumedAt := -1;
  end;
  if not AFileWatch.Capturing then
  begin
    if AReason = '' then
      Exit;
    BeginCapture(AWatch, AFileWatch, ANow, AReason);
    Exit;
  end;
  if (AFileWatch.ResumedAt >= 0) and (ANow - AFileWatch.ResumedAt >= 1000) then
  begin
    Report(APeer, AFile, 'recovered', AWatch, AFileWatch, ANow);
    AFileWatch.Capturing := False;
    AFileWatch.Before := '';
  end
  else if not AFileWatch.Reported and (ANow - AFileWatch.TriggerAt >= 5000) then
  begin
    Report(APeer, AFile, 'ongoing', AWatch, AFileWatch, ANow);
    AFileWatch.Reported := True;
    AFileWatch.Before := '';
  end;
end;

end.
