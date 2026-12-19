object FriendRequestsFrame: TFriendRequestsFrame
  Width = 600
  Height = 420
  object Actions: TPanel
    Align = alBottom
    Top = 380
    Height = 40
    BevelOuter = bvNone
    object AcceptButton: TDaisyButton
      Action = AcceptAction
      Left = 8
      Top = 6
      Width = 88
      Height = 28
      Caption = #36890#36807
      Style = dsSoft
    end
    object RejectButton: TDaisyButton
      Action = RejectAction
      Left = 104
      Top = 6
      Width = 88
      Height = 28
      Caption = #25298#32477
      Style = dsSoft
    end
  end
  object RequestsList: TDaisyTable
    Align = alClient
    AutoHeight = False
    Bordered = False
    CornerRadius = 0
    ShadowSize = 0
    HoverRows = True
    PinRows = True
    SizeKind = dzMD
    TabStop = True
    Columns = <
      item
        Caption = #26041#21521
        Width = 72
      end
      item
        Caption = #32852#31995#20154
        Width = 134
      end
      item
        Caption = #29366#24577
        Width = 88
      end
      item
        Caption = #39564#35777#28040#24687
      end>
    Rows = <>
    OnRowClick = SelectRequest
  end
  object ButtonActions: TActionList
    object AcceptAction: TAction
      Caption = #36890#36807
      Enabled = False
      OnExecute = Decide
    end
    object RejectAction: TAction
      Caption = #25298#32477
      Enabled = False
      OnExecute = Decide
    end
  end
end