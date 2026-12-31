-- The raid's screens in the den screen's look: Rubik on dark purple glass, pink light. It draws in place
-- of pad.lua's Pad.draw (the commands, moves, pouch, targets, Yes / No), battler_hud.lua's order and
-- panel, the boss's block, the words, the catch's choice and ball box, and the rewards card; the hit
-- boxes stay in the same tables (Pad.where, Rd.catchWhere, Rd.cardWhere). An upright screen's buttons
-- are src/raid_pad.lua's. The second screen's pad and Kanto Gear's look are not drawn here.
--   makeLook(mod, { Rd, Pad, Bh, UI, T, Bosses, catchWhere, frameBox, padAway, makeTouchPad, glass, cjk })
-- `u` is the look's unit: the UI box's height / 360.
return function(mod, D)
  local Rd, Pad, Bh, UI, T, Bosses = D.Rd, D.Pad, D.Bh, D.UI, D.T, D.Bosses
  local max, min, floor, sin, cos, pi = math.max, math.min, math.floor, math.sin, math.cos, math.pi
  local L = {}
  local PINK = { 1, 0.24, 0.46 }
  local GREY = { 0.6, 0.58, 0.66 }
  local function rset(t, x, y, w, h) t.x, t.y, t.w, t.h = x, y, w, h; return t end
  local function now() return love.timer.getTime() end
  -- an upright screen (its UI box square: Rd.uiBox)
  local function tallOf(w, h) return w / h <= 1.02 end
  L.isTall = tallOf
  -- what moves on its own, for the raid being shown: the order's rows sliding, the ball box's place,
  -- the boss's bar behind its drain. `ease` closes on `to` by k a 1/60 s, whatever the frame rate
  local function moving(r)
    local v = r.lookState
    if not v then v = { slide = {}, slideT = {} }; r.lookState = v end
    return v
  end
  local function ease(from, to, k, dt) return from + (to - from) * (1 - (1 - k) ^ (max(0, min(0.25, dt)) * 60)) end
  L.ease, L.moving = ease, moving
  local fmt = {}
  -- "a / b" and "xN", each made once
  local function pair(a, b, sep)
    local k = a * 10000 + b
    local t = fmt[sep]
    if not t then t = {}; fmt[sep] = t end
    if not t[k] then t[k] = tostring(a) .. sep .. tostring(b) end
    return t[k]
  end
  local times = {}
  local function xN(n)
    if not times[n] then times[n] = "\195\151" .. tostring(n) end
    return times[n]
  end
  L.pair, L.xN = pair, xN

  -- a glass panel: dark purple, or in a colour (`c`, `k` how much of it); `glow` in the colour round it
  local function panel(G, x, y, w, h, rad, a, c, k, glow)
    k = k or 0
    local r, g, b = 0.085, 0.035, 0.11
    if c then r, g, b = r + (c[1] - r) * k, g + (c[2] - g) * k, b + (c[3] - b) * k end
    local o = UI.look(r, g, b, (0.88 + 0.08 * k) * a)
    o.rim, o.shadow, o.drop, o.blur, o.sheen = 0.32 * a, 0.35 * a, 3, 8, 0.8
    if glow and c then o.glow, o.gr, o.gg, o.gb, o.blur = glow * a, c[1], c[2], c[3], 10 end
    UI.glass(G, x, y, w, h, rad, o)
  end
  local function fitPx(s, px, bold, room, least)
    local wd = UI.font(px, bold):getWidth(s)
    if wd <= room then return px end
    return max(least or px * 0.7, px * room / wd)
  end
  -- the size, px at most, at which s wraps to two lines in room (kept: a ball's description is asked
  -- for every frame)
  local two = {}
  function L.twoLines(s, px, room)
    if two.s ~= s or two.px ~= px or two.room ~= room then
      two.s, two.px, two.room = s, px, room
      local k = 1
      while k > 0.66 do
        local _, lines = UI.font(px * k, false):getWrap(s, room)
        if #lines <= 2 then break end
        k = k - 0.06
      end
      two.at = px * k
    end
    return two.at
  end
  -- words with their middle on cy
  local function words(G, s, x, cy, px, bold, r, g, b, a, align, w)
    local f = UI.font(px, bold)
    UI.plain(G, s, x, cy - f:getHeight() / 2, px, bold, r, g, b, a, align, w)
    return f:getWidth(s)
  end
  local function bar(G, x, y, w, h, share, a, trail)
    share = max(0, min(1, share or 0))
    G.setColor(0, 0, 0, 0.55 * a)
    G.rectangle("fill", x, y, w, h, h / 2, h / 2)
    if trail and trail > share then
      G.setColor(1, 0.85, 0.85, 0.75 * a)
      G.rectangle("fill", x, y, max(h, w * trail), h, h / 2, h / 2)
    end
    if share <= 0 then return end
    local r, g, b = 0.24, 0.88, 0.42
    if share <= 0.2 then r, g, b = 1, 0.3, 0.28 elseif share <= 0.5 then r, g, b = 1, 0.78, 0.22 end
    G.setColor(r, g, b, a)
    local wd = max(h, w * share)
    G.rectangle("fill", x, y, wd, h, h / 2, h / 2)
    G.setColor(1, 1, 1, 0.35 * a)
    G.rectangle("fill", x + h * 0.4, y + h * 0.16, max(0, wd - h * 0.8), h * 0.26, h * 0.13, h * 0.13)
  end
  local function hpOf(info) return info.maxHp and info.maxHp > 0 and info.hp / info.maxHp or 1 end
  -- ------- a status over a health card: a slanted chip in its colour, its sign and short name, on the card's edge
  local SHORT = { BRN = T.mark("BRN"), PAR = T.mark("PAR"), PSN = T.mark("PSN"), TOX = T.mark("TOX"), SLP = T.mark("SLP"), FRZ = T.mark("FRZ"), CNF = T.mark("CNF") }
  local TONE = { BRN = { 0.96, 0.38, 0.12 }, PAR = { 0.93, 0.68, 0.05 }, PSN = { 0.66, 0.28, 0.86 }, TOX = { 0.48, 0.16, 0.70 },
    SLP = { 0.42, 0.45, 0.62 }, FRZ = { 0.20, 0.66, 0.92 }, CNF = { 0.90, 0.30, 0.62 } }
  function L.codeOf(b) return Rd.statusOf(b) end
  local function sign(G, code, x, y, s)
    if code == "BRN" then
      G.polygon("fill", x + 0.1 * s, y - s, x + 0.72 * s, y + 0.1 * s, x + 0.5 * s, y + 0.8 * s, x - 0.5 * s, y + 0.8 * s, x - 0.72 * s, y + 0.15 * s)
    elseif code == "PAR" then
      G.polygon("fill", x + 0.35 * s, y - s, x - 0.6 * s, y + 0.18 * s, x + 0.05 * s, y + 0.18 * s)
      G.polygon("fill", x - 0.35 * s, y + s, x + 0.6 * s, y - 0.18 * s, x - 0.05 * s, y - 0.18 * s)
    elseif code == "PSN" or code == "TOX" then
      G.circle("fill", x, y + 0.25 * s, 0.6 * s, 14)
      G.polygon("fill", x, y - s, x + 0.52 * s, y + 0.05 * s, x - 0.52 * s, y + 0.05 * s)
    elseif code == "SLP" then
      G.setLineWidth(max(1, 0.32 * s)); G.line(x - 0.6 * s, y - 0.65 * s, x + 0.6 * s, y - 0.65 * s, x - 0.6 * s, y + 0.65 * s, x + 0.6 * s, y + 0.65 * s)
    elseif code == "FRZ" then
      G.setLineWidth(max(1, 0.26 * s))
      for q = 0, 2 do local a = q * pi / 3 + pi / 6; G.line(x - cos(a) * s, y - sin(a) * s, x + cos(a) * s, y + sin(a) * s) end
    else
      G.setLineWidth(max(1, 0.26 * s)); G.arc("line", "open", x, y, 0.8 * s, 0.3, 4.6, 14); G.arc("line", "open", x + 0.12 * s, y, 0.38 * s, 1.6, 6.6, 10)
    end
    G.setLineWidth(1)
  end
  -- (its top left at x, y; u the look's unit; -> its width)
  function L.status(G, code, x, y, u)
    local c = TONE[code]
    if not c then return 0 end
    local str = T(SHORT[code])
    local h, px = 13 * u, 8.5 * u
    local w, k = UI.font(px, true):getWidth(str) + 20 * u, 2 * u
    G.setColor(0, 0, 0, 0.35); G.polygon("fill", x + k + u, y + 1.5 * u, x + w + k + u, y + 1.5 * u, x + w - k + u, y + h + 1.5 * u, x - k + u, y + h + 1.5 * u)
    G.setColor(1, 1, 1, 0.95); G.polygon("fill", x + k - 1.2 * u, y - u, x + w + k + 1.2 * u, y - u, x + w - k + 1.2 * u, y + h + u, x - k - 1.2 * u, y + h + u)
    G.setColor(c[1], c[2], c[3], 1); G.polygon("fill", x + k, y, x + w + k, y, x + w - k, y + h, x - k, y + h)
    G.setColor(1, 1, 1, 0.16); G.polygon("fill", x + k, y, x + w + k, y, x + w, y + h * 0.45, x, y + h * 0.45)
    G.setColor(1, 1, 1, 1)
    sign(G, code, x + 8.5 * u, y + h / 2, 4 * u)
    words(G, str, x + 14.5 * u, y + h / 2, px, true, 1, 1, 1, 1)
    return w
  end
  local function sexMark(G, g, x, cy, s)
    G.setLineWidth(max(1.2, s * 0.32))
    if g == "M" then
      G.setColor(0.45, 0.72, 1, 1)
      G.circle("line", x + s, cy + s * 0.3, s * 0.8, 18)
      local ax, ay = x + s * 2.3, cy - s
      G.line(x + s * 1.55, cy - s * 0.25, ax, ay); G.line(ax - s * 0.8, ay, ax, ay, ax, ay + s * 0.8)
    elseif g == "F" then
      G.setColor(1, 0.5, 0.68, 1)
      G.circle("line", x + s, cy - s * 0.4, s * 0.8, 18)
      G.line(x + s, cy + s * 0.4, x + s, cy + s * 1.5); G.line(x + s * 0.4, cy + s * 0.95, x + s * 1.6, cy + s * 0.95)
    end
    G.setLineWidth(1)
  end
  local function typeDisc(G, cx, cy, rad, name, c, a)
    G.setColor(c[1], c[2], c[3], a)
    G.circle("fill", cx, cy, rad, 32)
    local img = Rd.Den and Rd.Den.typeIcon and name and Rd.Den.typeIcon(name)
    if img then
      local k = rad * 1.9 / img:getWidth()
      G.setColor(1, 1, 1, a)
      G.draw(img, cx, cy, 0, k, k, img:getWidth() / 2, img:getHeight() / 2)
    end
  end

  -- ------- a button: glass, lit in its colour while chosen (it grows out of its place to the left)
  local BLACK = { 0.1, 0.04, 0.12 }
  local function button(G, t, item, sel, live, u, centred)
    local c = item.rgb
    local a = live and 1 or 0.45
    local x, w = t.x, t.w
    if sel and not centred then x, w = x - 9 * u, w + 9 * u end
    panel(G, x, t.y, w, t.h, min(t.h / 2, 14 * u), 1, c, sel and 0.72 or 0.1, sel and 0.55 + 0.15 * sin(now() * 4) or nil)
    local s = min(t.h * 0.3, 11 * u)
    local px = min(16 * u, t.h * 0.46)
    local word = T(item.word)
    local ex, tx
    if centred and t.h > t.w * 0.62 then
      -- (tall: its emblem over its word)
      ex = t.x + t.w / 2
      G.setLineWidth(max(1.2, s * 0.15)); G.setLineJoin("bevel")
      G.setColor(sel and 1 or c[1], sel and 1 or c[2], sel and 1 or c[3], a)
      Pad.EMBLEM[item.id](G, ex, t.y + t.h * 0.37, s, BLACK)
      G.setLineWidth(1)
      words(G, word, t.x, t.y + t.h * 0.76, fitPx(word, px, true, t.w - 8 * u), true, 1, 1, 1, a, "center", t.w)
      return
    end
    local ds = t.h * 0.39
    ex = x + t.h / 2
    G.setColor(sel and 1 or c[1], sel and 1 or c[2], sel and 1 or c[3], (sel and 0.24 or 0.2) * a)
    G.circle("fill", ex, t.y + t.h / 2, ds, 28)
    G.setLineWidth(max(1.2, ds * 0.11)); G.setLineJoin("bevel")
    G.setColor(sel and 1 or c[1], sel and 1 or c[2], sel and 1 or c[3], a)
    Pad.EMBLEM[item.id](G, ex, t.y + t.h / 2, ds * 0.64, BLACK)
    G.setLineWidth(1)
    tx = x + t.h * 1.02
    words(G, word, tx, t.y + t.h / 2, fitPx(word, px, true, x + w - tx - 10 * u), true, 1, 1, 1, a)
  end

  -- a small pill: Back
  local function backPill(G, x, y, w, h, u)
    local t = rset(Pad.where.back, x, y, w, h)
    panel(G, x, y, w, h, h / 2, 1)
    UI.chevron(G, x + h * 0.55, y + h / 2, h * 0.36, -1, 1, 1, 1, 0.85, max(1.5, 1.8 * u))
    local word, room = T.c("button", "Back"), w - h * 0.95
    words(G, word, x + h * 0.75, y + h / 2, fitPx(word, 12 * u, true, room - 2 * u), true, 1, 1, 1, 0.95, "center", room)
    return t
  end

  local EFF = { super = { 0.35, 0.95, 0.5 }, normal = { 0.78, 0.76, 0.84 }, weak = { 0.72, 0.68, 0.78 }, none = { 1, 0.42, 0.42 } }
  -- a move (or an item of the pouch): its type's disc, the name, how it does, the PP
  local function moveCard(G, t, mv, sel, u, namePx)
    local c = mv.rgb or GREY
    local live
    if mv.live ~= nil then live = mv.live else live = (mv.pp or 0) > 0 end
    local a = live and 1 or 0.45
    panel(G, t.x, t.y, t.w, t.h, 12 * u, 1, sel and PINK or c, sel and 0.6 or 0.12, sel and 0.6 or nil)
    if mv.max then
      G.setLineWidth(max(1.5, 1.6 * u))
      G.setColor(1, 0.3, 0.48, 0.7 + 0.3 * sin(now() * 5))
      G.rectangle("line", t.x, t.y, t.w, t.h, 12 * u, 12 * u); G.setLineWidth(1)
    end
    local rad = min(t.h * 0.33, 13 * u)
    local cx, cy = t.x + rad + 8 * u, t.y + t.h / 2
    if mv.itemId and Pad.itemIcon then Pad.itemIcon(G, mv.itemId, cx - rad, cy - rad, rad * 2, c)
    else typeDisc(G, cx, cy, rad, mv.typeName, c, a) end
    local nx = cx + rad + 8 * u
    local eff = mv.eff and Pad.EFF_WORD[mv.eff]
    local pp = mv.right or pair(mv.pp or 0, mv.maxPp or 0, "/")
    local ppPx = 11 * u
    local pw = UI.font(ppPx, true):getWidth(pp)
    words(G, mv.name or "?", nx, eff and t.y + t.h * 0.35 or cy, namePx, true, 1, 1, 1, a)
    if eff then
      local e = EFF[mv.eff] or EFF.normal
      words(G, mv.effWord or T(eff), nx, t.y + t.h * 0.7, 9.5 * u, false, e[1], e[2], e[3], a)
    end
    if not live then G.setColor(1, 0.4, 0.4, 1) end
    words(G, pp, t.x + t.w - pw - 11 * u, cy, ppPx, true, live and 0.86 or 1, live and 0.84 or 0.45, live and 0.92 or 0.45, 1)
  end

  function Pad.draw(G, w, h, r)
    local W = Pad.where
    local cmd = r and r.cmd
    if not cmd then return W.panel end
    local u = h / 360
    local tall = tallOf(w, h)
    L.tall = tall
    if tall then
      G.push("all")
      L.pad.draw(G, w, h, r)
      G.pop()
      return W.panel
    end
    local menu, cur = cmd.menu, cmd.cursor or 1
    local E = 10 * u
    G.push("all")
    if menu == "main" or menu == "yesno" then
      local items = menu == "yesno" and Pad.YESNO or Pad.ITEMS
      local n = #items
        local bw, bh, pitch = 118 * u, 36 * u, 42 * u
        local x, top = w - E - bw, h - E - bh - (n - 1) * pitch
        for i, it in ipairs(items) do
          local t = rset(menu == "yesno" and W["move" .. i] or W[it.id], x, top + (i - 1) * pitch, bw, bh)
          button(G, t, it, i == cur, menu == "yesno" or (Pad.live(it.id) and not (it.id == "bag" and cmd.bagEmpty)), u)
        end
        rset(W.panel, x - 12 * u, top, bw + 12 * u + E, h - top)
      if menu == "yesno" then rset(W.back, 0, 0, 0, 0); rset(W.dynamax, 0, 0, 0, 0); rset(W.move3, 0, 0, 0, 0); rset(W.move4, 0, 0, 0, 0) end
    elseif menu == "target" then
      L.targets(G, w, h, r, u)
    else
      local list = cmd.moveList or {}
      local n = max(1, #list)
      local gap, cw, ch = 5 * u, 178 * u, 37 * u
      local x0, top = w - E - cw, h - E - n * ch - (n - 1) * gap
      -- (one size of name for the whole list: the longest decides it)
      local px = 14 * u
      for i = 1, n do
        local mv = list[i]
        if mv then
          local pw = UI.font(11 * u, true):getWidth(mv.right or pair(mv.pp or 0, mv.maxPp or 0, "/")) + 8 * u
          px = min(px, fitPx(mv.name or "?", 14 * u, true, cw - 53 * u - pw, 9 * u))
        end
      end
      local bh = 24 * u
      local by = top - bh - 8 * u
      if cmd.canDmax then
        local dw, dh = 112 * u, 30 * u
        local d = rset(W.dynamax, w - E - dw, by + bh - dh, dw, dh)
        Pad.drawDynamaxPill(G, d.x, d.y, d.w, d.h, cmd.dmax == true)
        backPill(G, d.x - 72 * u, by, 64 * u, bh, u)
      else
        rset(W.dynamax, 0, 0, 0, 0)
        backPill(G, w - E - 64 * u, by, 64 * u, bh, u)
      end
      for i = 1, 4 do
        local t = W["move" .. i]
        if list[i] then
          rset(t, x0, top + (i - 1) * (ch + gap), cw, ch)
          moveCard(G, t, list[i], i == cur, u, px)
        else rset(t, 0, 0, 0, 0) end
      end
      local left = min(x0, W.back.x)
      rset(W.panel, left - 4 * u, by - 10 * u, w - left + 4 * u, h - by + 10 * u)
    end
    G.pop()
    return W.panel
  end

  -- the targets: the boss's card over the four's, those a move reaches lit
  function L.targets(G, w, h, r, u)
    local W, c = Pad.where, r.cmd
    local list, t0 = c.moveList or {}, r.t or 0
    local all = c.allPick ~= nil
    for i = 1, 4 do rset(W["move" .. i], 0, 0, 0, 0) end
    rset(W.dynamax, 0, 0, 0, 0)
    local bi
    for i = 1, 4 do if list[i] and list[i].boss then bi = i end end
    local gap = 8 * u
    local cw, ch = min(140 * u, (w - 40 * u - gap * 3) / 4), 50 * u
    local bw, bh = 210 * u, 44 * u
    local ph, pw = 28 * u + bh + ch + gap, 4 * cw + 3 * gap + 24 * u
    local px, py = (w - pw) / 2, (h - ph) / 2 + 10 * u
    rset(W.panel, px, py, pw, ph)
    panel(G, px, py, pw, ph, 16 * u, 1)
    backPill(G, px + pw - 74 * u, py + 12 * u, 62 * u, 30 * u, u)
    local function card(x, y, cwid, chei, ic, name, sub, subC, sel, live, share, red, st)
      panel(G, x, y, cwid, chei, 11 * u, live and 1 or 0.55, PINK, sel and 0.62 or 0.06, sel and 0.6 or nil)
      local is = min(chei * 0.86, 40 * u)
      if ic then Pad.monIcon(G, ic, x + 5 * u, y + (chei - is) / 2, is, t0, live and 1 or 0.5, red) end
      local nx = x + is + 9 * u
      local room = x + cwid - nx - 9 * u
      local a = live and 1 or 0.6
      words(G, name, nx, y + chei * (sub and 0.24 or 0.34), fitPx(name, 12.5 * u, true, room), true, 1, 1, 1, a)
      if sub then local s = subC or GREY; words(G, sub, nx, y + chei * 0.52, 9 * u, false, s[1], s[2], s[3], a) end
      bar(G, nx, y + chei * 0.76, room, 4 * u, share, a)
      if st then L.status(G, st, x + 7 * u, y - 5 * u, u * 0.9) end
    end
    local boss = r.boss
    if boss then
      local live = bi ~= nil or c.allPick == "spread"
      local sel = c.allPick == "spread" or (bi and c.cursor == bi)
      local x, y = (w - bw) / 2, py + 12 * u
      card(x, y, bw, bh, r.bossIcon, boss.name, c.bossEff and T(Pad.EFF_WORD[c.bossEff]), EFF[c.bossEff], sel, live,
        (boss.dispHp or boss.mon.hp or 0) / max(1, boss.mon.maxHp or 1), true, L.codeOf(boss))
      if bi then rset(W["move" .. bi], x, y, bw, bh) end
    end
    local y0 = py + 12 * u + bh + 10 * u
    for i = 1, 4 do
      local m, row = r.members and r.members[i], list[i]
      if m and m.b then
        local x, y = px + 12 * u + (i - 1) * (cw + gap), y0
        local isBoss = row and row.boss
        local live = row ~= nil and not isBoss and row.live ~= false
        local sel
        if all then sel = row ~= nil and row.hit == true else sel = not isBoss and c.cursor == i end
        local sub, sc
        if row and not isBoss and row.eff then sub, sc = T(Pad.EFF_WORD[row.eff]), EFF[row.eff]
        elseif not live then sub = (m.b.down or 0) > 0 and T("Fainted") or (row and not isBoss and row.note) or (i == c.actor and T("User")) or nil end
        card(x, y, cw, ch, m.info and m.info.icon, m.info and m.info.name or m.b.name, sub, sc, sel, live,
          (tonumber(m.b.mon.hp) or 0) / max(1, tonumber(m.b.mon.maxHp) or 1), false, L.codeOf(m.b))
        if row and not isBoss then rset(W["move" .. i], x, y, cw, ch) end
      end
    end
  end

  -- ------- the four in order, and the one choosing
  local function mark(G, kind, cx, cy, s, t)
    if kind == "done" then
      G.setColor(0.3, 0.88, 0.46, 1); G.circle("fill", cx, cy, s, 24)
      G.setColor(1, 1, 1, 1); G.setLineWidth(max(1.5, s * 0.26))
      G.line(cx - s * 0.45, cy, cx - s * 0.1, cy + s * 0.36, cx + s * 0.48, cy - s * 0.34); G.setLineWidth(1)
    elseif kind == "fight" or kind == "status" or kind == "item" then Bh.actionIcon(G, kind, cx, cy, s)
    else
      for k = -1, 1 do
        local lift = kind == "now" and max(0, sin(t * 6 - k * 1.1)) * s * 0.45 or 0
        G.setColor(1, 1, 1, kind == "now" and 1 or 0.4)
        G.circle("fill", cx + k * s * 0.68, cy - lift, s * 0.22, 12)
      end
    end
  end
  local function orderRow(G, x, y, w, h, u, m, kind, isNow, t, key)
    local info = m.info or {}
    local v = moving(Rd.current())
    local e = ease(v.slide[key] or 0, isNow and 1 or 0, 0.2, t - (v.slideT[key] or t))
    v.slide[key], v.slideT[key] = e, t
    if L.tall then y = y + 3 * u * e else w = w + 14 * u * e end
    panel(G, x, y, w, h, 10 * u, 1, PINK, 0.5 * e, e > 0.05 and 0.5 * e or nil)
    local is = h * 0.95
    Bh.icon(G, info.icon, x + 4 * u, y + (h - is) / 2 - 1 * u, is, isNow and t or 0)
    local rx = x + 6 * u + is
    mark(G, kind, x + w - 14 * u, y + h * 0.36, 7 * u, t)
    if info.energy then
      local ex, ey = x + w - 31 * u, y + h * 0.36
      UI.glow(G, ex, ey, 9 * u, 1, 0.2, 0.45, 0.5 + 0.3 * sin(t * 6))
      UI.ring(G, ex, ey, 5 * u, 1, 0.4, 0.6, 1, nil, 0, 2 * u)
    end
    bar(G, rx, y + h - 9 * u, x + w - rx - 8 * u, 4 * u, hpOf(info), 1)
    local st = L.codeOf(m.b)
    if st then L.status(G, st, x + 5 * u, y - 4 * u, u * 0.86) end
  end
  local function orderBox(G, w, h, slot)
    local u = h / 360
    L.tall = tallOf(w, h)
    if L.tall then
      local gap = 6 * u
      local cw = (w - 20 * u - gap * 3) / 4
      return 10 * u + (slot - 1) * (cw + gap), 65 * u, cw, 34 * u, u
    end
    return 8 * u, 8 * u + (slot - 1) * 38 * u, 88 * u, 33 * u, u
  end
  function Bh.drawOrder(G, w, h, members, cmd, t)
    if cmd and cmd.menu == "target" then return end
    G.push("all")
    for i, m in ipairs(members) do
      local isNow = cmd and cmd.actor == i
      local c = cmd and cmd.chosen and cmd.chosen[i]
      local x, y, bw, bh, u = orderBox(G, w, h, i)
      orderRow(G, x, y, bw, bh, u, m, c and Bh.actionOf(m, c) or (isNow and "now" or "wait"), isNow, t, i)
    end
    G.pop()
  end
  function Bh.drawRows(G, w, h, rows, t)
    G.push("all")
    for slot, rw in ipairs(rows) do
      local x, y, bw, bh, u = orderBox(G, w, h, slot)
      orderRow(G, x, y, bw, bh, u, rw[2], rw.kind or "fight", false, t, slot + 10)
    end
    G.pop()
  end
  function Bh.drawPanel(G, w, h, m, foot)
    if not m then return end
    local r = Rd.current()
    if r and r.cmd and r.cmd.menu == "target" then return end
    local info = m.info or {}
    local u = h / 360
    local tall = tallOf(w, h)
    local E = 10 * u
    local pw, ph = tall and w - E * 2 or 196 * u, 52 * u
    local bottom = (foot or h) - E
    if tall and not (D.padAway and D.padAway()) then
      -- (above the pad, whatever it is showing; at the foot with the pad on another screen)
      bottom = L.pad.top(w, foot or h) - 4 * (w / 180)
    end
    local x, y = E, bottom - ph
    G.push("all")
    panel(G, x, y, pw, ph, 13 * u, 1)
    G.setColor(PINK[1], PINK[2], PINK[3], 1)
    G.rectangle("fill", x + 5 * u, y + 9 * u, 3 * u, ph - 18 * u, 1.5 * u, 1.5 * u)
    local is = 42 * u
    Bh.icon(G, info.icon, x + 10 * u, y + (ph - is) / 2 - 1 * u, is, r and r.t or 0)
    local x0, x1 = x + 57 * u, x + pw - 12 * u
    local lv = T("Lv.") .. " " .. tostring(info.level or 1)
    local lw = UI.font(11 * u, true):getWidth(lv)
    local nm = info.name or "?"
    local nw = words(G, nm, x0, y + 14 * u, fitPx(nm, 14.5 * u, true, x1 - x0 - lw - 20 * u), true, 1, 1, 1, 1)
    sexMark(G, info.gender, x0 + nw + 5 * u, y + 13.5 * u, 3.2 * u)
    words(G, lv, x1 - lw, y + 14.5 * u, 11 * u, true, 0.86, 0.8, 0.92, 1)
    bar(G, x0, y + 25 * u, x1 - x0, 6 * u, hpOf(info), 1)
    words(G, pair(tonumber(info.hp) or 0, tonumber(info.maxHp) or 0, " / "), x0, y + ph - 12.5 * u, 11 * u, true, 1, 1, 1, 0.95)
    if not tall then
      local ex = x1 - 62 * u
      G.setColor(0, 0, 0, 0.5); G.rectangle("fill", ex, y + ph - 14 * u, 62 * u, 3 * u, 1.5 * u, 1.5 * u)
      G.setColor(0.36, 0.76, 1, 1); G.rectangle("fill", ex, y + ph - 14 * u, 62 * u * max(0.03, min(1, info.exp or 0)), 3 * u, 1.5 * u, 1.5 * u)
    end
    if L.codeOf(m.b) then L.status(G, L.codeOf(m.b), x0, y - 9 * u, u) end
    if info.dmax then
      local word = T("DYNAMAX  %d", info.dmax)
      local tw = UI.font(10 * u, true):getWidth(word) + 18 * u
      panel(G, x + pw - tw - 8 * u, y - 11 * u, tw, 18 * u, 9 * u, 1, PINK, 0.85, 0.6)
      words(G, word, x + pw - tw - 8 * u, y - 2 * u, 10 * u, true, 1, 1, 1, 1, "center", tw)
    end
    G.pop()
  end

  -- ------- the boss's plate and the words
  function L.boss(G, w, h, r, a)
    local b = Bosses[r.key]
    local u = h / 360
    local tall = tallOf(w, h)
    local pw, ph = tall and w - 76 * u or min(250 * u, w - 240 * u), 40 * u
    local x, y = tall and 10 * u or (w - pw) / 2, 8 * u - (1 - a) * 14 * u
    G.push("all")
    local sh = r.boss and r.boss.shieldShown
    panel(G, x, y, pw, ph, 13 * u, a, PINK, 0.1, 0.25)
    local st = r.boss and L.codeOf(r.boss)
    local nx = x + 14 * u
    local stW = st and UI.font(8.5 * u, true):getWidth(T(SHORT[st])) + 24 * u or 0
    local nw = words(G, b.name, nx, y + 14 * u, fitPx(b.name, 16 * u, true, pw - 40 * u - stW), true, 1, 1, 1, a)
    if st and a > 0.5 then L.status(G, st, nx + nw + 9 * u, y + 7.5 * u, u) end
    local share = max(0, min(1, r.hpShown or 1))
    -- (what a blow took stays pale behind the bar a moment)
    local v = moving(r)
    v.hp = max(share, (v.hp or share) - max(0, r.t - (v.hpT or r.t)) * 0.25)
    v.hpT = r.t
    bar(G, nx, y + 26 * u, pw - 28 * u, 7 * u, share, a, v.hp)
    if sh and sh.left > 0 and sh.max > 0 then
      local gap = 4 * u
      local sw = min(26 * u, (pw - 28 * u - gap * (sh.max - 1)) / sh.max)
      local sx = x + (pw - sh.max * sw - (sh.max - 1) * gap) / 2
      for k = 1, sh.max do
        local on = k <= sh.left
        local px = sx + (k - 1) * (sw + gap)
        panel(G, px, y + ph + 4 * u, sw, 8 * u, 4 * u, a, on and PINK or GREY, on and 0.95 or 0.3, on and 0.7 or nil)
      end
    end
    G.pop()
  end
  -- the words (r.say) in their panel, n characters of them typed so far: wrapped once, whole, so a word
  -- never jumps to the next line as it types
  local said = { lines = {} }
  local function wrapped(s, wd, px)
    if said.s ~= s or said.w ~= wd or said.px ~= px then
      said.s, said.w, said.px = s, wd, px
      local ok, _, lines = pcall(function() return UI.font(px, false):getWrap(s, wd) end)
      said.lines = ok and lines or { s }
      said.n = {}
      for i, line in ipairs(said.lines) do said.n[i] = Rd.chars(line) end
    end
    return said.lines, said.n
  end
  function L.say(G, w, h, r, n)
    local u = h / 360
    local e = UI.outCubic((r.t - (r.sayT or 0)) / 0.18)
    local tall = tallOf(w, h)
    -- (a question: clear of its Yes / No - left of them, above an upright screen's pad)
    local asks = r.ask and r.ask.kind == "yesno" and not (D.padAway and D.padAway())
    local x0, foot, room = 0, h - 10 * u, w
    if asks and tall then foot = L.pad.top(w, h) - 4 * (w / 180)
    elseif asks then room = w - 138 * u end
    local pw = min(room - 20 * u, 500 * u)
    if room < w then x0 = room - pw - 10 * u else x0 = (w - pw) / 2 end
    local px = 16 * u
    local lines, counts = wrapped(r.say, floor(pw - 44 * u), px)
    local lh = UI.font(px, false):getHeight()
    local ph = max(tall and 66 * u or 54 * u, #lines * lh + 18 * u)
    local x, y = x0, foot - ph + (1 - e) * 8 * u
    G.push("all")
    panel(G, x, y, pw, ph, 14 * u, 1)
    G.setColor(PINK[1], PINK[2], PINK[3], 1)
    G.rectangle("fill", x + 7 * u, y + 11 * u, 3 * u, ph - 22 * u, 1.5 * u, 1.5 * u)
    -- (its lines centred up and down, held still while they type out)
    local ty = y + (ph - #lines * lh) / 2
    for i, line in ipairs(lines) do
      if n <= 0 then break end
      UI.text(G, n >= counts[i] and line or line:sub(1, Rd.charsEnd(line, n)), x + 22 * u, ty + (i - 1) * lh, px, false, 1, 1, 1, 1)
      n = n - counts[i]
    end
    G.pop()
  end

  -- ------- the catch: the choice, the ball box (the balls side by side, the chosen one large)
  local CATCH = { id = "catch", word = T.mark("Catch"), rgb = PINK }
  local LEAVE = { id = "leave", word = T.mark("Don't Catch"), rgb = { 0.72, 0.66, 0.84 } }
  -- the ball box's place, eased to the chosen one the short way round
  function L.ballAt(r, n)
    local v, c = moving(r), r.cmd
    v.ball = v.ball or c.ball
    if n > 0 then
      local d = (c.ball - v.ball + n / 2) % n - n / 2
      v.ball = (v.ball + ease(0, d, 0.22, r.t - (v.ballT or r.t)) - 1) % n + 1
    end
    v.ballT = r.t
    return v.ball
  end
  function Rd.drawCatch(G, w, h)
    local r = Rd.current()
    local c, W = r.cmd, D.catchWhere
    if not c then return end
    local u, tall, E = h / 360, tallOf(w, h), 10 * (h / 360)
    if tall then
      G.push("all")
      L.pad.catch(G, w, h, r, W)
      G.pop()
      return
    end
    -- (no Back drawn here: B, or a tap off the box)
    rset(W.back, 0, 0, 0, 0)
    G.push("all")
    if c.menu == "catchq" then
      local bw, bh = 140 * u, 38 * u
      local t1 = rset(W.catch, w - E - bw, h - E - bh * 2 - 6 * u, bw, bh)
      local t2 = rset(W.leave, w - E - bw, h - E - bh, bw, bh)
      rset(W.panel, t1.x - 12 * u, t1.y, w, h)
      button(G, t1, CATCH, c.cursor == 1, #c.balls > 0, u)
      button(G, t2, LEAVE, c.cursor == 2, true, u)
    else
      local n, bl = #c.balls, c.balls[c.ball]
      local pw, ph = 300 * u, 162 * u
      local x, y = w - E - pw, h - E - ph
      rset(W.panel, x, y, pw, ph)
      panel(G, x, y, pw, ph, 16 * u, 1)
      local cx, cy = x + pw / 2, y + 36 * u
      local at = L.ballAt(r, n)
      UI.glow(G, cx, cy, 44 * u, 1, 0.3, 0.55, 0.32)
      for i = 1, n do
        local off = (i - at + n / 2) % n - n / 2
        local ao = math.abs(off)
        if ao < 2.4 then
          local s = (ao < 1 and 44 - 18 * ao or 26 - 3 * (ao - 1)) * u
          Rd.itemIcon(G, c.balls[i].item, cx + off * 52 * u - s / 2, cy - s / 2, s, nil,
            ao < 1 and 1 - 0.45 * ao or max(0, 0.55 - 0.4 * (ao - 1)))
        end
      end
      local ar = 17 * u
      for k = -1, 1, 2 do
        local ax = k < 0 and x + 12 * u + ar or x + pw - 12 * u - ar
        panel(G, ax - ar, cy - ar, ar * 2, ar * 2, ar, 1, PINK, 0.22)
        UI.chevron(G, ax + k * 1.5 * u, cy, 12 * u, k, 1, 1, 1, 1, 2.4 * u)
        rset(k < 0 and W.left or W.right, ax - ar - 6 * u, cy - ar - 8 * u, ar * 2 + 12 * u, ar * 2 + 16 * u)
      end
      if bl then
        local cnt = xN(bl.n or 0)
        local nf = UI.font(16 * u, true)
        local cwid = UI.font(11 * u, true):getWidth(cnt) + 14 * u
        local nw = nf:getWidth(bl.name or "?")
        local sx = cx - (nw + 7 * u + cwid) / 2
        words(G, bl.name or "?", sx, y + 75 * u, 16 * u, true, 1, 1, 1, 1)
        G.setColor(1, 1, 1, 0.16); G.rectangle("fill", sx + nw + 7 * u, y + 67 * u, cwid, 16 * u, 8 * u, 8 * u)
        words(G, cnt, sx + nw + 7 * u, y + 75 * u, 11 * u, true, 1, 1, 1, 1, "center", cwid)
        UI.plain(G, bl.desc or "", x + 18 * u, y + 87 * u, L.twoLines(bl.desc or "", 10.5 * u, pw - 36 * u), false, 0.86, 0.82, 0.9, 1, "center", pw - 36 * u)
      end
      local t = rset(W.use, x + 12 * u, y + ph - 38 * u, pw - 24 * u, 30 * u)
      panel(G, t.x, t.y, t.w, t.h, t.h / 2, 1, PINK, 0.85, 0.5)
      words(G, T("Use"), t.x, t.y + t.h / 2, 15 * u, true, 1, 1, 1, 1, "center", t.w)
    end
    G.pop()
  end

  -- ------- the rewards card: the boss on a pool of light, the items coming in one by one
  Rd.CARD.IN_S = 0.3
  L.ITEM_AT, L.ITEM_EACH, L.ITEM_S = 0.45, 0.09, 0.28
  local bg, bgW, bgH
  local boxes = {}
  function Rd.drawRewards(G, w, h)
    local r = Rd.current()
    local out = r and r.rewards
    if not out then return end
    local tall = w / h < 1
    local u = tall and w / 360 or min(h / 360, w / 520)
    local v = r.t - (r.rewardsT or r.t)
    local a = min(1, v / Rd.CARD.IN_S)
    if bgW ~= w or bgH ~= h then
      bgW, bgH = w, h
      bg = G.newMesh({ { 0, 0, 0, 0, 0.07, 0.025, 0.11, 1 }, { w, 0, 0, 0, 0.1, 0.03, 0.14, 1 },
        { w, h, 0, 0, 0.27, 0.035, 0.17, 1 }, { 0, h, 0, 0, 0.34, 0.04, 0.2, 1 } }, "fan", "static")
    end
    G.push("all")
    G.setColor(1, 1, 1, a)
    G.draw(bg)
    -- the boss: slow rays behind it, a pool of light under it
    local bx, by, bw, bh
    if tall then bx, by, bw, bh = w / 2, h * 0.44, w * 0.78, h * 0.27
    else bx, by, bw, bh = w * 0.27, h * 0.8, w * 0.42, h * 0.56 end
    local ey = by - bh * 0.5
    G.setBlendMode("add")
    for i = 0, 9 do
      local ang = i / 10 * 2 * pi + r.t * 0.07
      local R, wd = max(w, h) * 0.55, 0.11
      G.setColor(1, 0.3, 0.55, 0.045 * a)
      G.polygon("fill", bx, ey, bx + cos(ang - wd) * R, ey + sin(ang - wd) * R, bx + cos(ang + wd) * R, ey + sin(ang + wd) * R)
    end
    UI.glow(G, bx, ey, bh * 0.95, 1, 0.25, 0.5, 0.34 * a)
    G.push(); G.translate(bx, by); G.scale(1, 0.24)
    UI.glow(G, 0, 0, bw * 0.55, 1, 0.45, 0.65, 0.5 * a)
    G.pop()
    for i = 1, 18 do
      local p = (r.t * (0.07 + 0.03 * (i % 4)) + i * 0.379) % 1
      UI.glow(G, bx + sin(i * 2.4) * bw * 0.55 + sin(r.t + i) * 5 * u, by - p * bh * 1.25, (1.6 + i % 3) * u, 1, 0.6, 0.78, sin(p * pi) * 0.55 * a)
    end
    G.setBlendMode("alpha")
    local img, q = Rd.frameAt(r.key, r.t)
    local box = D.frameBox()
    if img and box then
      local iw, ih = box[3] - box[1], box[4] - box[2]
      local e = UI.outBack(min(1, v / 0.45))
      local k = min(bh / ih, bw / iw) * (0.86 + 0.14 * e)
      G.setColor(1, 1, 1, a)
      Rd.pixel(img, q, bx, by, 0, k, k * (1 + 0.012 * sin(r.t * 2)), (box[1] + box[3]) / 2, box[4])
    end
    -- the head: what happened, the boss's stars
    local b = Bosses[r.key]
    local th = r.throw
    local caught = th and th.caught
    local name = b and b.name or T("It")
    local title = caught and T("You caught %s!", name) or T("You defeated %s!", name)
    local hx, hy = tall and 0 or 20 * u, tall and h * 0.045 or 14 * u
    local slide2 = (1 - UI.outCubic(v / 0.35)) * 24 * u
    local tpx = fitPx(title, tall and 24 * u or 23 * u, true, tall and w - 30 * u or w * 0.48)
    if tall then UI.text(G, title, 0, hy - slide2, tpx, true, 1, 1, 1, a, "center", w)
    else UI.text(G, title, hx - slide2, hy, tpx, true, 1, 1, 1, a) end
    local n = b and b.stars or 1
    local ss, sy = 15 * u, hy + 40 * u
    for i = 1, n do
      local pop = min(1, max(0, (v - 0.25 - (i - 1) * 0.07) / 0.16))
      if pop > 0 then
        local sz = ss * UI.outBack(pop)
        local sx = tall and w / 2 + (i - (n + 1) / 2) * ss * 1.12 or hx + (i - 0.5) * ss * 1.12
        G.setColor(1, 0.8, 0.32, a)
        Rd.drawStars(G, 1, sx + sz * 0.55, sy, sz)
      end
    end
    -- the list
    local items = out.items or {}
    r.rw = r.rw or { cursor = 1, top = 1 }
    local rw, cnt = r.rw, #items
    local W = Rd.cardWhere
    local m = tall and 12 * u or 16 * u
    local lx = tall and m or w * 0.53
    local lw = w - m - lx
    local nh = tall and 50 * u or 34 * u
    local ny = h - m - nh
    local ly = tall and h * 0.475 or m
    local rh, head = tall and 44 * u or 37 * u, 30 * u
    local rows = max(1, floor((ny - 10 * u - ly - head - 6 * u) / rh))
    if rw.cursor <= cnt then
      if rw.cursor < rw.top then rw.top = rw.cursor end
      if rw.cursor > rw.top + rows - 1 then rw.top = rw.cursor - rows + 1 end
    end
    local le = UI.outCubic((v - 0.12) / 0.3)
    local lh = head + rows * rh + 6 * u
    if tall then ly = ly + (1 - le) * 30 * u else lx = lx + (1 - le) * 30 * u end
    panel(G, lx, ly, lw, lh, 16 * u, a * le)
    words(G, T("Rewards"), lx + 15 * u, ly + 17 * u, 13 * u, true, 1, 0.72, 0.84, a * le)
    words(G, tostring(cnt), lx, ly + 17 * u, 12 * u, true, 0.8, 0.74, 0.86, a * le, "right", lw - 15 * u)
    for i = #W.rows, 1, -1 do W.rows[i] = nil end
    for j = 0, rows - 1 do
      local i = rw.top + j
      local it = items[i]
      if not it then break end
      local e = UI.outCubic((v - L.ITEM_AT - j * L.ITEM_EACH) / L.ITEM_S)
      local x, y = lx + 7 * u + (1 - e) * 26 * u, ly + head + j * rh
      local wd, cy = lw - 14 * u, y + rh / 2
      local al = a * e
      if al > 0 then
        local sel = rw.cursor == i
        if sel then panel(G, x, y + 2 * u, wd, rh - 4 * u, 11 * u, al, PINK, 0.62, 0.45)
        else G.setColor(1, 1, 1, 0.055 * al); G.rectangle("fill", x, y + 2 * u, wd, rh - 4 * u, 11 * u, 11 * u) end
        local is = 28 * u * (0.7 + 0.3 * UI.outBack(e))
        if it.money then
          G.setColor(0.6, 0.4, 0.06, al); G.circle("fill", x + 21 * u, cy, 11 * u, 24)
          G.setColor(1, 0.82, 0.25, al); G.circle("fill", x + 21 * u, cy, 9.4 * u, 24)
          G.setColor(1, 0.95, 0.65, al); G.circle("fill", x + 18 * u, cy - 3 * u, 2.6 * u, 12)
        else
          Rd.itemIcon(G, it.id, x + 21 * u - is / 2, cy - is / 2, is, nil, al)
        end
        local c = it.money and UI.num(it.n or 1) or xN(it.n or 1)
        local cw = UI.font(14 * u, true):getWidth(c)
        words(G, c, x + wd - cw - 12 * u, cy, 14 * u, true, 1, sel and 1 or 0.84, sel and 1 or 0.5, al)
        words(G, it.name or "?", x + 42 * u, cy, fitPx(it.name or "?", 14 * u, true, wd - cw - 64 * u), true, 1, 1, 1, al)
      end
      local hb = boxes[j + 1] or {}
      boxes[j + 1] = hb
      hb.x, hb.y, hb.w, hb.h, hb.i = lx, y, lw, rh, i
      W.rows[j + 1] = hb
    end
    if cnt > rows then
      local sx, sy2, sh = lx + lw - 5 * u, ly + head + 4 * u, rows * rh - 8 * u
      G.setColor(1, 1, 1, 0.12 * a); G.rectangle("fill", sx, sy2, 2.5 * u, sh, 1.2 * u, 1.2 * u)
      local tH = sh * rows / cnt
      G.setColor(1, 0.5, 0.7, 0.9 * a)
      G.rectangle("fill", sx, sy2 + (sh - tH) * (rw.top - 1) / (cnt - rows), 2.5 * u, tH, 1.2 * u, 1.2 * u)
    end
    local ne = UI.outCubic((v - L.ITEM_AT - min(cnt, rows) * L.ITEM_EACH) / 0.25)
    local on = rw.cursor > cnt
    panel(G, lx, ny, lw, nh, nh / 2, a * ne, PINK, on and 0.9 or 0.35, on and 0.6 or nil)
    words(G, T("Next"), lx, ny + nh / 2, 15 * u, true, 1, 1, 1, a * ne, "center", lw)
    rset(W.next, lx, ny, lw, nh)
    G.pop()
  end
  L.bar = bar
  D.L = L
  L.pad = D.makeTouchPad(mod, D)

  -- ------- made ahead (in the black before the raid), a step a call, true once done: the shaders and
  -- the fonts the raid's screens use at this window's size, the touch pad's pictures
  local FONTS = { { 8.5, true }, { 9, false }, { 9.5, false }, { 10, true }, { 11, true }, { 12, true }, { 12.5, true }, { 13, true },
    { 14, true }, { 14.5, true }, { 15, true }, { 16, true }, { 16, false } }
  local step, stepW, stepH = 1, nil, nil
  function L.warm(w, h)
    if stepW ~= w or stepH ~= h then step, stepW, stepH = 1, w, h end
    local uh = Rd.uiBox(w, h)
    local f = FONTS[step]
    if f then
      UI.font(f[1] * uh / 360, f[2])
    elseif tallOf(w, uh) then
      if L.pad.warm(step - #FONTS, w) then return true end
    else
      return true
    end
    step = step + 1
    return false
  end
  -- (the card's, laid out for the whole window)
  function L.warmCard(w, h)
    local tall = w / h < 1
    local u = tall and w / 360 or min(h / 360, w / 520)
    UI.font((tall and 24 or 23) * u, true)
    for px = 12, 15 do UI.font(px * u, true) end
  end
  return L
end
