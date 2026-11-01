// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.ExplicitBounds;

// The explicit bounds of a control, its ExplicitLeft, ExplicitTop,
// ExplicitWidth and ExplicitHeight lines: kept through the windows created
// after a load, a paste or a placement, and left out by the save option of
// GitHub issue #19, together with the store that option is kept in.
//
// A document case starts the process-wide designer session and builds a
// TExplicitSession over a fixture. The session's file name is a temp path, so
// Save never writes over the fixture. Only one case saves through
// TFormDesigner.Save, which shows a modal dialog when the write fails; the
// others call the save pipeline directly. The store cases write under a Tests
// subkey of the settings root and delete it in Setup and TearDown.

interface

uses
  DUnitX.TestFramework;

type
  // Explicit bounds through recreated windows, a resize from outside, a paste,
  // a palette placement and a package's own creation, and the save option
  // over a form, a frame instance and an inherited form.
  [TestFixture]
  TExplicitBoundsTests = class
  public
    [Test]
    procedure ARecreatedWindowKeepsTheExplicitBoundsOfTheFile;
    [Test]
    procedure AWindowResizedFromOutsideTakesItsNewSizeAsExplicit;
    [Test]
    procedure APastedControlKeepsItsExplicitHeight;
    [Test]
    procedure APlacedControlKeepsItsExplicitHeight;
    [Test]
    procedure AControlAPackageCreatesKeepsItsExplicitHeight;
    [Test]
    [TestCase('explicit_bounds', 'explicit_bounds.dfm')]
    [TestCase('frame_host', 'frame_host.dfm')]
    [TestCase('vfi_grand', 'vfi_grand.dfm')]
    procedure TheOptionLeavesOutEveryExplicitLineAndNothingElse(
      const AFixture: string);
    // The filer writes no "inherited" block without a property or a nested
    // block in it, and the option leaves out none it would have written.
    [Test]
    procedure AnInheritedBlockLeftEmptyIsLeftOutWhole;
    [Test]
    procedure SaveWritesUnderTheOptionsTheDesignerHolds;
    [Test]
    procedure TheRecoveryCopyWritesThemUnderTheOption;
  end;

  // TSaveOptionsStore: nothing stored, and an option read back through a new
  // store after it was set and after it was cleared.
  [TestFixture]
  TSaveOptionsStoreTests = class
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure AStoreWithNothingInItHoldsNoOption;
    [Test]
    procedure AStoredOptionIsReadBack;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.SysUtils,
  System.StrUtils,
  System.IOUtils,
  System.Win.Registry,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DesignIntf,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Core.Settings,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Streaming.Saver,
  Vallenta.FormEditor.Streaming.ExplicitBounds,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Palette.Model,
  Vallenta.FormEditor.Shell.SaveSettings,
  Vallenta.FormEditor.Tests.Environment;

const
  // explicit_bounds.dfm: NotesMemo sits in BodyPanel, 327 pixels high and
  // anchored to its bottom, with an explicit height of 212.
  Fixture = 'explicit_bounds.dfm';
  MemoHeight = 327;
  MemoExplicitHeight = 212;
  // Pixels the root grows by to stretch a bottom-anchored control.
  Growth = 40;
  // Height a resize from outside gives NotesMemo's window.
  OutsideHeight = 300;
  // Subkey below the settings root used by the store cases only.
  TestKey = 'Tests\Save';

type
  // One fixture loaded into a designer whose file is a temp path.
  TExplicitSession = class
  private
    FLog: TDesignLog;
    FFixture: string;
    FTarget: string;
    FCopy: string;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
  public
    constructor Create(const AFixture: string);
    destructor Destroy; override;
    // The control of that name; raises when the document holds none.
    function Control(const AName: string): TControl;
    // Saves through the save pipeline under AOptions and returns the path
    // written to.
    function SavedWith(AOptions: TSaveOptions): string;
    // Saves through TFormDesigner.Save under AOptions and returns the path
    // written to.
    function Saved(AOptions: TSaveOptions): string;
    // Writes through WriteTo, the call the recovery journal makes, and
    // returns the path written to.
    function Written: string;
    // Anchors AControl to the top and bottom of its parent and grows the root
    // by Growth pixels, which stretches AControl past its explicit height.
    procedure Stretch(AControl: TControl);
    property Designer: TFormDesigner read FDesigner;
    // Full path of the fixture the session loaded.
    property Fixture: string read FFixture;
  end;

constructor TExplicitSession.Create(const AFixture: string);
var
  Loader: TFormLoader;
begin
  inherited Create;
  FFixture := FixtureFile(AFixture);
  FTarget := TPath.Combine(TPath.GetTempPath, 'vsfe_explicit_' + AFixture);
  FCopy := TPath.Combine(TPath.GetTempPath, 'vsfe_explicit_copy_' + AFixture);
  FLog := TDesignLog.Create;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.Prepare(FFixture);
    FDocument := CreateDesignDocument(Loader.RootKind);
    FDesigner := TFormDesigner.Create(FDocument.HostForm, FDocument.Root, FLog);
    Loader.StreamInto(FDocument.Root);
    FDesigner.AttachLoaded(FTarget, Loader.ExtractEventMap,
      Loader.ExtractPreserved, Loader.ExtractFrames, Loader.ExtractAncestor,
      Loader.LoadedState);
    FDesigner.ShowPlaceholders;
  finally
    Loader.Free;
  end;
end;

destructor TExplicitSession.Destroy;
begin
  // Freed before the document: the preserved placeholders are parented into
  // the document and would be freed a second time if it went first.
  FreeAndNil(FDesigner);
  FreeDesignDocument(FDocument);
  FLog.Free;
  DeleteFile(FTarget);
  DeleteFile(FCopy);
  inherited Destroy;
end;

function TExplicitSession.Control(const AName: string): TControl;
begin
  Result := FDesigner.ComponentNamed(AName) as TControl;
  if Result = nil then
    raise Exception.CreateFmt('the document holds no control named %s',
      [AName]);
end;

function TExplicitSession.SavedWith(AOptions: TSaveOptions): string;
begin
  SaveDesignedForm(FDocument.Root, FDesigner.EventMap, FDesigner.LoadedState,
    FDesigner.Frames, FDesigner.Preserved, FDesigner.Ancestor.Root, FTarget,
    AOptions);
  Result := FTarget;
end;

function TExplicitSession.Saved(AOptions: TSaveOptions): string;
begin
  FDesigner.SaveOptions := AOptions;
  if not FDesigner.Save then
    raise Exception.Create('the designer refused the save');
  Result := FTarget;
end;

function TExplicitSession.Written: string;
begin
  FDesigner.WriteTo(FCopy);
  Result := FCopy;
end;

procedure TExplicitSession.Stretch(AControl: TControl);
var
  Root: TCustomForm;
begin
  AControl.Anchors := [akLeft, akTop, akBottom];
  Root := FDocument.Root as TCustomForm;
  Root.ClientHeight := Root.ClientHeight + Growth;
end;

// AFile without its ExplicitLeft, ExplicitTop, ExplicitWidth and
// ExplicitHeight lines, written to a temp file whose path is returned.
function WithoutExplicitLines(const AFile: string): string;
var
  Lines: TStringList;
  Name: string;
  I: Integer;
begin
  Result := TPath.Combine(TPath.GetTempPath,
    'vsfe_explicit_expected_' + TPath.GetFileName(AFile));
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(AFile);
    for I := Lines.Count - 1 downto 0 do
    begin
      Name := Trim(Copy(Lines[I], 1, Pos('=', Lines[I]) - 1));
      if MatchText(Name, ['ExplicitLeft', 'ExplicitTop', 'ExplicitWidth',
        'ExplicitHeight']) then
        Lines.Delete(I);
    end;
    // Saved in the encoding LoadFromFile detected, a byte order mark with it.
    Lines.SaveToFile(Result);
  finally
    Lines.Free;
  end;
end;

// The memo of the root other than AExcept; nil when there is none.
function OtherMemo(ARoot: TComponent; AExcept: TComponent): TMemo;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to ARoot.ComponentCount - 1 do
    if (ARoot.Components[I] is TMemo) and (ARoot.Components[I] <> AExcept) then
      Exit(TMemo(ARoot.Components[I]));
end;

{ TExplicitBoundsTests }

procedure TExplicitBoundsTests.ARecreatedWindowKeepsTheExplicitBoundsOfTheFile;
var
  Session: TExplicitSession;
  Where: string;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(Fixture);
  try
    Assert.AreEqual(MemoExplicitHeight, Session.Control('NotesMemo').ExplicitHeight,
      'the load replaced the explicit height the file holds');
    (Session.Control('BodyPanel') as TWinControl).Perform(CM_RECREATEWND, 0, 0);
    Assert.IsTrue((Session.Control('NotesMemo') as TWinControl).HandleAllocated,
      'the premise: the recreation gave the memo a new window');
    Assert.IsTrue(SameBytes(Session.Fixture, Session.Written, Where),
      'a recreated window changed what is written: ' + Where);
  finally
    Session.Free;
  end;
end;

procedure TExplicitBoundsTests.AWindowResizedFromOutsideTakesItsNewSizeAsExplicit;
var
  Session: TExplicitSession;
  Memo: TWinControl;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(Fixture);
  try
    Memo := Session.Control('NotesMemo') as TWinControl;
    SetWindowPos(Memo.Handle, 0, 0, 0, Memo.Width, OutsideHeight,
      SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE);
    Assert.AreEqual(OutsideHeight, Memo.Height,
      'the premise: the control follows the size of its window');
    Assert.AreEqual(OutsideHeight, Memo.ExplicitHeight,
      'a size given to the window from outside was not taken as explicit');
  finally
    Session.Free;
  end;
end;

procedure TExplicitBoundsTests.APastedControlKeepsItsExplicitHeight;
var
  Session: TExplicitSession;
  Copied: string;
  Pasted: TMemo;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(Fixture);
  try
    Session.Designer.SelectMany([Session.Control('NotesMemo')]);
    Copied := Session.Designer.SelectionAsFragment;
    Assert.Contains(Copied, 'ExplicitHeight = ' + IntToStr(MemoExplicitHeight),
      'the premise: the copy carries the explicit height');
    Session.Designer.SelectComponent(Session.Designer.Root);
    Session.Designer.PasteFragment(Copied);
    Pasted := OtherMemo(Session.Designer.Root, Session.Control('NotesMemo'));
    Assert.IsNotNull(Pasted, 'the paste created no memo');
    Assert.AreEqual(MemoHeight, Pasted.Height,
      'the premise: the paste kept the copied height');
    Pasted.Perform(CM_RECREATEWND, 0, 0);
    Assert.AreEqual(MemoExplicitHeight, Pasted.ExplicitHeight,
      'the recreated window replaced the pasted explicit height');
  finally
    Session.Free;
  end;
end;

procedure TExplicitBoundsTests.APlacedControlKeepsItsExplicitHeight;
var
  Session: TExplicitSession;
  Item: TPaletteItem;
  Placed: TControl;
  Placement: Integer;
begin
  BeginDesignerSession;
  Item := TPaletteItem.Create(TPanel, False);
  Session := TExplicitSession.Create(Fixture);
  try
    Session.Designer.CreateCentered(Item);
    Placed := Session.Designer.Selected as TControl;
    Assert.IsTrue(Placed is TPanel, 'the premise: the placed panel is selected');
    Placement := Placed.Height;
    Session.Stretch(Placed);
    Assert.AreEqual(Placement + Growth, Placed.Height,
      'the premise: the anchors stretched the panel');
    Assert.AreEqual(Placement, Placed.ExplicitHeight,
      'the premise: the stretch left the explicit height as placed');
    (Placed as TWinControl).Perform(CM_RECREATEWND, 0, 0);
    Assert.AreEqual(Placement, Placed.ExplicitHeight,
      'the recreated window replaced the explicit height of a placed control');
  finally
    Session.Free;
    Item.Free;
  end;
end;

procedure TExplicitBoundsTests.AControlAPackageCreatesKeepsItsExplicitHeight;
const
  Created = 60;
var
  Session: TExplicitSession;
  Found: IDesignerNotify;
  Host: IDesigner;
  Panel: TControl;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(Fixture);
  try
    Found := FindRootDesigner(Session.Designer.Root);
    Host := Found as IDesigner;
    Panel := Host.CreateComponent(TPanel, Session.Control('BodyPanel'), 300, 16,
      120, Created) as TControl;
    Session.Stretch(Panel);
    Assert.AreEqual(Created + Growth, Panel.Height,
      'the premise: the anchors stretched the panel');
    Assert.AreEqual(Created, Panel.ExplicitHeight,
      'the premise: the stretch left the explicit height as created');
    (Panel as TWinControl).Perform(CM_RECREATEWND, 0, 0);
    Assert.AreEqual(Created, Panel.ExplicitHeight,
      'the recreated window replaced the explicit height of a created control');
  finally
    // Cleared before the designer is freed: neither designer is reference
    // counted, so the scope-exit _Release would run on a freed object.
    Host := nil;
    Found := nil;
    Session.Free;
  end;
end;

procedure TExplicitBoundsTests.TheOptionLeavesOutEveryExplicitLineAndNothingElse(
  const AFixture: string);
var
  Session: TExplicitSession;
  Expected, Where: string;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(AFixture);
  try
    Expected := WithoutExplicitLines(Session.Fixture);
    try
      Assert.IsFalse(SameBytes(Session.Fixture, Expected, Where),
        'the premise: the fixture holds an explicit bounds line');
      Assert.IsTrue(SameBytes(Expected,
        Session.SavedWith([soOmitExplicitBounds]), Where),
        'the save differs from the fixture without its explicit bounds ' +
        'lines: ' + Where);
    finally
      DeleteFile(Expected);
    end;
  finally
    Session.Free;
  end;
end;

procedure TExplicitBoundsTests.AnInheritedBlockLeftEmptyIsLeftOutWhole;
const
  Given =
    'inherited MyForm: TMyForm' + sLineBreak +
    '  ExplicitHeight = 480' + sLineBreak +
    '  inherited MyPanel: TPanel' + sLineBreak +
    '    inherited MyButton: TButton' + sLineBreak +
    '      ExplicitWidth = 80' + sLineBreak +
    '    end' + sLineBreak +
    '  end' + sLineBreak +
    '  inherited MyEdit: TEdit' + sLineBreak +
    '    Text = ''Kept''' + sLineBreak +
    '    ExplicitTop = 12' + sLineBreak +
    '  end' + sLineBreak +
    '  inherited MyMemo: TMemo [1]' + sLineBreak +
    '    ExplicitHeight = 60' + sLineBreak +
    '  end' + sLineBreak +
    '  inline MyFrame: TMyFrame' + sLineBreak +
    '    ExplicitLeft = 8' + sLineBreak +
    '  end' + sLineBreak +
    '  object MyLabel: TLabel' + sLineBreak +
    '    ExplicitWidth = 40' + sLineBreak +
    '  end' + sLineBreak +
    'end' + sLineBreak;
  // MyPanel goes with MyButton; MyMemo carries a position among its siblings,
  // and the filer writes an inline or object block in any case.
  Expected =
    'inherited MyForm: TMyForm' + sLineBreak +
    '  inherited MyEdit: TEdit' + sLineBreak +
    '    Text = ''Kept''' + sLineBreak +
    '  end' + sLineBreak +
    '  inherited MyMemo: TMemo [1]' + sLineBreak +
    '  end' + sLineBreak +
    '  inline MyFrame: TMyFrame' + sLineBreak +
    '  end' + sLineBreak +
    '  object MyLabel: TLabel' + sLineBreak +
    '  end' + sLineBreak +
    'end' + sLineBreak;
begin
  Assert.AreEqual(Expected, OmitExplicitBounds(Given));
end;

procedure TExplicitBoundsTests.SaveWritesUnderTheOptionsTheDesignerHolds;
var
  Session: TExplicitSession;
  Expected, Where: string;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(Fixture);
  try
    Assert.IsTrue(SameBytes(Session.Fixture, Session.Saved([]), Where),
      'a save without the option changed the file: ' + Where);
    Expected := WithoutExplicitLines(Session.Fixture);
    try
      Assert.IsTrue(SameBytes(Expected, Session.Saved([soOmitExplicitBounds]),
        Where), 'a save under the option wrote explicit bounds: ' + Where);
    finally
      DeleteFile(Expected);
    end;
  finally
    Session.Free;
  end;
end;

procedure TExplicitBoundsTests.TheRecoveryCopyWritesThemUnderTheOption;
var
  Session: TExplicitSession;
  Where: string;
begin
  BeginDesignerSession;
  Session := TExplicitSession.Create(Fixture);
  try
    Session.Designer.SaveOptions := [soOmitExplicitBounds];
    Assert.IsTrue(SameBytes(Session.Fixture, Session.Written, Where),
      'the copy WriteTo makes left something out: ' + Where);
  finally
    Session.Free;
  end;
end;

{ TSaveOptionsStoreTests }

procedure DropTestKey;
var
  Registry: TRegistry;
begin
  Registry := TRegistry.Create(KEY_READ or KEY_WRITE);
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    Registry.DeleteKey(SettingsKey(TestKey));
  finally
    Registry.Free;
  end;
end;

procedure TSaveOptionsStoreTests.Setup;
begin
  DropTestKey;
end;

procedure TSaveOptionsStoreTests.TearDown;
begin
  DropTestKey;
end;

procedure TSaveOptionsStoreTests.AStoreWithNothingInItHoldsNoOption;
var
  Store: TSaveOptionsStore;
  Loaded: TSaveOptions;
begin
  Store := TSaveOptionsStore.Create(SettingsKey(TestKey));
  try
    Loaded := Store.Load;
    Assert.AreEqual('', Store.LastError, 'reading an absent key failed');
    Assert.IsTrue(Loaded = [], 'an absent key answered with an option');
  finally
    Store.Free;
  end;
end;

procedure TSaveOptionsStoreTests.AStoredOptionIsReadBack;

  function Reread: TSaveOptions;
  var
    Store: TSaveOptionsStore;
  begin
    Store := TSaveOptionsStore.Create(SettingsKey(TestKey));
    try
      Result := Store.Load;
      Assert.AreEqual('', Store.LastError, 'reading the key failed');
    finally
      Store.Free;
    end;
  end;

var
  Store: TSaveOptionsStore;
begin
  Store := TSaveOptionsStore.Create(SettingsKey(TestKey));
  try
    Store.Save([soOmitExplicitBounds]);
    Assert.AreEqual('', Store.LastError, 'writing the option failed');
    Assert.IsTrue(Reread = [soOmitExplicitBounds],
      'the stored option was not read back');
    Store.Save([]);
    Assert.AreEqual('', Store.LastError, 'clearing the option failed');
    Assert.IsTrue(Reread = [], 'the cleared option was read back');
  finally
    Store.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TExplicitBoundsTests);
  TDUnitX.RegisterTestFixture(TSaveOptionsStoreTests);

end.
