object NetelContent: TNetelContent
  Width = 1036
  Height = 650
  object TitlePanel: TPanel
    Align = alTop
    Width = 1036
    Height = 32
    BevelOuter = bvNone
    ParentBackground = False
    Color = 16250871
    object PinButton: TDaisySquareButton
      Left = 908
      Top = 0
      Width = 32
      Height = 32
      Anchors = [akTop, akRight]
      SizeKind = dzXS
      Style = dsGhost
      Hint = #32622#39030
      ShowHint = True
      SVG.Strings = (
        '<svg viewBox="0 0 24 24"><path d="M9 3h6l-1 6l3 3v2h-4v7h-2v-7H7v-2l3-3z" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>')
    end
    object MinimizeButton: TDaisySquareButton
      Left = 940
      Top = 0
      Width = 32
      Height = 32
      Anchors = [akTop, akRight]
      SizeKind = dzXS
      Style = dsGhost
      Hint = #26368#23567#21270
      ShowHint = True
      SVG.Strings = (
        '<svg viewBox="0 0 24 24"><path d="M5 12h14" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>')
    end
    object MaximizeButton: TDaisySquareButton
      Left = 972
      Top = 0
      Width = 32
      Height = 32
      Anchors = [akTop, akRight]
      SizeKind = dzXS
      Style = dsGhost
      Hint = #26368#22823#21270
      ShowHint = True
      SVG.Strings = (
        '<svg viewBox="0 0 24 24"><path d="M5 5h14v14H5z" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>')
    end
    object CloseButton: TDaisySquareButton
      Left = 1004
      Top = 0
      Width = 32
      Height = 32
      Anchors = [akTop, akRight]
      SizeKind = dzXS
      Style = dsGhost
      Hint = #20851#38381
      ShowHint = True
      SVG.Strings = (
        '<svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>')
    end
  end
  object StatusLabel: TLabel
    Align = alBottom
    AutoSize = False
    Height = 26
    Layout = tlCenter
  end
  object DesktopStatus: TDaisyButton
    Align = alBottom
    Height = 32
    Style = dsSoft
    Visible = False
  end
  object MenuHost: TPanel
    Align = alLeft
    Width = 298
    BevelOuter = bvNone
    ParentBackground = False
    Color = 16250871
    object NavigationDivider: TPanel
      Align = alLeft
      Width = 1
      BevelInner = bvNone
      BevelOuter = bvNone
      Caption = ''
      ParentBackground = False
      Color = 14277081
    end
    inline ChatList: TNetelChatList
      Align = alClient
    end
  end
  object MenuSplitter: TSplitter
    Left = 298
    Align = alLeft
    Width = 4
    MinSize = 235
    Color = 15198183
    ParentColor = False
  end
  object PageHost: TPanel
    Left = 302
    Align = alClient
    BevelOuter = bvNone
    ParentBackground = False
    Color = clWhite
    object ChatActions: TPanel
      Align = alTop
      Height = 38
      BevelOuter = bvNone
      ParentBackground = False
      Color = 16250871
      Visible = False
      object FileButton: TDaisyButton
        Left = 8
        Top = 4
        Width = 96
        Height = 29
        ContentPadding = 8
        Caption = #21457#36865#25991#20214
        Style = dsSoft
      end
      object BoardButton: TDaisyButton
        Left = 109
        Top = 4
        Width = 96
        Height = 29
        ContentPadding = 8
        Caption = #30011#26495
        Style = dsSoft
      end
      object InviteButton: TDaisyButton
        Left = 287
        Top = 4
        Width = 78
        Height = 29
        ContentPadding = 8
        Caption = #36992#35831
        Style = dsSoft
      end
      object RemoveButton: TDaisyButton
        Left = 370
        Top = 4
        Width = 78
        Height = 29
        ContentPadding = 8
        Caption = #31227#38500
        Style = dsSoft
      end
      object LeaveButton: TDaisyButton
        Left = 453
        Top = 4
        Width = 78
        Height = 29
        ContentPadding = 8
        Caption = #35299#25955
        Style = dsSoft
      end
      object DesktopButton: TDaisyButton
        Left = 210
        Top = 4
        Width = 72
        Height = 29
        ContentPadding = 8
        Caption = #23631#24149
        Hint = #23631#24149#20998#20139#21644#36828#31243#35775#38382
        ShowHint = True
        Style = dsSoft
      end
    end
    object EmptyConversation: TLabel
      Align = alClient
      Alignment = taCenter
      Layout = tlCenter
      Caption = #36873#25321#19968#20010#20250#35805#24320#22987#32842#22825
    end
  end
end
