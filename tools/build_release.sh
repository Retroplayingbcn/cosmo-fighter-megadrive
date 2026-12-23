#!/bin/sh
# build_release.sh [ROMSET] : builds the ROM set into build/release/v<VERSION>/ (stops on the first failure).
#   CosmoFighter_MD_v${V}.bin                    mode 5 (precomputed palettes + H-int only where planned), 8000 Hz, YM queue
#   CosmoFighter_MD_v${V}_mode4.bin              mode 4 (v0.04 dynamic allocator + H-int split), for comparison
#   CosmoFighter_MD_v${V}_stable_mode3.bin       mode 3: no H-int at all (safe alternative)
#   CosmoFighter_MD_v${V}_maxfidelity_16k.bin    mode 5, voices 16000 Hz, 4 MiB (no YM queue: 16 kHz leaves no Z80 time)
#   CosmoFighter_MD_v${V}_pal_experimental.bin   mode 5 + PAL compensation (6 game frames per 5 VBlanks at 50 Hz)
#   CosmoFighter_MD_v${V}_sin_atenuacion.bin     mode 5 without music ducking (DUCK_TL=0), hardware sound test
#   (v0.05.1: default DUCK_TL 8 = about half the v0.05 attenuation)
#   CosmoFighter_MD_v${V}_musica_como_v007.bin   mode 5 with the v0.05.1-v0.07 ducking (DUCK_TL=8; v1.0 uses 4)
# v0.06 (hardware investigation of the thin reddish line, same mode 5 tables as the main ROM):
#   CosmoFighter_MD_v${V}_mode5_sin_hblank.bin   variant A: mode 5 plan A only, no H-int palette split
#   CosmoFighter_MD_v${V}_diag_C_solo_cambios.bin variant C: H-int writes only the colours that change (2 per HBlank)
#   CosmoFighter_MD_v${V}_diag_D_marca_linea.bin  variant D: magenta band (display off) on the lines the H-int writes
#   (variant B = the main ROM)
set -e
V=$(sed -n "s/^VERSION ?= //p" Makefile)
RS=${1:-roms/sonicfgt.zip}
R=build/release/v${V}; mkdir -p $R
b() { name=$1; shift; make -s clean-compat; make -s ROMSET=$RS "$@" >/dev/null; cp build/CosmoFighter_MD_v${V}.bin $R/$name; echo "built $name ($*)"; }
b CosmoFighter_MD_v${V}_mode4.bin ALLOC_MODE=4
b CosmoFighter_MD_v${V}_stable_mode3.bin ALLOC_MODE=3
b CosmoFighter_MD_v${V}_pal_experimental.bin PALCOMP=2
b CosmoFighter_MD_v${V}_sin_atenuacion.bin DUCK_TL=0
b CosmoFighter_MD_v${V}_musica_como_v007.bin DUCK_TL=8
b CosmoFighter_MD_v${V}_mode5_sin_hblank.bin M5_SPLIT=0
b CosmoFighter_MD_v${V}_diag_C_solo_cambios.bin HDIAG=1
b CosmoFighter_MD_v${V}_diag_D_marca_linea.bin HDIAG=2
make -s clean-sound; b CosmoFighter_MD_v${V}_maxfidelity_16k.bin VOICE_RATE=16000 ROM4M=1
make -s clean-sound; b CosmoFighter_MD_v${V}.bin
cp build/CosmoFighter_MD_v${V}.ips build/CosmoFighter_MD_v${V}_code.ips $R/
(cd $R && sha256sum *.bin *.ips > SHA256SUMS)
cat $R/SHA256SUMS
