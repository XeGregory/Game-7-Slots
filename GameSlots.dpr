program GameSlots;

uses
  Vcl.Forms,
  SlotsForm in 'SlotsForm.pas' {FormSlots};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TFormSlots, FormSlots);
  Application.Run;
end.
