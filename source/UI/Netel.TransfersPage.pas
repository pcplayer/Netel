unit Netel.TransfersPage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, System.Generics.Collections,
  P2P.FileTransfers.Intf, P2P.CommWorker, P2P.FileTransferTaskFrame, P2P.Comm.Intf, P2P.FileTransferFrame;

type
  TNetelTransfersPage = class(TFrame, ICommReceiver)
    TransferFrame: TFileTransferFrame;
  private
    FWorker: TCommWorker;
    FPeerIds: TArray<string>;
    FContactVersion: UInt64;
    FRows: TObjectDictionary<string, TFileTransferTaskFrame>;
    procedure Receive(const AData: ICommData);
    procedure RenderTasks(const AView: TCommView);
    procedure ClearFinished;
    procedure AcceptFile(const ATask: TFileTaskSnapshot);
  public
    constructor CreateForTransfers(AOwner: TComponent; AWorker: TCommWorker);
    destructor Destroy; override;
    procedure Refresh;
    procedure SendToPeer(const APeerId: string);
  end;

implementation

uses
  System.SysUtils, System.UITypes, Vcl.Controls, Vcl.Dialogs, P2P.Connection.Intf, P2P.Application;

{$R *.dfm}

{作用：创建文件传输页。使用位置：主窗口文件入口。
 实现方法：绑定 Worker 和任务行，挂载后由宿主首次刷新。
 写入时间：2026-11-29 12:00。}
constructor TNetelTransfersPage.CreateForTransfers(AOwner: TComponent;
  AWorker: TCommWorker);
begin
  inherited Create(AOwner);
  FWorker := AWorker;
  TransferFrame.InputHandler := RenderTasks;
  TransferFrame.OutputPin := Self;
  FRows := TObjectDictionary<string, TFileTransferTaskFrame>.Create([doOwnsValues]);
end;

{作用：释放任务行和清除记录。使用位置：窗体销毁。
 实现方法：先释放行映射，再由 VCL 释放固定控件。写入时间：2026-11-29 12:00。}
destructor TNetelTransfersPage.Destroy;
begin
  if Assigned(TransferFrame) then
  begin
    TransferFrame.InputHandler := nil;
    TransferFrame.OutputPin := nil;
  end;
  FRows.Free;
  inherited Destroy;
end;

{作用：移除已结束任务行。使用位置：清除按钮。
 实现方法：由通讯线程持久清除当前已结束任务。写入时间：2026-11-29 12:00。}
procedure TNetelTransfersPage.ClearFinished;
begin
  FWorker.Submit(
    procedure(const ACore: TP2PApplication)
    begin
      ACore.Files.ClearFinishedTasks;
    end);
end;

{作用：显示文件任务更新。使用位置：主线程刷新。
 实现方法：按标识增量创建、更新或移除任务行。写入时间：2026-11-29 12:00。}
procedure TNetelTransfersPage.Refresh;
var
  AList: TFileListPinData;
  AData: ICommData;
  APin: ICommReceiver;
begin
  AList := TFileListPinData.Create;
  AData := AList;
  AList.View := FWorker.Snapshot;
  APin := TransferFrame;
  APin.Receive(AData);
end;

{作用：同步列表控件及文件任务行。使用位置：列表输入 PIN 的宿主处理器。
 实现方法：按任务 ID 建立行 PIN，并更新对应快照。写入时间：2026-11-29 12:00。}
procedure TNetelTransfersPage.RenderTasks(const AView: TCommView);
var
  APeer: TContact;
  ATask: TFileTaskSnapshot;
  ARow: TFileTransferTaskFrame;
  AUpdate: TFileTaskPinData;
  AInputPin: ICommReceiver;
  AVisible: TDictionary<string, Boolean>;
  AId, APeerId, APeerName: string;
  AIndex, ASelected, ATop: Integer;
  AFinished: Boolean;
begin
  if TransferFrame.FPeers.ItemIndex >= 0 then
    APeerId := FPeerIds[TransferFrame.FPeers.ItemIndex];
  if not TransferFrame.FPeers.IsOpen and (FContactVersion <> AView.Version) then
  begin
    FContactVersion := AView.Version;
    TransferFrame.FPeers.Items.BeginUpdate;
    try
      TransferFrame.FPeers.Items.Clear;
      FPeerIds := nil;
      ASelected := -1;
      for APeer in AView.Contacts do
        if APeer.Online then
        begin
          AIndex := TransferFrame.FPeers.Items.Add(APeer.Name);
          FPeerIds := FPeerIds + [APeer.Id];
          if APeer.Id = APeerId then
            ASelected := AIndex;
        end;
      TransferFrame.FPeers.ItemIndex := ASelected;
    finally
      TransferFrame.FPeers.Items.EndUpdate;
    end;
  end;

  AVisible := TDictionary<string, Boolean>.Create;
  try
    ATop := -TransferFrame.TaskList.VertScrollBar.Position;
    AFinished := False;
    for ATask in AView.Files do
    begin
      AVisible.AddOrSetValue(ATask.Id, True);
      if not FRows.TryGetValue(ATask.Id, ARow) then
      begin
        ARow := TFileTransferTaskFrame.Create(nil);
        FRows.Add(ATask.Id, ARow);
        ARow.OutputPin := Self;
        ARow.Parent := TransferFrame.TaskList;
        ARow.Anchors := [akLeft, akTop, akRight];
      end;
      APeerName := ATask.PeerId;
      for APeer in AView.Contacts do
        if APeer.Id = ATask.PeerId then
        begin
          APeerName := APeer.Name;
          Break;
        end;
      ARow.SetBounds(0, ATop, TransferFrame.TaskList.ClientWidth, ARow.Height);
      Inc(ATop, ARow.Height);
      AUpdate := TFileTaskPinData.Create;
      AUpdate.Task := ATask;
      AUpdate.PeerName := APeerName;
      AInputPin := ARow;
      AInputPin.Receive(AUpdate);
      AInputPin := nil;
      AFinished := AFinished or (ATask.Status in FILE_TASK_FINISHED);
    end;
    for AId in FRows.Keys.ToArray do
      if not AVisible.ContainsKey(AId) then
        FRows.Remove(AId);
    TransferFrame.EmptyLabel.Visible := FRows.Count = 0;
    TransferFrame.ClearButton.Enabled := AFinished;
  finally
    AVisible.Free;
  end;
end;

{作用：为指定对端发送文件。使用位置：传输工具栏、好友及私聊入口。
 实现方法：同步页内对端选择，再选择源文件并向 Worker 提交请求。写入时间：2026-11-29 12:00。}
procedure TNetelTransfersPage.SendToPeer(const APeerId: string);
var
  ADialog: TOpenDialog;
  APath: string;
  AIndex: Integer;
begin
  for AIndex := 0 to High(FPeerIds) do
    if FPeerIds[AIndex] = APeerId then
    begin
      TransferFrame.FPeers.ItemIndex := AIndex;
      Break;
    end;
  ADialog := TOpenDialog.Create(Self);
  try
    ADialog.Title := '选择要发送的文件';
    ADialog.Options := ADialog.Options + [ofFileMustExist, ofPathMustExist];
    if ADialog.Execute(Handle) then
    begin
      APath := ADialog.FileName;
      FWorker.Submit(procedure(const ACore: TP2PApplication) begin ACore.Files.SendFile(APeerId, APath) end);
    end;
  finally
    ADialog.Free;
  end;
  Refresh;
end;

{ Purpose: Choose a destination for a pending offer. Usage: Accept button.
  Method: Use a local save picker and submit the selected path to the service. }
procedure TNetelTransfersPage.AcceptFile(const ATask: TFileTaskSnapshot);
var
  ADialog: TSaveDialog;
  APath, AExtension: string;
  AAllowOverwrite: Boolean;
begin
  if ATask.Status <> ftsPending then
    Exit;
  ADialog := TSaveDialog.Create(Self);
  try
    ADialog.FileName := ExtractFileName(ATask.DisplayName);
    if (ADialog.FileName = '') or (ADialog.FileName = '.') or
      (ADialog.FileName = '..') or (Pos(':', ADialog.FileName) <> 0) or
      (Pos(#0, ADialog.FileName) <> 0) then
      ADialog.FileName := 'received-file';
    ADialog.Title := Format('选择保存位置 - %s', [ADialog.FileName]);
    ADialog.Filter := '所有文件 (*.*)|*.*';
    AExtension := ExtractFileExt(ADialog.FileName);
    ADialog.DefaultExt := Copy(AExtension, 2, MaxInt);
    ADialog.Options := ADialog.Options + [ofPathMustExist];
    repeat
      if not ADialog.Execute(Handle) then
        Exit;
      APath := ADialog.FileName;
      if ExtractFileExt(APath) = '' then
        APath := APath + AExtension;
      AAllowOverwrite := FileExists(APath);
    until not AAllowOverwrite or
      (MessageDlg(Format('目标位置已有同名文件「%s」。是否覆盖？',
        [ExtractFileName(APath)]), mtConfirmation, [mbYes, mbNo], 0) = mrYes);
    FWorker.Submit(
      procedure(const ACore: TP2PApplication)
      begin
        ACore.Files.Accept(ATask.Id, APath, AAllowOverwrite);
      end);
  finally
    ADialog.Free;
  end;
  Refresh;
end;

{作用：接收任务行的决定。使用位置：行输出 PIN。
 实现方法：按任务标识定位当前行，再提交接收或拒绝。写入时间：2026-11-29 12:00。}
procedure TNetelTransfersPage.Receive(const AData: ICommData);
var
  ADecision: TFileTaskPinData;
  ARow: TFileTransferTaskFrame;
  AId: string;
begin
  if AData is TFileListPinData then
  begin
    if (AData as TFileListPinData).Clear then
      ClearFinished
    else if TransferFrame.FPeers.ItemIndex >= 0 then
      SendToPeer(FPeerIds[TransferFrame.FPeers.ItemIndex])
    else
      MessageDlg('请选择在线联系人。', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not (AData is TFileTaskPinData) then
    Exit;
  ADecision := AData as TFileTaskPinData;
  AId := ADecision.Task.Id;
  if not FRows.TryGetValue(AId, ARow) then
    Exit;
  if ADecision.DeleteTask then
  begin
    FWorker.Submit(
      procedure(const ACore: TP2PApplication)
      begin
        ACore.Files.DeleteTask(AId);
      end);
    Exit;
  end;
  if ARow.Task.Status <> ftsPending then
    Exit;
  if ADecision.Accept then
    AcceptFile(ARow.Task)
  else
    FWorker.Submit(
      procedure(const ACore: TP2PApplication)
      begin
        ACore.Files.Decline(AId);
      end);
end;

initialization
  RegisterClass(TNetelTransfersPage);

end.
