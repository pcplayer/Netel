unit P2P.Desktop.MediaWorker;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, Winapi.Windows,
  P2P.Desktop.Types, P2P.Desktop.Stream.Intf, P2P.Desktop.H264.Encoder;

type
  TDesktopMediaRole = (dmCapture, dmEncode, dmDecode, dmEncodeJpeg);

  TDesktopEncoderParameters = record
    Bitrate, Quality: Cardinal;
    Mode: TDesktopH264RateMode;
  end;

  TDesktopMediaResult = record
    Payload: TBytes;
    Frame: TDesktopFrame;
    DeltaFrame: TDesktopFrame;
    ErrorText: string;
    ElapsedUs: UInt64;
    ReadbackBytes: UInt64;
    CaptureTime: Int64;
    AppliedSettings: TDesktopEncoderParameters;
    EncoderRestarted: Boolean;
    SettingsError: string;
    RefinementQuality: Cardinal;
    RefinementError: string;
  end;

  TDesktopMediaWorker = class(TThread)
  private
    FWake: TEvent;
    FOwnerWake: TEvent;
    FLock: TCriticalSection;
    FMonitor: HMONITOR;
    FRole: TDesktopMediaRole;
    FNativeH264: Boolean;
    FLive: Boolean;
    FCaptureTime: Int64;
    FCaptureWaitMs: Cardinal;
    FBusy, FReady: Boolean;
    FRefinementLimit: Integer;
    FEncoderParameters: TDesktopEncoderParameters;
    FPayload: TBytes;
    FFrame: TDesktopFrame;
    FResult: TDesktopMediaResult;
  protected
    procedure Execute; override;
  public
    constructor Create(ARole: TDesktopMediaRole; AMonitor: HMONITOR; ANativeH264: Boolean = False;
      ALive: Boolean = False; AOwnerWake: TEvent = nil);
    destructor Destroy; override;
    procedure Cancel;
    function Submit(const APayload: TBytes; const AFrame: TDesktopFrame;
      ABitrate: Cardinal = 0; AMode: TDesktopH264RateMode = dhmCbr;
      AQuality: Cardinal = DESKTOP_H264_DEFAULT_QUALITY; ARefinementLimit: Integer = 0;
      ACaptureTime: Int64 = 0; ACaptureWaitMs: Cardinal = 0): Boolean;
    function Take(out AResult: TDesktopMediaResult): Boolean;
  end;

implementation

uses
  Winapi.ActiveX, System.Win.ComObj, System.Diagnostics, P2P.Desktop.Dxgi, P2P.Desktop.Canvas,
  P2P.Desktop.Stream, P2P.Desktop.H264;

const
  DESKTOP_H264_REFINEMENT_QUALITY = 95;
  DESKTOP_H264_REFINEMENT_FALLBACK_QUALITY = 85;

{作用：准备一个桌面编解码工作者。使用位置：打开已获准的发送或观看。
 实现方法：创建挂起的线程并为一项工作及其结果分配固定槽位。写入时间：2026-12-10 11:34。}
constructor TDesktopMediaWorker.Create(ARole: TDesktopMediaRole; AMonitor: HMONITOR;
  ANativeH264, ALive: Boolean; AOwnerWake: TEvent);
begin
  inherited Create(True);
  FRole := ARole;
  FNativeH264 := ANativeH264;
  FLive := ALive;
  FOwnerWake := AOwnerWake;
  FMonitor := AMonitor;
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
end;

{作用：停止并释放工作者。使用位置：桌面会话销毁。
 实现方法：唤醒线程，待其释放 DXGI 和 Media Foundation 后再清理同步对象。
 写入时间：2026-12-10 11:25。}
destructor TDesktopMediaWorker.Destroy;
begin
  Cancel;
  if not Suspended then
    WaitFor;
  FWake.Free;
  FLock.Free;
  inherited Destroy;
end;

{作用：要求当前工作者退出。使用位置：通讯线程立即撤销媒体时。
 实现方法：设置停止标志并异步唤醒等待线程。写入时间：2026-12-10 11:25。}
procedure TDesktopMediaWorker.Cancel;
begin
  Terminate;
  if Assigned(FWake) then
    FWake.SetEvent;
end;

{作用：提交一个采集或解码任务。使用位置：通讯线程已有发送额度或完整载荷时。
 实现方法：仅在任务和结果槽均空闲时接受。写入时间：2026-12-10 11:25。}
function TDesktopMediaWorker.Submit(const APayload: TBytes; const AFrame: TDesktopFrame;
  ABitrate: Cardinal; AMode: TDesktopH264RateMode; AQuality: Cardinal;
  ARefinementLimit: Integer; ACaptureTime: Int64; ACaptureWaitMs: Cardinal): Boolean;
begin
  FLock.Acquire;
  try
    Result := not Terminated and not FBusy;
    if not Result then
      Exit;
    FPayload := APayload;
    FFrame := AFrame;
    FEncoderParameters.Bitrate := ABitrate;
    FEncoderParameters.Mode := AMode;
    FEncoderParameters.Quality := AQuality;
    FRefinementLimit := ARefinementLimit;
    FCaptureTime := ACaptureTime;
    FCaptureWaitMs := ACaptureWaitMs;
    FBusy := True;
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

{作用：取一次任务的结果并释放槽位。使用位置：通讯线程调度。
 实现方法：短锁内移动共享引用，编码和解码均在锁外。写入时间：2026-12-10 11:25。}
function TDesktopMediaWorker.Take(out AResult: TDesktopMediaResult): Boolean;
begin
  FLock.Acquire;
  try
    Result := FReady;
    if Result then
    begin
      AResult := FResult;
      FResult := Default(TDesktopMediaResult);
      FReady := False;
      FBusy := False;
    end;
  finally
    FLock.Release;
  end;
end;

{作用：为静止桌面编码独立的高质量关键帧。使用位置：编码线程收到一次补帧任务。
 实现方法：使用临时编码器，成功时保存原设置以在下次普通编码重新建立参考帧。
 写入时间：2026-12-10 17:41。}
procedure EncodeRefinement(const AFrame: TDesktopFrame; const AParameters: TDesktopEncoderParameters;
  AByteLimit, AWidth, AHeight: Integer; ALive: Boolean; ACaptureTime: Int64;
  var AEncoder: TDesktopH264Encoder;
  var AResume: TDesktopEncoderParameters;
  var AResult: TDesktopMediaResult);
var
  ARefinementEncoder: TDesktopH264Encoder;
  AFallbackQuality: Cardinal;
begin
  AResult.RefinementQuality := DESKTOP_H264_REFINEMENT_QUALITY;
  AFallbackQuality := DESKTOP_H264_REFINEMENT_FALLBACK_QUALITY;
  if AParameters.Mode = dhmQvbr then
  begin
    if AParameters.Quality > AResult.RefinementQuality then
      AResult.RefinementQuality := AParameters.Quality;
    if AParameters.Quality > AFallbackQuality then
      AFallbackQuality := AParameters.Quality;
  end;
  try
    repeat
      ARefinementEncoder := TDesktopH264Encoder.Create(AParameters.Bitrate, dhmQvbr,
        AResult.RefinementQuality, AWidth, AHeight, ALive);
      try
        if not ARefinementEncoder.Encode(AFrame, AResult.Payload, ACaptureTime) then
        begin
          AResult.RefinementError := 'no_output';
          Exit;
        end;
      finally
        ARefinementEncoder.Free;
      end;
      if Length(AResult.Payload) <= AByteLimit then
        Break;
      if AResult.RefinementQuality = AFallbackQuality then
        Exit;
      AResult.RefinementQuality := AFallbackQuality;
    until False;
    if Assigned(AEncoder) then
    begin
      AResume.Mode := AEncoder.RateMode;
      AResume.Bitrate := AEncoder.Bitrate;
      if AResume.Mode = dhmQvbr then
        AResume.Bitrate := DESKTOP_H264_BITRATE;
      AResume.Quality := AEncoder.Quality;
      FreeAndNil(AEncoder);
    end;
  except
    on AError: Exception do
    begin
      AResult.RefinementError := AError.Message;
      AResult.Payload := nil;
    end;
  end;
end;

{作用：运行采集编码或接收解码。使用位置：每条连续媒体流的后台所有者。
 实现方法：在 MTA 懒加载编解码模块，交接完整载荷或完整画布。
 写入时间：2026-12-10 11:25。}
procedure TDesktopMediaWorker.Execute;
var
  ACapture: TDesktopDxgiCapture;
  ACanvas: TDesktopCanvas;
  AEncoder, AReplacement: TDesktopH264Encoder;
  AJpegEncoder: IDesktopStreamEncoder;
  AJpegSettings: TDesktopStreamSettings;
  ADecoder: IDesktopStreamDecoder;
  AFrame: TDesktopFrame;
  APayload: TBytes;
  AResult: TDesktopMediaResult;
  ACom: HRESULT;
  AStarted: Int64;
  ACaptureTime, ACaptureTick: Int64;
  ACaptureWaitMs: Cardinal;
  AChanged: Boolean;
  AUpdate: TDesktopUpdate;
  AParameters, ARejected, AResume: TDesktopEncoderParameters;
  ARefinementLimit, AWidth, AHeight: Integer;
  AMediaFrameId: UInt64;
begin
  ACapture := nil;
  ACanvas := nil;
  AEncoder := nil;
  ARejected := Default(TDesktopEncoderParameters);
  AResume := Default(TDesktopEncoderParameters);
  AMediaFrameId := 0;
  ACom := CoInitializeEx(nil, COINIT_MULTITHREADED);
  try
    while not Terminated do
    begin
      FWake.WaitFor(INFINITE);
      if Terminated then
        Break;
      FLock.Acquire;
      try
        APayload := FPayload;
        AFrame := FFrame;
        AParameters := FEncoderParameters;
        ARefinementLimit := FRefinementLimit;
        ACaptureTime := FCaptureTime;
        ACaptureWaitMs := FCaptureWaitMs;
        FPayload := nil;
        FFrame := Default(TDesktopFrame);
      finally
        FLock.Release;
      end;
      AResult := Default(TDesktopMediaResult);
      AStarted := TStopwatch.GetTimeStamp;
      try
        OleCheck(ACom);
        case FRole of
          dmCapture:
            begin
              if ACapture = nil then
              begin
                ACapture := TDesktopDxgiCapture.Create(FMonitor);
                ACanvas := TDesktopCanvas.Create;
              end;
              if ACapture.Capture(ACaptureWaitMs, AFrame) then
              begin
                ACaptureTick := TStopwatch.GetTimeStamp;
                AChanged := (ACaptureWaitMs = 0) or ACanvas.HasPixelChanges(AFrame);
                for AUpdate in AFrame.Updates do
                  Inc(AResult.ReadbackBytes, Length(AUpdate.Pixels));
                if not ACanvas.Apply(AFrame) then
                  raise EInvalidOpException.Create('采集画面基线无效');
                if AChanged then
                begin
                  AResult.CaptureTime := (ACaptureTick div TStopwatch.Frequency) * 10000000 +
                    (ACaptureTick mod TStopwatch.Frequency) * 10000000 div TStopwatch.Frequency;
                  if AFrame.BaseFrameId <> 0 then
                    AResult.DeltaFrame := AFrame;
                  AResult.Frame := ACanvas.Snapshot;
                end;
              end;
            end;
          dmEncode:
            begin
              Inc(AMediaFrameId);
              AFrame.FrameId := AMediaFrameId;
              AWidth := 0;
              AHeight := 0;
              if FNativeH264 then
              begin
                AWidth := AFrame.Width;
                AHeight := AFrame.Height;
              end;
              if ARefinementLimit > 0 then
                EncodeRefinement(AFrame, AParameters, ARefinementLimit, AWidth, AHeight,
                  FLive, ACaptureTime, AEncoder, AResume, AResult)
              else
              begin
                if Assigned(AEncoder) and ((AEncoder.Width <> AWidth) or (AEncoder.Height <> AHeight)) then
                begin
                  FreeAndNil(AEncoder);
                  ARejected := Default(TDesktopEncoderParameters);
                  AResult.EncoderRestarted := True;
                end;
                if AResume.Bitrate <> 0 then
                begin
                  AEncoder := TDesktopH264Encoder.Create(AResume.Bitrate, AResume.Mode, AResume.Quality, AWidth, AHeight);
                  AResume := Default(TDesktopEncoderParameters);
                  AResult.EncoderRestarted := True;
                end;
                if AEncoder = nil then
                  AEncoder := TDesktopH264Encoder.Create(AParameters.Bitrate, AParameters.Mode,
                    AParameters.Quality, AWidth, AHeight, FLive)
                else if (AParameters.Bitrate <> ARejected.Bitrate) or
                  (AParameters.Mode <> ARejected.Mode) or (AParameters.Quality <> ARejected.Quality) then
                begin
                  ARejected := Default(TDesktopEncoderParameters);
                  if (AEncoder.RateMode <> AParameters.Mode) or
                    ((AParameters.Mode = dhmQvbr) and (AEncoder.Quality <> AParameters.Quality)) or
                    ((AParameters.Mode <> dhmQvbr) and not AEncoder.TrySetBitrate(AParameters.Bitrate)) then
                    try
                      // 新编码器从关键帧开始，接收端沿用原视频流。
                      AReplacement := TDesktopH264Encoder.Create(AParameters.Bitrate,
                        AParameters.Mode, AParameters.Quality, AWidth, AHeight, FLive);
                      AEncoder.Free;
                      AEncoder := AReplacement;
                      AResult.EncoderRestarted := True;
                    except
                      on AError: EOleSysError do
                      begin
                        ARejected := AParameters;
                        AResult.SettingsError := AError.Message;
                      end;
                    end;
                end;
                AResult.AppliedSettings.Bitrate := AEncoder.Bitrate;
                AResult.AppliedSettings.Mode := AEncoder.RateMode;
                AResult.AppliedSettings.Quality := AEncoder.Quality;
                AEncoder.Encode(AFrame, AResult.Payload, ACaptureTime);
              end;
            end;
          dmEncodeJpeg:
            begin
              if not Assigned(AJpegEncoder) then
              begin
                AJpegSettings := DefaultDesktopStreamSettings;
                AJpegSettings.Codec := dcJpeg;
                AJpegEncoder := CreateDesktopStreamEncoder(AJpegSettings);
              end;
              AJpegEncoder.Encode(AFrame, AResult.Payload);
            end;
          dmDecode:
            begin
              if ACanvas = nil then
              begin
                ADecoder := CreateDesktopStreamDecoder;
                ACanvas := TDesktopCanvas.Create;
              end;
              if ADecoder.Decode(APayload, AFrame) then
              begin
                if not ACanvas.Apply(AFrame) then
                  raise EInvalidOpException.Create('解码画面基线无效');
                AResult.Frame := ACanvas.Snapshot;
              end;
            end;
        end;
        AFrame := Default(TDesktopFrame);
      except
        on E: Exception do
          AResult.ErrorText := E.Message;
      end;
      AResult.ElapsedUs := UInt64((TStopwatch.GetTimeStamp - AStarted) * 1000000 div TStopwatch.Frequency);
      FLock.Acquire;
      try
        FResult := AResult;
        FReady := True;
      finally
        FLock.Release;
      end;
      if Assigned(FOwnerWake) then
        FOwnerWake.SetEvent;
      if AResult.ErrorText <> '' then
        Break;
    end;
  finally
    AEncoder.Free;
    AJpegEncoder := nil;
    ADecoder := nil;
    ACapture.Free;
    ACanvas.Free;
    if Succeeded(ACom) then
      CoUninitialize;
  end;
end;

end.
