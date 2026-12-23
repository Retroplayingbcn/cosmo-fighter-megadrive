#!/usr/bin/env python3
"""audit_scenes.py PAIRS.npz SCENES OUT_PREFIX [every] (v0.06) - per scene statistics of the matched
arcade/MD pairs from audit_sync.py.  For each pair (full 320x224):
  dE   = CIE76 colour difference per pixel (sRGB -> Lab)
  bad  = share of pixels with dE > 10
  struct = correlation of the luminance gradients (1 = same shapes in the same places)
A pair with struct >= 0.8 and high 'bad' is a colour defect; struct < 0.6 means the two frames do not show
the same state (sync/position difference, not a graphics error).
Position-free colour metrics (valid also when struct is low, e.g. starfield/sprites in other places):
  foreign = share of MD pixels whose colour is farther than dE 10 from every colour of the arcade frame
            (a colour that the arcade does not show at all: wrong palette line / merge)
  missing = share of arcade pixels whose colour is farther than dE 10 from every colour of the MD frame
SCENES: text file 'G0 G1 name' per line.  Writes OUT_PREFIX.csv and OUT_PREFIX.txt (summary per scene)."""
import sys, numpy as np
from PIL import Image
def lab(a):
    a = a / 255.0; a = np.where(a > 0.04045, ((a + 0.055) / 1.055) ** 2.4, a / 12.92)
    M = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]])
    xyz = a @ M.T / np.array([0.9505, 1.0, 1.089])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)
def load(f): return np.asarray(Image.open(f).convert('RGB').resize((320, 224), Image.NEAREST), np.float64)
def grad(L):
    gx = np.diff(L, axis=1)[:-1, :]; gy = np.diff(L, axis=0)[:, :-1]; return np.hypot(gx, gy)
def cover(X, Y):
    """share of the pixels of X whose colour is > dE 10 from all colours of Y"""
    cx, nx = np.unique(X.reshape(-1, 3).round(1), axis=0, return_counts=True)
    cy = np.unique(Y.reshape(-1, 3).round(1), axis=0)
    d = np.sqrt(((cx[:, None, :] - cy[None, :, :]) ** 2).sum(-1)).min(1)
    return nx[d > 10].sum() / nx.sum()
def pair_stats(fa, fm):
    A, B = lab(load(fa)), lab(load(fm))
    pair_stats.cov = (cover(B, A), cover(A, B))
    dE = np.sqrt(((A - B) ** 2).sum(-1))
    ga, gb = grad(A[..., 0]).ravel(), grad(B[..., 0]).ravel()
    st = np.corrcoef(ga, gb)[0, 1] if ga.std() > 0 and gb.std() > 0 else (1.0 if ga.std() == gb.std() else 0.0)
    return dE.mean(), (dE > 10).mean(), st
if __name__ == '__main__':
    z = np.load(sys.argv[1]); scenes = [l.split(None, 2) for l in open(sys.argv[2]) if l.strip()]
    every = int(sys.argv[4]) if len(sys.argv) > 4 else 5
    mG, aG, match, aF, mF = z['mG'], z['aG'], z['match'], z['aF'], z['mF']
    rows = []
    for i in range(0, len(mG), every):
        m, b, st = pair_stats(aF[match[i]], mF[i]); rows.append((mG[i], aG[match[i]], m, b, st, i) + pair_stats.cov)
    with open(sys.argv[3] + '.csv', 'w') as f:
        f.write('G_md,G_arcade,dE_mean,share_dE_gt10,struct,idx,foreign,missing\n')
        for r in rows: f.write('%d,%d,%.2f,%.4f,%.3f,%d,%.4f,%.4f\n' % r)
    with open(sys.argv[3] + '.txt', 'w') as f:
        f.write('scene | G | pairs | same state (struct>=0.8) | dE mean | share dE>10 (same-state pairs) | worst G (share) | foreign mean (all pairs) | worst foreign G | missing mean\n')
        for g0, g1, name in scenes:
            g0, g1 = int(g0), int(g1); R = [r for r in rows if g0 <= r[0] < g1]
            if not R: continue
            S = [r for r in R if r[4] >= 0.8]
            worst = max(S, key=lambda r: r[3]) if S else None
            f.write('%s | %d-%d | %d | %d | %s | %s | %s' % (name.strip(), g0, g1, len(R), len(S),
                    '%.2f' % np.mean([r[2] for r in S]) if S else '-', '%.3f' % np.mean([r[3] for r in S]) if S else '-',
                    ('G%d (%.3f)' % (worst[0], worst[3])) if worst else '-'))
            wf = max(R, key=lambda r: r[6])
            f.write(' | %.4f | G%d (%.4f) | %.4f\n' % (np.mean([r[6] for r in R]), wf[0], wf[6], np.mean([r[7] for r in R])))
    print(open(sys.argv[3] + '.txt').read())
