unit P2P.StableDeliveryChannels.Intf;

interface

type
  // 一次 DATA 重组中推进交付水位的 Session 通道 ID，按首次推进顺序去重。
  // 调用方持有强接口引用期间独占记录，可跨接收回调使用。
  IDeliveredChannels = interface
    ['{50EAED71-4091-47BC-AD2F-8566EE5D1866}']
    function GetCount: NativeInt;
    function ChannelIdAt(AIndex: NativeInt): UInt64;
    procedure Add(AChannelId: UInt64);
    property Count: NativeInt read GetCount;
  end;

  // 通讯栈各 Connection 共用的类型化借用入口。
  IDeliveredChannelsPool = interface
    ['{045A799F-7A5A-46C7-B1A3-27B09D3C60E2}']
    function Acquire: IDeliveredChannels;
  end;

implementation

end.
