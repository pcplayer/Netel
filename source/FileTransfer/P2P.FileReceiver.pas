unit P2P.FileReceiver;

interface

uses
  System.SysUtils, System.Classes, P2P.Comm.Intf, P2P.FileCheckpoint, P2P.FileProtocol;

type
  TFileIoStageEvent = procedure(const AStage: string) of object;

  TReceiveBlock = record
    Header: TFileBlockHeader;
    Bytes: TBytes;
    Offset, Count: Integer;
  end;

  TFileReceiver = class
  private
    FCheckpointPath, FPartialPath, FFinalPath: string;
    FState: TFileCheckpoint;
    FAllowOverwrite: Boolean;
    procedure VerifyFinal;
    procedure MarkCompleted;
  public
    constructor Create(const AFolder, ATransferId, APeerId: string;
      const AOffer: TFileOfferHeader; const ADestination: string = '';
      ARecoverCompleted: Boolean = True; AAllowOverwrite: Boolean = False);
    procedure WriteBlock(const AHeader: TFileBlockHeader; const ABytes: TBytes;
      AStage: TFileIoStageEvent = nil);
    procedure WriteBlocks(const ABlocks: TArray<TReceiveBlock>;
      AStage: TFileIoStageEvent = nil);
    procedure WriteQueuedBlocks(const ABlocks: IInterfaceList; AStage: TFileIoStageEvent);
    procedure Finish(AStage: TFileIoStageEvent = nil);
    property State: TFileCheckpoint read FState;
    property FinalPath: string read FFinalPath;
  end;

implementation

uses
  System.IOUtils, Winapi.Windows, P2P.Json;

{ Purpose: Restore or initialize an accepted receive transfer. Usage: A valid OFFER.
  Method: Bind the durable offset to the peer, transfer ID, size and digest. }
constructor TFileReceiver.Create(const AFolder, ATransferId, APeerId: string;
  const AOffer: TFileOfferHeader; const ADestination: string;
  ARecoverCompleted, AAllowOverwrite: Boolean);
var
  AId, APeer: TGUID;
  AStream: TFileStream;
begin
  inherited Create;
  FAllowOverwrite := AAllowOverwrite;
  if not ValidId(ATransferId) or not ValidId(APeerId) then
    raise EArgumentException.Create('Invalid transfer or peer ID');
  AId := StringToGUID(ATransferId);
  APeer := StringToGUID(APeerId);
  if ADestination <> '' then
    FFinalPath := ADestination
  else
    FFinalPath := TPath.Combine(AFolder, ATransferId + '.bin');
  FPartialPath := FFinalPath + '.part';
  FCheckpointPath := FFinalPath + '.checkpoint';
  if LoadFileCheckpoint(FCheckpointPath, FState) then
  begin
    if not CompareMem(@FState.TransferId, @AId, SizeOf(AId)) or
      not CompareMem(@FState.PeerId, @APeer, SizeOf(APeer)) or
      (FState.FileSize <> AOffer.FileSize) or
      not CompareMem(@FState.Digest, @AOffer.Digest, SizeOf(AOffer.Digest)) then
      raise EInOutError.Create('Offer does not match the saved transfer');
    if FState.Completed <> 0 then
    begin
      VerifyFinal;
      MarkCompleted;
    end
    else if TFile.Exists(FPartialPath) then
    begin
      AStream := TFileStream.Create(FPartialPath, fmOpenRead or fmShareDenyWrite);
      try
        if AStream.Size < FState.Saved then
          raise EInOutError.Create('Partial file is shorter than its checkpoint');
      finally
        AStream.Free;
      end;
    end
    else if (FState.Saved = FState.FileSize) and TFile.Exists(FFinalPath) then
    begin
      VerifyFinal;
      MarkCompleted;
    end
    else if FState.Saved <> 0 then
      raise EInOutError.Create('Partial file is missing');
  end
  else
  begin
    FState.TransferId := AId;
    FState.PeerId := APeer;
    FState.FileSize := AOffer.FileSize;
    FState.Digest := AOffer.Digest;
    if TFile.Exists(FFinalPath) and not TFile.Exists(FPartialPath) and ARecoverCompleted then
    begin
      VerifyFinal;
      MarkCompleted;
    end
    else
    begin
      if (TFile.Exists(FFinalPath) and not FAllowOverwrite) or TFile.Exists(FPartialPath) then
        raise EInOutError.Create('Receive path already exists');
      SaveFileCheckpoint(FCheckpointPath, FState);
    end;
  end;
  if (FState.Completed = 0) and not TFile.Exists(FPartialPath) then
  begin
    AStream := TFileStream.Create(FPartialPath, fmCreate or fmShareExclusive);
    AStream.Free;
  end;
end;

{ Purpose: Verify a completed path. Usage: Restore after an interrupted final rename.
  Method: Require both the advertised length and digest. }
procedure TFileReceiver.VerifyFinal;
var
  AStream: TFileStream;
  ADigest: TFileDigest;
begin
  AStream := TFileStream.Create(FFinalPath, fmOpenRead or fmShareDenyWrite);
  try
    ADigest := FileDigest(AStream);
    if (AStream.Size <> FState.FileSize) or
      not CompareMem(@ADigest, @FState.Digest, SizeOf(ADigest)) then
      raise EInOutError.Create('Completed file does not match the offer');
  finally
    AStream.Free;
  end;
end;

{ Purpose: Commit one block. Usage: Synchronous receive and diagnostics.
  Method: Reuse the durable batch writer. }
procedure TFileReceiver.WriteBlock(const AHeader: TFileBlockHeader; const ABytes: TBytes;
  AStage: TFileIoStageEvent);
var
  ABlock: TReceiveBlock;
begin
  ABlock.Header := AHeader;
  ABlock.Bytes := ABytes;
  ABlock.Offset := 0;
  ABlock.Count := Length(ABytes);
  WriteBlocks([ABlock], AStage);
end;

{ Purpose: Write data borrowed from queued interfaces. Usage: Receive I/O thread.
  Method: Hold the batch references while using the original byte ranges. }
procedure TFileReceiver.WriteQueuedBlocks(const ABlocks: IInterfaceList; AStage: TFileIoStageEvent);
var
  AViews: TArray<TReceiveBlock>;
  AData: ICommData;
  AIndex: Integer;
begin
  SetLength(AViews, ABlocks.Count);
  for AIndex := 0 to High(AViews) do
  begin
    AData := ABlocks[AIndex] as ICommData;
    with AViews[AIndex] do
    begin
      AData.BorrowPayload(Bytes, Offset, Count);
      if not ReadFileBlock(Bytes, Offset, Count, Header) then
        raise EInOutError.Create('Invalid queued file block');
    end;
  end;
  WriteBlocks(AViews, AStage);
end;

{ Purpose: Commit contiguous blocks. Usage: An accepted file session.
  Method: Skip durable duplicates and flush file contents before advancing the checkpoint. }
procedure TFileReceiver.WriteBlocks(const ABlocks: TArray<TReceiveBlock>;
  AStage: TFileIoStageEvent);
var
  AStream: TFileStream;
  AState: TFileCheckpoint;
  ABlock: TReceiveBlock;
begin
  AState := FState;
  for ABlock in ABlocks do
  begin
    if (ABlock.Header.Offset < 0) or (ABlock.Header.Offset > AState.FileSize) or
      (ABlock.Header.Count > AState.FileSize - ABlock.Header.Offset) or
      (ABlock.Offset < 0) or
      (ABlock.Count <> Int64(SizeOf(ABlock.Header)) + ABlock.Header.Count) or
      (ABlock.Offset > Length(ABlock.Bytes) - ABlock.Count) then
      raise EInOutError.Create('File block exceeds the offered length');
    if ABlock.Header.Offset + ABlock.Header.Count <= FState.Saved then
      Continue;
    if ABlock.Header.Offset <> AState.Saved then
      raise EInOutError.Create('File batch has a gap in its offsets');
    Inc(AState.Saved, ABlock.Header.Count);
  end;
  if AState.Saved = FState.Saved then
    Exit;
  if Assigned(AStage) then
    AStage('receive-write');
  AStream := TFileStream.Create(FPartialPath, fmOpenReadWrite or fmShareExclusive);
  try
    if AStream.Size < FState.Saved then
      raise EInOutError.Create('Partial file lost committed data');
    AStream.Position := FState.Saved;
    for ABlock in ABlocks do
      if ABlock.Header.Offset + ABlock.Header.Count > FState.Saved then
        AStream.WriteBuffer(ABlock.Bytes, ABlock.Offset + SizeOf(ABlock.Header),
          ABlock.Header.Count);
    if Assigned(AStage) then
      AStage('receive-flush');
    if not FlushFileBuffers(AStream.Handle) then
      RaiseLastOSError;
  finally
    AStream.Free;
  end;
  if Assigned(AStage) then
    AStage('receive-checkpoint');
  SaveFileCheckpoint(FCheckpointPath, AState);
  FState := AState;
end;

{ Purpose: Clear the resume sidecar. Usage: After verifying the final file.
  Method: Remove only the checkpoint for this transfer, then record completion in memory. }
procedure TFileReceiver.MarkCompleted;
var
  AError: DWORD;
begin
  if not Winapi.Windows.DeleteFile(PChar(FCheckpointPath)) then
  begin
    AError := GetLastError;
    if AError <> ERROR_FILE_NOT_FOUND then
      RaiseLastOSError(AError);
  end;
  FState.Saved := FState.FileSize;
  FState.Completed := 1;
end;

{ Purpose: Publish a complete file. Usage: FINISH after the last durable block.
  Method: Validate bytes, publish with the approved overwrite mode, and remove the resume checkpoint. }
procedure TFileReceiver.Finish(AStage: TFileIoStageEvent);
var
  AStream: TFileStream;
  ADigest: TFileDigest;
  AMoveFlags: DWORD;
begin
  if FState.Completed <> 0 then
    Exit;
  if FState.Saved <> FState.FileSize then
    raise EInOutError.Create('File is incomplete');
  if Assigned(AStage) then
    AStage('receive-verify');
  if TFile.Exists(FPartialPath) then
  begin
    AStream := TFileStream.Create(FPartialPath, fmOpenRead or fmShareDenyWrite);
    try
      ADigest := FileDigest(AStream);
      if (AStream.Size <> FState.FileSize) or
        not CompareMem(@ADigest, @FState.Digest, SizeOf(ADigest)) then
        raise EInOutError.Create('Received file SHA-256 does not match');
    finally
      AStream.Free;
    end;
    if Assigned(AStage) then
      AStage('receive-publish');
    AMoveFlags := MOVEFILE_WRITE_THROUGH;
    if FAllowOverwrite then
      AMoveFlags := AMoveFlags or MOVEFILE_REPLACE_EXISTING;
    if not MoveFileEx(PChar(FPartialPath), PChar(FFinalPath), AMoveFlags) then
      RaiseLastOSError;
  end
  else
    VerifyFinal;
  if Assigned(AStage) then
    AStage('receive-cleanup');
  MarkCompleted;
end;

end.
