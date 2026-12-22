-- Ultra Space's look, shared by the wormhole's screen (src/ultra_screen.lua), the warp ride's HUD
-- (src/ultra_ride.lua) and the world's card (src/raid.lua): Rubik (assets/fonts/rubik, SIL Open Font
-- Licence 1.1) with the engine's Plain Pixel behind it for kana; glass panels drawn by one shader
-- (a soft drop shadow, a gradient, a lit rim, a sheen, an outer glow); key caps and a hint bar;
-- soft glows, rings and streaks as shared meshes; the wormhole tiers' and the riders' emblems;
-- numbers with separators. Nothing here makes garbage in a frame (strings are cached, shapes reuse
-- their point lists, uniforms go only when they change).
--   UI = makeUltraUI(mod, { T, cjk })
--   UI.font(px, bold)                  Rubik (LOVE's own face where it cannot load)
--   UI.text(G, s, x, y, px, bold, r, g, b, a, align, w)   with a soft shadow under it
--   UI.glass(G, x, y, w, h, rad, o)    a panel; o = UI.look{ ... } (see `look`)
--   UI.keyCap(G, key, x, cy, h, a) -> width ; UI.hints(G, list, n, x, cy, h, a, right) -> width
--   UI.glow / UI.ring / UI.streak / UI.sparkle / UI.chevron / UI.dpad
--   UI.tier(G, tier, cx, cy, r, rgb, a, t)    a wormhole's type: an orb with its rings (UI.holeRings)
--   UI.rider(G, key, cx, cy, r, a, t)         Solgaleo's sun, Lunala's moon
--   UI.num(n) -> "12,345" ; UI.outCubic / outBack / smooth
local floor, min, max, abs, sqrt, sin, cos, pi, exp = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi, math.exp

return function(mod, deps)
  local T = deps.T or setmetatable({ c = function(_, s) return s end }, { __call = function(_, s, ...) if select("#", ...) > 0 then return s:format(...) end return s end })
  local UI = {}

  -- ------- easing
  function UI.outCubic(t) t = min(1, max(0, t)); local k = 1 - t; return 1 - k * k * k end
  function UI.outBack(t)
    t = min(1, max(0, t))
    local c1 = 1.70158
    local k = t - 1
    return 1 + (c1 + 1) * k * k * k + c1 * k * k
  end
  function UI.smooth(t) t = min(1, max(0, t)); return t * t * (3 - 2 * t) end
  -- (the share of an entrance at time t for the i-th piece, each `each` after the one before)
  function UI.stagger(t, i, each, dur) return UI.outCubic((t - i * each) / dur) end

  -- ------- fonts: Rubik, read once from the mod's files, a Font per size and weight
  local FILES = { [false] = "assets/fonts/rubik/Rubik-Regular.ttf", [true] = "assets/fonts/rubik/Rubik-SemiBold.ttf" }
  local data, dataTried = {}, {}
  local fonts = { [false] = {}, [true] = {} }
  local function fileData(bold)
    if not dataTried[bold] then
      dataTried[bold] = true
      local ok, fd = pcall(function()
        local bytes = mod:read(FILES[bold])
        if not bytes then return nil end
        return love.filesystem.newFileData(bytes, FILES[bold]:match("[^/]+$"))
      end)
      if ok and fd then data[bold] = fd
      elseif mod.log then mod.log:warn("Ultra Space: %s did not load (%s); LOVE's own face stands in", FILES[bold], tostring(fd)) end
    end
    return data[bold]
  end
  function UI.font(px, bold)
    bold = bold == true
    px = max(6, floor(px + 0.5))
    local f = fonts[bold][px]
    if f then return f end
    local fd = fileData(bold)
    local ok, made = false, nil
    if fd then ok, made = pcall(love.graphics.newFont, fd, px) end
    if not ok then ok, made = pcall(love.graphics.newFont, px) end
    f = ok and made or love.graphics.getFont()
    if ok and deps.cjk then deps.cjk(made, px) end
    fonts[bold][px] = f
    return f
  end

  -- words with a soft shadow under them (one pixel down; a second, fainter, two down)
  function UI.text(G, s, x, y, px, bold, r, g, b, a, align, w)
    local f = UI.font(px, bold)
    G.setFont(f)
    a = a or 1
    local d = max(1, floor(px / 14 + 0.5))
    if align then
      G.setColor(0, 0, 0, 0.16 * a)
      G.printf(s, x, y + d * 2, w, align)
      G.setColor(0, 0, 0, 0.3 * a)
      G.printf(s, x, y + d, w, align)
      G.setColor(r, g, b, a)
      G.printf(s, x, y, w, align)
    else
      G.setColor(0, 0, 0, 0.16 * a)
      G.print(s, x, y + d * 2)
      G.setColor(0, 0, 0, 0.3 * a)
      G.print(s, x, y + d)
      G.setColor(r, g, b, a)
      G.print(s, x, y)
    end
    return f
  end
  -- words drawn plain (no shadow), for small labels on glass
  function UI.plain(G, s, x, y, px, bold, r, g, b, a, align, w)
    local f = UI.font(px, bold)
    G.setFont(f)
    G.setColor(r, g, b, a or 1)
    if align then G.printf(s, x, y, w, align) else G.print(s, x, y) end
    return f
  end

  -- a number with its thousands marked ("12,345"; the mark is the language's), each made once
  local numCache, numN = {}, 0
  function UI.num(n)
    n = floor(n or 0)
    local s = numCache[n]
    if s then return s end
    local sep = T.c and T.c("thousands", ",") or ","
    local raw = tostring(abs(n))
    local out = raw:reverse():gsub("(%d%d%d)", "%1" .. sep:reverse()):reverse()
    if out:sub(1, #sep) == sep then out = out:sub(#sep + 1) end
    if n < 0 then out = "-" .. out end
    if numN > 400 then numCache, numN = {}, 0 end
    numCache[n], numN = out, numN + 1
    return out
  end

  -- ------- the shared shapes (made on first use)
  local meshes = {}
  -- a disc: white in the middle, clear at its edge (a soft light)
  local function softDisc()
    if meshes.disc then return meshes.disc end
    local v = { { 0, 0, 0, 0, 1, 1, 1, 1 } }
    for i = 0, 40 do
      local a = i / 40 * 2 * pi
      v[#v + 1] = { cos(a), sin(a), 0, 0, 1, 1, 1, 0 }
    end
    meshes.disc = love.graphics.newMesh(v, "fan", "static")
    return meshes.disc
  end
  -- a ring of light: clear inside and out, bright on its circle; its band's width set at each
  -- draw (two strips moved in place: no garbage)
  local RING_N = 72
  local ringCos, ringSin = {}, {}
  for i = 0, RING_N do ringCos[i], ringSin[i] = cos(i / RING_N * 2 * pi), sin(i / RING_N * 2 * pi) end
  local function softRing()
    if meshes.ring then return meshes.ring end
    local v = {}
    for i = 0, RING_N do
      v[#v + 1] = { 0, 0, 0, 0, 1, 1, 1, 0 }
      v[#v + 1] = { 0, 0, 0, 0, 1, 1, 1, 1 }
    end
    meshes.ring = love.graphics.newMesh(v, "strip", "stream")
    local v2 = {}
    for i = 0, RING_N do
      v2[#v2 + 1] = { 0, 0, 0, 0, 1, 1, 1, 1 }
      v2[#v2 + 1] = { 0, 0, 0, 0, 1, 1, 1, 0 }
    end
    meshes.ring2 = love.graphics.newMesh(v2, "strip", "stream")
    meshes.ringK = -1
    return meshes.ring
  end
  -- (the strips for a band k of the radius: inner edge 1 - k, the light at 1, outer edge 1 + k)
  local function ringBand(k)
    if meshes.ringK == k then return end
    meshes.ringK = k
    local a, b = meshes.ring, meshes.ring2
    for i = 0, RING_N do
      local c, s = ringCos[i], ringSin[i]
      a:setVertex(i * 2 + 1, c * (1 - k), s * (1 - k), 0, 0, 1, 1, 1, 0)
      a:setVertex(i * 2 + 2, c, s, 0, 0, 1, 1, 1, 1)
      b:setVertex(i * 2 + 1, c, s, 0, 0, 1, 1, 1, 1)
      b:setVertex(i * 2 + 2, c * (1 + k), s * (1 + k), 0, 0, 1, 1, 1, 0)
    end
  end
  -- a streak of light along +x from 0 to 1: a thin spindle, bright at its head (x 1), fading back
  local function streakMesh()
    if meshes.streak then return meshes.streak end
    meshes.streak = love.graphics.newMesh({
      { 0, 0, 0, 0, 1, 1, 1, 0 },
      { 0.7, -0.5, 0, 0, 1, 1, 1, 0.55 },
      { 1, 0, 0, 0, 1, 1, 1, 1 },
      { 0.7, 0.5, 0, 0, 1, 1, 1, 0.55 },
    }, "fan", "static")
    return meshes.streak
  end
  function UI.glow(G, x, y, rad, r, g, b, a)
    if rad <= 0 or a <= 0 then return end
    G.setColor(r, g, b, a)
    G.draw(softDisc(), x, y, 0, rad, rad)
  end
  -- (wd the band's width in pixels, else a sixth of the radius; ry for an ellipse, rot its turn;
  -- the band's share is rounded to a hundredth so rings of a size share their strips)
  function UI.ring(G, x, y, rad, r, g, b, a, ry, rot, wd)
    if rad <= 0.5 or a <= 0 then return end
    softRing()
    local k = min(0.9, max(0.01, floor((wd or rad * 0.16) / rad * 100 + 0.5) / 100))
    ringBand(k)
    G.setColor(r, g, b, a)
    G.draw(meshes.ring, x, y, rot or 0, rad, ry or rad)
    G.draw(meshes.ring2, x, y, rot or 0, rad, ry or rad)
  end
  -- a streak from (x, y) of length len along angle a, its width wd
  function UI.streak(G, x, y, a, len, wd, r, g, b, al)
    if len <= 0 or al <= 0 then return end
    G.setColor(r, g, b, al)
    G.draw(streakMesh(), x, y, a, len, wd)
  end

  -- a four-pointed sparkle (concave: drawn as a fan of triangles from its middle, as a filled
  -- polygon must be convex)
  local spk, tri = {}, {}
  function UI.sparkle(G, cx, cy, rad, r, g, b, a, turn)
    if rad <= 0 or a <= 0 then return end
    turn = turn or 0
    for i = 0, 7 do
      local ang = turn + i * pi / 4
      local rr = (i % 2 == 0) and rad or rad * 0.22
      spk[i * 2 + 1], spk[i * 2 + 2] = cx + cos(ang) * rr, cy + sin(ang) * rr
    end
    G.setColor(r, g, b, a)
    tri[1], tri[2] = cx, cy
    for i = 0, 7 do
      local j = (i + 1) % 8
      tri[3], tri[4], tri[5], tri[6] = spk[i * 2 + 1], spk[i * 2 + 2], spk[j * 2 + 1], spk[j * 2 + 2]
      G.polygon("fill", tri)
    end
  end

  -- a chevron pointing `dir` (1 right, -1 left), its height hh
  local chev = {}
  function UI.chevron(G, cx, cy, hh, dir, r, g, b, a, lw)
    G.setColor(r, g, b, a or 1)
    G.setLineWidth(lw or max(1.5, hh * 0.28))
    G.setLineJoin("bevel")
    local d = (dir or 1) * hh * 0.5
    chev[1], chev[2] = cx - d * 0.5, cy - hh * 0.5
    chev[3], chev[4] = cx + d * 0.5, cy
    chev[5], chev[6] = cx - d * 0.5, cy + hh * 0.5
    G.line(chev)
    G.setLineJoin("miter")
  end
  -- the D-pad's sign: a cross, its arms rounded
  function UI.dpad(G, cx, cy, s, r, g, b, a)
    local t = s * 0.36
    G.setColor(r, g, b, a or 1)
    G.rectangle("fill", cx - t / 2, cy - s / 2, t, s, t * 0.3, t * 0.3)
    G.rectangle("fill", cx - s / 2, cy - t / 2, s, t, t * 0.3, t * 0.3)
  end

  -- ------- glass: one shader, a quad a panel (its margin round it holds the shadow and the glow)
  local GLASS_GLSL = [[
extern number mg;
extern number bw;
extern number bh;
extern number rad;
extern number fall;
extern number rimA;
extern number sheen;
extern number shadowA;
extern number blur;
extern number drop;
extern number glowA;
extern vec3 glowRGB;
float sdRound(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 size = vec2(bw, bh) + 2.0 * mg;
  vec2 p = tc * size - mg;
  vec2 hb = vec2(bw, bh) * 0.5;
  float r = min(rad, min(hb.x, hb.y));
  float d = sdRound(p - hb, hb, r);
  float inside = 1.0 - smoothstep(-0.7, 0.7, d);
  float y = clamp(p.y / bh, 0.0, 1.0);
  // the body: its colour (the vertex colour) darkening toward the foot, a sheen over the top
  vec3 body = color.rgb * (1.0 - fall * smoothstep(0.0, 1.0, y));
  body += sheen * (1.0 - smoothstep(0.0, 0.48, y)) * 0.22;
  // a fine diagonal grain (glass, not flat)
  body += (fract(sin(dot(floor(p * 0.5), vec2(12.9898, 78.233))) * 43758.5453) - 0.5) * 0.012;
  // the rim: a lit line just inside the edge, bright at the top and dim at the foot
  float edge = 1.0 - smoothstep(0.0, 1.3, abs(d + 1.0));
  float lit = mix(1.0, 0.3, smoothstep(0.0, 1.0, y));
  body = mix(body, vec3(1.0), edge * rimA * lit);
  float bodyA = max(color.a, edge * rimA * lit) * inside;
  // under it: the shadow (dropped, blurred) and the glow (round it, its colour)
  float ds = sdRound(p - hb - vec2(0.0, drop), hb, r);
  float sh = shadowA * (1.0 - smoothstep(-blur * 0.5, blur, ds));
  float gl = glowA * exp(-max(d, 0.0) / max(1.0, blur * 0.7)) * smoothstep(-1.0, 0.5, d);
  vec3 underC = mix(vec3(0.0), glowRGB, gl / max(gl + sh, 0.0001));
  float underA = clamp(sh + gl, 0.0, 1.0) * (1.0 - inside);
  float outA = bodyA + underA * (1.0 - bodyA);
  vec3 outC = (body * bodyA + underC * underA * (1.0 - bodyA)) / max(outA, 0.0001);
  return vec4(outC, outA);
}
]]
  local glassSh, glassTexel, glassTried = nil, nil, false
  local held = {}
  local glowHeld = { -1, -1, -1 }
  local glowSend = { 0, 0, 0 }
  local function glassReady()
    if not glassTried then
      glassTried = true
      local ok, sh = pcall(love.graphics.newShader, GLASS_GLSL)
      if ok then glassSh = sh elseif mod.log then mod.log:warn("Ultra Space: the glass shader failed (%s); plain panels", tostring(sh)) end
      local okI, img = pcall(function()
        local d = love.image.newImageData(1, 1)
        d:setPixel(0, 0, 1, 1, 1, 1)
        return love.graphics.newImage(d)
      end)
      if okI then glassTexel = img end
    end
    return glassSh and glassTexel
  end
  local function send(name, v)
    if held[name] ~= v then held[name] = v; glassSh:send(name, v) end
  end
  -- a panel's look (one reused table: UI.look() then set what differs)
  local LOOK = {}
  function UI.look(r, g, b, a)
    LOOK.r, LOOK.g, LOOK.b, LOOK.a = r or 0.08, g or 0.05, b or 0.2, a or 0.62
    LOOK.fall, LOOK.rim, LOOK.sheen = 0.35, 0.3, 1
    LOOK.shadow, LOOK.blur, LOOK.drop = 0.35, 10, 4
    LOOK.glow, LOOK.gr, LOOK.gg, LOOK.gb = 0, 1, 1, 1
    return LOOK
  end
  function UI.glass(G, x, y, w, h, rad, o)
    o = o or UI.look()
    if w <= 0 or h <= 0 then return end
    if not glassReady() then
      G.setColor(0, 0, 0, o.shadow * 0.6)
      G.rectangle("fill", x, y + o.drop, w, h, rad, rad)
      G.setColor(o.r, o.g, o.b, o.a)
      G.rectangle("fill", x, y, w, h, rad, rad)
      if o.rim > 0 then
        G.setColor(1, 1, 1, o.rim)
        G.setLineWidth(1)
        G.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, rad, rad)
      end
      return
    end
    local mg = floor(max(o.blur * 1.6 + o.drop, o.glow > 0 and o.blur * 3 or 0) + 2)
    send("mg", mg); send("bw", w); send("bh", h); send("rad", rad)
    send("fall", o.fall); send("rimA", o.rim); send("sheen", o.sheen)
    send("shadowA", o.shadow); send("blur", o.blur); send("drop", o.drop); send("glowA", o.glow)
    if o.glow > 0 and (glowHeld[1] ~= o.gr or glowHeld[2] ~= o.gg or glowHeld[3] ~= o.gb) then
      glowHeld[1], glowHeld[2], glowHeld[3] = o.gr, o.gg, o.gb
      glowSend[1], glowSend[2], glowSend[3] = o.gr, o.gg, o.gb
      glassSh:send("glowRGB", glowSend)
    end
    G.setShader(glassSh)
    G.setColor(o.r, o.g, o.b, o.a)
    G.draw(glassTexel, x - mg, y - mg, 0, w + 2 * mg, h + 2 * mg)
    G.setShader()
  end
  -- a focus ring: a bright rim and a glow in the colour round a rect
  function UI.focus(G, x, y, w, h, rad, r, g, b, a, t)
    a = a or 1
    local pulse = 0.75 + 0.25 * sin((t or 0) * 5)
    local o = UI.look(0, 0, 0, 0)
    o.fall, o.rim, o.sheen, o.shadow, o.drop = 0, 0, 0, 0, 0
    o.blur, o.glow, o.gr, o.gg, o.gb = 8, 0.55 * a * pulse, r, g, b
    UI.glass(G, x, y, w, h, rad, o)
    G.setColor(1, 1, 1, 0.95 * a)
    G.setLineWidth(2)
    G.rectangle("line", x - 1, y - 1, w + 2, h + 2, rad + 1, rad + 1)
    G.setColor(r, g, b, 0.9 * a)
    G.setLineWidth(1.5)
    G.rectangle("line", x - 3, y - 3, w + 6, h + 6, rad + 3, rad + 3)
  end

  -- ------- key caps and the hint bar
  -- (a cap: a dark rounded plate with the key's name; a single letter round)
  function UI.keyCap(G, key, x, cy, h, a)
    a = a or 1
    local f = UI.font(h * 0.56, true)
    local tw = f:getWidth(key)
    local w = max(h, tw + h * 0.62)
    local y = cy - h / 2
    G.setColor(0, 0, 0, 0.3 * a)
    G.rectangle("fill", x, y + h * 0.08, w, h, h / 2, h / 2)
    G.setColor(0.16, 0.14, 0.24, 0.95 * a)
    G.rectangle("fill", x, y, w, h, h / 2, h / 2)
    G.setColor(1, 1, 1, 0.16 * a)
    G.rectangle("fill", x + 1, y + 1, w - 2, h * 0.45, h / 2, h / 2)
    G.setFont(f)
    G.setColor(1, 1, 1, a)
    G.print(key, floor(x + (w - tw) / 2 + 0.5), floor(cy - f:getHeight() / 2 + 0.5))
    return w
  end
  -- (a cap holding the D-pad's sign)
  function UI.padCap(G, x, cy, h, a)
    a = a or 1
    local y = cy - h / 2
    G.setColor(0, 0, 0, 0.3 * a)
    G.rectangle("fill", x, y + h * 0.08, h, h, h / 2, h / 2)
    G.setColor(0.16, 0.14, 0.24, 0.95 * a)
    G.rectangle("fill", x, y, h, h, h / 2, h / 2)
    UI.dpad(G, x + h / 2, cy, h * 0.62, 1, 1, 1, a)
    return h
  end
  -- the hints: list[i] = { key = "A" | "DPAD", words }, the first n; right: x is their right end
  function UI.hintsWidth(list, n, h)
    local f = UI.font(h * 0.56, true)
    local fw = UI.font(h * 0.62, false)
    local wd = 0
    for i = 1, n do
      local e = list[i]
      local cw = e.key == "DPAD" and h or max(h, f:getWidth(e.key) + h * 0.62)
      wd = wd + cw + h * 0.3 + fw:getWidth(e.words) + (i < n and h * 0.9 or 0)
    end
    return wd
  end
  function UI.hints(G, list, n, x, cy, h, a, right)
    if right then x = x - UI.hintsWidth(list, n, h) end
    local fw = UI.font(h * 0.62, false)
    for i = 1, n do
      local e = list[i]
      local cw = e.key == "DPAD" and UI.padCap(G, x, cy, h, a) or UI.keyCap(G, e.key, x, cy, h, a)
      x = x + cw + h * 0.3
      G.setFont(fw)
      G.setColor(1, 1, 1, 0.92 * (a or 1))
      G.print(e.words, floor(x + 0.5), floor(cy - fw:getHeight() / 2 + 0.5))
      x = x + fw:getWidth(e.words) + h * 0.9
    end
    return x
  end

  -- ------- emblems
  -- a warp hole's rings by its type, round an orb of radius rad (added light; the caller's blend
  -- mode is left as "add"): 1 none; 2 one ring shading from yellow to purple round it; 3 two, yellow
  -- inside, green outside; 4 two purple ones with purple energy swirling round them. `wd` the rings'
  -- width
  UI.HOLE_RING = {
    yellow = { 1, 0.84, 0.32 }, purple = { 0.78, 0.42, 1 }, green = { 0.4, 1, 0.55 },
    violet = { 0.92, 0.5, 1 }, deep = { 0.62, 0.36, 1 },
    R1 = 1.42, R2 = 1.82, SEGS = 40,
  }
  -- a ring whose colour turns from c1 to c2 and back round it (the change turning with t)
  local function gradRing(G, cx, cy, rr, c1, c2, a, wd, turn)
    local n = UI.HOLE_RING.SEGS
    G.setLineWidth(wd)
    local step = 2 * pi / n
    for k = 0, n - 1 do
      local a0 = k * step
      local m = 0.5 + 0.5 * cos(a0 - turn)
      G.setColor(c1[1] + (c2[1] - c1[1]) * m, c1[2] + (c2[2] - c1[2]) * m, c1[3] + (c2[3] - c1[3]) * m, a)
      G.arc("line", "open", cx, cy, rr, a0, a0 + step * 1.08, 3)
    end
  end
  function UI.holeRings(G, tier, cx, cy, rad, a, t, wd)
    if tier < 2 then return end
    local H = UI.HOLE_RING
    wd = wd or max(1, rad * 0.12)
    local r1, r2 = rad * H.R1, rad * H.R2
    if tier == 2 then
      UI.glow(G, cx, cy, r1 * 1.25, 0.9, 0.6, 0.8, 0.18 * a)
      gradRing(G, cx, cy, r1, H.yellow, H.purple, 0.9 * a, wd, t * 1.3)
    elseif tier == 3 then
      UI.glow(G, cx, cy, r2 * 1.2, 0.6, 1, 0.6, 0.16 * a)
      UI.ring(G, cx, cy, r1, H.yellow[1], H.yellow[2], H.yellow[3], 0.9 * a, nil, 0, wd)
      UI.ring(G, cx, cy, r2, H.green[1], H.green[2], H.green[3], 0.85 * a, nil, 0, wd)
    else
      local v, d = H.violet, H.deep
      UI.glow(G, cx, cy, r2 * 1.5, d[1], d[2], d[3], 0.3 * a)
      UI.ring(G, cx, cy, r1, v[1], v[2], v[3], 0.95 * a, nil, 0, wd)
      UI.ring(G, cx, cy, r2, d[1], d[2], d[3], 0.9 * a, nil, 0, wd)
      -- (the energy: wisps winding round outside the rings, turning, each thinning off its tail)
      for k = 0, 5 do
        local a0 = t * 1.6 + k * pi / 3
        local rr = r2 * (1.16 + 0.1 * sin(t * 2.3 + k))
        for j = 0, 5 do
          local q = j / 6
          G.setLineWidth(max(1, wd * (1.1 - q * 0.9)))
          G.setColor(v[1], v[2], v[3], 0.55 * a * (1 - q))
          local b0 = a0 - q * 0.9
          G.arc("line", "open", cx, cy, rr - q * r2 * 0.12, b0 - 0.17, b0, 3)
        end
      end
    end
  end
  -- a wormhole's tier: an orb of light in its colour, with its type's rings (UI.holeRings)
  function UI.tier(G, tier, cx, cy, rad, rgb, a, t)
    a, t = a or 1, t or 0
    local r, g, b = rgb[1], rgb[2], rgb[3]
    G.setBlendMode("add")
    UI.glow(G, cx, cy, rad * 1.9, r, g, b, 0.35 * a)
    UI.holeRings(G, tier, cx, cy, rad * 0.92, a, t, max(1, rad * 0.16))
    G.setBlendMode("alpha")
    G.setColor(0.03, 0.02, 0.08, 0.9 * a)
    G.circle("fill", cx, cy, rad * 1.04, 32)
    G.setColor(r * 0.8, g * 0.8, b * 0.8, a)
    G.circle("fill", cx, cy, rad * 0.9, 32)
    G.setBlendMode("add")
    UI.glow(G, cx, cy, rad * 0.75, 1, 1, 1, 0.95 * a)
    G.setBlendMode("alpha")
  end

  -- Solgaleo's sun (gold, twelve rays turning) and Lunala's moon (a violet crescent, stars by it)
  local rays = {}
  function UI.rider(G, key, cx, cy, rad, a, t)
    a, t = a or 1, t or 0
    G.setBlendMode("add")
    if key == "lunala" then
      UI.glow(G, cx, cy, rad * 2, 0.5, 0.35, 1, 0.45 * a)
      G.setBlendMode("alpha")
      G.setColor(0.92, 0.9, 1, a)
      G.circle("fill", cx, cy, rad, 40)
      -- (the crescent: a disc of the card's dark cut out of the full one)
      G.setColor(0.1, 0.06, 0.24, a)
      G.circle("fill", cx + rad * 0.42, cy - rad * 0.22, rad * 0.86, 40)
      G.setBlendMode("add")
      for k = 1, 3 do
        local s = 0.6 + 0.4 * sin(t * 3 + k * 2.1)
        UI.sparkle(G, cx + rad * (0.3 + 0.45 * k) , cy - rad * (1.0 - 0.55 * k) , rad * 0.22 * s, 0.85, 0.8, 1, 0.9 * a, 0)
      end
    else
      UI.glow(G, cx, cy, rad * 2.1, 1, 0.65, 0.2, 0.45 * a)
      for k = 0, 11 do
        local ang = k / 12 * 2 * pi + t * 0.35
        local inner, outer = rad * 1.08, rad * (k % 2 == 0 and 1.62 or 1.38)
        local wd = rad * 0.2
        rays[1], rays[2] = cx + cos(ang) * outer, cy + sin(ang) * outer
        rays[3], rays[4] = cx + cos(ang + 0.5 * wd / rad) * inner, cy + sin(ang + 0.5 * wd / rad) * inner
        rays[5], rays[6] = cx + cos(ang - 0.5 * wd / rad) * inner, cy + sin(ang - 0.5 * wd / rad) * inner
        G.setColor(1, 0.8, 0.3, 0.85 * a)
        G.polygon("fill", rays)
      end
      G.setBlendMode("alpha")
      G.setColor(1, 0.88, 0.45, a)
      G.circle("fill", cx, cy, rad, 40)
      G.setBlendMode("add")
      UI.glow(G, cx - rad * 0.2, cy - rad * 0.25, rad * 0.8, 1, 1, 0.9, 0.7 * a)
    end
    G.setBlendMode("alpha")
  end

  -- the five lights' colours (a wormhole's, a hole's), bright and deep
  UI.LIGHT = {
    red = { 1, 0.3, 0.28 }, blue = { 0.3, 0.58, 1 }, green = { 0.32, 1, 0.55 },
    yellow = { 1, 0.84, 0.25 }, white = { 0.86, 0.9, 1 },
  }
  UI.DEEP = {
    red = { 0.38, 0.06, 0.1 }, blue = { 0.06, 0.12, 0.38 }, green = { 0.04, 0.28, 0.18 },
    yellow = { 0.36, 0.24, 0.04 }, white = { 0.2, 0.2, 0.34 },
  }

  return UI
end
