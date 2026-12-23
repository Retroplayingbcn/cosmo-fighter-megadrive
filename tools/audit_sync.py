#!/usr/bin/env python3
"""audit_sync.py ARC_DIR MD_DIR OUT.npz (v0.06) - load two snapshot series of tools/mame/sync_capture.lua
(same SNAPEVERY, same inputs, arcade sonicfgt vs MD genesis) and match every MD frame with the arcade frame
that shows the same game state: the one, within -240..+60 snapshots of game time, whose picture differs
least (80x56 thumbnails).  The arcade code is the same 68000 program, so the same scene state gives the same
picture apart from colour quantisation and lag; matching on the picture absorbs lag and timing differences.
Saves per MD frame: G, matched arcade G, thumbnail difference.  (numpy, PIL)"""
import sys, os, re, numpy as np
from PIL import Image
def series(d):
    sub = [x for x in os.listdir(d) if os.path.isdir(os.path.join(d, x)) and x in ('sonicfgt', 'genesis')][0]
    log = open(os.path.join(d, 'log')).read()
    Gs = [int(g) for g in re.findall(r'^snap G=(\d+)', log, re.M)]
    files = sorted(os.listdir(os.path.join(d, sub)))
    n = min(len(Gs), len(files))
    th = np.zeros((n, 56, 80, 3), np.float32)
    for i in range(n):
        th[i] = np.asarray(Image.open(os.path.join(d, sub, files[i])).convert('RGB').resize((80, 56), Image.BILINEAR), np.float32)
    return np.array(Gs[:n]), th, [os.path.join(d, sub, f) for f in files[:n]]
if __name__ == '__main__':
    aG, aT, aF = series(sys.argv[1]); mG, mT, mF = series(sys.argv[2])
    step = aG[1] - aG[0]
    match = np.zeros(len(mG), int); diff = np.zeros(len(mG))
    for i in range(len(mG)):
        j0 = np.searchsorted(aG, mG[i] - 240 * step); j1 = np.searchsorted(aG, mG[i] + 60 * step)
        d = np.abs(aT[j0:j1] - mT[i]).mean(axis=(1, 2, 3))
        k = int(np.argmin(d)); match[i] = j0 + k; diff[i] = d[k]
    np.savez(sys.argv[3], mG=mG, aG=aG, match=match, diff=diff, mF=np.array(mF), aF=np.array(aF))
    off = aG[match] - mG
    print('frames', len(mG), 'median offset arcade-MD G %.0f, median thumb diff %.2f' % (np.median(off), np.median(diff)))
