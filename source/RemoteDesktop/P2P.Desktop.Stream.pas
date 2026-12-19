unit P2P.Desktop.Stream;

interface

uses
  P2P.Desktop.Stream.Intf;

function DefaultDesktopStreamSettings: TDesktopStreamSettings;
function CreateDesktopStreamEncoder: IDesktopStreamEncoder; overload;
function CreateDesktopStreamEncoder(const ASettings: TDesktopStreamSettings):
  IDesktopStreamEncoder; overload;
function CreateDesktopStreamDecoder: IDesktopStreamDecoder;

implementation

uses
  System.SysUtils, P2P.Desktop.Types, P2P.Desktop.Codec.Intf, P2P.Desktop.Canvas,
  P2P.Desktop.Codec, P2P.Desktop.Jpeg, P2P.Desktop.Jpeg.Decoder,
  P2P.Desktop.H264, P2P.Desktop.H264.Encoder, P2P.Desktop.H264.Decoder;

type
  TDesktopStreamEncoder = class(TInterfacedObject, IDesktopStreamEncoder)
  private
    FJpeg: IDesktopJpegEncoder;
    FH264: TDesktopH264Encoder;
    FSourceCanvas: TDesktopCanvas;
  public
    constructor Create(const ASettings: TDesktopStreamSettings);
    destructor Destroy; override;
    function Encode(const AFrame: TDesktopFrame; out APayload: TBytes): Boolean;
    function TrySetBitrate(ABitrate: Cardinal): Boolean;
    function GetBitrate: Cardinal;
  end;

  TDesktopStreamDecoder = class(TInterfacedObject, IDesktopStreamDecoder)
  private
    FJpeg: IDesktopJpegDecoder;
    FH264: TDesktopH264Decoder;
  public
    destructor Destroy; override;
    function Decode(const APayload: TBytes; out AFrame: TDesktopFrame): Boolean;
  end;

{作用：提供屏幕流的默认发送参数。
 使用位置：Netel 会话或测试发送端准备编码器前。
 实现方法：选用 H.264 和默认目标码率。
 写入时间：2026-12-10 09:57。}
function DefaultDesktopStreamSettings: TDesktopStreamSettings;
begin
  Result.Codec := dcH264;
  Result.Bitrate := DESKTOP_H264_BITRATE;
end;

{作用：创建采用默认参数的编码器。
 使用位置：默认的屏幕分享路径。
 实现方法：用公用默认参数调用配置工厂。
 写入时间：2026-12-10 09:57。}
function CreateDesktopStreamEncoder: IDesktopStreamEncoder;
begin
  Result := CreateDesktopStreamEncoder(DefaultDesktopStreamSettings);
end;

{作用：根据调用方参数创建编码器。
 使用位置：每次独立发出一个连续屏幕流时。
 实现方法：构造所选编码模式并返回线程独占的接口。
 写入时间：2026-12-10 09:57。}
function CreateDesktopStreamEncoder(const ASettings: TDesktopStreamSettings):
  IDesktopStreamEncoder;
begin
  Result := TDesktopStreamEncoder.Create(ASettings);
end;

{作用：新建连续屏幕流的解码器。
 使用位置：观看者接受新流时。
 实现方法：返回无旧参考状态的实例。
 写入时间：2026-12-10 09:57。}
function CreateDesktopStreamDecoder: IDesktopStreamDecoder;
begin
  Result := TDesktopStreamDecoder.Create;
end;

{作用：创建所需的画面编码组件。
 使用位置：编码工厂。
 实现方法：按模式创建 H.264、JPEG 或使用现有无损路径。
 写入时间：2026-12-10 09:57。}
constructor TDesktopStreamEncoder.Create(const ASettings: TDesktopStreamSettings);
begin
  inherited Create;
  case ASettings.Codec of
    dcH264:
      begin
        FH264 := TDesktopH264Encoder.Create(ASettings.Bitrate);
        FSourceCanvas := TDesktopCanvas.Create;
      end;
    dcJpeg:
      FJpeg := TDesktopJpegEncoder.Create;
    dcLossless:
      ;
  else
    raise EArgumentException.Create('Unsupported desktop codec');
  end;
end;

{作用：释放画布和参考帧。
 使用位置：发送流关闭，由编码工作线程释放接口。
 实现方法：按组件所有权释放 H.264 实例和源画布。
 写入时间：2026-12-10 09:57。}
destructor TDesktopStreamEncoder.Destroy;
begin
  FH264.Free;
  FSourceCanvas.Free;
  inherited Destroy;
end;

{作用：从采集更新生成可发送的压缩载荷。
 使用位置：采集或输入一个 DXGI 更新之后。
 实现方法：H.264 累计源画布并编码整帧，矩形模式直接编码更新。
 写入时间：2026-12-10 09:57。}
function TDesktopStreamEncoder.Encode(const AFrame: TDesktopFrame; out APayload: TBytes): Boolean;
begin
  if Assigned(FH264) then
  begin
    if not FSourceCanvas.Apply(AFrame) then
      raise EArgumentException.Create('H.264 source frame or baseline is invalid');
    Exit(FH264.Encode(FSourceCanvas.Snapshot, APayload));
  end;
  APayload := EncodeDesktopFrame(AFrame, FJpeg);
  Result := True;
end;

{作用：尝试调整当前连续流的 H.264 目标码率。
 使用位置：由编码所有者线程应用会话参数。
 实现方法：返回底层编码器的接受结果。
 写入时间：2026-12-10 09:57。}
function TDesktopStreamEncoder.TrySetBitrate(ABitrate: Cardinal): Boolean;
begin
  Result := Assigned(FH264) and FH264.TrySetBitrate(ABitrate);
end;

{作用：读取当前已设置的 H.264 目标码率。
 使用位置：设置页和日志读取有效值时。
 实现方法：读取编码器参数，矩形编码返回零。
 写入时间：2026-12-10 09:57。}
function TDesktopStreamEncoder.GetBitrate: Cardinal;
begin
  Result := 0;
  if Assigned(FH264) then
    Result := FH264.Bitrate;
end;

{作用：关闭有状态的视频解码器。
 使用位置：观看者结束一个连续流时。
 实现方法：在解码线程释放 Windows 编解码状态。
 写入时间：2026-12-10 09:57。}
destructor TDesktopStreamDecoder.Destroy;
begin
  FH264.Free;
  inherited Destroy;
end;

{作用：根据载荷还原可应用到画布的帧。
 使用位置：每个完整编码载荷接收后。
 实现方法：按首帧识别编码族，连续流不得混用不同参考状态。
 写入时间：2026-12-10 09:57。}
function TDesktopStreamDecoder.Decode(const APayload: TBytes; out AFrame: TDesktopFrame): Boolean;
var
  AInfo: TH264FrameInfo;
begin
  if IsDesktopH264(APayload) then
  begin
    if Assigned(FJpeg) then
      raise EArgumentException.Create('Unexpected change to H.264 stream');
    if not ReadDesktopH264Packet(APayload, AInfo) then
      raise EArgumentException.Create('Invalid H.264 desktop dimensions');
    if Assigned(FH264) and ((FH264.Width <> AInfo.EncodedWidth) or (FH264.Height <> AInfo.EncodedHeight)) then
      FreeAndNil(FH264);
    if not Assigned(FH264) then
      FH264 := TDesktopH264Decoder.Create(AInfo.EncodedWidth, AInfo.EncodedHeight);
    Exit(FH264.Decode(APayload, AFrame));
  end;
  if Assigned(FH264) then
    raise EArgumentException.Create('Unexpected change to rectangle stream');
  if not Assigned(FJpeg) then
    FJpeg := TDesktopJpegDecoder.Create;
  if not TryDecodeDesktopFrame(APayload, AFrame, FJpeg) then
    raise EArgumentException.Create('Invalid encoded desktop frame');
  Result := True;
end;

end.
