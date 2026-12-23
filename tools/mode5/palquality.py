#!/usr/bin/env python3
"""palquality.py ROM TRACE... : colour error of the sprite palettes actually shown, per frame, from
allocation traces with MD_SRC (tools/gpgx/run_gpgx.py --trace).  Independent of game desync (each
frame is judged against its own C-2 palettes).  For every used C-2 sprite line s:
    shown = the 15 colours of the MD line it was given (MD_SRC); 0 if s is the lower half of an
    active H-int split (it gets its own colours below the split line)
    err(s) = sum over colours 1-15 of |dR|+|dG|+|dB| in MD levels (COLOR_LUT of the ROM)
Reports cell-weighted mean error per colour, and % of sprite cells / frames shown with a visible
error (mean > 1 MD level per colour)."""
import sys, glob, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mode5_tables import load_lut, Dist
lut = load_lut(sys.argv[1]); dist = Dist(lut)
for f in sys.argv[2:]:
    pals = {}; cells = vis_cells = 0; err_sum = 0.0; pw_sum = pw_err = 0.0; frames = vis_frames = split_frames = 0
    for l in open(f):
        t = l.split()
        if t[0] == 'P': pals[int(t[1])] = tuple(int(t[2][i:i + 4], 16) for i in range(0, 512, 4)); continue
        if len(t) < 12: continue
        pw = pals[int(t[3])]; sp = [int(x) for x in t[5].split(',')]
        asg = [int(x) for x in t[8].split(',')]; ss, st = int(t[9]), int(t[10]); src = [int(x) for x in t[11].split(',')]
        frames += 1; fv = False
        if ss >= 0: split_frames += 1
        for s in range(4):
            if sp[s] == 0: continue
            mine = pw[64 + s * 16 + 1:64 + s * 16 + 16]
            if ss == 2 * s:
                e = 0
            else:
                m = (asg[s] & 6) // 2
                o = src[m] // 2 if src[m] < 0x200 else 64 + (src[m] - 0x200) // 2   # PAL_SHADOW byte offset -> trace word index
                e = dist(mine, pw[o + 1:o + 16])
            cells += sp[s]; err_sum += sp[s] * e / 15.0
            wp = (sp[s] + 32) * (4, 4, 2, 2)[s]; pw_sum += wp; pw_err += wp * e / 15.0
            if e > 15: vis_cells += sp[s]; fv = True
        vis_frames += fv
    print('%s: frames %d  prio-weighted err %.3f  mean err/colour %.3f levels  visible: %.2f%% of sprite cells, %.2f%% of frames  split frames %.2f%%' % (
        os.path.basename(f), frames, pw_err / max(1, pw_sum), err_sum / max(1, cells), 100.0 * vis_cells / max(1, cells), 100.0 * vis_frames / max(1, frames), 100.0 * split_frames / max(1, frames)))
