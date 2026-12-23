#!/usr/bin/env python3
"""voice_quality.py <sonicfgt_upd7759.bin> <run_dir> [<run_dir> ...]
End-to-end voice quality of a Mega Drive build, measured on the emulator's audio.
Each run_dir holds log.txt and audio.wav from tools/gpgx/run_gpgx.py of an
EXPERIMENT=6 build (FM music muted) with --psg 0, so the WAV holds the voices only.
For every voice event (log line 'upd G= fc='), the reference is the original sample
(MAME-exact decode, ideal band-limited reconstruction at the WAV rate).  The sample is
identified by best correlation.  Metrics:
  dist SNR : 0-3.8 kHz, residual after the best 64-tap linear filter (removes delay, gain
             and any frequency-response difference): noise + distortion + jitter (dB)
  images   : energy 4.2-16 kHz relative to 0-4 kHz (dB)
  pitch    : playback speed vs 8000 Hz original (%)"""
import sys, os, re, wave, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import upd7759_extract as U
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
        refs['b%d_s%02d' % (b, i)] = np.array(x, float)

def bl_resample(x, r0, r1):            # ideal band-limited resampling (FFT)
    n1 = int(round(len(x) * r1 / r0)); X = np.fft.rfft(x)
    Y = np.zeros(n1 // 2 + 1, complex); m = min(len(X), len(Y)); Y[:m] = X[:m]
    f = np.fft.rfftfreq(n1, 1 / r1); Y[f > 3900] = 0
    return np.fft.irfft(Y, n1) * n1 / len(x)

def xcorr(a, b):                        # 'valid' cross-correlation via FFT
    n = len(a) + len(b); m = 1 << (n - 1).bit_length()
    c = np.fft.irfft(np.fft.rfft(a, m) * np.conj(np.fft.rfft(b, m)), m)
    return c[:len(a) - len(b) + 1]

def bandpow(x, fs, lo, hi):
    X = np.fft.rfft(x * np.hanning(len(x))); f = np.fft.rfftfreq(len(x), 1 / fs)
    return (np.abs(X[(f >= lo) & (f < hi)]) ** 2).sum()

def lp(x, fs, fc):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / fs); X[f > fc] = 0; return np.fft.irfft(X, len(x))

def fir_snr(y, r, taps=64):
    n = len(r) - taps
    A = np.stack([r[k:k + n] for k in range(taps)], 1)
    t = y[taps // 2:taps // 2 + n]
    h, *_ = np.linalg.lstsq(A, t, rcond=None)
    e = t - A @ h
    return 10 * np.log10((t ** 2).sum() / max((e ** 2).sum(), 1e-12))

print('| build | voices | correlation | distortion SNR 0-3.8 kHz (dB) | images 4.2-16 kHz (dB) | pitch |')
print('|---|---|---|---|---|---|')
for run in sys.argv[2:]:
    w = wave.open(os.path.join(run, 'audio.wav')); fs = w.getframerate()
    a = np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, w.getnchannels()).mean(1)
    L = open(os.path.join(run, 'log.txt')).read()
    fps = float(re.search(r'fps ([\d.]+)', L).group(1))
    ev = [int(f) for f in re.findall(r'^upd G=\d+ fc=(\d+)', L, re.M)]
    res = []
    for fc in ev:
        s0 = int((fc - 2) / fps * fs); seg = a[s0:s0 + int(6.5 * fs)].astype(float)
        if len(seg) < fs or np.abs(seg - np.median(seg)).max() < 200: continue
        seg = seg - np.median(seg)                     # DAC centre / DC
        best = None
        for name, x in refs.items():
            r = bl_resample(x, 8000, fs)
            if len(r) > len(seg): continue
            c = xcorr(seg[:len(r) + int(0.15 * fs)], r)
            k = int(np.argmax(np.abs(c))); sc = np.abs(c[k]) / (np.linalg.norm(r) * np.linalg.norm(seg[k:k + len(r)]) + 1e-9)
            if best is None or sc > best[0]: best = (sc, name, k, r)
        sc, name, k, r = best
        # playback speed: best resampling factor of the reference (+-1.5 %)
        x = refs[name]; bestf = (sc, 1.0, k, r)
        for f in np.arange(0.985, 1.0151, 0.0005):
            rr = bl_resample(x, 8000, fs * f)
            if len(rr) > len(seg) - int(0.2 * fs): continue
            c = xcorr(seg[:len(rr) + int(0.15 * fs)], rr); kk = int(np.argmax(np.abs(c)))
            v = np.abs(c[kk]) / (np.linalg.norm(rr) * np.linalg.norm(seg[kk:kk + len(rr)]) + 1e-9)
            if v > bestf[0]: bestf = (v, f, kk, rr)
        for f in np.arange(bestf[1] - 0.0006, bestf[1] + 0.00061, 0.00005):   # fine
            rr = bl_resample(x, 8000, fs * f)
            if len(rr) > len(seg) - int(0.2 * fs): continue
            c = xcorr(seg[:len(rr) + int(0.15 * fs)], rr); kk = int(np.argmax(np.abs(c)))
            v = np.abs(c[kk]) / (np.linalg.norm(rr) * np.linalg.norm(seg[kk:kk + len(rr)]) + 1e-9)
            if v > bestf[0]: bestf = (v, f, kk, rr)
        sc, spd, k, r = bestf
        if sc < 0.5: continue
        y = seg[k:k + len(r)].astype(float)
        # pitch: compare length of the active part (threshold) - use correlation peak sharpness instead
        snr = fir_snr(lp(y, fs, 3800), r)
        img = 10 * np.log10(max(bandpow(y, fs, 4200, 16000), 1e-9) / max(bandpow(y, fs, 0, 4000), 1e-9))
        res.append((name, sc, snr, img, spd))
    if not res: print(os.path.basename(run.rstrip('/')), 'no voice found'); continue
    v = np.array([[x[1], x[2], x[3], x[4]] for x in res])
    print('| %s | %d | %.3f | %.1f (min %.1f) | %.1f | %+.2f %% |' % (
        os.path.basename(run.rstrip('/')), len(res), v[:, 0].mean(), v[:, 1].mean(), v[:, 1].min(), v[:, 2].mean(),
        (np.median(v[:, 3]) - 1) * 100))
