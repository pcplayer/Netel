object NetelModuleMenu: TNetelModuleMenu
  Width = 298
  Height = 540
  ParentBackground = False
  Color = 16250871
  object FirstButton: TDaisyButton
    Tag = 0
    Left = 10
    Top = 10
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = #25991#20214#20256#36755
    Style = dsSoft
    OnClick = Choose
  end
  object SecondButton: TDaisyButton
    Tag = 1
    Left = 10
    Top = 54
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = #26412#26426#20849#20139
    Style = dsSoft
    OnClick = Choose
  end
  object ThirdButton: TDaisyButton
    Tag = 2
    Left = 10
    Top = 98
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = #36828#31471#20849#20139
    Style = dsSoft
    OnClick = Choose
  end
  object PopupButton: TDaisyButton
    Tag = -1
    Left = 10
    Top = 146
    Width = 278
    Height = 38
    Anchors = [akLeft, akTop, akRight]
    Caption = #22312#29420#31435#31383#21475#26597#30475
    Style = dsSoft
  end
end
