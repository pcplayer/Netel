object NetelVoiceDialog: TNetelVoiceDialog
  BorderStyle = bsDialog
  Caption = #35821#38899#36890#35805
  ClientHeight = 204
  ClientWidth = 384
  Color = clWhite
  Font.Name = 'Microsoft YaHei UI'
  Font.Height = -14
  Position = poScreenCenter
  ShowHint = True
  OnCloseQuery = Closing
  object PeerLabel: TLabel
    Left = 24
    Top = 22
    Width = 336
    Height = 32
    AutoSize = False
    Alignment = taCenter
    ShowAccelChar = False
    Font.Name = 'Microsoft YaHei UI'
    Font.Height = -19
    Font.Style = [fsBold]
    ParentFont = False
    EllipsisPosition = epEndEllipsis
  end
  object StateLabel: TLabel
    Left = 24
    Top = 60
    Width = 336
    Height = 68
    AutoSize = False
    Alignment = taCenter
    WordWrap = True
    ShowAccelChar = False
  end
  object AudioLabel: TLabel
    Left = 24
    Top = 90
    Width = 336
    Height = 48
    AutoSize = False
    Alignment = taCenter
    Visible = False
  end
  object EchoLabel: TLabel
    Left = 32
    Top = 151
    Width = 184
    Height = 28
    AutoSize = False
    Caption = '回声消除  AEC3'
    Visible = False
  end
  object EchoButton: TDaisyButton
    Left = 230
    Top = 144
    Width = 130
    Height = 36
    Caption = ''
    Action = EchoAction
    ShowHint = True
    Style = dsSoft
    TabOrder = 2
  end
  object NoiseLabel: TLabel
    Left = 32
    Top = 195
    Width = 184
    Height = 28
    AutoSize = False
    Caption = '噪声抑制  NS'
    Visible = False
  end
  object NoiseButton: TDaisyButton
    Left = 230
    Top = 188
    Width = 130
    Height = 36
    Caption = ''
    Action = NoiseAction
    ShowHint = True
    Style = dsSoft
    TabOrder = 3
  end
  object GainLabel: TLabel
    Left = 32
    Top = 239
    Width = 184
    Height = 28
    AutoSize = False
    Caption = '自动增益  AGC'
    Visible = False
  end
  object GainButton: TDaisyButton
    Left = 230
    Top = 232
    Width = 130
    Height = 36
    Caption = ''
    Action = GainAction
    ShowHint = True
    Style = dsSoft
    TabOrder = 4
  end
  object AcceptButton: TDaisyButton
    Left = 24
    Top = 140
    Width = 156
    Height = 40
    Caption = ''
    Action = AcceptAction
    Variant = dvSuccess
    ShowHint = True
    TabOrder = 1
  end
  object EndButton: TDaisyButton
    Left = 204
    Top = 140
    Width = 156
    Height = 40
    Caption = ''
    Action = EndAction
    Variant = dvError
    ShowHint = True
    TabOrder = 0
  end
  object Actions: TActionList
    Left = 8
    Top = 8
    object EchoAction: TAction
      Caption = #20999#25442
      Hint = #20999#25442#26412#26426#22238#22768#28040#38500
      Visible = False
      OnExecute = EchoExecute
    end
    object NoiseAction: TAction
      Caption = #20999#25442
      Hint = #20999#25442#26412#26426#22122#22768#25233#21046
      Visible = False
      OnExecute = NoiseExecute
    end
    object GainAction: TAction
      Caption = #20999#25442
      Hint = #20999#25442#26412#26426#33258#21160#22686#30410
      Visible = False
      OnExecute = GainExecute
    end
    object AcceptAction: TAction
      Caption = #25509#21548
      Hint = #25509#21548#24182#25171#24320#40614#20811#39118
      OnExecute = AcceptExecute
    end
    object EndAction: TAction
      Caption = #25346#26029
      Hint = #32467#26463#24403#21069#35821#38899#36890#35805
      OnExecute = EndExecute
    end
  end
end
