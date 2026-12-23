-- Ultra Space's warp ride (src/ultra_ride_sim.lua on data/ultra_ride.lua), headless.
--   luajit tests/ultra_ride_test.lua
local pass, fail = 0, 0
local function check(ok, what)
  if ok then pass = pass + 1 else fail = fail + 1; print("FAIL " .. what) end
end
local U = dofile("data/ultra_ride.lua")
local S = dofile("src/ultra_ride_sim.lua")(U)

-- a seeded generator, [0, 1)
local function rngOf(seed)
  local s = seed % 2147483647
  if s <= 0 then s = s + 2147483646 end
  return function()
    s = (s * 16807) % 2147483647
    return (s - 1) / 2147483646
  end
end
local DT = 1 / 60

-- ------------------------------------------------------------------ the launch, the drag, the end
do
  local run = S.new{ rng = rngOf(1) }
  for _ = 1, math.ceil(U.SPEED.LAUNCH_S / DT) + 1 do S.step(run, DT, 0, 0) end
  check(math.abs(run.speed - U.SPEED.START) < 1, "the launch reaches START")
  -- untouched (no steering): it slows, is pulled into a hole and ends
  local t = 0
  while not run.done and t < U.HOLE.MAX_S + 30 do S.step(run, DT, 0, 0); t = t + DT end
  check(run.done ~= nil, "a ride left alone ends in a hole")
  check(run.done and run.done.stars >= 3, "its hole has stars")
  print(("left alone: %.0f s, %.0f light-years, %d rings, %d orbs, tier %s %s %s"):format(run.t, run.ly, run.rings,
    run.orbs, tostring(run.done and run.done.tier), tostring(run.done and run.done.color), tostring(run.done and run.done.world)))
end

-- ------------------------------------------------------------------ a rider steering for the rings
local function steerer(run)
  -- toward the nearest ring ahead, away from an orb near the line
  local best
  for _, th in ipairs(run.things) do
    if th.live and th.kind == "ring" and th.z > 0 and (not best or th.z < best.z) then best = th end
  end
  local tx, ty = 0, 0
  if best then tx, ty = best.x, best.y end
  -- (a hole near the line ahead: around it, unless the ride is far enough)
  for _, th in ipairs(run.things) do
    if th.live and th.kind == "hole" and th.z > 0 and th.z < 30 and run.ly < 3000 then
      local hx, hy = tx - th.x, ty - th.y
      local hd = math.sqrt(hx * hx + hy * hy)
      if hd < th.r + 1.2 then
        local k = (th.r + 1.4) / math.max(hd, 0.01)
        if hd < 0.01 then hx, hy = 1, 0 end
        tx, ty = th.x + hx * k, th.y + hy * k
      end
    end
  end
  local dx, dy = tx - run.x, ty - run.y
  local d = math.sqrt(dx * dx + dy * dy)
  if d < 0.15 then return 0, 0 end
  return math.max(-1, math.min(1, dx / 1.2)), math.max(-1, math.min(1, dy / 1.2))
end
do
  local runs, ly, rings = 6, {}, 0
  for seed = 1, runs do
    local run = S.new{ rng = rngOf(seed * 77), legendLeft = function() return true end }
    local maxR = 0
    local steps = 0
    while not run.done and run.t < U.HOLE.MAX_S + 30 do
      local sx, sy = steerer(run)
      S.step(run, DT, sx, sy)
      steps = steps + 1
      maxR = math.max(maxR, math.sqrt(run.x * run.x + run.y * run.y))
    end
    check(run.done ~= nil, "seed " .. seed .. ": the ride ends")
    check(maxR <= U.TUNNEL.R * U.TUNNEL.ROOM + 1e-6, "seed " .. seed .. ": the rider stays in the tunnel")
    ly[#ly + 1] = run.ly
    rings = rings + run.rings
    print(("steered %d: %.0f s, %.0f light-years, top %.0f m/s, %d rings, %d orbs, tier %d %s %s, shiny %.2f%%"):format(seed,
      run.t, run.ly, run.top, run.rings, run.orbs, run.done.tier, run.done.color, run.done.world, run.done.shiny))
  end
  check(rings > runs * 20, "a steering rider takes rings")
  table.sort(ly)
  check(ly[#ly] > 2000, "a good ride goes past 2000 light-years")
  -- (no garbage once the ride's tables exist: the things and the events reused)
  -- (JIT off, as on the Thor: the JIT's trace recording makes garbage of its own)
  if jit then jit.off(); jit.flush() end
  local run = S.new{ rng = rngOf(2 * 77) }
  for _ = 1, 600 do S.step(run, DT, steerer(run)) end
  collectgarbage("collect"); collectgarbage("stop")
  local garbage = collectgarbage("count")
  for _ = 1, 1200 do S.step(run, DT, steerer(run)) end
  garbage = collectgarbage("count") - garbage
  collectgarbage("restart")
  check(not run.done, "the garbage run still riding")
  check(garbage < 8, ("a ride's steps make (almost) no garbage (%.2f KB over 1200 steps)"):format(garbage or -1))
end

-- ------------------------------------------------------------------ rings and orbs
do
  local run = S.new{ rng = rngOf(5) }
  for _ = 1, 200 do S.step(run, DT, 0, 0) end
  local v = run.speed
  -- an orb right in front of the rider
  run.things[#run.things + 1] = { kind = "orb", x = run.x, y = run.y, z = 0.2, r = U.OBSTACLE.R, live = true }
  run.things[#run.things + 1] = { kind = "orb", x = run.x, y = run.y, z = 0.4, r = U.OBSTACLE.R, live = true }
  S.step(run, DT, 0, 0)
  check(run.orbs == 1 and run.speed < v - U.OBSTACLE.SLOW + 1, "an orb slows the rider")
  check(run.stun > 0, "and stuns it")
  S.step(run, DT, 0, 0)
  check(run.orbs == 1, "a second orb in the stun does nothing")
  local v2 = run.speed
  run.things[#run.things + 1] = { kind = "ring", x = run.x, y = run.y, z = 0.3, r = U.ENERGY.R, live = true }
  S.step(run, DT, 0, 0)
  check(run.speed > v2 + U.ENERGY.BOOST - 1, "a ring speeds it up")
  check(run.chain == 1, "a ring starts a chain")
  run.things[#run.things + 1] = { kind = "ring", x = run.x + 5, y = run.y, z = 0.3, r = U.ENERGY.R, live = true }
  S.step(run, DT, 0, 0)
  check(run.chain == 0, "a missed ring ends the chain")
end

-- ------------------------------------------------------------------ the energy thins with distance
check(S.energyAt(0) == 1 and S.energyAt(U.ENERGY.FADE_FROM) == 1, "full energy early on")
check(S.energyAt(U.ENERGY.END) == 0 and S.energyAt(U.ENERGY.END + 500) == 0, "no energy past END")
check(S.energyAt((U.ENERGY.FADE_FROM + U.ENERGY.END) / 2) > 0.4 and S.energyAt((U.ENERGY.FADE_FROM + U.ENERGY.END) / 2) < 0.6, "half way, half")
check(S.orbChanceAt(4000) > S.orbChanceAt(0), "more orbs farther out")

-- ------------------------------------------------------------------ tiers, colours, shiny odds
do
  local rng = rngOf(9)
  local function count(d)
    local n = { 0, 0, 0, 0 }
    for _ = 1, 4000 do local t = S.tierAt(rng, d); n[t] = n[t] + 1 end
    return n
  end
  local near = count(100)
  check(near[1] == 4000, "under 1000 light-years: type 1 only")
  local mid = count(1200)
  check(mid[4] == 0 and mid[3] > 0 and mid[2] > mid[3] and mid[1] > mid[2], "1000: mostly type 1, some 2, a few 3")
  local far = count(4600)
  check(far[4] > 100 and far[4] < 320 and far[2] > far[1], "4500 and on: type 2 commonest, type 4 about 5% (" .. far[4] .. ")")
  check(count(2400)[4] == 0 and count(2500)[4] > 0, "type 4 from 2500 light-years")
  -- (the shiny chance: Serebii's formula)
  check(S.shinyAt(1, 0) == 1 and S.shinyAt(1, 9000) == 1, "type 1: 1%")
  check(S.shinyAt(2, 0) == 1 and S.shinyAt(2, 999) == 1 and S.shinyAt(2, 1000) == 2 and S.shinyAt(2, 5000) == 10 and S.shinyAt(2, 9000) == 10, "type 2: 1 + steps, to 10%")
  check(S.shinyAt(3, 2500) == 9 and S.shinyAt(3, 5000) == 19, "type 3: 1 + 2 a step, to 19%")
  check(S.shinyAt(4, 2500) == 16 and S.shinyAt(4, 5000) == 36 and S.shinyAt(4, 7000) == 36, "type 4: 4 a step, to 36%")
  -- (a legendary: by the type's chance, only while one of the colour's is left)
  local function legends(tier, left)
    local n = 0
    for _ = 1, 4000 do if S.legendOf(rng, tier, "red", left) then n = n + 1 end end
    return n
  end
  local yes, no = function(c) return c == "red" end, function() return false end
  check(legends(1, yes) == 0, "type 1 never a legendary")
  check(legends(4, yes) > legends(3, yes) and legends(3, yes) > legends(2, yes), "the higher the type, the likelier a legendary")
  check(legends(4, yes) < 4000, "type 4: likelier, never sure")
  check(legends(4, no) == 0, "no legendary once the colour's are caught")
  check(#U.LEGENDS.white == 0 and #U.LEGENDS.blue > 0, "the legendaries by colour (none behind white)")
  -- (the Ultra Beasts' worlds, the common ones likelier)
  local seen = {}
  for _ = 1, 4000 do local w = S.worldOf(rng, "white"); seen[w] = (seen[w] or 0) + 1 end
  check((seen.deep_sea or 0) > (seen.ruin or 0) * 2, "Ultra Deep Sea (common) over Ultra Ruin (rare)")
  check(U.BOSSES.ruin[1] == "GUZZLORD" and U.BOSSES.crater[1] == "CELESTEELA" and U.BOSSES.forest[1] == "KARTANA", "the Ultra Beasts in their worlds")
  local white = function(d)
    local n = 0
    for _ = 1, 4000 do if S.colorAt(rng, d) == "white" then n = n + 1 end end
    return n
  end
  check(white(4000) > white(0) * 1.4, "white holes likelier farther out")
  local reds = 0
  for _ = 1, 4000 do if S.colorAt(rng, 0, "red") == "red" then reds = reds + 1 end end
  check(reds > 1400, "the wormhole's own colour likelier (" .. reds .. " of 4000)")
  for c, worlds in pairs(U.WORLDS) do
    for _, w in ipairs(worlds) do
      check(U.WORLD_NAMES[w] ~= nil, w .. ": named")
      check(U.BOSSES[w] and #U.BOSSES[w] > 0, w .. ": has bosses")
    end
  end
  local n = 0
  for _ in pairs(U.WORLD_NAMES) do n = n + 1 end
  check(n == 11, "eleven worlds")
end

print(("%d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
