-- What shows of Dynamax in HeartGold / SoulSilver's own battles (src/gen4/dynamax.lua runs it):
--   the DYNAMAX button on the move list, by tap or R
--   the Dynamax scene over the whole window (src/dmax_ui.lua's U.paintScene), the battle held meanwhile
--   the giant: the battle draws every Pokemon through Portrait.get and one love.graphics.draw after it,
--     in the open field and inside a move's pictures alike; that draw is made about its feet at the
--     giant's size, a Gigantamax one's as its form's picture, under the red and the Dynamax pattern
--   the red energy and the lightning shed off it, the red flash at its moves, the mark at its HP box
-- Measures are in the DS screen's own pixels (256 x 192; the message window from row 144).
return function(mod, H, deps)
  local U, D, T = deps.ui, deps.data, deps.T
  local Sprites, Bosses = deps.sprites, deps.bosses
  local floor, max, min, sin = math.floor, math.max, math.min, math.sin
  local L = {
    GROW_S = 0.6, K = 1.5, FOE_K = 1.35, DOUBLES_K = 0.8,
    GMAX_H = 100, FOE_GMAX_H = 78, TOP = 2,
    TINT = { 1, 0.15, 0.35 }, BREATH = { MIN = 0.14, MAX = 0.42, S = 2.4 },
    FLASH_S = 0.45, FLASH = 0.7, WASH = 0.32,
    PATTERN = { K = 2.6, SPEED = 34, MIN = 0.26, MAX = 0.46, TINT_K = 0.5 },
    BUTTON = { x = 115, y = 3, w = 68, h = 17, keyW = 12 },
    MOTES = 90, RATE = 30, BOLTS = 10,
  }
  local vis = setmetatable({}, { __mode = "k" })  -- [Pokemon on the field] = its look
  L.vis = vis
  local function eng(name) return H.g4("battle." .. name) end
  local function clock() return love.timer.getTime() end

  -- ------- pictures

  -- a Gigantamax form's sheet: the player's from behind, a foe's the raid boss's own
  local arts = {}
  local function artFor(species, gid, front, shiny)
    local pick
    local national = H.stand["src.core.game3.pokemon"].national(species)
    for _, key in ipairs(Bosses.ORDER) do
      local rec, sp = Bosses[key], Sprites[key]
      if rec.gmax == gid and rec.national == national and sp and (front or sp.back) then pick = pick or key end
    end
    if not pick then return nil end
    local sp = Sprites[pick]
    local path = "assets/bosses/" .. (front and "" or "backs/") .. pick .. (shiny and sp.shiny and "_shiny" or "") .. ".png"
    if arts[path] ~= nil then return arts[path] or nil end
    local data = U.imageData(path)
    if not data then arts[path] = false return nil end
    local S = front and sp or sp.back
    local x0, y0, x1, y1, edges = U.boxAndEdges(data, 0, 0, S.cell, S.cell)
    local img = love.graphics.newImage(data)
    img:setFilter("nearest", "nearest")
    data:release()
    arts[path] = { img = img, cell = S.cell, cols = S.cols or S.frames, frames = S.frames,
      quad = love.graphics.newQuad(0, 0, S.cell, S.cell, img:getDimensions()), box = { x0, y0, x1, y1 }, edges = edges,
      speed = (sp.speed and sp.speed[1] or 2) * U.ANIM_UNIT_S }
    return arts[path]
  end
  local function aim(art, now, rows)
    local i = floor(now / art.speed) % art.frames
    local c = art.cell
    art.quad:setViewport((i % art.cols) * c, floor(i / art.cols) * c, c, min(c, rows or c))
    return art.quad
  end

  -- (what of the battle engine these ask, each replaced on Black / White: src/gen5/dynamax_look.lua)
  function L.isAlly(b, mon) return b:isAlly(mon) end
  function L.isShiny(b, mon) return eng("Shiny").of(b.player, mon) end
  function L.species(mon) return mon.species end
  function L.multi(b) return b.double end
  function L.wanted(b) return eng("Animation").enabled(b) and b.animated end
  -- the battle held for the scene; let go again with its words
  function L.hold(b) b.phase, b.actor, b.panel, b.message, b.printer, b.timer = "action", nil, nil, "", nil, nil end
  function L.tell(b, text) b:_display(text, function() b:_advance() end) end
  L.artFor, L.aim = artFor, aim

  -- the game's own picture of a Pokemon, its opaque box and the points on its outline
  function L.plain(b, mon)
    local Portrait, Shiny = eng("Portrait"), eng("Shiny")
    local back = b:isAlly(mon)
    local look, shiny = Portrait.of(mon), Shiny.of(b.player, mon)
    local P = { img = Portrait.get(b.cart, look, back, 1, mon.female, shiny, "battle", mon), box = { 0, 0, 80, 80 } }
    local ok, pixels = pcall(Portrait.decode, b.cart, look, back, mon.female, 0, 0, shiny)
    if ok and type(pixels) == "string" and P.img:getWidth() == 80 then
      local data = love.image.newImageData(80, 80, "rgba8", pixels)
      local x0, y0, x1, y1, edges = U.boxAndEdges(data, 0, 0, 80, 80)
      data:release()
      P.box, P.edges = { x0, y0, x1, y1 }, edges
    end
    return P
  end

  -- ------- the giant's size

  local function lookOf(b, mon, d)
    local front = not L.isAlly(b, mon)
    local v = { mon = mon, front = front, pic = L.plain(b, mon), k = 1, from = 1, want = 1, motes = 0, spark = 0 }
    v.art = d.gmax and artFor(L.species(mon), d.gmax, front, L.isShiny(b, mon)) or nil
    local body = v.pic.box[4] - v.pic.box[2]
    local most = front and L.FOE_K or L.K
    local tall = v.art and (front and L.FOE_GMAX_H or L.GMAX_H) or body * most
    if L.multi(b) then tall = max(body * 1.1, tall * L.DOUBLES_K) end
    v.tall, v.body, v.multi = tall, body, L.multi(b)
    return v
  end
  local function ease(v, want)
    v.from, v.want, v.t0 = v.k, want, clock()
  end
  function L.size(v, now)
    if v.t0 then
      local u = min(1, (now - v.t0) / L.GROW_S)
      u = u * u * (3 - 2 * u)
      v.k = v.from + (v.want - v.from) * u
      if u >= 1 then v.t0 = nil end
    end
    return v.k
  end

  function L.grown(b, mon, d)
    local ok, v = pcall(lookOf, b, mon, d)
    if not ok then mod.log:warn("dynamax: its look could not be made (%s)", tostring(v)) return end
    v.k = 0
    vis[mon] = v
    ease(v, 1)
    if L.scene then v.k, v.t0 = 1, nil end
  end
  function L.shrunk(mon, _, quiet)
    local v = vis[mon]
    if not v then return end
    if quiet then vis[mon] = nil else ease(v, 0) end
  end
  function L.strike(mon)
    local v = vis[mon]
    if v then v.flash = clock() end
    if v then deps.bigCry(L.species(mon)) end
  end

  -- ------- the giant's draw

  local OVER = [[
extern Image pat;
extern vec2 org;
extern vec2 size;
extern vec2 patSize;
extern float scroll;
extern float k;
extern float eva;
extern vec4 tint;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  float a = Texel(tex, tc).a * color.a;
  if (a < 0.02) discard;
  vec4 p = Texel(pat, ((org + tc * size) * k + vec2(scroll, 0.0)) / patSize);
  float pa = p.a * eva;
  float al = pa + tint.a * (1.0 - pa);
  return vec4((p.rgb * pa + tint.rgb * tint.a * (1.0 - pa)) / max(al, 0.001), al * a);
}
]]
  local over, overTried = nil, false
  local org, extent, tint = { 0, 0 }, { 0, 0 }, { L.TINT[1], L.TINT[2], L.TINT[3], 0 }
  local function overlayShader()
    if not overTried then
      overTried = true
      local img = U.patternImage()
      local ok, sh = pcall(love.graphics.newShader, OVER)
      if ok and img then
        over = sh
        sh:send("pat", img)
        sh:send("patSize", { img:getDimensions() })
        sh:send("k", L.PATTERN.K)
      else
        mod.log:warn("dynamax: the giants' red could not be made (%s)", tostring(sh))
      end
    end
    return over
  end

  -- `raw` the real draw; the call's own arguments: with a quad (a picture cut as it sinks) or without
  local function drawGiant(raw, v, img, a1, a2, a3, a4, a5, a6, a7, a8)
    local G, now = love.graphics, clock()
    local grown = L.size(v, now)
    local box = v.pic.box
    local fx, fy = (box[1] + box[3]) / 2, box[4]
    -- (where its feet stand, how the call scales it, the line it is cut at)
    local X, Y, r, sx, sy, cut
    if type(a1) == "userdata" then
      local qx, qy, _, qh = a1:getViewport()
      X, Y, r, sx, sy = a2 - qx + fx, a3 - qy + fy, 0, 1, 1
      cut = a3 + qh
    else
      X, Y, r, sx, sy = a1, a2, a3 or 0, a4 or 1, a5 or a4 or 1
      local dx, dy = (fx - (a6 or 0)) * sx, (fy - (a7 or 0)) * sy
      local c, s = math.cos(r), sin(r)
      X, Y = X + c * dx - s * dy, Y + s * dx + c * dy
    end
    local art = v.art and grown > 0.5 and v.art or nil
    local tall = v.body + (v.tall - v.body) * grown
    -- (its head kept under the field's top)
    if v.front then tall = min(tall, max(v.body, Y - L.TOP)) end
    local P = art or v.pic
    local pb = P.box
    local s = tall / max(1, pb[4] - pb[2])
    local ox, oy = (pb[1] + pb[3]) / 2, pb[4]
    local image, quad = art and art.img or img, nil
    if art or cut then
      local cell = art and art.cell or 80
      local rows = cut and max(0, min(cell, floor((cut - (Y - oy * s)) / s))) or cell
      if rows <= 0 then return end
      if art then quad = aim(art, now, rows)
      else
        L.sink = L.sink or G.newQuad(0, 0, 80, 80, 80, 80)
        L.sink:setViewport(0, 0, 80, rows)
        quad = L.sink
      end
    end
    -- (at a pixel: the art keeps still between its frames)
    X, Y = floor(X + 0.5), floor(Y + 0.5)
    local kx, ky = sx * s, sy * s
    local function put()
      if quad then raw(image, quad, X, Y, r, kx, ky, ox, oy) else raw(image, X, Y, r, kx, ky, ox, oy) end
    end
    put()
    L.drawn = (L.drawn or 0) + 1
    v.x0, v.y0 = X - (ox - pb[1]) * math.abs(kx), Y - (oy - pb[2]) * math.abs(ky)
    v.x1, v.y1 = X + (pb[3] - ox) * math.abs(kx), Y
    v.frame, v.edges = L.frame, P.edges
    local sh = overlayShader()
    if not sh or grown <= 0.01 then return end
    local breath = 0.5 - 0.5 * math.cos(now * 2 * math.pi / L.BREATH.S)
    local flash = v.flash and max(0, 1 - (now - v.flash) / L.FLASH_S) or 0
    local iw, ih = image:getDimensions()
    org[1], org[2] = X - ox * kx, Y - oy * ky
    extent[1], extent[2] = iw * kx, ih * ky
    tint[4] = max((L.BREATH.MIN + (L.BREATH.MAX - L.BREATH.MIN) * breath) * L.PATTERN.TINT_K, L.FLASH * flash) * grown
    local before, mode, alpha = G.getShader(), G.getBlendMode()
    local cr, cg, cb, ca = G.getColor()
    G.setShader(sh)
    G.setBlendMode("alpha", "alphamultiply")
    G.setColor(1, 1, 1, ca)
    sh:send("org", org)
    sh:send("size", extent)
    sh:send("tint", tint)
    sh:send("scroll", now * L.PATTERN.SPEED)
    sh:send("eva", (L.PATTERN.MIN + (L.PATTERN.MAX - L.PATTERN.MIN) * breath) * grown * (1 - flash))
    put()
    G.setShader(before)
    G.setBlendMode(mode, alpha)
    G.setColor(cr, cg, cb, ca)
  end

  -- ------- the energy and the lightning

  local motes, live, bolts = {}, 0, {}
  for i = 1, L.MOTES do motes[i] = { x = 0, y = 0, vx = 0, vy = 0, t = 0, life = 1, r = 1, c = 1, ph = 0 } end
  for i = 1, L.BOLTS do bolts[i] = { t = 1, life = 1, xs = {}, ys = {} } end
  local function rnd(a, b) return a + (b - a) * math.random() end
  local function edge(v)
    local e = v.edges and v.edges[math.random(#v.edges)]
    local u, w = e and e[1] or math.random(), e and e[2] or math.random()
    return v.x0 + u * (v.x1 - v.x0), v.y0 + w * (v.y1 - v.y0), u, w
  end
  function L.energy(dt, shown)
    local G, E, S = love.graphics, U.ENERGY, U.SPARK
    for _, v in pairs(vis) do
      if shown and v.frame == L.frame and v.k > 0.05 then
        local h = v.y1 - v.y0
        v.motes = v.motes + L.RATE * v.k * dt
        while v.motes >= 1 do
          v.motes = v.motes - 1
          if live < L.MOTES then
            live = live + 1
            local m = motes[live]
            local u
            m.x, m.y, u = edge(v)
            m.vx, m.vy = (u - 0.5) * 2 * E.OUT * h, -rnd(E.RISE[1], E.RISE[2]) * h
            m.t, m.life, m.r = 0, rnd(E.LIFE[1], E.LIFE[2]), max(0.6, rnd(E.SIZE[1], E.SIZE[2]) * h)
            m.c, m.ph = math.random(#E.COLORS), math.random() * 6.28
          end
        end
        v.spark = v.spark - dt
        if v.spark <= 0 then
          v.spark = rnd(S.EVERY[1], S.EVERY[2])
          for _, bo in ipairs(bolts) do
            if bo.t >= bo.life then
              local x, y, u, w = edge(v)
              local ang = math.atan2(w - 0.5, u - 0.5) + rnd(-0.7, 0.7)
              local step = rnd(S.LEN[1], S.LEN[2]) * h / S.SEGS
              local dx, dy = math.cos(ang), sin(ang)
              for j = 0, S.SEGS do
                local off = j == 0 and 0 or rnd(-1, 1) * S.JAG * step
                bo.xs[j + 1], bo.ys[j + 1] = x + dx * step * j - dy * off, y + dy * step * j + dx * off
              end
              bo.t, bo.life = 0, rnd(S.LIFE[1], S.LIFE[2])
              break
            end
          end
        end
      end
    end
    if not shown then live = 0 end
    local i = 1
    while i <= live do
      local m = motes[i]
      m.t = m.t + dt
      if m.t >= m.life then
        motes[i], motes[live] = motes[live], m
        live = live - 1
      else
        m.x, m.y = m.x + (m.vx + math.cos(m.ph + m.t * 5) * 2) * dt, m.y + m.vy * dt
        local u = m.t / m.life
        local a = (u < 0.15 and u / 0.15 or (1 - u) / 0.85) * 0.9
        local c, r = E.COLORS[m.c], m.r * (1 - 0.4 * u)
        G.setColor(c[1], c[2], c[3], a * 0.25)
        G.circle("fill", m.x, m.y, r * 2.2, 10)
        G.setColor(c[1], c[2], c[3], a)
        G.circle("fill", m.x, m.y, r, 8)
        i = i + 1
      end
    end
    for _, bo in ipairs(bolts) do
      if bo.t < bo.life then
        bo.t = shown and bo.t + dt or bo.life
        local u = bo.t / bo.life
        local a = max(0, u < 0.6 and 1 or (1 - u) / 0.4) * rnd(0.75, 1)
        for pass = 1, 2 do
          local c = pass == 1 and S.GLOW or S.CORE
          G.setLineWidth(pass == 1 and 2 or 0.75)
          G.setColor(c[1], c[2], c[3], pass == 1 and a * S.GLOW_A or a)
          for q = 1, S.SEGS do G.line(bo.xs[q], bo.ys[q], bo.xs[q + 1], bo.ys[q + 1]) end
        end
      end
    end
    G.setLineWidth(1)
    G.setColor(1, 1, 1, 1)
  end
  function L.energyCount() return live end

  -- the red flash and the energy over the field, down to `foot`, in DS pixels: the DS picture's own field,
  -- or all of a wider one (WoobleView's Fill Screen paints a battle on the engine's larger layer) - still
  -- being painted, or done and laid under the picture, where it is painted on after
  local Layer
  local seenNow, flashNow, footNow = false, 0, 144
  local function paintOver(x, y, w)
    local G = love.graphics
    L.over = L.over or {}
    L.over[1], L.over[2], L.over[3] = x, y, w
    if seenNow and flashNow > 0 then
      G.setColor(1, 0.12, 0.3, L.WASH * flashNow)
      G.rectangle("fill", x, y, w, 144 - y)
    end
    -- (within the field: never over the words)
    local x0, y0 = G.transformPoint(x, y)
    local x1, y1 = G.transformPoint(x + w, footNow)
    G.intersectScissor(x0, y0, max(0, x1 - x0), max(0, y1 - y0))
    L.energy(min(0.05, love.timer.getDelta()), seenNow)
  end
  function L.overField(game, seen, flash, foot, scale)
    if Layer == nil then
      local ok, F = pcall(H.engine, "src.core.ds.FieldLayer")
      Layer = ok and type(F) == "table" and type(F.bounds) == "function" and type(F.paint) == "function" and F or false
    end
    seenNow, flashNow, footNow = seen, flash, foot
    local G = love.graphics
    local x, y, w = 0, 0, 256
    if Layer then x, y, w = Layer.bounds(2) end
    if x == 0 and y == 0 and Layer and game and game.layer then
      G.push("all")
      G.setScissor()
      G.setShader()
      Layer.paint(game, 2, paintOver)
      G.pop()
      return
    end
    G.push("all")
    G.scale(scale)
    paintOver(x, y, w)
    G.pop()
  end

  -- ------- the DYNAMAX button and the HP boxes' mark

  -- what the player presses for R: E on the keyboard unless they bound another key
  local device = "key"
  local function keyLabel()
    if device ~= "key" then return "R" end
    local Input = H.engine("src.core.Input")
    local pick
    for key, act in pairs(Input and Input.keyBindings or {}) do
      if act == "r" and key ~= "e" and key ~= "rctrl" and #key <= 2 then pick = key end
    end
    return (pick or "e"):upper()
  end
  -- whether the button is ours to show and press: not while another mod's shows Dynamax among its own
  -- (exports.dynamaxButton.host)
  L.host = nil
  function L.offered(b)
    if not deps.X.offered(b) then return false end
    if type(L.host) ~= "function" then return true end
    local ok, there = pcall(L.host)
    return not (ok and there == true)
  end
  function L.hit(b, x, y)
    local B = L.BUTTON
    return L.offered(b) and x >= B.x - 3 and x < B.x + B.w + 1 and y >= B.y - 4 and y < B.y + B.h + 3
  end
  local icon
  function L.icon(...) return icon(...) end
  function icon(x, y, s, a)
    local img = U.iconImage()
    if not img then return end
    love.graphics.setColor(1, 1, 1, a or 1)
    love.graphics.draw(img, x, y, 0, s / img:getWidth(), s / img:getHeight(), img:getWidth() / 2, img:getHeight() / 2)
  end
  local INK, SHADE = { 1, 1, 1, 1 }, { 0.28, 0.02, 0.1, 1 }
  local opts = { color = INK, shadow = SHADE }
  function L.button(b, font)
    local X = deps.X
    if not L.offered(b) then return end
    local G, B = love.graphics, L.BUTTON
    local lit = X.picked(b)
    local pulse = 0.5 + 0.5 * sin(clock() * 5)
    if lit then
      G.setColor(1, 0.25, 0.5, 0.22 + 0.2 * pulse)
      G.rectangle("fill", B.x - 3, B.y - 3, B.w + 6, B.h + 6, 7, 7)
    end
    G.setColor(0.12, 0.01, 0.05, 1)
    G.rectangle("fill", B.x, B.y, B.w, B.h, 5, 5)
    local r, g, bl = 0.46, 0.05, 0.19
    if lit then r, g, bl = 0.93, 0.16, 0.42 end
    G.setColor(r, g, bl, 1)
    G.rectangle("fill", B.x + 1, B.y + 1, B.w - 2, B.h - 2, 4, 4)
    G.setColor(1, 1, 1, lit and 0.28 or 0.16)
    G.rectangle("fill", B.x + 2, B.y + 2, B.w - 4, (B.h - 4) / 2, 3, 3)
    icon(B.x + 7, B.y + B.h / 2, lit and 9 + pulse or 9)
    if font then
      G.setColor(1, 1, 1, 1)
      local word = T.game("DYNAMAX")
      local w = font:width(word)
      local x0, x1 = B.x + 12, B.x + B.w - B.keyW
      font:draw(word, floor(x0 + (x1 - x0 - w) / 2 + 0.5), B.y + 1, opts)
      -- (its key: a cap at the right end)
      local kx = B.x + B.w - B.keyW
      G.setColor(0.1, 0.1, 0.14, 1)
      G.rectangle("fill", kx, B.y + 3, 10, B.h - 6, 3, 3)
      G.setColor(0.3, 0.3, 0.38, 1)
      G.rectangle("line", kx + 0.5, B.y + 3.5, 9, B.h - 7, 3, 3)
      G.setColor(1, 1, 1, 1)
      local label = keyLabel()
      font:draw(label, floor(kx + (11 - font:width(label)) / 2 + 0.5), B.y + 1, opts)
    end
    G.setColor(1, 1, 1, 1)
  end
  -- the mark in a Dynamaxed one's HP box, before its status and HP bar: drawn as the box draws its bar
  -- (its left end at x), so it slides and hides with the box
  local function mark(mon, x, y)
    if not (L.drawing and deps.X.on[mon]) then return end
    local cr, cg, cb, ca = love.graphics.getColor()
    icon(x - 45, y + 3, 9 + 0.6 * sin(clock() * 4))
    love.graphics.setColor(cr, cg, cb, ca)
    L.marked = (L.marked or 0) + 1
  end

  -- ------- the scene

  function L.shootTrainer(b, foe)
    -- (the trainer in two poses, the second with the arm up: drawn once each, in the update step)
    local G, Trainer = love.graphics, eng("Trainer")
    local n = foe and 1 or 2
    local c = G.newCanvas(80 * n, 80, { dpiscale = 1 })
    c:setFilter("nearest", "nearest")
    local tr = { img = c, quads = {}, n = n, ox = 40, oy = foe and 80 or 72 }
    G.push("all")
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    G.setBlendMode("alpha")
    local pose = { class = b.player.sprite == 97 and 1 or 0 }
    for i = 1, n do
      G.origin()
      G.translate(80 * (i - 1), 0)
      G.setScissor(80 * (i - 1), 0, 80, 80)
      G.setColor(1, 1, 1, 1)
      if foe then Trainer.draw(b.cart, b.trainer, 0, 0, 10)
      else
        local at = i == 1 and 0 or 0.14
        if i == 2 then pose.throw = true end
        G.translate(5 * floor(at * 30 + 1e-6) - 24, -72)
        Trainer.back(b.cart, pose, at, 0)
      end
      tr.quads[i] = G.newQuad(80 * (i - 1), 0, 80, 80, 80 * n, 80)
    end
    G.pop()
    return tr
  end

  local wall = 0
  function L.play(b, sc)
    local now = clock()
    sc.t = sc.t + min(0.05, now - wall)
    wall = now
    if sc.skip and sc.t < U.SM.OUT then
      sc.t = U.SM.OUT
      for i in ipairs(U.CUES) do sc.fired[i] = true end
    end
    for i, cue in ipairs(U.CUES) do
      if not sc.fired[i] and sc.t >= U.SM[cue.at] then
        sc.fired[i] = true
        local Se, Audio = H.stand["src.core.game3.se_ids"], H.stand["src.core.game3.audio"]
        if cue.se and Se.resolve(cue.se) then Audio.playSe(cue.se) end
        if cue.cry then deps.bigCry(L.species(sc.mon)) end
      end
    end
    if sc.gart then aim(sc.gart, now) end
    if not sc.grown and sc.t >= U.SM.OUT then
      sc.grown = true
      sc.grow()
    end
    if sc.t >= U.SM.END then
      L.scene, L.lift = nil, now
      L.tell(b, sc.text)
    end
  end

  -- the Dynamax of one: the scene and then its words, or the words alone with the battle's pictures off
  function L.begin(b, mon, grow, text)
    local ok, sc = pcall(function()
      if not L.wanted(b) or not U.SCENE.ON then return nil end
      local foe = not L.isAlly(b, mon)
      local X = deps.X
      local s = { t = 0, fired = {}, foe = foe, mon = mon, grow = grow, text = text, battle = b,
        ball = U.BALL_RGB[tonumber(mon.ball) or 4] or U.BALL_RGB[4], pic = L.plain(b, mon) }
      local gid = X.gmaxOf(b, mon)
      local art = gid and artFor(L.species(mon), gid, foe, L.isShiny(b, mon))
      if art then s.gart, s.gpic = art, { img = art.img, quad = aim(art, clock()), box = art.box } end
      local okT, tr = pcall(L.shootTrainer, b, foe)
      if okT then s.trainer = tr else mod.log:warn("dynamax: the trainer's picture: %s", tostring(tr)) end
      return s
    end)
    if not ok then mod.log:warn("dynamax: its scene could not be made (%s)", tostring(sc)) end
    if ok and sc then
      wall = clock()
      L.scene, L.scenes = sc, (L.scenes or 0) + 1
      L.hold(b)
      return
    end
    grow()
    deps.bigCry(L.species(mon))
    L.tell(b, text)
  end
  -- over the whole window (main.lua's render.hud)
  function L.drawScene(w, h)
    local sc = L.scene
    if sc then
      local game = H.game()
      if not (game and game.battle == sc.battle) then L.scene = nil return end
      U.paintScene(sc, w, h)
    elseif L.lift then
      local u = (clock() - L.lift) / U.SCENE.BACK
      if u >= 1 then L.lift = nil return end
      love.graphics.setColor(0, 0, 0, 1 - u)
      love.graphics.rectangle("fill", 0, 0, w, h)
      love.graphics.setColor(1, 1, 1, 1)
    end
  end

  -- ------- in the battle engine

  -- what the player last pressed with, for the button's key
  function L.watchDevices(patch)
    local Input = H.engine("src.core.Input")
    for name, kind in pairs({ keypressed = "key", gamepadpressed = "pad", joystickpressed = "pad", overlayPressed = "touch" }) do
      if type(Input[name]) == "function" then
        patch(Input, name, function(orig) return function(...) device = kind return orig(...) end end)
      end
    end
  end
  function L.install(patch, Battle)
    local X, Portrait, View = deps.X, eng("Portrait"), eng("View")
    local Input = H.engine("src.core.Input")
    L.watchDevices(patch)

    patch(eng("Widgets"), "hpBar", function(orig) return function(self, x, y, mon, ...)
      local r = orig(self, x, y, mon, ...)
      if mon then mark(mon, x, y) end
      return r
    end end)
    local waiting, waitingFor = nil, nil   -- (the picture asked for, its draw to come)
    patch(Portrait, "get", function(orig) return function(cart, species, back, frame, female, shiny, kind, mon)
      local img = orig(cart, species, back, frame, female, shiny, kind, mon)
      if L.drawing and mon and vis[mon] then waiting, waitingFor = img, vis[mon] end
      return img
    end end)
    patch(View, "draw", function(orig) return function(b)
      X.keepAll(b)
      X.sync(b)
      if not next(vis) then
        orig(b)
      else
        local G = love.graphics
        local raw = G.draw
        L.drawing, L.frame = true, (L.frame or 0) + 1
        G.draw = function(img, ...)
          if waiting ~= img then return raw(img, ...) end
          local v = waitingFor
          waiting, waitingFor = nil, nil
          return drawGiant(raw, v, img, ...)
        end
        local ok, err = pcall(orig, b)
        G.draw, L.drawing, waiting = raw, false, nil
        if not ok then error(err, 0) end
        local seen, flash = false, 0
        for mon, v in pairs(vis) do
          if v.frame == L.frame then seen = true end
          if v.flash then flash = max(flash, 1 - (clock() - v.flash) / L.FLASH_S) end
          if v.want == 0 and not v.t0 then vis[mon] = nil end
        end
        L.overField(b.game, seen, flash, 144, 2)
      end
      local game = b.game
      if b.phase == "choose" and b.menu == "moves" and b.ui and b.ui.bottomShown then
        local G = love.graphics
        G.push("all")
        if game and game.dualScreen then game:screen(2) end
        G.scale(2)
        L.button(b, b.ui.normal)
        if game and game.dualScreen then game:screen(1) end
        G.pop()
      end
    end end)

    patch(Battle, "update", function(orig) return function(self, dt)
      local sc = L.scene
      if sc and sc.battle == self then
        self.time = self.time + dt
        return L.play(self, sc)
      end
      -- (R in the move list, as the button)
      if Input:wasPressed("r") and L.offered(self) then X.toggle(self) end
      return orig(self, dt)
    end end)
    patch(Battle, "_advance", function(orig) return function(self, ...)
      if L.scene and L.scene.battle == self then return end
      return orig(self, ...)
    end end)
    for _, name in ipairs({ "keypressed", "mousepressed" }) do
      patch(Battle, name, function(orig) return function(self, key, ...)
        local sc = L.scene
        if sc and sc.battle == self then
          if sc.t > U.SCENE.SKIP_AFTER and (type(key) == "number" or key == "z" or key == "x") then sc.skip = true end
          return
        end
        return orig(self, key, ...)
      end end)
    end
  end

  return L
end
