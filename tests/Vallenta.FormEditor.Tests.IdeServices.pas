// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.IdeServices;

// Covers the BorlandIDEServices stub as a design package queries it during
// unit initialization and Register: the INTAServices main menu, action list,
// image list and toolbars, and the IOTAAboutBoxServices plugin-info calls;
// and the current module as a design notification listener reads it.
//
// Setup calls BeginDesignerSession, which installs the stub as
// BorlandIDEServices while loading the configured design packages. The stub
// is created once per process, so a toolbar created by one test is still
// present in later tests.

interface

uses
  DUnitX.TestFramework;

type
  // The INTAServices, IOTAAboutBoxServices and IOTAModuleServices surface of
  // the stub.
  [TestFixture]
  TIdeServiceTests = class
  public
    [Setup]
    procedure StartTheSession;
    [Test]
    procedure TheStubAnswersTheNativeServices;
    [Test]
    procedure TheNativeServicesHandOutRealObjects;
    [Test]
    procedure AToolbarNameAnswersTheSameToolbarEveryTime;
    [Test]
    procedure AMenuItemHandedOverLandsInTheMainMenu;
    [Test]
    procedure TheStubAnswersTheAboutBoxServices;
    [Test]
    procedure TheMainMenuCarriesTheProjectMenuAndItsOptionsItem;
    [Test]
    procedure TheCurrentModuleIsTheDocumentWhoseSelectionChanged;
    [Test]
    procedure NoModuleIsCurrentOnceItsDesignerCloses;
  end;

implementation

uses
  System.SysUtils,
  Vcl.Menus,
  DesignIntf,
  ToolsAPI,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // Fixture loaded as the document of the current-module cases, and the
  // component they select.
  ModuleFixture = 'basic_form.dfm';
  SelectedName = 'Button1';

type
  // A fixture loaded into a TFormDesigner as the shell loads a file, with its
  // hosted designer built so that a selection change notifies the listeners.
  TLoadedDocument = class
  private
    FLog: TDesignLog;
    FDocument: TDesignDocument;
    FDesigner: TFormDesigner;
  public
    constructor Create(const AFileName: string);
    destructor Destroy; override;
    property Designer: TFormDesigner read FDesigner;
  end;

constructor TLoadedDocument.Create(const AFileName: string);
var
  Loader: TFormLoader;
begin
  inherited Create;
  FLog := TDesignLog.Create;
  Loader := TFormLoader.Create(FLog);
  try
    Loader.Prepare(AFileName);
    FDocument := CreateDesignDocument(Loader.RootKind);
    FDesigner := TFormDesigner.Create(FDocument.HostForm, FDocument.Root, FLog);
    Loader.StreamInto(FDocument.Root);
    FDesigner.AttachLoaded(AFileName, Loader.ExtractEventMap,
      Loader.ExtractPreserved, Loader.ExtractFrames, Loader.ExtractAncestor,
      Loader.LoadedState);
  finally
    Loader.Free;
  end;
  Assert.IsTrue(FDesigner.HostDesigner <> nil,
    'the document has no hosted designer');
end;

destructor TLoadedDocument.Destroy;
begin
  FreeAndNil(FDesigner);
  FreeDesignDocument(FDocument);
  FLog.Free;
  inherited Destroy;
end;

function NativeServices: INTAServices;
begin
  Result := BorlandIDEServices as INTAServices;
end;

function ModuleServices: IOTAModuleServices;
begin
  Result := BorlandIDEServices as IOTAModuleServices;
end;

procedure TIdeServiceTests.StartTheSession;
begin
  BeginDesignerSession;
end;

procedure TIdeServiceTests.TheStubAnswersTheNativeServices;
var
  Native: INTAServices;
begin
  Assert.IsTrue(Supports(BorlandIDEServices, INTAServices, Native),
    'BorlandIDEServices does not answer INTAServices');
end;

procedure TIdeServiceTests.TheNativeServicesHandOutRealObjects;
var
  Native: INTAServices;
begin
  Native := NativeServices;
  Assert.IsNotNull(Native.MainMenu, 'INTAServices has no main menu');
  Assert.IsNotNull(Native.ActionList, 'INTAServices has no action list');
  Assert.IsNotNull(Native.ImageList, 'INTAServices has no image list');
  Assert.IsNotNull(Native.ToolBar['CustomToolBar'],
    'INTAServices has no toolbar under a name the IDE would know');
end;

// Toolbar lookup is case-insensitive; distinct names hold distinct toolbars.
procedure TIdeServiceTests.AToolbarNameAnswersTheSameToolbarEveryTime;
var
  Native: INTAServices;
begin
  Native := NativeServices;
  Assert.AreSame(Native.ToolBar['CustomToolBar'],
    Native.ToolBar['customtoolbar'],
    'one toolbar name answered two different toolbars');
  Assert.AreNotSame(Native.ToolBar['CustomToolBar'],
    Native.ToolBar['StandardToolBar'],
    'two toolbar names answered the same toolbar');
end;

// AddActionMenu ignores the menu name it is given: an item that has no parent
// is added to the main menu root.
procedure TIdeServiceTests.AMenuItemHandedOverLandsInTheMainMenu;
var
  Native: INTAServices;
  Item: TMenuItem;
begin
  Native := NativeServices;
  Item := TMenuItem.Create(nil);
  try
    Item.Caption := 'Project Settings';
    Native.AddActionMenu('ToolsMenu', nil, Item);
    Assert.AreSame(Native.MainMenu.Items, Item.Parent,
      'an item handed to AddActionMenu was not taken into the main menu');
  finally
    Item.Free;
  end;
end;

// AddPluginInfo and RemovePluginInfo are inert and return without raising.
procedure TIdeServiceTests.TheStubAnswersTheAboutBoxServices;
var
  AboutBox: IOTAAboutBoxServices;
begin
  Assert.IsTrue(Supports(BorlandIDEServices, IOTAAboutBoxServices, AboutBox),
    'BorlandIDEServices does not answer IOTAAboutBoxServices');
  AboutBox.AddPluginInfo('Vallenta', 'a plugin that is not there', 0);
  AboutBox.RemovePluginInfo(0);
end;

function ChildNamed(AParent: TMenuItem; const AName: string): TMenuItem;
var
  I: Integer;
begin
  for I := 0 to AParent.Count - 1 do
    if SameText(AParent[I].Name, AName) then
      Exit(AParent[I]);
  Result := nil;
end;

// A design package finds its insert point by component name: ProjectMenu
// under the main menu, then ProjectOptionsItem under that. Both names are
// pinned here because a missing one leaves the index at -1.
procedure TIdeServiceTests.TheMainMenuCarriesTheProjectMenuAndItsOptionsItem;
var
  ProjectMenu, Anchor, Added: TMenuItem;
  Position: Integer;
begin
  ProjectMenu := ChildNamed(NativeServices.MainMenu.Items, 'ProjectMenu');
  Assert.IsNotNull(ProjectMenu,
    'the main menu has no child named ProjectMenu');
  Anchor := ChildNamed(ProjectMenu, 'ProjectOptionsItem');
  Assert.IsNotNull(Anchor, 'ProjectMenu has no child named ProjectOptionsItem');
  Position := ProjectMenu.IndexOf(Anchor);
  Added := TMenuItem.Create(nil);
  try
    Added.Caption := 'DevExpress Settings';
    ProjectMenu.Insert(Position, Added);
    Added.Enabled := False;
    Assert.AreEqual(Position, ProjectMenu.IndexOf(Added),
      'the item did not land where the position said');
  finally
    Added.Free;
  end;
end;

// The module is named by the unit beside the form file, the name given to a
// form module by the IDE, and is owned by no project and holds no editors.
procedure TIdeServiceTests.TheCurrentModuleIsTheDocumentWhoseSelectionChanged;
var
  Document: TLoadedDocument;
  Module: IOTAModule;
begin
  Document := TLoadedDocument.Create(FixtureFile(ModuleFixture));
  try
    Document.Designer.SelectComponent(
      Document.Designer.ComponentNamed(SelectedName));
    Module := ModuleServices.CurrentModule;
    Assert.IsTrue(Module <> nil, 'no module is current after a selection ' +
      'change');
    Assert.AreEqual(ChangeFileExt(FixtureFile(ModuleFixture), '.pas'),
      Module.FileName);
    Assert.AreEqual(0, Module.GetOwnerModuleCount,
      'the module reports an owning project');
    Assert.AreEqual(0, Module.ModuleFileCount, 'the module reports editors');
  finally
    Module := nil;
    Document.Free;
  end;
end;

// Host stands in for a package that still holds the designer after it closed,
// which keeps the weak reference from clearing itself.
procedure TIdeServiceTests.NoModuleIsCurrentOnceItsDesignerCloses;
var
  Document: TLoadedDocument;
  Host: DesignIntf.IDesigner;
begin
  Document := TLoadedDocument.Create(FixtureFile(ModuleFixture));
  try
    Host := Document.Designer.HostDesigner;
    Document.Designer.SelectComponent(
      Document.Designer.ComponentNamed(SelectedName));
    Assert.IsTrue(ModuleServices.CurrentModule <> nil,
      'no module is current after a selection change');
  finally
    Document.Free;
  end;
  try
    Assert.IsTrue(ModuleServices.CurrentModule = nil,
      'the closed document is still the current module');
  finally
    Host := nil;
  end;
end;

end.
