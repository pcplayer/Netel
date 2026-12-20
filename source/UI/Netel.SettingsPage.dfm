object NetelSettingsPage: TNetelSettingsPage
  Left = 0
  Top = 0
  Width = 630
  Height = 520
  TabOrder = 0
  object ProfilePanel: TPanel
    Left = 0
    Top = 0
    Width = 630
    Height = 520
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    DesignSize = (
      630
      520)
    object ProfileTitle: TLabel
      Left = 24
      Top = 22
      Width = 550
      Height = 34
      AutoSize = False
      Caption = #20010#20154#36164#26009
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -22
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object AvatarImage: TImage
      Left = 24
      Top = 69
      Width = 64
      Height = 64
      Proportional = True
      Stretch = True
    end
    object AvatarStatus: TLabel
      Left = 104
      Top = 111
      Width = 923
      Height = 23
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      EllipsisPosition = epEndEllipsis
      ExplicitWidth = 478
    end
    object ProfileStatus: TLabel
      Left = 24
      Top = 351
      Width = 1003
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      WordWrap = True
      ExplicitWidth = 558
    end
    object AvatarButton: TDaisyButton
      Left = 104
      Top = 69
      Width = 118
      Height = 34
      Cursor = crHandPoint
      TabOrder = 0
      TabStop = True
      OnClick = ChangeAvatar
      Style = dsSoft
      Caption = #26356#25442#22836#20687#8230
    end
    object NameEdit: TDaisyTextInput
      Left = 24
      Top = 150
      Width = 1003
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 1
      TabStop = True
      Text = ''
      Legend = #21517#23383
    end
    object SloganEdit: TDaisyTextInput
      Left = 24
      Top = 224
      Width = 1003
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 2
      TabStop = True
      Text = ''
      Placeholder = #21487#30041#31354
      Legend = #20010#24615#31614#21517
    end
    object ProfileSaveButton: TDaisyButton
      Left = 24
      Top = 302
      Width = 118
      Height = 36
      Cursor = crHandPoint
      Variant = dvSuccess
      Enabled = False
      TabOrder = 3
      TabStop = True
      OnClick = SaveClick
      Caption = #20445#23384#36164#26009
    end
  end
  object ParameterPanel: TPanel
    Left = 0
    Top = 0
    Width = 630
    Height = 520
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    Visible = False
    object PathLabel: TLabel
      Left = 0
      Top = 0
      Width = 630
      Height = 32
      Align = alTop
      AutoSize = False
      EllipsisPosition = epPathEllipsis
      ParentShowHint = False
      ShowHint = True
      Layout = tlCenter
      ExplicitWidth = 65
    end
    object StatusLabel: TLabel
      Left = 0
      Top = 476
      Width = 630
      Height = 44
      Align = alBottom
      AutoSize = False
      WordWrap = True
      ExplicitTop = 0
      ExplicitWidth = 65
    end
    object SaveButton: TDaisyButton
      Left = 0
      Top = 408
      Width = 630
      Height = 34
      Cursor = crHandPoint
      Variant = dvSuccess
      Align = alBottom
      Enabled = False
      TabOrder = 1
      TabStop = True
      OnClick = SaveClick
      Caption = #20445#23384#21442#25968
    end
    object ReloadButton: TDaisyButton
      Left = 0
      Top = 442
      Width = 630
      Height = 34
      Cursor = crHandPoint
      Align = alBottom
      TabOrder = 2
      TabStop = True
      OnClick = ReloadClick
      Style = dsSoft
      Caption = #21462#28040#32534#36753#24182#37325#26032#21152#36733
    end
    object Parameters: TValueListEditor
      Left = 0
      Top = 32
      Width = 630
      Height = 376
      Align = alClient
      BorderStyle = bsNone
      DefaultColWidth = 235
      DefaultRowHeight = 24
      TabOrder = 0
      TitleCaptions.Strings = (
        #21442#25968
        #20540)
      ColWidths = (
        235
        393)
    end
  end
  object WorkingParametersPanel: TPanel
    Left = 0
    Top = 0
    Width = 630
    Height = 520
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 2
    Visible = False
    DesignSize = (
      630
      520)
    object WorkingParametersTitle: TLabel
      Left = 24
      Top = 22
      Width = 550
      Height = 34
      AutoSize = False
      Caption = #24403#21069#24037#20316#21442#25968
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -22
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object WorkingPortStatus: TLabel
      Left = 24
      Top = 132
      Width = 558
      Height = 32
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      Caption = #23454#38469#31471#21475#19982#37197#32622#31471#21475#19981#21516#12290#35831#20197#23454#38469#31471#21475#20026#20934#12290
      Visible = False
      WordWrap = True
    end
    object WorkingPortEdit: TDaisyTextInput
      Left = 24
      Top = 68
      Width = 166
      Height = 64
      Cursor = crIBeam
      TabOrder = 0
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #23454#38469' UDP '#31471#21475
    end
    object ConfiguredPortEdit: TDaisyTextInput
      Left = 206
      Top = 68
      Width = 166
      Height = 64
      Cursor = crIBeam
      TabOrder = 1
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #21551#21160#26102#30340#37197#32622#31471#21475
    end
    object ProcessIdEdit: TDaisyTextInput
      Left = 388
      Top = 68
      Width = 194
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 2
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #36827#31243' PID'
    end
    object DiscoveryServerEdit: TDaisyTextInput
      Left = 24
      Top = 172
      Width = 558
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 3
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #21457#29616#26381#21153#22120#65288'UDP'#65289
    end
    object DirectoryServiceEdit: TDaisyTextInput
      Left = 24
      Top = 240
      Width = 166
      Height = 64
      Cursor = crIBeam
      TabOrder = 4
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #30446#24405#26381#21153
    end
    object RelayServerEdit: TDaisyTextInput
      Left = 206
      Top = 240
      Width = 376
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 5
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #36716#21457#26381#21153
    end
    object WorkingConfigEdit: TDaisyTextInput
      Left = 24
      Top = 308
      Width = 558
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 6
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #24403#21069#37197#32622#25991#20214
    end
    object WorkingVersionEdit: TDaisyTextInput
      Left = 24
      Top = 376
      Width = 166
      Height = 64
      Cursor = crIBeam
      TabOrder = 7
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = #31243#24207#29256#26412
    end
    object WorkingRdpPortEdit: TDaisyTextInput
      Left = 206
      Top = 376
      Width = 376
      Height = 64
      Cursor = crIBeam
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 8
      TabStop = True
      Text = ''
      ReadOnly = True
      Legend = 'RDP TCP '#37197#32622#31471#21475
    end
  end
  object AvatarDialog: TOpenDialog
    Filter = #22836#20687#22270#29255'|*.jpg;*.jpeg;*.png;*.bmp'
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
  end
end
