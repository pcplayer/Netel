object NetelGroupPeerDialog: TNetelGroupPeerDialog
  BorderStyle = bsDialog
  ClientHeight = 168
  ClientWidth = 560
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poOwnerFormCenter
  PixelsPerInch = 96
  object SearchPanel: TPanel
    Align = alTop
    Height = 52
    BevelOuter = bvNone
    TabOrder = 0
    object SearchEdit: TDaisyTextInput
      Left = 16
      Top = 16
      Width = 528
      Height = 36
      AutoFit = False
      Placeholder = #36755#20837#29992#25143#21517#25628#32034
      TabOrder = 0
      OnChange = SearchChanged
    end
  end
  object PeerSelect: TDaisySelect
    Left = 16
    Top = 68
    Anchors = [akLeft, akBottom]
    Width = 528
    Height = 36
    AutoFit = False
    TabOrder = 1
  end
  object ConfirmButton: TDaisyButton
    Left = 344
    Top = 118
    Anchors = [akLeft, akBottom]
    Width = 96
    Height = 34
    Action = ConfirmAction
    Caption = #30830#23450
    Style = dsSoft
    TabOrder = 2
  end
  object CancelButton: TDaisyButton
    Left = 448
    Top = 118
    Anchors = [akLeft, akBottom]
    Width = 96
    Height = 34
    Action = CancelAction
    Caption = #21462#28040
    Style = dsSoft
    TabOrder = 3
  end
  object Actions: TActionList
    object ConfirmAction: TAction
      Caption = #30830#23450
      OnExecute = Confirm
    end
    object CancelAction: TAction
      Caption = #21462#28040
      ShortCut = 27
      OnExecute = Cancel
    end
  end
end
