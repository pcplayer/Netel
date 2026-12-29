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
  object IdentityTabs: TPageControl
    Left = 0
    Top = 0
    Width = 612
    Height = 262
    Align = alClient
    TabOrder = 0
    ActivePage = PeerTab
    OnChange = IdentityTabsChange
    object PeerTab: TTabSheet
      Caption = 'Peer'
      inline IdentityFrame: TIdentityFrame
        Left = 0
        Top = 0
        Width = 604
        Height = 229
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
    object AccountTab: TTabSheet
      Caption = #25105#30340#36134#21495
      inline AccountFrame: TNetelAccountFrame
        Left = 0
        Top = 0
        Width = 604
        Height = 229
        Align = alClient
        TabOrder = 0
      end
    end
  end
end
