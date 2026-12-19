object BlogForm: TBlogForm
  Left = 0
  Top = 0
  Caption = 'P2P Blog'
  ClientHeight = 650
  ClientWidth = 1020
  Constraints.MinWidth = 840
  Constraints.MinHeight = 530
  Font.Charset = DEFAULT_CHARSET
  Font.Height = -15
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poMainFormCenter
  object Navigation: TPanel
    Align = alTop
    Height = 44
    BevelOuter = bvNone
    Color = 16250871
    ParentBackground = False
    object WriterButton: TDaisyButton
      Left = 10
      Top = 6
      Width = 96
      Height = 31
      Action = WriterAction
    end
    object RemoteButton: TDaisyButton
      Left = 112
      Top = 6
      Width = 96
      Height = 31
      Action = RemoteAction
    end
    object SubscribersButton: TDaisyButton
      Left = 214
      Top = 6
      Width = 110
      Height = 31
      Action = SubscribersAction
    end
  end
  object PageHost: TPanel
    Align = alClient
    BevelOuter = bvNone
  end
  object PageActions: TActionList
    object WriterAction: TAction
      Tag = 0
      Caption = #26412#26426#20889#20316
      OnExecute = ChoosePage
    end
    object RemoteAction: TAction
      Tag = 1
      Caption = #36828#31471#27983#35272
      OnExecute = ChoosePage
    end
    object SubscribersAction: TAction
      Tag = 2
      Caption = #35746#38405#32773#31649#29702
      OnExecute = ChoosePage
    end
  end
end
