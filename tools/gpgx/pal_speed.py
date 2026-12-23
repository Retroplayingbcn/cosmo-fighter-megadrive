#!/usr/bin/env python3
"""pal_speed.py ROM OUT [--region pal|ntsc-u] : game speed check for the PAL compensation (v0.05).
Coin at host frame 400, fire pattern; logs per 60 host frames the arcade VBlank counter 0xFF8004,
the game state 0xFFE090 and the doubled VBlanks; reports the host frames (and seconds) from the coin
to the end of the game (state back to 0x20 = attract), the game time rate and the lag."""
import sys, os
rom, out = sys.argv[1], sys.argv[2]
region = sys.argv[sys.argv.index('--region') + 1] if '--region' in sys.argv else 'pal'
os.makedirs(out, exist_ok=True)
sys.argv = [sys.argv[0], rom, out, '--region', region, '--psg', '0']
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'run_gpgx.py')).read()
exec(src.split('while fc < a.maxframes:')[0])
fps = av.fps
c0 = None; coin = 400; endfc = None; last = None; adv = 0; vb0 = None
res = open(os.path.join(out, 'speed.txt'), 'w')
for fc in range(1, 16000):
    for k in pad: pad[k] = 0
    pad['start'] = 1 if coin <= fc < coin + 6 else 0
    pad['a'] = 1 if fc % 8 < 4 else 0
    core.retro_run()
    c = r16(0xFF8004); st = r8(0xFFE090)
    if last is not None and c != last: adv += 1
    last = c
    if fc == coin + 60: c0 = c; vb0 = fc; adv0 = adv
    if c0 is not None and fc > coin + 600 and st == 0x20 and endfc is None:
        endfc = fc; break
    if fc % 600 == 0: res.write('fc %d c %d st %02X extra %d\n' % (fc, c, st, r32(0xFF0E74)))
dur = (endfc - vb0) if endfc else None
ticks = ((last - c0) & 0xFFFF) if endfc else None
msg = 'region %s fps %.3f: coin+60 -> end of game: %s host frames = %s s; arcade VBlank ticks %s (%.3f per host frame); main-loop frames advanced %s' % (
    region, fps, dur, ('%.1f' % (dur / fps)) if dur else '-', ticks, (ticks / dur) if dur else 0, (adv - adv0) if endfc else '-')
res.write(msg + '\n'); res.close(); print(msg)
