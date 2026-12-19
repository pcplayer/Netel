unit P2P.Desktop.H264;

interface

uses
  System.SysUtils, System.Generics.Collections, P2P.Desktop.Types, P2P.Desktop.MediaFoundation;

const
  DESKTOP_H264_WIDTH = 1920;
  DESKTOP_H264_HEIGHT = 1080;
  DESKTOP_H264_BITRATE = 2000000;
  DESKTOP_H264_MIN_BITRATE = 250000;
  DESKTOP_H264_MAX_BITRATE = 20000000;
  DESKTOP_H264_FPS = 10;
  DESKTOP_H264_LIVE_FPS = 60;

const
  H264_MAGIC = $32564341; // AVC2，历史 1080p 流
  H264_NATIVE_MAGIC = $33564341; // AVC3，原屏尺寸
  H264_LIVE_MAGIC = $34564341; // AVC4，原屏尺寸与非固定采集时间
  H264_ALIGNMENT = 16;
  H264_DURATION = 10000000 div DESKTOP_H264_FPS;
  H264_MAX_PIXELS = DESKTOP_H264_WIDTH * DESKTOP_H264_HEIGHT;
  H264_NV12_BYTES = H264_MAX_PIXELS * 3 div 2;
  H264_CODED_HEIGHT = (DESKTOP_H264_HEIGHT + 15) and not 15;
  H264_PADDED_NV12_BYTES = DESKTOP_H264_WIDTH * H264_CODED_HEIGHT * 3 div 2;
  H264_MAX_PACKET = (DESKTOP_MAX_PIXELS + 2 * DESKTOP_MAX_EDGE * H264_ALIGNMENT) * DESKTOP_PIXEL_BYTES;
  H264_MAX_FRAME_ID = High(Int64) div H264_DURATION;

type
  TH264Header = packed record
    Magic: UInt32;
    FrameId: UInt64;
  end;

  TH264NativeHeader = packed record
    Header: TH264Header;
    Width, Height: Word;
  end;

  TH264LiveHeader = packed record
    Native: TH264NativeHeader;
    SampleTime: Int64;
  end;

  TH264FrameInfo = record
    HeaderSize, Width, Height, EncodedWidth, EncodedHeight: Integer;
    FrameId: UInt64;
    SampleTime: Int64;
  end;

  TDesktopH264Transform = class abstract
  private
    FMft: IMFTransform;
    FCom, FStarted: Boolean;
    FTimedInputs: TDictionary<Int64, UInt64>;
    FLastInputTime, FOutputTime: Int64;
  protected
    constructor Create(const AClassId: TGUID);
    procedure StartStreaming;
    procedure SelectOutput; virtual;
    function Process(const AInput: TBytes; AInputId: UInt64;
      out AOutput: TBytes; out AOutputId: UInt64; ASampleTime: Int64 = 0): Boolean;
    property Transform: IMFTransform read FMft;
    property OutputTime: Int64 read FOutputTime;
  public
    destructor Destroy; override;
  end;

function CreateDesktopH264Type(const ASubtype: TGUID; ABitrate: Cardinal = 0;
  AWidth: Integer = DESKTOP_H264_WIDTH; AHeight: Integer = DESKTOP_H264_HEIGHT;
  ANominalFps: Cardinal = DESKTOP_H264_FPS): IMFAttributes;
function H264AlignedSize(AValue: Integer): Integer;
function ReadDesktopH264Packet(const APacket: TBytes; out AInfo: TH264FrameInfo): Boolean;
function IsDesktopH264(const APacket: TBytes): Boolean;
function DesktopH264IsIndependent(const APacket: TBytes): Boolean;

implementation

uses
  System.Win.ComObj, Winapi.Windows, Winapi.ActiveX;

{作用：将帧尺寸向上对齐至宏块边界。使用位置：H.264 填充和解码。
 实现方法：使用固定的 16 像素边界。写入时间：2026-12-10 22:35。}
function H264AlignedSize(AValue: Integer): Integer;
begin
  Result := (AValue + H264_ALIGNMENT - 1) and not (H264_ALIGNMENT - 1);
end;

{作用：创建指定尺寸的 Media Foundation 媒体类型。
 使用位置：引导独立 H.264 编解码流。
 实现方法：为 NV12 与 AVC 设置帧尺寸、帧率及逐行格式。
 写入时间：2026-12-08 02:48。}
function CreateDesktopH264Type(const ASubtype: TGUID; ABitrate: Cardinal;
  AWidth, AHeight: Integer; ANominalFps: Cardinal): IMFAttributes;
begin
  OleCheck(MFCreateMediaType(Result));
  OleCheck(Result.SetGUID(MF_MAJOR, MF_VIDEO));
  OleCheck(Result.SetGUID(MF_SUBTYPE, ASubtype));
  OleCheck(Result.SetUINT64(MF_SIZE, UInt64(AWidth) shl 32 or Cardinal(AHeight)));
  OleCheck(Result.SetUINT64(MF_RATE, UInt64(ANominalFps) shl 32 or 1));
  OleCheck(Result.SetUINT64(MF_ASPECT, UInt64(1) shl 32 or 1));
  OleCheck(Result.SetUINT32(MF_INTERLACE, MF_PROGRESSIVE));
  if ABitrate <> 0 then
  begin
    OleCheck(Result.SetUINT32(MF_BITRATE, ABitrate));
    OleCheck(Result.SetUINT32(MF_PROFILE, H264_BASELINE_PROFILE));
  end;
end;

{作用：在所有者线程打开指定 Media Foundation Transform。
 使用位置：H.264 发送类及接收类的构造过程。
 实现方法：初始化 COM 和 Media Foundation，激活各自的 Transform。
 写入时间：2026-12-10 10:33。}
constructor TDesktopH264Transform.Create(const AClassId: TGUID);
var
  AAttributes: IMFAttributes;
  AStatus: HRESULT;
begin
  inherited Create;
  AStatus := CoInitializeEx(nil, COINIT_MULTITHREADED);
  if AStatus <> RPC_E_CHANGED_MODE then
  begin
    OleCheck(AStatus);
    FCom := True;
  end;
  OleCheck(MFStartup(MF_VERSION, 0));
  FStarted := True;
  OleCheck(CoCreateInstance(AClassId, nil, CLSCTX_INPROC_SERVER, IMFTransform, FMft));
  if Succeeded(FMft.GetAttributes(AAttributes)) then
    AAttributes.SetUINT32(MF_LOW_LATENCY, 1);
end;

{作用：开始已配置的连续视频样本流。
 使用位置：编码器或解码器完成输入输出类型配置后。
 实现方法：通知底层 Transform 开始流处理。
 写入时间：2026-12-10 10:33。}
procedure TDesktopH264Transform.StartStreaming;
begin
  OleCheck(FMft.ProcessMessage(MFT_BEGIN_STREAMING, 0));
  OleCheck(FMft.ProcessMessage(MFT_START_OF_STREAM, 0));
end;

{作用：拒绝固定格式路径未预期的输出类型变更。
 使用位置：底层 Transform 请求重新协商输出时。
 实现方法：基类保留错误状态，解码类实现可协商的输出。
 写入时间：2026-12-10 10:33。}
procedure TDesktopH264Transform.SelectOutput;
begin
  OleCheck(MF_STREAM_CHANGE);
end;

{作用：释放本线程的 Media Foundation 资源。
 使用位置：视频连接关闭。
 实现方法：先释放 MFT，再配对释放 Media Foundation 与 COM。
 写入时间：2026-12-08 02:48。}
destructor TDesktopH264Transform.Destroy;
begin
  FTimedInputs.Free;
  FMft := nil;
  if FStarted then
    MFShutdown;
  if FCom then
    CoUninitialize;
  inherited Destroy;
end;

{作用：向编解码器输入样本并读取一个低延迟输出样本。
 使用位置：H.264 压缩与还原。
 实现方法：有界分配，跟踪样本时间，接受解码器一次格式转换。
 写入时间：2026-12-08 02:48。}
function TDesktopH264Transform.Process(const AInput: TBytes; AInputId: UInt64;
  out AOutput: TBytes; out AOutputId: UInt64; ASampleTime: Int64): Boolean;
var
  ABuffer: IMFMediaBuffer;
  ASample: IMFSample;
  AOutputSample: TMftOutput;
  AInfo: TMftOutputInfo;
  AStatus, ALength: Cardinal;
  AData: PByte;
  AResult: HRESULT;
  ATimestamp, ADuration: Int64;
  AAttempt: Integer;
begin
  Result := False;
  AOutput := nil;
  AOutputId := 0;
  if (Length(AInput) = 0) or (Length(AInput) > H264_MAX_PACKET) or
    (AInputId = 0) or (AInputId > H264_MAX_FRAME_ID) then
    raise EArgumentException.Create('Invalid H.264 sample');
  OleCheck(MFCreateSample(ASample));
  OleCheck(MFCreateAlignedMemoryBuffer(Length(AInput), 63, ABuffer));
  OleCheck(ABuffer.Lock(AData, nil, nil));
  try
    Move(AInput[0], AData^, Length(AInput));
  finally
    ABuffer.Unlock;
  end;
  OleCheck(ABuffer.SetCurrentLength(Length(AInput)));
  OleCheck(ASample.AddBuffer(ABuffer));
  if ASampleTime = 0 then
  begin
    ATimestamp := Int64(AInputId) * H264_DURATION;
    ADuration := H264_DURATION;
  end
  else
  begin
    if (ASampleTime <= FLastInputTime) or (ASampleTime > High(Int64) - H264_DURATION) then
      raise EArgumentException.Create('Invalid live H.264 sample time');
    ATimestamp := ASampleTime;
    ADuration := 10000000 div DESKTOP_H264_LIVE_FPS;
    if FLastInputTime <> 0 then
      ADuration := ASampleTime - FLastInputTime;
    if not Assigned(FTimedInputs) then
      FTimedInputs := TDictionary<Int64, UInt64>.Create;
    if FTimedInputs.Count >= 8 then
      raise EInOutError.Create('Live H.264 transform has retained too many input frames');
  end;
  OleCheck(ASample.SetSampleTime(ATimestamp));
  OleCheck(ASample.SetSampleDuration(ADuration));
  OleCheck(FMft.ProcessInput(0, ASample, 0));
  if ASampleTime <> 0 then
  begin
    FTimedInputs.Add(ATimestamp, AInputId);
    FLastInputTime := ATimestamp;
  end;

  for AAttempt := 1 to 2 do
  begin
    AOutputSample := Default(TMftOutput);
    OleCheck(FMft.GetOutputStreamInfo(0, AInfo));
    if AInfo.Flags and MFT_PROVIDES_SAMPLES = 0 then
    begin
      if (AInfo.Size = 0) or (AInfo.Size > H264_MAX_PACKET * 2) then
        raise ENotSupportedException.Create('Unsupported Media Foundation buffer size');
      OleCheck(MFCreateSample(AOutputSample.Sample));
      OleCheck(MFCreateAlignedMemoryBuffer(AInfo.Size, 63, ABuffer));
      OleCheck(AOutputSample.Sample.AddBuffer(ABuffer));
    end;
    AResult := FMft.ProcessOutput(0, 1, AOutputSample, AStatus);
    if AResult = MF_NEED_INPUT then
      Exit;
    if (AAttempt = 1) and (AResult = MF_STREAM_CHANGE) then
      SelectOutput
    else
    begin
      OleCheck(AResult);
      if not Assigned(AOutputSample.Sample) then
        Exit;
      OleCheck(AOutputSample.Sample.GetSampleTime(ATimestamp));
      if ASampleTime = 0 then
      begin
        if ATimestamp < H264_DURATION then
          raise EInOutError.Create('Invalid H.264 output timestamp');
        AOutputId := ATimestamp div H264_DURATION;
      end
      else
      begin
        if not FTimedInputs.TryGetValue(ATimestamp, AOutputId) then
          raise EInOutError.Create('Unknown live H.264 output timestamp');
        FTimedInputs.Remove(ATimestamp);
      end;
      FOutputTime := ATimestamp;
      OleCheck(AOutputSample.Sample.ConvertToContiguousBuffer(ABuffer));
      OleCheck(ABuffer.Lock(AData, nil, @ALength));
      try
        if (ALength = 0) or (ALength > H264_MAX_PACKET) then
          raise EInOutError.Create('Invalid Media Foundation output size');
        SetLength(AOutput, ALength);
        Move(AData^, AOutput[0], ALength);
      finally
        ABuffer.Unlock;
      end;
      Exit(True);
    end;
  end;
end;

{作用：读取受支持的 AVC 帧头。使用位置：解码实例和媒体接收入口。
 实现方法：根据格式验证长度、帧号和显示尺寸，推导有界的编码尺寸。
 写入时间：2026-12-10 22:35。}
function ReadDesktopH264Packet(const APacket: TBytes; out AInfo: TH264FrameInfo): Boolean;
var
  AHeader: TH264NativeHeader;
  ALive: TH264LiveHeader;
begin
  AInfo := Default(TH264FrameInfo);
  if Length(APacket) <= SizeOf(TH264Header) then
    Exit(False);
  Move(APacket[0], AHeader.Header, SizeOf(TH264Header));
  if (AHeader.Header.FrameId = 0) or (AHeader.Header.FrameId > H264_MAX_FRAME_ID) then
    Exit(False);
  case AHeader.Header.Magic of
    H264_MAGIC:
      begin
        AInfo.HeaderSize := SizeOf(TH264Header);
        AInfo.Width := DESKTOP_H264_WIDTH;
        AInfo.Height := DESKTOP_H264_HEIGHT;
        AInfo.EncodedWidth := AInfo.Width;
        AInfo.EncodedHeight := AInfo.Height;
      end;
    H264_NATIVE_MAGIC, H264_LIVE_MAGIC:
      begin
        if Length(APacket) <= SizeOf(AHeader) then
          Exit(False);
        Move(APacket[0], AHeader, SizeOf(AHeader));
        if not DesktopSizeValid(AHeader.Width, AHeader.Height) then
          Exit(False);
        AInfo.HeaderSize := SizeOf(AHeader);
        if AHeader.Header.Magic = H264_LIVE_MAGIC then
        begin
          if Length(APacket) <= SizeOf(ALive) then
            Exit(False);
          Move(APacket[0], ALive, SizeOf(ALive));
          if (ALive.SampleTime <= 0) or (ALive.SampleTime > High(Int64) - H264_DURATION) then
            Exit(False);
          AInfo.HeaderSize := SizeOf(ALive);
          AInfo.SampleTime := ALive.SampleTime;
        end;
        AInfo.Width := AHeader.Width;
        AInfo.Height := AHeader.Height;
        AInfo.EncodedWidth := H264AlignedSize(AInfo.Width);
        AInfo.EncodedHeight := H264AlignedSize(AInfo.Height);
      end;
  else
    Exit(False);
  end;
  AInfo.FrameId := AHeader.Header.FrameId;
  Result := Length(APacket) - AInfo.HeaderSize <= H264_MAX_PACKET;
end;

{作用：验证新解码器可独立接纳的 AVC 基线。使用位置：开始或恢复 H.264 媒体代次。
 实现方法：在 Annex B 访问单元中检查首个 VCL 前的 SPS、PPS 及 IDR。写入时间：2026-12-19 01:41。}
function DesktopH264IsIndependent(const APacket: TBytes): Boolean;
const
  NAL_IDR = 5;
  NAL_SPS = 7;
  NAL_PPS = 8;
var
  AInfo: TH264FrameInfo;
  AIndex, AKind: Integer;
  ASps, APps: Boolean;
begin
  Result := False;
  if not ReadDesktopH264Packet(APacket, AInfo) then
    Exit;
  ASps := False;
  APps := False;
  AIndex := AInfo.HeaderSize;
  while AIndex <= Length(APacket) - 4 do
  begin
    if (APacket[AIndex] = 0) and (APacket[AIndex + 1] = 0) and (APacket[AIndex + 2] = 1) then
    begin
      AKind := APacket[AIndex + 3] and $1F;
      case AKind of
        1..NAL_IDR:
          Exit((AKind = NAL_IDR) and ASps and APps);
        NAL_SPS: ASps := True;
        NAL_PPS: APps := True;
      end;
      Inc(AIndex, 3);
    end;
    Inc(AIndex);
  end;
end;

{作用：识别 H.264 样本封装。使用位置：媒体路由选择解码模块。
 实现方法：识别历史和原分辨率封装的魔数，详细校验由解码入口负责。
 写入时间：2026-12-08 02:48。}
function IsDesktopH264(const APacket: TBytes): Boolean;
var
  AMagic: UInt32;
begin
  if Length(APacket) <= SizeOf(TH264Header) then
    Exit(False);
  Move(APacket[0], AMagic, SizeOf(AMagic));
  Result := (AMagic = H264_MAGIC) or (AMagic = H264_NATIVE_MAGIC) or (AMagic = H264_LIVE_MAGIC);
end;

end.
