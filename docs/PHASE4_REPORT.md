# Informe Fase 4 — SegaSonic Cosmo Fighter MD v0.04 (optimización y fidelidad arcade)

ROM: `build/CosmoFighter_MD_v0.04.bin`, SHA-256 `39602b7a429cc1cc048bebc7f471911fa3cc0a8cde35360a35e3670fddaf7e65`.
La compilación limpia (`make clean && make`) da exactamente la ROM probada. Checksum 0x9BC0, 104 parches.
Se parte de la v0.03 sin reiniciar nada: el código 68000 arcade sigue intacto, las voces son las del uPD7759 y se mantienen
los colores de la v0.03.

Clasificación: **Verificado** (medido; los datos están en `docs/test/v0.04/`), **Hipótesis**, **Pendiente**.
Ningún resultado de este informe procede de una consola real. «Verificado» significa siempre verificado en el emulador que se indica.

Entorno: Genesis Plus GX (libretro), MAME 0.264 y BlastEm 0.6.3, con los arneses de la fase 3. Métodos nuevos:
- `tools/gpgx/batch.py`: lag tras la moneda con entradas fijas y 4 semillas aleatorias (2–5).
- `tools/voice_quality.py`: calidad de las voces sobre el audio del emulador, con la música FM silenciada (build de prueba `EXPERIMENT=6`).
- `tools/duckbal.py`: relación voz/música separando las dos señales. Usa una build de prueba sin música (`EXPERIMENT=6`) y otra con el DAC mudo (`EXPERIMENT=7`).
- `tools/gpgx/run_diag.py`: recorre la ROM de diagnóstico.

**Aviso sobre la medida de lag.** Dos builds con la misma lógica y solo el código desplazado dan entre 51 y 61 VBlanks de lag con las entradas fijas: la partida diverge.
Por eso las diferencias de menos de unos 10 VBlanks en una sola partida no son significativas, y abajo se usan 5 partidas por build.

---

## 1. HBlank y coste del modo 4

**Perfil (Verificado, MAME, marcas `PROF_MARK`).** Ciclos de 68000 por llamada:

| Rutina | Ciclos |
|---|---|
| AllocPalettes | ~25.000 de media, con picos de 79.000; la matriz de distancias son 21.000 |
| ScanBG | 8.200 por fotograma |
| ObjOut | 736 por objeto en modo 3 y 878 en modo 4 |
| HInt | 2.500 por fotograma con franja |
| VBlank arcade | ~20.000 |

Prueba de exclusión en GPGX: el sobrecoste del modo 4 viene sobre todo del seguimiento de bordes Y en `ObjOut`, que suma unos 35 VBlanks de lag por partida. La interrupción H en sí cuesta poco.

**Cambios (v0.04):**
- Distancias de color con dos tablas de 64 KiB (`|dR|+|dG|` y `|dB|`, en 0x1E0000 y 0x1F0000).
- Caché de distancias por pareja de líneas (`DCACHE`), invalidada por línea (`LineSums`). Se comprobó que da 0 discrepancias con el cálculo completo (`DISTCHECK`).
- Filtro de claves (`KEY_FILTER`): un cambio que no fusiona nada se acepta sin reasignar, y uno que sí fusiona espera `KEY_HOLD` fotogramas.
- Histéresis de separación (`SEP_HOLD`).
- Bordes Y solo si hay presión, es decir, más paletas que líneas, y en fotogramas alternos (`Y_EVERY=2`).
- Escrituras de la paleta de arriba desenrolladas.

**Resultados (Verificado, GPGX, mismo método que la fase 3).** Lag tras la moneda al final de la partida:

| Build | fija | aleat. 2 | aleat. 3 | aleat. 4 | aleat. 5 | media aleat. |
|---|---|---|---|---|---|---|
| v0.03 modo 4 | 66 | 136 | 125 | 104 | 145 | 128 |
| v0.03 modo 3 | 40 | 85 | 83 | 72 | 79 | 80 |
| **v0.04 modo 4** | 67 | 98 | 115 | 90 | 109 | **103** |
| v0.04 modo 3 | 44 | 65 | 63 | 58 | 46 | 58 |

En MAME, con entradas fijas y lag a G=9600: arcade 22, v0.02 113, v0.03 55, v0.04 50 (tabla completa en `docs/test/v0.04/lag_mame.md`).

- **Verificado:** el modo 4 baja un 20 % de media con entradas aleatorias. El modo 3 también mejora.
- **No conseguido:** el modo 4 sigue lejos del modo 3 (103 frente a 58 con entradas aleatorias), así que el objetivo «calidad del modo 4 con coste cercano al modo 3» queda **Pendiente**.
- **Grupos por HBlank (`HGROUP` 4/5/6/8):** probados en GPGX. Con 8 colores el lag fue 63/106/108 (fija/aleat. 2/aleat. 3), sin mejora clara, y GPGX ya marca casi todos los grupos de 4 como fuera de HBlank (contador `HB_OVR`). Se mantiene 4, como en la v0.03, hasta medir en consola con la ROM de diagnóstico.
- **Secuencia de interrupciones H programada (una por línea en lugar de esperas):** descartada por diseño.
  Necesitaría una comprobación de seguridad del VDP en cada línea, y el prólogo de la interrupción (≈44 ciclos de latencia más el guardado de registros) no deja tiempo para escribir en el mismo HBlank (unos 141 ciclos desde la interrupción hasta el fin del blank, según la documentación del foro gendev). *Hipótesis* basada en esos tiempos, sin prueba en consola.
- **Fotogramas con paleta equivocada:** sin cambio. Fotogramas con franja perdidos en GPGX: v0.03 14/3459 y v0.04 13/3499 con entradas fijas. **Pendiente.**
- **Escribir solo los colores que cambian:** **Pendiente.**
- **Calidad de color (MAME, partida completa):**
  - Píxeles con color ajeno: 0,35 % frente a 0,30 % en la v0.03. La diferencia viene de la divergencia de la partida: en el fotograma 7 la v0.04 ya muestra la cápsula de Eggman y el arcade todavía no.
  - Error medio: 21,41 frente a 21,63, algo mejor.

## 2. Modo 5 híbrido — **Pendiente**

Solo se probó una variante barata: el modo 4 con penalización por franja (`SPLIT_PEN` de 500 a 8000), para usar el HBlank solo cuando es imprescindible.
Resultado (Verificado, GPGX): lag de ~55/119/109, sin mejora respecto al modo 4. Por eso no se entrega.
El modo 5 completo sigue sin hacer: reindexado de tiles, paletas por escena y prioridad por personaje.

## 3. Voces

**Frecuencia original (Verificado):** las 32 muestras de epr-17176 usan el divisor 20, así que la frecuencia nativa es de 8000 Hz.

**Reproductor Z80 nuevo (Verificado en GPGX).**
- El reproductor de la v0.03 marcaba el ritmo leyendo el contador V del VDP. Una versión intermedia que lo leía en bucle cerrado dio peor resultado (SNR 7,0 dB).
- La v0.04 cuenta ciclos: cada muestra dura 168 + 13·DLY T-states, más 12 cuando el acumulador FRAC se desborda.
  El 68000 escribe DLY y FRAC al arrancar según la región (NTSC 3,579545 MHz: DLY 21, FRAC 73; PAL 3,546895 MHz: DLY 20, FRAC 255).
- Sin música FM (`EXPERIMENT=6`, PSG mudo):

| Build | voces | correlación | SNR 0–3,8 kHz (dB) | imágenes 4,2–16 kHz (dB) | duración |
|---|---|---|---|---|---|
| v0.03 | 8 | 0,896 | 10,0 | −13,8 | +0,71 % |
| v0.04, 8000 Hz con retención | 9 | 0,921 | 13,1 | −13,3 | +0,11 % |
| **v0.04, 8000 Hz sinc (por defecto)** | 9 | 0,945 | **16,3** | −13,4 | +0,11 % |
| 11025 Hz sinc (4 MiB) | 8 | 0,966 | 15,5 | −17,8 | +0,12 % |
| 12000 Hz sinc (4 MiB) | 9 | 0,964 | 15,8 | −18,3 | +0,13 % |
| 16000 Hz sinc (4 MiB) | 9 | 0,965 | 14,7 | **−22,6** | +0,11 % |

- **Con música** (Verificado, GPGX, partida a G=5400): la duración de las voces es +0,40 % en la v0.04, frente a +0,71 % en la v0.03 sin música.
  El exceso se debe a las pausas del Z80 durante los BUSREQ de las escrituras YM: se midieron 9,3 escrituras por fotograma.
- **En PAL** (GPGX) la duración es −0,00 %.
- **Subir la frecuencia no mejora la banda de voz**, como es lógico, porque el original no tiene nada por encima de 4 kHz.
  Lo que hace es bajar las imágenes del DAC, el «zumbido» áspero por encima de 4 kHz, hasta 9 dB a 16 kHz. Coste:
  - ROM: el PCM pasa de 630.765 bytes a 1.261.530, lo que obliga a un cartucho de 4 MiB;
  - bus: el doble de lecturas del Z80 en el bus del 68000.
- **Decisión:** la ROM principal sigue a 8000 Hz en 2 MiB, el formato original sin remuestrear. La variante «máxima fidelidad» va a 16000 Hz en 4 MiB.
  Que la reducción de imágenes se oiga en una consola real es una *Hipótesis*, porque la salida analógica de cada modelo filtra distinto.
- **YM2612 frente a YM3438 (Verificado, núcleo Nuked de GPGX):**
  - la SNR de la voz es 16,3 dB en YM2612 y 17,7 dB en YM3438;
  - es la distorsión de escalera del DAC del YM2612;
  - el reproductor no puede evitarla.
- **ROM de 3 MiB:** no hace falta, porque 8000 Hz caben en 2 MiB y 11025 Hz o más necesitan más de 3 MiB.
  Un cartucho de 4 MiB sin mapper funciona en GPGX: la variante de 16 kHz completa la partida. En consola real y EverDrive queda **Pendiente**.
- **Arbitraje de bus (cambio para hardware real, ver punto 8):**
  - todas las tomas del bus del Z80 se hacen con las interrupciones enmascaradas (macros `ZGRAB`/`ZFREE`);
  - el Z80 queda fuera del bus durante la DMA del juego.

## 4. Ducking (bajada de la música durante las voces)

Solo se atenúan los **portadores** de cada canal FM según su algoritmo. Los moduladores no se tocan, así que el timbre no cambia.

Funcionamiento:
- la capa guarda una sombra de los registros TL (0x40–0x4F) y del algoritmo (0xB0–0xB2) de las dos partes del YM, con una máscara de portadores por algoritmo;
- la rampa se aplica en VBlank: `DUCK_RATE` = 2 pasos de 0,75 dB por fotograma, tanto al bajar como al subir;
- al terminar la voz se restauran los valores del juego.

PSG sin tocar: no hizo falta.

Resultado (Verificado, GPGX, 8–9 voces con música; `tools/duckbal.py`):

| `DUCK_TL` (nominal) | atenuación medida de la música | voz/música (dB, mediana) | peor voz |
|---|---|---|---|
| 0 (v0.03) | 0,0 dB | −0,9 | −3,9 |
| 4 (3 dB) | 2,6 dB | +1,6 | −1,2 |
| 8 (6 dB) | 5,1 dB | +3,9 | +1,3 |
| 12 (9 dB) | 7,3 dB | +6,1 | +3,5 |
| **16 (12 dB, por defecto)** | **9,2 dB** | **+7,6** | +5,6 |
| 20 (15 dB) | 11,2 dB | +9,8 | +7,4 |

- La atenuación medida es menor que la nominal porque el PSG y los moduladores no bajan.
- *Hipótesis:* el arcade está en torno a +9/+10 dB.
  Esa cifra sale de ajustar la muestra original sobre el audio de MAME (`tools/voicebal.py`). El método no es el mismo, así que la comparación es aproximada.
- Se elige 16 como compromiso: la música sigue oyéndose.
- Chasquidos: los pasos de 1,5 dB por fotograma no deberían oírse como clics, pero escucharlo en consola queda **Pendiente**.
- Coste: unos 30 ciclos por escritura YM en el camino rápido. En el lag queda por debajo del ruido de la medida (ver aviso).

## 5. Canal FM 6 — **Pendiente**

Sin cambios desde la v0.03: el DAC ocupa el canal 6 mientras suena una voz, y en la partida de prueba de la fase 3 se perdieron 84 de 399 notas.

- **Redistribuir a otro canal:** exige que haya un canal libre, y la música usa los 6. Habría que reescribir el reparto del driver de sonido arcade.
- **Mezcla por software de la nota en el DAC:** no es viable con el YM2612. Sería una síntesis FM completa en el Z80.

## 6. Velocidad PAL — **Pendiente** (solo medido)

Verificado en GPGX en modo PAL:
- el juego funciona;
- las voces mantienen su duración en segundos gracias a las constantes PAL del reproductor;
- el juego va al 83 % de velocidad.

El acumulador 60/50 no está hecho. Ejecutar 6 actualizaciones del juego cada 5 VBlanks significa dos actualizaciones completas en algunos fotogramas, y el coste del juego (hoy ya con lag a 60 Hz) no lo permite sin más medidas. Se dejará como variante experimental.

## 7. Ingeniería inversa del juego — **Pendiente** (salvo los controles)

- **Controles (Verificado, revisión del código y BlastEm con mando de 6 botones emulado):**
  - `ReadInputs` hace un solo ciclo TH 1→0→1 por fotograma, así que un mando de 6 botones nunca entra en el modo extendido y se lee como uno de 3;
  - BlastEm (configurado con mandos de 6 botones) completa la partida;
  - asignación: A dispara, B y C son los botones del arcade, START añade moneda e inicia.
- **Vidas, daño, continuaciones, rutas, puntuación, dificultad y DIP:** sin investigar en esta fase. Los DIP siguen fijos en OFF.

## 8. Hardware real (prioridad absoluta)

Revisión del código por puntos:

| Punto | Estado |
|---|---|
| TMSS | Escribe «SEGA» en 0xA14000 si la versión es distinta de 0, y la cabecera lleva «SEGA MEGA DRIVE». *Verificado en código* |
| Arranque en frío y en caliente | *Verificado en GPGX:* un RESET en caliente a mitad de partida (fotograma 1500) reinicia el juego, y las voces vuelven a sonar. En consola, **Pendiente** |
| VDP, CRAM y DMA | El juego usa DMA 68000→VDP en 0x3320 y 0x33C6, y relleno en 0x344E. *Verificado por desensamblado* |
| **Z80 leyendo la ROM durante una DMA** | Hay informes de programadores que hablan de corrupción o cuelgues en algunos modelos, y otros que lo niegan (*Hipótesis*). **v0.04:** las dos instrucciones que lanzan la DMA del juego (0x3370 y 0x3422) pasan a `DMA_Kick`, que detiene el Z80 mientras dura la DMA solo si está sonando una voz. La ROM de diagnóstico mide los dos casos |
| BUSREQ y RESET del Z80 | Ahora todas las tomas del bus se hacen con las interrupciones enmascaradas. Antes, una VBlank que llegara en medio de `UPD_Write` podía devolver el bus al Z80 antes de tiempo (*Hipótesis* de fallo, corregido por diseño) |
| Interrupciones H/V | Las mismas que en la v0.03 |
| Espejos y registros no documentados | Registro 11 bit 7 (0x8B80) escrito por el juego, como ya se anotó en la v0.03. *Hipótesis:* inocuo |
| Mandos de 3 y 6 botones | Ver el punto 7 |
| EverDrive | **Pendiente** |
| Dependencias de MAME | Ninguna conocida: el arnés de pruebas no forma parte de la ROM. El reproductor ya no depende del contador V |

**ROM de diagnóstico (`CosmoFighter_MD_diag_v0.04.bin`, 512 KiB, sin datos del juego).** Verificado en GPGX NTSC y PAL:

| Prueba | Resultado en GPGX |
|---|---|
| 1. Tono de 10 s | 7982,68 Hz contando fotogramas (±0,17 %); 7996 Hz medidos en el audio |
| 2. DMA sin protección | 0 errores de VRAM |
| 3. DMA protegida + 64 escrituras YM por fotograma | 7617 Hz en NTSC. Es el peor caso a propósito: las escrituras y la DMA detienen el Z80 |
| 4. HBlank CRAM | Grupos 4/5/6/8 seleccionables; GPGX cuenta todos los grupos como fuera de HBlank |
| 5. VDP | VRAM, CRAM, VSRAM, relleno DMA, copia DMA y contador V, todo OK |

Mandos: un mando de 6 botones se detecta como «6B».
Cómo usarla en consola: `docs/HARDWARE_TEST_GUIDE.md`.

## 9. Regresión

- **GPGX:** 5 partidas por build (tabla del punto 1) y PAL. La variante de 16 kHz y 4 MiB completa la partida con entradas fijas.
- **MAME:** partida completa sin cuelgues, con `lagc` 50 a G=9600. Fotogramas con franja: arms 3761, ok 3755, perdidos 0.
- **BlastEm:** partida completa con capturas cada 5 s (`docs/test/v0.04/blastem/`). Se ven las estrellas amarillas en el rescate.
- **Fugas o escrituras fuera de rango en RAM:** la RAM de la capa crece a 0xFF0580–0xFF0FFF, que está dentro de la zona que el juego nunca escribe (0xFF0000–0xFF7FFF, tap de la fase 2). El tap de RAM de partida completa no se repitió en esta fase: **Pendiente**.

## 10. Entregables

Ver `README.md` y `SHA256SUMS`. Lo que no se ha podido hacer o medir está en `KNOWN_ISSUES.md`.
