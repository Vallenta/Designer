// VallentaDesigner - standalone DFM editor for form files.
// Part of Vallenta Studio, professional developer tooling for Object Pascal.
// Copyright (c) 2026 Michael Stagge
// SPDX-License-Identifier: MIT
// Released under the MIT license; see the LICENSE file in the project root.

unit Vallenta.FormEditor.Tests.DesignNotifications;

// The design notification listeners registered by the loaded design packages,
// as a selection change on the design surface notifies them. What a run
// checks depends on the installed packages: with no package registering a
// listener, the case passes without calling one.

interface

uses
  DUnitX.TestFramework;

type
  // Every registered listener accepts a selection change without raising.
  [TestFixture]
  TDesignNotificationTests = class
  public
    [Test]
    procedure EveryListenerAcceptsASelectionChange;
  end;

implementation

uses
  System.SysUtils,
  System.StrUtils,
  Vcl.StdCtrls,
  DesignIntf,
  Vallenta.FormEditor.Core.Log,
  Vallenta.FormEditor.Packages.Host,
  Vallenta.FormEditor.Streaming.RootClassifier,
  Vallenta.FormEditor.Streaming.Loader,
  Vallenta.FormEditor.Surface.FormDesigner,
  Vallenta.FormEditor.Tests.Environment;

const
  // Start of the line the package host logs for a listener that raised.
  ListenerFailure = 'a design notification listener failed';

// Listener failures among the entries of ALog from AFirst on.
function ListenerFailures(ALog: TDesignLog; AFirst: Integer): string;
var
  I: Integer;
begin
  Result := '';
  for I := AFirst to ALog.Count - 1 do
    if StartsText(ListenerFailure, ALog[I].Text) then
      Result := Result + sLineBreak + '  ' + FormatLogLine(ALog[I]);
end;

{ TDesignNotificationTests }

procedure TDesignNotificationTests.EveryListenerAcceptsASelectionChange;
var
  Log: TDesignLog;
  Document: TDesignDocument;
  Designer: TFormDesigner;
  Host: IDesigner;
  Button: TButton;
  First: Integer;
begin
  BeginDesignerSession;
  Log := TDesignLog.Create;
  // ReportInto(nil) must run before Log.Free: the package host writes the
  // listener failures into it.
  ReportInto(Log);
  // ReportInto moves in what earlier cases left buffered; only the entries
  // from here on belong to this case.
  First := Log.Count;
  Document := CreateDesignDocument(drForm);
  Designer := TFormDesigner.Create(Document.HostForm, Document.Root, Log);
  try
    Button := TButton.Create(Document.Root);
    Button.Name := 'Button1';
    Button.Parent := Document.HostForm;
    // The listeners are notified only once the hosted designer exists.
    Host := Designer.HostDesigner;
    Assert.IsNotNull(Host, 'the document has no hosted designer');
    Designer.SelectComponent(Button);
    Assert.AreEqual('', ListenerFailures(Log, First),
      'a listener raised on the selection change');
  finally
    Host := nil;
    Designer.Free;
    FreeDesignDocument(Document);
    ReportInto(nil);
    Log.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDesignNotificationTests);

end.
