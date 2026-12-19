unit P2P.FileCheckpoint;

interface

uses
  System.Classes, System.SysUtils, P2P.FileProtocol;

type
  EFileCheckpointFormatError = class(EInOutError);

  TFileCheckpoint = packed record
    Version: UInt32;
    TransferId: TGUID;
    PeerId: TGUID;
    FileSize: Int64;
    Digest: TFileDigest;
    Saved: Int64;
    Completed: Byte;
  end;

function FileDigest(const AStream: TStream): TFileDigest;
function LoadFileCheckpoint(const APath: string; out AState: TFileCheckpoint): Boolean;
function ReadFileCheckpointOwner(const APath: string; out ATransferId, APeerId: TGUID): Boolean;
procedure SaveFileCheckpoint(const APath: string; const AState: TFileCheckpoint);

implementation

uses
  System.Hash, System.IOUtils, Winapi.Windows;

const
  CheckpointVersion = 1;

{ Purpose: Identify an open file. Usage: Source validation and final verification.
  Method: Hash the entire stream and restore the prior stream position. }
function FileDigest(const AStream: TStream): TFileDigest;
var
  APosition: Int64;
  AHash: THashSHA2;
  ABytes, ADigest: TBytes;
  ACount: Integer;
begin
  APosition := AStream.Position;
  try
    AStream.Position := 0;
    AHash := THashSHA2.Create;
    SetLength(ABytes, FileBlockSize);
    repeat
      ACount := AStream.Read(ABytes[0], Length(ABytes));
      if ACount > 0 then
        AHash.Update(ABytes[0], ACount);
    until ACount = 0;
    ADigest := AHash.HashAsBytes;
    Move(ADigest[0], Result, SizeOf(Result));
  finally
    AStream.Position := APosition;
  end;
end;

{ Purpose: Restore a persisted transfer offset. Usage: Startup or new offer.
  Method: Require a complete, versioned record with a valid offset and flag. }
function LoadFileCheckpoint(const APath: string; out AState: TFileCheckpoint): Boolean;
var
  AStream: TFileStream;
begin
  AState := Default(TFileCheckpoint);
  if not TFile.Exists(APath) then
    Exit(False);
  AStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    if AStream.Size <> SizeOf(AState) then
      raise EFileCheckpointFormatError.Create('Invalid file checkpoint size');
    AStream.ReadBuffer(AState, SizeOf(AState));
  finally
    AStream.Free;
  end;
  if (AState.Version <> CheckpointVersion) or (AState.FileSize < 0) or
    (AState.Saved < 0) or (AState.Saved > AState.FileSize) or
    (AState.Completed > 1) or ((AState.Completed <> 0) and
    (AState.Saved <> AState.FileSize)) then
    raise EFileCheckpointFormatError.Create('Invalid file checkpoint contents');
  Result := True;
end;

{作用：读取已知版本的传输归属。使用位置：删除损坏的接收检查点。
 实现方法：仅解释版本 1 的完整编号前缀。写入时间：2026-12-17 17:17。}
function ReadFileCheckpointOwner(const APath: string; out ATransferId, APeerId: TGUID): Boolean;
var
  AStream: TFileStream;
  AVersion: UInt32;
begin
  AStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    if AStream.Size < SizeOf(AVersion) + SizeOf(ATransferId) + SizeOf(APeerId) then
      Exit(False);
    AStream.ReadBuffer(AVersion, SizeOf(AVersion));
    if AVersion <> CheckpointVersion then
      Exit(False);
    AStream.ReadBuffer(ATransferId, SizeOf(ATransferId));
    AStream.ReadBuffer(APeerId, SizeOf(APeerId));
    Result := True;
  finally
    AStream.Free;
  end;
end;

{ Purpose: Commit a checkpoint. Usage: After flushing a contiguous file block.
  Method: Flush a sibling staging file, then atomically replace the checkpoint. }
procedure SaveFileCheckpoint(const APath: string; const AState: TFileCheckpoint);
var
  AStream: TFileStream;
  AStagedPath: string;
  ARecord: TFileCheckpoint;
  AId: TGUID;
begin
  if CreateGUID(AId) <> 0 then
    raise EInOutError.Create('Cannot allocate a checkpoint staging name');
  AStagedPath := APath + '.' + GUIDToString(AId) + '.tmp';
  ARecord := AState;
  ARecord.Version := CheckpointVersion;
  AStream := TFileStream.Create(AStagedPath, fmCreate or fmShareExclusive);
  try
    AStream.WriteBuffer(ARecord, SizeOf(ARecord));
    if not FlushFileBuffers(AStream.Handle) then
      RaiseLastOSError;
  finally
    AStream.Free;
  end;
  if not MoveFileEx(PChar(AStagedPath), PChar(APath),
    MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
end;

end.
