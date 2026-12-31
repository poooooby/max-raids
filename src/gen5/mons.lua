-- The party and its Pokemon on Black and White: what src/gen4/mons.lua answers, where these games keep
-- it otherwise - the records (six numbers a list: HP, Attack, Defense, Speed, Sp. Atk, Sp. Def), the 24
-- boxes, the species' facts, the names, a catch.
return function(_, H)
  local floor = math.floor
  local Pokemon = H.stand["src.core.game3.pokemon"]
  local named = H.named
  local SHORT = H.conditions
  -- (a condition's number)
  for i, s in ipairs({ "PAR", "SLP", "FRZ", "BRN", "PSN", "TOX" }) do SHORT[i] = s end
  local STAT = { "hp", "atk", "def", "spe", "spa", "spd" }
  H.lastSpecies = 649
  H.moneyCap = 9999999

  function H.species() return H.g5("Species") end
  function H.nationalOf(species) return H.species().national(species) end
  -- the battle's tables: species, moves, items, stats
  function H.data() local g = H.game(); return g and g.battle and g.battle.data end
  local function words(bank, id)
    local g = H.game()
    if not (g and g.text and id) then return nil end
    local ok, s = pcall(g.text.get, g.text, bank, id)
    return ok and s or nil
  end
  H.words = words

  local Records = H.engine("src.world.game5.Records")
  local ids = {}
  function ids:name(kind, n)
    n = tonumber(n)
    local ok, id = pcall(Records.name, H.game(), kind, n)
    return n and ok and id or nil
  end
  function ids:id(kind, name)
    local ok, n = pcall(Records.number, H.game(), kind, name)
    return ok and n or nil
  end
  function H.ids() local g = H.game(); return Records and g and g.text and ids or nil end

  -- (a nature is a number of its own here, not the personality's: the ones seen, for the flavours)
  H.natures = {}

  function H.signature(rec)
    local s = rec.id * 1000 + (rec.form or 0) + (rec.level or 5) / 128 + (rec.maxHp or 0) * 1e6 + (rec.nature or 0) * 1e4
    for i = 1, 6 do
      s = s + (rec.ivs and rec.ivs[i] or rec.iv or 0) * i * 0.001953125 + (rec.evs and rec.evs[i] or 0) * i * 7
    end
    for i, m in ipairs(rec.moves or {}) do s = s + (m.id * 640 + m.pp) * i * 13 end
    return s + (rec.item or 0) * 1e10 + (rec.exp or 0) * 1e-7
  end
  function H.readMon(v, rec)
    local data = H.data()
    local own = data:personal(rec.id, rec.form)
    v.species, v.speciesId, v.form, v.level = rec.id, rec.id, rec.form or 0, rec.level
    v.maxHp, v.hp = rec.maxHp or data:stat(rec, 1), rec.hp
    v.attack, v.defense, v.speed = data:stat(rec, 2), data:stat(rec, 3), data:stat(rec, 4)
    v.spAtk, v.spDef = data:stat(rec, 5), data:stat(rec, 6)
    v.type1, v.type2 = H.typeOf(own.kind), H.typeOf(own.secondary)
    v.abilityId = H.g5("battle.Gear").ability({ data = data }, rec)
    v.friendship, v.exp = rec.friendship or own.friendship, rec.exp
    v.personality, v.nature = rec.pid or 0, rec.nature or 0
    H.natures[v.personality] = v.nature
    v.item = rec.item or 0
    v.genderNum = rec.gender or 2
    v.otId = rec.otId
    v.isEgg = (rec.egg or rec.isEgg) and true or false
    v.name = v.isEgg and Pokemon.eggName() or own.name
    v.ivs, v.evs = named(rec.ivs or rec.iv, 15), named(rec.evs, 0)
    v.isShiny = rec.shiny == true
    v.moves, v.pp, v.maxPp = {}, {}, {}
    for i, m in ipairs(rec.moves or {}) do v.moves[i], v.pp[i], v.maxPp[i] = m.id, m.pp, data:pp(m) end
    local lo, hi = own.exp[rec.level] or 0, own.exp[rec.level + 1]
    v.expShare = hi and hi > lo and math.max(0, math.min(1, ((rec.exp or lo) - lo) / (hi - lo))) or 1
  end

  function H.boxes()
    local p, Storage = H.player(), H.g5("Storage")
    if not (p and Storage) then return nil end
    return {
      count = p.boxCount or Storage.boxes, size = Storage.slots, active = p.activeBox or 1,
      name = function(box) return p.boxNames and p.boxNames[tostring(box)] or ("BOX %d"):format(box) end,
      at = function(box, slot) return H.view(p.boxes[box] and p.boxes[box][slot]) end,
    }
  end

  -- ------- species facts (their types numbered as Gen 3's, which has a "???" before Fire)

  function H.typeOf(kind) return kind and (kind >= 9 and kind + 1 or kind) or nil end
  -- (Fairy, and Gen 3's "???": numbers past the game's own, neutral to all)
  function H.kindOf(t)
    t = tonumber(t)
    if not t then return nil end
    if t == 9 or t >= 18 then return 90 end
    return t > 9 and t - 1 or t
  end
  local function personal(species, form)
    local data = H.data()
    local ok, own = pcall(function() return data:personal(tonumber(species), form) end)
    return ok and own or nil
  end
  function Pokemon.eggName() return "Egg" end
  function Pokemon.name(species) return words(70, tonumber(species)) or "?" end
  function Pokemon.displayName(mon)
    if type(mon) ~= "table" then return Pokemon.name(mon) end
    if mon.isEgg then return Pokemon.eggName() end
    if type(mon.nickname) == "string" and mon.nickname ~= "" then return mon.nickname end
    return Pokemon.name(mon.species)
  end
  function Pokemon.types(species)
    local own = personal(species)
    return own and { H.typeOf(own.kind), H.typeOf(own.secondary) } or { 0, 0 }
  end
  function Pokemon.abilities(species)
    local own = personal(species)
    return own and { own.abilities[1], own.abilities[2] } or { 0, 0 }
  end
  -- the machines: items 328 (TM01) to 419 (TM92)
  function Pokemon.moveFromTmItem(item)
    local Inventory = H.g5("Inventory")
    local info = Inventory and item >= 328 and item <= 419 and Inventory.info(H.cart(), item)
    return info and info.machine or nil
  end

  -- the raid's caught Pokemon (want: src/gen4/mons.lua), given as the game gives a gift: with its memo,
  -- registered in the Pokedex, in the party or a box
  function H.catch(want)
    local g, p, data = H.game(), H.player(), H.data()
    local Storage, Identity = H.g5("Storage"), H.g5("Identity")
    if not (p and data and Storage and Identity) then return nil, "no adventure is open" end
    local ok, rec, box = pcall(function()
      local mon = data:mon(want.species, want.level, nil, nil, want.pid)
      for i, k in ipairs(STAT) do mon.ivs[i] = want.ivs and tonumber(want.ivs[k]) or mon.ivs[i] end
      mon.iv, mon.nature = mon.ivs[1], want.nature or floor(want.pid % 25)
      mon.maxHp = data:stat(mon, 1)
      mon.hp, mon.ball = mon.maxHp, want.ball
      Identity.formless(data, mon)
      Identity.shine(p, mon)
      Identity.met(g, p, mon)
      local given, place = Storage.receive(p, mon)
      if not given then return nil end
      return mon, place
    end)
    if not ok or not rec then return nil, tostring(rec or "no room") end
    H.touch()
    return H.view(rec), box ~= 0
  end
end
