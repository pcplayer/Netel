unit P2P.FriendRequestsFrame;

interface

uses
  Daisy.Tables, Daisy.VCL.Button, Daisy.VCL.Table,
  System.Classes, Vcl.ActnList, Vcl.Forms, Vcl.ExtCtrls,
  P2P.Chat.Intf, P2P.Comm.Intf, P2P.CommData;

type
  TFriendPinData = class(TCommData)
  public
    Requests: TArray<TFriendRequest>;
    Names: TArray<string>;
    Version: UInt64;
    DecisionId: string;
    Accepted: Boolean;
  end;

  TFriendRequestsFrame = class(TFrame, ICommReceiver)
    ButtonActions: TActionList;
    AcceptAction, RejectAction: TAction;
    Actions: TPanel;
    RequestsList: TDaisyTable;
    AcceptButton, RejectButton: TDaisyButton;
    procedure SelectRequest(ASender: TObject; ARow: Integer);
    procedure Decide(ASender: TObject);
  private
    FRequests: TArray<TFriendRequest>;
    FVersion: UInt64;
    FInitialized: Boolean;
    procedure Receive(const AData: ICommData);
    function SelectedRequest: Integer;
    procedure UpdateDecisionActions;
  protected
    procedure Loaded; override;
  public
    OutputPin: ICommReceiver;
  end;

implementation

{$R *.dfm}

{作用：初始化空申请表。使用位置：Frame 载入完成。
 实现方法：清除 DaisyTable 的示例行。写入时间：2026-12-05 17:10。}
procedure TFriendRequestsFrame.Loaded;
begin
  inherited;
  RequestsList.Rows.Clear;
end;

{作用：读取当前申请。使用位置：更新和提交决定。
 实现方法：查找激活行在申请快照中的索引。写入时间：2026-12-05 17:10。}
function TFriendRequestsFrame.SelectedRequest: Integer;
var
  AIndex: Integer;
begin
  for AIndex := 0 to High(FRequests) do
    if RequestsList.Rows[AIndex].Active then
      Exit(AIndex);
  Result := -1;
end;

{作用：应用申请列表更新。使用位置：输入 PIN。
 实现方法：按 ID 保留选择并刷新状态。写入时间：2026-11-30 12:00。}
procedure TFriendRequestsFrame.Receive(const AData: ICommData);
const
  StatusText: array[0..2] of string = ('待处理', '已通过', '已拒绝');
var
  AUpdate: TFriendPinData;
  ASelected: string;
  AIndex: Integer;
  ARow: TDaisyTableRow;
begin
  if not (AData is TFriendPinData) then
    Exit;
  AUpdate := AData as TFriendPinData;
  if FInitialized and (FVersion = AUpdate.Version) then
    Exit;
  FInitialized := True;
  FVersion := AUpdate.Version;
  AIndex := SelectedRequest;
  if AIndex >= 0 then
    ASelected := FRequests[AIndex].Id;
  RequestsList.Rows.BeginUpdate;
  try
    RequestsList.Rows.Clear;
    FRequests := AUpdate.Requests;
    for AIndex := 0 to High(FRequests) do
    begin
      ARow := RequestsList.Rows.Add;
      if FRequests[AIndex].Outgoing then
        ARow.Cells.Add('发出')
      else
        ARow.Cells.Add('收到');
      ARow.Cells.Add(AUpdate.Names[AIndex]);
      ARow.Cells.Add(StatusText[FRequests[AIndex].Decision]);
      ARow.Cells.Add(FRequests[AIndex].MessageText);
      ARow.Active := FRequests[AIndex].Id = ASelected;
    end;
  finally
    RequestsList.Rows.EndUpdate;
  end;
  UpdateDecisionActions;
end;

{作用：选中申请行。使用位置：申请表 OnRowClick。
 实现方法：使用 DaisyTable 的行激活状态设置单选。写入时间：2026-12-05 17:10。}
procedure TFriendRequestsFrame.SelectRequest(ASender: TObject; ARow: Integer);
var
  AIndex: Integer;
begin
  for AIndex := 0 to RequestsList.Rows.Count - 1 do
    RequestsList.Rows[AIndex].Active := AIndex = ARow;
  UpdateDecisionActions;
end;

{作用：刷新批准按钮可用状态。使用位置：选择申请及快照更新。
 实现方法：只允许处理入站的待定申请。写入时间：2026-11-30 12:00。}
procedure TFriendRequestsFrame.UpdateDecisionActions;
var
  AIndex: Integer;
begin
  AIndex := SelectedRequest;
  AcceptAction.Enabled := (AIndex >= 0) and not FRequests[AIndex].Outgoing and
    (FRequests[AIndex].Decision = 0);
  RejectAction.Enabled := AcceptAction.Enabled;
end;

{作用：提交当前决定。使用位置：通过及拒绝按钮。
 实现方法：通过输出 PIN 发送申请 ID 和决定。写入时间：2026-11-30 12:00。}
procedure TFriendRequestsFrame.Decide(ASender: TObject);
var
  ADecision: TFriendPinData;
  AData: ICommData;
  AIndex: Integer;
begin
  AIndex := SelectedRequest;
  if not Assigned(OutputPin) or not AcceptAction.Enabled or (AIndex < 0) then
    Exit;
  ADecision := TFriendPinData.Create;
  AData := ADecision;
  ADecision.DecisionId := FRequests[AIndex].Id;
  ADecision.Accepted := ASender = AcceptAction;
  OutputPin.Receive(AData);
end;

end.