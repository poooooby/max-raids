-- Ultra Space's battle on Black / White: the game's own wild battle, one on one, in our world. This
-- battle's field is a 3D scene seen by a moving camera, so our world is one too: the world's floor
-- (src/ultra_world.lua's worldSpec: its tile, or a light's colours) out to a round wall that carries its
-- sky, worked out a pixel at a time from the battle's own camera, in place of the game's field and stages.
--   Us.start(foe, info, done)    foe from raid.lua's ultraFoe; done(result) once back in the field
--   Us.battle()                  the battle running, or nil ; Us.ui: where it shows, for the world's motion
return function(mod, H, deps)
  local Us = { worn = 0 }
  local min, floor = math.min, math.floor
  local cur = nil   -- { spec, on (its battle has begun) }
  -- in the battle's own units (a Pokemon stands on about 8 across): the wall's distance from the
  -- middle, the sky picture's height on it, how far up the picture the wall's foot is (a painted
  -- world's horizon; a light's sky ends at it), which part of the picture is behind the foe
  Us.WORLD = { FLOOR = 0.36, R = 26, SKY_H = 25, SKY_H_LIGHT = 11, HORIZON = 0.40, FOCUS = 0.66, BEHIND = -3.4,
    TILE = 9, HAZE = 0.45 }

  local GLSL = [[
extern Image sky;
extern Image tile;
extern vec3 eye;
extern vec3 rightAxis;
extern vec3 upAxis;
extern vec3 backAxis;
extern vec2 lens;
extern vec4 room;     // floor's height, the wall's radius, a floor tile's size, the haze's share
extern vec4 wall;     // sky width, sky height (units), the horizon's row, the column behind the foe
extern float behind;
extern float tiled;
extern vec3 near;
extern vec3 far;
extern vec3 haze;
extern vec3 light;

float disc(vec2 p, vec2 at) {
  float d = length((p - at) * vec2(1.0, 1.25)) / 4.2;
  return d;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 px = tc * vec2(256.0, 192.0);
  vec3 dir = rightAxis * ((px.x - 128.0) / lens.x) + upAxis * ((96.0 - px.y) / lens.y) - backAxis;
  float a = dot(dir.xz, dir.xz);
  float b = dot(eye.xz, dir.xz);
  float c = dot(eye.xz, eye.xz) - room.y * room.y;
  float tw = (-b + sqrt(max(0.0, b * b - a * c))) / max(a, 0.0001);
  float tf = dir.y < -0.0001 ? (room.x - eye.y) / dir.y : 100000.0;
  vec3 up;
  {
    vec3 p = eye + dir * tw;
    float along = atan(p.x, -p.z) * room.y;
    float u = wall.w + (along - behind) / wall.x;
    u = abs(mod(u + 1.0, 2.0) - 1.0);
    float v = wall.z - (p.y - room.x) / wall.y;
    up = Texel(sky, vec2(u, clamp(v, 0.004, wall.z - 0.004))).rgb;
  }
  vec3 p = eye + dir * min(tf, tw);
  vec3 ground = Texel(tile, p.xz / room.z).rgb;
  float away = clamp(length(p.xz) / room.y, 0.0, 1.0);
  if (tiled < 0.5) {
    float s = sin(p.x * 0.9 + sin(p.z * 0.45) * 1.7) * sin(p.z * 1.7 + sin(p.x * 0.35) * 2.1);
    ground = mix(near, far, away * away) * (1.0 + 0.07 * s);
  }
  ground = mix(ground, haze, smoothstep(1.0 - room.w, 1.0, away) * 0.9);
  // where each side stands: a soft shadow with a rim of the light
  float d = min(disc(p.xz, vec2(0.5, 7.0)), disc(p.xz, vec2(0.3, -10.0)));
  ground *= 1.0 - 0.34 * (1.0 - smoothstep(0.35, 1.0, d));
  ground = mix(ground, light, 0.5 * smoothstep(0.93, 0.97, d) * (1.0 - smoothstep(0.98, 1.02, d)));
  vec3 rgb = tf < tw ? ground : up;
  return vec4(rgb, 1.0);
}
]]
  local shader, mesh, blank, sent
  local function make()
    if mesh then return shader end
    local G = love.graphics
    mesh = G.newMesh({ { 0, 0, 0, 0 }, { 256, 0, 1, 0 }, { 256, 192, 1, 1 }, { 0, 192, 0, 1 } }, "fan", "static")
    local data = love.image.newImageData(1, 1)
    data:setPixel(0, 0, 1, 1, 1, 1)
    blank = G.newImage(data)
    data:release()
    local ok, sh = pcall(G.newShader, GLSL)
    if ok then shader = sh
    else mod.log:warn("Ultra Space: its world could not be drawn (%s); the route's shows", tostring(sh)) end
    return shader
  end
  local v3 = { eye = { 0, 0, 0 }, rightAxis = { 0, 0, 0 }, upAxis = { 0, 0, 0 }, backAxis = { 0, 0, 0 } }
  local function axis(name, v)
    local t = v3[name]
    t[1], t[2], t[3] = v.x, v.y, v.z
    shader:send(name, t)
  end
  local function draw(camera)
    local G, spec, K = love.graphics, cur.spec, Us.WORLD
    if sent ~= spec then
      sent = spec
      local Camera = H.g5("battle.Camera")
      local tile = type(spec.ground) ~= "table" and spec.ground or nil
      local w, h = spec.sky:getDimensions()
      local high = spec.painted and K.SKY_H or K.SKY_H_LIGHT
      shader:send("sky", spec.sky)
      shader:send("tile", tile or blank)
      shader:send("tiled", tile and 1 or 0)
      shader:send("lens", { Camera.fx, Camera.fy })
      shader:send("room", { K.FLOOR, K.R, K.TILE, K.HAZE })
      shader:send("wall", { high * w / h, high, spec.painted and K.HORIZON or 1, K.FOCUS })
      shader:send("behind", K.BEHIND)
      shader:send("near", tile and { 1, 1, 1 } or spec.near)
      shader:send("far", tile and { 1, 1, 1 } or spec.ground)
      shader:send("haze", spec.haze)
      shader:send("light", spec.light)
    end
    axis("eye", camera.eye)
    axis("rightAxis", camera.right)
    axis("upAxis", camera.up)
    axis("backAxis", camera.back)
    G.push("all")
    G.setShader(shader)
    G.setBlendMode("replace")
    G.setDepthMode()
    G.setColor(1, 1, 1, 1)
    G.draw(mesh)
    G.pop()
    Us.worn = Us.worn + 1
  end

  local function patch(tbl, name, build)
    local orig = tbl[name]
    local mine = build(orig)
    tbl[name] = mine
    H.atEnd(function() if tbl[name] == mine then tbl[name] = orig end end)
  end
  -- what the move being played does to the field (nil: nothing, or an engine without it)
  local function moveField(b)
    local Scene = H.g5("battle.MoveScene")
    local live = Scene and Scene.live and Scene.live(b)
    return live and live.layers and live.layers.field
  end
  local function install()
    if Us.installed then return true end
    local Art, Battle, Encounter = H.g5("battle.Art"), H.g5("Battle"), H.g5("Encounter")
    if not (Art and Art.background and Battle and Battle.begin and Encounter and Encounter.play) then return false end
    patch(Art, "background", function(orig) return function(self, b, time, camera)
      if not (cur and cur.on and cur.spec and shader) then return orig(self, b, time, camera) end
      -- (the game's light and its shadows are its own: made once, then told where the camera is)
      if self.place ~= b.place or self.format ~= b.format or not self.lighting then orig(self, b, time, camera) end
      self.lighting.camera = camera
      -- (a move may put its own picture in the field's place, or wash the field in a colour)
      local field = moveField(b)
      if field and field.hidden then return end
      draw(camera)
      local k = field and min(1, (field.level or 0) / 16) or 0
      if k > 0 then
        local G, c = love.graphics, field.color or 0
        G.setColor(c % 32 / 31, floor(c / 32) % 32 / 31, floor(c / 1024) % 32 / 31, k)
        G.rectangle("fill", 0, 0, 256, 192)
        G.setColor(1, 1, 1, 1)
      end
    end end)
    -- (from the world's white card straight into it: no opening over the field)
    patch(Encounter, "play", function(orig) return function(...)
      if cur and not cur.on then return true end
      return orig(...)
    end end)
    patch(Battle, "begin", function(orig) return function(self, p, kind, options, ...)
      if cur and not cur.on and options then
        options.weather = nil
        cur.on = true
      end
      return orig(self, p, kind, options, ...)
    end end)
    Us.installed = true
    return true
  end

  function Us.battle()
    local g = H.game()
    return cur and cur.on and g and g.mode == "battle" and g.battle or nil
  end

  local function wild(g, foe)
    local Identity = H.g5("Identity")
    local b, p = g.battle, g.player
    local mon = Identity.wild(b, p, foe.species, foe.level, nil, { plain = not foe.shiny })
    if foe.shiny and not mon.shiny then
      local ratio = b.data:personal(foe.species).genderRatio or 0
      local item = mon.item
      mon = b.data:mon(foe.species, foe.level, nil, nil, Identity.roll(Identity.owner(p), ratio, 2, 2, 1))
      Identity.formless(b.data, mon)
      Identity.shine(p, mon)
      mon.item, mon.shiny = item, true
    end
    return mon
  end

  function Us.start(foe, info, done)
    local g, Scripts = H.game(), H.engine("src.world.game5.Scripts")
    if not (g and g.player and g.battle and foe and foe.species and not g.script and install()) then return false, "no battle" end
    local worlds = deps.worlds
    local okS, spec = pcall(function()
      worlds.prep(info.color, info.world)
      local s = worlds.worldSpec(info.color, info.world)
      if not s then return nil end
      s.painted = worlds.painted(info.world) and type(s.ground) ~= "table" or false
      s.near = (worlds.LOOK[info.color] or worlds.LOOK.blue).floor
      if type(s.ground) ~= "table" then s.ground:setWrap("repeat", "repeat") end
      s.light = s.light or { 1, 1, 1 }
      return make() and s or nil
    end)
    if not okS or not spec then
      mod.log:warn("Ultra Space: its world could not be put in the battle (%s); the route's shows", tostring(spec))
      spec = nil
    end
    local okM, mon = pcall(wild, g, foe)
    if not okM then return false, tostring(mon) end
    cur = { spec = spec }
    local ok, err = pcall(g.event, g, function()
      local result = g:fight("wild", { mon = mon })
      cur = nil
      if done then pcall(done, result) end
      if result == "lose" and Scripts and Scripts.lose then Scripts.lose(g) end
    end)
    if not ok or g.scriptError then
      cur = nil
      return false, tostring(err or g.scriptError)
    end
    return true
  end

  -- the field in the window, for src/ultra_ambient.lua (which asks in the Gen 3 screen's 240 x 112)
  local function compact(g, b) return not g.dualScreen and b.mode ~= "message" and b.mode ~= "done" end
  Us.ui = {
    uiPoint = function(x, y)
      -- (render.hud's own viewport: the upper screen in the window; main.lua sets it)
      local g, v, b = H.game(), Us.viewport, Us.battle()
      if not (g and v and tonumber(v.gameWidth)) then return nil end
      return v.gameX + x / 240 * v.gameWidth, v.gameY + y / 112 * (b and compact(g, b) and 2 / 3 or 0.75) * v.gameHeight
    end,
    bottomShown = function() return true end,
    screenOver = function()
      local g, b = H.game(), Us.battle()
      if not b then return true end
      local Party = H.g5("battle.BattleParty")
      return compact(g, b) and (b.mode == "bag" or Party ~= nil and Party.owns(b.mode)) and true or false
    end,
  }
  local st = { over = false }
  Us.engine = {
    -- (not under the white it opens from)
    isActive = function()
      local b, g = Us.battle(), H.game()
      local v = b and g.reveal
      return b ~= nil and not (v and g.time < v.start + v.duration)
    end,
    getState = function()
      local b = Us.battle()
      st.over = not b or b.mode == "done" or b.caught or not b.foe or b.foe.hp <= 0
      return st
    end,
  }
  return Us
end
