# 4. Comunicación de coordenadas: visión → robot

La visión (MATLAB compilado) y el control del robot (Python) son **dos programas distintos**. Se comunican con dos **archivos de texto en formato CSV** dentro de la Raspberry. Cumplen la misma función que un canal de ThingSpeak: un programa **publica** las coordenadas de las piezas y el otro las **consume**. Con el profesor se acordó que esta solución es un equivalente válido.

```mermaid
sequenceDiagram
    participant V as Visión (prueba_stack_rpi.elf)
    participant A as ~/Downloads (archivos)
    participant P as Control (codigo_stack.py)
    participant R as Robot Lite 6
    V->>A: orden_pick_place.csv = solo encabezado (borra órdenes viejas)
    V->>A: estado_vision.txt = 0,9 (trabajando)
    V->>V: foto, marco, figuras, estado del tablero
    V->>A: una fila por pieza en orden_pick_place.csv
    V->>A: estado_vision.txt = 1,0 (listo)
    P->>A: lee estado_vision.txt y orden_pick_place.csv
    P->>P: verifica: estado=1, código=0, filas = órdenes
    P->>R: mueve pieza por pieza (SDK xArm, Ethernet)
```

## Archivo 1: `orden_pick_place.csv` (coordenadas)

Una fila por pieza a mover. Las columnas que usa el robot están en **negritas**.

| Columna | Unidad | Significado |
| --- | --- | --- |
| **`Figura`** | texto | Triangulo, Cuadrado, Pentagono, Hexagono, Heptagono, Octagono o Cruz |
| `X_pick_px`, `Y_pick_px` | px | Centro de la pieza en la vista plana (3 px/mm) |
| `X_place_px`, `Y_place_px` | px | Centro de la cavidad en la vista plana |
| **`X_pick_robot_mm`, `Y_pick_robot_mm`** | mm | Dónde agarrar, en coordenadas del robot |
| **`X_place_robot_mm`, `Y_place_robot_mm`** | mm | Dónde soltar, en coordenadas del robot |
| **`Giro_robot_deg`** | grados | Cuánto girar la pieza (giro más corto) |
| `Periodo_deg` | grados | Simetría de la figura (360/lados; cruz = 90) |
| `Ang_pieza_img_deg`, `Ang_cavidad_img_deg` | grados | Ángulos medidos en la imagen (para revisar) |

Ejemplo real (`ejemplos/orden_pick_place.csv`, primeras 2 de 7 filas):

```csv
Figura,X_pick_px,Y_pick_px,X_place_px,Y_place_px,X_pick_robot_mm,Y_pick_robot_mm,X_place_robot_mm,Y_place_robot_mm,Giro_robot_deg,Periodo_deg,Ang_pieza_img_deg,Ang_cavidad_img_deg
Octagono,377.85704,574.56480,731.76163,511.10051,223.67081,57.77937,243.12601,-61.21795,-15.10755,45.00000,29.53125,44.43750
Hexagono,321.99439,128.53772,743.11625,209.55696,371.91271,75.96991,343.12492,-65.42516,-25.49583,60.00000,7.12500,32.62500
```

## Archivo 2: `estado_vision.txt` (señal de "listo")

```csv
estado,codigo,piezas,cavidades,ordenes
1,0,7,9,7
```

| `estado` | `codigo` | Significado | ¿El robot se mueve? |
| --- | --- | --- | --- |
| 0 | 9 | La visión está trabajando o falló a medias | No |
| 0 | 5 | No se pudo tomar la foto | No |
| 0 | 1 | No hay piezas azules | No |
| 0 | 2 | Ninguna pieza pendiente tiene cavidad libre | No |
| 0 | 3 | Hay una pieza por acomodar "Desconocida" | No |
| 0 | 6 | **TERMINADO**: todas las piezas en su cavidad | No (avisa TERMINADO) |
| 0 | 7 | Piezas pegadas entre sí: hay que separarlas | No |
| 1 | 0 | Órdenes completas | **Sí** |

`piezas` = piezas que se van a mover; `ordenes` = filas escritas en el CSV. El Python exige que las dos coincidan con las filas del CSV.

## Por qué es seguro

- **Nunca se reutiliza una orden vieja:** lo primero que hace la visión es vaciar el CSV y poner `estado_vision.txt` en "trabajando" (0,9). Si falla en cualquier punto, el estado se queda en "no listo".
- **Nunca se usa una orden a medias:** el estado pasa a 1,0 **solo después** de escribir todas las filas, y el Python compara el número de filas con lo que dice el estado.
- **Los dos lados validan:** la visión revisa transformaciones y límites del marco; el Python revisa números válidos, alcance del robot y que el robot esté en Home.
