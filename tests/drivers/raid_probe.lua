-- Driver: a Max Raid opened straight from the field (no den yet): the intro's shots, the commands,
-- then Run.
-- Gives a party of four (a National Dex Gen 4+ species among them), opens PROBE_BOSS (default
-- CHARIZARD_4), shoots the close-up, the pull back, the roar, "appeared!", over the first member's
-- shoulder; walks the commands (a pick, the selection moving, B back, all four in, the next
-- turn: r07-r10; Pokemon's summary and B out of it: r11-r12); then taps Run on the pad and checks the layer and the boss's sheet are gone.
--   SHOT_DIR=<dir> SHOT_W=1280 SHOT_H=720 POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/raid_probe.lua love .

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
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local Pokemon = require("src.core.game3.pokemon")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local s0 = Runtime.getSession()
  if s0 and #(s0.party or {}) == 0 then
    Party.giveMon(s0, C:require("species", "SPECIES_TORCHIC"), 30)
    Party.giveMon(s0, C:require("species", "SPECIES_ZIGZAGOON"), 30)
    local lucario = Pokemon.speciesFromNational and Pokemon.speciesFromNational(448)
    log("Lucario's slot (National Dex Gen 3):", tostring(lucario))
    if lucario then Party.giveMon(s0, lucario, 30) end
    Party.giveMon(s0, C:require("species", "SPECIES_RALTS"), 30)
  end
  -- balls for the catch (PROBE_FULL)
  local Bag = require("src.core.game3.bag")
  if s0 and s0.bag then
    pcall(Bag.add, s0.bag, C:id("items", "ITEM_POKE_BALL"), 5)
    pcall(Bag.add, s0.bag, C:id("items", "ITEM_GREAT_BALL"), 2)
  end
  U.wait(30)
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil, "max_raids is loaded") then return end
  local key = os.getenv("PROBE_BOSS") or "CHARIZARD_4"
  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  local TCb = package.loaded["src.core.TouchControls"]
  local before
  if type(TCb) == "table" then before = TCb.enabled end
  log("engine touch pad before the raid: enabled", tostring(before))
  -- PROBE_MOVE_INFO=basic|full|off: the MOVE INFO option for the run
  if os.getenv("PROBE_MOVE_INFO") then X._test.moveInfo(os.getenv("PROBE_MOVE_INFO")) end
  local ok, why = X.open(key)
  check(ok == true, "the raid opens: " .. tostring(why))
  local Stack = require("src.ui.game3.stack")
  check(Stack.has and Stack.has("max_raids"), "its layer is up")
  log("song:", tostring(X.state().song))
  for _, at in ipairs({ { 0.6, "r01_close" }, { 2.5, "r02_pullback" }, { 3.75, "r03_roar" }, { 4.15, "r04a_typing" },
    { 5.2, "r04_appeared" }, { 7.6, "r05_member" } }) do
    waitFor(function() return (X.state().t or 0) >= at[1] end, 6000)
    shot(at[2])
  end
  check(X.state().phase == "command", "the intro hands over to the commands")
  do
    -- the trail of phase changes: the last one intro -> command, when the phase began
    local tr = X.state().trail or {}
    local last = tr[#tr]
    check(last and last.kind == "phase" and last.from == "intro" and last.to == "command" and X.state().phaseT == last.t,
      ("the trail ends intro -> command at phaseT (%s)"):format(last and (tostring(last.from) .. " -> " .. tostring(last.to)) or "empty"))
  end
  -- the engine's touch pad stands down while the raid's pad is on the main screen
  local okTC, TC = pcall(require, "src.core.TouchControls")
  if okTC and type(TC) == "table" then
    log("engine touch pad during the raid: enabled", tostring(TC.enabled))
    check(TC.enabled == false, "the engine's touch pad is hidden during the raid")
  end
  -- the commands: each member in turn, the selection moving, B stepping back
  local R = X.raid
  -- every sound effect asked of the game, logged at the end
  local played = {}
  do
    local A = require("src.core.game3.audio")
    local orig = A.playSe
    A.playSe = function(id, o) played[#played + 1] = tostring(id); return orig(id, o) end
  end
  local function after(s) local t0 = X.state().t or 0; waitFor(function() return (X.state().t or 0) >= t0 + s end, 6000) end
  -- PROBE_GMAX=1: the boss uses its G-Max move every turn (for the look)
  if os.getenv("PROBE_GMAX") == "1" and R.current() and R.current().boss then
    R.current().boss.script = { { kind = "gmax", every = 1, from = 1 } }
  end
  local st = X.state()
  check(st.turn == 1 and st.actor == 1 and st.chosen == 0, ("turn 1, the first member choosing (turn %s actor %s chosen %s)")
    :format(tostring(st.turn), tostring(st.actor), tostring(st.chosen)))
  after(0.3)
  shot("r07_cmd_first")
  U.tap(game, "down")
  U.wait(4)
  check(X.state().cursor == 2, "down moves the selection to Pokemon")
  shot("r08_cmd_cursor")
  U.tap(game, "up")
  U.wait(2)
  U.tap(game, "a")
  U.wait(4)
  check(X.state().menu == "moves" and X.state().actor == 1, "A on Fight opens the moves")
  after(0.3)
  shot("r09a_moves")
  do
    -- how each move does on the boss, as its button shows it
    local cur = R.current()
    for i, row in ipairs(cur and cur.cmd and cur.cmd.moveList or {}) do
      log(("move %d %s: eff %s, shown %s"):format(i, tostring(row.name), tostring(row.eff),
        tostring(row.effWord or (row.eff and X._test.pad and X._test.pad.EFF_WORD and X._test.pad.EFF_WORD[row.eff]))))
    end
  end
  U.tap(game, "a")
  U.wait(4)
  check(X.state().actor == 2 and X.state().chosen == 1, "A on a move: the second member's turn")
  after(0.8)
  shot("r09_cmd_second")
  U.tap(game, "b")
  U.wait(4)
  check(X.state().actor == 1 and X.state().chosen == 0, "B steps back to the first, its pick undone")
  local function pick() R.choose("fight"); R.choose("move1") end
  pick(); pick(); pick()
  after(0.8)
  check(X.state().actor == 4 and X.state().chosen == 3, "three in, the fourth choosing")
  shot("r10_cmd_fourth")
  pick()
  check(X.state().phase == "battle", "all four in: the turn is fought")
  -- the turn's events, logged; shots as the first move lands and as the first hit drains a bar
  local cur = R.current()
  for i, e in ipairs(cur and cur.events or {}) do
    log(("  event %d %s %s%s"):format(i, e.kind, e.text or "", e.amount and (" -" .. e.amount .. " -> " .. tostring(e.hp)) or ""))
  end
  local bossHp0 = cur and cur.boss and cur.boss.mon.hp
  waitFor(function() local c = R.current(); return not c or (c.events and c.evI >= 1) end, 6000)
  after(0.4)
  shot("r10a_turn_use")
  -- the boss's move: the camera on it and whom it falls on (one member, or all four)
  local function bossUses()
    local c = R.current()
    local e = c and c.events and c.events[c.evI]
    return not c or not c.events or (e and e.kind == "use" and e.who.boss)
  end
  if waitFor(bossUses, 6000) and R.current() and R.current().events then
    local c = R.current()
    log("  the boss's move falls on members:", table.concat(R.targetsAhead(c.evI), " "))
    after(0.6)
    shot("r10e_boss_move")
    -- its look: mid-flight and at the impact (a G-Max move: the charge, then the blow)
    local cm = R.current()
    local mv = cm and cm.events and cm.events[cm.evI] and cm.events[cm.evI].move
    log("  the boss's move:", mv and mv.name, mv and mv.key, mv and mv.isGmax and "G-Max" or "")
    after(mv and mv.isGmax and 0.9 or 0.5)
    shot("r10f_move_a")
    after(mv and mv.isGmax and 1.3 or 0.45)
    shot("r10g_move_b")
    after(0.4)
    shot("r10h_move_c")
  end
  waitFor(function() local c = R.current(); local e = c and c.events and c.events[c.evI]; return not c or (e and e.kind == "damage") end, 6000)
  after(0.3)
  shot("r10b_turn_hit")
  -- a member hit (its row at the top left, the boss's block away)
  local function memberHit()
    local c = R.current()
    local e = c and c.events and c.events[c.evI]
    return not c or not c.events or (e and e.kind == "damage" and e.target and not e.target.boss)
  end
  if waitFor(memberHit, 6000) and R.current() and R.current().events then
    after(0.3)
    shot("r10d_member_hit")
  end
  waitFor(function() return not X.state().active or X.state().phase == "command" end, 20000)
  if not X.state().active then
    log("the raid ended in its first turn")
  else
    st = X.state()
    check(st.turn == 2 and st.actor ~= nil and st.chosen == 0, ("then the next turn's commands (turn %s actor %s)"):format(tostring(st.turn), tostring(st.actor)))
    after(0.8)
    -- the boss's status tag (PROBE_TAG=BRN etc.: set for the shot)
    local tag = os.getenv("PROBE_TAG")
    if tag and R.current() and R.current().boss then R.current().boss.status = tag end
    shot("r10c_turn2")
    -- one member's pick in, then the Bag for the next: the pouch, then whom to use it on; B back out of both
    pick()
    after(0.8)
    R.choose("bag")
    U.wait(4)
    check(X.state().menu == "items", "Bag opens the pouch")
    after(0.2)
    shot("r13_bag")
    R.choose("move1")
    U.wait(4)
    check(X.state().menu == "target", "a Potion asks whom it is for")
    after(0.2)
    shot("r14_target")
    U.tap(game, "b")
    U.wait(3)
    U.tap(game, "b")
    U.wait(3)
    check(X.state().menu == "main", "B back out of both")
    -- the barrier's pills (three of five standing, for the shot)
    local cb = R.current() and R.current().boss
    if cb then
      cb.shieldShown = { left = 3, max = 5 }
      U.wait(3)
      shot("r15_shield")
    end
    -- PROBE_FULL=1: play the raid to its end (every member's first move with PP), the words hurried
    if os.getenv("PROBE_FULL") == "1" then
      local turns = 0
      -- the party's own Torchic one level short of evolving (its raid copy stays as it was): the
      -- raid's Exp levels it, and it evolves after the raid
      local c0 = R.current()
      local tor = c0 and c0.members[1] and c0.members[1].orig
      if tor then
        local SD = require("src.core.game3.summary_data")
        tor.level = 15
        tor.exp = SD.expForLevel(Pokemon.growthRate(Pokemon.speciesOf(tor)), 16) - 10
        Pokemon.applyStats(tor)
        log("the party's Torchic set to Lv 15")
      end
      -- the party's Lucario (no evolution) one level short of learning a move (it knows four: the
      -- forget prompt)
      local zig = c0 and c0.members[3] and c0.members[3].orig
      if zig then
        local SD = require("src.core.game3.summary_data")
        local sp = Pokemon.speciesOf(zig)
        for lv = 31, 99 do
          if #Pokemon.movesLearnedAt(sp, lv) > 0 then
            zig.level = lv - 1
            zig.exp = SD.expForLevel(Pokemon.growthRate(sp), lv) - 10
            Pokemon.applyStats(zig)
            log("the party's Lucario set to Lv", lv - 1, "(learns at", lv .. ")")
            break
          end
        end
      end
      local yesnos = 0
      local afterShots = 0
      while X.state().active and turns < 40 do
        if X.state().phase == "command" then
          local c = R.current()
          local m = c.members[c.cmd.actor]
          local slot = 1
          for k, mv in ipairs(m.b.moves) do if (mv.pp or 0) > 0 then slot = k; break end end
          R.choose("fight"); R.choose("move" .. slot)
          if X.state().phase == "battle" then
            turns = turns + 1
            for _, e in ipairs(R.current().events or {}) do if e.text then log(("  t%d %s"):format(turns, e.text)) end end
          end
        elseif X.state().phase == "battle" then
          R.playEvents(true)
        elseif X.state().phase == "catch" then
          -- the catch: the choice, then a throw of the first ball
          local before = #(Runtime.getSession().party or {})
          log("catch: rows", #R.current().cmd.moveList, "-", R.current().say)
          shot("r20_catch")
          check(R.pickBall(1), "a ball thrown")
          after(1.0)
          shot("r21a_throw_in")
          after(1.4)
          shot("r21_throw")
          after(1.3)
          shot("r21b_wobble")
          after(2.0)
          shot("r21c_caught")
          waitFor(function() return X.state().phase ~= "throw" end, 30000)
          local caught = X.state().caught
          log("caught:", tostring(caught), "party", before, "->", #(Runtime.getSession().party or {}))
          if caught then check(#(Runtime.getSession().party or {}) == before + 1, "the caught Pokemon joins the party") end
          local out = X.state().rewards
          check(X.state().phase == "rewards" and out ~= nil, "the rewards card")
          for _, it in ipairs(out and out.items or {}) do log("  item", it.name, it.n) end
          for _, tm in ipairs(out and out.team or {}) do
            log(("  %s +%d Exp, Lv %s -> %s, +%d EVs, learned %s"):format(tm.name, tm.exp or 0, tostring(tm.from), tostring(tm.to),
              tm.evs or 0, table.concat(tm.learned or {}, ",")))
          end
          after(0.6)
          shot("r22_rewards")
          U.tap(game, "a")
          U.wait(10)
        elseif X.state().phase == "after" then
          -- after the raid: the evolution scene (the raid aside), the band's words, Yes / No (No)
          local st2 = X.state()
          if st2.aside then
            if afterShots < 1 then U.wait(60); shot("r23_evolution"); afterShots = 1 end
            U.tap(game, "a")
            U.wait(8)
          elseif st2.ask then
            local cur = R.current()
            if cur and cur.say and not cur.loggedSay then
              cur.loggedSay = true
              log("  after:", st2.ask, cur.say)
              if afterShots < 2 then after(0.5); shot("r24_after_words"); afterShots = 2 end
            end
            if st2.ask == "yesno" then
              if yesnos == 0 then shot("r25_yesno") end
              -- No to deleting a move, then Yes to stop learning it
              yesnos = yesnos + 1
              R.answer(yesnos % 2 == 0)
            elseif R.answer() and cur then
              cur.loggedSay = nil
            end
          end
        end
        U.wait(1)
      end
      log("full raid: turns", turns, "active after", tostring(X.state().active))
      local party = Runtime.getSession().party or {}
      for i, pm in ipairs(party) do log("  party", i, Pokemon.displayName(pm), "Lv", pm.level) end
      check(not X.state().active, "the raid ends (won, or blown out)")
      return log(("%d failures"):format(fails))
    end
  end
  -- Run on the pad: a touch (PROBE_TOUCH=1) or a click; it asks, and Yes blows the party out
  local w = X._test.pad.where.flee
  do
    -- (where the pad is: the second screen - a display or the desktop companion - or Kanto Gear's
    -- look in its rect on the main window leave the main screen's pills undrawn)
    local S2 = X._test.screen2
    local GP = X._test.gearPad and X._test.gearPad()
    log(("  the pad: second screen %s, the Gear's look on the main window %s"):format(
      tostring(S2 and S2.state and S2.state.on), tostring(GP and GP.rect and GP.rect.on)))
  end
  if check(w and w.w, "the pad's Run is placed") then
    local x, y = w.x + w.w / 2, w.y + w.h / 2 + (R.current().uiBand or 0)   -- (an upright screen: Rd.uiBox)
    if os.getenv("PROBE_TOUCH") == "1" then
      love.touchpressed("probe", x, y, 0, 0, 1); U.wait(2); love.touchreleased("probe", x, y, 0, 0, 1); U.wait(4)
    else
      love.mousepressed(x, y, 1, false, 1); U.wait(2); love.mousereleased(x, y, 1, false, 1); U.wait(4)
    end
    check(X.state().phase == "leaveq", "Run asks to leave the den")
    waitFor(function() return X.state().ask == "yesno" end, 300)
    R.answer(true)
    U.wait(4)
    check(X.state().phase == "blown", "Yes: blown out of the den")
    waitFor(function() return not X.state().active end, 1200)
    check(not X.state().active, "the raid closes after the gust")
  end
  if X.state().active then X.close() end
  U.wait(10)
  check(not X.state().active, "closed")
  check(not (Stack.has and Stack.has("max_raids")), "the layer is gone")
  check(X.state().loaded == nil, "the boss's sheet released")
  U.wait(4)
  if okTC and type(TC) == "table" then
    log("engine touch pad after: enabled", tostring(TC.enabled))
    check(TC.enabled == before, "the engine's touch pad is back as it was")
  end
  shot("r06_field")
  log("sounds played (" .. #played .. "):", table.concat(played, " "))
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
