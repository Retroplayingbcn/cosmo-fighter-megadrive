#!/usr/bin/env python3
"""Read a MAME trace stream (FIFO) and keep the unique set of executed PCs + first disasm text."""
import sys
seen = {}
with open(sys.argv[1], 'r', errors='replace') as f:
    for line in f:
        if len(line) > 8 and line[6] == ':':
            pc = line[:6]
            if pc not in seen:
                seen[pc] = line[8:].rstrip()
with open(sys.argv[2], 'w') as o:
    for pc in sorted(seen, key=lambda x: int(x, 16) if all(c in '0123456789ABCDEFabcdef' for c in x) else -1):
        o.write(f"{pc}: {seen[pc]}\n")
print(len(seen), "unique PCs")
