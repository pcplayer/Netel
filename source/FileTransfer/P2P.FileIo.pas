unit P2P.FileIo;

interface

uses
  System.Classes, System.SyncObjs, System.Generics.Collections, System.SysUtils, P2P.Comm.Intf;

type
  TFileIoDone = reference to procedure(const AError: string);
  TFileIoTraceEvent = procedure(const APeer, ALine: string) of object;

  TFileIoTrace = record
    Id, Enqueued, Started, Finished, StageAt: UInt64;
{$IFDEF STABLE_FILE_SUPPLY_PROFILE}
    ReadStartQpc, ReadEndQpc: Int64;
{$ENDIF}
    Peer, Transfer, Kind, Stage, Blocker: string;
    Offset: Int64;
    Ahead: Integer;
  end;

  TFileIo = class(TThread)
  private type
    TJob = record
      Work: TProc;
      Done: TFileIoDone;
      ErrorText: string;
      Trace: TFileIoTrace;
    end;
  private
    FLock: TCriticalSection;
    FPending, FCompleted: TQueue<TJob>;
    FPreferredPending: TQueue<TJob>;
    FPreferNext: Boolean;
    FSignal: TEvent;
    FOutgoing: TInterfaceList;
    FOwnerWake: TEvent;
    FOutstanding: Integer;
    FNextId, FNextSample: UInt64;
    FReads: TDictionary<UInt64, TFileIoTrace>;
    FActive: TFileIoTrace;
    FOnTrace: TFileIoTraceEvent;
    FTraceActive: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwnerWake: TEvent; AReservePreferred: Boolean = False);
    destructor Destroy; override;
    procedure Stop;
    function Submit(const AWork: TProc; const ADone: TFileIoDone;
      const AKind: string = ''; const APeer: string = ''; const ATransfer: string = '';
      AOffset: Int64 = -1; APreferred: Boolean = False): Boolean;
    procedure MarkStage(const AStage: string);
    procedure SampleReads;
    property OnTrace: TFileIoTraceEvent write FOnTrace;
    procedure Drain;
    procedure BufferBlock(const AData: ICommData);
    function TakeBlock(const ATransferId: string): ICommData;
  end;

implementation

uses
  Winapi.Windows;

const
  MAX_FILE_IO_JOBS = 32;

{作用：启动磁盘工作队列。使用位置：文件任务管理器。
 实现方法：分配普通队列，独立删除队列按需启用查询队列。写入时间：本次补注 2026-12-18 20:37。}
constructor TFileIo.Create(AOwnerWake: TEvent; AReservePreferred: Boolean);
begin
  inherited Create(True);
  FOwnerWake := AOwnerWake;
  FLock := TCriticalSection.Create;
  FSignal := TEvent.Create(nil, False, False, '');
  FPending := TQueue<TJob>.Create;
  if AReservePreferred then
    FPreferredPending := TQueue<TJob>.Create;
  FPreferNext := True;
  FCompleted := TQueue<TJob>.Create;
  FOutgoing := TInterfaceList.Create;
end;

{ Purpose: Join disk processing. Usage: Before releasing transfer tasks.
  Method: Finish an active operation and release queued jobs on shutdown. }
destructor TFileIo.Destroy;
begin
  Stop;
  if not Suspended then
    WaitFor;
  FOutgoing.Free;
  FCompleted.Free;
  FPreferredPending.Free;
  FPending.Free;
  FReads.Free;
  FSignal.Free;
  FLock.Free;
  inherited Destroy;
end;

{ Purpose: Signal worker shutdown. Usage: Before joining the file workers.
  Method: Wake an idle worker so it can observe termination. }
procedure TFileIo.Stop;
begin
  Terminate;
  if FSignal <> nil then
    FSignal.SetEvent;
end;

{作用：接纳一项磁盘操作。使用位置：通讯所有者线程。
 实现方法：统一限制在途任务，启用查询队列时为查询预留一个名额。写入时间：本次补注 2026-12-18 20:37。}
function TFileIo.Submit(const AWork: TProc; const ADone: TFileIoDone;
  const AKind, APeer, ATransfer: string; AOffset: Int64; APreferred: Boolean): Boolean;
var
  AJob: TJob;
begin
  FLock.Acquire;
  try
    if FOutstanding >= MAX_FILE_IO_JOBS then
      Exit(False);
    if APreferred and not Assigned(FPreferredPending) then
      Exit(False);
    if Assigned(FPreferredPending) and not APreferred and
      (FOutstanding >= MAX_FILE_IO_JOBS - 1) then
      Exit(False);
    AJob := Default(TJob);
    AJob.Work := AWork;
    AJob.Done := ADone;
    if Assigned(FOnTrace) then
    begin
      Inc(FNextId);
      AJob.Trace.Id := FNextId;
      AJob.Trace.Enqueued := GetTickCount64;
      AJob.Trace.Kind := AKind;
      AJob.Trace.Peer := APeer;
      AJob.Trace.Transfer := ATransfer;
      AJob.Trace.Offset := AOffset;
      if AKind = 'read' then
      begin
        if FReads = nil then
          FReads := TDictionary<UInt64, TFileIoTrace>.Create;
        AJob.Trace.Ahead := FPending.Count;
        AJob.Trace.Blocker := FActive.Stage;
        FReads.Add(AJob.Trace.Id, AJob.Trace);
      end;
    end;
    if APreferred then
      FPreferredPending.Enqueue(AJob)
    else
      FPending.Enqueue(AJob);
    Inc(FOutstanding);
  finally
    FLock.Release;
  end;
  FSignal.SetEvent;
  Result := True;
end;

{作用：执行排队操作。使用位置：磁盘工作线程。
 实现方法：两类工作都等待时交替取出，在锁外执行，完成后唤醒通讯所有者。
 写入时间：本次补注 2026-12-18 20:37。}
procedure TFileIo.Execute;
var
  AJob: TJob;
  AHasWork, AHasPreferred: Boolean;
begin
  while not Terminated do
  begin
    FLock.Acquire;
    try
      AHasPreferred := Assigned(FPreferredPending) and (FPreferredPending.Count > 0);
      AHasWork := AHasPreferred or (FPending.Count > 0);
      if AHasWork then
      begin
        if AHasPreferred and (FPreferNext or (FPending.Count = 0)) then
        begin
          AJob := FPreferredPending.Dequeue;
          FPreferNext := False;
        end
        else
        begin
          AJob := FPending.Dequeue;
          FPreferNext := True;
        end;
        if AJob.Trace.Id <> 0 then
        begin
          AJob.Trace.Started := GetTickCount64;
          AJob.Trace.StageAt := AJob.Trace.Started;
          AJob.Trace.Stage := AJob.Trace.Kind;
          FActive := AJob.Trace;
          if AJob.Trace.Kind = 'read' then
            FReads[AJob.Trace.Id] := AJob.Trace;
        end;
      end;
    finally
      FLock.Release;
    end;
    if not AHasWork then
    begin
      FSignal.WaitFor(INFINITE);
      Continue;
    end;
    FTraceActive := AJob.Trace.Id <> 0;
    try
      AJob.Work();
    except
      on AError: Exception do
        AJob.ErrorText := AError.Message;
    end;
    FTraceActive := False;
    AJob.Work := nil;
    FLock.Acquire;
    try
      if AJob.Trace.Id <> 0 then
      begin
{$IFDEF STABLE_FILE_SUPPLY_PROFILE}
        AJob.Trace.ReadStartQpc := FActive.ReadStartQpc;
        AJob.Trace.ReadEndQpc := FActive.ReadEndQpc;
{$ENDIF}
        AJob.Trace.Finished := GetTickCount64;
        FActive := Default(TFileIoTrace);
        if AJob.Trace.Kind = 'read' then
          FReads[AJob.Trace.Id] := AJob.Trace;
      end;
      FCompleted.Enqueue(AJob);
    finally
      FLock.Release;
    end;
    if FOwnerWake <> nil then
      FOwnerWake.SetEvent;
  end;
end;

{ Purpose: Apply completed work. Usage: Communications owner.
  Method: Transfer results under lock and run callbacks outside it. }
procedure TFileIo.Drain;
var
  AJob: TJob;
  ATakenAt: UInt64;
{$IFDEF STABLE_FILE_SUPPLY_PROFILE}
  AFrequency: Int64;
{$ENDIF}
begin
  repeat
    FLock.Acquire;
    try
      if FCompleted.Count = 0 then
        Exit;
      AJob := FCompleted.Dequeue();
      Dec(FOutstanding);
      if (AJob.Trace.Id <> 0) and (AJob.Trace.Kind = 'read') then
        FReads.Remove(AJob.Trace.Id);
    finally
      FLock.Release;
    end;
    if (AJob.Trace.Id <> 0) and (AJob.Trace.Kind = 'read') and Assigned(FOnTrace) then
    begin
      ATakenAt := GetTickCount64;
{$IFDEF STABLE_FILE_SUPPLY_PROFILE}
      QueryPerformanceFrequency(AFrequency);
      FOnTrace(AJob.Trace.Peer, Format(
        'file-supply-read job=%d file=%s offset=%d queued_tick=%d start_tick=%d ' +
        'end_tick=%d taken_tick=%d read_start_qpc=%d read_end_qpc=%d frequency=%d failed=%d',
        [AJob.Trace.Id, AJob.Trace.Transfer, AJob.Trace.Offset, AJob.Trace.Enqueued,
         AJob.Trace.Started, AJob.Trace.Finished, ATakenAt, AJob.Trace.ReadStartQpc,
         AJob.Trace.ReadEndQpc, AFrequency, Ord(AJob.ErrorText <> '')]));
{$ENDIF}
      if ATakenAt - AJob.Trace.Enqueued >= 50 then
        FOnTrace(AJob.Trace.Peer, Format(
          'io-read-done job=%d file=%s offset=%d queued_tick=%d start_tick=%d end_tick=%d taken_tick=%d queue_ms=%d work_ms=%d callback_ms=%d ahead=%d blocker_at_submit=%s failed=%d',
          [AJob.Trace.Id, AJob.Trace.Transfer, AJob.Trace.Offset, AJob.Trace.Enqueued,
           AJob.Trace.Started, AJob.Trace.Finished, ATakenAt,
           AJob.Trace.Started - AJob.Trace.Enqueued, AJob.Trace.Finished - AJob.Trace.Started,
           ATakenAt - AJob.Trace.Finished, AJob.Trace.Ahead, AJob.Trace.Blocker,
           Ord(AJob.ErrorText <> '')]));
    end;
    AJob.Done(AJob.ErrorText);
  until False;
end;

{ Purpose: Record a disk stage. Usage: Inside the active file worker job.
  Method: Update the active snapshot under the queue lock. }
procedure TFileIo.MarkStage(const AStage: string);
begin
  if not FTraceActive then
    Exit;
  FLock.Acquire;
  try
    if FActive.Id <> 0 then
    begin
      FActive.Stage := AStage;
      FActive.StageAt := GetTickCount64;
{$IFDEF STABLE_FILE_SUPPLY_PROFILE}
      if AStage = 'source-read' then
        QueryPerformanceCounter(FActive.ReadStartQpc)
      else if AStage = 'source-buffer' then
        QueryPerformanceCounter(FActive.ReadEndQpc);
{$ENDIF}
    end;
  finally
    FLock.Release;
  end;
end;

{ Purpose: Identify a read's current wait. Usage: Communications owner before draining.
  Method: Copy bounded snapshots at 250 ms intervals and publish outside the lock. }
procedure TFileIo.SampleReads;
var
  ANow, AStageMs: UInt64;
  AReads: TArray<TFileIoTrace>;
  ARead, AActive: TFileIoTrace;
  APhase: string;
begin
  if not Assigned(FOnTrace) then
    Exit;
  ANow := GetTickCount64;
  if ANow < FNextSample then
    Exit;
  FNextSample := ANow + 250;
  FLock.Acquire;
  try
    if (FReads = nil) or (FReads.Count = 0) then
      Exit;
    AReads := FReads.Values.ToArray;
    AActive := FActive;
    ANow := GetTickCount64;
  finally
    FLock.Release;
  end;
  AStageMs := 0;
  if AActive.Id <> 0 then
    AStageMs := ANow - AActive.StageAt;
  for ARead in AReads do
  begin
    if ARead.Finished <> 0 then
      APhase := 'callback'
    else if ARead.Started <> 0 then
      APhase := 'executing'
    else
      APhase := 'queued';
    FOnTrace(ARead.Peer, Format(
      'io-read-wait job=%d file=%s offset=%d phase=%s age_ms=%d tick=%d active_job=%d active_kind=%s active_stage=%s active_stage_ms=%d active_file=%s active_offset=%d',
      [ARead.Id, ARead.Transfer, ARead.Offset, APhase, ANow - ARead.Enqueued,
       ANow, AActive.Id, AActive.Kind, AActive.Stage, AStageMs, AActive.Transfer, AActive.Offset]));
  end;
end;

{ Purpose: Hand off a prepared file block. Usage: File worker after reading.
  Method: Keep a strong interface reference until the communications owner takes it. }
procedure TFileIo.BufferBlock(const AData: ICommData);
begin
  FOutgoing.Lock;
  try
    if FOutgoing.Count >= 32 then
      raise EInvalidOpException.Create('File send buffer is full');
    FOutgoing.Add(AData);
  finally
    FOutgoing.Unlock;
  end;
end;

{ Purpose: Take a prepared block for one transfer. Usage: Communications owner.
  Method: Look up and remove the reference under one lock. }
function TFileIo.TakeBlock(const ATransferId: string): ICommData;
var
  AIndex: Integer;
  AData: ICommData;
begin
  Result := nil;
  FOutgoing.Lock;
  try
    for AIndex := 0 to FOutgoing.Count - 1 do
    begin
      AData := FOutgoing[AIndex] as ICommData;
      if AData.Context.ChatId = ATransferId then
      begin
        Result := AData;
        FOutgoing.Delete(AIndex);
        Exit;
      end;
    end;
  finally
    FOutgoing.Unlock;
  end;
end;

end.
