#!/usr/bin/env python3
"""mkfont.py <out.bin> : 8x8 font for ASCII 32-127 as Mega Drive 4bpp tiles (colour 1 on 0),
rendered from DejaVu Sans Mono Bold (system font, nothing taken from the game)."""
import sys
from PIL import Image, ImageDraw, ImageFont
f = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf', 9)
out = bytearray()
for c in range(32, 128):
    im = Image.new('L', (8, 8), 0); d = ImageDraw.Draw(im)
    d.text((1, -2), chr(c), font=f, fill=255)
    px = im.load()
    for y in range(8):
        row = 0
        for x in range(8):
            row = (row << 4) | (1 if px[x, y] > 110 else 0)
        out += row.to_bytes(4, 'big')
if len(sys.argv) > 2:
    for c in sys.argv[2]:
        i = ord(c) - 32
        for y in range(8):
            print(''.join('#' if out[i * 32 + y * 4 + x // 2] >> (4 * (1 - x % 2)) & 1 else '.' for x in range(8)))
open(sys.argv[1], 'wb').write(out)
