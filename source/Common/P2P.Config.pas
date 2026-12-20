unit P2P.Config;

interface

uses
  System.Classes, System.Rtti;

type
  ConfigProperty = class(TCustomAttribute)
  private
    FDescription: string;
  public
    constructor Create(const ADescription: string);
  end;

  {$M+}
  TBaseConfig = class
  private
    procedure WriteLines(const AFileName: string; ALines: TStrings);
    procedure CompleteProperties(const AFileName: string; ALines: TStrings;
      const AContext: TRttiContext; AChanged: Boolean);
    function FormatProperty(AProperty: TRttiProperty): string;
    function PropertyComment(AProperty: TRttiProperty): string;
    function SeparateRecords(ALines: TStrings): Boolean;
    class function IsConfigProperty(AProperty: TRttiProperty): Boolean;
    class function ConfigProperties(const AContext: TRttiContext): TArray<TRttiProperty>;
    function ConfigValue(AProperty: TRttiProperty): string;
  protected
    function SaveEditedFile(const AFileName, AOriginalText: string;
      const AChanges: TArray<string>; AValidated: TBaseConfig): string;
    procedure AssignEditedProperties(ASource: TBaseConfig; const AChanges: TArray<string>);
  public
    function ParameterValues: TArray<string>; virtual;
    procedure Validate; virtual;
    procedure LoadFromFile(const AFileName: string; AWriteDefaults: Boolean = True); virtual;
    procedure CompleteFile(const AFileName: string); virtual;
    procedure SaveToFile(const AFileName: string); virtual;
  end;
  {$M-}

implementation

uses
  System.IOUtils, System.SysUtils, System.Generics.Collections,
  System.TypInfo, Winapi.Windows;

{作用：保存参数说明。
 使用位置：发布属性的特性。
 实现方法：保存声明中的文本。
 写入时间：2026-11-28 20:05。}
constructor ConfigProperty.Create(const ADescription: string);
begin
  inherited Create;
  FDescription := ADescription;
end;

{作用：提供配置校验入口。
 使用位置：加载后、回写前。
 实现方法：由子类覆盖。
 写入时间：2026-11-28 20:05。}
procedure TBaseConfig.Validate;
begin
end;

{作用：判断属性是否由配置系统管理。使用位置：读取键和枚举参数。
 实现方法：核对 published、可读和可写。写入时间：2026-12-06 00:05。}
class function TBaseConfig.IsConfigProperty(AProperty: TRttiProperty): Boolean;
begin
  Result := Assigned(AProperty) and (AProperty.Visibility = mvPublished) and
    AProperty.IsReadable and AProperty.IsWritable;
end;

{作用：枚举可序列化的参数。使用位置：文件保存、参数补全和界面。
 实现方法：按 RTTI 顺序返回发布属性，由调用方保持 RTTI 上下文。写入时间：2026-12-06 00:05。}
class function TBaseConfig.ConfigProperties(const AContext: TRttiContext): TArray<TRttiProperty>;
var
  AProperty: TRttiProperty;
begin
  Result := nil;
  for AProperty in AContext.GetType(Self).GetProperties do
    if IsConfigProperty(AProperty) then
      Result := Result + [AProperty];
end;

{作用：导出参数值。使用位置：编辑快照和界面填表。
 实现方法：按序列化顺序生成发布属性的键值行。写入时间：2026-12-20 21:57。}
function TBaseConfig.ParameterValues: TArray<string>;
var
  AContext: TRttiContext;
  AProperties: TArray<TRttiProperty>;
  AIndex: Integer;
begin
  AContext := TRttiContext.Create;
  try
    AProperties := ConfigProperties(AContext);
    SetLength(Result, Length(AProperties));
    for AIndex := 0 to High(AProperties) do
      Result[AIndex] := FormatProperty(AProperties[AIndex]);
  finally
    AContext.Free;
  end;
end;

{作用：更新配置文件并取得校验后的候选值。使用位置：提交一批编辑时。
 实现方法：保留原文中的未知键和注释，验证临时文件后原子替换。
 写入时间：2026-12-20 21:57。}
function TBaseConfig.SaveEditedFile(const AFileName, AOriginalText: string;
  const AChanges: TArray<string>; AValidated: TBaseConfig): string;
var
  ALines: TStringList;
  APositions: TDictionary<string, Integer>;
  AIndex, ASeparator, ALineIndex: Integer;
  ALine, AKey, AValue, AChange, ATemporary: string;
  AId: TGUID;
begin
  ATemporary := '';
  APositions := nil;
  ALines := TStringList.Create;
  try
    APositions := TDictionary<string, Integer>.Create;
    ALines.Text := AOriginalText;
    for AIndex := 0 to ALines.Count - 1 do
    begin
      ALine := TrimLeft(ALines[AIndex]);
      if (ALine = '') or CharInSet(ALine[1], ['#', ';']) then
        Continue;
      ASeparator := Pos('=', ALine);
      if ASeparator > 1 then
        APositions.AddOrSetValue(UpperCase(Trim(Copy(ALine, 1, ASeparator - 1))), AIndex);
    end;
    for AChange in AChanges do
    begin
      ASeparator := Pos('=', AChange);
      if ASeparator <= 1 then
        raise EConvertError.Create('程序参数须使用 Key=Value');
      AKey := Trim(Copy(AChange, 1, ASeparator - 1));
      AValue := Copy(AChange, ASeparator + 1, MaxInt);
      if (Pos(#13, AValue) <> 0) or (Pos(#10, AValue) <> 0) then
        raise EConvertError.CreateFmt('%s 的值不能跨行', [AKey]);
      if APositions.TryGetValue(UpperCase(AKey), ALineIndex) then
      begin
        ALine := ALines[ALineIndex];
        ALines[ALineIndex] := Copy(ALine, 1, Pos('=', ALine)) + AValue;
      end
      else
        APositions.Add(UpperCase(AKey), ALines.Add(AKey + '=' + AValue));
    end;
    CreateGUID(AId);
    ATemporary := AFileName + '.' + GUIDToString(AId) + '.tmp';
    ALines.SaveToFile(ATemporary, TEncoding.UTF8);
    AValidated.LoadFromFile(ATemporary, False);
    Result := ALines.Text;
    if TFile.ReadAllText(AFileName, TEncoding.UTF8) <> AOriginalText then
      raise EInvalidOpException.Create('配置已在外部修改，请从「程序参数」重新加载后再保存');
    if not MoveFileEx(PChar(ATemporary), PChar(AFileName),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
    ATemporary := '';
  finally
    if ATemporary <> '' then
      Winapi.Windows.DeleteFile(PChar(ATemporary));
    APositions.Free;
    ALines.Free;
  end;
end;

{作用：应用经过校验的属性值。使用位置：保存成功后的配置发布。
 实现方法：只按提交的键从同类型候选对象复制发布属性。
 写入时间：2026-12-20 21:57。}
procedure TBaseConfig.AssignEditedProperties(ASource: TBaseConfig; const AChanges: TArray<string>);
var
  AContext: TRttiContext;
  AKeys: TDictionary<string, Byte>;
  AChange: string;
  AProperty: TRttiProperty;
begin
  AContext := TRttiContext.Create;
  AKeys := nil;
  try
    AKeys := TDictionary<string, Byte>.Create;
    for AChange in AChanges do
      AKeys.AddOrSetValue(UpperCase(Trim(Copy(AChange, 1, Pos('=', AChange) - 1))), 0);
    for AProperty in ConfigProperties(AContext) do
      if AKeys.ContainsKey(UpperCase(AProperty.Name)) then
        AProperty.SetValue(Self, AProperty.GetValue(ASource));
  finally
    AKeys.Free;
    AContext.Free;
  end;
end;

{作用：读取平铺的配置文件。
 使用位置：配置子类初始化之后。
 实现方法：按属性名映射 UTF-8 键值并检查类型，按需将默认值补写到文件。
 写入时间：2026-11-24 19:04。}
procedure TBaseConfig.LoadFromFile(const AFileName: string; AWriteDefaults: Boolean);
var
  ALines: TStringList;
  AContext: TRttiContext;
  AProperty: TRttiProperty;
  ALine, AKey, AText: string;
  ASeparator, AIndex: Integer;
  AInteger: Integer;
  ABoolean, AExists: Boolean;
begin
  ALines := TStringList.Create;
  AContext := TRttiContext.Create;
  try
    AExists := TFile.Exists(AFileName);
    if AExists then
      ALines.LoadFromFile(AFileName, TEncoding.UTF8);
    for AIndex := 0 to ALines.Count - 1 do
    begin
      ALine := TrimLeft(ALines[AIndex]);
      if (ALine = '') or CharInSet(ALine[1], [';', '#']) then
        Continue;
      ASeparator := Pos('=', ALine);
      if ASeparator <= 1 then
        raise EConvertError.CreateFmt('%s(%d): expected Key=Value', [AFileName, AIndex + 1]);
      AKey := Trim(Copy(ALine, 1, ASeparator - 1));
      AText := Copy(ALine, ASeparator + 1, MaxInt);
      AProperty := AContext.GetType(ClassType).GetProperty(AKey);
      if not IsConfigProperty(AProperty) then
        Continue;
      case AProperty.PropertyType.TypeKind of
        tkUString:
          begin
            AProperty.SetValue(Self, AText);
            Continue;
          end;
        tkInteger:
          if (AProperty.PropertyType.Handle = TypeInfo(Integer)) and
            TryStrToInt(Trim(AText), AInteger) then
          begin
            AProperty.SetValue(Self, AInteger);
            Continue;
          end;
        tkEnumeration:
          if (AProperty.PropertyType.Handle = TypeInfo(Boolean)) and
            TryStrToBool(Trim(AText), ABoolean) then
          begin
            AProperty.SetValue(Self, ABoolean);
            Continue;
          end;
      end;
      raise EConvertError.CreateFmt('%s(%d): invalid value for %s',
        [AFileName, AIndex + 1, AKey]);
    end;
    Validate;
    if AWriteDefaults then
      CompleteProperties(AFileName, ALines, AContext, not AExists);
  finally
    AContext.Free;
    ALines.Free;
  end;
end;

{作用：补齐现有配置文本。使用位置：启动完成默认值及迁移值后。
 实现方法：使用当前属性补写缺项和说明，保留已有键值与注释。
 写入时间：2026-12-20 18:13。}
procedure TBaseConfig.CompleteProperties(const AFileName: string; ALines: TStrings;
  const AContext: TRttiContext; AChanged: Boolean);
var
  AKeys: TDictionary<string, Integer>;
  AProperty: TRttiProperty;
  ALine, AKey, AComment: string;
  AIndex, ASeparator: Integer;
begin
  AKeys := TDictionary<string, Integer>.Create;
  try
    for AIndex := 0 to ALines.Count - 1 do
    begin
      ALine := TrimLeft(ALines[AIndex]);
      if (ALine = '') or CharInSet(ALine[1], [';', '#']) then
        Continue;
      ASeparator := Pos('=', ALine);
      if ASeparator > 1 then
      begin
        AKey := Trim(Copy(ALine, 1, ASeparator - 1));
        AProperty := AContext.GetType(ClassType).GetProperty(AKey);
        if IsConfigProperty(AProperty) then
          AKeys.AddOrSetValue(AProperty.Name, AIndex);
      end;
    end;
    for AProperty in ConfigProperties(AContext) do
    begin
      AComment := PropertyComment(AProperty);
      if not AKeys.TryGetValue(AProperty.Name, AIndex) then
      begin
        ALines.Add(AComment);
        ALines.Add(FormatProperty(AProperty));
        AChanged := True;
      end
      else if (AIndex = 0) or (ALines[AIndex - 1] <> AComment) then
      begin
        ALines[AIndex] := AComment + sLineBreak + ALines[AIndex];
        AChanged := True;
      end;
    end;
    if SeparateRecords(ALines) or AChanged then
      WriteLines(AFileName, ALines);
  finally
    AKeys.Free;
  end;
end;

{作用：为已加载的配置补齐文件。使用位置：应用启动。
 实现方法：读取文本以便合并，只用现有对象补全缺项，不重复反序列化。
 写入时间：2026-12-20 18:13。}
procedure TBaseConfig.CompleteFile(const AFileName: string);
var
  ALines: TStringList;
  AContext: TRttiContext;
  AExists: Boolean;
begin
  ALines := TStringList.Create;
  AContext := TRttiContext.Create;
  try
    AExists := TFile.Exists(AFileName);
    if AExists then
      ALines.LoadFromFile(AFileName, TEncoding.UTF8);
    CompleteProperties(AFileName, ALines, AContext, not AExists);
  finally
    AContext.Free;
    ALines.Free;
  end;
end;

{作用：显式保存配置。
 使用位置：调用方要求持久化时。
 实现方法：枚举可读写的发布属性，写完临时文件后替换目标。
 写入时间：2026-11-24 19:04。}
procedure TBaseConfig.SaveToFile(const AFileName: string);
var
  ALines: TStringList;
  AContext: TRttiContext;
  AProperty: TRttiProperty;
begin
  ALines := TStringList.Create;
  AContext := TRttiContext.Create;
  try
    for AProperty in ConfigProperties(AContext) do
    begin
      ALines.Add(PropertyComment(AProperty));
      ALines.Add(FormatProperty(AProperty));
    end;
    SeparateRecords(ALines);
    WriteLines(AFileName, ALines);
  finally
    AContext.Free;
    ALines.Free;
  end;
end;

{作用：在相邻配置记录间加空行。
 使用位置：启动补全和显式保存。
 实现方法：展开新加的注释行，检查键值行后是否紧接下一条记录。
 写入时间：2026-11-28 20:15。}
function TBaseConfig.SeparateRecords(ALines: TStrings): Boolean;
var
  AIndex: Integer;
  APrevious: string;
begin
  Result := False;
  ALines.Text := ALines.Text;
  for AIndex := ALines.Count - 2 downto 1 do
  begin
    if not ALines[AIndex].StartsWith('# ') or (Pos('=', ALines[AIndex + 1]) <= 1) then
      Continue;
    APrevious := TrimLeft(ALines[AIndex - 1]);
    if (Pos('=', APrevious) <= 1) or CharInSet(APrevious[1], ['#', ';']) then
      Continue;
    ALines.Insert(AIndex, '');
    Result := True;
  end;
end;

{作用：生成属性注释。
 使用位置：补全及显式保存。
 实现方法：读取属性特性，并将说明转换为单行。
 写入时间：2026-11-28 20:05。}
function TBaseConfig.PropertyComment(AProperty: TRttiProperty): string;
var
  AAttribute: TCustomAttribute;
begin
  Result := '# ' + AProperty.Name;
  for AAttribute in AProperty.GetAttributes do
    if AAttribute is ConfigProperty then
      Exit(Result + ': ' + ConfigProperty(AAttribute).FDescription
        .Replace(#13, ' ').Replace(#10, ' '));
end;

{作用：生成属性的键值行。
 使用位置：补全及显式保存。
 实现方法：按属性类型转换并拒绝多行值。
 写入时间：2026-11-28 20:05。}
function TBaseConfig.FormatProperty(AProperty: TRttiProperty): string;
begin
  Result := AProperty.Name + '=' + ConfigValue(AProperty);
end;

{作用：格式化参数属性值。使用位置：配置序列化及参数编辑器。
 实现方法：按支持的类型输出单行文本。写入时间：2026-12-06 00:05。}
function TBaseConfig.ConfigValue(AProperty: TRttiProperty): string;
var
  AValue: TValue;
begin
  AValue := AProperty.GetValue(Self);
  if AValue.IsType<string> then
    Result := AValue.AsString
  else if AValue.IsType<Integer> then
    Result := IntToStr(AValue.AsInteger)
  else if AValue.IsType<Boolean> then
    Result := BoolToStr(AValue.AsBoolean, True)
  else
    raise EConvertError.CreateFmt('Unsupported configuration property %s', [AProperty.Name]);
  if (Pos(#10, Result) > 0) or (Pos(#13, Result) > 0) then
    raise EConvertError.CreateFmt('Multiline configuration property %s', [AProperty.Name]);
end;

{作用：写入完整配置。
 使用位置：补全及显式保存。
 实现方法：在同目录写临时文件后替换目标。
 写入时间：2026-11-28 20:05。}
procedure TBaseConfig.WriteLines(const AFileName: string; ALines: TStrings);
var
  ATarget, ATemporary: string;
  AId: TGUID;
begin
  ATarget := ExpandFileName(AFileName);
  CreateGUID(AId);
  ATemporary := ATarget + GUIDToString(AId) + '.tmp';
  try
    ALines.SaveToFile(ATemporary, TEncoding.UTF8);
    if not MoveFileEx(PChar(ATemporary), PChar(ATarget), MOVEFILE_REPLACE_EXISTING) then
      RaiseLastOSError;
  finally
    if TFile.Exists(ATemporary) then
      TFile.Delete(ATemporary);
  end;
end;

end.
