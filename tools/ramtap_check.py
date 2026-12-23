#!/usr/bin/env python3
"""ramtap_check.py WTAP.txt... : game-code writes into the compat RAM (FF0500-FF0FFF) from the MAME write
tap (sync_capture.lua WTAP=), minus the shadows the patches redirect on purpose:
SH_IO/SH_PROT/SH_CTRL/SH_UPD (FF0580-FF05A7, retargeted I/O operands) and PAL_SHADOW (FF0600-FF09FF,
palette RAM base).  Anything else is a real collision with the compat layer."""
import sys, collections
for f in sys.argv[1:]:
    exp = bad = 0; badset = collections.Counter(); frames = '?'
    for l in open(f):
        if l.startswith('GAMEWRITE'):
            a = int(l.split()[1], 16)
            if 0xFF0580 <= a < 0xFF05A8 or 0xFF0600 <= a < 0xFF0A00: exp += 1
            else: bad += 1; badset[l.split()[1] + ' PC ' + l.split()[-1]] += 1
        elif l.startswith('VIOLATIONS'): frames = l.split('frames=')[1].strip()
    print('%s: frames %s  expected shadow writes %d  unexpected %d %s' % (f, frames, exp, bad, dict(badset.most_common(5))))
