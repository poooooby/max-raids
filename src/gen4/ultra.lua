-- Ultra Space's battle on HeartGold / SoulSilver: the game's own wild battle, one on one, its scenery
-- our world's (src/ultra_world.lua's wallpaper, made while the world's card shows): the battle's
-- picture, the ground under each side - a soft shadow - and the layer its move pictures use.
--   Us = make(mod, H, { worlds = UltraWorld, light = function(color) -> r, g, b })
--   Us.start(foe, info, done)    foe from raid.lua's ultraFoe; done(result) once back in the field
--   Us.battle()                  the battle running, or nil ; Us.ui: where it shows, for the world's motion
-- A shiny Pokemon and its nature, gender and IVs are the game's own rolls (Shiny.identity).
return function(mod, H, deps)
  local Us = { worn = 0 }
  local cur = nil   -- { battle, set }

  local function canvasImage(G, w, h, draw)
    local c = G.newCanvas(w, h, { dpiscale = 1 })
    G.push("all")
    G.reset()
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    draw()
    G.pop()
    c:setFilter("nearest", "nearest")
    return c
  end
  local function shadow(G, cx, cy, rx, ry, c)
    for k = 8, 1, -1 do
      local q = k / 8
      G.setColor(c[1] * 0.12, c[2] * 0.12, c[3] * 0.16, 0.09)
      G.ellipse("fill", cx, cy, rx * q, ry * q, 48)
    end
    G.setColor(c[1], c[2], c[3], 0.35)
    G.setLineWidth(1)
    G.ellipse("line", cx, cy, rx, ry, 48)
  end

  -- the pictures of a battle's scenery (from an update: canvases); nil when the world has none
  local function scenery(color, world)
    local sheet = deps.worlds and deps.worlds.prep(color, world)
    local paper = sheet and sheet.bgImage
    if not paper then return nil end
    local G = love.graphics
    local light = deps.worlds.LIGHT[color] or deps.worlds.LIGHT.white
    local function wall(x) G.setColor(1, 1, 1, 1); G.draw(paper, x, 0, 0, 256 / paper:getWidth(), 160 / paper:getHeight()) end
    -- (the ground pieces lie in the scenery as two of 64 x 64 and three of 64 x 32)
    local set = { far = {}, near = {} }
    for i = 1, 2 do
      set.far[i] = canvasImage(G, 64, 64, function() shadow(G, 64 - (i - 1) * 64, 29, 54, 10, light) end)
    end
    for i = 1, 3 do
      set.near[i] = canvasImage(G, 64, 32, function() shadow(G, 66 - (i - 1) * 64, 14, 62, 9, light) end)
    end
    set.scene = canvasImage(G, 256, 192, function()
      G.setColor(0, 0, 0, 1)
      G.rectangle("fill", 0, 0, 256, 192)
      wall(0)
    end)
    -- (what the move pictures scroll: 512 x 256, going round)
    set.layer = canvasImage(G, 512, 256, function()
      G.setColor(0, 0, 0, 1)
      G.rectangle("fill", 0, 0, 512, 256)
      wall(0)
      wall(256)
      G.setColor(1, 1, 1, 1)
      G.setBlendMode("alpha", "premultiplied")
      for i = 1, 2 do G.draw(set.far[i], 64 + i * 64, 56) end
      for i = 1, 3 do G.draw(set.near[i], (i - 1) * 64, 120) end
    end)
    set.layer:setWrap("repeat", "repeat")
    local L = deps.worlds.LOOK[color] or deps.worlds.LOOK.blue
    set.fill = L.haze
    return set
  end

  local function dress(b)
    local ui, set = b.ui, cur.set
    if not (set and ui and ui.field) or ui.field.maxRaids then return end
    local f = ui.field
    f.maxRaids, f.scene, f.far, f.near, f.fill = true, set.scene, set.far, set.near, set.fill
    ui.pictures = ui.pictures or {}
    ui.pictures.scenery = { image = set.layer, w = 512, h = 256 }
    Us.worn = Us.worn + 1
  end

  local function install()
    if Us.installed then return true end
    local View = H.g4("battle.View")
    if not (View and View.draw) then return false end
    local draw = View.draw
    local mine = function(b)
      if cur and cur.battle == b then dress(b) end
      return draw(b)
    end
    View.draw = mine
    H.atEnd(function() if View.draw == mine then View.draw = draw end end)
    Us.installed = true
    return true
  end

  function Us.battle()
    local g = H.game()
    if cur and g and g.battle == cur.battle then return cur.battle end
    return nil
  end

  function Us.start(foe, info, done)
    local g = H.game()
    local Shiny = H.g4("battle.Shiny")
    if not (g and g.player and foe and foe.species and Shiny and install()) then return false, "no battle" end
    local okS, set = pcall(scenery, info.color, info.world)
    if not okS or not set then
      mod.log:warn("Ultra Space: its world could not be put in the battle (%s); the route's shows", tostring(set))
      set = nil
    end
    local okI, id = pcall(Shiny.identity, g.cart, g.player, foe.species, nil, not foe.shiny)
    if not okI then return false, tostring(id) end
    local ok, err = pcall(g.startBattle, g, foe.species, foe.level, function(result)
      cur = nil
      if done then pcall(done, result) end
      if result == "lost" then g:whiteOut() end
    end, nil, nil, { id = id })
    local b = g.battle
    if not (ok and b) then return false, tostring(err) end
    cur = { battle = b, set = set }
    -- (from the world's white card straight into it: no wipe of the field)
    if b.transition then
      b.transition = nil
      b:intro()
    end
    b.weather = nil
    return true
  end

  -- the field in the window, for src/ultra_ambient.lua (which asks in the Gen 3 screen's 240 x 112)
  Us.ui = {
    uiPoint = function(x, y)
      local g, P = H.game(), H.g4("Preferences")
      if not (g and P and P.viewport) then return nil end
      local left, top, k = P.viewport(g.dualScreen)
      return left + x / 240 * 512 * k, top + y / 112 * 288 * k
    end,
    bottomShown = function() return true end,
    screenOver = function()
      local g, b = H.game(), Us.battle()
      if not b or b.panel then return true end
      return not (g and g.dualScreen) and b.phase == "choose" and b.menu ~= "field"
    end,
  }
  local st = { over = false }
  Us.engine = {
    -- (not under the curtain of its entrance, whose white has cleared by frame 72)
    isActive = function()
      local b = Us.battle()
      local a = b and b.anim
      return b ~= nil and not (a and a.kind == "entrance" and (a.frame or 0) < 72)
    end,
    getState = function()
      local b = Us.battle()
      st.over = not b or b.phase == "done" or b.caughtBall ~= nil or b.foe.hp <= 0
      return st
    end,
  }
  return Us
end
