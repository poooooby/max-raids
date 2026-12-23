-- Driver: the dens and wormholes under another mod's field renderer (SuperVoxel69, Papermon, or
-- none). Boots, makes a route's den a red den, a purple den, then a white and a green wormhole,
-- stands the player in front of it, waits for the renderer's world, and shoots each (f_<case>,
-- and f_<case>_b a few frames on). Logs the world pipeline, its level, SuperVoxel69's loading and
-- capture, and how many times the beam / portal was drawn.
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald PROBE_ROUTE=EM_ROUTE101
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/field_render_probe.lua love .
-- PROBE_CASES=red,purple,white,green,spent (the default); PROBE_DX / PROBE_DY where the player stands
-- from the den (-2, 2). PROBE_HOUR=23: Papermon told the hour (its exports.timeOfDay); under Papermon
-- each case is also shot with the renderers not lit (f_<case>_unlit), to compare.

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
  love.window.setMode(tonumber(os.getenv("SHOT_W")) or 1280, tonumber(os.getenv("SHOT_H")) or 720,
    { resizable = true, highdpi = true, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then
    log("FAIL boot phase not reached; phase:", game.phase)
    return
  end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(60)
  for _ = 1, 600 do
    local M0 = require("src.core.game3.map")
    if M0.current and M0.currentDef and M0.currentDef() and next(M0.currentDef()) ~= nil then break end
    U.tap(game, "a")
    U.wait(4)
  end
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local version = os.getenv("POKEPORT_VERSION") or "emerald"
  local C = require("src.core.game3.constants").of(version)
  local Map = require("src.core.game3.map")
  local Player = require("src.core.game3.player")
  local s0 = Runtime.getSession()
  if s0 and #(s0.party or {}) == 0 then
    for _, sp in ipairs({ "TORCHIC", "ZIGZAGOON", "WINGULL", "RALTS" }) do
      pcall(Party.giveMon, s0, C:require("species", "SPECIES_" .. sp), 25)
    end
  end
  local Enc = require("src.core.game3.encounters")
  Enc.onStep = function() return nil end
  local Sight = require("src.core.game3.trainer_sight")
  Sight.checkLineOfSight = function() return nil end
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil and X.dens ~= nil, "max_raids and its dens are loaded") then return end
  local Dn = X.dens
  local wasAwake = Dn.awake()
  Dn.setAwake(true)

  -- the renderers
  local okP, Pipelines = pcall(require, "src.render.Pipelines")
  if not okP then Pipelines = nil end
  local function modExports(id)
    local ex = game.mods and game.mods.exports
    return ex and ex[id] or nil
  end
  local SV = modExports("supervoxel69")
  local PM = modExports("papermon")
  local function state()
    local wp = Pipelines and Pipelines.worldPipeline and Pipelines.worldPipeline()
    local owner = Pipelines and Pipelines.fieldOwner and Pipelines.fieldOwner()
    local lv = wp and Pipelines.level and Pipelines.level(wp)
    local loading = SV and SV.isLoading and SV.isLoading()
    return wp, owner, lv, loading
  end
  local hour = tonumber(os.getenv("PROBE_HOUR"))
  local tod = PM and PM.timeOfDay
  if hour and tod and tod.register then
    log("Papermon told the hour:", tostring(tod.register("max_raids_probe", function() return hour end, 1000)))
  end
  local wp, owner, lv = state()
  log("renderers: supervoxel69", SV and "loaded" or "absent", "papermon", PM and "loaded" or "absent",
    "| world pipeline", tostring(wp), "level", tostring(lv), "field owner", tostring(owner))

  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  local function goTo(mapId, x, y, facing)
    local Field = require("src.core.game3.field")
    local ok, res, why = pcall(Map.load, Field._mod, Field._game or game, mapId, { x = x, y = y, facing = facing or "down" })
    if not ok or (res == nil and why) then log("Map.load", mapId, "failed:", tostring(ok and why or res)); return false end
    local s = Runtime.getSession()
    if s then s.x, s.y, s.facing = x, y, facing or "down" end
    Player.cellX, Player.cellY, Player.px, Player.py = x, y, x * 16, y * 16
    Player.targetX, Player.targetY = x, y
    Player.facing = facing or "down"
    U.wait(20)
    return true
  end
  local defaultRoute = ({ firered = "FR_ROUTE_1", leafgreen = "FR_ROUTE_1", ruby = "RU_ROUTE101", sapphire = "RU_ROUTE101" })[version]
    or "EM_ROUTE101"
  local mapId = os.getenv("PROBE_ROUTE") or defaultRoute
  -- the world ready: SuperVoxel69 done loading, then a moment for its meshes
  local function settle()
    local t0 = love.timer.getTime()
    -- (SuperVoxel69 builds its whole-game cache first - minutes after an update -, the field in 2D
    -- meanwhile; stepped here, as a driver's Game:update goes past the core.update hook)
    local full = SV and SV.lib and SV.lib.full
    -- (PROBE_SV_MAPS: the maps to cache, the route by default - a whole game's takes minutes; the
    -- cache's folder is SuperVoxel69's own, so back it up and put it back after a run)
    if full and full.target and not full.ready then
      local ok, err = pcall(full.target, os.getenv("PROBE_SV_MAPS") or mapId, "", true)
      log("  SuperVoxel69's cache narrowed to", os.getenv("PROBE_SV_MAPS") or mapId, ok and "" or tostring(err))
    end
    if full then
      local lastLog = 0
      waitFor(function()
        local now = love.timer.getTime()
        if now - lastLog > 10 then
          lastLog = now
          log(("  SuperVoxel69's cache: %s/%s%s"):format(tostring(full.done), tostring(full.total),
            full.error and (" error " .. tostring(full.error)) or ""))
        end
        -- (a driver steps Game:update itself, past the core.update hook that steps the cache)
        if full.step then pcall(full.step, game) end
        return full.ready == true or full.error ~= nil
      end, 60 * 60 * 15)
      log("  SuperVoxel69's cache ready:", tostring(full.ready))
    end
    local ready = waitFor(function()
      local l = SV and SV.isLoading and SV.isLoading()
      return not l
    end, 1800)
    U.wait(90)
    log(("  settled in %.1f s (%s)"):format(love.timer.getTime() - t0, ready and "ready" or "still loading"))
  end

  check(goTo(mapId, 8, 8), "on " .. mapId)
  waitFor(function() return Dn.forMap(mapId) ~= nil end, 120)
  local list = Dn.forMap(mapId)
  if not check(list and list[1], mapId .. " has a den") then return end
  local den = list[1]
  log("the den at", den.x, den.y)
  local saved = { active = den.active, done = den.done, stars = den.stars, boss = den.boss, rare = den.rare, ultra = den.ultra }
  -- (the map's other dens quiet for the run, so what is drawn is this one's)
  local others = {}
  for k = 2, #list do
    others[k] = list[k].active
    list[k].active = false
  end
  local dx, dy = tonumber(os.getenv("PROBE_DX")) or -2, tonumber(os.getenv("PROBE_DY")) or 2
  local cases = {}
  for c in (os.getenv("PROBE_CASES") or "red,purple,white,green,spent"):gmatch("[^,]+") do cases[#cases + 1] = c end
  local first = true
  for _, case in ipairs(cases) do
    den.active, den.done = true, nil
    if case == "spent" then
      den.ultra, den.rare, den.stars, den.boss, den.done = nil, nil, 3, "DYNA:LUDICOLO:3", true
    elseif case == "red" or case == "purple" then
      den.ultra, den.rare, den.stars = nil, case == "purple", 3
      den.boss = case == "purple" and "CHARIZARD_2" or "DYNA:LUDICOLO:3"
    else
      den.ultra, den.rare, den.stars, den.boss = case, nil, nil, nil
    end
    goTo(mapId, den.x + dx, den.y + dy, "up")
    Dn.ensure()
    if first then settle(); first = false else U.wait(60) end
    local b0, p0, c0, s0 = Dn.beamDraws or 0, Dn.portalDraws or 0, Dn.beamCards or 0, Dn.pitDraws or 0
    U.wait(30)
    local beams, portals = (Dn.beamDraws or 0) - b0, (Dn.portalDraws or 0) - p0
    local wp2, _, lv2, loading = state()
    log(("  %s: beam drawn %d times (%d as SuperVoxel69 cards), portal %d, den sprite as an actor %d in 30 frames | pipeline %s level %s loading %s"):format(
      case, beams, (Dn.beamCards or 0) - c0, portals, (Dn.pitDraws or 0) - s0, tostring(wp2), tostring(lv2), tostring(loading)))
    if case == "spent" then check(beams == 0 and portals == 0, "spent: no beam or wormhole")
    elseif den.ultra then check(portals > 0, case .. ": the wormhole is drawn")
    else check(beams > 0, case .. ": the beam is drawn") end
    if PM then check((Dn.pitDraws or 0) > s0, case .. ": the den's sprite is drawn under Papermon") end
    shot("f_" .. case)
    U.wait(8)
    shot("f_" .. case .. "_b")
    if PM and case ~= "spent" then
      Dn.PAPER.LIT = false
      U.wait(3)
      shot("f_" .. case .. "_unlit")
      Dn.PAPER.LIT = true
    end
  end
  for k, v in pairs(saved) do den[k] = v end
  for k, v in pairs(others) do list[k].active = v end
  Dn.ensure()
  Dn.setAwake(wasAwake)
  if hour and tod and tod.unregister then tod.unregister("max_raids_probe") end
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
