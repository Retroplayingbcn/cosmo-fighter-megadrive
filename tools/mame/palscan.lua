-- Palette-line usage scanner (works on arcade sonicfgt and on MD build in genesis driver)
-- Every SAMPLE frames: VDP regs, sprite list palette lines, plane palette lines, palette contents.
local cpu = manager.machine.devices[":maincpu"]
local vdp = manager.machine.devices[":gen_vdp"]
local isarc = manager.machine.system.name ~= "genesis"
local P = manager.machine.ioport.ports
local function fld(p,n) local port=P[p] if port and port.fields[n] then return port.fields[n] end end
local out = io.open(os.getenv("PALOUT") or "/tmp/palscan.txt", "w")
local SAMPLE = tonumber(os.getenv("SAMPLE") or "30")
local SNAP = tonumber(os.getenv("SNAPEVERY") or "0")
local regs_item, vram_item
for k,v in pairs(vdp.items) do if k:match("m_regs$") then regs_item = emu.item(v) end if k:match("m_vram$") then vram_item = emu.item(v) end end
local vram = { read_u16 = function(self, a) return vram_item:read((a & 0xffff) >> 1) end }
local function reg(n) return regs_item:read(n) end
local palshare = manager.machine.memory.shares[":paletteram"]
local fc, rnd = 0, 12345
local function rand() rnd = (rnd*1103515245+12345) % 2147483648 return rnd end
local function cnt4() return {0,0,0,0} end
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  -- inputs (arcade: coin once, autofire, wiggle; MD: start once, A autofire)
  if isarc then
    local c = fld(":SERVICE","Coin 1"); if c then c:set_value((fc>=300 and fc<306) and 1 or 0) end
    local b = fld(":P1","P1 Button 1"); if b then b:set_value((fc % 8 < 4) and 1 or 0) end
    if fc % 60 == 0 then local r = rand(); fld(":P1","P1 Left"):set_value((r>>3)&1); fld(":P1","P1 Right"):set_value(((r>>3)&1)==1 and 0 or ((r>>4)&1)) end
  else
    for tag,port in pairs(P) do for n,f in pairs(port.fields) do
      if n=="P1 Start" then f:set_value((fc>=300 and fc<306) and 1 or 0) end
      if n=="P1 A" then f:set_value((fc % 8 < 4) and 1 or 0) end
    end end
    if fc % 60 == 0 then local r = rand()
      for tag,port in pairs(P) do for n,f in pairs(port.fields) do
        if n=="P1 Left" then f:set_value((r>>3)&1) end
        if n=="P1 Right" then f:set_value(((r>>3)&1)==1 and 0 or ((r>>4)&1)) end end end end
  end
  if SNAP > 0 and fc % SNAP == 0 then manager.machine.video:snapshot() end
  if fc % SAMPLE ~= 0 then return end
  local h40 = (reg(12) & 0x81) ~= 0
  local satb = (reg(5) & (h40 and 0x7e or 0x7f)) << 9
  local spl = cnt4(); local n, link = 0, 0
  repeat
    local a = satb + link*8
    local y = vram:read_u16(a) & 0x3ff
    local sl = vram:read_u16(a+2); local at = vram:read_u16(a+4); local x = vram:read_u16(a+6) & 0x1ff
    local w = ((sl>>10)&3)+1; local hh = ((sl>>8)&3)+1
    if y+hh*8 > 128 and y < 128+224 and x+w*8 > 128 and x < 128+320 then
      local pl = (at>>13)&3; spl[pl+1] = spl[pl+1] + w*hh end
    link = sl & 0x7f; n = n + 1
  until link == 0 or n >= 80
  local function plane(base)
    local c = cnt4()
    local hs = ({32,64,0,128})[(reg(16)&3)+1]; local vs = ({32,64,0,128})[((reg(16)>>4)&3)+1]
    if hs == 0 or vs == 0 then return c end
    for i = 0, hs*vs-1 do local t = vram:read_u16(base + i*2) if (t & 0x7ff) ~= 0 then local pl=(t>>13)&3 c[pl+1]=c[pl+1]+1 end end
    return c
  end
  local pa = plane((reg(2) & 0x38) << 10)
  local pb = plane((reg(4) & 0x07) << 13)
  local line = string.format("f=%d pc=%06X r1=%02X r12=%02X spr=%d,%d,%d,%d A=%d,%d,%d,%d B=%d,%d,%d,%d",
    fc, cpu.state["CURPC"].value, reg(1), reg(12), spl[1],spl[2],spl[3],spl[4], pa[1],pa[2],pa[3],pa[4], pb[1],pb[2],pb[3],pb[4])
  if isarc and palshare then
    local bg, sp = {}, {}
    for i=0,63 do bg[#bg+1] = string.format("%04X", palshare:read_u16(i*2)) end
    for i=0,63 do sp[#sp+1] = string.format("%04X", palshare:read_u16((0x100+i)*2)) end
    line = line .. " BG=" .. table.concat(bg,"") .. " SP=" .. table.concat(sp,"")
  end
  out:write(line.."\n"); out:flush()
end)
