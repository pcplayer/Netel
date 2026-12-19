unit Netel.Vpn.Client;

interface

uses
  System.SysUtils, Winapi.WinSock2, NetelV.Protocol;

type
  TNetelVpnClient = class
  private
    FSocket: TSocket;
    FWinsockStarted: Boolean;
    FPort: Word;
    FReadEvent: WSAEVENT;
  public
    constructor Create(APort: Word);
    destructor Destroy; override;
    procedure Send(ACommand: TNetelVCommand; const APayload: TBytes = nil);
    property ReadEvent: WSAEVENT read FReadEvent;
    procedure BeginRead;
    function Receive(out ACommand: TNetelVCommand; out APayload: TBytes): Boolean;
  end;

implementation

uses
  Winapi.Windows;

const
  RECEIVE_BATCH = 32;

{作用：检查套接字命令。使用位置：创建本机 VPN 客户端。
 实现方法：失败时附带 Winsock 错误。写入时间：2026-12-11 03:08。}
procedure CheckSocket(ACode: Integer; const AOperation: string);
begin
  if ACode = SOCKET_ERROR then
    RaiseLastOSError(WSAGetLastError, AOperation);
end;

{作用：创建专用回环客户端。使用位置：每轮 VPN 协商。
 实现方法：独立绑定并限定到配置的本机服务端点。
 写入时间：2026-12-11 03:08。}
constructor TNetelVpnClient.Create(APort: Word);
var
  AData: TWSAData;
  AAddress: TSockAddrIn;
  ACode, AExclusive: Integer;
  ANonBlocking: u_long;
begin
  inherited Create;
  FSocket := INVALID_SOCKET;
  FPort := APort;
  ACode := WSAStartup($0202, AData);
  if ACode <> 0 then
    RaiseLastOSError(ACode, 'WSAStartup');
  FWinsockStarted := True;
  FSocket := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if FSocket = INVALID_SOCKET then
    RaiseLastOSError(WSAGetLastError, 'socket');
  AExclusive := 1;
  CheckSocket(setsockopt(FSocket, SOL_SOCKET, Integer(SO_EXCLUSIVEADDRUSE),
    PAnsiChar(@AExclusive), SizeOf(AExclusive)), 'SO_EXCLUSIVEADDRUSE');
  AAddress := Default(TSockAddrIn);
  AAddress.sin_family := AF_INET;
  AAddress.sin_addr.S_addr := htonl(INADDR_LOOPBACK);
  CheckSocket(bind(FSocket, TSockAddr(AAddress), SizeOf(AAddress)), 'Netel VPN UDP bind');
  AAddress.sin_port := htons(APort);
  CheckSocket(connect(FSocket, TSockAddr(AAddress), SizeOf(AAddress)), 'Netel VPN UDP connect');
  ANonBlocking := 1;
  CheckSocket(ioctlsocket(FSocket, Longint(FIONBIO), ANonBlocking), 'FIONBIO');
  FReadEvent := WSACreateEvent;
  if FReadEvent = 0 then
    RaiseLastOSError(WSAGetLastError, 'WSACreateEvent');
  CheckSocket(WSAEventSelect(FSocket, FReadEvent, FD_READ), 'WSAEventSelect');
end;

{作用：撤销本机客户端。使用位置：结束 VPN 会话。
 实现方法：释放套接字。写入时间：2026-12-11 03:08。}
destructor TNetelVpnClient.Destroy;
begin
  if FSocket <> INVALID_SOCKET then
    closesocket(FSocket);
  if FReadEvent <> 0 then
    WSACloseEvent(FReadEvent);
  if FWinsockStarted then
    WSACleanup;
  inherited Destroy;
end;

{作用：发送一条本机消息。使用位置：VPN 控制与数据转发。
 实现方法：非阻塞发送，短缺由控制重试或数据尽力交付处理。
 写入时间：2026-12-11 03:08。}
procedure TNetelVpnClient.Send(ACommand: TNetelVCommand; const APayload: TBytes);
var
  AFrame: TBytes;
  ACode: Integer;
begin
  AFrame := EncodeNetelVLocal(nvToHelper, ACommand, APayload);
  try
    if Winapi.WinSock2.send(FSocket, AFrame[0], Length(AFrame), 0) <> SOCKET_ERROR then
      Exit;
    ACode := WSAGetLastError;
    if (ACode <> WSAEWOULDBLOCK) and (ACode <> WSAENOBUFS) and
      (ACode <> WSAECONNRESET) and (ACode <> WSAECONNREFUSED) then
      RaiseLastOSError(ACode, 'Netel VPN UDP send');
  finally
    if ACommand = nvStart then
      FillChar(AFrame[0], Length(AFrame), 0);
  end;
end;

{作用：复位本机可读通知。使用位置：通讯线程每轮读取前。
 实现方法：先取走 Winsock 事件再读套接字，避免遗漏并发到包。写入时间：2026-12-11。}
procedure TNetelVpnClient.BeginRead;
var
  AEvents: WSANETWORKEVENTS;
begin
  CheckSocket(WSAEnumNetworkEvents(FSocket, FReadEvent, AEvents), 'WSAEnumNetworkEvents');
end;

{作用：取得一条本机服务端点的消息。使用位置：Netel 通讯轮询。
 实现方法：有界丢弃超长或格式错误的数据报，并维持原始报文边界。
 写入时间：2026-12-11 03:08。}
function TNetelVpnClient.Receive(out ACommand: TNetelVCommand; out APayload: TBytes): Boolean;
var
  ABuffer: array[0..NetelVLocalMaxDatagram - 1] of Byte;
  AIndex, ALength, ACode: Integer;
  AFrame: TBytes;
begin
  APayload := nil;
  for AIndex := 1 to RECEIVE_BATCH do
  begin
    ALength := recv(FSocket, ABuffer, SizeOf(ABuffer), 0);
    if ALength = SOCKET_ERROR then
    begin
      ACode := WSAGetLastError;
      if ACode = WSAEMSGSIZE then
        Continue;
      if (ACode = WSAECONNRESET) or (ACode = WSAECONNREFUSED) then
        raise EInvalidOpException.CreateFmt('本机 NetelV 尚未启动监听，请检查端口 %d', [FPort]);
      if ACode = WSAEWOULDBLOCK then
        Exit(False);
      RaiseLastOSError(ACode, 'Netel VPN UDP recv');
    end;
    if ALength = 0 then
      Continue;
    SetLength(AFrame, ALength);
    Move(ABuffer[0], AFrame[0], ALength);
    if DecodeNetelVLocal(nvFromHelper, AFrame, ACommand, APayload) then
      Exit(True);
  end;
  Result := False;
end;

end.
