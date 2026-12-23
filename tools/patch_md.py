#!/usr/bin/env python3
"""Apply the System C-2 -> Mega Drive patch set to the rebuilt sonicfgt 68000 image.

Usage: patch_md.py <sonicfgt_68k.bin> <md_compat.bin> <ram_layout.json> <out.bin> <patchlog.txt>
                   [--blob ADDR:FILE:DESCRIPTION ...]   (data placed in all-zero ROM gaps)

Every patch checks the original bytes first (the build aborts on any mismatch) and
is recorded with old/new bytes in the patch log.  Nothing is invented: each site
comes from static disassembly cross-checked with MAME 0.264 access traces (see
docs/hw_access_sites.md).
"""
import sys, json, struct, hashlib

COMPAT_BASE = 0x080000
JT_RESET, JT_VINT, JT_YM0, JT_YM1, JT_PAL_A0, JT_PAL_A1 = (COMPAT_BASE + 4 * i for i in range(6))
DIP_CONST = COMPAT_BASE + 0x1C
JT_SPROUT = COMPAT_BASE + 0x20   # 4 x 0xFF in ROM (coinage / DSW defaults)
JT_UPD = COMPAT_BASE + 0x24
JT_HINT = COMPAT_BASE + 0x28
JT_IDLE = COMPAT_BASE + 0x2C
JT_DMA = COMPAT_BASE + 0x30
JT_WAIT = COMPAT_BASE + 0x34

def main():
    src, compat_path, layout_path, out_path, log_path = sys.argv[1:6]
    rom = bytearray(open(src, 'rb').read())
    assert len(rom) == 0x200000, "expected 2 MiB rebuilt program space"
    orig = bytes(rom)
    rom4m = '--rom4m' in sys.argv        # v0.04 experiments: 4 MiB cartridge (PCM above 0x200000)
    if rom4m:
        sys.argv.remove('--rom4m'); rom += bytes(0x200000)
    compat = open(compat_path, 'rb').read()
    lay = json.load(open(layout_path))
    SH_IO, SH_PROT, SH_CTRL, SH_UPD = (int(lay[k], 16) for k in ("SH_IO", "SH_PROT", "SH_CTRL", "SH_UPD"))
    log = []

    def put(addr, old, new, why):
        old = bytes(old); new = bytes(new)
        cur = bytes(rom[addr:addr + len(old)])
        if cur != old:
            sys.exit(f"ABORT {addr:06X} {why}: expected {old.hex()} found {cur.hex()}")
        assert len(old) == len(new)
        rom[addr:addr + len(new)] = new
        if len(new) > 64:   # big blocks: log size and SHA-1 instead of the bytes
            log.append(f"{addr:06X}  {len(old)} bytes sha1 {hashlib.sha1(old).hexdigest()[:12]} -> sha1 {hashlib.sha1(new).hexdigest()[:12]}  {why}")
        else:
            log.append(f"{addr:06X}  {old.hex():<24s} -> {new.hex():<24s} {why}")

    L = lambda v: struct.pack('>I', v)
    W = lambda v: struct.pack('>H', v)

    # ---- 1. vectors -------------------------------------------------------
    put(0x000004, L(0x0000020E), L(JT_RESET), "vector RESET -> MD_Reset (TMSS/Z80/IO init, then 0x20E)")
    put(0x000078, L(0x000093FC), L(JT_VINT),  "vector IRQ6 (VBlank) -> MD_VInt wrapper, chains to 0x93FC")
    put(0x000070, L(0x000005CC), L(JT_HINT),  "vector IRQ4 (H-int) -> HInt (palette split); chains to 0x5CC when not armed by the compat layer")

    # ---- 2. Mega Drive header 0x100-0x1FF (unused user vectors 64-127) ----
    old_hdr = bytes(rom[0x100:0x200])
    assert old_hdr[:0xF0] == L(0x200) * 60, "0x100-0x1EF should be default vectors (0x200)"
    hdr = bytearray(b' ' * 0x100)
    def field(off, text, size):
        b = text.encode('ascii')[:size]
        hdr[off:off + size] = b + b' ' * (size - len(b))
    field(0x00, "SEGA MEGA DRIVE", 16)
    field(0x10, "(C)SEGA 1993.JUL", 16)
    field(0x20, "SEGASONIC COSMO FIGHTER MD PORT v1.0.1", 48)
    field(0x50, "SEGASONIC COSMO FIGHTER MD PORT v1.0.1", 48)
    field(0x80, "GM CFMD0001-11", 14)
    hdr[0x8E:0x90] = b'\0\0'                       # checksum, filled below
    field(0x90, "J", 16)
    hdr[0xA0:0xA8] = L(0) + L(len(rom) - 1)
    hdr[0xA8:0xB0] = L(0xFF0000) + L(0xFFFFFF)
    field(0xB0, "", 12); field(0xBC, "", 12)
    field(0xC8, "C2 arcade code + compat layer, NOT FOR SALE", 40)
    field(0xF0, "JUE", 16)
    put(0x100, old_hdr, hdr, "Mega Drive header (overwrites unused vectors 64-127; 0x1F0-0x1FF arcade bytes not read at runtime per MAME taps)")

    # ---- 3. compat layer in the empty 0x080000 gap ------------------------
    assert not any(rom[COMPAT_BASE:COMPAT_BASE + len(compat)]), "gap not empty"
    assert len(compat) < 0x10000
    put(COMPAT_BASE, bytes(len(compat)), compat, f"md_compat.bin ({len(compat)} bytes)")

    # ---- 3b. colour LUT (v0.02): C-2 15-bit colour -> nearest MD CRAM word ---
    # C-2 channel = 5 bits (4 + shared extra bit, MAME palette_w); 8-bit = pal5bit.
    # MD levels: measured from MAME genesis output (3-bit DAC, non-linear).
    MD_LEVELS = [0, 52, 87, 116, 144, 172, 206, 255]
    # COLOR_QUANT=chan: nearest level per channel (v0.02 first try; turns light
    #   greys teal/pink because each channel rounds a different way).
    # COLOR_QUANT=lab (default): among the 3x3x3 MD colours around that point,
    #   the one nearest in CIELAB (D65) keeps the hue of greys and skin tones.
    import os
    quant = os.environ.get("COLOR_QUANT", "lab")
    def near(v5):
        a = (v5 << 3) | (v5 >> 2)
        return min(range(8), key=lambda i: abs(MD_LEVELS[i] - a))
    def lab(r8, g8, b8):
        def lin(v):
            v /= 255.0
            return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
        r, g, b = lin(r8), lin(g8), lin(b8)
        x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
        y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        f = lambda t: t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
        fx, fy, fz = f(x), f(y), f(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    mdlab = {}
    def mdl(i, j, k):
        if (i, j, k) not in mdlab:
            mdlab[(i, j, k)] = lab(MD_LEVELS[i], MD_LEVELS[j], MD_LEVELS[k])
        return mdlab[(i, j, k)]
    def best(r5, g5, b5):
        nr, ng, nb = near(r5), near(g5), near(b5)
        if quant == "chan":
            return nr, ng, nb
        e8 = lambda v: (v << 3) | (v >> 2)
        L = lab(e8(r5), e8(g5), e8(b5))
        cand = [(i, j, k) for i in range(max(0, nr - 1), min(7, nr + 1) + 1)
                for j in range(max(0, ng - 1), min(7, ng + 1) + 1)
                for k in range(max(0, nb - 1), min(7, nb + 1) + 1)]
        return min(cand, key=lambda c: sum((p - q) ** 2 for p, q in zip(mdl(*c), L)))
    lut = bytearray()
    memo = {}
    for c in range(0x8000):
        r = ((c << 1) & 0x1e) | ((c >> 12) & 1)
        g = ((c >> 3) & 0x1e) | ((c >> 13) & 1)
        b = ((c >> 7) & 0x1e) | ((c >> 14) & 1)
        if (r, g, b) not in memo:
            memo[(r, g, b)] = best(r, g, b)
        qr, qg, qb = memo[(r, g, b)]
        lut += W((qb << 9) | (qg << 5) | (qr << 1))
    LUT_BASE = 0x090000
    assert not any(rom[LUT_BASE:LUT_BASE + len(lut)])
    put(LUT_BASE, bytes(len(lut)), lut, "colour LUT 32768 x CRAM word (%s quantisation)" % quant)

    # ---- 4. I/O operand retargeting (instruction length unchanged) --------
    def retarget(addr, ilen, old_ea, new_ea, why):
        ins = bytes(rom[addr:addr + ilen])
        k = ins.find(L(old_ea))
        assert k > 0 and ins.find(L(old_ea), k + 1) < 0, f"{addr:06X}: operand {old_ea:06X} not unique/found in {ins.hex()}"
        put(addr + k, L(old_ea), L(new_ea), f"[{addr:06X}] {why}: {old_ea:06X} -> {new_ea:06X}")

    def io(reg):           # 0x840000 + reg  (odd byte lanes, same layout in RAM)
        return SH_IO + reg

    sites = [
        # addr,   len, old EA,    new EA,        note
        (0x000234, 8, 0x800201, SH_CTRL, "moveb #7,ctrl"),
        (0x000242, 8, 0x840007, io(7), "moveb #0,portD"),
        (0x00024A, 8, 0x84000F, io(0xF), "moveb #$20,portH"),
        (0x000252, 8, 0x84001D, io(0x1D), "moveb #0,CNT"),
        (0x00025A, 8, 0x84001F, io(0x1F), "moveb #$88,DIR"),
        (0x000278, 8, 0x840005, io(5), "btst #7,portC (watchdog wait)"),
        (0x000282, 8, 0x84000F, io(0xF), "bset #5,portH"),
        (0x00028C, 8, 0x840007, io(7), "moveb #0,portD"),
        (0x00029A, 8, 0x84000F, io(0xF), "moveb #$10,portH"),
        (0x0002A2, 8, 0x800001, SH_PROT, "moveb #0,prot/palbase"),
        (0x0005E0, 8, 0x800201, SH_CTRL, "IRQ4: moveb e050,ctrl"),
        (0x0005E8, 8, 0x840007, io(7), "IRQ4: moveb e04f,portD"),
        (0x0031C8, 6, 0x84000F, io(0xF), "moveb d0,portH"),
        (0x0031E6, 6, 0x84000F, io(0xF), "moveb d0,portH"),
        (0x003E2E, 6, 0x840001, io(1), "lea portA,a0 (movep.l A..D + E)"),
        (0x004482, 6, 0x84000B, DIP_CONST, "lea portF,a0 -> ROM constants (read at boot after RAM clear, before first VBlank)"),
        (0x006DC2, 6, 0x840009, io(9), "moveb portE,d0"),
        (0x006F8C, 8, 0x840007, io(7), "moveb e04f,portD"),
        (0x006FDC, 8, 0x840007, io(7), "moveb e04f,portD"),
        (0x0070F8, 6, 0x840003, io(3), "btst d1,portB"),
        (0x00739C, 6, 0x840001, io(1), "btst d1,portA"),
        (0x0073C4, 6, 0x840009, io(9), "btst d1,portE"),
        (0x0082C8, 6, 0x84000F, io(0xF), "moveb d7,portH"),
        (0x008674, 6, 0x84000D, io(0xD), "moveb portG,d7"),
        (0x00868A, 6, 0x84000D, io(0xD), "moveb portG,d7"),
        (0x008724, 6, 0x84000B, io(0xB), "moveb portF,d7"),
        (0x00874C, 6, 0x84000B, io(0xB), "moveb portF,d7"),
        (0x00919C, 8, 0x84001D, io(0x1D), "moveb #$F0,CNT"),
        (0x0091B0, 8, 0x84001D, io(0x1D), "moveb #$F2,CNT"),
        (0x009406, 8, 0x800201, SH_CTRL, "IRQ6: moveb e050,ctrl"),
        (0x00940E, 8, 0x840007, io(7), "IRQ6: moveb e04f,portD"),
        (0x0094D8, 6, 0x84000F, io(0xF), "moveb d0,portH"),
        (0x009570, 6, 0x840009, io(9), "IRQ6: moveb portE,d0"),
        (0x00959A, 6, 0x840001, io(1), "IRQ6: moveb portA,d0"),
        (0x0095C4, 6, 0x840003, io(3), "IRQ6: moveb portB,d0"),
        (0x009650, 8, 0x800201, SH_CTRL, "moveb #7,ctrl"),
        (0x00967E, 6, 0x84000F, io(0xF), "moveb d0,portH"),
        (0x0096B2, 8, 0x800201, SH_CTRL, "moveb e050,ctrl"),
        (0x0126B2, 6, 0x840007, io(7), "moveb d0,portD"),
        (0x0126CA, 6, 0x840007, io(7), "moveb d0,portD"),
        (0x012708, 8, 0x84001D, io(0x1D), "bset #1,CNT (uPD reset/start line)"),
        (0x012758, 8, 0x84001D, io(0x1D), "bclr #1,CNT"),
        (0x012792, 8, 0x84000F, io(0xF), "bset #3,portH (sample bank)"),
        (0x01279C, 8, 0x84000F, io(0xF), "bclr #3,portH"),
        (0x0127AA, 8, 0x84000F, io(0xF), "bset #2,portH"),
        (0x0127B4, 8, 0x84000F, io(0xF), "bclr #2,portH"),
        (0x0127EE, 8, 0x84001D, io(0x1D), "bclr #1,CNT"),
        (0x012A1A, 8, 0x84001D, io(0x1D), "bclr #1,CNT"),
        (0x012A7A, 8, 0x84001D, io(0x1D), "bclr #1,CNT"),
    ]
    for a, n, o, nw, why in sites:
        retarget(a, n, o, nw, why)

    # ---- 4b. uPD7759 sample request -> Z80 sample player (v0.03) --------------
    put(0x01273C, bytes.fromhex("13c000880001"), W(0x4EB9) + L(JT_UPD), "moveb d0,uPD7759 port -> jsr UPD_Write (Z80 DAC player)")

    # ---- 4c. data blobs in empty gaps (Z80 driver image, PCM samples) -------
    args = sys.argv[6:]
    while args:
        if args[0] == '--blob':
            a, f, d = args[1].split(':', 2)
            a = int(a, 16); data = open(f, 'rb').read()
            assert not any(rom[a:a + len(data)]), f"gap at {a:06X} not empty"
            put(a, bytes(len(data)), data, f"{d} ({len(data)} bytes)")
            args = args[2:]
        elif args[0] == '--profile':
            put(0x003E1C, bytes.fromhex("44416100020a"), W(0x4EB9) + L(JT_IDLE),
                "PROFILE build only: frame wait loop result -> jsr IdleProf (idle-time counter)")
            args = args[1:]
        else:
            sys.exit("unknown argument " + args[0])

    # ---- 4d. palette distance tables for PalDistance (v0.04) -------------
    # indexed by a signed word from base+0x8000: entry (x+0x8000)&0xFFFF for x = c1<<8|c2
    rg = bytearray(0x10000); bb = bytearray(0x10000)
    for x in range(0x10000):
        a, b = x >> 8, x & 0xFF
        i = (x + 0x8000) & 0xFFFF
        rg[i] = abs((a & 15) - (b & 15)) + abs((a >> 4) - (b >> 4))
        bb[i] = abs((a & 15) - (b & 15))
    put(0x1E0000, bytes(0x10000), bytes(rg), "palette distance table |dR|+|dG| (low bytes of two C-2 colours)")
    put(0x1F0000, bytes(0x10000), bytes(bb), "palette distance table |dB| (high bytes of two C-2 colours)")

    # ---- 5. palette RAM base: lea 0x8C0000,An -> jsr PalBase_An -----------
    for a, reg in [(0x003696, 0), (0x003C96, 0), (0x003CDE, 0), (0x00450C, 0), (0x007B16, 0), (0x0082CE, 0), (0x009684, 1)]:
        opc = 0x41F9 | (reg << 9)
        put(a, W(opc) + L(0x8C0000), W(0x4EB9) + L(JT_PAL_A1 if reg else JT_PAL_A0),
            f"lea $8C0000,a{reg} -> jsr PalBase_A{reg} (palette shadow, bank from port H)")

    # ---- 6. YM3438 @0x840101.. -> YM2612 @0xA04000 ------------------------
    for a in (0x003370, 0x003422):
        put(a, bytes.fromhex("32b8e09632b8e098"), W(0x4EB9) + L(JT_DMA) + W(0x4E71),
            "68k->VDP DMA start (2 command words) -> jsr DMA_Kick (Z80 held off the 68k bus during the DMA)")
    put(0x003E12, bytes.fromhex("41f880084a505dc9fffc"), W(0x4EB9) + L(JT_WAIT) + W(0x4E71) + W(0x4E71),
        "frame wait loop -> jsr FrameWait (same loop; no timeout while paused with Start)")
    put(0x012C1A, bytes.fromhex("4a3900840101"), W(0x4EF9) + L(JT_YM0), "YM part 0 write -> jmp YM_Write0")
    put(0x012C3A, bytes.fromhex("4a3900840101"), W(0x4EF9) + L(JT_YM1), "YM part 1 write -> jmp YM_Write1")

    # ---- 6b. sprite list writer: remap the palette line of every sprite (v0.02)
    put(0x0038E4, bytes.fromhex("3a9b321b82403a813a9b3a9b"), W(0x4EF9) + L(JT_SPROUT) + bytes.fromhex("4e714e714e71"),
        "sprite piece loop 0x38E4-0x38F9 -> jmp ObjOut (palette line remap, usage count, Y edges; returns to 0x38FA/0x3906)")

    # ---- 7. VDP: IE0 must be set on MD (C-2 IRQ6 comes from the Z80-INT line)
    for a in [0x2b0, 0x3bc, 0x472, 0x62a, 0x6dc, 0x8be, 0x99e, 0xdb2, 0xe84, 0x1674, 0x1742,
              0x17bc, 0x17f2, 0x1ee8, 0x1fa2, 0x2496, 0x2550, 0x2a72, 0x2b38]:
        v = struct.unpack('>H', rom[a + 2:a + 4])[0]
        assert rom[a:a + 2] == b'\x33\xfc' and v in (0x8144, 0x8104)
        put(a + 2, W(v), W(v | 0x20), "VDP reg1 immediate: set IE0 (VInt enable)")
    put(0x0031F2, W(0x8104), W(0x8124), "VDP reg1 base (or e083): set IE0")
    for a in [0x3324, 0x33d6, 0x3470]:
        put(a, bytes.fromhex("00000014"), bytes.fromhex("00000034"), "reg1 DMA-on value: keep IE0")
    for a in [0x338c, 0x3436, 0x34cc]:
        put(a, bytes.fromhex("00000004"), bytes.fromhex("00000024"), "reg1 DMA-off value: keep IE0")
    put(0x003716, W(0x8104), W(0x8124), "VDP init table reg1: set IE0")
    # reg 12 = 0x51 on C-2: RS1 without RS0, VSYNC/HSYNC pin modes and SPR/PIX colour bus
    # (the C-2 takes the colour index from the VDP pixel bus).  On a real MD this is an
    # invalid / external-sync setting.  MAME renders the game 320 px wide, so use H40
    # (RS0+RS1) with internal sync and no shadow/highlight.
    # v0.06: plane row refresh flag (bit 3 of 12(a5), set by the scroll update when the scroll crosses an
    # 8-pixel row, consumed with bclr by the VBlank row writer 0x39D0). The arcade stores it with move.b,
    # so a second scroll update before the VBlank writer runs clears a pending row: the row is never
    # written (full-width band of the plane behind, seen on HW and GPGX in the fortress). or.b keeps it.
    put(0x00396C, bytes.fromhex('1b41000c'), bytes.fromhex('832d000c'),
        "scroll row flag move.b d1,12(a5) -> or.b d1,12(a5): a pending row refresh is never lost (v0.06)")
    put(0x003714, W(0x8006), W(0x8004), "VDP init table reg0 0x06 -> 0x04: M3 (HV counter latch) off so the V counter runs (Z80 voice timing); the game never reads the HV counter")
    put(0x00372C, W(0x8C51), W(0x8C81), "VDP init table reg12 0x51 -> 0x81 (H40 320px as rendered by MAME, internal sync, no ext. colour bus)")
    put(0x003296, W(0x8C51), W(0x8C81), "VDP reg12 base (or e094) 0x51 -> 0x81")

    # ---- 8. checksum --------------------------------------------------------
    s = 0
    for i in range(0x200, len(rom), 2):
        s = (s + (rom[i] << 8 | rom[i + 1])) & 0xFFFF
    put(0x18E, b'\0\0', W(s), "header checksum")

    open(out_path, 'wb').write(rom)
    with open(log_path, 'w') as f:
        f.write(f"# input  sha256 {hashlib.sha256(orig).hexdigest()}\n")
        f.write(f"# output sha256 {hashlib.sha256(rom).hexdigest()}\n")
        f.write(f"# {len(log)} patches\n")
        f.write("\n".join(log) + "\n")
    print(f"{len(log)} patches applied, checksum {s:04X}")

if __name__ == "__main__":
    main()
