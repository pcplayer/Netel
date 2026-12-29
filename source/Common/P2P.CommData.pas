unit P2P.CommData;

interface

uses
  System.SysUtils, P2P.Comm.Intf, P2P.Peer.Intf;

type
  TCommData = class(TInterfacedObject, ICommData)
  private
    FPeer: IPeer;
    FEndpoint: TPeerEndpoint;
    FLocalSocketId: Cardinal;
    FRequiresStable: Boolean;
    FDeliveryAccepted: Boolean;
    FReceivePending: Integer;
    FContext: TCommContext;
    // Reset 只标记旧值不可见，底层引用直到覆写或析构时才释放。
    FHasPeer, FHasEndpoint, FHasContext: Boolean;
    FBytes: TBytes;
    FCount: Integer;
    FPosition: Integer;
    FShared: TBytes;
    FUsesShared: Boolean;
    FHeaders: TBytes;
    FHeaderCount: Integer;
    FDatagram, FConnectionHeader: TBytes;
    FConnectionSize: Integer;
    FDatagramValid: Boolean;
    function GetPeer: IPeer;
    procedure SetPeer(const AValue: IPeer);
    function GetEndpoint: TPeerEndpoint;
    function GetLocalSocketId: Cardinal;
    procedure SetLocalSocketId(AValue: Cardinal);
    procedure SetEndpoint(const AValue: TPeerEndpoint);
    function GetContext: TCommContext;
    procedure SetContext(const AValue: TCommContext);
    function GetRequiresStable: Boolean;
    procedure SetRequiresStable(AValue: Boolean);
    function GetDeliveryAccepted: Boolean;
    procedure SetDeliveryAccepted(AValue: Boolean);
    procedure SetReceivePending(AValue: Boolean);
    function ReceivePending: Boolean;
    procedure SetPayload(const ABytes: TBytes);
    procedure SharePayload(const ABytes: TBytes);
    procedure PushHeader(const AHeader; ASize: Integer);
    procedure SetConnectionHeader(const AHeader; ASize: Integer);
    function InnerSize: Integer;
    function PayloadSize: Integer;
    procedure BorrowDatagram(out ABytes: TBytes; out ACount: Integer);
    procedure BorrowPayload(out ABytes: TBytes; out AOffset, ACount: Integer);
    function CopyPayload: TBytes;
    function Consume(ACount: Integer): Boolean;
  public
    procedure Reset;
    function IsPoolOwned: Boolean;
    procedure RetainForPool;
    procedure ReleaseFromPool;
  end;

implementation

uses
  System.SyncObjs;

{作用：读取本地收发路径。使用位置：UDP 和 Stable 分派。
  实现方法：读取独立标量，不访问载荷。写入时间：2026-12-29 11:08。}
function TCommData.GetLocalSocketId: Cardinal;
begin
  Result := FLocalSocketId;
end;

{作用：指定本地收发路径。使用位置：组包和接收入队前。
  实现方法：只保存 Socket 实例编号。写入时间：2026-12-29 11:08。}
procedure TCommData.SetLocalSocketId(AValue: Cardinal);
begin
  FLocalSocketId := AValue;
end;

{作用：读取目标 Peer 引用。
 使用位置：上层发送路由或诊断。
 实现方法：仅返回该次使用设置过的 Peer 引用。
 写入时间：2026-11-18 00:25。}
function TCommData.GetPeer: IPeer;
begin
  if FHasPeer then
    Result := FPeer
  else
    Result := nil;
end;

{作用：保存目标 Peer 引用。
 使用位置：业务层建立出站数据时。
 实现方法：持有强接口引用，保持现有 Context.PeerId 合同不变。
 写入时间：2026-11-18 00:25。}
procedure TCommData.SetPeer(const AValue: IPeer);
begin
  FPeer := AValue;
  FHasPeer := True;
end;

{作用：读取数据所带网络端点。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：已设置时返回端点记录，否则返回初值。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.GetEndpoint: TPeerEndpoint;
begin
  if FHasEndpoint then
    Result := FEndpoint
  else
    Result := Default(TPeerEndpoint);
end;

{作用：保存数据所带网络端点。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：复制传入的端点记录。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SetEndpoint(const AValue: TPeerEndpoint);
begin
  FEndpoint := AValue;
  FHasEndpoint := True;
end;

{作用：读取业务路由上下文。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：已设置时返回路由上下文，否则返回初值。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.GetContext: TCommContext;
begin
  if FHasContext then
    Result := FContext
  else
    Result := Default(TCommContext);
end;

{作用：保存业务路由上下文。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：复制 Peer 与聊天路由元数据。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SetContext(const AValue: TCommContext);
begin
  FContext := AValue;
  FHasContext := True;
end;

{作用：读取可靠传输标志。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：返回数据对象上的可靠传输标志。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.GetRequiresStable: Boolean;
begin
  Result := FRequiresStable;
end;

{作用：设置可靠传输标志。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：单独保存每条消息的可靠传输标志。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SetRequiresStable(AValue: Boolean);
begin
  FRequiresStable := AValue;
end;

{作用：读取业务接纳结果。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：返回下游是否接纳该数据。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.GetDeliveryAccepted: Boolean;
begin
  Result := FDeliveryAccepted;
end;

{作用：设置业务接纳结果。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：记录接纳结果，不改变可靠传输标志。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SetDeliveryAccepted(AValue: Boolean);
begin
  FDeliveryAccepted := AValue;
end;

{作用：发布或结算异步入站交付。使用位置：可靠聊天进出会话队列。
 实现方法：使用原子状态，接收线程无需读取已交给通讯所有者的载荷。
 写入时间：2026-12-20 02:10。}
procedure TCommData.SetReceivePending(AValue: Boolean);
begin
  TInterlocked.Exchange(FReceivePending, Ord(AValue));
end;

{作用：检查可靠入站交付是否尚待处理。使用位置：Stable 结算和聊天入库。
 实现方法：原子读取等待标志，保持数据对象的强引用直至结算。
 写入时间：2026-12-20 02:10。}
function TCommData.ReceivePending: Boolean;
begin
  Result := TInterlocked.CompareExchange(FReceivePending, 0, 0) <> 0;
end;

{作用：复制并设置有效载荷。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：按有效长度扩容并复制字节，同时清除共享载荷和旧包头。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SetPayload(const ABytes: TBytes);
begin
  FUsesShared := False;
  FShared := nil;
  FHeaderCount := 0;
  FConnectionSize := 0;
  FDatagramValid := False;
  FCount := Length(ABytes);
  FPosition := 0;
  if Length(FBytes) < FCount then
    SetLength(FBytes, FCount);
  if FCount > 0 then
    Move(ABytes[0], FBytes[0], FCount);
end;

{作用：共享不可变载荷。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：持有不可变字节数组引用并重置有效范围与包头。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SharePayload(const ABytes: TBytes);
begin
  FShared := ABytes;
  FPosition := 0;
  FCount := Length(ABytes);
  FUsesShared := FCount <> 0;
  FHeaderCount := 0;
  FConnectionSize := 0;
  FDatagramValid := False;
end;

{作用：添加内层协议头。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：在可复用缓冲尾部逆序存放外层协议头。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.PushHeader(const AHeader; ASize: Integer);
var
  AOldCapacity, ANewCapacity, ANeeded: Integer;
begin
  if (ASize <= 0) or (ASize > MaxInt - PayloadSize) then
    raise EArgumentOutOfRangeException.Create('Invalid header size');
  AOldCapacity := Length(FHeaders);
  ANeeded := FHeaderCount + ASize;
  if ANeeded > AOldCapacity then
  begin
    ANewCapacity := ANeeded;
    if ANewCapacity < 64 then
      ANewCapacity := 64;
    SetLength(FHeaders, ANewCapacity);
    if FHeaderCount <> 0 then
      Move(FHeaders[AOldCapacity - FHeaderCount], FHeaders[ANewCapacity - FHeaderCount],
        FHeaderCount);
  end;
  FDatagramValid := False;
  FHeaderCount := ANeeded;
  Move(AHeader, FHeaders[Length(FHeaders) - FHeaderCount], ASize);
end;

{作用：设置可替换的连接头。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：替换可重传的最外层连接头并使缓存失效。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.SetConnectionHeader(const AHeader; ASize: Integer);
begin
  if (ASize <= 0) or (ASize > MaxInt - InnerSize) then
    raise EArgumentOutOfRangeException.Create('Invalid connection header size');
  if (FConnectionSize = ASize) and CompareMem(@FConnectionHeader[0], @AHeader, ASize) then
    Exit;
  if Length(FConnectionHeader) < ASize then
    SetLength(FConnectionHeader, ASize);
  Move(AHeader, FConnectionHeader[0], ASize);
  FConnectionSize := ASize;
  FDatagramValid := False;
end;

{作用：计算不含连接头的长度。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：把待发送协议头长度和未消费正文长度相加。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.InnerSize: Integer;
begin
  Result := FHeaderCount + (FCount - FPosition);
end;

{作用：计算完整数据报长度。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：在内部长度上加可替换连接头长度。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.PayloadSize: Integer;
begin
  Result := FConnectionSize + InnerSize;
end;

{作用：借用连续数据报字节。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：复用容量，将连接头、协议头与正文拼成有效前缀。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.BorrowDatagram(out ABytes: TBytes; out ACount: Integer);
var
  ABodyCount: Integer;
begin
  ACount := PayloadSize;
  if (FHeaderCount = 0) and (FConnectionSize = 0) and (FPosition = 0) then
  begin
    if FUsesShared then
      ABytes := FShared
    else
      ABytes := FBytes;
    Exit;
  end;
  if FDatagramValid then
  begin
    ABytes := FDatagram;
    Exit;
  end;
  if Length(FDatagram) < ACount then
    SetLength(FDatagram, ACount);
  if FConnectionSize <> 0 then
    Move(FConnectionHeader[0], FDatagram[0], FConnectionSize);
  if FHeaderCount <> 0 then
    Move(FHeaders[Length(FHeaders) - FHeaderCount], FDatagram[FConnectionSize], FHeaderCount);
  ABodyCount := FCount - FPosition;
  if ABodyCount <> 0 then
  begin
    if FUsesShared then
      Move(FShared[FPosition], FDatagram[FConnectionSize + FHeaderCount], ABodyCount)
    else
      Move(FBytes[FPosition], FDatagram[FConnectionSize + FHeaderCount], ABodyCount);
  end;
  FDatagramValid := True;
  ABytes := FDatagram;
end;

{作用：复制有效数据报内容。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：先取得有效数据报范围，再复制成独立字节数组。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.CopyPayload: TBytes;
var
  ABytes: TBytes;
  ACount: Integer;
begin
  BorrowDatagram(ABytes, ACount);
  Result := Copy(ABytes, 0, ACount);
end;

{作用：借用当前有效载荷。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：无包头时借用原正文和偏移，有包头时物化数据报。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.BorrowPayload(out ABytes: TBytes; out AOffset, ACount: Integer);
begin
  if (FHeaderCount <> 0) or (FConnectionSize <> 0) then
  begin
    BorrowDatagram(ABytes, ACount);
    AOffset := 0;
    Exit;
  end;
  AOffset := FPosition;
  ACount := FCount - FPosition;
  if FUsesShared then
    ABytes := FShared
  else
    ABytes := FBytes;
end;

{作用：跳过已解析的载荷前缀。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：校验前缀长度并推进有效载荷位置。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.Consume(ACount: Integer): Boolean;
begin
  Result := (FHeaderCount = 0) and (FConnectionSize = 0) and (ACount >= 0) and
    (ACount <= FCount - FPosition);
  if Result then
  begin
    Inc(FPosition, ACount);
    FDatagramValid := False;
  end;
end;

{作用：恢复复用前的逻辑初始状态。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：仅重置有效标志和长度，保留托管字段及可复用缓冲。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.Reset;
begin
  FLocalSocketId := 0;
  FHasPeer := False;
  FHasEndpoint := False;
  FHasContext := False;
  FRequiresStable := False;
  FDeliveryAccepted := False;
  FReceivePending := 0;
  FUsesShared := False;
  FHeaderCount := 0;
  FConnectionSize := 0;
  FDatagramValid := False;
  FCount := 0;
  FPosition := 0;
end;

{作用：判断缓冲是否仅由池持有。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：原子读取引用计数，判断是否仅剩对象池引用。
 写入时间：2026-11-18 00:25（补注）。}
function TCommData.IsPoolOwned: Boolean;
begin
  Result := TInterlocked.CompareExchange(FRefCount, 0, 0) = 1;
end;

{作用：增加对象池持有引用。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：增加一份对象池持有的强引用。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.RetainForPool;
begin
  _AddRef;
end;

{作用：释放对象池持有引用。
 使用位置：通讯数据对象的相应读写或对象池操作。
 实现方法：减少对象池持有的强引用。
 写入时间：2026-11-18 00:25（补注）。}
procedure TCommData.ReleaseFromPool;
begin
  _Release;
end;

end.
