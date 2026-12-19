unit P2P.Peer;

interface

uses
  System.SyncObjs, P2P.Comm.Intf, P2P.Peer.Intf;

type
  TPeer = class(TInterfacedObject, IPeer)
  private
    FLock: TCriticalSection;
    FId: string;
    FEndpoint: TPeerEndpoint;
    function GetId: string;
    function GetEndpoint: TPeerEndpoint;
    procedure SetEndpoint(const AValue: TPeerEndpoint);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Initialize(const AId: string; const AEndpoint: TPeerEndpoint);
    procedure Reset;
  end;

implementation

uses
  System.SysUtils;

{作用：建立 Peer 对象和端点保护锁。
 使用位置：Peer 专用接口工厂创建对象时。
 实现方法：初始化同步对象，身份由 Initialize 设置。
 写入时间：2026-11-18 00:20。}
constructor TPeer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

{作用：释放 Peer 对象持有的锁。
 使用位置：最后一个接口引用释放时。
 实现方法：释放同步对象，再执行基类析构。
 写入时间：2026-11-18 00:20。}
destructor TPeer.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

{作用：取得 Peer 的稳定身份。
 使用位置：上层按照身份定位 Peer 时。
 实现方法：在锁内复制字符串。
 写入时间：2026-11-18 00:20。}
function TPeer.GetId: string;
begin
  FLock.Acquire;
  try
    Result := FId;
  finally
    FLock.Release;
  end;
end;

{作用：取得当前网络端点。
 使用位置：发送层准备目的 IP 和端口时。
 实现方法：在锁内复制整个端点记录。
 写入时间：2026-11-18 00:20。}
function TPeer.GetEndpoint: TPeerEndpoint;
begin
  FLock.Acquire;
  try
    Result := FEndpoint;
  finally
    FLock.Release;
  end;
end;

{作用：更新 Peer 的网络端点。
 使用位置：配置或握手确认端点变化时。
 实现方法：在锁内整体替换记录，不改变身份。
 写入时间：2026-11-18 00:20。}
procedure TPeer.SetEndpoint(const AValue: TPeerEndpoint);
begin
  FLock.Acquire;
  try
    FEndpoint := AValue;
  finally
    FLock.Release;
  end;
end;

{作用：为新借出的对象设置稳定身份和端点。
 使用位置：Peer 工厂借出实例之后。
 实现方法：检查身份非空且对象未初始化，并在锁内一次设置两个字段。
 写入时间：2026-11-18 00:20。}
procedure TPeer.Initialize(const AId: string; const AEndpoint: TPeerEndpoint);
begin
  if AId = '' then
    raise EArgumentException.Create('Peer ID must not be empty');
  FLock.Acquire;
  try
    if FId <> '' then
      raise EArgumentException.Create('Peer is already initialized');
    FId := AId;
    FEndpoint := AEndpoint;
  finally
    FLock.Release;
  end;
end;

{作用：清除复用对象上的旧 Peer 数据。
 使用位置：Peer 工厂的复用重置回调。
 实现方法：在锁内清空身份和端点，不持有外部对象引用。
 写入时间：2026-11-18 00:20。}
procedure TPeer.Reset;
begin
  FLock.Acquire;
  try
    FId := '';
    FEndpoint := Default(TPeerEndpoint);
  finally
    FLock.Release;
  end;
end;

end.
