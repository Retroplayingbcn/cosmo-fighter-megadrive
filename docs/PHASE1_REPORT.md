# Fase 1 — Informe técnico (v0.01)

Leyenda: **[V]** verificado (desensamblado + traza MAME o prueba), **[H]** hipótesis, **[P]** pendiente.

## 1. ROMs de entrada [V]

| Archivo | Tamaño | CRC32 | SHA-1 | Uso |
|---|---|---|---|---|
| epr-17178.ic32 | 0x40000 | E05B7388 | 38fd175c265986a14d1365e3a403e12fbc6c73c3 | 68000 0x000000 bytes pares |
| epr-17177.ic31 | 0x40000 | 7C2EC4EB | f74f21f5dcfbf6ee902c2a44fed908a628d60363 | 68000 0x000001 bytes impares |
| epr-17180.ic34 | 0x40000 | 8933E91C | 5dc7451874f97e0e5d0c666800c26907b9abf5f5 | 68000 0x100000 pares |
| epr-17179.ic33 | 0x40000 | 0AE979CD | a4d4f096e976d4993123de0c2505382f878ea42a | 68000 0x100001 impares |
| epr-17176.ic4 | 0x40000 | 4211745D | 710f7dab436bf0551b95786efc5ea4303c0fd5ec | uPD7759 (samples) |

Coinciden con MAME 0.264 (`-listxml sonicfgt`). La región `maincpu` es de 0x200000 sin
`ROMREGION_ERASEFF`, así que los huecos se rellenan con 0x00. Imagen reconstruida:
SHA-256 `2c56fb28008a2de7e2f76132b26721542a2a5ec2c7ce577a6d4fbcb4a7a7710b`.

Ocupación (bloques de 64 KiB): datos en 0x000000–0x05FFFF y 0x100000–0x13FFFF;
0x060000–0x07FFFF y 0x140000–0x17FFFF a 0xFF (EPROM sin usar);
0x080000–0x0FFFFF y 0x180000–0x1FFFFF a 0x00 (hueco del mapa). La capa MD va en 0x080000.

## 2. Vectores [V]

- SSP inicial = 0x00000000 (la pila crece desde 0xFFFFFF; válido en MD).
- RESET = 0x00020E. Excepciones/no usados = 0x000200 (`nop`×5 + `stop #$2700`).
- IRQ4 (vector 28) = 0x0005CC (HInt; nunca habilitada: reg. 0 siempre 0x06 en trazas).
- IRQ6 (vector 30) = 0x0093FC (VBlank).
- 0x100–0x1EF: vectores de usuario 64–123, todos 0x200 (no hay cabecera). 0x1F0–0x1FF contiene datos (`FFFFFFFF 33A82EA9 CCE4C1D7 00000200`) que no se leen en las trazas.

## 3. Arranque (RESET 0x20E) [V]

Desensamblado completo en `reset_disasm_0x200-0x3A0.txt`. Secuencia:
SR=$2700, borra registros, `lea 0,sp`; control C-2 = 7 (pantalla apagada); 315-5296: puerto D=0,
puerto H=$20, CNT=0, DIR=$88; `jsr $308A` (init VDP con la tabla de 0x3714); retardo de 0x38000
vueltas; espera a puerto C bit 7 (/RESET del MB3773); puerto H=$10; protección=0; VDP reg1=$44;
`jsr $3C00` (borra RAM 0xFF8000–0xFFFBFF); `$361C`, `$9176` (sonido), `$447E` (lee DIP F/G);
semilla aleatoria de 0xFFFC08; `$43FA` (NVRAM con CRC en 0xFFFC00); SR=$2300 y bucle principal
con tabla de saltos en 0x364.

La RAM del juego usa siempre direcciones 0xFFxxxx (espejo de 0xE00000 en C-2): **compatible con
MD sin cambios** [V] (no hubo ningún acceso a 0xE00000–0xFEFFFF en las trazas).

## 4. Accesos al hardware C-2

Fuente: análisis estático de todo el código + taps Lua de MAME (120 s de atracción y 240 s de
partida con monedas y entradas pseudoaleatorias; 6.385 PCs distintos ejecutados). Los 41 PCs que
tocan 0x800000–0xBFFFFF en las trazas están todos cubiertos por un parche [V].

| C-2 | Uso en el juego | Mega Drive | Solución v0.01 |
|---|---|---|---|
| 0x800001 prot/palbase | 1 escritura (=0) | no existe | sombra RAM; palbase usada al subir paleta |
| 0x800201 control | pantalla on/off cada frame | no existe | sombra; bit0=1 → CRAM negra |
| 0x840001–1F 315-5296 | entradas A,B,C,E,F,G; salidas D,H, CNT | 0xA10003 mando | sombra RAM con el mismo formato (MOVEP intacto), rellenada en VBlank |
| 0x840101–07 YM3438 | música FM | YM2612 0xA04000 | rutina 0x12C1A/0x12C3A → `YM_Write0/1`; Z80 aparcado y bus retenido |
| 0x880001 uPD7759 | voces | no existe | sombra (silencio) |
| 0x8C0000 paleta externa | 7 rutinas vía `lea` | CRAM 64 colores | paleta en RAM + conversión en VBlank |
| 0xC00000 VDP | igual | igual | sin cambios salvo IE0 y reg. 12 |
| IRQ6 = línea Z80-INT del VDP | VBlank sin IE0 | VBlank necesita IE0 | IE0 forzado en 29 escrituras al reg. 1 |
| Reg. 12 = 0x51 | RS1 + pines externos | inválido / sync externa | 0x81 (H40; MAME pinta 320 px) |

Lista exacta, bytes originales y nuevos: `build/patchlog_v0.01.txt`.

## 5. Paleta [V]/[H]

Formato C-2: `xBGR BBBB GGGG RRRR` (4 bits + bit bajo extra por canal). CRAM MD: `0000 BBB0 GGG0 RRR0`.
La conversión exacta (tomando los 3 bits altos) es `color & 0x0EEE` [V].
El juego solo ha usado banco 0 de color RAM y palbase 0 [V en trazas de 120 s]; por eso v0.01
guarda 1 KiB. Fondos = índices 0x000–0x03F, sprites = 0x100–0x13F [V, código de MAME]: la MD
no puede mostrar ambos a la vez con 64 colores → Fase 3.

## 6. Pruebas realizadas [V]

- `make` reproducible (dos builds limpios dan el mismo SHA-256).
- IPS aplicado sobre la imagen reconstruida = ROM final (`cmp` OK).
- MAME 0.264 driver `genesis`, 40 s, START en el frame 600, A mantenido: el 68000 pasa por el
  RESET original, las VBlank se ejecutan (contador de la capa avanzando), la demo de atracción se
  ve con los fondos idénticos al arcade, START da crédito y empieza la partida (secuencia de
  lanzamiento y fase espacial con enemigos). Capturas en `test/`.
- Audio: 30 s grabados con `-wavwrite`; RMS por tramos MD ≈ arcade (música FM + PSG presentes,
  sin voces uPD). `test/audio_rms_30s.txt`.
- No probado: BlastEm (sin modo sin pantalla en este entorno) y hardware real.

## 7. Herramientas

Usadas aquí: Python 3.11, GNU binutils m68k 2.42 (as/ld/objdump), MAME 0.264 (Ubuntu).

| Herramienta | Para qué | Enlace oficial |
|---|---|---|
| MAME | referencia arcade, depurador, trazas Lua, prueba MD | https://www.mamedev.org/ |
| Driver segac2.cpp | mapa C-2 | https://github.com/mamedev/mame/blob/master/src/mame/sega/segac2.cpp |
| GNU Binutils (m68k) | ensamblar/enlazar/desensamblar | https://www.gnu.org/software/binutils/ |
| vasm (opcional) | ensamblador Motorola alternativo | http://sun.hasenbraten.de/vasm/ |
| BlastEm | prueba de precisión MD | https://www.retrodev.com/blastem/ |
| Genesis Plus GX | segunda opinión de emulación | https://github.com/ekeeke/Genesis-Plus-GX |
| Ghidra | análisis del código del juego (Fase 2-3) | https://ghidra-sre.org/ |
| SGDK | driver Z80/DAC y utilidades (Fase 4) | https://github.com/Stephane-D/SGDK |
| Python | scripts | https://www.python.org/ |

## 8. Siguiente paso propuesto (Build 003/004)

1. Partida completa automatizada en MAME para confirmar la RAM libre y cubrir jefes/final.
2. Fase 3: reparto de paleta por escena (fondos + sprites en 64 colores) a partir de las escrituras reales de la paleta.
3. Investigar los fotogramas de transición con basura comparando con el arcade fotograma a fotograma.
4. Prueba en BlastEm con pantalla (en tu equipo) y en flashcart.
