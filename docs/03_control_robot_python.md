# 3. Control del robot con Python (en la Raspberry)

El robot lo mueve `python/codigo_stack.py`, un programa en **Python que corre en la misma Raspberry**, con el SDK oficial de uFactory (`xarm-python-sdk`). La Raspberry se conecta al Lite 6 por **cable Ethernet**.

## Conexión Raspberry ↔ robot

- Robot: `172.23.254.182`.
- La Raspberry tiene una conexión fija en `eth0` (NetworkManager, conexión `robot`) con las direcciones `192.168.1.50/24` y `172.23.254.50/24`, sin puerta de enlace. Así la WiFi sigue sirviendo para el SSH.
- Prueba: `ping 172.23.254.182`.
- SDK: `pip install xarm-python-sdk --break-system-packages`.

## Uso

```bash
python3 ~/Downloads/codigo_stack.py            # modo plan: muestra las órdenes, no se conecta al robot
python3 ~/Downloads/codigo_stack.py --mover    # mueve el robot sin preguntar
```

## Revisiones antes de mover

1. Si `estado_vision.txt` dice **código 6**, imprime `TERMINADO` y termina sin conectarse.
2. `orden_pick_place.csv` debe tener de 1 a 20 órdenes.
3. `estado_vision.txt` debe decir `estado=1`, `codigo=0` y número de órdenes = número de filas. Así nunca se usa una orden vieja ni a medias.
4. Ninguna figura vacía o "Desconocida", y todos los valores son números válidos.
5. Pieza y cavidad a menos de **425 mm** de la base (alcance preventivo).
6. Robot conectado, sin errores activos y **en Home** (±12 mm en XY, ±5 mm en Z).

Si algo falla, imprime `ALTO: <motivo>` y no mueve nada.

## Secuencia de movimiento (por cada pieza)

```mermaid
flowchart LR
    A[Abrir gripper] --> B[Ir sobre la pieza<br/>Z 70.35]
    B --> C[Bajar a Z 10.35]
    C --> D[Cerrar gripper]
    D --> E[Subir a Z 70.35]
    E --> F[Girar la pieza]
    F --> G[Ir sobre la cavidad]
    G --> H[Bajar a Z 30.35]
    H --> I[Abrir gripper]
    I --> J[Subir a Z 70.35]
    J -->|siguiente pieza| B
    J -->|ultima pieza| K[Home]
```

- El giro es `yaw_final = yaw_actual + Giro_robot_deg`, normalizado a ±180°.
- Bajadas y subidas en escalones de `PASO` mm. Después de cada movimiento se compara la posición real con la pedida; si difieren más de **3 mm**, se detiene.
- Al terminar todas las piezas va a Home, verifica que llegó y apaga el motor del gripper.

## Parámetros (al inicio del archivo)

| Parámetro | Valor | Qué hace |
| --- | --- | --- |
| `Z_LIBRE` | 70.35 mm | Altura segura para viajar |
| `DESCENSO` | 60 mm | Bajada para agarrar (Z 10.35) |
| `DESCENSO_COLOCAR` | 40 mm | Bajada para soltar (Z 30.35) |
| `PASO` | 10 mm | Tamaño de cada escalón al bajar y subir |
| `VEL_XY` | 40 mm/s | Traslados arriba (y regreso a Home) |
| `VEL_Z` | 8 mm/s | Bajar y subir |
| `time.sleep(...)` | 3 s | Espera para que el gripper termine de abrir o cerrar |
| `RADIO_PREVENTIVO` | 425 mm | Alcance máximo permitido desde la base |

> Estos son los valores del repositorio. Si los cambiaron en la Raspberry, actualicen el archivo y esta tabla:
> `scp karen_urquidez@10.50.126.3:~/Downloads/codigo_stack.py python/`

## Seguridad

- No hay sensores de fuerza ni de contacto: siempre área libre y paro de emergencia a la mano.
- `Ctrl+C` detiene el programa; si se detiene con una pieza agarrada, lo avisa en pantalla.
- Para mandar el robot a Home (solo si está arriba y sin pieza):
  ```bash
  python3 -c "from xarm.wrapper import XArmAPI; a=XArmAPI('172.23.254.182'); a.motion_enable(True); a.set_mode(0); a.set_state(0); a.move_gohome(speed=20, wait=True); a.disconnect(); print('En Home')"
  ```
