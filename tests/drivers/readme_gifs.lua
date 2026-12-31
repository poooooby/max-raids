-- Driver (Emerald): the README's two moving pictures as frames, 15 a second of the game's own time:
-- in_0001.png .. the raid's intro, at_0001.png .. its first turn (Blaziken Dynamaxes, Charizard's G-Max
-- Wildfire falls on the team). The frames are made into GIFs with ffmpeg afterwards.
--   SHOT_DIR=<dir> SHOT_W=960 SHOT_H=540 POKEPORT_DRIVER=mods/max_raids/tests/drivers/readme_gifs.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  require("mods.max_raids.tests.drivers.no_companion")()
  local dir = os.getenv("SHOT_DIR") or "."
  love.window.setMode(tonumber(os.getenv("SHOT_W")) or 960, tonumber(os.getenv("SHOT_H")) or 540, { vsync = 0 })
  U.wait(4)
  local n = 0
  while not (game.phase == "boot" and game.boot) and n < 900 do U.wait(1) n = n + 1 end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(60)
  local C = require("src.core.game3.constants").of("emerald")
  local s = require("src.core.game3.runtime").getSession()
  s.party = {}
  for _, sp in ipairs({ "BLAZIKEN", "GARDEVOIR", "SALAMENCE", "METAGROSS" }) do
    require("src.core.game3.party").giveMon(s, C:require("species", "SPECIES_" .. sp), 70)
  end
  local X = game.mods.exports.max_raids
  local R = X.raid
  -- one frame in four of the game's 60 a second, written as it is drawn
  local function record(prefix, going, limit)
    local k = 0
    for i = 0, limit do
      if not going() then break end
      if i % 4 == 0 then
        k = k + 1
        local path = ("%s/%s_%04d.png"):format(dir, prefix, k)
        love.graphics.captureScreenshot(function(img)
          local f = io.open(path, "wb")
          if f then f:write(img:encode("png"):getString()) f:close() end
          img:release()
        end)
      end
      local e = R.current() and R.current().events and R.current().events[R.current().evI or 0]
      if i % 15 == 0 then log(prefix, k, X.state().phase, e and (e.text or e.kind) or "") end
      U.wait(1)
    end
  end
  R.openDen({ active = true, boss = "CHARIZARD_4", stars = 4, x = 0, y = 0 })
  U.wait(60)
  R.denStart()
  for _ = 1, 600 do if X.state().phase == "intro" then break end U.wait(1) end
  record("in", function() return X.state().phase == "intro" end, 1500)
  local function ready() return X.state().phase == "command" and not R.current().say end
  for _ = 1, 600 do if ready() then break end U.wait(1) end
  U.wait(30)
  local r = R.current()
  for i = 1, 4 do
    R.choose("fight")
    U.wait(20)
    if i == 1 then R.choose("dynamax") U.wait(20) end
    local k = 1
    for j, mv in ipairs(r.members[i].b.moves) do if (tonumber(mv.power) or 0) > (tonumber(r.members[i].b.moves[k].power) or 0) and not mv.friendly then k = j end end
    R.choose("move" .. k)
    U.wait(10)
    if r.cmd and r.cmd.menu == "target" then
      for j, row in ipairs(r.cmd.moveList or {}) do if row.live ~= false then R.choose("move" .. j) break end end
    end
    U.wait(20)
  end
  record("at", function() return X.state().phase == "battle" end, 2600)
  log("DONE")
end

return function(game)
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    print("[driver]", table.concat(parts, " "))
    io.stdout:flush()
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("FAIL ERROR", tostring(err)) end
  love.event.quit()
end
