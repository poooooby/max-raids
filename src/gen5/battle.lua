-- The battle's engine on Black and White: src/gen4/battle.lua's shapes over these games' own moves and
-- damage (src/core/game5/battle/). A hit is worked out by the engine's Battle:blow on a battle that
-- holds just the two of them: their stats, stages, abilities and items as the raid has them.
return function(_, H)
  local stand = H.stand
  local floor, max, min = math.floor, math.max, math.min
  local weak = { __mode = "k" }
  local bitlib = require("bit")

  -- ------- moves

  -- who a move falls on, by the bits the raid reads (Gen 3's)
  local TARGET = { [0] = 0, [1] = 16, [2] = 16, [3] = 0, [4] = 32, [5] = 8, [6] = 16, [7] = 16, [8] = 16, [9] = 4,
    [10] = 16, [11] = 64, [12] = 16, [13] = 0 }
  -- (contact, Protect, Magic Coat, Snatch, Mirror Move: this game's bit -> Gen 3's)
  local FLAG = { [1] = 1, [8] = 2, [16] = 4, [32] = 8, [64] = 16 }
  local KINGS_ROCK = 32
  local Moves = stand["src.core.game3.battle.moves"]
  local moveRecords = {}
  function Moves.get(ref)
    local num = tonumber(ref) or Moves.numForName(ref)
    if not num or num < 1 then return nil end
    if moveRecords[num] then return moveRecords[num] end
    local data, ids = H.data(), H.ids()
    local name = data and ids and ids:name("move", num)
    if not name then return nil end
    local m = data:move(num)
    local own = H.moveFacts(name)
    local bytes = H.cart():member("a/0/2/1", num)
    local word, flags = bytes:byte(33) + bytes:byte(34) * 256, 0
    for theirs, ours in pairs(FLAG) do if bitlib.band(word, theirs) ~= 0 then flags = flags + ours end end
    if m.category ~= 0 then flags = flags + KINGS_ROCK end
    local rec = { id = name, numId = num, name = m.name, type = H.typeOf(m.kind), power = m.power,
      accuracy = m.accuracy > 100 and 0 or m.accuracy, pp = m.pp, priority = m.priority, flags = flags,
      target = TARGET[m.target] or 0, category = m.category == 0 and 2 or m.category - 1,
      effect = own and own.effect or (m.effect <= 213 and m.effect or 0), effect5 = m.effect,
      secondaryChance = own and own.chance or max(m.chance, m.flinch, m.changes[1] and m.changes[1].chance or 0) }
    moveRecords[num] = rec
    return rec
  end

  -- ------- abilities: Gen 4's names, and the cartridge's own for the newer ones

  local names, numbers = H.abilityNames, H.abilityNumbers
  local filled = false
  local function fill()
    if filled or not H.game() or not H.game().text then return end
    filled = true
    local spell = H.engine("src.mods.UnifiedIds").spell
    for id = 1, 164 do
      if not rawget(names, id) then
        local name = spell(H.words(182, id) or "")
        if name then names[id], numbers[name] = name, id end
      end
    end
  end
  local function lazy(t)
    setmetatable(t, { __index = function(_, k)
      if filled then return nil end
      fill()
      return rawget(t, k)
    end })
  end
  lazy(names)
  lazy(numbers)

  -- ------- damage

  local CONDITION = { PAR = 1, SLP = 2, FRZ = 3, BRN = 4, PSN = 5, TOX = 6 }
  local WEATHER = { SUN = "sun", RAIN = "rain", SAND = "sand", HAIL = "hail" }
  local ELEMENT = { sun = 9, rain = 10, sand = 5, hail = 14 }
  local STAGE = { attack = 2, defense = 3, speed = 4, spAtk = 5, spDef = 6, accuracy = 7, evasion = 8 }
  local IVS = { "hp", "atk", "def", "spe", "spa", "spd" }
  local ds = setmetatable({}, weak)
  local function dsOf(b)
    local g = ds[b]
    if not g then g = { stages = {}, stats = {}, ivs = {}, kinds = {} }; ds[b] = g end
    local m = b.mon
    g.id, g.form, g.level = b.species, m.form or 0, m.level
    g.hp, g.maxHp = max(1, tonumber(b.hp or m.hp) or 1), max(1, tonumber(b.maxHp or m.maxHp) or 1)
    local own, s = b.__ndxStat, g.stats
    s[1], s[2], s[3] = g.maxHp, own and own.attack or m.attack, own and own.defense or m.defense
    s[4], s[5], s[6] = own and own.speed or m.speed, own and own.spAtk or m.spAtk, own and own.spDef or m.spDef
    for i, k in ipairs(IVS) do g.ivs[i] = m.ivs and m.ivs[k] or 15 end
    g.iv = g.ivs[1]
    for k, i in pairs(STAGE) do g.stages[i] = b.stages[k] or 0 end
    g.stages.identified = b.expIdentified and true or nil
    -- (no ability: a number the engine has nothing for)
    local ability = b.raidAbility or b.ability
    if type(ability) == "string" then ability = numbers[ability] end
    g.ability = not b.abilitySuppressed and tonumber(ability) or 0
    if g.ability == 0 then g.ability = 999 end
    local item = tonumber(b.item) or 0
    g.item = item > 0 and item or nil
    g.status, g.friendship = CONDITION[b.status], m.friendship or 70
    g.gender = m.genderNum ~= 2 and m.genderNum or nil
    g.kinds[1], g.kinds[2] = H.kindOf(b.type1), H.kindOf(b.type2 or b.type1)
    return g
  end

  -- the battle the two stand in. Its tables are the game's, but for the two's stats and types
  local facts, pair = {}, {}
  function facts:stat(mon, i) return mon.stats[i] end
  function facts:personal(id, form)
    local own = H.data():personal(id, form)
    -- (which of the two is asked about cannot be told when they are one species: the target)
    local g = pair.target and pair.target.id == id and pair.target.form == (form or 0) and pair.target
      or pair.user and pair.user.id == id and pair.user.form == (form or 0) and pair.user
    if not g or (own.kind == g.kinds[1] and own.secondary == g.kinds[2]) then return own end
    return setmetatable({ kind = g.kinds[1], secondary = g.kinds[2] }, { __index = own })
  end
  setmetatable(facts, { __index = function(_, key)
    local data = H.data()
    local v = data and data[key]
    if type(v) == "function" then return function(_, ...) return v(data, ...) end end
    return v
  end })
  local fight
  local function battle()
    if not fight then
      local Battle = H.g5("Battle")
      fight = setmetatable({ data = facts, stages = {}, sides = { {}, {} }, used = {}, format = 0, kind = "wild",
        say = function() end, notify = function() end, msg = function() return "" end, label = function() return "" end },
        { __index = Battle })
    end
    return fight
  end
  local function enter(att, def, o)
    local b, a, t = battle(), dsOf(att), dsOf(def)
    pair.user, pair.target = a, t
    b.stages = { [a] = a.stages, [t] = t.stages }
    b.hero, b.foe = a, t
    b.weather = WEATHER[o.weatherKind or ""]
    b.waterSport = o.waterSport and true or nil
    b.sides[1], b.sides[2] = {}, { reflect = o.reflect and 1 or nil, light = o.lightScreen and 1 or nil }
    b.format = o.doubleScreens and 1 or 0
    return b, a, t
  end

  -- ------- types: the game's chart, a pair at a time through the engine's own multiplier

  local chart = {}
  local function matchup(kind, own)
    local key = kind * 100 + own
    if chart[key] then return chart[key] end
    local b, one = battle(), { id = 1, form = 0, ability = 999, kinds = { own, own } }
    pair.user, pair.target = nil, one
    b.stages = { [one] = {} }
    local ok, k = pcall(H.g5("battle.Rules").multiplier, b, { kind = kind }, one)
    if not ok then return 1 end
    chart[key] = k
    return k
  end
  stand["src.core.game3.battle.types"].effectiveness = function(moveType, t1, t2)
    local kind, a, b = H.kindOf(moveType), H.kindOf(t1), H.kindOf(t2)
    if not (kind and a) or not H.data() or kind > 16 then return 1 end
    local k = a <= 16 and matchup(kind, a) or 1
    if b and b ~= a and b <= 16 then k = k * matchup(kind, b) end
    return k
  end

  local Damage = stand["src.core.game3.battle.damage"]
  local BATTLE_ARMOR, SHELL_ARMOR = 4, 75
  local HIGH_CRITICAL, WEATHER_BALL, MAGNITUDE, HIDDEN_POWER = 43, 203, 126, 135
  -- (the moves that give back damage taken, OHKO: the raid's own rules work them out)
  local NOT_HERE = { [26] = true, [89] = true, [144] = true, [227] = true }
  local MAGNITUDES = { { 5, 10 }, { 15, 30 }, { 35, 50 }, { 65, 70 }, { 85, 90 }, { 95, 110 }, { 100, 150 } }
  function Damage.calc(att, def, ref, o)
    local b, a, t = enter(att, def, o)
    local roll = o.rng or love.math.random
    local effect = o.power and 0 or ref.effect5 or 0
    if NOT_HERE[effect] then effect = 0 end
    local move = { id = ref.numId or 0, name = ref.name or ref.id, kind = H.kindOf(ref.type), power = o.power or ref.power or 0,
      category = (ref.category or 0) + 1, effect = effect, accuracy = ref.accuracy, priority = ref.priority or 0, target = 0 }
    if effect == WEATHER_BALL and b.weather then move.kind, move.power = ELEMENT[b.weather], move.power * 2 end
    if effect == MAGNITUDE then
      local n = roll(1, 100)
      for _, row in ipairs(MAGNITUDES) do if n <= row[1] then move.power = row[2]; break end end
    elseif effect == HIDDEN_POWER then
      local kind, power = 0, 0
      for i = 1, 6 do
        kind = kind + a.ivs[i] % 2 * 2 ^ (i - 1)
        power = power + floor(a.ivs[i] / 2) % 2 * 2 ^ (i - 1)
      end
      move.kind, move.power = 1 + floor(kind * 15 / 63), 30 + floor(power * 40 / 63)
    end
    -- (Helping Hand; Charge; Mud Sport)
    if att.expHelpingHand then move.power = floor(move.power * 1.5) end
    if att.expCharged and move.kind == 12 then move.power = move.power * 2 end
    if o.mudSport and move.kind == 12 then move.power = max(1, floor(move.power / 3)) end
    local critical
    if o.forceCrit ~= nil then critical = o.forceCrit == true
    elseif t.ability == BATTLE_ARMOR or t.ability == SHELL_ARMOR then critical = false
    else
      local high = ref.effect == HIGH_CRITICAL
      critical = roll(1, o.highCrit and (high and 3 or 4) or high and 8 or 16) == 1
    end
    local held = a.item
    local factor = H.g5("battle.Rules").multiplier(b, move, t, a)
    local dmg = factor == 0 and 0 or b:blow(a, t, move, critical)
    -- (a Gem, used up)
    if held and not a.item and o.forceCrit == nil then att.item = 0 end
    return dmg, { effectiveness = factor, critical = critical, moveType = H.typeOf(move.kind) }
  end
  function Damage.base(b)
    local e, a = enter(b, b, {})
    local Rules = H.g5("battle.Rules")
    return floor(floor((floor(2 * a.level / 5) + 2) * 40 * Rules.stat(e, a, 2) / Rules.stat(e, a, 3)) / 50) + 2
  end

  -- a nature's liking for the flavours, by the nature the Pokemon has (src/gen4/battle.lua's by its
  -- personality)
  local Held = stand["src.core.game3.battle.held_items"]
  local byPersonality = Held.flavorRelation
  function Held.flavorRelation(personality, flavor) return byPersonality(H.natures[personality] or personality, flavor) end
  H.maxMove = 559
end
