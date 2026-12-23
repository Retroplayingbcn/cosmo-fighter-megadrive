-- Synchronised capture for arcade (sonicfgt) and MD (genesis) runs.
-- Game time G = number of host frames on which the game's own frame counter
-- (RAM 0xFF8004, same address on both: the arcade code is unchanged) advanced.
-- Inputs are driven by G, so both runs see the same input sequence.
-- Env: SNAPS="g1,g2,..." or SNAPEVERY=n ; GMAX=stop ; LOG=file
local cpu = manager.machine.devices[":maincpu"]
local sp = cpu.spaces["program"]
local P = manager.machine.ioport.ports
local isarc = manager.machine.system.name ~= "genesis"
local fields = {}
for tag,port in pairs(P) do for n,f in pairs(port.fields) do fields[n] = f end end
local function set(n, v) if fields[n] then fields[n]:set_value(v) end end
local G, last, fc = 0, nil, 0
local adv = 0   -- game frames actually completed (0xFF8004 changes): host frames - adv = lag frames
local coin_fc = nil
local want = {}
for g in string.gmatch(os.getenv("SNAPS") or "", "%d+") do want[tonumber(g)] = true end
local every = tonumber(os.getenv("SNAPEVERY") or "0")
local gmax = tonumber(os.getenv("GMAX") or "0")
local log = io.open(os.getenv("LOG") or "/tmp/sync.log", "w")
local rnd = 12345
local vdp = manager.machine.devices[":gen_vdp"]
local regs_item, vram_item, vsram_item, cram_item
if vdp then for k,v in pairs(vdp.items) do
  if k:match("m_regs$") then regs_item = emu.item(v) end
  if k:match("m_vram$") then vram_item = emu.item(v) end
  if k:match("m_vsram$") then vsram_item = emu.item(v) end
  if k:match("m_cram$") then cram_item = emu.item(v) end end end
local vdp2 = manager.machine.devices[":gen_vdp"]
local regs_i, vram_i, vsram_i
for k, v in pairs(vdp2.items) do
  if k:match("m_regs$") then regs_i = emu.item(v) end
  if k:match("m_vram$") then vram_i = emu.item(v) end
  if k:match("m_vsram$") then vsram_i = emu.item(v) end
end
local novis = os.getenv("NOVIS") == "1"
local function vismask()
  local function r(n) return regs_i:read(n) end
  if (r(1) & 0x40) == 0 then return 0 end                     -- display off
  local W = ((r(12) & 0x81) ~= 0) and 320 or 256
  local hs = ({32, 64, 0, 128})[(r(16) & 3) + 1]; local vsz = ({32, 64, 0, 128})[((r(16) >> 4) & 3) + 1]
  local hm, vm = hs * 8 - 1, vsz * 8 - 1
  local nt = {((r(2) & 0x38) << 10) >> 1, ((r(4) & 7) << 13) >> 1}
  local hsb = ((r(13) & 0x3f) << 10) >> 1
  local hmode = r(11) & 3; local vmode = (r(11) >> 2) & 1
  local mask = 0
  local tile = {}
  for y = 0, 223, 2 do
    local hsc = {}
    for p = 1, 2 do
      local o = (hmode == 0) and 0 or ((hmode == 2) and ((y & ~7) * 2) or (y * 2))
      hsc[p] = vram_i:read(hsb + o + p - 1) & 0x3ff
    end
    for x = 0, W - 1, 4 do
      local best, bl = -1, 0
      for p = 1, 2 do
        local vsc = (vmode == 0) and vsram_i:read(p - 1) or vsram_i:read(math.min(39, (x >> 4) * 2 + p - 1))
        local px = (x - hsc[p]) & hm; local py = (y + vsc) & vm
        local t = vram_i:read(nt[p] + (py >> 3) * hs + (px >> 3))
        if (t & 0x7ff) ~= 0 then
          local tx, ty = px & 7, py & 7
          if (t & 0x800) ~= 0 then tx = 7 - tx end
          if (t & 0x1000) ~= 0 then ty = 7 - ty end
          local wv = vram_i:read((t & 0x7ff) * 16 + ty * 2 + (tx >> 2))
          local c = (wv >> (12 - 4 * (tx & 3))) & 15
          if c ~= 0 then
            local key = ((t >> 15) & 1) * 2 + (p == 1 and 1 or 0)   -- B lo < A lo < B hi < A hi
            if key > best then best = key; bl = (t >> 13) & 3 end
          end
        end
      end
      if best >= 0 then mask = mask | (1 << bl) end
    end
    if mask == 15 then return 15 end
  end
  return mask
end
-- VDPFULL=dir (v0.05.1): binary dump per snapshot (VRAM, VSRAM, CRAM, regs, PAL_SHADOW, SPR_USE..MD_SRC)
-- for tools/mdrender.py (visible pixels per palette line)
local function vdpfull(G)
  local fh = io.open(string.format("%s/G%d.bin", os.getenv("VDPFULL"), G), "wb")
  local function wr(item, n) for i = 0, n-1 do local w = item:read(i); fh:write(string.char((w >> 8) & 255, w & 255)) end end
  wr(vram_item, 0x8000); wr(vsram_item, 0x40); wr(cram_item, 0x40)
  for i = 0, 23 do fh:write(string.char(regs_item:read(i) & 255)) end
  for a = 0xff0600, 0xff087f, 2 do local w = sp:read_u16(a); fh:write(string.char(w >> 8, w & 255)) end
  for a = 0xff05b8, 0xff05df, 2 do local w = sp:read_u16(a); fh:write(string.char(w >> 8, w & 255)) end
  fh:close()
end
-- IDXMASK=1: which colour indices (1-15) the visible sprites / planes really use, per line
local function vr(a) return vram_item:read((a & 0xffff) >> 1) end
local function tilemask(tile, cells, m)
  for c = 0, cells - 1 do
    local base = ((tile + c) & 0x7ff) * 32
    for w = 0, 15 do
      local v = vr(base + w*2)
      for sh = 0, 12, 4 do local n = (v >> sh) & 15 if n ~= 0 then m = m | (1 << n) end end
    end
  end
  return m
end
local function idxmasks()
  local r = function(n) return regs_item:read(n) end
  local h40 = (r(12) & 0x81) ~= 0
  local satb = (r(5) & (h40 and 0x7e or 0x7f)) << 9
  local sm, bm = {0,0,0,0}, {0,0,0,0}
  local link, n = 0, 0
  repeat
    local a = satb + link*8
    local y = vr(a) & 0x3ff; local sl = vr(a+2); local at = vr(a+4); local x = vr(a+6) & 0x1ff
    local w = ((sl>>10)&3)+1; local hh = ((sl>>8)&3)+1
    if y+hh*8 > 128 and y < 128+224 and x+w*8 > 128 and x < 128+320 then
      local pl = ((at>>13)&3) + 1
      sm[pl] = tilemask(at & 0x7ff, w*hh, sm[pl]) end
    link = sl & 0x7f; n = n + 1
  until link == 0 or n >= 80
  local hs = ({32,64,0,128})[(r(16)&3)+1]; local vs = ({32,64,0,128})[((r(16)>>4)&3)+1]
  for _, base in ipairs({(r(2) & 0x38) << 10, (r(4) & 0x07) << 13}) do
    for i = 0, hs*vs-1 do local t = vr(base + i*2); local pl = ((t>>13)&3)+1; bm[pl] = tilemask(t & 0x7ff, 1, bm[pl]) end
  end
  return string.format(" SPRMASK=%04X,%04X,%04X,%04X BGMASK=%04X,%04X,%04X,%04X", sm[1],sm[2],sm[3],sm[4], bm[1],bm[2],bm[3],bm[4])
end
local lr = 0
-- WTAP=file: record every RAM word written after host frame 200 (boot clear done);
-- at exit list unwritten ranges >= 64 bytes (all RAM mirrors E00000-FFFFFF folded
-- onto the 64 KiB), and (MD) writes into the compat RAM FF0500-FF0FFF by game code (v0.07 range)
local wtap, written, viol = os.getenv("WTAP"), {}, {}
local tapfc = 0
if wtap then
  taph = sp:install_write_tap(0xe00000, 0xffffff, "wtap", function(off, data, mask)
    if tapfc < 200 then return end
    written[(off & 0xffff) >> 1] = true
    if not isarc and (off & 0xffff) >= 0x0500 and (off & 0xffff) < 0x1000 then
      local pc = cpu.state["CURPC"].value
      if pc < 0x80000 or pc >= 0xa0000 then viol[#viol+1] = string.format("%06X by PC %06X", off, pc) end
    end
  end)
end
-- VDPLOG="g1-g2" (MD only): log every VDP port write with G, V counter and PC to VDPLOGF
local vdplog = os.getenv("VDPLOG")
local vg1, vg2, vlf = 0, -1, nil
if vdplog and not isarc then
  vg1, vg2 = string.match(vdplog, "(%d+)-(%d+)"); vg1, vg2 = tonumber(vg1), tonumber(vg2)
  vlf = io.open(os.getenv("VDPLOGF") or "/tmp/vdplog.txt", "w")
  vtap = sp:install_write_tap(0xc00000, 0xc0000f, "vdplog", function(off, data, mask)
    if G < vg1 or G > vg2 then return end
    local hv = sp:read_u16(0xC00008)
    vlf:write(string.format("G%d fc%d v%d h%d pc%06X %X %04X\n", G, fc, hv >> 8, hv & 0xff,
      cpu.state["CURPC"].value, off & 0xf, data & 0xffff))
  end)
end
-- PROFMARK=file (PROFILE builds): the compat layer writes id*2 (start) / id*2+1 (end) to
-- 0xFF0C20; this sums the emulated time between them per id (68000 cycles at 7.67 MHz) and
-- writes a table per 600 G plus the totals.  Nested ids are fine (each id has its own start).
local profmark = os.getenv("PROFMARK")
local pstart, ptot, pcnt, pmax, pwin = {}, {}, {}, {}, {}
if profmark then
  local CY = 53693175 / 7
  ptap = sp:install_write_tap(0xff0c20, 0xff0c21, "pmark", function(off, data, mask)
    local t = manager.machine.time:as_double()
    local id, e = data >> 1, data & 1
    if e == 0 then pstart[id] = t
    elseif pstart[id] then
      local c = (t - pstart[id]) * CY; pstart[id] = nil
      ptot[id] = (ptot[id] or 0) + c; pcnt[id] = (pcnt[id] or 0) + 1
      pwin[id] = (pwin[id] or 0) + c
      if c > (pmax[id] or 0) then pmax[id] = c end
    end end)
  local pf = io.open(profmark, "w")
  profwin = function()
    local s = string.format("G%d", G)
    for id = 0, 31 do if pwin[id] then s = s .. string.format(" %d:%.0f", id, pwin[id]); pwin[id] = nil end end
    pf:write(s .. string.format(" idle=%d/%d\n", sp:read_u32(0xff0c04), sp:read_u32(0xff0c08))); pf:flush()
  end
  profclose = function()
    for id = 0, 31 do if ptot[id] then pf:write(string.format("id %d n=%d total=%.0f mean=%.0f max=%.0f\n",
      id, pcnt[id], ptot[id], ptot[id] / pcnt[id], pmax[id])) end end
    pf:close()
  end
end
-- DISTCHECK=1 (v0.04 MD builds): after every frame with a new allocation, check each cached
-- palette distance (DCACHE 0xFF0C40, 8x8) against the distance recomputed from the shadow.
local distcheck = os.getenv("DISTCHECK")
local dc_alloc, dc_ok, dc_bad, dc_frames = -1, 0, 0, 0
local function srcoff(k) return (k & 3) * 32 + ((k & 4) ~= 0 and 0x200 or 0) end
function distframe()
  local a = sp:read_u32(0xff0ac0)
  if a == dc_alloc then return end
  dc_alloc = a; dc_frames = dc_frames + 1
  for i = 0, 7 do for j = 0, 7 do
    local v = sp:read_u16(0xff0c40 + (i * 8 + j) * 2)
    if v < 0x8000 then
      local d = 0
      for c = 0, 14 do
        local x = sp:read_u16(0xff0600 + 2 + srcoff(i) + c * 2)
        local y = sp:read_u16(0xff0600 + 2 + srcoff(j) + c * 2)
        for k = 0, 2 do d = d + math.abs(((x >> (4 * k)) & 15) - ((y >> (4 * k)) & 15)) end
      end
      if d == v then dc_ok = dc_ok + 1 else dc_bad = dc_bad + 1
        if dc_bad < 20 then log:write(string.format("DISTCHECK G=%d [%d][%d] cached=%d real=%d\n", G, i, j, v, d)) end end
    end
  end end
end
function distclose() log:write(string.format("DISTCHECK frames=%d ok=%d bad=%d\n", dc_frames, dc_ok, dc_bad)) end
-- SPLITDIFF=1: per frame with an active split, count colours that differ between the two halves
local splitdiff = os.getenv("SPLITDIFF")
local sd_hist, sd_n = {}, 0
function sdframe()
  if sp:read_u16(0xff0a48) >= 0x8000 then return end
  local n = 0
  for c = 0, 14 do if sp:read_u16(0xff0ad0 + c * 2) ~= sp:read_u16(0xff0a50 + c * 2) then n = n + 1 end end
  sd_hist[n] = (sd_hist[n] or 0) + 1; sd_n = sd_n + 1
end
function sdclose() local s = "SPLITDIFF frames=" .. sd_n; for k = 0, 15 do if sd_hist[k] then s = s .. string.format(" %d:%d", k, sd_hist[k]) end end; log:write(s .. "\n") end
-- DACLOG=file (MD): time of every Z80 write of DAC data (YM reg 0x2A), for the real
-- playback rate and its jitter.  Writes a histogram of the intervals (microseconds).
local daclog = os.getenv("DACLOG")
if daclog and not isarc then
  local z = manager.machine.devices[":genesis_snd_z80"]
  local zs = z.spaces["program"]
  local da, lastt, hist, n = 0, nil, {}, 0
  dtap = zs:install_write_tap(0x4000, 0x4001, "daclog", function(off, data, mask)
    if off == 0x4000 then da = data & 0xff
    elseif da == 0x2a then
      local t = manager.machine.time:as_double()
      if lastt then
        local us = math.floor((t - lastt) * 1e6 + 0.5)
        if us < 400 then hist[us] = (hist[us] or 0) + 1; n = n + 1 end
      end
      lastt = t
    end end)
  dacclose = function()
    local f = io.open(daclog, "w")
    for k, v in pairs(hist) do f:write(string.format("%d %d\n", k, v)) end
    f:close()
  end
end
-- AUDLOG=file: sound events with G.  Arcade: uPD7759 writes (0x880001), YM key-on (reg 0x28) and reg 0x2B.
-- MD: 68k writes to the Z80 mailbox CMD (0xA01F00), YM key-on/0x2B from the 68k (0xA04000) and from the Z80 (0x4000).
local audlog = os.getenv("AUDLOG")
if audlog then
  local af = io.open(audlog, "w")
  local yaddr = {0, 0}
  local function ym(port, data, who)
    if (port & 1) == 0 then yaddr[(port >> 1) + 1] = data & 0xff
    else
      local a = yaddr[(port >> 1) + 1]
      if port < 2 and (a == 0x28 or a == 0x2B) then af:write(string.format("G%d fc%d %s ym%02X=%02X\n", G, fc, who, a, data & 0xff)) end
    end
  end
  if isarc then
    atap1 = sp:install_write_tap(0x880000, 0x880001, "aud1", function(off, data, mask)
      af:write(string.format("G%d fc%d upd=%02X\n", G, fc, data & 0xff)) end)
    atap2 = sp:install_write_tap(0x840100, 0x840107, "aud2", function(off, data, mask)
      local port = ((off - 0x840100) >> 1) & 3
      ym(port, (mask & 0xff) ~= 0 and (data & 0xff) or (data >> 8), "68k") end)
  else
    atap1 = sp:install_write_tap(0xa01f00, 0xa01f01, "aud1", function(off, data, mask)
      if off == 0xa01f00 and (mask & 0xff00) ~= 0 and (data >> 8) ~= 0 then af:write(string.format("G%d fc%d zcmd=%02X\n", G, fc, data >> 8)) end end)
    atap2 = sp:install_write_tap(0xa04000, 0xa04003, "aud2", function(off, data, mask)
      local port = off - 0xa04000
      if (mask & 0xff00) ~= 0 then ym(port & 2, data >> 8, "68k") end
      if (mask & 0x00ff) ~= 0 then ym((port & 2) + 1, data & 0xff, "68k") end end)
    local z = manager.machine.devices[":genesis_snd_z80"]
    if z then
      local zs = z.spaces["program"]
      zyaddr = 0
      atap3 = zs:install_write_tap(0x4000, 0x4003, "aud3", function(off, data, mask)
        local port = off - 0x4000
        if port == 0 then zyaddr = data & 0xff elseif port == 1 and zyaddr == 0x2B then
          af:write(string.format("G%d fc%d z80 ym2B=%02X\n", G, fc, data & 0xff)) end end)
    else af:write("no z80 device\n") end
  end
  audclose = function() af:close() end
  -- uPD /BUSY as the game sees it: port C bit 6, read by the input routine 0x3E2E into 0xFF808E (inverted)
  local lastbusy = 0
  audframe = function()
    local b = (sp:read_u8(0xff808e) >> 6) & 1
    if b ~= lastbusy then af:write(string.format("G%d fc%d busy=%d\n", G, fc, b)); lastbusy = b end
  end
end
local function wtap_dump()
  if not wtap then return end
  local f = io.open(wtap, "w"); local st = nil
  for i = 0, 0x8000 do
    local w = (i == 0x8000) or written[i]
    if not w and st == nil then st = i end
    if w and st ~= nil then
      if (i - st) * 2 >= 64 then f:write(string.format("UNWRITTEN %06X-%06X %d bytes\n", 0xff0000 + st*2, 0xff0000 + i*2 - 1, (i-st)*2)) end
      st = nil end
  end
  for _, v in ipairs(viol) do f:write("GAMEWRITE " .. v .. "\n") end
  f:write(string.format("VIOLATIONS %d frames=%d\n", #viol, tapfc)); f:close()
end
sub = emu.add_machine_frame_notifier(function()
  tapfc = tapfc + 1
  fc = fc + 1
  local c = sp:read_u16(0xff8004)
  if last ~= nil and c ~= last then G = G + 1; adv = adv + 1 end
  want.tick = (want.tick or 0) + ((last ~= nil and ((c - last) & 0xffff) < 9) and ((c - last) & 0xffff) or 0)  -- v0.07: real game frames (lagt)
  last = c
  -- after the coin (G=300) the time base is the VBlank count since the coin: the arcade
  -- code times its scenes in VBlanks (palette fades, scroll, scripts), so this keeps
  -- both machines aligned even though the MD boot takes more VBlanks.
  if G >= 300 and coin_fc == nil then coin_fc = fc; log:write(string.format("COIN fc=%d\n", fc)) end
  if coin_fc ~= nil then G = 300 + (fc - coin_fc) end
  -- test-harness only: equalise the game RNG (0xFFE006, advanced once per VBlank at 0x3C16)
  -- when the coin is inserted, so both runs get the same enemy pattern despite different boot lag
  if os.getenv("SEEDRNG") and G == 300 and not want.seeded then want.seeded = true; sp:write_u32(0xffe006, 0x2A6D365B) end
  -- inputs keyed on G
  local coin = (G >= 300 and G < 306 and not os.getenv("NOCOIN")) and 1 or 0
  local fire = (G % 8 < 4) and 1 or 0
  if G % 60 == 0 then rnd = (rnd * 1103515245 + 12345) % 2147483648; lr = (rnd >> 3) & 3 end
  -- RSEED=n (v0.05): random inputs after the coin (same distribution as run_gpgx.py --random)
  local rs = tonumber(os.getenv("RSEED") or "0")
  local rb, ru, rd = 0, 0, 0
  if rs > 0 and G >= 306 then
    if fc % 15 == 0 or want.rp == nil then
      want.lcg = ((want.lcg or (rs * 7919 + 1)) * 1103515245 + 12345) % 2147483648
      local function r() want.lcg = (want.lcg * 1103515245 + 12345) % 2147483648; return want.lcg / 2147483648 end
      want.rp = {r() < .6 and 1 or 0, r() < .08 and 1 or 0, r() < .25 and 1 or 0, r() < .25 and 1 or 0, r() < .2 and 1 or 0, r() < .2 and 1 or 0}
    end
    fire, rb = want.rp[1], want.rp[2]
    lr = (want.rp[3] == 1) and 1 or ((want.rp[4] == 1) and 2 or 0); ru, rd = want.rp[5], want.rp[6]
  end
  -- INFILE (v0.06): inputs per game frame since the coin (run_gpgx.py INPLOG), so a GPGX game can be
  -- replayed on the arcade and on MAME MD with the same input for every game frame whatever the lag
  if os.getenv("INFILE") and coin_fc ~= nil then
    if want.inp == nil then
      want.inp = {}
      for l in io.lines(os.getenv("INFILE")) do
        local k, ia, ib, il, ir = l:match("(%d+) (%d) (%d) (%d) (%d)")
        k = tonumber(k); if want.inp[k] == nil then want.inp[k] = {tonumber(ia), tonumber(ib), tonumber(il), tonumber(ir)} end
      end
      want.adv0 = adv
    end
    local e = want.inp[adv - want.adv0]
    if e then fire, rb = e[1], e[2]; lr = (e[3] == 1) and 1 or ((e[4] == 1) and 2 or 0); ru, rd = 0, 0 end
  end
  if isarc then set("Coin 1", coin); set("P1 Button 1", fire); set("P1 Button 2", rb)
  else set("P1 Start", coin); set("P1 A", fire); set("P1 B", rb); set("P1 Up", ru); set("P1 Down", rd) end
  set("P1 Left", lr == 1 and 1 or 0); set("P1 Right", lr == 2 and 1 or 0)
  if (want[G] or (every > 0 and G % every == 0 and G > 0)) and not want["done"..G] then
    want["done"..G] = true
    manager.machine.video:snapshot()
    local extra = ""
    if not isarc then
      local function w4(a) return string.format("%d,%d,%d,%d", sp:read_u16(a), sp:read_u16(a+2), sp:read_u16(a+4), sp:read_u16(a+6)) end
      extra = string.format(" SPR_USE=%s BG_USE=%s SPR_MAP=%04X,%04X,%04X,%04X MD_SRC=%s", w4(0xff05b8), w4(0xff05c8),
        sp:read_u16(0xff05d0), sp:read_u16(0xff05d2), sp:read_u16(0xff05d4), sp:read_u16(0xff05d6),
        string.format("%03X,%03X,%03X,%03X", sp:read_u16(0xff05d8), sp:read_u16(0xff05da), sp:read_u16(0xff05dc), sp:read_u16(0xff05de)))
        .. string.format(" UPD_REQS=%d SPLIT arms=%d ok=%d miss=%d M=%d S=%d T=%d line=%d", sp:read_u8(0xff05f8),
             sp:read_u32(0xff0a78), sp:read_u32(0xff0a70), sp:read_u32(0xff0a74), sp:read_i16(0xff0a48),
             sp:read_i16(0xff0a44), sp:read_i16(0xff0a46), sp:read_i16(0xff0a7c))
        .. string.format(" PROF alloc=%d vlines=%d hlines=%d falls=%d", sp:read_u32(0xff0ac0), sp:read_u32(0xff0ac4), sp:read_u32(0xff0ac8), sp:read_u32(0xff0b54))
        .. string.format(" M5REC=%06X BG_AGE=%d TWAIT=%d CNOW=%d MERGED=%d", sp:read_u32(0xff0e64), sp:read_u16(0xff0e7a),
             sp:read_u16(0xff0e78), sp:read_u8(0xff0e7e), sp:read_u8(0xff0ce4))
    end
    if regs_item then
      local r = {}
      for i = 0, 18 do r[#r+1] = string.format("%02X", regs_item:read(i)) end
      extra = extra .. " VDPREGS=" .. table.concat(r, ",")
      if os.getenv("IDXMASK") and vram_item then extra = extra .. idxmasks() end
      if os.getenv("VDPFULL") and vram_item then vdpfull(G); extra = extra .. string.format(" VIS=%X", vismask()) end
      if os.getenv("VRAMDUMP") and vram_item then
        local f = io.open(string.format("%s_%d.bin", os.getenv("VRAMDUMP"), G), "wb")
        for i = 0, 0x7fff do local w = vram_item:read(i); f:write(string.char(w >> 8, w & 0xff)) end
        f:close()
      end
      if os.getenv("SATDUMP") and vram_item then
        local h40 = (regs_item:read(12) & 0x81) ~= 0
        local satb = (regs_item:read(5) & (h40 and 0x7e or 0x7f)) << 9
        local t, link, n = {}, 0, 0
        repeat
          local a = satb + link*8
          local sl = vr(a+2)
          t[#t+1] = string.format("%d:%03X,%04X,%04X,%03X", link, vr(a) & 0x3ff, sl, vr(a+4), vr(a+6) & 0x1ff)
          link = sl & 0x7f; n = n + 1
        until link == 0 or n >= 80
        local yl = {}
        for i = 0, 3 do yl[#yl+1] = string.format("%d-%d", sp:read_i16(0xff0a10 + i*2), sp:read_i16(0xff0a18 + i*2)) end
        extra = extra .. "\nSAT " .. table.concat(t, " ") .. "\nYLOHI " .. table.concat(yl, " ")
      end
      if os.getenv("PALDUMP") then
        local c = {}
        local ps = manager.machine.memory.shares[":paletteram"]
        for i = 0, 63 do
          if isarc then c[#c+1] = string.format("%04X", ps:read_u16(i*2))
          else c[#c+1] = string.format("%04X", sp:read_u16(0xff0600 + i*2)) end
        end
        for i = 0x100, 0x13f do
          if isarc then c[#c+1] = string.format("%04X", ps:read_u16(i*2))
          else c[#c+1] = string.format("%04X", sp:read_u16(0xff0600 + i*2)) end
        end
        extra = extra .. "\nPAL " .. table.concat(c, " ")
      end
    end
    log:write(string.format("snap G=%d host_frame=%d%s\n", G, fc, extra)); log:flush()
  end
  if coin_fc ~= nil and adv_coin == nil then adv_coin = adv; fc_coin2 = fc; want.tick0 = want.tick end
  if fc % 60 == 0 then log:write(string.format("frame %d G=%d lag=%d adv=%d lagc=%d lagt=%d\n", fc, G, fc - G, adv,
    adv_coin and ((fc - fc_coin2) - (adv - adv_coin)) or -1, adv_coin and ((fc - fc_coin2) - (want.tick - want.tick0)) or -1))
    if not isarc then log:write(string.format("  prof alloc=%d vlines=%d hlines=%d dmat=%d late=%d falls=%d lost=%d skip=%d ok=%d\n", sp:read_u32(0xff0ac0), sp:read_u32(0xff0ac4), sp:read_u32(0xff0ac8), sp:read_u32(0xff0b50), sp:read_u32(0xff0b5c), sp:read_u32(0xff0b54), sp:read_u32(0xff0b60), sp:read_u32(0xff0b64), sp:read_u32(0xff0a70))) end
    log:flush() end
  if audframe then audframe() end
  if distcheck and not isarc then distframe() end
  if splitdiff and not isarc then sdframe() end
  if profwin and G > 0 and G % 600 == 0 and G ~= lastpw then lastpw = G; profwin() end
  if gmax > 0 and G >= gmax then wtap_dump(); if audclose then audclose() end; if profclose then profclose() end; if dacclose then dacclose() end; if distcheck and not isarc then distclose() end; if splitdiff and not isarc then sdclose() end; manager.machine:exit() end
end)
