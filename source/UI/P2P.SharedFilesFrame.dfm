object SharedFilesFrame: TSharedFilesFrame
  Left = 0
  Top = 0
  Width = 800
  Height = 538
  TabOrder = 0
  object Pages: TPageControl
    Left = 0
    Top = 0
    Width = 800
    Height = 538
    ActivePage = ManagePage
    Align = alClient
    TabOrder = 0
    object ManagePage: TTabSheet
      Caption = #26412#26426#20849#20139
      object LocalList: TDaisyTable
        Left = 16
        Top = 16
        Width = 230
        Height = 375
        Anchors = [akLeft, akTop, akBottom]
        TabOrder = 0
        AutoHeight = False
        Bordered = True
        CornerRadius = 0
        HoverRows = True
        PinRows = True
        SizeKind = dzSM
        TabStop = True
        Columns = <
          item
            Caption = #20849#20139#21517#31216
          end
          item
            Caption = #33539#22260
            Width = 82
          end>
        Rows = <>
        OnRowClick = PickShare
      end
      object NewButton: TDaisyButton
        Left = 16
        Top = 404
        Width = 105
        Height = 30
        Action = NewShareAction
        Caption = #26032#24314#20849#20139
        Anchors = [akLeft, akBottom]
        TabOrder = 1
      end
      object DeleteButton: TDaisyButton
        Left = 127
        Top = 404
        Width = 119
        Height = 30
        Action = DeleteShareAction
        Caption = #21462#28040#20849#20139
        Anchors = [akLeft, akBottom]
        TabOrder = 2
      end
      object NameLabel: TLabel
        Left = 264
        Top = 19
        Width = 90
        Height = 21
        AutoSize = False
        Caption = #20849#20139#21517#31216
      end
      object FolderName: TDaisyTextInput
        Left = 352
        Top = 16
        Width = 418
        Height = 25
        Anchors = [akLeft, akTop, akRight]
        MaxLength = 120
        TabOrder = 3
        SizeKind = dzXS
      end
      object PathLabel: TLabel
        Left = 264
        Top = 58
        Width = 90
        Height = 21
        AutoSize = False
        Caption = #20849#20139#30446#24405
      end
      object FolderPath: TDaisyTextInput
        Left = 352
        Top = 55
        Width = 307
        Height = 25
        Anchors = [akLeft, akTop, akRight]
        ReadOnly = True
        TabOrder = 4
        SizeKind = dzXS
      end
      object ChooseButton: TDaisyButton
        Left = 670
        Top = 52
        Width = 100
        Height = 30
        Action = ChooseFolderAction
        Caption = #36873#25321#30446#24405#8230
        Anchors = [akTop, akRight]
        TabOrder = 5
      end
      object ScopeLabel: TLabel
        Left = 264
        Top = 101
        Width = 82
        Height = 21
        AutoSize = False
        Caption = #20849#20139#33539#22260
      end
      object ShareScope: TDaisySelect
        Left = 352
        Top = 96
        Width = 132
        Height = 28
        Placeholder = #35831#36873#25321#33539#22260
        Items.Strings = (
          #20844#24320
          #25152#26377#22909#21451
          #25351#23450#30340#22909#21451)
        OnChange = ChangeScope
        TabOrder = 6
      end
      object SelectFriendsButton: TDaisyButton
        Left = 492
        Top = 96
        Width = 116
        Height = 30
        Action = SelectFriendsAction
        Caption = ''
        ShowHint = True
        TabOrder = 10
      end
      object AclLabel: TLabel
        Left = 264
        Top = 136
        Width = 506
        Height = 21
        AutoSize = False
        Caption = #20801#35768#26597#30475#19982#19979#36733#30340#22909#21451
      end
      object Peers: TDaisyTable
        Left = 264
        Top = 160
        Width = 506
        Height = 231
        Anchors = [akLeft, akTop, akRight, akBottom]
        TabOrder = 7
        AutoHeight = False
        Bordered = True
        CornerRadius = 0
        HoverRows = True
        PinRows = True
        SizeKind = dzSM
        TabStop = True
        ShowHeader = False
        Columns = <
          item
            Caption = #20801#35768#35775#38382
            Width = 48
            Kind = ckCheckbox
          end
          item
            Caption = #80#101#101#114#32#21517#31216
            Width = 144
          end
          item
            Caption = #80#101#101#114#32#73#68
          end>
        Rows = <>
      end
      object SaveButton: TDaisyButton
        Left = 264
        Top = 404
        Width = 115
        Height = 30
        Action = SaveShareAction
        Caption = #20445#23384#20849#20139
        Variant = dvPrimary
        Anchors = [akLeft, akBottom]
        TabOrder = 8
      end
      object RefreshButton: TDaisyButton
        Left = 391
        Top = 404
        Width = 164
        Height = 30
        Action = RefreshAction
        Caption = #21047#26032#32#80#101#101#114
        Anchors = [akLeft, akBottom]
        TabOrder = 9
      end
      object LocalStatus: TLabel
        Left = 16
        Top = 451
        Width = 754
        Height = 45
        AutoSize = False
        Anchors = [akLeft, akRight, akBottom]
        ShowHint = True
        WordWrap = True
      end
    end
    object BrowsePage: TTabSheet
      Caption = #36828#31471#20849#20139
      object PeerLabel: TLabel
        Left = 16
        Top = 20
        Width = 88
        Height = 21
        AutoSize = False
        Caption = #22312#32447#32#80#101#101#114
      end
      object RemotePeer: TDaisySelect
        Placeholder = #36873#25321#22312#32447#32#80#101#101#114
        Left = 104
        Top = 17
        Width = 398
        Height = 26
        Anchors = [akLeft, akTop, akRight]
        OnChange = ChangePeer
        TabOrder = 0
        SizeKind = dzXS
        AutoFit = False
      end
      object RefreshPeersButton: TDaisyButton
        Left = 514
        Top = 15
        Width = 122
        Height = 30
        Anchors = [akTop, akRight]
        Action = RefreshAction
        Caption = #21047#26032#32#80#101#101#114
        TabOrder = 8
      end
      object BrowseButton: TDaisyButton
        Left = 648
        Top = 15
        Width = 122
        Height = 30
        Action = BrowseAction
        Caption = #26597#30475#20849#20139
        Variant = dvPrimary
        Anchors = [akTop, akRight]
        TabOrder = 1
      end
      object RemoteList: TDaisyTable
        Left = 16
        Top = 61
        Width = 754
        Height = 330
        Anchors = [akLeft, akTop, akRight, akBottom]

        AutoHeight = False
        Bordered = True
        CornerRadius = 0
        HoverRows = True
        PinRows = True
        SizeKind = dzSM
        TabStop = True
        Columns = <
          item
            Caption = #21517#31216
          end
          item
            Caption = #22823#23567
            Width = 124
            Alignment = taEnd
          end>
        Rows = <>
        OnRowClick = SelectEntry
        TabOrder = 2
      end
      object BackButton: TDaisyButton
        Left = 16
        Top = 404
        Width = 109
        Height = 30
        Action = BackAction
        Caption = #36820#22238#30446#24405
        Anchors = [akLeft, akBottom]
        TabOrder = 3
      end
      object PreviousButton: TDaisyButton
        Left = 136
        Top = 404
        Width = 90
        Height = 30
        Action = PreviousAction
        Caption = #19978#19968#39029
        Anchors = [akLeft, akBottom]
        TabOrder = 4
      end
      object NextButton: TDaisyButton
        Left = 237
        Top = 404
        Width = 90
        Height = 30
        Action = NextAction
        Caption = #19979#19968#39029
        Anchors = [akLeft, akBottom]
        TabOrder = 5
      end
      object OpenButton: TDaisyButton
        Left = 522
        Top = 404
        Width = 109
        Height = 30
        Action = OpenShareAction
        Caption = #25171#24320
        Anchors = [akRight, akBottom]
        TabOrder = 6
      end
      object DownloadButton: TDaisyButton
        Left = 642
        Top = 404
        Width = 128
        Height = 30
        Action = DownloadAction
        Caption = #19979#36733#8230
        Variant = dvPrimary
        Anchors = [akRight, akBottom]
        TabOrder = 7
      end
      object RemoteStatus: TLabel
        Left = 16
        Top = 451
        Width = 754
        Height = 45
        Anchors = [akLeft, akRight, akBottom]
        AutoSize = False
        WordWrap = True
        Caption = #36873#25321#22312#32447#32#80#101#101#114#32#21518#26597#30475#20849#20139
      end
    end
  end
  object Commands: TActionList
    Left = 736
    Top = 470
    object SelectFriendsAction: TAction
      Caption = #36873#25321#25480#26435#22909#21451
      Hint = #20999#25442#21040#25351#23450#22909#21451#65292#21246#36873#21487#35775#38382#30340#20154#21518#20445#23384#20849#20139
      OnExecute = SelectFriends
    end
    object NewShareAction: TAction
      Caption = #26032#24314#20849#20139
      OnExecute = NewShare
    end
    object ChooseFolderAction: TAction
      Caption = #36873#25321#30446#24405#8230
      OnExecute = ChooseFolder
    end
    object SaveShareAction: TAction
      Caption = #20445#23384#20849#20139
      OnExecute = SaveShare
    end
    object DeleteShareAction: TAction
      Caption = #21462#28040#20849#20139
      Enabled = False
      OnExecute = DeleteShare
    end
    object RefreshAction: TAction
      Caption = #21047#26032#32#80#101#101#114
      OnExecute = RefreshLocal
    end
    object BrowseAction: TAction
      Caption = #26597#30475#20849#20139
      Enabled = False
      OnExecute = BrowsePeer
    end
    object OpenShareAction: TAction
      Caption = #25171#24320
      Enabled = False
      OnExecute = OpenShare
    end
    object BackAction: TAction
      Caption = #36820#22238#30446#24405
      Enabled = False
      OnExecute = BackToShares
    end
    object PreviousAction: TAction
      Caption = #19978#19968#39029
      Enabled = False
      OnExecute = PreviousPage
    end
    object NextAction: TAction
      Caption = #19979#19968#39029
      Enabled = False
      OnExecute = NextPage
    end
    object DownloadAction: TAction
      Caption = #19979#36733#8230
      Enabled = False
      OnExecute = Download
    end
  end
  object SaveDialog: TSaveDialog
    Options = [ofHideReadOnly, ofPathMustExist, ofNoReadOnlyReturn, ofEnableSizing]
    Left = 688
    Top = 470
  end
end
