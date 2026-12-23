# v1.0 — versión final

Base: v0.07 (`208bceae…`). ROM principal: `daedd20c308b6a0775da8dee5d7a7d35ae8cfff1df2a90ad4c91f50ea5226e2e`.
Retroplayingbcn probó la v0.07 en su Mega Drive: todo funciona, las voces se oyen perfectas y la música queda algo tapada y baja con ellas.
**Verificado** quiere decir medido en emulador. La v1.0 en consola queda *Pendiente*.

## 1. Cambios

### Música durante las voces: `DUCK_TL` 8 → 4
| `DUCK_TL` | Bajada de la música con voz | Voz sobre música (mediana) | Peor voz |
|---|---|---|---|
| 0 (`_sin_atenuacion`) | 0,0 dB | −0,9 dB | −3,4 dB |
| 2 | 1,3 dB | +0,5 dB | −2,0 dB |
| **4 (v1.0)** | **2,5 dB** | **+1,7 dB** | −0,7 dB |
| 6 | 3,7 dB | +2,9 dB | +0,5 dB |
| 8 (v0.05.1–v0.07, `_musica_como_v007`) | 4,9 dB | +3,9 dB | +1,7 dB |

- *Verificado (GPGX, 20 voces, `tools/duckbal.py`).* La música sube 2,4 dB mientras habla una voz; la voz no cambia.
- *Verificado (MAME):* sin voces, la música suena al mismo nivel que en el arcade (nivel medio 605 frente a 597, G 2830–5200).
- Límite de la máquina: las voces ocupan el canal FM 6, así que las notas de ese canal faltan mientras hay voz.
- El driver Z80, la cola YM y el BUSREQ no cambian.

### Título
«Port by Retroplayingbcn», centrado al píxel (`tools/mktitletext.py`).

### Color de fondo provisional al recargar paletas (fallo encontrado en la auditoría)
- *Verificado:* `UploadPalette` dejaba en la entrada 0 de la CRAM el color 0 de otra paleta hasta el final de la carga, unas
  6 líneas (medido ejecutando la rutina en un 68000 emulado).
- *Hipótesis:* si una VBlank larga acaba tarde, eso se vería como una banda de color a todo lo ancho. Encaja con una banda
  que salió en una única captura de BlastEm durante el fundido final. No se repitió en una segunda tanda de capturas
  seguidas, ni en GPGX ni en MAME, así que la relación no está demostrada.
- **Arreglo:** el color de fondo se escribe primero. En 400 casos aleatorios la CRAM final es idéntica y el valor
  provisional desaparece (antes salía en 167). Cuesta 64 ciclos menos.
- *Hipótesis:* puede ser la línea rojiza de las fotos de la v0.05. No está confirmado.

### Pantalla de título y demo
- *Verificado:* las pruebas de la v0.07 no incluían la demo. En ella el modo 5 recurría al asignador de reserva 441 veces en
  400 s. Se veía poco: el casco de Sonic salía mal por momentos.
- **Arreglo:** la tabla incluye la demo (467 claves, 14.018 B). `m5miss` 0 en 400 s de demo, NTSC y PAL.
- Queda un detalle: el brillo que recorre el logotipo sale gris en vez de celeste mientras la nave está en pantalla.

## 2. Auditoría
| Prueba | Resultado |
|---|---|
| Lag GPGX, 21 partidas (fija, 21–32, 41–48) | media 76,4 (v0.07: 77,7) |
| `m5miss` en esas 21, 4 PAL y la demo | 0 |
| Cortes de paleta fuera de sitio | 1 fotograma en 21 partidas (semilla 46) |
| Dos partidas seguidas, pausa ×2, reset a mitad | correctas, `m5miss` 0 |
| Imagen de la partida fija, v1.0 frente a v0.07 (MAME, 1 de cada 60 fotogramas) | 1 píxel distinto |
| RAM de la capa, 2 partidas en MAME | 0 escrituras del juego |
| Fondo visible pisado, r15–r18 | 0 de 40.012 fotogramas |
| Franjas negras, semilla 33 | 0 |
| Tamaños de sprite fuera de rango (~1,2 millones de piezas) | 0 |
| Audio, partida fija | sin saturación |
| BlastEm | partida completa hasta el final |
| Todas las variantes | partida fija completa |

La capa acaba en 0x88A1C; el límite es 0x90000.

## 3. Lo que se queda así
- Primeros ~8 s frente a Robotnik, robot final y nubes del despegue: algunos colores aproximados. No caben todas las paletas.
- Notas del canal FM 6 bajo las voces.
- PAL, sin probar en consola.
- Origen de la línea rojiza: sin confirmar.
- Puntuación, valoración final y menú de servicio: sin documentar (funcionan igual que en el arcade).

## 4. Cómo repetir las pruebas
```
make ROMSET=<zip del arcade>
python3 tools/gpgx/batch.py OUT v10=build/CosmoFighter_MD_v1.0.bin --fixed --random 21,22,23,24,25,26,27,28,29,30,31,32,41,42,43,44,45,46,47,48
python3 tools/gpgx/batch.py OUTPAL pal=build/release/v1.0/CosmoFighter_MD_v1.0_pal_experimental.bin --region pal --fixed --random 11,12,13
python3 tools/gpgx/run_gpgx.py build/CosmoFighter_MD_v1.0.bin DEMO --coin 0 --gmax 0 --maxframes 24000   # m5miss en log.txt
```
`tools/mode5/m5eval.py` se usa como en `docs/V007_REPORT.md`, con las trazas `r15–r18`.
