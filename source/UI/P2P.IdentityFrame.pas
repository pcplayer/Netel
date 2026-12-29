unit P2P.IdentityFrame;

interface

uses
  System.Classes, Vcl.Forms, Vcl.ActnList, Vcl.Dialogs, Vcl.StdCtrls,
  Daisy.VCL.Button, Daisy.VCL.TextInput, P2P.Comm.Intf, P2P.CommData, P2P.Identity;

type
  TIdentityOperation = (ioRead, ioGenerate, ioImport, ioExport);

  TIdentityPinData = class(TCommData)
  public
    Operation: TIdentityOperation;
    Identity, Previous: TPeerPublicIdentity;
    ConfirmedKey, ErrorText, ImportPeerId: string;
    Replace, HasKey, NeedsConfirmation: Boolean;
  end;

  TIdentityFrame = class(TFrame, ICommReceiver)
    IdentityActions: TActionList;
    GenerateAction, ExportAction, ImportAction: TAction;
    GenerateButton, ExportButton, ImportButton: TDaisyButton;
    GuidEdit, NameEdit, FingerprintEdit: TDaisyTextInput;
    IdentityLabel: TLabel;
    OpenKey: TOpenDialog;
    SaveKey: TSaveDialog;
    procedure GenerateKey(ASender: TObject);
    procedure ExportKey(ASender: TObject);
    procedure ImportKey(ASender: TObject);
  private
    FIdentity: TPeerPublicIdentity;
    FHasKey: Boolean;
    procedure SavePublicKey(const AIdentity: TPeerPublicIdentity);
    procedure Submit(AOperation: TIdentityOperation; const AIdentity: TPeerPublicIdentity;
      AReplace: Boolean = False; const AConfirmedKey: string = '';
      const AImportPeerId: string = '');
  public
    OutputPin: ICommReceiver;
    procedure RefreshIdentity(const AImportPeerId: string = '');
    procedure ImportForPeer(const APeerId: string);
    procedure Receive(const AData: ICommData);
  end;

implementation

uses
  System.SysUtils, System.UITypes, System.IOUtils, Winapi.Windows;

{$R *.dfm}

const
  PUBLIC_KEY_FILE_MAX_BYTES = 4096;

{作用：提交身份窗口操作。使用位置：界面动作。
 实现方法：复制公开数据并通过输出 PIN 交给宿主。写入时间：2026-12-02 00:59。}
procedure TIdentityFrame.Submit(AOperation: TIdentityOperation;
  const AIdentity: TPeerPublicIdentity; AReplace: Boolean; const AConfirmedKey: string;
  const AImportPeerId: string);
var
  ARequest: TIdentityPinData;
begin
  if not Assigned(OutputPin) then
    Exit;
  ARequest := TIdentityPinData.Create;
  ARequest.Operation := AOperation;
  ARequest.ImportPeerId := AImportPeerId;
  ARequest.Identity := AIdentity;
  ARequest.Replace := AReplace;
  ARequest.ConfirmedKey := AConfirmedKey;
  GenerateAction.Enabled := False;
  ImportAction.Enabled := False;
  ExportAction.Enabled := False;
  OutputPin.Receive(ARequest);
end;

{作用：刷新本机公开身份。使用位置：窗口打开时。
 实现方法：请求通讯所有者读取身份。写入时间：2026-12-02 00:59。}
procedure TIdentityFrame.RefreshIdentity(const AImportPeerId: string);
begin
  Submit(ioRead, Default(TPeerPublicIdentity), False, '', AImportPeerId);
end;

{作用：创建或更换本机密钥。使用位置：生成按钮。
 实现方法：换钥经明确确认后提交，首次创建直接提交。写入时间：2026-12-02 00:59。}
procedure TIdentityFrame.GenerateKey(ASender: TObject);
begin
  if FHasKey and (MessageDlg('更换密钥后，需要将新公钥发送给联系人。继续吗？',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  Submit(ioGenerate, Default(TPeerPublicIdentity), FHasKey);
end;

{作用：生成可识别的公钥文件名。使用位置：保存对话框。
 实现方法：清理名称中的非法字符，保留完整 GUID 和扩展名。写入时间：2026-12-11 23:32。}
function PublicKeyFileName(const AIdentity: TPeerPublicIdentity): string;
var
  AName: string;
  AChar: Char;
begin
  AName := Trim(AIdentity.Name);
  for AChar in TPath.GetInvalidFileNameChars do
    AName := StringReplace(AName, AChar, '_', [rfReplaceAll]);
  Result := Copy(GUIDToString(AIdentity.Id), 2, 36) + PEER_KEY_FILE_EXTENSION;
  if AName <> '' then
    Result := AName + '_' + Result;
end;

{作用：导出本机公钥。使用位置：导出按钮。
 实现方法：通过原身份 PIN 刷新当前设备身份后再选择文件。写入时间：2026-12-02 00:59。}
procedure TIdentityFrame.ExportKey(ASender: TObject);
begin
  if FHasKey then
  begin
    IdentityLabel.Caption := '正在读取本机设备身份';
    Submit(ioExport, Default(TPeerPublicIdentity));
  end;
end;

{作用：保存并反馈实际导出结果。使用位置：本机公开身份返回后。
 实现方法：按选定的绝对路径写入并回读核验，显式显示修改时间和设备标识。写入时间：2026-12-28 01:55。}
procedure TIdentityFrame.SavePublicKey(const AIdentity: TPeerPublicIdentity);
var
  APath, ATime: string;
begin
  SaveKey.FileName := PublicKeyFileName(AIdentity);
  if not SaveKey.Execute then
  begin
    IdentityLabel.Caption := '已取消导出';
    Exit;
  end;
  APath := ExpandFileName(SaveKey.FileName);
  try
    ATime := FormatDateTime('yyyy-mm-dd hh:nn:ss', AIdentity.SaveVerified(APath));
  except
    on AError: Exception do
    begin
      IdentityLabel.Caption := '公钥导出或核对失败';
      MessageDlg(IdentityLabel.Caption + sLineBreak + APath + sLineBreak + AError.Message, mtError, [mbOK], 0);
      Exit;
    end;
  end;
  IdentityLabel.Caption := '公钥已导出并核对 · 修改时间 ' + ATime;
  MessageDlg(IdentityLabel.Caption + sLineBreak + APath + sLineBreak +
    'PeerID  ' + GUIDToString(AIdentity.Id) + sLineBreak + '公钥指纹  ' + AIdentity.Fingerprint,
    mtInformation, [mbOK], 0);
end;

{作用：读取公钥文件。使用位置：导入按钮。
 实现方法：有界读取 UTF-8，解析后把公开记录交给通讯所有者。写入时间：2026-12-02 00:59。}
procedure TIdentityFrame.ImportKey(ASender: TObject);
begin
  ImportForPeer('');
end;

{作用：导入指定联系人的公钥。使用位置：身份页及联系人快捷入口。
 实现方法：按文件内容检查目标 GUID，通过原 PIN 提交换钥。写入时间：2026-12-11 23:32。}
procedure TIdentityFrame.ImportForPeer(const APeerId: string);
var
  AIdentity: TPeerPublicIdentity;
  AFile: TFileStream;
  ABytes: TBytes;
  AEncoding: TEncoding;
  AStart: Integer;
begin
  if not OpenKey.Execute then
    Exit;
  try
    AFile := TFileStream.Create(OpenKey.FileName, fmOpenRead or fmShareDenyWrite);
    try
      if (AFile.Size <= 0) or (AFile.Size > PUBLIC_KEY_FILE_MAX_BYTES) then
        raise EConvertError.Create('公钥文件大小无效');
      SetLength(ABytes, AFile.Size);
      AFile.ReadBuffer(ABytes[0], Length(ABytes));
    finally
      AFile.Free;
    end;
    AEncoding := TMBCSEncoding.Create(CP_UTF8, MB_ERR_INVALID_CHARS, 0);
    try
      AStart := 0;
      if (Length(ABytes) >= 3) and (ABytes[0] = $EF) and (ABytes[1] = $BB) and
        (ABytes[2] = $BF) then
        AStart := 3;
      AIdentity := TPeerPublicIdentity.Decode(
        AEncoding.GetString(ABytes, AStart, Length(ABytes) - AStart));
      if (APeerId <> '') and not SameText(APeerId, GUIDToString(AIdentity.Id)) then
        raise EConvertError.Create('公钥文件的 GUID 与所选联系人不一致，未导入');
      Submit(ioImport, AIdentity);
    finally
      AEncoding.Free;
    end;
  except
    on AError: Exception do
      IdentityLabel.Caption := AError.Message;
  end;
end;

{作用：应用身份操作结果。使用位置：主线程输入 PIN。
 实现方法：更新公开字段，公钥冲突时展示双指纹并等待确认。写入时间：2026-12-02 00:59。}
procedure TIdentityFrame.Receive(const AData: ICommData);
var
  AResult: TIdentityPinData;
begin
  AResult := AData as TIdentityPinData;
  GenerateAction.Enabled := True;
  ImportAction.Enabled := True;
  ExportAction.Enabled := FHasKey;
  if AResult.ErrorText <> '' then
  begin
    IdentityLabel.Caption := AResult.ErrorText;
    Exit;
  end;
  if AResult.Operation = ioImport then
  begin
    if not AResult.NeedsConfirmation then
      IdentityLabel.Caption := '已导入 ' + AResult.Identity.Name + ' 的公钥'
    else if MessageDlg('好友公钥已变更，请通过已信任的渠道核对。' + sLineBreak +
      GUIDToString(AResult.Identity.Id) + sLineBreak + '原指纹 ' + AResult.Previous.Fingerprint +
      sLineBreak + '新指纹 ' + AResult.Identity.Fingerprint + sLineBreak + '确认替换？',
      mtConfirmation, [mbYes, mbNo], 0) = mrYes then
      Submit(ioImport, AResult.Identity, False, AResult.Previous.KeyText);
    Exit;
  end;
  FIdentity := AResult.Identity;
  FHasKey := AResult.HasKey;
  GuidEdit.Text := GUIDToString(FIdentity.Id);
  NameEdit.Text := FIdentity.Name;
  if FHasKey then
  begin
    FingerprintEdit.Text := FIdentity.Fingerprint;
    IdentityLabel.Caption := '已保存身份密钥';
    GenerateAction.Caption := '更换密钥';
  end
  else
  begin
    FingerprintEdit.Text := '';
    IdentityLabel.Caption := '尚未创建身份密钥';
    GenerateAction.Caption := '生成密钥';
  end;
  ExportAction.Enabled := FHasKey;
  if (AResult.Operation = ioExport) and FHasKey and Showing then
    SavePublicKey(AResult.Identity)
  else if (AResult.ImportPeerId <> '') and Showing then
    ImportForPeer(AResult.ImportPeerId);
end;

end.
