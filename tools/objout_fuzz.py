#!/usr/bin/env python3
"""objout_fuzz.py ROM_REF ROM_NEW [N] - differential test of the sprite list writer (v0.07, OBJ_FAST).
Runs the arcade routine 0x38A2 (which jumps to ObjOut) of both ROMs on the Musashi 68000 core
(pip install machine68k) with N random object lists, with and without the Y edges, and compares the exact
sequence of VDP writes, SPR_CNT and SPR_YACC.  When ROM_NEW was built with EDGE_LATE=1 (ROM_NEW.sym has EdgePass)
the edges are taken from SPR_YLO/SPR_YHI after EdgePass and its cycles are printed apart.  Also prints the mean 68000 cycles (Musashi, no VDP waits).
Lists include empty/parked/off-screen pieces and SAT overflow.  Since v1.0.1 ROM_NEW must also survive a VBlank in
the middle of the list building: 0 pieces counted (nothing written, list kept) and objects with 0 pieces (skipped)."""
import os, random, re, struct, sys
import machine68k as mk

SPR_CNT, SPR_MAP, YACC, Y_ON = 0xFF05B0, 0xFF05D0, 0xFF0A00, 0xFF0E04

ECH_N, YLO = 0xFF05FA, 0xFF0A10

def addr(fn, name):
    m = re.search(r'^(\w+) \w %s$' % name, open(fn).read(), re.M) if os.path.exists(fn) else None
    return m and int(m.group(1), 16)

M = mk.Machine(mk.CPUType.M68000, 16384)     # Musashi is a singleton: one machine, ROM swapped per run

class Rom:
    mem, cpu = M.mem, M.cpu
    def __init__(self, fn):
        self.edge = addr(fn + '.sym', 'EdgePass'); self.ylo = addr(fn + '.sym', 'SPR_YLO') or YLO; self.ecyc = 0
        self.rom = open(fn, 'rb').read()[:0x90000]; self.w = []   # all 68000 code is below 0x90000
    def trace(self, mode, width, addr, val):
        if mode == 'W' and 0xC00000 <= addr < 0xC00010: self.w.append((addr, width, val))
        return 0
    def run(self, ram, regs):
        self.mem.w_block(0, self.rom); self.mem.w16(0x400, 0x60FE)       # return address: bra.s *
        self.mem.set_trace_func(self.trace)
        self.mem.w_block(0xFF0000, bytes(ram)); self.w.clear()
        c = self.cpu
        c.w_sr(0x2700); c.w_sp(0xFFFFF000 & 0xFFFFFF); c.w_pc(0x38A2)
        for i, v in enumerate(regs): c.w_reg(mk.Register(i), v)
        self.mem.w32(0xFFF000, 0x400)
        self.mem.set_trace_mode(True)
        cyc = 0
        while c.r_pc() != 0x400:
            cyc += c.execute(4).cycles
            if cyc > 3000000: raise SystemExit('runaway')
        self.mem.set_trace_mode(False)
        out = []
        for a, wd, v in self.w:                              # as 16-bit bus writes
            out += [(a, v >> 16), (a, v & 0xFFFF)] if wd == 2 else [(a, v)]      # width 2 = long
        r = self.mem.r_block(0xFF0000, 0x10000)
        ed = bytes(r[0xA00:0xA10])
        if self.edge and ram[Y_ON & 0xFFFF]:                 # edges measured later, from the noted chains
            self.ecyc = 0
            if self.mem.r16(ECH_N):
                c.w_sr(0x2700); c.w_sp(0xFFF000); c.w_pc(self.edge)
                while c.r_pc() != 0x400: self.ecyc += c.execute(4).cycles
                ed = bytes(self.mem.r_block(self.ylo & 0xFFFFFF, 16))
            else: ed = b'\xff' * 8 + bytes(8)
        return out, bytes(r[0x5B0:0x5B8]), ed, cyc

def make(rnd, typical):
    ram = bytearray(0x10000)
    p16 = lambda a, v: ram.__setitem__(slice(a & 0xFFFF, (a & 0xFFFF) + 2), struct.pack('>H', v & 0xFFFF))
    total = 0; pc = 0x9000; ob = 0xB000
    for prio in range(16):
        n = rnd.choice([0, 0, 0, 1, 1, 2, 3, 5]) if typical else rnd.randrange(0, 12)
        p16(0xD400 + prio * 32, n)
        for k in range(n):
            if k > 14: break
            cnt = rnd.choice([1, 1, 1, 2, 4, 8, 12, 20] if typical else [1, 2, 3, 7, 15, 40, 90])
            p16(0xD402 + prio * 32 + 2 * k, ob); p16(ob + 38, pc & 0xFFFF); p16(ob + 40, cnt); ob += 42
            pal = rnd.randrange(4)
            for _ in range(cnt):
                if not typical and rnd.random() < .3: pal = rnd.randrange(4)
                y = rnd.randrange(100, 360) if rnd.random() < .95 else rnd.choice([0, 96, 120, 127, 128, 351, 352, 511, 0xFFF0])
                if pc < 0xAFF0:
                    p16(pc, y); p16(pc + 2, rnd.randrange(16) << 8); p16(pc + 4, rnd.getrandbits(16) & 0x9FFF | pal << 13); p16(pc + 6, rnd.randrange(512)); pc += 8
            total += cnt
    p16(0xE106, total); p16(0xE08C, 0xD000)
    for i in range(4):
        p16(SPR_CNT + 2 * i, rnd.randrange(50)); p16(SPR_MAP + 2 * i, rnd.randrange(4) << 13)
        p16(YACC + 2 * i, rnd.choice([0xFFFF, rnd.randrange(128, 352)])); p16(YACC + 8 + 2 * i, rnd.choice([0, rnd.randrange(128, 352)]))
    ram[Y_ON & 0xFFFF] = rnd.choice([0, 0xFF]); p16(ECH_N, 0)
    if LATE and ram[Y_ON & 0xFFFF]: ram[0xA00:0xA10] = b'\xff' * 8 + bytes(8)     # as VInt leaves them
    return ram

a, b = Rom(sys.argv[1]), Rom(sys.argv[2])
N = int(sys.argv[3]) if len(sys.argv) > 3 else 2000
rnd = random.Random(7); st = {}; LATE = bool(b.edge); late = []
for i in range(N):
    typ = i % 2 == 0
    ram = make(rnd, typ); regs = [rnd.getrandbits(32) for _ in range(15)]
    x, y = a.run(ram, regs), b.run(ram, regs)
    if x[:3] != y[:3]:
        k = next((j for j, (p, q) in enumerate(zip(x[0], y[0])) if p != q), None)
        raise SystemExit('DIFFERENT at case %d: vdp %d/%d first %s cnt %s/%s yacc %s/%s' % (i, len(x[0]), len(y[0]), k, x[1].hex(), y[1].hex(), x[2].hex(), y[2].hex()))
    if typ and LATE and ram[Y_ON & 0xFFFF]: late.append(b.ecyc)
    if typ: st.setdefault('edges' if ram[Y_ON & 0xFFFF] else 'no edges', []).append((x[3], y[3], (len(x[0]) - 4) / 4))
print('%d random lists: identical VDP writes, SPR_CNT, SPR_YACC' % N)
for k, v in sorted(st.items()):
    n = len(v); print('%-9s %d typical lists, %.1f pieces: %.0f -> %.0f cycles' % (k, n, sum(t[2] for t in v) / n, sum(t[0] for t in v) / n, sum(t[1] for t in v) / n))

# --- v1.0.1: VBlank in the middle of the list building ---
for i in range(300):
    ram = make(rnd, True); regs = [rnd.getrandbits(32) for _ in range(15)]
    tot = struct.unpack_from('>H', ram, 0xE106)[0]; lists = [ram[0xD400 + 32 * k:0xD402 + 32 * k] for k in range(16)]
    if not any(map(any, lists)): continue
    z = bytearray(ram); z[0xE106:0xE108] = bytes(2)
    w = [q for q in b.run(z, regs)[0] if q[0] < 0xC00004]
    after = b.mem.r_block(0xFF0000, 0x10000)
    if w or [bytes(after[0xD400 + 32 * k:0xD402 + 32 * k]) for k in range(16)] != [bytes(q) for q in lists]:
        raise SystemExit('0 pieces counted: %d VRAM words written or lists lost' % len(w))
    k = next(k for k in range(16) if any(lists[k])); o = struct.unpack_from('>H', ram, 0xD402 + 32 * k)[0]
    n = struct.unpack_from('>H', ram, o + 40)[0]; ram[o + 40:o + 42] = bytes(2); ram[0xE106:0xE108] = struct.pack('>H', tot - n)
    w = [q for q in b.run(ram, regs)[0] if q[0] < 0xC00004]
    if tot - n and len(w) != 4 * min(tot - n, 79) + 2: raise SystemExit('object with 0 pieces: %d words for %d pieces' % (len(w), tot - n))
print('300 lists cut by the VBlank: no runaway')
if late: print('EdgePass after the DMA: %.0f cycles' % (sum(late) / len(late)))

# --- ScanBG (needs the .sym files next to the builds: ROM.sym) ---
if os.path.exists(sys.argv[1] + '.sym') and os.path.exists(sys.argv[2] + '.sym'):
    tot = [0, 0]
    n = 0
    for i in range(N // 4):
        cells = []; pal = 0
        while len(cells) < 128:
            pal = rnd.randrange(4) if rnd.random() < .3 else pal
            cells += [rnd.choice([0, 0x6000, 0x800, 1 + rnd.randrange(0x7FF) | pal << 13 | rnd.getrandbits(1) << 15])] * rnd.randrange(1, 9)
        res = []
        base = bytearray(rnd.getrandbits(8) for _ in range(0x10000))
        base[0x5C0:0x5D0] = bytes(rnd.choice([0, 1, 3]) if j % 2 == 0 else rnd.randrange(256) for j in range(16))
        pos = rnd.randrange(32) * 128; base[0x5E4:0x5E6] = struct.pack('>H', pos)
        for k, (r, fn) in enumerate(((a, sys.argv[1]), (b, sys.argv[2]))):
            pc = addr(fn + '.sym', 'ScanBG'); c = r.cpu
            r.mem.w_block(0, r.rom); r.mem.w16(0x400, 0x60FE); r.mem.w_block(0xFF0000, bytes(base)); r.mem.w32(0xFFF000, 0x400)
            idx = [0]
            def tr(mode, width, ad, val, idx=idx, r=r):
                if ad == 0xC00000 and mode == 'R':
                    idx[0] += 1
                    if idx[0] < 128: r.mem.w16(0xC00000, cells[idx[0]])
                return 0
            r.mem.w16(0xC00000, cells[0]); r.mem.set_trace_func(tr); r.mem.set_trace_mode(True)
            c.w_sr(0x2700); c.w_sp(0xFFF000); c.w_pc(pc)
            while c.r_pc() != 0x400: tot[k] += c.execute(4).cycles
            r.mem.set_trace_mode(False)
            res.append((idx[0], bytes(r.mem.r_block(0xFF05C0, 0x28))))
        if res[0] != res[1]: raise SystemExit('ScanBG DIFFERENT case %d %s' % (i, res))
        n += 1
    print('%d random ScanBG steps: identical BG_ACC/BG_USE; %.0f -> %.0f cycles per call' % (n, tot[0] / n, tot[1] / n))
