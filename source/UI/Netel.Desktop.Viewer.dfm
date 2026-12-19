object NetelDesktopViewer: TNetelDesktopViewer
  Caption = #36828#31243#23631#24149
  ClientHeight = 600
  ClientWidth = 960
  KeyPreview = True
  Position = poScreenCenter
  OnClose = ClosingViewer
  OnDeactivate = LoseFocus
  OnKeyDown = DownKey
  OnKeyUp = UpKey
  OnMouseWheel = WheelVideo
  OnShow = FitViewerToMonitor
  object Toolbar: TPanel
    Align = alTop
    Height = 36
    BevelOuter = bvNone
    object SizeButton: TDaisyButton
      Left = 8
      Top = 4
      Width = 90
      Height = 28
      Caption = #21407#22987#22823#23567
      OnClick = ToggleSize
    end
    object FullButton: TDaisyButton
      Left = 104
      Top = 4
      Width = 88
      Height = 28
      Caption = #20840#23631
      OnClick = ToggleFull
    end
    object ControlButton: TDaisyButton
      Left = 198
      Top = 4
      Width = 90
      Height = 28
      Caption = #36864#20986#25511#21046
      Visible = False
      OnClick = EndControl
    end
    object RequestControlButton: TDaisyButton
      Left = 198
      Top = 4
      Width = 90
      Height = 28
      Caption = #35831#27714#25511#21046
      Visible = False
      OnClick = RequestControl
    end
    object DisconnectButton: TDaisyButton
      Left = 294
      Top = 4
      Width = 86
      Height = 28
      Caption = #26029#24320
      OnClick = Disconnect
    end
  end
  object Viewport: TPanel
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 1
    OnResize = ResizeViewport
    object HorizontalScroll: TScrollBar
      Left = 0
      Top = 547
      Width = 960
      Height = 17
      Align = alBottom
      Ctl3D = False
      ParentCtl3D = False
      SmallChange = 32
      TabOrder = 0
      TabStop = False
      Visible = False
      OnChange = ScrollVideo
      OnEnter = LoseFocus
      OnScroll = LimitVideoScroll
    end
    object VerticalScroll: TScrollBar
      Left = 943
      Top = 0
      Width = 17
      Height = 547
      Align = alRight
      Ctl3D = False
      Kind = sbVertical
      ParentCtl3D = False
      SmallChange = 32
      TabOrder = 1
      TabStop = False
      Visible = False
      OnChange = ScrollVideo
      OnEnter = LoseFocus
      OnScroll = LimitVideoScroll
    end
    object Video: TPaintBox
      Align = alClient
      OnMouseDown = DownVideo
      OnMouseMove = MoveVideo
      OnMouseUp = UpVideo
      OnPaint = PaintVideo
    end
  end
end
