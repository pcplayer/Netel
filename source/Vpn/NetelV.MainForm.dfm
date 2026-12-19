object NetelVMainForm: TNetelVMainForm
  Left = 0
  Top = 0
  Caption = 'NetelV'
  ClientHeight = 336
  ClientWidth = 452
  Color = clBtnFace
  Constraints.MinWidth = 468
  Constraints.MinHeight = 395
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -14
  Font.Name = 'Segoe UI'
  Font.Style = []
  Menu = ServiceMenu
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  PixelsPerInch = 96
  TextHeight = 19
  object ListenPortLabel: TLabel
    Left = 24
    Top = 29
    Width = 84
    Height = 19
    Caption = #85#68#80#32#30417#21548#31471#21475
    FocusControl = ListenPortEdit
  end
  object EndpointLabel: TLabel
    Left = 24
    Top = 163
    Width = 180
    Height = 19
    Caption = #30417#21548#29366#24577#65306#24050#20572#27490
  end
  object TunnelLabel: TLabel
    Left = 24
    Top = 197
    Width = 180
    Height = 19
    Caption = #86#80#78#32#29366#24577#65306#26410#36830#25509
  end
  object ErrorLabel: TLabel
    Left = 24
    Top = 233
    Width = 403
    Height = 72
    Anchors = [akLeft, akTop, akRight]
    AutoSize = False
    Font.Color = clMaroon
    ParentFont = False
    WordWrap = True
  end
  object ListenPortEdit: TEdit
    Left = 118
    Top = 25
    Width = 74
    Height = 27
    MaxLength = 5
    NumbersOnly = True
    TabOrder = 0
  end
  object StartButton: TButton
    Left = 205
    Top = 24
    Width = 98
    Height = 30
    Action = StartAction
    ShowHint = True
    TabOrder = 1
  end
  object StopButton: TButton
    Left = 316
    Top = 24
    Width = 98
    Height = 30
    Action = StopAction
    ShowHint = True
    TabOrder = 2
  end
  object ModeLabel: TLabel
    Left = 24
    Top = 74
    Caption = #86#80#78#32#27169#24335
    FocusControl = ModeCombo
  end
  object ModeCombo: TComboBox
    Left = 118
    Top = 70
    Width = 296
    Height = 27
    Style = csDropDownList
    TabOrder = 3
    OnChange = ModeComboChange
    Items.Strings = (
      #28857#23545#28857
      #65#32#35775#38382#23616#22495#32593
      #66#32#20195#29702#23616#22495#32593#32#40#80#114#111#120#121#32#65#82#80#41)
  end
  object ReservedLabel: TLabel
    Left = 24
    Top = 116
    Caption = #65#32#39044#30041#22320#22336
    FocusControl = ReservedEdit
  end
  object ReservedEdit: TEdit
    Left = 118
    Top = 112
    Width = 181
    Height = 27
    ReadOnly = True
    TabStop = False
    TabOrder = 4
    TextHint = #30001#32#78#101#116#101#108#32#33258#21160#22635#20889
  end
  object PrefixLabel: TLabel
    Left = 311
    Top = 116
    Caption = #21069#32512#32#47
    FocusControl = PrefixEdit
  end
  object PrefixEdit: TEdit
    Left = 363
    Top = 112
    Width = 51
    Height = 27
    MaxLength = 2
    NumbersOnly = True
    TabOrder = 5
    Text = '24'
  end
  object ServiceActions: TActionList
    Left = 342
    Top = 94
    object ServiceMenuAction: TAction
      Caption = #30417#21548
      Hint = #26412#26426#32#85#68#80#32#30417#21548#25805#20316
    end
    object StartAction: TAction
      Caption = #21551#21160#30417#21548
      Hint = #22312#25351#23450#30340#26412#26426#32#85#68#80#32#31471#21475#19978#21551#21160#30417#21548
      OnExecute = StartActionExecute
    end
    object StopAction: TAction
      Caption = #20572#27490#30417#21548
      Enabled = False
      Hint = #20851#38381#26412#26426#32#85#68#80#32#30417#21548#24182#32467#26463#26412#36718#32#86#80#78#32#38567#36947
      OnExecute = StopActionExecute
    end
  end
  object ServiceMenu: TMainMenu
    Left = 284
    Top = 94
    object ServiceMenuItem: TMenuItem
      Action = ServiceMenuAction
      object StartMenuItem: TMenuItem
        Action = StartAction
      end
      object StopMenuItem: TMenuItem
        Action = StopAction
      end
    end
  end
  object RefreshTimer: TTimer
    Enabled = False
    Interval = 150
    OnTimer = RefreshTimerTimer
    Left = 399
    Top = 94
  end
end
