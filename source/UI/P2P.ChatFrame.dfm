object ChatFrame: TChatFrame
  Width = 610
  Height = 650
  object HeaderPanel: TPanel
    Align = alTop
    Height = 32
    BevelOuter = bvNone
    object RenameButton: TDaisyButton
      Action = RenameAction
      Align = alRight
      Width = 104
      ContentPadding = 8
      Caption = #32534#36753#26631#39064
      Style = dsSoft
    end
    object VoiceButton: TDaisyButton
      Left = 390
      Align = alRight
      Width = 116
      Caption = ''
      Action = VoiceAction
      ContentPadding = 8
      ShowHint = True
      Style = dsSoft
      Visible = False
      OnMouseDown = VoiceMouseDown
      OnMouseUp = VoiceMouseUp
    end
    object GroupVoiceButton: TDaisyButton
      Left = 274
      Align = alRight
      Width = 116
      ContentPadding = 8
      Caption = ''
      ShowHint = True
      Style = dsSoft
      Visible = False
    end
    object GroupMembersButton: TDaisyButton
      Left = 170
      Align = alRight
      Width = 104
      ContentPadding = 8
      Caption = #25104#21592
      Style = dsSoft
      Visible = False
      OnClick = ToggleGroupMembers
    end
    object FTitle: TLabel
      Align = alClient
      AutoSize = False
      Layout = tlCenter
      ShowHint = True
      OnClick = ToggleConnection
    end
  end
  object SecurityStrip: TPanel
    Top = 32
    Height = 32
    Align = alTop
    BevelOuter = bvNone
    Visible = False
    object SecurityButton: TDaisyButton
      Align = alLeft
      Width = 158
      Caption = ''
      Action = SecurityAction
      ContentPadding = 6
      ShowHint = True
      Variant = dvNeutral
    end
    object SecurityCounts: TLabel
      Align = alClient
      AutoSize = False
      EllipsisPosition = epEndEllipsis
      Layout = tlCenter
      ShowHint = True
    end
  end
  object ChatPanel: TPanel
    Top = 32
    Align = alClient
    BevelOuter = bvNone
    object ConnectionDetails: TLabel
      Top = 0
      Align = alTop
      Height = 22
      AutoSize = False
      Visible = False
    end
    object ComposerPanel: TPanel
      Top = 602
      Align = alBottom
      Height = 48
      BevelOuter = bvNone
      object FSendButton: TDaisyButton
        Action = SendAction
        Caption = #21457#36865
        AlignWithMargins = True
        Align = alRight
        Width = 90
        Margins.Top = 6
        Margins.Bottom = 6
        Variant = dvPrimary
      end
      object ImageButton: TDaisyButton
        Action = SendImageAction
        Caption = #22270#29255
        Left = 430
        AlignWithMargins = True
        Align = alRight
        Width = 70
        Margins.Top = 6
        Margins.Bottom = 6
      end
      object CaptureButton: TDaisyButton
        Action = CaptureAction
        Caption = #25130#22270
        Left = 350
        AlignWithMargins = True
        Align = alRight
        Width = 70
        Margins.Top = 6
        Margins.Bottom = 6
      end
      object FInput: TDaisyTextInput
        AlignWithMargins = True
        Align = alClient
        Margins.Top = 6
        Margins.Bottom = 6
        AutoFit = False
        Enabled = False
        OnKeyDown = InputKeyDown
        OnKeyPress = InputKey
      end
    end
    object PendingImagePanel: TPanel
      Top = 530
      Height = 72
      Align = alBottom
      BevelOuter = bvNone
      Visible = False
      object PendingThumbnail: TImage
        Left = 8
        Top = 4
        Width = 96
        Height = 64
        Center = True
        Proportional = True
        Stretch = True
      end
      object RemoveImageButton: TDaisyButton
        Left = 112
        Top = 20
        Width = 96
        Height = 32
        Action = RemoveImageAction
        Caption = #31227#38500#22270#29255
      end
    end
    object HistoryScroll: TScrollBar
      Align = alRight
      Width = 18
      Kind = sbVertical
      Max = 0
      OnChange = ScrollHistory
    end
    object HistoryPanel: TPanel
      Align = alClient
      BevelOuter = bvNone
      ParentBackground = False
      Color = clWindow
      OnResize = ResizeHistory
    end
  end
  object GroupMembersTable: TDaisyTable
    Top = 32
    Align = alClient
    Visible = False
    AutoHeight = False
    Bordered = False
    CornerRadius = 0
    ShadowSize = 0
    PinRows = True
    SizeKind = dzSM
    Columns = <
      item
        Caption = #22995#21517
        Width = 116
      end
      item
        Caption = 'GUID'
        Width = 305
      end
      item
        Caption = #22312#32447#29366#24577
        Width = 88
      end>
  end
  object SecurityDetails: TDaisyTextArea
    Left = 0
    Top = 64
    Width = 420
    Height = 256
    Visible = False
    ReadOnly = True
  end
  object SecurityToast: TDaisyToast
    Left = 0
    Top = 64
    Width = 610
    Height = 112
    Anchors = [akLeft, akTop, akRight]
    VerticalPlacement = tvTop
    MaxMessages = 1
    Visible = False
  end
  object SecurityEvents: TApplicationEvents
  end
  object ImageDialog: TOpenDialog
    Filter = 'JPEG, PNG|*.jpg;*.jpeg;*.png'
    Options = [ofHideReadOnly, ofFileMustExist, ofEnableSizing]
  end
  object VoiceTimer: TTimer
    Enabled = False
    Interval = 25
    OnTimer = VoicePoll
  end
  object ButtonActions: TActionList
    object SecurityAction: TAction
      Caption = #21152#23494#29366#24577
      Hint = #26597#30475#32676#32842#21152#23494#35814#24773
      OnExecute = ToggleSecurity
    end
    object VoiceAction: TAction
      Caption = #25353#20303#35828#35805
      Hint = #25353#20303#24038#38190#24405#38899#65292#22312#25353#38062#20869#26494#24320#21457#36865
      Enabled = False
      OnExecute = ReleaseVoiceAction
    end
    object RenameAction: TAction
      Caption = #32534#36753#26631#39064
      Enabled = False
      OnExecute = Rename
    end
    object SendAction: TAction
      Caption = #21457#36865
      Enabled = False
      OnExecute = Send
    end
    object SendImageAction: TAction
      Caption = #22270#29255
      Enabled = False
      OnExecute = SendImage
    end
    object CaptureAction: TAction
      Caption = #25130#22270
      Enabled = False
      OnExecute = CaptureImage
    end
    object RemoveImageAction: TAction
      Caption = #31227#38500#22270#29255
      OnExecute = RemovePendingImage
    end
  end
end
