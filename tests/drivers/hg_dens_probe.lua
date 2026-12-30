-- Driver (HeartGold / SoulSilver): the dens on the routes - none before the first badge, the awakening's
-- shake and words with it, then each route's dens (where they stand, on what), none in a town or the
-- Safari Zone, the sprite and beam (shots), A on a den -> its screen -> START -> the raid, and a
-- finished den spent.
--   PROBE_ROUTES (names, comma separated) ; SHOT_DIR
--   POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold POKEPORT_DRIVER=mods/max_raids/tests/drivers/hg_dens_probe.lua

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
  -- an adventure on Route 29
  local p = require("src.core.game4.Profile").new(0, "ETHAN")
  p.map, p.x, p.z, p.dir = 33, 661, 403, "left"
  p.starter, p.level, p.delivered, p.eggReturned = 155, 5, true, true
  game.strict, game.title, game.player, game.speedOverride = true, nil, p, 1
  local Roster, Inventory = require("src.core.game4.battle.Roster"), require("src.core.game4.Inventory")
  p.party, p.box = {}, {}
  local level = tonumber(os.getenv("PROBE_LEVEL")) or 60
  for i, species in ipairs({ 157, 184, 448, 143 }) do
    local wild = Roster.mon(game.cart, { species = species, level = level, pid = 1000003 * i, ivs = { 25, 25, 25, 25, 25, 25 } })
    Roster.catch(p, wild, 4)
  end
  -- (the party filled, four in the PC)
  for i, species in ipairs({ 25, 6, 16, 175, 131, 249 }) do
    Roster.catch(p, Roster.mon(game.cart, { species = species, level = 20 + i, pid = 2000003 * i, ivs = { 20, 20, 20, 20, 20, 20 } }), 4)
  end
  Inventory.add(p, 2, 5)
  Inventory.add(p, 4, 9)
  game:applyOptions()
  game:place()
  game.fade, game.areaTimer = nil, 0
  U.wait(30)
  shot("h00_field")
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil, "max_raids is loaded") then return end
  local Dn, R = X._test.dens, X.raid
  local Ids, W = require("src.mods.gen4.Ids"), game.world
  local Maps = require("src.core.game4.Maps")
  -- nothing walks into the run: no wild Pokemon, no trainer's eyes
  local Events = require("src.core.game4.field.Events")
  Events.sight = function() end
  local function extras(map) return game.world.extras and game.world.extras[map] or {} end
  local function put(map, x, z, dir)
    p.map, p.x, p.z, p.dir = map, x, z, dir or "up"
    game:place()
    game.fade, game.areaTimer = nil, 0
  end
  local function press(key)
    U.tap(game, key); U.wait(4)
  end
  local function listOf(name) return Dn.list(name) or {} end
  -- before the first badge
  Dn.setAwake(false)
  p.badges = 0
  Dn.pending = true
  U.wait(90)
  check(#extras(33) == 0, "no den before the first badge")
  p.badges = 1
  local shook = false
  local woke = waitFor(function()
    if W.quake then shook = true end
    if game.dialog and shook and not game.__shotWords then game.__shotWords = true; U.wait(40); shot("d01_words") end
    if game.dialog then press("a") end
    return Dn.awake()
  end, 1500)
  check(shook, "the picture shook")
  check(woke, "the dens awoke")
  U.wait(60)
  check(game:roaming() and true or false, "the player is free after the words")
  -- the routes
  local Dens = {}
  local names = os.getenv("PROBE_ROUTES") or "ROUTE_29,ROUTE_30,ROUTE_32,ROUTE_34,ROUTE_38,ROUTE_40,ROUTE_41,ROUTE_44,ROUTE_47"
  local function standBy(map)
    local l, t, r, b = W:bounds(map)
    for z = t, b - 1 do for x = l, r - 1 do
      if W:canStand(map, x, z) and W:tile(map, x, z) % 256 == 0 then return x, z end
    end end
  end
  for name in names:gmatch("[^,]+") do
    local map = Ids.mapNumber(name)
    local x, z = standBy(map)
    if not x then x, z = W:bounds(map); x, z = x + 16, z + 16 end
    put(map, x, z)
    Dn.pending = true
    waitFor(function() return not Dn.pending end, 200)
    U.wait(10)
    local list = listOf(name)
    local n = 0
    for _, o in ipairs(extras(map)) do n = n + 1 end
    check(n >= 1 and n == #list, name .. ": " .. n .. " den(s) spawned of " .. #list)
    for i, den in ipairs(list) do
      local tile = W:tile(map, den.x, den.y)
      log("  den", i, den.x, den.y, "pass", den.pass, "tile", tile and tile % 256, "stars", den.stars, "boss", den.boss, "active", den.active, "rare", den.rare)
      check(W:cell(map, den.x, den.y).map == map and tile and tile < 0x8000, name .. " den " .. i .. " on open ground of its own route")
      den.active, den.done = true, nil
      if not den.boss or not den.stars then den.stars, den.boss = 1, "DYNA:HOOTHOOT:1" end
      -- a cell beside it to be seen (and pressed) from
      for _, d in ipairs({ { 0, 1, "up" }, { 0, -1, "down" }, { 1, 0, "left" }, { -1, 0, "right" } }) do
        if W:canStand(map, den.x + d[1], den.y + d[2]) then
          Dens[#Dens + 1] = { map = map, name = name, i = i, den = den, x = den.x + d[1], z = den.y + d[2], dir = d[3] }
          break
        end
      end
    end
  end
  for _, name in ipairs({ "NEW_BARK", "VIOLET", "SAFARI_ZONE", "PALLET" }) do
    local map = Ids.mapNumber(name)
    if map and Maps[map] then
      check(not Dn.isRoute(name, { mapType = ({ 1, 3, 4, 8 })[Maps[map].kind] }), name .. " gets none")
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
        if W:canStand(d.map, d.den.x + off[1], d.den.y + off[2]) then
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
    check(#p.box == 4 and #p.party == 6, "the PC and the party as they were")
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
  -- the wild Pokemon behind the red dens, and the end of the session: our drawing out of the engine
  local tab = X._test.gen4 and X._test.gen4.require("src.core.game3.encounters").tableFor("ROUTE_32")
  if check(tab ~= nil and #tab.land.slots > 0, "Route 32's wild table") then
    for _, k in ipairs({ "land", "water", "rocks", "fishing" }) do
      local t = {}
      for _, s in ipairs(tab[k].slots) do t[#t + 1] = s.species end
      log("  wild", k, table.concat(t, " "))
    end
  end
  local Scene = require("src.core.game4.Scene")
  local ours = Scene.draw
  require("src.mods.Runtime").emit("session.ending", { game = game })
  local b1 = Dn.beamDraws
  U.wait(20)
  check(Scene.draw ~= ours and Dn.beamDraws == b1 and rawget(game.scene.grass, "each") == nil, "the session's end takes our drawing out of the engine")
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
