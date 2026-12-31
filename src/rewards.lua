-- After a won raid: the catch and the rewards (data/raid_rules.lua RAID.CATCH / RAID.REWARD), on the
-- engine. The catch: one throw of a ball the bag holds (used up), a chance by the tier times the
-- ball's; caught, the boss's species at its level joins the party (or the PC), registered caught in
-- the Pokedex, in that ball. The rewards: Sword / Shield's drops by tier, into the bag - Exp. Candies
-- (National Dex Gen 3's), TMs of the boss's types, berries, treasures, a Rare Candy, a PP Max for the
-- Bottle Cap (RAID.REWARD); nothing straight to the four who fought.
--   Rw = rewards(mod, { N, Bosses, Sprites, T }) ; Rw.battle = src/battle.lua's (for the TMs' moves)
--   Rw.balls() -> { { item, name, n, mult }, ... } ; Rw.chance(stars, mult) (pure)
--   Rw.throw(key, level, ball, rng, ivs, gender, shiny, sure) -> caught, { name, toPC } | why   (ivs,
--   gender, shiny: the boss's, kept)
--   Rw.rollItems(key, rng) -> { { id, n }, ... } ; Rw.give(r, rng) -> { items, firstWin }

return function(mod, deps)
  local N, Bosses, Sprites = deps.N, deps.Bosses, deps.Sprites
  local R = N.RAID
  local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil
  local Rw = {}
  -- (the TMs' item numbers: Gen 3's 50, HeartGold's 92)
  local TM_FIRST, TM_LAST = 289, 338
  if deps.gen4 then TM_FIRST, TM_LAST = 328, 419 end

  -- the words' language (src/i18n.lua; deps.T): English as it is without it
  local function plainWords(s, ...) if select("#", ...) > 0 then return s:format(...) end return s end
  local T = (deps and deps.T) or setmetatable({ mark = function(s) return s end, c = function(_, s, ...) return plainWords(s, ...) end,
    game = plainWords, t = plainWords }, { __call = function(_, s, ...) return plainWords(s, ...) end })

  -- an engine module (found ones kept: a mod's require makes garbage each call)
  local engineMods = {}
  local function engine(name)
    local m = engineMods[name]
    if m then return m end
    local ok
    ok, m = pcall(require, name)
    m = ok and type(m) == "table" and m or nil
    engineMods[name] = m
    return m
  end
  local Runtime = engine("src.core.game3.runtime")
  local Constants = engine("src.core.game3.constants")
  local Bag = engine("src.core.game3.bag")
  local ItemsData = engine("src.core.game3.items_data")
  local Party = engine("src.core.game3.party")
  local Dex = engine("src.core.game3.dex")
  local Pokemon = engine("src.core.game3.pokemon")

  local function session() return Runtime and Runtime.getSession and Runtime.getSession() or nil end

  -- an item's number for this game from its constant's name
  function Rw.itemId(name)
    local s = session()
    if not (Constants and Constants.of) then return nil end
    local version = s and s.version or "emerald"
    local okC, C = pcall(Constants.of, version)
    if not okC or not C then return nil end
    local ok, id = pcall(C.id, C, "items", name)
    return ok and tonumber(id) or nil
  end
  -- WoobleDex's items by their whole names on the DS games, where the Bag's list has room for a short one
  -- ("DynmxCrystal")
  local LONG = { DYNAMAX_CANDY = "Dynamax Candy", MAX_MUSHROOMS = "Max Mushrooms", MAX_HONEY = "Max Honey",
    DYNAMAX_CRYSTAL = "Dynamax Crystal", EXP_CANDY_XS = "Exp. Candy XS", EXP_CANDY_S = "Exp. Candy S",
    EXP_CANDY_M = "Exp. Candy M", EXP_CANDY_L = "Exp. Candy L", EXP_CANDY_XL = "Exp. Candy XL" }
  local longOf = {}
  local function longName(id)
    if longOf[id] ~= nil then return longOf[id] end
    local dx, candies = Rw.dynamax(), Rw.candyIds()
    for key, name in pairs(LONG) do
      if id == (dx and dx.ids and dx.ids[key]) or candies and id == candies[key] then longOf[id] = name return name end
    end
    longOf[id] = false
    return false
  end
  function Rw.itemName(id)
    local long = deps.gen4 and id ~= nil and longName(id)
    if long then return long end
    -- a TM by its number and move, as Sword / Shield names its TRs ("TM42 Facade")
    local n = tonumber(id)
    if n and n >= TM_FIRST and n <= TM_LAST and Pokemon and Pokemon.moveFromTmItem and Rw.battle and Rw.battle.move then
      local okM, move = pcall(Pokemon.moveFromTmItem, n)
      local okB, mv = pcall(Rw.battle.move, move)
      if okM and okB and type(mv) == "table" and mv.name then return T("TM%02d %s", n - TM_FIRST + 1, mv.name) end
    end
    if ItemsData and ItemsData.displayName then
      local ok, nm = pcall(ItemsData.displayName, id)
      if ok and type(nm) == "string" and nm ~= "" then
        nm = nm:lower():gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)
        -- (the sizes and initials stay capitals: Exp. Candy XS / XL, PP Max)
        nm = nm:gsub("%f[%w]Xs%f[%W]", "XS"):gsub("%f[%w]Xl%f[%W]", "XL"):gsub("%f[%w]Pp%f[%W]", "PP")
          :gsub("%f[%w]Tm(%d+)", "TM%1"):gsub("%f[%w]Hp%f[%W]", "HP")
        return nm
      end
    end
    return "?"
  end
  -- an item's words in the bag (one line)
  function Rw.itemDesc(id)
    if not (ItemsData and ItemsData.info) then return "" end
    local ok, info = pcall(ItemsData.info, id)
    local d = ok and type(info) == "table" and info.description or ""
    if type(d) ~= "string" then return "" end
    return (d:gsub("\n", " "):gsub("%s+", " "))
  end
  local function bagCount(id)
    local s = session()
    if not (Bag and Bag.get and s and s.bag and id) then return 0 end
    local ok, n = pcall(Bag.get, s.bag, id)
    return ok and tonumber(n) or 0
  end

  -- ------- the catch

  -- the chance of the throw (%): the tier's times the ball's; a Master Ball (mult 0) never misses
  function Rw.chance(stars, mult)
    if mult == 0 then return 100 end
    return min(100, floor((R.CATCH.CHANCE[stars] or 50) * (mult or 1) + 0.5))
  end

  -- the balls the bag holds, in CATCH.BALLS' order
  function Rw.balls()
    local out = {}
    for _, row in ipairs(R.CATCH.BALLS) do
      local id = Rw.itemId(row[1])
      local n = id and bagCount(id) or 0
      if n > 0 then out[#out + 1] = { item = id, key = row[1], name = Rw.itemName(id), n = n, mult = row[2] } end
    end
    return out
  end

  -- the throw: the ball used up, the roll; caught, the boss's species at `level` in that ball
  -- the caught Pokemon made the boss's gender: its personality moved by steps of 50 (nature = p % 25
  -- and ability = p % 2 stay) until Pokemon.gender says so, its shininess unchanged
  function Rw.keepGender(mon, species, gender)
    if not (Pokemon and Pokemon.gender and mon.personality) then return false end
    local p0 = tonumber(mon.personality) or 0
    local okG, now = pcall(Pokemon.gender, species, p0)
    if not okG or now == gender then return okG end
    local shiny0 = Pokemon.isShiny and select(2, pcall(Pokemon.isShiny, mon))
    for k = 1, 5000 do
      local p = (p0 + k * 50) % 4294967296
      local okP, g = pcall(Pokemon.gender, species, p)
      if okP and g == gender then
        mon.personality = p
        local shiny = Pokemon.isShiny and select(2, pcall(Pokemon.isShiny, mon))
        if shiny == shiny0 then return true end
        mon.personality = p0
      end
    end
    return false
  end

  -- the caught Pokemon made shiny (want) or not, as the raid rolled it: Gen 3's shininess is the trainer
  -- ids against the personality's halves, so its upper half is set (the lower kept: its gender byte
  -- and ability bit stay; its nature may change, the stats are worked out again)
  function Rw.setShiny(mon, want, rng)
    if type(mon) ~= "table" then return false end
    local bit = rawget(_G, "bit") or (pcall(require, "bit") and require("bit")) or nil
    if not bit then return false end
    local p = (tonumber(mon.personality) or 0) % 4294967296
    local full = (tonumber(mon.otId) or tonumber(mon.trainerId) or 0) % 4294967296
    local tid = full % 65536
    local sid = (tonumber(mon.otSecretId) or math.floor(full / 65536)) % 65536
    local lo, hi = p % 65536, math.floor(p / 65536)
    local value = bit.bxor(bit.bxor(tid, sid), bit.bxor(hi, lo))
    if want and value >= 8 then
      hi = bit.bxor(bit.bxor(tid, sid), lo) % 65536
      hi = bit.bxor(hi, rng and rng(0, 7) or 0)
    elseif not want and value < 8 then
      hi = bit.bxor(hi, 8)
    else
      mon.isShiny = want and true or false
      return true
    end
    mon.personality = hi * 65536 + lo
    mon.isShiny = want and true or false
    local s = session()
    if Pokemon and Pokemon.applyStats then pcall(Pokemon.applyStats, mon, s) end
    mon.hp = mon.maxHp or mon.hp
    return true
  end

  -- the caught Pokemon given a nature (0-24) and / or an ability slot (0 / 1) its boss's record
  -- fixes, with the raid's gender and shininess: a personality searched for whose low half gives the
  -- gender byte and the ability bit, whose high half the shininess, and whose whole the nature
  function Rw.shapePersonality(mon, species, gender, nature, abilityBit, shiny, rng)
    local bit = rawget(_G, "bit") or (pcall(require, "bit") and require("bit")) or nil
    if not (bit and Pokemon and Pokemon.gender and type(mon) == "table") then return false end
    local full = (tonumber(mon.otId) or tonumber(mon.trainerId) or 0) % 4294967296
    local tid = full % 65536
    local sid = (tonumber(mon.otSecretId) or math.floor(full / 65536)) % 65536
    local ts = bit.bxor(tid, sid)
    local start = rng and rng(0, 65535) or 0
    for step = 0, 65535 do
      local lo = (start + step) % 65536
      local fits = abilityBit == nil or lo % 2 == abilityBit
      if fits and (gender == "M" or gender == "F") then
        local ok, g = pcall(Pokemon.gender, species, lo)
        fits = ok and g == gender
      end
      if fits then
        -- (shiny: hi ^ lo ^ the ids under 8; not shiny: at 8 or over)
        for k = 0, 7 do
          local hi = bit.band(bit.bxor(bit.bxor(ts, lo), shiny and k or (8 + k * 8)), 65535)
          local p = hi * 65536 + lo
          if nature == nil or p % 25 == nature then
            mon.personality = p
            mon.isShiny = shiny and true or false
            if Pokemon.applyStats then pcall(Pokemon.applyStats, mon, session()) end
            mon.hp = mon.maxHp or mon.hp
            return true
          end
        end
      end
    end
    return false
  end

  -- an ability's slot (0 / 1) among a species' two, by name ("Pressure", "SWIFT_SWIM"); nil when it
  -- is neither
  function Rw.abilitySlot(species, name)
    if type(name) ~= "string" or not (Pokemon and Pokemon.abilities) then return nil end
    local want = name:upper():gsub("%s+", "_")
    local okA, Adapter = pcall(require, "src.core.game3.battle.adapter")
    local byId = okA and type(Adapter) == "table" and type(Adapter.ABILITY_BY_ID) == "table" and Adapter.ABILITY_BY_ID or {}
    local ok, pair = pcall(Pokemon.abilities, species)
    if not ok or type(pair) ~= "table" then return nil end
    for i = 1, 2 do
      local id = tonumber(pair[i]) or 0
      local nm = byId[id]
      if not nm and id > 0 and Constants and Constants.of then
        local s = session()
        local okC, C = pcall(Constants.of, s and s.version or "emerald")
        local okN, n = pcall(function() return C:name("abilities", id) end)
        nm = okC and okN and type(n) == "string" and (n:gsub("^ABILITY_", "")) or nil
      end
      if id > 0 and nm == want then return i - 1 end
    end
    return nil
  end

  -- a caught Pokemon on a DS game: its personality worked out first (the boss's gender, shininess and,
  -- fixed by its record, nature and ability), then given by the game's own catch (src/gen4/mons.lua, src/gen5/mons.lua)
  function Rw.throwGen4(b, species, level, ball, rng, ivs, gender, shiny)
    local s = session()
    if not (s and species) then return false, "no species" end
    local like = { otId = s.trainerId, otSecretId = s.secretId, personality = 0 }
    local nature = Rw.battle and Rw.battle.natureId and Rw.battle.natureId(b.nature) or nil
    if nature == nil then nature = rng and rng(0, 24) or math.random(0, 24) end
    local bit = b.ability and Rw.abilitySlot(species, b.ability) or nil
    Rw.shapePersonality(like, species, gender, nature, bit, shiny, rng)
    local mon, toPC = deps.gen4.catch({ species = species, level = level, pid = like.personality, ivs = ivs, ball = ball.item })
    if not mon then
      mod.log:warn("the caught Pokemon could not be given: %s", tostring(toPC))
      return false, "no room"
    end
    Rw.markDynamax(b, mon, rng)
    return true, { name = Pokemon.displayName(mon), toPC = toPC, mon = mon }
  end

  -- a catch's Dynamax marks, as Sword / Shield's raid catches: a Dynamax Level by the stars, and the
  -- G-Max Factor from a Gigantamax boss (kept by the National Dex; on the DS games src/gen4/marks.lua
  -- asks it, or keeps them; a record may say)
  function Rw.markDynamax(b, mon, rng)
    local dx = Rw.dynamax()
    if not dx then return end
    local okL, lv = pcall(dx.raidStartLevel, b.stars, rng)
    if okL then pcall(dx.setLevel, mon, lv) end
    local okG, move = pcall(dx.gmaxMoveOf, mon)
    local factor = b.gmaxFactor
    if factor == nil then factor = not b.dyna end
    if factor and okG and move then pcall(dx.setFactor, mon, true) end
  end

  function Rw.throw(key, level, ball, rng, ivs, gender, shiny, sure)
    local s = session()
    local b = Bosses[key]
    if not (s and b and ball) then return false, "no session" end
    if Bag and Bag.remove then pcall(Bag.remove, s.bag, ball.item, 1) end
    local roll = rng and rng(1, 100) or math.random(1, 100)
    -- (a legendary Pokemon's raid, by a Dynamax Crystal: caught for sure, as the Max Lair's; `sure`:
    -- a raid on RAID DIFFICULTY Solo)
    if not b.legend and not sure and b.catch ~= "sure" and roll > Rw.chance(b.stars, ball.mult) then return false, "broke free" end
    -- (a Dynamax boss carries its own species, its form among them)
    local species = b.slot or (Pokemon and Pokemon.speciesFromNational and select(2, pcall(Pokemon.speciesFromNational, b.national)))
    species = tonumber(species)
    if deps.gen4 then return Rw.throwGen4(b, species, level, ball, rng, ivs, gender, shiny == true) end
    if not (species and Party and Party.giveMonToPlayer) then return false, "no species" end
    local ok, code, mon = pcall(Party.giveMonToPlayer, s, species, level)
    if not ok or code == Party.MON_CANT_GIVE or not mon then return false, "no room" end
    mon.pokeball = ball.item
    -- (it keeps the boss's IVs, as Sword / Shield's raid Pokemon do)
    if type(ivs) == "table" then
      mon.ivs = mon.ivs or {}
      for k, v in pairs(ivs) do mon.ivs[k] = v end
      if Pokemon and Pokemon.applyStats then pcall(Pokemon.applyStats, mon, s) end
      mon.hp = mon.maxHp or mon.hp
    end
    local nature = Rw.battle and Rw.battle.natureId and Rw.battle.natureId(b.nature) or nil
    local abilityBit = b.ability and Rw.abilitySlot(species, b.ability) or nil
    if nature ~= nil or abilityBit ~= nil then
      -- (a nature or an ability the boss's record fixes: kept with its gender and shininess)
      Rw.shapePersonality(mon, species, gender, nature, abilityBit, shiny == true, rng)
    else
      -- (the boss's gender: a personality as near as keeps its nature, ability and shininess)
      if (gender == "M" or gender == "F") then Rw.keepGender(mon, species, gender) end
      -- (shiny as the raid's boss was, and only then)
      Rw.setShiny(mon, shiny == true, rng)
    end
    Rw.markDynamax(b, mon, rng)
    if Dex and Dex.registerCapture and s.dex then pcall(Dex.registerCapture, s.dex, species, s, mon.personality) end
    local name = b.name
    if Pokemon and Pokemon.displayName then
      local okN, n = pcall(Pokemon.displayName, mon)
      if okN and type(n) == "string" then name = n end
    end
    return true, { name = name, toPC = code == Party.MON_GIVEN_TO_PC, mon = mon }
  end

  -- ------- the rewards

  -- the Exp. Candies' item numbers (National Dex Gen 3's: EXP_CANDY_XS..XL), or nil without them
  local function candyIds()
    local ok, d = pcall(mod.find, mod, "national_dex_gen3")
    local ids = ok and type(d) == "table" and d.exports and d.exports.expCandies
    return type(ids) == "table" and ids or nil
  end
  Rw.candyIds = candyIds

  -- National Dex Gen 3's Dynamax (exports.dynamax: a Pokemon's Dynamax Level and G-Max Factor, the
  -- items' numbers), or nil on an older one
  function Rw.dynamax()
    if Rw.dynamaxStub ~= nil then return Rw.dynamaxStub or nil end
    if deps.gen4 then return deps.gen4.dynamax end
    local ok, d = pcall(mod.find, mod, "national_dex_gen3")
    local dx = ok and type(d) == "table" and d.exports and d.exports.dynamax
    return type(dx) == "table" and dx or nil
  end

  -- Gen 3's TMs (items 289..338 in every version) that teach a damaging move: { { id, typeName } }
  local tmList = nil
  local function tms()
    if tmList then return tmList end
    tmList = {}
    local Bt = Rw.battle
    if not (Pokemon and Pokemon.moveFromTmItem and Bt and Bt.move) then return tmList end
    for id = TM_FIRST, TM_LAST do
      local okM, move = pcall(Pokemon.moveFromTmItem, id)
      local okB, mv = pcall(Bt.move, move)
      if okM and move and okB and type(mv) == "table" and not mv.status and (tonumber(mv.power) or 0) > 0 then
        tmList[#tmList + 1] = { id = id, typeName = mv.typeName }
      end
    end
    return tmList
  end

  -- n TMs, all different: of the boss's types first, then any damaging one
  function Rw.tmsFor(types, n, rng)
    local list = tms()
    -- (Black and White keep their TMs, one of each: those had already left out)
    local owned = deps.gen4 and deps.gen4.owned
    local mine, rest = {}, {}
    local want = {}
    for _, t in ipairs(types or {}) do want[t] = true end
    for _, t in ipairs(list) do
      if owned and owned(t.id) then -- (had)
      elseif want[t.typeName] then mine[#mine + 1] = t else rest[#rest + 1] = t end
    end
    local out = {}
    local function take(from)
      while #out < n and #from > 0 do
        local i = rng(1, #from)
        out[#out + 1] = from[i].id
        table.remove(from, i)
      end
    end
    take(mine)
    take(rest)
    return out
  end

  -- a won raid's drops, rolled (no bag yet): { { id = number, n }, ... } in the card's order -
  -- the Exp. Candies, the TMs, the berries, the treasures, a Rare Candy, a PP Max
  function Rw.rollItems(key, rng)
    local P = R.REWARD
    local b = Bosses[key] or { stars = 1 }
    local stars = math.max(1, math.min(5, b.stars or 1))
    local out = {}
    local function add(id, n)
      if not id or (n or 0) <= 0 then return end
      for _, it in ipairs(out) do if it.id == id then it.n = it.n + n; return end end
      out[#out + 1] = { id = id, n = n }
    end
    local candies = candyIds()
    if candies then
      for _, row in ipairs(P.CANDIES[stars] or {}) do add(candies["EXP_CANDY_" .. row[1]], row[2]) end
    else
      add(Rw.itemId("ITEM_RARE_CANDY"), P.CANDY_STAND_IN[stars] or 1)
    end
    for _, id in ipairs(Rw.tmsFor(b.types, P.TMS[stars] or 1, rng)) do add(id, 1) end
    local pool = {}
    for _, name in ipairs(P.BERRIES.POOL) do pool[#pool + 1] = name end
    for _ = 1, P.BERRIES.N do
      if #pool > 0 and rng(1, 100) <= P.BERRIES.CHANCE then
        local i = rng(1, #pool)
        add(Rw.itemId(pool[i]), 1)
        table.remove(pool, i)
      end
    end
    for _, name in ipairs(P.TREASURES.ITEMS) do
      if rng(1, 100) <= (P.TREASURES.CHANCE[stars] or 0) then add(Rw.itemId(name), 1) end
    end
    if rng(1, 100) <= P.RARE_CANDY then add(Rw.itemId("ITEM_RARE_CANDY"), 1) end
    if rng(1, 100) <= (P.CAP.CHANCE[stars] or 0) then add(Rw.itemId(P.CAP.ITEM), 1) end
    -- National Dex's Dynamax items (none without them)
    local dx = Rw.dynamax()
    local ids = dx and dx.ids
    if ids then
      add(ids.DYNAMAX_CANDY, P.DYNAMAX_CANDY and P.DYNAMAX_CANDY[stars] or 0)
      local MM, MH = P.MAX_MUSHROOMS, P.MAX_HONEY
      if MM and rng(1, 100) <= (MM.CHANCE[stars] or 0) then add(ids.MAX_MUSHROOMS, MM.N or 1) end
      if MH and rng(1, 100) <= (MH.CHANCE[stars] or 0) then add(ids.MAX_HONEY, MH.N or 1) end
      local CR = P.DYNAMAX_CRYSTAL
      if CR and ids.DYNAMAX_CRYSTAL and rng(1, 100) <= (CR.CHANCE[stars] or 0) then add(ids.DYNAMAX_CRYSTAL, CR.N or 1) end
    end
    return out
  end

  -- the wins against each boss (save "wins": key -> count)
  local function countWin(key)
    local wins = mod.save:get("wins")
    if type(wins) ~= "table" then wins = {} end
    local first = (wins[key] or 0) == 0
    wins[key] = (wins[key] or 0) + 1
    mod.save:set("wins", wins)
    return first
  end

  -- an item's number from a number or a name ("MASTER_BALL", "ITEM_MASTER_BALL", "Master Ball");
  -- nil when the game has no such item
  function Rw.itemOf(v)
    if tonumber(v) then return tonumber(v) > 0 and floor(tonumber(v)) or nil end
    if type(v) ~= "string" or v == "" then return nil end
    local up = v:upper():gsub("[%s%-]+", "_"):gsub("[^%w_]", "")
    return Rw.itemId(up:sub(1, 5) == "ITEM_" and up or "ITEM_" .. up) or Rw.itemId(up)
  end

  -- another mod's rewards for a raid (src/raid_api.lua: { mode = "add" | "replace", items = { { item,
  -- n }, ... }, money, roll(ctx) -> rows }) with the tier's roll: the rows { id, n } and the money.
  -- A row the game has no item for is left out (warn)
  function Rw.custom(spec, rolled, ctx, warn)
    local list = {}
    if spec.mode ~= "replace" then for _, it in ipairs(rolled or {}) do list[#list + 1] = it end end
    local function take(rows, from)
      for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local ref = type(row) == "table" and (row[1] or row.id or row.item) or row
        local id = Rw.itemOf(ref)
        local n = type(row) == "table" and floor(tonumber(row[2] or row.n) or 1) or 1
        if id and n > 0 then list[#list + 1] = { id = id, n = min(n, 999) }
        elseif warn then warn("raid rewards (%s): the game has no item %s", from, tostring(ref)) end
      end
    end
    take(spec.items, "items")
    if type(spec.roll) == "function" then
      local ok, rows = pcall(spec.roll, ctx)
      if ok then take(rows, "roll") elseif warn then warn("raid rewards: roll failed: %s", tostring(rows)) end
    end
    return list, max(0, floor(tonumber(spec.money) or 0))
  end

  -- a won raid's rewards, into the bag: r = the raid (key; r.rewardsSpec another mod's rewards)
  function Rw.give(r, rng)
    rng = rng or function(lo, hi) return math.random(lo, hi) end
    local s = session()
    local out = { items = {} }
    out.firstWin = countWin(r.key)
    local rows, extraMoney = nil, 0
    if type(r.rewardsSpec) == "table" then
      local b = Bosses[r.key]
      local spec = r.rewardsSpec
      rows, extraMoney = Rw.custom(spec, spec.mode ~= "replace" and Rw.rollItems(r.key, rng) or nil, {
        key = r.key, stars = b and b.stars, rng = rng, firstWin = out.firstWin,
        faints = r.sim and r.sim.faints, turns = r.sim and r.sim.turnNo }, function(...) mod.log:warn(...) end)
    end
    for _, it in ipairs(rows or Rw.rollItems(r.key, rng)) do
      if s and Bag and Bag.add then
        local ok, placed = pcall(Bag.add, s.bag, it.id, it.n)
        if ok and placed ~= false then out.items[#out.items + 1] = { id = it.id, name = Rw.itemName(it.id), n = it.n } end
      end
    end
    -- G-Max Gold Rush's coins, picked up (the game's money cap), and another mod's money
    local coins = (r.sim and tonumber(r.sim.money) or 0) + extraMoney
    if s and coins > 0 then
      local okP, Prize = pcall(require, "src.core.game3.battle.prize")
      local gained = coins
      if okP and Prize and Prize.apply then
        local okA, g = pcall(Prize.apply, s, coins)
        gained = okA and tonumber(g) or 0
      else
        s.money = (tonumber(s.money) or 0) + coins
      end
      if gained > 0 then out.items[#out.items + 1] = { id = "money", money = true, name = T("Coins"), n = gained } end
    end
    return out
  end

  return Rw
end
