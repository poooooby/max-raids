-- Driver: the raid's screens (src/raid_look.lua, src/raid_pad.lua) used as a player does, on a wide
-- window or an upright one (SHOT_W x SHOT_H, 1280 x 720): every button tapped where it is drawn, the
-- D-pad over each menu, statuses the raid gave (never lent to a draw), and what a frame costs in each
-- (the median draw, its Lua garbage with the collector stopped). Shots k01 .. k12.
--   SHOT_DIR=<dir> SHOT_W=540 SHOT_H=1170 POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/look_probe.lua love .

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
  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  local function check(ok, what) log((ok and "ok   " or "FAIL ") .. what); return ok end
  local W, H = tonumber(os.getenv("SHOT_W")) or 1280, tonumber(os.getenv("SHOT_H")) or 720
  love.window.setMode(W, H, { resizable = true, highdpi = true, vsync = 0 })
  U.wait(4)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then log("FAIL boot"); return end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(60)
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local s0 = require("src.core.game3.runtime").getSession()
  s0.party = {}
  local Party, Bag = require("src.core.game3.party"), require("src.core.game3.bag")
  for _, sp in ipairs({ "SPECIES_SWAMPERT", "SPECIES_GARDEVOIR", "SPECIES_METAGROSS", "SPECIES_SALAMENCE" }) do
    Party.giveMon(s0, C:require("species", sp), 70)
  end
  for _, it in ipairs({ "ITEM_POKE_BALL", "ITEM_GREAT_BALL", "ITEM_ULTRA_BALL", "ITEM_MASTER_BALL" }) do
    Bag.add(s0.bag, C:id("items", it), 5)
  end
  local X = game.mods.exports.max_raids
  local R, Pad = X.raid, X._test.pad
  local tall = H > W
  check(R.Look ~= nil, "the look is made")
  R.openDen({ active = true, boss = "CHARIZARD_4", stars = 4, x = 0, y = 0 })
  U.wait(60)
  R.denStart()
  waitFor(function() return X.state().phase == "command" and not R.current().say end, 20000)
  U.wait(40)
  local function cmd() return R.current() and R.current().cmd end
  -- a real touch at the middle of a hit box, moved by the band as the screen draws it
  local function touch(t, what, band)
    if not check(t and t.w and t.w > 0, what .. ": placed") then return end
    local x, y = t.x + t.w / 2, t.y + t.h / 2 + (band or R.current().uiBand or 0)
    check(x > 0 and x < W and y > 0 and y < H, what .. ": on the screen")
    love.touchpressed("probe", x, y, 0, 0, 1); U.wait(2)
    love.touchreleased("probe", x, y, 0, 0, 1); U.wait(4)
  end
  local function cost(name)
    U.wait(30)
    local G, ts = love.graphics, {}
    collectgarbage(); collectgarbage("stop")
    local m0
    for i = 1, 40 do
      if i == 11 then m0 = collectgarbage("count") end
      local t0 = love.timer.getTime()
      G.push("all"); R.draw(G, W, H); G.pop()
      ts[i] = (love.timer.getTime() - t0) * 1000
    end
    local kb = (collectgarbage("count") - m0) / 30
    collectgarbage("restart")
    table.sort(ts)
    log(("cost %-9s draw %.2f ms (worst %.2f), %.2f KB a frame"):format(name, ts[20], ts[40], kb))
    check(kb < 12, name .. ": little garbage a frame")
  end
  local W2 = Pad.where

  -- ---- the commands
  check(cmd().menu == "main", "the commands")
  shot("k01_commands"); cost("commands")
  if tall then
    U.tap(game, "down"); U.wait(2); check(cmd().cursor == 2, "down from Fight: Bag")
    U.tap(game, "right"); U.wait(2); check(cmd().cursor == 3, "right from Bag: Run")
    U.tap(game, "up"); U.wait(2); check(cmd().cursor == 1, "up from Run: Fight")
  end
  -- ---- the moves
  touch(W2.fight, "Fight"); check(cmd().menu == "moves", "a tap on Fight: the moves")
  U.wait(30); shot("k02_moves"); cost("moves")
  if tall then
    U.tap(game, "right"); U.wait(2); check(cmd().cursor == 2, "right from move 1: move 2")
    U.tap(game, "down"); U.wait(2); check(cmd().cursor == 4, "down from move 2: move 4")
    U.tap(game, "left"); U.wait(2); check(cmd().cursor == 3, "left from move 4: move 3")
    U.tap(game, "up"); U.wait(2); check(cmd().cursor == 1, "up from move 3: move 1")
  end
  if check(cmd().canDmax, "Dynamax is offered") then
    touch(W2.dynamax, "DYNAMAX"); check(cmd().dmax == true, "a tap on DYNAMAX picks it")
    U.wait(30); shot("k03_dynamax"); cost("max moves")
    touch(W2.dynamax, "DYNAMAX again"); check(not cmd().dmax, "and puts it back")
  end
  touch(W2.back, "Back"); check(cmd().menu == "main", "a tap on Back: the commands")
  -- ---- the pouch and whom it is for
  touch(W2.bag, "Bag"); check(cmd().menu == "items", "a tap on Bag: the pouch")
  U.wait(30); shot("k04_pouch"); cost("pouch")
  R.current().members[1].b.down = 1       -- (the first one out: the target screen's own fainted card)
  for i = 1, 4 do
    local row = cmd().moveList[i]
    if row and row.live ~= false and cmd().menu == "items" then touch(W2["move" .. i], "an item") end
  end
  if check(cmd().menu == "target", "an item asks whom") then
    local row = cmd().moveList[cmd().cursor]
    check(row and row.live ~= false, "the cursor starts on one it can be used on (" .. tostring(cmd().cursor) .. ")")
    U.wait(30); shot("k05_target"); cost("targets")
    touch(W2.back, "Back"); check(cmd().menu == "items", "Back from the targets: the pouch")
  end
  R.current().members[1].b.down = nil
  touch(W2.back, "Back"); check(cmd().menu == "main", "Back: the commands")
  -- ---- statuses, the raid's own
  local codes = { "BRN", "PAR", "TOX", "SLP" }
  for i, code in ipairs(codes) do R.current().members[i].b.status = code end
  R.current().boss.confused = 3
  U.wait(6)
  for i, code in ipairs(codes) do check(R.statusOf(R.current().members[i].b) == code, "status over card " .. i .. ": " .. code) end
  check(R.statusOf(R.current().boss) == "CNF", "the boss's confusion over its plate")
  shot("k06_status"); cost("statuses")
  R.current().boss.confused = nil
  -- (in the turn a status shows with its event, not before: the battlers hold the turn's end)
  for i = 1, 4 do R.current().members[i].b.status = nil end
  U.wait(2)
  local n = 0
  while X.state().phase == "command" and n < 8 do n = n + 1; R.choose("fight"); R.choose("move1"); if cmd() and cmd().menu == "target" then R.choose("move" .. cmd().cursor) end; U.wait(2) end
  check(X.state().phase == "battle", "the turn plays")
  local early, told = false, {}
  waitFor(function()
    local c = R.current()
    if not (c and c.events) or X.state().phase ~= "battle" then return true end
    local e = c.events[c.evI]
    if e and e.kind == "status" and e.status then told[e.who] = true end
    for i = 1, 4 do local b = c.members[i].b; if b.codeShown and not told[b] and b.codeShown ~= "CNF" then early = true end end
    return false
  end, 6000)
  check(not early, "no status shows before its event")
  waitFor(function() return X.state().phase ~= "battle" end, 20000)
  -- ---- Yes / No
  waitFor(function() return X.state().phase == "command" and not R.current().say end, 6000)
  U.wait(30)
  touch(W2.run, "Run"); waitFor(function() return X.state().ask == "yesno" end, 600)
  U.wait(70); shot("k07_leave"); cost("yes / no")
  if tall then
    local c0 = cmd().cursor
    U.tap(game, c0 == 1 and "right" or "left"); U.wait(2); check(cmd().cursor ~= c0, "left / right between Yes and No")
  end
  touch(W2.move2, "No"); check(X.state().phase == "command", "No: the commands again")
  -- ---- the catch
  R.current().sim.over = "win"
  R.startCatch(); U.wait(70); shot("k08_catch"); cost("catch")
  local K = R.catchWhere
  touch(K.catch, "Catch"); check(cmd() and cmd().menu == "ballbox", "a tap on Catch: the ball box")
  U.wait(30); shot("k09_balls"); cost("ball box")
  local b0 = cmd().ball
  touch(K.right, "the right arrow"); check(cmd().ball ~= b0, "it goes to the next ball")
  touch(K.left, "the left arrow"); check(cmd().ball == b0, "and back")
  if tall then
    touch(K.back, "Back"); check(cmd().menu == "catchq", "a tap on Back: the choice")
    touch(K.catch, "Catch")
  end
  touch(K.use, "Use"); check(X.state().phase == "throw", "a tap on Use throws it")
  waitFor(function() return X.state().phase == "rewards" end, 9000)
  U.wait(110); shot("k10_card"); cost("card")
  check(R.cardWhere.rows[1] ~= nil, "the card's rows are placed")
  touch(R.cardWhere.next, "Next", 0); check(X.state().phase ~= "rewards", "a tap on Next goes on")
  U.wait(50); shot("k11_end")
  waitFor(function() return not X.state().active end, 3000)
  check(not X.state().active, "the raid closes")
end

return function(game)
  local fails = 0
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    if line:sub(1, 4) == "FAIL" then fails = fails + 1 end
    print("[driver] " .. line)
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("FAIL DRIVER ERROR: " .. tostring(err)) end
  log(fails == 0 and "PASS" or ("%d failures"):format(fails))
  love.event.quit()
end
