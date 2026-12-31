-- A Pokemon's Dynamax Level and G-Max Factor on the DS games, where no National Dex keeps
-- them: what WoobleDex's exports.dynamax answers on the Gen 3 games, kept in the mod's own save by the
-- Pokemon's personality and its trainer's id (both stay through an evolution, a trade or the PC).
--   H.dynamax: level, setLevel, hasFactor, setFactor, canDynamax, gmaxMoveOf, hasGmaxForm,
--   canGigantamax, hpMult, raidStartLevel
-- A mon is any of the three shapes: a raid's (personality), the save's record or a battle's (pid).
return function(mod, H)
  local Dx = {}
  local KEY = "dynamaxMarks"
  local NO_DYNAMAX = { [888] = true, [889] = true, [890] = true }
  -- a raid catch's level by the stars: the lowest, and how many from there
  local START = { { 1, 2 }, { 2, 2 }, { 3, 2 }, { 4, 2 }, { 6, 3 } }
  H.dynamax = Dx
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

  function Dx.level(mon)
    local m = marks(mon)
    return m and tonumber(m.level) or 0
  end
  function Dx.setLevel(mon, n) mark(mon, "level", math.max(0, math.min(10, math.floor(tonumber(n) or 0)))) end
  function Dx.hasFactor(mon)
    local m = marks(mon)
    return m ~= nil and m.factor == true
  end
  function Dx.setFactor(mon, on) mark(mon, "factor", on and true or nil) end
  function Dx.canDynamax(x)
    local n = nationalOf(x)
    return n ~= nil and not NO_DYNAMAX[n]
  end
  function Dx.gmaxMoveOf(x)
    local n, regional = nationalOf(x)
    return n and not regional and H.gmaxForms[n] or nil
  end
  function Dx.hasGmaxForm(x) return Dx.gmaxMoveOf(x) ~= nil end
  function Dx.canGigantamax(mon) return Dx.hasFactor(mon) and Dx.hasGmaxForm(mon) and Dx.canDynamax(mon) end
  function Dx.hpMult(level) return 1.5 + 0.05 * math.max(0, math.min(10, tonumber(level) or 0)) end
  function Dx.raidStartLevel(stars, rng)
    local row = START[math.max(1, math.min(#START, tonumber(stars) or 1))]
    return math.min(10, row[1] + (rng or math.random)(0, row[2] - 1))
  end
  if H.dex then H.dex.dynamax = Dx end
end
