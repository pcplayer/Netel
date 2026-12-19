unit P2P.FileTransferTaskFrame;

interface

uses
  Daisy.VCL.Button,
  System.Classes, Vcl.ActnList, Vcl.Forms, Vcl.Menus, Vcl.StdCtrls, Daisy.VCL.Progress,
  P2P.FileTransfers.Intf, P2P.Comm.Intf, P2P.CommData;

type
  TFileTaskPinData = class(TCommData)
  public
    Task: TFileTaskSnapshot;
    PeerName: string;
    Accept, DeleteTask: Boolean;
  end;

  TFileTransferTaskFrame = class(TFrame, ICommReceiver)
    ButtonActions: TActionList;
    AcceptAction, DeclineAction: TAction;
    DeleteTaskAction: TAction;
    TaskMenu: TPopupMenu;
    DeleteTaskItem: TMenuItem;
    Summary, Details, Timing: TLabel;
    Progress: TDaisyProgress;
    AcceptButton, DeclineButton: TDaisyButton;
    procedure Decide(ASender: TObject);
  private
    FTask: TFileTaskSnapshot;
    FOutputPin: ICommReceiver;
    procedure ApplyTask(const ATask: TFileTaskSnapshot; const APeerName: string);
    procedure Receive(const AData: ICommData);
  public
    property OutputPin: ICommReceiver read FOutputPin write FOutputPin;
    property Task: TFileTaskSnapshot read FTask;
  end;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Math;

{$R *.dfm}

{作用：显示本地传输时间。使用位置：任务行计时。
 实现方法：缺失值显示占位符，时间显示到秒。}
function TransferTimeText(AValue: TDateTime): string;
begin
  if AValue = 0 then
    Exit('—');
  Result := FormatDateTime('yyyy-mm-dd hh:nn:ss', AValue);
end;

{作用：显示单个文件任务。使用位置：传输窗体按任务标识分派快照。
 实现方法：从同一进度值更新百分比和条形控件，进度变化时擦除并重绘整个条形区域。写入时间：2026-11-29 12:00。}
procedure TFileTransferTaskFrame.ApplyTask(const ATask: TFileTaskSnapshot;
  const APeerName: string);
const
  StatusText: array[TFileTaskStatus] of string =
    ('等待接收决定', '等待对方批准', '传输中', '等待重新连接', '已完成', '已拒绝', '失败',
     '等待对端恢复传输');
var
  ADirection, AText, AElapsed: string;
  ASeconds: Int64;
  AProgress, AMaximum: Integer;
begin
  FTask := ATask;
  if ATask.Outgoing then
    ADirection := '发送'
  else
    ADirection := '接收';
  AText := ADirection + '  ' + ATask.DisplayName + '  ·  ' + APeerName +
    '  ·  ' + StatusText[ATask.Status];
  Summary.Caption := AText;
  Summary.Hint := AText;
  AMaximum := Round(Progress.Max);
  AProgress := 0;
  if ((ATask.TotalBytes > 0) and (ATask.SavedBytes >= ATask.TotalBytes)) or
    ((ATask.TotalBytes = 0) and (ATask.Status = ftsComplete)) then
    AProgress := AMaximum
  else if (ATask.TotalBytes > 0) and (ATask.SavedBytes > 0) then
    AProgress := Min(AMaximum - 1,
      Trunc(ATask.SavedBytes / ATask.TotalBytes * AMaximum));
  if Progress.Value <> AProgress then
  begin
    Progress.Value := AProgress;
    if Progress.HandleAllocated then
      RedrawWindow(Progress.Handle, nil, 0, RDW_INVALIDATE or RDW_ERASE);
  end;
  AText := Format('%d / %d B (%s%%)  ·  %s KiB/s',
    [ATask.SavedBytes, ATask.TotalBytes, FormatFloat('0.#', AProgress / 10),
     FormatFloat('0.0', ATask.BytesPerSecond / 1024)]);
  if ATask.HasAverageRate then
    AText := AText + '  ·  平均 ' + FormatFloat('0.0', ATask.AverageBytesPerSecond / 1024) + ' KiB/s';
  if ATask.ErrorText <> '' then
    AText := AText + '  ·  ' + ATask.ErrorText;
  Details.Caption := AText;
  Details.Hint := AText;
  AElapsed := '—';
  if ATask.StartedAt <> 0 then
  begin
    ASeconds := Int64(ATask.ElapsedMilliseconds div 1000);
    AElapsed := Format('%d:%.2d:%.2d', [ASeconds div 3600,
      (ASeconds div 60) mod 60, ASeconds mod 60]);
  end;
  Timing.Caption := Format('开始时间 %s  ·  结束时间 %s  ·  时长 %s',
    [TransferTimeText(ATask.StartedAt), TransferTimeText(ATask.FinishedAt), AElapsed]);
  Timing.Hint := Timing.Caption;
  AcceptAction.Visible := ATask.Status = ftsPending;
  DeclineAction.Visible := AcceptAction.Visible;
end;

{作用：接收任务快照。使用位置：宿主的任务输入 PIN。
 实现方法：校验载荷类型后刷新当前行。写入时间：2026-11-29 12:00。}
procedure TFileTransferTaskFrame.Receive(const AData: ICommData);
var
  AUpdate: TFileTaskPinData;
begin
  if not (AData is TFileTaskPinData) then
    Exit;
  AUpdate := AData as TFileTaskPinData;
  ApplyTask(AUpdate.Task, AUpdate.PeerName);
end;

{作用：输出接收决定。使用位置：任务行按钮。
 实现方法：将当前任务快照和决定交给宿主 PIN。写入时间：2026-11-29 12:00。}
procedure TFileTransferTaskFrame.Decide(ASender: TObject);
var
  ADecision: TFileTaskPinData;
  AData: ICommData;
begin
  if not Assigned(FOutputPin) then
    Exit;
  if (ASender <> DeleteTaskAction) and (FTask.Status <> ftsPending) then
    Exit;
  ADecision := TFileTaskPinData.Create;
  AData := ADecision;
  ADecision.Task := FTask;
  ADecision.Accept := ASender = AcceptAction;
  ADecision.DeleteTask := ASender = DeleteTaskAction;
  FOutputPin.Receive(AData);
end;
end.
