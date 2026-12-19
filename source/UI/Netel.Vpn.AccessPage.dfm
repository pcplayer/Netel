object NetelVpnAccessPage: TNetelVpnAccessPage
  Width = 760
  Height = 530
  Color = clWhite
  ParentBackground = False
  object TitleLabel: TLabel
    Left = 20
    Top = 18
    Font.Height = -20
    Font.Name = 'Microsoft YaHei UI'
    ParentFont = False
    Caption = #86#80#78#32#35775#38382#26435#38480
  end
  object NoteLabel: TLabel
    Left = 20
    Top = 58
    Width = 720
    Height = 54
    Anchors = [akLeft, akTop, akRight]
    AutoSize = False
    WordWrap = True
    Caption = #20801#35768#21518#65292#22909#21451#21487#22312#26412#26426#32#78#101#116#101#108#86#32#30417#21548#26102#20027#21160#24314#31435#32#86#80#78#65292#26080#38656#20877#27425#30830#35748#12290#35831#20808#22312#22909#21451#21491#38190#33756#21333#20013#35774#32622#34394#25311#32#73#80#12290#26029#24320#36830#25509#20250#20445#30041#26435#38480#12290
  end
  object Friends: TListView
    Left = 20
    Top = 118
    Width = 720
    Height = 302
    Anchors = [akLeft, akTop, akRight, akBottom]
    Columns = <
      item
        Caption = #22909#21451
        Width = 180
      end
      item
        Caption = #25509#20837#26435#38480
        Width = 156
      end
      item
        Caption = #22909#21451#32#73#68
        Width = 350
      end>
    ReadOnly = True
    RowSelect = True
    HideSelection = False
    ViewStyle = vsReport
    TabOrder = 0
    OnSelectItem = SelectFriend
  end
  object AllowButton: TDaisyButton
    Left = 20
    Top = 434
    Width = 130
    Height = 36
    Anchors = [akLeft, akBottom]
    Caption = #20801#35768#33258#21160#25509#20837
    Enabled = False
    Style = dsSoft
    TabOrder = 1
    OnClick = Choose
  end
  object RemoveButton: TDaisyButton
    Left = 160
    Top = 434
    Width = 130
    Height = 36
    Anchors = [akLeft, akBottom]
    Caption = #31227#38500#26435#38480
    Enabled = False
    Style = dsSoft
    TabOrder = 2
    OnClick = Choose
  end
  object RefreshButton: TDaisyButton
    Left = 300
    Top = 434
    Width = 130
    Height = 36
    Anchors = [akLeft, akBottom]
    Caption = #21047#26032
    Enabled = True
    Style = dsSoft
    TabOrder = 3
    OnClick = Choose
  end
  object StatusLabel: TLabel
    Left = 20
    Top = 480
    Width = 720
    Height = 42
    AutoSize = False
    WordWrap = True
    Anchors = [akLeft, akRight, akBottom]
  end
end
