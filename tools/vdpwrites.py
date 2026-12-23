#!/usr/bin/env python3
"""vdpwrites.py VDPLOG.txt (v0.06) - classify the VDP port writes of tools/mame/sync_capture.lua VDPLOG= by
target (register / VRAM / CRAM / VSRAM / DMA start) and by raster position: writes with the V counter in the
active area (0-223) are listed per kind, PC and H counter, so CRAM writes in active display (CRAM dots) and
register writes mid-screen stand out.  usage: vdpwrites.py LOG [--detail]"""
import sys, collections
pend = None; code = 0; addr = 0
cnt = collections.Counter(); act = collections.Counter(); hpos = collections.defaultdict(collections.Counter)
regs_mid = collections.Counter(); det = []
for l in open(sys.argv[1]):
    t = l.split()
    if len(t) < 7: continue
    G = int(t[0][1:]); v = int(t[2][1:]); h = int(t[3][1:]); pc = t[4]; off = int(t[5], 16); w = int(t[6], 16)
    active = v < 224
    if off >= 4:
        if pend is not None:
            code = (pend >> 14) | ((w >> 2) & 0x3C); addr = (pend & 0x3FFF) | ((w & 3) << 14)
            k = 'DMA cmd' if code & 0x20 else 'addr set'
            pend = None
        elif (w & 0xC000) == 0x8000:
            k = 'reg %02d' % ((w >> 8) & 0x1F)
            if active: regs_mid[(k, '%04X' % w, pc)] += 1
        else:
            pend = w; continue
    else:
        tgt = {1: 'VRAM', 3: 'CRAM', 5: 'VSRAM'}.get(code & 0xF, 'code%X' % code)
        k = 'data ' + tgt
        if tgt == 'CRAM' and active and len(det) < 200: det.append((G, v, h, pc, addr, w))
        addr = (addr + 2) & 0xFFFF
    cnt[k] += 1
    if active:
        act[(k, pc)] += 1; hpos[k][h // 16 * 16] += 1
print('writes by kind (all):', dict(cnt))
print('\nwrites with V in the active area (0-223), by kind and PC:')
for (k, pc), n in sorted(act.items(), key=lambda x: -x[1])[:40]: print('  %-12s %s %d' % (k, pc, n))
print('\nH counter histogram (bucket of 16) of active-area writes:')
for k in sorted(hpos): print('  %-12s %s' % (k, ' '.join('%02X:%d' % (b, n) for b, n in sorted(hpos[k].items()))))
print('\nregister writes in the active area:')
for (k, w, pc), n in sorted(regs_mid.items(), key=lambda x: -x[1]): print('  %s %s %s %d' % (k, w, pc, n))
if '--detail' in sys.argv:
    print('\nfirst CRAM data writes in the active area (G v h pc addr data):')
    for d in det: print('  G%d v%d h%02X %s %04X %04X' % d)
