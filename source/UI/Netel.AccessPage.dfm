object NetelAccessPage: TNetelAccessPage
  Width = 576
  Height = 484
  object Title: TLabel
    Left = 16
    Top = 14
    Caption = #22909#21451#20998#32452
    Font.Height = -17
    Font.Style = [fsBold]
    ParentFont = False
  end
  object GroupSelect: TDaisySelect
    Left = 16
    Top = 48
    Width = 174
    Height = 34
    AutoFit = False
    Placeholder = #26242#26080#20998#32452
    OnChange = ChangeGroup
    TabOrder = 0
  end
  object GroupName: TDaisyTextInput
    Left = 202
    Top = 48
    Width = 358
    Anchors = [akLeft, akTop, akRight]
    Height = 34
    Placeholder = #20998#32452#21517#31216
    MaxLength = 60
    TabOrder = 1
  end
  object Tip: TLabel
    Left = 16
    Top = 94
    Caption = #21246#36873#22909#21451#36134#21495#65292#20445#23384#21518#33258#21160#21516#27493#21040#26412#20154#20854#20182#35774#22791#12290
  end
  object Choices: TDaisyTable
    Left = 16
    Top = 122
    Width = 544
    Anchors = [akLeft, akTop, akRight, akBottom]
    Height = 294
    AutoHeight = False
    Bordered = True
    SizeKind = dzSM
    ShowHeader = False
    TabOrder = 2
    Columns = <
      item
        Width = 46
        Kind = ckCheckbox
      end
      item
        Width = 0
      end>
    Rows = <>
  end
  object SaveButton: TDaisyButton
    Left = 16
    Top = 432
    Anchors = [akLeft, akBottom]
    Width = 102
    Height = 34
    ShowHint = True
    Action = SaveAction
    Caption = ''
    TabOrder = 3
  end
  object DeleteButton: TDaisyButton
    Left = 128
    Top = 432
    Anchors = [akLeft, akBottom]
    Width = 102
    Height = 34
    ShowHint = True
    Action = DeleteAction
    Caption = ''
    TabOrder = 4
  end
  object RefreshButton: TDaisyButton
    Left = 240
    Top = 432
    Anchors = [akLeft, akBottom]
    Width = 102
    Height = 34
    ShowHint = True
    Action = RefreshAction
    Caption = ''
    TabOrder = 5
  end
  object Commands: TActionList
    object SaveAction: TAction
      Caption = #20445#23384#20998#32452
      Hint = #20445#23384#21517#31216#21644#25104#21592#24182#21516#27493
      OnExecute = Confirm
    end
    object DeleteAction: TAction
      Caption = #21024#38500#20998#32452
      Hint = #21024#38500#20998#32452#24182#25764#38144#30456#24212#25480#26435
      OnExecute = Confirm
    end
    object RefreshAction: TAction
      Caption = #21047#26032
      Hint = #37325#26032#35835#21462#20998#32452#24182#25918#24323#26410#20445#23384#30340#20462#25913
      OnExecute = RefreshGroups
    end
  end
end
