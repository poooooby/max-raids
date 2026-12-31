-- Driver (HeartGold / SoulSilver): Ultra Space from end to end - a Route 29 den made an Ultra Wormhole,
-- its portal in the field (u01), A on it (u02), the ride (u03, u04), a hole of PROBE_HOLE, its world's
-- card (u05), the game's own wild battle in that world (u06 .. u08), its end and the wormhole spent.
--   PROBE_HOLE   <colour>:<tier>[:<world>[:legend]] (blue:1:water) ; the wormhole is of its colour
--   PROBE_END    lose: the battle lost (the game's own white out)
--   SHOT_DIR
--   POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold POKEPORT_DRIVER=mods/max_raids/tests/drivers/hg_ultra_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local dir = os.getenv("SHOT_DIR") or "."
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
  local p = require("src.core.game4.Profile").new(0, "ETHAN")
  p.map, p.x, p.z, p.dir = 33, 661, 403, "left"
  p.starter, p.level, p.delivered, p.eggReturned = 155, 5, true, true
  game.strict, game.title, game.player, game.speedOverride = true, nil, p, 1
  local Roster = require("src.core.game4.battle.Roster")
  p.party = {}
  for i, species in ipairs({ 157, 143 }) do
    Roster.catch(p, Roster.mon(game.cart, { species = species, level = 70, pid = 1000003 * i, ivs = { 25, 25, 25, 25, 25, 25 } }), 4)
  end
  p.badges = 8
  game:applyOptions()
  game:place()
  game.fade, game.areaTimer = nil, 0
  require("src.core.game4.field.Events").sight = function() end
  U.wait(30)
  local M = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(M ~= nil and M._test.gen4Ultra ~= nil, "max_raids and Ultra Space's battle are loaded") then return end
  local Dn, R, Us, W = M._test.dens, M.raid, M._test.gen4Ultra, game.world
  Dn.setAwake(true)
  Dn.pending = true
  waitFor(function() return not Dn.pending end, 200)
  U.wait(10)
  local den = (Dn.list("ROUTE_29") or {})[1]
  if not check(den ~= nil, "Route 29 has a den") then return end
  local color, tier, world, legend = (os.getenv("PROBE_HOLE") or "blue:1:water"):match("^(%a+):(%d):?([%a_]*):?(%a*)$")
  den.active, den.done, den.stars, den.boss, den.rare, den.ultra = true, nil, nil, nil, nil, color
  local at
  for _, d in ipairs({ { 0, 1, "up" }, { 1, 0, "left" }, { -1, 0, "right" }, { 0, -1, "down" } }) do
    if not at and W:canStand(33, den.x + d[1], den.y + d[2]) then at = d end
  end
  local function put(x, z, dirn)
    p.map, p.x, p.z, p.dir = 33, x, z, dirn
    game:place()
    game.fade, game.areaTimer = nil, 0
    Dn.pending = true
    waitFor(function() return not Dn.pending end, 200)
    U.wait(40)
  end
  put(den.x + at[1], den.y + at[2], at[3])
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
  if not check(waitFor(function() return game.battle ~= nil end, 900), "the battle begins") then return end
  local b = game.battle
  local wantWorld = run.done.world
  check(not M.state().active and Us.battle() == b, "the raid's layer is gone, the battle ours")
  check(not b.trainer and not b.transition, "a wild one, straight in")
  log("foe", b.foe.name, b.foe.species, "Lv", b.foe.level, "world", tostring(wantWorld), "legend", tostring(run.done.legend))
  check(M.gen4 == nil or b.foe.species <= 493 or require("src.core.game4.Species").added(b.foe.species), "a Pokemon of this game")
  if legend == "legend" then
    check(require("src.core.game4.battle.Shiny").of(p, b.foe) and true or false, "shiny, as its hole said")
  end
  U.wait(50)
  shot("u06_intro")
  local function toChoose(limit)
    for i = 1, limit or 3000 do
      if game.battle ~= b then return false end
      if b.phase == "choose" and not b.anim and not b.panel then return true end
      if i % 8 == 0 and b.phase ~= "choose" and not b.anim then b:keypressed("z") end
      U.wait(1)
    end
    return false
  end
  if not check(toChoose(), "the first command") then return end
  check(b.ui and b.ui.field and b.ui.field.maxRaids == true, "its scenery is our world's")
  U.wait(60)
  shot("u07_battle")
  local _, _, id, motion = M._test.ultraWorld()
  log("motion", tostring(id), motion and motion.last.drew)
  if world ~= "" and world ~= "water" and id then check(motion.last.drew > 0, "the world moves") end
  -- a move's pictures over the world
  for _ = 1, 12 do
    if b.menu == "moves" then break end
    b:keypressed("z")
    U.wait(6)
  end
  b.foe.hp = math.max(b.foe.hp, 1)
  b.cursor = 1
  b:keypressed("z")
  waitFor(function() return b.anim and b.anim.kind == "move" and b.anim.frame > 12 end, 900)
  shot("u08_move")
  -- won, or lost (PROBE_END=lose)
  local lose = os.getenv("PROBE_END") == "lose"
  local foeHp, heals = b.foe.hp, nil
  local function sway()
    if lose then
      for _, m in ipairs(p.party) do if m.hp > 1 then m.hp = 1 end end
      if b.ally and b.ally.hp > 0 then b.ally.hp = 1 end
      b.foe.hp = foeHp
    else b.foe.hp = 1 end
  end
  sway()
  if lose then
    -- (no one left to send in, and the foe moving first)
    for i = 2, 6 do if p.party[i] then p.party[i].hp = 0 end end
    b.foe.speed = 999
  end
  local over = false
  for i = 1, 6000 do
    if game.battle ~= b then over = true break end
    if b.phase == "choose" and not b.anim then
      sway()
      if b.panel then b:keypressed("x") else b:keypressed("z") end
      U.wait(6)
    elseif i % 8 == 0 and not b.anim then b:keypressed("z") end
    U.wait(1)
  end
  check(over, "the battle ends")
  check(den.done == true or not Dn.isLive(den), "the wormhole is spent")
  -- (a loss: its words read through)
  for _ = 1, 60 do
    if waitFor(function() return game:roaming() end, 15) then break end
    if lose then U.tap(game, "a") end
  end
  check(game:roaming() and true or false, "back in the field")
  U.wait(60)
  -- (a step or two off the den, which the player's cap hides)
  if not lose then
    check(not Dn.pending, "its ash laid")
    local away = at[3] == "up" and "down" or at[3] == "left" and "right" or at[3] == "right" and "left" or "up"
    for _ = 1, 3 do U.tap(game, away) U.wait(20) end
  end
  shot("u09_field")
  if lose then
    log("after the loss: map", p.map, "party hp", p.party[1].hp, p.party[2].hp)
    check(p.map ~= 33 and p.party[1].hp > 1, "whited out: healed, elsewhere")
  end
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
