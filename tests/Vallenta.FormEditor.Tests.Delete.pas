// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.Delete;

// Covers TFormDesigner.CanDeleteSelection, which enables the Delete command:
// a component of the document, the root, a guarded document, an inherited
// component, a component inside a frame, and placeholders alone and in a
// group. Every case that answers False also runs DeleteSelection and finds
// nothing deleted; a lone placeholder is not deleted, since its deletion asks
// in a dialog.
//
// Each case starts the process-wide designer session and loads one fixture
// into a designer without an undo stack.

interface

uses
  DUnitX.TestFramework;

type
  // Which selections the Delete command is offered for.
  [TestFixture]
  TDeleteTests = class
  public
    [Test]
    procedure AComponentOfTheDocumentIsDeleted;
    [Test]
    procedure TheRootIsNothingToDelete;
    [Test]
    procedure AGuardedDocumentOffersNothingToDelete;
    [Test]
    procedure AnInheritedComponentIsNothingToDelete;
    [Test]
    procedure AnInheritedComponentBesideAnOwnOneLeavesSomethingToDelete;
    [Test]
    procedure AComponentInsideAFrameIsNothingToDelete;
    [Test]
    procedure ALonePlaceholderIsSomethingToDelete;
    [Test]
    procedure PlaceholdersInAGroupAreNothingToDelete;
  end;

implementation

uses
  System.Classes,
  System.SysUtils,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // basic_form.dfm holds Button1 among the root's children.
  BasicFixture = 'basic_form.dfm';
  // vfi_child.dfm inherits BaseButton from vfi_base.dfm and adds ChildEdit.
  InheritedFixture = 'vfi_child.dfm';
  // frame_host.dfm holds HostButton and the frame ChildFrame, which carries
  // ActionButton.
  FrameFixture = 'frame_host.dfm';
  // preserved_unknown.dfm keeps FancyGrid1 and MysteryTimer1 as placeholders.
  PreservedFixture = 'preserved_unknown.dfm';

type
  // One fixture loaded into a designer.
  TDeleteSession = class
  private
    FLog: TDesignLog;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
  public
    constructor Create(const AFixture: string);
    destructor Destroy; override;
    // The component named AName: the root, a component it owns, a
    // placeholder, or a component owned by one of the root's components; nil
    // when there is none.
    function Find(const AName: string): TComponent;
    // Selects the named components; the first becomes the primary.
    procedure Select(const ANames: array of string);
    property Designer: TFormDesigner read FDesigner;
  end;

constructor TDeleteSession.Create(const AFixture: string);
var
  Loader: TFormLoader;
  FileName: string;
begin
  inherited Create;
  BeginDesignerSession;
  FileName := FixtureFile(AFixture);
  FLog := TDesignLog.Create;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.Prepare(FileName);
    FDocument := CreateDesignDocument(Loader.RootKind);
    FDesigner := TFormDesigner.Create(FDocument.HostForm, FDocument.Root, FLog);
    Loader.StreamInto(FDocument.Root);
    FDesigner.AttachLoaded(FileName, Loader.ExtractEventMap,
      Loader.ExtractPreserved, Loader.ExtractFrames, Loader.ExtractAncestor,
      Loader.LoadedState);
    FDesigner.ShowPlaceholders;
    FDesigner.BeginEditing;
  finally
    Loader.Free;
  end;
end;

destructor TDeleteSession.Destroy;
begin
  // Freed before the document: the placeholders are parented into the
  // document and would be freed a second time if it went first.
  FreeAndNil(FDesigner);
  FreeDesignDocument(FDocument);
  FLog.Free;
  inherited Destroy;
end;

function TDeleteSession.Find(const AName: string): TComponent;
var
  I: Integer;
begin
  if SameText(AName, FDesigner.Root.Name) then
    Exit(FDesigner.Root);
  Result := FDesigner.ComponentNamed(AName);
  I := 0;
  while (Result = nil) and (I < FDesigner.Root.ComponentCount) do
  begin
    Result := FDesigner.Root.Components[I].FindComponent(AName);
    Inc(I);
  end;
end;

procedure TDeleteSession.Select(const ANames: array of string);
var
  Chosen: TArray<TComponent>;
  Name: string;
begin
  Chosen := nil;
  for Name in ANames do
  begin
    Assert.IsNotNull(Find(Name), Format('the fixture holds no %s', [Name]));
    Chosen := Chosen + [Find(Name)];
  end;
  FDesigner.SelectMany(Chosen);
end;

function Holds(ASession: TDeleteSession; const AName: string): Boolean;
begin
  Result := ASession.Find(AName) <> nil;
end;

{ TDeleteTests }

procedure TDeleteTests.AComponentOfTheDocumentIsDeleted;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(BasicFixture);
  try
    Session.Select(['Button1']);
    Assert.IsTrue(Session.Designer.CanDeleteSelection,
      'a component of the document was not offered for deletion');
    Session.Designer.DeleteSelection;
    Assert.IsFalse(Holds(Session, 'Button1'),
      'the component offered for deletion is still there');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.TheRootIsNothingToDelete;
var
  Session: TDeleteSession;
  Components: Integer;
begin
  Session := TDeleteSession.Create(BasicFixture);
  try
    Session.Designer.SelectComponent(Session.Designer.Root);
    Assert.IsFalse(Session.Designer.CanDeleteSelection,
      'the root was offered for deletion');
    Components := Session.Designer.Root.ComponentCount;
    Session.Designer.DeleteSelection;
    Assert.AreEqual(Components, Session.Designer.Root.ComponentCount,
      'deleting the root removed a component');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.AGuardedDocumentOffersNothingToDelete;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(BasicFixture);
  try
    Session.Select(['Button1']);
    Session.Designer.GuardReadOnly;
    Assert.IsFalse(Session.Designer.CanDeleteSelection,
      'a guarded document offered a component for deletion');
    Session.Designer.DeleteSelection;
    Assert.IsTrue(Holds(Session, 'Button1'),
      'a guarded document lost a component');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.AnInheritedComponentIsNothingToDelete;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(InheritedFixture);
  try
    Session.Select(['BaseButton']);
    Assert.IsFalse(Session.Designer.CanDeleteSelection,
      'an inherited component was offered for deletion');
    Session.Designer.DeleteSelection;
    Assert.IsTrue(Holds(Session, 'BaseButton'),
      'an inherited component was deleted');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.AnInheritedComponentBesideAnOwnOneLeavesSomethingToDelete;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(InheritedFixture);
  try
    Session.Select(['BaseButton', 'ChildEdit']);
    Assert.IsTrue(Session.Designer.CanDeleteSelection,
      'the descendant''s own component was not offered for deletion');
    Session.Designer.DeleteSelection;
    Assert.IsTrue(Holds(Session, 'BaseButton'),
      'the inherited component was deleted with the group');
    Assert.IsFalse(Holds(Session, 'ChildEdit'),
      'the descendant''s own component is still there');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.AComponentInsideAFrameIsNothingToDelete;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(FrameFixture);
  try
    Session.Select(['ActionButton']);
    Assert.IsFalse(Session.Designer.CanDeleteSelection,
      'a component inside a frame was offered for deletion');
    Session.Designer.DeleteSelection;
    Assert.IsTrue(Holds(Session, 'ActionButton'),
      'a component inside a frame was deleted');
    Session.Select(['HostButton']);
    Assert.IsTrue(Session.Designer.CanDeleteSelection,
      'a component beside the frame was not offered for deletion');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.ALonePlaceholderIsSomethingToDelete;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(PreservedFixture);
  try
    Session.Select(['FancyGrid1']);
    Assert.IsTrue(Session.Designer.CanDeleteSelection,
      'a lone placeholder was not offered for deletion');
  finally
    Session.Free;
  end;
end;

procedure TDeleteTests.PlaceholdersInAGroupAreNothingToDelete;
var
  Session: TDeleteSession;
begin
  Session := TDeleteSession.Create(PreservedFixture);
  try
    Session.Select(['FancyGrid1', 'MysteryTimer1']);
    Assert.IsFalse(Session.Designer.CanDeleteSelection,
      'a group of placeholders was offered for deletion');
    Session.Designer.DeleteSelection;
    Assert.IsTrue(Holds(Session, 'FancyGrid1') and
      Holds(Session, 'MysteryTimer1'), 'a placeholder of the group was deleted');
  finally
    Session.Free;
  end;
end;

end.
