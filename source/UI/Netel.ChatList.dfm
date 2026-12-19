object NetelChatList: TNetelChatList
  Width = 298
  Height = 540
  ParentBackground = False
  Color = 16250871
  object Toolbar: TPanel
    Align = alTop
    Width = 298
    Height = 48
    BevelOuter = bvNone
    ParentBackground = False
    Color = 16250871
    object NewGroupButton: TDaisyButton
      Left = 8
      Top = 6
      Width = 282
      Height = 31
      Anchors = [akLeft, akTop, akRight]
      Caption = #26032#24314#32676#32842
      Style = dsSoft
    end
  end
  object Rows: TNetelSidebarRows
    Align = alClient
    OnClick = SelectRow
    OnContextPopup = OpenChatMenu
    PopupMenu = ChatMenu
  end
  object ChatActions: TActionList
    object PinChatAction: TAction
      Caption = #32622#39030
      OnExecute = TogglePin
    end
    object DeleteChatAction: TAction
      Caption = #21024#38500
      OnExecute = DeleteChat
    end
  end
  object ChatMenu: TPopupMenu
    object PinChatItem: TMenuItem
      Action = PinChatAction
    end
    object DeleteChatItem: TMenuItem
      Action = DeleteChatAction
    end
  end
end
