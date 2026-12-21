unit Netel.SidebarRows;

interface

uses
  Winapi.Messages, System.Classes, System.Types, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Vcl.Graphics, P2P.ConversationSidebar;

type
  TSidebarAvatarEvent = function(const APeerId: string; AOutgoing: Boolean): TPicture of object;

  TNetelSidebarRows = class(TListBox)
  private type
    TContactCategory = (ccAuthenticatedFriend, ccFriend, ccOnlinePeer);
    TDisplayRow = record
      Category: TContactCategory;
      Data: TSidebarRow;
      Group: Char;
      HasHeading, Visible: Boolean;
    end;
  private
    FRows, FPendingRows: TArray<TDisplayRow>;
    FSelectedId, FPendingId: string;
    FPending: Boolean;
    FUpdating, FGrouped: Boolean;
    FHotId: string;
    FOnResolveAvatar: TSidebarAvatarEvent;
    function PrepareRows(const ARows: TArray<TSidebarRow>): TArray<TDisplayRow>;
    function IndexById(const ARows: TArray<TDisplayRow>; const AId: string): Integer;
    procedure InvalidateRow(AIndex: Integer);
    procedure UpdateRow(AIndex: Integer; const ARow: TDisplayRow);
    procedure SyncStructure(const ARows: TArray<TDisplayRow>);
    procedure ApplyRows(const ARows: TArray<TDisplayRow>; const ASelectedId: string;
      AFinishClick: Boolean);
    function Px(AValue: Integer): Integer;
    function RowHeight: Integer;
    function IsGroupHeading(const APoint: TPoint): Boolean;
    procedure DrawAvatar(const ARow: TSidebarRow; const ARect: TRect);
    procedure DrawLabels(const ARow: TSidebarRow; const ARect: TRect);
    procedure WMLButtonDown(var AMessage: TWMLButtonDown); message WM_LBUTTONDOWN;
    procedure WMLButtonDblClk(var AMessage: TWMLButtonDblClk); message WM_LBUTTONDBLCLK;
    procedure CMMouseLeave(var AMessage: TMessage); message CM_MOUSELEAVE;
  protected
    procedure WndProc(var AMessage: TMessage); override;
    procedure ChangeScale(AM, AD: Integer; AIsDpiChange: Boolean); override;
    procedure MeasureItem(AIndex: Integer; var AHeight: Integer); override;
    procedure DrawItem(AIndex: Integer; ARect: TRect; AState: TOwnerDrawState); override;
    procedure MouseMove(AShift: TShiftState; AX, AY: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetRows(const ARows: TArray<TSidebarRow>; const ASelectedId: string);
    function SelectedId: string;
    function ContextRow(const APoint: TPoint; out ARow: TSidebarRow): Integer;
    function SelectFriendForMenu(const APoint: TPoint): Boolean;
    property OnResolveAvatar: TSidebarAvatarEvent read FOnResolveAvatar write FOnResolveAvatar;
  published
    property Grouped: Boolean read FGrouped write FGrouped default False;
  end;

implementation

uses
  Winapi.Windows, System.SysUtils, System.StrUtils, System.Math, System.Character, System.Generics.Collections,
  System.Generics.Defaults;

const
  WM_APPLY_SIDEBAR = WM_APP + 282;
  CONTACT_HEIGHT = 56;
  CHAT_HEIGHT = 70;
  HEADING_HEIGHT = 28;
  FALLBACK_GROUP = '#';

{作用：设置两个侧栏共用的列表默认样式。使用位置：DFM 创建控件。
 实现方法：启用列表自绘并配置配色及字体。写入时间：2026-12-05 00:55。}
constructor TNetelSidebarRows.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BorderStyle := bsNone;
  Color := $00F7F7F7;
  ParentFont := False;
  Font.Name := 'Microsoft YaHei UI';
  Font.Size := 10;
  Style := lbOwnerDrawVariable;
end;

{作用：获取列表内容行高度。使用位置：VCL 测高。
 实现方法：好友用紧凑行，会话为摘要和时间留出空间。写入时间：2026-12-05 00:55。}
function TNetelSidebarRows.RowHeight: Integer;
begin
  if FGrouped then
    Result := Px(CONTACT_HEIGHT)
  else
    Result := Px(CHAT_HEIGHT);
end;

{作用：判断鼠标是否位于分组标题。使用位置：侧栏鼠标选择。
 实现方法：好友列表按命中行的可选区域计算。写入时间：2026-12-05 00:19。}
function TNetelSidebarRows.IsGroupHeading(const APoint: TPoint): Boolean;
var
  AIndex: Integer;
  ABounds: TRect;
begin
  if not FGrouped then
    Exit(False);
  AIndex := ItemAtPos(APoint, True);
  if AIndex < 0 then
    Exit(False);
  ABounds := ItemRect(AIndex);
  Result := (ABounds.Height > Px(CONTACT_HEIGHT)) and
    (APoint.Y < ABounds.Bottom - MulDiv(CONTACT_HEIGHT, CurrentPPI, 96));
end;

{作用：处理鼠标单击。使用位置：联系人列表。
 实现方法：分组标题不参与选择。写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.WMLButtonDown(var AMessage: TWMLButtonDown);
begin
  if not IsGroupHeading(Point(AMessage.XPos, AMessage.YPos)) then
    inherited;
end;

{作用：处理鼠标双击。使用位置：联系人列表。
 实现方法：分组标题不触发打开私聊。写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.WMLButtonDblClk(var AMessage: TWMLButtonDblClk);
begin
  if not IsGroupHeading(Point(AMessage.XPos, AMessage.YPos)) then
    inherited;
end;

{作用：确定显示名首字母分组。使用位置：接收联系人快照后。
 实现方法：直接读取英文字母，常见汉字按 GB2312 一级汉字的拼音顺序换算。
 写入时间：2026-12-05 00:19。}
function ContactGroup(const AName: string): Char;
const
  INITIALS = 'ABCDEFGHJKLMNOPQRSTWXYZ';
  PINYIN_START: array[1..23] of Word = (
    $B0A1, $B0C5, $B2C1, $B4EE, $B6EA, $B7A2, $B8C1, $B9FE,
    $BBF7, $BFA6, $C0AC, $C2E8, $C4C3, $C5B6, $C5BE, $C6DA,
    $C8BB, $C8F6, $CBFA, $CDDA, $CEF4, $D1B9, $D4D1);
var
  AInitial: Char;
  ABytes: array[0..1] of Byte;
  ACode, AIndex: Integer;
begin
  Result := FALLBACK_GROUP;
  if AName = '' then
    Exit;
  AInitial := UpCase(AName[1]);
  if CharInSet(AInitial, ['A'..'Z']) then
    Exit(AInitial);
  if WideCharToMultiByte(936, WC_NO_BEST_FIT_CHARS, PChar(AName), 1,
    PAnsiChar(@ABytes[0]), SizeOf(ABytes), nil, nil) <> SizeOf(ABytes) then
    Exit;
  ACode := ABytes[0] shl 8 or ABytes[1];
  if (ACode < PINYIN_START[Low(PINYIN_START)]) or (ACode > $D7F9) or
    (ABytes[1] < $A1) or (ABytes[1] > $FE) then
    Exit;
  for AIndex := High(PINYIN_START) downto Low(PINYIN_START) do
    if ACode >= PINYIN_START[AIndex] then
      Exit(INITIALS[AIndex]);
end;

{作用：缩放列表尺寸。使用位置：列表测高与绘制。
 实现方法：按当前监视器 DPI 换算设计坐标。写入时间：2026-12-05 00:19。}
function TNetelSidebarRows.Px(AValue: Integer): Integer;
begin
  Result := MulDiv(AValue, CurrentPPI, 96);
end;

{作用：同步现有行在新 DPI 下的高度。使用位置：VCL 缩放列表。
 实现方法：重新测量每一行并通知原生列表。写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.ChangeScale(AM, AD: Integer; AIsDpiChange: Boolean);
var
  AIndex, AHeight: Integer;
begin
  inherited;
  if not HandleAllocated then
    Exit;
  for AIndex := 0 to Count - 1 do
  begin
    MeasureItem(AIndex, AHeight);
    Perform(LB_SETITEMHEIGHT, AIndex, AHeight);
  end;
end;

{作用：准备显示顺序和分组。使用位置：接收主窗体快照。
 实现方法：聊天沿用传入顺序，联系人按类别、首字母、名称和 GUID 排序。写入时间：2026-12-04 16:00。}
function TNetelSidebarRows.PrepareRows(const ARows: TArray<TSidebarRow>): TArray<TDisplayRow>;
var
  AIndex: Integer;
begin
  SetLength(Result, Length(ARows));
  for AIndex := 0 to High(Result) do
  begin
    Result[AIndex].Visible := True;
    Result[AIndex].Data := ARows[AIndex];
    if Result[AIndex].Data.SortCaption = '' then
      Result[AIndex].Data.SortCaption := ARows[AIndex].Caption;
    if FGrouped then
    begin
      Result[AIndex].Group := ContactGroup(Trim(Result[AIndex].Data.SortCaption));
      if not ARows[AIndex].IsFriend then
        Result[AIndex].Category := ccOnlinePeer
      else if ARows[AIndex].PeerAuthenticated then
        Result[AIndex].Category := ccAuthenticatedFriend
      else
        Result[AIndex].Category := ccFriend;
    end;
  end;
  if not FGrouped then
    Exit;
  TArray.Sort<TDisplayRow>(Result, TComparer<TDisplayRow>.Construct(
    {作用：比较两个联系人。使用位置：列表快照排序。
     实现方法：先比较联系人类别和字母分组，随后比较排序名称与 GUID。写入时间：2026-12-05 00:19。}
    function(const ALeft, ARight: TDisplayRow): Integer
    begin
      if ALeft.Category <> ARight.Category then
        Exit(Ord(ALeft.Category) - Ord(ARight.Category));
      Result := Ord(ALeft.Group) - Ord(ARight.Group);
      if ALeft.Group = FALLBACK_GROUP then
        Result := -Result
      else if ARight.Group = FALLBACK_GROUP then
        Result := -Result;
      if Result = 0 then
        Result := CompareStringEx('zh-CN', NORM_IGNORECASE, PChar(ALeft.Data.SortCaption), -1,
          PChar(ARight.Data.SortCaption), -1, nil, nil, 0) - CSTR_EQUAL;
      if Result = 0 then
        Result := CompareText(ALeft.Data.Id, ARight.Data.Id);
    end));
  for AIndex := 0 to High(Result) do
    Result[AIndex].HasHeading := (AIndex = 0) or
      (Result[AIndex].Group <> Result[AIndex - 1].Group) or
      (Result[AIndex].Category <> Result[AIndex - 1].Category);
end;

{作用：按业务标识定位。使用位置：选择和滚动恢复。
 实现方法：跳过隐藏行，未命中返回 -1。写入时间：2026-12-21 23:09。}
function TNetelSidebarRows.IndexById(const ARows: TArray<TDisplayRow>; const AId: string): Integer;
var
  AIndex: Integer;
begin
  if AId <> '' then
    for AIndex := 0 to High(ARows) do
      if ARows[AIndex].Visible and (ARows[AIndex].Data.Id = AId) then
        Exit(AIndex);
  Result := -1;
end;

{作用：局部重画。使用位置：内容、悬停或顺序发生变化。
 实现方法：仅标记可见范围内的目标矩形，背景由 DrawItem 填充。写入时间：2026-12-21 23:09。}
procedure TNetelSidebarRows.InvalidateRow(AIndex: Integer);
var
  ARect: TRect;
begin
  if (AIndex < 0) or (AIndex >= Count) then
    Exit;
  ARect := ItemRect(AIndex);
  if (ARect.Bottom > 0) and (ARect.Top < ClientHeight) then
    InvalidateRect(Handle, @ARect, False);
end;

{作用：更新一个显示位置。使用位置：接收增量及重排。
 实现方法：比较自绘字段，仅分组标题出现或消失时修改原生行高。写入时间：2026-12-21 23:09。}
procedure TNetelSidebarRows.UpdateRow(AIndex: Integer; const ARow: TDisplayRow);
var
  AOld: TDisplayRow;
  AHeight: Integer;
begin
  AOld := FRows[AIndex];
  if (AOld.Data.Id = ARow.Data.Id) and (AOld.Data.Caption = ARow.Data.Caption) and
    (AOld.Data.Subtitle = ARow.Data.Subtitle) and (AOld.Data.TimeText = ARow.Data.TimeText) and
    (AOld.Data.AvatarId = ARow.Data.AvatarId) and (AOld.Data.HasAvatar = ARow.Data.HasAvatar) and
    (AOld.Data.AvatarContent = ARow.Data.AvatarContent) and
    (AOld.Data.Pinned = ARow.Data.Pinned) and (AOld.Data.IsFriend = ARow.Data.IsFriend) and
    (AOld.Data.PeerAuthenticated = ARow.Data.PeerAuthenticated) and
    (AOld.Category = ARow.Category) and
    (AOld.Group = ARow.Group) and (AOld.HasHeading = ARow.HasHeading) then
  begin
    if AOld.Data.LastIncomingSequence <> ARow.Data.LastIncomingSequence then
      FRows[AIndex].Data.LastIncomingSequence := ARow.Data.LastIncomingSequence;
    if AOld.Data.SortCaption <> ARow.Data.SortCaption then
      FRows[AIndex].Data.SortCaption := ARow.Data.SortCaption;
    Exit;
  end;
  FRows[AIndex] := ARow;
  if AOld.HasHeading <> ARow.HasHeading then
  begin
    MeasureItem(AIndex, AHeight);
    Perform(LB_SETITEMHEIGHT, AIndex, AHeight);
  end;
  InvalidateRow(AIndex);
end;

{作用：同步确实增减的条目。使用位置：列表结构变化。
 实现方法：按 ID 先隐藏并删除缺失项，再插入新项，重排复用已有自绘位置。写入时间：2026-12-21 23:09。}
procedure TNetelSidebarRows.SyncStructure(const ARows: TArray<TDisplayRow>);
var
  AIds: TDictionary<string, Boolean>;
  AIndex: Integer;
begin
  AIds := TDictionary<string, Boolean>.Create;
  try
    for AIndex := 0 to High(ARows) do
      AIds.Add(ARows[AIndex].Data.Id, False);
    for AIndex := High(FRows) downto 0 do
      if AIds.ContainsKey(FRows[AIndex].Data.Id) then
        AIds[FRows[AIndex].Data.Id] := True
      else
      begin
        FRows[AIndex].Visible := False;
        if FHotId = FRows[AIndex].Data.Id then
          FHotId := '';
        Items.Delete(AIndex);
        System.Delete(FRows, AIndex, 1);
      end;
    for AIndex := 0 to High(ARows) do
      if not AIds[ARows[AIndex].Data.Id] then
      begin
        System.Insert(ARows[AIndex], FRows, AIndex);
        try
          Items.Insert(AIndex, ARows[AIndex].Data.Caption);
        except
          System.Delete(FRows, AIndex, 1);
          raise;
        end;
      end;
  finally
    AIds.Free;
  end;
end;

{作用：合并最新快照。使用位置：无捕获的刷新及点击结束。
 实现方法：结构变化按 ID 保持锚点，普通更新不重设选中行。写入时间：2026-12-21 23:09。}
procedure TNetelSidebarRows.ApplyRows(const ARows: TArray<TDisplayRow>;
  const ASelectedId: string; AFinishClick: Boolean);
var
  AIndex, ATop, ANewTop: Integer;
  ATopId: string;
  AStructure: Boolean;
begin
  AStructure := Length(FRows) <> Length(ARows);
  if not AStructure then
    for AIndex := 0 to High(ARows) do
      if FRows[AIndex].Data.Id <> ARows[AIndex].Data.Id then
      begin
        AStructure := True;
        Break;
      end;
  ATop := TopIndex;
  if (ATop >= 0) and (ATop < Length(FRows)) then
    ATopId := FRows[ATop].Data.Id;
  FUpdating := True;
  try
    if AStructure then
      SyncStructure(ARows);
    for AIndex := 0 to High(ARows) do
      UpdateRow(AIndex, ARows[AIndex]);
    if AStructure or AFinishClick or (ASelectedId <> FSelectedId) then
    begin
      ItemIndex := IndexById(FRows, ASelectedId);
      FSelectedId := ASelectedId;
      if Count > 0 then
      begin
        ANewTop := IndexById(FRows, ATopId);
        if not FGrouped and (ATop <= 0) then
          ANewTop := 0;
        if ANewTop < 0 then
          ANewTop := EnsureRange(ATop, 0, Count - 1);
        TopIndex := ANewTop;
      end;
    end;
  finally
    FUpdating := False;
  end;
end;

{作用：接收列表。使用位置：主窗口输入 PIN。
 实现方法：鼠标捕获时只更新原位置的内容，保留最新结构至选择完成。写入时间：2026-12-04 16:00。}
procedure TNetelSidebarRows.SetRows(const ARows: TArray<TSidebarRow>; const ASelectedId: string);
var
  ANew: TArray<TDisplayRow>;
  AIndex, ATarget: Integer;
  ARow: TDisplayRow;
  APositions: TDictionary<string, Integer>;
  AFinishClick: Boolean;
begin
  ANew := PrepareRows(ARows);
  if GetCapture = Handle then
  begin
    FPending := True;
    FPendingRows := ANew;
    FPendingId := ASelectedId;
    APositions := TDictionary<string, Integer>.Create;
    try
      for AIndex := 0 to High(ANew) do
        APositions.Add(ANew[AIndex].Data.Id, AIndex);
      for AIndex := 0 to High(FRows) do
        if APositions.TryGetValue(FRows[AIndex].Data.Id, ATarget) then
        begin
          ARow := FRows[AIndex];
          ARow.Data := ANew[ATarget].Data;
          UpdateRow(AIndex, ARow);
        end;
    finally
      APositions.Free;
    end;
    Exit;
  end;
  AFinishClick := FPending;
  FPending := False;
  FPendingRows := nil;
  FPendingId := '';
  ApplyRows(ANew, ASelectedId, AFinishClick);
end;

{作用：在原生选择通知之后补排，并提供自绘行的当前标题。使用位置：列表窗口消息。
 实现方法：丢失捕获时向本窗口投递消息，键盘匹配和 Items 读取均使用当前行。写入时间：2026-12-21 23:11。}
procedure TNetelSidebarRows.WndProc(var AMessage: TMessage);
var
  AIndex, AOffset: Integer;
  AText: string;
begin
  case AMessage.Msg of
    WM_APPLY_SIDEBAR:
      begin
        if FPending and (GetCapture <> Handle) and not (csDestroying in ComponentState) then
        begin
          FPending := False;
          ApplyRows(FPendingRows, FPendingId, True);
          FPendingRows := nil;
          FPendingId := '';
        end;
        Exit;
      end;
    LB_GETTEXTLEN, LB_GETTEXT:
      if AMessage.WParam < NativeUInt(Length(FRows)) then
      begin
        AText := FRows[AMessage.WParam].Data.Caption;
        AMessage.Result := Length(AText);
        if (AMessage.Msg = LB_GETTEXT) and (AMessage.LParam <> 0) then
          StrPCopy(PChar(AMessage.LParam), AText);
        Exit;
      end;
    LB_FINDSTRING, LB_FINDSTRINGEXACT:
      if (AMessage.LParam <> 0) and (Length(FRows) > 0) then
      begin
        AText := PChar(AMessage.LParam);
        AMessage.Result := LB_ERR;
        AIndex := Integer(AMessage.WParam);
        if (AIndex < -1) or (AIndex > High(FRows)) then
          Exit;
        for AOffset := 1 to Length(FRows) do
        begin
          AIndex := (AIndex + 1) mod Length(FRows);
          if FRows[AIndex].Visible and
            ((AMessage.Msg = LB_FINDSTRING) and StartsText(AText, FRows[AIndex].Data.Caption) or
            SameText(AText, FRows[AIndex].Data.Caption)) then
          begin
            AMessage.Result := AIndex;
            Break;
          end;
        end;
        Exit;
      end;
  end;
  inherited;
  if (AMessage.Msg = WM_CAPTURECHANGED) and FPending and HandleAllocated and
    not (csDestroying in ComponentState) then
    PostMessage(Handle, WM_APPLY_SIDEBAR, 0, 0);
end;

{作用：读取当前选中的条目标识。使用位置：Frame 发送选择 PIN。
 实现方法：数据刷新期间不发布中间选择。写入时间：2026-12-05 00:55。}
function TNetelSidebarRows.SelectedId: string;
var
  AIndex: Integer;
begin
  AIndex := ItemIndex;
  if FUpdating or (AIndex < 0) or (AIndex > High(FRows)) then
    Exit('');
  if not FRows[AIndex].Visible then
    Exit('');
  Result := FRows[AIndex].Data.Id;
  if FPending and (IndexById(FPendingRows, Result) < 0) then
    Result := '';
end;

{作用：为列表测量条目高度。使用位置：添加列表条目及 DPI 缩放。
 实现方法：在组首联系人上方预留独立分组标题。写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.MeasureItem(AIndex: Integer; var AHeight: Integer);
begin
  AHeight := RowHeight;
  if (AIndex >= 0) and (AIndex <= High(FRows)) and FRows[AIndex].HasHeading then
    Inc(AHeight, Px(HEADING_HEIGHT));
end;

{作用：绘制联系人头像。使用位置：列表条目绘制。
 实现方法：裁成圆角方形并绘制缓存头像，缺省时按标识选取配色并绘制姓名首字。
 写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.DrawAvatar(const ARow: TSidebarRow; const ARect: TRect);
const
  AVATAR_COLORS: array[0..5] of TColor =
    ($00907449, $00649E55, $004D87DC, $009B6BAA, $009D9840, $006E7ACC);
var
  APicture: TPicture;
  ACanvas: TCanvas;
  ARegion: HRGN;
  ADC, AIndex, AColorIndex: Integer;
  AInitial: string;
  ATextRect: TRect;
begin
  ACanvas := Canvas;
  APicture := nil;
  if ARow.HasAvatar and Assigned(OnResolveAvatar) then
    APicture := OnResolveAvatar(ARow.AvatarId, False);
  if Assigned(APicture) and Assigned(APicture.Graphic) then
  begin
    ADC := SaveDC(ACanvas.Handle);
    ARegion := CreateRoundRectRgn(ARect.Left, ARect.Top, ARect.Right + 1,
      ARect.Bottom + 1, Px(16), Px(16));
    try
      ExtSelectClipRgn(ACanvas.Handle, ARegion, RGN_AND);
      ACanvas.StretchDraw(ARect, APicture.Graphic);
    finally
      RestoreDC(ACanvas.Handle, ADC);
      DeleteObject(ARegion);
    end;
    Exit;
  end;
  AColorIndex := 0;
  for AIndex := 1 to Length(ARow.Id) do
    AColorIndex := (AColorIndex + Ord(ARow.Id[AIndex])) mod Length(AVATAR_COLORS);
  ACanvas.Brush.Color := AVATAR_COLORS[AColorIndex];
  ACanvas.Pen.Style := psClear;
  ACanvas.RoundRect(ARect.Left, ARect.Top, ARect.Right, ARect.Bottom, Px(16), Px(16));
  AInitial := Trim(ARow.SortCaption);
  if AInitial = '' then
    AInitial := '?';
  AInitial := Copy(AInitial, 1, 1 + Ord(AInitial[1].IsHighSurrogate));
  ACanvas.Font.Color := clWhite;
  ACanvas.Font.Style := [fsBold];
  ACanvas.Brush.Style := bsClear;
  ATextRect := ARect;
  DrawText(ACanvas.Handle, PChar(AInitial), Length(AInitial), ATextRect,
    DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
  ACanvas.Brush.Style := bsSolid;
end;

{作用：绘制分组标题和联系人。使用位置：VCL 列表绘制事件。
 实现方法：绘制悬停或选中底色、头像及可省略的单行名称。
 写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.DrawItem(AIndex: Integer; ARect: TRect;
  AState: TOwnerDrawState);
var
  ACanvas: TCanvas;
  ARow: TDisplayRow;
  AAvatar, AHeading: TRect;
  AAvatarSize, AAvatarTop: Integer;
  ALabel: string;
begin
  if (AIndex < 0) or (AIndex > High(FRows)) then
    Exit;
  ACanvas := Canvas;
  ARow := FRows[AIndex];
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := Color;
  ACanvas.FillRect(ARect);
  if not ARow.Visible then
    Exit;
  ACanvas.Font.Assign(Font);
  if ARow.HasHeading then
  begin
    AHeading := Rect(ARect.Left + Px(20), ARect.Top, ARect.Right, ARect.Top + Px(HEADING_HEIGHT));
    ACanvas.Font.Color := $00828282;
    ACanvas.Font.Style := [fsBold];
    ACanvas.Brush.Style := bsClear;
    case ARow.Category of
      ccAuthenticatedFriend: ALabel := '已添加的认证好友';
      ccFriend: ALabel := '已添加的好友';
      ccOnlinePeer: ALabel := '普通在线用户';
    end;
    ALabel := ALabel + ' · ' + ARow.Group;
    DrawText(ACanvas.Handle, PChar(ALabel), Length(ALabel), AHeading,
      DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
    ARect.Top := AHeading.Bottom;
  end;
  Inc(ARect.Left, Px(8));
  Dec(ARect.Right, Px(5));
  if (odSelected in AState) or (ARow.Data.Id = FHotId) then
  begin
    ACanvas.Brush.Style := bsSolid;
    if odSelected in AState then
      ACanvas.Brush.Color := $00E3E3E3
    else
      ACanvas.Brush.Color := $00EEEEEE;
    ACanvas.Pen.Style := psClear;
    ACanvas.RoundRect(ARect.Left, ARect.Top, ARect.Right, ARect.Bottom, Px(16), Px(16));
  end;
  if FGrouped then
    AAvatarSize := Px(36)
  else
    AAvatarSize := Px(44);
  AAvatarTop := ARect.Top + (ARect.Height - AAvatarSize) div 2;
  AAvatar := Rect(ARect.Left + Px(10), AAvatarTop,
    ARect.Left + Px(10) + AAvatarSize, AAvatarTop + AAvatarSize);
  DrawAvatar(ARow.Data, AAvatar);
  DrawLabels(ARow.Data, Rect(AAvatar.Right + Px(12), ARect.Top,
    ARect.Right - Px(12), ARect.Bottom));
  ACanvas.Pen.Style := psSolid;
end;

{作用：绘制列表标题及会话附加文字。使用位置：共用列表行。
 实现方法：摘要另占一行，短时间靠右长标题以省略号收尾。写入时间：2026-12-05 00:55。}
procedure TNetelSidebarRows.DrawLabels(const ARow: TSidebarRow; const ARect: TRect);
const
  TEXT_FLAGS = DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX;
var
  ATitle, ATime, ASubtitle: TRect;
begin
  ATitle := ARect;
  Canvas.Font.Assign(Font);
  Canvas.Brush.Style := bsClear;
  if not FGrouped then
  begin
    ATitle.Top := ARect.Top + Px(11);
    ATitle.Bottom := ARect.Top + Px(34);
    Canvas.Font.Size := 8;
    Canvas.Font.Color := $00828282;
    if ARow.TimeText <> '' then
    begin
      ATime := ATitle;
      ATime.Left := ATime.Right - Canvas.TextWidth(ARow.TimeText);
      DrawText(Canvas.Handle, PChar(ARow.TimeText), Length(ARow.TimeText), ATime,
        TEXT_FLAGS or DT_RIGHT);
      ATitle.Right := ATime.Left - Px(8);
    end;
    ASubtitle := Rect(ARect.Left, ATitle.Bottom, ARect.Right, ARect.Top + Px(55));
    Canvas.Font.Size := 9;
    if ARow.Subtitle <> '' then
      DrawText(Canvas.Handle, PChar(ARow.Subtitle), Length(ARow.Subtitle), ASubtitle, TEXT_FLAGS)
    else
    begin
      ATitle.Top := ARect.Top;
      ATitle.Bottom := ARect.Bottom;
    end;
    Canvas.Font.Assign(Font);
    Canvas.Font.Style := [fsBold];
  end;
  Canvas.Font.Color := $001B1B1B;
  DrawText(Canvas.Handle, PChar(ARow.Caption), Length(ARow.Caption), ATitle, TEXT_FLAGS);
  Canvas.Brush.Style := bsSolid;
end;

{作用：更新鼠标悬停条目。使用位置：列表鼠标移动。
 实现方法：按条目标识记录悬停状态，仅在状态变化时重绘。
 写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.MouseMove(AShift: TShiftState; AX, AY: Integer);
var
  AIndex: Integer;
  AId: string;
begin
  inherited MouseMove(AShift, AX, AY);
  AIndex := ItemAtPos(Point(AX, AY), True);
  if (AIndex >= 0) and (AIndex <= High(FRows)) and
    FRows[AIndex].Visible and not IsGroupHeading(Point(AX, AY)) then
    AId := FRows[AIndex].Data.Id;
  if FHotId <> AId then
  begin
    InvalidateRow(IndexById(FRows, FHotId));
    FHotId := AId;
    InvalidateRow(IndexById(FRows, FHotId));
  end;
end;

{作用：清除悬停效果。使用位置：鼠标离开列表。
 实现方法：清除悬停标识并重绘。写入时间：2026-12-05 00:19。}
procedure TNetelSidebarRows.CMMouseLeave(var AMessage: TMessage);
begin
  inherited;
  if FHotId = '' then
    Exit;
  InvalidateRow(IndexById(FRows, FHotId));
  FHotId := '';
end;

{作用：定位侧栏菜单目标。使用位置：聊天列表和联系人列表。
 实现方法：忽略分组标题和空白，菜单键沿用当前选中行。写入时间：2026-12-06 22:29。}
function TNetelSidebarRows.ContextRow(const APoint: TPoint; out ARow: TSidebarRow): Integer;
var
  AIndex: Integer;
begin
  if (APoint.X = -1) and (APoint.Y = -1) then
    AIndex := ItemIndex
  else
  begin
    if IsGroupHeading(APoint) then
      Exit(-1);
    AIndex := ItemAtPos(APoint, True);
  end;
  if FUpdating or (AIndex < 0) or (AIndex > High(FRows)) then
    Exit(-1);
  if not FRows[AIndex].Visible or
    (FPending and (IndexById(FPendingRows, FRows[AIndex].Data.Id) < 0)) then
    Exit(-1);
  ARow := FRows[AIndex].Data;
  Result := AIndex;
end;

{作用：选中好友菜单的目标。使用位置：联系人列表右键及菜单键。
 实现方法：只选择命中的好友行。写入时间：2026-12-06 21:43。}
function TNetelSidebarRows.SelectFriendForMenu(const APoint: TPoint): Boolean;
var
  AIndex: Integer;
  ARow: TSidebarRow;
begin
  AIndex := ContextRow(APoint, ARow);
  Result := (AIndex >= 0) and ARow.IsFriend;
  if Result then
    ItemIndex := AIndex;
end;

initialization
  System.Classes.RegisterClass(TNetelSidebarRows);

end.
