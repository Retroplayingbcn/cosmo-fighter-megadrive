#!/usr/bin/env python3
"""Quantisation fidelity independent of game desync: map every pixel of the
arcade captures through each LUT (C-2 8-bit RGB -> MD level) and report the
mean / p95 CIELAB dE76 against the arcade original.
usage: quant_eval.py <arcade_png_dir> <rom1.bin> [<rom2.bin> ...]"""
import sys, os, glob, math
from PIL import Image
L = [0, 52, 87, 116, 144, 172, 206, 255]
def lab(r8, g8, b8):
    def lin(v):
        v /= 255.0
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = lin(r8), lin(g8), lin(b8)
    x = (0.4124*r + 0.3576*g + 0.1805*b) / 0.95047
    y = 0.2126*r + 0.7152*g + 0.0722*b
    z = (0.0193*r + 0.1192*g + 0.9505*b) / 1.08883
    f = lambda t: t ** (1/3) if t > 0.008856 else 7.787*t + 16/116
    return (116*f(y) - 16, 500*(f(x) - f(y)), 200*(f(y) - f(z)))
def lutmap(rom):
    d = open(rom, 'rb').read()
    m = {}
    for c in range(0x8000):
        r = ((c << 1) & 0x1e) | ((c >> 12) & 1); g = ((c >> 3) & 0x1e) | ((c >> 13) & 1); b = ((c >> 7) & 0x1e) | ((c >> 14) & 1)
        e = lambda v: (v << 3) | (v >> 2)
        w = int.from_bytes(d[0x90000 + 2*c:0x90002 + 2*c], 'big')
        m[(e(r), e(g), e(b))] = (L[(w >> 1) & 7], L[(w >> 5) & 7], L[(w >> 9) & 7])
    return m
from collections import Counter
hist = Counter()
for f in sorted(glob.glob(os.path.join(sys.argv[1], '*.png'))):
    hist.update(Image.open(f).convert('RGB').getdata())
for rom in sys.argv[2:]:
    m = lutmap(rom); errs = []; tot = 0; miss = 0
    for c, n in hist.items():
        q = m.get(c)
        if q is None: miss += n; continue
        a, b = lab(*c), lab(*q)
        errs.append((math.dist(a, b), n)); tot += n
    errs.sort()
    mean = sum(e*n for e, n in errs) / tot
    acc = 0; p95 = 0
    for e, n in errs:
        acc += n
        if acc >= 0.95*tot: p95 = e; break
    hue = 0
    print("%s: pixels %d (unmapped %d) mean dE %.2f p95 dE %.2f max %.2f" % (os.path.basename(rom), tot, miss, mean, p95, errs[-1][0]))
