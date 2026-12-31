unit P2P.FileTransferService;

interface

uses
  System.Classes, System.SysUtils, P2P.Comm.Intf, P2P.Connection.Intf, P2P.Session.Intf,
  P2P.FileCheckpoint, P2P.FileProtocol, P2P.FileReceiver, P2P.FileIo;

type
  TFileTransferService = class(TInterfacedObject, IFileSessionReceiver, IFileSessionOpenFailure)
  private
    FPeerId, FTransferId, FFolder, FJournal: string;
    FName, FDestination: string;
    FInteractive, FIncoming, FDeclined, FStarted, FReplyPending: Boolean;
    FReceiver: TFileReceiver;
    FIo: TFileIo;
    FDiskBusy, FUploadReply, FWaitResumeOffer: Boolean;
    FDiskError: string;
    FAbortPending, FNotifyAbort, FCompleting, FOfferSent: Boolean;
    FReceiveFinishing, FPeerAborted: Boolean;
    FReplyWaitAt, FReceiveWaitAt: UInt64;
    FWriteJobs: Integer;
    FReceiveBlocks: IInterfaceList;
    FReceiveHead: Integer;
    FReceiveBatchAt, FLastReceiveBlockAt: UInt64;
    FReceiveBusy: Boolean;
    FQueuedOffset: Int64;
    FReadOffset: Int64;
    FReadData: ICommData;
    FDurable: TFileCheckpoint;
    FSource: TFileStream;
    FState: TFileCheckpoint;
    FSendPin: ICommSender;
    FPool: ICommDataPool;
    FSessions: ISessionManager;
    FResumeOffset, FSentOffset, FSavedOffset: Int64;
    FOffered, FReady, FFinishing, FDone: Boolean;
    FSendWait: string;
    procedure FailSend(const AError: string; ANotifyPeer: Boolean = False);
    procedure StopReceive(const AId, AError: string; ANotifyPeer: Boolean);
    procedure ReceiveAbort;
    procedure CheckReplyTimeout;
    procedure CheckReceiveTimeout;
    function GetAwaitingResume: Boolean;
    procedure QueueUpload(const AData: ICommData);
    procedure ReplyToUpload;
    procedure FlushReceiveBatch;
    procedure ReleaseReceiveBatch(ACount: Integer);
    function ReadBlock(const AHeader: TFileBlockHeader): ICommData;
    function GetSavedBytes: Int64;
    function GetTotalBytes: Int64;
    procedure Report(const AText: string);
    function MakeData(const ATransferId: string; const AHeader; ASize: Integer;
      const ABody: TBytes): ICommData;
    function Submit(const ATransferId: string; const AHeader; ASize: Integer;
      const ABody: TBytes): Boolean;
    procedure ReceiveUpload(const AData: ICommData; const ABytes: TBytes);
    procedure ReceiveReply(const AData: ICommData; const ABytes: TBytes);
  protected
    function FileTick: UInt64; virtual;
  public
    constructor Create(const APeerId, AFolder: string);
    destructor Destroy; override;
    procedure Attach(const APin: ICommSender; const APool: ICommDataPool;
      const ASessions: ISessionManager);
    procedure BeginSend(const ASourcePath, AJournal: string; const AId: string = '');
    function Pump: Boolean;
    procedure EnableNamedOffer;
    function SendLogState(out ASubmitted, ASaved: Int64; out AWait: string): Boolean;
    property FileIo: TFileIo write FIo;
    procedure PrepareReceive(const ATransferId, ADestination: string;
      const AOffer: TFileOfferHeader; ARecoverCompleted, AAllowOverwrite: Boolean);
    procedure PrepareDecline(const AId: string);
    procedure FailReceive(const AId, AError: string);
    function PumpFailureNotice: Boolean;
    procedure ReplyToOffer;
    procedure Reject;
    property TransferId: string read FTransferId;
    property SavedBytes: Int64 read GetSavedBytes;
    property TotalBytes: Int64 read GetTotalBytes;
    property Started: Boolean read FStarted;
    property AwaitingResume: Boolean read GetAwaitingResume;
    property Declined: Boolean read FDeclined;
    procedure FilePeerChanged(const APeer: TConnectionPeer);
    procedure FileSessionOpenFailed(const APeerId, ATransferId: string;
      AReason: TFileSessionOpenFailure);
    function OpenFileSession(const APeerId, ATransferId: string): Boolean;
    procedure Receive(const AData: ICommData);
    property Done: Boolean read FDone;
  end;

implementation

uses
  System.IOUtils, System.Math, Winapi.Windows, P2P.Json;

const
  FILE_RECEIVE_BATCH_MIN_BLOCKS = 4;
  FILE_RECEIVE_BATCH_MAX_BLOCKS = 32;
  ReceiveBatchIdleMs = 350;
  ReceiveBatchMaxWaitMs = 1000;
  FILE_PROGRESS_TIMEOUT_MS = 120000;
  FILE_COMPLETE_TIMEOUT_MS = 300000;

{ Purpose: Set local transfer policy. Usage: The diagnostic creates one service.
  Method: Bind the role to one configured peer and an optional receive folder. }
constructor TFileTransferService.Create(const APeerId, AFolder: string);
begin
  inherited Create;
  if not ValidId(APeerId) then
    raise EArgumentException.Create('Invalid authorized peer ID');
  if (AFolder <> '') and not TDirectory.Exists(AFolder) then
    raise EArgumentException.Create('Receive directory does not exist');
  FPeerId := APeerId;
  FFolder := AFolder;
end;

{ Purpose: Release file state. Usage: Diagnostic shutdown.
  Method: Close the source stream and release the active receive record. }
destructor TFileTransferService.Destroy;
begin
  FSource.Free;
  FReceiver.Free;
  inherited Destroy;
end;

{ Purpose: Connect shared services. Usage: Application assembly and shutdown.
  Method: Bind the common session send pin and release references when detached. }
procedure TFileTransferService.Attach(const APin: ICommSender;
  const APool: ICommDataPool; const ASessions: ISessionManager);
begin
  FSendPin := APin;
  FPool := APool;
  FSessions := ASessions;
end;

{ Purpose: Load or create an outbound transfer. Usage: Start or restart sender.
  Method: Hash a stable source handle and restore the original transfer identity. }
procedure TFileTransferService.BeginSend(const ASourcePath, AJournal, AId: string);
var
  ADigest: TFileDigest;
  APeer: TGUID;
begin
  if FIncoming or (FFolder <> '') or (FSource <> nil) then
    raise EInvalidOpException.Create('Service is already configured for a transfer');
  FJournal := AJournal;
  FName := ExtractFileName(ASourcePath);
  FSource := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyWrite);
  ADigest := FileDigest(FSource);
  APeer := StringToGUID(FPeerId);
  if LoadFileCheckpoint(FJournal, FState) then
  begin
    if not CompareMem(@FState.PeerId, @APeer, SizeOf(APeer)) or
      (FState.FileSize <> FSource.Size) or not CompareMem(@FState.Digest, @ADigest, SizeOf(ADigest)) then
      raise EInOutError.Create('Source does not match the saved send transfer');
  end
  else
  begin
    if AId = '' then
      FState.TransferId := StringToGUID(NewId)
    else
      FState.TransferId := StringToGUID(AId);
    FState.PeerId := APeer;
    FState.FileSize := FSource.Size;
    FState.Digest := ADigest;
    SaveFileCheckpoint(FJournal, FState);
  end;
  FTransferId := GUIDToString(FState.TransferId);
  FDone := FState.Completed <> 0;
  if FDone then
    FreeAndNil(FSource);
  Report(Format('TRANSFER %s SIZE %d', [FTransferId, FState.FileSize]));
end;

{ Purpose: Send one file protocol message. Usage: Offer, block, progress or finish.
  Method: Check session credit, then submit the complete block on the shared pin. }
function TFileTransferService.Submit(const ATransferId: string; const AHeader;
  ASize: Integer; const ABody: TBytes): Boolean;
begin
  if not FSessions.CanQueueText(FPeerId, ATransferId, ASize + Length(ABody), True) then
    Exit(False);
  FSendPin.Send(MakeData(ATransferId, AHeader, ASize, ABody));
  Result := True;
end;

{ Purpose: Build a complete application frame. Usage: File worker or control sender.
  Method: Attach the header and payload to a pooled object without calling a Pin. }
function TFileTransferService.MakeData(const ATransferId: string; const AHeader;
  ASize: Integer; const ABody: TBytes): ICommData;
var
  AContext: TCommContext;
begin
  Result := FPool.Acquire;
  AContext := Default(TCommContext);
  AContext.PeerId := FPeerId;
  AContext.ChatId := ATransferId;
  AContext.IsFile := True;
  Result.Context := AContext;
  Result.RequiresStable := True;
  Result.SharePayload(ABody);
  Result.PushHeader(AHeader, ASize);
end;

{作用：读取文件任务使用的单调时钟。
 使用位置：发送方进度和完成等待。
 实现方法：使用系统计时，诊断可提供受控时间。
 写入时间：2026-12-17 18:00。}
function TFileTransferService.FileTick: UInt64;
begin
  Result := GetTickCount64;
end;

{作用：停止发送并记录首个错误。
 使用位置：远端终止或等待响应超时。
 实现方法：停止补料，在途读盘完成后再释放源流。
 写入时间：2026-12-17 18:00。}
procedure TFileTransferService.FailSend(const AError: string; ANotifyPeer: Boolean);
begin
  if FDiskError = '' then
  begin
    FDiskError := AError;
    FNotifyAbort := ANotifyPeer and FOfferSent;
    FAbortPending := FNotifyAbort;
  end;
  FReadData := nil;
  if not FDiskBusy then
    FreeAndNil(FSource);
end;

{作用：终止无法打开文件会话的发送任务。使用位置：通讯线程收到会话失败通知后。
 实现方法：核对仍有效的发送邀约，再按原因停止供料。写入时间：2026-12-18 01:42。}
procedure TFileTransferService.FileSessionOpenFailed(const APeerId, ATransferId: string;
  AReason: TFileSessionOpenFailure);
const
  ERRORS: array[TFileSessionOpenFailure] of string = (
    '对端拒绝建立文件传输会话', '对端在文件传输会话打开前关闭了会话', '等待对端打开文件传输会话超时');
begin
  if (APeerId = FPeerId) and (ATransferId = FTransferId) and
    FOffered and not (FIncoming or FDone or FDeclined) and Assigned(FSource) then
    FailSend(ERRORS[AReason]);
end;

{作用：判断已开始的发送任务是否在等待续传响应。
 使用位置：任务状态和超时原因。
 实现方法：检查发送端已接收过初始进度且当前连接尚未确认偏移。
 写入时间：2026-12-17 18:00。}
function TFileTransferService.GetAwaitingResume: Boolean;
begin
  Result := FStarted and not FIncoming and not FReady;
end;

{作用：限制已开始的发送任务等待远端的时间。
 使用位置：通讯线程调度发送之前。
 实现方法：在线时按远端持久化、续传或完成阶段检查单调时钟。
 写入时间：2026-12-17 18:00。}
procedure TFileTransferService.CheckReplyTimeout;
var
  ANow, AWait: UInt64;
begin
  if not FStarted or FDone or FDeclined or FCompleting or not Assigned(FSource) then
    Exit;
  if not FSessions.IsOnline(FPeerId) then
  begin
    FReplyWaitAt := 0;
    Exit;
  end;

  ANow := FileTick;
  if FReplyWaitAt = 0 then
    FReplyWaitAt := ANow;
  AWait := ANow - FReplyWaitAt;
  if FFinishing then
  begin
    if AWait >= FILE_COMPLETE_TIMEOUT_MS then
      FailSend('等待对端确认文件完成超时', True);
  end
  else if AWait >= FILE_PROGRESS_TIMEOUT_MS then
  begin
    if AwaitingResume then
      FailSend('等待对端恢复文件传输超时', True)
    else
      FailSend('长时间未收到对端落盘进度', True);
  end;
end;

{作用：限制接收端在线等待对方的时间。使用位置：文件任务轮询。
 实现方法：暂停离线和本端作业期间的计时，按当前协议阶段报告错误。
 写入时间：2026-12-18 12:00。}
procedure TFileTransferService.CheckReceiveTimeout;
var
  ANow: UInt64;
begin
  if not FStarted or FDone or (FDurable.Completed <> 0) then
    Exit;
  if not FSessions.IsOnline(FPeerId) or (FWriteJobs <> 0) or FReplyPending then
  begin
    FReceiveWaitAt := 0;
    Exit;
  end;
  ANow := FileTick;
  if FReceiveWaitAt = 0 then
  begin
    if FUploadReply then
      Exit;
    FReceiveWaitAt := ANow;
  end;
  if ANow - FReceiveWaitAt < FILE_PROGRESS_TIMEOUT_MS then
    Exit;
  if FWaitResumeOffer then
    FailReceive(FTransferId, '等待发送端恢复文件传输超时')
  else if FDurable.Saved = FDurable.FileSize then
    FailReceive(FTransferId, '等待发送端结束文件传输超时')
  else
    FailReceive(FTransferId, '长时间未收到发送端文件数据');
end;

{ Purpose: Advance an outgoing transfer. Usage: Diagnostic event loop.
  Method: Refill the local session queue and finish after all bytes are durable. }
function TFileTransferService.Pump: Boolean;
var
  AOffer: TFileOfferHeader;
  AHeader: TFileBlockHeader;
  AData: ICommData;
  AFinish: Byte;
  AName: TBytes;
begin
  Result := False;
  FSendWait := '';
  if FDiskError = '' then
  begin
    if FIncoming then
      CheckReceiveTimeout
    else
      CheckReplyTimeout;
  end;
  if FDiskError <> '' then
    raise EInOutError.Create(FDiskError);
  if FDiskBusy then
  begin
    FSendWait := 'read-pending';
    Exit;
  end;
  if FReceiveBlocks <> nil then
    FlushReceiveBatch;
  if not FWaitResumeOffer then
  begin
    if FUploadReply then
      ReplyToUpload;
    if FReplyPending then
      ReplyToOffer;
  end;
  if FDone or FDeclined or (FSource = nil) then
    Exit;
  if not FSessions.IsOnline(FPeerId) then
    Exit;
  if not FOffered then
  begin
    AOffer.Kind := FileOffer;
    AOffer.FileSize := FState.FileSize;
    AOffer.Digest := FState.Digest;
    if FInteractive then
    begin
      AOffer.Kind := FileNamedOffer;
      AName := TEncoding.UTF8.GetBytes(FName);
      if (Length(AName) = 0) or (Length(AName) > 1024) then
        raise EArgumentException.Create('File display name is too long');
    end;
    FOffered := Submit(FTransferId, AOffer, SizeOf(AOffer), AName);
    if FOffered then
      FOfferSent := True;
    Exit;
  end;
  if not FReady then
    Exit;
  if FSentOffset = FState.FileSize then
  begin
    FSendWait := 'final-file-progress';
    if not FFinishing and (FSavedOffset = FState.FileSize) then
    begin
      AFinish := FileFinish;
      FFinishing := Submit(FTransferId, AFinish, SizeOf(AFinish), nil);
      if FFinishing then
        FReplyWaitAt := FileTick;
    end;
    Exit;
  end;
  AHeader.Kind := FileBlock;
  AHeader.Offset := FSentOffset;
  AHeader.Count := Min(Int64(FileBlockSize), FState.FileSize - FSentOffset);
  if not FSessions.CanQueueText(FPeerId, FTransferId, SizeOf(AHeader) + Integer(AHeader.Count), True) then
  begin
    FSendWait := 'session-send-queue';
    Exit;
  end;
  AData := ReadBlock(AHeader);
  if AData = nil then
  begin
    if FDiskBusy then
      FSendWait := 'read-pending'
    else
      FSendWait := 'read-not-queued';
    Exit;
  end;
  FSendPin.Send(AData);
  FReadData := nil;
  Inc(FSentOffset, AHeader.Count);
  Result := True;
  Report(Format('BLOCK %d %d', [AHeader.Offset, AHeader.Count]));
end;

{ Purpose: Expose the outbound file state. Usage: Optional anomaly capture.
  Method: Report owner-thread offsets and the most recent wait condition. }
function TFileTransferService.SendLogState(out ASubmitted, ASaved: Int64;
  out AWait: string): Boolean;
begin
  ASubmitted := FSentOffset;
  ASaved := FSavedOffset;
  AWait := FSendWait;
  Result := (FSource <> nil) and FReady and not FDone and not FDeclined and
    (FSavedOffset < FState.FileSize);
end;

{ Purpose: Invalidate volatile progress. Usage: The session manager ends a peer epoch.
  Method: Reset the sender handshake so the next connection obtains the durable offset. }
procedure TFileTransferService.FilePeerChanged(const APeer: TConnectionPeer);
begin
  if (APeer.Id <> FPeerId) or APeer.Online then
    Exit;
  if FIncoming and (FIo <> nil) then
  begin
    FWaitResumeOffer := True;
    FUploadReply := False;
    FReplyPending := False;
  end;
  if FNotifyAbort then
    FAbortPending := True;
  FReplyWaitAt := 0;
  FReceiveWaitAt := 0;
  FOffered := False;
  FReady := False;
  FFinishing := False;
  FReadData := nil;
end;

{ Purpose: Authorize a remote file session. Usage: The session manager receives OPEN.
  Method: Match the configured peer and restrict this diagnostic to one receive transfer. }
function TFileTransferService.OpenFileSession(const APeerId, ATransferId: string): Boolean;
begin
  Result := (APeerId = FPeerId) and ValidId(ATransferId) and
    (((FFolder <> '') and (FTransferId = '')) or (FTransferId = ATransferId));
end;

{ Purpose: Handle authorized upload data. Usage: Stable delivers a file message.
  Method: Persist each block before reporting the new durable offset to the sender. }
procedure TFileTransferService.ReceiveUpload(const AData: ICommData; const ABytes: TBytes);
var
  AOffer: TFileOfferHeader;
  ABlock: TFileBlockHeader;
  AProgress: TFileProgressHeader;
  AComplete: Byte;
  ATransferId, AName: string;
begin
  ATransferId := AData.Context.ChatId;
  if FDiskError <> '' then
  begin
    AData.DeliveryAccepted := True;
    Exit;
  end;
  case ABytes[0] of
    FileAbort:
      begin
        if (Length(ABytes) = 1) and (ATransferId = FTransferId) then
        begin
          ReceiveAbort;
          AData.DeliveryAccepted := True;
        end;
        Exit;
      end;
    FileOffer, FileNamedOffer:
      begin
        if not (ReadFileOffer(ABytes, AOffer) or ReadNamedFileOffer(ABytes, AOffer, AName)) then
          Exit;
        if FReceiver <> nil then
        begin
          if (FReceiver.State.FileSize <> AOffer.FileSize) or
            not CompareMem(@FState.Digest, @AOffer.Digest, SizeOf(AOffer.Digest)) then
            Exit;
        end
        else
        begin
          FReceiver := TFileReceiver.Create(FFolder, ATransferId, FPeerId, AOffer);
          FState := FReceiver.State;
        end;
        FTransferId := ATransferId;
        FIncoming := True;
        FStarted := True;
      end;
    FileBlock:
      begin
        if (FReceiver = nil) or (ATransferId <> FTransferId) or
          not ReadFileBlock(ABytes, ABlock) then
          Exit;
        if ABlock.Offset >= FReceiver.State.Saved then
          FReceiveWaitAt := 0;
        FReceiver.WriteBlock(ABlock, ABytes);
      end;
    FileFinish:
      begin
        if (Length(ABytes) <> 1) or (FReceiver = nil) or (ATransferId <> FTransferId) then
          Exit;
        FReceiver.Finish;
      end;
  else
    Exit;
  end;
  FDurable := FReceiver.State;
  if FDurable.Completed <> 0 then
  begin
    AComplete := FileComplete;
    AData.DeliveryAccepted := Submit(FTransferId, AComplete, SizeOf(AComplete), nil);
    if AData.DeliveryAccepted and not FDone then
    begin
      Report('RECEIVED ' + FReceiver.FinalPath);
      FDone := True;
    end;
  end
  else
  begin
    AProgress.Kind := FileProgress;
    AProgress.Offset := FReceiver.State.Saved;
    AData.DeliveryAccepted := Submit(FTransferId, AProgress, SizeOf(AProgress), nil);
    if AData.DeliveryAccepted then
      Report(Format('SAVED %d', [AProgress.Offset]));
  end;
end;

{ Purpose: Apply the remote file checkpoint. Usage: The sender receives a reply.
  Method: Apply cumulative confirmation within the submitted range and persist completion. }
procedure TFileTransferService.ReceiveReply(const AData: ICommData; const ABytes: TBytes);
var
  AProgress: TFileProgressHeader;
  AState: TFileCheckpoint;
begin
  if AData.Context.ChatId <> FTransferId then
    Exit;
  if FDone or FDeclined or (FDiskError <> '') then
  begin
    AData.DeliveryAccepted := True;
    Exit;
  end;
  if (Length(ABytes) = 1) and (ABytes[0] = FileAbort) then
  begin
    if not FCompleting and Assigned(FSource) then
      FailSend('对端终止了文件传输');
    AData.DeliveryAccepted := True;
    Exit;
  end;
  if not FOffered then
    Exit;
  if (Length(ABytes) = 1) and (ABytes[0] = FileComplete) then
  begin
    if FDiskBusy or (FReady and not FFinishing) then
      Exit;
    if FIo <> nil then
    begin
      AState := FState;
      AState.Saved := AState.FileSize;
      AState.Completed := 1;
      FDiskBusy := FIo.Submit(
        procedure
        begin
          SaveFileCheckpoint(FJournal, AState);
          FreeAndNil(FSource);
        end,
        procedure(const AError: string)
        begin
          FDiskBusy := False;
          FCompleting := False;
          if AError <> '' then
            FailSend(AError);
          if AError = '' then
          begin
            FState := AState;
            FDone := True;
          end;
        end);
      FCompleting := FDiskBusy;
      AData.DeliveryAccepted := FDiskBusy;
      Exit;
    end;
    FState.Saved := FState.FileSize;
    FState.Completed := 1;
    SaveFileCheckpoint(FJournal, FState);
    FDone := True;
    FreeAndNil(FSource);
    AData.DeliveryAccepted := True;
    Report('COMPLETE ' + FTransferId);
    Exit;
  end;
  if (Length(ABytes) = 1) and (ABytes[0] = FileDecline) then
  begin
    AData.DeliveryAccepted := True;
    if FStarted or FDiskBusy then
      Exit;
    FDeclined := True;
    FreeAndNil(FSource);
    Exit;
  end;
  if not ReadFileProgress(ABytes, AProgress) or (AProgress.Offset > FState.FileSize) then
    Exit;
  if not FReady then
  begin
    FResumeOffset := AProgress.Offset;
    FSentOffset := AProgress.Offset;
    FSavedOffset := AProgress.Offset;
    FStarted := True;
    FReady := True;
    FReplyWaitAt := FileTick;
  end
  else if AProgress.Offset > FSavedOffset then
  begin
    if (AProgress.Offset > FSentOffset) or
      ((AProgress.Offset <> FState.FileSize) and
      ((AProgress.Offset - FResumeOffset) mod FileBlockSize <> 0)) then
      Exit;
    FSavedOffset := AProgress.Offset;
    FReplyWaitAt := FileTick;
  end;
  AData.DeliveryAccepted := True;
end;

{ Purpose: Route file messages by local role. Usage: File receive pin.
  Method: Deliver only nonempty messages for the authorized peer and transfer. }
procedure TFileTransferService.Receive(const AData: ICommData);
var
  ABytes: TBytes;
begin
  if not OpenFileSession(AData.Context.PeerId, AData.Context.ChatId) then
    Exit;
  if AData.PayloadSize = 0 then
    Exit;
  if FIncoming and (FIo <> nil) then
  begin
    QueueUpload(AData);
    Exit;
  end;
  ABytes := AData.CopyPayload;
  if FIncoming or (FFolder <> '') then
    ReceiveUpload(AData, ABytes)
  else
    ReceiveReply(AData, ABytes);
end;

{ Purpose: Enable interactive metadata. Usage: The transfer manager creates a task.
  Method: Include the display name and suppress diagnostic console output. }
procedure TFileTransferService.EnableNamedOffer;
begin
  FInteractive := True;
end;

{ Purpose: Open an accepted destination. Usage: After local user approval.
  Method: Reuse the durable receiver with the explicit local path. }
procedure TFileTransferService.PrepareReceive(const ATransferId, ADestination: string;
  const AOffer: TFileOfferHeader; ARecoverCompleted, AAllowOverwrite: Boolean);
begin
  FInteractive := True;
  FIncoming := True;
  FTransferId := ATransferId;
  FDestination := ADestination;
  FReceiver := TFileReceiver.Create('', FTransferId, FPeerId, AOffer, FDestination,
    ARecoverCompleted, AAllowOverwrite);
  FState := FReceiver.State;
  FDurable := FState;
  FQueuedOffset := FDurable.Saved;
  FDone := FState.Completed <> 0;
  FWaitResumeOffer := ARecoverCompleted;
  FStarted := True;
end;

{ Purpose: Set a rejected transfer identity. Usage: A local invitation is declined.
  Method: Keep only metadata required to return the reliable reply. }
procedure TFileTransferService.PrepareDecline(const AId: string);
begin
  FTransferId := AId;
end;

{作用：记录已批准的接收任务失败。
 使用位置：接收初始化、写入及收尾的磁盘回调。
 实现方法：保留首个错误，停止回报进度，登记可靠终止通知。
 写入时间：2026-12-17 18:00。}
procedure TFileTransferService.FailReceive(const AId, AError: string);
begin
  StopReceive(AId, AError, not FPeerAborted);
end;

{作用：结束接收并停止供给磁盘队列。使用位置：本机失败或收到远端中止。
 实现方法：丢弃未提交的缓冲，保留在途作业，等待回调释放接收对象。
 写入时间：2026-12-18 12:00。}
procedure TFileTransferService.StopReceive(const AId, AError: string; ANotifyPeer: Boolean);
begin
  if FDiskError <> '' then
    Exit;
  FIncoming := True;
  FTransferId := AId;
  FDiskError := AError;
  FUploadReply := False;
  FReplyPending := False;
  FNotifyAbort := ANotifyPeer;
  FAbortPending := ANotifyPeer;
  if Assigned(FReceiveBlocks) then
  begin
    Dec(FWriteJobs, FReceiveBlocks.Count - FReceiveHead);
    FReceiveBlocks := nil;
    FReceiveHead := 0;
  end;
  if FWriteJobs = 0 then
    FreeAndNil(FReceiver);
end;

{作用：认领发送端的中止。使用位置：接收侧文件报文分派。
 实现方法：成品已发布时保留完成状态，发布在途时由其结果收尾。
 写入时间：2026-12-18 12:00。}
procedure TFileTransferService.ReceiveAbort;
begin
  if FDurable.Completed <> 0 then
    FDone := True;
  if FDone then
    Exit;
  FPeerAborted := True;
  if not FReceiveFinishing then
    StopReceive(FTransferId, '发送端终止了文件传输', False);
end;

{作用：投递接收失败的终止通知。
 使用位置：通讯线程，即使本地任务已经失败。
 实现方法：使用原文件会话，离线或队列满时保留待发标记。
 写入时间：2026-12-17 18:00。}
function TFileTransferService.PumpFailureNotice: Boolean;
var
  AKind: Byte;
begin
  Result := False;
  if not FAbortPending or not FSessions.IsOnline(FPeerId) then
    Exit;
  AKind := FileAbort;
  Result := Submit(FTransferId, AKind, SizeOf(AKind), nil);
  if Result then
    FAbortPending := False;
end;

{ Purpose: Notify the sender after user approval. Usage: The receiver saved its path.
  Method: Queue the durable offset, retrying from Pump if session credit is full. }
procedure TFileTransferService.ReplyToOffer;
var
  AProgress: TFileProgressHeader;
begin
  AProgress.Kind := FileProgress;
  AProgress.Offset := GetSavedBytes;
  if not FWaitResumeOffer then
    FReplyPending := not Submit(FTransferId, AProgress, SizeOf(AProgress), nil);
end;

{ Purpose: Reply to a declined offer. Usage: A user declines a pending task.
  Method: Send only a control byte on the existing transfer session. }
procedure TFileTransferService.Reject;
var
  AKind: Byte;
begin
  AKind := FileDecline;
  FDeclined := Submit(FTransferId, AKind, SizeOf(AKind), nil);
end;

{ Purpose: Read the durable position. Usage: A transfer snapshot.
  Method: Use local disk progress on receive and remote progress on send. }
function TFileTransferService.GetSavedBytes: Int64;
begin
  if FIncoming and (FIo <> nil) then
    Exit(FDurable.Saved);
  if FReceiver <> nil then
    Exit(FReceiver.State.Saved);
  if FDone then
    Exit(FState.FileSize);
  Result := FSavedOffset;
end;

{ Purpose: Read the advertised length. Usage: A transfer snapshot.
  Method: Use the metadata verified at the start of the task. }
function TFileTransferService.GetTotalBytes: Int64;
begin
  Result := FState.FileSize;
end;

{ Purpose: Report CLI progress. Usage: Existing diagnostic mode.
  Method: Emit text only when running without the interactive manager. }
procedure TFileTransferService.Report(const AText: string);
begin
  if not FInteractive then
    Writeln(AText);
end;

{ Purpose: Get the next source block. Usage: File sender pump.
  Method: Retain one read result per task until the session accepts it. }
function TFileTransferService.ReadBlock(const AHeader: TFileBlockHeader): ICommData;
var
  ABlock: TFileBlockHeader;
  ABytes: TBytes;
begin
  if FIo = nil then
  begin
    SetLength(ABytes, AHeader.Count);
    FSource.Position := AHeader.Offset;
    FSource.ReadBuffer(ABytes[0], Length(ABytes));
    Exit(MakeData(FTransferId, AHeader, SizeOf(AHeader), ABytes));
  end;
  if (FReadData <> nil) and (FReadOffset = AHeader.Offset) then
    Exit(FReadData);
  FReadData := nil;
  ABlock := AHeader;
  FDiskBusy := FIo.Submit(
    procedure
    var
      ARead: TBytes;
    begin
      SetLength(ARead, ABlock.Count);
      FIo.MarkStage('source-read');
      FSource.Position := ABlock.Offset;
      FSource.ReadBuffer(ARead[0], Length(ARead));
      FIo.MarkStage('source-buffer');
      FIo.BufferBlock(MakeData(FTransferId, ABlock, SizeOf(ABlock), ARead));
    end,
    procedure(const AError: string)
    begin
      FDiskBusy := False;
      FReadData := FIo.TakeBlock(FTransferId);
      if (AError <> '') or (FDiskError <> '') then
        FailSend(AError, True)
      else
        FReadOffset := ABlock.Offset;
    end, 'read', FPeerId, FTransferId, ABlock.Offset);
  Result := nil;
end;

{ Purpose: Schedule a validated upload operation. Usage: File receive pin.
  Method: Accept Stable delivery once admitted and send file progress only after I/O. }
procedure TFileTransferService.QueueUpload(const AData: ICommData);
var
  AOffer: TFileOfferHeader;
  ABlock: TFileBlockHeader;
  AName: string;
  AKind: Byte;
  AState: TFileCheckpoint;
  ABlockEnd: Int64;
  ABytes: TBytes;
  AOffset, ACount: Integer;
begin
  if FDiskError <> '' then
  begin
    AData.DeliveryAccepted := True;
    Exit;
  end;
  AData.BorrowPayload(ABytes, AOffset, ACount);
  AKind := ABytes[AOffset];
  case AKind of
    FileAbort:
      begin
        if ACount = 1 then
        begin
          ReceiveAbort;
          AData.DeliveryAccepted := True;
        end;
        Exit;
      end;
    FileOffer, FileNamedOffer:
      begin
        ABytes := Copy(ABytes, AOffset, ACount);
        if not (ReadFileOffer(ABytes, AOffer) or ReadNamedFileOffer(ABytes, AOffer, AName)) then
          Exit;
        if FWriteJobs <> 0 then
          Exit;
        if (FDurable.FileSize <> AOffer.FileSize) or
          not CompareMem(@FDurable.Digest, @AOffer.Digest, SizeOf(AOffer.Digest)) then
          Exit;
        if FWaitResumeOffer then
          FReceiveWaitAt := 0;
        FWaitResumeOffer := False;
        FUploadReply := True;
        ReplyToUpload;
        AData.DeliveryAccepted := True;
        Exit;
      end;
    FileBlock:
      begin
        if FWaitResumeOffer or not ReadFileBlock(ABytes, AOffset, ACount, ABlock) or
          (ABlock.Offset > FDurable.FileSize) or
          (ABlock.Count > FDurable.FileSize - ABlock.Offset) then
          Exit;
        ABlockEnd := ABlock.Offset + ABlock.Count;
        if ABlockEnd <= FDurable.Saved then
        begin
          FUploadReply := True;
          AData.DeliveryAccepted := True;
          Exit;
        end;
        if ABlock.Offset <> FQueuedOffset then
          Exit;
        if FReceiveBlocks = nil then
          FReceiveBlocks := TInterfaceList.Create;
        FReceiveBlocks.Add(AData);
        FReceiveWaitAt := 0;
        FLastReceiveBlockAt := GetTickCount64;
        if FReceiveBlocks.Count = 1 then
          FReceiveBatchAt := FLastReceiveBlockAt;
        Inc(FWriteJobs);
        FQueuedOffset := ABlockEnd;
        AData.DeliveryAccepted := True;
        FlushReceiveBatch;
        Exit;
      end;
    FileFinish:
      begin
        if FWaitResumeOffer or (ACount <> 1) or (FWriteJobs <> 0) or
          (FDurable.Saved <> FDurable.FileSize) then
          Exit;
        if FDurable.Completed <> 0 then
        begin
          FUploadReply := True;
          AData.DeliveryAccepted := True;
          Exit;
        end;
        ABlockEnd := FQueuedOffset;
      end;
  else
    Exit;
  end;
  AData.DeliveryAccepted := FIo.Submit(
    procedure
    begin
      FReceiver.Finish(FIo.MarkStage);
      AState := FReceiver.State;
    end,
    procedure(const AError: string)
    begin
      Dec(FWriteJobs);
      FReceiveFinishing := False;
      if FDiskError <> '' then
        Exit;
      if AError <> '' then
      begin
        FailReceive(FTransferId, AError);
        Exit;
      end;
      FDurable := AState;
      FUploadReply := True;
    end, 'receive', FPeerId, FTransferId, ABlockEnd);
  if AData.DeliveryAccepted then
  begin
    FReceiveFinishing := True;
    Inc(FWriteJobs);
    FQueuedOffset := ABlockEnd;
  end;
end;

{ Purpose: Persist a contiguous receive batch. Usage: Block admission and file pump.
  Method: Submit one batch per task and publish only its committed offset. }
procedure TFileTransferService.FlushReceiveBatch;
var
  ABlocks: IInterfaceList;
  ACount, AIndex: Integer;
  AState: TFileCheckpoint;
  ANow: UInt64;
begin
  if FReceiveBusy or (FReceiveBlocks = nil) then
    Exit;
  ACount := Min(FReceiveBlocks.Count - FReceiveHead, FILE_RECEIVE_BATCH_MAX_BLOCKS);
  ANow := GetTickCount64;
  if (ACount < FILE_RECEIVE_BATCH_MIN_BLOCKS) and (FQueuedOffset < FDurable.FileSize) and
    (ANow - FLastReceiveBlockAt < ReceiveBatchIdleMs) and
    (ANow - FReceiveBatchAt < ReceiveBatchMaxWaitMs) then
    Exit;
  if (FReceiveHead = 0) and (ACount = FReceiveBlocks.Count) then
    ABlocks := FReceiveBlocks
  else
  begin
    ABlocks := TInterfaceList.Create;
    for AIndex := 0 to ACount - 1 do
      ABlocks.Add(FReceiveBlocks[FReceiveHead + AIndex]);
  end;
  FReceiveBusy := FIo.Submit(
    procedure
    begin
      FReceiver.WriteQueuedBlocks(ABlocks, FIo.MarkStage);
      AState := FReceiver.State;
    end,
    procedure(const AError: string)
    begin
      FReceiveBusy := False;
      Dec(FWriteJobs, ACount);
      if AError = '' then
        FDurable := AState;
      if FDiskError <> '' then
      begin
        FreeAndNil(FReceiver);
        Exit;
      end;
      if AError <> '' then
      begin
        FailReceive(FTransferId, AError);
        Exit;
      end;
      FReceiveWaitAt := 0;
      FUploadReply := True;
    end, 'receive-batch', FPeerId, FTransferId, FQueuedOffset);
  if FReceiveBusy then
    ReleaseReceiveBatch(ACount);
end;

{ Purpose: Advance the queue head. Usage: A write batch was admitted.
  Method: Release consumed references and compact the list after a large prefix drains. }
procedure TFileTransferService.ReleaseReceiveBatch(ACount: Integer);
var
  AIndex: Integer;
  ARemaining: IInterfaceList;
begin
  if FReceiveHead + ACount = FReceiveBlocks.Count then
  begin
    FReceiveBlocks := nil;
    FReceiveHead := 0;
    Exit;
  end;
  for AIndex := FReceiveHead to FReceiveHead + ACount - 1 do
    FReceiveBlocks[AIndex] := nil;
  Inc(FReceiveHead, ACount);
  if (FReceiveHead < 256) or (FReceiveHead < FReceiveBlocks.Count div 2) then
    Exit;
  ARemaining := TInterfaceList.Create;
  ARemaining.Capacity := FReceiveBlocks.Count - FReceiveHead;
  for AIndex := FReceiveHead to FReceiveBlocks.Count - 1 do
    ARemaining.Add(FReceiveBlocks[AIndex]);
  FReceiveBlocks := ARemaining;
  FReceiveHead := 0;
end;

{ Purpose: Advertise disk completion. Usage: Communications owner after a file job.
  Method: Send the latest durable checkpoint when the session has credit. }
procedure TFileTransferService.ReplyToUpload;
var
  AComplete: Byte;
  AProgress: TFileProgressHeader;
begin
  if FDurable.Completed <> 0 then
  begin
    AComplete := FileComplete;
    FUploadReply := not Submit(FTransferId, AComplete, SizeOf(AComplete), nil);
    FDone := FDone or not FUploadReply;
  end
  else
  begin
    AProgress.Kind := FileProgress;
    AProgress.Offset := FDurable.Saved;
    FUploadReply := not Submit(FTransferId, AProgress, SizeOf(AProgress), nil);
  end;
end;

end.
