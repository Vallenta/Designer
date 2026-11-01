object ExplicitBoundsForm: TExplicitBoundsForm
  Left = 0
  Top = 0
  Caption = 'Explicit Bounds'
  ClientHeight = 400
  ClientWidth = 600
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  TextHeight = 15
  object ToolPanel: TPanel
    Left = 0
    Top = 0
    Width = 600
    Height = 41
    Align = alTop
    TabOrder = 0
    ExplicitWidth = 480
  end
  object BodyPanel: TPanel
    Left = 0
    Top = 41
    Width = 600
    Height = 359
    Align = alClient
    TabOrder = 1
    ExplicitLeft = 8
    ExplicitTop = 48
    ExplicitWidth = 465
    ExplicitHeight = 244
    DesignSize = (
      600
      359)
    object NotesMemo: TMemo
      Left = 16
      Top = 16
      Width = 260
      Height = 327
      Anchors = [akLeft, akTop, akBottom]
      TabOrder = 0
      ExplicitHeight = 212
    end
    object MyGrid: TMyGrid
      Left = 300
      Top = 16
      Width = 259
      Height = 327
      Anchors = [akLeft, akTop, akBottom]
      TabOrder = 1
      Columns = <>
      OnGetDataValues = MyGridGetDataValues
      ExplicitHeight = 212
    end
  end
end
