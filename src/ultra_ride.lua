-- Ultra Space's warp ride, drawn (src/ultra_ride_sim.lua runs it): Solgaleo or Lunala seen from
-- behind and above, racing down a swirling blue-violet tunnel toward its dark heart, violet crystal
-- shards drifting past; gold rings of energy and electrified orbs (a blue bubble, a green core,
-- crackling) in 3D, the warp holes glowing ahead with dark rims (a halo, two halos, a flower of
-- light by tier), a gold bubble round the rider with a speed trail, a sunburst at each ring, and a
-- white spiral flash as it dives into a hole. The 3D is src/render3d.lua's (prepared in the update,
-- placed in the draw); the rest is drawn over it at projected points.
--   Ride = makeRide(mod, { Render3d, makeUM, makeSim, U, loadData, image, T, font, se })
--   Ride.warm()                 a step of the making (texture, meshes, the riders); true once all made
--   Ride.start(opts)            a run: { rider, den (colour), legendLeft, rng }
--   Ride.update(dt, sx, sy)     the run stepped and its 3D prepared (outside any draw)
--   Ride.draw(G, w, h)          the ride over the window
--   Ride.finished()             the run's end ({ color, world, tier, stars, ly, shiny, legend }) once
--                               its flash has gone white; nil before
--   Ride.riderAt()              the rider's point on the screen at the last draw
--   Ride.run                    the run (the sim's)
local floor, min, max, abs, sqrt, sin, cos, pi = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi

return function(mod, deps)
  local U = deps.U
  local Sim = deps.makeSim(U)
  local T = deps.T or setmetatable({}, { __call = function(_, s, ...) if select("#", ...) > 0 then return s:format(...) end return s end })
  local Ride = { Sim = Sim }

  -- the flash into a hole (seconds): white spiral arms out of it, the screen white by WHITE
  Ride.FLASH = { WHITE = 1.0, S = 1.25 }
  -- the camera: its field of view, wider with the speed (FOV_K at MAX); the shake of an orb's hit
  Ride.CAM = { FOV = 60, FOV_K = 16, NEAR = 0.1, FAR = 420, SHAKE = 0.35, SHAKE_S = 0.45 }
  -- the tunnel: radius, length, its pieces round and along, the texture's repeats, its turning
  Ride.TUBE = { R = 12, LEN = 260, BACK = 30, ROUND = 40, ALONG = 30, U = 3, V_M = 36, SPIN = 0.05 }
  -- the drifting crystal shards
  Ride.SHARDS = { N = 18, R_LO = 7.5, R_HI = 11.5 }
  -- how long the words at the start stay, and the trail's length
  Ride.HINT_S = 3.5
  Ride.TRAIL_N = 10

  -- ------- the camera (metres; looking down +Z, so the world's -X is the screen's right: the
  -- rider's place across, x right, is drawn at -x)

  local cam = { m = {}, CX = 0, CY = 0, F = 1, fov = Ride.CAM.FOV }
  local function lookAt(ex, ey, ez, lx, ly, lz)
    local zx, zy, zz = ex - lx, ey - ly, ez - lz
    local l = sqrt(zx * zx + zy * zy + zz * zz)
    zx, zy, zz = zx / l, zy / l, zz / l
    local xx, xy, xz = zz, 0, -zx
    l = sqrt(xx * xx + xz * xz)
    xx, xz = xx / l, xz / l
    local yx, yy, yz = zy * xz - zz * xy, zz * xx - zx * xz, zx * xy - zy * xx
    local m = cam.m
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

  -- the tunnel's face: a dark blue-violet ground with long slanting streaks of blue, violet and
  -- magenta light (the slant makes the scroll a swirl), a few bright threads and specks; tiles both ways
  local function tubeTexture()
    local G = love.graphics
    local S = 256
    local c = G.newCanvas(S, S, { dpiscale = 1 })
    G.push("all")
    G.setCanvas(c)
    G.clear(0.05, 0.05, 0.17, 1)
    G.setBlendMode("add")
    local function hash(i, k) local x = sin(i * 127.1 + k * 311.7) * 43758.5453; return x - floor(x) end
    local function streak(x, y, len, wd, r, g, b, a)
      G.setLineWidth(wd)
      for ox = -1, 1 do
        for oy = -1, 1 do
          G.setColor(r, g, b, a)
          G.line(x + ox * S, y + oy * S, x + len * 0.55 + ox * S, y + len + oy * S)
        end
      end
    end
    for i = 1, 46 do
      local k = hash(i, 1)
      local r, g, b
      if k < 0.45 then r, g, b = 0.18, 0.3, 0.85 elseif k < 0.8 then r, g, b = 0.42, 0.2, 0.8 else r, g, b = 0.7, 0.2, 0.6 end
      streak(S * hash(i, 2), S * hash(i, 3), S * (0.3 + 0.6 * hash(i, 4)), 6 + 22 * hash(i, 5), r, g, b, 0.08 + 0.1 * hash(i, 6))
    end
    for i = 1, 26 do
      streak(S * hash(i, 7), S * hash(i, 8), S * (0.2 + 0.5 * hash(i, 9)), 1 + 2 * hash(i, 10), 0.55, 0.65, 1, 0.18 + 0.25 * hash(i, 11))
    end
    for i = 1, 90 do
      G.setColor(0.8, 0.85, 1, 0.3 + 0.5 * hash(i, 12))
      G.rectangle("fill", S * hash(i, 13), S * hash(i, 14), 1.5, 1.5)
    end
    G.pop()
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
      local lit = 1.05 * (1 - far) ^ 1.7 + 0.04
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
  -- a gold ring of energy (a torus in the XY plane, radius 1): bright gold, white along its inner edge
  local function ringModel()
    local verts = {}
    local NA, NB, rr = 28, 8, 0.11
    local function p(i, j)
      local a, b = i / NA * 2 * pi, j / NB * 2 * pi
      local cx, cy = cos(a), sin(a)
      local nx, ny, nz = cx * cos(b), cy * cos(b), sin(b)
      local inner = max(0, -cos(b))
      return vtx(cx + nx * rr, cy + ny * rr, nz * rr, 0, 0, nx, ny, nz, 1, 0.78 + 0.22 * inner, 0.25 + 0.6 * inner, 1)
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
    local NA, NB = 18, 10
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
  -- a crystal shard: a long eight-sided point both ways, violet, lit
  local function shardModel()
    local verts = {}
    local N = 6
    for j = 0, N - 1 do
      local a0, a1 = j / N * 2 * pi, (j + 1) / N * 2 * pi
      local x0, z0, x1, z1 = cos(a0) * 0.35, sin(a0) * 0.35, cos(a1) * 0.35, sin(a1) * 0.35
      local nx, nz = cos((a0 + a1) / 2), sin((a0 + a1) / 2)
      local lo, hi = 0.45 + 0.1 * (j % 2), 0.7 + 0.15 * (j % 2)
      verts[#verts + 1] = vtx(0, 1.4, 0, 0, 0, nx, 0.4, nz, hi * 0.8, hi * 0.55, hi, 1)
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

  function Ride.warm()
    if made.done then return true end
    if not (love and love.graphics) or not Ride.available() then made.done, made.failed = true, true; return true end
    local ok, err = pcall(function()
      local s = made.step
      if s == 0 then
        g3d = renderer().g3d()
        made.tex = tubeTexture()
      elseif s == 1 then
        tubePiece = { model = tubeModel(made.tex), pass = 1, uv = tubeUV }
        capPiece = { model = capModel(), pass = 1 }
        local P = scene.pieces
        P[#P + 1] = tubePiece
        P[#P + 1] = capPiece
      elseif s == 2 then
        local ring, shard = ringModel(), shardModel()
        for i = 1, 12 do rings[i] = share(ring, 2, false); scene.pieces[#scene.pieces + 1] = rings[i] end
        for i = 1, Ride.SHARDS.N do
          shards[i] = share(shard, 2, true)
          shards[i].hidden = false
          scene.pieces[#scene.pieces + 1] = shards[i]
        end
        local core, shell = ballModel(0.35, 1, 0.45, 1, 0.4), ballModel(0.3, 0.55, 1, 0.42, 0.8)
        for i = 1, 10 do cores[i] = share(core, 2, false); scene.pieces[#scene.pieces + 1] = cores[i] end
        for i = 1, 10 do orbs[i] = share(shell, 3, false) end
      elseif s == 3 or s == 4 then
        -- (the riders' models: data/ultra_models.lua read now, not at the mod's load)
        if not UM then
          UM = deps.makeUM({ data = deps.loadData("data/ultra_models.lua"), newModel = g3d.newModel, image = deps.image })
        end
        local key = U.RIDERS[s - 2]
        local inst = UM.new(key)
        riders[key] = inst
        for _, p in ipairs(inst.pieces) do p.lit, p.hidden = true, true; scene.pieces[#scene.pieces + 1] = p end
      else
        -- (the see-through orbs last: drawn over what is behind them)
        for i = 1, #orbs do scene.pieces[#scene.pieces + 1] = orbs[i] end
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

  -- ------- a run

  local fx = { bursts = {}, nb = 0, shock = 0, flashT = nil, pullT = nil, t = 0, hits = 0 }
  local trail = {}
  for i = 1, Ride.TRAIL_N do trail[i] = { x = 0, y = 0 } end
  local trailT = 0
  local rider = nil
  local placeCamera

  function Ride.start(opts)
    opts = opts or {}
    Ride.run = Sim.new{ rng = opts.rng, den = opts.den, legendLeft = opts.legendLeft }
    Ride.rider = opts.rider or U.RIDERS[1]
    rider = riders[Ride.rider]
    for key, inst in pairs(riders) do
      for _, p in ipairs(inst.pieces) do p.hidden = key ~= Ride.rider end
    end
    fx.nb, fx.shock, fx.flashT, fx.pullT, fx.t, fx.hits = 0, 0, nil, nil, 0, 0
    for i = 1, Ride.TRAIL_N do trail[i].x, trail[i].y = 0, 0 end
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
  local function burstAt(kind, th)
    local n = fx.nb + 1
    if n > 12 then n = 1 end
    fx.nb = n
    local b = fx.bursts[n]
    if not b then b = {}; fx.bursts[n] = b end
    b.kind, b.t0, b.x, b.y, b.z, b.r = kind, fx.t, th.x, th.y, max(0, th.z), th.r
  end
  local function events(run)
    for i = 1, run.nEvents do
      local e = run.events[i]
      local k = e.kind
      if k == "ring" then
        burstAt("ring", e.thing)
        if deps.se then deps.se("SE_SHINY") end
      elseif k == "orb" then
        burstAt("orb", e.thing)
        fx.shock = Ride.CAM.SHAKE_S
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
    lookAt(X * 0.6 + jx, Y * 0.6 + RD.up + jy, -RD.back, X * 0.75, Y * 0.75 + RD.up * 0.35, 30)
  end

  local function setup(tg) setRect(tg.ew, tg.eh) end

  function Ride.update(dt, sx, sy)
    local run = Ride.run
    if not run then return end
    fx.t = fx.t + dt
    fx.shock = max(0, fx.shock - dt)
    Sim.step(run, dt, sx, sy)
    events(run)
    -- the trail: the rider's places, a few a second
    trailT = trailT + dt
    if trailT >= 0.035 then
      trailT = 0
      for i = Ride.TRAIL_N, 2, -1 do trail[i].x, trail[i].y = trail[i - 1].x, trail[i - 1].y end
      trail[1].x, trail[1].y = run.x, run.y
    end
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

  local soft = nil
  local function softDisc()
    if soft then return soft end
    local G = love.graphics
    local v = { { 0, 0, 0, 0, 1, 1, 1, 1 } }
    for i = 0, 32 do
      local a = i / 32 * 2 * pi
      v[#v + 1] = { cos(a), sin(a), 0, 0, 1, 1, 1, 0 }
    end
    soft = G.newMesh(v, "fan", "static")
    return soft
  end
  local function glow(G, x, y, rad, r, g, b, a)
    G.setColor(r, g, b, a)
    G.draw(softDisc(), x, y, 0, rad, rad)
  end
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

  local HOLE_RGB = {
    red = { 1, 0.22, 0.2 }, blue = { 0.25, 0.5, 1 }, green = { 0.3, 1, 0.5 },
    yellow = { 1, 0.85, 0.2 }, white = { 0.85, 0.9, 1 },
  }
  Ride.HOLE_RGB = HOLE_RGB
  local function drawHole(G, th, t)
    local x, y, d = project(-th.x, th.y, th.z)
    if not x then return end
    local rad = th.r * cam.F / d
    if rad < 0.5 then return end
    local c = HOLE_RGB[th.color] or HOLE_RGB.white
    G.setBlendMode("add")
    glow(G, x, y, rad * 2.6, c[1], c[2], c[3], 0.35)
    -- its tier: one halo, two, or a flower of light turning
    G.setLineWidth(max(1, rad * 0.1))
    if th.tier and th.tier >= 2 then
      G.setColor(c[1] * 0.6 + 0.4, c[2] * 0.6 + 0.4, c[3] * 0.6 + 0.4, 0.75)
      G.circle("line", x, y, rad * (1.45 + 0.03 * sin(t * 4)), 48)
    end
    if th.tier and th.tier >= 3 then
      G.setColor(c[1], c[2], c[3], 0.55)
      G.circle("line", x, y, rad * (1.85 + 0.04 * sin(t * 3 + 1)), 56)
    end
    if th.tier == 4 then
      for k = 0, 7 do
        local a = k / 8 * 2 * pi + t * 0.6
        G.setColor(1, 0.75 + 0.2 * (k % 2), 0.85, 0.45)
        G.push()
        G.translate(x + cos(a) * rad * 1.55, y + sin(a) * rad * 1.55)
        G.rotate(a)
        G.ellipse("fill", 0, 0, rad * 0.62, rad * 0.26, 20)
        G.pop()
      end
    end
    G.setBlendMode("alpha")
    -- the dark rim, then the light inside it: its colour, its white heart, arms turning
    G.setColor(0.03, 0.02, 0.08, 0.92)
    G.circle("fill", x, y, rad * 1.14, 40)
    G.setColor(c[1] * 0.75, c[2] * 0.75, c[3] * 0.75, 1)
    G.circle("fill", x, y, rad, 40)
    G.setBlendMode("add")
    G.setLineWidth(max(1, rad * 0.16))
    for k = 0, 2 do
      local a0 = t * 2.4 + k * 2 * pi / 3
      G.setColor(c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, 0.55)
      G.arc("line", "open", x, y, rad * 0.62, a0, a0 + 1.4, 12)
    end
    glow(G, x, y, rad * 0.85, 1, 1, 1, 0.95)
    G.setBlendMode("alpha")
  end

  local function drawOrbSparks(G, th, i, t)
    local x, y, d = project(-th.x, th.y, th.z)
    if not x then return end
    local rad = th.r * cam.F / d
    if rad < 1 then return end
    G.setBlendMode("add")
    glow(G, x, y, rad * 1.7, 0.25, 0.5, 1, 0.3)
    local jump = floor(t * 14)
    G.setLineWidth(max(1, rad * 0.05))
    for k = 1, 4 do
      local a = hash(i * 7 + k, jump) * 2 * pi
      local len = rad * (1.05 + 0.45 * hash(i * 3 + k, jump + 1))
      G.setColor(0.55, 0.85, 1, 0.85)
      bolt(G, x + cos(a) * rad * 0.3, y + sin(a) * rad * 0.3, x + cos(a) * len, y + sin(a) * len, i * 13 + k + jump, rad * 0.35)
    end
    G.setBlendMode("alpha")
  end

  local function drawBursts(G, h, t)
    G.setBlendMode("add")
    for i = 1, #fx.bursts do
      local b = fx.bursts[i]
      local u = (t - b.t0) / 0.4
      if u >= 0 and u < 1 then
        local x, y, d = project(-b.x, b.y, b.z)
        if x then
          -- (held to the ring's size round the rider: it passes the camera's near side)
          local rad = min(b.r * cam.F / d, h * 0.22)
          if b.kind == "ring" then
            -- a sunburst: rays turning out, a gold flash
            glow(G, x, y, rad * (1 + 0.8 * u), 1, 0.85, 0.35, 0.45 * (1 - u))
            G.setLineWidth(max(1, rad * 0.05 * (1 - u)))
            for k = 0, 11 do
              local a = k / 12 * 2 * pi + u * 0.8
              local r0, r1 = rad * (0.85 + 0.4 * u), rad * (1.05 + 0.9 * u)
              G.setColor(1, 0.9, 0.5, 0.8 * (1 - u))
              G.line(x + cos(a) * r0, y + sin(a) * r0, x + cos(a) * r1, y + sin(a) * r1)
            end
          else
            -- an orb's shock: blue bolts round the point it struck
            G.setLineWidth(max(1, rad * 0.06))
            for k = 1, 6 do
              local a = hash(k, i) * 2 * pi
              G.setColor(0.6, 0.9, 1, 0.9 * (1 - u))
              bolt(G, x, y, x + cos(a) * rad * 2.2, y + sin(a) * rad * 2.2, k * 5 + floor(t * 20), rad * 0.6)
            end
            glow(G, x, y, rad * 2, 0.3, 0.6, 1, 0.5 * (1 - u))
          end
        end
      end
    end
    G.setBlendMode("alpha")
  end

  -- the gold bubble round the rider, its speed trail, the lines of speed
  local riderSX, riderSY = 0, 0
  function Ride.riderAt() return riderSX, riderSY end
  local function drawRider(G, w, h, run, t)
    local RD = U.RIDER[Ride.rider] or U.RIDER.solgaleo
    local x, y, d = project(riderW.x, riderW.y, 0)
    if not x then return end
    riderSX, riderSY = x, y
    local rad = RD.size * 0.5 * cam.F / d
    local sp = min(1, run.speed / U.SPEED.MAX)
    G.setBlendMode("add")
    -- the trail behind it (toward the camera)
    for i = Ride.TRAIL_N, 1, -1 do
      local tr = trail[i]
      local tx, ty, td = project(-tr.x, tr.y, -i * (0.35 + 0.5 * sp))
      if tx then
        local tr2 = rad * (td and d / td or 1) * (1 - i / (Ride.TRAIL_N + 2))
        glow(G, tx, ty, tr2, 1, 0.75, 0.25, 0.12 * sp * (1 - i / Ride.TRAIL_N))
      end
    end
    local chainGlow = run.chain / U.ENERGY.CHAIN_MAX
    glow(G, x, y, rad * 1.25, 1, 0.78, 0.3, 0.12 + 0.12 * chainGlow + 0.06 * sin(t * 6))
    G.setLineWidth(max(1, rad * 0.03))
    G.setColor(1, 0.85, 0.45, 0.22 + 0.2 * chainGlow)
    G.circle("line", x, y, rad * (1 + 0.02 * sin(t * 8)), 48)
    -- stunned: blue arcs over it
    if run.stun > 0 then
      local a = run.stun / U.OBSTACLE.STUN_S
      G.setLineWidth(max(1, rad * 0.035))
      for k = 1, 5 do
        local an = hash(k, floor(t * 18)) * 2 * pi
        G.setColor(0.6, 0.9, 1, 0.9 * a)
        bolt(G, x + cos(an) * rad * 0.3, y + sin(an) * rad * 0.3, x + cos(an) * rad * 1.15, y + sin(an) * rad * 1.15,
          k * 11 + floor(t * 18), rad * 0.3)
      end
    end
    G.setBlendMode("alpha")
  end
  local function speedLines(G, w, h, run, t)
    local sp = min(1, run.speed / U.SPEED.MAX)
    local vx, vy = project(-run.x * 0.6, run.y * 0.6, 200)
    if not vx then return end
    G.setBlendMode("add")
    G.setLineWidth(max(1, h * 0.002))
    local n = floor(10 + 26 * sp)
    local reach = max(w, h)
    for i = 1, n do
      local a = hash(i, 3) * 2 * pi
      local u = (hash(i, 4) + t * (0.6 + 1.6 * sp)) % 1
      local r0 = reach * (0.15 + 0.85 * u * u)
      local r1 = r0 + reach * (0.04 + 0.12 * sp) * u
      G.setColor(0.65, 0.75, 1, 0.22 * sp * u)
      G.line(vx + cos(a) * r0, vy + sin(a) * r0, vx + cos(a) * r1, vy + sin(a) * r1)
    end
    G.setBlendMode("alpha")
  end

  local hudLy, hudWords = nil, ""
  local function hud(G, w, h, run, t)
    local u = h / 360
    local font = deps.font
    if not font then return end
    -- the distance, large, the speed under it in gold
    local f = font(26 * u)
    G.setFont(f)
    -- (the words made again only when the number changes)
    local ly = floor(run.ly)
    if hudLy ~= ly then hudLy, hudWords = ly, T("%d light-years", ly) end
    local words = hudWords
    G.setColor(0, 0, 0, 0.45)
    G.print(words, 18 * u + 2, 14 * u + 2)
    G.setColor(1, 1, 1, 1)
    G.print(words, 18 * u, 14 * u)
    local bx, by, bw, bh = 18 * u, 14 * u + f:getHeight() + 6 * u, 170 * u, 9 * u
    G.setColor(0, 0, 0, 0.5)
    G.rectangle("fill", bx - 2, by - 2, bw + 4, bh + 4, bh / 2 + 2)
    local sp = min(1, run.speed / U.SPEED.MAX)
    G.setColor(1, 0.78 + 0.2 * sp, 0.25, 1)
    G.rectangle("fill", bx, by, bw * sp, bh, bh / 2)
    if run.chain >= 2 then
      G.setFont(font(15 * u))
      G.setColor(1, 0.9, 0.5, 1)
      G.print(T("x%d", run.chain), bx + bw + 10 * u, by - 4 * u)
    end
    -- the words in the middle: how to ride, then the pull
    local say, a = nil, 0
    if fx.pullT then
      say, a = T("A wormhole is pulling you in!"), min(1, (t - fx.pullT) / 0.3)
    elseif run.t < Ride.HINT_S then
      say, a = T("Fly through the rings of light!"), min(1, (Ride.HINT_S - run.t) / 0.5)
    end
    if say and not fx.flashT then
      local f2 = font(20 * u)
      G.setFont(f2)
      local ty = h * 0.2
      G.setColor(0, 0, 0, 0.5 * a)
      G.printf(say, 2, ty + 2, w, "center")
      G.setColor(1, 1, 1, a)
      G.printf(say, 0, ty, w, "center")
    end
  end

  -- the flash into the hole: its light swelling out of it, white arms turning out and thinning to
  -- their tips, the screen going white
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
    glow(G, cx, cy, reach * min(1.2, 0.15 + u), c[1] * 0.5 + 0.5, c[2] * 0.5 + 0.5, c[3] * 0.5 + 0.5, min(0.9, u * 1.2))
    local n, arms = 22, 8
    local grow = min(1.3, u * 1.5)
    for k = 0, arms - 1 do
      local a0 = k / arms * 2 * pi + u * 4
      local px, py = cx, cy
      for j = 1, n do
        local sj = j / n
        local rr = reach * sj * grow
        local a = a0 + sj * 3.4
        local x, y = cx + cos(a) * rr, cy + sin(a) * rr
        G.setLineWidth(max(1, h * 0.03 * (1 - sj) * (0.4 + grow)))
        G.setColor(1, 1, 1, min(1, u * 2.2) * (1 - sj * 0.6))
        G.line(px, py, x, y)
        px, py = x, y
      end
    end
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
    speedLines(G, w, h, run, t)
    -- the holes far to near, the orbs' crackle, the bursts, the rider's bubble
    for _, th in ipairs(run.things) do
      if th.live and th.kind == "hole" and th.z > 0 then drawHole(G, th, t) end
    end
    local i = 0
    for _, th in ipairs(run.things) do
      if th.live and th.kind == "orb" and not th.taken then
        i = i + 1
        drawOrbSparks(G, th, i, t)
      end
    end
    drawBursts(G, h, t)
    drawRider(G, w, h, run, t)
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
