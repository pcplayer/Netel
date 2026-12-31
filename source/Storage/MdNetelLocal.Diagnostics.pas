unit MdNetelLocal.Diagnostics;

interface

uses
  MdNetelLocal;

type
  // 只由隔离验证程序引用，不链接到 Netel 或 DelphiP2P。
  TMdNetelLocalDiagnostics = class helper for TMdNetelLocal
  public
    class function OpenFixture(const APath, ALibrary: string; ACreate: Boolean = False): TMdNetelLocal; static;
    procedure CreateLegacyPeer(const AId: string);
    procedure SeedLegacyAccess(const AUserId, APeer, ADirectory: string);
    function DetachLocalIdentity(const APeer: string): Boolean;
    function InvalidateRoster(const AAccount: string): Boolean;
    function HasUntrustedKey(const APeer, AKey: string): Boolean;
    function HasDelivery(const AAuthor, APeer: string): Boolean;
    procedure InstallChatFault;
    procedure SetChatFault(AEnabled: Boolean);
    function ChatFaultCount: Int64;
    function StoredGroupName(const AGroup: string): string;
    function SingleAttachment: Int64;
    procedure VerifyDesignMetadata;
    procedure VerifyControlBalance;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Variants, Data.DB, FireDAC.Comp.Client, FireDAC.Stan.Param,
  P2P.Blog.Data, P2P.Blog.Intf;

{作用：打开专用测试库。使用位置：升级、异常与字段验证。
 实现方法：复用同库临界区，按要求新建或仅打开，不执行应用升级。写入时间：2026-12-30 18:49。}
class function TMdNetelLocalDiagnostics.OpenFixture(const APath, ALibrary: string; ACreate: Boolean): TMdNetelLocal;
begin
  if ACreate then
    Result := TMdNetelLocal.OpenConnection(APath, ALibrary, 'Create', False)
  else
    Result := TMdNetelLocal.OpenConnection(APath, ALibrary, 'Open', False);
end;

{作用：准备旧版节点表。使用位置：发现服务升级验证。
 实现方法：建不含角色标志的表并保存一条节点。写入时间：2026-12-30 18:49。}
procedure TMdNetelLocalDiagnostics.CreateLegacyPeer(const AId: string);
begin
  RunSQL('create table P2P_PEER (PEER_ID char(38) not null primary key, ' +
    'PEER_NAME varchar(120), LAN_IP varchar(15), LAN_PORT integer, WAN_IP varchar(15), ' +
    'WAN_PORT integer, ADDED_AT timestamp default current_timestamp not null, ' +
    'IS_FRIEND boolean default false not null)');
  RunSQL('insert into P2P_PEER (PEER_ID, PEER_NAME) values (?, ?)', [AId, 'Legacy']);
end;

{作用：准备旧版目录权限。使用位置：账号升级验证。
 实现方法：保留用户同名分类，插入两种旧授权。写入时间：2026-12-30 18:49。}
procedure TMdNetelLocalDiagnostics.SeedLegacyAccess(const AUserId, APeer, ADirectory: string);
var
  AId: string;
  AScope: Integer;
begin
  RunSQL('update BLOG_CATEGORY set CATEGORY_ID=? where CATEGORY_ID=?', [AUserId, BLOG_PRIVATE_ID]);
  for AScope in [0, 3] do
  begin
    AId := NewBlogId;
    RunSQL('insert into FILE_SHARE (SHARE_ID, SHARE_NAME, LOCAL_FOLDER, SHARE_SCOPE) ' +
      'values (?, ?, ?, ?)', [AId, 'old', ADirectory, AScope]);
    RunSQL('insert into FILE_SHARE_PEER (SHARE_ID, PEER_ID) values (?,?)', [AId, APeer]);
  end;
end;

{作用：模拟早期已加入设备。使用位置：重复注册验证。
 实现方法：按指定设备清除本机绑定。写入时间：2026-12-30 18:49。}
function TMdNetelLocalDiagnostics.DetachLocalIdentity(const APeer: string): Boolean;
begin
  Result := RunSQL('delete from NETEL_LOCAL_IDENTITY where PEER_ID=?', [APeer]) = 1;
end;

{作用：模拟无效名单。使用位置：稳定连接验证。
 实现方法：替换隔离库中一份签名数据。写入时间：2026-12-30 18:49。}
function TMdNetelLocalDiagnostics.InvalidateRoster(const AAccount: string): Boolean;
begin
  Result := RunSQL('update NETEL_ACCOUNT_ROSTER set SIGNED_ROSTER=? where ACCOUNT_ID=?',
    ['invalid-test-roster', AAccount]) = 1;
end;

{作用：检查冲突密钥。使用位置：账号介绍验证。
 实现方法：要求原公钥和非好友标志同时成立。写入时间：2026-12-30 18:49。}
function TMdNetelLocalDiagnostics.HasUntrustedKey(const APeer, AKey: string): Boolean;
begin
  Result := Scalar('select count(*) from P2P_PEER where PEER_ID=? and PUBLIC_KEY=? ' +
    'and IS_FRIEND=false', [APeer, AKey]) = 1;
end;

{作用：检查接收回执。使用位置：离线投递验证。
 实现方法：按来源和接收设备确认唯一回执。写入时间：2026-12-30 18:49。}
function TMdNetelLocalDiagnostics.HasDelivery(const AAuthor, APeer: string): Boolean;
begin
  Result := Scalar('select count(*) from NETEL_ACCOUNT_DELIVERY AD ' +
    'join NETEL_ACCOUNT_MESSAGE M on AD.MESSAGE_ID=M.MESSAGE_ID where M.AUTHOR_PEER=? and AD.PEER_ID=?',
    [AAuthor, APeer]) = 1;
end;

{作用：安装可控写入故障。使用位置：聊天重试验证。
 实现方法：仅在独立接收库创建触发器和计数序列。写入时间：2026-12-30 18:49。}
procedure TMdNetelLocalDiagnostics.InstallChatFault;
begin
  RunSQL('create table CHAT_FAULT_GATE (ENABLED boolean not null)');
  RunSQL('insert into CHAT_FAULT_GATE values (false)');
  RunSQL('create sequence CHAT_FAULT_COUNT');
  RunSQL('create exception CHAT_FAULT ''Chat write fault from isolated test''');
  RunSQL('create trigger CHAT_FAULT_BEFORE_INSERT for CHAT_MESSAGE active before insert as ' +
    'declare variable FAIL_COUNT bigint; begin ' +
    'if (not new.OUTGOING and exists(select 1 from CHAT_FAULT_GATE where ENABLED)) then begin ' +
    'FAIL_COUNT = gen_id(CHAT_FAULT_COUNT, 1); exception CHAT_FAULT; end end');
end;

{作用：开关模拟故障。使用位置：聊天重试验证。
 实现方法：写入触发器门控值。写入时间：2026-12-30 18:49。}
procedure TMdNetelLocalDiagnostics.SetChatFault(AEnabled: Boolean);
begin
  RunSQL('update CHAT_FAULT_GATE set ENABLED = ?', [AEnabled]);
end;

{作用：读取失败次数。使用位置：聊天重试验证。
 实现方法：读取序列当前值。写入时间：2026-12-30 18:49。}
function TMdNetelLocalDiagnostics.ChatFaultCount: Int64;
begin
  Result := Scalar('select gen_id(CHAT_FAULT_COUNT, 0) from RDB$DATABASE');
end;

{作用：核对群名称。使用位置：本机字段验证。
 实现方法：直接读取名称列，排除名单缓存的干扰。写入时间：2026-12-30 18:49。}
function TMdNetelLocalDiagnostics.StoredGroupName(const AGroup: string): string;
begin
  Result := VarToStr(Scalar('select GROUP_NAME from NETEL_ACCOUNT_GROUP where GROUP_ID=?', [AGroup]));
end;

{作用：核对唯一的非系统附件并读取连接编号。使用位置：隔离库单实例回归。
 实现方法：查询 Firebird 监控表，排除引擎自身的后台附件。写入时间：2026-12-30 20:17。}
function TMdNetelLocalDiagnostics.SingleAttachment: Int64;
begin
  if Scalar('select count(*) from mon$attachments where mon$system_flag=0') <> 1 then
    raise EDatabaseError.Create('隔离库应只有一条用户连接');
  Result := Scalar('select current_connection from rdb$database');
end;

type
  TCategoryReadProbe = class
    class procedure InterruptOpen(ADataSet: TDataSet);
  end;

{作用：在打开分类时中断读取。使用位置：隔离库控件更新回归。
 实现方法：只观察进入事件时的暂停状态，再用 EAbort 模拟异常。写入时间：2026-12-30 20:42。}
class procedure TCategoryReadProbe.InterruptOpen(ADataSet: TDataSet);
begin
  if not ADataSet.ControlsDisabled then
    raise EDatabaseError.Create('打开分类时没有暂停控件更新');
  Abort;
end;

{作用：验证读取分类时的控件更新配对。使用位置：隔离库回归。
 实现方法：检查嵌套调用、打开中断和再次读取，退出时恢复原事件。写入时间：2026-12-30 20:42。}
procedure TMdNetelLocalDiagnostics.VerifyControlBalance;
begin
  Transact(
    procedure
    var
      ABeforeOpen: TDataSetNotifyEvent;
    begin
      QryCategories.DisableControls;
      try
        ReadLocal;
        if not QryCategories.ControlsDisabled then
          raise EDatabaseError.Create('分类读取提前恢复了外层暂停');
        ABeforeOpen := QryCategories.BeforeOpen;
        QryCategories.BeforeOpen := TCategoryReadProbe.InterruptOpen;
      finally
        QryCategories.EnableControls;
      end;
      try
        if QryCategories.ControlsDisabled then
          raise EDatabaseError.Create('嵌套读取分类后未恢复控件更新');
        try
          ReadLocal;
          raise EDatabaseError.Create('未触发分类读取中断');
        except
          on EAbort do
            if QryCategories.ControlsDisabled then
              raise EDatabaseError.Create('分类读取中断后未恢复控件更新');
        end;
      finally
        QryCategories.DisableControls;
        try
          QryCategories.BeforeOpen := ABeforeOpen;
        finally
          QryCategories.EnableControls;
        end;
      end;
      ReadLocal;
      if QryCategories.ControlsDisabled then
        raise EDatabaseError.Create('正常读取分类后未恢复控件更新');
    end);
end;

{作用：检查 DFM 固定参数与字段。使用位置：本机数据库回归。
 实现方法：同一 SQL 用无预设类型的新查询自动生成，对比名称、顺序、类型和长度。写入时间：2026-12-30 18:49。}
procedure TMdNetelLocalDiagnostics.VerifyDesignMetadata;
begin
  Transact(
    procedure
    begin
      for var AI := 0 to ComponentCount - 1 do
        if Components[AI] is TFDQuery then
        begin
          var ADesign := TFDQuery(Components[AI]);
          ADesign.DisableControls;
          try
            var AProbe := TFDQuery.Create(nil);
            try
              AProbe.DisableControls;
              try
                AProbe.Connection := LocalConnection;
                AProbe.SQL.Assign(ADesign.SQL);
                AProbe.Prepare;
                if AProbe.Params.Count <> ADesign.Params.Count then
                  raise EDatabaseError.Create(ADesign.Name + ' 参数数量变化');
                for var AJ := 0 to AProbe.Params.Count - 1 do
                begin
                  var AP := AProbe.Params[AJ];
                  var AD := ADesign.Params[AJ];
                  if (AP.Name <> AD.Name) or (AP.DataType <> AD.DataType) or (AP.Size <> AD.Size) or
                    (AP.DataType = ftUnknown) or (AD.ParamType <> ptInput) then
                    raise EDatabaseError.Create(ADesign.Name + ' 参数不一致 ' + AP.Name);
                  AP.Clear;
                end;
                if ADesign = QryCategories then
                begin
                  AProbe.Open;
                  if AProbe.FieldCount <> ADesign.FieldCount then
                    raise EDatabaseError.Create(ADesign.Name + ' 字段数量变化');
                  for var AJ := 0 to AProbe.FieldCount - 1 do
                  begin
                    var AF := AProbe.Fields[AJ];
                    var AD := ADesign.Fields[AJ];
                    if (AF.FieldName <> AD.FieldName) or (AF.ClassType <> AD.ClassType) or
                      (AF.DataType <> AD.DataType) or (AF.Size <> AD.Size) or (AF.Required <> AD.Required) then
                      raise EDatabaseError.Create(ADesign.Name + ' 字段不一致 ' + AF.FieldName);
                  end;
                end;
              finally
                AProbe.EnableControls;
              end;
            finally
              AProbe.Free;
            end;
          finally
            ADesign.EnableControls;
          end;
        end;
    end);
end;

end.
