unit Netel.PeerSpeed.Service;

interface

uses
  System.SysUtils, P2P.Application, Netel.PeerSpeed.Intf;

type
  TNetelPeerSpeedService = class
  private type
    TPhase = (spIdle, spWaitReady, spSendReady, spSend, spReceive, spWaitResult, spReport);
  private
    // 实例及所有任务字段只由通讯所有者读写。
    FCore: TP2PApplication;
    FPeer: string;
    FId: TGUID;
    FProof, FDeadline: UInt64;
    FPhase: TPhase;
    FBlock: Cardinal;
    FFirstSample, FWindowStart: UInt64;
    FElapsedMs: Cardinal;
    FWindowBlock: Cardinal;
    FReceivedProgress: Boolean;
    FPending: TBytes;
    FComplete: TPeerSpeedComplete;
    function HasReply: Boolean;
    procedure Prepare(const APeer: string; const AId: TGUID; AProof: UInt64);
    procedure Finish(AOutcome: TPeerSpeedOutcome);
    procedure Receive(const APeer: string; AProof: UInt64; const APayload: TBytes);
    procedure ReceiveBlock(AIndex: Cardinal);
    procedure SendBlocks;
  public
    constructor Create(ACore: TP2PApplication);
    destructor Destroy; override;
    procedure BeginTest(const APeer: string; const AId: TGUID;
      ADirection: TPeerSpeedDirection; const AComplete: TPeerSpeedComplete);
    procedure Pump;
  end;

implementation

uses
  System.Math, Winapi.Windows, mormot.crypt.core;

const
  BLOCK_BYTES = 32 * 1024;
  BLOCK_COUNT = 256;
  BLOCKS_PER_PUMP = 4;
  READY_MS = 15000;
  IDLE_MS = 120000;
  MS_PER_SECOND = 1000;
  BYTES_PER_MB = 1000000;

{$MINENUMSIZE 1}
type
  TSpeedCommand = (scUpload = 1, scDownload = 2, scReady = 3, scData = 4,
    scResult = 5, scBusy = 6, scProgress = 7);
  TSpeedHeader = packed record
    Command: TSpeedCommand;
    Id: TGUID;
    Value: Cardinal;
  end;
{$MINENUMSIZE 4}

{作用：构造一条测速报文。使用位置：发送控制或补充数据块。
 实现方法：写入固定协议头，仅数据命令填充完整随机块。写入时间：2026-12-19 17:14。}
function SpeedPacket(ACommand: TSpeedCommand; const AId: TGUID; AValue: Cardinal): TBytes;
var
  AHeader: TSpeedHeader;
begin
  if ACommand = scData then
    SetLength(Result, SizeOf(AHeader) + BLOCK_BYTES)
  else
    SetLength(Result, SizeOf(AHeader));
  AHeader.Command := ACommand;
  AHeader.Id := AId;
  AHeader.Value := AValue;
  Move(AHeader, Result[0], SizeOf(AHeader));
  if ACommand = scData then
    TAesPrng.Main.FillRandom(@Result[SizeOf(AHeader)], BLOCK_BYTES);
end;

{作用：安装测速接收入口。使用位置：通讯所有者创建服务。
 实现方法：借用应用的 SessionManager，检查协议布局并接线。写入时间：2026-12-19 17:14。}
constructor TNetelPeerSpeedService.Create(ACore: TP2PApplication);
begin
  inherited Create;
  if SizeOf(TSpeedHeader) <> 21 then
    raise EInvalidOpException.Create('Invalid peer speed test header layout');
  FCore := ACore;
  FCore.SessionNode.SpeedTestReceiver := Receive;
end;

{作用：解除测速接线。使用位置：通讯所有者停止。
 实现方法：在释放应用前移除接收回调，托管字段随实例释放。写入时间：2026-12-19 17:14。}
destructor TNetelPeerSpeedService.Destroy;
begin
  if Assigned(FCore) then
    FCore.SessionNode.SpeedTestReceiver := nil;
  inherited;
end;

{作用：初始化一轮测速。使用位置：本地发起或接受好友请求。
 实现方法：锁定来源、请求编号和本地会话代次，记录无进展期限。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.Prepare(const APeer: string; const AId: TGUID; AProof: UInt64);
var
  ANow: UInt64;
begin
  ANow := GetTickCount64;
  FPeer := APeer;
  FId := AId;
  FProof := AProof;
  FDeadline := ANow + IDLE_MS;
  FBlock := 0;
  FReceivedProgress := False;
  FElapsedMs := 0;
end;

{作用：发起指定方向的测速。使用位置：主窗体的通讯命令。
 实现方法：检查好友、代次和空闲状态，发送对应请求并接纳完成回调。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.BeginTest(const APeer: string; const AId: TGUID;
  ADirection: TPeerSpeedDirection; const AComplete: TPeerSpeedComplete);
var
  AProof: UInt64;
  ACommand: TSpeedCommand;
begin
  if FPhase <> spIdle then
  begin
    AComplete(psoBusy, 0);
    Exit;
  end;
  try
    AProof := FCore.SessionNode.SpeedTestProof(APeer);
    if (AProof = 0) or not FCore.IsVerifiedFriend(APeer) then
    begin
      AComplete(psoUnavailable, 0);
      Exit;
    end;
    if ADirection = psdUpload then
      ACommand := scUpload
    else
      ACommand := scDownload;
    if not FCore.SessionNode.TrySendSpeedTest(APeer, AProof, SpeedPacket(ACommand, AId, 0)) then
    begin
      AComplete(psoUnavailable, 0);
      Exit;
    end;
    Prepare(APeer, AId, AProof);
    FComplete := AComplete;
    if ADirection = psdUpload then
    begin
      FPhase := spWaitReady;
      FDeadline := GetTickCount64 + READY_MS;
    end
    else
      FPhase := spReceive;
  except
    on AError: Exception do
      AComplete(psoFailed, 0);
  end;
end;

{作用：判断对端是否已回应启动请求。使用位置：通讯循环。
 实现方法：上行等就绪，下行等首块。写入时间：2026-12-19 17:14。}
function TNetelPeerSpeedService.HasReply: Boolean;
begin
  Result := not Assigned(FComplete) or
    ((FPhase <> spWaitReady) and ((FPhase <> spReceive) or (FBlock > 0)));
end;

{作用：结算并重置测速。使用位置：收齐数据、收到结果或结束失败。
 实现方法：按两个采样点之间的有效载荷计算十进制 MBps，再通知发起端。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.Finish(AOutcome: TPeerSpeedOutcome);
var
  AComplete: TPeerSpeedComplete;
  ARate: Double;
begin
  ARate := 0;
  if (AOutcome = psoSuccess) and (FElapsedMs > 0) then
    ARate := (BLOCK_COUNT - 1) * BLOCK_BYTES / BYTES_PER_MB *
      (MS_PER_SECOND / FElapsedMs);
  AComplete := FComplete;
  FComplete := nil;
  FPending := nil;
  FPeer := '';
  FPhase := spIdle;
  if Assigned(AComplete) then
    AComplete(AOutcome, ARate);
end;

{作用：累计已交付数据和测量时钟。使用位置：测速收包。
 实现方法：按有效交付分窗报告速率，用首末交付间隔结算。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.ReceiveBlock(AIndex: Cardinal);
var
  ANow, AInterval: UInt64;
  ARate: Double;
begin
  if AIndex <> FBlock then
    Exit;
  FDeadline := GetTickCount64 + IDLE_MS;
  ANow := GetTickCount64;
  if FBlock = 0 then
  begin
    FFirstSample := ANow;
    FWindowStart := ANow;
    FWindowBlock := 0;
    if not Assigned(FComplete) then
      FCore.SessionNode.TrySendSpeedTest(FPeer, FProof, SpeedPacket(scProgress, FId, 0));
  end;
  Inc(FBlock);
  if FBlock <> BLOCK_COUNT then
  begin
    AInterval := ANow - FWindowStart;
    if AInterval >= MS_PER_SECOND then
    begin
      ARate := (AIndex - FWindowBlock) * BLOCK_BYTES * (MS_PER_SECOND / AInterval);
      FWindowStart := ANow;
      FWindowBlock := AIndex;
      if Assigned(FComplete) then
        FComplete(psoProgress, ARate / BYTES_PER_MB)
      else
        FCore.SessionNode.TrySendSpeedTest(FPeer, FProof, SpeedPacket(scProgress, FId, Round(ARate)));
    end;
    Exit;
  end;
  FElapsedMs := Max(Cardinal(1), Cardinal(ANow - FFirstSample));
  if Assigned(FComplete) then
    Finish(psoSuccess)
  else
    FPhase := spReport;
end;

{作用：验证并分派本轮测速报文。使用位置：可靠 Session 接收入口。
 实现方法：校验固定格式、请求来源、代次、方向和期限。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.Receive(const APeer: string; AProof: UInt64;
  const APayload: TBytes);
var
  AHeader: TSpeedHeader;
  ACommand: TSpeedCommand;
  ANow: UInt64;
begin
  if (AProof = 0) or (Length(APayload) < SizeOf(AHeader)) or
    not (APayload[0] in [Ord(Low(TSpeedCommand))..Ord(High(TSpeedCommand))]) then
    Exit;
  Move(APayload[0], AHeader, SizeOf(AHeader));
  ACommand := AHeader.Command;
  if (ACommand = scData) and (Length(APayload) <> SizeOf(AHeader) + BLOCK_BYTES) then
    Exit;
  if (ACommand <> scData) and (Length(APayload) <> SizeOf(AHeader)) then
    Exit;
  if (ACommand in [scUpload, scDownload, scReady, scBusy]) and (AHeader.Value <> 0) then
    Exit;
  ANow := GetTickCount64;
  if ACommand in [scUpload, scDownload] then
  begin
    if IsEqualGUID(AHeader.Id, TGUID.Empty) or not FCore.IsVerifiedFriend(APeer) then
      Exit;
    if FPhase <> spIdle then
    begin
      FCore.SessionNode.TrySendSpeedTest(APeer, AProof, SpeedPacket(scBusy, AHeader.Id, 0));
      Exit;
    end;
    Prepare(APeer, AHeader.Id, AProof);
    if ACommand = scUpload then
      FPhase := spSendReady
    else
      FPhase := spSend;
    Exit;
  end;
  if (FPhase = spIdle) or (APeer <> FPeer) or (AProof <> FProof) or
    not IsEqualGUID(AHeader.Id, FId) or (ANow >= FDeadline) then
    Exit;
  case ACommand of
    scReady:
      if FPhase = spWaitReady then
      begin
        FDeadline := ANow + IDLE_MS;
        FPhase := spSend;
      end;
    scData:
      if FPhase = spReceive then
        ReceiveBlock(AHeader.Value);
    scProgress:
      if Assigned(FComplete) and (FPhase in [spSend, spWaitResult]) and
        (FBlock > 0) and ((AHeader.Value > 0) or not FReceivedProgress) and
        (AHeader.Value <= BLOCK_COUNT * BLOCK_BYTES) then
      begin
        FDeadline := ANow + IDLE_MS;
        FReceivedProgress := True;
        if AHeader.Value > 0 then
          FComplete(psoProgress, AHeader.Value / BYTES_PER_MB);
      end;
    scResult:
      if (FPhase = spWaitResult) and (AHeader.Value > 0) and
        (AHeader.Value <= (BLOCK_COUNT - 1) * IDLE_MS) then
      begin
        FElapsedMs := AHeader.Value;
        Finish(psoSuccess);
      end;
    scBusy:
      if not HasReply then
        Finish(psoBusy);
  end;
end;

{作用：按 Stable 准入供给随机数据。使用位置：通讯循环的发送阶段。
 实现方法：小批量提交，未接纳的同一块留到下一轮重试。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.SendBlocks;
var
  AIndex: Integer;
begin
  for AIndex := 1 to BLOCKS_PER_PUMP do
  begin
    if Length(FPending) = 0 then
      FPending := SpeedPacket(scData, FId, FBlock);
    if not FCore.SessionNode.TrySendSpeedTest(FPeer, FProof, FPending) then
      Exit;
    FPending := nil;
    FDeadline := GetTickCount64 + IDLE_MS;
    Inc(FBlock);
    if FBlock = BLOCK_COUNT then
    begin
      if Assigned(FComplete) then
        FPhase := spWaitResult
      else
        Finish(psoSuccess);
      Exit;
    end;
  end;
end;

{作用：推进活动测速及期限。使用位置：Netel 通讯所有者循环。
 实现方法：拒绝连接换代，补充数据或发送接收端结果。写入时间：2026-12-19 17:14。}
procedure TNetelPeerSpeedService.Pump;
var
  ANow: UInt64;
begin
  if FPhase = spIdle then
    Exit;
  try
    ANow := GetTickCount64;
    if FCore.SessionNode.SpeedTestProof(FPeer) <> FProof then
      Finish(psoDisconnected)
    else if ANow >= FDeadline then
    begin
      if HasReply then
        Finish(psoTimeout)
      else
        Finish(psoNoReply);
    end
    else
      case FPhase of
        spSendReady:
          if FCore.SessionNode.TrySendSpeedTest(FPeer, FProof, SpeedPacket(scReady, FId, 0)) then
          begin
            FDeadline := ANow + IDLE_MS;
            FPhase := spReceive;
          end;
        spSend:
          SendBlocks;
        spReport:
          if FCore.SessionNode.TrySendSpeedTest(FPeer, FProof,
            SpeedPacket(scResult, FId, FElapsedMs)) then
            Finish(psoSuccess);
      end;
  except
    on AError: Exception do
      Finish(psoFailed);
  end;
end;

end.
