# Fase 2: CosmoFighter_MD_v0.02 (colores de sprites)

Fecha: 2026-12-06. Emulador de prueba: MAME 0.264 (drivers `sonicfgt` y `genesis`).
Partimos de v0.01 sin reescribir las rutinas que ya funcionaban: RESET, VBlank, E/S, YM y parches VDP siguen igual.

Clasificación: **Verificado** = comprobado con una medida o captura que está en `docs/test/v0.02/`.
**Hipótesis** = razonado pero sin prueba directa. **Pendiente** = no hecho.

## 1. Paletas del arcade (Verificado)

- En el C-2 el fondo usa los colores 0x000–0x03F y los sprites 0x100–0x13F: 4 líneas de 16 cada uno. Banco y palbase siempre 0.
- Escaneo de 330 s de arcade (657 muestras con imagen), contando líneas distintas en uso a la vez:
  2–4 en el 57,7 %, 5 en el 16,6 %, 6 en el 17,8 % y 7 en el 7,9 %. Es una cota superior porque no descuenta paletas idénticas; por ejemplo, en la fase del jefe la línea de sprite 2 es igual que la de fondo 3.
- La MD solo tiene 4 líneas. Por eso la asignación tiene que ser dinámica, y en parte del juego algo se tiene que compartir.
- Uso típico de líneas de sprite: 0 = nave del jugador (con Sonic dentro durante la partida), 1 = personajes (Eggman en la cápsula, Sonic en el final), 2 = enemigos y jefe, 3 = disparos y balas. Se ve en `arcade_palettes_idxmask.log`, con los índices 1–15 que de verdad se dibujan.

## 2. Diseño (src/md_compat.s)

1. **SprOut** sustituye 12 bytes del escritor de sprites (0x38E4). Escribe la misma entrada SAT, pero cambia la línea de paleta del atributo según `SPR_MAP` y suma las celdas por línea C-2. No modifica ningún gráfico.
2. **ScanBG** lee 128 celdas de los planos A y B por fotograma y cuenta cuántas usan cada línea de fondo.
3. **AllocPalettes** solo se ejecuta cuando cambia la clave de uso o la paleta.
   - Las líneas de fondo en uso se quedan en su línea MD.
   - Cada línea de sprite busca primero una línea de fondo idéntica y, si no la hay, una línea libre.
   - Si no caben (modo 3), se fusiona el par más barato, con coste = celdas × distancia de color |ΔR|+|ΔG|+|ΔB|. Las distancias se calculan una vez y se guardan en una matriz en la pila.
4. **UploadPalette** compone la CRAM desde la sombra de paleta usando la LUT de color.
5. **Ventana segura del VDP:** la CRAM y las lecturas de VRAM solo se tocan si el bucle principal terminó el fotograma (0xFFE082 = 0 y 0xFF8001 & 0x1C ≠ 0).

## 3. Variantes probadas y elección (Verificado)

La tabla completa está en `docs/test/v0.02/variantes_asignador.txt`. Resumen de los píxeles con color ajeno en la partida completa:

- v0.01: 12,38 %
- modo 0: 4,38 %
- modo 2: 1,08 %
- modo 1: 0,36 %
- **modo 3: 0,32 %**, mediana 0,00 %. Es el que va por defecto.

La primera versión del modo 3 recalculaba las distancias en cada paso. Desbordaba el VBlank, y las capturas lo pillaban a mitad de cálculo con líneas sin asignar. Se rehízo con la matriz en caché y ya no añade lag respecto a la versión anterior.

## 4. Conversión de color (Verificado)

Redondear cada canal por separado convertía el gris azulado del escenario del jefe (156,165,181) en un verde azulado (144,172,172). La LUT de v0.02 busca, entre los 27 colores MD vecinos, el más cercano en CIELAB. Medido sobre todos los píxeles de 33 fotogramas del arcade (`cuantizacion_color_dE.txt`):

- ΔE medio: 5,89 → 5,30
- ΔE p95: 14,4 → 10,3
- ΔE máximo: 26,7 → 15,9

## 5. Tiles basura en transiciones (Verificado)

La causa era que la capa escribía CRAM y leía VRAM en el VBlank mientras el bucle principal estaba a mitad de una transferencia a la VRAM. Ahora espera a la ventana segura del punto 2.5. En `antes_despues_arcade_v001_v002.png` se ve la secuencia de despegue (G=900) y el final (G=9600): v0.01 con basura, v0.02 limpia.

## 6. RAM de la capa (Verificado, con un cambio importante)

Se puso un tap de escritura sobre toda la RAM, con espejos, durante una partida completa (`RAM_CHECK_v0.02.txt`).

- La región de v0.01 (0xFFE580–0xFFE9FF) **no estaba libre**: la rutina 0x4748 borra 0xFFE200–0xFFF1FF en los cambios de escena. En la MD eso borraba la sombra de paleta y el estado del asignador.
- En el arcade, 0xFF0000–0xFF7FFF no se escribe nunca después del arranque, y el borrado del arranque (0x3C00) solo cubre 0xFF8000–0xFFFBFF.
- La capa se movió a **0xFF0580–0xFF09FF**.
- Comprobación en la MD: todas las escrituras del código original en esa zona caen en las sombras de E/S redirigidas o en la sombra de paleta, como está previsto. En el estado del asignador hubo 0 escrituras del juego.

## 7. Partida completa (Verificado en MAME)

Moneda, todas las fases, jefe final, secuencia de rescate y vuelta a negro: 9.900 VBlanks en arcade y MD con las mismas entradas. Las capturas están cada 300 VBlanks (`partida_completa_cada_300_VBlanks.png`) y hay un vídeo comparativo (`video/comparativa_arcade_md_v0.02.mp4`, 166 s, con audio MD y arcade en pistas separadas).

## 8. Timing y VDP (Verificado / Hipótesis)

- **Verificado:** con el bucle principal parado, los fotogramas sin avance (lag) tras la moneda son:
  - arcade: 16;
  - MD modo 0: 76;
  - MD modo 1: 85;
  - MD modo 3: 104;
  sobre unos 9.000 VBlanks (`timing_lag_frames.txt`). 40 de ellos caen en la escena de despegue.
- **Hipótesis:** el lag base (76) viene sobre todo de que el 68000 de la MD va a 7,67 MHz y el del C-2 a 8,95 MHz (XL2/7 frente a XL2/6 en MAME), y de la capa. No se ha perfilado ciclo a ciclo.
- **Verificado:** los registros VDP en el arcade son 06,44,30,00,07,68,…,0B=80,0C=51 y en la MD 06,64,…,0C=81. Las únicas diferencias son IE0 (reg 1) y H40 (reg 12), las dos a propósito.
- **Pendiente:** el reg 11 bit 7, que el juego alterna, no tiene efecto en el `genesis` de MAME. No se ha comprobado en hardware real.

## 9. Audio (Verificado)

La música FM y PSG suena durante toda la partida. Comparando con el arcade por tramos de 10 s, el espectro tiene una correlación de 0,87–1,00 en los tramos de juego (`audio_rms_10s.txt`). Los tramos en que el arcade suena más fuerte coinciden con voces del uPD7759, que se dejan para la v0.03.

## 10. Lo que no se ha corregido

Ver `KNOWN_ISSUES.md`. Lo más visible: en escenas con 5–7 paletas algún sprite comparte línea. En la partida de prueba pasa con los disparos y las llamas del jugador, con la cápsula de Eggman en el jefe y con Sonic en la escena del rescate. No se declara corregido.
