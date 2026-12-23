#!/usr/bin/env python3
"""voicebal.py <sonicfgt_upd7759.bin> <arc.wav> <arc_aud.txt> <md_run_dir> [<md_run_dir> ...]
Voice/music balance of MAME runs (sync_capture.lua AUDLOG= and -wavwrite), separating the
voice from the music instead of comparing total RMS: for each voice, the original sample
(MAME-exact decode) is aligned (time and playback speed) and fitted with a 32-tap linear
filter in 0.25 s blocks; the fitted part is the voice, the residual is the music (plus
noise).  Balance = 20 log10(RMS voice / RMS residual) while the voice plays, 0-7.5 kHz.
Arcade voices are matched to MD voices by sample number and game time (+-6 G).
md_run_dir holds md.wav and aud.txt."""
import sys, os, re, wave, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import upd7759_extract as U
FPS = 59.9227; FS = 16000
upd = open(sys.argv[1], 'rb').read()
refs = {}
for b in range(2):
    bank = upd[b * 0x20000:(b + 1) * 0x20000]
    for i in range(bank[0] + 1):
        st = ((bank[5 + 2 * i] << 8) | bank[6 + 2 * i]) * 2
        segs, _, rates = U.decode(bank, st)
        if not rates: continue
        x = []
        for v, c in segs: x += [v] * max(1, int(round(c / 80)))
        refs[b * 17 + i] = np.array(x, float)

def resample(x, r0, r1, fc=7500):
    n1 = int(round(len(x) * r1 / r0)); X = np.fft.rfft(x)
    Y = np.zeros(n1 // 2 + 1, complex); m = min(len(X), len(Y)); Y[:m] = X[:m]
    f = np.fft.rfftfreq(n1, 1 / r1); Y[f > fc] = 0
    return np.fft.irfft(Y, n1) * n1 / len(x)

def rd(p):
    w = wave.open(p); r = w.getframerate()
    a = np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, w.getnchannels()).mean(1).astype(float)
    return a, r

def xcorr(a, b):
    n = len(a) + len(b); m = 1 << (n - 1).bit_length()
    c = np.fft.irfft(np.fft.rfft(a, m) * np.conj(np.fft.rfft(b, m)), m)
    return c[:len(a) - len(b) + 1]

def align(seg, x):
    b = align1(seg, x, np.arange(0.95, 1.0601, 0.004))
    return align1(seg, x, np.arange(b[1] - 0.004, b[1] + 0.00401, 0.0005)) if b else b

def align1(seg, x, speeds):
    best = None
    for f in speeds:
        r = resample(x, 8000, FS * f, 3900)
        if len(r) + 10 > len(seg): continue
        c = xcorr(seg, r); k = int(np.argmax(np.abs(c)))
        v = np.abs(c[k]) / (np.linalg.norm(r) * np.linalg.norm(seg[k:k + len(r)]) + 1e-9)
        if best is None or v > best[0]: best = (v, f, k, r)
    return best

def balance(seg, r, k, taps=32, blk=FS // 4):
    ev = er = 0.0
    y = seg[k:k + len(r)]
    for s in range(0, len(r) - blk // 2, blk):
        rr = r[s:s + blk]; n = len(rr) - taps
        if n < taps * 4: break
        A = np.stack([rr[j:j + n] for j in range(taps)], 1)
        t = y[s + taps // 2:s + taps // 2 + n]
        if len(t) < n: break
        h, *_ = np.linalg.lstsq(A, t, rcond=None)
        v = A @ h; ev += (v ** 2).sum(); er += ((t - v) ** 2).sum()
    return 10 * np.log10(ev / max(er, 1e-9))

def voices(wav, aud, key):
    a, r = rd(wav); a = resample(a - np.median(a), r, FS)
    ev = [(int(g), int(f), int(v, 16)) for g, f, v in re.findall(r'G(\d+) fc(\d+) %s=(\w+)' % key, open(aud).read())]
    return a, ev

arc, ae = voices(sys.argv[2], sys.argv[3], 'upd')
def measure(a, fc, sid, fps=FPS):
    if isinstance(sid, list):                      # bank unknown: best of the candidates
        r = [m for m in (measure(a, fc, s, fps) for s in sid) if m]
        return max(r, key=lambda m: m[1]) if r else None
    x = refs.get(sid)
    if x is None: return None
    t0 = int((fc / fps - 0.1) * FS); seg = a[max(0, t0):t0 + int(len(x) / 8000 * FS * 1.07) + FS // 2]
    b = align(seg, x)
    if b is None or b[0] < 0.3: return None
    return balance(seg, b[3], b[2]), b[0], b[1]

print('| build | voices | balance MD (dB) | balance arcade, same voices (dB) | MD - arcade (dB) | worst voice MD - arcade | MD voice duration vs original |')
print('|---|---|---|---|---|---|---|')
for run in sys.argv[4:]:
    if os.path.exists(os.path.join(run, 'log.txt')):          # GPGX run (tools/gpgx/run_gpgx.py --wav)
        L = open(os.path.join(run, 'log.txt')).read(); fps = float(re.search(r'fps ([\d.]+)', L).group(1))
        a, r = rd(os.path.join(run, 'audio.wav')); md = resample(a - np.median(a), r, FS)
        me = [(int(g), int(f), None) for g, f in re.findall(r'^upd G=(\d+) fc=(\d+)', L, re.M)]
    else:                                                     # MAME run
        fps = FPS
        md, me = voices(os.path.join(run, 'md.wav'), os.path.join(run, 'aud.txt'), 'zcmd')
        me = [(g, f, v - 1) for g, f, v in me if v != 0x80]
    rows = []
    for ga, fa, sa in ae:
        c = [(abs(gm - ga), gm, fm, idm) for gm, fm, idm in me if abs(gm - ga) <= 6 and (idm is None or idm % 17 == sa or idm - 17 == sa)]
        if not c: continue
        _, gm, fm, idm = min(c)
        if idm is None: idm = [sa, 17 + sa]
        ra = measure(arc, fa, idm); rm = measure(md, fm, idm, fps)
        if os.environ.get("VB_DEBUG"): print("  ", ga, gm, idm, ra, rm)
        if ra and rm: rows.append((ra[0], rm[0], rm[2]))
    if not rows: print('|', os.path.basename(run.rstrip('/')), '| 0 | | | | |'); continue
    v = np.array(rows)
    print('| %s | %d | %.1f | %.1f | %+.1f | %+.1f | %+.2f %% |' % (os.path.basename(run.rstrip('/')), len(v), np.median(v[:, 1]),
          np.median(v[:, 0]), np.median(v[:, 1] - v[:, 0]), (v[:, 1] - v[:, 0]).min(), (np.median(v[:, 2]) - 1) * 100))
