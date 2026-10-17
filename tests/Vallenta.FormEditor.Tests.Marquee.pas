// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.Marquee;

// The marquee on a form root: a drag with Ctrl held draws it from any spot of
// the surface, a control or a tile included, and selects what it touches in the
// container where it started; a drag without Ctrl draws none. The cases move
// the system cursor and restore it; an interactive desktop session is required.

interface

uses
  DUnitX.TestFramework;

type
  // Marquee selection by mouse on a form root built in code.
  [TestFixture]
  TMarqueeTests = class
  public
    [Test]
    procedure ACtrlDragFromAnEditSelectsWhatTheRectangleTouches;
    [Test]
    procedure ACtrlDragFromAnEditInAPanelSelectsThePanelsControls;
    [Test]
    procedure ACtrlDragOnAPanelsBackgroundSelectsThePanelsControls;
    [Test]
    procedure ACtrlDragFromATileSelectsInsteadOfMoving;
    [Test]
    procedure ACtrlDragOnTheBackgroundSelectsWhatTheRectangleTouches;
    [Test]
    procedure ACtrlDragOutOfAPanelStopsAtItsClientArea;
    [Test]
    procedure AMarqueeTouchingNothingSelectsItsContainer;
    [Test]
    procedure ACtrlDragFromInsideAFrameSelectsAmongTheFrameAndItsSiblings;
    [Test]
    procedure ACtrlShiftDragDrawsAMarqueeRatherThanToggling;
    [Test]
    procedure ACtrlClickSelectsAsAClickDoes;
    [Test]
    procedure TheShiftFlagOfThePressAddsToTheSelection;
    [Test]
    procedure APlainDragOnTheBackgroundDrawsNoMarquee;
    [Test]
    procedure APlainDragOnAnEditMovesIt;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Types,
  System.Classes,
  System.SysUtils,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.Tiles,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // frame_host.dfm holds HostLabel, the frame ChildFrame at 24, 48, 320 by 160,
  // whose HintEdit sits at 16, 96 inside it, and HostButton at 24, 232.
  FrameFixture = 'frame_host.dfm';
  // Press position in the pressed control's client coordinates.
  PressAt: TPoint = (X: 20; Y: 10);
  // A spot of the root's background, below every control and tile.
  Background: TPoint = (X: 170; Y: 260);

type
  TComponentAccess = class(TComponent);

  // One design document on a form root, 480 by 320: Edit1 at 24, 24 and Edit2
  // at 24, 72 on the root, Panel1 at 200, 120, 200 by 100 holding InnerEdit1 at
  // 10, 10 and InnerEdit2 at 10, 50, and the tile Clock1 at 304, 24. Hook is
  // the interface through which the VCL routes a control's messages; Saved is
  // the cursor position restored by Release. FrameIn and FrameRect hold where
  // Drag found the drag frame before the release.
  TMarqueeSession = record
    Document: TDesignDocument;
    Log: TDesignLog;
    Designer: TFormDesigner;
    Edit1: TEdit;
    Edit2: TEdit;
    Panel1: TPanel;
    InnerEdit1: TEdit;
    InnerEdit2: TEdit;
    Clock1: TTimer;
    Hook: IDesignerHook;
    Saved: TPoint;
    FrameIn: TWinControl;
    FrameRect: TRect;
    procedure Build;
    procedure Release;
    // Presses at AFrom, moves halfway and on to ATo with the left button held,
    // and releases there; points in screen coordinates. Every message comes
    // from ASender with AKeys added to its key flags. True when the drag frame
    // was shown before the release.
    function Drag(ASender: TControl; const AFrom, ATo: TPoint;
      AKeys: WPARAM): Boolean;
    // Presses and releases at ASpot, in screen coordinates, with AKeys added
    // to the key flags of both messages, sent from ASender.
    procedure Click(ASender: TControl; const ASpot: TPoint; AKeys: WPARAM);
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

{ TMarqueeSession }

procedure TMarqueeSession.Build;

  function AddEdit(const AName: string; AParent: TWinControl; ALeft, ATop,
    AWidth: Integer): TEdit;
  begin
    Result := TEdit.Create(Document.Root);
    Result.Name := AName;
    Result.Parent := AParent;
    Result.SetBounds(ALeft, ATop, AWidth, 21);
  end;

begin
  GetCursorPos(Saved);
  Log := TDesignLog.Create;
  Document := CreateDesignDocument(drForm);
  Document.HostForm.ClientWidth := 480;
  Document.HostForm.ClientHeight := 320;
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  Edit1 := AddEdit('Edit1', Document.HostForm, 24, 24, 120);
  Edit2 := AddEdit('Edit2', Document.HostForm, 24, 72, 120);
  Panel1 := TPanel.Create(Document.Root);
  Panel1.Name := 'Panel1';
  Panel1.Parent := Document.HostForm;
  Panel1.SetBounds(200, 120, 200, 100);
  InnerEdit1 := AddEdit('InnerEdit1', Panel1, 10, 10, 60);
  InnerEdit2 := AddEdit('InnerEdit2', Panel1, 10, 50, 60);
  Clock1 := TTimer.Create(Document.Root);
  Clock1.Name := 'Clock1';
  SetTilePosition(Clock1, 304, 24);
  TComponentAccess(Document.Root).SetDesigning(True);
  if not Supports(Designer, IDesignerHook, Hook) then
    raise Exception.Create('the designer answers no IDesignerHook');
  Designer.BeginEditing;
end;

procedure TMarqueeSession.Release;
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

// Sends the mouse message AMessage through AHook from ASender, carrying AKeys
// and the cursor position in ASender's client coordinates.
procedure SendMouse(const AHook: IDesignerHook; ASender: TControl;
  AMessage: Cardinal; AKeys: WPARAM);
var
  Msg: TMessage;
  Spot: TPoint;
begin
  GetCursorPos(Spot);
  Spot := ASender.ScreenToClient(Spot);
  Msg := Default(TMessage);
  Msg.Msg := AMessage;
  Msg.WParam := AKeys;
  Msg.LParam := MakeLParam(Word(Spot.X), Word(Spot.Y));
  AHook.IsDesignMsg(ASender, Msg);
end;

function TMarqueeSession.Drag(ASender: TControl; const AFrom, ATo: TPoint;
  AKeys: WPARAM): Boolean;
begin
  PointAt(AFrom);
  SendMouse(Hook, ASender, WM_LBUTTONDOWN, MK_LBUTTON or AKeys);
  PointAt(Point((AFrom.X + ATo.X) div 2, (AFrom.Y + ATo.Y) div 2));
  SendMouse(Hook, ASender, WM_MOUSEMOVE, MK_LBUTTON or AKeys);
  PointAt(ATo);
  SendMouse(Hook, ASender, WM_MOUSEMOVE, MK_LBUTTON or AKeys);
  FrameIn := Designer.DragFrame.ShownIn;
  FrameRect := Designer.DragFrame.ShownRect;
  Result := FrameIn <> nil;
  SendMouse(Hook, ASender, WM_LBUTTONUP, AKeys);
end;

procedure TMarqueeSession.Click(ASender: TControl; const ASpot: TPoint;
  AKeys: WPARAM);
begin
  PointAt(ASpot);
  SendMouse(Hook, ASender, WM_LBUTTONDOWN, MK_LBUTTON or AKeys);
  SendMouse(Hook, ASender, WM_LBUTTONUP, AKeys);
end;

procedure AssertRect(const AExpected, AActual: TRect; const AWhat: string);
begin
  Assert.IsTrue(AExpected = AActual, Format('%s: expected %d,%d,%d,%d, got %d,%d,%d,%d',
    [AWhat, AExpected.Left, AExpected.Top, AExpected.Right, AExpected.Bottom,
    AActual.Left, AActual.Top, AActual.Right, AActual.Bottom]));
end;

{ TMarqueeTests }

// The rectangle runs from Edit1 into Edit2 and reaches nothing else.
procedure TMarqueeTests.ACtrlDragFromAnEditSelectsWhatTheRectangleTouches;
var
  Session: TMarqueeSession;
  Before1, Before2: TRect;
begin
  Session.Build;
  try
    Before1 := Session.Edit1.BoundsRect;
    Before2 := Session.Edit2.BoundsRect;
    Assert.IsTrue(Session.Drag(Session.Edit1,
      Session.Edit1.ClientToScreen(PressAt),
      Session.Document.HostForm.ClientToScreen(Point(84, 82)), MK_CONTROL),
      'no marquee was shown while dragging from the edit with Ctrl held');
    AssertRect(Before1, Session.Edit1.BoundsRect, 'the marquee moved Edit1');
    AssertRect(Before2, Session.Edit2.BoundsRect, 'the marquee moved Edit2');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit1),
      'Edit1, where the marquee started, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit2),
      'Edit2, touched by the marquee, is not selected');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
    Assert.IsNull(Session.Designer.DragFrame.ShownIn,
      'the marquee outlived the release');
    Assert.IsFalse(Session.Designer.Dirty, 'the marquee dirtied the document');
  finally
    Session.Release;
  end;
end;

// The rectangle starts on InnerEdit1 and covers InnerEdit2; Panel1 holds
// both and stays out of the selection.
procedure TMarqueeTests.ACtrlDragFromAnEditInAPanelSelectsThePanelsControls;
var
  Session: TMarqueeSession;
  Before: TRect;
begin
  Session.Build;
  try
    Before := Session.InnerEdit1.BoundsRect;
    Assert.IsTrue(Session.Drag(Session.InnerEdit1,
      Session.InnerEdit1.ClientToScreen(PressAt),
      Session.Panel1.ClientToScreen(Point(60, 60)), MK_CONTROL),
      'no marquee was shown while dragging from the edit with Ctrl held');
    AssertRect(Before, Session.InnerEdit1.BoundsRect,
      'the marquee moved InnerEdit1');
    Assert.IsTrue(Session.Designer.IsSelected(Session.InnerEdit1),
      'InnerEdit1, where the marquee started, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(Session.InnerEdit2),
      'InnerEdit2, touched by the marquee, is not selected');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

// Clock2's glyph at root 60, 40 lies inside the rectangle's panel-local
// numbers, 40, 20 to 150, 85, and stays out of the selection: tiles belong to
// the root.
procedure TMarqueeTests.ACtrlDragOnAPanelsBackgroundSelectsThePanelsControls;
var
  Session: TMarqueeSession;
  Clock2: TTimer;
begin
  Session.Build;
  try
    Clock2 := TTimer.Create(Session.Document.Root);
    Clock2.Name := 'Clock2';
    SetTilePosition(Clock2, 60, 40);
    Assert.IsTrue(Session.Drag(Session.Panel1,
      Session.Panel1.ClientToScreen(Point(150, 85)),
      Session.Panel1.ClientToScreen(Point(40, 20)), MK_CONTROL),
      'no marquee was shown while dragging on the panel with Ctrl held');
    AssertRect(Rect(200, 120, 400, 220), Session.Panel1.BoundsRect,
      'the marquee moved Panel1');
    Assert.IsTrue(Session.FrameIn = Session.Panel1,
      'the marquee was not drawn in the panel');
    Assert.IsTrue(Session.Designer.IsSelected(Session.InnerEdit1),
      'InnerEdit1, touched by the marquee, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(Session.InnerEdit2),
      'InnerEdit2, touched by the marquee, is not selected');
    Assert.IsFalse(Session.Designer.IsSelected(Clock2),
      'a marquee in the panel selected a tile of the root');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

// The rectangle runs from Clock1's glyph across Edit1.
procedure TMarqueeTests.ACtrlDragFromATileSelectsInsteadOfMoving;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.Drag(Session.Document.HostForm,
      Session.Document.HostForm.ClientToScreen(
        TileGlyphBounds(Session.Clock1).CenterPoint),
      Session.Document.HostForm.ClientToScreen(Point(100, 40)), MK_CONTROL),
      'no marquee was shown while dragging from the tile with Ctrl held');
    Assert.AreEqual<TPoint>(Point(304, 24), TilePosition(Session.Clock1),
      'the marquee moved Clock1');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Clock1),
      'Clock1, where the marquee started, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit1),
      'Edit1, touched by the marquee, is not selected');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

procedure TMarqueeTests.ACtrlDragOnTheBackgroundSelectsWhatTheRectangleTouches;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.Drag(Session.Document.HostForm,
      Session.Document.HostForm.ClientToScreen(Background),
      Session.Document.HostForm.ClientToScreen(Point(100, 30)), MK_CONTROL),
      'no marquee was shown while dragging on the background with Ctrl held');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit1),
      'Edit1, touched by the marquee, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit2),
      'Edit2, touched by the marquee, is not selected');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

// The drag runs from InnerEdit1 out of Panel1 to Edit1 on the root; the
// marquee stops at the panel's client area and selects none of the root's
// controls.
procedure TMarqueeTests.ACtrlDragOutOfAPanelStopsAtItsClientArea;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.Drag(Session.InnerEdit1,
      Session.InnerEdit1.ClientToScreen(PressAt),
      Session.Document.HostForm.ClientToScreen(Point(60, 40)), MK_CONTROL),
      'no marquee was shown while dragging from the edit with Ctrl held');
    Assert.IsTrue(Session.FrameIn = Session.Panel1,
      'the marquee was not drawn in the panel');
    Assert.IsTrue(Session.Panel1.ClientRect.Contains(Session.FrameRect),
      'the marquee reached past the panel''s client area');
    Assert.AreEqual<TPoint>(Point(0, 0), Session.FrameRect.TopLeft,
      'the marquee did not run up to the panel''s corner');
    Assert.IsTrue(Session.Designer.IsSelected(Session.InnerEdit1),
      'InnerEdit1, where the marquee started, is not selected');
    Assert.IsFalse(Session.Designer.IsSelected(Session.Edit1),
      'a marquee in the panel selected Edit1 on the root');
    Assert.AreEqual(1, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

// The rectangle, 120, 60 to 150, 85 in Panel1, lies right of both inner
// edits.
procedure TMarqueeTests.AMarqueeTouchingNothingSelectsItsContainer;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.Drag(Session.Panel1,
      Session.Panel1.ClientToScreen(Point(150, 85)),
      Session.Panel1.ClientToScreen(Point(120, 60)), MK_CONTROL),
      'no marquee was shown while dragging on the panel with Ctrl held');
    Assert.AreSame(Session.Panel1, Session.Designer.Selected,
      'a marquee touching nothing did not select its container');
    Assert.AreEqual(1, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

// A frame instance and its contents belong to the frame's own file, so a
// marquee started on HintEdit inside ChildFrame is drawn in the root and runs
// from there across HostButton.
procedure TMarqueeTests.ACtrlDragFromInsideAFrameSelectsAmongTheFrameAndItsSiblings;
var
  Session: TFixtureSession;
  Root: TWinControl;
  Frame, HintEdit, HostButton: TComponent;
  Target: TPoint;
begin
  Session := TFixtureSession.Create(FrameFixture);
  try
    Root := TWinControl(Session.Designer.Root);
    Frame := Root.FindComponent('ChildFrame');
    Assert.IsNotNull(Frame, 'the premise: the fixture holds ChildFrame');
    HintEdit := Frame.FindComponent('HintEdit');
    Assert.IsTrue(HintEdit is TEdit, 'the premise: ChildFrame holds HintEdit');
    HostButton := Root.FindComponent('HostButton');
    Assert.IsTrue(HostButton is TButton, 'the premise: the fixture holds HostButton');
    PointAt(TControl(HintEdit).ClientToScreen(PressAt));
    SendMouse(Session.Hook, TControl(HintEdit), WM_LBUTTONDOWN,
      MK_LBUTTON or MK_CONTROL);
    Target := Root.ClientToScreen(Point(100, 240));
    PointAt(Target);
    SendMouse(Session.Hook, TControl(HintEdit), WM_MOUSEMOVE,
      MK_LBUTTON or MK_CONTROL);
    Assert.IsTrue(Session.Designer.DragFrame.ShownIn = Root,
      'the marquee was not drawn in the root');
    SendMouse(Session.Hook, TControl(HintEdit), WM_LBUTTONUP, MK_CONTROL);
    Assert.IsTrue(Session.Designer.IsSelected(Frame),
      'ChildFrame, where the marquee started, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(HostButton),
      'HostButton, touched by the marquee, is not selected');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Free;
  end;
end;

// Shift alone toggles; with Ctrl held as well the drag is a marquee.
procedure TMarqueeTests.ACtrlShiftDragDrawsAMarqueeRatherThanToggling;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.Drag(Session.Edit1,
      Session.Edit1.ClientToScreen(PressAt),
      Session.Document.HostForm.ClientToScreen(Point(84, 82)),
      MK_CONTROL or MK_SHIFT),
      'no marquee was shown while dragging with Ctrl and Shift held');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit1),
      'Edit1, where the marquee started, is not selected');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit2),
      'Edit2, touched by the marquee, is not selected');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

procedure TMarqueeTests.ACtrlClickSelectsAsAClickDoes;
var
  Session: TMarqueeSession;
  Before: TRect;
begin
  Session.Build;
  try
    Before := Session.Edit2.BoundsRect;
    Session.Click(Session.Edit2, Session.Edit2.ClientToScreen(PressAt),
      MK_CONTROL);
    Assert.AreSame(Session.Edit2, Session.Designer.Selected,
      'a Ctrl+click did not select the edit');
    Assert.AreEqual(1, Session.Designer.SelectionCount, 'selection count');
    Assert.IsNull(Session.Designer.DragFrame.ShownIn,
      'a Ctrl+click left a frame on the surface');
    AssertRect(Before, Session.Edit2.BoundsRect, 'the Ctrl+click moved Edit2');
  finally
    Session.Release;
  end;
end;

// The modifier keys of a press are read from its key flags; the keyboard
// itself holds no Shift.
procedure TMarqueeTests.TheShiftFlagOfThePressAddsToTheSelection;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsTrue(GetKeyState(VK_SHIFT) >= 0,
      'the premise: Shift is not held on the keyboard');
    Session.Designer.SelectComponent(Session.Edit1);
    Session.Click(Session.Edit2, Session.Edit2.ClientToScreen(PressAt),
      MK_SHIFT);
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit1),
      'the Shift+click took Edit1 out of the selection');
    Assert.IsTrue(Session.Designer.IsSelected(Session.Edit2),
      'the Shift+click did not add Edit2');
    Assert.AreEqual(2, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

// The drag of ACtrlDragOnTheBackgroundSelectsWhatTheRectangleTouches, without
// Ctrl.
procedure TMarqueeTests.APlainDragOnTheBackgroundDrawsNoMarquee;
var
  Session: TMarqueeSession;
begin
  Session.Build;
  try
    Assert.IsFalse(Session.Drag(Session.Document.HostForm,
      Session.Document.HostForm.ClientToScreen(Background),
      Session.Document.HostForm.ClientToScreen(Point(100, 30)), 0),
      'a marquee was shown while dragging on the background without Ctrl');
    Assert.IsFalse(Session.Designer.IsSelected(Session.Edit1),
      'a drag without Ctrl selected Edit1');
    Assert.IsFalse(Session.Designer.IsSelected(Session.Edit2),
      'a drag without Ctrl selected Edit2');
  finally
    Session.Release;
  end;
end;

procedure TMarqueeTests.APlainDragOnAnEditMovesIt;
var
  Session: TMarqueeSession;
  Before: TRect;
  Spot: TPoint;
begin
  Session.Build;
  try
    Before := Session.Edit1.BoundsRect;
    Spot := Session.Edit1.ClientToScreen(PressAt);
    Assert.IsTrue(Session.Drag(Session.Edit1, Spot,
      Point(Spot.X + 33, Spot.Y + 17), 0),
      'no drag frame was shown while dragging the edit');
    Assert.IsFalse(Before = Session.Edit1.BoundsRect,
      'a drag without Ctrl did not move Edit1');
    Assert.AreSame(Session.Edit1, Session.Designer.Selected,
      'the moved edit is not the selection');
    Assert.AreEqual(1, Session.Designer.SelectionCount, 'selection count');
  finally
    Session.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TMarqueeTests);

end.
