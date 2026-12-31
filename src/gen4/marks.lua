-- A Pokemon's Dynamax Level and G-Max Factor on the DS games: WoobleDex's (exports.dynamax, with the
-- items that change them), and without it the same answers from here, kept in the mod's own save by the
-- Pokemon's personality and its trainer's id (both stay through an evolution, a trade or the PC). Marks
-- kept here go over to WoobleDex's once it is there.
--   H.dynamax: level, setLevel, hasFactor, setFactor, canDynamax, gmaxMoveOf, hasGmaxForm,
--   canGigantamax, hpMult, raidStartLevel ; ids (WoobleDex's items by name: their numbers; else nil)
--   H.dynamaxOnly(Battle, allowed): a battle where allowed(b) offers Dynamax and none of WoobleDex's
--   changes (Mega Evolution, Z-Moves, Terastallization), as on the Gen 3 games
-- A mon is any of the three shapes: a raid's (personality), the save's record or a battle's (pid).
return function(mod, H)
  local Own = {}
  local KEY = "dynamaxMarks"
  local NO_DYNAMAX = { [888] = true, [889] = true, [890] = true }
  -- a raid catch's level by the stars: the lowest, and how many from there
  local START = { { 1, 2 }, { 2, 2 }, { 3, 2 }, { 4, 2 }, { 6, 3 } }
  H.gmaxForms = {}   -- [National No.] = its G-Max Move (main.lua, from the raids' bosses)

  local function keyOf(mon)
    if type(mon) ~= "table" then return nil end
    local pid = mon.personality or mon.pid
    return pid and ("%d.%d"):format(pid, tonumber(mon.otId) or 0) or nil
  end
  local function marks(mon)
    local key, all = keyOf(mon), mod.save:get(KEY)
    return key and type(all) == "table" and type(all[key]) == "table" and all[key] or nil
  end
  local function mark(mon, field, value)
    local key = keyOf(mon)
    if not key then return end
    local all = mod.save:get(KEY)
    if type(all) ~= "table" then all = {} end
    all[key] = all[key] or {}
    all[key][field] = value
    mod.save:set(KEY, all)
  end
  -- its National No., and whether it is a form with a number of its own (a regional one)
  local function nationalOf(x)
    local species = tonumber(type(x) == "table" and x.species or x)
    local n = species and H.stand["src.core.game3.pokemon"].national(species)
    return n, n ~= nil and n <= H.lastSpecies and n ~= species
  end

  function Own.level(mon)
    local m = marks(mon)
    return m and tonumber(m.level) or 0
  end
  function Own.setLevel(mon, n) mark(mon, "level", math.max(0, math.min(10, math.floor(tonumber(n) or 0)))) end
  function Own.hasFactor(mon)
    local m = marks(mon)
    return m ~= nil and m.factor == true
  end
  function Own.setFactor(mon, on) mark(mon, "factor", on and true or nil) end
  function Own.canDynamax(x)
    local n = nationalOf(x)
    return n ~= nil and not NO_DYNAMAX[n]
  end
  function Own.gmaxMoveOf(x)
    local n, regional = nationalOf(x)
    return n and not regional and H.gmaxForms[n] or nil
  end
  function Own.hasGmaxForm(x) return Own.gmaxMoveOf(x) ~= nil end
  function Own.canGigantamax(mon) return Own.hasFactor(mon) and Own.hasGmaxForm(mon) and Own.canDynamax(mon) end
  function Own.hpMult(level) return 1.5 + 0.05 * math.max(0, math.min(10, tonumber(level) or 0)) end
  function Own.raidStartLevel(stars, rng)
    local row = START[math.max(1, math.min(#START, tonumber(stars) or 1))]
    return math.min(10, row[1] + (rng or math.random)(0, row[2] - 1))
  end

  -- ------- WoobleDex's

  local found, ready = nil, false
  mod.events:on("game.ready", function() ready = true end)
  -- the marks kept here, given to WoobleDex's: the higher level, and a factor of either
  local function carry(dx)
    local all = mod.save:get(KEY)
    if type(all) ~= "table" or next(all) == nil then return end
    for key, row in pairs(all) do
      local pid = tonumber(tostring(key):match("^(%d+)%."))
      if pid and pid > 0 and type(row) == "table" then
        local mon = { pid = pid }
        local level = tonumber(row.level) or 0
        if level > dx.level(mon) then dx.setLevel(mon, level) end
        if row.factor == true and not dx.hasFactor(mon) then dx.setFactor(mon, true) end
      end
    end
    mod.save:set(KEY, {})
  end
  local function theirs()
    if found == nil then
      local ok, d = pcall(mod.find, mod, "national_dex_gen3")
      local dx = ok and type(d) == "table" and type(d.exports) == "table" and d.exports.dynamax
      if type(dx) == "table" and type(dx.level) == "function" and type(dx.setLevel) == "function"
        and type(dx.hasFactor) == "function" and type(dx.setFactor) == "function" then
        found = dx
      elseif ready then
        found = false
      end
    end
    if not found then return nil end
    local ok, err = pcall(carry, found)
    if not ok and not H.marksWarned then
      H.marksWarned = true
      mod.log:warn("%s: the Dynamax Levels kept so far could not be given to WoobleDex: %s", H.name, tostring(err))
    end
    return found
  end
  H.dexMarks, H.ownMarks = theirs, Own

  local Dx = {}
  for name, own in pairs(Own) do
    Dx[name] = function(...)
      local dx = theirs()
      return (dx and dx[name] or own)(...)
    end
  end
  setmetatable(Dx, { __index = function(_, name)
    if name ~= "ids" then return nil end
    local dx = theirs()
    return dx and dx.ids or nil
  end })
  H.dynamax = Dx
  if H.dex then H.dex.dynamax = Dx end

  function H.dynamaxOnly(Battle, allowed)
    local ok, d = pcall(mod.find, mod, "national_dex_gen3")
    local g = ok and type(d) == "table" and type(d.exports) == "table" and d.exports.gimmicks
    if type(g) == "table" and (tonumber(g.version) or 0) >= 3 then return false end
    local hub = Battle.__ndxPower
    local opts = hub and hub.on and hub.on.G and hub.on.G.opts
    local orig = type(opts) == "table" and opts.allowed
    if type(orig) ~= "function" then return false end
    local mine = function(b) return orig(b) and not allowed(b) end
    opts.allowed = mine
    H.atEnd(function() if opts.allowed == mine then opts.allowed = orig end end)
    return true
  end
end
