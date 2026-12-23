#!/usr/bin/env python3
"""apply_ips.py <in.bin> <patch.ips> <out.bin>  (plain + RLE IPS)"""
import sys
d = bytearray(open(sys.argv[1], 'rb').read()); p = open(sys.argv[2], 'rb').read()
assert p[:5] == b'PATCH'; i = 5
while p[i:i+3] != b'EOF':
    off = int.from_bytes(p[i:i+3], 'big'); n = int.from_bytes(p[i+3:i+5], 'big'); i += 5
    end = off + (n or int.from_bytes(p[i:i+2], 'big'))
    if end > len(d): d += bytes(end - len(d))     # patch extends the file (4 MiB build)
    if n == 0:
        rl = int.from_bytes(p[i:i+2], 'big'); d[off:off+rl] = p[i+2:i+3] * rl; i += 3
    else:
        d[off:off+n] = p[i:i+n]; i += n
open(sys.argv[3], 'wb').write(d)
