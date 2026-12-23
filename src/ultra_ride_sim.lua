-- Ultra Space's warp ride, pure (no LOVE): the rider's speed and place across the tunnel, the gold
-- energy rings, the electrified orbs and the warp holes coming at it, and the hole it ends in. The
-- numbers are data/ultra_ride.lua's; src/ultra_ride.lua draws it; tests/ultra_ride_test.lua runs it.
--   S = makeSim(U)
--   run = S.new{ rng = fn() -> [0, 1), den = colour | nil, legendLeft = fn(colour) -> bool | nil }
--   S.step(run, dt, sx, sy)   sx / sy the steering, -1..1 (right / up); nothing made but the things
--                             ahead as they appear (one table each, reused once passed)
--   run.m, run.ly             metres and light-years travelled; run.speed m/s; run.x, run.y the place
--   run.things                what is ahead: { kind = "ring" | "orb" | "hole", x, y, z (metres
--                             ahead), r, tier, color, world, taken, live }
--   run.events / run.nEvents  what this step brought: { kind = "ring" | "miss" | "orb" | "pull" |
--                             "enter", thing }
--   run.pull                  the hole pulling the rider in; run.done once in: { color, world, tier,
--                             stars, ly, shiny (percent), legend }
local sqrt, min, max, floor = math.sqrt, math.min, math.max, math.floor

return function(U)
  local S = {}

  local function weighted(rng, ws, n)
    local total = 0
    for i = 1, n do total = total + ws[i] end
    if total <= 0 then return 1 end
    local x = rng() * total
    for i = 1, n do
      x = x - ws[i]
      if x < 0 then return i end
    end
    return n
  end

  -- a hole's type at d light-years
  function S.tierAt(rng, d)
    local row = U.TIERS.WEIGHTS[1]
    for _, w in ipairs(U.TIERS.WEIGHTS) do if d >= w.from then row = w end end
    return weighted(rng, row.w, 4)
  end
  -- the world behind a hole of `color` (WORLD_W's weights)
  local ww = {}
  function S.worldOf(rng, color)
    local list = U.WORLDS[color] or U.WORLDS.white
    for i, w in ipairs(list) do ww[i] = (U.WORLD_W and U.WORLD_W[w]) or 1 end
    return list[weighted(rng, ww, #list)]
  end
  -- a hole's colour at d light-years (white likelier the farther, the den's own likelier)
  local cw = {}
  function S.colorAt(rng, d, den)
    for i, c in ipairs(U.COLORS) do
      local w = U.COLOR_W[c] or 1
      if c == "white" then w = w + d / U.WHITE_PER end
      if c == den then w = w * U.DEN_K end
      cw[i] = w
    end
    return U.COLORS[weighted(rng, cw, #U.COLORS)]
  end
  -- the shiny chance (percent) of a hole of this type at d light-years
  function S.shinyAt(tier, d)
    local SH = U.TIERS.SHINY
    local k = max(0, min(SH.CAP, floor((d or 0) / SH.STEP) - 1))
    return (SH.BASE[tier] or 0) + (SH.PER[tier] or 0) * k
  end
  -- whether a hole of this type and colour holds a legendary (its chance, and one left uncaught)
  function S.legendOf(rng, tier, color, legendLeft)
    local pc = U.TIERS.LEGEND[tier] or 0
    if pc <= 0 or rng() * 100 >= pc then return false end
    local ok, left = pcall(legendLeft or function() return false end, color)
    return ok and left == true
  end
  -- the share of ring gaps holding a ring at d light-years
  function S.energyAt(d)
    local E = U.ENERGY
    if d <= E.FADE_FROM then return 1 end
    return max(0, 1 - (d - E.FADE_FROM) / (E.END - E.FADE_FROM))
  end
  function S.orbChanceAt(d)
    local O = U.OBSTACLE
    local u = min(1, max(0, (d - O.FROM) / (O.TO - O.FROM)))
    return O.CHANCE_LO + (O.CHANCE_HI - O.CHANCE_LO) * u
  end

  function S.new(opts)
    opts = opts or {}
    local run = {
      rng = opts.rng or math.random, den = opts.den, legendLeft = opts.legendLeft,
      t = 0, m = 0, ly = 0, speed = 0, x = 0, y = 0, vx = 0, vy = 0, chain = 0, stun = 0,
      things = {}, spare = {}, events = {}, nEvents = 0,
      nextRing = 60, nextOrb = 90, nextHole = U.HOLE.FIRST, ringX = 0, ringY = 0,
      rings = 0, orbs = 0, top = 0,
    }
    return run
  end

  local function event(run, kind, thing)
    local n = run.nEvents + 1
    run.nEvents = n
    local e = run.events[n]
    if not e then e = {}; run.events[n] = e end
    e.kind, e.thing = kind, thing
  end
  local function add(run, kind, x, y, z, r)
    local th = table.remove(run.spare) or {}
    th.kind, th.x, th.y, th.z, th.r = kind, x, y, z, r
    th.tier, th.color, th.world, th.taken, th.live = nil, nil, nil, false, true
    run.things[#run.things + 1] = th
    return th
  end
  local function inside(x, y, lim)
    local d = sqrt(x * x + y * y)
    if d > lim then return x * lim / d, y * lim / d end
    return x, y
  end

  local function spawn(run)
    local T, E, O, H = U.TUNNEL, U.ENERGY, U.OBSTACLE, U.HOLE
    local rng = run.rng
    local room = T.R * T.ROOM
    local horizon = run.m + T.AHEAD
    while run.nextRing <= horizon do
      local d = run.nextRing * U.LY_PER_M
      if not run.pull and rng() < S.energyAt(d) then
        local x, y = inside(run.ringX + (rng() * 2 - 1) * E.NEAR, run.ringY + (rng() * 2 - 1) * E.NEAR, room - E.R * 0.5)
        run.ringX, run.ringY = x, y
        add(run, "ring", x, y, run.nextRing - run.m, E.R)
      end
      run.nextRing = run.nextRing + E.GAP
    end
    while run.nextOrb <= horizon do
      local d = run.nextOrb * U.LY_PER_M
      if not run.pull and rng() < S.orbChanceAt(d) then
        local a, rr = rng() * 6.2832, sqrt(rng()) * room
        local x, y = rr * math.cos(a), rr * math.sin(a)
        -- (kept off the ring trail's line where it passes)
        local dx, dy = x - run.ringX, y - run.ringY
        local dd = sqrt(dx * dx + dy * dy)
        if dd < E.R + O.R then
          local k = (E.R + O.R) / max(dd, 0.01)
          x, y = inside(run.ringX + dx * k, run.ringY + dy * k, room)
        end
        add(run, "orb", x, y, run.nextOrb - run.m, O.R)
      end
      run.nextOrb = run.nextOrb + O.GAP
    end
    while run.nextHole <= horizon do
      local d = run.nextHole * U.LY_PER_M
      if not run.pull then
        local a, rr = rng() * 6.2832, sqrt(rng()) * room * 0.8
        S.makeHole(run, rr * math.cos(a), rr * math.sin(a), run.nextHole - run.m, d)
      end
      run.nextHole = run.nextHole + H.GAP
    end
  end
  function S.makeHole(run, x, y, z, d)
    local H = U.HOLE
    local th = add(run, "hole", x, y, z, H.R)
    th.tier = S.tierAt(run.rng, d)
    th.r = H.R + H.RK * (th.tier - 1)
    th.color = S.colorAt(run.rng, d, run.den)
    th.world = S.worldOf(run.rng, th.color)
    th.ly = d
    return th
  end

  local function finish(run, th)
    local tier = th.tier or 1
    run.done = { color = th.color, world = th.world, tier = tier, stars = U.TIERS.STARS[tier] or 3,
      ly = th.ly or run.ly, shiny = S.shinyAt(tier, th.ly or run.ly),
      legend = S.legendOf(run.rng, tier, th.color, run.legendLeft) }
    event(run, "enter", th)
  end

  function S.step(run, dt, sx, sy)
    run.nEvents = 0
    if run.done or dt <= 0 then return run end
    local SP, T, H = U.SPEED, U.TUNNEL, U.HOLE
    run.t = run.t + dt
    -- the speed: the launch, then the drag
    if run.t < SP.LAUNCH_S then
      local u = run.t / SP.LAUNCH_S
      run.speed = SP.START * u * u * (3 - 2 * u)
    else
      if run.speed < SP.START and run.t - dt < SP.LAUNCH_S then run.speed = SP.START end
      run.speed = max(SP.MIN, min(SP.MAX, run.speed - SP.DRAG * dt))
    end
    run.top = max(run.top, run.speed)
    run.stun = max(0, run.stun - dt)
    -- slow enough (or long enough): the nearest hole ahead pulls the rider in, one made if none near
    if not run.pull and run.t >= SP.LAUNCH_S and (run.speed <= H.PULL or run.t >= H.MAX_S) then
      local best
      for _, th in ipairs(run.things) do
        if th.live and th.kind == "hole" and th.z > 12 and th.z < H.PULL_AT * 2 and (not best or th.z < best.z) then best = th end
      end
      run.pull = best or S.makeHole(run, run.x * 0.5, run.y * 0.5, H.PULL_AT, run.ly)
      event(run, "pull", run.pull)
    end
    -- across: steered (eased), or drawn to the pulling hole
    local tx, ty
    if run.pull then
      local th = run.pull
      local k = min(1, dt * 3)
      run.x, run.y = run.x + (th.x - run.x) * k, run.y + (th.y - run.y) * k
      run.vx, run.vy = 0, 0
    else
      tx, ty = (sx or 0) * SP.STEER, (sy or 0) * SP.STEER
      local k = min(1, SP.STEER_EASE * dt)
      run.vx, run.vy = run.vx + (tx - run.vx) * k, run.vy + (ty - run.vy) * k
      run.x, run.y = inside(run.x + run.vx * dt, run.y + run.vy * dt, T.R * T.ROOM)
    end
    -- forward
    local move = run.speed * dt
    run.m = run.m + move
    run.ly = run.m * U.LY_PER_M
    -- what passes the rider this step
    local list = run.things
    local j = 0
    for i = 1, #list do
      local th = list[i]
      local z0 = th.z
      th.z = z0 - move
      if th.live and z0 > 0 and th.z <= 0 then
        local dx, dy = th.x - run.x, th.y - run.y
        local d = sqrt(dx * dx + dy * dy)
        if th.kind == "ring" and not run.pull then
          if d <= th.r then
            th.taken = true
            local E = U.ENERGY
            run.speed = min(SP.MAX, run.speed + E.BOOST + E.CHAIN * run.chain)
            run.chain = min(E.CHAIN_MAX, run.chain + 1)
            run.rings = run.rings + 1
            event(run, "ring", th)
          else
            run.chain = 0
            event(run, "miss", th)
          end
        elseif th.kind == "orb" and not run.pull then
          if run.stun <= 0 and d <= th.r + 0.6 then
            th.taken = true
            run.speed = max(SP.MIN, run.speed - U.OBSTACLE.SLOW)
            run.stun = U.OBSTACLE.STUN_S
            run.chain = 0
            run.orbs = run.orbs + 1
            event(run, "orb", th)
          end
        elseif th.kind == "hole" and not run.done and (th == run.pull or (not run.pull and d <= th.r)) then
          finish(run, th)
        end
      end
      -- (kept a little past the rider for the camera behind it, then let go for reuse)
      if th.z < -12 then
        th.live = false
        run.spare[#run.spare + 1] = th
      else
        j = j + 1
        list[j] = th
      end
    end
    for k = j + 1, #list do list[k] = nil end
    spawn(run)
    return run
  end

  return S
end
