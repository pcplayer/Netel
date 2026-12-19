unit P2P.Desktop.Stream.Intf;

interface

uses
  System.SysUtils, P2P.Desktop.Types;

type
  TDesktopStreamCodec = (dcH264, dcJpeg, dcLossless);

  TDesktopStreamSettings = record
    Codec: TDesktopStreamCodec;
    Bitrate: Cardinal; // H.264 的平均目标码率，单位 bit/s
  end;

  // 实例、其编解码状态及最终释放由同一个工作线程持有。
  IDesktopStreamEncoder = interface
    ['{B63CAF3B-96D5-4DD4-998B-F3DA961C8DF4}']
    // False 表示本次已接收画面，但编解码器暂未产出载荷。
    function Encode(const AFrame: TDesktopFrame; out APayload: TBytes): Boolean;
    // False 表示本次修改未应用，Bitrate 仍返回此前接受的值。
    function TrySetBitrate(ABitrate: Cardinal): Boolean;
    function GetBitrate: Cardinal;
    property Bitrate: Cardinal read GetBitrate;
  end;

  // 一个新的连续流需要新的实例。完整载荷按发送顺序交给解码器。
  IDesktopStreamDecoder = interface
    ['{FC5C6FA5-9F78-410E-8563-1226B79B1AD3}']
    // False 表示等待后续载荷，错误或不支持的载荷以异常报告。
    function Decode(const APayload: TBytes; out AFrame: TDesktopFrame): Boolean;
  end;

implementation

end.
