// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Shell.SaveSettings;

// The save options chosen in the Tools menu, kept below HKEY_CURRENT_USER in
// the settings of this release. One DWORD value per option, 0 or 1. Main
// thread only.

interface

uses
  Vallenta.FormEditor.Streaming.Saver;

type
  // Reads and writes the save options below HKEY_CURRENT_USER. Loading
  // creates no key; the first Save creates it.
  TSaveOptionsStore = class
  private
    FKey: string;
    FLastError: string;
  public
    // AKey is the key path below HKEY_CURRENT_USER, given without a root key.
    constructor Create(const AKey: string);
    // The stored options; an option without a stored value is left out.
    function Load: TSaveOptions;
    // Writes every option, creating the key if needed.
    procedure Save(AOptions: TSaveOptions);
    // Message from the last Load or Save, empty when it succeeded. Neither
    // raises, so this is the only signal of a failure.
    property LastError: string read FLastError;
  end;

const
  // Key below the settings root that holds the save options.
  SaveSettingsKey = 'Save';

implementation

uses
  Winapi.Windows,
  System.SysUtils,
  System.Win.Registry;

const
  // Value names, one per option.
  OptionValues: array [TSaveOption] of string = ('OmitExplicitBounds');

constructor TSaveOptionsStore.Create(const AKey: string);
begin
  inherited Create;
  FKey := AKey;
end;

function TSaveOptionsStore.Load: TSaveOptions;
var
  Registry: TRegistry;
  Option: TSaveOption;
begin
  FLastError := '';
  Result := [];
  try
    Registry := TRegistry.Create(KEY_READ);
    try
      Registry.RootKey := HKEY_CURRENT_USER;
      if not Registry.OpenKeyReadOnly(FKey) then
        Exit;
      for Option := Low(TSaveOption) to High(TSaveOption) do
        if Registry.ValueExists(OptionValues[Option]) and
           (Registry.ReadInteger(OptionValues[Option]) <> 0) then
          Include(Result, Option);
    finally
      Registry.Free;
    end;
  except
    on E: Exception do
    begin
      FLastError := E.Message;
      Result := [];
    end;
  end;
end;

procedure TSaveOptionsStore.Save(AOptions: TSaveOptions);
var
  Registry: TRegistry;
  Option: TSaveOption;
begin
  FLastError := '';
  try
    Registry := TRegistry.Create(KEY_READ or KEY_WRITE);
    try
      Registry.RootKey := HKEY_CURRENT_USER;
      if not Registry.OpenKey(FKey, True) then
      begin
        FLastError := Format('cannot open HKEY_CURRENT_USER\%s', [FKey]);
        Exit;
      end;
      for Option := Low(TSaveOption) to High(TSaveOption) do
        Registry.WriteInteger(OptionValues[Option], Ord(Option in AOptions));
    finally
      Registry.Free;
    end;
  except
    on E: Exception do
      FLastError := E.Message;
  end;
end;

end.
