-- The raid's pad in Kanto Gear's look on the second screen (src/gear_raid_view.lua): the Gear's
-- options stood in for (DISPLAY MODE separate, PROBE_THEME - hgss | hgss_dark | cgear | cgear_dark -,
-- PROBE_VIEW gear | full), the display stood in for (its frames saved, taps queued at the Gear's
-- 240 x 216 pixels). The root, Fight, DYNAMAX on and off, Back, the Bag, a move for each of the four,
-- the turn's words, the catch's words, Catch / Don't Catch, the ball box, a ball tapped and thrown.
-- Frames g<nn>_<theme>_<view>_*.png. PROBE_MODE combined | phone (no second display): the window split
-- as the Gear splits it, the raid in its game rect and the Gear's view in its rect - window shots,
-- taps through the engine's pointer path.
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/gear_raid_probe.lua love .

local function body(game, log)
  local U = require("tests.drivers.util")
  require("mods.max_raids.tests.drivers.no_companion")()
  local dir = os.getenv("SHOT_DIR") or "/tmp/max_raids"
  local theme = os.getenv("PROBE_THEME") or "hgss"
  local view = os.getenv("PROBE_VIEW") or "gear"
  local mode = os.getenv("PROBE_MODE") or "separate"
  local onMain = mode ~= "separate"
  local tag = theme .. "_" .. view .. (onMain and ("_" .. mode) or "")
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  love.window.setMode(tonumber(os.getenv("SHOT_W")) or 1280, tonumber(os.getenv("SHOT_H")) or 720,
    { resizable = true, highdpi = true, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then log("FAIL boot"); return end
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
  for _, k in ipairs({ "ITEM_POKE_BALL", "ITEM_GREAT_BALL", "ITEM_ULTRA_BALL" }) do
    pcall(Bag.add, s0.bag, C:id("items", k), 5)
  end
  U.wait(30)
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not X then log("FAIL max_raids is not loaded"); return end
  local fails = 0
  local function check(c, what) if not c then fails = fails + 1 end; log((c and "ok   " or "FAIL ") .. what) end
  -- (PROBE_LANG: the raid's language for the run, put back after)
  local lang = os.getenv("PROBE_LANG")
  local langWas = lang and X.language and X.language() or nil
  if lang then
    check(X.setLanguage(lang) == lang, "language " .. lang)
    tag = tag .. "_" .. lang
  end
  X._test.gearOptions({ display_mode = mode, theme_v3 = theme, battle_view = view })
  local GV = X._test.gearView and X._test.gearView()
  check(GV ~= nil and GV.ready() ~= nil, "the Gear's look is ready")
  if not (GV and GV.ready()) then return end
  local H = X._test.gearSkin().skin()
  local S2 = X._test.screen2
  local queue, last, pushes, size = {}, nil, 0, nil
  S2.bridge = {
    detected = function() return not onMain end, available = function() return true end,
    setEnabled = function() end,
    push = function(data, w, h) pushes = pushes + 1; last = data:clone(); size = w .. "x" .. h; return true end,
    pollTouch = function() return table.remove(queue, 1) end,
  }
  local ok, why = X.open(os.getenv("PROBE_BOSS") or "CHARIZARD_4")
  log("open:", tostring(ok), tostring(why))
  local R = X.raid
  local function after(s)
    local t0 = X.state().t or 0
    waitFor(function() return (X.state().t or 0) >= t0 + s end, 8000)
  end
  local GP = X._test.gearPad and X._test.gearPad()
  local function frame(name)
    if onMain then
      U.wait(3)
      log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING")
      return
    end
    local t0 = pushes
    waitFor(function() return pushes >= t0 + 2 end, 600)
    if last then
      -- (saved at 4x, nearest, to be looked at)
      local w, h = last:getWidth(), last:getHeight()
      local big = love.image.newImageData(w * 4, h * 4)
      big:mapPixel(function(x, y) return last:getPixel(math.floor(x / 4), math.floor(y / 4)) end)
      local f = io.open(dir .. "/" .. name .. ".png", "wb")
      if f then f:write(big:encode("png"):getString()); f:close() end
      log("frame", name, size)
    else
      log("FAIL no frame", name)
    end
  end
  local function tapAt(x, y)
    if onMain then
      local rc = GP and GP.rect
      if not (rc and rc.on) then log("FAIL the Gear pad is not on the window") fails = fails + 1 return end
      local wx, wy = rc.x + x * rc.k, rc.y + y * rc.k
      game:pointerEvent("pressed", "mouse", "mouse", wx, wy)
      U.wait(2)
      game:pointerEvent("released", "mouse", "mouse", wx, wy)
      U.wait(4)
      return
    end
    x, y = math.floor(x), math.floor(y)
    queue[#queue + 1] = ("down,%d,%d"):format(x, y)
    queue[#queue + 1] = ("up,%d,%d"):format(x, y)
  end
  local full = view == "full"
  local function tapRoot(id)
    local at = full and ({ fight = 1, pokemon = 2, bag = 3, run = 4 })[id] or nil
    if at then
      local a = H.fullBattleActions[at]
      return tapAt(a.x + a.w / 2, a.y + a.h / 2)
    end
    local pts = { fight = { 120, 80 }, pokemon = { 200, 170 }, bag = { 40, 170 }, run = { 120, 185 } }
    tapAt(pts[id][1], pts[id][2])
  end
  local function tapMove(k)
    local rc = full and H.fullBattleActions[k] or H.battleMoveRects[k]
    tapAt(rc.x + rc.w / 2 - 10, rc.y + rc.h / 2 + 8)
  end
  local function tapChoice(k)
    local model = X._test.gearSkin().pages.choice.model({}, { "a", "b" }, { "p" }, nil)
    local e = model.entries[k]
    tapAt(e.x + e.w / 2, e.y + e.h / 2)
  end
  local function bagRow(k) return (H.battleBagOffsetY or 0) + 66 + (k - 1) * 33 + 15 end
  local function menu() return R.current() and R.current().cmd and R.current().cmd.menu end

  if not waitFor(function() return X.state().phase == "command" and not R.current().say end, 20000) then log("FAIL no commands"); return end
  after(0.3)
  frame("g01_" .. tag .. "_root")
  if onMain then
    check(GP and GP.split.on and GP.rect.on, "the window split as the Gear's, the pad in its rect")
    check(pushes == 0, "nothing pushed to a second screen")
    if GP then
      local g, r = GP.split.game, GP.split.gear
      log(("  game %d,%d %dx%d  gear %d,%d %dx%d  frame x%.2f"):format(g.x, g.y, g.w, g.h, r.x, r.y, r.w, r.h, GP.rect.k))
    end
  else
    check(size == "240x216", "the Gear's own size pushed (" .. tostring(size) .. ")")
  end
  tapRoot("fight")
  waitFor(function() return menu() == "moves" end, 300)
  check(menu() == "moves", "FIGHT opens the moves")
  frame("g02_" .. tag .. "_moves")
  local c = R.current().cmd
  if c.canDmax then
    local rc = H.battleWildActionRect
    tapAt(rc.x + rc.w / 2, rc.y + rc.h / 2)
    waitFor(function() return R.current().cmd.dmax == true end, 300)
    check(R.current().cmd.dmax == true, "the DYNAMAX button picks Dynamax")
    frame("g03_" .. tag .. "_dmax")
    -- (the Dynamax look moving: the same screen a moment on)
    check(R.current().gearDmaxT ~= nil, "the Dynamax look on the move screen")
    U.wait(37)
    frame("g03b_" .. tag .. "_dmax_later")
    -- (PROBE_LOOK_FRAMES=n: n more, 7 frames apart, to see it move - the crackles last a quarter second)
    for k = 1, tonumber(os.getenv("PROBE_LOOK_FRAMES") or "0") or 0 do
      U.wait(7)
      frame(("g03c_%s_dmax_%02d"):format(tag, k))
    end
    tapAt(rc.x + rc.w / 2, rc.y + rc.h / 2)
    waitFor(function() return not R.current().cmd.dmax end, 300)
    check(not R.current().cmd.dmax, "and puts it back")
  else
    log("no Dynamax offered this turn")
  end
  tapAt(12, 14)
  waitFor(function() return menu() == "main" end, 300)
  check(menu() == "main", "Back to the root")
  tapRoot("bag")
  waitFor(function() return menu() == "items" end, 300)
  check(menu() == "items", "BAG opens the pouch")
  frame("g04_" .. tag .. "_bag")
  tapAt(12, 48 + (H.battleBagOffsetY or 0))
  waitFor(function() return menu() == "main" end, 300)
  check(menu() == "main", "Back from the pouch")
  for k = 1, 4 do
    if X.state().phase ~= "command" then break end
    local actor = X.state().actor
    tapRoot("fight")
    waitFor(function() return menu() == "moves" end, 300)
    tapMove(1)
    waitFor(function() return X.state().actor ~= actor or X.state().phase ~= "command" end, 300)
    if k == 1 then frame("g05_" .. tag .. "_member2") end
  end
  waitFor(function() return X.state().phase == "battle" and R.current().say end, 600)
  after(1.2)
  frame("g06_" .. tag .. "_words")
  check(X.state().phase == "battle", "the turn plays (" .. tostring(X.state().phase) .. ")")
  -- the catch: its words, Catch / Don't Catch, the ball box
  R.say("Charizard fainted!")
  R.startCatch()
  after(0.9)
  frame("g07_" .. tag .. "_catch_words")
  if R.current().say then
    tapAt(120, 150)
    waitFor(function() return not R.current().say end, 300)
  end
  frame("g08_" .. tag .. "_catchq")
  tapChoice(1)
  waitFor(function() return menu() == "ballbox" end, 300)
  check(menu() == "ballbox", "Catch opens the ball box")
  frame("g09_" .. tag .. "_ballbox")
  tapAt(120, bagRow(2))
  waitFor(function() return X.state().phase == "throw" end, 300)
  check(X.state().phase == "throw", "a ball tapped is thrown")
  log("pushes:", pushes)
  X.close()
  U.wait(10)
  X._test.gearOptions(nil)
  if langWas then X.setLanguage(langWas) end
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
