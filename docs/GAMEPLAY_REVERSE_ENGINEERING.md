# Ingeniería inversa del juego — SegaSonic Cosmo Fighter (fase 5)

Clasificación: **Verificado** (en el código o medido en emulador; se indica cuál), **Hipótesis**, **Pendiente**.
El código 68000 del port es el arcade sin cambios, así que lo que se dice del juego vale para los dos, salvo donde se indica.
Las direcciones de RAM son las del arcade (0xFF8000–0xFFFFFF), que el port conserva.

## 1. Estructura de la partida

| Hecho | Estado | Prueba |
|---|---|---|
| La partida es un recorrido de duración fija: unos 9.600 fotogramas lógicos desde la moneda (unos 163 s a 60 Hz) | Verificado (GPGX y MAME) | `tools/gpgx/pal_speed.py`: 9.751 fotogramas del juego desde la moneda hasta el final, en NTSC |
| **No hay vidas, muerte ni game over.** Sin disparar y sin mover la nave, la partida llega igualmente al jefe final, al final y a la demo | Verificado en el **arcade** (MAME `sonicfgt`, `docs/test/v0.05/arcade_sin_disparar_ni_mover_cada600.png`) y en la MD (GPGX, `md_v0.05_sin_disparar_ni_mover_cada300.png`) | Mismas escenas y mismo final en los dos |
| Al terminar, el juego vuelve a la demo (estado 0xFFE090 = 0x20) | Verificado (GPGX) | `pal_speed.py` usa ese cambio para medir la duración |
| El «game over» que se ve en el port es el **final normal de la partida**, igual que en el arcade | Verificado (consecuencia de lo anterior) | — |
| No hay continuaciones: no hay nada que continuar | Verificado (consecuencia de lo anterior) | — |
| Al final aparece una puntuación o valoración (iconos y «99999» en el arcade sin disparar) | *Hipótesis* sobre lo que significa | Captura del arcade; el cálculo no se ha seguido en el código |
| Rutas alternativas | No observadas: con entradas fijas, aleatorias (decenas de semillas) y sin entradas, las escenas son siempre las mismas | Verificado en las trazas de paleta: 224 combinaciones de paletas en total, comunes a todas las partidas |

## 2. Entradas (puertos de E/S del 315-5296)

La rutina 0x3E2E lee los puertos A, B, C y E con `movep.l` (el byte del puerto D se sustituye por el E) y guarda en 0xFF808C el estado, en 0xFF8090 las pulsaciones nuevas y en 0xFF8094 las liberaciones.

| Puerto | RAM | Bits (activos a 0 en el hardware) | Estado |
|---|---|---|---|
| A (P1) | 808C / 8090 | b0 botón 1 (disparo), b1 botón 2, b5 botón 3 (palanca), b6 derecha, b7 izquierda. No hay arriba ni abajo | Verificado (MAME: campos del puerto `P1`; código: `btst #0/#1/#5,8090`) |
| B (P2) | 808D / 8091 | b0: **pausa de depuración** (0x3E54: mientras esté pulsado de nuevo, el juego se detiene en un bucle). En MAME el puerto P2 de esta placa no tiene ningún control conectado | Verificado (código). *Hipótesis:* resto de desarrollo, inaccesible en el mueble |
| C (SERVICE) | 808E / 8092 | b0 moneda 1, b2 modo servicio, b3 servicio 1, b6 BUSY del uPD7759 | Verificado (MAME y código del port) |
| E | 808F / 8093 | b4 y b5 cambian el valor 0xFF8006 (0–7), que la espera de fotograma copia a 0xFF8008: **ralentización de depuración** (el juego espera 1 + N VBlanks por fotograma) | Verificado (código 0x402A–0x406A). *Hipótesis:* resto de desarrollo |

En la MD (`ReadInputs`): A = disparo (botón 1), B = botón 2, C = botón 3, START = moneda 1 y empezar; en partida, desde la v0.05, START pausa. El modo servicio, el servicio 1, el puerto B y los bits 4–5 del puerto E se dejan inactivos.

## 3. Interruptores DIP

La rutina 0x447E lee los puertos F (monedas) y G (DSW), los invierte y los copia a RAM. En el port se leen de constantes en ROM (`DIP_CONST`, todo OFF).

| Interruptor | Destino | Uso en el código | Estado |
|---|---|---|---|
| Puerto F bits 0–3 (Coin A) | 0xFFE014 (×2) | Tabla de monedas; también elige el texto de créditos (0x1AD8: valores 6, 7, 8… → textos en 0xC9DC, 0xC9EE, 0xCA00) | Verificado (código) |
| Puerto F bits 4–7 (Coin B) | 0xFFE018 (×2) | Tabla de monedas | Verificado (código) |
| F = todo ON | 0xFFE004 = 0xFF | Juego libre («Free Play» si Coin A y Coin B están a 0) | Verificado (código; coincide con MAME) |
| DSW bit 0 (MAME: «Credit Mode») | bits 0–1 a 0xFFE020; 0x1AD8 lo lee directamente del DSW | Cambia el texto de créditos (0xCA12) | Verificado (código) |
| DSW bit 2 | 0xFFE051 | 0xFFE051 se reescribe después (0x7720, 0x77A0), así que el valor del DIP se pierde | Verificado (código) |
| DSW bits 1, 3, 4 | 0xFFE020, 0xFFE02B, 0xFFE022 | Nadie los lee | Verificado (búsqueda de todas las referencias en el código) |
| DSW bit 5 | — | La instrucción que debía guardarlo (0x44EC) copia el byte 0 de la ROM a 0xFFE02D en lugar del valor del DIP | Verificado (código). *Hipótesis:* error del programa original |
| DSW bits 6–7 | — | Sin uso | Verificado (código) |

Conclusión: aparte de las monedas y del texto de créditos, los DIP no cambian el juego. Coincide con MAME, que marca los bits 1–7 como «Unused». No hay DIP de dificultad ni de vidas.

## 4. Lo que queda pendiente

- **Puntuación y valoración final:** dónde se acumula, qué suma (disparos, enemigos, rescates) y cómo se calcula lo que sale al final. Una comparación de RAM entre una partida disparando y otra sin disparar no lo aisló: la RAM diverge demasiado. **Pendiente.**
- **Daño:** si un impacto tiene algún efecto (parpadeo, pérdida de puntos) además del visual. **Pendiente.**
- **Menú de servicio:** el arcade tiene un bit de modo servicio (puerto C b2). El port no lo expone. Probarlo en MAME y, si interesa, asignarlo a una combinación de botones es **Pendiente**.
- **Dificultad:** no hay DIP de dificultad. Si existe dificultad dinámica, **Pendiente**.

Herramientas: `tools/dis.sh` (desensamblado), `tools/mame/arcade_ramdump.lua` (volcados de RAM del arcade cada 30 fotogramas, con o sin disparo y movimiento), `tools/gpgx/pal_speed.py` y `tools/gpgx/run_gpgx.py --nofire --nolr`.
