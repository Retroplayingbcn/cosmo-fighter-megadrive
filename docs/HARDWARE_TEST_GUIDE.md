# Guía de prueba en Mega Drive real — v0.05 / v0.05.1 / v0.06

## v0.07: qué mirar (15 min)
1. **Principal, partida completa.** En la estación final: ¿los 7 amigos salen con su color? ¿Hay puntos de color en el borde
   izquierdo, justo debajo de ellos? Una foto de esa escena basta.
2. **Fluidez.** Fortaleza y robot final, con la v0.06 y la v0.07 seguidas. ¿Se nota menos parón?
3. **Línea rojiza.** Mismo punto (Robotnik y nubes) con `_mode5_sin_hblank` (A), la principal (B), `_diag_C_solo_cambios` (C)
   y `_diag_D_marca_linea` (D). Apunta en cuáles sale, si parpadea y si coincide con la banda magenta de D.
4. **Sonido.** No ha cambiado; avisa si oyes algo distinto a la v0.06.


## v0.06: qué mirar (ROM `CosmoFighter_MD_v0.06.bin`)

| Qué | Dónde | Qué anotar |
|---|---|---|
| Franjas negras | Fortaleza, con la nave mejorada (foto 4 de la v0.05.1) | Si vuelven a salir; foto si salen |
| Amigos de Sonic | Estación final «SONIC STATION 07» (final con estrellas) | Cuántos salen con su color; foto con la nave de Sonic entera |
| Crédito del título | Título | Si el gris 0xCCC ya no deslumbra |
| Cambio de escena a la estación y nubes del despegue | Primeros 20 s tras la moneda | Si hay destellos de color de un fotograma |
| Pausa durante una voz | Pulsar START mientras habla un personaje | Si la voz y la música vuelven bien al reanudar |
| Reset | Botón de reset en mitad de la partida | Si vuelve al título con sonido |

### Línea rojiza: cuatro ROM, misma escena
Jugar con cada una hasta Robotnik y las nubes (donde salió en las fotos) y anotar si la línea aparece:
1. **A** `CosmoFighter_MD_v0.06_mode5_sin_hblank.bin`: sin cortes en HBlank. Si aquí no sale, la causa es el corte.
2. **B** `CosmoFighter_MD_v0.06.bin`: la principal.
3. **C** `CosmoFighter_MD_v0.06_diag_C_solo_cambios.bin`: el corte escribe solo los colores que cambian. Si la línea
   es más corta o más tenue, depende del número de escrituras.
4. **D** `CosmoFighter_MD_v0.06_diag_D_marca_linea.bin`: las líneas donde escribe el corte salen en magenta. Foto con
   la línea rojiza y la banda magenta a la vez: si coinciden en altura, es el corte.
Nota: con A los colores de algunas escenas son peores (es normal, no tiene corte).


## v0.05.1: qué mirar (ROM `CosmoFighter_MD_v0.05.1.bin`)

| Qué | Dónde | Qué anotar |
|---|---|---|
| Crédito del título | Pantalla de título (demo sin moneda) | Si «Port by Retroplayingbcn» se lee bien en el CRT; foto de cerca |
| Nave entre las nubes | Despegue, unos 20–25 s después de meter la moneda | La nave debe verse roja/blanca, no como silueta azul; foto |
| Disparos frente a Robotnik (cúpula) | Desde unos 8 s después de que aparezca la fortaleza | Disparos naranjas, no anillos azules; si fallan, ¿en qué momento? |
| Música con voces | Toda la partida | Si la música se oye bien bajo las voces (ahora baja 4,7 dB en vez de 8,4 dB) |
| Línea horizontal fina rojiza | Robotnik, nubes | Si sigue; si se mueve o parpadea; y si sale también con `_stable_mode3` (sin HBlank) |
| «Pájaros del final» | — | A qué escena se refería (¿la nave en silueta entre nubes?) |

Las variantes `_mode4` y `_stable_mode3` no llevan el arreglo de colores (son del modo dinámico).


Nada de lo que sigue se ha ejecutado en una consola real por nuestra parte. Todo está probado
solo en emuladores (Genesis Plus GX, MAME, BlastEm). Esta guía sirve para que la prueba física
dé datos concretos que se puedan comparar con los de los emuladores.

## Qué hace falta

- Una Mega Drive o Genesis (anotar el modelo: MD1 con o sin TMSS, MD2, Nomad, clónico…) y su región (NTSC/PAL).
- Un cartucho flash o un EverDrive. Anotar el modelo y la versión de firmware.
- Mando de 3 botones y, si es posible, también uno de 6 botones.
- Para el audio: grabar la salida (auriculares o AV) con un móvil o una tarjeta de sonido. Con eso se pueden medir el tono y el volumen.

## 1. ROM de diagnóstico (`CosmoFighter_MD_diag_v0.05.bin`)

La ROM no contiene datos del juego. Usa el mismo reproductor Z80 de voces que el port (con y sin la cola YM de la v0.05)
y el mismo método de cambio de paleta en HBlank. ARRIBA/ABAJO + A elige la prueba, B vuelve al menú y, en el menú,
IZQ/DER cambia la frecuencia del tono (8000, 11025, 12000 o 16000 Hz). Las pruebas 2 a 5 usan la frecuencia elegida;
para comparar con la v0.04, hacerlas a 8000 Hz.

En la parte inferior aparecen siempre los dos mandos (3B/6B y botones pulsados), la región, el registro de versión y una
línea de contadores que **sobreviven al botón RESET** (se borran solo al apagar):
`FRIO` arranques en frío, `RESET` pulsaciones de RESET, `TEST` pruebas lanzadas, `VRAM` errores de VRAM acumulados,
`HB` grupos de HBlank que terminaron fuera de HBlank.

| Prueba | Qué hacer | Qué anotar | GPGX NTSC (referencia) | GPGX PAL |
|---|---|---|---|---|
| 1 VOZ (TONO) | Lanzarla con cada frecuencia (IZQ/DER en el menú). Cada tono dura 5 s | FRECUENCIA y FOTOGRAMAS de cada una; si se oye cortado | 7976 / 10992 / 11964 / 15952 Hz (301 fotogramas) | 7968 / 11025 / 12000 / 16000 Hz |
| 2 VOZ + DMA SIN PROTECCIÓN | Igual. Cada fotograma copia 4 KiB por DMA a la VRAM mientras el Z80 lee la ROM | ERRORES VRAM, cuelgues, FRECUENCIA | 7976 Hz, 0 errores | 8000 Hz, 0 errores |
| 3 VOZ + DMA PROTEGIDA + 64 YM | El Z80 se detiene en cada DMA y hay 64 escrituras YM con BUSREQ por fotograma (peor caso a propósito, como en la v0.04) | FRECUENCIA | 6522 Hz | 6773 Hz |
| 4 VOZ + DMA + MÚSICA COLA Z80 | Carga parecida a la del juego: 10 escrituras YM por fotograma que el 68000 deja en la cola del Z80 con un solo BUSREQ (método de la v0.05) | FRECUENCIA | 7102 Hz | 7242 Hz |
| 5 VOZ + DMA + MÚSICA BUSREQ | Las mismas 10 escrituras, pero una a una con BUSREQ cada vez (método de la v0.04.2) | FRECUENCIA | 7123 Hz | 7269 Hz |
| 6 HBLANK CRAM (GRUPOS 1-8) | IZQ/DER cambia el tamaño del grupo de 1 a 8 colores; ARR/ABA mueve la línea | Para cada tamaño: puntos de color (CRAM dots), escalera de líneas, y el contador de grupos fuera de HBlank. Foto de cada uno | GPGX marca todos los grupos como fuera (ver nota) | igual |
| 7 VDP (VRAM CRAM VSRAM DMA FIFO) | Lanzarla una vez | OK/FALLO de cada línea, la línea FIFO y el ESTADO VDP | todo OK; FIFO llena no detectada | igual |

Qué se busca con cada prueba:
- **Prueba 1** comprueba que el reproductor mantiene el tono a las cuatro frecuencias en la consola real. La resolución es de ±0,5 fotogramas (±0,17 %); una grabación del audio da un valor más fino (tono de 440 Hz × frecuencia real / frecuencia nominal).
- **Pruebas 4 y 5** son la comparación clave de la v0.05. En la v0.04 Retroplayingbcn midió que cada escritura YM con BUSREQ cuesta unos 65 µs en la consola (prueba 3: 5365 Hz frente a 7617 Hz en GPGX). Si en la consola real la prueba 4 da una frecuencia claramente más alta que la 5, la cola YM reduce de verdad las interrupciones del Z80. En GPGX las dos salen casi iguales (7102 y 7123 Hz), así que el emulador no sirve para decidirlo. **Pendiente de la consola real.**
- **Prueba 3** ahora espera al YM (bit de ocupado) antes y después de cada escritura, como el port desde la v0.04.2, así que en GPGX da menos que en la v0.04 (6522 Hz frente a 7617 Hz). Para comparar con la foto de la v0.04 hay que usar la ROM de diagnóstico v0.04.
- **Prueba 6.** El contador comprueba el bit de HBlank del registro de estado después de cada grupo. En GPGX ningún grupo, ni siquiera el de 1 color, termina con el bit activo, y la imagen no muestra artefactos: el emulador no sirve para fijar el límite. En la consola real interesan la foto de cada tamaño y el contador. Con esto se decide si el modo 5 puede usar grupos de más de 4 colores (no se aumentará el grupo sin este dato).
- **Prueba 7.** La línea FIFO llena la cola del VDP en pantalla activa y comprueba que los 8 datos llegan bien y si el VDP indica "FIFO llena". GPGX no llega a indicarla.
- **RESET:** pulsar RESET una vez en mitad de cualquier prueba. Después, `RESET` debe valer 1 más y `FRIO` no debe cambiar. Apagar y encender: `FRIO` sube y el resto vuelve a 0. Si tras RESET todo vuelve a 0, la consola o el cartucho borran la RAM al reiniciar (anotar el modelo).
- Si una prueba de voz no termina en unos 10 s, o la pantalla se queda congelada, anotar la prueba y la frecuencia: en la versión de desarrollo la prueba 3 se colgaba (la VBlank llegaba tarde y la DMA caía en pantalla activa) y está corregida, pero no se ha probado en una consola.

## 2. Juego (`CosmoFighter_MD_v0.05.bin` y variantes)

Primero el sonido, que es lo que bloquea todo lo demás.

1. **Sonido:**
   - partida con `CosmoFighter_MD_v0.05.bin`: música y efectos limpios y a volumen normal, como en la v0.02, también mientras suena una voz; voces completas;
   - repetir con `CosmoFighter_MD_v0.05_sin_atenuacion.bin`. Si solo esta suena limpia, el problema es la atenuación de la música durante las voces.
2. **Arranque:** en frío (encender) y en caliente (RESET durante la demo y durante la partida). Anotar pantallas negras o cuelgues.
3. **Mandos:** partida con mando de 3 botones y parte con uno de 6 (debe comportarse como uno de 3).
4. **Pausa:** durante la partida, START pausa y reanuda; la música se calla y vuelve. En el título y la demo, START mete crédito y empieza.
5. **Título:** debe verse «Port by Retroplayingbcn» abajo, sin restos al empezar la partida.
6. **Paleta:** cambios de color a media pantalla (escenas con Sonic, Eggman y la nave). Anotar puntos de color en la línea del cambio o en el borde izquierdo y fotogramas con colores equivocados.
   Comparar con `_mode4.bin` (más cortes en HBlank) y con `_stable_mode3.bin` (ninguno). Si la principal muestra artefactos y la estable no, el problema es el cambio en HBlank.
7. **Fin de la partida:** la partida termina sola tras unos 2 min 45 s y vuelve a la demo. **Es el comportamiento del arcade**: no hay vidas ni game over (`docs/GAMEPLAY_REVERSE_ENGINEERING.md`).
8. **Máxima fidelidad** (`_maxfidelity_16k.bin`, 4 MiB): si el cartucho o EverDrive la carga, y si las voces suenan menos ásperas.
9. **Consola PAL:** `_pal_experimental.bin` debe ir a la misma velocidad que en NTSC (partida de unos 2 min 44 s). La ROM normal va al 83 %. Anotar tirones o líneas negras.

## Qué enviar

Fotos o un vídeo de la pantalla de cada prueba de la ROM de diagnóstico, el modelo de consola y de cartucho,
y una lista breve de lo observado en el juego (punto 2). Con eso se puede pasar cada punto de «Pendiente» a «Verificado».
