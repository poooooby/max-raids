-- Ultra Space's riders (Solgaleo, Lunala): data/ultra_models.lua's blocky pieces as g3d models, posed
-- by their node animations (tools/ultra_pack.py). No skinning: each piece is drawn whole through its
-- node's matrix, the node's parents' matrices before it.
--   UM = ultraModel({ data, newModel = function(verts, image), image = function(path) })
--   inst = UM.new(key)        its pieces: inst.pieces[i] = { model, pass = 2, node }
--   inst:pose(anim, t, place) every piece's matrix for `anim` at t seconds (looped), placed by
--                             `place` (row-major 4x4: UM.place); nothing is made, so no garbage
--   UM.place(out, x, y, z, yaw, k)  a placement: scaled by k, turned yaw about Y, at x, y, z
--   inst.rest                 { minX, minY, minZ, maxX, maxY, maxZ } of its first pose (idle at 0)
-- Matrices are row-major with the translation in 4, 8, 12, as g3d's.
local sqrt, cos, sin, huge = math.sqrt, math.cos, math.sin, math.huge

return function(deps)
  local data = deps.data
  local UM = {}

  -- out = a * b (row-major 4x4); out may not be a or b
  local function mul(out, a, b)
    for r = 0, 3 do
      local r4 = r * 4
      local a1, a2, a3, a4 = a[r4 + 1], a[r4 + 2], a[r4 + 3], a[r4 + 4]
      out[r4 + 1] = a1 * b[1] + a2 * b[5] + a3 * b[9] + a4 * b[13]
      out[r4 + 2] = a1 * b[2] + a2 * b[6] + a3 * b[10] + a4 * b[14]
      out[r4 + 3] = a1 * b[3] + a2 * b[7] + a3 * b[11] + a4 * b[15]
      out[r4 + 4] = a1 * b[4] + a2 * b[8] + a3 * b[12] + a4 * b[16]
    end
    return out
  end
  UM.mul = mul

  -- out = T * R * S
  local function trs(out, tx, ty, tz, qx, qy, qz, qw, sx, sy, sz)
    local n = sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
    if n > 0 then qx, qy, qz, qw = qx / n, qy / n, qz / n, qw / n end
    out[1] = (1 - 2 * (qy * qy + qz * qz)) * sx
    out[2] = (2 * (qx * qy - qz * qw)) * sy
    out[3] = (2 * (qx * qz + qy * qw)) * sz
    out[4] = tx
    out[5] = (2 * (qx * qy + qz * qw)) * sx
    out[6] = (1 - 2 * (qx * qx + qz * qz)) * sy
    out[7] = (2 * (qy * qz - qx * qw)) * sz
    out[8] = ty
    out[9] = (2 * (qx * qz - qy * qw)) * sx
    out[10] = (2 * (qy * qz + qx * qw)) * sy
    out[11] = (1 - 2 * (qx * qx + qy * qy)) * sz
    out[12] = tz
    out[13], out[14], out[15], out[16] = 0, 0, 0, 1
    return out
  end
  UM.trs = trs

  function UM.place(out, x, y, z, yaw, k)
    local c, s = cos(yaw or 0) * (k or 1), sin(yaw or 0) * (k or 1)
    out[1], out[2], out[3], out[4] = c, 0, s, x or 0
    out[5], out[6], out[7], out[8] = 0, k or 1, 0, y or 0
    out[9], out[10], out[11], out[12] = -s, 0, c, z or 0
    out[13], out[14], out[15], out[16] = 0, 0, 0, 1
    return out
  end

  -- the keys around t in a channel: i with times[i] <= t < times[i + 1], and the blend
  local function keyAt(times, t)
    local n = #times
    if t <= times[1] then return 1, 0 end
    if t >= times[n] then return n, 0 end
    local lo, hi = 1, n
    while hi - lo > 1 do
      local mid = math.floor((lo + hi) / 2)
      if times[mid] <= t then lo = mid else hi = mid end
    end
    return lo, (t - times[lo]) / (times[lo + 1] - times[lo])
  end

  local Inst = {}
  Inst.__index = Inst

  local IDENT = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }

  function UM.new(key)
    local d = data[key]
    if not d then return nil, "no model " .. tostring(key) end
    local image = deps.image(d.texture)
    if image and image.setFilter then image:setFilter("nearest", "nearest") end
    local self = setmetatable({ key = key, d = d, pieces = {}, n = #d.nodes }, Inst)
    -- per node: its pose this frame (t, r, s) and its local / world matrices, all kept
    self.T, self.R, self.S, self.L, self.W = {}, {}, {}, {}, {}
    for i = 1, self.n do
      self.T[i], self.R[i], self.S[i] = { 0, 0, 0 }, { 0, 0, 0, 1 }, { 1, 1, 1 }
      self.L[i], self.W[i] = {}, {}
    end
    for i, node in ipairs(d.nodes) do
      if node.mesh then
        local src, verts = d.meshes[node.mesh], {}
        for k = 0, #src / 8 - 1 do
          local o = k * 8
          verts[k + 1] = { src[o + 1], src[o + 2], src[o + 3], src[o + 4], src[o + 5],
            src[o + 6], src[o + 7], src[o + 8], 1, 1, 1, 1 }
        end
        self.pieces[#self.pieces + 1] = { model = deps.newModel(verts, image), pass = 2, node = i }
      end
    end
    local anim = d.anims.idle and "idle" or next(d.anims)
    self:pose(anim, 0, IDENT)
    self.rest = self:bounds()
    return self
  end

  -- every node's world matrix for `anim` at t, then each piece's model matrix = place * world
  function Inst:pose(anim, t, place)
    local d, T, R, S, L, W = self.d, self.T, self.R, self.S, self.L, self.W
    for i = 1, self.n do
      local node = d.nodes[i]
      local nt, nr, ns = node.t, node.r, node.s
      T[i][1], T[i][2], T[i][3] = nt[1], nt[2], nt[3]
      R[i][1], R[i][2], R[i][3], R[i][4] = nr[1], nr[2], nr[3], nr[4]
      S[i][1], S[i][2], S[i][3] = ns[1], ns[2], ns[3]
    end
    local a = anim and d.anims[anim]
    if a then
      t = a.len > 0 and (t % a.len) or 0
      for _, ch in ipairs(a.ch) do
        local k, f = keyAt(ch.times, t)
        local v, out = ch.values, (ch.path == "t" and T or ch.path == "r" and R or S)[ch.node]
        if ch.path == "r" then
          local o, p = (k - 1) * 4, k * 4
          local x0, y0, z0, w0 = v[o + 1], v[o + 2], v[o + 3], v[o + 4]
          if f > 0 then
            local x1, y1, z1, w1 = v[p + 1], v[p + 2], v[p + 3], v[p + 4]
            if x0 * x1 + y0 * y1 + z0 * z1 + w0 * w1 < 0 then x1, y1, z1, w1 = -x1, -y1, -z1, -w1 end
            x0, y0, z0, w0 = x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, z0 + (z1 - z0) * f, w0 + (w1 - w0) * f
          end
          out[1], out[2], out[3], out[4] = x0, y0, z0, w0
        else
          local o, p = (k - 1) * 3, k * 3
          local x, y, z = v[o + 1], v[o + 2], v[o + 3]
          if f > 0 then x, y, z = x + (v[p + 1] - x) * f, y + (v[p + 2] - y) * f, z + (v[p + 3] - z) * f end
          out[1], out[2], out[3] = x, y, z
        end
      end
    end
    for i = 1, self.n do
      local node, Li = d.nodes[i], L[i]
      if node.m then
        for k = 1, 16 do Li[k] = node.m[k] end
      else
        local Ti, Ri, Si = T[i], R[i], S[i]
        trs(Li, Ti[1], Ti[2], Ti[3], Ri[1], Ri[2], Ri[3], Ri[4], Si[1], Si[2], Si[3])
      end
      mul(W[i], node.parent > 0 and W[node.parent] or place, Li)
    end
    for _, p in ipairs(self.pieces) do
      local m, w = p.model.matrix, W[p.node]
      for k = 1, 16 do m[k] = w[k] end
    end
    return self
  end

  -- the box round every piece's corners as posed now
  function Inst:bounds()
    local b = { huge, huge, huge, -huge, -huge, -huge }
    for _, p in ipairs(self.pieces) do
      local w, src = self.W[p.node], self.d.meshes[self.d.nodes[p.node].mesh]
      for k = 0, #src / 8 - 1 do
        local x, y, z = src[k * 8 + 1], src[k * 8 + 2], src[k * 8 + 3]
        local X = w[1] * x + w[2] * y + w[3] * z + w[4]
        local Y = w[5] * x + w[6] * y + w[7] * z + w[8]
        local Z = w[9] * x + w[10] * y + w[11] * z + w[12]
        if X < b[1] then b[1] = X end
        if Y < b[2] then b[2] = Y end
        if Z < b[3] then b[3] = Z end
        if X > b[4] then b[4] = X end
        if Y > b[5] then b[5] = Y end
        if Z > b[6] then b[6] = Z end
      end
    end
    return b
  end

  return UM
end
