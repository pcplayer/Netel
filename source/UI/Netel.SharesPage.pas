unit Netel.SharesPage;

interface

uses
  System.Classes, Vcl.Forms, P2P.SharedFilesFrame, P2P.Comm.Intf, P2P.CommWorker;

type
  TNetelSharesPage = class(TFrame, ICommReceiver)
    SharedFrame: TSharedFilesFrame;
  private
    FWorker: TCommWorker;
    FOnTransfer: TNotifyEvent;
    procedure Receive(const AData: ICommData);
    procedure PostResult(const AData: ICommData);
  public
    procedure ResetBrowse;
    procedure ShowFor(AWorker: TCommWorker; AOnTransfer: TNotifyEvent);
    destructor Destroy; override;
  end;

implementation

uses
  System.SysUtils, P2P.Application, P2P.SharedFiles.Intf, P2P.FirebirdStore;

{$R *.dfm}

{作用：打开共享窗口。使用位置：主窗口共享文件菜单。
 实现方法：配置同一个 Frame 的 PIN，显示窗口并刷新目录和 Peer。
 写入时间：2026-12-01 10:00。}
procedure TNetelSharesPage.ShowFor(AWorker: TCommWorker; AOnTransfer: TNotifyEvent);
begin
  FWorker := AWorker;
  FOnTransfer := AOnTransfer;
  SharedFrame.OutputPin := Self;
  Show;
  SharedFrame.RefreshLocal(Self);
end;

{作用：结束本次远端浏览。使用位置：共享窗口隐藏或关闭。
 实现方法：通知 Frame 清除列表并忽略在途的旧浏览结果。
 写入时间：2026-12-01 13:40。}
procedure TNetelSharesPage.ResetBrowse;
begin
  if Assigned(SharedFrame) and not (csDestroying in ComponentState) then
    SharedFrame.ResetRemoteBrowse;
end;

{作用：断开 Frame 输出。使用位置：窗体释放。
 实现方法：清理 PIN 引用，Worker 由主窗体先停止。写入时间：2026-12-01 10:00。}
destructor TNetelSharesPage.Destroy;
begin
  if Assigned(SharedFrame) then
    SharedFrame.OutputPin := nil;
  inherited Destroy;
end;

{作用：排队交付共享操作结果。使用位置：通讯 Worker。
 实现方法：队列与 Worker 生命周期绑定，主线程经 Frame 输入 PIN 显示。
 写入时间：2026-12-01 10:00。}
procedure TNetelSharesPage.PostResult(const AData: ICommData);
var
  AReply: ICommData;
begin
  AReply := AData;
  TThread.Queue(FWorker,
    {作用：在 VCL 主线程交付结果。使用位置：共享窗口回调。
     实现方法：刷新 Frame 并为成功受理的下载打开传输窗口。
     写入时间：2026-12-01 10:00。}
    procedure
    var
      AInput: ICommReceiver;
      AUpdate: TSharePinData;
    begin
      AInput := SharedFrame;
      AInput.Receive(AReply);
      AUpdate := AReply as TSharePinData;
      if (AUpdate.Kind = shRemote) and (AUpdate.Query.Kind = sqDownload) and
        (AUpdate.ErrorText = '') and Assigned(FOnTransfer) then
        FOnTransfer(Self);
    end);
end;

{作用：接收共享窗口动作。使用位置：Frame 输出 PIN。
 实现方法：把本地配置及远端 RPC 操作提交给通讯所有者。
 写入时间：2026-12-01 10:00。}
procedure TNetelSharesPage.Receive(const AData: ICommData);
var
  AReply: ICommData;
  AUpdate: TSharePinData;
  AInput: ICommReceiver;
begin
  if not (AData is TSharePinData) then
    Exit;
  AUpdate := AData as TSharePinData;
  AReply := AUpdate;
  try
    FWorker.Submit(
      {作用：执行共享请求。使用位置：通讯命令队列。
       实现方法：本机操作访问 Firebird，远端操作登记完成回调。
       写入时间：2026-12-01 10:00。}
      procedure(const ACore: TP2PApplication)
      var
        APeer: TStoredPeer;
      begin
        try
          case AUpdate.Kind of
            shSave: ACore.SaveShare(AUpdate.Share);
            shDelete: ACore.DeleteShare(AUpdate.Share.Id);
            shRemote:
              begin
                ACore.BeginSharedQuery(AUpdate.Query,
                  {作用：接收 RPC 的结果。使用位置：通讯所有者回收调用线程。
                   实现方法：保存返回值并排队交给 VCL。写入时间：2026-12-01 10:00。}
                  procedure(const AEntries: TSharedEntries; const AError: string)
                  begin
                    AUpdate.Entries := AEntries;
                    AUpdate.ErrorText := AError;
                    PostResult(AReply);
                  end);
                Exit;
              end;
          end;
          AUpdate.Shares := ACore.ReadShares;
          for APeer in ACore.ReadPeerRows do
            if GUIDToString(APeer.Id) <> ACore.Chat.LocalId then
              AUpdate.Known := AUpdate.Known + [APeer];
          AUpdate.Contacts := ACore.Chat.Contacts;
        except
          on E: Exception do
            AUpdate.ErrorText := E.Message;
        end;
        PostResult(AReply);
      end);
  except
    on E: Exception do
    begin
      AUpdate.ErrorText := E.Message;
      AInput := SharedFrame;
      AInput.Receive(AReply);
    end;
  end;
end;

initialization
  RegisterClass(TNetelSharesPage);

end.
