#!/usr/bin/env python3
"""ch6_lost.py LOG : FM channel 6 notes hidden by the DAC (v0.05 analysis).  LOG from
tools/mame/ch6_notes.lua (MAME genesis, YM2612 writes on the Z80 bus: reg 0x28 key events of ch6,
reg 0x2B DAC enable).  Classifies every ch6 note (key-on -> key-off) against the DAC-on intervals."""
import sys
ev = [l.split() for l in open(sys.argv[1])]
dac = False; dacon = []; notes = []; cur = None; t0 = None
for fc, k, v in ev:
    fc = int(fc); v = int(v, 16)
    if k == 'D':
        on = bool(v & 0x80)
        if on and not dac: t0 = fc
        if not on and dac: dacon.append((t0, fc))
        dac = on
    elif v & 0xF0:
        if cur is None: cur = fc
    elif cur is not None:
        notes.append((cur, fc)); cur = None
inside = lambda t: any(x <= t < y for x, y in dacon)
c = dict(full=0, start=0, end=0, spans=0, clear=0)
for a, b in notes:
    covered = sum(max(0, min(b, y) - max(a, x)) for x, y in dacon)
    if covered == 0: c['clear'] += 1
    elif covered >= b - a: c['full'] += 1
    elif inside(a) and not inside(b - 1): c['start'] += 1
    elif inside(b - 1) and not inside(a): c['end'] += 1
    else: c['spans'] += 1
print('voices (DAC on) %d, ch6 notes %d: never masked %d, fully masked (lost) %d, start masked but still held when the DAC '
      'turns off %d, end cut %d, spanning a whole voice %d' % (len(dacon), len(notes), c['clear'], c['full'], c['start'], c['end'], c['spans']))
