// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.Hover;

// Hover feedback of TFormDesigner: the component under the mouse, the hint
// text naming it, the outline drawn around it, and the input that ends it. A
// designer shows a hint only while this process holds the active window, so
// its cases stop at the hint waiting for its pause; the hint's stages run on a
// subclass allowing every hint, which shows the hint window unactivated.
//
// The cases on a form root move the system cursor and restore it; an
// interactive desktop session is required. Two cases show their document
// topmost without activating it, since only a window on screen is found under
// the cursor.

interface

uses
  DUnitX.TestFramework;

type
  // Hover outline and hint on a form root built in code, on fixtures holding
  // a frame and a placeholder, and on a data module's icon surface.
  [TestFixture]
  THoverTests = class
  public
    [Test]
    procedure AControlUnderTheMouseIsOutlinedAndNamed;
    [Test]
    procedure TheRootShowsNoHover;
    [Test]
    procedure ASelectedControlIsNamedWithoutAnOutline;
    [Test]
    procedure AControlCutByItsContainerIsOutlinedWhereItShows;
    [Test]
    procedure ATileIsOutlinedAroundItsGlyph;
    [Test]
    procedure AClaimedSpotIsHoveredLikeTheRestOfItsControl;
    [Test]
    procedure APressEndsTheHover;
    [Test]
    procedure TheWheelEndsTheHover;
    [Test]
    procedure AKeyEndsTheHoverAndAModifierDoesNot;
    [Test]
    procedure TheFocusLeavingTheSurfaceEndsTheHover;
    [Test]
    procedure ALeaveOffTheSurfaceEndsTheHover;
    [Test]
    procedure ALeaveOntoAnotherControlOfTheSurfaceKeepsTheHover;
    [Test]
    procedure ALeaveOntoTheRootsCaptionEndsTheHover;
    [Test]
    procedure AGrabHandleEndsTheHover;
    [Test]
    procedure AnArmedPaletteItemShowsNoHover;
    [Test]
    procedure ADragShowsNoHover;
    [Test]
    procedure ASelectionChangeEndsTheHover;
    [Test]
    procedure AnEditEndsTheHover;
    [Test]
    procedure AFrameIsNamedByTheClassItDeclares;
    [Test]
    procedure APlaceholderIsNamedByThePreservedClass;
    [Test]
    procedure ATileOnADataModuleIsOutlinedAndNamed;
    [Test]
    procedure DetachingTheCanvasTakesTheOutlineOffIt;
    [Test]
    procedure AHintShowsAfterThePauseAndHidesAfterTheHidePause;
    [Test]
    procedure AHintFollowsTheMouseToTheNextTargetAfterTheShortPause;
    [Test]
    procedure AHintNotAllowedYetIsArmedAgainByTheNextMove;
    [Test]
    procedure TheFirstOutlineAfterOpeningLiesWhereTheNextOneDoes;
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
  Vallenta.FormEditor.Palette.Model,
  Vallenta.FormEditor.Surface.Tiles,
  Vallenta.FormEditor.Surface.Handles,
  Vallenta.FormEditor.Surface.Hover,
  Vallenta.FormEditor.Surface.IconCanvas,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // frame_host.dfm holds the frame ChildFrame of class TFrameChild at 24, 48,
  // 320 by 160.
  FrameFixture = 'frame_host.dfm';
  // preserved_unknown.dfm keeps FancyGrid1, a TFancyGrid, as a placeholder.
  PreservedFixture = 'preserved_unknown.dfm';

  // Spots in the root's client space of THoverSession: on Button1, on
  // Button2, on the part of Inner inside Panel1, on Clock1's glyph, on the
  // root's own background, and on the spot where a case puts a claiming
  // control at 24, 120, 120 by 50.
  OnButton1: TPoint = (X: 80; Y: 36);
  OnButton2: TPoint = (X: 80; Y: 84);
  OnInner: TPoint = (X: 380; Y: 140);
  OnClock1: TPoint = (X: 316; Y: 36);
  OnBackground: TPoint = (X: 100; Y: 250);
  OnClaimer: TPoint = (X: 80; Y: 145);

type
  TComponentAccess = class(TComponent);

  // Designed control that claims every spot through CM_DESIGNHITTEST, as a
  // grid site does over its column headers.
  TClaimingControl = class(TWinControl)
  private
    procedure CMDesignHitTest(var Message: TCMDesignHitTest);
      message CM_DESIGNHITTEST;
  end;

  // A data module holding the tile Clock1 at 16, 16, inside the 64 by 64
  // canvas given to a data module built in code, which has no design size.
  // The canvas is parented into a host that is never shown.
  TCanvasSession = record
    Log: TDesignLog;
    Document: TDesignDocument;
    Designer: TFormDesigner;
    Host: TForm;
    Surface: TIconSurface;
    Clock1: TTimer;
    procedure Build;
    procedure Release;
  end;

  // THoverFeedback whose hint is allowed while Allowed is set, with the timer
  // left to the case.
  THintProbe = class(THoverFeedback)
  protected
    function HintAllowed: Boolean; override;
  public
    // True while a hint may be shown.
    Allowed: Boolean;
    // Runs what the timer runs once its pause has passed.
    procedure PassPause;
    // Pause awaited by the timer, in milliseconds; 0 while it is stopped.
    function Waiting: Cardinal;
  end;

  // One design document on a form root, 480 by 320: Button1 and Button2 on
  // the root, Panel1 at 200, 120, 200 by 100 holding Inner, which reaches 30
  // pixels past the panel's right edge, and the tile Clock1 at 304, 24. Hook
  // is the interface through which the VCL routes a control's messages.
  THoverSession = record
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
    // Shows the root on screen above every other window without activating
    // it, so the window under the cursor can be the document.
    procedure ShowOnTop;
    // Puts the cursor on APoint, given in the root's client coordinates.
    procedure PointAt(const APoint: TPoint);
    // Puts the cursor on APoint and sends a mouse move from ASender.
    procedure MoveTo(const APoint: TPoint; ASender: TControl);
    // Sends a message carrying AWParam through the hook, from ASender.
    function Send(AMessage: Cardinal; ASender: TControl;
      AWParam: WPARAM = 0): Boolean;
  end;

  // One fixture loaded into a designer, inside a designer session.
  TFixtureSession = class
  private
    FLog: TDesignLog;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
  public
    constructor Create(const AFixture: string);
    destructor Destroy; override;
    property Designer: TFormDesigner read FDesigner;
  end;

{ THoverSession }

procedure THoverSession.Build;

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
  Inner := AddButton('Inner', Panel1, 170, 10, 60, 20);
  Clock1 := TTimer.Create(Document.Root);
  Clock1.Name := 'Clock1';
  SetTilePosition(Clock1, 304, 24);
  TComponentAccess(Document.Root).SetDesigning(True);
  if not Supports(Designer, IDesignerHook, Hook) then
    raise Exception.Create('the designer answers no IDesignerHook');
end;

procedure THoverSession.Release;
begin
  SetCursorPos(Saved.X, Saved.Y);
  // Cleared before the designer is freed: the interface is not reference
  // counted, so the record's finalization would call _Release on a freed
  // object.
  Hook := nil;
  FreeAndNil(Designer);
  FreeDesignDocument(Document);
  FreeAndNil(Log);
end;

procedure THoverSession.ShowOnTop;
begin
  ShowWindow(Document.HostForm.Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Document.HostForm.Handle, HWND_TOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
end;

procedure THoverSession.PointAt(const APoint: TPoint);
var
  Spot, Reached: TPoint;
begin
  Spot := Document.HostForm.ClientToScreen(APoint);
  SetCursorPos(Spot.X, Spot.Y);
  GetCursorPos(Reached);
  Assert.AreEqual<TPoint>(Spot, Reached,
    'the premise: the cursor is where the case aims');
end;

procedure THoverSession.MoveTo(const APoint: TPoint; ASender: TControl);
begin
  PointAt(APoint);
  Send(WM_MOUSEMOVE, ASender);
end;

function THoverSession.Send(AMessage: Cardinal; ASender: TControl;
  AWParam: WPARAM): Boolean;
var
  Msg: TMessage;
begin
  Msg := Default(TMessage);
  Msg.Msg := AMessage;
  Msg.WParam := AWParam;
  Result := Hook.IsDesignMsg(ASender, Msg);
end;

{ TFixtureSession }

constructor TFixtureSession.Create(const AFixture: string);
var
  Loader: TFormLoader;
  FileName: string;
begin
  inherited Create;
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
end;

destructor TFixtureSession.Destroy;
begin
  // Freed before the document: the placeholders are parented into the
  // document and would be freed a second time if it went first.
  FreeAndNil(FDesigner);
  FreeDesignDocument(FDocument);
  FLog.Free;
  inherited Destroy;
end;

{ TClaimingControl }

procedure TClaimingControl.CMDesignHitTest(var Message: TCMDesignHitTest);
begin
  Message.Result := 1;
end;

{ TCanvasSession }

procedure TCanvasSession.Build;
begin
  Log := TDesignLog.Create;
  Document := CreateDesignDocument(drDataModule);
  EnterDesignMode(Document.Root);
  Clock1 := TTimer.Create(Document.Root);
  Clock1.Name := 'Clock1';
  SetTilePosition(Clock1, 16, 16);
  Designer := TFormDesigner.Create(nil, Document.Root, Log);
  Host := TForm.CreateNew(nil);
  Surface := TIconSurface.Create(Host);
  Surface.Parent := Host;
  Surface.SizeFor(TDataModule(Document.Root));
  Surface.Attach(Designer);
end;

// The canvas is freed with the host before the designer, the order in which a
// canvas still holding an outline would free the outline's strips twice.
procedure TCanvasSession.Release;
begin
  Surface.Attach(nil);
  FreeAndNil(Host);
  FreeAndNil(Designer);
  FreeDesignDocument(Document);
  FreeAndNil(Log);
end;

{ THintProbe }

function THintProbe.HintAllowed: Boolean;
begin
  Result := Allowed;
end;

procedure THintProbe.PassPause;
begin
  Elapse;
end;

function THintProbe.Waiting: Cardinal;
begin
  Result := Pause;
end;

type
  // Distinguish sets the application's three hint pauses to values no two of
  // which are equal, so a pause read back names its source; Restore puts the
  // previous values back.
  THintPauses = record
    Pause, ShortPause, HidePause: Integer;
    procedure Distinguish;
    procedure Restore;
  end;

procedure THintPauses.Distinguish;
begin
  Pause := Application.HintPause;
  ShortPause := Application.HintShortPause;
  HidePause := Application.HintHidePause;
  Application.HintPause := 700;
  Application.HintShortPause := 70;
  Application.HintHidePause := 7000;
end;

procedure THintPauses.Restore;
begin
  Application.HintPause := Pause;
  Application.HintShortPause := ShortPause;
  Application.HintHidePause := HidePause;
end;

// Assert.AreSame with a failure message that survives a nil actual value,
// which AreSame itself dereferences while building its message.
procedure AssertSame(AExpected, AActual: TComponent; const AWhat: string);

  function Described(AComponent: TComponent): string;
  begin
    if AComponent = nil then
      Result := 'nil'
    else
      Result := Format('%s: %s', [AComponent.Name, AComponent.ClassName]);
  end;

begin
  Assert.IsTrue(AExpected = AActual, Format('%s: expected %s, got %s',
    [AWhat, Described(AExpected), Described(AActual)]));
end;

procedure AssertRect(const AExpected, AActual: TRect; const AWhat: string);
begin
  Assert.IsTrue(AExpected = AActual, Format('%s: expected %d,%d,%d,%d, got %d,%d,%d,%d',
    [AWhat, AExpected.Left, AExpected.Top, AExpected.Right, AExpected.Bottom,
    AActual.Left, AActual.Top, AActual.Right, AActual.Bottom]));
end;

{ THoverTests }

procedure THoverTests.AControlUnderTheMouseIsOutlinedAndNamed;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'the control under the mouse is not the one hovered');
    Assert.AreEqual('Button2: TButton', Session.Designer.Hover.Text,
      'the hint does not name the control and its class');
    AssertSame(Session.Document.HostForm, Session.Designer.Hover.OutlineIn,
      'the outline is not given in the root''s client space');
    AssertRect(TRect.Create(24, 72, 144, 97),
      Session.Designer.Hover.OutlineRect,
      'the outline does not run along the control''s bounds');
    Assert.AreEqual<THoverHintStage>(hsPending, Session.Designer.Hover.Stage,
      'the hint does not wait for its pause');
  finally
    Session.Release;
  end;
end;

procedure THoverTests.TheRootShowsNoHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'the premise: Button2 is hovered');
    Session.MoveTo(OnBackground, Session.Document.HostForm);
    Assert.IsNull(Session.Designer.Hover.Target,
      'the root''s background is hovered like a component');
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'the outline stayed when the mouse reached the root''s background');
    Assert.AreEqual<THoverHintStage>(hsNone, Session.Designer.Hover.Stage,
      'a hint is still waiting over the root''s background');
  finally
    Session.Release;
  end;
end;

// The handles already show where a selected control is; the hint names it
// all the same.
procedure THoverTests.ASelectedControlIsNamedWithoutAnOutline;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.Designer.SelectComponent(Session.Button2);
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'a selected control is not hovered');
    Assert.AreEqual('Button2: TButton', Session.Designer.Hover.Text,
      'the hint of a selected control does not name it');
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'a selected control is outlined over its handles');
  finally
    Session.Release;
  end;
end;

// Inner spans 370 to 430 in root space; Panel1's client area ends at 400.
procedure THoverTests.AControlCutByItsContainerIsOutlinedWhereItShows;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnInner, Session.Document.HostForm);
    AssertSame(Session.Inner, Session.Designer.Hover.Target,
      'the control inside the panel is not the one hovered');
    AssertRect(TRect.Create(370, 130, 400, 150),
      Session.Designer.Hover.OutlineRect,
      'the outline is not cut to the panel''s client area');
  finally
    Session.Release;
  end;
end;

procedure THoverTests.ATileIsOutlinedAroundItsGlyph;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnClock1, Session.Document.HostForm);
    AssertSame(Session.Clock1, Session.Designer.Hover.Target,
      'the tile under the mouse is not the one hovered');
    Assert.AreEqual('Clock1: TTimer', Session.Designer.Hover.Text,
      'the hint does not name the tile''s component and its class');
    AssertSame(Session.Document.HostForm, Session.Designer.Hover.OutlineIn,
      'the tile''s outline is not given in the surface''s client space');
    AssertRect(TileBounds(Session.Clock1),
      Session.Designer.Hover.OutlineRect,
      'the outline does not run where the tile''s adorner does');
  finally
    Session.Release;
  end;
end;

// A move over a claimed spot is left to the control, which runs no gesture
// while it holds no capture; the hover still has to follow the mouse there.
procedure THoverTests.AClaimedSpotIsHoveredLikeTheRestOfItsControl;
var
  Session: THoverSession;
  Claimer: TClaimingControl;
begin
  Session.Build;
  try
    Claimer := TClaimingControl.Create(Session.Document.Root);
    Claimer.Name := 'Claimer';
    Claimer.Parent := Session.Document.HostForm;
    Claimer.SetBounds(24, 120, 120, 50);
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Session.MoveTo(OnClaimer, Claimer);
    AssertSame(Claimer, Session.Designer.Hover.Target,
      'the hover stayed behind when the mouse reached a claimed spot');
    AssertRect(TRect.Create(24, 120, 144, 170),
      Session.Designer.Hover.OutlineRect,
      'the claiming control is not outlined along its bounds');
  finally
    Session.Release;
  end;
end;

// Button2 is selected beforehand, so the press changes no selection and
// refreshes no handles; only the press itself can end the hover.
procedure THoverTests.APressEndsTheHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.Designer.SelectComponent(Session.Button2);
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'the premise: Button2 is hovered');
    try
      Session.Send(WM_LBUTTONDOWN, Session.Button2);
      Session.Send(WM_LBUTTONUP, Session.Button2);
    finally
      ReleaseCapture;
    end;
    Assert.IsNull(Session.Designer.Hover.Target, 'the press left the hover up');
    Assert.AreEqual<THoverHintStage>(hsNone, Session.Designer.Hover.Stage,
      'the press left a hint waiting');
  finally
    Session.Release;
  end;
end;

// Alt arrives as a system key and arms the alignment guides.
procedure THoverTests.AKeyEndsTheHoverAndAModifierDoesNot;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Session.Send(WM_KEYDOWN, Session.Document.HostForm, VK_SHIFT);
    Session.Send(WM_KEYUP, Session.Document.HostForm, VK_SHIFT);
    Session.Send(WM_KEYDOWN, Session.Document.HostForm, VK_CONTROL);
    Session.Send(WM_KEYUP, Session.Document.HostForm, VK_CONTROL);
    Session.Send(WM_SYSKEYDOWN, Session.Document.HostForm, VK_MENU);
    Session.Send(WM_SYSKEYUP, Session.Document.HostForm, VK_MENU);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'Shift, Ctrl or Alt ended the hover');
    Assert.IsNotNull(Session.Designer.Hover.OutlineIn,
      'Shift, Ctrl or Alt took the outline away');
    Session.Send(WM_KEYDOWN, Session.Document.HostForm, Ord('A'));
    Assert.IsNull(Session.Designer.Hover.Target, 'a key left the hover up');
    Assert.IsNull(Session.Designer.Hover.OutlineIn, 'a key left the outline up');
  finally
    Session.Release;
  end;
end;

procedure THoverTests.TheWheelEndsTheHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Assert.IsNotNull(Session.Designer.Hover.OutlineIn,
      'the premise: Button2 is outlined');
    Session.Send(WM_MOUSEWHEEL, Session.Button2);
    Assert.IsNull(Session.Designer.Hover.Target, 'the wheel left the hover up');
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'the wheel left the outline up');
  finally
    Session.Release;
  end;
end;

// The window taking the focus is passed as 0, which is outside the surface.
procedure THoverTests.TheFocusLeavingTheSurfaceEndsTheHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Assert.IsNotNull(Session.Designer.Hover.OutlineIn,
      'the premise: Button2 is outlined');
    Session.Send(WM_KILLFOCUS, Session.Document.HostForm, 0);
    Assert.IsNull(Session.Designer.Hover.Target,
      'the focus leaving the surface left the hover up');
  finally
    Session.Release;
  end;
end;

// The document is never shown here, so no spot on screen is over it.
procedure THoverTests.ALeaveOffTheSurfaceEndsTheHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'the premise: Button2 is hovered');
    Session.Send(CM_MOUSELEAVE, Session.Button2);
    Assert.IsNull(Session.Designer.Hover.Target,
      'leaving the surface left the hover up');
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'leaving the surface left the outline up');
  finally
    Session.Release;
  end;
end;

// The leave notification reaches the control left by the mouse before the
// next control receives a move, so the hover has to survive the leave.
procedure THoverTests.ALeaveOntoAnotherControlOfTheSurfaceKeepsTheHover;
var
  Session: THoverSession;
  Spot: TPoint;
  Window: HWND;
begin
  Session.Build;
  try
    Session.ShowOnTop;
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'the premise: Button2 is hovered');
    Session.PointAt(OnButton1);
    GetCursorPos(Spot);
    Window := WindowFromPoint(Spot);
    Assert.IsTrue((Window = Session.Document.HostForm.Handle) or
      IsChild(Session.Document.HostForm.Handle, Window),
      'the premise: the document is the window under the cursor');
    Session.Send(CM_MOUSELEAVE, Session.Button2);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'a leave onto another control of the surface ended the hover');
    Assert.IsNotNull(Session.Designer.Hover.OutlineIn,
      'a leave onto another control of the surface took the outline away');
  finally
    Session.Release;
  end;
end;

// The caption belongs to the root's window but not to its client area, and
// no further leave arrives once the mouse moves on from it.
procedure THoverTests.ALeaveOntoTheRootsCaptionEndsTheHover;
var
  Session: THoverSession;
  Spot: TPoint;
begin
  Session.Build;
  try
    Session.ShowOnTop;
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    AssertSame(Session.Button2, Session.Designer.Hover.Target,
      'the premise: Button2 is hovered');
    Session.PointAt(Point(80, -8));
    GetCursorPos(Spot);
    Assert.IsTrue(WindowFromPoint(Spot) = Session.Document.HostForm.Handle,
      'the premise: the root is the window under the cursor');
    Assert.IsFalse(Session.Document.HostForm.ClientRect.Contains(
      Session.Document.HostForm.ScreenToClient(Spot)),
      'the premise: the cursor is outside the root''s client area');
    Session.Send(CM_MOUSELEAVE, Session.Button2);
    Assert.IsNull(Session.Designer.Hover.Target,
      'a leave onto the root''s caption left the hover up');
  finally
    Session.Release;
  end;
end;

// Mouse moves over a grab handle reach the handle window, not a designed
// control, so the hover ends there.
procedure THoverTests.AGrabHandleEndsTheHover;
var
  Session: THoverSession;
  I: Integer;
  Handle: THandleWindow;
begin
  Session.Build;
  try
    Session.Designer.SelectComponent(Session.Button1);
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Assert.IsNotNull(Session.Designer.Hover.OutlineIn,
      'the premise: Button2 is outlined');
    Handle := nil;
    for I := 0 to Session.Document.HostForm.ControlCount - 1 do
      if Session.Document.HostForm.Controls[I] is THandleWindow then
        Handle := THandleWindow(Session.Document.HostForm.Controls[I]);
    Assert.IsNotNull(Handle, 'the premise: Button1 wears its grab handles');
    Handle.Perform(WM_MOUSEMOVE, 0, 0);
    Assert.IsNull(Session.Designer.Hover.Target,
      'a move over a grab handle left the hover up');
  finally
    Session.Release;
  end;
end;

procedure THoverTests.AnArmedPaletteItemShowsNoHover;
var
  Session: THoverSession;
  Item: TPaletteItem;
begin
  Session.Build;
  Item := TPaletteItem.Create(TButton, False);
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Session.Designer.ArmCreation(Item);
    Assert.IsNull(Session.Designer.Hover.Target,
      'arming a palette item left the hover up');
    Session.MoveTo(OnButton1, Session.Document.HostForm);
    Assert.IsNull(Session.Designer.Hover.Target,
      'a component is hovered while a palette item is armed');
    Session.Designer.DisarmCreation;
    Session.MoveTo(OnButton1, Session.Document.HostForm);
    AssertSame(Session.Button1, Session.Designer.Hover.Target,
      'the hover did not come back once the item was disarmed');
  finally
    Session.Release;
    Item.Free;
  end;
end;

procedure THoverTests.ADragShowsNoHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton1, Session.Document.HostForm);
    try
      Session.Send(WM_LBUTTONDOWN, Session.Button1);
      Session.MoveTo(OnButton2, Session.Button1);
      Assert.IsNull(Session.Designer.Hover.Target,
        'a component is hovered while a control is dragged over it');
      Assert.IsNull(Session.Designer.Hover.OutlineIn,
        'an outline is shown while a control is dragged');
      Session.Send(WM_LBUTTONUP, Session.Button1);
    finally
      ReleaseCapture;
    end;
  finally
    Session.Release;
  end;
end;

// A selection made elsewhere, such as in the object inspector's tree, can
// put handles where the outline is, so the hover goes until the next move.
procedure THoverTests.ASelectionChangeEndsTheHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.MoveTo(OnButton2, Session.Document.HostForm);
    Assert.IsNotNull(Session.Designer.Hover.OutlineIn,
      'the premise: Button2 is outlined');
    Session.Designer.SelectComponent(Session.Button1);
    Assert.IsNull(Session.Designer.Hover.Target,
      'a selection change left the hover up');
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'a selection change left the outline up');
  finally
    Session.Release;
  end;
end;

// The object inspector reports an edit through NotifyEdited. Moving Panel1
// moves Inner with it, so an outline kept around Inner would stand where
// Inner was.
procedure THoverTests.AnEditEndsTheHover;
var
  Session: THoverSession;
begin
  Session.Build;
  try
    Session.Designer.SelectComponent(Session.Panel1);
    Session.MoveTo(OnInner, Session.Document.HostForm);
    AssertSame(Session.Inner, Session.Designer.Hover.Target,
      'the premise: Inner is hovered');
    Session.Panel1.Top := Session.Panel1.Top + 40;
    Session.Designer.NotifyEdited;
    Assert.IsNull(Session.Designer.Hover.Target, 'an edit left the hover up');
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'an edit left the outline where the control was');
  finally
    Session.Release;
  end;
end;

// The instance of a frame is built from a stub class; the hint names the
// class declared for it in the form file.
procedure THoverTests.AFrameIsNamedByTheClassItDeclares;
var
  Session: TFixtureSession;
  Frame: TComponent;
begin
  Session := TFixtureSession.Create(FrameFixture);
  try
    Frame := Session.Designer.Root.FindComponent('ChildFrame');
    Assert.IsNotNull(Frame, 'the premise: the fixture holds ChildFrame');
    Session.Designer.TrackHover(Frame);
    Assert.AreEqual('ChildFrame: TFrameChild', Session.Designer.Hover.Text,
      'the hint does not name the frame''s declared class');
    AssertRect(TRect.Create(24, 48, 344, 208),
      Session.Designer.Hover.OutlineRect,
      'the frame is not outlined along its bounds');
  finally
    Session.Free;
  end;
end;

// A placeholder is a stand-in control of a class of this program; the hint
// names the class declared by the preserved block.
procedure THoverTests.APlaceholderIsNamedByThePreservedClass;
var
  Session: TFixtureSession;
  Placeholder: TComponent;
begin
  Session := TFixtureSession.Create(PreservedFixture);
  try
    Placeholder := Session.Designer.ComponentNamed('FancyGrid1');
    Assert.IsNotNull(Placeholder, 'the premise: FancyGrid1 is shown as a placeholder');
    Session.Designer.TrackHover(Placeholder);
    Assert.AreEqual('FancyGrid1: TFancyGrid', Session.Designer.Hover.Text,
      'the hint does not name the preserved block''s class');
  finally
    Session.Free;
  end;
end;

// The canvas is never shown, so the cursor is off it for the leave.
procedure THoverTests.ATileOnADataModuleIsOutlinedAndNamed;
var
  Session: TCanvasSession;
begin
  Session.Build;
  try
    Assert.IsTrue(
      Session.Surface.ClientRect.Contains(TileBounds(Session.Clock1)),
      'the premise: the tile lies inside the canvas');
    Session.Surface.Perform(WM_MOUSEMOVE, 0, MakeLParam(28, 28));
    AssertSame(Session.Clock1, Session.Designer.Hover.Target,
      'the tile under the mouse is not the one hovered');
    Assert.AreEqual('Clock1: TTimer', Session.Designer.Hover.Text,
      'the hint does not name the tile''s component and its class');
    AssertSame(Session.Surface, Session.Designer.Hover.OutlineIn,
      'the outline is not given in the canvas''s client space');
    AssertRect(TileBounds(Session.Clock1), Session.Designer.Hover.OutlineRect,
      'the outline does not run where the tile''s adorner does');
    Session.Surface.Perform(CM_MOUSELEAVE, 0, 0);
    Assert.IsNull(Session.Designer.Hover.Target,
      'leaving the canvas left the hover up');
  finally
    Session.Release;
  end;
end;

// The outline's strips are children of the canvas. Release frees the canvas
// before the designer, so strips left parented would be freed twice.
procedure THoverTests.DetachingTheCanvasTakesTheOutlineOffIt;
var
  Session: TCanvasSession;
begin
  Session.Build;
  try
    Session.Surface.Perform(WM_MOUSEMOVE, 0, MakeLParam(28, 28));
    AssertSame(Session.Surface, Session.Designer.Hover.OutlineIn,
      'the premise: the tile is outlined on the canvas');
    Session.Surface.Attach(nil);
    Assert.IsNull(Session.Designer.Hover.OutlineIn,
      'the canvas let go of its designer with the outline still on it');
  finally
    Session.Release;
  end;
end;

// The hint window is shown for real, without activation, between the
// first and the second pause.
procedure THoverTests.AHintShowsAfterThePauseAndHidesAfterTheHidePause;
var
  Pauses: THintPauses;
  Probe: THintProbe;
  First, Second: TComponent;
begin
  Pauses.Distinguish;
  Probe := THintProbe.Create;
  First := TComponent.Create(nil);
  Second := TComponent.Create(nil);
  try
    Probe.Allowed := True;
    Probe.Track(First, 'First: TComponent', nil, TRect.Empty);
    Assert.AreEqual<THoverHintStage>(hsPending, Probe.Stage,
      'a new target arms no hint');
    Assert.AreEqual<Cardinal>(700, Probe.Waiting,
      'the hint does not wait for HintPause');
    Probe.PassPause;
    Assert.AreEqual<THoverHintStage>(hsShown, Probe.Stage,
      'the pause passed and no hint shows');
    Assert.AreEqual<Cardinal>(7000, Probe.Waiting,
      'the shown hint does not wait for HintHidePause');
    Probe.PassPause;
    Assert.AreEqual<THoverHintStage>(hsExpired, Probe.Stage,
      'the hide pause passed and the hint is still shown');
    Assert.AreEqual<Cardinal>(0, Probe.Waiting,
      'the timer still runs after the hint expired');
    Probe.Track(First, 'First: TComponent', nil, TRect.Empty);
    Assert.AreEqual<THoverHintStage>(hsExpired, Probe.Stage,
      'the same target armed another hint after its own expired');
    Probe.Track(Second, 'Second: TComponent', nil, TRect.Empty);
    Assert.AreEqual<THoverHintStage>(hsPending, Probe.Stage,
      'a new target armed no hint');
    Assert.AreEqual<Cardinal>(700, Probe.Waiting,
      'a hint with none shown before it does not wait for HintPause');
  finally
    Probe.Free;
    Second.Free;
    First.Free;
    Pauses.Restore;
  end;
end;

procedure THoverTests.AHintFollowsTheMouseToTheNextTargetAfterTheShortPause;
var
  Pauses: THintPauses;
  Probe: THintProbe;
  First, Second: TComponent;
begin
  Pauses.Distinguish;
  Probe := THintProbe.Create;
  First := TComponent.Create(nil);
  Second := TComponent.Create(nil);
  try
    Probe.Allowed := True;
    Probe.Track(First, 'First: TComponent', nil, TRect.Empty);
    Probe.PassPause;
    Assert.AreEqual<THoverHintStage>(hsShown, Probe.Stage,
      'the premise: the first hint shows');
    Probe.Track(Second, 'Second: TComponent', nil, TRect.Empty);
    Assert.AreEqual<THoverHintStage>(hsPending, Probe.Stage,
      'the next target armed no hint');
    Assert.AreEqual<Cardinal>(70, Probe.Waiting,
      'the hint after a shown one does not wait for HintShortPause');
  finally
    Probe.Free;
    Second.Free;
    First.Free;
    Pauses.Restore;
  end;
end;

// A hint is not allowed while no window of the process is active; the next
// move over the same target arms it again rather than leaving it done.
procedure THoverTests.AHintNotAllowedYetIsArmedAgainByTheNextMove;
var
  Pauses: THintPauses;
  Probe: THintProbe;
  First: TComponent;
begin
  Pauses.Distinguish;
  Probe := THintProbe.Create;
  First := TComponent.Create(nil);
  try
    Probe.Allowed := False;
    Probe.Track(First, 'First: TComponent', nil, TRect.Empty);
    Probe.PassPause;
    Assert.AreEqual<THoverHintStage>(hsNone, Probe.Stage,
      'a hint that was not allowed counts as shown');
    Probe.Track(First, 'First: TComponent', nil, TRect.Empty);
    Assert.AreEqual<THoverHintStage>(hsPending, Probe.Stage,
      'the next move over the same target armed no hint');
    Assert.AreEqual<Cardinal>(700, Probe.Waiting,
      'the hint does not wait for HintPause');
  finally
    Probe.Free;
    First.Free;
    Pauses.Restore;
  end;
end;

// The rectangle the visible strip windows of AHost cover, in AHost's client
// coordinates, read from the windows themselves; empty when none is visible.
function ShownStrips(AHost: TWinControl): TRect;
var
  I: Integer;
  Strip: TRect;
begin
  Result := TRect.Empty;
  for I := 0 to AHost.ControlCount - 1 do
    if (AHost.Controls[I] is TFrameStrip) and
      TFrameStrip(AHost.Controls[I]).HandleAllocated and
      IsWindowVisible(TFrameStrip(AHost.Controls[I]).Handle) then
    begin
      GetWindowRect(TFrameStrip(AHost.Controls[I]).Handle, Strip);
      MapWindowPoints(0, AHost.Handle, Strip, 2);
      if Result.IsEmpty then
        Result := Strip
      else
        Result.Union(Strip);
    end;
end;

// basic_form.dfm embedded in a scroll box of a shown window scaled to 120 PPI,
// as a document window on a monitor at 125% holds it: Memo1 is hovered first,
// then Button1, then Memo1 again. A control not itself designed, parented into
// the embedded form, is scaled by the VCL to the PPI of that window, the
// topmost form above it.
procedure THoverTests.TheFirstOutlineAfterOpeningLiesWhereTheNextOneDoes;
const
  WindowPPI = 120;
var
  Saved: TPoint;
  Log: TDesignLog;
  Host: TForm;
  Surface: TScrollBox;
  Loader: TFormLoader;
  Document: TDesignDocument;
  Designer: TFormDesigner;
  Hook: IDesignerHook;
  Memo, Button: TControl;
  First, Again: TRect;

  procedure HoverOver(AControl: TControl);
  var
    Spot, Reached: TPoint;
    Msg: TMessage;
  begin
    Spot := AControl.ClientToScreen(Point(20, 10));
    SetCursorPos(Spot.X, Spot.Y);
    GetCursorPos(Reached);
    Assert.AreEqual<TPoint>(Spot, Reached,
      'the premise: the cursor is where the case aims');
    Msg := Default(TMessage);
    Msg.Msg := WM_MOUSEMOVE;
    Hook.IsDesignMsg(AControl, Msg);
    AssertSame(AControl, Designer.Hover.Target,
      Format('the premise: %s is hovered', [AControl.Name]));
  end;

begin
  GetCursorPos(Saved);
  BeginDesignerSession;
  Log := TDesignLog.Create;
  Host := TForm.CreateNew(nil);
  Designer := nil;
  Document := Default(TDesignDocument);
  try
    Host.SetBounds(0, 0, 900, 700);
    Host.ScaleForPPI(WindowPPI);
    Assert.AreEqual(WindowPPI, Host.PixelsPerInch,
      'the premise: the window is scaled to 120 PPI');
    Surface := TScrollBox.Create(Host);
    Surface.Parent := Host;
    Surface.Align := alClient;
    Loader := TFormLoader.Create(Log);
    try
      Loader.Prepare(FixtureFile('basic_form.dfm'));
      Document := CreateDesignDocument(Loader.RootKind);
      Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
      Loader.StreamInto(Document.Root);
      Designer.AttachLoaded(FixtureFile('basic_form.dfm'),
        Loader.ExtractEventMap, Loader.ExtractPreserved, Loader.ExtractFrames,
        Loader.ExtractAncestor, Loader.LoadedState);
      EmbedDesignedForm(Document.HostForm, Surface, Loader.LoadedState);
    finally
      Loader.Free;
    end;
    Designer.ShowPlaceholders;
    Designer.BeginEditing;
    Host.Visible := True;
    SetWindowPos(Host.Handle, HWND_BOTTOM, 0, 0, 0, 0,
      SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
    Application.ProcessMessages;
    if not Supports(Designer, IDesignerHook, Hook) then
      raise Exception.Create('the designer answers no IDesignerHook');
    Memo := TControl(Document.Root.FindComponent('Memo1'));
    Button := TControl(Document.Root.FindComponent('Button1'));
    Assert.IsTrue((Memo is TMemo) and (Button is TButton),
      'the premise: the fixture holds Memo1 and Button1');
    AssertRect(TRect.Create(24, 104, 209, 193), Memo.BoundsRect,
      'the premise: the designed form keeps its streamed bounds');
    HoverOver(Memo);
    First := ShownStrips(Document.HostForm);
    HoverOver(Button);
    HoverOver(Memo);
    Again := ShownStrips(Document.HostForm);
    AssertRect(Memo.BoundsRect, Again, 'the outline does not run along Memo1');
    AssertRect(Again, First,
      'the first outline after opening does not lie where the next one does');
  finally
    Hook := nil;
    SetCursorPos(Saved.X, Saved.Y);
    Designer.Free;
    if Document.Root <> nil then
      FreeDesignDocument(Document);
    Host.Free;
    Log.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(THoverTests);

end.
