unit P2P.Rpc.Channel;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.TypInfo,
  System.Generics.Collections, P2P.SessionManager, P2P.Rpc.Client;

const
  RPC_TIMEOUT_MS = 5000;

type
  TRpcServiceFactory = reference to function: IInterface;
  TRpcContextFactory = reference to function(const APeerId: string; ARpcProof: UInt64): IInterface;
  TRpcPeerAllowed = reference to function(const APeerId: string): Boolean;

  TRpcServerPool = class
  private type
    TRequest = record
      PeerId: string;
      Text: string;
      RpcProof: UInt64;
    end;
  private
    FSession: TSessionManager;
    FServiceType: PTypeInfo;
    FFactory: TRpcServiceFactory;
    FPeerAllowed: TRpcPeerAllowed;
    FContextType: PTypeInfo;
    FContextFactory: TRpcContextFactory;
    FExtraContextType: PTypeInfo;
    FExtraContextFactory: TRpcContextFactory;
    FProfileType: PTypeInfo;
    FProfileFactory: TRpcContextFactory;
    FLanDirectoryType: PTypeInfo;
    FLanDirectoryFactory: TRpcContextFactory;
    FSuperNodeType: PTypeInfo;
    FSuperNodeFactory: TRpcContextFactory;
    FQueue: TQueue<TRequest>;
    FWorkers: TObjectList<TThread>;
    FCapacity: Integer;
    FStopping: Boolean;
    function UsesContext(const AText: string; out AType: PTypeInfo;
      out AFactory: TRpcContextFactory): Boolean;
    function Take(out ARequest: TRequest): Boolean;
    procedure Work;
    procedure ExecuteRequest(const ARequest: TRequest);
    procedure SendResponse(const APeerId, AResponse: string; ARpcProof: UInt64);
    procedure StopAndWait;
  public
    constructor Create(ASession: TSessionManager; AServiceType: PTypeInfo;
      const AFactory: TRpcServiceFactory; const APeerAllowed: TRpcPeerAllowed;
      AWorkers, ACapacity: Integer; AContextType: PTypeInfo;
      const AContextFactory: TRpcContextFactory; AExtraContextType: PTypeInfo;
      const AExtraContextFactory: TRpcContextFactory; AProfileType: PTypeInfo;
      const AProfileFactory: TRpcContextFactory; ALanDirectoryType: PTypeInfo;
      const ALanDirectoryFactory: TRpcContextFactory; ASuperNodeType: PTypeInfo;
      const ASuperNodeFactory: TRpcContextFactory);
    destructor Destroy; override;
    procedure Submit(const APeerId, AText: string; ARpcProof: UInt64);
    procedure Stop;
  end;

  TP2PRpcChannel = class
  private type
    TPending = class(TEvent)
      PeerId: string;
      Response: string;
      RequiredProof: UInt64;
    end;
  private
    FSession: TSessionManager;
    FServer: TRpcServerPool;
    FClient: TP2PRpcClient;
    FPeerId: string;
    FPending: TDictionary<Integer, TPending>;
    FStopping: Boolean;
    function Exchange(const ARequest: string): string;
    procedure Receive(const APeerId: string; AKind: TSessionRpcKind;
      const AText: string);
  public
    constructor Create(ASession: TSessionManager; const APeerId: string;
      AServiceType: PTypeInfo = nil; const AFactory: TRpcServiceFactory = nil;
      const APeerAllowed: TRpcPeerAllowed = nil; AWorkers: Integer = 4;
      ACapacity: Integer = 32; AContextType: PTypeInfo = nil;
      const AContextFactory: TRpcContextFactory = nil; AExtraContextType: PTypeInfo = nil;
      const AExtraContextFactory: TRpcContextFactory = nil; AProfileType: PTypeInfo = nil;
      const AProfileFactory: TRpcContextFactory = nil; ALanDirectoryType: PTypeInfo = nil;
      const ALanDirectoryFactory: TRpcContextFactory = nil; ASuperNodeType: PTypeInfo = nil;
      const ASuperNodeFactory: TRpcContextFactory = nil);
    destructor Destroy; override;
    procedure Stop;
    procedure WaitForServerStop;
    function ExchangeWith(const APeerId, ARequest: string;
      ATimeout: Cardinal = RPC_TIMEOUT_MS; AProof: UInt64 = 0): string;
    function CreateProxy<T: IInterface>: T;
  end;

implementation

uses
  System.JSON, Winapi.Windows, P2P.Rpc.Server, mormot.core.base,
  mormot.core.rtti, mormot.core.interfaces, mormot.core.unicode;

{作用：取得 RPC 关联编号。使用位置：请求与响应。
 实现方法：仅接受 JSON 整数编号。写入时间：2026-11-25 09:00。}
function TryRequestId(const AText: string; out AId: Integer): Boolean;
var
  AJson: TJSONValue;
  AValue: TJSONValue;
begin
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    Result := False;
    if not (AJson is TJSONObject) then
      Exit;
    AValue := TJSONObject(AJson).GetValue('id');
    if AValue is TJSONNumber then
      Result := TryStrToInt(AValue.Value, AId);
  finally
    AJson.Free;
  end;
end;

{作用：生成 RPC 错误响应。使用位置：入队拒绝及执行异常。
 实现方法：编码编号、错误码与消息。写入时间：2026-11-25 09:00。}
function RpcError(AId, ACode: Integer; const AMessage: string): string;
begin
  Result := Format('{"jsonrpc":"2.0","id":%d,"error":{"code":%d,"message":"%s"}}',
    [AId, ACode, AMessage]);
end;

{作用：启动服务端工作池。使用位置：宿主通讯启动前。
 实现方法：创建有界任务队列和固定数量线程。写入时间：2026-11-25 09:00。}
constructor TRpcServerPool.Create(ASession: TSessionManager; AServiceType: PTypeInfo;
  const AFactory: TRpcServiceFactory; const APeerAllowed: TRpcPeerAllowed;
  AWorkers, ACapacity: Integer; AContextType: PTypeInfo;
  const AContextFactory: TRpcContextFactory; AExtraContextType: PTypeInfo;
  const AExtraContextFactory: TRpcContextFactory; AProfileType: PTypeInfo;
  const AProfileFactory: TRpcContextFactory; ALanDirectoryType: PTypeInfo;
  const ALanDirectoryFactory: TRpcContextFactory; ASuperNodeType: PTypeInfo;
  const ASuperNodeFactory: TRpcContextFactory);
var
  AIndex: Integer;
  AWorker: TThread;
begin
  inherited Create;
  if (Assigned(AServiceType) <> Assigned(AFactory)) or
    (Assigned(AContextType) <> Assigned(AContextFactory)) or
    (Assigned(AExtraContextType) <> Assigned(AExtraContextFactory)) or
    (Assigned(AProfileType) <> Assigned(AProfileFactory)) or
    (Assigned(ALanDirectoryType) <> Assigned(ALanDirectoryFactory)) or
    (Assigned(ASuperNodeType) <> Assigned(ASuperNodeFactory)) or
    (not Assigned(AFactory) and not Assigned(AContextFactory) and
      not Assigned(AExtraContextFactory) and not Assigned(AProfileFactory) and
      not Assigned(ALanDirectoryFactory) and not Assigned(ASuperNodeFactory)) or
    not Assigned(APeerAllowed) or (AWorkers < 1) or (ACapacity < 1) then
    raise EArgumentException.Create('Invalid RPC service registration');
  FSession := ASession;
  FServiceType := AServiceType;
  FFactory := AFactory;
  FContextType := AContextType;
  FContextFactory := AContextFactory;
  FExtraContextType := AExtraContextType;
  FExtraContextFactory := AExtraContextFactory;
  FProfileType := AProfileType;
  FProfileFactory := AProfileFactory;
  FLanDirectoryType := ALanDirectoryType;
  FLanDirectoryFactory := ALanDirectoryFactory;
  FSuperNodeType := ASuperNodeType;
  FSuperNodeFactory := ASuperNodeFactory;
  FPeerAllowed := APeerAllowed;
  FCapacity := ACapacity;
  FQueue := TQueue<TRequest>.Create;
  FWorkers := TObjectList<TThread>.Create;
  FWorkers.Capacity := AWorkers;
  for AIndex := 1 to AWorkers do
  begin
    AWorker := TThread.CreateAnonymousThread(
      {作用：进入工作循环。使用位置：池线程入口。
       实现方法：调用本对象的任务循环。写入时间：2026-11-25 09:00。}
      procedure
      begin
        Work;
      end);
    AWorker.FreeOnTerminate := False;
    FWorkers.Add(AWorker);
    AWorker.Start;
  end;
end;

{作用：回收工作池。使用位置：宿主关闭且接收入口解绑后。
 实现方法：停止接单，等待执行结束，再释放队列。写入时间：2026-11-25 09:00。}
destructor TRpcServerPool.Destroy;
begin
  StopAndWait;
  FWorkers.Free;
  FQueue.Free;
  inherited Destroy;
end;

{作用：停止接单。使用位置：关闭通讯前。
 实现方法：丢弃排队任务并唤醒空闲线程。写入时间：2026-11-25 09:00。}
procedure TRpcServerPool.Stop;
begin
  if not Assigned(FQueue) then
    Exit;
  TMonitor.Enter(FQueue);
  try
    FStopping := True;
    FQueue.Clear;
    TMonitor.PulseAll(FQueue);
  finally
    TMonitor.Exit(FQueue);
  end;
end;

{作用：停止并回收服务工作线程。使用位置：宿主停机与工作池析构。
 实现方法：停止接单后在队列锁外清空拥有线程的列表，由线程析构等待退出。
 写入时间：2026-12-18 13:36。}
procedure TRpcServerPool.StopAndWait;
begin
  Stop;
  if Assigned(FWorkers) then
    FWorkers.Clear;
end;

{作用：提交远端请求。使用位置：通讯线程。
 实现方法：短锁内入队，满队列时拒绝。写入时间：2026-11-25 09:00。}
procedure TRpcServerPool.Submit(const APeerId, AText: string; ARpcProof: UInt64);
var
  ARequest: TRequest;
  AId: Integer;
begin
  if not FPeerAllowed(APeerId) then
    Exit;
  ARequest.PeerId := APeerId;
  ARequest.Text := AText;
  ARequest.RpcProof := ARpcProof;
  TMonitor.Enter(FQueue);
  try
    if FStopping then
      Exit;
    if FQueue.Count < FCapacity then
    begin
      FQueue.Enqueue(ARequest);
      TMonitor.Pulse(FQueue);
      Exit;
    end;
  finally
    TMonitor.Exit(FQueue);
  end;
  if TryRequestId(AText, AId) then
    SendResponse(APeerId, RpcError(AId, -32000, 'RPC server busy'), ARpcProof);
end;

{作用：领取请求。使用位置：池工作线程。
 实现方法：空闲时等待通知，并在锁内独占出队。写入时间：2026-11-25 09:00。}
function TRpcServerPool.Take(out ARequest: TRequest): Boolean;
begin
  TMonitor.Enter(FQueue);
  try
    while not FStopping and (FQueue.Count = 0) do
      TMonitor.Wait(FQueue, INFINITE);
    Result := not FStopping;
    if Result then
      ARequest := FQueue.Dequeue;
  finally
    TMonitor.Exit(FQueue);
  end;
end;

{作用：消费服务请求。使用位置：池线程入口。
 实现方法：循环领取并执行独立请求。写入时间：2026-11-25 09:00。}
procedure TRpcServerPool.Work;
var
  ARequest: TRequest;
begin
  while Take(ARequest) do
    ExecuteRequest(ARequest);
end;

{作用：判定请求所属接口。使用位置：RPC 池解析请求。
 实现方法：检查上下文接口的 RTTI，返回命中的类型和请求实例工厂。
 写入时间：2026-12-01 10:00。}
function TRpcServerPool.UsesContext(const AText: string; out AType: PTypeInfo;
  out AFactory: TRpcContextFactory): Boolean;
var
  AJson: TJSONValue;
  AName: RawUtf8;
begin
  AType := nil;
  AFactory := nil;
  Result := False;
  if not Assigned(FContextType) and not Assigned(FExtraContextType) and
    not Assigned(FProfileType) and not Assigned(FLanDirectoryType) and
    not Assigned(FSuperNodeType) then
    Exit;
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    if not (AJson is TJSONObject) then
      Exit;
    AName := StringToUtf8(AJson.GetValue<string>('method'));
    if Assigned(FContextType) and
      Assigned(TInterfaceFactory.Get(PRttiInfo(FContextType)).FindMethod(AName)) then
    begin
      AType := FContextType;
      AFactory := FContextFactory;
    end
    else if Assigned(FExtraContextType) and
      Assigned(TInterfaceFactory.Get(PRttiInfo(FExtraContextType)).FindMethod(AName)) then
    begin
      AType := FExtraContextType;
      AFactory := FExtraContextFactory;
    end
    else if Assigned(FProfileType) and
      Assigned(TInterfaceFactory.Get(PRttiInfo(FProfileType)).FindMethod(AName)) then
    begin
      AType := FProfileType;
      AFactory := FProfileFactory;
    end
    else if Assigned(FLanDirectoryType) and
      Assigned(TInterfaceFactory.Get(PRttiInfo(FLanDirectoryType)).FindMethod(AName)) then
    begin
      AType := FLanDirectoryType;
      AFactory := FLanDirectoryFactory;
    end
    else if Assigned(FSuperNodeType) and
      Assigned(TInterfaceFactory.Get(PRttiInfo(FSuperNodeType)).FindMethod(AName)) then
    begin
      AType := FSuperNodeType;
      AFactory := FSuperNodeFactory;
    end;
    Result := Assigned(AFactory);
  finally
    AJson.Free;
  end;
end;

{作用：执行单次服务请求。使用位置：池工作线程。
 实现方法：临时创建适配器和服务实例，释放后发送响应。写入时间：2026-11-25 09:00。}
procedure TRpcServerPool.ExecuteRequest(const ARequest: TRequest);
var
  AId: Integer;
  AServer: TP2PRpcServer;
  AResponse: string;
  AType: PTypeInfo;
  AContextFactory: TRpcContextFactory;
begin
  if not TryRequestId(ARequest.Text, AId) then
    Exit;
  try
    if UsesContext(ARequest.Text, AType, AContextFactory) then
      AServer := TP2PRpcServer.Create(AType, AContextFactory(ARequest.PeerId, ARequest.RpcProof))
    else if Assigned(FFactory) then
      AServer := TP2PRpcServer.Create(FServiceType, FFactory())
    else
    begin
      SendResponse(ARequest.PeerId, RpcError(AId, -32601, 'RPC method unavailable'), ARequest.RpcProof);
      Exit;
    end;
    try
      AResponse := AServer.HandleRequest(ARequest.Text);
    finally
      AServer.Free;
    end;
  except
    on AError: Exception do
      AResponse := RpcError(AId, -32603, 'RPC execution failed');
  end;
  SendResponse(ARequest.PeerId, AResponse, ARequest.RpcProof);
end;

{作用：提交响应。使用位置：工作线程及满队列路径。
 实现方法：经 SessionManager 发送，传输失败记录到调试输出。写入时间：2026-11-25 09:00。}
procedure TRpcServerPool.SendResponse(const APeerId, AResponse: string; ARpcProof: UInt64);
begin
  try
    FSession.SendRpc(APeerId, srkResponse, AResponse, ARpcProof);
  except
    on AError: Exception do
      OutputDebugString(PChar('RPC response send failed: ' + AError.Message));
  end;
end;

{作用：安装会话 RPC 通道。使用位置：宿主启动通讯前。
 实现方法：组装客户端、可选服务端线程池及会话接收入口。写入时间：2026-11-25 09:00。}
constructor TP2PRpcChannel.Create(ASession: TSessionManager; const APeerId: string;
  AServiceType: PTypeInfo; const AFactory: TRpcServiceFactory;
  const APeerAllowed: TRpcPeerAllowed; AWorkers, ACapacity: Integer;
  AContextType: PTypeInfo; const AContextFactory: TRpcContextFactory;
  AExtraContextType: PTypeInfo; const AExtraContextFactory: TRpcContextFactory;
  AProfileType: PTypeInfo; const AProfileFactory: TRpcContextFactory; ALanDirectoryType: PTypeInfo;
  const ALanDirectoryFactory: TRpcContextFactory; ASuperNodeType: PTypeInfo;
  const ASuperNodeFactory: TRpcContextFactory);
begin
  inherited Create;
  if not Assigned(ASession) then
    raise EArgumentNilException.Create('Session');
  if Assigned(ASession.RpcReceiver) then
    raise EInvalidOpException.Create('Session RPC channel is already installed');
  FPending := TDictionary<Integer, TPending>.Create;
  FClient := TP2PRpcClient.Create(Exchange);
  if Assigned(AFactory) or Assigned(AContextFactory) or Assigned(AExtraContextFactory) or
    Assigned(AProfileFactory) or Assigned(ALanDirectoryFactory) or Assigned(ASuperNodeFactory) then
    FServer := TRpcServerPool.Create(ASession, AServiceType, AFactory, APeerAllowed,
      AWorkers, ACapacity, AContextType, AContextFactory, AExtraContextType, AExtraContextFactory,
      AProfileType, AProfileFactory, ALanDirectoryType, ALanDirectoryFactory, ASuperNodeType,
      ASuperNodeFactory);
  FPeerId := APeerId;
  FSession := ASession;
  FSession.RpcReceiver := Receive;
end;

{作用：拆除会话 RPC 通道。使用位置：停止通讯及释放代理后。
 实现方法：解绑接收入口并等待服务工作线程结束。写入时间：2026-11-25 09:00。}
destructor TP2PRpcChannel.Destroy;
begin
  if Assigned(FSession) then
    FSession.RpcReceiver := nil;
  Stop;
  FServer.Free;
  FClient.Free;
  FPending.Free;
  inherited Destroy;
end;

{作用：停止新调用和接单。使用位置：宿主停机。
 实现方法：唤醒等待者及服务池。写入时间：2026-11-25 09:00。}
procedure TP2PRpcChannel.Stop;
var
  AWait: TPending;
begin
  if Assigned(FPending) then
  begin
    TMonitor.Enter(FPending);
    try
      FStopping := True;
      for AWait in FPending.Values do
        AWait.SetEvent;
    finally
      TMonitor.Exit(FPending);
    end;
  end;
  if Assigned(FServer) then
    FServer.Stop;
end;

{作用：等待服务端工作线程退出。使用位置：宿主停机线程在释放服务依赖前。
 实现方法：停止并回收池内线程，保留通道供出站调用者收尾。
 写入时间：2026-12-18 13:36。}
procedure TP2PRpcChannel.WaitForServerStop;
begin
  if Assigned(FServer) then
    FServer.StopAndWait;
end;

{作用：取得类型化客户端代理。使用位置：业务调用方。
 实现方法：委托给 RPC 客户端。写入时间：2026-11-25 09:00。}
function TP2PRpcChannel.CreateProxy<T>: T;
begin
  Result := FClient.CreateProxy<T>;
end;

{作用：提交请求并等待配对响应。使用位置：独立调用线程。
 实现方法：登记独立事件，锁外发送和等待，最后解除登记。写入时间：2026-11-25 09:00。}
function TP2PRpcChannel.Exchange(const ARequest: string): string;
begin
  Result := ExchangeWith(FPeerId, ARequest);
end;

{作用：向指定 Peer 发起 RPC。使用位置：同通道上的独立调用线程。
 实现方法：等待项保存目标 GUID，按调用的时限在锁外发送与等待。写入时间：2026-11-25 17:00。}
function TP2PRpcChannel.ExchangeWith(const APeerId, ARequest: string;
  ATimeout: Cardinal; AProof: UInt64): string;
var
  AId: Integer;
  AWait: TPending;
begin
  if (APeerId = '') or not TryRequestId(ARequest, AId) then
    raise EArgumentException.Create('Missing RPC target or request ID');
  AWait := TPending.Create(nil, True, False, '');
  try
    AWait.PeerId := APeerId;
    AWait.RequiredProof := AProof;
    TMonitor.Enter(FPending);
    try
      if FStopping then
        raise EInvalidOpException.Create('RPC channel stopped');
      FPending.Add(AId, AWait);
    finally
      TMonitor.Exit(FPending);
    end;
    try
      FSession.SendRpc(APeerId, srkRequest, ARequest, AProof);
      if AWait.WaitFor(ATimeout) <> wrSignaled then
        raise EInvalidOpException.Create('RPC response timed out');
      TMonitor.Enter(FPending);
      try
        if AWait.Response = '' then
          raise EInvalidOpException.Create('RPC channel stopped');
        Result := AWait.Response;
      finally
        TMonitor.Exit(FPending);
      end;
    finally
      TMonitor.Enter(FPending);
      try
        FPending.Remove(AId);
      finally
        TMonitor.Exit(FPending);
      end;
    end;
  finally
    AWait.Free;
  end;
end;

{作用：处理 RPC 请求或响应。使用位置：通讯线程。
 实现方法：请求交给工作池，响应按来源与编号唤醒等待者。写入时间：2026-11-25 09:00。}
procedure TP2PRpcChannel.Receive(const APeerId: string; AKind: TSessionRpcKind;
  const AText: string);
var
  AId: Integer;
  AWait: TPending;
begin
  if AKind = srkRequest then
  begin
    if Assigned(FServer) then
      FServer.Submit(APeerId, AText, FSession.InboundRpcProof)
    else if SameText(APeerId, FPeerId) and TryRequestId(AText, AId) then
      FSession.SendRpc(APeerId, srkResponse, RpcError(AId, -32601, 'RPC service unavailable'));
    Exit;
  end;
  if not TryRequestId(AText, AId) then
    Exit;
  TMonitor.Enter(FPending);
  try
    if not FStopping and FPending.TryGetValue(AId, AWait) and
      SameText(APeerId, AWait.PeerId) and (AWait.Response = '') and
      ((AWait.RequiredProof = 0) or (AWait.RequiredProof = FSession.InboundRpcProof)) then
    begin
      AWait.Response := AText;
      AWait.SetEvent;
    end;
  finally
    TMonitor.Exit(FPending);
  end;
end;

end.
