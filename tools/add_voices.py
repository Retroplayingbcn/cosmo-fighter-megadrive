#!/usr/bin/env python3
"""add_voices.py <rebuild_dir> <rom.bin>

Second step of the data-free distribution: CosmoFighter_MD_v0.0x_code.ips carries only
the port's own code and tables (no arcade data).  This script takes the uPD7759 ROM of
the user's own sonicfgt set (rebuild_dir = output folder of tools/rebuild_rom.py, with
sonicfgt_upd7759.bin and sonicfgt_68k.bin), decodes the samples exactly as `make` does
(tools/upd7759_extract.py + tools/build_sound.py), checks that the Z80 table already in
the ROM points at the same places, writes the PCM into the two ROM gaps and fixes the
header checksum.  The result is byte-identical to the `make` build.
"""
import os, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))
src, rom_path = sys.argv[1], sys.argv[2]
rate = sys.argv[sys.argv.index('--rate') + 1] if '--rate' in sys.argv else '8000'        # v0.04: Makefile VOICE_RATE
interp = sys.argv[sys.argv.index('--interp') + 1] if '--interp' in sys.argv else 'sinc'  # v0.04: Makefile VOICE_INTERP
rom = bytearray(open(rom_path, 'rb').read())
assert len(rom) == 0x200000, 'expects the 2 MiB patched ROM'
with tempfile.TemporaryDirectory() as t:
    subprocess.run([sys.executable, '-I', os.path.join(here, 'upd7759_extract.py'),
                    os.path.join(src, 'sonicfgt_upd7759.bin'), os.path.join(src, 'sonicfgt_68k.bin'), t,
                    '--pcm-rate', rate, '--interp', interp], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, '-I', os.path.join(here, 'build_sound.py'),
                    os.path.join(t, 'pcm_md.json'), os.path.join(t, 'pcm_md.bin'), t], check=True, stdout=subprocess.DEVNULL)
    # Z80 table (TABLE = Z80 0x1F10, image at ROM 0x0A0000): 32 x (addr24 LE, len24 LE)
    want = bytearray()
    for line in open(os.path.join(t, 'z80_table.inc')):
        line = line.split(';')[0].strip()
        if line.startswith('.byte'):
            want += bytes(int(v, 0) for v in line[5:].split(','))
    have = rom[0x0A0000 + 0x1F10: 0x0A0000 + 0x1F10 + len(want)]
    if have != want:
        sys.exit('Z80 sample table in the ROM does not match these samples (different uPD ROM?)')
    for addr, name in ((0x0A2000, 'pcm_region0.bin'), (0x180000, 'pcm_region1.bin')):
        d = open(os.path.join(t, name), 'rb').read()
        assert all(b == 0 for b in rom[addr:addr + len(d)]), 'gap at %06X is not empty' % addr
        rom[addr:addr + len(d)] = d
s = 0
for i in range(0x200, len(rom), 2):
    s = (s + (rom[i] << 8 | rom[i + 1])) & 0xFFFF
rom[0x18E:0x190] = s.to_bytes(2, 'big')
open(rom_path, 'wb').write(rom)
print('voices added, checksum %04X' % s)
