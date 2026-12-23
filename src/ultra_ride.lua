-- Ultra Space's warp ride, drawn (src/ultra_ride_sim.lua runs it): Solgaleo or Lunala seen from
-- behind and above, racing down a swirling blue-violet tunnel toward its dark heart, violet crystal
-- shards drifting past; gold rings of energy and electrified orbs (a blue bubble, a green core,
-- crackling) in 3D, the warp holes glowing ahead with dark rims (their rings by type: none, one
-- yellow to purple, yellow and green, two purple with energy swirling). Over the 3D, in 2D at projected points: the heart's glow, the rings' light and
-- sparkles, the holes with brackets marking them, the rider's gold aura, its ribbon trail and motes,
-- streaks of speed, a shockwave and rays at each ring (the chain's count rising off it), bolts and a
-- blue edge at an orb, the screen's edges darkened (blue at a shock, the hole's colour as it pulls),
-- the HUD on glass (src/ultra_ui.lua): the distance rolling, the speed's segments, the chain, the
-- wormholes the distance has opened, banners, the steering hint; and a white spiral of ribbons as
-- it dives into a hole. The 3D is src/render3d.lua's (prepared in the update, placed in the draw).
-- The wormhole's screen shows the chosen rider turning in 3D (Ride.previewStep / drawPreview).
--   Ride = makeRide(mod, { Render3d, makeUM, makeSim, U, UI, loadData, image, T, font, se })
--   Ride.warm()                 a step of the making (the riders, texture, meshes); true once all made
--   Ride.start(opts)            a run: { rider, den (colour), legendLeft, rng }
--   Ride.update(dt, sx, sy)     the run stepped and its 3D prepared (outside any draw)
--   Ride.draw(G, w, h)          the ride over the window
--   Ride.finished()             the run's end ({ color, world, tier, stars, ly, shiny, legend }) once
--                               its flash has gone white; nil before
--   Ride.previewStep(key, t)    the wormhole's screen: a step of the making, else the rider `key`
--                               posed and its picture prepared (outside any draw)
--   Ride.drawPreview(G, x, y, w, h) -> true once it has a picture to place
--   Ride.riderAt()              the rider's point on the screen at the last draw
--   Ride.run                    the run (the sim's)
local floor, min, max, abs, sqrt, sin, cos, pi, exp = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi, math.exp

return function(mod, deps)
  local U = deps.U
  local UI = deps.UI
  local Sim = deps.makeSim(U)
  local T = deps.T or setmetatable({}, { __call = function(_, s, ...) if select("#", ...) > 0 then return s:format(...) end return s end })
  local Ride = { Sim = Sim }

  -- the flash into a hole (seconds): white spiral arms out of it, the screen white by WHITE
  Ride.FLASH = { WHITE = 1.0, S = 1.25, ARMS = 8, SEG = 28 }
  -- the camera: its field of view, wider with the speed (FOV_K at MAX); the shake of an orb's hit
  Ride.CAM = { FOV = 60, FOV_K = 16, NEAR = 0.1, FAR = 420, SHAKE = 0.35, SHAKE_S = 0.45 }
  -- the tunnel: radius, length, its pieces round and along, the texture's repeats, its turning
  Ride.TUBE = { R = 12, LEN = 260, BACK = 30, ROUND = 40, ALONG = 30, U = 3, V_M = 36, SPIN = 0.05, TEX = 512 }
  -- the drifting crystal shards
  Ride.SHARDS = { N = 18, R_LO = 7.5, R_HI = 11.5 }
  -- how long the words at the start stay; the trail's points; the motes shed by the rider
  Ride.HINT_S = 3.5
  Ride.TRAIL_N = 14
  Ride.MOTES = { N = 48, RATE = 46, LIFE = 0.75 }
  -- the preview on the wormhole's screen: its view, the rider's largest side, its turning
  Ride.PREVIEW = { FOV = 30, DIST = 4.4, SIZE = 2.1, TURN = 0.45, SWING = 0.75, ANIM_K = 0.5,
    -- (each rider's view: the eye's height, the turn it is shown at, and where set its own size, eye
    -- distance, swing, animation and the height looked at; Lunala from the front and above, at rest
    -- with its wings open, swung little - turned far it is seen edge-on)
    solgaleo = { up = 0.6, yaw = 0.65 },
    lunala = { up = 2.6, yaw = 0, size = 3.2, dist = 4.4, swing = 0.35, anim = "idle", at = -0.3 } }

  -- ------- the camera (metres; looking down +Z, so the world's -X is the screen's right: the
  -- rider's place across, x right, is drawn at -x)

  local cam = { m = {}, CX = 0, CY = 0, F = 1, fov = Ride.CAM.FOV }
  local function lookAt(m, ex, ey, ez, lx, ly, lz)
    local zx, zy, zz = ex - lx, ey - ly, ez - lz
    local l = sqrt(zx * zx + zy * zy + zz * zz)
    zx, zy, zz = zx / l, zy / l, zz / l
    local xx, xy, xz = zz, 0, -zx
    l = sqrt(xx * xx + xz * xz)
    xx, xz = xx / l, xz / l
    local yx, yy, yz = zy * xz - zz * xy, zz * xx - zx * xz, zx * xy - zy * xx
    m[1], m[2], m[3], m[4] = xx, xy, xz, -(xx * ex + xy * ey + xz * ez)
    m[5], m[6], m[7], m[8] = yx, yy, yz, -(yx * ex + yy * ey + yz * ez)
    m[9], m[10], m[11], m[12] = zx, zy, zz, -(zx * ex + zy * ey + zz * ez)
  end
  local function setRect(w, h)
    cam.CX, cam.CY = w / 2, h / 2
    cam.F = (h / 2) / math.tan(cam.fov * pi / 360)
  end
  local function project(X, Y, Z)
    local m = cam.m
    local vx = m[1] * X + m[2] * Y + m[3] * Z + m[4]
    local vy = m[5] * X + m[6] * Y + m[7] * Z + m[8]
    local d = -(m[9] * X + m[10] * Y + m[11] * Z + m[12])
    if d < 0.2 then return nil, nil, d end
    return cam.CX + vx * cam.F / d, cam.CY - vy * cam.F / d, d
  end
  Ride.project = project
  local function viewMatrix(out)
    local m = cam.m
    for i = 1, 12 do out[i] = m[i] end
    out[13], out[14], out[15], out[16] = 0, 0, 0, 1
    return out
  end
  local function projectionMatrix(out, ex, ey, ew, eh)
    local n, f = Ride.CAM.NEAR, Ride.CAM.FAR
    local l, r = (ex - cam.CX) / cam.F * n, (ex + ew - cam.CX) / cam.F * n
    local t, b = (cam.CY - ey) / cam.F * n, (cam.CY - (ey + eh)) / cam.F * n
    out[1], out[2], out[3], out[4] = 2 * n / (r - l), 0, (r + l) / (r - l), 0
    out[5], out[6], out[7], out[8] = 0, 2 * n / (t - b), (t + b) / (t - b), 0
    out[9], out[10], out[11], out[12] = 0, 0, -(f + n) / (f - n), -2 * f * n / (f - n)
    out[13], out[14], out[15], out[16] = 0, 0, -1, 0
    return out
  end

  -- the riders lit from above and ahead (the tunnel's own light: no lighting on what glows)
  local FRAG = [[
    uniform float alphaCut;
    uniform vec2 uvShift;
    uniform float lit;
    uniform mat4 modelMatrix;
    varying vec3 vertexNormal;
    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
      vec4 c = Texel(tex, uv + uvShift) * color;
      if (c.a < alphaCut) discard;
      if (lit > 0.5) {
        vec3 n = normalize(mat3(modelMatrix) * vertexNormal);
        float l = 0.42 + 0.68 * max(dot(n, normalize(vec3(0.25, 0.85, -0.45))), 0.0);
        // (the tunnel's blue-violet glow on the sides, a gold rim from the bubble)
        c.rgb = c.rgb * l + vec3(0.12, 0.08, 0.28) * (1.0 - abs(n.y)) * 0.6;
      }
      return c;
    }
  ]]
  -- (the preview's: lit from the eye's side, as it faces the rider)
  local PREVIEW_FRAG = FRAG:gsub("vec3%(0%.25, 0%.85, %-0%.45%)", "vec3(0.35, 0.75, 0.6)")
  local skipHidden = function(piece) return piece.hidden end
  local R = nil
  local function renderer()
    if R then return R end
    R = deps.Render3d(mod, { name = "the warp ride", frag = FRAG,
      camera = { view = viewMatrix, projection = projectionMatrix },
      state = function() return nil, skipHidden end })
    return R
  end
  function Ride.available()
    if not deps.Render3d then return false end
    return renderer().available()
  end

  -- ------- the making (a step a call: Ride.warm)

  local made = { step = 0 }
  local scene = { clear = { 0.01, 0.0, 0.04, 1 }, pieces = {} }
  local g3d, UM, riders = nil, nil, {}
  local tubePiece, capPiece = nil, nil
  local rings, orbs, cores, shards = {}, {}, {}, {}
  local tubeUV = { 0, 0 }

  local function vtx(x, y, z, u, v, nx, ny, nz, r, g, b, a) return { x, y, z, u, v, nx, ny, nz, r, g, b, a or 1 } end

  -- the tunnel's face, made once by a shader: a deep blue-violet ground under long slanting streaks
  -- (broad glows of blue, violet and magenta, bright threads, each broken into lengths), clouds of
  -- light drifting through it, and stars; every wave a whole number of times across, so it tiles
  local TUBE_GLSL = [[
#define TAU 6.2831853
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float wv(vec2 p, vec2 k, float ph) { return 0.5 + 0.5 * sin(TAU * dot(p, k) + ph); }
float streak(vec2 q, vec2 k, float sharp, vec2 e, float ph) {
  float line = pow(wv(q, k, ph), sharp);
  float len = smoothstep(0.35, 0.95, wv(q, e, ph * 1.7 + 0.4));
  return line * len;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 p = tc;
  vec2 q = p + 0.012 * vec2(sin(TAU * (2.0 * p.y + p.x)), sin(TAU * (3.0 * p.x - p.y)));
  // clouds: a few waves at whole-number angles laid over one another
  float cl = wv(q, vec2(1.0, 1.0), 0.3) * wv(q, vec2(2.0, -1.0), 1.9) + 0.6 * wv(q, vec2(3.0, 2.0), 4.0) * wv(q, vec2(-1.0, 3.0), 2.2);
  vec3 col = vec3(0.03, 0.03, 0.11) + vec3(0.07, 0.04, 0.16) * cl;
  col += vec3(0.18, 0.3, 0.85) * streak(q, vec2(9.0, -5.0), 3.0, vec2(1.0, 2.0), 0.3) * 0.32;
  col += vec3(0.42, 0.2, 0.8) * streak(q, vec2(11.0, -6.0), 5.0, vec2(2.0, 4.0), 1.7) * 0.34;
  col += vec3(0.7, 0.2, 0.62) * streak(q, vec2(13.0, -7.0), 8.0, vec2(1.0, 2.0), 4.1) * 0.26;
  col += vec3(0.2, 0.35, 0.95) * streak(q, vec2(4.0, -2.0), 2.0, vec2(1.0, 2.0), 0.9) * 0.18;
  col += vec3(0.6, 0.7, 1.0) * streak(q, vec2(20.0, -11.0), 40.0, vec2(3.0, 6.0), 2.2) * 0.38;
  col += vec3(0.75, 0.7, 1.0) * streak(q, vec2(29.0, -16.0), 60.0, vec2(1.0, 2.0), 5.5) * 0.26;
  col += vec3(1.0, 0.55, 0.85) * streak(q, vec2(38.0, -21.0), 90.0, vec2(1.0, 2.0), 3.3) * 0.14;
  // stars: one in a few of the cells, a soft point
  vec2 g = p * 48.0;
  vec2 id = floor(g);
  vec2 f = fract(g) - 0.5;
  vec2 o = vec2(hash(id), hash(id + 2.3)) - 0.5;
  float d = length(f - o * 0.6);
  col += vec3(0.85, 0.88, 1.0) * smoothstep(0.12, 0.0, d) * step(0.78, hash(id + 9.1)) * (0.5 + 0.5 * hash(id + 4.4));
  return vec4(col, 1.0);
}
]]
  local function tubeTexture()
    local G = love.graphics
    local S = Ride.TUBE.TEX
    local c = G.newCanvas(S, S, { dpiscale = 1 })
    local okS, sh = pcall(G.newShader, TUBE_GLSL)
    local d = love.image.newImageData(1, 1)
    d:setPixel(0, 0, 1, 1, 1, 1)
    local texel = G.newImage(d)
    G.push("all")
    G.setCanvas(c)
    G.clear(0.05, 0.05, 0.17, 1)
    if okS then
      G.setShader(sh)
      G.setColor(1, 1, 1, 1)
      G.draw(texel, 0, 0, 0, S, S)
      G.setShader()
    else
      mod.log:warn("Ultra Space: the tunnel's shader failed (%s); a plain tunnel", tostring(sh))
    end
    G.pop()
    texel:release()
    if okS then sh:release() end
    c:setWrap("repeat", "repeat")
    c:setFilter("linear", "linear")
    return c
  end

  -- the tunnel: a long tube seen from inside, bright near and dark toward its far end, and a dark
  -- disc closing it (the heart the ride never reaches)
  local function tubeModel(tex)
    local B = Ride.TUBE
    local verts = {}
    local function ring(k)
      local z = -B.BACK + (B.LEN + B.BACK) * (k / B.ALONG) ^ 1.6
      local far = (z + B.BACK) / (B.LEN + B.BACK)
      local lit = 1.12 * (1 - far) ^ 1.6 + 0.05
      return z, z / B.V_M, lit
    end
    for k = 0, B.ALONG - 1 do
      local z0, v0, l0 = ring(k)
      local z1, v1, l1 = ring(k + 1)
      for j = 0, B.ROUND - 1 do
        local a0, a1 = j / B.ROUND * 2 * pi, (j + 1) / B.ROUND * 2 * pi
        local u0, u1 = j / B.ROUND * B.U, (j + 1) / B.ROUND * B.U
        local x0, y0, x1, y1 = cos(a0) * B.R, sin(a0) * B.R, cos(a1) * B.R, sin(a1) * B.R
        local p = vtx(x0, y0, z0, u0, v0, 0, 0, 0, l0 * 0.85, l0 * 0.9, l0, 1)
        local q = vtx(x1, y1, z0, u1, v0, 0, 0, 0, l0 * 0.85, l0 * 0.9, l0, 1)
        local r2 = vtx(x1, y1, z1, u1, v1, 0, 0, 0, l1 * 0.85, l1 * 0.9, l1, 1)
        local s2 = vtx(x0, y0, z1, u0, v1, 0, 0, 0, l1 * 0.85, l1 * 0.9, l1, 1)
        verts[#verts + 1] = p; verts[#verts + 1] = q; verts[#verts + 1] = r2
        verts[#verts + 1] = p; verts[#verts + 1] = r2; verts[#verts + 1] = s2
      end
    end
    return g3d.newModel(verts, tex)
  end
  local function capModel()
    local B = Ride.TUBE
    local verts = {}
    local z = B.LEN - 1
    for j = 0, B.ROUND - 1 do
      local a0, a1 = j / B.ROUND * 2 * pi, (j + 1) / B.ROUND * 2 * pi
      verts[#verts + 1] = vtx(0, 0, z, 0, 0, 0, 0, -1, 0, 0, 0, 1)
      verts[#verts + 1] = vtx(cos(a0) * B.R * 1.05, sin(a0) * B.R * 1.05, z, 0, 0, 0, 0, -1, 0.04, 0.03, 0.1, 1)
      verts[#verts + 1] = vtx(cos(a1) * B.R * 1.05, sin(a1) * B.R * 1.05, z, 0, 0, 0, 0, -1, 0.04, 0.03, 0.1, 1)
    end
    return g3d.newModel(verts)
  end
  -- a gold ring of energy (a torus in the XY plane, radius 1): deep gold outside, white-hot along
  -- its inner edge, lighter on its top
  local function ringModel()
    local verts = {}
    local NA, NB, rr = 36, 10, 0.1
    local function p(i, j)
      local a, b = i / NA * 2 * pi, j / NB * 2 * pi
      local cx, cy = cos(a), sin(a)
      local nx, ny, nz = cx * cos(b), cy * cos(b), sin(b)
      local inner = max(0, -cos(b)) ^ 1.5
      local top = 0.85 + 0.15 * cy
      return vtx(cx + nx * rr, cy + ny * rr, nz * rr, 0, 0, nx, ny, nz,
        min(1, (0.95 + 0.05 * inner) * top + 0.1), (0.66 + 0.34 * inner) * top, (0.18 + 0.72 * inner) * top, 1)
    end
    for i = 0, NA - 1 do
      for j = 0, NB - 1 do
        local a, b, c, d = p(i, j), p(i + 1, j), p(i + 1, j + 1), p(i, j + 1)
        verts[#verts + 1] = a; verts[#verts + 1] = b; verts[#verts + 1] = c
        verts[#verts + 1] = a; verts[#verts + 1] = c; verts[#verts + 1] = d
      end
    end
    return g3d.newModel(verts)
  end
  -- a ball (radius 1) in one colour, its edge darker or lighter
  local function ballModel(r, g, b, a, rim)
    local verts = {}
    local NA, NB = 22, 12
    local function p(i, j)
      local th, ph = i / NA * 2 * pi, j / NB * pi
      local x, y, z = sin(ph) * cos(th), cos(ph), sin(ph) * sin(th)
      local e = 1 - abs(z) * 0.3
      return vtx(x, y, z, 0, 0, x, y, z, r * (1 + rim * (1 - e)), g * (1 + rim * (1 - e)), b * (1 + rim * (1 - e)), a)
    end
    for i = 0, NA - 1 do
      for j = 0, NB - 1 do
        local q1, q2, q3, q4 = p(i, j), p(i + 1, j), p(i + 1, j + 1), p(i, j + 1)
        verts[#verts + 1] = q1; verts[#verts + 1] = q2; verts[#verts + 1] = q3
        verts[#verts + 1] = q1; verts[#verts + 1] = q3; verts[#verts + 1] = q4
      end
    end
    return g3d.newModel(verts)
  end
  -- a crystal shard: a long six-sided point both ways, violet, its faces in two tones, lit
  local function shardModel()
    local verts = {}
    local N = 6
    for j = 0, N - 1 do
      local a0, a1 = j / N * 2 * pi, (j + 1) / N * 2 * pi
      local x0, z0, x1, z1 = cos(a0) * 0.35, sin(a0) * 0.35, cos(a1) * 0.35, sin(a1) * 0.35
      local nx, nz = cos((a0 + a1) / 2), sin((a0 + a1) / 2)
      local lo, hi = 0.45 + 0.12 * (j % 2), 0.72 + 0.18 * (j % 2)
      verts[#verts + 1] = vtx(0, 1.4, 0, 0, 0, nx, 0.4, nz, hi * 0.85, hi * 0.6, hi, 1)
      verts[#verts + 1] = vtx(x0, 0, z0, 0, 0, nx, 0.4, nz, lo * 0.7, lo * 0.45, lo, 1)
      verts[#verts + 1] = vtx(x1, 0, z1, 0, 0, nx, 0.4, nz, lo * 0.7, lo * 0.45, lo, 1)
      verts[#verts + 1] = vtx(0, -0.8, 0, 0, 0, nx, -0.4, nz, lo * 0.4, lo * 0.3, lo * 0.7, 1)
      verts[#verts + 1] = vtx(x1, 0, z1, 0, 0, nx, -0.4, nz, lo * 0.7, lo * 0.45, lo, 1)
      verts[#verts + 1] = vtx(x0, 0, z0, 0, 0, nx, -0.4, nz, lo * 0.7, lo * 0.45, lo, 1)
    end
    return g3d.newModel(verts)
  end
  -- a piece drawing a shared mesh through its own matrix
  local function share(model, pass, lit)
    local m = { mesh = model.mesh, matrix = {} }
    for k = 1, 16 do m.matrix[k] = model.matrix[k] end
    return { model = m, pass = pass, lit = lit, hidden = true }
  end

  -- (the riders first: the wormhole's screen shows the chosen one while the rest is made)
  local preview = { clear = { 0, 0, 0, 0 }, pieces = {}, ready = false }
  function Ride.warm()
    if made.done then return true end
    if not (love and love.graphics) or not Ride.available() then made.done, made.failed = true, true; return true end
    local ok, err = pcall(function()
      local s = made.step
      if s == 0 or s == 1 then
        g3d = g3d or renderer().g3d()
        -- (the riders' models: data/ultra_models.lua read now, not at the mod's load)
        if not UM then
          UM = deps.makeUM({ data = deps.loadData("data/ultra_models.lua"), newModel = g3d.newModel, image = deps.image })
        end
        local key = U.RIDERS[s + 1]
        local inst = UM.new(key)
        riders[key] = inst
        for _, p in ipairs(inst.pieces) do
          p.lit, p.hidden = true, true
          scene.pieces[#scene.pieces + 1] = p
          preview.pieces[#preview.pieces + 1] = p
        end
      elseif s == 2 then
        made.tex = tubeTexture()
      elseif s == 3 then
        tubePiece = { model = tubeModel(made.tex), pass = 1, uv = tubeUV }
        capPiece = { model = capModel(), pass = 1 }
        local P = scene.pieces
        -- (the tunnel first of all: pass 1 is drawn in list order)
        table.insert(P, 1, capPiece)
        table.insert(P, 1, tubePiece)
      elseif s == 4 then
        local ring, shard = ringModel(), shardModel()
        for i = 1, 12 do rings[i] = share(ring, 2, false); scene.pieces[#scene.pieces + 1] = rings[i] end
        for i = 1, Ride.SHARDS.N do
          shards[i] = share(shard, 2, true)
          shards[i].hidden = false
          scene.pieces[#scene.pieces + 1] = shards[i]
        end
        local core, shell = ballModel(0.35, 1, 0.45, 1, 0.4), ballModel(0.3, 0.55, 1, 0.4, 0.9)
        for i = 1, 10 do cores[i] = share(core, 2, false); scene.pieces[#scene.pieces + 1] = cores[i] end
        for i = 1, 10 do orbs[i] = share(shell, 3, false) end
      else
        -- (the see-through orbs last: drawn over what is behind them)
        for i = 1, #orbs do scene.pieces[#scene.pieces + 1] = orbs[i] end
        -- (the HUD's fonts at the window's size, made now rather than in the ride)
        if UI then
          local u = love.graphics.getHeight() / 360
          for _, px in ipairs({ 9, 10, 11, 16, 24, 25 }) do UI.font(px * u, true); UI.font(px * u, false) end
          UI.font(love.graphics.getHeight() * 0.045, true)
        end
        made.done = true
      end
    end)
    if not ok then
      mod.log:warn("Ultra Space: the warp ride did not build (%s); drawn flat", tostring(err))
      made.done, made.failed = true, true
      return true
    end
    made.step = made.step + 1
    return made.done == true
  end
  function Ride.warmAll() while not Ride.warm() do end end
  function Ride.ridersMade() return riders[U.RIDERS[#U.RIDERS]] ~= nil end

  -- ------- the preview on the wormhole's screen: its own renderer and camera, the rider turning

  local pv = { view = {}, fov = Ride.PREVIEW.FOV }
  local P3 = nil
  local function previewRenderer()
    if P3 then return P3 end
    P3 = deps.Render3d(mod, { name = "the rider's preview", frag = PREVIEW_FRAG,
      camera = {
        view = function(out)
          for i = 1, 12 do out[i] = pv.view[i] end
          out[13], out[14], out[15], out[16] = 0, 0, 0, 1
          return out
        end,
        projection = function(out, ex, ey, ew, eh)
          local n, f = 0.1, 60
          local fy = 1 / math.tan(pv.fov * pi / 360)
          local asp = ew / max(1, eh)
          out[1], out[2], out[3], out[4] = fy / asp, 0, 0, 0
          out[5], out[6], out[7], out[8] = 0, fy, 0, 0
          out[9], out[10], out[11], out[12] = 0, 0, -(f + n) / (f - n), -2 * f * n / (f - n)
          out[13], out[14], out[15], out[16] = 0, 0, -1, 0
          return out
        end },
      state = function() return nil, skipHidden end })
    return P3
  end
  local pvPlace = {}
  function Ride.previewStep(key, t)
    if not Ride.ridersMade() then
      if not made.failed then Ride.warm() end
      return
    end
    local inst = riders[key]
    if not inst then return end
    for k, other in pairs(riders) do
      for _, p in ipairs(other.pieces) do p.hidden = k ~= key end
    end
    local PV = Ride.PREVIEW
    local RD = U.RIDER[key] or U.RIDER.solgaleo
    local b = inst.rest
    local view = PV[key] or PV.solgaleo
    local k = (view.size or PV.SIZE) / max(b[4] - b[1], b[5] - b[2], b[6] - b[3])
    local yaw = view.yaw + sin(t * PV.TURN) * (view.swing or PV.SWING)
    UM.place(pvPlace, 0, 0, 0, yaw, k)
    -- (its middle on the origin)
    local cx, cy, cz = (b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2
    pvPlace[4] = pvPlace[4] - (pvPlace[1] * cx + pvPlace[2] * cy + pvPlace[3] * cz)
    pvPlace[8] = pvPlace[8] - (pvPlace[5] * cx + pvPlace[6] * cy + pvPlace[7] * cz)
    pvPlace[12] = pvPlace[12] - (pvPlace[9] * cx + pvPlace[10] * cy + pvPlace[11] * cz)
    inst:pose(view.anim or RD.anim, t * PV.ANIM_K * U.ANIM_K, pvPlace)
    lookAt(pv.view, 0, view.up, view.dist or PV.DIST, 0, view.at or -0.05, 0)
    previewRenderer().prepare(preview, nil)
    preview.ready = true
  end
  function Ride.drawPreview(G, x, y, w, h)
    if not preview.ready or made.failed then return false end
    return previewRenderer().draw(G, preview, x, y, w, h) == true
  end

  -- ------- a run

  local fx = { bursts = {}, nb = 0, shock = 0, flashT = nil, pullT = nil, t = 0, hits = 0, ly = 0,
    chainT = -9, chainShown = 0, chainA = 0, mile = 0, mileT = -9, mileStr = nil, legend = false,
    open = { false, false, false, false }, openT = { -9, -9, -9, -9 }, ringT = -9, orbT = -9 }
  local trail = {}
  for i = 1, Ride.TRAIL_N do trail[i] = { x = 0, y = 0 } end
  local trailT = 0
  local rider = nil
  local placeCamera
  -- (the motes: a pool, each its place, its age; -1 free)
  local MN = Ride.MOTES.N
  local moteX, moteY, moteZ, moteAge, moteK = {}, {}, {}, {}, {}
  for i = 1, MN do moteX[i], moteY[i], moteZ[i], moteAge[i], moteK[i] = 0, 0, 0, -1, 1 end
  local moteNext, moteDue = 1, 0

  -- the wormholes the distance has opened: type k once its weight there is more than none
  local function tierOpen(ly, k)
    local row = U.TIERS.WEIGHTS[1]
    for _, w in ipairs(U.TIERS.WEIGHTS) do if ly >= w.from then row = w end end
    return (row.w[k] or 0) > 0
  end

  function Ride.start(opts)
    opts = opts or {}
    Ride.run = Sim.new{ rng = opts.rng, den = opts.den, legendLeft = opts.legendLeft }
    Ride.rider = opts.rider or U.RIDERS[1]
    rider = riders[Ride.rider]
    for key, inst in pairs(riders) do
      for _, p in ipairs(inst.pieces) do p.hidden = key ~= Ride.rider end
    end
    fx.nb, fx.shock, fx.flashT, fx.pullT, fx.t, fx.hits, fx.ly = 0, 0, nil, nil, 0, 0, 0
    fx.chainT, fx.chainShown, fx.chainA, fx.mile, fx.mileT, fx.mileStr = -9, 0, 0, 0, -9, nil
    fx.ringT, fx.orbT = -9, -9
    for i = 1, #fx.bursts do fx.bursts[i].t0 = -9 end
    for k = 1, 4 do fx.open[k], fx.openT[k] = tierOpen(0, k), -9 end
    for i = 1, Ride.TRAIL_N do trail[i].x, trail[i].y = 0, 0 end
    for i = 1, MN do moteAge[i] = -1 end
    -- the shards strewn along the tunnel
    local S = Ride.SHARDS
    for i, p in ipairs(shards) do
      p.a = (i * 2.39996) % (2 * pi)
      p.rad = S.R_LO + (S.R_HI - S.R_LO) * ((i * 0.618) % 1)
      p.z = (i / #shards) * Ride.TUBE.LEN * 0.8
      p.spin, p.k = (i % 3 - 1) * 0.6 + 0.3, 0.6 + 0.9 * ((i * 0.37) % 1)
    end
    placeCamera(Ride.run)
    if deps.se then deps.se("SE_M_FLY") end
    return Ride.run
  end

  -- what the sim said this step: sounds and the looks
  local function burstAt(kind, th, chain)
    local n = fx.nb + 1
    if n > 12 then n = 1 end
    fx.nb = n
    local b = fx.bursts[n]
    if not b then b = {}; fx.bursts[n] = b end
    b.kind, b.t0, b.x, b.y, b.z, b.r, b.chain = kind, fx.t, th.x, th.y, max(0, th.z), th.r, chain or 0
    if kind == "ring" then fx.ringBurst = b end
  end
  -- the ride's sounds (the raid keeps them ahead from the wormhole's screen: one played before it
  -- is kept is baked again by the game's player, ~130 KB of samples each time)
  Ride.SOUNDS = { "SE_M_FLY", "SE_SHINY", "SE_M_THUNDERBOLT2", "SE_M_TELEPORT", "SE_WARP_IN" }

  local function events(run)
    for i = 1, run.nEvents do
      local e = run.events[i]
      local k = e.kind
      if k == "ring" then
        burstAt("ring", e.thing, run.chain)
        fx.ringT = fx.t
        if run.chain ~= fx.chainShown then fx.chainT = fx.t end
        if deps.se then deps.se("SE_SHINY") end
      elseif k == "orb" then
        burstAt("orb", e.thing, 0)
        fx.shock, fx.orbT = Ride.CAM.SHAKE_S, fx.t
        if deps.se then deps.se("SE_M_THUNDERBOLT2") end
      elseif k == "pull" then
        fx.pullT = fx.t
        if deps.se then deps.se("SE_M_TELEPORT") end
      elseif k == "enter" then
        fx.flashT = fx.t
        fx.hole = e.thing
        if deps.se then deps.se("SE_WARP_IN") end
      end
    end
    if run.chain ~= fx.chainShown then fx.chainShown = run.chain end
  end

  -- a matrix: scale k, turned by roll about Z and pitch about X, at x, y, z
  local function placeRide(out, x, y, z, roll, pitch, k)
    local cr, sr, cp, sp = cos(roll), sin(roll), cos(pitch), sin(pitch)
    -- R = Rz(roll) * Rx(pitch)
    out[1], out[2], out[3], out[4] = cr * k, -sr * cp * k, sr * sp * k, x
    out[5], out[6], out[7], out[8] = sr * k, cr * cp * k, -cr * sp * k, y
    out[9], out[10], out[11], out[12] = 0, sp * k, cp * k, z
    out[13], out[14], out[15], out[16] = 0, 0, 0, 1
    return out
  end
  local riderPlace = {}
  local function setMat(m, x, y, z, k, spin)
    local c, s = cos(spin or 0) * k, sin(spin or 0) * k
    m[1], m[2], m[3], m[4] = c, -s, 0, x
    m[5], m[6], m[7], m[8] = s, c, 0, y
    m[9], m[10], m[11], m[12] = 0, 0, k, z
    m[13], m[14], m[15], m[16] = 0, 0, 0, 1
  end
  local function setShard(m, x, y, z, k, a, b)
    local ca, sa, cb, sb = cos(a), sin(a), cos(b), sin(b)
    m[1], m[2], m[3], m[4] = ca * k, -sa * cb * k, sa * sb * k, x
    m[5], m[6], m[7], m[8] = sa * k, ca * cb * k, -ca * sb * k, y
    m[9], m[10], m[11], m[12] = 0, sb * k, cb * k, z
    m[13], m[14], m[15], m[16] = 0, 0, 0, 1
  end

  -- the rider's middle in the world, and the camera behind and above it
  local riderW = { x = 0, y = 0, z = 0 }
  function placeCamera(run)
    local RD = U.RIDER[Ride.rider] or U.RIDER.solgaleo
    local X, Y = -run.x, run.y
    riderW.x, riderW.y, riderW.z = X, Y, 0
    local sh = 0
    if fx.shock > 0 then sh = Ride.CAM.SHAKE * fx.shock / Ride.CAM.SHAKE_S end
    local jx, jy = sh * sin(fx.t * 61), sh * cos(fx.t * 53)
    cam.fov = Ride.CAM.FOV + Ride.CAM.FOV_K * min(1, run.speed / U.SPEED.MAX)
    lookAt(cam.m, X * 0.6 + jx, Y * 0.6 + RD.up + jy, -RD.back, X * 0.75, Y * 0.75 + RD.up * (RD.look or 0.35), 30)
  end

  local function setup(tg) setRect(tg.ew, tg.eh) end

  -- the motes: shed from round the rider, left behind as it flies on
  local function stepMotes(run, dt)
    local M = Ride.MOTES
    local sp = min(1, run.speed / U.SPEED.MAX)
    local RD = U.RIDER[Ride.rider] or U.RIDER.solgaleo
    moteDue = moteDue + dt * M.RATE * (0.35 + 0.65 * sp)
    while moteDue >= 1 do
      moteDue = moteDue - 1
      local i = moteNext
      moteNext = moteNext % MN + 1
      local a = run.rng() * 2 * pi
      local rr = RD.size * (0.25 + 0.3 * run.rng())
      moteX[i], moteY[i], moteZ[i] = riderW.x + cos(a) * rr, riderW.y + sin(a) * rr * 0.8, (run.rng() - 0.5) * RD.size * 0.6
      moteAge[i], moteK[i] = 0, 0.6 + 0.8 * run.rng()
    end
    local back = (run.speed * 0.42 + 3) * dt
    for i = 1, MN do
      if moteAge[i] >= 0 then
        moteAge[i] = moteAge[i] + dt
        if moteAge[i] > M.LIFE then moteAge[i] = -1 else moteZ[i] = moteZ[i] - back * moteK[i] end
      end
    end
  end

  function Ride.update(dt, sx, sy)
    local run = Ride.run
    if not run then return end
    fx.t = fx.t + dt
    fx.shock = max(0, fx.shock - dt)
    Sim.step(run, dt, sx, sy)
    events(run)
    -- the HUD's numbers: the distance rolling up to the run's, the chain's badge in and out, the
    -- thousands passed, the wormholes the distance opens
    fx.ly = fx.ly + (run.ly - fx.ly) * min(1, dt * 9)
    fx.chainA = fx.chainA + ((run.chain >= 2 and 1 or 0) - fx.chainA) * min(1, dt * 10)
    local mile = floor(run.ly / 1000)
    if mile > fx.mile then
      fx.mile, fx.mileT = mile, fx.t
      fx.mileStr = UI and T("%s light-years!", UI.num(mile * 1000)) or nil
    end
    for k = 1, 4 do
      if not fx.open[k] and tierOpen(run.ly, k) then fx.open[k], fx.openT[k] = true, fx.t end
    end
    -- the trail: the rider's places, a few a second
    trailT = trailT + dt
    if trailT >= 0.03 then
      trailT = 0
      for i = Ride.TRAIL_N, 2, -1 do trail[i].x, trail[i].y = trail[i - 1].x, trail[i - 1].y end
      trail[1].x, trail[1].y = run.x, run.y
    end
    stepMotes(run, dt)
    if made.failed or not made.done then return end
    -- the tunnel turns and runs past
    tubeUV[1] = (tubeUV[1] + Ride.TUBE.SPIN * dt * (0.6 + run.speed / U.SPEED.START * 0.4)) % 1
    tubeUV[2] = (run.m / Ride.TUBE.V_M) % 1
    -- the rider, banking with its steering
    if rider then
      local RD = U.RIDER[Ride.rider]
      local b = rider.rest
      local k = RD.size / max(b[4] - b[1], b[5] - b[2], b[6] - b[3])
      local roll, pitch = run.vx * 0.06, -run.vy * 0.045
      placeRide(riderPlace, -run.x, run.y, 0, roll, pitch, k)
      -- (its middle on the rider's place: the rest box's centre moved there)
      local cx, cy, cz = (b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2
      local m = riderPlace
      m[4] = m[4] - (m[1] * cx + m[2] * cy + m[3] * cz)
      m[8] = m[8] - (m[5] * cx + m[6] * cy + m[7] * cz)
      m[12] = m[12] - (m[9] * cx + m[10] * cy + m[11] * cz)
      rider:pose(RD.anim, fx.t * U.ANIM_K * (0.6 + 0.6 * run.speed / U.SPEED.START), m)
    end
    -- the rings and orbs ahead on their pieces
    local nr, no = 0, 0
    for _, th in ipairs(run.things) do
      if th.live and not th.taken then
        if th.kind == "ring" and nr < #rings then
          nr = nr + 1
          local p = rings[nr]
          p.hidden = false
          setMat(p.model.matrix, -th.x, th.y, th.z, th.r, fx.t * 1.5 + nr)
        elseif th.kind == "orb" and no < #orbs then
          no = no + 1
          local p, c = orbs[no], cores[no]
          p.hidden, c.hidden = false, false
          local pulse = 1 + 0.06 * sin(fx.t * 9 + no)
          setMat(p.model.matrix, -th.x, th.y, th.z, th.r * pulse, fx.t)
          setMat(c.model.matrix, -th.x, th.y, th.z, th.r * 0.36, -fx.t * 2)
        end
      end
    end
    for i = nr + 1, #rings do rings[i].hidden = true end
    for i = no + 1, #orbs do orbs[i].hidden, cores[i].hidden = true, true end
    -- the shards drift past and round
    local move = run.speed * dt
    for i, p in ipairs(shards) do
      p.z = p.z - move
      if p.z < -Ride.TUBE.BACK + 4 then p.z = p.z + Ride.TUBE.LEN * 0.85 end
      local a = p.a + fx.t * 0.08
      setShard(p.model.matrix, cos(a) * p.rad, sin(a) * p.rad, p.z, p.k, fx.t * p.spin + i, a + pi / 2)
    end
    placeCamera(run)
    renderer().prepare(scene, setup)
  end

  -- ------- the 2D over the 3D

  local pts = {}
  local function hash(i, k) local x = sin(i * 127.1 + k * 311.7) * 43758.5453; return x - floor(x) end
  -- a jagged bolt from (x0, y0) to (x1, y1), its kinks by seed
  local function bolt(G, x0, y0, x1, y1, seed, jag)
    local n = 6
    for k = 0, n do
      local u = k / n
      local off = (k == 0 or k == n) and 0 or (hash(seed, k) - 0.5) * jag
      local nx, ny = -(y1 - y0), x1 - x0
      local l = sqrt(nx * nx + ny * ny)
      if l > 0 then nx, ny = nx / l, ny / l end
      pts[k * 2 + 1], pts[k * 2 + 2] = x0 + (x1 - x0) * u + nx * off, y0 + (y1 - y0) * u + ny * off
    end
    for k = 2 * n + 3, #pts do pts[k] = nil end
    G.line(pts)
  end
  -- (a bolt drawn twice: a wide soft one under a thin bright core)
  local function glowBolt(G, x0, y0, x1, y1, seed, jag, wd, r, g, b, a)
    G.setLineWidth(wd * 3)
    G.setColor(r * 0.6, g * 0.6, b, a * 0.35)
    bolt(G, x0, y0, x1, y1, seed, jag)
    G.setLineWidth(wd)
    G.setColor(0.9 + 0.1 * r, 0.95, 1, a)
    bolt(G, x0, y0, x1, y1, seed, jag)
  end

  local HOLE_RGB = UI.LIGHT
  Ride.HOLE_RGB = HOLE_RGB

  -- the tunnel's heart: a dark eye at the far end, a violet ring of light round it turning
  local function heart(G, run, t)
    local x, y, d = project(0, 0, Ride.TUBE.LEN * 0.92)
    if not x then return end
    local rad = Ride.TUBE.R * 0.55 * cam.F / d
    G.setBlendMode("add")
    UI.glow(G, x, y, rad * 3.2, 0.35, 0.2, 0.7, 0.22)
    UI.ring(G, x, y, rad * 1.2, 0.55, 0.35, 1, 0.3, rad * 1.2, 0, rad * 0.5)
    for k = 0, 2 do
      local a0 = t * 0.6 + k * 2 * pi / 3
      G.setLineWidth(max(1, rad * 0.12))
      G.setColor(0.7, 0.5, 1, 0.18)
      G.arc("line", "open", x, y, rad * (1.5 + 0.1 * k), a0, a0 + 1.5, 16)
    end
    G.setBlendMode("alpha")
    G.setColor(0.01, 0, 0.03, 0.85)
    G.circle("fill", x, y, rad * 0.8, 32)
  end

  -- a ring's light ahead: a halo of gold, sparkles running round it, brighter as it nears
  local function ringLight(G, th, i, t)
    local x, y, d = project(-th.x, th.y, th.z)
    if not x then return end
    local rad = th.r * cam.F / d
    if rad < 2 then return end
    local near = 1 - min(1, max(0, (th.z - 20) / 140))
    G.setBlendMode("add")
    UI.glow(G, x, y, rad * 1.5, 1, 0.72, 0.25, 0.1 + 0.12 * near)
    UI.ring(G, x, y, rad, 1, 0.82, 0.4, 0.25 + 0.35 * near, nil, 0, max(2, rad * 0.22))
    for k = 0, 3 do
      local a = t * 2.2 + k * pi / 2 + i
      UI.sparkle(G, x + cos(a) * rad, y + sin(a) * rad, max(2, rad * 0.16) * (0.7 + 0.3 * sin(t * 9 + k)), 1, 0.95, 0.75, 0.8 * near, t * 3 + k)
    end
    G.setBlendMode("alpha")
  end

  -- a warp hole: its light round it, its type's rings (UI.holeRings), a dark rim, its colour
  -- inside with arms turning and a white heart; brackets mark it once near, pulsing as it pulls
  local function bracket(G, x, y, s, len, r, g, b, a)
    G.setColor(r, g, b, a)
    G.line(x - s, y - s + len, x - s, y - s, x - s + len, y - s)
    G.line(x + s - len, y - s, x + s, y - s, x + s, y - s + len)
    G.line(x - s, y + s - len, x - s, y + s, x - s + len, y + s)
    G.line(x + s - len, y + s, x + s, y + s, x + s, y + s - len)
  end
  local function drawHole(G, th, t, run, h)
    local x, y, d = project(-th.x, th.y, th.z)
    if not x then return end
    local rad = th.r * cam.F / d
    if rad < 0.5 then return end
    local c = HOLE_RGB[th.color] or HOLE_RGB.white
    local tier = th.tier or 1
    G.setBlendMode("add")
    UI.glow(G, x, y, rad * 3.2, c[1], c[2], c[3], 0.32)
    UI.glow(G, x, y, rad * 1.7, c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, 0.3)
    UI.holeRings(G, tier, x, y, rad * (1 + 0.02 * sin(t * 4)), 1, t, max(1.5, rad * 0.13))
    G.setBlendMode("alpha")
    G.setColor(0.03, 0.02, 0.08, 0.6)
    G.circle("fill", x, y, rad * 1.2, 40)
    G.setColor(0.03, 0.02, 0.08, 0.95)
    G.circle("fill", x, y, rad * 1.1, 40)
    G.setColor(c[1] * 0.6, c[2] * 0.6, c[3] * 0.6, 1)
    G.circle("fill", x, y, rad, 40)
    G.setBlendMode("add")
    UI.glow(G, x, y, rad, c[1], c[2], c[3], 0.8)
    G.setLineWidth(max(1, rad * 0.14))
    for k = 0, 2 do
      local a0 = t * 2.4 + k * 2 * pi / 3
      G.setColor(c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6, 0.5)
      G.arc("line", "open", x, y, rad * 0.64, a0, a0 + 1.5, 14)
    end
    UI.glow(G, x, y, rad * 0.78, 1, 1, 1, 0.95)
    G.setBlendMode("alpha")
    -- (the brackets: once near enough to read, held to a few pixels at least)
    local pulling = run.pull == th
    if (th.z < 170 and rad > 3) or pulling then
      local s = max(rad * 2.1, h * 0.03) * (pulling and (1 + 0.08 * sin(t * 12)) or 1)
      local a = min(1, (170 - th.z) / 50) * 0.75
      if pulling then a = 0.95 end
      -- (put away once the hole fills the view)
      a = a * (1 - UI.smooth((rad - h * 0.07) / (h * 0.08)))
      G.setLineWidth(max(1.5, h * 0.0035))
      bracket(G, x, y, s, s * 0.35, c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, a)
    end
  end

  local function drawOrbSparks(G, th, i, t)
    local x, y, d = project(-th.x, th.y, th.z)
    if not x then return end
    local rad = th.r * cam.F / d
    if rad < 1 then return end
    G.setBlendMode("add")
    UI.glow(G, x, y, rad * 1.9, 0.25, 0.5, 1, 0.3)
    UI.glow(G, x, y, rad * 0.6, 0.35, 1, 0.5, 0.35)
    UI.ring(G, x, y, rad * 1.02, 0.5, 0.8, 1, 0.35, nil, 0, max(1, rad * 0.12))
    local jump = floor(t * 14)
    for k = 1, 4 do
      local a = hash(i * 7 + k, jump) * 2 * pi
      local len = rad * (1.05 + 0.5 * hash(i * 3 + k, jump + 1))
      glowBolt(G, x + cos(a) * rad * 0.3, y + sin(a) * rad * 0.3, x + cos(a) * len, y + sin(a) * len, i * 13 + k + jump, rad * 0.35,
        max(1, rad * 0.04), 0.5, 0.85, 1, 0.85)
    end
    G.setBlendMode("alpha")
  end

  -- the bursts: at a ring a gold flash, a shockwave, rays and sparkles flying, the chain's count
  -- rising off it; at an orb blue bolts round the point it struck and a blue shockwave
  local chainStr = {}
  local function drawBursts(G, h, t)
    G.setBlendMode("add")
    for i = 1, #fx.bursts do
      local b = fx.bursts[i]
      local age = t - b.t0
      local u = age / 0.55
      if u >= 0 and u < 1 then
        local x, y, d = project(-b.x, b.y, b.z)
        if x then
          -- (held to the ring's size round the rider: it passes the camera's near side)
          local rad = min(b.r * cam.F / d, h * 0.22)
          local e = UI.outCubic(u)
          if b.kind == "ring" then
            UI.glow(G, x, y, rad * (1 + 0.9 * e), 1, 0.82, 0.35, 0.5 * (1 - u))
            UI.ring(G, x, y, rad * (1 + 1.4 * e), 1, 0.9, 0.55, 0.7 * (1 - u), nil, 0, max(2, rad * 0.18 * (1 - u)))
            for k = 0, 13 do
              local a = k / 14 * 2 * pi + 0.3 + i
              local r0 = rad * (0.9 + 0.6 * e)
              UI.streak(G, x + cos(a) * r0, y + sin(a) * r0, a, rad * (0.5 + 0.6 * (1 - u)), max(1.5, rad * 0.05), 1, 0.88, 0.5, 0.75 * (1 - u))
            end
            for k = 1, 6 do
              local a = hash(k, i) * 2 * pi
              local rr = rad * (1 + 1.6 * e * (0.6 + 0.4 * hash(k, i + 3)))
              UI.sparkle(G, x + cos(a) * rr, y + sin(a) * rr, rad * 0.14 * (1 - u), 1, 0.95, 0.8, 1 - u, t * 4 + k)
            end
          else
            UI.ring(G, x, y, rad * (0.6 + 1.6 * e), 0.4, 0.75, 1, 0.7 * (1 - u), nil, 0, max(2, rad * 0.2 * (1 - u)))
            for k = 1, 6 do
              local a = hash(k, i) * 2 * pi
              glowBolt(G, x, y, x + cos(a) * rad * 2.2, y + sin(a) * rad * 2.2, k * 5 + floor(t * 20), rad * 0.6, max(1, rad * 0.06), 0.4, 0.8, 1, 0.9 * (1 - u))
            end
            UI.glow(G, x, y, rad * 2, 0.3, 0.6, 1, 0.5 * (1 - u))
          end
        end
        -- (the chain's count off the last ring, rising and fading at the rider: one at a time)
        if b == fx.ringBurst and b.chain >= 2 and age < 0.9 then
          G.setBlendMode("alpha")
          local s = chainStr[b.chain]
          if not s then s = T("x%d", b.chain); chainStr[b.chain] = s end
          -- (one size of font, scaled: a font a size would be made at every frame of the pop)
          local k = 0.8 + 0.4 * UI.outBack(min(1, age / 0.25))
          local rx, ry = Ride.riderAt()
          G.push()
          G.translate(rx, ry - h * 0.12 - age * h * 0.08)
          G.scale(k, k)
          UI.text(G, s, -200, 0, h * 0.045, true, 1, 0.88, 0.4, min(1, (0.9 - age) / 0.3), "center", 400)
          G.pop()
          G.setBlendMode("add")
        end
      end
    end
    G.setBlendMode("alpha")
  end

  -- the rider: its gold aura (a glow, a rim, two arcs of energy turning, sparkles with a chain),
  -- its ribbon of a trail, the motes it sheds; blue bolts over it while stunned
  local riderSX, riderSY = 0, 0
  function Ride.riderAt() return riderSX, riderSY end
  local trailMesh = nil
  local function ribbon()
    if trailMesh then return trailMesh end
    local v = {}
    for i = 0, Ride.TRAIL_N do
      v[#v + 1] = { 0, 0, 0, 0, 1, 1, 1, 0 }
      v[#v + 1] = { 0, 0, 1, 0, 1, 1, 1, 0 }
    end
    trailMesh = love.graphics.newMesh(v, "strip", "stream")
    -- (soft across its width: a bell of light, bright down its middle, nothing at its edges)
    local okD, data = pcall(love.image.newImageData, 32, 1)
    if okD and data then
      data:mapPixel(function(px)
        local u = (px + 0.5) / 32 * 2 - 1
        local a = max(0, 1 - u * u) ^ 2
        return 1, 1, 1, a
      end)
      local okI, img = pcall(love.graphics.newImage, data)
      if okI and img then
        img:setFilter("linear", "linear")
        img:setWrap("clamp", "clamp")
        trailMesh:setTexture(img)
      end
    end
    return trailMesh
  end
  local tpx, tpy, tpw = {}, {}, {}
  local function drawTrail(G, run, x, y, rad, d, sp)
    local mesh = ribbon()
    local n = Ride.TRAIL_N
    tpx[0], tpy[0], tpw[0] = x, y, rad * 0.55
    for i = 1, n do
      local tr = trail[i]
      -- (behind it toward the eye, never past half the way there: nearer it would swell)
      local RD = U.RIDER[Ride.rider] or U.RIDER.solgaleo
      local tx, ty, td = project(-tr.x, tr.y, -(i / n) * RD.back * (0.12 + 0.13 * sp))
      if not tx then tx, ty, td = tpx[i - 1], tpy[i - 1], d end
      tpx[i], tpy[i] = tx, ty
      tpw[i] = rad * 0.5 * min(1.25, td and d / max(0.3, td) or 1) * (1 - i / (n + 1)) ^ 1.6
    end
    for i = 0, n do
      local ax, ay
      if i < n then ax, ay = tpx[i + 1] - tpx[i], tpy[i + 1] - tpy[i] else ax, ay = tpx[i] - tpx[i - 1], tpy[i] - tpy[i - 1] end
      local l = sqrt(ax * ax + ay * ay)
      if l < 0.001 then ax, ay, l = 0, 1, 1 end
      local nx, ny = -ay / l, ax / l
      local wd = tpw[i]
      local a = (1 - i / n) ^ 1.4 * (0.18 + 0.4 * sp)
      mesh:setVertex(i * 2 + 1, tpx[i] + nx * wd, tpy[i] + ny * wd, 0, 0, 1, 0.8, 0.35, a)
      mesh:setVertex(i * 2 + 2, tpx[i] - nx * wd, tpy[i] - ny * wd, 1, 0, 1, 0.8, 0.35, a)
    end
    G.setColor(1, 1, 1, 1)
    G.draw(mesh)
  end
  local function drawRider(G, w, h, run, t)
    local RD = U.RIDER[Ride.rider] or U.RIDER.solgaleo
    local x, y, d = project(riderW.x, riderW.y, 0)
    if not x then return end
    riderSX, riderSY = x, y
    local rad = RD.size * 0.5 * cam.F / d
    local sp = min(1, run.speed / U.SPEED.MAX)
    local chainK = run.chain / U.ENERGY.CHAIN_MAX
    local ringFlash = max(0, 1 - (fx.t - fx.ringT) / 0.35)
    G.setBlendMode("add")
    drawTrail(G, run, x, y, rad, d, sp)
    -- (the motes)
    for i = 1, MN do
      local age = moteAge[i]
      if age >= 0 then
        local mx, my, md = project(moteX[i], moteY[i], moteZ[i])
        if mx then
          local life = age / Ride.MOTES.LIFE
          local s = (0.05 + 0.04 * moteK[i]) * cam.F / md
          UI.glow(G, mx, my, s * (1 - life * 0.5), 1, 0.8, 0.4, 0.6 * (1 - life) * min(1, age * 10))
        end
      end
    end
    UI.glow(G, x, y, rad * 1.35, 1, 0.75, 0.3, 0.12 + 0.12 * chainK + 0.25 * ringFlash + 0.04 * sin(t * 6))
    UI.ring(G, x, y, rad * (1 + 0.015 * sin(t * 8)), 1, 0.86, 0.5, 0.22 + 0.25 * chainK + 0.4 * ringFlash, nil, 0, max(2, rad * 0.1))
    UI.ring(G, x, y, rad * 0.94, 1, 1, 1, 0.06 + 0.06 * chainK, nil, 0, rad * 0.3)
    G.setLineWidth(max(1.5, rad * 0.035))
    for k = 0, 1 do
      local a0 = t * (2.2 + k) + k * pi
      G.setColor(1, 0.92, 0.65, 0.35 + 0.3 * chainK)
      G.arc("line", "open", x, y, rad * 1.06, a0, a0 + 1.1, 18)
    end
    if run.chain >= 3 then
      for k = 0, run.chain - 1 do
        local a = -t * 1.4 + k / run.chain * 2 * pi
        UI.sparkle(G, x + cos(a) * rad * 1.18, y + sin(a) * rad * 1.18, rad * 0.07, 1, 0.95, 0.75, 0.8, t * 3 + k)
      end
    end
    -- stunned: blue bolts over it
    if run.stun > 0 then
      local a = run.stun / U.OBSTACLE.STUN_S
      for k = 1, 5 do
        local an = hash(k, floor(t * 18)) * 2 * pi
        glowBolt(G, x + cos(an) * rad * 0.3, y + sin(an) * rad * 0.3, x + cos(an) * rad * 1.15, y + sin(an) * rad * 1.15,
          k * 11 + floor(t * 18), rad * 0.3, max(1, rad * 0.03), 0.4, 0.8, 1, 0.9 * a)
      end
    end
    G.setBlendMode("alpha")
  end
  -- streaks of speed rushing out from where the tunnel meets (toward the pulling hole once pulled)
  local function speedLines(G, w, h, run, t)
    local sp = min(1, run.speed / U.SPEED.MAX)
    local vx, vy = project(-run.x * 0.6, run.y * 0.6, 200)
    if not vx then return end
    G.setBlendMode("add")
    local n = floor(12 + 30 * sp)
    local reach = max(w, h)
    for i = 1, n do
      local a = hash(i, 3) * 2 * pi
      local u = (hash(i, 4) + t * (0.6 + 1.8 * sp)) % 1
      local r0 = reach * (0.12 + 0.88 * u * u)
      local len = reach * (0.05 + 0.16 * sp) * u
      local gold = hash(i, 5) < 0.18
      UI.streak(G, vx + cos(a) * r0, vy + sin(a) * r0, a, len, max(1, h * 0.003 * (0.5 + u)),
        gold and 1 or 0.65, gold and 0.82 or 0.75, gold and 0.45 or 1, 0.3 * (0.3 + 0.7 * sp) * u)
    end
    G.setBlendMode("alpha")
  end

  -- the screen's edges darkened: violet, deeper with the speed; blue at an orb's shock; the pulling
  -- hole's colour as it draws the rider in
  local vig = nil
  local function vignetteMesh()
    if vig then return vig end
    local v = {}
    local N = 48
    for i = 0, N do
      local a = i / N * 2 * pi
      v[#v + 1] = { cos(a) * 0.72, sin(a) * 0.72, 0, 0, 1, 1, 1, 0 }
      v[#v + 1] = { cos(a) * 1.5, sin(a) * 1.5, 0, 0, 1, 1, 1, 1 }
    end
    vig = love.graphics.newMesh(v, "strip", "static")
    return vig
  end
  local function vignette(G, w, h, run, t)
    local sp = min(1, run.speed / U.SPEED.MAX)
    local m = vignetteMesh()
    G.setColor(0.02, 0, 0.06, 0.5 + 0.25 * sp)
    G.draw(m, w / 2, h / 2, 0, w / 2, h / 2)
    local shock = max(0, 1 - (t - fx.orbT) / 0.5)
    if shock > 0 then
      G.setBlendMode("add")
      G.setColor(0.25, 0.55, 1, 0.55 * shock)
      G.draw(m, w / 2, h / 2, 0, w / 2 * 0.95, h / 2 * 0.95)
      G.setBlendMode("alpha")
    end
    if fx.pullT and run.pull then
      local c = HOLE_RGB[run.pull.color] or HOLE_RGB.white
      local k = min(1, (t - fx.pullT) / 0.6) * (0.75 + 0.25 * sin(t * 7))
      G.setBlendMode("add")
      G.setColor(c[1], c[2], c[3], 0.4 * k)
      G.draw(m, w / 2, h / 2, 0, w / 2 * 0.9, h / 2 * 0.9)
      G.setBlendMode("alpha")
    end
  end

  -- ------- the HUD (src/ultra_ui.lua's glass)

  -- the speed's colour at share q of its bar: blue, then gold, then white
  local function speedRGB(q)
    if q < 0.5 then
      local k = q / 0.5
      return 0.3 + 0.7 * k, 0.65 + 0.15 * k, 1 - 0.65 * k
    end
    local k = (q - 0.5) / 0.5
    return 1, 0.8 + 0.2 * k, 0.35 + 0.65 * k
  end
  local SEG = 26
  local function distancePlate(G, u, run, t)
    local x, y, pw, ph = 14 * u, 12 * u, 200 * u, 62 * u
    local o = UI.look(0.06, 0.04, 0.16, 0.58)
    o.rim, o.shadow = 0.3, 0.35
    UI.glass(G, x, y, pw, ph, 12 * u, o)
    UI.plain(G, T("DISTANCE"), x + 12 * u, y + 7 * u, 9 * u, true, 0.7, 0.75, 1, 0.85)
    local s = UI.num(fx.ly)
    local nf = UI.text(G, s, x + 12 * u, y + 16 * u, 25 * u, true, 1, 1, 1, 1)
    local uf = UI.font(11 * u)
    UI.plain(G, T("light-years"), x + 12 * u + nf:getWidth(s) + 5 * u, y + 16 * u + nf:getHeight() - uf:getHeight() - 3 * u, 11 * u, false, 0.8, 0.82, 1, 0.9)
    -- (the speed: segments lit to it, its head glowing; flickering blue while stunned)
    local sp = min(1, run.speed / U.SPEED.MAX)
    local bx, by, bw, bh = x + 12 * u, y + ph - 13 * u, pw - 24 * u, 5 * u
    local seg = bw / SEG
    local lit = sp * SEG
    local stun = run.stun > 0 and (floor(t * 20) % 2 == 0)
    for k = 0, SEG - 1 do
      local f = min(1, max(0, lit - k))
      G.setColor(1, 1, 1, 0.1)
      G.rectangle("fill", bx + k * seg, by, seg - 1.5 * u, bh, 1, 1)
      if f > 0 then
        local r, g, b = speedRGB(k / (SEG - 1))
        if stun then r, g, b = 0.4, 0.7, 1 end
        G.setColor(r, g, b, f)
        G.rectangle("fill", bx + k * seg, by, seg - 1.5 * u, bh, 1, 1)
      end
    end
    local hx = bx + bw * sp
    local r, g, b = speedRGB(sp)
    G.setBlendMode("add")
    UI.glow(G, hx, by + bh / 2, 10 * u, r, g, b, 0.6)
    G.setBlendMode("alpha")
    return x + pw, y, ph
  end
  local function chainBadge(G, u, run, t, x, y, ph)
    local a = fx.chainA
    if a < 0.02 then return end
    local pop = UI.outBack(min(1, (t - fx.chainT) / 0.3))
    local k = 0.7 + 0.3 * pop
    local bw = 64 * u
    local cx, cy = x + 8 * u + bw / 2, y + ph / 2
    G.push()
    G.translate(cx, cy)
    G.scale(k, k)
    local o = UI.look(0.16, 0.1, 0.05, 0.62 * a)
    o.rim, o.shadow, o.glow, o.gr, o.gg, o.gb = 0.35 * a, 0.35 * a, 0.3 * a * (1 - min(1, (t - fx.chainT) / 0.6)), 1, 0.8, 0.3
    UI.glass(G, -bw / 2, -ph / 2, bw, ph, 12 * u, o)
    UI.plain(G, T("CHAIN"), -bw / 2, -ph / 2 + 7 * u, 9 * u, true, 1, 0.85, 0.5, 0.85 * a, "center", bw)
    local s = chainStr[run.chain]
    if not s then s = T("x%d", run.chain); chainStr[run.chain] = s end
    UI.text(G, s, -bw / 2, -ph / 2 + 18 * u, 24 * u, true, 1, 0.86, 0.4, a, "center", bw)
    G.pop()
  end
  local function radar(G, w, u, t)
    local n = 4
    local pw, ph = 26 * u * n + 22 * u, 52 * u
    local x, y = w - 14 * u - pw, 12 * u
    local o = UI.look(0.06, 0.04, 0.16, 0.58)
    o.rim, o.shadow = 0.3, 0.35
    UI.glass(G, x, y, pw, ph, 12 * u, o)
    UI.plain(G, T("WORMHOLES"), x, y + 7 * u, 9 * u, true, 0.7, 0.75, 1, 0.85, "center", pw)
    local c = HOLE_RGB[Ride.run and Ride.run.den or "white"] or HOLE_RGB.white
    for k = 1, n do
      local cx, cy = x + 11 * u + (k - 0.5) * 26 * u, y + 32 * u
      if fx.open[k] then
        local fl = max(0, 1 - (t - fx.openT[k]) / 0.8)
        UI.tier(G, k, cx, cy, 5 * u * (1 + 0.5 * fl), c, 1, t)
        if fl > 0 then
          G.setBlendMode("add")
          UI.ring(G, cx, cy, 6 * u + 16 * u * (1 - fl), 1, 1, 1, fl, nil, 0, 2 * u)
          G.setBlendMode("alpha")
        end
      else
        G.setColor(1, 1, 1, 0.12)
        G.circle("fill", cx, cy, 5 * u, 20)
        G.setColor(1, 1, 1, 0.25)
        G.setLineWidth(1)
        G.circle("line", cx, cy, 5 * u, 20)
      end
    end
  end
  -- a banner sliding in at the top: its emblem, its words, a second line under them
  local function banner(G, w, h, u, words, sub, a, slide, emblem, c, t)
    local f = UI.font(16 * u, true)
    local sf = UI.font(10 * u)
    local tw = max(f:getWidth(words), sub and sf:getWidth(sub) or 0)
    local bw, bh = tw + 64 * u, sub and 46 * u or 34 * u
    local x, y = (w - bw) / 2, h * 0.19 - (1 - slide) * 18 * u
    local o = UI.look(0.07, 0.04, 0.18, 0.66 * a)
    o.rim, o.shadow, o.glow, o.gr, o.gg, o.gb = 0.32 * a, 0.4 * a, 0.25 * a, c[1], c[2], c[3]
    UI.glass(G, x, y, bw, bh, bh / 2, o)
    local ex, ey = x + 24 * u, y + bh / 2
    if emblem == "ring" then
      G.setBlendMode("add")
      UI.ring(G, ex, ey, 8 * u, 1, 0.82, 0.4, a, nil, 0, 3 * u)
      UI.glow(G, ex, ey, 12 * u, 1, 0.8, 0.3, 0.4 * a)
      G.setBlendMode("alpha")
    elseif emblem == "star" then
      G.setBlendMode("add")
      UI.sparkle(G, ex, ey, 10 * u, 1, 0.95, 0.7, a, t)
      UI.glow(G, ex, ey, 12 * u, 1, 0.8, 0.3, 0.4 * a)
      G.setBlendMode("alpha")
    else
      UI.tier(G, emblem, ex, ey, 6 * u, c, a, t)
    end
    local tx = x + 42 * u
    UI.text(G, words, tx, y + (sub and 7 * u or (bh - f:getHeight()) / 2), 16 * u, true, 1, 1, 1, a)
    if sub then UI.plain(G, sub, tx, y + 28 * u, 10 * u, false, 0.82, 0.8, 0.96, 0.9 * a) end
  end
  local STEER = { { key = "DPAD", words = "" } }
  local function hud(G, w, h, run, t)
    if not UI then return end
    local u = h / 360
    local px, py, ph = distancePlate(G, u, run, t)
    chainBadge(G, u, run, t, px, py, ph)
    radar(G, w, u, t)
    if fx.flashT then return end
    -- the banners: the start's, the pull's, a thousand light-years passed
    if fx.pullT and run.pull then
      local a = min(1, (t - fx.pullT) / 0.3)
      local c = HOLE_RGB[run.pull.color] or HOLE_RGB.white
      banner(G, w, h, u, T("A wormhole is pulling you in!"), nil, a, UI.outCubic(a), run.pull.tier or 1, c, t)
    elseif run.t < Ride.HINT_S then
      local a = min(1, run.t / 0.3, (Ride.HINT_S - run.t) / 0.5)
      banner(G, w, h, u, T("Fly through the rings of light!"), T("Keep clear of the sparking orbs."), a, UI.outCubic(min(1, run.t / 0.4)), "ring", UI.LIGHT.yellow, t)
    elseif fx.mileStr and t - fx.mileT < 1.8 then
      local age = t - fx.mileT
      local a = min(1, age / 0.25, (1.8 - age) / 0.4)
      banner(G, w, h, u, fx.mileStr, nil, a, UI.outBack(min(1, age / 0.35)), "star", UI.LIGHT.yellow, t)
    end
    -- the steering hint at the foot, a while after the start
    if run.t < Ride.HINT_S + 1.5 then
      local a = min(1, run.t / 0.4, (Ride.HINT_S + 1.5 - run.t) / 0.5)
      STEER[1].words = T("Steer")
      local capH = 17 * u
      local hw = UI.hintsWidth(STEER, 1, capH)
      local bx, by = (w - hw) / 2 - 14 * u, h - 40 * u
      local o = UI.look(0.06, 0.04, 0.16, 0.55 * a)
      o.rim, o.shadow = 0.25 * a, 0.3 * a
      UI.glass(G, bx, by, hw + 28 * u, 28 * u, 14 * u, o)
      UI.hints(G, STEER, 1, bx + 14 * u, by + 14 * u, capH, a)
    end
  end

  -- the flash into the hole: its light swelling out of it, ribbons of white light turning out of
  -- it and thinning to their tips, the screen going white
  -- (each arm two strips, its middle to either edge: bright along the middle, soft at the edges)
  local arms = {}
  local function armMesh(k)
    local m = arms[k]
    if m then return m end
    local v = {}
    for _ = 0, Ride.FLASH.SEG do
      v[#v + 1] = { 0, 0, 0, 0, 1, 1, 1, 0 }
      v[#v + 1] = { 0, 0, 0, 0, 1, 1, 1, 0 }
    end
    m = love.graphics.newMesh(v, "strip", "stream")
    arms[k] = m
    return m
  end
  local function flash(G, w, h, t)
    local u = (t - fx.flashT) / Ride.FLASH.WHITE
    local cx, cy = w / 2, h / 2
    local hole = fx.hole
    if hole then
      local x, y = project(-hole.x, hole.y, max(0.5, hole.z))
      if x then cx, cy = x, y end
    end
    local reach = sqrt(w * w + h * h)
    local c = HOLE_RGB[hole and hole.color or "white"] or HOLE_RGB.white
    G.setBlendMode("add")
    UI.glow(G, cx, cy, reach * min(1.2, 0.15 + u), c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, min(0.9, u * 1.2))
    local F = Ride.FLASH
    local n = F.SEG
    local grow = min(1.3, u * 1.5)
    local al = min(1, u * 2.2)
    for k = 0, F.ARMS - 1 do
      local mesh, mesh2 = armMesh(k * 2 + 1), armMesh(k * 2 + 2)
      local a0 = k / F.ARMS * 2 * pi + u * 4
      for j = 0, n do
        local sj = j / n
        local rr = reach * sj * grow
        local a = a0 + sj * 3.4
        local x, y = cx + cos(a) * rr, cy + sin(a) * rr
        -- (the ribbon's width across its path: the spiral's normal)
        local nx, ny = cos(a), sin(a)
        local tx, ty = -sin(a) * rr * 3.4 + nx * reach * grow, cos(a) * rr * 3.4 + ny * reach * grow
        local l = sqrt(tx * tx + ty * ty)
        if l < 0.001 then l = 1 end
        local px, py = -ty / l, tx / l
        local wd = h * 0.05 * (1 - sj) ^ 1.3 * (0.4 + grow) + 1
        local fa = 0.8 * al * (1 - sj * 0.7) * min(1, sj * 8)
        local tint = 1 - sj
        local r2, g2, b2 = 1 - (1 - c[1]) * 0.5 * tint, 1 - (1 - c[2]) * 0.5 * tint, 1 - (1 - c[3]) * 0.5 * tint
        mesh:setVertex(j * 2 + 1, x, y, 0, 0, r2, g2, b2, fa)
        mesh:setVertex(j * 2 + 2, x + px * wd, y + py * wd, 0, 0, r2, g2, b2, 0)
        mesh2:setVertex(j * 2 + 1, x, y, 0, 0, r2, g2, b2, fa)
        mesh2:setVertex(j * 2 + 2, x - px * wd, y - py * wd, 0, 0, r2, g2, b2, 0)
      end
      G.setColor(1, 1, 1, 1)
      G.draw(mesh)
      G.draw(mesh2)
    end
    UI.glow(G, cx, cy, h * 0.25 * (1 + u), 1, 1, 1, min(1, u * 1.5))
    G.setBlendMode("alpha")
    G.setColor(1, 1, 1, min(1, max(0, u) ^ 1.6))
    G.rectangle("fill", 0, 0, w, h)
  end

  function Ride.draw(G, w, h)
    local run = Ride.run
    if not run then return end
    setRect(w, h)
    local t = fx.t
    local ok = false
    if not made.failed and made.done then ok = renderer().draw(G, scene, 0, 0, w, h) end
    if not ok then
      G.setColor(0.04, 0.03, 0.12, 1)
      G.rectangle("fill", 0, 0, w, h)
    end
    if not UI then return end
    heart(G, run, t)
    speedLines(G, w, h, run, t)
    -- the holes far to near, the rings' light, the orbs' crackle, the bursts, the rider's aura
    for _, th in ipairs(run.things) do
      if th.live and th.kind == "hole" and th.z > 0 then drawHole(G, th, t, run, h) end
    end
    local i = 0
    for _, th in ipairs(run.things) do
      if th.live and not th.taken and th.z > 0 then
        i = i + 1
        if th.kind == "orb" then drawOrbSparks(G, th, i, t)
        elseif th.kind == "ring" then ringLight(G, th, i, t) end
      end
    end
    drawRider(G, w, h, run, t)
    drawBursts(G, h, t)
    vignette(G, w, h, run, t)
    hud(G, w, h, run, t)
    if fx.flashT then flash(G, w, h, t) end
    G.setColor(1, 1, 1, 1)
  end

  function Ride.finished()
    local run = Ride.run
    if not (run and run.done and fx.flashT) then return nil end
    if fx.t - fx.flashT < Ride.FLASH.S then return nil end
    return run.done
  end
  function Ride.stop() Ride.run = nil end

  return Ride
end
