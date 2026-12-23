-- RAM usage estimate via periodic RAM dumps + gameplay inputs + snapshots (no debugger)
local cpu = manager.machine.devices[":maincpu"]
local sp = cpu.spaces["program"]
local P = manager.machine.ioport.ports
local function fld(p,n) return P[p].fields[n] end
local base, changed = nil, {}
local fc, rnd = 0, 12345
local function rand() rnd = (rnd*1103515245+12345) % 2147483648 return rnd end
local function dump()
  local f = io.open(os.getenv("RAMOUT"), "w")
  local s = nil
  for i = 1, 0x10000 do
    local u = changed[i] or (base and base:byte(i) ~= 0)
    if not u and s == nil then s = i end
    if u and s ~= nil then if i - s >= 0x40 then f:write(string.format("QUIET %06X-%06X (%d bytes)\n", 0xff0000+s-1, 0xff0000+i-2, i-s)) end s = nil end
  end
  if s then f:write(string.format("QUIET %06X-FFFFFF\n", 0xff0000+s-1)) end
  f:close()
end
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  if fc % 15 == 0 and fc >= 120 then
    local cur = sp:read_range(0xff0000, 0xffffff, 8)
    if base == nil then base = cur else
      for i = 1, #cur do if not changed[i] and cur:byte(i) ~= base:byte(i) then changed[i] = true end end
    end
  end
  local coin = (fc % 3600 >= 300 and fc % 3600 < 306) and 1 or 0
  fld(":SERVICE","Coin 1"):set_value(coin)
  if fc % 60 == 0 then
    local r = rand()
    fld(":P1","P1 Left"):set_value((r>>3)&1)
    fld(":P1","P1 Right"):set_value(((r>>3)&1)==1 and 0 or ((r>>4)&1))
    fld(":P1","P1 Button 2"):set_value(((r>>6)&7)==0 and 1 or 0)
    fld(":P1","P1 Button 3"):set_value(((r>>9)&7)==0 and 1 or 0)
  end
  fld(":P1","P1 Button 1"):set_value((fc % 8 < 4) and 1 or 0)
  if fc % 600 == 0 then dump() end
  local se = tonumber(os.getenv("SNAPEVERY") or "0")
  if se > 0 and fc % se == 0 then manager.machine.video:snapshot() end
end)
