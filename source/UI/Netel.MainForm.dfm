object P2PMainForm: TP2PMainForm
  ClientWidth = 1160
  ClientHeight = 650
  Constraints.MinWidth = 920
  Constraints.MinHeight = 470
  Caption = 'Netel'
  Position = poScreenCenter
  Color = 16250871
  DoubleBuffered = True
  Font.Name = 'Microsoft YaHei UI'
  Font.Height = -13
  BorderStyle = bsNone
  Padding.Left = 4
  Padding.Top = 4
  Padding.Right = 4
  Padding.Bottom = 4
  object TrayIcon: TTrayIcon
    Hint = 'Netel'
    PopupMenu = TrayMenu
    OnClick = RestoreFromTray
  end
  object TrayMenu: TPopupMenu
    AutoHotkeys = maManual
    OnPopup = TrayPopup
    Left = 88
    Top = 256
    object TrayHeaderItem: TMenuItem
      Action = TrayHeaderAction
    end
    object TrayLine1Item: TMenuItem
      Caption = '-'
    end
    object TrayOpenItem: TMenuItem
      Action = TrayOpenAction
    end
    object TrayMessagesItem: TMenuItem
      Action = TrayMessagesAction
    end
    object TrayFilesItem: TMenuItem
      Action = TrayFilesAction
    end
    object TrayLine2Item: TMenuItem
      Caption = '-'
    end
    object TrayCopyItem: TMenuItem
      Action = TrayCopyAction
    end
    object TrayFolderItem: TMenuItem
      Action = TrayFolderAction
    end
    object TrayLine3Item: TMenuItem
      Caption = '-'
    end
    object TrayWarningItem: TMenuItem
      Action = TrayWarningAction
    end
    object TrayEndItem: TMenuItem
      Action = DesktopEndControlAction
    end
    object TrayStopItem: TMenuItem
      Action = DesktopStopAction
    end
    object TrayPauseItem: TMenuItem
      Action = TrayPauseAction
    end
    object TrayVpnItem: TMenuItem
      Caption = 'VPN'
      object TrayStatusItem: TMenuItem
        Action = TrayStatusAction
      end
      object TrayDisconnectItem: TMenuItem
        Action = TrayDisconnectAction
      end
      object TrayLine4Item: TMenuItem
        Caption = '-'
      end
      object TrayConfigureItem: TMenuItem
        Action = TrayConfigureAction
      end
      object TrayAccessItem: TMenuItem
        Action = TrayAccessAction
      end
    end
    object TrayLine5Item: TMenuItem
      Caption = '-'
    end
    object TraySettingsItem: TMenuItem
      Action = TraySettingsAction
    end
    object TrayUpdateItem: TMenuItem
      Action = TrayUpdateAction
    end
    object TrayPublishItem: TMenuItem
      Action = TrayPublishAction
    end
    object TrayAboutItem: TMenuItem
      Action = TrayAboutAction
    end
    object TrayLine6Item: TMenuItem
      Caption = '-'
    end
    object TrayExitItem: TMenuItem
      Action = TrayExitAction
    end
  end
  object DesktopMenu: TPopupMenu
    Left = 24
    Top = 256
    object DesktopOfferItem: TMenuItem
      Action = DesktopOfferAction
    end
    object DesktopAssistItem: TMenuItem
      Action = DesktopAssistAction
    end
    object DesktopWatchItem: TMenuItem
      Action = DesktopWatchAction
    end
    object DesktopRequestItem: TMenuItem
      Action = DesktopRequestAction
    end
    object DesktopGroupOfferItem: TMenuItem
      Action = DesktopGroupOfferAction
    end
    object DesktopGroupWatchItem: TMenuItem
      Action = DesktopGroupWatchAction
    end
    object DesktopJpegOfferItem: TMenuItem
      Action = DesktopJpegOfferAction
    end
    object DesktopJpegAssistItem: TMenuItem
      Action = DesktopJpegAssistAction
    end
    object DesktopJpegWatchItem: TMenuItem
      Action = DesktopJpegWatchAction
    end
    object DesktopJpegControlItem: TMenuItem
      Action = DesktopJpegControlAction
    end
    object DesktopJpegGroupItem: TMenuItem
      Action = DesktopJpegGroupAction
    end
    object DesktopRdpItem: TMenuItem
      Action = DesktopRdpAction
    end
    object DesktopRdpStopItem: TMenuItem
      Action = DesktopRdpStopAction
    end
    object DesktopStopItem: TMenuItem
      Action = DesktopStopAction
    end
    object DesktopPauseItem: TMenuItem
      Action = DesktopPauseAction
    end
    object DesktopEndControlItem: TMenuItem
      Action = DesktopEndControlAction
    end
    object DesktopRemoveViewerItem: TMenuItem
      Action = DesktopRemoveViewerAction
    end
  end
  inline Navigation: TNetelNavigation
    Align = alLeft
    Width = 64
    TabOrder = 0
  end
  inline Content: TNetelContent
    Left = 64
    Align = alClient
    TabOrder = 1
  end
  object FormStyler: TDaisyFormStyler
    Theme = dtCorporate
    ThemedTitleBar = False
    StyleForm = False
    StyleStdControls = False
  end
  object MenuActions: TActionList
    Left = 24
    Top = 208
    object DesktopOfferAction: TAction
      Caption = #20998#20139#25105#30340#23631#24149#65288#72#46#50#54#52#65289
      Hint = #21521#24403#21069#22909#21451#20998#20139#26412#26426#23631#24149
      Tag = 1
      OnExecute = DesktopActionExecute
    end
    object DesktopAssistAction: TAction
      Caption = #36992#35831#36828#31243#21327#21161#65288#72#46#50#54#52#65289
      Hint = #36992#35831#24403#21069#22909#21451#35266#30475#21644#25805#20316#26412#26426#23631#24149
      Tag = 2
      OnExecute = DesktopActionExecute
    end
    object DesktopWatchAction: TAction
      Caption = #35831#27714#35266#30475#23545#26041#23631#24149#65288#72#46#50#54#52#65289
      Hint = #35831#27714#35266#30475#24403#21069#22909#21451#30340#23631#24149
      Tag = 3
      OnExecute = DesktopActionExecute
    end
    object DesktopRequestAction: TAction
      Caption = #35831#27714#25511#21046#23545#26041#23631#24149#65288#72#46#50#54#52#65289
      Hint = #35831#27714#25805#20316#24403#21069#22909#21451#30340#23631#24149
      Tag = 4
      OnExecute = DesktopActionExecute
    end
    object DesktopGroupOfferAction: TAction
      Caption = #21521#24403#21069#32676#32842#20998#20139#23631#24149
      Hint = #24320#21551#24403#21069#32676#32842#30340#23631#24149#20998#20139
      Tag = 5
      OnExecute = DesktopActionExecute
    end
    object DesktopGroupWatchAction: TAction
      Caption = #35266#30475#32676#20869#20998#20139#65288#72#46#50#54#52#65289
      Hint = #20351#29992#32#72#46#50#54#52#32#35266#30475#32676#20869#30340#23631#24149#20998#20139
      Tag = 6
      OnExecute = DesktopActionExecute
    end
    object TrayHeaderAction: TAction
      Caption = #9679#32#78#101#116#101#108
      Hint = #24403#21069#23454#20363
      Enabled = False
    end
    object TrayOpenAction: TAction
      Caption = #25171#24320#20027#31383#21475
      Hint = #24674#22797#24403#21069#31383#21475
      OnExecute = TrayExecute
    end
    object TrayMessagesAction: TAction
      Caption = #28040#24687
      Hint = #26597#30475#28040#24687
      OnExecute = TrayExecute
    end
    object TrayFilesAction: TAction
      Caption = #25991#20214#20256#36755
      Hint = #26597#30475#20256#36755#20219#21153
      OnExecute = TrayExecute
    end
    object TrayCopyAction: TAction
      Caption = #22797#21046#25105#30340#32#73#68
      Hint = #22797#21046#26412#26426#23436#25972#32#80#101#101#114#32#71#85#73#68
      OnExecute = TrayExecute
    end
    object TrayFolderAction: TAction
      Caption = #25171#24320#25991#20214#25509#25910#30446#24405
      Hint = #25171#24320#26368#36817#25509#25910#25991#20214#25152#22312#30446#24405
      OnExecute = TrayExecute
    end
    object TrayWarningAction: TAction
      Caption = #9888#32#27491#22312#34987#36828#31243#25511#21046
      Hint = #24403#21069#26377#36828#31243#38190#40736#25511#21046#32773
      Enabled = False
    end
    object TrayPauseAction: TAction
      Caption = #26242#20572#26412#26426#36828#31243#35775#38382
      Hint = #26242#20572#26412#26426#36828#31243#35775#38382
      OnExecute = TrayExecute
    end
    object TrayStatusAction: TAction
      Caption = #86#80#78#32#36830#25509#29366#24577
      Hint = #26597#30475#24403#21069#32#86#80#78#32#29366#24577
      OnExecute = TrayExecute
    end
    object TrayDisconnectAction: TAction
      Caption = #26029#24320#32#86#80#78
      Hint = #26029#24320#24403#21069#32#86#80#78
      OnExecute = TrayExecute
    end
    object TrayConfigureAction: TAction
      Caption = #86#80#78#32#21442#25968#35774#32622
      Hint = #36873#25321#22909#21451#24182#35774#32622#32#86#80#78#32#21442#25968
      OnExecute = TrayExecute
    end
    object TrayAccessAction: TAction
      Caption = #86#80#78#32#35775#38382#26435#38480
      Hint = #31649#29702#20801#35768#25509#20837#30340#22909#21451
      OnExecute = TrayExecute
    end
    object TraySettingsAction: TAction
      Caption = #35774#32622
      Hint = #25171#24320#35774#32622
      OnExecute = TrayExecute
    end
    object TrayUpdateAction: TAction
      Caption = #26816#26597#26356#26032
      OnExecute = TrayExecute
    end
    object TrayPublishAction: TAction
      Caption = #21457#24067#24403#21069#29256#26412
      OnExecute = TrayExecute
    end
    object TrayAboutAction: TAction
      Caption = #20851#20110#32#78#101#116#101#108
      Hint = #26597#30475#29256#26412#12289#29256#26435#21450#39033#30446#22320#22336
      OnExecute = TrayExecute
    end
    object TrayExitAction: TAction
      Caption = #36864#20986#32#78#101#116#101#108
      Hint = #20851#38381#26412#23454#20363#24182#36864#20986
      OnExecute = TrayExecute
    end
    object DesktopStopAction: TAction
      Caption = #20572#27490#26412#26426#20998#20139
      Hint = #32467#26463#26412#26426#27491#22312#21457#36865#30340#23631#24149#20998#20139
      Tag = 10
      OnExecute = DesktopActionExecute
    end
    object DesktopPauseAction: TAction
      Caption = #26242#20572#26412#26426#36828#31243#35775#38382
      Hint = #26242#20572#26412#26426#30340#32#72#46#50#54#52#12289#74#80#69#71#32#21644#32#82#68#80#32#36828#31243#35775#38382
      Tag = 11
      OnExecute = DesktopActionExecute
    end
    object DesktopEndControlAction: TAction
      Caption = #25764#38144#24403#21069#38190#40736#25511#21046
      Hint = #32467#26463#27963#21160#20250#35805#30340#38190#40736#25511#21046#24182#20445#30041#35266#30475
      Tag = 13
      OnExecute = DesktopActionExecute
    end
    object DesktopRemoveViewerAction: TAction
      Caption = #31227#38500#32676#35266#30475#32773#8230
      Hint = #32467#26463#25351#23450#32676#25104#21592#23545#24403#21069#23631#24149#20998#20139#30340#35266#30475
      Tag = 15
      OnExecute = DesktopActionExecute
    end
    object DesktopJpegOfferAction: TAction
      Caption = #20998#20139#25105#30340#23631#24149#65288#74#80#69#71#65289
      Hint = #25353#21407#20998#36776#29575#20351#29992#32#74#80#69#71#32#30011#38754#20998#20139
      Tag = 21
      OnExecute = DesktopActionExecute
    end
    object DesktopJpegAssistAction: TAction
      Caption = #36992#35831#36828#31243#21327#21161#65288#74#80#69#71#65289
      Hint = #36992#35831#22909#21451#35266#30475#21644#25511#21046#26412#26426#23631#24149#65292#30011#38754#20351#29992#32#74#80#69#71
      Tag = 22
      OnExecute = DesktopActionExecute
    end
    object DesktopJpegWatchAction: TAction
      Caption = #35831#27714#35266#30475#23545#26041#23631#24149#65288#74#80#69#71#65289
      Hint = #20351#29992#32#74#80#69#71#32#35266#30475#22909#21451#24403#21069#30340#23631#24149
      Tag = 23
      OnExecute = DesktopActionExecute
    end
    object DesktopJpegControlAction: TAction
      Caption = #35831#27714#25511#21046#23545#26041#23631#24149#65288#74#80#69#71#65289
      Hint = #30003#35831#25511#21046#22909#21451#24403#21069#30340#23631#24149#65292#30011#38754#20351#29992#32#74#80#69#71
      Tag = 24
      OnExecute = DesktopActionExecute
    end
    object DesktopJpegGroupAction: TAction
      Caption = #35266#30475#32676#20869#20998#20139#65288#74#80#69#71#65289
      Hint = #20351#29992#32#74#80#69#71#32#35266#30475#24403#21069#32676#30340#23631#24149#20998#20139
      Tag = 26
      OnExecute = DesktopActionExecute
    end
    object DesktopRdpAction: TAction
      Caption = #87#105#110#100#111#119#115#32#36828#31243#30331#24405#65288#82#68#80#65289
      Hint = #35831#27714#22909#21451#25209#20934#19968#27425#32#87#105#110#100#111#119#115#32#36828#31243#26700#38754#30331#24405
      Tag = 31
      OnExecute = DesktopActionExecute
    end
    object DesktopRdpStopAction: TAction
      Caption = #32467#26463#32#87#105#110#100#111#119#115#32#36828#31243#30331#24405
      Hint = #20851#38381#26412#26426#24403#21069#30340#32#82#68#80#32#35831#27714#25110#36830#25509
      Tag = 32
      OnExecute = DesktopActionExecute
    end
    object ContactMessageAction: TAction
      Caption = #21457#28040#24687
      Enabled = False
      OnExecute = OpenPrivate
    end
    object ContactVoiceAction: TAction
      Caption = #21457#36215#35821#38899
      Hint = #19982#22312#32447#22909#21451#36827#34892#19968#23545#19968#35821#38899#36890#35805
      Enabled = False
      OnExecute = ContactVoiceClick
    end
    object ContactSendFileAction: TAction
      Caption = #21457#36865#25991#20214
      Enabled = False
      OnExecute = SendContactFile
    end
    object ContactViewBlogAction: TAction
      Caption = #26597#30475#32#66#76#79#71
      Enabled = False
      OnExecute = ViewContactBlog
    end
    object ContactViewSharesAction: TAction
      Caption = #26597#30475#20849#20139#25991#20214
      Enabled = False
      OnExecute = ViewContactShares
    end
    object ContactShareScreenAction: TAction
      Caption = #21457#36215#23631#24149#20849#20139
      Enabled = False
      OnExecute = OpenContactDesktop
    end
    object VpnConnectAction: TAction
      Caption = #24314#31435#32#86#80#78
      Enabled = False
      OnExecute = ContactVpnClick
    end
    object VpnDisconnectAction: TAction
      Caption = #26029#24320#32#86#80#78
      Enabled = False
      OnExecute = ContactVpnClick
    end
    object VpnConfigureAction: TAction
      Caption = #86#80#78#32#21442#25968#35774#32622
      Enabled = False
      OnExecute = ContactVpnClick
    end
    object VpnStatusAction: TAction
      Caption = #86#80#78#32#36830#25509#29366#24577
      Enabled = False
      OnExecute = ContactVpnClick
    end
    object ContactDeleteFriendAction: TAction
      Caption = #21024#38500#22909#21451
      Enabled = False
      OnExecute = DeleteContactFriend
    end
    object InviteAction: TAction
      Caption = #36992#35831
      Enabled = False
      OnExecute = Invite
    end
    object RemoveAction: TAction
      Caption = #31227#38500
      Enabled = False
      OnExecute = Remove
    end
    object LeaveAction: TAction
      Caption = #35299#25955
      Enabled = False
      OnExecute = Leave
    end
    object OpenTransfersWindowAction: TAction
      Caption = #22312#29420#31435#31383#21475#26597#30475
      OnExecute = ShowTransfersWindow
    end
    object ShowMessagesAction: TAction
      Caption = #20250#35805#21015#34920
      OnExecute = ShowMessages
    end
    object GroupVoiceAction: TAction
      Caption = #23454#26102#32676#35821#38899
      Hint = #24320#21551#25110#21152#20837#24403#21069#32676#32842#30340#23454#26102#35821#38899
      Enabled = False
      OnExecute = GroupVoiceClick
    end
    object ShowBoardAction: TAction
      Caption = #30011#26495
      Enabled = False
      OnExecute = ShowBoard
    end
    object ContactSecurityAction: TAction
      Caption = #35843#35797#65306#20999#25442#20026#26126#25991#8230
      Enabled = False
      OnExecute = ToggleContactSecurity
    end
    object NewGroupAction: TAction
      Caption = #26032#24314#32676#32842
      OnExecute = NewGroup
    end
    object ShowContactsAction: TAction
      Caption = #32852#31995#20154#21015#34920
      OnExecute = ShowContacts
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
end
