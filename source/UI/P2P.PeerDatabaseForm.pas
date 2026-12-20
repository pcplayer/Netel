unit P2P.PeerDatabaseForm;

interface

uses
  System.Classes, Vcl.ActnList, Data.DB, Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls,
  Vcl.DBGrids, FireDAC.Comp.Client, P2P.CommWorker, P2P.FirebirdStore,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Comp.DataSet, Vcl.Grids, System.Actions;

type
  TPeerDatabaseForm = class(TForm)
    ButtonActions: TActionList;
    QueryAction, RefreshAction: TAction;
    QueryPanel: TPanel;
    PeerIdLabel: TLabel;
    IPLabel: TLabel;
    PortLabel: TLabel;
    PeerIdEdit: TEdit;
    IPEdit: TEdit;
    PortEdit: TEdit;
    QueryButton: TButton;
    RefreshButton: TButton;
    StatusLabel: TLabel;
    PeerGrid: TDBGrid;
    PeerData: TFDMemTable;
    PeerSource: TDataSource;
    procedure QueryButtonClick(ASender: TObject);
    procedure RefreshButtonClick(ASender: TObject);
  private
    FWorker: TCommWorker;
    FDefaultsLoaded: Boolean;
    procedure LoadServerDefaults;
    procedure BeginWork(const AStatus: string);
    procedure FinishWork(const ARows: TArray<TStoredPeer>; const AError: string);
    procedure ShowRows(const ARows: TArray<TStoredPeer>);
  public
    procedure ShowFor(AWorker: TCommWorker);
  end;

implementation

uses
  System.SysUtils, P2P.Comm.Intf;

{$R *.dfm}

{作用：显示本地 Peer 表窗口。使用位置：主菜单。
 实现方法：复用窗口并请求当前数据库快照。写入时间：2026-11-25 17:00。}
procedure TPeerDatabaseForm.ShowFor(AWorker: TCommWorker);
begin
  FWorker := AWorker;
  LoadServerDefaults;
  Show;
  BringToFront;
  if RefreshAction.Enabled then
    RefreshButtonClick(RefreshButton);
end;

{作用：回显发现服务器设置。使用位置：窗体打开及首次读表完成。
 实现方法：从 Worker 快照初始化一次，保留用户的临时编辑。写入时间：2026-11-28 19:57。}
procedure TPeerDatabaseForm.LoadServerDefaults;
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
procedure TPeerDatabaseForm.BeginWork(const AStatus: string);
begin
  QueryAction.Enabled := False;
  RefreshAction.Enabled := False;
  StatusLabel.Caption := AStatus;
end;

{作用：刷新数据库表格。使用位置：刷新按钮和打开窗口后。
 实现方法：委托通讯线程读取记录。写入时间：2026-11-25 17:00。}
procedure TPeerDatabaseForm.RefreshButtonClick(ASender: TObject);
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
procedure TPeerDatabaseForm.QueryButtonClick(ASender: TObject);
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
 实现方法：更新本地表格或显示错误，恢复两个操作按钮。
 写入时间：2026-11-25 17:00。}
procedure TPeerDatabaseForm.FinishWork(const ARows: TArray<TStoredPeer>; const AError: string);
begin
  try
    if AError <> '' then
      StatusLabel.Caption := AError
    else
    begin
      LoadServerDefaults;
      ShowRows(ARows);
      StatusLabel.Caption := Format('本地 Peer 表  ·  %d 条记录', [Length(ARows)]);
    end;
  finally
    QueryAction.Enabled := True;
    RefreshAction.Enabled := True;
  end;
end;

{作用：将持久化记录映射到只读 DBGrid。使用位置：窗口收到数据库快照。
 实现方法：批量填充 DFM 声明的内存数据集，空端点保留为空。
 写入时间：2026-11-25 17:00。}
procedure TPeerDatabaseForm.ShowRows(const ARows: TArray<TStoredPeer>);
var
  APeer: TStoredPeer;
begin
  PeerData.DisableControls;
  try
    if not PeerData.Active then
      PeerData.CreateDataSet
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
      PeerData.Post;
    end;
    PeerData.First;
  finally
    PeerData.EnableControls;
  end;
end;

end.
