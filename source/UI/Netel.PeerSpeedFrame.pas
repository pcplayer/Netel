unit Netel.PeerSpeedFrame;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ActnList, Vcl.ExtCtrls, Daisy.VCL.RadialProgress,
  Daisy.VCL.Labels,
  Netel.PeerSpeed.Intf;

type
  TNetelSpeedGauge = class(TDaisyRadialProgress)
  protected
    procedure KeyDown(var AKey: Word; AShift: TShiftState); override;
  published
    property Action;
  end;

  TNetelPeerSpeedFrame = class(TFrame)
    SpeedGauge: TNetelSpeedGauge;
    StatusLabel: TDaisyLabel;
    SpeedActions: TActionList;
    SpeedAction: TAction;
    SpeedAnimationTimer: TTimer;
    procedure SpeedActionExecute(ASender: TObject);
    procedure SpeedAnimationTimerTimer(ASender: TObject);
  private
    FPeer: string;
    FRequest: TGUID;
    FAnimationStarted: UInt64;
    FNext: TPeerSpeedDirection;
    FOnline: Boolean;
    FStatus: string;
    FOnStart: TPeerSpeedStart;
    procedure RefreshDisplay;
    procedure StartTest;
  public
    procedure ShowPeer(const APeer: string; AOnline: Boolean);
    procedure Complete(const APeer: string; const AId: TGUID;
      AOutcome: TPeerSpeedOutcome; ARate: Double);
    property OnStart: TPeerSpeedStart read FOnStart write FOnStart;
  end;

implementation

uses
  System.SysUtils, Winapi.Windows, Vcl.Controls;

{$R *.dfm}

const
  SPEED_SWEEP_PERIOD_MS = 1400;

{作用：支持键盘点击测速圆环。使用位置：圆环获得焦点时。
 实现方法：空格和回车沿用控件 Click 及其绑定的 Action。写入时间：2026-12-19 17:14。}
procedure TNetelSpeedGauge.KeyDown(var AKey: Word; AShift: TShiftState);
begin
  inherited;
  if (AKey in [VK_SPACE, VK_RETURN]) and Enabled then
  begin
    AKey := 0;
    Click;
  end;
end;

{作用：更新圆环的可用状态与提示。使用位置：资料、请求、结果变化时。
 实现方法：状态区显示本次方向，Action 文案指出下次点击的方向。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedFrame.RefreshDisplay;
var
  ADirection: string;
  AText: string;
  ABusy: Boolean;
begin
  if FNext = psdUpload then
    ADirection := '上行'
  else
    ADirection := '下行';
  ABusy := not IsEqualGUID(FRequest, TGUID.Empty);
  SpeedAction.Caption := '点击测' + ADirection;
  SpeedAction.Hint := '通过当前 Stable 链路测' + ADirection + '速率';
  SpeedAction.Enabled := FOnline and (FPeer <> '') and not ABusy and Assigned(FOnStart);
  AText := FStatus;
  if ABusy then
    AText := '正在测' + ADirection + '…'
  else if not FOnline then
  begin
    if AText <> '' then
      AText := AText + sLineBreak;
    AText := AText + '好友离线';
  end
  else
  begin
    if AText <> '' then
      AText := AText + sLineBreak;
    AText := AText + SpeedAction.Caption;
  end;
  StatusLabel.Caption := AText;
end;

{作用：绑定资料区当前好友。使用位置：资料页刷新快照。
 实现方法：切换目标时重置方向、读数和请求编号。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedFrame.ShowPeer(const APeer: string; AOnline: Boolean);
begin
  if FPeer <> APeer then
  begin
    SpeedAnimationTimer.Enabled := False;
    FPeer := APeer;
    FRequest := TGUID.Empty;
    FNext := psdUpload;
    FStatus := '';
    SpeedGauge.Value := 0;
    SpeedGauge.DisplayText := '测速';
  end;
  FOnline := AOnline;
  Visible := APeer <> '';
  RefreshDisplay;
end;

{作用：发起当前方向的一轮测速。使用位置：圆环 Action。
 实现方法：生成请求编号，提交成功才进入等待，异常通过资料区提示。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedFrame.StartTest;
var
  AId: TGUID;
begin
  if not SpeedAction.Enabled then
    Exit;
  try
    if (CreateGUID(AId) <> 0) or not FOnStart(FPeer, AId, FNext) then
    begin
      FStatus := '暂时无法提交测速';
      RefreshDisplay;
      Exit;
    end;
    FRequest := AId;
    FStatus := '';
    SpeedGauge.Value := 0;
    SpeedGauge.DisplayText := '测速中';
    FAnimationStarted := GetTickCount64;
    RefreshDisplay;
    SpeedAnimationTimer.Enabled := True;
  except
    on AError: Exception do
    begin
      SpeedAnimationTimer.Enabled := False;
      FRequest := TGUID.Empty;
      FStatus := '测速启动失败';
      RefreshDisplay;
    end;
  end;
end;

{作用：播放测速等待动画。使用位置：测速 Frame 的 VCL 定时器。
 实现方法：用单调时间循环计算圆弧长度。写入时间：2026-12-19 17:52。}
procedure TNetelPeerSpeedFrame.SpeedAnimationTimerTimer(ASender: TObject);
var
  AElapsed: UInt64;
  AProgress: Double;
begin
  if not SpeedAnimationTimer.Enabled or not Showing then
    Exit;
  try
    AElapsed := (GetTickCount64 - FAnimationStarted) mod SPEED_SWEEP_PERIOD_MS;
    AProgress := 1 - Abs(2 * AElapsed / SPEED_SWEEP_PERIOD_MS - 1);
    SpeedGauge.Value := SpeedGauge.Max * AProgress;
  except
    on AError: Exception do
      SpeedAnimationTimer.Enabled := False;
  end;
end;

{作用：执行测速动作。使用位置：鼠标或键盘激活圆环。
 实现方法：进入统一的测速发起方法。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedFrame.SpeedActionExecute(ASender: TObject);
begin
  StartTest;
end;

{作用：显示有效速率。使用位置：实时读数和最终平均值。
 实现方法：低速时用十进制千字节避免舍入为零。写入时间：2026-12-29 17:44。}
function SpeedText(ARate: Double): string;
begin
  if (ARate > 0) and (ARate < 0.01) then
    Result := Format('%.2f kBps', [ARate * 1000])
  else
    Result := Format('%.2f MBps', [ARate]);
end;

{作用：显示本轮进度及完成状态。使用位置：VCL 主线程收到 Worker 结果。
 实现方法：匹配好友与编号，成功时保留实际速率并切换下一方向。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedFrame.Complete(const APeer: string; const AId: TGUID;
  AOutcome: TPeerSpeedOutcome; ARate: Double);
begin
  if (APeer <> FPeer) or IsEqualGUID(FRequest, TGUID.Empty) or not IsEqualGUID(AId, FRequest) then
    Exit;
  if AOutcome = psoProgress then
  begin
    SpeedGauge.DisplayText := SpeedText(ARate);
    Exit;
  end;
  SpeedAnimationTimer.Enabled := False;
  FRequest := TGUID.Empty;
  SpeedGauge.DisplayText := '测速';
  if AOutcome <> psoSuccess then
    SpeedGauge.Value := 0;
  case AOutcome of
    psoSuccess:
      begin
        SpeedGauge.DisplayText := SpeedText(ARate);
        SpeedGauge.Value := ARate;
        if FNext = psdUpload then
        begin
          FStatus := '上行速率';
          FNext := psdDownload;
        end
        else
        begin
          FStatus := '下行速率';
          FNext := psdUpload;
        end;
      end;
    psoUnavailable: FStatus := '当前没有可用的 Stable 链路';
    psoBusy: FStatus := '测速繁忙，请稍后重试';
    psoNoReply: FStatus := '好友未响应，请确认对方版本支持测速';
    psoTimeout: FStatus := '测速超时';
    psoDisconnected: FStatus := '测速连接已中断';
    psoFailed: FStatus := '测速失败，请重试';
  end;
  RefreshDisplay;
end;

initialization
  System.Classes.RegisterClasses([TNetelSpeedGauge, TDaisyLabel, TNetelPeerSpeedFrame]);

end.
