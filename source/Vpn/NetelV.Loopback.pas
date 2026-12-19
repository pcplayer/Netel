unit NetelV.Loopback;

interface

uses
  System.SysUtils, Winapi.WinSock2, NetelV.Protocol, NetelV.Wintun, NetelV.Lan;

type
  TNetelVLoopback = class
  private
    // 拥有循环的线程独占套接字、驱动、租约与全部防重放状态。
    FSocket: TSocket;
    FReadEvent: WSAEVENT;
    FWinsockStarted: Boolean;
    FReplyPort: Word;
    FTunnelSequence: UInt64;
    FTunnelReplay: TNetelVReplayWindow;
    FAdapter: TNetelVWintun;
    FLan: TNetelVLan;
    FConfig: TNetelVStart;
    FPort: Word;
    FControllerPort: Word;
    FP2PPort: Word;
    FDeadline: UInt64;
    FStopping: Boolean;
    FLastError, FReservedAddress: string;
    procedure BindSocket(APort: Word);
    function GetTunnelReady: Boolean;
    procedure Reply(ACommand: TNetelVCommand; const APayload: TBytes);
    procedure ReplyError(const AMessage: string);
    procedure StartTunnel(const APayload: TBytes);
    procedure DeliverDatagram(const ADatagram: TBytes);
    function PumpLoopback: Boolean;
    function PumpWintun: Boolean;
  public
    constructor Create(const ABootstrap: TNetelVBootstrap); overload;
    constructor Create(APort: Word); overload;
    constructor Create(APort: Word; const ALan: TNetelVLan); overload;
    destructor Destroy; override;
    procedure Run(const AStopRequested: TFunc<Boolean> = nil; const AProgress: TProc = nil);
    property Port: Word read FPort;
    property ControllerPort: Word read FControllerPort;
    property TunnelReady: Boolean read GetTunnelReady;
    property ReservedAddress: string read FReservedAddress;
    property LastError: string read FLastError;
  end;

implementation

uses
  Winapi.Windows, System.SyncObjs, NetelV.IpConfig;

const
  MaxPacketsPerBatch = 32;
  LAN_CHECK_MS = 2000;

{作用：生成严格限定本机的 UDP 端点。
 使用位置：建立回环套接字。实现方法：固定 127.0.0.1，只替换端口。
 写入时间：2026-12-11 01:53。}
function LoopbackAddress(APort: Word): TSockAddrIn;
begin
  Result := Default(TSockAddrIn);
  Result.sin_family := AF_INET;
  Result.sin_addr.S_addr := htonl(INADDR_LOOPBACK);
  Result.sin_port := htons(APort);
end;

{作用：报告 Winsock 调用失败。
 使用位置：套接字配置。实现方法：在失败返回后立即获取线程错误码。
 写入时间：2026-12-11 01:53。}
procedure CheckSocket(ACode: Integer; const AOperation: string);
begin
  if ACode = SOCKET_ERROR then
    RaiseLastOSError(WSAGetLastError, AOperation);
end;

{作用：保留命令行联调的启动方式。
 使用位置：管道启动验证。实现方法：独占绑定临时端口，固定管道指定的客户端。
 写入时间：2026-12-11 01:53。}
constructor TNetelVLoopback.Create(const ABootstrap: TNetelVBootstrap);
begin
  inherited Create;
  BindSocket(0);
  FControllerPort := ABootstrap.ControllerPort;
end;

{作用：作为独立外挂监听指定端口。
 使用位置：VCL 工作线程。实现方法：等待首个有效的本机启动命令。
 写入时间：2026-12-11 02:51。}
constructor TNetelVLoopback.Create(APort: Word);
begin
  inherited Create;
  BindSocket(APort);
end;

{作用：固定本轮局域网策略。使用位置：VCL 监听线程。实现方法：创建套接字并保存值副本。
 写入时间：2026-12-11 12:12。}
constructor TNetelVLoopback.Create(APort: Word; const ALan: TNetelVLan);
begin
  Create(APort);
  FLan := ALan;
end;

{作用：初始化并独占绑定 IPv4 回环 UDP。
 使用位置：两个启动入口。实现方法：固定本机地址并启用非阻塞收发。
 写入时间：2026-12-11 02:51。}
procedure TNetelVLoopback.BindSocket(APort: Word);
var
  AData: TWSAData;
  AAddress: TSockAddrIn;
  ALength, AEnabled, ACode: Integer;
  ANonBlocking: u_long;
begin
  FSocket := INVALID_SOCKET;
  ACode := WSAStartup($0202, AData);
  if ACode <> 0 then
    RaiseLastOSError(ACode, 'WSAStartup');
  FWinsockStarted := True;
  FSocket := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if FSocket = INVALID_SOCKET then
    RaiseLastOSError(WSAGetLastError, 'socket');
  AEnabled := 1;
  CheckSocket(setsockopt(FSocket, SOL_SOCKET, Integer(SO_EXCLUSIVEADDRUSE),
    PAnsiChar(@AEnabled), SizeOf(AEnabled)), 'SO_EXCLUSIVEADDRUSE');
  AAddress := LoopbackAddress(APort);
  CheckSocket(bind(FSocket, TSockAddr(AAddress), SizeOf(AAddress)), 'UDP loopback bind');
  ALength := SizeOf(AAddress);
  CheckSocket(getsockname(FSocket, TSockAddr(AAddress), ALength), 'getsockname');
  FPort := ntohs(AAddress.sin_port);
  ANonBlocking := 1;
  CheckSocket(ioctlsocket(FSocket, Longint(FIONBIO), ANonBlocking), 'FIONBIO');
  FReadEvent := WSACreateEvent;
  if FReadEvent = 0 then
    RaiseLastOSError(WSAGetLastError, 'WSACreateEvent');
  CheckSocket(WSAEventSelect(FSocket, FReadEvent, FD_READ), 'WSAEventSelect');
end;

{作用：报告 Wintun 隧道是否已配置。
 使用位置：工作线程采集界面状态。实现方法：以当前拥有的驱动会话为准。
 写入时间：2026-12-11 02:51。}
function TNetelVLoopback.GetTunnelReady: Boolean;
begin
  Result := Assigned(FAdapter);
end;

{作用：清理本地会话。
 使用位置：进程正常或出错退出。实现方法：回收驱动、网络句柄和内存中的密钥。
 写入时间：2026-12-11 01:53。}
destructor TNetelVLoopback.Destroy;
begin
  FAdapter.Free;
  if FSocket <> INVALID_SOCKET then
    closesocket(FSocket);
  if FReadEvent <> 0 then
    WSACloseEvent(FReadEvent);
  if FWinsockStarted then
    WSACleanup;
  FillChar(FConfig, SizeOf(FConfig), 0);
  inherited Destroy;
end;

{作用：在本机回环发送一个回环报文。
 使用位置：回复状态和转交加密数据包。实现方法：单次非阻塞发送，队满丢整包。
 写入时间：2026-12-11 01:53。}
procedure TNetelVLoopback.Reply(ACommand: TNetelVCommand; const APayload: TBytes);
var
  AFrame: TBytes;
  ACode: Integer;
  AAddress: TSockAddrIn;
begin
  AFrame := EncodeNetelVLocal(nvFromHelper, ACommand, APayload);
  if ACommand = nvDatagram then
    AAddress := LoopbackAddress(FControllerPort)
  else
    AAddress := LoopbackAddress(FReplyPort);
  if sendto(FSocket, AFrame[0], Length(AFrame), 0, PSockAddr(@AAddress),
    SizeOf(AAddress)) <> SOCKET_ERROR then
    Exit;
  ACode := WSAGetLastError;
  if (ACode <> WSAEWOULDBLOCK) and (ACode <> WSAENOBUFS) and (ACode <> WSAECONNRESET) then
    RaiseLastOSError(ACode, 'UDP loopback send');
end;

{作用：向启动者报告可显示的错误。
 使用位置：配置失败。实现方法：以回环协议发送 UTF-8 文本。
 写入时间：2026-12-11 01:53。}
procedure TNetelVLoopback.ReplyError(const AMessage: string);
var
  AText: TBytes;
begin
  FLastError := AMessage;
  // 限制 UTF-16 单元数量，编码后仍可放入一个状态报文。
  AText := TEncoding.UTF8.GetBytes(Copy(AMessage, 1, 360));
  Reply(nvError, AText);
end;

{作用：将校验后的 IPv4 参数应用到 Wintun。
 使用位置：处理 Start。实现方法：校验首份配置，同参数重试返回既有结果。
 写入时间：2026-12-11 01:53。}
procedure TNetelVLoopback.StartTunnel(const APayload: TBytes);
var
  AConfig: TNetelVStart;
begin
  if (Length(APayload) <> SizeOf(AConfig)) and
    (Length(APayload) <> SizeOf(AConfig) + SizeOf(FP2PPort)) then
  begin
    ReplyError('Invalid NetelV Start payload');
    Exit;
  end;
  Move(APayload[0], AConfig, SizeOf(AConfig));
  try
    if not ValidNetelVStart(AConfig) then
    begin
      ReplyError('Invalid NetelV IPv4 endpoints or keys');
      Exit;
    end;
    if Assigned(FAdapter) then
    begin
      if not CompareMem(@AConfig, @FConfig, SizeOf(AConfig)) then
      begin
        ReplyError('A different NetelV tunnel is already configured');
        Exit;
      end;
    end
    else
    begin
      try
        FReservedAddress := FLan.ClientAddressText(AConfig);
        if FLan.Mode <> lmOff then
        begin
          FLan := TNetelVLan.Parse(FLan.Mode, FReservedAddress + '/' + IntToStr(FLan.Prefix));
          FLan.Validate(AConfig);
        end;
        FAdapter := TNetelVWintun.Create(AConfig, FLan);
      except
        on AError: Exception do
        begin
          ReplyError(AError.Message);
          Exit;
        end;
      end;
      FConfig := AConfig;
      if Length(APayload) > SizeOf(AConfig) then
        Move(APayload[SizeOf(AConfig)], FP2PPort, SizeOf(FP2PPort));
    end;
    FControllerPort := FReplyPort;
    FDeadline := GetTickCount64 + NetelVLeaseMs;
    FLastError := '';
    Reply(nvReady, nil);
  finally
    FillChar(AConfig, SizeOf(AConfig), 0);
  end;
end;

{作用：验证并注入入站 IPv4 包。
 使用位置：收到本机转发的数据报时。实现方法：先认证远端密文，再校验 IPv4 对端。
 写入时间：2026-12-11 01:53。}
procedure TNetelVLoopback.DeliverDatagram(const ADatagram: TBytes);
var
  APacket: TBytes;
begin
  if Assigned(FAdapter) and OpenNetelVTunnel(FConfig.ReceiveKey, FTunnelReplay, ADatagram, APacket)
    and FLan.Allows(APacket, FConfig, False) then
    FAdapter.Send(APacket);
end;

{作用：拉取一批本机 UDP 报文。
 使用位置：拥有套接字的线程。实现方法：先核对来源 IP 和会话端口，再解析和分派。
 写入时间：2026-12-11 01:53。}
function TNetelVLoopback.PumpLoopback: Boolean;
var
  ABuffer: array[0..NetelVLocalMaxDatagram - 1] of Byte;
  AIndex, ASize, ACode, ASourceSize: Integer;
  ASource: TSockAddrIn;
  ASourcePort: Word;
  AFrame, APayload: TBytes;
  ACommand: TNetelVCommand;
begin
  Result := False;
  for AIndex := 1 to MaxPacketsPerBatch do
  begin
    ASourceSize := SizeOf(ASource);
    ASize := recvfrom(FSocket, ABuffer, SizeOf(ABuffer), 0, TSockAddr(ASource), ASourceSize);
    if ASize = SOCKET_ERROR then
    begin
      ACode := WSAGetLastError;
      if (ACode = WSAEWOULDBLOCK) or (ACode = WSAECONNRESET) then
        Exit;
      if ACode = WSAEMSGSIZE then
      begin
        Result := True;
        Continue;
      end;
      RaiseLastOSError(ACode, 'UDP loopback recv');
    end;
    Result := True;
    if (ASize = 0) or (ASourceSize <> SizeOf(ASource)) or (ASource.sin_family <> AF_INET) or
      (ASource.sin_addr.S_addr <> htonl(INADDR_LOOPBACK)) then
      Continue;
    ASourcePort := ntohs(ASource.sin_port);
    if ASourcePort = 0 then
      Continue;
    SetLength(AFrame, ASize);
    Move(ABuffer[0], AFrame[0], ASize);
    if not DecodeNetelVLocal(nvToHelper, AFrame, ACommand, APayload) then
      Continue;
    FReplyPort := ASourcePort;
    if (ACommand = nvProbe) and (Length(APayload) = 0) then
    begin
      Reply(nvProbe, nil);
      Continue;
    end;
    if (FControllerPort <> 0) and (ASourcePort <> FControllerPort) then
    begin
      if ACommand = nvStart then
        Reply(nvError, TEncoding.UTF8.GetBytes('NetelV 已有活动隧道。'));
      Continue;
    end;
    if (FControllerPort = 0) and (ACommand <> nvStart) then
      Continue;
    case ACommand of
      nvStart:
        begin
          StartTunnel(APayload);
          if Length(APayload) <> 0 then
            FillChar(APayload[0], Length(APayload), 0);
          FillChar(AFrame[0], Length(AFrame), 0);
          FillChar(ABuffer[0], ASize, 0);
        end;
      nvKeepAlive:
        if (Length(APayload) = 0) and Assigned(FAdapter) then
        begin
          FDeadline := GetTickCount64 + NetelVLeaseMs;
          Reply(nvKeepAlive, nil);
        end;
      nvStop:
        if Length(APayload) = 0 then
        begin
          FStopping := True;
          Exit;
        end;
      nvDatagram:
        DeliverDatagram(APayload);
    end;
  end;
end;

{作用：拉取一批 Wintun 出站包。
 使用位置：主线程循环。实现方法：按源和目的地址过滤，逐包加密并交给本机 UDP。
 写入时间：2026-12-11 01:53。}
function TNetelVLoopback.PumpWintun: Boolean;
var
  AIndex: Integer;
  APacket: TBytes;
begin
  Result := False;
  if not Assigned(FAdapter) then
    Exit;
  for AIndex := 1 to MaxPacketsPerBatch do
  begin
    if not FAdapter.Receive(APacket) then
      Exit;
    Result := True;
    if FLan.Allows(APacket, FConfig, True, FP2PPort) then
      Reply(nvDatagram, SealNetelVTunnel(FConfig.SendKey, FTunnelSequence, APacket));
  end;
end;

{作用：运行本机监听和隧道，直到停止或租约到期。
 使用位置：NetelV 工作线程和命令行验证。实现方法：整轮空闲才等待，通知可选的状态观察者。
 写入时间：2026-12-11 01:53。}
procedure TNetelVLoopback.Run(const AStopRequested: TFunc<Boolean>; const AProgress: TProc);
var
  AEvents: WSANETWORKEVENTS;
  AHandles: array[0..1] of THandle;
  ACount: Cardinal;
  AWorked: Boolean;
  ANextCheck: UInt64;
begin
  ANextCheck := 0;
  if FControllerPort <> 0 then
    FDeadline := GetTickCount64 + NetelVLeaseMs;
  AHandles[0] := FReadEvent;
  while (FDeadline = 0) or (GetTickCount64 < FDeadline) do
  begin
    if Assigned(AStopRequested) and AStopRequested() then
      Break;
    if (FLan.Mode = lmGateway) and Assigned(FAdapter) and (GetTickCount64 >= ANextCheck) then
    begin
      FAdapter.CheckLan;
      ANextCheck := GetTickCount64 + LAN_CHECK_MS;
    end;
    CheckSocket(WSAEnumNetworkEvents(FSocket, FReadEvent, AEvents), 'WSAEnumNetworkEvents');
    AWorked := PumpLoopback;
    if TNetelVIpConfig.CleanupError <> NO_ERROR then
      Break;
    if FStopping then
      Break;
    if PumpWintun then
      AWorked := True;
    if Assigned(AProgress) then
      AProgress();
    if not AWorked then
    begin
      ACount := 1;
      if Assigned(FAdapter) then
      begin
        AHandles[1] := FAdapter.ReadEvent;
        Inc(ACount);
      end;
      // 超时仅用于退出和租约巡检，任一方向到包立即唤醒。
      if WaitForMultipleObjects(ACount, @AHandles[0], False, 10) = WAIT_FAILED then
        RaiseLastOSError;
    end;
  end;
end;

end.
