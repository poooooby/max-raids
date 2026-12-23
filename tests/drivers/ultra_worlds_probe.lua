-- Driver: the Ultra Beasts' seven worlds, each in the battle at a hole's end. Boots Emerald and, for
-- each world (PROBE_WORLDS, all by default): makes it a step a frame as the world's card would (the
-- steps counted, the slowest timed), begins the battle on it (main's _test.ultraBattle) with one of
-- its Pokemon, shoots its intro (<world>_1intro) and its commands (<world>_2 .. _4, a second apart:
-- what moves over it), checks the terrain key, the sheet, WoobleView drawing it, the motion drawn
-- (the Ultra Plant's lightning struck), the frames' worst and the heap's rise; then runs from it.
--   SHOT_DIR=<dir> SHOT_W=1280 SHOT_H=720 POKEPORT_GAME=emerald POKEPORT_VERSION=emerald
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/ultra_worlds_probe.lua love .
--   PROBE_WORLDS  a list (deep_sea,jungle,...)
--   PROBE_SCENE   0: WoobleView's Battle Scene off for the run (the wallpaper drawn), put back after
--   PROBE_HOLD_S  seconds on the commands (3)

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
  for _ = 1, 600 do
    local M0 = require("src.core.game3.map")
    if M0.current and M0.currentDef and M0.currentDef() and next(M0.currentDef()) ~= nil then break end
    U.tap(game, "a")
    U.wait(4)
  end
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local s0 = Runtime.getSession()
  if s0 and #(s0.party or {}) == 0 then
    for _, sp in ipairs({ "BLAZIKEN", "SWAMPERT", "SCEPTILE", "GARDEVOIR" }) do
      Party.giveMon(s0, C:require("species", "SPECIES_" .. sp), 60)
    end
  end
  local Enc = require("src.core.game3.encounters")
  Enc.onStep = function() return nil end
  local Sight = require("src.core.game3.trainer_sight")
  Sight.checkLineOfSight = function() return nil end
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not check(X ~= nil and X.raid ~= nil, "max_raids is loaded") then return end
  local R = X.raid
  local UW, _, _, UA = X._test.ultraWorld()
  if not check(UW ~= nil and UW.prepStep ~= nil, "the battle worlds are built") then return end
  check(UA ~= nil, "the worlds' motion is built")
  local Ud = R.Ultra
  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  local wv = game.mods.exports and game.mods.exports["gen3-hd-sprites"]
  local sceneWas = wv and wv.sceneEnabled and wv.sceneEnabled()
  if wv and wv.setScene and os.getenv("PROBE_SCENE") == "0" then wv.setScene(false) end
  local Battle = require("src.core.game3.battle")
  local BattleBridge = require("src.core.game3.battle_bridge")
  local BattleBg = require("src.core.game3.battle.bg")
  local Chrome = require("src.ui.game3.battle_chrome")
  local hold = tonumber(os.getenv("PROBE_HOLD_S")) or 3

  local list = {}
  for w in (os.getenv("PROBE_WORLDS") or "deep_sea,jungle,forest,plant,ruin,crater,desert"):gmatch("[%w_]+") do list[#list + 1] = w end
  for _, world in ipairs(list) do
    log("---", world)
    check(UW.painted(world), world .. " is painted")
    -- made a step a frame, as under the world's card
    local steps, worst, sheet = 0, 0, nil
    -- (each step's whole frame timed: the GPU's share lands at the present, not in the call)
    for _ = 1, 200 do
      local t0 = love.timer.getTime()
      sheet = UW.prepStep("white", world)
      U.wait(1)
      local dt = love.timer.getTime() - t0
      steps = steps + 1
      if dt > worst then worst = dt end
      if sheet ~= nil then break end
    end
    log(("made in %d steps, the slowest frame %.1f ms"):format(steps, worst * 1000))
    check(sheet and sheet.world == world and sheet.sky and sheet.ground, world .. "'s sheet is painted (not the fallback)")
    -- (its flat wallpaper as made, and three copies side by side: the wrap's seam)
    if sheet and sheet.bgImage then
      local G = love.graphics
      local c = G.newCanvas(768, 160, { dpiscale = 1 })
      G.push("all")
      G.origin()
      G.setCanvas(c)
      G.clear(0, 0, 0, 1)
      G.setColor(1, 1, 1, 1)
      for i = 0, 2 do G.draw(sheet.bgImage, i * 256, 0) end
      G.setCanvas()
      G.pop()
      c:newImageData():encode("png", "ultra_wallpaper_" .. world .. ".png")
      log("the wallpaper saved:", love.filesystem.getSaveDirectory() .. "/ultra_wallpaper_" .. world .. ".png")
      c:release()
    end
    -- (its larger copy for WoobleView's flat backdrop, saved as made)
    local hi = sheet and sheet.wallpaper
    local hw, hh = 0, 0
    if hi then hw, hh = hi:getDimensions() end
    check(hw == 256 * UW.PAINT.HI and hh == 160 * UW.PAINT.HI, ("its larger wallpaper (%d x %d)"):format(hw, hh))
    if hi then
      local G = love.graphics
      local c = G.newCanvas(hw, hh, { dpiscale = 1 })
      G.push("all"); G.origin(); G.setCanvas(c); G.clear(0, 0, 0, 1); G.setColor(1, 1, 1, 1)
      G.draw(hi, 0, 0); G.setCanvas(); G.pop()
      c:newImageData():encode("png", "ultra_wallpaper_hi_" .. world .. ".png")
      c:release()
    end
    local spec = UW.worldSpec("white", world)
    check(spec and spec.wallpaper == hi, "WoobleView's spec carries it")
    -- the battle on it
    local done = { color = "white", world = world, tier = 3, ly = 3000, shiny = 0 }
    local key = R.ultraBoss and R.ultraBoss(done)
    local foe = key and R.ultraFoe and R.ultraFoe(key, done)
    if not check(foe ~= nil, "a Pokemon of " .. world .. " (" .. tostring(key) .. ")") then break end
    local ok, why = X._test.ultraBattle(foe, { color = "white", world = world })
    if not check(ok, "the battle begins (" .. tostring(why) .. ")") then break end
    waitFor(function() return Battle.isActive() end, 300)
    local _, ukey, uworld = X._test.ultraWorld()
    check(ukey == "max_raids_ultra_" .. world, "the terrain key (" .. tostring(ukey) .. ")")
    check(uworld == world, "its motion is on (" .. tostring(uworld) .. ")")
    check(BattleBg.sheetKey(1) == ukey, "the background asks for it")
    local ent = rawget(Chrome._terrains, ukey)
    check(ent and ent.bgImage and ent.enemyPlat and ent.playerPlat and ent.postDexImage, "its sheet is whole")
    check(Chrome.entry(ukey) ~= nil, "the intro's entry background is there")
    U.wait(40)
    shot(world .. "_1intro")
    if wv and wv.sceneEnabled and wv.sceneEnabled() and wv.features and wv.features.battleWorld then
      check(waitFor(function() return wv.battleWorldShown() == ukey end, 300), "WoobleView's 3D scene draws it (" .. tostring(wv.battleWorldShown()) .. ")")
    end
    for _ = 1, 40 do
      if Battle._phase == "command" then break end
      U.tap(game, "a")
      U.wait(20)
    end
    check(Battle._phase == "command", "the commands")
    -- the motion's own garbage a draw (the collector stopped)
    if UA then
      collectgarbage("collect")
      collectgarbage("stop")
      local k0 = collectgarbage("count")
      for _ = 1, 100 do UA.draw({}) end
      local per = (collectgarbage("count") - k0) / 100
      collectgarbage("restart")
      log(("the motion's draw: %.3f KB a call"):format(per))
      if os.getenv("PROBE_GC_PARTS") == "1" then
        local G = love.graphics
        local img = love.graphics.newImage(love.image.newImageData(4, 4))
        local tbl = { 0, 0, 10, 0, 10, 10 }
        local function gc(what, f)
          collectgarbage("collect"); collectgarbage("stop")
          local k1 = collectgarbage("count")
          for _ = 1, 1000 do f() end
          log(("  %s: %.1f bytes a call"):format(what, (collectgarbage("count") - k1)))
          collectgarbage("restart")
        end
        gc("setColor", function() G.setColor(1, 1, 1, 0.5) end)
        gc("circle", function() G.circle("fill", 5, 5, 3, 8) end)
        gc("rectangle", function() G.rectangle("fill", 5, 5, 3, 8) end)
        gc("draw", function() G.draw(img, 5, 5, 0, 2, 2, 2, 2) end)
        gc("polygon", function() G.polygon("fill", tbl) end)
        gc("line", function() G.line(tbl) end)
        gc("push/pop", function() G.push("all"); G.pop() end)
        gc("blend", function() G.setBlendMode("add") end)
        gc("scissor", function() G.setScissor(1, 1, 5, 5) end)
        gc("uiPoint", function() X._test.ultraWorld() end)
        gc("getState", function() Battle.getState() end)
        local CS = require("src.core.game3.battle.catch_seq")
        gc("catchResult", function() pcall(CS.catchResult) end)
        if wv then
          if wv.battleWorldShown then gc("wv.battleWorldShown", function() pcall(wv.battleWorldShown) end) end
          if wv.barTop then gc("wv.barTop", function() pcall(wv.barTop) end) end
          if wv.uiMap then gc("wv.uiMap", function() pcall(wv.uiMap) end) end
        end
        local DU = X._test.dmaxUi
        if DU then
          gc("U.uiPoint", function() DU.uiPoint(0, 0) end)
          gc("U.noteUiMap", function() DU.noteUiMap() end)
          gc("U.screenOver", function() DU.screenOver() end)
          gc("U.bottomShown", function() DU.bottomShown() end)
        end
      end
      -- (each graphics call costs ~1 byte in the engine, PROBE_GC_PARTS=1 shows them: a few hundred
      -- calls a draw)
      check(per < 0.6, "the motion makes next to no garbage")
    end
    local drew0, strikes0 = UA and UA.last.drew or 0, UA and UA.last.strikes or 0
    local frames, slowF, worstF, rise, rises, lastK = 0, 0, 0, 0, 0, collectgarbage("count")
    local shots = 0
    local n = math.floor(hold * 60)
    for i = 1, n do
      local t0 = love.timer.getTime()
      U.wait(1)
      local dt = love.timer.getTime() - t0
      frames = frames + 1
      if dt > worstF then worstF = dt end
      if dt > 1 / 30 then slowF = slowF + 1 end
      local k = collectgarbage("count")
      if k > lastK then rise, rises = rise + k - lastK, rises + 1 end
      lastK = k
      if i % math.floor(n / 3) == 0 and shots < 3 then
        shots = shots + 1
        shot(world .. "_" .. (shots + 1))
      end
    end
    log(("on the commands %d frames: worst %.1f ms, %d over 33 ms, the heap %.1f KB a frame"):format(frames,
      worstF * 1000, slowF, rises > 0 and rise / rises or 0))
    check(UA and UA.last.drew > drew0, "its motion is drawn")
    if world == "plant" then
      -- (a strike every few seconds: wait for one)
      local tEnd = love.timer.getTime() + 15
      while UA.last.strikes <= strikes0 and love.timer.getTime() < tEnd do U.wait(1) end
      check(UA.last.strikes > strikes0, "the lightning struck")
    end
    BattleBridge.finishPending("run")
    check(waitFor(function() return not Battle.isActive() end, 900), "the battle ends")
    U.wait(40)
    local _, ukey2, uworld2 = X._test.ultraWorld()
    check(ukey2 == nil and uworld2 == nil, "the world let go")
  end
  if wv and wv.setScene and sceneWas ~= nil then wv.setScene(sceneWas) end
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
