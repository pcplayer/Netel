unit Netel.Voice.Service;

interface

uses
  System.SysUtils, System.SyncObjs, System.JSON, P2P.Application, P2P.SessionManager,
  Netel.Voice.Intf, Netel.Voice.Media, Netel.Voice.Group, NetelV.Protocol;

type
  TNetelVoiceService = class(TInterfacedObject, IVoiceService)
  private
    // 通讯线程独占。Core 和 Wake 归宿主所有，退出前先撤销接线。
    FCore: TP2PApplication;
    FSession: TSessionManager;
    FWake: TEvent;
    FNotify: TVoiceNotify;
    FFactory: IVoicePlatformFactory;
    FView: TVoiceNotice;
    FProof, FDeadline: UInt64;
    FKeys: TVoiceKeys;
    FMedia: TVoiceMedia;
    FGroup: TNetelGroupVoice;
    FRecent: array[0..31] of string;
    FCursor: Integer;
    procedure Publish(AState: TVoiceState; const AText: string);
    procedure Send(const AMethod, APeer, AId: string; AProof: UInt64);
    procedure Signal(const AMethod: string);
    procedure Finish(AText: string; const AMethod: string = '');
    procedure StartMedia;
    procedure Invite(const APeer, AId: string; AProof: UInt64; AParams: TJSONObject);
    function ReceiveControl(const APeer: string; AProof: UInt64; const AText: string): Boolean;
  public
    constructor Create(ACore: TP2PApplication; const AFactory: IVoicePlatformFactory;
      AWake: TEvent; ANotify: TVoiceNotify;
      const ACapture: IVoicePlatformFactory = nil; const ARender: IVoicePlatformFactory = nil);
    destructor Destroy; override;
    procedure Call(const APeer: string);
    procedure Accept(const ACallId: string);
    procedure Reject(const ACallId: string);
    procedure HangUp(const ACallId: string);
    procedure Toggle(const ACallId: string; AAction: TVoiceAction);
    procedure Group(const AGroup: string);
    procedure Floor(const ACall, AFloor: string);
    procedure LeaveGroup(const ACall: string);
    procedure Pump;
    function Snapshot: TVoiceNotice;
  end;

implementation

uses
  System.Classes, System.NetEncoding, P2P.Json, mormot.crypt.core;

const
  RING_MS = 30000;
  FORMAT_OPUS = 'opus/48000/1/20';
  INVITE_METHOD = 'voice.invite';
  ANSWER_METHOD = 'voice.answer';
  READY_METHOD = 'voice.ready';
  RING_METHOD = 'voice.ringing';
  BUSY_METHOD = 'voice.busy';
  REJECT_METHOD = 'voice.reject';
  END_METHOD = 'voice.end';

{作用：读取单向媒体密钥。使用位置：邀请和接听。
 实现方法：校验 Base64 长度、规范编码与非零内容。写入时间：2026-12-11 21:35。}
function ReadKey(AParams: TJSONObject; out AKey: TNetelVKey): Boolean;
var
  AText: string;
  ABytes: TBytes;
  AZero: TNetelVKey;
begin
  Result := False;
  if not AParams.TryGetValue<string>('key', AText) or (Length(AText) <> 44) then
    Exit;
  try
    ABytes := TNetEncoding.Base64.DecodeStringToBytes(AText);
    if (Length(ABytes) <> SizeOf(AKey)) or
      (TNetEncoding.Base64.EncodeBytesToString(ABytes) <> AText) then
      Exit;
    Move(ABytes[0], AKey, SizeOf(AKey));
    FillChar(ABytes[0], Length(ABytes), 0);
    AZero := Default(TNetelVKey);
    Result := not CompareMem(@AKey, @AZero, SizeOf(AKey));
  except
    on AError: EEncodingError do
      Exit(False);
  end;
end;

{作用：安装语音信令入口。使用位置：通讯线程初始化。
 实现方法：只登记本实例的控制回调。写入时间：2026-12-11 21:35。}
constructor TNetelVoiceService.Create(ACore: TP2PApplication;
  const AFactory: IVoicePlatformFactory; AWake: TEvent; ANotify: TVoiceNotify;
  const ACapture, ARender: IVoicePlatformFactory);
begin
  inherited Create;
  FCore := ACore;
  FSession := ACore.SessionNode;
  FWake := AWake;
  FNotify := ANotify;
  FFactory := AFactory;
  if Assigned(ACapture) and Assigned(ARender) then
    FGroup := TNetelGroupVoice.Create(ACore, ACapture, ARender, AWake, ANotify);
  FSession.VoiceControl := ReceiveControl;
end;

{作用：关闭服务。使用位置：通讯所有者退出。
 实现方法：停止新通知，先解绑媒体再交还宿主资源。写入时间：2026-12-11 21:35。}
destructor TNetelVoiceService.Destroy;
begin
  FNotify := nil;
  if Assigned(FSession) then
    FSession.VoiceControl := nil;
  FGroup.Free;
  Finish('');
  inherited Destroy;
end;

{作用：读取状态副本。使用位置：通讯线程诊断。
 实现方法：复制值记录。写入时间：2026-12-11 21:35。}
function TNetelVoiceService.Snapshot: TVoiceNotice;
begin
  Result := FView;
end;

{作用：发布状态。使用位置：控制状态迁移。
 实现方法：回调只传递可展示数据。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Publish(AState: TVoiceState; const AText: string);
begin
  FView.State := AState;
  FView.Text := AText;
  if Assigned(FNotify) then
    FNotify(FView);
end;

{作用：发送可靠控制通知。使用位置：会话协商或忙线。
 实现方法：在当前认证代次内发送，密钥不写入日志。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Send(const AMethod, APeer, AId: string; AProof: UInt64);
var
  AMessage, AParams: TJSONObject;
  ABytes: TBytes;
begin
  if (AProof = 0) or not FSession.MatchesRpcProof(APeer, AProof) then
    raise EInvalidOpException.Create('语音连接认证已失效');
  AMessage := TJSONObject.Create;
  try
    AMessage.AddPair('jsonrpc', '2.0');
    AMessage.AddPair('method', AMethod);
    AParams := TJSONObject.Create;
    AMessage.AddPair('params', AParams);
    AParams.AddPair('v', '1');
    AParams.AddPair('call', AId);
    if AMethod = INVITE_METHOD then
      AParams.AddPair('codec', FORMAT_OPUS);
    if (AMethod = INVITE_METHOD) or (AMethod = ANSWER_METHOD) then
    begin
      SetLength(ABytes, SizeOf(FKeys.Send));
      Move(FKeys.Send, ABytes[0], Length(ABytes));
      AParams.AddPair('key', TNetEncoding.Base64.EncodeBytesToString(ABytes));
      FillChar(ABytes[0], Length(ABytes), 0);
    end;
    FSession.SendRpc(APeer, srkRequest, AMessage.ToJSON, AProof);
  finally
    AMessage.Free;
  end;
end;

{作用：向本轮对端发送信令。使用位置：双方协商。
 实现方法：固定使用本轮身份和认证代次。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Signal(const AMethod: string);
begin
  Send(AMethod, FView.Peer, FView.CallId, FProof);
end;

{作用：结束当前通话。使用位置：取消、拒绝、故障或挂断。
 实现方法：先撤销短回调，等待音频线程退出再清密钥。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Finish(AText: string; const AMethod: string);
begin
  if Assigned(FMedia) then
  begin
    FSession.UnbindDatagram(FView.Peer, VOICE_DATAGRAM_CHANNEL);
    FreeAndNil(FMedia);
  end;
  if AMethod <> '' then
    try
      Signal(AMethod);
    except
      // 已掉线或发送队列不可用，对方按连接或媒体超时结束。
    end;
  if FView.CallId <> '' then
  begin
    FRecent[FCursor] := FView.CallId;
    FCursor := (FCursor + 1) mod Length(FRecent);
  end;
  FillChar(FKeys, SizeOf(FKeys), 0);
  FProof := 0;
  FDeadline := 0;
  FView.Audio := Default(TVoiceAudioStatus);
  Publish(vsIdle, AText);
  FView.CallId := '';
  FView.Peer := '';
end;

{作用：发起私聊语音。使用位置：好友操作。
 实现方法：只在认证好友连接上生成新通话和发送密钥。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Call(const APeer: string);
var
  AKey: string;
begin
  if (FView.State <> vsIdle) or (Assigned(FGroup) and FGroup.Active) then
    Exit;
  FView.Peer := APeer;
  try
    FProof := FSession.DesktopProof(APeer, AKey);
    if (FProof = 0) or not FCore.IsVerifiedFriend(APeer) then
      raise EInvalidOpException.Create('请先与在线好友建立已认证的加密连接');
    FView.CallId := NewId;
    TAesPrng.Main.FillRandom(@FKeys.Send, SizeOf(FKeys.Send));
    Signal(INVITE_METHOD);
    FDeadline := TThread.GetTickCount64 + RING_MS;
    Publish(vsCalling, '正在呼叫…');
  except
    on AError: Exception do
      Finish(AError.Message);
  end;
end;

{作用：接听指定来电。使用位置：本地确认。
 实现方法：生成反方向密钥，等待主叫确认后才打开麦克风。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Accept(const ACallId: string);
begin
  if (FView.State <> vsIncoming) or (FView.CallId <> ACallId) then
    Exit;
  try
    TAesPrng.Main.FillRandom(@FKeys.Send, SizeOf(FKeys.Send));
    Signal(ANSWER_METHOD);
    FDeadline := TThread.GetTickCount64 + VOICE_TIMEOUT_MS;
    Publish(vsAnswering, '正在接通…');
  except
    on AError: Exception do
      Finish(AError.Message, END_METHOD);
  end;
end;

{作用：拒绝来电。使用位置：本地拒接。
 实现方法：过时的点击无效。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Reject(const ACallId: string);
begin
  if (FView.State = vsIncoming) and (FView.CallId = ACallId) then
    Finish('', REJECT_METHOD);
end;

{作用：取消或挂断。使用位置：本地通话窗口。
 实现方法：仅关闭匹配的会话。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.HangUp(const ACallId: string);
begin
  if (FView.State <> vsIdle) and (FView.CallId = ACallId) then
    Finish('', END_METHOD);
end;

{作用：启动音频传输。使用位置：应答确认。
 实现方法：先登记本轮接收队列，再启动音频线程。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.StartMedia;
begin
  if CompareMem(@FKeys.Send, @FKeys.Receive, SizeOf(TNetelVKey)) then
    raise EInvalidOpException.Create('语音方向密钥重复');
  FMedia := TVoiceMedia.Create(FFactory, StringToGUID(FView.CallId), FKeys, FWake);
  FSession.BindDatagram(FView.Peer, VOICE_DATAGRAM_CHANNEL, FProof, FMedia.Enqueue);
  FMedia.Start;
  FDeadline := 0;
  Publish(vsConnected, '通话中');
end;

{作用：处理邀请。使用位置：认证好友来电。
 实现方法：检查已结束通话和忙线，验证参数后再通知界面。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Invite(const APeer, AId: string; AProof: UInt64; AParams: TJSONObject);
var
  AValue: string;
  AReceive: TNetelVKey;
begin
  for AValue in FRecent do
    if AValue = AId then
      Exit;
  if (FView.State <> vsIdle) or (Assigned(FGroup) and FGroup.Active) then
  begin
    if (FView.Peer <> APeer) or (FView.CallId <> AId) or (FProof <> AProof) then
      Send(BUSY_METHOD, APeer, AId, AProof)
    else if FView.State = vsIncoming then
      Signal(RING_METHOD);
    Exit;
  end;
  if not AParams.TryGetValue<string>('codec', AValue) or (AValue <> FORMAT_OPUS) or
    not ReadKey(AParams, AReceive) then
    Exit;
  Send(RING_METHOD, APeer, AId, AProof);
  FView.Peer := APeer;
  FView.CallId := AId;
  FKeys.Receive := AReceive;
  FProof := AProof;
  FDeadline := TThread.GetTickCount64 + RING_MS;
  Publish(vsIncoming, '邀请你进行语音通话');
end;

{作用：分派语音通知。使用位置：Session 0 通讯线程。
 实现方法：识别命名空间后核对来源和本轮 ID，拒绝跨代次或错序操作。写入时间：2026-12-11 21:35。}
function TNetelVoiceService.ReceiveControl(const APeer: string; AProof: UInt64;
  const AText: string): Boolean;
var
  AMessage, AParams: TJSONObject;
  AMethod, AId, AValue: string;
begin
  Result := False;
  if not AText.Contains('voice.') then
    Exit;
  AMessage := ParseObject(AText);
  if not Assigned(AMessage) then
    Exit;
  try
    if not AMessage.TryGetValue<string>('method', AMethod) or not AMethod.StartsWith('voice.') then
      Exit;
    Result := True;
    if not AMessage.TryGetValue<string>('jsonrpc', AValue) or (AValue <> '2.0') or
      not AMessage.TryGetValue<TJSONObject>('params', AParams) or not Assigned(AParams) or
      not AParams.TryGetValue<string>('v', AValue) or (AValue <> '1') or
      not AParams.TryGetValue<string>('call', AId) or not ValidId(AId) or
      (AProof = 0) or (FSession.DesktopProof(APeer, AValue) <> AProof) or
      not FCore.IsVerifiedFriend(APeer) then
      Exit;
    try
      if AMethod.StartsWith('voice.group.') then
      begin
        if Assigned(FGroup) and (FView.State = vsIdle) then
          FGroup.Receive(APeer, AMethod, AId, AProof, AParams);
      end
      else if AMethod = INVITE_METHOD then
        Invite(APeer, AId, AProof, AParams)
      else if (APeer = FView.Peer) and (AProof = FProof) and (AId = FView.CallId) then
      begin
        if AMethod = END_METHOD then
          Finish('对方已结束通话')
        else if FView.State = vsCalling then
        begin
          if AMethod = BUSY_METHOD then
            Finish('对方正在通话')
          else if AMethod = REJECT_METHOD then
            Finish('对方已拒接')
          else if AMethod = RING_METHOD then
            Publish(vsCalling, '等待对方接听…')
          else if (AMethod = ANSWER_METHOD) and ReadKey(AParams, FKeys.Receive) then
          begin
            Signal(READY_METHOD);
            StartMedia;
          end;
        end
        else if (FView.State = vsAnswering) and (AMethod = READY_METHOD) then
          StartMedia;
      end;
    except
      on AError: Exception do
        if (APeer = FView.Peer) and (AId = FView.CallId) and (AProof = FProof) then
          Finish(AError.Message, END_METHOD);
    end;
  finally
    AMessage.Free;
  end;
end;

{作用：转交本机处理开关。使用位置：通讯线程收到界面命令。
 实现方法：拒绝已结束或上一轮通话的操作。写入时间：2026-12-11 23:27。}
procedure TNetelVoiceService.Toggle(const ACallId: string; AAction: TVoiceAction);
begin
  if (FView.State = vsConnected) and (FView.CallId = ACallId) and
    FView.Audio.Available and (AAction in [vaEcho, vaNoise, vaGain]) then
    FMedia.Toggle(AAction);
end;

{作用：处理 Group 群语音命令。使用位置：通讯线程。
 实现方法：交给群语音对象校验和执行。写入时间：2026-12-12 01:00。}
procedure TNetelVoiceService.Group(const AGroup: string);
begin
  if Assigned(FGroup) and (FView.State = vsIdle) then
    FGroup.Enter(AGroup);
end;

{作用：处理 Floor 群语音命令。使用位置：通讯线程。
 实现方法：交给群语音对象校验和执行。写入时间：2026-12-12 01:00。}
procedure TNetelVoiceService.Floor(const ACall, AFloor: string);
begin
  if Assigned(FGroup) then
    FGroup.Floor(ACall, AFloor);
end;

{作用：处理 LeaveGroup 群语音命令。使用位置：通讯线程。
 实现方法：交给群语音对象校验和执行。写入时间：2026-12-12 01:00。}
procedure TNetelVoiceService.LeaveGroup(const ACall: string);
begin
  if Assigned(FGroup) then
    FGroup.Leave(ACall);
end;

{作用：推进通话。使用位置：通讯所有者每轮。
 实现方法：核对连接、超时和后台故障，音频数据报只尝试发送一次。写入时间：2026-12-11 21:35。}
procedure TNetelVoiceService.Pump;
var
  AData: TBytes;
  AKey: string;
  AIndex: Integer;
begin
  if Assigned(FGroup) then
    FGroup.Pump;
  if FView.State = vsIdle then
    Exit;
  try
    if (FSession.DesktopProof(FView.Peer, AKey) <> FProof) or
      not FCore.IsVerifiedFriend(FView.Peer) then
      Finish('语音连接已断开')
    else if (FDeadline <> 0) and (TThread.GetTickCount64 >= FDeadline) then
      Finish('语音呼叫超时', END_METHOD)
    else if Assigned(FMedia) then
    begin
      if FMedia.ReadStatus(FView.Audio) and Assigned(FNotify) then
        FNotify(FView);
      if FMedia.Finished then
        Finish(FMedia.ErrorText, END_METHOD)
      else
        for AIndex := 1 to VOICE_WINDOW do
        begin
          if not FMedia.Pop(AData) then
            Break;
          FSession.TrySendProtectedDatagram(FView.Peer, VOICE_DATAGRAM_CHANNEL, FProof, AData);
        end;
    end;
  except
    on AError: Exception do
      Finish(AError.Message, END_METHOD);
  end;
end;

end.
