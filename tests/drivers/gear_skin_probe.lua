-- Kanto Gear's look, vendored (src/gear_skin.lua): the skin made with our context, its battle
-- screens drawn into a 240 x 216 canvas from stand-in models, saved at 4x (k_<skin>_<variant>_<screen>).
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/gear_skin_probe.lua love .
local U = require("tests.drivers.util")
require("mods.max_raids.tests.drivers.no_companion")()

local function body(game, log)
  local dir = os.getenv("SHOT_DIR") or "/tmp/max_raids"
  local fails = 0
  local function check(ok, what) if not ok then fails = fails + 1 end; log((ok and "ok   " or "FAIL ") .. what) end
  love.window.setMode(960, 864, { resizable = true, vsync = 0 })
  U.wait(2)
  for _ = 1, 900 do
    if game.mods and game.mods.exports and game.mods.exports.max_raids then break end
    U.wait(1)
  end
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not X then log("FAIL max_raids not loaded"); return end
  local GS = X._test.gearSkin and X._test.gearSkin()
  check(GS ~= nil, "the Gear look built")
  if not GS then return end
  local t0 = love.timer.getTime()
  local H = GS.skin()
  log(("skin made in %.1f ms"):format((love.timer.getTime() - t0) * 1000))
  check(H ~= nil, "the skin made")
  if not H then return end
  check(H:battleChoice(120, 80) == 1 and H:battleChoice(200, 170) == 2
    and H:battleChoice(40, 170) == 3 and H:battleChoice(120, 185) == 4, "the root's hit boxes as the Gear's")

  local function move(name, typ, pp, maxPp, power, eff)
    return { id = 1, available = true, name = name, type = typ, typeLabel = typ, category = nil,
      ppLabel = "PP", ppText = ("%d/%d"):format(pp, maxPp), pp = pp, maxPp = maxPp,
      powerLabel = "PWR", power = power or 0, powerText = power and tostring(power) or "--",
      accuracyLabel = "ACC", accuracyText = "--", stabLabel = "STAB", matchupLabel = "MATCHUP",
      effectiveness = eff, disabled = false, descriptionLines = {} }
  end
  local mon = { species = 6, name = "CHARIZARD", types = { "FIRE", "FLYING" },
    actionButton = { id = "dynamax", label = "DYNAMAX", type = "DRAGON", armed = false },
    fightLabel = "FIGHT", bagLabel = "BAG", partyLabel = "POKEMON", runLabel = "RUN",
    details = true, typeHints = true,
    moves = { move("G-MAX WILDFIRE", "FIRE", 15, 15, 140, 2), move("MAX AIRSTREAM", "FLYING", 20, 20, 130, 1),
      move("MAX GUARD", "NORMAL", 40, 40, nil, nil), move("MAX WYRMWIND", "DRAGON", 10, 10, 130, 0.5) } }
  local function status(side, name, hp, maxHp, lv)
    return { types = { "FIRE" }, typeLabels = { "FIRE" }, species = 6, id = side == "player" and 0 or 1,
      side = side, name = name, levelText = "L" .. lv, hpLabel = "HP", hp = hp, maxHp = maxHp,
      hpText = ("%d/%d"):format(hp, maxHp), statusId = nil, statusLabel = "" }
  end
  local player, enemy = status("player", "CHARIZARD", 120, 153, 50), status("enemy", "SNORLAX", 400, 600, 55)
  local team = { { alive = true }, { alive = true }, { alive = false }, { alive = true } }
  local foe = { wild = true, name = "SNORLAX", level = 55 }
  local function portrait() end
  local bag = { title = "BAG", index = 1, items = {
    { value = 1, label = "POTION", right = "x3" }, { value = 2, label = "FULL HEAL", right = "x1" },
    { value = 3, label = "REVIVE", right = "x2" }, { cancel = true, label = "CANCEL" } } }

  local canvas = love.graphics.newCanvas(GS.W, GS.H, { dpiscale = 1 })
  canvas:setFilter("nearest", "nearest")
  local big = love.graphics.newCanvas(GS.W * 4, GS.H * 4, { dpiscale = 1 })
  local function draw(name, fn)
    local G = love.graphics
    G.push("all")
    G.origin()
    G.setCanvas(canvas)
    G.clear(0, 0, 0, 1)
    local c = H.colors.partyBg
    G.setColor(c[1], c[2], c[3], 1)
    G.rectangle("fill", 0, 0, GS.W, GS.H)
    if H.battleBackdrop then H:battleBackdrop() end
    local ok, err = pcall(fn)
    G.setCanvas(big)
    G.clear(0, 0, 0, 1)
    G.setColor(1, 1, 1, 1)
    G.draw(canvas, 0, 0, 0, 4, 4)
    G.setCanvas()
    G.pop()
    check(ok, name .. (ok and "" or (": " .. tostring(err))))
    local data = big:newImageData()
    local f = io.open(dir .. "/k_" .. name .. ".png", "wb")
    if f then f:write(data:encode("png"):getString()); f:close() end
  end

  local themes = { { "hgss", "pokegear_light" }, { "hgss_dark", "pokegear_dark" },
    { "cgear", "cgear_light" }, { "cgear_dark", "cgear_dark" } }
  for _, th in ipairs(themes) do
    X._test.gearOptions({ theme_v3 = th[1] })
    local h = GS.apply()
    check(h == H, th[2] .. " applied")
    local n = th[2]
    draw(n .. "_root", function() H:battleRoot(mon, portrait, team, foe, 1, true) end)
    draw(n .. "_moves", function() H:battleMoves(mon, team, foe) end)
    draw(n .. "_full_root", function() H:battleFullRoot(mon, player, enemy, portrait, team, foe, 1) end)
    draw(n .. "_full_moves", function()
      H:battleFullStatuses(player, enemy, portrait, team, foe)
      H:battleFullMoves(mon)
    end)
    draw(n .. "_message", function()
      H:battleMessage({ "CHARIZARD used", "G-MAX WILDFIRE!" }, true, team, foe, nil, 0)
    end)
    draw(n .. "_bag", function() H:battleBag(bag, team, foe) end)
    draw(n .. "_choice", function()
      local model = GS.pages.choice.model({}, { "YES", "NO" }, { "Leave the den?" }, 2)
      H:choiceScreen(model)
    end)
  end
  X._test.gearOptions(nil)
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
