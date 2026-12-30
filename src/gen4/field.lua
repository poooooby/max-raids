-- HeartGold's field for the dens (src/dens.lua), in the shapes it reads (the Gen 3 engine's map,
-- objects, collision, encounters, field, field_view and task modules), and the dens' beams drawn over
-- the DS field's 3D picture. All of Johto and Kanto outdoors is one grid there: a map's cells keep
-- their place in it (Route 29 begins at 608, 384), so a view for placing dens says where it begins.
return function(mod, H)
  local stand = H.stand
  local floor, min, abs = math.floor, math.min, math.abs

  local function world() local g = H.game(); return g and g.world, g end
  local function mapNumber(name) local Ids = H.engine("src.mods.gen4.Ids"); return Ids and Ids.mapNumber(name) end

  -- ------- the map: its kind as Gen 3's map types (route 3, town 1, cave 4, building 8)

  local KIND = { [1] = 1, [2] = 3, [3] = 4, [4] = 8 }
  local defs = {}
  local M = setmetatable({}, { __index = function(_, key)
    if key ~= "current" then return nil end
    local at = H.world("current")
    return at and at.mapId or nil
  end })
  function M.currentDef()
    local map, Maps = mapNumber(M.current), H.g4("Maps")
    local row = map and Maps and Maps[map]
    if not row then return nil end
    if not defs[map] then defs[map] = { mapType = KIND[row.kind] or 8, number = map } end
    return defs[map]
  end
  stand["src.core.game3.map"] = M

  -- ------- the cells

  local function objectAt(map, x, y)
    for _, o in ipairs(world():allObjects(map)) do if o.x == x and o.z == y then return true end end
    return false
  end
  local Objects = { runtimeByMap = setmetatable({}, { __index = function(_, name)
    local w = world()
    return w and w.extras and w.extras[mapNumber(name) or false] or nil
  end }) }
  stand["src.core.game3.objects"] = Objects

  -- a den answers A: only a person with a script or an answer of its own is talked to there (the
  -- den itself opens in the world.talk hook, before this one)
  function H.answers(name, id)
    for _, o in ipairs(Objects.runtimeByMap[name] or {}) do
      if o.id == id then o.onTalk = o.onTalk or function() end end
    end
  end

  -- the current map's view for placing dens (src/dens.lua Dn.pick), its cells from 0; x0, y0 where
  -- they begin. The ground is the mod API's map overview (its letters: . open, g / G grass, ~ water);
  -- what that does not tell - how high a cell lies, a waterfall or current among the water, where
  -- people walk and look, the tiles that start a scene - the engine's world does
  local CALM = { [16] = true, [21] = true }   -- (pond, sea)
  function H.denView(name)
    local w, g = world()
    local map = mapNumber(name)
    local o = H.world("mapOverview", name, { detail = true })
    if not (w and map and o and o.detailRows) then return nil end
    local rows, left, top = o.detailRows, o.originX, o.originY
    local function letter(x, y)
      local row = rows[y - top + 1]
      local c = row and x >= left and row:sub(x - left + 1, x - left + 1)
      return c and c ~= "" and c or " "
    end
    -- kept free: every person's walk, a trainer's sight all four ways, the tiles that start a scene,
    -- an item lying there or hidden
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
    for _, ob in ipairs(w:allObjects(map)) do
      if not ob.runtime then
        local at = ob.home or ob
        local rx, rz = at.rangeX or 0, at.rangeZ or 0
        if rx < 0 then rx = 3 end
        if rz < 0 then rz = 3 end
        rx, rz = min(rx, 8), min(rz, 8)
        box(at.x - rx - pad, at.z - rz - pad, at.x + rx + pad, at.z + rz + pad)
        if ob.trainer then
          local reach = min(12, tonumber(ob.param0) or 0) + D.SIGHT_PAD
          for cz = at.z - rz, at.z + rz do
            for cx = at.x - rx, at.x + rx do
              for k = 1, reach do mark(cx + k, cz); mark(cx - k, cz); mark(cx, cz + k); mark(cx, cz - k) end
            end
          end
        end
      end
    end
    local data = g.events and g.events.mapData and g.events:mapData(map)
    for _, ev in ipairs(data and data.tiles or {}) do
      box(ev.x - pad, ev.z - pad, ev.x2 - 1 + pad, ev.z2 - 1 + pad)
    end
    local function height(x, y) return w:height(map, x, y) end
    local x0, y0 = o.x0, o.y0
    return {
      w = o.width - (x0 - left), h = o.height - (y0 - top), x0 = x0, y0 = y0, warps = warps, reservedSet = reserved,
      open = function(x, y)
        x, y = x + x0, y + y0
        local c = letter(x, y)
        return (c == "." or c == "g" or c == "G") and not objectAt(map, x, y) and w:canStand(map, x, y) and true or false
      end,
      water = function(x, y)
        x, y = x + x0, y + y0
        if letter(x, y) ~= "~" then return false end
        local t = w:tile(map, x, y)
        return t ~= nil and t < 0x8000 and CALM[t % 256] == true and not objectAt(map, x, y)
      end,
      grass = function(x, y) local c = letter(x + x0, y + y0); return c == "g" or c == "G" end,
      -- level ground: no slope beside it
      ground = function(x, y)
        x, y = x + x0, y + y0
        local c = letter(x, y)
        if c ~= "." and c ~= "g" and c ~= "G" then return false end
        local h = height(x, y)
        return abs(height(x + 1, y) - h) < 1 and abs(height(x - 1, y) - h) < 1
          and abs(height(x, y + 1) - h) < 1 and abs(height(x, y - 1) - h) < 1
      end,
      reserved = function(x, y) return reserved[(x + x0) .. "," .. (y + y0)] == true end,
    }
  end

  -- ------- the route's wild Pokemon, the mod API's: every hour's in the grass and on the water (as
  -- a mod of wild encounters leaves them: encounter.table), Rock Smash's and the rods'

  local HOURS = { "MORN", "DAY", "NITE" }
  stand["src.core.game3.encounters"] = {
    tableFor = function(name)
      local ids = H.ids()
      if not (ids and mapNumber(name)) then return nil end
      local out = { land = { slots = {} }, water = { slots = {} }, rocks = { slots = {} }, fishing = { slots = {} } }
      local seen, any = {}, false
      local function add(kind, species)
        local num = species and ids:id("species", species)
        if not num or seen[kind .. num] then return end
        seen[kind .. num], any = true, true
        table.insert(out[kind].slots, { species = num })
      end
      for _, hour in ipairs(HOURS) do
        for kind, terrain in pairs({ land = "grass", water = "water" }) do
          local t = H.world("effectiveEncounters", name, terrain, { daytime = hour })
          if t and (t.chance or 0) > 0 then for species in pairs(t.dist or {}) do add(kind, species) end end
        end
      end
      local rec = H.record("encounters", name)
      for _, kind in ipairs({ "rocks", "fishing" }) do
        local area = rec and rec[kind]
        if area and (area.rate or 0) > 0 then for _, slot in ipairs(area.slots or {}) do add(kind, slot.species) end end
      end
      for _, area in pairs(out) do table.sort(area.slots, function(a, b) return a.species < b.species end) end
      return any and out or nil
    end,
  }

  -- ------- the awakening: the player held (a clear layer on the game's stack), the picture shaken
  -- (the field's own quake), a task stepped with the field

  local hold = { isOpaque = false, dsCanvas = true }
  function hold.update() H.stepTasks() end
  function hold.draw() end
  local function letGo()
    local g = H.game()
    if g and g.stack and g.stack:top() == hold then g.stack:pop() end
  end
  stand["src.core.game3.field"] = {
    -- (busy: a battle, words, a menu, a step, a script; no answer at the title)
    isLocked = function() return H.world("isBusy") ~= false end,
    lock = function() local g = H.game(); if g.stack:top() ~= hold then g.stack:push(hold) end end,
    unlock = letGo,
  }
  local pan = { cameraPanX = 0, cameraPanY = 0 }
  stand["src.core.game3.field_view"] = setmetatable({}, {
    __index = pan,
    __newindex = function(_, key, v)
      pan[key] = v
      local w = world()
      if w then w.quake = (pan.cameraPanX ~= 0 or pan.cameraPanY ~= 0) and { x = pan.cameraPanX, y = pan.cameraPanY } or nil end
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

  function H.badges() local p = H.player(); return p and tonumber(p.badges) or 0 end

  -- ------- the beams: each an upright picture in the field's 3D scene, put in as the scene draws its
  -- tall grass (after its people, with their depth), so whoever stands before a den hides its beam
  -- and a tree or roof does too. forEach(show): show(name, x, y, pose), pose = { image, width,
  -- height }, its foot at the south edge of the cell; its picture is premultiplied. They give their
  -- own light: the field's lights (the night's) are put out for them.
  -- isDen(x, y): whether a den lies on that cell of the field
  function H.installFieldDraw(forEach, isDen)
    local Scene = H.g4("Scene")
    if H.fieldDrawn or not (Scene and Scene.draw) then return end
    H.fieldDrawn = true
    local draw, warned = Scene.draw, false
    local touched = nil   -- (the grass whose drawing is ours, and its own)
    H.atEnd(function()
      if Scene.draw == H.sceneDraw then Scene.draw = draw end
      if touched then touched.maxRaids, touched.each = nil, nil end
      forEach, isDen = function() end, nil
      H.fieldDrawn = nil
    end)
    local scene, stamp, under
    local function clear(x, y, pose)
      if isDen and isDen(x, y) then return end
      return under(x, y, pose)
    end
    local function show(name, x, y, pose)
      local map = mapNumber(name)
      if map and scene.shown and scene.shown[map] and pose and pose.image then stamp(x, y, pose) return true end
      return false
    end
    local function beams(shader, G)
      G.setDepthMode("lequal", false)
      G.setBlendMode("alpha", "premultiplied")
      shader:send("lightMask", 0)
      forEach(show)
    end
    H.sceneDraw = function(self, ...)
      local grass = self.grass
      if grass and rawget(grass, "maxRaids") == nil and type(grass.each) == "function" then
        local each = grass.each
        grass.maxRaids = true
        touched = grass
        grass.each = function(g, map, time, fn)
          -- (the grass over whoever stands in it, left off a den: it lies on top of the grass)
          under = fn
          each(g, map, time, clear)
          if scene ~= self or self.pass == "none" then return end
          local G = love.graphics
          stamp = fn
          local ok, err = pcall(beams, self.shader, G)
          G.setBlendMode("alpha")
          G.setDepthMode("lequal", true)
          pcall(self.shader.send, self.shader, "lightMask", self.light and 1 or 0)
          if not ok and not warned then
            warned = true
            mod.log:warn("HeartGold: the dens' beams failed to draw: %s", tostring(err))
          end
        end
      end
      scene = self
      draw(self, ...)
      scene = nil
    end
    Scene.draw = H.sceneDraw
  end
end
