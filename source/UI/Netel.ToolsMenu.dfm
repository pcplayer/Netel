object NetelToolsMenu: TNetelToolsMenu
  Width = 298
  Height = 540
  ParentBackground = False
  Color = 16250871
  object ProfileButton: TDaisyButton
    Tag = 0
    Left = 10
    Top = 10
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = ProfileAction
    ParentShowHint = False
    ShowHint = True
    Style = dsSoft
    TabOrder = 0
  end
  object ParametersButton: TDaisyButton
    Tag = 3
    Left = 10
    Top = 54
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = ParametersAction
    ParentShowHint = False
    ShowHint = True
    Style = dsSoft
    TabOrder = 1
  end
  object WorkingParametersButton: TDaisyButton
    Tag = 4
    Left = 10
    Top = 98
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = WorkingParametersAction
    ParentShowHint = False
    ShowHint = True
    Style = dsSoft
    TabOrder = 2
  end
  object StableButton: TDaisyButton
    Tag = 1
    Left = 10
    Top = 142
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = StableAction
    ParentShowHint = False
    ShowHint = True
    Style = dsSoft
    TabOrder = 3
  end
  object PeerDatabaseButton: TDaisyButton
    Tag = 2
    Left = 10
    Top = 186
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = PeerDatabaseAction
    ParentShowHint = False
    ShowHint = True
    Style = dsSoft
    TabOrder = 4
  end
  object UnattendedButton: TDaisyButton
    Tag = 5
    Left = 10
    Top = 230
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = UnattendedAction
    ParentShowHint = False
    ShowHint = True
    Style = dsSoft
    TabOrder = 5
  end
  object VpnAccessButton: TDaisyButton
    Tag = 6
    Left = 10
    Top = 274
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = ''
    Action = VpnAccessAction
    Style = dsSoft
    TabOrder = 6
  end
  object ToolActions: TActionList
    object VpnAccessAction: TAction
      Tag = 6
      Caption = #86#80#78#32#35775#38382#26435#38480
      OnExecute = ChooseActionExecute
    end
    object ProfileAction: TAction
      Tag = 0
      Caption = #20010#20154#36164#26009
      Hint = #20462#25913#20010#20154#21517#31216#12289#31614#21517#21644#22836#20687
      OnExecute = ChooseActionExecute
    end
    object ParametersAction: TAction
      Tag = 3
      Caption = #31243#24207#21442#25968
      Hint = #26597#30475#25110#20462#25913#32#78#101#116#101#108#32#31243#24207#37197#32622
      OnExecute = ChooseActionExecute
    end
    object WorkingParametersAction: TAction
      Tag = 4
      Caption = #24403#21069#24037#20316#21442#25968
      Hint = #26597#30475#36816#34892#29256#26412#21644#23454#38469#30417#21548#31471#21475
      OnExecute = ChooseActionExecute
    end
    object StableAction: TAction
      Tag = 1
      Caption = #83#116#97#98#108#101#32#32479#35745
      Hint = #26597#30475#32#83#116#97#98#108#101#32#36890#20449#32479#35745
      OnExecute = ChooseActionExecute
    end
    object PeerDatabaseAction: TAction
      Tag = 2
      Caption = #80#101#101#114#32#25968#25454#24211
      Hint = #26597#30475#26412#26426#20445#23384#30340#32#80#101#101#114#32#35760#24405
      OnExecute = ChooseActionExecute
    end
    object UnattendedAction: TAction
      Tag = 5
      Caption = #26080#20154#20540#23432#36828#31243#26700#38754
      Hint = #31649#29702#21487#33258#21160#35775#38382#26412#26426#30340#24050#35748#35777#22909#21451
      OnExecute = ChooseActionExecute
    end
  end
end
