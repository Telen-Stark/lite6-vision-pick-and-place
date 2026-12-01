function prueba_stack_rpi() %#codegen
% PRUEBA_STACK_RPI  Vision para el Lite 6 en la Raspberry Pi 4 (TODAS las figuras).
%
%   board = targetHardware('Raspberry Pi');
%   deploy(board, 'prueba_stack_rpi.m')
%
% Toma una foto con la C270, encuentra el marco blanco, detecta piezas azules
% y cavidades verdes y, SIN preguntar nada, escribe una orden por pieza
% (de la ultima detectada a la primera) en orden_pick_place.csv.
% Tambien escribe estado_vision.txt: codigo_stack.py solo mueve el robot si
% ahi dice estado=1, codigo=0 y el numero de ordenes = numero de piezas.
% Antes muestra el ESTADO DEL TABLERO: cavidades ocupadas, cavidades libres
% y que piezas faltan (con o sin cavidad libre). Solo se mueven las piezas
% que faltan y SI tienen cavidad libre. Si ya no falta ninguna: TERMINADO.
% Codigos de estado_vision.txt: 9 = trabajando/fallo a medias, 5 = sin foto,
% 1 = sin piezas, 2 = ninguna pieza tiene cavidad libre,
% 3 = pieza por acomodar "Desconocida", 6 = TERMINADO (todas en su cavidad),
% 7 = piezas pegadas entre si (separarlas).
% En estado_vision.txt, "piezas" = piezas que se van a mover.

coder.extrinsic('figure', 'imshow', 'drawnow', 'commandwindow');

%% 1. Parametros
if coder.target('MATLAB')
    carpeta = './';
    carpetaPython = [carpetaUsuarioPC() filesep 'Downloads' filesep 'prueba_ufactory' filesep];
else
    carpeta = '/home/karen_urquidez/';
    carpetaPython = '/home/karen_urquidez/Downloads/';   % Misma carpeta que el Python
end
rutaLenteTxt = [carpetaPython 'lente_C270.txt'];
rutaCompleta = [carpetaPython 'orden_pick_place.csv'];
rutaCalRobot = [carpetaPython 'calibracion_robot.csv'];
rutaVision   = [carpetaPython 'estado_vision.txt'];   % lo lee codigo_stack.py
camaraCalibrada = false;

%% 2. Vaciar la orden anterior (seguridad: nunca reutilizar una orden vieja)
f = fopen(rutaCompleta, 'w');
if f == -1
    fprintf('ERROR: no se puede escribir %s (existe la carpeta?)\n', rutaCompleta);
    return;
end
fprintf(f, ['Figura,X_pick_px,Y_pick_px,X_place_px,Y_place_px,' ...
    'X_pick_robot_mm,Y_pick_robot_mm,X_place_robot_mm,Y_place_robot_mm,' ...
    'Giro_robot_deg,Periodo_deg,Ang_pieza_img_deg,Ang_cavidad_img_deg\n']);
fclose(f);
% Estado "no listo" desde el inicio: si algo falla a medias, el Python
% nunca ve un estado_vision.txt viejo que diga que todo estaba bien.
escribirEstado(rutaVision, 0, 9, 0, 0, 0);

%% 3. Capturar imagen EN VIVO con la C270
if coder.target('MATLAB')
    I = capturarEnMATLAB();
    okCaptura = true;
else
    [I, okCaptura] = capturarC270RPi(carpeta);
end
if ~okCaptura
    escribirEstado(rutaVision, 0, 5, 0, 0, 0);
    return;
end
fprintf('Foto nueva capturada de C270: %.0f x %.0f pixeles.\n', size(I,2), size(I,1));

%% 3A. Quitar distorsion optica de la C270
if coder.target('MATLAB')
    % En la PC: convierte calibracion_lente_C270.mat -> lente_C270.txt
    exportarLenteATexto([carpetaPython 'calibracion_lente_C270.mat'], rutaLenteTxt);
end
[pl, nl] = leerNumerosTexto(rutaLenteTxt, 12);
if nl >= 12
    if pl(11) ~= size(I,1) || pl(12) ~= size(I,2)
        fprintf('ERROR: calibracion de lente para otra resolucion. Repetir con 1280x960.\n');
        return;
    end
    I = quitarDistorsion(I, pl);
    camaraCalibrada = true;
    fprintf('C270: distorsion optica corregida con parametros medidos.\n');
else
    fprintf('AVISO: falta lente_C270.txt; la distorsion del lente sigue SIN corregir.\n');
end

Imax = max(I, [], 3);
fraccionQuemada = sum(double(Imax(:) >= 250)) / numel(Imax);
if fraccionQuemada > 0.10
    fprintf('AVISO: foto sobreexpuesta (%.0f%% de pixeles quemados).\n', ...
        100 * fraccionQuemada);
end

%% 3B. Marco blanco -> vista plana en mm
anchoMM = 373;   % interior del rectangulo de cinta
altoMM  = 235;
pixelesPorMM = 3;
anchoPx = round(anchoMM*pixelesPorMM);
altoPx  = round(altoMM*pixelesPorMM);

[marcoOK, Hm, ~, mascaraInterior] = calibrarMarco(I, anchoMM, altoMM);
if marcoOK
    fprintf('MARCO BLANCO: interior detectado; vista local %.0f x %.0f mm.\n', anchoMM, altoMM);
else
    fprintf('AVISO: no se encontro el marco blanco.\n');
end

%% 4. Mascaras de color adaptativas (relativas a la madera de cada foto)
g7 = fspecial('gaussian', [7 7], 1.5);              % = imgaussfilt(.,1.5)
Ib = imfilter(im2double(I), g7, 'replicate') * 255 + 1;
Rr = Ib(:,:,1);  Gg = Ib(:,:,2);  Bb = Ib(:,:,3);
u = log(Gg ./ Rr);
v = log(Bb ./ Gg);
Vmax = max(Ib, [], 3) / 255;

tmp  = sort(Vmax(:));
p99  = tmp(max(1, round(0.99 * numel(tmp))));
ref  = Vmax > 0.45 * p99;
madera = ref & (Vmax < 0.80 * p99);
du = u - median(u(madera));
dv = v - median(v(madera));

% AZULES (solo dentro del marco)
BW_azul  = ref & (dv > 0.35);
if marcoOK
    BW_azul = BW_azul & mascaraInterior;
end
BW_azul  = imopen(BW_azul,  strel('disk', 2));
BW_azul  = imfill(BW_azul,  'holes');
BW_azul  = bwareaopen(BW_azul,  900);
azulGrande = bwareaopen(BW_azul,  15000);     % piezas pegadas entre si (no se pueden separar)
[~, nAzulGrande] = bwlabel(azulGrande, 8);
BW_azul  = BW_azul  & ~azulGrande;

% CAVIDADES: primero el cuerpo negro, luego el verde dentro de el
HSVverde = rgb2hsv(I);
Hverde = HSVverde(:,:,1);
Sverde = HSVverde(:,:,2);
Vverde = HSVverde(:,:,3);

grisI = im2double(rgb2gray(I));
oscuro = grisI < 0.38;
% Negro "de verdad" (paredes del cuerpo), relativo a lo mas claro de la foto:
% sirve para saber si una pieza azul ya esta dentro de su cavidad.
tmpG = sort(grisI(:));
oscuroCrudo = grisI < 0.37 * tmpG(max(1, round(0.99 * numel(tmpG))));
if marcoOK
    zonaMesa = imdilate(mascaraInterior, strel('disk', 4));
    oscuro = oscuro & zonaMesa;
end
oscuro = imclose(oscuro, strel('disk', 11));
oscuro = bwareaopen(oscuro, 2500);
[Losc, numOsc] = bwlabel(oscuro, 8);
mascaraCuerpo = false(size(oscuro));
if numOsc > 0
    areaCuerpo = 0;
    idxCuerpo = 0;
    for k = 1:numOsc
        a = nnz(Losc == k);
        if a > areaCuerpo
            areaCuerpo = a;
            idxCuerpo = k;
        end
    end
    if areaCuerpo > 0.02*numel(oscuro)
        mascaraCuerpo = cascoConvexoMascara(Losc == idxCuerpo);   % = bwconvhull
        mascaraCuerpo = imerode(mascaraCuerpo, strel('disk', 3));
    end
end

verdeOriginal = ref & (dv < -0.15) & (du > 0.10);
verdeHSV = (Hverde > 0.18) & (Hverde < 0.46) & ...
           (Sverde > 0.16) & (Vverde > 0.24) & ...
           (Gg > 0.98*Rr) & (Gg > 1.06*Bb);
BW_verde = (verdeOriginal | verdeHSV) & mascaraCuerpo;
BW_verde = imclose(BW_verde, strel('disk', 3));
BW_verde = imopen(BW_verde, strel('disk', 1));
BW_verde = imfill(BW_verde, 'holes');
BW_verde = bwareaopen(BW_verde, 900);
BW_verde = BW_verde & ~bwareaopen(BW_verde, 15000);

fprintf('Zona exclusiva de cavidades: %.0f pixeles dentro de la silueta.\n', nnz(mascaraCuerpo));

%% 5. Detectar figuras
% Cada fila de F: [tipo, nVertices, cx, cy, angulo, periodo, etiqueta]
Iout = I;
[Fa, na, Iout] = detectarFiguras(BW_azul,  'b', Iout);
[Fv, nv, Iout] = detectarFiguras(BW_verde, 'g', Iout);

%% 6. Imagen con la deteccion (para revisar)
guardarImagen([carpeta 'deteccion_camara'], Iout);
if marcoOK
    guardarImagen([carpeta 'vista_solo_rectangulo'], ...
        rectificar(Iout, Hm, altoPx, anchoPx, pixelesPorMM));
end
if coder.target('MATLAB')
    figure('Name', 'Deteccion');
    if marcoOK
        imshow(rectificar(Iout, Hm, altoPx, anchoPx, pixelesPorMM));
    else
        imshow(Iout);
    end
    drawnow;
end

%% 7. Estado del tablero (STACK es estricto: si algo no cuadra, no mueve nada)
if na == 0
    fprintf('ERROR: no se detecto ninguna pieza azul.\n');
    escribirEstado(rutaVision, 0, 1, na, nv, 0);
    return;
end
[dentro, fracOscura] = piezasEnCavidad(BW_azul, Fa, na, oscuroCrudo, mascaraCuerpo);
par = emparejarPiezas(Fa, na, Fv, nv, dentro);
[nMover, nConPar, nDescMover] = reportarTablero(Fa, na, Fv, nv, dentro, par, fracOscura, nAzulGrande);
if nMover == 0
    if nAzulGrande > 0
        escribirEstado(rutaVision, 0, 7, 0, nv, 0);    % piezas pegadas: no se puede saber
    else
        escribirEstado(rutaVision, 0, 6, 0, nv, 0);    % TERMINADO (ya se aviso)
    end
    return;
end
if nDescMover > 0
    fprintf('ERROR: hay pieza(s) por acomodar "Desconocida". Revisa la foto; no se mueve nada.\n');
    escribirEstado(rutaVision, 0, 3, 0, nv, 0);
    return;
end
if nConPar == 0
    fprintf('ERROR: ninguna pieza por acomodar tiene cavidad libre de su figura. No se mueve nada.\n');
    escribirEstado(rutaVision, 0, 2, 0, nv, 0);
    return;
end
if nConPar < nMover
    fprintf('AVISO: %.0f pieza(s) sin cavidad libre se quedan donde estan; se mueven las %.0f que si tienen.\n', ...
        nMover - nConPar, nConPar);
end

if coder.target('MATLAB')
    commandwindow;
end

if ~camaraCalibrada
    fprintf('ERROR: no exportar ordenes para robot: primero calibrar lente C270.\n');
    return;
end
if ~marcoOK
    fprintf('ERROR: el rectangulo blanco no se encontro. No se generan ordenes.\n');
    return;
end

%% 8. Matriz camara -> robot (calibracion de 11 puntos)
[vT, nT] = leerNumerosTexto(rutaCalRobot, 6);
if nT ~= 6
    fprintf('ERROR: no se encontro calibracion_robot.csv (o no tiene 3x2 numeros). No exportar movimiento.\n');
    return;
end
Trobot = reshape(vT(1:6), 2, 3)';      % fila por fila, igual que readmatrix
if any(~isfinite(Trobot(:)))
    fprintf('ERROR: calibracion_robot.csv debe ser matriz numerica 3x2.\n');
    return;
end

%% 9. Una orden por pieza, de la ultima a la primera (LIFO)
fprintf('\nSTACK: exportando ordenes para todas las figuras detectadas.\n');
idOrden = 0;
for i = na:-1:1
    if par(i) == 0, continue; end    % ya esta en su cavidad, o no tiene cavidad libre
    centroFigura = Fa(i, 3:4);
    if any(~isfinite(centroFigura)) || any(centroFigura <= 0)
        fprintf('ERROR: centro geometrico invalido en pieza %.0f. No ejecutar Python.\n', i);
        return;
    end
    mejor = par(i);
    idOrden = idOrden + 1;
    final = Fv(mejor, 3:4);

    % Linea de correspondencia en las imagenes
    Iout = pintarLinea(Iout, centroFigura(1), centroFigura(2), final(1), final(2), uint8([255 255 0]), 1);

    % Pieza: camara -> mm -> pixel rectificado (con verificacion de ida y vuelta)
    pLocal = aplicarH(Hm, centroFigura);
    xLocal = pLocal(1);
    yLocal = pLocal(2);
    xRectPx = 0.5 + xLocal * pixelesPorMM;
    yRectPx = 0.5 + yLocal * pixelesPorMM;
    pRep = aplicarH(inv(Hm), [xLocal yLocal]);
    errorCentro = hypot(pRep(1) - centroFigura(1), pRep(2) - centroFigura(2));
    if ~isfinite(errorCentro) || errorCentro > 0.1
        fprintf('ERROR: la transformacion desplazo el centro geometrico. No exportar orden.\n');
        return;
    end
    if ~all(isfinite([xRectPx, yRectPx, xLocal, yLocal])) || ...
       xLocal < 0 || xLocal > anchoMM || yLocal < 0 || yLocal > altoMM || ...
       xRectPx < 1 || xRectPx > anchoPx || yRectPx < 1 || yRectPx > altoPx
        fprintf('ERROR: la pieza queda fuera del rectangulo calibrado. No exportar orden.\n');
        return;
    end

    % Cavidad: camara -> mm -> pixel rectificado
    pPlaceMM = aplicarH(Hm, final);
    xPlaceMM = pPlaceMM(1);
    yPlaceMM = pPlaceMM(2);
    pPlace = [0.5 + xPlaceMM*pixelesPorMM, 0.5 + yPlaceMM*pixelesPorMM];
    pPick  = [xRectPx, yRectPx];
    if any(~isfinite(pPlace)) || xPlaceMM < 0 || xPlaceMM > anchoMM || ...
       yPlaceMM < 0 || yPlaceMM > altoMM
        fprintf('ERROR: cavidad fuera del plano calibrado. No exportar orden.\n');
        return;
    end

    % Pixel rectificado -> XY del robot
    robotPick  = [pPick 1] * Trobot;
    robotPlace = [pPlace 1] * Trobot;
    if any(~isfinite([robotPick robotPlace]))
        fprintf('ERROR: transformacion al robot no finita.\n');
        return;
    end

    % Giro en el marco del ROBOT
    angPieza = Fa(i,5);
    angCavidad = Fv(mejor,5);
    perFigura = Fa(i,6);                 % 360/n; cruz = 90 grados
    if ~all(isfinite([angPieza angCavidad perFigura])) || perFigura <= 0
        fprintf('ERROR: orientacion no valida. No exportar orden.\n');
        return;
    end
    % Los poligonos se miden con Y hacia ABAJO -> se invierten; la Cruz
    % (orientacionGradiente) ya usa Y hacia ARRIBA -> no se invierte.
    angPiezaGeom = angPieza;
    angCavidadGeom = angCavidad;
    if Fa(i,1) ~= 9
        angPiezaGeom = -angPieza;
        angCavidadGeom = -angCavidad;
    end
    [angRobotPieza, ok1]   = orientacionEnRobot(centroFigura, angPiezaGeom, Hm, Trobot, pixelesPorMM);
    [angRobotCavidad, ok2] = orientacionEnRobot(final, angCavidadGeom, Hm, Trobot, pixelesPorMM);
    if ~ok1 || ~ok2
        fprintf('ERROR: no se pudo transformar el angulo al marco robot.\n');
        return;
    end
    % Giro mas corto segun la simetria de la figura
    giroRobotReal = mod(angRobotCavidad - angRobotPieza + perFigura/2, perFigura) - perFigura/2;
    fprintf('ANGULOS ROBOT: pieza %.2f deg | cavidad %.2f deg | giro %.2f deg\n', ...
        angRobotPieza, angRobotCavidad, giroRobotReal);

    % Escribir la orden para Python
    fc = fopen(rutaCompleta, 'a');
    if fc == -1
        fprintf('ERROR: no se pudo abrir orden_pick_place.csv\n');
        return;
    end
    fprintf(fc, '%s,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f\n', ...
        nombreFigura(Fa(i,1)), pPick(1), pPick(2), pPlace(1), pPlace(2), ...
        robotPick(1), robotPick(2), robotPlace(1), robotPlace(2), ...
        giroRobotReal, perFigura, angPieza, angCavidad);
    fclose(fc);
    fprintf('PLAN %.0f: %s | pieza robot (%.2f,%.2f) -> cavidad robot (%.2f,%.2f) | giro %.2f deg\n', ...
        idOrden, nombreFigura(Fa(i,1)), robotPick(1), robotPick(2), robotPlace(1), robotPlace(2), giroRobotReal);
end

% Imagenes finales con las lineas de las ordenes
guardarImagen([carpeta 'deteccion_camara'], Iout);
guardarImagen([carpeta 'vista_solo_rectangulo'], ...
    rectificar(Iout, Hm, altoPx, anchoPx, pixelesPorMM));
if idOrden ~= nConPar
    fprintf('ERROR: solo se generaron %.0f de %.0f ordenes. No ejecutar Python.\n', idOrden, nConPar);
    return;
end
escribirEstado(rutaVision, 1, 0, idOrden, nv, idOrden);
fprintf('STACK listo: %.0f piezas por mover, %.0f ya en su cavidad, %.0f ordenes.\n', ...
    nConPar, na - nMover, idOrden);
end


%% ===================== ESTADO DEL TABLERO =====================

function [dentro, fracOscura] = piezasEnCavidad(BW_azul, Fa, na, oscuroCrudo, mascaraCuerpo)
% Una pieza YA COLOCADA esta dentro de la silueta negra y rodeada de negro
% (las paredes de su cavidad). Una pieza sobre la madera esta rodeada de
% madera clara. Se mide que fraccion de un anillo alrededor de la pieza es
% oscura.
UMBRAL_ANILLO_OSCURO = 0.50;
dentro = false(na, 1);
fracOscura = zeros(na, 1);
L = bwlabel(BW_azul, 8);
alto = size(BW_azul, 1);  ancho = size(BW_azul, 2);
margen = 20;
for p = 1:na
    [ff, cc] = find(L == Fa(p,7));
    if isempty(ff), continue; end
    f1 = max(1, min(ff) - margen);   f2 = min(alto,  max(ff) + margen);
    c1 = max(1, min(cc) - margen);   c2 = min(ancho, max(cc) + margen);
    pieza = (L(f1:f2, c1:c2) == Fa(p,7));
    anillo = imdilate(pieza, strel('disk', 12)) & ~imdilate(pieza, strel('disk', 3));
    osc = oscuroCrudo(f1:f2, c1:c2);
    fracOscura(p) = nnz(anillo & osc) / max(1, nnz(anillo));
    cx = min(ancho, max(1, round(Fa(p,3))));
    cy = min(alto,  max(1, round(Fa(p,4))));
    dentro(p) = mascaraCuerpo(cy, cx) && fracOscura(p) > UMBRAL_ANILLO_OSCURO;
end
end

function [par, usado] = emparejarPiezas(Fa, na, Fv, nv, dentro)
% Para cada pieza que FALTA acomodar busca una cavidad libre de la misma
% figura (la mas cercana), de la ultima pieza a la primera.
% par(p) = numero de cavidad, o 0 si no tiene cavidad libre.
par = zeros(na, 1);
usado = false(nv, 1);
for i = na:-1:1
    if dentro(i) || Fa(i,1) == 0, continue; end
    mejor = 0;
    menorD = inf;
    for j = 1:nv
        if usado(j), continue; end
        if Fa(i,1) ~= Fv(j,1), continue; end
        d = hypot(Fa(i,3) - Fv(j,3), Fa(i,4) - Fv(j,4));
        if d < menorD
            menorD = d;
            mejor = j;
        end
    end
    if mejor > 0
        usado(mejor) = true;
        par(i) = mejor;
    end
end
end

function [nMover, nConPar, nDescMover] = reportarTablero(Fa, na, Fv, nv, dentro, par, fracOscura, nAzulGrande)
% Imprime que cavidades ya estan ocupadas, cuales estan libres y que piezas
% faltan por acomodar (y si tienen o no una cavidad libre de su figura).
nOcupadas = sum(dentro(1:na));
nMover = na - nOcupadas;
nConPar = sum(par(1:na) > 0);
nDescMover = 0;
for p = 1:na
    if ~dentro(p) && Fa(p,1) == 0
        nDescMover = nDescMover + 1;
    end
end

fprintf('\n================ ESTADO DEL TABLERO ================\n');
fprintf('CAVIDADES OCUPADAS (%.0f): ', nOcupadas);
primero = true;
for p = 1:na
    if dentro(p)
        if ~primero, fprintf(', '); end
        fprintf('%s', nombreFigura(Fa(p,1)));
        primero = false;
    end
end
if primero, fprintf('ninguna'); end
fprintf('\n');

nLibres = 0;
for j = 1:nv
    if Fv(j,1) ~= 0, nLibres = nLibres + 1; end
end
fprintf('CAVIDADES LIBRES (%.0f): ', nLibres);
primero = true;
for j = 1:nv
    if Fv(j,1) ~= 0
        if ~primero, fprintf(', '); end
        fprintf('%s', nombreFigura(Fv(j,1)));
        primero = false;
    end
end
if primero, fprintf('ninguna'); end
fprintf('\n');
nDescV = nv - nLibres;
if nDescV > 0
    fprintf('  (%.0f mancha(s) verde(s) "Desconocida": se ignoran)\n', nDescV);
end

fprintf('PIEZAS POR ACOMODAR (%.0f):\n', nMover);
for p = 1:na
    if dentro(p), continue; end
    if Fa(p,1) == 0
        fprintf('  - Desconocida: NO se puede mover (no se reconocio la figura)\n');
    elseif par(p) > 0
        fprintf('  - %s: SI tiene cavidad libre\n', nombreFigura(Fa(p,1)));
    else
        fprintf('  - %s: NO tiene cavidad libre de su figura\n', nombreFigura(Fa(p,1)));
    end
end
fprintf('(anillo oscuro alrededor de cada pieza:');
for p = 1:na
    fprintf(' %s %.0f%%', nombreFigura(Fa(p,1)), 100*fracOscura(p));
end
fprintf(')\n');
fprintf('====================================================\n');

if nAzulGrande > 0
    fprintf('AVISO: %.0f mancha(s) azul(es) demasiado grande(s): piezas pegadas entre si.\n', nAzulGrande);
    fprintf('       Esas piezas NO se cuentan. Separalas y vuelve a correr.\n');
end
if nMover == 0 && nAzulGrande == 0
    fprintf('\n**********************************************************\n');
    fprintf('*  TERMINADO: todas las piezas ya estan en sus cavidades  *\n');
    fprintf('**********************************************************\n\n');
end
end


%% ===================== CAPTURA =====================

function [I, ok] = capturarC270RPi(carpeta)
% Captura 1280x960 de la C270 con v4l2-ctl (formato YUYV sin comprimir) y
% deja la exposicion y el balance de blancos en automatico.
ANCHO = 1280;
ALTO  = 960;
I = zeros(ALTO, ANCHO, 3, 'uint8');
ok = false;
rutaRaw = [carpeta 'captura_c270.yuyv'];
borrarArchivo(rutaRaw);

ejecutarComando('v4l2-ctl -d /dev/video0 --set-fmt-video=width=1280,height=960,pixelformat=YUYV');
% Exposicion y balance de blancos AUTOMATICOS (como en la PC/Mac).
% Con los valores fijos de camara_fija.sh (exposicion 167, 4500 K) la foto
% salia oscura y verdosa. Se descartan ~5 s de cuadros para que se ajuste.
ejecutarComando(['v4l2-ctl -d /dev/video0 -c auto_exposure=3 ' ...
                 '-c white_balance_automatic=1 -c backlight_compensation=0']);
st = ejecutarComando(['v4l2-ctl -d /dev/video0 --stream-mmap --stream-skip=40 ' ...
                      '--stream-count=1 --stream-to=' rutaRaw]);
if st ~= 0
    fprintf('ERROR: v4l2-ctl no pudo capturar de /dev/video0 (esta conectada la C270?).\n');
    return;
end

fid = fopen(rutaRaw, 'r');
if fid == -1
    fprintf('ERROR: no se genero %s\n', rutaRaw);
    return;
end
datos = fread(fid, ANCHO*ALTO*2, 'uint8=>uint8');
fclose(fid);
if numel(datos) ~= ANCHO*ALTO*2
    fprintf('ERROR: la captura no es 1280x960 YUYV (%.0f bytes).\n', double(numel(datos)));
    return;
end

% YUYV (Y0 U Y1 V) -> RGB, BT.601
A = reshape(datos, 2*ANCHO, ALTO)';
Y  = double(A(:, 1:2:end));
U2 = double(A(:, 2:4:end));
V2 = double(A(:, 4:4:end));
idx = ceil((1:ANCHO) / 2);
U = U2(:, idx) - 128;
V = V2(:, idx) - 128;
C = 1.164 * (Y - 16);
I(:,:,1) = uint8(C + 1.596*V);
I(:,:,2) = uint8(C - 0.392*U - 0.813*V);
I(:,:,3) = uint8(C + 2.017*U);

% La C270 en la Raspberry entrega la foto mas OSCURA y AZULADA que MATLAB
% en la PC (la cinta blanca sale gris-azul). Se corrige como un balance de
% blancos: se toman los pixeles mas claros (cinta y papel), que deben ser
% blancos, y se ajusta cada canal para que queden blancos al ~93%.
% Asi los umbrales del codigo (cinta blanca, silueta negra, colores)
% trabajan con una foto parecida a la de la PC.
gris = (double(I(:,:,1)) + double(I(:,:,2)) + double(I(:,:,3))) / 3;
orden = sort(gris(:));
umbral = orden(max(1, round(0.97 * numel(orden))));
sel = gris >= umbral;
if nnz(sel) > 100 && umbral > 20
    canalR = I(:,:,1);  canalG = I(:,:,2);  canalB = I(:,:,3);
    medio = [mean(double(canalR(sel))), mean(double(canalG(sel))), mean(double(canalB(sel)))];
    ganancia = min(3, max(0.5, (0.93 * 255) ./ max(medio, 1)));
    for c = 1:3
        I(:,:,c) = uint8(double(I(:,:,c)) * ganancia(c));
    end
    fprintf('Color corregido: R x%.2f  G x%.2f  B x%.2f\n', ganancia(1), ganancia(2), ganancia(3));
end
ok = true;
end

function I = capturarEnMATLAB()
% Solo en MATLAB (PC): misma captura que el codigo original.
disponibles = webcamlist;
idx = find(contains(lower(disponibles), 'c270'), 1);
if isempty(idx)
    error('No se encontro la C270. Camaras detectadas: %s', strjoin(disponibles, ', '));
end
cam = webcam(disponibles{idx});
if ~any(strcmp(cam.AvailableResolutions, '1280x960'))
    clear cam;
    error('La C270 no ofrece 1280x960. Revisa cam.AvailableResolutions.');
end
cam.Resolution = '1280x960';
pause(2);
for k = 1:5
    I = snapshot(cam);
end
clear cam;
end

function h = carpetaUsuarioPC()
h = getenv('HOME');
if isempty(h), h = getenv('USERPROFILE'); end
end


%% ===================== LENTE / MARCO / HOMOGRAFIA =====================

function exportarLenteATexto(rutaMat, rutaTxt)
% Solo en MATLAB (PC): guarda los parametros de la C270 en texto para la Raspberry.
if ~isfile(rutaMat), return; end
d = load(rutaMat);
if isfield(d, 'cameraParams')
    cp = d.cameraParams;
elseif isfield(d, 'cameraParameters')
    cp = d.cameraParameters;
else
    error('El .mat no contiene cameraParams ni cameraParameters.');
end
if isprop(cp, 'K')
    K = cp.K;
else
    K = cp.IntrinsicMatrix';
end
rd = zeros(1,3);
rd(1:numel(cp.RadialDistortion)) = cp.RadialDistortion;
td = cp.TangentialDistortion;
f = fopen(rutaTxt, 'w');
fprintf(f, '%.12g ', [K(1,1) K(2,2) K(1,3) K(2,3) K(1,2) rd td cp.ImageSize(1) cp.ImageSize(2)]);
fprintf(f, '\n%% fx fy cx cy skew k1 k2 k3 p1 p2 alto ancho\n');
fclose(f);
fprintf('Lente: %s -> %s (copialo a la Raspberry)\n', rutaMat, rutaTxt);
end

function J = quitarDistorsion(I, p)
% Equivale a undistortImage(I, cameraParams, 'OutputView', 'same').
fx = p(1); fy = p(2); cx = p(3); cy = p(4); sk = p(5);
k1 = p(6); k2 = p(7); k3 = p(8); p1 = p(9); p2 = p(10);
alto = size(I,1);  ancho = size(I,2);
[Uo, Vo] = meshgrid(1:ancho, 1:alto);
y = (Vo - cy) / fy;
x = (Uo - cx - sk*y) / fx;
r2 = x.^2 + y.^2;
rad = 1 + k1*r2 + k2*r2.^2 + k3*r2.^3;
xd = x.*rad + 2*p1*x.*y + p2*(r2 + 2*x.^2);
yd = y.*rad + p1*(r2 + 2*y.^2) + 2*p2*x.*y;
ud = fx*xd + sk*yd + cx;
vd = fy*yd + cy;
J = I;
for c = 1:3
    J(:,:,c) = uint8(interp2(double(I(:,:,c)), ud, vd, 'linear', 0));
end
end

function [ok, Hm, esquinas, mascaraInterior] = calibrarMarco(I, anchoMM, altoMM)
% Blanco -> anillo -> hueco interior -> 4 esquinas -> homografia.
% CAMBIO: primero se busca la cinta por CONTRASTE LOCAL (franja clara
% delgada), que no depende de la luz: con luz fuerte de un lado la madera
% iluminada se confundia con la cinta y el rectangulo salia corrido.
% Si eso falla se usa el metodo original. En ambos casos se exige que el
% interior encontrado tenga forma de rectangulo.
ok = false;
Hm = eye(3);
esquinas = zeros(4,2);
mascaraInterior = false(size(I,1), size(I,2));
areaFoto = size(I,1) * size(I,2);

% --- Metodo 1: contraste local (top-hat) de la "blancura" ---
D = im2double(I);
W = min(D, [], 3);                         % la cinta es clara en los 3 canales
T = W - imopen(W, strel('disk', 20));      % resalta franjas claras delgadas
umbralesT = [0.10 0.07 0.05];
for iu = 1:3
    candidato = T > umbralesT(iu);
    candidato = imclose(candidato, strel('disk', 7));
    candidato = bwareaopen(candidato, 300);
    [okM, M] = elegirInterior(candidato, areaFoto);
    if okM
        [esq, okE] = esquinasMarcoOriginal(M);
        if okE && esRectangular(M, esq)
            mascaraInterior = M;
            esquinas = esq;
            ok = true;
            break;
        end
    end
end

% --- Metodo 2 (respaldo): umbral de blanco original ---
if ~ok
    HSVmarco = rgb2hsv(I);
    Smarco = HSVmarco(:,:,2);
    Vmarco = HSVmarco(:,:,3);
    umbrales = [0.72 0.62 0.52];
    for iu = 1:3
        for ir = 1:3
            candidato = (Smarco < 0.35) & (Vmarco > umbrales(iu));
            candidato = cerrarDisco(candidato, ir);        % radios 7, 15, 25
            candidato = bwareaopen(candidato, 300);
            [okM, M] = elegirInterior(candidato, areaFoto);
            if okM
                [esq, okE] = esquinasMarcoOriginal(M);
                if okE && esRectangular(M, esq)
                    mascaraInterior = M;
                    esquinas = esq;
                    ok = true;
                    break;
                end
            end
        end
        if ok, break; end
    end
end
if ~ok
    fprintf('AVISO: no se encontro un rectangulo blanco confiable.\n');
    esquinas = zeros(4,2);
    return;
end

puntosPlanoMM = [0 0; anchoMM 0; anchoMM altoMM; 0 altoMM];
Hm = homografia4(esquinas, puntosPlanoMM);     % = fitgeotrans(...,'projective')
err = 0;
for k = 1:4
    p = aplicarH(Hm, esquinas(k,:));
    err = max(err, hypot(p(1) - puntosPlanoMM(k,1), p(2) - puntosPlanoMM(k,2)));
end
if ~isfinite(err) || err > 5
    fprintf('AVISO: la homografia no reproyecta las cuatro esquinas.\n');
    Hm = eye(3);
    ok = false;
    return;
end
fprintf('Esquinas del marco (px): (%.0f,%.0f) (%.0f,%.0f) (%.0f,%.0f) (%.0f,%.0f)\n', ...
    esquinas(1,1), esquinas(1,2), esquinas(2,1), esquinas(2,2), ...
    esquinas(3,1), esquinas(3,2), esquinas(4,1), esquinas(4,2));
end

function [ok, M] = elegirInterior(candidato, areaFoto)
% Hueco interior mas grande del anillo blanco, con huecos internos rellenos
% (la silueta y las piezas quedan DENTRO del interior).
ok = false;
interior = imfill(candidato, 'holes') & ~candidato;
interior = bwareaopen(interior, 2500);
[Lt, num] = bwlabel(interior, 8);
M = false(size(candidato));
if num == 0, return; end
areas = zeros(num, 1);
rel = zeros(num, 1);
for k = 1:num
    [rr, cc] = find(Lt == k);
    areas(k) = numel(rr);
    w = max(cc) - min(cc) + 1;
    h = max(rr) - min(rr) + 1;
    rel(k) = w / max(h, eps);
end
[~, orden] = sort(areas, 'descend');
for q = 1:num
    k = orden(q);
    if areas(k) > 0.05*areaFoto && rel(k) > 0.5 && rel(k) < 5
        M = imfill(Lt == k, 'holes');
        ok = true;
        return;
    end
end
end

function r = esRectangular(M, esq)
% El interior debe llenar casi exactamente el cuadrilatero de sus esquinas.
aQ = areaPoligono(esq);
r = aQ > 0 && abs(nnz(M) / aQ - 1) < 0.06;
end

function B = cerrarDisco(A, i)
switch i
    case 1,    B = imclose(A, strel('disk', 7));
    case 2,    B = imclose(A, strel('disk', 15));
    otherwise, B = imclose(A, strel('disk', 25));
end
end

function [esquinas, ok] = esquinasMarcoOriginal(mascara)
% Igual que la original; usa los pixeles del borde (bwperim) en vez de
% bwboundaries (el algoritmo no depende del orden de los puntos).
ok = false;
esquinas = zeros(4,2);
[fr, fc] = find(bwperim(mascara, 8));
P = [fc, fr];                                   % [x y]
if size(P,1) < 20, return; end

s1 = P(:,1) + P(:,2);
s2 = P(:,1) - P(:,2);
[~, i1] = min(s1);   % sup-izquierda
[~, i2] = max(s2);   % sup-derecha
[~, i3] = max(s1);   % inf-derecha
[~, i4] = min(s2);   % inf-izquierda
estimadas = P([i1 i2 i3 i4], :);
for a = 1:3
    for b = a+1:4
        if estimadas(a,1) == estimadas(b,1) && estimadas(a,2) == estimadas(b,2)
            return;
        end
    end
end

lineas = zeros(4,3);
diagonal = hypot(max(P(:,1)) - min(P(:,1)), max(P(:,2)) - min(P(:,2)));
tol = max(3, 0.025*diagonal);
usarEstimadas = false;
for k = 1:4
    A = estimadas(k,:);
    C = estimadas(mod(k,4)+1, :);
    vv = C - A;
    L2 = vv(1)^2 + vv(2)^2;
    if L2 < 100, return; end
    t = ((P(:,1) - A(1))*vv(1) + (P(:,2) - A(2))*vv(2)) / L2;
    d = abs((P(:,1) - A(1))*vv(2) - (P(:,2) - A(2))*vv(1)) / sqrt(L2);
    esLado = d < tol & t > 0.15 & t < 0.85;
    Q = P(esLado, :);
    if size(Q,1) < 15
        usarEstimadas = true;
        break;
    end
    centroQ = mean(Q, 1);
    Qc = [Q(:,1) - centroQ(1), Q(:,2) - centroQ(2)];
    [~, ~, V] = svd(Qc, 0);
    dirL = V(:,1);
    normal = [-dirL(2), dirL(1)];
    lineas(k,:) = [normal, -(normal(1)*centroQ(1) + normal(2)*centroQ(2))];
end

if usarEstimadas
    esquinas = estimadas;
else
    for k = 1:4
        ant = mod(k-2, 4) + 1;
        M = [lineas(ant,1:2); lineas(k,1:2)];
        if abs(det(M)) < 0.08
            esquinas = estimadas;
            break;
        end
        esquinas(k,:) = (M \ (-[lineas(ant,3); lineas(k,3)]))';
    end
end

if any(~isfinite(esquinas(:))), return; end
area = areaPoligono(esquinas);
for k = 1:4
    k2 = mod(k,4) + 1;
    if hypot(esquinas(k,1) - esquinas(k2,1), esquinas(k,2) - esquinas(k2,2)) < 25
        return;
    end
end
if area < 0.05*numel(mascara), return; end
ok = true;
end

function Hm = homografia4(src, dst)
% Homografia exacta con 4 puntos [x y] (equivale a fitgeotrans 'projective').
A = zeros(8,8);
b = zeros(8,1);
for k = 1:4
    x = src(k,1); y = src(k,2); X = dst(k,1); Y = dst(k,2);
    A(2*k-1,:) = [x y 1 0 0 0 -X*x -X*y];  b(2*k-1) = X;
    A(2*k,:)   = [0 0 0 x y 1 -Y*x -Y*y];  b(2*k)   = Y;
end
h = A \ b;
Hm = [h(1) h(2) h(3); h(4) h(5) h(6); h(7) h(8) 1];
end

function R = rectificar(I, Hm, altoPx, anchoPx, ppmm)
% Equivale a imwarp(I, tformMarco, 'OutputView', imref2d([altoPx anchoPx],[0 anchoMM],[0 altoMM])).
Hi = inv(Hm);
[Jc, Ir] = meshgrid(1:anchoPx, 1:altoPx);
X = (Jc - 0.5) / ppmm;
Y = (Ir - 0.5) / ppmm;
den = Hi(3,1)*X + Hi(3,2)*Y + Hi(3,3);
U = (Hi(1,1)*X + Hi(1,2)*Y + Hi(1,3)) ./ den;
V = (Hi(2,1)*X + Hi(2,2)*Y + Hi(2,3)) ./ den;
R = zeros(altoPx, anchoPx, 3, 'uint8');
for c = 1:3
    R(:,:,c) = uint8(interp2(double(I(:,:,c)), U, V, 'linear', 0));
end
end

function M = cascoConvexoMascara(BW)
% Equivale a bwconvhull(BW): rellena el casco convexo de la region.
M = false(size(BW));
[fr, fc] = find(bwperim(BW, 8));
if numel(fr) < 3, M = BW; return; end
P = [fc - 0.5, fr; fc + 0.5, fr; fc, fr - 0.5; fc, fr + 0.5];   % [x y]
Hc = cascoConvexo(P);
m = size(Hc, 1);
if m < 3, M = BW; return; end
c1 = max(1, floor(min(Hc(:,1))));  c2 = min(size(BW,2), ceil(max(Hc(:,1))));
f1 = max(1, floor(min(Hc(:,2))));  f2 = min(size(BW,1), ceil(max(Hc(:,2))));
[X, Y] = meshgrid(c1:c2, f1:f2);
dentro = true(size(X));
sgn = sign(areaPoligonoSigno(Hc));
for k = 1:m
    k2 = mod(k, m) + 1;
    cr = (Hc(k2,1) - Hc(k,1)) * (Y - Hc(k,2)) - (Hc(k2,2) - Hc(k,2)) * (X - Hc(k,1));
    dentro = dentro & (sgn * cr >= 0);
end
M(f1:f2, c1:c2) = dentro;
end


%% ===================== ENTRADA / SALIDA =====================

function s = leerLinea(prompt)
% input(prompt,'s') en MATLAB; en la Raspberry lee una linea de la terminal.
if coder.target('MATLAB')
    s = input(prompt, 's');
else
    fprintf('%s', prompt);
    coder.cinclude('<stdio.h>');
    salida  = coder.opaque('FILE *', 'stdout');
    entrada = coder.opaque('FILE *', 'stdin');
    coder.ceval('fflush', salida);
    buf = repmat(char(0), 1, 256);
    coder.ceval('fgets', coder.ref(buf), int32(256), entrada);
    n = 0;
    while n < 256 && buf(n+1) ~= char(0) && buf(n+1) ~= char(10) && buf(n+1) ~= char(13)
        n = n + 1;
    end
    s = buf(1:n);
end
end

function st = ejecutarComando(cmd)
if coder.target('MATLAB')
    st = system(cmd);
else
    coder.cinclude('<stdlib.h>');
    st = int32(0);
    st = coder.ceval('system', [cmd char(0)]);
end
end

function borrarArchivo(ruta)
if coder.target('MATLAB')
    if isfile(ruta), delete(ruta); end
else
    coder.cinclude('<stdio.h>');
    coder.ceval('remove', [ruta char(0)]);
end
end

function [vals, n] = leerNumerosTexto(ruta, maxN)
% Lee hasta maxN numeros de un archivo de texto (reemplaza a fscanf).
vals = zeros(maxN, 1);
n = 0;
fid = fopen(ruta, 'r');
if fid == -1, return; end
b = fread(fid, 8192, 'uint8=>uint8');
fclose(fid);
m = numel(b);
k = 1;
while k <= m && n < maxN
    if b(k) == 37            % '%' -> comentario hasta fin de linea
        while k <= m && b(k) ~= 10
            k = k + 1;
        end
    elseif (b(k) >= 48 && b(k) <= 57) || b(k) == 45 || b(k) == 43 || b(k) == 46
        s = k;
        while k <= m && esCaracterNumero(b(k))
            k = k + 1;
        end
        x = real(str2double(char(b(s:k-1)')));
        if ~isnan(x)
            n = n + 1;
            vals(n) = x;
        end
    else
        k = k + 1;
    end
end
end

function t = esCaracterNumero(c)
t = (c >= 48 && c <= 57) || c == 46 || c == 45 || c == 43 || c == 101 || c == 69;
end

function escribirEstado(ruta, estado, codigo, na, nv, nOrd)
f = fopen(ruta, 'w');
if f == -1, return; end
fprintf(f, 'estado,codigo,piezas,cavidades,ordenes\n');
fprintf(f, '%.0f,%.0f,%.0f,%.0f,%.0f\n', estado, codigo, na, nv, nOrd);
fclose(f);
end

function guardarImagen(rutaBase, I)
% PNG en la PC; PPM en la Raspberry (se abre con el visor de imagenes).
if coder.target('MATLAB')
    imwrite(I, [rutaBase '.png']);
else
    guardarPPM([rutaBase '.ppm'], I);
end
end

function guardarPPM(ruta, I)
fid = fopen(ruta, 'w');
if fid == -1, return; end
fprintf(fid, 'P6\n%.0f %.0f\n255\n', size(I,2), size(I,1));
X = permute(I, [3 2 1]);
fwrite(fid, X(:), 'uint8');
fclose(fid);
end

%% ===================== DIBUJO (sustituye a plot/text) =====================

function I = pintarLinea(I, x1, y1, x2, y2, color, grosor)
alto = size(I,1);  ancho = size(I,2);
if ~all(isfinite([x1 y1 x2 y2])), return; end
n = ceil(max(abs(x2 - x1), abs(y2 - y1))) + 1;
for k = 0:n-1
    if n > 1
        t = k / (n - 1);
    else
        t = 0;
    end
    xc = round(x1 + t*(x2 - x1));
    yc = round(y1 + t*(y2 - y1));
    for df = -grosor:grosor
        for dc = -grosor:grosor
            f = yc + df;  c = xc + dc;
            if f >= 1 && f <= alto && c >= 1 && c <= ancho
                I(f, c, 1) = color(1);
                I(f, c, 2) = color(2);
                I(f, c, 3) = color(3);
            end
        end
    end
end
end

function I = pintarPoligono(I, V, color)
% V: [fila columna]
m = size(V, 1);
for q = 1:m
    q2 = mod(q, m) + 1;
    I = pintarLinea(I, V(q,2), V(q,1), V(q2,2), V(q2,1), color, 1);
end
end

function I = pintarX(I, x, y, tam, color)
I = pintarLinea(I, x - tam, y - tam, x + tam, y + tam, color, 1);
I = pintarLinea(I, x - tam, y + tam, x + tam, y - tam, color, 1);
end


%% ===================== FUNCIONES DE DETECCION (sin cambios de logica) =====================

function nombre = nombreFigura(tipo)
    coder.varsize('nombre', [1 12], [0 1]);
    nombre = 'Desconocida';
    switch tipo
        case 3, nombre = 'Triangulo';
        case 4, nombre = 'Cuadrado';
        case 5, nombre = 'Pentagono';
        case 6, nombre = 'Hexagono';
        case 7, nombre = 'Heptagono';
        case 8, nombre = 'Octagono';
        case 9, nombre = 'Cruz';
    end
end

function [ang, periodo] = orientacionGradiente(mascara, k)
    % imgaussfilt(.,2) + imgradientxy(.,'sobel')
    g9 = fspecial('gaussian', [9 9], 2);
    m = imfilter(double(mascara), g9, 'replicate');
    hy = [-1 -2 -1; 0 0 0; 1 2 1];
    hx = hy.';
    gx = imfilter(m, hx, 'replicate');
    gy = imfilter(m, hy, 'replicate');
    mag = hypot(gx, gy);
    th  = atan2(-gy, gx);
    periodo = 360 / k;
    ang = mod(rad2deg(angle(sum(mag(:) .* exp(1i * k * th(:))))) / k, periodo);
end

function P = aplicarH(H, p)
    q = H * [p(1); p(2); 1];
    P = [q(1) / q(3), q(2) / q(3)];
end

function [F, n, Iout] = detectarFiguras(BW, color, Iout)
    % F: [tipo, nVertices, cx, cy, angulo, periodo, etiqueta de la mancha]
    maxFig = 20;
    F = zeros(maxFig, 7);
    n = 0;

    UMBRAL_ERROR = 0.115;
    MARGEN_MINIMO = 0.010;
    UMBRAL_CRUZ = 0.88;   % antes 0.82: la cruz verde (brazos gruesos) llena ~0.81-0.84; los poligonos llenan >0.95
    MAX_DESVIO_CENTRO = 0.20;

    if color == 'b'
        rgb = uint8([0 0 255]);
    else
        rgb = uint8([0 255 0]);
    end
    alto = size(BW,1);  ancho = size(BW,2);
    margenRec = 12;

    [L, num] = bwlabel(BW, 8);
    for k = 1:num
        if n >= maxFig, break; end
        [ff, cc] = find(L == k);
        area = numel(ff);
        if area < 500, continue; end

        % Centroide de TODA la superficie (= regionprops Centroid)
        cx = mean(cc);
        cy = mean(ff);
        centroMascara = [cx cy];

        % Recorte alrededor de la figura (solo velocidad; mismo resultado)
        f1 = max(1, min(ff) - margenRec);   f2 = min(alto,  max(ff) + margenRec);
        c1 = max(1, min(cc) - margenRec);   c2 = min(ancho, max(cc) + margenRec);
        m0 = (L(f1:f2, c1:c2) == k);

        mascara = imclose(m0, strel('disk', 1));
        mascara = imfill(mascara, 'holes');
        [br, bc] = find(bwperim(mascara, 8));
        if numel(br) < 3, continue; end
        % Casco convexo del contorno (= convhull), en coordenadas globales [fila col]
        hull = cascoConvexo([br + f1 - 1, bc + c1 - 1]);
        if size(hull,1) < 3, continue; end
        areaHull = areaPoligono(hull);
        if areaHull < eps, continue; end
        solidez = area / areaHull;
        esCruz = solidez < UMBRAL_CRUZ;
        vertices = zeros(0, 2);
        coder.varsize('vertices', [Inf 2], [1 0]);
        mejorError = NaN;
        margen = NaN;

        if esCruz
            tipo = 9;
            nV = 12;
            [ang, per] = orientacionGradiente(mascara, 4);
        else
            [tipo, nV, vertices, mejorError, ~, margen, anguloModelo, centroModelo] = ...
                clasificarContornoRegular(hull, centroMascara);
            radioEq = sqrt(area / pi);
            desviacionCentro = hypot(centroModelo(1) - cx, centroModelo(2) - cy);
            if ~isfinite(mejorError) || mejorError > UMBRAL_ERROR || ...
               ~isfinite(margen) || margen < MARGEN_MINIMO || ...
               desviacionCentro > MAX_DESVIO_CENTRO * radioEq
                tipo = 0;
            end
            if tipo == 0
                ang = NaN; per = NaN;
            else
                per = 360 / nV;
                ang = mod(rad2deg(anguloModelo + pi/nV), per);
            end
        end

        n = n + 1;
        F(n,:) = [tipo, nV, cx, cy, ang, per, k];
        fprintf('%s %.0f: %s | vertices=%.0f | error=%.4f | margen=%.4f | centro=(%.1f,%.1f) px\n', ...
            color, n, nombreFigura(tipo), round(nV), mejorError, margen, cx, cy);

        % Dibujo: vertices del modelo (o casco si es cruz), centro y orientacion
        if esCruz
            Iout = pintarPoligono(Iout, hull, rgb);
        else
            Iout = pintarPoligono(Iout, vertices, rgb);
        end
        Iout = pintarX(Iout, cx, cy, 8, uint8([255 0 255]));
        if ~isnan(ang)
            Lr = 0.8*sqrt(area/pi);
            Iout = pintarLinea(Iout, cx, cy, cx + Lr*cosd(ang), cy - Lr*sind(ang), uint8([255 0 0]), 1);
        end
    end
end

function [tipo, nV, mejores, e1, e2, margen, thetaMejor, centro] = ...
         clasificarContornoRegular(hull, centroInicial)
    % AJUSTE DE POLIGONOS REGULARES MEDIANTE PERFIL RADIAL (sin cambios).
    tipo = 0; nV = 0;
    mejores = zeros(0, 2);
    coder.varsize('mejores', [Inf 2], [1 0]);
    e1 = inf; e2 = inf; margen = 0; thetaMejor = NaN;
    centro = centroInicial;

    xy = [hull(:,2), hull(:,1)];
    xy2 = xy([2:end 1], :);
    longitudes = hypot(xy2(:,1) - xy(:,1), xy2(:,2) - xy(:,2));
    perimetro = sum(longitudes);
    if perimetro <= 0, return; end
    d = [0; cumsum(longitudes)];
    t = (0:299)' * (perimetro / 300);           % = linspace(0,perimetro,301) sin el ultimo
    puntos = [interp1(d, [xy(:,1); xy(1,1)], t, 'linear'), ...
              interp1(d, [xy(:,2); xy(1,2)], t, 'linear')];

    v = [puntos(:,1) - centro(1), puntos(:,2) - centro(2)];
    angulos = atan2(v(:,2), v(:,1));
    radios = hypot(v(:,1), v(:,2));
    if any(radios < 1) || ~all(isfinite(radios)), return; end
    promedioRadio = mean(radios);
    errores = inf(6,1);
    fases = nan(6,1);
    apotemas = nan(6,1);
    muestrasFase = 160;

    for lados = 3:8
        periodo = 2*pi/lados;
        orientaciones = (0:muestrasFase-1) * (periodo/muestrasFase);
        delta = mod(bsxfun(@minus, angulos, orientaciones) + periodo/2, periodo) - periodo/2;
        q = 1 ./ cos(delta);
        apot = sum(bsxfun(@times, radios, q), 1) ./ sum(q.^2, 1);
        esperados = bsxfun(@times, q, apot);
        residuos = bsxfun(@minus, radios, esperados);
        err = sqrt(mean(residuos.^2, 1)) / max(promedioRadio, eps);
        [errores(lados-2), ind] = min(err);
        fases(lados-2) = orientaciones(ind);
        apotemas(lados-2) = apot(ind);
    end

    [ordenados, ids] = sort(errores);
    e1 = ordenados(1);
    e2 = ordenados(2);
    margen = e2 - e1;
    nV = ids(1) + 2;
    tipo = nV;
    thetaMejor = fases(ids(1));
    radioModelo = apotemas(ids(1)) / cos(pi/nV);

    tVert = thetaMejor + pi/nV + (0:nV-1)' * (2*pi/nV);
    X = centro(1) + radioModelo*cos(tVert);
    Y = centro(2) + radioModelo*sin(tVert);
    mejores = [Y, X];
end


function [angRobot, ok] = orientacionEnRobot(pImagen, angImagen, Hm, Trobot, pixelesPorMM)
% Igual que la original: dos puntos cercanos en la direccion de la figura
% se pasan a pixeles rectificados y luego al marco XY del robot.
separacion = 8.0;                         % pixeles originales
v = [cosd(angImagen), -sind(angImagen)];
p2 = [pImagen(1) + separacion*v(1), pImagen(2) + separacion*v(2)];
mm1 = aplicarH(Hm, pImagen);
mm2 = aplicarH(Hm, p2);
px1 = [0.5 + pixelesPorMM*mm1(1), 0.5 + pixelesPorMM*mm1(2), 1];
px2 = [0.5 + pixelesPorMM*mm2(1), 0.5 + pixelesPorMM*mm2(2), 1];
r1 = px1 * Trobot;
r2 = px2 * Trobot;
delta = r2 - r1;
ok = all(isfinite(delta)) && hypot(delta(1), delta(2)) >= 1e-6;
angRobot = 0;
if ok
    angRobot = atan2d(delta(2), delta(1));
end
end


%% ===================== GEOMETRIA (sustituye convhull / polyarea) =====================

function Hq = cascoConvexo(P)
% Casco convexo (monotone chain), quita colineales. P: m x 2.
Ps = sortrows(P);
m = size(Ps, 1);
Hh = zeros(2*m + 1, 2);
k = 0;
for i = 1:m
    while k >= 2 && giro2D(Hh(k-1,:), Hh(k,:), Ps(i,:)) <= 0
        k = k - 1;
    end
    k = k + 1;
    Hh(k,:) = Ps(i,:);
end
t = k + 1;
for i = m-1:-1:1
    while k >= t && giro2D(Hh(k-1,:), Hh(k,:), Ps(i,:)) <= 0
        k = k - 1;
    end
    k = k + 1;
    Hh(k,:) = Ps(i,:);
end
Hq = Hh(1:max(k-1, 1), :);
end

function z = giro2D(o, a, b)
z = (a(1) - o(1))*(b(2) - o(2)) - (a(2) - o(2))*(b(1) - o(1));
end

function A = areaPoligono(P)
A = abs(areaPoligonoSigno(P));
end

function A = areaPoligonoSigno(P)
m = size(P,1);
s = 0;
for k = 1:m
    k2 = mod(k, m) + 1;
    s = s + P(k,1)*P(k2,2) - P(k2,1)*P(k,2);
end
A = s / 2;
end


