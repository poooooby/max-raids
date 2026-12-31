-- The raid's touch pad at the foot of an upright screen, after WoobOS's touch battle panel, in Dynamax
-- colours: glass buttons (src/pad_glass.lua) lettered in Goldman (assets/fonts/goldman/) - the commands,
-- the moves, the pouch, the targets, Yes / No, the catch and its ball box. src/raid_look.lua makes it and
-- calls draw / catch; the hit boxes go in Pad.where and Rd.catchWhere as the wide screen's do.
--   makeRaidPad(mod, D) (D: raid_look's own, with L = the look) ; P.draw ; P.catch ; P.top ; P.warm
-- `s` is its unit: the window's width / 180.
return function(mod, D)
  local Rd, Pad, UI, T, L = D.Rd, D.Pad, D.UI, D.T, D.L
  local max, min, floor, sin, cos, pi, abs, sqrt = math.max, math.min, math.floor, math.sin, math.cos, math.pi, math.abs, math.sqrt
  local P = {}
  local LG = love.graphics
  local function rset(t, x, y, w, h) t.x, t.y, t.w, t.h = x, y, w, h; return t end
  -- the colours: hot Dynamax pink, amber, violet, slate
  local PINK, AMBER, VIOLET, SLATE, OFF = { 0.96, 0.10, 0.36 }, { 1, 0.58, 0.10 }, { 0.50, 0.22, 0.95 }, { 0.34, 0.27, 0.45 }, { 0.42, 0.38, 0.48 }
  P.PINK, P.SLATE = PINK, SLATE
  local LIP = 2.4

  -- capitals, accented Latin letters too (string.upper leaves those as they are); each made once
  local uppers = {}
  local function upper(str)
    local v = uppers[str]
    if not v then
      v = str:upper():gsub("\195([\160-\190])", function(c)
        return c == "\183" and nil or "\195" .. string.char(c:byte() - 32)
      end)
      uppers[str] = v
    end
    return v
  end
  local function warn(what, err)
    if mod and mod.log then mod.log:warn("the raid's touch pad: %s failed, drawn plainly instead: %s", what, tostring(err)) end
  end

  -- ------- the pictures set into the buttons: white, their shape in the alpha (made once, no canvas)
  local arts = {}
  local function made(n, fn)
    local ok, im = pcall(function()
      local d = love.image.newImageData(n, n)
      d:mapPixel(function(x, y)
        local a = 0
        for i = 0, 3 do a = a + (fn((x + 0.25 + 0.5 * (i % 2)) / n, (y + 0.25 + 0.5 * floor(i / 2)) / n) and 0.25 or 0) end
        return 1, 1, 1, a
      end)
      local i = LG.newImage(d); i:setFilter("linear", "linear"); return i
    end)
    return ok and im or false
  end
  local function rr(x, y, cx, cy, hw, hh, r)
    local qx, qy = abs(x - cx) - hw + r, abs(y - cy) - hh + r
    return sqrt(max(qx, 0) ^ 2 + max(qy, 0) ^ 2) + min(max(qx, qy), 0) < r
  end
  local SHAPE = {
    ball = function(x, y)
      local r = sqrt((x - 0.5) ^ 2 + (y - 0.5) ^ 2)
      return r < 0.1 or (r < 0.47 and r > 0.175 and abs(y - 0.5) > 0.04)
    end,
    run = function(x, y)
      for i = 0, 2 do local k = x - 0.02 - i * 0.29 - (0.36 - abs(y - 0.5)) * 0.62; if abs(y - 0.5) < 0.36 and k > 0 and k < 0.17 then return true end end
      return false
    end,
    bag = function(x, y)
      if rr(x, y, 0.5, 0.635, 0.145, 0.085, 0.03) or rr(x, y, 0.5, 0.46, 0.06, 0.08, 0.03) then return true end
      if rr(x, y, 0.5, 0.72, 0.2, 0.14, 0.07) or (abs(x - 0.5) < 0.3 and abs(y - 0.46) < 0.033) then return false end
      local h = sqrt((x - 0.5) ^ 2 + (y - 0.19) ^ 2)
      return rr(x, y, 0.5, 0.56, 0.3, 0.4, 0.2) or rr(x, y, 0.12, 0.68, 0.05, 0.18, 0.05) or rr(x, y, 0.88, 0.68, 0.05, 0.18, 0.05)
        or (y < 0.19 and h > 0.08 and h < 0.16)
    end,
  }
  local function art(kind)
    local a = arts[kind]
    if a ~= nil then return a or nil end
    if SHAPE[kind] then a = made(160, SHAPE[kind])
    elseif kind == "blank" then a = made(2, function() return false end)
    else
      -- (a type's sign: the white of its icon)
      local ok, im = pcall(function()
        local bytes = mod:read(kind == "mark" and "assets/ui/icon_dynamax.png" or "assets/ui/types/" .. kind .. ".png")
        local d = love.image.newImageData(love.filesystem.newFileData(bytes, kind .. ".png"))
        local r0, g0, b0
        d:mapPixel(function(x, y, r, g, b, al)
          local v = min(r, g, b)
          return 1, 1, 1, al * max(0, min(1, (v - 0.72) / 0.2))
        end)
        local i = LG.newImage(d); i:setFilter("linear", "linear"); return i
      end)
      a = ok and im or false
    end
    arts[kind] = a
    return a or nil
  end

  -- ------- the button: WoobOS's glass (one quad a button; the one light crosses them all)
  local shader, tried
  local RECT, TONE, ART = { 0, 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0, 0 }
  local sweepAt, s, clock, enter, nKey, drop, vis = 0, 1, 0, 1, 0, 0, 1
  local pressed = {}
  local function glassReady()
    if not tried then
      tried = true
      local ok, sh = pcall(LG.newShader, D.glass and D.glass.GLASS or "")
      if ok then shader = sh else warn("the buttons' shader", sh) end
    end
    return shader
  end
  local function button(G, t, c, sel, kind, size, ax, ay, aa, rad)
    glassReady()
    nKey = nKey + 1
    local e = max(0, min(1, enter * 1.6 - min(6, nKey) * 0.09))
    e = 1 - (1 - e) ^ 3
    local dy = (1 - e) * 9 * s
    drop, vis = dy, e
    rad = (rad or 7) * s
    if not shader then G.setColor(c[1], c[2], c[3], e); G.rectangle("fill", t.x, t.y + dy, t.w, t.h, rad, rad); return end
    local X, Y = G.transformPoint(t.x, t.y + dy)
    local as = (size or 0) * s
    ART[1], ART[2], ART[3], ART[4] = X + (ax or 0.8) * t.w - as / 2, Y + (ay or 0.5) * t.h - as / 2, max(1, as), max(1, as)
    RECT[1], RECT[2], RECT[3], RECT[4] = X, Y, t.w, t.h
    TONE[1], TONE[2], TONE[3] = c[1], c[2], c[3]
    local im = kind and art(kind)
    local sh = shader
    sh:send("rect", RECT); sh:send("tone", TONE); sh:send("press", 0); sh:send("sweep", sweepAt); sh:send("wide", 13 * s)
    sh:send("focus", sel and 1 or 0); sh:send("alpha", e); sh:send("art", im or art("blank")); sh:send("artBox", ART)
    sh:send("artA", im and (aa or 0.24) or 0); sh:send("rad", rad); sh:send("lip", LIP * s); sh:send("unit", s)
    sh:send("res", LG.getDPIScale())
    G.setColor(0, 0, 0, 0.3 * e)
    G.rectangle("fill", t.x + 0.5 * s, t.y + dy + (LIP + 1.6) * s, t.w - s, t.h, rad, rad)
    G.setShader(sh); G.setColor(1, 1, 1, 1)
    local o = 3 * s
    G.rectangle("fill", t.x - o, t.y + dy - o, t.w + o * 2, t.h + o * 2 + LIP * s)
    G.setShader()
  end

  -- ------- the lettering: Goldman leaning forward, white to a tint of its button, outlined in its dark
  local fonts, data = {}, nil
  local function font(px)
    px = max(6, floor(px + 0.5))
    if fonts[px] then return fonts[px] end
    if data == nil then
      local ok, fd = pcall(function() return love.filesystem.newFileData(mod:read("assets/fonts/goldman/Goldman-Bold.ttf"), "Goldman-Bold.ttf") end)
      data = ok and fd or false
    end
    local f = data and LG.newFont(data, px) or UI.font(px, true)
    if data and D.cjk then D.cjk(f, px) end
    fonts[px] = f
    return f
  end
  local fill, fillTried
  local C1 = { 1, 1, 1 }
  local RING = {}
  for i = 0, 7 do RING[i + 1] = { cos(i * pi / 4), sin(i * pi / 4) } end
  local function width(str, size) return font(size * s):getWidth(str) end
  local function fit(str, size, room) local wd = width(str, size); return wd > room and max(size * 0.5, size * room / wd) or size end
  local function fillReady()
    if not fillTried then
      fillTried = true
      local ok, sh = pcall(LG.newShader, [[
varying highp float ly;
#ifdef VERTEX
vec4 position(mat4 tp, vec4 vp) { ly = vp.y; return tp * vp; }
#endif
#ifdef PIXEL
uniform highp float y0; uniform highp float y1; uniform mediump vec3 foot;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  mediump float v = smoothstep(0.3, 1.0, clamp((ly - y0) / (y1 - y0), 0.0, 1.0));
  return vec4(mix(vec3(1.0), foot, v), Texel(tex, tc).a * color.a);
}
#endif
]])
      if ok then fill = sh else warn("the lettering's shader", sh) end
    end
    return fill
  end
  local function word(G, str, x, cy, size, c, align, box, big, a, still)
    fillReady()
    a = (a or 1) * (still and 1 or vis)
    local f = font(size * s)
    local wd, fh = f:getWidth(str), f:getHeight()
    if align == "center" then x = x + (box - wd) / 2 elseif align == "right" then x = x + box - wd end
    G.setFont(f)
    G.push()
    G.translate(floor(x + 0.5), floor(cy + (still and 0 or drop) + 0.5))
    G.shear(-0.18, 0)
    local y = -fh / 2
    local o = max(1, size * s * (big and 0.075 or 0.085))
    if big then
      G.setColor(1, 0.86, 0.92, a)
      for i = 1, 8 do local d = RING[i]; G.print(str, d[1] * o * 1.75, y + d[2] * o * 1.75) end
    end
    G.setColor(c[1] * 0.24, c[2] * 0.2, c[3] * 0.26, a)
    for i = 1, 8 do local d = RING[i]; G.print(str, d[1] * o, y + d[2] * o) end
    G.print(str, 0, y + o * 1.5)
    if fill then
      local _, ty = G.transformPoint(0, -size * s * 0.36)
      C1[1], C1[2], C1[3] = 0.55 + c[1] * 0.45, 0.55 + c[2] * 0.45, 0.55 + c[3] * 0.45
      fill:send("y0", ty); fill:send("y1", ty + size * s * 0.74); fill:send("foot", C1)
      G.setShader(fill)
    end
    G.setColor(1, 1, 1, a)
    G.print(str, 0, y)
    G.setShader()
    G.pop()
    return wd
  end
  P.word = word

  -- ------- the ground: a deep Dynamax storm - magenta falling to wine, halftone dots, the mark
  local mesh
  local DOTS
  local function ground(G, w, y0, h)
    if not mesh then
      mesh = LG.newMesh({ { 0, 0, 0, 0, 0.50, 0.05, 0.27, 1 }, { 1, 0, 0, 0, 0.36, 0.05, 0.34, 1 },
        { 1, 1, 0, 0, 0.13, 0.02, 0.15, 1 }, { 0, 1, 0, 0, 0.20, 0.02, 0.14, 1 } }, "fan", "static")
      local v = {}
      for r = 0, 13 do for c = 0, 17 do
        local x, y = c * 10 + (r % 2) * 5, r * 5.2 + 4
        local k = max(0, 1 - y / 62) * 1.35
        if k > 0.2 then for i = 0, 5 do
          local a0, a1 = i * pi / 3, (i + 1) * pi / 3
          v[#v + 1] = { x, y }; v[#v + 1] = { x + cos(a0) * k, y + sin(a0) * k }; v[#v + 1] = { x + cos(a1) * k, y + sin(a1) * k }
        end end
      end end
      DOTS = LG.newMesh(v, "triangles", "static")
    end
    G.setColor(1, 1, 1, 1)
    G.draw(mesh, 0, y0, 0, w, h)
    G.setColor(1, 0.35, 0.62, 0.2)
    G.draw(DOTS, 0, y0, 0, s, s)
    -- the light behind the buttons, breathing; two slow bands of energy
    G.setBlendMode("add")
    UI.glow(G, w * 0.5, y0 + h * 0.42, w * 0.55, 1, 0.12, 0.42, 0.3 + 0.05 * sin(clock * 1.6))
    for i = 0, 2 do
      local x = ((i * 0.37 + clock * 0.045) % 1.5 - 0.3) * w
      G.setColor(1, 0.4, 0.7, 0.05)
      G.polygon("fill", x, y0, x + w * 0.12, y0, x - w * 0.1, y0 + h, x - w * 0.22, y0 + h)
    end
    G.setBlendMode("alpha")
    local im = Pad.dynamaxMark()
    if im then
      local k = h * 1.0 / im:getWidth()
      G.setColor(1, 0.6, 0.8, 0.05)
      G.draw(im, w * 0.5, y0 + h * 0.5, 0.08 * sin(clock * 0.4), k, k, im:getWidth() / 2, im:getHeight() / 2)
    end
    G.setColor(1, 0.3, 0.55, 1); G.rectangle("fill", 0, y0, w, max(1.5, 0.9 * s))
    G.setColor(1, 0.75, 0.88, 0.9); G.rectangle("fill", 0, y0, w, max(1, 0.35 * s))
    G.setColor(0, 0, 0, 0.22); G.rectangle("fill", 0, y0 - 1.2 * s, w, 1.2 * s)
  end

  P.H = 104       -- the ground's height, in units (the window's width is 180)
  local lastT, upAt, lastMenu, menuAt
  -- (a frame begun: the ground up from the foot when it has been away, the buttons in one by one at each menu)
  local function begin(G, w, h, r, menu)
    s, clock = w / 180, r.t or 0
    if not lastT or clock - lastT > 0.2 or clock < lastT then upAt, lastMenu = clock, nil end
    lastT = clock
    if menu ~= lastMenu then lastMenu, menuAt = menu, clock end
    enter = min(1, max(0, (clock - menuAt) / 0.38))
    nKey, drop, vis = 0, 0, 1
    local up = 1 - UI.outCubic((clock - upAt) / 0.22)
    local y0 = h - P.H * s + up * 40 * s
    ground(G, w, y0, h - y0 + 2)
    local _, gy = G.transformPoint(0, y0)
    local run = clock % 4.2 / 0.95
    sweepAt = run < 1 and gy * 0.55 + (-40 + run * 330) * s or -1e5
    return y0
  end
  function P.top(w, h) return h - P.H * w / 180 end

  -- a slanted tag on a button's top right corner
  local TAGS = { super = { 0.06, 0.69, 0.31 }, normal = { 0.36, 0.40, 0.49 }, weak = { 0.91, 0.36, 0.08 }, none = { 0.13, 0.13, 0.19 } }
  -- (no wider than `room`: a long language's words are set smaller)
  local function tag(G, str, c, right, y, room)
    if enter < 0.7 then return end
    local size, h = fit(str, 5.6, room - 9 * s), 8.4 * s
    local w = width(str, size) + 7 * s
    local x, k = right - w + 1.5 * s, 2.2 * s
    G.setColor(0.1, 0.02, 0.1, 0.4); G.polygon("fill", x + k + s, y + s, x + w + k + s, y + s, x + w - k + s, y + h + s, x - k + s, y + h + s)
    G.setColor(1, 1, 1, 1); G.polygon("fill", x + k - s, y - 0.8 * s, x + w + k + s, y - 0.8 * s, x + w - k + s, y + h + 0.8 * s, x - k - s, y + h + 0.8 * s)
    G.setColor(c[1], c[2], c[3], 1); G.polygon("fill", x + k, y, x + w + k, y, x + w - k, y + h, x - k, y + h)
    word(G, str, x, y + h / 2, size, c, "center", w, false, 1, true)
  end

  -- a Pokémon standing on a button
  local function stand(G, d, cx, foot, w, h)
    if not (d and d.image and d.box) then return end
    local b = d.box
    local k = min(w / (b[3] - b[1]), h / (b[4] - b[2]))
    G.setColor(0, 0, 0, 0.3 * vis); G.ellipse("fill", cx, foot + drop, (b[3] - b[1]) * k * 0.45, 1.8 * s)
    G.setColor(1, 1, 1, vis)
    if d.quad then Rd.pixel(d.image, d.quad, cx, foot + drop, 0, k, k, (b[1] + b[3]) / 2, b[4])
    else Rd.pixel(d.image, cx, foot + drop, 0, k, k, (b[1] + b[3]) / 2, b[4]) end
  end

  local function backRow(G, w, y, h, r)
    local W, c = Pad.where, r.cmd
    if c.canDmax then
      local b = rset(W.back, 8 * s, y, 52 * s, h)
      button(G, b, SLATE, false)
      word(G, upper(T.c("button", "Back")), b.x, b.y + h / 2, fit(upper(T.c("button", "Back")), 9, b.w - 8 * s), SLATE, "center", b.w)
      local d = rset(W.dynamax, 65 * s, y, w - 73 * s, h)
      local lit = c.dmax == true
      if lit then
        G.setBlendMode("add"); UI.glow(G, d.x + d.w / 2, d.y + h / 2, d.w * 0.62, 1, 0.1, 0.4, 0.4 + 0.2 * sin(clock * 6)); G.setBlendMode("alpha")
      end
      local C = lit and PINK or P.DIM
      button(G, d, C, lit, "mark", 21, 0.87, 0.5, lit and 0.75 or 0.45)
      word(G, T("DYNAMAX"), d.x - 6 * s, d.y + h / 2, fit(T("DYNAMAX"), 10.6, d.w - 30 * s), C, "center", d.w, false, lit and 1 or 0.92)
    else
      rset(W.dynamax, 0, 0, 0, 0)
      local b = rset(W.back, 8 * s, y, w - 16 * s, h)
      button(G, b, SLATE, false)
      local wd = upper(T.c("button", "Back"))
      word(G, wd, b.x, b.y + h / 2, 9.4, SLATE, "center", b.w)
    end
  end
  P.DIM = { 0.52, 0.09, 0.25 }

  function P.draw(G, w, h, r)
    local W, c = Pad.where, r.cmd
    local menu, cur = c.menu, c.cursor or 1
    local y0 = begin(G, w, h, r, menu)
    rset(W.panel, 0, h - P.H * s, w, P.H * s)
    for i = 1, 4 do rset(W["move" .. i], 0, 0, 0, 0) end
    if menu == "main" then
      local f = rset(W.fight, 12 * s, y0 + 12 * s, w - 24 * s, 43 * s)
      local wd = upper(T(Pad.ITEMS[1].word))
      button(G, f, PINK, cur == 1, "ball", 66, 0.79, 0.52, 0.15, 9)
      word(G, wd, f.x + 6 * s, f.y + f.h / 2, fit(wd, 27, f.w * 0.54), PINK, "center", f.w * 0.56, true)
      local m = r.members[c.actor]
      stand(G, m and Rd.memberPicNow(m, r.t), f.x + f.w * 0.79, f.y + f.h * 0.87, f.w * 0.34, f.h * 0.92)
      local bw = (w - 22 * s) / 2
      local b = rset(W.bag, 8 * s, y0 + 63 * s, bw, 32 * s)
      local empty = c.bagEmpty
      wd = upper(T(Pad.ITEMS[2].word))
      button(G, b, empty and OFF or AMBER, cur == 2, "bag", 29, 0.82, 0.54, 0.34)
      word(G, wd, b.x, b.y + b.h / 2, fit(wd, 13.5, bw * 0.72), empty and OFF or AMBER, "center", bw * 0.86, false, empty and 0.6 or 1)
      b = rset(W.run, 14 * s + bw, y0 + 63 * s, bw, 32 * s)
      wd = upper(T(Pad.ITEMS[3].word))
      button(G, b, VIOLET, cur == 3, "run", 32, 0.79, 0.54, 0.3)
      word(G, wd, b.x, b.y + b.h / 2, fit(wd, 13.5, bw * 0.72), VIOLET, "center", bw * 0.86)
    elseif menu == "yesno" then
      rset(W.back, 0, 0, 0, 0); rset(W.dynamax, 0, 0, 0, 0)
      local bw = (w - 32 * s) / 2
      for i = 1, 2 do
        local t = rset(W["move" .. i], 12 * s + (i - 1) * (bw + 8 * s), y0 + 20 * s, bw, 60 * s)
        local C = i == 1 and PINK or SLATE
        local wd = upper(T(Pad.YESNO[i].word))
        button(G, t, C, cur == i, "ball", 66, 0.78, 0.64, 0.16, 9)
        word(G, wd, t.x, t.y + t.h / 2, fit(wd, 22, bw - 12 * s), C, "center", bw, true)
      end
    elseif menu == "target" then P.targets(G, w, y0, r)
    else
      local list = c.moveList or {}
      local bw, bh = (w - 22 * s) / 2, 30.5 * s
      local size = 11.6
      for i = 1, 4 do if list[i] then size = min(size, fit(list[i].name or "?", 11.6, bw - 13 * s)) end end
      for i = 1, 4 do
        local mv = list[i]
        local x, y = 8 * s + ((i - 1) % 2) * (bw + 6 * s), y0 + 12 * s + floor((i - 1) / 2) * (bh + 7 * s)
        if mv then
          local live
          if mv.live ~= nil then live = mv.live else live = (mv.pp or 0) > 0 end
          local t = rset(W["move" .. i], x, y, bw, bh)
          local C = live and P.vivid(mv.rgb) or OFF
          if mv.max then G.setBlendMode("add"); UI.glow(G, x + bw / 2, y + bh / 2, bw * 0.62, 1, 0.1, 0.4, 0.35); G.setBlendMode("alpha") end
          button(G, t, C, cur == i, not mv.itemId and mv.typeName and upper(mv.typeName) or nil, 32, 0.81, 0.56, 0.32)
          local a = live and 1 or 0.7
          if mv.itemId then
            Rd.itemIcon(G, mv.itemId, x + 4 * s, y + bh / 2 - 11 * s + drop, 22 * s, nil, vis * a)
            word(G, mv.name or "?", x + 29 * s, y + bh * 0.38, fit(mv.name or "?", 10.5, bw - 36 * s), C, nil, nil, false, a)
            word(G, mv.right or "", x, y + bh * 0.75, 7.4, C, "right", bw - 7 * s, false, a)
          else
            word(G, mv.name or "?", x + 6 * s, y + bh * 0.39, size, C, nil, nil, false, a)
            local pp = mv.right or L.pair(mv.pp or 0, mv.maxPp or 0, "/")
            word(G, upper(mv.typeName or ""), x + 6 * s, y + bh - 8 * s, 6.2, C, nil, nil, false, a)
            word(G, pp, x, y + bh - 8 * s, 7, C, "right", bw - 7 * s, false, a)
            local eff = mv.eff and Pad.EFF_WORD[mv.eff]
            if eff then tag(G, mv.effWord or T(eff), TAGS[mv.eff] or TAGS.normal, x + bw, y - 3.4 * s, bw) end
          end
        else
          G.setColor(0, 0, 0, 0.25); G.rectangle("fill", x, y, bw, bh, 7 * s, 7 * s)
        end
      end
      backRow(G, w, y0 + 85 * s, 13.5 * s, r)
    end
  end
  local viv = setmetatable({}, { __mode = "k" })
  function P.vivid(c)
    if not c then return OFF end
    local v = viv[c]
    if not v then
      local hi, lo = max(c[1], c[2], c[3]), min(c[1], c[2], c[3])
      if hi - lo < 0.14 then v = { c[1] * 0.95, c[2] * 0.95, c[3] * 0.95 }
      else local k = 0.96 / hi; local cut = lo * k * 0.4; v = { max(0.05, c[1] * k - cut * (1 - (c[1] - lo) / (hi - lo))), max(0.05, c[2] * k - cut * (1 - (c[2] - lo) / (hi - lo))), max(0.05, c[3] * k - cut * (1 - (c[3] - lo) / (hi - lo))) } end
      viv[c] = v
    end
    return v
  end

  function P.targets(G, w, y0, r)
    local W, c = Pad.where, r.cmd
    local list, all = c.moveList or {}, c.allPick ~= nil
    local bi
    for i = 1, 4 do if list[i] and list[i].boss then bi = i end end
    local function one(t, C, ic, name, share, sel, live, sub, eff, red, st)
      button(G, t, live and C or OFF, sel, "ball", t.h / s * 1.25, 0.86, 0.58, 0.14)
      local a = live and 1 or 0.6
      local is = min(t.h * 1.05, 26 * s)
      if ic then Pad.monIcon(G, ic, t.x + 3 * s, t.y + t.h / 2 - is * 0.55 + drop, is, r.t, a * vis, red) end
      local nx = t.x + is + 5 * s
      word(G, name, nx, t.y + t.h * 0.38, fit(name, 9.6, t.x + t.w - nx - 7 * s), live and C or OFF, nil, nil, false, a)
      if sub then word(G, sub, nx, t.y + t.h * 0.76, 6, OFF, nil, nil, false, 0.9)
      else L.bar(G, nx, t.y + t.h * 0.7 + drop, t.x + t.w - nx - 8 * s, 2.6 * s, share, vis) end
      if st then L.status(G, st, t.x + 5 * s, t.y - 3 * s, s * 0.5) end
      if eff then tag(G, T(Pad.EFF_WORD[eff]), TAGS[eff] or TAGS.normal, t.x + t.w, t.y - 3.4 * s, t.w * (st and 0.6 or 0.9)) end
    end
    local boss = r.boss
    local bt = bi and W["move" .. bi] or P.bossRect
    rset(bt, 8 * s, y0 + 11 * s, w - 16 * s, 21 * s)
    if boss then
      one(bt, PINK, r.bossIcon, boss.name, (boss.dispHp or boss.mon.hp or 0) / max(1, boss.mon.maxHp or 1),
        c.allPick == "spread" or (bi and c.cursor == bi), bi ~= nil or c.allPick == "spread", nil, c.bossEff, true, L.codeOf(boss))
    end
    local bw, bh = (w - 22 * s) / 2, 21 * s
    for i = 1, 4 do
      local m, row = r.members and r.members[i], list[i]
      if m and m.b then
        local isBoss = row and row.boss
        local live = row ~= nil and not isBoss and row.live ~= false
        local t = isBoss and P.spare or W["move" .. i]
        rset(t, 8 * s + ((i - 1) % 2) * (bw + 6 * s), y0 + 37 * s + floor((i - 1) / 2) * (bh + 4.5 * s), bw, bh)
        local sel
        if all then sel = row ~= nil and row.hit == true else sel = not isBoss and c.cursor == i end
        local sub = not live and ((m.b.down or 0) > 0 and T("Fainted") or (row and not isBoss and row.note) or (i == c.actor and T("User"))) or nil
        one(t, VIOLET, m.info and m.info.icon, m.info and m.info.name or m.b.name, (tonumber(m.b.mon.hp) or 0) / max(1, tonumber(m.b.mon.maxHp) or 1),
          sel, live, sub, row and not isBoss and row.eff, false, L.codeOf(m.b))
        if not row then rset(t, 0, 0, 0, 0) end
      end
    end
    local keep = c.canDmax; c.canDmax = nil
    backRow(G, w, y0 + 88.5 * s, 11.5 * s, r)
    c.canDmax = keep
  end
  P.bossRect, P.spare = {}, {}

  local boxOf, boxN, boxName = nil, nil, nil
  function P.catch(G, w, h, r, W)
    local c = r.cmd
    local y0 = begin(G, w, h, r, c.menu)
    local n = #c.balls
    if c.menu == "catchq" then
      local t = rset(W.catch, 12 * s, y0 + 12 * s, w - 24 * s, 43 * s)
      local wd = upper(T("Catch"))
      local C = n > 0 and PINK or OFF
      button(G, t, C, c.cursor == 1, "ball", 66, 0.79, 0.52, 0.15, 9)
      word(G, wd, t.x + 6 * s, t.y + t.h / 2, fit(wd, 27, t.w * 0.56), C, "center", t.w * 0.58, true, n > 0 and 1 or 0.6)
      if n > 0 then Rd.itemIcon(G, c.balls[c.ball].item, t.x + t.w * 0.79 - 17 * s, t.y + t.h / 2 - 17 * s + drop, 34 * s, nil, vis) end
      local b = rset(W.leave, 12 * s, y0 + 63 * s, w - 24 * s, 30 * s)
      wd = upper(T("Don't Catch"))
      button(G, b, SLATE, c.cursor == 2, "run", 32, 0.86, 0.54, 0.25)
      word(G, wd, b.x, b.y + b.h / 2, fit(wd, 13, b.w * 0.7), SLATE, "center", b.w * 0.92)
      rset(W.panel, 0, h - P.H * s, w, P.H * s)
      return
    end
    local bl = c.balls[c.ball]
    local cx, cy = w / 2, y0 + 25 * s
    local at = L.ballAt(r, n)
    G.setBlendMode("add"); UI.glow(G, cx, cy, 30 * s, 1, 0.3, 0.55, 0.55); G.setBlendMode("alpha")
    for i = 1, n do
      local off = (i - at + n / 2) % n - n / 2
      local ao = abs(off)
      if ao < 2.4 then
        local z = (ao < 1 and 30 - 12 * ao or 18 - 2 * (ao - 1)) * s
        Rd.itemIcon(G, c.balls[i].item, cx + off * 31 * s - z / 2, cy - z / 2, z, nil,
          ao < 1 and 1 - 0.4 * ao or max(0, 0.6 - 0.45 * (ao - 1)))
      end
    end
    for k = -1, 1, 2 do
      local t = rset(k < 0 and W.left or W.right, k < 0 and 8 * s or w - 32 * s, cy - 12 * s, 24 * s, 24 * s)
      button(G, t, VIOLET, false, nil, 0, 0.5, 0.5, 0, 12)
      UI.chevron(G, t.x + t.w / 2 + k * s, t.y + t.h / 2 + drop, 9 * s, k, 1, 1, 1, vis, 2.2 * s)
    end
    if bl then
      if boxOf ~= bl or boxN ~= bl.n then boxOf, boxN, boxName = bl, bl.n, (bl.name or "?") .. "  " .. L.xN(bl.n or 0) end
      local nm = boxName
      word(G, nm, 0, y0 + 50 * s, fit(nm, 11.5, w - 30 * s), PINK, "center", w, false, 1, true)
      UI.plain(G, bl.desc or "", 14 * s, y0 + 58 * s, D.L.twoLines(bl.desc or "", 5.6 * s, w - 28 * s), false, 1, 0.88, 0.94, 0.95, "center", w - 28 * s)
    end
    local b = rset(W.back, 8 * s, y0 + 78 * s, 52 * s, 19 * s)
    button(G, b, SLATE, false)
    local wd = upper(T.c("button", "Back"))
    word(G, wd, b.x, b.y + b.h / 2, fit(wd, 9.4, b.w - 8 * s), SLATE, "center", b.w)
    local u = rset(W.use, 65 * s, y0 + 78 * s, w - 73 * s, 19 * s)
    wd = upper(T("Use"))
    button(G, u, PINK, true, "ball", 26, 0.87, 0.55, 0.22)
    word(G, wd, u.x, u.y + u.h / 2, 13, PINK, "center", u.w)
    rset(W.panel, 0, y0, w, P.H * s)
  end

  -- made ahead, a step a call (from 1; w the window's width): true once done
  local WARM = { glassReady, fillReady }
  for _, k in ipairs({ "ball", "run", "bag", "mark", "blank" }) do WARM[#WARM + 1] = function() art(k) end end
  for _, px in ipairs({ 27, 22, 13.5, 13, 11.6, 11.5, 10.6, 9.6, 9.4, 9, 7, 6.2, 6, 5.6 }) do WARM[#WARM + 1] = function() font(px * s) end end
  function P.warm(i, w)
    s = w / 180
    if WARM[i] then WARM[i]() end
    return i >= #WARM
  end
  return P
end
