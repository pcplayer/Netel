object NetelSettingsPage: TNetelSettingsPage
  Width = 630
  Height = 520
  object ProfilePanel: TPanel
    Align = alClient
    BevelOuter = bvNone
    ParentBackground = False
    Color = clWhite
    object ProfileTitle: TLabel
      Left = 24
      Top = 22
      Width = 550
      Height = 34
      AutoSize = False
      Caption = #20010#20154#36164#26009
      Font.Height = -22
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
    object AvatarButton: TDaisyButton
      Left = 104
      Top = 69
      Width = 118
      Height = 34
      Caption = #26356#25442#22836#20687#8230
      Style = dsSoft
      OnClick = ChangeAvatar
      TabOrder = 0
    end
    object AvatarStatus: TLabel
      Left = 104
      Top = 111
      Width = 478
      Height = 23
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      EllipsisPosition = epEndEllipsis
    end
    object NameEdit: TDaisyTextInput
      Left = 24
      Top = 150
      Width = 558
      Height = 58
      Anchors = [akLeft, akTop, akRight]
      Legend = #21517#23383
      TabOrder = 1
    end
    object SloganEdit: TDaisyTextInput
      Left = 24
      Top = 224
      Width = 558
      Height = 58
      Anchors = [akLeft, akTop, akRight]
      Legend = #20010#24615#31614#21517
      Placeholder = #21487#30041#31354
      TabOrder = 2
    end
    object ProfileSaveButton: TDaisyButton
      Left = 24
      Top = 302
      Width = 118
      Height = 36
      Caption = #20445#23384#36164#26009
      Enabled = False
      OnClick = SaveClick
      TabOrder = 3
      Variant = dvSuccess
    end
    object ProfileStatus: TLabel
      Left = 24
      Top = 351
      Width = 558
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      WordWrap = True
    end
  end
  object ParameterPanel: TPanel
    Align = alClient
    BevelOuter = bvNone
    Visible = False
    object PathLabel: TLabel
      Align = alTop
      AutoSize = False
      Height = 32
      Layout = tlCenter
      EllipsisPosition = epPathEllipsis
      ShowHint = True
    end
    object StatusLabel: TLabel
      Align = alBottom
      AutoSize = False
      Height = 44
      WordWrap = True
    end
    object SaveButton: TDaisyButton
      Align = alBottom
      Height = 34
      Caption = #20445#23384#21442#25968
      Variant = dvSuccess
      Enabled = False
      OnClick = SaveClick
    end
    object ReloadButton: TDaisyButton
      Align = alBottom
      Height = 34
      Caption = #21462#28040#32534#36753#24182#37325#26032#21152#36733
      Style = dsSoft
      OnClick = ReloadClick
    end
    object Parameters: TValueListEditor
      Align = alClient
      DefaultColWidth = 235
      TitleCaptions.Strings = (
        #21442#25968
        #20540)
      TabOrder = 0
    end
  end
  object WorkingParametersPanel: TPanel
    Width = 630
    Height = 520
    Align = alClient
    BevelOuter = bvNone
    ParentBackground = False
    Color = clWhite
    TabOrder = 2
    Visible = False
    object WorkingParametersTitle: TLabel
      Left = 24
      Top = 22
      Width = 550
      Height = 34
      AutoSize = False
      Caption = #24403#21069#24037#20316#21442#25968
      Font.Height = -22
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
      WordWrap = True
      Caption = #23454#38469#31471#21475#19982#37197#32622#31471#21475#19981#21516#12290#35831#20197#23454#38469#31471#21475#20026#20934#12290
      Visible = False
    end
    object WorkingPortEdit: TDaisyTextInput
      Left = 24
      Top = 68
      Width = 166
      Height = 56
      Legend = #23454#38469#32#85#68#80#32#31471#21475
      ReadOnly = True
      TabOrder = 0
    end
    object ConfiguredPortEdit: TDaisyTextInput
      Left = 206
      Top = 68
      Width = 166
      Height = 56
      Legend = #21551#21160#26102#30340#37197#32622#31471#21475
      ReadOnly = True
      TabOrder = 1
    end
    object ProcessIdEdit: TDaisyTextInput
      Left = 388
      Top = 68
      Width = 194
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      Legend = #36827#31243#32#80#73#68
      ReadOnly = True
      TabOrder = 2
    end
    object DiscoveryServerEdit: TDaisyTextInput
      Left = 24
      Top = 172
      Width = 558
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      Legend = #21457#29616#26381#21153#22120#65288#85#68#80#65289
      ReadOnly = True
      TabOrder = 3
    end
    object DirectoryServiceEdit: TDaisyTextInput
      Left = 24
      Top = 240
      Width = 166
      Height = 56
      Legend = #30446#24405#26381#21153
      ReadOnly = True
      TabOrder = 4
    end
    object RelayServerEdit: TDaisyTextInput
      Left = 206
      Top = 240
      Width = 376
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      Legend = #36716#21457#26381#21153
      ReadOnly = True
      TabOrder = 5
    end
    object WorkingConfigEdit: TDaisyTextInput
      Left = 24
      Top = 308
      Width = 558
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      Legend = #24403#21069#37197#32622#25991#20214
      ReadOnly = True
      TabOrder = 6
    end
    object WorkingVersionEdit: TDaisyTextInput
      Left = 24
      Top = 376
      Width = 166
      Height = 56
      Legend = #31243#24207#29256#26412
      ReadOnly = True
      TabOrder = 7
    end
    object WorkingRdpPortEdit: TDaisyTextInput
      Left = 206
      Top = 376
      Width = 376
      Height = 56
      Anchors = [akLeft, akTop, akRight]
      Legend = #82#68#80#32#84#67#80#32#37197#32622#31471#21475
      ReadOnly = True
      TabOrder = 8
    end
  end
  object AvatarDialog: TOpenDialog
    Filter = #22836#20687#22270#29255 + '|*.jpg;*.jpeg;*.png;*.bmp'
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
  end
end
