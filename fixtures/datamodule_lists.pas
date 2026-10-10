unit datamodule_lists;

// Fixture companion. The root classifier reads the ancestor of the root class
// out of this unit; nothing here is compiled or streamed. The uses clause is
// that of the live-test unit the fixture was copied from.

interface

uses
  System.SysUtils,
  System.Classes,
  System.Actions,
  System.ImageList,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.ActnList,
  Vcl.ImgList;

type
  TSampleModule = class(TDataModule)
    Clock: TTimer;
    Actions: TActionList;
    RefreshAction: TAction;
    Images: TImageList;
  end;

var
  SampleModule: TSampleModule;

implementation

{$R *.dfm}

end.
