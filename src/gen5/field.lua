-- Black and White's field for the dens (src/dens.lua): what src/gen4/field.lua is on HeartGold. Unova's
-- outdoors is one grid too, and its people and grass are pictures in one 3D scene, where the dens'
-- beams are put up. The paths that curve (bridges, some streets) have no grid: no den lies there.
return function(mod, H)
  local stand = H.stand
  local min, abs = math.min, math.abs

  local function field() local g = H.game(); return g and g.field, g end
  -- "ZONE_391" -> the field's own name for the map
  local function mapName(id)
    local _, g = field()
    local Lifecycle = H.g5("Lifecycle")
    return g and Lifecycle and id and Lifecycle.mapNumber(g, id) or nil
  end

  -- ------- the map: a route outdoors by its name on the map (Gen 3's map type 3), any other place
  -- outdoors a town (1), the rest a building (8)

  local PLACES = 89
  local defs = {}
  local M = setmetatable({}, { __index = function(_, key)
    if key ~= "current" then return nil end
    local at = H.world("current")
    return at and at.mapId or nil
  end })
  function M.currentDef()
    local id = M.current
    if not id then return nil end
    if not defs[id] then
      local f = field()
      local map = mapName(id)
      local zone = map and f:zone(map)
      if not zone then return nil end
      local place = H.words(PLACES, zone.place) or ""
      local outdoor = not zone.indoor and zone.matrix.owners ~= nil and not f:supportsRail(map)
      -- (a route has wild Pokemon: its copy for the Funfest Missions has none)
      defs[id] = { mapType = not outdoor and 8 or zone.encounter and place:find("^Route %d") and 3 or 1, number = zone.id }
    end
    return defs[id]
  end
  stand["src.core.game3.map"] = M

  -- ------- the cells

  local Objects = { runtimeByMap = setmetatable({}, { __index = function(_, id)
    local f = field()
    local map = f and f.extras and mapName(id)
    return map and f.extras[map] or nil
  end }) }
  stand["src.core.game3.objects"] = Objects
  -- (A on a den reaches the world.talk hook by itself here)
  function H.answers() end

  function H.denView(id)
    local f, g = field()
    local map = mapName(id)
    local o = H.world("mapOverview", id, { detail = true })
    if not (map and o and o.detailRows) or g.player.map ~= map then return nil end
    local zone = f:zone(map)
    local rows, left, top = o.detailRows, o.originX, o.originY
    local function letter(x, y)
      local row = rows[y - top + 1]
      local c = row and x >= left and row:sub(x - left + 1, x - left + 1)
      return c and c ~= "" and c or " "
    end
    local reserved = {}
    local function mark(x, y) reserved[x .. "," .. y] = true end
    local function box(x0, y0, x1, y1) for y = y0, y1 do for x = x0, x1 do mark(x, y) end end end
    local D = H.rules and H.rules.RAID.DENS or { RESERVE_PAD = 1, SIGHT_PAD = 1 }
    local pad = D.RESERVE_PAD
    local warps = {}
    for _, m in ipairs(o.markers or {}) do
      if m.kind == "warp" then warps[#warps + 1] = { x = m.x - o.x0, y = m.y - o.y0 }
      elseif m.kind ~= "trainer" then mark(m.x, m.y) end
    end
    -- people: where each may walk (its second and third numbers), a trainer's sight all four ways
    for _, a in ipairs(zone.list) do
      if not a.rail then
        local rx, ry = min(a.params[2] or 0, 8), min(a.params[3] or 0, 8)
        box(a.x - rx - pad, a.y - ry - pad, a.x + rx + pad, a.y + ry + pad)
        if (a.trainer or 0) ~= 0 then
          local reach = min(12, a.sight or 0) + D.SIGHT_PAD
          for cy = a.y - ry, a.y + ry do
            for cx = a.x - rx, a.x + rx do
              for k = 1, reach do mark(cx + k, cy); mark(cx - k, cy); mark(cx, cy + k); mark(cx, cy - k) end
            end
          end
        end
      end
    end
    for _, s in ipairs(zone.signs) do if not s.rail then box(s.x - pad, s.y - pad, s.x + pad, s.y + pad) end end
    for _, t in ipairs(zone.triggers) do
      if not t.rail then
        box(t.x - pad, t.y - pad, t.x + math.max(1, t.width) - 1 + pad, t.y + math.max(1, t.height) - 1 + pad)
      end
    end
    local p = g.player
    local Forest = H.g5("field.Forest")
    local function height(x, y) return Forest.height(f, p, x, y) end
    local x0, y0 = o.x0, o.y0
    return {
      w = o.width - (x0 - left), h = o.height - (y0 - top), x0 = x0, y0 = y0, warps = warps, reservedSet = reserved,
      open = function(x, y)
        x, y = x + x0, y + y0
        local c = letter(x, y)
        return (c == "." or c == "g") and f:walkable(p, x, y) and f:objectAt(p, x, y) == nil
      end,
      -- (calm water: neither a waterfall nor a current, whose cells have other letters)
      water = function(x, y)
        x, y = x + x0, y + y0
        return letter(x, y) == "~" and f:water(p, x, y) == true and f:objectAt(p, x, y) == nil
      end,
      grass = function(x, y) return letter(x + x0, y + y0) == "g" end,
      -- level ground: no slope beside it
      ground = function(x, y)
        x, y = x + x0, y + y0
        local c = letter(x, y)
        if c ~= "." and c ~= "g" then return false end
        local h = height(x, y)
        return abs(height(x + 1, y) - h) < 1 and abs(height(x - 1, y) - h) < 1
          and abs(height(x, y + 1) - h) < 1 and abs(height(x, y - 1) - h) < 1
      end,
      reserved = function(x, y) return reserved[(x + x0) .. "," .. (y + y0)] == true end,
    }
  end

  -- ------- the route's wild Pokemon: every season's in the grass and on the water (the mod API's, as
  -- a mod of wild encounters leaves them), those of dark and rustling grass, rippling water and the rod

  local SEASONS = { "SPRING", "SUMMER", "AUTUMN", "WINTER" }
  local MORE = { darkGrass = "land", rustlingGrass = "land", ripplingWater = "water", fishing = "fishing",
    ripplingFishing = "fishing" }
  stand["src.core.game3.encounters"] = {
    tableFor = function(id)
      local ids = H.ids()
      if not (ids and mapName(id)) then return nil end
      local out = { land = { slots = {} }, water = { slots = {} }, rocks = { slots = {} }, fishing = { slots = {} } }
      local seen, any = {}, false
      local function add(kind, species)
        local num = species and ids:id("species", species)
        if not num or seen[kind .. num] then return end
        seen[kind .. num], any = true, true
        table.insert(out[kind].slots, { species = num })
      end
      for _, season in ipairs(SEASONS) do
        for kind, terrain in pairs({ land = "grass", water = "water" }) do
          local t = H.world("effectiveEncounters", id, terrain, { season = season })
          if t and (t.chance or 0) > 0 then for species in pairs(t.dist or {}) do add(kind, species) end end
        end
      end
      local rec = H.record("encounters", id)
      for name, kind in pairs(MORE) do
        local area = rec and rec[name]
        if area and (area.rate or 0) > 0 then for _, slot in ipairs(area.slots or {}) do add(kind, slot.species) end end
      end
      for _, area in pairs(out) do table.sort(area.slots, function(a, b) return a.species < b.species end) end
      return any and out or nil
    end,
  }

  -- ------- the awakening: the player held (a clear layer on the game's stack), the picture shaken (the
  -- field's camera), a task stepped with the field

  local hold = { isOpaque = false, dsCanvas = true }
  function hold.update() H.stepTasks() end
  function hold.draw() end
  stand["src.core.game3.field"] = {
    isLocked = function() return H.world("isBusy") ~= false end,
    lock = function() local g = H.game(); if g.stack:top() ~= hold then g.stack:push(hold) end end,
    unlock = function()
      local g = H.game()
      if g and g.stack and g.stack:top() == hold then g.stack:pop() end
    end,
  }
  local pan = { cameraPanX = 0, cameraPanY = 0 }
  local shaken = nil    -- (the field whose camera is ours for the while)
  local function shake(f)
    if shaken == f then return end
    if shaken then shaken.camera = nil end
    shaken = f
    if not f then return end
    function f.camera(self, p, x, y)
      return getmetatable(self).camera(self, p, x + pan.cameraPanX / 16, y + pan.cameraPanY / 16)
    end
  end
  H.atEnd(function() shake(nil) end)
  stand["src.core.game3.field_view"] = setmetatable({}, {
    __index = pan,
    __newindex = function(_, key, v)
      pan[key] = v
      shake((pan.cameraPanX ~= 0 or pan.cameraPanY ~= 0) and field() or nil)
    end,
  })
  local tasks = {}
  stand["src.core.game3.task"] = { spawn = function(fn) tasks[#tasks + 1] = fn end }
  function H.stepTasks()
    for i = #tasks, 1, -1 do
      local ok, done = pcall(tasks[i])
      if not ok or done then table.remove(tasks, i) end
    end
  end

  function H.badges()
    local p, n = H.player(), 0
    for _, had in pairs(p and p.badges or {}) do if had then n = n + 1 end end
    return n
  end

  -- ------- the beams, put in as the scene draws its tall grass (after its people, with their depth):
  -- src/gen4/field.lua's, on this scene's shader
  function H.installFieldDraw(forEach, isDen)
    local Scene, Effects, Forest = H.g5("field.Scene"), H.g5("field.Effects"), H.g5("field.Forest")
    if H.fieldDrawn or not (Scene and Effects and Forest) then return end
    H.fieldDrawn = true
    local draw, grass, warned = Scene.draw, Effects.grass, false
    local scene, player = nil, nil
    local quad, offset, none, clear, fog = nil, { 0, 0, 0 }, { -1, -1, -1 }, { 0, 0 }, { 0, 0 }
    local WeatherView = H.g5("field.WeatherView")
    local function show(id, x, y, pose)
      if mapName(id) ~= player.map or not (pose and pose.image) then return false end
      local G, view, shader = love.graphics, scene.view, scene.shader
      quad = quad or G.newMesh({ { -0.5, -1, 0, 0 }, { 0.5, -1, 1, 0 }, { 0.5, 0, 1, 1 }, { -0.5, 0, 0, 1 } }, "fan", "dynamic")
      local w, h = pose.width / 2, pose.height
      quad:setVertices({ { -w, -h, 0, 0 }, { w, -h, 1, 0 }, { w, 0, 1, 1 }, { -w, 0, 0, 1 } })
      quad:setTexture(pose.image)
      -- (its foot at the cell's south edge, a little up: on its ground, not in it)
      offset[1], offset[2], offset[3] = (x + 0.5) * 16 - view.x, Forest.height(scene.field, player, x, y) + 1 - view.y,
        (y + 1) * 16 - view.z
      shader:send("offset", offset)
      G.draw(quad)
      return true
    end
    local function beams()
      local G, shader = love.graphics, scene.shader
      G.setDepthMode("lequal", false)
      G.setBlendMode("alpha", "premultiplied")
      G.setColor(1, 1, 1, 1)
      -- (their own light: the field's lamps, the night's among them, left out)
      shader:send("tone", none)
      shader:send("raise", 0)
      shader:send("size", 1)
      -- (a fog's colour is laid on whatever is drawn, the clear round a beam too: none on them)
      local weather = WeatherView and WeatherView.shader(scene.field, player.map)
      if weather then
        fog[1], fog[2] = weather.offset, weather.step
        shader:send("fogRange", clear)
      end
      forEach(show)
      if weather then shader:send("fogRange", fog) end
    end
    local function ourGrass(state, time, fn)
      grass(state, time, function(x, y, ...)
        if isDen and isDen(x, y) then return end
        return fn(x, y, ...)
      end)
      if not scene or scene.pass == "none" then return end
      local G = love.graphics
      local ok, err = pcall(beams)
      G.setBlendMode("alpha")
      G.setDepthMode("lequal", true)
      if not ok and not warned then
        warned = true
        mod.log:warn("Black: the dens' beams failed to draw: %s", tostring(err))
      end
    end
    local function ourDraw(self, p, ...)
      -- (a map without wild Pokemon has no grass to draw: an empty one, for the beams' sake)
      if self.grassMap == p.map and self.grassStage == p.stage and not self.grass then self.grass = Effects.new() end
      scene, player = self, p
      draw(self, p, ...)
      scene, player = nil, nil
    end
    Effects.grass, Scene.draw = ourGrass, ourDraw
    H.atEnd(function()
      if Effects.grass == ourGrass then Effects.grass = grass end
      if Scene.draw == ourDraw then Scene.draw = draw end
      forEach, isDen = function() end, nil
      H.fieldDrawn = nil
    end)
  end
end
