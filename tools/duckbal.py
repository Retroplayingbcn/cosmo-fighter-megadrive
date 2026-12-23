#!/usr/bin/env python3
"""duckbal.py <voice_run> <music_run_ref> <music_run> [<music_run> ...]
Voice/music balance with ducking, from GPGX runs (tools/gpgx/run_gpgx.py --wav):
  voice_run : EXPERIMENT=6 build (FM music muted) with --psg 0  -> voices only
  music_run : EXPERIMENT=7 builds (Z80 plays every voice but writes a silent DAC)
              -> music only, with the ducking the build applies while a voice plays
  music_run_ref: the EXPERIMENT=7 build without ducking (DUCK_TL=0)
Same inputs, so the n-th voice request is the same event in every run.  For each voice:
  voice RMS over its active part (envelope above -30 dB of its peak),
  music RMS over the same length from the same request frame in each music run.
Prints the median balance 20 log10(voice/music) and the median music attenuation."""
import sys, os, re, wave, numpy as np

def load(run):
    w = wave.open(os.path.join(run, 'audio.wav')); fs = w.getframerate()
    a = np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, w.getnchannels()).mean(1).astype(float)
    L = open(os.path.join(run, 'log.txt')).read()
    fps = float(re.search(r'fps ([\d.]+)', L).group(1))
    ev = {int(n): int(f) for f, n in re.findall(r'^upd G=\d+ fc=(\d+) n=(\d+)', L, re.M)}
    return a, fs, fps, ev

va, fs, fps, vev = load(sys.argv[1])
runs = [(os.path.basename(r.rstrip('/')), load(r)) for r in sys.argv[2:]]
win = int(0.02 * fs)
res = {name: [] for name, _ in runs}
for n, fc in sorted(vev.items()):
    s0 = int(fc / fps * fs); seg = va[s0:s0 + 7 * fs]; seg = seg - np.median(seg)
    m = len(seg) // win * win
    if m == 0: continue
    env = np.sqrt((seg[:m].reshape(-1, win) ** 2).mean(1))
    if env.max() < 100: continue
    act = np.nonzero(env > env.max() * 10 ** (-30 / 20))[0]
    a0, a1 = act[0], act[-1] + 1                     # active span in 20 ms windows
    blocks = np.arange(a0, a1)
    blocks = blocks[env[blocks] > env.max() * 10 ** (-30 / 20)]
    v = np.sqrt((env[blocks] ** 2).mean())
    for name, (ma, mfs, mfps, mev) in runs:
        if n not in mev: continue
        t0 = int(mev[n] / mfps * mfs); ms = ma[t0:t0 + 7 * mfs]; ms = ms - ms.mean()
        mm = len(ms) // win * win
        menv = np.sqrt((ms[:mm].reshape(-1, win) ** 2).mean(1))
        b = blocks[blocks < len(menv)]
        mu = np.sqrt((menv[b] ** 2).mean()) + 1e-9
        res[name].append((n, 20 * np.log10(v / mu), mu))
ref = {n: mu for n, _, mu in res[runs[0][0]]}
print('| build | voices with music | balance voice/music (dB, median) | min | music attenuation vs %s (dB, median) |' % runs[0][0])
print('|---|---|---|---|---|')
for name, _ in runs:
    r = [x for x in res[name] if x[2] > 50]          # voices over silence have no balance to speak of
    if not r: print('| %s | 0 | | | |' % name); continue
    bal = np.array([x[1] for x in r]); att = np.array([20 * np.log10(ref[x[0]] / x[2]) for x in r if x[0] in ref])
    print('| %s | %d | %.1f | %.1f | %.1f |' % (name, len(r), np.median(bal), bal.min(), np.median(att)))
