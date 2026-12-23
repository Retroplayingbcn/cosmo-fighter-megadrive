-- Boot test of the MD build in MAME's "genesis" driver: snapshots + PC samples + pad script
local cpu = manager.machine.devices[":maincpu"]
local fc = 0
local log = io.open(os.getenv("MDLOG") or "/tmp/md_test.log", "w")
local P = manager.machine.ioport.ports
local function setpad(name, v)
  for tag, port in pairs(P) do for fname, f in pairs(port.fields) do
    if fname == name then f:set_value(v) end end end
end
local script = os.getenv("PADSCRIPT") or ""
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  if fc % 60 == 0 then
    local sp = cpu.spaces["program"]
    log:write(string.format("frame %5d PC=%06X SR=%04X compat_frames=%d e8008=%04X\n", fc, cpu.state["CURPC"].value, cpu.state["SR"].value, sp:read_u32(0xFFE5A8), sp:read_u16(0xFF8008)))
    log:flush()
  end
  -- PADSCRIPT: "start:frameA-frameB,b1:..."  (field names from -listxml)
  for item in string.gmatch(script, "[^,]+") do
    local name, a, b = string.match(item, "([^:]+):(%d+)-(%d+)")
    if name then setpad(name, (fc >= tonumber(a) and fc < tonumber(b)) and 1 or 0) end
  end
  local se = tonumber(os.getenv("SNAPEVERY") or "0")
  if se > 0 and fc % se == 0 then manager.machine.video:snapshot() end
end)
