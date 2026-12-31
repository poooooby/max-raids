-- Driver: the catch (the choice, the ball box, the throw step by step), the rewards card and the end
-- card. Opens PROBE_BOSS (default CHARIZARD_4), goes straight to the catch, throws the Great Ball (the
-- box's second) with the roll made sure; PROBE_FAIL=1 the roll stood in for a miss.
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald --   POKEPORT_DRIVER=mods/max_raids/tests/drivers/catch_probe.lua love .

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
  love.window.setMode(tonumber(os.getenv("SHOT_W")) or 1280, tonumber(os.getenv("SHOT_H")) or 720, { resizable = true, highdpi = true, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then
    log("FAIL boot phase not reached")
    return
  end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(60)
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local s0 = Runtime.getSession()
  if s0 and #(s0.party or {}) == 0 then
    for _, sp in ipairs({ "SPECIES_TORCHIC", "SPECIES_ZIGZAGOON", "SPECIES_MUDKIP", "SPECIES_RALTS" }) do
      Party.giveMon(s0, C:require("species", sp), 30)
    end
  end
  local Bag = require("src.core.game3.bag")
  for _, k in ipairs({ "ITEM_POKE_BALL", "ITEM_GREAT_BALL", "ITEM_ULTRA_BALL", "ITEM_MASTER_BALL" }) do
    pcall(Bag.add, s0.bag, C:id("items", k), 5)
  end
  U.wait(30)
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not X then log("FAIL max_raids is not loaded"); return end
  local ok, why = X.open(os.getenv("PROBE_BOSS") or "CHARIZARD_4")
  log("open:", tostring(ok), tostring(why))
  if not waitFor(function() return X.state().phase == "command" end, 20000) then log("FAIL no commands"); return end
  local R = X.raid
  -- the music asked of the engine, by name, logged at the end
  local music = {}
  do
    local A = require("src.core.game3.audio")
    local names = {}
    local okS, songs = pcall(A.songs)
    if okS and type(songs) == "table" then for k, v in pairs(songs) do names[v] = k end end
    local function nm(id) return names[tonumber(id) or -1] or tostring(id) end
    for _, f in ipairs({ "playSong", "fadeOutBgm", "playFanfare", "fadeOutAndPlay", "pauseBgm", "resumeBgm" }) do
      local orig = A[f]
      if type(orig) == "function" then
        A[f] = function(a1, ...)
          music[#music + 1] = ("%.1f:%s(%s)"):format(X.state().t or 0, f, f == "fadeOutBgm" and tostring(a1) or nm(a1))
          return orig(a1, ...)
        end
      end
    end
  end
  -- every sound effect asked of the game, logged at the end
  local played = {}
  do
    local A = require("src.core.game3.audio")
    local orig = A.playSe
    A.playSe = function(id, o) played[#played + 1] = tostring(id); return orig(id, o) end
  end
  local fails = 0
  local function check(c, what) if not c then fails = fails + 1 end; log((c and "ok   " or "FAIL ") .. what) end
  local function after(s)
    local t0 = X.state().t or 0
    waitFor(function() return (X.state().t or 0) >= t0 + s end, 8000)
  end
  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  -- PROBE_FAIL=1: the throw fails (the roll stood in for)
  local Rw = X._test.rewards
  if Rw then
    local real = Rw.throw
    -- the difficulty's catch: the worst roll misses on Sword / Shield and is caught on Solo
    local bl = Rw.balls and Rw.balls()[1]
    local bossKey = os.getenv("PROBE_BOSS") or "CHARIZARD_4"
    if bl and bl.mult ~= 0 then
      local worst = function(lo, hi) return hi end
      local missed = real(bossKey, 50, bl, worst, nil, nil, false, false)
      local sure = real(bossKey, 50, bl, worst, nil, nil, false, true)
      check(missed == false, "Sword / Shield: the worst roll breaks free")
      check(sure == true, "Solo: caught for sure")
    end
    if os.getenv("PROBE_FAIL") == "1" then
      Rw.throw = function() return false, nil end
    else
      -- (a sure catch: the real throw with the Master Ball's odds, the ball thrown kept)
      Rw.throw = function(key, level, ball, rng, ivs, gender)
        local sure = {}
        for k, v in pairs(ball) do sure[k] = v end
        sure.mult = 0
        local caught, info = real(key, level, sure, rng, ivs, gender)
        -- ... and its gender
        local cm = type(info) == "table" and info.mon
        if cm then
          local P = require("src.core.game3.pokemon")
          local g = P.gender(P.speciesOf(cm), cm.personality)
          log("boss gender", tostring(gender), "caught", tostring(g))
          check(gender == nil or gender == "U" or g == gender, "the caught Pokemon keeps the boss's gender")
        end
        -- the caught Pokemon keeps the boss's IVs
        local mon = type(info) == "table" and info.mon
        if mon and ivs then
          local same, row = true, {}
          for _, k in ipairs({ "hp", "atk", "def", "spe", "spa", "spd" }) do
            same = same and mon.ivs and mon.ivs[k] == ivs[k]
            row[#row + 1] = k .. " " .. tostring(mon.ivs and mon.ivs[k])
          end
          log("caught IVs:", table.concat(row, ", "), "hp", tostring(mon.hp) .. "/" .. tostring(mon.maxHp))
          check(same and mon.hp == mon.maxHp, "the caught Pokemon keeps the boss's IVs, at full HP")
        end
        return caught, info
      end
    end
  end
  -- (as after a real win: the battle's last words still up when the catch begins)
  R.say("Charizard fainted!")
  R.startCatch()
  after(0.9)
  shot("c01_choice")
  check(X.state().phase == "catch", "the choice is up")
  -- a touch on Catch (the main screen's pill) opens the ball box, as A does
  local cw = R.catchWhere and R.catchWhere.catch
  if cw and cw.w then
    local x, y = cw.x + cw.w / 2, cw.y + cw.h / 2 + (R.current().uiBand or 0)
    love.touchpressed("probe", x, y, 0, 0, 1); U.wait(2); love.touchreleased("probe", x, y, 0, 0, 1); U.wait(4)
    log("after the touch on Catch: menu", tostring(R.current().cmd.menu))
    check(R.current().cmd.menu == "ballbox", "a touch on Catch opens the ball box")
  end
  if R.current().cmd.menu ~= "ballbox" then U.tap(game, "a") end
  U.wait(4)
  after(0.2)
  shot("c02_ballbox")
  local cur = R.current()
  log("balls:", #cur.cmd.balls)
  for i, b in ipairs(cur.cmd.balls) do log("  ", i, b.name, b.n, b.desc) end
  U.tap(game, "right")
  U.wait(4)
  after(0.2)
  shot("c03_ballbox_next")
  -- the ball shown is the one thrown (the Great Ball here); the roll stood in for a catch, or a miss
  log("throwing:", cur.cmd.balls[cur.cmd.ball].name)
  U.tap(game, "a")
  U.wait(2)
  check(X.state().phase == "throw", "Use throws it")
  local M = R.throwTimes()
  local t0 = cur.throw.t0
  local TH = R.THROW
  local midSuck = (M.suck + M.close) / 2
  local marks = { { 0.1, "c10_appear" }, { M.toss + TH.TOSS * 0.5, "c10b_toss_top" }, { M.cock - 0.05, "c10c_toss_aimed" },
    { M.cock + TH.COCK * 0.8, "c10d_cock" }, { M.lob + TH.LOB * 0.12, "c11_lob" }, { M.slow + 0.1, "c11b_over_party" },
    { M.open + TH.OPEN * 0.8, "c12_open" }, { midSuck, "c13_suck" }, { M.close - 0.06, "c13b_suck_late" },
    { M.close + TH.CLOSE, "c14_snap" }, { M.slam + TH.SLAM * 0.35, "c14b_turn" }, { M.slam + TH.SLAM * 0.8, "c15_slam" },
    { M.land + 0.08, "c16_land" }, { M.check + 0.6, "c17_check1" },
    { M.check + 1.6, "c18_check2" }, { M.done + 0.25, "c19_flare" }, { M.shrink + 0.35, "c20_shrink" },
    { M.gotcha + 0.5, "c21_gotcha" }, { M.gotcha + 1.6, "c22_words" } }
  -- the slow motion and the glow at the boss's feet, read at each mark
  local Sc = X._test.scene
  local slowChecked = false
  local function atMark(name, at)
    local cur = R.current()
    if not cur then return end
    local u = (X.state().t or 0) - t0
    log(("  %s u=%.2f scale=%.2f feet=%.2f shrink=%.2f"):format(name, u, R.throwScale(u), Sc.feetGlow or -1,
      cur.shrink or -1))
    if at < M.land then check((Sc.feetGlow or 1) < 0.05, name .. ": the glow at the boss's feet put away") end
    if name == "c13_suck" then
      slowChecked = true
      check(R.throwScale(u) <= R.THROW.SLOW + 0.01, "the clock slowed in the lob")
    elseif name == "c14_snap" then
      check((cur.shrink or 1) <= 0.001, "the boss all in by the snap")
    elseif name == "c15_slam" then
      check(R.throwScale(u) == 1, "full speed by the slam")
    end
  end
  if os.getenv("PROBE_FAIL") == "1" then
    -- broken free: the burst, the boss back, its going
    marks = { { M.check + 0.6, "c17_check1" }, { M.done - 0.1, "f19_last" }, { M.done + 0.05, "f20_burst" },
      { M.done + 0.25, "f21_burst2" }, { M.done + 0.6, "f22_back" }, { M.done + 1.3, "f23_words" },
      { M.done + 2.1, "f24_going" }, { M.done + 2.6, "f25_gone" }, { M.done + 3.6, "f26_disappeared" } }
  end
  -- the raid's clock against the game's, frame by frame: a driver steps the game 1/60 s a frame
  -- whatever the frame rate (a remote desktop's 30 fps plays a run at half speed), so the rate in each
  -- stretch of the throw is its clock's seconds over 1/60 a frame. PROBE_NOSHOTS=1 takes no shots in
  -- the throw (to watch it run)
  local rates = { { "toss + cock", 0, M.lob }, { "lob before slowing", M.lob, M.slow },
    { "slow (full)", M.slow + TH.SLOW_IN, M.close }, { "snap to landing", M.close, M.land }, { "landed", M.land, M.land + 1 } }
  for _, q in ipairs(rates) do q.du, q.dt = 0, 0 end
  local lastU
  local function sample()
    local u = (X.state().t or 0) - t0
    if lastU and u > lastU then
      for _, q in ipairs(rates) do
        if lastU >= q[2] and u <= q[3] then q.du, q.dt = q.du + (u - lastU), q.dt + 1 / 60 end
      end
    end
    lastU = u
  end
  local noShots = os.getenv("PROBE_NOSHOTS") == "1"
  for _, m in ipairs(marks) do
    waitFor(function()
      sample()
      return not R.current() or X.state().phase ~= "throw" or (X.state().t or 0) - t0 >= m[1]
    end, 8000)
    if X.state().phase ~= "throw" then break end
    atMark(m[2], m[1])
    if not noShots or m[1] >= M.land + 1 then shot(m[2]) end
    lastU = nil
  end
  if os.getenv("PROBE_FAIL") ~= "1" then
    check(slowChecked, "the slow motion reached")
    for _, q in ipairs(rates) do
      local rate = q.dt > 0 and q.du / q.dt or -1
      log(("  the clock in %-20s %.2fx (%d frames)"):format(q[1], rate, math.floor(q.dt * 60 + 0.5)))
    end
    local after = rates[4]
    check(after.dt > 0 and math.abs(after.du / after.dt - 1) < 0.05, "full speed from the snap to the landing")
    local slow = rates[3]
    check(slow.dt > 0 and math.abs(slow.du / slow.dt - TH.SLOW) < 0.05, "the slow stretch at SLOW")
  end
  do
    local A = require("src.core.game3.audio")
    local seen = {}
    waitFor(function()
      local id = A._currentSong and A._currentSong.id or "none"
      local key = tostring(id) .. (A._fanfareActive and "+fanfare" or "")
      if seen[#seen] ~= key then seen[#seen + 1] = key end
      return X.state().phase == "rewards"
    end, 30000)
    log("music through the catch:", table.concat(seen, " -> "))
  end
  waitFor(function() return X.state().phase == "rewards" end, 30000)
  check(X.state().phase == "rewards", "the rewards card")
  after(1.2)
  shot("c30_card")
  for _ = 1, 3 do U.tap(game, "down"); U.wait(3) end
  after(0.1)
  shot("c31_card_down")
  U.tap(game, "b")
  U.wait(3)
  after(0.1)
  shot("c32_card_next")
  U.tap(game, "a")
  U.wait(3)
  check(X.state().phase == "outro", "Next: the end card")
  after(0.6)
  shot("c40_outro")
  after(0.85)
  shot("c41_iris")
  waitFor(function() return X.state().phase ~= "outro" end, 8000)
  log("after the end card:", tostring(X.state().phase), tostring(X.state().active))
  local A = require("src.core.game3.audio")
  log("music:", table.concat(music, " "))
  log("song now:", tostring(A._currentSong and A._currentSong.id), "fanfare", tostring(A._fanfareActive))
  log("sounds played (" .. #played .. "):", table.concat(played, " "))
  log(("%d failures"):format(fails))
  if X.state().active then X.close() end
  log("done")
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
