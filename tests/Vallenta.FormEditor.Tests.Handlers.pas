// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.Handlers;

// Covers TFormDesigner.WrittenHandlers and ClearHandlers: which event
// assignments belong to the document's own file, what a removal leaves in the
// saved file, and the undo step and created-handler marks behind it. The
// commands carrying both over the pipe are covered by Tests.Protocol.
//
// Each case starts the process-wide designer session and loads one form file
// with an undo stack wired as TMainDesignerForm wires it. The inheritance and
// frame cases load edited copies of the fixtures from a temporary directory.

interface

uses
  DUnitX.TestFramework;

type
  // The handlers a form file names, listed and removed.
  [TestFixture]
  THandlerTests = class
  private
    FDirectory: string;
    // Copies the fixture AName into the directory of the case, with AInserted
    // added behind the only occurrence of AAnchor. Returns the copy's path.
    function CopyWith(const AName, AAnchor, AInserted: string): string;
    // The form of vfi_child.dfm with AInserted added to its BaseButton, beside
    // a base form with BaseButton wired to BaseButtonClick.
    function ChildForm(const AInserted: string): string;
    // The form of frame_host.dfm with AInserted added to the ActionButton of
    // its frame, beside a frame file with ActionButton wired to
    // FrameButtonClick.
    function FrameHost(const AInserted: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure EveryHandlerOfAFormFileIsListed;
    [Test]
    procedure AHandlerOfTheBaseFormIsNotListedForTheDescendant;
    [Test]
    procedure AHandlerOfTheFrameFileIsNotListedForTheHost;
    [Test]
    procedure AnOverrideOfABaseFormHandlerIsListedAndSaved;
    [Test]
    procedure AnOverrideOfAFrameHandlerIsListedAndSaved;
    [Test]
    procedure AnEventEmptiedInTheDescendantIsSavedAndNotListed;
    [Test]
    procedure ARemovedHandlerLeavesTheFileWithoutItsLine;
    [Test]
    procedure AHandlerOfTheRootIsRemoved;
    [Test]
    procedure AHandlerSharedByTwoComponentsIsRemovedFromBoth;
    [Test]
    procedure AHandlerWiredInsideAFrameIsRemovedFromTheHost;
    [Test]
    procedure ARemovedOverrideLeavesTheHandlerOfTheBaseForm;
    [Test]
    procedure SeveralRemovedHandlersAreOneUndoStep;
    [Test]
    procedure ARemovedHandlerIsNotCreatedAgainByAResume;
    [Test]
    procedure AMethodWiredToNothingChangesNothing;
    [Test]
    procedure AReadOnlyDocumentRefusesTheRemoval;
  end;

implementation

uses
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.IOUtils,
  System.TypInfo,
  System.Generics.Collections,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Core.Coupling,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Surface.Undo,
  Vallenta.FormEditor.Tests.Environment;

const
  // The root is wired to FormClose and FormCreate, EventButton to
  // EventButtonClick and EventEdit to EventEditChange.
  WiredFixture = 'event_handlers.dfm';
  // Two buttons share SharedButtonClick.
  SharedFixture = 'roundtrip_events.dfm';
  EnterLine = '      OnEnter = HostButtonEnter'#13#10;

type
  // One form file loaded into a designer with an undo stack.
  THandlerSession = class
  private
    FLog: TDesignLog;
    FFileName: string;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
    FUndo: TUndoStack;
    procedure Build(ALoader: TFormLoader);
    procedure Release;
    function CaptureDocument(Sender: TObject): TDocumentSnapshot;
    procedure RestoreDocument(Sender: TObject; ASnapshot: TDocumentSnapshot);
  public
    constructor Create(const AFileName: string);
    destructor Destroy; override;
    // The listed handlers as "Component.Event=Method", sorted and separated by
    // one space.
    function Listed: string;
    // Removes AMethods and returns the removed names separated by one space.
    // Fails the case on a refusal.
    function Remove(const AMethods: TArray<string>): string;
    // The text a save writes.
    function WrittenText: string;
    // The method wired to AEvent of the root's component AComponent.
    function WiredName(const AComponent, AEvent: string): string;
    property Designer: TFormDesigner read FDesigner;
    property Undo: TUndoStack read FUndo;
  end;

{ THandlerSession }

constructor THandlerSession.Create(const AFileName: string);
var
  Loader: TFormLoader;
begin
  inherited Create;
  BeginDesignerSession;
  FFileName := AFileName;
  FLog := TDesignLog.Create;
  FUndo := TUndoStack.Create;
  FUndo.OnCapture := CaptureDocument;
  FUndo.OnRestore := RestoreDocument;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.Prepare(AFileName);
    Build(Loader);
  finally
    Loader.Free;
  end;
end;

destructor THandlerSession.Destroy;
begin
  Release;
  // Drains the closures the designer left in TThread.ForceQueue; each holds
  // an interface reference captured from the designer.
  while CheckSynchronize do
    ;
  FUndo.Free;
  FLog.Free;
  inherited Destroy;
end;

procedure THandlerSession.Build(ALoader: TFormLoader);
begin
  FDocument := CreateDesignDocument(ALoader.RootKind);
  FDesigner := TFormDesigner.Create(FDocument.HostForm, FDocument.Root, FLog);
  FDesigner.UndoStack := FUndo;
  ALoader.StreamInto(FDocument.Root);
  FDesigner.AttachLoaded(FFileName, ALoader.ExtractEventMap,
    ALoader.ExtractPreserved, ALoader.ExtractFrames, ALoader.ExtractAncestor,
    ALoader.LoadedState);
  FDesigner.ShowPlaceholders;
  FDesigner.BeginEditing;
end;

// The designer is freed first: it frees the placeholders, which the
// document's containers would otherwise free as their children.
procedure THandlerSession.Release;
begin
  FreeAndNil(FDesigner);
  FreeDesignDocument(FDocument);
end;

function THandlerSession.CaptureDocument(Sender: TObject): TDocumentSnapshot;
begin
  Result := FDesigner.CaptureSnapshot;
end;

procedure THandlerSession.RestoreDocument(Sender: TObject;
  ASnapshot: TDocumentSnapshot);
var
  Loader: TFormLoader;
  State: TLoadedFormState;
begin
  State := FDesigner.LoadedState;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.PrepareFromSnapshot(ASnapshot.Data, State, FFileName);
    Release;
    Build(Loader);
    FDesigner.AdoptPreserved(ASnapshot.Preserved.Clone);
    FDesigner.MarkDirty(FUndo.IsDirty);
  finally
    Loader.Free;
  end;
end;

function THandlerSession.Listed: string;
var
  Handler: TWrittenHandler;
  Lines: TArray<string>;
begin
  Lines := nil;
  for Handler in FDesigner.WrittenHandlers do
    Lines := Lines + [Format('%s.%s=%s',
      [Handler.Component, Handler.Event, Handler.Method])];
  TArray.Sort<string>(Lines);
  Result := string.Join(' ', Lines);
end;

function THandlerSession.Remove(const AMethods: TArray<string>): string;
var
  Reason: string;
begin
  Result := string.Join(' ', FDesigner.ClearHandlers(AMethods, Reason));
  Assert.AreEqual('', Reason, 'the removal was refused');
end;

function THandlerSession.WrittenText: string;
var
  Written: string;
begin
  Written := TPath.Combine(TPath.GetTempPath,
    'vsfe_handlers_' + TPath.GetFileName(FFileName));
  FDesigner.WriteTo(Written);
  try
    Result := TFile.ReadAllText(Written);
  finally
    TFile.Delete(Written);
  end;
end;

function THandlerSession.WiredName(const AComponent, AEvent: string): string;
begin
  Result := FDesigner.EventMap.NameFor(
    GetMethodProp(FDesigner.ComponentNamed(AComponent), AEvent));
end;

// AText without its only line holding ALine, whatever its indentation.
function Without(const AText, ALine: string): string;
var
  Lines: TStringList;
  I, Removed: Integer;
begin
  Removed := 0;
  Lines := TStringList.Create;
  try
    Lines.LineBreak := #13#10;
    Lines.Text := AText;
    for I := Lines.Count - 1 downto 0 do
      if Trim(Lines[I]) = ALine then
      begin
        Lines.Delete(I);
        Inc(Removed);
      end;
    Assert.AreEqual(1, Removed, Format('the file holds "%s" once', [ALine]));
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

{ THandlerTests }

procedure THandlerTests.Setup;
begin
  FDirectory := TPath.Combine(TPath.GetTempPath, 'vsfe_handlers');
  TDirectory.CreateDirectory(FDirectory);
end;

procedure THandlerTests.TearDown;
begin
  TDirectory.Delete(FDirectory, True);
end;

function THandlerTests.CopyWith(const AName, AAnchor,
  AInserted: string): string;
var
  Text: string;
  At: Integer;
begin
  Text := TFile.ReadAllText(FixtureFile(AName));
  At := Pos(AAnchor, Text);
  Assert.IsTrue((At > 0) and (PosEx(AAnchor, Text, At + 1) = 0),
    Format('%s holds the anchor of the edit once', [AName]));
  Insert(AInserted, Text, At + Length(AAnchor));
  Result := TPath.Combine(FDirectory, AName);
  TFile.WriteAllText(Result, Text, TEncoding.ASCII);
end;

function THandlerTests.ChildForm(const AInserted: string): string;
begin
  CopyWith('vfi_base.dfm', '    TabOrder = 0'#13#10,
    '    OnClick = BaseButtonClick'#13#10);
  CopyWith('vfi_base.pas', 'end.', '');
  CopyWith('vfi_child.pas', 'end.', '');
  Result := CopyWith('vfi_child.dfm',
    '    Caption = ''Changed in the child'''#13#10, AInserted);
end;

function THandlerTests.FrameHost(const AInserted: string): string;
begin
  CopyWith('frame_child.dfm', '    TabOrder = 0'#13#10,
    '    OnClick = FrameButtonClick'#13#10);
  CopyWith('frame_child.pas', 'end.', '');
  Result := CopyWith('frame_host.dfm',
    '      Caption = ''Overridden by the host'''#13#10, AInserted);
end;

procedure THandlerTests.EveryHandlerOfAFormFileIsListed;
var
  Session: THandlerSession;
begin
  Session := THandlerSession.Create(FixtureFile(WiredFixture));
  try
    Assert.AreEqual('EventButton.OnClick=EventButtonClick ' +
      'EventEdit.OnChange=EventEditChange EventForm.OnClose=FormClose ' +
      'EventForm.OnCreate=FormCreate', Session.Listed,
      'the list does not match the assignments in the file');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AHandlerOfTheBaseFormIsNotListedForTheDescendant;
var
  Session: THandlerSession;
begin
  Session := THandlerSession.Create(
    ChildForm('    OnEnter = ChildButtonEnter'#13#10));
  try
    Assert.AreEqual('BaseButtonClick',
      Session.WiredName('BaseButton', 'OnClick'),
      'the descendant did not load the handler of its base form');
    Assert.AreEqual('BaseButton.OnEnter=ChildButtonEnter', Session.Listed,
      'only the assignment in the descendant''s own file belongs in the list');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AHandlerOfTheFrameFileIsNotListedForTheHost;
var
  Session: THandlerSession;
begin
  Session := THandlerSession.Create(FrameHost(EnterLine));
  try
    Assert.AreEqual('ActionButton.OnEnter=HostButtonEnter', Session.Listed,
      'only the assignment in the host''s own file belongs in the list');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AnOverrideOfABaseFormHandlerIsListedAndSaved;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := ChildForm('    OnClick = ChildButtonClick'#13#10);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('BaseButton.OnClick=ChildButtonClick', Session.Listed);
    Assert.AreEqual(TFile.ReadAllText(FileName), Session.WrittenText, False,
      'the handler of the descendant is not in the saved file');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AnOverrideOfAFrameHandlerIsListedAndSaved;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := FrameHost('      OnClick = HostButtonClick'#13#10);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('ActionButton.OnClick=HostButtonClick', Session.Listed);
    Assert.AreEqual(TFile.ReadAllText(FileName), Session.WrittenText, False,
      'the handler of the host is not in the saved file');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AnEventEmptiedInTheDescendantIsSavedAndNotListed;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := ChildForm('    OnClick = nil'#13#10);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('', Session.Listed);
    Assert.AreEqual(TFile.ReadAllText(FileName), Session.WrittenText, False,
      'the emptied event is not in the saved file');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.ARemovedHandlerLeavesTheFileWithoutItsLine;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := FixtureFile(WiredFixture);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('EventButtonClick', Session.Remove(['eventbuttonclick']),
      'the removed method is not reported under the name in the form');
    Assert.AreEqual(Without(TFile.ReadAllText(FileName),
      'OnClick = EventButtonClick'), Session.WrittenText, False,
      'the saved file differs in more than the removed line');
    Assert.IsTrue(Session.Designer.Dirty,
      'the document does not count as changed');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AHandlerOfTheRootIsRemoved;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := FixtureFile(WiredFixture);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('FormCreate', Session.Remove(['FormCreate']));
    Assert.AreEqual(Without(TFile.ReadAllText(FileName),
      'OnCreate = FormCreate'), Session.WrittenText, False,
      'the saved file differs in more than the removed line');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AHandlerSharedByTwoComponentsIsRemovedFromBoth;
var
  Session: THandlerSession;
begin
  Session := THandlerSession.Create(FixtureFile(SharedFixture));
  try
    Assert.AreEqual('SharedButtonClick', Session.Remove(['SharedButtonClick']),
      'a method removed from two components is reported once');
    Assert.IsFalse(ContainsText(Session.Listed, 'SharedButtonClick'),
      'one of the two components kept the handler');
    Assert.IsFalse(ContainsText(Session.WrittenText, 'SharedButtonClick'),
      'the saved file still names the handler');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AHandlerWiredInsideAFrameIsRemovedFromTheHost;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := FrameHost(EnterLine);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('HostButtonEnter',
      Session.Remove(['HostButtonEnter', 'FrameButtonClick']),
      'a handler of the frame''s own file was removed through the host');
    Assert.AreEqual(Without(TFile.ReadAllText(FileName),
      'OnEnter = HostButtonEnter'), Session.WrittenText, False,
      'the saved file differs in more than the removed line');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.ARemovedOverrideLeavesTheHandlerOfTheBaseForm;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := ChildForm('    OnClick = ChildButtonClick'#13#10);
  Session := THandlerSession.Create(FileName);
  try
    Assert.AreEqual('ChildButtonClick', Session.Remove(['ChildButtonClick']));
    Assert.AreEqual('BaseButtonClick',
      Session.WiredName('BaseButton', 'OnClick'),
      'the event is not back at the handler of the base form');
    Assert.AreEqual(Without(TFile.ReadAllText(FileName),
      'OnClick = ChildButtonClick'), Session.WrittenText, False,
      'the saved file differs in more than the removed line');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.SeveralRemovedHandlersAreOneUndoStep;
var
  Session: THandlerSession;
  FileName: string;
begin
  FileName := FixtureFile(WiredFixture);
  Session := THandlerSession.Create(FileName);
  try
    Session.Remove(['EventButtonClick', 'EventEditChange', 'FormClose']);
    Assert.AreEqual('EventForm.OnCreate=FormCreate', Session.Listed);
    Session.Undo.Undo;
    Assert.AreEqual(TFile.ReadAllText(FileName), Session.WrittenText, False,
      'one undo does not bring every removed handler back');
    Assert.IsFalse(Session.Undo.CanUndo,
      'the removal left more than one step in the history');
    Session.Undo.Redo;
    Assert.AreEqual('EventForm.OnCreate=FormCreate', Session.Listed,
      'a redo does not remove the handlers a second time');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.ARemovedHandlerIsNotCreatedAgainByAResume;
var
  Session: THandlerSession;
  Created: TCreatedHandler;
begin
  Session := THandlerSession.Create(FixtureFile(WiredFixture));
  try
    Created := Default(TCreatedHandler);
    Session.Designer.PushUndo(uoProperty);
    Created.Component := 'EventButton';
    Created.Event := 'OnClick';
    Created.Method := 'EventButtonClick';
    Session.Undo.MarkCreatedHandler(Session.Undo.LastStep, Created);
    Created.Component := 'EventEdit';
    Created.Event := 'OnChange';
    Created.Method := 'EventEditChange';
    Session.Undo.MarkCreatedHandler(Session.Undo.LastStep, Created);
    Session.Remove(['EventButtonClick']);
    Assert.AreEqual<Integer>(1, Length(Session.Undo.CreatedHandlers),
      'a resume asks the editor for the handlers of this list');
    Assert.AreEqual('EventEditChange', Session.Undo.CreatedHandlers[0].Method,
      'the mark of the handler still in the form went with the other one');
    Session.Undo.Undo;
    Session.Undo.Redo;
    Assert.AreEqual<Integer>(1, Length(Session.Undo.CreatedHandlers),
      'an undo and a redo brought the mark back');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AMethodWiredToNothingChangesNothing;
var
  Session: THandlerSession;
begin
  Session := THandlerSession.Create(FixtureFile(WiredFixture));
  try
    Assert.AreEqual('', Session.Remove(['MyPanelClick']));
    Assert.IsFalse(Session.Undo.CanUndo,
      'a removal without a match was recorded in the history');
    Assert.IsFalse(Session.Designer.Dirty,
      'a removal without a match changed the document');
  finally
    Session.Free;
  end;
end;

procedure THandlerTests.AReadOnlyDocumentRefusesTheRemoval;
var
  Session: THandlerSession;
  Before, Reason: string;
begin
  Session := THandlerSession.Create(FixtureFile(WiredFixture));
  try
    Before := Session.Listed;
    Session.Designer.GuardReadOnly;
    Assert.AreEqual<Integer>(0,
      Length(Session.Designer.ClearHandlers(['EventButtonClick'], Reason)));
    Assert.AreEqual(
      'the document is read-only because references stayed unresolved', Reason);
    Assert.AreEqual(Before, Session.Listed, 'a refused removal changed the form');
    Assert.IsFalse(Session.Undo.CanUndo,
      'a refused removal was recorded in the history');
  finally
    Session.Free;
  end;
end;

end.
