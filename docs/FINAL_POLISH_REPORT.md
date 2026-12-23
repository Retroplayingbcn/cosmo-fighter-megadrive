# Cosmo Fighter MD — v0.06 «pulido final»: informe

Base: v0.05.1 (SHA-256 `5dff0547…`). Sin reinicios ni reescrituras: tres correcciones locales en la capa de
compatibilidad, un parche nuevo del código arcade (106 en total) y una tabla del modo 5 regenerada.
Clasificación: **Verificado** (medido en emulador, con la prueba en `docs/test/v0.06/`), **Hipótesis**, **Pendiente**.
Nada de lo que sigue está comprobado en consola real: eso solo lo puede hacer Retroplayingbcn.

ROM principal: `CosmoFighter_MD_v0.06.bin`, SHA-256 `e4fc232afabe8a7de2fdc3f7ffa644499538bb5d1fa14e2c275f9b3311ebc31b`
(todas las sumas en `SHA256SUMS`). Cabecera «SEGASONIC COSMO FIGHTER MD PORT v0.06», serie `GM CFMD0001-06`,
región JUE, suma de control 0x31C9 (*Verificado*: recalculada sobre la ROM).

## 1. Auditoría gráfica arcade frente a v0.05.1

Método (*Verificado*): MAME arcade y MAME Mega Drive con las mismas entradas por fotograma de juego
(`sync_capture.lua INFILE=`/`SEEDRNG=`), capturas emparejadas por contador de juego G, y por cada pareja:
- `struct` ≥ 0,8 = mismo estado de juego (si no, la diferencia es de sincronía, no un error de color);
- ΔE medio y proporción de píxeles con ΔE > 10;
- colores «extraños» (del MD sin equivalente arcade) y «perdidos» (del arcade sin equivalente MD).
Tabla por escena: `docs/test/v0.06/auditoria_v0051_por_escena.txt` (herramientas `tools/audit_sync.py`,
`tools/audit_scenes.py`, `tools/audit_sheet.py`).

Defectos reales encontrados (no de sincronía) y su estado:

| # | Defecto (v0.05.1) | Dónde | Causa | v0.06 |
|---|---|---|---|---|
| D1 | Destello de colores de sprite sobre el fondo al cambiar de escena | estación (G1068–1076), nubes del despegue, G300, G9030 | línea de fondo visible pero aún no contada por ScanBG (`BG_USE`=0) | *Verificado* corregido |
| D2 | Franjas negras de 8 px a todo el ancho en la fortaleza (foto 4 de Retroplayingbcn) | fortaleza con la nave mejorada | se perdía una fila del plano A (ver §1.2) | *Verificado* corregido en GPGX |
| D3 | Línea negra en PAL experimental | fortaleza | misma causa que D2 | *Verificado* corregido en GPGX PAL |
| D4 | Amigos de Sonic «en negativo» en la estación final | final con 3 estrellas | 6 paletas para 4 líneas de CRAM | *Verificado* mejorado en parte (§2.2) |
| D5 | Crédito del título demasiado brillante en CRT | título | blanco puro | gris 0xCCC (§7) |

### 1.1 D1: destello en los cambios de escena
Las tablas de la v0.05.1 daban por libre una línea de fondo que se ve en pantalla pero que ScanBG todavía no ha
contado (llega un fotograma tarde tras el cambio de escena), y una paleta de sprite la pisaba.
`tools/mode5/mode5_tables.py` reserva ahora esas líneas, salvo en escenas largas donde solo pasa al final (nubes del
despegue: el plan C la reserva desde T = 248, clave `FDA0DBD1` de la tabla final de 40 trazas).
- Partidas apartadas r15–r18: fotogramas con un fondo visible pintado con colores de sprite **68–90 → 0**.
- Transición a la estación: ΔE medio 7,19 → 5,12; píxeles con ΔE > 10: 8,6 % → 4,4 %. Resto de escenas iguales.
- Coste: error de color ponderado 806 → 867 y fotogramas con fusión visible 35,0 → 35,1 %.
- `STALE_VIS=0` vuelve a generar la tabla de la v0.05.1 byte a byte (método anterior conservado como referencia).

### 1.2 D2/D3: franjas negras (filas del plano perdidas)
*Verificado* en GPGX (semillas aleatorias 33, 54 y 55); no aparece en MAME con las mismas entradas.
- La rutina de scroll del juego (0x396C) guarda el aviso «hay que redibujar una fila» con `move.b d1,12(a5)`,
  y el escritor de filas de la VBlank (0x39C4/0x39D0) lo consume con `bclr`.
- Si hay dos actualizaciones de scroll entre dos ejecuciones del escritor, la segunda borra el aviso de la primera y
  esa fila no se escribe: se ven las estrellas del plano B en una franja de 8 px.
- No pasa en el modo 3 ni sin corte en HBlank porque allí el tiempo de la VBlank es otro. Con el H-int activo pero sin
  escribir nada (prueba `HDIAG=3`) las franjas siguen: es una cuestión de tiempo, no de escrituras en CRAM.
- Corrección: parche 106, `move.b d1,12(a5)` → `or.b d1,12(a5)` (el aviso se acumula). Semillas 33, 54 y 55:
  franjas → 0. PAL experimental con las mismas entradas: la línea negra desaparece (0 franjas).
- Capturas: `ntsc_bandas_antes_despues.png`, `pal_bandas_antes_despues.png`, `bandas_fortaleza_gpgx_semilla33.png`.
- *Hipótesis:* es lo que Retroplayingbcn vio en su foto 4. *Pendiente:* su prueba en consola.

## 2. Color

### 2.1 Por escena (*Verificado* en MAME frente al arcade)
- **Nubes y cielo del despegue:** vuelve el sombreado azul de las nubes (D1). `estacion_despegue_antes_despues.png`.
- **Fortaleza (grises y violetas):** los colores «perdidos» están al nivel del suelo de cuantización a 9 bits
  (512 colores; niveles MAME 0/52/87/116/144/172/206/255). No hay nada que ajustar sin cambiar de paleta MD.
- **Explosiones y disparos:** sin colores extraños fuera de los cambios de escena; sin cambios.
- **Primeros segundos frente a Robotnik y robot final:** siguen fusiones porque hay más paletas que líneas (estrellas
  aún visibles al principio). Igual que en la v0.05.1; ninguna asignación mejor sin corte adicional.
- **Cinemáticas de Sonic:** ΔE medio 5,4 (dentro de la nave), 3,2 (rescate), 4,5 (planeta).

### 2.2 Amigos de Sonic en la estación final (D4)
Escena de «SONIC STATION 07» con los siete amigos en las ventanas.
- Hay **6 paletas en pantalla** para 4 líneas de CRAM: dos de fondo (casco y ventanas), la nave, Sonic y dos de amigos.
  Dos paletas tienen que compartir línea sí o sí. La v0.05.1 ponía un grupo de amigos sobre la paleta del casco y el
  otro sobre la de Sonic: de ahí el «negativo».
- v0.06 añade un **corte ajustado** solo para esta escena (registro de la tabla con el byte 11 = `0x80 | u*2`):
  - la línea 3 lleva por encima de la fila 104 la paleta del primer grupo de amigos (el segundo grupo usa la misma);
  - por debajo, la de Sonic;
  - se aplica solo si, en ese fotograma, Sonic empieza al menos 4 filas por debajo del último amigo
    (`TIGHT_GAP=4`; los cortes normales piden 8–12). Si no, se usa el plan anterior.
- Resultado (*Verificado*, MAME y GPGX, partida sin moverse que llega a este final): **5 de 7 amigos con su color**
  (gallina, pájaro azul, foca, conejo, pingüino) y Sonic correcto. El oso y el zorro siguen con colores aproximados
  porque comparten paleta con el primer grupo. Probé lo contrario (el segundo grupo como dueño) y quedaban mal cinco.
  Capturas: `amigos_estacion_arcade_v0051_v006.png` (arcade | v0.05.1 | v0.06), `amigos_estacion_gpgx_v006.png`,
  `amigos_estacion_alternativa_descartada.png`.
- **Límite:** en la partida de BlastEm la nave de Sonic se detuvo más arriba, pisando las filas de los amigos, y se
  vio el plan anterior (amigos en «negativo»). Cuando la nave tapa la fila de los amigos no hay corte posible.
  *Pendiente:* saber dónde se para la nave en consola real.
- Coste: un H-int más en esta escena (variante B). Con la variante A (sin HBlank) la escena queda como en la v0.05.1.

## 3. Plan C «determinista»
- El plan C sigue decidiéndose por `BG_AGE` (fotogramas de juego desde que cambió el estado del fondo). Es determinista:
  cuenta fotogramas de juego, no VBlanks, así que no depende del lag.
- La condición nueva (reserva de líneas vistas pero no contadas) usa la **cobertura real de los planos**, medida fuera de
  la consola en las trazas de MAME (`VIS`), por escena (clave de paletas) y por edad del fondo.
- Calcular la cobertura en la consola cada fotograma costaría lag con el HBlank ya al límite. No se hizo.
- Método anterior conservado: `STALE_VIS=0` reproduce la tabla v0.05.1 exacta. El nuevo es mejor en las partidas
  apartadas (68–90 → 0 fotogramas con fondo pisado) con casi el mismo error de color.

## 4. Línea rojiza (consola real)
No se declara corregida: no se ve en ningún emulador. Para aislarla en consola hay cuatro ROM con las mismas tablas:

| Variante | ROM | Qué hace |
|---|---|---|
| A | `_mode5_sin_hblank.bin` | modo 5 sin ningún corte en HBlank (`M5_SPLIT=0`) |
| B | `CosmoFighter_MD_v0.06.bin` | la principal (corte en HBlank, 4 colores por HBlank) |
| C | `_diag_C_solo_cambios.bin` | el H-int escribe solo los colores que cambian (2 por HBlank) |
| D | `_diag_D_marca_linea.bin` | pinta de magenta (pantalla apagada) las líneas donde escribe el H-int |

Lectura: si la línea sale con B y no con A, es el corte; si C la reduce, es la cantidad de escrituras; D enseña dónde
cae el corte para compararlo con la línea de las fotos. Instrucciones en `docs/HARDWARE_TEST_GUIDE.md`.
*Hipótesis:* las franjas de D2 se perdían por tiempo de VBlank; si la línea rojiza era una fila perdida en una escena
con fondo rojo, podría haber desaparecido. *Pendiente* de prueba física.

## 5. Sonido
Sin cambios (*Verificado*: `git diff` desde la v0.05.1 no toca el driver Z80, la cola YM, el BUSREQ ni el ducking).
PCM 8000 Hz, `DUCK_TL=8`; variantes `_sin_atenuacion` y `_maxfidelity_16k` recompiladas.

## 6. PAL experimental
Misma causa que D2: corregida la línea negra de la fortaleza en GPGX PAL. Sigue siendo experimental y no pasa a
principal hasta probarla en una consola europea.

## 7. Cabecera, arranque, reset, pausa
- Cabecera y suma de control: *Verificado* (arriba).
- Crédito del título: el color de texto se elige ahora como gris neutro de brillo 12–18 de la paleta (0xCCC) en vez del
  blanco. La fuente CRT en negrita no cambia. `credito_antes_despues.png`.
- Arranque en frío: las tres plataformas arrancan y juegan la partida completa.
- Reset a mitad de partida (GPGX, `--reset-at 1500`): el juego vuelve al título y la segunda partida repite la primera
  (lag después de la moneda 7 → 17 igual, el RMS del audio por segundo coincide). *Verificado.*
- Pausa (GPGX, START dos veces en la cinemática inicial y dos en el paso a la estación): imagen congelada, audio a 0
  y vuelta normal al reanudar. *Verificado.* *Pendiente:* pausa justo durante una voz en consola.

## 8. Regresión (ROM final)
| Prueba | v0.05.1 | v0.06 |
|---|---|---|
| GPGX lag tras la moneda, fijo / aleatorio 21–24 | 78 / 119 / 128 / 115 / 130 | 77 / 120 / 127 / 110 / 130 |
| GPGX sin disparo (lag, cortes perdidos) | 61, 15 | 61, 14 |
| GPGX sin moverse | 49, 3 | 49, 3 |
| GPGX disparo continuo | 50, 4 | 50, 4 |
| GPGX modo 5 sin HBlank (variante A) | — | 65 / 80 / 106 / 99 / 110 |
| MAME lag (fijo, sin moverse, aleatorio 5, 9) | 48–50 | 49, 51, 50, 54 |
| MAME RAM tap (aleatorio 5, 9, sin moverse) | 0 inesperadas | **0 escrituras inesperadas** |
| Fallos de tabla `m5miss` | 0–2 | 0 |
| Cola YM perdida `ymqlost` | 8 | 8 |
| Partidas apartadas: aciertos de tabla | 99,99–100 % | 99,99–100 % |
| BlastEm | no repetido | partida completa hasta el final |

Todas las partidas llegan al final (G ≈ 9870).

## 9. Entregables
`CosmoFighter_MD_v0.06.zip`: ROM principal y variantes (`_mode4`, `_stable_mode3`, `_maxfidelity_16k`,
`_pal_experimental`, `_sin_atenuacion`, `_mode5_sin_hblank`, `_diag_C_solo_cambios`, `_diag_D_marca_linea`),
los dos IPS (el de solo código + `tools/add_voices.py` da la ROM principal byte a byte: *Verificado*), código fuente,
`SHA256SUMS`, `CHANGELOG.md`, `KNOWN_ISSUES.md`, este informe, comparativas en `docs/test/v0.06/` y el vídeo
`comparativa_arcade_v0051_v006.mp4` (arcade | v0.05.1 | v0.06, mismas entradas, sincronizado por G).
