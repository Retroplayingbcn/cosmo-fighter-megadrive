# SegaSonic Cosmo Fighter – Mega Drive

Port no oficial de **SegaSonic Cosmo Fighter** (recreativa, SEGA, 1993) para **Mega Drive / Genesis**. Se distribuye como parche: **no incluye ninguna ROM**, necesitas tu propio set `sonicfgt` (World) de MAME.

**[⬇ Descargar la última versión](https://github.com/Retroplayingbcn/cosmo-fighter-megadrive/releases/latest)** · [Vídeo](https://youtu.be/curyT2VKQdg) · [Artículo en RetroPlayingBCN](https://www.retroplayingbcn.es/2026/12/segasonic-cosmo-fighter-mega-drive-port.html) · [English](#english)

![Pantalla de título de SegaSonic Cosmo Fighter en Mega Drive, con Sonic en su nave](imagenes/01-segasonic-cosmo-fighter-mega-drive.webp)

## Características

- Ejecuta el código 68000 original de la placa System C-2, con 106 parches donde el hardware es distinto. No es un remake ni un emulador.
- Música FM y PSG originales, y las voces en inglés de la recreativa por el canal digital de la consola.
- Paletas adaptadas escena a escena: el arcade tiene ocho a la vez y la Mega Drive, cuatro.
- Pausa con Start.
- Cartucho estándar de 2 MB, sin Mega-CD ni 32X.

| | |
|---|---|
| ![El despegue: arcade a la izquierda y Mega Drive a la derecha](imagenes/03-cosmo-fighter-arcade-vs-mega-drive.webp) | ![Los siete amigos de Sonic en la Station 07: arcade a la izquierda y Mega Drive a la derecha](imagenes/04-cosmo-fighter-sonic-station-07.webp) |
| ![Sonic dispara a Robotnik y a sus robots en el espacio](imagenes/02-cosmo-fighter-robotnik-espacio.webp) | ![Combate contra el robot final de Robotnik](imagenes/05-cosmo-fighter-robot-final-robotnik.webp) |

## Cómo aplicar el parche

1. Descarga y descomprime `CosmoFighter_MD_v1.0.1_parche.zip` desde [Releases](https://github.com/Retroplayingbcn/cosmo-fighter-megadrive/releases/latest).
2. Instala [Python 3](https://www.python.org/downloads/) y, después, numpy: `python -m pip install numpy`
3. Copia tu `sonicfgt.zip` en la carpeta del parche.
4. Abre un terminal en esa carpeta y ejecuta: `python crear_rom.py sonicfgt.zip`
5. Carga `CosmoFighter_MD_v1.0.1.bin` en un cartucho flash o en un emulador de Mega Drive.

El programa comprueba el resultado y, si no coincide, no guarda nada. No apliques el `.ips` por tu cuenta: las voces se extraen de tu propia ROM en un paso aparte.

| Resultado | |
|---|---|
| Tamaño | 2.097.152 bytes |
| CRC32 | `BBE39E6C` |
| SHA-256 | `577c67dc890b1ea4d6fbbc3a5482d7892238d52a8aa1839dcaac02e6c2b9122d` |

## Controles

| Botón | Acción |
|---|---|
| Start | Empezar la partida y pausar |
| Izquierda / Derecha | Mover la nave |
| A | Disparar |
| B | Cambiar de arma |
| C | La palanca del mueble original |

## Compatibilidad y limitaciones

- La v0.07 se probó en una Mega Drive real a 60 Hz y todo funcionaba. **La v1.0.1 solo se ha probado en emulador** (Genesis Plus GX, MAME y BlastEm).
- A 50 Hz el juego va más lento. No se ha probado en una consola PAL.
- Se pierden fotogramas en las escenas más cargadas, sobre todo en la pelea final.
- Algunos colores son aproximados en las nubes del despegue, al empezar el combate con Robotnik y en el robot final.
- Mientras suena una voz falta alguna nota de la música, porque comparten canal.

La lista completa está en [KNOWN_ISSUES.md](KNOWN_ISSUES.md). ¿Has encontrado un fallo? Abre un [issue](https://github.com/Retroplayingbcn/cosmo-fighter-megadrive/issues) e indica la escena y si juegas en consola o en emulador. Una foto o un vídeo ayudan mucho.

## Compilar

En Linux (Debian/Ubuntu):

```sh
sudo apt install make python3 python3-numpy binutils-m68k-linux-gnu binutils-z80
make ROMSET=/ruta/a/sonicfgt.zip
```

El resultado, `build/CosmoFighter_MD_v1.0.1.bin`, es idéntico byte a byte al del parche.

| Carpeta | Contenido |
|---|---|
| `src/` | Capa de compatibilidad en ensamblador 68000 y driver Z80 de sonido |
| `tools/` | Parcheado, extracción de voces, tablas de paletas y pruebas en emulador |
| `parche/` | Parche IPS y script que crea la ROM |
| `diag/` | ROM de diagnóstico para consola real |
| `docs/` | [Documentación técnica](docs/README.md) |

Las opciones de compilación están en [docs/DESARROLLO.md](docs/DESARROLLO.md) y los cambios de cada versión, en [CHANGELOG.md](CHANGELOG.md).

## Créditos

Port de [Retroplayingbcn](https://www.retroplayingbcn.es), hecho con ayuda de inteligencia artificial (Claude). Ha sido imprescindible la documentación y el código de [MAME](https://www.mamedev.org/), y el trabajo de quienes encontraron y volcaron la versión en inglés de la recreativa.

## Aviso legal

SegaSonic Cosmo Fighter © SEGA 1993. Proyecto de aficionado, gratuito y sin ánimo de lucro, sin relación con SEGA ni respaldo suyo. No se distribuyen ROMs: no las pidas aquí.

## English

Unofficial Mega Drive / Genesis port of **SegaSonic Cosmo Fighter** (SEGA arcade game, 1993). It runs the original System C-2 68000 code with 106 patches, the original FM/PSG music and the original English voices. **No ROM is included**: you need your own MAME `sonicfgt` (World) set.

1. Download and unzip `CosmoFighter_MD_v1.0.1_parche.zip` from [Releases](https://github.com/Retroplayingbcn/cosmo-fighter-megadrive/releases/latest).
2. Install Python 3, then numpy: `python -m pip install numpy`
3. Copy your `sonicfgt.zip` into that folder and run `python crear_rom.py sonicfgt.zip`

Expected output: `CosmoFighter_MD_v1.0.1.bin`, 2,097,152 bytes, CRC32 `BBE39E6C`. Do not apply the `.ips` by hand: the voices are extracted from your own ROM in a separate step.

Controls: Start begins the game and pauses, Left/Right move, A fires, B changes weapon, C is the cabinet's lever.

[Gameplay video](https://youtu.be/curyT2VKQdg) · [Article (Spanish)](https://www.retroplayingbcn.es/2026/12/segasonic-cosmo-fighter-mega-drive-port.html)

v0.07 was tested on a real 60 Hz Mega Drive. v1.0.1 has only been tested on emulators so far. The game runs slower at 50 Hz.
