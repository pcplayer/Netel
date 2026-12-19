unit P2P.BlogReaderFrame;

interface

uses
  System.Classes, System.Types, Vcl.Forms, Vcl.Graphics, Markdown4D.Vcl.Viewer,
  P2P.Blog.Intf;

type
  TBlogReaderFrame = class(TFrame)
    Viewer: TMarkdownViewer;
    procedure ResolveImage(const ASender: TObject; const AUrl: string;
      const APicture: TPicture; var AHandled: Boolean);
  private
    FImages: TArray<TBlogImage>;
  protected
    procedure AdjustClientRect(var ARect: TRect); override;
    procedure Loaded; override;
  public
    procedure ShowArticle(const AArticle: TBlogArticle);
  end;

implementation

uses
  System.SysUtils, System.StrUtils, System.NetEncoding, Vcl.Imaging.Jpeg,
  Markdown4D.Layout.Interfaces, Markdown4D.Theme, P2P.Blog.Data, P2P.ChatImageForm;

{$R *.dfm}

const
  PAGE_MAX_WIDTH = 1024;
  BODY_FONT_FAMILY = 'Segoe UI';
  BODY_FONT_SIZE = 18.0;
  HEADING_FONT_SIZES: array[1..6] of Single = (32, 24, 20, 18, 16, 15);
  CODE_FONT_SIZE = 13.6;
  CONTENT_PADDING = 30.0;
  CODE_PADDING = 16.0;
  LIST_INDENT = 32.0;
  RULE_THICKNESS = 4.0;
  CODE_BACKGROUND = $FFF3F3F3;
  CODE_TEXT = $FF444444;
  INLINE_CODE_BACKGROUND = $FFF0F1F2;
  BORDER_COLOR = $FFD1D9E0;

{作用：限制白色阅读页的宽度。使用位置：VCL 对阅读 Frame 的子控件布局。
 实现方法：保留 DFM 中的页边距，宽窗中进一步收窄可用区域并居中。
 写入时间：2026-12-01 18:37。}
procedure TBlogReaderFrame.AdjustClientRect(var ARect: TRect);
var
  AExtraWidth: Integer;
begin
  inherited AdjustClientRect(ARect);
  AExtraWidth := ARect.Width - ScaleValue(PAGE_MAX_WIDTH);
  if AExtraWidth > 0 then
  begin
    Inc(ARect.Left, AExtraWidth div 2);
    Dec(ARect.Right, AExtraWidth - AExtraWidth div 2);
  end;
end;

{作用：设置 Markdown 阅读主题。使用位置：阅读 Frame 的 DFM 装载后。
 实现方法：调整 Viewer 已拥有的浅色主题，在赋文章前设定字体、间距和颜色。
 写入时间：2026-12-01 18:37。}
procedure TBlogReaderFrame.Loaded;
var
  ATheme: TMarkdownTheme;
  ALevel: Integer;
begin
  inherited Loaded;
  ATheme := Viewer.Theme;
  ATheme.BaseFont := TMarkdownFontStyle.Create(BODY_FONT_FAMILY, BODY_FONT_SIZE);
  ATheme.CodeFont := TMarkdownFontStyle.Create('Consolas', CODE_FONT_SIZE);
  for ALevel := Low(HEADING_FONT_SIZES) to High(HEADING_FONT_SIZES) do
    ATheme.HeadingFonts[ALevel] :=
      TMarkdownFontStyle.Create(BODY_FONT_FAMILY, HEADING_FONT_SIZES[ALevel], True);
  ATheme.ContentPadding := CONTENT_PADDING;
  ATheme.CodePadding := CODE_PADDING;
  ATheme.ListIndent := LIST_INDENT;
  ATheme.ListMarkerWidth := LIST_INDENT;
  ATheme.ThematicBreakThickness := RULE_THICKNESS;
  ATheme.CodeBackgroundColor := CODE_BACKGROUND;
  ATheme.CodeTextColor := CODE_TEXT;
  ATheme.CodeSpanBackgroundColor := INLINE_CODE_BACKGROUND;
  ATheme.BlockQuoteBarColor := BORDER_COLOR;
  ATheme.TableHeaderBackgroundColor := ATheme.BackgroundColor;
  ATheme.TableBorderColor := BORDER_COLOR;
  ATheme.ThematicBreakColor := BORDER_COLOR;
end;

{作用：渲染本篇文章。使用位置：Blog 阅读页。
 实现方法：先设定文章自己的图片，再渲染 Markdown。写入时间：2026-12-01 16:34。}
procedure TBlogReaderFrame.ShowArticle(const AArticle: TBlogArticle);
begin
  FImages := AArticle.Images;
  Viewer.Text := AArticle.Markdown;
end;

{作用：取得 Markdown 嵌入图片。使用位置：Markdown4D 图片回调。
 实现方法：接管所有图片源，只有文章中携带的 JPEG 可显示。写入时间：2026-12-01 16:34。}
procedure TBlogReaderFrame.ResolveImage(const ASender: TObject; const AUrl: string;
  const APicture: TPicture; var AHandled: Boolean);
var
  AId: string;
  AImage: TBlogImage;
  AJpeg: TJPEGImage;
begin
  AHandled := True;
  if not StartsText(BLOG_IMAGE_URL, AUrl) then
    Exit;
  AId := BlogId(TNetEncoding.URL.Decode(Copy(AUrl, Length(BLOG_IMAGE_URL) + 1, MaxInt)));
  if AId = '' then
    Exit;
  for AImage in FImages do
    if AImage.Id = AId then
    begin
      AJpeg := TJPEGImage.Create;
      try
        try
          DecodeChatJpeg(AImage.Data, AJpeg);
          AJpeg.DIBNeeded;
          APicture.Assign(AJpeg);
        except
          on AError: EInvalidGraphic do
            APicture.Graphic := nil;
        end;
      finally
        AJpeg.Free;
      end;
      Exit;
    end;
end;

initialization
  RegisterClass(TMarkdownViewer);

end.
