unit P2P.StableRecovery;

interface

type
  TStableRecovery = record
  private
    FLatest: Int64;
    FSmoothed, FVariation: Double;
    FBackoff: Integer;
    FProbeStamp: Int64;
    FNextSendStamp: Int64;
    FBucketTime, FBucketMax, FPacketTime: Double;
    FRateBytesPerSecond, FBurstBytes: Int64;
    FEvaluationStamp: Int64;
    function GetNextSend: Int64;
    function GetSmoothedRtt: Int64;
    function GetRttVariation: Int64;
    procedure UpdateBucket;
  public
    procedure Acknowledge(ARtt: Int64);
    procedure OnAckProgress;
    function LossDelay: Int64;
    function ProbeDelay(AMarginMs: Cardinal = 0): Int64;
    procedure OnProbe;
    property ProbeCount: Integer read FBackoff;
    property LatestRtt: Int64 read FLatest;
    property SmoothedRtt: Int64 read GetSmoothedRtt;
    property RttVariation: Int64 read GetRttVariation;
    property LastProbeStamp: Int64 read FProbeStamp;
    property NextSend: Int64 read GetNextSend; // 仅用于毫秒诊断日志。
    property NextSendStamp: Int64 read FNextSendStamp;
    class function PacingWaitTime(ADeadlineStamp, ANowStamp: Int64;
      AMaximum: Cardinal): Cardinal; static;
    function Ready(AWindow: Int64; ADatagramSize: Integer): Boolean;
    procedure OnSend(AWindow: Int64; ADatagramSize: Integer);
    procedure UpdatePacer(AWindow: Int64; ADatagramSize: Integer);
    function BucketBytes: Int64;
    property PacingRateBytesPerSecond: Int64 read FRateBytesPerSecond;
    property BurstBytes: Int64 read FBurstBytes;
  end;

implementation

uses
  System.Math, System.Diagnostics, P2P.StableFrames;

// 作用：更新 RTT 估值并清除 PTO 退避。
// 使用位置：收到一个此前未确认的数据包 ACK 时。
// 实现方法：按 RFC 9002 平滑最新 RTT 与变化量。
// 写入时间：2026-11-19 14:20。
procedure TStableRecovery.Acknowledge(ARtt: Int64);
begin
  FLatest := Max(Int64(1), ARtt);
  if FSmoothed = 0 then
  begin
    FSmoothed := FLatest;
    FVariation := FLatest / 2;
  end
  else
  begin
    FVariation := (3 * FVariation + Abs(FSmoothed - FLatest)) / 4;
    FSmoothed := (7 * FSmoothed + FLatest) / 8;
  end;
  FBackoff := 0;
end;

// 作用：在收到新的 ACK 进度后清除 PTO 退避。
// 使用位置：传输确认前进但无法采 RTT 样本时。
// 实现方法：将连续探测退避计数归零。
// 写入时间：2026-11-19 14:20。
procedure TStableRecovery.OnAckProgress;
begin
  FBackoff := 0;
end;

// 作用：计算基于 RTT 的丢包时间阈值。
// 使用位置：已有更大包号被确认时。
// 实现方法：使用最新 RTT 与平滑 RTT 较大值的九分之八。
// 写入时间：2026-11-19 14:20。
function TStableRecovery.LossDelay: Int64;
begin
  Result := Max(Int64(1), Ceil(9 * Max(FLatest, FSmoothed) / 8));
end;

// 作用：计算 PTO 探测期限。
// 使用位置：仍有在途数据但未收到 ACK 进度时。
// 实现方法：合并 RTT、变化量和 ACK 延迟，加入固定富余量，再指数退避。
// 写入时间：2026-11-19 14:20。
function TStableRecovery.ProbeDelay(AMarginMs: Cardinal): Int64;
begin
  if FSmoothed = 0 then
    Result := 666
  else
    Result := Ceil(FSmoothed + Max(1.0, 4 * FVariation));
  Result := (Result + StableAckDelay + AMarginMs) shl FBackoff;
end;

// 作用：递增连续 PTO 探测退避。
// 使用位置：实际发出 PTO 探测包后。
// 实现方法：将后续 PTO 间隔加倍，最多退避六次。
// 写入时间：2026-11-19 14:20。
procedure TStableRecovery.OnProbe;
begin
  FProbeStamp := TStopwatch.GetTimeStamp;
  if FBackoff < 6 then
    Inc(FBackoff);
end;

// 作用：检查 pacer 是否允许发送。
// 使用位置：发送调度器检查某个 Peer 时。
// 实现方法：更新高精度时间额度并判断 bucket 是否有可用额度。
// 写入时间：2026-11-19 14:20。
function TStableRecovery.Ready(AWindow: Int64; ADatagramSize: Integer): Boolean;
begin
  UpdatePacer(AWindow, ADatagramSize);
  UpdateBucket;
  if FPacketTime <= 0 then
    Exit(True);
  Result := FBucketTime > 0;
  if not Result then
    FNextSendStamp := TStopwatch.GetTimeStamp +
      Ceil(FPacketTime * TStopwatch.Frequency);
end;

// 作用：扣减一个数据报对应的 pacing 额度。
// 使用位置：DATA 数据报即将发送时。
// 实现方法：按当前窗口与 RTT 计算的包间隔消耗 bucket 时间。
// 写入时间：2026-11-19 14:20。
procedure TStableRecovery.OnSend(AWindow: Int64; ADatagramSize: Integer);
begin
  UpdatePacer(AWindow, ADatagramSize);
  UpdateBucket;
  if FPacketTime > 0 then
    if FBucketTime < FPacketTime then
      FBucketTime := 0
    else
      FBucketTime := FBucketTime - FPacketTime;
end;

// 作用：按拥塞窗口和 RTT 更新 pacer 速率与突发上限。
// 使用位置：发送检查、发送扣额或统计快照时。
// 实现方法：使用 cwnd/RTT 速率和 aioquic 风格封顶 bucket。
// 写入时间：2026-11-19 14:20。
procedure TStableRecovery.UpdatePacer(AWindow: Int64;
  ADatagramSize: Integer);
var
  AMinBurst, AMaxBurst: Int64;
begin
  if (FSmoothed <= 0) or (AWindow <= 0) or (ADatagramSize <= 0) then
  begin
    FPacketTime := 0;
    FBucketMax := 0;
    FRateBytesPerSecond := 0;
    FBurstBytes := 0;
    Exit;
  end;
  if FEvaluationStamp = 0 then
    FEvaluationStamp := TStopwatch.GetTimeStamp;
  UpdateBucket;
  FRateBytesPerSecond := Trunc(AWindow * 1000 / FSmoothed);
  FPacketTime := ADatagramSize / Max(1.0, FRateBytesPerSecond);
  AMinBurst := Int64(ADatagramSize) * 2;
  AMaxBurst := Int64(ADatagramSize) * 16;
  FBurstBytes := Max(AMinBurst, Min(AWindow div 4, AMaxBurst));
  FBucketMax := FBurstBytes / Max(1.0, FRateBytesPerSecond);
  FBucketTime := Min(FBucketTime, FBucketMax);
end;

// 作用：按经过的单调高精度时间补充 bucket。
// 使用位置：pacer 更新、发送检查和额度消耗时。
// 实现方法：累计时间额度并限制在允许的最大突发量。
// 写入时间：2026-11-19 14:20。
procedure TStableRecovery.UpdateBucket;
var
  ANowStamp: Int64;
begin
  ANowStamp := TStopwatch.GetTimeStamp;
  if FEvaluationStamp = 0 then
  begin
    FEvaluationStamp := ANowStamp;
    Exit;
  end;
  if ANowStamp > FEvaluationStamp then
  begin
    FBucketTime := Min(FBucketMax, FBucketTime +
      (ANowStamp - FEvaluationStamp) / TStopwatch.Frequency);
    FEvaluationStamp := ANowStamp;
  end;
end;

// 作用：返回 bucket 当前折算的字节额度。
// 使用位置：Stable 指标快照输出时。
// 实现方法：按当前速率把时间额度换算为字节并受突发上限约束。
// 写入时间：2026-11-19 14:20。
function TStableRecovery.BucketBytes: Int64;
begin
  Result := Min(FBurstBytes, Trunc(FBucketTime * FRateBytesPerSecond));
end;

// 作用：把高精度 pacing 截止点转换为日志使用的毫秒值。
// 使用位置：记录 pacer 阻塞的诊断日志。
// 实现方法：将 QPC 时间戳换算成单调毫秒值。
// 写入时间：2026-11-19 14:20。
function TStableRecovery.GetNextSend: Int64;
begin
  Result := (FNextSendStamp * 1000) div TStopwatch.Frequency;
end;

// 作用：取得 pacing 期限对应的毫秒等待值。
// 使用位置：可靠引擎合并本轮发送等待期限时。
// 实现方法：先在 QPC 时钟上相减，正的剩余时间向上取整后受调用方上限约束。
// 写入时间：2026-12-17 21:26。
class function TStableRecovery.PacingWaitTime(ADeadlineStamp, ANowStamp: Int64;
  AMaximum: Cardinal): Cardinal;
var
  ARemaining, AFrequency: Int64;
begin
  ARemaining := ADeadlineStamp - ANowStamp;
  if ARemaining <= 0 then
    Exit(0);
  AFrequency := TStopwatch.Frequency;
  Result := Cardinal(Min(Int64(AMaximum),
    (ARemaining * 1000 + AFrequency - 1) div AFrequency));
end;

// 作用：读取整毫秒平滑 RTT。
// 使用位置：状态统计和跟踪日志。
// 实现方法：只在展示边界取整，计算仍使用小数值。
// 写入时间：2026-11-22 18:54。
function TStableRecovery.GetSmoothedRtt: Int64;
begin
  Result := Round(FSmoothed);
end;

// 作用：读取整毫秒 RTT 变化量。
// 使用位置：恢复指标和跟踪日志。
// 实现方法：只在展示边界取整，PTO 仍使用小数偏差。
// 写入时间：2026-11-22 18:54。
function TStableRecovery.GetRttVariation: Int64;
begin
  Result := Round(FVariation);
end;

end.
