#!/usr/bin/env python3
"""Reconstruct the SegaSonic Cosmo Fighter (sonicfgt, World) 68000 program space.

Usage: rebuild_rom.py <dir_or_zip_with_romset> <out_dir>
Layout follows MAME segac2.cpp ROM_START(sonicfgt): region maincpu 0x200000,
ROM_LOAD16_BYTE interleave. Gaps are left at 0x00 (MAME region fill, no ROMREGION_ERASEFF).
"""
import sys, os, zlib, hashlib, zipfile, json

ROMS = {
    "epr-17178.ic32": (0x000000, 0, "e05b7388", "38fd175c265986a14d1365e3a403e12fbc6c73c3"),
    "epr-17177.ic31": (0x000000, 1, "7c2ec4eb", "f74f21f5dcfbf6ee902c2a44fed908a628d60363"),
    "epr-17180.ic34": (0x100000, 0, "8933e91c", "5dc7451874f97e0e5d0c666800c26907b9abf5f5"),
    "epr-17179.ic33": (0x100000, 1, "0ae979cd", "a4d4f096e976d4993123de0c2505382f878ea42a"),
    "epr-17176.ic4":  (None, None, "4211745d", "710f7dab436bf0551b95786efc5ea4303c0fd5ec"),
}

def load(src):
    data = {}
    if os.path.isdir(src):
        for n in ROMS:
            data[n] = open(os.path.join(src, n), "rb").read()
    else:
        z = zipfile.ZipFile(src)
        names = z.namelist()
        inner = [n for n in names if n.lower().endswith(".zip")]
        if inner and not any(n in names for n in ROMS):
            import io
            z = zipfile.ZipFile(io.BytesIO(z.read(inner[0])))
        for n in ROMS:
            data[n] = z.read(n)
    return data

def main():
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    data = load(src)
    report = {}
    for n, (base, odd, crc, sha) in ROMS.items():
        b = data[n]
        c = "%08x" % zlib.crc32(b); s = hashlib.sha1(b).hexdigest()
        ok = (c == crc and s == sha and len(b) == 0x40000)
        report[n] = {"size": len(b), "crc32": c, "sha1": s, "ok": ok}
        print(f"{n:16s} size={len(b):#x} crc32={c} sha1={s} {'OK' if ok else 'MISMATCH'}")
        if not ok:
            sys.exit("ROM validation failed: " + n)
    prog = bytearray(0x200000)          # MAME fill value 0x00
    for n, (base, odd, *_ ) in ROMS.items():
        if base is None: continue
        b = data[n]
        prog[base + odd: base + odd + 2 * len(b): 2] = b
    open(os.path.join(out, "sonicfgt_68k.bin"), "wb").write(prog)
    open(os.path.join(out, "sonicfgt_upd7759.bin"), "wb").write(data["epr-17176.ic4"])
    for f in ("sonicfgt_68k.bin", "sonicfgt_upd7759.bin"):
        b = open(os.path.join(out, f), "rb").read()
        print(f"{f}: {len(b):#x} bytes sha256={hashlib.sha256(b).hexdigest()}")
    json.dump(report, open(os.path.join(out, "rom_validation.json"), "w"), indent=1)

if __name__ == "__main__":
    main()
