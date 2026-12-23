-- Driver: an Ultra Wormhole in the overworld (src/dens.lua's portal). Boots Emerald, makes a Route 101
-- den an Ultra Wormhole of each colour in turn and stands the player beside it (shots u_<colour>, two
-- frames apart so the smoke and the lightning move); A on it opens its screen; a quiet day draws none.
--   SHOT_DIR=<dir> SHOT_W=1280 SHOT_H=720 POKEPORT_GAME=emerald POKEPORT_VERSION=emerald
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/ultra_portal_probe.lua love .

local function body(game, log)
  local U = require("tests.drivers.util")
  require("mods.max_raids.tests.drivers.no_companion")()
  local dir = os.getenv("SHOT_DIR") or "/tmp/max_raids"
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  local fails = 0
  local function check(ok, what)
    if not ok then fails = fails + 1 end
    log((ok and "ok   " or "FAIL ") .. what)
    return ok
  end
  love.window.setMode(tonumber(os.getenv("SHOT_W")) or 1280, tonumber(os.getenv("SHOT_H")) or 720, { resizable = true, highdpi = true, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then
    log("FAIL boot phase not reached; phase:", game.phase)
    return
  end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(60)
  -- (FireRed / LeafGreen open on Oak's speech: on into the field before teleporting)
  for _ = 1, 600 do
    local M0 = require("src.core.game3.map")
    if M0.current and M0.currentDef and M0.currentDef() and next(M0.currentDef()) ~= nil then break end
    U.tap(game, "a")
    U.wait(4)
  end
  do
    local M0 = require("src.core.game3.map")
    log("after boot: phase", tostring(game.phase), "map", tostring(M0.current))
  end
  U.shot(game, dir .. "/d00_boot.png")
  do
    local Field = require("src.core.game3.field")
    local g3 = Field._game or game
    local maps = g3.data and g3.data.maps
    for _, id in ipairs({ "FR_PLAYERS_HOUSE_2F", "FR_ROUTE1", "FR_PALLET_TOWN" }) do
      local d = maps and maps[id]
      local n = 0
      if type(d) == "table" then for _ in pairs(d) do n = n + 1 end end
      log("data.maps", id, type(d), "keys", n, "mt", tostring(d and getmetatable(d) ~= nil), "w", tostring(d and d.width),
        "type", tostring(d and d.mapType))
    end
    local okD, Dataset = pcall(require, "src.core.game3.dataset")
    local dm = okD and Dataset.map and Dataset.map("FR_ROUTE1")
    log("Dataset.map FR_ROUTE1:", type(dm), "w", tostring(dm and dm.width), "type", tostring(dm and dm.mapType))
    local cur = require("src.core.game3.map").currentDef()
    log("current def w", tostring(cur and cur.width), "type", tostring(cur and cur.mapType))
  end
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local Map = require("src.core.game3.map")
  local Player = require("src.core.game3.player")
  local s0 = Runtime.getSession()
  if s0 and #(s0.party or {}) == 0 then
    for _, sp in ipairs({ "TORCHIC", "ZIGZAGOON", "WINGULL", "RALTS", "POOCHYENA" }) do
      Party.giveMon(s0, C:require("species", "SPECIES_" .. sp), 25)
    end
  end
  -- no wild Pokemon and no trainer spotting the player for the run
  local Enc = require("src.core.game3.encounters")
  Enc.onStep = function() return nil end
  local Sight = require("src.core.game3.trainer_sight")
  Sight.checkLineOfSight = function() return nil end
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil and X.dens ~= nil, "max_raids and its dens are loaded") then return end
  local Dn = X.dens
  -- (the region awake for the run: dens appear only after the first badge and the awakening;
  -- awaken_probe plays that)
  local wasAwake = Dn.awake()
  Dn.setAwake(true)
  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  local function goTo(mapId, x, y, facing)
    -- (through the field's own game and mod, as the engine's warps load maps)
    local Field = require("src.core.game3.field")
    local ok, res, why = pcall(Map.load, Field._mod, Field._game or game, mapId, { x = x, y = y, facing = facing or "down" })
    if not ok or (res == nil and why) then log("Map.load", mapId, "failed:", tostring(ok and why or res)); return false end
    local s = Runtime.getSession()
    if s then s.x, s.y, s.facing = x, y, facing or "down" end
    Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
    Player.targetX, Player.targetY = x, y
    Player.facing = facing or "down"
    U.wait(20)
    U.shot(game, dir .. "/at_" .. mapId .. ".png")
    log("  sent to", mapId, x, y)
    return true
  end

  local mapId = os.getenv("PROBE_ROUTE") or "EM_ROUTE101"
  check(goTo(mapId, 8, 8), "on " .. mapId)
  waitFor(function() return Dn.forMap(mapId) ~= nil end, 120)
  local list = Dn.forMap(mapId)
  if not check(list and list[1], mapId .. " has a den") then return end
  local den = list[1]
  local saved = { active = den.active, done = den.done, stars = den.stars, boss = den.boss, rare = den.rare, ultra = den.ultra }
  for _, color in ipairs({ "white", "yellow", "green", "blue", "red" }) do
    den.active, den.done, den.stars, den.boss, den.rare, den.ultra = true, nil, nil, nil, nil, color
    goTo(mapId, den.x - 2, den.y + 1, "right")
    Dn.ensure()
    local before = Dn.portalDraws or 0
    U.wait(30)
    check((Dn.portalDraws or 0) > before, color .. ": the wormhole is drawn")
    shot("u_" .. color)
    U.wait(9)
    shot("u_" .. color .. "_b")
  end
  -- A on it: the Ultra Wormhole's screen (the warp ride's own: ultra_ride_probe)
  goTo(mapId, den.x, den.y + 1, "up")
  U.wait(20)
  U.tap(game, "a")
  U.wait(40)
  local R = X.raid
  local r = R and R.current and R.current()
  check(r ~= nil and r.phase == "den" and r.ultra == "red", "A opens the wormhole's screen")
  shot("u_talk")
  if R and R.active() then R.close() end
  U.wait(20)
  -- a quiet day: no wormhole drawn
  den.active, den.ultra = false, nil
  Dn.ensure()
  U.wait(10)
  local before = Dn.portalDraws or 0
  U.wait(20)
  check((Dn.portalDraws or 0) == before, "a quiet den draws no wormhole")
  for k, v in pairs(saved) do den[k] = v end
  Dn.ensure()
  Dn.setAwake(wasAwake)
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
