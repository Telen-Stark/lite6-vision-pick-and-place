# 1. Demostración con el robot

La demostración muestra tres cosas con el programa STACK:

- el sistema **identifica cada pieza de manera individual** (su figura, si ya está en su cavidad y si tiene cavidad libre),
- el robot acomoda las **piezas en grupo**, una tras otra, sin intervención,
- el sistema **detecta cuando ya no quedan piezas** por acomodar.

## Preparación (antes de cada corrida)

- [ ] Raspberry encendida y conectada a la WiFi; entrar con `ssh karen_urquidez@10.50.126.3`.
- [ ] Webcam C270 conectada por USB a la Raspberry y viendo **todo** el rectángulo de cinta blanca.
- [ ] Cable Ethernet del robot conectado a la Raspberry (el robot responde en `172.23.254.182`).
- [ ] Robot encendido y en **Home** (`86.875, 1.625, 70.35` mm).
- [ ] Mesa libre de manos y objetos; una persona con la mano en el **paro de emergencia**.

## Parte A — Identificación individual de cada pieza

1. Dejar algunas piezas **dentro de sus cavidades** y las demás sobre la madera, dentro del rectángulo, separadas entre sí.
2. Correr la visión y ver el plan (no mueve el robot):
   ```bash
   /home/karen_urquidez/MATLAB_ws/R2026a/prueba_stack_rpi.elf ; python3 ~/Downloads/codigo_stack.py
   ```
3. La terminal muestra, pieza por pieza, qué figura es y en qué situación está. Ejemplo con 2 piezas ya colocadas:
   ```
   ================ ESTADO DEL TABLERO ================
   CAVIDADES OCUPADAS (2): Octagono, Hexagono
   CAVIDADES LIBRES (7): Cruz, Heptagono, Cuadrado, Pentagono, Triangulo, Cruz, Cruz
   PIEZAS POR ACOMODAR (5):
     - Cruz: SI tiene cavidad libre
     - Pentagono: SI tiene cavidad libre
     - Heptagono: SI tiene cavidad libre
     - Triangulo: SI tiene cavidad libre
     - Cuadrado: SI tiene cavidad libre
   ====================================================
   STACK listo: 5 piezas por mover, 2 ya en su cavidad, 5 ordenes.
   ```
   Después, el Python lista cada orden: figura, de dónde a dónde y cuánto girar.

**Qué demuestra:** cada pieza se reconoce por separado y se distingue entre piezas ya colocadas y piezas pendientes.

## Parte B — Acomodo en grupo

1. Con el plan revisado, mover el robot:
   ```bash
   python3 ~/Downloads/codigo_stack.py --mover
   ```
2. El robot recoge cada pieza pendiente, la gira a la orientación de su cavidad, la suelta y sigue con la siguiente. Regresa a Home solo al final:
   ```
   STACK COMPLETADO: 5 piezas; Home final alcanzado.
   ```

**Qué demuestra:** acomodo de todas las piezas en grupo, de forma continua y sin intervención.

## Parte C — "Ya no quedan piezas"

Con todas las piezas en sus cavidades, volver a correr la visión:

```bash
/home/karen_urquidez/MATLAB_ws/R2026a/prueba_stack_rpi.elf ; python3 ~/Downloads/codigo_stack.py --mover
```

La visión responde:

```
PIEZAS POR ACOMODAR (0):
**********************************************************
*  TERMINADO: todas las piezas ya estan en sus cavidades  *
**********************************************************
```

y el Python responde `TERMINADO: todas las piezas ya estan en sus cavidades. No hay nada que mover.` sin mover el robot.

**Cómo lo sabe:** una pieza ya colocada queda **rodeada de negro** (las paredes de su cavidad); una pieza sobre la mesa queda rodeada de madera. En las pruebas, las piezas sobre la madera tuvieron de 0 a 3% de negro alrededor y las colocadas de 78 a 100% (el límite es 50%). Ver [docs/02](02_vision_raspberry_matlab.md#paso-7-estado-del-tablero).

## Evidencias

Guardar en `evidencias/`:

| Archivo | Contenido |
| --- | --- |
| `video_identificacion.mp4` | Parte A: la terminal con el estado del tablero y el plan. |
| `video_stack.mp4` | Parte B completa, del comando al Home final. |
| `video_terminado.mp4` | Parte C: el mensaje TERMINADO en la terminal. |
| `deteccion_camara.png` | Imagen que guarda la Raspberry con lo que detectó (`~/deteccion_camara.ppm`). |
| `terminal_stack.txt` | Copia del texto de la terminal de una corrida completa. |

Para traer la imagen de la detección a la PC (desde la terminal de la PC):

```bash
scp karen_urquidez@10.50.126.3:~/deteccion_camara.ppm .
```
