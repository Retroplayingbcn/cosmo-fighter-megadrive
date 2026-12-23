#!/usr/bin/env python3
"""compare_sync.py <arcade_snap_dir> <md_snap_dir> <out_dir> [rom.bin]
Pairs the Nth arcade snapshot with the Nth MD snapshot (both taken at the same
game time G by sync_capture.lua), writes side-by-side PNGs (nearest x2) and a
CSV with mean absolute RGB error and % of pixels differing by > 24 levels."""
import sys, os, glob
from PIL import Image
import numpy as np
a = sorted(glob.glob(os.path.join(sys.argv[1], '*.png')))
m = sorted(glob.glob(os.path.join(sys.argv[2], '*.png')))
out = sys.argv[3]; os.makedirs(out, exist_ok=True)
MD_LEVELS = np.array([0, 52, 87, 116, 144, 172, 206, 255])
def q(img):
    return MD_LEVELS[np.abs(img[..., None] - MD_LEVELS).argmin(-1)]
if len(sys.argv) > 4:
    # reduce arcade colours with the ROM's own colour LUT (0x090000), so the
    # metric does not depend on the quantisation method
    d = open(sys.argv[4], 'rb').read(); qm = {}
    for c in range(0x8000):
        r = ((c << 1) & 0x1e) | ((c >> 12) & 1); g = ((c >> 3) & 0x1e) | ((c >> 13) & 1); b = ((c >> 7) & 0x1e) | ((c >> 14) & 1)
        e = lambda v: (v << 3) | (v >> 2)
        w = int.from_bytes(d[0x90000 + 2*c:0x90002 + 2*c], 'big')
        qm[(e(r), e(g), e(b))] = (MD_LEVELS[(w >> 1) & 7], MD_LEVELS[(w >> 5) & 7], MD_LEVELS[(w >> 9) & 7])
    def q(img):
        flat = img.reshape(-1, 3)
        return np.array([qm.get(tuple(c), (0, 0, 0)) for c in flat]).reshape(img.shape)
rows = ['idx,mae,pct_diff,foreign_pct']
for i, (fa, fm) in enumerate(zip(a, m)):
    A = Image.open(fa).convert('RGB'); M = Image.open(fm).convert('RGB')
    if M.size != A.size: M = M.resize(A.size, Image.NEAREST)
    # MD has 3 bits per channel: compare against the arcade colour reduced the same way
    an = np.asarray(A).astype(int); mn = np.asarray(M).astype(int)
    d = np.abs(an - mn)
    mae = d.mean(); pct = (d.max(axis=2) > 24).mean() * 100
    # palette fidelity independent of object positions: MD pixels whose colour does
    # not exist anywhere in the arcade frame (arcade colours reduced to MD levels)
    aq = q(an).reshape(-1, 3); S = set(map(tuple, aq))
    mf = mn.reshape(-1, 3)
    foreign = np.fromiter((tuple(c) not in S for c in mf), bool, len(mf)).mean() * 100
    rows.append(f'{i},{mae:.2f},{pct:.2f},{foreign:.2f}')
    w, h = A.size
    s = Image.new('RGB', (w * 2 + 4, h), (255, 0, 255))
    s.paste(A, (0, 0)); s.paste(M, (w + 4, 0))
    s.resize((s.width * 2, s.height * 2), Image.NEAREST).save(os.path.join(out, f'cmp_{i:03d}.png'))
open(os.path.join(out, 'diff.csv'), 'w').write('\n'.join(rows) + '\n')
v = np.array([[float(x) for x in r.split(',')[1:]] for r in rows[1:]])
print(f'{len(v)} pairs  mean MAE={v[:,0].mean():.2f}  mean %diff={v[:,1].mean():.2f}  foreign-colour px: mean={v[:,2].mean():.2f}% median={np.median(v[:,2]):.2f}% worst={v[:,2].max():.2f}% (#{int(v[:,2].argmax())})')
