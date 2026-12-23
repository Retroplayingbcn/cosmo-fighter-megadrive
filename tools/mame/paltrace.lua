-- Palette-allocation trace of the MD build in MAME's "genesis" driver (mode 5 tables, phase 5).
-- Same line format as tools/gpgx/run_gpgx.py --trace:
--   P <id> <128 words hex: PAL_SHADOW bg lines 0-3 (0xFF0600) + sprite lines 0-3 (0xFF0800)>
--   F <fc> <G> <pal id> <bg cells x4> <sprite cells x4> <blank> <SEP_MASK> <ASG x4> <SPLIT_S> <SPLIT_T> [<VIS>]
-- VIS (v0.05.1, MAME only): hex mask of the bg palette lines that really show on screen this frame
-- (planes A/B on a 4x2-pixel grid, priority and transparency applied, sprites ignored = conservative).
-- Used by mode5_tables.py: a bg line never visible under a key does not own its MD line.
-- Env: TRACE=file  GMAX=stop at game time G (default 9900)  RSEED=n random inputs (0 = fixed pattern)
--      NOFIRE=1 never fire (game over / continue paths)
--      NOCOIN=1 (v1.0): never insert the coin (attract / title traces)
--      INFILE=file (v0.06) inputs per game frame since the coin (tools/gpgx/run_gpgx.py INPLOG), SEEDRNG=1
local cpu = manager.machine.devices[":maincpu"]
local sp = cpu.spaces["program"]
local fields = {}
for tag, port in pairs(manager.machine.ioport.ports) do for n, f in pairs(port.fields) do fields[n] = f end end
local function set(n, v) if fields[n] then fields[n]:set_value(v) end end
local out = io.open(os.getenv("TRACE") or "/tmp/paltrace.txt", "w")
local gmax = tonumber(os.getenv("GMAX") or "9900")
local rseed = tonumber(os.getenv("RSEED") or "0")
local nofire = os.getenv("NOFIRE") == "1"
local fc, G, last, coin_fc, rnd, lr = 0, 0, nil, nil, 12345, 0
local pals, npal = {}, 0
local rpad = {}
local inp, inadv = nil, nil
local lcg = rseed * 7919 + 1
local function rand() lcg = (lcg * 1103515245 + 12345) % 2147483648; return lcg / 2147483648 end
local vdp = manager.machine.devices[":gen_vdp"]
local regs_i, vram_i, vsram_i
for k, v in pairs(vdp.items) do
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
-- HIST=n (v0.07, needs a ROM built with EXPERIMENT=9): every n frames one line
--   H <fc> <bg index masks x4, hex> <pixels per colour index 1-15 of each C-2 sprite line, x4>
-- bg mask: bit i = colour i is used by some tile of that palette line in an on-screen cell of plane A or B
-- (even if covered: conservative).  Sprite counts: opaque pixels of the SAT sprites inside the screen.
local hist = tonumber(os.getenv("HIST") or "0")
local function histline()
  local function r(n) return regs_i:read(n) end
  local W = ((r(12) & 0x81) ~= 0) and 320 or 256
  local hs = ({32, 64, 0, 128})[(r(16) & 3) + 1]; local vsz = ({32, 64, 0, 128})[((r(16) >> 4) & 3) + 1]
  local nt = {((r(2) & 0x38) << 10) >> 1, ((r(4) & 7) << 13) >> 1}
  local hsb = ((r(13) & 0x3f) << 10) >> 1
  local hmode = r(11) & 3; local tm = {}
  local function tmask(t)
    local m = tm[t]
    if m == nil then m = 0
      for i = 0, 15 do local w = vram_i:read(t * 16 + i)
        m = m | (1 << (w & 15)) | (1 << ((w >> 4) & 15)) | (1 << ((w >> 8) & 15)) | (1 << (w >> 12)) end
      tm[t] = m
    end
    return m
  end
  local bg = {0, 0, 0, 0}
  if (r(1) & 0x40) ~= 0 then
    for p = 1, 2 do
      local vsc = vsram_i:read(p - 1)
      for row = 0, 28 do
        local y = math.min(223, row * 8)
        local o = (hmode == 0) and 0 or ((hmode == 2) and ((y & ~7) * 2) or (y * 2))
        local h = vram_i:read(hsb + o + p - 1) & 0x3ff
        local cy = ((row * 8 + vsc) >> 3) & (vsz - 1)
        for col = 0, W // 8 do
          local t = vram_i:read(nt[p] + cy * hs + (((col * 8 - h) >> 3) & (hs - 1)))
          if (t & 0x7ff) ~= 0 then local l = ((t >> 13) & 3) + 1; bg[l] = bg[l] | tmask(t & 0x7ff) end
        end
      end
    end
  end
  local sp_ = {}; for l = 1, 4 do sp_[l] = {}; for i = 0, 15 do sp_[l][i] = 0 end end
  local sat = ((r(5) & 0x7f) << 9) >> 1; local n, cnt = 0, 0
  repeat
    local e = sat + n * 4
    local y, sl, at, x = (vram_i:read(e) & 0x1ff) - 128, vram_i:read(e + 1), vram_i:read(e + 2), (vram_i:read(e + 3) & 0x1ff) - 128
    local wc, hc = ((sl >> 10) & 3) + 1, ((sl >> 8) & 3) + 1
    if y < 224 and y + hc * 8 > 0 and x < W and x + wc * 8 > 0 then
      local s = sp_[((at >> 13) & 3) + 1]; local t = at & 0x7ff
      for k = 0, wc * hc - 1 do
        for i = 0, 15 do local w = vram_i:read((((t + k) & 0x7ff) * 16 + i))
          if w ~= 0 then for q = 0, 12, 4 do local c = (w >> q) & 15; s[c] = s[c] + 1 end end
        end
      end
    end
    n = sl & 0x7f; cnt = cnt + 1
  until n == 0 or cnt >= 80 or n >= 80
  local o = {}
  for l = 1, 4 do local u = {}; for i = 1, 15 do u[i] = sp_[l][i] end; o[l] = table.concat(u, ",") end
  return string.format("%X %X %X %X %s", bg[1] & 0xfffe, bg[2] & 0xfffe, bg[3] & 0xfffe, bg[4] & 0xfffe, table.concat(o, " "))
end
local function s16(v) if v >= 0x8000 then return -1 end return v end
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  local c = sp:read_u16(0xff8004)
  if last ~= nil and c ~= last then G = G + 1; if coin_fc ~= nil and inadv then inadv = inadv + 1 end end
  if os.getenv("SEEDRNG") and coin_fc == nil and G >= 300 then sp:write_u32(0xffe006, 0x2A6D365B) end
  last = c
  if G >= 300 and coin_fc == nil then coin_fc = fc end
  if coin_fc ~= nil then G = 300 + (fc - coin_fc) end
  local coin = (G >= 300 and G < 306 and not os.getenv("NOCOIN")) and 1 or 0
  local fire = (G % 8 < 4) and 1 or 0
  if G % 60 == 0 then rnd = (rnd * 1103515245 + 12345) % 2147483648; lr = (rnd >> 3) & 3 end
  local pad = {a = fire, b = 0, left = (lr == 1) and 1 or 0, right = (lr == 2) and 1 or 0, up = 0, down = 0}
  if rseed > 0 and G >= 306 then
    if fc % 15 == 0 then
      rpad = {a = rand() < .6 and 1 or 0, b = rand() < .08 and 1 or 0, left = rand() < .25 and 1 or 0,
              right = rand() < .25 and 1 or 0, up = rand() < .2 and 1 or 0, down = rand() < .2 and 1 or 0}
    end
    for k, v in pairs(rpad) do pad[k] = v end
  end
  if os.getenv("INFILE") and coin_fc ~= nil then
    if inp == nil then
      inp = {}; inadv = 0
      for l in io.lines(os.getenv("INFILE")) do
        local k, ia, ib, il, ir = l:match("(%d+) (%d) (%d) (%d) (%d)")
        k = tonumber(k); if inp[k] == nil then inp[k] = {tonumber(ia), tonumber(ib), tonumber(il), tonumber(ir)} end
      end
    end
    local e = inp[inadv]
    if e then pad.a, pad.b, pad.left, pad.right, pad.up, pad.down = e[1], e[2], e[3], e[4], 0, 0 end
  end
  if nofire then pad.a = 0 end
  set("P1 Start", coin); set("P1 A", pad.a); set("P1 B", pad.b)
  set("P1 Left", pad.left); set("P1 Right", pad.right); set("P1 Up", pad.up); set("P1 Down", pad.down)
  local w = {}
  for i = 0, 63 do w[#w + 1] = string.format("%04X", sp:read_u16(0xff0600 + i * 2)) end
  for i = 0, 63 do w[#w + 1] = string.format("%04X", sp:read_u16(0xff0800 + i * 2)) end
  local k = table.concat(w)
  if pals[k] == nil then pals[k] = npal; out:write(string.format("P %d %s\n", npal, k)); npal = npal + 1 end
  local function w4(a, f) local t = {} for i = 0, 3 do t[#t + 1] = f(sp:read_u16(a + i * 2)) end return table.concat(t, ",") end
  local function bgc(i) return sp:read_u16(0xff05c8 + i * 2) | sp:read_u16(0xff05c0 + i * 2) end
  out:write(string.format("F %d %d %d %d,%d,%d,%d %s %d %04X %s %d %d\n", fc, G, pals[k], bgc(0), bgc(1), bgc(2), bgc(3),
    w4(0xff05b8, tostring), sp:read_u8(0xff05a3) & 1, sp:read_u16(0xff0a40), w4(0xff05f0, tostring),
    s16(sp:read_u16(0xff0a44)), s16(sp:read_u16(0xff0a46))))
  if not novis then out:seek("cur", -1); out:write(string.format(" %X\n", vismask())) end
  if hist > 0 and fc % hist == 0 then out:write(string.format("H %d %s\n", fc, histline())) end
  if G >= gmax then out:close(); manager.machine:exit() end
end)
