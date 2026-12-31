-- Driver (Black / White): the dens on Unova's routes - none before the first badge, the awakening's shake
-- and words with it, then each route's dens, none in a town, the sprite and beam (shots), A on a den ->
-- its screen, the boxes and the party on it -> START -> the raid, a finished den spent, and our drawing
-- out of the engine at the session's end.
--   PROBE_ROUTES (places, comma separated) ; SHOT_DIR
--   POKEPORT_GAME=black POKEPORT_VERSION=black POKEPORT_DRIVER=mods/max_raids/tests/drivers/bw_dens_probe.lua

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
    log("shot", name, done and "ok" or "MISSING")
  end
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  love.window.setMode(tonumber(os.getenv("SHOT_W")) or 1280, tonumber(os.getenv("SHOT_H")) or 720, { resizable = true, vsync = 0 })
  U.wait(2)
  local W = require("mods.max_raids.tests.drivers.bw_world")
  local p = W.start(game, {})
  -- (the party filled, four in the PC)
  local Storage, data = require("src.core.game5.Storage"), game.battle.data
  for i, species in ipairs({ 25, 6, 16, 175, 131, 249 }) do Storage.receive(p, data:mon(species, 20 + i, nil, nil, 2000003 * i)) end
  U.wait(30)
  shot("h00_field")
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil, "max_raids is loaded") then return end
  local Dn, R = X._test.dens, X.raid
  -- nothing walks into the run: no wild Pokemon
  require("src.core.game5.field.Wild").step = function() end
  local function extras(map) return game.field.extras and game.field.extras[map] or {} end
  local function put(map, x, y, dir) game:place({ map = map, x = x, y = y, dir = dir or "up" }) end
  local function press(key)
    U.tap(game, key); U.wait(4)
  end
  local function listOf(map) return Dn.list("ZONE_" .. map:match("%d+")) or {} end
  local function canStand(map, x, y)
    local at = { map = map, x = x, y = y, dir = "down" }
    return game.field:walkable(at, x, y) and not game.field:objectAt(at, x, y)
  end
  -- before the first badge
  Dn.setAwake(false)
  p.badges = {}
  Dn.pending = true
  U.wait(90)
  check(#extras(p.map) == 0, "no den before the first badge")
  p.badges = { [1] = true }
  local shook, shotWords, t = false, false, 0
  local woke = waitFor(function()
    if rawget(game.field, "camera") then shook = true end
    t = t + 1
    local talking = game.message or game.dialog or game.text and game.world and game.world.message
    if shook and not shotWords and not rawget(game.field, "camera") then shotWords = true; U.wait(60); shot("d01_words") end
    if shotWords and t % 20 == 0 then press("a") end
    return Dn.awake()
  end, 1500)
  check(shook, "the picture shook")
  check(woke, "the dens awoke")
  U.wait(60)
  check(X._test.gen4.world("isBusy") == false, "the player is free after the words")
  -- the routes
  local Dens = {}
  local names = os.getenv("PROBE_ROUTES") or "Route 2,Route 3,Route 6,Route 13,Route 14,Route 17"
  local routes = W.routes(game)
  for name in names:gmatch("[^,]+") do
    local map
    for _, r in ipairs(routes) do if r.place == name and r.n >= 319 then map = r.map; break end end
    local x, y = W.cell(game, map)
    put(map, x, y)
    Dn.pending = true
    waitFor(function() return not Dn.pending end, 200)
    U.wait(10)
    local list = listOf(map)
    local n = 0
    for _, o in ipairs(extras(map)) do n = n + 1 end
    check(n >= 1 and n == #list, name .. ": " .. n .. " den(s) spawned of " .. #list)
    for i, den in ipairs(list) do
      log("  den", i, den.x, den.y, "pass", den.pass, "stars", den.stars, "boss", den.boss, "active", den.active, "rare", den.rare)
      den.active, den.done = true, nil
      if not den.boss or not den.stars then den.stars, den.boss = 1, "DYNA:PATRAT:1" end
      -- a cell beside it to be seen (and pressed) from
      for _, d in ipairs({ { 0, 1, "up" }, { 0, -1, "down" }, { 1, 0, "left" }, { -1, 0, "right" } }) do
        if canStand(map, den.x + d[1], den.y + d[2]) then
          Dens[#Dens + 1] = { map = map, name = name:gsub(" ", ""), i = i, den = den, x = den.x + d[1], z = den.y + d[2], dir = d[3] }
          break
        end
      end
    end
  end
  -- (Nuvema Town, and the first gatehouse of a route)
  for n = 385, 395 do
    local ok, zone = pcall(game.field.zone, game.field, "zone:" .. n)
    local place = ok and zone and game.text:get(89, zone.place)
    if place and place:find("Town") and not zone.indoor then
      local x, y = W.cell(game, "zone:" .. n)
      if x then
        put("zone:" .. n, x, y); Dn.pending = true; U.wait(40)
        check(#extras("zone:" .. n) == 0, place .. " gets none")
        break
      end
    end
  end
  local seen = {}
  for _, d in ipairs(Dens) do
    if not seen[d.name] then
      seen[d.name] = true
      put(d.map, d.x, d.z, d.dir)
      Dn.pending = true
      waitFor(function() return not Dn.pending end, 200)
      local b0 = Dn.beamDraws or 0
      U.wait(30)
      check((Dn.beamDraws or 0) > b0, d.name .. ": its beam is drawn")
      shot("d02_" .. d.name)
      -- from two tiles west of it: the den itself in the picture
      for _, off in ipairs({ { -2, 0 }, { 2, 0 }, { 0, 2 }, { -1, 1 } }) do
        if canStand(d.map, d.den.x + off[1], d.den.y + off[2]) then
          put(d.map, d.den.x + off[1], d.den.y + off[2], "down")
          U.wait(20)
          shot("d02b_" .. d.name)
          break
        end
      end
    end
  end
  -- A on the first
  local d = Dens[1]
  if not check(d ~= nil, "a den to press A on") then return end
  put(d.map, d.x, d.z, d.dir)
  U.wait(60)
  press("a")
  check(waitFor(function() return X.state().phase == "den" end, 120), "A opens the den's screen")
  U.wait(90)
  shot("d03_screen")
  -- the PC: a box's Pokemon into slot 2, by the buttons
  local den = R.current()
  if den then
    R.Den.openMenu(den, 2)
    R.Den.menuChoose(den, "pc")
    U.wait(20)
    check(den.denBox ~= nil, "PC opens the boxes on the den's screen")
    shot("d03b_box")
    press("right"); press("right")
    U.wait(5)
    shot("d03c_box")
    press("a")
    U.wait(10)
    check(den.denBox == nil and den.slots[2] and den.slots[2].mon.species == 131, "the third in the box goes in slot 2: " .. tostring(den.slots[2] and den.slots[2].name))
    R.Den.openMenu(den, 1)
    R.Den.menuChoose(den, "party")
    U.wait(20)
    shot("d03d_party")
    press("b"); press("b")
    check(W.boxed(p) == 4 and #p.party == 6, "the PC and the party as they were")
  end
  if X.state().phase == "den" then
    R.denStart()
    check(waitFor(function() return X.state().phase == "intro" end, 600), "START -> the intro")
    waitFor(function() return X.state().phase == "command" end, 1500)
    shot("d04_raid")
    X.close()
    U.wait(60)
  end
  check(not X.state().active, "the raid closed")
  Dn.finish(d.den)
  U.wait(60)
  local b0 = Dn.beamDraws or 0
  U.wait(20)
  log("beams after it is spent", (Dn.beamDraws or 0) - b0)
  shot("d05_spent")
  -- the end of the session
  local Scene, Effects = require("src.core.game5.field.Scene"), require("src.core.game5.field.Effects")
  local ours, grass = Scene.draw, Effects.grass
  require("src.mods.Runtime").emit("session.ending", { game = game })
  local b1 = Dn.beamDraws
  U.wait(20)
  check(Scene.draw ~= ours and Effects.grass ~= grass and Dn.beamDraws == b1, "the session's end takes our drawing out of the engine")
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
