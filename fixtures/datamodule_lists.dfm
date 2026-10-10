object SampleModule: TSampleModule
  Height = 480
  Width = 640
  object Clock: TTimer
    Left = 48
    Top = 32
  end
  object Actions: TActionList
    Left = 144
    Top = 32
    object RefreshAction: TAction
      Caption = 'Refresh'
    end
  end
  object Images: TImageList
    Left = 240
    Top = 32
  end
end
