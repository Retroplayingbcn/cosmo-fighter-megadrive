#!/usr/bin/env python3
"""voice_rate_eval.py <sonicfgt_upd7759.bin> <sonicfgt_68k.bin> <out.md>
Phase 4 analysis of the uPD7759 voices: effective rate of the original data and what
higher Mega Drive DAC rates would change.  For every sample the native signal is the
MAME-exact ADPCM decode (tools/upd7759_extract.py) at its own rate.  Variants:
  sh8000      : current v0.03 player, 8000 Hz, sample-and-hold, 8-bit
  lin/sinc R  : R = 11025, 12000, 16000 Hz, linear or windowed-sinc interpolation, 8-bit
Metrics (rendered at 48 kHz like the arcade's sample-and-hold output in MAME):
  inband SNR  : 0-3.8 kHz error vs the native signal band-limited to 4 kHz, best delay (dB)
  images      : energy 4-16 kHz relative to 0-4 kHz (dB): sample-and-hold copies
  vs MAME arc : error vs the arcade output as MAME renders it (8 kHz sample-and-hold, 9-bit)
  ROM bytes, Z80 samples/s."""
import sys, os, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import upd7759_extract as U
upd = open(sys.argv[1], 'rb').read(); prg = open(sys.argv[2], 'rb').read()
FS = 48000

def native(segs):
    # values held for c clocks; all samples use divider 20 -> one value per 80 clocks (8 kHz)
    out = []
    for v, c in segs:
        n = max(1, int(round(c / 80))); out += [v] * n
    return np.array(out, float)

def sh(x, r, fs=FS):              # sample-and-hold of x (rate r) at fs
    t = np.arange(int(len(x) * fs / r)) * r / fs
    return x[np.minimum(t.astype(int), len(x) - 1)]

def resample(x, r0, r1, kind):
    t = np.arange(int(len(x) * r1 / r0)) * r0 / r1
    if kind == 'lin':
        return np.interp(t, np.arange(len(x)), x)
    # windowed sinc, 16 taps each side, cutoff 0.45*r0 (Kaiser beta 6)
    out = np.zeros(len(t)); k = np.arange(-16, 17)
    for i, ti in enumerate(t):
        n0 = int(np.floor(ti)); idx = n0 + k; d = ti - idx
        w = np.sinc(0.9 * d) * 0.9 * np.kaiser(33, 6)
        ok = (idx >= 0) & (idx < len(x)); out[i] = (x[idx[ok]] * w[ok]).sum()
    return out

def q8(x, peak):                  # 9-bit range -> unsigned 8-bit as build_sound does (scaled to the peak)
    s = 127.0 / max(peak, 1)
    return np.clip(np.round(x * s), -128, 127) / s

def band(x, lo, hi, fs=FS):
    X = np.fft.rfft(x * np.hanning(len(x))); f = np.fft.rfftfreq(len(x), 1 / fs)
    return (np.abs(X[(f >= lo) & (f < hi)]) ** 2).sum()

def lp(x, fc, fs=FS):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / fs); X[f > fc] = 0; return np.fft.irfft(X, len(x))

def aligned_snr(y, r):
    """SNR of y vs r after the best fractional delay (sample-and-hold at different rates
    delays the signal by half a sample period; that is not an error)"""
    Y = np.fft.rfft(y); R = np.fft.rfft(r); f = np.fft.rfftfreq(len(y))
    best = -1e9
    for tau in np.arange(-6, 6.01, 0.1):
        e = np.fft.irfft(Y * np.exp(2j * np.pi * f * tau), len(y)) - r
        v = 10 * np.log10((r ** 2).sum() / max((e ** 2).sum(), 1e-9))
        if v > best: best = v
    return best

rows = []; tot = {}
for b in range(2):
    bank = upd[b * 0x20000:(b + 1) * 0x20000]
    n = bank[0] + 1
    for i in range(n):
        start = ((bank[5 + 2 * i] << 8) | bank[6 + 2 * i]) * 2
        segs, end, rates = U.decode(bank, start)
        if not rates: continue
        x = native(segs); peak = np.abs(x).max()
        ref = lp(sh(x, 8000), 3800)                    # intended in-band signal
        arc = sh(x, 8000)                              # MAME arcade output
        res = {}
        for name, r, kind in [('sh8000', 8000, None), ('lin11025', 11025, 'lin'), ('lin12000', 12000, 'lin'),
                              ('lin16000', 16000, 'lin'), ('sinc11025', 11025, 'sinc'), ('sinc16000', 16000, 'sinc')]:
            y = x if kind is None else resample(x, 8000, r, kind)
            y = q8(y, peak); out = sh(y, r)
            m = min(len(out), len(ref))
            snr = aligned_snr(lp(out[:m], 3800), ref[:m])
            img = 10 * np.log10(max(band(out[:m], 4200, 16000), 1e-9) / max(band(out[:m], 0, 4000), 1e-9))
            sa = aligned_snr(lp(out[:m], 3800), lp(arc[:m], 3800))
            res[name] = (snr, img, sa, int(len(y)))
            tot.setdefault(name, []).append(res[name])
        rows.append(('b%d_s%02d' % (b, i), res))
names = list(tot)
with open(sys.argv[3], 'w') as f:
    f.write('# Voces: frecuencia efectiva y variantes de reproducción\n\n')
    f.write('Todas las muestras de epr-17176.ic4 usan el divisor 20 del uPD7759: 640 kHz / (4 x 20) = **8000 Hz nativos** '
            '(ancho de banda útil < 4 kHz).\n\n')
    f.write('| variante | SNR en banda 0-3,8 kHz frente a la señal original limitada a 4 kHz (dB, media) | imágenes 4,2-16 kHz (dB rel. a 0-4 kHz) | SNR 0-3,8 kHz frente a la salida arcade de MAME (dB) | bytes ROM (total) |\n|---|---|---|---|---|\n')
    for nme in names:
        a = np.array([v[:3] for v in tot[nme]]); by = sum(v[3] for v in tot[nme])
        f.write('| %s | %.1f | %.1f | %.1f | %d |\n' % (nme, a[:, 0].mean(), a[:, 1].mean(), a[:, 2].mean(), by))
    f.write('\nPor muestra (SNR en banda / imágenes):\n\n| muestra | ' + ' | '.join(names) + ' |\n|---' * 1 + '|---' * len(names) + '|\n')
    for nm, res in rows:
        f.write('| %s | ' % nm + ' | '.join('%.1f / %.1f' % res[k][:2] for k in names) + ' |\n')
print(open(sys.argv[3]).read()[:1500])
