#!/usr/bin/env python3
"""m5eval.py ROM TABLE.bin TRACE... (v0.05.1) - colour error of the mode 5 plans over traces (plan A, or
plan C once the bg state is old enough; plan B split ignored = worst case).  Prints the share of frames
with a visible merge (a used sprite line shown with > 15 levels of error over colours 1-15) and the mean
cell-weighted error per frame; with visibility data, frames where a sprite palette covers a bg line that
is on screen."""
import sys, glob, struct
sys.path.insert(0, __file__.rsplit('/', 1)[0]); import mode5_tables as M, mode5_fuse as F
rom, tab = sys.argv[1], sys.argv[2]
recs = F.load_table(tab); R = 20                       # M5T2 (v0.05.1, v0.06) or M5T3 (v0.07, mixed lines)
dist = M.Dist(M.load_lut(rom))
de = F.DE(M.load_lut(rom)); PX = [0, 0.0, 0]; mixbad = 0; hf = 0; byscene = {}
tot = dict(f=0, miss=0, merge=0, err=0.0, bad=0, c=0)
for f in sorted(set(x for p in sys.argv[3:] for x in glob.glob(p))):
    for fr, hist in F.read_hist(f):
        bm, sm, bgl, spl = M.lines_of(fr); h = M.key_hash(bm, sm, fr['sh'], bgl, spl)
        tot['f'] += 1
        if h not in recs: tot['miss'] += 1; continue
        r = recs[h]; plan = r[0:4]; mask, x = struct.unpack('>H', r[18:20])[0], r[24] & 3
        if R == 20:
            T = struct.unpack('>H', r[16:18])[0]
            if T != 0xFFFF and fr['age'] >= T: plan = r[12:16]; tot['c'] += 1; mask, x = struct.unpack('>H', r[22:24])[0], r[24] >> 4 & 3
        owner = {}
        for s in range(4):
            if plan[s] != 0x40 and plan[s] & 0x80: owner[plan[s] & 3] = s
        if hist:                                # v0.07: real pixels of the frame (HIST traces)
            hf += 1; k = dict(bgl=bgl, spl=spl); L = F.shown(k, plan, mask, x); q = [0, 0.0, 0]
            for s in range(4):
                if not sm[s]: continue
                for i, u in enumerate(hist[1][s]):
                    if u: v = de(spl[s][i], L[plan[s] & 3][i]); q[0] += u; q[1] += u * v; q[2] += u if v > 10 else 0
            for j in range(3): PX[j] += q[j]
            b = byscene.setdefault(fr['G'] // 500 * 500, [0, 0.0, 0])
            for j in range(3): b[j] += q[j]
            if mask and (plan[x] & 3) not in {plan[s] & 3 for s in range(4) if plan[s] != 0x40 and plan[s] & 0x80} and hist[0][plan[x] & 3] & mask: mixbad += 1
        merged = False
        for s in range(4):
            if not sm[s]: continue
            m = plan[s] & 3
            shown = spl[owner[m]] if m in owner else bgl[m]
            e = dist(spl[s], shown)
            tot['err'] += e * fr['sp'][s]
            if e > M.VIS: merged = True
        if merged: tot['merge'] += 1
        if fr['vis'] is not None and any(bm[m] and (fr['vis'] >> m) & 1 for m in owner): tot['bad'] += 1
print('%s: frames %d, miss %d, plan C %d, frames with a visible merge %.1f%%, mean cell-weighted error %.0f, '
      'frames where a sprite palette covers a visible bg line %d' % (tab, tot['f'], tot['miss'], tot['c'],
      100.0 * tot['merge'] / tot['f'], tot['err'] / tot['f'], tot['bad']))
if hf:
    print('HIST frames %d: sprite pixels with dE > 10 %.2f%%, mean dE %.2f; frames where a mixed colour is also used by the bg %d' % (hf, 100.0 * PX[2] / PX[0], PX[1] / PX[0], mixbad))
    print('  by G: ' + ' '.join('%d:%.1f%%' % (g, 100.0 * b[2] / max(1, b[0])) for g, b in sorted(byscene.items())))
