#!/usr/bin/env python3
"""mktitletext.py <out.bin> [text] : the credit line shown on the title screen (v0.05).
Output: byte cell count, byte 0, then per 8x8 cell 8 bytes of text bits and 8 bytes of
shadow bits (1 px right and down).  Glyphs: a small hand-drawn bold 7x7 pixel font
(2-pixel stems for CRT legibility, v0.05.1; descenders use the 8th row) defined
below (nothing taken from the game or from other software)."""
import sys
G = {
 # v0.05.1: bold CRT font.  Vertical stems are 2 pixels wide (1-pixel verticals blur on a composite /
 # RF CRT in H40), horizontal strokes 1 pixel (scanlines keep them sharp); glyphs 7 pixels wide in
 # the 8-pixel cell, so column 7 stays free for the shadow and the letter gap.
 ' ': [],
 '.': ['', '', '', '', '', '  ##', '  ##'],
 'P': ['######', '##   ##', '##   ##', '######', '##', '##', '##'],
 'R': ['######', '##   ##', '##   ##', '######', '## ##', '##  ##', '##   ##'],
 'a': ['', '', ' #####', '     ##', ' ######', '##   ##', ' ######'],
 'b': ['##', '##', '######', '##   ##', '##   ##', '##   ##', '######'],
 'c': ['', '', ' #####', '##', '##', '##', ' #####'],
 'e': ['', '', ' #####', '##   ##', '#######', '##', ' #####'],
 'g': ['', '', ' ######', '##   ##', '##   ##', ' ######', '     ##', ' #####'],
 'i': ['  ##', '', ' ###', '  ##', '  ##', '  ##', ' ####'],
 'l': [' ###', '  ##', '  ##', '  ##', '  ##', '  ##', ' ####'],
 'n': ['', '', '######', '##   ##', '##   ##', '##   ##', '##   ##'],
 'o': ['', '', ' #####', '##   ##', '##   ##', '##   ##', ' #####'],
 'p': ['', '', '######', '##   ##', '##   ##', '######', '##', '##'],
 'r': ['', '', '## ###', '###  ##', '##', '##', '##'],
 's': ['', '', ' ######', '##', ' #####', '     ##', '######'],
 't': [' ##', ' ##', '#####', ' ##', ' ##', ' ##', '  ###'],
 'y': ['', '', '##   ##', '##   ##', '##   ##', ' ######', '     ##', ' #####'],
}
text = sys.argv[2] if len(sys.argv) > 2 else 'Port by Retroplayingbcn'
n = 28                                            # cells of TxtCells (md_compat.s): plane A columns 6-33
W = 8 * n
left = (W - 8 * len(text)) // 2                   # centred to the pixel
pix = [[0] * (W + 2) for _ in range(10)]
for i, c in enumerate(text):
    for y, row in enumerate(G[c]):
        for x, ch in enumerate(row):
            if ch == '#': pix[y][left + 8 * i + x] = 1
on = lambda x, y: 0 <= y < 8 and 0 <= x < W and pix[y][x]
out = bytearray()
for i in range(n):
    t = bytearray(); s = bytearray()
    for y in range(8):
        a = b = 0
        for x in range(8):
            X = 8 * i + x
            a = (a << 1) | (1 if on(X, y) else 0)
            b = (b << 1) | (1 if (not on(X, y) and on(X - 1, y - 1)) else 0)
        t.append(a); s.append(b)
    out += t + s
if len(sys.argv) > 3:
    for y in range(8): print(''.join('#' if on(x, y) else '.' for x in range(W)))
open(sys.argv[1], 'wb').write(bytes([n]) + bytes(1) + out)
