#!/usr/bin/env python3
"""voicecmp.py <arc.wav> <arc_aud.txt> <md.wav> <md_aud.txt> <samples.csv>
Voice-by-voice comparison of MAME runs made with sync_capture.lua AUDLOG= and -wavwrite:
start G, envelope correlation, and the voice/music balance (RMS while the voice plays
divided by the RMS of the 0.9 s of music before it).  Voices are matched by sample id
and game time (+-6 G).  Times come from the host frame (fc) of each request."""
import re, sys, wave, csv, numpy as np
FPS = 59.9227
def rd(p):
    w = wave.open(p); r = w.getframerate()
    return np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, w.getnchannels()).mean(1).astype(float), r
arc, ra = rd(sys.argv[1]); md, rm = rd(sys.argv[3])
ae = [(int(g), int(f), int(v, 16)) for g, f, v in re.findall(r'G(\d+) fc(\d+) upd=(\w+)', open(sys.argv[2]).read())]
me = [(int(g), int(f), int(v, 16) - 1) for g, f, v in re.findall(r'G(\d+) fc(\d+) zcmd=(\w+)', open(sys.argv[4]).read()) if v != '80']
dur = {}
for row in csv.DictReader(open(sys.argv[5])):
    dur[int(row['bank']) * 17 + int(row['sample'])] = float(row['seconds'])
def env(x, r, res=100):
    h = int(r / res); n = len(x) // h; return np.sqrt((x[:n * h].reshape(n, h) ** 2).mean(1))
def seg(x, r, t, l): return x[max(0, int(t * r)):int((t + l) * r)]
print('| # | arcade G | MD G | dG | id | s | env corr | voice/music arcade | MD |')
print('|---|---|---|---|---|---|---|---|---|')
ratios = []
for i, (ga, fa, sa) in enumerate(ae):
    c = [(abs(gm - ga), gm, fm, idm) for gm, fm, idm in me if abs(gm - ga) <= 6 and (idm % 17 == sa or idm - 17 == sa)]
    if not c: print('| %d | %d | - | | %d | | no match (gameplay diverged) | | |' % (i, ga, sa)); continue
    _, gm, fm, idm = min(c); d = dur.get(idm, 1.0)
    ta = fa / FPS; tm = fm / FPS
    A = env(seg(arc, ra, ta, d), ra)
    best = max((np.corrcoef(A[:len(A) - 10], env(seg(md, rm, tm + o / 100, d), rm)[:len(A) - 10])[0, 1], o) for o in range(-5, 15))
    pre = lambda x, r, t: np.sqrt((seg(x, r, t - 1.0, 0.9) ** 2).mean()) + 1e-9
    va = np.sqrt((seg(arc, ra, ta, d) ** 2).mean()) / pre(arc, ra, ta)
    vm = np.sqrt((seg(md, rm, tm, d) ** 2).mean()) / pre(md, rm, tm)
    if va < 50 and vm < 50: ratios.append((va, vm))
    print('| %d | %d | %d | %+d | %d | %.2f | %.2f (+%d ms) | %.2f | %.2f |' % (i, ga, gm, gm - ga, idm, d, best[0], best[1] * 10,
          va if va < 50 else float('nan'), vm if vm < 50 else float('nan')))
if ratios:
    r = np.array(ratios)
    print('\nmedian voice/music: arcade %.2f, MD %.2f (MD/arcade %.2f)' % (np.median(r[:, 0]), np.median(r[:, 1]), np.median(r[:, 1] / r[:, 0])))
