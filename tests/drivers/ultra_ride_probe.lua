-- Driver: Ultra Space's warp ride end to end. Boots Emerald, makes a Route 101 den an Ultra Wormhole,
-- presses A on it (the wormhole's screen: r01, the rider switched r02), ENTER (the ride: r03..r06,
-- steered for the rings by a bot through the touch steering), then slows it until a hole pulls it in
-- (r07 the pull, r08 the flash, r09 the world's name) and checks the battle that follows: the game's
-- own wild battle, one on one, on the world's terrain - an Ultra Beast's painted, else in the hole's
-- colour - (r10 its intro, r11 its commands), a Pokemon of that world; then ends it and checks the
-- wormhole spent. ultra_worlds_probe shoots each of the seven painted worlds.
--   SHOT_DIR=<dir> SHOT_W=1280 SHOT_H=720 POKEPORT_GAME=emerald POKEPORT_VERSION=emerald
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/ultra_ride_probe.lua love .
--   PROBE_COLOR   the wormhole's colour (blue)
--   PROBE_RIDER   solgaleo | lunala (the version's)
--   PROBE_HOLE    the pulling hole made <colour>:<tier>[:<world>] (as rolled)
--   PROBE_RIDE_S  seconds ridden before it is slowed (12)
--   PROBE_SCENE   0: WoobleView's Battle Scene off for the run (the terrain sheet drawn), put back after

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
  for _ = 1, 600 do
    local M0 = require("src.core.game3.map")
    if M0.current and M0.currentDef and M0.currentDef() and next(M0.currentDef()) ~= nil then break end
    U.tap(game, "a")
    U.wait(4)
  end
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local Map = require("src.core.game3.map")
  local Player = require("src.core.game3.player")
  local s0 = Runtime.getSession()
  if s0 and #(s0.party or {}) == 0 then
    for _, sp in ipairs({ "BLAZIKEN", "SWAMPERT", "SCEPTILE", "GARDEVOIR" }) do
      Party.giveMon(s0, C:require("species", "SPECIES_" .. sp), 60)
    end
  end
  local Enc = require("src.core.game3.encounters")
  Enc.onStep = function() return nil end
  local Sight = require("src.core.game3.trainer_sight")
  Sight.checkLineOfSight = function() return nil end
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil and X.dens ~= nil and X.raid ~= nil, "max_raids, its dens and its raid are loaded") then return end
  local Dn, R = X.dens, X.raid
  if not check(R.Ride ~= nil and R.Ultra ~= nil, "the warp ride is built") then return end
  local wasAwake = Dn.awake()
  Dn.setAwake(true)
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

  -- (the heap's rise a frame over n frames, frames where it fell left out)
  local function heapRise(what, n)
    local rise, rises, lastK = 0, 0, collectgarbage("count")
    for _ = 1, n do
      U.wait(1)
      local k = collectgarbage("count")
      if k > lastK then rise, rises = rise + k - lastK, rises + 1 end
      lastK = k
    end
    log(("heap on %s: %.1f KB a frame"):format(what, rises > 0 and rise / rises or 0))
  end
  local mapId = os.getenv("PROBE_ROUTE") or ({ firered = "FR_ROUTE_1", leafgreen = "FR_ROUTE_1", ruby = "RU_ROUTE101",
    sapphire = "RU_ROUTE101" })[os.getenv("POKEPORT_VERSION") or ""] or "EM_ROUTE101"
  check(goTo(mapId, 8, 8), "on " .. mapId)
  heapRise("the field", 60)
  waitFor(function() return Dn.forMap(mapId) ~= nil end, 120)
  local list = Dn.forMap(mapId)
  if not check(list and list[1], mapId .. " has a den") then return end
  local den = list[1]
  local saved = { active = den.active, done = den.done, stars = den.stars, boss = den.boss, rare = den.rare, ultra = den.ultra }
  local color = os.getenv("PROBE_COLOR") or "blue"
  den.active, den.done, den.stars, den.boss, den.rare, den.ultra = true, nil, nil, nil, nil, color
  goTo(mapId, den.x, den.y + 1, "up")
  Dn.ensure()
  U.wait(20)

  -- A: the wormhole's screen
  U.tap(game, "a")
  waitFor(function() local r = R.current(); return r and r.phase == "den" end, 120)
  local r = R.current()
  if not check(r and r.ultra == color, "A opens the " .. color .. " wormhole's screen") then return end
  check(r.cursor == 5 and #(r.slots or {}) == 0, "no team to pick, ENTER chosen")
  check(R.Den.ultraReady(r), "the party can battle")
  U.wait(12)
  shot("r01a_entering")
  -- (the screen's frames timed: the riders are made for its preview while it is up)
  local worst, slow, last = 0, 0, love.timer.getTime()
  for _ = 1, 108 do
    U.wait(1)
    local now = love.timer.getTime()
    local ms = (now - last) * 1000
    last = now
    worst = math.max(worst, ms)
    if ms > 33 then slow = slow + 1 end
  end
  log(("the screen: worst frame %.1f ms, %d over 33 ms"):format(worst, slow))
  heapRise("the wormhole's screen", 60)
  shot("r01_screen")
  -- (PROBE_PREVIEW_TUNE=1: Lunala's preview at its view and either end of its swing, then out)
  if os.getenv("PROBE_PREVIEW_TUNE") == "1" then
    r.rider = "lunala"
    local PV = R.Ride.PREVIEW
    local keep = PV.lunala
    local tries = {
      keep,
      { up = keep.up, yaw = keep.yaw + keep.swing, size = keep.size, dist = keep.dist, anim = keep.anim, at = keep.at },
      { up = keep.up, yaw = keep.yaw - keep.swing, size = keep.size, dist = keep.dist, anim = keep.anim, at = keep.at },
    }
    for i, v in ipairs(tries) do
      PV.lunala = v
      U.wait(40)
      shot("t" .. i .. "_lunala")
    end
    PV.lunala = keep
    R.close()
    return
  end
  check(R.Ride and R.Ride.ridersMade and R.Ride.ridersMade(), "the riders are made for the screen's preview")
  local first = r.rider
  r.cursor = 7
  R.switchRider()
  check(r.rider ~= first, "the rider switches (" .. tostring(first) .. " -> " .. tostring(r.rider) .. ")")
  U.wait(30)
  shot("r02_rider")
  r.cursor = 5
  r.rider = os.getenv("PROBE_RIDER") or first

  -- ENTER: the black, the ride made, the ride
  check(R.denStart(), "ENTER starts")
  if not check(waitFor(function() local q = R.current(); return q and q.phase == "ride" end, 300), "into the ride") then return end
  local Ride, Ud = R.Ride, R.Ultra
  local run = Ride.run
  check(run ~= nil, "a run")
  U.wait(30)
  shot("r03_launch")
  -- the bot: toward the nearest ring ahead, around a hole, through the touch steering
  local function steer()
    local q = R.current()
    if not (q and q.phase == "ride" and Ride.run) then return end
    local rn = Ride.run
    local best
    for _, th in ipairs(rn.things) do
      if th.live and th.kind == "ring" and th.z > 0 and (not best or th.z < best.z) then best = th end
    end
    local tx, ty = 0, 0
    if best then tx, ty = best.x, best.y end
    for _, th in ipairs(rn.things) do
      if th.live and th.kind == "hole" and th.z > 0 and th.z < 30 then
        local hx, hy = tx - th.x, ty - th.y
        local hd = math.sqrt(hx * hx + hy * hy)
        if hd < th.r + 1.2 then
          if hd < 0.01 then hx, hy, hd = 1, 0, 1 end
          tx, ty = th.x + hx / hd * (th.r + 1.4), th.y + hy / hd * (th.r + 1.4)
        end
      end
    end
    local dx, dy = tx - rn.x, ty - rn.y
    q.touchSteer = q.touchSteer or {}
    q.touchSteer.x = math.max(-1, math.min(1, dx / 1.2))
    q.touchSteer.y = math.max(-1, math.min(1, dy / 1.2))
  end
  -- (the garbage a frame makes, the collector held for a second; the draw and update timed)
  do
    collectgarbage("stop")
    local k0 = collectgarbage("count")
    local tu, td = 0, 0
    for _ = 1, 60 do
      steer()
      local a = love.timer.getTime()
      Ride.update(1 / 60, 0, 0)
      local b = love.timer.getTime()
      Ride.draw(love.graphics, love.graphics.getWidth(), love.graphics.getHeight())
      td = td + love.timer.getTime() - b
      tu = tu + b - a
      U.wait(1)
    end
    local kb = (collectgarbage("count") - k0) / 60
    collectgarbage("restart")
    log(("a ride frame: %.2f KB of garbage (with the game's), update %.2f ms, draw %.2f ms"):format(kb, tu / 60 * 1000, td / 60 * 1000))
    -- (the ride's own: update and draw back to back, the collector held between)
    local gu, gd = 0, 0
    for _ = 1, 30 do
      steer()
      collectgarbage("stop")
      local c0 = collectgarbage("count")
      Ride.update(1 / 60, 0, 0)
      local c1 = collectgarbage("count")
      Ride.draw(love.graphics, love.graphics.getWidth(), love.graphics.getHeight())
      local c2 = collectgarbage("count")
      collectgarbage("restart")
      gu, gd = gu + c1 - c0, gd + c2 - c1
      U.wait(1)
    end
    log(("the ride's own garbage a frame: update %.3f KB, draw %.3f KB"):format(gu / 30, gd / 30))
    -- (the raid's whole update and draw around it)
    local ru, rd = 0, 0
    for _ = 1, 30 do
      steer()
      collectgarbage("stop")
      local c0 = collectgarbage("count")
      R.update(1 / 60)
      local c1 = collectgarbage("count")
      R.draw(love.graphics, love.graphics.getWidth(), love.graphics.getHeight())
      local c2 = collectgarbage("count")
      collectgarbage("restart")
      ru, rd = ru + c1 - c0, rd + c2 - c1
      U.wait(1)
    end
    log(("the raid's garbage a frame in the ride: update %.3f KB, draw %.3f KB"):format(ru / 30, rd / 30))
  end
  local rideS = tonumber(os.getenv("PROBE_RIDE_S")) or 12
  local frames = 0
  local shots = { [180] = "r04_ride", [420] = "r05_ride", [600] = "r06_ride" }
  local slow, ft0 = 0, love.timer.getTime()
  local worst = 0
  local rise, rises, lastK = 0, 0, collectgarbage("count")
  while frames < rideS * 60 and not Ride.run.done do
    steer()
    local t0 = love.timer.getTime()
    U.wait(1)
    local dtf = love.timer.getTime() - t0
    -- (the heap's rise a frame, frames where it fell - a collection's step - left out)
    local k = collectgarbage("count")
    if k > lastK then rise, rises = rise + k - lastK, rises + 1 end
    lastK = k
    -- (the frame after a shot holds its save: not counted)
    if not shots[frames] then
      worst = math.max(worst, dtf)
      if dtf > 1 / 30 then slow = slow + 1; log(("  slow frame %d: %.1f ms"):format(frames, dtf * 1000)) end
    end
    frames = frames + 1
    if shots[frames] then shot(shots[frames]) end
  end
  -- (where the heap grows in a ride frame: a count hook charging each rise to the line running)
  if os.getenv("PROBE_ALLOC") == "1" then
    local by, last = {}, collectgarbage("count")
    collectgarbage("stop")
    local G3 = require("src.core.Game3")
    local stepGC = G3.stepGC
    local want = true
    local hook_
    G3.stepGC = function()
      -- (on the main thread: the hook set or cleared there)
      if want then debug.sethook(hook_, "", 200) else debug.sethook() end
    end
    local function hook()
      local k = collectgarbage("count")
      local d = k - last
      if d > 0 then
        local info = debug.getinfo(2, "Sl")
        local key = info and (tostring(info.short_src) .. ":" .. tostring(info.currentline)) or "?"
        by[key] = (by[key] or 0) + d
      end
      last = collectgarbage("count")
    end
    hook_ = hook
    for _ = 1, 30 do steer(); U.wait(1) end
    want = false
    U.wait(1)
    G3.stepGC = stepGC
    collectgarbage("restart")
    local list = {}
    for k, v in pairs(by) do list[#list + 1] = { k, v } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(25, #list) do log(("  alloc %8.1f KB a frame  %s"):format(list[i][2] / 30, list[i][1])) end
  end
  log(("the heap rose %.1f KB a frame (%d frames rising), %.0f MB now"):format(rises > 0 and rise / rises or 0, rises,
    collectgarbage("count") / 1024))
  log(("ridden %d frames: %.0f light-years, %.0f m/s, %d rings, %d orbs, worst frame %.1f ms, %d over 33 ms"):format(frames,
    run.ly, run.speed, run.rings, run.orbs, worst * 1000, slow))
  check(run.rings > 0, "the bot took rings")
  check(run.m > 100, "the ride went on")
  local rx, ry = Ride.riderAt()
  check(rx > 0 and ry > 0, "the rider is drawn")
  -- slowed: a hole pulls it in
  if not run.done then
    run.speed = Ud.HOLE.PULL - 1
    waitFor(function() return run.pull ~= nil or run.done ~= nil end, 60)
    check(run.pull ~= nil or run.done ~= nil, "slow, a hole pulls the rider in")
    local want = os.getenv("PROBE_HOLE")
    if want and run.pull then
      local c, tier, world = want:match("^(%a+):(%d):?([%a_]*)$")
      if c then
        run.pull.color, run.pull.tier = c, tonumber(tier)
        run.pull.world = (world ~= "" and world) or Ud.WORLDS[c][1]
        run.pull.r = Ud.HOLE.R + Ud.HOLE.RK * (run.pull.tier - 1)
      end
    end
    U.wait(20)
    shot("r07_pull")
  end
  check(waitFor(function() return run.done ~= nil end, 600), "into the hole")
  local done = run.done
  log("the hole:", tostring(done and done.color), "tier", tostring(done and done.tier), tostring(done and done.world),
    ("%.0f ly, shiny %.2f%%"):format(done and done.ly or 0, done and done.shiny or 0))
  U.wait(30)
  shot("r08_flash")
  waitFor(function() local q = R.current(); return q and q.rideEnd ~= nil end, 200)
  U.wait(20)
  shot("r09a_world")
  U.wait(70)
  shot("r09_world")
  -- the battle at the end: the game's own, one on one
  local wv = game.mods.exports and game.mods.exports["gen3-hd-sprites"]
  local sceneWas = wv and wv.sceneEnabled and wv.sceneEnabled()
  if wv and wv.setScene and os.getenv("PROBE_SCENE") == "0" then wv.setScene(false) end
  local Battle = require("src.core.game3.battle")
  local BattleBridge = require("src.core.game3.battle_bridge")
  local Pokemon = require("src.core.game3.pokemon")
  local foe = R.current() and R.current().ultraFoe
  if not check(waitFor(function() return Battle.isActive() end, 900), "the battle begins") then return end
  check(not R.active(), "the wormhole's screen is closed")
  local st = Battle.getState()
  local enemy = st and (st.enemy or (st.enemies and st.enemies[1]))
  local es = enemy and (enemy.species or (enemy.mon and enemy.mon.species))
  log("the foe:", tostring(es), "Lv", tostring(enemy and (enemy.level or (enemy.mon and enemy.mon.level))),
    "wild", tostring(st and st.wild), "double", tostring(st and st.isDouble))
  local UW, ukey, uworld = X._test.ultraWorld()
  local painted = UW.painted(done.world)
  check(ukey == "max_raids_ultra_" .. tostring(painted and done.world or done.color), "the battle's terrain is the world's (" .. tostring(ukey) .. ")")
  check(uworld == (painted and done.world or nil), "the world's motion (" .. tostring(uworld) .. ")")
  local BattleBg = require("src.core.game3.battle.bg")
  check(BattleBg.sheetKey(1) == ukey, "the background asks for it")
  local Chrome = require("src.ui.game3.battle_chrome")
  local ent = rawget(Chrome._terrains, ukey)
  check(ent and ent.bgImage and ent.enemyPlat and ent.playerPlat and ent.postDexImage, "its sheet is whole")
  check(Chrome.entry(ukey) ~= nil, "the intro's entry background is there")
  local ids = Ud.BOSSES[done.world] or {}
  local name = es and Pokemon.keyName and Pokemon.keyName(es) or "?"
  local found = false
  for _, id in ipairs(ids) do if id == name or (id:match("^(.-)_") == name) then found = true end end
  check(found or done.legend, "a Pokemon of " .. tostring(done.world) .. " (" .. tostring(name) .. ")")
  U.wait(30)
  shot("r10_battle_intro")
  if wv and wv.sceneEnabled and wv.sceneEnabled() and wv.features and wv.features.battleWorld then
    check(waitFor(function() return wv.battleWorldShown() == ukey end, 300), "WoobleView's 3D scene draws our world (" .. tostring(wv.battleWorldShown()) .. ")")
  else
    log("WoobleView's scene off (or no battleWorld): the terrain sheet drawn")
  end
  waitFor(function() return Battle._phase == "command" end, 1500)
  U.wait(30)
  shot("r11_battle")
  BattleBridge.finishPending("run")
  check(waitFor(function() return not Battle.isActive() end, 900), "the battle ends")
  U.wait(60)
  shot("r12_after")
  local _, ukey2 = X._test.ultraWorld()
  check(ukey2 == nil, "the terrain let go")
  check(den.done == true, "the wormhole is spent")
  if wv and wv.setScene and sceneWas ~= nil then wv.setScene(sceneWas) end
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
