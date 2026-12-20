object NetelToolsMenu: TNetelToolsMenu
  Left = 0
  Top = 0
  Width = 298
  Height = 540
  Color = 16250871
  ParentBackground = False
  ParentColor = False
  TabOrder = 0
  DesignSize = (
    298
    540)
  object ProfileButton: TDaisyButton
    Left = 10
    Top = 10
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    ParentShowHint = False
    ShowHint = True
    TabOrder = 0
    TabStop = True
    Style = dsSoft
    Action = ProfileAction
    Caption = #20010#20154#36164#26009
  end
  object ParametersButton: TDaisyButton
    Tag = 3
    Left = 10
    Top = 54
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    ParentShowHint = False
    ShowHint = True
    TabOrder = 1
    TabStop = True
    Style = dsSoft
    Action = ParametersAction
    Caption = #31243#24207#21442#25968
  end
  object WorkingParametersButton: TDaisyButton
    Tag = 4
    Left = 10
    Top = 98
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    ParentShowHint = False
    ShowHint = True
    TabOrder = 2
    TabStop = True
    Style = dsSoft
    Action = WorkingParametersAction
    Caption = #24403#21069#24037#20316#21442#25968
  end
  object StableButton: TDaisyButton
    Tag = 1
    Left = 10
    Top = 142
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    ParentShowHint = False
    ShowHint = True
    TabOrder = 3
    TabStop = True
    Style = dsSoft
    Action = StableAction
    Caption = 'Stable '#32479#35745
  end
  object PeerDatabaseButton: TDaisyButton
    Tag = 2
    Left = 10
    Top = 186
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    ParentShowHint = False
    ShowHint = True
    TabOrder = 4
    TabStop = True
    Style = dsSoft
    Action = PeerDatabaseAction
    Caption = 'Peer '#25968#25454#24211
  end
  object UnattendedButton: TDaisyButton
    Tag = 5
    Left = 10
    Top = 230
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    ParentShowHint = False
    ShowHint = True
    TabOrder = 5
    TabStop = True
    Style = dsSoft
    Action = UnattendedAction
    Caption = #26080#20154#20540#23432#36828#31243#26700#38754
  end
  object VpnAccessButton: TDaisyButton
    Tag = 6
    Left = 10
    Top = 274
    Width = 278
    Height = 38
    Cursor = crHandPoint
    Anchors = [akLeft, akTop, akRight]
    TabOrder = 6
    TabStop = True
    Style = dsSoft
    Action = VpnAccessAction
    Caption = 'VPN '#35775#38382#26435#38480
  end
  object ToolActions: TActionList
    object VpnAccessAction: TAction
      Tag = 6
      Caption = 'VPN '#35775#38382#26435#38480
      OnExecute = ChooseActionExecute
    end
    object ProfileAction: TAction
      Caption = #20010#20154#36164#26009
      Hint = #20462#25913#20010#20154#21517#31216#12289#31614#21517#21644#22836#20687
      OnExecute = ChooseActionExecute
    end
    object ParametersAction: TAction
      Tag = 3
      Caption = #31243#24207#21442#25968
      Hint = #26597#30475#25110#20462#25913' Netel '#31243#24207#37197#32622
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
      Caption = 'Stable '#32479#35745
      Hint = #26597#30475' Stable '#36890#20449#32479#35745
      OnExecute = ChooseActionExecute
    end
    object PeerDatabaseAction: TAction
      Tag = 2
      Caption = 'Peer '#25968#25454#24211
      Hint = #26597#30475#26412#26426#20445#23384#30340' Peer '#35760#24405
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
