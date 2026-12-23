#!/usr/bin/env python3
"""run_diag5.py <diag_v0.05.bin> <outdir> [--region ntsc-u|pal] : drives the v0.05 diagnostic ROM in
Genesis Plus GX (same core setup as run_gpgx.py): tone at the 4 rates, the DMA / music tests at
8000 Hz, HBlank groups 1-8 and the VDP/FIFO test, with a RESET in the middle (persistent counters).
Logs the RAM results per test and saves screenshots."""
import sys, os
from PIL import Image
rom, out = sys.argv[1], sys.argv[2]
region = sys.argv[sys.argv.index('--region') + 1] if '--region' in sys.argv else 'ntsc-u'
os.makedirs(out, exist_ok=True)
sys.argv = [sys.argv[0], rom, out, '--region', region, '--psg', '0']
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'run_gpgx.py')).read()
exec(src.split('while fc < a.maxframes:')[0])
T = 420 if region != 'pal' else 290            # one 5 s tone + margin, in frames
P, SN, f = [], {}, 70                          # presses (key, frame), snapshots
def press(k, n=1):
    global f
    for _ in range(n): P.append((k, f)); f += 12
SN[60] = 'menu'
for i in range(4):                             # test 1 at each rate
    if i: press('right')
    press('a'); f += T; SN[f] = 't1_rate%d' % i; press('b')
press('left', 3)
for t in range(2, 6):                          # tests 2-5 at 8000 Hz
    press('down'); press('a'); f += T; SN[f] = 't%d' % t; press('b')
press('down'); press('a'); f += 30
for g in range(8):                             # HBlank: start at 4 -> 5,6,7,8,1,2,3
    SN[f] = 'hint_g%d' % ((4 + g - 1) % 8 + 1); f += 30; press('right')
press('b'); press('down'); press('a'); f += 20; SN[f] = 'vdp'; press('b'); f += 20
RESET_AT = f; f += 90; SN[f] = 'after_reset'; end = f + 5
res = []
def state(): return dict(mode=r16(0xFF0012), play=r16(0xFF0032), tframes=r32(0xFF0018), dmacnt=r32(0xFF0020),
    dmaerr=r32(0xFF001C), hgroup=r16(0xFF0024), hovr=r32(0xFF0028), hgrps=r32(0xFF002C), rate=r32(0xFF0054) / 100,
    ratei=r16(0xFF005A), vres=''.join('%02X' % r8(0xFF0040 + i) for i in range(7)), fifo=r16(0xFF0064), late=r32(0xFF0068),
    cold=r32(0xFFFF04), resets=r32(0xFFFF08), pverr=r32(0xFFFF0C), phbovr=r32(0xFFFF10), tests=r32(0xFFFF14))
for fc in range(1, end + 1):
    for k in pad: pad[k] = 0
    for k, ff in P:
        if ff <= fc < ff + 3: pad[k] = 1
    if fc == RESET_AT: core.retro_reset()
    core.retro_run()
    if fc in SN:
        Image.fromarray(frame[0]).save(os.path.join(out, '%05d_%s.png' % (fc, SN[fc])))
        st = state(); log.write('%s fc=%d %s\n' % (SN[fc], fc, st)); res.append((SN[fc], st))
log.close()
for n, st in res: print(n, st)
