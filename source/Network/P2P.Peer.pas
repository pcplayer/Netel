unit P2P.Peer;

interface

uses
  System.SysUtils, System.SyncObjs, P2P.Peer.Intf;

type
  TPeer = class(TInterfacedObject, IPeer)
  private
    FLock, FProfileWrite: TCriticalSection;
    FProfile: TPeerProfile;
    FProfileChanged: Boolean;
    FProfileFriends: TFunc<TArray<string>>;
    FProfileOnline: TFunc<string, Boolean>;
    FProfileNotify: TPeerProfileNotice;
    FId: string;
    FEndpoint: TPeerEndpoint;
    function GetId: string;
    function GetEndpoint: TPeerEndpoint;
    procedure SetEndpoint(const AValue: TPeerEndpoint);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Initialize(const AId: string; const AEndpoint: TPeerEndpoint);
    function GetProfile: TPeerProfile;
    function UpdateProfile(const AProfile: TPeerProfile; AFields: TPeerProfileFields;
      const APersist: TProc<TPeerProfile> = nil): Boolean;
    procedure ConfigureProfileNotices(const AFriends: TFunc<TArray<string>>;
      const AOnline: TFunc<string, Boolean>; ANotify: TPeerProfileNotice);
    procedure PumpProfileNotices;
    procedure Reset;
  end;

function EncodePeerProfile(const AProfile: TPeerProfile): string;
function DecodePeerProfile(const AId, AText: string; out AProfile: TPeerProfile): Boolean;
function ValidPeerAvatar(const AEncoded: string): Boolean;

implementation

uses
  System.JSON, System.NetEncoding, P2P.Protocol;

{作用：建立 Peer 对象和端点保护锁。
 使用位置：Peer 专用接口工厂创建对象时。
 实现方法：初始化同步对象，身份由 Initialize 设置。
 写入时间：2026-11-18 00:20。}
constructor TPeer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FProfileWrite := TCriticalSection.Create;
end;

{作用：释放 Peer 对象持有的锁。
 使用位置：最后一个接口引用释放时。
 实现方法：释放同步对象，再执行基类析构。
 写入时间：2026-11-18 00:20。}
destructor TPeer.Destroy;
begin
  FProfileWrite.Free;
  FLock.Free;
  inherited Destroy;
end;

{作用：取得 Peer 的稳定身份。
 使用位置：上层按照身份定位 Peer 时。
 实现方法：在锁内复制字符串。
 写入时间：2026-11-18 00:20。}
function TPeer.GetId: string;
begin
  FLock.Acquire;
  try
    Result := FId;
  finally
    FLock.Release;
  end;
end;

{作用：取得当前网络端点。
 使用位置：发送层准备目的 IP 和端口时。
 实现方法：在锁内复制整个端点记录。
 写入时间：2026-11-18 00:20。}
function TPeer.GetEndpoint: TPeerEndpoint;
begin
  FLock.Acquire;
  try
    Result := FEndpoint;
  finally
    FLock.Release;
  end;
end;

{作用：更新 Peer 的网络端点。
 使用位置：配置或握手确认端点变化时。
 实现方法：在锁内整体替换记录，不改变身份。
 写入时间：2026-11-18 00:20。}
procedure TPeer.SetEndpoint(const AValue: TPeerEndpoint);
begin
  FLock.Acquire;
  try
    FEndpoint := AValue;
  finally
    FLock.Release;
  end;
end;

{作用：为新借出的对象设置稳定身份和端点。
 使用位置：Peer 工厂借出实例之后。
 实现方法：检查身份非空且对象未初始化，并在锁内一次设置两个字段。
 写入时间：2026-11-18 00:20。}
procedure TPeer.Initialize(const AId: string; const AEndpoint: TPeerEndpoint);
begin
  if AId = '' then
    raise EArgumentException.Create('Peer ID must not be empty');
  FLock.Acquire;
  try
    if FId <> '' then
      raise EArgumentException.Create('Peer is already initialized');
    FId := AId;
    FEndpoint := AEndpoint;
  finally
    FLock.Release;
  end;
end;

{作用：清除复用对象上的旧 Peer 数据。
 使用位置：Peer 工厂的复用重置回调。
 实现方法：在锁内清空身份和端点，不持有外部对象引用。
 写入时间：2026-11-18 00:20。}
procedure TPeer.Reset;
begin
  FLock.Acquire;
  try
    FId := '';
    FProfile := Default(TPeerProfile);
    FProfileFriends := nil;
    FProfileOnline := nil;
    FProfileNotify := nil;
    FProfileChanged := False;
    FEndpoint := Default(TPeerEndpoint);
  finally
    FLock.Release;
  end;
end;

{作用：读取同一版本的 Peer 资料。使用位置：界面快照、握手、发现和资料应答。
 实现方法：短锁内复制整组字段。写入时间：2026-12-20。}
function TPeer.GetProfile: TPeerProfile;
begin
  FLock.Acquire;
  try
    Result := FProfile;
    Result.PeerId := FId;
  finally
    FLock.Release;
  end;
end;

{作用：合并并提交 Peer 资料。使用位置：本机编辑、启动恢复和远端同步。
 实现方法：按写入锁串行合并和持久化，成功后以短锁发布。写入时间：2026-12-20。}
function TPeer.UpdateProfile(const AProfile: TPeerProfile; AFields: TPeerProfileFields;
  const APersist: TProc<TPeerProfile>): Boolean;
var
  APrevious, ANext: TPeerProfile;
begin
  FProfileWrite.Acquire;
  try
    APrevious := GetProfile;
    ANext := APrevious;
    if pfName in AFields then
      ANext.Name := AProfile.Name;
    if pfSlogan in AFields then
      ANext.Slogan := AProfile.Slogan;
    if pfAvatar in AFields then
      ANext.Encoded := AProfile.Encoded;
    Result := (ANext.Name <> APrevious.Name) or (ANext.Slogan <> APrevious.Slogan) or
      (ANext.Encoded <> APrevious.Encoded);
    if not Result then
      Exit;
    if Assigned(APersist) then
      APersist(ANext);
    FLock.Acquire;
    try
      ANext.PeerId := '';
      FProfile := ANext;
      FProfileChanged := Assigned(FProfileNotify);
    finally
      FLock.Release;
    end;
  finally
    FProfileWrite.Release;
  end;
end;

{作用：为本机 Peer 接入好友范围及发送入口。使用位置：应用组装和关闭。
 实现方法：仅保存回调，不执行网络操作。写入时间：2026-12-20。}
procedure TPeer.ConfigureProfileNotices(const AFriends: TFunc<TArray<string>>;
  const AOnline: TFunc<string, Boolean>; ANotify: TPeerProfileNotice);
begin
  FLock.Acquire;
  try
    FProfileFriends := AFriends;
    FProfileOnline := AOnline;
    if Assigned(AFriends) and Assigned(AOnline) then
      FProfileNotify := ANotify
    else
      FProfileNotify := nil;
    FProfileChanged := False;
  finally
    FLock.Release;
  end;
end;

{作用：通知当前在线的已确认好友。使用位置：通讯所有者循环。
 实现方法：合并待通知的变更，在锁外读取在线状态并发出通知。写入时间：2026-12-20。}
procedure TPeer.PumpProfileNotices;
var
  AFriends: TFunc<TArray<string>>;
  AOnline: TFunc<string, Boolean>;
  ANotify: TPeerProfileNotice;
  APeerId: string;
begin
  FLock.Acquire;
  try
    if not FProfileChanged then
      Exit;
    FProfileChanged := False;
    AFriends := FProfileFriends;
    AOnline := FProfileOnline;
    ANotify := FProfileNotify;
  finally
    FLock.Release;
  end;
  for APeerId in AFriends() do
    if AOnline(APeerId) then
      ANotify(APeerId);
end;

{作用：编码 Peer 资料。使用位置：RPC 应答和持久化。
 实现方法：沿用名字、签名及头像三个 JSON 字段。写入时间：2026-12-20。}
function EncodePeerProfile(const AProfile: TPeerProfile): string;
var
  AJson: TJSONObject;
begin
  AJson := TJSONObject.Create;
  try
    AJson.AddPair('name', TJSONString.Create(AProfile.Name));
    AJson.AddPair('slogan', TJSONString.Create(AProfile.Slogan));
    AJson.AddPair('avatar', TJSONString.Create(AProfile.Encoded));
    Result := AJson.ToJSON;
  finally
    AJson.Free;
  end;
end;

{作用：验证头像大小和 JPEG 格式。使用位置：资料写入和解码。
 实现方法：允许空头像，校验非空头像的编码、长度和尺寸。写入时间：2026-12-20。}
function ValidPeerAvatar(const AEncoded: string): Boolean;
var
  AImage: TBytes;
begin
  if AEncoded = '' then
    Exit(True);
  if Length(AEncoded) > 65536 then
    Exit(False);
  try
    AImage := TNetEncoding.Base64.DecodeStringToBytes(AEncoded);
  except
    on EConvertError do
      Exit(False);
  end;
  Result := (Length(AImage) <= FRIEND_AVATAR_MAX_BYTES) and
    IsChatJpeg(AImage, FRIEND_AVATAR_PIXELS);
end;

{作用：解码已确定来源的 Peer 资料。使用位置：缓存恢复和资料拉取。
 实现方法：验证原协议字段和长度，身份取自调用方确认的来源。写入时间：2026-12-20。}
function DecodePeerProfile(const AId, AText: string; out AProfile: TPeerProfile): Boolean;
var
  AJson: TJSONValue;
begin
  AProfile := Default(TPeerProfile);
  if (AText = '') or (TEncoding.UTF8.GetByteCount(AText) >= FRIEND_PROFILE_MAX_BYTES) then
    Exit(False);
  AJson := TJSONObject.ParseJSONValue(AText);
  try
    Result := (AJson is TJSONObject) and
      AJson.TryGetValue<string>('name', AProfile.Name) and
      AJson.TryGetValue<string>('slogan', AProfile.Slogan) and
      AJson.TryGetValue<string>('avatar', AProfile.Encoded) and
      (Trim(AProfile.Name) <> '') and
      (TEncoding.UTF8.GetByteCount(AProfile.Name) <= FRIEND_PROFILE_NAME_MAX_BYTES) and
      (TEncoding.UTF8.GetByteCount(AProfile.Slogan) <= FRIEND_PROFILE_SLOGAN_MAX_BYTES) and
      not AProfile.Name.Contains(#13) and not AProfile.Name.Contains(#10) and
      not AProfile.Slogan.Contains(#13) and not AProfile.Slogan.Contains(#10) and
      ValidPeerAvatar(AProfile.Encoded);
    if Result then
      AProfile.PeerId := AId;
  finally
    AJson.Free;
  end;
end;

end.
