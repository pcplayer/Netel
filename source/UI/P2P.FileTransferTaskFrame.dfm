object FileTransferTaskFrame: TFileTransferTaskFrame
  Width = 720
  Height = 91
  PopupMenu = TaskMenu
  object Summary: TLabel
    Left = 8
    Top = 6
    Width = 480
    Height = 17
    AutoSize = False
    Anchors = [akLeft, akTop, akRight]
    EllipsisPosition = epEndEllipsis
    ShowHint = True
  end
  object Progress: TDaisyProgress
    Left = 8
    Top = 26
    Width = 480
    Height = 13
    Anchors = [akLeft, akTop, akRight]
    ThemeKind = dtCupcake
    Variant = dvInfo
    AutoFit = False
    PopupMenu = TaskMenu
    Max = 1000.000000000000000000
  end
  object Details: TLabel
    Left = 8
    Top = 44
    Width = 590
    Height = 17
    AutoSize = False
    Anchors = [akLeft, akTop, akRight]
    EllipsisPosition = epEndEllipsis
    ShowHint = True
  end
  object Timing: TLabel
    Left = 8
    Top = 64
    Width = 704
    Height = 17
    AutoSize = False
    Anchors = [akLeft, akTop, akRight]
    EllipsisPosition = epEndEllipsis
    ShowHint = True
  end
  object AcceptButton: TDaisyButton
    Action = AcceptAction
    Left = 516
    Top = 9
    Width = 88
    Height = 28
    Anchors = [akTop, akRight]
    Caption = #25509#25910#8230
    Style = dsSoft
  end
  object DeclineButton: TDaisyButton
    Action = DeclineAction
    Left = 613
    Top = 9
    Width = 88
    Height = 28
    Anchors = [akTop, akRight]
    Caption = #25298#32477
    Style = dsSoft
  end
  object ButtonActions: TActionList
    object AcceptAction: TAction
      Caption = #25509#25910#8230
      OnExecute = Decide
    end
    object DeclineAction: TAction
      Caption = #25298#32477
      OnExecute = Decide
    end
    object DeleteTaskAction: TAction
      Caption = #21024#38500#20219#21153
      OnExecute = Decide
    end
  end
  object TaskMenu: TPopupMenu
    object DeleteTaskItem: TMenuItem
      Action = DeleteTaskAction
    end
  end
end
