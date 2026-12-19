object NetelPeerSpeedFrame: TNetelPeerSpeedFrame
  Width = 380
  Height = 154
  Color = clWhite
  ParentBackground = False
  object SpeedGauge: TNetelSpeedGauge
    Left = 0
    Top = 0
    Width = 144
    Height = 154
    Align = alLeft
    Action = SpeedAction
    Cursor = crHandPoint
    DisplayText = #27979#36895
    Max = 125.000000000000000000
    ShowHint = True
    TabOrder = 0
    TabStop = True
    Thickness = 9
    Variant = dvPrimary
  end
  object StatusLabel: TDaisyLabel
    Left = 144
    Top = 0
    Width = 236
    Height = 154
    Align = alClient
    AutoFit = False
    Caption = ''
    ContentPadding = 12
    VerticalAlignment = taCenter
    WordWrap = True
  end
  object SpeedAnimationTimer: TTimer
    Enabled = False
    Interval = 30
    OnTimer = SpeedAnimationTimerTimer
    Left = 208
    Top = 8
  end
  object SpeedActions: TActionList
    Left = 160
    Top = 8
    object SpeedAction: TAction
      Caption = #28857#20987#27979#19978#34892
      Enabled = False
      Hint = #36890#36807#24403#21069' Stable '#38142#36335#27979#19978#34892#36895#29575
      OnExecute = SpeedActionExecute
    end
  end
end.
