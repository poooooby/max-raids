-- Driver (Emerald / FireRed / Ruby, with WoobleDex's exports.gimmicks version 3 or later): Dynamax and
-- WoobleDex's Mega Evolution, Z-Moves and Terastallization in one battle, picked with R as a player does.
--   order    Dynamax, back to its size, a Z-Move, then Tera on one Pokemon; each once, nothing after Tera
--   mega     Mega Evolution first: nothing after it, Dynamax neither
--   double   in one turn one Dynamaxes and the other uses a Z-Move; then each has what it has not used
--   primal   a Primal Groudon Dynamaxes: HP and picture through it, its end and a switch
--   PROBE_ONLY=<one of them> ; SHOT_DIR
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/gimmick_rule_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  require("mods.max_raids.tests.drivers.no_companion")()
  local dir = os.getenv("SHOT_DIR") or "."
  local only = os.getenv("PROBE_ONLY")
  if only == "" then only = nil end
  local fails = 0
  local function check(ok, what)
    if not ok then fails = fails + 1 end
    log((ok and "ok   " or "FAIL ") .. what)
    return ok
  end
  local function shot(name) U.shot(game, dir .. "/" .. name .. ".png") end
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  love.window.setMode(960, 640, { resizable = true, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then return check(false, "boot") end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(240)
  local Runtime, Party = require("src.core.game3.runtime"), require("src.core.game3.party")
  local Bag, Items = require("src.core.game3.bag"), require("src.core.game3.items_data")
  local BattleBridge, Battle = require("src.core.game3.battle_bridge"), require("src.core.game3.battle")
  local Ui, Anim = require("src.core.game3.battle.ui"), require("src.core.game3.battle.anim")
  local State, Trainers = require("src.core.game3.battle.state"), require("src.core.game3.scripting.trainers")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local ex = game.mods.exports
  local dex, X = ex.national_dex_gen3, ex.max_raids
  if not check(dex and X and (dex.gimmicks.version or 0) >= 3, "both mods, gimmicks version 3") then return end
  local G, dx, Dm, UI = dex._gimmicks, X.dynamaxButton, X._test.dmax, X._test.dmaxUi
  local s = Runtime.getSession()
  local function sp(n) return C.species.byName["SPECIES_" .. n] end
  local function mv(n) return C.moves.byName["MOVE_" .. n] end
  for _, key in ipairs({ "MEGA_RING", "Z_RING", "TERA_ORB" }) do Bag.add(s.bag, Items.toNumericId(key), 1) end
  Bag.add(s.bag, X._test.band.index, 1)
  X._test.dmaxMode("all")

  local st
  local function scene() return UI.sceneOn() or (G._state.scene and G._state.scene.active()) end
  local function sturdy()
    for _, m in ipairs(st.foeParty or {}) do m.maxHp, m.hp, m.spDef = 999, 999, 999 end
    for id = 0, 3 do
      local b = State.battler(st, id)
      if b and b.mon then
        if b.side == "enemy" then b.mon.maxHp, b.mon.hp, b.mon.spDef = 999, 999, 999 else b.mon.hp = b.mon.maxHp end
      end
    end
  end
  local f, last = 0, 0
  local function toCommand(id)
    for _ = 1, 9000 do
      if Battle.isActive() and Ui._mode == "menu" and Battle._phase == "command" and not Anim.busy() and not scene()
        and (id == nil or (Ui._active or 0) == id) then return true end
      f = f + 1
      if scene() then if f % 40 == 0 then U.tap(game, "b") else U.wait(1) end
      elseif Ui.dialogPending and Ui.dialogPending() and f - last >= 8 then last = f U.tap(game, "a")
      else U.wait(1) end
    end
    return false
  end
  local function moves()
    for _ = 1, 8 do
      if Ui._mode == "moves" then break end
      U.tap(game, "a")
      waitFor(function() return Ui._mode == "moves" end, 40)
    end
    U.wait(10)
    return Ui._mode == "moves"
  end
  local function me(id) return State.battler(st, id or 0) end
  -- (the battle fights with copies of the party: its HP is read off the battler)
  local function maxHp(id) return me(id).mon.maxHp end
  local KINDS = { "mega", "ultra", "z", "tera", "dynamax" }
  local function whyNot(id, kind)
    local u = st.__ndxGimmick
    if u then for k, t in pairs(u.turn) do log(("    %s: turn %s, last used in %s (key %s)"):format(kind, tostring(st.turn), tostring(t), tostring(k))) end end
  end
  local function offers(id)
    local out = {}
    for _, k in ipairs(KINDS) do if G.can(st, me(id), k) then out[#out + 1] = k end end
    return #out > 0 and table.concat(out, " ") or "nothing"
  end
  -- L on to the one named, R to pick it
  local function shown() return (rawget(Ui, "__ndxGimmickUi").U.shown()) end
  local function pick(kind, id)
    for _ = 1, 7 do
      if shown() == kind then break end
      U.tap(game, "l")
      U.wait(5)
    end
    if shown() ~= kind then log("  shown " .. tostring(shown())) return false end
    if G.selected(me(id)) ~= kind then U.tap(game, "r") U.wait(5) end
    return G.selected(me(id)) == kind
  end
  -- R with nothing to pick (on FireRed and LeafGreen it opens the game's Help, put away again)
  local okHelp, Help = pcall(require, "src.ui.game3.help_system")
  local function pressR(name)
    U.tap(game, "r")
    U.wait(5)
    if okHelp and Help.open then
      U.wait(20)
      check(UI.screenOver(), "the giant's energy and the weather keep off the Help screen")
      shot(name)
      Help.close()
      U.wait(20)
    end
  end
  local function use(n)
    Ui._moveIndex = n
    U.wait(2)
    U.tap(game, "a")
    U.wait(15)
    if Ui._mode == "target" then U.tap(game, "a") U.wait(10) end
  end
  local function give(name, item, list, level)
    Party.giveMon(s, dex.slotOf(name) or sp(name), level or 60)
    local m = s.party[#s.party]
    for i, n in ipairs(list) do m.moves[i], m.pp[i] = mv(n), 20; if m.maxPp then m.maxPp[i] = 20 end end
    m.item = item and Items.toNumericId(item) or 0
    dex.dynamax.setLevel(m, 10)
    return m
  end
  local function begin(double)
    local by = C.trainers.byName
    local tid = double and (by.TRAINER_TATE_AND_LIZA_1 or by.TRAINER_TATE_AND_LIZA)
      or by.TRAINER_ROXANNE_1 or by.TRAINER_ROXANNE or by.TRAINER_LEADER_BROCK
    if not tid then return false end
    X._test.dmaxMode("all")
    local ok, err = BattleBridge.start(Runtime._mod, game, Trainers.foeFromId(tid), { wild = false, trainerId = tid })
    if not check(ok == true and toCommand(), "the battle " .. tostring(err or "")) then return false end
    st = Battle.getState()
    st.__mr.foe = false
    local ad = Battle._adapter
    if ad and not ad.probeSaid then
      ad.probeSaid = true
      local push = ad.pushEvent
      ad.pushEvent = function(self, ev, ...)
        if type(ev) == "table" and ev.kind == "msg" then log("    " .. tostring(ev.text):gsub("\n", " / ")) end
        return push(self, ev, ...)
      end
    end
    sturdy()
    return true
  end
  local function leave()
    Battle.abort("run")
    waitFor(function() return not Battle.isActive() end, 900)
    U.wait(40)
  end
  local function turn(n)
    sturdy()
    moves()
    use(n or 3)
    U.wait(20)
    return toCommand()
  end

  if not only or only == "order" then
    s.party = {}
    local z = give("CHARIZARD", "FIRIUM_Z", { "FLAMETHROWER", "SLASH", "GROWL", "WING_ATTACK" })
    local max0 = z.maxHp
    if begin() then
      moves()
      check(offers() == "z tera dynamax", "order: first " .. offers())
      check(pick("dynamax") and dx.picked(me()), "order: L comes to Dynamax, R picks it")
      shot("o1_picked")
      U.tap(game, "r")
      U.wait(5)
      check(not dx.picked(me()) and G.selected(me()) == nil, "order: R once more puts it back")
      check(pick("z") and not dx.picked(me()), "order: one pick at a time")
      check(pick("dynamax") and G._state.sel[me().id] == nil, "order: and on to Dynamax again")
      use(1)
      U.wait(20)
      toCommand()
      check(dx.active(me()) and maxHp() == max0 * 2, ("order: Dynamaxed %d of %d"):format(maxHp(), max0))
      moves()
      check(offers() == "nothing", "order: while a giant " .. offers())
      pressR("o2_help")
      check(G.selected(me()) == nil, "order: R picks nothing")
      shot("o2_giant")
      for _ = 1, 4 do
        if not dx.active(me()) then break end
        turn()
      end
      check(not dx.active(me()) and maxHp() == max0, "order: its own size and HP " .. maxHp())
      moves()
      check(offers() == "z tera", "order: after it " .. offers())
      check(pick("z"), "order: the Z-Move picked")
      sturdy()
      use(1)
      U.wait(20)
      toCommand()
      moves()
      if offers() ~= "tera" then whyNot(0, "tera") end
      check(offers() == "tera", "order: after the Z-Move " .. offers())
      check(pick("tera"), "order: Tera picked")
      use(3)
      U.wait(20)
      toCommand()
      check(dex.gimmicks.changed(st, me()) == "tera", "order: Terastallized")
      moves()
      check(offers() == "nothing" and not dx.can(st, me()), "order: at the end " .. offers())
      shot("o3_tera")
      leave()
      check(s.party[1].maxHp == max0, "order: the save's own HP")
    end
  end

  if not only or only == "mega" then
    s.party = {}
    give("CHARIZARD", "CHARIZARDITE_X", { "FLAMETHROWER", "SLASH", "GROWL", "WING_ATTACK" })
    if begin() then
      moves()
      check(offers() == "mega tera dynamax", "mega: first " .. offers())
      check(pick("mega"), "mega: picked")
      use(3)
      U.wait(20)
      toCommand()
      check(dex.gimmicks.changed(st, me()) == "mega", "mega: Mega Evolved")
      moves()
      check(offers() == "nothing", "mega: then " .. offers())
      local can, why = Dm.can(st, me())
      check(not can and why == "changed", "mega: no Dynamax (" .. tostring(why) .. ")")
      pressR("m1_help")
      check(not dx.picked(me()), "mega: R does nothing")
      shot("m1_mega")
      leave()
    end
  end

  if (not only or only == "double") and (C.trainers.byName.TRAINER_TATE_AND_LIZA_1 or C.trainers.byName.TRAINER_TATE_AND_LIZA) then
    s.party = {}
    give("CHARIZARD", "FIRIUM_Z", { "FLAMETHROWER", "SLASH", "GROWL", "WING_ATTACK" })
    give("BLAZIKEN", "FIRIUM_Z", { "FLAMETHROWER", "SLASH", "GROWL", "BULK_UP" })
    if begin(true) then
      moves()
      check(pick("dynamax", 0), "double: the first picks Dynamax")
      use(1)
      check(toCommand(2) and moves(), "double: the second's turn to choose")
      check(offers(2) == "z tera dynamax", "double: the second has all its own: " .. offers(2))
      check(pick("z", 2) and dx.picked(me(0)), "double: it picks a Z-Move, the first's Dynamax kept")
      shot("d1_second")
      local used = false
      use(1)
      waitFor(function() used = used or (G._state.scene and G._state.scene.active()) return used end, 6000)
      toCommand()
      check(dx.active(me(0)) and not dx.active(me(2)), "double: the first a giant, the second not")
      shot("d2_after")
      sturdy()
      moves()
      check(offers(0) == "nothing", "double: the giant has nothing: " .. offers(0))
      use(3)
      check(toCommand(2) and moves(), "double: the second again")
      if offers(2) ~= "tera dynamax" then whyNot(2, "tera") end
      check(offers(2) == "tera dynamax", "double: its Z-Move spent, by itself: " .. offers(2))
      check(pick("dynamax", 2), "double: now its Dynamax")
      use(3)
      U.wait(20)
      toCommand()
      check(dx.active(me(0)) and dx.active(me(2)), "double: both giants")
      shot("d3_both")
      leave()
    end
  end

  if not only or only == "primal" then
    s.party = {}
    local g = give("GROUDON", "RED_ORB", { "EARTHQUAKE", "SLASH", "BULK_UP", "PROTECT" })
    give("BLAZIKEN", nil, { "FLAMETHROWER", "SLASH", "GROWL", "BULK_UP" })
    if begin() then
      check(dex.gimmicks.changed(st, me()) == "primal", "primal: Groudon came in Primal")
      local max0, form = maxHp(), me().species
      shot("p1_primal")
      moves()
      check(offers():find("dynamax") ~= nil, "primal: offered " .. offers())
      check(pick("dynamax"), "primal: Dynamax picked")
      use(3)
      U.wait(20)
      toCommand()
      check(dx.active(me()) and maxHp() == max0 * 2 and me().species == form,
        ("primal: a giant, still Primal, %d of %d"):format(maxHp(), max0))
      U.wait(30)
      shot("p2_giant")
      -- (called back, then out again)
      sturdy()
      Ui._pendingCommand = { kind = "switch", user = "player", slot = 2 }
      Ui._mode = "none"
      U.wait(20)
      toCommand()
      local copy = st.playerParty[1]
      check(copy.maxHp == max0 and not dx.active(me()), "primal: called back, its own HP " .. copy.maxHp)
      sturdy()
      Ui._pendingCommand = { kind = "switch", user = "player", slot = 1 }
      Ui._mode = "none"
      U.wait(20)
      toCommand()
      check(me().species == form and maxHp() == max0, "primal: out again, Primal, its own HP")
      U.wait(30)
      shot("p3_back")
      moves()
      check(not dx.can(st, me()), "primal: once a battle")
      leave()
      check(s.party[1].maxHp == max0 and s.party[1].species == g.species, "primal: the save's own HP")
      -- (again, to its end after three turns)
      begin()
      moves()
      pick("dynamax")
      use(3)
      U.wait(20)
      toCommand()
      for _ = 1, 4 do
        if not dx.active(me()) then break end
        turn(4)
      end
      check(not dx.active(me()) and maxHp() == max0 and me().species == form, "primal: its end, still Primal " .. maxHp())
      U.wait(30)
      shot("p4_end")
      leave()
    end
  end
  log(fails == 0 and "PASS" or "FAILURES: " .. fails)
end

return function(game)
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    print("[driver]", table.concat(parts, " "))
    io.stdout:flush()
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("FAIL ERROR", tostring(err)) end
  love.event.quit()
end
