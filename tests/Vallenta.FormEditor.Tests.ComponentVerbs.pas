// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.ComponentVerbs;

// The context-menu verbs of a hosted component editor, run through
// TFormDesigner.RunComponentVerb as the surface menu runs them. The dataset
// classes come from the installed design packages, so a run without them
// fails on the missing class rather than on the verb. Unless a case installs
// a window bounds provider, no document window is in front and the design
// environment answers its own work-area rectangle.

interface

uses
  DUnitX.TestFramework;

type
  // The Fields Editor verb of a dataset opens the fields editor window inside
  // the work area of a monitor, over the design surface of the window in
  // front when there is one.
  [TestFixture]
  TComponentVerbTests = class
  public
    [Test]
    procedure TheFieldsEditorOfAnADOQueryOpensOnScreen;
    [Test]
    procedure TheFieldsEditorOfASQLQueryOpensOnScreen;
    [Test]
    procedure TheFieldsEditorOpensOverTheDesignSurfaceOfTheFrontWindow;
    [Test]
    procedure TheFieldsEditorOpensOnScreenForAWindowAboveThePrimaryMonitor;
  end;

implementation

uses
  System.Types,
  System.Classes,
  System.SysUtils,
  System.StrUtils,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.Menus,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.DesignTime.Environment,
  Vallenta.FormEditor.Packages.Host,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // Captions of the dataset editor's Fields Editor verb, English and German
  // IDE resources, hotkey markers stripped.
  FieldsEditorCaptions: array[0..1] of string =
    ('Fields Editor...', 'Feld-Editor...');
  // Height of the stand-in window's menu and toolbar strip, in pixels.
  StripHeight = 60;
  // Distance of a window on a monitor above the primary one from the top of
  // the primary work area, in pixels.
  HeightAbove = 1000;

type
  // Stand-in for a document window filling the primary work area: a strip
  // along the top for the menu and toolbars, the design surface below it.
  // Never shown; its window handle is allocated so that screen coordinates
  // are real.
  TFrontWindow = class
  private
    FForm: TForm;
    FSurface: TScrollBox;
  public
    constructor Create;
    destructor Destroy; override;
    // Window bounds provider answering WindowHeader of this window.
    function Header(out ABounds: TRect): Boolean;
    // Screen rectangle of the design surface's client area.
    function SurfaceRect: TRect;
  end;

  // Window bounds provider answering a fixed rectangle.
  TFixedHeader = class
  private
    FBounds: TRect;
  public
    constructor Create(const ABounds: TRect);
    function Header(out ABounds: TRect): Boolean;
  end;

constructor TFixedHeader.Create(const ABounds: TRect);
begin
  inherited Create;
  FBounds := ABounds;
end;

function TFixedHeader.Header(out ABounds: TRect): Boolean;
begin
  ABounds := FBounds;
  Result := True;
end;

constructor TFrontWindow.Create;
var
  Strip: TPanel;
begin
  inherited Create;
  FForm := TForm.CreateNew(nil);
  // Any default placement would replace the bounds when the handle is made.
  FForm.Position := poDesigned;
  FForm.BoundsRect := Screen.PrimaryMonitor.WorkareaRect;
  Strip := TPanel.Create(FForm);
  Strip.Parent := FForm;
  Strip.Align := alTop;
  Strip.Height := StripHeight;
  FSurface := TScrollBox.Create(FForm);
  FSurface.Parent := FForm;
  FSurface.Align := alClient;
  FForm.HandleNeeded;
end;

destructor TFrontWindow.Destroy;
begin
  FForm.Free;
  inherited Destroy;
end;

function TFrontWindow.Header(out ABounds: TRect): Boolean;
begin
  ABounds := WindowHeader(FForm, FSurface);
  Result := True;
end;

function TFrontWindow.SurfaceRect: TRect;
begin
  Result := TRect.Create(FSurface.ClientToScreen(TPoint.Zero),
    FSurface.ClientWidth, FSurface.ClientHeight);
end;

function FieldsEditorVerb(const AVerbs: TArray<string>): Integer;
var
  I: Integer;
begin
  for I := 0 to High(AVerbs) do
    if MatchText(StripHotkey(AVerbs[I]), FieldsEditorCaptions) then
      Exit(I);
  Result := -1;
end;

function VisibleForms: TArray<TCustomForm>;
var
  I: Integer;
begin
  Result := [];
  for I := 0 to Screen.CustomFormCount - 1 do
    if Screen.CustomForms[I].Visible then
      Result := Result + [Screen.CustomForms[I]];
end;

function Contains(const AForms: TArray<TCustomForm>;
  AForm: TCustomForm): Boolean;
var
  Present: TCustomForm;
begin
  for Present in AForms do
    if Present = AForm then
      Exit(True);
  Result := False;
end;

function RectText(const ARect: TRect): string;
begin
  Result := Format('(%d,%d)-(%d,%d)',
    [ARect.Left, ARect.Top, ARect.Right, ARect.Bottom]);
end;

function LogText(ALog: TDesignLog): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to ALog.Count - 1 do
    Result := Result + sLineBreak + '  ' + FormatLogLine(ALog[I]);
end;

// Places one instance of AClassName on a new form, runs its Fields Editor verb,
// asserts that exactly one window opens, and returns that window's bounds
// after freeing it.
function FieldsEditorBounds(const AClassName: string): TRect;
var
  ComponentClass: TPersistentClass;
  Log: TDesignLog;
  Document: TDesignDocument;
  Designer: TFormDesigner;
  DataSet: TComponent;
  Verbs: TArray<string>;
  Verb: Integer;
  Before, Opened: TArray<TCustomForm>;
  Form: TCustomForm;
begin
  BeginDesignerSession;
  ComponentClass := GetClass(AClassName);
  Assert.IsNotNull(ComponentClass, Format('%s is not registered - the run ' +
    'did not load its design package', [AClassName]));
  Opened := [];
  Log := TDesignLog.Create;
  // ReportInto(nil) must run before Log.Free: the package host writes the
  // IDE service requests of the verb into it.
  ReportInto(Log);
  Document := CreateDesignDocument(drForm);
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  try
    DataSet := TComponentClass(ComponentClass).Create(Document.Root);
    DataSet.Name := 'DataSet1';
    Designer.SelectComponent(DataSet);
    Verbs := Designer.ComponentVerbs;
    Verb := FieldsEditorVerb(Verbs);
    Assert.IsTrue(Verb >= 0, Format('%s offers no Fields Editor verb; its ' +
      'verbs: [%s]', [AClassName, string.Join(', ', Verbs)]));
    Before := VisibleForms;
    Designer.RunComponentVerb(Verb);
    Application.ProcessMessages;
    for Form in VisibleForms do
      if not Contains(Before, Form) then
        Opened := Opened + [Form];
    Assert.AreEqual(1, Length(Opened), Format('verb %d (%s) of %s opened %d ' +
      'window(s); log:%s', [Verb, Verbs[Verb], AClassName, Length(Opened),
      LogText(Log)]));
    Result := Opened[0].BoundsRect;
  finally
    for Form in Opened do
      Form.Free;
    Designer.Free;
    FreeDesignDocument(Document);
    ReportInto(nil);
    Log.Free;
  end;
end;

// Asserts that the Fields Editor of AClassName opens inside the work area of
// its nearest monitor.
procedure AssertFieldsEditorOnScreen(const AClassName: string);
var
  Window, WorkArea: TRect;
begin
  Window := FieldsEditorBounds(AClassName);
  WorkArea := Screen.MonitorFromRect(Window, mdNearest).WorkareaRect;
  Assert.IsTrue(WorkArea.Contains(Window), Format('the Fields Editor of %s ' +
    'lies at %s, outside the work area %s', [AClassName, RectText(Window),
    RectText(WorkArea)]));
end;

{ TComponentVerbTests }

procedure TComponentVerbTests.TheFieldsEditorOfAnADOQueryOpensOnScreen;
begin
  AssertFieldsEditorOnScreen('TADOQuery');
end;

procedure TComponentVerbTests.TheFieldsEditorOfASQLQueryOpensOnScreen;
begin
  AssertFieldsEditorOnScreen('TSQLQuery');
end;

procedure TComponentVerbTests.TheFieldsEditorOpensOverTheDesignSurfaceOfTheFrontWindow;
var
  Front: TFrontWindow;
  Window, Surface: TRect;
begin
  BeginDesignerSession;
  Front := TFrontWindow.Create;
  UseWindowBounds(Front.Header);
  try
    Window := FieldsEditorBounds('TADOQuery');
    Surface := Front.SurfaceRect;
  finally
    UseWindowBounds(nil);
    Front.Free;
  end;
  Assert.IsTrue(Surface.Contains(Window.TopLeft), Format('the Fields Editor ' +
    'opens at %s, outside the design surface %s of the window in front',
    [RectText(Window), RectText(Surface)]));
end;

// The window in front sits on a monitor above the primary one, which a design
// window placed directly below its strip would miss.
procedure TComponentVerbTests.TheFieldsEditorOpensOnScreenForAWindowAboveThePrimaryMonitor;
var
  WorkArea: TRect;
  Above: TFixedHeader;
begin
  BeginDesignerSession;
  WorkArea := Screen.WorkAreaRect;
  Above := TFixedHeader.Create(TRect.Create(WorkArea.Left,
    WorkArea.Top - HeightAbove, WorkArea.Right,
    WorkArea.Top - HeightAbove + StripHeight));
  UseWindowBounds(Above.Header);
  try
    AssertFieldsEditorOnScreen('TADOQuery');
  finally
    UseWindowBounds(nil);
    Above.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TComponentVerbTests);

end.
