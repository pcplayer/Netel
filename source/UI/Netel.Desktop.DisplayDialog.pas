unit Netel.Desktop.DisplayDialog;

interface

uses
  System.Classes, System.Generics.Collections, Vcl.Forms, Vcl.StdCtrls,
  Vcl.ExtCtrls, Vcl.Graphics, Daisy.VCL.Button, Daisy.VCL.Select, P2P.Desktop.Displays;

type
  TNetelDesktopDisplayDialog = class(TForm)
    Prompt: TLabel;
    DisplaySelect: TDaisySelect;
    Preview: TPaintBox;
    ConfirmButton, CancelButton: TDaisyButton;
    procedure SelectDisplay(ASender: TObject);
    procedure PaintPreview(ASender: TObject);
    procedure ConfirmDisplay(ASender: TObject);
    procedure CancelDisplay(ASender: TObject);
  private
    FDisplays: TArray<TDesktopDisplay>;
    FPreviews: TObjectList<TBitmap>;
    function CapturePreview(const ADisplay: TDesktopDisplay): TBitmap;
  public
    function Choose(const APrompt: string; ASaved: Boolean; out ADisplayId: string): Boolean;
  end;

implementation

uses
  Winapi.Windows, System.Math, System.Types, System.SysUtils, System.UITypes;

{$R *.dfm}

{作用：生成本机显示器缩略图。使用位置：显示器确认窗打开前。
 实现方法：从桌面直接缩放到内存位图，释放临时设备上下文。
 写入时间：2026-12-10 11:51。}
function TNetelDesktopDisplayDialog.CapturePreview(
  const ADisplay: TDesktopDisplay): Vcl.Graphics.TBitmap;
var
  ADC: HDC;
  AScale: Double;
begin
  Result := Vcl.Graphics.TBitmap.Create;
  ADC := GetDC(0);
  try
    if ADC = 0 then
      Exit;
    AScale := Min(Preview.Width / ADisplay.Bounds.Width, Preview.Height / ADisplay.Bounds.Height);
    Result.PixelFormat := pf32bit;
    Result.SetSize(Max(1, Round(ADisplay.Bounds.Width * AScale)),
      Max(1, Round(ADisplay.Bounds.Height * AScale)));
    if not StretchBlt(Result.Canvas.Handle, 0, 0, Result.Width, Result.Height, ADC,
      ADisplay.Bounds.Left, ADisplay.Bounds.Top, ADisplay.Bounds.Width, ADisplay.Bounds.Height,
      SRCCOPY) then
      Result.SetSize(0, 0);
  finally
    if ADC <> 0 then
      ReleaseDC(0, ADC);
  end;
end;

{作用：让本机用户预览并确认即将分享的显示器。使用位置：主动分享及授权。
 实现方法：保存授权时只显示可稳定识别的显示器，由本机选择后返回设备标识。
 写入时间：2026-12-10 11:51。}
function TNetelDesktopDisplayDialog.Choose(const APrompt: string; ASaved: Boolean;
  out ADisplayId: string): Boolean;
var
  ADisplay: TDesktopDisplay;
  AIndex, APrimary: Integer;
begin
  ADisplayId := '';
  Result := False;
  Prompt.Caption := APrompt;
  APrimary := 0;
  FPreviews := TObjectList<Vcl.Graphics.TBitmap>.Create;
  try
    for ADisplay in DesktopDisplays do
      if not ASaved or ADisplay.FixedIdentity then
      begin
        AIndex := DisplaySelect.Items.Add(Format('%s  ·  %d × %d',
          [ADisplay.Name, ADisplay.Bounds.Width, ADisplay.Bounds.Height]));
        FDisplays := FDisplays + [ADisplay];
        FPreviews.Add(CapturePreview(ADisplay));
        if ADisplay.Primary then
          APrimary := AIndex;
      end;
    if Length(FDisplays) = 0 then
    begin
      Prompt.Caption := '当前没有符合此授权范围的显示器。';
      ConfirmButton.Enabled := False;
    end
    else
      DisplaySelect.ItemIndex := APrimary;
    if ShowModal <> mrOk then
      Exit;
    AIndex := DisplaySelect.ItemIndex;
    Result := (AIndex >= 0) and (AIndex < Length(FDisplays));
    if Result then
      ADisplayId := FDisplays[AIndex].Id;
  finally
    FreeAndNil(FPreviews);
  end;
end;

{作用：切换预览的显示器。使用位置：DaisyUI 下拉选择。
 实现方法：按已生成的缩略图请求重绘。写入时间：2026-12-10 11:51。}
procedure TNetelDesktopDisplayDialog.SelectDisplay(ASender: TObject);
begin
  Preview.Invalidate;
end;

{作用：绘制当前选择的本地预览。使用位置：预览区域重绘。
 实现方法：取对应的内存缩略图并居中放置。写入时间：2026-12-10 11:51。}
procedure TNetelDesktopDisplayDialog.PaintPreview(ASender: TObject);
var
  AIndex: Integer;
  ABitmap: Vcl.Graphics.TBitmap;
begin
  Preview.Canvas.Brush.Color := clBlack;
  Preview.Canvas.FillRect(Preview.ClientRect);
  AIndex := DisplaySelect.ItemIndex;
  if not Assigned(FPreviews) or (AIndex < 0) or (AIndex >= FPreviews.Count) then
    Exit;
  ABitmap := FPreviews[AIndex];
  if not ABitmap.Empty then
    Preview.Canvas.Draw((Preview.Width - ABitmap.Width) div 2,
      (Preview.Height - ABitmap.Height) div 2, ABitmap);
end;

{作用：批准当前选择。使用位置：确认按钮。
 实现方法：存在有效选择时关闭对话框并返回通过。写入时间：2026-12-10 11:51。}
procedure TNetelDesktopDisplayDialog.ConfirmDisplay(ASender: TObject);
begin
  if DisplaySelect.ItemIndex >= 0 then
    ModalResult := mrOk;
end;

{作用：取消当前显示器选择。使用位置：取消按钮。
 实现方法：关闭对话框并返回取消。写入时间：2026-12-10 11:51。}
procedure TNetelDesktopDisplayDialog.CancelDisplay(ASender: TObject);
begin
  ModalResult := mrCancel;
end;

end.
