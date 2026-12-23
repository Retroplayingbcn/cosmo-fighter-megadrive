# Problemas conocidos — v1.0.1

Clasificación: **Verificado** (medido en emulador; las pruebas están en `docs/V007_REPORT.md` y `docs/test/`), **Hipótesis** o **Pendiente**.
Nada se ha ejecutado en una consola real por nuestra parte.
En la Mega Drive de Retroplayingbcn (NTSC):
- v0.02: funciona;
- v0.03 y v0.04: sin música;
- v0.04.1: música distorsionada y baja;
- **v0.05: todo funciona, audio incluido** (ROM principal y `_maxfidelity_16k`); quedaban colores «en negativo»,
  el crédito difuso y la música baja con voces → corregidos en la v0.05.1, *pendiente* de su prueba.
- ROM de diagnóstico v0.05: pruebas 1–7 hechas (`docs/test/v0.05/hardware/RESULTADOS.md`).
- v0.05.1: sonido perfecto, disparos y Robotnik verde bien; quedaban los amigos de Sonic «en negativo», el crédito
  brillante y franjas negras en la fortaleza → tratados en la v0.06, *pendiente* de su prueba.

**v1.0.1** (`docs/V101_REPORT.md`):
- Corregida la corrupción de pantalla en la pelea con el robot final. *Pendiente:* prueba en consola.
- Con la nave muy mejorada, la pelea final pierde bastantes fotogramas. *Pendiente:* compararlo con el arcade.
- PAL: una consulta fuera de la tabla del modo 5 al empezar la partida.

**v1.0** (`docs/V10_REPORT.md`):
- *Verificado por Retroplayingbcn (v0.07, consola NTSC):* todo funciona; la música quedaba algo baja con voces → `DUCK_TL=4` en la v1.0, *pendiente* de su prueba.
- Corregido un color de fondo provisional al recargar paletas. *Hipótesis:* puede ser la línea rojiza; *pendiente* de confirmar en consola.
- El brillo del logotipo del título sale gris en vez de celeste mientras la nave está en pantalla.

**Novedades v0.07** (`docs/V007_REPORT.md`):
- **Amigos de Sonic.** *Verificado (MAME, GPGX, BlastEm):* los 7 con su color. *Verificado (BlastEm):* puntos de color
  sueltos en el borde izquierdo a la altura del corte, también con el corte normal frente a Robotnik. *Pendiente:* consola.
- **Lag.** *Verificado (GPGX, 13 partidas):* 113,8 → 75,4. *Pendiente:* consola.
- **Despegue entre nubes.** *Verificado:* la nave ya se ve, pero parte de su rojo sale azul durante ~1 s.
- **Primeros ~8 s frente a Robotnik y robot final.** *Verificado:* mejoran poco; no caben todos los colores.
- **Línea rojiza.** Causa *Pendiente*. La variante C no ahorra ciclos (*Verificado*) y sigue siendo solo de diagnóstico.

**Novedades v0.06** (`docs/FINAL_POLISH_REPORT.md`):
- **Amigos de Sonic en la estación final.** *Verificado (MAME, GPGX):* 5 de 7 con su color; el oso y el zorro siguen
  aproximados (6 paletas para 4 líneas). Si la nave de Sonic se para pisando la fila de los amigos (pasó en BlastEm),
  no hay corte posible y la escena sale como en la v0.05.1. *Pendiente:* cómo queda en consola.
- **Franjas negras de la fortaleza.** *Verificado (GPGX):* corregidas (parche 0x396C). *Pendiente:* consola.
- **Línea rojiza.** No se declara corregida. Variantes A/B/C/D para aislarla (`docs/HARDWARE_TEST_GUIDE.md`).

0. **Colores «en negativo» (v0.05.1).**
   - *Verificado:* corregidos en el modo 5 en el despegue entre nubes y frente a Robotnik (ver `docs/V0051_REPORT.md`).
   - Siguen fusiones donde no hay líneas para todos: los primeros ~8 s frente a Robotnik (estrellas aún visibles) y el robot final.
   - `_mode4` y `_stable_mode3` mantienen el fallo de la v0.05.
   - Los «pájaros» de Retroplayingbcn eran los amigos de Sonic en la estación final: ver Novedades v0.06.
   - *Pendiente:* en consola, el plan C depende de que la escena tape el fondo al mismo ritmo que en MAME (umbral con margen).
1. **Sonido en consola real.**
   - *Verificado por Retroplayingbcn (v0.05):* música y voces funcionan.
   - Diagnóstico: con la carga del juego la cola YM en el Z80 y el BUSREQ por escritura dan la misma frecuencia de voz
     (7039 frente a 7060 Hz); lo que arregló la música fue pedir el bus y esperar al YM en todas las escrituras.
2. **Lag de los modos con HBlank.** *Verificado, GPGX, 12 semillas (v0.05); v0.05.1, semillas 21–24: 123,0 frente a 128,3 de la v0.05.*
   - Medias: modo 4 135,6, modo 5 131,1, modo 5 sin HBlank 80,7, modo 3 77,8.
   - *Corregido en la v0.07:* el coste no está en la interrupción H (unos 3 fotogramas), sino en el trabajo de sprites hecho antes de la DMA.
   - v0.07, medida nueva `lagt`, fija + semillas 21–23: principal 77,0, sin HBlank 56,0, modo 3 53,5, modo 4 95,5.
   - Si se prefiere fluidez: `_stable_mode3.bin`, o compilar con `M5_SPLIT=0`.
3. **El modo 5 no es mejor en todo que el modo 4.** *Verificado, GPGX, 4 semillas, v0.05 (no repetido con la tabla de la v0.05.1).* Usa el HBlank en menos fotogramas (21–24 % frente a 28–30 %), pero su error de color de sprites es algo mayor (0,44–0,67 frente a 0,44–0,56).
4. **Fallos de la tabla del modo 5.** (v0.05.1: tabla nueva de 304 claves; 99,99–100 % de aciertos en partidas MAME apartadas.) Si una partida llega a una combinación de paletas que no está en la tabla, se usa el asignador dinámico del modo 4 en ese momento. En las pruebas no hubo ninguno (`m5miss` = 0). Con una tabla generada solo con trazas de MAME, las partidas de GPGX encontraban su clave en el 88–99,9 % de los fotogramas. *Verificado.*
5. **Franjas perdidas.** *Verificado, GPGX.*
   - Causa: una VBlank más larga que un fotograma dejaba la interrupción H pendiente y se atendía en el fotograma siguiente, fuera de sitio. No eran los cambios de escena.
   - v0.07: 0 cortes fuera de sitio. Queda el fotograma del propio parón (5–35 por partida).
6. **Puntos de color (CRAM dots) y escalera en el corte.** Retroplayingbcn los vio en consola con la ROM de diagnóstico v0.04.
   Con la v0.05 (prueba 6, grupo de 4) no se ven en las fotos, pero sí una línea oscura en la mitad derecha a la altura
   del corte. El bit de HBlank marca todos los grupos como fuera, igual que GPGX. No se aumenta el grupo de 4 colores.
   *Pendiente:* fotos de los grupos 1–3 y 5–8.
6b. **Línea horizontal fina rojiza** en dos fotos de partida de la v0.05 (Robotnik y nubes). No aparece en MAME ni GPGX.
   *Hipótesis:* el corte en HBlank o el televisor. *Pendiente:* saber si se mueve o parpadea y si sale con `_stable_mode3`.
7. **Canal FM 6 bajo las voces.** *Verificado, MAME.* Se pierden 92 de 393 notas del canal 6 en una partida. Solo 5 serían recuperables volviendo a pulsarlas al terminar la voz, y no se hace. Es un límite de la arquitectura: el DAC ocupa el canal 6 y la música usa los 6.
8. **PAL experimental.**
   - La velocidad se corrige (163,9 s en PAL frente a 163,5 s en NTSC) a costa de saltar un fotograma de imagen de cada 5.
   - La línea negra de la fortaleza tenía la misma causa que las franjas negras: corregida en la v0.06 (*Verificado*, GPGX PAL).
   - Sin probar en una consola PAL.
9. **Variante de 16 kHz (4 MiB):** sin cola YM, porque a 16 kHz el Z80 no tiene tiempo; usa el camino de BUSREQ por escritura de la v0.04.2. En cartucho flash o EverDrive, *Pendiente*.
10. **Ducking:** Retroplayingbcn oyó la música baja con voces con `DUCK_TL=16` (8,4 dB). v0.05.1: `DUCK_TL=8`. v1.0: `DUCK_TL=4` (2,5 dB medidos en GPGX). *Pendiente:* escucharlo en consola.
11. **Pausa:** retiene el bus del Z80, así que una voz se detiene y continúa al reanudar. La música vuelve a partir de las notas siguientes, porque las que sonaban se apagan al pausar.
12. **Lag en MAME:** 33 VBlanks (arcade: 22) con la medida `lagt` de la v0.07; los 48–50 de antes contaban parones que no existían. MAME no distingue los modos.
13. **BlastEm:** v0.06 y v0.07 *Verificado:* partida completa hasta el final con la ROM principal.
14. **Ingeniería inversa:**
    - Verificado: no hay muerte ni game over;
    - *Pendiente:* puntuación, valoración final, efecto del daño y menú de servicio.
    - El menú de servicio no tiene botón en el port.
15. **Registro VDP 11 bit 7:** el juego escribe 0x8B80. Sin efecto en los emuladores. *Hipótesis:* inocuo.
