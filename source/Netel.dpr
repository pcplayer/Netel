program Netel;

uses
  System.SysUtils,
  Winapi.Windows,
  Vcl.Forms,
  P2P.SingleInstance in 'UI\P2P.SingleInstance.pas',
  P2P.ErrorForm in 'UI\P2P.ErrorForm.pas' {ErrorForm},
  P2P.StableForm in 'UI\P2P.StableForm.pas' {StableForm},
  P2P.FileTransferTaskFrame in 'UI\P2P.FileTransferTaskFrame.pas' {FileTransferTaskFrame: TFrame},
  P2P.FileTransferFrame in 'UI\P2P.FileTransferFrame.pas' {FileTransferFrame: TFrame},
  P2P.FileTransferForm in 'UI\P2P.FileTransferForm.pas' {FileTransferForm},
  P2P.HistoryList in 'UI\P2P.HistoryList.pas',
  P2P.PeerDatabaseForm in 'UI\P2P.PeerDatabaseForm.pas' {PeerDatabaseForm},
  P2P.ConversationSidebar in 'UI\P2P.ConversationSidebar.pas' {ConversationSidebar: TFrame},
  P2P.ChatFrame in 'UI\P2P.ChatFrame.pas' {ChatFrame: TFrame},
  P2P.ChatImageForm in 'UI\P2P.ChatImageForm.pas' {ChatImageForm},
  P2P.ScreenCaptureForm in 'UI\P2P.ScreenCaptureForm.pas' {ScreenCaptureForm},
  P2P.BoardFrame in 'UI\P2P.BoardFrame.pas' {BoardFrame: TFrame},
  P2P.BoardForm in 'UI\P2P.BoardForm.pas' {BoardForm},
  P2P.FriendRequestsFrame in 'UI\P2P.FriendRequestsFrame.pas' {FriendRequestsFrame: TFrame},
  P2P.SharedFilesFrame in 'UI\P2P.SharedFilesFrame.pas' {SharedFilesFrame: TFrame},
  P2P.SharedFilesForm in 'UI\P2P.SharedFilesForm.pas' {SharedFilesForm},
  P2P.BlogReaderFrame in 'UI\P2P.BlogReaderFrame.pas' {BlogReaderFrame: TFrame},
  P2P.BlogWriterFrame in 'UI\P2P.BlogWriterFrame.pas' {BlogWriterFrame: TFrame},
  P2P.BlogSubscribersFrame in 'UI\P2P.BlogSubscribersFrame.pas' {BlogSubscribersFrame: TFrame},
  P2P.BlogRemoteFrame in 'UI\P2P.BlogRemoteFrame.pas' {BlogRemoteFrame: TFrame},
  P2P.IdentityFrame in 'UI\P2P.IdentityFrame.pas' {IdentityFrame: TFrame},
  P2P.IdentityForm in 'UI\P2P.IdentityForm.pas' {IdentityForm},
  Netel.Navigation in 'UI\Netel.Navigation.pas' {NetelNavigation: TFrame},
  Netel.Avatar in 'UI\Netel.Avatar.pas',
  Netel.Content in 'UI\Netel.Content.pas' {NetelContent: TFrame},
  Netel.ModuleMenu in 'UI\Netel.ModuleMenu.pas' {NetelModuleMenu: TFrame},
  Netel.ContactPage in 'UI\Netel.ContactPage.pas' {NetelContactPage: TFrame},
  Netel.PeerSpeedFrame in 'UI\Netel.PeerSpeedFrame.pas' {NetelPeerSpeedFrame: TFrame},
  Netel.PeerSpeed.Intf in 'Netel.PeerSpeed.Intf.pas',
  Netel.PeerSpeed.Service in 'Netel.PeerSpeed.Service.pas',
  Netel.SettingsPage in 'UI\Netel.SettingsPage.pas' {NetelSettingsPage: TFrame},
  Netel.SharesPage in 'UI\Netel.SharesPage.pas' {NetelSharesPage: TFrame},
  Netel.IdentityPage in 'UI\Netel.IdentityPage.pas' {NetelIdentityPage: TFrame},
  Netel.StablePage in 'UI\Netel.StablePage.pas' {NetelStablePage: TFrame},
  Netel.PeerDatabasePage in 'UI\Netel.PeerDatabasePage.pas' {NetelPeerDatabasePage: TFrame},
  Netel.TransfersPage in 'UI\Netel.TransfersPage.pas' {NetelTransfersPage: TFrame},
  Netel.SidebarRows in 'UI\Netel.SidebarRows.pas',
  Netel.ChatList in 'UI\Netel.ChatList.pas' {NetelChatList: TFrame},
  Netel.ContactList in 'UI\Netel.ContactList.pas' {NetelContactList: TFrame},
  Netel.BlogMenu in 'UI\Netel.BlogMenu.pas' {NetelBlogMenu: TFrame},
  Netel.ToolsMenu in 'UI\Netel.ToolsMenu.pas' {NetelToolsMenu: TFrame},
  Netel.Desktop.AccessPage in 'UI\Netel.Desktop.AccessPage.pas' {NetelDesktopAccessPage: TFrame},
  Netel.GroupPeerDialog in 'UI\Netel.GroupPeerDialog.pas' {NetelGroupPeerDialog},
  Netel.MainForm in 'UI\Netel.MainForm.pas' {P2PMainForm},
  Netel.OwnerServices in 'Netel.OwnerServices.pas',
  Netel.Desktop.Viewer in 'UI\Netel.Desktop.Viewer.pas' {NetelDesktopViewer},
  Netel.Desktop.DisplayDialog in 'UI\Netel.Desktop.DisplayDialog.pas' {NetelDesktopDisplayDialog},
  Netel.Desktop.Service in 'RemoteDesktop\Netel.Desktop.Service.pas',
  P2P.Desktop.Access in 'RemoteDesktop\P2P.Desktop.Access.pas',
  P2P.Desktop.Grants in 'RemoteDesktop\P2P.Desktop.Grants.pas',
  P2P.Desktop.Wire in 'RemoteDesktop\P2P.Desktop.Wire.pas',
  P2P.Desktop.Types in 'RemoteDesktop\P2P.Desktop.Types.pas',
  P2P.Desktop.Dxgi in 'RemoteDesktop\P2P.Desktop.Dxgi.pas',
  P2P.Desktop.Canvas in 'RemoteDesktop\P2P.Desktop.Canvas.pas',
  P2P.Desktop.Codec.Intf in 'RemoteDesktop\P2P.Desktop.Codec.Intf.pas',
  P2P.Desktop.Codec in 'RemoteDesktop\P2P.Desktop.Codec.pas',
  P2P.Desktop.Jpeg in 'RemoteDesktop\P2P.Desktop.Jpeg.pas',
  P2P.Desktop.Jpeg.Decoder in 'RemoteDesktop\P2P.Desktop.Jpeg.Decoder.pas',
  P2P.Desktop.H264 in 'RemoteDesktop\P2P.Desktop.H264.pas',
  P2P.Desktop.H264.Encoder in 'RemoteDesktop\P2P.Desktop.H264.Encoder.pas',
  P2P.Desktop.H264.Decoder in 'RemoteDesktop\P2P.Desktop.H264.Decoder.pas',
  P2P.Desktop.MediaFoundation in 'RemoteDesktop\P2P.Desktop.MediaFoundation.pas',
  P2P.Desktop.Stream in 'RemoteDesktop\P2P.Desktop.Stream.pas',
  P2P.Desktop.Stream.Intf in 'RemoteDesktop\P2P.Desktop.Stream.Intf.pas',
  P2P.Desktop.MediaWorker in 'RemoteDesktop\P2P.Desktop.MediaWorker.pas',
  P2P.Desktop.Input in 'RemoteDesktop\P2P.Desktop.Input.pas',
  Netel.Desktop.MouseFilter in 'UI\Netel.Desktop.MouseFilter.pas',
  P2P.Desktop.Displays in 'RemoteDesktop\P2P.Desktop.Displays.pas',
  Netel.Rdp.Service in 'RemoteDesktop\Netel.Rdp.Service.pas',
  P2P.Rdp.Wire in 'RemoteDesktop\P2P.Rdp.Wire.pas',
  P2P.Rdp.Tcp in 'RemoteDesktop\P2P.Rdp.Tcp.pas',
  Netel.Voice.Intf in 'Voice\Netel.Voice.Intf.pas',
  Netel.AudioProcessing in 'Voice\Netel.AudioProcessing.pas',
  Netel.Voice.Opus in 'Voice\Netel.Voice.Opus.pas',
  Netel.Voice.Windows in 'Voice\Netel.Voice.Windows.pas',
  Netel.Voice.Media in 'Voice\Netel.Voice.Media.pas',
  Netel.Voice.Message in 'Voice\Netel.Voice.Message.pas',
  Netel.Voice.Group in 'Voice\Netel.Voice.Group.pas',
  Netel.Voice.Service in 'Voice\Netel.Voice.Service.pas',
  Netel.Voice.Dialog in 'UI\Netel.Voice.Dialog.pas' {NetelVoiceDialog},
  Netel.Vpn.AccessPage in 'UI\Netel.Vpn.AccessPage.pas' {NetelVpnAccessPage: TFrame},
  Netel.Vpn.Dialog in 'UI\Netel.Vpn.Dialog.pas' {NetelVpnDialog},
  Netel.Vpn.Commands in 'Vpn\Netel.Vpn.Commands.pas',
  Netel.Vpn.Bridge in 'Vpn\Netel.Vpn.Bridge.pas',
  Netel.Vpn.Client in 'Vpn\Netel.Vpn.Client.pas',
  NetelV.Protocol in 'Vpn\NetelV.Protocol.pas',
  NetelV.Settings in 'Vpn\NetelV.Settings.pas',
  P2P.Comm.Intf in 'Common\P2P.Comm.Intf.pas',
  P2P.CommData in 'Common\P2P.CommData.pas',
  P2P.CommDataPool in 'Common\P2P.CommDataPool.pas',
  P2P.Config in 'Common\P2P.Config.pas',
  P2P.Settings in 'Common\P2P.Settings.pas',
  P2P.Json in 'Common\P2P.Json.pas',
  P2P.Identity in 'Common\P2P.Identity.pas',
  P2P.Protocol in 'Common\P2P.Protocol.pas',
  P2P.Udp.Intf in 'Network\P2P.Udp.Intf.pas',
  P2P.UdpTransport in 'Network\P2P.UdpTransport.pas',
  P2P.Relay.Protocol in 'Network\P2P.Relay.Protocol.pas',
  P2P.HolePunch.Protocol in 'Network\P2P.HolePunch.Protocol.pas',
  P2P.SuperNode.Protocol in 'Network\P2P.SuperNode.Protocol.pas',
  P2P.SuperNode.Verification in 'Network\P2P.SuperNode.Verification.pas',
  P2P.SuperNode.Intf in 'Rpc\P2P.SuperNode.Intf.pas',
  P2P.HolePunch in 'Network\P2P.HolePunch.pas',
  P2P.Relay.Server in 'Network\P2P.Relay.Server.pas',
  P2P.Relay.Client in 'Network\P2P.Relay.Client.pas',
  P2P.Peer.Intf in 'Network\P2P.Peer.Intf.pas',
  P2P.Peer in 'Network\P2P.Peer.pas',
  P2P.PeerList in 'Network\P2P.PeerList.pas',
  P2P.InterfaceFactory in 'Common\P2P.InterfaceFactory.pas',
  P2P.Connection.Intf in 'Network\P2P.Connection.Intf.pas',
  P2P.PeerConnection in 'Network\P2P.PeerConnection.pas',
  P2P.PeerConnectionDispatch in 'Network\P2P.PeerConnectionDispatch.pas',
  P2P.Session.Intf in 'Sessions\P2P.Session.Intf.pas',
  P2P.SessionBinding in 'Sessions\P2P.SessionBinding.pas',
  P2P.SecureChannel in 'Sessions\P2P.SecureChannel.pas',
  P2P.SessionDispatch in 'Sessions\P2P.SessionDispatch.pas',
  P2P.PeerDiscovery.Intf in 'Rpc\P2P.PeerDiscovery.Intf.pas',
  P2P.PeerDiscovery.Service in 'Rpc\P2P.PeerDiscovery.Service.pas',
  P2P.Blog.Intf in 'Blog\P2P.Blog.Intf.pas',
  P2P.Blog.Data in 'Blog\P2P.Blog.Data.pas',
  P2P.BlogPin in 'Blog\P2P.BlogPin.pas',
  P2P.Blog.Store in 'Blog\P2P.Blog.Store.pas',
  P2P.Blog.Service in 'Blog\P2P.Blog.Service.pas',
  P2P.Blog.Client in 'Blog\P2P.Blog.Client.pas',
  P2P.SharedFiles.Intf in 'Rpc\P2P.SharedFiles.Intf.pas',
  P2P.SharedFiles.Service in 'Rpc\P2P.SharedFiles.Service.pas',
  P2P.SharedFilePath in 'FileTransfer\P2P.SharedFilePath.pas',
  P2P.Rpc.Channel in 'Rpc\P2P.Rpc.Channel.pas',
  P2P.Rpc.Client in 'Rpc\P2P.Rpc.Client.pas',
  P2P.Rpc.Server in 'Rpc\P2P.Rpc.Server.pas',
  P2P.SessionManager in 'Sessions\P2P.SessionManager.pas',
  P2P.Storage.Intf in 'Storage\P2P.Storage.Intf.pas',
  P2P.FirebirdStore in 'Storage\P2P.FirebirdStore.pas',
  P2P.Chat.Intf in 'Chat\P2P.Chat.Intf.pas',
  P2P.Board.Data in 'Chat\P2P.Board.Data.pas',
  P2P.ChatService in 'Chat\P2P.ChatService.pas',
  P2P.DirectChatSession in 'Chat\P2P.DirectChatSession.pas',
  P2P.GroupChatSession in 'Chat\P2P.GroupChatSession.pas',
  P2P.Stable.Intf in 'Stable\P2P.Stable.Intf.pas',
  P2P.StableConnection.Intf in 'Stable\P2P.StableConnection.Intf.pas',
  P2P.StableConnection in 'Stable\P2P.StableConnection.pas',
  P2P.ConnectionReliable in 'Stable\P2P.ConnectionReliable.pas',
  P2P.StableFrames in 'Stable\P2P.StableFrames.pas',
  P2P.StableCongestion in 'Stable\P2P.StableCongestion.pas',
  P2P.StableRecovery in 'Stable\P2P.StableRecovery.pas',
  P2P.StableReassembly in 'Stable\P2P.StableReassembly.pas',
  P2P.StablePeer in 'Stable\P2P.StablePeer.pas',
  P2P.StableDeliveryChannels.Intf in 'Stable\P2P.StableDeliveryChannels.Intf.pas',
  P2P.StableDeliveryChannels in 'Stable\P2P.StableDeliveryChannels.pas',
  P2P.StableReliableEngine in 'Stable\P2P.StableReliableEngine.pas',
  P2P.StableAnomalies in 'Stable\P2P.StableAnomalies.pas',
  P2P.StableTransport in 'Stable\P2P.StableTransport.pas',
  P2P.FileProtocol in 'FileTransfer\P2P.FileProtocol.pas',
  P2P.FileCheckpoint in 'FileTransfer\P2P.FileCheckpoint.pas',
  P2P.FileReceiver in 'FileTransfer\P2P.FileReceiver.pas',
  P2P.FileTransferService in 'FileTransfer\P2P.FileTransferService.pas',
  P2P.FileTransfers.Intf in 'FileTransfer\P2P.FileTransfers.Intf.pas',
  P2P.FileIo in 'FileTransfer\P2P.FileIo.pas',
  P2P.FileTransfers in 'FileTransfer\P2P.FileTransfers.pas',
  P2P.CommWorker in 'P2P.CommWorker.pas',
  P2P.Stack in 'P2P.Stack.pas',
  P2P.Discovery in 'P2P.Discovery.pas',
  P2P.Application in 'P2P.Application.pas',
  P2P.ConnectionReliable.Intf in 'Stable\P2P.ConnectionReliable.Intf.pas';

{$R NetelIcon.res}

const
  NETEL_VERSION = '1.0.6';

{ Purpose: Report a startup check failure. Usage: Automated VCL startup.
  Method: Write the exception to the redirected standard error handle. }
procedure WriteStartupError(const AError: Exception);
var
  ABytes: TBytes;
  AWritten: DWORD;
  AOutputHandle: THandle;
begin
  AOutputHandle := GetStdHandle(STD_ERROR_HANDLE);
  if (AOutputHandle = 0) or (AOutputHandle = INVALID_HANDLE_VALUE) then
    Exit;
  ABytes := TEncoding.UTF8.GetBytes(AError.ClassName + ': ' + AError.Message + sLineBreak);
  WriteFile(AOutputHandle, ABytes[0], Length(ABytes), AWritten, nil);
end;

{作用：迁移旧默认配置。使用位置：持有数据库单实例锁后。
 实现方法：同目录完整复制原文，再以不覆盖方式提交新文件。写入时间：2026-12-06 00:03。}
procedure ImportLegacyConfig(const ALegacy, ATarget: string);
var
  AId: TGUID;
  ATemporary: string;
begin
  CreateGUID(AId);
  ATemporary := ATarget + GUIDToString(AId) + '.tmp';
  try
    if not CopyFile(PChar(ALegacy), PChar(ATemporary), True) then
      RaiseLastOSError;
    if not MoveFileEx(PChar(ATemporary), PChar(ATarget), MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
  finally
    if FileExists(ATemporary) then
      Winapi.Windows.DeleteFile(PChar(ATemporary));
  end;
end;

var
  AMain: TP2PMainForm;
  ASettings: TAppSettings;
  AInstance: TP2PSingleInstance;
  AConfig, AReadConfig, ALegacyConfig, ADatabasePath: string;
  ACheckStartup: Boolean;
begin
  Application.Initialize;
  Application.Title := 'Netel';
  Application.MainFormOnTaskbar := True;
  AConfig := ParamStr(1);
  ACheckStartup := ParamStr(2) = '--check-startup';
  if AConfig = '--check-startup' then
  begin
    ACheckStartup := True;
    AConfig := '';
  end;
  try
    if AConfig = '' then
      AConfig := ExtractFilePath(ParamStr(0)) + 'Netel.txt';
    AConfig := ExpandFileName(AConfig);
    if SameText(ExtractFileName(AConfig), 'DelphiP2P.txt') then
      AConfig := ExtractFilePath(AConfig) + 'Netel.txt';
    AReadConfig := AConfig;
    if SameText(ExtractFileName(AConfig), 'Netel.txt') and not FileExists(AConfig) then
    begin
      ALegacyConfig := ExtractFilePath(AConfig) + 'DelphiP2P.txt';
      if FileExists(ALegacyConfig) then
        AReadConfig := ALegacyConfig;
    end;
    ASettings := TAppSettings.Create;
    try
      ASettings.LoadFromFile(AReadConfig, False);
      ADatabasePath := ASettings.ResolvedDatabasePath;
    finally
      ASettings.Free;
    end;
    AInstance := TP2PSingleInstance.Create(ADatabasePath, not ACheckStartup);
    try
      if AInstance.IsPrimary then
      begin
        if AReadConfig <> AConfig then
          ImportLegacyConfig(AReadConfig, AConfig);
        Application.CreateForm(TP2PMainForm, AMain);
        try
          Application.ShowMainForm := not ACheckStartup;
          if not ACheckStartup then
          begin
            AInstance.AttachMainForm(AMain);
            AMain.TrayIcon.Icon.Assign(Application.Icon);
            AMain.TrayIcon.Visible := True;
          end;
          AMain.StartCommunications(AConfig, ACheckStartup, NETEL_VERSION);
          Application.Run;
        finally
          AInstance.DetachMainForm;
          AMain.Free;
        end;
      end
      else if ACheckStartup then
        raise EInvalidOpException.Create('已存在使用此数据库的 Netel 实例');
    finally
      AInstance.Free;
    end;
  except
    on AError: Exception do
    begin
      if ACheckStartup then
        WriteStartupError(AError)
      else
        Application.ShowException(AError);
      ExitCode := 1;
    end;
  end;
end.
