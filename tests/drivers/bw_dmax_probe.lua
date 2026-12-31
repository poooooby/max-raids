-- Driver (Black / White): Dynamax in the game's own battles. Lenora's battle with a team of our choosing:
-- the DYNAMAX button (tap and R), a Dynamax's scene, a G-Max Move, Max Guard, the count of three turns,
-- the save's own HP; then the Leader's last Pokemon growing; a double battle; then where it is not
-- offered (before the awakening, a wild battle).
--   PROBE_ONE=1 the one-screen layout ; PROBE_ONLY=player|end|foe|none|double ; SHOT_DIR
--   POKEPORT_GAME=black POKEPORT_VERSION=black POKEPORT_DRIVER=mods/max_raids/tests/drivers/bw_dmax_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local W = dofile("mods/max_raids/tests/drivers/bw_world.lua")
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
  local p = W.start(game, { species = { 6, 143, 503 }, level = 100 })
  if os.getenv("PROBE_ONE") == "1" and game.dualScreen then game.dualScreen = false end
  U.wait(30)
  local M = game.mods and game.mods.exports and game.mods.exports.max_raids
  local X = M and M._test.gen4Dmax
  if not check(X ~= nil and X.installed == true, "Dynamax is in these battles") then return end
  local L, Host, Dens = X.look, M._test.gen4, M.dens
  M._test.dmaxMode("league")
  local rec, B, data = p.party[1], game.battle, game.battle.data
  local shape = { species = rec.id, personality = rec.pid, otId = rec.otId }
  Host.dynamax.setLevel(shape, 10)
  Host.dynamax.setFactor(shape, true)
  check(Host.dynamax.canGigantamax(shape), "Charizard's marks are kept")

  local LEADER = 21   -- (Lenora)
  local team, twins
  local trainer0 = data.trainer
  data.trainer = function(self, id, ...)
    local t = trainer0(self, id, ...)
    if id == LEADER then
      t.party = {}
      for i, m in ipairs(team) do t.party[i] = data:mon(m[1], m[2]) end
      t.format = twins and 1 or 0
    end
    return t
  end
  local result
  local function healed() for _, r in ipairs(p.party) do r.hp, r.status, r.sleepTurns = r.maxHp, nil, nil end end
  local function begin(list, wild)
    healed()
    team, result = list, nil
    game:event(function(g)
      if wild then result = g:fight("wild", { mon = data:mon(list[1][1], list[1][2]) }) or "over"
      else result = g:fight("trainer", { trainerId = LEADER }) or "over" end
    end)
    for _ = 1, 900 do if game.mode == "battle" and B.mode then break end U.wait(1) end
    return game.mode == "battle"
  end
  local function finish()
    if game.mode == "battle" then B:halt("win") end
    for _ = 1, 900 do if game.mode ~= "battle" and not game.script then break end U.wait(1) end
    U.wait(30)
  end
  local seen = {}
  -- on to the next command (or the end), logging the words; `on(b)` is asked every frame
  local function toChoose(on, limit)
    local last
    for i = 1, limit or 6000 do
      if B.mode == "done" or game.mode ~= "battle" then return nil end
      if B.message and B.message ~= last and B.message ~= "" then
        last = B.message
        seen[#seen + 1] = last
        log("   ", (last:gsub("\n", " / ")))
      end
      if on then on(B) end
      if B.mode == "commands" then return B end
      if B.mode == "ask" and i % 8 == 0 then B:press("b")
      elseif i % 8 == 0 and B.mode == "message" and not L.scene then B:press("a") end
      U.wait(1)
    end
    log(("  no command: mode %s, message %s, scene %s, hp %s"):format(tostring(B.mode), tostring(B.message), tostring(L.scene ~= nil),
      table.concat((function() local o = {} for _, m in ipairs(B.allies or {}) do o[#o + 1] = tostring(m.hp) end return o end)(), " ")))
    return nil
  end
  local function said(what)
    what = what:gsub("'", "\226\128\153")
    for _, s in ipairs(seen) do if s:gsub("%s+", " "):find(what, 1, true) then return true end end
    return false
  end
  local function moves()
    for _ = 1, 12 do
      if B.mode == "moves" then break end
      if B.mode == "commands" then B.cursor = 1; B:press("a") end
      U.wait(6)
    end
    U.wait(12)
    return B.mode == "moves"
  end
  local function use(i)
    B.cursor = i
    B:press("a")
    U.wait(1)
  end
  local function setMoves(mon, list)
    for i, n in ipairs(list) do mon.moves[i] = { id = n, pp = data:move(n).pp } end
    for i = #list + 1, 4 do mon.moves[i] = nil end
  end
  setMoves(rec, { 53, 19, 182, 337 })     -- Flamethrower, Fly, Protect, Dragon Claw
  setMoves(p.party[2], { 34, 89, 182, 58 }) -- Body Slam, Earthquake, Protect, Ice Beam

  if not only or only == "player" then
    Dens.setAwake(true)
    if not check(begin({ { 242, 100 }, { 508, 50 } }), "the battle opens") then return end
    if not check(toChoose() ~= nil, "the first command") then return end
    shot("d01_field")
    if not check(moves(), "the move list") then return end
    shot("d02_moves")
    check(X.offered(B), "Dynamax is offered")
    local bt = L.BUTTON
    B:tap(bt.x + bt.w / 2, bt.y + bt.h / 2, L.dual)
    check(X.picked(B), "a tap picks it")
    U.wait(8)
    shot("d03_picked")
    local names = {}
    for i, m in ipairs(rec.moves) do
      local mx = X.maxOf(B, rec, m.id)
      names[i] = mx and (mx.name .. " " .. mx.power) or "-"
    end
    log("max moves", table.concat(names, ", "))
    U.tap(game, "r"); U.wait(4)
    check(not X.picked(B), "R puts it back")
    U.tap(game, "r"); U.wait(4)
    check(X.picked(B), "R picks it again")
    B:press("b"); U.wait(6)
    check(B.mode == "commands" and moves() and not X.picked(B), "backing out puts it back")
    X.toggle(B)
    local max0, pp0 = rec.maxHp, rec.moves[1].pp
    local parts, k = { 0.25, 0.7, 1.2, 1.9, 2.4, 2.9, 3.4, 4.0, 4.5 }, 1
    local grownShot, hitShot
    use(1)
    local b = toChoose(function()
      if L.scene then
        if parts[k] and L.scene.t >= parts[k] then shot("s0" .. k); k = k + 1 end
      elseif X.on[rec] and not grownShot then
        grownShot = true
        U.wait(20)
        shot("d04_giant")
      elseif grownShot and not L.flashShot and L.vis[rec] and L.vis[rec].flash and love.timer.getTime() - L.vis[rec].flash < 0.1 then
        L.flashShot = true
        U.wait(1)
        local o, layer = L.over or {}, game.layer
        log(("    flash over %s,%s %s wide; the layer %s"):format(tostring(o[1]), tostring(o[2]), tostring(o[3]), layer and layer.width / 2 or "none"))
        check(o[3] == (layer and layer.width / 2 or 256), "the red flash covers the field's whole width")
        shot("d05_flash")
      elseif grownShot and B.effect and B.effect.kind == "hit" and B.effect.source == rec and not hitShot and B.elapsed > 0.5 then
        hitShot = true
        shot("d05_maxmove")
      end
    end)
    check((L.scenes or 0) == 1, "its scene played")
    check(X.on[rec] ~= nil and rec.maxHp == max0 * 2, ("HP x2 at Level 10: %d -> %d"):format(max0, rec.maxHp))
    check(X.on[rec] and X.on[rec].gmax == "WILDFIRE", "Gigantamaxed: " .. tostring(X.on[rec] and X.on[rec].gmax))
    check(said("Dynamaxing") and said("Wildfire"), "the words name both")
    check(said("surrounded by fire") and said("burning up"), "Wildfire's field stands and hurts")
    check(rec.moves[1].pp == pp0 - 1, "one PP of Flamethrower spent")
    if not check(b ~= nil, "a second command") then return end
    U.wait(20)
    shot("d06_field")
    check((L.drawn or 0) > 0 and L.energyCount() > 0 and (L.marked or 0) > 0,
      ("the giant, its energy and its mark are drawn: %d %d %d"):format(L.drawn or 0, L.energyCount(), L.marked or 0))
    check(moves() and not X.offered(B), "Max Moves, and no button")
    shot("d07_moves")
    use(3)
    b = toChoose()
    check(said("Max Guard"), "Max Guard")
    if not check(b ~= nil, "a third command") then return end
    moves()
    use(2)
    b = toChoose()
    check(said("Max Airstream"), "Max Airstream")
    check(said("Dynamax ended"), "it ends after three turns")
    check(X.on[rec] == nil and rec.maxHp == max0 and rec.hp <= max0, ("its own HP again: %d/%d"):format(rec.hp, rec.maxHp))
    U.wait(60)
    shot("d08_after")
    check(next(L.vis) == nil, "nothing of the look is left")
    check(b ~= nil and moves() and not X.offered(B), "once a battle")
    finish()
  end

  if not only or only == "end" then
    Dens.setAwake(true)
    local max0 = rec.maxHp
    -- the battle ended while a giant stands: the save's own HP
    begin({ { 242, tonumber(os.getenv("PROBE_END_LEVEL")) or 40 } })
    if toChoose() and moves() then
      check(X.offered(B), "a new battle offers it again")
      X.toggle(B)
      use(1)
      local grew = false
      toChoose(function() if X.on[rec] then grew = true; if L.scene then B:press("a") end end end)
      check(grew, "it grows again")
      finish()
      -- (a win gives stat points and Exp.: the max its own numbers make, not only the one before)
      local own = data:stat(rec, 1)
      check(rec.maxHp == own and rec.hp <= own and X.on[rec] == nil,
        ("ended while a giant: its own HP %d/%d (%d before, %d by its stats)"):format(rec.hp, rec.maxHp, max0, own))
    end
    finish()
  end

  if not only or only == "foe" then
    Dens.setAwake(true)
    seen = {}
    begin({ { 131, 40 } })
    if not check(toChoose() ~= nil, "the Leader's last Pokemon is out") then return end
    local foe, max0 = B.foe, B.foe.maxHp
    moves()
    local g1, g2
    use(3)
    local b = toChoose(function()
      if L.scene and L.scene.t >= 1.2 and not g1 then g1 = true; shot("f01_scene")
      elseif L.scene and L.scene.t >= 3.4 and g1 and not g2 then g2 = true; shot("f02_scene") end
    end)
    check(X.on[foe] ~= nil and foe.maxHp == max0 * 2, ("the foe grows: %d -> %d"):format(max0, foe.maxHp))
    check(said("is Dynamaxing") and (said("used G-Max") or said("used Max") or said("Max")), "its words")
    check(said("couldn't fully protect") or said("Max Guard"), "through Protect at a quarter")
    if check(b ~= nil, "another turn") then U.wait(30) shot("f03_foe") end
    if b and moves() and X.toggle(B) then
      use(1)
      toChoose()
      U.wait(30)
      shot("f04_both")
    end
    finish()
  end

  if not only or only == "none" then
    Dens.setAwake(false)
    begin({ { 242, 40 } })
    check(toChoose() ~= nil and moves() and not X.offered(B), "not before the awakening")
    finish()
    Dens.setAwake(true)
    begin({ { 504, 5 } }, true)
    check(toChoose() ~= nil and moves() and not X.offered(B), "not in a wild battle")
    finish()
  end

  if not only or only == "double" then
    Dens.setAwake(true)
    seen, twins = {}, true
    local before = L.scenes or 0
    begin({ { 242, 100 }, { 131, 100 } })
    if check(toChoose() ~= nil and B.format == 1, "a double battle") then
      local first, second = B.allies[1], B.allies[2]
      -- (HP enough to stand through the foes' turn; their own back after)
      local own = {}
      for i = 1, 2 do own[i] = p.party[i].maxHp end
      for _, m in ipairs({ first, second }) do m.maxHp, m.hp = 999, 999 end
      moves()
      check(X.toggle(B), "the first is offered it")
      U.wait(6)
      shot("t00_moves")
      use(1)
      U.wait(5)
      check(B.mode == "target" and #B.picks == 2 and not B.whole, "it asks which foe")
      shot("t01_target")
      B:press("a")
      U.wait(20)
      check(B.hero == second and moves(), "the second's command")
      check(X.toggle(B) and X.picked(B), "the second is offered its own")
      check(X.toggle(B) and not X.picked(B) and X.toggle(B), "put back and picked again")
      local api = game.mods.exports.max_raids.dynamaxButton
      check(api.api == 2 and api.shown() and api.can(B, second) and api.picked(second) and api.picked() and not api.active(second),
        "the shared calls say so")
      check(not api.can(B, B.foes and B.foes[1]) and not api.can(nil, nil), "not for a foe, nor for nothing")
      check(api.pick(B, second, false) and not api.picked(second) and api.pick(B, second, true) and api.picked(second), "pick: off and on")
      api.host(function() return true end)
      check(not L.offered(B) and X.offered(B), "another mod's button has it: ours stands down")
      api.host(nil)
      check(L.offered(B), "and comes back")
      use(1)
      U.wait(5)
      if B.mode == "target" then B:press("a") end
      local b = toChoose(nil, 20000)
      check(X.on[first] ~= nil and X.on[second] ~= nil, "both stand giant")
      check(L.scenes - before == 3, "the foe's last grows too: " .. tostring(L.scenes - before))
      if check(b ~= nil, "a command after both have moved") then
        U.wait(30)
        shot("t02_double")
        if moves() then shot("t03_moves") B:press("b") U.wait(20) end
        X.shrink(first, true)
        X.shrink(second, true)
        check(not X.can(B, first) and not X.can(B, second), "once each: neither again")
      end
      for i = 1, 2 do p.party[i].maxHp, p.party[i].hp = own[i], own[i] end
    end
    finish()
    twins = false
  end
  data.trainer = trainer0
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
