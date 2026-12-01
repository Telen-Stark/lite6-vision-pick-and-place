# Solución de problemas

| Síntoma | Causa | Solución |
| --- | --- | --- |
| `ERROR: no se puede escribir .../orden_pick_place.csv` o *Permission denied* | Después de `deploy` los archivos quedaron a nombre de root | `sudo chown -R karen_urquidez ~/Downloads ~/*.ppm ~/*.csv ~/*.txt` |
| `No such file or directory` al correr el `.elf` | El ejecutable tiene otro nombre | `ls ~/MATLAB_ws/R2026a/*.elf` |
| El Python no corre después del `.elf` | Se usó `&&`; el `.elf` termina con código distinto de 0 | Unir los comandos con `;` |
| `ALTO: Se esperan de 1 a 20 ordenes` | Se corrió el Python sin correr antes la visión, o la visión no generó órdenes | Correr primero el `.elf` y leer su mensaje |
| `ALTO: MATLAB no completo todas las ordenes` | `estado_vision.txt` no está en 1,0 (la visión falló o no se corrió) | Correr `prueba_stack_rpi.elf` otra vez |
| `ERROR: ... piezas azules pero solo ... cavidades` / pocas cavidades | Piezas dentro de sus cavidades de la prueba anterior (versión vieja), o foto movida | Revisar el **estado del tablero**; foto nítida y cámara quieta |
| Figuras "Desconocida" | Foto borrosa, pieza tapada o pegada a otra | Cámara quieta, piezas separadas, volver a correr |
| `no se encontro un rectangulo blanco confiable` | La cámara no ve toda la cinta, o hay algo encima | Acomodar la cámara para ver el rectángulo completo |
| La pieza cae ~3 cm fuera de la cavidad | Esquinas del marco mal detectadas, o se movió la cinta o la base del robot | Revisar `~/vista_solo_rectangulo.ppm`; si se movió algo, hay que volver a calibrar la posición del robot |
| `ModuleNotFoundError: xarm` | Falta el SDK | `pip install xarm-python-sdk --break-system-packages` |
| No hay `ping 172.23.254.182` | Ethernet sin la IP fija | `sudo nmcli con up robot` |
| `El robot no esta en Home` / `Inicio no esta en Home` | El robot quedó en otra posición | Mandarlo a Home (ver docs/03) |
| Se detuvo con una pieza agarrada | Error o Ctrl+C a mitad del movimiento | Con el paro de emergencia a la mano, abrir el gripper y subir el brazo desde UFACTORY Studio; luego mandarlo a Home |
| `AVISO: ... mancha(s) azul(es) demasiado grande(s)` | Dos piezas pegadas | Separarlas y volver a correr |
