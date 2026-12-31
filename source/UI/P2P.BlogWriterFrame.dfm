object BlogWriterFrame: TBlogWriterFrame
  Width = 1020
  Height = 581
  object StatusLine: TLabel
    Align = alBottom
    Height = 25
    AutoSize = False
    Layout = tlCenter
  end
  object CategoryPanel: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 116
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object CategoriesLabel: TLabel
      Left = 10
      Top = 13
      Width = 74
      Height = 19
      AutoSize = False
      Caption = #20998#31867#31649#29702
    end
    object CategoryNameLabel: TLabel
      Left = 10
      Top = 50
      Width = 74
      Height = 19
      AutoSize = False
      Caption = #20998#31867#21517
    end
    object CategoryList: TDaisySelect
      OnChange = ChooseCategory
      Left = 85
      Top = 9
      Width = 185
      Height = 28
      Hint = ''
      SizeKind = dzXS
      TabOrder = 0
      TabStop = True
      Placeholder = #36873#25321#24050#26377#20998#31867
      AutoFit = False
    end
    object NewCategoryButton: TDaisyButton
      Left = 276
      Top = 7
      Width = 84
      Height = 31
      Cursor = crHandPoint
      ContentPadding = 5
      ShowHint = True
      TabOrder = 1
      TabStop = True
      Action = NewCategoryAction
      Caption = #26032#20998#31867
    end
    object RefreshLocalButton: TDaisyButton
      Left = 366
      Top = 7
      Width = 86
      Height = 31
      Cursor = crHandPoint
      ContentPadding = 5
      ShowHint = True
      TabOrder = 2
      TabStop = True
      Action = RefreshLocalAction
      Caption = #21047#26032#26412#26426
    end
    object CategoryName: TDaisyTextInput
      Left = 85
      Top = 46
      Width = 185
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 3
      TabStop = True
      Text = ''
      MaxLength = 80
    end
    object SaveCategoryButton: TDaisyButton
      Left = 276
      Top = 43
      Width = 86
      Height = 31
      Cursor = crHandPoint
      ContentPadding = 5
      ShowHint = True
      TabOrder = 4
      TabStop = True
      Action = SaveCategoryAction
      Caption = #20445#23384#20998#31867
    end
    object DeleteCategoryButton: TDaisyButton
      Left = 366
      Top = 43
      Width = 86
      Height = 31
      Cursor = crHandPoint
      ContentPadding = 5
      ShowHint = True
      TabOrder = 5
      TabStop = True
      Action = DeleteCategoryAction
      Caption = #21024#38500#20998#31867
    end
    object PublishCheck: TDaisyCheckBox
      Left = 10
      Top = 79
      Width = 108
      Height = 30
      AutoFit = False
      SizeKind = dzXS
      Caption = #23545#22806#21457#24067
      Hint = #19981#21246#36873#26102#20165#26412#26426#21487#35265#65292#36873#25321#33539#22260#21518#20445#23384#20998#31867
      ShowHint = True
      TabOrder = 6
      OnChange = PublishChanged
    end
    inline CategoryVisibility: TNetelGrantScope
      Left = 126
      Top = 79
      Width = 248
      Height = 30
      TabOrder = 7
    end
    object PrivateNote: TLabel
      Left = 10
      Top = 86
      Caption = #20869#32622#31169#23494#20998#31867#65292#20165#26412#20154#22312#26412#26426#21487#35265#65292#19981#33021#23545#22806#21457#24067#12290
      Visible = False
    end
    object GroupPanel: TPanel
      Left = 464
      Top = 6
      Width = 546
      Height = 104
      BevelOuter = bvNone
      TabOrder = 8
      Visible = False
      object GroupHint: TLabel
        Align = alTop
        AutoSize = False
        Height = 23
        Caption = #21246#36873#21518#20445#23384#20998#31867#65292#20219#19968#32452#22343#21487#38405#35835
      end
      object GroupRows: TDaisyTable
        Align = alClient
        AutoHeight = False
        Bordered = True
        CornerRadius = 0
        HoverRows = True
        ShowHeader = False
        SizeKind = dzSM
        TabStop = True
        TabOrder = 0
        Columns = <
          item
            Width = 48
            Kind = ckCheckbox
          end
          item
            Width = 0
          end>
        Rows = <>
      end
    end
  end
  object AuthorSidebar: TPanel
    Left = 0
    Top = 116
    Width = 260
    Height = 498
    Align = alLeft
    BevelOuter = bvNone
    TabOrder = 1
    object AuthorListTools: TPanel
      Left = 0
      Top = 454
      Width = 260
      Height = 44
      Align = alBottom
      BevelOuter = bvNone
      TabOrder = 0
      object NewArticleButton: TDaisyButton
        Left = 8
        Top = 6
        Width = 70
        Height = 31
        Cursor = crHandPoint
        TabOrder = 0
        TabStop = True
        ContentPadding = 5
        ShowHint = True
        Action = NewArticleAction
        Caption = #26032#25991#31456
      end
      object OpenLocalButton: TDaisyButton
        Left = 84
        Top = 6
        Width = 80
        Height = 31
        Cursor = crHandPoint
        TabOrder = 1
        TabStop = True
        ContentPadding = 5
        ShowHint = True
        Action = OpenLocalAction
        Caption = #32534#36753#36873#20013
      end
      object DeleteArticleButton: TDaisyButton
        Left = 171
        Top = 6
        Width = 80
        Height = 31
        Cursor = crHandPoint
        TabOrder = 2
        TabStop = True
        ContentPadding = 5
        ShowHint = True
        Action = DeleteArticleAction
        Caption = #21024#38500#25991#31456
      end
    end
    object LocalArticles: TDaisyTable
      Left = 0
      Top = 0
      Width = 260
      Height = 454
      Align = alClient
      AutoHeight = False
      Bordered = True
      CornerRadius = 0
      HoverRows = True
      PinRows = True
      SizeKind = dzSM
      TabOrder = 1
      TabStop = True
      Columns = <
        item
          Caption = #25991#31456#26631#39064
          Width = 154
        end
        item
          Caption = #20998#31867
          Width = 102
        end>
      Rows = <>
      OnRowClick = SelectLocalArticle
    end
  end
  object AuthorEditor: TPanel
    Left = 260
    Top = 116
    Width = 760
    Height = 498
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 2
    object ArticleFields: TPanel
      Left = 0
      Top = 0
      Width = 760
      Height = 79
      Align = alTop
      BevelOuter = bvNone
      TabOrder = 0
      DesignSize = (
        760
        79)
      object TitleLabel: TLabel
        Left = 9
        Top = 12
        Width = 55
        Height = 19
        AutoSize = False
        Caption = #26631#39064
      end
      object ArticleCategoryLabel: TLabel
        Left = 9
        Top = 48
        Width = 50
        Height = 19
        AutoSize = False
        Caption = #20998#31867
      end
      object ArticleTitle: TDaisyTextInput
        OnChange = EditChanged
        Left = 64
        Top = 8
        Width = 563
        Height = 24
        Cursor = crIBeam
        SizeKind = dzXS
        Anchors = [akLeft, akTop, akRight]
        TabOrder = 0
        TabStop = True
        Text = ''
        MaxLength = 160
      end
      object PreviewButton: TDaisyButton
        Left = 635
        Top = 5
        Width = 102
        Height = 31
        Anchors = [akTop, akRight]
        Cursor = crHandPoint
        TabOrder = 4
        TabStop = True
        ContentPadding = 5
        ShowHint = True
        Caption = ''
        Action = PreviewAction
      end
      object ArticleCategory: TDaisySelect
        OnChange = EditChanged
        Left = 64
        Top = 45
        Width = 219
        Height = 28
        Hint = ''
        SizeKind = dzXS
        TabOrder = 1
        TabStop = True
        Placeholder = #36873#25321#25991#31456#20998#31867
        AutoFit = False
      end
      object InsertImageButton: TDaisyButton
        Left = 290
        Top = 42
        Width = 88
        Height = 31
        Cursor = crHandPoint
        TabOrder = 2
        TabStop = True
        Action = InsertImageAction
        Caption = #25554#20837#22270#29255
      end
      object SaveArticleButton: TDaisyButton
        Left = 384
        Top = 42
        Width = 88
        Height = 31
        Cursor = crHandPoint
        TabOrder = 3
        TabStop = True
        Action = SaveArticleAction
        Caption = #20445#23384#25991#31456
      end
    end
    object Editor: TMemo
      OnChange = EditChanged
      Left = 0
      Top = 79
      Width = 760
      Height = 419
      Align = alClient
      ScrollBars = ssVertical
      TabOrder = 1
      WantTabs = True
    end
  end
  object PageActions: TActionList
    object NewCategoryAction: TAction
      OnExecute = NewCategory
      OnUpdate = UpdateActions
      Caption = #26032#20998#31867
      Hint = #26032#20998#31867
    end
    object RefreshLocalAction: TAction
      OnExecute = RefreshLocal
      OnUpdate = UpdateActions
      Caption = #21047#26032#26412#26426
      Hint = #21047#26032#26412#26426
    end
    object SaveCategoryAction: TAction
      OnExecute = SaveCategory
      OnUpdate = UpdateActions
      Caption = #20445#23384#20998#31867
      Hint = #20445#23384#20998#31867
    end
    object DeleteCategoryAction: TAction
      OnExecute = DeleteCategory
      OnUpdate = UpdateActions
      Caption = #21024#38500#20998#31867
      Hint = #21024#38500#20998#31867
    end
    object NewArticleAction: TAction
      OnExecute = NewArticle
      OnUpdate = UpdateActions
      Caption = #26032#25991#31456
      Hint = #26032#25991#31456
    end
    object OpenLocalAction: TAction
      OnExecute = OpenLocal
      OnUpdate = UpdateActions
      Caption = #32534#36753#36873#20013
      Hint = #32534#36753#36873#20013
    end
    object DeleteArticleAction: TAction
      OnExecute = DeleteArticle
      OnUpdate = UpdateActions
      Caption = #21024#38500#25991#31456
      Hint = #21024#38500#25991#31456
    end
    object PreviewAction: TAction
      OnExecute = TogglePreview
      OnUpdate = UpdateActions
      Caption = '预览'
      Hint = '预览当前草稿的 Markdown 排版和插图'
    end
    object InsertImageAction: TAction
      OnExecute = InsertImage
      OnUpdate = UpdateActions
      Caption = #25554#20837#22270#29255
    end
    object SaveArticleAction: TAction
      OnExecute = SaveArticle
      OnUpdate = UpdateActions
      Caption = #20445#23384#25991#31456
    end
  end
  object ImageDialog: TOpenDialog
    Filter = 'JPG, PNG, BMP|*.jpg;*.jpeg;*.png;*.bmp'
    Options = [ofHideReadOnly, ofFileMustExist, ofEnableSizing]
    Left = 926
    Top = 585
  end
end
