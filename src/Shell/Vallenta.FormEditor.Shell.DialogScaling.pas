// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Shell.DialogScaling;

// Scaling, placement and text measurement for dialogs built in code rather
// than from a form resource. A form made with CreateNew counts as 96 DPI while
// its font is sized for the system DPI; ScaleNewForm brings both to the DPI of
// the monitor showing the dialog, after which every position is given in
// pixels at 96 DPI through ScaleValue. Main thread only.

interface

uses
  System.Types,
  Vcl.StdCtrls,
  Vcl.Forms;

const
  // Layout shared by the dialogs built in code, in pixels at 96 DPI.
  DialogMargin = 12;
  ButtonHeight = 25;
  // Between two buttons standing side by side.
  ButtonGap = 8;

// The monitor on which ShowModal places ADialog: with DefaultMonitor
// dmActiveForm the active form's, and the dialog's own when there is no main
// form or no active form. The dialog's own monitor is read from its window,
// which this creates.
function ShownMonitor(ADialog: TForm): TMonitor;
// Scales AForm, made with CreateNew and holding no control yet, to APPI.
// Font.PixelsPerInch is not set to 96: on 11.3 a child font converts through
// the point size when the two PixelsPerInch values differ, and comes out
// larger than the form's.
procedure ScaleNewForm(AForm: TForm; APPI: Integer);
// Sets Position to poDesigned and centers AForm on AMonitor's work area at its
// current size. Called before the window exists and again once its size is
// final: poDefault, poDefaultPosOnly and poScreenCenter create the window on
// the primary monitor, and a window moved to a monitor of another DPI keeps
// its outer size and loses client area to the larger frame.
procedure CenterOn(AForm: TForm; AMonitor: TMonitor);
// Reduces AForm's width and height to those of AWorkArea where they exceed
// them.
procedure FitInto(AForm: TForm; const AWorkArea: TRect);
// Fits AForm into AMonitor's work area and centers it there. Called once the
// dialog is built, before ShowModal.
procedure PlaceOn(AForm: TForm; AMonitor: TMonitor);
// Height in pixels of ALabel's caption wrapped at ALabel's width, in ALabel's
// font and with its ShowAccelChar setting. ALabel needs a parent, whose window
// this creates when it has none.
function WrappedTextHeight(ALabel: TLabel): Integer;

implementation

uses
  Winapi.Windows,
  System.Math,
  Vcl.Graphics,
  Vcl.Controls;

function ShownMonitor(ADialog: TForm): TMonitor;
begin
  if (Application.MainForm <> nil) and (Screen.ActiveCustomForm <> nil) then
    Result := Screen.ActiveCustomForm.Monitor
  else
    Result := ADialog.Monitor;
end;

procedure ScaleNewForm(AForm: TForm; APPI: Integer);
begin
  AForm.Font.Height := MulDiv(AForm.Font.Height, USER_DEFAULT_SCREEN_DPI,
    AForm.Font.PixelsPerInch);
  AForm.ScaleForPPI(APPI);
end;

procedure CenterOn(AForm: TForm; AMonitor: TMonitor);
var
  Area: TRect;
begin
  Area := AMonitor.WorkareaRect;
  AForm.Position := poDesigned;
  AForm.SetBounds(Area.Left + (Area.Width - AForm.Width) div 2,
    Area.Top + (Area.Height - AForm.Height) div 2, AForm.Width, AForm.Height);
end;

procedure FitInto(AForm: TForm; const AWorkArea: TRect);
begin
  AForm.Width := Min(AForm.Width, AWorkArea.Width);
  AForm.Height := Min(AForm.Height, AWorkArea.Height);
end;

procedure PlaceOn(AForm: TForm; AMonitor: TMonitor);
begin
  FitInto(AForm, AMonitor.WorkareaRect);
  CenterOn(AForm, AMonitor);
end;

function WrappedTextHeight(ALabel: TLabel): Integer;
var
  Canvas: TControlCanvas;
  Bounds: TRect;
  Flags: Cardinal;
begin
  Flags := DT_CALCRECT or DT_WORDBREAK or DT_EXPANDTABS;
  if not ALabel.ShowAccelChar then
    Flags := Flags or DT_NOPREFIX;
  Canvas := TControlCanvas.Create;
  try
    Canvas.Control := ALabel;
    Canvas.Font := ALabel.Font;
    Bounds := Rect(0, 0, ALabel.Width, 0);
    DrawText(Canvas.Handle, PChar(ALabel.Caption), -1, Bounds, Flags);
    Result := Bounds.Height;
  finally
    Canvas.Free;
  end;
end;

end.
