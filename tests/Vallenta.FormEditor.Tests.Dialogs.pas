// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.Dialogs;

// Covers TPackageDialogForm and TRecoveryDialogForm, the package manager and
// recovery dialogs built in code: the note shown in full at every DPI and, in
// the resizable package manager, at every width; a layout built at a DPI
// being the 96 DPI layout scaled; and a stored package manager layout read
// back unchanged.
//
// Every case builds a dialog with an explicit DPI and never shows it, so the
// package list stays empty and no layout is written to the registry. The
// recovery dialog has a fixed size, and its 192 DPI cases need a desktop of
// at least 1350 x 800 pixels as the DPI-unaware test process sees it.

interface

uses
  DUnitX.TestFramework;

type
  // The package manager's note, its stored layout, and its scaled layout.
  [TestFixture]
  TPackageDialogTests = class
  public
    [Test]
    [TestCase('96 DPI', '96')]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    [TestCase('192 DPI', '192')]
    procedure TheNoteIsShownInFullAtTheNarrowestWidth(APPI: Integer);
    [Test]
    procedure ANarrowerDialogGivesTheNoteMoreRoom;
    [Test]
    [TestCase('96 DPI', '96')]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    procedure AStoredLayoutIsReadBackUnchanged(APPI: Integer);
    [Test]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    [TestCase('192 DPI', '192')]
    procedure TheButtonsAtADpiAreTheButtonsAt96Scaled(APPI: Integer);
  end;

  // The recovery dialog's note, its scaled layout, and its initial selection.
  [TestFixture]
  TRecoveryDialogTests = class
  public
    [Test]
    [TestCase('96 DPI', '96')]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    [TestCase('192 DPI', '192')]
    procedure TheNoteIsShownInFull(APPI: Integer);
    [Test]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    [TestCase('192 DPI', '192')]
    procedure TheLayoutAtADpiIsTheLayoutAt96Scaled(APPI: Integer);
    [Test]
    procedure EveryRowStartsSelected;
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Types,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ComCtrls,
  Vallenta.FormEditor.Core.Recovery,
  Vallenta.FormEditor.Shell.Layout,
  Vallenta.FormEditor.Shell.RecoveryDialog,
  Vallenta.FormEditor.Packages.ManagerDialog;

const
  // Largest difference, in pixels, between a scaled distance and the 96 DPI
  // distance times the scale; a distance is a sum of constants, each rounded
  // separately.
  ScaleTolerance = 2;
  // Captions of the package manager's buttons, Add and Remove first, as the
  // two standing above the note.
  PackageButtons: array [0 .. 3] of string = ('&Add package...',
    '&Remove package', 'OK', 'Cancel');
  RecoveryButtons: array [0 .. 2] of string = ('Recover', 'Discard', 'Close');

function ControlOf(AForm: TForm; AClass: TControlClass): TControl;
var
  I: Integer;
begin
  for I := 0 to AForm.ControlCount - 1 do
    if AForm.Controls[I] is AClass then
      Exit(AForm.Controls[I]);
  raise Exception.CreateFmt('the dialog holds no %s', [AClass.ClassName]);
end;

function ButtonOf(AForm: TForm; const ACaption: string): TButton;
var
  I: Integer;
begin
  for I := 0 to AForm.ControlCount - 1 do
    if (AForm.Controls[I] is TButton) and
       (TButton(AForm.Controls[I]).Caption = ACaption) then
      Exit(TButton(AForm.Controls[I]));
  raise Exception.CreateFmt('the dialog holds no %s button', [ACaption]);
end;

// Measured with DrawText, which the label also draws with.
function WrappedHeight(ALabel: TLabel): Integer;
var
  Canvas: TControlCanvas;
  Bounds: TRect;
begin
  Canvas := TControlCanvas.Create;
  try
    Canvas.Control := ALabel;
    Canvas.Font := ALabel.Font;
    Bounds := Rect(0, 0, ALabel.Width, 0);
    DrawText(Canvas.Handle, PChar(ALabel.Caption), -1, Bounds,
      DT_CALCRECT or DT_WORDBREAK or DT_EXPANDTABS);
    Result := Bounds.Height;
  finally
    Canvas.Free;
  end;
end;

function Scaled(AValue, APPI: Integer): Integer;
begin
  Result := MulDiv(AValue, APPI, 96);
end;

procedure AssertScaled(AAt96, AActual, APPI: Integer; const AWhat: string);
begin
  Assert.IsTrue(Abs(AActual - Scaled(AAt96, APPI)) <= ScaleTolerance,
    Format('%s %d, %d expected', [AWhat, AActual, Scaled(AAt96, APPI)]));
end;

procedure AssertAbove(AUpper, ALower: TControl; const AWhat: string);
begin
  Assert.IsTrue(AUpper.BoundsRect.Bottom <= ALower.Top, Format(
    '%s: bottom %d below top %d', [AWhat, AUpper.BoundsRect.Bottom, ALower.Top]));
end;

procedure AssertNoteShownInFull(AForm: TForm);
var
  Note: TLabel;
begin
  Note := TLabel(ControlOf(AForm, TLabel));
  Assert.IsTrue(Note.Height >= WrappedHeight(Note), Format(
    'the note is %d pixels high, its text %d', [Note.Height, WrappedHeight(Note)]));
  Assert.IsTrue((Note.Top >= 0) and (Note.BoundsRect.Right <= AForm.ClientWidth),
    'the note reaches past the client area');
end;

function NewPackageDialog(APPI: Integer): TPackageDialogForm;
begin
  Result := TPackageDialogForm.CreateNew(nil);
  try
    Result.Build(TPackageDialogForm.DefaultLayout(APPI), APPI);
  except
    Result.Free;
    raise;
  end;
end;

// The list, the Add and Remove row, the note and the OK and Cancel row lie
// in that order from top to bottom, inside the client area.
procedure AssertPackageRowsInOrder(ADialog: TPackageDialogForm);
var
  Note: TControl;
  Add: TButton;
begin
  Note := ControlOf(ADialog, TLabel);
  Add := ButtonOf(ADialog, PackageButtons[0]);
  AssertAbove(ControlOf(ADialog, TListView), Add, 'list over Add');
  AssertAbove(Add, Note, 'Add over the note');
  AssertAbove(Note, ButtonOf(ADialog, 'OK'), 'the note over OK');
  Assert.IsTrue(ButtonOf(ADialog, 'OK').BoundsRect.Bottom <= ADialog.ClientHeight,
    'OK lies below the client area');
end;

{ TPackageDialogTests }

procedure TPackageDialogTests.TheNoteIsShownInFullAtTheNarrowestWidth(
  APPI: Integer);
var
  Dialog: TPackageDialogForm;
begin
  Dialog := NewPackageDialog(APPI);
  try
    AssertNoteShownInFull(Dialog);
    AssertPackageRowsInOrder(Dialog);
    Dialog.Width := 1;
    Dialog.Height := 1;
    Assert.AreEqual<Integer>(Dialog.Constraints.MinWidth, Dialog.Width,
      'the premise: the dialog is at its narrowest');
    AssertNoteShownInFull(Dialog);
    AssertPackageRowsInOrder(Dialog);
  finally
    Dialog.Free;
  end;
end;

procedure TPackageDialogTests.ANarrowerDialogGivesTheNoteMoreRoom;
var
  Dialog: TPackageDialogForm;
  Note, List: TControl;
  NoteHeight, ListHeight: Integer;
begin
  Dialog := NewPackageDialog(96);
  try
    Note := ControlOf(Dialog, TLabel);
    List := ControlOf(Dialog, TListView);
    NoteHeight := Note.Height;
    ListHeight := List.Height;
    Dialog.Width := Dialog.Constraints.MinWidth;
    Assert.IsTrue(Note.Height > NoteHeight, Format(
      'the note kept %d pixels at the narrowest width', [Note.Height]));
    Assert.AreEqual(ListHeight - (Note.Height - NoteHeight), List.Height,
      'the list did not give up what the note took');
  finally
    Dialog.Free;
  end;
end;

// The stored size keeps the window inside a 1366 x 768 desktop at every DPI
// of the cases: Windows limits a window to the screen.
procedure TPackageDialogTests.AStoredLayoutIsReadBackUnchanged(APPI: Integer);
var
  Dialog: TPackageDialogForm;
  Stored, ReadBack: TDialogLayout;
  I: Integer;
begin
  Stored := TPackageDialogForm.DefaultLayout(APPI);
  Stored.Width := Scaled(560, APPI) - 7;
  Stored.Height := Scaled(360, APPI) - 5;
  for I := 0 to High(Stored.ColumnWidths) do
    Stored.ColumnWidths[I] := Stored.ColumnWidths[I] - 3 * I - 1;
  Dialog := TPackageDialogForm.CreateNew(nil);
  try
    Dialog.Build(Stored, APPI);
    ReadBack := Dialog.Layout;
    Assert.AreEqual(Stored.Width, ReadBack.Width, 'client width');
    Assert.AreEqual(Stored.Height, ReadBack.Height, 'client height');
    Assert.AreEqual<Integer>(Length(Stored.ColumnWidths),
      Length(ReadBack.ColumnWidths), 'column count');
    for I := 0 to High(Stored.ColumnWidths) do
      Assert.AreEqual(Stored.ColumnWidths[I], ReadBack.ColumnWidths[I],
        Format('width of column %d', [I]));
  finally
    Dialog.Free;
  end;
end;

// Built at a client size of 520 x 320 pixels at 96 DPI, whose window at 192
// DPI fits a 1366 x 768 desktop: Windows limits a window to the screen, which
// the default size at 192 DPI exceeds. Add and Remove stand above the note,
// whose height follows the font's line height rather than the scale, so they
// are measured from the note.
procedure TPackageDialogTests.TheButtonsAtADpiAreTheButtonsAt96Scaled(
  APPI: Integer);
var
  At96, AtPPI: TPackageDialogForm;
  Caption: string;
  Small, Large: TButton;
  I: Integer;

  function NewDialog(ADialogPPI: Integer): TPackageDialogForm;
  var
    Layout: TDialogLayout;
  begin
    Layout := TPackageDialogForm.DefaultLayout(ADialogPPI);
    Layout.Width := Scaled(520, ADialogPPI);
    Layout.Height := Scaled(320, ADialogPPI);
    Result := TPackageDialogForm.CreateNew(nil);
    try
      Result.Build(Layout, ADialogPPI);
    except
      Result.Free;
      raise;
    end;
  end;

  function FromNote(ADialog: TPackageDialogForm; AButton: TButton): Integer;
  begin
    Result := ControlOf(ADialog, TLabel).Top - AButton.Top;
  end;

begin
  At96 := NewDialog(96);
  AtPPI := NewDialog(APPI);
  try
    AssertScaled(At96.ClientWidth, AtPPI.ClientWidth, APPI, 'client width');
    AssertScaled(At96.ClientHeight, AtPPI.ClientHeight, APPI, 'client height');
    AssertScaled(At96.Font.Height, AtPPI.Font.Height, APPI, 'font height');
    for I := 0 to High(PackageButtons) do
    begin
      Caption := PackageButtons[I];
      Small := ButtonOf(At96, Caption);
      Large := ButtonOf(AtPPI, Caption);
      AssertScaled(Small.Left, Large.Left, APPI, Caption + ' left');
      AssertScaled(Small.Width, Large.Width, APPI, Caption + ' width');
      AssertScaled(Small.Height, Large.Height, APPI, Caption + ' height');
      if I <= 1 then
        AssertScaled(FromNote(At96, Small), FromNote(AtPPI, Large), APPI,
          Caption + ' distance from the note')
      else
        AssertScaled(At96.ClientHeight - Small.Top,
          AtPPI.ClientHeight - Large.Top, APPI,
          Caption + ' distance from the bottom edge');
    end;
  finally
    AtPPI.Free;
    At96.Free;
  end;
end;

{ TRecoveryDialogTests }

function SampleEntries: TArray<TRecoveryEntry>;
var
  I: Integer;
begin
  SetLength(Result, 3);
  for I := 0 to High(Result) do
  begin
    Result[I] := Default(TRecoveryEntry);
    Result[I].SourceFile := Format('C:\Projects\Sample\Forms\EditForm%d.dfm', [I]);
  end;
end;

function NewRecoveryDialog(APPI: Integer): TRecoveryDialogForm;
begin
  Result := TRecoveryDialogForm.CreateNew(nil);
  try
    Result.Build(SampleEntries, APPI);
  except
    Result.Free;
    raise;
  end;
end;

procedure TRecoveryDialogTests.TheNoteIsShownInFull(APPI: Integer);
var
  Dialog: TRecoveryDialogForm;
begin
  Dialog := NewRecoveryDialog(APPI);
  try
    AssertNoteShownInFull(Dialog);
    AssertAbove(ControlOf(Dialog, TLabel), ControlOf(Dialog, TListView),
      'the note over the list');
    AssertAbove(ControlOf(Dialog, TListView), ButtonOf(Dialog, 'Recover'),
      'the list over Recover');
    Assert.IsTrue(ButtonOf(Dialog, 'Close').BoundsRect.Bottom <=
      Dialog.ClientHeight, 'Close lies below the client area');
  finally
    Dialog.Free;
  end;
end;

// The list starts below the note, whose height follows the font's line
// height rather than the scale, so its top is left out.
procedure TRecoveryDialogTests.TheLayoutAtADpiIsTheLayoutAt96Scaled(
  APPI: Integer);
var
  At96, AtPPI: TRecoveryDialogForm;
  Small, Large: TListView;
  Caption: string;
  I: Integer;
begin
  At96 := NewRecoveryDialog(96);
  AtPPI := NewRecoveryDialog(APPI);
  try
    AssertScaled(At96.ClientWidth, AtPPI.ClientWidth, APPI, 'client width');
    AssertScaled(At96.Font.Height, AtPPI.Font.Height, APPI, 'font height');
    Small := TListView(ControlOf(At96, TListView));
    Large := TListView(ControlOf(AtPPI, TListView));
    AssertScaled(Small.Width, Large.Width, APPI, 'list width');
    AssertScaled(Small.Height, Large.Height, APPI, 'list height');
    for I := 0 to Small.Columns.Count - 1 do
      AssertScaled(Small.Columns[I].Width, Large.Columns[I].Width, APPI,
        Format('width of column %d', [I]));
    for Caption in RecoveryButtons do
    begin
      AssertScaled(ButtonOf(At96, Caption).Left, ButtonOf(AtPPI, Caption).Left,
        APPI, Caption + ' left');
      AssertScaled(ButtonOf(At96, Caption).Width,
        ButtonOf(AtPPI, Caption).Width, APPI, Caption + ' width');
      AssertScaled(ButtonOf(At96, Caption).Height,
        ButtonOf(AtPPI, Caption).Height, APPI, Caption + ' height');
    end;
  finally
    AtPPI.Free;
    At96.Free;
  end;
end;

procedure TRecoveryDialogTests.EveryRowStartsSelected;
var
  Dialog: TRecoveryDialogForm;
  List: TListView;
begin
  Dialog := NewRecoveryDialog(96);
  try
    List := TListView(ControlOf(Dialog, TListView));
    Assert.AreEqual(3, List.Items.Count, 'rows');
    Assert.AreEqual(3, List.SelCount, 'selected rows');
    Assert.AreEqual('EditForm1.dfm', List.Items[1].Caption, 'file of row 1');
    Assert.IsTrue(ButtonOf(Dialog, 'Recover').Enabled,
      'Recover is disabled with every row selected');
  finally
    Dialog.Free;
  end;
end;

end.
