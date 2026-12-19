unit P2P.FileTransferFrame;

interface

uses
  Daisy.VCL.Select,
  Daisy.VCL.Button,
  System.Classes, Vcl.ActnList, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  P2P.Comm.Intf, P2P.CommData, P2P.CommWorker;

type
  TFileListPinData = class(TCommData)
  public
    View: TCommView;
    Clear: Boolean;
  end;

  TFileListInputHandler = procedure(const AView: TCommView) of object;

  TFileTransferFrame = class(TFrame, ICommReceiver)
    ButtonActions: TActionList;
    SendAction, ClearAction: TAction;
    Toolbar: TPanel;
    FPeers: TDaisySelect;
    SendButton, ClearButton: TDaisyButton;
    TaskList: TScrollBox;
    EmptyLabel: TLabel;
    procedure SendFile(ASender: TObject);
    procedure ClearFinished(ASender: TObject);
  private
    procedure Receive(const AData: ICommData);
    procedure Publish(AClear: Boolean);
  public
    InputHandler: TFileListInputHandler;
    OutputPin: ICommReceiver;
  end;

implementation

{$R *.dfm}

{作用：接收文件列表快照。使用位置：列表输入 PIN。
 实现方法：以主线程回调让宿主接线并刷新任务行。写入时间：2026-11-29 12:00。}
procedure TFileTransferFrame.Receive(const AData: ICommData);
begin
  if Assigned(InputHandler) and (AData is TFileListPinData) then
    InputHandler((AData as TFileListPinData).View);
end;

{作用：向宿主发出工具栏操作。使用位置：列表输出 PIN。
 实现方法：提交发送或清除请求。写入时间：2026-11-29 12:00。}
procedure TFileTransferFrame.Publish(AClear: Boolean);
var
  ARequest: TFileListPinData;
  AData: ICommData;
begin
  if not Assigned(OutputPin) then
    Exit;
  ARequest := TFileListPinData.Create;
  AData := ARequest;
  ARequest.Clear := AClear;
  OutputPin.Receive(AData);
end;

{作用：请求发送文件。使用位置：工具栏发送按钮。
 实现方法：经列表输出 PIN 交给窗体。写入时间：2026-11-29 12:00。}
procedure TFileTransferFrame.SendFile(ASender: TObject);
begin
  Publish(False);
end;

{作用：请求清除已结束记录。使用位置：工具栏清除按钮。
 实现方法：经列表输出 PIN 交给窗体。写入时间：2026-11-29 12:00。}
procedure TFileTransferFrame.ClearFinished(ASender: TObject);
begin
  Publish(True);
end;

initialization
  RegisterClass(TFileTransferFrame);

end.