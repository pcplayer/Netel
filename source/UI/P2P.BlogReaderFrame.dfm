object BlogReaderFrame: TBlogReaderFrame
  Left = 0
  Top = 0
  Width = 720
  Height = 485
  Color = 16447734
  Padding.Left = 16
  Padding.Top = 12
  Padding.Right = 16
  Padding.Bottom = 12
  ParentBackground = False
  ParentColor = False
  object Viewer: TMarkdownViewer
    Left = 16
    Top = 12
    Width = 688
    Height = 461
    Align = alClient
    Images.AllowRemote = False
    OnResolveImage = ResolveImage
  end
end
