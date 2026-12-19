unit Netel.Voice.Message;

interface

uses
  System.Classes, System.SysUtils, Netel.Voice.Intf;

type
  // UI thread owns each task. Only Execute creates and uses the audio device.
  // Result fields can be read after Completed returns True.
  TVoiceMessageTask = class(TThread)
  private
    FFactory: IVoicePlatformFactory;
    FPlayback: Boolean;
    FClip, FRecording: TBytes;
    FErrorText: string;
    FFinishRequested: Integer;
    procedure RecordClip(const ADevice: IVoiceAudioDevice; const ACodec: IVoiceCodec);
    procedure PlayClip(const ADevice: IVoiceAudioDevice; const ACodec: IVoiceCodec);
    function WaitForRender(const ADevice: IVoiceAudioDevice): Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const AFactory: IVoicePlatformFactory; APlayback: Boolean;
      const AClip: TBytes = nil);
    procedure FinishRecording;
    function Completed: Boolean;
    property Recording: TBytes read FRecording;
    property ErrorText: string read FErrorText;
  end;

implementation

uses
  System.SyncObjs, Winapi.Windows, P2P.Protocol;

const
  VOICE_DEVICE_TIMEOUT_MS = 5000;

{作用：设置一次录制或点播任务。使用位置：聊天 Frame。
 实现方法：启动独立音频线程，设备由注入的工厂创建。写入时间：2026-12-12 00:30。}
constructor TVoiceMessageTask.Create(const AFactory: IVoicePlatformFactory; APlayback: Boolean;
  const AClip: TBytes);
begin
  inherited Create(False);
  FFactory := AFactory;
  FPlayback := APlayback;
  FClip := AClip;
end;

{作用：请求封口录音。使用位置：在语音按钮内释放。
 实现方法：以原子标志通知音频线程，取消则沿用 Terminate。写入时间：2026-12-12 00:30。}
procedure TVoiceMessageTask.FinishRecording;
begin
  TInterlocked.Exchange(FFinishRequested, 1);
end;

{作用：检查结果是否可读。使用位置：主线程定时器。
 实现方法：零超时检查线程退出，保证设备释放和结果写入已完成。写入时间：2026-12-12 00:30。}
function TVoiceMessageTask.Completed: Boolean;
begin
  Result := WaitForSingleObject(Handle, 0) = WAIT_OBJECT_0;
end;

{作用：本地录制语音消息。使用位置：音频任务。
 实现方法：逐帧编码到有界内存，达到时长或容量限制时结束采集。写入时间：2026-12-12 00:30。}
procedure TVoiceMessageTask.RecordClip(const ADevice: IVoiceAudioDevice; const ACodec: IVoiceCodec);
var
  AFrame: TVoiceFrame;
  AStream: TMemoryStream;
  APacket: TBytes;
  AHeader: array[0..1] of Byte;
  ABlock, ADelay, ACount: Integer;
  ALastCapture: UInt64;
  AVersion: Byte;
begin
  AStream := TMemoryStream.Create;
  try
    AVersion := CHAT_VOICE_VERSION;
    AStream.WriteBuffer(AVersion, SizeOf(AVersion));
    ABlock := 0;
    ACount := 0;
    ALastCapture := GetTickCount64;
    while not Terminated and (TInterlocked.CompareExchange(FFinishRequested, 0, 0) = 0) and
      (ACount < CHAT_VOICE_MAX_FRAMES) do
    begin
      if not ADevice.Capture(AFrame[ABlock], ADelay) then
      begin
        if GetTickCount64 - ALastCapture >= VOICE_DEVICE_TIMEOUT_MS then
          raise EInOutError.Create('麦克风没有返回录音数据');
        ADevice.WaitForAudio;
        Continue;
      end;
      ALastCapture := GetTickCount64;
      Inc(ABlock);
      if ABlock < Length(AFrame) then
        Continue;
      ABlock := 0;
      APacket := ACodec.Encode(AFrame);
      if (Length(APacket) = 0) or (Length(APacket) > CHAT_VOICE_PACKET_BYTES) then
        raise EInOutError.Create('语音编码返回了无效数据');
      if AStream.Size + SizeOf(AHeader) + Length(APacket) > CHAT_VOICE_MAX_BYTES then
        Break;
      AHeader[0] := Byte(Length(APacket) and $FF);
      AHeader[1] := Byte(Length(APacket) shr 8);
      AStream.WriteBuffer(AHeader, SizeOf(AHeader));
      AStream.WriteBuffer(APacket[0], Length(APacket));
      Inc(ACount);
    end;
    if not Terminated and (ACount > 0) then
    begin
      SetLength(FRecording, AStream.Size);
      Move(AStream.Memory^, FRecording[0], Length(FRecording));
    end;
  finally
    AStream.Free;
  end;
end;

{作用：等候播放设备可写。使用位置：点播线程逐块提交 PCM。
 实现方法：可取消的有界等候，设备停滞时结束本次播放。写入时间：2026-12-12 00:30。}
function TVoiceMessageTask.WaitForRender(const ADevice: IVoiceAudioDevice): Boolean;
var
  AStarted: UInt64;
begin
  AStarted := GetTickCount64;
  while not Terminated do
  begin
    if ADevice.CanRender then
      Exit(True);
    if GetTickCount64 - AStarted >= VOICE_DEVICE_TIMEOUT_MS then
      raise EInOutError.Create('播放设备没有响应');
    ADevice.WaitForAudio;
  end;
  Result := False;
end;

{作用：播放一条已校验的录音。使用位置：音频任务。
 实现方法：依设备节奏解码并写入 PCM，等待末段播完后关闭设备。写入时间：2026-12-12 00:30。}
procedure TVoiceMessageTask.PlayClip(const ADevice: IVoiceAudioDevice; const ACodec: IVoiceCodec);
var
  AOffset, ACount, ABlock: Integer;
  AFrame: TVoiceFrame;
  ADrain: IVoiceRenderDrain;
  AStarted: UInt64;
begin
  AOffset := SizeOf(Byte);
  while not Terminated and ReadChatVoicePacket(FClip, AOffset, ACount) do
  begin
    ACodec.Decode(Copy(FClip, AOffset, ACount), AFrame);
    Inc(AOffset, ACount);
    for ABlock := Low(AFrame) to High(AFrame) do
    begin
      if not WaitForRender(ADevice) then
        Exit;
      ADevice.Render(AFrame[ABlock]);
    end;
  end;
  if Supports(ADevice, IVoiceRenderDrain, ADrain) then
  begin
    AStarted := GetTickCount64;
    while not Terminated and ADrain.RenderPending do
    begin
      if GetTickCount64 - AStarted >= VOICE_DEVICE_TIMEOUT_MS then
        raise EInOutError.Create('播放设备没有完成输出');
      ADevice.WaitForAudio;
    end;
  end;
end;

{作用：运行一次独立音频操作。使用位置：音频线程入口。
 实现方法：按需构建设备和编解码器，将错误作为本次操作结果。
 写入时间：2026-12-12 00:30。}
procedure TVoiceMessageTask.Execute;
var
  ADevice: IVoiceAudioDevice;
  ACodec: IVoiceCodec;
begin
  try
    if Terminated then
      Exit;
    if FPlayback and (ChatVoiceDurationMs(FClip) = 0) then
      raise EArgumentException.Create('无法读取这条语音消息');
    ACodec := FFactory.CreateAudioCodec;
    if Terminated then
      Exit;
    ADevice := FFactory.CreateAudioDevice;
    ADevice.Open;
    if FPlayback then
      PlayClip(ADevice, ACodec)
    else
      RecordClip(ADevice, ACodec);
  except
    on AError: Exception do
      FErrorText := AError.Message;
  end;
end;

end.
