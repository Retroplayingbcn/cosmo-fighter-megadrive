#!/usr/bin/env python3
"""vislines.py (v0.05.1) - from VDPFULL dumps (tools/mame/sync_capture.lua VDPFULL=dir), per frame:
visible pixels of every bg palette line (planes A/B after priority/occlusion), bg cells inside the
visible window (no occlusion), whole-plane cells (what ScanBG counts), and the sprite lines merged by
the allocator.  usage: vislines.py DUMP.bin...   (numpy)"""
import sys, struct, numpy as np

def load(fn):
    d = open(fn, 'rb').read()
    r = dict(vram=np.frombuffer(d[:0x10000], np.uint8), vs=struct.unpack('>40H', d[0x10000:0x10050]),
             cram=struct.unpack('>64H', d[0x10080:0x10100]), regs=d[0x10100:0x10118],
             shadow=struct.unpack('>320H', d[0x10118:0x10398]), misc=struct.unpack('>20H', d[0x10398:0x103c0]))
    return r

def tiles_pix(vram):
    v = vram.reshape(2048, 8, 4)
    hi = v >> 4; lo = v & 15
    return np.stack([hi, lo], -1).reshape(2048, 8, 8)

def render(r):
    vram, regs, vs = r['vram'], r['regs'], r['vs']
    words = vram.view('>u2')
    h40 = (regs[12] & 0x81) != 0; W = 320 if h40 else 256; H = 224
    hs = [32, 64, 0, 128][regs[16] & 3]; vsz = [32, 64, 0, 128][(regs[16] >> 4) & 3]
    ntA = (regs[2] & 0x38) << 10; ntB = (regs[4] & 7) << 13; hsb = (regs[13] & 0x3f) << 10
    sat = (regs[5] & (0x7e if h40 else 0x7f)) << 9
    hmode = regs[11] & 3; vmode = (regs[11] >> 2) & 1
    TP = tiles_pix(vram)
    out = {}
    ys = np.arange(H)[:, None]; xs = np.arange(W)[None, :]
    for nm, nt, which in (('A', ntA, 0), ('B', ntB, 1)):
        if hmode == 0: hsc = np.full((H, 1), words[(hsb >> 1) + which])
        elif hmode == 2: hsc = words[(hsb >> 1) + (np.arange(H) & ~7) * 2 + which][:, None]
        else: hsc = words[(hsb >> 1) + np.arange(H) * 2 + which][:, None]
        hsc = hsc.astype(np.int32) & 0x3ff
        if vmode == 0: vsc = np.full((1, W), vs[which])
        else: vsc = np.array([vs[min(39, (x >> 4) * 2 + which)] for x in range(W)])[None, :]
        px = (xs - hsc) & (hs * 8 - 1); py = (ys + vsc.astype(np.int32)) & (vsz * 8 - 1)
        t = words[(nt >> 1) + (py >> 3) * hs + (px >> 3)].astype(np.int32)
        tx = px & 7; ty = py & 7
        tx = np.where(t & 0x800, 7 - tx, tx); ty = np.where(t & 0x1000, 7 - ty, ty)
        c = TP[t & 0x7ff, ty, tx]
        out[nm] = (c, (t >> 13) & 3, (t >> 15) & 1)
        # window cells (no occlusion) and whole plane cells
        allt = words[(nt >> 1):(nt >> 1) + hs * vsz].astype(np.int32)
        out[nm + 'all'] = np.bincount(((allt >> 13) & 3)[(allt & 0x7ff) != 0], minlength=4)
        cells = np.unique(((py >> 3) * hs + (px >> 3)).ravel())
        wt = words[(nt >> 1) + cells].astype(np.int32)
        out[nm + 'win'] = np.bincount(((wt >> 13) & 3)[(wt & 0x7ff) != 0], minlength=4)
    # sprites
    sc = np.zeros((H, W), np.int32); sl_ = np.zeros((H, W), np.int32); sp_ = np.zeros((H, W), np.int32)
    link = 0; n = 0; order = []
    while True:
        a = (sat >> 1) + link * 4
        y = words[a] & 0x3ff; sl = int(words[a + 1]); at = int(words[a + 2]); x = words[a + 3] & 0x1ff
        order.append((int(y), sl, at, int(x))); link = sl & 0x7f; n += 1
        if link == 0 or n >= 80: break
    for (y, sl, at, x) in reversed(order):
        wc = ((sl >> 10) & 3) + 1; hc = ((sl >> 8) & 3) + 1
        for cy in range(hc * 8):
            sy = y - 128 + cy
            if not 0 <= sy < H: continue
            ty = cy if not at & 0x1000 else hc * 8 - 1 - cy
            for cxb in range(wc):
                for k in range(8):
                    cx = cxb * 8 + k; sx = x - 128 + cx
                    if not 0 <= sx < W: continue
                    tx = cx if not at & 0x800 else wc * 8 - 1 - cx
                    tt = ((at & 0x7ff) + (tx >> 3) * hc + (ty >> 3)) & 0x7ff
                    c = TP[tt, ty & 7, tx & 7]
                    if c: sc[sy, sx] = c; sl_[sy, sx] = (at >> 13) & 3; sp_[sy, sx] = (at >> 15) & 1
    # priority: B lo < A lo < S lo < B hi < A hi < S hi
    best = np.full((H, W), -1); lay = np.full((H, W), -1); lin = np.zeros((H, W), np.int32)
    for k, (c, l, p) in enumerate((out['B'], out['A'], (sc, sl_, sp_))):
        key = np.where(c != 0, p * 4 + k, -1)
        m = key > best
        best = np.where(m, key, best); lay = np.where(m, k, lay); lin = np.where(m, l, lin)
    vis_bg = [int(((lay == 0) | (lay == 1))[lin == m].sum()) for m in range(4)]
    vis_bg = [int((((lay == 0) | (lay == 1)) & (lin == m)).sum()) for m in range(4)]
    vis_sp = [int(((lay == 2) & (lin == m)).sum()) for m in range(4)]
    return dict(vis_bg=vis_bg, vis_sp=vis_sp, win=list(out['Awin'] + out['Bwin']), all=list(out['Aall'] + out['Ball']))

if __name__ == '__main__':
    for fn in sys.argv[1:]:
        r = load(fn); v = render(r); m = r['misc']
        spr_use = m[0:4]; bg_use = m[8:12]; spr_map = [x >> 13 for x in m[12:16]]; md_src = m[16:20]
        merged = [s for s in range(4) if spr_use[s] and md_src[spr_map[s]] != 0x200 + s * 32]
        print(fn.split('/')[-1], 'BG_USE', bg_use, 'all', v['all'], 'win', v['win'], 'vis', v['vis_bg'],
              'SPR_USE', spr_use, 'MD_SRC', ['%03X' % x for x in md_src], 'merged', merged,
              'owned_invisible', [k for k in range(4) if bg_use[k] and not v['vis_bg'][k]])
