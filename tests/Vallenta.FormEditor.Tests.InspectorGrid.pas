// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.InspectorGrid;

// The inspector grid's response to the mouse wheel (GitHub issue #21): the
// rows of a panel in a TPropertyGrid, in a window shown at the bottom of the
// z-order without taking the activation. The wheel is sent as WM_MOUSEWHEEL
// to the grid's window and passes through the VCL's routing from there.

interface

uses
  DUnitX.TestFramework;

type
  // The wheel scrolling the rows without changing the selected row.
  [TestFixture]
  TInspectorGridTests = class
  public
    [Test]
    procedure TheWheelDownScrollsWithoutMovingTheSelection;
    [Test]
    procedure TheWheelUpScrollsWithoutMovingTheSelection;
    // 144 PPI is the first scale at which the grid lines between rows are
    // wider than GridLineWidth.
    [TestCase('At96PPI', '96')]
    [TestCase('At144PPI', '144')]
    procedure AnOpenEditorScrollsWithItsRow(APixelsPerInch: Integer);
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Classes,
  System.SysUtils,
  System.Types,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Inspector.PropertyModel,
  Vallenta.FormEditor.Inspector.Grid,
  Vallenta.FormEditor.Tests.Environment;

const
  // Rows shown by the grid at once at 96 PPI; a panel publishes more than
  // three times as many events and properties.
  ShownRows = 8;

type
  // Top-level window holding the grid. WS_EX_NOACTIVATE keeps showing it from
  // taking the activation.
  TGridWindow = class(TForm)
  protected
    procedure CreateParams(var Params: TCreateParams); override;
  end;

  // The rows of one panel in a TPropertyGrid of a shown TGridWindow.
  TGridSession = record
    Document: TDesignDocument;
    Log: TDesignLog;
    Designer: TFormDesigner;
    Control: TPanel;
    Model: TPropertyModel;
    GridWindow: TGridWindow;
    Grid: TPropertyGrid;
    // AEvents selects the Events rows, otherwise the Properties rows; the
    // window is scaled to APixelsPerInch before the rows are shown.
    procedure Build(AEvents: Boolean; APixelsPerInch: Integer = 96);
    procedure Release;
    // One notch is WHEEL_DELTA; a negative delta turns the wheel towards the
    // user.
    procedure Wheel(ADelta: Integer);
    // The overlay text editor of the grid; nil while none is shown.
    function OpenEditor: TEdit;
  end;

procedure TGridWindow.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_NOACTIVATE;
end;

procedure TGridSession.Build(AEvents: Boolean; APixelsPerInch: Integer);
begin
  BeginDesignerSession;
  Log := TDesignLog.Create;
  Document := CreateDesignDocument(drForm);
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  Control := TPanel.Create(Document.Root);
  Control.Parent := Document.HostForm;
  Control.SetBounds(10, 10, 100, 50);
  Model := TPropertyModel.Create;
  Model.Log := Log;
  Model.BuildMany([TPersistent(Control)], Document.Root, Designer.EventMap,
    AEvents, Designer.HostDesigner);
  GridWindow := TGridWindow.CreateNew(nil);
  Grid := TPropertyGrid.Create(GridWindow);
  Grid.Parent := GridWindow;
  Grid.SetBounds(0, 0, 300, ShownRows * (Grid.DefaultRowHeight + 1));
  if APixelsPerInch <> GridWindow.PixelsPerInch then
    GridWindow.ScaleForPPI(APixelsPerInch);
  Grid.ShowModel(Model);
  GridWindow.Visible := True;
  SetWindowPos(GridWindow.Handle, HWND_BOTTOM, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
end;

procedure TGridSession.Release;
begin
  Grid.CancelEdit;
  FreeAndNil(GridWindow);
  FreeAndNil(Model);
  FreeAndNil(Designer);
  FreeDesignDocument(Document);
  FreeAndNil(Log);
end;

procedure TGridSession.Wheel(ADelta: Integer);
var
  Spot: TPoint;
begin
  Spot := Grid.ClientToScreen(
    Point(Grid.ClientWidth div 2, Grid.ClientHeight div 2));
  SendMessage(Grid.Handle, WM_MOUSEWHEEL, MakeWParam(0, Word(SmallInt(ADelta))),
    MakeLParam(Word(Spot.X), Word(Spot.Y)));
end;

function TGridSession.OpenEditor: TEdit;
var
  I: Integer;
begin
  for I := 0 to Grid.ControlCount - 1 do
    if (Grid.Controls[I] is TEdit) and Grid.Controls[I].Visible then
      Exit(TEdit(Grid.Controls[I]));
  Result := nil;
end;

{ TInspectorGridTests }

procedure TInspectorGridTests.TheWheelDownScrollsWithoutMovingTheSelection;
var
  Session: TGridSession;
begin
  Session.Build(True);
  try
    Assert.IsTrue(Session.Grid.RowCount > 3 * Session.Grid.VisibleRowCount,
      Format('the premise: %d event rows against %d shown',
        [Session.Grid.RowCount, Session.Grid.VisibleRowCount]));
    Session.Grid.Row := 3;
    Assert.AreEqual(0, Session.Grid.TopRow, 'the premise: the first row on top');

    Session.Wheel(-WHEEL_DELTA);

    Assert.AreEqual(3, Session.Grid.Row,
      'the wheel moved the selected row');
    Assert.IsTrue(Session.Grid.TopRow > 0, 'the wheel did not scroll the rows');
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.TheWheelUpScrollsWithoutMovingTheSelection;
var
  Session: TGridSession;
begin
  Session.Build(True);
  try
    Session.Grid.Row := 10;
    Session.Grid.TopRow := 8;
    Assert.AreEqual(10, Session.Grid.Row, 'the premise: row 10 selected');
    Assert.AreEqual(8, Session.Grid.TopRow, 'the premise: row 8 on top');

    Session.Wheel(WHEEL_DELTA);

    Assert.AreEqual(10, Session.Grid.Row,
      'the wheel moved the selected row');
    Assert.IsTrue(Session.Grid.TopRow < 8, 'the wheel did not scroll the rows');
  finally
    Session.Release;
  end;
end;

// The rows are wheeled to the end and back to the start. At each notch the
// editor lies over the value cell of its row while that row is in view, and
// outside the client area otherwise; the typed text stays unapplied
// throughout. A key in the editor then scrolls its row back into view.
procedure TInspectorGridTests.AnOpenEditorScrollsWithItsRow(
  APixelsPerInch: Integer);
const
  // Towards the last row first, then back to the first.
  Directions: array[0..1] of Integer = (-WHEEL_DELTA, WHEEL_DELTA);
var
  Session: TGridSession;
  Edited, Notches: Integer;
  Editor: TEdit;
  Delta: Integer;

  procedure AssertOnItsRow;
  var
    Cell: TRect;
  begin
    Assert.AreEqual(Edited, Session.Grid.Row, 'the wheel moved the selected row');
    Assert.IsTrue(Session.OpenEditor = Editor, 'the wheel closed the editor');
    Assert.AreEqual('x', Editor.Text, 'the wheel changed the typed text');
    if (Edited >= Session.Grid.TopRow) and
       (Edited < Session.Grid.TopRow + Session.Grid.VisibleRowCount) then
    begin
      Cell := Session.Grid.CellRect(1, Edited);
      Assert.AreEqual(Cell.Top + 2, Editor.Top, Format(
        'the editor is not on its row, %d on top', [Session.Grid.TopRow]));
    end
    else
      Assert.IsFalse(Editor.BoundsRect.IntersectsWith(Session.Grid.ClientRect),
        Format('the editor of a row out of view lies over another row, %d on top',
          [Session.Grid.TopRow]));
  end;

begin
  Session.Build(False, APixelsPerInch);
  try
    Assert.AreEqual(APixelsPerInch, Session.GridWindow.PixelsPerInch,
      'the premise: the window is scaled');
    if APixelsPerInch >= 144 then
      Assert.IsTrue(Session.Grid.CellRect(1, 1).Top -
        Session.Grid.CellRect(1, 0).Top >
        Session.Grid.DefaultRowHeight + Session.Grid.GridLineWidth,
        'the premise: the grid lines between rows are scaled');
    Assert.IsTrue(Session.Grid.SelectRowNamed('Hint'),
      'the premise: the panel shows a Hint row');
    Edited := Session.Grid.Row;
    Assert.IsTrue(Session.Grid.BeginTypedEdit('x'),
      'the premise: a key opens the editor');
    Editor := Session.OpenEditor;
    Assert.IsNotNull(Editor, 'the premise: the text editor is shown');
    AssertOnItsRow;

    for Delta in Directions do
    begin
      Notches := 0;
      repeat
        Session.Wheel(Delta);
        AssertOnItsRow;
        Inc(Notches);
      until (Notches = Session.Grid.RowCount) or
        ((Delta < 0) and
         (Session.Grid.TopRow = Session.Grid.RowCount - Session.Grid.VisibleRowCount)) or
        ((Delta > 0) and (Session.Grid.TopRow = 0));
    end;
    Assert.AreEqual(0, Session.Grid.TopRow, 'the wheel did not return to the top');
    Assert.IsTrue(Edited >= Session.Grid.VisibleRowCount,
      'the premise: the edited row is out of view');

    SendMessage(Editor.Handle, WM_KEYDOWN, VK_RIGHT, 0);
    Assert.IsTrue(Session.Grid.TopRow > 0,
      'a key in the editor left its row out of view');
    AssertOnItsRow;
    Assert.AreEqual('', Session.Model[Edited].ValueText,
      'the wheel applied the typed text');
  finally
    Session.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TInspectorGridTests);

end.
