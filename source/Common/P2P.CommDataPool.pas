unit P2P.CommDataPool;

interface

uses
  Winapi.Windows, System.Generics.Collections, P2P.Comm.Intf, P2P.CommData;

type
  TCommDataPool = class(TInterfacedObject, ICommDataPool
{$IFDEF STABLE_LOOPBACK_TRACE}
    , ICommDataPoolDiagnostics
{$ENDIF}
    )
  private
    FSlot: DWORD;
    function LocalItems(ACreate: Boolean): TList<TCommData>;
  public
    constructor Create;
    destructor Destroy; override;
    function Acquire: ICommData;
{$IFDEF STABLE_LOOPBACK_TRACE}
    function RetainedCount: Integer;
    function LastAcquireTiming: TCommDataAcquireTiming;
{$ENDIF}
  end;

implementation

{$IFDEF STABLE_LOOPBACK_TRACE}
uses
  System.Diagnostics;

threadvar
  ALastAcquireTiming: TCommDataAcquireTiming;
{$ENDIF}

const
  RETAINED_BUFFER_LIMIT = 512;
  INVALID_FLS_SLOT = High(DWORD);

{作用：释放线程本地缓存持有的引用。
 使用位置：Windows 在线程退出或门面释放槽位时调用。
 实现方法：释放每个缓冲的池引用，再清理列表。外部接口引用仍然有效。
 写入时间：2026-11-22 20:48。}
procedure ReleaseLocalItems(AValue: Pointer); stdcall;
var
  AItems: TList<TCommData>;
  AItem: TCommData;
begin
  AItems := TList<TCommData>(AValue);
  try
    for AItem in AItems do
      AItem.ReleaseFromPool;
  finally
    AItems.Free;
  end;
end;

{作用：建立缓冲池门面。
 使用位置：组装通讯栈以及测试构造缓冲池时。
 实现方法：分配带清理回调的 FLS 槽位。分配失败时直接按需新建缓冲。
 写入时间：2026-11-22 20:48（补注）。}
constructor TCommDataPool.Create;
begin
  inherited Create;
  FSlot := FlsAlloc(TFNFLSCallBackFunction(@ReleaseLocalItems));
end;

{作用：清理尚存的线程缓存。
 使用位置：门面最后一个接口引用释放时。
 实现方法：释放 FLS 槽位，让 Windows 清理仍登记在该槽位上的缓存。
 写入时间：2026-11-22 20:48（补注）。}
destructor TCommDataPool.Destroy;
begin
  if FSlot <> INVALID_FLS_SLOT then
    FlsFree(FSlot);
  inherited Destroy;
end;

{作用：取得调用线程自己的缓存。
 使用位置：取缓冲和统计保留数量时。
 实现方法：从 FLS 读取列表，首次取用时创建并登记，登记失败则按需分配。
 写入时间：2026-11-22 20:48。}
function TCommDataPool.LocalItems(ACreate: Boolean): TList<TCommData>;
begin
  Result := nil;
  if FSlot = INVALID_FLS_SLOT then
    Exit;
  Result := TList<TCommData>(FlsGetValue(FSlot));
  if not Assigned(Result) and ACreate then
  begin
    Result := TList<TCommData>.Create;
    if not FlsSetValue(FSlot, Result) then
    begin
      Result.Free;
      Result := nil;
    end;
  end;
end;

{作用：取得一份空缓冲。
 使用位置：组装或接收入站和出站数据时。
 实现方法：在当前线程缓存里查找引用计数为 1 的缓冲，先持有再重置。
           有外部引用的缓冲继续流转，外部引用消失后自然恢复为可复用。
 写入时间：2026-11-22 20:48（补注）。}
function TCommDataPool.Acquire: ICommData;
var
  AItems: TList<TCommData>;
  AItem: TCommData;
  AIndex: Integer;
{$IFDEF STABLE_LOOPBACK_TRACE}
  ATiming: TCommDataAcquireTiming;
{$ENDIF}
begin
{$IFDEF STABLE_LOOPBACK_TRACE}
  ATiming := Default(TCommDataAcquireTiming);
  ATiming.StartQpc := TStopwatch.GetTimeStamp;
  try
{$ENDIF}
    AItems := LocalItems(True);
{$IFDEF STABLE_LOOPBACK_TRACE}
    ATiming.LocalQpc := TStopwatch.GetTimeStamp;
{$ENDIF}
    if Assigned(AItems) then
      for AIndex := 0 to AItems.Count - 1 do
      begin
        AItem := AItems[AIndex];
{$IFDEF STABLE_LOOPBACK_TRACE}
        Inc(ATiming.Scanned);
{$ENDIF}
        if AItem.IsPoolOwned then
        begin
{$IFDEF STABLE_LOOPBACK_TRACE}
          ATiming.ScanQpc := TStopwatch.GetTimeStamp;
          ATiming.Reused := True;
{$ENDIF}
          Result := AItem;
          AItem.Reset;
          Exit;
        end;
      end;
{$IFDEF STABLE_LOOPBACK_TRACE}
    ATiming.ScanQpc := TStopwatch.GetTimeStamp;
{$ENDIF}
    AItem := TCommData.Create;
    Result := AItem;
    if Assigned(AItems) and (AItems.Count < RETAINED_BUFFER_LIMIT) then
    begin
      AItems.Add(AItem);
      AItem.RetainForPool;
    end;
{$IFDEF STABLE_LOOPBACK_TRACE}
  finally
    ATiming.WorkQpc := TStopwatch.GetTimeStamp;
    ALastAcquireTiming := ATiming;
  end;
{$ENDIF}
end;

{$IFDEF STABLE_LOOPBACK_TRACE}
{作用：读取当前线程缓存的保留数量。
 使用位置：Stable 慢调用诊断采样。
 实现方法：直接读取线程本地列表长度；从未取用时返回零。
 写入时间：2026-11-22 20:13。}
function TCommDataPool.RetainedCount: Integer;
var
  AItems: TList<TCommData>;
begin
  AItems := LocalItems(False);
  Result := 0;
  if Assigned(AItems) then
    Result := AItems.Count;
end;

{作用：读取当前线程最后一次取对象的阶段耗时。
 使用位置：可靠引擎慢 ACK 封包日志。
 实现方法：读取 Acquire 在退出时保存的线程局部记录。
 写入时间：2026-11-22 20:39。}
function TCommDataPool.LastAcquireTiming: TCommDataAcquireTiming;
begin
  Result := ALastAcquireTiming;
end;
{$ENDIF}

end.
