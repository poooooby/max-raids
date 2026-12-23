-- Driver: every Gigantamax boss's cry is its species' own from the game (Audio.playCry), deepened to
-- Rd.GIANT_CRY - none read from the mod's files. Each pack key's Rd.cry is called with Audio.playCry
-- caught: the species it is asked for (the National Dex number's slot, as the boss's battle takes it)
-- and the pitch set on its Source.
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/cry_probe.lua love .

local function body(game, log)
  local U = require("tests.drivers.util")
  require("mods.max_raids.tests.drivers.no_companion")()
  local fails = 0
  local function check(ok, what) if not ok then fails = fails + 1 end; log((ok and "ok   " or "FAIL ") .. what) end
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  love.window.setMode(960, 640, { resizable = true, highdpi = false, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then log("FAIL boot"); return end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(240)
  local Audio = require("src.core.game3.audio")
  local Pokemon = require("src.core.game3.pokemon")
  local X = game.mods.exports.max_raids
  local R = X.raid
  local keys = X.bosses()
  check(type(keys) == "table" and #keys == 37, "the pack's bosses listed (" .. tostring(keys and #keys) .. ")")
  local asked = nil
  local play = Audio.playCry
  Audio.playCry = function(species, ...)
    asked = species
    return play(species, ...)
  end
  local good = 0
  for _, key in ipairs(keys or {}) do
    asked = nil
    local ok, res = pcall(R.cry, key)
    local src = Audio._crySource
    local p = src and src.getPitch and select(2, pcall(src.getPitch, src))
    local nat = asked and select(2, pcall(Pokemon.national, asked))
    local name = asked and select(2, pcall(Pokemon.keyName, asked))
    local fine = ok and res == true and asked ~= nil and math.abs((tonumber(p) or 0) - R.GIANT_CRY) < 0.001
    if fine then good = good + 1 end
    log(("  %-16s species %s (#%s %s) pitch %s %s"):format(key, tostring(asked), tostring(nat), tostring(name),
      tostring(p), fine and "" or "<- " .. tostring(res)))
    U.wait(3)
  end
  Audio.playCry = play
  check(good == #(keys or {}), ("every boss cries as its species, deepened (%d of %d)"):format(good, #(keys or {})))
  local okR = pcall(function() return love.filesystem.getInfo("mods/max_raids/assets/bosses/cries") end)
  local info = okR and love.filesystem.getInfo("mods/max_raids/assets/bosses/cries")
  check(info == nil, "no cries folder in the mod")
  log(("%d failures"):format(fails))
end

return function(game)
  local dir = os.getenv("SHOT_DIR") or "/tmp/max_raids"
  local logFile = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    print("[driver]", line)
    if logFile then logFile:write(line, "\n"); logFile:flush() end
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  log("DONE")
  if logFile then logFile:close() end
  love.event.quit()
end
