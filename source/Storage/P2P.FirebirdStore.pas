unit P2P.FirebirdStore;

interface

uses
  System.SysUtils, FireDAC.Comp.Client, FireDAC.Phys.FB, P2P.Storage.Intf, P2P.Comm.Intf,
  P2P.SharedFiles.Intf, P2P.Blog.Store, P2P.Identity, Netel.Accounts;

type
  TPeerEndpointScope = (pesLan, pesWan);

  TStoredPeer = record
    Id: TGUID;
    Name: string;
    PublicKey: string;
    Lan: TPeerEndpoint;
    Wan: TPeerEndpoint;
    AddedAt: TDateTime;
    IsFriend: Boolean;
    IsSuperNode: Boolean;
    AutoSuperVerifiedAt: TDateTime;
    AutoSuperSuppressed: Boolean;
  end;

  // 连接只在删除队列中创建、使用和关闭。
  TFileRemovalIndex = class
  private
    FParams: string;
    FConnection: TFDConnection;
  public
{$IFDEF FILE_REMOVAL_DIAGNOSTICS}
    class var BeforeArchive: TProc;
{$ENDIF}
    constructor Create(const AConnectionParams: string);
    destructor Destroy; override;
    procedure OpenAndImport(const APath: string; const AStopping: TFunc<Boolean>);
    function Contains(const AId: string): Boolean;
    procedure Archive(const AId: string);
  end;

  TFirebirdStore = class(TInterfacedObject, IChatStore)
  private
    FConnection: TFDConnection;
    FDriver: TFDPhysFBDriverLink;
    procedure EnsureSchema;
    procedure EnsureMessageSequenceSchema;
    procedure EnsureMessageImageSchema;
    procedure EnsureMessageVoiceSchema;
    procedure CheckDuplicate(AStream: Int64; const AMessage: TChatMessage);
    function StreamId(const AChat: string; AMember: Integer; AEpoch: Int64): Int64;
    procedure EnsureMessageTimeSchema;
    procedure EnsurePeerSchema;
    procedure EnsurePeerPublicKeySchema;
    procedure EnsurePeerSuperNodeSchema;
    procedure EnsureAutoSuperNodeSchema;
    procedure EnsureShareSchema;
    function Query(const ASql: string): TFDQuery;
    function ReadAttachment(const AChatId, AColumn: string; ASequence: Int64;
      AKind, AMaxBytes: Integer): TBytes;
  public
    constructor Create(const ADatabasePath, AVendorLibrary: string);
    destructor Destroy; override;
    procedure SavePeerEndpoint(const APeerId: TGUID; const AName: string;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
    function SaveObservedPeerEndpoint(const APeerId: TGUID;
      const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope;
      const AName: string = ''): Boolean;
    procedure ImportWanPeers(const APeers: TArray<TStoredPeer>; const ALocalId: TGUID);
    function CreateBlogStore(const ALocalId: string): TBlogStore;
    function IsAccountTransfer(const AId: string): Boolean;
    function OpenAccounts(const APeer: TPeerPublicIdentity; AKey: TPeerIdentity): TNetelAccounts;
    function CreateFileRemovalIndex: TFileRemovalIndex;
    function ReadShares: TLocalShares;
    procedure SaveShare(const AShare: TLocalShare);
    procedure DeleteShare(const AShareId: string);
    function ReadPeers(AOnlySuperNodes: Boolean = False;
      const APeerId: string = ''): TArray<TStoredPeer>;
    procedure SaveSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
    procedure SetPeerSuperNode(const APeerId: TGUID; AEnabled: Boolean);
    function SaveAutoSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint): Boolean;
    procedure ClearAutoSuperNode(const APeerId: TGUID);
    procedure ResetAutoSuperNodes;
    function ReadPeerPublicKey(const APeerId: TGUID): string;
    procedure SavePeerPublicKey(const APeerId: TGUID; const AName, AKey, AExpected: string);
    function ReadState(const AKey: string): string;
    procedure MarkFriend(const APeerId: string);
    procedure SaveApprovedFriend(const APeerId, AFriendRequests: string);
    procedure RemoveFriend(const APeerId, AFriendRequests: string);
    procedure WriteState(const AKey, AValue: string);
    procedure DeleteChatHistory(const AChatId, AChatState: string);
    function ChatEpoch(const AChat: string; AMember: Integer): Int64;
    function SaveOutgoing(const AChat: string; var AMessage: TChatMessage;
      const ASign: TFunc<TChatMessage, string>): Boolean;
    function SyncPage(const AChat, AMode, ARanges: string; AAfter, AMax: Int64;
      ALimit, AViewer: Integer; out ANext, AUpper: Int64): string;
    function HasChatStreams(const AChat: string): Boolean;
    function NeededRanges(const AChat, APage: string): TArray<string>;
    function ImportPage(const AChat, ALocal, APage: string; const AMembers: TArray<string>;
      const AValidate: TFunc<TChatMessage, Boolean>): Boolean;
    function NextMessageSequence: Int64;
    function AddMessage(const AChatId: string; const AMessage: TChatMessage): Boolean;
    function ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
    function ReadHistory(const AChatId: string; ABefore: Int64;
      ALimit: Integer): TArray<TChatMessage>;
    function ReadImage(const AChatId: string; ASequence: Int64): TBytes;
    function ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
  end;

implementation

uses
  System.NetEncoding, System.Generics.Collections, System.Classes,
  Data.DB, FireDAC.Comp.DataSet, FireDAC.Stan.StorageJSON, System.JSON, P2P.Protocol, FireDAC.Stan.Intf,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.Stan.Def, FireDAC.Stan.Async, FireDAC.DApt,
  FireDAC.ConsoleUI.Wait, IdGlobal, Winapi.Windows, P2P.Json;

{作用：打开数据库并升级业务表结构。
 使用位置：应用组装与存储测试。
 实现方法：默认按本地路径打开或创建。显式指定测试服务器时通过 TCP 打开既有库。
 写入时间：2026-12-07 16:40（补注）。}
constructor TFirebirdStore.Create(const ADatabasePath, AVendorLibrary: string);
var
  ATestServer, ATestPassword: string;
begin
  inherited Create;
  FDriver := TFDPhysFBDriverLink.Create(nil);
  FDriver.VendorLib := AVendorLibrary;
  FConnection := TFDConnection.Create(nil);
  FConnection.LoginPrompt := False;
  FConnection.Params.Values['DriverID'] := 'FB';
  FConnection.Params.Values['Database'] := ADatabasePath;
  FConnection.Params.Values['User_Name'] := 'SYSDBA';
  FConnection.Params.Values['CharacterSet'] := 'UTF8';
  FConnection.Params.Values['OpenMode'] := 'OpenOrCreate';
  ATestServer := GetEnvironmentVariable('NETEL_TEST_FIREBIRD_SERVER');
  if ATestServer <> '' then
  begin
    ATestPassword := GetEnvironmentVariable('NETEL_TEST_FIREBIRD_PASSWORD');
    if ATestPassword = '' then
      raise EArgumentException.Create('NETEL_TEST_FIREBIRD_PASSWORD is required for Firebird TCP tests');
    FConnection.Params.Values['Protocol'] := 'TCPIP';
    FConnection.Params.Values['Server'] := ATestServer;
    FConnection.Params.Values['Password'] := ATestPassword;
    FConnection.Params.Values['OpenMode'] := 'Open';
  end;
  FConnection.Open;
  EnsureSchema;
  EnsureMessageSequenceSchema;
  EnsureMessageImageSchema;
  EnsureMessageVoiceSchema;
  EnsureMessageTimeSchema;
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''CHAT_STREAM''') = 0 then
  begin
    FConnection.StartTransaction;
    try
      FConnection.ExecSQL('create table CHAT_STREAM (STREAM_ID bigint generated by default as identity primary key, CHAT_ID varchar(38) not null, MEMBER_ID integer not null, EPOCH bigint not null, unique (CHAT_ID, MEMBER_ID, EPOCH))');
      FConnection.ExecSQL('create table CHAT_LOCAL_SEND (CHAT_ID varchar(38) not null, MEMBER_ID integer not null, STREAM_ID bigint not null references CHAT_STREAM, LAST_SEQ bigint not null, primary key (CHAT_ID, MEMBER_ID))');
      FConnection.ExecSQL('alter table CHAT_MESSAGE add AUDIENCE integer');
      FConnection.ExecSQL('alter table CHAT_MESSAGE add AUTHOR_PROOF varchar(96)');
      FConnection.ExecSQL('alter table CHAT_MESSAGE add STREAM_ID bigint references CHAT_STREAM');
      FConnection.ExecSQL('create unique index CHAT_STREAM_SEQ on CHAT_MESSAGE (STREAM_ID, MESSAGE_SEQ)');
      FConnection.ExecSQL('create table CHAT_REMOVED (STREAM_ID bigint not null, MESSAGE_SEQ bigint not null, primary key (STREAM_ID, MESSAGE_SEQ))');
      FConnection.Commit;
    except
      FConnection.Rollback;
      raise;
    end;
  end;
  EnsurePeerSchema;
  EnsurePeerPublicKeySchema;
  EnsurePeerSuperNodeSchema;
  EnsureAutoSuperNodeSchema;
  EnsureShareSchema;
end;

{作用：建立删除索引的连接配置。使用位置：应用接线。
 实现方法：复制已用的连接参数，连接由删除队列打开。写入时间：2026-12-18 18:30。}
function TFirebirdStore.CreateFileRemovalIndex: TFileRemovalIndex;
begin
  Result := TFileRemovalIndex.Create(FConnection.Params.Text);
end;

{作用：保存删除索引的连接配置。使用位置：创建文件模块。
 实现方法：暂存参数，等待后台线程打开连接。写入时间：2026-12-18 18:30。}
constructor TFileRemovalIndex.Create(const AConnectionParams: string);
begin
  inherited Create;
  FParams := AConnectionParams;
end;

{作用：关闭删除索引连接。使用位置：删除队列退出。
 实现方法：在连接所属线程释放 FireDAC 对象。写入时间：2026-12-18 18:30。}
destructor TFileRemovalIndex.Destroy;
begin
  FConnection.Free;
  inherited Destroy;
end;

{作用：打开持久索引并一次性导入旧记录。使用位置：删除队列启动。
 实现方法：校验每条完整旧记录，将导入和完成状态作为同一事务提交。
 写入时间：2026-12-18 18:30。}
procedure TFileRemovalIndex.OpenAndImport(const APath: string; const AStopping: TFunc<Boolean>);
const
  AIdLength = 38;
  ARecordLength = AIdLength + 1;
  AImportKey = 'file-removal-index-v1';
  AUpsert = 'update or insert into FILE_REMOVAL_IDS (TRANSFER_ID) values (:ID) matching (TRANSFER_ID)';
var
  AImported, AHasTable: Boolean;
  AStream: TFileStream;
  AQuery: TFDQuery;
  ARecord: TBytes;
  AId: string;
  AAttributes, AError: DWORD;
begin
  FConnection := TFDConnection.Create(nil);
  FConnection.LoginPrompt := False;
  FConnection.Params.Text := FParams;
  FConnection.Params.Values['OpenMode'] := 'Open';
  FConnection.Open;
  FParams := '';
  AImported := FConnection.ExecSQLScalar(
    'select count(*) from APP_STATE where STATE_KEY = ?', [AImportKey]) <> 0;
  AHasTable := FConnection.ExecSQLScalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''FILE_REMOVAL_IDS''') <> 0;
  if AImported then
  begin
    if not AHasTable then
      raise EInOutError.Create('FILE_REMOVAL_IDS is missing after migration');
    Exit;
  end;
  if not AHasTable then
    FConnection.ExecSQL('create table FILE_REMOVAL_IDS (' +
      'TRANSFER_ID varchar(38) character set ASCII not null primary key)');

  AStream := nil;
  AQuery := TFDQuery.Create(nil);
  try
    AAttributes := GetFileAttributes(PChar(APath));
    if AAttributes <> INVALID_FILE_ATTRIBUTES then
      AStream := TBufferedFileStream.Create(APath, fmOpenRead or fmShareDenyWrite)
    else
    begin
      AError := GetLastError;
      if (AError <> ERROR_FILE_NOT_FOUND) and (AError <> ERROR_PATH_NOT_FOUND) then
        RaiseLastOSError(AError);
    end;
    AQuery.Connection := FConnection;
    AQuery.SQL.Text := AUpsert;
    AQuery.ParamByName('ID').DataType := ftString;
    AQuery.ParamByName('ID').Size := AIdLength;
    FConnection.StartTransaction;
    try
      SetLength(ARecord, ARecordLength);
      if Assigned(AStream) then
        while AStream.Size - AStream.Position >= ARecordLength do
        begin
          if AStopping() then
            Abort;
          AStream.ReadBuffer(ARecord[0], ARecordLength);
          AId := TEncoding.ASCII.GetString(ARecord, 0, AIdLength);
          if (ARecord[AIdLength] <> Ord(#10)) or not ValidId(AId) then
            raise EInOutError.CreateFmt('删除索引记录非法，零基字节偏移 %d',
              [AStream.Position - ARecordLength]);
          AQuery.ParamByName('ID').AsString := UpperCase(AId);
          AQuery.ExecSQL;
        end;
      if AStopping() then
        Abort;
      FConnection.ExecSQL('insert into APP_STATE (STATE_KEY, CONTENT) values (?, null)', [AImportKey]);
      FConnection.Commit;
    except
      FConnection.Rollback;
      raise;
    end;
  finally
    AQuery.Free;
    AStream.Free;
  end;
end;

{作用：按编号检查持久拒绝记录。使用位置：删除队列处理恢复或准入查询。
 实现方法：按唯一键查询，不读取其他编号。写入时间：2026-12-18 18:30。}
function TFileRemovalIndex.Contains(const AId: string): Boolean;
begin
  Result := FConnection.ExecSQLScalar('select count(*) from FILE_REMOVAL_IDS where TRANSFER_ID = ?',
    [AId]) <> 0;
end;

{作用：永久登记已删除编号。使用位置：删除队列归档阶段。
 实现方法：提交可重试的主键写入后，允许调用方移除独立标记。
 写入时间：2026-12-18 18:30。}
procedure TFileRemovalIndex.Archive(const AId: string);
begin
{$IFDEF FILE_REMOVAL_DIAGNOSTICS}
  if Assigned(BeforeArchive) then
    BeforeArchive();
{$ENDIF}
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('update or insert into FILE_REMOVAL_IDS (TRANSFER_ID) ' +
      'values (?) matching (TRANSFER_ID)', [AId]);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{ Purpose: Close the store. Usage: Application shutdown.
  Method: Release the attachment before the driver link. }
destructor TFirebirdStore.Destroy;
begin
  FConnection.Free;
  FDriver.Free;
  inherited Destroy;
end;

{ Purpose: Create an attached query. Usage: Store methods.
  Method: Bind SQL to the shared local Firebird connection. }
function TFirebirdStore.Query(const ASql: string): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  try
    Result.Connection := FConnection;
    Result.SQL.Text := ASql;
  except
    Result.Free;
    raise;
  end;
end;

{作用：创建共享数据库连接的 Blog 存储。使用位置：通讯所有者初始化。
 实现方法：返回绑定现有连接的存储，调用者负责释放。写入时间：2026-12-01 16:34。}
function TFirebirdStore.CreateBlogStore(const ALocalId: string): TBlogStore;
begin
  Result := TBlogStore.Create(FConnection, ALocalId);
end;

{ Purpose: Initialize a new database. Usage: After attachment.
  Method: Create the first schema in one transaction if it is absent. }
procedure TFirebirdStore.EnsureSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''APP_STATE''') <> 0 then
    Exit;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('create table APP_STATE (' +
      'STATE_KEY varchar(40) not null primary key, CONTENT blob sub_type text character set UTF8)');
    FConnection.ExecSQL('create table CHAT_MESSAGE (' +
      'SEQ_ID bigint generated by default as identity primary key, ' +
      'CHAT_ID varchar(38) not null, MESSAGE_ID varchar(38) not null, ' +
      'SENDER_ID varchar(38) not null, OUTGOING boolean not null, ' +
      'BODY blob sub_type text character set UTF8 not null, unique (CHAT_ID, MESSAGE_ID))');
    FConnection.ExecSQL('create index CHAT_MESSAGE_HISTORY on CHAT_MESSAGE (CHAT_ID, SEQ_ID)');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{ Purpose: Upgrade the message schema. Usage: Store startup.
  Method: Add the sender sequence and uniqueness rule in one DDL transaction. }
procedure TFirebirdStore.EnsureMessageSequenceSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''MESSAGE_SEQ''') <> 0 then
    Exit;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('alter table CHAT_MESSAGE add MESSAGE_SEQ bigint');
    FConnection.ExecSQL('create sequence CHAT_SEND_SEQUENCE');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：为历史增加图片存储。使用位置：数据库启动升级。
 实现方法：同一事务中增加类型和二进制数据列，旧记录缺省为文字。
 写入时间：2026-12-01 02:39。}
procedure TFirebirdStore.EnsureMessageImageSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''MESSAGE_KIND''') <> 0 then
    Exit;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('alter table CHAT_MESSAGE add MESSAGE_KIND smallint default 0 not null');
    FConnection.ExecSQL('alter table CHAT_MESSAGE add IMAGE_DATA blob sub_type binary');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：增加语音消息正文列。使用位置：新建数据库和启动升级。
 实现方法：只添加可空列，保留已有历史。写入时间：2026-12-12 00:30。}
procedure TFirebirdStore.EnsureMessageVoiceSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''VOICE_DATA''') <> 0 then
    Exit;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('alter table CHAT_MESSAGE add VOICE_DATA blob sub_type binary');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：为会话摘要提供消息保存时间。使用位置：数据库启动升级。
 实现方法：增加可空时间列，原有消息保留未知时间。写入时间：2026-12-05 00:55。}
procedure TFirebirdStore.EnsureMessageTimeSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relation_fields where rdb$relation_name = ''CHAT_MESSAGE'' ' +
    'and rdb$field_name = ''STORED_AT''') <> 0 then
    Exit;
  FConnection.ExecSQL('alter table CHAT_MESSAGE add STORED_AT timestamp');
end;

{作用：安装及升级共享配置。使用位置：Firebird 打开时。
 实现方法：旧库添加范围列并保留许可；新库在同一事务创建两表。}
procedure TFirebirdStore.EnsureShareSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''FILE_SHARE''') <> 0 then
  begin
    if FConnection.ExecSQLScalar(
      'select count(*) from rdb$relation_fields where rdb$relation_name = ''FILE_SHARE'' ' +
      'and rdb$field_name = ''SHARE_SCOPE''') = 0 then
      FConnection.ExecSQL('alter table FILE_SHARE add SHARE_SCOPE smallint default 0 not null');
    Exit;
  end;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('create table FILE_SHARE (' +
      'SHARE_ID varchar(38) not null primary key, ' +
      'SHARE_NAME varchar(120) character set UTF8 not null, ' +
      'LOCAL_FOLDER varchar(2048) character set UTF8 not null, ' +
      'SHARE_SCOPE smallint default 0 not null)');
    FConnection.ExecSQL('create table FILE_SHARE_PEER (' +
      'SHARE_ID varchar(38) not null references FILE_SHARE (SHARE_ID) on delete cascade, ' +
      'PEER_ID varchar(38) not null, primary key (SHARE_ID, PEER_ID))');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：读取共享与许可。使用位置：共享窗口与 RPC 快照发布。
 实现方法：按共享 ID 聚合左连接结果，保留空许可的共享。
 写入时间：2026-12-01 10:00。}
function TFirebirdStore.ReadShares: TLocalShares;
var
  AQuery: TFDQuery;
  AShare: TLocalShare;
  AId: string;
begin
  Result := nil;
  AQuery := Query('select S.SHARE_ID, S.SHARE_NAME, S.LOCAL_FOLDER, P.PEER_ID, S.SHARE_SCOPE ' +
    'from FILE_SHARE S left join FILE_SHARE_PEER P on P.SHARE_ID = S.SHARE_ID ' +
    'order by S.SHARE_ID, P.PEER_ID');
  try
    AQuery.Open;
    AShare := Default(TLocalShare);
    while not AQuery.Eof do
    begin
      AId := AQuery.Fields[0].AsString;
      if AId <> AShare.Id then
      begin
        if AShare.Id <> '' then
          Result := Result + [AShare];
        AShare := Default(TLocalShare);
        AShare.Id := AId;
        AShare.Name := AQuery.Fields[1].AsString;
        AShare.Folder := AQuery.Fields[2].AsString;
        AShare.Scope := ssInvalid;
        if not AQuery.Fields[4].IsNull and (AQuery.Fields[4].AsInteger >= Ord(ssLegacy)) and
          (AQuery.Fields[4].AsInteger <= Ord(ssSelectedFriends)) then
          AShare.Scope := TShareScope(AQuery.Fields[4].AsInteger);
      end;
      if not AQuery.Fields[3].IsNull then
        AShare.Peers := AShare.Peers + [AQuery.Fields[3].AsString];
      AQuery.Next;
    end;
    if AShare.Id <> '' then
      Result := Result + [AShare];
  finally
    AQuery.Free;
  end;
end;

{作用：保存共享及完整许可。使用位置：通讯所有者执行保存操作。
 实现方法：显式绑定 Unicode 名称和路径，事务内更新共享和授权记录。
 写入时间：2026-12-01 10:00。}
procedure TFirebirdStore.SaveShare(const AShare: TLocalShare);
var
  APeer: string;
  AQuery: TFDQuery;
begin
  FConnection.StartTransaction;
  try
    AQuery := Query('update or insert into FILE_SHARE (SHARE_ID, SHARE_NAME, LOCAL_FOLDER, SHARE_SCOPE) ' +
      'values (:ID, :NAME, :FOLDER, :SCOPE) matching (SHARE_ID)');
    try
      AQuery.ParamByName('ID').AsString := AShare.Id;
      AQuery.ParamByName('NAME').AsWideString := AShare.Name;
      AQuery.ParamByName('FOLDER').AsWideString := AShare.Folder;
      AQuery.ParamByName('SCOPE').AsSmallInt := Ord(AShare.Scope);
      AQuery.ExecSQL;
    finally
      AQuery.Free;
    end;
    FConnection.ExecSQL('delete from FILE_SHARE_PEER where SHARE_ID = :ID', [AShare.Id]);
    for APeer in AShare.Peers do
      FConnection.ExecSQL('insert into FILE_SHARE_PEER (SHARE_ID, PEER_ID) values (:ID, :PEER)',
        [AShare.Id, APeer]);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：删除共享和许可。使用位置：通讯所有者执行取消共享。
 实现方法：删除父行，由外键级联删除许可。写入时间：2026-12-01 10:00。}
procedure TFirebirdStore.DeleteShare(const AShareId: string);
begin
  FConnection.ExecSQL('delete from FILE_SHARE where SHARE_ID = :ID', [AShareId]);
end;

{$I P2P.ChatStore.inc}

{ Purpose: Reserve a local message number. Usage: A local submission.
  Method: Atomically advance the persistent Firebird generator without cycling. }
function TFirebirdStore.NextMessageSequence: Int64;
begin
  Result := FConnection.ExecSQLScalar('select next value for CHAT_SEND_SEQUENCE from RDB$DATABASE');
  if (Result <= 0) or (Result >= (Int64(1) shl 62)) then
    raise EInOutError.Create('Outgoing message sequence is exhausted');
end;

{ Purpose: Encode a sender and number for the existing unique message key.
  Usage: Insert and deduplicate sequence-based messages.
  Method: Base64-encode 16 GUID bytes followed by the eight-byte sequence. }
function SequenceMessageKey(const ASender: string; ASequence: Int64): string;
var
  AId: TGUID;
  ABytes: TBytes;
begin
  AId := StringToGUID(ASender);
  SetLength(ABytes, SizeOf(AId) + SizeOf(ASequence));
  Move(AId, ABytes[0], SizeOf(AId));
  Move(ASequence, ABytes[SizeOf(AId)], SizeOf(ASequence));
  Result := TNetEncoding.Base64.EncodeBytesToString(ABytes);
end;

{ Purpose: Restore metadata. Usage: Service startup.
  Method: Read one named state document. }
function TFirebirdStore.ReadState(const AKey: string): string;
var
  AData: TFDQuery;
begin
  AData := Query('select CONTENT from APP_STATE where STATE_KEY = :K');
  try
    AData.ParamByName('K').AsString := AKey;
    AData.Open;
    Result := AData.Fields[0].AsString;
  finally
    AData.Free;
  end;
end;

{ Purpose: Persist metadata. Usage: Identity or contact/session updates.
  Method: Upsert the complete state document in one SQL statement. }
procedure TFirebirdStore.WriteState(const AKey, AValue: string);
var
  AData: TFDQuery;
begin
  AData := Query('update or insert into APP_STATE (STATE_KEY, CONTENT) ' +
    'values (:K, :V) matching (STATE_KEY)');
  try
    AData.ParamByName('K').AsString := AKey;
    AData.ParamByName('V').AsWideMemo := AValue;
    AData.ExecSQL;
  finally
    AData.Free;
  end;
end;

{作用：删除本机会话消息。使用位置：通讯所有者删除聊天列表项时。
 实现方法：在同一事务删除消息及图片，并保存更新后的会话列表状态。写入时间：2026-12-06 22:29。}
procedure TFirebirdStore.DeleteChatHistory(const AChatId, AChatState: string);
begin
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('insert into CHAT_REMOVED select STREAM_ID, MESSAGE_SEQ from CHAT_MESSAGE ' +
      'where CHAT_ID = ? and STREAM_ID is not null', [AChatId]);
    FConnection.ExecSQL('delete from CHAT_MESSAGE where CHAT_ID = ?', [AChatId]);
    WriteState('chats', AChatState);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：绑定聊天附件参数。使用位置：插入消息行。
 实现方法：为适用类型绑定二进制流，其余类型保持 NULL。写入时间：2026-12-12 00:30。}
procedure BindChatAttachment(AParam: TFDParam; AInclude: Boolean; const ABytes: TBytes);
var
  AStream: TBytesStream;
begin
  AParam.DataType := ftBlob;
  if not AInclude then
  begin
    AParam.Clear;
    Exit;
  end;
  AStream := TBytesStream.Create(ABytes);
  try
    AParam.LoadFromStream(AStream, ftBlob);
  finally
    AStream.Free;
  end;
end;


{ Purpose: Store a chat message once. Usage: Local send or accepted inbound text.
  Method: Insert under the unique constraint and classify a duplicate explicitly. }
function TFirebirdStore.AddMessage(const AChatId: string;
  const AMessage: TChatMessage): Boolean;
var
  AData: TFDQuery;
  AKey: string;
  AStream: Int64;
begin
  AStream := 0;
  if AMessage.Epoch <> 0 then
  begin
    AStream := StreamId(AChatId, AMessage.MemberId, AMessage.Epoch);
    if FConnection.ExecSQLScalar('select count(*) from CHAT_REMOVED where STREAM_ID=? and MESSAGE_SEQ=?',
      [AStream, AMessage.MessageSeq]) <> 0 then
      Exit(False);
    AKey := IntToHex(AStream, 16) + IntToHex(AMessage.MessageSeq, 16);
  end
  else if AMessage.MessageSeq > 0 then
    AKey := SequenceMessageKey(AMessage.Sender, AMessage.MessageSeq)
  else
    AKey := AMessage.Id;
  AData := Query('insert into CHAT_MESSAGE (CHAT_ID, MESSAGE_ID, SENDER_ID, OUTGOING, BODY, ' +
    'AUDIENCE, AUTHOR_PROOF, STREAM_ID, MESSAGE_SEQ, MESSAGE_KIND, IMAGE_DATA, VOICE_DATA, STORED_AT) ' +
    'values (:CHAT, :MID, :SENDER, :OUTGOING, :BODY, :AUDIENCE, :PROOF, :STREAM, :MSEQ, :KIND, :PIC, :VOICE, ' +
    'cast(current_timestamp as timestamp))');
  try
    AData.ParamByName('CHAT').AsString := AChatId;
    AData.ParamByName('MID').AsString := AKey;
    AData.ParamByName('AUDIENCE').AsInteger := AMessage.Audience;
    AData.ParamByName('PROOF').AsString := AMessage.AuthorProof;
    AData.ParamByName('STREAM').AsLargeInt := AStream;
    if AStream = 0 then
      AData.ParamByName('STREAM').Clear;
    AData.ParamByName('MSEQ').AsLargeInt := AMessage.MessageSeq;
    if AMessage.MessageSeq = 0 then
      AData.ParamByName('MSEQ').Clear;
    AData.ParamByName('SENDER').AsString := AMessage.Sender;
    AData.ParamByName('OUTGOING').AsBoolean := AMessage.Outgoing;
    AData.ParamByName('BODY').AsWideMemo := AMessage.Body;
    AData.ParamByName('KIND').AsInteger := Ord(AMessage.Kind);
    BindChatAttachment(AData.ParamByName('PIC'), AMessage.Kind = cmImage, AMessage.ImageData);
    BindChatAttachment(AData.ParamByName('VOICE'), AMessage.Kind = cmVoice, AMessage.VoiceData);
    try
      AData.ExecSQL;
      Result := True;
    except
      on AError: EFDDBEngineException do
      begin
        if AError.Kind <> ekUKViolated then
          raise;
        if AStream <> 0 then
          CheckDuplicate(AStream, AMessage);
        Result := False;
      end;
    end;
  finally
    AData.Free;
  end;
end;

{作用：读取各会话最后一次收信的本机入库序号。使用位置：聊天服务恢复与收发交错后的刷新。
 实现方法：空 ID 一次汇总全部会话，指定 ID 时只查询该会话，不读取消息正文。写入时间：2026-12-21 23:07。}
function TFirebirdStore.ReadIncomingSequences(const AChatId: string): TArray<TIncomingSequence>;
var
  ASql: string;
  AData: TFDQuery;
  AItems: TList<TIncomingSequence>;
  AItem: TIncomingSequence;
begin
  ASql := 'select CHAT_ID, max(SEQ_ID) from CHAT_MESSAGE where OUTGOING = false';
  if AChatId <> '' then
    ASql := ASql + ' and CHAT_ID = :CHAT';
  AItems := TList<TIncomingSequence>.Create;
  try
    AData := Query(ASql + ' group by CHAT_ID');
    try
      if AChatId <> '' then
        AData.ParamByName('CHAT').AsString := AChatId;
      AData.Open;
      while not AData.Eof do
      begin
        AItem.ChatId := AData.Fields[0].AsString;
        AItem.Sequence := AData.Fields[1].AsLargeInt;
        AItems.Add(AItem);
        AData.Next;
      end;
      Result := AItems.ToArray;
    finally
      AData.Free;
    end;
  finally
    AItems.Free;
  end;
end;

{ Purpose: Read one page. Usage: Open a conversation or load older messages.
  Method: Read a bounded range by sequence and return it in display order. }
function TFirebirdStore.ReadHistory(const AChatId: string; ABefore: Int64;
  ALimit: Integer): TArray<TChatMessage>;
var
  AData: TFDQuery;
  AMessages: TList<TChatMessage>;
  AItem: TChatMessage;
begin
  if (ALimit < 1) or (ALimit > 200) then
    raise EArgumentOutOfRangeException.Create('History page limit must be 1..200');
  if ABefore = 0 then
    ABefore := High(Int64);
  AMessages := TList<TChatMessage>.Create;
  try
    AData := Query(Format('select first %d SEQ_ID, MESSAGE_ID, SENDER_ID, OUTGOING, BODY, MESSAGE_SEQ, MESSAGE_KIND, STORED_AT, ' +
      '(select EPOCH from CHAT_STREAM S where S.STREAM_ID=CHAT_MESSAGE.STREAM_ID), ' +
      '(select MEMBER_ID from CHAT_STREAM S where S.STREAM_ID=CHAT_MESSAGE.STREAM_ID) ' +
      'from CHAT_MESSAGE where CHAT_ID = :CHAT and SEQ_ID < :BEFORE order by SEQ_ID desc', [ALimit]));
    try
      AData.ParamByName('CHAT').AsString := AChatId;
      AData.ParamByName('BEFORE').AsLargeInt := ABefore;
      AData.Open;
      while not AData.Eof do
      begin
        AItem := Default(TChatMessage);
        AItem.Sequence := AData.Fields[0].AsLargeInt;
        AItem.Id := AData.Fields[1].AsString;
        AItem.Sender := AData.Fields[2].AsString;
        AItem.Outgoing := AData.Fields[3].AsBoolean;
        AItem.Body := AData.Fields[4].AsString;
        AItem.MessageSeq := AData.Fields[5].AsLargeInt;
        case AData.Fields[6].AsInteger of
          Ord(cmImage): AItem.Kind := cmImage;
          Ord(cmVoice): AItem.Kind := cmVoice;
        end;
        if not AData.Fields[7].IsNull then
          AItem.StoredAt := AData.Fields[7].AsDateTime;
        AItem.Epoch := AData.Fields[8].AsLargeInt;
        AItem.MemberId := AData.Fields[9].AsInteger;
        AMessages.Add(AItem);
        AData.Next;
      end;
    finally
      AData.Free;
    end;
    AMessages.Reverse;
    Result := AMessages.ToArray;
  finally
    AMessages.Free;
  end;
end;

{作用：按会话及行序号读取 JPEG。使用位置：缩略图及大图请求。
 实现方法：通过主键读取一个 BLOB，限制返回的字节数。写入时间：2026-12-01 02:39。}
function TFirebirdStore.ReadImage(const AChatId: string; ASequence: Int64): TBytes;
begin
  Result := ReadAttachment(AChatId, 'IMAGE_DATA', ASequence, Ord(cmImage), CHAT_IMAGE_MAX_BYTES);
end;

{作用：读取点播的录音。使用位置：聊天历史点击。
 实现方法：按本地行序号和会话查找有界语音 BLOB。写入时间：2026-12-12 00:30。}
function TFirebirdStore.ReadVoice(const AChatId: string; ASequence: Int64): TBytes;
begin
  Result := ReadAttachment(AChatId, 'VOICE_DATA', ASequence, Ord(cmVoice), CHAT_VOICE_MAX_BYTES);
end;

{作用：读取指定附件。使用位置：缩略图、大图及语音点播。
 实现方法：列名只来自内部常量，匹配会话、行和类型后读取有界 BLOB。
 写入时间：2026-12-12 00:30。}
function TFirebirdStore.ReadAttachment(const AChatId, AColumn: string; ASequence: Int64;
  AKind, AMaxBytes: Integer): TBytes;
var
  AData: TFDQuery;
  AStream: TStream;
begin
  Result := nil;
  AData := Query('select ' + AColumn + ' from CHAT_MESSAGE where CHAT_ID = :CHAT ' +
    'and SEQ_ID = :SEQ and MESSAGE_KIND = :KIND');
  try
    AData.ParamByName('CHAT').AsString := AChatId;
    AData.ParamByName('SEQ').AsLargeInt := ASequence;
    AData.ParamByName('KIND').AsInteger := AKind;
    AData.Open;
    if AData.Eof or AData.Fields[0].IsNull then
      Exit;
    AStream := AData.CreateBlobStream(AData.Fields[0], bmRead);
    try
      if (AStream.Size <= 0) or (AStream.Size > AMaxBytes) then
        Exit;
      SetLength(Result, AStream.Size);
      AStream.ReadBuffer(Result[0], Length(Result));
    finally
      AStream.Free;
    end;
  finally
    AData.Free;
  end;
end;

{作用：为新库和旧库创建 Peer 表。
 使用位置：Firebird 存储启动时。
 实现方法：检查表是否存在，并在事务中添加表和端点约束。
 写入时间：2026-11-24 19:04。}
procedure TFirebirdStore.EnsurePeerSchema;
begin
  if FConnection.ExecSQLScalar(
    'select count(*) from rdb$relations where rdb$relation_name = ''P2P_PEER''') <> 0 then
    Exit;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('create table P2P_PEER (' +
      'PEER_ID char(38) character set ASCII not null primary key, ' +
      'PEER_NAME varchar(120) character set UTF8, ' +
      'LAN_IP varchar(15), LAN_PORT integer, WAN_IP varchar(15), WAN_PORT integer, ' +
      'ADDED_AT timestamp default current_timestamp not null, ' +
      'IS_FRIEND boolean default false not null, ' +
      'IS_SUPER_NODE boolean default false not null, ' +
      'check ((LAN_IP is null and LAN_PORT is null) or ' +
      '(LAN_IP is not null and LAN_PORT is not null and LAN_PORT between 1 and 65535)), ' +
      'check ((WAN_IP is null and WAN_PORT is null) or ' +
      '(WAN_IP is not null and WAN_PORT is not null and WAN_PORT between 1 and 65535)))');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

const
  ENDPOINT_COLUMNS: array[TPeerEndpointScope] of string = ('LAN', 'WAN');

{作用：迁移公钥列。使用位置：打开 Firebird 库后。
 实现方法：检查元数据，首次添加可空字段。写入时间：2026-12-02 00:56。}
procedure TFirebirdStore.EnsurePeerPublicKeySchema;
begin
  if FConnection.ExecSQLScalar('select count(*) from rdb$relation_fields ' +
    'where rdb$relation_name = ''P2P_PEER'' and rdb$field_name = ''PUBLIC_KEY''') = 0 then
    FConnection.ExecSQL('alter table P2P_PEER add PUBLIC_KEY varchar(44) character set ASCII');
end;

{作用：升级超级节点字段。使用位置：Firebird 启动。
 实现方法：旧库在一个事务中添加默认关闭的布尔列。写入时间：2026-12-12 16:50。}
procedure TFirebirdStore.EnsurePeerSuperNodeSchema;
begin
  if FConnection.ExecSQLScalar('select count(*) from rdb$relation_fields ' +
    'where rdb$relation_name = ''P2P_PEER'' and rdb$field_name = ''IS_SUPER_NODE''') <> 0 then
    Exit;
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('alter table P2P_PEER add IS_SUPER_NODE boolean default false not null');
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：添加自动资格状态。使用位置：打开 Firebird 后。
 实现方法：分列检查元数据，旧记录保留为手动来源。写入时间：2026-12-13 13:35。}
procedure TFirebirdStore.EnsureAutoSuperNodeSchema;
const
  FIND_COLUMN = 'select count(*) from rdb$relation_fields ' +
    'where rdb$relation_name = ''P2P_PEER'' and rdb$field_name = ?';
begin
  if FConnection.ExecSQLScalar(FIND_COLUMN, ['AUTO_SUPER_VERIFIED_AT']) = 0 then
    FConnection.ExecSQL('alter table P2P_PEER add AUTO_SUPER_VERIFIED_AT timestamp');
  if FConnection.ExecSQLScalar(FIND_COLUMN, ['AUTO_SUPER_SUPPRESSED']) = 0 then
    FConnection.ExecSQL('alter table P2P_PEER add AUTO_SUPER_SUPPRESSED ' +
      'boolean default false not null');
end;

{作用：设置已知节点的本地目录角色。使用位置：本地管理入口。
 实现方法：仅更新指定 GUID 的角色字段。写入时间：2026-12-12 16:50。}
procedure TFirebirdStore.SetPeerSuperNode(const APeerId: TGUID; AEnabled: Boolean);
begin
  FConnection.ExecSQL('update P2P_PEER set IS_SUPER_NODE = ?, ' +
    'AUTO_SUPER_VERIFIED_AT = null, AUTO_SUPER_SUPPRESSED = ? where PEER_ID = ?',
    [AEnabled, not AEnabled, GUIDToString(APeerId)]);
end;

{作用：写入刚完成验证的自动超级节点。使用位置：通讯所有者。
 实现方法：单条更新保存 WAN 端点及资格，保留手动来源及用户取消决定。
 写入时间：2026-12-13 13:35。}
function TFirebirdStore.SaveAutoSuperNode(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint): Boolean;
begin
  Result := FConnection.ExecSQL('update P2P_PEER set WAN_IP = ?, WAN_PORT = ?, ' +
    'IS_SUPER_NODE = true, AUTO_SUPER_VERIFIED_AT = localtimestamp where PEER_ID = ? ' +
    'and not AUTO_SUPER_SUPPRESSED and (not IS_SUPER_NODE or AUTO_SUPER_VERIFIED_AT is not null)',
    [AEndpoint.IP, AEndpoint.Port, GUIDToString(APeerId)]) > 0;
end;

{作用：清除失效的自动资格。使用位置：后台复核或地址变化。
 实现方法：仅改变曾自动验证的行，保留 Peer 和手动标记。写入时间：2026-12-13 13:35。}
procedure TFirebirdStore.ClearAutoSuperNode(const APeerId: TGUID);
begin
  FConnection.ExecSQL('update P2P_PEER set IS_SUPER_NODE = false, AUTO_SUPER_VERIFIED_AT = null ' +
    'where PEER_ID = ? and AUTO_SUPER_VERIFIED_AT is not null', [GUIDToString(APeerId)]);
end;

{作用：使上次进程验证的资格失效。使用位置：Netel 读取启动名册前。
 实现方法：清除自动资格，手动标记和主动取消状态继续持久化。
 写入时间：2026-12-13 13:35。}
procedure TFirebirdStore.ResetAutoSuperNodes;
begin
  FConnection.ExecSQL('update P2P_PEER set IS_SUPER_NODE = false, AUTO_SUPER_VERIFIED_AT = null ' +
    'where AUTO_SUPER_VERIFIED_AT is not null');
end;

{作用：保存超级节点地址和角色。使用位置：本地管理入口。
 实现方法：在同一事务中复用端点更新和角色写入，保留其它 Peer 字段。
 写入时间：2026-12-13 06:01。}
procedure TFirebirdStore.SaveSuperNode(const APeerId: TGUID; const AEndpoint: TPeerEndpoint);
begin
  FConnection.StartTransaction;
  try
    SavePeerEndpoint(APeerId, '', AEndpoint, pesWan, False);
    SetPeerSuperNode(APeerId, True);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：读取已绑定的公钥。使用位置：导入及身份协商。
 实现方法：按 GUID 查找可空列。写入时间：2026-12-02 00:56。}
function TFirebirdStore.ReadPeerPublicKey(const APeerId: TGUID): string;
var
  AQuery: TFDQuery;
begin
  AQuery := Query('select PUBLIC_KEY from P2P_PEER where PEER_ID = :ID');
  try
    AQuery.ParamByName('ID').AsString := GUIDToString(APeerId);
    AQuery.Open;
    Result := AQuery.Fields[0].AsString;
  finally
    AQuery.Free;
  end;
end;

{作用：保存已确认的远端身份。使用位置：公钥导入。
 实现方法：在事务内比较原绑定，只更新身份字段。写入时间：2026-12-02 00:56。}
procedure TFirebirdStore.SavePeerPublicKey(const APeerId: TGUID;
  const AName, AKey, AExpected: string);
var
  AQuery: TFDQuery;
begin
  FConnection.StartTransaction;
  try
    if ReadPeerPublicKey(APeerId) <> AExpected then
      raise EInvalidOpException.Create('已保存的公钥发生变化，请重新导入');
    AQuery := Query('update or insert into P2P_PEER (PEER_ID, PEER_NAME, PUBLIC_KEY) ' +
      'values (:ID, :NAME, :PUBKEY) matching (PEER_ID)');
    try
      AQuery.ParamByName('ID').AsString := GUIDToString(APeerId);
      AQuery.ParamByName('NAME').AsWideString := AName;
      AQuery.ParamByName('PUBKEY').AsString := AKey;
      AQuery.ExecSQL;
    finally
      AQuery.Free;
    end;
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：持久化已批准好友。使用位置：好友决定处理。
 实现方法：按 Peer ID 更新标记并保留端点。写入时间：2026-11-30 12:00。}
procedure TFirebirdStore.MarkFriend(const APeerId: string);
var
  AQuery: TFDQuery;
begin
  AQuery := Query('update or insert into P2P_PEER (PEER_ID, IS_FRIEND) ' +
    'values (:ID, true) matching (PEER_ID)');
  try
    AQuery.ParamByName('ID').AsString := APeerId;
    AQuery.ExecSQL;
  finally
    AQuery.Free;
  end;
end;

{作用：保存批准的好友关系。使用位置：通讯所有者处理批准和回执。
 实现方法：同一事务保存好友标记和申请状态。写入时间：2026-12-06 23:05。}
procedure TFirebirdStore.SaveApprovedFriend(const APeerId, AFriendRequests: string);
begin
  FConnection.StartTransaction;
  try
    MarkFriend(APeerId);
    WriteState('friend-requests', AFriendRequests);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：从数据库移除好友关系。使用位置：通讯所有者处理删除好友时。
 实现方法：在同一事务清除好友标记和旧申请，保留 Peer 身份。写入时间：2026-12-06 22:16。}
procedure TFirebirdStore.RemoveFriend(const APeerId, AFriendRequests: string);
begin
  FConnection.StartTransaction;
  try
    FConnection.ExecSQL('update P2P_PEER set IS_FRIEND = false where PEER_ID = ?', [APeerId]);
    WriteState('friend-requests', AFriendRequests);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：保存一个已识别的 Peer 端点。
 使用位置：通讯所有者线程处理手工添加或发现结果时。
 实现方法：按 GUID 更新本次提供的端点，首次写入由数据库生成添加时间。
 写入时间：2026-11-24 19:04。}
procedure TFirebirdStore.SavePeerEndpoint(const APeerId: TGUID; const AName: string;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope; AIsFriend: Boolean);
var
  AQuery: TFDQuery;
  AColumns, AValues, APrefix: string;
  AStoreName: Boolean;
begin
  if IsEqualGUID(APeerId, TGUID.Empty) then
    raise EArgumentException.Create('Peer GUID must be nonzero');
  if (AEndpoint.IP = '') or (AEndpoint.IP = '0.0.0.0') or
    (MakeCanonicalIPv4Address(AEndpoint.IP) <> AEndpoint.IP) or (AEndpoint.Port = 0) then
    raise EArgumentException.Create('Invalid Peer IPv4 endpoint');
  APrefix := ENDPOINT_COLUMNS[AScope];
  AStoreName := (AName <> '') and (ReadPeerPublicKey(APeerId) = '');
  AColumns := 'PEER_ID, ' + APrefix + '_IP, ' + APrefix + '_PORT';
  AValues := ':ID, :IP, :PORT';
  if AStoreName then
  begin
    AColumns := AColumns + ', PEER_NAME';
    AValues := AValues + ', :NAME';
  end;
  if AIsFriend then
  begin
    AColumns := AColumns + ', IS_FRIEND';
    AValues := AValues + ', true';
  end;
  AQuery := Query('update or insert into P2P_PEER (' + AColumns +
    ') values (' + AValues + ') matching (PEER_ID)');
  try
    AQuery.ParamByName('ID').AsString := GUIDToString(APeerId);
    AQuery.ParamByName('IP').AsString := AEndpoint.IP;
    AQuery.ParamByName('PORT').AsInteger := AEndpoint.Port;
    if AStoreName then
      AQuery.ParamByName('NAME').AsString := AName;
    AQuery.ExecSQL;
  finally
    AQuery.Free;
  end;
end;

{作用：按身份和作用域保存有变化的 UDP 源端点。
 使用位置：通讯所有者线程处理已就绪的 Stable 连接。
 实现方法：查询端点是否一致，有变化才调用现有端点写入逻辑。
 写入时间：2026-11-25 16:30。}
function TFirebirdStore.SaveObservedPeerEndpoint(const APeerId: TGUID;
  const AEndpoint: TPeerEndpoint; AScope: TPeerEndpointScope;
  const AName: string): Boolean;
var
  APrefix, ASql: string;
begin
  APrefix := ENDPOINT_COLUMNS[AScope];
  ASql := 'select count(*) from P2P_PEER where PEER_ID = ?' +
    ' and ' + APrefix + '_IP = ? and ' + APrefix + '_PORT = ?';
  if (AName = '') or (ReadPeerPublicKey(APeerId) <> '') then
    Result := FConnection.ExecSQLScalar(ASql,
      [GUIDToString(APeerId), AEndpoint.IP, Integer(AEndpoint.Port)]) = 0
  else
    Result := FConnection.ExecSQLScalar(ASql + ' and PEER_NAME = ?',
      [GUIDToString(APeerId), AEndpoint.IP, Integer(AEndpoint.Port), AName]) = 0;
  if Result then
    SavePeerEndpoint(APeerId, AName, AEndpoint, AScope, False);
end;

{作用：原子导入一次目录查询。使用位置：通讯所有者完成所有 RPC 页之后。
 实现方法：事务中按 GUID 写入 WAN 地址，保留已有其他字段并跳过本机。
 写入时间：2026-11-25 17:00。}
procedure TFirebirdStore.ImportWanPeers(const APeers: TArray<TStoredPeer>; const ALocalId: TGUID);
var
  APeer: TStoredPeer;
begin
  if Length(APeers) = 0 then
    Exit;
  FConnection.StartTransaction;
  try
    for APeer in APeers do
      if not IsEqualGUID(APeer.Id, ALocalId) then
        SaveObservedPeerEndpoint(APeer.Id, APeer.Wan, pesWan, APeer.Name);
    FConnection.Commit;
  except
    FConnection.Rollback;
    raise;
  end;
end;

{作用：读取已保存的 Peer。
 使用位置：应用启动恢复候选端点或查询名单时。
 实现方法：一次查询读取身份、地址、添加日期和好友状态。
 写入时间：2026-11-24 19:04。}
function TFirebirdStore.ReadPeers(AOnlySuperNodes: Boolean;
  const APeerId: string): TArray<TStoredPeer>;
var
  AQuery: TFDQuery;
  AItems: TList<TStoredPeer>;
  APeer: TStoredPeer;
  ASql: string;
begin
  AItems := TList<TStoredPeer>.Create;
  try
    ASql := 'select PEER_ID, PEER_NAME, LAN_IP, LAN_PORT, WAN_IP, WAN_PORT, ' +
      'ADDED_AT, IS_FRIEND, PUBLIC_KEY, IS_SUPER_NODE, AUTO_SUPER_VERIFIED_AT, ' +
      'AUTO_SUPER_SUPPRESSED from P2P_PEER where 1 = 1';
    if AOnlySuperNodes then
      ASql := ASql + ' and IS_SUPER_NODE = true';
    if APeerId <> '' then
      ASql := ASql + ' and PEER_ID = :ID';
    AQuery := Query(ASql + ' order by ADDED_AT, PEER_ID');
    try
      if APeerId <> '' then
        AQuery.ParamByName('ID').AsString := APeerId;
      AQuery.Open;
      while not AQuery.Eof do
      begin
        APeer.Id := StringToGUID(AQuery.Fields[0].AsString);
        APeer.Name := AQuery.Fields[1].AsString;
        APeer.Lan.IP := AQuery.Fields[2].AsString;
        APeer.Lan.Port := AQuery.Fields[3].AsInteger;
        APeer.Wan.IP := AQuery.Fields[4].AsString;
        APeer.Wan.Port := AQuery.Fields[5].AsInteger;
        APeer.AddedAt := AQuery.Fields[6].AsDateTime;
        APeer.IsFriend := AQuery.Fields[7].AsBoolean;
        APeer.PublicKey := AQuery.Fields[8].AsString;
        APeer.IsSuperNode := AQuery.Fields[9].AsBoolean;
        APeer.AutoSuperVerifiedAt := AQuery.Fields[10].AsDateTime;
        APeer.AutoSuperSuppressed := AQuery.Fields[11].AsBoolean;
        AItems.Add(APeer);
        AQuery.Next;
      end;
      Result := AItems.ToArray;
    finally
      AQuery.Free;
    end;
  finally
    AItems.Free;
  end;
end;

{作用：接通账号业务。使用位置：正式 Netel 的通讯所有者启动。
 实现方法：用同一 Firebird 连接装载账号数据。写入时间：2026-12-26 23:31。}
function TFirebirdStore.OpenAccounts(const APeer: TPeerPublicIdentity;
  AKey: TPeerIdentity): TNetelAccounts;
begin
  Result := TNetelAccounts.Create(FConnection, APeer, AKey);
end;

{作用：识别依赖账号的文件任务。使用位置：账号服务不可用时的文件恢复。
 实现方法：仅检查原任务编号，查询失败不放行。写入时间：2026-12-28 02:58。}
function TFirebirdStore.IsAccountTransfer(const AId: string): Boolean;
begin
  try
    Result := FConnection.ExecSQLScalar('select count(*) from NETEL_ACCOUNT_FILE_TARGET where TRANSFER_ID=?',
      [AId]) <> 0;
  except
    on Exception do
      Result := True;
  end;
end;

end.
