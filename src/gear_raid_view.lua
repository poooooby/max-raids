-- The raid's pad in Kanto Gear's look: each of the raid's screens as the Gear shows the game's own
-- battle (its GEAR or FULL GEAR view), drawn by the Gear's skin (src/gear_skin.lua) from models of
-- the raid, and its taps read through the skin's own hit tests into the raid's press ids
-- (Rd.secondPress: "fight", "move2", "dynamax", "back", "catch", "ball3", "panel" ...).
--   GV = makeGearRaidView(mod, { GS, T, Pad, Raid, Battle, option = function(key) -> the Gear's option })
--   GV.ready() -> the skin set to the Gear's theme, or nil (the raid's own pad then)
--   GV.draw(G, r, held, now) draws in the skin's 240 x 216 space; `held` = { x, y } a finger down
--   GV.hit(r, x, y) -> a press id or nil, x / y in the same space

return function(mod, deps)
  local GV = { W = 240, H = 216 }
  local GS, T, Pad = deps.GS, deps.T, deps.Pad
  local floor, max, min = math.floor, math.max, math.min

  -- the Gear's BATTLE VIEW: "full" (FULL GEAR) or the GEAR view
  local function full()
    return deps.option and deps.option("battle_view") == "full" or false
  end
  GV.full = full

  function GV.ready()
    return GS and GS.apply() or nil
  end

  -- ------- models (tables kept and refilled: a frame makes no garbage of its own)

  local STATUS = { SLP = "SLP", PAR = "PAR", PSN = "PSN", TOX = "TOX", BRN = "BRN", FRZ = "FRZ" }

  -- a type as the skin reads it: its name in capitals (the battlers hold the type's number)
  local function upperType(t)
    if type(t) == "number" then
      return deps.Battle and deps.Battle.typeName and deps.Battle.typeName(t) or nil
    end
    if type(t) ~= "string" or t == "" then return nil end
    return t:upper()
  end

  local function hpOf(b)
    local hp = tonumber(b.dispHp) or tonumber(b.mon and b.mon.hp) or 0
    return max(0, floor(hp + 0.5)), max(1, tonumber(b.mon and b.mon.maxHp) or 1)
  end

  local function fillStatus(out, b, side, icon, id)
    for k in pairs(out) do if k ~= "types" and k ~= "typeLabels" and k ~= "mark" then out[k] = nil end end
    out.types, out.typeLabels, out.mark = out.types or {}, out.typeLabels or {}, out.mark or {}
    local ts, tl = out.types, out.typeLabels
    for k = #ts, 1, -1 do ts[k], tl[k] = nil, nil end
    local t1, t2 = upperType(b.type1), upperType(b.type2)
    if t1 then ts[1], tl[1] = t1, t1 end
    if t2 and t2 ~= t1 then ts[#ts + 1], tl[#tl + 1] = t2, t2 end
    local hp, mhp = hpOf(b)
    out.side, out.id, out.name, out.icon = side, id or (side == "player" and 0 or 1), b.name or "?", icon
    out.levelText = ("L%d"):format(tonumber(b.mon and b.mon.level) or 0)
    out.hpLabel, out.hp, out.maxHp, out.hpText = T("HP"), hp, mhp, ("%d/%d"):format(hp, mhp)
    out.statusId = hp <= 0 and "FNT" or STATUS[b.status or ""]
    out.statusLabel = out.statusId or ""
    out.species = 0
    if side == "enemy" or b.dmax then
      out.mark.label, out.mark.type = T("DYNAMAX"), nil
    else
      out.mark = nil
    end
    return out
  end

  local playerTeam, enemyTeam = {}, { wild = true }
  local function teams(r)
    for k = 1, 6 do
      local m = r.members and r.members[k]
      local row = playerTeam[k] or {}
      playerTeam[k] = row
      if m and m.b then
        local hp = hpOf(m.b)
        row.alive, row.status = hp > 0 and (m.b.down or 0) <= 0, STATUS[m.b.status or ""]
      else
        playerTeam[k] = nil
      end
    end
    -- (a team of four: the strip's other balls empty)
    for k = 5, 6 do playerTeam[k] = nil end
    local b = r.boss
    enemyTeam.name = b and b.name or T("Pok\195\169mon")
    enemyTeam.level = b and b.mon and tonumber(b.mon.level) or nil
    return playerTeam, enemyTeam
  end

  -- the party icon in the Gear's portrait well, its two frames bobbing
  local function portrait(mon, x, y, size, fainted)
    local ic = mon and mon.icon
    if not (ic and ic.image) then return end
    local G = love.graphics
    local t = love.timer and love.timer.getTime() or 0
    local f = (ic.frames or 1) > 1 and (floor(t * 4) % 2) or 0
    local q = ic.quads and ic.quads[f]
    -- (whole pixels where the icon fits; a bigger one - a pack boss's - brought down to the well)
    local iw = ic.w or 32
    local k = iw <= size and max(1, floor(size / iw)) or size / iw
    local w = iw * k
    local px, py = x + floor((size - w) / 2), y + floor((size - w) / 2)
    if fainted then G.setColor(1, 1, 1, 0.48) else G.setColor(1, 1, 1, 1) end
    if q then G.draw(ic.image, q, px, py, 0, k, k) else G.draw(ic.image, px, py, 0, k, k) end
  end

  local function actorOf(r)
    local c = r.cmd
    local i = c and c.actor
    if not (i and r.members and r.members[i]) then
      i = r.gearActor or 1
    end
    r.gearActor = i
    return r.members and r.members[i], i
  end

  local player, enemy = {}, {}
  local function statuses(r)
    local m, i = actorOf(r)
    local p = m and m.b and fillStatus(player, m.b, "player", m.info and m.info.icon, 0) or nil
    local e = r.boss and fillStatus(enemy, r.boss, "enemy", r.bossIcon, 1) or nil
    return p, e, i
  end

  local monView = { moves = {}, types = {} }
  local button = {}
  local function moveRow(out, row)
    for k in pairs(out) do out[k] = nil end
    if not row then return out end
    local typ = upperType(row.typeName) or "NORMAL"
    out.id, out.available, out.name, out.type, out.typeLabel = 1, true, row.name or "?", typ, typ
    out.ppLabel, out.pp, out.maxPp = T("PP"), tonumber(row.pp) or 0, tonumber(row.maxPp) or 0
    out.ppText = ("%d/%d"):format(out.pp, out.maxPp)
    out.powerLabel, out.power = "PWR", tonumber(row.power) or 0
    out.powerText = (out.power > 0) and tostring(out.power) or "--"
    out.accuracyLabel = "ACC"
    out.accuracyText = (tonumber(row.accuracy) or 0) > 0 and tostring(row.accuracy) or "--"
    out.stabLabel, out.matchupLabel = "STAB", "MATCHUP"
    out.effectiveness = row.mult and floor(row.mult * 10 + 0.5) or nil
    out.disabled = row.live == false
    out.disabledLabel = out.disabled and (row.right or T("PP")) or nil
    out.disabledLines = nil
    out.descriptionLines = out.descriptionLines or {}
    return out
  end

  local function monOf(r)
    local c = r.cmd
    local m = actorOf(r)
    local b = m and m.b
    local v = monView
    v.species, v.name = 0, b and b.name or "?"
    local ts = v.types
    for k = #ts, 1, -1 do ts[k] = nil end
    if b then
      ts[1] = upperType(b.type1)
      local t2 = upperType(b.type2)
      if t2 and t2 ~= ts[1] then ts[2] = t2 end
    end
    v.icon = m and m.info and m.info.icon
    v.fightLabel, v.bagLabel, v.partyLabel, v.runLabel = T("Fight"), T("Bag"), T("Pok\195\169mon"), T("Run")
    v.details, v.typeHints = true, true
    v.moveIndex = (r.padHi and c and c.menu == "moves") and c.cursor or nil
    if c and c.menu == "moves" and c.canDmax then
      button.id, button.label, button.type, button.armed, button.wild = "dynamax", T("DYNAMAX"), nil, c.dmax == true, true
      v.actionButton = button
    else
      v.actionButton = nil
    end
    local list = c and c.moveList
    for k = 1, 4 do
      v.moves[k] = moveRow(v.moves[k] or {}, c and c.menu == "moves" and list and list[k] or nil)
    end
    return v
  end

  -- ------- which screen

  -- the root's buttons in the Gear's order (FIGHT, POKEMON, BAG, RUN) and the raid's ids
  local ROOT_IDS = { "fight", "pokemon", "bag", "run" }
  local ROOT_AT = { fight = 1, pokemon = 2, bag = 3, run = 4 }

  local function screenOf(r)
    if not r then return nil end
    local c = r.cmd
    if r.phase == "command" and c and not r.say then
      if c.menu == "main" or c.menu == "moves" or c.menu == "items" or c.menu == "target" then return c.menu end
    end
    if (r.phase == "after" or r.phase == "leaveq") and r.ask and r.ask.kind == "yesno" then
      return "yesno"
    end
    if r.phase == "catch" and c and not r.say and (c.menu == "catchq" or c.menu == "ballbox") then return c.menu end
    return "words"
  end
  GV.screenOf = screenOf

  -- ------- choices (Yes / No, Catch, whom): the Gear's choice page

  local choice = { labels = {}, ids = {}, state = {} }
  local promptLines = {}
  local function choiceModel(r, kind)
    local labels, ids = choice.labels, choice.ids
    for k = #labels, 1, -1 do labels[k], ids[k] = nil, nil end
    for k = #promptLines, 1, -1 do promptLines[k] = nil end
    local c = r.cmd
    local sel = nil
    if kind == "yesno" then
      labels[1], ids[1], labels[2], ids[2] = T("Yes"), "move1", T("No"), "move2"
      promptLines[1] = r.phase == "leaveq" and T("Leave the den?") or T("Yes or no?")
      sel = c and c.cursor
    elseif kind == "catchq" then
      labels[1], ids[1], labels[2], ids[2] = T("Catch"), "catch", T("Don't Catch"), "leave"
      promptLines[1] = T("Will you catch it?")
      sel = c and c.cursor
    else
      -- whom: the boss's row and the four, each live one a choice
      local list = c and c.moveList or {}
      local all = c and c.allPick ~= nil
      for j = 1, 4 do
        local row = list[j]
        if row and (row.live ~= false or (all and row.hit)) and (not all or row.hit) then
          local word = row.name or "?"
          if row.boss then word = word .. " (" .. (row.chip or T("Foe")) .. ")"
          elseif row.right then word = word .. "  " .. row.right end
          labels[#labels + 1], ids[#ids + 1] = word, "move" .. j
          if c.cursor == j then sel = #labels end
        end
      end
      if all and c.allPick == "spread" and r.boss then
        table.insert(labels, 1, r.boss.name or "?")
        table.insert(ids, 1, ids[1] or "panel")
      end
      local m = actorOf(r)
      local mv = m and m.b and c.moveSlot and m.b.moves[c.moveSlot]
      promptLines[1] = mv and mv.name or ""
    end
    if not r.padHi then sel = nil end
    local model = GS.pages.choice.model(choice.state, labels, promptLines, sel)
    return model
  end

  -- ------- the bag (the pouch, the ball box): the Gear's battle bag

  -- an item's bag picture (the game's, 24 px) as the skin's item sprite; kept per item
  local sprites = {}
  local BagChrome = nil
  local function spriteOf(id)
    if id == nil then return nil end
    local sp = sprites[id]
    if sp ~= nil then return sp or nil end
    if BagChrome == nil then
      local ok, BC = pcall(require, "src.ui.game3.bag_chrome")
      BagChrome = ok and type(BC) == "table" and BC or false
    end
    local img = BagChrome and BagChrome.iconImage and select(2, pcall(BagChrome.iconImage, id)) or nil
    if type(img) == "userdata" then
      sp = { image = img, width = img:getWidth(), height = img:getHeight() }
    else
      sp = false
    end
    sprites[id] = sp
    return sp or nil
  end

  local bag = { items = {}, categorized = false }
  local rowPool = {}
  local function bagRow(n, value, label, right, icon, sprite, disabled)
    local row = rowPool[n] or {}
    rowPool[n] = row
    row.value, row.label, row.right, row.icon, row.itemSprite, row.disabled = value, label, right, icon, sprite, disabled
    bag.items[n] = row
  end
  local function bagModel(r, kind)
    local c = r.cmd
    local items = bag.items
    for k = #items, 1, -1 do items[k] = nil end
    if kind == "items" then
      bag.title = T("Bag")
      for j = 1, 4 do
        local row = c.moveList and c.moveList[j]
        if row then
          bagRow(#items + 1, j, row.name or "?", row.right or "", "medicine", spriteOf(row.itemId), row.live == false)
        end
      end
      bag.index = r.padHi and c.cursor or 0
    else
      bag.title = T("Choose a Pok\195\169 Ball")
      for j, bl in ipairs(c.balls or {}) do
        bagRow(#items + 1, j, bl.name or "?", "x" .. tostring(bl.n or 0), "ball", spriteOf(bl.item), false)
      end
      bag.index = c.ball or 1
    end
    return bag
  end

  -- ------- the words: the Gear's battle message

  local lines = {}
  local function wrap(H, s, width, limit, measure)
    for k = #lines, 1, -1 do lines[k] = nil end
    s = tostring(s or ""):gsub("[\r\n\t]", " ")
    local cur = ""
    for word in s:gmatch("%S+") do
      local joined = cur == "" and word or (cur .. " " .. word)
      if measure(H, joined) <= width then cur = joined
      else
        if cur ~= "" then lines[#lines + 1] = cur end
        cur = word
      end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    while #lines > limit do table.remove(lines, 1) end
    return lines
  end

  local function sayTyped(r)
    local Rd = deps.Raid
    if not (r.say and Rd and Rd.chars and Rd.MSG) then return true end
    return (r.t - (r.sayT or 0)) * Rd.MSG.CPS >= Rd.chars(r.say)
  end

  -- ------- the Dynamax look (src/gear_dmax_look.lua): its key in place of the skin's, and while
  -- Dynamax is picked or on, its backdrop under the cards, their glow and trim

  local Look = deps.look
  local dmaxCards = { false, false, false, false }
  -- whether the move screen wears the look: Dynamax picked, or the member's moves its Max Moves
  local function dmaxOn(r)
    local c = r.cmd
    if not (Look and c and c.menu == "moves") then return false end
    if c.dmax then return true end
    local row = c.moveList and c.moveList[1]
    return row and row.max and true or false
  end
  local function lookTime(H, now)
    if H.motionEnabled == false then return 0 end
    return now
  end

  -- ------- drawing

  function GV.draw(G, r, held, now)
    local H = GV.ready()
    if not H then return false end
    now = now or (love.timer and love.timer.getTime() or 0)
    if held then H:setTouch(held.x / GS.SCALE, held.y / GS.SCALE, true) else H:setTouch(nil, nil, true) end
    local c = H.colors.partyBg
    G.setColor(c[1], c[2], c[3], 1)
    G.rectangle("fill", 0, 0, GS.W, GS.H)
    if H.battleBackdrop then H:battleBackdrop() end
    local kind = screenOf(r)
    local pt, et = teams(r)
    local isFull = full()
    if kind ~= "words" then r.gearSaid = nil end
    if kind ~= "moves" then r.gearDmaxT = nil end
    if kind == "main" then
      local mon = monOf(r)
      local sel = r.padHi and Pad and Pad.ITEMS[r.cmd.cursor or 1] and ROOT_AT[Pad.ITEMS[r.cmd.cursor or 1].id] or nil
      if isFull then
        local p, e = statuses(r)
        H:battleFullRoot(mon, p, e, portrait, pt, et, sel)
      else
        H:battleRoot(mon, portrait, pt, et, sel, true)
      end
    elseif kind == "moves" then
      local mon = monOf(r)
      local btn = mon.actionButton
      if Look then mon.actionButton = nil end
      local t = lookTime(H, now)
      local on = dmaxOn(r)
      if on then
        if not r.gearDmaxT then r.gearDmaxT = now end
      else
        r.gearDmaxT = nil
      end
      local a = on and min(1, (now - r.gearDmaxT) / Look.BACK.FADE_S) or 0
      local rects = isFull and H.fullBattleActions or H.battleMoveRects
      local lip = isFull and 4 or 5
      if on then
        Look.back(G, H, t, a)
        for slot = 1, 4 do
          local mv, rc = mon.moves[slot], rects and rects[slot]
          dmaxCards[slot] = (rc and mv and mv.available ~= false and not mv.disabled) and true or false
          if dmaxCards[slot] then Look.glow(G, H, rc, slot, t, a) end
        end
      end
      if isFull then
        local p, e = statuses(r)
        H:battleFullStatuses(p, e, portrait, pt, et)
        H:battleTeamStrip(pt, et, true)
        H:battleFullMoves(mon)
      else
        H:battleMoves(mon, pt, et)
      end
      if on then
        for slot = 1, 4 do
          local rc = dmaxCards[slot] and rects[slot]
          if rc then
            local off = H.isPressed and H:isPressed(rc.x, rc.y, rc.w, rc.h, true) and 2 or 0
            Look.trim(G, H, rc, rc.h - lip, slot, t, a, off)
          end
        end
        Look.crackle(G, H, rects, dmaxCards, lip, t, a)
        Look.rim(G, H, t, a)
      end
      mon.actionButton = btn
      if btn and Look then Look.key(G, H, btn, t) end
    elseif kind == "items" or kind == "ballbox" then
      H:battleBag(bagModel(r, kind), pt, et)
    elseif kind == "target" or kind == "yesno" or kind == "catchq" then
      H:battleTeamStrip(pt, et, kind == "target")
      H:choiceScreen(choiceModel(r, kind))
    else
      -- (between two events the last words stay up, as the game's window keeps them)
      local say = r.say or r.gearSaid
      r.gearSaid = say
      local advance = r.say ~= nil and sayTyped(r)
      if isFull then
        local p, e = statuses(r)
        H:battleFullStatuses(p, e, portrait, pt, et)
        H:battleFullMessage(say and wrap(H, say, 208, 6, H.partyInfoWidth) or lines, advance, nil, now)
      else
        H:battleMessage(say and wrap(H, say, 192, 4, H.labelWidth) or lines, advance, pt, et, nil, now)
      end
      if not say then for k = #lines, 1, -1 do lines[k] = nil end end
    end
    H:setTouch(nil, nil, true)
    return true
  end

  -- ------- taps

  local function inRect(x, y, rc) return rc and x >= rc.x and x < rc.x + rc.w and y >= rc.y and y < rc.y + rc.h end

  function GV.hit(r, x, y)
    local H = GV.ready()
    if not H then return nil end
    local kind = screenOf(r)
    local isFull = full()
    if kind == "main" then
      local i = isFull and H:fullBattleChoice(x, y) or (not isFull and H:battleChoice(x, y))
      return i and ROOT_IDS[i] or nil
    elseif kind == "moves" then
      if y < 30 and x < 28 then return "back" end
      local c = r.cmd
      if c and c.canDmax and H:battleActionHit(x, y, true) then return "dynamax" end
      if isFull then
        local slot = H:battleFullMoveHit(x, y)
        return slot and ("move" .. slot) or nil
      end
      for slot, rc in ipairs(H.battleMoveRects or {}) do
        if inRect(x, y, { x = rc.x, y = rc.y, w = rc.w or 112, h = rc.h or 80 }) then return "move" .. slot end
      end
      return nil
    elseif kind == "items" or kind == "ballbox" then
      local off = H.battleBagOffsetY or 0
      if y < 63 + off and x < 29 then return "back" end
      local m = bagModel(r, kind)
      local k = H:battleBagHit(x, y, m)
      if type(k) ~= "number" then return nil end
      if kind == "items" then return "move" .. m.items[k].value end
      return "ball" .. m.items[k].value
    elseif kind == "target" or kind == "yesno" or kind == "catchq" then
      if kind == "target" and y < 30 and x < 28 then return "back" end
      local model = choiceModel(r, kind)
      local k = GS.pages.choice.hit(model, x, y)
      if type(k) == "number" then return choice.ids[k] end
      return nil
    end
    return "panel"
  end

  return GV
end
