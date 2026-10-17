// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Surface.IconCanvas;

// Design surface for a data module document: paints an icon tile for every
// non-visual component of the root and forwards mouse and keyboard input to
// the attached TFormDesigner. A data module has no window, so input never
// reaches the designer through IsDesignMsg. Main thread only.

interface

uses
  Winapi.Messages,
  System.Classes,
  System.Types,
  System.UITypes,
  Vcl.Controls,
  Vallenta.FormEditor.Surface.FormDesigner;

type
  // Icon tile canvas for one data module document; focusable, so arrow keys
  // and the editing shortcuts reach the designer.
  TIconSurface = class(TCustomControl)
  private
    FDesigner: TFormDesigner;
    FDragPending: Boolean;
    FDragging: Boolean;
    FAnchor: TPoint;
    FOrigin: TPoint;
    FGroup: TArray<TComponent>;
    FGroupOrigins: TArray<TPoint>;
    FMarqueePending: Boolean;
    FMarqueeShown: Boolean;
    FMarquee: TRect;
    function DraggedTo(X, Y: Integer): TPoint;
    function GroupOffset(X, Y: Integer): TPoint;
    procedure PlaceGroup(const AOffset: TPoint);
    function BeyondThreshold(X, Y: Integer): Boolean;
    procedure AbandonDrag;
    procedure InvalidateMarquee;
    procedure CommitMarquee;
    procedure UpdateCursor;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    // Hides the hover feedback before the wheel scrolls the canvas.
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint): Boolean; override;
    // Without DLGC_WANTARROWS the parent form's dialog-key handling moves
    // focus on an arrow key instead of KeyDown nudging the selection.
    procedure WMGetDlgCode(var Message: TWMGetDlgCode); message WM_GETDLGCODE;
    // Hides the hover feedback.
    procedure WMKillFocus(var Message: TWMKillFocus); message WM_KILLFOCUS;
    // Hides the hover feedback once the mouse is off the canvas.
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    // Attaches the designer whose document is painted here and registers this
    // control as its SurfaceControl; nil detaches. Any drag is abandoned, and
    // the previous designer's hover outline, a child of this control, is
    // hidden and unparented.
    procedure Attach(ADesigner: TFormDesigner);
    // Positions the canvas at SurfaceMargin in its parent and sizes it to the
    // data module's DesignSize, at least 64 px per axis. DesignSize is read
    // only and never written back.
    procedure SizeFor(ADataModule: TDataModule);
  end;

implementation

uses
  Winapi.Windows,
  System.Math,
  Vcl.Graphics,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.Tiles,
  Vallenta.FormEditor.Surface.Undo;

const
  // Design surface metrics in pixels, and its background colour.
  MinimumCanvasExtent = 64;
  SurfaceColor = clWindow;
  DragThreshold = 3;

constructor TIconSurface.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  // A VCL style paints the client area while seClient is in StyleElements,
  // overriding Color.
  StyleElements := [];
  Color := SurfaceColor;
  TabStop := True;
  Width := MinimumCanvasExtent;
  Height := MinimumCanvasExtent;
end;

procedure TIconSurface.Attach(ADesigner: TFormDesigner);
begin
  AbandonDrag;
  if FDesigner <> nil then
    FDesigner.ClearHover;
  FDesigner := ADesigner;
  if FDesigner <> nil then
    FDesigner.SurfaceControl := Self;
  Invalidate;
end;

procedure TIconSurface.SizeFor(ADataModule: TDataModule);
begin
  SetBounds(SurfaceMargin, SurfaceMargin,
    Max(ADataModule.DesignSize.X, MinimumCanvasExtent),
    Max(ADataModule.DesignSize.Y, MinimumCanvasExtent));
end;

procedure TIconSurface.WMGetDlgCode(var Message: TWMGetDlgCode);
begin
  inherited;
  Message.Result := Message.Result or DLGC_WANTARROWS or DLGC_WANTCHARS;
end;

procedure TIconSurface.WMKillFocus(var Message: TWMKillFocus);
begin
  inherited;
  if FDesigner <> nil then
    FDesigner.ClearHover;
end;

procedure TIconSurface.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FDesigner <> nil then
    FDesigner.NotifyMouseLeave;
end;

procedure TIconSurface.Paint;
var
  GridSize: Integer;
begin
  GridSize := 0;
  if FDesigner <> nil then
    GridSize := FDesigner.GridSize;
  PaintDesignBackground(Canvas, ClientRect, Color, GridSize);
  if FDesigner <> nil then
    PaintTiles(Canvas, FDesigner.Root, FDesigner.SelectedInstances,
      FDesigner.IconProvider);
  if FMarqueeShown then
    Canvas.DrawFocusRect(FMarquee);
end;

procedure TIconSurface.AbandonDrag;
begin
  FDragPending := False;
  FDragging := False;
  FGroup := nil;
  FGroupOrigins := nil;
  if FMarqueeShown then
    InvalidateMarquee;
  FMarqueePending := False;
  FMarqueeShown := False;
  if FDesigner <> nil then
    FDesigner.ExternalGesture := False;
end;

procedure TIconSurface.InvalidateMarquee;
begin
  if HandleAllocated then
    InvalidateRect(Handle, @FMarquee, False);
end;

// Selects the tiles whose glyph the rectangle touches, the rule of the
// marquee on a form; none selects the root.
procedure TIconSurface.CommitMarquee;
var
  I: Integer;
  Component: TComponent;
  Hits: TArray<TComponent>;
begin
  Hits := nil;
  for I := 0 to FDesigner.Root.ComponentCount - 1 do
  begin
    Component := FDesigner.Root.Components[I];
    if IsNonVisual(Component) and
      FMarquee.IntersectsWith(TileGlyphBounds(Component)) then
      Hits := Hits + [Component];
  end;
  FDesigner.SelectMany(Hits);
end;

procedure TIconSurface.UpdateCursor;
var
  Wanted: TCursor;
begin
  if (FDesigner <> nil) and (FDesigner.ArmedItem <> nil) then
    Wanted := crCross
  else
    Wanted := crDefault;
  if Cursor <> Wanted then
    Cursor := Wanted;
end;

function TIconSurface.DraggedTo(X, Y: Integer): TPoint;
begin
  Result := Point(FDesigner.Snap(FOrigin.X + X - FAnchor.X),
    FDesigner.Snap(FOrigin.Y + Y - FAnchor.Y));
end;

// The snapped offset of the pressed tile, reduced so that no tile of the
// group gets a negative position and the group keeps its shape.
function TIconSurface.GroupOffset(X, Y: Integer): TPoint;
var
  Origin: TPoint;
begin
  Result := DraggedTo(X, Y) - FOrigin;
  for Origin in FGroupOrigins do
  begin
    Result.X := Max(Result.X, -Origin.X);
    Result.Y := Max(Result.Y, -Origin.Y);
  end;
end;

// Sets the positions directly rather than through the designer's MoveTile: a
// drag in progress must not mark the document modified.
procedure TIconSurface.PlaceGroup(const AOffset: TPoint);
var
  I: Integer;
begin
  for I := 0 to High(FGroup) do
    SetTilePosition(FGroup[I], FGroupOrigins[I].X + AOffset.X,
      FGroupOrigins[I].Y + AOffset.Y);
end;

function TIconSurface.BeyondThreshold(X, Y: Integer): Boolean;
begin
  Result := (Abs(X - FAnchor.X) >= DragThreshold) or
    (Abs(Y - FAnchor.Y) >= DragThreshold);
end;

procedure TIconSurface.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  Target, Instance: TComponent;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if FDesigner = nil then
    Exit;
  FDesigner.ClearHover;
  if CanFocus and not Focused then
    SetFocus;
  if Button = mbRight then
  begin
    if FDesigner.ArmedItem <> nil then
      Exit;
    Target := TileAt(FDesigner.Root, Point(X, Y));
    if not FDesigner.IsSelected(Target) then
      FDesigner.SelectComponent(Target);
    Exit;
  end;
  if Button <> mbLeft then
    Exit;
  if FDesigner.ArmedItem <> nil then
  begin
    FDesigner.PlaceArmedAt(X, Y);
    UpdateCursor;
    Exit;
  end;
  if ssDouble in Shift then
  begin
    FDesigner.RunDefaultComponentEditor;
    Exit;
  end;
  Target := TileAt(FDesigner.Root, Point(X, Y));
  if ssShift in Shift then
  begin
    FDesigner.ToggleSelection(Target);
    Exit;
  end;
  if FDesigner.IsSelected(Target) then
    FDesigner.MakePrimary(Target)
  else
    FDesigner.SelectComponent(Target);
  if Target = nil then
  begin
    FMarqueePending := True;
    FAnchor := Point(X, Y);
    Exit;
  end;
  FDragPending := True;
  // ExternalGesture keeps GestureInFlight true for a drag the designer does
  // not run itself, blocking undo, redo and snapshot capture until MouseUp.
  FDesigner.ExternalGesture := True;
  FAnchor := Point(X, Y);
  FOrigin := TilePosition(Target);
  FGroup := nil;
  FGroupOrigins := nil;
  for Instance in FDesigner.SelectedInstances do
    if Instance <> FDesigner.Root then
    begin
      FGroup := FGroup + [Instance];
      FGroupOrigins := FGroupOrigins + [TilePosition(Instance)];
    end;
end;

procedure TIconSurface.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  UpdateCursor;
  if FMarqueePending then
  begin
    if FMarqueeShown then
      InvalidateMarquee
    else if BeyondThreshold(X, Y) then
      FMarqueeShown := True
    else
      Exit;
    FMarquee := TRect.Create(FAnchor, Point(X, Y), True);
    InvalidateMarquee;
    Exit;
  end;
  if not FDragPending then
  begin
    if FDesigner <> nil then
      FDesigner.TrackHover(TileAt(FDesigner.Root, Point(X, Y)));
    Exit;
  end;
  if not FDragging then
  begin
    if not BeyondThreshold(X, Y) then
      Exit;
    FDragging := True;
  end;
  PlaceGroup(GroupOffset(X, Y));
  Invalidate;
end;

procedure TIconSurface.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  Offset: TPoint;
  Group: TArray<TComponent>;
  Origins: TArray<TPoint>;
  I: Integer;
  Moved: Boolean;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbLeft) and FMarqueePending then
  begin
    if FMarqueeShown then
      CommitMarquee;
    AbandonDrag;
    Exit;
  end;
  if Button = mbRight then
  begin
    AbandonDrag;
    if FDesigner = nil then
      Exit;
    if FDesigner.ArmedItem <> nil then
    begin
      FDesigner.DisarmCreation;
      UpdateCursor;
    end
    else
      FDesigner.RequestContextMenu;
    Exit;
  end;
  if (Button <> mbLeft) or not FDragging then
  begin
    AbandonDrag;
    Exit;
  end;
  Offset := GroupOffset(X, Y);
  // PushUndo snapshots the document as it stands, so the tiles are restored
  // to their pre-drag positions before the entry is recorded.
  PlaceGroup(Point(0, 0));
  Group := FGroup;
  Origins := FGroupOrigins;
  AbandonDrag;
  if Offset = Point(0, 0) then
    Exit;
  FDesigner.PushUndo(uoMove);
  Moved := False;
  for I := 0 to High(Group) do
    if FDesigner.MoveTile(Group[I], Origins[I].X + Offset.X,
      Origins[I].Y + Offset.Y) then
      Moved := True;
  if not Moved then
    FDesigner.DropUndo;
end;

function TIconSurface.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
begin
  if FDesigner <> nil then
    FDesigner.ClearHover;
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
end;

procedure TIconSurface.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if FDesigner = nil then
    Exit;
  FDesigner.NotifyKeyDown(Key);
  case Key of
    vkLeft, vkRight, vkUp, vkDown:
      FDesigner.NudgeSelection(Key, Shift);
    vkDelete:
      FDesigner.DeleteSelection;
    vkEscape:
      if FDragging then
      begin
        PlaceGroup(Point(0, 0));
        AbandonDrag;
        Invalidate;
      end
      else if FMarqueeShown then
        AbandonDrag
      else if FDesigner.ArmedItem <> nil then
      begin
        FDesigner.DisarmCreation;
        UpdateCursor;
      end
      else
        FDesigner.SelectComponent(nil);
    Ord('S'):
      if ssCtrl in Shift then
        FDesigner.RequestSave;
    Ord('Z'):
      if ssCtrl in Shift then
        FDesigner.RequestUndo;
    Ord('Y'):
      if ssCtrl in Shift then
        FDesigner.RequestRedo;
  else
    Exit;
  end;
  Key := 0;
end;

end.
