unit P2P.PeerConnectionDispatch;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Comm.Intf, P2P.Connection.Intf,
  P2P.PeerConnection, P2P.Settings, P2P.Udp.Intf, P2P.Stable.Intf,
  P2P.Peer.Intf, P2P.PeerList;

type
  TPeerConnectionDispatch = class(TInterfacedObject, IConnections, ICommSender, ICommReceiver)
  private
    FPeers: TObjectList<TPeerConnection>;
    FPool: ICommDataPool;
    FTransport: IUdpTransport;
    FOutbound: ICommSender;
    FInbound: ICommReceiver;
    FEvents: IConnectionReceiver;
    FStable: IStableControl;
    FLocalId: string;
    FName: string;
    FBoot: string;
    FLastHello: UInt64;
    FFirstPump: Boolean;
    function FindPeer(const AId: string): TPeerConnection;
    function EnsurePeer(const AId: string; const AEndpoint: TPeerEndpoint): IPeer;
    function FindEndpoint(const AEndpoint: TPeerEndpoint): TPeerConnection;
    procedure WritePacket(APeer: TPeerConnection; AKind: Byte; ATarget: UInt64;
      const AData: ICommData);
    procedure SendHandshake(APeer: TPeerConnection; AKind: Byte; ATarget: UInt64);
    procedure ReadHandshake(APeer: TPeerConnection; AKind: Byte; ATarget: UInt64;
      const APayload: TBytes);
    procedure SetOffline(APeer: TPeerConnection);
    procedure RotateInbound(APeer: TPeerConnection; AReplyTo: UInt64);
  public
    constructor Create(const ASettings: TAppSettings; const AId: string);
    destructor Destroy; override;
    function GetSendInPin: ICommSender;
    function GetReceiveInPin: ICommReceiver;
    property SendInPin: ICommSender read GetSendInPin;
    property ReceiveInPin: ICommReceiver read GetReceiveInPin;
    property SendOutPin: ICommSender write FOutbound;
    property ReceiveOutPin: ICommReceiver write FInbound;
    property DataPool: ICommDataPool write FPool;
    property UdpPump: IUdpTransport write FTransport;
    property StableControl: IStableControl write FStable;
    property Events: IConnectionReceiver write FEvents;
    procedure Pump;
    procedure Receive(const AData: ICommData);
    function CanSendPacket(const APeerId: string; APayloadSize: Integer): Boolean;
    function GetPeer(const APeerId: string): IPeer;
    procedure Send(const AData: ICommData);
    function IsOnline(const APeerId: string): Boolean;
  end;

implementation

uses
  Winapi.Windows, P2P.Json, P2P.Protocol, P2P.StableFrames;

const
  HeaderSize = SizeOf(TConnectionHeader);
  DatagramBudget = 1200;
  HelloInterval = 500;
  ConnectionTimeout = 4000;

{作用：生成非零连接编号。
 使用位置：创建或轮换连接时。
 实现方法：从新 GUID 提取 64 位编号，排除零。
 写入时间：2026-11-18 00:58（补注）。}
function NewConnectionId: UInt64;
var
  AId: TGUID;
begin
  repeat
    AId := StringToGUID(NewId);
    Move(AId.D4[0], Result, SizeOf(Result));
  until Result <> 0;
end;

{作用：建立配置中的候选连接和 Peer 工厂。
 使用位置：应用组装时。
 实现方法：为每个配置端点创建连接记录与入站编号，并准备接口对象映射。
 写入时间：2026-11-18 00:58（补注）。}
constructor TPeerConnectionDispatch.Create(const ASettings: TAppSettings;
  const AId: string);
begin
  inherited Create;
  FPeers := TObjectList<TPeerConnection>.Create;
  FLocalId := AId;
  FName := ASettings.Name;
  FBoot := NewId;
  FFirstPump := True;
end;

{作用：释放连接记录与 Peer 引用。
 使用位置：连接层停机时。
 实现方法：先释放映射和工厂，再释放连接列表。
 写入时间：2026-11-18 00:58（补注）。}
destructor TPeerConnectionDispatch.Destroy;
begin
  FPeers.Free;
  inherited Destroy;
end;

{作用：返回发送输入接口。
 使用位置：应用接线时。
 实现方法：返回本对象的发送接口。
 写入时间：2026-11-18 00:58（补注）。}
function TPeerConnectionDispatch.GetSendInPin: ICommSender;
begin
  Result := Self;
end;

{作用：返回接收输入接口。
 使用位置：应用接线时。
 实现方法：返回本对象的接收接口。
 写入时间：2026-11-18 00:58（补注）。}
function TPeerConnectionDispatch.GetReceiveInPin: ICommReceiver;
begin
  Result := Self;
end;

{作用：按来源端点定位连接。
 使用位置：解析入站报文前。
 实现方法：同时匹配 IP 和 UDP 端口。
 写入时间：2026-11-18 00:58（补注）。}
function TPeerConnectionDispatch.FindEndpoint(const AEndpoint: TPeerEndpoint): TPeerConnection;
var
  APeer: TPeerConnection;
begin
  for APeer in FPeers do
    if (APeer.Contact.Endpoint.IP = AEndpoint.IP) and
      (APeer.Contact.Endpoint.Port = AEndpoint.Port) then
      Exit(APeer);
  Result := nil;
end;

{作用：按 Peer 身份定位连接。
 使用位置：发送业务包和校验握手时。
 实现方法：遍历候选连接并比较已确认的身份。
 写入时间：2026-11-18 00:58（补注）。}
function TPeerConnectionDispatch.FindPeer(const AId: string): TPeerConnection;
var
  APeer: TPeerConnection;
begin
  for APeer in FPeers do
    if APeer.Contact.Id = AId then
      Exit(APeer);
  Result := nil;
end;

{作用：取得已确认身份的稳定 Peer 对象。
 使用位置：握手更新、入站数据标记和上层只读查找。
 实现方法：按身份复用接口对象；首次确认时通过专用工厂创建并初始化。
 写入时间：2026-11-18 00:58。}
function TPeerConnectionDispatch.EnsurePeer(const AId: string;
  const AEndpoint: TPeerEndpoint): IPeer;
begin
  Result := TPeerList.Instance.Ensure(AId, AEndpoint);
end;

{作用：按已确认身份查找 Peer 接口。
 使用位置：后续会话层为出站数据补充目标 Peer。
 实现方法：仅查询现有映射；未知身份返回空接口。
 写入时间：2026-11-18 00:58。}
function TPeerConnectionDispatch.GetPeer(const APeerId: string): IPeer;
begin
  Result := TPeerList.Instance.Find(APeerId);
end;

{作用：写入连接层报文头。
 使用位置：握手与业务发包时。
 实现方法：设置协议版本、类别、目标编号和端点后下交发送 Pin。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.WritePacket(APeer: TPeerConnection;
  AKind: Byte; ATarget: UInt64; const AData: ICommData);
var
  AHeader: TConnectionHeader;
begin
  AHeader.Version := ProtocolVersion;
  AHeader.Kind := AKind;
  AHeader.Target := ATarget;
  AData.SetConnectionHeader(AHeader, HeaderSize);
  AData.Endpoint := APeer.Contact.Endpoint;
  FOutbound.Send(AData);
end;

{作用：发送身份与连接协商报文。
 使用位置：周期 HELLO 或即时应答时。
 实现方法：编码本地身份、启动编号、入站编号和名称。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.SendHandshake(APeer: TPeerConnection;
  AKind: Byte; ATarget: UInt64);
var
  AHeader: THandshakeHeader;
  AData: ICommData;
  AVersion: Byte;
begin
  AHeader.PeerId := StringToGUID(FLocalId);
  AHeader.BootId := StringToGUID(FBoot);
  AHeader.InboundId := APeer.InboundId;
  AHeader.RotationReply := APeer.RotationReply;
  AData := FPool.Acquire;
  AData.SharePayload(TEncoding.UTF8.GetBytes(FName));
  if AKind in [StableHelloPacket, StableHelloAckPacket] then
  begin
    AVersion := StableVersion;
    AData.PushHeader(AVersion, SizeOf(AVersion));
  end;
  AData.PushHeader(AHeader, SizeOf(AHeader));
  WritePacket(APeer, AKind, ATarget, AData);
end;

{作用：标记连接离线并通知上层。
 使用位置：超时或连接代际变化时。
 实现方法：清理当前在线与 Stable 状态并发出联系人变更。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.SetOffline(APeer: TPeerConnection);
begin
  if APeer.Contact.Online then
  begin
    APeer.Contact.Online := False;
    if APeer.StableReady and (FStable <> nil) then
      FStable.PeerClosed(APeer.Contact.Id);
    APeer.StableReady := False;
    FEvents.PeerChanged(APeer.Contact);
  end;
end;

{作用：轮换本地入站连接编号。
 使用位置：超时或远端连接代际变化时。
 实现方法：保留旧编号用于隔离并生成新编号。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.RotateInbound(APeer: TPeerConnection; AReplyTo: UInt64);
begin
  if Length(APeer.LocalRetiredIds) >= 64 then
    APeer.LocalRetiredIds := Copy(APeer.LocalRetiredIds, 1, 63);
  APeer.LocalRetiredIds := APeer.LocalRetiredIds + [APeer.InboundId];
  APeer.InboundId := NewConnectionId;
  APeer.RotationReply := AReplyTo;
end;

{作用：校验并处理远端握手。
 使用位置：配置端点收到握手包时。
 实现方法：核对目标和远端编号，拒绝旧代际，更新 Peer 身份及在线状态。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.ReadHandshake(APeer: TPeerConnection;
  AKind: Byte; ATarget: UInt64; const APayload: TBytes);
var
  AHeader: THandshakeHeader;
  AId, ABoot, AName: string;
  ARemoteId, AOldId: UInt64;
  AExisting: TPeerConnection;
  AIsReply: Boolean;
  ANameOffset: Integer;
begin
  if ((AKind in [HelloPacket, StableHelloPacket]) and (ATarget <> 0)) or
    ((AKind in [HelloAckPacket, StableHelloAckPacket]) and
    (ATarget <> APeer.InboundId)) then
    Exit;
  ANameOffset := SizeOf(AHeader);
  if AKind in [StableHelloPacket, StableHelloAckPacket] then
  begin
    if (FStable = nil) or (Length(APayload) <= ANameOffset) or
      (APayload[ANameOffset] <> StableVersion) then
      Exit;
    Inc(ANameOffset);
  end;
  if (Length(APayload) > ANameOffset + 120) or
    not TryReadUtf8(APayload, ANameOffset, AName) then
    Exit;
  Move(APayload[0], AHeader, SizeOf(AHeader));
  AId := GUIDToString(AHeader.PeerId);
  ABoot := GUIDToString(AHeader.BootId);
  ARemoteId := AHeader.InboundId;
  if (AId = FLocalId) or (ARemoteId = 0) then
    Exit;
  AExisting := FindPeer(AId);
  if (AExisting <> nil) and (AExisting <> APeer) then
    Exit;
  for AOldId in APeer.RetiredIds do
    if AOldId = ARemoteId then
      Exit;
  if (APeer.OutboundId = ARemoteId) and (APeer.RemoteBoot <> ABoot) then
    Exit;
  if (APeer.OutboundId <> 0) and (APeer.OutboundId <> ARemoteId) then
  begin
    SetOffline(APeer);
    if Length(APeer.RetiredIds) >= 64 then
      APeer.RetiredIds := Copy(APeer.RetiredIds, 1, 63);
    APeer.RetiredIds := APeer.RetiredIds + [APeer.OutboundId];
    AIsReply := AHeader.RotationReply = APeer.InboundId;
    for AOldId in APeer.LocalRetiredIds do
      AIsReply := AIsReply or (AHeader.RotationReply = AOldId);
    if not AIsReply then
      RotateInbound(APeer, ARemoteId);
  end;
  APeer.OutboundId := ARemoteId;
  APeer.RemoteBoot := ABoot;
  APeer.Contact.Id := AId;
  EnsurePeer(AId, APeer.Contact.Endpoint);
  if AKind = HelloPacket then
    SendHandshake(APeer, HelloAckPacket, ARemoteId)
  else if AKind = StableHelloPacket then
    SendHandshake(APeer, StableHelloAckPacket, ARemoteId)
  else if ATarget = APeer.InboundId then
  begin
    APeer.LastAck := GetTickCount64;
    if (AKind = StableHelloAckPacket) and not APeer.StableReady then
    begin
      FStable.PeerReady(AId, DatagramBudget - HeaderSize, DatagramBudget);
      APeer.StableReady := True;
    end;
    if not APeer.Contact.Online or (APeer.Contact.Name <> AName) then
    begin
      APeer.Contact.Name := AName;
      APeer.Contact.Online := True;
      FEvents.PeerChanged(APeer.Contact);
    end;
  end;
end;

{作用：校验并转发入站数据报。
 使用位置：通讯线程从 UDP 队列取包时。
 实现方法：校验端点、包头和连接编号；有效业务包附上 Peer 引用后上交。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.Receive(const AData: ICommData);
var
  APeer: TPeerConnection;
  ABytes: TBytes;
  AHeader: TConnectionHeader;
  AContext: TCommContext;
begin
  APeer := FindEndpoint(AData.Endpoint);
  if (APeer = nil) or (FInbound = nil) then
    Exit;
  ABytes := AData.CopyPayload;
  if (Length(ABytes) < HeaderSize) or (Length(ABytes) > DatagramBudget) then
    Exit;
  Move(ABytes[0], AHeader, HeaderSize);
  if AHeader.Version <> ProtocolVersion then
    Exit;
  case AHeader.Kind of
    HelloPacket, HelloAckPacket, StableHelloPacket, StableHelloAckPacket:
      ReadHandshake(APeer, AHeader.Kind, AHeader.Target, Copy(ABytes, HeaderSize));
    DataPacket, StablePacket:
      if APeer.Contact.Online and (AHeader.Target = APeer.InboundId) and
        ((AHeader.Kind = DataPacket) or APeer.StableReady) then
      begin
        AData.Consume(HeaderSize);
        AContext := Default(TCommContext);
        AContext.PeerId := APeer.Contact.Id;
        AData.Context := AContext;
        AData.Peer := GetPeer(APeer.Contact.Id);
        AData.RequiresStable := AHeader.Kind = StablePacket;
        FInbound.Receive(AData);
      end;
  end;
end;

{作用：推进连接定时与收包。
 使用位置：通讯线程每轮处理时。
 实现方法：先取 UDP 包，再处理超时、握手和 Stable 调度。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.Pump;
var
  APeer: TPeerConnection;
  ANow: UInt64;
begin
  FTransport.Pump(64);
  ANow := GetTickCount64;
  for APeer in FPeers do
  begin
    if APeer.Contact.Online and ((ANow - APeer.LastAck >= ConnectionTimeout) or
      (APeer.StableReady and (FStable <> nil) and FStable.NeedsReset(APeer.Contact.Id))) then
    begin
      SetOffline(APeer);
      RotateInbound(APeer, 0);
    end;
    if FFirstPump or (ANow - FLastHello >= HelloInterval) then
    begin
      SendHandshake(APeer, HelloPacket, 0);
      if FStable <> nil then
        SendHandshake(APeer, StableHelloPacket, 0);
    end;
  end;
  if FFirstPump or (ANow - FLastHello >= HelloInterval) then
    FLastHello := ANow;
  FFirstPump := False;
  if FStable <> nil then
    FStable.Pump;
end;

{作用：判断目标连接能否接纳报文。
 使用位置：会话层排队前。
 实现方法：核对长度预算和目标在线状态。
 写入时间：2026-11-18 00:58（补注）。}
function TPeerConnectionDispatch.CanSendPacket(const APeerId: string;
  APayloadSize: Integer): Boolean;
begin
  Result := (APayloadSize >= 0) and (APayloadSize <= DatagramBudget - HeaderSize) and
    IsOnline(APeerId);
end;

{作用：向目标 Peer 发送会话数据。
 使用位置：内侧 Pin 提交报文时。
 实现方法：按稳定传输标志选择包类型并封装目标连接编号。
 写入时间：2026-11-18 00:58（补注）。}
procedure TPeerConnectionDispatch.Send(const AData: ICommData);
var
  APeer: TPeerConnection;
begin
  if not CanSendPacket(AData.Context.PeerId, AData.InnerSize) then
    Exit;
  APeer := FindPeer(AData.Context.PeerId);
  if AData.RequiresStable then
  begin
    if APeer.StableReady then
      WritePacket(APeer, StablePacket, APeer.OutboundId, AData);
  end
  else
    WritePacket(APeer, DataPacket, APeer.OutboundId, AData);
end;

{作用：查询目标 Peer 在线状态。
 使用位置：会话和界面判断时。
 实现方法：按身份定位连接并读取在线标志。
 写入时间：2026-11-18 00:58（补注）。}
function TPeerConnectionDispatch.IsOnline(const APeerId: string): Boolean;
var
  APeer: TPeerConnection;
begin
  APeer := FindPeer(APeerId);
  Result := (APeer <> nil) and APeer.Contact.Online;
end;

end.
