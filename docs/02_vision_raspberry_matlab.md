# 2. Visión en la Raspberry Pi: 100% MATLAB, webcam y `deploy`

Todo el código que corre en la Raspberry para **ver** la mesa está escrito en MATLAB (`matlab/prueba_stack_rpi.m`). Desde la PC se convierte a un programa nativo de la Raspberry con **MATLAB Coder** (`deploy`). Después corre solo en la Raspberry, **sin MATLAB y sin la PC**.

## Requisitos en la PC

- MATLAB R2026a con **MATLAB Coder**, **Image Processing Toolbox** y **MATLAB Support Package for Raspberry Pi Hardware**.
- La Raspberry registrada en el support package (dirección, usuario y contraseña).

## Compilar y cargar a la Raspberry (`deploy`)

En la ventana de comandos de MATLAB, en la carpeta del archivo:

```matlab
board = targetHardware('Raspberry Pi');
deploy(board, 'prueba_stack_rpi.m')
```

`deploy` traduce el `.m` a C, lo compila **en la Raspberry** y deja el ejecutable en:

```
/home/karen_urquidez/MATLAB_ws/R2026a/prueba_stack_rpi.elf
```

Al terminar, `deploy` corre el programa una vez como administrador (root). Por eso, después de cada `deploy`, se devuelven los archivos al usuario:

```bash
sudo chown -R karen_urquidez ~/Downloads ~/*.ppm ~/*.csv ~/*.txt
```

## Ejecución autónoma

El `.elf` corre directo en la Raspberry, sin MATLAB:

```bash
/home/karen_urquidez/MATLAB_ws/R2026a/prueba_stack_rpi.elf
```

En cada corrida toma una foto nueva con la webcam, procesa todo y escribe las órdenes para el robot. La PC solo se usa para abrir la terminal por SSH.

## Adaptaciones para que MATLAB Coder lo pueda compilar

Varias funciones de MATLAB no se pueden convertir a C. Se reemplazaron por código propio equivalente, todo en MATLAB:

| Original (solo PC) | En la Raspberry |
| --- | --- |
| `webcam` / `snapshot` | `v4l2-ctl` (1280×960, YUYV) llamado con `system`, y conversión YUYV → RGB (BT.601) en MATLAB. |
| `undistortImage` | `quitarDistorsion`: modelo de lente (k1, k2, k3, p1, p2) + `interp2`. |
| `fitgeotrans` / `imwarp` / `transformPointsForward` | `homografia4` (DLT con 4 esquinas) + `rectificar` + `aplicarH`. |
| `regionprops` / `bwboundaries` / `convhull` / `polyarea` / `bwconvhull` | `bwlabel` + `find`, `bwperim`, casco convexo propio (`cascoConvexo`), área por fórmula del zapato. |
| `imgaussfilt` / `imgradientxy` | `imfilter` con `fspecial('gaussian')` y núcleos Sobel. |
| `imread` / `readmatrix` / `fscanf` | `fopen` + `fread` + lector de números propio (`leerNumerosTexto`). |
| `imshow` / `imwrite` | Imágenes `.ppm` (`deteccion_camara.ppm`, `vista_solo_rectangulo.ppm`). |
| `error` / `try-catch` | Mensaje `ERROR: ...` y `return`. |

Las ramas `if coder.target('MATLAB')` permiten correr el mismo archivo en la PC, usando `webcam` y mostrando la imagen en una ventana.

## El algoritmo, paso a paso

### Paso 1: foto
- Captura 1280×960 con `v4l2-ctl`, con exposición y balance de blancos automáticos; descarta 40 cuadros para que la cámara se ajuste.
- **Balance de blancos por software:** el 3% de píxeles más claros (la cinta) se lleva a blanco ajustando cada canal (ganancias entre 0.5 y 3).
- **Corrección de la distorsión del lente** con los parámetros de `~/Downloads/lente_C270.txt`.

### Paso 2: marco blanco → vista plana en mm
- La cinta se busca por **contraste local** (top-hat de `min(R,G,B)`), con un método de respaldo por umbral de blanco.
- Se toma el interior, se verifica que sea **rectangular** (`esRectangular`) y se sacan las 4 esquinas ajustando rectas a cada lado.
- Con las esquinas y la medida real del interior (**373 × 235 mm**) se calcula una homografía. La vista plana usa **3 px/mm** (1119 × 705 px).

### Paso 3: máscaras de color
- **Azul (piezas):** se compara con la madera de **la misma foto** (log(B/G) relativo a la mediana de la madera), solo dentro del marco.
- **Verde (cavidades):** primero el **cuerpo negro** (la mancha oscura más grande, con su casco convexo) y luego el verde solo dentro de él.
- **Limpieza:** se rellenan huecos y se descartan manchas menores a 900 px o mayores a 15 000 px.

### Paso 4: reconocer la figura
- **Solidez** = área / área del casco convexo. Si es menor a **0.88** es **cruz**; los polígonos llenan casi el 100%.
- Si no es cruz: **perfil radial** de 300 puntos del contorno, comparado con polígonos regulares de 3 a 8 lados en 160 orientaciones. Gana el de menor error.
- Sale **"Desconocida"** si el error es mayor a 0.115, si el margen con el segundo lugar es menor a 0.010 o si el centro no cuadra.
- Se guarda el **ángulo** de cada figura: por el ajuste del polígono, o por el gradiente en el caso de la cruz.

### Paso 7: estado del tablero
- Para cada pieza azul se mide qué fracción de un **anillo** de 3 a 12 px alrededor de ella es **negro de verdad**: más oscuro que el 37% del blanco más claro de la foto.
- **Dentro de su cavidad** = centro dentro del cuerpo negro **y** más de 50% del anillo oscuro.
- Cada pieza pendiente se empareja con la cavidad libre **de la misma figura** más cercana.
- Se imprime el estado: cavidades ocupadas, cavidades libres y piezas por acomodar, indicando si cada una tiene o no cavidad libre. Si no falta ninguna, imprime **TERMINADO**.
- Si hay piezas pegadas entre sí (una mancha azul enorme), avisa y **no** declara TERMINADO.

### Pasos 8 y 9: coordenadas del robot y giro
- Centro de la pieza y de la cavidad: píxel de la foto → mm del marco (homografía) → píxel de la vista plana → **XY del robot** con la matriz 3×2 de `~/Downloads/calibracion_robot.csv`.
- Se verifica la ida y vuelta (error menor a 0.1 px) y que todo quede dentro del marco.
- El **ángulo** se pasa al marco del robot transformando dos puntos en la dirección de la figura.
- **Giro** = ángulo de la cavidad − ángulo de la pieza, llevado al giro más corto según la simetría (periodo = 360°/lados; cruz = 90°).
- STACK genera una orden por pieza pendiente, **de la última a la primera**.

## Reglas de seguridad del STACK

STACK mueve todo sin preguntar, así que es estricto. No genera órdenes si:

- no hay piezas azules,
- hay una pieza por acomodar **"Desconocida"**,
- ninguna pieza pendiente tiene cavidad libre de su figura,
- falla cualquier transformación o verificación.

Las piezas sin cavidad libre se quedan en su lugar y se avisa cuáles son.

## Salidas

| Archivo | Lo lee |
| --- | --- |
| `~/Downloads/orden_pick_place.csv` | `codigo_stack.py` |
| `~/Downloads/estado_vision.txt` | `codigo_stack.py` |
| `~/deteccion_camara.ppm`, `~/vista_solo_rectangulo.ppm` | Personas (para revisar la detección) |

Formato completo en [docs/04_comunicacion.md](04_comunicacion.md).
