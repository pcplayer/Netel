unit P2P.UdpTransport;

interface

uses
  System.Classes, System.SyncObjs, System.SysUtils, System.Generics.Collections,
  IdGlobal, IdSocketHandle, IdUDPServer, P2P.Comm.Intf, P2P.Udp.Intf;

type
  TUdpHandshakeTrace = procedure(const ALine: string) of object;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
  TUdpDataTrace = procedure(const ALine: string) of object;
{$IFEND}
  TUdpTransport = class(TInterfacedObject, ICommSender, IUdpTransport)
  private type
    TLocalServer = class(TIdUDPServer)
    public
      SocketId: Cardinal;
      PendingSends: Integer;
      ProbePin: ICommReceiver;
    end;
    TUdpSendItem = record
      Server: TLocalServer;
      Data: ICommData;
{$IFDEF STABLE_UDP_SEND_PROFILE}
      QueuedAt, DequeuedAt: Int64;
      QueueDepth: Integer;
{$ENDIF}
    end;
  private
    FServer: TLocalServer;
    FExtra: array[0..1] of TLocalServer;
    FSocketLock: TCriticalSection;
    FLastSocketId: Cardinal;
    FLanPackets: TThreadedQueue<ICommData>;
    FBoundPort: Word;
    FHandshakeTrace: TUdpHandshakeTrace;
    FHandshakeTraceEndpoint: TPeerEndpoint;
    FHandshakeTraceLastPort: Word;
    FHandshakeTraceEnabled: Integer;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
    FDataTrace: TUdpDataTrace;
{$IFEND}
    FPool: ICommDataPool;
    FReceiver: ICommReceiver;
    FPushReceive: Boolean;
    FDefaultReceiveBufferBytes: Integer;
    FActualReceiveBufferBytes: Integer;
    FInbound: TInterfaceList;
    //FLock: TCriticalSection;
    // 生产者只追加。发送线程在列表短锁内移走一批，停机也使用该锁。
    FOutbound: TThreadList<TUdpSendItem>;
    // 工作期间仅 UDP 发送线程读写，线程退出后由传输器释放。
    FSendBatch: TList<TUdpSendItem>;
    FLastSendIP: string;
    FLastSendIPv4: Cardinal;
    FOutboundAddresses: TDictionary<string, Byte>;
    FOutboundHistoryFull: Boolean;
    FSendClosing: Integer;
    FSendWaiting: Boolean; // 发送线程登记等待，生产者只为已登记的等待发信号。
    FSendThread: TThread;
    FSendWake: TEvent;
    FWake: Pointer; // 注册方持有，传输器停止之前保持有效。
    FInboundQueueHighWaterMark: Integer;
{$IFDEF NETEL_RATE_TEST}
    FRateSentBytes, FRateReceivedBytes: Int64;
{$ENDIF}
    function AcquireServer(AId: Cardinal): TLocalServer;
    procedure ReleaseServer(AServer: TLocalServer);
    function TakeOutbound(out AClosing: Boolean): Boolean;
    procedure SendBatch;
    procedure SendLoop;
    procedure SendQueuedDatagram(const AItem: TUdpSendItem);
    procedure SendRealtime(const AData: ICommData);
    procedure SendDatagram(const AItem: TUdpSendItem);
    procedure RecordOutboundAddress(const AIP: string);
    procedure SendToEndpoint(ABinding: TIdSocketHandle; const ATarget: TPeerEndpoint;
      const ABytes: TBytes; ACount: Integer);
    procedure TraceHandshake(const AEndpoint: TPeerEndpoint; const ABytes: TBytes;
      ACount: Integer; const AStage: string; ALocalPort: Word; AError: Exception = nil);
{$IFDEF STABLE_LOOPBACK_TRACE}
    procedure TraceStableFrame(const ABytes: TBytes; ACount: Integer; const AStage: string;
      AEntry, AAcquired, AFinished: Int64);
{$ENDIF}
{$IFDEF STABLE_UDP_SEND_PROFILE}
    procedure RecordSendProfile(const ABytes: TBytes; ACount: Integer;
      AStarted, AFinished: Int64; const AItem: TUdpSendItem);
{$ENDIF}
    procedure ConfigureReceiveBuffer(ABinding: TIdSocketHandle);
    procedure ConfigureExtraBuffer(ABinding: TIdSocketHandle);
    function GetReceiveOutPin: ICommReceiver;
    procedure UdpRead(AThread: TIdUDPListenerThread; const AData: TIdBytes;
      ABinding: TIdSocketHandle);
  public
    constructor Create(const ALocal: TPeerEndpoint; const APool: ICommDataPool;
      const AReceiver: ICommReceiver; APushReceive: Boolean = False
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
      ; const ADataTrace: TUdpDataTrace = nil
{$IFEND}
      );
    destructor Destroy; override;
    procedure ConfigureHandshakeTrace(const AEndpoint: TPeerEndpoint; ALastPort: Word;
      ATrace: TUdpHandshakeTrace);
    function TakeLanPacket(out AData: ICommData): Boolean;
    property BoundPort: Word read FBoundPort;
    function OpenProbeSocket(const APin: ICommReceiver; out APort: Word): Cardinal;
    function PromoteSocket(AId: Cardinal): Boolean;
    function TryReleaseSocket(AId: Cardinal): Boolean;
    function GetSendInPin: ICommSender;
    procedure SetReceiveOutPin(const APin: ICommReceiver);
    procedure Send(const AData: ICommData);
    procedure EnableOutboundHistory;
    function CanConfirmUncontacted(const AIP: string): Boolean;
    procedure StopSending;
    procedure WakeOnReceive(AWake: TEvent);
    procedure Pump(AMaxDatagrams: Integer);
    function DroppedDatagrams: UInt64;
    function InboundQueueDepth: Integer;
    function InboundQueueHighWaterMark: Integer;
{$IFDEF NETEL_RATE_TEST}
    procedure ReadLinkRateBytes(out ASent, AReceived: Int64);
{$ENDIF}
  end;

implementation

uses
  IdException, IdResourceStrings, IdStack, IdStackConsts, IdWinsock2,
  Winapi.Windows, Winapi.WinSock, P2P.Protocol, P2P.Relay.Protocol
{$IFDEF STABLE_PTO_PATH_PROFILE}
  , P2PStablePtoTrace
{$IF NOT (DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE))}
  , System.Diagnostics
{$IFEND}
{$ENDIF}
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
  , System.Diagnostics, P2P.StableFrames
{$IFEND}
  ;

function InetPtonW(AFamily: Integer; AText: PWideChar; AAddress: Pointer): Integer; stdcall;
  external 'ws2_32.dll' name 'InetPtonW';

const
  MaxIPv4UdpPayload = 65507;
{$IFDEF NETEL_LOOPBACK_TEST}
  UDP_IPV4_WILDCARD = '127.0.0.1';
{$ELSE}
  UDP_IPV4_WILDCARD = '0.0.0.0';
{$ENDIF}
  UDP_RECEIVE_BUFFER_TARGET_BYTES = 4 * 1024 * 1024;
  UDP_SEND_IDLE_MS = 10;
  UDP_SEND_BATCH_SIZE = 256;

{$IFDEF STABLE_UDP_SEND_PROFILE}
  UDP_SEND_PROFILE_SLOW_MS = 2;

type
  TUdpSendProfile = record
    Owner: Pointer;
    WindowStart, Datagrams, Bytes, DataDatagrams, DataBytes: Int64;
    SendTicks, DataSendTicks, QueueTicks, MaxQueueTicks: Int64;
    MaxSendTicks, SlowSendTicks, SlowSendCalls: Int64;
    MaxQueueDepth: Integer;
  end;

threadvar
  AUdpSendProfile: TUdpSendProfile;
{$ENDIF}

{$IFDEF NETEL_RATE_TEST}
{作用：估算 UDP 数据报占用的以太网字节。使用位置：双机手测版的 UDP 收发计数。
 实现方法：计入 IPv4、UDP、以太网开销，以及最小帧、前导码和帧间隔。
 写入时间：2026-12-07 22:25。}
function LinkRateBytes(APayloadBytes: Integer): Int64;
const
  LINK_OVERHEAD_BYTES = 66;
  LINK_MIN_WIRE_BYTES = 84;
begin
  Result := APayloadBytes + LINK_OVERHEAD_BYTES;
  if Result < LINK_MIN_WIRE_BYTES then
    Result := LINK_MIN_WIRE_BYTES;
end;
{$ENDIF}

{ Purpose: Open the fixed endpoint. Usage: Stack assembly on the owner thread.
  Method: Configure a single Indy binding and start listening. }
{作用：在指定本地端口创建 UDP 收发节点。
 使用位置：通讯栈组装时。
 实现方法：初始化队列与发送锁，显式绑定 IPv4，并保留套接字错误。
 写入时间：2026-11-18 22:30（补注）。}
constructor TUdpTransport.Create(const ALocal: TPeerEndpoint;
  const APool: ICommDataPool; const AReceiver: ICommReceiver; APushReceive: Boolean
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
  ; const ADataTrace: TUdpDataTrace
{$IFEND}
  );
var
  ABinding: TIdSocketHandle;
  AInner: Exception;
  AErrorCode: Integer;
begin
  inherited Create;
  if not Assigned(APool) then
    raise EArgumentException.Create('UDP transport requires a data pool');
  FPool := APool;
  FReceiver := AReceiver;
  FPushReceive := APushReceive;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
  FDataTrace := ADataTrace;
{$IFEND}
  FInbound := TInterfaceList.Create;
  //FLock := TCriticalSection.Create;
  FOutbound := TThreadList<TUdpSendItem>.Create;
  FSendBatch := TList<TUdpSendItem>.Create;
  FSendBatch.Capacity := UDP_SEND_BATCH_SIZE;
  FSendWake := TEvent.Create(nil, False, False, '');
  FSocketLock := TCriticalSection.Create;
  FLastSocketId := PRIMARY_SOCKET_ID;
  FServer := TLocalServer.Create(nil);
  FServer.SocketId := PRIMARY_SOCKET_ID;
  FServer.ThreadedEvent := True;
  FServer.BufferSize := MaxIPv4UdpPayload;
  FServer.OnUDPRead := UdpRead;
  FServer.OnBeforeBind := ConfigureReceiveBuffer;
  FLanPackets := TThreadedQueue<ICommData>.Create(128, 0, 0);
  FServer.BroadcastEnabled := True;
  FServer.DefaultPort := ALocal.Port;
  ABinding := FServer.Bindings.Add;
  ABinding.IPVersion := Id_IPv4;
  ABinding.IP := UDP_IPV4_WILDCARD;
  ABinding.Port := ALocal.Port;
  try
    repeat
      try
        FServer.Active := True;
        Break;
      except
        on ABindError: Exception do
        begin
          AInner := ABindError;
          while Assigned(AInner) and not (AInner is EIdSocketError) do
            AInner := AInner.InnerException;
          if not (AInner is EIdSocketError) or (ABinding.Port = High(Word)) then
            raise;
          AErrorCode := EIdSocketError(AInner).LastError;
          // Windows 也可能对排除或独占的端口返回 WSAEACCES。
          if (AErrorCode <> WSAEADDRINUSE) and (AErrorCode <> WSAEACCES) then
            raise;
          ABinding.CloseSocket;
          ABinding.Port := ABinding.Port + 1;
        end;
      end;
    until False;
    FBoundPort := ABinding.Port;
  except
    on AError: Exception do
    begin
      AInner := AError;
      while Assigned(AInner) and not (AInner is EIdSocketError) do
        AInner := AInner.InnerException;
      if AInner is EIdSocketError then
        Exception.RaiseOuterException(EInOutError.CreateFmt(
          'Cannot start UDP IPv4 listener %s:%d (Winsock %d, start port %d): %s',
          [UDP_IPV4_WILDCARD, ABinding.Port, EIdSocketError(AInner).LastError, ALocal.Port,
           AInner.Message]))
      else
        Exception.RaiseOuterException(EInOutError.CreateFmt(
          'Cannot start UDP IPv4 listener %s:%d (%s, start port %d): %s',
          [UDP_IPV4_WILDCARD, ABinding.Port, AError.ClassName, ALocal.Port, AError.Message]));
    end;
  end;
  FSendThread := TThread.CreateAnonymousThread(
    {作用：启动 UDP 自己的发送消费者。
     使用位置：Indy 已绑定并开始监听后。
     实现方法：在线程中运行出站消费循环。
     写入时间：2026-11-23 09:03。}
    procedure
    begin
      SendLoop;
    end);
  FSendThread.FreeOnTerminate := False;
  FSendThread.Start;
end;
{作用：停止 UDP 收发并释放队列。
 使用位置：通讯栈销毁时。
 实现方法：先等待 UDP 发送线程排空退出，再释放监听绑定和队列。
 写入时间：2026-11-18 22:30（补注）。}
destructor TUdpTransport.Destroy;
var
  AServer: TLocalServer;
begin
  try
    StopSending;
    // Indy 停用时等待监听线程退出，随后可安全释放回调使用的资源。
    for AServer in FExtra do
      AServer.Free;
    FServer.Free;
    FSocketLock.Free;
  finally
    FOutboundAddresses.Free;
    FSendWake.Free;
    FSendBatch.Free;
    FOutbound.Free;
    FLanPackets.Free;
    FInbound.Free;
    inherited Destroy;
  end;
end;

{作用：申请附加 IPv4 监听。使用位置：通信线程发起端口探测。
  实现方法：先接入独立探测 PIN，系统分配端口，激活后发布编号。写入时间：2026-12-29 11:08。}
function TUdpTransport.OpenProbeSocket(const APin: ICommReceiver; out APort: Word): Cardinal;
var
  AServer: TLocalServer;
  ABinding: TIdSocketHandle;
  I: Integer;
begin
  Result := 0;
  APort := 0;
  if not Assigned(APin) or (FLastSocketId = High(Cardinal)) then
    Exit;
  // 仅通信线程增删槽位，发送线程在锁内取得在途引用。
  for I := Low(FExtra) to High(FExtra) do
    if not Assigned(FExtra[I]) then
    begin
      Inc(FLastSocketId);
      AServer := TLocalServer.Create(nil);
      try
        AServer.SocketId := FLastSocketId;
        AServer.ProbePin := APin;
        AServer.ThreadedEvent := True;
        AServer.BufferSize := MaxIPv4UdpPayload;
        AServer.OnUDPRead := UdpRead;
        AServer.OnBeforeBind := ConfigureExtraBuffer;
        ABinding := AServer.Bindings.Add;
        ABinding.IPVersion := Id_IPv4;
        ABinding.IP := UDP_IPV4_WILDCARD;
        ABinding.Port := 0;
        AServer.Active := True;
        APort := ABinding.Port;
        if APort = 0 then
          Exit;
        Result := AServer.SocketId;
        FSocketLock.Enter;
        try
          FExtra[I] := AServer;
          AServer := nil;
        finally
          FSocketLock.Leave;
        end;
      finally
        AServer.Free;
      end;
      Exit;
    end;
end;

{作用：将探测端口交给共用接收链。使用位置：通信线程验证直接 PONG 后。
  实现方法：移除临时 PIN，不重新绑定端口。写入时间：2026-12-29 11:08。}
function TUdpTransport.PromoteSocket(AId: Cardinal): Boolean;
var
  AServer: TLocalServer;
  APrevious: ICommReceiver;
begin
  Result := False;
  FSocketLock.Enter;
  try
    for AServer in FExtra do
      if Assigned(AServer) and (AServer.SocketId = AId) then
      begin
        APrevious := AServer.ProbePin;
        AServer.ProbePin := nil;
        Result := Assigned(APrevious);
        Break;
      end;
  finally
    FSocketLock.Leave;
  end;
  APrevious := nil;
end;

{作用：回收空闲附加端口。使用位置：通信线程确认没有路径引用后。
  实现方法：先排除在途发送并摘除，再在锁外等待 Indy 回调退出。写入时间：2026-12-29 11:08。}
function TUdpTransport.TryReleaseSocket(AId: Cardinal): Boolean;
var
  I: Integer;
  AServer: TLocalServer;
begin
  AServer := nil;
  FSocketLock.Enter;
  try
    for I := Low(FExtra) to High(FExtra) do
      if Assigned(FExtra[I]) and (FExtra[I].SocketId = AId) then
      begin
        if TInterlocked.CompareExchange(FExtra[I].PendingSends, 0, 0) <> 0 then
          Exit(False);
        AServer := FExtra[I];
        FExtra[I] := nil;
        Break;
      end;
  finally
    FSocketLock.Leave;
  end;
  AServer.Free;
  Result := True;
end;

{作用：固定报文出口。使用位置：普通入队与实时直发。
  实现方法：固定监听由传输器持有，附加监听在锁内计入在途数。写入时间：2026-12-29 11:08。}
function TUdpTransport.AcquireServer(AId: Cardinal): TLocalServer;
var
  AServer: TLocalServer;
begin
  if AId <= PRIMARY_SOCKET_ID then
    Exit(FServer);
  Result := nil;
  FSocketLock.Enter;
  try
    for AServer in FExtra do
      if Assigned(AServer) and (AServer.SocketId = AId) then
      begin
        TInterlocked.Increment(AServer.PendingSends);
        Exit(AServer);
      end;
  finally
    FSocketLock.Leave;
  end;
end;

{作用：解除发送占用。使用位置：发送完成或入队失败。
  实现方法：仅递减附加监听的计数，回收统一在通信线程进行。写入时间：2026-12-29 11:08。}
procedure TUdpTransport.ReleaseServer(AServer: TLocalServer);
begin
  if Assigned(AServer) and (AServer <> FServer) then
    TInterlocked.Decrement(AServer.PendingSends);
end;

{作用：设置附加监听接收队列。使用位置：Indy 绑定备用端口前。
  实现方法：与主监听使用相同容量，保留主监听的诊断值。写入时间：2026-12-29 11:31。}
procedure TUdpTransport.ConfigureExtraBuffer(ABinding: TIdSocketHandle);
var
  ACurrent: Integer;
begin
  ABinding.GetSockOpt(Id_SOL_SOCKET, Id_SO_RCVBUF, ACurrent);
  if ACurrent < UDP_RECEIVE_BUFFER_TARGET_BYTES then
    ABinding.SetSockOpt(Id_SOL_SOCKET, Id_SO_RCVBUF, UDP_RECEIVE_BUFFER_TARGET_BYTES);
end;

{作用：为接收突发保留足够的 Windows 套接字队列空间。
 使用位置：Indy 分配 UDP 套接字后、绑定和启动监听线程前。
 实现方法：保留更大的默认值，并回读系统实际接受的容量。
 写入时间：2026-11-22 17:58。}
procedure TUdpTransport.ConfigureReceiveBuffer(ABinding: TIdSocketHandle);
begin
  ABinding.GetSockOpt(Id_SOL_SOCKET, Id_SO_RCVBUF, FDefaultReceiveBufferBytes);
  if FDefaultReceiveBufferBytes < UDP_RECEIVE_BUFFER_TARGET_BYTES then
    ABinding.SetSockOpt(Id_SOL_SOCKET, Id_SO_RCVBUF, UDP_RECEIVE_BUFFER_TARGET_BYTES);
  ABinding.GetSockOpt(Id_SOL_SOCKET, Id_SO_RCVBUF, FActualReceiveBufferBytes);
end;

{$IFDEF STABLE_LOOPBACK_TRACE}
{作用：记录 DATA 和 ACK 的 UDP 边界。
 使用位置：Indy 接收回调入口与发送调用完成后。
 实现方法：读取连接代次、DATA 包号或 ACK 指纹，时间戳由调用处提供，锁外提交日志。
 写入时间：2026-11-22 16:46。}
procedure TUdpTransport.TraceStableFrame(const ABytes: TBytes; ACount: Integer;
  const AStage: string; AEntry, AAcquired, AFinished: Int64);
var
  AHeader: TConnectionHeader;
  ADataHeader: TStableDataHeader;
  AAck: TStableAckHeader;
  AAckBytes: TBytes;
  ALine: string;
  APrepared, ASubmitted, AReleased: Int64;
begin
  if not Assigned(FDataTrace) or (ACount <= SizeOf(AHeader)) then
    Exit;
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Version <> ProtocolVersion) or (AHeader.Kind <> StablePacket) then
    Exit;
  if ABytes[SizeOf(AHeader)] = StableAckFrame then
  begin
    AAckBytes := Copy(ABytes, SizeOf(AHeader), ACount - SizeOf(AHeader));
    if not TryReadStableAck(AAckBytes, AAck) then
      Exit;
    ALine := Format('ack-boundary stage=%s generation=%s ack_fp=%s through=%d qpc=%d lock_qpc=%d end_qpc=%d',
      [AStage, IntToHex(AHeader.Target, 16), IntToHex(StableAckFingerprint(AAckBytes), 16),
       AAck.AckThrough, AEntry, AAcquired, AFinished]);
  end
  else
  begin
    if (ABytes[SizeOf(AHeader)] <> StableDataFrame) or
      (ACount < SizeOf(AHeader) + SizeOf(ADataHeader)) then
      Exit;
    Move(ABytes[SizeOf(AHeader)], ADataHeader, SizeOf(ADataHeader));
    ALine := Format('data-boundary stage=%s generation=%s packet=%d qpc=%d lock_qpc=%d end_qpc=%d rcvbuf_default=%d rcvbuf_target=%d rcvbuf_actual=%d',
      [AStage, IntToHex(AHeader.Target, 16), ADataHeader.PacketNo,
       AEntry, AAcquired, AFinished, FDefaultReceiveBufferBytes,
       UDP_RECEIVE_BUFFER_TARGET_BYTES, FActualReceiveBufferBytes]);
  end;
  APrepared := TStopwatch.GetTimeStamp;
  FDataTrace(ALine);
  if AStage = 'indy-receive' then
  begin
    ASubmitted := TStopwatch.GetTimeStamp;
    ALine := '';
    AAckBytes := nil;
    AReleased := TStopwatch.GetTimeStamp;
    if AReleased - AEntry >= TStopwatch.Frequency div 500 then
      FDataTrace(Format(
        'udp-trace-slow start_qpc=%d format_end_qpc=%d submit_end_qpc=%d end_qpc=%d',
        [AEntry, APrepared, ASubmitted, AReleased]));
  end;
end;
{$ENDIF}

{ Purpose: Queue a datagram. Usage: The Indy listener thread.
  Method: Copy into a pooled object before appending to the thread-safe list. }
{作用：取出一条局域网发现报文。
 使用位置：应用通讯线程。
 实现方法：从有界队列无等待读取。
 写入时间：2026-11-25 12:00。}
function TUdpTransport.TakeLanPacket(out AData: ICommData): Boolean;
begin
  Result := FLanPackets.PopItem(AData) = wrSignaled;
end;

{作用：启用 UDP 握手日志。使用位置：应用启动时调用一次。
 实现方法：原子发布发现端点标签和异步日志回调。写入时间：2026-12-12 11:14。}
procedure TUdpTransport.ConfigureHandshakeTrace(const AEndpoint: TPeerEndpoint;
  ALastPort: Word; ATrace: TUdpHandshakeTrace);
begin
  if not Assigned(ATrace) then
    Exit;
  FHandshakeTraceEndpoint := AEndpoint;
  FHandshakeTraceLastPort := ALastPort;
  FHandshakeTrace := ATrace;
  TInterlocked.Exchange(FHandshakeTraceEnabled, 1);
end;

{作用：记录套接字边界的握手元数据。使用位置：UDP 收包及发送结果。
 实现方法：区分直收与中继封装，记录可关联的握手头和套接字结果。
 写入时间：2026-12-12 11:14。}
procedure TUdpTransport.TraceHandshake(const AEndpoint: TPeerEndpoint;
  const ABytes: TBytes; ACount: Integer; const AStage: string; ALocalPort: Word; AError: Exception);
var
  AHeader: TConnectionHeader;
  AHandshake: THandshakeHeader;
  ARelayHeader: TRelayHeader;
  ALogicalSource, ALogicalTarget: TPeerEndpoint;
  AKind, ALine, APrefix, APath: string;
  AOffset: Integer;
  ATick: UInt64;
begin
  if (ACount < SizeOf(AHeader) + SizeOf(AHandshake)) or
    (TInterlocked.CompareExchange(FHandshakeTraceEnabled, 0, 0) = 0) then
    Exit;
  AOffset := 0;
  APath := 'direct';
  if ABytes[0] = RELAY_MARKER then
  begin
    if (ACount < SizeOf(ARelayHeader) + SizeOf(AHeader) + SizeOf(AHandshake)) or
      (ABytes[1] <> RELAY_VERSION) then
      Exit;
    AOffset := SizeOf(ARelayHeader);
    APath := 'relay';
  end;
  if ABytes[AOffset] <> ProtocolVersion then
    Exit;
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  if AHeader.Kind = ProbePacket then
  begin
    // 探测包不含握手头。这里只记录公共头，命令解析和应答匹配归 Stable。
    ALine := Format('probe.udp_%s endpoint=%s:%d path=%s local_port=%d target_id=%s',
      [AStage, AEndpoint.IP, AEndpoint.Port, APath, ALocalPort, UIntToStr(AHeader.Target)]);
    if Assigned(AError) then
      ALine := ALine + ' error=' + AError.ClassName + ': ' + AError.Message;
    FHandshakeTrace(ALine);
    Exit;
  end;
  case AHeader.Kind of
    HelloPacket: AKind := 'hello';
    HelloAckPacket: AKind := 'hello_ack';
    StableHelloPacket: AKind := 'stable_hello';
    StableHelloAckPacket: AKind := 'stable_hello_ack';
  else
    Exit;
  end;
  ATick := GetTickCount64;
  APrefix := 'peer';
  if (AEndpoint.IP = FHandshakeTraceEndpoint.IP) and (AEndpoint.Port >= FHandshakeTraceEndpoint.Port)
    and (AEndpoint.Port <= FHandshakeTraceLastPort) then
    APrefix := 'discovery';
  Move(ABytes[AOffset + SizeOf(AHeader)], AHandshake, SizeOf(AHandshake));
  ALine := Format('%s.udp_%s endpoint=%s:%d kind=%s path=%s local_port=%d tick_ms=%s ' +
    'version=%d sender=%s boot_id=%s inbound_id=%s target_id=%s',
    [APrefix, AStage, AEndpoint.IP, AEndpoint.Port, AKind, APath, ALocalPort, UIntToStr(ATick),
     AHeader.Version, GUIDToString(AHandshake.PeerId), GUIDToString(AHandshake.BootId),
     UIntToStr(AHandshake.InboundId), UIntToStr(AHeader.Target)]);
  if AOffset <> 0 then
  begin
    Move(ABytes[0], ARelayHeader, SizeOf(ARelayHeader));
    ALogicalSource := RelayEndpoint(ARelayHeader.SrcIP, ARelayHeader.SrcPort[0],
      ARelayHeader.SrcPort[1]);
    ALogicalTarget := RelayEndpoint(ARelayHeader.DestIP, ARelayHeader.DestPort[0],
      ARelayHeader.DestPort[1]);
    ALine := ALine + Format(' logical_source=%s:%d logical_target=%s:%d',
      [ALogicalSource.IP, ALogicalSource.Port, ALogicalTarget.IP, ALogicalTarget.Port]);
  end;
  if Assigned(AError) then
    ALine := ALine + ' error=' + AError.ClassName + ': ' + AError.Message;
  FHandshakeTrace(ALine);
end;

{作用：缓存来自网络的 UDP 数据报。
 使用位置：Indy 监听线程收到数据时。
 实现方法：复制来源端点与载荷。推送模式在锁外调用输出 Pin，手动取包模式保留入队和唤醒。
 写入时间：2026-11-18 22:30（补注）。}
procedure TUdpTransport.UdpRead(AThread: TIdUDPListenerThread;
  const AData: TIdBytes; ABinding: TIdSocketHandle);
var
  BData: ICommData;
  AServer: TLocalServer;
  AReceiver: ICommReceiver;
  ASource: TPeerEndpoint;
  ADepth: Integer;
  AHighWaterMark: Integer;
  AWake: TEvent;
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEntry, ATraceDone, ASourceDone, APoolDone, ACopyDone, APinDone, AReceiveDone: Int64;
  APoolDiagnostics: ICommDataPoolDiagnostics;
  APoolTiming: TCommDataAcquireTiming;
{$ENDIF}
begin
{$IFDEF NETEL_RATE_TEST}
  TInterlocked.Add(FRateReceivedBytes, LinkRateBytes(Length(AData)));
{$ENDIF}
{$IFDEF STABLE_PTO_PATH_PROFILE}
  if Length(AData) > 0 then
    RecordPtoUdp(AData[0], Length(AData), False);
{$ENDIF}
{$IFDEF STABLE_LOOPBACK_TRACE}
  AEntry := TStopwatch.GetTimeStamp;
{$IFDEF STABLE_PACKET_TRACE}
  TraceStableFrame(TBytes(AData), Length(AData), 'indy-receive', AEntry, 0, 0);
  ATraceDone := TStopwatch.GetTimeStamp;
{$ELSE}
  ATraceDone := AEntry;
{$ENDIF}
{$ENDIF}
  {
  FLock.Acquire;
  try
    if FInbound.Count >= InboundQueueLimit then
    begin
      Inc(FDroppedDatagrams);
      Exit;
    end;
    ASource.IP := ABinding.PeerIP;
    ASource.Port := ABinding.PeerPort;
    BData := FPool.Acquire;
    BData.Endpoint := ASource;
    BData.SetPayload(TBytes(AData));
    FInbound.Enqueue(BData);
    if FInbound.Count > FInboundQueueHighWaterMark then
      FInboundQueueHighWaterMark := FInbound.Count;
    if FWake <> nil then
      FWake.SetEvent;
  finally
    FLock.Release;
  end;
  }

  ASource.IP := ABinding.PeerIP;
  ASource.Port := ABinding.PeerPort;
  AServer := TLocalServer(AThread.Server);
  TraceHandshake(ASource, TBytes(AData), Length(AData), 'received', ABinding.Port);
{$IFDEF STABLE_LOOPBACK_TRACE}
  ASourceDone := TStopwatch.GetTimeStamp;
{$ENDIF}
  BData := FPool.Acquire;
{$IFDEF STABLE_LOOPBACK_TRACE}
  APoolDone := TStopwatch.GetTimeStamp;
{$ENDIF}
  BData.Endpoint := ASource;
  BData.LocalSocketId := AServer.SocketId;
  BData.SetPayload(TBytes(AData));
  if AServer <> FServer then
  begin
    FSocketLock.Enter;
    try
      AReceiver := AServer.ProbePin;
    finally
      FSocketLock.Leave;
    end;
    if Assigned(AReceiver) then
    begin
      AReceiver.Receive(BData);
      Exit;
    end;
    // LAN 广播与应答始终只使用固定监听。
    if (Length(AData) >= SizeOf(TConnectionHeader)) and (AData[1] in [LanRequestPacket, LanResponsePacket]) then
      Exit;
  end;
{$IFDEF STABLE_LOOPBACK_TRACE}
  ACopyDone := TStopwatch.GetTimeStamp;
{$ENDIF}

  if (Length(AData) >= SizeOf(TConnectionHeader)) and
    (AData[0] = ProtocolVersion) and (AData[1] in [LanRequestPacket, LanResponsePacket]) then
  begin
    FLanPackets.PushItem(BData);
    Exit;
  end;

  if FPushReceive then
  begin
    AReceiver := GetReceiveOutPin;
{$IFDEF STABLE_LOOPBACK_TRACE}
    APinDone := TStopwatch.GetTimeStamp;
{$ENDIF}
    if AReceiver <> nil then
      AReceiver.Receive(BData);
{$IFDEF STABLE_LOOPBACK_TRACE}
    AReceiveDone := TStopwatch.GetTimeStamp;
    if Assigned(FDataTrace) and
      (AReceiveDone - AEntry >= TStopwatch.Frequency div 500) then
    begin
      FDataTrace(Format(
        'udp-read-slow start_qpc=%d trace_end_qpc=%d source_end_qpc=%d pool_end_qpc=%d copy_end_qpc=%d pin_end_qpc=%d end_qpc=%d',
        [AEntry, ATraceDone, ASourceDone, APoolDone, ACopyDone, APinDone, AReceiveDone]));
      if (APoolDone - ASourceDone >= TStopwatch.Frequency div 500) and
        Supports(FPool, ICommDataPoolDiagnostics, APoolDiagnostics) then
      begin
        APoolTiming := APoolDiagnostics.LastAcquireTiming;
        FDataTrace(Format(
          'udp-pool-slow start_qpc=%d pool_start_qpc=%d pool_local_qpc=%d pool_scan_qpc=%d pool_work_qpc=%d end_qpc=%d scanned=%d reused=%d',
          [AEntry, APoolTiming.StartQpc, APoolTiming.LocalQpc, APoolTiming.ScanQpc,
           APoolTiming.WorkQpc, APoolDone, APoolTiming.Scanned, Ord(APoolTiming.Reused)]));
      end;
{$IFNDEF STABLE_PACKET_TRACE}
      // 默认只标记本次慢回调对应的报文。
      TraceStableFrame(TBytes(AData), Length(AData), 'indy-receive-slow', AEntry, 0, 0);
{$ENDIF}
    end;
{$ENDIF}
    Exit;
  end;

  FInbound.Add(BData);
  ADepth := FInbound.Count;
  repeat
    AHighWaterMark := TInterlocked.CompareExchange(FInboundQueueHighWaterMark, 0, 0);
    if ADepth <= AHighWaterMark then
      Break;
  until TInterlocked.CompareExchange(FInboundQueueHighWaterMark, ADepth,
    AHighWaterMark) = AHighWaterMark;

  AWake := TEvent(TInterlocked.CompareExchange(FWake, nil, nil));
  if Assigned(AWake) then
    AWake.SetEvent;
end;

{ Purpose: Expose the UDP send input. Usage: Application wiring.
  Method: Return the transport's existing sender interface. }
{作用：提供 UDP 发送输入 Pin。
 使用位置：通讯栈连接外侧发送方向时。
 实现方法：返回本对象的发送接口。
 写入时间：2026-11-18 22:30（补注）。}
function TUdpTransport.GetSendInPin: ICommSender;
begin
  Result := Self;
end;

{ Purpose: Connect the receive output. Usage: Application wiring and shutdown.
  Method: Store the next receiver for owner-thread delivery. }
{作用：设置 UDP 接收输出 Pin。
 使用位置：通讯栈接线和关闭时。
 实现方法：保存或解除下一层接收接口。
 写入时间：2026-11-18 22:30（补注）。}
procedure TUdpTransport.SetReceiveOutPin(const APin: ICommReceiver);
var
  APrevious: ICommReceiver;
begin
  // 监听线程可能正在读取该接口。锁内仅交换引用，释放旧引用留在锁外。
  FInbound.Lock;
  try
    APrevious := FReceiver;
    FReceiver := APin;
  finally
    FInbound.Unlock;
  end;
  APrevious := nil;
end;

{作用：取得当前 UDP 接收输出 Pin 的强引用。
 使用位置：UDP 监听线程在推送模式下准备交付时。
 实现方法：短锁内复制接口，锁外通过该引用调用接收方。
 写入时间：2026-11-22 06:53。}
function TUdpTransport.GetReceiveOutPin: ICommReceiver;
begin
  FInbound.Lock;
  try
    Result := FReceiver;
  finally
    FInbound.Unlock;
  end;
end;

{$IFDEF STABLE_UDP_SEND_PROFILE}
{作用：累计 UDP 发送耗时并记录超过阈值的单次调用。
 使用位置：SendTo 成功返回，且已经离开发送锁。
 实现方法：线程本地累计计数和 QPC 周期，每秒汇总；慢调用另记时间边界和包号。
 写入时间：2026-11-23 08:24。}
procedure TUdpTransport.RecordSendProfile(const ABytes: TBytes; ACount: Integer;
  AStarted, AFinished: Int64; const AItem: TUdpSendItem);
var
  AQueueTicks, ASendTicks, ASlowTicks, AFrequency: Int64;
  AHeader: TConnectionHeader;
  ADataHeader: TStableDataHeader;
  AIsData: Boolean;
  AFrameKind: Byte;
  APacketNo, AChannelId: UInt64;

  {作用：以微秒表示 QPC 周期。
   使用位置：慢调用和统计窗的日志格式化。
   实现方法：按当前机器的 QPC 频率换算。
   写入时间：2026-11-23 08:24。}
  function ToMicroseconds(ATicks: Int64): Int64;
  begin
    Result := ATicks * 1000000 div AFrequency;
  end;

begin
  AFrequency := TStopwatch.Frequency;
  ASlowTicks := AFrequency * UDP_SEND_PROFILE_SLOW_MS div 1000;
  AQueueTicks := AItem.DequeuedAt - AItem.QueuedAt;
  ASendTicks := AFinished - AStarted;
  AHeader.Target := 0;
  AFrameKind := 0;
  if ACount > SizeOf(AHeader) then
  begin
    Move(ABytes[0], AHeader, SizeOf(AHeader));
    if (AHeader.Version = ProtocolVersion) and (AHeader.Kind = StablePacket) then
      AFrameKind := ABytes[SizeOf(AHeader)];
  end;
  AIsData := (AFrameKind = StableDataFrame) and
    (ACount >= SizeOf(AHeader) + SizeOf(ADataHeader));

  if AUdpSendProfile.Owner <> Pointer(Self) then
  begin
    AUdpSendProfile := Default(TUdpSendProfile);
    AUdpSendProfile.Owner := Pointer(Self);
  end;
  if AUdpSendProfile.WindowStart = 0 then
    AUdpSendProfile.WindowStart := AStarted;

  Inc(AUdpSendProfile.Datagrams);
  Inc(AUdpSendProfile.Bytes, ACount);
  Inc(AUdpSendProfile.QueueTicks, AQueueTicks);
  Inc(AUdpSendProfile.SendTicks, ASendTicks);
  if AQueueTicks > AUdpSendProfile.MaxQueueTicks then
    AUdpSendProfile.MaxQueueTicks := AQueueTicks;
  if AItem.QueueDepth > AUdpSendProfile.MaxQueueDepth then
    AUdpSendProfile.MaxQueueDepth := AItem.QueueDepth;
  if ASendTicks > AUdpSendProfile.MaxSendTicks then
    AUdpSendProfile.MaxSendTicks := ASendTicks;
  if AIsData then
  begin
    Inc(AUdpSendProfile.DataDatagrams);
    Inc(AUdpSendProfile.DataBytes, ACount);
    Inc(AUdpSendProfile.DataSendTicks, ASendTicks);
  end;
  if ASendTicks >= ASlowTicks then
  begin
    Inc(AUdpSendProfile.SlowSendCalls);
    Inc(AUdpSendProfile.SlowSendTicks, ASendTicks);
  end;

  if ASendTicks >= ASlowTicks then
  begin
    APacketNo := 0;
    AChannelId := 0;
    if AIsData then
    begin
      Move(ABytes[SizeOf(AHeader)], ADataHeader, SizeOf(ADataHeader));
      APacketNo := ADataHeader.PacketNo;
      AChannelId := ADataHeader.ChannelId;
    end;
    FDataTrace(Format(
      'udp-send-live-slow thread_id=%d kind=%d generation=%s packet=%d channel=%d bytes=%d ' +
      'queued_qpc=%d dequeued_qpc=%d start_qpc=%d send_end_qpc=%d frequency=%d ' +
      'queue_us=%d queue_depth=%d sendto_us=%d',
      [GetCurrentThreadId, AFrameKind, IntToHex(AHeader.Target, 16), APacketNo,
       AChannelId, ACount, AItem.QueuedAt, AItem.DequeuedAt, AStarted, AFinished,
       AFrequency, ToMicroseconds(AQueueTicks), AItem.QueueDepth, ToMicroseconds(ASendTicks)]));
  end;

  if AFinished - AUdpSendProfile.WindowStart >= AFrequency then
  begin
    FDataTrace(Format(
      'udp-send-profile thread_id=%d start_qpc=%d end_qpc=%d frequency=%d elapsed_us=%d ' +
      'datagrams=%d udp_bytes=%d data_datagrams=%d data_udp_bytes=%d ' +
      'queue_wait_us=%d queue_max_us=%d queue_depth_max=%d sendto_us=%d data_sendto_us=%d ' +
      'sendto_max_us=%d slow_sendto_count=%d slow_sendto_us=%d',
      [GetCurrentThreadId, AUdpSendProfile.WindowStart, AFinished, AFrequency,
       ToMicroseconds(AFinished - AUdpSendProfile.WindowStart),
       AUdpSendProfile.Datagrams, AUdpSendProfile.Bytes,
       AUdpSendProfile.DataDatagrams, AUdpSendProfile.DataBytes,
       ToMicroseconds(AUdpSendProfile.QueueTicks), ToMicroseconds(AUdpSendProfile.MaxQueueTicks),
       AUdpSendProfile.MaxQueueDepth, ToMicroseconds(AUdpSendProfile.SendTicks),
       ToMicroseconds(AUdpSendProfile.DataSendTicks), ToMicroseconds(AUdpSendProfile.MaxSendTicks),
       AUdpSendProfile.SlowSendCalls, ToMicroseconds(AUdpSendProfile.SlowSendTicks)]));
    AUdpSendProfile := Default(TUdpSendProfile);
    AUdpSendProfile.Owner := Pointer(Self);
    AUdpSendProfile.WindowStart := AFinished;
  end;
end;
{$ENDIF}

{作用：立即尝试发送实时数据报。使用位置：普通会话发送 Pin。
 实现方法：共用原 UDP 绑定，目标地址在栈上构造，不进入 FIFO 或重试，不访问发送线程地址缓存。
 写入时间：2026-12-11 17:55。}
procedure TUdpTransport.SendRealtime(const AData: ICommData);
var
  AServer: TLocalServer;
  AAddress: Winapi.WinSock.TSockAddrIn;
  ATarget: TPeerEndpoint;
  ABytes: TBytes;
  ACount: Integer;
begin
  AData.DeliveryAccepted := False;
  if TInterlocked.CompareExchange(FSendClosing, 0, 0) <> 0 then
    Exit;
  ATarget := AData.Endpoint;
  AAddress := Default(Winapi.WinSock.TSockAddrIn);
  AAddress.sin_family := AF_INET;
  AAddress.sin_port := IdWinsock2.htons(ATarget.Port);
  if (ATarget.Port = 0) or (Pos(#0, ATarget.IP) <> 0) or
    (InetPtonW(AF_INET, PWideChar(ATarget.IP), @AAddress.sin_addr) <> 1) then
    Exit;
  AData.BorrowDatagram(ABytes, ACount);
  if (ACount <= 0) or (ACount > MaxIPv4UdpPayload) then
    Exit;
  AServer := AcquireServer(AData.LocalSocketId);
  if not Assigned(AServer) then
    Exit;
  try
    RecordOutboundAddress(ATarget.IP);
    AData.DeliveryAccepted := IdWinsock2.sendto(AServer.Bindings[0].Handle, ABytes[0], ACount, 0,
      IdWinsock2.PSockAddr(@AAddress), SizeOf(AAddress)) = ACount;
  finally
    ReleaseServer(AServer);
  end;
{$IFDEF NETEL_RATE_TEST}
  if AData.DeliveryAccepted then
    TInterlocked.Add(FRateSentBytes, LinkRateBytes(ACount));
{$ENDIF}
end;

{作用：提交 UDP 发送报文。
 使用位置：Stable 或独立诊断调用 UDP 发送输入 Pin 时。
 实现方法：校验长度并将强引用加入 UDP 队列，发送线程登记等待后才唤醒。
 写入时间：2026-11-18 22:30（补注）。}
procedure TUdpTransport.Send(const AData: ICommData);
var
  AItems: TList<TUdpSendItem>;
  AItem: TUdpSendItem;
  AClosing, AWake: Boolean;
begin
  if AData.PayloadSize > MaxIPv4UdpPayload then
    raise EArgumentException.Create('Payload exceeds the IPv4 UDP length limit');
  if not AData.RequiresStable and AData.Context.RealtimeDatagram then
  begin
    SendRealtime(AData);
    Exit;
  end;
  AItem.Data := AData;
{$IFDEF STABLE_UDP_SEND_PROFILE}
  AItem.QueuedAt := TStopwatch.GetTimeStamp;
  AItem.DequeuedAt := 0;
  AItem.QueueDepth := 0;
{$ENDIF}
  AWake := False;
  AItem.Server := AcquireServer(AData.LocalSocketId);
  if not Assigned(AItem.Server) then
  begin
    AData.DeliveryAccepted := False;
    Exit;
  end;
  try
    AItems := FOutbound.LockList;
    try
      AClosing := FSendClosing <> 0;
      if not AClosing then
      begin
        AItems.Add(AItem);
        AItem.Server := nil;
        AWake := FSendWaiting;
        FSendWaiting := False;
      end;
    finally
      FOutbound.UnlockList;
    end;
  finally
    ReleaseServer(AItem.Server);
  end;
  if AClosing then
    raise EInvalidOpException.Create('UDP send input is closed');
  if AWake then
    FSendWake.SetEvent;
end;

{作用：批量移交 UDP 出站队首报文。
 使用位置：UDP 发送线程发完上一批后。
 实现方法：一次锁定共享列表，按 FIFO 移交强引用并移除前缀。空队列时在同一锁内登记等待。
 写入时间：2026-11-23 09:03。}
function TUdpTransport.TakeOutbound(out AClosing: Boolean): Boolean;
var
  AItems: TList<TUdpSendItem>;
  ACount, AIndex: Integer;
{$IFDEF STABLE_UDP_SEND_PROFILE}
  AItem: TUdpSendItem;
{$ENDIF}
begin
  AItems := FOutbound.LockList;
  try
    AClosing := FSendClosing <> 0;
    ACount := AItems.Count;
    Result := ACount > 0;
    FSendWaiting := not Result and not AClosing;
    if not Result then
      Exit;
    if ACount > UDP_SEND_BATCH_SIZE then
      ACount := UDP_SEND_BATCH_SIZE;
    for AIndex := 0 to ACount - 1 do
    begin
{$IFDEF STABLE_UDP_SEND_PROFILE}
      AItem := AItems[AIndex];
      AItem.QueueDepth := AItems.Count - AIndex;
      FSendBatch.Add(AItem);
{$ELSE}
      FSendBatch.Add(AItems[AIndex]);
{$ENDIF}
    end;
    AItems.DeleteRange(0, ACount);
  finally
    FOutbound.UnlockList;
  end;
end;

{作用：按入队顺序发完当前批次。
 使用位置：UDP 发送线程释放共享队列锁后。
 实现方法：记录批次出队时间，逐条发送并释放用完的接口引用，保留列表容量。
 写入时间：2026-11-23 10:04。}
procedure TUdpTransport.SendBatch;
var
  AItem: TUdpSendItem;
  AIndex: Integer;
{$IFDEF STABLE_UDP_SEND_PROFILE}
  ADequeuedAt: Int64;
{$ENDIF}
begin
{$IFDEF STABLE_UDP_SEND_PROFILE}
  ADequeuedAt := TStopwatch.GetTimeStamp;
{$ENDIF}
  for AIndex := 0 to FSendBatch.Count - 1 do
  begin
    AItem := FSendBatch[AIndex];
    FSendBatch[AIndex] := Default(TUdpSendItem);
{$IFDEF STABLE_UDP_SEND_PROFILE}
    AItem.DequeuedAt := ADequeuedAt;
{$ENDIF}
    try
      SendQueuedDatagram(AItem);
    finally
      ReleaseServer(AItem.Server);
    end;
    AItem.Data := nil;
  end;
  FSendBatch.DeleteRange(0, FSendBatch.Count);
end;

{作用：消费 UDP 待发报文并独占实际发送调用。
 使用位置：UDP 绑定成功后启动的工作线程。
 实现方法：每轮取一批并在锁外发送，空闲时等待，关闭入口后继续排空已接纳报文。
 写入时间：2026-11-23 09:03。}
procedure TUdpTransport.SendLoop;
var
  AClosing: Boolean;
begin
  while True do
  begin
    if TakeOutbound(AClosing) then
      SendBatch
    else if AClosing then
      Exit
    else
      FSendWake.WaitFor(UDP_SEND_IDLE_MS);
  end;
end;

{作用：关闭 UDP 发送入口并等待工作线程结束。
 使用位置：通讯栈停止向 UDP 投递以后，释放绑定和诊断回调以前。
 实现方法：与入队检查互斥发布关闭标记，锁外唤醒并等待已经接纳的工作排空。
 写入时间：2026-11-23 09:03。}
procedure TUdpTransport.StopSending;
begin
  if not Assigned(FSendThread) then
    Exit;
  FOutbound.LockList;
  try
    TInterlocked.Exchange(FSendClosing, 1);
  finally
    FOutbound.UnlockList;
  end;
  FSendWake.SetEvent;
  FSendThread.WaitFor;
  FreeAndNil(FSendThread);
end;

{作用：执行单个出队报文的发送和暂时错误恢复。
 使用位置：UDP 发送工作线程取到报文后。
 实现方法：暂时缺少套接字资源时保留当前报文并稍后重试，终态错误由 UDP 记录。
 写入时间：2026-11-23 09:03。}
procedure TUdpTransport.SendQueuedDatagram(const AItem: TUdpSendItem);
var
  ALine: string;
begin
  repeat
    try
      SendDatagram(AItem);
      Exit;
    except
      on AError: Exception do
      begin
        if not ((AError is EIdSocketError) and
          ((EIdSocketError(AError).LastError = Id_WSAEWOULDBLOCK) or
           (EIdSocketError(AError).LastError = Id_WSAENOBUFS)) and
          (TInterlocked.CompareExchange(FSendClosing, 0, 0) = 0)) then
        begin
          ALine := Format('udp-send-error endpoint=%s:%d %s: %s',
            [AItem.Data.Endpoint.IP, AItem.Data.Endpoint.Port, AError.ClassName, AError.Message]);
          OutputDebugString(PChar(ALine));
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE)}
          if Assigned(FDataTrace) then
            FDataTrace(ALine);
{$IFEND}
          Exit;
        end;
      end;
    end;
    TThread.Sleep(UDP_SEND_IDLE_MS);
  until False;
end;

{作用：向 UDP 目标端点发送，复用最近成功发送过的 IPv4 地址。
 使用位置：UDP 发送线程，借用报文内容后。
 实现方法：缓存未命中时由 Indy 发送并尝试保存地址，命中时在相同绑定上用 Winsock 发送并保留 Indy 错误类型。
 写入时间：2026-12-07 22:08。}
procedure TUdpTransport.SendToEndpoint(ABinding: TIdSocketHandle;
  const ATarget: TPeerEndpoint; const ABytes: TBytes; ACount: Integer);
var
  AAddress: Winapi.WinSock.TSockAddrIn;
  ASent, AError: Integer;
begin
  RecordOutboundAddress(ATarget.IP);
  if (ACount = 0) or (FLastSendIP = '') or (ATarget.IP <> FLastSendIP) then
  begin
    ABinding.SendTo(ATarget.IP, ATarget.Port, TIdBytes(ABytes), 0, ACount, Id_IPv4);
    if (ACount > 0) and (Pos(#0, ATarget.IP) = 0) and
      (InetPtonW(AF_INET, PWideChar(ATarget.IP), @AAddress.sin_addr) = 1) then
    begin
      FLastSendIPv4 := AAddress.sin_addr.S_addr;
      FLastSendIP := ATarget.IP;
    end;
    Exit;
  end;

  AAddress := Default(Winapi.WinSock.TSockAddrIn);
  AAddress.sin_family := AF_INET;
  AAddress.sin_addr.S_addr := FLastSendIPv4;
  AAddress.sin_port := IdWinsock2.htons(ATarget.Port);
  ASent := IdWinsock2.sendto(ABinding.Handle, ABytes[0], ACount, 0,
    IdWinsock2.PSockAddr(@AAddress), SizeOf(AAddress));
  if ASent = Id_SOCKET_ERROR then
  begin
    AError := GStack.WSGetLastError;
    if AError = Id_WSAEMSGSIZE then
      raise EIdPackageSizeTooBig.Create(RSPackageSizeTooBig);
    GStack.RaiseSocketError(AError);
  end;
  if ASent <> ACount then
    raise EIdNotAllBytesSent.Create(RSNotAllBytesSent);
end;

{作用：启用 UDP 目的 IPv4 观察。使用位置：中继候选在通讯路径启动前。
 实现方法：仅支持转发的实例分配记录表。写入时间：2026-12-13 13:35。}
procedure TUdpTransport.EnableOutboundHistory;
begin
  if not Assigned(FOutboundAddresses) then
    FOutboundAddresses := TDictionary<string, Byte>.Create;
end;

{作用：记录已经向哪个地址提交报文。使用位置：普通和实时 UDP 发送入口。
 实现方法：在套接字发送前登记，表满后停止给出首包证明。写入时间：2026-12-13 13:35。}
procedure TUdpTransport.RecordOutboundAddress(const AIP: string);
const
  ADDRESS_LIMIT = 4096;
begin
  if not Assigned(FOutboundAddresses) then
    Exit;
  TMonitor.Enter(FOutboundAddresses);
  try
    if not FOutboundHistoryFull and not FOutboundAddresses.ContainsKey(AIP) then
      if FOutboundAddresses.Count < ADDRESS_LIMIT then
        FOutboundAddresses.Add(AIP, 0)
      else
        FOutboundHistoryFull := True;
  finally
    TMonitor.Exit(FOutboundAddresses);
  end;
end;

{作用：确认套接字从未向某个地址提交包。使用位置：公网入站探测验证。
 实现方法：读取有界进程期记录，缺失或不完整时拒绝出具证明。
 写入时间：2026-12-13 13:35。}
function TUdpTransport.CanConfirmUncontacted(const AIP: string): Boolean;
begin
  if not Assigned(FOutboundAddresses) then
    Exit(False);
  TMonitor.Enter(FOutboundAddresses);
  try
    Result := not FOutboundHistoryFull and not FOutboundAddresses.ContainsKey(AIP);
  finally
    TMonitor.Exit(FOutboundAddresses);
  end;
end;

{作用：从已绑定的 UDP 端口发送一个完整数据报。
 使用位置：UDP 唯一的发送工作线程，队列锁已经释放。
 实现方法：借用报文的连续有效数据，围绕按端点发送的边界记录慢阶段。
 写入时间：2026-11-23 09:03。}
procedure TUdpTransport.SendDatagram(const AItem: TUdpSendItem);
var
  ATarget: TPeerEndpoint;
  ABytes: TBytes;
  ACount: Integer;
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE) OR DEFINED(STABLE_PTO_PATH_PROFILE)}
  AStarted, AFinished: Int64;
{$IFEND}
{$IFDEF STABLE_LOOPBACK_TRACE}
{$IFDEF STABLE_PACKET_TRACE}
  AStage: string;
{$ELSE}
  AEntry, AEnd: Int64;
{$ENDIF}
{$ENDIF}
begin
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND NOT DEFINED(STABLE_PACKET_TRACE)}
  AEntry := TStopwatch.GetTimeStamp;
{$IFEND}
  ATarget := AItem.Data.Endpoint;
  AItem.Data.BorrowDatagram(ABytes, ACount);
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE) OR DEFINED(STABLE_PTO_PATH_PROFILE)}
  AStarted := TStopwatch.GetTimeStamp;
{$IFEND}
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
  AStage := 'send-error';
  try
{$IFEND}
    try
      SendToEndpoint(AItem.Server.Bindings[0], ATarget, ABytes, ACount);
    except
      on AError: Exception do
      begin
        TraceHandshake(ATarget, ABytes, ACount, 'send_error', AItem.Server.Bindings[0].Port, AError);
        raise;
      end;
    end;
    TraceHandshake(ATarget, ABytes, ACount, 'sent', AItem.Server.Bindings[0].Port);
{$IFDEF NETEL_RATE_TEST}
    TInterlocked.Add(FRateSentBytes, LinkRateBytes(ACount));
{$ENDIF}
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND DEFINED(STABLE_PACKET_TRACE)}
    AStage := 'send-return';
  finally
    AFinished := TStopwatch.GetTimeStamp;
    TraceStableFrame(ABytes, ACount, AStage, AStarted, AStarted, AFinished);
  end;
{$ELSE}
{$IF DEFINED(STABLE_LOOPBACK_TRACE) OR DEFINED(STABLE_UDP_SEND_PROFILE) OR DEFINED(STABLE_PTO_PATH_PROFILE)}
  AFinished := TStopwatch.GetTimeStamp;
{$IFEND}
{$IFEND}
{$IFDEF STABLE_PTO_PATH_PROFILE}
  if ACount > 0 then
    RecordPtoUdp(ABytes[0], ACount, True, AStarted, AFinished);
{$ENDIF}
{$IFDEF STABLE_UDP_SEND_PROFILE}
  if Assigned(FDataTrace) then
    RecordSendProfile(ABytes, ACount, AStarted, AFinished, AItem);
{$ENDIF}
{$IF DEFINED(STABLE_LOOPBACK_TRACE) AND NOT DEFINED(STABLE_PACKET_TRACE)}
  AEnd := TStopwatch.GetTimeStamp;
  if Assigned(FDataTrace) and (AEnd - AEntry >= TStopwatch.Frequency div 500) then
  begin
    FDataTrace(Format('udp-send-slow start_qpc=%d prepared_qpc=%d lock_qpc=%d send_end_qpc=%d end_qpc=%d bytes=%d',
      [AEntry, AStarted, AStarted, AFinished, AEnd, ACount]));
    TraceStableFrame(ABytes, ACount, 'send-slow', AEntry, AStarted, AFinished);
  end;
{$IFEND}
end;

{ Purpose: Deliver a batch. Usage: The owner thread pumps incoming datagrams.
  Method: Remove each queued reference under lock and call upstream outside it. }
{作用：登记 UDP 入站唤醒事件。
 使用位置：通讯线程接管 UDP 收包队列时。
 实现方法：原子发布借用事件，已有数据时立即通知。
 写入时间：2026-11-18 22:30（补注）。}
procedure TUdpTransport.WakeOnReceive(AWake: TEvent);
begin
  TInterlocked.Exchange(FWake, Pointer(AWake));
  if Assigned(AWake) and (FInbound.Count > 0) then
    AWake.SetEvent;
end;

{ Purpose: Drain one receive batch. Usage: Communications worker.
  Method: Deliver up to the requested budget in FIFO order. }
{作用：将一批 UDP 报文送到 Stable 唯一接收 Pin。
 使用位置：通讯线程的收包轮次。
 实现方法：限制每轮数量，移除队首后调用接收接口，剩余项留待下一轮。
 写入时间：2026-11-18 22:30（补注）。}
procedure TUdpTransport.Pump(AMaxDatagrams: Integer);
var
  AData: ICommData;
  AIndex: Integer;
begin
{
  for AIndex := 1 to AMaxDatagrams do
  begin
    FLock.Acquire;
    try
      if FInbound.Count = 0 then
        Exit;
      AData := FInbound.Dequeue;
    finally
      FLock.Release;
    end;
    if FReceiver <> nil then
      FReceiver.Receive(AData);
  end;
  FLock.Acquire;
  try
    if (FWake <> nil) and (FInbound.Count > 0) then
      FWake.SetEvent;
  finally
    FLock.Release;
  end;
}

  // 只有本消费者删除队首，监听线程只在尾部追加。
  for AIndex := 1 to AMaxDatagrams do
  begin
    if FInbound.Count = 0 then
      Exit;
    AData := FInbound[0] as ICommData;
    FInbound.Delete(0);
    if Assigned(FReceiver) then
      FReceiver.Receive(AData);
  end;
end;

{ Purpose: Report queue overflow. Usage: The owner thread reads diagnostics.
  Method: Preserve the diagnostic interface for application queue drops. }
{作用：读取 UDP 入站队列丢包数。
 使用位置：通讯诊断取数时。
 实现方法：入站队列不主动按容量丢弃，保留诊断接口并返回零。
 写入时间：2026-11-18 22:30（补注）。}
function TUdpTransport.DroppedDatagrams: UInt64;
begin
  Result := 0;
end;

{作用：读取 UDP 应用入站队列当前深度。
 使用位置：吞吐诊断每秒采样 UDP 接收拥塞状态。
 实现方法：在队列锁内读取当前元素数。
 写入时间：2026-11-20 03:30。}
function TUdpTransport.InboundQueueDepth: Integer;
begin
  Result := FInbound.Count;
end;

{作用：读取 UDP 应用入站队列运行以来的最大深度。
 使用位置：吞吐诊断每秒采样 UDP 接收拥塞状态。
 实现方法：原子读取历次入队后采样深度的最大值。
 写入时间：2026-11-20 03:30。}
function TUdpTransport.InboundQueueHighWaterMark: Integer;
begin
  Result := TInterlocked.CompareExchange(FInboundQueueHighWaterMark, 0, 0);
end;

{$IFDEF NETEL_RATE_TEST}
{作用：读取本次运行的收发字节累计。使用位置：通讯线程的速率采样。
 实现方法：用原子读取得 UDP 线程分别写入的计数。写入时间：2026-12-07 22:25。}
procedure TUdpTransport.ReadLinkRateBytes(out ASent, AReceived: Int64);
begin
  ASent := TInterlocked.Read(FRateSentBytes);
  AReceived := TInterlocked.Read(FRateReceivedBytes);
end;
{$ENDIF}

end.
