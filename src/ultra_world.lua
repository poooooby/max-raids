-- Ultra Space's battle world as a terrain sheet for the game's own battle: a soft, out-of-focus
-- world - a floor fading into haze toward the horizon, an aurora's bands (green, pink, violet,
-- cyan) waving over a pale sky - tinted by the wormhole's colour, with soft shadows where the pads
-- would stand. The battle draws it as any terrain (BattleChrome's sheet: the whole picture, the
-- wallpaper alone - wrapping every 256 px for the intro's scroll -, the two pads, the Pokedex
-- page's strip); WoobleView draws the wallpaper at the window's resolution. For WoobleView's 3D
-- battle scene, W.worldSpec gives the same world as its registerBattleWorld takes it: the sky alone
-- (its foot the haze), the floor's colour, the haze, the light. Its `entry` is the battle intro's
-- scrolling background (BattleChrome.entry's, cached under the same key).
--
-- The Ultra Beasts' seven worlds are painted instead (src/ultra_worlds.lua: a sky picture and a
-- floor tile each; the wallpaper made from the two).
--
-- Made with shaders into canvases and read back (W.prepStep, a step a frame, from an update: never
-- in a draw), one sheet a world: the lights' colours kept for the session, the painted worlds the
-- last PAINT.KEEP of them.

local floor, max, min = math.floor, math.max, math.min

return function(mod, deps)
  deps = deps or {}
  local W = {}

  -- the sheet's key in BattleChrome's terrains (one a colour)
  function W.key(color) return "max_raids_ultra_" .. tostring(color or "blue") end

  -- each colour's world: FLOOR near / far (at the horizon), the SKY's haze at the horizon and at
  -- the top, the aurora's TINT (how much of the light's colour is mixed into its bands)
  W.LOOK = {
    blue = { floor = { 0.13, 0.42, 0.52 }, far = { 0.45, 0.7, 0.76 }, haze = { 0.62, 0.8, 0.84 },
      top = { 0.3, 0.44, 0.6 }, tint = 0.25 },
    red = { floor = { 0.45, 0.14, 0.2 }, far = { 0.78, 0.45, 0.48 }, haze = { 0.9, 0.66, 0.66 },
      top = { 0.5, 0.24, 0.36 }, tint = 0.4 },
    green = { floor = { 0.14, 0.4, 0.26 }, far = { 0.48, 0.74, 0.55 }, haze = { 0.7, 0.86, 0.72 },
      top = { 0.26, 0.44, 0.4 }, tint = 0.35 },
    yellow = { floor = { 0.48, 0.38, 0.14 }, far = { 0.82, 0.72, 0.45 }, haze = { 0.92, 0.86, 0.66 },
      top = { 0.52, 0.42, 0.3 }, tint = 0.4 },
    white = { floor = { 0.46, 0.48, 0.58 }, far = { 0.78, 0.8, 0.88 }, haze = { 0.9, 0.91, 0.96 },
      top = { 0.5, 0.52, 0.66 }, tint = 0.15 },
  }
  -- the light's own colour (the aurora's bands lean to it)
  W.LIGHT = {
    red = { 1, 0.35, 0.3 }, blue = { 0.35, 0.75, 1 }, green = { 0.4, 1, 0.55 },
    yellow = { 1, 0.85, 0.35 }, white = { 0.85, 0.9, 1 },
  }
  -- the horizon's row; the pads' shadows (centre x, y, half width, half height) as the game's pads
  -- stand: the foe's at x 112-240, y 48-80, the player's at x 0-128, y 96-112
  W.HORIZON = 58
  -- the sky picture's height for WoobleView's 3D scene (its foot the horizon's haze)
  W.SKY_H = 96
  -- drawn at SKY_K pixels a pixel (512 x 192): WoobleView stretches it over the window, smoother so
  W.SKY_K = 2
  W.SHADOW = { enemy = { 176, 70, 50, 8 }, player = { 66, 106, 58, 9 } }

  local WORLD_GLSL = [[
    uniform vec3 floorNear;
    uniform vec3 floorFar;
    uniform vec3 haze;
    uniform vec3 top;
    uniform vec3 light;
    uniform float tint;
    uniform float horizon;
    uniform float scale;
    const float TAU = 6.2831853;
    float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
    float noise(vec2 p) {
      vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
      return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
                 mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
    }
    // (read on a circle for x, so the picture wraps every 256 px with no seam)
    float fbm3(float ax, float y, float k) {
      float v = 0.0, a = 0.55, s = 1.0;
      for (int i = 0; i < 4; i++) {
        vec2 c = vec2(cos(ax), sin(ax)) * k * s;
        v += a * noise(vec2(c.x + float(i) * 17.3, y * s + c.y));
        s *= 2.03; a *= 0.5;
      }
      return v;
    }
    vec3 band(vec3 c) { return mix(c, light, tint); }
    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
      float x = sc.x / scale, y = sc.y / scale;
      float ax = x / 256.0 * TAU;
      vec3 col;
      if (y < horizon) {
        // the sky: from its top colour down to the haze at the horizon
        float k = y / horizon;
        col = mix(top, haze, smoothstep(0.0, 1.0, k));
        // soft clouds drifting through it
        float cl = fbm3(ax, y * 0.035, 1.6);
        col = mix(col, haze * 1.05, smoothstep(0.45, 0.85, cl) * 0.35);
        // the aurora: four soft bands waving across, out of focus
        vec3 cs[4];
        cs[0] = band(vec3(0.45, 1.0, 0.62)); cs[1] = band(vec3(1.0, 0.55, 0.82));
        cs[2] = band(vec3(0.62, 0.5, 1.0)); cs[3] = band(vec3(0.45, 0.92, 1.0));
        for (int i = 0; i < 4; i++) {
          float fi = float(i);
          float cy = horizon * (0.22 + 0.17 * fi) + 7.0 * sin(ax * (1.0 + mod(fi, 2.0)) + fi * 1.9)
            + 4.0 * sin(ax * 3.0 + fi * 0.7);
          float wdt = 6.0 + 3.0 * fbm3(ax + fi, fi, 1.2);
          float b = exp(-pow((y - cy) / wdt, 2.0));
          b *= 0.55 + 0.45 * fbm3(ax * 1.0 + fi * 2.0, y * 0.02, 2.2);
          col = mix(col, cs[i], b * 0.55);
        }
        // brighter toward the horizon, where the light gathers
        col += haze * 0.12 * smoothstep(0.6, 1.0, k);
      } else {
        // the floor: hazed far off, deeper near, with soft streaks running across it
        float d = (y - horizon) / (160.0 - horizon);
        float k = pow(d, 0.6);
        col = mix(floorFar, floorNear, k);
        col = mix(haze, col, smoothstep(0.0, 0.22, d));
        float st = fbm3(ax, y * 0.12, 2.5);
        col *= 0.9 + 0.2 * st;
        // the aurora's light lying on the floor near the horizon
        col += mix(vec3(0.45, 1.0, 0.62), light, 0.5) * 0.08 * (1.0 - smoothstep(0.0, 0.35, d));
      }
      return vec4(min(col, vec3(1.0)), 1.0) * color;
    }
  ]]

  local shader
  local function worldShader(G)
    if shader == nil then
      local ok, sh = pcall(G.newShader, WORLD_GLSL)
      shader = ok and sh or false
      if not ok then mod.log:warn("Ultra Space: the battle world's shader failed, a plain gradient instead: %s", tostring(sh)) end
    end
    return shader
  end

  -- a canvas read back into an image (linear: the world is soft)
  local function imageOf(c)
    local okD, data = pcall(c.newImageData, c)
    if not (okD and data) then return nil end
    local okI, img = pcall(love.graphics.newImage, data)
    if not (okI and img) then return nil end
    img:setFilter("linear", "linear")
    return img
  end

  -- the wallpaper into the canvas bound now (256 x hgt at 0, 0; the horizon at row `horizon`:
  -- the whole wallpaper's, or the sky picture's foot)
  -- (`scale` draws the same picture at that many pixels a pixel: the sky's finer copy)
  local function wallpaper(G, color, horizon, hgt, scale)
    horizon, hgt, scale = horizon or W.HORIZON, hgt or 160, scale or 1
    local L = W.LOOK[color] or W.LOOK.blue
    local sh = worldShader(G)
    if sh then
      sh:send("floorNear", L.floor)
      sh:send("floorFar", L.far)
      sh:send("haze", L.haze)
      sh:send("top", L.top)
      sh:send("light", W.LIGHT[color] or W.LIGHT.blue)
      sh:send("tint", L.tint)
      sh:send("horizon", horizon)
      sh:send("scale", scale)
      G.setShader(sh)
      G.setColor(1, 1, 1, 1)
      G.rectangle("fill", 0, 0, 256 * scale, hgt * scale)
      G.setShader()
    else
      for y = 0, hgt - 1 do
        local k = y < horizon and y / horizon or (y - horizon) / (160 - horizon)
        local a = y < horizon and L.top or L.far
        local b = y < horizon and L.haze or L.floor
        G.setColor(a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k, 1)
        G.rectangle("fill", 0, y * scale, 256 * scale, scale)
      end
    end
  end

  -- a pad's shadow: soft rings of the floor's deep colour, a faint lit rim
  local function shadow(G, color, s)
    local L = W.LOOK[color] or W.LOOK.blue
    local f = L.floor
    local cx, cy, rx, ry = s[1], s[2], s[3], s[4]
    for k = 10, 1, -1 do
      local q = k / 10
      G.setColor(f[1] * 0.35, f[2] * 0.35, f[3] * 0.4, 0.05 + 0.035 * (1 - q))
      G.ellipse("fill", cx, cy, rx * q, ry * q, 48)
    end
    local li = W.LIGHT[color] or W.LIGHT.blue
    G.setColor(li[1], li[2], li[3], 0.12)
    G.setLineWidth(1)
    G.ellipse("line", cx, cy, rx * 1.02, ry * 1.02, 48)
  end

  -- ------- the Ultra Beasts' worlds (src/ultra_worlds.lua): painted by their own shaders
  local WW = deps.worlds
  -- the painted sky picture's size, its strips (one a frame), the ground tile's size and strips
  W.PAINT = { SKY_W = 1536, SKY_H = 768, STRIPS = 16, TILE = 512, TILE_STRIPS = 4,
    -- the wallpaper made from them: the sky picture's rows from TOP (a share of its height) to its
    -- horizon over the wallpaper's top HORIZON rows, its point FOCUS across at FOCUS_AT of the
    -- wallpaper's width; the floor under it seen from EYE metres up through a lens of LENS pixels
    -- (a tile of the ground TILE_M metres), hazing over HAZE_ROWS under the horizon; the
    -- wrap's seam cross-faded over SEAM pixels; made SS times as big and halved down, its copy at
    -- HI times the size kept for WoobleView's flat backdrop (spec.wallpaper, drawn sharp)
    TOP = 0.1, FOCUS = 0.62, FOCUS_AT = 0.7, EYE = 1.6, LENS = 120, TILE_M = 6, HAZE_ROWS = 34,
    SEAM = 40, SS = 8, HI = 4,
    -- the painted worlds kept at once (each ~6 MB of pictures): the oldest let go past it
    KEEP = 2 }
  function W.painted(world) return WW ~= nil and world ~= nil and WW.WORLDS[world] ~= nil end
  -- the key of a hole's world: an Ultra Beast's world its own, else its light's colour
  local function idOf(color, world)
    if W.painted(world) then return world end
    return W.LOOK[color] and color or "blue"
  end
  function W.key(color, world) return "max_raids_ultra_" .. tostring(idOf(color, world)) end

  local sheets, jobs, keptOrder = {}, {}, {}

  local function newShader(G, src, what)
    local ok, sh = pcall(G.newShader, src)
    if not ok then
      mod.log:warn("Ultra Space: %s's shader failed: %s", what, tostring(sh))
      return nil
    end
    return sh
  end
  -- a shader painted into a canvas a strip at a time (coroutine.yield between strips)
  local function paint(G, canvas, sh, strips)
    local w, h = canvas:getDimensions()
    sh:send("size", { w, h })
    local step = math.ceil(h / strips)
    for y0 = 0, h - 1, step do
      G.push("all")
      G.origin()
      G.setCanvas(canvas)
      if y0 == 0 then G.clear(0, 0, 0, 1) end
      G.setScissor(0, y0, w, step)
      G.setShader(sh)
      G.setColor(1, 1, 1, 1)
      G.rectangle("fill", 0, 0, w, h)
      G.pop()
      coroutine.yield()
    end
  end
  local function imageOfMip(c)
    local okD, data = pcall(c.newImageData, c)
    if not (okD and data) then return nil end
    local okI, img = pcall(love.graphics.newImage, data, { mipmaps = true })
    if not (okI and img) then return nil end
    img:setFilter("linear", "linear")
    pcall(img.setMipmapFilter, img, "linear")
    pcall(img.setWrap, img, "repeat", "repeat")
    return img
  end
  -- `cur` (the wallpaper drawn SEAM wider on the left, at f pixels a pixel) into `into` (256 f x
  -- 160 f): the middle 256, its last SEAM columns fading into the columns left of the start
  -- (column c from cur's column c - 256 + seam: world x c - 256)
  local function seamInto(G, cur, f, into)
    local seam = W.PAINT.SEAM * f
    G.setCanvas(into)
    G.clear(0, 0, 0, 1)
    G.setColor(1, 1, 1, 1)
    G.draw(cur, -seam, 0)
    for c = 0, seam - 1 do
      G.setScissor(256 * f - seam + c, 0, 1, 160 * f)
      G.setColor(1, 1, 1, (c + 1) / seam)
      G.draw(cur, 256 * f - seam, 0)
    end
    G.setScissor()
  end
  -- the flat wallpaper (256 x 160) of a painted world: its sky picture over the horizon, its floor
  -- in perspective under it, hazing into the horizon. Made PAINT.SS times as big and halved down
  -- (each halving a 2 x 2 average), so the sky's shrinking and the floor's far rows do not alias;
  -- drawn a SEAM wider on the left, so the wrap at 256 can fade into what lies left of the start.
  -- Returns its copy at PAINT.HI times the size (an Image), or nil
  local function composeWallpaper(G, def, skyImg, groundImg, into)
    local P = W.PAINT
    local S = P.SS
    local seam = P.SEAM
    local tw = 256 + seam
    local big = G.newCanvas(tw * S, 160 * S, { dpiscale = 1 })
    big:setFilter("linear", "linear")
    local iw, ih = skyImg:getDimensions()
    local hzn = W.HORIZON
    local hI = WW.HORIZON * ih
    local t0 = P.TOP * ih
    local k = hzn / (hI - t0)
    local ox = P.FOCUS_AT * 256 - P.FOCUS * iw * k + seam
    G.push("all")
    G.origin()
    G.setCanvas(big)
    G.clear(0, 0, 0, 1)
    G.setColor(1, 1, 1, 1)
    G.draw(skyImg, ox * S, -t0 * k * S, 0, k * S, k * S)
    -- (the floor: a strip mesh, each row's tile coordinates by its depth)
    local rows = (160 - hzn) * S
    local verts = {}
    for i = 0, rows do
      local y = hzn * S + i
      local d = math.max(0.6, i / S)
      local z = P.LENS * P.EYE / d
      local half = (tw / 2) * z / P.LENS / P.TILE_M
      local v = z / P.TILE_M
      verts[#verts + 1] = { 0, y, 0.5 - half, v, 1, 1, 1, 1 }
      verts[#verts + 1] = { tw * S, y, 0.5 + half, v, 1, 1, 1, 1 }
    end
    local okM, mesh = pcall(G.newMesh, verts, "strip", "static")
    if okM and mesh then
      mesh:setTexture(groundImg)
      G.draw(mesh, 0, 0)
      mesh:release()
    end
    -- (the haze: deepest at the horizon)
    local hz = def.haze
    for i = 0, P.HAZE_ROWS * S - 1 do
      G.setColor(hz[1], hz[2], hz[3], math.exp(-i / (P.HAZE_ROWS * S * 0.32)))
      G.rectangle("fill", 0, hzn * S + i, tw * S, 1)
    end
    -- (a frame between the parts: the caller is a job's coroutine)
    local function pause()
      G.setCanvas()
      G.pop()
      coroutine.yield()
      G.push("all")
      G.origin()
    end
    pause()
    -- (halved down to the wallpaper's size, the larger copy taken on the way)
    local cur, f = big, S
    local hi
    while true do
      if f == P.HI and not hi then
        hi = G.newCanvas(256 * f, 160 * f, { dpiscale = 1 })
        seamInto(G, cur, f, hi)
        pause()
      end
      if f <= 1 then break end
      f = f / 2
      local half = G.newCanvas(tw * f, 160 * f, { dpiscale = 1 })
      half:setFilter("linear", "linear")
      G.setCanvas(half)
      G.clear(0, 0, 0, 1)
      G.setColor(1, 1, 1, 1)
      G.draw(cur, 0, 0, 0, 0.5, 0.5)
      cur:release()
      cur = half
    end
    seamInto(G, cur, 1, into)
    G.setCanvas()
    G.pop()
    cur:release()
    coroutine.yield()
    local hiImg = hi and imageOf(hi) or nil
    if hi then hi:release() end
    return hiImg
  end
  local function paintShadow(G, def, s)
    local f = def.shadow
    local cx, cy, rx, ry = s[1], s[2], s[3], s[4]
    for k = 10, 1, -1 do
      local q = k / 10
      G.setColor(f[1], f[2], f[3], 0.06 + 0.04 * (1 - q))
      G.ellipse("fill", cx, cy, rx * q, ry * q, 48)
    end
  end

  -- the battle's sheet from a wallpaper canvas `bg` and its pads' shadows (shadowFn(G, s))
  local function sheetFrom(G, bg, shadowFn)
    local en = G.newCanvas(256, 160, { dpiscale = 1 })
    local pl = G.newCanvas(256, 160, { dpiscale = 1 })
    local full = G.newCanvas(256, 160, { dpiscale = 1 })
    local dex = G.newCanvas(256, 256, { dpiscale = 1 })
    local entry = G.newCanvas(256, 512, { dpiscale = 1 })
    G.push("all")
    G.origin()
    G.setCanvas(en); G.clear(0, 0, 0, 0); shadowFn(G, W.SHADOW.enemy)
    G.setCanvas(pl); G.clear(0, 0, 0, 0); shadowFn(G, W.SHADOW.player)
    G.setCanvas(full); G.clear(0, 0, 0, 1)
    G.setColor(1, 1, 1, 1)
    G.draw(bg, 0, 0); G.draw(en, 0, 0); G.draw(pl, 0, 0)
    -- (the Pokedex page shows the wallpaper's top 240 x 112)
    G.setCanvas(dex); G.clear(0, 0, 0, 1)
    G.draw(bg, 0, 0)
    -- (the intro's entry background, 256 x 512 as the cart's: the wallpaper, its last row carried
    -- on down, the wallpaper upside down at the foot - the intro's scroll wraps every 512 rows)
    G.setCanvas(entry); G.clear(0, 0, 0, 1)
    G.draw(bg, 0, 0)
    local lastRow = G.newQuad(0, 159, 256, 1, 256, 160)
    G.draw(bg, lastRow, 0, 160, 0, 1, 192)
    G.draw(bg, 0, 512, 0, 1, -1)
    G.setCanvas()
    G.pop()
    local e = {
      image = imageOf(full), bgImage = imageOf(bg), enemyPlat = imageOf(en), playerPlat = imageOf(pl),
      postDexImage = imageOf(dex), w = 256, h = 160,
    }
    local ei = imageOf(entry)
    e.entry = ei and { image = ei, w = 256, h = 512 } or nil
    for _, c in ipairs({ en, pl, full, dex, entry }) do c:release() end
    if not (e.image and e.bgImage and e.enemyPlat and e.playerPlat and e.postDexImage and e.entry) then return nil end
    return e
  end

  -- a light's colour world (the tinted haze), at once
  local function colourJob(G, color)
    local bg = G.newCanvas(256, 160, { dpiscale = 1 })
    local sky = G.newCanvas(256 * W.SKY_K, W.SKY_H * W.SKY_K, { dpiscale = 1 })
    local HI = W.PAINT.HI
    local hi = G.newCanvas(256 * HI, 160 * HI, { dpiscale = 1 })
    G.push("all")
    G.origin()
    G.setCanvas(bg); G.clear(0, 0, 0, 1); wallpaper(G, color)
    G.setCanvas(sky); G.clear(0, 0, 0, 1); wallpaper(G, color, W.SKY_H, W.SKY_H, W.SKY_K)
    G.setCanvas(hi); G.clear(0, 0, 0, 1); wallpaper(G, color, nil, nil, HI)
    G.setCanvas()
    G.pop()
    local e = sheetFrom(G, bg, function(G2, s) shadow(G2, color, s) end)
    if e then e.sky, e.wallpaper = imageOf(sky), imageOf(hi) end
    bg:release(); sky:release(); hi:release()
    return e
  end
  -- a picture of the mod's (a backdrop): an Image, mipmapped and repeating when `tile`; nil when
  -- it cannot be read
  local function pictureOf(path, tile)
    local okR, bytes = pcall(mod.read, mod, path)
    if not (okR and type(bytes) == "string" and #bytes > 0) then
      mod.log:warn("Ultra Space: the backdrop %s could not be read: %s", path, tostring(bytes))
      return nil
    end
    local ok, img = pcall(function()
      local data = love.image.newImageData(love.filesystem.newFileData(bytes, path:match("[^/]+$")))
      local im = love.graphics.newImage(data, tile and { mipmaps = true } or nil)
      im:setFilter("linear", "linear")
      if tile then
        pcall(im.setMipmapFilter, im, "linear")
        im:setWrap("repeat", "repeat")
      end
      return im
    end)
    if not ok then mod.log:warn("Ultra Space: the backdrop %s could not be made: %s", path, tostring(img)) end
    return ok and img or nil
  end
  -- an Ultra Beast's world from its backdrop's pictures, a step a frame; nil when they cannot be
  -- had (it is painted then)
  local function backdropJob(G, world)
    local def = WW.WORLDS[world]
    local b = def.backdrop
    local skyImg = pictureOf(b.sky, false)
    if not skyImg then return nil end
    coroutine.yield()
    local groundImg = pictureOf(b.ground, true)
    if not groundImg then return nil end
    coroutine.yield()
    -- (the wallpaper and pads in the backdrop's haze)
    local look = { haze = b.haze or def.haze, shadow = def.shadow }
    local bg = G.newCanvas(256, 160, { dpiscale = 1 })
    local hiImg = composeWallpaper(G, look, skyImg, groundImg, bg)
    coroutine.yield()
    local e = sheetFrom(G, bg, function(G2, s) paintShadow(G2, look, s) end)
    bg:release()
    if not e then return nil end
    e.sky, e.ground, e.world, e.backdrop, e.wallpaper = skyImg, groundImg, world, true, hiImg
    return e
  end
  -- an Ultra Beast's world, painted a step a frame (its backdrop's pictures where it has them)
  local function paintedJob(G, world)
    local P = W.PAINT
    local def = WW.WORLDS[world]
    if def.backdrop then
      local e = backdropJob(G, world)
      if e then return e end
      mod.log:warn("Ultra Space: %s's backdrop failed; it is painted", world)
    end
    local skySh = newShader(G, def.skySrc, world .. " (sky)")
    if not skySh then return nil end
    coroutine.yield()
    local skyC = G.newCanvas(P.SKY_W, P.SKY_H, { dpiscale = 1 })
    paint(G, skyC, skySh, P.STRIPS)
    local skyImg = imageOf(skyC)
    skyC:release()
    if not skyImg then return nil end
    coroutine.yield()
    local gSh = newShader(G, def.groundSrc, world .. " (ground)")
    if not gSh then return nil end
    local gC = G.newCanvas(P.TILE, P.TILE, { dpiscale = 1 })
    paint(G, gC, gSh, P.TILE_STRIPS)
    local groundImg = imageOfMip(gC)
    gC:release()
    if not groundImg then return nil end
    coroutine.yield()
    local bg = G.newCanvas(256, 160, { dpiscale = 1 })
    local hiImg = composeWallpaper(G, def, skyImg, groundImg, bg)
    coroutine.yield()
    local e = sheetFrom(G, bg, function(G2, s) paintShadow(G2, def, s) end)
    bg:release()
    if not e then return nil end
    e.sky, e.ground, e.world, e.wallpaper = skyImg, groundImg, world, hiImg
    return e
  end

  -- (a painted world kept: the oldest past KEEP let go, and whoever registered it told)
  local function keep(id)
    for i = #keptOrder, 1, -1 do if keptOrder[i] == id then table.remove(keptOrder, i) end end
    keptOrder[#keptOrder + 1] = id
    while #keptOrder > W.PAINT.KEEP do
      local old = table.remove(keptOrder, 1)
      local e = sheets[old]
      sheets[old] = nil
      if e then
        for _, img in ipairs({ e.sky, e.ground, e.wallpaper or false }) do if img and img.release then pcall(img.release, img) end end
      end
      if W.onDrop then pcall(W.onDrop, "max_raids_ultra_" .. old) end
    end
  end

  -- one step of making the sheet of a hole's world (from an update: never in a draw): the sheet
  -- { image, bgImage, enemyPlat, playerPlat, postDexImage, entry, sky, ground?, w, h } once made, nil
  -- while it is being made, false when it could not be
  function W.prepStep(color, world)
    local id = idOf(color, world)
    if sheets[id] ~= nil then return sheets[id] end
    local G = love and love.graphics
    if not G then return false end
    local job = jobs[id]
    if not job then
      job = coroutine.create(function()
        if W.painted(id) then return paintedJob(G, id) end
        return colourJob(G, id)
      end)
      jobs[id] = job
    end
    local ok, res = coroutine.resume(job)
    if not ok then
      mod.log:warn("Ultra Space: the battle world (%s) could not be made: %s", id, tostring(res))
      res = nil
    elseif coroutine.status(job) ~= "dead" then
      return nil
    end
    jobs[id] = nil
    -- (a painted world that failed: the light's colour world in its place)
    if not res and W.painted(id) then
      mod.log:warn("Ultra Space: %s's world falls back to the %s light's", id, tostring(color))
      local okC, e = pcall(colourJob, G, W.LOOK[color] and color or "blue")
      res = okC and e or nil
      if res then res.fallback = true end
    end
    sheets[id] = res or false
    if res and W.painted(id) then keep(id) end
    return sheets[id]
  end
  -- the sheet made whole at once (what steps are left, now)
  function W.prep(color, world)
    for _ = 1, 64 do
      local e = W.prepStep(color, world)
      if e ~= nil then return e or nil end
    end
    return nil
  end

  -- the world of a hole as WoobleView's registerBattleWorld takes it (after W.prep); nil without
  -- its sky
  function W.worldSpec(color, world)
    local id = idOf(color, world)
    local e = sheets[id]
    if not (e and e.sky) then return nil end
    if e.ground and W.painted(id) then
      local def = WW.WORLDS[id]
      local b = e.backdrop and def.backdrop or def
      return { sky = e.sky, ground = e.ground, haze = b.haze or def.haze, light = b.light or def.light,
        wallpaper = e.wallpaper }
    end
    color = W.LOOK[color] and color or "blue"
    local L, li = W.LOOK[color], W.LIGHT[color]
    local wv = W.WV[color]
    if not wv then
      -- (its floor halfway to the far colour - soft, as the wallpaper's middle reads -, its light
      -- mostly white: WoobleView's tint lies over the floor's own colour)
      local g, f, k = L.floor, L.far, W.WV_GROUND
      wv = {
        ground = { g[1] + (f[1] - g[1]) * k, g[2] + (f[2] - g[2]) * k, g[3] + (f[3] - g[3]) * k },
        light = { 1 - (1 - li[1]) * W.WV_LIGHT, 1 - (1 - li[2]) * W.WV_LIGHT, 1 - (1 - li[3]) * W.WV_LIGHT },
      }
      W.WV[color] = wv
    end
    return { sky = e.sky, ground = wv.ground, haze = L.haze, light = wv.light, wallpaper = e.wallpaper }
  end

  -- WoobleView's floor: GROUND of the way from the near floor to the far; LIGHT of the light's colour
  W.WV_GROUND, W.WV_LIGHT = 0.5, 0.3
  W.WV = {}

  -- (drivers) the sheets made so far
  function W.sheets() return sheets end
  return W
end
