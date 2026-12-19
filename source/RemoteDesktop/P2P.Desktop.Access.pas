unit P2P.Desktop.Access;

interface

uses
  System.SysUtils, System.Generics.Collections;

type
  TDesktopAccessMode = (damView, damControl);
  TDesktopAccessDecision = (dadAllowed, dadUnavailable, dadUntrusted,
    dadNeedsApproval, dadInvalidScope, dadGroupActive, dadControllerBusy);

  // 由本机验证当前连接后填写，网络负载不得提供这些事实。
  TDesktopPeerProof = record
    PeerId: TGUID;
    PublicKey: string;
    ConnectionProof: UInt64;
    Encrypted, Authenticated, IsFriend: Boolean;
  end;

  TDesktopAccessGrant = record
    PeerId: TGUID;
    PublicKey, DisplayId: string;
    Mode: TDesktopAccessMode;
    Disabled, Rdp: Boolean;
    ExpiresUtc: TDateTime; // 0 表示持续有效至本机撤销。
  end;

  TDesktopAccessLease = record
    Id: TGUID;
    DisplayId: string;
    Mode: TDesktopAccessMode;
  end;

  // 全部方法与状态由通讯线程独占。跨线程调用通过上层命令队列。
  TDesktopAccess = class
  private type
    TActiveLease = record
      Lease: TDesktopAccessLease;
      Peer: TDesktopPeerProof;
      GroupId: TGUID;
      ExpiresUtc: TDateTime;
      Preauthorized: Boolean;
    end;
  private
    FGrants: TDictionary<TGUID, TDesktopAccessGrant>;
    FActive: TDictionary<TGUID, TActiveLease>;
    FGroupExcluded: TDictionary<TGUID, Byte>;
    FControllerId, FGroupId: TGUID;
    FGroupDisplayId: string;
    FDesktopAvailable, FPaused: Boolean;
    procedure StopAll;
    procedure StopMatching(const AMatches: TFunc<TActiveLease, Boolean>);
    procedure ExpireController(ANowUtc: TDateTime);
    function Ready: Boolean;
    function PeerTrusted(const APeer: TDesktopPeerProof): Boolean;
    function OpenLease(const APeer: TDesktopPeerProof; const ADisplayId: string;
      AMode: TDesktopAccessMode; const AGroupId: TGUID;
      AExpiresUtc, ANowUtc: TDateTime; APreauthorized: Boolean;
      out ALease: TDesktopAccessLease): TDesktopAccessDecision;
  public
    constructor Create;
    destructor Destroy; override;
    procedure SaveGrant(const AGrant: TDesktopAccessGrant);
    procedure RevokeGrant(const APeerId: TGUID);
    procedure SetDesktopAvailable(AAvailable: Boolean);
    procedure SetPaused(APaused: Boolean);
    function TryStartGroup(const AGroupId: TGUID; const ADisplayId: string;
      ANowUtc: TDateTime): Boolean;
    procedure StopGroup;
    procedure RemoveGroupViewer(const APeerId: TGUID);
    function OpenGranted(const APeer: TDesktopPeerProof; AMode: TDesktopAccessMode;
      ANowUtc: TDateTime; out ALease: TDesktopAccessLease): TDesktopAccessDecision;
    // 仅由本机已确认的临时分享、邀请接受或群聊加入入口调用。
    function OpenApproved(const APeer: TDesktopPeerProof; const ADisplayId: string;
      AMode: TDesktopAccessMode; const AGroupId: TGUID; AGroupMember: Boolean;
      AExpiresUtc, ANowUtc: TDateTime; out ALease: TDesktopAccessLease): TDesktopAccessDecision;
    function IsAllowed(const ALeaseId: TGUID; const APeer: TDesktopPeerProof;
      const ADisplayId: string; AMode: TDesktopAccessMode; AGroupMember: Boolean;
      ANowUtc: TDateTime): Boolean;
    procedure DropControl(const ALeaseId: TGUID);
    procedure StopSession(const ALeaseId: TGUID);
    procedure StopPeer(const APeerId: TGUID);
    procedure ExpireSessions(ANowUtc: TDateTime);
  end;

implementation

{作用：检查本机授权或会话是否仍在有效期内。
 使用位置：准入、互斥和运行期校验。
 实现方法：零表示无到期时间，其余使用 UTC 作绝对比较。
 写入时间：2026-12-10 11:05。}
function IsCurrent(AExpiresUtc, ANowUtc: TDateTime): Boolean;
begin
  Result := (AExpiresUtc = 0) or (AExpiresUtc > ANowUtc);
end;

{作用：创建一个尚未开放访问的本机授权服务。
 使用位置：本机通讯工作线程启动时。
 实现方法：分开保存本机授权、活动许可和群聊移除记录。
 写入时间：2026-12-10 11:05。}
constructor TDesktopAccess.Create;
begin
  inherited Create;
  FGrants := TDictionary<TGUID, TDesktopAccessGrant>.Create;
  FActive := TDictionary<TGUID, TActiveLease>.Create;
  FGroupExcluded := TDictionary<TGUID, Byte>.Create;
end;

{作用：销毁本机授权服务。
 使用位置：通讯所有者结束时。
 实现方法：释放会话和授权表。
 写入时间：2026-12-10 11:05。}
destructor TDesktopAccess.Destroy;
begin
  FGroupExcluded.Free;
  FActive.Free;
  FGrants.Free;
  inherited Destroy;
end;

{作用：停止符合条件的访问许可。
 使用位置：撤销、群聊结束或连接关闭时。
 实现方法：先保存待检查的键，再按许可逐个移除。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.StopMatching(const AMatches: TFunc<TActiveLease, Boolean>);
var
  AId: TGUID;
begin
  for AId in FActive.Keys.ToArray do
    if AMatches(FActive[AId]) then
      StopSession(AId);
end;

{作用：清除本次所有开放的访问。
 使用位置：本机暂停或桌面不可用时。
 实现方法：撤销活动许可及群分享，保留本机预授权。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.StopAll;
begin
  FActive.Clear;
  FControllerId := TGUID.Empty;
  FGroupId := TGUID.Empty;
  FGroupDisplayId := '';
  FGroupExcluded.Clear;
end;

{作用：记录本机是否能提供屏幕。
 使用位置：交互桌面建立、锁屏或采集源失效时。
 实现方法：立即清除不可用桌面的所有活动许可。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.SetDesktopAvailable(AAvailable: Boolean);
begin
  FDesktopAvailable := AAvailable;
  if not AAvailable then
    StopAll;
end;

{作用：设置本机暂停远程访问状态。
 使用位置：分享端状态条操作。
 实现方法：暂停时使旧许可全部失效，恢复时可建立新会话。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.SetPaused(APaused: Boolean);
begin
  FPaused := APaused;
  if APaused then
    StopAll;
end;

{作用：检查本机当前是否开放桌面访问。
 使用位置：发放和使用许可之前。
 实现方法：同时核对桌面可用及暂停状态。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.Ready: Boolean;
begin
  Result := FDesktopAvailable and not FPaused;
end;

{作用：核对调用者提交的当前已验证身份。
 使用位置：桌面准入和运行期许可检查。
 实现方法：只接受具备公钥和连接证明的加密认证 Peer。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.PeerTrusted(const APeer: TDesktopPeerProof): Boolean;
begin
  Result := APeer.Encrypted and APeer.Authenticated and
    not IsEqualGUID(APeer.PeerId, TGUID.Empty) and
    (APeer.PublicKey <> '') and (APeer.ConnectionProof <> 0);
end;

{作用：添加或替换由本机显式设置的预授权。
 使用位置：好友授权设置保存或从本机存储载入时。
 实现方法：验证记录并清除由旧授权产生的会话。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.SaveGrant(const AGrant: TDesktopAccessGrant);
begin
  if IsEqualGUID(AGrant.PeerId, TGUID.Empty) or (AGrant.PublicKey = '') or
    (AGrant.DisplayId = '') or not (AGrant.ExpiresUtc >= 0) then
    raise EArgumentException.Create('Invalid desktop access grant');
  RevokeGrant(AGrant.PeerId);
  FGrants.AddOrSetValue(AGrant.PeerId, AGrant);
end;

{作用：撤销预授权和该授权产生的活动访问。
 使用位置：本机好友详情的撤销入口。
 实现方法：删除授权并清理该 Peer 的预授权许可。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.RevokeGrant(const APeerId: TGUID);
begin
  if not FGrants.ContainsKey(APeerId) then
    Exit;
  FGrants.Remove(APeerId);
  StopMatching(
    function(AActive: TActiveLease): Boolean
    begin
      Result := AActive.Preauthorized and IsEqualGUID(AActive.Peer.PeerId, APeerId);
    end);
end;

{作用：开始一场可由群成员加入的只读分享。
 使用位置：分享端确认向全群分享后。
 实现方法：同一时刻开放一个群，当前控制必须先结束或降级。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.TryStartGroup(const AGroupId: TGUID; const ADisplayId: string;
  ANowUtc: TDateTime): Boolean;
begin
  ExpireController(ANowUtc);
  Result := Ready and (ADisplayId <> '') and not IsEqualGUID(AGroupId, TGUID.Empty) and
    IsEqualGUID(FControllerId, TGUID.Empty) and
    (IsEqualGUID(FGroupId, TGUID.Empty) or
    (IsEqualGUID(FGroupId, AGroupId) and (FGroupDisplayId = ADisplayId)));
  if Result then
  begin
    FGroupId := AGroupId;
    FGroupDisplayId := ADisplayId;
  end;
end;

{作用：结束当前群聊分享。
 使用位置：分享端暂停、停止或切换群时。
 实现方法：清除开放群、成员剔除状态和该群的许可。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.StopGroup;
begin
  if IsEqualGUID(FGroupId, TGUID.Empty) then
    Exit;
  StopMatching(
    function(AActive: TActiveLease): Boolean
    begin
      Result := IsEqualGUID(AActive.GroupId, FGroupId);
    end);
  FGroupId := TGUID.Empty;
  FGroupDisplayId := '';
  FGroupExcluded.Clear;
end;

{作用：结束某位观看者在当前群分享中的访问。
 使用位置：本机移除观看者或群成员资格撤回时。
 实现方法：撤销其群许可，并阻止同一场分享中重新加入。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.RemoveGroupViewer(const APeerId: TGUID);
begin
  if IsEqualGUID(FGroupId, TGUID.Empty) then
    Exit;
  FGroupExcluded.AddOrSetValue(APeerId, 0);
  StopMatching(
    function(AActive: TActiveLease): Boolean
    begin
      Result := IsEqualGUID(AActive.GroupId, FGroupId) and
        IsEqualGUID(AActive.Peer.PeerId, APeerId);
    end);
end;

{作用：按本机保存的授权直接打开一个新会话。
 使用位置：对方发起预授权直连时。
 实现方法：校验好友、公钥、权限和期限，从保存记录选定显示器。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.OpenGranted(const APeer: TDesktopPeerProof; AMode: TDesktopAccessMode;
  ANowUtc: TDateTime; out ALease: TDesktopAccessLease): TDesktopAccessDecision;
var
  AGrant: TDesktopAccessGrant;
begin
  ALease := Default(TDesktopAccessLease);
  if not Ready then
    Exit(dadUnavailable);
  if not PeerTrusted(APeer) or not APeer.IsFriend then
    Exit(dadUntrusted);
  if not FGrants.TryGetValue(APeer.PeerId, AGrant) or (AGrant.PublicKey <> APeer.PublicKey) or
    AGrant.Disabled or (Ord(AMode) > Ord(AGrant.Mode)) or not IsCurrent(AGrant.ExpiresUtc, ANowUtc) then
    Exit(dadNeedsApproval);
  Result := OpenLease(APeer, AGrant.DisplayId, AMode, TGUID.Empty, AGrant.ExpiresUtc,
    ANowUtc, True, ALease);
end;

{作用：为本机明确批准的临时访问建立新许可。
 使用位置：邀请接受、协助确认或加入当前群分享。
 实现方法：按私聊和群聊核对范围，再分配独立会话。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.OpenApproved(const APeer: TDesktopPeerProof; const ADisplayId: string;
  AMode: TDesktopAccessMode; const AGroupId: TGUID; AGroupMember: Boolean;
  AExpiresUtc, ANowUtc: TDateTime; out ALease: TDesktopAccessLease): TDesktopAccessDecision;
begin
  ALease := Default(TDesktopAccessLease);
  if not Ready then
    Exit(dadUnavailable);
  if not PeerTrusted(APeer) then
    Exit(dadUntrusted);
  if IsEqualGUID(AGroupId, TGUID.Empty) then
  begin
    if not (AExpiresUtc > ANowUtc) then
      Exit(dadInvalidScope);
  end
  else if not AGroupMember or not IsEqualGUID(AGroupId, FGroupId) or
    (ADisplayId <> FGroupDisplayId) or (AMode <> damView) or
    FGroupExcluded.ContainsKey(APeer.PeerId) then
    Exit(dadInvalidScope);
  Result := OpenLease(APeer, ADisplayId, AMode, AGroupId, AExpiresUtc, ANowUtc,
    False, ALease);
end;

{作用：分配当前连接独立的会话许可。
 使用位置：预授权或本机批准流程通过身份校验后。
 实现方法：用随机会话 ID 绑定当前连接，控制席位与群聊分享互斥。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.OpenLease(const APeer: TDesktopPeerProof; const ADisplayId: string;
  AMode: TDesktopAccessMode; const AGroupId: TGUID;
  AExpiresUtc, ANowUtc: TDateTime; APreauthorized: Boolean;
  out ALease: TDesktopAccessLease): TDesktopAccessDecision;
var
  AActive: TActiveLease;
  AId: TGUID;
begin
  ALease := Default(TDesktopAccessLease);
  if (ADisplayId = '') or not IsCurrent(AExpiresUtc, ANowUtc) then
    Exit(dadInvalidScope);
  if AMode = damControl then
  begin
    if not IsEqualGUID(FGroupId, TGUID.Empty) then
      Exit(dadGroupActive);
    ExpireController(ANowUtc);
    if not IsEqualGUID(FControllerId, TGUID.Empty) then
      Exit(dadControllerBusy);
  end;
  if CreateGUID(AId) <> 0 then
    raise EInOutError.Create('Could not allocate desktop access ID');
  AActive.Lease.Id := AId;
  AActive.Lease.Mode := AMode;
  AActive.Lease.DisplayId := ADisplayId;
  AActive.Peer := APeer;
  AActive.GroupId := AGroupId;
  AActive.ExpiresUtc := AExpiresUtc;
  AActive.Preauthorized := APreauthorized;
  FActive.Add(AId, AActive);
  if AMode = damControl then
    FControllerId := AId;
  ALease := AActive.Lease;
  Result := dadAllowed;
end;

{作用：确认当前会话仍可观看或发送输入。
 使用位置：发送画面与接收输入前，且每次使用最新连接身份。
 实现方法：核对会话、显示器、证明、权限及群或好友状态。
 写入时间：2026-12-10 11:05。}
function TDesktopAccess.IsAllowed(const ALeaseId: TGUID; const APeer: TDesktopPeerProof;
  const ADisplayId: string; AMode: TDesktopAccessMode; AGroupMember: Boolean;
  ANowUtc: TDateTime): Boolean;
var
  AActive: TActiveLease;
begin
  Result := False;
  if not Ready or not PeerTrusted(APeer) or not FActive.TryGetValue(ALeaseId, AActive) then
    Exit;
  if not IsEqualGUID(AActive.Peer.PeerId, APeer.PeerId) or
    (AActive.Peer.PublicKey <> APeer.PublicKey) or
    (AActive.Peer.ConnectionProof <> APeer.ConnectionProof) or
    (ADisplayId <> AActive.Lease.DisplayId) or (Ord(AMode) > Ord(AActive.Lease.Mode)) or
    not IsCurrent(AActive.ExpiresUtc, ANowUtc) then
    Exit;
  if AActive.Preauthorized and not APeer.IsFriend then
    Exit;
  if not IsEqualGUID(AActive.GroupId, TGUID.Empty) and
    (not AGroupMember or not IsEqualGUID(AActive.GroupId, FGroupId)) then
    Exit;
  Result := (AMode = damView) or IsEqualGUID(ALeaseId, FControllerId);
end;

{作用：把指定控制会话降为只读。
 使用位置：分享者选择撤销控制而保留观看时。
 实现方法：更新现有许可级别并释放控制席位。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.DropControl(const ALeaseId: TGUID);
var
  AActive: TActiveLease;
begin
  if not IsEqualGUID(ALeaseId, FControllerId) or not FActive.TryGetValue(ALeaseId, AActive) then
    Exit;
  AActive.Lease.Mode := damView;
  FActive.AddOrSetValue(ALeaseId, AActive);
  FControllerId := TGUID.Empty;
end;

{作用：终止指定会话。
 使用位置：结束本次、断连清理或有效期届满。
 实现方法：从活动表清除会话并释放关联控制席位。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.StopSession(const ALeaseId: TGUID);
begin
  FActive.Remove(ALeaseId);
  if IsEqualGUID(ALeaseId, FControllerId) then
    FControllerId := TGUID.Empty;
end;

{作用：清理某 Peer 现有的会话。
 使用位置：Peer 被屏蔽、离线或认证通道失效时。
 实现方法：删除该 Peer 的许可，保存的授权由撤销入口管理。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.StopPeer(const APeerId: TGUID);
begin
  StopMatching(
    function(AActive: TActiveLease): Boolean
    begin
      Result := IsEqualGUID(AActive.Peer.PeerId, APeerId);
    end);
end;

{作用：释放已经过期的控制席位。
 使用位置：尝试开始群分享或分配控制席位前。
 实现方法：检查占有席位的许可，过期时直接停止该许可。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.ExpireController(ANowUtc: TDateTime);
var
  AActive: TActiveLease;
begin
  if FActive.TryGetValue(FControllerId, AActive) and not IsCurrent(AActive.ExpiresUtc, ANowUtc) then
    StopSession(FControllerId);
end;

{作用：清理过期访问许可。
 使用位置：通讯工作线程定期回收失效会话。
 实现方法：只清理到期的临时运行状态，保存记录可供界面显示。
 写入时间：2026-12-10 11:05。}
procedure TDesktopAccess.ExpireSessions(ANowUtc: TDateTime);
begin
  StopMatching(
    function(AActive: TActiveLease): Boolean
    begin
      Result := not IsCurrent(AActive.ExpiresUtc, ANowUtc);
    end);
end;

end.
