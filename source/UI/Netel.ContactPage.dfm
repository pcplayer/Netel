object NetelContactPage: TNetelContactPage
  Width = 620
  Height = 480
  Color = clWhite
  ParentBackground = False
  object EmptyLabel: TLabel
    Align = alClient
    Alignment = taCenter
    Layout = tlCenter
    AutoSize = False
    Caption = #36873#25321#19968#20010#32852#31995#20154#26597#30475#36164#26009
  end
  object ProfilePanel: TScrollBox
    Left = 0
    Top = 0
    Width = 620
    Height = 480
    Align = alClient
    BorderStyle = bsNone
    ParentBackground = False
    Color = clWhite
    Visible = False
    object AvatarImage: TImage
      Left = 24
      Top = 24
      Width = 64
      Height = 64
      Proportional = True
      Stretch = True
    end
    object NameLabel: TLabel
      Left = 104
      Top = 24
      Width = 485
      Height = 64
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      ShowAccelChar = False
      WordWrap = True
      Layout = tlCenter
      Font.Height = -20
      Font.Style = [fsBold]
      ParentFont = False
    end
    object SloganLabel: TLabel
      Left = 24
      Top = 108
      Width = 565
      Height = 20
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      ShowAccelChar = False
      Caption = #20010#24615#31614#21517
    end
    object SloganText: TDaisyTextArea
      Left = 24
      Top = 132
      Width = 565
      Height = 62
      Anchors = [akLeft, akTop, akRight]
      ReadOnly = True
      Placeholder = #26242#26080#20010#24615#31614#21517
      TabOrder = 0
    end
    object RemarkLabel: TLabel
      Left = 24
      Top = 208
      Width = 565
      Height = 20
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      ShowAccelChar = False
      Caption = #22791#27880
    end
    object RemarkText: TDaisyTextInput
      Left = 24
      Top = 232
      Width = 449
      Height = 36
      Anchors = [akLeft, akTop, akRight]
      ReadOnly = True
      Placeholder = #26242#26080#22791#27880
      TabOrder = 1
    end
    object SaveRemarkButton: TDaisyButton
      Left = 483
      Top = 232
      Width = 106
      Height = 36
      Action = SaveRemarkAction
      Caption = #20445#23384#22791#27880
      Anchors = [akTop, akRight]
      Style = dsSoft
      TabOrder = 2
    end
    object Details: TLabel
      Left = 24
      Top = 282
      Width = 449
      Height = 36
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      ShowAccelChar = False
      WordWrap = True
      Layout = tlCenter
    end
    object CopyPeerIdButton: TDaisyButton
      Left = 483
      Top = 282
      Width = 106
      Height = 36
      Action = CopyPeerIdAction
      Caption = #22797#21046
      Anchors = [akTop, akRight]
      Style = dsSoft
      TabOrder = 3
    end
    object StatusLabel: TLabel
      Left = 24
      Top = 322
      Width = 565
      Height = 35
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      ShowAccelChar = False
      WordWrap = True
    end
    object MessageButton: TDaisyButton
      Left = 24
      Top = 365
      Width = 96
      Height = 36
      Caption = #21457#28040#24687
      Variant = dvSuccess
      TabOrder = 4
    end
    object VoiceButton: TDaisyButton
      Left = 144
      Top = 365
      Width = 112
      Height = 36
      Caption = ''
      Action = ImportKeyAction
      ShowHint = True
      Style = dsSoft
      Enabled = False
      TabOrder = 6
    end
    object SendFileButton: TDaisyButton
      Left = 264
      Top = 365
      Width = 112
      Height = 36
      Caption = #21457#36865#25991#20214
      Style = dsSoft
      Enabled = False
      TabOrder = 7
    end
    object ViewBlogButton: TDaisyButton
      Left = 384
      Top = 365
      Width = 112
      Height = 36
      Caption = #26597#30475#32#66#76#79#71
      Style = dsSoft
      Enabled = False
      TabOrder = 8
    end
    object ViewSharesButton: TDaisyButton
      Left = 24
      Top = 409
      Width = 112
      Height = 36
      Caption = #26597#30475#20849#20139#25991#20214
      Style = dsSoft
      Enabled = False
      TabOrder = 9
    end
    object ShareScreenButton: TDaisyButton
      Left = 144
      Top = 409
      Width = 112
      Height = 36
      Caption = #21457#36215#23631#24149#20849#20139
      Style = dsSoft
      Enabled = False
      TabOrder = 10
    end
    object DeleteFriendButton: TDaisyButton
      Left = 264
      Top = 409
      Width = 112
      Height = 36
      Caption = #21024#38500#22909#21451
      Variant = dvError
      Style = dsSoft
      Enabled = False
      TabOrder = 11
    end
    object ImportKeyButton: TDaisyButton
      Left = 264
      Top = 453
      Width = 112
      Height = 36
      Caption = ''
      Action = ImportKeyAction
      ShowHint = True
      Style = dsSoft
      TabOrder = 13
    end
    object SecurityDebugButton: TDaisyButton
      Left = 24
      Top = 453
      Width = 196
      Height = 36
      Caption = #35843#35797#65306#20999#25442#20026#26126#25991#8230
      ContentPadding = 8
      Style = dsSoft
      Enabled = False
      TabOrder = 12
    end
    object FriendButton: TDaisyButton
      Left = 384
      Top = 409
      Width = 112
      Height = 36
      Caption = #28155#21152#22909#21451
      Style = dsSoft
      TabOrder = 5
    end
    object NetworkTests: TNetelContactPageControl
      Left = 24
      Top = 505
      Width = 565
      Height = 210
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 14
      Visible = False
      ActivePageIndex = 0
      Variant = dvPrimary
      VisibleBorder = False
      object EchoTab: TDaisyTabSheet
        Left = 1
        Top = 41
        Width = 563
        Height = 168
        TabOrder = 0
        Caption = 'Echo'
        object EchoText: TDaisyTextInput
          Left = 8
          Top = 12
          Width = 431
          Height = 36
          Anchors = [akLeft, akTop, akRight]
          MaxLength = 256
          Placeholder = '输入要回显的文本'
          TabOrder = 0
        end
        object EchoButton: TDaisyButton
          Left = 449
          Top = 12
          Width = 106
          Height = 36
          Action = EchoAction
          Caption = ''
          Anchors = [akTop, akRight]
          ShowHint = True
          Style = dsSoft
          TabOrder = 1
        end
        object EchoResult: TDaisyTextArea
          Left = 8
          Top = 57
          Width = 547
          Height = 88
          Anchors = [akLeft, akTop, akRight]
          ReadOnly = True
          Placeholder = 'Echo 结果'
          TabOrder = 2
        end
      end
      object SpeedTab: TDaisyTabSheet
        Left = 1
        Top = 41
        Width = 563
        Height = 168
        TabOrder = 1
        Caption = #27979#36895
        inline SpeedFrame: TNetelPeerSpeedFrame
          Left = 8
          Top = 8
          Width = 547
          Height = 154
          Anchors = [akLeft, akTop, akRight]
          TabOrder = 0
          Visible = False
        end
      end
    end
  end
  object ProfileActions: TActionList
    Left = 552
    Top = 24
    object ImportKeyAction: TAction
      Caption = '导入公钥…'
      Hint = '从文件导入所选联系人的公钥'
    end
    object CopyPeerIdAction: TAction
      Caption = #22797#21046
      Enabled = False
      OnExecute = CopyPeerIdActionExecute
    end
    object SaveRemarkAction: TAction
      Caption = #20445#23384#22791#27880
      Enabled = False
      OnExecute = SaveRemarkActionExecute
      OnUpdate = SaveRemarkActionUpdate
    end
    object EchoAction: TAction
      Caption = '发送 Echo'
      Hint = '向好友发送文本并等待自动回显'
      Enabled = False
      OnExecute = EchoActionExecute
      OnUpdate = EchoActionUpdate
    end
  end
  object EchoTimer: TTimer
    Enabled = False
    OnTimer = EchoTimerTimer
    Left = 504
    Top = 24
  end
end
