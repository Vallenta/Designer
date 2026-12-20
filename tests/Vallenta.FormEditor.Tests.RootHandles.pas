// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.RootHandles;

// Grab handles on a selected root (GitHub issue #23), and the geometry of a
// root resized through them, through its window or by a rescale of the window
// holding it: form roots with and without a sizing border and frame roots, each
// embedded in the scroll box of a shown window. The cases move the system
// cursor and restore it; an interactive desktop session is required.

interface

uses
  DUnitX.TestFramework;

type
  // Grab handles of a selected root and of an anchored child, and the
  // geometry of a root resized by a handle drag, by its window or by a rescale.
  [TestFixture]
  TRootHandleTests = class
  public
    [Test]
    procedure ABorderlessFormRootWearsTheRightAndBottomHandles;
    [Test]
    procedure ASizeableFormRootWearsTheRightAndBottomHandles;
    [Test]
    procedure AFrameRootWearsTheRightAndBottomHandles;
    [Test]
    procedure DraggingAHandleResizesABorderlessFormRoot;
    [Test]
    procedure DraggingAHandleResizesASizeableFormRoot;
    [Test]
    procedure DraggingAHandleResizesAFrameRoot;
    [Test]
    procedure AWindowResizeMovesTheHandlesOfAFormRoot;
    [Test]
    procedure ARescaledWindowKeepsTheHandlesOnAFormRoot;
    [Test]
    procedure ARescaleKeepsTheClientSizeAHandleDragGaveAFormRoot;
    [Test]
    procedure ARescaleKeepsTheClientSizeAWindowResizeGaveAFormRoot;
    [Test]
    procedure ARescaleKeepsTheClientSizeAWidthEditGaveAFormRoot;
    [Test]
    procedure AResizeInsideAMonitorChangeLeavesAFormRootAsAuthored;
    [Test]
    procedure ARescaledWindowLeavesAFormRootAsAuthored;
    [Test]
    procedure ARescaledWindowLeavesAFrameRootAsAuthored;
    [Test]
    procedure AWindowResizeMovesTheHandlesOfAnAnchoredChild;
    [Test]
    procedure ADragHidingTheScrollBarOfAFrameRootEndsOnTheGrid;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Types,
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  Vcl.Controls,
  Vcl.Forms,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.Handles,
  Vallenta.FormEditor.Surface.Undo,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // borderless_form.dfm declares a form root with BorderStyle bsNone, 416 by
  // 240 pixels, stored at 120, 80; basic_form.dfm a form root with a sizing
  // border and a caption, 360 by 220 client pixels, whose Edit1 is anchored
  // to the right; frame_basic.dfm a frame root of 320 by 200 pixels;
  // frame_scrolled.dfm a frame root of 320 by 200 pixels holding a panel whose
  // right edge lies at 344, so the frame shows a horizontal scroll bar.
  BorderlessFixture = 'borderless_form.dfm';
  SizeableFixture = 'basic_form.dfm';
  FrameFixture = 'frame_basic.dfm';
  ScrolledFrameFixture = 'frame_scrolled.dfm';
  // Growth of the root's window in the window resize cases, in pixels.
  GrowBy: TPoint = (X: 64; Y: 40);
  // Grab handles of a selected root.
  RootKinds = [hkRight, hkBottom, hkBottomRight];
  // Cursor travel of the resize drag, in pixels; a multiple of the grid step
  // on both axes.
  DragBy: TPoint = (X: 40; Y: 24);
  // Press position in the handle's client coordinates.
  PressAt: TPoint = (X: 2; Y: 2);

type
  TFormAccess = class(TCustomForm);

  // One form or frame fixture loaded into a designer and embedded in the
  // scroll box of a window shown at the bottom of the z-order without
  // activation. The cursor position is restored when the session is freed.
  TShownRootSession = class
  private
    FLog: TDesignLog;
    FUndo: TUndoStack;
    FHost: TForm;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
    FSaved: TPoint;
    function GetRoot: TWinControl;
    function CaptureDocument(Sender: TObject): TDocumentSnapshot;
  public
    constructor Create(const AFixture: string);
    destructor Destroy; override;
    property Host: TForm read FHost;
    property Designer: TFormDesigner read FDesigner;
    // The document history the designer records its steps in.
    property Undo: TUndoStack read FUndo;
    // The hook host: the designed form itself, or the host form of a frame.
    property HostForm: TCustomForm read FDocument.HostForm;
    // The designed root, a form or a frame.
    property Root: TWinControl read GetRoot;
  end;

{ TShownRootSession }

constructor TShownRootSession.Create(const AFixture: string);
var
  Loader: TFormLoader;
  Surface: TScrollBox;
  FileName: string;
begin
  inherited Create;
  GetCursorPos(FSaved);
  BeginDesignerSession;
  FileName := FixtureFile(AFixture);
  FLog := TDesignLog.Create;
  FUndo := TUndoStack.Create;
  FUndo.OnCapture := CaptureDocument;
  FHost := TForm.CreateNew(nil);
  FHost.SetBounds(0, 0, 900, 700);
  Surface := TScrollBox.Create(FHost);
  Surface.Parent := FHost;
  Surface.Align := alClient;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.Prepare(FileName);
    FDocument := CreateDesignDocument(Loader.RootKind);
    FDesigner := TFormDesigner.Create(FDocument.HostForm, FDocument.Root, FLog);
    FDesigner.UndoStack := FUndo;
    Loader.StreamInto(FDocument.Root);
    FDesigner.AttachLoaded(FileName, Loader.ExtractEventMap,
      Loader.ExtractPreserved, Loader.ExtractFrames, Loader.ExtractAncestor,
      Loader.LoadedState);
    if Loader.RootKind = drFrame then
      EmbedDesignedFrame(FDocument, Surface)
    else
      EmbedDesignedForm(FDocument.HostForm, Surface, Loader.LoadedState);
  finally
    Loader.Free;
  end;
  FDesigner.ShowPlaceholders;
  FDesigner.BeginEditing;
  FHost.Visible := True;
  SetWindowPos(FHost.Handle, HWND_BOTTOM, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  Application.ProcessMessages;
end;

destructor TShownRootSession.Destroy;
begin
  ReleaseCapture;
  SetCursorPos(FSaved.X, FSaved.Y);
  // The designer is freed before the document: it holds the preserved model
  // whose placeholders the document also parents and would free a second time.
  FreeAndNil(FDesigner);
  if FDocument.Root <> nil then
    FreeDesignDocument(FDocument);
  FHost.Free;
  FUndo.Free;
  FLog.Free;
  inherited Destroy;
end;

function TShownRootSession.GetRoot: TWinControl;
begin
  Result := FDocument.Root as TWinControl;
end;

function TShownRootSession.CaptureDocument(Sender: TObject): TDocumentSnapshot;
begin
  Result := FDesigner.CaptureSnapshot;
end;

procedure PointAt(const ASpot: TPoint);
var
  Reached: TPoint;
begin
  SetCursorPos(ASpot.X, ASpot.Y);
  GetCursorPos(Reached);
  Assert.AreEqual<TPoint>(ASpot, Reached,
    'the premise: the cursor is where the case aims');
end;

// The shown grab handle of AKind at any depth below AParent; nil when there
// is none. ADraggable demands a resize cursor, which an inert handle lacks.
function ShownHandle(AParent: TWinControl; AKind: THandleKind;
  ADraggable: Boolean): THandleWindow;
var
  I: Integer;
  Control: TControl;
begin
  for I := 0 to AParent.ControlCount - 1 do
  begin
    Control := AParent.Controls[I];
    if (Control is THandleWindow) and (THandleWindow(Control).Kind = AKind) and
      Control.Visible and (not ADraggable or (Control.Cursor <> crDefault)) then
      Exit(THandleWindow(Control));
    if Control is TWinControl then
    begin
      Result := ShownHandle(TWinControl(Control), AKind, ADraggable);
      if Result <> nil then
        Exit;
    end;
  end;
  Result := nil;
end;

function KindName(AKind: THandleKind): string;
begin
  Result := GetEnumName(TypeInfo(THandleKind), Ord(AKind));
end;

// The point of the root's window rectangle, in screen coordinates, on which a
// handle of AKind is centred.
function HandleSpot(ARoot: TWinControl; AKind: THandleKind): TPoint;
var
  Bounds: TRect;
begin
  GetWindowRect(ARoot.Handle, Bounds);
  case AKind of
    hkRight: Result := Point(Bounds.Right, (Bounds.Top + Bounds.Bottom) div 2);
    hkBottom: Result := Point((Bounds.Left + Bounds.Right) div 2, Bounds.Bottom);
  else
    Result := Bounds.BottomRight;
  end;
end;

// Asserts that the centre of AHandle lies within HandleSize pixels of ASpot,
// both in screen coordinates.
procedure AssertCentredOn(AHandle: THandleWindow; const ASpot: TPoint);
var
  Centre: TPoint;
begin
  Centre := AHandle.ClientToScreen(
    Point(AHandle.Width div 2, AHandle.Height div 2));
  Assert.IsTrue((Abs(Centre.X - ASpot.X) <= HandleSize) and
    (Abs(Centre.Y - ASpot.Y) <= HandleSize), Format(
    'the %s handle is centred at %d,%d, away from the selection''s edge at %d,%d',
    [KindName(AHandle.Kind), Centre.X, Centre.Y, ASpot.X, ASpot.Y]));
end;

// The root's stored position: a parented form root keeps it apart from where
// its window is shown.
function StoredPosition(ARoot: TWinControl): TPoint;
begin
  if ARoot is TCustomForm then
    Result := Point(TCustomForm(ARoot).Left, TCustomForm(ARoot).Top)
  else
    Result := Point(ARoot.Left, ARoot.Top);
end;

// The shown outline strips at any depth below AParent.
function ShownStrips(AParent: TWinControl): TArray<TFrameStrip>;
var
  I: Integer;
  Control: TControl;
begin
  Result := nil;
  for I := 0 to AParent.ControlCount - 1 do
  begin
    Control := AParent.Controls[I];
    if (Control is TFrameStrip) and Control.Visible then
      Result := Result + [TFrameStrip(Control)];
    if Control is TWinControl then
      Result := Result + ShownStrips(TWinControl(Control));
  end;
end;

// Asserts an outline shown below AParent, every strip of it inside its
// parent's client area.
procedure AssertOutlineInView(AParent: TWinControl);
var
  Strips: TArray<TFrameStrip>;
  Strip: TFrameStrip;
begin
  Strips := ShownStrips(AParent);
  Assert.IsTrue(Length(Strips) > 0, 'the premise: the resize shows an outline');
  for Strip in Strips do
    Assert.IsTrue(Strip.Parent.ClientRect.Contains(Strip.BoundsRect), Format(
      'the resize outline is cut off by its parent %s: a strip at ' +
      '%d,%d,%d,%d in a client area of %d by %d', [Strip.Parent.ClassName,
      Strip.Left, Strip.Top, Strip.Left + Strip.Width, Strip.Top + Strip.Height,
      Strip.Parent.ClientWidth, Strip.Parent.ClientHeight]));
end;

// Asserts the handles of RootKinds draggable on the root's right edge, bottom
// edge and bottom-right corner and inside their parent's client area, and no
// other handle shown.
procedure AssertRootHandlesShown(ASession: TShownRootSession);
var
  Kind: THandleKind;
  Handle: THandleWindow;
begin
  for Kind := Low(THandleKind) to High(THandleKind) do
    if Kind in RootKinds then
    begin
      Handle := ShownHandle(ASession.Host, Kind, True);
      Assert.IsNotNull(Handle, Format(
        'the selected root wears no draggable %s handle', [KindName(Kind)]));
      AssertCentredOn(Handle, HandleSpot(ASession.Root, Kind));
      Assert.IsTrue(Handle.Parent.ClientRect.Contains(Handle.BoundsRect),
        Format('the %s handle is cut off by its parent %s', [KindName(Kind),
        Handle.Parent.ClassName]));
    end
    else
      Assert.IsNull(ShownHandle(ASession.Host, Kind, False), Format(
        'the selected root wears a %s handle', [KindName(Kind)]));
end;

// Selects the root of ASession and asserts its handles as
// AssertRootHandlesShown does.
procedure AssertRootHandles(ASession: TShownRootSession);
begin
  ASession.Designer.SelectComponent(ASession.Root);
  Assert.IsTrue(ASession.Designer.Selected = ASession.Root,
    'the premise: the root is selected');
  AssertRootHandlesShown(ASession);
end;

// Selects the root of ASession and returns its draggable bottom-right handle.
function SelectedRootCorner(ASession: TShownRootSession): THandleWindow;
begin
  ASession.Designer.SelectComponent(ASession.Root);
  Assert.IsTrue(ASession.Designer.Selected = ASession.Root,
    'the premise: the root is selected');
  Result := ShownHandle(ASession.Host, hkBottomRight, True);
  Assert.IsNotNull(Result,
    'the selected root wears no draggable bottom-right handle');
end;

// Drags AHandle by DragBy from PressAt, the cursor following the drag.
// ADuring runs after the move and before the button is released.
procedure DragHandle(AHandle: THandleWindow; const ADuring: TProc = nil);
var
  Spot: TPoint;
begin
  Spot := AHandle.ClientToScreen(PressAt);
  PointAt(Spot);
  AHandle.Perform(WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(PressAt.X, PressAt.Y));
  PointAt(Point(Spot.X + DragBy.X, Spot.Y + DragBy.Y));
  AHandle.Perform(WM_MOUSEMOVE, MK_LBUTTON,
    MakeLParam(PressAt.X + DragBy.X, PressAt.Y + DragBy.Y));
  if Assigned(ADuring) then
    ADuring;
  AHandle.Perform(WM_LBUTTONUP, 0,
    MakeLParam(PressAt.X + DragBy.X, PressAt.Y + DragBy.Y));
end;

// Selects the root of ASession, drags its bottom-right handle by DragBy and
// asserts the outline in view during the drag; then the client area grown by
// that distance, within one grid step, the stored position kept, the handle on
// the new corner, the document modified and one undo step recorded.
procedure AssertResizedByHandleDrag(ASession: TShownRootSession);
var
  Handle: THandleWindow;
  Before, Expected: TSize;
  Position: TPoint;
  Placement: TPosition;
  Step: Integer;
begin
  Handle := SelectedRootCorner(ASession);
  Before := TSize.Create(ASession.Root.ClientWidth, ASession.Root.ClientHeight);
  Position := StoredPosition(ASession.Root);
  Placement := TFormAccess(ASession.HostForm).Position;
  Application.ProcessMessages;
  Step := ASession.Undo.LastStep;
  DragHandle(Handle,
    procedure
    begin
      AssertOutlineInView(ASession.Host);
    end);
  Application.ProcessMessages;
  Assert.AreEqual(Step + 1, ASession.Undo.LastStep,
    'the resize did not record exactly one undo step');
  Expected := TSize.Create(Before.cx + DragBy.X, Before.cy + DragBy.Y);
  Assert.IsTrue(
    (Abs(ASession.Root.ClientWidth - Expected.cx) < ASession.Designer.GridSize) and
    (Abs(ASession.Root.ClientHeight - Expected.cy) < ASession.Designer.GridSize),
    Format('the drag left the client area at %d by %d, expected about %d by %d',
    [ASession.Root.ClientWidth, ASession.Root.ClientHeight, Expected.cx,
    Expected.cy]));
  Assert.AreEqual<TPoint>(Position, StoredPosition(ASession.Root),
    'the resize changed the root''s stored position');
  Assert.AreEqual(Ord(Placement), Ord(TFormAccess(ASession.HostForm).Position),
    'the resize changed the form''s Position');
  AssertCentredOn(Handle, HandleSpot(ASession.Root, hkBottomRight));
  Assert.IsTrue(ASession.Designer.Dirty, 'the resize left the document clean');
end;

// The point of AControl's bounds, in screen coordinates, on which a handle of
// AKind is centred.
function ControlSpot(AControl: TControl; AKind: THandleKind): TPoint;
var
  Bounds: TRect;
  Middle: TPoint;
begin
  Bounds.TopLeft := AControl.Parent.ClientToScreen(AControl.BoundsRect.TopLeft);
  Bounds.BottomRight :=
    AControl.Parent.ClientToScreen(AControl.BoundsRect.BottomRight);
  Middle := Bounds.CenterPoint;
  case AKind of
    hkTopLeft: Result := Bounds.TopLeft;
    hkTop: Result := Point(Middle.X, Bounds.Top);
    hkTopRight: Result := Point(Bounds.Right, Bounds.Top);
    hkLeft: Result := Point(Bounds.Left, Middle.Y);
    hkRight: Result := Point(Bounds.Right, Middle.Y);
    hkBottomLeft: Result := Point(Bounds.Left, Bounds.Bottom);
    hkBottom: Result := Point(Middle.X, Bounds.Bottom);
  else
    Result := Bounds.BottomRight;
  end;
end;

// Grows the root's window by GrowBy as a drag on its window frame does: the
// size messages of SetWindowPos between WM_ENTERSIZEMOVE and WM_EXITSIZEMOVE,
// which the system's sizing loop sends around the drag.
procedure GrowRootWindow(ASession: TShownRootSession);
var
  Grown: TSize;
begin
  Grown := TSize.Create(ASession.Root.Width + GrowBy.X,
    ASession.Root.Height + GrowBy.Y);
  SendMessage(ASession.Root.Handle, WM_ENTERSIZEMOVE, 0, 0);
  SetWindowPos(ASession.Root.Handle, 0, 0, 0, Grown.cx, Grown.cy,
    SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE);
  SendMessage(ASession.Root.Handle, WM_EXITSIZEMOVE, 0, 0);
  Application.ProcessMessages;
  Assert.AreEqual(Grown.cx, ASession.Root.Width, 'the premise: the window grew');
end;

// Sends AMsg to every window in the child tree of AWindow: each window before
// its children when ATopDown is True, after them when it is False.
procedure SendToChildTree(AWindow: HWND; AMsg: Cardinal; ATopDown: Boolean);
var
  Child: HWND;
begin
  Child := GetWindow(AWindow, GW_CHILD);
  while Child <> 0 do
  begin
    if ATopDown then
      SendMessage(Child, AMsg, 0, 0);
    SendToChildTree(Child, AMsg, ATopDown);
    if not ATopDown then
      SendMessage(Child, AMsg, 0, 0);
    Child := GetWindow(Child, GW_HWNDNEXT);
  end;
end;

// Rescales the window of ASession to 144 PPI, or to 96 when it is at 144, in
// the order of a monitor DPI change: WM_DPICHANGED_BEFOREPARENT to its child
// windows from the bottom up, the rescale of the window, then
// WM_DPICHANGED_AFTERPARENT from the top down. ADuring runs before the rescale,
// as a resize by Windows inside the change does.
procedure RescaleHost(ASession: TShownRootSession; const ADuring: TProc = nil);
var
  Target: Integer;
begin
  if ASession.Host.PixelsPerInch = 144 then
    Target := 96
  else
    Target := 144;
  SendToChildTree(ASession.Host.Handle, WM_DPICHANGED_BEFOREPARENT, False);
  if Assigned(ADuring) then
    ADuring;
  ASession.Host.ScaleForPPI(Target);
  SendToChildTree(ASession.Host.Handle, WM_DPICHANGED_AFTERPARENT, True);
  Application.ProcessMessages;
  Assert.AreEqual(Target, ASession.Host.PixelsPerInch,
    'the premise: the window is rescaled');
end;

// Asserts that a rescale of the root's form to its current PPI keeps the
// root's client size. That rescale applies the form's stored client size again.
procedure AssertSamePPIRescaleKeepsTheClientSize(ASession: TShownRootSession);
var
  Resized: TSize;
begin
  Resized := TSize.Create(ASession.Root.ClientWidth, ASession.Root.ClientHeight);
  ASession.HostForm.ScaleForPPI(ASession.HostForm.CurrentPPI);
  Application.ProcessMessages;
  Assert.IsTrue((ASession.Root.ClientWidth = Resized.cx) and
    (ASession.Root.ClientHeight = Resized.cy), Format(
    'a rescale to the same PPI changed the client size from %d by %d to %d by %d',
    [Resized.cx, Resized.cy, ASession.Root.ClientWidth,
    ASession.Root.ClientHeight]));
end;

// The document image streamed by a snapshot of ASession.
function DocumentImage(ASession: TShownRootSession): TBytes;
var
  Snapshot: TDocumentSnapshot;
begin
  Snapshot := ASession.Designer.CaptureSnapshot;
  Assert.IsNotNull(Snapshot, 'the premise: the document is captured');
  try
    SetLength(Result, Snapshot.Data.Size);
    Snapshot.Data.Position := 0;
    if Length(Result) > 0 then
      Snapshot.Data.ReadBuffer(Result[0], Length(Result));
  finally
    Snapshot.Free;
  end;
end;

// Asserts that a rescale of the window holding the root leaves the document
// as authored: the root's size and stored position, its image and its clean
// state. ADuring is handed to RescaleHost.
procedure AssertRescaleLeavesTheDocument(ASession: TShownRootSession;
  const ADuring: TProc = nil);
var
  Size: TSize;
  Position: TPoint;
  Image, Rescaled: TBytes;
begin
  Assert.IsFalse(ASession.Designer.Dirty,
    'the premise: the document opens unmodified');
  Size := TSize.Create(ASession.Root.Width, ASession.Root.Height);
  Position := StoredPosition(ASession.Root);
  Image := DocumentImage(ASession);
  RescaleHost(ASession, ADuring);
  Assert.IsTrue((ASession.Root.Width = Size.cx) and
    (ASession.Root.Height = Size.cy), Format(
    'the rescale took the root from %d by %d to %d by %d', [Size.cx, Size.cy,
    ASession.Root.Width, ASession.Root.Height]));
  Assert.AreEqual<TPoint>(Position, StoredPosition(ASession.Root),
    'the rescale changed the root''s stored position');
  Assert.IsFalse(csDesignInstance in ASession.HostForm.ComponentState,
    'the rescale left the hook host a design instance');
  Rescaled := DocumentImage(ASession);
  Assert.IsTrue((Length(Rescaled) = Length(Image)) and
    ((Length(Image) = 0) or CompareMem(@Rescaled[0], @Image[0], Length(Image))),
    'the rescale changed the document image');
  Assert.IsFalse(ASession.Designer.Dirty, 'the rescale modified the document');
end;

{ TRootHandleTests }

procedure TRootHandleTests.ABorderlessFormRootWearsTheRightAndBottomHandles;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(BorderlessFixture);
  try
    Assert.AreEqual(Ord(bsNone), Ord(Session.HostForm.BorderStyle),
      'the premise: the root has no border');
    AssertRootHandles(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.ASizeableFormRootWearsTheRightAndBottomHandles;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    Assert.AreEqual(Ord(bsSizeable), Ord(Session.HostForm.BorderStyle),
      'the premise: the root has a sizing border');
    AssertRootHandles(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.AFrameRootWearsTheRightAndBottomHandles;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(FrameFixture);
  try
    Assert.IsTrue(Session.Root is TFrame, 'the premise: the root is a frame');
    AssertRootHandles(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.DraggingAHandleResizesABorderlessFormRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(BorderlessFixture);
  try
    AssertResizedByHandleDrag(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.DraggingAHandleResizesASizeableFormRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    AssertResizedByHandleDrag(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.DraggingAHandleResizesAFrameRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(FrameFixture);
  try
    Assert.IsTrue(Session.Root is TFrame, 'the premise: the root is a frame');
    AssertResizedByHandleDrag(Session);
  finally
    Session.Free;
  end;
end;

// SetWindowPos stands in for the window frame drag, which sends the same
// size messages from inside the system's sizing loop.
procedure TRootHandleTests.AWindowResizeMovesTheHandlesOfAFormRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    AssertRootHandles(Session);
    GrowRootWindow(Session);
    AssertRootHandlesShown(Session);
  finally
    Session.Free;
  end;
end;

// A rescale of the window rescales the scroll box holding a form root's
// handles, while the form root keeps its size.
procedure TRootHandleTests.ARescaledWindowKeepsTheHandlesOnAFormRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(BorderlessFixture);
  try
    AssertRootHandles(Session);
    RescaleHost(Session);
    AssertRootHandlesShown(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.ARescaleKeepsTheClientSizeAHandleDragGaveAFormRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(BorderlessFixture);
  try
    AssertResizedByHandleDrag(Session);
    AssertSamePPIRescaleKeepsTheClientSize(Session);
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.ARescaleKeepsTheClientSizeAWindowResizeGaveAFormRoot;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    GrowRootWindow(Session);
    AssertSamePPIRescaleKeepsTheClientSize(Session);
  finally
    Session.Free;
  end;
end;

// The object inspector writes Width through the published property, which
// reaches the TControl setter, and reports the edit with NotifyEdited.
procedure TRootHandleTests.ARescaleKeepsTheClientSizeAWidthEditGaveAFormRoot;
var
  Session: TShownRootSession;
  Edited: Integer;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    Edited := Session.Root.Width + GrowBy.X;
    SetOrdProp(Session.Root, 'Width', Edited);
    Session.Designer.NotifyEdited;
    Application.ProcessMessages;
    Assert.AreEqual(Edited, Session.Root.Width, 'the premise: the Width edit applied');
    AssertSamePPIRescaleKeepsTheClientSize(Session);
  finally
    Session.Free;
  end;
end;

// A size change of the root between the two child-window messages of a monitor
// change, here from SetWindowPos, is not an edit.
procedure TRootHandleTests.AResizeInsideAMonitorChangeLeavesAFormRootAsAuthored;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    AssertRescaleLeavesTheDocument(Session,
      procedure
      begin
        SetWindowPos(Session.Root.Handle, 0, 0, 0, Session.Root.Width,
          Session.Root.Height + GrowBy.Y,
          SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE);
      end);
  finally
    Session.Free;
  end;
end;

// A document keeps the geometry it was authored at, whatever PPI the window
// holding it is displayed at.
procedure TRootHandleTests.ARescaledWindowLeavesAFormRootAsAuthored;
var
  Session: TShownRootSession;
begin
  Session := TShownRootSession.Create(BorderlessFixture);
  try
    AssertRescaleLeavesTheDocument(Session);
  finally
    Session.Free;
  end;
end;

// The frame's host form is presentation, but a host scaled away from the frame
// would leave the frame's handles outside it.
procedure TRootHandleTests.ARescaledWindowLeavesAFrameRootAsAuthored;
var
  Session: TShownRootSession;
  HostSize: TSize;
begin
  Session := TShownRootSession.Create(FrameFixture);
  try
    Assert.IsTrue(Session.Root is TFrame, 'the premise: the root is a frame');
    HostSize := TSize.Create(Session.HostForm.ClientWidth,
      Session.HostForm.ClientHeight);
    AssertRescaleLeavesTheDocument(Session);
    Assert.IsTrue((Session.HostForm.ClientWidth = HostSize.cx) and
      (Session.HostForm.ClientHeight = HostSize.cy), Format(
      'the rescale took the frame''s host from %d by %d to %d by %d',
      [HostSize.cx, HostSize.cy, Session.HostForm.ClientWidth,
      Session.HostForm.ClientHeight]));
  finally
    Session.Free;
  end;
end;

procedure TRootHandleTests.AWindowResizeMovesTheHandlesOfAnAnchoredChild;
var
  Session: TShownRootSession;
  Edit: TControl;
  Width: Integer;
  Kind: THandleKind;
  Handle: THandleWindow;
begin
  Session := TShownRootSession.Create(SizeableFixture);
  try
    Edit := Session.Root.FindComponent('Edit1') as TControl;
    Assert.IsTrue(akRight in Edit.Anchors,
      'the premise: Edit1 is anchored to the right');
    Session.Designer.SelectComponent(Edit);
    Assert.IsTrue(Session.Designer.Selected = Edit,
      'the premise: Edit1 is selected');
    Width := Edit.Width;
    GrowRootWindow(Session);
    Assert.AreEqual(Width + GrowBy.X, Edit.Width,
      'the premise: Edit1 follows the window');
    for Kind := Low(THandleKind) to High(THandleKind) do
    begin
      Handle := ShownHandle(Session.Host, Kind, True);
      Assert.IsNotNull(Handle, Format('Edit1 wears no draggable %s handle',
        [KindName(Kind)]));
      AssertCentredOn(Handle, ControlSpot(Edit, Kind));
    end;
  finally
    Session.Free;
  end;
end;

// The grid is drawn from the client origin, so a drag on a root's handle ends
// on a whole number of grid steps, also when it hides a scroll bar.
procedure TRootHandleTests.ADragHidingTheScrollBarOfAFrameRootEndsOnTheGrid;
var
  Session: TShownRootSession;
  Bar: TControlScrollBar;
  Grid: Integer;
begin
  Session := TShownRootSession.Create(ScrolledFrameFixture);
  try
    Assert.IsTrue(Session.Root is TFrame, 'the premise: the root is a frame');
    Bar := TFrame(Session.Root).HorzScrollBar;
    Assert.IsTrue(Bar.IsScrollBarVisible, Format(
      'the premise: the frame shows a horizontal scroll bar (range %d, client ' +
      'width %d, WS_HSCROLL %s, AutoScroll %s)', [Bar.Range,
      Session.Root.ClientWidth, BoolToStr(GetWindowLong(Session.Root.Handle,
      GWL_STYLE) and WS_HSCROLL <> 0, True), BoolToStr(TFrame(Session.Root).AutoScroll,
      True)]));
    DragHandle(SelectedRootCorner(Session));
    Application.ProcessMessages;
    Assert.IsFalse(Bar.IsScrollBarVisible,
      'the premise: the drag widens the frame past its panel');
    Grid := Session.Designer.GridSize;
    Assert.IsTrue((Session.Root.ClientWidth mod Grid = 0) and
      (Session.Root.ClientHeight mod Grid = 0), Format(
      'the drag left the client area at %d by %d, off the grid of %d pixels',
      [Session.Root.ClientWidth, Session.Root.ClientHeight, Grid]));
  finally
    Session.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TRootHandleTests);

end.
