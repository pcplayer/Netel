unit P2P.StableCongestion;

interface

type
  TStableCongestion = class
  private
    FDatagramSize: Integer;
    FWindow: Int64;
    FThreshold: Int64;
    FInFlight: Int64;
    FAckedBytes: Int64;
    FRecoveryStart: Int64;
    procedure ReduceOnLoss(ANow: Int64);
  public
    constructor Create(ADatagramSize: Integer);
    function CanSend(ABytes: Integer): Boolean;
    procedure Sent(ABytes: Integer);
    procedure Acknowledged(ABytes: Integer; ASentAt: Int64);
    procedure Lost(ABytes: Integer; ASentAt, ANow: Int64);
    procedure OnPersistentCongestion(ANow: Int64);
    procedure Expired(ABytes: Integer);
    property Window: Int64 read FWindow;
    property InFlight: Int64 read FInFlight;
    property DatagramSize: Integer read FDatagramSize;
    property RecoveryStart: Int64 read FRecoveryStart;
  end;

implementation

uses
  System.Math, System.SysUtils;

// 作用：初始化 NewReno 拥塞状态。
// 使用位置：每个 Stable 连接方向建立时。
// 实现方法：按 RFC 9002 设置初始窗口、慢启动阈值和在途计数。
// 写入时间：2026-11-19 14:20。
constructor TStableCongestion.Create(ADatagramSize: Integer);
begin
  inherited Create;
  if ADatagramSize <= 0 then
    raise EArgumentOutOfRangeException.Create('Datagram size must be positive');
  FDatagramSize := ADatagramSize;
  FWindow := Min(Int64(ADatagramSize) * 10,
    Max(Int64(14720), Int64(ADatagramSize) * 2));
  FThreshold := High(Int64);
  FRecoveryStart := -1;
end;

// 作用：检查数据报是否有拥塞窗口额度。
// 使用位置：发送 DATA 帧之前。
// 实现方法：比较完整数据报字节数与窗口剩余额度。
// 写入时间：2026-11-19 14:20。
function TStableCongestion.CanSend(ABytes: Integer): Boolean;
begin
  Result := (ABytes > 0) and (ABytes <= FDatagramSize) and
    (ABytes <= FWindow - FInFlight);
end;

// 作用：登记一个数据报进入网络。
// 使用位置：每次 DATA 或 PTO 探测发送时。
// 实现方法：将数据报字节计入在途量，等待 ACK、丢失或交付结算。
// 写入时间：2026-11-19 14:20。
procedure TStableCongestion.Sent(ABytes: Integer);
begin
  if (ABytes <= 0) or (ABytes > FDatagramSize) then
    raise EArgumentOutOfRangeException.Create('Invalid in-flight datagram size');
  Inc(FInFlight, ABytes);
end;

// 作用：释放已结算数据报的在途额度。
// 使用位置：ACK、丢失和业务交付水位结算时。
// 实现方法：检查计数合法后从在途字节中扣除。
// 写入时间：2026-11-19 14:20。
procedure TStableCongestion.Expired(ABytes: Integer);
begin
  if (ABytes <= 0) or (ABytes > FInFlight) then
    raise EArgumentOutOfRangeException.Create('Invalid in-flight byte settlement');
  Dec(FInFlight, ABytes);
end;

// 作用：按 ACK 增长拥塞窗口。
// 使用位置：ACK 确认一个在途数据报时。
// 实现方法：恢复期外按慢启动或拥塞避免规则增加窗口。
// 写入时间：2026-11-19 14:20。
procedure TStableCongestion.Acknowledged(ABytes: Integer; ASentAt: Int64);
var
  AWindows: Int64;
begin
  Expired(ABytes);
  if ASentAt <= FRecoveryStart then
    Exit;
  if FWindow < FThreshold then
    Inc(FWindow, ABytes)
  else
  begin
    Inc(FAckedBytes, ABytes);
    AWindows := FAckedBytes div FWindow;
    FAckedBytes := FAckedBytes mod FWindow;
    Inc(FWindow, AWindows * FDatagramSize);
  end;
end;

// 作用：按丢包启动或维持恢复轮次。
// 使用位置：恢复逻辑判定一个数据报丢失时。
// 实现方法：每个恢复轮次最多减窗一次并释放在途字节。
// 写入时间：2026-11-19 14:20。
procedure TStableCongestion.Lost(ABytes: Integer; ASentAt, ANow: Int64);
begin
  Expired(ABytes);
  if ASentAt > FRecoveryStart then
    ReduceOnLoss(ANow);
end;

// 作用：为新恢复轮次执行乘法减窗。
// 使用位置：首次处理本轮丢包时。
// 实现方法：窗口减半，且不低于两个最大数据报。
// 写入时间：2026-11-19 14:20。
procedure TStableCongestion.ReduceOnLoss(ANow: Int64);
begin
  FRecoveryStart := ANow;
  FWindow := Max(FWindow div 2, Int64(FDatagramSize) * 2);
  FThreshold := FWindow;
end;

// 作用：在持续拥塞后收缩发送窗口。
// 使用位置：恢复模块检测到持续拥塞时。
// 实现方法：窗口重置为两个最大数据报并开启新的恢复轮次。
// 写入时间：2026-11-19 14:20。
procedure TStableCongestion.OnPersistentCongestion(ANow: Int64);
begin
  FRecoveryStart := ANow;
  FWindow := Int64(FDatagramSize) * 2;
  FThreshold := FWindow;
  FAckedBytes := 0;
end;

end.
