// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Shell.AlignDialogs;

// Modal dialogs for the group commands: align, same size, tab order and
// creation order. Each dialog is built in code rather than from a form
// resource, runs with ShowModal, and reports the selected values only;
// designed components are read but never modified here. Main thread only.
//
// A dialog is scaled to the DPI of its monitor before the first control is
// placed, and every position is given in pixels at 96 DPI through ScaleValue.
// A position set without it stays unscaled beside a font that is scaled.

interface

uses
  Winapi.Messages,
  System.Classes,
  System.Types,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vallenta.FormEditor.Surface.FormDesigner;

type
  // The order dialog: the listed components are reordered with Up and Down,
  // or by dragging an entry, which moves through the list with the mouse.
  // Made with CreateNew and set up once by Build.
  TOrderDialogForm = class(TForm)
  private
    FList: TListBox;
    // Index of the dragged entry when the drag began; a cancelled drag
    // returns the entry there.
    FDragOrigin: Integer;
    FResized: Boolean;
    procedure WMSizing(var Message: TMessage); message WM_SIZING;
    procedure MoveSelected(ABy: Integer);
    procedure UpClick(Sender: TObject);
    procedure DownClick(Sender: TObject);
    procedure ListMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure ListStartDrag(Sender: TObject; var DragObject: TDragObject);
    procedure ListDragOver(Sender, Source: TObject; X, Y: Integer;
      State: TDragState; var Accept: Boolean);
    procedure ListEndDrag(Sender, Target: TObject; X, Y: Integer);
  public
    // Client size in pixels at APPI for a dialog with no stored size.
    class function DefaultClientSize(APPI: Integer): TSize;
    // Scales the dialog to APPI and places the controls, listing AItems as
    // "Name: ClassName" with the first one selected. AClientSize is in pixels
    // at APPI; the width grows until ADescription fits on one line.
    procedure Build(const ACaption, ADescription: string;
      const AItems: TArray<TComponent>; APPI: Integer; const AClientSize: TSize);
    // The listed components in their current order.
    function Order: TArray<TComponent>;
    // True once the window has been resized with the mouse or the keyboard.
    // A size set in code, and a rescale on a move to a monitor of another
    // DPI, leave it False.
    property Resized: Boolean read FResized;
  end;

// Prompts for a horizontal and a vertical align action, both defaulting to no
// change. False when cancelled, with AHorizontal ahNone and AVertical avNone.
function ExecuteAlignDialog(out AHorizontal: TAlignHorizontal;
  out AVertical: TAlignVertical): Boolean;
// Prompts for the dimensions to take from the primary selection. A dimension
// left unchecked stays smNone, as do both when cancelled.
function ExecuteSizeDialog(out AWidth, AHeight: TSizeMatch): Boolean;
// Prompts for an order over AItems in a TOrderDialogForm. ACaption is the
// window caption, ADescription the label above the list; AOrder returns the
// same instances in the chosen order and is nil when cancelled. A size set by
// resizing the dialog is kept below the settings root for the next call.
function ExecuteOrderDialog(const ACaption, ADescription: string;
  const AItems: TArray<TComponent>; out AOrder: TArray<TComponent>): Boolean;

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Math,
  System.UITypes,
  Vcl.ExtCtrls,
  Vallenta.FormEditor.Core.Settings,
  Vallenta.FormEditor.Shell.Layout,
  Vallenta.FormEditor.Shell.DialogScaling;

const
  // Choice captions, one per alignment value.
  HorizontalCaptions: array [TAlignHorizontal] of string = ('No change',
    'Left sides', 'Centers', 'Right sides', 'Space equally', 'Center in window');
  VerticalCaptions: array [TAlignVertical] of string = ('No change', 'Tops',
    'Middles', 'Bottoms', 'Space equally', 'Center in window');

  // Dialog layout, in pixels at 96 DPI, beside the shared values of
  // Shell.DialogScaling.
  ButtonWidth = 80;
  // Between the description and the list, and between Up and Down.
  ControlGap = 6;
  // Client size of the order dialog without a stored size.
  OrderDialogWidth = 400;
  OrderDialogHeight = 380;
  // Smallest window size of the order dialog.
  MinOrderDialogWidth = 280;
  MinOrderDialogHeight = 220;

  // Key below the settings root holding the order dialog's client size.
  OrderDialogSettingsKey = 'OrderDialog';

type
  // The form built by BuildDialog and its OK and Cancel buttons.
  TDialogParts = record
    Form: TForm;
    OK: TButton;
    Cancel: TButton;
  end;

// mrOk makes the button the default button, mrCancel the cancel button.
function NewButton(AForm: TForm; const ACaption: string;
  AResult: TModalResult): TButton;
begin
  Result := TButton.Create(AForm);
  Result.Parent := AForm;
  Result.Caption := ACaption;
  Result.ModalResult := AResult;
  Result.Default := AResult = mrOk;
  Result.Cancel := AResult = mrCancel;
end;

// ALeft, ATop, AWidth and AHeight are pixels at 96 DPI.
procedure Place(AControl: TControl; ALeft, ATop, AWidth, AHeight: Integer);
var
  Parent: TWinControl;
begin
  Parent := AControl.Parent;
  AControl.SetBounds(Parent.ScaleValue(ALeft), Parent.ScaleValue(ATop),
    Parent.ScaleValue(AWidth), Parent.ScaleValue(AHeight));
end;

{ TOrderDialogForm }

class function TOrderDialogForm.DefaultClientSize(APPI: Integer): TSize;
begin
  Result := TSize.Create(MulDiv(OrderDialogWidth, APPI, USER_DEFAULT_SCREEN_DPI),
    MulDiv(OrderDialogHeight, APPI, USER_DEFAULT_SCREEN_DPI));
end;

procedure TOrderDialogForm.Build(const ACaption, ADescription: string;
  const AItems: TArray<TComponent>; APPI: Integer; const AClientSize: TSize);
var
  Note: TLabel;
  Up, Down, OK, Cancel: TButton;
  Item: TComponent;
  Margin, ListTop, ButtonLeft, ButtonRow: Integer;
begin
  Caption := ACaption;
  BorderStyle := bsSizeable;
  BorderIcons := [biSystemMenu];
  ScaleNewForm(Self, APPI);
  Constraints.MinWidth := ScaleValue(MinOrderDialogWidth);
  Constraints.MinHeight := ScaleValue(MinOrderDialogHeight);
  Margin := ScaleValue(DialogMargin);

  Note := TLabel.Create(Self);
  Note.Parent := Self;
  Note.Caption := ADescription;
  ClientWidth := Max(AClientSize.cx, Note.Width + 2 * Margin);
  ClientHeight := AClientSize.cy;
  Note.AutoSize := False;
  Note.EllipsisPosition := epEndEllipsis;
  Note.SetBounds(Margin, Margin, ClientWidth - 2 * Margin, Note.Height);
  Note.Anchors := [akLeft, akTop, akRight];

  ListTop := Note.Top + Note.Height + ScaleValue(ControlGap);
  ButtonLeft := ClientWidth - Margin - ScaleValue(ButtonWidth);
  ButtonRow := ClientHeight - Margin - ScaleValue(ButtonHeight);

  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(Margin, ListTop, ButtonLeft - 2 * Margin,
    ButtonRow - Margin - ListTop);
  FList.Anchors := [akLeft, akTop, akRight, akBottom];
  FList.OnMouseDown := ListMouseDown;
  FList.OnStartDrag := ListStartDrag;
  FList.OnDragOver := ListDragOver;
  FList.OnEndDrag := ListEndDrag;
  for Item in AItems do
    FList.Items.AddObject(Format('%s: %s', [Item.Name, Item.ClassName]), Item);
  if FList.Count > 0 then
    FList.ItemIndex := 0;

  Up := NewButton(Self, 'Up', mrNone);
  Up.SetBounds(ButtonLeft, ListTop, ScaleValue(ButtonWidth),
    ScaleValue(ButtonHeight));
  Up.Anchors := [akTop, akRight];
  Up.OnClick := UpClick;

  Down := NewButton(Self, 'Down', mrNone);
  Down.SetBounds(ButtonLeft, ListTop + ScaleValue(ButtonHeight + ControlGap),
    ScaleValue(ButtonWidth), ScaleValue(ButtonHeight));
  Down.Anchors := [akTop, akRight];
  Down.OnClick := DownClick;

  OK := NewButton(Self, 'OK', mrOk);
  OK.SetBounds(ButtonLeft - ScaleValue(ButtonGap + ButtonWidth), ButtonRow,
    ScaleValue(ButtonWidth), ScaleValue(ButtonHeight));
  OK.Anchors := [akRight, akBottom];

  Cancel := NewButton(Self, 'Cancel', mrCancel);
  Cancel.SetBounds(ButtonLeft, ButtonRow, ScaleValue(ButtonWidth),
    ScaleValue(ButtonHeight));
  Cancel.Anchors := [akRight, akBottom];
end;

function TOrderDialogForm.Order: TArray<TComponent>;
var
  I: Integer;
begin
  SetLength(Result, FList.Count);
  for I := 0 to FList.Count - 1 do
    Result[I] := TComponent(FList.Items.Objects[I]);
end;

// Sent only while the user drags a border or sizes the window with the
// keyboard; a DPI change resizes the window without it.
procedure TOrderDialogForm.WMSizing(var Message: TMessage);
begin
  FResized := True;
  inherited;
end;

procedure TOrderDialogForm.MoveSelected(ABy: Integer);
var
  Index: Integer;
begin
  Index := FList.ItemIndex;
  if (Index < 0) or (Index + ABy < 0) or (Index + ABy >= FList.Count) then
    Exit;
  FList.Items.Move(Index, Index + ABy);
  FList.ItemIndex := Index + ABy;
end;

procedure TOrderDialogForm.UpClick(Sender: TObject);
begin
  MoveSelected(-1);
end;

procedure TOrderDialogForm.DownClick(Sender: TObject);
begin
  MoveSelected(1);
end;

procedure TOrderDialogForm.ListMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if (Button = mbLeft) and (FList.ItemAtPos(Point(X, Y), True) >= 0) then
    FList.BeginDrag(False);
end;

procedure TOrderDialogForm.ListStartDrag(Sender: TObject;
  var DragObject: TDragObject);
begin
  FDragOrigin := FList.ItemIndex;
end;

// The dragged entry takes the place of the entry under the mouse. The Accept
// answered to dsDragLeave decides whether a drop is accepted, and must stay
// True for the list's own drag.
procedure TOrderDialogForm.ListDragOver(Sender, Source: TObject; X, Y: Integer;
  State: TDragState; var Accept: Boolean);
var
  Target: Integer;
begin
  Accept := (Source = FList) and (FList.ItemIndex >= 0);
  if not Accept or (State = dsDragLeave) then
    Exit;
  if (Y < FList.ItemHeight) and (FList.TopIndex > 0) then
    FList.TopIndex := FList.TopIndex - 1
  else if Y >= FList.ClientHeight - FList.ItemHeight then
    FList.TopIndex := FList.TopIndex + 1;
  Target := EnsureRange(FList.TopIndex + Y div FList.ItemHeight, 0,
    FList.Count - 1);
  if Target <> FList.ItemIndex then
  begin
    FList.Items.Move(FList.ItemIndex, Target);
    FList.ItemIndex := Target;
  end;
end;

// Target is nil when the drag was cancelled or ended outside the list.
procedure TOrderDialogForm.ListEndDrag(Sender, Target: TObject; X, Y: Integer);
begin
  if (Target <> nil) or (FList.ItemIndex < 0) then
    Exit;
  FList.Items.Move(FList.ItemIndex, FDragOrigin);
  FList.ItemIndex := FDragOrigin;
end;

function BuildDialog(const ACaption: string; AWidth, AContentHeight: Integer): TDialogParts;
var
  Form: TForm;
  Target: TMonitor;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.Caption := ACaption;
    Form.BorderStyle := bsDialog;
    Target := ShownMonitor(Form);
    CenterOn(Form, Target);
    ScaleNewForm(Form, Target.PixelsPerInch);
    Form.ClientWidth := Form.ScaleValue(AWidth);
    Form.ClientHeight := Form.ScaleValue(AContentHeight + DialogMargin +
      ButtonHeight + DialogMargin);

    Result.OK := NewButton(Form, 'OK', mrOk);
    Place(Result.OK, AWidth - 2 * ButtonWidth - DialogMargin - ButtonGap,
      AContentHeight + DialogMargin, ButtonWidth, ButtonHeight);

    Result.Cancel := NewButton(Form, 'Cancel', mrCancel);
    Place(Result.Cancel, AWidth - ButtonWidth - DialogMargin,
      AContentHeight + DialogMargin, ButtonWidth, ButtonHeight);
    PlaceOn(Form, Target);
  except
    Form.Free;
    raise;
  end;
  Result.Form := Form;
end;

function ExecuteAlignDialog(out AHorizontal: TAlignHorizontal;
  out AVertical: TAlignVertical): Boolean;
var
  Parts: TDialogParts;
  Horizontal, Vertical: TRadioGroup;
  Caption: string;
begin
  AHorizontal := ahNone;
  AVertical := avNone;
  Parts := BuildDialog('Align', 340, 170);
  try
    Horizontal := TRadioGroup.Create(Parts.Form);
    Horizontal.Parent := Parts.Form;
    Horizontal.Caption := 'Horizontal';
    Place(Horizontal, DialogMargin, DialogMargin, 150, 158);
    for Caption in HorizontalCaptions do
      Horizontal.Items.Add(Caption);
    Horizontal.ItemIndex := 0;

    Vertical := TRadioGroup.Create(Parts.Form);
    Vertical.Parent := Parts.Form;
    Vertical.Caption := 'Vertical';
    Place(Vertical, 178, DialogMargin, 150, 158);
    for Caption in VerticalCaptions do
      Vertical.Items.Add(Caption);
    Vertical.ItemIndex := 0;

    Result := Parts.Form.ShowModal = mrOk;
    if Result then
    begin
      AHorizontal := TAlignHorizontal(Horizontal.ItemIndex);
      AVertical := TAlignVertical(Vertical.ItemIndex);
    end;
  finally
    Parts.Form.Free;
  end;
end;

function ExecuteSizeDialog(out AWidth, AHeight: TSizeMatch): Boolean;
var
  Parts: TDialogParts;
  MatchWidth, MatchHeight: TCheckBox;
  Note: TLabel;
begin
  AWidth := smNone;
  AHeight := smNone;
  Parts := BuildDialog('Same Size', 300, 100);
  try
    Note := TLabel.Create(Parts.Form);
    Note.Parent := Parts.Form;
    Note.Caption := 'Take the size from the component selected last.';
    Note.Left := Parts.Form.ScaleValue(DialogMargin);
    Note.Top := Parts.Form.ScaleValue(DialogMargin);

    MatchWidth := TCheckBox.Create(Parts.Form);
    MatchWidth.Parent := Parts.Form;
    MatchWidth.Caption := 'Same width';
    Place(MatchWidth, DialogMargin, 44, 150, 20);

    MatchHeight := TCheckBox.Create(Parts.Form);
    MatchHeight.Parent := Parts.Form;
    MatchHeight.Caption := 'Same height';
    Place(MatchHeight, DialogMargin, 70, 150, 20);

    Result := Parts.Form.ShowModal = mrOk;
    if Result then
    begin
      if MatchWidth.Checked then
        AWidth := smFromPrimary;
      if MatchHeight.Checked then
        AHeight := smFromPrimary;
    end;
  finally
    Parts.Form.Free;
  end;
end;

function ExecuteOrderDialog(const ACaption, ADescription: string;
  const AItems: TArray<TComponent>; out AOrder: TArray<TComponent>): Boolean;
var
  Dialog: TOrderDialogForm;
  Store: TDialogLayoutStore;
  Layout: TDialogLayout;
  Target: TMonitor;
  Initial: TSize;
begin
  AOrder := nil;
  Store := nil;
  Dialog := TOrderDialogForm.CreateNew(nil);
  try
    Store := TDialogLayoutStore.Create(SettingsKey(OrderDialogSettingsKey));
    Target := ShownMonitor(Dialog);
    CenterOn(Dialog, Target);
    Initial := TOrderDialogForm.DefaultClientSize(Target.PixelsPerInch);
    Layout.Width := Initial.cx;
    Layout.Height := Initial.cy;
    Layout.ColumnWidths := nil;
    Layout := Store.Load(Layout, Target.PixelsPerInch);
    Dialog.Build(ACaption, ADescription, AItems, Target.PixelsPerInch,
      TSize.Create(Layout.Width, Layout.Height));
    PlaceOn(Dialog, Target);
    Result := Dialog.ShowModal = mrOk;
    if Result then
      AOrder := Dialog.Order;
    // Kept only after a resize by the user: Build widens the dialog for a
    // long description, and that width belongs to this call only.
    if (Dialog.WindowState = wsNormal) and Dialog.Resized then
    begin
      Layout.Width := Dialog.ClientWidth;
      Layout.Height := Dialog.ClientHeight;
      Store.Save(Layout, Dialog.CurrentPPI);
    end;
  finally
    Store.Free;
    Dialog.Free;
  end;
end;

end.
