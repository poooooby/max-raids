-- What moves in an Ultra Beast's world while its battle runs, over the battle's field (the game's
-- picture down to its bar's top, as src/battle_weather.lua finds it), at the window's resolution
-- from main's render.hud:
--   deep_sea  dark flakes tumbling down, teal motes glowing as they rise
--   jungle    ash falling from the volcano, embers drifting up past it
--   forest    gold paper fluttering down, shafts of light breathing
--   plant     lightning in the sky (a flash over the field, the thunder), sparks twinkling low
--   ruin      dust hanging in a warm beam of the low sun
--   crater    smoke drifting up, ash falling
--   desert    sand blowing across low down, cyan motes rising off the crystal
-- Every piece at a fixed spot by its index, moving on the clock: nothing made a frame. Fades in as
-- the battle begins and out once it is decided; not drawn under a screen of the battle's (the Bag,
-- the party, a summary, a catch's pages) nor during the Dynamax scene.
--   UA = makeUltraAmbient(mod, { ui = DmaxUi, world = function() -> the battle's world id or nil })
--   UA.draw(viewport) ; UA.last (drivers: { world, drew, strikes })

return function(mod, deps)
  local U = deps.ui
  local floor, max, min, sin, cos, pi, abs = math.floor, math.max, math.min, math.sin, math.cos, math.pi, math.abs

  local UA = {
    FADE_S = 1.2,
    -- (the field's top SKY of its height is the sky: lightning, the beam's source)
    SKY = 0.38,
    deep_sea = { FLAKES = 34, MOTES = 18 },
    jungle = { ASH = 46, EMBERS = 16 },
    forest = { PAPER = 30, SHAFTS = 3 },
    -- a strike every EVERY seconds (give or take half), its flash FLASH_S, the bolt BOLT_S
    plant = { SPARKS = 34, EVERY = 6.5, FLASH_S = 0.5, BOLT_S = 0.36, SE = "SE_THUNDER", SE2 = "SE_THUNDER2" },
    ruin = { DUST = 60 },
    crater = { SMOKE = 9, ASH = 36 },
    desert = { SAND = 46, MOTES = 14 },
  }
  UA.last = { world = nil, drew = 0, strikes = 0 }

  local E = {}
  local function engine()
    if E.Battle then return E end
    local function req(n) local ok, m = pcall(require, n); return ok and type(m) == "table" and m or nil end
    E.Battle = deps.battle or req("src.core.game3.battle")
    E.CatchSeq = req("src.core.game3.battle.catch_seq")
    E.Audio = req("src.core.game3.audio")
    E.Se = req("src.core.game3.se_ids")
    return E
  end

  local function rnd(seed, k) return (sin(seed * 12.9898 + k * 78.233) * 43758.5453) % 1 end

  -- the field (as BattleWeather's: the game's picture to its bar's top)
  local R = { x = 0, y = 0, w = 1, h = 1 }
  local wv = nil
  local function woobleView()
    if wv == nil then
      local ok, m = pcall(mod.find, mod, "gen3-hd-sprites")
      wv = ok and type(m) == "table" and type(m.exports) == "table" and m.exports or false
    end
    return wv or nil
  end
  local function barRow()
    if U.bottomShown and not U.bottomShown() then return 160 end
    local W = woobleView()
    if W and type(W.barTop) == "function" then
      local ok, row = pcall(W.barTop)
      if ok and tonumber(row) then return tonumber(row) end
    end
    return 112
  end
  local function field(viewport)
    local x0, y0 = U.uiPoint(0, 0)
    if not x0 then return false end
    local x1, y1 = U.uiPoint(240, barRow())
    if type(viewport) == "table" and tonumber(viewport.gameWidth) then
      local gx, gy, gw = tonumber(viewport.gameX) or 0, tonumber(viewport.gameY) or 0, tonumber(viewport.gameWidth)
      x0, x1, y0 = min(x0, gx), max(x1, gx + gw), min(y0, gy)
    end
    -- (WoobleView's 3D scene drawing our world: the whole window, the world round it)
    local W = woobleView()
    if W and type(W.battleWorldShown) == "function" then
      local ok, k = pcall(W.battleWorldShown)
      if ok and k then x0, x1, y0 = 0, love.graphics.getWidth(), 0 end
    end
    R.x, R.y, R.w, R.h = x0, y0, max(1, x1 - x0), max(1, y1 - y0)
    return true
  end

  -- a soft round light (made once, from ImageData: no canvas)
  local glowImg = nil
  local function glow()
    if glowImg ~= nil then return glowImg or nil end
    local ok, img = pcall(function()
      local n = 32
      local d = love.image.newImageData(n, n)
      for y = 0, n - 1 do
        for x = 0, n - 1 do
          local dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
          local r = math.sqrt(dx * dx + dy * dy)
          local a = max(0, 1 - r)
          d:setPixel(x, y, 1, 1, 1, a * a)
        end
      end
      local im = love.graphics.newImage(d)
      im:setFilter("linear", "linear")
      return im
    end)
    glowImg = ok and img or false
    return glowImg or nil
  end
  local function soft(G, x, y, r)
    local g = glow()
    if g then G.draw(g, x, y, 0, r / 16, r / 16, 16, 16)
    else G.circle("fill", x, y, r * 0.5, 12) end
  end

  -- a quad's four corners, turned (one table, reused)
  local quad = { 0, 0, 0, 0, 0, 0, 0, 0 }
  local function turnedRect(G, cx, cy, hw, hh, a)
    local c, s = cos(a), sin(a)
    quad[1], quad[2] = cx + (-hw) * c - (-hh) * s, cy + (-hw) * s + (-hh) * c
    quad[3], quad[4] = cx + hw * c - (-hh) * s, cy + hw * s + (-hh) * c
    quad[5], quad[6] = cx + hw * c - hh * s, cy + hw * s + hh * c
    quad[7], quad[8] = cx + (-hw) * c - hh * s, cy + (-hw) * s + hh * c
    G.polygon("fill", quad)
  end

  -- ------- each world

  local function deepSea(G, a, t)
    local D, x0, y0, W, H = UA.deep_sea, R.x, R.y, R.w, R.h
    for i = 1, D.FLAKES do
      local per = 9 + 7 * rnd(3, i)
      local u = (t / per + rnd(4, i)) % 1
      local x = x0 + W * ((rnd(5, i) - 0.25 * u + 0.03 * sin(t * 0.7 + i)) % 1)
      local y = y0 + H * (u * 1.1 - 0.05)
      local sz = H * (0.006 + 0.01 * rnd(6, i))
      local spin = t * (0.8 + rnd(7, i) * 1.6) + i
      G.setColor(0.02, 0.02, 0.06, a * 0.75 * sin(u * pi))
      turnedRect(G, x, y, sz * abs(cos(spin)) + 0.5, sz * 0.45, spin * 0.5)
    end
    G.setBlendMode("add")
    for i = 1, D.MOTES do
      local per = 11 + 6 * rnd(13, i)
      local u = (t / per + rnd(14, i)) % 1
      local x = x0 + W * ((rnd(15, i) + 0.04 * sin(t * 0.5 + i * 2)) % 1)
      local y = y0 + H * (1 - u)
      local pulse = 0.6 + 0.4 * sin(t * 2.3 + i * 1.7)
      G.setColor(0.25, 0.95, 0.7, a * 0.55 * sin(u * pi) * pulse)
      soft(G, x, y, H * (0.02 + 0.015 * rnd(16, i)))
      G.setColor(0.8, 1, 0.9, a * 0.8 * sin(u * pi) * pulse)
      G.circle("fill", x, y, max(1, H * 0.003), 8)
    end
    G.setBlendMode("alpha")
  end

  local function jungle(G, a, t)
    local D, x0, y0, W, H = UA.jungle, R.x, R.y, R.w, R.h
    for i = 1, D.ASH do
      local per = 7 + 5 * rnd(23, i)
      local u = (t / per + rnd(24, i)) % 1
      local x = x0 + W * ((rnd(25, i) - 0.18 * u + 0.015 * sin(t * 1.3 + i)) % 1)
      local y = y0 + H * (u * 1.1 - 0.05)
      local g = 0.28 + 0.25 * rnd(26, i)
      G.setColor(g, g * 0.95, g * 0.95, a * 0.6 * sin(u * pi))
      G.circle("fill", x, y, max(1, H * (0.003 + 0.004 * rnd(27, i))), 6)
    end
    G.setBlendMode("add")
    for i = 1, D.EMBERS do
      local per = 5 + 4 * rnd(33, i)
      local u = (t / per + rnd(34, i)) % 1
      -- (from the volcano's side, the right, lifting and drifting)
      local x = x0 + W * ((0.55 + 0.45 * rnd(35, i) - 0.2 * u + 0.03 * sin(t * 2 + i * 3)) % 1)
      local y = y0 + H * (0.9 - u * 0.85)
      local fl = 0.6 + 0.4 * sin(t * 9 + i * 5)
      G.setColor(1, 0.45, 0.12, a * 0.7 * sin(u * pi) * fl)
      soft(G, x, y, H * 0.018)
      G.setColor(1, 0.85, 0.5, a * sin(u * pi) * fl)
      G.circle("fill", x, y, max(1, H * 0.0035), 6)
    end
    G.setBlendMode("alpha")
  end

  local function forest(G, a, t)
    local D, x0, y0, W, H = UA.forest, R.x, R.y, R.w, R.h
    -- the shafts: slanted from the top, breathing, added light
    G.setBlendMode("add")
    for i = 1, D.SHAFTS do
      local cx = x0 + W * (0.2 + 0.3 * (i - 1) + 0.05 * sin(t * 0.13 + i))
      local br = 0.5 + 0.5 * sin(t * 0.35 + i * 2.1)
      local wTop, wFoot, lean = W * 0.035, W * 0.09, W * 0.16
      for k = 1, 4 do
        local s = k / 4
        G.setColor(1, 1, 0.8, a * 0.035 * br)
        quad[1], quad[2] = cx - wTop * s, y0
        quad[3], quad[4] = cx + wTop * s, y0
        quad[5], quad[6] = cx + lean + wFoot * s, y0 + H
        quad[7], quad[8] = cx + lean - wFoot * s, y0 + H
        G.polygon("fill", quad)
      end
    end
    G.setBlendMode("alpha")
    -- the paper: gold slips fluttering down, turning over (their width by the turn)
    for i = 1, D.PAPER do
      local per = 8 + 6 * rnd(43, i)
      local u = (t / per + rnd(44, i)) % 1
      local x = x0 + W * ((rnd(45, i) + 0.05 * sin(t * 1.1 + i * 2) - 0.08 * u) % 1)
      local y = y0 + H * (u * 1.1 - 0.05)
      local flip = cos(t * (2 + 2 * rnd(46, i)) + i)
      local sz = H * (0.008 + 0.006 * rnd(47, i))
      local lit = 0.75 + 0.25 * flip
      G.setColor(0.98 * lit, 0.8 * lit, 0.3 * lit, a * 0.95 * sin(u * pi))
      turnedRect(G, x, y, sz * abs(flip) + 0.5, sz * 0.6, sin(t * 1.4 + i) * 0.8)
    end
  end

  -- the lightning: a strike's window and where, from its index (k = the strike's number)
  local bolt = {}
  for i = 1, 26 do bolt[i] = 0 end
  local lastStrike = -1
  local function plant(G, a, t, sounds)
    local D, x0, y0, W, H = UA.plant, R.x, R.y, R.w, R.h
    local k = floor(t / D.EVERY)
    local at = (k + 0.15 + 0.6 * rnd(51, k)) * D.EVERY
    local since = t - at
    if since >= 0 and since < D.FLASH_S then
      if k ~= lastStrike then
        lastStrike = k
        UA.last.strikes = UA.last.strikes + 1
        if sounds and E.Audio and E.Audio.playSe and E.Se then
          local name = rnd(52, k) < 0.5 and D.SE or D.SE2
          if E.Se[name] then pcall(E.Audio.playSe, E.Se[name]) end
        end
      end
      local f = 1 - since / D.FLASH_S
      -- (the flash: the field lit, flickering twice)
      G.setBlendMode("add")
      local fl = f * f * (since < 0.08 and 1 or (since > 0.12 and since < 0.18) and 0.8 or 0.45)
      G.setColor(0.5, 0.62, 1, a * 0.32 * fl)
      G.rectangle("fill", x0, y0, W, H)
      -- (the bolt: down from the sky's top through the band, jagged, branching once)
      if since < D.BOLT_S then
        local bx = x0 + W * (0.15 + 0.7 * rnd(53, k))
        local n = 12
        local yTop, yFoot = y0, y0 + H * UA.SKY * (0.8 + 0.3 * rnd(54, k))
        for j = 0, n do
          local s = j / n
          bolt[j * 2 + 1] = bx + W * 0.03 * (rnd(55 + j, k) - 0.5) * (j > 0 and 1 or 0) + W * 0.02 * s * (rnd(56, k) - 0.5)
          bolt[j * 2 + 2] = yTop + (yFoot - yTop) * s
        end
        local ba = a * (1 - since / D.BOLT_S)
        G.setLineJoin("miter")
        G.setColor(0.35, 0.5, 1, ba * 0.5)
        G.setLineWidth(max(3, H * 0.014))
        G.line(bolt)
        G.setColor(0.92, 0.96, 1, ba)
        G.setLineWidth(max(1, H * 0.004))
        G.line(bolt)
        -- (the branch, off a third of the way down)
        local j0 = 4
        local x1, y1 = bolt[j0 * 2 + 1], bolt[j0 * 2 + 2]
        local dir = rnd(57, k) < 0.5 and -1 or 1
        G.setColor(0.8, 0.88, 1, ba * 0.7)
        G.line(x1, y1, x1 + dir * W * 0.03, y1 + H * 0.06, x1 + dir * W * 0.045, y1 + H * 0.1)
        G.setColor(0.55, 0.7, 1, ba * 0.6)
        soft(G, bx, yTop + H * 0.02, H * 0.25)
      end
      G.setBlendMode("alpha")
    end
    -- the sparks over the plain: points of light coming and going, low down
    G.setBlendMode("add")
    for i = 1, D.SPARKS do
      local per = 1.6 + 2.4 * rnd(61, i)
      local u = (t / per + rnd(62, i)) % 1
      local cyc = floor(t / per + rnd(62, i))
      local x = x0 + W * rnd(63 + cyc % 7, i)
      local y = y0 + H * (0.45 + 0.55 * rnd(64 + cyc % 5, i))
      local tw = sin(u * pi) ^ 3
      local r = max(1, H * 0.005) * (0.5 + tw)
      G.setColor(0.55, 0.85, 1, a * 0.4 * tw)
      soft(G, x, y, r * 4)
      G.setColor(0.9, 0.98, 1, a * tw)
      G.rectangle("fill", x - r * 2, y - 0.5, r * 4, 1)
      G.rectangle("fill", x - 0.5, y - r * 2, 1, r * 4)
    end
    G.setBlendMode("alpha")
  end

  local function ruin(G, a, t)
    local D, x0, y0, W, H = UA.ruin, R.x, R.y, R.w, R.h
    G.setBlendMode("add")
    -- the beam: down from the sun, top left, slowly breathing
    local br = 0.75 + 0.25 * sin(t * 0.3)
    for k = 1, 5 do
      local s = k / 5
      G.setColor(1, 0.82, 0.55, a * 0.03 * br)
      quad[1], quad[2] = x0 + W * (0.12 - 0.05 * s), y0
      quad[3], quad[4] = x0 + W * (0.2 + 0.05 * s), y0
      quad[5], quad[6] = x0 + W * (0.62 + 0.14 * s), y0 + H
      quad[7], quad[8] = x0 + W * (0.42 - 0.14 * s), y0 + H
      G.polygon("fill", quad)
    end
    -- the dust: slow, drifting, catching the light (brighter in the beam)
    for i = 1, D.DUST do
      local per = 14 + 10 * rnd(73, i)
      local u = (t / per + rnd(74, i)) % 1
      local fx = (rnd(75, i) + 0.15 * u + 0.02 * sin(t * 0.6 + i)) % 1
      local fy = (rnd(76, i) + 0.06 * sin(t * 0.4 + i * 1.3)) % 1
      local inBeam = max(0, 1 - abs(fx - (0.16 + 0.42 * fy)) / 0.16)
      local tw = 0.5 + 0.5 * sin(t * (1 + rnd(77, i)) + i)
      G.setColor(1, 0.86, 0.62, a * (0.12 + 0.6 * inBeam) * tw * sin(u * pi))
      G.circle("fill", x0 + W * fx, y0 + H * fy, max(0.8, H * 0.0035), 6)
    end
    G.setBlendMode("alpha")
  end

  local function crater(G, a, t)
    local D, x0, y0, W, H = UA.crater, R.x, R.y, R.w, R.h
    -- the smoke: big soft puffs rising slowly, leaning right, thinning
    for i = 1, D.SMOKE do
      local per = 18 + 10 * rnd(83, i)
      local u = (t / per + rnd(84, i)) % 1
      local x = x0 + W * ((rnd(85, i) + 0.12 * u) % 1)
      local y = y0 + H * (0.7 - 0.8 * u)
      local r = H * (0.12 + 0.2 * u)
      G.setColor(0.3, 0.28, 0.24, a * 0.13 * sin(u * pi))
      soft(G, x, y, r)
      soft(G, x + r * 0.35, y - r * 0.2, r * 0.7)
    end
    -- the ash: pale flecks falling
    for i = 1, D.ASH do
      local per = 8 + 6 * rnd(93, i)
      local u = (t / per + rnd(94, i)) % 1
      local x = x0 + W * ((rnd(95, i) + 0.1 * u + 0.02 * sin(t + i)) % 1)
      local y = y0 + H * (u * 1.1 - 0.05)
      local g = 0.55 + 0.3 * rnd(96, i)
      G.setColor(g, g * 0.97, g * 0.9, a * 0.55 * sin(u * pi))
      G.circle("fill", x, y, max(1, H * (0.003 + 0.003 * rnd(97, i))), 6)
    end
  end

  local function desert(G, a, t)
    local D, x0, y0, W, H = UA.desert, R.x, R.y, R.w, R.h
    -- the sand: streaks blowing across the low half, left to right
    for i = 1, D.SAND do
      local per = 1.4 + 1.2 * rnd(103, i)
      local u = (t / per + rnd(104, i)) % 1
      local cyc = floor(t / per + rnd(104, i))
      local y = y0 + H * (0.5 + 0.5 * rnd(105 + cyc % 5, i))
      local x = x0 + W * (u * 1.3 - 0.15)
      local len = W * (0.03 + 0.05 * rnd(106, i))
      G.setColor(0.96, 0.88, 0.7, 0.4 * a * sin(u * pi))
      G.setLineWidth(max(1, H * 0.003))
      G.line(x, y, x + len, y - len * 0.04)
    end
    -- the motes: cyan, lifting off the crystal
    G.setBlendMode("add")
    for i = 1, D.MOTES do
      local per = 6 + 5 * rnd(113, i)
      local u = (t / per + rnd(114, i)) % 1
      local x = x0 + W * ((rnd(115, i) + 0.03 * sin(t * 1.5 + i)) % 1)
      local y = y0 + H * (0.75 - 0.6 * u)
      G.setColor(0.3, 0.9, 1, a * 0.5 * sin(u * pi))
      soft(G, x, y, H * 0.022)
      G.setColor(0.85, 1, 1, a * 0.9 * sin(u * pi))
      G.circle("fill", x, y, max(1, H * 0.003), 6)
    end
    G.setBlendMode("alpha")
    G.setLineWidth(1)
  end

  local DRAW = { deep_sea = deepSea, jungle = jungle, forest = forest, plant = plant, ruin = ruin,
    crater = crater, desert = desert }
  UA.WORLDS = DRAW

  -- what shows: the world, since when; decided since when
  local S = { world = nil, t0 = 0, off = nil }

  function UA.draw(viewport)
    engine()
    local L = UA.last
    local now = love.timer and love.timer.getTime() or 0
    local world = deps.world and deps.world() or nil
    local Battle = E.Battle
    local st = world and DRAW[world] and Battle and Battle.isActive and Battle.isActive() and Battle.getState and Battle.getState() or nil
    if not st then
      S.world, S.off, L.world = nil, nil, nil
      return
    end
    if S.world ~= world then S.world, S.t0, S.off = world, now, nil end
    L.world = world
    local over = st.over == true
    if not over and E.CatchSeq and E.CatchSeq.catchResult then
      local okC, res = pcall(E.CatchSeq.catchResult)
      over = okC and res ~= nil
    end
    if over and not S.off then S.off = now end
    local a = min(1, (now - S.t0) / UA.FADE_S)
    if S.off then a = min(a, 1 - (now - S.off) / UA.FADE_S) end
    if a <= 0 then return end
    if (U.screenOver and U.screenOver()) or (U.sceneOn and U.sceneOn()) then return end
    if U.noteUiMap then pcall(U.noteUiMap) end
    if not field(viewport) then return end
    local G = love.graphics
    G.push("all")
    G.origin()
    G.setShader()
    G.setScissor(floor(R.x), floor(R.y), math.ceil(R.w), math.ceil(R.h))
    DRAW[world](G, a, now - S.t0, not S.off)
    G.pop()
    L.drew = L.drew + 1
  end

  return UA
end
