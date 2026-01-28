unit SlotsForm;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  Vcl.Graphics, System.Types, System.UITypes,
  Vcl.Controls, Vcl.Forms, Vcl.ExtCtrls, Vcl.StdCtrls, System.Math, Vcl.Dialogs;

type
  TFormSlots = class(TForm)
    PaintBox: TPaintBox;
    TimerSpin: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure PaintBoxPaint(Sender: TObject);
    procedure TimerSpinTimer(Sender: TObject);
    procedure PaintBoxMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure FormResize(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  private
    // état des rouleaux : FReels indique l'index du symbole central visible
    FReels: array [0 .. 2] of Integer;
    FSymbols: TArray<string>;

    // flags et compteurs
    FSpinning: Boolean;
    FSpinTicks: Integer;

    // zones UI
    FGameRect: TRect;
    FButtonRect: TRect;

    // boutons de mise (+ / -)
    FBetPlusRect: TRect;
    FBetMinusRect: TRect;

    // animation verticale par rouleau
    FReelOffset: array [0 .. 2] of Integer;
    // offset en pixels (0..symbolHeight-1)
    FReelSpeed: array [0 .. 2] of Integer; // pixels par tick
    FReelStopTick: array [0 .. 2] of Integer;
    // tick où commence la décélération
    FReelActive: array [0 .. 2] of Boolean; // true tant que le rouleau tourne
    FReelStopping: array [0 .. 2] of Boolean;
    // true quand on a demandé l'arrêt progressif

    // crédits / gains
    FCredits: Integer;
    FBet: Integer;
    FLastWin: Integer;

    // animation WIN
    FWinFlashActive: Boolean;
    FWinFlashTicks: Integer;
    FWinFlashMax: Integer;

    // méthodes
    procedure DrawReel(Canvas: TCanvas; const ReelIndex: Integer;
      const R: TRect);
    procedure DrawButton(Canvas: TCanvas; const R: TRect; const Caption: string;
      Pressed: Boolean);
    procedure LayoutRects;
    procedure StartSpin;
    procedure StopSpinImmediate;
    procedure CheckResult;
    procedure TriggerWinFlash;
  end;

var
  FormSlots: TFormSlots;

implementation

{$R *.dfm}

{ ------------------------------------------------------------------
  Initialisation
  ------------------------------------------------------------------ }
procedure TFormSlots.FormCreate(Sender: TObject);
var
  i: Integer;
begin
  // symboles (emojis + caractères) : remplacer '★' par '🔔'
  FSymbols := TArray<string>.Create('♠', '♥', '♦', '♣', '🔔', '7', '🍒');
  Randomize;

  // initialiser rouleaux aléatoirement (index du symbole central)
  for i := 0 to 2 do
    FReels[i] := Random(Length(FSymbols));

  TimerSpin.Interval := 10;
  TimerSpin.Enabled := False;

  // flags
  FSpinning := False;
  FSpinTicks := 0;

  // offsets et vitesses
  for i := 0 to 2 do
  begin
    FReelOffset[i] := 0;
    FReelSpeed[i] := 0;
    FReelStopTick[i] := 0;
    FReelActive[i] := False;
    FReelStopping[i] := False;
  end;

  // crédits et mise
  FCredits := 1000;
  FBet := 10;
  FLastWin := 0;

  // win flash
  FWinFlashActive := False;
  FWinFlashTicks := 0;
  FWinFlashMax := 40;

  DoubleBuffered := True;

  // layout initial et événements
  LayoutRects;
  PaintBox.OnMouseDown := PaintBoxMouseDown;
  OnResize := FormResize;
  PaintBox.Align := alClient;
  OnKeyDown := FormKeyDown;
  KeyPreview := True;

  // init rects boutons de mise
  FBetPlusRect := Rect(0, 0, 0, 0);
  FBetMinusRect := Rect(0, 0, 0, 0);
end;

{ ------------------------------------------------------------------
  Calcul des rectangles (jeu centré dans la PaintBox)
  - Répartition exacte de la largeur entre les 3 rouleaux
  ------------------------------------------------------------------ }
procedure TFormSlots.LayoutRects;
var
  pbW, pbH: Integer;
  margin, btnH, gameW, gameH, centerX, totalH, topY: Integer;
begin
  pbW := PaintBox.Width;
  pbH := PaintBox.Height;
  margin := 16;
  btnH := 48;

  // zone de jeu : largeur raisonnable
  gameW := Min(pbW - 2 * margin, pbH - btnH - 3 * margin);
  if gameW < 120 then
    gameW := pbW - 2 * margin;
  gameH := Max(Trunc(gameW * 0.6), 120); // hauteur suffisante pour 3 symboles

  centerX := pbW div 2;

  // centrer verticalement l'ensemble (zone de jeu + espace + bouton)
  totalH := gameH + margin + btnH;
  topY := Max(margin, (pbH - totalH) div 2);

  FGameRect.Left := centerX - gameW div 2;
  FGameRect.Top := topY;
  FGameRect.Right := FGameRect.Left + gameW;
  FGameRect.Bottom := FGameRect.Top + gameH;

  // bouton centré sous la zone de jeu
  FButtonRect.Left := centerX - (gameW div 3) div 2;
  FButtonRect.Right := centerX + (gameW div 3) div 2;
  FButtonRect.Top := FGameRect.Bottom + margin;
  FButtonRect.Bottom := FButtonRect.Top + btnH;

  // limites
  if FButtonRect.Left < margin then
    FButtonRect.Left := margin;
  if FButtonRect.Right > pbW - margin then
    FButtonRect.Right := pbW - margin;
end;

{ ------------------------------------------------------------------
  Démarrer le spin : initialise vitesses, offsets et ticks d'arrêt
  ------------------------------------------------------------------ }
procedure TFormSlots.StartSpin;
var
  i: Integer;
begin
  if FCredits < FBet then
  begin
    ShowMessage('Crédits insuffisants pour miser ' + IntToStr(FBet));
    Exit;
  end;

  // débiter la mise
  Dec(FCredits, FBet);
  FLastWin := 0;

  // initialisation par rouleau
  FSpinTicks := 0;
  for i := 0 to 2 do
  begin
    FReelOffset[i] := 0;
    FReelSpeed[i] := 8 + Random(8);
    FReelActive[i] := True;
    FReelStopping[i] := False;
    FReelStopTick[i] := 60 + Random(40) + i * 20;
  end;

  FSpinning := True;
  TimerSpin.Enabled := True;
  PaintBox.Invalidate;
end;

{ ------------------------------------------------------------------
  Arrêt immédiat (optionnel) : stoppe tout et snap sur le symbole le plus proche de la ligne
  ------------------------------------------------------------------ }
procedure TFormSlots.StopSpinImmediate;
var
  i: Integer;
  symbolH: Integer;
  nSymbols: Integer;
  advance: Integer;
  offsetVal: Double;
begin
  TimerSpin.Enabled := False;
  FSpinning := False;

  nSymbols := Length(FSymbols);
  symbolH := Max(8, (FGameRect.Height - 20) div 3);

  for i := 0 to 2 do
  begin
    offsetVal := FReelOffset[i];

    if Abs(offsetVal) > 0.0 then
    begin
      advance := Trunc(Floor((offsetVal + symbolH / 2) / symbolH));
      if advance <> 0 then
        FReels[i] := (FReels[i] + advance) mod nSymbols;

      FReelOffset[i] := 0;
    end;

    FReelActive[i] := False;
    FReelStopping[i] := False;
    FReelSpeed[i] := 0;
  end;

  CheckResult;
  PaintBox.Invalidate;
end;

{ ------------------------------------------------------------------
  Timer : met à jour offsets, gère décélération et fin d'animation
  ------------------------------------------------------------------ }
procedure TFormSlots.TimerSpinTimer(Sender: TObject);
var
  i: Integer;
  symbolH: Integer;
  allStopped: Boolean;
begin
  Inc(FSpinTicks);

  symbolH := Max(8, (FGameRect.Height - 20) div 3);

  for i := 0 to 2 do
  begin
    if FReelActive[i] then
    begin
      if (not FReelStopping[i]) and (FSpinTicks >= FReelStopTick[i]) then
        FReelStopping[i] := True;

      if FReelStopping[i] then
      begin
        if FReelSpeed[i] > 2 then
          Dec(FReelSpeed[i], 1)
        else
          FReelSpeed[i] := 2;
      end;

      Inc(FReelOffset[i], FReelSpeed[i]);

      while FReelOffset[i] >= symbolH do
      begin
        Dec(FReelOffset[i], symbolH);
        FReels[i] := (FReels[i] + 1) mod Length(FSymbols);
      end;

      if FReelStopping[i] and (FReelSpeed[i] <= 2) then
      begin
        if FReelOffset[i] = 0 then
        begin
          FReelActive[i] := False;
          FReelStopping[i] := False;
          FReelSpeed[i] := 0;
        end
        else
        begin
          if FReelOffset[i] > (symbolH div 2) then
            FReels[i] := (FReels[i] + 1) mod Length(FSymbols);

          FReelOffset[i] := 0;
          FReelActive[i] := False;
          FReelStopping[i] := False;
          FReelSpeed[i] := 0;
        end;
      end;
    end;
  end;

  // gérer animation WIN si active
  if FWinFlashActive then
  begin
    Inc(FWinFlashTicks);
    if FWinFlashTicks > FWinFlashMax then
    begin
      FWinFlashActive := False;
      FWinFlashTicks := 0;
    end;
  end;

  PaintBox.Invalidate;

  // si tous les rouleaux sont arrêtés, terminer le spin
  allStopped := True;
  for i := 0 to 2 do
    if FReelActive[i] then
    begin
      allStopped := False;
      Break;
    end;

  if allStopped and FSpinning then
  begin
    TimerSpin.Enabled := False;
    FSpinning := False;
    PaintBox.Cursor := crDefault;
    CheckResult;
    PaintBox.Invalidate;
  end;
end;

{ ------------------------------------------------------------------
  Calcul du gain et déclenchement de l'animation WIN
  ------------------------------------------------------------------ }
procedure TFormSlots.CheckResult;
var
  base: Integer;
begin
  // jackpot : 3 symboles identiques (symboles centraux)
  if (FSymbols[FReels[0]] = FSymbols[FReels[1]]) and
    (FSymbols[FReels[1]] = FSymbols[FReels[2]]) then
  begin
    if FSymbols[FReels[0]] = '7' then
      base := 500
    else if FSymbols[FReels[0]] = '🔔' then
      base := 200
    else
      base := 100;

    FLastWin := base * FBet;
    Inc(FCredits, FLastWin);
    TriggerWinFlash;
  end
  else
    FLastWin := 0;
end;

procedure TFormSlots.TriggerWinFlash;
begin
  FWinFlashActive := True;
  FWinFlashTicks := 0;
end;

{ ------------------------------------------------------------------
  Dessin d'un rouleau : affiche 3 symboles (au-dessus, centre, en-dessous)
  - Clipping correct et taille de police adaptée à largeur+hauteur
  ------------------------------------------------------------------ }
procedure TFormSlots.DrawReel(Canvas: TCanvas; const ReelIndex: Integer;
  const R: TRect);
var
  centerIndex, aboveIndex, belowIndex: Integer;
  nSymbols: Integer;
  symbolH: Integer;
  yCenter: Integer;
  s: string;
  txtRect: TRect;
  fontSize: Integer;
  maxFont, minFont: Integer;
  calcRect: TRect;
  flags: Integer;
  xhdc: HDC;
  xsaveDC: Integer;
begin
  nSymbols := Length(FSymbols);
  if nSymbols = 0 then
    Exit;

  // hauteur d'un symbole (trois symboles visibles)
  symbolH := Max(8, R.Height div 3);

  // indices
  centerIndex := FReels[ReelIndex] mod nSymbols;
  aboveIndex := (centerIndex - 1 + nSymbols) mod nSymbols;
  belowIndex := (centerIndex + 1) mod nSymbols;

  // position verticale du centre (avec offset)
  yCenter := R.Top + (R.Height div 2) - (symbolH div 2) + FReelOffset
    [ReelIndex];

  Canvas.Font.Name := 'Segoe UI Emoji';
  Canvas.Font.Color := clBlack;

  maxFont := Max(12, symbolH * 60 div 200); // base
  fontSize := maxFont;
  minFont := 8;

  flags := DT_CENTER or DT_VCENTER or DT_SINGLELINE;

  while fontSize >= minFont do
  begin
    Canvas.Font.Size := fontSize;
    // mesurer le texte pour la case centrale (largeur utile = R.Width - 8)
    calcRect := Rect(0, 0, R.Right - R.Left - 8, symbolH);
    DrawText(Canvas.Handle, PChar(FSymbols[centerIndex]),
      Length(FSymbols[centerIndex]), calcRect, flags or DT_CALCRECT);
    if (calcRect.Right - calcRect.Left) <= (R.Right - R.Left - 8) then
      Break;
    Dec(fontSize);
  end;

  // clipper au rectangle du rouleau pour éviter débordements
  xhdc := Canvas.Handle;
  xsaveDC := SaveDC(xhdc);
  try
    IntersectClipRect(xhdc, R.Left, R.Top, R.Right, R.Bottom);

    // fond et bord
    Canvas.Brush.Color := RGB(250, 250, 250);
    Canvas.FillRect(R);
    Canvas.Pen.Color := RGB(160, 160, 160);
    Canvas.Rectangle(R);

    // dessiner symbole au-dessus
    s := FSymbols[aboveIndex];
    txtRect := Rect(R.Left + 4, yCenter - symbolH, R.Right - 4,
      yCenter - symbolH + symbolH);
    DrawText(xhdc, PChar(s), Length(s), txtRect, flags);

    // zone centrale (contraste)
    Canvas.Brush.Color := RGB(250, 250, 250);
    Canvas.FillRect(Rect(R.Left + 2, yCenter, R.Right - 2, yCenter + symbolH));

    // symbole central (avec la taille calculée)
    Canvas.Font.Size := fontSize;
    s := FSymbols[centerIndex];
    txtRect := Rect(R.Left + 4, yCenter, R.Right - 4, yCenter + symbolH);
    DrawText(xhdc, PChar(s), Length(s), txtRect, flags);

    // symbole en-dessous
    s := FSymbols[belowIndex];
    txtRect := Rect(R.Left + 4, yCenter + symbolH, R.Right - 4,
      yCenter + symbolH + symbolH);
    DrawText(xhdc, PChar(s), Length(s), txtRect, flags);

  finally
    RestoreDC(xhdc, xsaveDC);
  end;
end;

{ ------------------------------------------------------------------
  Dessin du bouton
  ------------------------------------------------------------------ }
procedure TFormSlots.DrawButton(Canvas: TCanvas; const R: TRect;
  const Caption: string; Pressed: Boolean);
var
  txtRect: TRect;
  gradTop, gradBottom: TColor;
begin
  if Pressed then
  begin
    gradTop := RGB(210, 80, 80);
    gradBottom := RGB(170, 50, 50);
  end
  else
  begin
    gradTop := RGB(255, 110, 40);
    gradBottom := RGB(220, 80, 20);
  end;

  Canvas.Brush.Color := gradTop;
  Canvas.FillRect(Rect(R.Left, R.Top, R.Right, R.Top + (R.Height div 2)));
  Canvas.Brush.Color := gradBottom;
  Canvas.FillRect(Rect(R.Left, R.Top + (R.Height div 2), R.Right, R.Bottom));

  Canvas.Pen.Color := RGB(120, 60, 20);
  Canvas.Rectangle(R);

  Canvas.Font.Name := 'Segoe UI';
  Canvas.Font.Size := Max(8, R.Height div 3);
  Canvas.Font.Color := clWhite;
  txtRect := R;
  DrawText(Canvas.Handle, PChar(Caption), Length(Caption), txtRect,
    DT_CENTER or DT_VCENTER or DT_SINGLELINE);
end;

{ ------------------------------------------------------------------
  Paint : dessine l'ensemble (crédits, zone de jeu, rouleaux, ligne centrale, WIN)
  ------------------------------------------------------------------ }
procedure TFormSlots.PaintBoxPaint(Sender: TObject);
var
  i: Integer;
  R: TRect;
  reelWBase, reelW: Integer;
  centerY: Integer;
  sepX: Integer;
  sepRect: TRect;
  txt: string;
  txtSz: TSize;
  winFontSize: Integer;
  winText: string;
  cx, cy: Integer;
  totalW, remainder, xLeft: Integer;
  textX, textY: Integer;
  btnWidth, btnHeight: Integer;
  fontHeight: Integer;
begin
  LayoutRects;

  // fond général
  PaintBox.Canvas.Brush.Color := RGB(245, 245, 250);
  PaintBox.Canvas.FillRect(PaintBox.ClientRect);

  // crédits et mise en haut
  PaintBox.Canvas.Font.Name := 'Segoe UI';
  PaintBox.Canvas.Font.Size := 12;
  PaintBox.Canvas.Font.Color := clBlack;
  txt := 'Crédits: ' + IntToStr(FCredits) + '   Mise: ' + IntToStr(FBet);
  txtSz := PaintBox.Canvas.TextExtent(txt);
  textX := (PaintBox.ClientWidth - txtSz.cx) div 2;
  textY := 8;
  PaintBox.Canvas.TextOut(textX, textY, txt);

  // hauteur du texte (utilisée pour dimensionner les boutons + / -)
  fontHeight := txtSz.cy;

  // dessiner boutons + / - à côté du texte "Mise"
  btnWidth := 24;
  btnHeight := fontHeight;

  // positionner les boutons à droite du texte, verticalement alignés sur le texte
  FBetMinusRect := Rect(textX + txtSz.cx + 8, textY, textX + txtSz.cx + 8 +
    btnWidth, textY + btnHeight);
  FBetPlusRect := Rect(FBetMinusRect.Right + 6, textY, FBetMinusRect.Right + 6 +
    btnWidth, textY + btnHeight);

  DrawButton(PaintBox.Canvas, FBetMinusRect, '-', False);
  DrawButton(PaintBox.Canvas, FBetPlusRect, '+', False);

  if FLastWin > 0 then
  begin
    txt := 'Dernier gain: ' + IntToStr(FLastWin);
    txtSz := PaintBox.Canvas.TextExtent(txt);
    PaintBox.Canvas.Brush.Style := bsClear;
    PaintBox.Canvas.Font.Color := RGB(40, 160, 40);
    PaintBox.Canvas.TextOut((PaintBox.ClientWidth - txtSz.cx) div 2,
      8 + txtSz.cy + 4, txt);
    PaintBox.Canvas.Font.Color := clBlack;
  end;

  // zone de jeu
  PaintBox.Canvas.Brush.Color := RGB(230, 230, 235);
  PaintBox.Canvas.FillRect(FGameRect);

  PaintBox.Canvas.Pen.Color := RGB(150, 150, 160);
  PaintBox.Canvas.Brush.Style := bsClear;
  PaintBox.Canvas.Rectangle(FGameRect);

  // calculer largeur des rouleaux en répartissant le reste
  totalW := FGameRect.Width;
  reelWBase := totalW div 3;
  remainder := totalW - reelWBase * 3;
  xLeft := FGameRect.Left;

  for i := 0 to 2 do
  begin
    reelW := reelWBase;
    if i < remainder then
      Inc(reelW);

    R.Left := xLeft;
    R.Top := FGameRect.Top;
    R.Right := R.Left + reelW;
    R.Bottom := FGameRect.Bottom;
    InflateRect(R, -10, -10);

    DrawReel(PaintBox.Canvas, i, R);

    xLeft := xLeft + reelW;
  end;

  // séparateurs verticaux
  PaintBox.Canvas.Pen.Color := RGB(200, 200, 200);
  PaintBox.Canvas.Pen.Width := 1;
  xLeft := FGameRect.Left;
  for i := 0 to 2 do
  begin
    reelW := reelWBase;
    if i < remainder then
      Inc(reelW);
    xLeft := xLeft + reelW;
    if i < 2 then
    begin
      sepX := xLeft;
      PaintBox.Canvas.MoveTo(sepX, FGameRect.Top + 6);
      PaintBox.Canvas.LineTo(sepX, FGameRect.Bottom - 6);
    end;
  end;

  // ligne de centre
  centerY := (FGameRect.Top + FGameRect.Bottom) div 2;
  PaintBox.Canvas.Pen.Color := RGB(220, 40, 40);
  PaintBox.Canvas.Pen.Width := 3;
  PaintBox.Canvas.MoveTo(FGameRect.Left + 6, centerY);
  PaintBox.Canvas.LineTo(FGameRect.Right - 6, centerY);

  // marqueur central (triangle)
  PaintBox.Canvas.Brush.Color := RGB(220, 40, 40);
  sepRect := Rect((FGameRect.Left + FGameRect.Right) div 2 - 6, centerY - 6,
    (FGameRect.Left + FGameRect.Right) div 2 + 6, centerY + 6);
  PaintBox.Canvas.Polygon([Point(sepRect.Left, sepRect.Bottom),
    Point(sepRect.Right, sepRect.Bottom), Point((sepRect.Left + sepRect.Right)
    div 2, sepRect.Top)]);

  // bouton principal SPIN / STOP
  if FSpinning then
    DrawButton(PaintBox.Canvas, FButtonRect, 'STOP', True)
  else
    DrawButton(PaintBox.Canvas, FButtonRect, 'SPIN 7', False);

  // affichage WIN animé (sans fond coloré, ombre discrète et restauration des styles)
  if FWinFlashActive and (FLastWin > 0) then
  begin
    var
    oldFontName := PaintBox.Canvas.Font.Name;
    var
    oldFontSize := PaintBox.Canvas.Font.Size;
    var
    oldFontColor := PaintBox.Canvas.Font.Color;
    var
    oldFontStyle := PaintBox.Canvas.Font.Style;
    var
    oldBrushStyle := PaintBox.Canvas.Brush.Style;

    try
      PaintBox.Canvas.Brush.Style := bsClear;

      // taille pulsante
      winFontSize := 28 + Round(12 * Abs(Sin(FWinFlashTicks * 0.25)));
      PaintBox.Canvas.Font.Name := 'Segoe UI Black';
      PaintBox.Canvas.Font.Size := winFontSize;
      PaintBox.Canvas.Font.Style := [fsBold];

      // texte principal
      winText := 'WIN! +' + IntToStr(FLastWin);
      txtSz := PaintBox.Canvas.TextExtent(winText);
      cx := (FGameRect.Left + FGameRect.Right) div 2;
      cy := FGameRect.Top + (FGameRect.Height div 3);

      // ombre discrète (offset)
      PaintBox.Canvas.Font.Color := RGB(16, 16, 16);
      PaintBox.Canvas.TextOut(cx - txtSz.cx div 2 + 2,
        cy - txtSz.cy div 2 + 2, winText);

      // texte principal (vert)
      PaintBox.Canvas.Font.Color := RGB(40, 160, 40);
      PaintBox.Canvas.TextOut(cx - txtSz.cx div 2, cy - txtSz.cy div 2,
        winText);

      // petit sous-texte facultatif "Bravo" (centré sous le WIN)
      PaintBox.Canvas.Font.Name := 'Segoe UI';
      PaintBox.Canvas.Font.Size := 12;
      PaintBox.Canvas.Font.Style := [];
      PaintBox.Canvas.Font.Color := RGB(40, 120, 40);
      PaintBox.Canvas.TextOut(cx - PaintBox.Canvas.TextExtent('Bravo').cx div 2,
        cy + txtSz.cy div 2 + 6, 'Bravo');

    finally
      // restaurer les styles précédents
      PaintBox.Canvas.Font.Name := oldFontName;
      PaintBox.Canvas.Font.Size := oldFontSize;
      PaintBox.Canvas.Font.Color := oldFontColor;
      PaintBox.Canvas.Font.Style := oldFontStyle;
      PaintBox.Canvas.Brush.Style := oldBrushStyle;
    end;
  end;

  // reset
  PaintBox.Canvas.Pen.Width := 1;
end;

{ ------------------------------------------------------------------
  Clic souris : bouton SPIN / STOP + boutons mise
  ------------------------------------------------------------------ }
procedure TFormSlots.PaintBoxMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  P: TPoint;
begin
  P := Point(X, Y);

  // boutons de mise + / -
  if PtInRect(FBetPlusRect, P) then
  begin
    // n'augmenter que si la mise suivante est raisonnable par rapport aux crédits
    if FBet < FCredits then
      Inc(FBet, 1);
    PaintBox.Invalidate;
    Exit;
  end
  else if PtInRect(FBetMinusRect, P) then
  begin
    if FBet > 1 then
      Dec(FBet, 1);
    PaintBox.Invalidate;
    Exit;
  end;

  // bouton principal
  if PtInRect(FButtonRect, P) then
  begin
    if not FSpinning then
      StartSpin
    else
      StopSpinImmediate;
    Exit;
  end;
end;

{ ------------------------------------------------------------------
  Raccourci clavier : Espace pour SPIN / STOP
  ------------------------------------------------------------------ }
procedure TFormSlots.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_SPACE then
  begin
    if not FSpinning then
      StartSpin
    else
      StopSpinImmediate;
    Key := 0;
  end;
end;

procedure TFormSlots.FormResize(Sender: TObject);
begin
  LayoutRects;
  PaintBox.Invalidate;
end;

end.
