inherited VfiOverridesForm: TVfiOverrides
  Caption = 'Overrides In A Descendant'
  TextHeight = 15
  inherited BaseButton: TButton
    BogusFutureProperty = 42
    OnClick = BaseButtonClick
    OnEnter = BaseButtonEnter
  end
  inherited BaseEdit: TEdit
    OnChange = BaseEditChange
  end
  object ChildEdit: TEdit
    Left = 24
    Top = 120
    Width = 240
    Height = 23
    TabOrder = 2
    Text = 'Added by the child'
  end
end
