-- Ultra Space's riders (src/ultra_model.lua) on data/ultra_models.lua, headless: g3d stood in for.
--   luajit tests/ultra_model_test.lua
local pass, fail = 0, 0
local function check(ok, what)
  if ok then pass = pass + 1 else fail = fail + 1; print("FAIL " .. what) end
end
local data = dofile("data/ultra_models.lua")
local UM = dofile("src/ultra_model.lua")({
  data = data,
  newModel = function(verts) return { matrix = {}, verts = verts } end,
  image = function() return nil end,
})

local function close(a, b) return math.abs(a - b) < 1e-4 end
local place = UM.place({}, 0, 0, 0, 0, 1)

for key, moving in pairs({ solgaleo = "run", lunala = "fly" }) do
  local inst = assert(UM.new(key))
  local d = data[key]
  check(#inst.pieces == #d.meshes, key .. ": a piece per mesh")
  local b = inst.rest
  check(b[5] > b[2] and b[4] > b[1] and b[6] > b[3], key .. ": its rest box has size")
  print(("%s: rest box x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f"):format(key, b[1], b[4], b[2], b[5], b[3], b[6]))
  check(d.anims[moving] ~= nil, key .. ": has " .. moving)
  -- the loop: t and t + len pose alike; the animation moves pieces between
  local len = d.anims[moving].len
  inst:pose(moving, 0.37, place); local m1 = {}
  for k = 1, 16 do m1[k] = inst.pieces[1].model.matrix[k] end
  inst:pose(moving, 0.37 + len, place)
  local same = true
  for k = 1, 16 do same = same and close(m1[k], inst.pieces[1].model.matrix[k]) end
  check(same, key .. ": " .. moving .. " loops")
  local moved = false
  for t = 0.1, len, 0.2 do
    inst:pose(moving, t, place)
    for _, p in ipairs(inst.pieces) do
      inst:pose(moving, 0, place)
    end
    local b0 = inst:bounds(); inst:pose(moving, t, place); local b1 = inst:bounds()
    for k = 1, 6 do if not close(b0[k], b1[k]) then moved = true end end
  end
  check(moved, key .. ": " .. moving .. " moves its pieces")
  -- a placement moves the whole: up 5, the box up 5
  inst:pose(moving, 0.5, place); local a = inst:bounds()
  inst:pose(moving, 0.5, UM.place({}, 0, 5, 0, 0, 1)); local c = inst:bounds()
  check(close(c[2] - a[2], 5) and close(c[5] - a[5], 5), key .. ": placed 5 up, 5 up")
  -- no garbage a pose
  for i = 1, 600 do inst:pose(moving, i / 60, place) end  -- (warmed: the JIT records its traces)
  collectgarbage(); collectgarbage("stop")
  local before = collectgarbage("count")
  for i = 1, 200 do inst:pose(moving, i / 60, place) end
  local kb = collectgarbage("count") - before
  collectgarbage("restart")
  check(kb < 1, key .. (": no garbage a pose (%.2f KB over 200)"):format(kb))
end
print(("ultra_model_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
