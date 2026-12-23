-- The Dynamax look on the raid pad's Kanto Gear move screen (src/gear_raid_view.lua), in the skin's
-- 240 x 216 space. In the colours of WoobleDex's Dynamax move screen on the Gear (its
-- src/gear_screen.lua THEMES.dynamax), so a raid and the game's own battles read alike:
--
--   L.key(G, H, btn, t)    the DYNAMAX key over the team strip's VS: the Dynamax icon in place of the
--                          skin's word ("D-MAX"), swelling; picked, a red halo pulsing round it
--   L.back(G, H, t, a)     while Dynamax is picked or on: the ground in red (the skin's Light / Dark),
--                          the Dynamax pattern drifting as cloud, cloud banks, rings of energy pulsing
--                          out from the key, motes rising, the skin's own pattern (Pokegear's stripes,
--                          C-Gear's hex dots) over it; `a` its fade in
--   L.glow(G, H, rc, slot, t, a) / L.trim(...)  a card's red glow under it and its edge over it
--   L.crackle(...)         red electricity running along a card's edge now and then
--   L.rim(G, H, t, a)      a rim of red energy round the screen, breathing
--
-- Still while the Gear's UI motion is off (the caller passes a fixed t). Every draw makes no tables:
-- the bolts' points, motes and quads are made once.
return function(mod)
  local L = {}
  local sin, cos, floor, max, min, pi = math.sin, math.cos, math.floor, math.max, math.min, math.pi
  local W, H0 = 240, 216

  L.ICON = "assets/dmax/icon_dynamax.png"
  L.PATTERN = "assets/dmax/pattern.png"
  L.KEY = {
    TONE = { 0.80, 0.16, 0.30, 1 },   -- the key, picked (the skin's ramp of it)
    IDLE = { 0.62, 0.30, 0.38, 1 },   -- not picked
    GLOW = { 1.00, 0.24, 0.44 },      -- its halo
    PULSE = 0.10, PULSE_IDLE = 0.05,  -- the icon's swell (a share of its size)
    SPEED = 4, SPEED_IDLE = 2.5,      -- radians a second
    OPTS = { radius = 5, lip = 3, chamfer = 4 },
  }
  -- WoobleDex's dynamax theme: base (dark ground), light (light ground), glow (round the cards), trim
  L.THEME = { base = { 0.30, 0.03, 0.12 }, light = { 1.00, 0.86, 0.90 }, glow = { 1.00, 0.24, 0.44 },
    trim = { 1.00, 0.42, 0.56 } }
  L.BACK = {
    FADE_S = 0.35,                     -- the look fading in once picked
    PATTERN_A = { dark = 0.34, light = 0.22 }, PATTERN_V = 7,  -- the drifting pattern, px a second
    CLOUDS = 9, CLOUD_A = { dark = 0.30, light = 0.26 },
    RINGS = 3, RING_S = 2.4,           -- rings out from the key, each over RING_S seconds
    MOTES = 26, MOTE_V = { 10, 26 },   -- px a second, rising
    BOLT_EVERY = 0.7, BOLT_S = 0.24, BOLT_N = 8,  -- a crackle each BOLT_EVERY s, lit BOLT_S, its joints
    RIM_W = 12,                        -- the red rim round the screen, px
  }

  local function imageAt(path, filter)
    local ok, img = pcall(function()
      local img = love.graphics.newImage(love.filesystem.newFileData(assert(mod:read(path)), path))
      img:setFilter(filter, filter)
      return img
    end)
    if not ok then mod.log:warn("the Gear pad's Dynamax look: %s did not load (%s)", path, tostring(img)) end
    return ok and img or false
  end

  local st = { icon = nil, pattern = nil, patQuad = nil, soft = nil, ramps = {} }
  local function icon()
    if st.icon == nil then st.icon = imageAt(L.ICON, "linear") end
    return st.icon or nil
  end
  local function pattern()
    if st.pattern == nil then
      st.pattern = imageAt(L.PATTERN, "linear")
      if st.pattern then
        st.pattern:setWrap("repeat", "repeat")
        local pw, ph = st.pattern:getDimensions()
        st.patQuad = love.graphics.newQuad(0, 0, W, H0, pw, ph)
      end
    end
    return st.pattern or nil
  end
  -- a soft round puff (white, its alpha falling off), made once
  local function soft()
    if st.soft == nil then
      local ok, img = pcall(function()
        local n = 64
        local d = love.image.newImageData(n, n)
        d:mapPixel(function(x, y)
          local dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
          local r = math.sqrt(dx * dx + dy * dy)
          local a = r >= 1 and 0 or (1 - r) ^ 1.6
          return 1, 1, 1, a
        end)
        local img = love.graphics.newImage(d)
        img:setFilter("linear", "linear")
        return img
      end)
      st.soft = ok and img or false
    end
    return st.soft or nil
  end
  local function ramp(H, which, c)
    if st.ramps[which] == nil then
      local v4 = H.v4
      st.ramps[which] = v4 and v4.rampOf and v4.rampOf(c) or false
    end
    return st.ramps[which] or nil
  end

  -- ------- the key

  function L.key(G, H, btn, t)
    local rc = H.battleWildActionRect
    local img = icon()
    if not (rc and img) then return H:battleActionButton(btn) end
    local K = L.KEY
    local armed = btn.armed
    if armed then
      local g = K.GLOW
      G.setColor(g[1], g[2], g[3], 0.55 + 0.35 * sin(t * K.SPEED))
      G.rectangle("fill", rc.x - 2, rc.y - 2, rc.w + 4, rc.h + 4, 7, 7)
    end
    local pressed = H:beginPress(rc.x, rc.y, rc.w, rc.h)
    local rp, off = ramp(H, armed and "on" or "off", armed and K.TONE or K.IDLE), 0
    if rp and H.v4Button then
      off = H:v4Button(rc.x, rc.y, rc.w, rc.h, rp, K.OPTS) or 0
    else
      local c = armed and K.TONE or K.IDLE
      G.setColor(c[1], c[2], c[3], 1)
      G.rectangle("fill", rc.x, rc.y, rc.w, rc.h, 5, 5)
    end
    local iw, ih = img:getDimensions()
    local cx, cy = rc.x + rc.w / 2, rc.y + off + (rc.h - 3) / 2
    local size = rc.h - 3
    local k = size / max(iw, ih)
    if armed then
      -- (a soft light behind the icon, breathing with it)
      local s = soft()
      if s then
        local sw = s:getWidth()
        local gk = (size * 1.5) / sw * (1 + 0.12 * sin(t * K.SPEED))
        G.setColor(1, 0.75, 0.82, 0.55)
        G.draw(s, cx, cy, 0, gk, gk, sw / 2, sw / 2)
      end
      k = k * (1 + K.PULSE * sin(t * K.SPEED))
    else
      k = k * (1 + K.PULSE_IDLE * sin(t * K.SPEED_IDLE))
    end
    G.setColor(1, 1, 1, armed and 1 or 0.85)
    G.draw(img, cx, cy, 0, k, k, iw / 2, ih / 2)
    if armed then
      -- (a glint crossing the key now and then)
      local s = (t * 0.45) % 1
      if s < 0.25 then
        local u = s / 0.25
        local gx = rc.x - 8 + u * (rc.w + 16)
        G.setColor(1, 1, 1, 0.35 * sin(u * pi))
        G.polygon("fill", gx, rc.y + off + 1, gx + 5, rc.y + off + 1, gx + 1, rc.y + off + rc.h - 4,
          gx - 4, rc.y + off + rc.h - 4)
      end
    end
    H:endPress(pressed)
    if H.wantAmbient then H:wantAmbient(0.3) end
  end

  -- ------- the backdrop

  local ground, deep = { 0, 0, 0 }, { 0, 0, 0 }
  local function mixInto(out, a, b, k)
    out[1] = a[1] + (b[1] - a[1]) * k
    out[2] = a[2] + (b[2] - a[2]) * k
    out[3] = a[3] + (b[3] - a[3]) * k
    return out
  end

  -- the motes and bolts, fixed once (a deterministic scatter: no rng, no tables per draw)
  local motes = {}
  for i = 1, L.BACK.MOTES do
    local h1 = (i * 0.618034) % 1
    local h2 = (i * 0.414214 + 0.3) % 1
    motes[i] = { x = 6 + h1 * (W - 12), ph = h2, v = L.BACK.MOTE_V[1] + ((i * 7) % 11) / 10 * (L.BACK.MOTE_V[2] - L.BACK.MOTE_V[1]),
      s = 1 + (i % 3), sway = 2 + (i % 4), pink = i % 3 == 0 }
  end
  local boltPts = {}
  for k = 1, (L.BACK.BOLT_N + 1) * 2 do boltPts[k] = 0 end
  local function hash(n)
    local x = sin(n * 12.9898 + 78.233) * 43758.5453
    return x - floor(x)
  end

  local function skinPattern(G, H, t, a)
    local pa = (H.dark and 0.06 or 0.08) * a
    if H.skinName == "cgear" then
      local lit = floor(t * 3) % 14
      for row = 0, 14 do
        local y = row * 16 + 4
        local shift = (row % 2) * 8
        G.setColor(1, 1, 1, row == lit and pa * 2.5 or pa)
        for col = 0, 15 do G.rectangle("fill", col * 16 + shift + 3, y, 2, 2) end
      end
    else
      G.setColor(1, 1, 1, pa)
      local off = (t * 6) % 16
      for k = -16, W + H0, 16 do
        local x = k + off
        G.polygon("fill", x, 0, x + 6, 0, x + 6 - H0, H0, x - H0, H0)
      end
    end
  end

  function L.back(G, H, t, a)
    if a <= 0 then return end
    local B, th = L.BACK, L.THEME
    local dark = H.dark
    -- the ground: the change's colour mixed a quarter with the skin's, deeper toward the foot
    if dark then
      mixInto(ground, th.base, th.base, 0)
      deep[1], deep[2], deep[3] = th.base[1] * 0.55, th.base[2] * 0.55, th.base[3] * 0.55
    else
      mixInto(ground, th.light, th.light, 0)
      mixInto(deep, th.light, th.glow, 0.35)
    end
    local skinBg = H.colors and H.colors.bg
    if type(skinBg) == "table" then mixInto(ground, ground, skinBg, 0.25) end
    for band = 0, 7 do
      local k = band / 7
      G.setColor(ground[1] + (deep[1] - ground[1]) * k, ground[2] + (deep[2] - ground[2]) * k,
        ground[3] + (deep[3] - ground[3]) * k, a)
      G.rectangle("fill", 0, band * 27, W, 28)
    end

    -- the Dynamax pattern drifting left, as the giants wear it
    local pat = pattern()
    if pat then
      local pw, ph = pat:getDimensions()
      st.patQuad:setViewport((t * B.PATTERN_V) % pw, (t * B.PATTERN_V * 0.35) % ph, W, H0, pw, ph)
      -- (on the dark ground it lights the red; on the light one it lies over it)
      G.setColor(1, 1, 1, (dark and B.PATTERN_A.dark or B.PATTERN_A.light) * a)
      if dark then G.setBlendMode("add") end
      G.draw(pat, st.patQuad, 0, 0)
      G.setBlendMode("alpha")
    end

    -- cloud banks: soft puffs drifting, red and pink, slowly breathing
    local s = soft()
    if s then
      local sw = s:getWidth()
      local ca = dark and B.CLOUD_A.dark or B.CLOUD_A.light
      for i = 0, B.CLOUDS - 1 do
        local speed = 4 + (i % 4) * 2.5
        local x = (i * 61 - t * speed) % (W + 140) - 70
        local y = 14 + (i * 53) % 196 + sin(t * 0.5 + i) * 7
        local sc = (60 + (i % 3) * 26) / sw * (1 + 0.06 * sin(t * 0.8 + i * 1.7))
        if i % 2 == 0 then G.setColor(1, 0.30, 0.48, ca * a)
        else G.setColor(0.95, 0.12, 0.28, ca * 0.85 * a) end
        G.draw(s, x, y, 0, sc * 1.6, sc, sw / 2, sw / 2)
      end
    end

    -- rings of energy pulsing out from the key (the strip's VS)
    local rc = H.battleWildActionRect
    local kx, ky = rc and rc.x + rc.w / 2 or W / 2, rc and rc.y + rc.h / 2 or 15
    G.setLineWidth(2)
    for i = 0, B.RINGS - 1 do
      local u = ((t / B.RING_S) + i / B.RINGS) % 1
      local rad = 14 + u * 150
      G.setColor(1, 0.36, 0.52, (1 - u) * (1 - u) * (dark and 0.45 or 0.55) * a)
      G.ellipse("line", kx, ky, rad, rad * 0.62, 48)
    end
    G.setLineWidth(1)

    -- motes rising, swaying, fading out near the top
    for i = 1, #motes do
      local m = motes[i]
      local y = H0 + 6 - ((t * m.v + m.ph * (H0 + 12)) % (H0 + 12))
      local x = m.x + sin(t * 1.3 + i) * m.sway
      local fade = min(1, y / 60)
      if m.pink then G.setColor(1, 0.72, 0.82, 0.75 * fade * a) else G.setColor(1, 0.28, 0.40, 0.85 * fade * a) end
      G.rectangle("fill", floor(x), floor(y), m.s, m.s)
    end

    skinPattern(G, H, t, a)
    if H.wantAmbient then H:wantAmbient(0.5, 1 / 24) end
  end

  -- ------- the cards

  -- under a live card: its glow, breathing; rc { x, y, w, h }, face its height less its lip
  function L.glow(G, H, rc, slot, t, a)
    local g = L.THEME.glow
    G.setColor(g[1], g[2], g[3], (0.30 + 0.18 * sin(t * 3 + slot)) * a)
    G.rectangle("fill", rc.x - 2, rc.y - 2, rc.w + 4, rc.h, 8, 8)
  end

  -- over it: a red edge pulsing
  function L.trim(G, H, rc, face, slot, t, a, off)
    local x, y, w = rc.x, rc.y + (off or 0), rc.w
    local tr = L.THEME.trim
    G.setLineWidth(2)
    G.setColor(tr[1], tr[2], tr[3], (0.65 + 0.35 * sin(t * 4 + slot)) * a)
    G.rectangle("line", x + 1, y + 1, w - 2, face - 2, 6, 6)
    G.setLineWidth(1)
  end

  -- red electricity crackling along a card's edge now and then, as it sheds off a giant: rects the
  -- cards, live[slot] those lit, face(rc) a card's face height
  local function edgePoint(x, y, w, h, d)
    local p = 2 * (w + h)
    d = d % p
    if d < w then return x + d, y, 0, -1 end
    d = d - w
    if d < h then return x + w, y + d, 1, 0 end
    d = d - h
    if d < w then return x + w - d, y + h, 0, 1 end
    return x, y + h - (d - w), -1, 0
  end
  function L.crackle(G, H, rects, live, lip, t, a)
    local B = L.BACK
    local n = floor(t / B.BOLT_EVERY)
    local life = t - n * B.BOLT_EVERY
    if life >= B.BOLT_S then return end
    -- (the card: the n-th live one, picked by the hash)
    local count = 0
    for k = 1, 4 do if live[k] then count = count + 1 end end
    if count == 0 then return end
    local want = floor(hash(n + 0.1) * count) + 1
    local rc
    for k = 1, 4 do
      if live[k] then
        want = want - 1
        if want == 0 then rc = rects[k] break end
      end
    end
    if not rc then return end
    local w, h = rc.w, rc.h - lip
    local per = 2 * (w + h)
    local start = hash(n + 0.37) * per
    local len = 30 + hash(n + 0.71) * 40
    local N = B.BOLT_N
    local wob = floor(life * 40)
    for k = 0, N do
      local px, py, nx, ny = edgePoint(rc.x, rc.y, w, h, start + len * k / N)
      local out = (k == 0 or k == N) and 0 or (hash(n * 13 + k + wob) - 0.3) * 7
      boltPts[k * 2 + 1] = px + nx * out
      boltPts[k * 2 + 2] = py + ny * out
    end
    local fl = 1 - life / B.BOLT_S
    G.setLineJoin("bevel")
    G.setLineWidth(3)
    G.setColor(1, 0.20, 0.38, 0.55 * fl * a)
    G.line(boltPts)
    G.setLineWidth(1)
    G.setColor(1, 0.90, 0.94, fl * a)
    G.line(boltPts)
    -- (a spark at its head)
    local hx, hy = boltPts[N * 2 + 1], boltPts[N * 2 + 2]
    G.setColor(1, 0.85, 0.90, 0.9 * fl * a)
    G.polygon("fill", hx, hy - 3, hx + 1, hy, hx, hy + 3, hx - 1, hy)
    G.polygon("fill", hx - 3, hy, hx, hy - 1, hx + 3, hy, hx, hy + 1)
  end

  -- a rim of red energy round the screen's edge, breathing, over everything but the key
  local rim = nil
  local function rimMesh()
    if rim == nil then
      local ok, m = pcall(function()
        local d = L.BACK.RIM_W
        local o = { { 0, 0 }, { W, 0 }, { W, H0 }, { 0, H0 } }
        local i = { { d, d }, { W - d, d }, { W - d, H0 - d }, { d, H0 - d } }
        local v = {}
        for k = 1, 5 do
          local c = (k - 1) % 4 + 1
          v[#v + 1] = { o[c][1], o[c][2], 0, 0, 1, 1, 1, 1 }
          v[#v + 1] = { i[c][1], i[c][2], 0, 0, 1, 1, 1, 0 }
        end
        return love.graphics.newMesh(v, "strip", "static")
      end)
      rim = ok and m or false
    end
    return rim or nil
  end
  function L.rim(G, H, t, a)
    local m = rimMesh()
    if not m then return end
    local g = L.THEME.glow
    G.setColor(g[1], g[2], g[3], (H.dark and 0.50 or 0.42) * (0.75 + 0.25 * sin(t * 2.2)) * a)
    G.draw(m)
  end

  return L
end
