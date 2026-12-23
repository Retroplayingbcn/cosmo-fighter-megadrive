-- count YM2612 key-on writes (reg 0x28, any operator bit) seen on the Z80 bus, per 300 host frames after frame 600 (coin at 400)
local z = manager.machine.devices[":genesis_snd_z80"]
local zs = z.spaces["program"]
local f = io.open(os.getenv("OUT"), "w")
local addr, n, fc, tot = 0, 0, 0, 0
local fields = {} for _, p in pairs(manager.machine.ioport.ports) do for k, v in pairs(p.fields) do fields[k] = v end end
tap = zs:install_write_tap(0x4000, 0x4003, "ko", function(off, data, mask)
  if off == 0x4000 then addr = data & 0xff elseif off == 0x4001 and addr == 0x28 and (data & 0xf0) ~= 0 and fc > 600 then n = n + 1; tot = tot + 1 end end)
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  if fields["P1 Start"] then fields["P1 Start"]:set_value((fc >= 400 and fc < 406) and 1 or 0) end
  if fields["P1 A"] then fields["P1 A"]:set_value((fc % 8 < 4) and 1 or 0) end
  if fc > 600 and fc % 300 == 0 then f:write(string.format("fc %d keyons %d\n", fc, n)); n = 0 end
  if fc >= tonumber(os.getenv("FMAX") or "6600") then f:write(string.format("total %d over %d host frames\n", tot, fc - 600)); f:close(); manager.machine:exit() end
end)
