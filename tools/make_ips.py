#!/usr/bin/env python3
"""make_ips.py <original_rebuilt_68k.bin> <patched.bin> <out.ips>
IPS against the rebuilt 2 MiB program image (tools/rebuild_rom.py output), so the
patch can be shared without distributing any arcade data. RLE not used."""
import sys
a = open(sys.argv[1], 'rb').read(); b = open(sys.argv[2], 'rb').read()
assert len(a) <= len(b) <= 0x1000000
a = a + bytes(len(b) - len(a))      # 4 MiB build: the IPS also extends the file
out = bytearray(b'PATCH'); i = 0; n = 0
while i < len(b):
    if a[i] == b[i]:
        i += 1; continue
    j = i
    while j < len(b) and (a[j] != b[j] or (j + 1 < len(b) and a[j+1] != b[j+1] and j - i < 0xFFF0)) and j - i < 0xFFFF:
        j += 1
    if i == 0x454F46:  # 'EOF' offset would be misread; start one byte earlier
        i -= 1
    out += i.to_bytes(3, 'big') + (j - i).to_bytes(2, 'big') + b[i:j]; n += 1; i = j
out += b'EOF'
open(sys.argv[3], 'wb').write(out)
print(f"IPS: {n} records, {len(out)} bytes")
