object NetelDesktopDisplayDialog: TNetelDesktopDisplayDialog
  BorderStyle = bsDialog
  Caption = #36873#25321#26174#31034#22120
  ClientHeight = 428
  ClientWidth = 572
  Font.Name = 'Microsoft YaHei UI'
  Font.Height = -14
  Position = poOwnerFormCenter
  object Prompt: TLabel
    Left = 16
    Top = 12
    Width = 540
    Height = 54
    AutoSize = False
    WordWrap = True
  end
  object DisplaySelect: TDaisySelect
    Left = 16
    Top = 70
    Width = 540
    Height = 36
    AutoFit = False
    TabOrder = 0
    OnChange = SelectDisplay
  end
  object Preview: TPaintBox
    Left = 16
    Top = 116
    Width = 540
    Height = 255
    OnPaint = PaintPreview
  end
  object ConfirmButton: TDaisyButton
    Left = 352
    Top = 384
    Width = 96
    Height = 32
    Caption = #30830#35748
    TabOrder = 1
    OnClick = ConfirmDisplay
  end
  object CancelButton: TDaisyButton
    Left = 460
    Top = 384
    Width = 96
    Height = 32
    Caption = #21462#28040
    TabOrder = 2
    OnClick = CancelDisplay
  end
end
