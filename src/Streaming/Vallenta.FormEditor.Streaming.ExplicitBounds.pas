// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Streaming.ExplicitBounds;

// The explicit bounds of a control, written to a form file as ExplicitLeft,
// ExplicitTop, ExplicitWidth and ExplicitHeight: kept through the size and
// move messages a window sends while it is created or recreated, and left out
// of a form text on request. Main thread only.
//
// The VCL takes every WM_SIZE and WM_MOVE outside an alignment as new explicit
// bounds, and a window sends both each time it is created or recreated, so
// putting the values back once after a load does not survive the next window.

interface

uses
  System.Classes;

// Keeps the explicit bounds of AComponent, when it is a windowed control,
// through every size and move message of its window that leaves its bounds as
// they are. Called once per control, before it has a window; any other
// component is left as it is.
procedure KeepExplicitBounds(AComponent: TComponent);

// AText, a form in text form, without its ExplicitLeft, ExplicitTop,
// ExplicitWidth and ExplicitHeight lines, in every block. An "inherited" block
// left with neither a property nor a nested block goes as a whole, as the
// filer writes none; one carrying a "[index]" position stays. Raises
// EDfmScanError on text the span scanner cannot follow.
function OmitExplicitBounds(const AText: string): string;

implementation

uses
  Winapi.Messages,
  System.SysUtils,
  System.Types,
  System.StrUtils,
  System.Generics.Defaults,
  System.Generics.Collections,
  Vcl.Controls,
  Vallenta.FormEditor.Streaming.TextSpans;

const
  // The property names the VCL writes the explicit bounds under.
  ExplicitBoundsNames: array [0 .. 3] of string = ('ExplicitLeft',
    'ExplicitTop', 'ExplicitWidth', 'ExplicitHeight');

type
  // Access to the protected UpdateBounds and UpdateExplicitBounds.
  TWinControlAccess = class(TWinControl);

  // The window procedure KeepExplicitBounds puts in front of one control. Owned
  // by nobody, because a frame instance writes the components it owns into the
  // form file; it frees itself when the control is freed. A window procedure
  // put in front of it later must not outlive the control.
  TExplicitBoundsGuard = class(TComponent)
  private
    FControl: TWinControl;
    FDefault: TWndMethod;
    // The bounds the control held when the WM_WINDOWPOSCHANGED being
    // processed arrived; read only while FInPositionChange is set.
    FBoundsBefore: TRect;
    FInPositionChange: Boolean;
    procedure Filter(var Message: TMessage);
    procedure PositionChanged(var Message: TMessage);
    procedure SizedOrMoved(var Message: TMessage);
  protected
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;
  public
    constructor Create(AControl: TWinControl); reintroduce;
  end;

constructor TExplicitBoundsGuard.Create(AControl: TWinControl);
begin
  inherited Create(nil);
  FControl := AControl;
  FDefault := AControl.WindowProc;
  AControl.WindowProc := Filter;
  AControl.FreeNotification(Self);
end;

// A message sent inside an alignment runs as it is: the VCL keeps the explicit
// bounds there already.
procedure TExplicitBoundsGuard.Filter(var Message: TMessage);
begin
  if not FControl.HandleAllocated or (csAligning in FControl.ControlState) then
    FDefault(Message)
  else
    case Message.Msg of
      WM_WINDOWPOSCHANGED:
        PositionChanged(Message);
      WM_SIZE, WM_MOVE:
        SizedOrMoved(Message);
    else
      FDefault(Message);
    end;
end;

// The VCL copies the new window rectangle into the bounds while it processes
// WM_WINDOWPOSCHANGED, before that message sends WM_SIZE and WM_MOVE, so those
// two are measured against the bounds held when it arrived.
procedure TExplicitBoundsGuard.PositionChanged(var Message: TMessage);
var
  OuterBounds: TRect;
  OuterInChange: Boolean;
begin
  OuterBounds := FBoundsBefore;
  OuterInChange := FInPositionChange;
  FBoundsBefore := FControl.BoundsRect;
  FInPositionChange := True;
  try
    FDefault(Message);
  finally
    FBoundsBefore := OuterBounds;
    FInPositionChange := OuterInChange;
  end;
end;

// A message leaving the control at the bounds it held runs inside csAligning,
// which the VCL reads as "not an explicit change"; bounds the control gives
// itself while it runs, as an auto-sizing control does, are taken as explicit
// afterwards. One that moved or sized the window runs unguarded and sets the
// new bounds as the explicit bounds.
procedure TExplicitBoundsGuard.SizedOrMoved(var Message: TMessage);
var
  Before: TRect;
begin
  if FInPositionChange then
    Before := FBoundsBefore
  else
    Before := FControl.BoundsRect;
  TWinControlAccess(FControl).UpdateBounds;
  if FControl.BoundsRect <> Before then
  begin
    FDefault(Message);
    Exit;
  end;
  FControl.ControlState := FControl.ControlState + [csAligning];
  try
    FDefault(Message);
  finally
    FControl.ControlState := FControl.ControlState - [csAligning];
  end;
  if FControl.BoundsRect <> Before then
    TWinControlAccess(FControl).UpdateExplicitBounds;
end;

// The control sends this from its destructor once its window is gone. The
// default window procedure goes back first: the control is still notified of
// its removal from its owner after this guard is freed.
procedure TExplicitBoundsGuard.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation <> opRemove) or (AComponent <> FControl) then
    Exit;
  if TMethod(FControl.WindowProc).Data = Self then
    FControl.WindowProc := FDefault;
  Free;
end;

procedure KeepExplicitBounds(AComponent: TComponent);
begin
  if AComponent is TWinControl then
    TExplicitBoundsGuard.Create(TWinControl(AComponent));
end;

// True when the block header carries a "[index]" position after its class.
function HasPosition(ABlock: TDfmBlock; const AText: string): Boolean;
var
  I: Integer;
begin
  I := ABlock.ClassSpan.Stop;
  while (I <= Length(AText)) and (AText[I] = ' ') do
    Inc(I);
  Result := (I <= Length(AText)) and (AText[I] = '[');
end;

// Adds to ASpans what leaving out the explicit bounds removes from ABlock:
// the whole block when that leaves it an "inherited" block the filer would not
// write, its explicit bounds lines and those of its nested blocks otherwise.
// True when the whole block was added.
function CollectExplicitBounds(ABlock: TDfmBlock; const AText: string;
  var ASpans: TArray<TDfmSpan>): Boolean;
var
  Inner: TArray<TDfmSpan>;
  Child: TDfmBlock;
  Emptied: Boolean;
  I: Integer;
begin
  Inner := nil;
  Emptied := True;
  for I := 0 to ABlock.PropertyCount - 1 do
    if MatchText(ABlock.Properties[I].Name, ExplicitBoundsNames) then
      Inner := Inner + [ABlock.Properties[I].Span]
    else
      Emptied := False;
  for Child in ABlock.Children do
    if not CollectExplicitBounds(Child, AText, Inner) then
      Emptied := False;
  Result := Emptied and (Length(Inner) > 0) and (ABlock.Parent <> nil) and
    SameText(ABlock.Keyword, 'inherited') and not HasPosition(ABlock, AText);
  if Result then
    ASpans := ASpans + [ABlock.Span]
  else
    ASpans := ASpans + Inner;
end;

function OmitExplicitBounds(const AText: string): string;
var
  Document: TDfmDocument;
  Spans: TArray<TDfmSpan>;
  Span: TDfmSpan;
  Kept: TStringBuilder;
  Next: Integer;
begin
  Spans := nil;
  Document := TDfmDocument.Create(AText);
  try
    CollectExplicitBounds(Document.Root, AText, Spans);
  finally
    Document.Free;
  end;
  TArray.Sort<TDfmSpan>(Spans, TComparer<TDfmSpan>.Construct(
    function(const ALeft, ARight: TDfmSpan): Integer
    begin
      Result := ALeft.Start - ARight.Start;
    end));
  Kept := TStringBuilder.Create(Length(AText));
  try
    Next := 1;
    for Span in Spans do
    begin
      Kept.Append(AText, Next - 1, Span.Start - Next);
      Next := Span.Stop;
    end;
    Kept.Append(AText, Next - 1, Length(AText) - Next + 1);
    Result := Kept.ToString;
  finally
    Kept.Free;
  end;
end;

end.
