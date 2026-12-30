-- The den's lobby (the den screen's phase "den" for a Max Raid; src/den_screen.lua keeps the cursor,
-- the presses and the taps, this draws it and notes where each button is), in the look of the
-- Ultra Wormhole's screen (src/ultra_screen.lua, src/ultra_ui.lua: Rubik, glass, key caps, a gliding
-- focus ring, parts rising in one after another):
--   the den's light rising in a column behind the boss, energy drifting up through a dark cavern,
--   a faint Dynamax grid, stars at the top; the title tab in the den's light and its chip (red,
--   purple - Gigantamax -, a Dynamax Crystal's legendary, a quiet den's ash);
--   on the left the boss's black silhouette rimmed in the light, standing in the den's glowing pit
--   (jagged rocks round its rim, a ring of light pulsing out, motes rising), the stars over it - one
--   catching the light in turn - and its types, the battle's rule at the foot;
--   on the right YOUR TEAM, four glass cards two by two (the party icon bobbing while chosen, name,
--   level, HP), the Dynamax Crystal's button, START and EXIT side by side with their key caps; a
--   slot's menu (PARTY / PC / BACK) as a glass card beside it, the party to pick from as a sheet;
--   the hints along the foot.
--   DL = makeDenLobby(mod, { Rd, Den, UI, T, Bosses, Battle })
--   DL.draw(G, w, h, r)      the lobby (Den.where filled for the taps)
--   DL.ground(G, w, h, r)    its ground alone (a portrait screen's past the box)
local floor, min, max, abs, sqrt, sin, cos, pi, exp = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi, math.exp

return function(mod, deps)
  local Rd, Den, UI, Bosses, Battle = deps.Rd, deps.Den, deps.UI, deps.Bosses, deps.Battle
  local T = deps.T
  local DL = {}

  -- the den's lights: bright (the light itself) and deep (its ground)
  DL.LIGHT = {
    red = { 1, 0.3, 0.38 }, purple = { 0.8, 0.42, 1 }, legend = { 1, 0.48, 0.78 }, quiet = { 0.66, 0.62, 0.66 },
  }
  DL.DEEP = {
    red = { 0.34, 0.04, 0.09 }, purple = { 0.2, 0.06, 0.34 }, legend = { 0.3, 0.05, 0.24 }, quiet = { 0.11, 0.1, 0.12 },
  }
  -- (English: translated where drawn)
  DL.CHIP = { red = T.mark("Red light"), purple = T.mark("Purple light"), legend = T.mark("Dynamax Crystal"),
    quiet = T.mark("Quiet") }
  DL.KICKER = { red = T.mark("DYNAMAX"), purple = T.mark("GIGANTAMAX"), legend = T.mark("LEGENDARY") }
  -- the entrance: each part `EACH` after the one before, `DUR` long, risen `RISE` (in u)
  DL.IN = { EACH = 0.05, DUR = 0.42, RISE = 14 }
  DL.STAGE = {
    ROCKS = 26,          -- round the pit's rim
    MOTES = 22,          -- rising from it
    RINGS = 2, RING_S = 2.6,  -- light pulsing out over the ground
    SHINE_S = 2.8,       -- a star catching the light, one after another, each this often
    BREATH = 0.012,      -- the silhouette's breath (a share of its height)
  }
  DL.SLOT_H = 52         -- a team card's height (u)

  -- which light: a crystal's legend, a purple den (the pack's forms), a red one (a route Pokemon
  -- Dynamaxed), a quiet den
  local function kindOf(r)
    if not r.key then return "quiet" end
    if r.legend then return "legend" end
    local b = Bosses[r.key]
    if b and b.dyna then return "red" end
    return "purple"
  end
  DL.kindOf = kindOf

  -- ------- the ground: a cavern of the den's energy, its light rising in a column
  local DEN_GLSL = [[
extern number time;
extern vec3 light;
extern vec3 deep;
extern number beamX;
extern number beamW;
extern number beamOn;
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
// distance to the nearest hexagon edge (a grid of them, `s` across)
float hexEdge(vec2 p) {
  vec2 r = vec2(1.0, 1.7320508);
  vec2 h = r * 0.5;
  vec2 a = mod(p, r) - h;
  vec2 b = mod(p - h, r) - h;
  vec2 g = dot(a, a) < dot(b, b) ? a : b;
  vec2 q = abs(g);
  return 0.5 - max(dot(q, normalize(vec2(1.0, 1.7320508))), q.x);
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 res = love_ScreenSize.xy;
  vec2 uv = sc / res.y;
  float t = time;
  // the cavern: dark, deeper at the top and the sides
  float v = sc.y / res.y;
  vec3 col = deep * (0.55 + 0.45 * v);
  // energy drifting up: clouds carried upward, warped
  vec2 q = vec2(uv.x * 1.6, uv.y * 1.3 + t * 0.06);
  vec2 w = vec2(fbm(q + vec2(t * 0.02, 0.0)), fbm(q + vec2(4.1, t * 0.03)));
  float n = fbm(q * 1.2 + 2.2 * w);
  // the column: the den's light rising, wider at its foot, flickering
  float bx = (sc.x - beamX) / max(1.0, beamW * (0.75 + 0.5 * v));
  float column = exp(-bx * bx * 2.2) * beamOn;
  float rise = 0.75 + 0.25 * sin(uv.y * 26.0 + t * 7.0) * sin(uv.y * 9.0 - t * 3.0);
  col += light * smoothstep(0.42, 0.95, n) * (0.22 + 0.55 * column);
  col += light * column * 0.55 * rise;
  col += mix(light, vec3(1.0), 0.6) * exp(-bx * bx * 18.0) * beamOn * 0.45 * rise;
  // streaks racing up the column
  float lane = floor((sc.x - beamX) / 5.0);
  float st = fract(uv.y * 1.4 + t * (0.6 + hash(vec2(lane, 1.0)) * 0.6) + hash(vec2(lane, 2.0)));
  col += light * smoothstep(0.92, 1.0, st) * column * 0.6 * step(0.55, hash(vec2(lane, 3.0)));
  // the Dynamax grid, faint, breathing
  float e = hexEdge(uv * 9.0 + vec2(0.0, t * 0.08));
  col += light * smoothstep(0.06, 0.0, e) * (0.035 + 0.03 * sin(t * 1.3 + uv.x * 4.0));
  // stars through the den's mouth at the top
  vec2 g = sc / (res.y / 16.0);
  vec2 id = floor(g);
  vec2 f = fract(g) - 0.5;
  vec2 o = vec2(hash(id), hash(id + 3.1)) - 0.5;
  float d = length(f - o * 0.7);
  float tw = 0.5 + 0.5 * sin(t * (1.2 + hash(id + 5.0) * 2.0) + hash(id + 7.0) * 30.0);
  float star = smoothstep(0.05, 0.0, d) * step(0.62, hash(id + 11.0)) * tw * smoothstep(0.55, 0.0, v);
  col += vec3(0.9, 0.88, 1.0) * star * 0.8;
  // the corners darkened
  vec2 c = sc / res - 0.5;
  col *= 1.0 - dot(c, c) * 1.2;
  return vec4(col, 1.0);
}
]]
  local den, texel, tried = nil, nil, false
  local held = {}
  local lightSend, deepSend = { 0, 0, 0 }, { 0, 0, 0 }
  local function sendNum(name, v)
    if held[name] ~= v then held[name] = v; den:send(name, v) end
  end
  local function ground(G, x, y, w, h, t, kind, bx, bw)
    if not tried then
      tried = true
      local ok, sh = pcall(G.newShader, DEN_GLSL)
      if ok then den = sh elseif mod.log then mod.log:warn("the den's lobby: its ground shader failed (%s)", tostring(sh)) end
      local okI, img = pcall(function()
        local d = love.image.newImageData(1, 1)
        d:setPixel(0, 0, 1, 1, 1, 1)
        return G.newImage(d)
      end)
      if okI then texel = img end
    end
    local deep = DL.DEEP[kind] or DL.DEEP.red
    if not (den and texel) then
      G.setColor(deep[1], deep[2], deep[3], 1)
      G.rectangle("fill", x, y, w, h)
      return
    end
    den:send("time", (t or 0) % 2000)
    if held.kind ~= kind then
      held.kind = kind
      local c = DL.LIGHT[kind] or DL.LIGHT.red
      lightSend[1], lightSend[2], lightSend[3] = c[1], c[2], c[3]
      deepSend[1], deepSend[2], deepSend[3] = deep[1], deep[2], deep[3]
      den:send("light", lightSend)
      den:send("deep", deepSend)
    end
    -- (the column's place in screen pixels: the box may be translated on a portrait screen)
    local sx = G.transformPoint(bx, 0)
    local sx1 = G.transformPoint(bx + bw, 0)
    sendNum("beamX", sx)
    sendNum("beamW", max(1, sx1 - sx))
    sendNum("beamOn", kind == "quiet" and 0.12 or 1)
    G.setShader(den)
    G.setColor(1, 1, 1, 1)
    G.draw(texel, x, y, 0, w, h)
    G.setShader()
  end
  function DL.ground(G, w, h, r)
    ground(G, 0, 0, w, h, r and r.t or 0, r and kindOf(r) or "red", w * 0.24, h * 0.08)
  end

  -- ------- shapes

  local function hash(i, k) local x = sin(i * 127.1 + k * 311.7) * 43758.5453; return x - floor(x) end
  local function rset(t, x, y, w, h) t.x, t.y, t.w, t.h = x, y, w, h; return t end
  local function clear(list) for i = #list, 1, -1 do list[i] = nil end end
  local look = UI.look
  local A = 1     -- the alpha of the piece being drawn (its entrance)

  -- a five-pointed star as five triangles round a pentagon (a filled polygon must be convex)
  local tri, pent = { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
  local function star(G, cx, cy, R, rr, gg, bb, a)
    local ri = R * 0.42
    G.setColor(rr, gg, bb, a)
    for k = 0, 4 do
      local ao = -pi / 2 + k * 2 * pi / 5
      local a0, a1 = ao - pi / 5, ao + pi / 5
      tri[1], tri[2] = cx + cos(ao) * R, cy + sin(ao) * R
      tri[3], tri[4] = cx + cos(a0) * ri, cy + sin(a0) * ri
      tri[5], tri[6] = cx + cos(a1) * ri, cy + sin(a1) * ri
      G.polygon("fill", tri)
      pent[k * 2 + 1], pent[k * 2 + 2] = cx + cos(a1) * ri, cy + sin(a1) * ri
    end
    G.polygon("fill", pent)
  end

  -- the stars: gold, shadowed, one catching the light in turn
  local function stars(G, n, x, cy, R, t, e)
    local gap = R * 2.25
    local shine = DL.STAGE.SHINE_S
    local which = floor(t / (shine / max(1, n))) % (n + 2)
    local ph = (t / (shine / max(1, n))) % 1
    for k = 1, n do
      local sx = x + (k - 1) * gap + R
      local pop = UI.outBack(min(1, max(0, (e - 0.2 - k * 0.08) * 3)))
      if pop > 0 then
        local Rk = R * pop
        star(G, sx + R * 0.08, cy + R * 0.14, Rk, 0, 0, 0, 0.35 * A)
        star(G, sx, cy, Rk, 1, 0.8, 0.32, A)
        star(G, sx, cy - R * 0.05, Rk * 0.72, 1, 0.93, 0.62, A)
        if which == k then
          local s = sin(ph * pi)
          G.setBlendMode("add")
          UI.glow(G, sx, cy, R * 2.2, 1, 0.85, 0.5, 0.55 * s * A)
          UI.sparkle(G, sx + R * 0.45, cy - R * 0.45, R * 0.9 * s, 1, 1, 1, 0.9 * s * A, ph * 0.6)
          G.setBlendMode("alpha")
        end
      end
    end
    return n * gap
  end

  -- a type's chip: its icon on a glass pill tinted with its colour, its name
  local function typeChip(G, x, cy, hh, u, typeName)
    local rgb = Battle and Battle.TYPE_RGB and Battle.TYPE_RGB[typeName] or { 0.6, 0.6, 0.6 }
    local word = tostring(typeName):upper()
    local f = UI.font(hh * 0.5, true)
    local wd = hh + 8 * u + f:getWidth(word) + 10 * u
    local o = look(rgb[1] * 0.45, rgb[2] * 0.45, rgb[3] * 0.45, 0.8 * A)
    o.rim, o.shadow, o.drop, o.blur = 0.35 * A, 0.3 * A, 2, 5
    UI.glass(G, x, cy - hh / 2, wd, hh, hh / 2, o)
    local img = Den.typeIcon and Den.typeIcon(typeName)
    if img then
      local k = (hh - 4 * u) / img:getWidth()
      G.setColor(1, 1, 1, A)
      G.draw(img, x + hh / 2, cy, 0, k, k, img:getWidth() / 2, img:getHeight() / 2)
    else
      G.setColor(rgb[1], rgb[2], rgb[3], A)
      G.circle("fill", x + hh / 2, cy, hh / 2 - 2 * u, 24)
    end
    UI.plain(G, word, x + hh + 6 * u, cy - f:getHeight() / 2, hh * 0.5, true, 1, 1, 1, A)
    return wd
  end

  -- the den's mark: a column of light out of a pit (the title tab's and the chip's)
  local function denMark(G, cx, cy, s, c, a, t)
    G.setBlendMode("add")
    UI.glow(G, cx, cy, s * 0.9, c[1], c[2], c[3], 0.45 * a)
    G.setBlendMode("alpha")
    G.setColor(c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, 0.95 * a)
    local bw = s * (0.16 + 0.03 * sin(t * 6))
    G.polygon("fill", cx - bw, cy + s * 0.25, cx - bw * 0.5, cy - s * 0.55, cx + bw * 0.5, cy - s * 0.55, cx + bw, cy + s * 0.25)
    G.setColor(0.05, 0.02, 0.05, 0.85 * a)
    G.ellipse("fill", cx, cy + s * 0.32, s * 0.48, s * 0.14, 24)
    G.setColor(c[1], c[2], c[3], 0.9 * a)
    G.setLineWidth(max(1, s * 0.06))
    G.ellipse("line", cx, cy + s * 0.32, s * 0.48, s * 0.14, 24)
  end

  -- ------- the header

  local function header(G, w, u, r, kind, c, deep)
    local H = 34 * u
    G.setColor(0.02, 0.01, 0.03, 0.45 * A)
    G.rectangle("fill", 0, 0, w, H)
    G.setColor(c[1], c[2], c[3], 0.45 * A)
    G.rectangle("fill", 0, H - 1, w, 1)
    local title = kind == "quiet" and T("Pok\195\169mon Den") or T("Max Raid Battle")
    local f = UI.font(16 * u, true)
    local tabW = 46 * u + f:getWidth(title) + 18 * u
    local ty0, ty1 = 6 * u, H - 5 * u
    local slant = (ty1 - ty0) * 0.45
    G.setColor(deep[1] * 1.8, deep[2] * 1.8, deep[3] * 1.8, 0.95 * A)
    G.polygon("fill", 0, ty0, tabW + slant, ty0, tabW, ty1, 0, ty1)
    G.setColor(c[1], c[2], c[3], 0.85 * A)
    G.polygon("fill", 0, ty0, tabW + slant, ty0, tabW + slant - 2 * u, ty0 + 2.5 * u, 0, ty0 + 2.5 * u)
    for k = 1, 2 do
      local sx = tabW + slant + k * 7 * u
      G.setColor(c[1], c[2], c[3], (0.5 - k * 0.15) * A)
      G.polygon("fill", sx, ty0, sx + 3.5 * u, ty0, sx + 3.5 * u - slant, ty1, sx - slant, ty1)
    end
    denMark(G, 24 * u, (ty0 + ty1) / 2, 18 * u, c, A, r.t)
    UI.text(G, title, 44 * u, (ty0 + ty1) / 2 - f:getHeight() / 2, 16 * u, true, 1, 1, 1, A)
    -- (the den's chip at the right: a dot of its light, its name)
    local name = T(DL.CHIP[kind] or DL.CHIP.red)
    local cf = UI.font(12 * u, true)
    local cw = cf:getWidth(name) + 30 * u
    local cx, cy, chh = w - 14 * u - cw, H / 2 - 10 * u, 20 * u
    local o = look(deep[1] * 0.6, deep[2] * 0.6, deep[3] * 0.6, 0.75 * A)
    o.shadow, o.rim, o.blur, o.drop = 0.25 * A, 0.25 * A, 6, 2
    UI.glass(G, cx, cy, cw, chh, chh / 2, o)
    G.setBlendMode("add")
    UI.glow(G, cx + 12 * u, cy + chh / 2, 9 * u, c[1], c[2], c[3], 0.6 * A * (0.75 + 0.25 * sin(r.t * 3)))
    G.setBlendMode("alpha")
    G.setColor(c[1], c[2], c[3], A)
    G.circle("fill", cx + 12 * u, cy + chh / 2, 4 * u, 20)
    UI.plain(G, name, cx + 21 * u, cy + (chh - cf:getHeight()) / 2, 12 * u, true, 1, 1, 1, A)
    return H
  end

  -- ------- the stage: the pit, its rocks, the silhouette rimmed in light, motes rising

  local rocks = {}
  for i = 1, DL.STAGE.ROCKS do
    local a = (i - 1) / DL.STAGE.ROCKS * 2 * pi + (hash(i, 1) - 0.5) * 0.18
    rocks[i] = { a = a, s = 0.07 + 0.07 * hash(i, 2), lean = (hash(i, 3) - 0.5) * 0.6, tall = 0.7 + 0.8 * hash(i, 4),
      shade = 0.55 + 0.45 * hash(i, 5) }
  end
  local quad = { 0, 0, 0, 0, 0, 0, 0, 0 }
  local deepNow = DL.DEEP.red
  local function rock(G, cx, cy, rx, ry, k, c, front)
    local rk = rocks[k]
    local sa = sin(rk.a)
    if (sa > 0) ~= front then return end
    local x, y = cx + cos(rk.a) * rx, cy + sa * ry
    local s = rk.s * rx
    local hgt = s * rk.tall
    -- (a jagged slab: wide foot, a leaning top; lit on its upper face by the pit)
    quad[1], quad[2] = x - s, y
    quad[3], quad[4] = x - s * 0.45 + rk.lean * s, y - hgt
    quad[5], quad[6] = x + s * 0.4 + rk.lean * s, y - hgt * 0.85
    quad[7], quad[8] = x + s, y
    local d = rk.shade * (front and 1 or 0.7)
    local dp = deepNow
    G.setColor(dp[1] * 0.9 * d + 0.03, dp[2] * 0.9 * d + 0.02, dp[3] * 0.9 * d + 0.03, A)
    G.polygon("fill", quad)
    -- (its face toward the pit lit by it: the far rocks' fronts, the near ones' tops)
    tri[1], tri[2] = quad[3], quad[4]
    tri[3], tri[4] = quad[5], quad[6]
    tri[5], tri[6] = front and (quad[1] + quad[7]) / 2 or quad[7], front and (quad[2] - hgt * 0.35) or quad[8]
    G.setColor(c[1] * 0.55, c[2] * 0.55, c[3] * 0.55, (front and 0.35 or 0.6) * rk.shade * A)
    G.polygon("fill", tri)
    G.setColor(c[1], c[2], c[3], (front and 0.55 or 0.4) * rk.shade * A)
    G.setLineWidth(max(1, s * 0.12))
    G.line(quad[3], quad[4], quad[5], quad[6])
  end

  local silOff = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7, 0.7 }, { -0.7, 0.7 }, { 0.7, -0.7 }, { -0.7, -0.7 } }
  local function stage(G, cx, footY, maxW, maxH, u, r, kind, c, e)
    local t = r.t
    local S = DL.STAGE
    local quiet = kind == "quiet"
    deepNow = DL.DEEP[kind] or DL.DEEP.red
    local rx, ry = maxW * 0.42, maxW * 0.1
    local k = 0.85 + 0.15 * UI.outBack(e)
    rx, ry = rx * k, ry * k
    -- the pit's light pooled over the ground, rings pulsing out
    G.setBlendMode("add")
    UI.glow(G, cx, footY, rx * 1.5, c[1], c[2], c[3], (quiet and 0.08 or 0.3) * e)
    if not quiet then
      for i = 0, S.RINGS - 1 do
        local ph = ((t / S.RING_S) + i / S.RINGS) % 1
        local rr = rx * (0.55 + 1.0 * ph)
        UI.ring(G, cx, footY, rr, c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, (1 - ph) * (1 - ph) * 0.5 * e, rr * (ry / rx), 0, 2 * u)
      end
    end
    G.setBlendMode("alpha")
    -- the pit: dark, its mouth glowing
    G.setColor(0.03, 0.01, 0.02, 0.92 * e)
    G.ellipse("fill", cx, footY, rx * 0.62, ry * 0.62, 40)
    G.setBlendMode("add")
    UI.glow(G, cx, footY, rx * 0.5, c[1], c[2], c[3], (quiet and 0.06 or 0.5) * e)
    G.setBlendMode("alpha")
    -- the rocks behind
    for i = 1, #rocks do rock(G, cx, footY, rx * 0.72, ry * 0.72, i, c, false) end
    -- the silhouette: the boss's frame black, rimmed in the light, breathing
    local img, q = nil, nil
    if r.key then img, q = Rd.frameAt(r.key, t) end
    local box = r.key and Rd.bossBox and Rd.bossBox()
    local topY = footY - maxH * 0.6
    if img and box then
      local bw, bh = box[3] - box[1], box[4] - box[2]
      local sk = min(maxH / bh, maxW * 0.62 / bw) * k
      local breath = 1 + S.BREATH * sin(t * 1.6)
      local ox, oy = (box[1] + box[3]) / 2, box[4]
      local y = footY - ry * 0.15
      local sh = Den.silhouette and Den.silhouette()
      pcall(img.setFilter, img, "nearest", "nearest")
      if sh then G.setShader(sh) end
      G.setBlendMode("add")
      local rim = 1.4 * u
      local pulse = 0.6 + 0.25 * sin(t * 2.4)
      -- (an outer haze in the light, then a thin bright edge in it, not white)
      G.setColor(c[1], c[2], c[3], pulse * 0.28 * e)
      for i = 1, #silOff do
        local o = silOff[i]
        G.draw(img, q, cx + o[1] * rim * 2.4, y + o[2] * rim * 2.4, 0, sk, sk * breath, ox, oy)
      end
      G.setColor(c[1] * 0.75 + 0.25, c[2] * 0.75 + 0.25, c[3] * 0.75 + 0.25, pulse * 0.6 * e)
      for i = 1, #silOff do
        local o = silOff[i]
        G.draw(img, q, cx + o[1] * rim, y + o[2] * rim, 0, sk, sk * breath, ox, oy)
      end
      G.setBlendMode("alpha")
      G.setColor(0.02, 0.0, 0.02, e)
      G.draw(img, q, cx, y, 0, sk, sk * breath, ox, oy)
      G.setShader()
      topY = y - bh * sk * breath
    end
    -- the rocks in front
    for i = 1, #rocks do rock(G, cx, footY, rx * 0.72, ry * 0.72, i, c, true) end
    -- motes rising from the pit, drifting, gone toward the top
    do
      -- (a quiet den: a few cold embers drifting up, slower)
      local slow, dim = quiet and 0.45 or 1, quiet and 0.35 or 1
      G.setBlendMode("add")
      for i = 1, quiet and 8 or S.MOTES do
        local life = (t * (0.16 + 0.12 * hash(i, 2)) * slow + hash(i, 3)) % 1
        local a0 = hash(i, 1) * 2 * pi
        local mx = cx + cos(a0) * rx * 0.55 * (0.4 + 0.6 * hash(i, 4)) + sin(t * 1.1 + i) * 6 * u
        local my = footY - life * maxH * 1.05
        local al = min(1, life * 5) * (1 - life) * 0.85 * e * dim
        UI.glow(G, mx, my, (2 + 2.5 * hash(i, 5)) * u, c[1] * 0.35 + 0.65, c[2] * 0.35 + 0.65, c[3] * 0.35 + 0.65, al)
      end
      G.setBlendMode("alpha")
    end
    return topY
  end

  -- ------- the boss's card (its kind, stars, types) and the rule's

  local function bossCard(G, x, y, w, h, u, r, kind, c)
    local o = look(0.06, 0.02, 0.06, 0.62 * A)
    o.shadow, o.rim = 0.4 * A, 0.28 * A
    UI.glass(G, x, y, w, h, 12 * u, o)
    local b = Bosses[r.key] or {}
    local kicker = T(DL.KICKER[kind] or DL.KICKER.red)
    UI.plain(G, kicker, x + 14 * u, y + 8 * u, 9 * u, true, c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, 0.9 * A)
    stars(G, tonumber(b.stars) or 1, x + 14 * u, y + 30 * u, 8 * u, r.t, A)
    -- (the types at the right, from the right edge in)
    local types = b.types or {}
    local hh = 20 * u
    local tx = x + w - 12 * u
    local f = UI.font(hh * 0.5, true)
    for i = #types, 1, -1 do
      local word = tostring(types[i]):upper()
      local wd = hh + 8 * u + f:getWidth(word) + 10 * u
      tx = tx - wd
      typeChip(G, tx, y + h / 2, hh, u, types[i])
      tx = tx - 6 * u
    end
  end

  local function ruleCard(G, x, y, w, h, u, c, L)
    local o = look(0.06, 0.02, 0.06, 0.6 * A)
    o.shadow, o.rim = 0.35 * A, 0.24 * A
    UI.glass(G, x, y, w, h, 12 * u, o)
    -- (a bar of the light down its left)
    G.setColor(c[1], c[2], c[3], 0.85 * A)
    G.rectangle("fill", x + 8 * u, y + 9 * u, 3 * u, h - 18 * u, 1.5 * u, 1.5 * u)
    local R = L.RULE
    UI.plain(G, T(R[1]):upper(), x + 20 * u, y + 8 * u, 9 * u, true, c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, 0.9 * A)
    for i = 2, #R do
      UI.plain(G, T(R[i]), x + 20 * u, y + 8 * u + 13 * u + (i - 2) * 14 * u, 11.5 * u, false, 0.95, 0.92, 0.95, A)
    end
  end

  -- ------- the team

  local function hpColour(f)
    if f > 0.5 then return 0.35, 0.9, 0.45 elseif f > 0.2 then return 1, 0.8, 0.25 end
    return 1, 0.3, 0.3
  end
  local function hpBar(G, x, y, w, hh, mon, a)
    local hp, mx = tonumber(mon.hp) or 0, tonumber(mon.maxHp) or 0
    local f = mx > 0 and max(0, min(1, hp / mx)) or 0
    G.setColor(0, 0, 0, 0.45 * a)
    G.rectangle("fill", x, y, w, hh, hh / 2, hh / 2)
    local rr, gg, bb = hpColour(f)
    G.setColor(rr, gg, bb, a)
    if f > 0 then G.rectangle("fill", x, y, max(hh, w * f), hh, hh / 2, hh / 2) end
    G.setColor(1, 1, 1, 0.25 * a)
    if f > 0 then G.rectangle("fill", x + 1, y, max(hh, w * f) - 2, hh * 0.4, hh / 4, hh / 4) end
  end

  local function slotCard(G, t, u, i, s, on, live, r, c)
    local y = t.y - (on and 2 * u or 0)
    local o
    if s then
      o = look(0.1, 0.05, 0.1, (on and 0.82 or 0.66) * A)
    else
      o = look(0.04, 0.02, 0.05, 0.45 * A)
    end
    o.shadow, o.rim, o.drop = (on and 0.5 or 0.35) * A, (on and 0.42 or 0.22) * A, on and 6 or 4
    if on then o.glow, o.gr, o.gg, o.gb, o.blur = 0.25 * A, c[1], c[2], c[3], 9 end
    UI.glass(G, t.x, y, t.w, t.h, 12 * u, o)
    -- (its number, a small disc in the light)
    local nx, ny = t.x + 11 * u, y + 11 * u
    G.setColor(c[1] * 0.6, c[2] * 0.6, c[3] * 0.6, 0.9 * A)
    G.circle("fill", nx, ny, 6.5 * u, 20)
    local nf = UI.font(9 * u, true)
    UI.plain(G, tostring(i), nx - nf:getWidth(tostring(i)) / 2, ny - nf:getHeight() / 2, 9 * u, true, 1, 1, 1, A)
    if s then
      local iconS = t.h * 0.95
      local ix, iy = t.x + 14 * u + iconS * 0.38, y + t.h * 0.52
      if on then
        G.setBlendMode("add")
        UI.glow(G, ix, iy + iconS * 0.12, iconS * 0.55, c[1], c[2], c[3], 0.35 * A)
        G.setBlendMode("alpha")
      end
      G.setColor(0, 0, 0, 0.3 * A)
      G.ellipse("fill", ix, iy + iconS * 0.3, iconS * 0.28, iconS * 0.07, 20)
      if Den.drawIcon then Den.drawIcon(G, s.mon, ix, iy, iconS, on and live, r.t) end
      local tx = t.x + 14 * u + iconS * 0.8
      local room = t.x + t.w - 10 * u - tx
      local px = 14 * u
      local f = UI.font(px, true)
      if f:getWidth(s.name) > room then px = px * room / f:getWidth(s.name) end
      UI.text(G, s.name, tx, y + 9 * u, px, true, 1, 1, 1, A)
      UI.plain(G, T("Lv. %d", s.level), tx, y + 26 * u, 10 * u, true, 0.85, 0.8, 0.88, 0.9 * A)
      hpBar(G, tx, y + t.h - 13 * u, room, 4 * u, s.mon, A)
    else
      local f = UI.font(11 * u, true)
      local word = T("Choose a Pok\195\169mon")
      -- (a plus in a ring where the icon goes)
      local px, py, pr = t.x + 14 * u + t.h * 0.36, y + t.h / 2, t.h * 0.24
      G.setColor(1, 1, 1, (on and 0.7 or 0.32) * A)
      G.setLineWidth(max(1, 1.4 * u))
      G.circle("line", px, py, pr, 28)
      G.line(px - pr * 0.5, py, px + pr * 0.5, py)
      G.line(px, py - pr * 0.5, px, py + pr * 0.5)
      UI.plain(G, word, t.x + 14 * u + t.h * 0.8, py - f:getHeight() / 2, 11 * u, true, 1, 1, 1, (on and 0.85 or 0.45) * A)
    end
  end

  -- a button: START lit in the den's light, EXIT dark, the crystal pink; its key's cap at the right
  local function button(G, t, u, word, key, style, c, live, on, emblem, r)
    local y = t.y - (on and 2 * u or 0)
    local o
    if style == "primary" then
      o = look(c[1] * 0.55 + 0.05, c[2] * 0.55 + 0.03, c[3] * 0.55 + 0.06, (live and 0.95 or 0.4) * A)
      o.fall, o.rim, o.shadow = 0.45, 0.5 * A, 0.45 * A
      o.glow, o.gr, o.gg, o.gb, o.blur = (live and (0.28 + 0.1 * sin(r.t * 3)) or 0) * A, c[1], c[2], c[3], 10
    elseif style == "crystal" then
      local k = Den.ACCENT.CRYSTAL
      o = look(k[1] * 0.42, k[2] * 0.42, k[3] * 0.42 + 0.04, 0.9 * A)
      o.fall, o.rim, o.shadow = 0.4, 0.45 * A, 0.4 * A
      o.glow, o.gr, o.gg, o.gb, o.blur = 0.18 * A, k[1], k[2], k[3], 9
    else
      o = look(0.12, 0.05, 0.1, 0.78 * A)
      o.rim, o.shadow = 0.3 * A, 0.4 * A
    end
    UI.glass(G, t.x, y, t.w, t.h, t.h / 2, o)
    local capH = t.h * 0.46
    local f = UI.font(t.h * 0.4, true)
    local capW = key and max(capH, UI.font(capH * 0.56, true):getWidth(key) + capH * 0.62) or 0
    local emW = emblem and t.h * 0.7 or 0
    local total = emW + f:getWidth(word) + (key and 10 * u + capW or 0)
    local x0 = t.x + (t.w - total) / 2
    if emblem then emblem(G, x0 + emW * 0.4, y + t.h / 2, t.h * 0.32, r.t) end
    UI.text(G, word, x0 + emW, y + (t.h - f:getHeight()) / 2, t.h * 0.4, true, 1, 1, 1, (live and 1 or 0.5) * A)
    if key then UI.keyCap(G, key, x0 + emW + f:getWidth(word) + 10 * u, y + t.h / 2, capH, (live and 0.95 or 0.45) * A) end
  end

  -- the Dynamax Crystal: a six-sided gem, lit on one side, glinting
  local gem = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
  local gemLit = { 0, 0, 0, 0, 0, 0, 0, 0 }
  local function crystalEmblem(G, cx, cy, s, t)
    local k = Den.ACCENT.CRYSTAL
    G.setBlendMode("add")
    UI.glow(G, cx, cy, s * 1.6, k[1], k[2], k[3], (0.4 + 0.15 * sin(t * 3)) * A)
    G.setBlendMode("alpha")
    gem[1], gem[2] = cx, cy - s
    gem[3], gem[4] = cx + s * 0.62, cy - s * 0.35
    gem[5], gem[6] = cx + s * 0.62, cy + s * 0.35
    gem[7], gem[8] = cx, cy + s
    gem[9], gem[10] = cx - s * 0.62, cy + s * 0.35
    gem[11], gem[12] = cx - s * 0.62, cy - s * 0.35
    G.setColor(k[1] * 0.75, k[2] * 0.6, k[3] * 0.85, A)
    G.polygon("fill", gem)
    gemLit[1], gemLit[2] = gem[1], gem[2]
    gemLit[3], gemLit[4] = gem[3], gem[4]
    gemLit[5], gemLit[6] = cx, cy
    gemLit[7], gemLit[8] = gem[11], gem[12]
    G.setColor(1, 0.75, 0.9, A)
    G.polygon("fill", gemLit)
    G.setColor(1, 1, 1, 0.9 * A)
    G.setLineWidth(1)
    G.polygon("line", gem)
    local ph = (t * 0.5) % 1
    if ph < 0.3 then
      local s2 = sin(ph / 0.3 * pi)
      UI.sparkle(G, cx + s * 0.35, cy - s * 0.5, s * 0.8 * s2, 1, 1, 1, s2 * A, ph)
    end
  end

  -- ------- the slot's menu and the party sheet

  local MENU_DOT = { "PARTY", "PC", "BACK" }
  local function menuCard(G, w, h, u, r, c)
    local m = r.denMenu
    local where = Den.where
    if not m or r.denParty or r.denBox then clear(where.menu); return nil end
    local s = where.slots[m.slot]
    if not s then clear(where.menu); return nil end
    local rowH, gap = 28 * u, 5 * u
    local cw = 118 * u
    local n = #Den.MENU
    local chh = n * rowH + (n - 1) * gap + 16 * u
    local x = s.x - cw - 12 * u
    if m.slot == 2 or m.slot == 4 then x = where.slots[m.slot - 1].x - cw - 12 * u end
    local y = min(s.y, h - 40 * u - chh)
    local o = look(0.08, 0.03, 0.08, 0.9)
    o.shadow, o.rim, o.drop = 0.55, 0.35, 6
    UI.glass(G, x, y, cw, chh, 12 * u, o)
    for k = #where.menu, n + 1, -1 do where.menu[k] = nil end
    local focus
    for k, word in ipairs(Den.MENU) do
      local t = rset(where.menu[k] or {}, x + 8 * u, y + 8 * u + (k - 1) * (rowH + gap), cw - 16 * u, rowH)
      where.menu[k] = t
      local sel = m.cursor == k
      local ro = look(sel and 0.2 or 0.12, sel and 0.08 or 0.06, sel and 0.18 or 0.12, sel and 0.9 or 0.6)
      ro.shadow, ro.rim, ro.drop, ro.blur = 0.2, sel and 0.4 or 0.2, 2, 4
      UI.glass(G, t.x, t.y, t.w, t.h, t.h / 2, ro)
      local acc = Den.ACCENT[MENU_DOT[k]] or Den.ACCENT.BACK
      G.setColor(acc[1], acc[2], acc[3], 1)
      G.circle("fill", t.x + 13 * u, t.y + t.h / 2, 4.5 * u, 20)
      local f = UI.font(12 * u, true)
      UI.plain(G, T(word), t.x + 26 * u, t.y + (t.h - f:getHeight()) / 2, 12 * u, true, 1, 1, 1, 1)
      if sel then focus = t end
    end
    return focus
  end

  -- a sheet's ground over the dimmed lobby, its question at the top
  local function sheetGround(G, w, h, u, slot, x0, x1, top, bottom)
    G.setColor(0, 0, 0, 0.45)
    G.rectangle("fill", 0, 0, w, h)
    local dp = deepNow
    G.setColor(dp[1] * 0.35 + 0.03, dp[2] * 0.35 + 0.02, dp[3] * 0.35 + 0.03, 1)
    G.rectangle("fill", x0, top, x1 - x0, bottom - top, 14 * u, 14 * u)
    local o = look(0.07, 0.03, 0.07, 0.6)
    o.shadow, o.rim, o.drop = 0.6, 0.35, 8
    UI.glass(G, x0, top, x1 - x0, bottom - top, 14 * u, o)
    UI.plain(G, T("Who goes in slot %d?", slot), x0 + 14 * u, top + 10 * u, 13 * u, true, 1, 1, 1, 1)
  end

  -- a box of the PC: its name between two arrows, thirty places six across, the one under the cursor
  -- named at the foot
  local function boxSheet(G, w, h, u, r, c, x0, x1, top, bottom)
    local b, where = r.denBox, Den.where
    if not b then return nil end
    sheetGround(G, w, h, u, b.slot, x0, x1, top, bottom)
    local store, sw = b.store, x1 - x0
    local backH = 30 * u
    -- the box's name and its arrows, on the question's row's right
    local nameY, aw = top + 32 * u, 26 * u
    local pv = rset(where.boxPrev, x0 + 10 * u, nameY, aw, 22 * u)
    local nx = rset(where.boxNext, x1 - 10 * u - aw, nameY, aw, 22 * u)
    for s = -1, 1, 2 do
      local t = s < 0 and pv or nx
      local o = look(0.14, 0.07, 0.14, 0.8)
      o.shadow, o.rim, o.drop, o.blur = 0.2, 0.3, 2, 4
      UI.glass(G, t.x, t.y, t.w, t.h, t.h / 2, o)
      local mx, my, k = t.x + t.w / 2, t.y + t.h / 2, 4 * u
      G.setColor(1, 1, 1, 0.9)
      G.setLineWidth(max(1, 1.8 * u))
      G.line(mx - s * k * 0.5, my - k, mx + s * k * 0.5, my, mx - s * k * 0.5, my + k)
    end
    G.setLineWidth(1)
    local nf = UI.font(12 * u, true)
    UI.plain(G, store.name(b.box), x0, nameY + (22 * u - nf:getHeight()) / 2, 12 * u, true, 1, 1, 1, 1, "center", sw)
    -- the places
    local gy = nameY + 28 * u
    local cw = (sw - 20 * u) / 6
    local ch = (bottom - 16 * u - backH - gy) / (store.size / 6)
    local focus
    for j = 1, store.size do
      local t = rset(where.box[j] or {}, x0 + 10 * u + ((j - 1) % 6) * cw + 2 * u, gy + floor((j - 1) / 6) * ch + 1.5 * u, cw - 4 * u, ch - 3 * u)
      where.box[j] = t
      local mon, sel = store.at(b.box, j), b.cursor == j
      local live = mon and Den.canFight(mon)
      G.setColor(1, 1, 1, sel and 0.2 or mon and 0.09 or 0.035)
      G.rectangle("fill", t.x, t.y, t.w, t.h, 6 * u, 6 * u)
      if mon then
        Den.drawIcon(G, mon, t.x + t.w / 2, t.y + t.h * 0.46, min(t.h * 1.15, t.w), sel and live, r.t)
        if not live then
          G.setColor(deepNow[1] * 0.35, deepNow[2] * 0.35, deepNow[3] * 0.35, 0.6)
          G.rectangle("fill", t.x, t.y, t.w, t.h, 6 * u, 6 * u)
        end
      end
      if sel then focus = t end
    end
    local bt = rset(where.partyBack, x1 - 10 * u - 110 * u, bottom - 8 * u - backH, 110 * u, backH)
    button(G, bt, u, T("Back"), "B", "dark", c, true, false, nil, r)
    -- who is under the cursor
    local mon = store.at(b.box, b.cursor)
    if mon then
      local f = UI.font(12.5 * u, true)
      local ty = bt.y + (backH - f:getHeight()) / 2
      local name = Den.nameOf(mon)
      UI.plain(G, name, x0 + 14 * u, ty, 12.5 * u, true, 1, 1, 1, 1)
      if not mon.isEgg then
        UI.plain(G, Den.canFight(mon) and T("Lv. %d", mon.level or 1) or T("Fainted"), x0 + 14 * u + f:getWidth(name) + 10 * u, ty + 1.5 * u,
          10.5 * u, true, 0.88, 0.84, 0.9, 1)
      end
    end
    return focus
  end

  local function partySheet(G, w, h, u, r, c, x0, x1, top, bottom)
    local p = r.denParty
    local where = Den.where
    clear(where.party)
    rset(where.partyBack, 0, 0, 0, 0)
    if not p then return nil end
    -- (the lobby dimmed under it, the sheet on a solid backing)
    local sw = x1 - x0
    sheetGround(G, w, h, u, p.slot, x0, x1, top, bottom)
    local n = #r.party
    local backH = 30 * u
    local listTop = top + 32 * u
    local rowH = min(32 * u, (bottom - 12 * u - backH - 8 * u - listTop) / max(1, n) - 4 * u)
    local focus
    for j, row in ipairs(r.party) do
      local t = rset(where.party[j] or {}, x0 + 10 * u, listTop + (j - 1) * (rowH + 4 * u), sw - 20 * u, rowH)
      where.party[j] = t
      local sel = p.cursor == j
      local live = Den.canFight and Den.canFight(row.mon)
      local ro = look(sel and 0.2 or 0.11, sel and 0.08 or 0.05, sel and 0.18 or 0.1, sel and 0.9 or 0.62)
      ro.shadow, ro.rim, ro.drop, ro.blur = 0.2, sel and 0.4 or 0.18, 2, 4
      UI.glass(G, t.x, t.y, t.w, t.h, t.h / 2, ro)
      local al = live and 1 or 0.45
      if Den.drawIcon then Den.drawIcon(G, row.mon, t.x + rowH * 0.7, t.y + rowH * 0.48, rowH * 0.95, sel and live, r.t) end
      local f = UI.font(12.5 * u, true)
      UI.plain(G, row.name, t.x + rowH * 1.4, t.y + (t.h - f:getHeight()) / 2, 12.5 * u, true, 1, 1, 1, al)
      local right = live and T("Lv. %d", row.level) or T("Fainted")
      local rf = UI.font(10.5 * u, true)
      local hbw = 46 * u
      if live then hpBar(G, t.x + t.w - 14 * u - hbw, t.y + t.h / 2 - 2 * u, hbw, 4 * u, row.mon, 1) end
      UI.plain(G, right, t.x, t.y + (t.h - rf:getHeight()) / 2, 10.5 * u, true, 0.88, 0.84, 0.9, al, "right",
        t.w - (live and (hbw + 22 * u) or 14 * u))
      if sel then focus = t end
    end
    local bt = rset(where.partyBack, x1 - 10 * u - 110 * u, bottom - 10 * u - backH, 110 * u, backH)
    button(G, bt, u, T("Back"), "B", "dark", c, true, false, nil, r)
    return focus
  end

  -- ------- the hints along the foot

  local HINTS = {}
  for i = 1, 4 do HINTS[i] = { key = "A", words = "" } end
  local nHints = 0
  local function add(key, words) nHints = nHints + 1; HINTS[nHints].key, HINTS[nHints].words = key, words end

  -- ------- the focus ring, gliding to the cursor's rect
  local focus = { x = 0, y = 0, w = 0, h = 0, rad = 0, set = false, t = 0 }
  local function glide(r, t, rad)
    local dt = max(0, min(0.1, r.t - focus.t))
    focus.t = r.t
    if not focus.set or dt == 0 then
      focus.x, focus.y, focus.w, focus.h, focus.rad, focus.set = t.x, t.y, t.w, t.h, rad, true
      return
    end
    local k = 1 - exp(-dt * 28)
    focus.x = focus.x + (t.x - focus.x) * k
    focus.y = focus.y + (t.y - focus.y) * k
    focus.w = focus.w + (t.w - focus.w) * k
    focus.h = focus.h + (t.h - focus.h) * k
    focus.rad = focus.rad + (rad - focus.rad) * k
  end
  local function ent(t, i) return UI.stagger(t, i, DL.IN.EACH, DL.IN.DUR) end

  -- ------- the lobby

  function DL.draw(G, w, h, r)
    local u = h / 360
    local where = Den.where
    local kind = kindOf(r)
    local c = DL.LIGHT[kind]
    local deep = DL.DEEP[kind]
    local t = r.t
    local E = DL.IN
    local pad = 14 * u
    local lx0, lx1 = pad, w * 0.47
    local stageX = (lx0 + lx1) / 2
    -- the ground, the column of light over the stage
    A = 1
    ground(G, 0, 0, w, h, t, kind, stageX, (lx1 - lx0) * 0.16)
    A = ent(t, 0)
    G.push()
    G.translate(0, -(1 - A) * 10 * u)
    local H = header(G, w, u, r, kind, c, deep)
    G.pop()
    local footH = 30 * u
    local footY = h - footH
    local bottom = footY - 10 * u
    local menus = r.denMenu or r.denParty or r.denBox
    local focusOn, focusRad = nil, 0

    -- the left: the boss's card, the stage, the rule (a quiet den: its words)
    local quiet = kind == "quiet"
    local cardH = 46 * u
    local crystalWords = quiet and Den.crystalShown and Den.crystalShown(r)
    local ruleH = quiet and (crystalWords and 104 or 76) * u or 56 * u
    local ruleY = bottom - ruleH
    local stageTop = H + 10 * u + (quiet and 0 or cardH + 6 * u)
    local e1 = ent(t, 1)
    local stageFoot = ruleY - 22 * u
    stage(G, stageX, stageFoot, lx1 - lx0, stageFoot - stageTop - 8 * u, u, r, kind, c, e1)
    if not quiet then
      A = ent(t, 2)
      bossCard(G, lx0, H + 10 * u - (1 - A) * E.RISE * u, lx1 - lx0, cardH, u, r, kind, c)
    end
    A = ent(t, 3)
    if quiet then
      local o = look(0.05, 0.04, 0.06, 0.66 * A)
      o.shadow, o.rim = 0.35 * A, 0.24 * A
      local y = ruleY + (1 - A) * E.RISE * u
      UI.glass(G, lx0, y, lx1 - lx0, ruleH, 12 * u, o)
      UI.text(G, T("The den is quiet."), lx0 + 16 * u, y + 10 * u, 17 * u, true, 1, 1, 1, A)
      local words = crystalWords
        and T("Nothing stirs here today.\nCome back tomorrow.\nA Dynamax Crystal could call\na legendary Pok\195\169mon here.")
        or T("Nothing stirs here today.\nCome back tomorrow.")
      local f = UI.font(10.5 * u, false)
      G.setFont(f)
      G.setColor(0.9, 0.88, 0.92, 0.92 * A)
      G.printf(words, lx0 + 16 * u, y + 34 * u, lx1 - lx0 - 32 * u, "left")
    else
      ruleCard(G, lx0, ruleY + (1 - A) * E.RISE * u, lx1 - lx0, ruleH, u, c, Den.LOOK)
    end

    -- the right: the team, the crystal, START and EXIT
    local rx0, rx1 = w * 0.5, w - pad
    local rw = rx1 - rx0
    local gap = 8 * u
    local btnH = 36 * u
    local btnY = bottom - btnH
    local crystal = Den.crystalShown and Den.crystalShown(r)
    local crysH = 32 * u
    if quiet then
      clear(where.slots)
      rset(where.start, 0, 0, 0, 0)
      A = ent(t, 4)
      local te = rset(where.exit, rx0, btnY + (1 - A) * E.RISE * u, rw, btnH)
      button(G, te, u, T("Exit"), "B", "dark", c, true, r.cursor == 6, nil, r)
      if r.cursor ~= 7 then focusOn, focusRad = te, btnH / 2 end
      if crystal then
        A = ent(t, 5)
        local tc = rset(where.crystal, rx0, btnY - gap - crysH + (1 - A) * E.RISE * u, rw, crysH)
        button(G, tc, u, T("Dynamax Crystal"), nil, "crystal", c, true, r.cursor == 7, crystalEmblem, r)
        if r.cursor == 7 then focusOn, focusRad = tc, crysH / 2 end
      else
        rset(where.crystal, 0, 0, 0, 0)
      end
    else
      A = ent(t, 2)
      local teamTop = H + 12 * u
      UI.plain(G, T("YOUR TEAM"), rx0 + 2 * u, teamTop - (1 - A) * 6 * u, 10 * u, true, c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, 0.9 * A)
      local nIn = 0
      for i = 1, 4 do if r.slots[i] then nIn = nIn + 1 end end
      UI.plain(G, ("%d / 4"):format(nIn), rx0, teamTop - (1 - A) * 6 * u, 10 * u, true, 1, 1, 1, 0.75 * A, "right", rw - 2 * u)
      local cw = (rw - gap) / 2
      local sh = DL.SLOT_H * u
      local y0 = teamTop + 18 * u
      for i = 1, 4 do
        A = ent(t, 3 + (i - 1) * 0.5)
        local col, row = (i - 1) % 2, floor((i - 1) / 2)
        local st = rset(where.slots[i] or {}, rx0 + col * (cw + gap), y0 + row * (sh + gap) + (1 - A) * E.RISE * u, cw, sh)
        where.slots[i] = st
        local on = (r.cursor == i and not (r.denParty or r.denBox)) or (r.denMenu and r.denMenu.slot == i)
        slotCard(G, st, u, i, r.slots[i], on and true or false, not menus, r, c)
        if r.cursor == i and not menus then focusOn, focusRad = st, 12 * u end
      end
      A = ent(t, 6)
      local live = true
      if Den.filled then live = Den.filled(r) and true or false end
      local ts = rset(where.start, rx0, btnY + (1 - A) * E.RISE * u, rw * 0.62, btnH)
      local te = rset(where.exit, rx0 + rw * 0.62 + gap, btnY + (1 - A) * E.RISE * u, rw * 0.38 - gap, btnH)
      button(G, ts, u, T("Start"), "START", "primary", c, live, r.cursor == 5 and not menus, nil, r)
      button(G, te, u, T("Exit"), "B", "dark", c, true, r.cursor == 6 and not menus, nil, r)
      if not menus and r.cursor == 5 then focusOn, focusRad = ts, btnH / 2 end
      if not menus and r.cursor == 6 then focusOn, focusRad = te, btnH / 2 end
      if crystal then
        A = ent(t, 5)
        local tc = rset(where.crystal, rx0, btnY - gap - crysH + (1 - A) * E.RISE * u, rw, crysH)
        local word, count = T("Dynamax Crystal"), nil
        if r.legend then word = T("Put it away") else count = "x" .. tostring(Rd.crystals()) end
        button(G, tc, u, word, count, "crystal", c, true, r.cursor == 7 and not menus, crystalEmblem, r)
        if not menus and r.cursor == 7 then focusOn, focusRad = tc, crysH / 2 end
      else
        rset(where.crystal, 0, 0, 0, 0)
      end
      -- the slot's menu, the party sheet
      A = 1
      local mf = menuCard(G, w, h, u, r, c)
      if mf then focusOn, focusRad = mf, mf.h / 2 end
      local pf = partySheet(G, w, h, u, r, c, rx0 - 6 * u, rx1, H + 8 * u, bottom)
      if pf then focusOn, focusRad = pf, pf.h / 2 end
      local bf = boxSheet(G, w, h, u, r, c, rx0 - 6 * u, rx1, H + 8 * u, bottom)
      if bf then focusOn, focusRad = bf, 6 * u end
    end

    -- the focus ring on the cursor's piece
    A = 1
    if focusOn then
      glide(r, focusOn, focusRad)
      UI.focus(G, focus.x, focus.y - 2 * u, focus.w, focus.h, focus.rad, c[1], c[2], c[3], ent(t, 7), t)
    end

    -- the foot: the hints
    A = ent(t, 8)
    G.setColor(0.02, 0.01, 0.03, 0.5 * A)
    G.rectangle("fill", 0, footY, w, footH)
    G.setColor(c[1], c[2], c[3], 0.35 * A)
    G.rectangle("fill", 0, footY, w, 1)
    nHints = 0
    add("DPAD", T("Move"))
    if r.denParty or r.denMenu then add("A", T("Choose"))
    elseif quiet then add("A", r.cursor == 7 and T("Use") or T("Choose"))
    elseif (r.cursor or 1) <= 4 then add("A", T("Change"))
    else add("A", T("Choose")) end
    local capH = 17 * u
    UI.hints(G, HINTS, nHints, pad, footY + footH / 2, capH, A)
  end

  return DL
end
