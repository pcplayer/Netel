object NetelBlogMenu: TNetelBlogMenu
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
    Caption = #26412#26426#20889#20316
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
    Caption = #36828#31471#38405#35835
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
    Caption = #35746#38405#32773#31649#29702
    Style = dsSoft
    OnClick = Choose
  end
end
