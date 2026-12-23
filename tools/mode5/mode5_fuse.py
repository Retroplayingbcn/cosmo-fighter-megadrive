#!/usr/bin/env python3
"""mode5_fuse.py ROM BASE.bin EXTRA.bin OUT.bin REPORT.txt TRACE... [--holdout PATTERN]   (v0.07, PC only)

Second pass over a mode 5 table (M5T2, mode5_tables.py): palettes that share an MD line are mixed colour by
colour.  The C-2 palettes have 15 colours but the tiles on screen use few of them (shots and flames: 4), so most
"lossy" plans of the table collide in a handful of colours only.

Input: BASE = table in use (its keys and plans are kept unless a mix is clearly better), EXTRA = table made by
mode5_tables.py from the same traces (only its keys missing in BASE are added), TRACE = MAME traces with HIST
lines (tools/mame/paltrace.lua, HIST=4, ROM built with EXPERIMENT=9).

For every key and plan (A no split, B upper part of a tight split, C settled scene) it searches all assignments of
sprite lines to MD lines plus ONE mix: sprite line x shares MD line m with its owner o, and the colours in a mask
are x's instead of o's.  Cost = sum over sprite lines of weight(s) * share of the pixels of s that use colour i *
CIELAB dE76 between the colour wanted and the colour shown (weights = the table's: mean cells + 32, x4 x4 x2 x2).
A background line only gives up colours that no on-screen tile of that palette uses in any frame of any trace
with the same background state (same used lines and colours; tiles hidden by the other plane count as used).

Output: 'M5T3' N.w 0.w | N hashes | N records of 26 bytes = the 20 of M5T2 (+18 was 0) with
  +18 mask A.w  +20 mask B.w  +22 mask C.w (bit i = colour i comes from sprite line x; 0 = no mix)
  +24 x of A (b0-1), B (b2-3), C (b4-5)
  +25 0x80 | v*2 = double split (TIGHT2): above the tight split u uses v's line and v only below; 0 = none"""
import sys, os, glob, struct, itertools, fnmatch, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mode5_tables as M

LEVELS = [0, 52, 87, 116, 144, 172, 206, 255]     # MD DAC levels as MAME shows them
MIN_GAIN = 0.10                                   # a plan is replaced only if the cost drops by this share
MIN_HIST = 4                                      # HIST frames needed for a key
PROTECT = 0.015                                   # plan B mix: t gives up only colours with < 1.5 % of its pixels
TIGHT2 = {0x3A88692F: 0}                          # key -> v: Sonic station ending, friends 3 (bear, fox) above the ship
PIXW = {0x3D2AE862}                               # v1.0: keys weighted by visible pixels (title: the small SEGA logo against the 1-frame shine)

class DE:
    def __init__(self, lut): self.lut = lut; self.memo = {}
    @staticmethod
    def lab(c):
        f = lambda v: v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4
        r, g, b = [f(LEVELS[x] / 255) for x in c]
        t = [(.4124 * r + .3576 * g + .1805 * b) / .95047, .2126 * r + .7152 * g + .0722 * b, (.0193 * r + .1192 * g + .9505 * b) / 1.08883]
        x, y, z = [v ** (1 / 3) if v > .008856 else 7.787 * v + 16 / 116 for v in t]
        return 116 * y - 16, 500 * (x - y), 200 * (y - z)
    def __call__(self, a, b):
        p, q = self.lut[a & 0x7FFF], self.lut[b & 0x7FFF]
        if p == q: return 0.0
        if (p, q) not in self.memo: self.memo[p, q] = sum((u - v) ** 2 for u, v in zip(self.lab(p), self.lab(q))) ** .5
        return self.memo[p, q]

def read_hist(fn):
    """[(frame dict of mode5_tables.read_trace, (bg masks, counts) or None)]"""
    H, fcs = {}, []
    for l in open(fn):
        if l[0] == 'F': fcs.append(int(l.split()[1]))
        elif l[0] == 'H':
            t = l.split(); H[int(t[1])] = ([int(x, 16) for x in t[2:6]], [[int(y) for y in x.split(',')] for x in t[6:10]])
    return [(fr, H.get(fc)) for fc, fr in zip(fcs, M.read_trace(fn))]

def load_table(fn):
    d = open(fn, 'rb').read(); n = struct.unpack('>H', d[4:6])[0]; R = {b'M5T2': 20, b'M5T3': 26}[d[:4]]
    hs = struct.unpack('>%dI' % n, d[8:8 + 4 * n]); o = 8 + 4 * n
    return {h: d[o + i * R:o + i * R + R].ljust(26, b'\0') for i, h in enumerate(hs)}

def owners(plan): return {plan[s] & 3: s for s in range(4) if plan[s] != 0x40 and plan[s] & 0x80}

def shown(k, plan, mask, x):
    """colours 1-15 of the 4 MD lines"""
    own = owners(plan); out = []
    for m in range(4):
        p = list(k['spl'][own[m]] if m in own else k['bgl'][m])
        if mask and plan[x] & 3 == m: p = [k['spl'][x][i] if mask >> (i + 1) & 1 else p[i] for i in range(15)]
        out.append(p)
    return out

def cost(k, w, share, plan, mask, x, de, only=None):
    L = shown(k, plan, mask, x)
    return sum(w[s] * share[s][i] * de(k['spl'][s][i], L[plan[s] & 3][i]) for s in (only or range(4)) if k['sm'][s] for i in range(15) if share[s][i])

def search(k, w, share, free, bgused, de, fixed=None, group=None):
    """best (cost, plan, mask, x).  free = MD lines a sprite palette may own.  group (plan B): sprite lines shown
    in the upper part of the split line; fixed = {s: line}"""
    used = [s for s in range(4) if k['sm'][s]]
    e = {}                                      # e[s][(kind, src)][i] = weighted error of s if colour i comes from src
    src = [('s', s) for s in used] + [('b', m) for m in range(4)]
    for s in used:
        for q in src:
            pal = k['spl'][q[1]] if q[0] == 's' else k['bgl'][q[1]]
            e[s, q] = [w[s] * share[s][i] * de(k['spl'][s][i], pal[i]) if share[s][i] else 0.0 for i in range(15)]
    best = None
    for combo in itertools.product(range(4), repeat=len(used)):
        asg = dict(zip(used, combo))
        if fixed and any(asg.get(s, l) != l for s, l in fixed.items()): continue
        lines = []                              # per line: list of options (cost, owner or None, mixed cost, mask, x)
        for m in range(4):
            on = [s for s in used if asg[s] == m]
            if not on: continue
            opts = []
            cand = [('s', o) for o in on] if m in free else [('b', m)]
            if group and m == group[1]: cand = [('s', group[0])]
            for q in cand:
                base = [sum(e[s, q][i] for s in on) for i in range(15)]; c0 = sum(base); mix = (c0, 0, 0)
                for x in on:
                    if q == ('s', x): continue
                    alt = [sum(e[s, ('s', x)][i] for s in on) for i in range(15)]
                    mk = sum(1 << (i + 1) for i in range(15) if alt[i] < base[i] - 1e-9 and (q[0] == 's' or not bgused[m] >> (i + 1) & 1) and not (group and m == group[1] and share[group[0]][i] >= PROTECT))
                    c = sum(alt[i] if mk >> (i + 1) & 1 else base[i] for i in range(15))
                    if c < mix[0] - 1e-9: mix = (c, mk, x)
                opts.append((c0, q[1] if q[0] == 's' else None, mix, m))
            lines.append(opts)
        # one mix in total: best plain option per line, then the line that gains most with a mix
        plain = [min(o, key=lambda t: t[0]) for o in lines]; tot = sum(t[0] for t in plain)
        pick = (tot, None, None)
        for j, o in enumerate(lines):
            b = min(o, key=lambda t: t[2][0])
            if tot - plain[j][0] + b[2][0] < pick[0] - 1e-9: pick = (tot - plain[j][0] + b[2][0], j, b)
        if best is None or pick[0] < best[0] - 1e-9:
            ch = [pick[2] if j == pick[1] else t for j, t in enumerate(plain)]; own = {t[3]: t[1] for t in ch}
            plan = bytes(0x40 if s not in asg else asg[s] | (0x80 if own[asg[s]] == s else 0) for s in range(4))
            best = (pick[0], plan, pick[2][2][1] if pick[2] else 0, pick[2][2][2] if pick[2] else 0)
    return best

def collect(files):
    A, bgpal = {}, collections.defaultdict(int)
    for f in files:
        for fr, h in read_hist(f):
            bm, sm, bgl, spl = M.lines_of(fr); key = M.key_hash(bm, sm, fr['sh'], bgl, spl)
            a = A.setdefault(key, dict(bm=bm, sm=sm, bgl=bgl, spl=spl, sh=fr['sh'], n=0, cells=[0] * 4, use=[[0] * 15 for _ in range(4)],
                                       nh=0, vis=0, g=[1 << 30, 0]))
            a['n'] += 1; a['g'] = [min(a['g'][0], fr['G']), max(a['g'][1], fr['G'])]; a['vis'] |= fr['vis'] or 0
            for s in range(4): a['cells'][s] += fr['sp'][s]
            if h:
                a['nh'] += 1
                sig = tuple(bgl[m] if bm[m] else None for m in range(4))
                for m in range(4): bgpal[sig, m] |= h[0][m]         # per bg state, over all keys and traces
                for s in range(4):
                    for i in range(15): a['use'][s][i] += h[1][s][i]
    return A, bgpal

def main():
    args = sys.argv[1:]; hold = None
    if '--holdout' in args: i = args.index('--holdout'); hold = args[i + 1]; del args[i:i + 2]
    rom, base, extra, out, rep = args[:5]
    files = sorted(set(f for p in args[5:] for f in glob.glob(p)))
    train = [f for f in files if not (hold and fnmatch.fnmatch(f, hold))]
    de = DE(M.load_lut(rom)); A, bgpal = collect(train)
    T = {h: bytearray(r) for h, r in load_table(base).items()}; nb = len(T)
    for h, r in load_table(extra).items(): T.setdefault(h, bytearray(r))
    R = open(rep, 'w'); R.write('%d traces, base %d keys, +%d new keys\n' % (len(train), nb, len(T) - nb))
    nmix = 0
    for h, k in sorted(A.items(), key=lambda t: -t[1]['n']):
        if h not in T or k['nh'] < MIN_HIST or k['sh']: continue
        r = T[h]; w = [(k['cells'][s] / k['n'] + M.ALLOC_FLOOR) * M.ALLOC_PRIO[s] if k['sm'][s] else 0 for s in range(4)]
        if h in PIXW: w = [sum(us) / k['nh'] for us in k['use']]
        share = [[u / (sum(us) or 1) for u in us] for us in k['use']]; sig = tuple(k['bgl'][m] if k['bm'][m] else None for m in range(4)); bgused = [bgpal[sig, m] for m in range(4)]
        if h in TIGHT2 and r[11]: r[25] = 0x80 | TIGHT2[h] * 2
        for name, off, moff, lossy in (('A', 0, 18, 1), ('C', 12, 22, 8), ('B', 4, 20, 4)):
            if name == 'C' and r[16:18] == b'\xff\xff' or name == 'B' and not (r[8] != 0xFF and r[11]): continue
            old = bytes(r[off:off + 4]); own = owners(old)
            free = set(own) | {m for m in range(4) if name != 'C' and not k['bm'][m] and not k['vis'] >> m & 1 and not bgused[m]}
            if name == 'B':                     # tight split: t (+ u) above in line m, s below keeps its exact colours
                s, t, u = r[8], r[9], (r[11] >> 1) & 3; m = old[t] & 3
                k2 = dict(k, sm=[x and i != s for i, x in enumerate(k['sm'])]); o2 = bytes(0x40 if i == s else c for i, c in enumerate(old))
                c0 = cost(k2, w, share, o2, 0, 0, de); b = search(k2, w, share, set(own), bgused, de, fixed={t: m, u: m}, group=(t, m))
                if b: b = (b[0], bytes(old[s] if i == s else c for i, c in enumerate(b[1])), b[2], b[3])
            else: c0 = cost(k, w, share, old, 0, 0, de); b = search(k, w, share, free, bgused, de)
            if c0 < 1e-6 or not b or b[0] > (1 - MIN_GAIN) * c0: continue
            if h in PIXW and name == 'A': r[8] = r[9] = 0xFF       # one plan, no H-int split needed any more
            r[off:off + 4] = b[1]; r[moff:moff + 2] = struct.pack('>H', b[2]); sh = {'A': 0, 'B': 2, 'C': 4}[name]
            r[24] = r[24] & ~(3 << sh) | b[3] << sh; nmix += 1
            if b[0] < 1e-6: r[10] &= ~lossy
            R.write('%08X %s n=%d G=%d-%d cost %.0f -> %.0f  %s -> %s mask=%04X x=%d bgused=%s\n' % (h, name, k['n'], k['g'][0], k['g'][1], c0, b[0], old.hex(), b[1].hex(), b[2], b[3],
                    ','.join('%04X' % v for v in bgused)))
    hs = sorted(T)
    open(out, 'wb').write(b'M5T3' + struct.pack('>HH', len(hs), 0) + b''.join(struct.pack('>I', h) for h in hs) + b''.join(bytes(T[h]) for h in hs))
    R.write('plans changed: %d; table %d keys, %d bytes\n' % (nmix, len(hs), 8 + 30 * len(hs))); R.close()
    print(open(rep).read().split('\n')[0], '|', open(rep).read().strip().split('\n')[-1])

if __name__ == '__main__': main()
