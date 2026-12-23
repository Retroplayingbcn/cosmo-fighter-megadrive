-- arcade RAM dumps every 30 frames; FIRE=0 never fire, MOVE=0 never move; OUT=file; SNAP=n snapshot every n frames
local sp = manager.machine.devices[":maincpu"].spaces["program"]
local f = io.open(os.getenv("OUT"),"wb")
local fire = os.getenv("FIRE") ~= "0"; local move = os.getenv("MOVE") ~= "0"
local snap = tonumber(os.getenv("SNAP") or "0")
local fc=0
local fields={} for _,p in pairs(manager.machine.ioport.ports) do for fn,fld in pairs(p.fields) do fields[fn]=fld end end
local function set(n,v) if fields[n] then fields[n]:set_value(v) end end
sub = emu.add_machine_frame_notifier(function()
  fc=fc+1
  local coin = (fc>=600 and fc<606) and 1 or 0
  set("Coin 1", coin); set("P1 Button 1", (fire and fc%8<4) and 1 or 0)
  local lr = move and ((fc // 90) % 3) or 0
  set("P1 Left", lr==1 and 1 or 0); set("P1 Right", lr==2 and 1 or 0)
  if fc%30==0 then
    local t={}
    for a=0xff8000,0xffffff,2 do local v=sp:read_u16(a); t[#t+1]=string.char(v>>8, v&255) end
    f:write(table.concat(t)); f:flush()
  end
  if snap > 0 and fc % snap == 0 then manager.machine.video:snapshot() end
  if fc>=11400 then f:close(); manager.machine:exit() end
end)
