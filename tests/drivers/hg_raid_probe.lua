-- Driver (HeartGold / SoulSilver): a whole Max Raid on a DS game, opened straight from Route 29 - the
-- intro, a turn of everyone's first move, turns until the boss falls (its HP cut to PROBE_HPK of itself,
-- default 0.25), the catch (the roll made sure), the rewards and back to the field; the party and the
-- Bag checked against the save's own records.
--   PROBE_BOSS (CHARIZARD_4) ; PROBE_LEVEL (60) ; SHOT_DIR
--   POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold POKEPORT_DRIVER=mods/max_raids/tests/drivers/hg_raid_probe.lua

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
  p.party = {}
  local level = tonumber(os.getenv("PROBE_LEVEL")) or 60
  for i, species in ipairs({ 157, 184, 448, 143 }) do
    local wild = Roster.mon(game.cart, { species = species, level = level, pid = 1000003 * i, ivs = { 25, 25, 25, 25, 25, 25 } })
    Roster.catch(p, wild, 4)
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
  local R = X.raid
  local hp0, moves0 = {}, {}
  for i, rec in ipairs(p.party) do hp0[i], moves0[i] = rec.hp, rec.moves and #rec.moves or -1 end
  local key = os.getenv("PROBE_BOSS") or "CHARIZARD_4"
  local ok, why = X.open(key)
  if not check(ok == true, "the raid opens: " .. tostring(why)) then return end
  for _, at in ipairs({ { 0.6, "h01_close" }, { 3.75, "h02_roar" }, { 5.2, "h03_appeared" }, { 7.6, "h04_member" } }) do
    waitFor(function() return (X.state().t or 0) >= at[1] end, 3000)
    shot(at[2])
  end
  check(waitFor(function() return X.state().phase == "command" end, 600), "the intro hands over to the commands")
  local r = R.current()
  if not check(r ~= nil and r.sim ~= nil, "the simulation runs") then return end
  check(#r.members == 4, "four fight: " .. #r.members)
  for i, m in ipairs(r.members) do
    local names = {}
    for _, mv in ipairs(m.b.moves) do names[#names + 1] = ("%s/%s/%d/c%s"):format(mv.name, mv.typeName, mv.power, tostring(mv.category)) end
    log("member", i, m.b.name, "Lv", m.b.mon.level, "HP", m.b.mon.maxHp, "gender", m.b.gender, "ability",
      tostring(r.adapter.abilityName(m.b)), table.concat(names, " "))
    check(#names > 0 and m.draw ~= nil and m.info ~= nil and m.info.icon ~= nil, "member " .. i .. " has moves, a picture and an icon")
  end
  local bn = {}
  for _, mv in ipairs(r.boss.moves) do bn[#bn + 1] = mv.name end
  log("boss", r.boss.name, "HP", r.boss.mon.maxHp, table.concat(bn, ", "), "gmax", r.boss.gmax and r.boss.gmax.name, r.boss.gmax and r.boss.gmax.power)
  local k = tonumber(os.getenv("PROBE_HPK")) or 0.25
  r.boss.mon.maxHp = math.floor(r.boss.mon.maxHp * k)
  r.boss.mon.hp = r.boss.mon.maxHp
  local turn = 0
  while X.state().phase == "command" or X.state().phase == "battle" do
    if X.state().phase == "command" and X.state().actor then
      if turn == 0 and X.state().chosen == 0 then
        R.choose("fight")
        U.wait(20)
        shot("h05_moves")
      elseif X.state().menu == "main" then R.choose("fight") end
      -- (the strongest move for this member)
      local m, best, at = r.members[X.state().actor], -1, 1
      for i, mv in ipairs(m.b.moves) do
        if not mv.status and (mv.pp or 0) > 0 and mv.power > best and not mv.friendly then best, at = mv.power, i end
      end
      R.choose("move" .. at)
      U.wait(3)
      if X.state().menu == "target" then R.choose("boss"); U.wait(3) end
      if X.state().phase == "battle" then
        turn = turn + 1
        log("turn", turn, "boss HP", r.boss.mon.hp, "events", r.events and #r.events or 0)
        if turn == 1 then
          for _, e in ipairs(r.events or {}) do if e.text then log("  ", e.text) end end
        end
      end
    end
    if turn == 1 and X.state().phase == "battle" and not r.probeShot and (r.evI or 0) >= 3 then
      r.probeShot = true
      U.wait(40)
      shot("h06_turn")
    end
    U.wait(1)
    if turn > 12 or R.current() ~= r then break end
  end
  log("phase", tostring(X.state().phase), "over", tostring(r.sim.over), "faints", r.sim.faints)
  if not check(X.state().phase == "catch", "the boss falls and the catch comes") then return end
  waitFor(function() return X.state().menu ~= nil end, 300)
  U.wait(40)
  shot("h07_catch")
  local function balls() return Inventory.count(p, 2) + Inventory.count(p, 4) end
  local party0, box0, ultra0 = #p.party, #p.box, balls()
  R.catchChoose("catch")
  U.wait(20)
  shot("h08_ballbox")
  R.pickBall()
  waitFor(function() return X.state().phase == "rewards" end, 3000)
  check(X.state().caught == true, "caught")
  check(#p.party + #p.box == party0 + box0 + 1, "the save has one Pokemon more")
  check(balls() == ultra0 - 1, "one ball used: " .. ultra0 .. " -> " .. balls())
  local rec = p.party[#p.party]
  log("caught record: species", rec.species, "level", rec.level, "pid", rec.pid, "ball", rec.ball, "hp", rec.hp, "ivs",
    rec.ivs and table.concat(rec.ivs, "/"), "memo", tostring(rec.met or rec.memo))
  check(p.caught and p.caught[tostring(rec.species)] == true, "registered in the Pokedex")
  U.wait(60)
  shot("h09_card")
  for _, it in ipairs(r.rewards and r.rewards.items or r.given and r.given.items or {}) do
    log("reward", tostring(it.id), it.name, it.n, "in the Bag", tonumber(it.id) and Inventory.count(p, tonumber(it.id)))
  end
  R.endRewards()
  check(waitFor(function() return not X.state().active end, 1200), "the raid closes")
  U.wait(60)
  shot("h10_field")
  for i = 1, 4 do
    check(p.party[i].hp == hp0[i] and (p.party[i].moves and #p.party[i].moves or -1) == moves0[i], "party member " .. i .. " as it was")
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
