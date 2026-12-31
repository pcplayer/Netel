object NetelContactList: TNetelContactList
  Width = 298
  Height = 540
  ParentBackground = False
  Color = 16250871
  object Toolbar: TPanel
    Align = alTop
    Width = 298
    Height = 151
    BevelOuter = bvNone
    ParentBackground = False
    Color = 16250871
    object AddButton: TDaisyButton
      Left = 8
      Top = 6
      Width = 282
      Height = 31
      Anchors = [akLeft, akTop, akRight]
      Caption = ''
      Action = AddAction
      ShowHint = True
      Style = dsSoft
    end
    object RequestsButton: TDaisyButton
      Tag = 1
      Left = 8
      Top = 41
      Width = 282
      Height = 31
      Anchors = [akLeft, akTop, akRight]
      Caption = ''
      Action = RequestsAction
      ShowHint = True
      Style = dsSoft
    end
    object GroupsButton: TDaisyButton
      Tag = 2
      Left = 8
      Top = 76
      Width = 282
      Height = 31
      Anchors = [akLeft, akTop, akRight]
      Caption = ''
      Action = GroupsAction
      ShowHint = True
      Style = dsSoft
    end
    object IdentityButton: TDaisyButton
      Tag = 3
      Left = 8
      Top = 111
      Width = 282
      Height = 31
      Anchors = [akLeft, akTop, akRight]
      Caption = ''
      Action = IdentityAction
      ShowHint = True
      Style = dsSoft
    end
  end
  object Rows: TNetelSidebarRows
    Align = alClient
    Grouped = True
    OnClick = SelectRow
    OnDblClick = OpenRow
    OnContextPopup = OpenFriendMenu
    PopupMenu = FriendMenu
  end
  object ContactActions: TActionList
    object AddPeerAction: TAction
      Caption = '添加好友'
      Hint = '向选中的联系人发送好友申请'
    end
    object ImportKeyAction: TAction
      Caption = '导入公钥…'
      Hint = '从文件导入所选联系人的公钥'
    end
    object AddAction: TAction
      Caption = #28155#21152#22909#21451
      Hint = #36755#20837#23545#26041#30340#32#80#101#101#114#32#71#85#73#68#32#24182#21457#36215#22909#21451#30003#35831
      OnExecute = Choose
    end
    object RequestsAction: TAction
      Tag = 1
      Caption = #26032#30340#22909#21451
      Hint = #26597#30475#21644#22788#29702#22909#21451#30003#35831
      OnExecute = Choose
    end
    object GroupsAction: TAction
      Tag = 2
      Caption = #22909#21451#20998#32452
      Hint = #31649#29702#25110#26597#30475#22909#21451#20998#32452#21450#25104#21592
      OnExecute = Choose
    end
    object IdentityAction: TAction
      Tag = 3
      Caption = #25105#30340#36523#20221
      Hint = #26597#30475#26412#26426#36523#20221#21644#23494#38053#20449#24687
      OnExecute = Choose
    end
  end
  object FriendMenu: TPopupMenu
    object AddPeerItem: TMenuItem
      Action = AddPeerAction
    end
    object MessageMenuItem: TMenuItem
      Caption = #21457#28040#24687
    end
    object VoiceMenuItem: TMenuItem
      Caption = #21457#36215#35821#38899
    end
    object SendFileMenuItem: TMenuItem
      Caption = #21457#36865#25991#20214
    end
    object ViewBlogMenuItem: TMenuItem
      Caption = #26597#30475#32#66#76#79#71
    end
    object ViewSharesMenuItem: TMenuItem
      Caption = #26597#30475#20849#20139#25991#20214
    end
    object ShareScreenMenuItem: TMenuItem
      Caption = #21457#36215#23631#24149#20849#20139
    end
    object VpnMenu: TMenuItem
      Caption = 'VPN'
      object VpnConnectItem: TMenuItem
      end
      object VpnDisconnectItem: TMenuItem
      end
      object VpnConfigureItem: TMenuItem
      end
      object VpnStatusItem: TMenuItem
      end
    end
    object ImportKeyItem: TMenuItem
      Action = ImportKeyAction
    end
    object DeleteFriendMenuItem: TMenuItem
      Caption = #21024#38500#22909#21451
    end
  end
end
