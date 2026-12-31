-- Driver (Black / White): Ultra Space from end to end - a Route 2 den made an Ultra Wormhole,
-- its portal in the field (u01), A on it (u02), the ride (u03, u04), a hole of PROBE_HOLE, its world's
-- card (u05), the game's own wild battle in that world (u06 .. u08), its end and the wormhole spent.
--   PROBE_HOLE   <colour>:<tier>[:<world>[:legend]] (blue:1:water) ; the wormhole is of its colour
--   PROBE_END    lose: the battle lost (the game's own white out)
--   SHOT_DIR
--   POKEPORT_GAME=black POKEPORT_VERSION=black POKEPORT_DRIVER=mods/max_raids/tests/drivers/bw_ultra_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local dir = os.getenv("SHOT_DIR") or "."
  local W = dofile("mods/max_raids/tests/drivers/bw_world.lua")
  local fails = 0
  local function check(ok, what)
    if not ok then fails = fails + 1 end
    log((ok and "ok   " or "FAIL ") .. what)
    return ok
  end
  local function shot(name)
    local done = false
    love.graphics.captureScreenshot(function(data)
      local f = io.open(dir .. "/" .. name .. ".png", "wb")
      if f then f:write(data:encode("png"):getString()); f:close() end
      done = true
    end)
    for _ = 1, 30 do if done then break end U.wait(1) end
  end
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  love.window.setMode(1280, 720, { resizable = true, vsync = 0 })
  U.wait(2)
  local p = W.start(game, { level = 70, place = "Route 2" })
  if os.getenv("PROBE_ONE") == "1" and game.dualScreen then game.dualScreen = false end
  U.wait(30)
  local M = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(M ~= nil and M._test.gen4Ultra ~= nil, "max_raids and Ultra Space's battle are loaded") then return end
  local Dn, R, Us, f = M._test.dens, M.raid, M._test.gen4Ultra, game.field
  Dn.setAwake(true)
  Dn.pending = true
  waitFor(function() return not Dn.pending end, 200)
  U.wait(10)
  local den, id
  for _, r in ipairs(W.routes(game)) do
    if r.place == "Route 2" and r.map == p.map then id = "ZONE_" .. r.n; den = (Dn.list(id) or {})[1] end
  end
  if not check(den ~= nil, "Route 2 has a den") then return end
  local color, tier, world, legend = (os.getenv("PROBE_HOLE") or "blue:1:water"):match("^(%a+):(%d):?([%a_]*):?(%a*)$")
  den.active, den.done, den.stars, den.boss, den.rare, den.ultra = true, nil, nil, nil, nil, color
  local at
  for _, d in ipairs({ { 0, 1, "up" }, { 1, 0, "left" }, { -1, 0, "right" }, { 0, -1, "down" } }) do
    local x, y = den.x + d[1], den.y + d[2]
    if not at and f:walkable(p, x, y) and not f:objectAt(p, x, y) then at = d end
  end
  local home = p.map
  game:place({ map = home, x = den.x + at[1], y = den.y + at[2], dir = at[3] })
  Dn.pending = true
  waitFor(function() return not Dn.pending end, 200)
  U.wait(40)
  local n0 = Dn.portalDraws or 0
  U.wait(10)
  check((Dn.portalDraws or 0) > n0, "the wormhole stands in the field")
  shot("u01_portal")
  U.tap(game, "a")
  if not check(waitFor(function() local r = R.current(); return r and r.phase == "den" end, 120), "A opens its screen") then return end
  local r = R.current()
  check(r.ultra == color and R.Den.ultraReady(r), "its colour, a party that can battle")
  U.wait(130)
  log("rider", tostring(r.rider))
  shot("u02_screen")
  R.denStart()
  if not check(waitFor(function() local q = R.current(); return q and q.phase == "ride" end, 400), "ENTER -> the ride") then return end
  local Ride, Ud = R.Ride, R.Ultra
  local run = Ride.run
  local function steer()
    local q, best = R.current(), nil
    if not (q and q.phase == "ride" and Ride.run) then return end
    for _, th in ipairs(Ride.run.things) do
      if th.live and th.kind == "ring" and th.z > 0 and (not best or th.z < best.z) then best = th end
    end
    q.touchSteer = q.touchSteer or {}
    q.touchSteer.x = best and math.max(-1, math.min(1, (best.x - Ride.run.x) / 1.2)) or 0
    q.touchSteer.y = best and math.max(-1, math.min(1, (best.y - Ride.run.y) / 1.2)) or 0
  end
  local worst = 0
  for i = 1, 420 do
    if run.done then break end
    steer()
    local t0 = love.timer.getTime()
    U.wait(1)
    if i > 60 and i ~= 241 then worst = math.max(worst, love.timer.getTime() - t0) end
    if i == 240 then shot("u03_ride") end
  end
  log(("the ride: %.0f light-years, %d rings, worst frame %.1f ms"):format(run.ly, run.rings, worst * 1000))
  if not run.done then
    run.speed = Ud.HOLE.PULL - 1
    waitFor(function() return run.pull ~= nil or run.done ~= nil end, 60)
    if run.pull then
      run.pull.color, run.pull.tier, run.pull.world = color, tonumber(tier), world ~= "" and world or Ud.WORLDS[color][1]
      if legend == "legend" then run.rng = function() return 0 end end
      U.wait(20)
      shot("u04_pull")
    end
  end
  check(waitFor(function() return run.done ~= nil end, 900), "into the hole")
  if legend == "legend" then
    check(run.done.legend == true, "it holds a legendary")
    run.done.shiny = 100
  end
  waitFor(function() local q = R.current(); return q and q.rideEnd ~= nil end, 300)
  U.wait(60)
  shot("u05_world")
  local b = game.battle
  if not check(waitFor(function() return game.mode == "battle" and b.mode ~= nil end, 900), "the battle begins") then return end
  check(not M.state().active and Us.battle() == b, "the raid's layer is gone, the battle ours")
  check(not b.trainer and b.kind == "wild", "a wild one")
  local foe = b.foe
  log("foe", b:label(foe), foe.id, "Lv", foe.level, "world", tostring(run.done.world), "legend", tostring(run.done.legend))
  if legend == "legend" then check(foe.shiny == true, "shiny, as its hole said") end
  U.wait(70)
  shot("u06_intro")
  local function toChoose(limit)
    for i = 1, limit or 3000 do
      if game.mode ~= "battle" then return false end
      if b.mode == "commands" then return true end
      if i % 8 == 0 and b.mode == "message" then b:press("a") end
      U.wait(1)
    end
    return false
  end
  if not check(toChoose(), "the first command") then return end
  check(Us.worn > 0, "its scenery is our world's: " .. Us.worn)
  U.wait(60)
  shot("u07_battle")
  local _, _, wid, motion = M._test.ultraWorld()
  log("motion", tostring(wid), motion and motion.last.drew)
  if world ~= "" and world ~= "water" and wid then check(motion.last.drew > 0, "the world moves") end
  b.cursor = 1
  b:press("a")
  waitFor(function() return b.mode == "moves" end, 60)
  b.cursor = 1
  b:press("a")
  waitFor(function() return b.effect and (b.effect.kind == "hit" or b.effect.kind == "move") and b.elapsed > 0.4 end, 900)
  shot("u08_move")
  local lose = os.getenv("PROBE_END") == "lose"
  if lose then for i, m in ipairs(p.party) do m.hp = i == 1 and 1 or 0 end end
  local caught = os.getenv("PROBE_END") == "catch"
  for i = 1, 6000 do
    if game.mode ~= "battle" then break end
    if lose then b.hero.hp = math.min(b.hero.hp, 1); foe.hp = foe.maxHp
    elseif caught then foe.hp = math.max(1, foe.hp)
    else foe.hp = math.min(foe.hp, 1) end
    if b.mode == "commands" then
      if caught then b:halt("run") else b.cursor = 1; b:press("a") end
      U.wait(6)
    elseif b.mode == "moves" then b.cursor = lose and 4 or 1; b:press("a") U.wait(6)
    elseif b.mode == "ask" then b:press("b") U.wait(6)
    elseif i % 8 == 0 then b:press("a") end
    U.wait(1)
  end
  check(game.mode ~= "battle", "the battle ends: " .. tostring(b.result))
  waitFor(function() return den.done == true or not Dn.isLive(den) end, 300)
  check(den.done == true or not Dn.isLive(den), "the wormhole is spent")
  for i = 1, 1200 do
    if game.mode == "field" and not game.script then break end
    if i % 15 == 0 then U.tap(game, "a") end
    U.wait(1)
  end
  check(game.mode == "field" and not game.script and Us.battle() == nil, "back in the field")
  U.wait(60)
  if not lose then check(not Dn.pending, "its ash laid") end
  shot("u09_field")
  if lose then check(p.map ~= home and p.party[1].hp > 1, "whited out: healed, elsewhere: " .. tostring(p.map)) end
  log(fails == 0 and "PASS" or ("FAILURES: " .. fails))
end

return function(game)
  local function log(...)
    local t = { "[driver]" }
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    print(table.concat(t, " "))
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("FAIL driver error: " .. tostring(err)) end
  love.event.quit()
end
