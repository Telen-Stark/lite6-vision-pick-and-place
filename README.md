# Lite 6 · Visión y pick & place en pila

Una **Raspberry Pi 4** y una **Logitech C270** detectan piezas azules y cavidades verdes. MATLAB calcula dónde recoger y colocar cada pieza y cuánto girarla. Python usa esas órdenes para controlar el **UFactory Lite 6** desde la misma Raspberry. En modo STACK, el robot procesa las órdenes en pila (LIFO).

## Cómo funciona

1. **Visión en MATLAB.** La C270 captura una imagen nueva. El programa rectifica la vista de la mesa, identifica las figuras y empareja las piezas pendientes con sus cavidades libres. El ejecutable se genera con **deploy** desde MATLAB y corre de forma autónoma en la Raspberry.
2. **Intercambio de coordenadas.** MATLAB escribe una fila por pieza en **orden_pick_place.csv**, con las posiciones XY de agarre y colocación en milímetros y el giro en grados. Luego escribe el estado en **estado_vision.txt**.
3. **Control en Python.** Python comprueba el estado y que el número de órdenes coincida con el CSV. Por defecto muestra el plan. Con **--mover** envía las órdenes al Lite 6 por Ethernet mediante el SDK de xArm.

La **PC se usa para el despliegue y el acceso por SSH**. El intercambio de coordenadas mediante CSV y TXT ocurre **dentro de la Raspberry**, entre MATLAB y Python. Es el mecanismo local que el equipo usa en lugar de ThingSpeak.

## Documentación de la entrega

| Apartado | Documentación | Código o datos |
| --- | --- | --- |
| Demostración  | [Secuencia de prueba y estado del tablero](docs/01_demostracion.md) | [Lista de evidencias](evidencias/README.md) |
| Visión en Raspberry Pi| [Webcam, deploy y ejecución autónoma](docs/02_vision_raspberry_matlab.md) | [prueba_stack_rpi.m](matlab/prueba_stack_rpi.m) |
| Control del Lite 6  | [Control en Python desde la Raspberry](docs/03_control_robot_python.md) | [codigo_stack.py](python/codigo_stack.py) |
| Comunicación de coordenadas | [Formato, estados y validación](docs/04_comunicacion.md) | [CSV de órdenes](ejemplos/orden_pick_place.csv) · [TXT de estado](ejemplos/estado_vision.txt) |

## Puesta en marcha

1. Sigue la [guía de instalación](docs/05_instalacion.md) para preparar la cámara, la red y la calibración del montaje.
2. Haz el [deploy desde MATLAB](docs/02_vision_raspberry_matlab.md) y ejecuta el archivo **prueba_stack_rpi.elf** en la Raspberry. Cada corrida captura una imagen y genera un plan nuevo.
3. Ejecuta **python3 ~/Downloads/codigo_stack.py** para revisar el plan antes de habilitar el movimiento. Si el tablero aparece completo, la visión reporta **TERMINADO**. Consulta la [guía de demostración](docs/01_demostracion.md) para la prueba con el robot.

[Solución de problemas](docs/06_problemas.md)
| Entradas, salidas y pseudocódigo | — | [docs/07_entradas_salidas_pseudocodigo.md](docs/07_entradas_salidas_pseudocodigo.md) |
| Análisis de complejidad | — | [docs/08_complejidad.md](docs/08_complejidad.md) |
