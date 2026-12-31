object AccessDialog: TAccessDialog
  BorderStyle = bsDialog
  Caption = #22909#21451#32676#32452
  ClientHeight = 452
  ClientWidth = 576
  Font.Height = -13
  Font.Name = 'Segoe UI'
  Position = poOwnerFormCenter
  PixelsPerInch = 96
  object GroupSelect: TDaisySelect
    Left = 16
    Top = 16
    Width = 228
    Height = 34
    AutoFit = False
    Placeholder = #26242#26080#32676#32452
    OnChange = ChangeGroup
    TabOrder = 0
  end
  object GroupName: TDaisyTextInput
    Left = 256
    Top = 16
    Width = 304
    Height = 34
    Placeholder = #32676#32452#21517#31216
    MaxLength = 60
    TabOrder = 1
  end
  object Tip: TLabel
    Left = 16
    Top = 62
    Caption = #21246#36873#22909#21451#36134#21495#65292#20445#23384#21518#33258#21160#21516#27493#21040#26412#20154#20854#20182#35774#22791#12290
  end
  object Choices: TDaisyTable
    Left = 16
    Top = 90
    Width = 544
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
        Width = 472
      end>
    Rows = <>
  end
  object SaveButton: TDaisyButton
    Left = 346
    Top = 400
    Width = 102
    Height = 34
    ShowHint = True
    Action = SaveAction
    Caption = ''
    TabOrder = 3
  end
  object DeleteButton: TDaisyButton
    Left = 16
    Top = 400
    Width = 102
    Height = 34
    ShowHint = True
    Action = DeleteAction
    Caption = ''
    TabOrder = 4
  end
  object CancelButton: TDaisyButton
    Left = 458
    Top = 400
    Width = 102
    Height = 34
    ShowHint = True
    Action = CancelAction
    Caption = ''
    TabOrder = 5
  end
  object Commands: TActionList
    object SaveAction: TAction
      Caption = #20445#23384#32676#32452
      Hint = #20445#23384#21517#31216#21644#25104#21592#24182#21516#27493
      OnExecute = Confirm
    end
    object DeleteAction: TAction
      Caption = #21024#38500#32676#32452
      Hint = #21024#38500#32676#32452#24182#25764#38144#30456#24212#25480#26435
      OnExecute = Confirm
    end
    object CancelAction: TAction
      Caption = #21462#28040
      Hint = #20851#38381#19988#19981#20445#23384
      ShortCut = 27
      OnExecute = Cancel
    end
  end
end
