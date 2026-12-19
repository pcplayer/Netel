unit P2P.Board.Data;

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections;

const
  BOARD_WIDTH = 1600;
  BOARD_HEIGHT = 1200;
  BOARD_MAX_POINTS = 8192;
  BOARD_MAX_FILE_BYTES = 64 * 1024 * 1024;

type
  {$MINENUMSIZE 1}
  TBoardKind = (bkStroke = 1, bkImage = 2, bkMove = 3, bkDelete = 4, bkNewBoard = 5);
  {$MINENUMSIZE 4}

  TBoardGeneration = record
    Number: Int64;
    Creator: TGUID;
  end;

  TBoardOperation = record
    Kind: TBoardKind;
    Generation: TBoardGeneration;
    ObjectId, OperationId: TGUID;
    Clock: Int64;
    Origin: TPoint;
    Width: Byte;
    Color: Cardinal;
    Points: TArray<TPoint>;
    Image: TBytes;
  end;

  TBoardDocument = class
  private type
    TEntry = record
      Item, Move: TBoardOperation;
      Deleted: Boolean;
    end;
  private
    FClock: Int64;
    FFileBytes: Int64;
    FVisibleCount: Integer;
    FAtContentLimit: Boolean;
    FItems: TDictionary<TGUID, TEntry>;
  public
    constructor Create;
    destructor Destroy; override;
    function CanEdit: Boolean;
    function CanCreateOperations(ACount: Int64): Boolean;
    function CanReplaceItems(const AItems: TArray<TBoardOperation>): Boolean;
    function NewOperation(AKind: TBoardKind; const AObjectId: TGUID): TBoardOperation;
    function Apply(const AOperation: TBoardOperation): Boolean;
    function VisibleItems: TArray<TBoardOperation>;
  end;

function EncodeBoardOperation(const AOperation: TBoardOperation): TBytes;
function DecodeBoardOperation(const ABytes: TBytes; AOffset: Integer;
  out AOperation: TBoardOperation): Boolean;
function EncodeBoardMessage(const AOperation: TBoardOperation): TBytes;
function DecodeBoardMessage(const ABytes: TBytes; AOffset: Integer;
  out AOperation: TBoardOperation): Boolean;
function CompareBoardGenerations(const AFirst, ASecond: TBoardGeneration): Integer;
procedure WriteBoardFile(AStream: TStream; const AItems: TArray<TBoardOperation>);
function ReadBoardFile(AStream: TStream): TArray<TBoardOperation>;

implementation

uses
  System.Generics.Defaults, System.Math, P2P.Protocol;

type
  TBoardFileHeader = packed record
    Magic, ItemCount: Integer;
  end;

  TBoardHeader = packed record
    Version: Byte;
    Kind: Byte;
    ObjectId, OperationId: TGUID;
    Clock: Int64;
    Origin: TPoint;
    Width: Byte;
    Color: Cardinal;
  end;

  TBoardMessageHeader = packed record
    Version, Command: Byte;
    Number: Int64;
    Creator: TGUID;
  end;

const
  BOARD_VERSION = 1;
  BOARD_GENERATION_VERSION = 2;
  BOARD_COMMAND_DRAW = 1;
  BOARD_COMMAND_NEW = 2;
  BOARD_FILE_MAGIC = $31444250;
  BOARD_MAX_FILE_ITEMS = 32 * 1024;
  BOARD_MAX_ENTRIES = 256 * 1024;
  BOARD_MAX_OPERATION_BYTES = CHAT_IMAGE_MAX_BYTES + SizeOf(TBoardHeader);
  BOARD_MAX_CLOCK = High(Int64) div 2;

{作用：计算图元正文容量。使用位置：文件编码和画板容量检查。
 实现方法：按类型计入点数据或原始 JPEG 字节。写入时间：2026-12-17 23:30。}
function BoardPayloadSize(const AOperation: TBoardOperation): Integer;
begin
  case AOperation.Kind of
    bkStroke: Result := Length(AOperation.Points) * SizeOf(TPoint);
    bkImage: Result := Length(AOperation.Image);
  else
    Result := 0;
  end;
end;

{作用：计算文件中一个图元占用的空间。使用位置：文档容量检查。
 实现方法：计入长度前缀、固定包头和正文。写入时间：2026-12-17 23:30。}
function BoardFileItemSize(const AOperation: TBoardOperation): Int64;
begin
  Result := SizeOf(Integer) + SizeOf(TBoardHeader) + Int64(BoardPayloadSize(AOperation));
end;

{作用：按固定包头和负载编码画板操作。使用位置：会话画板的数据处理。
 实现方法：复制固定头，后接点数组或 JPEG 正文。写入时间：2026-12-01 14:05。}
function EncodeBoardOperation(const AOperation: TBoardOperation): TBytes;
var
  AHeader: TBoardHeader;
  ASize: Integer;
begin
  AHeader.Version := BOARD_VERSION;
  AHeader.Kind := Ord(AOperation.Kind);
  AHeader.ObjectId := AOperation.ObjectId;
  AHeader.OperationId := AOperation.OperationId;
  AHeader.Clock := AOperation.Clock;
  AHeader.Origin := AOperation.Origin;
  AHeader.Width := AOperation.Width;
  AHeader.Color := AOperation.Color;
  ASize := BoardPayloadSize(AOperation);
  SetLength(Result, SizeOf(AHeader) + ASize);
  Move(AHeader, Result[0], SizeOf(AHeader));
  case AOperation.Kind of
    bkStroke:
      if ASize > 0 then
        Move(AOperation.Points[0], Result[SizeOf(AHeader)], ASize);
    bkImage:
      if ASize > 0 then
        Move(AOperation.Image[0], Result[SizeOf(AHeader)], ASize);
  end;
end;

{作用：校验并解码画板操作。使用位置：会话画板的数据处理。
 实现方法：验证版本、标识、大小和坐标，再解码类型对应正文。写入时间：2026-12-01 14:05。}
function DecodeBoardOperation(const ABytes: TBytes; AOffset: Integer;
  out AOperation: TBoardOperation): Boolean;
var
  AHeader: TBoardHeader;
  ASize: Integer;
  APoint: TPoint;
begin
  Result := False;
  AOperation := Default(TBoardOperation);
  if (AOffset < 0) or (Length(ABytes) - AOffset < SizeOf(AHeader)) then
    Exit;
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  if (AHeader.Version <> BOARD_VERSION) or
    (Integer(AHeader.Kind) < Ord(bkStroke)) or (Integer(AHeader.Kind) > Ord(bkDelete)) or
    IsEqualGUID(AHeader.ObjectId, TGUID.Empty) or IsEqualGUID(AHeader.OperationId, TGUID.Empty) or
    (AHeader.Clock <= 0) or (AHeader.Clock > BOARD_MAX_CLOCK) or
    not InRange(AHeader.Origin.X, -BOARD_WIDTH, BOARD_WIDTH) or
    not InRange(AHeader.Origin.Y, -BOARD_HEIGHT, BOARD_HEIGHT) then
    Exit;
  Inc(AOffset, SizeOf(AHeader));
  ASize := Length(ABytes) - AOffset;
  AOperation.Kind := TBoardKind(AHeader.Kind);
  case AOperation.Kind of
    bkStroke:
      begin
        if (ASize <= 0) or (ASize mod SizeOf(TPoint) <> 0) or
          (ASize div SizeOf(TPoint) > BOARD_MAX_POINTS) or
          not InRange(Integer(AHeader.Width), 1, 32) or (AHeader.Color > $FFFFFF) then
          Exit;
        SetLength(AOperation.Points, ASize div SizeOf(TPoint));
        Move(ABytes[AOffset], AOperation.Points[0], ASize);
        for APoint in AOperation.Points do
          if not InRange(APoint.X, -BOARD_WIDTH, BOARD_WIDTH) or
            not InRange(APoint.Y, -BOARD_HEIGHT, BOARD_HEIGHT) then
            Exit;
      end;
    bkImage:
      begin
        if (ASize <= 0) or (ASize > CHAT_IMAGE_MAX_BYTES) then
          Exit;
        AOperation.Image := Copy(ABytes, AOffset, ASize);
        if not IsChatJpeg(AOperation.Image) then
          Exit;
      end;
    bkMove, bkDelete:
      if ASize <> 0 then
        Exit;
  end;
  AOperation.ObjectId := AHeader.ObjectId;
  AOperation.OperationId := AHeader.OperationId;
  AOperation.Clock := AHeader.Clock;
  AOperation.Origin := AHeader.Origin;
  AOperation.Width := AHeader.Width;
  AOperation.Color := AHeader.Color;
  Result := True;
end;

{作用：编码在线画板命令。使用位置：会话画板的可靠发送。
 实现方法：初始代次沿用旧正文，新代次附加命令和代次头。写入时间：2026-12-17 22:30。}
function EncodeBoardMessage(const AOperation: TBoardOperation): TBytes;
var
  AHeader: TBoardMessageHeader;
  APayload: TBytes;
begin
  if AOperation.Generation.Number = 0 then
    Exit(EncodeBoardOperation(AOperation));
  AHeader.Version := BOARD_GENERATION_VERSION;
  AHeader.Number := AOperation.Generation.Number;
  AHeader.Creator := AOperation.Generation.Creator;
  if AOperation.Kind = bkNewBoard then
    AHeader.Command := BOARD_COMMAND_NEW
  else
  begin
    AHeader.Command := BOARD_COMMAND_DRAW;
    APayload := EncodeBoardOperation(AOperation);
  end;
  SetLength(Result, SizeOf(AHeader) + Length(APayload));
  Move(AHeader, Result[0], SizeOf(AHeader));
  if Length(APayload) > 0 then
    Move(APayload[0], Result[SizeOf(AHeader)], Length(APayload));
end;

{作用：读取在线画板操作或切换命令。使用位置：会话服务的画板入站。
 实现方法：验证代次与命令，图元正文复用旧解码。写入时间：2026-12-17 22:30。}
function DecodeBoardMessage(const ABytes: TBytes; AOffset: Integer;
  out AOperation: TBoardOperation): Boolean;
var
  AHeader: TBoardMessageHeader;
begin
  Result := False;
  AOperation := Default(TBoardOperation);
  if (AOffset < 0) or (AOffset >= Length(ABytes)) then
    Exit;
  if ABytes[AOffset] = BOARD_VERSION then
    Exit(DecodeBoardOperation(ABytes, AOffset, AOperation));
  if (ABytes[AOffset] <> BOARD_GENERATION_VERSION) or
    (Length(ABytes) - AOffset < SizeOf(AHeader)) then
    Exit;
  Move(ABytes[AOffset], AHeader, SizeOf(AHeader));
  if (AHeader.Number <= 0) or IsEqualGUID(AHeader.Creator, TGUID.Empty) then
    Exit;
  Inc(AOffset, SizeOf(AHeader));
  case AHeader.Command of
    BOARD_COMMAND_DRAW:
      if not DecodeBoardOperation(ABytes, AOffset, AOperation) then
        Exit;
    BOARD_COMMAND_NEW:
      begin
        if AOffset <> Length(ABytes) then
          Exit;
        AOperation.Kind := bkNewBoard;
      end;
  else
    Exit;
  end;
  AOperation.Generation.Number := AHeader.Number;
  AOperation.Generation.Creator := AHeader.Creator;
  Result := True;
end;

{作用：确定画板切换的统一顺序。使用位置：主线程合并本地及入站操作。
 实现方法：先比较代次序号，同序号按发起 GUID 决胜。写入时间：2026-12-17 22:30。}
function CompareBoardGenerations(const AFirst, ASecond: TBoardGeneration): Integer;
begin
  if AFirst.Number < ASecond.Number then
    Exit(-1);
  if AFirst.Number > ASecond.Number then
    Exit(1);
  Result := CompareStr(GUIDToString(AFirst.Creator), GUIDToString(ASecond.Creator));
end;

{作用：比较逻辑时间与操作标识。使用位置：会话画板的数据处理。
 实现方法：比较逻辑时间与操作标识。写入时间：2026-12-01 14:05。}
function IsNewer(const AFirst, ASecond: TBoardOperation): Boolean;
begin
  Result := (AFirst.Clock > ASecond.Clock) or ((AFirst.Clock = ASecond.Clock) and
    (CompareStr(GUIDToString(AFirst.OperationId), GUIDToString(ASecond.OperationId)) > 0));
end;

{作用：创建画板图元索引。使用位置：会话画板的数据处理。
 实现方法：创建画板图元索引。写入时间：2026-12-01 14:05。}
constructor TBoardDocument.Create;
begin
  inherited Create;
  FItems := TDictionary<TGUID, TEntry>.Create;
  FFileBytes := SizeOf(TBoardFileHeader);
end;

{作用：判断当前代次是否允许继续编辑。使用位置：画板界面与新建入口。
 实现方法：同时检查内容容量状态和剩余操作版本。写入时间：2026-12-17 23:30。}
function TBoardDocument.CanEdit: Boolean;
begin
  Result := not FAtContentLimit and CanCreateOperations(1);
end;

{作用：释放画板图元索引。使用位置：会话画板的数据处理。
 实现方法：释放画板图元索引。写入时间：2026-12-01 14:05。}
destructor TBoardDocument.Destroy;
begin
  FItems.Free;
  inherited;
end;

{作用：检查剩余操作版本是否足够。使用位置：画板编辑状态和批量操作。
 实现方法：用上限减去当前版本，避免计算下一版本时溢出。写入时间：2026-12-17 22:15。}
function TBoardDocument.CanCreateOperations(ACount: Int64): Boolean;
begin
  Result := (ACount >= 0) and (ACount <= BOARD_MAX_CLOCK - FClock);
end;

{作用：预检打开文件后的画板容量。使用位置：分配替换操作前。
 实现方法：旧条目仍作为墓碑保留，导出预算只计算新图元。写入时间：2026-12-17 23:30。}
function TBoardDocument.CanReplaceItems(const AItems: TArray<TBoardOperation>): Boolean;
var
  AFileBytes: Int64;
  AItem: TBoardOperation;
begin
  if (Length(AItems) > BOARD_MAX_FILE_ITEMS) or
    (Length(AItems) > BOARD_MAX_ENTRIES - FItems.Count) then
    Exit(False);
  AFileBytes := SizeOf(TBoardFileHeader);
  for AItem in AItems do
    Inc(AFileBytes, BoardFileItemSize(AItem));
  Result := AFileBytes <= BOARD_MAX_FILE_BYTES;
end;

{作用：分配操作标识与逻辑时间。使用位置：会话画板的数据处理。
 实现方法：分配操作标识与逻辑时间。写入时间：2026-12-01 14:05。}
function TBoardDocument.NewOperation(AKind: TBoardKind;
  const AObjectId: TGUID): TBoardOperation;
begin
  if not CanEdit then
    raise EInvalidOpException.Create('画板操作已达上限');
  Inc(FClock);
  Result := Default(TBoardOperation);
  Result.Kind := AKind;
  Result.Clock := FClock;
  Result.OperationId := TGUID.NewGuid;
  Result.ObjectId := AObjectId;
  if IsEqualGUID(AObjectId, TGUID.Empty) then
    Result.ObjectId := Result.OperationId;
end;

{作用：合并入站或本地图元操作。使用位置：会话画板的数据处理。
 实现方法：保留删除墓碑，移位按逻辑时间和操作 GUID 比较。写入时间：2026-12-01 14:05。}
function TBoardDocument.Apply(const AOperation: TBoardOperation): Boolean;
var
  AEntry: TEntry;
  AExists: Boolean;
  AEntryCount, AVisibleCount: Integer;
  AFileBytes: Int64;
begin
  if (AOperation.Kind = bkNewBoard) or
    (AOperation.Clock <= 0) or (AOperation.Clock > BOARD_MAX_CLOCK) then
    Exit(False);
  AExists := FItems.TryGetValue(AOperation.ObjectId, AEntry);
  if not AExists then
    AEntry := Default(TEntry);
  if AEntry.Deleted or
    ((AOperation.Kind in [bkStroke, bkImage]) and (AEntry.Item.Clock <> 0)) or
    ((AOperation.Kind = bkMove) and not IsNewer(AOperation, AEntry.Move)) then
  begin
    FClock := Max(FClock, AOperation.Clock);
    Exit(False);
  end;
  AEntryCount := FItems.Count;
  if not AExists then
    Inc(AEntryCount);
  AVisibleCount := FVisibleCount;
  AFileBytes := FFileBytes;
  case AOperation.Kind of
    bkStroke, bkImage:
      begin
        Inc(AVisibleCount);
        Inc(AFileBytes, BoardFileItemSize(AOperation));
        AEntry.Item := AOperation;
      end;
    bkMove: AEntry.Move := AOperation;
    bkDelete:
      begin
        if AEntry.Item.Clock <> 0 then
        begin
          Dec(AVisibleCount);
          Dec(AFileBytes, BoardFileItemSize(AEntry.Item));
        end;
        AEntry := Default(TEntry);
        AEntry.Deleted := True;
      end;
  else
    Exit(False);
  end;
  if (AEntryCount > BOARD_MAX_ENTRIES) or (AVisibleCount > BOARD_MAX_FILE_ITEMS) or
    (AFileBytes > BOARD_MAX_FILE_BYTES) then
  begin
    FAtContentLimit := True;
    Exit(False);
  end;
  FItems.AddOrSetValue(AOperation.ObjectId, AEntry);
  FClock := Max(FClock, AOperation.Clock);
  FVisibleCount := AVisibleCount;
  FFileBytes := AFileBytes;
  FAtContentLimit := FAtContentLimit or (AEntryCount = BOARD_MAX_ENTRIES) or
    (AVisibleCount = BOARD_MAX_FILE_ITEMS) or (AFileBytes = BOARD_MAX_FILE_BYTES);
  Result := True;
end;

{作用：比较图元创建版本。使用位置：会话画板的数据处理。
 实现方法：比较图元创建版本。写入时间：2026-12-01 14:05。}
function CompareBoardItems(const AFirst, ASecond: TBoardOperation): Integer;
begin
  if IsNewer(AFirst, ASecond) then
    Exit(1);
  if IsNewer(ASecond, AFirst) then
    Exit(-1);
  Result := CompareStr(GUIDToString(AFirst.ObjectId), GUIDToString(ASecond.ObjectId));
end;

{作用：按固定叠放顺序列出可见图元。使用位置：会话画板的数据处理。
 实现方法：应用最新移位并按创建时版本排序。写入时间：2026-12-01 14:05。}
function TBoardDocument.VisibleItems: TArray<TBoardOperation>;
var
  AEntry: TEntry;
  ACount: Integer;
begin
  SetLength(Result, FVisibleCount);
  ACount := 0;
  for AEntry in FItems.Values do
    if AEntry.Item.Clock <> 0 then
    begin
      Result[ACount] := AEntry.Item;
      if AEntry.Move.Clock <> 0 then
        Result[ACount].Origin := AEntry.Move.Origin;
      Inc(ACount);
    end;
  TArray.Sort<TBoardOperation>(Result, TComparer<TBoardOperation>.Construct(CompareBoardItems));
end;

{作用：将图元和图片数据写入画板文件。使用位置：会话画板的数据处理。
 实现方法：以文件头和长度前缀保存每个可见图元的完整负载。写入时间：2026-12-01 14:05。}
procedure WriteBoardFile(AStream: TStream; const AItems: TArray<TBoardOperation>);
var
  AHeader: TBoardFileHeader;
  ASize: Integer;
  AItem: TBoardOperation;
  APayload: TBytes;
begin
  if Length(AItems) > BOARD_MAX_FILE_ITEMS then
    raise EInOutError.CreateFmt('画板文件不能超过 %d 个图元', [BOARD_MAX_FILE_ITEMS]);
  AHeader.Magic := BOARD_FILE_MAGIC;
  AHeader.ItemCount := Length(AItems);
  AStream.WriteBuffer(AHeader, SizeOf(AHeader));
  for AItem in AItems do
  begin
    APayload := EncodeBoardOperation(AItem);
    ASize := Length(APayload);
    if AStream.Position + SizeOf(ASize) + ASize > BOARD_MAX_FILE_BYTES then
      raise EInOutError.CreateFmt('画板文件超过 %d MiB', [BOARD_MAX_FILE_BYTES div (1024 * 1024)]);
    AStream.WriteBuffer(ASize, SizeOf(ASize));
    AStream.WriteBuffer(APayload[0], ASize);
  end;
end;

{作用：完整校验画板文件后返回图元。使用位置：会话画板的数据处理。
 实现方法：核对版本、数量、长度与尾部，逐条解码新增图元。写入时间：2026-12-01 14:05。}
function ReadBoardFile(AStream: TStream): TArray<TBoardOperation>;
var
  AHeader: TBoardFileHeader;
  AIndex, ASize: Integer;
  APayload: TBytes;
begin
  if (AStream.Size < SizeOf(AHeader)) or (AStream.Size > BOARD_MAX_FILE_BYTES) then
    raise EInOutError.Create('画板文件大小无效');
  AStream.ReadBuffer(AHeader, SizeOf(AHeader));
  if AHeader.Magic <> BOARD_FILE_MAGIC then
    raise EInOutError.Create('无法识别画板文件版本');
  if not InRange(AHeader.ItemCount, 0, BOARD_MAX_FILE_ITEMS) then
    raise EInOutError.Create('画板文件图元数量无效');
  SetLength(Result, AHeader.ItemCount);
  for AIndex := 0 to High(Result) do
  begin
    AStream.ReadBuffer(ASize, SizeOf(ASize));
    if (ASize <= 0) or (ASize > BOARD_MAX_OPERATION_BYTES) or
      (ASize > AStream.Size - AStream.Position) then
      raise EInOutError.Create('画板图元长度无效');
    SetLength(APayload, ASize);
    AStream.ReadBuffer(APayload[0], ASize);
    if not DecodeBoardOperation(APayload, 0, Result[AIndex]) or
      not (Result[AIndex].Kind in [bkStroke, bkImage]) then
      raise EInOutError.Create('画板文件包含无效图元');
  end;
  if AStream.Position <> AStream.Size then
    raise EInOutError.Create('画板文件包含多余数据');
end;

end.

