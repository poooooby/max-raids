-- For the Black / White drivers: an adventure under way (its story past the first errands, a party of
-- four) put down on a route, on an open cell.
local W = {}

-- the routes: every outdoor zone whose place on the map is a "Route n"
function W.routes(game)
  local out = {}
  for n = 0, 426 do
    local ok, zone = pcall(game.field.zone, game.field, "zone:" .. n)
    if ok and zone and zone.encounter and not zone.indoor and zone.matrix.owners then
      local okT, place = pcall(game.text.get, game.text, 89, zone.place)
      if okT and place and place:find("^Route %d") then out[#out + 1] = { n = n, map = "zone:" .. n, place = place } end
    end
  end
  return out
end

-- an open cell of a map: beside one of its warps, signs or people
function W.cell(game, map)
  local f, zone = game.field, game.field:zone(map)
  local seeds = {}
  for _, t in ipairs({ zone.signs or {}, zone.list or {}, zone.warps or {} }) do
    for _, a in ipairs(t) do if not a.rail then seeds[#seeds + 1] = a end end
  end
  for reach = 1, 6 do
    for _, a in ipairs(seeds) do
      for _, d in ipairs({ { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }) do
        local x, y = a.x + d[1] * reach, a.y + d[2] * reach
        local at = { map = map, x = x, y = y, dir = "down" }
        local ok, free = pcall(function() return f:walkable(at, x, y) and not f:objectAt(at, x, y) end)
        if ok and free then return x, y end
      end
    end
  end
end

function W.start(game, o)
  local Profile, Inventory = require("src.core.game5.Profile"), require("src.core.game5.Inventory")
  local p = Profile.new(game.version)
  p.name, p.stage, p.starter = "PROBE", 5, 498
  game.player, game.speedOverride = p, 1
  local data = game.battle.data
  for i, species in ipairs(o.species or { 500, 503, 545, 534 }) do
    local mon = data:mon(species, o.level or 60, nil, nil, 1000003 * i)
    for k = 1, 6 do mon.ivs[k] = 25 end
    mon.iv = 25
    mon.maxHp = data:stat(mon, 1)
    mon.hp = mon.maxHp
    p.party[i] = mon
  end
  Inventory.add(p, 2, 5)
  Inventory.add(p, 4, 9)
  local map = o.map
  if not map then
    for _, r in ipairs(W.routes(game)) do if r.place == (o.place or "Route 2") then map = r.map; break end end
  end
  local x, y = W.cell(game, map)
  game:place({ map = map, x = x, y = y, dir = "down" })
  return p
end

function W.boxed(p)
  local n = 0
  for _, box in pairs(p.boxes) do for _ in pairs(box) do n = n + 1 end end
  return n
end

return W
