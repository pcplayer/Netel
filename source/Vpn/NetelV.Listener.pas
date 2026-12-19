unit NetelV.Listener;

interface

uses
  System.Classes, System.SysUtils, NetelV.Loopback, NetelV.Lan;

type
  TNetelVListenerStatus = record
    Port: Word;
    ControllerPort: Word;
    TunnelReady: Boolean;
    LastError, ReservedAddress: string;
  end;

  TNetelVListener = class(TThread)
  private
    FLan: TNetelVLan;
    FRequestedPort: Word;
    FConfigPath: string;
    FStatusLock: TObject;
    // 监听线程写入快照，VCL 定时器只在锁内复制。
    FStatus: TNetelVListenerStatus;
    procedure Publish(const AStatus: TNetelVListenerStatus);
  protected
    procedure Execute; override;
  public
    constructor Create(APort: Word; const AConfigPath: string; const ALan: TNetelVLan);
    destructor Destroy; override;
    function Status: TNetelVListenerStatus;
    function ShouldStop: Boolean;
  end;

implementation

uses
  Winapi.Windows, NetelV.Protocol, NetelV.Settings, NetelV.IpConfig;

{作用：准备独立的监听线程。
 使用位置：VCL 启动操作。实现方法：先保存配置和状态锁，交由调用者启动。
 写入时间：2026-12-11 02:52。}
constructor TNetelVListener.Create(APort: Word; const AConfigPath: string; const ALan: TNetelVLan);
begin
  inherited Create(True);
  FStatusLock := TObject.Create;
  FRequestedPort := APort;
  FLan := ALan;
  FConfigPath := AConfigPath;
end;

{作用：关闭监听并释放线程对象。
 使用位置：应用退出或线程完成。实现方法：在线程停止后释放快照锁。
 写入时间：2026-12-11 02:52。}
destructor TNetelVListener.Destroy;
begin
  inherited Destroy;
  FStatusLock.Free;
end;

{作用：发布当前监听及隧道状态。
 使用位置：监听线程。实现方法：锁内仅复制状态记录。
 写入时间：2026-12-11 02:52。}
procedure TNetelVListener.Publish(const AStatus: TNetelVListenerStatus);
begin
  TMonitor.Enter(FStatusLock);
  try
    FStatus := AStatus;
  finally
    TMonitor.Exit(FStatusLock);
  end;
end;

{作用：获取界面要显示的状态副本。
 使用位置：VCL 定时刷新。实现方法：复制本次已发布的状态记录。
 写入时间：2026-12-11 02:52。}
function TNetelVListener.Status: TNetelVListenerStatus;
begin
  TMonitor.Enter(FStatusLock);
  try
    Result := FStatus;
  finally
    TMonitor.Exit(FStatusLock);
  end;
end;

{作用：把线程终止请求交给核心循环。
 使用位置：每次处理批次前。实现方法：读取线程的 Terminated 标志。
 写入时间：2026-12-11 02:52。}
function TNetelVListener.ShouldStop: Boolean;
begin
  Result := Terminated;
end;

{作用：拥有回环监听和 Wintun 的生命周期。
 使用位置：用户启动监听后。实现方法：绑定成功才发布端口，状态变化及错误交给 VCL。
 写入时间：2026-12-11 02:52。}
procedure TNetelVListener.Execute;
var
  ALoopback: TNetelVLoopback;
  ASnapshot: TNetelVListenerStatus;
  AStopRequested: TFunc<Boolean>;
  AProgress: TProc;
begin
  ASnapshot := Default(TNetelVListenerStatus);
  ALoopback := nil;
  try
    try
      if Terminated then
        Exit;
      repeat
        ALoopback := TNetelVLoopback.Create(FRequestedPort, FLan);
        if ASnapshot.Port = 0 then
          SaveNetelVPort(FConfigPath, ALoopback.Port);
        ASnapshot := Default(TNetelVListenerStatus);
        ASnapshot.Port := ALoopback.Port;
        Publish(ASnapshot);
        AStopRequested := ShouldStop;
        {作用：在监听或隧道状态变化时报告。
         使用位置：核心循环。实现方法：比较工作线程私有快照后按需发布。
         写入时间：2026-12-11 02:52。}
        AProgress :=
          procedure
          begin
            if (ASnapshot.ControllerPort = ALoopback.ControllerPort) and
              (ASnapshot.TunnelReady = ALoopback.TunnelReady) and
              (ASnapshot.ReservedAddress = ALoopback.ReservedAddress) and
              (ASnapshot.LastError = ALoopback.LastError) then
              Exit;
            ASnapshot.ControllerPort := ALoopback.ControllerPort;
            ASnapshot.TunnelReady := ALoopback.TunnelReady;
            ASnapshot.ReservedAddress := ALoopback.ReservedAddress;
            ASnapshot.LastError := ALoopback.LastError;
            Publish(ASnapshot);
          end;
        ALoopback.Run(AStopRequested, AProgress);
        FreeAndNil(ALoopback);
      until Terminated or (TNetelVIpConfig.CleanupError <> NO_ERROR);
    except
      on AError: Exception do
        ASnapshot.LastError := AError.Message;
    end;
  finally
    ALoopback.Free;
    if TNetelVIpConfig.CleanupError <> NO_ERROR then
      ASnapshot.LastError := Format('局域网配置回收失败（%d），请检查代理、转发和路由。%s',
        [TNetelVIpConfig.CleanupError, ASnapshot.LastError]);
    ASnapshot.ReservedAddress := '';
    ASnapshot.Port := 0;
    ASnapshot.ControllerPort := 0;
    ASnapshot.TunnelReady := False;
    Publish(ASnapshot);
  end;
end;

end.
