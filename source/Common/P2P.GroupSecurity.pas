unit P2P.GroupSecurity;

interface

uses
  System.SysUtils;

const
  GROUP_MEMBER_LIMIT = 12;

type
  TGroupLinkState = (glUnknown, glOffline, glPlain, glEncrypted);
  TGroupLink = record
    Generation: UInt64;
    State: TGroupLinkState;
    Verified: Boolean;
  end;
  TReadGroupLink = function(const APeerId: string): TGroupLink of object;
  TGroupRow = array[0..GROUP_MEMBER_LIMIT - 1] of TGroupLinkState;
  TGroupSummary = record
    Count, Offline, Encrypted, Plain, Unknown: Integer;
    Pairs: array[0..GROUP_MEMBER_LIMIT - 1] of TGroupRow;
  end;

  TGroupSecurity = class
  private type
    TReport = record
      Generation, Received: UInt64;
      States: TGroupRow;
    end;
  private
    FId: TGUID;
    FRevision, FLocal: Integer;
    FMembers: TArray<string>;
    FLinks: array[0..GROUP_MEMBER_LIMIT - 1] of TGroupLink;
    FReports: array[0..GROUP_MEMBER_LIMIT - 1] of TReport;
    FLastSent: UInt64;
    FSummary: TGroupSummary;
    function PairState(AFirst, ASecond: Integer): TGroupLinkState;
    function Summarize: TGroupSummary;
    function Encode: TBytes;
  public
    constructor Create(const AId, ALocal: string; ARevision: Integer; const AMembers: TArray<string>);
    class function ReadId(const AData: TBytes): string; static;
    procedure Receive(const ASender: string; const AData: TBytes; const ALink: TGroupLink; ANow: UInt64);
    function Refresh(ARead: TReadGroupLink; ANow: UInt64; out APayload: TBytes): Boolean;
    function CanReport(AIndex: Integer): Boolean;
    property Summary: TGroupSummary read FSummary;
  end;

implementation

uses
  System.Generics.Collections, P2P.Protocol;

const
  REPORT_INTERVAL_MS = 10000;
  REPORT_EXPIRY_MS = 25000;

type
  TReportHeader = packed record
    Command: Byte;
    GroupId: TGUID;
    Revision: Integer;
  end;

{作用：冻结群成员顺序。使用位置：通讯线程首次观察某个群版本。
 实现方法：复制成员列表并定位本人。写入时间：2026-12-21 20:28。}
constructor TGroupSecurity.Create(const AId, ALocal: string; ARevision: Integer;
  const AMembers: TArray<string>);
begin
  inherited Create;
  FId := StringToGUID(AId);
  FRevision := ARevision;
  FMembers := Copy(AMembers);
  FLocal := TArray.IndexOf<string>(FMembers, ALocal);
  if (FLocal < 0) or (Length(FMembers) > GROUP_MEMBER_LIMIT) then
    raise EArgumentException.Create('群成员列表无效');
end;

{作用：定位群报告。使用位置：聊天接收 PIN。
 实现方法：校验命令和包长后读取群编号。写入时间：2026-12-21 20:28。}
class function TGroupSecurity.ReadId(const AData: TBytes): string;
var
  AHeader: TReportHeader;
begin
  Result := '';
  if (Length(AData) <= SizeOf(AHeader)) or
    (Length(AData) > SizeOf(AHeader) + GROUP_MEMBER_LIMIT) or
    (AData[0] <> Byte(Ord(GroupSecurityCommand))) then
    Exit;
  Move(AData[0], AHeader, SizeOf(AHeader));
  Result := GUIDToString(AHeader.GroupId);
end;

{作用：缓存单个成员的完整报告。使用位置：收到群安全控制包。
 实现方法：核对群版本、连接代次和各槽位，整包有效才覆盖。写入时间：2026-12-21 20:28。}
procedure TGroupSecurity.Receive(const ASender: string; const AData: TBytes;
  const ALink: TGroupLink; ANow: UInt64);
var
  AHeader: TReportHeader;
  AIndex, ASenderIndex: Integer;
  AReport: TReport;
  AValue: Byte;
begin
  if (Length(AData) <> SizeOf(AHeader) + Length(FMembers)) or
    (ALink.State <> glEncrypted) or (ALink.Generation = 0) then
    Exit;
  Move(AData[0], AHeader, SizeOf(AHeader));
  if (AHeader.Command <> Byte(Ord(GroupSecurityCommand))) or
    not IsEqualGUID(AHeader.GroupId, FId) or (AHeader.Revision <> FRevision) then
    Exit;
  ASenderIndex := TArray.IndexOf<string>(FMembers, ASender);
  if (ASenderIndex < 0) or (ASenderIndex = FLocal) then
    Exit;
  AReport := Default(TReport);
  for AIndex := 0 to High(FMembers) do
  begin
    AValue := AData[SizeOf(AHeader) + AIndex];
    if AValue > Byte(Ord(High(TGroupLinkState))) then
      Exit;
    AReport.States[AIndex] := TGroupLinkState(AValue);
  end;
  if AReport.States[ASenderIndex] <> glUnknown then
    Exit;
  AReport.Received := ANow;
  AReport.Generation := ALink.Generation;
  FReports[ASenderIndex] := AReport;
end;

{作用：合并一对成员的观测。使用位置：群状态统计。
 实现方法：本机直读，第三方明文优先，安全结论需双端可信。写入时间：2026-12-21 20:28。}
function TGroupSecurity.PairState(AFirst, ASecond: Integer): TGroupLinkState;
var
  ALeft, ARight: TGroupLinkState;
begin
  if AFirst = FLocal then
    Exit(FLinks[ASecond].State);
  if ASecond = FLocal then
    Exit(FLinks[AFirst].State);
  ALeft := FReports[AFirst].States[ASecond];
  ARight := FReports[ASecond].States[AFirst];
  if (ALeft = glPlain) or (ARight = glPlain) then
    Exit(glPlain);
  if (FLinks[AFirst].State = glOffline) or (FLinks[ASecond].State = glOffline) then
  begin
    if (FLinks[AFirst].State = glOffline) and (FLinks[ASecond].State = glOffline) then
      Exit(glOffline);
    if ((ALeft = glOffline) and FLinks[AFirst].Verified) or
      ((ARight = glOffline) and FLinks[ASecond].Verified) then
      Exit(glOffline);
    Exit(glUnknown);
  end;
  if (ALeft = ARight) and FLinks[AFirst].Verified and FLinks[ASecond].Verified then
    Exit(ALeft);
  Result := glUnknown;
end;

{作用：生成不可变界面快照。使用位置：通讯线程轮询。
 实现方法：只统计上三角，单列本机未连接人数。写入时间：2026-12-21 20:28。}
function TGroupSecurity.Summarize: TGroupSummary;
var
  AFirst, ASecond: Integer;
  AState: TGroupLinkState;
begin
  Result := Default(TGroupSummary);
  Result.Count := Length(FMembers);
  for AFirst := 0 to High(FMembers) do
  begin
    if FLinks[AFirst].State = glOffline then
      Inc(Result.Offline);
    for ASecond := AFirst + 1 to High(FMembers) do
    begin
      AState := PairState(AFirst, ASecond);
      Result.Pairs[AFirst, ASecond] := AState;
      case AState of
        glEncrypted: Inc(Result.Encrypted);
        glPlain: Inc(Result.Plain);
        glUnknown: Inc(Result.Unknown);
      end;
    end;
  end;
end;

{作用：编码成员状态。使用位置：变更或定时广播。
 实现方法：群头后按成员顺序追加状态字节。写入时间：2026-12-21 20:28。}
function TGroupSecurity.Encode: TBytes;
var
  AHeader: TReportHeader;
  AIndex: Integer;
begin
  AHeader.Command := Byte(Ord(GroupSecurityCommand));
  AHeader.GroupId := FId;
  AHeader.Revision := FRevision;
  SetLength(Result, SizeOf(AHeader) + Length(FMembers));
  Move(AHeader, Result[0], SizeOf(AHeader));
  for AIndex := 0 to High(FMembers) do
    Result[SizeOf(AHeader) + AIndex] := Ord(FLinks[AIndex].State);
end;

{作用：刷新群链路及过期报告。使用位置：聊天服务定时轮询。
 实现方法：逐成员比较代次和模式，独立决定网络广播与界面更新。写入时间：2026-12-21 20:28。}
function TGroupSecurity.Refresh(ARead: TReadGroupLink; ANow: UInt64; out APayload: TBytes): Boolean;
var
  AIndex: Integer;
  ALink: TGroupLink;
  AChanged: Boolean;
  ANew: TGroupSummary;
begin
  APayload := nil;
  AChanged := FSummary.Count = 0;
  for AIndex := 0 to High(FMembers) do
    if AIndex <> FLocal then
    begin
      ALink := ARead(FMembers[AIndex]);
      if (ALink.Generation <> FLinks[AIndex].Generation) or (ALink.State <> FLinks[AIndex].State) or
        (ALink.Verified <> FLinks[AIndex].Verified) then
        AChanged := True;
      FLinks[AIndex] := ALink;
      if (ALink.State <> glEncrypted) or (FReports[AIndex].Generation <> ALink.Generation) or
        (ANow - FReports[AIndex].Received >= REPORT_EXPIRY_MS) then
        FReports[AIndex] := Default(TReport);
    end;
  if AChanged or (ANow - FLastSent >= REPORT_INTERVAL_MS) then
  begin
    APayload := Encode;
    FLastSent := ANow;
  end;
  ANew := Summarize;
  Result := not CompareMem(@ANew, @FSummary, SizeOf(ANew));
  FSummary := ANew;
end;

{作用：限定报告发送范围。使用位置：聊天服务逐成员发送。
 实现方法：仅使用已建立的加密链路。写入时间：2026-12-21 20:28。}
function TGroupSecurity.CanReport(AIndex: Integer): Boolean;
begin
  Result := FLinks[AIndex].State = glEncrypted;
end;

end.
