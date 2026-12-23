# Notas de desarrollo — v1.0.1

Presentación y parche: [README](../README.md). Todas las órdenes se ejecutan desde la raíz del repositorio.

Port nativo: el código 68000 original de la placa System C-2 se ejecuta tal cual en
Mega Drive. Solo se parchean los accesos al hardware que no existe en la consola
(106 parches, verificados byte a byte) y se añade en huecos vacíos de la ROM:
capa de compatibilidad (0x080000, 5,5 KiB), tabla de color CIELAB (0x090000, 64 KiB),
driver Z80 de voces (0x0A0000, 8 KiB), PCM de las voces uPD7759 (0x0A2000 y 0x180000) y
tablas de distancia de color (0x1E0000 y 0x1F0000, 64 KiB cada una).

Novedades de la v1.0.1: corregida la corrupción de pantalla en la pelea con el robot final (`docs/V101_REPORT.md`).

Novedades de la v1.0 (detalles en `docs/V10_REPORT.md`):
- música más presente durante las voces, título «Port by Retroplayingbcn» y colores correctos en el título y la demo.

Novedades de la v0.07 (detalles en `docs/V007_REPORT.md`):
- menos lag, cortes de paleta siempre en su sitio y los 7 amigos de Sonic con su color.

Novedades de la v0.06 (pulido final; detalles en `docs/FINAL_POLISH_REPORT.md`):
- franjas negras de la fortaleza y línea negra del PAL experimental corregidas (fila del plano perdida, parche 0x396C);
- sin destellos de color en los cambios de escena (estación, nubes del despegue);
- amigos de Sonic en la estación final: 5 de 7 con su color (corte ajustado solo en esa escena);
- crédito del título en gris 0xCCC; cabecera v0.06;
- variantes A/B/C/D para aislar la línea rojiza en consola (`docs/HARDWARE_TEST_GUIDE.md`);
- el sonido no cambia.

Novedades de la v0.05.1 (tras las fotos de Retroplayingbcn en consola real; detalles en `docs/V0051_REPORT.md`):
- colores «en negativo» corregidos en el modo 5 (nave en las nubes del despegue, disparos frente a Robotnik): las tablas
  saben ahora qué líneas de fondo se ven de verdad (trazas MAME con visibilidad) y usan un «plan C» cuando una línea de
  fondo queda tapada del todo tras empezar la escena;
- crédito del título con una fuente en negrita (trazos verticales de 2 píxeles) para que se lea en un CRT;
- ducking de la música a la mitad (`DUCK_TL=8`: −4,7 dB medidos en vez de −8,4 dB);
- las ROM se compilan en `build/release/v<versión>/`.

Novedades de la v0.05:
- escrituras YM de la música a través de una cola en el Z80 (un solo BUSREQ por fotograma), para la consola real;
- modo 5: paletas precalculadas fuera de la MD (`tools/mode5/`); el corte en HBlank solo se usa donde hace falta;
- START pausa la partida y el título muestra «Port by Retroplayingbcn»;
- variante PAL experimental con la velocidad corregida;
- ROM de diagnóstico v0.05 y guía de prueba en consola (`docs/HARDWARE_TEST_GUIDE.md`);
- todas las ROM se compilan con `tools/build_release.sh [ruta/a/sonicfgt.zip]` (v0.05.1: en `build/release/v<versión>/`).

Detalles en `CHANGELOG.md`, `docs/V0051_REPORT.md`, `docs/PHASE5_REPORT.md`, `docs/GAMEPLAY_REVERSE_ENGINEERING.md` y `KNOWN_ISSUES.md`.

## Compilar

Requisitos: `python3` (+ numpy para las herramientas de prueba), `make`,
`binutils-m68k-linux-gnu` y `binutils-z80` (paquetes apt).

    make ROMSET=/ruta/a/sonicfgt.zip      # set MAME "sonicfgt" (World), zip o carpeta
    # -> build/CosmoFighter_MD_v1.0.1.bin, los dos IPS, patchlog, SHA256SUMS_v1.0.1.txt
    #    build/sound/: samples.csv/.md, wav/, pcm_place.txt, z80_driver.lst

Sin compilar, con el IPS que no lleva ningún dato arcade (recomendado para compartir):

    python3 tools/rebuild_rom.py sonicfgt.zip out/
    python3 tools/apply_ips.py out/sonicfgt_68k.bin CosmoFighter_MD_v1.0.1_code.ips CosmoFighter_MD_v1.0.1.bin
    python3 tools/add_voices.py out/ CosmoFighter_MD_v1.0.1.bin    # decodifica e inserta las voces

`CosmoFighter_MD_v1.0.1.ips` (completo, incluye el PCM) se aplica igual, sin el tercer paso.
SHA-256 esperado: `SHA256SUMS` (comprobado: el IPS de solo código más `add_voices.py` da la ROM principal idéntica byte a byte).

## Controles (mando de 3 botones)

| Mando MD | Arcade |
|---|---|
| START | Moneda (COIN 1); la partida empieza sola tras el crédito |
| A | Disparo (Button 1) |
| B | Transformación (Button 2) |
| C | Palanca / lever (Button 3) |
| Izquierda / Derecha | Joystick |

## Opciones de compilación

    make ALLOC_MODE=5        # 5 = tablas precalculadas (por defecto); 4 = modo 3 + cambio de CRAM en HBlank; 0..3 como en v0.02
    make COLOR_QUANT=lab     # lab (por defecto) o chan
    make variants            # build/variant_alloc0..4.bin
    make EXPERIMENT=1        # SOLO pruebas: desactiva las voces (medir su coste)
    make EXPERIMENT=6        # SOLO pruebas: sin música FM (medir la calidad de las voces)
    make EXPERIMENT=7        # SOLO pruebas: DAC mudo (medir el ducking)
    make PROFILE=1           # SOLO pruebas: contadores de perfil (inactividad, escrituras YM)
    make DUCK_TL=4           # ducking: pasos de 0,75 dB en los portadores FM (0 = desactivado; 4 por defecto desde la v1.0, antes 8)
    make VOICE_RATE=16000 ROM4M=1   # voces a 16 kHz en cartucho de 4 MiB (variante de máxima fidelidad)
    make PACE_TIMED=0 VOICE_RATE=7850   # reproductor antiguo guiado por el contador V (solo para comparar)
    make OBJ_FAST=0 HINT_STALE=0 EDGE_LATE=0   # v0.07: vuelve a los bucles de la v0.06 (para comparar)
    make HGROUP=4            # colores por HBlank en el cambio de paleta (4, 5, 6 u 8)
    python3 diag/build_diag.py out/      # ROM de diagnóstico (no necesita el set arcade)

Variantes ya compiladas en `build/release/v1.0.1/` (los arreglos de color de la v0.05.1 y v0.06 son del modo 5: `_mode4` y `_stable_mode3` no los llevan; el de las franjas negras sí):
- `_mode4` (asignador dinámico de la v0.04);
- `_stable_mode3` (sin HBlank: menos lag);
- `_maxfidelity_16k` (voces a 16 kHz, 4 MiB);
- `_pal_experimental` (velocidad corregida en PAL);
- `_musica_como_v007` (música más baja con voces, como hasta la v0.07);
- `_sin_atenuacion` (sin ducking, para la prueba de sonido en consola);
- v0.06, línea rojiza: `_mode5_sin_hblank` (A), `_diag_C_solo_cambios` (C), `_diag_D_marca_linea` (D); la principal es B.

## Estructura

- `src/md_compat.s` — capa de compatibilidad 68000 (VBlank, HBlank, asignador de paletas, `ObjOut`, YM, uPD).
- `src/z80_driver.s` — driver Z80: DAC PCM temporizado por ciclos (DLY/FRAC en 0x1F0C/0x1F0D), mailbox en Z80 0x1F00, tabla de 32 samples en 0x1F10.
- `diag/` — ROM de diagnóstico para consola real (`diag.s`, `build_diag.py`, `mkfont.py`).
- `src/ram_layout.inc/.json` — mapa de la RAM de la capa (0xFF0500–0xFF0FFF).
- `tools/upd7759_extract.py` — decodificador ADPCM uPD7759 (algoritmo de MAME) → WAV/PCM y tabla.
- `tools/build_sound.py`, `tools/add_voices.py` — colocación del PCM en la ROM.
- `tools/rebuild_rom.py`, `tools/patch_md.py`, `tools/make_ips.py`, `tools/apply_ips.py`, `tools/dis.sh`.
- `tools/mame/` — arnés MAME (`sync_capture.lua`) y trazas; `tools/gpgx/run_gpgx.py` — Genesis Plus GX (libretro);
  `tools/blastem/` — BlastEm bajo Xvfb; `tools/compare_sync.py`, `de.py`, `lagtab.py`, `voicecmp.py` — comparativas;
  `tools/gpgx/batch.py` (lag con varias semillas), `tools/gpgx/run_diag.py` (ROM de diagnóstico),
  `tools/voice_quality.py`, `tools/voicebal.py`, `tools/duckbal.py` — medidas de voz y ducking.
- `docs/` — informes de las fases 1–5, `FINAL_POLISH_REPORT.md` (v0.06), `HARDWARE_TEST_GUIDE.md`, `GAMEPLAY_REVERSE_ENGINEERING.md`; las carpetas `docs/test/` que citan los informes no se publican.

## Pruebas

MAME (sin pantalla), partida completa con entradas fijas y semilla fija:

    SEEDRNG=1 SNAPEVERY=300 GMAX=9900 LOG=md.log AUDLOG=aud.txt tools/mame/run_mame.sh 900 genesis \
        -cart build/release/v0.05.1/CosmoFighter_MD_v0.05.1.bin -nothrottle -video soft \
        -snapshot_directory out_md -autoboot_script tools/mame/sync_capture.lua
    # igual con "sonicfgt -rompath <carpeta>" para el arcade; luego tools/compare_sync.py

Genesis Plus GX (necesita `libretro-genesisplusgx`):

    python3 tools/gpgx/run_gpgx.py build/release/v0.05.1/CosmoFighter_MD_v0.05.1.bin out/ --seed --gmax 9900 --snapevery 300
    # --region pal | --random 1 | --reset-at 2500 | --wav out.wav

`SEEDRNG`/`--seed` igualan la semilla del RNG al meter la moneda (solo en el arnés; la ROM no lo hace).

Medidas de la fase 4 (ver `docs/PHASE4_REPORT.md`):

    python3 tools/gpgx/batch.py out/ m5=build/release/v0.05.1/CosmoFighter_MD_v0.05.1.bin --fixed --random 2,3,4,5 -j 4   # lag
    make EXPERIMENT=6 && python3 tools/gpgx/run_gpgx.py build/release/v0.05.1/CosmoFighter_MD_v0.05.1.bin v6/ --gmax 3000 --psg 0 --wav v6/audio.wav
    python3 tools/voice_quality.py build/sonicfgt_upd7759.bin v6/                                    # calidad de voz
    # ducking: run_gpgx con un build EXPERIMENT=7 (y DUCK_TL=0 como referencia), luego
    python3 tools/duckbal.py v6/ x7_ref/ x7_build/
    python3 diag/build_diag.py out/ && python3 tools/gpgx/run_diag5.py out/CosmoFighter_MD_diag_v0.05.bin d/ [--region pal]

Tablas del modo 5 (v0.05.1; ver `docs/V0051_REPORT.md`):

    RSEED=3 TRACE=t/mame_r3.trace GMAX=9900 tools/mame/run_mame.sh 1500 genesis -cart <rom> -nothrottle -video none \
        -autoboot_script tools/mame/paltrace.lua        # traza con líneas de fondo visibles (VIS); RSEED=0 fijas, NOFIRE=1
    python3 tools/gpgx/run_gpgx.py <rom> g/ --random 3 --trace t/r3.trace   # GPGX (sin VIS)
    python3 tools/mode5/mode5_tables.py <rom> src/mode5_table.bin informe.txt 't/*.trace' [--holdout 't/mame_r1[5-8].trace']
    python3 tools/mode5/m5eval.py <rom> src/mode5_table.bin 't/mame_r1[5-8].trace'   # error de color por plan
    SNAPS=1530 VDPFULL=d/ ... sync_capture.lua ; python3 tools/vislines.py d/G1530.bin   # píxeles visibles por línea
