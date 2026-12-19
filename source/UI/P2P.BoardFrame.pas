unit P2P.BoardFrame;

interface

uses
  Daisy.VCL.Select,
  Winapi.Windows, System.Classes, System.SysUtils, System.Types, System.Generics.Collections,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics, Vcl.ActnList,
  Vcl.Menus, Vcl.Dialogs, Daisy.VCL.Button, P2P.Board.Data, P2P.Comm.Intf, P2P.CommData;

type
  TBoardPinData = class(TCommData)
  public
    ChatId, DraftPeer: string;
    Operations: TArray<TBoardOperation>;
  end;

  TBoardMode = (bmPen, bmSelect, bmPaste);

  TBoardFrame = class(TFrame, ICommReceiver)
    ToolsPanel: TPanel;
    OperationsButton, CaptureButton: TDaisyButton;
    WidthLabel, ColorLabel, ModeLabel: TLabel;
    WidthCombo, ColorCombo: TDaisySelect;
    CanvasScroll: TScrollBox;
    PaintSurface: TPaintBox;
    BoardActions: TActionList;
    MenuAction, PenAction, SelectAction, PasteAction, DeleteAction, OpenAction, SaveAction: TAction;
    CaptureAction, NewBoardAction: TAction;
    OperationsMenu: TPopupMenu;
    PenItem, SelectItem, PasteItem, DeleteItem, FileSeparator, OpenItem, SaveItem: TMenuItem;
    NewBoardItem: TMenuItem;
    PictureDialog, BoardOpenDialog: TOpenDialog;
    BoardSaveDialog: TSaveDialog;
    procedure PaintSurfacePaint(ASender: TObject);
    procedure PaintSurfaceMouseDown(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure PaintSurfaceMouseMove(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
    procedure PaintSurfaceMouseUp(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure ShowMenu(ASender: TObject);
    procedure UsePen(ASender: TObject);
    procedure UseSelection(ASender: TObject);
    procedure PasteImage(ASender: TObject);
    procedure CaptureImage(ASender: TObject);
    procedure DeleteSelected(ASender: TObject);
    procedure OpenBoard(ASender: TObject);
    procedure SaveBoard(ASender: TObject);
    procedure NewBoard(ASender: TObject);
  private
    FChatId, FDraftPeer, FLocalPeerId: string;
    FOutputPin: ICommReceiver;
    FDocument: TBoardDocument;
    FGeneration: TBoardGeneration;
    FItems: TArray<TBoardOperation>;
    FMode: TBoardMode;
    FCanEdit, FSessionCanEdit: Boolean;
    FBase, FBuffer: TBitmap;
    FBaseDirty: Boolean;
    FImages: TObjectDictionary<TGUID, TBitmap>;
    FImageBytes: Integer;
    FSelected: TGUID;
    FPendingImage: TBytes;
    FDrawing, FDragging: Boolean;
    FPoints: TList<TPoint>;
    FAnchor, FDragPosition, FPressPoint: TPoint;
    FInProgress: TBoardOperation;
    procedure Receive(const AData: ICommData);
    function ApplyOperations(const AOperations: TArray<TBoardOperation>): Boolean;
    procedure SwitchBoard(const AGeneration: TBoardGeneration);
    procedure Commit(const AOperations: TArray<TBoardOperation>);
    procedure SetMode(AMode: TBoardMode);
    procedure PrepareImage(const AImage: TBytes);
    procedure SetCanEdit(AValue: Boolean);
    procedure AddPoint(const APoint: TPoint; ALast: Boolean);
    function CanvasPoint(AX, AY: Integer): TPoint;
    function FindSelected(out AItem: TBoardOperation): Boolean;
    function HitTest(const APoint: TPoint): TGUID;
    function GetBitmap(const AItem: TBoardOperation; out ATemporary: Boolean): TBitmap;
    procedure DrawItem(ACanvas: TCanvas; const AItem: TBoardOperation;
      ASelection: Boolean; AOnlyOutline: Boolean = False);
    procedure RebuildBase;
    procedure DrawBoard;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure CancelGesture;
    procedure HandleBoardKey(var AKey: Word; AShift: TShiftState);
    property ChatId: string read FChatId write FChatId;
    property DraftPeer: string read FDraftPeer write FDraftPeer;
    property LocalPeerId: string write FLocalPeerId;
    property CanEdit: Boolean read FCanEdit write SetCanEdit;
    property OutputPin: ICommReceiver write FOutputPin;
  end;

implementation

uses
  System.Math, System.UITypes, Vcl.Imaging.Jpeg, P2P.ChatImageForm,
  P2P.Protocol, P2P.ScreenCaptureForm;

{$R *.dfm}

type
  TPaintBoxAccess = class(TPaintBox);

const
  BOARD_IMAGE_CACHE_BYTES = 32 * 1024 * 1024;
  BOARD_HIT_TOLERANCE = 5;
  BOARD_LIMIT_REACHED_TEXT = '画板操作已达上限';
  BOARD_WIDTH_VALUES: array[0..5] of Byte = (1, 2, 4, 8, 16, 32);
  BOARD_COLORS: array[0..7] of TColor = (clBlack, $00262BDC, $00E36822, $00568D16,
    $00802391, $00188FED, $0021748B, clWhite);

{作用：创建设计期控件和运行期对象。使用位置：VCL 主线程的画板界面。
 实现方法：装载 DFM 后创建模型、图像缓存和绘图缓冲。写入时间：2026-12-01 14:05。}
constructor TBoardFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FDocument := TBoardDocument.Create;
  FPoints := TList<TPoint>.Create;
  FImages := TObjectDictionary<TGUID, TBitmap>.Create([doOwnsValues]);
  FBase := TBitmap.Create;
  FBase.PixelFormat := pf24bit;
  FBuffer := TBitmap.Create;
  FBuffer.PixelFormat := pf24bit;
  // 双缓冲画面覆盖整个 PaintBox，重绘时无需滚动容器先擦除背景。
  PaintSurface.ControlStyle := PaintSurface.ControlStyle + [csOpaque];
  FBaseDirty := True;
  SetCanEdit(True);
end;

{作用：释放画板拥有的资源。使用位置：VCL 主线程的画板界面。
 实现方法：先断开输出 PIN，再释放画布缓冲和模型。写入时间：2026-12-01 14:05。}
destructor TBoardFrame.Destroy;
begin
  FOutputPin := nil;
  FBuffer.Free;
  FBase.Free;
  FImages.Free;
  FPoints.Free;
  FDocument.Free;
  inherited;
end;

{作用：验证并解码画板中的 JPEG。使用位置：VCL 主线程的画板界面。
 实现方法：通过聊天图片解码器将 JPEG 展开为有界位图。写入时间：2026-12-01 14:05。}
function LoadBoardBitmap(const ABytes: TBytes): TBitmap;
var
  AJpeg: TJPEGImage;
begin
  AJpeg := TJPEGImage.Create;
  try
    DecodeChatJpeg(ABytes, AJpeg);
    Result := TBitmap.Create;
    try
      ScaleChatBitmap(AJpeg, Result, CHAT_IMAGE_MAX_DIMENSION, CHAT_IMAGE_MAX_DIMENSION);
    except
      Result.Free;
      raise;
    end;
  finally
    AJpeg.Free;
  end;
end;

{作用：读取或缓存解码后的位图。使用位置：VCL 主线程的画板界面。
 实现方法：有缓存时复用，否则按剩余缓存额度决定所有权。写入时间：2026-12-01 14:05。}
function TBoardFrame.GetBitmap(const AItem: TBoardOperation;
  out ATemporary: Boolean): TBitmap;
var
  ABytes: Integer;
begin
  ATemporary := False;
  if FImages.TryGetValue(AItem.ObjectId, Result) then
    Exit;
  try
    Result := LoadBoardBitmap(AItem.Image);
  except
    on EInvalidGraphic do
      Exit(nil);
    on EInvalidGraphicOperation do
      Exit(nil);
  end;
  ABytes := Result.Width * Result.Height * SizeOf(Cardinal);
  ATemporary := FImageBytes + ABytes > BOARD_IMAGE_CACHE_BYTES;
  if not ATemporary then
  begin
    FImages.Add(AItem.ObjectId, Result);
    Inc(FImageBytes, ABytes);
  end;
end;

{作用：按图元类型绘制曲线或图片。使用位置：VCL 主线程的画板界面。
 实现方法：以相对点生成折线，图片使用锚点和实际尺寸绘制。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.DrawItem(ACanvas: TCanvas; const AItem: TBoardOperation;
  ASelection, AOnlyOutline: Boolean);
var
  ABitmap: TBitmap;
  ATemporary: Boolean;
  ARect: TRect;
  APoints: TArray<TPoint>;
  AIndex, ARadius: Integer;
begin
  if AItem.Kind = bkImage then
  begin
    ABitmap := GetBitmap(AItem, ATemporary);
    if not Assigned(ABitmap) then
      Exit;
    try
      ARect := Rect(AItem.Origin.X, AItem.Origin.Y,
        AItem.Origin.X + ABitmap.Width, AItem.Origin.Y + ABitmap.Height);
      if not AOnlyOutline then
        ACanvas.Draw(ARect.Left, ARect.Top, ABitmap);
    finally
      if ATemporary then
        ABitmap.Free;
    end;
  end
  else
  begin
    if Length(AItem.Points) = 0 then
      Exit;
    SetLength(APoints, Length(AItem.Points));
    ARect := Rect(MaxInt, MaxInt, -MaxInt, -MaxInt);
    for AIndex := 0 to High(APoints) do
    begin
      APoints[AIndex] := AItem.Origin + AItem.Points[AIndex];
      ARect.Left := Min(ARect.Left, APoints[AIndex].X);
      ARect.Top := Min(ARect.Top, APoints[AIndex].Y);
      ARect.Right := Max(ARect.Right, APoints[AIndex].X);
      ARect.Bottom := Max(ARect.Bottom, APoints[AIndex].Y);
    end;
    if not AOnlyOutline then
    begin
      ACanvas.Pen.Style := psSolid;
      ACanvas.Pen.Color := TColor(AItem.Color);
      ACanvas.Pen.Width := AItem.Width;
      if Length(APoints) > 1 then
        ACanvas.Polyline(APoints)
      else if AItem.Width = 1 then
        ACanvas.Pixels[APoints[0].X, APoints[0].Y] := TColor(AItem.Color)
      else
      begin
        ARadius := (AItem.Width + 1) div 2;
        ACanvas.Pen.Width := 1;
        ACanvas.Brush.Style := bsSolid;
        ACanvas.Brush.Color := TColor(AItem.Color);
        ACanvas.Ellipse(ARect.Left - ARadius, ARect.Top - ARadius,
          ARect.Left + ARadius, ARect.Top + ARadius);
      end;
    end;
    InflateRect(ARect, AItem.Width div 2 + 1, AItem.Width div 2 + 1);
  end;
  if ASelection then
  begin
    InflateRect(ARect, 3, 3);
    ACanvas.Brush.Style := bsClear;
    ACanvas.Pen.Width := 1;
    ACanvas.Pen.Style := psDot;
    ACanvas.Pen.Color := clHighlight;
    ACanvas.Rectangle(ARect);
    ACanvas.Pen.Style := psSolid;
    ACanvas.Brush.Style := bsSolid;
  end;
end;

{作用：计算点击位置到折线线段的距离平方。使用位置：VCL 主线程的画板界面。
 实现方法：将点投影到线段上，边界以起止点截断。写入时间：2026-12-01 14:05。}
function StrokeDistanceSquared(const APoint, AStart, AEnd: TPoint): Double;
var
  AX, AY, ADistance, ARatio: Double;
begin
  AX := AEnd.X - AStart.X;
  AY := AEnd.Y - AStart.Y;
  ADistance := Sqr(AX) + Sqr(AY);
  ARatio := 0;
  if ADistance > 0 then
    ARatio := EnsureRange(((APoint.X - AStart.X) * AX + (APoint.Y - AStart.Y) * AY) /
      ADistance, 0.0, 1.0);
  Result := Sqr(APoint.X - AStart.X - ARatio * AX) + Sqr(APoint.Y - AStart.Y - ARatio * AY);
end;

{作用：使用点到线段距离测试曲线命中。使用位置：VCL 主线程的画板界面。
 实现方法：结合笔宽与点击容差逐段判断。写入时间：2026-12-01 14:05。}
function StrokeHit(const AItem: TBoardOperation; const APoint: TPoint): Boolean;
var
  AIndex: Integer;
  APrevious, ANext, ARelative: TPoint;
  ARadiusSquared: Double;
begin
  ARelative := APoint - AItem.Origin;
  APrevious := AItem.Points[0];
  ARadiusSquared := Sqr(AItem.Width / 2 + BOARD_HIT_TOLERANCE);
  for AIndex := 0 to High(AItem.Points) do
  begin
    ANext := AItem.Points[AIndex];
    if StrokeDistanceSquared(ARelative, APrevious, ANext) <= ARadiusSquared then
      Exit(True);
    APrevious := ANext;
  end;
  Result := False;
end;

{作用：从最上层查找命中的图元。使用位置：VCL 主线程的画板界面。
 实现方法：逆叠放顺序测试线段距离或图片矩形。写入时间：2026-12-01 14:05。}
function TBoardFrame.HitTest(const APoint: TPoint): TGUID;
var
  AIndex: Integer;
  AItem: TBoardOperation;
  ABitmap: TBitmap;
  ATemporary: Boolean;
  ARelative: TPoint;
begin
  for AIndex := High(FItems) downto 0 do
  begin
    AItem := FItems[AIndex];
    if AItem.Kind = bkStroke then
    begin
      if StrokeHit(AItem, APoint) then
        Exit(AItem.ObjectId);
    end
    else
    begin
      ARelative := APoint - AItem.Origin;
      if (ARelative.X < 0) or (ARelative.Y < 0) or
        (ARelative.X >= CHAT_IMAGE_MAX_DIMENSION) or (ARelative.Y >= CHAT_IMAGE_MAX_DIMENSION) then
        Continue;
      ABitmap := GetBitmap(AItem, ATemporary);
      try
        if Assigned(ABitmap) and (ARelative.X < ABitmap.Width) and (ARelative.Y < ABitmap.Height) then
          Exit(AItem.ObjectId);
      finally
        if ATemporary then
          ABitmap.Free;
      end;
    end;
  end;
  Result := TGUID.Empty;
end;

{作用：按图元标识查找当前选择。使用位置：VCL 主线程的画板界面。
 实现方法：从当前可见数组读取最新版本的图元。写入时间：2026-12-01 14:05。}
function TBoardFrame.FindSelected(out AItem: TBoardOperation): Boolean;
var
  AIndex: Integer;
begin
  for AIndex := 0 to High(FItems) do
    if IsEqualGUID(FItems[AIndex].ObjectId, FSelected) then
    begin
      AItem := FItems[AIndex];
      Exit(True);
    end;
  AItem := Default(TBoardOperation);
  Result := False;
end;

{作用：重画固定图元并跳过拖动中的图元。使用位置：VCL 主线程的画板界面。
 实现方法：按确定顺序重画静态底图，拖动内容单独预览。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.RebuildBase;
var
  AItem: TBoardOperation;
begin
  FBase.Canvas.Brush.Color := clWhite;
  FBase.Canvas.FillRect(Rect(0, 0, BOARD_WIDTH, BOARD_HEIGHT));
  for AItem in FItems do
    if not FDragging or not IsEqualGUID(AItem.ObjectId, FSelected) then
      DrawItem(FBase.Canvas, AItem, False);
  FBaseDirty := False;
end;

{作用：复制静态画布并绘制交互预览。使用位置：VCL 主线程的画板界面。
 实现方法：在离屏位图叠加选框及手势，再按控件尺寸绘制。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.DrawBoard;
var
  AItem: TBoardOperation;
begin
  if not Assigned(FBase) then
    Exit;
  if FBase.Empty then
  begin
    FBase.SetSize(BOARD_WIDTH, BOARD_HEIGHT);
    FBuffer.SetSize(BOARD_WIDTH, BOARD_HEIGHT);
  end;
  if FBaseDirty then
    RebuildBase;
  FBuffer.Canvas.Draw(0, 0, FBase);
  if FindSelected(AItem) then
  begin
    if FDragging then
      AItem.Origin := FDragPosition;
    DrawItem(FBuffer.Canvas, AItem, True, not FDragging);
  end;
  if FDrawing then
  begin
    AItem := FInProgress;
    AItem.Points := FPoints.ToArray;
    DrawItem(FBuffer.Canvas, AItem, False);
  end;
  PaintSurface.Canvas.StretchDraw(PaintSurface.ClientRect, FBuffer);
end;

{作用：绘制画布和当前手势。使用位置：VCL 主线程的画板界面。
 实现方法：统一委托给画布绘制入口。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.PaintSurfacePaint(ASender: TObject);
begin
  DrawBoard;
end;

{作用：按顺序合并操作并按需重绘画布。使用位置：VCL 主线程的画板界面。
 实现方法：记录拒绝结果，释放已删除图元的位图并刷新画布。写入时间：2026-12-01 14:05。}
function TBoardFrame.ApplyOperations(const AOperations: TArray<TBoardOperation>): Boolean;
var
  AOperation, ASelected: TBoardOperation;
  ABitmap: TBitmap;
  AChanged: Boolean;
  AComparison: Integer;
begin
  Result := True;
  AChanged := False;
  for AOperation in AOperations do
  begin
    AComparison := CompareBoardGenerations(AOperation.Generation, FGeneration);
    if AComparison < 0 then
    begin
      Result := False;
      Continue;
    end;
    if AComparison > 0 then
    begin
      SwitchBoard(AOperation.Generation);
      AChanged := True;
    end;
    if AOperation.Kind = bkNewBoard then
      Continue;
    if not FDocument.Apply(AOperation) then
    begin
      Result := False;
      Continue;
    end;
    AChanged := True;
    if (AOperation.Kind = bkDelete) and FImages.TryGetValue(AOperation.ObjectId, ABitmap) then
    begin
      Dec(FImageBytes, ABitmap.Width * ABitmap.Height * SizeOf(Cardinal));
      FImages.Remove(AOperation.ObjectId);
    end;
  end;
  SetCanEdit(FSessionCanEdit);
  if not AChanged then
    Exit;
  FItems := FDocument.VisibleItems;
  if not IsEqualGUID(FSelected, TGUID.Empty) and not FindSelected(ASelected) then
  begin
    FSelected := TGUID.Empty;
    CancelGesture;
  end;
  DeleteAction.Enabled := FCanEdit and not IsEqualGUID(FSelected, TGUID.Empty);
  FBaseDirty := True;
  PaintSurface.Invalidate;
end;

{作用：切换到空白画板文档。使用位置：画板主线程合并更高代次。
 实现方法：创建新模型并清理旧文档的画面缓存和交互状态。写入时间：2026-12-17 22:40。}
procedure TBoardFrame.SwitchBoard(const AGeneration: TBoardGeneration);
var
  APrevious: TBoardDocument;
begin
  APrevious := FDocument;
  FDocument := TBoardDocument.Create;
  APrevious.Free;
  FGeneration := AGeneration;
  FItems := nil;
  FImages.Clear;
  FImageBytes := 0;
  SetMode(bmPen);
end;

{作用：接收宿主分派的画板 PIN 数据。使用位置：VCL 主线程的画板界面。
 实现方法：核对包类型与会话 ID 后应用操作批次。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.Receive(const AData: ICommData);
var
  APacket: TBoardPinData;
begin
  if not (AData is TBoardPinData) then
    Exit;
  APacket := AData as TBoardPinData;
  if APacket.ChatId = FChatId then
    ApplyOperations(APacket.Operations);
end;

{作用：先更新本机图元，再把同批操作交给输出 PIN。使用位置：VCL 主线程的画板界面。
 实现方法：用受管理的值记录携带操作和会话标识。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.Commit(const AOperations: TArray<TBoardOperation>);
var
  APacket: TBoardPinData;
  AData: ICommData;
  ABatch: TArray<TBoardOperation>;
  AIndex: Integer;
begin
  ABatch := Copy(AOperations);
  for AIndex := 0 to High(ABatch) do
    if ABatch[AIndex].Kind <> bkNewBoard then
      ABatch[AIndex].Generation := FGeneration;
  if not ApplyOperations(ABatch) then
    Exit;
  if Assigned(FOutputPin) then
  begin
    APacket := TBoardPinData.Create;
    AData := APacket;
    APacket.ChatId := FChatId;
    APacket.DraftPeer := FDraftPeer;
    APacket.Operations := ABatch;
    FOutputPin.Receive(AData);
  end;
end;

{作用：释放鼠标捕获并终止本地预览。使用位置：VCL 主线程的画板界面。
 实现方法：复位采样、拖动缓存与画布绘制标志。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.CancelGesture;
begin
  if FDrawing or FDragging then
    TPaintBoxAccess(PaintSurface).MouseCapture := False;
  if FDragging then
    FBaseDirty := True;
  FDrawing := False;
  FDragging := False;
  FPoints.Clear;
  FInProgress := Default(TBoardOperation);
  PaintSurface.Invalidate;
end;

{作用：取消手势并更新模式提示。使用位置：VCL 主线程的画板界面。
 实现方法：切换画笔、选择或放置状态，清理上次选择。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.SetMode(AMode: TBoardMode);
begin
  CancelGesture;
  FMode := AMode;
  FSelected := TGUID.Empty;
  FBaseDirty := True;
  DeleteAction.Enabled := False;
  if AMode <> bmPaste then
    FPendingImage := nil;
  PaintSurface.Cursor := crDefault;
  if not FCanEdit then
  begin
    if FDocument.CanEdit then
      ModeLabel.Caption := '会话已关闭'
    else
      ModeLabel.Caption := BOARD_LIMIT_REACHED_TEXT;
    Exit;
  end;
  case AMode of
    bmPen:
      begin
        ModeLabel.Caption := '画笔';
        PaintSurface.Cursor := crCross;
      end;
    bmSelect: ModeLabel.Caption := '选择与移动';
    bmPaste:
      begin
        ModeLabel.Caption := '点击画布放置图片';
        PaintSurface.Cursor := crCross;
      end;
  end;
  PaintSurface.Invalidate;
end;

{作用：设置画板编辑状态。使用位置：会话权限更新及处理画板操作后。
 实现方法：会话关闭或画板达到上限时禁用编辑并结束手势。写入时间：2026-12-01 14:20。}
procedure TBoardFrame.SetCanEdit(AValue: Boolean);
var
  AHasCapacity: Boolean;
begin
  FSessionCanEdit := AValue;
  AHasCapacity := FDocument.CanEdit;
  NewBoardAction.Enabled := AValue and not AHasCapacity and
    (FGeneration.Number < High(Int64));
  AValue := AValue and AHasCapacity;
  if FCanEdit = AValue then
  begin
    if not AHasCapacity then
      ModeLabel.Caption := BOARD_LIMIT_REACHED_TEXT;
    Exit;
  end;
  FCanEdit := AValue;
  PenAction.Enabled := AValue;
  SelectAction.Enabled := AValue;
  PasteAction.Enabled := AValue;
  CaptureAction.Enabled := AValue;
  OpenAction.Enabled := AValue;
  WidthCombo.Enabled := AValue;
  ColorCombo.Enabled := AValue;
  SetMode(bmPen);
end;

{作用：确认并提交新建画板命令。使用位置：画板操作菜单。
 实现方法：确认结束后检查会话权限与代次，再分配并发送下一代。写入时间：2026-12-17 22:40。}
procedure TBoardFrame.NewBoard(ASender: TObject);
var
  AOperation: TBoardOperation;
  AGeneration: TBoardGeneration;
begin
  if not NewBoardAction.Enabled or (FLocalPeerId = '') then
    Exit;
  AGeneration := FGeneration;
  if MessageDlg('新建空白画板将替换当前画板，并通知在线会话成员。继续？',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if not NewBoardAction.Enabled or (CompareBoardGenerations(AGeneration, FGeneration) <> 0) then
    Exit;
  AOperation := Default(TBoardOperation);
  AOperation.Kind := bkNewBoard;
  AOperation.Generation.Number := AGeneration.Number + 1;
  AOperation.Generation.Creator := StringToGUID(FLocalPeerId);
  Commit([AOperation]);
end;

{作用：把控件位置换算为统一画布坐标。使用位置：VCL 主线程的画板界面。
 实现方法：按缩放比例换算并将坐标限制到画布。写入时间：2026-12-01 14:05。}
function TBoardFrame.CanvasPoint(AX, AY: Integer): TPoint;
begin
  Result := Point(EnsureRange(MulDiv(AX, BOARD_WIDTH, PaintSurface.Width), 0, BOARD_WIDTH - 1),
    EnsureRange(MulDiv(AY, BOARD_HEIGHT, PaintSurface.Height), 0, BOARD_HEIGHT - 1));
end;

{作用：按画布坐标采样并限制点数。使用位置：VCL 主线程的画板界面。
 实现方法：只保留变化点，以笔画起点为偏移原点。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.AddPoint(const APoint: TPoint; ALast: Boolean);
var
  AOffset: TPoint;
begin
  AOffset := APoint - FInProgress.Origin;
  if (FPoints.Count > 0) and (FPoints.Last = AOffset) then
    Exit;
  if FPoints.Count < BOARD_MAX_POINTS then
    FPoints.Add(AOffset)
  else if ALast then
    FPoints[FPoints.Count - 1] := AOffset;
end;

{作用：启动曲线、选中图元或放置图片。使用位置：VCL 主线程的画板界面。
 实现方法：按当前模式保存笔画属性、选中锚点或提交图片。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.PaintSurfaceMouseDown(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
var
  APoint: TPoint;
  AItem, AOperation: TBoardOperation;
begin
  if (AButton <> mbLeft) or not FCanEdit then
    Exit;
  CancelGesture;
  APoint := CanvasPoint(AX, AY);
  case FMode of
    bmPen:
      begin
        FInProgress.Kind := bkStroke;
        FInProgress.Origin := APoint;
        FInProgress.Width := BOARD_WIDTH_VALUES[WidthCombo.ItemIndex];
        FInProgress.Color := Cardinal(BOARD_COLORS[ColorCombo.ItemIndex]);
        AddPoint(APoint, False);
        FDrawing := True;
      end;
    bmSelect:
      begin
        FSelected := HitTest(APoint);
        FBaseDirty := True;
        FDragging := FindSelected(AItem);
        DeleteAction.Enabled := FDragging;
        if FDragging then
        begin
          FPressPoint := APoint;
          FAnchor := APoint - AItem.Origin;
          FDragPosition := AItem.Origin;
        end;
      end;
    bmPaste:
      begin
        AOperation := FDocument.NewOperation(bkImage, TGUID.Empty);
        AOperation.Origin := APoint;
        AOperation.Image := FPendingImage;
        SetMode(bmSelect);
        Commit([AOperation]);
      end;
  end;
  if FDrawing or FDragging then
    TPaintBoxAccess(PaintSurface).MouseCapture := True;
  PaintSurface.Invalidate;
end;

{作用：更新本地手势预览。使用位置：VCL 主线程的画板界面。
 实现方法：更新笔画点或拖动位置并请求重绘。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.PaintSurfaceMouseMove(ASender: TObject; AShift: TShiftState; AX, AY: Integer);
var
  APoint: TPoint;
begin
  if not (FDrawing or FDragging) then
    Exit;
  if not (ssLeft in AShift) then
  begin
    CancelGesture;
    Exit;
  end;
  APoint := CanvasPoint(AX, AY);
  if FDrawing then
    AddPoint(APoint, False)
  else
    FDragPosition := APoint - FAnchor;
  PaintSurface.Invalidate;
end;

{作用：结束捕获并提交曲线或位置。使用位置：VCL 主线程的画板界面。
 实现方法：将完整笔画或最终坐标作为单次操作发布。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.PaintSurfaceMouseUp(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
var
  APoint: TPoint;
  AOperation, AItem: TBoardOperation;
begin
  if (AButton <> mbLeft) or not (FDrawing or FDragging) then
    Exit;
  APoint := CanvasPoint(AX, AY);
  if FDrawing then
  begin
    AddPoint(APoint, True);
    AOperation := FDocument.NewOperation(bkStroke, TGUID.Empty);
    AOperation.Origin := FInProgress.Origin;
    AOperation.Width := FInProgress.Width;
    AOperation.Color := FInProgress.Color;
    AOperation.Points := FPoints.ToArray;
  end
  else if FindSelected(AItem) then
  begin
    FDragPosition := APoint - FAnchor;
    if (APoint <> FPressPoint) and (FDragPosition <> AItem.Origin) then
    begin
      AOperation := FDocument.NewOperation(bkMove, FSelected);
      AOperation.Origin := Point(EnsureRange(FDragPosition.X, -BOARD_WIDTH, BOARD_WIDTH),
        EnsureRange(FDragPosition.Y, -BOARD_HEIGHT, BOARD_HEIGHT));
    end;
  end;
  CancelGesture;
  if AOperation.Clock <> 0 then
    Commit([AOperation]);
end;

{作用：在操作按钮下打开菜单。使用位置：VCL 主线程的画板界面。
 实现方法：把按钮左下角转换成屏幕坐标。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.ShowMenu(ASender: TObject);
var
  APosition: TPoint;
begin
  APosition := ToolsPanel.ClientToScreen(Point(OperationsButton.Left,
    OperationsButton.Top + OperationsButton.Height));
  OperationsMenu.Popup(APosition.X, APosition.Y);
end;

{作用：切换到画笔模式。使用位置：VCL 主线程的画板界面。
 实现方法：复用工具模式入口并清除选择。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.UsePen(ASender: TObject);
begin
  SetMode(bmPen);
end;

{作用：切换到选择与移动模式。使用位置：VCL 主线程的画板界面。
 实现方法：复用工具模式入口以启用图元命中测试。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.UseSelection(ASender: TObject);
begin
  SetMode(bmSelect);
end;

{作用：读取支持的图片并等待点击放置。使用位置：VCL 主线程的画板界面。
 实现方法：转换为受限 JPEG，暂存至用户选择放置坐标。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.PasteImage(ASender: TObject);
begin
  if FCanEdit and PictureDialog.Execute and FCanEdit then
    PrepareImage(ReadChatImageFile(PictureDialog.FileName, True));
end;

{作用：取得当前画板的截图。使用位置：画板截图按钮。
 实现方法：使用共享截图窗体，恢复画板后准备放置图片。写入时间：2026-12-04 04:04。}
procedure TBoardFrame.CaptureImage(ASender: TObject);
var
  AImage: TBytes;
begin
  try
    if FCanEdit and TScreenCaptureForm.TryCapture(AImage) then
      PrepareImage(AImage);
  except
    on AError: Exception do
      MessageDlg(AError.Message, mtError, [mbOK], 0);
  end;
end;

{作用：暂存即将放置的图片。使用位置：画板文件、截图和剪贴板入口。
 实现方法：统一进入现有待放置模式，点击画布时才提交。写入时间：2026-12-04 04:04。}
procedure TBoardFrame.PrepareImage(const AImage: TBytes);
begin
  if not FCanEdit then
    Exit;
  FPendingImage := AImage;
  SetMode(bmPaste);
end;

{作用：处理画板图片快捷键。使用位置：画板窗体的键盘预览。
 实现方法：读取剪贴板图片或用 Esc 取消待放置状态。写入时间：2026-12-04 04:04。}
procedure TBoardFrame.HandleBoardKey(var AKey: Word; AShift: TShiftState);
var
  AImage: TBytes;
begin
  if not FCanEdit then
    Exit;
  if (AKey = VK_ESCAPE) and (FMode = bmPaste) then
  begin
    AKey := 0;
    SetMode(bmSelect);
  end
  else if (AKey = Ord('V')) and (AShift = [ssCtrl]) then
  begin
    AKey := 0;
    try
      if TryReadClipboardChatImage(AImage) then
        PrepareImage(AImage);
    except
      on AError: Exception do
        MessageDlg(AError.Message, mtError, [mbOK], 0);
    end;
  end;
end;

{作用：提交选中图元的删除操作。使用位置：VCL 主线程的画板界面。
 实现方法：以选中的 GUID 生成删除操作。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.DeleteSelected(ASender: TObject);
var
  AItem: TBoardOperation;
begin
  if FCanEdit and FindSelected(AItem) then
    Commit([FDocument.NewOperation(bkDelete, AItem.ObjectId)]);
end;

{作用：以临时文件保存当前可见图元。使用位置：VCL 主线程的画板界面。
 实现方法：完整写出后，用同目录临时文件替换目标。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.SaveBoard(ASender: TObject);
var
  AStream: TFileStream;
  AFileName, ATemp: string;
begin
  if not BoardSaveDialog.Execute then
    Exit;
  AFileName := BoardSaveDialog.FileName;
  ATemp := AFileName + '.' + GUIDToString(TGUID.NewGuid) + '.tmp';
  try
    AStream := TFileStream.Create(ATemp, fmCreate or fmShareExclusive);
    try
      WriteBoardFile(AStream, FItems);
    finally
      AStream.Free;
    end;
    if not MoveFileEx(PChar(ATemp), PChar(AFileName), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
  finally
    if FileExists(ATemp) then
      System.SysUtils.DeleteFile(ATemp);
  end;
end;

{作用：先验证文件，再提交删除及新增操作。使用位置：VCL 主线程的画板界面。
 实现方法：替换前校验图片，使用新 GUID 重新发布图元。写入时间：2026-12-01 14:05。}
procedure TBoardFrame.OpenBoard(ASender: TObject);
var
  AStream: TFileStream;
  ALoaded, AOperations: TArray<TBoardOperation>;
  AItem, AOperation, ANew: TBoardOperation;
  AIndex: Integer;
  ABitmap: TBitmap;
  AGeneration: TBoardGeneration;
begin
  AGeneration := FGeneration;
  if not FCanEdit or not BoardOpenDialog.Execute or not FCanEdit or
    (CompareBoardGenerations(AGeneration, FGeneration) <> 0) then
    Exit;
  AStream := TFileStream.Create(BoardOpenDialog.FileName, fmOpenRead or fmShareDenyWrite);
  try
    ALoaded := ReadBoardFile(AStream);
  finally
    AStream.Free;
  end;
  for AItem in ALoaded do
    if AItem.Kind = bkImage then
    begin
      ABitmap := LoadBoardBitmap(AItem.Image);
      ABitmap.Free;
    end;
  if (Length(FItems) > 0) and
    (MessageDlg('打开文件将替换当前可见的图元，并同步给在线成员。继续打开？',
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  if not FCanEdit or (CompareBoardGenerations(AGeneration, FGeneration) <> 0) then
    Exit;
  if not FDocument.CanCreateOperations(Int64(Length(FItems)) + Length(ALoaded)) then
  begin
    MessageDlg('画板剩余操作版本不足，无法打开此文件。', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not FDocument.CanReplaceItems(ALoaded) then
  begin
    MessageDlg('画板剩余内容容量不足，无法打开此文件。', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetMode(bmPen);
  SetLength(AOperations, Length(FItems) + Length(ALoaded));
  AIndex := 0;
  for AItem in FItems do
  begin
    AOperations[AIndex] := FDocument.NewOperation(bkDelete, AItem.ObjectId);
    Inc(AIndex);
  end;
  for AItem in ALoaded do
  begin
    AOperation := AItem;
    ANew := FDocument.NewOperation(AOperation.Kind, TGUID.Empty);
    AOperation.ObjectId := ANew.ObjectId;
    AOperation.OperationId := ANew.OperationId;
    AOperation.Clock := ANew.Clock;
    AOperations[AIndex] := AOperation;
    Inc(AIndex);
  end;
  Commit(AOperations);
end;

end.

