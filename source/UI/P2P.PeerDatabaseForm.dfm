object PeerDatabaseForm: TPeerDatabaseForm
  Left = 0
  Top = 0
  Caption = 'Peer '#25968#25454#24211
  ClientHeight = 500
  ClientWidth = 1050
  Color = clBtnFace
  Constraints.MinHeight = 340
  Constraints.MinWidth = 830
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poOwnerFormCenter
  TextHeight = 15
  object QueryPanel: TPanel
    Left = 0
    Top = 0
    Width = 1050
    Height = 92
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object PeerIdLabel: TLabel
      Left = 14
      Top = 12
      Width = 82
      Height = 15
      Caption = #30446#26631' Peer GUID'
    end
    object IPLabel: TLabel
      Left = 314
      Top = 12
      Width = 77
      Height = 15
      Caption = #36229#32423#33410#28857' IPv4'
    end
    object PortLabel: TLabel
      Left = 466
      Top = 12
      Width = 52
      Height = 15
      Caption = 'UDP '#31471#21475
    end
    object StatusLabel: TLabel
      Left = 14
      Top = 68
      Width = 26
      Height = 15
      Caption = #23601#32490
    end
    object PeerIdEdit: TEdit
      Left = 14
      Top = 34
      Width = 287
      Height = 23
      MaxLength = 38
      TabOrder = 0
      TextHint = #30041#31354#26597#35810#21015#34920
    end
    object IPEdit: TEdit
      Left = 314
      Top = 34
      Width = 138
      Height = 23
      MaxLength = 15
      TabOrder = 1
      TextHint = #30041#31354#20351#29992#37197#32622
    end
    object PortEdit: TEdit
      Left = 466
      Top = 34
      Width = 72
      Height = 23
      MaxLength = 5
      TabOrder = 2
      Text = '49152'
    end
    object QueryButton: TButton
      Left = 552
      Top = 33
      Width = 118
      Height = 26
      Action = QueryAction
      TabOrder = 3
    end
    object RefreshButton: TButton
      Left = 681
      Top = 33
      Width = 118
      Height = 26
      Action = RefreshAction
      TabOrder = 4
    end
  end
  object PeerGrid: TDBGrid
    Left = 0
    Top = 92
    Width = 1050
    Height = 408
    Align = alClient
    DataSource = PeerSource
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgTabs, dgRowSelect, dgAlwaysShowSelection, dgTitleClick, dgTitleHotTrack]
    ParentFont = False
    ReadOnly = True
    TabOrder = 1
    TitleFont.Charset = DEFAULT_CHARSET
    TitleFont.Color = clWindowText
    TitleFont.Height = 24
    TitleFont.Name = 'Segoe UI'
    TitleFont.Style = []
    Columns = <
      item
        Expanded = False
        FieldName = 'PEER_ID'
        Title.Caption = 'Peer GUID'
        Width = 265
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'PEER_NAME'
        Title.Caption = #21517#31216
        Width = 130
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'LAN_IP'
        Title.Caption = 'LAN IP'
        Width = 115
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'LAN_PORT'
        Title.Caption = 'LAN '#31471#21475
        Width = 72
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'WAN_IP'
        Title.Caption = 'WAN IP'
        Width = 115
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'WAN_PORT'
        Title.Caption = 'WAN '#31471#21475
        Width = 76
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'ADDED_AT'
        Title.Caption = #28155#21152#26102#38388
        Width = 154
        Visible = True
      end
      item
        Expanded = False
        FieldName = 'IS_FRIEND'
        Title.Caption = #22909#21451
        Width = 60
        Visible = True
      end>
  end
  object PeerSource: TDataSource
    DataSet = PeerData
    Left = 40
    Top = 120
  end
  object PeerData: TFDMemTable
    FieldDefs = <
      item
        Name = 'PEER_ID'
        DataType = ftWideString
        Size = 38
      end
      item
        Name = 'PEER_NAME'
        DataType = ftWideString
        Size = 120
      end
      item
        Name = 'LAN_IP'
        DataType = ftWideString
        Size = 15
      end
      item
        Name = 'LAN_PORT'
        DataType = ftInteger
      end
      item
        Name = 'WAN_IP'
        DataType = ftWideString
        Size = 15
      end
      item
        Name = 'WAN_PORT'
        DataType = ftInteger
      end
      item
        Name = 'ADDED_AT'
        DataType = ftDateTime
      end
      item
        Name = 'IS_FRIEND'
        DataType = ftBoolean
      end>
    IndexDefs = <>
    FetchOptions.AssignedValues = [evMode]
    FetchOptions.Mode = fmAll
    ResourceOptions.AssignedValues = [rvSilentMode]
    ResourceOptions.SilentMode = True
    UpdateOptions.AssignedValues = [uvCheckRequired, uvAutoCommitUpdates]
    UpdateOptions.CheckRequired = False
    UpdateOptions.AutoCommitUpdates = True
    StoreDefs = True
    Left = 960
    Top = 120
  end
  object ButtonActions: TActionList
    object QueryAction: TAction
      Caption = #26597#35810#24182#20837#24211
      OnExecute = QueryButtonClick
    end
    object RefreshAction: TAction
      Caption = #21047#26032#26412#22320#34920
      OnExecute = RefreshButtonClick
    end
  end
end
