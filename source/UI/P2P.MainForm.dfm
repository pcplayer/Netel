object P2PMainForm: TP2PMainForm
  ClientWidth = 1000
  ClientHeight = 650
  Constraints.MinWidth = 760
  Constraints.MinHeight = 470
  Caption = 'Delphi P2P'
  Position = poScreenCenter
  Font.Name = 'Microsoft YaHei UI'
  Font.Height = -13
  Menu = MainMenu
  object NavigationBar: TDaisyDock
    Align = alLeft
    Width = 84
    TabOrder = 0
    TabStop = True
    Placement = ddpLeft
    DirectionFlow = difTopToBottom
    Spacing = dspNormal
    ShowExpandCollapse = False
    AutoThickness = False
    Items = <
      item
        Caption = #28040#24687
        Icon.SVG.Strings = (
          '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round">'
          '<path d="M4 5h16v11H9l-5 4zM8 9h8m-8 3h5"/></svg>')
      end
      item
        Caption = #32852#31995#20154
        Icon.SVG.Strings = (
          '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round">'
          '<circle cx="12" cy="8" r="3"/><path d="M5 20v-1a7 7 0 0 1 14 0v1"/></svg>')
      end
      item
        Caption = #25991#20214
        Icon.SVG.Strings = (
          '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round">'
          '<path d="M3 6h7l2 2h9v11H3z"/></svg>')
      end>
    OnItemClick = Navigate
  end
  inline ConversationSidebar: TConversationSidebar
    Left = 84
    Width = 300
    Height = 650
    Align = alLeft
    TabOrder = 1
  end
  object ConversationSplitter: TSplitter
    Left = 384
    Width = 4
    Align = alLeft
    MinSize = 295
  end
  object ConversationPanel: TPanel
    Align = alClient
    BevelOuter = bvNone
    object FStatus: TLabel
      Top = 622
      Align = alBottom
      AutoSize = False
      Height = 28
      Layout = tlCenter
      Caption = #25353#37197#32622#36830#25509#23616#22495#32593#32852#31995#20154
    end
    object EmptyConversation: TLabel
      Align = alClient
      Alignment = taCenter
      Layout = tlCenter
      Caption = #36873#25321#19968#20010#20250#35805#24320#22987#32842#22825
    end
  end
  object MenuActions: TActionList
    Left = 24
    Top = 208
    object ShowMessagesAction: TAction
      Caption = #20250#35805#21015#34920
      OnExecute = ShowMessages
    end
    object ShowBoardAction: TAction
      Caption = #30011#26495
      Enabled = False
      OnExecute = ShowBoard
    end
    object ChatSecurityAction: TAction
      Caption = #20999#25442#20026#26126#25991#8230
      Enabled = False
      OnExecute = ToggleChatSecurity
    end
    object NewGroupAction: TAction
      Caption = #26032#24314#32676#32842
      OnExecute = NewGroup
    end
    object ShowContactsAction: TAction
      Caption = #32852#31995#20154#21015#34920
      OnExecute = ShowContacts
    end
    object AddFriendAction: TAction
      Caption = #28155#21152#22909#21451#8230
      OnExecute = AddFriend
    end
    object ShowIdentityAction: TAction
      Caption = #25105#30340#36523#20221#8230
      OnExecute = ShowIdentity
    end
    object ShowFriendRequestsAction: TAction
      Caption = #26032#30340#22909#21451
      OnExecute = ShowFriendRequests
    end
    object SendChatFileAction: TAction
      Caption = #21457#36865#25991#20214#8230
      Enabled = False
      OnExecute = SendChatFile
    end
    object ShowFileTransfersAction: TAction
      Caption = #25991#20214#20256#36755
      OnExecute = ShowFileTransfers
    end
    object ShowStableStatsAction: TAction
      Caption = #83#116#97#98#108#101#32#32479#35745
      OnExecute = ShowStableStats
    end
    object ShowPeerDatabaseAction: TAction
      Caption = #80#101#101#114#32#25968#25454#24211
      OnExecute = ShowPeerDatabase
    end
    object ShowBlogAction: TAction
      Caption = 'P2P Blog'
      OnExecute = ShowBlog
    end
    object ShowSharedFilesAction: TAction
      Caption = #20849#20139#25991#20214
      OnExecute = ShowSharedFiles
    end
  end
  object MainMenu: TMainMenu
    Left = 24
    Top = 152
    object ConversationMenu: TMenuItem
      Caption = #20250#35805
      object MessagesMenu: TMenuItem
        Action = ShowMessagesAction
      end
      object GroupMenu: TMenuItem
        Action = NewGroupAction
      end
      object BoardMenu: TMenuItem
        Action = ShowBoardAction
      end
      object ChatSecurityMenu: TMenuItem
        Action = ChatSecurityAction
      end
    end
    object ContactsMenu: TMenuItem
      Caption = #32852#31995#20154
      object ContactListMenu: TMenuItem
        Action = ShowContactsAction
      end
      object AddFriendMenu: TMenuItem
        Action = AddFriendAction
      end
      object IdentityMenu: TMenuItem
        Action = ShowIdentityAction
      end
      object FriendRequestsMenu: TMenuItem
        Action = ShowFriendRequestsAction
      end
    end
    object FilesMenu: TMenuItem
      Caption = #25991#20214
      object SendFileMenu: TMenuItem
        Action = SendChatFileAction
      end
      object FileTransfersMenu: TMenuItem
        Action = ShowFileTransfersAction
      end
      object SharedFilesMenu: TMenuItem
        Action = ShowSharedFilesAction
      end
    end
    object BlogMenu: TMenuItem
      Caption = 'Blog'
      object OpenBlogMenu: TMenuItem
        Action = ShowBlogAction
      end
    end
    object MonitoringMenu: TMenuItem
      Caption = #36816#34892#30417#25511
      object StableStatsMenu: TMenuItem
        Action = ShowStableStatsAction
      end
    end
    object ToolsMenu: TMenuItem
      Caption = #24037#20855
      object PeerDatabaseMenu: TMenuItem
        Action = ShowPeerDatabaseAction
      end
    end
  end
end
