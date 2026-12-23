#!/usr/bin/env python3
"""run_diag.py <diag.bin> <outdir> [--region ntsc-u|pal] : drives the diagnostic ROM through all
five tests in Genesis Plus GX (same core setup as run_gpgx.py), saves screenshots, logs the RAM
results, writes audio.wav and measures the test tone's frequency in the audio (440 Hz at 8000 Hz)."""
import sys, os, wave
import numpy as np
from PIL import Image
rom, out = sys.argv[1], sys.argv[2]
region = sys.argv[sys.argv.index('--region') + 1] if '--region' in sys.argv else 'ntsc-u'
os.makedirs(out, exist_ok=True)
sys.argv = [sys.argv[0], rom, out, '--wav', os.path.join(out, 'audio.wav'), '--region', region, '--psg', '0']
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'run_gpgx.py')).read()
exec(src.split('while fc < a.maxframes:')[0])
fps = av.fps
P = [('a', 70), ('b', 720), ('down', 740), ('a', 760), ('b', 1390), ('down', 1410), ('a', 1430), ('b', 2060),
     ('down', 2080), ('a', 2100), ('right', 2170), ('right', 2210), ('right', 2250), ('b', 2300),
     ('down', 2320), ('a', 2340), ('b', 2400)]
if region == 'pal': P = [(k, int(f * 5 / 6) if f < 100 else int(70 + (f - 70) * 5 / 6 * 1.2)) for k, f in P]
SN = {60: 'menu', 400: 't1_play', 700: 't1_done', 1380: 't2_done', 2050: 't3_done', 2160: 'hint_g4',
      2200: 'hint_g5', 2240: 'hint_g6', 2280: 'hint_g8', 2380: 'vdp', 2430: 'menu_end'}
if region == 'pal': SN = {(int(f * 5 / 6) if f < 100 else int(70 + (f - 70) * 5 / 6 * 1.2)): n for f, n in SN.items()}
end = max(SN) + 10
tone_spans = []
for fc in range(1, end + 1):
    for k in pad: pad[k] = 0
    for k, f in P:
        if f <= fc < f + 3: pad[k] = 1
    core.retro_run()
    if fc in SN: Image.fromarray(frame[0]).save(os.path.join(out, '%04d_%s.png' % (fc, SN[fc])))
    if fc % 30 == 0:
        log.write('fc %d mode %d play %d tframes %d dmacnt %d dmaerr %d hgroup %d hovr %d hgrps %d hmin %d hmax %d '
                  'vres %s rate %d pad1t %d pal %d\n' % (fc, r16(0xFF0012), r16(0xFF0032), r32(0xFF0018), r32(0xFF0020),
                  r32(0xFF001C), r16(0xFF0024), r32(0xFF0028), r32(0xFF002C), r16(0xFF0050), r16(0xFF0052),
                  ''.join('%02X' % r8(0xFF0040 + i) for i in range(6)), r32(0xFF0054), r8(0xFF000A), r16(0xFF0036)))
log.close()
pcm = np.frombuffer(b''.join(audio), np.int16).reshape(-1, 2).mean(1)
w = wave.open(os.path.join(out, 'audio.wav'), 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(int(av.rate))
w.writeframes(pcm.astype(np.int16).tobytes()); w.close()
# tone frequency per test: 4 s of audio from 1 s after each start
for name, f0 in (('t1', [f for k, f in P if k == 'a'][0]), ('t2', [f for k, f in P if k == 'a'][1]), ('t3', [f for k, f in P if k == 'a'][2])):
    s0 = int((f0 / fps + 1) * av.rate); x = pcm[s0:s0 + int(4 * av.rate)]; x = x - x.mean()
    X = np.abs(np.fft.rfft(x * np.hanning(len(x)), 16 * len(x))); fr = np.fft.rfftfreq(16 * len(x), 1 / av.rate)
    m = (fr > 400) & (fr < 480); pk = fr[m][np.argmax(X[m])]
    print('%s tone %.2f Hz -> playback rate %.1f Hz (8000 nominal), rms %.0f' % (name, pk, 8000 * pk / 440, x.std()))
print(open(os.path.join(out, 'log.txt')).read().splitlines()[-1])
