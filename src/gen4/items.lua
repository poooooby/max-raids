-- The Bag, the money and the items on HeartGold, in the shapes the raid reads (the Gen 3 engine's bag,
-- items_data, constants, prize and bag_chrome modules). Items go by the cartridge's numbers.
return function(mod, H)
  local stand = H.stand
  local floor, max, min = math.floor, math.max, math.min

  local function inv() return H.inventory(), H.player(), H.cart() end
  function H.inventory() return H.g4("Inventory") end

  stand["src.core.game3.bag"] = {
    get = function(_, id)
      local I, p = inv()
      return I and p and id and I.count(p, id) or 0
    end,
    has = function(_, id, n)
      local I, p = inv()
      return I ~= nil and p ~= nil and id ~= nil and I.count(p, id) >= (n or 1)
    end,
    -- (as many as fit, as the game's own gifts)
    add = function(_, id, n)
      local I, p = inv()
      if not (I and p and id) then return false end
      n = min(n or 1, I.space(p, id))
      return n > 0 and I.add(p, id, n) ~= false
    end,
    remove = function(_, id, n)
      local I, p = inv()
      return I ~= nil and p ~= nil and id ~= nil and I.remove(p, id, n or 1) ~= false
    end,
  }

  -- (its record in the mod API)
  local function item(id)
    local ids = H.ids()
    return ids and tonumber(id) and H.record("items", ids:name("item", tonumber(id))) or nil
  end
  local icons = {}
  H.atEnd(function() icons = {} end)
  stand["src.core.game3.items_data"] = {
    isBerry = function(id) return (tonumber(id) or 0) >= 149 and id <= 212 end,
    displayName = function(id) local rec = item(id); return rec and rec.name or "?" end,
    info = function(id) local rec = item(id); return { description = rec and rec.description or "" } end,
  }

  -- (a constant's number by its name: ITEM_ULTRA_BALL -> the cartridge's ULTRA_BALL)
  local constants = {}
  function constants:id(kind, name)
    local ids = H.ids()
    if kind ~= "items" or not ids then return nil end
    return ids:id("item", (tostring(name):gsub("^ITEM_", "")))
  end
  function constants:name(kind, id)
    if kind ~= "abilities" then return nil end
    local by = H.abilityNames
    return by and by[id] and ("ABILITY_" .. by[id]) or nil
  end
  stand["src.core.game3.constants"] = { of = function() return constants end }

  stand["src.core.game3.battle.prize"] = {
    apply = function(_, n)
      local p = H.player()
      if not p then return 0 end
      local had = p.money or 0
      p.money = min(H.moneyCap or 999999, had + max(0, floor(n)))
      return p.money - had
    end,
  }

  stand["src.ui.game3.bag_chrome"] = {
    iconImage = function(id)
      if icons[id] == nil then
        local ids = H.ids()
        local art = ids and H.world("picture", "item", ids:name("item", id))
        icons[id] = art and art.image or nil
      end
      return icons[id]
    end,
  }
end
