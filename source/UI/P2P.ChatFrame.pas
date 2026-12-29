unit P2P.ChatFrame;

interface

uses
  System.Classes, Vcl.ActnList, System.SysUtils, System.Types, System.Generics.Collections,
  Winapi.Messages, Winapi.Windows, Vcl.Controls, Vcl.AppEvnts,
  Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics, Vcl.Dialogs,
  P2P.Comm.Intf, P2P.CommData, P2P.Protocol, Daisy.VCL.Button,
  P2P.GroupSecurity, Daisy.VCL.Toast, Daisy.VCL.TextArea,
  Daisy.Tables, Daisy.VCL.Table, P2P.Connection.Intf,
  Daisy.VCL.TextInput, Daisy.VCL.Chat, Daisy.Theme, P2P.Settings, Netel.Voice.Intf, Netel.Voice.Message;

type
  TChatPinKind = (cpLoadOlder, cpSend, cpHistory, cpSendResult, cpRename, cpHeader,
    cpSendImage, cpThumbnail, cpPreviewImage, cpSystemNotice, cpSendVoice, cpPlayVoice);

  TChatDisplayRow = record
    Sequence: Int64;
    Text, SenderId, SenderName, Footer: string;
    Outgoing: Boolean;
    SystemNotice: Boolean;
    Kind: TChatMessageKind;
    Height: Integer;
  end;

  TGroupMemberRow = record
    Name, Guid: string;
    Online: Boolean;
  end;

  TChatPinData = class(TCommData)
  public
    Kind: TChatPinKind;
    ChatId, Text, Hint: string;
    BubbleVariants: TChatBubbleVariants;
    Rows: TArray<TChatDisplayRow>;
    GroupMembers: TArray<TGroupMemberRow>;
    GroupSecurity: TGroupSummary;
    ImageData, VoiceData: TBytes;
    Sequence: Int64;
    IsImage, IsVoice: Boolean;
    Initial, Older, HasOlder, Accepted, CanRename, HasConnectionDetails: Boolean;
    TextOnly: Boolean;
  end;

  TChatTextRow = class(TDaisyChatBubble)
  public
    Sequence: Int64;
    AvatarVersion: UInt64;
    property Style;
  end;

  TChatImageRow = class(TPanel)
  public
    Sequence: Int64;
    AvatarVersion: UInt64;
    Thumbnail, AvatarImage: TImage;
    Heading: TLabel;
  end;

  TChatVoiceMode = (vmNone, vmHolding, vmFinishing, vmPlaying, vmCanceling);

  TChatVoiceRow = class(TPanel)
  public
    Sequence: Int64;
    Heading: TLabel;
    PlayButton: TDaisyButton;
    PlayAction: TAction;
  end;

  TChatAvatarResolver = function(const APeerId: string; AOutgoing: Boolean): TPicture of object;
  TChatNameResolver = function(const APeerId: string): string of object;

  TChatFrame = class(TFrame, ICommReceiver)
    SecurityStrip: TPanel;
    SecurityCounts: TLabel;
    SecurityButton: TDaisyButton;
    SecurityAction: TAction;
    SecurityDetails: TDaisyTextArea;
    SecurityToast: TDaisyToast;
    SecurityEvents: TApplicationEvents;
    ButtonActions: TActionList;
    RenameAction, SendAction, SendImageAction, CaptureAction, RemoveImageAction: TAction;
    FTitle, ConnectionDetails: TLabel;
    HeaderPanel, ChatPanel, ComposerPanel, PendingImagePanel: TPanel;
    FSendButton, ImageButton, CaptureButton, RemoveImageButton: TDaisyButton;
    PendingThumbnail: TImage;
    FInput: TDaisyTextInput;
    HistoryPanel: TPanel;
    HistoryScroll: TScrollBar;
    GroupMembersTable: TDaisyTable;
    ImageDialog: TOpenDialog;
    RenameButton, VoiceButton, GroupVoiceButton, GroupMembersButton: TDaisyButton;
    VoiceAction: TAction;
    VoiceTimer: TTimer;
    procedure ToggleSecurity(ASender: TObject);
    procedure VoiceMouseDown(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure VoiceMouseUp(ASender: TObject; AButton: TMouseButton;
      AShift: TShiftState; AX, AY: Integer);
    procedure ReleaseVoiceAction(ASender: TObject);
    procedure VoicePoll(ASender: TObject);
    procedure ToggleConnection(ASender: TObject);
    procedure ToggleGroupMembers(ASender: TObject);
    procedure Rename(ASender: TObject);
    procedure Send(ASender: TObject);
    procedure InputKey(ASender: TObject; var AKey: Char);
    procedure SendImage(ASender: TObject);
    procedure CaptureImage(ASender: TObject);
    procedure RemovePendingImage(ASender: TObject);
    procedure InputKeyDown(ASender: TObject; var AKey: Word; AShift: TShiftState);
    procedure ResizeHistory(ASender: TObject);
    procedure ScrollHistory(ASender: TObject);
  private
    FLastSecurity: TDaisyVariant;
    FRows: TArray<TChatDisplayRow>;
    FOffsets: TArray<Integer>;
    FMeasure: TChatTextRow;
    FIncomingVariant, FOutgoingVariant: TDaisyVariant;
    FTextPool: TArray<TChatTextRow>;
    FImagePool: TArray<TChatImageRow>;
    FVoicePool: TArray<TChatVoiceRow>;
    FCaptureFactory, FPlaybackFactory: IVoicePlatformFactory;
    FVoiceTask: TVoiceMessageTask;
    FVoiceMode: TChatVoiceMode;
    FVoiceReadSequence: Int64;
    FAvatarVersion: UInt64;
    FThumbnailCache: TObjectDictionary<Int64, TBitmap>;
    FThumbnailOrder: TQueue<Int64>;
    FThumbnailRequest, FPreviewRequest, FNoticeSequence: Int64;
    FLayoutWidth, FLayoutPpi: Integer;
    FHasOlder, FUpdatingScroll: Boolean;
    FPendingImage: TBytes;
    FImageRequest: Int64;
    FImageSending: Boolean;
    procedure RefreshSecurity(const AUpdate: TChatPinData);
    procedure CloseSecurity;
    procedure SecurityMessage(var AMessage: TMsg; var AHandled: Boolean);
    procedure PositionSecurity;
    procedure FinishVoiceHold(ASubmit: Boolean);
    procedure CancelVoiceActivity;
    procedure PlayVoiceRow(ASender: TObject);
    procedure PlayVoiceData(AUpdate: TChatPinData);
    procedure RenderVoice(AIndex, ATop: Integer; const ARow: TChatDisplayRow);
    procedure SetPendingImage(const AImage: TBytes);
    procedure SubmitImage(const AImage: TBytes; ASequence: Int64 = 0);
    function RowAt(AOffset: Integer): Integer;
    function ChatPixels(AValue: Integer): Integer;
    function SenderTitle(const ARow: TChatDisplayRow): string;
    procedure BindText(ABubble: TChatTextRow; const ARow: TChatDisplayRow);
    procedure MeasureRows(var ARows: TArray<TChatDisplayRow>);
    procedure RebuildOffsets(ATop: Integer; AFollow: Boolean);
    procedure ApplyBubbleVariants(const AVariants: TChatBubbleVariants);
    procedure RenderHistory;
    procedure RenderImage(AIndex, ATop: Integer; const ARow: TChatDisplayRow;
      var ARequest: Int64);
    procedure ImageClick(ASender: TObject);
    procedure CacheThumbnail(ASequence: Int64; const AData: TBytes);
    procedure ApplyHistory(AUpdate: TChatPinData);
    procedure RefreshGroupMembers(const ARows: TArray<TGroupMemberRow>);
    procedure AppendSystemNotice(const AText: string);
    procedure CMShowingChanged(var AMessage: TMessage); message CM_SHOWINGCHANGED;
    procedure CMVisibleChanged(var AMessage: TMessage); message CM_VISIBLECHANGED;
    procedure Publish(AKind: TChatPinKind; const AText: string;
      const AImage: TBytes = nil; ASequence: Int64 = 0);
    procedure Receive(const AData: ICommData);
  protected
    function DoMouseWheel(AShift: TShiftState; AWheelDelta: Integer;
      AMousePos: TPoint): Boolean; override;
  public
    ChatId, DraftPeer: string;
    OutputPin: ICommReceiver;
    OnResolveAvatar: TChatAvatarResolver;
    OnResolveSenderName: TChatNameResolver;
    Oldest, Newest: Int64;
    Pending: Boolean;
    procedure ConfigureVoice(const ACapture, APlayback: IVoicePlatformFactory);
    procedure RefreshAvatars;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

function GroupMemberRows(const AMembers: TArray<string>; const AContacts: TArray<TContact>;
  const ALocalId, ALocalName: string; AResolveName: TChatNameResolver): TArray<TGroupMemberRow>;

implementation

uses
  System.Actions, System.Math, System.TypInfo, Winapi.Imm, System.UITypes,
  Vcl.Imaging.Jpeg, Daisy.Widgets, P2P.ChatImageForm, P2P.ScreenCaptureForm;

{$R *.dfm}

const
  CHAT_IMAGE_ROW_HEIGHT = 150;
  CHAT_VOICE_ROW_HEIGHT = 60;
  CHAT_VOICE_BUTTON_WIDTH = 176;
  CHAT_THUMBNAIL_WIDTH = 256;
  CHAT_THUMBNAIL_HEIGHT = 112;
  CHAT_ROW_MARGIN = 8;
  CHAT_RENDER_BUFFER = 100;
  CHAT_THUMBNAIL_CACHE_LIMIT = 48;

{作用：生成群成员列表。使用位置：两个主窗体发布聊天标题快照。
 实现方法：按成员顺序匹配本机和当前联系人，生成列表行。写入时间：2026-12-12 01:07。}
function GroupMemberRows(const AMembers: TArray<string>; const AContacts: TArray<TContact>;
  const ALocalId, ALocalName: string; AResolveName: TChatNameResolver): TArray<TGroupMemberRow>;
var
  AIndex: Integer;
  AContact: TContact;
begin
  SetLength(Result, Length(AMembers));
  for AIndex := 0 to High(AMembers) do
  begin
    Result[AIndex].Guid := AMembers[AIndex];
    if SameText(AMembers[AIndex], ALocalId) then
    begin
      Result[AIndex].Name := ALocalName;
      Result[AIndex].Online := True;
    end
    else
    begin
      Result[AIndex].Name := AResolveName(AMembers[AIndex]);
      for AContact in AContacts do
        if SameText(AContact.Id, AMembers[AIndex]) then
        begin
          Result[AIndex].Online := AContact.Online;
          Break;
        end;
    end;
    if (Result[AIndex].Name = '') or SameText(Result[AIndex].Name, AMembers[AIndex]) then
      Result[AIndex].Name := '未知';
  end;
end;

{作用：在聊天和群成员名单之间切换。使用位置：群聊抬头按钮。
 实现方法：切换两个客户区控件的可见性，保留聊天控件实例。写入时间：2026-12-12 18:16。}
procedure TChatFrame.ToggleGroupMembers(ASender: TObject);
begin
  if GroupMembersTable.Visible then
  begin
    GroupMembersTable.Hide;
    ChatPanel.Show;
    GroupMembersButton.Caption := '成员';
  end
  else
  begin
    ChatPanel.Hide;
    GroupMembersTable.Show;
    GroupMembersButton.Caption := '返回聊天';
  end;
end;

{作用：刷新群成员名单。使用位置：聊天标题 PIN。
 实现方法：按行更新 Daisy 表格中的姓名、GUID 和在线状态。写入时间：2026-12-12 01:07。}
procedure TChatFrame.RefreshGroupMembers(const ARows: TArray<TGroupMemberRow>);
var
  AIndex: Integer;
  ARow: TDaisyTableRow;
  AStatus: string;
begin
  if (Length(ARows) = 0) and GroupMembersTable.Visible then
    ToggleGroupMembers(GroupMembersButton);
  GroupMembersButton.Visible := Length(ARows) > 0;
  GroupMembersTable.Rows.BeginUpdate;
  try
    while GroupMembersTable.Rows.Count > Length(ARows) do
      GroupMembersTable.Rows.Delete(GroupMembersTable.Rows.Count - 1);
    for AIndex := 0 to High(ARows) do
    begin
      if AIndex = GroupMembersTable.Rows.Count then
      begin
        ARow := GroupMembersTable.Rows.Add;
        ARow.Cells.Add('');
        ARow.Cells.Add('');
        ARow.Cells.Add('');
      end
      else
        ARow := GroupMembersTable.Rows[AIndex];
      if ARows[AIndex].Online then
        AStatus := '在线'
      else
        AStatus := '离线';
      ARow.Cells[0] := ARows[AIndex].Name;
      ARow.Cells[1] := ARows[AIndex].Guid;
      ARow.Cells[2] := AStatus;
    end;
  finally
    GroupMembersTable.Rows.EndUpdate;
  end;
end;

{作用：初始化虚拟历史视图。使用位置：会话实例创建。
 实现方法：初始化气泡配色并创建测量气泡及有界缩略图缓存。写入时间：2026-11-29 12:00。}
constructor TChatFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FThumbnailCache := TObjectDictionary<Int64, Vcl.Graphics.TBitmap>.Create([doOwnsValues]);
  FThumbnailOrder := TQueue<Int64>.Create;
  FIncomingVariant := dvPrimary;
  FOutgoingVariant := dvSecondary;
  FMeasure := TChatTextRow.Create(Self);
  FMeasure.ThemeKind := dtCorporate;
  FMeasure.AutoHeight := False;
  FMeasure.Visible := False;
end;

{作用：解除会话接线。使用位置：实例销毁。
 实现方法：禁用视口事件并释放缩略图缓存。写入时间：2026-11-29 12:00。}
destructor TChatFrame.Destroy;
begin
  OutputPin := nil;
  if Assigned(VoiceTimer) then
    VoiceTimer.Enabled := False;
  CancelVoiceActivity;
  FreeAndNil(FVoiceTask);
  if Assigned(HistoryPanel) then
    HistoryPanel.OnResize := nil;
  if Assigned(HistoryScroll) then
    HistoryScroll.OnChange := nil;
  FThumbnailOrder.Free;
  FThumbnailCache.Free;
  inherited Destroy;
end;

{作用：发布会话操作。使用位置：发送和滚动处理。
 实现方法：携带会话 ID 将请求同步交给宿主。写入时间：2026-11-29 12:00。}
procedure TChatFrame.Publish(AKind: TChatPinKind; const AText: string;
  const AImage: TBytes; ASequence: Int64);
var
  ARequest: TChatPinData;
  AData: ICommData;
begin
  if not Assigned(OutputPin) then
    Exit;
  ARequest := TChatPinData.Create;
  AData := ARequest;
  ARequest.Kind := AKind;
  ARequest.ChatId := ChatId;
  ARequest.Text := AText;
  if AKind = cpSendVoice then
    ARequest.VoiceData := AImage
  else
    ARequest.ImageData := AImage;
  ARequest.Sequence := ASequence;
  OutputPin.Receive(AData);
end;

{作用：以像素滚动消息历史。使用位置：聊天 Frame 收到滚轮输入。
 实现方法：调整滚动条，到顶部后按需请求旧页。写入时间：2026-12-01 02:42。}
function TChatFrame.DoMouseWheel(AShift: TShiftState; AWheelDelta: Integer;
  AMousePos: TPoint): Boolean;
var
  APrevious: Integer;
begin
  if GroupMembersTable.Visible or
    not PtInRect(HistoryPanel.ClientRect, HistoryPanel.ScreenToClient(AMousePos)) then
    Exit(inherited DoMouseWheel(AShift, AWheelDelta, AMousePos));
  APrevious := HistoryScroll.Position;
  HistoryScroll.Position := EnsureRange(APrevious -
    MulDiv(AWheelDelta, ChatPixels(48), WHEEL_DELTA), 0, HistoryScroll.Max);
  if (AWheelDelta > 0) and (APrevious = 0) and FHasOlder then
    Publish(cpLoadOlder, '');
  Result := True;
end;

{作用：缩放历史区尺寸。使用位置：气泡、缩略图和滚动步长。
 实现方法：把设计像素转换为当前 DPI 的设备像素。写入时间：2026-12-01 02:42。}
function TChatFrame.ChatPixels(AValue: Integer): Integer;
begin
  Result := MulDiv(AValue, CurrentPPI, 96);
end;

{作用：定位某个历史像素所在的行。使用位置：可见范围和翻页定位。
 实现方法：二分查找累计行高。写入时间：2026-12-01 02:42。}
function TChatFrame.RowAt(AOffset: Integer): Integer;
var
  ALast, AMiddle: Integer;
begin
  Result := 0;
  ALast := High(FRows);
  while Result < ALast do
  begin
    AMiddle := Result + (ALast - Result + 1) div 2;
    if FOffsets[AMiddle] <= AOffset then
      Result := AMiddle
    else
      ALast := AMiddle - 1;
  end;
end;

{作用：把文字记录绑定到气泡。使用位置：行高测量和气泡复用。
 实现方法：设置方向、发送者、默认头像和正文。写入时间：2026-12-01 02:42。}
function TChatFrame.SenderTitle(const ARow: TChatDisplayRow): string;
begin
  if Assigned(OnResolveSenderName) and (ARow.SenderId <> '') then
    Result := OnResolveSenderName(ARow.SenderId)
  else
    Result := ARow.SenderName;
end;

{作用：绑定文字气泡。使用位置：测量和可见行重绑。
 实现方法：显示当前资料对应的名称和现有消息内容。写入时间：2026-12-04 22:15。}
procedure TChatFrame.BindText(ABubble: TChatTextRow; const ARow: TChatDisplayRow);
begin
  if ARow.Outgoing then
    ABubble.Placement := cpEnd
  else
    ABubble.Placement := cpStart;
  ABubble.ShowAvatar := not ARow.SystemNotice;
  if ARow.SystemNotice then
  begin
    ABubble.Style := dsSoft;
    ABubble.Header := '';
  end
  else
  begin
    ABubble.Style := dsSolid;
    ABubble.Header := SenderTitle(ARow);
    if not Assigned(OnResolveAvatar) then
      ABubble.AvatarText := Copy(ARow.SenderName, 1, 2);
  end;
  ABubble.Caption := ARow.Text;
  ABubble.Footer := ARow.Footer;
end;

{作用：刷新已加载消息的头像。使用位置：头像快照改变。
 实现方法：使复用行下次重绑头像，仅刷新当前可见视口。写入时间：2026-12-04 22:00。}
procedure TChatFrame.RefreshAvatars;
begin
  Inc(FAvatarVersion);
  RenderHistory;
end;

{作用：测量历史记录高度。使用位置：新页和视口宽度变化。
 实现方法：图片直接使用固定高度，文字复用隐藏气泡。写入时间：2026-12-01 02:42。}
procedure TChatFrame.MeasureRows(var ARows: TArray<TChatDisplayRow>);
var
  AIndex: Integer;
begin
  if not Assigned(FMeasure.Parent) then
  begin
    FMeasure.Parent := HistoryPanel;
    FMeasure.Font.Assign(Font);
  end;
  FMeasure.Width := Max(1, HistoryPanel.ClientWidth - ChatPixels(2 * CHAT_ROW_MARGIN));
  for AIndex := 0 to High(ARows) do
    if ARows[AIndex].Kind = cmImage then
      ARows[AIndex].Height := ChatPixels(CHAT_IMAGE_ROW_HEIGHT)
    else if ARows[AIndex].Kind = cmVoice then
      ARows[AIndex].Height := ChatPixels(CHAT_VOICE_ROW_HEIGHT)
    else
    begin
      FMeasure.AutoHeight := False;
      BindText(FMeasure, ARows[AIndex]);
      FMeasure.AutoHeight := True;
      ARows[AIndex].Height := FMeasure.Height;
    end;
end;

{作用：更新滚动范围。使用位置：消息加载和视口缩放。
 实现方法：计算各行起点，保持原视口或跟随末尾。写入时间：2026-12-01 02:42。}
procedure TChatFrame.RebuildOffsets(ATop: Integer; AFollow: Boolean);
var
  AIndex, AMaximum: Integer;
begin
  SetLength(FOffsets, Length(FRows) + 1);
  FOffsets[0] := 0;
  for AIndex := 0 to High(FRows) do
    FOffsets[AIndex + 1] := FOffsets[AIndex] + FRows[AIndex].Height + ChatPixels(CHAT_ROW_MARGIN);
  AMaximum := Max(0, FOffsets[Length(FRows)] - HistoryPanel.ClientHeight);
  if AFollow then
    ATop := AMaximum;
  FUpdatingScroll := True;
  try
    HistoryScroll.LargeChange := Max(1, HistoryPanel.ClientHeight);
    HistoryScroll.SmallChange := ChatPixels(48);
    HistoryScroll.SetParams(EnsureRange(ATop, 0, AMaximum), 0, AMaximum);
  finally
    FUpdatingScroll := False;
  end;
  RenderHistory;
end;

{作用：处理历史视口大小变化。使用位置：聊天 Frame 布局。
 实现方法：宽度或 DPI 变化时重新测量，按原可见行恢复视口。
 写入时间：2026-12-01 02:42。}
procedure TChatFrame.ResizeHistory(ASender: TObject);
var
  AAnchor, AOffset, AIndex, ATop: Integer;
  AFollow: Boolean;
begin
  if not Assigned(FMeasure) or not Assigned(Parent) then
    Exit;
  if SecurityDetails.Visible then
    PositionSecurity;
  ATop := HistoryScroll.Position;
  AFollow := (Length(FRows) = 0) or (ATop >= HistoryScroll.Max);
  if (HistoryPanel.ClientWidth <> FLayoutWidth) or (CurrentPPI <> FLayoutPpi) then
  begin
    FLayoutWidth := HistoryPanel.ClientWidth;
    FLayoutPpi := CurrentPPI;
    AAnchor := RowAt(ATop);
    AOffset := 0;
    if Length(FRows) > 0 then
      AOffset := ATop - FOffsets[AAnchor];
    if Length(FRows) > 0 then
    begin
      MeasureRows(FRows);
      AOffset := Min(AOffset, FRows[AAnchor].Height + ChatPixels(CHAT_ROW_MARGIN) - 1);
    end;
    ATop := AOffset;
    for AIndex := 0 to AAnchor - 1 do
      Inc(ATop, FRows[AIndex].Height + ChatPixels(CHAT_ROW_MARGIN));
  end;
  RebuildOffsets(ATop, AFollow);
end;

{作用：响应滚动条。使用位置：拖动、翻页或键盘操作。
 实现方法：重绑可见行，并在顶部请求较早消息。写入时间：2026-12-01 02:42。}
procedure TChatFrame.ScrollHistory(ASender: TObject);
begin
  if FUpdatingScroll then
    Exit;
  RenderHistory;
  if (HistoryScroll.Position = 0) and FHasOlder then
    Publish(cpLoadOlder, '');
end;

{作用：恢复所选会话的行显示。使用位置：主窗体切换会话。
 实现方法：重新显示后按保留的滚动位置刷新。写入时间：2026-12-01 02:53。}
procedure TChatFrame.CMVisibleChanged(var AMessage: TMessage);
begin
  inherited;
  if Visible then
    RenderHistory
  else
    CancelVoiceActivity;
end;

{作用：解析会话头传来的气泡配色。使用位置：主窗体发送 cpHeader 后。
 实现方法：将配色名映射为 DaisyUI Variant，无效值按方向回退。
 写入时间：2026-12-01 10:53。}
procedure TChatFrame.ApplyBubbleVariants(const AVariants: TChatBubbleVariants);
var
  AIncoming, AOutgoing: Integer;
begin
  AIncoming := GetEnumValue(TypeInfo(TDaisyVariant), 'dv' + Trim(AVariants.Incoming));
  if AIncoming < 0 then
    AIncoming := Ord(dvPrimary);
  AOutgoing := GetEnumValue(TypeInfo(TDaisyVariant), 'dv' + Trim(AVariants.Outgoing));
  if AOutgoing < 0 then
    AOutgoing := Ord(dvSecondary);
  if (Ord(FIncomingVariant) = AIncoming) and (Ord(FOutgoingVariant) = AOutgoing) then
    Exit;
  FIncomingVariant := TDaisyVariant(AIncoming);
  FOutgoingVariant := TDaisyVariant(AOutgoing);
  RenderHistory;
end;

{作用：绘制可见历史。使用位置：滚动和数据刷新。
 实现方法：定位视口上下少量缓冲范围，复用气泡和缩略图行。
 写入时间：2026-12-01 02:42。}
procedure TChatFrame.RenderHistory;
var
  AIndex, ATop, APosition, ABottom, ATextCount, AImageCount, AVoiceCount, AWidth: Integer;
  ARequest: Int64;
  ABubble: TChatTextRow;
begin
  if not Assigned(FMeasure) or not Visible or (HistoryPanel.ClientWidth <= 0) then
    Exit;
  APosition := HistoryScroll.Position;
  AIndex := RowAt(Max(0, APosition - ChatPixels(CHAT_RENDER_BUFFER)));
  ABottom := APosition + HistoryPanel.ClientHeight + ChatPixels(CHAT_RENDER_BUFFER);
  AWidth := Max(1, HistoryPanel.ClientWidth - ChatPixels(2 * CHAT_ROW_MARGIN));
  ATextCount := 0;
  AImageCount := 0;
  AVoiceCount := 0;
  ARequest := 0;
  while (AIndex < Length(FRows)) and (FOffsets[AIndex] < ABottom) do
  begin
    ATop := FOffsets[AIndex] - APosition;
    if FRows[AIndex].Kind = cmImage then
    begin
      RenderImage(AImageCount, ATop, FRows[AIndex], ARequest);
      Inc(AImageCount);
    end
    else if FRows[AIndex].Kind = cmVoice then
    begin
      RenderVoice(AVoiceCount, ATop, FRows[AIndex]);
      Inc(AVoiceCount);
    end
    else
    begin
      if ATextCount = Length(FTextPool) then
      begin
        SetLength(FTextPool, ATextCount + 1);
        ABubble := TChatTextRow.Create(Self);
        ABubble.ThemeKind := dtCorporate;
        ABubble.Parent := HistoryPanel;
        ABubble.Font.Assign(Font);
        ABubble.AutoHeight := False;
        FTextPool[ATextCount] := ABubble;
      end;
      ABubble := FTextPool[ATextCount];
      if FRows[AIndex].SystemNotice then
        ABubble.Variant := dvNeutral
      else if FRows[AIndex].Outgoing then
        ABubble.Variant := FOutgoingVariant
      else
        ABubble.Variant := FIncomingVariant;
      if ABubble.Sequence <> FRows[AIndex].Sequence then
      begin
        BindText(ABubble, FRows[AIndex]);
        if not FRows[AIndex].SystemNotice and Assigned(OnResolveAvatar) then
          ABubble.Avatar := OnResolveAvatar(FRows[AIndex].SenderId, FRows[AIndex].Outgoing);
        ABubble.Sequence := FRows[AIndex].Sequence;
        ABubble.AvatarVersion := FAvatarVersion;
      end
      else if not FRows[AIndex].SystemNotice and (ABubble.AvatarVersion <> FAvatarVersion) and
        Assigned(OnResolveAvatar) then
      begin
        ABubble.Header := SenderTitle(FRows[AIndex]);
        ABubble.Avatar := OnResolveAvatar(FRows[AIndex].SenderId, FRows[AIndex].Outgoing);
        ABubble.AvatarVersion := FAvatarVersion;
      end;
      ABubble.SetBounds(ChatPixels(CHAT_ROW_MARGIN), ATop, AWidth, FRows[AIndex].Height);
      ABubble.Visible := True;
      Inc(ATextCount);
    end;
    Inc(AIndex);
  end;
  for AIndex := ATextCount to High(FTextPool) do
    FTextPool[AIndex].Visible := False;
  for AIndex := AImageCount to High(FImagePool) do
    FImagePool[AIndex].Visible := False;
  for AIndex := AVoiceCount to High(FVoicePool) do
    FVoicePool[AIndex].Visible := False;
  if (ARequest > 0) and (FThumbnailRequest = 0) and Assigned(OutputPin) then
  begin
    FThumbnailRequest := ARequest;
    Publish(cpThumbnail, '', nil, ARequest);
  end;
end;

{作用：绑定一条图片消息。使用位置：可见历史行刷新。
 实现方法：按发送方向放置固定高度的无边框缩略图行，缺图时保留占位。
 写入时间：2026-12-01 02:42。}
procedure TChatFrame.RenderImage(AIndex, ATop: Integer; const ARow: TChatDisplayRow;
  var ARequest: Int64);
var
  ARowControl: TChatImageRow;
  ABitmap: Vcl.Graphics.TBitmap;
  ALeft, AWidth, AGutter, AContentLeft, AAvatarLeft, AHeadingHeight: Integer;
  ASender: string;
begin
  if AIndex = Length(FImagePool) then
  begin
    SetLength(FImagePool, AIndex + 1);
    ARowControl := TChatImageRow.Create(Self);
    ARowControl.BevelOuter := bvNone;
    ARowControl.BevelInner := bvNone;
    ARowControl.BorderStyle := bsNone;
    ARowControl.ParentBackground := False;
    ARowControl.ParentColor := True;
    ARowControl.Parent := HistoryPanel;
    ARowControl.Heading := TLabel.Create(ARowControl);
    ARowControl.Heading.Parent := ARowControl;
    ARowControl.Heading.AutoSize := False;
    ARowControl.Heading.Layout := tlCenter;
    ARowControl.AvatarImage := TImage.Create(ARowControl);
    ARowControl.AvatarImage.Parent := ARowControl;
    ARowControl.AvatarImage.Proportional := True;
    ARowControl.AvatarImage.Stretch := True;
    ARowControl.Thumbnail := TImage.Create(ARowControl);
    ARowControl.Thumbnail.Parent := ARowControl;
    ARowControl.Thumbnail.Center := True;
    ARowControl.Thumbnail.Proportional := True;
    ARowControl.Thumbnail.Stretch := True;
    ARowControl.Thumbnail.Cursor := crHandPoint;
    ARowControl.Thumbnail.OnClick := ImageClick;
    FImagePool[AIndex] := ARowControl;
  end;
  ARowControl := FImagePool[AIndex];
  if Assigned(OnResolveAvatar) and
    ((ARowControl.Sequence <> ARow.Sequence) or (ARowControl.AvatarVersion <> FAvatarVersion)) then
  begin
    ARowControl.AvatarImage.Picture.Assign(OnResolveAvatar(ARow.SenderId, ARow.Outgoing));
    ARowControl.AvatarVersion := FAvatarVersion;
  end;
  if ARowControl.Sequence <> ARow.Sequence then
  begin
    ARowControl.Sequence := ARow.Sequence;
    ARowControl.Thumbnail.Picture.Assign(nil);
  end;
  ASender := SenderTitle(ARow);
  if Assigned(ARowControl.Thumbnail.Picture.Graphic) then
    ARowControl.Heading.Caption := ASender + '  ·  图片'
  else if FThumbnailCache.TryGetValue(ARow.Sequence, ABitmap) then
  begin
    if Assigned(ABitmap) then
    begin
      ARowControl.Thumbnail.Picture.Assign(ABitmap);
      ARowControl.Heading.Caption := ASender + '  ·  图片';
    end
    else
      ARowControl.Heading.Caption := ASender + '  ·  图片不可用';
  end
  else
  begin
    ARowControl.Heading.Caption := ASender + '  ·  加载图片';
    if ARequest = 0 then
      ARequest := ARow.Sequence;
  end;
  AGutter := 0;
  ARowControl.AvatarImage.Visible := Assigned(OnResolveAvatar);
  if ARowControl.AvatarImage.Visible then
    AGutter := ChatPixels(48);
  AWidth := Min(ChatPixels(CHAT_THUMBNAIL_WIDTH),
    Max(1, HistoryPanel.ClientWidth - ChatPixels(2 * CHAT_ROW_MARGIN) - AGutter));
  ALeft := ChatPixels(CHAT_ROW_MARGIN);
  AContentLeft := AGutter;
  AAvatarLeft := 0;
  if ARow.Outgoing then
  begin
    ALeft := HistoryPanel.ClientWidth - ALeft - AWidth - AGutter;
    AContentLeft := 0;
    AAvatarLeft := AWidth + ChatPixels(8);
  end;
  AHeadingHeight := ChatPixels(22);
  ARowControl.SetBounds(ALeft, ATop, AWidth + AGutter, ARow.Height);
  ARowControl.AvatarImage.SetBounds(AAvatarLeft, 0, ChatPixels(40), ChatPixels(40));
  ARowControl.Heading.SetBounds(AContentLeft, 0, AWidth, AHeadingHeight);
  ARowControl.Thumbnail.SetBounds(AContentLeft, AHeadingHeight, AWidth, ARow.Height - AHeadingHeight);
  ARowControl.Visible := True;
end;

{作用：请求预览当前图片。使用位置：点击复用的缩略图。
 实现方法：取当前绑定的行序号，通过会话 PIN 读取发送版本。
 写入时间：2026-12-01 02:42。}
procedure TChatFrame.ImageClick(ASender: TObject);
begin
  FPreviewRequest := TChatImageRow(TImage(ASender).Parent).Sequence;
  Publish(cpPreviewImage, '', nil, FPreviewRequest);
end;

{作用：启用本聊天窗口的语音消息。使用位置：Netel 创建聊天 Frame 时。
 实现方法：注入单向采集和播放工厂，只有操作时才打开设备。写入时间：2026-12-12 00:30。}
procedure TChatFrame.ConfigureVoice(const ACapture, APlayback: IVoicePlatformFactory);
begin
  FCaptureFactory := ACapture;
  FPlaybackFactory := APlayback;
  VoiceButton.Visible := Assigned(FCaptureFactory);
end;

{作用：按住按钮开始录音。使用位置：标题区鼠标按下。
 实现方法：创建独立采集任务并捕获鼠标，等待释放或取消。写入时间：2026-12-12 00:30。}
procedure TChatFrame.VoiceMouseDown(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
begin
  if (AButton <> mbLeft) or not VoiceAction.Enabled or (FVoiceMode <> vmNone) or
    (FVoiceReadSequence <> 0) or not Assigned(FCaptureFactory) then
    Exit;
  try
    FVoiceTask := TVoiceMessageTask.Create(FCaptureFactory, False);
    FVoiceMode := vmHolding;
    VoiceAction.Caption := '松开发送';
    SetCapture(VoiceButton.Handle);
    VoiceTimer.Enabled := True;
  except
    on AError: Exception do
      AppendSystemNotice('无法录音：' + AError.Message);
  end;
end;

{作用：结束按住说话。使用位置：语音按钮收到鼠标释放。
 实现方法：在按钮内释放则封口，移出放开则丢弃。写入时间：2026-12-12 00:30。}
procedure TChatFrame.VoiceMouseUp(ASender: TObject; AButton: TMouseButton;
  AShift: TShiftState; AX, AY: Integer);
begin
  if AButton = mbLeft then
    FinishVoiceHold(PtInRect(VoiceButton.ClientRect, Point(AX, AY)));
end;

{作用：处理 Daisy 按钮的 Action。使用位置：在按钮内完成左键点击。
 实现方法：复用松开路径，未处于录音按住状态时无操作。写入时间：2026-12-12 00:30。}
procedure TChatFrame.ReleaseVoiceAction(ASender: TObject);
begin
  if (GetKeyState(VK_LBUTTON) >= 0) and
    PtInRect(VoiceButton.ClientRect, VoiceButton.ScreenToClient(Mouse.CursorPos)) then
    FinishVoiceHold(True);
end;

{作用：决定本次录音是否提交。使用位置：释放鼠标。
 实现方法：先切换状态，再释放捕获，防止同一次释放重复提交。写入时间：2026-12-12 00:30。}
procedure TChatFrame.FinishVoiceHold(ASubmit: Boolean);
begin
  if FVoiceMode <> vmHolding then
    Exit;
  if not ASubmit or not Showing or not VoiceAction.Enabled then
  begin
    CancelVoiceActivity;
    Exit;
  end;
  FVoiceMode := vmFinishing;
  VoiceAction.Caption := '正在处理';
  FVoiceTask.FinishRecording;
  if GetCapture = VoiceButton.Handle then
    ReleaseCapture;
end;

{作用：取消录制、点播或尚未返回的点播读取。使用位置：捕获丢失、会话隐藏和释放到按钮外。
 实现方法：使待返回的序号失效，通知音频线程退出。写入时间：2026-12-12 00:30。}
procedure TChatFrame.CancelVoiceActivity;
begin
  FVoiceReadSequence := 0;
  if not Assigned(FVoiceTask) then
    Exit;
  FVoiceMode := vmCanceling;
  VoiceAction.Caption := '按住说话';
  FVoiceTask.Terminate;
  if VoiceButton.HandleAllocated and (GetCapture = VoiceButton.Handle) then
    ReleaseCapture;
end;

{作用：收取音频线程结果。使用位置：录制、点播期间定时检查。
 实现方法：线程退出才取数据，且只有已释放确认的录音才发送。写入时间：2026-12-12 00:30。}
procedure TChatFrame.VoicePoll(ASender: TObject);
var
  AMode: TChatVoiceMode;
  AAudio: TBytes;
  AFailure: string;
begin
  if not Assigned(FVoiceTask) then
    Exit;
  if (FVoiceMode = vmHolding) and (GetCapture <> VoiceButton.Handle) then
    CancelVoiceActivity;
  if not FVoiceTask.Completed then
    Exit;
  AFailure := FVoiceTask.ErrorText;
  // 录满上限时设备已释放，仍要等用户松开确认发送。
  if (FVoiceMode = vmHolding) and (AFailure = '') then
    Exit;
  AMode := FVoiceMode;
  AAudio := FVoiceTask.Recording;
  FVoiceMode := vmNone;
  VoiceTimer.Enabled := False;
  FreeAndNil(FVoiceTask);
  VoiceAction.Caption := '按住说话';
  if VoiceButton.HandleAllocated and (GetCapture = VoiceButton.Handle) then
    ReleaseCapture;
  if AMode = vmCanceling then
    Exit;
  if AFailure <> '' then
  begin
    if AMode = vmPlaying then
      AppendSystemNotice('无法播放语音：' + AFailure)
    else
      AppendSystemNotice('无法录音：' + AFailure);
    Exit;
  end;
  if AMode <> vmFinishing then
    Exit;
  if Length(AAudio) = 0 then
    AppendSystemNotice('录音太短，请按住按钮说话后再松开。')
  else
    Publish(cpSendVoice, '', AAudio);
end;

{作用：按行提交语音历史回读。使用位置：回放 Action。
 实现方法：只查询所点击的语音行，同一会话一次只进行一个音频操作。
 写入时间：2026-12-12 00:30。}
procedure TChatFrame.PlayVoiceRow(ASender: TObject);
var
  ARow: TChatVoiceRow;
begin
  if (FVoiceMode <> vmNone) or (FVoiceReadSequence <> 0) or
    not Showing or not Assigned(OutputPin) then
    Exit;
  ARow := TChatVoiceRow(TAction(ASender).Owner);
  FVoiceReadSequence := ARow.Sequence;
  Publish(cpPlayVoice, '', nil, FVoiceReadSequence);
end;

{作用：播放本地历史语音。使用位置：回读 BLOB 后。
 实现方法：匹配请求和可见会话，只启动播放端点。写入时间：2026-12-12 00:30。}
procedure TChatFrame.PlayVoiceData(AUpdate: TChatPinData);
begin
  if (FVoiceReadSequence = 0) or (AUpdate.Sequence <> FVoiceReadSequence) then
    Exit;
  FVoiceReadSequence := 0;
  if not Showing or (FVoiceMode <> vmNone) or not Assigned(FPlaybackFactory) then
    Exit;
  if Length(AUpdate.VoiceData) = 0 then
  begin
    AppendSystemNotice('无法读取这条语音消息。');
    Exit;
  end;
  try
    FVoiceTask := TVoiceMessageTask.Create(FPlaybackFactory, True, AUpdate.VoiceData);
    FVoiceMode := vmPlaying;
    VoiceTimer.Enabled := True;
  except
    on AError: Exception do
      AppendSystemNotice('无法播放语音：' + AError.Message);
  end;
end;

{作用：绑定可见语音行。使用位置：虚拟历史区渲染。
 实现方法：复用控件，按消息方向排列并显示发送者和时长。
 写入时间：2026-12-12 00:30。}
procedure TChatFrame.RenderVoice(AIndex, ATop: Integer; const ARow: TChatDisplayRow);
var
  AControl: TChatVoiceRow;
  ALeft, AWidth, AColumnWidth, AMargin: Integer;
begin
  if AIndex = Length(FVoicePool) then
  begin
    AControl := TChatVoiceRow.Create(Self);
    AControl.Parent := HistoryPanel;
    AControl.Caption := '';
    AControl.BevelOuter := bvNone;
    AControl.ParentBackground := False;
    AControl.Heading := TLabel.Create(AControl);
    AControl.Heading.Parent := AControl;
    AControl.Heading.AutoSize := False;
    AControl.PlayAction := TAction.Create(AControl);
    AControl.PlayAction.ActionList := ButtonActions;
    AControl.PlayAction.Hint := '播放这条语音消息';
    AControl.PlayAction.OnExecute := PlayVoiceRow;
    AControl.PlayButton := TDaisyButton.Create(AControl);
    AControl.PlayButton.Parent := AControl;
    AControl.PlayButton.Caption := '';
    AControl.PlayButton.Action := AControl.PlayAction;
    AControl.PlayButton.ShowHint := True;
    AControl.PlayButton.ThemeKind := dtCorporate;
    AControl.PlayButton.Style := dsSoft;
    SetLength(FVoicePool, AIndex + 1);
    FVoicePool[AIndex] := AControl;
  end;
  AControl := FVoicePool[AIndex];
  AControl.Sequence := ARow.Sequence;
  AControl.Color := HistoryPanel.Color;
  AControl.Heading.Caption := SenderTitle(ARow);
  AControl.PlayAction.Caption := ARow.Text;
  AControl.PlayAction.Enabled := Assigned(FPlaybackFactory);
  AMargin := ChatPixels(CHAT_ROW_MARGIN);
  AWidth := Max(1, HistoryPanel.ClientWidth - 2 * AMargin);
  AColumnWidth := Min(AWidth, ChatPixels(CHAT_VOICE_BUTTON_WIDTH));
  ALeft := 0;
  if ARow.Outgoing then
  begin
    ALeft := AWidth - AColumnWidth;
    AControl.Heading.Alignment := taRightJustify;
    AControl.PlayButton.Variant := FOutgoingVariant;
  end
  else
  begin
    AControl.Heading.Alignment := taLeftJustify;
    AControl.PlayButton.Variant := FIncomingVariant;
  end;
  AControl.SetBounds(AMargin, ATop, AWidth, ARow.Height);
  AControl.Heading.SetBounds(ALeft, 0, AColumnWidth, ChatPixels(18));
  AControl.PlayButton.SetBounds(ALeft, ChatPixels(20), AColumnWidth, ChatPixels(32));
  AControl.Visible := True;
end;

{作用：停掉不可见会话的音频。使用位置：上级容器隐藏或窗口切页。
 实现方法：录音或点播独立于数据库请求，隐藏时同时撤销两者。写入时间：2026-12-12 00:30。}
procedure TChatFrame.CMShowingChanged(var AMessage: TMessage);
begin
  inherited;
  if not Showing then
  begin
    if Assigned(SecurityDetails) and not (csDestroying in ComponentState) then
    begin
      CloseSecurity;
      SecurityToast.Clear;
      FLastSecurity := dvDefault;
    end;
    CancelVoiceActivity;
  end;
end;

{作用：保存一个可复用的缩略图。使用位置：缩略图 PIN 回读。
 实现方法：解码后缩小位图，按队列淘汰过旧记录。写入时间：2026-12-01 02:42。}
procedure TChatFrame.CacheThumbnail(ASequence: Int64; const AData: TBytes);
var
  AJpeg: TJPEGImage;
  ABitmap: Vcl.Graphics.TBitmap;
begin
  AJpeg := TJPEGImage.Create;
  ABitmap := Vcl.Graphics.TBitmap.Create;
  try
    try
      DecodeChatJpeg(AData, AJpeg);
      ScaleChatBitmap(AJpeg, ABitmap, ChatPixels(CHAT_THUMBNAIL_WIDTH),
        ChatPixels(CHAT_THUMBNAIL_HEIGHT));
    except
      on AError: EInvalidGraphic do
        FreeAndNil(ABitmap);
    end;
    if FThumbnailOrder.Count >= CHAT_THUMBNAIL_CACHE_LIMIT then
      FThumbnailCache.Remove(FThumbnailOrder.Dequeue);
    FThumbnailCache.Add(ASequence, ABitmap);
    ABitmap := nil;
    FThumbnailOrder.Enqueue(ASequence);
  finally
    ABitmap.Free;
    AJpeg.Free;
  end;
end;

{作用：合并一个历史页。使用位置：会话输入 PIN。
 实现方法：测量新增行，前插旧页时补偿新增高度，末尾更新保留跟随规则。
 写入时间：2026-12-01 02:42。}
procedure TChatFrame.ApplyHistory(AUpdate: TChatPinData);
var
  ANewRows: TArray<TChatDisplayRow>;
  ARow, ATop: Integer;
  AFollow: Boolean;
begin
  if AUpdate.Older or AUpdate.Initial then
    FHasOlder := AUpdate.HasOlder;
  if Length(AUpdate.Rows) = 0 then
    Exit;
  ATop := HistoryScroll.Position;
  AFollow := (Length(FRows) = 0) or (ATop >= HistoryScroll.Max);
  if AUpdate.Older or AUpdate.Initial then
    ANewRows := AUpdate.Rows
  else
  begin
    SetLength(ANewRows, Length(AUpdate.Rows));
    for ARow := 0 to High(ANewRows) do
      ANewRows[ARow] := AUpdate.Rows[High(ANewRows) - ARow];
  end;
  MeasureRows(ANewRows);
  if AUpdate.Older or AUpdate.Initial then
  begin
    for ARow := 0 to High(ANewRows) do
      Inc(ATop, ANewRows[ARow].Height + ChatPixels(CHAT_ROW_MARGIN));
    FRows := ANewRows + FRows;
    Oldest := ANewRows[0].Sequence;
    if AUpdate.Initial then
      Newest := ANewRows[High(ANewRows)].Sequence;
  end
  else
  begin
    FRows := FRows + ANewRows;
    Newest := ANewRows[High(ANewRows)].Sequence;
  end;
  RebuildOffsets(ATop, AFollow and not AUpdate.Older);
end;

{作用：在当前会话追加一条本机系统提示。使用位置：宿主输入 PIN。
 实现方法：复用历史文字行和独立的本机序号，按当前滚动位置决定是否跟随末尾。
 写入时间：2026-12-10 18:16。}
procedure TChatFrame.AppendSystemNotice(const AText: string);
var
  ARows: TArray<TChatDisplayRow>;
  ATop: Integer;
  AFollow: Boolean;
begin
  ATop := HistoryScroll.Position;
  AFollow := ATop >= HistoryScroll.Max;
  SetLength(ARows, 1);
  Dec(FNoticeSequence);
  ARows[0].Sequence := FNoticeSequence;
  ARows[0].Kind := cmText;
  ARows[0].SystemNotice := True;
  ARows[0].Text := AText;
  MeasureRows(ARows);
  FRows := FRows + ARows;
  RebuildOffsets(ATop, AFollow);
end;

{作用：选择并提交聊天图片。使用位置：聊天输入区图片按钮。
 实现方法：本地转换为有界 JPEG，再通过会话输出 PIN 发送。
 写入时间：2026-12-01 02:42。}
procedure TChatFrame.SendImage(ASender: TObject);
begin
  if not ImageDialog.Execute then
    Exit;
  try
    SubmitImage(ReadChatImageFile(ImageDialog.FileName));
  except
    on AError: Exception do
      MessageDlg(AError.Message, mtError, [mbOK], 0);
  end;
end;

{作用：提交普通聊天图片。使用位置：文件选图和待发图片。
 实现方法：共用现有图片输出 PIN，待发图片携带回执序号。写入时间：2026-12-04 04:03。}
procedure TChatFrame.SubmitImage(const AImage: TBytes; ASequence: Int64);
begin
  Publish(cpSendImage, '', AImage, ASequence);
end;

{作用：更新单张待发图。使用位置：截图、粘贴、移除和发送成功。
 实现方法：显示实际发送版本的缩略图，并保留文字框内容。写入时间：2026-12-04 04:03。}
procedure TChatFrame.SetPendingImage(const AImage: TBytes);
var
  AJpeg: TJPEGImage;
begin
  if Length(AImage) > 0 then
  begin
    AJpeg := TJPEGImage.Create;
    try
      DecodeChatJpeg(AImage, AJpeg);
      PendingThumbnail.Picture.Assign(AJpeg);
    finally
      AJpeg.Free;
    end;
  end
  else
    PendingThumbnail.Picture.Assign(nil);
  FPendingImage := AImage;
  PendingImagePanel.Visible := Length(FPendingImage) > 0;
end;

{作用：取得当前会话的截图。使用位置：聊天输入区截图按钮。
 实现方法：恢复原窗口后为发起截图的 Frame 准备待发图。写入时间：2026-12-04 04:03。}
procedure TChatFrame.CaptureImage(ASender: TObject);
var
  AImage: TBytes;
begin
  if FImageSending then
    Exit;
  try
    if TScreenCaptureForm.TryCapture(AImage) and SendAction.Enabled then
    begin
      SetPendingImage(AImage);
      if FInput.CanFocus then
        FInput.SetFocus;
    end;
  except
    on AError: Exception do
      MessageDlg(AError.Message, mtError, [mbOK], 0);
  end;
end;

{作用：清除待发图。使用位置：缩略图旁的移除按钮。
 实现方法：保留已经提交并等待回执的图片，清除其余待发图片。写入时间：2026-12-04 04:03。}
procedure TChatFrame.RemovePendingImage(ASender: TObject);
begin
  if not FImageSending then
    SetPendingImage(nil);
end;

{作用：处理剪贴板图片及取消。使用位置：聊天输入框。
 实现方法：图片粘贴由 Frame 消费，纯文字继续交由 Daisy 输入控件。写入时间：2026-12-04 04:03。}
procedure TChatFrame.InputKeyDown(ASender: TObject; var AKey: Word; AShift: TShiftState);
var
  AImage: TBytes;
begin
  if (AKey = VK_ESCAPE) and (Length(FPendingImage) > 0) then
  begin
    AKey := 0;
    RemovePendingImage(ASender);
  end
  else if (AKey = Ord('V')) and (AShift = [ssCtrl]) then
  begin
    try
      if TryReadClipboardChatImage(AImage) then
      begin
        AKey := 0;
        if not FImageSending then
          SetPendingImage(AImage);
      end;
    except
      on AError: Exception do
      begin
        AKey := 0;
        MessageDlg(AError.Message, mtError, [mbOK], 0);
      end;
    end;
  end;
end;

{作用：提交消息。使用位置：发送按钮和回车。
 实现方法：优先提交待发图片，否则跳过空白文字并发送正文。写入时间：2026-11-29 12:00。}
procedure TChatFrame.Send(ASender: TObject);
begin
  if Length(FPendingImage) > 0 then
  begin
    if FImageSending or not Assigned(OutputPin) then
      Exit;
    Inc(FImageRequest);
    FImageSending := True;
    RemoveImageAction.Enabled := False;
    CaptureAction.Enabled := False;
    try
      SubmitImage(FPendingImage, FImageRequest);
    except
      FImageSending := False;
      RemoveImageAction.Enabled := True;
      CaptureAction.Enabled := SendAction.Enabled;
      raise;
    end;
  end
  else if Trim(FInput.Text) <> '' then
    Publish(cpSend, FInput.Text);
end;

{作用：处理回车。使用位置：消息编辑框。
 实现方法：消费回车，输入法正在组字时跳过发送，否则调用发送处理。
 写入时间：2026-11-29 12:00。}
procedure TChatFrame.InputKey(ASender: TObject; var AKey: Char);
var
  AWindow: HWND;
  AContext: HIMC;
begin
  if AKey <> #13 then
    Exit;
  AKey := #0;
  AWindow := FInput.Handle;
  AContext := ImmGetContext(AWindow);
  if AContext <> 0 then
  begin
    try
      if ImmGetCompositionString(AContext, GCS_COMPSTR, nil, 0) > 0 then
        Exit;
    finally
      ImmReleaseContext(AWindow, AContext);
    end;
  end;
  SendAction.Execute;
end;

{作用：请求编辑会话标题。使用位置：标题区编辑按钮。
 实现方法：由输出 PIN 将操作定位到所属会话。写入时间：2026-11-29 12:00。}
procedure TChatFrame.Rename(ASender: TObject);
begin
  Publish(cpRename, '');
end;

{作用：定位群聊详情。使用位置：展开和视口缩放。
 实现方法：贴合按钮下缘，按当前 DPI 和可用空间限制大小。写入时间：2026-12-21 20:33。}
procedure TChatFrame.PositionSecurity;
var
  ATop: Integer;
begin
  ATop := SecurityStrip.Top + SecurityStrip.Height;
  SecurityDetails.SetBounds(0, ATop, Min(ClientWidth, MulDiv(420, CurrentPPI, 96)),
    Max(0, Min(ClientHeight - ATop, MulDiv(256, CurrentPPI, 96))));
end;

{作用：收起群聊详情。使用位置：外部点击、切换会话及重复点击。
 实现方法：解除临时消息观察并隐藏详情。写入时间：2026-12-21 20:33。}
procedure TChatFrame.CloseSecurity;
begin
  SecurityEvents.OnMessage := nil;
  SecurityDetails.Hide;
end;

{作用：处理群聊详情外部操作。使用位置：详情展开期间。
 实现方法：按屏幕坐标排除按钮和详情，不拦截其他控件点击。写入时间：2026-12-21 20:33。}
procedure TChatFrame.SecurityMessage(var AMessage: TMsg; var AHandled: Boolean);
begin
  if (AMessage.message = WM_KEYDOWN) and (AMessage.wParam = VK_ESCAPE) then
  begin
    CloseSecurity;
    AHandled := True;
  end
  else if ((AMessage.message = WM_LBUTTONDOWN) or (AMessage.message = WM_RBUTTONDOWN) or
    (AMessage.message = WM_NCLBUTTONDOWN)) and
    not SecurityButton.ClientRect.Contains(SecurityButton.ScreenToClient(AMessage.pt)) and
    not SecurityDetails.ClientRect.Contains(SecurityDetails.ScreenToClient(AMessage.pt)) then
    CloseSecurity;
end;

{作用：切换群聊详情。使用位置：顶部安全按钮 Action。
 实现方法：展开只读文本并开始观察外部点击。写入时间：2026-12-21 20:33。}
procedure TChatFrame.ToggleSecurity(ASender: TObject);
begin
  if SecurityDetails.Visible or not SecurityStrip.Visible then
  begin
    CloseSecurity;
    Exit;
  end;
  PositionSecurity;
  SecurityDetails.Show;
  SecurityDetails.BringToFront;
  SecurityEvents.OnMessage := SecurityMessage;
end;

{作用：标识群成员。使用位置：风险链路列表。
 实现方法：同名或未知时附上编号以便区分。写入时间：2026-12-21 20:33。}
function SecurityMember(const ARows: TArray<TGroupMemberRow>; AIndex: Integer): string;
var
  AOther: Integer;
begin
  Result := ARows[AIndex].Name;
  for AOther := 0 to High(ARows) do
    if (Result = '未知') or ((AOther <> AIndex) and SameText(Result, ARows[AOther].Name)) then
      Exit(Result + ' ' + ARows[AIndex].Guid);
end;

{作用：呈现群内风险。使用位置：标题快照 PIN。
 实现方法：优先显示明文，列出问题成员对，仅在明确状态转换时提醒。写入时间：2026-12-21 20:33。}
procedure TChatFrame.RefreshSecurity(const AUpdate: TChatPinData);
var
  ASummary: TGroupSummary;
  AVariant: TDaisyVariant;
  ATitle, AText, ACounts, APair, AFirstPlain: string;
  AFirst, ASecond: Integer;
begin
  SecurityStrip.Visible := Length(AUpdate.GroupMembers) > 0;
  if not SecurityStrip.Visible then
  begin
    CloseSecurity;
    SecurityToast.Hide;
    FLastSecurity := dvDefault;
    Exit;
  end;
  ASummary := AUpdate.GroupSecurity;
  AVariant := dvWarning;
  ATitle := '加密状态未确认';
  ACounts := '正在获取连接状态';
  AText := '';
  AFirstPlain := '';
  if (ASummary.Count = Length(AUpdate.GroupMembers)) and (ASummary.Count <= GROUP_MEMBER_LIMIT) then
  begin
    if ASummary.Plain > 0 then
    begin
      AVariant := dvError;
      ATitle := '存在明文连接';
      AText := '部分群消息可能以明文传输，请勿发送敏感信息。' + sLineBreak;
    end
    else if ASummary.Unknown = 0 then
    begin
      if ASummary.Encrypted > 0 then
      begin
        AVariant := dvSuccess;
        ATitle := '全部已加密';
      end
      else
      begin
        AVariant := dvNeutral;
        ATitle := '暂无活动连接';
      end;
    end;
    ACounts := Format('已加密 %d  ·  明文 %d  ·  未确认 %d',
      [ASummary.Encrypted, ASummary.Plain, ASummary.Unknown]);
    if ASummary.Offline > 0 then
      ACounts := Format('本机未连接 %d 人  ·  ', [ASummary.Offline]) + ACounts;
    AText := AText + Format('成员 %d 人', [ASummary.Count]) + sLineBreak;
    for AFirst := 0 to ASummary.Count - 1 do
      for ASecond := AFirst + 1 to ASummary.Count - 1 do
        if ASummary.Pairs[AFirst, ASecond] in [glPlain, glUnknown] then
        begin
          APair := SecurityMember(AUpdate.GroupMembers, AFirst) + ' ↔ ' +
            SecurityMember(AUpdate.GroupMembers, ASecond);
          if ASummary.Pairs[AFirst, ASecond] = glPlain then
          begin
            if AFirstPlain = '' then
              AFirstPlain := APair;
            AText := AText + '明文　';
          end
          else
            AText := AText + '未确认　';
          AText := AText + APair + sLineBreak;
        end;
  end;
  SecurityAction.Caption := ATitle + ' ▾';
  SecurityAction.Hint := '查看群聊加密详情 · ' + ATitle;
  SecurityButton.Variant := AVariant;
  SecurityCounts.Caption := '  ' + ACounts;
  SecurityCounts.Hint := ACounts;
  AText := ATitle + sLineBreak + ACounts + sLineBreak + AText +
    '仅统计当前可见的普通群聊链路。其他成员间的状态来自定期报告，可能有延迟。';
  if SecurityDetails.Text <> AText then
    SecurityDetails.Text := AText;
  if ((FLastSecurity = dvSuccess) and (AVariant = dvError)) or
    ((FLastSecurity = dvError) and (AVariant = dvSuccess)) then
  begin
    SecurityToast.Show;
    SecurityToast.BringToFront;
    if AVariant = dvError then
      SecurityToast.Post('群聊出现明文连接：' + AFirstPlain, dvError)
    else
      SecurityToast.Post('当前群聊连接已恢复加密', dvSuccess);
  end;
  if AVariant <> dvWarning then
    FLastSecurity := AVariant;
end;

{作用：展开或收起连接路径。使用位置：私聊标题。
 实现方法：切换详情标签的显示状态。写入时间：2026-11-29 12:00。}
procedure TChatFrame.ToggleConnection(ASender: TObject);
begin
  if ConnectionDetails.Caption <> '' then
    ConnectionDetails.Visible := not ConnectionDetails.Visible;
end;

{作用：接收会话更新。使用位置：宿主输入 PIN。
 实现方法：按标识校验并更新历史或发送结果。写入时间：2026-11-29 12:00。}
procedure TChatFrame.Receive(const AData: ICommData);
var
  AUpdate: TChatPinData;
  ANotice: TArray<TChatDisplayRow>;
begin
  if not (AData is TChatPinData) then
    Exit;
  AUpdate := AData as TChatPinData;
  if AUpdate.ChatId <> ChatId then
    Exit;
  if AUpdate.Kind = cpHeader then
  begin
    ApplyBubbleVariants(AUpdate.BubbleVariants);
    RefreshGroupMembers(AUpdate.GroupMembers);
    RefreshSecurity(AUpdate);
    FTitle.Caption := AUpdate.Text;
    FTitle.Hint := AUpdate.Hint;
    if AUpdate.HasConnectionDetails then
      ConnectionDetails.Caption := AUpdate.Hint
    else
    begin
      ConnectionDetails.Caption := '';
      ConnectionDetails.Hide;
    end;
    FInput.Enabled := AUpdate.Accepted;
    SendAction.Enabled := AUpdate.Accepted;
    SendImageAction.Enabled := AUpdate.Accepted and not AUpdate.TextOnly;
    CaptureAction.Enabled := AUpdate.Accepted and not AUpdate.TextOnly and not FImageSending;
    RenameAction.Enabled := AUpdate.CanRename;
    VoiceAction.Enabled := AUpdate.Accepted and not AUpdate.TextOnly and Assigned(FCaptureFactory);
    if (not AUpdate.Accepted or AUpdate.TextOnly) and (FVoiceMode in [vmHolding, vmFinishing]) then
      CancelVoiceActivity;
    Exit;
  end;
  if AUpdate.Kind = cpSendResult then
  begin
    if AUpdate.IsImage and FImageSending and (AUpdate.Sequence = FImageRequest) then
    begin
      FImageSending := False;
      RemoveImageAction.Enabled := True;
      CaptureAction.Enabled := SendAction.Enabled;
      if AUpdate.Accepted then
        SetPendingImage(nil);
    end;
    if AUpdate.Accepted then
    begin
      if not (AUpdate.IsImage or AUpdate.IsVoice) and (FInput.Text = AUpdate.Text) then
        FInput.Clear;
    end
    else
    begin
      SetLength(ANotice, 1);
      Dec(FNoticeSequence);
      ANotice[0].Sequence := FNoticeSequence;
      ANotice[0].Outgoing := True;
      ANotice[0].SenderName := '我';
      ANotice[0].Text := AUpdate.Text;
      if AUpdate.IsImage then
        ANotice[0].Text := '[图片]'
      else if AUpdate.IsVoice then
        ANotice[0].Text := '[语音]';
      ANotice[0].Footer := '发送失败：' + AUpdate.Hint;
      MeasureRows(ANotice);
      FRows := FRows + ANotice;
      RebuildOffsets(HistoryScroll.Position, HistoryScroll.Position >= HistoryScroll.Max);
    end;
    Exit;
  end;
  case AUpdate.Kind of
    cpSystemNotice:
      AppendSystemNotice(AUpdate.Text);
    cpHistory:
      ApplyHistory(AUpdate);
    cpThumbnail:
    begin
      if AUpdate.Sequence <> FThumbnailRequest then
        Exit;
      FThumbnailRequest := 0;
      CacheThumbnail(AUpdate.Sequence, AUpdate.ImageData);
      RenderHistory;
    end;
    cpPlayVoice:
      PlayVoiceData(AUpdate);
    cpPreviewImage:
    begin
      if AUpdate.Sequence <> FPreviewRequest then
        Exit;
      FPreviewRequest := 0;
      if not Visible then
        Exit;
      try
        TChatImageForm.Preview(Self, AUpdate.ImageData);
      except
        on AError: Exception do
          MessageDlg(AError.Message, mtError, [mbOK], 0);
      end;
    end;
  end;
end;

end.
