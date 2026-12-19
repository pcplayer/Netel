object FileTransferFrame: TFileTransferFrame
  Width = 780
  Height = 420
  object Toolbar: TPanel
    Align = alTop
    Height = 48
    BevelOuter = bvNone
    object FPeers: TDaisySelect
      Placeholder = #36873#25321#22312#32447#32852#31995#20154
      Left = 10
      Top = 12
      Width = 200
      SizeKind = dzXS
      AutoFit = False
    end
    object SendButton: TDaisyButton
      Action = SendAction
      Left = 220
      Top = 10
      Width = 100
      Height = 28
      Caption = #21457#36865#25991#20214
      Style = dsSoft
    end
    object ClearButton: TDaisyButton
      Action = ClearAction
      Left = 332
      Top = 10
      Width = 140
      Height = 28
      Caption = #28165#38500#24050#32467#26463#20219#21153
      Style = dsSoft
    end
  end
  object TaskList: TScrollBox
    Align = alClient
    HorzScrollBar.Visible = False
    object EmptyLabel: TLabel
      Left = 10
      Top = 12
      Caption = #26242#26080#25991#20214#20256#36755#20219#21153
    end
  end
  object ButtonActions: TActionList
    object SendAction: TAction
      Caption = #21457#36865#25991#20214
      OnExecute = SendFile
    end
    object ClearAction: TAction
      Caption = #28165#38500#24050#32467#26463#20219#21153
      OnExecute = ClearFinished
    end
  end
end
