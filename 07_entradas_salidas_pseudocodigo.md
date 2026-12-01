# 7. Entradas, salidas y pseudocódigo

## El sistema completo

| | Qué es | Formato |
| --- | --- | --- |
| **Entrada** | Foto en vivo de la mesa | Webcam C270, 1280 × 960 px, YUYV |
| **Entrada** | Parámetros del lente | `lente_C270.txt` (12 números) |
| **Entrada** | Matriz cámara → robot | `calibracion_robot.csv` (3 × 2 números) |
| **Entrada** | Medida del marco blanco | 373 × 235 mm (constante en el código) |
| **Entrada** | Posición actual del robot | La lee el Python por Ethernet (SDK xArm) |
| **Salida** | Estado del tablero | Texto en la terminal: ocupadas, libres, por acomodar o TERMINADO |
| **Salida** | Órdenes para el robot | `orden_pick_place.csv`: una fila por pieza |
| **Salida** | Señal de listo | `estado_vision.txt`: estado y código |
| **Salida** | Imágenes para revisar | `deteccion_camara.ppm`, `vista_solo_rectangulo.ppm` |
| **Salida** | Movimiento del robot | Cada pieza termina en su cavidad, girada; el robot acaba en Home |

## Entradas y salidas de cada parte

### Visión (MATLAB, `prueba_stack_rpi.m`)

| Función | Entrada | Salida |
| --- | --- | --- |
| `capturarC270RPi` | Cámara `/dev/video0` | Imagen RGB 960 × 1280 × 3, con balance de blancos |
| `quitarDistorsion` | Imagen + 10 parámetros del lente | Imagen sin distorsión |
| `calibrarMarco` | Imagen, 373 mm, 235 mm | ¿Encontrado?, homografía H (3 × 3), máscara del interior |
| (máscaras de color) | Imagen + máscara del interior | `BW_azul` (piezas), `BW_verde` (cavidades), cuerpo negro |
| `detectarFiguras` | Máscara binaria | Tabla F: figura, vértices, centro (x, y), ángulo, periodo |
| `clasificarContornoRegular` | Contorno convexo + centro | Figura (3 a 8 lados), error, margen, ángulo |
| `piezasEnCavidad` | Piezas + negro "de verdad" + cuerpo | Para cada pieza: ¿ya está en su cavidad? |
| `emparejarPiezas` | Piezas, cavidades, ¿ya colocada? | Para cada pieza pendiente: su cavidad (o 0 si no hay) |
| `reportarTablero` | Lo anterior | Texto del estado del tablero; cuántas faltan |
| `aplicarH` | H y un punto (px) | El punto en mm |
| `orientacionEnRobot` | Punto, ángulo en la imagen, H, matriz del robot | Ángulo en el marco del robot |
| `escribirEstado` | estado, código, cantidades | `estado_vision.txt` |

### Control (Python, `codigo_stack.py`)

| Función | Entrada | Salida |
| --- | --- | --- |
| `leer_ordenes` | `orden_pick_place.csv`, `estado_vision.txt` | Lista de órdenes validadas, o un error si no están completas |
| `check_xy` | X, Y del robot | Error si está a más de 425 mm de la base |
| `mover` | Posición destino (x, y, z, roll, pitch, yaw), velocidad | El robot en esa posición, o un error si difiere más de 3 mm |
| `gripper` | Abrir / cerrar | El gripper abierto o cerrado |
| `main` | Órdenes + `--mover` | Plan en pantalla, o todas las piezas acomodadas y el robot en Home |

## Pseudocódigo

### Visión (MATLAB en la Raspberry)

```text
ALGORITMO VisionStack
ENTRADA: cámara, lente_C270.txt, calibracion_robot.csv
SALIDA:  orden_pick_place.csv, estado_vision.txt, estado del tablero en pantalla

  vaciar orden_pick_place.csv (solo encabezado)
  escribir estado_vision = (0, 9)                 // "trabajando"

  I <- foto de la cámara (1280 x 960)
  SI no hay foto ENTONCES estado_vision = (0, 5); TERMINAR
  I <- balance_de_blancos(I)
  I <- quitar_distorsion(I, lente)

  (marcoOK, H, interior) <- calibrar_marco(I, 373 mm, 235 mm)

  azul  <- pixeles mucho mas azules que la madera, dentro del interior
  cuerpo <- mancha oscura mas grande (casco convexo)
  verde <- pixeles verdes dentro del cuerpo
  limpiar azul y verde (rellenar huecos, quitar manchas < 900 o > 15000 px)

  piezas    <- detectar_figuras(azul)
  cavidades <- detectar_figuras(verde)

  SI no hay piezas ENTONCES estado_vision = (0, 1); TERMINAR
  PARA cada pieza p HACER
      colocada[p] <- centro de p dentro del cuerpo Y mas de 50% de negro alrededor
  par <- emparejar(piezas, cavidades, colocada)
  mostrar estado del tablero

  SI no falta ninguna pieza ENTONCES
      mostrar "TERMINADO"; estado_vision = (0, 6); TERMINAR
  SI alguna pieza pendiente es "Desconocida" ENTONCES estado_vision = (0, 3); TERMINAR
  SI ninguna pieza pendiente tiene par ENTONCES estado_vision = (0, 2); TERMINAR

  T <- leer calibracion_robot.csv (3 x 2)
  PARA p DESDE la ultima pieza HASTA la primera HACER
      SI par[p] = 0 ENTONCES CONTINUAR
      c <- par[p]
      pick  <- [ pixel_plano(H, centro de p) , 1 ] * T      // XY del robot
      place <- [ pixel_plano(H, centro de c) , 1 ] * T
      giro  <- angulo_robot(c) - angulo_robot(p)
      giro  <- llevar giro a [-periodo/2, periodo/2]       // giro mas corto
      agregar fila (figura, pick, place, giro) a orden_pick_place.csv

  estado_vision = (1, 0)                          // "listo"
FIN
```

### Reconocer una figura

```text
FUNCION clasificar(mancha)
  solidez <- area(mancha) / area(casco convexo de la mancha)
  SI solidez < 0.88 ENTONCES DEVOLVER Cruz (angulo por gradiente)

  r[1..300] <- distancia del centro a 300 puntos del contorno
  PARA lados DESDE 3 HASTA 8 HACER
      PARA 160 orientaciones HACER
          error <- diferencia entre r y un poligono regular de "lados" lados
      mejor_error[lados] <- el menor de esos errores
  ganador <- lados con menor error; margen <- segundo menor - menor
  SI error > 0.115 O margen < 0.010 O centro no cuadra ENTONCES DEVOLVER Desconocida
  DEVOLVER ganador, angulo
FIN
```

### Emparejar piezas con cavidades

```text
FUNCION emparejar(piezas, cavidades, colocada)
  usada[todas las cavidades] <- falso
  PARA p DESDE la ultima pieza HASTA la primera HACER
      SI colocada[p] O p es Desconocida ENTONCES par[p] <- 0; CONTINUAR
      par[p] <- cavidad c no usada, de la MISMA figura, mas cercana a p (o 0)
      SI par[p] > 0 ENTONCES usada[par[p]] <- verdadero
  DEVOLVER par
FIN
```

### Control del robot (Python en la Raspberry)

```text
ALGORITMO ControlStack
ENTRADA: orden_pick_place.csv, estado_vision.txt, robot por Ethernet
SALIDA:  piezas acomodadas, robot en Home

  SI estado_vision.codigo = 6 ENTONCES mostrar "TERMINADO"; TERMINAR
  ordenes <- leer orden_pick_place.csv
  SI estado_vision <> (1, 0) O numero de filas <> ordenes ENTONCES ALTO
  PARA cada orden HACER
      SI figura vacia o Desconocida O fuera de 425 mm ENTONCES ALTO
  mostrar el plan
  SI no se pidio --mover ENTONCES TERMINAR

  conectar al robot; SI hay error O no esta en Home ENTONCES ALTO
  PARA cada orden (x1, y1, x2, y2, giro) HACER
      abrir gripper
      ir a (x1, y1, 70.35)
      bajar hasta z = 10.35 en escalones
      cerrar gripper
      subir hasta z = 70.35 en escalones
      girar yaw <- yaw + giro
      ir a (x2, y2, 70.35)
      bajar hasta z = 30.35 en escalones
      abrir gripper
      subir hasta z = 70.35 en escalones
  ir a Home; verificar que llego; apagar motor del gripper
FIN
```
