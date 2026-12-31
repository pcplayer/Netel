object NetelGrantScope: TNetelGrantScope
  Width = 248
  Height = 30
  object PublicOption: TDaisyRadio
    Left = 0
    Top = 0
    Width = 68
    Height = 30
    AutoFit = False
    SizeKind = dzXS
    Caption = #20844#24320
    Hint = #20219#20309#20154#22343#21487#35775#38382
    ShowHint = True
    TabOrder = 0
    OnChange = OptionChanged
  end
  object FriendsOption: TDaisyRadio
    Left = 70
    Top = 0
    Width = 68
    Height = 30
    AutoFit = False
    SizeKind = dzXS
    Caption = #22909#21451
    Hint = #25152#26377#26377#25928#22909#21451#36134#21495#22343#21487#35775#38382
    ShowHint = True
    TabOrder = 1
    OnChange = OptionChanged
  end
  object GroupsOption: TDaisyRadio
    Left = 140
    Top = 0
    Width = 108
    Height = 30
    AutoFit = False
    SizeKind = dzXS
    Caption = #20998#32452#25480#26435
    Hint = #20165#36873#20013#20998#32452#30340#22909#21451#36134#21495#21487#20197#35775#38382
    ShowHint = True
    TabOrder = 2
    OnChange = OptionChanged
  end
  object Commands: TActionList
  end
end
