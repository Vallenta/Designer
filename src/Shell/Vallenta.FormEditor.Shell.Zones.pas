// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Shell.Zones;

// Shows, hides and moves the pane zones aligned to the edges of a designer
// window, each together with the splitter resizing it. Main thread only.
//
// Each routine runs as one realignment of the zone's parent, with every
// splitter placed on the inner edge of its zone first. The VCL orders controls
// of one alignment by their current position, and a hidden control keeps its
// position from before the parent was resized: shown in two steps, a splitter
// can land on the outer edge and resize nothing.

interface

uses
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vallenta.FormEditor.Shell.Layout;

// Shows or hides AZone and ASplitter together. AZone must be aligned to one
// edge of its parent; ASplitter takes the same alignment. AZone keeps its size.
procedure ShowZone(AZone: TControl; ASplitter: TSplitter; AVisible: Boolean);

// Aligns APalette to the left edge and AInspector to the right edge for
// psPaletteLeft, the reverse for psInspectorLeft, each splitter on the inner
// edge of its zone. Both zones must share one parent; sizes and visibility are
// kept.
procedure PlaceSideZones(ASides: TPaneSides; APalette: TControl;
  APaletteSplitter: TSplitter; AInspector: TControl;
  AInspectorSplitter: TSplitter);

implementation

// Only the order between ASplitter and AZone matters: the realignment that
// follows moves both to the edge.
procedure PutSplitterInside(AZone: TControl; ASplitter: TSplitter);
begin
  ASplitter.Align := AZone.Align;
  case AZone.Align of
    alLeft:
      ASplitter.Left := AZone.Left + AZone.Width;
    alRight:
      ASplitter.Left := AZone.Left - ASplitter.Width;
    alTop:
      ASplitter.Top := AZone.Top + AZone.Height;
    alBottom:
      ASplitter.Top := AZone.Top - ASplitter.Height;
  end;
end;

procedure ShowZone(AZone: TControl; ASplitter: TSplitter; AVisible: Boolean);
begin
  AZone.Parent.DisableAlign;
  try
    PutSplitterInside(AZone, ASplitter);
    AZone.Visible := AVisible;
    ASplitter.Visible := AVisible;
  finally
    AZone.Parent.EnableAlign;
  end;
end;

procedure PlaceSideZones(ASides: TPaneSides; APalette: TControl;
  APaletteSplitter: TSplitter; AInspector: TControl;
  AInspectorSplitter: TSplitter);
const
  PaletteEdge: array [TPaneSides] of TAlign = (alLeft, alRight);
  InspectorEdge: array [TPaneSides] of TAlign = (alRight, alLeft);
begin
  APalette.Parent.DisableAlign;
  try
    APalette.Align := PaletteEdge[ASides];
    AInspector.Align := InspectorEdge[ASides];
    PutSplitterInside(APalette, APaletteSplitter);
    PutSplitterInside(AInspector, AInspectorSplitter);
  finally
    APalette.Parent.EnableAlign;
  end;
end;

end.
