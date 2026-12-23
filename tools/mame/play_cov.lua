-- Gameplay coverage driver: coin, start, pseudo-random inputs; trace to FIFO; hardware taps.
local cpu = manager.machine.devices[":maincpu"]
local sp = cpu.spaces["program"]
local P = manager.machine.ioport.ports
local function fld(p,n) return P[p].fields[n] end
local seen = {}
local function key(k) seen[k]=(seen[k] or 0)+1 end
local pc = function() return cpu.state["CURPC"].value end
taps = {}
taps[1] = sp:install_write_tap(0x800000, 0xbfffff, "hw_w", function(o,d,m) key(string.format("W %06X pc=%06X", o, pc())) end)
taps[2] = sp:install_read_tap(0x800000, 0xbfffff, "hw_r", function(o,d,m) key(string.format("R %06X pc=%06X", o, pc())) end)
taps[3] = sp:install_read_tap(0xe00000, 0xfeffff, "mir_r", function(o,d,m) key(string.format("MIRROR R %06X pc=%06X", o, pc())) end)
taps[4] = sp:install_write_tap(0xe00000, 0xfeffff, "mir_w", function(o,d,m) key(string.format("MIRROR W %06X pc=%06X", o, pc())) end)
taps[5] = sp:install_read_tap(0x000000, 0x1fffff, "romr", function(o,d,m) if o>=0x100 and o<0x200 then key(string.format("HDR R %06X pc=%06X", o, pc())) end end)
local fc = 0
local rnd = 12345
local function rand() rnd = (rnd*1103515245+12345) % 2147483648 return rnd end
local function dump()
  local f = io.open(os.getenv("TAPOUT"), "w")
  local ks = {} for k,_ in pairs(seen) do ks[#ks+1]=k end table.sort(ks)
  for _,k in ipairs(ks) do f:write(k.." x"..seen[k].."\n") end
  f:close()
end
local tracefile = os.getenv("TRACEFIFO")
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  if fc == 1 and tracefile then manager.machine.debugger:command("trace "..tracefile..",maincpu,noloop") manager.machine.debugger.execution_state="run" end
  local coin = (fc % 1800 >= 300 and fc % 1800 < 306) and 1 or 0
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
end)
