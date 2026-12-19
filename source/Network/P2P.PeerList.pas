unit P2P.PeerList;

interface

uses
  System.Classes, P2P.InterfaceFactory, P2P.Peer, P2P.Peer.Intf;

type
  TPeerList = class
  private
    FItems: TInterfaceList;
    FFactory: TInterfaceFactory<TPeer>;
    constructor Create;
  public
    destructor Destroy; override;
    class function Instance: TPeerList; static;
    function Find(const AId: string): IPeer;
    function FindEndpoint(const AEndpoint: TPeerEndpoint): IPeer;
    function Ensure(const AId: string;
      const AEndpoint: TPeerEndpoint; AUpdateEndpoint: Boolean = True): IPeer;
    procedure Remove(const AId: string);
    function Count: Integer;
  end;

implementation

uses
  System.SysUtils;

var
  GPeerList: TPeerList;

{作用：建立全程序唯一的 Peer 接口列表及复用工厂。
 使用位置：单元初始化时。
 实现方法：列表持有活动接口，工厂在接口空闲时重置并复用对象。
 写入时间：2026-11-18 18:44。}
constructor TPeerList.Create;
begin
  inherited Create;
  FItems := TInterfaceList.Create;
  FFactory := TInterfaceFactory<TPeer>.Create(
    procedure(AItem: TPeer)
    begin
      AItem.Reset;
    end);
end;

{作用：释放全局 Peer 管理器的接口引用。
 使用位置：程序结束时。
 实现方法：先释放活动列表，再释放工厂持有的空闲对象。
 写入时间：2026-11-18 18:44。}
destructor TPeerList.Destroy;
begin
  FItems.Free;
  FFactory.Free;
  inherited Destroy;
end;

{作用：取得全程序唯一的 Peer 管理器。
 使用位置：所有需要取得 IPeer 的节点。
 实现方法：返回单元初始化时创建的对象。
 写入时间：2026-11-18 18:44。}
class function TPeerList.Instance: TPeerList;
begin
  Result := GPeerList;
end;

{作用：按 PeerID 查找活动接口。
 使用位置：发送和已知身份查找时。
 实现方法：锁定接口列表并逐项比较身份。
 写入时间：2026-11-18 18:44。}
function TPeerList.Find(const AId: string): IPeer;
var
  AIndex: Integer;
  APeer: IPeer;
begin
  Result := nil;
  FItems.Lock;
  try
    for AIndex := 0 to FItems.Count - 1 do
    begin
      APeer := FItems[AIndex] as IPeer;
      if APeer.Id = AId then
        Exit(APeer);
    end;
  finally
    FItems.Unlock;
  end;
end;

{作用：按 PeerIP/PeerPort 查找活动 Peer 接口。
 使用位置：已知网络端点但尚未取得 PeerID 的调用方。
 实现方法：在接口列表锁内逐项比较当前端点。
 写入时间：2026-11-18 18:44。}
function TPeerList.FindEndpoint(const AEndpoint: TPeerEndpoint): IPeer;
var
  AIndex: Integer;
  APeer: IPeer;
  BEndpoint: TPeerEndpoint;
begin
  Result := nil;
  FItems.Lock;
  try
    for AIndex := 0 to FItems.Count - 1 do
    begin
      APeer := FItems[AIndex] as IPeer;
      BEndpoint := APeer.Endpoint;
      if (BEndpoint.IP = AEndpoint.IP) and
        (BEndpoint.Port = AEndpoint.Port) then
        Exit(APeer);
    end;
  finally
    FItems.Unlock;
  end;
end;

{作用：按 PeerID 取得唯一活动接口。
 使用位置：Connection 解析 HELLO 和配置端点更新时。
 实现方法：在列表锁内查找；缺失时从工厂借出并初始化，已有时更新端点。
 写入时间：2026-11-18 18:44。}
function TPeerList.Ensure(const AId: string;
  const AEndpoint: TPeerEndpoint; AUpdateEndpoint: Boolean): IPeer;
var
  AIndex: Integer;
begin
  if AId = '' then
    raise EArgumentException.Create('Peer ID must not be empty');
  FItems.Lock;
  try
    for AIndex := 0 to FItems.Count - 1 do
    begin
      Result := FItems[AIndex] as IPeer;
      if Result.Id = AId then
      begin
        if AUpdateEndpoint then
          Result.Endpoint := AEndpoint;
        Exit;
      end;
    end;
    Result := FFactory.GetInstance as IPeer;
    Result.Initialize(AId, AEndpoint);
    FItems.Add(Result);
  finally
    FItems.Unlock;
  end;
end;

{作用：停止统一列表管理指定 PeerID。
 使用位置：Peer 生命周期明确结束时。
 实现方法：在列表锁内释放引用；其他使用者仍可持有接口。
 写入时间：2026-11-18 18:44。}
procedure TPeerList.Remove(const AId: string);
var
  AIndex: Integer;
  APeer: IPeer;
begin
  FItems.Lock;
  try
    for AIndex := FItems.Count - 1 downto 0 do
    begin
      APeer := FItems[AIndex] as IPeer;
      if APeer.Id = AId then
      begin
        APeer := nil;
        FItems.Delete(AIndex);
        Exit;
      end;
    end;
  finally
    FItems.Unlock;
  end;
end;

{作用：读取当前统一管理的 Peer 数量。
 使用位置：诊断和生命周期监测。
 实现方法：在接口列表锁内读取 Count。
 写入时间：2026-11-18 18:44。}
function TPeerList.Count: Integer;
begin
  FItems.Lock;
  try
    Result := FItems.Count;
  finally
    FItems.Unlock;
  end;
end;

initialization
  GPeerList := TPeerList.Create;

finalization
  GPeerList.Free;

end.
