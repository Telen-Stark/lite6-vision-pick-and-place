#!/usr/bin/env python3
"""Lite 6 - STACK: mueve TODAS las piezas, una tras otra, y regresa a Home al final.

Lee orden_pick_place.csv y estado_vision.txt (los escribe prueba_stack_rpi).
Solo mueve si estado_vision.txt dice que MATLAB termino TODAS las ordenes.
Sin --mover solo muestra el plan. Con --mover mueve el robot sin preguntar.
No hay sensores de contacto: usar con el area libre y el paro de emergencia a la mano.
"""
import argparse
import csv
import math
import time
from pathlib import Path

BASE = Path(__file__).resolve().parent
ORDEN = BASE / 'orden_pick_place.csv'
IP = '172.23.254.182'
HOME = (86.875, 1.625, 70.350)
Z_LIBRE = 70.350              # altura segura para viajar (mm)
DESCENSO = 60.0               # recoger: 70.35 -> 10.35
DESCENSO_COLOCAR = 40.0       # colocar: 70.35 -> 30.35
PASO = 10.0                   # baja y sube en escalones de 10 mm
VEL_XY = 40.0                 # mm/s traslados (y grados/s del regreso a Home)
VEL_Z = 8.0                   # mm/s bajar/subir
TOL_XYZ = 3.0
TOL_HOME_XY = 12.0
TOL_HOME_Z = 5.0
RADIO_PREVENTIVO = 425.0       # alcance maximo permitido desde la base (mm)
SIGNO_GIRO = 1.0              # el giro ya viene calculado en el marco del robot


def finito(o, campo):
    v = float(o[campo])
    if not math.isfinite(v):
        raise ValueError(f'{campo} no finito')
    return v


def leer_ordenes():
    if not ORDEN.exists():
        raise FileNotFoundError(f'Falta {ORDEN}; corre primero prueba_stack_rpi.elf')
    with ORDEN.open(encoding='utf-8-sig', newline='') as f:
        filas = list(csv.DictReader(f))
    if not (1 <= len(filas) <= 20):
        raise ValueError('Se esperan de 1 a 20 ordenes en orden_pick_place.csv')
    # Verificar que MATLAB termino de crear TODAS las ordenes.
    estado = BASE / 'estado_vision.txt'
    if not estado.exists():
        raise RuntimeError('Falta estado_vision.txt; corre primero prueba_stack_rpi.elf')
    with estado.open(encoding='utf-8-sig', newline='') as f:
        estados = list(csv.DictReader(f))
    if len(estados) != 1:
        raise RuntimeError('Estado de vision invalido')
    e = estados[0]
    if (int(e['estado']) != 1 or int(e['codigo']) != 0 or
            int(e['ordenes']) != len(filas) or
            int(e['piezas']) != len(filas)):
        raise RuntimeError('MATLAB no completo todas las ordenes; no ejecutar movimiento')
    claves = ['X_pick_robot_mm','Y_pick_robot_mm',
              'X_place_robot_mm','Y_place_robot_mm','Giro_robot_deg']
    ordenes = []
    for i, fila in enumerate(filas, 1):
        d = {k: finito(fila, k) for k in claves}
        d['Figura'] = fila['Figura'].strip()
        if not d['Figura'] or d['Figura'].lower() == 'desconocida':
            raise ValueError(f'Figura vacia/desconocida en fila {i}')
        check_xy(d['X_pick_robot_mm'], d['Y_pick_robot_mm'], f'Pieza {i}')
        check_xy(d['X_place_robot_mm'], d['Y_place_robot_mm'], f'Cavidad {i}')
        ordenes.append(d)
    return ordenes


def check_xy(x,y, titulo):
    # Una cota preventiva, no equivale a probar que se puede llegar.
    r = math.hypot(x,y)
    if r > RADIO_PREVENTIVO:
        raise RuntimeError(f'{titulo} fuera de radio preventivo: {r:.1f} mm')


def normaliza(a):
    return (a + 180) % 360 - 180


def pose(arm):
    rc, p = arm.get_position(is_radian=False)
    if rc != 0 or len(p) < 6:
        raise RuntimeError(f'No se pudo leer pose: {rc}')
    return [float(v) for v in p[:6]]


def mover(arm, destino, nombre, velocidad):
    print('\n'+nombre, ':', ' '.join(f'{n:.2f}' for n in destino))
    # No proseguir si SDK devuelve error.
    rc = arm.set_position(x=destino[0], y=destino[1], z=destino[2],
        roll=destino[3], pitch=destino[4], yaw=destino[5],
        speed=velocidad, wait=True, is_radian=False)
    if rc != 0:
        raise RuntimeError(f'{nombre} fallo, SDK codigo {rc}')
    actual = pose(arm)
    e = math.dist(actual[:3], destino[:3])
    if e > TOL_XYZ:
        raise RuntimeError(f'{nombre}: error XYZ {e:.2f} mm')


def gripper(arm, abrir):
    rc = arm.open_lite6_gripper() if abrir else arm.close_lite6_gripper()
    if rc != 0:
        raise RuntimeError(f'Error gripper SDK={rc}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mover', action='store_true',
                        help='Ejecutar la pila completa sin confirmaciones intermedias')
    args = parser.parse_args()
    estado_txt = BASE / 'estado_vision.txt'
    if estado_txt.exists():
        with estado_txt.open(encoding='utf-8-sig', newline='') as f:
            filas_estado = list(csv.DictReader(f))
        if len(filas_estado) == 1 and int(filas_estado[0]['codigo']) == 6:
            print('\nTERMINADO: todas las piezas ya estan en sus cavidades. No hay nada que mover.')
            return
    ordenes = leer_ordenes()
    print(f'\n=== STACK: {len(ordenes)} FIGURAS; HOME SOLO AL FINAL ===')
    print(f'Velocidades: XY={VEL_XY:.1f} mm/s, Z={VEL_Z:.1f} mm/s')
    print(f'Alturas: libre={Z_LIBRE}, agarre={Z_LIBRE-DESCENSO}, '
          f'colocar={Z_LIBRE-DESCENSO_COLOCAR} mm')
    for i, o in enumerate(ordenes, 1):
        print(f"{i}. {o['Figura']}: ({o['X_pick_robot_mm']:.2f},"
              f"{o['Y_pick_robot_mm']:.2f}) -> ({o['X_place_robot_mm']:.2f},"
              f"{o['Y_place_robot_mm']:.2f}); giro {o['Giro_robot_deg']:+.2f} deg")
    if not args.mover:
        print('\nMODO PLAN: NO se conecto ni se movio el robot.')
        return

    # Esta secuencia no tiene vision entre piezas, ni sensores de contacto o colision.
    # Usar solo cuando cada pick, place y trayectoria a altura libre esten validados.
    from xarm.wrapper import XArmAPI
    arm = XArmAPI(IP)
    pieza_sujeta = False
    completadas = 0
    try:
        if not arm.connected:
            raise RuntimeError('No se conecto a Lite 6')
        rc, codigos = arm.get_err_warn_code()
        if rc != 0 or codigos[0] != 0:
            raise RuntimeError(f'Error activo: {rc}, {codigos}')
        actual = pose(arm)
        if (math.hypot(actual[0]-HOME[0], actual[1]-HOME[1]) > TOL_HOME_XY
                or abs(actual[2]-HOME[2]) > TOL_HOME_Z):
            raise RuntimeError('Inicio no esta en Home de referencia; cancelado.')
        for titulo, rc in [
            ('motion_enable', arm.motion_enable(enable=True)),
            ('set_mode', arm.set_mode(0)),
            ('set_state', arm.set_state(0))]:
            if rc != 0:
                raise RuntimeError(f'{titulo}: SDK={rc}')

        for i, o in enumerate(ordenes, 1):
            x1, y1 = o['X_pick_robot_mm'], o['Y_pick_robot_mm']
            x2, y2 = o['X_place_robot_mm'], o['Y_place_robot_mm']
            giro = o['Giro_robot_deg'] * SIGNO_GIRO
            print(f'\n=== PIEZA {i}/{len(ordenes)}: {o["Figura"]} ===')
            # El robot debe haber terminado la pieza anterior a Z_LIBRE.
            actual = pose(arm)
            if abs(actual[2] - Z_LIBRE) > TOL_XYZ:
                raise RuntimeError('La herramienta no esta a Z libre. No continuar.')
            roll, pitch, yaw = actual[3:]
            yaw_final = normaliza(yaw + giro)

            gripper(arm, True)
            time.sleep(3.0)
            mover(arm, [x1,y1,Z_LIBRE,roll,pitch,yaw],
                  'Ir sobre pieza', VEL_XY)
            for k in range(1, int(DESCENSO/PASO)+1):
                mover(arm, [x1,y1,Z_LIBRE-k*PASO,roll,pitch,yaw],
                      f'Bajar agarre {k}', VEL_Z)
            gripper(arm, False)
            time.sleep(3.0)
            pieza_sujeta = True
            for k in range(int(DESCENSO/PASO)-1, -1, -1):
                mover(arm, [x1,y1,Z_LIBRE-k*PASO,roll,pitch,yaw],
                      f'Subir agarre {k}', VEL_Z)
            if abs(giro) > 0.05:
                mover(arm, [x1,y1,Z_LIBRE,roll,pitch,yaw_final],
                      'Girar pieza', VEL_XY)
            mover(arm, [x2,y2,Z_LIBRE,roll,pitch,yaw_final],
                  'Ir sobre cavidad', VEL_XY)
            pose_cavidad = pose(arm)
            for k in range(1, int(DESCENSO_COLOCAR/PASO)+1):
                mover(arm, [x2,y2,Z_LIBRE-k*PASO,*pose_cavidad[3:6]],
                      f'Bajar colocacion {k}', VEL_Z)
            gripper(arm, True)
            time.sleep(3.0)
            pieza_sujeta = False
            for k in range(int(DESCENSO_COLOCAR/PASO)-1, -1, -1):
                mover(arm, [x2,y2,Z_LIBRE-k*PASO,*pose_cavidad[3:6]],
                      f'Subir colocacion {k}', VEL_Z)
            completadas += 1
            print(f'Pieza {i} completada; siguiendo a la proxima sin Home.')

        # Home solo DESPUES de terminar todas las piezas.
        rc = arm.move_gohome(speed=VEL_XY, wait=True)
        if rc != 0:
            raise RuntimeError(f'Fallo move_gohome: SDK={rc}')
        actual_home = pose(arm)
        if (math.hypot(actual_home[0]-HOME[0],actual_home[1]-HOME[1]) > TOL_HOME_XY
                or abs(actual_home[2]-HOME[2]) > TOL_HOME_Z):
            raise RuntimeError('Home final no coincide')
        rc = arm.stop_lite6_gripper()
        if rc != 0:
            raise RuntimeError(f'Error deteniendo motor gripper: {rc}')
        print(f'\nSTACK COMPLETADO: {completadas} piezas; Home final alcanzado.')
        print('Motores de articulaciones activos para sostener el brazo.')
    finally:
        if pieza_sujeta:
            print('AVISO: podria haber una pieza sujeta; no soltar sobre personas.')
        arm.disconnect()
        print(f'Conexion cerrada; completadas {completadas}/{len(ordenes)}.')
        print('En caso de error NO se hace un movimiento automatico de recuperacion.')


if __name__ == '__main__':
    try:
        main()
    except (ValueError, RuntimeError, FileNotFoundError) as e:
        print(f'\nALTO: {e}')
