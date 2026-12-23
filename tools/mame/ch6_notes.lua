-- log YM2612 ch6 key events (reg 0x28, ch 6) and DAC enable (0x2B) writes seen on the Z80 bus, with host frame
local zs = manager.machine.devices[":genesis_snd_z80"].spaces["program"]
local f = io.open(os.getenv("OUT"), "w")
local addr, fc = 0, 0
local fields = {} for _, p in pairs(manager.machine.ioport.ports) do for k, v in pairs(p.fields) do fields[k] = v end end
tap = zs:install_write_tap(0x4000, 0x4001, "c6", function(off, data, mask)
  if off == 0x4000 then addr = data & 0xff
  elseif addr == 0x28 and (data & 7) == 6 then f:write(string.format("%d K %02X\n", fc, data & 0xff))
  elseif addr == 0x2B then f:write(string.format("%d D %02X\n", fc, data & 0xff)) end end)
sub = emu.add_machine_frame_notifier(function()
  fc = fc + 1
  fields["P1 Start"]:set_value((fc >= 400 and fc < 406) and 1 or 0)
  fields["P1 A"]:set_value((fc % 8 < 4) and 1 or 0)
  if fc >= 10600 then f:close(); manager.machine:exit() end
end)
