// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.OrderDialog;

// Covers TOrderDialogForm, the tab order and creation order dialog: the
// description shown in full at every DPI, a layout built at a DPI being the
// 96 DPI layout scaled, a resize stretching the list, the fit into a work
// area, which resizes count as the user's, and the reorder performed by a
// drag: kept on a drop, taken back on a cancel, and refused for an entry of
// another control.
//
// Every case builds the dialog with an explicit DPI and never shows it; the
// drag cases call the list's drag events directly, without mouse input.

interface

uses
  DUnitX.TestFramework;

type
  // Layout at several DPIs, resizing, and reordering by drag.
  [TestFixture]
  TOrderDialogTests = class
  public
    [Test]
    [TestCase('96 DPI', '96')]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    [TestCase('192 DPI', '192')]
    procedure TheDescriptionIsShownInFull(APPI: Integer);
    [Test]
    procedure ADialogLargerThanTheWorkAreaIsFittedIntoIt;
    [Test]
    [TestCase('120 DPI', '120')]
    [TestCase('144 DPI', '144')]
    [TestCase('192 DPI', '192')]
    procedure TheLayoutAtADpiIsTheLayoutAt96Scaled(APPI: Integer);
    [Test]
    procedure AResizeStretchesTheListAndKeepsTheButtonsInTheirCorners;
    [Test]
    procedure OnlyASizingByTheUserCountsAsAResize;
    [Test]
    procedure ADraggedEntryTakesThePlaceOfTheEntryUnderTheMouse;
    [Test]
    procedure ADropKeepsTheNewOrder;
    [Test]
    procedure ACancelledDragPutsTheEntryBack;
    [Test]
    procedure TheMouseLeavingTheListMovesNothing;
    [Test]
    procedure TheLeaveNotificationOfADropOnTheListAcceptsIt;
    [Test]
    procedure ADragFromAnotherControlIsRefused;
  end;

implementation

uses
  Winapi.Windows,
  Winapi.Messages,
  System.Classes,
  System.SysUtils,
  System.Types,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vallenta.FormEditor.Shell.AlignDialogs,
  Vallenta.FormEditor.Shell.DialogScaling;

const
  DialogCaption = 'Tab Order';
  ShortDescription = 'Tab order:';
  LongDescription = 'The order the controls in ' +
    'PanelWithADescriptiveAndRatherLongName are tabbed through:';
  // Names of the listed components, in the order they are passed in.
  ItemNames: array [0 .. 4] of string = ('Item0', 'Item1', 'Item2', 'Item3',
    'Item4');
  // Captions of the buttons beside the list and of the buttons in the
  // bottom-right corner.
  SideButtons: array [0 .. 1] of string = ('Up', 'Down');
  CornerButtons: array [0 .. 1] of string = ('OK', 'Cancel');
  // Largest difference, in pixels, between a scaled distance and the 96 DPI
  // distance times the scale; a distance is a sum of constants, each rounded
  // separately.
  ScaleTolerance = 2;

type
  // The components to list, and a dialog built over them.
  TOrderDialogCase = class
  private
    FOwner: TComponent;
    FDialog: TOrderDialogForm;
  public
    constructor Create(APPI: Integer; const ADescription: string);
    destructor Destroy; override;
    function List: TListBox;
    function Description: TLabel;
    function Button(const ACaption: string): TButton;
    // The listed component names, comma separated, in the dialog's order.
    function OrderText: string;
    // Y of the center of the entry at AIndex, in list client coordinates.
    function EntryY(AIndex: Integer): Integer;
    procedure StartDrag;
    // The Accept value returned by the list's drag-over event.
    function DragOver(ASource: TObject; AY: Integer;
      AState: TDragState = dsDragMove): Boolean;
    procedure EndDrag(ATarget: TObject);
    property Dialog: TOrderDialogForm read FDialog;
  end;

constructor TOrderDialogCase.Create(APPI: Integer; const ADescription: string);
var
  Items: TArray<TComponent>;
  Item: TComponent;
  Name: string;
begin
  inherited Create;
  FOwner := TComponent.Create(nil);
  for Name in ItemNames do
  begin
    Item := TComponent.Create(FOwner);
    Item.Name := Name;
    Items := Items + [Item];
  end;
  FDialog := TOrderDialogForm.CreateNew(nil);
  FDialog.Build(DialogCaption, ADescription, Items, APPI,
    TOrderDialogForm.DefaultClientSize(APPI));
end;

destructor TOrderDialogCase.Destroy;
begin
  FDialog.Free;
  FOwner.Free;
  inherited Destroy;
end;

function TOrderDialogCase.List: TListBox;
var
  I: Integer;
begin
  for I := 0 to FDialog.ControlCount - 1 do
    if FDialog.Controls[I] is TListBox then
      Exit(TListBox(FDialog.Controls[I]));
  raise Exception.Create('the dialog holds no list');
end;

function TOrderDialogCase.Description: TLabel;
var
  I: Integer;
begin
  for I := 0 to FDialog.ControlCount - 1 do
    if FDialog.Controls[I] is TLabel then
      Exit(TLabel(FDialog.Controls[I]));
  raise Exception.Create('the dialog holds no label');
end;

function TOrderDialogCase.Button(const ACaption: string): TButton;
var
  I: Integer;
begin
  for I := 0 to FDialog.ControlCount - 1 do
    if (FDialog.Controls[I] is TButton) and
       (TButton(FDialog.Controls[I]).Caption = ACaption) then
      Exit(TButton(FDialog.Controls[I]));
  raise Exception.CreateFmt('the dialog holds no %s button', [ACaption]);
end;

function TOrderDialogCase.OrderText: string;
var
  Item: TComponent;
begin
  Result := '';
  for Item in FDialog.Order do
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + Item.Name;
  end;
end;

function TOrderDialogCase.EntryY(AIndex: Integer): Integer;
begin
  Result := List.ItemRect(AIndex).CenterPoint.Y;
end;

procedure TOrderDialogCase.StartDrag;
var
  DragObject: TDragObject;
begin
  DragObject := nil;
  List.OnStartDrag(List, DragObject);
end;

function TOrderDialogCase.DragOver(ASource: TObject; AY: Integer;
  AState: TDragState): Boolean;
begin
  Result := False;
  List.OnDragOver(List, ASource, List.ClientWidth div 2, AY, AState, Result);
end;

procedure TOrderDialogCase.EndDrag(ATarget: TObject);
begin
  List.OnEndDrag(List, ATarget, 0, 0);
end;

// The extent of ALabel's caption in its own font, measured with DrawText,
// which the label also draws with; GetTextExtentPoint32 reports a pixel more
// at some font heights.
function TextExtent(ALabel: TLabel): TSize;
var
  Canvas: TControlCanvas;
  Bounds: TRect;
begin
  Canvas := TControlCanvas.Create;
  try
    Canvas.Control := ALabel;
    Canvas.Font := ALabel.Font;
    Bounds := Rect(0, 0, 0, 0);
    DrawText(Canvas.Handle, PChar(ALabel.Caption), -1, Bounds,
      DT_CALCRECT or DT_SINGLELINE);
    Result := TSize.Create(Bounds.Width, Bounds.Height);
  finally
    Canvas.Free;
  end;
end;

function Scaled(AValue, APPI: Integer): Integer;
begin
  Result := MulDiv(AValue, APPI, 96);
end;

procedure AssertScaled(AAt96, AActual, APPI: Integer; const AWhat: string);
begin
  Assert.IsTrue(Abs(AActual - Scaled(AAt96, APPI)) <= ScaleTolerance,
    Format('%s %d, %d expected', [AWhat, AActual, Scaled(AAt96, APPI)]));
end;

function BelowDescription(ACase: TOrderDialogCase; AControl: TControl): Integer;
begin
  Result := AControl.Top - ACase.Description.BoundsRect.Bottom;
end;

{ TOrderDialogTests }

procedure TOrderDialogTests.TheDescriptionIsShownInFull(APPI: Integer);
var
  OrderCase: TOrderDialogCase;
  Note: TLabel;
  Text: TSize;
begin
  OrderCase := TOrderDialogCase.Create(APPI, LongDescription);
  try
    Note := OrderCase.Description;
    Text := TextExtent(Note);
    Assert.IsTrue(Note.Width >= Text.cx, Format(
      'the description is %d pixels wide, its text %d', [Note.Width, Text.cx]));
    Assert.IsTrue(Note.Height >= Text.cy, Format(
      'the description is %d pixels high, its text %d', [Note.Height, Text.cy]));
    Assert.IsTrue(Note.Left + Note.Width <= OrderCase.Dialog.ClientWidth,
      'the description reaches past the client area');
    Assert.IsTrue(OrderCase.List.Top >= Note.Top + Note.Height,
      'the list covers the description');
  finally
    OrderCase.Free;
  end;
end;

// The description needs some 2000 pixels and the work area holds less than
// the default height, so both dimensions exceed it before FitInto.
procedure TOrderDialogTests.ADialogLargerThanTheWorkAreaIsFittedIntoIt;
const
  WorkArea: TRect = (Left: 100; Top: 50; Right: 1100; Bottom: 350);
var
  OrderCase: TOrderDialogCase;
  Cancel: TButton;
begin
  OrderCase := TOrderDialogCase.Create(96, StringOfChar('W', 200));
  try
    Assert.IsTrue(OrderCase.Dialog.Width > WorkArea.Width,
      'the premise: the description widens the dialog past the work area');
    Assert.IsTrue(OrderCase.Dialog.Height > WorkArea.Height,
      'the premise: the dialog is taller than the work area');
    FitInto(OrderCase.Dialog, WorkArea);
    Assert.AreEqual(WorkArea.Width, OrderCase.Dialog.Width, 'dialog width');
    Assert.AreEqual(WorkArea.Height, OrderCase.Dialog.Height, 'dialog height');
    Cancel := OrderCase.Button('Cancel');
    Assert.IsTrue((Cancel.BoundsRect.Right <= OrderCase.Dialog.ClientWidth) and
      (Cancel.BoundsRect.Bottom <= OrderCase.Dialog.ClientHeight),
      'the Cancel button lies outside the fitted client area');
  finally
    OrderCase.Free;
  end;
end;

// The list and the side buttons start below the description, whose height
// follows the font's line height rather than the scale, so their tops are
// compared as distances from the description.
procedure TOrderDialogTests.TheLayoutAtADpiIsTheLayoutAt96Scaled(APPI: Integer);
var
  At96, AtPPI: TOrderDialogCase;
  Caption: string;

  procedure AssertButton(const ACaption: string; AFromDescription: Boolean);
  var
    Small, Large: TButton;
  begin
    Small := At96.Button(ACaption);
    Large := AtPPI.Button(ACaption);
    AssertScaled(Small.Left, Large.Left, APPI, ACaption + ' left');
    AssertScaled(Small.Width, Large.Width, APPI, ACaption + ' width');
    AssertScaled(Small.Height, Large.Height, APPI, ACaption + ' height');
    if AFromDescription then
      AssertScaled(BelowDescription(At96, Small),
        BelowDescription(AtPPI, Large), APPI,
        ACaption + ' distance from the description')
    else
      AssertScaled(Small.Top, Large.Top, APPI, ACaption + ' top');
  end;

begin
  At96 := TOrderDialogCase.Create(96, ShortDescription);
  AtPPI := TOrderDialogCase.Create(APPI, ShortDescription);
  try
    AssertScaled(At96.Dialog.ClientWidth, AtPPI.Dialog.ClientWidth, APPI,
      'client width');
    AssertScaled(At96.Dialog.ClientHeight, AtPPI.Dialog.ClientHeight, APPI,
      'client height');
    AssertScaled(At96.Dialog.Font.Height, AtPPI.Dialog.Font.Height, APPI,
      'font height');
    AssertScaled(At96.List.Left, AtPPI.List.Left, APPI, 'list left');
    AssertScaled(At96.List.Width, AtPPI.List.Width, APPI, 'list width');
    AssertScaled(BelowDescription(At96, At96.List),
      BelowDescription(AtPPI, AtPPI.List), APPI,
      'list distance from the description');
    AssertScaled(At96.List.BoundsRect.Bottom, AtPPI.List.BoundsRect.Bottom, APPI,
      'list bottom');
    for Caption in SideButtons do
      AssertButton(Caption, True);
    for Caption in CornerButtons do
      AssertButton(Caption, False);
    Assert.AreEqual(AtPPI.Dialog.Font.Height, AtPPI.List.Font.Height,
      'the list does not show the dialog font');
    Assert.AreEqual(AtPPI.Dialog.Font.Height, AtPPI.Description.Font.Height,
      'the description does not show the dialog font');
    Assert.AreEqual(AtPPI.Dialog.Font.Height, AtPPI.Button('OK').Font.Height,
      'the OK button does not show the dialog font');
  finally
    AtPPI.Free;
    At96.Free;
  end;
end;

procedure TOrderDialogTests.AResizeStretchesTheListAndKeepsTheButtonsInTheirCorners;
const
  Wider = 120;
  Taller = 80;
var
  OrderCase: TOrderDialogCase;
  List, Up, OK, Cancel: TRect;
  NoteWidth: Integer;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    Assert.AreEqual(Ord(bsSizeable), Ord(OrderCase.Dialog.BorderStyle),
      'the dialog cannot be resized');
    List := OrderCase.List.BoundsRect;
    Up := OrderCase.Button('Up').BoundsRect;
    OK := OrderCase.Button('OK').BoundsRect;
    Cancel := OrderCase.Button('Cancel').BoundsRect;
    NoteWidth := OrderCase.Description.Width;
    OrderCase.Dialog.ClientWidth := OrderCase.Dialog.ClientWidth + Wider;
    OrderCase.Dialog.ClientHeight := OrderCase.Dialog.ClientHeight + Taller;

    Assert.AreEqual(List.Width + Wider, OrderCase.List.Width, 'list width');
    Assert.AreEqual(List.Height + Taller, OrderCase.List.Height, 'list height');
    Assert.AreEqual(List.Left, OrderCase.List.Left, 'list left');
    Assert.AreEqual(List.Top, OrderCase.List.Top, 'list top');
    Assert.AreEqual(NoteWidth + Wider, OrderCase.Description.Width,
      'description width');
    Assert.AreEqual(Up.Left + Wider, OrderCase.Button('Up').Left, 'Up left');
    Assert.AreEqual(Up.Top, OrderCase.Button('Up').Top, 'Up top');
    Assert.AreEqual(OK.Left + Wider, OrderCase.Button('OK').Left, 'OK left');
    Assert.AreEqual(OK.Top + Taller, OrderCase.Button('OK').Top, 'OK top');
    Assert.AreEqual(Cancel.Left + Wider, OrderCase.Button('Cancel').Left,
      'Cancel left');
    Assert.AreEqual(Cancel.Top + Taller, OrderCase.Button('Cancel').Top,
      'Cancel top');
  finally
    OrderCase.Free;
  end;
end;

// WM_SIZING is what a border drag or a keyboard resize sends; a size set in
// code does not send it.
procedure TOrderDialogTests.OnlyASizingByTheUserCountsAsAResize;
var
  OrderCase: TOrderDialogCase;
  Bounds: TRect;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    OrderCase.Dialog.ClientWidth := OrderCase.Dialog.ClientWidth + 50;
    FitInto(OrderCase.Dialog, Rect(0, 0, 400, 300));
    Assert.IsFalse(OrderCase.Dialog.Resized,
      'a size set in code counted as a resize by the user');
    Bounds := OrderCase.Dialog.BoundsRect;
    OrderCase.Dialog.Perform(WM_SIZING, WMSZ_RIGHT, LPARAM(@Bounds));
    Assert.IsTrue(OrderCase.Dialog.Resized,
      'a resize by the user was not recorded');
  finally
    OrderCase.Free;
  end;
end;

procedure TOrderDialogTests.ADraggedEntryTakesThePlaceOfTheEntryUnderTheMouse;
var
  OrderCase: TOrderDialogCase;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    OrderCase.List.ItemIndex := 1;
    OrderCase.StartDrag;
    Assert.IsTrue(OrderCase.DragOver(OrderCase.List, OrderCase.EntryY(3)),
      'the list refused its own entry');
    Assert.AreEqual('Item0,Item2,Item3,Item1,Item4', OrderCase.OrderText,
      'the dragged entry did not take the place under the mouse');
    Assert.AreEqual(3, OrderCase.List.ItemIndex,
      'the dragged entry is no longer selected');
    OrderCase.DragOver(OrderCase.List, OrderCase.EntryY(0));
    Assert.AreEqual('Item1,Item0,Item2,Item3,Item4', OrderCase.OrderText,
      'the dragged entry did not follow the mouse back up');
  finally
    OrderCase.Free;
  end;
end;

procedure TOrderDialogTests.ADropKeepsTheNewOrder;
var
  OrderCase: TOrderDialogCase;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    OrderCase.List.ItemIndex := 0;
    OrderCase.StartDrag;
    OrderCase.DragOver(OrderCase.List, OrderCase.List.ClientHeight - 1);
    OrderCase.EndDrag(OrderCase.List);
    Assert.AreEqual('Item1,Item2,Item3,Item4,Item0', OrderCase.OrderText,
      'a drop below the last entry did not make the entry the last');
  finally
    OrderCase.Free;
  end;
end;

procedure TOrderDialogTests.ACancelledDragPutsTheEntryBack;
var
  OrderCase: TOrderDialogCase;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    OrderCase.List.ItemIndex := 1;
    OrderCase.StartDrag;
    OrderCase.DragOver(OrderCase.List, OrderCase.EntryY(4));
    OrderCase.EndDrag(nil);
    Assert.AreEqual('Item0,Item1,Item2,Item3,Item4', OrderCase.OrderText,
      'a cancelled drag kept its order');
    Assert.AreEqual(1, OrderCase.List.ItemIndex,
      'the entry put back is not selected');
  finally
    OrderCase.Free;
  end;
end;

procedure TOrderDialogTests.TheMouseLeavingTheListMovesNothing;
var
  OrderCase: TOrderDialogCase;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    OrderCase.List.ItemIndex := 2;
    OrderCase.StartDrag;
    OrderCase.DragOver(OrderCase.List, -10, dsDragLeave);
    Assert.AreEqual('Item0,Item1,Item2,Item3,Item4', OrderCase.OrderText,
      'the mouse leaving the list above it moved the entry');
  finally
    OrderCase.Free;
  end;
end;

// A drop is accepted only when the list answers the leave notification sent
// at the drop point with Accept set.
procedure TOrderDialogTests.TheLeaveNotificationOfADropOnTheListAcceptsIt;
var
  OrderCase: TOrderDialogCase;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  try
    OrderCase.List.ItemIndex := 1;
    OrderCase.StartDrag;
    OrderCase.DragOver(OrderCase.List, OrderCase.EntryY(3));
    Assert.IsTrue(OrderCase.DragOver(OrderCase.List, OrderCase.EntryY(3),
      dsDragLeave), 'the list refused the drop of its own entry');
    Assert.AreEqual('Item0,Item2,Item3,Item1,Item4', OrderCase.OrderText,
      'the leave notification moved the entry');
  finally
    OrderCase.Free;
  end;
end;

procedure TOrderDialogTests.ADragFromAnotherControlIsRefused;
var
  OrderCase: TOrderDialogCase;
  Other: TObject;
begin
  OrderCase := TOrderDialogCase.Create(96, ShortDescription);
  Other := TObject.Create;
  try
    OrderCase.List.ItemIndex := 1;
    Assert.IsFalse(OrderCase.DragOver(Other, OrderCase.EntryY(3)),
      'the list accepted a drag it did not start');
    Assert.AreEqual('Item0,Item1,Item2,Item3,Item4', OrderCase.OrderText,
      'a refused drag moved an entry');
  finally
    Other.Free;
    OrderCase.Free;
  end;
end;

end.
