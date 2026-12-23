# v1.0.1 — fallo al derrotar al robot final

Base: v1.0 (`daedd20c…`). ROM principal: `577c67dc890b1ea4d6fbbc3a5482d7892238d52a8aa1839dcaac02e6c2b9122d`. *Pendiente:* probarla en consola.

## Síntoma
A veces, durante la pelea con el robot final, la VRAM se llenaba de basura y el juego se paraba unos 3 segundos. Lo encontró
un bot de pruebas que apunta y dispara (3 de 13 partidas en Genesis Plus GX).

## Causa (*Verificado* en Genesis Plus GX y Musashi)
1. Si un fotograma se retrasa, el bucle principal no espera al siguiente VBlank (`0x3E12`) y empieza a montar las listas de
   sprites con `0xFF8001` todavía activo. El VBlank puede llegar a mitad de ese trabajo.
2. La rutina que escribe los sprites (`0x38A2`) resta 1 a las piezas contadas (`0xFFE106`) antes de mirar si son 0. Con 0
   cuenta 65.535 y escribe 262.146 palabras por toda la VRAM.
3. Además, si había más de 79 piezas, las listas que no cabían no se vaciaban nunca: se quedaban en 15 entradas, con objetos ya
   borrados.

- El código es del arcade: su ROM, con el mismo estado de RAM, también escribe 262.146 palabras. En 2 partidas del arcade
  (MAME) no quedó ninguna lista sin vaciar, así que allí no se llega a ese estado.
- La v0.06 y la v0.07 se comportan igual con ese estado: el fallo no es nuevo de la v1.0.
- *Hipótesis:* en consola también podía pasar, porque depende del retraso. Nadie lo ha visto allí.

## Arreglo (`src/md_compat.s`)
| Protección | Efecto |
|---|---|
| 0 piezas contadas (`OBJGUARD`) | no se escribe nada; la lista se conserva y sale en el siguiente VBlank |
| Objeto con 0 piezas | se salta (también en `EdgePass`) |
| Tabla de sprites llena (`SAT_END`) | las listas sobrantes se vacían en `VInt_Post`, después de la DMA |

- Coste: unos 125 ciclos por VBlank con 77 piezas (Musashi) y 68 bytes de ROM. La capa acaba en 0x88A64.
- No cambian el driver Z80, la cola YM, el BUSREQ, `DUCK_TL`, el parche `0x396C` ni la tabla del modo 5.

## Pruebas
| Prueba | v1.0 | v1.0.1 |
|---|---|---|
| Cargar el instante exacto del fallo (2 partidas) | parada de 188 y 189 fotogramas | sin parada |
| Partidas con el bot | 3 paradas en 13 | 0 en 20 |
| 3.000 listas aleatorias bien formadas | — | escrituras al VDP idénticas |
| 300 listas cortadas por el VBlank | — | sin desbordamiento |
| Lag, 24 partidas con las mismas entradas (51–74) | 77,3 | 79,4 (diferencia 2,2 ± 2,0) |
| Lag, 21 partidas habituales | 76,4 | 80,8 |
| `m5miss`: 21 partidas, demo NTSC y PAL, 20 con el bot | 0 (el bot tuvo hasta 18) | 0 |
| `m5miss`, 4 partidas PAL | 0 | 1 por partida, al empezar (G < 340) |
| MAME, 2 partidas | lag 33 | lag 33; 0 escrituras del juego en la RAM de la capa |
| BlastEm, todas las variantes, pausa, reset, dos partidas | correcto | correcto |

El lag de 24 partidas se midió con una compilación de prueba previa a la corrección final de la salida de `ObjOut`; el resto,
con la ROM entregada.

## Observación
Con el bot, que juega con la nave muy mejorada, se pierden entre 373 y 799 fotogramas por partida, casi todos en la pelea
final (v1.0: entre 321 y 700). Las partidas habituales de prueba no llegan a esa carga. *Pendiente:* compararlo con el arcade.

## Cómo repetirlo
```
python3 tools/gpgx/run_gpgx_bot.py ROM OUT --seed --bot 5 --gmax 9950      # v1.0: parada en G~7990; también --bot 1
python3 tools/objout_fuzz.py ROM_v1.0 ROM_v1.0.1 3000                      # cada ROM con su .sym al lado
```
