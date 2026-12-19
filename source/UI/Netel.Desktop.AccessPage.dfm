object NetelDesktopAccessPage: TNetelDesktopAccessPage
  Width = 620
  Height = 520
  object ScrollArea: TScrollBox
    Left = 0
    Top = 0
    Width = 620
    Height = 520
    HorzScrollBar.Visible = False
    VertScrollBar.Tracking = True
    Align = alClient
    BorderStyle = bsNone
    TabOrder = 0
    OnResize = ArrangeViewport
    object IntroLabel: TLabel
      Left = 18
      Top = 12
      Width = 584
      Height = 38
      AutoSize = False
      WordWrap = True
      Caption = #21516#23631#19982#32#87#105#110#100#111#119#115#32#82#68#80#32#20998#21035#25480#26435#12290#82#68#80#32#35201#20813#30830#35748#65292#35831#21333#29420#21246#36873#21518#20445#23384#12290
    end
    object CandidateSelect: TDaisySelect
      Left = 18
      Top = 59
      Width = 430
      Height = 36
      Placeholder = #36873#25321#24050#35748#35777#22909#21451
      TabOrder = 0
      OnChange = UpdateEditor
    end
    object AddButton: TDaisyButton
      Left = 464
      Top = 59
      Width = 137
      Height = 36
      Caption = ''
      Action = AddAction
      ParentShowHint = False
      ShowHint = True
      TabOrder = 1
    end
    object GrantList: TListView
      Left = 18
      Top = 110
      Width = 583
      Height = 154
      Columns = <
        item
          Caption = #22909#21451
          Width = 142
        end
        item
          Caption = #33258#21160#35775#38382
          Width = 92
        end
        item
          Caption = 'H.264 / JPEG'
          Width = 112
        end
        item
          Caption = #82#68#80#32#20813#30830#35748
          Width = 88
        end>
      HideSelection = False
      ReadOnly = True
      RowSelect = True
      TabOrder = 2
      ViewStyle = vsReport
      OnSelectItem = SelectGrant
    end
    object AllowAutomatic: TDaisyCheckBox
      Left = 18
      Top = 277
      Width = 190
      Height = 28
      AutoFit = False
      Caption = #21551#29992#26080#20154#20540#23432
      TabOrder = 3
    end
    object AllowRdp: TDaisyCheckBox
      Left = 222
      Top = 277
      Width = 246
      Height = 28
      AutoFit = False
      Caption = #87#105#110#100#111#119#115#32#82#68#80#32#20813#30830#35748
      TabOrder = 4
    end
    object ScreenSelect: TDaisySelect
      Left = 18
      Top = 317
      Width = 204
      Height = 56
      Legend = 'H.264 / JPEG'
      Items.Strings = (
        #19981#20801#35768#21516#23631
        #20165#35266#30475
        #35266#30475#21644#25511#21046)
      OnChange = UpdateEditor
      TabOrder = 5
    end
    object DisplayEdit: TDaisyTextInput
      Left = 236
      Top = 317
      Width = 212
      Height = 56
      Legend = #25480#26435#30340#26174#31034#22120
      ReadOnly = True
      TabOrder = 6
    end
    object DisplayButton: TDaisyButton
      Left = 464
      Top = 333
      Width = 137
      Height = 38
      Caption = ''
      Action = DisplayAction
      ParentShowHint = False
      ShowHint = True
      TabOrder = 7
    end
    object SaveButton: TDaisyButton
      Left = 18
      Top = 388
      Width = 134
      Height = 36
      Caption = ''
      Action = SaveAction
      ParentShowHint = False
      ShowHint = True
      TabOrder = 8
    end
    object RemoveButton: TDaisyButton
      Left = 166
      Top = 388
      Width = 126
      Height = 36
      Caption = ''
      Action = RemoveAction
      ParentShowHint = False
      ShowHint = True
      TabOrder = 9
    end
    object StatusLabel: TLabel
      Left = 18
      Top = 438
      Width = 583
      Height = 52
      AutoSize = False
      WordWrap = True
    end
  end
  object Actions: TActionList
    object AddAction: TAction
      Caption = #28155#21152#22909#21451
      Hint = #23558#36873#20013#30340#24050#35748#35777#22909#21451#21152#20837#25480#26435#34920
      Enabled = False
      OnExecute = AddActionExecute
    end
    object SaveAction: TAction
      Caption = #20445#23384#26435#38480
      Hint = #20445#23384#27492#22909#21451#30340#26080#20154#20540#23432#26435#38480#24182#31435#21363#29983#25928
      Enabled = False
      OnExecute = SaveActionExecute
    end
    object RemoveAction: TAction
      Caption = #31227#38500#22909#21451#25480#26435
      Hint = #31227#38500#27492#22909#21451#30340#33258#21160#25480#26435#24182#32467#26463#30456#20851#35775#38382
      Enabled = False
      OnExecute = RemoveActionExecute
    end
    object DisplayAction: TAction
      Caption = #36873#25321#26174#31034#22120
      Hint = #25351#23450#21516#23631#35266#30475#25110#25511#21046#26102#20801#35768#35775#38382#30340#26174#31034#22120
      Enabled = False
      OnExecute = DisplayActionExecute
    end
  end
end
