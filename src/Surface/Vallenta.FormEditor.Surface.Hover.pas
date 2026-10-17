// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Surface.Hover;

// Hover feedback on a design surface: an outline around the component under
// the mouse, shown at once, and a hint naming it, timed by the application's
// hint pauses. The designer decides which component that is and whether it is
// outlined; this unit shows the result. Main thread only.
//
// A target is compared and never dereferenced: its text and outline are taken
// when it is tracked, so a component freed while hovered is not read
// afterwards. The outline strips sit in their parent's tab list like the rest
// of the chrome and have to be sunk before the document is streamed.

interface

uses
  System.Classes,
  System.Types,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vallenta.FormEditor.Surface.Handles;

type
  // Stage of the hint for the current target.
  THoverHintStage = (
    hsNone,     // no hint armed; the next Track arms one
    hsPending,  // the pause before the hint is running
    hsShown,    // the hint is shown and its hide pause is running
    hsExpired); // the hide pause has passed; only a new target shows another

  // Outline and hint for the component under the mouse on one design surface.
  THoverFeedback = class
  private
    FOutline: TDragFrame;
    FHint: THintWindow;
    FTimer: TTimer;
    FTarget: TComponent;
    FText: string;
    FStage: THoverHintStage;
    function GetChrome: TWinControl;
    procedure SetChrome(AValue: TWinControl);
    function GetOutlineIn: TWinControl;
    function GetOutlineRect: TRect;
    procedure Wait(AMilliseconds: Integer);
    procedure TimerFired(Sender: TObject);
    procedure ShowHint;
    procedure HideHint;
  protected
    // True when a hint may be shown now: Application.ShowHint is set and a
    // window of this process is active, as for the application's own hints.
    function HintAllowed: Boolean; virtual;
    // Shows a pending hint or hides a shown one; the timer calls it once its
    // pause has passed.
    procedure Elapse;
    // Pause awaited by the timer, in milliseconds; 0 while it is stopped.
    function Pause: Cardinal;
  public
    constructor Create;
    destructor Destroy; override;
    // Makes ATarget the component under the mouse, named by AText. The
    // outline moves to ABounds, given in AParent's client coordinates, and is
    // hidden for a nil AParent. A new target restarts the hint, after
    // HintShortPause while one is shown and after HintPause otherwise; the
    // same target keeps its stage. A nil ATarget clears.
    procedure Track(ATarget: TComponent; const AText: string;
      AParent: TWinControl; const ABounds: TRect);
    // Hides the outline and the hint and forgets the target, so the next
    // Track of the same component starts the hint pause again.
    procedure Clear;
    // Moves the outline strips to the end of their parent's tab list, so
    // streaming does not count them in sibling TabOrder values.
    procedure SinkInTabOrder;
    // Parent window for the outline strips, normally the document's host
    // window; nil parents them to the AParent passed to Track.
    property Chrome: TWinControl read GetChrome write SetChrome;
    // The component last tracked; nil after Clear.
    property Target: TComponent read FTarget;
    // Hint text of the target.
    property Text: string read FText;
    // Stage of the target's hint.
    property Stage: THoverHintStage read FStage;
    // Control the outline is given in; nil while no outline is shown.
    property OutlineIn: TWinControl read GetOutlineIn;
    // Outline rectangle in OutlineIn's client coordinates; empty while no
    // outline is shown.
    property OutlineRect: TRect read GetOutlineRect;
  end;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Math,
  Vcl.Forms;

// Height in pixels of a cursor shown at APPI. Metrics for a given DPI are
// reported from Windows 10 1607 (build 14393) on; before it, only for the
// system DPI.
function CursorHeight(APPI: Integer): Integer;
begin
  if TOSVersion.Check(10) and (TOSVersion.Build >= 14393) then
    Result := GetSystemMetricsForDpi(SM_CYCURSOR, APPI)
  else
    Result := GetSystemMetrics(SM_CYCURSOR);
end;

{ THoverFeedback }

constructor THoverFeedback.Create;
begin
  inherited Create;
  FOutline := TDragFrame.Create(HoverColor, HoverThickness);
  FTimer := TTimer.Create(nil);
  FTimer.Enabled := False;
  FTimer.OnTimer := TimerFired;
end;

destructor THoverFeedback.Destroy;
begin
  FTimer.Free;
  FHint.Free;
  FOutline.Free;
  inherited Destroy;
end;

function THoverFeedback.GetChrome: TWinControl;
begin
  Result := FOutline.Chrome;
end;

procedure THoverFeedback.SetChrome(AValue: TWinControl);
begin
  FOutline.Chrome := AValue;
end;

function THoverFeedback.GetOutlineIn: TWinControl;
begin
  Result := FOutline.ShownIn;
end;

function THoverFeedback.GetOutlineRect: TRect;
begin
  Result := FOutline.ShownRect;
end;

procedure THoverFeedback.Wait(AMilliseconds: Integer);
begin
  FTimer.Enabled := False;
  // A TTimer with an interval of 0 never fires.
  FTimer.Interval := Max(AMilliseconds, 1);
  FTimer.Enabled := True;
end;

procedure THoverFeedback.Track(ATarget: TComponent; const AText: string;
  AParent: TWinControl; const ABounds: TRect);
begin
  if ATarget = nil then
  begin
    Clear;
    Exit;
  end;
  if AParent <> nil then
    FOutline.ShowRect(AParent, ABounds)
  else if FOutline.ShownIn <> nil then
    FOutline.Hide;
  FText := AText;
  if (ATarget = FTarget) and (FStage <> hsNone) then
    Exit;
  FTarget := ATarget;
  if FStage = hsShown then
  begin
    HideHint;
    Wait(Application.HintShortPause);
  end
  else
    Wait(Application.HintPause);
  FStage := hsPending;
end;

procedure THoverFeedback.TimerFired(Sender: TObject);
begin
  Elapse;
end;

procedure THoverFeedback.Elapse;
begin
  FTimer.Enabled := False;
  case FStage of
    hsPending:
      ShowHint;
    hsShown:
      begin
        HideHint;
        FStage := hsExpired;
      end;
  end;
end;

function THoverFeedback.Pause: Cardinal;
begin
  if FTimer.Enabled then
    Result := FTimer.Interval
  else
    Result := 0;
end;

function THoverFeedback.HintAllowed: Boolean;
begin
  Result := Application.ShowHint and (GetActiveWindow <> 0);
end;

// A hint that is not allowed now, or finds no cursor position, as on a locked
// desktop, leaves the stage at hsNone, so the next Track arms it again. The
// hint's top edge lies one cursor height below the hot spot, at the cursor
// height reported for the DPI of the cursor's monitor, and the hint is at
// most as wide as that monitor's work area.
procedure THoverFeedback.ShowHint;
var
  Spot: TPoint;
  Monitor: TMonitor;
  Area: TRect;
begin
  if not HintAllowed or not GetCursorPos(Spot) then
  begin
    FStage := hsNone;
    Exit;
  end;
  if FHint = nil then
    FHint := HintWindowClass.Create(nil);
  Monitor := Screen.MonitorFromPoint(Spot);
  FHint.Color := Application.HintColor;
  Area := FHint.CalcHintRect(Monitor.WorkareaRect.Width, FText, nil);
  Area.SetLocation(Spot.X, Spot.Y + CursorHeight(Monitor.PixelsPerInch));
  FHint.ActivateHint(Area, FText);
  FStage := hsShown;
  Wait(Application.HintHidePause);
end;

procedure THoverFeedback.HideHint;
begin
  if FHint <> nil then
    FHint.ReleaseHandle;
end;

procedure THoverFeedback.Clear;
begin
  FTimer.Enabled := False;
  HideHint;
  if FOutline.ShownIn <> nil then
    FOutline.Hide;
  FTarget := nil;
  FStage := hsNone;
end;

procedure THoverFeedback.SinkInTabOrder;
begin
  FOutline.SinkInTabOrder;
end;

end.
