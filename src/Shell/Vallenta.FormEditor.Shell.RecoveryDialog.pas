// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Shell.RecoveryDialog;

// Modal dialog over the documents an earlier session left unsaved: one row
// per entry, with the buttons Recover, Discard and Close. Built in code with
// no form resource and shown through ShowModal, so main thread only. Reports
// the button pressed and the entries selected; performs no recovery itself.

interface

uses
  Vcl.ComCtrls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vallenta.FormEditor.Core.Recovery;

type
  // Outcome of the dialog: rcNothing when neither Recover nor Discard was
  // pressed.
  TRecoveryChoice = (rcNothing, rcRecover, rcDiscard);

  // The recovery dialog. Made with CreateNew and set up once by Build.
  TRecoveryDialogForm = class(TForm)
  private
    FNote: TLabel;
    FList: TListView;
    FChoice: TRecoveryChoice;
    FRecover: TButton;
    FDiscard: TButton;
    FDismiss: TButton;
    procedure Answer(AChoice: TRecoveryChoice);
    procedure RecoverClick(Sender: TObject);
    procedure DiscardClick(Sender: TObject);
    procedure SelectionChanged(Sender: TObject; AItem: TListItem;
      AChange: TItemChange);
    procedure ArrangeBelowNote;
  protected
    // Measures the note again at the new font and moves what lies below it.
    procedure DoAfterMonitorDpiChanged(OldDPI, NewDPI: Integer); override;
  public
    // Scales the dialog to APPI and places the controls, one row per entry of
    // AEntries with every row selected. The note above the list is as tall as
    // its text needs.
    procedure Build(const AEntries: TArray<TRecoveryEntry>; APPI: Integer);
  end;

// Runs the dialog modally with every row selected to begin with, and returns
// the button pressed together with the entries still selected. AChosen is
// empty when the result is rcNothing.
function ExecuteRecoveryDialog(const AEntries: TArray<TRecoveryEntry>;
  out AChosen: TArray<TRecoveryEntry>): TRecoveryChoice;

implementation

uses
  System.SysUtils,
  System.UITypes,
  Vcl.Controls,
  Vallenta.FormEditor.Shell.DialogScaling;

const
  // Dialog layout, in pixels at 96 DPI, beside the shared values of
  // Shell.DialogScaling.
  ButtonWidth = 90;
  DialogWidth = 660;
  ListHeight = 240;
  // List columns: form file, time of the copy, directory.
  FormColumnWidth = 170;
  TimeColumnWidth = 140;
  DirectoryColumnWidth = 310;

procedure TRecoveryDialogForm.Answer(AChoice: TRecoveryChoice);
begin
  FChoice := AChoice;
  ModalResult := mrOk;
end;

procedure TRecoveryDialogForm.RecoverClick(Sender: TObject);
begin
  Answer(rcRecover);
end;

procedure TRecoveryDialogForm.DiscardClick(Sender: TObject);
begin
  Answer(rcDiscard);
end;

procedure TRecoveryDialogForm.SelectionChanged(Sender: TObject;
  AItem: TListItem; AChange: TItemChange);
begin
  FRecover.Enabled := FList.SelCount > 0;
  FDiscard.Enabled := FRecover.Enabled;
end;

function CapturedText(const AEntry: TRecoveryEntry): string;
begin
  if AEntry.CapturedAt = 0 then
    Exit('(not recorded)');
  Result := DateTimeToStr(AEntry.CapturedAt);
end;

procedure TRecoveryDialogForm.Build(const AEntries: TArray<TRecoveryEntry>;
  APPI: Integer);
var
  Row: TListItem;
  Margin, I: Integer;

  procedure Column(const ACaption: string; AWidth: Integer);
  var
    Added: TListColumn;
  begin
    Added := FList.Columns.Add;
    Added.Caption := ACaption;
    Added.Width := ScaleValue(AWidth);
  end;

  function Button(const ACaption: string; ALeft: Integer): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := Self;
    Result.Caption := ACaption;
    Result.SetBounds(ALeft, 0, ScaleValue(ButtonWidth),
      ScaleValue(ButtonHeight));
  end;

begin
  Caption := 'Vallenta Designer - unsaved work from an earlier session';
  BorderStyle := bsDialog;
  ScaleNewForm(Self, APPI);
  Margin := ScaleValue(DialogMargin);
  ClientWidth := ScaleValue(DialogWidth);

  FNote := TLabel.Create(Self);
  FNote.Parent := Self;
  // AutoSize stays off: the list and the buttons are placed below the note at
  // the height set by ArrangeBelowNote, and AdjustBounds would change that
  // height without moving them.
  FNote.AutoSize := False;
  FNote.WordWrap := True;
  FNote.Caption := 'These forms had unsaved changes when the designer last ' +
    'ended. Recover opens the selected ones with those changes and writes ' +
    'nothing until you save them yourself; Discard throws their copies ' +
    'away. Whatever is left over is offered again next time.';
  FNote.SetBounds(Margin, Margin, ClientWidth - 2 * Margin, 0);

  FList := TListView.Create(Self);
  FList.Parent := Self;
  FList.ViewStyle := vsReport;
  FList.RowSelect := True;
  FList.MultiSelect := True;
  FList.ReadOnly := True;
  FList.HideSelection := False;
  FList.SetBounds(Margin, 0, ClientWidth - 2 * Margin, ScaleValue(ListHeight));
  Column('Form', FormColumnWidth);
  Column('Unsaved since', TimeColumnWidth);
  Column('Where it belongs', DirectoryColumnWidth);

  for I := 0 to High(AEntries) do
  begin
    Row := FList.Items.Add;
    Row.Caption := ExtractFileName(AEntries[I].SourceFile);
    Row.SubItems.Add(CapturedText(AEntries[I]));
    Row.SubItems.Add(ExtractFilePath(AEntries[I].SourceFile));
    Row.Data := Pointer(NativeInt(I));
  end;
  FList.SelectAll;

  FRecover := Button('Recover', Margin);
  FRecover.OnClick := RecoverClick;
  FRecover.Default := True;
  FDiscard := Button('Discard', Margin + ScaleValue(ButtonWidth + ButtonGap));
  FDiscard.OnClick := DiscardClick;
  FDismiss := Button('Close', ClientWidth - Margin - ScaleValue(ButtonWidth));
  FDismiss.Cancel := True;
  FDismiss.ModalResult := mrCancel;
  // The list fires OnChange while rows are added and selected, and
  // SelectionChanged dereferences both buttons, which must exist by then.
  FList.OnChange := SelectionChanged;
  SelectionChanged(FList, nil, ctState);
  ArrangeBelowNote;
end;

// The note takes the height its text needs at its width; the list, the button
// row and the client height follow from it.
procedure TRecoveryDialogForm.ArrangeBelowNote;
var
  Margin, ButtonRow: Integer;
begin
  Margin := ScaleValue(DialogMargin);
  FNote.Height := WrappedTextHeight(FNote);
  FList.Top := FNote.BoundsRect.Bottom + Margin;
  ButtonRow := FList.BoundsRect.Bottom + Margin;
  FRecover.Top := ButtonRow;
  FDiscard.Top := ButtonRow;
  FDismiss.Top := ButtonRow;
  ClientHeight := ButtonRow + ScaleValue(ButtonHeight) + Margin;
end;

procedure TRecoveryDialogForm.DoAfterMonitorDpiChanged(OldDPI, NewDPI: Integer);
begin
  inherited DoAfterMonitorDpiChanged(OldDPI, NewDPI);
  ArrangeBelowNote;
end;

function ExecuteRecoveryDialog(const AEntries: TArray<TRecoveryEntry>;
  out AChosen: TArray<TRecoveryEntry>): TRecoveryChoice;
var
  Dialog: TRecoveryDialogForm;
  Target: TMonitor;
  I: Integer;
begin
  AChosen := nil;
  Dialog := TRecoveryDialogForm.CreateNew(nil);
  try
    Target := ShownMonitor(Dialog);
    CenterOn(Dialog, Target);
    Dialog.Build(AEntries, Target.PixelsPerInch);
    PlaceOn(Dialog, Target);
    Dialog.ShowModal;
    Result := Dialog.FChoice;
    if Result = rcNothing then
      Exit;
    for I := 0 to Dialog.FList.Items.Count - 1 do
      if Dialog.FList.Items[I].Selected then
        AChosen := AChosen + [AEntries[NativeInt(Dialog.FList.Items[I].Data)]];
  finally
    Dialog.Free;
  end;
end;

end.
