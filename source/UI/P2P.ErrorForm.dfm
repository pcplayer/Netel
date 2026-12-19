object ErrorForm: TErrorForm
  Left = 0
  Top = 0
  ActiveControl = ErrorMemo
  Caption = #24322#24120#20449#24687
  ClientHeight = 380
  ClientWidth = 640
  Color = clBtnFace
  Constraints.MinHeight = 260
  Constraints.MinWidth = 420
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  PopupMode = pmExplicit
  Position = poOwnerFormCenter
  TextHeight = 19
  object ButtonPanel: TPanel
    Left = 0
    Top = 336
    Width = 640
    Height = 44
    Align = alBottom
    BevelOuter = bvNone
    TabOrder = 1
    object CloseButton: TButton
      AlignWithMargins = True
      Left = 540
      Top = 7
      Width = 88
      Height = 30
      Margins.Top = 7
      Margins.Right = 12
      Margins.Bottom = 7
      Action = CloseAction
      Align = alRight
      Cancel = True
      TabOrder = 0
    end
  end
  object ErrorMemo: TMemo
    AlignWithMargins = True
    Left = 12
    Top = 12
    Width = 616
    Height = 324
    Margins.Left = 12
    Margins.Top = 12
    Margins.Right = 12
    Margins.Bottom = 0
    Align = alClient
    ReadOnly = True
    ScrollBars = ssVertical
    TabOrder = 0
  end
  object ButtonActions: TActionList
    object CloseAction: TAction
      Caption = #20851#38381
      OnExecute = CloseWindow
    end
  end
end
