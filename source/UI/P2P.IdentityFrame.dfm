object IdentityFrame: TIdentityFrame
  Left = 0
  Top = 0
  Width = 612
  Height = 262
  object IdentityLabel: TLabel
    Left = 20
    Top = 220
    Width = 570
    Height = 36
    AutoSize = False
    WordWrap = True
  end
  object GuidEdit: TDaisyTextInput
    Left = 20
    Top = 16
    Width = 570
    Height = 36
    Placeholder = 'Peer GUID'
    ReadOnly = True
    TabOrder = 0
  end
  object NameEdit: TDaisyTextInput
    Left = 20
    Top = 60
    Width = 570
    Height = 36
    Placeholder = #24403#21069#21517#31216
    ReadOnly = True
    TabOrder = 1
  end
  object FingerprintEdit: TDaisyTextInput
    Left = 20
    Top = 104
    Width = 570
    Height = 36
    Placeholder = #20844#38053#25351#32441
    ReadOnly = True
    TabOrder = 2
  end
  object GenerateButton: TDaisyButton
    Left = 20
    Top = 166
    Width = 152
    Height = 38
    Action = GenerateAction
    TabOrder = 3
  end
  object ExportButton: TDaisyButton
    Left = 182
    Top = 166
    Width = 152
    Height = 38
    Action = ExportAction
    TabOrder = 4
  end
  object ImportButton: TDaisyButton
    Left = 344
    Top = 166
    Width = 176
    Height = 38
    Action = ImportAction
    TabOrder = 5
  end
  object IdentityActions: TActionList
    Left = 544
    Top = 154
    object GenerateAction: TAction
      Caption = #29983#25104#23494#38053
      Enabled = False
      OnExecute = GenerateKey
    end
    object ExportAction: TAction
      Caption = #23548#20986#20844#38053#8230
      Enabled = False
      OnExecute = ExportKey
    end
    object ImportAction: TAction
      Caption = #23548#20837#23545#26041#20844#38053#8230
      Enabled = False
      OnExecute = ImportKey
    end
  end
  object OpenKey: TOpenDialog
    DefaultExt = 'p2pkey'
    Filter = #80#101#101#114#32#20844#38053#25991#20214 + '|*.p2pkey'
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
    Left = 568
    Top = 128
  end
  object SaveKey: TSaveDialog
    DefaultExt = 'p2pkey'
    Filter = #80#101#101#114#32#20844#38053#25991#20214 + '|*.p2pkey'
    Options = [ofOverwritePrompt, ofHideReadOnly, ofPathMustExist, ofEnableSizing]
    Left = 568
    Top = 160
  end
end
