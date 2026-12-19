unit P2P.StableReassembly;

interface

uses
  System.SysUtils, P2P.StableFrames;

type
  TStableReassembly = class
  private
    FBytes: TBytes;
    FReceived: Integer;
    function GetComplete: Boolean;
    function GetTotalLength: Integer;
  public
    constructor Create(ATotalLength: Integer);
    function Append(const ABytes: TBytes; AStart, ACount: Integer): Boolean;
    function CompletedBytes: TBytes;
    property TotalLength: Integer read GetTotalLength;
    property Complete: Boolean read GetComplete;
  end;

implementation

{作用：为一条有界消息分配连续重组缓冲区。
 使用位置：收到该消息首个有效逻辑分片时。
 实现方法：按经验证的总长预留字节数组并清零已追加长度。
 写入时间：2026-11-19 21:21。}
constructor TStableReassembly.Create(ATotalLength: Integer);
begin
  inherited Create;
  if (ATotalLength < 1) or (ATotalLength > StableMaxMessage) then
    raise EArgumentOutOfRangeException.Create('Invalid Stable message length');
  SetLength(FBytes, ATotalLength);
end;

{作用：判断消息是否已按分片序号顺序完整追加。
 使用位置：通道交付完整消息前。
 实现方法：比较累计追加长度和消息总长。
 写入时间：2026-11-19 21:21。}
function TStableReassembly.GetComplete: Boolean;
begin
  Result := FReceived = Length(FBytes);
end;

{作用：读取重组消息的目标总长。
 使用位置：验证后续 DATA 分片总长一致时。
 实现方法：返回预留字节数组长度。
 写入时间：2026-11-19 21:21。}
function TStableReassembly.GetTotalLength: Integer;
begin
  Result := Length(FBytes);
end;

{作用：将下一段有序消息分片追加到重组缓冲区。
 使用位置：可靠引擎按 PacketNo 连续消费乱序缓存时。
 实现方法：校验数据范围和剩余消息容量后复制至已追加末尾。
 写入时间：2026-11-19 21:21。}
function TStableReassembly.Append(const ABytes: TBytes; AStart,
  ACount: Integer): Boolean;
begin
  if (AStart < 0) or (AStart > Length(ABytes)) or (ACount <= 0) or
    (ACount > Length(ABytes) - AStart) or
    (ACount > Length(FBytes) - FReceived) then
    Exit(False);
  Move(ABytes[AStart], FBytes[FReceived], ACount);
  Inc(FReceived, ACount);
  Result := True;
end;

{作用：取得已经完整重组的消息字节。
 使用位置：按通道消息序号向上层交付时。
 实现方法：仅在 Complete 为真时返回稳定缓冲区。
 写入时间：2026-11-19 21:21。}
function TStableReassembly.CompletedBytes: TBytes;
begin
  if not Complete then
    raise EInvalidOpException.Create('Stable message is incomplete');
  Result := FBytes;
end;

end.
