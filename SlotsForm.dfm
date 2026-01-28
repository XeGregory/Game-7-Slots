object FormSlots: TFormSlots
  Left = 0
  Top = 0
  BorderIcons = [biSystemMenu]
  Caption = '7 Slots'
  ClientHeight = 424
  ClientWidth = 578
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poDesktopCenter
  OnCreate = FormCreate
  TextHeight = 15
  object PaintBox: TPaintBox
    Left = 0
    Top = 0
    Width = 578
    Height = 424
    Align = alClient
    OnPaint = PaintBoxPaint
    ExplicitLeft = 160
    ExplicitTop = 96
    ExplicitWidth = 105
    ExplicitHeight = 105
  end
  object TimerSpin: TTimer
    OnTimer = TimerSpinTimer
    Left = 24
    Top = 16
  end
end
