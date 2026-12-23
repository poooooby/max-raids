-- Drivers: the engine's desktop second-screen companion kept off for the run. A driver run starts it
-- (a second instance of the game, fed over a loopback socket), and each frame pushed to it - a read
-- back, lz4, the send - costs a frame ~20 ms, so a driver played at a fraction of its speed. The
-- module is the one every mod is handed (ctx.secondScreen), so it is turned off and its switch and
-- detection answered here: no display, the pad on the main window. PROBE_COMPANION=1 leaves it
-- alone. A driver that stands a display in (screen2_probe, gear_raid_probe ...) does so through the
-- raid's own bridge, not this module. Required once at a driver's start; a second call does nothing.
return function()
  if os.getenv("PROBE_COMPANION") == "1" then return false end
  local ok, SS = pcall(require, "src.render.SecondScreen")
  if not ok or type(SS) ~= "table" or SS.__mrNoCompanion then return false end
  pcall(SS.setEnabled, false)
  SS.__mrNoCompanion = true
  SS.setEnabled = function() end
  SS.available = function() return false end
  SS.detected = function() return false end
  print("[driver]\tthe desktop companion kept off for the run (PROBE_COMPANION=1 keeps it)")
  return true
end
