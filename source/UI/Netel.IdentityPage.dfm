object NetelIdentityPage: TNetelIdentityPage
  Left = 0
  Top = 0
  Height = 262
  Width = 612
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -15
  Font.Name = 'Segoe UI'
  Font.Style = []
  inline IdentityFrame: TIdentityFrame
    Left = 0
    Top = 0
    Width = 612
    Height = 262
    Align = alClient
    TabOrder = 0
    inherited GenerateButton: TDaisyButton
      Caption = #29983#25104#23494#38053
    end
    inherited ExportButton: TDaisyButton
      Caption = #23548#20986#20844#38053#8230
    end
    inherited ImportButton: TDaisyButton
      Caption = #23548#20837#23545#26041#20844#38053#8230
    end
  end
end
