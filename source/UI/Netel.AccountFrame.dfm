object NetelAccountFrame: TNetelAccountFrame
  Left = 0
  Top = 0
  Width = 612
  Height = 340
  object RefreshButton: TDaisyButton
    Left = 16
    Top = 12
    Width = 80
    Height = 32
    Action = RefreshAction
    Caption = ''
    ShowHint = True
    TabOrder = 0
  end
  object RequestButton: TDaisyButton
    Left = 171
    Top = 12
    Width = 144
    Height = 32
    Action = RequestAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 1
  end
  object ApproveButton: TDaisyButton
    Left = 326
    Top = 12
    Width = 144
    Height = 32
    Action = ApproveAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 2
  end
  object JoinButton: TDaisyButton
    Left = 16
    Top = 51
    Width = 144
    Height = 32
    Action = JoinAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 3
  end
  object ConfirmButton: TDaisyButton
    Left = 171
    Top = 51
    Width = 144
    Height = 32
    Action = ConfirmAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 4
  end
  object RenameAccountButton: TDaisyButton
    Left = 106
    Top = 12
    Width = 108
    Height = 32
    Action = RenameAccountAction
    Caption = ''
    ShowHint = True
    TabOrder = 5
  end
  object ExportAccountNameButton: TDaisyButton
    Left = 16
    Top = 90
    Width = 144
    Height = 32
    Action = ExportAccountNameAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 6
  end
  object ImportAccountNameButton: TDaisyButton
    Left = 171
    Top = 90
    Width = 144
    Height = 32
    Action = ImportAccountNameAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 7
  end
  object ChatButton: TDaisyButton
    Left = 224
    Top = 12
    Width = 108
    Height = 32
    Action = ChatAction
    Caption = ''
    ShowHint = True
    TabOrder = 8
  end
  object RevokeButton: TDaisyButton
    Left = 476
    Top = 51
    Width = 120
    Height = 32
    Action = RevokeAction
    Caption = ''
    ShowHint = True
    TabOrder = 10
  end
  object InviteDeviceButton: TDaisyButton
    Left = 342
    Top = 12
    Width = 122
    Height = 32
    Action = InviteDeviceAction
    Caption = ''
    ShowHint = True
    TabOrder = 11
  end
  object AcceptInvitationButton: TDaisyButton
    Left = 481
    Top = 51
    Width = 115
    Height = 32
    Action = AcceptInvitationAction
    Caption = ''
    ShowHint = True
    Visible = False
    TabOrder = 12
  end
  object ExportRecoveryButton: TDaisyButton
    Left = 16
    Top = 129
    Width = 122
    Height = 32
    Action = ExportRecoveryAction
    Caption = ''
    ShowHint = True
    TabOrder = 13
  end
  object RestoreRecoveryButton: TDaisyButton
    Left = 148
    Top = 129
    Width = 122
    Height = 32
    Action = RestoreRecoveryAction
    Caption = ''
    ShowHint = True
    TabOrder = 14
  end
  object OnlineJoinButton: TDaisyButton
    Left = 16
    Top = 90
    Width = 86
    Height = 32
    Action = OnlineJoinAction
    Caption = ''
    ShowHint = True
    TabOrder = 18
  end
  object OnlineRejectButton: TDaisyButton
    Left = 112
    Top = 90
    Width = 86
    Height = 32
    Action = OnlineRejectAction
    Caption = ''
    ShowHint = True
    TabOrder = 19
  end
  object WithdrawButton: TDaisyButton
    Left = 208
    Top = 90
    Width = 112
    Height = 32
    Action = WithdrawAction
    Caption = ''
    ShowHint = True
    TabOrder = 20
  end
  object DeviceChatButton: TDaisyButton
    Left = 282
    Top = 51
    Width = 87
    Height = 32
    Action = DeviceChatAction
    Caption = ''
    ShowHint = True
    TabOrder = 21
  end
  object DeviceFileButton: TDaisyButton
    Left = 379
    Top = 51
    Width = 87
    Height = 32
    Action = DeviceFileAction
    Caption = ''
    ShowHint = True
    TabOrder = 22
  end
  object MoreButton: TDaisyButton
    Left = 476
    Top = 12
    Width = 120
    Height = 32
    Action = MoreAction
    Caption = ''
    ShowHint = True
    TabOrder = 23
  end
  object DeviceList: TComboBox
    Left = 16
    Top = 54
    Width = 256
    Height = 26
    Style = csDropDownList
    TabOrder = 17
    OnChange = DeviceChanged
  end
  object StatusLabel: TLabel
    Left = 282
    Top = 129
    Width = 314
    Height = 38
    AutoSize = False
    WordWrap = True
    ShowHint = True
  end
  object SummaryMemo: TMemo
    Left = 16
    Top = 174
    Width = 580
    Height = 151
    Anchors = [akLeft, akTop, akRight, akBottom]
    ReadOnly = True
    ScrollBars = ssVertical
    TabOrder = 15
  end
  object ChatPanel: TPanel
    Left = 16
    Top = 174
    Width = 580
    Height = 151
    Anchors = [akLeft, akTop, akRight, akBottom]
    BevelOuter = bvNone
    TabOrder = 16
    Visible = False
    DesignSize = (580 151)
    object AccountList: TComboBox
      Left = 0
      Top = 0
      Width = 217
      Height = 25
      Anchors = [akLeft, akTop, akRight]
      Style = csDropDownList
      TabOrder = 0
      OnChange = AccountChange
    end
    object AccountShareButton: TDaisyButton
      Left = 225
      Top = 0
      Width = 109
      Height = 28
      Anchors = [akTop, akRight]
      Action = AccountShareAction
      Caption = ''
      ShowHint = True
      TabOrder = 1
    end
    object AccountAddButton: TDaisyButton
      Left = 342
      Top = 0
      Width = 117
      Height = 28
      Anchors = [akTop, akRight]
      Action = AccountAddAction
      Caption = ''
      ShowHint = True
      TabOrder = 2
    end
    object FriendButton: TDaisyButton
      Left = 467
      Top = 0
      Width = 113
      Height = 28
      Anchors = [akTop, akRight]
      Action = FriendAction
      Caption = ''
      ShowHint = True
      TabOrder = 3
    end
    object AccountHistory: TMemo
      Left = 0
      Top = 36
      Width = 580
      Height = 74
      Anchors = [akLeft, akTop, akRight, akBottom]
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 4
    end
    object AccountInput: TDaisyTextInput
      Left = 0
      Top = 118
      Width = 480
      Height = 32
      Anchors = [akLeft, akRight, akBottom]
      Placeholder = #36755#20837#28040#24687
      TabOrder = 5
    end
    object AccountSendButton: TDaisyButton
      Left = 488
      Top = 118
      Width = 92
      Height = 32
      Anchors = [akRight, akBottom]
      Action = AccountSendAction
      Caption = ''
      ShowHint = True
      TabOrder = 6
    end
  end
  object AccountActions: TActionList
    Left = 528
    Top = 8
    object OnlineJoinAction: TAction
      Caption = #21152#20837
      Hint = #21516#24847#24403#21069#35774#22791#36992#35831
      Enabled = False
      OnExecute = DeviceClick
    end
    object OnlineRejectAction: TAction
      Caption = #25298#32477
      Hint = #25298#32477#24403#21069#35774#22791#36992#35831
      Enabled = False
      OnExecute = DeviceClick
    end
    object WithdrawAction: TAction
      Caption = #25764#22238#36992#35831
      Hint = #25764#22238#26412#26426#21457#20986#30340#36992#35831
      Enabled = False
      OnExecute = DeviceClick
    end
    object DeviceChatAction: TAction
      Caption = #21457#28040#24687
      Hint = #20165#19982#36873#23450#35774#22791#31169#32842
      Enabled = False
      OnExecute = DeviceClick
    end
    object DeviceFileAction: TAction
      Caption = #21457#25991#20214
      Hint = #21457#36865#25991#20214#32473#36873#23450#35774#22791
      Enabled = False
      OnExecute = DeviceClick
    end
    object MoreAction: TAction
      Caption = #26356#22810#8230
      Hint = #21407#26377#25163#21160#37197#23545#21450#36164#26009#25805#20316
      Enabled = True
      OnExecute = DeviceClick
    end
    object RefreshAction: TAction
      Caption = #21047#26032
      Hint = #35835#21462#24403#21069#36134#21495#21450#24050#30830#35748#35774#22791
      OnExecute = RefreshClick
    end
    object RequestAction: TAction
      Caption = #30003#35831#21152#20837#8230
      Hint = #22312#30446#26631#35774#22791#29983#25104#21152#20837#30003#35831
      OnExecute = RequestClick
    end
    object ApproveAction: TAction
      Caption = #25209#20934#30003#35831#8230
      Hint = #31649#29702#35774#22791#31614#21457#25480#26435
      OnExecute = ApproveClick
    end
    object JoinAction: TAction
      Caption = #23548#20837#25480#26435#8230
      Hint = #30446#26631#35774#22791#21152#20837#36134#21495#24182#29983#25104#30830#35748
      OnExecute = JoinClick
    end
    object ConfirmAction: TAction
      Caption = #30830#35748#35774#22791#8230
      Hint = #31649#29702#35774#22791#23548#20837#30830#35748#24182#21551#29992#26032#35774#22791
      OnExecute = ConfirmClick
    end
    object RenameAccountAction: TAction
      Caption = #20462#25913#36134#21495#21517#8230
      Enabled = False
      Hint = #20351#29992#31649#29702#35774#22791#31614#32626#26032#30340#36134#21495#21517#31216
      OnExecute = RenameAccountClick
    end
    object ExportAccountNameAction: TAction
      Caption = #23548#20986#36134#21495#21517#31216#8230
      Enabled = False
      Hint = #20445#23384#31614#21517#30340#36134#21495#21517#31216#20379#26412#36134#21495#20854#20182#35774#22791#23548#20837
      OnExecute = ExportAccountNameClick
    end
    object ImportAccountNameAction: TAction
      Caption = #23548#20837#36134#21495#21517#31216#8230
      Enabled = False
      Hint = #20174#26412#36134#21495#31649#29702#35774#22791#30340#31614#21517#25991#20214#26356#26032#36134#21495#21517#31216
      OnExecute = ImportAccountNameClick
    end
    object AccessAction: TAction
      Caption = #22909#21451#32676#32452
      Hint = #31649#29702#25110#26597#30475#21516#27493#30340#22909#21451#32676#32452
      OnExecute = AccessClick
    end
    object FriendAction: TAction
      Caption = #22909#21451#31649#29702
      Hint = #26597#30475#35774#22791#12289#21516#27493#21644#31649#29702#36134#21495#22909#21451
      OnExecute = FriendClick
    end
    object FriendDetailsAction: TAction
      Caption = #36134#21495#19982#35774#22791#35814#24773#8230
      Hint = #26597#30475#36134#21495#20851#32852#21644#35774#22791#20132#25509#36827#24230
      OnExecute = FriendClick
    end
    object SyncFriendAction: TAction
      Caption = #31435#21363#21516#27493
      Hint = #37325#35797#36134#21495#20851#32852#12289#35774#22791#20171#32461#21644#24453#25237#28040#24687
      OnExecute = FriendClick
    end
    object DeleteFriendAction: TAction
      Caption = #21024#38500#22909#21451#8230
      Hint = #20572#27490#36134#21495#31169#32842#24182#20445#30041#21382#21490
      OnExecute = FriendClick
    end
    object BlockFriendAction: TAction
      Caption = #23631#34109#36134#21495#8230
      Hint = #23631#34109#25972#20010#36134#21495
      OnExecute = FriendClick
    end
    object UnblockFriendAction: TAction
      Caption = #35299#38500#23631#34109#8230
      Hint = #35299#38500#23631#34109#21518#20173#38656#25163#21160#24674#22797#22909#21451
      OnExecute = FriendClick
    end
    object RestoreFriendAction: TAction
      Caption = #24674#22797#22909#21451#8230
      Hint = #26126#30830#24674#22797#26412#36134#21495#30340#22909#21451#20851#31995
      OnExecute = FriendClick
    end
    object ChatAction: TAction
      Caption = #36134#21495#22909#21451
      Hint = #25171#24320#25110#25910#36215#36134#21495#32842#22825#19982#22909#21451#31649#29702
      OnExecute = ChatClick
    end
    object AccountShareAction: TAction
      Caption = #23548#20986#26412#36134#21495#8230
      Hint = #23548#20986#26412#36134#21495#30340#20844#24320#36164#26009
      OnExecute = AccountShareClick
    end
    object AccountAddAction: TAction
      Caption = #23548#20837#22909#21451#36134#21495#8230
      Hint = #36890#36807#24050#30830#35748#22909#21451#30340#32#80#101#101#114#32#39564#35777#36134#21495
      OnExecute = AccountAddClick
    end
    object AccountSendAction: TAction
      Caption = #21457#36865
      Enabled = False
      Hint = #21521#25152#36873#36134#21495#21457#36865#25991#23383
      OnExecute = AccountSendClick
    end
    object RevokeAction: TAction
      Caption = #25764#38144#35774#22791#8230
      Enabled = False
      Hint = #25764#38144#26222#36890#35774#22791#30340#26412#36134#21495#26435#38480
      OnExecute = RevokeClick
    end
    object InviteDeviceAction: TAction
      Caption = #28155#21152#35774#22791#8230
      Enabled = False
      Hint = #36873#25321#24182#36992#35831#21478#19968#21488#26700#38754#35774#22791
      OnExecute = InviteDeviceClick
    end
    object AcceptInvitationAction: TAction
      Caption = #25509#21463#36992#35831#8230
      Enabled = False
      Hint = #39564#35777#31649#29702#30005#33041#21457#26469#30340#26700#38754#36992#35831
      OnExecute = AcceptInvitationClick
    end
    object ExportRecoveryAction: TAction
      Caption = #23548#20986#36134#21495#8230
      Enabled = False
      Hint = #23548#20986#21152#23494#30340#20027#25511#24674#22797#21253
      OnExecute = ExportRecoveryClick
    end
    object RestoreRecoveryAction: TAction
      Caption = #23548#20837#36134#21495#8230
      Enabled = False
      Hint = #22312#26032#23433#35013#24674#22797#21407#20027#25511#36523#20221
      OnExecute = RestoreRecoveryClick
    end
  end
  object FriendMenu: TPopupMenu
    Left = 408
    Top = 8
    object AccessItem: TMenuItem
      Action = AccessAction
    end
    object FriendDetailsItem: TMenuItem
      Action = FriendDetailsAction
    end
    object SyncFriendItem: TMenuItem
      Action = SyncFriendAction
    end
    object DeleteFriendItem: TMenuItem
      Action = DeleteFriendAction
    end
    object BlockFriendItem: TMenuItem
      Action = BlockFriendAction
    end
    object UnblockFriendItem: TMenuItem
      Action = UnblockFriendAction
    end
    object RestoreFriendItem: TMenuItem
      Action = RestoreFriendAction
    end
  end
  object MoreMenu: TPopupMenu
    Left = 488
    Top = 8
    object AcceptInvitationItem: TMenuItem
      Action = AcceptInvitationAction
    end
    object RequestItem: TMenuItem
      Action = RequestAction
    end
    object ApproveItem: TMenuItem
      Action = ApproveAction
    end
    object JoinItem: TMenuItem
      Action = JoinAction
    end
    object ConfirmItem: TMenuItem
      Action = ConfirmAction
    end
    object ExportAccountNameItem: TMenuItem
      Action = ExportAccountNameAction
    end
    object ImportAccountNameItem: TMenuItem
      Action = ImportAccountNameAction
    end
  end
  object ChatTimer: TTimer
    Enabled = False
    Interval = 2000
    OnTimer = ChatTick
    Left = 528
    Top = 48
  end
  object OpenPairFile: TOpenDialog
    DefaultExt = 'netelpair'
    Filter = 'Netel (*.netelpair)|*.netelpair'
    Options = [ofHideReadOnly, ofPathMustExist, ofFileMustExist, ofEnableSizing]
    Left = 576
    Top = 8
  end
  object SavePairFile: TSaveDialog
    DefaultExt = 'netelpair'
    Filter = 'Netel (*.netelpair)|*.netelpair'
    Options = [ofOverwritePrompt, ofHideReadOnly, ofPathMustExist, ofEnableSizing]
    Left = 576
    Top = 48
  end
end
