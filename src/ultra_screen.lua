-- An Ultra Wormhole's screen (the den screen's phase "den" while r.ultra; src/den_screen.lua keeps
-- the cursor, the presses and the taps, this draws it and notes where each button is): a nebula
-- drifting behind, crystal shards and stars; a title tab in the wormhole's colour; the wormhole
-- itself in a ring of ticks, light spiralling into it, and what most likely lies beyond; the
-- rider's card with the rider turning in 3D (its emblem until the model is made); ENTER and EXIT;
-- the hints along the foot. Its parts rise in one after another as it opens, a focus ring glides
-- between them. (No team to pick: the battle beyond is the game's own, with the party.)
--   US = makeUltraScreen(mod, { Rd, Den, UI, T, Pokemon })
--   US.draw(G, w, h, r)     the screen (Den.where filled for the taps)
--   US.ground(G, w, h, t)   the nebula alone (a portrait screen's ground past the box)
local floor, min, max, abs, sqrt, sin, cos, pi, exp = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi, math.exp

return function(mod, deps)
  local Rd, Den, UI = deps.Rd, deps.Den, deps.UI
  local T = deps.T
  local US = {}

  -- what lies behind each light, most likely (English: translated where drawn)
  US.BEYOND = {
    red = { T.mark("Cliff World"), T.mark("Sheer cliffs and winds that never rest.") },
    blue = { T.mark("Water World"), T.mark("An endless sea under a pale sky.") },
    green = { T.mark("Rocky World"), T.mark("Towers of stone, and those who dwell in them.") },
    yellow = { T.mark("Cave World"), T.mark("Deep caverns glittering with crystal.") },
    white = { T.mark("Ultra Beast worlds"), T.mark("Strange lands where the Ultra Beasts live.") },
  }
  -- (the white light's in a game without the Ultra Beasts: HeartGold, SoulSilver)
  US.DISTANT = { T.mark("Distant worlds"), T.mark("Strange lands at the far end of Ultra Space.") }
  US.LIGHT_NAME = {
    red = T.mark("Red light"), blue = T.mark("Blue light"), green = T.mark("Green light"),
    yellow = T.mark("Yellow light"), white = T.mark("White light"),
  }
  US.RIDER_WORDS = {
    solgaleo = T.mark("Blazes through on sunlight."),
    lunala = T.mark("Glides through on moonlight."),
  }
  US.RIDER_NAME = { solgaleo = "Solgaleo", lunala = "Lunala" }
  -- the entrance: each part `EACH` after the one before, `DUR` long, risen `RISE` (in u)
  US.IN = { EACH = 0.05, DUR = 0.42, RISE = 14 }

  -- ------- the nebula: violet and magenta clouds turning slowly, the wormhole's light in them,
  -- stars twinkling, the corners darkened
  local NEBULA_GLSL = [[
extern number time;
extern vec3 tint;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
  float s = 0.0, a = 0.5;
  for (int i = 0; i < 5; i++) { s += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
  return s;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 res = love_ScreenSize.xy;
  vec2 uv = sc / res.y;
  float t = time * 0.025;
  vec2 q = uv * 1.7;
  vec2 w = vec2(fbm(q + vec2(t, -t * 0.7)), fbm(q + vec2(5.2 - t * 0.6, 1.3 + t)));
  float n = fbm(q + 2.4 * w + vec2(0.0, t * 0.5));
  vec3 col = mix(vec3(0.025, 0.015, 0.075), vec3(0.24, 0.1, 0.46), smoothstep(0.32, 0.82, n));
  col = mix(col, vec3(0.55, 0.14, 0.48), smoothstep(0.5, 0.95, n * (0.4 + w.x)) * 0.55);
  col += tint * smoothstep(0.6, 1.0, n) * 0.22;
  // a faint band of light across, slanting
  col += vec3(0.25, 0.2, 0.55) * exp(-pow((uv.y - uv.x * 0.35 - 0.2) * 3.0, 2.0)) * 0.12;
  // stars: one in some cells, twinkling, a few larger with a cross of light
  vec2 g = sc / (res.y / 14.0);
  vec2 id = floor(g);
  vec2 f = fract(g) - 0.5;
  vec2 o = vec2(hash(id), hash(id + 3.1)) - 0.5;
  vec2 dv = f - o * 0.7;
  float d = length(dv);
  float tw = 0.55 + 0.45 * sin(time * (1.5 + hash(id + 5.0) * 2.0) + hash(id + 7.0) * 30.0);
  float on = step(0.5, hash(id + 11.0));
  float big = step(0.92, hash(id + 13.0));
  float star = smoothstep(0.05 + big * 0.03, 0.0, d) * on * tw;
  star += big * on * tw * 0.5 * (smoothstep(0.012, 0.0, abs(dv.x)) + smoothstep(0.012, 0.0, abs(dv.y))) * smoothstep(0.25, 0.0, d);
  col += vec3(0.85, 0.86, 1.0) * star;
  vec2 c = sc / res - 0.5;
  col *= 1.0 - dot(c, c) * 1.1;
  return vec4(col, 1.0);
}
]]
  local neb, nebTexel, nebTried = nil, nil, false
  local nebTint, tintSend = nil, { 0, 0, 0 }
  local function nebula(G, x, y, w, h, t, color)
    if not nebTried then
      nebTried = true
      local ok, sh = pcall(G.newShader, NEBULA_GLSL)
      if ok then neb = sh elseif mod.log then mod.log:warn("Ultra Space: the nebula shader failed (%s)", tostring(sh)) end
      local okI, img = pcall(function()
        local d = love.image.newImageData(1, 1)
        d:setPixel(0, 0, 1, 1, 1, 1)
        return G.newImage(d)
      end)
      if okI then nebTexel = img end
    end
    if not (neb and nebTexel) then
      G.setColor(0.06, 0.03, 0.14, 1)
      G.rectangle("fill", x, y, w, h)
      return
    end
    neb:send("time", (t or 0) % 2000)
    if nebTint ~= color then
      nebTint = color
      local c = UI.LIGHT[color] or UI.LIGHT.white
      tintSend[1], tintSend[2], tintSend[3] = c[1], c[2], c[3]
      neb:send("tint", tintSend)
    end
    G.setShader(neb)
    G.setColor(1, 1, 1, 1)
    G.draw(nebTexel, x, y, 0, w, h)
    G.setShader()
  end
  function US.ground(G, w, h, t, color) nebula(G, 0, 0, w, h, t, color) end

  -- crystal shards drifting in the deep: long six-sided points, lit on one side
  local shardPts, shardLit = {}, {}
  local function hash(i, k) local x = sin(i * 127.1 + k * 311.7) * 43758.5453; return x - floor(x) end
  local function pt(k, x, y, ca, sa, px, py) shardPts[k], shardPts[k + 1] = x + px * ca - py * sa, y + px * sa + py * ca end
  local function shards(G, w, h, t, u, A)
    for i = 1, 9 do
      local sx = (hash(i, 1) * 1.3 - 0.15 + t * 0.004 * (0.5 + hash(i, 2))) % 1.3 - 0.15
      local sy = 0.1 + 0.8 * hash(i, 3) + 0.02 * sin(t * 0.3 + i)
      local x, y = sx * w, sy * h
      local s = (14 + 26 * hash(i, 4)) * u
      local a = hash(i, 5) * pi + t * 0.05 * (hash(i, 6) - 0.5)
      local ca, sa = cos(a), sin(a)
      local far = 0.35 + 0.4 * hash(i, 7)
      -- (a long point both ways: tip, two shoulders, tail)
      pt(1, x, y, ca, sa, 0, -s * 1.4); pt(3, x, y, ca, sa, s * 0.32, -s * 0.2); pt(5, x, y, ca, sa, s * 0.22, s * 0.7)
      pt(7, x, y, ca, sa, 0, s * 1.0); pt(9, x, y, ca, sa, -s * 0.22, s * 0.7); pt(11, x, y, ca, sa, -s * 0.32, -s * 0.2)
      G.setColor(0.22 * far, 0.12 * far, 0.4 * far, 0.55 * A)
      G.polygon("fill", shardPts)
      shardLit[1], shardLit[2] = shardPts[1], shardPts[2]
      shardLit[3], shardLit[4] = shardPts[3], shardPts[4]
      shardLit[5], shardLit[6] = shardPts[5], shardPts[6]
      shardLit[7], shardLit[8] = shardPts[7], shardPts[8]
      G.setColor(0.55 * far, 0.38 * far, 0.85 * far, 0.5 * A)
      G.polygon("fill", shardLit)
      G.setColor(0.8, 0.7, 1, 0.25 * A * far)
      G.setLineWidth(1)
      G.line(shardPts[1], shardPts[2], shardPts[7], shardPts[8])
    end
  end

  -- ------- the pieces

  local look = UI.look
  local function rset(t, x, y, w, h) t.x, t.y, t.w, t.h = x, y, w, h; return t end
  local function clear(list) for i = #list, 1, -1 do list[i] = nil end end
  local A = 1     -- the alpha of the piece being drawn (its entrance)

  -- the header: a dark band, the title tab in the wormhole's colour with its stripes, the light's chip
  local function header(G, w, u, r, c, deep)
    local H = 34 * u
    G.setColor(0.02, 0.01, 0.06, 0.45 * A)
    G.rectangle("fill", 0, 0, w, H)
    G.setColor(c[1], c[2], c[3], 0.45 * A)
    G.rectangle("fill", 0, H - 1, w, 1)
    local title = T("Ultra Wormhole")
    local f = UI.font(16 * u, true)
    local tabW = 46 * u + f:getWidth(title) + 18 * u
    local ty0, ty1 = 6 * u, H - 5 * u
    local slant = (ty1 - ty0) * 0.45
    G.setColor(deep[1] * 1.6, deep[2] * 1.6, deep[3] * 1.6, 0.95 * A)
    G.polygon("fill", 0, ty0, tabW + slant, ty0, tabW, ty1, 0, ty1)
    G.setColor(c[1], c[2], c[3], 0.85 * A)
    G.polygon("fill", 0, ty0, tabW + slant, ty0, tabW + slant - 2 * u, ty0 + 2.5 * u, 0, ty0 + 2.5 * u)
    for k = 1, 2 do
      local sx = tabW + slant + k * 7 * u
      G.setColor(c[1], c[2], c[3], (0.5 - k * 0.15) * A)
      G.polygon("fill", sx, ty0, sx + 3.5 * u, ty0, sx + 3.5 * u - slant, ty1, sx - slant, ty1)
    end
    if Rd.drawPortal then
      local ps = 34 * u
      Rd.drawPortal(G, 24 * u, (ty0 + ty1) / 2, ps, r.ultra, r.t, floor(ps))
    end
    UI.text(G, title, 44 * u, (ty0 + ty1) / 2 - f:getHeight() / 2, 16 * u, true, 1, 1, 1, A)
    -- (the light's chip at the right: a dot of its colour and its name)
    local name = T(US.LIGHT_NAME[r.ultra] or US.LIGHT_NAME.white)
    local cf = UI.font(12 * u, true)
    local cw = cf:getWidth(name) + 30 * u
    local cx, cy, chh = w - 14 * u - cw, H / 2 - 10 * u, 20 * u
    local o = look(0.08, 0.05, 0.18, 0.7 * A)
    o.shadow, o.rim, o.blur, o.drop = 0.25 * A, 0.25 * A, 6, 2
    UI.glass(G, cx, cy, cw, chh, chh / 2, o)
    G.setBlendMode("add")
    UI.glow(G, cx + 12 * u, cy + chh / 2, 9 * u, c[1], c[2], c[3], 0.6 * A)
    G.setBlendMode("alpha")
    G.setColor(c[1], c[2], c[3], A)
    G.circle("fill", cx + 12 * u, cy + chh / 2, 4 * u, 20)
    UI.plain(G, name, cx + 21 * u, cy + (chh - cf:getHeight()) / 2, 12 * u, true, 1, 1, 1, A)
    return H
  end

  -- the wormhole on its stage: its light round it, a ring of ticks turning, two orbits tilted, motes
  -- of light spiralling in
  local function stage(G, cx, cy, size, u, r, c, e)
    local t = r.t
    local rad = size * 0.5
    local k = 0.82 + 0.18 * UI.outBack(e)
    G.setBlendMode("add")
    UI.glow(G, cx, cy, rad * 1.5 * k, c[1], c[2], c[3], 0.28 * e)
    UI.glow(G, cx, cy, rad * 0.9 * k, c[1] * 0.6 + 0.4, c[2] * 0.6 + 0.4, c[3] * 0.6 + 0.4, 0.18 * e)
    -- (the orbits: thin ellipses tilted, a bead of light running round each)
    for o = 0, 1 do
      local tilt = o == 0 and 0.35 or -0.5
      local rx, ry = rad * (0.92 + 0.08 * o) * k, rad * (0.26 + 0.06 * o) * k
      UI.ring(G, cx, cy, rx, c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, 0.22 * e, ry, tilt, 1.6 * u)
      local a = t * (0.6 + 0.25 * o) + o * 2.2
      local bx, by = cos(a) * rx, sin(a) * ry
      local ct, st = cos(tilt), sin(tilt)
      UI.glow(G, cx + bx * ct - by * st, cy + bx * st + by * ct, 7 * u, 1, 1, 1, 0.8 * e)
    end
    -- (motes: each on a spiral into the heart, born at the edge, gone at the middle)
    for i = 1, 26 do
      local life = (t * (0.18 + 0.1 * hash(i, 2)) + hash(i, 3)) % 1
      local rr = rad * (1.25 - 1.0 * life) * k
      local a = hash(i, 1) * 2 * pi + life * 3.2 + t * 0.2
      local al = min(1, life * 4) * (1 - life) * 0.9 * e
      UI.glow(G, cx + cos(a) * rr, cy + sin(a) * rr, (2.5 + 2 * hash(i, 4)) * u, c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, al)
    end
    G.setBlendMode("alpha")
    -- (the ring of ticks: 60 round, every fifth long, turning slowly; brighter toward the top)
    local tr = rad * 1.08 * k
    G.setLineWidth(max(1, 1.2 * u))
    for i = 0, 59 do
      local a = i / 60 * 2 * pi + t * 0.05
      local long = i % 5 == 0
      local r0, r1 = tr, tr + (long and 7 or 3.5) * u
      local lit = 0.35 + 0.35 * (0.5 - 0.5 * sin(a))
      G.setColor(c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, lit * e * (long and 0.9 or 0.55))
      G.line(cx + cos(a) * r0, cy + sin(a) * r0, cx + cos(a) * r1, cy + sin(a) * r1)
    end
    if Rd.drawPortal then
      local ps = size * 1.28 * k
      Rd.drawPortal(G, cx, cy, ps, r.ultra, t, floor(ps))
    end
  end

  -- what most likely lies beyond, and the best ride so far
  local function beyondCard(G, x, y, w, h, u, r, c)
    local o = look(0.07, 0.04, 0.17, 0.66 * A)
    o.shadow, o.rim = 0.4 * A, 0.28 * A
    UI.glass(G, x, y, w, h, 12 * u, o)
    local b = r.ultra == "white" and Rd.noBeasts() and US.DISTANT or US.BEYOND[r.ultra] or US.BEYOND.white
    UI.tier(G, 1, x + 26 * u, y + h / 2, 9 * u, c, A, r.t)
    local tx = x + 48 * u
    UI.plain(G, T("MOST LIKELY BEYOND"), tx, y + 8 * u, 9 * u, true, c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, 0.85 * A)
    UI.text(G, T(b[1]), tx, y + 19 * u, 17 * u, true, 1, 1, 1, A)
    UI.plain(G, T(b[2]), tx, y + 40 * u, 10 * u, false, 0.82, 0.8, 0.95, 0.9 * A)
    local best = Rd.ultraRecord and Rd.ultraRecord()
    if best and best > 0 then
      local s = T("%s ly", UI.num(best))
      local f = UI.font(13 * u, true)
      local bx = x + w - 12 * u - f:getWidth(s)
      UI.plain(G, T("BEST RIDE"), x, y + 8 * u, 9 * u, true, 0.75, 0.72, 0.9, 0.85 * A, "right", w - 12 * u)
      UI.plain(G, s, bx, y + 19 * u, 13 * u, true, 1, 0.86, 0.45, A)
    end
  end

  -- the rider's card: the rider turning in 3D on a glow of its light (its emblem until made), its
  -- name and words, the arrows to change it and a dot each rider
  local function riderCard(G, t, u, r, on)
    local key = r.rider or "solgaleo"
    local lunala = key == "lunala"
    local glowC = lunala and UI.LIGHT.blue or UI.LIGHT.yellow
    local y = t.y - (on and 2 * u or 0)
    local o = look(lunala and 0.08 or 0.14, lunala and 0.06 or 0.07, lunala and 0.24 or 0.16, (on and 0.82 or 0.68) * A)
    o.shadow, o.rim, o.drop = (on and 0.5 or 0.35) * A, (on and 0.4 or 0.25) * A, on and 6 or 4
    UI.glass(G, t.x, y, t.w, t.h, 14 * u, o)
    -- (the words' block at the foot; the picture's well over it all across: a dark rounded window,
    -- its light pooled at the foot under the rider)
    local textH = 70 * u
    local px, py = t.x + 8 * u, y + 8 * u
    local pw, ph = t.w - 16 * u, t.h - 16 * u - textH
    US.previewRect.x, US.previewRect.y, US.previewRect.w, US.previewRect.h = px, py, pw, ph
    G.setColor(0.02, 0.01, 0.06, 0.6 * A)
    G.rectangle("fill", px, py, pw, ph, 10 * u, 10 * u)
    G.setBlendMode("add")
    UI.glow(G, px + pw / 2, py + ph * 0.6, min(pw, ph * 1.6) * 0.42, glowC[1], glowC[2], glowC[3], 0.3 * A)
    UI.ring(G, px + pw / 2, py + ph * 0.86, min(pw * 0.3, ph * 0.8), glowC[1], glowC[2], glowC[3], 0.45 * A, ph * 0.06, 0, 2 * u)
    G.setBlendMode("alpha")
    local shown = false
    if Rd.Ride and Rd.Ride.drawPreview then
      -- (the 3D picture square-ish in the middle of the well: the rider's own framing)
      local sw = min(pw, ph * 1.5)
      shown = Rd.Ride.drawPreview(G, px + (pw - sw) / 2, py, sw, ph, A)
    end
    if not shown then UI.rider(G, key, px + pw / 2, py + ph / 2, ph * 0.22, A, r.t) end
    G.setColor(1, 1, 1, 0.12 * A)
    G.setLineWidth(1)
    G.rectangle("line", px + 0.5, py + 0.5, pw - 1, ph - 1, 10 * u, 10 * u)
    -- (the words: whose ride, its name, its line; the arrows and a dot each rider at the right)
    local tx, ty = t.x + 16 * u, py + ph + 9 * u
    UI.plain(G, T("YOUR RIDE"), tx, ty, 9 * u, true, glowC[1] * 0.4 + 0.6, glowC[2] * 0.4 + 0.6, glowC[3] * 0.4 + 0.6, 0.9 * A)
    UI.text(G, US.RIDER_NAME[key] or key, tx, ty + 11 * u, 22 * u, true, 1, 1, 1, A)
    UI.plain(G, T(US.RIDER_WORDS[key] or ""), tx, ty + 40 * u, 10 * u, false, 0.85, 0.82, 0.96, 0.9 * A)
    local list = Rd.Ultra and Rd.Ultra.RIDERS or { "solgaleo", "lunala" }
    local dotsW = #list * 10 * u
    local fy = ty + 24 * u
    local ax1 = t.x + t.w - 16 * u
    local ax0 = ax1 - 34 * u - dotsW
    local dx = ax0 + 15 * u
    for k2, rk in ipairs(list) do
      local cur = rk == key
      G.setColor(1, 1, 1, (cur and 0.95 or 0.3) * A)
      if cur then G.rectangle("fill", dx + (k2 - 1) * 10 * u - 3 * u, fy - 2 * u, 10 * u, 4 * u, 2 * u, 2 * u)
      else G.circle("fill", dx + (k2 - 1) * 10 * u + 2 * u, fy, 2 * u, 12) end
    end
    local pulse = on and (0.7 + 0.3 * sin(r.t * 6)) or 0.55
    UI.chevron(G, ax0, fy, 11 * u, -1, 1, 1, 1, pulse * A)
    UI.chevron(G, ax1, fy, 11 * u, 1, 1, 1, 1, pulse * A)
  end

  -- a button: ENTER lit in the wormhole's colour, EXIT dark; its key's cap inside at the right
  local function button(G, t, u, word, key, primary, c, live, on)
    local y = t.y - (on and 2 * u or 0)
    local o
    if primary then
      o = look(c[1] * 0.55 + 0.05, c[2] * 0.55 + 0.03, c[3] * 0.55 + 0.1, (live and 0.95 or 0.4) * A)
      o.fall, o.rim, o.shadow = 0.45, 0.5 * A, 0.45 * A
      o.glow, o.gr, o.gg, o.gb, o.blur = (live and 0.35 or 0) * A, c[1], c[2], c[3], 10
    else
      o = look(0.1, 0.06, 0.2, 0.78 * A)
      o.rim, o.shadow = 0.3 * A, 0.4 * A
    end
    UI.glass(G, t.x, y, t.w, t.h, t.h / 2, o)
    local capH = t.h * 0.46
    local f = UI.font(t.h * 0.42, true)
    local capW = UI.font(capH * 0.56, true):getWidth(key) + capH * 0.62
    capW = max(capH, capW)
    local total = f:getWidth(word) + 10 * u + capW
    local x0 = t.x + (t.w - total) / 2
    UI.text(G, word, x0, y + (t.h - f:getHeight()) / 2, t.h * 0.42, true, 1, 1, 1, (live and 1 or 0.5) * A)
    UI.keyCap(G, key, x0 + f:getWidth(word) + 10 * u, y + t.h / 2, capH, (live and 0.95 or 0.45) * A)
  end

  -- the hints along the foot: what A does where the cursor is, and the rest
  local HINTS = {}
  for i = 1, 4 do HINTS[i] = { key = "A", words = "" } end
  local nHints = 0
  local function add(key, words) nHints = nHints + 1; HINTS[nHints].key, HINTS[nHints].words = key, words end
  local function hintsFor(r)
    nHints = 0
    if r.cursor == 7 then add("DPAD", T("Move")); add("A", T("Change rider"))
    else add("DPAD", T("Move")); add("A", T("Choose")) end
    return nHints
  end

  -- the focus ring, gliding to the cursor's rect
  local focus = { x = 0, y = 0, w = 0, h = 0, rad = 0, set = false, t = 0 }
  local function glide(r, t, rad)
    local dt = max(0, min(0.1, r.t - focus.t))
    focus.t = r.t
    if not focus.set then
      focus.x, focus.y, focus.w, focus.h, focus.rad, focus.set = t.x, t.y, t.w, t.h, rad, true
      return
    end
    local k = 1 - exp(-dt * 20)
    focus.x = focus.x + (t.x - focus.x) * k
    focus.y = focus.y + (t.y - focus.y) * k
    focus.w = focus.w + (t.w - focus.w) * k
    focus.h = focus.h + (t.h - focus.h) * k
    focus.rad = focus.rad + (rad - focus.rad) * k
  end

  US.previewRect = { x = 0, y = 0, w = 0, h = 0 }
  local function ent(t, i) return UI.stagger(t, i, US.IN.EACH, US.IN.DUR) end

  function US.draw(G, w, h, r)
    local u = h / 360
    local where = Den.where
    local c = UI.LIGHT[r.ultra] or UI.LIGHT.white
    local deep = UI.DEEP[r.ultra] or UI.DEEP.white
    local t = r.t
    local E = US.IN
    -- the deep, the shards
    A = 1
    nebula(G, 0, 0, w, h, t, r.ultra)
    shards(G, w, h, t, u, ent(t, 0))
    -- the header
    A = ent(t, 0)
    G.push()
    G.translate(0, -(1 - A) * 10 * u)
    local H = header(G, w, u, r, c, deep)
    G.pop()
    local pad = 14 * u
    local footH = 30 * u
    local footY = h - footH
    local bottom = footY - 10 * u
    -- the left: the wormhole and what lies beyond
    local lx0, lx1 = pad, w * 0.47
    local infoH = 62 * u
    local infoY = bottom - infoH
    local e1 = ent(t, 1)
    local size = min(220 * u, (lx1 - lx0) * 0.78, infoY - H - 30 * u)
    stage(G, (lx0 + lx1) / 2, (H + infoY) / 2, size, u, r, c, e1)
    A = ent(t, 2)
    beyondCard(G, lx0, infoY + (1 - A) * E.RISE * u, lx1 - lx0, infoH, u, r, c)
    -- the right: the rider, the buttons
    clear(where.slots)
    local rx0, rx1 = w * 0.5, w - pad
    local rw = rx1 - rx0
    local gap = 8 * u
    local btnH = 36 * u
    local btnY = bottom - btnH
    local riderY = H + 12 * u
    A = ent(t, 3)
    local rt = rset(where.crystal, rx0, riderY + (1 - A) * E.RISE * u, rw, btnY - 12 * u - riderY)
    riderCard(G, rt, u, r, r.cursor == 7)
    A = ent(t, 4)
    local live = Den.ultraReady and Den.ultraReady(r) or false
    local ts = rset(where.start, rx0, btnY + (1 - A) * E.RISE * u, rw * 0.62, btnH)
    local te = rset(where.exit, rx0 + rw * 0.62 + gap, btnY + (1 - A) * E.RISE * u, rw * 0.38 - gap, btnH)
    button(G, ts, u, T("Enter"), "START", true, c, live, r.cursor == 5)
    button(G, te, u, T("Exit"), "B", false, c, true, r.cursor == 6)
    -- the focus ring on the cursor's piece
    A = 1
    local cur = r.cursor or 5
    local ft = cur == 5 and ts or cur == 6 and te or cur == 7 and rt or nil
    if ft then
      glide(r, ft, cur == 7 and 14 * u or btnH / 2)
      UI.focus(G, focus.x, focus.y - 2 * u, focus.w, focus.h, focus.rad, c[1], c[2], c[3], ent(t, 5), t)
    end
    -- the foot: the hints
    A = ent(t, 6)
    G.setColor(0.02, 0.01, 0.06, 0.5 * A)
    G.rectangle("fill", 0, footY, w, footH)
    G.setColor(c[1], c[2], c[3], 0.35 * A)
    G.rectangle("fill", 0, footY, w, 1)
    local n = hintsFor(r)
    local capH = 17 * u
    UI.hints(G, HINTS, n, pad, footY + footH / 2, capH, A)
  end

  return US
end
