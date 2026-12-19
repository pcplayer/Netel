unit P2P.FileProtocol;

interface

uses
  System.SysUtils;

const
  FileBlockSize = 64 * 1024;
  FileOffer = 1;
  FileProgress = 2;
  FileBlock = 3;
  FileFinish = 4;
  FileComplete = 5;
  FileNamedOffer = 6;
  FileDecline = 7;
  FileAbort = 8;  // 任一端终止对应的文件传输。

type
  TFileDigest = array[0..31] of Byte;

  TFileOfferHeader = packed record
    Kind: Byte;
    FileSize: Int64;
    Digest: TFileDigest;
  end;

  TFileProgressHeader = packed record
    Kind: Byte;
    Offset: Int64;
  end;

  TFileBlockHeader = packed record
    Kind: Byte;
    Offset: Int64;
    Count: UInt32;
  end;

function ReadFileOffer(const ABytes: TBytes; out AHeader: TFileOfferHeader): Boolean;
function ReadNamedFileOffer(const ABytes: TBytes; out AHeader: TFileOfferHeader;
  out AName: string): Boolean;
function ReadFileProgress(const ABytes: TBytes; out AHeader: TFileProgressHeader): Boolean;
function ReadFileBlock(const ABytes: TBytes; out AHeader: TFileBlockHeader): Boolean; overload;
function ReadFileBlock(const ABytes: TBytes; AOffset, ACount: Integer;
  out AHeader: TFileBlockHeader): Boolean; overload;

implementation

{ Purpose: Decode file metadata. Usage: An authorized file session receives OFFER.
  Method: Require the complete fixed header and a nonnegative size. }
function ReadFileOffer(const ABytes: TBytes; out AHeader: TFileOfferHeader): Boolean;
begin
  if Length(ABytes) <> SizeOf(AHeader) then
    Exit(False);
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  Result := (AHeader.Kind = FileOffer) and (AHeader.FileSize >= 0);
end;

{ Purpose: Read the optional display name. Usage: Interactive OFFER.
  Method: Validate the bounded UTF-8 suffix before decoding. }
function ReadNamedFileOffer(const ABytes: TBytes; out AHeader: TFileOfferHeader;
  out AName: string): Boolean;
var
  ACount: Integer;
begin
  AName := '';
  ACount := Length(ABytes) - SizeOf(AHeader);
  if (ACount < 1) or (ACount > 1024) or
    not TEncoding.UTF8.IsBufferValid(@ABytes[SizeOf(AHeader)], ACount) then
    Exit(False);
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  if (AHeader.Kind <> FileNamedOffer) or (AHeader.FileSize < 0) then
    Exit(False);
  AName := TEncoding.UTF8.GetString(ABytes, SizeOf(AHeader), ACount);
  Result := True;
end;

{ Purpose: Decode a durable offset. Usage: Sender receives PROGRESS.
  Method: Validate the exact record length and reject negative offsets. }
function ReadFileProgress(const ABytes: TBytes; out AHeader: TFileProgressHeader): Boolean;
begin
  if Length(ABytes) <> SizeOf(AHeader) then
    Exit(False);
  Move(ABytes[0], AHeader, SizeOf(AHeader));
  Result := (AHeader.Kind = FileProgress) and (AHeader.Offset >= 0);
end;

{ Purpose: Validate a complete file block. Usage: Before writing to disk.
  Method: Check the offset, count, and exact body length before accessing bytes. }
function ReadFileBlock(const ABytes: TBytes; out AHeader: TFileBlockHeader): Boolean;
begin
  Result := ReadFileBlock(ABytes, 0, Length(ABytes), AHeader);
end;

{ Purpose: Decode a borrowed file frame. Usage: Asynchronous receive and write.
  Method: Check the valid range before reading the header and comparing counts. }
function ReadFileBlock(const ABytes: TBytes; AOffset, ACount: Integer;
  out AHeader: TFileBlockHeader): Boolean;
begin
  if (AOffset < 0) or (ACount <= SizeOf(AHeader)) or
    (AOffset > Length(ABytes) - ACount) then
    Exit(False);
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  Result := (AHeader.Kind = FileBlock) and (AHeader.Offset >= 0) and
    (AHeader.Count > 0) and (AHeader.Count <= FileBlockSize) and
    (AHeader.Count = UInt32(ACount - SizeOf(AHeader)));
end;

end.
