unit Netel.Voice.Dialog;

interface

uses
  System.SysUtils, System.Classes, Vcl.Forms, Vcl.StdCtrls, Vcl.ActnList, Daisy.VCL.Button, Daisy.Theme, Netel.Voice.Intf;

type
  TNetelVoiceDialog = class(TForm)
    PeerLabel, StateLabel, AudioLabel, EchoLabel, NoiseLabel, GainLabel: TLabel;
    EchoButton, NoiseButton, GainButton: TDaisyButton;
    EchoAction, NoiseAction, GainAction: TAction;
    AcceptButton, EndButton: TDaisyButton;
    Actions: TActionList;
    AcceptAction, EndAction: TAction;
    procedure EchoExecute(ASender: TObject);
    procedure NoiseExecute(ASender: TObject);
    procedure GainExecute(ASender: TObject);
    procedure AcceptExecute(ASender: TObject);
    procedure EndExecute(ASender: TObject);
    procedure Closing(ASender: TObject; var ACanClose: Boolean);
  private
    FView: TVoiceNotice;
    FCommand: TVoiceCommand;
    procedure Submit(AAction: TVoiceAction);
    procedure EndCall;
    procedure ShowAudio;
    procedure UpdateEffect(AButton: TDaisyButton; AAction: TAction; AEffect: TVoiceAction);
  public
    procedure Display(const AName: string; const ANotice: TVoiceNotice);
    property OnCommand: TVoiceCommand write FCommand;
  end;

implementation

{$R *.dfm}

{作用：展示实际处理状态。使用位置：通话窗口。
 实现方法：仅在处理器可用时允许切换。写入时间：2026-12-11 23:27。}
procedure TNetelVoiceDialog.UpdateEffect(AButton: TDaisyButton; AAction: TAction; AEffect: TVoiceAction);
begin
  if FView.Audio.Available and (AEffect in FView.Audio.Effects) then
    AButton.Variant := dvSuccess
  else
    AButton.Variant := dvDefault;
  AAction.Visible := AudioLabel.Visible;
  AAction.Enabled := AudioLabel.Visible and FView.Audio.Ready and FView.Audio.Available;
  if not FView.Audio.Ready then
    AAction.Caption := '等待中'
  else if not FView.Audio.Available then
    AAction.Caption := '不可用'
  else if AEffect in FView.Audio.Effects then
    AAction.Caption := '已开启'
  else
    AAction.Caption := '已关闭';
end;

{作用：展示音频信息。使用位置：接通后的主线程快照。
 实现方法：按当前 DPI 展开窗口，保留来电布局。写入时间：2026-12-11 23:27。}
procedure TNetelVoiceDialog.ShowAudio;
var
  ATop: Integer;
begin
  AudioLabel.Visible := (FView.State = vsConnected) and not FView.GroupCall;
  EchoLabel.Visible := AudioLabel.Visible;
  NoiseLabel.Visible := AudioLabel.Visible;
  GainLabel.Visible := AudioLabel.Visible;
  if AudioLabel.Visible then
  begin
    ATop := ScaleValue(286);
    StateLabel.Height := ScaleValue(26);
    AudioLabel.Caption := Format('Opus  ·  目标 %d kbps', [VOICE_BITRATE div 1000]);
    if FView.Audio.Ready then
    begin
      AudioLabel.Caption := AudioLabel.Caption + Format('  ·  本机估计延迟 %d ms',
        [FView.Audio.DelayMs]);
      if FView.Audio.Available then
        AudioLabel.Caption := AudioLabel.Caption + sLineBreak + 'APM 已加载'
      else
        AudioLabel.Caption := AudioLabel.Caption + sLineBreak + 'APM 已旁路，语音仍可用';
    end
    else
      AudioLabel.Caption := AudioLabel.Caption + sLineBreak + '正在初始化音频…';
  end
  else
  begin
    ATop := ScaleValue(140);
    StateLabel.Height := ScaleValue(68);
  end;
  ClientHeight := ATop + ScaleValue(64);
  EndButton.Top := ATop;
  AcceptButton.Top := ATop;
  UpdateEffect(EchoButton, EchoAction, vaEcho);
  UpdateEffect(NoiseButton, NoiseAction, vaNoise);
  UpdateEffect(GainButton, GainAction, vaGain);
end;

{作用：切换回声消除  AEC3。使用位置：通话窗口。
 实现方法：提交本轮命令。写入时间：2026-12-11 23:27。}
procedure TNetelVoiceDialog.EchoExecute(ASender: TObject);
begin
  Submit(vaEcho);
end;

{作用：切换噪声抑制  NS。使用位置：通话窗口。
 实现方法：提交本轮命令。写入时间：2026-12-11 23:27。}
procedure TNetelVoiceDialog.NoiseExecute(ASender: TObject);
begin
  Submit(vaNoise);
end;

{作用：切换自动增益  AGC。使用位置：通话窗口。
 实现方法：提交本轮命令。写入时间：2026-12-11 23:27。}
procedure TNetelVoiceDialog.GainExecute(ASender: TObject);
begin
  Submit(vaGain);
end;

{作用：展示来电和通话状态。使用位置：主线程通知。
 实现方法：用同一个非模态窗口展示本轮通话，结束时保留错误说明。写入时间：2026-12-11 21:38。}
procedure TNetelVoiceDialog.Display(const AName: string; const ANotice: TVoiceNotice);
begin
  if not ANotice.GroupCall and (FView.State = vsConnected) and (ANotice.State = vsConnected) and
    (FView.CallId = ANotice.CallId) then
  begin
    FView := ANotice;
    ShowAudio;
    Exit;
  end;
  FView := ANotice;
  ShowAudio;
  if (FView.State = vsIdle) and (FView.Text = '') then
  begin
    Hide;
    Exit;
  end;
  if ANotice.GroupCall then
    PeerLabel.Caption := ANotice.GroupTitle
  else
    PeerLabel.Caption := AName;
  PeerLabel.Hint := AName + sLineBreak + ANotice.Peer;
  StateLabel.Caption := ANotice.Text;
  StateLabel.Hint := ANotice.Text;
  AcceptAction.Visible := FView.State = vsIncoming;
  AcceptAction.Enabled := AcceptAction.Visible;
  EndAction.Enabled := True;
  case FView.State of
    vsIncoming:
      begin
        EndAction.Caption := '拒接';
        EndAction.Hint := '拒绝这次语音邀请';
      end;
    vsCalling:
      begin
        EndAction.Caption := '取消呼叫';
        EndAction.Hint := '取消正在发出的语音邀请';
      end;
    vsIdle:
      begin
        EndAction.Caption := '关闭';
        EndAction.Hint := '关闭通话提示';
      end;
  else
    EndAction.Caption := '挂断';
    EndAction.Hint := '结束当前语音通话';
  end;
  if FView.GroupCall and (FView.State <> vsIdle) then
  begin
    EndAction.Caption := '退出';
    EndAction.Hint := '退出群语音。群主退出时结束房间';
    AcceptAction.Visible := FView.State = vsConnected;
    AcceptAction.Enabled := AcceptAction.Visible and ((FView.Speaker = '') or FView.Speaking);
    AcceptAction.Hint := '申请话权或结束本次发言';
    if FView.Speaking then
      AcceptAction.Caption := '结束发言'
    else
      AcceptAction.Caption := '开始发言';
  end
  else
  begin
    AcceptAction.Caption := '接听';
    AcceptAction.Hint := '接听语音通话';
  end;
  if not Visible then
    Show;
end;

{作用：提交当前通话操作。使用位置：按钮或关窗。
 实现方法：带上窗口快照中的通话标识，防止误接新来电。写入时间：2026-12-11 21:38。}
procedure TNetelVoiceDialog.Submit(AAction: TVoiceAction);
begin
  if Assigned(FCommand) and EndAction.Enabled then
  begin
    FCommand(AAction, FView.Peer, FView.CallId);
    if AAction in [vaEcho, vaNoise, vaGain] then
      Exit;
    AcceptAction.Enabled := False;
    EndAction.Enabled := False;
  end;
end;

{作用：接听。使用位置：来电动作。
 实现方法：提交接听命令。写入时间：2026-12-11 21:38。}
procedure TNetelVoiceDialog.AcceptExecute(ASender: TObject);
begin
  if FView.GroupCall then
  begin
    if Assigned(FCommand) and AcceptAction.Enabled then
      FCommand(vaFloor, FView.Floor, FView.CallId);
  end
  else
    Submit(vaAccept);
end;

{作用：结束会话或关闭提示。使用位置：关闭按钮和系统关闭入口。
 实现方法：区分拒接、挂断与结束后的提示。写入时间：2026-12-11 21:38。}
procedure TNetelVoiceDialog.EndCall;
begin
  if FView.GroupCall and (FView.State <> vsIdle) then
  begin
    Submit(vaLeaveGroup);
    Exit;
  end;
  case FView.State of
    vsIdle: Hide;
    vsIncoming: Submit(vaReject);
  else
    Submit(vaHangUp);
  end;
end;

{作用：响应结束动作。使用位置：通话窗口。
 实现方法：复用关闭逻辑。写入时间：2026-12-11 21:38。}
procedure TNetelVoiceDialog.EndExecute(ASender: TObject);
begin
  EndCall;
end;

{作用：处理系统关闭。使用位置：用户点击窗口关闭按钮。
 实现方法：有活动会话时等通讯线程确认后隐藏。写入时间：2026-12-11 21:38。}
procedure TNetelVoiceDialog.Closing(ASender: TObject; var ACanClose: Boolean);
begin
  ACanClose := FView.State = vsIdle;
  if not ACanClose then
    EndCall;
end;

end.
