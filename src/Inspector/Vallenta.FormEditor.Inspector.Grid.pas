// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Inspector.Grid;

// Two-column grid over a TPropertyModel, one grid row per visible model row.
// An overlay control edits the value cell of the selected row: an edit box, a
// drop-down for a row with a pick list, an ellipsis button for a row with a
// dialog. Enter, a row change and focus loss apply the text, Escape discards
// it. Main thread only, as for every VCL control.
//
// The model is referenced, not owned. CancelEdit must run before the model's
// rows are freed: the open editor and a pending method-list request both hold
// a row reference.

interface

uses
  Winapi.Messages,
  System.Classes,
  System.Types,
  Vcl.Controls,
  Vcl.Grids,
  Vcl.StdCtrls,
  Vcl.Graphics,
  Vallenta.FormEditor.Inspector.PropertyModel;

type
  // Draw grid over a TPropertyModel with overlay editors on the value column.
  // A double-click on a value cell activates an event row, runs the dialog of
  // a row with a ... button, and writes the next choice of any other row with
  // a drop-down (TPropertyRow.NextChoice).
  TPropertyGrid = class(TDrawGrid)
  private const
    // Posted to run the dialog of FDialogRow.
    WM_RUNROWDIALOG = WM_APP + $100;
  private
    FModel: TPropertyModel;
    FEdit: TEdit;
    FCombo: TComboBox;
    FEllipsis: TButton;
    FEditingRow: TPropertyRow;
    FReadOnly: Boolean;
    FOnBeforeChange: TNotifyEvent;
    FOnValueChanged: TNotifyEvent;
    FOnInvalidValue: TNotifyEvent;
    FOnEditorInvoked: TNotifyEvent;
    FOnEditCancelled: TNotifyEvent;
    FOnEditPending: TNotifyEvent;
    FOnTypedEditEnded: TNotifyEvent;
    FTypedEdit: Boolean;
    FInvalidName: string;
    FInvalidMessage: string;
    FSilentEditName: string;
    FSawWindow: Boolean;
    FPreviousModalBegin: TNotifyEvent;
    FMethodsRow: TPropertyRow;
    FMethodsAsked: Integer;
    FPressAt: Cardinal;
    FPressSpot: TPoint;
    FArmedRow: Integer;
    // Cell of the last press on the grid itself; -1, -1 outside the cells.
    FPressCell: TGridCoord;
    // Row whose dialog a posted WM_RUNROWDIALOG runs; nil when none is
    // pending. HideEditors clears it.
    FDialogRow: TPropertyRow;
    // Path asked for by the last RestoreRowPath and missing from the model;
    // empty when that call found its row. SelectCell clears it on every move
    // of the current row.
    FWantedPath: string;
    procedure ModalSeen(Sender: TObject);
    procedure HideEditors;
    procedure ShowEditorFor(Row: TPropertyRow);
    procedure AskForMethods(Row: TPropertyRow);
    procedure MethodsArrived(ARequest: Integer; const AMethods: TArray<string>);
    procedure ActivateRow(Row: TPropertyRow);
    // Runs the double-click action on the value cell of FEditingRow. With
    // APostDialog a dialog runs from a posted WM_RUNROWDIALOG; True when one
    // was posted.
    function ActivateValueCell(APostDialog: Boolean): Boolean;
    procedure SelectNextChoice(Row: TPropertyRow);
    procedure OpenRowDialog(Row: TPropertyRow);
    function EditorHoldsNewText: Boolean;
    procedure EditorDoubleClicked(Sender: TObject);
    procedure DiscardNextPress;
    procedure NotePress;
    function PressPairs: Boolean;
    procedure ApplyEditor;
    procedure ApplyRowValue(Row: TPropertyRow; const Text: string);
    procedure ReportEditFailure(Row: TPropertyRow; const AMessage: string);
    procedure EllipsisClicked(Sender: TObject);
    procedure RunRowDialog(Row: TPropertyRow);
    procedure EditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure EndTypedEdit;
    procedure EditorExit(Sender: TObject);
    procedure ComboSelected(Sender: TObject);
    function RowAt(Index: Integer): TPropertyRow;
    // Path of the current row as TPropertyModel.PathOf gives it; empty without
    // a model or a visible row.
    function CurrentRowPath: string;
    function ExpanderRect(const CellRect: TRect; Row: TPropertyRow): TRect;
    // Value cell of the selected row while that row is fully in view;
    // otherwise a rectangle of that size placed a row height beyond the edge
    // of the client area the row lies past.
    function ValueCellRect: TRect;
    // Puts the visible overlay controls over ValueCellRect. For a row out of
    // view they lie outside the client area, clipped by the grid, and keep
    // their text and the focus.
    procedure PlaceEditors;
    // Scrolls the selected row fully into view; a key or a drop-down in an
    // overlay editor runs it first.
    procedure ShowSelectedRow;
    procedure ComboDropDown(Sender: TObject);
    // Rows scrolled by one wheel notch: the system's wheel lines, at most a
    // page.
    function WheelRows: Integer;
    // Moves TopRow by ADelta rows, clamped to the scroll range.
    procedure ScrollRows(ADelta: Integer);
  protected
    // Reflects an overlay control's notification back to it as a CN_ message.
    // TCustomGrid.WMCommand acts only on its own inplace editor, so without
    // this the drop-down stays unsized and the ellipsis click is unreported.
    procedure WMCommand(var Message: TWMCommand); message WM_COMMAND;
    // Reassembles the one double-click Windows cannot report: the press that
    // opens the overlay editor over a value cell lands on the grid and the
    // press after it on the editor, and a pair is only ever reported for two
    // presses on the same window. Every other double-click over the editor is
    // Windows' own and arrives as the editor's OnDblClick. A second press that
    // completed a double-click hiding the editor does not reach the editor,
    // and a press on the ... button is left to the button.
    procedure WMParentNotify(var Message: TWMParentNotify);
      message WM_PARENTNOTIFY;
    procedure WMRunRowDialog(var Message: TMessage); message WM_RUNROWDIALOG;
    procedure DrawCell(ACol, ARow: Integer; ARect: TRect;
      AState: TGridDrawState); override;
    // Reapplies the control font to the canvas before the inherited paint.
    // Without it the cells paint in a twice-scaled font once the grid has been
    // reparented into a window at another DPI.
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure Click; override;
    procedure DblClick; override;
    procedure Resize; override;
    procedure ColWidthsChanged; override;
    function SelectCell(ACol, ARow: Integer): Boolean; override;
    // The wheel scrolls the rows and leaves the selected row as it is. The
    // inherited handlers move the selection by one row instead, and the
    // OnMouseWheelDown and OnMouseWheelUp events are not raised.
    function DoMouseWheelDown(Shift: TShiftState;
      MousePos: TPoint): Boolean; override;
    function DoMouseWheelUp(Shift: TShiftState;
      MousePos: TPoint): Boolean; override;
    // Moves the open overlay editor along with its row.
    procedure TopLeftChanged; override;
  public
    constructor Create(AOwner: TComponent); override;
    // Shows AModel and sets the row count from it; nil or a model without
    // visible rows leaves one empty row. Any open editor is discarded first.
    procedure ShowModel(AModel: TPropertyModel);
    // Hides the editor overlay and discards the typed text. Must run before
    // the model's rows are freed; the overlay refers to one of them.
    procedure CancelEdit;
    // Repaints the cells after values changed elsewhere; row count, expansion
    // state and selection stay as they are.
    procedure RefreshValues;
    // Makes the visible top-level row named AName the current row, applying
    // any open editor first. False when the model shows no such row.
    function SelectRowNamed(const AName: string): Boolean;
    // Makes the visible row with the path APath the current row, applying any
    // open editor first. Click does not run, so no editor opens and no row
    // expands under the mouse. False when the model shows no such row; the
    // current row then stays as it is.
    function SelectRowPath(const APath: string): Boolean;
    // Path of the row to select again after the rows are rebuilt, read before
    // the rows are freed: the path asked for by a RestoreRowPath that found no
    // row, until the current row is moved; otherwise the path of the current
    // row.
    function RowPathToRestore: string;
    // Selects APath through SelectRowPath after the rows are rebuilt. Without
    // such a row the current row stays at its index, and RowPathToRestore
    // returns APath until the current row is moved.
    procedure RestoreRowPath(const APath: string);
    // Opens the current row's text editor holding AKey with the caret after
    // it, and focuses it. While a typed edit is open, AKey is typed into it
    // instead, Backspace included, and the editor takes the focus back. False
    // when the key went nowhere: a control character, no row, a read-only grid
    // or row, a pick list without free text, or a grid that cannot take the
    // focus.
    function BeginTypedEdit(AKey: Char): Boolean;
    // Model currently shown; nil until the first ShowModel. Not owned.
    property Model: TPropertyModel read FModel;
    // Name of the row of the last refused edit. Written before OnInvalidValue
    // and not cleared afterwards.
    property InvalidName: string read FInvalidName;
    // Reason the last edit was refused; empty when the row reported none.
    property InvalidMessage: string read FInvalidMessage;
    // True suppresses the overlay editors. Rows still select and expand, and a
    // double-click still activates an event row.
    property ReadOnly: Boolean read FReadOnly write FReadOnly;
    // Raised before a write, a dialog run or a double-click action; the last
    // point at which the pre-edit state can be recorded for undo. Exactly one
    // of the five events below follows it.
    property OnBeforeChange: TNotifyEvent read FOnBeforeChange write FOnBeforeChange;
    // Raised after a write or a double-click action changed the document.
    property OnValueChanged: TNotifyEvent read FOnValueChanged write FOnValueChanged;
    // Raised when an edit was refused or raised an exception; InvalidName and
    // InvalidMessage describe it.
    property OnInvalidValue: TNotifyEvent read FOnInvalidValue write FOnInvalidValue;
    // Raised after a property editor's dialog changed the document. Such a
    // dialog may add or remove components, so the view must be rebuilt rather
    // than repainted.
    property OnEditorInvoked: TNotifyEvent read FOnEditorInvoked
      write FOnEditorInvoked;
    // Raised when a dialog run or a double-click action ended without a change
    // and without an error; the undo entry recorded for it covers no change.
    property OnEditCancelled: TNotifyEvent read FOnEditCancelled
      write FOnEditCancelled;
    // Raised when a rename went to the code editor and its answer is still
    // outstanding. The document is unchanged and the recorded undo entry is
    // neither committed nor dropped here.
    property OnEditPending: TNotifyEvent read FOnEditPending
      write FOnEditPending;
    // Name of the row whose last dialog run opened no window and reported no
    // change, marking a property editor whose dialog cannot open in this
    // process. Empty otherwise; cleared at the start of every dialog run.
    property SilentEditName: string read FSilentEditName;
    // Raised when an editor opened by BeginTypedEdit is closed with Enter,
    // Escape or a choice from its list, after the value was applied or
    // discarded; the handler places the focus, and without one the grid takes
    // it. A typed edit ended any other way raises nothing.
    property OnTypedEditEnded: TNotifyEvent read FOnTypedEditEnded
      write FOnTypedEditEnded;
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Math,
  System.UITypes,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.Themes,
  Vcl.GraphUtil,
  Vallenta.FormEditor.Core.Coupling;

const
  // Name-column layout, in pixels.
  IndentStep = 12;
  ExpanderSize = 9;
  // Share of the text color mixed into the background of the selected row. A
  // tint rather than the button face, which dark styles give the background
  // color itself.
  SelectedTint = 0.1;

type
  // Drop-down of the overlay editor. A left-button press arriving while
  // DiscardPress is set reaches neither the combo box nor its edit control,
  // and clears DiscardPress. The grid clears it before showing the drop-down.
  TOverlayCombo = class(TComboBox)
  private
    FDiscardPress: Boolean;
  protected
    procedure WndProc(var Message: TMessage); override;
    procedure EditWndProc(var Message: TMessage); override;
  public
    property DiscardPress: Boolean read FDiscardPress write FDiscardPress;
  end;

  // Edit box of the overlay editor, discarding a press as TOverlayCombo does.
  TOverlayEdit = class(TEdit)
  private
    FDiscardPress: Boolean;
  protected
    procedure WndProc(var Message: TMessage); override;
  public
    property DiscardPress: Boolean read FDiscardPress write FDiscardPress;
  end;

// True for a left-button press arriving while ADiscard is set; clears ADiscard.
function DiscardsPress(var ADiscard: Boolean; const Message: TMessage): Boolean;
begin
  Result := ADiscard and
    ((Message.Msg = WM_LBUTTONDOWN) or (Message.Msg = WM_LBUTTONDBLCLK));
  if Result then
    ADiscard := False;
end;

procedure TOverlayCombo.WndProc(var Message: TMessage);
begin
  if not DiscardsPress(FDiscardPress, Message) then
    inherited WndProc(Message);
end;

procedure TOverlayCombo.EditWndProc(var Message: TMessage);
begin
  if not DiscardsPress(FDiscardPress, Message) then
    inherited EditWndProc(Message);
end;

procedure TOverlayEdit.WndProc(var Message: TMessage);
begin
  if not DiscardsPress(FDiscardPress, Message) then
    inherited WndProc(Message);
end;

constructor TPropertyGrid.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ColCount := 2;
  RowCount := 1;
  FixedCols := 0;
  FixedRows := 0;
  DefaultRowHeight := 19;
  Options := [goVertLine, goHorzLine, goRowSelect, goThumbTracking];
  ScrollBars := ssVertical;
  BorderStyle := bsNone;
  DefaultDrawing := False;
  // DefaultDrawing is off, so an Invalidate repaints every cell by hand; a
  // drag on the design surface invalidates the grid on each geometry change.
  DoubleBuffered := True;

  FEdit := TOverlayEdit.Create(Self);
  FEdit.Parent := Self;
  FEdit.Visible := False;
  FEdit.BorderStyle := bsNone;
  FEdit.OnKeyDown := EditKeyDown;
  FEdit.OnExit := EditorExit;
  FEdit.OnDblClick := EditorDoubleClicked;

  FCombo := TOverlayCombo.Create(Self);
  FCombo.Parent := Self;
  FCombo.Visible := False;
  FCombo.Style := csDropDownList;
  FCombo.OnKeyDown := EditKeyDown;
  FCombo.OnExit := EditorExit;
  FCombo.OnSelect := ComboSelected;
  FCombo.OnDblClick := EditorDoubleClicked;
  FCombo.OnDropDown := ComboDropDown;

  FEllipsis := TButton.Create(Self);
  FEllipsis.Parent := Self;
  FEllipsis.Visible := False;
  FEllipsis.Caption := '...';
  FEllipsis.TabStop := False;
  FEllipsis.OnClick := EllipsisClicked;
  FArmedRow := -1;
  FPressCell.X := -1;
  FPressCell.Y := -1;
end;

procedure TPropertyGrid.ShowModel(AModel: TPropertyModel);
begin
  HideEditors;
  FModel := AModel;
  if (FModel = nil) or (FModel.VisibleCount = 0) then
    RowCount := 1
  else
    RowCount := FModel.VisibleCount;
  Resize;
  Invalidate;
end;

procedure TPropertyGrid.Resize;
begin
  inherited Resize;
  if ColCount <> 2 then
    Exit;
  ColWidths[0] := Max(90, ClientWidth div 2);
  ColWidths[1] := Max(60, ClientWidth - ColWidths[0] - 2);
end;

procedure TPropertyGrid.CancelEdit;
begin
  HideEditors;
end;

procedure TPropertyGrid.RefreshValues;
begin
  Invalidate;
end;

function TPropertyGrid.RowAt(Index: Integer): TPropertyRow;
begin
  Result := nil;
  if (FModel = nil) or (Index < 0) or (Index >= FModel.VisibleCount) then
    Exit;
  Result := FModel[Index];
end;

function TPropertyGrid.ExpanderRect(const CellRect: TRect; Row: TPropertyRow): TRect;
begin
  Result := TRect.Create(
    CellRect.Left + 2 + Row.Level * IndentStep,
    CellRect.Top + (CellRect.Height - ExpanderSize) div 2,
    CellRect.Left + 2 + Row.Level * IndentStep + ExpanderSize,
    CellRect.Top + (CellRect.Height - ExpanderSize) div 2 + ExpanderSize);
end;

procedure TPropertyGrid.DrawCell(ACol, ARow: Integer; ARect: TRect;
  AState: TGridDrawState);
var
  Row: TPropertyRow;
  Text: string;
  TextLeft: Integer;
  Box: TRect;
  Background, Foreground: TColor;
begin
  Row := RowAt(ARow);
  Background := StyleServices(Self).GetSystemColor(clWindow);
  Foreground := StyleServices(Self).GetSystemColor(clWindowText);
  Canvas.Brush.Color := Background;
  if (Row <> nil) and (gdSelected in AState) then
    Canvas.Brush.Color := ColorBlendRGB(Background, Foreground, SelectedTint);
  Canvas.FillRect(ARect);
  if Row = nil then
    Exit;

  Canvas.Font.Color := Foreground;
  if ACol = 0 then
  begin
    TextLeft := ARect.Left + 4 + Row.Level * IndentStep;
    if Row.Expandable then
    begin
      Box := ExpanderRect(ARect, Row);
      Canvas.Brush.Color := Background;
      Canvas.Pen.Color := StyleServices(Self).GetSystemColor(clGrayText);
      Canvas.Rectangle(Box);
      Canvas.MoveTo(Box.Left + 2, Box.CenterPoint.Y);
      Canvas.LineTo(Box.Right - 2, Box.CenterPoint.Y);
      if not Row.Expanded then
      begin
        Canvas.MoveTo(Box.CenterPoint.X, Box.Top + 2);
        Canvas.LineTo(Box.CenterPoint.X, Box.Bottom - 2);
      end;
      Inc(TextLeft, ExpanderSize + 2);
    end;
    Canvas.Brush.Style := bsClear;
    Canvas.TextOut(TextLeft, ARect.Top + 2, Row.Name);
    Canvas.Brush.Style := bsSolid;
  end
  else
  begin
    Text := Row.ValueText;
    if not Row.CanEdit then
      Canvas.Font.Color := StyleServices(Self).GetSystemColor(clGrayText);
    Canvas.Brush.Style := bsClear;
    Canvas.TextOut(ARect.Left + 4, ARect.Top + 2, Text);
    Canvas.Brush.Style := bsSolid;
    Canvas.Font.Color := Foreground;
  end;
end;

procedure TPropertyGrid.WMCommand(var Message: TWMCommand);
var
  Target: TWinControl;
begin
  if Message.Ctl <> 0 then
  begin
    Target := FindControl(Message.Ctl);
    if (Target = FCombo) or (Target = FEdit) or (Target = FEllipsis) then
    begin
      Message.Result := Target.Perform(Message.Msg + CN_BASE,
        TMessage(Message).WParam, TMessage(Message).LParam);
      Exit;
    end;
  end;
  inherited;
end;

procedure TPropertyGrid.Paint;
begin
  Canvas.Font := Font;
  inherited Paint;
end;

procedure TPropertyGrid.ColWidthsChanged;
begin
  inherited ColWidthsChanged;
  HideEditors;
end;

// Every move of the current row passes here: a click, a key, SelectRowNamed,
// SelectRowPath and the clamp of a smaller row count.
function TPropertyGrid.SelectCell(ACol, ARow: Integer): Boolean;
begin
  Result := inherited SelectCell(ACol, ARow);
  if Result and (ARow <> Row) then
  begin
    FWantedPath := '';
    ApplyEditor;
  end;
end;

procedure TPropertyGrid.WMParentNotify(var Message: TWMParentNotify);
var
  Armed: Integer;
  Posted: Boolean;
begin
  inherited;
  if Message.Event <> WM_LBUTTONDOWN then
    Exit;
  // Disarmed before anything is decided, so that one arming can answer at most
  // one press: a second notification for the same press, and the press after a
  // press that did not pair, both find the grid disarmed.
  Armed := FArmedRow;
  FArmedRow := -1;
  // A press on the ... button is a click of the button, which runs the dialog
  // on its own.
  if (Armed <> Row) or (FEditingRow = nil) or
     (FEllipsis.Visible and
      FEllipsis.BoundsRect.Contains(Point(Message.XPos, Message.YPos))) or
     not PressPairs then
    Exit;
  // Set before the action, which may run a nested message loop: the notified
  // press would focus an editor hidden by the action, or open the list of a
  // hidden combo box. A dialog is posted, so that its modal loop runs after
  // the press.
  DiscardNextPress;
  Posted := False;
  try
    Posted := ActivateValueCell(True);
  finally
    // With a dialog posted the editors are still shown when the press arrives,
    // so their flags stay set for it.
    if not Posted then
    begin
      if FCombo.Visible then
        TOverlayCombo(FCombo).DiscardPress := False;
      if FEdit.Visible then
        TOverlayEdit(FEdit).DiscardPress := False;
    end;
  end;
end;

procedure TPropertyGrid.WMRunRowDialog(var Message: TMessage);
var
  Target: TPropertyRow;
begin
  Target := FDialogRow;
  FDialogRow := nil;
  if Target <> nil then
    OpenRowDialog(Target);
end;

procedure TPropertyGrid.DiscardNextPress;
begin
  TOverlayCombo(FCombo).DiscardPress := True;
  TOverlayEdit(FEdit).DiscardPress := True;
end;

procedure TPropertyGrid.EditorDoubleClicked(Sender: TObject);
begin
  FArmedRow := -1;
  if FEditingRow <> nil then
    ActivateValueCell(False);
end;

procedure TPropertyGrid.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
begin
  // Read by DblClick, which the inherited MouseDown calls for a double-click.
  FPressCell := MouseCoord(X, Y);
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
    NotePress;
end;

procedure TPropertyGrid.NotePress;
begin
  FPressAt := GetMessageTime;
  FPressSpot := Mouse.CursorPos;
  FArmedRow := -1;
end;

function TPropertyGrid.PressPairs: Boolean;
var
  Spot: TPoint;
  Elapsed: Cardinal;
begin
  Spot := Mouse.CursorPos;
  // Cardinal, so that the wrap of GetMessageTime every 49.7 days subtracts to
  // a small elapsed time rather than to a negative one.
  Elapsed := Cardinal(GetMessageTime) - FPressAt;
  // The system's own double-click test: inside the double-click time and
  // inside the double-click rectangle centred on the earlier press. A press
  // meant to put the caret in the editor is slower or further off than that.
  Result := (Elapsed <= GetDoubleClickTime) and
    (Abs(Spot.X - FPressSpot.X) * 2 <= GetSystemMetrics(SM_CXDOUBLECLK)) and
    (Abs(Spot.Y - FPressSpot.Y) * 2 <= GetSystemMetrics(SM_CYDOUBLECLK));
end;

procedure TPropertyGrid.Click;
var
  Cell: TGridCoord;
  Point: TPoint;
  Current: TPropertyRow;
begin
  inherited Click;
  Point := ScreenToClient(Mouse.CursorPos);
  Cell := MouseCoord(Point.X, Point.Y);
  Current := RowAt(Cell.Y);
  if Current = nil then
    Exit;
  if Current.Expandable and (Cell.X = 0) and
     ExpanderRect(CellRect(0, Cell.Y), Current).Contains(Point) then
  begin
    HideEditors;
    FModel.ToggleExpanded(Current);
    ShowModel(FModel);
    Exit;
  end;
  if Cell.X = 1 then
    ShowEditorFor(Current);
end;

procedure TPropertyGrid.HideEditors;
begin
  FTypedEdit := False;
  FEditingRow := nil;
  FArmedRow := -1;
  FMethodsRow := nil;
  FDialogRow := nil;
  FEdit.Visible := False;
  FCombo.Visible := False;
  FEllipsis.Visible := False;
end;

function TPropertyGrid.ValueCellRect: TRect;
begin
  if (Row >= TopRow) and (Row < TopRow + VisibleRowCount) then
    Exit(CellRect(1, Row));
  // A drop-down is taller than a row, so one row height of margin keeps it
  // outside the client area as well.
  Result := CellRect(1, TopRow);
  if Row < TopRow then
    Result.Offset(0, -Result.Top - 2 * Result.Height)
  else
    Result.Offset(0, ClientHeight + Result.Height - Result.Top);
end;

procedure TPropertyGrid.ShowSelectedRow;
begin
  if Row < TopRow then
    TopRow := Row
  else if Row >= TopRow + VisibleRowCount then
    TopRow := Max(FixedRows, Row - VisibleRowCount + 1);
end;

procedure TPropertyGrid.ComboDropDown(Sender: TObject);
begin
  ShowSelectedRow;
end;

procedure TPropertyGrid.PlaceEditors;
var
  Cell: TRect;
begin
  if FEditingRow = nil then
    Exit;
  Cell := ValueCellRect;
  if FEllipsis.Visible then
  begin
    FEllipsis.SetBounds(Cell.Right - Cell.Height, Cell.Top + 1,
      Cell.Height - 2, Cell.Height - 2);
    Cell.Right := Cell.Right - Cell.Height;
  end;
  if FCombo.Visible then
  begin
    // Assigning a combo's Height sizes the dropped-down list, so only position
    // and width are set here.
    FCombo.Left := Cell.Left;
    FCombo.Top := Cell.Top + (Cell.Height - FCombo.Height) div 2;
    FCombo.Width := Cell.Width;
  end;
  if FEdit.Visible then
    FEdit.SetBounds(Cell.Left + 2, Cell.Top + 2, Cell.Width - 4, Cell.Height - 3);
end;

function TPropertyGrid.WheelRows: Integer;
begin
  Result := Mouse.WheelScrollLines;
  // WHEEL_PAGESCROLL reads as -1.
  if (Result < 0) or (Result > VisibleRowCount) then
    Result := Max(1, VisibleRowCount);
end;

procedure TPropertyGrid.ScrollRows(ADelta: Integer);
begin
  TopRow := EnsureRange(TopRow + ADelta, FixedRows,
    Max(FixedRows, RowCount - VisibleRowCount));
end;

function TPropertyGrid.DoMouseWheelDown(Shift: TShiftState;
  MousePos: TPoint): Boolean;
begin
  ScrollRows(WheelRows);
  Result := True;
end;

function TPropertyGrid.DoMouseWheelUp(Shift: TShiftState;
  MousePos: TPoint): Boolean;
begin
  ScrollRows(-WheelRows);
  Result := True;
end;

procedure TPropertyGrid.TopLeftChanged;
begin
  inherited TopLeftChanged;
  PlaceEditors;
end;

procedure TPropertyGrid.ShowEditorFor(Row: TPropertyRow);
var
  Choices: TArray<string>;
  Choice: string;
begin
  HideEditors;
  if (Row = nil) or FReadOnly then
    Exit;
  if Row.HasDialog then
  begin
    FEditingRow := Row;
    FEllipsis.Visible := True;
  end;
  if not Row.CanEdit then
  begin
    if FEllipsis.Visible then
      PlaceEditors
    else
      FEditingRow := nil;
    Exit;
  end;
  FEditingRow := Row;
  Choices := Row.PickList;
  if Length(Choices) > 0 then
  begin
    if Row.AllowsFreeText then
      FCombo.Style := csDropDown
    else
      FCombo.Style := csDropDownList;
    // VCL auto-complete fires OnSelect on the first matching keystroke, and
    // ComboSelected applies the value; a free-text row must not commit there.
    FCombo.AutoComplete := not Row.AllowsFreeText;
    FCombo.Items.BeginUpdate;
    try
      FCombo.Items.Clear;
      for Choice in Choices do
        FCombo.Items.Add(Choice);
    finally
      FCombo.Items.EndUpdate;
    end;
    FCombo.ItemIndex := FCombo.Items.IndexOf(Row.ValueText);
    if Row.AllowsFreeText then
      FCombo.Text := Row.ValueText;
    TOverlayCombo(FCombo).DiscardPress := False;
    FCombo.Visible := True;
    PlaceEditors;
    // Arms the press that is opening this editor, and only it: the press after
    // it may complete a double-click on the value cell.
    FArmedRow := Self.Row;
    FCombo.SetFocus;
    AskForMethods(Row);
  end
  else
  begin
    FEdit.Text := Row.ValueText;
    TOverlayEdit(FEdit).DiscardPress := False;
    FEdit.Visible := True;
    PlaceEditors;
    // Armed only for a row with a dialog: in the edit box of any other row a
    // double-click selects text, as its row offers no choices to step through.
    if Row.HasDialog then
      FArmedRow := Self.Row;
    FEdit.SetFocus;
    FEdit.SelectAll;
  end;
end;

procedure TPropertyGrid.AskForMethods(Row: TPropertyRow);
var
  Coupling: ICodeCoupling;
begin
  FMethodsRow := nil;
  if Row.Kind <> prkEvent then
    Exit;
  Coupling := Row.Coupling;
  if (Coupling = nil) or not Coupling.Available then
    Exit;
  Inc(FMethodsAsked);
  FMethodsRow := Row;
  Coupling.ListMethods(FMethodsAsked, Row.EventSignature, MethodsArrived);
end;

procedure TPropertyGrid.MethodsArrived(ARequest: Integer;
  const AMethods: TArray<string>);
var
  Name: string;
begin
  // A late answer must not reach a row that is no longer edited; HideEditors
  // clears FMethodsRow before the model holding the row is replaced.
  if (ARequest <> FMethodsAsked) or (FEditingRow = nil) or
     (FMethodsRow <> FEditingRow) or not FCombo.Visible then
    Exit;
  FEditingRow.OfferMethods(AMethods);
  for Name in AMethods do
    if FCombo.Items.IndexOf(Name) < 0 then
      FCombo.Items.Add(Name);
end;

procedure TPropertyGrid.ActivateRow(Row: TPropertyRow);
var
  Changed: Boolean;
begin
  if Row = nil then
    Exit;
  if not Row.CanActivate then
  begin
    if Row.Kind = prkEvent then
      ReportEditFailure(Row,
        'making or opening a handler needs VS Code attached to this document');
    Exit;
  end;
  HideEditors;
  if Assigned(FOnBeforeChange) then
    FOnBeforeChange(Self);

  try
    Changed := Row.Activate;
  except
    on E: Exception do
    begin
      ReportEditFailure(Row, Format('%s: %s', [E.ClassName, E.Message]));
      Exit;
    end;
  end;
  Invalidate;
  if Changed then
  begin
    if Assigned(FOnValueChanged) then
      FOnValueChanged(Self);
  end
  else if Assigned(FOnEditCancelled) then
    FOnEditCancelled(Self);
end;

procedure TPropertyGrid.DblClick;
var
  Target: TPropertyRow;
begin
  inherited DblClick;
  Target := RowAt(Row);
  // Both presses reach the grid when no editor lies over the value text, as
  // for a row with a ... button alone.
  if (Target <> nil) and (Target.Kind <> prkEvent) and Target.HasDialog and
     not FReadOnly and (FPressCell.X = 1) and (FPressCell.Y = Row) then
    OpenRowDialog(Target)
  else
    ActivateRow(Target);
end;

function TPropertyGrid.EditorHoldsNewText: Boolean;
begin
  Result := False;
  if FEditingRow = nil then
    Exit;
  // A list-only drop-down writes each selection at once, and its text is empty
  // for a value missing from its list.
  if FCombo.Visible then
    Result := (FCombo.Style = csDropDown) and
      (FCombo.Text <> FEditingRow.ValueText)
  else if FEdit.Visible then
    Result := FEdit.Text <> FEditingRow.ValueText;
end;

function TPropertyGrid.ActivateValueCell(APostDialog: Boolean): Boolean;
var
  Target: TPropertyRow;
begin
  Result := False;
  Target := FEditingRow;
  if Target.Kind = prkEvent then
  begin
    // A handler name typed and not yet entered is written rather than
    // discarded. The write wires the event and requests the handler.
    if EditorHoldsNewText then
      ApplyEditor
    else
      ActivateRow(Target);
  end
  // A double-click in typed text selects a word of it and writes nothing.
  else if EditorHoldsNewText then
    Exit
  else if not Target.HasDialog then
    SelectNextChoice(Target)
  else if APostDialog then
  begin
    FDialogRow := Target;
    Result := PostMessage(Handle, WM_RUNROWDIALOG, 0, 0);
    if not Result then
      FDialogRow := nil;
  end
  else
    OpenRowDialog(Target);
end;

procedure TPropertyGrid.OpenRowDialog(Row: TPropertyRow);
begin
  RunRowDialog(Row);
  if CanFocus then
    SetFocus;
end;

procedure TPropertyGrid.SelectNextChoice(Row: TPropertyRow);
var
  Next: string;
begin
  if not Row.CanEdit or not Row.NextChoice(Next) or (Next = Row.ValueText) then
    Exit;
  // Cleared before the write, as in ApplyEditor: a focus change during the
  // write reaches ApplyEditor, which would write the editor's old text back.
  FEditingRow := nil;
  ApplyRowValue(Row, Next);
  if CanFocus then
    SetFocus;
end;

procedure TPropertyGrid.ReportEditFailure(Row: TPropertyRow;
  const AMessage: string);
begin
  FInvalidName := Row.Name;
  FInvalidMessage := AMessage;
  HideEditors;
  Invalidate;
  if Assigned(FOnInvalidValue) then
    FOnInvalidValue(Self);
end;

procedure TPropertyGrid.ApplyRowValue(Row: TPropertyRow; const Text: string);
var
  Applied: Boolean;
begin
  if Assigned(FOnBeforeChange) then
    FOnBeforeChange(Self);
  try
    Applied := Row.SetValueText(Text);
  except
    on E: Exception do
    begin
      ReportEditFailure(Row, Format('%s: %s', [E.ClassName, E.Message]));
      Exit;
    end;
  end;
  if not Applied then
  begin
    ReportEditFailure(Row, Row.LastError);
    Exit;
  end;
  HideEditors;
  Invalidate;
  if Row.Waiting then
  begin
    if Assigned(FOnEditPending) then
      FOnEditPending(Self);
    Exit;
  end;
  if Assigned(FOnValueChanged) then
    FOnValueChanged(Self);
end;

procedure TPropertyGrid.ModalSeen(Sender: TObject);
begin
  FSawWindow := True;
  if Assigned(FPreviousModalBegin) then
    FPreviousModalBegin(Sender);
end;

procedure TPropertyGrid.RunRowDialog(Row: TPropertyRow);
var
  Changed: Boolean;
  FormsBefore: Integer;
begin
  if (Row = nil) or not Row.HasDialog then
    Exit;

  HideEditors;
  if Assigned(FOnBeforeChange) then
    FOnBeforeChange(Self);
  FSilentEditName := '';
  FSawWindow := False;
  FormsBefore := Screen.FormCount;
  FPreviousModalBegin := Application.OnModalBegin;
  Application.OnModalBegin := ModalSeen;
  try
    try
      Changed := Row.EditValue;
    finally
      Application.OnModalBegin := FPreviousModalBegin;
      FPreviousModalBegin := nil;
    end;
  except
    on E: Exception do
    begin
      ReportEditFailure(Row, Format('%s: %s', [E.ClassName, E.Message]));
      Exit;
    end;
  end;
  Invalidate;
  if Changed then
  begin
    if Assigned(FOnEditorInvoked) then
      FOnEditorInvoked(Self);
    Exit;
  end;
  if Row.LastError = '' then
  begin
    if not FSawWindow and (Screen.FormCount = FormsBefore) then
      FSilentEditName := Row.Name;
    if Assigned(FOnEditCancelled) then
      FOnEditCancelled(Self);
    Exit;
  end;
  ReportEditFailure(Row, Row.LastError);
end;

procedure TPropertyGrid.EllipsisClicked(Sender: TObject);
begin
  OpenRowDialog(FEditingRow);
end;

procedure TPropertyGrid.ApplyEditor;
var
  Row: TPropertyRow;
  Text: string;
  Dialog: TColorDialog;
begin
  if FEditingRow = nil then
    Exit;
  Row := FEditingRow;
  if FCombo.Visible then
    Text := FCombo.Text
  else
    Text := FEdit.Text;
  if (Row.Kind = prkColor) and (Text = CustomColorItem) then
  begin
    FEditingRow := nil;
    HideEditors;
    Dialog := TColorDialog.Create(Self);
    try
      Dialog.Color := Row.AsColor;
      if not Dialog.Execute then
        Exit;
      Text := IntToStr(Dialog.Color);
    finally
      Dialog.Free;
    end;
    ApplyRowValue(Row, Text);
    Exit;
  end;
  // Cleared before the write: a focus change caused by the write re-enters
  // this routine, which would otherwise apply the value a second time.
  FEditingRow := nil;
  if Text = Row.ValueText then
  begin
    HideEditors;
    Exit;
  end;
  ApplyRowValue(Row, Text);
end;

procedure TPropertyGrid.EditKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
var
  Typed: Boolean;
begin
  ShowSelectedRow;
  case Key of
    VK_RETURN:
      begin
        Key := 0;
        Typed := FTypedEdit;
        ApplyEditor;
        if Typed then
          EndTypedEdit
        else
          SetFocus;
      end;
    VK_ESCAPE:
      begin
        Key := 0;
        Typed := FTypedEdit;
        HideEditors;
        if Typed then
          EndTypedEdit
        else
          SetFocus;
      end;
  end;
end;

procedure TPropertyGrid.EndTypedEdit;
begin
  if Assigned(FOnTypedEditEnded) then
    FOnTypedEditEnded(Self)
  else
    SetFocus;
end;

function TPropertyGrid.SelectRowNamed(const AName: string): Boolean;
var
  I: Integer;
begin
  if FModel = nil then
    Exit(False);
  for I := 0 to FModel.VisibleCount - 1 do
    if (FModel[I].Level = 0) and SameText(FModel[I].Name, AName) then
    begin
      Row := I;
      Exit(True);
    end;
  Result := False;
end;

function TPropertyGrid.CurrentRowPath: string;
begin
  if (FModel = nil) or (Row < 0) or (Row >= FModel.VisibleCount) then
    Exit('');
  Result := FModel.PathOf(Row);
end;

// Setting Row runs Click, which opens an editor or toggles the expander under
// Mouse.CursorPos; MoveColRow moves the current row alone.
function TPropertyGrid.SelectRowPath(const APath: string): Boolean;
var
  Index: Integer;
begin
  if (FModel = nil) or (APath = '') then
    Exit(False);
  Index := FModel.IndexOfPath(APath);
  Result := Index >= 0;
  if Result then
    MoveColRow(Col, Index, True, True);
end;

function TPropertyGrid.RowPathToRestore: string;
begin
  if FWantedPath <> '' then
    Result := FWantedPath
  else
    Result := CurrentRowPath;
end;

procedure TPropertyGrid.RestoreRowPath(const APath: string);
begin
  FWantedPath := '';
  if (APath = '') or SelectRowPath(APath) then
    Exit;
  FWantedPath := APath;
end;

function TPropertyGrid.BeginTypedEdit(AKey: Char): Boolean;
var
  Printable: Boolean;
  Current: TPropertyRow;
  Editor: TWinControl;
begin
  Printable := (AKey >= ' ') and (AKey <> #127);
  if FTypedEdit then
  begin
    if not Printable and (AKey <> #8) then
      Exit(False);
    if FEdit.Visible then
      Editor := FEdit
    else
      Editor := FCombo;
    if not Editor.Focused and Editor.CanFocus then
      Editor.SetFocus;
    // A drop-down combo box passes WM_CHAR on to its edit control.
    SendMessage(Editor.Handle, WM_CHAR, Ord(AKey), 0);
    Exit(True);
  end;
  Current := RowAt(Row);
  if not Printable or FReadOnly or (Current = nil) or not Current.CanEdit or
    ((Length(Current.PickList) > 0) and not Current.AllowsFreeText) or
    not CanFocus then
    Exit(False);
  ShowEditorFor(Current);
  if FEdit.Visible then
  begin
    FEdit.Text := AKey;
    FEdit.SelStart := 1;
  end
  else
  begin
    FCombo.Text := AKey;
    FCombo.SelStart := 1;
  end;
  FTypedEdit := True;
  Result := True;
end;

procedure TPropertyGrid.EditorExit(Sender: TObject);
begin
  // Applying while focus moves to the ellipsis would hide the button between
  // mouse press and release, so its click would never complete.
  if Screen.ActiveControl = FEllipsis then
    Exit;
  ApplyEditor;
end;

procedure TPropertyGrid.ComboSelected(Sender: TObject);
var
  Typed: Boolean;
begin
  Typed := FTypedEdit;
  ApplyEditor;
  if Typed then
    EndTypedEdit
  else if CanFocus then
    SetFocus;
end;

end.
