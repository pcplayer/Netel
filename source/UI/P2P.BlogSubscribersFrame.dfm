object BlogSubscribersFrame: TBlogSubscribersFrame
  Width = 1020
  Height = 581
  object StatusLine: TLabel
    Align = alBottom
    Height = 25
    AutoSize = False
    Layout = tlCenter
  end
  object SubscriberPanel: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 88
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object SubscriberIdLabel: TLabel
      Left = 10
      Top = 13
      Width = 76
      Height = 19
      AutoSize = False
      Caption = 'Peer ID'
    end
    object SubscriberHint: TLabel
      Left = 10
      Top = 49
      Width = 760
      Height = 19
      AutoSize = False
      Caption = #36873#25321#21015#34920#20013#30340#35746#38405#32773#65292#25110#36755#20837' Peer ID '#39044#20808#35774#32622#23631#34109#12290
    end
    object SubscriberId: TDaisyTextInput
      Left = 89
      Top = 8
      Width = 391
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 0
      TabStop = True
      Text = ''
      MaxLength = 38
    end
    object BlockButton: TDaisyButton
      Left = 486
      Top = 6
      Width = 78
      Height = 31
      Cursor = crHandPoint
      TabOrder = 1
      TabStop = True
      Action = BlockAction
      Caption = #23631#34109
    end
    object UnblockButton: TDaisyButton
      Left = 571
      Top = 6
      Width = 94
      Height = 31
      Cursor = crHandPoint
      TabOrder = 2
      TabStop = True
      Action = UnblockAction
      Caption = #35299#38500#23631#34109
    end
    object ReloadSubscribersButton: TDaisyButton
      Left = 671
      Top = 6
      Width = 91
      Height = 31
      Cursor = crHandPoint
      TabOrder = 3
      TabStop = True
      Action = RefreshLocalAction
      Caption = #21047#26032
    end
  end
  object Subscribers: TDaisyTable
    Left = 0
    Top = 88
    Width = 1020
    Height = 493
    Align = alClient
    TabOrder = 1
    AutoHeight = False
    Bordered = True
    CornerRadius = 0
    HoverRows = True
    PinRows = True
    SizeKind = dzSM
    TabStop = True
    Columns = <
      item
        Caption = #80#101#101#114#32#73#68
        Width = 320
      end
      item
        Caption = #35746#38405#29366#24577
        Width = 108
      end
      item
        Caption = #23631#34109#29366#24577
        Width = 108
      end>
    Rows = <>
    OnRowClick = PickSubscriber
  end
  object PageActions: TActionList
    object BlockAction: TAction
      OnExecute = Block
      OnUpdate = UpdateActions
      Caption = #23631#34109
    end
    object UnblockAction: TAction
      OnExecute = Unblock
      OnUpdate = UpdateActions
      Caption = #35299#38500#23631#34109
    end
    object RefreshLocalAction: TAction
      OnExecute = RefreshLocal
      OnUpdate = UpdateActions
      Caption = #21047#26032#26412#26426
    end
  end
end
