// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.DesignTime.IdeModule;

// The IOTAModule stand-in that IOTAModuleServices.CurrentModule answers for
// the document of the current designer. Design packages read the current
// module in their notification listeners without a nil check, so a document
// open in this program needs one, although it is opened without its project.
// Main thread only.

interface

uses
  ToolsAPI;

// Module named AFileName, owned by no project and holding no editors. Calls
// that would close, save, show or rename it are accepted and discarded. A cast
// to an interface it does not implement raises EIntfCastError and is not
// recorded as a refused service.
function CreateDocumentModule(const AFileName: string): IOTAModule;

implementation

uses
  System.Classes;

type
  // The module CreateDocumentModule returns.
  TDocumentModule = class(TInterfacedObject, IOTAModule40, IOTAModule50,
    IOTAModule70, IOTAModule140, IOTAModule)
  private
    FFileName: string;
  public
    constructor Create(const AFileName: string);
    { IOTAModule40 }
    function AddNotifier(const ANotifier: IOTAModuleNotifier): Integer;
    procedure AddToInterface;
    function Close: Boolean;
    function GetFileName: string;
    function GetFileSystem: string;
    function GetModuleFileCount: Integer;
    function GetModuleFileEditor(Index: Integer): IOTAEditor;
    function GetOwnerCount: Integer;
    function GetOwner(Index: Integer): IOTAProject;
    function HasCoClasses: Boolean;
    procedure RemoveNotifier(Index: Integer);
    function Save(ChangeName, ForceSave: Boolean): Boolean;
    procedure SetFileName(const AFileName: string);
    procedure SetFileSystem(const AFileSystem: string);
    { IOTAModule50 }
    function CloseModule(ForceClosed: Boolean): Boolean;
    { IOTAModule70 }
    function GetCurrentEditor: IOTAEditor;
    function GetOwnerModuleCount: Integer;
    function GetOwnerModule(Index: Integer): IOTAModule;
    procedure MarkModified;
    { IOTAModule140 }
    procedure Show;
    procedure ShowFilename(const FileName: string);
    { IOTAModule }
    procedure Refresh(ForceRefresh: Boolean);
    procedure GetAssociatedFilesFromModule(FileList: TStrings);
  end;

function CreateDocumentModule(const AFileName: string): IOTAModule;
begin
  Result := TDocumentModule.Create(AFileName);
end;

{ TDocumentModule }

constructor TDocumentModule.Create(const AFileName: string);
begin
  inherited Create;
  FFileName := AFileName;
end;

function TDocumentModule.AddNotifier(
  const ANotifier: IOTAModuleNotifier): Integer;
begin
  Result := -1;
end;

procedure TDocumentModule.AddToInterface;
begin
end;

function TDocumentModule.Close: Boolean;
begin
  Result := False;
end;

function TDocumentModule.GetFileName: string;
begin
  Result := FFileName;
end;

function TDocumentModule.GetFileSystem: string;
begin
  Result := '';
end;

function TDocumentModule.GetModuleFileCount: Integer;
begin
  Result := 0;
end;

function TDocumentModule.GetModuleFileEditor(Index: Integer): IOTAEditor;
begin
  Result := nil;
end;

function TDocumentModule.GetOwnerCount: Integer;
begin
  Result := 0;
end;

function TDocumentModule.GetOwner(Index: Integer): IOTAProject;
begin
  Result := nil;
end;

function TDocumentModule.HasCoClasses: Boolean;
begin
  Result := False;
end;

procedure TDocumentModule.RemoveNotifier(Index: Integer);
begin
end;

function TDocumentModule.Save(ChangeName, ForceSave: Boolean): Boolean;
begin
  Result := False;
end;

procedure TDocumentModule.SetFileName(const AFileName: string);
begin
end;

procedure TDocumentModule.SetFileSystem(const AFileSystem: string);
begin
end;

function TDocumentModule.CloseModule(ForceClosed: Boolean): Boolean;
begin
  Result := False;
end;

function TDocumentModule.GetCurrentEditor: IOTAEditor;
begin
  Result := nil;
end;

function TDocumentModule.GetOwnerModuleCount: Integer;
begin
  Result := 0;
end;

function TDocumentModule.GetOwnerModule(Index: Integer): IOTAModule;
begin
  Result := nil;
end;

procedure TDocumentModule.MarkModified;
begin
end;

procedure TDocumentModule.Show;
begin
end;

procedure TDocumentModule.ShowFilename(const FileName: string);
begin
end;

procedure TDocumentModule.Refresh(ForceRefresh: Boolean);
begin
end;

procedure TDocumentModule.GetAssociatedFilesFromModule(FileList: TStrings);
begin
end;

end.
