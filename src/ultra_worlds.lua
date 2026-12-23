-- The Ultra Beasts' seven worlds, each painted for the game's own battle (src/ultra_world.lua puts
-- them together; src/ultra_ambient.lua moves over them): a SKY picture - the world's sky, its light
-- and its far scenery standing on a horizon HORIZON of the way down, the ground under it fading
-- into the HAZE - and a GROUND tile (seamless, both ways) for the floor, each a fragment shader run
-- once into a canvas. WoobleView's 3D scene stands the battle on the tiled floor before the sky
-- picture; without it the two make the flat wallpaper.
--   Ultra Deep Sea   a nebula over a shelf of glass plates, white-veined, flecked with light
--   Ultra Jungle     a blue sky, an erupting volcano, ridges, a lake, palms on the skyline
--   Ultra Forest     a misty moss forest, light shafts through it, jagged rock spires
--   Ultra Plant      a night storm, lightning, ruined rings, a plain glittering with crystal
--   Ultra Ruin       a ruined city against a low sun, a broken overpass, dust in the light
--   Ultra Crater     a pale smoky sky, smoke columns rising, dead trees and arching roots
--   Ultra Desert     a deep blue sky, icy peaks, crystal stones on stacks, needle spires
-- Every shape and colour is drawn here (no picture files): the concept art was a reference only.
-- A world with a backdrop (data/ultra_backdrops.lua: Wooble's pictures, baked by
-- tools/ultra_backdrops.py) shows those instead; its shaders stay as the fallback.
--   WW = makeUltraWorlds(backdrops)
--   WW.WORLDS[world] = { haze, light, shadow, sky = GLSL, ground = GLSL, backdrop = { sky, ground,
--     haze, light, horizon } or nil }

return function(backdrops)
  local WW = {}
  -- (the horizon's height in the sky picture: WoobleView shows its top band, the floor dissolving
  -- into it a third of the way down the view)
  WW.HORIZON = 0.40

  -- the shared GLSL: hashes and value noise (plain and periodic, for the tiles), fbm, voronoi
  WW.PRELUDE = [==[
    uniform vec2 size;
    uniform float seed;
    // (small multipliers first: big products lose a float's fraction, and the noise goes blocky)
    float hash(vec2 p) {
      vec3 p3 = fract(vec3(p.xyx + seed * 17.0) * 0.1031);
      p3 += dot(p3, p3.yzx + 33.33);
      return fract((p3.x + p3.y) * p3.z);
    }
    float noise(vec2 p) {
      vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
      return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
                 mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
    }
    float fbm(vec2 p) {
      float v = 0.0; float a = 0.5;
      for (int i = 0; i < 6; i++) { v += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
      return v;
    }
    float fbm3(vec2 p) {
      float v = 0.0; float a = 0.5;
      for (int i = 0; i < 3; i++) { v += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
      return v / 0.875;
    }
    float f1(float x, float k) { return fbm(vec2(x, k * 7.13)); }
    // (periodic: P cells across the tile, P whole)
    float hashp(vec2 i, float P) { return hash(mod(i, P)); }
    float noisep(vec2 p, float P) {
      vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
      return mix(mix(hashp(i, P), hashp(i + vec2(1.0, 0.0), P), f.x),
                 mix(hashp(i + vec2(0.0, 1.0), P), hashp(i + vec2(1.0, 1.0), P), f.x), f.y);
    }
    float fbmp(vec2 uv, float P) {
      float v = 0.0; float a = 0.5;
      for (int i = 0; i < 5; i++) { v += a * noisep(uv * P, P); P *= 2.0; a *= 0.5; }
      return v;
    }
    // voronoi: (nearest, second nearest, the nearest cell's hash); vor periodic over P cells
    vec3 vorp(vec2 uv, float P) {
      vec2 p = uv * P; vec2 i = floor(p); vec2 f = fract(p);
      float d1 = 8.0; float d2 = 8.0; float id = 0.0;
      for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
          vec2 b = vec2(float(x), float(y));
          vec2 c = mod(i + b, P);
          vec2 o = vec2(hash(c + 3.1), hash(c + 17.3)) * 0.85 + 0.075;
          vec2 r = b + o - f;
          float d = dot(r, r);
          if (d < d1) { d2 = d1; d1 = d; id = hash(c + 5.7); } else if (d < d2) { d2 = d; }
        }
      }
      return vec3(sqrt(d1), sqrt(d2), id);
    }
    vec3 vor(vec2 p) { return vorp(p / 4096.0, 4096.0); }
    // a silhouette's edge, anti-aliased: 1 under the line `top` (y down)
    float under(float y, float top, float px) { return smoothstep(top - px, top + px, y); }
    // distance from p to the segment a-b
    float seg(vec2 p, vec2 a, vec2 b) {
      vec2 pa = p - a; vec2 ba = b - a;
      float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
      return length(pa - ba * h);
    }
    // inside the triangle a, b, c (any winding), softened by px
    float tri(vec2 p, vec2 a, vec2 b, vec2 c, float px) {
      float e0 = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
      float e1 = (c.x - b.x) * (p.y - b.y) - (c.y - b.y) * (p.x - b.x);
      float e2 = (a.x - c.x) * (p.y - c.y) - (a.y - c.y) * (p.x - c.x);
      float s = sign(e0 + e1 + e2);
      float m = min(min(e0 * s / length(b - a), e1 * s / length(c - b)), e2 * s / length(a - c));
      return smoothstep(-px, px, m);
    }
  ]==]

  -- the sky picture's frame: uv (0..1, y down), q (x by the aspect), H the horizon, px a pixel
  local SKY_HEAD = [==[
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec2 uv = sc / size;
      float A = size.x / size.y;
      vec2 q = vec2(uv.x * A, uv.y);
      float H = 0.40;
      float px = 1.5 / size.y;
      vec3 col;
  ]==]
  -- the ground under the horizon in the sky picture: its colour fading into the haze (WoobleView's
  -- floor dissolves over it)
  local function skyFoot(haze, ground)
    return ([==[
      if (uv.y > H) {
        float d = uv.y - H;
        vec3 g = mix(vec3(%s), vec3(%s), smoothstep(0.0, 0.25, d));
        col = mix(col, g, smoothstep(0.0, 0.012, d));
      }
      return vec4(clamp(col, 0.0, 1.0), 1.0) * color;
    }
    ]==]):format(haze, ground)
  end
  local TILE_HEAD = [==[
    vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
      vec2 uv = sc / size;
      vec3 col;
  ]==]
  local TILE_FOOT = [==[
      return vec4(clamp(col, 0.0, 1.0), 1.0) * color;
    }
  ]==]

  WW.WORLDS = {}

  -- ------- Ultra Deep Sea: a nebula over a shelf of glass plates
  WW.WORLDS.deep_sea = {
    haze = { 0.2, 0.18, 0.38 }, light = { 0.86, 0.86, 1 }, shadow = { 0.08, 0.05, 0.18 },
    sky = SKY_HEAD .. [==[
      col = mix(vec3(0.012, 0.016, 0.06), vec3(0.07, 0.07, 0.21), smoothstep(0.0, 0.42, uv.y));
      // the nebula: billows, deep blue, their rims lit lilac from above
      vec2 w = q * vec2(1.9, 3.2) + vec2(fbm(q * 1.2 + 3.0) * 1.3, fbm(q * 1.1 + 9.0) * 0.5);
      float c = fbm(w);
      float c2 = fbm(w + vec2(0.035, -0.06));
      float dens = smoothstep(0.42, 0.8, c);
      float rim = clamp((c - c2) * 7.0, 0.0, 1.0);
      vec3 cloud = mix(vec3(0.06, 0.09, 0.28), vec3(0.2, 0.3, 0.64), smoothstep(0.5, 0.86, c));
      cloud = mix(cloud, vec3(0.6, 0.64, 0.9), rim * dens * 0.85);
      col = mix(col, cloud, dens * (0.5 + 0.5 * smoothstep(0.02, 0.3, uv.y)));
      // stars where the cloud is thin
      float st = hash(floor(sc * 0.5));
      col += vec3(0.75, 0.82, 1.0) * step(0.9984, st) * (1.0 - dens) * (0.5 + 0.5 * hash(floor(sc * 0.5) + 2.0));
      // two faint beams of light crossing from the left
      for (int k = 0; k < 2; k++) {
        float fk = float(k);
        float yb = 0.25 + fk * 0.06 + uv.x * (0.04 + 0.03 * fk);
        float b = exp(-pow((uv.y - yb) / (0.0035 + 0.003 * fk), 2.0));
        col += vec3(0.4, 0.45, 0.66) * b * 0.28 * (1.0 - uv.x * 0.9);
      }
      // the drifting flecks: green-teal lit leaves and dark flakes
      vec2 cell = floor(q * vec2(26.0, 26.0));
      vec2 fq = fract(q * vec2(26.0, 26.0)) - 0.5;
      float hc = hash(cell + 41.0);
      if (hc > 0.965 && uv.y < 0.36) {
        float an = hash(cell + 7.0) * 6.283;
        vec2 r = mat2(cos(an), -sin(an), sin(an), cos(an)) * (fq - (vec2(hash(cell + 1.0), hash(cell + 2.0)) - 0.5) * 0.5);
        float e = length(r * vec2(1.0, 2.6));
        float m = smoothstep(0.16, 0.1, e);
        if (hc > 0.985) col = mix(col, vec3(0.3, 0.95, 0.7), m * 0.8) + vec3(0.1, 0.4, 0.3) * smoothstep(0.5, 0.0, e) * 0.35;
        else col = mix(col, vec3(0.01, 0.01, 0.03), m * 0.9);
      }
      // the shelf: glass plates broken in terraces along the skyline, higher to the right
      float top = H - 0.045 - 0.075 * smoothstep(0.2, 0.8, uv.x) * (0.55 + 0.45 * f1(uv.x * 3.0, 1.0))
                - 0.03 * f1(uv.x * 12.0, 2.0) + 0.01 * step(0.5, fract(uv.x * 7.0 + f1(uv.x * 2.0, 3.0)));
      float m = under(uv.y, top, px);
      if (m > 0.0) {
        vec2 g = vec2(q.x * 7.0, (uv.y - top) * 34.0 + q.x * 1.5);
        vec3 v = vor(g);
        float edge = 1.0 - smoothstep(0.015, 0.075, v.y - v.x);
        vec3 glass = mix(vec3(0.3, 0.27, 0.52), vec3(0.62, 0.57, 0.84), v.z * 0.55 + 0.45 * fbm3(g * 0.6));
        glass *= 0.72 + 0.4 * smoothstep(top + 0.035, top, uv.y);
        glass = mix(glass, vec3(0.86, 0.86, 1.0), edge * 0.75);
        float sp = hash(floor(g * 4.0));
        glass += step(0.965, sp) * mix(vec3(0.15, 0.6, 1.0), vec3(0.75, 0.25, 1.0), hash(floor(g * 4.0) + 3.0)) * 0.9;
        // (the shelf's lit lip, and its face darker into the distance haze)
        glass += vec3(0.5, 0.5, 0.7) * exp(-(uv.y - top) / 0.003) * 0.6;
        glass = mix(glass, vec3(0.2, 0.18, 0.38), 0.25);
        col = mix(col, glass, m);
      }
      ]==] .. skyFoot("0.2, 0.18, 0.38", "0.36, 0.32, 0.6"),
    ground = TILE_HEAD .. [==[
      vec3 v = vorp(uv, 6.0);
      float edge = 1.0 - smoothstep(0.012, 0.06, v.y - v.x);
      float bevel = smoothstep(0.03, 0.2, v.y - v.x);
      float n = fbmp(uv, 8.0);
      col = mix(vec3(0.3, 0.27, 0.52), vec3(0.6, 0.55, 0.82), v.z * 0.5 + n * 0.5);
      col *= 0.78 + 0.28 * bevel;
      // (veins through the glass, and its cracks white)
      float vein = smoothstep(0.48, 0.5, fbmp(uv + vec2(v.z), 12.0)) * smoothstep(0.52, 0.5, fbmp(uv + vec2(v.z), 12.0));
      col = mix(col, vec3(0.8, 0.8, 0.98), vein * 0.35);
      col = mix(col, vec3(0.9, 0.9, 1.0), edge * 0.85);
      vec2 sc2 = floor(uv * 96.0);
      float sp = hashp(sc2, 96.0);
      col += step(0.975, sp) * mix(vec3(0.1, 0.55, 1.0), vec3(0.8, 0.25, 1.0), hashp(sc2 + 7.0, 96.0)) * 0.85;
      ]==] .. TILE_FOOT,
  }

  -- ------- Ultra Jungle: a blue sky, an erupting volcano, ridges, a lake, palms
  WW.WORLDS.jungle = {
    haze = { 0.7, 0.78, 0.84 }, light = { 1, 0.97, 0.9 }, shadow = { 0.08, 0.1, 0.04 },
    sky = SKY_HEAD .. [==[
      col = mix(vec3(0.22, 0.46, 0.84), vec3(0.72, 0.84, 0.93), smoothstep(0.0, 0.4, uv.y));
      // the clouds: heaped, sunlit tops, blue-grey undersides
      vec2 cw = q * vec2(2.6, 5.0) + vec2(fbm(q * 2.0) * 0.6, 0.0);
      float c = fbm(cw) * smoothstep(0.02, 0.12, uv.y) * smoothstep(0.34, 0.16, uv.y);
      float cu = fbm(cw + vec2(0.0, 0.05));
      float cm = smoothstep(0.34, 0.52, c);
      vec3 cl = mix(vec3(0.62, 0.68, 0.78), vec3(1.0, 1.0, 0.98), clamp((c - cu) * 5.0 + 0.55, 0.0, 1.0));
      col = mix(col, cl, cm * 0.92);
      // far ridges, blue in the haze
      float r1 = H - 0.035 - 0.05 * f1(uv.x * 4.0, 11.0);
      col = mix(col, mix(vec3(0.42, 0.52, 0.66), col, 0.4), under(uv.y, r1, px));
      // the volcano: a long concave cone, its crater glowing, lava down its gullies
      float cx = 0.66;
      float peak = 0.2;
      float dx = abs(uv.x - cx);
      float s = clamp((dx - 0.022) / 0.3, 0.0, 1.0);
      float vt = H - (H - peak) * pow(1.0 - s, 2.2) + 0.006 * f1(uv.x * 40.0, 12.0) * s;
      float vm = under(uv.y, vt, px) * step(dx, 0.3);
      if (vm > 0.0) {
        float gully = fbm(vec2((uv.x - cx) * 70.0 / (0.2 + s), uv.y * 5.0));
        vec3 rock = mix(vec3(0.36, 0.28, 0.3), vec3(0.6, 0.48, 0.46), gully);
        rock *= 0.85 + 0.3 * step(cx, uv.x);
        rock = mix(rock, vec3(0.52, 0.56, 0.68), 0.3 + 0.4 * smoothstep(0.15, 0.4, uv.y));
        float lava = smoothstep(0.72, 0.86, fbm(vec2((uv.x - cx) * 55.0 / (0.25 + s), uv.y * 7.0 + 3.0)))
                   * pow(1.0 - s, 2.0) * smoothstep(0.3, 0.14, uv.y);
        rock = mix(rock, vec3(1.0, 0.36, 0.08), lava);
        rock += vec3(1.0, 0.45, 0.12) * lava * 0.6;
        col = mix(col, rock, vm);
      }
      col += vec3(1.0, 0.55, 0.18) * exp(-(pow((uv.x - cx) * 30.0, 2.0) + pow((uv.y - peak) * 55.0, 2.0))) * 0.9;
      // the plume: ash billowing up from the crater, leaning away, lit orange at its foot
      if (uv.y < peak + 0.01) {
        float up = peak - uv.y;
        float pcx = cx + up * 0.7 + 0.012 * sin(up * 30.0);
        float pw = 0.016 + up * 0.45;
        float pd = fbm(q * vec2(7.0, 6.0) + vec2(0.0, up * 3.0)) * exp(-pow((uv.x - pcx) / pw, 2.0));
        float pm = smoothstep(0.18, 0.42, pd);
        vec3 ash = mix(vec3(0.17, 0.15, 0.15), vec3(0.42, 0.4, 0.4), smoothstep(0.3, 0.6, pd));
        ash = mix(ash, vec3(0.85, 0.42, 0.16), exp(-up / 0.03) * 0.7);
        col = mix(col, ash, pm * 0.95);
      }
      // a lake in the haze, left
      float lake = step(uv.y, H) * step(H - 0.012, uv.y) * smoothstep(0.42, 0.3, uv.x);
      col = mix(col, vec3(0.78, 0.88, 0.94) + 0.06 * sin(uv.x * 900.0), lake * 0.8);
      // green hills on the skyline
      float hl = H - 0.012 - 0.022 * f1(uv.x * 9.0, 13.0) * (0.6 + 0.4 * smoothstep(0.45, 0.2, abs(uv.x - 0.5)));
      col = mix(col, vec3(0.16, 0.3, 0.16), under(uv.y, hl, px));
      // palms: curved trunks, fronds drooping, feathered
      for (int k = 0; k < 5; k++) {
        float fk = float(k);
        float x0 = fk < 2.5 ? 0.06 + fk * 0.08 + 0.02 * hash(vec2(fk, 1.0)) : 0.78 + (fk - 3.0) * 0.09;
        float ht = 0.12 + 0.07 * hash(vec2(fk, 2.0));
        float lean = (hash(vec2(fk, 3.0)) - 0.5) * 0.05;
        vec2 base = vec2(x0 * A, H + 0.005);
        vec2 crown = vec2((x0 + lean) * A, H - ht);
        if (abs(q.x - crown.x) > 0.16 || uv.y > H + 0.01 || uv.y < crown.y - 0.08) continue;
        float t = clamp((base.y - uv.y) / (base.y - crown.y), 0.0, 1.0);
        float tx = base.x + (crown.x - base.x) * pow(t, 1.6);
        float trunk = smoothstep(0.004, 0.0025, abs(q.x - tx)) * step(crown.y, uv.y) * step(uv.y, base.y);
        float fr = 0.0;
        for (int j = 0; j < 7; j++) {
          float a = (float(j) / 7.0) * 6.283 + hash(vec2(fk, float(j))) * 0.6;
          vec2 dir = vec2(cos(a), sin(a) * 0.45 - 0.35);
          vec2 p0 = crown;
          for (int g = 0; g < 4; g++) {
            float t0 = float(g) / 4.0; float t1 = float(g + 1) / 4.0;
            vec2 a0 = crown + dir * t0 * 0.085 + vec2(0.0, t0 * t0 * 0.06);
            vec2 a1 = crown + dir * t1 * 0.085 + vec2(0.0, t1 * t1 * 0.06);
            float d = seg(q, a0, a1);
            float wd = 0.006 * (1.0 - t1 * 0.7) * (0.6 + 0.4 * abs(sin(length(q - crown) * 300.0)));
            fr = max(fr, smoothstep(wd, wd * 0.5, d));
          }
        }
        vec3 palm = trunk > fr ? vec3(0.2, 0.17, 0.12) : vec3(0.1, 0.2, 0.09);
        col = mix(col, mix(palm, vec3(0.42, 0.52, 0.6), 0.18), max(trunk, fr) * 0.95);
      }
      ]==] .. skyFoot("0.7, 0.78, 0.84", "0.3, 0.34, 0.22"),
    ground = TILE_HEAD .. [==[
      float n = fbmp(uv, 6.0);
      col = mix(vec3(0.24, 0.17, 0.11), vec3(0.38, 0.28, 0.18), n);
      float moss = smoothstep(0.5, 0.62, fbmp(uv + 0.3, 4.0));
      col = mix(col, mix(vec3(0.18, 0.34, 0.1), vec3(0.32, 0.48, 0.16), fbmp(uv, 24.0)), moss);
      // (leaf litter and pebbles: small cells, some leaves, some stones)
      vec3 v = vorp(uv, 48.0);
      float inner = smoothstep(0.05, 0.14, v.y - v.x);
      float leaf = step(0.8, v.z) * inner;
      col = mix(col, mix(vec3(0.4, 0.3, 0.13), vec3(0.28, 0.38, 0.13), fract(v.z * 7.0)), leaf * 0.55);
      float peb = step(v.z, 0.05) * inner;
      col = mix(col, vec3(0.42, 0.38, 0.33) * (0.85 + 0.3 * fract(v.z * 31.0)), peb * 0.8);
      // (roots across it, dark)
      float root = smoothstep(0.02, 0.0, abs(fbmp(uv * vec2(1.0, 1.0) + 2.0, 3.0) - 0.5));
      col = mix(col, vec3(0.16, 0.11, 0.07), root * 0.7);
      ]==] .. TILE_FOOT,
  }

  -- ------- Ultra Forest: mist, moss, light shafts, jagged rock spires
  WW.WORLDS.forest = {
    haze = { 0.66, 0.76, 0.6 }, light = { 0.95, 1, 0.9 }, shadow = { 0.08, 0.14, 0.06 },
    sky = SKY_HEAD .. [==[
      col = mix(vec3(0.46, 0.58, 0.4), vec3(0.7, 0.8, 0.64), smoothstep(0.0, 0.4, uv.y));
      // the light from the canopy's gap, up and right
      col += vec3(0.5, 0.55, 0.38) * exp(-length((q - vec2(0.62 * A, 0.0)) * vec2(1.2, 2.2)) * 2.4);
      // three depths of trunks, mossy, the near ones darkest, each lit on its right edge
      for (int L = 0; L < 3; L++) {
        float fl = float(L);
        float freq = 9.0 - fl * 2.5;
        float cx = q.x * freq + fl * 3.7;
        float ci = floor(cx);
        float has = step(0.35 + fl * 0.1, hash(vec2(ci, fl)));
        float wob = (fbm3(vec2(ci, uv.y * 3.0 + fl)) - 0.5) * 0.25;
        float off = fract(cx) - (0.3 + 0.4 * hash(vec2(ci, fl + 9.0))) - wob;
        float tw = (0.05 + 0.08 * hash(vec2(ci, fl + 4.0))) * (1.0 + fl * 0.3) * (1.0 + 0.6 * smoothstep(0.25, 0.4, uv.y));
        float tm = has * smoothstep(tw, tw * 0.7, abs(off)) * step(uv.y, H + 0.02);
        vec3 moss = mix(vec3(0.24, 0.34, 0.18), vec3(0.42, 0.52, 0.28), fbm3(vec2(cx * 3.0, uv.y * 30.0)));
        moss *= 0.75 + 0.45 * smoothstep(-tw, tw, off);
        vec3 far = vec3(0.6, 0.7, 0.55);
        vec3 tc2 = mix(moss, far, 0.65 - fl * 0.28);
        col = mix(col, tc2, tm);
        // (a branch or two leaving it, hanging)
        float by = 0.08 + 0.18 * hash(vec2(ci, fl + 2.0));
        float bx = (ci + 0.5 + 0.4 * sign(hash(vec2(ci, fl + 5.0)) - 0.5)) / freq;
        float bd = seg(vec2(cx / freq, uv.y), vec2((ci + 0.5) / freq, by), vec2(bx + 0.06 / freq, by - 0.05));
        col = mix(col, tc2, has * smoothstep(0.006, 0.003, bd) * (0.6 + 0.2 * fl));
      }
      // the canopy over it all, leaves in dark heaps with light through the gaps
      float can = fbm(q * vec2(5.0, 9.0)) * smoothstep(0.16, 0.0, uv.y);
      col = mix(col, vec3(0.16, 0.24, 0.12), smoothstep(0.32, 0.5, can));
      // the spires: tall jagged rock, broken edges, strata across, moss on the ledges, the lit side
      // toward the light
      for (int k = 0; k < 4; k++) {
        float fk = float(k);
        float x0 = 0.3 + fk * 0.17 + 0.05 * hash(vec2(fk, 31.0));
        float ht = 0.14 + 0.11 * hash(vec2(fk, 33.0));
        float t = clamp((H - uv.y) / ht, 0.0, 1.0);
        float base = (0.022 + 0.018 * hash(vec2(fk, 32.0)));
        float lean = (hash(vec2(fk, 34.0)) - 0.4) * 0.03;
        // (each edge broken on its own: a ledge here, a notch there)
        float side = sign(uv.x - (x0 + lean * t));
        float jag = 0.007 * (noise(vec2(uv.y * 60.0, fk * 7.0 + side * 3.0)) - 0.5)
                  + 0.004 * (noise(vec2(uv.y * 220.0, fk * 5.0 + side)) - 0.5);
        float half_ = base * pow(1.0 - t, 1.15) + jag * (1.0 - t * 0.6);
        float xc = x0 + lean * t + 0.008 * (noise(vec2(t * 4.0, fk + 40.0)) - 0.5);
        float d = (uv.x - xc) / max(half_, 0.0005);
        float sm = smoothstep(0.0008, -0.0008, abs(uv.x - xc) - half_) * step(uv.y, H + 0.01) * step(t, 0.999);
        if (sm > 0.0) {
          vec3 rock = mix(vec3(0.17, 0.2, 0.18), vec3(0.42, 0.46, 0.4), smoothstep(-0.2, 0.9, d));
          float strata = fbm3(vec2(uv.x * 30.0, uv.y * 160.0 + fk));
          rock *= 0.8 + 0.35 * strata;
          float ledge = smoothstep(0.55, 0.7, noise(vec2(uv.y * 70.0, fk * 3.0)));
          rock = mix(rock, vec3(0.32, 0.46, 0.2), ledge * smoothstep(0.2, -0.6, d) * 0.7);
          rock = mix(rock, vec3(0.28, 0.42, 0.18), smoothstep(H - 0.04, H, uv.y) * 0.7);
          rock = mix(rock, vec3(0.62, 0.72, 0.56), 0.12 + 0.1 * fk + 0.25 * t);
          col = mix(col, rock, sm);
        }
      }
      // shafts of light down through it, leaning, breaking in the mist
      float sx = uv.x * A + uv.y * 0.55;
      float shafts = pow(max(0.0, sin(sx * 9.0 + fbm3(vec2(sx * 2.0, 1.0)) * 4.0)), 10.0) * fbm3(vec2(sx * 3.0, uv.y * 2.0));
      col += vec3(1.0, 1.0, 0.82) * shafts * 0.32 * smoothstep(0.42, 0.05, uv.y);
      // mist low down
      col = mix(col, vec3(0.7, 0.8, 0.64), smoothstep(H - 0.12, H, uv.y) * 0.55 * (0.7 + 0.3 * fbm3(q * vec2(3.0, 14.0))));
      ]==] .. skyFoot("0.66, 0.76, 0.6", "0.3, 0.4, 0.2"),
    ground = TILE_HEAD .. [==[
      float n = fbmp(uv, 6.0);
      col = mix(vec3(0.2, 0.32, 0.14), vec3(0.36, 0.5, 0.22), n);
      vec3 v = vorp(uv, 5.0);
      float stone = step(0.62, v.z) * smoothstep(0.03, 0.12, v.y - v.x);
      vec3 st = mix(vec3(0.38, 0.42, 0.34), vec3(0.55, 0.58, 0.5), fbmp(uv + v.z, 16.0));
      st = mix(st, vec3(0.3, 0.44, 0.18), smoothstep(0.55, 0.7, fbmp(uv, 20.0)));
      col = mix(col, st, stone);
      col = mix(col, col * 0.72, step(0.62, v.z) * (1.0 - smoothstep(0.03, 0.12, v.y - v.x)));
      // (damp hollows, small leaves)
      col *= 0.85 + 0.25 * fbmp(uv + 5.0, 3.0);
      vec3 l = vorp(uv, 64.0);
      col = mix(col, vec3(0.46, 0.52, 0.2), step(0.9, l.z) * smoothstep(0.04, 0.12, l.y - l.x) * 0.45);
      ]==] .. TILE_FOOT,
  }

  -- ------- Ultra Plant: a night storm over a plain of crystal, ruined rings
  WW.WORLDS.plant = {
    haze = { 0.13, 0.22, 0.36 }, light = { 0.72, 0.82, 1 }, shadow = { 0.02, 0.04, 0.1 },
    sky = SKY_HEAD .. [==[
      col = mix(vec3(0.02, 0.035, 0.09), vec3(0.11, 0.2, 0.34), smoothstep(0.0, 0.4, uv.y));
      // storm clouds, heavy, their edges lit blue
      vec2 cw = q * vec2(2.2, 4.0) + vec2(fbm(q * 1.5) * 0.8, 0.0);
      float c = fbm(cw);
      float c2 = fbm(cw + vec2(0.0, 0.06));
      float cm = smoothstep(0.38, 0.7, c) * smoothstep(0.34, 0.12, uv.y);
      vec3 cl = mix(vec3(0.05, 0.08, 0.16), vec3(0.3, 0.42, 0.62), clamp((c2 - c) * 5.0 + 0.3, 0.0, 1.0));
      col = mix(col, cl, cm);
      // lightning far off: three bolts down to the plain, a glow at each
      for (int k = 0; k < 3; k++) {
        float fk = float(k);
        float x0 = 0.32 + fk * 0.24 + 0.04 * hash(vec2(fk, 51.0));
        float y0 = 0.1 + 0.05 * hash(vec2(fk, 52.0));
        if (uv.y > y0 && uv.y < H) {
          float bx = x0 + 0.025 * (f1(uv.y * 9.0, 53.0 + fk) - 0.5) + 0.006 * (noise(vec2(uv.y * 90.0, fk)) - 0.5);
          float d = abs(uv.x - bx) * A;
          float k2 = 0.6 + 0.4 * hash(vec2(fk, 54.0));
          col += vec3(0.85, 0.92, 1.0) * smoothstep(0.0018, 0.0, d) * k2;
          col += vec3(0.3, 0.5, 1.0) * exp(-d / 0.008) * 0.35 * k2;
        }
        col += vec3(0.4, 0.6, 1.0) * exp(-length(vec2((uv.x - x0) * A, (uv.y - H) * 3.0)) / 0.03) * 0.5;
      }
      // mesas far off
      float me = H - 0.02 - 0.035 * smoothstep(0.45, 0.6, f1(uv.x * 5.0, 55.0));
      col = mix(col, vec3(0.06, 0.1, 0.18), under(uv.y, me, px));
      // the plain glittering with crystal to the skyline
      float band = smoothstep(H - 0.022, H, uv.y);
      vec2 gc = floor(sc / vec2(2.0, 1.0));
      float gl = step(0.985, hash(gc)) * band;
      col = mix(col, vec3(0.22, 0.4, 0.62), band * 0.7);
      col += vec3(0.7, 0.9, 1.0) * gl * (0.5 + 0.5 * hash(gc + 1.0));
      // the ruins: great rings half sunk, tilted, lit on their tops by the storm
      for (int k = 0; k < 2; k++) {
        float fk = float(k);
        vec2 c0 = vec2((0.12 + fk * 0.13) * A, H + 0.01 - fk * 0.01);
        vec2 rr = vec2(0.17 - fk * 0.06, 0.2 - fk * 0.07);
        float tilt = 0.35 - fk * 0.5;
        vec2 p = q - c0;
        p = mat2(cos(tilt), -sin(tilt), sin(tilt), cos(tilt)) * p;
        float e = length(p / rr) - 1.0;
        float th = 0.13 - fk * 0.03;
        float rm = smoothstep(th, th - 0.02, abs(e)) * step(uv.y, H + 0.005);
        if (rm > 0.0) {
          float ang = atan(p.y, p.x);
          vec3 ring = mix(vec3(0.07, 0.09, 0.14), vec3(0.16, 0.2, 0.28), fbm3(vec2(ang * 6.0, e * 9.0)));
          ring *= 0.8 + 0.4 * step(0.5, fract(ang * 5.0));
          ring += vec3(0.3, 0.45, 0.7) * smoothstep(-th, -th * 0.3, e) * smoothstep(0.0, -1.0, p.y / rr.y) * 0.5;
          ring = mix(ring, vec3(0.13, 0.22, 0.36), 0.3 * fk);
          col = mix(col, ring, rm);
        }
      }
      // crystals at the skyline, glowing cyan
      for (int k = 0; k < 7; k++) {
        float fk = float(k);
        float x0 = (0.42 + fk * 0.08 + 0.03 * hash(vec2(fk, 61.0))) * A;
        float ht = 0.02 + 0.03 * hash(vec2(fk, 62.0));
        float w = 0.008 + 0.006 * hash(vec2(fk, 63.0));
        float lean = (hash(vec2(fk, 64.0)) - 0.5) * 0.02;
        float m = tri(q, vec2(x0 - w, H + 0.004), vec2(x0 + w, H + 0.004), vec2(x0 + lean, H - ht), px);
        vec3 cr = mix(vec3(0.25, 0.65, 0.95), vec3(0.75, 0.95, 1.0), smoothstep(H, H - ht, uv.y));
        col = mix(col, cr, m);
        col += vec3(0.2, 0.55, 1.0) * exp(-length(vec2(q.x - x0, (uv.y - H + ht * 0.4) * 1.5)) / 0.035) * 0.3;
      }
      ]==] .. skyFoot("0.13, 0.22, 0.36", "0.08, 0.1, 0.16"),
    ground = TILE_HEAD .. [==[
      float n = fbmp(uv, 6.0);
      col = mix(vec3(0.07, 0.09, 0.14), vec3(0.16, 0.2, 0.28), n);
      vec3 v = vorp(uv, 7.0);
      float crack = 1.0 - smoothstep(0.0, 0.04, v.y - v.x);
      col = mix(col, vec3(0.03, 0.04, 0.07), crack * 0.8);
      col *= 0.85 + 0.3 * v.z;
      // (crystal shards breaking through, cyan, glowing round)
      vec3 s = vorp(uv, 16.0);
      float shard = step(0.86, s.z);
      float sm = shard * smoothstep(0.24, 0.12, s.x);
      col += vec3(0.15, 0.45, 0.85) * shard * smoothstep(0.55, 0.0, s.x) * 0.45;
      col = mix(col, mix(vec3(0.3, 0.7, 1.0), vec3(0.85, 0.97, 1.0), smoothstep(0.14, 0.0, s.x)), sm);
      vec2 gc = floor(uv * 128.0);
      col += vec3(0.6, 0.85, 1.0) * step(0.992, hashp(gc, 128.0)) * 0.8;
      ]==] .. TILE_FOOT,
  }

  -- ------- Ultra Ruin: a ruined city against a low sun
  WW.WORLDS.ruin = {
    haze = { 0.82, 0.66, 0.48 }, light = { 1, 0.9, 0.76 }, shadow = { 0.16, 0.09, 0.04 },
    sky = SKY_HEAD .. [==[
      vec2 sun = vec2(0.3 * A, 0.24);
      float sd = length((q - sun) * vec2(1.0, 1.4));
      col = mix(vec3(0.6, 0.42, 0.28), vec3(0.88, 0.7, 0.5), smoothstep(0.0, 0.4, uv.y));
      col = mix(col, vec3(1.0, 0.95, 0.82), exp(-sd / 0.16));
      col += vec3(1.0, 0.9, 0.7) * exp(-sd / 0.05) * 0.6;
      // the city: two depths of towers, broken, windows in rows; the far pale in the haze
      float bmask = 0.0;
      for (int L = 0; L < 2; L++) {
        float fl = float(L);
        float freq = 14.0 - fl * 6.0;
        float cx = uv.x * freq + fl * 2.3;
        float ci = floor(cx);
        float fx = fract(cx);
        float has = step(0.18, hash(vec2(ci, fl + 70.0)));
        float gap = 0.08 + 0.15 * hash(vec2(ci, fl + 71.0));
        float bt = H - (0.06 + 0.14 * hash(vec2(ci, fl + 72.0))) * (1.0 + fl * 0.5);
        bt += 0.02 * f1(uv.x * 60.0, fl + 73.0) * step(0.5, hash(vec2(ci, fl + 74.0)));
        float inB = has * step(gap, fx) * step(fx, 1.0 - gap * 0.5) * under(uv.y, bt, px);
        if (inB > 0.0) {
          vec2 win = vec2(fract((fx - gap) * 9.0 / (1.0 - gap)), fract((uv.y - bt) * (70.0 - fl * 25.0)));
          float wm = step(0.25, win.x) * step(win.x, 0.75) * step(0.3, win.y) * step(win.y, 0.8);
          vec3 wall = fl < 0.5 ? vec3(0.74, 0.58, 0.44) : vec3(0.26, 0.17, 0.12);
          vec3 wcol = fl < 0.5 ? vec3(0.9, 0.78, 0.6) : vec3(0.1, 0.06, 0.04);
          // (a lit edge toward the sun)
          wall += vec3(0.5, 0.32, 0.15) * smoothstep(gap + 0.05, gap, fx) * (1.0 - fl * 0.3) * step(uv.x, 0.32);
          wall = mix(wall, wcol, wm * (0.4 + 0.5 * hash(vec2(ci, floor((uv.y - bt) * 70.0)))));
          wall *= 0.85 + 0.25 * fbm3(vec2(cx * 8.0, uv.y * 40.0));
          col = mix(col, wall, inB);
          bmask = max(bmask, inB);
        }
      }
      // the overpass: a deck across the left, its trusses under, broken off
      float deck = step(0.13, uv.x) * step(uv.x, 0.58 + 0.02 * f1(uv.y * 80.0, 80.0));
      float dy = 0.2 + (uv.x - 0.3) * 0.02;
      float dm = deck * step(dy, uv.y) * step(uv.y, dy + 0.022);
      float truss = deck * step(dy + 0.022, uv.y) * step(uv.y, dy + 0.05)
                  * smoothstep(0.004, 0.002, abs(fract((uv.x * A + (uv.y - dy) * 1.0) * 14.0) - 0.5) / 14.0 * A * 4.0);
      col = mix(col, vec3(0.22, 0.14, 0.1), max(dm, truss * 0.9));
      col += vec3(0.6, 0.4, 0.2) * deck * step(dy, uv.y) * step(uv.y, dy + 0.003) * 0.6;
      // pillars under it
      for (int k = 0; k < 3; k++) {
        float px0 = 0.2 + float(k) * 0.14;
        float pm = step(abs(uv.x - px0) * A, 0.012) * step(dy + 0.02, uv.y) * step(uv.y, H);
        col = mix(col, vec3(0.3, 0.2, 0.14), pm);
      }
      // rays of the sun between the towers, and dust in the low air
      float ang = atan(q.y - sun.y, q.x - sun.x);
      float rays = pow(max(0.0, noise(vec2(ang * 18.0, 3.0))), 3.0) * (1.0 - bmask);
      col += vec3(1.0, 0.85, 0.6) * rays * 0.25 * exp(-sd / 0.5) * step(sun.y, q.y);
      col = mix(col, vec3(0.86, 0.68, 0.48), smoothstep(H - 0.1, H, uv.y) * 0.5 * (0.7 + 0.3 * fbm3(q * vec2(4.0, 16.0))));
      ]==] .. skyFoot("0.82, 0.66, 0.48", "0.42, 0.32, 0.24"),
    ground = TILE_HEAD .. [==[
      float n = fbmp(uv, 5.0);
      col = mix(vec3(0.34, 0.28, 0.23), vec3(0.5, 0.42, 0.34), n);
      // (slabs of concrete, cracked, stained)
      vec3 v = vorp(uv, 4.0);
      col *= 0.85 + 0.25 * v.z;
      float crack = 1.0 - smoothstep(0.0, 0.03, v.y - v.x);
      col = mix(col, vec3(0.12, 0.09, 0.07), crack * 0.85);
      float fine = smoothstep(0.012, 0.0, abs(fbmp(uv + 1.0, 8.0) - 0.5));
      col = mix(col, vec3(0.18, 0.14, 0.11), fine * 0.6);
      col = mix(col, vec3(0.26, 0.2, 0.15), smoothstep(0.55, 0.75, fbmp(uv + 3.0, 6.0)) * 0.5);
      // (rubble: chunks with their shadows)
      vec3 r = vorp(uv, 36.0);
      float chunk = step(0.86, r.z);
      float body = smoothstep(0.08, 0.16, r.y - r.x);
      col = mix(col, col * 0.62, chunk * (1.0 - body) * smoothstep(0.7, 0.3, r.x));
      col = mix(col, vec3(0.56, 0.48, 0.4) * (0.75 + 0.4 * fract(r.z * 23.0)), chunk * body);
      ]==] .. TILE_FOOT,
  }

  -- ------- Ultra Crater: a pale smoky sky, smoke columns, dead trees, arching roots
  WW.WORLDS.crater = {
    haze = { 0.86, 0.82, 0.68 }, light = { 1, 0.96, 0.86 }, shadow = { 0.14, 0.12, 0.06 },
    sky = SKY_HEAD .. [==[
      col = mix(vec3(0.74, 0.7, 0.6), vec3(0.93, 0.89, 0.76), smoothstep(0.0, 0.4, uv.y));
      col += vec3(0.18, 0.15, 0.06) * exp(-length((q - vec2(0.55 * A, 0.12)) * vec2(1.0, 1.8)) / 0.25);
      // warm haze drifting in bands
      col = mix(col, vec3(0.96, 0.86, 0.62), smoothstep(0.5, 0.7, fbm(q * vec2(2.0, 8.0))) * 0.25);
      // the smoke columns: dark plumes rising straight, billowing, thinning as they climb
      for (int k = 0; k < 5; k++) {
        float fk = float(k);
        float x0 = 0.06 + fk * 0.21 + 0.06 * hash(vec2(fk, 81.0));
        float up = H - uv.y;
        float pcx = x0 + up * (0.06 * (hash(vec2(fk, 82.0)) - 0.3)) + 0.008 * sin(up * 40.0 + fk);
        float pw = 0.008 + up * 0.06;
        float pd = fbm(vec2(q.x * 18.0, uv.y * 10.0 + fk * 5.0)) * exp(-pow((uv.x - pcx) / pw, 2.0));
        float pm = smoothstep(0.15, 0.4, pd) * smoothstep(0.02, 0.18, uv.y) * step(uv.y, H);
        vec3 smoke = mix(vec3(0.16, 0.15, 0.14), vec3(0.4, 0.38, 0.35), smoothstep(0.3, 0.6, pd));
        smoke = mix(smoke, col, smoothstep(0.25, 0.02, uv.y) * 0.6);
        col = mix(col, smoke, pm * (0.7 + 0.3 * hash(vec2(fk, 83.0))));
        col += vec3(1.0, 0.6, 0.25) * exp(-length(vec2((uv.x - x0) * A, (uv.y - H) * 2.0)) / 0.012) * 0.5;
      }
      // the crater's rim, olive and hazy
      float rim = H - 0.018 - 0.04 * f1(uv.x * 3.5, 84.0);
      col = mix(col, mix(vec3(0.46, 0.42, 0.3), col, 0.35), under(uv.y, rim, px));
      // dead trees: tall gnarled trunks leaning, broken off
      for (int k = 0; k < 3; k++) {
        float fk = float(k);
        float x0 = (fk < 1.5 ? 0.03 + fk * 0.07 : 0.9) * A;
        float ht = 0.2 + 0.1 * hash(vec2(fk, 85.0));
        float lean = (hash(vec2(fk, 86.0)) - 0.5) * 0.08;
        float t = clamp((H - uv.y) / ht, 0.0, 1.0);
        float tx = x0 + lean * t + 0.012 * (f1(t * 6.0, 87.0 + fk) - 0.5);
        float tw = 0.02 * (1.0 - t * 0.6) * (0.8 + 0.4 * f1(t * 20.0, 88.0));
        float tm = smoothstep(tw, tw * 0.8, abs(q.x - tx)) * step(uv.y, H + 0.01) * step(H - ht, uv.y);
        vec3 bark = mix(vec3(0.16, 0.12, 0.08), vec3(0.34, 0.26, 0.16), fbm3(vec2(q.x * 80.0, uv.y * 12.0)));
        bark *= 0.8 + 0.4 * smoothstep(-tw, tw, q.x - tx);
        col = mix(col, bark, tm);
      }
      // the roots: great arches rising out of the ground and back
      for (int k = 0; k < 4; k++) {
        float fk = float(k);
        vec2 c0 = vec2((0.38 + fk * 0.15 + 0.04 * hash(vec2(fk, 89.0))) * A, H + 0.01);
        vec2 rr = vec2(0.06 + 0.06 * hash(vec2(fk, 90.0)), 0.04 + 0.05 * hash(vec2(fk, 91.0)));
        vec2 p = (q - c0) / rr;
        float e = length(p) - 1.0;
        float th = 0.11 * (0.8 + 0.4 * hash(vec2(fk, 92.0)));
        float rm = smoothstep(th, th * 0.7, abs(e)) * step(uv.y, H + 0.005);
        vec3 bark = mix(vec3(0.2, 0.16, 0.1), vec3(0.4, 0.34, 0.2), fbm3(p * 8.0));
        bark *= 0.75 + 0.45 * smoothstep(0.0, -1.0, p.y);
        bark = mix(bark, vec3(0.75, 0.72, 0.6), 0.25);
        col = mix(col, bark, rm);
      }
      ]==] .. skyFoot("0.86, 0.82, 0.68", "0.44, 0.4, 0.28"),
    ground = TILE_HEAD .. [==[
      float n = fbmp(uv, 5.0);
      col = mix(vec3(0.38, 0.34, 0.22), vec3(0.56, 0.5, 0.34), n);
      // (dry cracked earth, moss in the cracks, ash lying)
      vec3 v = vorp(uv, 9.0);
      float crack = 1.0 - smoothstep(0.0, 0.035, v.y - v.x);
      col *= 0.9 + 0.18 * v.z;
      col = mix(col, vec3(0.22, 0.26, 0.12), crack * 0.75);
      col = mix(col, vec3(0.32, 0.36, 0.18), smoothstep(0.55, 0.7, fbmp(uv + 2.0, 6.0)) * 0.6);
      col = mix(col, vec3(0.62, 0.6, 0.56), smoothstep(0.6, 0.75, fbmp(uv + 4.0, 10.0)) * 0.45);
      vec3 r = vorp(uv, 48.0);
      col = mix(col, vec3(0.6, 0.55, 0.42), step(0.92, r.z) * smoothstep(0.05, 0.13, r.y - r.x) * 0.6);
      ]==] .. TILE_FOOT,
  }

  -- ------- Ultra Desert: a deep blue sky, icy peaks, crystal stones on stacks, needle spires
  WW.WORLDS.desert = {
    haze = { 0.74, 0.85, 0.95 }, light = { 1, 1, 0.98 }, shadow = { 0.3, 0.24, 0.16 },
    sky = SKY_HEAD .. [==[
      col = mix(vec3(0.08, 0.34, 0.8), vec3(0.56, 0.78, 0.96), smoothstep(0.0, 0.42, uv.y));
      // thin streaks of cloud, drawn out and slanted
      vec2 cw = vec2(q.x * 1.4 + uv.y * 1.2, uv.y * 14.0);
      float c = fbm(cw + vec2(fbm(cw * 0.5) * 0.6, 0.0));
      col = mix(col, vec3(0.97, 0.99, 1.0), smoothstep(0.58, 0.78, c) * smoothstep(0.3, 0.05, uv.y) * 0.85);
      // the peaks: sharp and icy, lit on their left faces
      float x = uv.x;
      float pk = 0.0;
      for (int k = 0; k < 3; k++) {
        float fk = float(k);
        float fr = 2.6 + fk * 2.3;
        float tri0 = 1.0 - abs(fract(x * fr + 0.31 * fk + 0.25 * f1(x * 2.0, 100.0 + fk)) * 2.0 - 1.0);
        pk = max(pk, pow(tri0, 1.6) * (0.6 - fk * 0.17) * (0.55 + 0.45 * f1(x * 1.5, 101.0 + fk)));
      }
      float mt = H - 0.02 - 0.17 * pk;
      float mm = under(uv.y, mt, px);
      if (mm > 0.0) {
        float e = 0.002;
        float pr = 0.0;
        for (int k = 0; k < 3; k++) {
          float fk = float(k);
          float fr = 2.6 + fk * 2.3;
          float t1 = 1.0 - abs(fract((x + e) * fr + 0.31 * fk + 0.25 * f1((x + e) * 2.0, 100.0 + fk)) * 2.0 - 1.0);
          pr = max(pr, pow(t1, 1.6) * (0.6 - fk * 0.17) * (0.55 + 0.45 * f1((x + e) * 1.5, 101.0 + fk)));
        }
        float lit = step(pk, pr);
        vec3 ice = lit > 0.5 ? vec3(0.86, 0.93, 0.99) : vec3(0.56, 0.72, 0.88);
        ice *= 0.9 + 0.15 * fbm3(vec2(uv.x * 120.0, uv.y * 20.0));
        ice = mix(ice, vec3(0.7, 0.84, 0.96), smoothstep(mt, H, uv.y) * 0.6);
        col = mix(col, ice, mm);
      }
      // needle spires, pale, standing about
      for (int k = 0; k < 7; k++) {
        float fk = float(k);
        float x0 = (0.06 + fk * 0.145 + 0.04 * hash(vec2(fk, 110.0))) * A;
        float ht = 0.05 + 0.07 * hash(vec2(fk, 111.0));
        float w = 0.006 + 0.004 * hash(vec2(fk, 112.0));
        float m = tri(q, vec2(x0 - w, H + 0.005), vec2(x0 + w, H + 0.005), vec2(x0, H - ht), px);
        col = mix(col, q.x < x0 ? vec3(0.9, 0.93, 0.95) : vec3(0.66, 0.72, 0.78), m);
      }
      // the crystal stones: faceted boulders on stacked stones, cyan crystal set in their faces
      for (int k = 0; k < 5; k++) {
        float fk = float(k);
        float x0 = k == 0 ? 0.56 : 0.36 + fk * 0.08 + (fk > 1.5 ? 0.12 : 0.0);
        float r = k == 0 ? 0.075 : 0.032 + 0.016 * hash(vec2(fk, 120.0));
        float cy = k == 0 ? H - 0.2 : H - 0.06 - r - 0.04 * hash(vec2(fk, 121.0));
        vec2 c0 = vec2(x0 * A, cy);
        vec2 p = q - c0;
        // (its legs, or its stack of stones)
        if (k == 0) {
          for (int j = 0; j < 3; j++) {
            float fj = float(j) - 1.0;
            float d = seg(q, c0 + vec2(fj * r * 0.4, r * 0.6), vec2(c0.x + fj * r * 1.1, H + 0.01));
            col = mix(col, fj > 0.5 ? vec3(0.62, 0.68, 0.74) : vec3(0.86, 0.89, 0.92), smoothstep(0.012, 0.008, d));
          }
        } else {
          float sb = step(abs(p.x), r * 0.7) * step(cy + r * 0.6, uv.y) * step(uv.y, H + 0.01);
          float band = step(0.5, fract((uv.y - cy) * 60.0));
          col = mix(col, mix(vec3(0.78, 0.8, 0.82), vec3(0.62, 0.66, 0.7), band * 0.5 + step(0.0, p.x) * 0.3), sb);
        }
        // (the boulder: an octagon, facets shaded by their angle)
        float ang = atan(p.y, p.x);
        float sec = floor((ang + 3.1416) / 0.7854);
        float ca = (sec + 0.5) * 0.7854 - 3.1416;
        float dd = dot(p, vec2(cos(ca), sin(ca)));
        float bm = smoothstep(r + px, r - px, dd);
        if (bm > 0.0) {
          float shade = 0.72 + 0.28 * cos(ca + 2.4);
          vec3 st = vec3(0.86, 0.88, 0.9) * shade;
          // (crystal in some facets: an inset, cyan, bright at its upper edge)
          float has = step(0.35, hash(vec2(sec, fk + 130.0)));
          float inset = smoothstep(r * 0.88, r * 0.82, dd) * smoothstep(r * 0.2, r * 0.3, length(p));
          float fa = abs(mod(ang + 3.1416, 0.7854) - 0.3927);
          inset *= smoothstep(0.3, 0.24, fa);
          vec3 cr = mix(vec3(0.15, 0.7, 0.85), vec3(0.7, 0.98, 1.0), smoothstep(r * 0.5, r * 0.85, dd) * shade);
          st = mix(st, cr, inset * has);
          col = mix(col, st, bm);
          col += vec3(0.2, 0.8, 0.9) * has * inset * 0.15;
        }
      }
      ]==] .. skyFoot("0.74, 0.85, 0.95", "0.9, 0.82, 0.64"),
    ground = TILE_HEAD .. [==[
      float n = fbmp(uv, 4.0);
      float warp = fbmp(uv + 7.0, 3.0);
      float rip = sin((uv.y + warp * 0.12 + uv.x * 0.0) * 6.2832 * 16.0);
      col = mix(vec3(0.86, 0.78, 0.6), vec3(0.96, 0.9, 0.74), n);
      col *= 0.92 + 0.09 * rip + 0.05 * smoothstep(0.6, 1.0, rip);
      col *= 0.97 + 0.06 * fbmp(uv, 64.0);
      vec2 gc = floor(uv * 160.0);
      col += vec3(0.08) * step(0.97, hashp(gc, 160.0));
      ]==] .. TILE_FOOT,
  }

  -- (the shaders' sources whole: the prelude first; a backdrop where there is one)
  for id, w in pairs(WW.WORLDS) do
    w.skySrc = WW.PRELUDE .. w.sky
    w.groundSrc = WW.PRELUDE .. w.ground
    local b = type(backdrops) == "table" and backdrops[id] or nil
    if type(b) == "table" and type(b.sky) == "string" and type(b.ground) == "string" then w.backdrop = b end
  end
  return WW
end
