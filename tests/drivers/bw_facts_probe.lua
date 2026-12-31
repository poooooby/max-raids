-- Driver (Black / White): what the raid reads of the Unova games, without a raid - the type chart, the
-- abilities' names, every move of the game built, damage both ways, a den's ground on every route and the
-- route's wild Pokemon.
--   POKEPORT_GAME=black POKEPORT_VERSION=black POKEPORT_DRIVER=mods/max_raids/tests/drivers/bw_facts_probe.lua
local function body(game, log)
  local U = require("tests.drivers.util")
  local fails = 0
  local function check(ok, what)
    if not ok then fails = fails + 1 end
    log((ok and "ok   " or "FAIL ") .. what)
    return ok
  end
  love.window.setVSync(0)
  U.wait(2)
  local W = require("mods.max_raids.tests.drivers.bw_world")
  local p = W.start(game, {})
  U.wait(10)
  local X = game.mods.exports.max_raids
  local H = X._test.gen4
  if not check(H ~= nil, "the host is up") then return end
  local st = H.stand
  local eff = st["src.core.game3.battle.types"].effectiveness
  -- (raid numbers: 0 Normal 1 Fighting 2 Flying 4 Ground 7 Ghost 8 Steel 10 Fire 11 Water 12 Grass 13 Electric 17 Dark 18 Fairy)
  for _, c in ipairs({ { 10, 12, nil, 2 }, { 11, 10, 4, 4 }, { 13, 4, nil, 0 }, { 0, 7, nil, 0 }, { 1, 0, nil, 2 },
    { 7, 8, nil, 0.5 }, { 12, 12, 2, 0.25 }, { 10, 18, nil, 1 }, { 4, 2, 10, 0 }, { 13, 11, 2, 4 } }) do
    local got = eff(c[1], c[2], c[3])
    check(got == c[4], ("type %d on %d/%s: x%s (want x%s)"):format(c[1], c[2], tostring(c[3]), tostring(got), c[4]))
  end
  local names = H.abilityNames
  local list = {}
  for i = 1, 164 do list[i] = names[i] or ("?" .. i) end
  log("abilities", table.concat(list, " "))
  local Moves, B = st["src.core.game3.battle.moves"], X._test.battle
  local bad, built, plain = {}, 0, {}
  for n = 1, 559 do
    local m = Moves.get(n)
    local ok, mv = pcall(B.move, n)
    if not m or not ok or not mv then bad[#bad + 1] = n .. ":" .. tostring(mv) else
      built = built + 1
      if n >= 468 and mv.side and mv.side.nothing then plain[#plain + 1] = m.id end
    end
  end
  check(#bad == 0, "every move is built: " .. built .. " " .. table.concat(bad, " "):sub(1, 400))
  local fb = Moves.get("FLAMETHROWER")
  check(fb and fb.type == 10 and fb.power == 95 and fb.category == 1, "Flamethrower: Fire, 95, special")
  -- the dens' ground on every route
  local Dens = X._test.dens
  local none = {}
  for _, r in ipairs(W.routes(game)) do
    local x, y = W.cell(game, r.map)
    if x then
      game:place({ map = r.map, x = x, y = y, dir = "down" })
      for _ = 1, 4 do U.wait(1) end
      local id = "ZONE_" .. r.n
      local def = st["src.core.game3.map"].currentDef()
      local t0 = love.timer.getTime()
      local view = H.denView(id)
      local spots = view and Dens.pick(view, Dens.seedOf("probe" .. id)) or {}
      local ms = (love.timer.getTime() - t0) * 1000
      local T = st["src.core.game3.encounters"].tableFor(id)
      local out = {}
      for _, s in ipairs(spots) do out[#out + 1] = ("%d,%d %s"):format(s.x, s.y, tostring(s.pass)) end
      log(("%-9s %-9s type %s  %.0f ms  wild %d/%d/%d  dens: %s"):format(r.place, id, tostring(def and def.mapType), ms,
        T and #T.land.slots or 0, T and #T.water.slots or 0, T and #T.fishing.slots or 0, table.concat(out, " | ")))
      if #spots == 0 then none[#none + 1] = r.place .. " " .. id end
    else none[#none + 1] = r.place .. " ZONE_" .. r.n .. " (no cell)" end
  end
  log("routes without a den: " .. table.concat(none, ", "))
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
