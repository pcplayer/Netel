unit P2P.Rdp.Tcp;

interface

uses
  System.SysUtils, Winapi.WinSock;

type
  TRdpTcpState = (rtClosed, rtListening, rtConnecting, rtConnected, rtFailed);

  // 由调用者所在的同一个线程拥有。该类不调用协议、界面或授权接口。
  TRdpTcpEndpoint = class
  private
    FSocket, FListener: TSocket;
    FState: TRdpTcpState;
    FPort: Word;
    FLastError: Integer;
    FStarted, FReadEnded, FWriteEnded: Boolean;
    procedure OpenSocket;
    procedure CloseStream;
    procedure Fail(AError: Integer);
    procedure AdoptSocket(ASocket: TSocket);
  public
    constructor Create;
    destructor Destroy; override;
    procedure ListenLocal(APort: Word = 0);
    procedure ResumeListening;
    procedure ConnectLocal(APort: Word);
    procedure Poll;
    function Read(ACount: Integer; out ABytes: TBytes): Integer;
    function Write(const ABytes: TBytes; AOffset, ACount: Integer): Integer;
    procedure FinishWrite;
    procedure Close;
    property Port: Word read FPort;
    property State: TRdpTcpState read FState;
    property LastError: Integer read FLastError;
    property ReadEnded: Boolean read FReadEnded;
  end;

implementation

const
  RDP_EXCLUSIVE_ADDRESS = not SO_REUSEADDR;

{作用：构造拥有 Winsock 生命周期的 TCP 端点。使用位置：本机桥接建立前。
 实现方法：初始化无效套接字并登记 Winsock 调用。写入时间：2026-12-10 19:15。}
constructor TRdpTcpEndpoint.Create;
var
  AData: TWSAData;
  AError: Integer;
begin
  inherited Create;
  FSocket := INVALID_SOCKET;
  FListener := INVALID_SOCKET;
  AError := WSAStartup($0202, AData);
  if AError <> 0 then
    raise EInOutError.CreateFmt('无法初始化本机 TCP（%d）', [AError]);
  FStarted := True;
end;

{作用：释放本机 TCP 端点。使用位置：桥接结束。实现方法：关闭套接字并撤回 Winsock 登记。
 写入时间：2026-12-10 19:15。}
destructor TRdpTcpEndpoint.Destroy;
begin
  Close;
  if FStarted then
    WSACleanup;
  inherited Destroy;
end;

{作用：释放当前 TCP 流。使用位置：关闭、失败及重新接受客户端。
 实现方法：释放数据套接字并重置双向结束状态。写入时间：2026-12-10 20:18。}
procedure TRdpTcpEndpoint.CloseStream;
begin
  if FSocket <> INVALID_SOCKET then
    closesocket(FSocket);
  FSocket := INVALID_SOCKET;
  FReadEnded := False;
  FWriteEnded := False;
end;

{作用：关闭当前监听与连接。使用位置：撤销、重新打开与析构。
 实现方法：释放数据套接字、监听套接字和端口。写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.Close;
begin
  CloseStream;
  if FListener <> INVALID_SOCKET then
    closesocket(FListener);
  FListener := INVALID_SOCKET;
  FState := rtClosed;
  FPort := 0;
end;

{作用：记录 TCP 失败。使用位置：套接字调用返回不可重试错误时。
 实现方法：释放句柄并保留错误编号供调用者诊断。写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.Fail(AError: Integer);
begin
  CloseStream;
  FLastError := AError;
  FState := rtFailed;
end;

{作用：接管套接字。使用位置：打开或接入本机 TCP 连接。
 实现方法：将句柄设置为非阻塞，失败时由端点清理。写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.AdoptSocket(ASocket: TSocket);
var
  AOption: u_long;
begin
  CloseStream;
  FSocket := ASocket;
  if FSocket = INVALID_SOCKET then
    Fail(WSAGetLastError)
  else
  begin
    AOption := 1;
    if ioctlsocket(FSocket, FIONBIO, AOption) <> 0 then
      Fail(WSAGetLastError);
  end;
end;

{作用：打开一个新的 IPv4 流套接字。使用位置：准备本机监听或连接。
 实现方法：使用 TCP 流并复用非阻塞句柄初始化。写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.OpenSocket;
begin
  Close;
  FLastError := 0;
  AdoptSocket(socket(AF_INET, SOCK_STREAM, IPPROTO_TCP));
end;

{作用：监听一个仅本机可连接的端口。使用位置：RDP 客户端一侧打开桥接。
 实现方法：在 IPv4 回环地址绑定指定端口或让系统分配，同时只接入一个连接。
 写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.ListenLocal(APort: Word);
var
  AAddress: TSockAddr;
  ALength: Integer;
  AExclusive: Integer;
begin
  OpenSocket;
  if FState = rtFailed then
    Exit;
  AExclusive := 1;
  AAddress := Default(TSockAddr);
  AAddress.sin_family := AF_INET;
  AAddress.sin_addr.S_addr := htonl(INADDR_LOOPBACK);
  AAddress.sin_port := htons(APort);
  ALength := SizeOf(AAddress);
  if (setsockopt(FSocket, SOL_SOCKET, RDP_EXCLUSIVE_ADDRESS,
      PAnsiChar(@AExclusive), SizeOf(AExclusive)) <> 0) or
    (bind(FSocket, AAddress, ALength) <> 0) or (listen(FSocket, 1) <> 0) or
    (getsockname(FSocket, AAddress, ALength) <> 0) then
    Fail(WSAGetLastError)
  else
  begin
    FPort := ntohs(AAddress.sin_port);
    FListener := FSocket;
    FSocket := INVALID_SOCKET;
    FState := rtListening;
  end;
end;

{作用：恢复同一端口的监听。使用位置：客户端建立下一次连接前。
 实现方法：释放旧数据流，保留私有监听套接字。写入时间：2026-12-10 20:18。}
procedure TRdpTcpEndpoint.ResumeListening;
begin
  if FListener = INVALID_SOCKET then
    Exit;
  CloseStream;
  FLastError := 0;
  FState := rtListening;
end;

{作用：请求连接本机 TCP 服务。使用位置：授权之后打开主机端接力。
 实现方法：目标限制为回环，连接过程交给 Poll 驱动。写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.ConnectLocal(APort: Word);
var
  AAddress: TSockAddr;
  AError: Integer;
begin
  OpenSocket;
  if FState = rtFailed then
    Exit;
  AAddress := Default(TSockAddr);
  AAddress.sin_family := AF_INET;
  AAddress.sin_addr.S_addr := htonl(INADDR_LOOPBACK);
  AAddress.sin_port := htons(APort);
  if connect(FSocket, AAddress, SizeOf(AAddress)) = 0 then
    FState := rtConnected
  else
  begin
    AError := WSAGetLastError;
    if AError = WSAEWOULDBLOCK then
      FState := rtConnecting
    else
      Fail(AError);
  end;
end;

{作用：推进待建立的本机 TCP 一端。使用位置：所有者线程的一轮调度。
 实现方法：监听只尝试一次 accept，连接用零超时 select 和 SO_ERROR 确认。
 写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.Poll;
var
  AAccepted: TSocket;
  AWrite, AExcept: TFDSet;
  ATimeout: TTimeVal;
  AResult, AError, ALength: Integer;
begin
  case FState of
    rtListening:
      begin
        AAccepted := accept(FListener, nil, nil);
        if AAccepted = INVALID_SOCKET then
        begin
          AError := WSAGetLastError;
          if AError <> WSAEWOULDBLOCK then
            Fail(AError);
        end
        else
        begin
          AdoptSocket(AAccepted);
          if FState <> rtFailed then
            FState := rtConnected;
        end;
      end;
    rtConnecting:
      begin
        FD_ZERO(AWrite);
        FD_ZERO(AExcept);
        FD_SET(FSocket, AWrite);
        FD_SET(FSocket, AExcept);
        ATimeout := Default(TTimeVal);
        AResult := select(0, nil, @AWrite, @AExcept, @ATimeout);
        if AResult = SOCKET_ERROR then
          Fail(WSAGetLastError)
        else if AResult > 0 then
        begin
          AError := 0;
          ALength := SizeOf(AError);
          if getsockopt(FSocket, SOL_SOCKET, SO_ERROR, PAnsiChar(@AError), ALength) <> 0 then
            Fail(WSAGetLastError)
          else if AError <> 0 then
            Fail(AError)
          else
            FState := rtConnected;
        end;
      end;
  end;
end;

{作用：读出当前可用的一块 TCP 数据。使用位置：转发器发送窗口有额度时。
 实现方法：单次非阻塞读取，区分临时无数据和对端正常关闭发送方向。
 写入时间：2026-12-10 19:15。}
function TRdpTcpEndpoint.Read(ACount: Integer; out ABytes: TBytes): Integer;
var
  AError: Integer;
begin
  ABytes := nil;
  if (FState <> rtConnected) or FReadEnded or (ACount <= 0) then
    Exit(0);
  SetLength(ABytes, ACount);
  Result := recv(FSocket, ABytes[0], ACount, 0);
  if Result = SOCKET_ERROR then
  begin
    AError := WSAGetLastError;
    if AError <> WSAEWOULDBLOCK then
      Fail(AError);
    Result := 0;
  end
  else if Result = 0 then
    FReadEnded := True;
  SetLength(ABytes, Result);
end;

{作用：把一块数据的余下部分写入 TCP。使用位置：转发器有已排序的入站字节。
 实现方法：返回实际写入长度，供调用者保留部分写入剩余数据。
 写入时间：2026-12-10 19:15。}
function TRdpTcpEndpoint.Write(const ABytes: TBytes; AOffset, ACount: Integer): Integer;
var
  AError: Integer;
begin
  if (FState <> rtConnected) or FWriteEnded or (AOffset < 0) or (ACount <= 0) or
    (ACount > Length(ABytes) - AOffset) then
    Exit(0);
  Result := send(FSocket, ABytes[AOffset], ACount, 0);
  if Result = SOCKET_ERROR then
  begin
    AError := WSAGetLastError;
    if AError <> WSAEWOULDBLOCK then
      Fail(AError);
    Result := 0;
  end;
end;

{作用：正常关闭 TCP 写入方向。使用位置：对端已声明字节流结束且所有字节已写完。
 实现方法：发送方向半关闭，仍允许另一方向继续传输。写入时间：2026-12-10 19:15。}
procedure TRdpTcpEndpoint.FinishWrite;
begin
  if (FState = rtConnected) and not FWriteEnded then
  begin
    if shutdown(FSocket, SD_SEND) <> 0 then
      Fail(WSAGetLastError)
    else
      FWriteEnded := True;
  end;
end;

end.
