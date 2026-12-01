# 8. Análisis de complejidad

## Primero: qué significa "complejidad"

La complejidad dice **cómo crece el trabajo del programa cuando crece la entrada**. No mide segundos exactos; mide la "forma" del crecimiento. Se escribe con la notación **O(...)** ("O grande"):

| Notación | Se lee | Ejemplo cotidiano |
| --- | --- | --- |
| O(1) | constante | Mirar la primera hoja de un libro: no importa cuántas hojas tenga. |
| O(n) | lineal | Leer todas las hojas: el doble de hojas, el doble de tiempo. |
| O(n log n) | casi lineal | Ordenar las hojas por número: un poquito más que lineal. |
| O(n · m) | producto | Comparar cada alumno con cada salón. |

Las constantes no se escriben: O(3n) se escribe O(n), porque lo que importa es cómo crece.

## Las entradas que hacen crecer el trabajo

| Símbolo | Qué es | Valor en nuestro sistema |
| --- | --- | --- |
| **N** | Píxeles de la foto | 1280 × 960 = **1 228 800** |
| **M** | Píxeles de la vista plana del marco | 1119 × 705 = **788 895** |
| **k** | Manchas (figuras) detectadas | hasta **20** (límite `maxFig` del código) |
| **n** | Piezas azules | **7** en la demo |
| **m** | Cavidades verdes | **9** en la demo |
| **r** | Radio de las operaciones de forma (`strel('disk', r)`) | de 1 a 25 px |

## Visión (MATLAB): paso por paso

| Paso | Qué hace | Complejidad | Por qué |
| --- | --- | --- | --- |
| 1. Foto y YUYV → RGB | Convierte cada píxel | **O(N)** | Una operación fija por píxel. |
| 1b. Balance de blancos | Busca el 3% más claro | **O(N log N)** | Usa `sort` para hallar el percentil 97. |
| 1c. Quitar distorsión | Recalcula cada píxel (`interp2`) | **O(N)** | Una interpolación por píxel. |
| 2. Marco blanco | Top-hat, cierres, esquinas | **O(N · r)** | Las operaciones de forma revisan una vecindad de radio r alrededor de cada píxel. Se prueban como máximo 12 combinaciones de umbrales: es una constante. |
| 2b. Homografía | Sistema de 8 × 8 | **O(1)** | Siempre son 4 esquinas. |
| 3. Máscaras de color | Filtro 7 × 7, logaritmos, medianas, percentil 99 | **O(N log N)** | El filtro es O(49 N) = O(N); `sort` y `median` son O(N log N). |
| 3b. Cuerpo negro | Etiquetar manchas y medir cada una | **O(N · k)** | `nnz(Losc == k)` recorre toda la imagen una vez por mancha. |
| 4. Detectar figuras | Etiquetar y recortar cada mancha | **O(N · k)** | `find(L == k)` recorre toda la imagen por cada mancha. |
| 4b. Clasificar cada figura | 6 polígonos × 160 giros × 300 puntos | **O(k)** | Cada figura cuesta 6 × 160 × 300 = 288 000 operaciones fijas. |
| 7. ¿Pieza ya colocada? | Anillo alrededor de cada pieza | **O(N · n)** | `find(L == ...)` por pieza; el anillo se calcula solo en un recorte pequeño. |
| 7b. Emparejar | Cada pieza contra cada cavidad | **O(n · m)** | Dos ciclos anidados: 7 × 9 = 63 comparaciones. |
| 9. Órdenes | Transformar y escribir cada orden | **O(n)** | Cada orden es un número fijo de multiplicaciones. |
| 6. Guardar imágenes | Vista plana + archivo PPM | **O(M + N)** | Un cálculo por píxel. |

### Resultado de la visión

Sumando todo y quedándonos con lo que más crece:

```text
T_vision(N, k) = O(N log N + N · k)
```

Como k está limitado a 20 (una constante), queda:

```text
T_vision = O(N log N)      →   casi lineal en el número de píxeles
```

**Con números reales:** log₂(1 228 800) ≈ 20, así que cada `sort` hace del orden de 25 millones de operaciones. Los ciclos `find(L == k)` hacen 20 × 1.2 millones ≈ 25 millones. En cambio, clasificar las 20 figuras cuesta solo 20 × 288 000 ≈ 6 millones. Conclusión: **lo que más pesa es el tamaño de la foto, no la cantidad de piezas.**

**Memoria:** **O(N)**. Se guardan varias imágenes y máscaras del tamaño de la foto; cada canal en `double` ocupa 1.2 millones × 8 bytes ≈ 10 MB.

## Control del robot (Python)

| Paso | Complejidad | Por qué |
| --- | --- | --- |
| Leer y validar las órdenes | **O(n)** | Una revisión fija por fila. |
| Mover cada pieza | **O(1)** por pieza | Siempre son los mismos movimientos: con `PASO = 10`, son 6 de bajada + 6 de subida al agarrar, 4 + 4 al colocar, más los traslados y 3 usos del gripper. |
| Todas las piezas | **O(n)** | n piezas × un trabajo fijo cada una. |

```text
T_robot(n) = O(n)
```

Aquí el tiempo **real** no lo pone la computadora sino el **movimiento físico**: cada pieza tarda varios segundos (traslados, escalones y las esperas del gripper). Si hay el doble de piezas, el robot tarda el doble.

## Todo el sistema

```text
T_total = O(N log N)  (visión, una sola foto)   +   O(n)  (robot, segundos por pieza)
```

| Pregunta | Respuesta |
| --- | --- |
| ¿Qué pasa si se duplica la resolución de la cámara? | La visión tarda un poco más del doble (por el log N); el robot no cambia. |
| ¿Qué pasa si se duplican las piezas? | La visión casi no cambia (la foto es del mismo tamaño); el robot tarda el doble. |
| ¿Cuál es el cuello de botella? | El movimiento físico del robot, que se mide en segundos. La visión procesa una sola foto por corrida. |

## Cómo se podría mejorar

- Cambiar los `sort` (percentiles y medianas) por un algoritmo de **selección** (como *quickselect*), que es O(N): la visión quedaría en **O(N)**.
- Medir todas las manchas en **una sola pasada** por la imagen, en vez de un `find(L == k)` por mancha: pasaría de O(N · k) a **O(N + k)**.
- En el robot, que es lo que más tarda, bajar las esperas del gripper y usar escalones más grandes reduce la constante de cada pieza, aunque siga siendo O(n).
