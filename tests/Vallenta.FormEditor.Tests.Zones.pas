// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.Zones;

// Covers ShowZone and PlaceSideZones: the palette and inspector zones on
// either side, a zone hidden and shown again after the window was resized,
// and the zone resized by a splitter drag.
//
// Every case builds a window with the zones, splitters and surface of a
// designer window and never shows it; a drag is sent to the splitter as mouse
// messages, without moving the cursor.

interface

uses
  DUnitX.TestFramework,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ExtCtrls;

type
  // Zone placement on a hidden window shaped like a designer window.
  [TestFixture]
  TZonesTests = class
  private
    FWindow: TForm;
    FMessages: TPanel;
    FMessagesSplitter: TSplitter;
    FPalette: TPanel;
    FPaletteSplitter: TSplitter;
    FInspector: TPanel;
    FInspectorSplitter: TSplitter;
    FSurface: TPanel;
    procedure AssertDocked(AZone: TControl; ASplitter: TSplitter;
      AEdge: TAlign; const AWhat: string);
    procedure AssertSurfaceBetweenTheSplitters;
    procedure Drag(ASplitter: TSplitter; ADX, ADY: Integer);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure ThePaletteStartsLeftAndTheInspectorRight;
    [Test]
    procedure TheInspectorGoesLeftAndThePaletteRight;
    [Test]
    procedure SwappingBackRestoresTheFirstArrangement;
    [Test]
    procedure EachSplitterResizesItsOwnZoneAfterASwap;
    [Test]
    procedure ARightZoneShownAgainAfterTheWindowNarrowedHasItsSplitterInside;
    [Test]
    procedure TheMessagesZoneShownAgainAfterTheWindowShrankHasItsSplitterInside;
    [Test]
    procedure AHiddenZoneStaysHiddenAcrossASwapAndComesBackOnItsNewSide;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Types,
  Vallenta.FormEditor.Shell.Layout,
  Vallenta.FormEditor.Shell.Zones;

const
  // Sizes in pixels, as the designer window's form file lays it out.
  WindowWidth = 1100;
  WindowHeight = 700;
  PaletteWidth = 180;
  InspectorWidth = 300;
  MessagesHeight = 150;
  SplitterSize = 5;
  // Distance a drag moves the mouse, in pixels.
  DragDistance = 40;

// Align is set before the bounds: a splitter is created aligned to the left,
// and turning it to a horizontal edge swaps its width and height.
procedure TZonesTests.Setup;

  function Zone(AAlign: TAlign; ALeft, ATop, AWidth, AHeight: Integer): TPanel;
  begin
    Result := TPanel.Create(FWindow);
    Result.Align := AAlign;
    Result.SetBounds(ALeft, ATop, AWidth, AHeight);
    Result.Parent := FWindow;
  end;

  function Splitter(AAlign: TAlign; ALeft, ATop, AWidth,
    AHeight: Integer): TSplitter;
  begin
    Result := TSplitter.Create(FWindow);
    Result.Align := AAlign;
    Result.SetBounds(ALeft, ATop, AWidth, AHeight);
    Result.Parent := FWindow;
  end;

const
  SideHeight = WindowHeight - MessagesHeight - SplitterSize;
begin
  FWindow := TForm.CreateNew(nil);
  FWindow.BorderStyle := bsNone;
  FWindow.ClientWidth := WindowWidth;
  FWindow.ClientHeight := WindowHeight;
  FWindow.HandleNeeded;
  FWindow.DisableAlign;
  try
    FMessagesSplitter := Splitter(alBottom, 0, SideHeight, WindowWidth,
      SplitterSize);
    FPaletteSplitter := Splitter(alLeft, PaletteWidth, 0, SplitterSize,
      SideHeight);
    FInspectorSplitter := Splitter(alRight,
      WindowWidth - InspectorWidth - SplitterSize, 0, SplitterSize, SideHeight);
    FMessages := Zone(alBottom, 0, SideHeight + SplitterSize, WindowWidth,
      MessagesHeight);
    FPalette := Zone(alLeft, 0, 0, PaletteWidth, SideHeight);
    FInspector := Zone(alRight, WindowWidth - InspectorWidth, 0,
      InspectorWidth, SideHeight);
    FSurface := Zone(alClient, PaletteWidth + SplitterSize, 0,
      WindowWidth - PaletteWidth - InspectorWidth - 2 * SplitterSize,
      SideHeight);
  finally
    FWindow.EnableAlign;
  end;
end;

procedure TZonesTests.TearDown;
begin
  FreeAndNil(FWindow);
end;

procedure TZonesTests.AssertDocked(AZone: TControl; ASplitter: TSplitter;
  AEdge: TAlign; const AWhat: string);
begin
  Assert.IsTrue(AZone.Visible and ASplitter.Visible,
    AWhat + ': the zone and its splitter are shown');
  Assert.AreEqual(Ord(AEdge), Ord(AZone.Align), AWhat + ': the zone''s edge');
  Assert.AreEqual(Ord(AEdge), Ord(ASplitter.Align),
    AWhat + ': the splitter''s edge');
  case AEdge of
    alLeft:
      begin
        Assert.AreEqual(0, AZone.Left, AWhat + ': the zone lies on the edge');
        Assert.AreEqual(AZone.BoundsRect.Right, ASplitter.Left,
          AWhat + ': the splitter lies on the zone''s inner edge');
      end;
    alRight:
      begin
        Assert.AreEqual(FWindow.ClientWidth, AZone.BoundsRect.Right,
          AWhat + ': the zone lies on the edge');
        Assert.AreEqual(AZone.Left, ASplitter.BoundsRect.Right,
          AWhat + ': the splitter lies on the zone''s inner edge');
      end;
    alBottom:
      begin
        Assert.AreEqual(FWindow.ClientHeight, AZone.BoundsRect.Bottom,
          AWhat + ': the zone lies on the edge');
        Assert.AreEqual(AZone.Top, ASplitter.BoundsRect.Bottom,
          AWhat + ': the splitter lies on the zone''s inner edge');
      end;
  end;
end;

procedure TZonesTests.AssertSurfaceBetweenTheSplitters;
var
  LeftSplitter, RightSplitter: TSplitter;
begin
  if FPaletteSplitter.Align = alLeft then
  begin
    LeftSplitter := FPaletteSplitter;
    RightSplitter := FInspectorSplitter;
  end
  else
  begin
    LeftSplitter := FInspectorSplitter;
    RightSplitter := FPaletteSplitter;
  end;
  Assert.AreEqual(LeftSplitter.BoundsRect.Right, FSurface.Left,
    'the surface starts at the left splitter');
  Assert.AreEqual(RightSplitter.Left, FSurface.BoundsRect.Right,
    'the surface ends at the right splitter');
end;

// Mouse coordinates are in the splitter's client area.
procedure TZonesTests.Drag(ASplitter: TSplitter; ADX, ADY: Integer);
var
  Down: TPoint;
begin
  Down := Point(ASplitter.Width div 2, ASplitter.Height div 2);
  ASplitter.Perform(WM_LBUTTONDOWN, MK_LBUTTON, PointToLParam(Down));
  ASplitter.Perform(WM_MOUSEMOVE, MK_LBUTTON,
    PointToLParam(Point(Down.X + ADX, Down.Y + ADY)));
  ASplitter.Perform(WM_LBUTTONUP, 0,
    PointToLParam(Point(Down.X + ADX, Down.Y + ADY)));
end;

procedure TZonesTests.ThePaletteStartsLeftAndTheInspectorRight;
begin
  PlaceSideZones(psPaletteLeft, FPalette, FPaletteSplitter, FInspector,
    FInspectorSplitter);
  AssertDocked(FPalette, FPaletteSplitter, alLeft, 'palette');
  AssertDocked(FInspector, FInspectorSplitter, alRight, 'inspector');
  AssertDocked(FMessages, FMessagesSplitter, alBottom, 'messages');
  AssertSurfaceBetweenTheSplitters;
end;

procedure TZonesTests.TheInspectorGoesLeftAndThePaletteRight;
begin
  PlaceSideZones(psInspectorLeft, FPalette, FPaletteSplitter, FInspector,
    FInspectorSplitter);
  AssertDocked(FInspector, FInspectorSplitter, alLeft, 'inspector');
  AssertDocked(FPalette, FPaletteSplitter, alRight, 'palette');
  AssertSurfaceBetweenTheSplitters;
  Assert.AreEqual(PaletteWidth, FPalette.Width, 'the palette keeps its width');
  Assert.AreEqual(InspectorWidth, FInspector.Width,
    'the inspector keeps its width');
end;

procedure TZonesTests.SwappingBackRestoresTheFirstArrangement;
begin
  PlaceSideZones(psInspectorLeft, FPalette, FPaletteSplitter, FInspector,
    FInspectorSplitter);
  PlaceSideZones(psPaletteLeft, FPalette, FPaletteSplitter, FInspector,
    FInspectorSplitter);
  AssertDocked(FPalette, FPaletteSplitter, alLeft, 'palette');
  AssertDocked(FInspector, FInspectorSplitter, alRight, 'inspector');
  AssertSurfaceBetweenTheSplitters;
  Assert.AreEqual(PaletteWidth, FPalette.Width);
  Assert.AreEqual(InspectorWidth, FInspector.Width);
end;

procedure TZonesTests.EachSplitterResizesItsOwnZoneAfterASwap;
begin
  PlaceSideZones(psInspectorLeft, FPalette, FPaletteSplitter, FInspector,
    FInspectorSplitter);
  Drag(FPaletteSplitter, -DragDistance, 0);
  Assert.AreEqual(PaletteWidth + DragDistance, FPalette.Width,
    'a drag towards the surface widens the palette');
  Assert.AreEqual(InspectorWidth, FInspector.Width,
    'and leaves the inspector as it was');
  Drag(FInspectorSplitter, DragDistance, 0);
  Assert.AreEqual(InspectorWidth + DragDistance, FInspector.Width,
    'a drag towards the surface widens the inspector');
  Assert.AreEqual(PaletteWidth + DragDistance, FPalette.Width,
    'and leaves the palette as it was');
  AssertSurfaceBetweenTheSplitters;
end;

// The narrowing exceeds the inspector's width, so the splitter's stale right
// edge lies beyond the zone's new one.
procedure TZonesTests.ARightZoneShownAgainAfterTheWindowNarrowedHasItsSplitterInside;
begin
  ShowZone(FInspector, FInspectorSplitter, False);
  FWindow.ClientWidth := WindowWidth - 2 * InspectorWidth;
  ShowZone(FInspector, FInspectorSplitter, True);
  AssertDocked(FInspector, FInspectorSplitter, alRight, 'inspector');
  AssertSurfaceBetweenTheSplitters;
end;

procedure TZonesTests.TheMessagesZoneShownAgainAfterTheWindowShrankHasItsSplitterInside;
begin
  ShowZone(FMessages, FMessagesSplitter, False);
  FWindow.ClientHeight := WindowHeight - 2 * MessagesHeight;
  ShowZone(FMessages, FMessagesSplitter, True);
  AssertDocked(FMessages, FMessagesSplitter, alBottom, 'messages');
end;

procedure TZonesTests.AHiddenZoneStaysHiddenAcrossASwapAndComesBackOnItsNewSide;
begin
  ShowZone(FPalette, FPaletteSplitter, False);
  PlaceSideZones(psInspectorLeft, FPalette, FPaletteSplitter, FInspector,
    FInspectorSplitter);
  Assert.IsFalse(FPalette.Visible, 'the palette stays hidden');
  Assert.IsFalse(FPaletteSplitter.Visible, 'and so does its splitter');
  AssertDocked(FInspector, FInspectorSplitter, alLeft, 'inspector');
  ShowZone(FPalette, FPaletteSplitter, True);
  AssertDocked(FPalette, FPaletteSplitter, alRight, 'palette');
  AssertSurfaceBetweenTheSplitters;
end;

initialization
  TDUnitX.RegisterTestFixture(TZonesTests);

end.
