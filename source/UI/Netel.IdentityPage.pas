unit Netel.IdentityPage;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ComCtrls, P2P.Comm.Intf, P2P.CommWorker, P2P.IdentityFrame,
  Netel.AccountFrame;

type
  TNetelIdentityPage = class(TFrame, ICommReceiver)
    IdentityFrame: TIdentityFrame;
    IdentityTabs: TPageControl;
    PeerTab, AccountTab: TTabSheet;
    AccountFrame: TNetelAccountFrame;
    procedure IdentityTabsChange(ASender: TObject);
  private
    FWorker: TCommWorker;
    procedure Receive(const AData: ICommData);
    procedure PostResult(const AData: ICommData);
  public
    destructor Destroy; override;
    procedure ShowFor(AWorker: TCommWorker; const AImportPeerId: string = '');
  end;

implementation

uses
  System.SysUtils, P2P.Application;

{$R *.dfm}

{作用：显示身份窗口。使用位置：联系人菜单。
 实现方法：接入通讯所有者和 Frame 输出 PIN 后刷新身份。写入时间：2026-12-02 01:00。}
procedure TNetelIdentityPage.ShowFor(AWorker: TCommWorker; const AImportPeerId: string);
begin
  FWorker := AWorker;
  IdentityFrame.OutputPin := Self;
  Show;
  if AImportPeerId <> '' then
    IdentityTabs.ActivePage := PeerTab;
  if IdentityTabs.ActivePage = AccountTab then
    AccountFrame.ShowFor(FWorker)
  else
    IdentityFrame.RefreshIdentity(AImportPeerId);
end;

{作用：切换身份页子页。使用位置：用户选择身份或账号选项卡。
 实现方法：通过既有 Worker 接入当前页的数据。写入时间：2026-12-26 23:31。}
procedure TNetelIdentityPage.IdentityTabsChange(ASender: TObject);
begin
  if IdentityTabs.ActivePage = AccountTab then
    AccountFrame.ShowFor(FWorker)
  else if Assigned(FWorker) then
    IdentityFrame.RefreshIdentity;
end;

{作用：释放身份窗口。使用位置：主窗口关闭时。
 实现方法：断开 Frame 输出 PIN。写入时间：2026-12-02 01:00。}
destructor TNetelIdentityPage.Destroy;
begin
  if Assigned(IdentityFrame) then
    IdentityFrame.OutputPin := nil;
  inherited Destroy;
end;

{作用：回送身份操作结果。使用位置：通讯所有者完成命令时。
 实现方法：排队至 VCL 主线程并关联 Worker 生命周期。写入时间：2026-12-02 01:00。}
procedure TNetelIdentityPage.PostResult(const AData: ICommData);
var
  AReply: ICommData;
begin
  AReply := AData;
  TThread.Queue(FWorker,
    {作用：交付主线程结果。使用位置：VCL 队列。
     实现方法：通过 Frame 输入 PIN 处理。写入时间：2026-12-02 01:00。}
    procedure
    begin
      IdentityFrame.Receive(AReply);
    end);
end;

{作用：处理身份窗口请求。使用位置：Frame 输出 PIN。
 实现方法：在通讯线程处理数据库操作并回送公开结果。写入时间：2026-12-02 01:00。}
procedure TNetelIdentityPage.Receive(const AData: ICommData);
var
  ARequest: TIdentityPinData;
  AReply: ICommData;
begin
  ARequest := AData as TIdentityPinData;
  AReply := AData;
  try
    FWorker.Submit(
      {作用：执行身份操作。使用位置：通讯所有者线程。
       实现方法：读写本地凭据或远端公钥绑定。写入时间：2026-12-02 01:00。}
      procedure(const ACore: TP2PApplication)
      begin
        try
          if ARequest.Operation = ioImport then
            ARequest.NeedsConfirmation := not ACore.ImportPeerIdentity(ARequest.Identity,
              ARequest.ConfirmedKey, ARequest.Previous)
          else
          begin
            if ARequest.Operation = ioGenerate then
              ACore.GenerateIdentity(ARequest.Replace);
            ARequest.HasKey := ACore.LocalIdentity(ARequest.Identity);
          end;
        except
          on AError: Exception do
            ARequest.ErrorText := AError.Message;
        end;
        PostResult(AReply);
      end);
  except
    on AError: Exception do
    begin
      ARequest.ErrorText := AError.Message;
      IdentityFrame.Receive(AReply);
    end;
  end;
end;

initialization
  RegisterClass(TNetelIdentityPage);

end.
