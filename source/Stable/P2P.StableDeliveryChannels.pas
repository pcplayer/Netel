unit P2P.StableDeliveryChannels;

interface

uses
  P2P.InterfaceFactory, P2P.StableDeliveryChannels.Intf;

type
  TDeliveredChannelsPool = class(TInterfacedObject, IDeliveredChannelsPool)
  private const
    DELIVERED_CHANNEL_INLINE_COUNT = 8;
  private type
    TDeliveredChannels = class(TInterfacedObject, IDeliveredChannels)
    private
      FCount: NativeInt;
      FInlineIds: array[0..DELIVERED_CHANNEL_INLINE_COUNT - 1] of UInt64;
      FOverflowIds: TArray<UInt64>;
      function GetCount: NativeInt;
      function ChannelIdAt(AIndex: NativeInt): UInt64;
      procedure Add(AChannelId: UInt64);
      procedure Reset;
    end;
  private
    FFactory: TInterfaceFactory<TDeliveredChannels>;
  public
    constructor Create;
    destructor Destroy; override;
    function Acquire: IDeliveredChannels;
  end;

implementation

uses
  System.Math;

{作用：返回本次借用期间已记录的不同通道数。
 使用位置：可靠引擎统计并依次发送交付 ACK 时。
 实现方法：读取对象的有效长度。
 写入时间：2026-11-23 07:53。}
function TDeliveredChannelsPool.TDeliveredChannels.GetCount: NativeInt;
begin
  Result := FCount;
end;

{作用：按首次交付顺序读取一个通道 ID。
 使用位置：收集通道时去重，以及重组结束后发送交付 ACK。
 实现方法：按索引从内联数组或扩展数组取值，调用方保证索引在 Count 范围内。
 写入时间：2026-11-23 07:53。}
function TDeliveredChannelsPool.TDeliveredChannels.ChannelIdAt(
  AIndex: NativeInt): UInt64;
begin
  if AIndex < DELIVERED_CHANNEL_INLINE_COUNT then
    Result := FInlineIds[AIndex]
  else
    Result := FOverflowIds[AIndex - DELIVERED_CHANNEL_INLINE_COUNT];
end;

{作用：记录推进交付水位的一个 Session 通道 ID。
 使用位置：可靠引擎发现通道交付进展后。
 实现方法：保留首次出现的编号，优先使用内联位置，扩展数组用尽时加倍容量。
 写入时间：2026-11-23 07:53。}
procedure TDeliveredChannelsPool.TDeliveredChannels.Add(AChannelId: UInt64);
var
  AIndex, AOverflowIndex: NativeInt;
begin
  for AIndex := 0 to FCount - 1 do
    if ChannelIdAt(AIndex) = AChannelId then
      Exit;

  if FCount < DELIVERED_CHANNEL_INLINE_COUNT then
    FInlineIds[FCount] := AChannelId
  else
  begin
    AOverflowIndex := FCount - DELIVERED_CHANNEL_INLINE_COUNT;
    if AOverflowIndex = Length(FOverflowIds) then
      SetLength(FOverflowIds, Max(NativeInt(DELIVERED_CHANNEL_INLINE_COUNT),
        AOverflowIndex * 2));
    FOverflowIds[AOverflowIndex] := AChannelId;
  end;
  Inc(FCount);
end;

{作用：清除上次借用的有效编号。
 使用位置：通用工厂借出实例之前。
 实现方法：仅归零有效长度，数组容量供后续借用复用。
 写入时间：2026-11-23 07:53。}
procedure TDeliveredChannelsPool.TDeliveredChannels.Reset;
begin
  FCount := 0;
end;

{作用：建立交付通道对象的类型化工厂。
 使用位置：通讯栈装配或单独构造可靠组件时。
 实现方法：复用通用接口工厂，并配置对象的重置回调。
 写入时间：2026-11-23 07:53。}
constructor TDeliveredChannelsPool.Create;
begin
  inherited Create;
  FFactory := TInterfaceFactory<TDeliveredChannels>.Create(
    {作用：让待借出的记录重新处于空状态。
     使用位置：通用工厂锁内的重置回调。
     实现方法：调用实例自己的 Reset，不调用外部接线。
     写入时间：2026-11-23 07:53。}
    procedure(AChannels: TDeliveredChannels)
    begin
      AChannels.Reset;
    end);
end;

{作用：释放工厂保留的记录引用。
 使用位置：栈和所有可靠组件释放类型化工厂引用后。
 实现方法：释放通用工厂，在用的记录由各自的接口引用持有。
 写入时间：2026-11-23 07:53。}
destructor TDeliveredChannelsPool.Destroy;
begin
  FFactory.Free;
  inherited Destroy;
end;

{作用：取得一次重组独占的交付通道记录。
 使用位置：收到 DATA 并且首次推进交付水位时。
 实现方法：从通用工厂借用并返回类型化强接口引用。
 写入时间：2026-11-23 07:53。}
function TDeliveredChannelsPool.Acquire: IDeliveredChannels;
begin
  Result := FFactory.GetInstance as IDeliveredChannels;
end;

end.
