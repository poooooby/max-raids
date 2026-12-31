-- Driver (HeartGold / SoulSilver): Dynamax in the game's own battles. A Gym Leader's battle with a team
-- of our choosing: the DYNAMAX button (tap and R), a Gigantamax Charizard's scene, its Max Moves, Max
-- Guard, the count of three turns, the save's own HP; then the Leader's last Pokemon growing; then a
-- battle where it is not offered (before the awakening, a wild one).
--   PROBE_ONLY=player|foe|none|double ; SHOT_DIR
--   POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold POKEPORT_DRIVER=mods/max_raids/tests/drivers/hg_dmax_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local dir = os.getenv("SHOT_DIR") or "."
  local only = os.getenv("PROBE_ONLY")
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
  love.window.setMode(1280, 720, { resizable = true, vsync = 0 })
  U.wait(2)
  local p = require("src.core.game4.Profile").new(0, "ETHAN")
  p.map, p.x, p.z, p.dir = 33, 661, 403, "left"
  p.starter, p.level, p.delivered, p.eggReturned = 155, 5, true, true
  game.strict, game.title, game.player, game.speedOverride = true, nil, p, 1
  local Roster = require("src.core.game4.battle.Roster")
  local Rules = require("src.core.game4.battle.Rules")
  local Trainer = require("src.core.game4.battle.Trainer")
  p.party = {}
  for i, species in ipairs({ 6, 143 }) do
    local wild = Roster.mon(game.cart, { species = species, level = 60, pid = 1000003 * i, ivs = { 25, 25, 25, 25, 25, 25 } })
    Roster.catch(p, wild, 4)
  end
  game:applyOptions()
  game:place()
  game.fade, game.areaTimer = nil, 0
  U.wait(30)
  local M = game.mods and game.mods.exports and game.mods.exports.max_raids
  local X = M and M._test.gen4Dmax
  if not check(X ~= nil and X.installed == true, "Dynamax is in the DS battles") then return end
  local L, Host, Dens = X.look, M._test.gen4, M.dens
  M._test.dmaxMode("league")
  local rec = p.party[1]
  Host.dynamax.setLevel(rec, 10)
  Host.dynamax.setFactor(rec, true)
  check(Host.dynamax.canGigantamax(rec), "Charizard's marks are kept")

  -- a Gym Leader with this team
  local id
  for i = 1, 700 do
    local ok, class = pcall(Trainer.class, game.cart, i)
    if ok and class == 66 then id = i break end
  end
  if not check(id ~= nil, "a Gym Leader: trainer " .. tostring(id)) then return end
  local team, twins
  local load0 = Trainer.load
  Trainer.load = function(...)
    local t = load0(...)
    t.party = {}
    if twins then t.double = true end
    for i, m in ipairs(team) do t.party[i] = Rules.mon(game.cart, m[1], m[2]) end
    return t
  end
  local function healed()
    for _, r in ipairs(p.party) do r.hp, r.status, r.sleep = r.maxHp, nil, nil end
  end
  local result
  local function begin(list, wild)
    team, result = list, nil
    healed()
    if wild then
      game.battle = require("src.core.game4.battle.Battle").new(game.cart, p, list[1][1], list[1][2], function(r) result = r end)
      game.battle:start(game)
    else
      game:contest("trainer", id, function(r) result = r or "over" end)
    end
    U.wait(5)
    return game.battle
  end
  local seen = {}
  -- on to the next command (or the end), logging the words; `on(b)` is asked every frame
  local function toChoose(on, limit)
    local last
    for i = 1, limit or 5000 do
      local b = game.battle
      if not b or b.over then return nil end
      if b.message and b.message ~= last and b.message ~= "" then
        last = b.message
        seen[#seen + 1] = last
        log("   ", (last:gsub("\n", " / ")))
      end
      if on and on(b) then on = nil end
      if b.phase == "choose" and not b.transition and not b.anim and not b.panel then return b end
      if i % 8 == 0 and b.phase ~= "choose" and not b.anim and not L.scene and not b.transition then b:keypressed("z") end
      U.wait(1)
    end
    local b = game.battle
    log(("  no command: phase %s, message %s, anim %s, scene %s, panel %s, transition %s"):format(tostring(b and b.phase), tostring(b and b.message),
      tostring(b and b.anim and (b.anim.kind or true)), tostring(L.scene ~= nil), tostring(b and b.panel ~= nil), tostring(b and b.transition ~= nil)))
    return nil
  end
  local function said(what)
    what = what:gsub("'", "\226\128\153")
    for _, s in ipairs(seen) do if s:gsub("%s+", " "):find(what, 1, true) then return true end end
    return false
  end
  local function moves(b)
    for _ = 1, 12 do
      if b.menu == "moves" then break end
      b:keypressed("z")
      U.wait(6)
    end
    U.wait(10)
    return b.menu == "moves"
  end
  local function use(b, i)
    b.cursor = i
    b:keypressed("z")
    U.wait(1)
  end

  if (not only or only == "player") then
    Dens.setAwake(true)
    local b = begin({ { 242, 70 }, { 131, 50 } })
    if not check(b ~= nil, "the battle opens") then return end
    b = toChoose()
    if not check(b ~= nil, "the first command") then return end
    -- (four moves whose Max Moves we know: Flamethrower, Fly, Protect, Dragon Claw)
    local own = {}
    for i, n in ipairs({ 53, 19, 182, 337 }) do own[i] = require("src.core.game4.battle.Data").move(game.cart, n, b.ally.pp) end
    log("moves", b.ally.moves and #b.ally.moves, type(b.ally.moves and b.ally.moves[1]))
    for i in ipairs(own) do b.ally.moves[i] = own[i] end
    b:_choose()
    shot("d01_field")
    if not check(moves(b), "the move list") then return end
    shot("d02_moves")
    local base = b.moves[1].name
    check(X.offered(b), "Dynamax is offered")
    -- (WoobleDex's button holds Dynamax among its own when it is there: 14, 168, 24 high)
    local B = L.offered(b) and L.BUTTON or { x = 14, y = 168, w = 40, h = 24 }
    log("the button is " .. (L.offered(b) and "ours" or "WoobleDex's"))
    b:mousepressed((B.x + B.w / 2) * 2, (B.y + B.h / 2) * 2, 1)
    check(X.picked(b) and b.moves[1].name ~= base, "a tap picks it: " .. base .. " -> " .. b.moves[1].name)
    U.wait(5)
    shot("d03_picked")
    local names = {}
    for i, m in ipairs(b.moves) do names[i] = m.name .. " " .. m.power end
    log("max moves", table.concat(names, ", "))
    U.tap(game, "r"); U.wait(4)
    check(not X.picked(b) and b.moves[1].name == base, "R puts it back")
    U.tap(game, "r"); U.wait(4)
    check(X.picked(b), "R picks it again")
    local hp0, max0, ally = b.ally.hp, b.ally.maxHp, b.ally
    local parts, k = { 0.25, 0.7, 1.2, 1.9, 2.4, 2.9, 3.4, 4.0, 4.5 }, 1
    local grownShot, hitShot
    use(b, 1)
    b = toChoose(function(bt)
      if L.scene then
        if parts[k] and L.scene.t >= parts[k] then shot("s0" .. k); k = k + 1 end
      elseif X.on[ally] and not grownShot then
        grownShot = true
        U.wait(30)
        shot("d04_giant")
      elseif grownShot and not L.flashShot and L.vis[ally] and L.vis[ally].flash and love.timer.getTime() - L.vis[ally].flash < 0.1 then
        L.flashShot = true
        U.wait(1)
        local o, layer = L.over or {}, game.layer
        log(("    flash over %s,%s %s wide; the layer %s"):format(tostring(o[1]), tostring(o[2]), tostring(o[3]), layer and layer.width / 2 or "none"))
        check(o[3] == (layer and layer.width / 2 or 256), "the red flash covers the field's whole width")
        shot("d05_flash")
      elseif grownShot and bt.anim and bt.anim.kind == "move" and not hitShot and bt.anim.frame > 20 then
        hitShot = true
        shot("d05_maxmove")
      end
    end)
    check((L.scenes or 0) == 1, "its scene played")
    check(X.on[ally] ~= nil and ally.maxHp == max0 * 2, ("HP x2 at Level 10: %d -> %d"):format(max0, ally.maxHp))
    check(X.on[ally] and X.on[ally].gmax == "WILDFIRE", "Gigantamaxed: " .. tostring(X.on[ally] and X.on[ally].gmax))
    check(said("Dynamaxing") and said("Wildfire"), "the words name both")
    check(said("surrounded by fire") and said("burning up"), "Wildfire's field stands and hurts")
    check(rec.maxHp == max0, ("the save keeps its own HP: %d/%d"):format(rec.hp, rec.maxHp))
    if not check(b ~= nil, "a second command") then return end
    U.wait(20)
    shot("d06_field")
    check((L.drawn or 0) > 0 and L.energyCount() > 0, "the giant is drawn, its energy shed: " .. L.energyCount())
    moves(b)
    check(not X.offered(b) and b.moves[1].mrMax, "Max Moves, and no button")
    shot("d07_moves")
    use(b, 3)
    b = toChoose()
    check(said("Max Guard"), "Max Guard")
    if not check(b ~= nil, "a third command") then return end
    moves(b)
    use(b, 2)
    b = toChoose()
    check(said("Dynamax ended"), "it ends after three turns")
    check(X.on[ally] == nil and ally.maxHp == max0, ("its own HP again: %d/%d"):format(ally.hp, ally.maxHp))
    U.wait(60)
    shot("d08_after")
    check(next(L.vis) == nil, "nothing of the look is left")
    -- (the question whether to switch: no; the next one comes out)
    if b and b.menu == "options" then
      b:keypressed("down"); b:keypressed("z")
      U.wait(5)
      b = toChoose()
    end
    check(b ~= nil and moves(b) and not X.offered(b) and not b.moves[1].mrMax, "once a battle")
    game.battle = nil
    U.wait(5)
  end

  if (not only or only == "foe") then
    Dens.setAwake(true)
    seen = {}
    local b = begin({ { 131, 36 } })
    b = toChoose()
    if not check(b ~= nil, "the Leader's last Pokemon is out") then return end
    local foe, max0 = b.foe, b.foe.maxHp
    moves(b)
    local g1, g2
    use(b, 1)
    b = toChoose(function()
      if L.scene and L.scene.t >= 1.2 and not g1 then g1 = true; shot("f01_scene")
      elseif L.scene and L.scene.t >= 3.4 and g1 and not g2 then g2 = true; shot("f02_scene") end
    end)
    check(X.on[foe] ~= nil and foe.maxHp == max0 * 2, ("the foe grows: %d -> %d"):format(max0, foe.maxHp))
    check(said("The foe's LAPRAS is Dynamaxing") and (said("used G-Max") or said("used Max")), "its words")
    if check(b ~= nil, "another turn") then U.wait(30) shot("f03_foe") end
    -- both at once
    if b and moves(b) and X.toggle(b) then
      use(b, 1)
      b = toChoose()
      U.wait(30)
      shot("f04_both")
    end
    game.battle = nil
    U.wait(5)
  end

  if not only or only == "none" then
    Dens.setAwake(false)
    local b = begin({ { 242, 40 } })
    b = toChoose()
    check(b ~= nil and moves(b) and not X.offered(b), "not before the awakening")
    game.battle = nil
    Dens.setAwake(true)
    U.wait(5)
    b = begin({ { 16, 5 } }, true)
    b = toChoose()
    check(b ~= nil and not b.trainer and moves(b) and not X.offered(b), "not in a wild battle")
    game.battle = nil
  end
  if not only or only == "double" then
    Dens.setAwake(true)
    seen, twins = {}, true
    local before = L.scenes or 0
    local b = begin({ { 242, 100 }, { 131, 100 } })
    b = toChoose()
    if check(b ~= nil and b.double, "a double battle") then
      local first, second = b.allies[1], b.allies[2]
      -- (HP enough to stand through the foes' turn; their own back after)
      local own = {}
      for i = 1, 2 do own[i] = p.party[i].maxHp end
      for _, m in ipairs({ first, second }) do m.maxHp, m.hp = 999, 999 end
      moves(b)
      check(X.toggle(b), "the first is offered it")
      use(b, 1)
      U.wait(5)
      if b.menu == "target" then b:keypressed("z") end
      U.wait(20)
      check(b.ally == second and moves(b), "the second's command")
      check(X.toggle(b) and X.picked(b), "the second is offered its own")
      check(X.toggle(b) and not X.picked(b) and X.toggle(b), "put back and picked again")
      local api = game.mods.exports.max_raids.dynamaxButton
      check(api.api == 2 and api.shown() and api.can(b, second) and api.picked(second) and api.picked() and not api.active(second),
        "the shared calls say so")
      check(not api.can(b, b.foes and b.foes[1]) and not api.can(nil, nil), "not for a foe, nor for nothing")
      check(api.pick(b, second, false) and not api.picked(second) and api.pick(b, second, true) and api.picked(second), "pick: off and on")
      api.host(function() return true end)
      check(not L.offered(b) and X.offered(b), "another mod's button has it: ours stands down")
      api.host(nil)
      check(L.offered(b), "and comes back")
      use(b, 1)
      U.wait(5)
      if b.menu == "target" then b:keypressed("z") end
      b = toChoose(nil, 20000)
      check(X.on[first] ~= nil and X.on[second] ~= nil, "both stand giant")
      check(L.scenes - before == 3, "the foe's last grows too: " .. tostring(L.scenes - before))
      if check(b ~= nil, "a command after both have moved") then
        U.wait(30)
        shot("t01_double")
        X.shrink(first, true)
        X.shrink(second, true)
        check(not X.can(b, first) and not X.can(b, second), "once each: neither again")
      end
      for i = 1, 2 do p.party[i].maxHp, p.party[i].hp = own[i], own[i] end
    end
    game.battle = nil
    twins = false
  end
  Trainer.load = load0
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
