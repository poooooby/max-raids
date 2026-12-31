-- The party and its Pokemon on HeartGold, in the shapes the raid reads (the Gen 3 engine's pokemon,
-- runtime, summary_data, party and dex modules). A party record becomes a "view": a plain table with the
-- Gen 3 fields, kept for as long as its record is, and brought up to date once a frame.
return function(mod, H)
  local stand = H.stand
  local floor, max, min = math.floor, math.max, math.min
  local weak = { __mode = "k" }
  local viewOf, recordOf = setmetatable({}, weak), setmetatable({}, weak)
  H.viewOf, H.recordOf = viewOf, recordOf

  -- (a record's own word for a condition -> the raid's)
  local SHORT = { sleep = "SLP", poison = "PSN", burn = "BRN", freeze = "FRZ", paralyze = "PAR", toxic = "TOX" }
  H.conditions = SHORT
  local STAT = { "hp", "atk", "def", "spe", "spa", "spd" }   -- (the records' order)
  local GENDER = { [0] = "M", "F", "U" }

  local Pokemon = {}
  stand["src.core.game3.pokemon"] = Pokemon

  local function named(list, fallback)
    local out = {}
    for i, k in ipairs(STAT) do
      local v = type(list) == "table" and list[i]
      out[k] = tonumber(v) or (type(list) == "number" and list) or fallback
    end
    return out
  end
  H.named = named

  -- what of a record its stats hang on
  function H.signature(rec)
    local iv, ev = rec.ivs, rec.evs
    local s = rec.species * 1000 + (rec.form or 0) + (rec.level or 5) / 128 + (rec.maxHp or 0) * 1e6
    for i = 1, 6 do
      s = s + (type(iv) == "table" and iv[i] or 0) * i * 0.001953125 + (type(ev) == "table" and ev[i] or 0) * i * 7
    end
    return s + (rec.item or 0) * 1e10 + (rec.experience or 0) * 1e-7
  end

  local function refresh(v, rec)
    v.hp = rec.hp or v.maxHp
    v.status = SHORT[rec.status]
    v.nickname = rec.nickname
    local sig = H.signature(rec)
    if v._sig == sig then return v end
    local ok, why = pcall(H.readMon, v, rec)
    if not ok then
      if not v._warned then
        v._warned = true
        mod.log:warn("%s: a party Pokemon could not be read (%s)", H.name, tostring(why))
      end
      return v
    end
    v._sig = sig
    return v
  end
  -- a view's lasting fields from its record
  function H.readMon(v, rec)
    local Roster, Merge = H.g4("battle.Roster"), H.engine("src.mods.Merge")
    local mon = Roster.mon(H.cart(), Merge.deepCopy(rec))
    v.species, v.speciesId, v.form, v.level = rec.species, rec.species, mon.form or 0, mon.level
    v.maxHp, v.hp = mon.maxHp, mon.hp
    v.attack, v.defense, v.speed, v.spAtk, v.spDef = mon.attack, mon.defense, mon.speed, mon.specialAttack, mon.specialDefense
    v.type1, v.type2 = mon.primary, mon.secondary
    v.abilityId, v.friendship, v.exp = mon.ability, mon.friendship, mon.experience
    v.personality = rec.pid or 0
    v.item = rec.item or 0
    v.genderNum = mon.gender
    v.isEgg = rec.egg and true or false
    v.name = rec.egg and H.message(237, 494) or mon.name
    v.ivs, v.evs = named(rec.ivs or rec.iv, 15), named(rec.evs, 0)
    local Shiny = H.g4("battle.Shiny")
    v.isShiny = Shiny ~= nil and Shiny.of(H.player(), rec) and true or false
    v.moves, v.pp, v.maxPp = {}, {}, {}
    for i, m in ipairs(mon.moves or {}) do
      v.moves[i], v.pp[i], v.maxPp[i] = m.id, mon.pp[m.key], m.maxPP
    end
    local lo, hi = mon.growth and mon.growth.u32(mon.level * 4) or 0, mon.growth and mon.level < 100 and mon.growth.u32(mon.level * 4 + 4) or 0
    v.expShare = hi > lo and max(0, min(1, ((mon.experience or lo) - lo) / (hi - lo))) or 1
  end
  function H.view(rec)
    if type(rec) ~= "table" then return nil end
    local v = viewOf[rec]
    if not v then
      v = {}
      viewOf[rec] = v
      recordOf[v] = rec
    end
    return refresh(v, rec)
  end

  -- ------- the session (src.core.game3.runtime)

  local session = { party = {}, bag = {}, dex = {} }
  local sessionAt = -1
  function H.touch() sessionAt = -1 end
  stand["src.core.game3.runtime"] = {
    getSession = function()
      local p = H.player()
      if not p then return nil end
      -- (read again once a frame, not at each of the raid's asks)
      local now = love.timer.getTime()
      if now - sessionAt > 0.004 or session._p ~= p then
        sessionAt = now
        session._p = p
        session.version = H.version
        session.name, session.playerName = p.name, p.name
        session.trainerId, session.otId = p.trainerId or 0, p.trainerId or 0
        session.secretId, session.otSecretId = p.secretId or 0, p.secretId or 0
        session.money = p.money
        local party = session.party
        local n = 0
        for _, rec in ipairs(p.party or {}) do n = n + 1; party[n] = H.view(rec) end
        for i = #party, n + 1, -1 do party[i] = nil end
      end
      return session
    end,
  }

  -- the PC's 18 boxes of 30 (the game's own places): { count, size, active, name(box), at(box, slot) }
  function H.boxes()
    local p, Roster = H.player(), H.g4("battle.Roster")
    if not (p and Roster and Roster.boxSlots) then return nil end
    local ok, slots, active = true, {}, 1
    if p.box then ok, slots, active = pcall(Roster.boxSlots, p) end
    if not ok then return nil end
    return {
      count = 18, size = 30, active = active,
      name = function(box)
        return p.boxNames and p.boxNames[tostring(box)] or H.message(24, 5 + box) or tostring(box)
      end,
      at = function(box, slot) return H.view(slots[(box - 1) * 30 + slot]) end,
    }
  end

  -- ------- species facts

  -- the cartridge's species, 1 to 493, and those a mod registered (WoobleDex's), which have numbers of
  -- their own from 552 and a National No. beside them
  H.lastSpecies = 493
  function H.species() return H.g4("Species") end
  local function known(species)
    if not species then return false end
    if species >= 1 and species <= H.lastSpecies then return true end
    local Species = H.species()
    return Species ~= nil and Species.added ~= nil and Species.added(species) == true
  end
  local function personal(species, form)
    local Forms = H.g4("Forms")
    local cart = H.cart()
    if not (Forms and cart and known(species)) then return nil end
    return cart:member("a/0/0/2", Forms.index(species, form or 0))
  end
  local function message(bank, id)
    local Data, cart = H.g4("battle.Data"), H.cart()
    return Data and cart and Data.message(cart, bank, id) or nil
  end
  H.personal, H.message = personal, message

  -- (a mod's species by National No.: the lowest number of those that share one, the others its forms;
  -- kept once an adventure is open, every mod having registered by then)
  local byNational = nil
  H.atEnd(function() byNational = nil end)
  function H.nationalOf(species) return H.g4("Species").national(H.cart(), species) end
  function Pokemon.speciesFromNational(n)
    n = tonumber(n)
    if not n or n < 1 then return nil end
    if n <= H.lastSpecies then return n end
    if byNational then return byNational[n] end
    local Species, cart = H.species(), H.cart()
    if not (Species and Species.list and cart) then return nil end
    local out = {}
    for _, species in ipairs(Species.list(cart)) do
      local own = H.nationalOf(species)
      if not out[own] or species < out[own] then out[own] = species end
    end
    if H.player() then byNational = out end
    return out[n]
  end
  function Pokemon.national(species)
    species = tonumber(species)
    if not known(species) then return nil end
    if species <= H.lastSpecies then return species end
    return H.nationalOf(species)
  end
  function H.hasNational(n) return Pokemon.speciesFromNational(n) ~= nil end
  function Pokemon.speciesOf(mon) return type(mon) == "table" and mon.species or tonumber(mon) end
  function Pokemon.isEgg(mon) return type(mon) == "table" and mon.isEgg == true end
  function Pokemon.name(species) return message(237, tonumber(species)) or "?" end
  function Pokemon.keyName(species)
    local ids = H.ids()
    return ids and tonumber(species) and ids:name("species", tonumber(species)) or nil
  end
  function Pokemon.speciesFromName(name)
    local ids = H.ids()
    return ids and ids:id("species", name) or nil
  end
  function Pokemon.displayName(mon)
    if type(mon) ~= "table" then return Pokemon.name(mon) end
    if mon.isEgg then return message(237, 494) or "Egg" end
    if type(mon.nickname) == "string" and mon.nickname ~= "" then return mon.nickname end
    return Pokemon.name(mon.species)
  end
  -- (its record in the mod API: types, base stats, moves and evolutions as other mods left them)
  local function record(species)
    species = tonumber(species)
    local ids = H.ids()
    return ids and known(species) and H.record("pokemon", ids:name("species", species)) or nil
  end
  local function number(kind, id) local ids = H.ids(); return ids and id and ids:id(kind, id) or nil end
  function Pokemon.types(species)
    local d = personal(tonumber(species))
    return d and { d:byte(7), d:byte(8) } or { 0, 0 }
  end
  function Pokemon.stats(species)
    local rec = record(species)
    local s = rec and rec.baseStats
    if not s then return nil end
    return { hp = s.hp, atk = s.attack, def = s.defense, spe = s.speed, spa = s.specialAttack, spd = s.specialDefense }
  end
  function Pokemon.abilities(species)
    local rec = record(species)
    local own = rec and rec.native and rec.native.abilities
    return own and { own[1] or 0, own[2] or 0 } or { 0, 0 }
  end
  function Pokemon.gender(species, personality)
    local rec = record(species)
    local ratio = rec and tonumber(rec.genderRatio)
    if not ratio or ratio == 255 then return "U" end
    return (ratio == 254 or (tonumber(personality) or 0) % 256 < ratio) and "F" or "M"
  end
  function Pokemon.growthRate() return 0 end
  function Pokemon.isShiny(mon) return type(mon) == "table" and mon.isShiny == true end
  function Pokemon.playerSecretId() local p = H.player(); return p and p.secretId or 0 end
  function Pokemon.applyStats(mon) return mon end
  -- (the last four its level gives it)
  function Pokemon.movesAtLevel(species, level)
    local rec, out = record(species), {}
    if not rec then return out end
    local function add(move)
      local id = number("move", move)
      if not id then return end
      for _, known in ipairs(out) do if known == id then return end end
      if #out == 4 then table.remove(out, 1) end
      out[#out + 1] = id
    end
    for _, move in ipairs(rec.level1Moves or {}) do add(move) end
    for _, row in ipairs(rec.learnset or {}) do if row.level <= level then add(row.move) end end
    return out
  end
  -- the machines: items 328 (TM01) to 419 (TM92)
  function Pokemon.moveFromTmItem(item)
    local Inventory = H.g4("Inventory")
    return Inventory and item >= 328 and item <= 419 and Inventory.move(item) or nil
  end
  function Pokemon.evolutions(species)
    local rec, out = record(species), {}
    for _, row in ipairs(rec and rec.evolutions or {}) do
      local target = number("species", row.species)
      if target then out[#out + 1] = { method = row.method, param = row.level or row.param or 0, target = target } end
    end
    return out
  end
  function Pokemon.dexEntry(species)
    local rec = record(species)
    local m = rec and rec.dexEntry and tonumber(rec.dexEntry.heightM)
    return m and { heightM = m } or nil
  end

  -- ------- pictures, the mod API's: the cartridge's own (80 x 80 a Pokemon, 32 x 32 an icon), or
  -- another mod's in their place

  local GENDERS = { [0] = "male", "female", "genderless" }
  local pictures = {}   -- key -> { image, quad, w, h } | false
  H.atEnd(function() pictures = {} end)
  local function picture(kind, species, opts, key)
    local a = pictures[key]
    if a ~= nil then return a or nil end
    local art, why
    if opts.slot then art, why = H.world("picture", kind, nil, opts)
    else art, why = H.world("picture", kind, Pokemon.keyName(species), opts) end
    if not (art and art.image) then
      -- (asked again later while the game is still starting; a picture it has not is said once)
      if H.player() then
        pictures[key] = false
        mod.log:warn("%s: no %s picture for species %s (%s)", H.name, kind, tostring(species), tostring(why))
      end
      return nil
    end
    a = { image = art.image, quad = art.quad, w = art.width, h = art.height, frames = 1 }
    a.quads = { [0] = art.quad }
    pictures[key] = a
    return a
  end
  -- (asked every frame for each of the four: its key is made once a look)
  local keys = setmetatable({}, weak)
  local function partySlot(rec)
    local p = H.player()
    for i, r in ipairs(p and p.party or {}) do if r == rec then return i end end
    return nil
  end
  local function monPicture(mon, side)
    local k = keys[mon]
    if not k or k.sig ~= mon._sig or k.species ~= mon.species then
      k = { sig = mon._sig, species = mon.species }
      k.key = table.concat({ tostring(mon.species), tostring(mon.form or 0), tostring(mon.genderNum), tostring(mon.isShiny),
        tostring(mon.species == 327 and mon.personality or 0) }, ":")   -- (Spinda: its own spots)
      k.front, k.back = k.key .. ":front", k.key .. ":back"
      keys[mon] = k
    end
    local a = pictures[k[side]]
    if a ~= nil then return a or nil end
    -- (one of the party by its place, so its own spots and any mod's picture of it are right)
    local slot = recordOf[mon] and partySlot(recordOf[mon])
    if slot then return picture("pokemon", mon.species, { slot = slot, side = side }, k[side]) end
    return picture("pokemon", mon.species, { side = side, form = mon.form or 0, shiny = mon.isShiny == true,
      gender = GENDERS[mon.genderNum] }, k[side])
  end
  function Pokemon.monBackPic(mon) return monPicture(mon, "back") end
  function Pokemon.monFrontPic(mon) return monPicture(mon, "front") end
  -- (asked every frame for a Dynamax boss: the last answer kept)
  local lastFront = {}
  function Pokemon.frontPic(species, form, shiny)
    if lastFront.pic and lastFront.species == species and lastFront.shiny == shiny then return lastFront.pic end
    local female = Pokemon.gender(species, 255) == "F"
    lastFront.species, lastFront.shiny = species, shiny
    lastFront.pic = picture("pokemon", species, { side = "front", form = form or 0, shiny = shiny == true,
      gender = female and "female" or nil }, ("wild:%s:%s:%s"):format(species, form or 0, tostring(shiny == true)))
    return lastFront.pic
  end
  H.atEnd(function() lastFront.pic = nil end)
  local eggOpts = { egg = true }
  function Pokemon.monIcon(mon)
    local species = Pokemon.speciesOf(mon)
    local form = type(mon) == "table" and mon.form or 0
    if type(mon) == "table" and mon.isEgg then return picture("icon", species, eggOpts, "egg") end
    local key = species * 100 + form
    if pictures[key] ~= nil then return pictures[key] or nil end
    return picture("icon", species, { form = form }, key)
  end

  -- ------- the summary's facts, the party, the Pokedex

  stand["src.core.game3.summary_data"] = {
    gender = function(mon)
      local g = GENDER[mon.genderNum]
      return (g == "M" or g == "F") and g or ""
    end,
    expProgress = function(mon) return { progressPercent = mon.expShare or 0 } end,
  }
  stand["src.core.game3.dex"] = {
    isCaught = function(_, species)
      local p = H.player()
      local Species = H.species()
      local key = Species and Species.key and Species.key(tonumber(species) or 0) or tostring(species)
      return p ~= nil and p.caught ~= nil and p.caught[key] == true
    end,
  }

  -- the raid's caught Pokemon, put in the party or the Box as the game's own catch does (registered in
  -- the Pokedex, its memo written). want = { species, level, pid, ivs = { hp, atk, ... }, ball }
  -- -> view, toPC | nil, why
  function H.catch(want)
    local p, cart = H.player(), H.cart()
    local Roster, Rules = H.g4("battle.Roster"), H.g4("battle.Rules")
    if not (p and cart and Roster and Rules) then return nil, "no adventure is open" end
    if not Roster.hasSpace(p) then return nil, "no room" end
    local ivs = {}
    for i, k in ipairs(STAT) do ivs[i] = want.ivs and tonumber(want.ivs[k]) or love.math.random(0, 31) end
    local ok, rec, boxed = pcall(function()
      local wild = Roster.mon(cart, { species = want.species, level = want.level, pid = want.pid, ivs = ivs,
        gender = H.g4("Identity").gender(cart, want.species, want.pid) })
      return Roster.catch(p, wild, want.ball)
    end)
    if not ok or not rec then return nil, tostring(rec or "no room") end
    H.touch()
    return H.view(rec), boxed == true
  end
end
