-- Driver: the raid's battle log, on any of the games. Three turns are played
-- (their events counted against the log's rows); START opens it in the commands and in the middle of a
-- turn (the turn waits, then goes on), a tap on its button too; the turns stepped, scrolled, shut; the
-- time and garbage of a draw; a portrait window. Shots b*.png.
--   SHOT_DIR ; PROBE_BOSS
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/raid_log_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local version = os.getenv("POKEPORT_VERSION") or "emerald"
  local ds = version == "heartgold" or version == "soulsilver"
  local unova = version == "black" or version == "white"
  if not ds and not unova then require("mods.max_raids.tests.drivers.no_companion")() end
  local dir = os.getenv("SHOT_DIR") or "."
  local fails = 0
  local function check(ok, what)
    if not ok then fails = fails + 1 end
    log((ok and "ok   " or "FAIL ") .. what)
    return ok
  end
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  local function shot(name)
    local done = false
    love.graphics.captureScreenshot(function(data)
      local f = io.open(dir .. "/" .. name .. ".png", "wb")
      if f then f:write(data:encode("png"):getString()); f:close() end
      done = true
    end)
    waitFor(function() return done end, 30)
  end
  love.window.setMode(1280, 720, { resizable = true, vsync = 0 })
  U.wait(2)
  if ds then
    local p = require("src.core.game4.Profile").new(0, "ETHAN")
    p.map, p.x, p.z, p.dir = 33, 661, 403, "left"
    p.starter, p.level, p.delivered, p.eggReturned = 155, 5, true, true
    game.strict, game.title, game.player, game.speedOverride = true, nil, p, 1
    local Roster = require("src.core.game4.battle.Roster")
    p.party = {}
    for i, species in ipairs({ 157, 184, 448, 143 }) do
      Roster.catch(p, Roster.mon(game.cart, { species = species, level = 60, pid = 1000003 * i, ivs = { 25, 25, 25, 25, 25, 25 } }), 4)
    end
    game:applyOptions()
    game:place()
    game.fade, game.areaTimer = nil, 0
  elseif unova then
    require("mods.max_raids.tests.drivers.bw_world").start(game, { level = 60 })
  else
    if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then return check(false, "boot") end
    game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
    U.wait(60)
    local C = require("src.core.game3.constants").of(version)
    local s = require("src.core.game3.runtime").getSession()
    s.party = {}
    for _, sp in ipairs({ "SPECIES_BRELOOM", "SPECIES_SHIFTRY", "SPECIES_METAGROSS", "SPECIES_SALAMENCE" }) do
      require("src.core.game3.party").giveMon(s, C:require("species", sp), 60)
    end
  end
  U.wait(30)
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil, "max_raids is loaded") then return end
  local R = X.raid
  local ok, why = X.open(os.getenv("PROBE_BOSS") or "CHARIZARD_4")
  if not check(ok == true, "the raid opens: " .. tostring(why)) then return end
  R.SPEED = 4
  waitFor(function() return X.state().phase == "command" and not R.current().say end, 20000)
  local r = R.current()
  local L, Lg = r.log, R.Log
  if not check(L ~= nil and Lg ~= nil, "the raid has its log") then return end
  local function start() U.tap(game, "start") U.wait(2) end
  check(not R.logShown(), "no button before the first turn")
  start()
  check(not L.open, "START opens nothing before the first turn")
  local texts, midDone = 0, false
  local seen = {}
  for turn = 1, 3 do
    while r.phase == "command" and r.cmd.actor do
      local m = r.members[r.cmd.actor]
      R.choose("fight")
      local at = 1
      for i, mv in ipairs(m.b.moves) do if (mv.pp or 0) > 0 and (mv.power or 0) > (m.b.moves[at].power or 0) then at = i end end
      if turn == 1 and r.cmd.actor == 1 and R.mayDynamax(1) then R.choose("dynamax") end
      R.choose("move" .. at)
      if r.phase == "command" and r.cmd.menu == "target" then
        R.choose("boss")
        if r.phase == "command" and r.cmd.menu == "target" then R.choose("move1") end
      end
    end
    check(r.phase == "battle", "turn " .. turn .. " is fought")
    for _, e in ipairs(r.events or {}) do if e.text then texts = texts + 1 end end
    if turn == 2 then
      R.SPEED = 1
      waitFor(function() return (r.evI or 0) >= 3 end, 1200)
      U.wait(20)
      shot("b03_button_in_turn")
      local rows = #L.rows
      start()
      check(L.open, "START opens it in the turn")
      local ev, t = r.evI, r.t
      U.wait(120)
      check(r.evI == ev and r.t == t and #L.rows == rows, "the turn waits meanwhile")
      check(rows < 200 and L.rows[#L.rows] ~= nil and r.evI < #r.events, "the rest of the turn is not told yet")
      shot("b04_open_in_turn")
      start()
      U.wait(30)
      check(not L.open and r.t > t, "START shuts it and the turn goes on")
      R.SPEED = 4
    end
    waitFor(function() return r.phase ~= "battle" end, 20000)
    if r.phase ~= "command" then break end
    if turn == 1 then
      U.wait(30)
      shot("b01_button")
      start()
      U.wait(40)
      check(L.open, "START opens it in the commands")
      shot("b02_open")
      local phase, cursor = r.phase, r.cmd.cursor
      U.tap(game, "a") U.wait(2)
      check(L.open and r.phase == phase and r.cmd.menu == "main" and r.cmd.cursor == cursor, "A does nothing under it")
      U.tap(game, "b") U.wait(30)
      check(not L.open and r.phase == "command", "B shuts it")
    end
  end
  local rows, told = 0, 0
  for _, row in ipairs(L.rows) do rows = rows + 1; told = told + (row.kind ~= "turn" and row.kind ~= "head" and 1 or 0) + (row.tags and #row.tags or 0) end
  log("words said", texts, "rows", rows, "told", told)
  check(told >= texts, "every word said is in the log")
  for _, row in ipairs(L.rows) do
    local tags = {}
    for _, t in ipairs(row.tags or {}) do tags[#tags + 1] = t.word end
    log("  " .. row.kind, row.text, row.value or "", row.hp or "", table.concat(tags, ", "))
  end
  if r.phase == "command" or r.phase == "catch" then
    -- a tap on its button
    local b = Lg.where.button
    U.wait(3)
    R.pointer({ x = b.x + b.w / 2, y = b.y + b.h / 2, phase = "pressed", id = 1 })
    R.pointer({ x = b.x + b.w / 2, y = b.y + b.h / 2, phase = "released", id = 1 })
    U.wait(40)
    check(L.open, "a tap on the button opens it")
    shot("b05_latest")
    local want = L.want
    U.tap(game, "left") U.wait(40)
    check(L.want < want or want == 0, "left goes back a turn")
    shot("b06_turn_before")
    collectgarbage() collectgarbage("stop")
    local G = love.graphics
    local k0, t0 = collectgarbage("count"), love.timer.getTime()
    local o = { shown = true, icons = function(who) return not who.boss and r.members[1].info.icon or r.bossIcon end }
    for _ = 1, 60 do G.push("all") Lg.draw(G, 1280, 720, 720, L, o) G.pop() end
    log(("a draw: %.2f ms, %.2f KB"):format((love.timer.getTime() - t0) * 1000 / 60, (collectgarbage("count") - k0) / 60))
    check((collectgarbage("count") - k0) / 60 < 3, "a draw makes little garbage")
    collectgarbage("restart")
    love.window.setMode(540, 1170, { resizable = true, vsync = 0 })
    U.wait(40)
    shot("b07_portrait")
    Lg.toggle(L, false)
    U.wait(40)
    shot("b08_portrait_button")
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
