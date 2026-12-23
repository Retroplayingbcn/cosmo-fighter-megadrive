#!/usr/bin/env python3
"""build_diag.py <outdir> : builds CosmoFighter_MD_diag_v0.05.bin (no game data).
Font from a system font, four 440 Hz test tones (8000, 11025, 12000 and 16000 Hz, 5 s each)
and a DMA test pattern are generated here.  The Z80 player is src/z80_driver.s
(PACE_TIMED), twice: with the v0.05 YM queue (YMQ=1, used at 8000-12000 Hz as in the port
builds) and without it (YMQ=0, 16000 Hz, as the 16 kHz variant)."""
import sys, os, subprocess, math, struct, random
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
out = os.path.abspath(sys.argv[1]); os.makedirs(out, exist_ok=True)
run = lambda *c: subprocess.run(c, check=True)
run('python3', os.path.join(here, 'mkfont.py'), os.path.join(out, 'font.bin'))
TONE = 0x020000
RATES = [8000, 11025, 12000, 16000]
tones, addr, table, inc = bytearray(), TONE, '', ''
for r in RATES:
    n = r * 5
    t = bytes(128 + int(round(100 * math.sin(2 * math.pi * 440 * i / r))) for i in range(n))
    table += '        .byte 0x%02x,0x%02x,0x%02x, 0x%02x,0x%02x,0x%02x   ; tone %d Hz\n' % (
        addr & 255, addr >> 8 & 255, addr >> 16, n & 255, n >> 8 & 255, n >> 16, r)
    tones += t; addr += n
assert addr <= 0x7FF00
open(os.path.join(out, 'tone.bin'), 'wb').write(tones)
open(os.path.join(out, 'z80_table.inc'), 'w').write(table)
rnd = random.Random(1234)
open(os.path.join(out, 'pattern.bin'), 'wb').write(bytes(rnd.randrange(256) for _ in range(4096)))
for name, q in (('z80q.bin', 1), ('z80n.bin', 0)):
    o = os.path.join(out, name[:-4] + '.o')
    run('z80-unknown-coff-as', '--defsym', 'PACE_TIMED=1', '--defsym', 'YMQ=%d' % q, '-I', out, '-o', o,
        os.path.join(root, 'src', 'z80_driver.s'))
    run('z80-unknown-coff-objcopy', '-O', 'binary', o, os.path.join(out, name))
    d = open(os.path.join(out, name), 'rb').read(); assert len(d) <= 0x2000
    open(os.path.join(out, name), 'wb').write(d + bytes(0x2000 - len(d)))
def pace(clk, rate, q):
    base = 168 + 52 * q
    P = clk / rate - 3; b = int((P - base) // 13)
    assert b >= 1, (rate, q)
    return b, min(255, round(((P - base) - 13 * b) / 12 * 256))
for r in RATES:
    q = 1 if r <= 12000 else 0
    dn, fn = pace(3579545, r, q); dp, fp = pace(3546895, r, q)
    inc += '        .long %d\n        .byte %d, 0, %d, %d, %d, %d\n        .word %d\n' % (r * 5, 1 - q, dn, fn, dp, fp, r)
open(os.path.join(out, 'tones.inc'), 'w').write(inc)
run('m68k-linux-gnu-as', '-m68000', '-I', out, '-a=' + os.path.join(out, 'diag.lst'),
    '-o', os.path.join(out, 'diag.o'), os.path.join(here, 'diag.s'))
run('m68k-linux-gnu-ld', '-Ttext=0', '-e', '0', '-o', os.path.join(out, 'diag.elf'), os.path.join(out, 'diag.o'))
run('m68k-linux-gnu-objcopy', '-O', 'binary', os.path.join(out, 'diag.elf'), os.path.join(out, 'diag.raw'))
rom = bytearray(open(os.path.join(out, 'diag.raw'), 'rb').read())
assert len(rom) == 0x80000, hex(len(rom))
assert rom[0x100:0x110] == b'SEGA MEGA DRIVE ' and rom[0x1F0:0x1F3] == b'JUE', 'header layout'
assert struct.unpack('>I', rom[0x1A4:0x1A8])[0] == 0x7FFFF
assert rom[TONE:TONE + len(tones)] == tones
s = sum(struct.unpack('>%dH' % ((len(rom) - 0x200) // 2), rom[0x200:])) & 0xFFFF
rom[0x18E:0x190] = struct.pack('>H', s)
p = os.path.join(out, 'CosmoFighter_MD_diag_v0.05.bin'); open(p, 'wb').write(rom)
print(p, 'checksum %04X' % s, 'tones', [r for r in RATES], 'end 0x%X' % addr)
