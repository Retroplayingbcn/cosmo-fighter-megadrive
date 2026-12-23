# Informe Fase 5 — SegaSonic Cosmo Fighter MD v0.05

ROM principal: `CosmoFighter_MD_v0.05.bin`, SHA-256 `b0881d938ff0b8d69f4307c406e4652551f3cace4774f9a261c6dc9f9975ae2b` (2 MiB, modo 5).
Todas las ROM se generan con `tools/build_release.sh` y la compilación limpia da exactamente las ROM probadas.
Se parte de la v0.04 sin reiniciar nada. El código 68000 arcade sigue intacto, salvo un parche nuevo (0x3E12, espera de fotograma) que se justifica en el punto 7.

Clasificación: **Verificado** (medido; los datos están en `docs/test/v0.05/`), **Hipótesis**, **Pendiente**.
**Nada de este informe procede de una consola real.** «Verificado» significa siempre verificado en el emulador que se indica.
Las ROM de prueba de sonido A/B/C (v0.04.2), la v0.05-dev1 y la ROM de diagnóstico v0.05 están pendientes de los resultados de Retroplayingbcn.

## Resumen

| Prioridad | Estado | Resultado principal |
|---|---|---|
| Sonido en consola real (bloqueante) | **Pendiente de la consola** | Cola YM en el Z80 (v0.05-dev1) y ROM sin atenuación para aislar la distorsión |
| P1 Modo 5 híbrido | Hecho y medido | Mismo lag y algo menos de HBlank que el modo 4; color algo peor. No es superior en todo |
| P2 Artefactos de HBlank | Parcial | Menos fotogramas con franja; la medida de grupos queda para la ROM de diagnóstico |
| P3 ROM de diagnóstico v0.05 | Hecha | 7 pruebas, contadores que sobreviven a RESET, 4 frecuencias. Pendiente de la consola |
| P4 PAL | Variante experimental | La partida dura en PAL lo mismo que en NTSC (163,9 s frente a 163,5 s) |
| P5 Ingeniería inversa del juego | Parcial | No hay muerte ni game over; DIP, entradas y funciones de depuración documentados |
| P6 FM/PCM | Medido | Cola YM; FM6: 92 de 393 notas perdidas, solo 5 recuperables |
| P7 Regresión | Hecha (2 emuladores para el lag) | RAM tap sin escrituras indebidas en 11 partidas; lag con 11–12 semillas |
| P8 Vídeo comparativo | Hecho | Arcade / v0.04 / v0.05, partida completa en MAME |
| Extras | Hechos | Pausa con START y «Port by retroplayingbcn.es» en el título |

## 0. Sonido en consola real (prioridad absoluta)

Antecedentes (Retroplayingbcn, consola real):
- v0.03 y v0.04: sin música.
- v0.04.1: música y voces juntas, pero música y efectos distorsionados y bajos.
- v0.02: limpia.

**Causa verificada de la falta de música:** las escrituras YM del 68000 sin BUSREQ se pierden si el Z80 está parado. Desde la v0.04.1 siempre se pide el bus.

**Cambio de la v0.05 (cola YM en el Z80, `YMQ=1`; verificado en GPGX y MAME):**
- El 68000 ya no escribe en el YM2612. Las escrituras del juego (todas salen del contexto de VBlank: medido, `ymmain` = 0) se guardan en un búfer de RAM (`YMQ_BUF`, 80 entradas).
- En cada VBlank se copian de una vez al anillo del Z80 (0x1000, 128 entradas), con **un solo BUSREQ por fotograma** en lugar de uno por escritura.
- El Z80 las escribe entre muestra y muestra, esperando el bit de ocupado del YM antes y después, y devuelve el latch de dirección a 0x2A (DAC).
- Así desaparece la competencia entre las dos CPU por el YM y las pausas del Z80 a mitad de voz.
- Coste del bucle temporizado: 52 T-states por muestra, compensados con DLY. La duración de las voces no cambia.

Las ROM `v0.05-dev1` y `v0.05-dev1_sin_atenuacion` se enviaron a Retroplayingbcn. La v0.05 final mantiene ese sonido. La variante `_sin_atenuacion` (`DUCK_TL=0`) sirve para separar dos causas posibles de la distorsión.
*Hipótesis* sobre la distorsión de la v0.04.1: solapamiento de escrituras con el YM ocupado, o la atenuación (ducking) sumada a la no linealidad del DAC del YM2612.
**Pendiente:** confirmación en consola (pruebas 4 y 5 de la ROM de diagnóstico y partida con las dos ROM).

## 1. Modo 5 híbrido (P1)

**Diseño:**
- **Fuera de la MD** (`tools/mode5/mode5_tables.py`, Python): se recogen trazas de la asignación de paletas de muchas partidas.
  - 13 en MAME (`tools/mame/paltrace.lua`: entradas fijas, 12 semillas aleatorias y una sin disparar).
  - 17 en GPGX (`run_gpgx.py --trace`: 16 semillas y una sin disparar).
- Cada fotograma se reduce a una **clave**: líneas de fondo y de sprite usadas, pantalla en negro, y los colores 1–15 de cada línea usada. Se resume con un hash de 32 bits.
- Para cada clave se resuelve la asignación de las 4 líneas de sprite C-2 a las 4 líneas MD de forma **exacta**, por búsqueda exhaustiva (como mucho 4⁴ combinaciones por los dueños posibles). No hace falta CP-SAT: el problema es pequeño.
  - Coste = Σ peso × distancia.
  - El peso es el mismo que en el modo 3: (celdas medias + 32) × prioridad (4,4,2,2).
  - La distancia se mide en niveles MD reales, con la LUT de color de la ROM.
- **Plan A:** la mejor asignación sin HBlank.
- **Plan B:** solo si el plan A deja una fusión visible (más de 1 nivel por color de media). Una línea de sprite sigue a otra en la misma línea MD por debajo de un corte en HBlank. En la MD solo se aplica en los fotogramas en que las dos están separadas en vertical.
- **En la MD** (`M5Apply`, ~150 instrucciones):
  - calcula el hash solo cuando cambian los colores o las líneas usadas;
  - busca la clave con búsqueda binaria en una tabla de **3,6 KiB** (224 claves) y aplica el plan;
  - si la clave no está (*fallo*), usa el asignador dinámico del modo 4;
  - el seguimiento de bordes Y y el escaneo de separación (lo caro del modo 4) solo se activan en las escenas cuya clave tiene plan B.
  - Nada se optimiza en la MD.

**Independencia de la partida (Verificado):**
- Con una tabla generada solo con trazas de MAME, las partidas de GPGX encuentran su clave en el 88,4 %–99,9 % de los fotogramas (`holdout_train_mame_only.txt`).
- Generada con MAME más GPGX semillas 0–9, las semillas 10–16 aciertan entre el 99,99 % y el 100 %.
- La tabla de la ROM usa las 30 partidas.
- En las partidas de prueba, la v0.05 resolvió por tabla todas las asignaciones (`m5miss` = 0).

**Resultados (GPGX, mismas semillas 21–32; `docs/test/v0.05/lag/`, `mode5/palquality_seeds21-24.txt`):**

| Build | Lag medio (12 semillas) | Mediana | Fotogramas con franja HBlank | Error de color de sprites ponderado (4 semillas) |
|---|---|---|---|---|
| Modo 4 (v0.05-dev1) | 135,6 (σ 20,6) | 138 | 28–30 % | 0,44–0,56 |
| **Modo 5** (v0.05) | 131,1 (σ 17,7) | 131 | 21–24 % | 0,44–0,67 |
| Modo 5 sin HBlank (`M5_SPLIT=0`) | 80,7 (σ 15,1) | 79,5 | 0 % | 0,88–0,90 |
| Modo 3 (estable) | 77,8 (σ 11,0) | 78 | 0 % | 0,93–1,10 |

El error de color sale de `tools/mode5/palquality.py`: para cada fotograma y cada línea de sprite usada, la distancia entre sus colores y los de la línea MD que se le asignó, en niveles MD por color y ponderada como el asignador. No depende de que la partida diverja.

**Conclusiones:**
- **Lag del modo 5 frente al modo 4:** la diferencia de lag (131 frente a 136) está dentro del ruido. Las diferencias por semilla van de −32 a +30.
- **Origen del lag:** **todo** el lag extra del modo 4 sobre el modo 3 viene de la maquinaria de corte en HBlank (bordes Y, escaneo de separación, interrupción H). Con el modo 5 sin HBlank el lag es el del modo 3. Calcular la asignación, por tabla o en tiempo real, cuesta poco: se ejecuta unas 350–550 veces por partida.
- **Modo 5 frente al modo 4:** el modo 5 usa el HBlank en menos fotogramas (−20 %) y evita la búsqueda en tiempo real. A cambio, su error de color es algo mayor, porque el modo 4 corta con más frecuencia.
  Siguiendo la norma de la fase, **no se declara superior a ningún modo**. Se elige el modo 5 como ROM principal porque es lo que pide la fase (HBlank solo cuando hace falta, menos exposición a los artefactos de HBlank en consola real). El modo 4 se entrega como variante para comparar.
- **Modo 5 sin HBlank frente al modo 3:** con el criterio ponderado, el modo 5 sin HBlank queda algo mejor que el modo 3 (0,88 frente a 0,93–1,10), pero con el error medio por celda sin ponderar queda algo peor (semilla 21: 0,65 frente a 0,62). En la práctica son equivalentes.
- **Métrica de MAME:** la de píxeles de color ajeno frente al arcade (`compare_sync.py`, 66 capturas sincronizadas) da 0,51–0,53 % en los cuatro modos. No sirve para distinguirlos, porque los colores de una fusión suelen existir en otra parte de la imagen arcade.

## 2. Artefactos de HBlank (P2)

- **Franjas perdidas (Verificado, GPGX, entradas fijas):** modo 5 con 28 perdidas de 3.473, modo 4 con 36 de 3.545.
  «Perdida» significa que se armó la interrupción H y no llegó antes del siguiente VBlank.
  *Hipótesis:* coincide con cambios de escena, en los que el juego reescribe los registros del VDP. **Pendiente:** confirmarlo y evitarlo.
- **Puntos de color (CRAM dots) y escalera de 4 líneas:** Retroplayingbcn los vio en consola con la ROM de diagnóstico v0.04.
  El modo 5 reduce los fotogramas expuestos y el modo 3 (`_stable_mode3`) los elimina.
  No se aumenta el grupo de colores por HBlank (sigue en 4). La prueba 6 de la ROM de diagnóstico v0.05 mide grupos de 1 a 8 en la consola. GPGX no sirve para esto: marca como fuera de HBlank incluso los grupos de 1 color.
- **FIFO:** la prueba 7 llena la cola del VDP en pantalla activa y comprueba los datos (0 errores en GPGX, que no llega a indicar FIFO llena). **Pendiente de la consola.**

## 3. ROM de diagnóstico v0.05 (P3)

`CosmoFighter_MD_diag_v0.05.bin`, SHA-256 `a2a2aef4c1a7f230b357a54a63f5ffda9b59fad1d94524d4a06c67b7fec5d94e`. No contiene datos del juego.

Contenido:
1. Tono a 8000, 11025, 12000 o 16000 Hz (IZQ/DER).
2. DMA sin protección.
3. DMA protegida + 64 escrituras YM con BUSREQ.
4. Música con la cola Z80 (método v0.05).
5. Música con BUSREQ por escritura (método v0.04.2).
6. CRAM en HBlank con grupos de 1 a 8.
7. VRAM/CRAM/VSRAM/DMA/FIFO.

Contadores en RAM alta (0xFFFF00, firma «CFMD») que sobreviven a RESET:
- arranques en frío;
- RESET;
- pruebas;
- errores de VRAM;
- grupos fuera de HBlank.

También muestra la región, la versión y los mandos de 3 y 6 botones.

Resultados de referencia (Verificado, GPGX):

| Medida | NTSC | PAL |
|---|---|---|
| Tonos | 7976 / 10992 / 11964 / 15952 Hz | 7968 / 11025 / 12000 / 16000 Hz |
| Prueba 3 | 6522 Hz | 6773 Hz |
| Prueba 4 | 7102 Hz | 7242 Hz |
| Prueba 5 | 7123 Hz | 7269 Hz |

Tras un RESET, `RESET` pasa a 1 y el resto de contadores se conserva.

**Error corregido durante el desarrollo:** al volver a cargar el Z80 con las interrupciones enmascaradas, la VBlank llegaba tarde. La DMA de 4 KiB caía en pantalla activa (mucho más lenta) y la VBlank duraba más de un fotograma para siempre. La prueba 3 se quedaba colgada.
Ahora la VBlank comprueba el bit VB del VDP y salta la carga si llega tarde (contador `LATE`). Ese error también se habría dado en consola.

Guía: `docs/HARDWARE_TEST_GUIDE.md`. GPGX no distingue las pruebas 4 y 5, así que la comparación clave es la de la consola.

## 4. PAL experimental (P4)

En PAL, cada 5 VBlanks se ejecuta dos veces el manejador de VBlank arcade y el bucle principal recibe un fotograma lógico extra (`PALCOMP`): 6 fotogramas de juego por cada 5 de imagen.
Estrategias comparadas (Verificado, GPGX región PAL, `docs/test/v0.05/pal/`):

| Estrategia | Duración de la partida | Pulsaciones FM por segundo (MAME) |
|---|---|---|
| NTSC (referencia) | 163,5 s | 26,1 |
| PAL sin compensar (`PALCOMP=0`) | 196,6 s (83 %) | 20,6 (−21 %) |
| PAL, solo el manejador ×6/5 (`PALCOMP=1`) | 196,6 s: no cambia nada | no medido |
| **PAL, manejador + fotograma lógico (`PALCOMP=2`)** | **163,9 s** | **25,2 (−3 %)** |

- El tiempo de juego lo marca el bucle principal, no la interrupción. Por eso `PALCOMP=1` no sirve y se descarta.
- Con `PALCOMP=2` el lag en PAL es de 30 VBlanks por partida con entradas fijas. El VBlank PAL es más largo y la CPU tiene un 18 % más de ciclos por fotograma.
- Las voces mantienen su tono con las constantes PAL del reproductor.
- Se entrega como `CosmoFighter_MD_v0.05_pal_experimental.bin`. En NTSC se comporta igual que la ROM principal.
- **Observado y no resuelto:** en una captura PAL aparece una línea negra horizontal en la escena de la fortaleza (`pal_experimental_gpgx_cada600.png`). **Pendiente.**
- Cada 5 fotogramas se salta uno de imagen, lo propio de pasar de 60 a 50 Hz. **Pendiente:** consola PAL real.

## 5. Ingeniería inversa del juego (P5)

Detalle en `docs/GAMEPLAY_REVERSE_ENGINEERING.md`. Lo esencial (Verificado):
- **No hay vidas, muerte, game over ni continuaciones.** Es un recorrido de duración fija. Sin disparar ni moverse, la partida llega al final igual en el arcade (MAME) y en la MD.
  El «game over» que preocupaba es el final normal de la partida, como en el arcade.
- **DIP:** solo las monedas y el texto de créditos (bit 0 del DSW) tienen efecto. Los bits 1, 3 y 4 se guardan pero nadie los lee, el 2 se sobrescribe, y el 5 se pierde por un error del programa original. Coincide con MAME.
- **Funciones de depuración del arcade:** pausa con el botón 1 del puerto P2 y ralentización con los bits 4 y 5 del puerto E. Inaccesibles en el mueble y en el port.
- **Pendiente:** puntuación y valoración final, efecto del daño, menú de servicio.

## 6. FM/PCM (P6)

- **8000 Hz** sigue siendo la referencia. La variante de **16 kHz** (4 MiB, `_maxfidelity_16k`) se mantiene. Usa el camino de BUSREQ por escritura de la v0.04.2, porque a 16 kHz el Z80 no tiene tiempo para la cola.
- **Interrupciones de bus y escrituras YM agrupadas:** la cola YM (punto 0). Pasa de unas 9–10 tomas de bus por fotograma a 1.
- **Canal FM 6** (Verificado, MAME, partida completa, `docs/test/v0.05/fm6/`): 25 voces y 393 notas en el canal 6.
  - 283 notas no se tocan.
  - **92 quedan enteras bajo una voz (se pierden).**
  - 9 pierden el final y 4 abarcan una voz entera.
  - Solo **5** empiezan bajo una voz y siguen sonando cuando termina: son las únicas que podría recuperar un «restablecimiento» (volver a pulsarlas). No se implementa, porque recupera muy poco y añade un ataque que el original no tiene.
  - Los registros del canal 6 ya quedan correctos al terminar cada voz: el juego los sigue escribiendo y el Z80 apaga el DAC.
  - Recuperar las 92 notas exigiría mover el canal a otro, y la música usa los 6. **Pendiente**, sin solución dentro de la arquitectura actual.
- **Ducking:** se mantiene la referencia de la v0.04 (`DUCK_TL=16`). La variante `_sin_atenuacion` es para la prueba de consola.

## 7. Funciones pedidas por Retroplayingbcn

- **Pausa con START:**
  - funciona solo en partida (0xFFE090 = 0, verificado con trazas de RAM de MAME); en el título y la demo, START sigue metiendo crédito y empezando;
  - durante la pausa se retiene el bus del Z80 (la voz se detiene), se apagan las notas FM y el PSG, y no se ejecuta el VBlank arcade;
  - se parchea la espera de fotograma (0x3E12) para quitar su límite de unos 10 fotogramas, sin el cual el juego avanzaba a saltos durante la pausa. Es el único parche nuevo sobre el código arcade, y es necesario para la función pedida.
  - Verificado en GPGX: la imagen y la música quedan congeladas y la partida sigue al reanudar.
- **«Port by retroplayingbcn.es» en el título:**
  - en el plano A, fila 23, con baldosas 1024–1051, libres durante el título según trazas de VRAM del arcade;
  - el título se reconoce por el estado 0x20 más dos celdas del logotipo;
  - el color es el más claro de una línea de paleta, con sombra;
  - se borra al salir del título.
  - Verificado en GPGX y MAME.

## 8. Regresión (P7)

- **RAM tap** (Verificado, MAME, v0.05, 11 partidas completas con semillas 0–10):
  - 0 escrituras del juego en la RAM de la capa (0xFF0580–0xFF0FFF);
  - solo están las sombras redirigidas a propósito (E/S y paleta);
  - `docs/test/v0.05/ramtap/`, `tools/ramtap_check.py`.
- **Lag** (`docs/test/v0.05/lag/lag_raw.txt`):
  - GPGX con 12 semillas: tabla del punto 1;
  - MAME con 11 semillas: 48–50 en todos los modos (σ 1–2). MAME no distingue los modos, porque su temporización del 68000 es más optimista.
- **Tres emuladores:**
  - las 6 ROM completan la partida en GPGX sin segundos de audio en silencio salvo el corte normal del final;
  - la v0.05 completa la partida en MAME;
  - **BlastEm no se repitió en esta fase.** Nuestro arnés de BlastEm funciona en tiempo real con xdotool y no da medida de lag. **Pendiente.**

## 9. Vídeo comparativo (P8)

`docs/test/v0.05/comparativa_arcade_v004_v005.mp4`:
- MAME, partida completa de 162 s, arcade / v0.04 modo 4 / v0.05 modo 5, sincronizados en la moneda (`SEEDRNG=1`).
- Pista de audio 1: v0.05. Pista 2: v0.04. Pista 3: arcade.
- La posición de la nave difiere porque el lag hace que las mismas entradas caigan en fotogramas distintos.

## 10. Entregables

- **ROM** (`build/release/`, SHA-256 en `SHA256SUMS`):
  - `CosmoFighter_MD_v0.05.bin` (modo 5);
  - `_mode4.bin`;
  - `_stable_mode3.bin`;
  - `_maxfidelity_16k.bin` (4 MiB);
  - `_pal_experimental.bin`;
  - `_sin_atenuacion.bin`.
- **Parches sin datos:** `CosmoFighter_MD_v0.05.ips` (completo) y `_code.ips` (solo código; las voces se añaden con `tools/add_voices.py`).
- **ROM de diagnóstico:** `CosmoFighter_MD_diag_v0.05.bin`.
- **Herramientas nuevas:**
  - `tools/mode5/` (generador de tablas y evaluador de color);
  - `tools/mame/paltrace.lua`, `ch6_notes.lua`, `keyon_rate.lua` y `arcade_ramdump.lua`;
  - `tools/gpgx/run_diag5.py` y `pal_speed.py`;
  - `tools/ramtap_check.py`, `tools/ch6_lost.py` y `tools/build_release.sh`.
- Las trazas de paleta no se incluyen, porque contienen colores del juego. Se regeneran con las herramientas.
