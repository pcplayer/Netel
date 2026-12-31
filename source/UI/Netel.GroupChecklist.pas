unit Netel.GroupChecklist;

interface

uses
  Daisy.VCL.Table, Netel.Accounts;

type
  TGroupChecklist = record
  private
    FIds: TArray<string>;
    FTable: TDaisyTable;
  public
    procedure Load(ATable: TDaisyTable; const AGroups: TArray<TAccessGroup>);
    procedure Select(const ASelected: TArray<string>);
    function CheckedIds: TArray<string>;
  end;

implementation

uses
  Daisy.Tables;

{作用：载入候选分组。使用位置：共享目录及博客分类授权。
 实现方法：按快照顺序保留每一行的稳定编号，表格只展示组名。写入时间：2026-12-30 00:55。}
procedure TGroupChecklist.Load(ATable: TDaisyTable; const AGroups: TArray<TAccessGroup>);
var
  AIndex: Integer;
  ARow: TDaisyTableRow;
begin
  FTable := ATable;
  FTable.Rows.BeginUpdate;
  try
    FTable.Rows.Clear;
    SetLength(FIds, Length(AGroups));
    for AIndex := 0 to High(AGroups) do
    begin
      FIds[AIndex] := AGroups[AIndex].Id;
      ARow := FTable.Rows.Add;
      ARow.Cells.Add('');
      ARow.Cells.Add(AGroups[AIndex].Name);
    end;
  finally
    FTable.Rows.EndUpdate;
  end;
end;

{作用：回显当前资源的分组。使用位置：切换资源或刷新名单。
 实现方法：先清除旧选择，再按 ID 勾选仍存在的分组。写入时间：2026-12-30 00:55。}
procedure TGroupChecklist.Select(const ASelected: TArray<string>);
var
  AIndex: Integer;
  AId: string;
begin
  for AIndex := 0 to High(FIds) do
  begin
    FTable.Rows[AIndex].Checked := False;
    for AId in ASelected do
      if AId = FIds[AIndex] then
      begin
        FTable.Rows[AIndex].Checked := True;
        Break;
      end;
  end;
end;

{作用：取得授权草稿。使用位置：保存资源或刷新分组前。
 实现方法：只返回当前名单中已经勾选的编号。写入时间：2026-12-30 00:55。}
function TGroupChecklist.CheckedIds: TArray<string>;
var
  AIndex: Integer;
begin
  Result := nil;
  for AIndex := 0 to High(FIds) do
    if FTable.Rows[AIndex].Checked then
      Result := Result + [FIds[AIndex]];
end;

end.
