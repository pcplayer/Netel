object BoardFrame: TBoardFrame
  Width = 800
  Height = 540
  TabOrder = 0
  object ToolsPanel: TPanel
    Left = 0
    Top = 0
    Width = 800
    Height = 46
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object OperationsButton: TDaisyButton
      Left = 10
      Top = 8
      Width = 120
      Height = 30
      Action = MenuAction
      Caption = #30011#26495#25805#20316#32#9662
      TabOrder = 0
    end
    object CaptureButton: TDaisyButton
      Left = 724
      Top = 8
      Width = 66
      Height = 30
      Anchors = [akTop, akRight]
      Action = CaptureAction
      Caption = #25130#22270
      TabOrder = 3
    end
    object WidthLabel: TLabel
      Left = 146
      Top = 15
      Caption = #32447#23485
      FocusControl = WidthCombo
    end
    object WidthCombo: TDaisySelect
      Left = 182
      Top = 10
      Width = 58
      Height = 23
      TabOrder = 1
      Items.Strings = (
        #49
        #50
        #52
        #56
        #49#54
        #51#50)
      ItemIndex = 1
      SizeKind = dzXS
      AutoFit = False
    end
    object ColorLabel: TLabel
      Left = 255
      Top = 15
      Caption = #39068#33394
      FocusControl = ColorCombo
    end
    object ColorCombo: TDaisySelect
      Left = 292
      Top = 10
      Width = 80
      Height = 23
      TabOrder = 2
      Items.Strings = (
        #40657#33394
        #32418#33394
        #34013#33394
        #32511#33394
        #32043#33394
        #27225#33394
        #26837#33394
        #30333#33394)
      ItemIndex = 0
      SizeKind = dzXS
      AutoFit = False
    end
    object ModeLabel: TLabel
      Left = 378
      Top = 15
      Caption = #30011#31508
    end
  end
  object CanvasScroll: TScrollBox
    Left = 0
    Top = 46
    Width = 800
    Height = 494
    HorzScrollBar.Tracking = True
    VertScrollBar.Tracking = True
    Align = alClient
    TabOrder = 1
    object PaintSurface: TPaintBox
      Left = 0
      Top = 0
      Width = 1600
      Height = 1200
      OnPaint = PaintSurfacePaint
      OnMouseDown = PaintSurfaceMouseDown
      OnMouseMove = PaintSurfaceMouseMove
      OnMouseUp = PaintSurfaceMouseUp
    end
  end
  object BoardActions: TActionList
    Left = 32
    Top = 80
    object MenuAction: TAction
      Caption = #30011#26495#25805#20316#32#9662
      OnExecute = ShowMenu
    end
    object PenAction: TAction
      Caption = #30011#31508
      OnExecute = UsePen
    end
    object SelectAction: TAction
      Caption = #36873#25321#19982#31227#21160
      OnExecute = UseSelection
    end
    object PasteAction: TAction
      Caption = #36148#22270#8230
      OnExecute = PasteImage
    end
    object CaptureAction: TAction
      Caption = #25130#22270
      Enabled = False
      OnExecute = CaptureImage
    end
    object DeleteAction: TAction
      Caption = #21024#38500#25152#36873#22270#20803
      OnExecute = DeleteSelected
    end
    object NewBoardAction: TAction
      Caption = #26032#24314#30011#26495#8230
      Hint = #21019#24314#31354#30333#30011#26495#24182#36890#30693#22312#32447#20250#35805#25104#21592
      Enabled = False
      OnExecute = NewBoard
    end
    object OpenAction: TAction
      Caption = #25171#24320#30011#26495#8230
      OnExecute = OpenBoard
    end
    object SaveAction: TAction
      Caption = #20445#23384#30011#26495#8230
      OnExecute = SaveBoard
    end
  end
  object OperationsMenu: TPopupMenu
    Left = 80
    Top = 80
    object PenItem: TMenuItem
      Action = PenAction
    end
    object SelectItem: TMenuItem
      Action = SelectAction
    end
    object PasteItem: TMenuItem
      Action = PasteAction
    end
    object DeleteItem: TMenuItem
      Action = DeleteAction
    end
    object FileSeparator: TMenuItem
      Caption = '-'
    end
    object NewBoardItem: TMenuItem
      Action = NewBoardAction
    end
    object OpenItem: TMenuItem
      Action = OpenAction
    end
    object SaveItem: TMenuItem
      Action = SaveAction
    end
  end
  object PictureDialog: TOpenDialog
    Filter = #22270#29255#32#40#42#46#106#112#103#59#42#46#106#112#101#103#59#42#46#112#110#103#59#42#46#98#109#112#41#124#42#46#106#112#103#59#42#46#106#112#101#103#59#42#46#112#110#103#59#42#46#98#109#112
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
    Left = 128
    Top = 80
  end
  object BoardOpenDialog: TOpenDialog
    DefaultExt = 'p2pboard'
    Filter = #30011#26495#32#40#42#46#112#50#112#98#111#97#114#100#41#124#42#46#112#50#112#98#111#97#114#100
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
    Left = 176
    Top = 80
  end
  object BoardSaveDialog: TSaveDialog
    DefaultExt = 'p2pboard'
    Filter = #30011#26495#32#40#42#46#112#50#112#98#111#97#114#100#41#124#42#46#112#50#112#98#111#97#114#100
    Options = [ofOverwritePrompt, ofHideReadOnly, ofPathMustExist, ofEnableSizing]
    Left = 224
    Top = 80
  end
end

