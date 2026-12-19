object BlogRemoteFrame: TBlogRemoteFrame
  Width = 1020
  Height = 581
  object StatusLine: TLabel
    Align = alBottom
    Height = 25
    AutoSize = False
    Layout = tlCenter
  end
  object PeerPanel: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 110
    Align = alTop
    BevelOuter = bvNone
    Color = 16250871
    ParentBackground = False
    TabOrder = 0
    ExplicitLeft = 10
    ExplicitTop = -1
    DesignSize = (
      1020
      110)
    object PeerLabel: TLabel
      Left = 10
      Top = 13
      Width = 82
      Height = 19
      AutoSize = False
      Caption = #22312#32447' Peer'
    end
    object PeerState: TLabel
      Left = 10
      Top = 83
      Width = 1000
      Height = 19
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      Caption = #35831#36873#25321#22312#32447' Peer'
      ExplicitWidth = 992
    end
    object PeerList: TDaisySelect
      OnChange = ChangePeer
      Left = 96
      Top = 9
      Width = 420
      Height = 28
      Hint = ''
      SizeKind = dzXS
      TabOrder = 0
      TabStop = True
      Placeholder = #36873#25321#22312#32447' Peer'
      AutoFit = False
    end
    object RefreshPeersButton: TDaisyButton
      Left = 10
      Top = 43
      Width = 100
      Height = 31
      Cursor = crHandPoint
      Variant = dvInfo
      TabOrder = 1
      TabStop = True
      Action = RefreshPeersAction
      Caption = #21047#26032' Peer'
    end
    object ProbeButton: TDaisyButton
      Left = 118
      Top = 43
      Width = 100
      Height = 31
      Cursor = crHandPoint
      Variant = dvSecondary
      TabOrder = 2
      TabStop = True
      Action = ProbeAction
      Caption = #26597#30475' Blog'
    end
    object SubscribeButton: TDaisyButton
      Left = 226
      Top = 44
      Width = 100
      Height = 31
      Cursor = crHandPoint
      Variant = dvSuccess
      TabOrder = 3
      TabStop = True
      Action = SubscribeAction
      Caption = #35746#38405
    end
    object UnsubscribeButton: TDaisyButton
      Left = 335
      Top = 43
      Width = 100
      Height = 31
      Cursor = crHandPoint
      Variant = dvWarning
      TabOrder = 4
      TabStop = True
      Action = UnsubscribeAction
      Caption = #21462#28040#35746#38405
    end
    object RefreshArticlesButton: TDaisyButton
      Left = 446
      Top = 44
      Width = 100
      Height = 31
      Cursor = crHandPoint
      Variant = dvInfo
      TabOrder = 5
      TabStop = True
      Action = RefreshArticlesAction
      Caption = #21047#26032#21015#34920
    end
  end
  object RemoteBody: TPanel
    Left = 0
    Top = 110
    Width = 1020
    Height = 471
    Align = alClient
    BevelOuter = bvNone
    Color = 16250871
    ParentBackground = False
    TabOrder = 1
    OnResize = ResizeRemoteBody
    object RemoteSidebar: TPanel
      OnResize = FitArticleGridColumns
      Left = 0
      Top = 0
      Width = 292
      Height = 471
      Align = alLeft
      BevelOuter = bvNone
      Color = 16250871
      ParentBackground = False
      TabOrder = 0
      object RemoteListTools: TPanel
        Left = 0
        Top = 427
        Width = 292
        Height = 44
        Align = alBottom
        BevelOuter = bvNone
        Color = 16250871
        ParentBackground = False
        TabOrder = 0
        object PreviousButton: TDaisyButton
          Left = 8
          Top = 6
          Width = 74
          Height = 31
          Cursor = crHandPoint
          TabOrder = 0
          TabStop = True
          Action = PreviousAction
          Caption = #19978#19968#39029
        end
        object NextButton: TDaisyButton
          Left = 88
          Top = 6
          Width = 74
          Height = 31
          Cursor = crHandPoint
          TabOrder = 1
          TabStop = True
          Action = NextAction
          Caption = #19979#19968#39029
        end
        object OpenRemoteButton: TDaisyButton
          Left = 168
          Top = 6
          Width = 110
          Height = 31
          Cursor = crHandPoint
          TabOrder = 2
          TabStop = True
          Action = OpenRemoteAction
          Caption = #25171#24320#25991#31456
        end
      end
      object RemoteArticles: TDaisyTable
        Left = 0
        Top = 0
        Width = 292
        Height = 427
        Align = alClient
        AutoHeight = False
        Bordered = True
        CornerRadius = 0

        HoverRows = True
        PinRows = True
        ShowHint = True
        SizeKind = dzSM
        TabOrder = 1
        TabStop = True
        Columns = <
          item
            Caption = #25991#31456#26631#39064
            Width = 172
          end
          item
            Caption = #20998#31867
            Width = 116
          end>
        Rows = <
        item
          Cells.Strings = (
            #31034#20363#25991#31456#26631#39064
            #20998#31867)
        end>

        OnRowClick = SelectRemoteArticle
      end
    end
    object RemoteGap: TSplitter
      Left = 292
      Top = 0
      Width = 12
      Height = 471
      Align = alLeft
      AutoSnap = False
      Color = 15198183
      MinSize = 200
      ParentColor = False
      ResizeStyle = rsUpdate
      OnCanResize = ResizeRemoteDirectory
    end
    object ReaderPanel: TPanel
      Left = 304
      Top = 0
      Width = 716
      Height = 471
      Align = alClient
      BevelOuter = bvNone
      Color = clWhite
      ParentBackground = False
      TabOrder = 1
    end
  end
  object PageActions: TActionList
    object RefreshPeersAction: TAction
      OnExecute = RefreshPeers
      OnUpdate = UpdateActions
      Caption = #21047#26032' Peer'
    end
    object ProbeAction: TAction
      OnExecute = Probe
      OnUpdate = UpdateActions
      Caption = #26597#30475' Blog'
    end
    object SubscribeAction: TAction
      OnExecute = Subscribe
      OnUpdate = UpdateActions
      Caption = #35746#38405
    end
    object UnsubscribeAction: TAction
      OnExecute = Unsubscribe
      OnUpdate = UpdateActions
      Caption = #21462#28040#35746#38405
    end
    object RefreshArticlesAction: TAction
      OnExecute = RefreshArticles
      OnUpdate = UpdateActions
      Caption = #21047#26032#21015#34920
    end
    object PreviousAction: TAction
      OnExecute = Previous
      OnUpdate = UpdateActions
      Caption = #19978#19968#39029
    end
    object NextAction: TAction
      OnExecute = Next
      OnUpdate = UpdateActions
      Caption = #19979#19968#39029
    end
    object OpenRemoteAction: TAction
      OnExecute = OpenRemote
      OnUpdate = UpdateActions
      Caption = #25171#24320#25991#31456
    end
  end
end
