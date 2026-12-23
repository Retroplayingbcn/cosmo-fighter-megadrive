# Informe Fase 3 — SegaSonic Cosmo Fighter MD v0.03

ROM: `build/CosmoFighter_MD_v0.03.bin`, SHA-256 `95a5a724299090f5137d1d42621317cbadd3cd279dcdac333911b8de261dbc88`
(compilación limpia = ROM probada; checksum 0xA485; 100 parches). Parte de la v0.02 sin reiniciar nada: el
código 68000 arcade sigue intacto salvo los puntos parcheados (lista completa en `build/patchlog_v0.03.txt`).

Clasificación usada: **Verificado** (hay prueba en `docs/test/v0.03/`), **Hipótesis**, **Pendiente**.

Entorno de prueba: MAME 0.264 (drivers `sonicfgt` y `genesis`), Genesis Plus GX (libretro, frontend propio
`tools/gpgx/run_gpgx.py`), BlastEm 0.6.3 (Xvfb + xdotool). "G" = tiempo de juego: 300 + VBlanks desde la moneda.
"Lag" = VBlanks en los que el juego no avanza, contados desde la moneda (`lagc` en los logs). `SEEDRNG=1` fija
la semilla del RNG al meter la moneda en las dos máquinas para que la partida sea la misma.

---

## P1 — Paletas

**Causa (Verificado en v0.02):** en esas escenas hay más de 4 líneas de paleta en pantalla y ninguna pareja es
parecida, así que cualquier fusión estropea algo. Pero las líneas en conflicto casi siempre están en franjas
verticales distintas (Sonic en la cabina abajo, planeta arriba; Eggman abajo, robot arriba; disparos y llamas
abajo, enemigos arriba).

**Solución (`ALLOC_MODE=4`):**
1. `ObjOut` (sustituye el bucle de piezas 0x38E4–0x38F9) cuenta celdas por línea de paleta y guarda la
   línea de pantalla más alta y más baja de cada una (`SPR_YACC`), solo para piezas visibles.
2. `SepScan` marca qué parejas de líneas de sprite están separadas (hueco ≥ 8 líneas).
3. El asignador (modo 3 de la v0.02) puede poner una pareja separada en la misma línea de la MD.
4. `SplitFrame` escribe la paleta de arriba en VBlank y programa la interrupción H (reg 10) en la línea
   intermedia; `HInt` escribe los 15 colores de abajo en 4 grupos (4+4+4+3), esperando al HBlank (bit 2 de estado).
5. **Seguridad del VDP:** la interrupción solo toca el VDP si `E082 = 0` y el PC interrumpido está fuera de
   0x30A2–0x3101 y 0x3624–0x3655 (las dos zonas donde el juego tiene a medias una dirección de VDP). Regla
   obtenida con un tap de todos los accesos al VDP de la partida completa (`VDPLOG`). Si no se cumple, el
   fotograma se cuenta como "perdido" y queda la paleta de reserva. La interrupción de nivel 4 que no es
   nuestra se pasa al manejador arcade 0x5CC (el juego activa IE1 en 0x31A8).
6. Si la reasignación termina tarde (fuera de VBlank) se arma en modo "sondeo" (ARM=3) y la interrupción espera la
   línea correcta. Si los sprites se tocan (no hay hueco) se pinta la línea con más celdas (`SPLIT_FALLS`).

**Resultados (Verificado, `docs/test/v0.03/capturas/`):**

| Caso | v0.02 | v0.03 |
|---|---|---|
| G=9600 Sonic en la cabina | oscuro (paleta del planeta) | correcto; píxeles ΔE>10 en su caja 10,65 % → 1,74 %, ΔE medio 7,50 → 3,64 |
| G=8100 cápsula de Eggman | verde (paleta del robot) | roja, como el arcade |
| G=3000 y G=5700 disparos | gris/cian | naranja |
| Llamas del propulsor | gris | naranja (mismas capturas) |
| G=6000 nave del jugador | (bien) | bien; en una versión intermedia salía con colores de Eggman, corregido con el armado temprano |

- Píxeles con color ajeno al arcade, partida completa: v0.02 0,32 %, v0.03 0,30 % (la métrica global apenas se mueve
  porque los casos arreglados son áreas pequeñas; por eso se mide también la caja del sprite).
- Fotogramas con franja en MAME: 3.732 correctos, 1 perdido, 30 con reserva (sprites tocándose), 0 saltados.
  GPGX: 3.501 correctos, 14 perdidos. Ver KNOWN_ISSUES 2.
- **Parpadeos / VRAM:** no se escribe VRAM desde la interrupción H, solo CRAM. Capturas cada 300 VBlanks en los
  tres emuladores sin tiles corruptos (Verificado por inspección visual de las hojas de contacto). Los fotogramas
  perdidos sí producen un parpadeo de color de 1 fotograma (~1 %).
- **Rendimiento:** ver P3; el modo 4 cuesta ~4 lag en MAME y ~26 en GPGX respecto al modo 3.

## P2 — Voces uPD7759

- **Decodificador (Verificado):** `tools/upd7759_extract.py` implementa el ADPCM del uPD7759 siguiendo
  `src/devices/sound/upd7759.cpp` de MAME (tabla de pasos, estados, silencios, repeticiones). Las 32 entradas de
  epr-17176.ic4 (banco 0: 0–16, banco 1: 0–14) se convierten a PCM. La salida se comparó con la grabación de
  audio del arcade en MAME (correlación de envolvente en la tabla de abajo). No hay sonido recreado: todo sale de
  la ROM del usuario.
- **Tabla de samples:** `sound/samples.md` / `samples.csv` (offset en la ROM uPD, bytes, segundos, id del juego,
  fotogramas que pide el juego). b1_s14 está vacío en la ROM original (3 bytes). WAV de cada sample en `sound/wav/`.
- **PCM:** 8000 Hz, 8 bits sin signo, 616 KiB (370 KiB en 0x0A2000 y 246 KiB en 0x180000) (`sound/pcm_place.txt`).
- **Driver Z80 (`src/z80_driver.s`):** mailbox en Z80 0x1F00 (orden, estado), tabla de 32 samples en 0x1F10
  (dirección y longitud de 24 bits), lectura del PCM por la ventana de banco de 32 KiB, escritura al DAC (YM2612
  reg 0x2A, DAC activado con 0x2B). En reposo no toca el bus del 68000 ni lee VCOUNT.
- **Redirección:** la escritura del 68000 al uPD (0x1273C) va a `UPD_Write`: guarda la orden, activa BUSY y
  avisa al Z80. `SoundPoll` mantiene el bit BUSY (FF808E bit 6, sombra del puerto C) mientras el Z80 reproduce.
  El juego solo lee el puerto C a través de su rutina de entradas 0x3E2E; no espera a BUSY.
- **Arbitraje del bus:** las escrituras YM del 68000 piden el bus del Z80 solo mientras éste reproduce
  (`Z80_ACTIVE`); todas ocurren en contexto de interrupción (Verificado con traza). El Z80 nunca escribe en los
  registros YM que usa la música salvo 0x2A/0x2B.
- **Sincronización (Verificado, `docs/test/v0.03/voces_arcade_vs_v0.03.md`):** 22 peticiones de voz en la
  partida del arcade; 16 casan por G con la v0.03 (las otras 6 difieren porque la partida diverge, no por audio).
  Desfase de inicio +1 a +6 G = lag acumulado del juego; la orden llega al Z80 en el mismo VBlank. Correlación
  de envolvente arcade/MD 0,86–0,97 (bajas 0,42 / 0,49 / 0,68 donde la voz se mezcla con música fuerte).
  Duración de BUSY arcade / MAME / GPGX dentro de ±2 fotogramas (136/278/160/340/124/179).
- **FM/PSG:** música FM y PSG siguen sonando. **Canal FM 6:** el DAC lo ocupa; se pierden 84 de 399 notas de ese
  canal en la partida (Verificado). La música usa los 6 canales, no hay dónde moverlo. En BlastEm la
  correlación del canal 6 con el arcade es 0,98 fuera de las voces.
- **Volumen:** voz/música RMS arcade 2,2–7, MD 1,1–2,7 (Verificado). Pendiente: atenuar FM durante la voz.

## P3 — Lag

Perfilado con contadores en la propia ROM (`PROF_*`: reasignaciones, líneas de VBlank consumidas, líneas de
HBlank, reconstrucciones de matriz, armados tardíos) y con builds experimentales (`EXPERIMENT=1` sin voces;
variantes de `ObjOut`/`SprOut`).

| Coste encontrado | Medida | Corrección |
|---|---|---|
| `SepScan` en cada VBlank | dominante en MAME | 1 de cada 4 VBlanks + forzado cuando cambia algo |
| Matriz de distancias de color recalculada en cada reasignación | 823 reasignaciones → 617 reconstrucciones | caché con clave (`PAL_GEN`, máscara de líneas, origen) |
| Conversión de colores de la franja cada fotograma | — | `SplitBufs` en caché |
| `JSR SprOut` por cada pieza de sprite | GPGX: sin voces 116 lag (las voces no eran la causa); con el bucle completo sustituido 47 | `ObjOut` reemplaza el bucle 0x38E4–0x38F9 |
| `UploadPalette` | — | una sola dirección y 64 escrituras seguidas |
| Z80 en reposo leyendo VCOUNT, busreq en cada escritura YM | robos de bus | Z80 en reposo fuera del bus; busreq solo con voz sonando |
| ScanBG / transferencias VDP | sin cambio de coste medible | sin tocar |

**Resultado en MAME, entradas y semilla fijas (Verificado, `docs/test/v0.03/lag_mame.md`):**

| G | arcade | v0.02 | v0.03 | v0.03 modo 3 |
|---|---|---|---|---|
| 1200 (despegue) | 12 | 62 | 30 | 24 |
| 3000 | 12 | 71 | 32 | 27 |
| 6600 | 12 | 94 | 33 | 28 |
| 9600 (final) | 22 | 113 | 55 | 51 |

(La v0.02 se midió como 104 frente a 16 en la fase 2 con otro método de recuento; con el método actual son 113
frente a 22 en la misma partida. La comparación vale dentro de cada tabla.)

**Genesis Plus GX (Verificado, `docs/test/v0.03/gpgx/`):** entradas fijas: v0.02 45, v0.03 66, modo 3 40.
Entradas aleatorias semillas 1/2/3: v0.02 81/81/84, v0.03 102/136/125, modo 3 69/85/83. En GPGX el modo 4
pierde frente a v0.02; el modo 3 gana siempre. Por eso se entrega el modo 3 como alternativa.

## P4 — Compatibilidad

| Prueba | Resultado |
|---|---|
| MAME 0.264 `genesis` | partida completa G0–9900, sin cuelgues (Verificado) |
| Genesis Plus GX NTSC | partida completa, sonido correcto con las opciones del core fijadas (Verificado) |
| Genesis Plus GX PAL | partida completa, lag 27, voces misma duración en segundos, juego 17 % más lento (Verificado) |
| Reset de consola en mitad de una voz (GPGX, fotograma 2500) | rearranca, nueva partida con voces y paletas normales hasta G≈3000 (Verificado, `gpgx/rst.log`) |
| BlastEm 0.6.3 | partida completa con la ROM final, capturas cada 5 s (Verificado, `blastem/`) |
| 3 partidas con entradas aleatorias (GPGX) | sin cuelgues hasta G=9900 (Verificado) |
| Continuar / game over | No alcanzado: sin disparar ni moverse la nave no muere antes del final (`gpgx/cont.log`, `cont_sheet.png`). Pendiente |
| Rutas alternativas | solo se vio una ruta en todas las partidas. Pendiente |
| Registro 11 bit 7 | el juego escribe 0x8B00/0x8B80 (3D4A/3D66), sin efecto visible en 3 emuladores. Hipótesis: inocuo |
| Registro 0 | 0x8004 (parche 0x3714), HInt solo con IE1 |
| HBlank / VBlank | VBlank → `MD_VInt` → 0x93FC; HBlank → `HInt` o 0x5CC. Verificado en los 3 emuladores |
| Hardware real | la v0.02 funciona en la Mega Drive de Retroplayingbcn; la v0.03 no está probada en consola. Pendiente |

Kega Fusion, Exodus y Everdrive no se pudieron ejecutar aquí (no hay versión para este Linux sin pantalla o es
hardware); no se dan resultados para ellos.

## P5 — Regresión

- **Partida de referencia:** 9.900 VBlanks, mismas entradas y semilla en arcade, v0.02 y v0.03 (MAME), con
  vídeo y sonido: `docs/test/v0.03/comparativa_arcade_v002_v003.mp4` (161 s, arcade | v0.02 | v0.03 lado a lado;
  pistas de audio v0.03 (por defecto), arcade y v0.02).
- **Capturas sincronizadas:** `capturas/G3000, G5700, G6000, G8100, G9600` y `resumen_P1_arcade_v002_v003.png`.
- **Paleta:** píxeles con color ajeno 0,32 % → 0,30 %; caja de Sonic G=9600 ΔE>10 10,65 % → 1,74 %.
- **Lag:** tablas de P3. **Audio:** tabla de voces, logs `logs/audio_*.txt`.
- **RAM (Verificado, `ramcheck_resumen.txt`, log completo `ramcheck.txt.gz`):** el juego solo escribe en la RAM
  de la capa en las sombras de E/S (0xFF0580–0xFF05A5) y de paleta (0xFF0600–0xFF09FF), que son las previstas. La
  zona 0xFF0B70–0xFF7FFF nadie la escribe.
- **Entradas aleatorias y RNG libre:** 3 partidas en GPGX con v0.02, v0.03 y modo 3: sin cuelgues, lag arriba.

## Entregables

`build/`: ROM, IPS completo, IPS sin datos arcade (`_code.ips` + `tools/add_voices.py`), SHA256SUMS, patchlog,
listados. `build/experimental/`: v0.03 modo 3 (ROM + IPS). `build/variants/`: modos 0–4. `sound/`: tabla, WAV,
PCM, colocación, listado del driver Z80. Fuente completa en `src/` y `tools/`.
