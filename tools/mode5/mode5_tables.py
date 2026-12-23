#!/usr/bin/env python3
"""mode5_tables.py - offline palette-assignment tables for ALLOC_MODE 5 (phase 5).

Runs on the PC only (never on the Mega Drive).  Input: palette-allocation traces of the MD build
(tools/mame/paltrace.lua in MAME, tools/gpgx/run_gpgx.py --trace in Genesis Plus GX; same format),
from several runs (seeds / inputs / emulators).  For every distinct allocation key
    (used bg lines, used sprite lines, display blank, colours 1-15 of every used line)
it aggregates the sprite usage of all frames with that key, and solves the assignment of the 4
C-2 sprite lines to the 4 MD lines exactly (exhaustive search, at most 4^4 x owners):
    cost = sum over sprite lines s: weight(s) * dist(s, palette shown in its MD line)
    weight(s) = (mean cells(s) + ALLOC_FLOOR) * ALLOC_PRIO[s]     (same weights as the runtime)
    dist = sum over colours 1-15 of |dR|+|dG|+|dB| of the MD CRAM colours (3-bit levels, from the
           ROM's COLOR_LUT), i.e. the error actually visible on the MD.
If the best plan still shows a visible merge (a line > VIS), it also stores the best H-int split pair
(s follows t's line below the split), used at run time only when the pair is vertically apart.

Output: binary table (big-endian) for the ROM, and a text report.
    'M5T2' N.w pad.w | N x hash.l (sorted) | N x record 20 bytes:
    +0..3 plan A, per sprite line s: bit7 = s loads its palette into the line, bits 0-1 = MD line;
          0x40 = line unused (-> MD line 0, as the runtime)
    +4..7 plan B (same coding; only if +8 != 0xFF): s follows t's line below the H-int split
    +8 split s (0xFF none) +9 split t +10 flags (b0 plan A lossy, b1 more palettes than lines,
    b2 plan B lossy, b3 plan C lossy) +11 0
    +12..15 plan C (v0.05.1; same coding): used instead of plans A/B once the bg state has lasted
          T game frames (BG_AGE >= T): bg lines seen on screen only while the state was younger
          (fully covered afterwards) may then take a sprite palette
    +16 T.w (0xFFFF = no plan C) +18 0.w
v0.05.1: traces of MAME carry the visible bg lines (VIS); a bg line never seen under a key does not
own its MD line in plan A either.
v0.06: the reverse case too: a bg line that the screen shows (VIS) while the game's bg scan (BG_USE) does
not count it yet (stale scan during a scene change: station, launch, robot) is owned in every plan, so no
sprite palette is loaded over it (flash of wrong colours for 5-30 frames in v0.05.1).  STALE_VIS=0 = old.
Hash (mirrored by the 68000, Fletcher-like): a = mask, b = 0x5A5A1234; for each used bg line m, then
each used sprite line s, for colours 1..15: a = rol32(a, 5) + word; b = b + a; hash = a ^ rol32(b, 16)
(a plain rotate-xor/add hash collided on real data: mostly-zero palettes).  mask = bgmask<<5 | sprmask<<1 | blank (bit m = line m).

usage: mode5_tables.py ROM OUT.bin REPORT.txt TRACE... [--holdout PATTERN]"""
import sys, glob, collections, itertools, struct, fnmatch

ALLOC_FLOOR = 32
ALLOC_PRIO = [4, 4, 2, 2]

def load_lut(rom):
    d = open(rom, 'rb').read()[0x090000:0x090000 + 65536]
    out = []
    for i in range(32768):
        w = (d[2 * i] << 8) | d[2 * i + 1]
        out.append(((w >> 1) & 7, (w >> 5) & 7, (w >> 9) & 7))
    return out

def read_trace(fn):
    pals, frames = {}, []
    for l in open(fn):
        t = l.split()
        if not t: continue
        if t[0] == 'P':
            pals[int(t[1])] = tuple(int(t[2][i:i + 4], 16) for i in range(0, 512, 4))
        elif t[0] == 'F':
            bg = [int(x) for x in t[4].split(',')]; sp = [int(x) for x in t[5].split(',')]
            vis = int(t[11], 16) if len(t) > 11 and ',' not in t[11] else None      # v0.05.1: visible bg lines (MAME; GPGX puts SPR_MAP here)
            frames.append(dict(G=int(t[2]), pw=pals[int(t[3])], bg=bg, sp=sp, sh=int(t[6]), sep=int(t[7], 16), vis=vis))
    return add_ages(frames)

def add_ages(frames):
    """v0.05.1: age of every frame = frames since the bg state (used bg lines + their colours 1-15)
    last changed in this run.  The runtime counts the same in game frames (BG_AGE), which never run
    ahead of the VBlank-based count here, so a threshold taken from these ages is reached later on the MD."""
    sig, age = None, 0
    for fr in frames:
        bm, sm, bgl, spl = lines_of(fr)
        s = (tuple(bm), tuple(bgl[m] for m in range(4) if bm[m]))
        if s != sig: sig, age = s, 0
        else: age += 1
        fr['age'] = age
    return frames

def lines_of(fr):
    pw = fr['pw']
    bm = [b > 0 for b in fr['bg']]; sm = [s > 0 for s in fr['sp']]
    bgl = [pw[m * 16 + 1:m * 16 + 16] for m in range(4)]
    spl = [pw[64 + s * 16 + 1:64 + s * 16 + 16] for s in range(4)]
    return bm, sm, bgl, spl

def rol32(h, n): return ((h << n) | (h >> (32 - n))) & 0xFFFFFFFF

def key_hash(bm, sm, sh, bgl, spl):
    a = sum(1 << (5 + m) for m in range(4) if bm[m]) | sum(1 << (1 + s) for s in range(4) if sm[s]) | sh
    b = 0x5A5A1234
    ws = [w for m in range(4) if bm[m] for w in bgl[m]] + [w for s in range(4) if sm[s] for w in spl[s]]
    for w in ws:
        a = (rol32(a, 5) + w) & 0xFFFFFFFF
        b = (b + a) & 0xFFFFFFFF
    return a ^ rol32(b, 16)

class Dist:
    def __init__(self, lut): self.lut = lut; self.memo = {}
    def __call__(self, a, b):
        k = (a, b)
        if k not in self.memo:
            d = 0
            for x, y in zip(a, b):
                p, q = self.lut[x & 0x7FFF], self.lut[y & 0x7FFF]
                d += abs(p[0] - q[0]) + abs(p[1] - q[1]) + abs(p[2] - q[2])
            self.memo[k] = d
        return self.memo[k]

AGE_MARGIN = 1.15           # plan C threshold T = last age at which the line was seen x 1.15 + 30
AGE_PAD = 30
REC = 20                    # record bytes (M5T2)
STALE_SHARE = 0.25          # v0.06: min share of visibility frames with the stale line to reserve it
STALE_VIS = int(__import__("os").environ.get("STALE_VIS", "1"))              # v0.06: visible-but-unscanned bg lines stay owned
TIGHT = {0x3A88692F: (1, 2, 3, 3)}   # v0.06: key -> (s below, t above, u merged above, MD line)
VIS_MIN = 8                 # frames with visibility data needed before a key may free a bg line
VIS = 15                    # a sprite line shown with > 15 (1 level per colour) counts as a visible merge

def shown(s, bm, bgl, spl, asg, owners):
    m = asg[s]
    return bgl[m] if bm[m] else spl[owners[m]]

def visible(bm, sm, bgl, spl, asg, owners, dist):
    return any(dist(spl[s], shown(s, bm, bgl, spl, asg, owners)) > VIS for s in asg)

def solve(bm, sm, bgl, spl, w, dist, forbid_line=None, fixed=None):
    """exhaustive: each used sprite line -> MD line; free lines get one owner among their sprites.
    Returns (cost, targets{s: line}, owners{line: s}).  fixed = {s: line} forces assignments."""
    used = [s for s in range(4) if sm[s]]
    best = None
    for combo in itertools.product(range(4), repeat=len(used)):
        asg = dict(zip(used, combo))
        if fixed and any(asg[s] != l for s, l in fixed.items() if s in asg): continue
        cost, owners = 0, {}
        ok = True
        for m in range(4):
            on = [s for s in used if asg[s] == m]
            if not on: continue
            if forbid_line is not None and m == forbid_line[0] and set(on) - set(forbid_line[1]): ok = False; break
            if bm[m]:
                cost += sum(w[s] * dist(spl[s], bgl[m]) for s in on)
            else:
                oc = min(((sum(w[s] * dist(spl[s], spl[o]) for s in on), o) for o in on), key=lambda x: (x[0], -w[x[1]]))
                cost += oc[0]; owners[m] = oc[1]
        if not ok: continue
        if best is None or cost < best[0]: best = (cost, asg, owners)
    return best

def main():
    args = sys.argv[1:]
    hold = None
    if '--holdout' in args:
        i = args.index('--holdout'); hold = args[i + 1]; del args[i:i + 2]
    rom, outbin, rep = args[:3]
    files = sorted(set(f for p in args[3:] for f in glob.glob(p)))
    train = [f for f in files if not (hold and fnmatch.fnmatch(f, hold))]
    test = [f for f in files if hold and fnmatch.fnmatch(f, hold)]
    dist = Dist(load_lut(rom))
    agg = {}
    for f in train:
        for fr in read_trace(f):
            bm, sm, bgl, spl = lines_of(fr)
            h = key_hash(bm, sm, fr['sh'], bgl, spl)
            k = (tuple(bm), tuple(sm), fr['sh'], tuple(bgl), tuple(spl))
            a = agg.setdefault(h, dict(k=k, n=0, cells=[0] * 4, sep=collections.Counter(), files=set(), vis=0, nvis=0,
                                       vage=[-1] * 4, iage=[[] for _ in range(4)], vis_un=0, nstale=0, sage=-1, smin=1 << 30, ages=[]))
            if a['k'][:3] != k[:3] or [a['k'][3][m] for m in range(4) if bm[m]] != [bgl[m] for m in range(4) if bm[m]] \
                    or [a['k'][4][x] for x in range(4) if sm[x]] != [spl[x] for x in range(4) if sm[x]]:
                sys.exit('hash collision %08X' % h)
            a['n'] += 1; a['files'].add(f)
            for s in range(4): a['cells'][s] += fr['sp'][s]
            a['sep'][fr['sep']] += 1
            if fr['vis'] is not None:
                a['vis'] |= fr['vis']; a['nvis'] += 1
                un = fr['vis'] & ~sum(1 << m for m in range(4) if bm[m])
                a['vis_un'] |= un; a['ages'].append(fr['age'])
                if un: a['nstale'] += 1; a['sage'] = max(a['sage'], fr['age']); a['smin'] = min(a['smin'], fr['age'])
                for m in range(4):
                    if not bm[m]: continue
                    if (fr['vis'] >> m) & 1: a['vage'][m] = max(a['vage'][m], fr['age'])
                    else: a['iage'][m].append(fr['age'])
    recs = {}; plans_b = {}
    R = open(rep, 'w')
    R.write('mode 5 tables: %d training traces, %d keys, %d frames\n' % (len(train), len(agg), sum(a['n'] for a in agg.values())))
    tot = collections.Counter()
    for h, a in sorted(agg.items()):
        bm, sm, sh, bgl, spl = a['k']
        # v0.05.1: a used bg line that never showed on screen in any traced frame of this key (fully
        # covered by the other plane, or only outside the visible window) does not own its MD line:
        # a sprite palette may take it.  Keys without visibility data (GPGX traces only) keep every line.
        if a['nvis'] >= VIS_MIN:
            freed = [m for m in range(4) if bm[m] and not (a['vis'] >> m) & 1]
            bm = tuple(bm[m] and (a['vis'] >> m) & 1 == 1 for m in range(4))
        else:
            freed = []
        # v0.06 stale scan: reserve the visible-but-unscanned lines when they are a real share of the key
        # (scene-change keys); in long keys where it happens in a few frames only (robot entry 1.6 %, launch
        # 5 %) reserving would merge sprite palettes for the whole scene: keep the v0.05.1 plan there.
        stale = []; bm_nostale = bm; stale_tc = None; stale_late = None
        w = [(a['cells'][s] / a['n'] + ALLOC_FLOOR) * ALLOC_PRIO[s] if sm[s] else 0 for s in range(4)]
        if STALE_VIS and a['vis_un']:
            st_ = [m for m in range(4) if (a['vis_un'] >> m) & 1]
            bm_res = tuple(bm[m] or m in st_ for m in range(4))
            free_res = solve(bm_res, sm, bgl, spl, w, dist)[0] <= solve(bm, sm, bgl, spl, w, dist)[0]
        if STALE_VIS and a['vis_un'] and not free_res and a['nstale'] < STALE_SHARE * a['nvis'] and a['smin'] >= 60:
            # stale only late in a long key (launch clouds: ages 332-350): plan A keeps v0.05.1, plan C
            # reserves the line from T = 0.75 x first stale age (BG_AGE counts game frames <= VBlanks)
            stale_late = (int(a['smin'] * 0.75), st_, bm_res)
            tot['stale_late_keys'] += 1
        elif STALE_VIS and a['vis_un'] and (free_res or a['nstale'] >= STALE_SHARE * a['nvis']):
            stale = [m for m in range(4) if (a['vis_un'] >> m) & 1]
            bm = tuple(bm[m] or m in stale for m in range(4))
            # stale only while young (station launch: ages 4-13): plan C without the reservation later
            T_s = int(a['sage'] * AGE_MARGIN) + AGE_PAD
            if sum(1 for x in a['ages'] if x >= T_s) >= VIS_MIN: stale_tc = T_s
        elif STALE_VIS and a['vis_un']:
            tot['stale_skipped_keys'] += 1; tot['stale_skipped_frames'] += a['nstale']
            R.write('stale skipped %08X n=%d nvis=%d stale=%d lines=%s ages %d-%d\n' % (h, a['n'], a['nvis'], a['nstale'], st_, a['smin'], a['sage']))
        a['bm_eff'] = bm
        w = [(a['cells'][s] / a['n'] + ALLOC_FLOOR) * ALLOC_PRIO[s] if sm[s] else 0 for s in range(4)]
        cost, asg, owners = solve(bm, sm, bgl, spl, w, dist)
        npal = sum(bm) + sum(1 for s in range(4) if sm[s] and not any(bm[m] and spl[s] == bgl[m] for m in range(4)))
        lossy = cost > 0
        # split candidate (plan B): s follows t's MD line below the H-int split (no colour error for s
        # while the two lines are vertically apart); t owns that free line alone.  Only when plan A
        # shows a visible merge (a line > SPLIT_MIN) and plan B is cheaper.
        split = None
        if lossy and visible(bm, sm, bgl, spl, asg, owners, dist):
            for s_ in range(4):
                for t in range(4):
                    if s_ == t or not sm[s_] or not sm[t]: continue
                    bit = 1 << (4 * min(s_, t) + max(s_, t))
                    apart = sum(n for m_, n in a['sep'].items() if m_ & bit)
                    if apart == 0: continue
                    for m in range(4):
                        if bm[m]: continue
                        w2 = [0 if x == s_ else w[x] for x in range(4)]
                        r = solve(bm, sm, bgl, spl, w2, dist, forbid_line=(m, (s_, t)), fixed={t: m, s_: m})
                        if not r or r[2].get(m) != t: continue
                        if split is None or r[0] < split[0]: split = (r[0], r[1], r[2], s_, t, m, apart / a['n'])
            if split and split[0] >= cost: split = None
        # v0.06 tight split (one key, measured on the SAT): Sonic station ending.  6 palettes for 4 lines
        # and SepScan never sees a 12-line gap, but the friends (sprite lines 2 and 3, rows 61-103) and
        # Sonic (line 1, from row 108) are 4 rows apart: line m holds friends 2 (+3 merged) above the
        # split and Sonic below.  Record byte 11 = 0x80 | u*2 makes the runtime check that gap itself.
        tight = None
        if not split and h in TIGHT and lossy:
            s_, t, u, m = TIGHT[h]
            w2 = [0 if x == s_ else w[x] for x in range(4)]
            r = solve(bm, sm, bgl, spl, w2, dist, fixed={t: m, s_: m, u: m})
            if r and r[2].get(m) == t and r[0] < cost:
                split = (r[0], r[1], r[2], s_, t, m, 1.0); tight = u
        # plan C (v0.05.1): bg lines seen on screen only while the bg state was young (e.g. the stars
        # while the fortress scrolls in over them) may be taken by a sprite palette once BG_AGE >= T.
        planc = None
        if a['nvis'] >= VIS_MIN:
            cl = []
            for m in range(4):
                if not bm[m] or a['vage'][m] < 0: continue
                T_m = int(a['vage'][m] * AGE_MARGIN) + AGE_PAD
                if sum(1 for x in a['iage'][m] if x >= T_m) >= VIS_MIN: cl.append((m, T_m))
            if cl:
                T = max(t for _, t in cl)
                bmc = tuple(bm[m] and m not in [x for x, _ in cl] for m in range(4))
                rc = solve(bmc, sm, bgl, spl, w, dist)
                expect = cost if not split else split[6] * split[0] + (1 - split[6]) * cost
                if rc and rc[0] < expect:
                    planc = (rc[0], rc[1], rc[2], bmc, T, [x for x, _ in cl])
        if planc is None and stale_late is not None:
            rc = solve(stale_late[2], sm, bgl, spl, w, dist)
            planc = (rc[0], rc[1], rc[2], stale_late[2], stale_late[0], stale_late[1])
            R.write('stale late %08X: plan C reserves %s from T=%d\n' % (h, stale_late[1], stale_late[0]))
        if planc is None and stale_tc is not None:
            rc = solve(bm_nostale, sm, bgl, spl, w, dist)
            if rc and rc[0] < cost:
                planc = (rc[0], rc[1], rc[2], bm_nostale, stale_tc, stale)
        rec = bytearray(REC)
        def enc(plan, own, off, bmx=None):
            bmx = bm if bmx is None else bmx
            for x in range(4):
                if not sm[x]: rec[off + x] = 0x40; continue
                m = plan[x]; rec[off + x] = m | (0x80 if (not bmx[m] and own.get(m) == x) else 0)
        enc(asg, owners, 0)
        rec[4:8] = b'\xff' * 4; rec[8] = rec[9] = 0xFF
        if split:
            enc(split[1], split[2], 4)
            rec[4 + split[3]] &= 0x7F               # s follows t: never loads its palette
            rec[8], rec[9] = split[3], split[4]
            if tight is not None: rec[11] = 0x80 | (tight * 2)
            plans_b[h] = split
        rec[10] = (1 if lossy else 0) | (2 if npal > 4 else 0) | (4 if split and split[0] > 0 else 0)
        rec[16:18] = b'\xff\xff'
        if planc:
            enc(planc[1], planc[2], 12, planc[3])
            rec[16:18] = struct.pack('>H', planc[4])
            rec[10] |= 8 if planc[0] > 0 else 0
            tot['planc_keys'] += 1; tot['planc_frames'] += sum(1 for m in planc[5] for x in a['iage'][m] if x >= planc[4]) // len(planc[5])
        recs[h] = rec
        tot['frames'] += a['n']
        if lossy: tot['lossy_frames'] += a['n']; tot['lossy_keys'] += 1
        if split: tot['split_keys'] += 1; tot['split_frames'] += a['n']
        if freed: tot['freed_keys'] += 1; tot['freed_frames'] += a['n']
        if stale: tot['stale_keys'] += 1; tot['stale_frames'] += a['n']
        R.write('%08X n=%5d bg=%s spr=%s sh=%d w=%s cost=%d plan=%s split=%s %s files=%d\n' % (
            h, a['n'], ''.join('1' if x else '0' for x in a['k'][0]) + ((' freed=%s' % ''.join(map(str, freed))) if freed else '') + ((' stale=%s' % ''.join(map(str, stale))) if stale else ''), ''.join('1' if x else '0' for x in sm), sh,
            ','.join('%d' % x for x in w), cost, rec[:4].hex(), ('%d->%d B=%s costB=%d apart=%.2f' % (rec[8], rec[9], rec[4:8].hex(), split[0], split[6])) if split else '-',
            (' C=%s T=%d costC=%d lines=%s' % (rec[12:16].hex(), planc[4], planc[0], ''.join(map(str, planc[5])))) if planc else '', len(a['files'])))
    R.write('summary %s\n' % dict(tot))
    # held-out coverage
    for f in test:
        frs = read_trace(f); hit = 0; bad = 0
        for fr in frs:
            bm, sm, bgl, spl = lines_of(fr)
            h = key_hash(bm, sm, fr['sh'], bgl, spl)
            if h in recs:
                hit += 1
                # a freed bg line that this held-out frame shows AND that a sprite palette takes
                if fr['vis'] is not None:
                    r = recs[h]; T = struct.unpack('>H', bytes(r[16:18]))[0]
                    plan = r[12:16] if T != 0xFFFF and fr['age'] >= T else r[0:4]
                    for x in range(4):
                        c = plan[x]
                        if c != 0x40 and c & 0x80 and (fr['vis'] >> (c & 3)) & 1: bad += 1; break  # v0.06: scanned or not
        R.write('holdout %s: %d/%d frames hit (%.2f%%), %d frames show a freed bg line that a sprite took\n' % (
            f, hit, len(frs), 100.0 * hit / max(1, len(frs)), bad))
    hs = sorted(recs)
    blob = b'M5T2' + struct.pack('>HH', len(hs), 0) + b''.join(struct.pack('>I', h) for h in hs) + b''.join(bytes(recs[h]) for h in hs)
    open(outbin, 'wb').write(blob)
    R.close()
    print(open(rep).read().split('\n')[0], '| table', len(blob), 'bytes |', [l for l in open(rep) if l.startswith('summary')][0].strip())

if __name__ == '__main__':
    main()
