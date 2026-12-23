# Changelog

## v1.0.1 — 2026-12-23
SHA-256 de la ROM principal: `577c67dc890b1ea4d6fbbc3a5482d7892238d52a8aa1839dcaac02e6c2b9122d`. Detalles en `docs/V101_REPORT.md`.

- **Corregido:** la pantalla se corrompía y el juego se paraba unos 3 segundos en la pelea con el robot final. La rutina de
  sprites del arcade no contemplaba que el VBlank llegase con la lista a medio hacer.
- Cabecera v1.0.1, serie `GM CFMD0001-11`.

## v1.0 — 2026-12-23 (versión final)
SHA-256 de la ROM principal: `daedd20c308b6a0775da8dee5d7a7d35ae8cfff1df2a90ad4c91f50ea5226e2e`. Detalles en `docs/V10_REPORT.md`.

- **Música más presente con voces:** `DUCK_TL` 8 → 4 (baja 2,5 dB en vez de 4,9 dB). La mezcla anterior sigue en `_musica_como_v007`.
- **Título:** «Port by Retroplayingbcn».
- **Corregido:** color de fondo incorrecto durante unas 6 líneas al recargar paletas (`UploadPalette`).
- **Título y demo** incluidos en la tabla del modo 5 (467 claves, `m5miss` 0).
- **Cabecera** v1.0, serie `GM CFMD0001-10`.
- Probada por Retroplayingbcn en consola la v0.07: todo funciona.

## v0.07 — 2026-12-23 (color del modo 5 y rendimiento)
SHA-256 de la ROM principal: `208bceaebc8994bc4fef0fc11ab6a6b45041cfc53fe55cd2e87b85fdbaa067e8`. Detalles en `docs/V007_REPORT.md`.

- **Lag (GPGX, 13 partidas):** 113,8 → 75,4. Bucle de sprites y `ScanBG` más rápidos (`OBJ_FAST`); bordes y separación
  después de la DMA (`EDGE_LATE`).
- **Franjas perdidas:** la interrupción H que quedaba pendiente tras un parón se ignora (`HINT_STALE`). Cortes fuera de sitio: 8–33 → 0 por partida.
- **Color:** las paletas que comparten línea se mezclan color a color (tabla `M5T3`, `tools/mode5/mode5_fuse.py`). ΔE medio
  de los sprites en partidas apartadas: 2,27 → 1,33. 366 claves, `m5miss` 0, también en PAL.
- **Amigos de Sonic:** los 7 con su color; el corte ajustado se revisa durante toda la escena y tiene una segunda línea.
- **Medida de lag** corregida (`lagt`). `FINAL_POLISH_REPORT.md`: T=249 → T=248.
- **Cabecera** v0.07, serie `GM CFMD0001-07`. Sonido y parche 0x396C sin cambios.
- Herramientas nuevas: `tools/objout_fuzz.py`, `tools/mode5/mode5_fuse.py`; `KEYLOG`, `SPLITLOG` y `SPLITCHK` en `run_gpgx.py`; `HIST` en `paltrace.lua`.

## v0.06 — 2026-12-07 (pulido final)
SHA-256 de la ROM principal: `e4fc232afabe8a7de2fdc3f7ffa644499538bb5d1fa14e2c275f9b3311ebc31b`. Detalles en `docs/FINAL_POLISH_REPORT.md`.

- **Franjas negras en la fortaleza** (foto 4 de Retroplayingbcn) y **línea negra del PAL experimental:** se perdía una fila del
  plano A cuando el juego actualizaba el scroll dos veces antes de que la VBlank escribiera la fila. Parche 106 en
  0x396C (`move.b` → `or.b` del aviso de fila). GPGX, semillas 33/54/55: franjas → 0.
- **Destello al cambiar de escena** (estación, nubes del despegue): las tablas del modo 5 reservan las líneas de fondo
  visibles que ScanBG aún no ha contado. Partidas apartadas: 68–90 → 0 fotogramas con el fondo pisado.
  `STALE_VIS=0` reproduce la tabla de la v0.05.1.
- **Amigos de Sonic en la estación final:** corte ajustado solo en esa escena (Sonic por debajo de la fila 104).
  MAME y GPGX: 5 de 7 amigos con su color y Sonic correcto; el oso y el zorro siguen aproximados.
- **Crédito del título** en gris 0xCCC en lugar de blanco (brillaba demasiado en el CRT). Misma fuente.
- **Cabecera** v0.06, serie `GM CFMD0001-06`.
- **Variantes para la línea rojiza:** A `_mode5_sin_hblank`, B principal, C `_diag_C_solo_cambios`, D `_diag_D_marca_linea`.
- Sonido sin cambios (8000 Hz, `DUCK_TL=8`, cola YM y BUSREQ de la v0.05.1).
- Herramientas: reproducción de entradas por fotograma de juego en GPGX (`INPLOG`/`INFILE`), MAME (`sync_capture.lua`,
  `paltrace.lua`), `RAMDUMP`/`RAMPOKE`, `HDIAG=3/5` (solo pruebas), `tools/audit_*.py`, `tools/vdpwrites.py`.

## v0.05.1 — 2026-12-07 (corrección tras la prueba de Retroplayingbcn en consola real)
SHA-256 de la ROM principal: `5dff0547ef267a68f641a3f2c58f2825cc87ddd5b26fa0921f67cd9aaee2bc57`. Detalles en `docs/V0051_REPORT.md`.

- **Colores «en negativo» (modo 5):** la nave en las nubes del despegue salía como silueta azul y los disparos del
  jugador frente a Robotnik como anillos azules. Causa: líneas de fondo tapadas del todo (o que ya no estaban en los
  planos) contaban como ocupadas. Las tablas del modo 5 se generan ahora con trazas MAME que anotan las líneas de fondo
  visibles, y llevan un **plan C** para cuando una línea de fondo queda tapada tras empezar la escena (contador
  `BG_AGE` en fotogramas de juego). Partidas apartadas: fusiones visibles 45,8 % → 35,0 % de los fotogramas, error medio
  a la mitad, 0 fotogramas con un fondo visible pintado con colores de sprite.
- **Crédito del título:** fuente en negrita con trazos verticales de 2 píxeles, para el CRT.
- **Ducking:** `DUCK_TL` 16 → 8 (la música baja 4,7 dB durante las voces en vez de 8,4 dB).
- **Resultados de Retroplayingbcn en consola** con la v0.05 y su ROM de diagnóstico: `docs/test/v0.05/hardware/`.
- Herramientas: `tools/vislines.py`, `tools/mode5/m5eval.py`, `VDPFULL=` en `sync_capture.lua`, `m5c`/`bgage` en `run_gpgx.py`.
- Las ROM se compilan en `build/release/v0.05.1/`. En el color, `_mode4` y `_stable_mode3` no cambian (tienen el mismo fallo; la fuente y el ducking sí cambian).

## v0.05 — 2026-12-07 (Fase 5: hardware real, modo 5, PAL, diagnóstico)
SHA-256 de la ROM principal: `b0881d938ff0b8d69f4307c406e4652551f3cace4774f9a261c6dc9f9975ae2b`. Todas las ROM salen de `tools/build_release.sh` y son reproducibles. Detalles y medidas en `docs/PHASE5_REPORT.md`.

- **Sonido (consola real):**
  - cola de escrituras YM en el Z80 (`YMQ=1`): el 68000 deja las escrituras en RAM y en cada VBlank las pasa al Z80 con un solo BUSREQ;
  - el Z80 las escribe entre muestras, esperando el bit de ocupado del YM;
  - variante `_sin_atenuacion` (sin ducking) para aislar la distorsión que Retroplayingbcn oyó en la v0.04.1.
- **Modo 5 (por defecto):** asignación de paletas precalculada fuera de la MD (`tools/mode5/`) a partir de 30 partidas en MAME y GPGX.
  - Tabla de 3,6 KiB con búsqueda por hash y respaldo dinámico (modo 4).
  - El corte en HBlank solo se usa en las escenas con plan B.
  - Lag igual al del modo 4 y un 20 % menos de fotogramas con HBlank. Con `M5_SPLIT=0` no usa HBlank y su lag es el del modo 3.
- **Pausa:** START pausa y reanuda durante la partida. En el título y la demo sigue siendo moneda y empezar. Nuevo parche en la espera de fotograma (0x3E12).
- **Título:** «PORT BY RETROPLAYINGBCN.ES» en la pantalla de título.
- **PAL experimental** (`PALCOMP=2`, `_pal_experimental.bin`): 6 fotogramas de juego por cada 5 VBlanks. La partida dura en PAL lo mismo que en NTSC (163,9 s frente a 163,5 s).
- **ROM de diagnóstico v0.05:**
  - tonos a 8/11/12/16 kHz;
  - música con cola Z80 frente a BUSREQ;
  - HBlank con grupos de 1 a 8;
  - prueba de FIFO;
  - contadores que sobreviven a RESET.
  - Se corrigió un bloqueo de la prueba 3 (VBlank tardía con DMA en pantalla activa).
- **Variantes:**
  - `_mode4`;
  - `_stable_mode3`;
  - `_maxfidelity_16k` (4 MiB, sin cola YM);
  - `_pal_experimental`;
  - `_sin_atenuacion`.
- **Ingeniería inversa:** `docs/GAMEPLAY_REVERSE_ENGINEERING.md` (sin muerte ni game over, DIP, entradas, funciones de depuración).
- **Herramientas:**
  - `tools/mode5/mode5_tables.py` y `palquality.py`;
  - `tools/mame/paltrace.lua`, `ch6_notes.lua`, `keyon_rate.lua` y `arcade_ramdump.lua`;
  - `sync_capture.lua` admite `RSEED` (entradas aleatorias) y la RAM de la capa ampliada en el tap;
  - `tools/gpgx/run_diag5.py`, `pal_speed.py` y `run_gpgx.py --trace`;
  - `tools/ramtap_check.py`, `tools/ch6_lost.py` y `tools/build_release.sh`.
- **Makefile:** opciones nuevas `ALLOC_MODE=5` (por defecto), `M5_SPLIT`, `PALCOMP` y `YMQ`.

## v0.04 — 2026-12-06 (Fase 4: optimización, voces, hardware real)
SHA-256 de la ROM: `39602b7a429cc1cc048bebc7f471911fa3cc0a8cde35360a35e3670fddaf7e65`. La compilación limpia da la ROM probada. Checksum 0x9BC0, 104 parches. Detalles y medidas en `docs/PHASE4_REPORT.md`.

- **Voces:** el reproductor Z80 marca el ritmo contando ciclos (168 + 13·DLY T-states por muestra, con constantes NTSC/PAL que escribe el 68000) en lugar de leer el contador V. Las muestras se generan a 8000 Hz, la frecuencia nativa, con reconstrucción sinc.
  - SNR de la voz en GPGX: 10,0 → 16,3 dB.
  - Duración con música: +0,71 % → +0,40 %. En PAL: −0,00 %.
- **Ducking:** mientras suena una voz, solo bajan los portadores FM de cada canal según su algoritmo, con una rampa de 1,5 dB por fotograma.
  - Por defecto 12 dB nominales, 9,2 dB medidos.
  - Relación voz/música en GPGX: −0,9 → +7,6 dB.
  - Se ajusta con `DUCK_TL` (0 lo desactiva).
- **Lag del modo 4 (GPGX, 4 semillas aleatorias):** de 128 a 103 de media.
  - Cambios: tablas de distancia de color, caché por pareja de líneas, filtros e histéresis de reasignación, bordes Y solo cuando hay presión y en fotogramas alternos.
  - Modo 3: de 80 a 58. MAME (lag a G=9600): de 55 a 50.
- **Hardware real:**
  - la DMA del juego (0x3370 y 0x3422) pasa por `DMA_Kick`, que detiene el Z80 durante la transferencia si está sonando una voz;
  - todas las tomas del bus del Z80 se hacen con las interrupciones enmascaradas.
- **ROM de diagnóstico nueva** (`diag/`, sin datos del juego): tono con medida de frecuencia, DMA con y sin protección con verificación de la VRAM, cambio de CRAM en HBlank (grupos de 4/5/6/8), VRAM/CRAM/VSRAM/DMA y mandos de 3 y 6 botones. Guía en `docs/HARDWARE_TEST_GUIDE.md`.
- **Variantes:**
  - `CosmoFighter_MD_v0.04_stable_mode3.bin`: sin cambio de paleta en HBlank;
  - `CosmoFighter_MD_v0.04_maxfidelity_16k.bin`: voces a 16 kHz, cartucho de 4 MiB.
- **Makefile:** las opciones de compilación quedan en `build/config.stamp` y `build/sound.stamp`. Antes, `make VAR=x` podía reutilizar un objeto viejo.
  - `tools/add_voices.py` admite `--rate` y `--interp` (por defecto 8000 y sinc).
  - El IPS de solo código más `add_voices.py` sigue dando la ROM idéntica byte a byte.
- **Herramientas:** `tools/gpgx/batch.py`, `tools/gpgx/run_diag.py`, `tools/voice_quality.py`, `tools/voicebal.py`, `tools/duckbal.py` y `tools/voice_rate_eval.py`; perfiles con `PROFILE=1` (contador de inactividad, marcas para MAME y contador de escrituras YM). Builds de prueba: `EXPERIMENT=6` (sin música FM) y `EXPERIMENT=7` (DAC mudo).

## v0.03 — 2026-12-06 (Fase 3: paletas por franjas, voces uPD7759, lag, compatibilidad)
SHA-256 ROM `95a5a724299090f5137d1d42621317cbadd3cd279dcdac333911b8de261dbc88` (compilación limpia reproducible, idéntica a la ROM probada; checksum de cabecera 0xA485; 100 parches).

- **Paletas con cambio de CRAM a mitad de pantalla (Verificado en MAME, GPGX y BlastEm):** nuevo `ALLOC_MODE=4` (por defecto). Si dos líneas de sprite que no caben juntas están en franjas verticales separadas (hueco ≥ 8 líneas), comparten una línea de la MD: la paleta de arriba se escribe en VBlank y la de abajo en HBlank (interrupción H, nivel 4) en 4 grupos de colores. La interrupción solo toca el VDP si el bucle del juego está libre (`E082 = 0` y PC interrumpido fuera de 0x30A2–0x3101 y 0x3624–0x3655, regla comprobada con un tap del VDP en la partida completa). Si la interrupción no es nuestra salta al manejador arcade 0x5CC. Corrige Sonic oscuro (G=9600), cápsula de Eggman verde (G=8100), disparos/llamas grises (G=3000, G=5700). Píxeles con ΔE>10 en la caja de Sonic (G=9600): 10,65 % → 1,74 %.
- **Voces uPD7759 reales (Verificado):** las 32 entradas de epr-17176.ic4 decodificadas con el algoritmo ADPCM de MAME (upd7759.cpp) a PCM 8000 Hz 8 bits (31 con sonido, b1_s14 vacía) y reproducidas por un driver DAC en el Z80 (mailbox Z80 0x1F00). La escritura del 68000 al uPD (0x1273C) va a `UPD_Write`; BUSY se emula en la sombra del puerto C (FF808E bit 6) con la duración real del sample. FM y PSG se mantienen; el canal FM 6 se silencia mientras suena una voz (ver KNOWN_ISSUES).
- **Lag reducido (Verificado en MAME):** tras la moneda, a G=9600: arcade 22, v0.02 113, v0.03 55 (modo 3: 51). Causas medidas y corregidas: SepScan en cada VBlank (ahora 1 de cada 4 + forzado), matriz de distancias recalculada (ahora en caché con `PAL_GEN`), `JSR SprOut` por pieza de sprite (ahora `ObjOut` sustituye el bucle completo 0x38E4–0x38F9), bucle ocioso del Z80 leyendo VCOUNT (eliminado), busreq en cada escritura YM (ahora solo mientras el Z80 reproduce), `UploadPalette` con una sola dirección y 64 escrituras seguidas.
- **IPS sin datos de audio:** `CosmoFighter_MD_v0.03_code.ips` (71 KiB) solo lleva código; `tools/add_voices.py` decodifica las voces desde el `sonicfgt.zip` del usuario. Resultado idéntico byte a byte a la ROM completa. También se entrega el IPS completo.
- **Herramientas:** `tools/gpgx/run_gpgx.py` (Genesis Plus GX vía libretro, mismas entradas que el arnés MAME, NTSC/PAL, reset, entradas aleatorias, WAV), `tools/blastem/` (BlastEm 0.6.3 bajo Xvfb), `tools/upd7759_extract.py`, `tools/build_sound.py`, `tools/voicecmp.py`, `tools/lagtab.py`, `tools/de.py`; `sync_capture.lua` gana `VDPLOG`, `SATDUMP`, `VRAMDUMP`, `AUDLOG` y contadores de perfil.
- Variantes: `make variants` → `variant_alloc0..4.bin`; la v0.03 en modo 3 (sin interrupción H, menos lag, colores de v0.02) se entrega como alternativa.
- `make EXPERIMENT=1` solo para pruebas (sin voces); nunca es la ROM entregada.

## v0.02 — 2026-12-06 (Fase 2: colores de sprites)
SHA-256 ROM `f0ba6381d88ee0d292905e61ae8894465fe8c7cb3595d53fa5d757104fc03532` (compilación limpia reproducible, idéntica a la ROM probada).

- **Paletas de sprites (Verificado en MAME):** el escritor de la lista de sprites (0x38E4) pasa por `SprOut`, que cuenta celdas por línea de paleta C-2 y reasigna el campo de paleta del atributo. Cada VBlank (solo si cambió algo) un asignador reparte las 4 líneas de la MD entre las líneas de fondo usadas y las de sprite: 1) coincidencias exactas, 2) líneas libres, 3) si no caben, fusiona el par más barato (celdas × distancia de color, matriz de distancias en caché). Píxeles con color ajeno al arcade en la partida completa: v0.01 12,38 % de media → v0.02 0,32 % (mediana 0,00 %).
- **4 variantes de asignación** (`make variants`, `ALLOC_MODE=0..3`) medidas con capturas sincronizadas; por defecto la 3.
- **Conversión de color CIELAB** (LUT de 32768 entradas en 0x090000): elige el color MD más cercano en CIELAB en lugar de redondear cada canal. Error medio ΔE76 5,89 → 5,30, p95 14,4 → 10,3, máximo 26,7 → 15,9. Los grises ya no salen verdosos. `COLOR_QUANT=chan` recupera el método anterior.
- **Tiles basura en transiciones corregidos:** la capa solo toca el VDP (CRAM, lectura de VRAM) cuando el bucle principal del juego ha terminado el fotograma (0xFFE082 = 0 y 0xFF8001 & 0x1C ≠ 0). Comprobado en la secuencia de lanzamiento y en el final.
- **RAM de la capa movida a 0xFF0580–0xFF09FF:** la región de v0.01 (0xFFE580) NO era libre: la rutina 0x4748 borra 0xFFE200–0xFFF1FF en cada cambio de escena (borraba la sombra de paleta). Verificado con un tap de escritura en una partida completa.
- Cabecera: título v0.02. 95 parches (antes 93), capa de compatibilidad 2152 bytes + LUT 64 KiB.
- Herramientas nuevas: `tools/mame/sync_capture.lua` (capturas arcade/MD sincronizadas por VBlank, entradas idénticas, tap de RAM, volcado de paletas y máscaras de índices), `tools/compare_sync.py`, `tools/quant_eval.py`.

## v0.01 — 2026-12-06 (Build 001 + Build 002 + parte de 003)
- Reconstrucción validada del programa 68000 (4 EPROM intercaladas, 2 MiB, huecos a 0x00 como MAME).
- Cabecera Mega Drive en 0x100–0x1FF, checksum correcto, región JUE.
- Nuevo vector RESET → `MD_Reset`: TMSS, Z80 aparcado con el bus retenido por el 68000, puertos de mando, sombras de E/S; salta al RESET arcade original (0x20E).
- Nuevo vector IRQ6 → `MD_VInt`: lee el mando, rellena las sombras del 315-5296, convierte la paleta C-2 (xBGR 4+1 bits) a CRAM 9 bits y encadena al manejador original (0x93FC).
- 51 instrucciones de E/S redirigidas a sombras en RAM con el mismo formato (incluye MOVEP).
- 7 `lea $8C0000` → paleta en RAM.
- Escrituras YM3438 → YM2612 (0xA04000).
- VDP: bit IE0 forzado en los 29 puntos que escriben el registro 1; registro 12 0x51 → 0x81 (H40).
- Resultado en MAME (driver genesis): arranca, demo de atracción, START inicia la partida, música FM y PSG suenan.
