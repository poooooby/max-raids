-- Driver (HeartGold / SoulSilver): every Gigantamax boss against the Pokemon this game has (the
-- cartridge's, and WoobleDex's when it is on) - whether it is in the dens, its species, its moves and
-- its G-Max Move - and what a den holds at each number of stars.
--   PROBE_DEX=0: WoobleDex is expected off (12 of the 37)
--   POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold POKEPORT_DRIVER=mods/max_raids/tests/drivers/hg_bosses_probe.lua

local function body(game, log)
  local U = require("tests.drivers.util")
  local fails = 0
  local function check(ok, what)
    if not ok then fails = fails + 1 end
    log((ok and "ok   " or "FAIL ") .. what)
  end
  U.wait(2)
  local p = require("src.core.game4.Profile").new(0, "ETHAN")
  p.map, p.x, p.z, p.dir = 33, 661, 403, "left"
  p.starter, p.level, p.delivered, p.eggReturned = 155, 5, true, true
  game.strict, game.title, game.player, game.speedOverride = true, nil, p, 1
  game:applyOptions()
  game:place()
  game.fade, game.areaTimer = nil, 0
  U.wait(30)
  local X = game.mods.exports.max_raids
  local M, R = X._test, X.raid
  local Host, Battle = M.gen4, M.battle
  local n, thin = 0, 0
  for _, key in ipairs(X.bosses()) do
    local rec = R.boss(key)
    if Host.hasNational(rec.national) then
      n = n + 1
      local b = Battle.boss(key, love.math.random)
      local names, hits = {}, 0
      for i, mv in ipairs(b.moves) do
        names[i] = mv.name
        if not mv.status then hits = hits + 1 end
      end
      log(key, "species", b.species, "gender", b.gender, "moves", table.concat(names, ", "), "gmax", b.gmax and b.gmax.name, b.gmax and b.gmax.power)
      if #b.moves < 3 or hits == 0 or not b.gmax then thin = thin + 1; log("  thin:", key) end
      check(b.species > 0, key .. " has a species")
    end
  end
  local tiers = {}
  for s = 1, 5 do tiers[s] = #M.dens.tier(s) end
  log("in the dens by stars:", table.concat(tiers, " "))
  if os.getenv("PROBE_DEX") == "0" then check(n == 12, "the cartridge's 12 forms: " .. n)
  else check(n == #X.bosses(), "all of the forms: " .. n .. " of " .. #X.bosses()) end
  check(thin == 0, "each has three moves or more, one that hits, and a Max Move")
  check((R.noBeasts() == true) == (os.getenv("PROBE_DEX") == "0"), "the Ultra Beasts are here only with WoobleDex")
  -- a den saved with a Pokemon that is gone is rolled again
  check(M.dens.bossGone({ active = true, boss = "DYNA:NO_SUCH_MON:3" }) == true, "a den whose Pokemon is gone is noticed")
  check(M.dens.bossGone({ active = true, boss = "CINDERACE_2" }) == (os.getenv("PROBE_DEX") == "0"), "Cinderace's den stands only with WoobleDex")
  check(M.dens.bossGone({ active = true, boss = "CHARIZARD_4" }) == false, "Charizard's den stands")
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
