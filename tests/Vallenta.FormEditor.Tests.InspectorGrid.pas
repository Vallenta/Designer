// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.InspectorGrid;

// The inspector grid's response to the mouse wheel (GitHub issue #21) and to a
// double-click on a value cell (GitHub issue #25): the rows of a panel in a
// TPropertyGrid, in a window shown at the bottom of the z-order without taking
// the activation. Each mouse message is sent to the window that would receive
// it from Windows and passes through the VCL's routing from there.

interface

uses
  DUnitX.TestFramework;

type
  // The wheel scrolling the rows without changing the selected row, and a
  // double-click on the value of a row writing its next choice or opening its
  // dialog, as in the IDE's object inspector. The first press of such a
  // double-click opens the drop-down or the edit box of the row, so the second
  // press reaches that editor rather than the grid.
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
    // ShowHint of the panel, False to True and back to False.
    [Test]
    procedure ADoubleClickOnABooleanValueTogglesIt;
    // BevelOuter of the panel, bvRaised to bvSpace, then past the last value
    // to bvLowered: the enum editor reports paSortList, and the IDE steps
    // through sorted choices.
    [Test]
    procedure ADoubleClickOnAnEnumValueSelectsTheNextValue;
    // akRight below the panel's Anchors, False to True and back to False.
    [Test]
    procedure ADoubleClickOnASetElementValueTogglesIt;
    // BevelOuter from type information, edited through a drop-down list
    // without typed text: bvRaised to bvSpace, then to bvNone in the order of
    // the declaration.
    [Test]
    procedure ADoubleClickOnAListOnlyValueSelectsTheNextValue;
    // A double-click on the drop-down of ShowHint opened by an earlier click,
    // which Windows reports to the drop-down itself.
    [Test]
    procedure ADoubleClickOnAnOpenDropDownTogglesTheValue;
    // Color of the panel, a drop-down with a ... button: the double-click
    // opens the color dialog, and Cancel leaves the value as it was.
    [Test]
    procedure ADoubleClickOnAColorValueOpensItsDialog;
    // A double-click on the drop-down of Color opened by an earlier click,
    // which Windows reports to the drop-down itself.
    [Test]
    procedure ADoubleClickOnAnOpenColorDropDownOpensItsDialog;
    // Font of the panel, a ... button alone, so both presses land on the
    // grid: the double-click opens the font dialog.
    [Test]
    procedure ADoubleClickOnAFontValueOpensItsDialog;
    // A text edited in an edit box with a ... button: the double-click runs
    // the dialog of the editor.
    [Test]
    procedure ADoubleClickOnATextValueWithADialogRunsIt;
    // A double-click on the edit box of that text opened by an earlier click,
    // which Windows reports to the edit box itself.
    [Test]
    procedure ADoubleClickOnAnOpenEditBoxWithADialogRunsIt;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Classes,
  System.SysUtils,
  System.Generics.Collections,
  System.Math,
  System.TypInfo,
  System.Types,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DesignIntf,
  DesignEditors,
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
  // Pixels from the left edge of a value cell to the point double-clicked,
  // on the value text and clear of the drop-down button.
  ValueTextOffset = 8;
  // Message loop passes run after each posted mouse message.
  SettleRounds = 8;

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
    // The overlay drop-down of the grid; nil while none is shown.
    function OpenCombo: TComboBox;
    // Top-level row of the model named AName; nil when there is none.
    function RowNamed(const AName: string): TPropertyRow;
    // Grid row showing ARow; -1 when ARow is not among the visible rows.
    function IndexOf(ARow: TPropertyRow): Integer;
    // Rebuilds the rows from type information instead of the hosted editors.
    procedure ShowTypeInfoRows;
    // Rebuilds the rows from the hosted editors of AComponent.
    procedure ShowRowsOf(AComponent: TComponent);
    // Selects the first row and scrolls grid row AIndex into view.
    procedure ShowRowUnselected(AIndex: Integer);
    // One click on the value text of grid row AIndex. The mouse is moved to
    // the point first, and the cursor stays there for the press.
    procedure ClickValue(AIndex: Integer);
    // Double-click on the value text of grid row AIndex, under the same
    // conditions as ClickValue. Returns the window of the second press.
    function DoubleClickValue(AIndex: Integer): HWND;
    // True when a drop-down of the grid, shown or hidden, has its list open.
    function ListDropped: Boolean;
  end;

  // Closes the dialogs shown by this thread while the closer runs, and
  // records the first window shown after its creation. It runs on a 100 ms
  // timer, so a modal dialog closes from its own message loop: a dialog of
  // class #32770 by WM_CLOSE, or by EndDialog once it ignored WM_CLOSE for two
  // seconds, and a modal VCL form by its ModalResult. Other windows are left
  // open.
  TDialogCloser = class
  private
    FTimer: TTimer;
    FKept: TList<HWND>;
    FTicks: Integer;
    FFirstTick: Integer;
    FShownClass: string;
    FCapture: HWND;
    procedure Tick(Sender: TObject);
  public
    constructor Create;
    destructor Destroy; override;
    // Window class of the first window shown; empty while none was.
    property ShownClass: string read FShownClass;
    // Window holding the mouse capture of this thread on the first tick that
    // found the first window shown; 0 for none.
    property Capture: HWND read FCapture;
  end;

  // Value type of TDialogTextHolder.Text, edited by TDialogTextProperty.
  TDialogText = type string;

  // Editor of a text with a dialog, as the editor of a file name is: the row
  // takes typed text and shows a ... button. Edit counts its runs in
  // DialogTextEdits and opens no window.
  TDialogTextProperty = class(TStringProperty)
  public
    function GetAttributes: TPropertyAttributes; override;
    procedure Edit; override;
  end;

  // Component publishing one property edited through TDialogTextProperty.
  TDialogTextHolder = class(TComponent)
  private
    FText: TDialogText;
  published
    property Text: TDialogText read FText write FText;
  end;

  TComponentAccess = class(TComponent);

var
  DialogTextEdits: Integer = 0;
  DialogTextEditorRegistered: Boolean = False;

function TDialogTextProperty.GetAttributes: TPropertyAttributes;
begin
  Result := inherited GetAttributes + [paDialog];
end;

procedure TDialogTextProperty.Edit;
begin
  Inc(DialogTextEdits);
end;

// Registers TDialogTextProperty once per process.
procedure RegisterDialogTextEditor;
begin
  if DialogTextEditorRegistered then
    Exit;
  DialogTextEditorRegistered := True;
  RegisterPropertyEditor(TypeInfo(TDialogText), TDialogTextHolder, 'Text',
    TDialogTextProperty);
end;

function CollectShownWindow(AWindow: HWND; AList: LPARAM): BOOL; stdcall;
begin
  if IsWindowVisible(AWindow) then
    TList<HWND>(Pointer(AList)).Add(AWindow);
  Result := True;
end;

function ShownThreadWindows: TList<HWND>;
begin
  Result := TList<HWND>.Create;
  EnumThreadWindows(GetCurrentThreadId, @CollectShownWindow, LPARAM(Result));
end;

constructor TDialogCloser.Create;
begin
  inherited Create;
  FKept := ShownThreadWindows;
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 100;
  FTimer.OnTimer := Tick;
end;

destructor TDialogCloser.Destroy;
begin
  FTimer.Free;
  FKept.Free;
  inherited Destroy;
end;

procedure TDialogCloser.Tick(Sender: TObject);
var
  Shown: TList<HWND>;
  Window: HWND;
  WindowClass: array[0..255] of Char;
  Control: TWinControl;
begin
  Inc(FTicks);
  Shown := ShownThreadWindows;
  try
    for Window in Shown do
    begin
      if FKept.Contains(Window) then
        Continue;
      GetClassName(Window, WindowClass, Length(WindowClass));
      if FShownClass = '' then
      begin
        FShownClass := WindowClass;
        FCapture := GetCapture;
        FFirstTick := FTicks;
      end;
      Control := FindControl(Window);
      if (Control is TCustomForm) and
         (fsModal in TCustomForm(Control).FormState) then
        TCustomForm(Control).ModalResult := mrCancel
      else if string(WindowClass) = '#32770' then
      begin
        // A message box without a Cancel button ignores WM_CLOSE.
        if FTicks - FFirstTick < 20 then
          PostMessage(Window, WM_CLOSE, 0, 0)
        else
          EndDialog(Window, 0);
      end;
    end;
  finally
    Shown.Free;
  end;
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
  ReleaseCapture;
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

function TGridSession.OpenCombo: TComboBox;
var
  I: Integer;
begin
  for I := 0 to Grid.ControlCount - 1 do
    if (Grid.Controls[I] is TComboBox) and Grid.Controls[I].Visible then
      Exit(TComboBox(Grid.Controls[I]));
  Result := nil;
end;

function TGridSession.RowNamed(const AName: string): TPropertyRow;
var
  Row: TPropertyRow;
begin
  for Row in Model.Rows do
    if SameText(Row.Name, AName) then
      Exit(Row);
  Result := nil;
end;

function TGridSession.IndexOf(ARow: TPropertyRow): Integer;
var
  I: Integer;
begin
  for I := 0 to Model.VisibleCount - 1 do
    if Model[I] = ARow then
      Exit(I);
  Result := -1;
end;

procedure Settle;
var
  Round: Integer;
begin
  for Round := 1 to SettleRounds do
    Application.ProcessMessages;
end;

// The point ASpot, given in screen coordinates, in the client coordinates of
// AWindow as a mouse message carries it.
function ClientLParam(AWindow: HWND; const ASpot: TPoint): LPARAM;
var
  Local: TPoint;
begin
  Local := ASpot;
  ScreenToClient(AWindow, Local);
  Result := MakeLParam(Word(Local.X), Word(Local.Y));
end;

// The deepest visible child window of AParent under the screen point ASpot;
// AParent itself when no child lies there.
function WindowAt(AParent: HWND; const ASpot: TPoint): HWND;
var
  Child: HWND;
  Local: TPoint;
begin
  Result := AParent;
  repeat
    Local := ASpot;
    ScreenToClient(Result, Local);
    Child := ChildWindowFromPointEx(Result, Local,
      CWP_SKIPINVISIBLE or CWP_SKIPDISABLED or CWP_SKIPTRANSPARENT);
    if (Child = 0) or (Child = Result) then
      Exit;
    Result := Child;
  until False;
end;

// Sends WM_PARENTNOTIFY for a press at ASpot to each parent of AWindow, as
// Windows does before the press reaches a child window. The chain ends at a
// window without WS_CHILD or with WS_EX_NOPARENTNOTIFY; a press of a
// double-click is reported as WM_LBUTTONDOWN as well.
procedure NotifyParents(AWindow: HWND; const ASpot: TPoint);
var
  Parent: HWND;
begin
  while (GetWindowLong(AWindow, GWL_STYLE) and WS_CHILD <> 0) and
    (GetWindowLong(AWindow, GWL_EXSTYLE) and WS_EX_NOPARENTNOTIFY = 0) do
  begin
    Parent := GetParent(AWindow);
    SendMessage(Parent, WM_PARENTNOTIFY,
      MakeWParam(WM_LBUTTONDOWN, Word(GetDlgCtrlID(AWindow))),
      ClientLParam(Parent, ASpot));
    AWindow := Parent;
  end;
end;

// One press and release of the left button at the screen point ASpot over
// AGrid and its children, delivered as Windows delivers it: the press to the
// deepest child window under the point, as WM_LBUTTONDBLCLK when APrevious
// received the press before and its class has CS_DBLCLKS; the release to the
// window holding the mouse capture, if any. Returns the window pressed. The
// grid reads the cursor position rather than the message, so the cursor is
// put on ASpot before each message; a mouse moved by hand in between still
// changes the outcome.
function PressAt(AGrid: HWND; const ASpot: TPoint; APrevious: HWND): HWND;
var
  Kind: Cardinal;
  Released: HWND;
begin
  Result := WindowAt(AGrid, ASpot);
  Kind := WM_LBUTTONDOWN;
  if (Result = APrevious) and
     (GetClassLong(Result, GCL_STYLE) and CS_DBLCLKS <> 0) then
    Kind := WM_LBUTTONDBLCLK;
  SetCursorPos(ASpot.X, ASpot.Y);
  NotifyParents(Result, ASpot);
  SetCursorPos(ASpot.X, ASpot.Y);
  PostMessage(Result, Kind, MK_LBUTTON, ClientLParam(Result, ASpot));
  Settle;
  Released := GetCapture;
  if Released = 0 then
    Released := WindowAt(AGrid, ASpot);
  SetCursorPos(ASpot.X, ASpot.Y);
  PostMessage(Released, WM_LBUTTONUP, 0, ClientLParam(Released, ASpot));
  Settle;
end;

procedure TGridSession.ShowTypeInfoRows;
begin
  Grid.CancelEdit;
  Model.BuildMany([TPersistent(Control)], Document.Root, Designer.EventMap,
    False);
  Grid.ShowModel(Model);
end;

procedure TGridSession.ShowRowsOf(AComponent: TComponent);
begin
  Grid.CancelEdit;
  Model.BuildMany([TPersistent(AComponent)], Document.Root, Designer.EventMap,
    False, Designer.HostDesigner);
  Grid.ShowModel(Model);
end;

procedure TGridSession.ShowRowUnselected(AIndex: Integer);
begin
  Assert.IsTrue(AIndex > 0, 'premise: the row lies below the first row');
  Grid.Row := 0;
  Grid.TopRow := Min(AIndex, Grid.RowCount - Grid.VisibleRowCount);
  Assert.AreEqual(0, Grid.Row, 'premise: the first row is selected');
  Assert.IsTrue((AIndex >= Grid.TopRow) and
    (AIndex < Grid.TopRow + Grid.VisibleRowCount), 'premise: the row is in view');
end;

// Screen point on the value text of grid row AIndex of AGrid.
function ValueSpot(AGrid: TPropertyGrid; AIndex: Integer): TPoint;
var
  Cell: TRect;
begin
  Cell := AGrid.CellRect(1, AIndex);
  Result := AGrid.ClientToScreen(
    Point(Cell.Left + ValueTextOffset, (Cell.Top + Cell.Bottom) div 2));
end;

// Moves the cursor to ASpot and posts the WM_MOUSEMOVE the arrival produces
// to the window under the point, then presses APresses times at ASpot. The
// cursor is put back afterwards. Returns the window of the last press.
function PressRepeatedly(AGrid: HWND; const ASpot: TPoint;
  APresses: Integer): HWND;
var
  Saved: TPoint;
  Under: HWND;
  Press: Integer;
begin
  GetCursorPos(Saved);
  try
    Under := WindowAt(AGrid, ASpot);
    SetCursorPos(ASpot.X, ASpot.Y);
    PostMessage(Under, WM_MOUSEMOVE, 0, ClientLParam(Under, ASpot));
    Settle;
    Result := 0;
    for Press := 1 to APresses do
      Result := PressAt(AGrid, ASpot, Result);
  finally
    SetCursorPos(Saved.X, Saved.Y);
  end;
end;

procedure TGridSession.ClickValue(AIndex: Integer);
begin
  PressRepeatedly(Grid.Handle, ValueSpot(Grid, AIndex), 1);
end;

function TGridSession.DoubleClickValue(AIndex: Integer): HWND;
begin
  Result := PressRepeatedly(Grid.Handle, ValueSpot(Grid, AIndex), 2);
end;

function TGridSession.ListDropped: Boolean;
var
  I: Integer;
begin
  for I := 0 to Grid.ControlCount - 1 do
    if (Grid.Controls[I] is TComboBox) and
       TComboBox(Grid.Controls[I]).DroppedDown then
      Exit(True);
  Result := False;
end;

// Asserts after a double-click on ARow that AValue returns AExpected, that no
// list of the grid is open, and that the keyboard focus is on a shown window.
procedure AssertSelected(var ASession: TGridSession; ARow: TPropertyRow;
  AStep: Integer; const AExpected: string; const AValue: TFunc<string>);
var
  Value: string;
  Dropped, FocusShown: Boolean;
begin
  Value := AValue();
  Dropped := ASession.ListDropped;
  FocusShown := IsWindowVisible(GetFocus);
  Assert.IsTrue((Value = AExpected) and not Dropped and FocusShown, Format(
    'double-click %d on the %s row: value %s, expected %s; list dropped: %s; ' +
    'focus on a shown window: %s',
    [AStep, ARow.Name, Value, AExpected, BoolToStr(Dropped, True),
     BoolToStr(FocusShown, True)]));
end;

procedure AssertRowsFromEditors(var ASession: TGridSession);
begin
  Assert.IsTrue(ASession.RowNamed('Font').HasDialog,
    'premise: the rows of the panel come from the hosted editors');
end;

function ShowHintText(APanel: TPanel): TFunc<string>;
begin
  Result :=
    function: string
    begin
      Result := BoolToStr(APanel.ShowHint, True);
    end;
end;

function BevelOuterText(APanel: TPanel): TFunc<string>;
begin
  Result :=
    function: string
    begin
      Result := GetEnumName(TypeInfo(TBevelCut), Ord(APanel.BevelOuter));
    end;
end;

function FontText(APanel: TPanel): TFunc<string>;
begin
  Result :=
    function: string
    begin
      Result := Format('%s %d', [APanel.Font.Name, APanel.Font.Size]);
    end;
end;

function ColorText(APanel: TPanel): TFunc<string>;
begin
  Result :=
    function: string
    begin
      Result := ColorToString(APanel.Color);
    end;
end;

// Asserts that the first window shown after the creation of ACloser is a
// common dialog, and that no window of AGrid held the mouse capture on the
// first timer tick with that dialog open.
procedure AssertCommonDialogShown(ACloser: TDialogCloser;
  AGrid: TPropertyGrid; const ARowName: string);
begin
  Assert.AreEqual('#32770', ACloser.ShownClass,
    'class of the window opened by a double-click on the ' + ARowName +
    ' value');
  Assert.IsFalse((ACloser.Capture <> 0) and ((ACloser.Capture = AGrid.Handle) or
    IsChild(AGrid.Handle, ACloser.Capture)), 'a window of the grid held the ' +
    'mouse capture on the first timer tick with the dialog of the ' + ARowName +
    ' row open');
end;

// Double-clicks the value of ARow once per entry of ASteps, the first time
// with the first row selected, and asserts the state after each.
procedure AssertDoubleClickSteps(var ASession: TGridSession; ARow: TPropertyRow;
  const ASteps: array of string; const AValue: TFunc<string>);
var
  Index, Step: Integer;
begin
  Assert.IsNotNull(ARow, 'premise: the panel shows the row');
  Assert.IsTrue(Length(ARow.PickList) > 0,
    'premise: the ' + ARow.Name + ' row offers a pick list');
  Index := ASession.IndexOf(ARow);
  ASession.ShowRowUnselected(Index);
  for Step := 0 to High(ASteps) do
  begin
    ASession.DoubleClickValue(Index);
    AssertSelected(ASession, ARow, Step + 1, ASteps[Step], AValue);
  end;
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

procedure TInspectorGridTests.ADoubleClickOnABooleanValueTogglesIt;
var
  Session: TGridSession;
  Panel: TPanel;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    AssertRowsFromEditors(Session);
    Assert.IsFalse(Panel.ShowHint, 'premise: a new panel shows no hints');
    AssertDoubleClickSteps(Session, Session.RowNamed('ShowHint'),
      ['True', 'False'], ShowHintText(Panel));
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAnEnumValueSelectsTheNextValue;
var
  Session: TGridSession;
  Panel: TPanel;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    AssertRowsFromEditors(Session);
    Assert.AreEqual(Ord(bvRaised), Ord(Panel.BevelOuter),
      'premise: the outer bevel of a new panel');
    AssertDoubleClickSteps(Session, Session.RowNamed('BevelOuter'),
      ['bvSpace', 'bvLowered'], BevelOuterText(Panel));
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnASetElementValueTogglesIt;
var
  Session: TGridSession;
  Panel: TPanel;
  AnchorsRow, Row, Child: TPropertyRow;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    AssertRowsFromEditors(Session);
    Assert.IsFalse(akRight in Panel.Anchors,
      'premise: akRight is not in the anchors of a new panel');
    AnchorsRow := Session.RowNamed('Anchors');
    Assert.IsNotNull(AnchorsRow, 'premise: the panel shows an Anchors row');
    Session.Model.ToggleExpanded(AnchorsRow);
    Session.Grid.ShowModel(Session.Model);
    Row := nil;
    for Child in AnchorsRow.Children do
      if SameText(Child.Name, 'akRight') then
        Row := Child;
    AssertDoubleClickSteps(Session, Row, ['True', 'False'],
      function: string
      begin
        Result := BoolToStr(akRight in Panel.Anchors, True);
      end);
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAListOnlyValueSelectsTheNextValue;
var
  Session: TGridSession;
  Panel: TPanel;
  Row: TPropertyRow;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    Session.ShowTypeInfoRows;
    Assert.IsFalse(Session.RowNamed('Font').HasDialog,
      'premise: the rows of the panel come from type information');
    Row := Session.RowNamed('BevelOuter');
    Assert.IsTrue((Row <> nil) and not Row.AllowsFreeText,
      'premise: the BevelOuter row from type information takes no typed text');
    AssertDoubleClickSteps(Session, Row, ['bvSpace', 'bvNone'],
      BevelOuterText(Panel));
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAnOpenDropDownTogglesTheValue;
var
  Session: TGridSession;
  Panel: TPanel;
  Row: TPropertyRow;
  Index: Integer;
  Combo: TComboBox;
  Under: HWND;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    AssertRowsFromEditors(Session);
    Row := Session.RowNamed('ShowHint');
    Assert.IsNotNull(Row, 'premise: the panel shows a ShowHint row');
    Index := Session.IndexOf(Row);
    Session.ShowRowUnselected(Index);
    Session.ClickValue(Index);
    Combo := Session.OpenCombo;
    Assert.IsNotNull(Combo, 'premise: a click on the value opened the drop-down');
    Under := WindowAt(Session.Grid.Handle, ValueSpot(Session.Grid, Index));
    Assert.IsTrue((Under = Combo.Handle) or IsChild(Combo.Handle, Under),
      'premise: the drop-down lies over the value text');
    Assert.IsFalse(Panel.ShowHint, 'a click on the value of ShowHint changed it');
    // Without the pause the first press pairs with the click, and the case
    // repeats ADoubleClickOnABooleanValueTogglesIt.
    Sleep(GetDoubleClickTime + 100);
    Session.DoubleClickValue(Index);
    AssertSelected(Session, Row, 1, 'True', ShowHintText(Panel));
    Assert.IsNull(Session.OpenCombo, 'a drop-down is open after the ' +
      'double-click: its first press paired with the click and its second ' +
      'press opened the drop-down again');
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAColorValueOpensItsDialog;
var
  Session: TGridSession;
  Panel: TPanel;
  Row: TPropertyRow;
  Closer: TDialogCloser;
  Before: string;
  Index: Integer;
  Pressed: HWND;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    AssertRowsFromEditors(Session);
    Row := Session.RowNamed('Color');
    Assert.IsTrue((Row <> nil) and Row.HasDialog and (Length(Row.PickList) > 0),
      'premise: the Color row offers a pick list and a dialog');
    Before := ColorToString(Panel.Color);
    Index := Session.IndexOf(Row);
    Session.ShowRowUnselected(Index);
    Closer := TDialogCloser.Create;
    try
      Pressed := Session.DoubleClickValue(Index);
      Assert.IsTrue((Pressed <> Session.Grid.Handle) and
        IsChild(Session.Grid.Handle, Pressed), 'premise: the second press ' +
        'reached the drop-down opened by the first press');
      AssertCommonDialogShown(Closer, Session.Grid, Row.Name);
    finally
      Closer.Free;
    end;
    AssertSelected(Session, Row, 1, Before, ColorText(Panel));
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAnOpenColorDropDownOpensItsDialog;
var
  Session: TGridSession;
  Panel: TPanel;
  Row: TPropertyRow;
  Closer: TDialogCloser;
  Combo: TComboBox;
  Under: HWND;
  Before: string;
  Index: Integer;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    AssertRowsFromEditors(Session);
    Row := Session.RowNamed('Color');
    Assert.IsTrue((Row <> nil) and Row.HasDialog and (Length(Row.PickList) > 0),
      'premise: the Color row offers a pick list and a dialog');
    Before := ColorToString(Panel.Color);
    Index := Session.IndexOf(Row);
    Session.ShowRowUnselected(Index);
    Session.ClickValue(Index);
    Combo := Session.OpenCombo;
    Assert.IsNotNull(Combo, 'premise: a click on the value opened the drop-down');
    Under := WindowAt(Session.Grid.Handle, ValueSpot(Session.Grid, Index));
    Assert.IsTrue((Under = Combo.Handle) or IsChild(Combo.Handle, Under),
      'premise: the drop-down lies over the value text');
    // Without the pause the first press pairs with the click, and the case
    // repeats ADoubleClickOnAColorValueOpensItsDialog.
    Sleep(GetDoubleClickTime + 100);
    Closer := TDialogCloser.Create;
    try
      Session.DoubleClickValue(Index);
      AssertCommonDialogShown(Closer, Session.Grid, Row.Name);
    finally
      Closer.Free;
    end;
    AssertSelected(Session, Row, 1, Before, ColorText(Panel));
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAFontValueOpensItsDialog;
var
  Session: TGridSession;
  Panel: TPanel;
  Row: TPropertyRow;
  Closer: TDialogCloser;
  Before: string;
  Index: Integer;
  Pressed: HWND;
begin
  Session.Build(False);
  try
    Panel := Session.Control;
    Row := Session.RowNamed('Font');
    Assert.IsTrue((Row <> nil) and Row.HasDialog and not Row.CanEdit,
      'premise: the Font row offers a dialog and no edit box');
    Before := FontText(Panel)();
    Index := Session.IndexOf(Row);
    Session.ShowRowUnselected(Index);
    Closer := TDialogCloser.Create;
    try
      Pressed := Session.DoubleClickValue(Index);
      Assert.IsTrue(Pressed = Session.Grid.Handle,
        'premise: both presses reached the grid');
      AssertCommonDialogShown(Closer, Session.Grid, Row.Name);
    finally
      Closer.Free;
    end;
    AssertSelected(Session, Row, 1, Before, FontText(Panel));
  finally
    Session.Release;
  end;
end;

// Shows the rows of a TDialogTextHolder holding 'abc' and returns its Text
// row.
function ShowDialogTextRow(var ASession: TGridSession;
  out AHolder: TDialogTextHolder): TPropertyRow;
begin
  RegisterDialogTextEditor;
  AHolder := TDialogTextHolder.Create(ASession.Document.Root);
  TComponentAccess(AHolder).SetDesigning(True);
  AHolder.Name := 'DialogTextHolder1';
  AHolder.Text := 'abc';
  ASession.ShowRowsOf(AHolder);
  Result := ASession.RowNamed('Text');
  Assert.IsTrue((Result <> nil) and Result.HasDialog and Result.CanEdit and
    (Length(Result.PickList) = 0),
    'premise: the Text row offers an edit box and a dialog');
end;

function HolderText(AHolder: TDialogTextHolder): TFunc<string>;
begin
  Result :=
    function: string
    begin
      Result := string(AHolder.Text);
    end;
end;

procedure TInspectorGridTests.ADoubleClickOnATextValueWithADialogRunsIt;
var
  Session: TGridSession;
  Holder: TDialogTextHolder;
  Row: TPropertyRow;
  Index, Before: Integer;
  Pressed: HWND;
begin
  Session.Build(False);
  try
    Row := ShowDialogTextRow(Session, Holder);
    Index := Session.IndexOf(Row);
    Session.ShowRowUnselected(Index);
    Before := DialogTextEdits;
    Pressed := Session.DoubleClickValue(Index);
    Assert.IsTrue((Pressed <> Session.Grid.Handle) and
      IsChild(Session.Grid.Handle, Pressed), 'premise: the second press ' +
      'reached the edit box opened by the first press');
    Assert.AreEqual(1, DialogTextEdits - Before,
      'runs of the dialog of the Text row after a double-click on its value');
    AssertSelected(Session, Row, 1, 'abc', HolderText(Holder));
  finally
    Session.Release;
  end;
end;

procedure TInspectorGridTests.ADoubleClickOnAnOpenEditBoxWithADialogRunsIt;
var
  Session: TGridSession;
  Holder: TDialogTextHolder;
  Row: TPropertyRow;
  Index, Before: Integer;
  Edit: TEdit;
  Under: HWND;
begin
  Session.Build(False);
  try
    Row := ShowDialogTextRow(Session, Holder);
    Index := Session.IndexOf(Row);
    Session.ShowRowUnselected(Index);
    Session.ClickValue(Index);
    Edit := Session.OpenEditor;
    Assert.IsNotNull(Edit, 'premise: a click on the value opened the edit box');
    Under := WindowAt(Session.Grid.Handle, ValueSpot(Session.Grid, Index));
    Assert.IsTrue(Under = Edit.Handle,
      'premise: the edit box lies over the value text');
    // Without the pause the first press pairs with the click, and the case
    // repeats ADoubleClickOnATextValueWithADialogRunsIt.
    Sleep(GetDoubleClickTime + 100);
    Before := DialogTextEdits;
    Session.DoubleClickValue(Index);
    Assert.AreEqual(1, DialogTextEdits - Before,
      'runs of the dialog of the Text row after a double-click on its open ' +
      'edit box');
    AssertSelected(Session, Row, 1, 'abc', HolderText(Holder));
  finally
    Session.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TInspectorGridTests);

end.
