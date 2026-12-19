unit Netel.Voice.Windows;

interface

uses
  Netel.Voice.Intf;

type
  TVoiceEndpoint = (veCapture, veRender);
  TVoiceEndpoints = set of TVoiceEndpoint;

  TWindowsVoiceFactory = class(TInterfacedObject, IVoicePlatformFactory)
  private
    FEndpoints: TVoiceEndpoints;
  public
    constructor Create(AEndpoints: TVoiceEndpoints = [veCapture, veRender]);
    function CreateAudioDevice: IVoiceAudioDevice;
    function CreateAudioProcessor: IAudioProcessor;
    function CreateAudioCodec: IVoiceCodec;
  end;

implementation

uses
  System.SysUtils, System.Math, System.Win.ComObj, Winapi.Windows, Winapi.ActiveX,
  Winapi.MMSystem, Netel.AudioProcessing, Netel.Voice.Opus;

const
  CLASS_ENUMERATOR: TGUID = '{BCDE0395-E52F-467C-8E3D-C4579291692E}';
  ENDPOINT_NOT_FOUND = HRESULT($80070490);
  RENDER_FLOW = 0;
  CAPTURE_FLOW = 1;
  ROLE_COMMUNICATIONS = 2;
  CATEGORY_COMMUNICATIONS = 3;
  SHARED_EVENT_CONVERT = $80040000; // AUTOCONVERTPCM | EVENTCALLBACK
  BUFFER_SILENT = 2;
  HNS_PER_MS = 10000;
  SAMPLES_PER_MS = VOICE_RATE div 1000;
  WAIT_AUDIO_MS = 10;
  MAX_BUFFER_MS = 100;

type
  // 仅声明所用 COM 接口到最后一个使用的槽位。未调用的槽位也保留顺序。
  IEndpoint = interface(IUnknown)
    ['{D666063F-1587-4E43-81F1-B948E807363F}']
    function Activate(const AIid: TGUID; AContext: DWORD; AParams: Pointer;
      out AObject): HRESULT; stdcall;
  end;

  IEndpointEnumerator = interface(IUnknown)
    ['{A95664D2-9614-4F35-A746-DE8DB63617E6}']
    function EnumAudioEndpoints(AFlow, AMask: Cardinal; out AList: IUnknown): HRESULT; stdcall;
    function GetDefaultAudioEndpoint(AFlow, ARole: Cardinal; out ADevice: IEndpoint): HRESULT; stdcall;
  end;

  IAudioClient = interface(IUnknown)
    ['{1CB9AD4C-DBFA-4C32-B178-C2F568A703B2}']
    function Initialize(AMode, AFlags: Cardinal; ADuration, APeriod: Int64;
      AFormat: PWaveFormatEx; ASession: PGUID): HRESULT; stdcall;
    function GetBufferSize(out ASize: Cardinal): HRESULT; stdcall;
    function GetStreamLatency(out ATime: Int64): HRESULT; stdcall;
    function GetCurrentPadding(out ASize: Cardinal): HRESULT; stdcall;
    function IsFormatSupported(AMode: Cardinal; AFormat, AClosest: Pointer): HRESULT; stdcall;
    function GetMixFormat(out AFormat: PWaveFormatEx): HRESULT; stdcall;
    function GetDevicePeriod(out ADefault, AMinimum: Int64): HRESULT; stdcall;
    function Start: HRESULT; stdcall;
    function Stop: HRESULT; stdcall;
    function Reset: HRESULT; stdcall;
    function SetEventHandle(AHandle: THandle): HRESULT; stdcall;
    function GetService(const AIid: TGUID; out AObject): HRESULT; stdcall;
  end;

  TClientProperties = record
    Size, Offload, Category, Options: Cardinal;
  end;

  IAudioClient2 = interface(IAudioClient)
    ['{726778CD-F60A-4eda-82DE-E47610CD78AA}']
    function IsOffloadCapable(ACategory: Integer; out ACapable: BOOL): HRESULT; stdcall;
    function SetClientProperties(AProperties: Pointer): HRESULT; stdcall;
  end;

  IAudioCapture = interface(IUnknown)
    ['{C8ADBD64-E71E-48A0-A4DE-185C395CD317}']
    function GetBuffer(out AData: Pointer; out ACount, AFlags: Cardinal;
      APosition, AQpc: PUInt64): HRESULT; stdcall;
    function ReleaseBuffer(ACount: Cardinal): HRESULT; stdcall;
    function GetNextPacketSize(out ACount: Cardinal): HRESULT; stdcall;
  end;

  IAudioRender = interface(IUnknown)
    ['{F294ACFC-3146-4483-A7BF-ADDCA7C260E2}']
    function GetBuffer(ACount: Cardinal; out AData: Pointer): HRESULT; stdcall;
    function ReleaseBuffer(ACount, AFlags: Cardinal): HRESULT; stdcall;
  end;

  TWindowsAudioDevice = class(TInterfacedObject, IVoiceAudioDevice, IVoiceRenderDrain)
  private
    FEndpoints: TVoiceEndpoints;
    FCom: Boolean;
    FEvents: array[0..1] of THandle;
    FInput, FOutput: IAudioClient;
    FMicrophone: IAudioCapture;
    FSpeaker: IAudioRender;
    FCapacity, FPadding: Cardinal;
    FBuffer: array[0..MAX_BUFFER_MS * SAMPLES_PER_MS - 1] of SmallInt;
    FCount, FLatency: Integer;
    function OpenEndpoint(const ADevices: IEndpointEnumerator; AFlow: Cardinal): IAudioClient;
  public
    constructor Create(AEndpoints: TVoiceEndpoints);
    procedure Open;
    procedure WaitForAudio;
    function Capture(out ABlock: TVoiceBlock; out ADelayMs: Integer): Boolean;
    function CanRender: Boolean;
    function RenderPending: Boolean;
    procedure Render(const ABlock: TVoiceBlock);
    destructor Destroy; override;
  end;

{作用：配置 Windows 端点方向。使用位置：通话及录音点播的组装入口。
 实现方法：默认维持双向通话，录音和点播明确指定单端。写入时间：2026-12-12 00:30。}
constructor TWindowsVoiceFactory.Create(AEndpoints: TVoiceEndpoints);
begin
  inherited Create;
  FEndpoints := AEndpoints;
end;

{作用：保留设备端点方向。使用位置：工厂创建 WASAPI 设备。
 实现方法：仅记录所需端点，打开及释放在音频线程。写入时间：2026-12-12 00:30。}
constructor TWindowsAudioDevice.Create(AEndpoints: TVoiceEndpoints);
begin
  inherited Create;
  FEndpoints := AEndpoints;
end;

{作用：选择系统设备。使用位置：Windows 组装。
 实现方法：每通电话创建独立对象。写入时间：2026-12-11 21:31。}
function TWindowsVoiceFactory.CreateAudioDevice: IVoiceAudioDevice;
begin
  Result := TWindowsAudioDevice.Create(FEndpoints);
end;

{作用：选择音频处理器。使用位置：Windows 组装。
 实现方法：加载可旁路的 APM。写入时间：2026-12-11 21:31。}
function TWindowsVoiceFactory.CreateAudioProcessor: IAudioProcessor;
begin
  Result := TAudioProcessor.Create;
end;

{作用：选择语音编码器。使用位置：Windows 组装。
 实现方法：延迟加载 Opus。写入时间：2026-12-11 21:31。}
function TWindowsVoiceFactory.CreateAudioCodec: IVoiceCodec;
begin
  Result := TOpusCodec.Create;
end;

{作用：打开默认通信端点。使用位置：音频线程启动。
 实现方法：共享引擎负责格式转换，按设备默认周期分配至少两块空间。写入时间：2026-12-11 21:31。}
function TWindowsAudioDevice.OpenEndpoint(const ADevices: IEndpointEnumerator;
  AFlow: Cardinal): IAudioClient;
var
  ADevice: IEndpoint;
  AClient: IAudioClient2;
  AProps: TClientProperties;
  AFormat: TWaveFormatEx;
  ADefault, AMinimum, ALatency: Int64;
  AStatus: HRESULT;
begin
  AStatus := ADevices.GetDefaultAudioEndpoint(AFlow, ROLE_COMMUNICATIONS, ADevice);
  if AStatus = ENDPOINT_NOT_FOUND then
  begin
    if AFlow = CAPTURE_FLOW then
      raise EInvalidOpException.Create('未找到可用麦克风。请检查 Windows 声音输入设置。使用远程桌面时，请启用录音重定向后重新连接。');
    raise EInvalidOpException.Create('未找到播放设备。请在 Windows 声音设置中选择扬声器或耳机。');
  end;
  OleCheck(AStatus);
  OleCheck(ADevice.Activate(IAudioClient, CLSCTX_ALL, nil, Result));
  if Supports(Result, IAudioClient2, AClient) then
  begin
    AProps := Default(TClientProperties);
    AProps.Size := SizeOf(AProps);
    AProps.Category := CATEGORY_COMMUNICATIONS;
    OleCheck(AClient.SetClientProperties(@AProps));
  end;
  AFormat := Default(TWaveFormatEx);
  AFormat.wFormatTag := WAVE_FORMAT_PCM;
  AFormat.nChannels := 1;
  AFormat.nSamplesPerSec := VOICE_RATE;
  AFormat.wBitsPerSample := 16;
  AFormat.nBlockAlign := SizeOf(SmallInt);
  AFormat.nAvgBytesPerSec := VOICE_RATE * AFormat.nBlockAlign;
  OleCheck(Result.GetDevicePeriod(ADefault, AMinimum));
  OleCheck(Result.Initialize(0, SHARED_EVENT_CONVERT,
    Max(ADefault * 2, Int64(20 * HNS_PER_MS)), 0, @AFormat, nil));
  FEvents[AFlow] := CreateEvent(nil, False, False, nil);
  if FEvents[AFlow] = 0 then
    RaiseLastOSError;
  OleCheck(Result.SetEventHandle(FEvents[AFlow]));
  if Succeeded(Result.GetStreamLatency(ALatency)) then
    Inc(FLatency, Integer(ALatency div HNS_PER_MS));
end;

{作用：启动双向音频。使用位置：确认接通后。
 实现方法：同一线程初始化 COM 并获得采集和播放服务。写入时间：2026-12-11 21:31。}
procedure TWindowsAudioDevice.Open;
var
  ADevices: IEndpointEnumerator;
begin
  OleCheck(CoInitializeEx(nil, COINIT_MULTITHREADED));
  FCom := True;
  OleCheck(CoCreateInstance(CLASS_ENUMERATOR, nil, CLSCTX_ALL, IEndpointEnumerator, ADevices));
  if veRender in FEndpoints then
    FOutput := OpenEndpoint(ADevices, RENDER_FLOW);
  if veCapture in FEndpoints then
    FInput := OpenEndpoint(ADevices, CAPTURE_FLOW);
  if Assigned(FOutput) then
  begin
    OleCheck(FOutput.GetBufferSize(FCapacity));
    OleCheck(FOutput.GetService(IAudioRender, FSpeaker));
  end;
  if Assigned(FInput) then
    OleCheck(FInput.GetService(IAudioCapture, FMicrophone));
  if Assigned(FOutput) then
    OleCheck(FOutput.Start);
  if Assigned(FInput) then
    OleCheck(FInput.Start);
end;

{作用：等待任一端点事件。使用位置：音频循环末尾。
 实现方法：有界等待以响应停止。写入时间：2026-12-11 21:31。}
procedure TWindowsAudioDevice.WaitForAudio;
var
  AWait: Cardinal;
begin
  if FEndpoints = [veCapture, veRender] then
    AWait := WaitForMultipleObjects(Length(FEvents), @FEvents[0], False, WAIT_AUDIO_MS)
  else if veCapture in FEndpoints then
    AWait := WaitForSingleObject(FEvents[CAPTURE_FLOW], WAIT_AUDIO_MS)
  else
    AWait := WaitForSingleObject(FEvents[RENDER_FLOW], WAIT_AUDIO_MS);
  if AWait = WAIT_FAILED then
    RaiseLastOSError;
end;

{作用：组合十毫秒采集块。使用位置：设备有数据时。
 实现方法：及时归还系统缓冲并保留不足一块的余样。写入时间：2026-12-11 21:31。}
function TWindowsAudioDevice.Capture(out ABlock: TVoiceBlock; out ADelayMs: Integer): Boolean;
var
  ACount, AFlags: Cardinal;
  AData: Pointer;
begin
  while FCount < VOICE_BLOCK do
  begin
    OleCheck(FMicrophone.GetNextPacketSize(ACount));
    if ACount = 0 then
      Exit(False);
    OleCheck(FMicrophone.GetBuffer(AData, ACount, AFlags, nil, nil));
    try
      if (ACount = 0) or (ACount > Cardinal(Length(FBuffer) - FCount)) then
        Exit(False);
      if (AFlags and BUFFER_SILENT) <> 0 then
        FillChar(FBuffer[FCount], ACount * SizeOf(SmallInt), 0)
      else
        Move(AData^, FBuffer[FCount], ACount * SizeOf(SmallInt));
      Inc(FCount, ACount);
    finally
      OleCheck(FMicrophone.ReleaseBuffer(ACount));
    end;
  end;
  Move(FBuffer[0], ABlock, SizeOf(ABlock));
  Dec(FCount, VOICE_BLOCK);
  if FCount > 0 then
    Move(FBuffer[VOICE_BLOCK], FBuffer[0], FCount * SizeOf(SmallInt));
  ADelayMs := Min(500, FLatency + (Integer(FPadding) + FCount) div SAMPLES_PER_MS);
  Result := True;
end;

{作用：检查播放余量。使用位置：解码前。
 实现方法：仅当可以提交整个参考块时推进播放时钟。写入时间：2026-12-11 21:31。}
function TWindowsAudioDevice.CanRender: Boolean;
begin
  OleCheck(FOutput.GetCurrentPadding(FPadding));
  Result := FPadding + VOICE_BLOCK <= FCapacity;
end;

{作用：判断录音尾部是否已播放。使用位置：点播完毕后关闭播放端点前。
 实现方法：使用 WASAPI padding，避免释放未播放的最后一块。写入时间：2026-12-12 00:30。}
function TWindowsAudioDevice.RenderPending: Boolean;
begin
  OleCheck(FOutput.GetCurrentPadding(FPadding));
  Result := FPadding > 0;
end;

{作用：提交下一块播放样本。使用位置：播放循环。
 实现方法：拷贝完立即归还设备缓冲。写入时间：2026-12-11 21:31。}
procedure TWindowsAudioDevice.Render(const ABlock: TVoiceBlock);
var
  AData: Pointer;
begin
  OleCheck(FSpeaker.GetBuffer(VOICE_BLOCK, AData));
  Move(ABlock, AData^, SizeOf(ABlock));
  OleCheck(FSpeaker.ReleaseBuffer(VOICE_BLOCK, 0));
  Inc(FPadding, VOICE_BLOCK);
end;

{作用：关闭音频端点。使用位置：音频线程结束或打开失败。
 实现方法：先停流、释放 COM 接口，再关闭事件和 COM。写入时间：2026-12-11 21:31。}
destructor TWindowsAudioDevice.Destroy;
var
  AHandle: THandle;
begin
  if Assigned(FInput) then
    FInput.Stop;
  if Assigned(FOutput) then
    FOutput.Stop;
  FMicrophone := nil;
  FSpeaker := nil;
  FInput := nil;
  FOutput := nil;
  for AHandle in FEvents do
    if AHandle <> 0 then
      CloseHandle(AHandle);
  if FCom then
    CoUninitialize;
  inherited Destroy;
end;

end.
