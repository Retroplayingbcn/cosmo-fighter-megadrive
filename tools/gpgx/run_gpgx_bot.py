#!/usr/bin/env python3
"""Headless Genesis Plus GX (libretro core) runner for the Cosmo Fighter MD port.

Drives the same input script and game-time base G as tools/mame/sync_capture.lua, so
captures can be compared with the MAME runs frame by frame:
  G counts game frames (0xFF8004 changes) until the coin, then 300 + VBlanks since the coin;
  Start at G 300-305, A (shot) when G % 8 < 4, left/right from the same LCG every 60 G;
  SEEDRNG=1 writes 0x2A6D365B to 0xFFE006 at G == 300.

usage: run_gpgx.py <rom> <outdir> [--core PATH] [--gmax N] [--snapevery N] [--seed] [--region auto|ntsc-u|pal|ntsc-j]
Writes <outdir>/log.txt (same "frame ... lagc=" lines and compat counters) and <outdir>/gpgx/NNNN.png.
"""
import argparse, ctypes as C, os, struct, sys
import numpy as np
from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument('--bot',type=int,default=0); ap.add_argument('rom'); ap.add_argument('out')
ap.add_argument('--core', default='/usr/lib/x86_64-linux-gnu/libretro/genesis_plus_gx_libretro.so')
ap.add_argument('--gmax', type=int, default=9900)
ap.add_argument('--snapevery', type=int, default=300)
ap.add_argument('--snaps', default='')
ap.add_argument('--seed', action='store_true')
ap.add_argument('--region', default='auto')
ap.add_argument('--maxframes', type=int, default=20000)
ap.add_argument('--wav', default='')
ap.add_argument('--nofire', action='store_true', help='never press A (the ship gets shot down: game over / continue)')
ap.add_argument('--nolr', action='store_true', help='no left/right movement')
ap.add_argument('--coin', type=int, default=300, help='game frame G of the coin (Start); 0 = never (attract only)')
ap.add_argument('--snapfc', default='', help='extra snapshots on host frames')
ap.add_argument('--press', default='', help='extra presses on host frames: key:from-to,... (start, a, b, left, right, up, down)')
ap.add_argument('--gamein', action='store_true', help='v0.06: --random inputs change every 15 game frames (0xFF8004), not host frames, so builds with different lag see the same input sequence')
ap.add_argument('--random', type=int, default=0, help='random inputs (A, B, directions) with this seed, every 15 frames')
ap.add_argument('--ym', default='mame (ym2612)', help='core FM chip: "mame (ym2612)", "mame (asic ym3438)", "nuked (ym2612)", "nuked (ym3438)"')
ap.add_argument('--psg', default='150', help='PSG preamp (0 mutes the PSG)')
ap.add_argument('--trace', default='', help='palette-allocation trace (mode 5 tables): one line per frame')
ap.add_argument('--reset-at', type=int, default=0, help='host frame of a console reset (retro_reset)')
a = ap.parse_args()
os.makedirs(os.path.join(a.out, 'gpgx'), exist_ok=True)
sysdir = os.path.join(a.out, 'sys'); os.makedirs(sysdir, exist_ok=True)

core = C.CDLL(a.core)
ENVCB = C.CFUNCTYPE(C.c_bool, C.c_uint, C.c_void_p)
VIDCB = C.CFUNCTYPE(None, C.c_void_p, C.c_uint, C.c_uint, C.c_size_t)
AUDCB = C.CFUNCTYPE(None, C.c_int16, C.c_int16)
AUDBCB = C.CFUNCTYPE(C.c_size_t, C.c_void_p, C.c_size_t)
POLLCB = C.CFUNCTYPE(None)
STATECB = C.CFUNCTYPE(C.c_int16, C.c_uint, C.c_uint, C.c_uint, C.c_uint)

class Var(C.Structure): _fields_ = [('key', C.c_char_p), ('value', C.c_char_p)]
class GameInfo(C.Structure): _fields_ = [('path', C.c_char_p), ('data', C.c_void_p), ('size', C.c_size_t), ('meta', C.c_char_p)]

pixfmt = [0]            # 0 = 0RGB1555, 1 = XRGB8888, 2 = RGB565
frame = [None]
audio = []
sysdir_b = C.c_char_p(sysdir.encode())
region_b = {'auto': b'auto', 'ntsc-u': b'ntsc-u', 'pal': b'pal', 'ntsc-j': b'ntsc-j'}[a.region]
# core options = the core's documented defaults, set explicitly (an unanswered GET_VARIABLE leaves
# e.g. the FM/PSG pre-amps at 0, i.e. silent audio)
variables = {b'genesis_plus_gx_region_detect': region_b, b'genesis_plus_gx_bram': b'per bios',
             b'genesis_plus_gx_system_hw': b'auto', b'genesis_plus_gx_ym2612': a.ym.encode(),
             b'genesis_plus_gx_fm_preamp': b'100', b'genesis_plus_gx_psg_preamp': a.psg.encode(),
             b'genesis_plus_gx_pcm_volume': b'100', b'genesis_plus_gx_sound_output': b'stereo',
             b'genesis_plus_gx_audio_filter': b'disabled', b'genesis_plus_gx_lowpass_range': b'60',
             b'genesis_plus_gx_overclock': b'100%', b'genesis_plus_gx_no_sprite_limit': b'disabled',
             b'genesis_plus_gx_addr_error': b'enabled', b'genesis_plus_gx_force_dtack': b'disabled',
             b'genesis_plus_gx_overscan': b'disabled', b'genesis_plus_gx_render': b'single field',
             b'genesis_plus_gx_left_border': b'disabled', b'genesis_plus_gx_blargg_ntsc_filter': b'disabled',
             b'genesis_plus_gx_lcd_filter': b'disabled', b'genesis_plus_gx_enhanced_vscroll': b'disabled',
             b'genesis_plus_gx_aspect_ratio': b'auto', b'genesis_plus_gx_frameskip': b'disabled'}
keep = []

def env(cmd, data):
    cmd &= 0xFFFF
    if cmd in (9, 31):                       # GET_SYSTEM_DIRECTORY / GET_SAVE_DIRECTORY
        C.cast(data, C.POINTER(C.c_char_p))[0] = sysdir_b.value; return True
    if cmd == 10:                            # SET_PIXEL_FORMAT
        pixfmt[0] = C.cast(data, C.POINTER(C.c_int))[0]; return True
    if cmd == 15:                            # GET_VARIABLE
        v = C.cast(data, C.POINTER(Var))[0]
        if v.key in variables:
            s = C.c_char_p(variables[v.key]); keep.append(s)
            C.cast(data, C.POINTER(Var))[0].value = s.value; return True
        return False
    if cmd == 3: C.cast(data, C.POINTER(C.c_bool))[0] = True; return True   # GET_CAN_DUPE
    if cmd == 17: C.cast(data, C.POINTER(C.c_bool))[0] = False; return True  # GET_VARIABLE_UPDATE
    return False

def vid(data, w, h, pitch):
    if not data: return
    if pixfmt[0] == 1:
        buf = (C.c_uint8 * (pitch * h)).from_address(data)
        arr = np.frombuffer(buf, np.uint8).reshape(h, pitch)[:, :w * 4].reshape(h, w, 4)
        frame[0] = arr[:, :, [2, 1, 0]].copy()
    else:
        buf = (C.c_uint8 * (pitch * h)).from_address(data)
        px = np.frombuffer(buf, np.uint16).reshape(h, pitch // 2)[:, :w].astype(np.uint32)
        if pixfmt[0] == 2:
            r = (px >> 11) & 31; g = (px >> 5) & 63; b = px & 31
            frame[0] = np.stack([r * 255 // 31, g * 255 // 63, b * 255 // 31], -1).astype(np.uint8)
        else:
            r = (px >> 10) & 31; g = (px >> 5) & 31; b = px & 31
            frame[0] = np.stack([r * 255 // 31, g * 255 // 31, b * 255 // 31], -1).astype(np.uint8)

def aud(l, r): pass
def audb(data, n):
    if a.wav: audio.append(bytes((C.c_uint8 * (n * 4)).from_address(data)))
    return n
pad = {'start': 0, 'a': 0, 'b': 0, 'left': 0, 'right': 0, 'up': 0, 'down': 0}
extra = []
for item in filter(None, a.press.split(',')):
    k, r = item.split(':'); f0, f1 = r.split('-'); extra.append((k, int(f0), int(f1)))
def poll(): pass
def state(port, dev, idx, id_):
    if port != 0 or dev != 1: return 0
    # RetroPad -> MD (Genesis Plus GX): Y = A, B = B, A = C, START = START
    return {3: pad['start'], 1: pad['a'], 0: pad['b'], 4: pad['up'], 5: pad['down'],
            6: pad['left'], 7: pad['right']}.get(id_, 0)

import cv2
bs={'sx':160.0,'t':0,'tx':160.0,'log':[]}
def bot(f):
    f16=f.astype(np.int16); r,g,b=f16[...,0],f16[...,1],f16[...,2]
    red=((r>130)&(g<70)&(b<70)).astype(np.uint8)
    x0=int(max(0,bs['sx']-30)); w=red[158:212,x0:int(bs['sx']+30)]
    if w.sum()>40: bs['sx']=.5*bs['sx']+.5*(x0+w.nonzero()[1].mean())
    fort=f[20:150].mean()>60
    m=((r>130)&(b<90))|((g>70)&(b<60)&(g>r))
    if not fort: m|=(np.abs(r-b)<25)&(r>70)&(r<200)
    m=cv2.morphologyEx(m.astype(np.uint8),cv2.MORPH_CLOSE,np.ones((3,3),np.uint8)); m[:6]=0; m[165:]=0
    n,_,st,ce=cv2.connectedComponentsWithStats(m)
    best=None
    for i in range(1,n):
        if st[i,4]<90: continue
        sc=abs(ce[i,0]-bs['sx'])-.45*ce[i,1]-(20 if abs(ce[i,0]-bs['tx'])<14 else 0)
        if best is None or sc<best[0]: best=(sc,ce[i,0])
    if best: bs['tx']=best[1]
    elif fc%120==0: bs['tx']=160+90*np.sin(fc/170.)
    d=bs['tx']-bs['sx']
    pad['left']=int(d<-5); pad['right']=int(d>5); pad['up']=pad['down']=0
    pad['a']=int(fc%8<4)
    pad['b']=int((fc+a.bot*137)%(420+60*a.bot)<4)
    bs['log'].append((fc,bs['sx'],bs['tx']))

cbs = [ENVCB(env), VIDCB(vid), AUDCB(aud), AUDBCB(audb), POLLCB(poll), STATECB(state)]
core.retro_set_environment(cbs[0]); core.retro_set_video_refresh(cbs[1]); core.retro_set_audio_sample(cbs[2])
core.retro_set_audio_sample_batch(cbs[3]); core.retro_set_input_poll(cbs[4]); core.retro_set_input_state(cbs[5])
core.retro_init()
core.retro_set_controller_port_device(C.c_uint(0), C.c_uint(1))
romdata = open(a.rom, 'rb').read()
rombuf = C.create_string_buffer(romdata, len(romdata))
gi = GameInfo(a.rom.encode(), C.cast(rombuf, C.c_void_p), len(romdata), None)
if not core.retro_load_game(C.byref(gi)):
    sys.exit('retro_load_game failed')
core.retro_get_memory_data.restype = C.c_void_p
core.retro_get_memory_size.restype = C.c_size_t
ramp = core.retro_get_memory_data(2); rams = core.retro_get_memory_size(2)
ram = (C.c_uint8 * rams).from_address(ramp)
vramp = core.retro_get_memory_data(3); vrams = core.retro_get_memory_size(3)
ap_vdump = os.environ.get('VRAMDUMP')
RAMDUMP = set(int(x) for x in os.environ.get('RAMDUMP', '').split(',') if x)   # v0.06 test: work RAM at these G
RAMPOKE = tuple(int(x, 16) for x in os.environ['RAMPOKE'].split(':')) if os.environ.get('RAMPOKE') else None  # G:addr:val (hex)
INFILE = None
if os.environ.get('INFILE'):     # v0.06: replay INPLOG inputs per game frame since the coin
    INFILE = {}
    for l in open(os.environ['INFILE']):
        t = [int(x) for x in l.split()]
        INFILE.setdefault(t[0], tuple(t[1:5]))
INPLOG = open(os.environ['INPLOG'], 'w') if os.environ.get('INPLOG') else None   # v0.06: inputs per game frame since the coin
VROW = tuple(int(x) for x in os.environ['VROWLOG'].split('-')) if os.environ.get('VROWLOG') else None
# work RAM is kept as native 16-bit words in Genesis Plus GX (byte pairs swapped on x86)
def r8(addr): o = addr & 0xFFFF; return ram[o ^ 1]
def r16(addr): return (r8(addr) << 8) | r8(addr + 1)
def r32(addr): return (r16(addr) << 16) | r16(addr + 2)
def w8(addr, v): ram[(addr & 0xFFFF) ^ 1] = v & 0xFF
def w32(addr, v):
    for i in range(4): w8(addr + i, v >> (24 - 8 * i))

class AV(C.Structure):
    _fields_ = [('bw', C.c_uint), ('bh', C.c_uint), ('mw', C.c_uint), ('mh', C.c_uint), ('ar', C.c_float),
                ('fps', C.c_double), ('rate', C.c_double)]
av = AV(); core.retro_get_system_av_info(C.byref(av))
log = open(os.path.join(a.out, 'log.txt'), 'w')
log.write('core %s fps %.4f rate %.1f\n' % (a.core, av.fps, av.rate))
want = set(int(x) for x in a.snaps.split(',') if x)
wantfc = set(int(x) for x in a.snapfc.split(',') if x)
G, last, fc, adv, coin_fc, adv_coin, rnd, lr, seeded, done = 0, None, 0, 0, None, None, 12345, 0, False, set()
lastbusy = 0
lastupd = 0
randpad = {}
while fc < a.maxframes:
    core.retro_run()
    fc += 1
    if 'ff' not in globals():
        import subprocess
        ff=subprocess.Popen(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','rgb24','-s','320x224','-r','60','-i','-','-c:v','libx264rgb','-qp','0','-preset','ultrafast','-g','30',os.path.join(a.out,'v.mkv')],stdin=subprocess.PIPE)
        sizes={}
    fr=frame[0]; sizes[fr.shape]=sizes.get(fr.shape,0)+1
    if fr.shape!=(224,320,3):
        z=np.zeros((224,320,3),np.uint8); h_=min(224,fr.shape[0]); w_=min(320,fr.shape[1]); z[:h_,(320-w_)//2:(320-w_)//2+w_]=fr[:h_,:w_]; fr=z
    ff.stdin.write(fr.tobytes())
    c = r16(0xFF8004)
    if VROW and VROW[0] <= fc <= VROW[1]:
        # v0.06: per host frame (GPGX exposes no VRAM): game frame, E082, split counters, compat RAM words
        log.write('VROW fc=%d adv=%d c=%04X E082=%d arms=%d ok=%d miss=%d skip=%d late=%d\n' % (fc, adv, c, r8(0xFFE082),
                  r32(0xFF0A78), r32(0xFF0A70), r32(0xFF0A74), r32(0xFF0A7C - 0x7C + 0x4C) if False else 0, 0))
    if RAMDUMP and G in RAMDUMP and ('ram%d' % G) not in done:
        done.add('ram%d' % G); open(os.path.join(a.out, 'ram_G%d.bin' % G), 'wb').write(bytes(ram[i ^ 1] for i in range(65536)))
    if RAMPOKE and G == RAMPOKE[0] and 'poke' not in done:
        done.add('poke'); w8(RAMPOKE[1], RAMPOKE[2]); log.write('POKE %X=%X at G %d\n' % (RAMPOKE[1], RAMPOKE[2], G))
    # v0.07: split quality per frame.  early = the H-int wrote the lower palette before the switch line (a pending
    # H-int of the previous frame, v0.06 defect); lost = no H-int at all in the frame.  SPLITLOG=1 lists them.
    cur = (r32(0xFF0B60), r32(0xFF0A70), r32(0xFF0A74), r32(0xFF0B6C), r32(0xFF0B64), r32(0xFF0B54), r32(0xFF0BD0))
    old = globals().get('splold', cur); splold = cur; h0 = r8(0xFF0ACD); ln = globals().get('spline', 0); spline = r16(0xFF0A7C)
    early = cur[1] > old[1] and (h0 >= 0xE0 or h0 + 3 < min(ln, spline)); nearly = globals().get('nearly', 0) + early
    if os.environ.get('SPLITLOG') and (early or cur[0] > old[0]):
        log.write('SPLITLOG fc=%d G=%d lost+%d early=%d h0=%02X line=%d adv=%d\n' % (fc, G, cur[0] - old[0], early, h0, spline, c != last))
    if os.environ.get('SPLITCHK') and r16(0xFF04D8) != globals().get('chkseq', 0):
        # EXPERIMENT=8 builds: 0xFF04C0 = real sprite edges of the list on screen + its split line
        chkseq = r16(0xFF04D8); S, T = r16(0xFF04D2), r16(0xFF04D4)
        if S < 8 and T < 8 and r16(0xFF04D6) in (2, 3):
            lo = [r16(0xFF04C0 + 2 * i) for i in range(4)]; hi = [r16(0xFF04C8 + 2 * i) for i in range(4)]
            a_, b_ = S // 2, T // 2; up, dn = (a_, b_) if lo[a_] < lo[b_] else (b_, a_); L = r16(0xFF04D0) + 128
            if lo[dn] != 0xFFFF:
                nchk = globals().get('nchk', 0) + 1; over = max(hi[up] - L, L + 4 - lo[dn], 0)
                if over: nbad = globals().get('nbad', 0) + 1; sbad = globals().get('sbad', 0) + over; globals().setdefault('bads', []).append((G, over))
    if os.environ.get('KEYLOG'):         # v0.07: sprite line edges (screen rows) while a mode 5 key (hex hash) is in use
        if 'keyrec' not in globals():
            import struct
            tb = romdata.find(b'M5T3', 0x80000) if b'M5T3' in romdata else romdata.find(b'M5T2', 0x80000); nk = struct.unpack('>H', romdata[tb + 4:tb + 6])[0]
            ks = struct.unpack('>%dI' % nk, romdata[tb + 8:tb + 8 + 4 * nk]); rs = 26 if romdata[tb:tb + 4] == b'M5T3' else 20
            keyrec = {tb + 8 + 4 * nk + rs * ks.index(int(z, 16)): z for z in os.environ['KEYLOG'].split(',') if int(z, 16) in ks}
        if r32(0xFF0E64) in keyrec:
            row = ' '.join('%d-%d' % (r16(0xFF0A10 + 2 * i) - 128, r16(0xFF0A18 + 2 * i) - 128) for i in range(4)) + ' tu=%02X two=%02X arm=%d' % (r8(0xFF0E06), r8(0xFF0BD8), r16(0xFF0A4A) > 0)
            if row != globals().get('keyrow'): log.write('KEYLOG %s G=%d %s\n' % (keyrec[r32(0xFF0E64)], G, row)); keyrow = row
    if last is not None and c != last: G += 1; adv += 1
    # v0.07: lagt = VBlanks the game really lost.  lagc counts host frames on which the counter did not move, so
    # a counter that moves next to the sampling point (0, then 2 in one frame) shows up as lag that is not there.
    tick = globals().get('tick', 0) + ((c - last) & 0xFFFF if last is not None and (c - last) & 0xFFFF < 9 else 0)
    last = c
    if a.coin and G >= a.coin and coin_fc is None: coin_fc = fc; G = 300
    if coin_fc is not None: G = 300 + (fc - coin_fc)
    if a.seed and G == 300 and not seeded: seeded = True; w32(0xFFE006, 0x2A6D365B)
    pad['start'] = 1 if (a.coin and coin_fc is not None and 300 <= G < 306) else 0
    pad['a'] = 1 if G % 8 < 4 else 0
    if G % 60 == 0: rnd = (rnd * 1103515245 + 12345) % 2147483648; lr = (rnd >> 3) & 3
    pad['left'] = 1 if lr == 1 else 0; pad['right'] = 1 if lr == 2 else 0
    if a.random and G >= 306:
        blk = adv // 15 if a.gamein else (fc if fc % 15 == 0 else None)
        if blk is not None and blk != randpad.get('_blk'):
            import random
            rr = random.Random(a.random * 100003 + (blk * 15 if a.gamein else fc))
            randpad = {k: int(rr.random() < pr) for k, pr in (('a', .6), ('b', .08), ('left', .25), ('right', .25), ('up', .2), ('down', .2))}
            randpad['_blk'] = blk
        for k, v in randpad.items():
            if k != '_blk': pad[k] = v
    if INFILE is not None and coin_fc is not None and adv_coin is not None:
        e = INFILE.get(adv - adv_coin)
        if e: pad['a'], pad['b'], pad['left'], pad['right'] = e; pad['up'] = pad['down'] = 0
    if a.bot and coin_fc is not None and G>=306: bot(fr)
    if a.nofire: pad['a'] = 0
    if a.nolr: pad['left'] = pad['right'] = 0
    for k, f0, f1 in extra:
        if f0 <= fc + 1 <= f1: pad[k] = 1
    if INPLOG is not None and coin_fc is not None:
        INPLOG.write('%d %d %d %d %d\n' % (adv - adv_coin if adv_coin is not None else 0, pad['a'], pad['b'], pad['left'], pad['right']))
    if a.reset_at and fc == a.reset_at:
        core.retro_reset(); log.write('RESET at host frame %d\n' % fc)
        G, last, coin_fc, adv_coin, seeded = 0, None, None, None, False
    if coin_fc is not None and adv_coin is None: adv_coin = adv; fc_coin2 = fc; tick_coin = tick
    if (((G in want) or (a.snapevery > 0 and G % a.snapevery == 0 and G > 0)) and G not in done or fc in wantfc) and frame[0] is not None:
        done.add(G)
        Image.fromarray(frame[0]).save(os.path.join(a.out, 'gpgx', '%04d.png' % (len(done) - 1)))
        if ap_vdump and vramp: open('%s_%d.bin' % (ap_vdump, G), 'wb').write(bytes((C.c_uint8 * vrams).from_address(vramp)))
        log.write('snap G=%d title=%d host_frame=%d UPD_REQS=%d SPLIT ok=%d miss=%d lost=%d skip=%d\n' % (
            G, r8(0xFF0E5C) | (r8(0xFFE090) << 8) | (r32(0xFF0E60) << 16), fc, r8(0xFF05F8), r32(0xFF0A70), r32(0xFF0A74), r32(0xFF0B60), r32(0xFF0B64)))
    if a.trace:
        if 'trf' not in globals(): trf = open(a.trace, 'w'); trpal = {}
        pw = tuple(r16(0xFF0600 + i * 2) for i in range(64)) + tuple(r16(0xFF0800 + i * 2) for i in range(64))
        if pw not in trpal:
            trpal[pw] = len(trpal); trf.write('P %d %s\n' % (trpal[pw], ''.join('%04X' % w for w in pw)))
        trf.write('F %d %d %d %s %s %d %04X %s %d %d' % (fc, G, trpal[pw],
            ','.join(str(r16(0xFF05C8 + 2 * i) | r16(0xFF05C0 + 2 * i)) for i in range(4)),
            ','.join(str(r16(0xFF05B8 + 2 * i)) for i in range(4)), r8(0xFF05A3) & 1, r16(0xFF0A40),
            ','.join('%d' % (r16(0xFF05F0 + 2 * i) ^ 0) for i in range(4)), r16(0xFF0A44) if r16(0xFF0A44) < 0x8000 else -1,
            r16(0xFF0A46) if r16(0xFF0A46) < 0x8000 else -1) + ' ' + ','.join('%d' % r16(0xFF05D8 + 2 * i) for i in range(4)) + '\n')
    u = r8(0xFF05F8)
    if u != lastupd: log.write('upd G=%d fc=%d n=%d v=%02X\n' % (G, fc, u, r8(0xFF05A5))); lastupd = u
    dk = r8(0xFF0E05)                             # v0.04 DUCK_CUR
    if dk != globals().get('lastduck', 0): log.write('duck G=%d fc=%d cur=%d act=%d m0=%04X m1=%04X\n' % (G, fc, dk, r8(0xFF05F9) if False else 0, (r8(0xFF0E24) << 8) | r8(0xFF0E25), (r8(0xFF0E44) << 8) | r8(0xFF0E45))); globals()['lastduck'] = dk
    b = (r8(0xFF808E) >> 6) & 1                   # uPD /BUSY as the game sees it (inverted port C)
    if b != lastbusy: log.write('busy G=%d fc=%d %d\n' % (G, fc, b)); lastbusy = b
    if fc % 60 == 0:
        log.write('frame %d G=%d lag=%d adv=%d lagc=%d lagt=%d\n' % (fc, G, fc - G, adv,
                  (fc - fc_coin2) - (adv - adv_coin) if adv_coin is not None else -1,
                  (fc - fc_coin2) - (tick - tick_coin) if adv_coin is not None else -1))
        log.write('  prof alloc=%d vlines=%d hlines=%d lost=%d skip=%d ok=%d m5hit=%d m5miss=%d m5c=%d bgage=%d early=%d stale=%d\n' % (r32(0xFF0AC0), r32(0xFF0AC4),
                  r32(0xFF0AC8), r32(0xFF0B60), r32(0xFF0B64), r32(0xFF0A70), r32(0xFF0E68), r32(0xFF0E6C), r32(0xFF0EBC), r16(0xFF0E7A), nearly, r32(0xFF0BD0)))
        log.write('  idle sum=%d n=%d hbovr=%d rkey=%d rpal=%d rsep=%d ym=%d ymqlost=%d ymqpeak=%d ymmain=%d\n' % (r32(0xFF0C04), r32(0xFF0C08), r32(0xFF0CE0), r32(0xFF0CE8), r32(0xFF0CEC), r32(0xFF0CF0), r32(0xFF0C30), r32(0xFF0E54), r32(0xFF0E58) >> 16, r32(0xFF0C34)))   # PROFILE builds
        log.flush()
    if a.gmax and G >= a.gmax: break
if os.environ.get('SPLITCHK'): log.write('SPLITCHK frames=%d bad=%d lines=%d %s\n' % (globals().get('nchk', 0), globals().get('nbad', 0), globals().get('sbad', 0), globals().get('bads', [])[:60]))
open(os.path.join(a.out,'bot.txt'),'w').write('\n'.join('%d %.1f %.1f'%x for x in bs['log'])); ff.stdin.close(); ff.wait(); print(av.fps,av.rate,sizes,'coin_fc',coin_fc,'fc',fc)
log.close()
if a.wav and audio:
    import wave
    w = wave.open(a.wav, 'wb'); w.setnchannels(2); w.setsampwidth(2); w.setframerate(int(av.rate))
    w.writeframes(b''.join(audio)); w.close()
core.retro_unload_game(); core.retro_deinit()
