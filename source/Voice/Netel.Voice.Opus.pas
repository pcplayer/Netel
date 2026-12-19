unit Netel.Voice.Opus;

interface

uses
  System.SysUtils, Winapi.Windows, Netel.Voice.Intf;

type
  TOpusCodec = class(TInterfacedObject, IVoiceCodec)
  private
    FLibrary: HMODULE;
    FEncoder, FDecoder: Pointer;
    FEncoderCreate: function(ARate, AChannels, AMode: Integer; out AError: Integer): Pointer; cdecl;
    FDecoderCreate: function(ARate, AChannels: Integer; out AError: Integer): Pointer; cdecl;
    FEncoderDestroy, FDecoderDestroy: procedure(AHandle: Pointer); cdecl;
    FCtl: function(AHandle: Pointer; ARequest, AValue: Integer): Integer; cdecl;
    FEncode: function(AHandle: Pointer; APcm: PSmallInt; ASamples: Integer;
      AData: PByte; AMaxBytes: Integer): Integer; cdecl;
    FDecode: function(AHandle: Pointer; AData: PByte; ABytes: Integer;
      APcm: PSmallInt; ASamples, AFec: Integer): Integer; cdecl;
  public
    constructor Create;
    destructor Destroy; override;
    function Encode(const AFrame: TVoiceFrame): TBytes;
    procedure Decode(const APacket: TBytes; out AFrame: TVoiceFrame);
  end;

implementation

uses
  Netel.AudioProcessing;

{作用：创建单声道语音编解码器。使用位置：每次接通。
 实现方法：校验 C 接口，配置语音模式和目标码率。写入时间：2026-12-11 21:29。}
constructor TOpusCodec.Create;
const
  OPUS_APPLICATION_VOIP = 2048;
  OPUS_SET_BITRATE_REQUEST = 4002;
var
  AError: Integer;
begin
  inherited Create;
  FLibrary := LoadAudioLibrary('opus.dll');
  if FLibrary = 0 then
    raise EInvalidOpException.Create('无法加载程序目录中的 Win64 opus.dll');
  FEncoderCreate := GetProcAddress(FLibrary, 'opus_encoder_create');
  FDecoderCreate := GetProcAddress(FLibrary, 'opus_decoder_create');
  FEncoderDestroy := GetProcAddress(FLibrary, 'opus_encoder_destroy');
  FDecoderDestroy := GetProcAddress(FLibrary, 'opus_decoder_destroy');
  FCtl := GetProcAddress(FLibrary, 'opus_encoder_ctl');
  FEncode := GetProcAddress(FLibrary, 'opus_encode');
  FDecode := GetProcAddress(FLibrary, 'opus_decode');
  if not (Assigned(FEncoderCreate) and Assigned(FDecoderCreate) and
    Assigned(FEncoderDestroy) and Assigned(FDecoderDestroy) and Assigned(FCtl) and
    Assigned(FEncode) and Assigned(FDecode)) then
    raise EInvalidOpException.Create('opus.dll 缺少必要接口');
  FEncoder := FEncoderCreate(VOICE_RATE, 1, OPUS_APPLICATION_VOIP, AError);
  if not Assigned(FEncoder) or (AError <> 0) or
    (FCtl(FEncoder, OPUS_SET_BITRATE_REQUEST, VOICE_BITRATE) <> 0) then
    raise EInvalidOpException.Create('Opus 编码器初始化失败');
  FDecoder := FDecoderCreate(VOICE_RATE, 1, AError);
  if not Assigned(FDecoder) or (AError <> 0) then
    raise EInvalidOpException.Create('Opus 解码器初始化失败');
end;

{作用：释放编解码状态。使用位置：挂断或构造失败。
 实现方法：分别销毁两个句柄后卸载库。写入时间：2026-12-11 21:29。}
destructor TOpusCodec.Destroy;
begin
  if Assigned(FEncoder) then
    FEncoderDestroy(FEncoder);
  if Assigned(FDecoder) then
    FDecoderDestroy(FDecoder);
  if FLibrary <> 0 then
    FreeLibrary(FLibrary);
  inherited Destroy;
end;

{作用：压缩两块 PCM。使用位置：发送方向。
 实现方法：限制输出长度，禁止分片。写入时间：2026-12-11 21:29。}
function TOpusCodec.Encode(const AFrame: TVoiceFrame): TBytes;
var
  ACount: Integer;
begin
  Result := nil;
  SetLength(Result, VOICE_MAX_PACKET);
  ACount := FEncode(FEncoder, @AFrame[0, 0], VOICE_SAMPLES, Pointer(Result), Length(Result));
  if ACount <= 0 then
    raise EInvalidOpException.Create('Opus 编码失败');
  SetLength(Result, ACount);
end;

{作用：恢复一帧 PCM。使用位置：播放方向。
 实现方法：空包触发 Opus 丢包隐藏，异常帧用静音替代。写入时间：2026-12-11 21:29。}
procedure TOpusCodec.Decode(const APacket: TBytes; out AFrame: TVoiceFrame);
begin
  if FDecode(FDecoder, Pointer(APacket), Length(APacket), @AFrame[0, 0],
    VOICE_SAMPLES, 0) <> VOICE_SAMPLES then
    FillChar(AFrame, SizeOf(AFrame), 0);
end;

end.
