# Instalación y puesta en marcha

## Raspberry Pi 4

1. **Red.** WiFi de la escuela para el SSH; Ethernet fija hacia el robot:
   ```bash
   sudo nmcli con add type ethernet ifname eth0 con-name robot ipv4.method manual \
        ipv4.addresses "192.168.1.50/24,172.23.254.50/24" ipv4.never-default yes
   sudo nmcli con up robot
   ping 172.23.254.182
   ```
2. **Cámara:** `sudo apt install v4l-utils` y comprobar con `v4l2-ctl --list-devices` que la C270 aparece en `/dev/video0`.
3. **Python:** `pip install xarm-python-sdk --break-system-packages`.
4. **Archivos en `~/Downloads/`:** `codigo_stack.py` (de este repositorio) y los dos archivos de parámetros que usa la visión, `lente_C270.txt` y `calibracion_robot.csv`.
   Para copiar el Python desde la terminal de la PC, en la carpeta del repositorio:
   ```bash
   scp python/codigo_stack.py karen_urquidez@10.50.126.3:~/Downloads/
   ```

## PC con MATLAB

1. MATLAB R2026a con MATLAB Coder, Image Processing Toolbox y MATLAB Support Package for Raspberry Pi Hardware.
2. Registrar la Raspberry en el support package (IP, usuario y contraseña).
3. Abrir la carpeta `matlab/` y hacer el deploy:
   ```matlab
   board = targetHardware('Raspberry Pi');
   deploy(board, 'prueba_stack_rpi.m')
   ```
4. En la Raspberry: `sudo chown -R karen_urquidez ~/Downloads ~/*.ppm ~/*.csv ~/*.txt`

## Conectarse a la Raspberry

Desde la Terminal (Mac) o PowerShell (Windows), en la misma WiFi:

```bash
ssh karen_urquidez@10.50.126.3
```

Si la IP cambió, verla en la Raspberry con `hostname -I` (el número que empieza con `10.50.`).
