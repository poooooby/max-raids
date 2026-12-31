-- What shows of Dynamax in Black and White's own battles (src/gen5/dynamax.lua runs it): the button, the
-- giants, their energy and the scene of src/gen4/dynamax_look.lua, on this battle's own drawing. Its
-- Pokemon stand in a 3D field, each drawn by Art:sprite with its feet at a point: a giant is drawn from
-- that same point, larger, its Gigantamax form's picture in place of its own.
-- Measures are in the DS screen's pixels (256 x 192).
return function(mod, H, deps, base)
  local L = base(mod, H, deps)
  local U, X = deps.ui, nil
  local floor, max, min = math.floor, math.max, math.min
  local vis = L.vis
  L.GMAX_H, L.FOE_GMAX_H = 118, 88
  L.TOP_OWN = -14   -- (the player's may pass the top a little: its flames, never its head)
  L.BUTTON = { x = 4, y = 106, w = 68, h = 17, keyW = 12 }
  L.BUTTON_DUAL = { x = 14, y = 154, w = 84, h = 20, keyW = 13 }
  L.BUTTON_ONE = L.BUTTON
  local function clock() return love.timer.getTime() end

  function L.isAlly(b, mon) return b.used[mon] == true end
  function L.isShiny(_, mon) return mon.shiny == true end
  function L.species(mon) return mon.id end
  function L.multi(b) return (b.format or 0) ~= 0 end
  function L.wanted(b) return not b.p.noScene and b.view ~= nil end
  function L.hold(b)
    local text = L.scene.text
    b.mode, b.message, b.effect, b.elapsed = "message", "", nil, 0
    coroutine.yield()
    b:say(text)
  end
  function L.tell(b, text)
    -- (from the scene's end, an update: the battle's script goes on, and says it)
    if L.said then L.said = nil return b:advance() end
    b:say(text)
  end
  function L.shootTrainer(b, foe)
    local G, Art = love.graphics, H.g5("battle.Art")
    local id = foe and ("class" .. tostring(b.opponent and b.opponent.class)) or b.p.gender == "girl" and "girl" or "boy"
    if foe and not Art.hasTrainer(b.cart, id) then return nil end
    local n, w, h = foe and 1 or 2, 128, 128
    local c = G.newCanvas(w * n, h, { dpiscale = 1 })
    c:setFilter("nearest", "nearest")
    local tr = { img = c, quads = {}, n = n, ox = w / 2, oy = 118 }
    G.push("all")
    G.reset()
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    for i = 1, n do
      G.origin()
      G.setScissor(w * (i - 1), 0, w, h)
      G.setColor(1, 1, 1, 1)
      b.view.art:sprite(id, w * (i - 0.5), 118, 1, i == 2 and 0.6 or 0, not foe, true)
      tr.quads[i] = G.newQuad(w * (i - 1), 0, w, h, w * n, h)
    end
    G.pop()
    return tr
  end

  -- its own picture once drawn by itself: for the scene, its height and the points on its outline
  local W, FX, FY = 256, 128, 216
  function L.plain(b, mon)
    local G = love.graphics
    local c = G.newCanvas(W, W, { dpiscale = 1 })
    c:setFilter("nearest", "nearest")
    G.push("all")
    G.reset()
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    b.view.art:sprite(mon, FX, FY, 1, 0, L.isAlly(b, mon), true, nil, nil, nil, "battle")
    G.pop()
    local P = { img = c, box = { FX - 32, FY - 64, FX + 32, FY } }
    local ok, data = pcall(c.newImageData, c)
    if ok then
      local x0, y0, x1, y1, edges = U.boxAndEdges(data, 0, 0, W, W)
      data:release()
      if x1 and x1 > x0 then P.box, P.edges = { x0, y0, x1, y1 }, edges end
    end
    return P
  end

  -- ------- the giant's draw

  local OVER = [[
extern Image pat;
extern vec2 org;
extern vec2 patSize;
extern float scroll;
extern float k;
extern float eva;
extern vec4 tint;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  float a = Texel(tex, tc).a * color.a;
  if (a < 0.02) discard;
  vec4 p = Texel(pat, ((sc - org) * k + vec2(scroll, 0.0)) / patSize);
  float pa = p.a * eva;
  float al = pa + tint.a * (1.0 - pa);
  return vec4((p.rgb * pa + tint.rgb * tint.a * (1.0 - pa)) / max(al, 0.001), al * a);
}
]]
  local over, tried = nil, false
  local org, tint = { 0, 0 }, { L.TINT[1], L.TINT[2], L.TINT[3], 0 }
  local function overlayShader()
    if not tried then
      tried = true
      local img = U.patternImage()
      local ok, sh = pcall(love.graphics.newShader, OVER)
      if ok and img then
        over = sh
        sh:send("pat", img)
        sh:send("patSize", { img:getDimensions() })
      else mod.log:warn("dynamax: the giants' red could not be made (%s)", tostring(sh)) end
    end
    return over
  end
  -- how much larger than its own picture it stands, at y with the battle's own scale
  -- (in a double or triple battle the view stands close behind the one choosing: its head is held lower,
  -- so the foes and their HP boxes stay in sight)
  L.TOP_MULTI = 46
  local function heightOf(v, y, scale, grown)
    local tall = v.body + (v.tall - v.body) * grown
    if y > 60 then tall = min(tall, max(v.body * (v.front and 1 or v.art and 0.7 or 1.1), (y - (v.front and L.TOP or v.multi and L.TOP_MULTI or L.TOP_OWN)) / scale)) end
    return tall
  end
  local function drawGiant(orig, art, v, mon, x, y, scale, ...)
    local G, now = love.graphics, clock()
    local grown = L.size(v, now)
    local tall = heightOf(v, y, scale, grown)
    local big = v.art and grown > 0.5 and v.art or nil
    local s
    local back, sink = select(2, ...), select(5, ...)
    if big then s = scale * tall / max(1, big.box[4] - big.box[2]) else s = scale * tall / v.body end
    local args, n = { ... }, select("#", ...)
    local function put()
      if not big then return orig(art, mon, x, y, s, unpack(args, 1, n)) end
      local cut = big.box[4] - floor((sink or 0) * (big.box[4] - big.box[2]))
      if cut <= big.box[2] then return end
      local quad = L.aim(big, now, cut)
      G.draw(big.img, quad, floor(x + 0.5), floor(y + 0.5), 0, s, s, (big.box[1] + big.box[3]) / 2, cut)
    end
    put()
    L.drawn = (L.drawn or 0) + 1
    local pb = big and big.box or v.pic.box
    local ox = big and (pb[1] + pb[3]) / 2 or FX
    v.x0, v.y0, v.x1, v.y1 = x - (ox - pb[1]) * s, y - (pb[4] - pb[2]) * s, x + (pb[3] - ox) * s, y
    v.frame, v.edges, v.seenBack = L.frame, (big or v.pic).edges, back
    local sh = overlayShader()
    if not sh or grown <= 0.01 then return end
    local breath = 0.5 - 0.5 * math.cos(now * 2 * math.pi / L.BREATH.S)
    local flash = v.flash and max(0, 1 - (now - v.flash) / L.FLASH_S) or 0
    org[1], org[2] = G.transformPoint(x, y)
    local ex = G.transformPoint(x + 1, y)
    tint[4] = max((L.BREATH.MIN + (L.BREATH.MAX - L.BREATH.MIN) * breath) * L.PATTERN.TINT_K, L.FLASH * flash) * grown
    local before, mode, alpha = G.getShader(), G.getBlendMode()
    local cr, cg, cb, ca = G.getColor()
    G.setShader(sh)
    G.setBlendMode("alpha", "alphamultiply")
    G.setColor(1, 1, 1, ca)
    sh:send("org", org)
    sh:send("k", L.PATTERN.K / max(0.01, ex - org[1]))
    sh:send("tint", tint)
    sh:send("scroll", now * L.PATTERN.SPEED)
    sh:send("eva", (L.PATTERN.MIN + (L.PATTERN.MAX - L.PATTERN.MIN) * breath) * grown * (1 - flash))
    put()
    G.setShader(before)
    G.setBlendMode(mode, alpha)
    G.setColor(cr, cg, cb, ca)
  end

  -- ------- in the battle engine

  function L.install(patch, Battle)
    X = deps.X
    local Art, Gauge, View, Controls = H.g5("battle.Art"), H.g5("battle.Gauge"), H.g5("battle.View"), H.g5("battle.Controls")
    local Input = H.engine("src.core.Input")
    L.watchDevices(patch)

    patch(Art, "sprite", function(orig) return function(self, id, x, y, scale, ...)
      local v = L.drawing and type(id) == "table" and vis[id]
      if not v then return orig(self, id, x, y, scale, ...) end
      return drawGiant(orig, self, v, id, x, y, scale, ...)
    end end)
    patch(Art, "shadow", function(orig) return function(self, id, x, y, scale, ...)
      local v = L.drawing and type(id) == "table" and vis[id]
      if v then scale = scale * heightOf(v, y, scale, v.k) / v.body end
      return orig(self, id, x, y, scale, ...)
    end end)
    -- the mark in its HP box, left of the bar, drawn as the box draws its bar
    local marked = nil
    patch(Gauge, "draw", function(orig) return function(self, b, mon, ...)
      if not self.mrBar then
        local bar = self.bar
        self.mrBar = bar
        self.bar = function(x, y)
          bar(x, y)
          if marked then
            local G = love.graphics
            local cr, cg, cb, ca = G.getColor()
            L.icon(x - 50, y - 4, 10 + 0.6 * math.sin(clock() * 4))
            G.setColor(cr, cg, cb, ca)
            L.marked = (L.marked or 0) + 1
          end
        end
      end
      marked = X.on[mon]
      local r = orig(self, b, mon, ...)
      marked = nil
      return r
    end end)
    -- the move list: the Max Moves while Dynamax is picked or on, and its button
    patch(Controls, "moves", function(orig) return function(self, b, dual)
      if X.going(b, b.hero) then
        rawset(b, "move", function(_, id) return X.maxOf(b, b.hero, id) or Battle.move(b, id) end)
        local ok, err = pcall(orig, self, b, dual)
        rawset(b, "move", nil)
        if not ok then error(err, 0) end
      else orig(self, b, dual) end
      if L.drawing then
        L.dual = dual == true
        L.BUTTON = dual and L.BUTTON_DUAL or L.BUTTON_ONE
        L.button(b, self.view.font)
      end
    end end)

    patch(View, "draw", function(orig) return function(self, b, time, screen)
      X.keepAll(b)
      L.drawing = true
      if screen ~= 2 then L.frame = (L.frame or 0) + 1 end
      local ok, err = pcall(orig, self, b, time, screen)
      L.drawing = false
      if not ok then error(err, 0) end
      if screen == 2 or not next(vis) then return end
      local G = love.graphics
      local seen, flash = false, 0
      for mon, v in pairs(vis) do
        if v.frame == L.frame then seen = true end
        if v.flash then flash = max(flash, 1 - (clock() - v.flash) / L.FLASH_S) end
        if v.want == 0 and not v.t0 then vis[mon] = nil end
      end
      G.push("all")
      if seen and flash > 0 then
        G.setColor(1, 0.12, 0.3, L.WASH * flash)
        G.rectangle("fill", 0, 0, 256, 144)
      end
      -- (within the field: never over the words)
      local foot = (screen == 1 or b.mode == "message") and 144 or 128
      local x0, y0 = G.transformPoint(0, 0)
      local x1, y1 = G.transformPoint(256, foot)
      G.intersectScissor(x0, y0, max(0, x1 - x0), max(0, y1 - y0))
      L.energy(min(0.05, love.timer.getDelta()), seen)
      G.pop()
    end end)

    patch(Battle, "update", function(orig) return function(self, dt)
      local sc = L.scene
      if sc and sc.battle == self then
        self.age = self.age + dt
        L.said = true
        L.play(self, sc)
        L.said = nil
        return
      end
      if Input:wasPressed("r") and L.offered(self) then X.toggle(self) end
      return orig(self, dt)
    end end)
    patch(Battle, "press", function(orig) return function(self, key, ...)
      local sc = L.scene
      if sc and sc.battle == self then
        if sc.t > U.SCENE.SKIP_AFTER and (key == "a" or key == "b") then sc.skip = true end
        return
      end
      return orig(self, key, ...)
    end end)
    patch(Battle, "tap", function(orig) return function(self, x, y, dual)
      if L.scene and L.scene.battle == self then return self:press("a") end
      L.BUTTON = dual and L.BUTTON_DUAL or L.BUTTON_ONE
      if L.hit(self, x, y) then return X.toggle(self) end
      return orig(self, x, y, dual)
    end end)
  end

  return L
end
