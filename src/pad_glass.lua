-- The touch pad's glass button, as WoobOS's touch battle panel draws it (its battle_shaders.lua, GLASS): one
-- quad a button - a bevelled face on a darker lip, a picture set into it, a white ring while chosen, and
-- one light (`sweep`) crossing the whole pad: every button is handed the same line, so it runs on from
-- one to the next, turned where an edge turns away.
--
-- Places are the drawing's own units, handed on from the vertex stage (love's screen_coords are the
-- device's pixels). OpenGL ES (Android): the pixel stage is mediump unless told, too coarse for a place
-- on a tall screen; WHP marks what needs more. No `precision` statement (LOVE declares effect() before
-- this code), no uniform in both stages.
local HEAD = [[
#ifdef GL_ES
#if defined(VERTEX) || defined(GL_FRAGMENT_PRECISION_HIGH)
#define WHP highp
#else
#define WHP mediump
#endif
#else
#define WHP
#endif
varying WHP vec2 vPos;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  vPos = vertex_position.xy;
  return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
]]
local S = {}

-- `res`: device pixels a unit (the edges' softness)
S.GLASS = HEAD .. [[
uniform WHP vec4 rect; uniform vec3 tone; uniform WHP float rad; uniform WHP float lip; uniform float press;
uniform WHP float sweep; uniform WHP float wide; uniform WHP float unit; uniform float focus; uniform float alpha;
uniform float res;
uniform Image art; uniform WHP vec4 artBox; uniform float artA;
WHP float box(WHP vec2 p, WHP vec2 o) {
  WHP vec2 h = rect.zw * 0.5; WHP vec2 q = abs(p - rect.xy - o - h) - h + rad;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rad;
}
float band(WHP float u) {
  WHP float a = clamp(u / wide, -4.0, 4.0);
  WHP float w = clamp((u - wide * 1.75) / (wide * 0.26), -4.0, 4.0);
  return exp(-a * a * 3.0) + exp(-w * w * 3.0) * 0.7;
}
vec4 effect(vec4 c, Image t, vec2 tc, vec2 sc) {
  WHP vec2 p = vPos;
  WHP vec2 o = vec2(0.0, lip * press);
  WHP float d = box(p, o);
  WHP float dl = box(p, vec2(0.0, lip));
  WHP float u = p.x + p.y * 0.55 - sweep;
  // the lip under it: darker, the light on it lagging (it faces down)
  vec4 r = vec4(tone * 0.46 + vec3(0.18) * band(u - lip * 2.2), clamp(0.5 - dl * res, 0.0, 1.0));
  float cf = clamp(0.5 - d * res, 0.0, 1.0);
  if (cf > 0.0) {
    WHP float bw = unit * 1.9;
    WHP vec2 e = vec2(1.0, 0.0);
    vec2 n = vec2(box(p + e.xy, o) - box(p - e.xy, o), box(p + e.yx, o) - box(p - e.yx, o)) * 0.5;
    float k = 1.0 - clamp(-d / bw, 0.0, 1.0);
    float edge = k * k * (3.0 - 2.0 * k);
    float v = (p.y - rect.y - o.y) / rect.w;
    vec3 f = tone * mix(1.10, 0.86, v) + vec3(0.05) * (1.0 - v);
    // the picture set into it, in the corner
    WHP vec2 q = (p - artBox.xy - o) / artBox.zw;
    if (artA > 0.0 && q.x > 0.0 && q.y > 0.0 && q.x < 1.0 && q.y < 1.0) f += (vec3(1.0) - f) * Texel(art, q).a * artA;
    // the bevel, lit from the top left; pressed, the light goes and the top falls into shade
    float l = dot(n, vec2(-0.42, -0.91));
    f += (l > 0.0 ? vec3(0.52) * l : tone * 0.55 * l) * edge * (1.0 - press * 0.75);
    // the sweep: bent where the edge turns away, brighter on the edge facing the light
    WHP float bend = dot(n, vec2(1.0, 0.55)) * edge * bw * 2.6;
    f += vec3(0.34 + 0.45 * edge * max(l, 0.0)) * band(u + bend) * (1.0 - press * 0.5);
    f *= 1.0 - press * (0.14 + 0.22 * exp(-(p.y - rect.y - o.y) / (unit * 3.0)));
    r = vec4(mix(r.rgb, f, cf), max(r.a, cf));
  }
  if (focus > 0.0) {
    WHP float w = unit * 1.15;
    float ring = clamp(0.5 - (abs(d - w * 0.5) - w * 0.5) * res, 0.0, 1.0);
    r = vec4(mix(r.rgb, vec3(1.0), ring * focus), max(r.a, ring * focus));
  }
  return vec4(r.rgb, r.a * alpha);
}
#endif
]]
return S
