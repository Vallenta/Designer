// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.InspectorSelection;

// The grids of the object inspector across a selection change (GitHub issue
// #28): an inspector frame attached to the designer of a form root with two
// buttons, a label and a timer, in a window shown at the bottom of the z-order
// without taking the activation. The selection changes through
// TFormDesigner.SelectComponent, the call reached by a click on the design
// surface. One case moves the system cursor and puts it back afterwards.

interface

uses
  DUnitX.TestFramework;

type
  // Expansion and current row of the Properties and Events grids after the
  // designer selects another component.
  [TestFixture]
  TInspectorSelectionTests = class
  public
    // Font expanded with the first button selected, then the second button
    // selected.
    [Test]
    procedure AnExpandedRowStaysExpandedOnASelectionChange;
    // Name below Font current with the first button selected, then the second
    // button selected.
    [Test]
    procedure TheSelectedRowStaysOnItsPropertyOnASelectionChange;
    // Font expanded on the first button and collapsed on the second, then the
    // first button selected again.
    [Test]
    procedure ACollapsedRowStaysCollapsedOnASelectionChange;
    // Font expanded on the first button, then the timer selected, which has no
    // Font, then the second button selected.
    [Test]
    procedure AnExpandedRowStaysExpandedAcrossAComponentWithoutIt;
    // Name below Font current on the first button, then the label selected,
    // whose Name row below Font lies at another grid row.
    [Test]
    procedure TheSelectedRowFollowsItsPropertyToAnotherClass;
    // Name below Font current on the first button, then the timer selected,
    // then the second button selected.
    [Test]
    procedure TheSelectedRowReturnsAfterAComponentWithoutIt;
    // Name below Font current on the first button, then the timer selected,
    // its current row moved to Enabled and back, then the second button
    // selected.
    [Test]
    procedure ARowMovedOnAComponentWithoutThePathReplacesIt;
    // OnMouseUp current in the Events grid of the first button, then the
    // label selected, whose OnMouseUp row lies at another grid row.
    [Test]
    procedure TheSelectedEventStaysOnItsEventOnASelectionChange;
    // The cursor on a value cell of the Properties grid while the current row
    // moves to another grid row on a selection change.
    [Test]
    procedure ASelectionChangeOpensNoEditorUnderTheMouse;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.SysUtils,
  System.Types,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Grids,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.ComCtrls,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Inspector.PropertyModel,
  Vallenta.FormEditor.Inspector.Grid,
  Vallenta.FormEditor.Inspector.Frame,
  Vallenta.FormEditor.Tests.Environment;

const
  // Rounds of message and synchronize pumping after a step.
  SettleRounds = 8;
  // Path of the Name row below Font.
  FontNamePath = 'Font.Name';

type
  // Top-level window holding the inspector. WS_EX_NOACTIVATE keeps showing it
  // from taking the activation.
  THostWindow = class(TForm)
  protected
    procedure CreateParams(var Params: TCreateParams); override;
  end;

  // TInspectorFrame for a console process, in which Application has no window:
  // the window passed to CreateParented is the parent window while the frame
  // resource loads.
  TShownInspectorFrame = class(TInspectorFrame)
  protected
    procedure CreateParams(var Params: TCreateParams); override;
  end;

  // Two buttons, a label and a timer on a form root and an inspector frame
  // attached to its designer; Build ends with the first button selected.
  TSelectionSession = record
    Log: TDesignLog;
    Document: TDesignDocument;
    Designer: TFormDesigner;
    Host: THostWindow;
    Inspector: TInspectorFrame;
    First: TButton;
    Second: TButton;
    TextLabel: TLabel;
    Timer: TTimer;
    procedure Build;
    procedure Release;
    // Selects AComponent through the designer and asserts that the Properties
    // grid shows its rows.
    procedure Select(AComponent: TComponent);
    // Grid of the Properties tab.
    function Grid: TPropertyGrid;
    // Grid of the Events tab.
    function EventGrid: TPropertyGrid;
    // Top-level row of the Properties grid named AName; nil when there is
    // none.
    function RowNamed(const AName: string): TPropertyRow;
    // Grid row showing ARow in the Properties grid; -1 when ARow is not among
    // the visible rows.
    function IndexOf(ARow: TPropertyRow): Integer;
    // Expands the collapsed Font row through the model, the call made by a
    // click on its expander, and returns it.
    function ExpandFont: TPropertyRow;
    // Expands Font and makes its Name row the current row of the Properties
    // grid; returns the grid row.
    function SelectFontName: Integer;
  end;

procedure THostWindow.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_NOACTIVATE;
end;

procedure TShownInspectorFrame.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  if (Parent = nil) and (ParentWindow <> 0) then
    Params.WndParent := ParentWindow;
end;

procedure Settle;
var
  Round: Integer;
begin
  for Round := 1 to SettleRounds do
  begin
    Application.ProcessMessages;
    CheckSynchronize;
  end;
end;

function ChildNamed(ARow: TPropertyRow; const AName: string): TPropertyRow;
var
  Row: TPropertyRow;
begin
  Result := nil;
  if ARow = nil then
    Exit;
  for Row in ARow.Children do
    if SameText(Row.Name, AName) then
      Exit(Row);
end;

function GridOn(AInspector: TInspectorFrame; ATab: TTabSheet): TPropertyGrid;
var
  I: Integer;
begin
  for I := 0 to AInspector.ComponentCount - 1 do
    if (AInspector.Components[I] is TPropertyGrid) and
      (TPropertyGrid(AInspector.Components[I]).Parent = ATab) then
      Exit(TPropertyGrid(AInspector.Components[I]));
  Result := nil;
end;

// Visible row of AGrid's model with the path APath; -1 when there is none.
function IndexOfPath(AGrid: TPropertyGrid; const APath: string): Integer;
begin
  Result := AGrid.Model.IndexOfPath(APath);
end;

// Path and grid row of the current row of AGrid, for failure messages.
function CurrentRowText(AGrid: TPropertyGrid): string;
var
  Index: Integer;
begin
  Index := AGrid.Row;
  if (Index < 0) or (Index >= AGrid.Model.VisibleCount) then
    Exit(Format('grid row %d, outside the visible rows', [Index]));
  Result := Format('%s at grid row %d', [AGrid.Model.PathOf(Index), Index]);
end;

// Asserts that AGrid shows the row at APath and that it is the current row.
procedure AssertCurrentRow(AGrid: TPropertyGrid; const APath, AWhen: string);
var
  Expected: Integer;
begin
  Expected := IndexOfPath(AGrid, APath);
  Assert.IsTrue(Expected >= 0, AWhen + ': no row ' + APath + ' is shown');
  Assert.AreEqual(Expected, AGrid.Row, AWhen + ': the current row is ' +
    CurrentRowText(AGrid) + ', expected ' + APath);
end;

// Cell of AGrid under the system cursor.
function CursorCell(AGrid: TPropertyGrid): TGridCoord;
var
  Spot: TPoint;
begin
  Spot := AGrid.ScreenToClient(Mouse.CursorPos);
  Result := AGrid.MouseCoord(Spot.X, Spot.Y);
end;

// The overlay control of AGrid that is shown; nil when none is.
function ShownOverlay(AGrid: TPropertyGrid): TControl;
var
  I: Integer;
begin
  for I := 0 to AGrid.ControlCount - 1 do
    if AGrid.Controls[I].Visible then
      Exit(AGrid.Controls[I]);
  Result := nil;
end;

procedure TSelectionSession.Build;

  function AddButton(const AName: string; ATop: Integer): TButton;
  begin
    Result := TButton.Create(Document.Root);
    Result.Name := AName;
    Result.Parent := Document.HostForm;
    Result.SetBounds(10, ATop, 75, 25);
  end;

begin
  BeginDesignerSession;
  Log := TDesignLog.Create;
  Document := CreateDesignDocument(drForm);
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  First := AddButton('FirstButton', 10);
  Second := AddButton('SecondButton', 50);
  TextLabel := TLabel.Create(Document.Root);
  TextLabel.Name := 'TextLabel';
  TextLabel.Parent := Document.HostForm;
  TextLabel.SetBounds(100, 10, 60, 15);
  Timer := TTimer.Create(Document.Root);
  Timer.Name := 'Timer';
  Designer.BeginEditing;
  Host := THostWindow.CreateNew(nil);
  Host.SetBounds(0, 0, 400, 700);
  Inspector := TShownInspectorFrame.CreateParented(Host.Handle);
  Inspector.Parent := Host;
  Inspector.Align := alClient;
  Inspector.Attach(Designer);
  Host.Visible := True;
  SetWindowPos(Host.Handle, HWND_BOTTOM, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  Settle;
  Select(First);
end;

procedure TSelectionSession.Release;
begin
  if Inspector <> nil then
  begin
    Inspector.Attach(nil);
    FreeAndNil(Inspector);
  end;
  FreeAndNil(Designer);
  FreeDesignDocument(Document);
  FreeAndNil(Host);
  Settle;
  FreeAndNil(Log);
end;

procedure TSelectionSession.Select(AComponent: TComponent);
var
  NameRow: TPropertyRow;
begin
  Designer.SelectComponent(AComponent);
  Settle;
  Assert.IsNotNull(Grid, 'premise: the inspector has a Properties grid');
  Assert.IsNotNull(Grid.Model, 'premise: the Properties grid shows a model');
  NameRow := RowNamed('Name');
  Assert.IsTrue((NameRow <> nil) and (NameRow.ValueText = AComponent.Name),
    'premise: the Properties grid shows the rows of ' + AComponent.Name);
end;

function TSelectionSession.Grid: TPropertyGrid;
begin
  Result := GridOn(Inspector, Inspector.PropertiesTab);
end;

function TSelectionSession.EventGrid: TPropertyGrid;
begin
  Result := GridOn(Inspector, Inspector.EventsTab);
end;

function TSelectionSession.RowNamed(const AName: string): TPropertyRow;
var
  Row: TPropertyRow;
begin
  for Row in Grid.Model.Rows do
    if SameText(Row.Name, AName) then
      Exit(Row);
  Result := nil;
end;

function TSelectionSession.IndexOf(ARow: TPropertyRow): Integer;
var
  I: Integer;
begin
  for I := 0 to Grid.Model.VisibleCount - 1 do
    if Grid.Model[I] = ARow then
      Exit(I);
  Result := -1;
end;

function TSelectionSession.ExpandFont: TPropertyRow;
begin
  Result := RowNamed('Font');
  Assert.IsNotNull(Result, 'premise: the Properties grid shows a Font row');
  Assert.IsFalse(Result.Expanded, 'premise: the Font row starts collapsed');
  Assert.IsNotNull(ChildNamed(Result, 'Name'),
    'premise: the Font row has a Name row');
  Grid.Model.ToggleExpanded(Result);
  Grid.ShowModel(Grid.Model);
  Assert.IsTrue(IndexOf(ChildNamed(Result, 'Name')) >= 0,
    'premise: the Name row below Font is shown after the expansion');
end;

function TSelectionSession.SelectFontName: Integer;
begin
  ExpandFont;
  Assert.IsTrue(Grid.SelectRowPath(FontNamePath),
    'premise: the Properties grid selects ' + FontNamePath);
  Result := Grid.Row;
  Assert.AreEqual(IndexOfPath(Grid, FontNamePath), Result,
    'premise: ' + FontNamePath + ' is the current row');
end;

{ TInspectorSelectionTests }

procedure TInspectorSelectionTests.AnExpandedRowStaysExpandedOnASelectionChange;
var
  Session: TSelectionSession;
  FontRow: TPropertyRow;
begin
  Session.Build;
  try
    Session.ExpandFont;
    Session.Select(Session.Second);
    FontRow := Session.RowNamed('Font');
    Assert.IsNotNull(FontRow,
      'the Properties grid of the second button shows no Font row');
    Assert.IsTrue(FontRow.Expanded,
      'the Font row expanded on the first button is collapsed on the second');
    Assert.IsTrue(Session.IndexOf(ChildNamed(FontRow, 'Name')) >= 0,
      'the Name row below Font is not shown for the second button');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.TheSelectedRowStaysOnItsPropertyOnASelectionChange;
var
  Session: TSelectionSession;
begin
  Session.Build;
  try
    Session.SelectFontName;
    Session.Select(Session.Second);
    AssertCurrentRow(Session.Grid, FontNamePath, 'the second button');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.ACollapsedRowStaysCollapsedOnASelectionChange;
var
  Session: TSelectionSession;
  FontRow: TPropertyRow;
begin
  Session.Build;
  try
    Session.ExpandFont;
    Session.Select(Session.Second);
    FontRow := Session.RowNamed('Font');
    Assert.IsTrue((FontRow <> nil) and FontRow.Expanded,
      'premise: the Font row of the second button is expanded');
    Session.Grid.Model.ToggleExpanded(FontRow);
    Session.Grid.ShowModel(Session.Grid.Model);
    Session.Select(Session.First);
    FontRow := Session.RowNamed('Font');
    Assert.IsNotNull(FontRow,
      'the Properties grid of the first button shows no Font row');
    Assert.IsFalse(FontRow.Expanded,
      'the Font row collapsed on the second button is expanded on the first');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.AnExpandedRowStaysExpandedAcrossAComponentWithoutIt;
var
  Session: TSelectionSession;
  FontRow: TPropertyRow;
begin
  Session.Build;
  try
    Session.ExpandFont;
    Session.Select(Session.Timer);
    Assert.IsNull(Session.RowNamed('Font'),
      'premise: the Properties grid of the timer shows no Font row');
    Session.Select(Session.Second);
    FontRow := Session.RowNamed('Font');
    Assert.IsNotNull(FontRow,
      'the Properties grid of the second button shows no Font row');
    Assert.IsTrue(FontRow.Expanded,
      'the Font row expanded on the first button is collapsed on the second ' +
      'after the timer');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.TheSelectedRowFollowsItsPropertyToAnotherClass;
var
  Session: TSelectionSession;
  ButtonIndex: Integer;
begin
  Session.Build;
  try
    ButtonIndex := Session.SelectFontName;
    Session.Select(Session.TextLabel);
    Assert.AreNotEqual(ButtonIndex, IndexOfPath(Session.Grid, FontNamePath),
      'premise: ' + FontNamePath + ' of the label lies at another grid row');
    AssertCurrentRow(Session.Grid, FontNamePath, 'the label');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.TheSelectedRowReturnsAfterAComponentWithoutIt;
var
  Session: TSelectionSession;
begin
  Session.Build;
  try
    Session.SelectFontName;
    Session.Select(Session.Timer);
    Assert.AreEqual(-1, IndexOfPath(Session.Grid, FontNamePath),
      'premise: the Properties grid of the timer shows no ' + FontNamePath);
    Session.Select(Session.Second);
    AssertCurrentRow(Session.Grid, FontNamePath,
      'the second button after the timer');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.ARowMovedOnAComponentWithoutThePathReplacesIt;
const
  MovedPath = 'Enabled';
var
  Session: TSelectionSession;
  Landed: string;
begin
  Session.Build;
  try
    Session.SelectFontName;
    Session.Select(Session.Timer);
    Landed := Session.Grid.Model.PathOf(Session.Grid.Row);
    Assert.AreNotEqual(MovedPath, Landed,
      'premise: the current row of the timer is not ' + MovedPath);
    Assert.IsTrue(Session.Grid.SelectRowPath(MovedPath),
      'premise: the Properties grid of the timer selects ' + MovedPath);
    Assert.IsTrue(Session.Grid.SelectRowPath(Landed),
      'premise: the Properties grid of the timer selects ' + Landed);
    Session.Select(Session.Second);
    AssertCurrentRow(Session.Grid, Landed,
      'the second button after a row moved on the timer');
  finally
    Session.Release;
  end;
end;

procedure TInspectorSelectionTests.TheSelectedEventStaysOnItsEventOnASelectionChange;
const
  EventPath = 'OnMouseUp';
var
  Session: TSelectionSession;
  Events: TPropertyGrid;
  ButtonIndex: Integer;
begin
  Session.Build;
  try
    Events := Session.EventGrid;
    Assert.IsNotNull(Events, 'premise: the inspector has an Events grid');
    Assert.IsTrue(Events.SelectRowPath(EventPath),
      'premise: the Events grid of the first button selects ' + EventPath);
    ButtonIndex := Events.Row;
    Session.Select(Session.TextLabel);
    Assert.AreNotEqual(ButtonIndex, IndexOfPath(Events, EventPath),
      'premise: ' + EventPath + ' of the label lies at another grid row');
    AssertCurrentRow(Events, EventPath, 'the Events grid of the label');
  finally
    Session.Release;
  end;
end;

// The cursor rests on the value cell of the top row in view. Setting Row of a
// TCustomGrid runs Click, and the Click of the grid opens the editor of the
// row under the cursor. A cursor off the value cell, because SetCursorPos
// failed in a locked session or the mouse was moved by hand, fails a premise
// instead of the case passing unchecked.
procedure TInspectorSelectionTests.ASelectionChangeOpensNoEditorUnderTheMouse;
var
  Session: TSelectionSession;
  Saved, Spot: TPoint;
  Cell: TRect;
  Overlay: TControl;
begin
  GetCursorPos(Saved);
  Session.Build;
  try
    try
      Assert.IsTrue(Session.Inspector.Tabs.ActivePage =
        Session.Inspector.PropertiesTab, 'premise: the Properties tab is shown');
      Session.SelectFontName;
      Cell := Session.Grid.CellRect(1, Session.Grid.TopRow);
      Assert.IsFalse(Cell.IsEmpty,
        'premise: the top row in view has a value cell');
      Spot := Session.Grid.ClientToScreen(
        Point((Cell.Left + Cell.Right) div 2, (Cell.Top + Cell.Bottom) div 2));
      SetCursorPos(Spot.X, Spot.Y);
      Assert.IsTrue((CursorCell(Session.Grid).X = 1) and
        (CursorCell(Session.Grid).Y = Session.Grid.TopRow),
        'premise: the cursor rests on the value cell of the top row in view');
      Assert.IsNull(ShownOverlay(Session.Grid),
        'premise: no editor is shown before the selection change');
      Session.Select(Session.TextLabel);
      Assert.AreEqual(1, CursorCell(Session.Grid).X,
        'premise: the cursor rests on the value column after the selection ' +
        'change');
      AssertCurrentRow(Session.Grid, FontNamePath, 'the label');
      Overlay := ShownOverlay(Session.Grid);
      if Overlay <> nil then
        Assert.Fail('the selection change showed the overlay control ' +
          Overlay.ClassName + ' under the mouse');
    finally
      SetCursorPos(Saved.X, Saved.Y);
    end;
  finally
    Session.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TInspectorSelectionTests);

end.
