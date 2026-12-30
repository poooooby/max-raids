-- The raid on HeartGold and SoulSilver. The raid's own files (src/battle.lua, src/raid.lua ...) ask the
-- Gen 3 engine's modules for the party, the bag, the damage, the sounds ("src.core.game3.pokemon" ...).
-- On a DS game those would answer with no data, so this puts stand-ins of ours in their place: tables
-- of the same shape, working on the DS game (src/gen4/mons.lua, battle.lua, items.lua, sound.lua,
-- screens.lua). A Gen 3 module without a stand-in is not found, and what asks for it does without.
--   H = host(mod, loadSibling)            nil on any other game
--   H.require(name)                       the engine's require, the Gen 3 modules ours
--   H.game() ; H.cart() ; H.player()      the running game (nil before an adventure is open)
--   H.world(call, ...) ; H.record(registry, id)   the mod API's world calls and content records
--   H.atEnd(fn) ; H.shutdown()            what to undo at the session's end
--   H.dex                                 src/battle.lua's `dex` (moveExtra, moveRule: data/gen4_moves.lua)

return function(mod, loadSibling)
  local okV, GameVersion = pcall(require, "src.core.GameVersion")
  if not (okV and type(GameVersion) == "table" and GameVersion.generation) then return nil end
  local okG, generation = pcall(GameVersion.generation, GameVersion.get and GameVersion.get() or nil)
  if not okG or generation ~= 4 then return nil end

  local engineRequire = require
  local H = { generation = 4, version = GameVersion.get(), engineRequire = engineRequire }

  local handed = nil    -- (the game a hook handed over: main's render.hud)
  function H.setGame(game) handed = game or handed end
  function H.game() return mod.game or handed end
  function H.cart() local g = H.game(); return g and g.cart end
  function H.player() local g = H.game(); return g and g.player end

  -- an engine module of the DS game (nil when it has none)
  local found = {}
  function H.engine(name)
    if found[name] ~= nil then return found[name] or nil end
    local ok, m = pcall(engineRequire, name)
    found[name] = ok and (type(m) == "table" or type(m) == "function") and m or false
    if not ok then mod.log:warn("HeartGold: %s is not in this engine (%s)", name, tostring(m)) end
    return found[name] or nil
  end
  function H.g4(name) return H.engine("src.core.game4." .. name) end
  function H.ids()
    local Ids, cart = H.engine("src.mods.gen4.Ids"), H.cart()
    return Ids and cart and Ids.of(cart) or nil
  end

  -- a call of the mod API's world (mod.world), nil when the game refuses it (no adventure, busy)
  function H.world(name, ...)
    local fn = mod.world and mod.world[name]
    if not fn then return nil end
    local ok, a, b = pcall(fn, mod.world, ...)
    if ok then return a, b end
    return nil, a
  end
  -- a record of the mod API's content by its id, other mods' changes in it (kept: they are fixed once
  -- the mods have loaded); nil when there is none
  local records = {}
  function H.record(registry, id)
    if not id then return nil end
    local list = records[registry]
    if not list then list = {}; records[registry] = list end
    if list[id] == nil then
      local reg = mod.content and mod.content[registry]
      local ok, rec = pcall(function() return reg:get(id) end)
      if not ok then mod.log:warn("HeartGold: %s %s could not be read (%s)", registry, tostring(id), tostring(rec)) end
      -- (not kept while no cartridge answers yet)
      if not (ok and type(rec) == "table") then return nil end
      list[id] = rec
    end
    return list[id]
  end

  -- what to undo when the game goes back to its title or the launcher: a new start loads the mods
  -- afresh on the same engine modules (main: session.ending)
  local endings = {}
  function H.atEnd(fn) endings[#endings + 1] = fn end
  function H.shutdown()
    for i = #endings, 1, -1 do
      local ok, err = pcall(endings[i])
      if not ok then mod.log:warn("HeartGold: clearing up: %s", tostring(err)) end
      endings[i] = nil
    end
  end

  -- the stand-ins by the Gen 3 module's name
  local stand = {}
  H.stand = stand
  -- (the Gen 3 modules that are plain numbers: the effect ids data/gen4_moves.lua is written in)
  local passed = { ["src.core.game3.battle.effect_ids"] = true }
  for _, file in ipairs({ "mons", "battle", "items", "sound", "screens", "field", "marks" }) do
    local make = loadSibling(mod, "src/gen4/" .. file .. ".lua")
    if make then
      local ok, err = pcall(make, mod, H, loadSibling)
      if not ok then mod.log:error("HeartGold: src/gen4/%s.lua failed to build: %s", file, tostring(err)) end
    end
  end

  function H.require(name)
    local s = stand[name]
    if s then return s end
    if type(name) == "string" and (name:find("^src%.core%.game3") or name:find("^src%.ui%.game3")) and not passed[name] then
      error("the raid has no stand-in for " .. name .. " on this game", 2)
    end
    return engineRequire(name)
  end
  return H
end
