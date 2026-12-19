unit P2P.Relay.Server;

interface

uses
  P2P.Comm.Intf, P2P.Relay.Protocol;

type
  TRelayServer = class
  public
    procedure ForwardPacket(const AData: ICommData; const AHeader: TRelayHeader;
      const AUdp: ICommSender);
  end;

implementation

uses
  System.SysUtils, P2P.Protocol;

{作用：转发数据报。使用位置：中继节点 UDP 接收路径。
 实现方法：从外层头读取目的端点并保留原始字节。写入时间：2026-11-28 12:00。}
procedure TRelayServer.ForwardPacket(const AData: ICommData; const AHeader: TRelayHeader;
  const AUdp: ICommSender);
var
  ASource, ADestination: TPeerEndpoint;
  AContext: TCommContext;
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  ASource := RelayEndpoint(AHeader.SrcIP, AHeader.SrcPort[0], AHeader.SrcPort[1]);
  ADestination := RelayEndpoint(AHeader.DestIP, AHeader.DestPort[0], AHeader.DestPort[1]);
  if not SameRelayEndpoint(ASource, AData.Endpoint) or
    (ADestination.Port = 0) or (ADestination.IP = '0.0.0.0') then
    Exit;
  // 本机直发标记不在线上传输。端点校验通过后，按中继头内的 Connection 包型恢复。
  AData.BorrowPayload(ABytes, AOffset, ACount);
  Inc(AOffset, SizeOf(TRelayHeader));
  if (ACount > SizeOf(TRelayHeader) + SizeOf(TConnectionHeader)) and
    (ABytes[AOffset] = ProtocolVersion) and (ABytes[AOffset + 1] = DataPacket) then
  begin
    AContext := AData.Context;
    AContext.RealtimeDatagram := True;
    AData.Context := AContext;
  end;
  AData.Endpoint := ADestination;
  AUdp.Send(AData);
end;

end.
