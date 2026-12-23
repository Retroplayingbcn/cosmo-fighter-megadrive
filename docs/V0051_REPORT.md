# v0.05.1 — Corrección tras la prueba en consola real (2026-12-07)

Clasificación: **Verificado** (medido; datos en `docs/test/v0.05.1/` y `docs/test/v0.05/hardware/`),
**Hipótesis** o **Pendiente**. La consola real solo la ha probado Retroplayingbcn, con la v0.05.

## 0. Lo que Retroplayingbcn vio con la v0.05 (consola NTSC, CRT)
- Todo arranca y funciona; **el audio ya funciona** (música y voces). La ROM normal tiene menos basura gráfica que la de 16 kHz.
- Balas «en negativo» cuando Robotnik y el jugador disparan a la vez, y lo mismo con «los pájaros del final».
- El crédito del título se ve difuso en el CRT.
- Con voces la música queda baja.
- Resultados de la ROM de diagnóstico: `docs/test/v0.05/hardware/RESULTADOS.md`.

## 1. Colores «en negativo» (modo 5)

**Causa (Verificado, MAME y GPGX, reproducido en los mismos momentos que las fotos):**
- El asignador decide qué líneas de paleta MD están ocupadas por el fondo contando las celdas de los planos A y B
  (`ScanBG`, todo el mapa de 64×32, una pasada cada ~32-53 fotogramas).
- Eso no ve dos cosas:
  - **Planos tapados.** En toda la pelea contra Robotnik (G 5100–8300, unos 53 s) el plano B (estrellas, línea de fondo 1)
    queda **completamente tapado** por el plano A opaco de la fortaleza: 0 píxeles visibles (`tools/vislines.py`).
    Aun así la línea 1 contaba como ocupada, y los disparos del jugador (línea de sprite 3) se fusionaban con otra paleta:
    salían como anillos azules en vez de naranjas (foto de Retroplayingbcn `juego_robotnik_cupula_balas.jpg`).
  - **Recuento atrasado.** En el despegue entre nubes (G ~1500–1650) el recuento aún incluía las líneas 2 y 3 de la
    escena anterior, que ya no estaban en los planos; las cuatro líneas MD parecían ocupadas y la nave (línea de sprite 0)
    se fusionó con la línea de fondo 1, cuyos 15 colores son el mismo azul: silueta azul plana (foto `juego_nubes_silueta.jpg`).
    *Hipótesis:* es lo que Retroplayingbcn llama «los pájaros».
- Los modos 3 y 4 tienen el mismo fallo (Verificado en MAME en el despegue).

**Corrección (solo en los ROM de modo 5: principal, `_maxfidelity_16k`, `_pal_experimental`, `_sin_atenuacion`):**
- `tools/mame/paltrace.lua` anota en cada fotograma qué líneas de fondo se ven de verdad (planos A y B en una rejilla de
  4×2 píxeles, con prioridad y transparencia; sin contar los sprites, para quedarse del lado seguro). Comprobado contra
  el render completo de `tools/vislines.py` en 9 fotogramas: mismas líneas.
- `tools/mode5/mode5_tables.py`:
  - una línea de fondo **nunca vista** en ningún fotograma de una clave no ocupa su línea MD en el plan A;
  - **plan C:** si una línea de fondo solo se vio mientras la escena era «joven» (por ejemplo, las estrellas mientras la
    fortaleza entra por arriba, hasta 382 fotogramas), la clave lleva un plan C y un umbral T (último fotograma visto
    × 1,15 + 30 = 469). La MD cuenta los fotogramas de juego desde el último cambio del fondo (líneas usadas + colores,
    `BG_AGE`) y, al llegar a T, repite la asignación con el plan C.
  - Registros de 20 bytes (`M5T2`, 304 claves, 7,1 KiB).
- 68000 (`M5Apply` y la VBlank): firma del fondo, contador `BG_AGE` (no avanza en pausa) y selección del plan C. RAM
  nueva en huecos libres de la capa: 0xFF0E78–0xFF0E7E y 0xFF0EB8–0xFF0EBF.

**Datos de entrenamiento:** 20 partidas nuevas en MAME con visibilidad (entradas fijas, semillas 1–18, sin disparar)
y las 17 de GPGX de la v0.05 (sin visibilidad: no liberan líneas).

**Resultados (Verificado):**
- Partidas apartadas (MAME, semillas 15–18, no usadas para generar la tabla; `docs/test/v0.05.1/`):
  - fotogramas con una fusión visible: **45,8 % → 35,0 %** (tabla v0.05 frente a v0.05.1, sin contar el corte en HBlank);
  - error de color medio ponderado por celdas: **1573 → 806**;
  - fotogramas en los que una paleta de sprite tapa una línea de fondo que se ve: **0** (con la v0.05.1);
  - claves encontradas: 99,99–100 %.
- Capturas de MAME en el despegue y frente a Robotnik: `comparativa_colores_arcade_v005_v0051.png` (arcade, v0.05 y v0.05.1).
- GPGX, semillas 21–24 (entradas aleatorias): lag tras la moneda 128,3 (v0.05) → 123,0 (v0.05.1), un 18 % menos de
  líneas con corte en HBlank; ningún fallo de tabla en 3 de las 4 partidas (14 asignaciones en la otra, que usan el modo 4).
- MAME, entradas fijas: lag 49 (como la v0.05); RAM tap: 0 escrituras inesperadas del juego en la RAM de la capa.

**Límites:**
- Al principio de la pelea con Robotnik (unos 8 s, mientras las estrellas aún se ven) siguen faltando líneas:
  5 paletas para 4 líneas. Ahí sigue el plan A/B de la v0.05.
- En el robot final (4 líneas de sprite y 2 de fondo visibles) sigue habiendo fusión; la línea de fondo 1 (tapada)
  ya queda libre, así que hay una línea más que en la v0.05.
- La visibilidad sale de MAME. Si en la consola una escena tardara más que en MAME en tapar el fondo, el plan C
  pintaría con colores de sprite las estrellas que aún se ven. El umbral se cuenta en fotogramas de juego y lleva un
  margen del 15 % + 30. *Pendiente:* verlo en consola.

## 2. Crédito del título
- Nueva fuente propia en negrita (`tools/mktitletext.py`): trazos verticales de 2 píxeles (en H40 los de 1 píxel se
  emborronan por la señal compuesta/RF del CRT), trazos horizontales de 1 píxel y letras de 7 píxeles con 1 de separación.
  Misma posición, mismos colores y misma sombra. *Pendiente:* verlo en el CRT de Retroplayingbcn.

## 3. Volumen de la música con voces
- `DUCK_TL` 16 → 8. Medido en GPGX (`tools/duckbal.py`, 9 voces con música, partida fija):
  - atenuación de la música durante la voz: **8,4 dB → 4,7 dB**;
  - equilibrio voz/música: +7,4 dB → +3,8 dB (sin ducking: −0,9 dB).
- La `_sin_atenuacion` sigue disponible (sin ducking). *Pendiente:* que Retroplayingbcn diga si 4,7 dB está bien.

## 4. Diagnóstico v0.05 en consola (resumen; detalle en `docs/test/v0.05/hardware/RESULTADOS.md`)
- Tono a 8000 Hz: 7976,03 Hz, igual que GPGX. DMA sin proteger: 0 errores de VRAM, Z80 al 92 %.
- Cola Z80 (7039 Hz) y BUSREQ por escritura (7060 Hz) dan lo mismo con la carga del juego.
- HBlank, grupo de 4: sin la escalera de la v0.04 en las fotos; el bit de HBlank marca todos los grupos como fuera.
- Prueba VDP: todo OK.

## 5. Otros
- Línea horizontal fina rojiza en dos fotos de partida. No aparece en emuladores. *Pendiente* (ver KNOWN_ISSUES).
- Versión: «CFMD-v0.051COMPAT» en la capa; las ROM salen en `build/release/v0.05.1/`.
- El camino sin datos (IPS de solo código + `add_voices.py`) da la ROM principal idéntica byte a byte (Verificado).
