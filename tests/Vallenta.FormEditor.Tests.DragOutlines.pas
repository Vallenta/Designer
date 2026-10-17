// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.DragOutlines;

// The outlines shown while a selection is dragged: the primary's drag frame,
// and one thinner outline in its own parent for every other member that the
// drop moves. The cases move the system cursor and restore it; an interactive
// desktop session is required.

interface

uses
  DUnitX.TestFramework;

type
  // Drag frame and member outlines of a move or resize, on a form root built
  // in code and on a fixture holding a placeholder.
  [TestFixture]
  TDragOutlineTests = class
  public
    [Test]
    procedure AMovedGroupOutlinesEveryOtherMemberThinnerThanThePrimary;
    [Test]
    procedure EveryMemberDropsOnItsOutline;
    [Test]
    procedure ATilePrimaryOutlinesTheControlsOfItsGroup;
    [Test]
    procedure CancellingTheMoveTakesTheOutlinesAway;
    [Test]
    procedure AResizeOutlinesThePrimaryAlone;
    [Test]
    procedure APlaceholderInAMovedGroupIsNotOutlined;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Types,
  System.Classes,
  System.SysUtils,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.Tiles,
  Vallenta.FormEditor.Surface.Handles,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // preserved_unknown.dfm keeps FancyGrid1, a TFancyGrid, as a placeholder,
  // and holds the button SideButton.
  PreservedFixture = 'preserved_unknown.dfm';
  // Cursor travel of a drag, in pixels; off the grid on both axes, so the
  // frame shows a snapped offset.
  DragBy: TPoint = (X: 33; Y: 17);
  // Press position in the pressed control's client coordinates.
  PressAt: TPoint = (X: 20; Y: 10);

type
  TComponentAccess = class(TComponent);

  // One design document on a form root, 480 by 320: Button1 and Button2 on
  // the root, Panel1 at 200, 120, 200 by 100 holding Inner at 10, 10, and the
  // tile Clock1 at 304, 24. Hook is the interface through which the VCL routes
  // a control's messages; Saved is the cursor position restored by Release.
  TGroupSession = record
    Document: TDesignDocument;
    Log: TDesignLog;
    Designer: TFormDesigner;
    Button1: TButton;
    Button2: TButton;
    Panel1: TPanel;
    Inner: TButton;
    Clock1: TTimer;
    Hook: IDesignerHook;
    Saved: TPoint;
    procedure Build;
    procedure Release;
    // Selects Button2, Inner, Clock1 and Button1; Button1, selected last, is
    // the primary.
    procedure SelectGroup;
  end;

  // One fixture loaded into a designer, inside a designer session. The
  // cursor position is restored when the session is freed.
  TFixtureSession = class
  private
    FLog: TDesignLog;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
    FHook: IDesignerHook;
    FSaved: TPoint;
  public
    constructor Create(const AFixture: string);
    destructor Destroy; override;
    property Designer: TFormDesigner read FDesigner;
    // Interface through which the VCL routes a control's messages.
    property Hook: IDesignerHook read FHook;
  end;

{ TGroupSession }

procedure TGroupSession.Build;

  function AddButton(const AName: string; AParent: TWinControl; ALeft, ATop,
    AWidth, AHeight: Integer): TButton;
  begin
    Result := TButton.Create(Document.Root);
    Result.Name := AName;
    Result.Parent := AParent;
    Result.SetBounds(ALeft, ATop, AWidth, AHeight);
  end;

begin
  GetCursorPos(Saved);
  Log := TDesignLog.Create;
  Document := CreateDesignDocument(drForm);
  Document.HostForm.ClientWidth := 480;
  Document.HostForm.ClientHeight := 320;
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  Button1 := AddButton('Button1', Document.HostForm, 24, 24, 120, 25);
  Button2 := AddButton('Button2', Document.HostForm, 24, 72, 120, 25);
  Panel1 := TPanel.Create(Document.Root);
  Panel1.Name := 'Panel1';
  Panel1.Parent := Document.HostForm;
  Panel1.SetBounds(200, 120, 200, 100);
  Inner := AddButton('Inner', Panel1, 10, 10, 60, 20);
  Clock1 := TTimer.Create(Document.Root);
  Clock1.Name := 'Clock1';
  SetTilePosition(Clock1, 304, 24);
  TComponentAccess(Document.Root).SetDesigning(True);
  if not Supports(Designer, IDesignerHook, Hook) then
    raise Exception.Create('the designer answers no IDesignerHook');
end;

procedure TGroupSession.Release;
begin
  ReleaseCapture;
  SetCursorPos(Saved.X, Saved.Y);
  // Cleared before the designer is freed: the interface is not reference
  // counted, so the record's finalization would call _Release on a freed
  // object.
  Hook := nil;
  FreeAndNil(Designer);
  FreeDesignDocument(Document);
  FreeAndNil(Log);
end;

procedure TGroupSession.SelectGroup;
begin
  Designer.SelectMany([Button2, Inner, Clock1, Button1]);
end;

{ TFixtureSession }

constructor TFixtureSession.Create(const AFixture: string);
var
  Loader: TFormLoader;
  FileName: string;
begin
  inherited Create;
  GetCursorPos(FSaved);
  BeginDesignerSession;
  FileName := FixtureFile(AFixture);
  FLog := TDesignLog.Create;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.Prepare(FileName);
    FDocument := CreateDesignDocument(Loader.RootKind);
    FDesigner := TFormDesigner.Create(FDocument.HostForm, FDocument.Root, FLog);
    Loader.StreamInto(FDocument.Root);
    FDesigner.AttachLoaded(FileName, Loader.ExtractEventMap,
      Loader.ExtractPreserved, Loader.ExtractFrames, Loader.ExtractAncestor,
      Loader.LoadedState);
    FDesigner.ShowPlaceholders;
    FDesigner.BeginEditing;
  finally
    Loader.Free;
  end;
  if not Supports(FDesigner, IDesignerHook, FHook) then
    raise Exception.Create('the designer answers no IDesignerHook');
end;

destructor TFixtureSession.Destroy;
begin
  ReleaseCapture;
  SetCursorPos(FSaved.X, FSaved.Y);
  // The hook is cleared before the designer is freed, as it is not reference
  // counted, and the designer before the document: the placeholders are
  // parented into the document and would be freed a second time.
  FHook := nil;
  FreeAndNil(FDesigner);
  FreeDesignDocument(FDocument);
  FLog.Free;
  inherited Destroy;
end;

// Puts the cursor on ASpot, given in screen coordinates.
procedure PointAt(const ASpot: TPoint);
var
  Reached: TPoint;
begin
  SetCursorPos(ASpot.X, ASpot.Y);
  GetCursorPos(Reached);
  Assert.AreEqual<TPoint>(ASpot, Reached,
    'the premise: the cursor is where the case aims');
end;

// Sends AMessage carrying AWParam through AHook, from ASender.
function Send(const AHook: IDesignerHook; AMessage: Cardinal;
  ASender: TControl; AWParam: WPARAM = 0): Boolean;
var
  Msg: TMessage;
begin
  Msg := Default(TMessage);
  Msg.Msg := AMessage;
  Msg.WParam := AWParam;
  Result := AHook.IsDesignMsg(ASender, Msg);
end;

// Presses at ASpot, in screen coordinates, with the messages sent from
// ASender, and moves the cursor by DragBy with the button held, which leaves
// a move running.
procedure StartMoveAt(const AHook: IDesignerHook; ASender: TControl;
  const ASpot: TPoint);
begin
  PointAt(ASpot);
  Send(AHook, WM_LBUTTONDOWN, ASender);
  PointAt(Point(ASpot.X + DragBy.X, ASpot.Y + DragBy.Y));
  Send(AHook, WM_MOUSEMOVE, ASender);
end;

// StartMoveAt with the press on AControl at PressAt.
procedure StartMove(const AHook: IDesignerHook; AControl: TControl);
begin
  StartMoveAt(AHook, AControl, AControl.ClientToScreen(PressAt));
end;

function Moved(const ARect: TRect; const ADelta: TPoint): TRect;
begin
  Result := ARect;
  Result.Offset(ADelta);
end;

// Offset of the drag frame from AOrigin, the primary's bounds before the
// drop.
function FrameOffset(ADesigner: TFormDesigner; const AOrigin: TRect): TPoint;
begin
  Result := Point(ADesigner.DragFrame.ShownRect.Left - AOrigin.Left,
    ADesigner.DragFrame.ShownRect.Top - AOrigin.Top);
end;

function ShownOutlines(ADesigner: TFormDesigner): Integer;
var
  Frame: TDragFrame;
begin
  Result := 0;
  for Frame in ADesigner.MemberFrames do
    if Frame.ShownIn <> nil then
      Inc(Result);
end;

// The member outline shown in AParent at ARect; nil when there is none.
function OutlineAt(ADesigner: TFormDesigner; AParent: TWinControl;
  const ARect: TRect): TDragFrame;
var
  Frame: TDragFrame;
begin
  for Frame in ADesigner.MemberFrames do
    if (Frame.ShownIn = AParent) and (Frame.ShownRect = ARect) then
      Exit(Frame);
  Result := nil;
end;

// The draggable grab handle of AKind in AHost: the primary's handles carry a
// resize cursor, the inert handles of the other members none.
function PrimaryHandle(AHost: TWinControl; AKind: THandleKind): THandleWindow;
var
  I: Integer;
begin
  for I := 0 to AHost.ControlCount - 1 do
    if (AHost.Controls[I] is THandleWindow) and
      (THandleWindow(AHost.Controls[I]).Kind = AKind) and
      (AHost.Controls[I].Cursor <> crDefault) then
      Exit(THandleWindow(AHost.Controls[I]));
  Result := nil;
end;

procedure AssertRect(const AExpected, AActual: TRect; const AWhat: string);
begin
  Assert.IsTrue(AExpected = AActual, Format('%s: expected %d,%d,%d,%d, got %d,%d,%d,%d',
    [AWhat, AExpected.Left, AExpected.Top, AExpected.Right, AExpected.Bottom,
    AActual.Left, AActual.Top, AActual.Right, AActual.Bottom]));
end;

// Asserts a member outline at ARect in AParent, thinner than the drag frame.
procedure AssertOutlined(ADesigner: TFormDesigner; const AWhat: string;
  AParent: TWinControl; const ARect: TRect);
var
  Outline: TDragFrame;
begin
  Outline := OutlineAt(ADesigner, AParent, ARect);
  Assert.IsNotNull(Outline,
    Format('%s is not outlined where the drop puts it', [AWhat]));
  Assert.IsTrue(Outline.Thickness < ADesigner.DragFrame.Thickness,
    Format('%s is outlined as wide as the primary', [AWhat]));
end;

{ TDragOutlineTests }

// The group spans two parents and holds a tile.
procedure TDragOutlineTests.AMovedGroupOutlinesEveryOtherMemberThinnerThanThePrimary;
var
  Session: TGroupSession;
  Delta: TPoint;
begin
  Session.Build;
  try
    Session.SelectGroup;
    StartMove(Session.Hook, Session.Button1);
    Assert.IsTrue(Session.Designer.DragFrame.ShownIn = Session.Document.HostForm,
      'the premise: the primary''s frame is shown');
    Delta := FrameOffset(Session.Designer, Session.Button1.BoundsRect);
    Assert.IsFalse((Delta.X = 0) and (Delta.Y = 0),
      'the premise: the frame left the primary''s bounds');
    Assert.AreEqual(FrameThickness, Session.Designer.DragFrame.Thickness,
      'the primary''s frame is not drawn bold');
    Assert.AreEqual(3, ShownOutlines(Session.Designer),
      'the outlines do not match the other members one for one');
    AssertOutlined(Session.Designer, 'Button2', Session.Document.HostForm,
      Moved(Session.Button2.BoundsRect, Delta));
    AssertOutlined(Session.Designer, 'Inner', Session.Panel1,
      Moved(Session.Inner.BoundsRect, Delta));
    AssertOutlined(Session.Designer, 'Clock1', Session.Document.HostForm,
      Moved(TileGlyphBounds(Session.Clock1), Delta));
  finally
    Session.Release;
  end;
end;

procedure TDragOutlineTests.EveryMemberDropsOnItsOutline;
var
  Session: TGroupSession;
  Delta: TPoint;
  Button2Drop, InnerDrop, Clock1Drop: TRect;
begin
  Session.Build;
  try
    Session.SelectGroup;
    StartMove(Session.Hook, Session.Button1);
    Delta := FrameOffset(Session.Designer, Session.Button1.BoundsRect);
    Assert.IsFalse((Delta.X = 0) and (Delta.Y = 0),
      'the premise: the frame left the primary''s bounds');
    Button2Drop := Moved(Session.Button2.BoundsRect, Delta);
    InnerDrop := Moved(Session.Inner.BoundsRect, Delta);
    Clock1Drop := Moved(TileGlyphBounds(Session.Clock1), Delta);
    AssertOutlined(Session.Designer, 'Button2', Session.Document.HostForm,
      Button2Drop);
    AssertOutlined(Session.Designer, 'Inner', Session.Panel1, InnerDrop);
    AssertOutlined(Session.Designer, 'Clock1', Session.Document.HostForm,
      Clock1Drop);
    Send(Session.Hook, WM_LBUTTONUP, Session.Button1);
    AssertRect(Button2Drop, Session.Button2.BoundsRect,
      'Button2 did not drop on its outline');
    AssertRect(InnerDrop, Session.Inner.BoundsRect,
      'Inner did not drop on its outline');
    AssertRect(Clock1Drop, TileGlyphBounds(Session.Clock1),
      'Clock1 did not drop on its outline');
    Assert.AreEqual(0, ShownOutlines(Session.Designer),
      'an outline outlived the drop');
  finally
    Session.Release;
  end;
end;

// The press lands on Clock1's glyph, which makes the tile the primary: its
// frame is shown in the root's client space and measured from its glyph.
procedure TDragOutlineTests.ATilePrimaryOutlinesTheControlsOfItsGroup;
var
  Session: TGroupSession;
  Glyph, Button1Drop: TRect;
  Delta: TPoint;
begin
  Session.Build;
  try
    Session.SelectGroup;
    Glyph := TileGlyphBounds(Session.Clock1);
    StartMoveAt(Session.Hook, Session.Document.HostForm,
      Session.Document.HostForm.ClientToScreen(Glyph.CenterPoint));
    Assert.IsTrue(Session.Designer.Selected = Session.Clock1,
      'the premise: the press made Clock1 the primary');
    Assert.IsTrue(Session.Designer.DragFrame.ShownIn = Session.Document.HostForm,
      'the premise: the tile''s frame is shown');
    Delta := FrameOffset(Session.Designer, Glyph);
    Assert.IsFalse((Delta.X = 0) and (Delta.Y = 0),
      'the premise: the frame left the tile''s glyph');
    Assert.AreEqual(3, ShownOutlines(Session.Designer),
      'the outlines do not match the other members one for one');
    Button1Drop := Moved(Session.Button1.BoundsRect, Delta);
    AssertOutlined(Session.Designer, 'Button1', Session.Document.HostForm,
      Button1Drop);
    AssertOutlined(Session.Designer, 'Button2', Session.Document.HostForm,
      Moved(Session.Button2.BoundsRect, Delta));
    AssertOutlined(Session.Designer, 'Inner', Session.Panel1,
      Moved(Session.Inner.BoundsRect, Delta));
    Send(Session.Hook, WM_LBUTTONUP, Session.Document.HostForm);
    AssertRect(Button1Drop, Session.Button1.BoundsRect,
      'Button1 did not drop on its outline');
  finally
    Session.Release;
  end;
end;

procedure TDragOutlineTests.CancellingTheMoveTakesTheOutlinesAway;
var
  Session: TGroupSession;
  Before: TRect;
begin
  Session.Build;
  try
    Session.SelectGroup;
    Before := Session.Button2.BoundsRect;
    StartMove(Session.Hook, Session.Button1);
    Assert.AreEqual(3, ShownOutlines(Session.Designer),
      'the premise: the other members are outlined');
    Send(Session.Hook, WM_KEYDOWN, Session.Document.HostForm, VK_ESCAPE);
    Assert.IsNull(Session.Designer.DragFrame.ShownIn,
      'the primary''s frame outlived the cancel');
    Assert.AreEqual(0, ShownOutlines(Session.Designer),
      'an outline outlived the cancel');
    AssertRect(Before, Session.Button2.BoundsRect, 'the cancel moved Button2');
  finally
    Session.Release;
  end;
end;

// A resize changes the primary alone, so the other members show no outline.
procedure TDragOutlineTests.AResizeOutlinesThePrimaryAlone;
var
  Session: TGroupSession;
  Handle: THandleWindow;
  Spot: TPoint;
begin
  Session.Build;
  try
    Session.SelectGroup;
    Handle := PrimaryHandle(Session.Document.HostForm, hkBottomRight);
    Assert.IsNotNull(Handle, 'the premise: Button1 wears draggable handles');
    Spot := Handle.ClientToScreen(Point(2, 2));
    PointAt(Spot);
    Handle.Perform(WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(2, 2));
    PointAt(Point(Spot.X + DragBy.X, Spot.Y + DragBy.Y));
    Handle.Perform(WM_MOUSEMOVE, MK_LBUTTON,
      MakeLParam(2 + DragBy.X, 2 + DragBy.Y));
    Assert.IsTrue(Session.Designer.DragFrame.ShownIn = Session.Document.HostForm,
      'the premise: the resize shows the primary''s frame');
    Assert.AreEqual(0, ShownOutlines(Session.Designer),
      'a resize outlined the unchanged members');
    Handle.Perform(WM_LBUTTONUP, 0, MakeLParam(2 + DragBy.X, 2 + DragBy.Y));
  finally
    Session.Release;
  end;
end;

// A move leaves a placeholder where it is, so the placeholder shows no
// outline.
procedure TDragOutlineTests.APlaceholderInAMovedGroupIsNotOutlined;
var
  Session: TFixtureSession;
  Placeholder, Side: TComponent;
begin
  Session := TFixtureSession.Create(PreservedFixture);
  try
    Placeholder := Session.Designer.ComponentNamed('FancyGrid1');
    Assert.IsNotNull(Placeholder,
      'the premise: FancyGrid1 is shown as a placeholder');
    Side := Session.Designer.Root.FindComponent('SideButton');
    Assert.IsTrue(Side is TButton, 'the premise: SideButton is a button');
    Session.Designer.SelectMany([Placeholder, Side]);
    StartMove(Session.Hook, TControl(Side));
    Assert.IsTrue(Session.Designer.DragFrame.ShownIn = TControl(Side).Parent,
      'the premise: the move shows the primary''s frame');
    Assert.AreEqual(0, ShownOutlines(Session.Designer),
      'the placeholder is outlined');
    Send(Session.Hook, WM_KEYDOWN, Session.Designer.Form, VK_ESCAPE);
  finally
    Session.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDragOutlineTests);

end.
