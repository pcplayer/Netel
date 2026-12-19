unit Netel.Voice.Group;

interface

uses
  System.Classes, System.SysUtils, System.SyncObjs, System.JSON, System.Generics.Collections,
  P2P.Application, P2P.SessionManager, P2P.Chat.Intf, Netel.Voice.Intf,
  Netel.Voice.Media, NetelV.Protocol;

type
  TGroupVoiceLink = record
    Proof: UInt64;
    JoinRequest: string;
    Key: TNetelVKey;
  end;

  TGroupVoicePacket = record
    Peer: string;
    Proof, Tick: UInt64;
    Data: TBytes;
  end;

  TNetelGroupVoice = class
  private
    // 通讯线程拥有房间和话权。UDP 回调只追加有界队列。
    FCore: TP2PApplication;
    FSession: TSessionManager;
    FCapture, FRender: IVoicePlatformFactory;
    FWake: TEvent;
    FNotify: TVoiceNotify;
    FView: TVoiceNotice;
    FGroup, FOwner, FRequest: string;
    FProof, FDeadline, FLastMedia, FChatVersion: UInt64;
    FChat: TChatInfo;
    FLinks: TDictionary<string, TGroupVoiceLink>;
    FInput: TThreadedQueue<TGroupVoicePacket>;
    FMedia: TVoiceMedia;
    FKey: TNetelVKey;
    FReplay: TNetelVReplayWindow;
    function IsOwner: Boolean;
    function CanUsePeer(const APeer: string; AProof: UInt64): Boolean;
    function LoadChat(const AId: string): Boolean;
    procedure Publish(AState: TVoiceState; const AText: string);
    procedure Send(const APeer, AMethod, ACall, ARequest: string; AProof: UInt64;
      const AKey: TNetelVKey);
    procedure Enqueue(const APeer: string; AProof: UInt64; const AData: TBytes);
    procedure StartMedia;
    procedure ChangeFloor(const ASpeaker: string);
    procedure RemovePeer(const APeer: string);
    procedure ForwardAudio(const AData: TBytes);
    procedure PumpAudio;
    procedure Finish(const AText: string; ANotifyPeers: Boolean);
  public
    constructor Create(ACore: TP2PApplication; const ACapture, ARender: IVoicePlatformFactory;
      AWake: TEvent; ANotify: TVoiceNotify);
    destructor Destroy; override;
    function Active: Boolean;
    procedure Enter(const AGroup: string);
    procedure Floor(const ACall, AFloor: string);
    procedure Leave(const ACall: string);
    function Receive(const APeer, AMethod, ACall: string; AProof: UInt64;
      AParams: TJSONObject): Boolean;
    procedure Pump;
  end;

implementation

uses
  System.StrUtils, System.NetEncoding, P2P.Json, mormot.crypt.core;

const
  MAX_ROOM_MEMBERS = 12;
  JOIN_TIMEOUT_MS = 5000;
  MEDIA_MAX_AGE_MS = 120;
  GROUP_PREFIX = 'voice.group.';
  JOIN_METHOD = GROUP_PREFIX + 'join';
  JOINED_METHOD = GROUP_PREFIX + 'joined';
  TAKE_METHOD = GROUP_PREFIX + 'take';
  RELEASE_METHOD = GROUP_PREFIX + 'release';
  LEAVE_METHOD = GROUP_PREFIX + 'leave';
  STATE_METHOD = GROUP_PREFIX + 'state';
  END_METHOD = GROUP_PREFIX + 'end';

{作用：创建群语音服务。使用位置：通讯线程组装。
 实现方法：按需开启设备，建立 UDP 入站队列。写入时间：2026-12-12 01:00。}
constructor TNetelGroupVoice.Create(ACore: TP2PApplication;
  const ACapture, ARender: IVoicePlatformFactory; AWake: TEvent; ANotify: TVoiceNotify);
begin
  inherited Create;
  FCore := ACore;
  FSession := ACore.SessionNode;
  FCapture := ACapture;
  FRender := ARender;
  FWake := AWake;
  FNotify := ANotify;
  FLinks := TDictionary<string, TGroupVoiceLink>.Create;
  FInput := TThreadedQueue<TGroupVoicePacket>.Create(VOICE_WINDOW, 0, 0);
end;

{作用：释放本房间资源。使用位置：通讯线程退出。
 实现方法：先解绑 UDP 再释放队列。写入时间：2026-12-12 01:00。}
destructor TNetelGroupVoice.Destroy;
begin
  FNotify := nil;
  if Active then
    Finish('', True);
  FInput.Free;
  FLinks.Free;
  inherited;
end;

{作用：判断房间是否占用语音服务。使用位置：私聊互斥。
 实现方法：加入等待也视为占用。写入时间：2026-12-12 01:00。}
function TNetelGroupVoice.Active: Boolean;
begin
  Result := FGroup <> '';
end;

{作用：识别房间协调者。使用位置：控制和媒体分发。
 实现方法：只有聊天群主具有协调权。写入时间：2026-12-12 01:00。}
function TNetelGroupVoice.IsOwner: Boolean;
begin
  Result := FOwner = FCore.Chat.LocalId;
end;

{作用：读取有效群聊。使用位置：进入房间及成员变更。
 实现方法：校验本机仍在群内并保留当前聊天快照。写入时间：2026-12-12 01:00。}
function TNetelGroupVoice.LoadChat(const AId: string): Boolean;
var
  AChat: TChatInfo;
begin
  for AChat in FCore.Chat.Chats do
    if (AChat.Id = AId) and AChat.IsGroup and not AChat.Closed and
      MatchStr(FCore.Chat.LocalId, AChat.Members) then
    begin
      FChat := AChat;
      FChatVersion := FCore.Chat.Version;
      Exit(True);
    end;
  Result := False;
end;

{作用：检查群成员连接。使用位置：每次控制操作与房间巡检。
 实现方法：同时验证成员、好友身份和认证代次。写入时间：2026-12-12 01:00。}
function TNetelGroupVoice.CanUsePeer(const APeer: string; AProof: UInt64): Boolean;
var
  AKey: string;
begin
  Result := (AProof <> 0) and MatchStr(APeer, FChat.Members) and
    (FSession.DesktopProof(APeer, AKey) = AProof) and FCore.IsVerifiedFriend(APeer);
end;

{作用：发布界面快照。使用位置：加入、退出和话权变化。
 实现方法：仅交付值记录。写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Publish(AState: TVoiceState; const AText: string);
begin
  FView.State := AState;
  FView.Text := AText;
  FView.Speaking := FView.Speaker = FCore.Chat.LocalId;
  if Assigned(FNotify) then
    FNotify(FView);
end;

{作用：发送群语音信令。使用位置：通讯所有者。
 实现方法：使用现有 Session 0 控制通道，状态按连接附带密钥。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Send(const APeer, AMethod, ACall, ARequest: string;
  AProof: UInt64; const AKey: TNetelVKey);
var
  AMessage, AParams: TJSONObject;
  ABytes: TBytes;
begin
  AMessage := TJSONObject.Create;
  try
    AMessage.AddPair('jsonrpc', '2.0');
    AMessage.AddPair('method', AMethod);
    AParams := TJSONObject.Create;
    AMessage.AddPair('params', AParams);
    AParams.AddPair('v', '1');
    AParams.AddPair('call', ACall);
    AParams.AddPair('group', FGroup);
    AParams.AddPair('floor', FView.Floor);
    if ARequest <> '' then
      AParams.AddPair('request', ARequest);
    if (AMethod = JOINED_METHOD) or (AMethod = STATE_METHOD) then
    begin
      AParams.AddPair('speaker', FView.Speaker);
      if FView.Speaker <> '' then
      begin
        SetLength(ABytes, SizeOf(AKey));
        Move(AKey, ABytes[0], SizeOf(AKey));
        AParams.AddPair('key', TNetEncoding.Base64.EncodeBytesToString(ABytes));
        FillChar(ABytes[0], Length(ABytes), 0);
      end;
    end;
    FSession.SendRpc(APeer, srkRequest, AMessage.ToJSON, AProof);
  finally
    AMessage.Free;
  end;
end;

{作用：从群聊进入语音。使用位置：群语音按钮。
 实现方法：群主开启房间，成员等待群主回应。写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Enter(const AGroup: string);
var
  AKey: string;
begin
  if Active or not LoadChat(AGroup) then
    Exit;
  FGroup := AGroup;
  FOwner := FChat.Owner;
  FView := Default(TVoiceNotice);
  FView.GroupCall := True;
  FView.GroupTitle := FChat.Title;
  FView.Peer := FOwner;
  FView.CallId := NewId;
  try
    if IsOwner then
      ChangeFloor('')
    else
    begin
      FProof := FSession.DesktopProof(FOwner, AKey);
      if not CanUsePeer(FOwner, FProof) then
        raise EInvalidOpException.Create('需要与群主建立已认证的好友连接');
      FRequest := FView.CallId;
      FDeadline := TThread.GetTickCount64 + JOIN_TIMEOUT_MS;
      Send(FOwner, JOIN_METHOD, FRequest, '', FProof, FKey);
      Publish(vsCalling, '正在加入群语音…');
    end;
  except
    on AError: Exception do
      Finish(AError.Message, False);
  end;
end;

{作用：交付媒体密文。使用位置：UDP 接收回调。
 实现方法：不访问房间状态，仅检查包大小并交给通讯线程。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Enqueue(const APeer: string; AProof: UInt64; const AData: TBytes);
var
  APacket: TGroupVoicePacket;
begin
  if (Length(AData) <= NetelVTunnelOverhead + SizeOf(TVoiceHeader)) or
    (Length(AData) > NetelVTunnelOverhead + SizeOf(TVoiceHeader) + VOICE_MAX_PACKET) then
    Exit;
  APacket.Peer := APeer;
  APacket.Proof := AProof;
  APacket.Tick := TThread.GetTickCount64;
  APacket.Data := AData;
  if (FInput.PushItem(APacket) = wrSignaled) and Assigned(FWake) then
    FWake.SetEvent;
end;

{作用：打开当前话权所需的音频方向。使用位置：收到新状态。
 实现方法：更换话权即回收旧队列及播放缓冲。写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.StartMedia;
var
  AKeys: TVoiceKeys;
  AFactory: IVoicePlatformFactory;
  ASending: Boolean;
begin
  FreeAndNil(FMedia);
  FReplay := Default(TNetelVReplayWindow);
  FLastMedia := TThread.GetTickCount64;
  if FView.Speaker = '' then
  begin
    Publish(vsConnected, '等待发言');
    Exit;
  end;
  ASending := FView.Speaker = FCore.Chat.LocalId;
  if ASending then
    AFactory := FCapture
  else
    AFactory := FRender;
  AKeys.Send := FKey;
  AKeys.Receive := FKey;
  FMedia := TVoiceMedia.Create(AFactory, StringToGUID(FView.Floor), AKeys, FWake,
    ASending, not ASending);
  FMedia.Start;
  if ASending then
    Publish(vsConnected, '你正在发言')
  else
    Publish(vsConnected, '正在收听');
end;

{作用：由群主切换话权。使用位置：申请、释放和断线。
 实现方法：为每条链路换新密钥，并以新 GUID 隔离乱序包。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.ChangeFloor(const ASpeaker: string);
var
  APeer: string;
  ALink: TGroupVoiceLink;
begin
  if FLinks.ContainsKey(FView.Speaker) then
    FSession.UnbindDatagram(FView.Speaker, GROUP_VOICE_DATAGRAM_CHANNEL);
  FView.Floor := NewId;
  FView.Speaker := ASpeaker;
  TAesPrng.Main.FillRandom(@FKey, SizeOf(FKey));
  for APeer in FLinks.Keys.ToArray do
  begin
    ALink := FLinks[APeer];
    if not CanUsePeer(APeer, ALink.Proof) then
    begin
      RemovePeer(APeer);
      Continue;
    end;
    TAesPrng.Main.FillRandom(@ALink.Key, SizeOf(ALink.Key));
    FLinks[APeer] := ALink;
    if APeer = ASpeaker then
    begin
      FKey := ALink.Key;
      FSession.BindDatagram(APeer, GROUP_VOICE_DATAGRAM_CHANNEL, ALink.Proof, Enqueue);
    end;
    try
      Send(APeer, STATE_METHOD, FView.CallId, '', ALink.Proof, ALink.Key);
    except
      RemovePeer(APeer);
      if APeer = ASpeaker then
      begin
        ChangeFloor('');
        Exit;
      end;
    end;
  end;
  StartMedia;
end;

{作用：移除监听绑定。使用位置：离开及连接失效。
 实现方法：撤销成员的接收回调和链路密钥。写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.RemovePeer(const APeer: string);
begin
  FSession.UnbindDatagram(APeer, GROUP_VOICE_DATAGRAM_CHANNEL);
  FLinks.Remove(APeer);
end;

{作用：申请或交还话权。使用位置：群语音窗口。
 实现方法：要求房间和话权 GUID 都匹配，拒绝迟到的操作。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Floor(const ACall, AFloor: string);
var
  AMethod: string;
begin
  if (FView.State <> vsConnected) or (FView.CallId <> ACall) or (FView.Floor <> AFloor) then
    Exit;
  try
    if FView.Speaker = '' then
    begin
      if IsOwner then
        ChangeFloor(FCore.Chat.LocalId)
      else
        Send(FOwner, TAKE_METHOD, ACall, '', FProof, FKey);
    end
    else if FView.Speaker = FCore.Chat.LocalId then
    begin
      if IsOwner then
        ChangeFloor('')
      else
      begin
        FreeAndNil(FMedia);
        AMethod := RELEASE_METHOD;
        Send(FOwner, AMethod, ACall, '', FProof, FKey);
      end;
    end;
  except
    on AError: Exception do
      Finish(AError.Message, True);
  end;
end;

{作用：结束指定房间或本机参与。使用位置：关闭语音窗口。
 实现方法：校验当前房间，离开由群主确认或检测。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Leave(const ACall: string);
begin
  if Active and (ACall = FView.CallId) then
    Finish('', True);
end;

{作用：释放群语音会话。使用位置：退出、故障或断线。
 实现方法：结束音频线程，撤销绑定并尽力通知在线成员。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Finish(const AText: string; ANotifyPeers: Boolean);
var
  APeer: string;
  ALink: TGroupVoiceLink;
begin
  FreeAndNil(FMedia);
  if IsOwner then
  begin
    for APeer in FLinks.Keys.ToArray do
    begin
      ALink := FLinks[APeer];
      if ANotifyPeers and CanUsePeer(APeer, ALink.Proof) then
        try
          Send(APeer, END_METHOD, FView.CallId, '', ALink.Proof, ALink.Key);
        except
          // 对端断线会由认证代次检查收尾。
        end;
      RemovePeer(APeer);
    end;
  end
  else
  begin
    FSession.UnbindDatagram(FOwner, GROUP_VOICE_DATAGRAM_CHANNEL);
    if ANotifyPeers and CanUsePeer(FOwner, FProof) then
      try
        Send(FOwner, LEAVE_METHOD, FView.CallId, '', FProof, FKey);
      except
        // 群主还会检查连接和媒体有效期。
      end;
  end;
  FGroup := '';
  FOwner := '';
  FRequest := '';
  FProof := 0;
  FDeadline := 0;
  FillChar(FKey, SizeOf(FKey), 0);
  Publish(vsIdle, AText);
  FView := Default(TVoiceNotice);
end;

{作用：处理已认证群语音控制。使用位置：Session 0 通知。
 实现方法：群主裁决，成员只接受群主状态。写入时间：2026-12-12 01:00。}
function TNetelGroupVoice.Receive(const APeer, AMethod, ACall: string; AProof: UInt64;
  AParams: TJSONObject): Boolean;
var
  AGroup, AFloor, ASpeaker, ARequest, AEncoded: string;
  ALink: TGroupVoiceLink;
  ABytes: TBytes;
begin
  Result := AMethod.StartsWith(GROUP_PREFIX);
  if not Result or not Active or not AParams.TryGetValue<string>('group', AGroup) or
    (AGroup <> FGroup) or not LoadChat(AGroup) or (FOwner <> FChat.Owner) or
    not CanUsePeer(APeer, AProof) then
    Exit;
  if IsOwner then
  begin
    if AMethod = JOIN_METHOD then
    begin
      if not FLinks.TryGetValue(APeer, ALink) then
      begin
        if FLinks.Count >= MAX_ROOM_MEMBERS - 1 then
          Exit;
        ALink := Default(TGroupVoiceLink);
        TAesPrng.Main.FillRandom(@ALink.Key, SizeOf(ALink.Key));
      end
      else if ALink.Proof <> AProof then
        Exit;
      ALink.Proof := AProof;
      ALink.JoinRequest := ACall;
      FLinks.AddOrSetValue(APeer, ALink);
      Send(APeer, JOINED_METHOD, FView.CallId, ACall, AProof, ALink.Key);
      Exit;
    end;
    if not FLinks.TryGetValue(APeer, ALink) or (ALink.Proof <> AProof) or
      ((ACall <> FView.CallId) and not ((AMethod = LEAVE_METHOD) and
        (ACall = ALink.JoinRequest))) then
      Exit;
    if AMethod = LEAVE_METHOD then
    begin
      RemovePeer(APeer);
      if APeer = FView.Speaker then
        ChangeFloor('');
    end
    else if AParams.TryGetValue<string>('floor', AFloor) and (AFloor = FView.Floor) then
    begin
      if (AMethod = TAKE_METHOD) and (FView.Speaker = '') then
        ChangeFloor(APeer)
      else if (AMethod = RELEASE_METHOD) and (FView.Speaker = APeer) then
        ChangeFloor('');
    end;
    Exit;
  end;
  if (APeer <> FOwner) or (AProof <> FProof) then
    Exit;
  if AMethod = JOINED_METHOD then
  begin
    if (FRequest = '') or not AParams.TryGetValue<string>('request', ARequest) or
      (ARequest <> FRequest) then
      Exit;
  end
  else if (FRequest <> '') or (ACall <> FView.CallId) then
    Exit;
  if AMethod = END_METHOD then
  begin
    Finish('群主已结束群语音', False);
    Exit;
  end;
  if not ((AMethod = JOINED_METHOD) or (AMethod = STATE_METHOD)) or
    not AParams.TryGetValue<string>('speaker', ASpeaker) or
    ((ASpeaker <> '') and not ValidId(ASpeaker)) or
    not AParams.TryGetValue<string>('floor', AFloor) or not ValidId(AFloor) or
    (AFloor = FView.Floor) then
    Exit;
  if ASpeaker <> '' then
  begin
    if not AParams.TryGetValue<string>('key', AEncoded) or (Length(AEncoded) <> 44) then
      Exit;
    try
      ABytes := TNetEncoding.Base64.DecodeStringToBytes(AEncoded);
    except
      on EEncodingError do
        Exit;
    end;
    if Length(ABytes) <> SizeOf(FKey) then
      Exit;
    Move(ABytes[0], FKey, SizeOf(FKey));
    FillChar(ABytes[0], Length(ABytes), 0);
  end;
  if FRequest <> '' then
    FSession.BindDatagram(FOwner, GROUP_VOICE_DATAGRAM_CHANNEL, AProof, Enqueue);
  FView.CallId := ACall;
  FView.Floor := AFloor;
  FView.Speaker := ASpeaker;
  FRequest := '';
  FDeadline := 0;
  StartMedia;
end;

{作用：向听众分发音频。使用位置：群主通讯线程。
 实现方法：先认证本轮发言密文，再按各听众链路密钥重新加密。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.ForwardAudio(const AData: TBytes);
var
  APlain, ASealed: TBytes;
  AHeader: TVoiceHeader;
  ASequence, ALocalSequence: UInt64;
  ALink: TPair<string, TGroupVoiceLink>;
begin
  if not OpenNetelVTunnel(FKey, FReplay, AData, APlain) or
    (Length(APlain) <= SizeOf(AHeader)) then
    Exit;
  Move(APlain[0], AHeader, SizeOf(AHeader));
  Move(AData[0], ASequence, SizeOf(ASequence));
  if (AHeader.Version <> 1) or not IsEqualGUID(AHeader.CallId, StringToGUID(FView.Floor)) or
    (AHeader.Timestamp <> Cardinal((ASequence - 1) * VOICE_SAMPLES)) then
    Exit;
  FLastMedia := TThread.GetTickCount64;
  if not FView.Speaking then
    FMedia.Enqueue(FView.Speaker, 0, AData);
  for ALink in FLinks do
    if ALink.Key <> FView.Speaker then
    begin
      ALocalSequence := ASequence - 1;
      ASealed := SealNetelVTunnel(ALink.Value.Key, ALocalSequence, APlain);
      FSession.TrySendProtectedDatagram(ALink.Key, GROUP_VOICE_DATAGRAM_CHANNEL,
        ALink.Value.Proof, ASealed);
    end;
end;

{作用：推进有界媒体队列。使用位置：房间运行期间。
 实现方法：只接收当前发言者或群主的同代次数据，过时包直接舍弃。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.PumpAudio;
var
  AIndex: Integer;
  APacket: TGroupVoicePacket;
  AData: TBytes;
  ALink: TGroupVoiceLink;
begin
  for AIndex := 1 to VOICE_WINDOW do
  begin
    if FInput.PopItem(APacket) <> wrSignaled then
      Break;
    if not Assigned(FMedia) or FView.Speaking or
      (TThread.GetTickCount64 - APacket.Tick > MEDIA_MAX_AGE_MS) then
      Continue;
    if IsOwner then
    begin
      if (APacket.Peer = FView.Speaker) and FLinks.TryGetValue(APacket.Peer, ALink) and
        (APacket.Proof = ALink.Proof) then
        ForwardAudio(APacket.Data);
    end
    else if (APacket.Peer = FOwner) and (APacket.Proof = FProof) then
      FMedia.Enqueue(APacket.Peer, APacket.Proof, APacket.Data);
  end;
  if not Assigned(FMedia) or not FView.Speaking then
    Exit;
  for AIndex := 1 to VOICE_WINDOW do
  begin
    if not FMedia.Pop(AData) then
      Break;
    if IsOwner then
      ForwardAudio(AData)
    else
      FSession.TrySendProtectedDatagram(FOwner, GROUP_VOICE_DATAGRAM_CHANNEL, FProof, AData);
  end;
end;

{作用：巡检房间和音频。使用位置：通讯线程每轮。
 实现方法：先撤销失效成员和话权，再处理实时数据。
 写入时间：2026-12-12 01:00。}
procedure TNetelGroupVoice.Pump;
var
  APeer, AErrorText: string;
begin
  if not Active then
    Exit;
  try
    if ((FChatVersion <> FCore.Chat.Version) and not LoadChat(FGroup)) or
      (FOwner <> FChat.Owner) then
    begin
      Finish('群聊成员资格已失效', True);
      Exit;
    end;
    if IsOwner then
    begin
      for APeer in FLinks.Keys.ToArray do
        if not CanUsePeer(APeer, FLinks[APeer].Proof) then
          RemovePeer(APeer);
      if (FView.Speaker <> '') and not FView.Speaking and
        (not FLinks.ContainsKey(FView.Speaker) or
          (TThread.GetTickCount64 - FLastMedia >= VOICE_TIMEOUT_MS)) then
        ChangeFloor('');
    end
    else if not CanUsePeer(FOwner, FProof) then
    begin
      Finish('与群主的连接已断开', False);
      Exit;
    end
    else if (FDeadline <> 0) and (TThread.GetTickCount64 >= FDeadline) then
    begin
      Finish('未能加入群语音，请确认群主已开启房间', False);
      Exit;
    end;
    if Assigned(FMedia) and FMedia.Finished then
    begin
      AErrorText := FMedia.ErrorText;
      if IsOwner then
      begin
        ChangeFloor('');
        Publish(vsConnected, AErrorText);
      end
      else
        Finish(AErrorText, True);
      Exit;
    end;
    PumpAudio;
  except
    on AError: Exception do
      Finish(AError.Message, True);
  end;
end;

end.
