unit Netel.PeerDatabasePage;

interface

uses
  Daisy.VCL.Button,
  Daisy.VCL.TextInput,
  System.Classes, Vcl.ActnList, Data.DB, Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls,
  Vcl.DBGrids, FireDAC.Comp.Client, P2P.CommWorker, P2P.FirebirdStore,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Comp.DataSet, Vcl.Grids, P2P.Comm.Intf, System.Actions,
  Daisy.VCL.Control;

type
  TNetelPeerDatabasePage = class(TFrame)
    ButtonActions: TActionList;
    QueryAction, RefreshAction: TAction;
    IdentifyNodeAction, SaveNodeAction, LoadNodeAction, UnmarkNodeAction: TAction;
    QueryPanel: TPanel;
    PeerIdLabel: TLabel;
    IPLabel: TLabel;
    PortLabel: TLabel;
    PeerIdEdit: TDaisyTextInput;
    IPEdit: TDaisyTextInput;
    PortEdit: TDaisyTextInput;
    QueryButton: TDaisyButton;
    RefreshButton: TDaisyButton;
    NodeIdLabel, NodeIPLabel, NodePortLabel: TLabel;
    NodeIdEdit, NodeIPEdit, NodePortEdit: TDaisyTextInput;
    IdentifyNodeButton, SaveNodeButton, LoadNodeButton, UnmarkNodeButton: TDaisyButton;
    StatusLabel: TLabel;
    PeerGrid: TDBGrid;
    PeerData: TFDMemTable;
    PeerSource: TDataSource;
    procedure QueryButtonClick(ASender: TObject);
    procedure RefreshButtonClick(ASender: TObject);
    procedure IdentifyNodeActionExecute(ASender: TObject);
    procedure SaveNodeActionExecute(ASender: TObject);
    procedure LoadNodeActionExecute(ASender: TObject);
    procedure UnmarkNodeActionExecute(ASender: TObject);
    procedure PeerSourceDataChange(ASender: TObject; AField: TField);
  private
    FWorker: TCommWorker;
    FDefaultsLoaded: Boolean;
    FBusy: Boolean;
    FUpdatingActions: Boolean;
    FSuccessStatus: string;
    procedure LoadServerDefaults;
    procedure BeginWork(const AStatus: string; const ASuccessStatus: string = '');
    procedure FinishWork(const ARows: TArray<TStoredPeer>; const AError: string);
    procedure FinishIdentification(const APeerId, AError: string);
    procedure UpdateActions;
    function ReadNodeEndpoint(out AEndpoint: TPeerEndpoint): Boolean;
    procedure ShowRows(const ARows: TArray<TStoredPeer>);
  public
    procedure ShowFor(AWorker: TCommWorker);
  end;

implementation

uses
  System.SysUtils;

{$R *.dfm}

{作用：显示本地 Peer 表窗口。使用位置：主菜单。
 实现方法：复用窗口并请求当前数据库快照。写入时间：2026-11-25 17:00。}
procedure TNetelPeerDatabasePage.ShowFor(AWorker: TCommWorker);
begin
  FWorker := AWorker;
  LoadServerDefaults;
  Show;
  if RefreshAction.Enabled then
    RefreshButtonClick(RefreshButton);
end;

{作用：回显发现服务器设置。使用位置：窗体打开及首次读表完成。
 实现方法：从 Worker 快照初始化一次，保留用户的临时编辑。写入时间：2026-11-28 19:57。}
procedure TNetelPeerDatabasePage.LoadServerDefaults;
var
  AEndpoint: TPeerEndpoint;
begin
  if not FDefaultsLoaded then
  begin
    AEndpoint := FWorker.Snapshot.DiscoveryServer;
    if AEndpoint.Port <> 0 then
    begin
      IPEdit.Text := AEndpoint.IP;
      PortEdit.Text := IntToStr(AEndpoint.Port);
      FDefaultsLoaded := True;
    end;
  end;
end;

{作用：锁定本窗口任务按钮。使用位置：读表或查询提交前。
 实现方法：显示正在执行的操作，阻止重复提交。写入时间：2026-11-25 17:00。}
procedure TNetelPeerDatabasePage.BeginWork(const AStatus, ASuccessStatus: string);
begin
  FBusy := True;
  FSuccessStatus := ASuccessStatus;
  UpdateActions;
  StatusLabel.Caption := AStatus;
end;

{作用：控制 Peer 数据库页的可用操作。使用位置：任务及选中记录变化时。
 实现方法：锁定任务期间的编辑，并按当前行的标记开放取消。
 写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.UpdateActions;
var
  AHasRow, AIsSuperNode: Boolean;
begin
  // 恢复控件更新时，PeerSource 可能同步触发 OnDataChange。
  if FUpdatingActions then
    Exit;
  FUpdatingActions := True;
  try
    PeerData.DisableControls;
    try
      AHasRow := PeerData.Active and not PeerData.IsEmpty;
      AIsSuperNode := AHasRow and PeerData.FieldByName('IS_SUPER_NODE').AsBoolean;
    finally
      PeerData.EnableControls;
    end;
    QueryAction.Enabled := not FBusy;
    RefreshAction.Enabled := not FBusy;
    IdentifyNodeAction.Enabled := not FBusy;
    SaveNodeAction.Enabled := not FBusy;
    LoadNodeAction.Enabled := not FBusy and AHasRow;
    UnmarkNodeAction.Enabled := not FBusy and AIsSuperNode;
    NodeIdEdit.Enabled := not FBusy;
    NodeIPEdit.Enabled := not FBusy;
    NodePortEdit.Enabled := not FBusy;
  finally
    FUpdatingActions := False;
  end;
end;

{作用：更新所选记录的可用动作。使用位置：本地网格数据或光标变化。
 实现方法：由同一个入口刷新动作。写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.PeerSourceDataChange(ASender: TObject; AField: TField);
begin
  if not (csLoading in ComponentState) then
    UpdateActions;
end;

{作用：取得编辑区的节点地址。使用位置：识别和保存动作。
 实现方法：先检查端口范围，IPv4 由通讯所有者验证。写入时间：2026-12-13 06:01。}
function TNetelPeerDatabasePage.ReadNodeEndpoint(out AEndpoint: TPeerEndpoint): Boolean;
var
  APort: Integer;
begin
  Result := TryStrToInt(Trim(NodePortEdit.Text), APort) and (APort >= 1) and
    (APort <= High(Word));
  if Result then
  begin
    AEndpoint.IP := Trim(NodeIPEdit.Text);
    AEndpoint.Port := APort;
  end
  else
    StatusLabel.Caption := '超级节点 UDP 端口必须是 1 到 65535 的整数';
end;

{作用：通过地址识别超级节点 GUID。使用位置：识别 GUID 动作。
 实现方法：委托通讯 Worker，并等待普通握手结果。写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.IdentifyNodeActionExecute(ASender: TObject);
var
  AEndpoint: TPeerEndpoint;
begin
  if not ReadNodeEndpoint(AEndpoint) then
    Exit;
  BeginWork('正在识别超级节点 GUID…');
  try
    FWorker.IdentifySuperNode(AEndpoint, FinishIdentification);
  except
    on AError: Exception do
      FinishIdentification('', AError.Message);
  end;
end;

{作用：填写已识别的 GUID。使用位置：VCL 收到握手结果后。
 实现方法：回填编辑值并恢复操作。写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.FinishIdentification(const APeerId, AError: string);
begin
  FBusy := False;
  UpdateActions;
  if AError <> '' then
    StatusLabel.Caption := AError
  else
  begin
    NodeIdEdit.Text := APeerId;
    StatusLabel.Caption := '已识别 GUID，请核对后保存';
  end;
end;

{作用：添加或更新超级节点。使用位置：保存超级节点动作。
 实现方法：把 GUID 和编辑端点一起交给通讯 Worker。写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.SaveNodeActionExecute(ASender: TObject);
var
  AEndpoint: TPeerEndpoint;
begin
  if not ReadNodeEndpoint(AEndpoint) then
    Exit;
  BeginWork('正在保存超级节点…', '已保存超级节点');
  try
    FWorker.SetSuperNode(NodeIdEdit.Text, AEndpoint, True, FinishWork);
  except
    on AError: Exception do
      FinishWork(nil, AError.Message);
  end;
end;

{作用：用表格记录初始化编辑区。使用位置：载入所选 Peer 动作。
 实现方法：回填 GUID 与已知 WAN 端点，由用户确认后保存。
 写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.LoadNodeActionExecute(ASender: TObject);
var
  APeerId, AIP, APort: string;
begin
  PeerData.DisableControls;
  try
    APeerId := PeerData.FieldByName('PEER_ID').AsString;
    AIP := PeerData.FieldByName('WAN_IP').AsString;
    APort := PeerData.FieldByName('WAN_PORT').AsString;
  finally
    PeerData.EnableControls;
  end;
  NodeIdEdit.Text := APeerId;
  NodeIPEdit.Text := AIP;
  NodePortEdit.Text := APort;
  StatusLabel.Caption := '已载入所选 Peer，请核对地址后保存';
end;

{作用：取消所选 Peer 的超级节点标记。使用位置：取消标记动作。
 实现方法：按选中记录的 GUID 提交通讯 Worker。写入时间：2026-12-13 06:01。}
procedure TNetelPeerDatabasePage.UnmarkNodeActionExecute(ASender: TObject);
var
  APeerId: string;
begin
  PeerData.DisableControls;
  try
    APeerId := PeerData.FieldByName('PEER_ID').AsString;
  finally
    PeerData.EnableControls;
  end;
  BeginWork('正在取消超级节点标记…', '已取消所选 Peer 的超级节点标记');
  try
    FWorker.SetSuperNode(APeerId, Default(TPeerEndpoint), False, FinishWork);
  except
    on AError: Exception do
      FinishWork(nil, AError.Message);
  end;
end;

{作用：刷新数据库表格。使用位置：刷新按钮和打开窗口后。
 实现方法：委托通讯线程读取记录。写入时间：2026-11-25 17:00。}
procedure TNetelPeerDatabasePage.RefreshButtonClick(ASender: TObject);
begin
  BeginWork('正在读取本地 Peer 表…');
  try
    FWorker.ReadPeerRows(FinishWork);
  except
    on AError: Exception do
      FinishWork(nil, AError.Message);
  end;
end;

{作用：查询超级节点并入库。使用位置：查询按钮。
 实现方法：组合用户填写的目标，再交由通讯线程运行。
 写入时间：2026-11-25 17:00。}
procedure TNetelPeerDatabasePage.QueryButtonClick(ASender: TObject);
var
  AEndpoint: TPeerEndpoint;
  APort: Integer;
begin
  AEndpoint.IP := Trim(IPEdit.Text);
  APort := 0;
  if (AEndpoint.IP <> '') and (not TryStrToInt(Trim(PortEdit.Text), APort) or
    (APort < 1) or (APort > High(Word))) then
  begin
    StatusLabel.Caption := 'UDP 端口必须是 1 到 65535 的整数';
    Exit;
  end;
  AEndpoint.Port := APort;
  BeginWork('正在连接超级节点并读取 PeerList…');
  try
    FWorker.QueryPeerList(Trim(PeerIdEdit.Text), AEndpoint, FinishWork);
  except
    on AError: Exception do
      FinishWork(nil, AError.Message);
  end;
end;

{作用：完成窗口任务。使用位置：VCL 主线程接收通讯结果时。
 实现方法：更新本地表格或显示错误，恢复操作。
 写入时间：2026-11-25 17:00。}
procedure TNetelPeerDatabasePage.FinishWork(const ARows: TArray<TStoredPeer>; const AError: string);
begin
  try
    if AError <> '' then
      StatusLabel.Caption := AError
    else
    begin
      LoadServerDefaults;
      ShowRows(ARows);
      if FSuccessStatus <> '' then
        StatusLabel.Caption := FSuccessStatus
      else
        StatusLabel.Caption := Format('本地 Peer 表  ·  %d 条记录', [Length(ARows)]);
    end;
  finally
    FBusy := False;
    UpdateActions;
  end;
end;

{作用：将持久化记录映射到只读 DBGrid。使用位置：窗口收到数据库快照。
 实现方法：批量填充 DFM 声明的内存数据集，空端点保留为空。
 写入时间：2026-11-25 17:00。}
procedure TNetelPeerDatabasePage.ShowRows(const ARows: TArray<TStoredPeer>);
var
  APeer: TStoredPeer;
begin
  PeerData.DisableControls;
  try
    if not PeerData.Active then
    begin
      PeerData.CreateDataSet;
      TBooleanField(PeerData.FieldByName('IS_FRIEND')).DisplayValues := '是;否';
      TBooleanField(PeerData.FieldByName('IS_SUPER_NODE')).DisplayValues := '是;否';
    end
    else
      PeerData.EmptyDataSet;
    for APeer in ARows do
    begin
      PeerData.Append;
      PeerData.FieldByName('PEER_ID').AsString := GUIDToString(APeer.Id);
      PeerData.FieldByName('PEER_NAME').AsString := APeer.Name;
      if APeer.Lan.Port <> 0 then
      begin
        PeerData.FieldByName('LAN_IP').AsString := APeer.Lan.IP;
        PeerData.FieldByName('LAN_PORT').AsInteger := APeer.Lan.Port;
      end;
      if APeer.Wan.Port <> 0 then
      begin
        PeerData.FieldByName('WAN_IP').AsString := APeer.Wan.IP;
        PeerData.FieldByName('WAN_PORT').AsInteger := APeer.Wan.Port;
      end;
      PeerData.FieldByName('ADDED_AT').AsDateTime := APeer.AddedAt;
      PeerData.FieldByName('IS_FRIEND').AsBoolean := APeer.IsFriend;
      PeerData.FieldByName('IS_SUPER_NODE').AsBoolean := APeer.IsSuperNode;
      PeerData.Post;
    end;
    PeerData.First;
  finally
    PeerData.EnableControls;
  end;
end;

initialization
  RegisterClass(TNetelPeerDatabasePage);

end.
