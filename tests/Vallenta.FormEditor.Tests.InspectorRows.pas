// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.InspectorRows;

// Which editing control the inspector offers for a property row - a pick list
// for paValueList, an ellipsis for paDialog or for paCustomDropDown without
// paValueList - which rows take typed text, and the rows below Font. The
// designer session starts once per process, on the first case to run: it
// registers the standard property editors and loads the design-time packages.
//
// Editor attributes reach the rows only while the HostedEditors setting is on;
// otherwise TPropertyModel builds the rows from type information, where
// HasDialog is False for every row.

interface

uses
  DUnitX.TestFramework;

type
  // The editing tool a row reports for the attributes of its editor, and
  // whether the row can be written.
  [TestFixture]
  TInspectorRowTests = class
  public
    [Test]
    procedure ACustomDropDownRowIsEditedThroughItsPickList;
    [Test]
    procedure ADialogRowIsEditedThroughItsDialog;
    [Test]
    procedure TheFontNameOfAFormIsEditable;
    [Test]
    procedure TheFontNameOfAFormIsEditableFromTypeInformation;
    [Test]
    procedure TheFontNameRowOffersTheInstalledFonts;
    [Test]
    procedure TheCharsetRowShowsTheCharsetName;
    [Test]
    procedure AnEnumRowTakesTypedText;
    [Test]
    procedure ASetElementRowTakesOnlyTrueOrFalse;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.SysUtils,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ExtCtrls,
  DesignIntf,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Inspector.PropertyModel,
  Vallenta.FormEditor.Tests.Environment;

type
  // Source of the rows built by TPropertyModel.BuildMany: the hosted property
  // editors, or type information when no designer is passed.
  TRowSource = (rsEditors, rsTypeInfo);

  TInspectorSession = record
    Document: TDesignDocument;
    Log: TDesignLog;
    Designer: TFormDesigner;
    Control: TPanel;
    Model: TPropertyModel;
    procedure Build;
    procedure Release;
    // Rebuilds the model over the form root instead of the panel.
    procedure SelectRoot(ASource: TRowSource);
    function RowNamed(const AName: string): TPropertyRow;
  end;

procedure TInspectorSession.Build;
begin
  BeginDesignerSession;
  Log := TDesignLog.Create;
  Document := CreateDesignDocument(drForm);
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  Control := TPanel.Create(Document.Root);
  Control.Parent := Document.HostForm;
  Control.SetBounds(10, 10, 100, 50);
  Model := TPropertyModel.Create;
  Model.Log := Log;
  Model.BuildMany([TPersistent(Control)], Document.Root, Designer.EventMap,
    False, Designer.HostDesigner);
end;

procedure TInspectorSession.Release;
begin
  FreeAndNil(Model);
  FreeAndNil(Designer);
  FreeDesignDocument(Document);
  FreeAndNil(Log);
end;

procedure TInspectorSession.SelectRoot(ASource: TRowSource);
begin
  if ASource = rsEditors then
    Model.BuildMany([TPersistent(Document.Root)], Document.Root,
      Designer.EventMap, False, Designer.HostDesigner)
  else
    Model.BuildMany([TPersistent(Document.Root)], Document.Root,
      Designer.EventMap, False);
end;

function TInspectorSession.RowNamed(const AName: string): TPropertyRow;
var
  Row: TPropertyRow;
begin
  Result := nil;
  for Row in Model.Rows do
    if SameText(Row.Name, AName) then
      Exit(Row);
end;

{ TInspectorRowTests }

// Pins that the Align row offers a pick list and reports no dialog. The rule
// that separates them - paCustomDropDown without paValueList means an
// ellipsis - is exercised only when a loaded design-time package registers an
// Align editor reporting both attributes; the default TEnumProperty reports
// paValueList without paCustomDropDown.
procedure TInspectorRowTests.ACustomDropDownRowIsEditedThroughItsPickList;
var
  Session: TInspectorSession;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    Row := Session.RowNamed('Align');
    Assert.IsNotNull(Row, 'the model has no Align row');
    Assert.IsTrue(Length(Row.PickList) > 0, 'the Align row offers no choices');
    Assert.IsFalse(Row.HasDialog,
      'the Align row asks for an ellipsis button beside its pick list');
  finally
    Session.Release;
  end;
end;

// Rows built from type information report HasDialog False, so a run whose
// rows do not come from the hosted editors fails here while
// ACustomDropDownRowIsEditedThroughItsPickList still passes. Font's paDialog
// comes from TFontProperty, which InstallStandardEditors registers in-process
// rather than a design-time package.
procedure TInspectorRowTests.ADialogRowIsEditedThroughItsDialog;
var
  Session: TInspectorSession;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    Row := Session.RowNamed('Font');
    Assert.IsNotNull(Row, 'the model has no Font row');
    Assert.IsTrue(Row.HasDialog, 'the Font row asks for no dialog');
  finally
    Session.Release;
  end;
end;

// Child row of ARow named AName; nil when ARow is nil or has no such child.
function ChildNamed(ARow: TPropertyRow; const AName: string): TPropertyRow;
var
  Row: TPropertyRow;
begin
  Result := nil;
  if ARow = nil then
    Exit;
  for Row in ARow.Children do
    if SameText(Row.Name, AName) then
      Exit(Row);
end;

// Font row of the form root, built from ASource. Asserts the row source first:
// only an editor row reports the dialog of TFontProperty.
function FontRowOfRoot(var ASession: TInspectorSession;
  ASource: TRowSource): TPropertyRow;
begin
  ASession.SelectRoot(ASource);
  Result := ASession.RowNamed('Font');
  Assert.IsNotNull(Result, 'the model has no Font row for a form');
  if ASource = rsEditors then
    Assert.IsTrue(Result.HasDialog,
      'premise: the rows of the form come from the hosted editors')
  else
    Assert.IsFalse(Result.HasDialog,
      'premise: the rows of the form come from type information');
end;

// GitHub issue #27: writes the font name of a form root through the Name row
// below Font. The name written differs from the default font of a form in
// every supported release.
procedure AssertFontNameEditable(ASource: TRowSource);
const
  FontName = 'Courier New';
var
  Session: TInspectorSession;
  Form: TForm;
  NameRow: TPropertyRow;
begin
  Session.Build;
  try
    Form := Session.Document.Root as TForm;
    NameRow := ChildNamed(FontRowOfRoot(Session, ASource), 'Name');
    Assert.IsNotNull(NameRow, 'the Font row of a form has no Name row');
    Assert.IsTrue(NameRow.CanEdit, 'the Name row of a form''s font is read-only');
    Assert.IsTrue(NameRow.SetValueText(FontName),
      'the Name row of a form''s font refused ' + FontName + ': ' +
      NameRow.LastError);
    Assert.AreEqual(FontName, Form.Font.Name,
      'the font name of the form after the write through the Name row');
  finally
    Session.Release;
  end;
end;

procedure TInspectorRowTests.TheFontNameOfAFormIsEditable;
begin
  AssertFontNameEditable(rsEditors);
end;

procedure TInspectorRowTests.TheFontNameOfAFormIsEditableFromTypeInformation;
begin
  AssertFontNameEditable(rsTypeInfo);
end;

// GitHub issue #27: the IDE's font name editor lists the fonts in Screen.Fonts,
// and the row also takes a typed name that is not in the list.
procedure TInspectorRowTests.TheFontNameRowOffersTheInstalledFonts;
const
  TypedName = 'Not An Installed Font';
var
  Session: TInspectorSession;
  Form: TForm;
  NameRow: TPropertyRow;
begin
  Session.Build;
  try
    Form := Session.Document.Root as TForm;
    NameRow := ChildNamed(FontRowOfRoot(Session, rsEditors), 'Name');
    Assert.IsNotNull(NameRow, 'the Font row of a form has no Name row');
    Assert.AreEqual(Screen.Fonts.Count, Length(NameRow.PickList),
      'the number of font names the Name row offers');
    Assert.IsTrue(NameRow.AllowsFreeText,
      'the Name row of a form''s font takes no typed name');
    Assert.IsTrue(NameRow.SetValueText(TypedName),
      'the Name row of a form''s font refused a name not in its list: ' +
      NameRow.LastError);
    Assert.AreEqual(TypedName, Form.Font.Name,
      'the font name of the form after the typed name');
  finally
    Session.Release;
  end;
end;

// GitHub issue #27: the IDE's charset editor shows a charset by its identifier
// and writes one given by its identifier.
procedure TInspectorRowTests.TheCharsetRowShowsTheCharsetName;
var
  Session: TInspectorSession;
  Form: TForm;
  CharsetRow: TPropertyRow;
begin
  Session.Build;
  try
    Form := Session.Document.Root as TForm;
    CharsetRow := ChildNamed(FontRowOfRoot(Session, rsEditors), 'Charset');
    Assert.IsNotNull(CharsetRow, 'the Font row of a form has no Charset row');
    Assert.AreEqual(Integer(DEFAULT_CHARSET), Integer(Form.Font.Charset),
      'premise: the charset of a new form');
    Assert.AreEqual('DEFAULT_CHARSET', CharsetRow.ValueText,
      'the text of the Charset row of a form''s font');
    Assert.IsTrue(CharsetRow.SetValueText('EASTEUROPE_CHARSET'),
      'the Charset row refused EASTEUROPE_CHARSET: ' + CharsetRow.LastError);
    Assert.AreEqual(Integer(EASTEUROPE_CHARSET), Integer(Form.Font.Charset),
      'the charset of the form after the write through the Charset row');
  finally
    Session.Release;
  end;
end;

// The rule of the IDE's object inspector: a drop-down row whose editor reports
// no paReadOnly takes typed text, and the editor refuses a value outside its
// list with a reason.
procedure TInspectorRowTests.AnEnumRowTakesTypedText;
var
  Session: TInspectorSession;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.RowNamed('Font').HasDialog,
      'premise: the rows of the panel come from the hosted editors');
    Row := Session.RowNamed('Align');
    Assert.IsNotNull(Row, 'the model has no Align row');
    Assert.IsTrue(Row.AllowsFreeText, 'the Align row takes no typed text');
    Assert.IsTrue(Row.SetValueText('alTop'),
      'the Align row refused alTop: ' + Row.LastError);
    Assert.AreEqual(Ord(alTop), Ord(Session.Control.Align),
      'the alignment of the panel after alTop');
    Assert.IsFalse(Row.SetValueText('alNowhere'),
      'the Align row accepted alNowhere');
    Assert.AreNotEqual('', Row.LastError,
      'the Align row refused alNowhere without a reason');
    Assert.AreEqual(Ord(alTop), Ord(Session.Control.Align),
      'the alignment of the panel after the refused alNowhere');
  finally
    Session.Release;
  end;
end;

// The element row of a set takes typed text, True or False, case-insensitive.
// Any other text is refused with a reason, since the editor would read it as
// False.
procedure TInspectorRowTests.ASetElementRowTakesOnlyTrueOrFalse;
var
  Session: TInspectorSession;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    Assert.IsTrue(Session.RowNamed('Font').HasDialog,
      'premise: the rows of the panel come from the hosted editors');
    Assert.IsTrue(akLeft in Session.Control.Anchors,
      'premise: akLeft is in the anchors of a new panel');
    Row := ChildNamed(Session.RowNamed('Anchors'), 'akLeft');
    Assert.IsNotNull(Row, 'the Anchors row of the panel has no akLeft row');
    Assert.IsTrue(Row.AllowsFreeText, 'the akLeft row takes no typed text');
    Assert.IsFalse(Row.SetValueText('Ture'), 'the akLeft row accepted Ture');
    Assert.AreNotEqual('', Row.LastError,
      'the akLeft row refused Ture without a reason');
    Assert.IsTrue(akLeft in Session.Control.Anchors,
      'the refused Ture took akLeft out of the anchors of the panel');
    Assert.IsTrue(Row.SetValueText('false'),
      'the akLeft row refused false: ' + Row.LastError);
    Assert.IsFalse(akLeft in Session.Control.Anchors,
      'akLeft is in the anchors of the panel after false');
    Assert.IsTrue(Row.SetValueText('TRUE'),
      'the akLeft row refused TRUE: ' + Row.LastError);
    Assert.IsTrue(akLeft in Session.Control.Anchors,
      'akLeft is not in the anchors of the panel after TRUE');
  finally
    Session.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TInspectorRowTests);

end.
