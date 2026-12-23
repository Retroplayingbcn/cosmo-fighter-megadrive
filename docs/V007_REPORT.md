# v0.07 — color del modo 5 y rendimiento

Base: v0.06 (`e4fc232a…`). ROM principal: `208bceaebc8994bc4fef0fc11ab6a6b45041cfc53fe55cd2e87b85fdbaa067e8`.
No se ha tocado el driver Z80, la cola YM, el BUSREQ, `DUCK_TL` ni el parche 106 (0x396C).
**Verificado** quiere decir medido en emulador. Nada se ha probado en consola.

## 1. Resumen

| Medida | v0.06 | v0.07 | Estado |
|---|---|---|---|
| Lag medio, GPGX, fija + semillas 21–32 | 113,8 | **75,4** | Verificado |
| Lag medio, GPGX, semillas 41–48 (no usadas para la tabla) | 122,8 | **81,4** | Verificado |
| Lag, MAME, entradas fijas | 33 | 33 | Verificado |
| Fotogramas con la paleta cambiada en una línea equivocada, por partida | 8–33 | **0** | Verificado |
| Fotogramas con corte perdido, por partida | 21–59 | 5–35 | Verificado |
| `m5miss`, 21 partidas NTSC y 7 PAL | – | **0** | Verificado |
| Trazas r15–r18 apartadas: fondo visible pisado | 0 | **0** | Verificado |
| Trazas r15–r18 apartadas: píxeles de sprite con ΔE > 10 | 2,79 % | **1,88 %** | Verificado |
| Trazas r15–r18 apartadas: ΔE medio de los sprites | 2,27 | **1,33** | Verificado |
| Amigos de la estación con su color | 5 de 7 (en BlastEm, sin corte) | **7 de 7** en MAME, GPGX y BlastEm | Verificado |

La fila «apartadas» usa una tabla entrenada sin r15–r18 (18 trazas). La tabla de la ROM usa las 22 y da 1,91 % y 1,36
en esas mismas cuatro. La tabla de la v0.06 sí se entrenó con las semillas r15–r18, así que la comparación no la perjudica.

**Cambio en la medida de lag.** `lagc` contaba los fotogramas de emulador en los que el contador del juego no se movía. Si el
contador se mueve justo al lado del instante de muestreo (0 en un fotograma y 2 en el siguiente), sale un parón que no
existe. `lagt`, nuevo en `run_gpgx.py` y `sync_capture.lua`, cuenta los VBlank perdidos de verdad. En GPGX la diferencia es
pequeña (117,0 frente a 113,8 en la v0.06). En MAME era grande: la v0.06 pasa de 49 a 33 y el arcade sigue en 22.
Los números de lag de los informes anteriores son `lagc` y no se comparan con los de esta tabla.

## 2. Rendimiento

### 2.1 De dónde sale el lag
- *Verificado:* la interrupción H cuesta unos 3 fotogramas de lag por partida. Las compilaciones con el corte armado pero sin
  escribir (`HDIAG=3`, `EXPERIMENT=3`) dan el mismo lag que la normal.
- *Verificado:* el coste está en lo que se hace en la VBlank **antes** de la cola DMA del arcade (lista de sprites, bordes Y,
  separación). Ese trabajo empuja la DMA a la zona visible, donde el VDP copia unas 10 veces más despacio.
- Por eso no se ha tocado `HGROUP=4` ni el orden de las escrituras CRAM: ahí hay poco que ganar y sí riesgo en el bus.

### 2.2 Cambios en `src/md_compat.s`
Ciclos medidos con el núcleo 68000 Musashi, sin esperas del VDP, con listas de unas 78 piezas (`tools/objout_fuzz.py`).

| Cambio (opción de `make`) | Ciclos 68000 | ROM | Efecto |
|---|---|---|---|
| Bucle de piezas de sprite con tabla de tamaños (`OBJ_FAST`) | sin bordes: 22.497 → 17.908 | tabla 4.096 B, código −8 B | mismas escrituras VDP |
| `ScanBG` desenrollado ×4 (`OBJ_FAST`) | 6.569 → 4.701 por llamada | +102 B | mismos resultados |
| Bordes y separación después de la DMA (`EDGE_LATE`) | antes de la DMA: 26.242 → 18.489; después: +12.286 | +224 B | mismos bordes |
| Interrupción H atrasada (`HINT_STALE`) | +54 por corte | +38 B | adiós a los cortes fuera de sitio |

- `EDGE_LATE` aumenta el trabajo **total** en los fotogramas con bordes (26.242 → 30.775 ciclos, uno de cada dos y solo en
  escenas con corte). Compensa porque sale de la parte de la VBlank en la que la DMA espera.
- *Verificado:* 6.000 listas aleatorias dan las mismas escrituras al VDP, `SPR_CNT` y bordes que la v0.06, y 1.500 pasos de
  `ScanBG` dan el mismo resultado.

### 2.3 Franjas perdidas
- *Verificado, y corrige la hipótesis anterior:* no son los cambios de escena. Cuando el manejador de VBlank dura más de un
  fotograma, la interrupción H de ese fotograma queda pendiente. Se atendía al terminar, ya en el siguiente, con el corte
  nuevo armado, y escribía la paleta inferior en una línea cualquiera. Un parón costaba dos fotogramas malos.
- **Arreglo:** `HInt` compara el contador V con la línea del corte. Si es demasiado pronto o está en la VBlank, la ignora y
  sigue armado. No añade escrituras al VDP.
- **Queda:** el fotograma del propio parón (5–35 por partida). Solo se quita reduciendo más el lag.

## 3. Color

### 3.1 Mezcla de paletas color a color
- Los tiles usan pocos de los 15 colores de su paleta: los disparos y llamas usan cuatro (6, 9, 11 y 12).
- Cuando dos paletas comparten línea, la tabla lleva ahora una máscara que dice qué colores vienen de cada una.
- `tools/mode5/mode5_fuse.py` la calcula fuera de la consola. Un color de fondo solo se cede si ningún tile lo usa en
  ninguna traza con el mismo fondo. La elección sigue siendo una búsqueda en tabla, igual de determinista.
- `mode5_tables.py` cambia en una sola línea: ahora admite las trazas actuales de GPGX.
- **Coste:** 0 ciclos por fotograma. Solo al cambiar la asignación: `UploadPalette` 3.608 → 4.668 ciclos con 5 colores mezclados.
- **ROM:** registros de 20 → 26 B; tabla de 318 → 366 claves, 7.640 → 10.988 B. El código de color y del corte de los amigos añade 756 B.
- **ROM total de la v0.07: +8.572 B** (la capa acaba en 0x87E40; el límite es 0x90000).

| Tramo (píxeles de sprite con ΔE > 10, r15–r18 apartadas) | v0.06 | v0.07 |
|---|---|---|
| Despegue entre nubes (G 1000–1499) | 14,0 % | 1,2 % |
| Primeros ~8 s frente a Robotnik (G 5000–5499) | 4,4 % | 3,6 % |
| Robot final (G 6500–8499) | 2,2–3,9 % | 1,9–3,4 % |
| Final con Sonic (G 9000–9499) | 5,9 % | 2,8 % |
| Final con Sonic (G 9500–9900) | 9,1 % | 7,8 % |

- La mejora frente a Robotnik y el robot final es pequeña: ahí de verdad hacen falta más colores de los que caben.
- En la ROM, el despegue queda en 2,6 % (no 1,2 %), porque se conserva el plan de la v0.06 en una clave cuyo fondo se vio en
  trazas antiguas. En las nubes la nave ya se ve, pero parte del rojo sale azul.
- Las métricas antiguas de `m5eval.py` engañan aquí: «visible merge» queda igual (35,1 → 35,2 %) y «cell-weighted error»
  sube (905 → 1.314), porque comparan paletas completas y cuentan colores que ningún píxel usa.

### 3.2 Amigos en SONIC STATION 07
- **El disparador.** La condición del corte ajustado solo se miraba al asignar paletas. Si en ese instante los sprites aún se
  movían, la escena se quedaba sin corte hasta el final. *Verificado* en GPGX (`--random 5`). *Hipótesis:* es lo que pasó en
  BlastEm con la v0.06; no era la altura de la nave.
- **Arreglo:** `TightCheck` la revisa cada vez que se miden los bordes. Cuesta 70 ciclos en cualquier escena y 414 en esta.
  Admite además hasta 8 filas de solape entre cajas de sprites.
- **Oso y zorro:** segunda línea de paleta cortada en la misma interrupción, solo para la clave `3A88692F`. Arriba lleva la
  paleta del oso y el zorro y abajo la de la nave.
- La interrupción escribe 8 líneas en vez de 4 en esta escena; en las demás sigue igual (+26 ciclos).
- *Verificado (BlastEm):* se ven unos puntos de color sueltos en el borde izquierdo, a la altura del corte. También salen con el
  corte normal frente a Robotnik. *Pendiente:* si se notan en consola.

## 4. Línea rojiza y variante C
La causa sigue *Pendiente*. **C no pasa a ser la opción por defecto.** Tenía que cumplir dos condiciones:
- **Ganar ciclos o lag: no se cumple (Verificado).** En cada corte cambian 13–15 de los 15 colores, así que casi no ahorra
  escrituras y necesita unas 7–8 líneas en vez de 4. Lag medio en las mismas 4 partidas: 93,5 frente a 77,0 de la principal.
- **Reducir el artefacto: Pendiente.** Solo se puede ver en consola.

Lag de las variantes en esas 4 partidas (fija, 21, 22 y 23): sin HBlank 56,0; modo 3 53,5; modo 4 95,5; D 79,0; 16 kHz 71,2; sin atenuación 78,0.

## 5. Higiene
- `FINAL_POLISH_REPORT.md`: T=249 → **T=248** (clave `FDA0DBD1`).
- `STALE_VIS=1` se mantiene. Fondo visible pisado: 0 de 40.012 fotogramas en r15–r18 y 0 de 220.066 en las 22 trazas.
- RAM de la capa: ahora 0xFF0500–0xFF0FFF. *Verificado (MAME, 2 partidas):* el juego no escribe en ella.
- Franjas negras: 0 en las semillas 33, 54 y 55. El detector sí las encuentra (12 capturas, semilla 33) si se quita el parche 106.
- Sonido: el código no cambia. En GPGX el nivel medio es 1.644 frente a 1.659 y no hay silencios nuevos.

## 6. Cómo comprobar cada cambio

    R=roms/sonicfgt.zip ; V=build/release/v0.07/CosmoFighter_MD_v0.07 ; B=CosmoFighter_MD_v0.06.bin
    sh tools/build_release.sh $R                 # la principal debe dar 208bceae…

**Lag, franjas y `m5miss`** (si hay fallos aparece «MISS n»; se espera 0 «early» y medias de 75,4 y 81,4):

    python3 tools/gpgx/batch.py out v06=$B v07=$V.bin --fixed --random 21,22,23,24,25,26,27,28,29,30,31,32
    python3 tools/gpgx/batch.py out2 v06=$B v07=$V.bin --random 41,42,43,44,45,46,47,48
    python3 tools/gpgx/batch.py outp pal=${V}_pal_experimental.bin --region pal --fixed --random 11,12,13,14

En PAL el lag sale negativo porque la compensación ejecuta fotogramas extra; ahí solo cuenta «MISS».

**Un cambio cada vez:** compila con `OBJ_FAST=0`, `HINT_STALE=0` o `EDGE_LATE=0` y repite el primer `batch.py`.

**`OBJ_FAST`, `EDGE_LATE` y `ScanBG` iguales a la v0.06** (`pip install machine68k`; los `.sym` van junto a cada ROM):

    cp build/md_compat.sym $V.bin.sym            # y el .sym de la v0.06 como $B.sym
    python3 tools/objout_fuzz.py $B $V.bin 6000

**Amigos** (se espera `tu=86 two=80 arm=1` uno o dos fotogramas después de `100-228 108-148 61-104 69-104`):

    KEYLOG=3A88692F python3 tools/gpgx/run_gpgx.py $V.bin a1 --seed --nolr --snapevery 0 --snaps 8700,9000
    KEYLOG=3A88692F python3 tools/gpgx/run_gpgx.py $V.bin a2 --random 5 --snapevery 0 --snaps 8700,9000

**Tabla, r15–r18** (trazas en `trazas_modo5_v0.07.zip`). Se espera `miss 0`, `covers a visible bg line 0` y `also used by the bg 0`:

    python3 tools/mode5/m5eval.py $V.bin src/mode5_table.bin 'trazas/mame_r1[5-8].trace'
    # repetir la prueba apartada (1,88 % y 1,33):
    python3 tools/mode5/mode5_tables.py $V.bin h0.bin h0.txt 'trazas/mame_*.trace' --holdout '*mame_r1[5-8].trace'
    python3 tools/mode5/mode5_fuse.py $V.bin h0.bin h0.bin h1.bin h1.txt 'trazas/mame_*.trace' --holdout '*mame_r1[5-8].trace'
    python3 tools/mode5/m5eval.py $V.bin h1.bin 'trazas/mame_r1[5-8].trace'

**Regenerar la tabla de la ROM** (`tabla_v006.bin` está en el mismo ZIP):

    python3 tools/mode5/mode5_tables.py $V.bin extra.bin extra.txt 'trazas/mame_*.trace' 'trazas/gpgx_*.trace'
    python3 tools/mode5/mode5_fuse.py $V.bin trazas/tabla_v006.bin extra.bin src/mode5_table.bin tabla.txt 'trazas/mame_*.trace'

**Franjas negras:** `run_gpgx.py $V.bin b33 --random 33 --snapevery 12` (y 54, 55) y revisar las capturas de la fortaleza.

## 7. Pendiente (consola)
1. Amigos de la estación: los 7 con su color, y si se ven puntos en el borde izquierdo a la altura del corte.
2. Fluidez de la v0.07 frente a la v0.06 en la fortaleza y el robot final.
3. Línea rojiza: A, B (principal), C y D de la v0.07, en el mismo punto del juego.
