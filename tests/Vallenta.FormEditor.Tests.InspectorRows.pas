// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.InspectorRows;

// Which editing control the inspector offers for a property row - a pick list
// for paValueList, an ellipsis for paDialog or for paCustomDropDown without
// paValueList - which rows take typed text, the rows below Font, and the child
// rows of a selection of two controls. The designer session starts once per
// process, on the first case to run: it registers the standard property
// editors and loads the design-time packages.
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
    [Test]
    procedure TheAnchorsOfTwoControlsAreEditableTogether;
    [Test]
    procedure AnAnchorIsWrittenIntoTheAnchorsOfEachControl;
    [Test]
    procedure AnAnchorTheTwoControlsDisagreeOnShowsNoValue;
    [Test]
    procedure TheFontOfAPanelAndALabelIsEditableTogether;
    [Test]
    procedure AFontStyleIsWrittenIntoTheStyleOfEachFont;
    [Test]
    procedure AnAnchorRefusedByOneComponentIsWrittenToNone;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.SysUtils,
  System.TypInfo,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Graphics,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  DesignIntf,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.DesignTime.Designer,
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

// Places ASecond beside the panel of the session and rebuilds the model over
// both controls from the hosted editors. Asserts the row source before and
// after the rebuild.
procedure SelectWith(var ASession: TInspectorSession; ASecond: TControl);
var
  FontRow: TPropertyRow;
begin
  Assert.IsTrue(ASession.RowNamed('Font').HasDialog,
    'premise: the rows of the panel come from the hosted editors');
  ASecond.Parent := ASession.Document.HostForm;
  ASecond.SetBounds(10, 70, 100, 50);
  ASession.Model.BuildMany([TPersistent(ASession.Control), TPersistent(ASecond)],
    ASession.Document.Root, ASession.Designer.EventMap, False,
    ASession.Designer.HostDesigner);
  FontRow := ASession.RowNamed('Font');
  Assert.IsTrue((FontRow <> nil) and FontRow.HasDialog,
    'premise: the rows of the two controls come from the hosted editors');
end;

// Set value AValue of the set type AInfo as text in brackets, such as
// [akLeft,akTop].
function SetText(AInfo: PTypeInfo; AValue: Integer): string;
begin
  Result := SetToString(AInfo, AValue, True);
end;

// GitHub issue #26: with two controls selected, the Anchors row offers its
// element rows, and a write through one of them reaches both controls. The two
// controls share their anchors.
procedure TInspectorRowTests.TheAnchorsOfTwoControlsAreEditableTogether;
const
  SharedAnchors = [akRight, akBottom];
var
  Session: TInspectorSession;
  Second: TPanel;
  AnchorsRow, Row: TPropertyRow;
begin
  Session.Build;
  try
    Second := TPanel.Create(Session.Document.Root);
    Session.Control.Anchors := SharedAnchors;
    Second.Anchors := SharedAnchors;
    SelectWith(Session, Second);

    AnchorsRow := Session.RowNamed('Anchors');
    Assert.IsNotNull(AnchorsRow, 'the model of two panels has no Anchors row');
    Row := ChildNamed(AnchorsRow, 'akRight');
    Assert.IsNotNull(Row, 'the Anchors row of two panels has no akRight row');
    Assert.IsTrue(SameText('True', Row.ValueText),
      'the akRight row of two panels sharing akRight shows ' + Row.ValueText);

    Row := ChildNamed(AnchorsRow, 'akLeft');
    Assert.IsNotNull(Row, 'the Anchors row of two panels has no akLeft row');
    Assert.IsTrue(Row.CanEdit, 'the akLeft row of two panels is read-only');
    Assert.IsTrue(Row.SetValueText('True'),
      'the akLeft row of two panels refused True: ' + Row.LastError);

    Row := ChildNamed(AnchorsRow, 'akRight');
    Assert.IsTrue(Row.SetValueText('False'),
      'the akRight row of two panels refused False: ' + Row.LastError);

    Assert.AreEqual('[akLeft,akBottom]',
      SetText(TypeInfo(TAnchors), Byte(Session.Control.Anchors)),
      'the anchors of the first panel');
    Assert.AreEqual('[akLeft,akBottom]',
      SetText(TypeInfo(TAnchors), Byte(Second.Anchors)),
      'the anchors of the second panel');
  finally
    Session.Release;
  end;
end;

// GitHub issue #26: an element row of two controls with different anchors
// changes that anchor in the anchors of each control and keeps the others of
// each, and reports the write to the designer.
procedure TInspectorRowTests.AnAnchorIsWrittenIntoTheAnchorsOfEachControl;
var
  Session: TInspectorSession;
  Second: TPanel;
  AnchorsRow, Row: TPropertyRow;
  Count: Integer;
begin
  Session.Build;
  try
    Second := TPanel.Create(Session.Document.Root);
    Session.Control.Anchors := [akLeft, akTop];
    Second.Anchors := [akRight, akBottom];
    SelectWith(Session, Second);
    AnchorsRow := Session.RowNamed('Anchors');
    Assert.IsNotNull(AnchorsRow, 'the model of two panels has no Anchors row');

    Row := ChildNamed(AnchorsRow, 'akBottom');
    Assert.IsNotNull(Row, 'the Anchors row of two panels has no akBottom row');
    Count := ModificationCountOf(Session.Designer.HostDesigner);
    Assert.IsTrue(Row.SetValueText('True'),
      'the akBottom row of two panels refused True: ' + Row.LastError);
    Assert.IsTrue(ModificationCountOf(Session.Designer.HostDesigner) > Count,
      'the write through the akBottom row was not reported to the designer');
    Assert.AreEqual('[akLeft,akTop,akBottom]',
      SetText(TypeInfo(TAnchors), Byte(Session.Control.Anchors)),
      'the anchors of the first panel after akBottom True');
    Assert.AreEqual('[akRight,akBottom]',
      SetText(TypeInfo(TAnchors), Byte(Second.Anchors)),
      'the anchors of the second panel after akBottom True');

    Row := ChildNamed(AnchorsRow, 'akLeft');
    Assert.IsNotNull(Row, 'the Anchors row of two panels has no akLeft row');
    Assert.IsTrue(Row.SetValueText('False'),
      'the akLeft row of two panels refused False: ' + Row.LastError);
    Assert.AreEqual('[akTop,akBottom]',
      SetText(TypeInfo(TAnchors), Byte(Session.Control.Anchors)),
      'the anchors of the first panel after akLeft False');
    Assert.AreEqual('[akRight,akBottom]',
      SetText(TypeInfo(TAnchors), Byte(Second.Anchors)),
      'the anchors of the second panel after akLeft False');
  finally
    Session.Release;
  end;
end;

// GitHub issue #26: an element row of two controls shows its value only when
// both controls agree on it, as the Anchors row itself does.
procedure TInspectorRowTests.AnAnchorTheTwoControlsDisagreeOnShowsNoValue;
var
  Session: TInspectorSession;
  Second: TPanel;
  AnchorsRow, Row: TPropertyRow;
begin
  Session.Build;
  try
    Second := TPanel.Create(Session.Document.Root);
    Session.Control.Anchors := [akLeft, akTop];
    Second.Anchors := [akLeft];
    SelectWith(Session, Second);
    AnchorsRow := Session.RowNamed('Anchors');
    Assert.IsNotNull(AnchorsRow, 'the model of two panels has no Anchors row');
    Assert.AreEqual('', AnchorsRow.ValueText,
      'the Anchors row of two panels with different anchors');
    Row := ChildNamed(AnchorsRow, 'akLeft');
    Assert.IsNotNull(Row, 'the Anchors row of two panels has no akLeft row');
    Assert.IsTrue(SameText('True', Row.ValueText),
      'the akLeft row of two panels sharing akLeft shows ' + Row.ValueText);
    Row := ChildNamed(AnchorsRow, 'akTop');
    Assert.IsNotNull(Row, 'the Anchors row of two panels has no akTop row');
    Assert.AreEqual('', Row.ValueText,
      'the akTop row of two panels of which one has akTop');
  finally
    Session.Release;
  end;
end;

// GitHub issue #26: the rows below the Font row of a panel and a label show a
// value only when both fonts agree on it, and a write reaches both fonts.
procedure TInspectorRowTests.TheFontOfAPanelAndALabelIsEditableTogether;
const
  WrittenSize = 14;
var
  Session: TInspectorSession;
  Second: TLabel;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    Second := TLabel.Create(Session.Document.Root);
    Session.Control.Font.Size := 9;
    Second.Font.Size := 11;
    SelectWith(Session, Second);
    Row := ChildNamed(Session.RowNamed('Font'), 'Size');
    Assert.IsNotNull(Row, 'the Font row of a panel and a label has no Size row');
    Assert.AreEqual('', Row.ValueText,
      'the Size row of a panel and a label with different font sizes');
    Assert.IsTrue(Row.CanEdit,
      'the Size row of a panel and a label is read-only');
    Assert.IsTrue(Row.SetValueText(IntToStr(WrittenSize)),
      'the Size row of a panel and a label refused ' + IntToStr(WrittenSize) +
      ': ' + Row.LastError);
    Assert.AreEqual(WrittenSize, Session.Control.Font.Size,
      'the font size of the panel');
    Assert.AreEqual(WrittenSize, Second.Font.Size,
      'the font size of the label');
    Assert.AreEqual(IntToStr(WrittenSize), Row.ValueText,
      'the Size row after the write');
  finally
    Session.Release;
  end;
end;

// GitHub issue #26: an element row of a set below a sub-object, fsUnderline
// below Font and Style, changes that style in the font of each control and
// keeps the other styles of each.
procedure TInspectorRowTests.AFontStyleIsWrittenIntoTheStyleOfEachFont;
var
  Session: TInspectorSession;
  Second: TLabel;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    Second := TLabel.Create(Session.Document.Root);
    Session.Control.Font.Style := [fsBold];
    Second.Font.Style := [fsItalic];
    SelectWith(Session, Second);
    Row := ChildNamed(ChildNamed(Session.RowNamed('Font'), 'Style'),
      'fsUnderline');
    Assert.IsNotNull(Row,
      'the Font row of a panel and a label has no Style and fsUnderline row');
    Assert.IsTrue(Row.SetValueText('True'),
      'the fsUnderline row of a panel and a label refused True: ' +
      Row.LastError);
    Assert.AreEqual('[fsBold,fsUnderline]',
      SetText(TypeInfo(TFontStyles), Byte(Session.Control.Font.Style)),
      'the font style of the panel');
    Assert.AreEqual('[fsItalic,fsUnderline]',
      SetText(TypeInfo(TFontStyles), Byte(Second.Font.Style)),
      'the font style of the label');
  finally
    Session.Release;
  end;
end;

type
  // Component with an Anchors set whose setter raises while Refuse is True.
  TRefusingHolder = class(TComponent)
  private
    FAnchors: TAnchors;
    FRefuse: Boolean;
    procedure SetAnchors(AValue: TAnchors);
  public
    // True makes every write of Anchors raise.
    property Refuse: Boolean read FRefuse write FRefuse;
  published
    // Set property edited through the hosted set editors.
    property Anchors: TAnchors read FAnchors write SetAnchors;
  end;

procedure TRefusingHolder.SetAnchors(AValue: TAnchors);
begin
  if FRefuse then
    raise Exception.Create('this holder refuses new anchors');
  FAnchors := AValue;
end;

// GitHub issue #26: an element write refused by the setter of one selected
// component is refused with a reason and leaves the set of every component as
// it was, including the components written before the refusal.
procedure TInspectorRowTests.AnAnchorRefusedByOneComponentIsWrittenToNone;
var
  Session: TInspectorSession;
  First, Second: TRefusingHolder;
  Row: TPropertyRow;
begin
  Session.Build;
  try
    First := TRefusingHolder.Create(Session.Document.Root);
    Second := TRefusingHolder.Create(Session.Document.Root);
    First.Anchors := [akLeft];
    Second.Anchors := [akTop];
    Second.Refuse := True;
    Session.Model.BuildMany([TPersistent(First), TPersistent(Second)],
      Session.Document.Root, Session.Designer.EventMap, False,
      Session.Designer.HostDesigner);
    Row := ChildNamed(Session.RowNamed('Anchors'), 'akBottom');
    Assert.IsNotNull(Row, 'the Anchors row of two holders has no akBottom row');
    Assert.IsFalse(Row.SetValueText('True'),
      'the akBottom row accepted True although the second holder refused it');
    Assert.AreNotEqual('', Row.LastError,
      'the akBottom row refused True without a reason');
    Assert.AreEqual('[akLeft]',
      SetText(TypeInfo(TAnchors), Byte(First.Anchors)),
      'the anchors of the first holder after the refused write');
    Assert.AreEqual('[akTop]',
      SetText(TypeInfo(TAnchors), Byte(Second.Anchors)),
      'the anchors of the second holder after the refused write');
  finally
    Session.Release;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TInspectorRowTests);

end.
