object ConversationSidebar: TConversationSidebar
  Width = 300
  Height = 650
  object FContactsPanel: TPanel
    Align = alClient
    BevelOuter = bvNone
    Visible = False
    object ContactHeader: TLabel
      Left = 8
      Top = 8
      Caption = #32852#31995#20154
    end
    object ContactDetails: TLabel
      Left = 8
      Top = 274
      Width = 284
      Height = 60
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      Visible = False
      WordWrap = True
    end
    object FContactList: TListBox
      OnClick = ContactSelected
      OnDblClick = ActionClicked
      Left = 8
      Top = 33
      Width = 284
      Height = 152
    end
    object PrivateButton: TButton
      Action = PrivateAction
      Left = 8
      Top = 193
      Width = 88
      Height = 30
    end
    object NewGroupButton: TButton
      Action = NewGroupAction
      Left = 104
      Top = 193
      Width = 92
      Height = 30
    end
    object FInviteButton: TButton
      Action = InviteAction
      Left = 8
      Top = 228
      Width = 88
      Height = 30
    end
    object FRemoveButton: TButton
      Action = RemoveAction
      Left = 104
      Top = 228
      Width = 92
      Height = 30
    end
    object FLeaveButton: TButton
      Action = LeaveAction
      Left = 204
      Top = 228
      Width = 88
      Height = 30
    end
  end
  object FChatList: TListBox
    OnClick = ChatSelected
    Align = alClient
  end
  object ButtonActions: TActionList
    object PrivateAction: TAction
      Caption = #21457#28040#24687
      OnExecute = ActionClicked
    end
    object NewGroupAction: TAction
      Caption = #21019#24314#32676#32842
      OnExecute = ActionClicked
    end
    object InviteAction: TAction
      Caption = #36992#35831
      OnExecute = ActionClicked
    end
    object RemoveAction: TAction
      Caption = #31227#38500
      OnExecute = ActionClicked
    end
    object LeaveAction: TAction
      Caption = #31163#32676#24182#35299#25955
      OnExecute = ActionClicked
    end
  end
end
