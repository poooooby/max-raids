-- Driver (HeartGold / SoulSilver / Black / White): the raids beside WoobleDex on the DS games. The Dynamax
-- marks are WoobleDex's (ones kept here before go over to it), the raids' drops are its items and its Exp.
-- Candies, a Dynamax Crystal in the Bag shows at a den, and a battle offers either Dynamax or a Mega
-- Evolution, Z-Move or Terastallization, never both on R.
--   SHOT_DIR ; PROBE_ONE=1 one screen on Black / White
--   POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold POKEPORT_DRIVER=mods/max_raids/tests/drivers/ds_marks_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local dir = os.getenv("SHOT_DIR") or "."
  local five = game.version == "black" or game.version == "white" or (os.getenv("POKEPORT_GAME") or ""):find("^[bw]") ~= nil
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
  local p
  if five then
    p = dofile("mods/max_raids/tests/drivers/bw_world.lua").start(game, { species = { 6, 143, 503 }, level = 60 })
    if os.getenv("PROBE_ONE") == "1" and game.dualScreen then game.dualScreen = false end
  else
    p = require("src.core.game4.Profile").new(0, "ETHAN")
    p.map, p.x, p.z, p.dir = 33, 661, 403, "left"
    p.starter, p.level, p.delivered, p.eggReturned = 155, 5, true, true
    game.strict, game.title, game.player, game.speedOverride = true, nil, p, 1
    local Roster = require("src.core.game4.battle.Roster")
    p.party = {}
    for i, species in ipairs({ 6, 143, 157 }) do
      Roster.catch(p, Roster.mon(game.cart, { species = species, level = 60, pid = 1000003 * i,
        ivs = { 25, 25, 25, 25, 25, 25 } }), 4)
    end
    game:applyOptions()
    game:place()
    game.fade, game.areaTimer = nil, 0
  end
  U.wait(30)
  local all = game.mods and game.mods.exports or {}
  local M, Dex = all.max_raids, all.national_dex_gen3
  if not check(M ~= nil and Dex ~= nil and type(Dex.dynamax) == "table", "both mods are loaded") then return end
  local Host, R, Dens, X = M._test.gen4, M.raid, M.dens, M._test.gen4Dmax
  local Dx, Marks = Host.dynamax, Dex.dynamax

  -- ------- the marks
  check(Host.dexMarks() == Marks, "the marks asked for are WoobleDex's")
  local function view(i)
    local rec = p.party[i]
    return { species = five and rec.id or rec.species, personality = rec.pid, otId = rec.otId }
  end
  local char, lax, rec = view(1), view(2), p.party[1]
  Marks.setLevel(p.party[2], 7)
  Host.ownMarks.setLevel(char, 4)
  Host.ownMarks.setFactor(char, true)
  Host.ownMarks.setLevel(lax, 2)
  check(Dx.level(char) == 4 and Dx.hasFactor(char), "marks kept here before are still there")
  check(Marks.level(rec) == 4 and Marks.hasFactor(rec) == true, "and WoobleDex has them")
  check(Host.ownMarks.level(char) == 0 and not Host.ownMarks.hasFactor(char), "and only there")
  check(Dx.level(lax) == 7, "of two levels the higher one stays")
  Dx.setLevel(char, 9)
  check(Marks.level(rec) == 9, "a level set by the raids is the one it reads")
  Marks.setLevel(rec, 10)
  check(Dx.level(char) == 10, "a level WoobleDex gives counts in a raid")
  check(Dx.canGigantamax(char) and Dx.gmaxMoveOf(char) == "WILDFIRE", "Charizard Gigantamaxes: " .. tostring(Dx.gmaxMoveOf(char)))
  check(Dx.raidStartLevel(5, function(lo) return lo end) == 6, "a 5-star catch starts at Dynamax Level 6")
  local Rw = R.Rewards or M._test.rewards
  if check(type(Rw) == "table", "the rewards are at hand") then
    local wild = { species = lax.species, personality = 424242, otId = 7 }
    Rw.markDynamax({ stars = 5 }, wild, function(lo) return lo end)
    check(Marks.level({ pid = 424242 }) == 6 and Marks.hasFactor({ pid = 424242 }) == true, "a Gigantamax catch carries both marks")
    -- ------- the drops: every chance made sure
    local Bag = Host.stand["src.core.game3.bag"]
    local Icons = Host.stand["src.ui.game3.bag_chrome"]
    local got = {}
    for _, it in ipairs(Rw.rollItems("CHARIZARD_4", function(lo) return lo end)) do got[it.id] = it.n end
    for _, row in ipairs({ { Marks.ids.DYNAMAX_CANDY, "Dynamax Candy" }, { Marks.ids.DYNAMAX_CRYSTAL, "Dynamax Crystal" },
      { Marks.ids.MAX_MUSHROOMS, "Max Mushrooms" }, { Dex.expCandies.EXP_CANDY_L, "Exp. Candy L" } }) do
      local id = row[1]
      local had = Bag.get(nil, id)
      local dropped = got[id] ~= nil
      Bag.add(nil, id, 1)
      check(dropped and Bag.get(nil, id) == had + 1 and Rw.itemName(id) == row[2] and Icons.iconImage(id) ~= nil,
        ("%s: dropped %s, in the Bag %d -> %d, \"%s\", its picture %s"):format(row[2], tostring(got[id]), had,
          Bag.get(nil, id), Rw.itemName(id), tostring(Icons.iconImage(id) ~= nil)))
    end
  end

  -- ------- the crystal at a den
  Dens.setAwake(true)
  check(R.crystals() >= 1, "the den sees the crystal")
  R.openDen({ x = 1, y = 1, active = true, stars = 4, boss = "CHARIZARD_4", day = Dens.today() })
  U.wait(90)
  shot("k01_crystal")
  check(R.useCrystal() == true, "a crystal calls a legendary Pokemon: " .. tostring(R.current() and R.current().key))
  U.wait(90)
  shot("k02_legend")
  R.close()
  U.wait(60)

  -- ------- the two buttons
  local Battle = require(five and "src.core.game5.Battle" or "src.core.game4.battle.Battle")
  local G = Battle.__ndxPower and Battle.__ndxPower.on and Battle.__ndxPower.on.G
  if not check(G ~= nil, "WoobleDex's changes are in the battles") then return end
  if five then
    p.badges = {}
    for i = 1, 8 do p.badges[i] = true end
    rec.item = G.byId.CHARIZARDITE_X.index
  else
    p.badges = 8
    rec.item = G.byId.CHARIZARDITE_X.index
  end
  for _ = 1, 4 do G.hand() end
  check(G.has("MEGA_RING"), "the Mega Ring")
  local B
  local function open(trainer)
    if five then
      B = game.battle
      game:event(function(g) g:fight("trainer", { trainerId = trainer }) end)
      for _ = 1, 900 do if game.mode == "battle" and B.mode then break end U.wait(1) end
    else
      game:contest("trainer", trainer, function() end)
      U.wait(5)
      B = game.battle
    end
    for i = 1, 6000 do
      if five then
        if B.mode == "commands" then break end
        if i % 8 == 0 then B:press("a") end
      else
        if B.phase == "choose" and not B.transition and not B.anim and not B.panel then break end
        if i % 8 == 0 and B.phase ~= "choose" and not B.anim and not B.transition then B:keypressed("z") end
      end
      U.wait(1)
    end
    for _ = 1, 40 do
      if (five and B.mode or B.menu) == "moves" then break end
      if five then B:press("a") else B:keypressed("z") end
      U.wait(8)
    end
    U.wait(10)
    return (five and B.mode or B.menu) == "moves"
  end
  local function close()
    if five then
      if game.mode == "battle" then B:halt("win") end
      for _ = 1, 900 do if game.mode ~= "battle" and not game.script then break end U.wait(1) end
    else game.battle = nil end
    rec.hp = rec.maxHp
    U.wait(30)
  end
  local function me() return five and B.hero or B.ally end
  local leader, other = 21, 1
  if not five then
    local Trainer = require("src.core.game4.battle.Trainer")
    leader, other = nil, nil
    for i = 1, 700 do
      local ok, class = pcall(Trainer.class, game.cart, i)
      if ok and class == 66 then leader = leader or i
      elseif ok and class and i > 20 and not Trainer.league(class) and not X.RIVALS[class] then other = other or i end
    end
  end
  M._test.dmaxMode("league")
  for _, row in ipairs({ { "a Gym Leader", leader, "league", true }, { "another trainer", other, "league", false },
    { "a Gym Leader with DYNAMAX off", leader, "off", false } }) do
    M._test.dmaxMode(row[3])
    if check(open(row[2]), row[1] .. ": the move list") then
      local theirs = G.shown(B, me())
      check(X.offered(B) == row[4], row[1] .. ": Dynamax " .. (row[4] and "offered" or "not offered"))
      check((theirs ~= nil) == not row[4], row[1] .. ": WoobleDex's button shows " .. tostring(theirs))
      U.tap(game, "r"); U.wait(6)
      local _, picked = G.shown(B, me())
      check(X.picked(B) == row[4] and (picked == true) == not row[4], row[1] .. ": R picks that one alone")
      shot("k1" .. (row[4] and "a_dynamax" or row[3] == "off" and "c_off" or "b_mega"))
    end
    close()
  end
  M._test.dmaxMode(nil)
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
