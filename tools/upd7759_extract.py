#!/usr/bin/env python3
"""uPD7759 sample extractor / decoder for SegaSonic Cosmo Fighter (epr-17176.ic4).

Follows MAME 0.264 src/devices/sound/upd7759.cpp (stand-alone mode) exactly:
  ROM header  nn 5A A5 69 55, then (nn+1) big-endian words: start = word*2
  sample start: one dummy byte, then blocks:
    00dddddd            silence, 1024*(d+1) clocks; a 00 after a valid header ends the sample
    01ffffff            256 nibbles at 4*(f+1) clocks each
    10ffffff nnnnnnnn   n+1 nibbles
    11---rrr            repeat the following blocks r+1 more times
  ADPCM: sample += step[state][nib]; state += state_table[nib], clamped 0..15
  clock 640 kHz (XL1_CLOCK in segac2.cpp); output is sample-and-hold of the 9-bit value.
The ROM is 2 x 128 KiB banks selected by 315-5296 port H bit 2 (segac2.cpp io_porth_w).

usage: upd7759_extract.py <upd_rom.bin> <68k_rom.bin> <outdir> [--pcm-rate HZ]
writes outdir/wav/*.wav (original, 16-bit, at the sample's ADPCM rate),
outdir/samples.csv, outdir/samples.md, and outdir/pcm_md.bin + pcm_md.json (8-bit unsigned PCM
at --pcm-rate for the Mega Drive DAC)."""
import sys, os, wave, struct, json

STEP = [
    [0, 0, 1, 2, 3, 5, 7, 10, 0, 0, -1, -2, -3, -5, -7, -10],
    [0, 1, 2, 3, 4, 6, 8, 13, 0, -1, -2, -3, -4, -6, -8, -13],
    [0, 1, 2, 4, 5, 7, 10, 15, 0, -1, -2, -4, -5, -7, -10, -15],
    [0, 1, 3, 4, 6, 9, 13, 19, 0, -1, -3, -4, -6, -9, -13, -19],
    [0, 2, 3, 5, 8, 11, 15, 23, 0, -2, -3, -5, -8, -11, -15, -23],
    [0, 2, 4, 7, 10, 14, 19, 29, 0, -2, -4, -7, -10, -14, -19, -29],
    [0, 3, 5, 8, 12, 16, 22, 33, 0, -3, -5, -8, -12, -16, -22, -33],
    [1, 4, 7, 10, 15, 20, 29, 43, -1, -4, -7, -10, -15, -20, -29, -43],
    [1, 4, 8, 13, 18, 25, 35, 53, -1, -4, -8, -13, -18, -25, -35, -53],
    [1, 6, 10, 16, 22, 31, 43, 64, -1, -6, -10, -16, -22, -31, -43, -64],
    [2, 7, 12, 19, 27, 37, 51, 76, -2, -7, -12, -19, -27, -37, -51, -76],
    [2, 9, 16, 24, 34, 46, 64, 96, -2, -9, -16, -24, -34, -46, -64, -96],
    [3, 11, 19, 29, 41, 57, 79, 117, -3, -11, -19, -29, -41, -57, -79, -117],
    [4, 13, 24, 36, 50, 69, 96, 143, -4, -13, -24, -36, -50, -69, -96, -143],
    [4, 16, 29, 44, 62, 85, 118, 175, -4, -16, -29, -44, -62, -85, -118, -175],
    [6, 20, 36, 54, 76, 104, 144, 214, -6, -20, -36, -54, -76, -104, -144, -214],
]
STATE = [-1, -1, 0, 0, 1, 2, 2, 3, -1, -1, 0, 0, 1, 2, 2, 3]
CLOCK = 640000


def decode(rom, start):
    """returns list of (value, clocks) segments, end offset, set of rate dividers"""
    segs = []
    off = start + 1                       # STATE_DUMMY2: m_offset++
    sample, st = 0, 0
    first_valid = False
    repeat, rep_off = 0, 0
    rates = set()
    guard = 0
    while guard < 200000:
        guard += 1
        if repeat:
            repeat -= 1
            off = rep_off
        hdr = rom[off]; off += 1
        kind = hdr & 0xC0
        if kind == 0x00:
            if hdr == 0 and first_valid:
                break
            sample, st = 0, 0
            segs.append((0, 1024 * ((hdr & 0x3F) + 1)))
        elif kind in (0x40, 0x80):
            rate = (hdr & 0x3F) + 1
            rates.add(rate)
            if kind == 0x40:
                n = 256
            else:
                n = rom[off] + 1; off += 1
            while n > 0:
                b = rom[off]; off += 1
                for nib in (b >> 4, b & 15):
                    sample += STEP[st][nib]
                    st = min(15, max(0, st + STATE[nib]))
                    segs.append((sample, 4 * rate))
                    n -= 1
                    if n == 0:
                        break
        else:
            repeat = (hdr & 7) + 1
            rep_off = off
        if hdr != 0:
            first_valid = True
    return segs, off, rates


def render(segs, rate):
    """sample-and-hold render of (value, clocks) segments at `rate` Hz"""
    out = []
    t = 0.0
    step = CLOCK / rate
    acc = 0.0
    for v, c in segs:
        acc += c
        while t < acc:
            out.append(v)
            t += step
    return out


def render_sinc(segs, rate):
    """v0.04: band-limited resampling of the native 8 kHz sequence (windowed sinc, 33 taps,
    cut-off 3.6 kHz) instead of sample-and-hold, for DAC rates above 8 kHz"""
    import numpy as np
    x = []
    for v, c in segs:
        x += [v] * max(1, int(round(c / 80)))      # all samples: divider 20 = 80 clocks
    x = np.array(x, float)
    t = np.arange(int(len(x) * rate / 8000)) * 8000 / rate
    k = np.arange(-16, 17); win = np.kaiser(33, 6); out = np.empty(len(t))
    for i, ti in enumerate(t):
        n0 = int(np.floor(ti)); idx = n0 + k; d = ti - idx
        w = 0.9 * np.sinc(0.9 * d) * win; ok = (idx >= 0) & (idx < len(x))
        out[i] = (x[idx[ok]] * w[ok]).sum()
    return [int(round(v)) for v in out]


def main():
    upd, r68, outdir = sys.argv[1:4]
    pcm_rate = 13500
    if '--pcm-rate' in sys.argv:
        pcm_rate = int(sys.argv[sys.argv.index('--pcm-rate') + 1])
    interp = sys.argv[sys.argv.index('--interp') + 1] if '--interp' in sys.argv else 'hold'
    rom = open(upd, 'rb').read()
    prg = open(r68, 'rb').read()
    os.makedirs(os.path.join(outdir, 'wav'), exist_ok=True)
    # game request table at 0x1282A: 32 entries x 4 bytes (flags, sample, frames/4, 0)
    table = []
    for i in range(32):
        f, s, d, z = prg[0x1282A + i * 4:0x1282A + i * 4 + 4]
        table.append(dict(id=i, flags=f, bank=(f >> 6) & 1, sample=s & 0x3F, frames=d * 4))
    rows = []
    pcm = bytearray()
    index = {}
    for bank in range(len(rom) // 0x20000):
        b = rom[bank * 0x20000:(bank + 1) * 0x20000]
        assert b[1:5] == bytes([0x5A, 0xA5, 0x69, 0x55]), 'bad header'
        for s in range(b[0] + 1):
            start = ((b[5 + s * 2] << 8) | b[6 + s * 2]) * 2
            segs, end, rates = decode(b, start)
            clocks = sum(c for _, c in segs)
            dur = clocks / CLOCK
            main_rate = CLOCK / (4 * max(rates)) if rates else 0
            hz = round(CLOCK / (4 * min(rates))) if rates else 0
            wav_rate = hz if hz else 8000
            data = render(segs, wav_rate)
            peak = max(abs(v) for v in data) if data else 0
            name = 'b%d_s%02d' % (bank, s)
            with wave.open(os.path.join(outdir, 'wav', name + '.wav'), 'wb') as w:
                w.setnchannels(1); w.setsampwidth(2); w.setframerate(wav_rate)
                w.writeframes(b''.join(struct.pack('<h', max(-32768, min(32767, v * 128))) for v in data))
            # Mega Drive DAC: 8-bit unsigned, same scale as the 9-bit uPD DAC (value/2 + 128)
            md = render_sinc(segs, pcm_rate) if interp == 'sinc' else render(segs, pcm_rate)
            off = len(pcm)
            pcm += bytes(max(1, min(255, 128 + (v >> 1))) for v in md)
            index[name] = dict(offset=off, length=len(md))
            ids = [t['id'] for t in table if t['bank'] == bank and t['sample'] == s]
            rows.append(dict(name=name, bank=bank, sample=s, rom_offset=bank * 0x20000 + start,
                             rom_bytes=end - start, seconds=round(dur, 3),
                             rate_dividers=sorted(rates), adpcm_hz=hz, peak=peak, game_ids=ids,
                             md_bytes=len(md)))
    with open(os.path.join(outdir, 'samples.csv'), 'w') as f:
        f.write('name,bank,sample,rom_offset,rom_bytes,seconds,adpcm_hz,rate_dividers,peak,game_request_ids,md_pcm_bytes\n')
        for r in rows:
            f.write('%s,%d,%d,0x%05X,%d,%.3f,%d,%s,%d,%s,%d\n' % (
                r['name'], r['bank'], r['sample'], r['rom_offset'], r['rom_bytes'], r['seconds'], r['adpcm_hz'],
                ' '.join(map(str, r['rate_dividers'])), r['peak'], ' '.join(map(str, r['game_ids'])), r['md_bytes']))
    with open(os.path.join(outdir, 'samples.md'), 'w') as f:
        f.write('# uPD7759 samples (epr-17176.ic4)\n\nMD PCM rate: %d Hz, 8-bit unsigned.\n\n' % pcm_rate)
        f.write('| sample | ROM offset | bytes | s | Hz | game ids | frames requested |\n|---|---|---|---|---|---|---|\n')
        for r in rows:
            fr = ' '.join(str(t['frames']) for t in table if t['id'] in r['game_ids'])
            f.write('| %s | 0x%05X | %d | %.3f | %d | %s | %s |\n' % (r['name'], r['rom_offset'], r['rom_bytes'],
                    r['seconds'], r['adpcm_hz'], ' '.join(map(str, r['game_ids'])), fr))
    open(os.path.join(outdir, 'pcm_md.bin'), 'wb').write(pcm)
    json.dump(dict(rate=pcm_rate, samples=index, table=table), open(os.path.join(outdir, 'pcm_md.json'), 'w'), indent=1)
    print('%d samples, %.1f s total, MD PCM %d bytes' % (len(rows), sum(r['seconds'] for r in rows), len(pcm)))


if __name__ == '__main__':
    main()
