object NetelNavigation: TNetelNavigation
  Width = 64
  Height = 650
  ParentBackground = False
  Color = 16250871
  object AvatarImage: TImage
    Left = 12
    Top = 10
    Width = 40
    Height = 40
    Proportional = True
    Stretch = True
  end
  object MessagesButton: TNetelNavButton
    Tag = 0
    Left = 8
    Top = 55
    Width = 48
    Height = 48
    Hint = #28040#24687
    ShowHint = True
    Style = dsGhost
    SVG.Strings = (
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" s' +
      'troke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M20 8a3.6 3.6 0 0 0-3.6-3.6H7.6A3.6 3.6 0 0 0 4 8v12l4.7-3.8h7.7A3.6 3.6 0 0 0 20 12.6Z' +
      '"/>'
      '<path d="M8.2 8.2h7.4"/>'
      '<path d="M8.2 11.8h4.4"/>'
      '</svg>')
    OnClick = Navigate
    OnMouseLeave = RepaintBackground
  end
  object ContactsButton: TNetelNavButton
    Tag = 1
    Left = 8
    Top = 107
    Width = 48
    Height = 48
    Hint = #32852#31995#20154
    ShowHint = True
    Style = dsGhost
    SVG.Strings = (
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" s' +
      'troke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M15.5 7.9a3.5 3.5 0 1 1-7 0 3.5 3.5 0 0 1 7 0Z"/>'
      '<path d="M5 20.2v-1a5.1 5.1 0 0 1 5.1-5.1h3.8a5.1 5.1 0 0 1 5.1 5.1v1"/>'
      '</svg>')
    OnClick = Navigate
    OnMouseLeave = RepaintBackground
  end
  object FilesButton: TNetelNavButton
    Tag = 2
    Left = 8
    Top = 159
    Width = 48
    Height = 48
    Hint = #25991#20214
    ShowHint = True
    Style = dsGhost
    SVG.Strings = (
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" s' +
      'troke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M3.6 16.7V7.8a2.3 2.3 0 0 1 2.3-2.3h3.3c.7 0 1.3.3 1.8.7l1.6 1.6h5.5a2.3 2.3 0 0 1 2.3 ' +
      '2.3v6.6a2.3 2.3 0 0 1-2.3 2.3H5.9a2.3 2.3 0 0 1-2.3-2.3Z"/>'
      '</svg>')
    OnClick = Navigate
    OnMouseLeave = RepaintBackground
  end
  object BlogButton: TNetelNavButton
    Tag = 3
    Left = 8
    Top = 211
    Width = 48
    Height = 48
    Hint = 'Blog'
    ShowHint = True
    Style = dsGhost
    SVG.Strings = (
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" s' +
      'troke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M7.6 4h8.8a2.4 2.4 0 0 1 2.4 2.4v13.2a2.4 2.4 0 0 1-2.4 2.4H7.6a2.4 2.4 0 0 1-2.4-2.4V6' +
      '.4A2.4 2.4 0 0 1 7.6 4Z"/>'
      '<path d="M8.4 7.6h7.2"/>'
      '<path d="M8.4 11.2h4.6"/>'
      '<path d="M6.4 17.2h11.2"/>'
      '</svg>')
    OnClick = Navigate
    OnMouseLeave = RepaintBackground
  end
  object ToolsButton: TNetelNavButton
    Tag = 4
    Left = 8
    Top = 263
    Width = 48
    Height = 48
    Hint = #35774#32622
    ShowHint = True
    Style = dsGhost
    SVG.Strings = (
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" s' +
      'troke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M18.36 14.58A1.42 1.42 0 0 0 18.65 16.15L18.7 16.2A1.72 1.72 0 0 1 18.7 18.63A1.72 1.72' +
      ' 0 0 1 16.27 18.63L16.21 18.58A1.42 1.42 0 0 0 14.65 18.3A1.42 1.42 0 0 0 13.79 19.59V19.74A1.72' +
      ' 1.72 0 0 1 12.07 21.46A1.72 1.72 0 0 1 10.35 19.74V19.66A1.42 1.42 0 0 0 9.42 18.36A1.42 1.42 0' +
      ' 0 0 7.85 18.65L7.8 18.7A1.72 1.72 0 0 1 5.37 18.7A1.72 1.72 0 0 1 5.37 16.27L5.42 16.21A1.42 1.' +
      '42 0 0 0 5.7 14.65A1.42 1.42 0 0 0 4.41 13.79H4.26A1.72 1.72 0 0 1 2.54 12.07A1.72 1.72 0 0 1 4.' +
      '26 10.35H4.34A1.42 1.42 0 0 0 5.64 9.42A1.42 1.42 0 0 0 5.35 7.85L5.3 7.8A1.72 1.72 0 0 1 5.3 5.' +
      '37A1.72 1.72 0 0 1 7.73 5.37L7.79 5.42A1.42 1.42 0 0 0 9.35 5.7H9.42A1.42 1.42 0 0 0 10.28 4.41V' +
      '4.26A1.72 1.72 0 0 1 12 2.54A1.72 1.72 0 0 1 13.72 4.26V4.34A1.42 1.42 0 0 0 14.58 5.64A1.42 1.4' +
      '2 0 0 0 16.15 5.35L16.2 5.3A1.72 1.72 0 0 1 18.63 5.3A1.72 1.72 0 0 1 18.63 7.73L18.58 7.79A1.42' +
      ' 1.42 0 0 0 18.3 9.35V9.42A1.42 1.42 0 0 0 19.59 10.28H19.74A1.72 1.72 0 0 1 21.46 12A1.72 1.72 ' +
      '0 0 1 19.74 13.72H19.66A1.42 1.42 0 0 0 18.36 14.58Z"/>'
      '<path d="M14.9 12a2.9 2.9 0 1 1-5.8 0 2.9 2.9 0 0 1 5.8 0Z"/>'
      '</svg>')
    OnClick = Navigate
    OnMouseLeave = RepaintBackground
  end
end
