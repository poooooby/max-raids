-- The battle's engine on HeartGold, in the shapes src/battle.lua reads (the Gen 3 engine's
-- battle.moves, damage, types, adapter, state, rules and held_items modules): the cartridge's moves,
-- with the physical / special split each has there, and the DS engine's own damage
-- (src/core/game4/battle/Damage.lua), its abilities and held items with it. The raid's battlers keep
-- their Gen 3 shape; each has a DS one beside it, filled in again before a hit.
return function(_, H)
  local stand = H.stand
  local floor, max, min = math.floor, math.max, math.min
  local weak = { __mode = "k" }
  local Extra = H.moveTable()

  -- ------- moves

  -- who a move falls on, by the bits the raid reads (Gen 3's): DS number -> Gen 3's
  local TARGET = { [0] = 0, [1] = 1, [2] = 4, [4] = 8, [8] = 32, [16] = 16, [32] = 16, [64] = 16, [128] = 64,
    [256] = 16, [512] = 16, [1024] = 0 }
  local Moves = {}
  stand["src.core.game3.battle.moves"] = Moves
  local moveRecords = {}
  function Moves.numForName(name)
    local ids = H.ids()
    return ids and ids:id("move", tostring(name):upper():gsub("[%s%-]", "_")) or nil
  end
  function Moves.get(ref)
    local num = tonumber(ref) or Moves.numForName(ref)
    if not num or num < 1 then return nil end
    if moveRecords[num] then return moveRecords[num] end
    local Data, cart, ids = H.g4("battle.Data"), H.cart(), H.ids()
    if not (Data and cart and ids) then return nil end
    -- (the cartridge's 467, and those a mod registered)
    local name = ids:name("move", num)
    if not name then return nil end
    local m = Data.move(cart, num, {})
    local own = Extra[name]
    local rec = { id = name, numId = num, name = m.name, type = m.type, power = m.power, accuracy = m.accuracy,
      pp = m.maxPP, priority = m.priority, flags = m.flags, target = TARGET[m.target] or 0, category = m.category,
      -- (the Gen 3 effect the raid's rules know it by; the cartridge's own for the damage)
      effect = own and own.effect or (m.effect <= 213 and m.effect or 0), effect4 = m.effect,
      secondaryChance = own and own.chance or m.chance }
    moveRecords[num] = rec
    return rec
  end
  function Moves.displayName(num) local m = Moves.get(num); return m and m.name or nil end

  -- (WoobleDex's answers on the newer moves, kept in data/gen4_moves.lua)
  local function extraOf(ref)
    local name = type(ref) == "string" and ref or (H.ids() and tonumber(ref) and H.ids():name("move", tonumber(ref)))
    return name and Extra[name] or nil
  end
  H.moveFacts = extraOf
  H.dex = {
    moveExtra = function(ref) local e = extraOf(ref); return e and e.extra or nil end,
    moveRule = function(ref)
      local e = extraOf(ref)
      if not e then return nil, nil end
      return e.rule, e.hits
    end,
  }

  -- ------- types (numbered as Gen 3's; a Fairy is neutral to all, the game having none)

  stand["src.core.game3.battle.types"] = {
    effectiveness = function(moveType, t1, t2)
      local Types = H.g4("battle.Types")
      if not Types then return 1 end
      local m = Types.matchup(moveType, t1) or 1
      if t2 and t2 ~= t1 then m = m * (Types.matchup(moveType, t2) or 1) end
      return m
    end,
  }
  stand["src.core.game3.battle.rules"] = {
    ACCURACY_STAGE = {
      [-6] = { 33, 100 }, [-5] = { 36, 100 }, [-4] = { 43, 100 }, [-3] = { 50, 100 },
      [-2] = { 60, 100 }, [-1] = { 75, 100 }, [0] = { 1, 1 }, [1] = { 133, 100 },
      [2] = { 166, 100 }, [3] = { 2, 1 }, [4] = { 233, 100 }, [5] = { 133, 50 }, [6] = { 3, 1 },
    },
  }

  -- ------- battlers and abilities

  stand["src.core.game3.battle.state"] = {
    makeBattler = function(mon, side)
      return { mon = mon, species = mon.species, type1 = mon.type1, type2 = mon.type2 ~= mon.type1 and mon.type2 or nil,
        side = side, stages = { attack = 0, defense = 0, spAtk = 0, spDef = 0, speed = 0, accuracy = 0, evasion = 0 },
        status = mon.status, item = mon.item, ability = mon.abilityId or 0 }
    end,
  }
  local names, numbers = {}, {}
  local Abilities = H.generation == 4 and H.g4("battle.Abilities")
  for name, id in pairs(Abilities or {}) do
    if type(id) == "number" then names[id], numbers[name] = name, id end
  end
  H.abilityNames, H.abilityNumbers = names, numbers
  local function abilityNum(b)
    if b.abilitySuppressed then return 0 end
    local a = b.raidAbility or b.ability
    return type(a) == "string" and (numbers[a] or 0) or tonumber(a) or 0
  end
  local Adapter = { ABILITY_BY_ID = names }
  Adapter.__index = Adapter
  function Adapter.new(st) return setmetatable({ st = st }, Adapter) end
  function Adapter:abilityOf(b)
    if b.abilitySuppressed then return nil end
    return names[abilityNum(b)]
  end
  stand["src.core.game3.battle.adapter"] = Adapter

  -- ------- damage

  local LONG = { SLP = "sleep", PSN = "poison", BRN = "burn", FRZ = "freeze", PAR = "paralyze", TOX = "toxic" }
  local WEATHER = { SUN = "sun", RAIN = "rain", SAND = "sand", HAIL = "hail" }
  local STAGE = { attack = "attack", defense = "defense", spAtk = "specialAttack", spDef = "specialDefense",
    speed = "speed", accuracy = "accuracy", evasion = "evasion" }
  local IVS = { "hp", "atk", "def", "spe", "spa", "spd" }
  local weights = {}
  local function weightOf(species)
    if weights[species] then return weights[species] end
    local text = H.message(812, species)
    local pounds = text and tonumber(text:match("[%d.]+"))
    weights[species] = pounds and floor(pounds * 4.5359237 + 0.5) or 0
    return weights[species]
  end
  local ds = setmetatable({}, weak)
  local function dsOf(b)
    local g = ds[b]
    if not g then
      g = { stages = {}, volatile = {}, side = { state = {}, field = {} }, ivs = {}, moves = {}, pp = {} }
      ds[b] = g
    end
    local m, v = b.mon, g.volatile
    g.name, g.species, g.level = b.name or "?", b.species, m.level
    g.hp, g.maxHp = max(1, tonumber(b.hp or m.hp) or 1), max(1, tonumber(b.maxHp or m.maxHp) or 1)
    local own = b.__ndxStat
    g.attack = own and own.attack or m.attack
    g.defense = own and own.defense or m.defense
    g.specialAttack = own and own.spAtk or m.spAtk
    g.specialDefense = own and own.spDef or m.spDef
    g.speed = own and own.speed or m.speed
    g.primary, g.secondary = b.type1, b.type2 or b.type1
    g.ability, g.status = abilityNum(b), LONG[b.status]
    for k, name in pairs(STAGE) do g.stages[name] = b.stages[k] or 0 end
    for i, k in ipairs(IVS) do g.ivs[i] = m.ivs and m.ivs[k] or 15 end
    g.gender, g.pid, g.friendship = m.genderNum, m.personality or 0, m.friendship or 70
    g.weight = weightOf(b.species)
    v.charged, v.helped, v.identified = b.expCharged and true or nil, b.expHelpingHand and true or nil, b.expIdentified and true or nil
    local Holding, item = H.g4("battle.Holding"), tonumber(b.item) or 0
    if g._item ~= item then g._item, g.holds = item, item > 0 and Holding and (Holding.record(H.cart(), item)) or nil end
    for _, mv in ipairs(b.moves or {}) do if mv.num then g.pp[tostring(mv.num)] = mv.pp end end
    return g
  end

  local Damage = {}
  stand["src.core.game3.battle.damage"] = Damage
  function Damage.applyStage(value, stage)
    stage = max(-6, min(6, floor(tonumber(stage) or 0)))
    return floor((tonumber(value) or 0) * (2 + max(0, stage)) / (2 - min(0, stage)))
  end
  local function randomOf(rng) return function(n) return rng and rng(1, n) or love.math.random(n) end end
  -- (what a power worked out by the raid's own rules replaces)
  local plain = setmetatable({}, weak)
  local function withoutPower(effect)
    if not (effect and effect.power) then return effect end
    if not plain[effect] then plain[effect] = { critical = effect.critical, damage = effect.damage, full = effect.full } end
    return plain[effect]
  end
  function Damage.calc(att, def, ref, o)
    local D, Effects = H.g4("battle.Damage"), H.g4("battle.Effects")
    local a, t = dsOf(att), dsOf(def)
    a.volatile.focus = o.highCrit and true or nil
    a.volatile.mud, a.volatile.water = o.mudSport and true or nil, o.waterSport and true or nil
    a.side.state.reflect, a.side.state.lightScreen = 0, 0
    local s = t.side.state
    s.reflect, s.lightScreen = o.reflect and 1 or 0, o.lightScreen and 1 or 0
    local move = { id = ref.numId or 0, key = tostring(ref.numId or 0), name = ref.name or ref.id, type = ref.type,
      power = o.power or ref.power, category = ref.category or 0, effect = ref.effect4 or 0, flags = ref.flags or 0,
      contact = (ref.flags or 0) % 2 == 1, target = 0, accuracy = ref.accuracy, priority = ref.priority, chance = 0 }
    local effect = (ref.numId or 0) > 0 and Effects.of(move) or nil
    if o.power then effect = withoutPower(effect) end
    local x = { user = a, target = t, move = move, random = randomOf(o.rng), weather = WEATHER[o.weatherKind or ""],
      effect = effect, opts = { cart = H.cart() }, crits = nil, crumbles = ref.effect == 7 or nil }
    if o.forceCrit ~= nil then x.crits = o.forceCrit == true end
    if ref.effect == 135 and effect and effect.before then pcall(effect.before, x) end   -- (Hidden Power's type)
    local ok, ready = pcall(D.ready, x)
    if not (ok and ready) then
      x.effect, x.power = withoutPower(effect), nil
      D.ready(x)
    end
    local dmg = D.roll(x)
    -- (two of the four or more behind a screen share it: two thirds, not a half)
    if o.doubleScreens and not x.critical and ((x.special and o.lightScreen) or (not x.special and o.reflect)) then
      dmg = floor(dmg * 4 / 3)
    end
    return x.multiple == 0 and 0 or dmg, { effectiveness = x.multiple, critical = x.critical == true, moveType = x.move.type }
  end
  -- (a confused battler's blow on itself)
  function Damage.base(b)
    return H.g4("battle.Damage").own(dsOf(b))
  end

  -- ------- held items, by what the raid does with them (its names are Gen 3's hold effects)

  local HOLD = {
    RESTORE_HP = 1, CURE_PAR = 2, CURE_SLP = 3, CURE_PSN = 4, CURE_BRN = 5, CURE_FRZ = 6,
    RESTORE_PP = 7, CURE_CONFUSION = 8, CURE_STATUS = 9, CONFUSE_SPICY = 10, CONFUSE_DRY = 11,
    CONFUSE_SWEET = 12, CONFUSE_BITTER = 13, CONFUSE_SOUR = 14, ATTACK_UP = 15, DEFENSE_UP = 16,
    SPEED_UP = 17, SP_ATTACK_UP = 18, SP_DEFENSE_UP = 19, CRITICAL_UP = 20, RANDOM_STAT_UP = 21,
    EVASION_UP = 22, RESTORE_STATS = 23, MACHO_BRACE = 24, QUICK_CLAW = 26, CURE_ATTRACT = 28,
    CHOICE_BAND = 29, FLINCH = 30, FOCUS_BAND = 39, SCOPE_LENS = 41, LEFTOVERS = 43, SHELL_BELL = 62,
  }
  local ITEM = {
    [149] = { "CURE_PAR" }, [150] = { "CURE_SLP" }, [151] = { "CURE_PSN" }, [152] = { "CURE_BRN" }, [153] = { "CURE_FRZ" },
    [154] = { "RESTORE_PP", 10 }, [155] = { "RESTORE_HP", 10 }, [156] = { "CURE_CONFUSION" }, [157] = { "CURE_STATUS" },
    [159] = { "CONFUSE_SPICY", 8 }, [160] = { "CONFUSE_DRY", 8 }, [161] = { "CONFUSE_SWEET", 8 },
    [162] = { "CONFUSE_BITTER", 8 }, [163] = { "CONFUSE_SOUR", 8 },
    [201] = { "ATTACK_UP", 4 }, [202] = { "DEFENSE_UP", 4 }, [203] = { "SPEED_UP", 4 }, [204] = { "SP_ATTACK_UP", 4 },
    [205] = { "SP_DEFENSE_UP", 4 }, [206] = { "CRITICAL_UP", 4 }, [207] = { "RANDOM_STAT_UP", 4 },
    [213] = { "EVASION_UP", 10 }, [214] = { "RESTORE_STATS" }, [215] = { "MACHO_BRACE" }, [217] = { "QUICK_CLAW", 20 },
    [219] = { "CURE_ATTRACT" }, [220] = { "CHOICE_BAND" }, [221] = { "FLINCH", 10 }, [230] = { "FOCUS_BAND", 10 },
    [232] = { "SCOPE_LENS" }, [234] = { "LEFTOVERS", 10 }, [253] = { "SHELL_BELL", 8 }, [255] = { "EVASION_UP", 10 },
    [287] = { "CHOICE_BAND" }, [297] = { "CHOICE_BAND" },
  }
  -- (a nature's liking for the flavours: raised Attack spicy, Defense sour, Speed sweet, Sp. Atk dry,
  -- Sp. Def bitter; the flavours here are 0 spicy, 1 dry, 2 sweet, 3 bitter, 4 sour)
  local FLAVOR = { [0] = 0, 4, 2, 1, 3 }
  local CHOICE_SCARF = 287
  stand["src.core.game3.battle.held_items"] = {
    HOLD = HOLD,
    of = function(b)
      local item = tonumber(b.item) or 0
      -- (Sitrus: a quarter of the HP in Gen 4, as Sword / Shield's)
      if item == 158 then return HOLD.RESTORE_HP, max(1, floor((b.mon.maxHp or 4) / 4)), item end
      local row = ITEM[item]
      if not row then return 0, 0, item end
      return HOLD[row[1]], row[2] or 0, item
    end,
    flavorRelation = function(personality, flavor)
      local n = (tonumber(personality) or 0) % 25
      local up, down = FLAVOR[floor(n / 5)], FLAVOR[n % 5]
      if up == down then return 0 end
      return flavor == up and 1 or flavor == down and -1 or 0
    end,
    -- (Choice Scarf: src/battle.lua's A.speed)
    speed = function(b, value)
      if b.item == CHOICE_SCARF and not b.dmax then return floor(value * 3 / 2) end
      return value
    end,
  }
end
