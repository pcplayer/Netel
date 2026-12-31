object MdNetelLocal: TMdNetelLocal
  Height = 310
  Width = 610
  object LocalConnection: TFDConnection
    Params.Strings = (
      'CharacterSet=UTF8'
      'DriverID=FB')
    LoginPrompt = False
    Left = 64
    Top = 24
  end
  object QryInsertAccountMessage: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      'insert into NETEL_ACCOUNT_MESSAGE'
      
        '(MESSAGE_ID,AUTHOR_ACCOUNT,TARGET_ACCOUNT,AUTHOR_PEER,SENT_AT,BO' +
        'DY,WIRE,LOCAL_SEQ,GROUP_ID,GROUP_REVISION) values (:MESSAGE,:SEN' +
        'DER,:TARGET,:AUTHOR,:SENTAT,:BODY,:WIRE,next value for CHAT_SEND' +
        '_SEQUENCE,:GROUP,:REVISION)')
    Left = 64
    Top = 112
    ParamData = <
      item
        Name = 'MESSAGE'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'SENDER'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'TARGET'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'AUTHOR'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'SENTAT'
        DataType = ftLargeint
        ParamType = ptInput
      end
      item
        Name = 'BODY'
        DataType = ftWideMemo
        ParamType = ptInput
      end
      item
        Name = 'WIRE'
        DataType = ftWideMemo
        ParamType = ptInput
      end
      item
        Name = 'GROUP'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'REVISION'
        DataType = ftLargeint
        ParamType = ptInput
      end>
  end
  object QryWriteAccountGroup: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      'update or insert into NETEL_ACCOUNT_GROUP'
      '(GROUP_ID,OWNER_ID,GROUP_NAME,REVISION,CLOSED,WIRE) values'
      
        '(:GROUP,:OWNER,:NAME,:REVISION,:CLOSED,:WIRE) matching (GROUP_ID' +
        ')')
    Left = 248
    Top = 112
    ParamData = <
      item
        Name = 'GROUP'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'OWNER'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'NAME'
        DataType = ftWideString
        ParamType = ptInput
        Size = 120
      end
      item
        Name = 'REVISION'
        DataType = ftLargeint
        ParamType = ptInput
      end
      item
        Name = 'CLOSED'
        DataType = ftSmallint
        ParamType = ptInput
      end
      item
        Name = 'WIRE'
        DataType = ftWideMemo
        ParamType = ptInput
      end>
  end
  object QryWriteAccount: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      
        'update or insert into NETEL_ACCOUNT (ACCOUNT_ID,ACCOUNT_NAME,PUB' +
        'LIC_KEY) values'
      '(:ACCOUNT,:NAME,:KEY) matching (ACCOUNT_ID)')
    Left = 432
    Top = 112
    ParamData = <
      item
        Name = 'ACCOUNT'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'NAME'
        DataType = ftWideString
        ParamType = ptInput
        Size = 120
      end
      item
        Name = 'KEY'
        DataType = ftWideString
        ParamType = ptInput
        Size = 44
      end>
  end
  object QryInsertPeer: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      'insert into P2P_PEER (PEER_ID,PEER_NAME) values (:PEER,:NAME)')
    Left = 64
    Top = 200
    ParamData = <
      item
        Name = 'PEER'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'NAME'
        DataType = ftWideString
        ParamType = ptInput
        Size = 120
      end>
  end
  object QryUpdateAccountName: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      
        'update NETEL_ACCOUNT set ACCOUNT_NAME=:NAME where ACCOUNT_ID=:AC' +
        'COUNT')
    Left = 248
    Top = 200
    ParamData = <
      item
        Name = 'NAME'
        DataType = ftWideString
        ParamType = ptInput
        Size = 120
      end
      item
        Name = 'ACCOUNT'
        DataType = ftFixedWideChar
        ParamType = ptInput
        Size = 38
      end>
  end
  object QryWriteCategory: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      
        'update or insert into BLOG_CATEGORY (CATEGORY_ID, CATEGORY_NAME,' +
        ' IS_PUBLIC, VISIBILITY)'
      'values (:ID, :NAME, :PUBLIC, :VISIBLE) matching (CATEGORY_ID)')
    Left = 432
    Top = 200
    ParamData = <
      item
        Name = 'ID'
        DataType = ftWideString
        ParamType = ptInput
        Size = 38
      end
      item
        Name = 'NAME'
        DataType = ftWideString
        ParamType = ptInput
        Size = 80
      end
      item
        Name = 'PUBLIC'
        DataType = ftBoolean
        ParamType = ptInput
      end
      item
        Name = 'VISIBLE'
        DataType = ftSmallint
        ParamType = ptInput
      end>
  end
  object QryCategories: TFDQuery
    Connection = LocalConnection
    SQL.Strings = (
      'select CATEGORY_ID, CATEGORY_NAME,'
      
        'coalesce(C.VISIBILITY, case when C.IS_PUBLIC then 1 else 0 end) ' +
        'as DISPLAY_SCOPE'
      
        'from BLOG_CATEGORY C order by case when CATEGORY_ID = :PRIVATE_I' +
        'D'
      'then 1 else 0 end, CATEGORY_NAME')
    Left = 248
    Top = 24
    ParamData = <
      item
        Name = 'PRIVATE_ID'
        DataType = ftWideString
        ParamType = ptInput
        Size = 38
      end>
    object QryCategoriesCATEGORY_ID: TWideStringField
      FieldName = 'CATEGORY_ID'
      Required = True
      Size = 38
    end
    object QryCategoriesCATEGORY_NAME: TWideStringField
      FieldName = 'CATEGORY_NAME'
      Required = True
      Size = 80
    end
    object QryCategoriesDISPLAY_SCOPE: TIntegerField
      FieldName = 'DISPLAY_SCOPE'
    end
  end
end
