// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Surface.Handles;

// Designer chrome: the eight grab handles around a selected control, the
// four-strip rectangle used for drag feedback, the marquee and the hover
// outline, and the alignment guide lines. All are real child windows with a
// nil Owner and never enter the streamed component tree; overlay painting is
// erased when a control repaints itself, and the desktop compositor discards
// direct screen output.
//
// Windows are parented to the Chrome window, normally the document's host,
// never to a designed container, which would arrange them as its children.
// Handles and drag rectangles given in a parent outside Chrome, such as a form
// root's, go to that parent; guide lines always use Chrome. Bounds are in the
// target parent's client coordinates. Main thread only.

interface

uses
  Winapi.Messages,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Generics.Collections,
  Vcl.Controls,
  Vallenta.FormEditor.Surface.Guides;

type
  // Position of a grab handle on the selection rectangle.
  THandleKind = (hkTopLeft, hkTop, hkTopRight, hkLeft, hkRight, hkBottomLeft,
    hkBottom, hkBottomRight);

  // A subset of the eight grab handles, as shown by a THandleSet.
  THandleKinds = set of THandleKind;

const
  // All eight grab handles.
  AllHandleKinds = [Low(THandleKind) .. High(THandleKind)];

type
  // Stage reported by THandleDragEvent for a grab handle.
  THandleDragStage = (hdsBegin, hdsMove, hdsEnd);

  // Handler for a grab handle. hdsBegin and hdsEnd are raised for the left
  // button; hdsMove is raised on every mouse move over the handle, so the
  // handler must check that a gesture is in progress.
  THandleDragEvent = procedure(Kind: THandleKind; Stage: THandleDragStage) of object;

  // One grab handle window. csCaptureMouse captures the mouse from mouse-down
  // to mouse-up, so the moves of a drag started here reach this window and are
  // reported through the handler passed to CreateGrabHandle. A handle built
  // without a handler answers the hit test as transparent, so the control
  // under it still receives the click.
  THandleWindow = class(TCustomControl)
  private
    FKind: THandleKind;
    FColor: TColor;
    FOnDrag: THandleDragEvent;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
  protected
    // Keeps the bounds: a handle is HandleSize pixels square at any PPI, and
    // the designer places it whenever the selection's bounds change.
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    // Creates a handle of HandleSize pixels, hidden, filled with AColor.
    // AOnDrag receives the drag stages, hdsMove also on plain hover; nil
    // leaves the handle inert and without a resize cursor.
    constructor CreateGrabHandle(Kind: THandleKind; AOnDrag: THandleDragEvent;
      AColor: TColor);
    // Position of this handle on the selection rectangle.
    property Kind: THandleKind read FKind;
  end;

  // One edge of the rectangle a TDragFrame draws, or one line of a
  // TGuideLines. Answers the hit test as transparent, so the control under
  // it still receives the click.
  TFrameStrip = class(TCustomControl)
  private
    FColor: TColor;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
  protected
    procedure Paint; override;
  public
    // Creates the strip hidden and unparented, with a nil Owner, filled
    // with AColor.
    constructor CreateStrip(AColor: TColor);
  end;

  // Rectangle outline drawn as four edge windows. Used as feedback during a
  // move, resize, marquee or component-creation gesture, which changes no
  // bounds before the drop, as the thinner outline of every other member of
  // a group being moved, and as the outline of the component under the mouse.
  TDragFrame = class
  private
    FStrips: array [0 .. 3] of TFrameStrip;
    FChrome: TWinControl;
    FParent: TWinControl;
    FBounds: TRect;
    FThickness: Integer;
  public
    // Creates the outline hidden, AThickness pixels wide in AColor.
    constructor Create(AColor: TColor; AThickness: Integer);
    destructor Destroy; override;
    // Shows the outline at Bounds, given in AParent's client coordinates.
    // A repeat call with the same parent and rectangle does nothing; edge
    // thickness shrinks for a rectangle thinner than the outline.
    procedure ShowRect(AParent: TWinControl; const Bounds: TRect);
    // Hides and unparents the strips and clears the cached rectangle, so the
    // same rectangle shows again on the next ShowRect.
    procedure Hide;
    // Moves the strips to the end of their parent's tab list, so streaming
    // does not count them in sibling TabOrder values.
    procedure SinkInTabOrder;
    // Parent window for the strips, normally the document's host window.
    // Nil, or a window not containing the AParent passed to ShowRect, parents
    // them to that AParent.
    property Chrome: TWinControl read FChrome write FChrome;
    // Control the shown rectangle is given in; nil while hidden.
    property ShownIn: TWinControl read FParent;
    // Rectangle shown, in ShownIn's client coordinates; empty while hidden.
    property ShownRect: TRect read FBounds;
    // Edge width in pixels given to the constructor; a thinner rectangle
    // shows thinner edges.
    property Thickness: Integer read FThickness;
  end;

  // Alignment guide lines drawn as strip windows of GuideThickness, one per
  // segment. The strips are pooled and re-targeted rather than rebuilt.
  TGuideLines = class
  private
    FStrips: TObjectList<TFrameStrip>;
    FChrome: TWinControl;
    FParent: TWinControl;
    FClient: TRect;
    FSegments: TArray<TGuideSegment>;
    FShown: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    // Shows one strip per segment, given in AParent's client coordinates and
    // clipped to AParent's client area. A repeat call with the same parent
    // and segments does nothing; an empty array hides every strip.
    procedure Show(AParent: TWinControl; const ASegments: TArray<TGuideSegment>);
    // Hides and unparents every strip and clears the cached segments.
    procedure Hide;
    // Moves the strips to the end of their parent's tab list, so streaming
    // does not count them in sibling TabOrder values.
    procedure SinkInTabOrder;
    // Number of segments currently shown.
    property Count: Integer read FShown;
    // Parent window for the strips, normally the document's host window.
    // Nil parents them to the AParent passed to Show.
    property Chrome: TWinControl read FChrome write FChrome;
  end;

  // The grab handles shown around one control. The handles are hidden and
  // unparented when the target is not a TControl or has no parent.
  THandleSet = class
  private
    FHandles: array [THandleKind] of THandleWindow;
    FChrome: TWinControl;
    FTarget: TControl;
    FKinds: THandleKinds;
    function Home: TWinControl;
    procedure PositionHandle(Kind: THandleKind; AWindow: TWinControl);
  public
    // Creates the eight handles, hidden and filled with AColor; AOnDrag
    // receives every drag stage, nil leaves the whole set inert.
    constructor Create(AOnDrag: THandleDragEvent; AColor: TColor);
    destructor Destroy; override;
    // Shows the handles of AKinds around AComponent and hides the others, or
    // hides and unparents all of them when AComponent is not a TControl or
    // has no parent.
    procedure ShowFor(AComponent: TComponent;
      const AKinds: THandleKinds = AllHandleKinds);
    // Repositions the shown handles on the current target bounds and raises
    // them; does nothing while no parented target is set.
    procedure Update;
    // Hides the handles and unparents them; Target keeps its last value.
    procedure Detach;
    // Moves the handles to the end of their parent's tab list, so streaming
    // does not count them in sibling TabOrder values.
    procedure SinkInTabOrder;
    // Parent window for the handles, normally the document's host window.
    // Nil, or a window not containing the target's parent, parents them to
    // the target's parent. ShowFor applies the parenting, Update maps
    // positions through the current value.
    property Chrome: TWinControl read FChrome write FChrome;
    // Control the handles are positioned around. Set by ShowFor, nil when it
    // received a non-control, and left unchanged by Detach.
    property Target: TControl read FTarget;
  end;

// Moves AWindow to the end of its parent's tab list, so streaming does not
// count it in sibling TabOrder values. A window with no parent is ignored;
// the VCL clamps the assigned TabOrder to the last position.
procedure SinkBehindSiblings(AWindow: TWinControl);

// Chrome dimensions, in pixels.
const
  HandleSize = 5;
  FrameThickness = 2;
  MemberFrameThickness = 1;
  GuideThickness = 1;
  HoverThickness = 1;

// Fill colors of the grab handles - the primary selection, and every other
// member of a multi-selection - the drag frame, the guide lines, and the
// outline of the component under the mouse.
const
  PrimaryHandleColor = TColors.Black;
  SecondaryHandleColor = TColors.Gray;
  FrameColor = TColors.Black;
  GuideLineColor = TColor($00D77800); // RGB 0, 120, 215
  HoverColor = TColors.SysHotLight; // the system's hot-tracking color

implementation

uses
  Winapi.Windows,
  Vcl.Graphics;

const
  HandleCursors: array [THandleKind] of TCursor = (crSizeNWSE, crSizeNS,
    crSizeNESW, crSizeWE, crSizeWE, crSizeNESW, crSizeNS, crSizeNWSE);

procedure SinkBehindSiblings(AWindow: TWinControl);
begin
  if AWindow.Parent <> nil then
    AWindow.TabOrder := High(TTabOrder);
end;

{ THandleWindow }

constructor THandleWindow.CreateGrabHandle(Kind: THandleKind;
  AOnDrag: THandleDragEvent; AColor: TColor);
begin
  inherited Create(nil);
  FKind := Kind;
  FColor := AColor;
  FOnDrag := AOnDrag;
  ControlStyle := ControlStyle + [csOpaque];
  if Assigned(AOnDrag) then
    Cursor := HandleCursors[Kind];
  Width := HandleSize;
  Height := HandleSize;
  Visible := False;
end;

procedure THandleWindow.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
end;

procedure THandleWindow.Paint;
begin
  Canvas.Brush.Color := FColor;
  Canvas.Brush.Style := bsSolid;
  Canvas.FillRect(ClientRect);
end;

procedure THandleWindow.WMNCHitTest(var Message: TWMNCHitTest);
begin
  // An inert handle is feedback only. Without HTTRANSPARENT its window would
  // swallow every click on the eight corners and edge midpoints of a control
  // that is selected but not primary.
  if Assigned(FOnDrag) then
    inherited
  else
    Message.Result := HTTRANSPARENT;
end;

procedure THandleWindow.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Button = mbLeft) and Assigned(FOnDrag) then
    FOnDrag(FKind, hdsBegin);
end;

procedure THandleWindow.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if Assigned(FOnDrag) then
    FOnDrag(FKind, hdsMove);
end;

procedure THandleWindow.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbLeft) and Assigned(FOnDrag) then
    FOnDrag(FKind, hdsEnd);
end;

{ TFrameStrip }

constructor TFrameStrip.CreateStrip(AColor: TColor);
begin
  inherited Create(nil);
  FColor := AColor;
  ControlStyle := ControlStyle + [csOpaque];
  Visible := False;
end;

procedure TFrameStrip.Paint;
begin
  Canvas.Brush.Color := FColor;
  Canvas.Brush.Style := bsSolid;
  Canvas.FillRect(ClientRect);
end;

procedure TFrameStrip.WMNCHitTest(var Message: TWMNCHitTest);
begin
  Message.Result := HTTRANSPARENT;
end;

{ TDragFrame }

constructor TDragFrame.Create(AColor: TColor; AThickness: Integer);
var
  I: Integer;
begin
  inherited Create;
  FThickness := AThickness;
  for I := Low(FStrips) to High(FStrips) do
    FStrips[I] := TFrameStrip.CreateStrip(AColor);
end;

destructor TDragFrame.Destroy;
var
  I: Integer;
begin
  for I := Low(FStrips) to High(FStrips) do
    FStrips[I].Free;
  inherited Destroy;
end;

procedure TDragFrame.ShowRect(AParent: TWinControl; const Bounds: TRect);
var
  I, Thick: Integer;
  Home: TWinControl;
  Origin: TPoint;
  Area: TRect;
  Edges: array [0 .. 3] of TRect;
  Appearing: Boolean;
begin
  // A drag reports the same snapped rectangle repeatedly; re-moving and
  // re-raising four windows for those repeats makes the outline flicker.
  if (AParent = FParent) and (Bounds = FBounds) then
    Exit;
  Appearing := AParent <> FParent;
  FParent := AParent;
  FBounds := Bounds;
  Home := FChrome;
  if (Home = nil) or not Home.ContainsControl(AParent) then
    Home := AParent;
  if Home = AParent then
    Origin := Point(0, 0)
  else
    Origin := Home.ScreenToClient(AParent.ClientToScreen(Point(0, 0)));
  Area := Bounds;
  Area.Offset(Origin.X, Origin.Y);
  Thick := FThickness;
  if Area.Width < Thick then
    Thick := Area.Width;
  if Area.Height < Thick then
    Thick := Area.Height;
  Edges[0] := TRect.Create(Area.Left, Area.Top, Area.Right, Area.Top + Thick);
  Edges[1] := TRect.Create(Area.Left, Area.Bottom - Thick, Area.Right, Area.Bottom);
  Edges[2] := TRect.Create(Area.Left, Area.Top, Area.Left + Thick, Area.Bottom);
  Edges[3] := TRect.Create(Area.Right - Thick, Area.Top, Area.Right, Area.Bottom);
  // Parent first, bounds second: parenting into a design-mode form rescales a
  // control not itself designed, with any bounds already set, to the PPI of
  // the topmost form holding it.
  for I := Low(FStrips) to High(FStrips) do
  begin
    if Appearing then
      FStrips[I].Parent := Home;
    FStrips[I].SetBounds(Edges[I].Left, Edges[I].Top, Edges[I].Width, Edges[I].Height);
    if Appearing then
    begin
      FStrips[I].Visible := True;
      FStrips[I].BringToFront;
    end;
  end;
end;

procedure TDragFrame.Hide;
var
  I: Integer;
begin
  // The cached rectangle must be cleared here, or ShowRect's repeat check
  // skips a next drag that starts on the same rectangle.
  FParent := nil;
  FBounds := TRect.Empty;
  for I := Low(FStrips) to High(FStrips) do
  begin
    FStrips[I].Visible := False;
    FStrips[I].Parent := nil;
  end;
end;

procedure TDragFrame.SinkInTabOrder;
var
  I: Integer;
begin
  for I := Low(FStrips) to High(FStrips) do
    SinkBehindSiblings(FStrips[I]);
end;

{ TGuideLines }

constructor TGuideLines.Create;
begin
  inherited Create;
  FStrips := TObjectList<TFrameStrip>.Create(True);
end;

destructor TGuideLines.Destroy;
begin
  FStrips.Free;
  inherited Destroy;
end;

// The strip rectangle of ASegment, clipped to AClient; False when nothing of
// it lies inside.
function StripArea(const ASegment: TGuideSegment; const AClient: TRect;
  out AArea: TRect): Boolean;
begin
  if ASegment.Axis = gaVertical then
    AArea := TRect.Create(ASegment.Position, ASegment.Start,
      ASegment.Position + GuideThickness, ASegment.Finish)
  else
    AArea := TRect.Create(ASegment.Start, ASegment.Position, ASegment.Finish,
      ASegment.Position + GuideThickness);
  AArea := TRect.Intersect(AArea, AClient);
  Result := not AArea.IsEmpty;
end;

procedure TGuideLines.Show(AParent: TWinControl;
  const ASegments: TArray<TGuideSegment>);
var
  I, Shown: Integer;
  Home: TWinControl;
  Origin: TPoint;
  Client, Area: TRect;
  Strip: TFrameStrip;
begin
  // The parent's client area clips the strips, so a parent resized under
  // unchanged segments has to pass the repeat check as a change.
  Client := AParent.ClientRect;
  if (AParent = FParent) and (Client = FClient) and
    SameGuides(ASegments, FSegments) then
    Exit;
  FParent := AParent;
  FClient := Client;
  FSegments := Copy(ASegments);
  Home := FChrome;
  if Home = nil then
    Home := AParent;
  if Home = AParent then
    Origin := Point(0, 0)
  else
    Origin := Home.ScreenToClient(AParent.ClientToScreen(Point(0, 0)));
  Shown := 0;
  for I := 0 to High(ASegments) do
  begin
    if not StripArea(ASegments[I], Client, Area) then
      Continue;
    Area.Offset(Origin.X, Origin.Y);
    if Shown = FStrips.Count then
      FStrips.Add(TFrameStrip.CreateStrip(GuideLineColor));
    Strip := FStrips[Shown];
    // Parented before the bounds are set, for the rescale noted in
    // TDragFrame.ShowRect.
    Strip.Parent := Home;
    Strip.SetBounds(Area.Left, Area.Top, Area.Width, Area.Height);
    Strip.Visible := True;
    Strip.BringToFront;
    Inc(Shown);
  end;
  for I := Shown to FStrips.Count - 1 do
  begin
    FStrips[I].Visible := False;
    FStrips[I].Parent := nil;
  end;
  FShown := Shown;
end;

procedure TGuideLines.Hide;
var
  I: Integer;
begin
  FParent := nil;
  FClient := TRect.Empty;
  FSegments := nil;
  FShown := 0;
  for I := 0 to FStrips.Count - 1 do
  begin
    FStrips[I].Visible := False;
    FStrips[I].Parent := nil;
  end;
end;

procedure TGuideLines.SinkInTabOrder;
var
  I: Integer;
begin
  for I := 0 to FStrips.Count - 1 do
    SinkBehindSiblings(FStrips[I]);
end;

{ THandleSet }

constructor THandleSet.Create(AOnDrag: THandleDragEvent; AColor: TColor);
var
  Kind: THandleKind;
begin
  inherited Create;
  for Kind := Low(THandleKind) to High(THandleKind) do
    FHandles[Kind] := THandleWindow.CreateGrabHandle(Kind, AOnDrag, AColor);
end;

destructor THandleSet.Destroy;
var
  Kind: THandleKind;
begin
  for Kind := Low(THandleKind) to High(THandleKind) do
    FHandles[Kind].Free;
  inherited Destroy;
end;

function THandleSet.Home: TWinControl;
begin
  Result := FChrome;
  if (Result = nil) or not Result.ContainsControl(FTarget.Parent) then
    Result := FTarget.Parent;
end;

// AWindow is the parent the handle is shown in, as Home answers it.
procedure THandleSet.PositionHandle(Kind: THandleKind; AWindow: TWinControl);
var
  Bounds: TRect;
  Center: TPoint;
begin
  Bounds := FTarget.BoundsRect;
  case Kind of
    hkTopLeft:     Center := Point(Bounds.Left, Bounds.Top);
    hkTop:         Center := Point((Bounds.Left + Bounds.Right) div 2, Bounds.Top);
    hkTopRight:    Center := Point(Bounds.Right, Bounds.Top);
    hkLeft:        Center := Point(Bounds.Left, (Bounds.Top + Bounds.Bottom) div 2);
    hkRight:       Center := Point(Bounds.Right, (Bounds.Top + Bounds.Bottom) div 2);
    hkBottomLeft:  Center := Point(Bounds.Left, Bounds.Bottom);
    hkBottom:      Center := Point((Bounds.Left + Bounds.Right) div 2, Bounds.Bottom);
    hkBottomRight: Center := Point(Bounds.Right, Bounds.Bottom);
  end;
  if AWindow <> FTarget.Parent then
    Center := AWindow.ScreenToClient(FTarget.Parent.ClientToScreen(Center));
  FHandles[Kind].SetBounds(Center.X - HandleSize div 2, Center.Y - HandleSize div 2,
    HandleSize, HandleSize);
end;

procedure THandleSet.ShowFor(AComponent: TComponent;
  const AKinds: THandleKinds);
var
  Kind: THandleKind;
  Window: TWinControl;
begin
  if AComponent is TControl then
    FTarget := TControl(AComponent)
  else
    FTarget := nil;
  if (FTarget = nil) or (FTarget.Parent = nil) then
  begin
    Detach;
    Exit;
  end;
  FKinds := AKinds;
  Window := Home;
  for Kind := Low(THandleKind) to High(THandleKind) do
    if Kind in FKinds then
    begin
      FHandles[Kind].Parent := Window;
      PositionHandle(Kind, Window);
      FHandles[Kind].Visible := True;
      FHandles[Kind].BringToFront;
    end
    else
    begin
      FHandles[Kind].Visible := False;
      FHandles[Kind].Parent := nil;
    end;
end;

procedure THandleSet.Update;
var
  Kind: THandleKind;
  Window: TWinControl;
begin
  if (FTarget = nil) or (FTarget.Parent = nil) then
    Exit;
  Window := Home;
  for Kind in FKinds do
  begin
    PositionHandle(Kind, Window);
    FHandles[Kind].BringToFront;
  end;
end;

procedure THandleSet.Detach;
var
  Kind: THandleKind;
begin
  for Kind := Low(THandleKind) to High(THandleKind) do
  begin
    FHandles[Kind].Visible := False;
    FHandles[Kind].Parent := nil;
  end;
end;

procedure THandleSet.SinkInTabOrder;
var
  Kind: THandleKind;
begin
  for Kind := Low(THandleKind) to High(THandleKind) do
    SinkBehindSiblings(FHandles[Kind]);
end;

end.
