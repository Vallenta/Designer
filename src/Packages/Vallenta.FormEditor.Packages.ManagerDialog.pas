// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Packages.ManagerDialog;

// The Tools, Packages dialog: lists every configured and installed package
// with its load state, and on OK writes the configured list and the
// switched-off list to the package settings below HKEY_CURRENT_USER. The
// IDE's list of installed packages is read, never written. Shown modally on
// the VCL main thread; the form is built in code, without a .dfm.
//
// Changes take effect at the next start; no package is loaded or unloaded
// mid-session.

interface

uses
  System.UITypes,
  Vcl.ComCtrls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vallenta.FormEditor.Shell.Layout;

type
  // The manager dialog. Made with CreateNew and set up once by Build; the list
  // is filled when the dialog is shown.
  TPackageDialogForm = class(TForm)
  private
    FList: TListView;
    FAdd: TButton;
    FRemove: TButton;
    FNote: TLabel;
    procedure DialogShown(Sender: TObject);
    procedure DialogClosed(Sender: TObject; var AAction: TCloseAction);
    procedure AddClick(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
    procedure ListSelected(Sender: TObject; AItem: TListItem;
      ASelected: Boolean);
    procedure ArrangeNote;
    function RowIndexOf(const APath: string): Integer;
    procedure ShowButtonsFor(AItem: TListItem);
  protected
    // Both rearrange the note row for the new width or font.
    procedure Resize; override;
    procedure DoAfterMonitorDpiChanged(OldDPI, NewDPI: Integer); override;
  public
    // Client size and column widths in pixels at APPI for a dialog with no
    // stored layout.
    class function DefaultLayout(APPI: Integer): TDialogLayout;
    // Scales the dialog to APPI and places the controls at the client size
    // and column widths of ALayout, given in pixels at APPI. The note above
    // the OK and Cancel row is as tall as its text needs at any width.
    procedure Build(const ALayout: TDialogLayout; APPI: Integer);
    // Client size and column widths in pixels at CurrentPPI.
    function Layout: TDialogLayout;
  end;

// Shows the manager modally. True when the settings were written; False on
// Cancel and when the registry write fails, which is logged with its reason.
function ExecutePackageManager: Boolean;

implementation

uses
  Winapi.Windows,
  System.Classes,
  System.SysUtils,
  System.Math,
  Vcl.Controls,
  Vcl.Dialogs,
  Vallenta.FormEditor.Core.Settings,
  Vallenta.FormEditor.Shell.DialogScaling,
  Vallenta.FormEditor.Packages.Discovery,
  Vallenta.FormEditor.Packages.Host;

const
  // Dialog and control geometry, in pixels at 96 DPI, beside the shared values
  // of Shell.DialogScaling.
  ButtonWidth = 80;
  ListButtonWidth = 130;
  DialogWidth = 940;
  DialogHeight = 620;
  // Smallest window size.
  MinDialogWidth = 520;
  MinDialogHeight = 340;
  // Index of the origin column; a row's configured state is held only in
  // this column's text.
  OriginColumn = 3;
  // Index of the path column, which is also the last column; a row's package
  // is identified by this column's text.
  PathColumn = 6;
  // Key below the settings root holding this dialog's size and column widths.
  DialogSettingsKey = 'PackagesDialog';

type
  // Caption and default width, in pixels at 96 DPI, of one list column.
  TColumnSpec = record
    Caption: string;
    Width: Integer;
  end;

const
  // The list columns in display order; OriginColumn and PathColumn index
  // into this array.
  Columns: array [0 .. PathColumn] of TColumnSpec = (
    (Caption: 'Package'; Width: 170),
    (Caption: 'Status'; Width: 120),
    (Caption: 'On palette'; Width: 70),
    (Caption: 'From'; Width: 70),
    (Caption: 'Description'; Width: 210),
    (Caption: 'Note'; Width: 220),
    (Caption: 'Path'; Width: 380));

// The sort must be stable over the configured entries: their order in the
// list is written back as the package load order.
function InReadingOrder(
  const AStatuses: TArray<TPackageStatus>): TArray<TPackageStatus>;
var
  Moved: TPackageStatus;
  I, J: Integer;

  function StandsBefore(const A, B: TPackageStatus): Boolean;
  begin
    if A.Origin <> B.Origin then
      Exit(A.Origin = poExplicit);
    if A.Origin = poExplicit then
      Exit(False);
    Result := CompareText(ExtractFileName(A.Path), ExtractFileName(B.Path)) < 0;
  end;

begin
  Result := Copy(AStatuses);
  for I := 1 to High(Result) do
    for J := I downto 1 do
    begin
      if not StandsBefore(Result[J], Result[J - 1]) then
        Break;
      Moved := Result[J];
      Result[J] := Result[J - 1];
      Result[J - 1] := Moved;
    end;
end;

procedure FillRow(AItem: TListItem; const AStatus: TPackageStatus);
var
  Palette: string;
begin
  if AStatus.PaletteCount > 0 then
    Palette := IntToStr(AStatus.PaletteCount)
  else
    Palette := '';
  AItem.Caption := ExtractFileName(AStatus.Path);
  AItem.Checked := AStatus.State <> psSwitchedOff;
  AItem.SubItems.Clear;
  AItem.SubItems.Add(PackageStateCaptions[AStatus.State]);
  AItem.SubItems.Add(Palette);
  AItem.SubItems.Add(OriginCaptions[AStatus.Origin]);
  AItem.SubItems.Add(AStatus.Description);
  AItem.SubItems.Add(AStatus.Detail);
  AItem.SubItems.Add(AStatus.Path);
end;

procedure FillList(AList: TListView);
var
  Status: TPackageStatus;
begin
  AList.Items.BeginUpdate;
  try
    AList.Items.Clear;
    for Status in InReadingOrder(SurveyPackages) do
      FillRow(AList.Items.Add, Status);
  finally
    AList.Items.EndUpdate;
  end;
end;

function IsConfigured(AItem: TListItem): Boolean;
begin
  Result := (AItem <> nil) and
    SameText(AItem.SubItems[OriginColumn - 1], OriginCaptions[poExplicit]);
end;

function PathOf(AItem: TListItem): string;
begin
  Result := AItem.SubItems[PathColumn - 1];
end;

function SwitchedOffPaths(AList: TListView): TArray<string>;
var
  I: Integer;
begin
  Result := [];
  for I := 0 to AList.Items.Count - 1 do
    if not AList.Items[I].Checked then
      Result := Result + [PathOf(AList.Items[I])];
end;

function ConfiguredPaths(AList: TListView): TArray<string>;
var
  I: Integer;
begin
  Result := [];
  for I := 0 to AList.Items.Count - 1 do
    if IsConfigured(AList.Items[I]) then
      Result := Result + [PathOf(AList.Items[I])];
end;

function InstalledEntry(const APath: string;
  out AEntry: TDiscoveredPackage): Boolean;
var
  Installed: TDiscoveredPackage;
begin
  for Installed in InstalledPackages do
    if SameText(Installed.Path, APath) then
    begin
      AEntry := Installed;
      Exit(True);
    end;
  Result := False;
end;

{ TPackageDialogForm }

class function TPackageDialogForm.DefaultLayout(APPI: Integer): TDialogLayout;
var
  I: Integer;
begin
  Result.Width := MulDiv(DialogWidth, APPI, USER_DEFAULT_SCREEN_DPI);
  Result.Height := MulDiv(DialogHeight, APPI, USER_DEFAULT_SCREEN_DPI);
  SetLength(Result.ColumnWidths, Length(Columns));
  for I := 0 to High(Columns) do
    Result.ColumnWidths[I] := MulDiv(Columns[I].Width, APPI,
      USER_DEFAULT_SCREEN_DPI);
end;

function TPackageDialogForm.Layout: TDialogLayout;
var
  I: Integer;
begin
  Result.Width := ClientWidth;
  Result.Height := ClientHeight;
  SetLength(Result.ColumnWidths, FList.Columns.Count);
  for I := 0 to FList.Columns.Count - 1 do
    Result.ColumnWidths[I] := FList.Columns[I].Width;
end;

procedure TPackageDialogForm.Build(const ALayout: TDialogLayout; APPI: Integer);
var
  OK, Cancel: TButton;
  Added: TListColumn;
  Margin, ControlRow, I: Integer;
begin
  Caption := 'Packages';
  BorderStyle := bsSizeable;
  ScaleNewForm(Self, APPI);
  Constraints.MinWidth := ScaleValue(MinDialogWidth);
  Constraints.MinHeight := ScaleValue(MinDialogHeight);
  ClientWidth := ALayout.Width;
  ClientHeight := ALayout.Height;
  Margin := ScaleValue(DialogMargin);
  ControlRow := ClientHeight - Margin - ScaleValue(ButtonHeight);

  FList := TListView.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(Margin, Margin, ClientWidth - 2 * Margin,
    ScaleValue(ButtonHeight));
  FList.Anchors := [akLeft, akTop, akRight, akBottom];
  FList.ViewStyle := vsReport;
  FList.ReadOnly := True;
  FList.RowSelect := True;
  FList.Checkboxes := True;
  FList.HideSelection := False;
  for I := 0 to High(Columns) do
  begin
    Added := FList.Columns.Add;
    Added.Caption := Columns[I].Caption;
    Added.Width := ALayout.ColumnWidths[I];
  end;
  OnShow := DialogShown;
  OnClose := DialogClosed;

  FAdd := TButton.Create(Self);
  FAdd.Parent := Self;
  FAdd.Caption := '&Add package...';
  FAdd.SetBounds(Margin, ControlRow, ScaleValue(ListButtonWidth),
    ScaleValue(ButtonHeight));
  FAdd.Anchors := [akLeft, akBottom];
  FAdd.OnClick := AddClick;

  FRemove := TButton.Create(Self);
  FRemove.Parent := Self;
  FRemove.Caption := '&Remove package';
  FRemove.SetBounds(2 * Margin + ScaleValue(ListButtonWidth), ControlRow,
    ScaleValue(ListButtonWidth), ScaleValue(ButtonHeight));
  FRemove.Anchors := [akLeft, akBottom];
  FRemove.Enabled := False;
  FRemove.OnClick := RemoveClick;
  FList.OnSelectItem := ListSelected;

  // Created after the list and the Add and Remove row: every resize runs
  // ArrangeNote, which reaches all three once FNote is set.
  FNote := TLabel.Create(Self);
  FNote.Parent := Self;
  FNote.AutoSize := False;
  FNote.WordWrap := True;
  FNote.Caption := 'Every design package the Delphi IDE has installed is ' +
    'loaded, together with the ones listed as configured. These settings ' +
    'belong to VallentaDesigner alone - the IDE keeps the packages it has ' +
    'installed exactly as they are. Changes take effect the next time the ' +
    'designer starts; nothing is loaded or unloaded now.';
  FNote.SetBounds(Margin, ControlRow, ClientWidth - 2 * Margin,
    ScaleValue(ButtonHeight));
  FNote.Anchors := [akLeft, akRight, akBottom];

  OK := TButton.Create(Self);
  OK.Parent := Self;
  OK.Caption := 'OK';
  OK.Default := True;
  OK.ModalResult := mrOk;
  OK.SetBounds(ClientWidth - Margin - ScaleValue(2 * ButtonWidth + ButtonGap),
    ControlRow, ScaleValue(ButtonWidth), ScaleValue(ButtonHeight));
  OK.Anchors := [akRight, akBottom];

  Cancel := TButton.Create(Self);
  Cancel.Parent := Self;
  Cancel.Caption := 'Cancel';
  Cancel.Cancel := True;
  Cancel.ModalResult := mrCancel;
  Cancel.SetBounds(ClientWidth - Margin - ScaleValue(ButtonWidth), ControlRow,
    ScaleValue(ButtonWidth), ScaleValue(ButtonHeight));
  Cancel.Anchors := [akRight, akBottom];

  ArrangeNote;
end;

// The note takes the height its text needs at the current width, directly
// above the OK and Cancel row; the Add and Remove row and the list's lower
// edge follow its top.
procedure TPackageDialogForm.ArrangeNote;
var
  Margin, NoteHeight, NoteTop, RowTop: Integer;
begin
  if FNote = nil then
    Exit;
  Margin := ScaleValue(DialogMargin);
  FNote.Width := ClientWidth - 2 * Margin;
  NoteHeight := WrappedTextHeight(FNote);
  NoteTop := ClientHeight - 2 * Margin - ScaleValue(ButtonHeight) - NoteHeight;
  FNote.SetBounds(Margin, NoteTop, FNote.Width, NoteHeight);
  RowTop := NoteTop - Margin - ScaleValue(ButtonHeight);
  FAdd.Top := RowTop;
  FRemove.Top := RowTop;
  FList.Height := Max(0, RowTop - Margin - FList.Top);
end;

procedure TPackageDialogForm.Resize;
begin
  inherited Resize;
  ArrangeNote;
end;

// A DPI change resizes the form before the new font and CurrentPPI apply, so
// the note is measured again here.
procedure TPackageDialogForm.DoAfterMonitorDpiChanged(OldDPI, NewDPI: Integer);
begin
  inherited DoAfterMonitorDpiChanged(OldDPI, NewDPI);
  ArrangeNote;
end;

function TPackageDialogForm.RowIndexOf(const APath: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FList.Items.Count - 1 do
    if SameText(PathOf(FList.Items[I]), APath) then
      Exit(I);
  Result := -1;
end;

procedure TPackageDialogForm.ShowButtonsFor(AItem: TListItem);
begin
  FRemove.Enabled := IsConfigured(AItem);
end;

procedure TPackageDialogForm.ListSelected(Sender: TObject; AItem: TListItem;
  ASelected: Boolean);
begin
  ShowButtonsFor(FList.Selected);
end;

procedure TPackageDialogForm.AddClick(Sender: TObject);
var
  Chooser: TOpenDialog;
  Index: Integer;
  Item: TListItem;
begin
  Chooser := TOpenDialog.Create(Self);
  try
    Chooser.Title := 'Add a design package';
    Chooser.Filter := 'Design packages (*.bpl)|*.bpl|All files (*.*)|*.*';
    Chooser.Options := Chooser.Options + [ofFileMustExist, ofPathMustExist];
    Chooser.InitialDir := IdeBinDirectory;
    if not Chooser.Execute then
      Exit;
    Index := RowIndexOf(Chooser.FileName);
    if Index >= 0 then
    begin
      Item := FList.Items[Index];
      Item.SubItems[OriginColumn - 1] := OriginCaptions[poExplicit];
    end
    else
    begin
      Item := FList.Items.Add;
      FillRow(Item, InspectCandidate(Chooser.FileName, poExplicit));
    end;
    Item.Selected := True;
    Item.MakeVisible(False);
  finally
    Chooser.Free;
  end;
  ShowButtonsFor(FList.Selected);
end;

procedure TPackageDialogForm.RemoveClick(Sender: TObject);
var
  Item: TListItem;
  Entry: TDiscoveredPackage;
  Status: TPackageStatus;
  Path: string;
begin
  Item := FList.Selected;
  if not IsConfigured(Item) then
    Exit;
  Path := PathOf(Item);
  if InstalledEntry(Path, Entry) then
  begin
    Status := InspectCandidate(Path, poRegistry);
    Status.Description := Entry.Description;
    FillRow(Item, Status);
  end
  else
    Item.Delete;
  ShowButtonsFor(FList.Selected);
end;

procedure TPackageDialogForm.DialogShown(Sender: TObject);
begin
  FillList(FList);
  ShowButtonsFor(FList.Selected);
end;

procedure TPackageDialogForm.DialogClosed(Sender: TObject;
  var AAction: TCloseAction);
var
  Store: TDialogLayoutStore;
begin
  if WindowState <> wsNormal then
    Exit;
  Store := TDialogLayoutStore.Create(SettingsKey(DialogSettingsKey));
  try
    Store.Save(Layout, CurrentPPI);
  finally
    Store.Free;
  end;
end;

function ExecutePackageManager: Boolean;
var
  Dialog: TPackageDialogForm;
  Store: TDialogLayoutStore;
  Target: TMonitor;
  Stored: TDialogLayout;
begin
  Dialog := TPackageDialogForm.CreateNew(nil);
  try
    Target := ShownMonitor(Dialog);
    CenterOn(Dialog, Target);
    Store := TDialogLayoutStore.Create(SettingsKey(DialogSettingsKey));
    try
      Stored := Store.Load(
        TPackageDialogForm.DefaultLayout(Target.PixelsPerInch),
        Target.PixelsPerInch);
    finally
      Store.Free;
    end;
    Dialog.Build(Stored, Target.PixelsPerInch);
    PlaceOn(Dialog, Target);
    Result := Dialog.ShowModal = mrOk;
    if Result then
      Result := WritePackageSettings(SwitchedOffPaths(Dialog.FList),
        ConfiguredPaths(Dialog.FList));
  finally
    Dialog.Free;
  end;
end;

end.
