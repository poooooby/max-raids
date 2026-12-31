-- The den's smaller sights, shared by the battlefield (src/raid_scene.lua) and the moves (src/fx.lua):
--   D.ground      the boss's ground, cracked open round its feet with the energy glowing up through it
--   D.flares      the energy streaming up out of that ground in tongues, arcs jumping between them
--   D.ribbons     the energy winding round a giant's body, half behind it and half in front
--   D.embers      sparks of it rising off a giant
--   D.rock        a solid cut rock at any turn, lit (a shader on one square; false without it)
--   D.crack       a jagged fissure along the ground: broken lips, a dark gap, its far wall, a glow
--   D.star        the ground broken by a blow: fissures out from a middle
--   D.dust, D.crag   the plain's and the crags' textures, painted once
-- Everything on the ground is placed in metres and projected each draw; tables are reused.
--   D = den_look({ project = Sc.project, cam = Sc.cam, PAD = Sc.PAD })
return function(deps)
  local D = {}
  local project, cam, PAD = deps.project, deps.cam, deps.PAD
  local sin, cos, pi, min, max, floor, sqrt = math.sin, math.cos, math.pi, math.min, math.max, math.floor, math.sqrt
  local function rnd(i, k) return (sin(i * 12.9898 + k * 78.233) * 43758.5453) % 1 end
  local function ease(x) x = min(1, max(0, x)); return x * x * (3 - 2 * x) end

  -- (a hash with small products: a big one loses its fraction on a phone's shorter floats)
  local NOISE = [[
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float vnoise(vec2 p) {
  vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) { return 0.55 * vnoise(p) + 0.3 * vnoise(p * 2.1 + 3.7) + 0.15 * vnoise(p * 4.3 + 9.1); }
]]

  -- the tongues of energy, all of one side in one mesh: a vertex's colour carries its seed (r), how far
  -- through its life it is (g) and its strength (a)
  local FLARE_GLSL = NOISE .. [[
extern float time;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  float h = 1.0 - tc.y;
  float seed = color.r * 40.0;
  float x = (tc.x - 0.5) * 2.0;
  x += (vnoise(vec2(h * 2.0 - time * 1.5, seed)) - 0.5) * 1.1 * h;
  x += (vnoise(vec2(h * 6.0 - time * 3.2, seed + 7.0)) - 0.5) * 0.5 * h;
  float n = fbm(vec2(x * 2.2 + seed, h * 3.2 - time * 2.6));
  float wide = mix(0.62, 0.05, pow(h, 0.85)) * (0.45 + 1.1 * n);
  float d = abs(x) / wide;
  float body = 1.0 - smoothstep(0.15, 1.0, d);
  float core = (1.0 - smoothstep(0.0, 0.3, d)) * (1.0 - smoothstep(0.02, 0.6, h)) * 0.8;
  float halo = exp(-abs(x) * 3.2) * (1.0 - h) * 0.4;
  // fine strands torn off its sides
  float ridge = 1.0 - abs(2.0 * vnoise(vec2(x * 4.5 + seed, h * 2.6 - time * 3.4)) - 1.0);
  float strand = pow(ridge, 7.0) * (1.0 - smoothstep(0.2, 0.75, abs(x))) * smoothstep(0.08, 0.3, h) * 0.6;
  float torn = smoothstep(0.18, 0.5, n + 0.35 * (1.0 - h));
  float top = 1.0 - smoothstep(0.35 + 0.4 * color.g, 1.0, h);
  float a = (body * torn * 0.75 + core + strand + halo) * top * smoothstep(0.0, 0.05, h) * color.a;
  vec3 col = mix(vec3(0.62, 0.02, 0.24), vec3(1.0, 0.2, 0.5), clamp(body * (0.4 + n), 0.0, 1.0));
  col = mix(col, vec3(1.0, 0.86, 0.95), clamp(core * 0.95 + strand * 0.35, 0.0, 1.0));
  return vec4(col, clamp(a, 0.0, 1.0));
}
]]
  -- the ground under it: plates of crust, the gaps between them open and lit from below near its feet
  -- and closing outward, light running out along them. Drawn premultiplied: rgb added, a darkening
  local GROUND_GLSL = NOISE .. [[
extern float time;
extern float reach;
vec2 cell(vec2 i) { return vec2(hash(i), hash(i + 17.3)); }
// the distance to the nearest edge between two plates
float edge(vec2 p) {
  vec2 n = floor(p); vec2 f = fract(p);
  vec2 near = vec2(0.0); vec2 at = vec2(0.0); float best = 9.0;
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
    vec2 g = vec2(float(i), float(j));
    vec2 r = g + cell(n + g + 40.0) - f;
    float d = dot(r, r);
    if (d < best) { best = d; at = r; near = g; }
  }
  best = 9.0;
  for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
    vec2 g = near + vec2(float(i), float(j));
    vec2 r = g + cell(n + g + 40.0) - f;
    vec2 w = r - at;
    if (dot(w, w) > 0.0001) best = min(best, dot(0.5 * (at + r), normalize(w)));
  }
  return best;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 p = (tc * 2.0 - 1.0) * reach;
  float r = length(p) / reach;
  if (r > 1.0) return vec4(0.0);
  float n = fbm(p * 0.9 + 20.0);
  vec2 q = p * 0.62 + (vec2(vnoise(p * 1.9 + 30.0), vnoise(p * 1.9 + 60.0)) - 0.5) * 0.55;
  float e = edge(q);
  // (ragged, and torn wider in places)
  float open = pow(max(0.0, 1.0 - r * (0.85 + 0.5 * n)), 1.2);
  float w = (0.03 + 0.10 * open) * (0.55 + 0.9 * vnoise(p * 2.7 + 80.0)) * step(0.03, open);
  float gap = 1.0 - smoothstep(w * 0.6, w, e);
  float lip = (1.0 - smoothstep(w, w + 0.05, e)) * (1.0 - gap);
  float run = 0.5 + 0.5 * sin(length(p) * 1.9 - time * 2.4 + n * 5.0);
  float heat = (0.45 + 0.55 * run) * (0.35 + 0.65 * open) * smoothstep(0.0, 0.25, open);
  float deep = 1.0 - smoothstep(0.0, w * 0.75, e);
  float bloom = exp(-e * 9.0) * heat;
  // a haze of it lying on the ground, turning slowly
  float an = time * 0.12;
  vec2 s = vec2(cos(an) * p.x - sin(an) * p.y, sin(an) * p.x + cos(an) * p.y);
  float haze = smoothstep(0.35, 0.85, fbm(s * 0.75 + vec2(0.0, time * 0.15))) * pow(1.0 - r, 1.4);
  vec3 glow = vec3(1.0, 0.16, 0.46) * (bloom * 0.75 + haze * 0.4 + pow(1.0 - r, 3.0) * 0.28)
    + mix(vec3(1.0, 0.12, 0.42), vec3(1.0, 0.82, 0.92), deep * heat) * gap * heat * 1.25
    + vec3(0.7, 0.24, 0.34) * lip * (0.2 + 0.6 * heat);
  float dark = clamp(gap * 0.95 * smoothstep(0.0, 0.12, open), 0.0, 1.0);
  return vec4(glow * color.a, dark * color.a);
}
]]
  -- a cut rock: what is inside FACES planes about its middle, seen straight on, turned by two angles
  local ROCK_GLSL = NOISE .. [[
extern vec4 rock;   // its seed, its two turns, how flat it lies (1 as cut)
vec3 turned(vec3 v, vec2 a, vec2 b) {
  v = vec3(a.x * v.x + a.y * v.z, v.y, -a.y * v.x + a.x * v.z);
  return vec3(v.x, b.x * v.y - b.y * v.z, b.y * v.y + b.x * v.z);
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 p = vec2(tc.x * 2.0 - 1.0, 1.0 - tc.y * 2.0) * 1.12;
  p.y /= rock.w;
  vec2 a = vec2(cos(rock.y), sin(rock.y)); vec2 b = vec2(cos(rock.z), sin(rock.z));
  float front = 9.0; float next = 9.0; float back = -9.0;
  vec3 nf = vec3(0.0, 0.0, 1.0);
  for (int i = 0; i < 17; i++) {
    float k = float(i);
    float y = 1.0 - 2.0 * (k + 0.5) / 17.0;
    float s = sqrt(1.0 - y * y);
    float th = 2.39996 * k + rock.x;
    vec3 n = turned(vec3(cos(th) * s, y, sin(th) * s), a, b);
    float d = 0.62 + 0.36 * hash(vec2(k * 3.1, rock.x));
    if (abs(n.z) < 0.02) n.z = 0.02;
    float z = (d - dot(n.xy, p)) / n.z;
    if (n.z > 0.0) {
      if (z < front) { next = front; front = z; nf = n; } else next = min(next, z);
    } else back = max(back, z);
  }
  float alpha = smoothstep(0.0, 0.07, front - back);
  if (alpha <= 0.0) return vec4(0.0);
  // its grain stays on it as it turns
  vec3 o = vec3(p, front);
  o = vec3(o.x, b.x * o.y + b.y * o.z, -b.y * o.y + b.x * o.z);
  o = vec3(a.x * o.x - a.y * o.z, o.y, a.y * o.x + a.x * o.z);
  vec2 g = vec2(o.x + o.z * 0.7, o.y * 1.3 + o.z * 0.35) * 2.6 + rock.x + 20.0;
  float grain = fbm(g);
  float vein = 1.0 - smoothstep(0.0, 0.03, abs(vnoise(g * 0.5 + 11.0) - 0.5));
  float worn = 1.0 - smoothstep(0.0, 0.09, next - front);
  float key = max(0.0, dot(nf, normalize(vec3(-0.35, 0.85, 0.5))));
  float under = max(0.0, dot(nf, normalize(vec3(0.3, -0.75, 0.25))));
  vec3 light = vec3(0.24, 0.17, 0.25) + vec3(0.98, 0.86, 0.86) * key * key + vec3(0.5, 0.06, 0.2) * under;
  vec3 col = color.rgb * light * (0.45 + 1.0 * grain) * (1.0 - 0.3 * vein);
  col += color.rgb * worn * (0.06 + 0.4 * key);
  return vec4(col, alpha * color.a);
}
]]
  -- the textures, painted once: noise that repeats every `per` cells, so they tile
  local TILED = [[
extern float size;
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float tn(vec2 p, float per) {
  vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
  vec2 a = mod(i, per); vec2 b = mod(i + 1.0, per);
  return mix(mix(hash(a), hash(vec2(b.x, a.y)), u.x), mix(hash(vec2(a.x, b.y)), hash(b), u.x), u.y);
}
float tf(vec2 p, float per) {
  return 0.5 * tn(p, per) + 0.27 * tn(p * 2.0 + 5.0, per * 2.0) + 0.15 * tn(p * 4.0 + 9.0, per * 4.0)
    + 0.08 * tn(p * 8.0 + 3.0, per * 8.0);
}
vec2 cell(vec2 i, float per) { i = mod(i, per); return vec2(hash(i + 3.0), hash(i + 51.0)); }
// x: the distance to the nearest plate edge, yz: from the plate's middle, w: the plate's own number
vec4 plates(vec2 p, float per) {
  vec2 n = floor(p); vec2 f = fract(p);
  vec2 near = vec2(0.0); vec2 at = vec2(0.0); float best = 9.0;
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
    vec2 g = vec2(float(i), float(j));
    vec2 r = g + cell(n + g, per) - f;
    float d = dot(r, r);
    if (d < best) { best = d; at = r; near = g; }
  }
  best = 9.0;
  for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
    vec2 g = near + vec2(float(i), float(j));
    vec2 r = g + cell(n + g, per) - f;
    vec2 w = r - at;
    if (dot(w, w) > 0.0001) best = min(best, dot(0.5 * (at + r), normalize(w)));
  }
  return vec4(best, -at, hash(mod(n + near, per) + 90.0));
}
]]
  local DUST_GLSL = TILED .. [[
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  vec2 warp = vec2(tf(tc * 6.0, 6.0), tf(tc * 6.0 + 2.0, 6.0)) - 0.5;
  float big = tf(tc * 4.0, 4.0);
  vec3 col = mix(vec3(0.56, 0.45, 0.45), vec3(0.92, 0.82, 0.78), smoothstep(0.25, 0.75, big));
  col *= 0.8 + 0.4 * tf(tc * 32.0, 32.0);
  // the dry crust's plates, each its own shade, open only here and there
  vec4 c = plates(tc * 5.0 + warp * 0.9, 5.0);
  col *= 0.92 + 0.16 * c.w;
  float worn = smoothstep(0.42, 0.62, tf(tc * 5.0 + 1.0, 5.0));
  float w = 0.012 + 0.035 * worn;
  float gap = (1.0 - smoothstep(w * 0.4, w, c.x)) * (0.25 + 0.75 * worn);
  float lip = (1.0 - smoothstep(w, w + 0.035, c.x)) * worn;
  vec4 c2 = plates(tc * 13.0 + warp * 1.8, 13.0);
  float fine = (1.0 - smoothstep(0.0, 0.035, c2.x)) * worn * 0.5;
  col = mix(col, col * 1.28, lip * 0.6);
  col = mix(col, vec3(0.13, 0.07, 0.08), max(gap * 0.92, fine));
  // pebbles: a cast shadow, a rounded lit stone
  for (int k = 0; k < 2; k++) {
    float per = k == 0 ? 15.0 : 34.0;
    vec4 s = plates(tc * per, per);
    float size2 = 0.10 + 0.22 * fract(s.w * 7.3);
    float on = step(k == 0 ? 0.80 : 0.72, s.w);
    float d = length(s.yz * vec2(1.0, 1.25)) / size2;
    float sh = 1.0 - smoothstep(0.6, 1.25, length((s.yz - size2 * 0.35) * vec2(1.0, 1.25)) / size2);
    col *= 1.0 - 0.55 * sh * on;
    float up = clamp(0.62 - dot(s.yz, vec2(0.45, 0.8)) / size2 * 0.5, 0.15, 1.2);
    vec3 stone = mix(vec3(0.5, 0.38, 0.38), vec3(0.85, 0.74, 0.7), fract(s.w * 31.0)) * up;
    col = mix(col, stone, on * (1.0 - smoothstep(0.85, 1.0, d)));
  }
  col *= 0.9 + 0.2 * hash(floor(tc * size));
  return vec4(col, 1.0);
}
]]
  local CRAG_GLSL = TILED .. [[
float high(vec2 tc) {
  float bend = (tf(tc * 3.0, 3.0) - 0.5) * 0.22;
  // beds of rock across it, each worn back by its own amount
  float y = (tc.y + bend) * 9.0;
  float bed = floor(y);
  float k = hash(vec2(mod(bed, 9.0), 4.0));
  float in_ = fract(y);
  float ledge = smoothstep(0.0, 0.16, in_) * (1.0 - 0.5 * smoothstep(0.55, 1.0, in_));
  float h = 0.35 * k + 0.35 * ledge + 0.55 * tf(tc * vec2(7.0, 7.0), 7.0);
  // joints splitting it down and across
  vec2 warp = vec2(tf(tc * 5.0, 5.0), tf(tc * 5.0 + 2.0, 5.0)) - 0.5;
  float e = plates(tc * vec2(6.0, 3.0) + warp * 1.1, 3.0).x;
  h -= 0.4 * (1.0 - smoothstep(0.0, 0.05, e)) * smoothstep(0.35, 0.6, tf(tc * 4.0 + 7.0, 4.0));
  return h;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  float d = 1.5 / size;
  float h = high(tc);
  float dx = high(tc + vec2(d, 0.0)) - h;
  float dy = high(tc + vec2(0.0, d)) - h;
  vec3 n = normalize(vec3(-dx, dy, d * 26.0));
  float l = 0.45 + 0.75 * max(0.0, dot(n, normalize(vec3(-0.35, 0.75, 0.55))));
  vec3 col = mix(vec3(0.42, 0.3, 0.3), vec3(1.0, 0.86, 0.78), clamp(h, 0.0, 1.0));
  col *= l * (0.86 + 0.28 * tf(tc * 40.0, 40.0));
  return vec4(col, 1.0);
}
]]

  local SOURCES = { flare = FLARE_GLSL, ground = GROUND_GLSL, rock = ROCK_GLSL }
  local shaders, failed = {}, {}
  local texel, soft
  local function shader(name)
    if shaders[name] or failed[name] then return shaders[name] end
    local ok, s = pcall(love.graphics.newShader, SOURCES[name])
    if ok then shaders[name] = s else
      failed[name] = true
      if deps.warn then deps.warn(name, tostring(s)) end
    end
    return shaders[name]
  end
  local function images()
    if texel then return end
    local d = love.image.newImageData(1, 1)
    d:setPixel(0, 0, 1, 1, 1, 1)
    texel = love.graphics.newImage(d)
    local e = love.image.newImageData(32, 32)
    e:mapPixel(function(x, y)
      local dx, dy = (x + 0.5) / 16 - 1, (y + 0.5) / 16 - 1
      local a = max(0, 1 - sqrt(dx * dx + dy * dy))
      return 1, 1, 1, a * a * (3 - 2 * a)
    end)
    soft = love.graphics.newImage(e)
    soft:setFilter("linear", "linear")
  end

  -- one of the textures painted (in an update, never a draw); nil where the shader cannot be made
  local function paint(src, size)
    local G = love.graphics
    images()
    local ok, img = pcall(function()
      local s = G.newShader(src)
      s:send("size", size)
      local c = G.newCanvas(size, size, { dpiscale = 1 })
      G.push("all")
      G.setCanvas(c)
      G.origin()
      G.setBlendMode("replace")
      G.setColor(1, 1, 1, 1)
      G.setShader(s)
      G.draw(texel, 0, 0, 0, size, size)
      G.pop()
      local data = c:newImageData()
      c:release()
      s:release()
      local im = G.newImage(data, { mipmaps = true })
      data:release()
      im:setFilter("linear", "linear", 8)
      im:setWrap("repeat", "repeat")
      return im
    end)
    if ok then return img end
    G.setCanvas()
    if deps.warn then deps.warn("texture", tostring(img)) end
    return nil
  end
  function D.dust() return paint(DUST_GLSL, 512) end
  function D.crag() return paint(CRAG_GLSL, 512) end

  -- everything made ahead, while the screen is black
  function D.warm()
    images()
    for name in pairs(SOURCES) do shader(name) end
  end

  -- ------- a strip of the screen, filled each draw

  local STRIP = 128
  local strip, sv = nil, {}
  local function stripReady()
    if not strip then
      images()
      strip = love.graphics.newMesh(STRIP, "strip", "stream")
      for i = 1, STRIP do sv[i] = { 0, 0, 0, 0, 1, 1, 1, 1 } end
    end
    return strip
  end
  local function put(i, x, y, r, g, b, a)
    local t = sv[i]
    t[1], t[2], t[5], t[6], t[7], t[8] = x, y, r, g, b, a
  end
  local function stripDraw(G2, n)
    if n < 3 then return end
    strip:setVertices(sv, 1, n)
    strip:setDrawRange(1, n)
    G2.draw(strip)
  end

  -- ------- the boss's ground

  D.GROUND = { REACH = 2.7, GRID = 16 }
  local gMesh, gv = nil, {}
  function D.ground(G2, t, a)
    if a <= 0.01 then return end
    local s = shader("ground")
    local R = PAD.r * D.GROUND.REACH
    if not s then return false end
    local N = D.GROUND.GRID
    if not gMesh then
      for i = 1, (N + 1) * (N + 1) do gv[i] = { 0, 0, 0, 0, 1, 1, 1, 1 } end
      local map = {}
      for j = 0, N - 1 do for i = 0, N - 1 do
        local p = j * (N + 1) + i + 1
        local n = #map
        map[n + 1], map[n + 2], map[n + 3], map[n + 4], map[n + 5], map[n + 6] = p, p + 1, p + N + 2, p, p + N + 2, p + N + 1
      end end
      gMesh = G2.newMesh(gv, "triangles", "stream")
      gMesh:setVertexMap(map)
      s:send("reach", R)
    end
    for j = 0, N do for i = 0, N do
      local u, v = i / N, j / N
      local x, y = project(PAD.x + (u * 2 - 1) * R, 0.03, PAD.z + (v * 2 - 1) * R)
      if not x then x, y = cam.CX, cam.CY + 4000 end   -- (behind the eye: folded away below)
      local p = gv[j * (N + 1) + i + 1]
      p[1], p[2], p[3], p[4] = x, y, u, v
    end end
    gMesh:setVertices(gv)
    s:send("time", t % 1000)
    G2.setShader(s)
    G2.setBlendMode("alpha", "premultiplied")
    G2.setColor(1, 1, 1, a)
    G2.draw(gMesh)
    G2.setBlendMode("alpha")
    G2.setShader()
    return true
  end

  -- ------- the energy streaming up

  -- N tongues round its feet, each LIFE seconds or so, then again elsewhere; WIDE metres across, their
  -- height a share of the boss's; ARCS bolts jumping from one's foot to the next
  D.FLARES = { N = 18, WIDE = 3.4, LOW = 0.18, HIGH = 0.7, ARCS = 3 }
  local fMesh, fv = nil, {}
  local function flareAt(i, t)
    local rate = 0.32 + 0.22 * rnd(i, 113)
    local turn = t * rate + rnd(i, 114)
    local life, n = turn % 1, floor(turn)
    local ang = 2 * pi * (i + 0.8 * rnd(i + n * 3.7, 111)) / D.FLARES.N
    local rr = PAD.r * (0.75 + 0.55 * rnd(i + n * 5.3, 112))
    return ang, rr, life, n
  end
  local function arc(G2, x1, y1, x2, y2, seed, w, a)
    -- a jagged bolt, its glow under it, standing up off the ground in its middle
    local n = 0
    local dx, dy = x2 - x1, y2 - y1
    local l = sqrt(dx * dx + dy * dy)
    for pass = 1, 2 do
      n = 0
      local ww = pass == 1 and w * 4 or w
      for k = 0, 9 do
        local f = k / 9
        local e = sin(f * pi)
        local x = x1 + dx * f + (rnd(seed, k) - 0.5) * l * 0.16 * e
        local y = y1 + dy * f - l * 0.28 * e + (rnd(seed, k + 20) - 0.5) * l * 0.2 * e
        local hw = ww * (0.35 + 0.65 * e)
        if pass == 1 then put(n + 1, x, y - hw, 1, 0.2, 0.55, 0); put(n + 2, x, y, 1, 0.2, 0.55, a * 0.5); n = n + 2
        else put(n + 1, x, y - hw * 0.5, 1, 0.85, 0.95, a); put(n + 2, x, y + hw * 0.5, 1, 0.85, 0.95, a); n = n + 2 end
      end
      stripDraw(G2, n)
    end
  end
  function D.flares(G2, size, t, a, front)
    if a <= 0.01 then return true end
    local s = shader("flare")
    if not s then return false end
    local F = D.FLARES
    if not fMesh then
      for i = 1, F.N * 6 do fv[i] = { 0, 0, 0, 0, 1, 1, 1, 1 } end
      fMesh = G2.newMesh(fv, "triangles", "stream")
      stripReady()
    end
    local n = 0
    for i = 1, F.N do
      local ang, rr, life, turn = flareAt(i, t)
      if (sin(ang) > 0) == front then
        local X, Z = PAD.x + rr * cos(ang), PAD.z + rr * sin(ang)
        local x, y, d = project(X, 0, Z)
        local grown = ease(life / 0.3)
        local high = size * (F.LOW + (F.HIGH - F.LOW) * rnd(i + turn * 1.9, 115) ^ 1.6) * (0.35 + 0.65 * grown) * (1 + 0.35 * life)
        local _, y2 = project(X, high, Z)
        if x and y2 then
          local k = ease(life / 0.18) * ease((1 - life) / 0.45) * a
          local hw = F.WIDE * (0.6 + 0.6 * rnd(i, 116)) * cam.F / d * 0.5
          y = y + hw * 0.08
          local seed, g = (i * 0.0613 + turn * 0.137) % 1, 1 - life
          for c = 1, 6 do
            local r, b = (c == 2 or c == 3 or c == 5), (c == 3 or c == 5 or c == 6)
            local p = fv[n + c]
            p[1], p[2], p[3], p[4] = r and x + hw or x - hw, b and y or y2, r and 1 or 0, b and 1 or 0
            p[5], p[6], p[8] = seed, g, k
          end
          n = n + 6
        end
      end
    end
    G2.setBlendMode("add")
    if n > 0 then
      fMesh:setVertices(fv, 1, n)
      fMesh:setDrawRange(1, n)
      s:send("time", t % 500)
      G2.setShader(s)
      G2.setColor(1, 1, 1, 1)
      G2.draw(fMesh)
      G2.setShader()
    end
    G2.setColor(1, 1, 1, 1)
    for i = 1, F.ARCS do
      local beat = t * (0.7 + 0.25 * i) + i * 0.37
      local f = beat % 1
      if f < 0.22 then
        local n0 = floor(beat)
        local a1 = 2 * pi * rnd(i, n0)
        local a2 = a1 + 0.5 + 0.6 * rnd(i + 9, n0)
        if (sin((a1 + a2) / 2) > 0) == front then
          local r1, r2 = PAD.r * (0.9 + 0.4 * rnd(i + 3, n0)), PAD.r * (0.9 + 0.4 * rnd(i + 5, n0))
          local x1, y1, d = project(PAD.x + r1 * cos(a1), 0.05, PAD.z + r1 * sin(a1))
          local x2, y2 = project(PAD.x + r2 * cos(a2), 0.05, PAD.z + r2 * sin(a2))
          -- (its shape struck again a few times while it lasts)
          if x1 and x2 then arc(G2, x1, y1, x2, y2, n0 * 7 + i + floor(f * 18) * 13, max(1, 0.035 * cam.F / d), (1 - f / 0.22) * a) end
        end
      end
    end
    G2.setBlendMode("alpha")
    return true
  end

  -- ------- round a giant's body

  -- three bands of it on tilted rings about (cx, cy), rx by ry px, `step` px apart: the half behind the
  -- body or in front of it, a bright head and a long thin tail
  D.RIBBON = { N = 3, LONG = 2.5, SEG = 26 }
  function D.ribbons(G2, cx, cy, rx, ry, step, t, a, front, seed)
    if a <= 0.01 or not stripReady() then return end
    local K = D.RIBBON
    G2.setBlendMode("add")
    G2.setColor(1, 1, 1, 1)
    for j = 1, K.N do
      local head = t * (1.25 + 0.28 * j) + j * 2.1 + (seed or 0)
      local wob = 0.85 + 0.15 * sin(t * 1.3 + j * 2)
      local tilt = (j - 2) * 0.16 + 0.05 * sin(t * 0.7 + j)
      local base = cy + (j - 2) * step + step * 0.25 * sin(t * 0.9 + j * 1.7)
      for pass = 1, 3 do
        -- (a soft edge out each side, then the bright thread along its middle)
        local n = 0
        for k = 0, K.SEG do
          local f = k / K.SEG
          local th = head - f * K.LONG
          local sn = sin(th)
          if (sn > 0) == front then
            local x0 = rx * wob * cos(th)
            local x, y = cx + x0, base + ry * wob * sn + x0 * tilt
            local depth = 0.6 + 0.4 * sn
            local w = ry * 0.34 * sin(min(1, f * 9) * pi / 2) * (1 - f) ^ 0.8 * (0.55 + 0.45 * depth)
            local fade = (1 - f) ^ 1.3 * (0.4 + 0.6 * depth) * a
            local r, g, b = 1, 0.14 + 0.3 * (1 - f) ^ 3, 0.3 + 0.35 * (1 - f) ^ 3
            if pass == 1 then put(n + 1, x, y - w, r, g, b, 0); put(n + 2, x, y, r, g, b, fade * 0.7)
            elseif pass == 2 then put(n + 1, x, y, r, g, b, fade * 0.7); put(n + 2, x, y + w, r, g, b, 0)
            else put(n + 1, x, y - w * 0.13, 1, 0.8, 0.88, fade); put(n + 2, x, y + w * 0.13, 1, 0.8, 0.88, fade) end
            n = n + 2
          elseif n > 0 then
            stripDraw(G2, n)
            n = 0
          end
        end
        stripDraw(G2, n)
      end
    end
    G2.setBlendMode("alpha")
  end

  -- n sparks rising off a body w by h px whose feet are at (x, y), `px` a spark's size
  function D.embers(G2, x, y, w, h, n, t, a, px, seed)
    if a <= 0.01 then return end
    images()
    G2.setBlendMode("add")
    seed = seed or 0
    for pass = 1, 2 do
      for i = 1, n do
        local u = (rnd(i + seed, 51) + t * (0.16 + 0.2 * rnd(i, 52))) % 1
        local ex = x + (rnd(i, 53) - 0.5) * w * (1.15 - 0.3 * u) + sin(t * (1.2 + rnd(i, 55)) + i * 1.9) * w * 0.05 * u
        local ey = y - u * h * 1.15
        local k = min(1, u * 8) * (1 - u) ^ 0.8 * (0.65 + 0.35 * sin(t * 13 + i * 2.7)) * a
        local s = px * (0.6 + 0.9 * rnd(i, 54)) * (1 - 0.5 * u)
        if pass == 1 then
          G2.setColor(1, 0.12 + 0.25 * rnd(i, 56), 0.3, k * 0.6)
          G2.draw(soft, ex, ey, 0, s * 4 / 16, s * 5 / 16, 16, 16)
        else
          G2.setColor(1, 0.8, 0.85, k)
          G2.draw(soft, ex, ey, 0, s * 1.1 / 16, s * 1.7 / 16, 16, 16)
        end
      end
    end
    G2.setBlendMode("alpha")
  end

  -- ------- rocks

  local rk = { 0, 0, 0, 1 }
  -- a rock r px out from (x, y), its cut from `seed`, turned a1 about its upright and a2 toward the eye
  function D.rock(G2, x, y, r, seed, a1, a2, cr, cg, cb, a, flat)
    local s = shader("rock")
    if not s then return false end
    images()
    rk[1], rk[2], rk[3], rk[4] = seed % 23, a1 % (2 * pi), a2 % (2 * pi), flat or 1
    s:send("rock", rk)
    G2.setShader(s)
    G2.setColor(cr, cg, cb, a or 1)
    G2.draw(texel, x - r * 1.12, y - r * 1.12, 0, r * 2.24, r * 2.24)
    G2.setShader()
    return true
  end

  -- ------- fissures

  D.CRACK = { LIP = { 0.72, 0.33, 0.38 }, NEAR = { 0.42, 0.17, 0.22 }, WALL = { 0.2, 0.06, 0.09 }, GLOW = { 1, 0.22, 0.42 } }
  local MAXP = 40
  local lx, ly, rx_, ry_, up = {}, {}, {}, {}, {}
  -- between the two projected edges: off -1 its far edge .. 1 its near one (beyond: outside it)
  local function between(G2, n, o1, o2, c, a1, a2)
    for k = 1, n do
      local mx, my = (lx[k] + rx_[k]) / 2, (ly[k] + ry_[k]) / 2
      local hx, hy = (rx_[k] - lx[k]) / 2, (ry_[k] - ly[k]) / 2
      put(k * 2 - 1, mx + hx * o1, my + hy * o1, c[1], c[2], c[3], a1)
      put(k * 2, mx + hx * o2, my + hy * o2, c[1], c[2], c[3], a2)
    end
    stripDraw(G2, n * 2)
  end
  local BLACK = { 0.02, 0.005, 0.01 }
  -- the crust standing up along one edge: lit along its broken top, dark at its foot
  local function ridge(G2, m, ex, ey, high, c, c0, a)
    for k = 1, m do
      put(k * 2 - 1, ex[k], ey[k] + 1, c0[1], c0[2], c0[3], a)
      put(k * 2, ex[k], ey[k] - up[k] * high, c[1], c[2], c[3], a)
    end
    stripDraw(G2, m * 2)
  end
  -- pts: x, z, half width, how far along (0..1), four numbers a point, n points; open as far as `upto`,
  -- narrowing to its head; a its strength, glow the light down in it
  function D.crack(G2, pts, n, upto, a, glow)
    if a <= 0.01 or not stripReady() then return end
    local m = 0
    for k = 1, min(n, MAXP) do
      local o = (k - 1) * 4
      if pts[o + 4] > upto then break end
      local p0, p1 = max(0, k - 2) * 4, min(n - 1, k) * 4
      local dx, dz = pts[p1 + 1] - pts[p0 + 1], pts[p1 + 2] - pts[p0 + 2]
      local l = sqrt(dx * dx + dz * dz) + 1e-6
      local w = pts[o + 3] * ease((upto - pts[o + 4]) / 0.14 + 0.05)
      local nx, nz = -dz / l * w, dx / l * w
      if nz < 0 then nx, nz = -nx, -nz end   -- (the right-hand edge is the nearer one)
      local ax, ay, ad = project(pts[o + 1] - nx, 0.02, pts[o + 2] - nz)
      local bx, by = project(pts[o + 1] + nx, 0.02, pts[o + 2] + nz)
      if not (ax and bx) then break end
      m = m + 1
      -- (seen from near the ground a flat gap is a hair's breadth: kept open on screen, and its edges
      -- stand up by `up`, broken unevenly)
      local tall = w * cam.F / ad
      if by - ay < tall * 0.5 then by = ay + tall * 0.5 end
      lx[m], ly[m], rx_[m], ry_[m] = ax, ay, bx, by
      up[m] = tall * (k % 2 == 0 and 0.75 or 0.25) * (0.55 + 0.9 * rnd(k, pts[1] * 3 + pts[2]))
    end
    if m < 2 then return end
    local C = D.CRACK
    G2.setColor(1, 1, 1, 1)
    -- the crust broken up along both lips, the gap, its far wall lit from below
    between(G2, m, 1, 3.2, BLACK, 0.5 * a, 0)
    between(G2, m, -1, 1.1, BLACK, 0.97 * a, 0.97 * a)
    ridge(G2, m, lx, ly, 1, C.LIP, C.WALL, a)
    if glow and glow > 0.01 then
      G2.setBlendMode("add")
      between(G2, m, -2.4, 0, C.GLOW, 0, 0.35 * a * glow)
      between(G2, m, 0, 2.4, C.GLOW, 0.35 * a * glow, 0)
      between(G2, m, -0.9, 0.2, C.GLOW, 0, a * glow)
      between(G2, m, 0.2, 1.1, C.GLOW, a * glow, 0)
      -- its light standing up out of it
      for k = 1, m do
        local mx, my = (lx[k] + rx_[k]) / 2, (ly[k] + ry_[k]) / 2
        local hh = up[k] * 2.6 + (ry_[k] - ly[k]) * 4
        -- (none at its two ends, so it never stops at an edge)
        local e = sin(pi * (k - 1) / (m - 1))
        put(k * 2 - 1, mx, my, 1, 0.34, 0.55, 0.75 * a * glow * e)
        put(k * 2, mx, my - hh, 1, 0.1, 0.4, 0)
      end
      stripDraw(G2, m * 2)
      G2.setBlendMode("alpha")
    end
    ridge(G2, m, rx_, ry_, 0.6, C.NEAR, BLACK, a)
  end

  local arm = {}
  -- the ground broken at (X, Z), R metres out: ARMS fissures from its middle, a fork off some, pieces of
  -- a ring between them
  D.STAR = { ARMS = 8 }
  function D.star(G2, X, Z, R, seed, grow, a, glow)
    local N = D.STAR.ARMS
    for j = 1, N do
      local th = 2 * pi * (j + 0.55 * (rnd(seed, j) - 0.5)) / N
      local long = R * (0.6 + 0.6 * rnd(seed, j + 20))
      for s = 0, 7 do
        local f = s / 7
        local jag = (rnd(seed + j, s) - 0.5) * 0.22 * long * (s > 0 and 1 or 0)
        local o = s * 4
        arm[o + 1] = X + cos(th) * long * f - sin(th) * jag
        arm[o + 2] = Z + sin(th) * long * f + cos(th) * jag
        arm[o + 3] = R * 0.095 * (1 - f) ^ 0.8 * (0.6 + 0.8 * rnd(seed + j, s + 40)) + 0.004
        arm[o + 4] = f
      end
      D.crack(G2, arm, 8, grow * 1.15, a, glow)
      if rnd(seed, j + 60) > 0.35 then
        -- (a piece of a ring from this arm toward the next, thin at both ends)
        local rr, span = long * (0.4 + 0.25 * rnd(seed, j + 70)), 2 * pi / N * (0.6 + 0.4 * rnd(seed, j + 80))
        for s = 0, 5 do
          local f = s / 5
          local ro = rr * (1 + (rnd(seed + j, s + 90) - 0.5) * 0.24)
          local o = s * 4
          arm[o + 1], arm[o + 2] = X + cos(th + span * f) * ro, Z + sin(th + span * f) * ro
          arm[o + 3], arm[o + 4] = R * 0.03 * sin(pi * (0.12 + 0.76 * f)), 0.4 + 0.6 * f
        end
        D.crack(G2, arm, 6, grow * 1.15, a, glow and glow * 0.6)
      end
    end
  end

  return D
end
