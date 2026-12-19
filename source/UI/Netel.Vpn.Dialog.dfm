object NetelVpnDialog: TNetelVpnDialog
  BorderStyle = bsDialog
  Caption = #86#80#78#32#21442#25968#35774#32622
  ClientHeight = 368
  ClientWidth = 468
  Font.Name = 'Microsoft YaHei UI'
  Font.Height = -14
  Position = poOwnerFormCenter
  object PeerLabel: TLabel
    Left = 24
    Top = 20
    Width = 420
    Height = 26
    AutoSize = False
    ShowAccelChar = False
    Font.Height = -17
    Font.Style = [fsBold]
    ParentFont = False
    EllipsisPosition = epEndEllipsis
  end
  object LocalLabel: TLabel
    Left = 24
    Top = 95
    Width = 198
    Height = 26
    AutoSize = False
    ShowAccelChar = False
    Caption = #26412#26426#34394#25311#32#73#80#118#52
  end
  object RemoteLabel: TLabel
    Left = 246
    Top = 95
    Width = 198
    Height = 26
    AutoSize = False
    ShowAccelChar = False
    Caption = #23545#26041#34394#25311#32#73#80#118#52
  end
  object PortLabel: TLabel
    Left = 24
    Top = 178
    Width = 420
    Height = 26
    AutoSize = False
    ShowAccelChar = False
    Caption = #26412#26426#32#78#101#116#101#108#86#32#30417#21548#31471#21475
  end
  object InfoLabel: TLabel
    Left = 24
    Top = 254
    Width = 420
    Height = 52
    AutoSize = False
    ShowAccelChar = False
    WordWrap = True
  end
  object IdentityLabel: TLabel
    Left = 24
    Top = 51
    Width = 420
    Height = 26
    AutoSize = False
    ShowAccelChar = False
    Font.Color = clGrayText
  end
  object LocalEdit: TDaisyTextInput
    Left = 24
    Top = 121
    Width = 198
    Height = 38
    TabOrder = 0
  end
  object RemoteEdit: TDaisyTextInput
    Left = 246
    Top = 121
    Width = 198
    Height = 38
    TabOrder = 1
  end
  object PortEdit: TDaisyTextInput
    Left = 24
    Top = 204
    Width = 420
    Height = 38
    TabOrder = 2
  end
  object ConfirmButton: TDaisyButton
    Left = 222
    Top = 312
    Width = 116
    Height = 36
    Caption = #20445#23384#21442#25968
    TabOrder = 3
    OnClick = ConfirmClick
  end
  object CancelButton: TDaisyButton
    Left = 350
    Top = 312
    Width = 94
    Height = 36
    Caption = #21462#28040
    Style = dsSoft
    TabOrder = 4
    OnClick = CancelClick
  end
end
