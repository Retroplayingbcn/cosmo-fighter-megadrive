#!/usr/bin/env python3
"""audit_sheet.py PAIRS.npz OUT.png G [G ...] (v0.06) - side by side sheet arcade | MD for the matched pairs of
audit_sync.py closest to the given MD game times G (labels: MD G and matched arcade G)."""
import sys, numpy as np
from PIL import Image, ImageDraw
z = np.load(sys.argv[1]); mG, aG, match, aF, mF = z['mG'], z['aG'], z['match'], z['aF'], z['mF']
rows = []
for g in map(int, sys.argv[3:]):
    i = int(np.argmin(np.abs(mG - g))); rows.append((i, Image.open(aF[match[i]]).convert('RGB').resize((320, 224)),
                                                     Image.open(mF[i]).convert('RGB').resize((320, 224))))
W = Image.new('RGB', (650, 240 * len(rows)), (40, 40, 40)); d = ImageDraw.Draw(W)
for k, (i, a, m) in enumerate(rows):
    W.paste(a, (0, 240 * k + 14)); W.paste(m, (330, 240 * k + 14))
    d.text((2, 240 * k), 'arcade G%d' % aG[match[i]], fill=(255, 255, 0)); d.text((332, 240 * k), 'MD v0.05.1 G%d' % mG[i], fill=(255, 255, 0))
W.save(sys.argv[2])
