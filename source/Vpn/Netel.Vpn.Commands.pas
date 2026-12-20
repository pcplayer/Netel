unit Netel.Vpn.Commands;

interface

uses
  P2P.Application, P2P.Settings, Netel.Vpn.Bridge;

type
  TVpnOperation = (voConnect, voDisconnect, voConfigure);

procedure SuggestVpnAddresses(var AParams: TNetelVpnParameters; const ALocalId, APeer: string);
function ApplyVpnOperation(ACore: TP2PApplication; var ABridge: TNetelVpnBridge;
  AOperation: TVpnOperation; const APeer: string; const AOriginal: TSettingsSnapshot; const AInput: TNetelVpnParameters;
  ANotice: TNetelVpnNotice; out AChanges: TArray<string>): TSettingsSnapshot;

implementation

uses
  System.SysUtils, P2P.Json, NetelV.Protocol;

{作用：为首次连接提供镜像地址。使用位置：好友 VPN 参数窗。
 实现方法：只在两端地址均为空时按 GUID 排序分配建议值。写入时间：2026-12-11 10:07。}
procedure SuggestVpnAddresses(var AParams: TNetelVpnParameters; const ALocalId, APeer: string);
const
  FIRST_IP = '10.253.244.1';
  SECOND_IP = '10.253.244.2';
begin
  if (AParams.LocalIp <> '') or (AParams.PeerIp <> '') then
    Exit;
  if CompareStr(UpperCase(ALocalId), UpperCase(APeer)) < 0 then
  begin
    AParams.LocalIp := FIRST_IP;
    AParams.PeerIp := SECOND_IP;
  end
  else
  begin
    AParams.LocalIp := SECOND_IP;
    AParams.PeerIp := FIRST_IP;
  end;
end;

{作用：提交好友 VPN 操作。使用位置：通讯线程的菜单命令和双端回归测试。
 实现方法：保存地址与授权分离，连接和断开只操作当前会话。
 写入时间：2026-12-11 10:07。}
function ApplyVpnOperation(ACore: TP2PApplication; var ABridge: TNetelVpnBridge;
  AOperation: TVpnOperation; const APeer: string; const AOriginal: TSettingsSnapshot; const AInput: TNetelVpnParameters;
  ANotice: TNetelVpnNotice; out AChanges: TArray<string>): TSettingsSnapshot;
var
  AParams: TNetelVpnParameters;
  ACheck: TNetelVStart;
  APort: Word;
  ALocalId: string;
begin
  AChanges := nil;
  Result := AOriginal;
  if not Assigned(ABridge) or not SameText(ABridge.Parameters.PeerId, AInput.PeerId) then
    raise EInvalidOpException.Create('VPN 状态已变化，请重新打开菜单。');
  ALocalId := ACore.Chat.LocalId;
  APort := ACore.WorkingParameters.BoundPort;
  if not ValidId(APeer) or SameText(ALocalId, APeer) then
    raise EArgumentException.Create('请选择其他好友。');
  if AOperation = voDisconnect then
  begin
    if not SameText(ABridge.Parameters.PeerId, APeer) then
      raise EInvalidOpException.Create('此好友未连接。');
    ABridge.Disconnect;
    Exit;
  end;
  if (AInput.PeerId <> '') or not ACore.IsVerifiedFriend(APeer) then
    raise EInvalidOpException.Create('请确认好友身份，并先断开已有 VPN。');
  AParams := AInput;
  if (AOperation = voConnect) and not AOriginal.HasBaseline then
  begin
    AParams := ACore.Settings.NetelVpn;
    AParams.PeerId := '';
  end;
  if not ValidVpnEndpoints(AParams, APort, ACheck) then
    raise EArgumentException.Create('请使用两个不同的私有 IPv4 地址和独立的 NetelV 端口。');
  if (AOperation = voConfigure) or (AParams.Port <> ABridge.Parameters.Port) or
    (AParams.LocalIp <> ABridge.Parameters.LocalIp) or (AParams.PeerIp <> ABridge.Parameters.PeerIp) then
  begin
    if (AOperation = voConfigure) or AOriginal.HasBaseline then
    begin
      AChanges := ['NetelVPort=' + IntToStr(AParams.Port), 'NetelVpnLocalIp=' + AParams.LocalIp,
        'NetelVpnPeerIp=' + AParams.PeerIp, 'NetelVpnPeer='];
      Result := ACore.Settings.SaveEdits(AOriginal, AChanges);
    end;
    FreeAndNil(ABridge);
    ABridge := TNetelVpnBridge.Create(ACore, AParams, ANotice);
    if Assigned(ANotice) then
      ANotice('');
  end;
  if AOperation = voConnect then
    ABridge.Connect(APeer);
end;

end.
