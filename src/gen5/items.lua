-- The Bag on Black and White: its items' counts go to 999 and its TMs are kept, one of each.
return function(_, H)
  local bag = {}
  local function unique(id) return id >= 328 and id <= 425 or id >= 618 and id <= 620 end
  function bag.count(p, id) return H.g5("Inventory").count(p, id) end
  function bag.space(p, id) return (unique(id) and 1 or 999) - bag.count(p, id) end
  function bag.add(p, id, n) return (H.g5("Inventory").add(p, id, n)) end
  function bag.remove(p, id, n) return (H.g5("Inventory").remove(p, id, n)) end
  function H.inventory() return H.g5("Inventory") and bag end
  -- (a TM had already is not given again)
  function H.owned(id)
    local p = H.player()
    return p ~= nil and unique(id) and bag.count(p, id) > 0
  end
end
