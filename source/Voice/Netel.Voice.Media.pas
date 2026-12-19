unit Netel.Voice.Media;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.Generics.Collections,
  Netel.Voice.Intf, NetelV.Protocol;

const
  VOICE_TIMEOUT_MS = 10000;
  VOICE_WINDOW = 10;

type
  TVoiceHeader = packed record
    Version: Byte;
    CallId: TGUID;
    Timestamp: Cardinal;
  end;

  TVoiceKeys = record
    Send, Receive: TNetelVKey;
  end;

  TVoicePacket = record
    Data: TBytes;
    Tick: UInt64;
  end;

  TVoiceMedia = class(TThread)
  private
    // UDP 线程只写 In，通讯线程只读 Out。解绑并退出音频线程后才能释放队列。
    FIn, FOut: TThreadedQueue<TVoicePacket>;
    // 通讯线程写命令，音频线程写状态，两个方向均零等待。
    FCommands: TThreadedQueue<TVoiceAction>;
    FReports: TThreadedQueue<TVoiceAudioStatus>;
    FOwnerWake: TEvent;
    FFactory: IVoicePlatformFactory;
    FKeys: TVoiceKeys;
    FId: TGUID;
    FError: string;
    // 下列状态仅归音频线程，设备及编解码器也在该线程释放。
    FSequence, FNext, FHighest, FLastPacket, FLastCapture: UInt64;
    FReplay: TNetelVReplayWindow;
    FSlots: array[0..VOICE_WINDOW - 1] of TBytes;
    FPlaying, FStarted, FCapture, FRender: Boolean;
    FTarget, FGood: Integer;
    procedure SendFrame(const AData: TBytes);
    procedure ReceiveFrame(const AData: TBytes);
    procedure ReadFrame(const ACodec: IVoiceCodec; out AFrame: TVoiceFrame);
    procedure RunAudio;
  protected
    procedure Execute; override;
  public
    constructor Create(const AFactory: IVoicePlatformFactory; const AId: TGUID;
      const AKeys: TVoiceKeys; AWake: TEvent; ACapture: Boolean = True; ARender: Boolean = True);
    destructor Destroy; override;
    procedure Enqueue(const APeer: string; AProof: UInt64; const AData: TBytes);
    function Pop(out AData: TBytes): Boolean;
    procedure Toggle(AAction: TVoiceAction);
    function ReadStatus(out AStatus: TVoiceAudioStatus): Boolean;
    property ErrorText: string read FError;
  end;

implementation

uses
  System.Math;

const
  MAX_AGE_MS = 120;
  MIN_PREFILL = 2;
  MAX_PREFILL = 5;
  STABLE_FRAMES = 250;
  AUDIO_BATCH = 8;
  STATUS_INTERVAL_MS = 500;
  CONTROL_DEPTH = 8;

{作用：构造独立媒体通道。使用位置：接通时。
 实现方法：绑定完成前保持挂起，队列满或空均不阻塞。写入时间：2026-12-11 21:33。}
constructor TVoiceMedia.Create(const AFactory: IVoicePlatformFactory; const AId: TGUID;
  const AKeys: TVoiceKeys; AWake: TEvent; ACapture, ARender: Boolean);
begin
  inherited Create(True);
  FCommands := TThreadedQueue<TVoiceAction>.Create(CONTROL_DEPTH, 0, 0);
  FReports := TThreadedQueue<TVoiceAudioStatus>.Create(CONTROL_DEPTH, 0, 0);
  FFactory := AFactory;
  FCapture := ACapture;
  FRender := ARender;
  FOwnerWake := AWake;
  FKeys := AKeys;
  FId := AId;
  FTarget := MIN_PREFILL;
  FIn := TThreadedQueue<TVoicePacket>.Create(VOICE_WINDOW, 0, 0);
  FOut := TThreadedQueue<TVoicePacket>.Create(VOICE_WINDOW, 0, 0);
end;

{作用：回收本轮队列。使用位置：通讯线程解绑后。
 实现方法：等待音频线程退出，清除密钥副本。写入时间：2026-12-11 21:33。}
destructor TVoiceMedia.Destroy;
begin
  Terminate;
  if not Suspended then
    WaitFor;
  FCommands.Free;
  FReports.Free;
  FIn.Free;
  FOut.Free;
  FillChar(FKeys, SizeOf(FKeys), 0);
  inherited Destroy;
end;

{作用：接收绑定通道的 UDP 负载。使用位置：UDP 短回调。
 实现方法：仅保留会话层已拷贝的数据和到达时间。写入时间：2026-12-11 21:33。}
procedure TVoiceMedia.Enqueue(const APeer: string; AProof: UInt64; const AData: TBytes);
var
  APacket: TVoicePacket;
begin
  if (Length(AData) <= NetelVTunnelOverhead + SizeOf(TVoiceHeader)) or
    (Length(AData) > NetelVTunnelOverhead + SizeOf(TVoiceHeader) + VOICE_MAX_PACKET) then
    Exit;
  APacket.Data := AData;
  APacket.Tick := TThread.GetTickCount64;
  FIn.PushItem(APacket);
end;

{作用：取到期前的密文。使用位置：通讯线程发送。
 实现方法：丢弃过期帧，不做重传。写入时间：2026-12-11 21:33。}
function TVoiceMedia.Pop(out AData: TBytes): Boolean;
var
  APacket: TVoicePacket;
begin
  while FOut.PopItem(APacket) = wrSignaled do
    if TThread.GetTickCount64 - APacket.Tick <= MAX_AGE_MS then
    begin
      AData := APacket.Data;
      Exit(True);
    end;
  Result := False;
end;

{作用：封装独立加密数据报。使用位置：每两块采集后。
 实现方法：使用本轮本方向密钥和单调序号。写入时间：2026-12-11 21:33。}
procedure TVoiceMedia.SendFrame(const AData: TBytes);
var
  AHeader: TVoiceHeader;
  APlain: TBytes;
  APacket: TVoicePacket;
begin
  AHeader.Version := 1;
  AHeader.CallId := FId;
  AHeader.Timestamp := Cardinal(FSequence * VOICE_SAMPLES);
  SetLength(APlain, SizeOf(AHeader) + Length(AData));
  Move(AHeader, APlain[0], SizeOf(AHeader));
  Move(AData[0], APlain[SizeOf(AHeader)], Length(AData));
  APacket.Data := SealNetelVTunnel(FKeys.Send, FSequence, APlain);
  APacket.Tick := TThread.GetTickCount64;
  if (FOut.PushItem(APacket) = wrSignaled) and Assigned(FOwnerWake) then
    FOwnerWake.SetEvent;
end;

{作用：认证并重排音频。使用位置：音频线程入站。
 实现方法：验签后核对通话和时钟，跳过已过播放时限的包。写入时间：2026-12-11 21:33。}
procedure TVoiceMedia.ReceiveFrame(const AData: TBytes);
var
  AHeader: TVoiceHeader;
  APlain: TBytes;
  ASeq: UInt64;
  AIndex: Integer;
begin
  if not OpenNetelVTunnel(FKeys.Receive, FReplay, AData, APlain) then
    Exit;
  Move(AData[0], ASeq, SizeOf(ASeq));
  Move(APlain[0], AHeader, SizeOf(AHeader));
  if (AHeader.Version <> 1) or not IsEqualGUID(AHeader.CallId, FId) or
    (AHeader.Timestamp <> Cardinal((ASeq - 1) * VOICE_SAMPLES)) then
    Exit;
  if (FNext = 0) or (ASeq >= FNext + VOICE_WINDOW) then
  begin
    for AIndex := 0 to High(FSlots) do
      FSlots[AIndex] := nil;
    FNext := ASeq;
    FPlaying := False;
  end;
  if ASeq < FNext then
  begin
    if FStarted or (FHighest - ASeq >= VOICE_WINDOW) then
      Exit;
    FNext := ASeq;
  end;
  FLastPacket := TThread.GetTickCount64;
  if ASeq > FHighest then
    FHighest := ASeq;
  FSlots[ASeq mod VOICE_WINDOW] := Copy(APlain, SizeOf(AHeader), MaxInt);
end;

{作用：按播放时钟提供帧。使用位置：每两块播放前。
 实现方法：短缺时使用 PLC，耗尽后增加预缓冲，稳定后逐步恢复。写入时间：2026-12-11 21:33。}
procedure TVoiceMedia.ReadFrame(const ACodec: IVoiceCodec; out AFrame: TVoiceFrame);
var
  ASlot: Integer;
begin
  if not FPlaying then
  begin
    FPlaying := (FNext <> 0) and (FHighest + 1 >= FNext + UInt64(FTarget));
    if not FPlaying then
    begin
      FillChar(AFrame, SizeOf(AFrame), 0);
      Exit;
    end;
  end;
  FStarted := True;
  ASlot := FNext mod VOICE_WINDOW;
  ACodec.Decode(FSlots[ASlot], AFrame);
  if FNext > FHighest then
  begin
    FPlaying := False;
    FTarget := Min(MAX_PREFILL, FTarget + 1);
    FGood := 0;
  end
  else
  begin
    Inc(FGood);
    if FGood >= STABLE_FRAMES then
    begin
      FTarget := Max(MIN_PREFILL, FTarget - 1);
      FGood := 0;
    end;
  end;
  FSlots[ASlot] := nil;
  Inc(FNext);
end;

{作用：提交开关请求。使用位置：通讯线程。
 实现方法：队列饱和时不改变界面所示状态。写入时间：2026-12-11 23:27。}
procedure TVoiceMedia.Toggle(AAction: TVoiceAction);
begin
  FCommands.PushItem(AAction);
end;

{作用：获取最新处理状态。使用位置：通讯线程。
 实现方法：合并尚未展示的快照。写入时间：2026-12-11 23:27。}
function TVoiceMedia.ReadStatus(out AStatus: TVoiceAudioStatus): Boolean;
var
  AReport: TVoiceAudioStatus;
begin
  Result := False;
  while FReports.PopItem(AReport) = wrSignaled do
  begin
    AStatus := AReport;
    Result := True;
  end;
end;

{作用：驱动双向音频。使用位置：音频线程。
 实现方法：有限批次交替收包、播放和采集，按实际播放节奏提供参考。写入时间：2026-12-11 21:33。}
procedure TVoiceMedia.RunAudio;
var
  ADevice: IVoiceAudioDevice;
  AProcessor: IAudioProcessor;
  ACodec: IVoiceCodec;
  AInput, AOutput: TVoiceFrame;
  ARead, AWrite, AIndex, ADelay: Integer;
  APacket: TVoicePacket;
  ANow, ANextReport: UInt64;
  AAction: TVoiceAction;
  AStatus: TVoiceAudioStatus;
  AAvailable: Boolean;
begin
  AStatus := Default(TVoiceAudioStatus);
  ANextReport := 0;
  ACodec := FFactory.CreateAudioCodec;
  AProcessor := FFactory.CreateAudioProcessor;
  ADevice := FFactory.CreateAudioDevice;
  ADevice.Open;
  ARead := 0;
  AWrite := 0;
  FLastCapture := TThread.GetTickCount64;
  FLastPacket := FLastCapture;
  while not Terminated do
  begin
    if FCommands.PopItem(AAction) = wrSignaled then
    begin
      if Assigned(AProcessor) then
        AProcessor.Toggle(AAction);
      ANextReport := 0;
    end;
    for AIndex := 1 to VOICE_WINDOW do
    begin
      if FIn.PopItem(APacket) <> wrSignaled then
        Break;
      if TThread.GetTickCount64 - APacket.Tick <= MAX_AGE_MS then
        ReceiveFrame(APacket.Data);
    end;
    for AIndex := 1 to AUDIO_BATCH do
    begin
      if Terminated or not FRender or not ADevice.CanRender then
        Break;
      if AWrite = 0 then
        ReadFrame(ACodec, AOutput);
      ADevice.Render(AOutput[AWrite]);
      if Assigned(AProcessor) then
        AProcessor.ProcessRender(AOutput[AWrite]);
      AWrite := 1 - AWrite;
    end;
    for AIndex := 1 to AUDIO_BATCH do
    begin
      if Terminated or not FCapture or not ADevice.Capture(AInput[ARead], ADelay) then
        Break;
      FLastCapture := TThread.GetTickCount64;
      AStatus.Ready := True;
      AStatus.DelayMs := ADelay;
      if Assigned(AProcessor) then
        AProcessor.ProcessCapture(AInput[ARead], ADelay);
      if ARead = 1 then
        SendFrame(ACodec.Encode(AInput));
      ARead := 1 - ARead;
    end;
    ANow := TThread.GetTickCount64;
    AAvailable := Assigned(AProcessor) and AProcessor.Active;
    if AStatus.Ready and ((ANow >= ANextReport) or (AAvailable <> AStatus.Available)) then
    begin
      AStatus.Available := AAvailable;
      if AAvailable then
        AStatus.Effects := AProcessor.Effects
      else
        AStatus.Effects := [];
      if FReports.PushItem(AStatus) = wrSignaled then
        ANextReport := ANow + STATUS_INTERVAL_MS;
    end;
    if FCapture and (ANow - FLastCapture >= VOICE_TIMEOUT_MS) then
      raise EInvalidOpException.Create('麦克风采集超时');
    if FRender and (ANow - FLastPacket >= VOICE_TIMEOUT_MS) then
      raise EInvalidOpException.Create('未收到对方语音，通话已结束');
    ADevice.WaitForAudio;
  end;
end;

{作用：隔离设备或编解码故障。使用位置：后台线程入口。
 实现方法：故障即退出本轮，通讯线程在结束后读取错误。写入时间：2026-12-11 21:33。}
procedure TVoiceMedia.Execute;
begin
  try
    if not Terminated then
      RunAudio;
  except
    on AError: Exception do
      FError := AError.Message;
  end;
  if Assigned(FOwnerWake) then
    FOwnerWake.SetEvent;
end;

end.
