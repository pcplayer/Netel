object NetelPeerDatabasePage: TNetelPeerDatabasePage
  Left = 0
  Top = 0
  Width = 1050
  Height = 500
  TabOrder = 0
  object QueryPanel: TPanel
    Left = 0
    Top = 0
    Width = 1050
    Height = 212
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
      Left = 301
      Top = 12
      Width = 77
      Height = 15
      Caption = #36229#32423#33410#28857' IPv4'
    end
    object PortLabel: TLabel
      Left = 437
      Top = 12
      Width = 52
      Height = 15
      Caption = 'UDP '#31471#21475
    end
    object StatusLabel: TLabel
      Left = 14
      Top = 188
      Width = 26
      Height = 15
      Caption = #23601#32490
    end
    object NodeIdLabel: TLabel
      Left = 14
      Top = 102
      Width = 82
      Height = 15
      Caption = #36229#32423#33410#28857' GUID'
    end
    object NodeIPLabel: TLabel
      Left = 301
      Top = 102
      Width = 77
      Height = 15
      Caption = #36229#32423#33410#28857' IPv4'
    end
    object NodePortLabel: TLabel
      Left = 437
      Top = 102
      Width = 52
      Height = 15
      Caption = 'UDP '#31471#21475
    end
    object PeerIdEdit: TDaisyTextInput
      Left = 14
      Top = 34
      Width = 274
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 0
      TabStop = True
      Text = ''
      Placeholder = #30041#31354#26597#35810#21015#34920
      MaxLength = 38
    end
    object IPEdit: TDaisyTextInput
      Left = 301
      Top = 34
      Width = 122
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 1
      TabStop = True
      Text = ''
      Placeholder = #30041#31354#20351#29992#37197#32622
      MaxLength = 15
    end
    object PortEdit: TDaisyTextInput
      Left = 437
      Top = 34
      Width = 84
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 2
      TabStop = True
      Text = '49152'
      MaxLength = 5
    end
    object QueryButton: TDaisyButton
      Left = 14
      Top = 63
      Width = 118
      Height = 26
      Cursor = crHandPoint
      ParentShowHint = False
      ShowHint = True
      TabOrder = 3
      TabStop = True
      Style = dsSoft
      Action = QueryAction
      Caption = #26597#35810#24182#20837#24211
    end
    object RefreshButton: TDaisyButton
      Left = 142
      Top = 63
      Width = 118
      Height = 26
      Cursor = crHandPoint
      ParentShowHint = False
      ShowHint = True
      TabOrder = 4
      TabStop = True
      Style = dsSoft
      Action = RefreshAction
      Caption = #21047#26032#26412#22320#34920
    end
    object NodeIdEdit: TDaisyTextInput
      Left = 14
      Top = 123
      Width = 274
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 5
      TabStop = True
      Text = ''
      Placeholder = #21487#36890#36807#22320#22336#35782#21035
      MaxLength = 38
    end
    object NodeIPEdit: TDaisyTextInput
      Left = 301
      Top = 123
      Width = 122
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 6
      TabStop = True
      Text = ''
      MaxLength = 15
    end
    object NodePortEdit: TDaisyTextInput
      Left = 437
      Top = 123
      Width = 84
      Height = 24
      Cursor = crIBeam
      SizeKind = dzXS
      TabOrder = 7
      TabStop = True
      Text = ''
      MaxLength = 5
    end
    object IdentifyNodeButton: TDaisyButton
      Left = 14
      Top = 152
      Width = 103
      Height = 26
      Cursor = crHandPoint
      ContentPadding = 8
      ParentShowHint = False
      ShowHint = True
      TabOrder = 8
      TabStop = True
      Style = dsSoft
      Action = IdentifyNodeAction
      Caption = #35782#21035' GUID'
    end
    object SaveNodeButton: TDaisyButton
      Left = 125
      Top = 152
      Width = 113
      Height = 26
      Cursor = crHandPoint
      ContentPadding = 8
      ParentShowHint = False
      ShowHint = True
      TabOrder = 9
      TabStop = True
      Style = dsSoft
      Action = SaveNodeAction
      Caption = #20445#23384#36229#32423#33410#28857
    end
    object LoadNodeButton: TDaisyButton
      Left = 246
      Top = 152
      Width = 113
      Height = 26
      Cursor = crHandPoint
      ContentPadding = 8
      ParentShowHint = False
      ShowHint = True
      TabOrder = 10
      TabStop = True
      Style = dsSoft
      Action = LoadNodeAction
      Caption = #36733#20837#25152#36873' Peer'
    end
    object UnmarkNodeButton: TDaisyButton
      Left = 367
      Top = 152
      Width = 154
      Height = 26
      Cursor = crHandPoint
      ContentPadding = 8
      ParentShowHint = False
      ShowHint = True
      TabOrder = 11
      TabStop = True
      Style = dsSoft
      Action = UnmarkNodeAction
      Caption = #21462#28040#36229#32423#33410#28857#26631#35760
    end
  end
  object PeerGrid: TDBGrid
    Left = 0
    Top = 212
    Width = 1050
    Height = 288
    Align = alClient
    BorderStyle = bsNone
    DataSource = PeerSource
    Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgTabs, dgRowSelect, dgAlwaysShowSelection, dgTitleClick, dgTitleHotTrack]
    ReadOnly = True
    TabOrder = 1
    TitleFont.Charset = DEFAULT_CHARSET
    TitleFont.Color = clWindowText
    TitleFont.Height = -12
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
        FieldName = 'IS_SUPER_NODE'
        Title.Caption = #36229#32423#33410#28857
        Width = 77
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
    OnDataChange = PeerSourceDataChange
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
      end
      item
        Name = 'IS_SUPER_NODE'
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
      Hint = #20174#25351#23450#30340#36229#32423#33410#28857#26597#35810' Peer '#24182#20837#24211
      OnExecute = QueryButtonClick
    end
    object RefreshAction: TAction
      Caption = #21047#26032#26412#22320#34920
      Hint = #37325#26032#35835#21462#26412#22320' Peer '#25968#25454#24211
      OnExecute = RefreshButtonClick
    end
    object IdentifyNodeAction: TAction
      Caption = #35782#21035' GUID'
      Hint = #36890#36807#24403#21069' IPv4 '#21644' UDP '#31471#21475#35782#21035#23545#31471' GUID'
      OnExecute = IdentifyNodeActionExecute
    end
    object SaveNodeAction: TAction
      Caption = #20445#23384#36229#32423#33410#28857
      Hint = #20445#23384#36825#20010' GUID '#30340#22320#22336#24182#26631#35760#20026#36229#32423#33410#28857
      OnExecute = SaveNodeActionExecute
    end
    object LoadNodeAction: TAction
      Caption = #36733#20837#25152#36873' Peer'
      Enabled = False
      Hint = #20351#29992#25152#36873' Peer '#30340' GUID '#21644' WAN '#22320#22336#22635#20889#32534#36753#21306
      OnExecute = LoadNodeActionExecute
    end
    object UnmarkNodeAction: TAction
      Caption = #21462#28040#36229#32423#33410#28857#26631#35760
      Enabled = False
      Hint = #21462#28040#25152#36873' Peer '#30340#36229#32423#33410#28857#26631#35760#65292#20445#30041' Peer '#35760#24405
      OnExecute = UnmarkNodeActionExecute
    end
  end
end
