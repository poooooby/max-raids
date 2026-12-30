-- The raid's battle log: every action, hit and effect of the raid so far, turn by turn, to read back
-- when a lot has gone on. A small round button at the screen's top right (its key START) opens it as a
-- drawer down the right side; the turn being played waits while it is open.
--
-- The simulation works a whole turn out at once; the log takes each event only as the raid plays it
-- (Lg.add from Rd.playEvents), so it never tells what has not been shown yet. HP is followed here from
-- the events' own numbers, as the battlers already hold the turn's end.
--
--   Lg = makeRaidLog(mod, { T, UI, icon = function(G, ic, x, y, s, t), typeRGB })
--   L = Lg.new() ; Lg.sync(L, battlers) ; Lg.turn(L, n, of) ; Lg.add(L, e, starts, endsAt, i)
--   Lg.toggle(L) ; Lg.update(L, dt) ; Lg.input(L, input) ; Lg.pointer(L, ev, shown) ; Lg.wheel(L, dy)
--   Lg.draw(G, w, h, uh, L, o)     uh the UI's height ; o = { shown (the button), dim, icons = function(b) -> icon, t }
--   L.rows[i] = { kind = "turn" | "head" | "use" | "line" | "hit" | "barrier", text, who, value, hp, tags }

return function(mod, deps)
  local Lg = {}
  local T, UI = deps.T, deps.UI
  local floor, max, min, abs, exp = math.floor, math.max, math.min, math.abs, math.exp

  -- sizes in the UI's height; the drawer's width in the window's
  Lg.LOOK = {
    BTN = 0.062, BTN_GAP = 0.022, W = 0.46, W_MIN = 0.72, GAP = 0.022, HEAD = 0.085, FOOT = 0.06,
    TEXT = 0.026, SMALL = 0.022, TURN = 0.024, IN_S = 0.2, HOLD_S = 0.3, HOLD_V = 1.1,
  }
  local TEAM, BOSS, NONE = { 0.45, 0.72, 1 }, { 1, 0.32, 0.5 }, { 0.7, 0.68, 0.8 }
  local HURT, HEAL = { 1, 0.5, 0.5 }, { 0.5, 0.95, 0.6 }
  local TAG = { super = { 0.55, 0.95, 0.6 }, weak = { 0.72, 0.72, 0.78 }, crit = { 1, 0.82, 0.35 } }

  -- ------- what is kept

  function Lg.new()
    return { rows = {}, hp = {}, top = {}, open = false, a = 0, y = 0, want = 0, n = 0 }
  end
  -- the battlers' HP before a turn is worked out: what the turn's events are told against
  function Lg.sync(L, list)
    for _, b in ipairs(list) do
      L.hp[b], L.top[b] = tonumber(b.mon.hp) or 0, tonumber(b.mon.maxHp) or 1
    end
  end
  local function put(L, row)
    L.rows[#L.rows + 1] = row
    L.last = row
    return row
  end
  function Lg.turn(L, n, of)
    put(L, { kind = "turn", text = T("Turn %d of %d", n, of) })
    L.group = nil
  end

  -- the row's HP column: what it lost or got back, and what it has left (the boss's as a share: its
  -- HP is never told in numbers)
  local function hpOf(L, row, e, b)
    local was, now = L.hp[b], e.hp
    local top = e.maxHp or L.top[b] or 1
    L.hp[b], L.top[b] = now, top
    -- (Dynamax scales the HP: no loss or gain of its own)
    local d = (was and not e.maxHp) and now - was or 0
    if d ~= 0 then row.value, row.gain = (d > 0 and "+" or "-") .. UI.num(abs(d)), d > 0 end
    if b.boss then
      local pc = now <= 0 and 0 or max(1, floor(now / max(1, top) * 100 + 0.5))
      row.hp = pc .. "%"
    else
      row.hp = UI.num(now) .. "/" .. UI.num(top)
    end
  end

  -- one event as it is played. starts[i] is whose action begins at the i-th event, endsAt where the
  -- turn's end begins (Sim:turn marks both on its list)
  function Lg.add(L, e, starts, endsAt, i)
    local who = starts and starts[i]
    if e.kind == "over" then
      if not (L.group and L.group.over) then L.group = put(L, { kind = "head", over = true, text = T("Result") }) end
    elseif endsAt and i >= endsAt and not (L.group and (L.group.ends or L.group.over)) then
      L.group = put(L, { kind = "head", ends = true, text = T("End of the turn") })
    elseif who then
      L.group = put(L, { kind = "head", who = who, text = who.name })
    end
    local b = e.target or e.who
    -- a hit's words go on the hit itself; those told after several blows keep a line of their own
    local last = L.last
    if (e.kind == "effect" or e.kind == "crit") and last and last.kind == "hit" and last.of == e.target
      and not last.again then
      local tag = e.kind == "crit" and "crit" or ((e.eff or 1) > 1 and "super") or ((e.eff or 1) < 1 and (e.eff or 0) > 0 and "weak")
      if tag then
        last.tags = last.tags or {}
        last.tags[#last.tags + 1] = { word = tag == "crit" and T("Critical hit") or tag == "super" and T("Super effective")
          or T("Not very effective"), rgb = TAG[tag] }
        L.dirty = true
        return
      end
    end
    if e.kind == "shield" and e.step == "hit" then
      put(L, { kind = "barrier", text = T("Barrier"), left = e.left or 0, max = e.max or 0 })
      return
    end
    local hurt = e.kind == "damage"
    -- (an event with neither words nor HP - a hidden mark - says nothing)
    if not e.text and not (e.hp and b) then return end
    local row = { kind = e.kind == "use" and "use" or hurt and "hit" or "line", text = e.text or (b and b.name) or "" }
    if e.kind == "use" and e.move then row.type, row.gmax = e.move.typeName, e.gmax or nil end
    if hurt then
      row.of = b
      -- (another blow of the same move on the same one)
      for k = #L.rows, 1, -1 do
        local p = L.rows[k]
        if p.kind == "hit" then row.again = p.of == b or nil break end
        if p.kind ~= "barrier" then break end
      end
    end
    if e.hp and b then
      hpOf(L, row, e, b)
      -- (nothing changed and nothing said: no row)
      if not e.text and not row.value then return end
    end
    put(L, row)
  end

  -- ------- the drawer: open and shut, its scroll

  local btn = { x = 0, y = 0, w = 0, h = 0 }      -- the button as last drawn
  local box = { x = 0, y = 0, w = 0, h = 0 }      -- the drawer
  local close = { x = 0, y = 0, w = 0, h = 0 }    -- its cross
  local view = { x = 0, y = 0, w = 0, h = 0, total = 0, unit = 1 }
  Lg.where = { button = btn, box = box, close = close, view = view }
  local function within(t, x, y, m)
    m = m or 0
    return t.w > 0 and x >= t.x - m and x <= t.x + t.w + m and y >= t.y - m and y <= t.y + t.h + m
  end
  local function clamp(L) L.want = max(0, min(max(0, view.total - view.h), L.want)) end

  function Lg.toggle(L, on)
    if on == nil then on = not L.open end
    if on and #L.rows == 0 then return false end
    L.open, L.drag, L.hold = on, nil, nil
    -- (opened on the latest)
    if on then L.toEnd = true end
    return true
  end

  function Lg.update(L, dt)
    local to = L.open and 1 or 0
    local step = dt / Lg.LOOK.IN_S
    L.a = L.a + max(-step, min(step, to - L.a))
    if L.open then
      local d = L.want - L.y
      L.y = abs(d) < 0.5 and L.want or L.y + d * (1 - exp(-18 * dt))
      if L.dir then
        L.hold = (L.hold or 0) + dt
        if L.hold > Lg.LOOK.HOLD_S then L.want = L.want + L.dir * view.h * Lg.LOOK.HOLD_V * dt; clamp(L) end
      end
    end
  end

  -- to the turn before or after the one at the top
  local function toTurn(L, d)
    local at, best = L.want, nil
    for _, row in ipairs(L.rows) do
      if row.kind == "turn" and row.y then
        if d < 0 and row.y < at - 2 then best = row.y
        elseif d > 0 and row.y > at + 2 then best = row.y break end
      end
    end
    L.want = best or (d < 0 and 0 or view.total)
    clamp(L)
  end

  -- the buttons while it is open: every one is the log's
  function Lg.input(L, input)
    if input:wasPressed("b") or input:wasPressed("start") then return Lg.toggle(L, false) end
    if input:wasPressed("left") then toTurn(L, -1) elseif input:wasPressed("right") then toTurn(L, 1) end
    local dir = (input:wasPressed("up") and -1) or (input:wasPressed("down") and 1) or nil
    if dir then
      L.dir, L.hold = dir, 0
      L.want = L.want + dir * view.unit * 3
      clamp(L)
    elseif L.dir and not (input.isDown and input:isDown(L.dir < 0 and "up" or "down")) then
      L.dir = nil
    end
  end

  function Lg.wheel(L, dy)
    if not L.open then return false end
    L.want = L.want - (tonumber(dy) or 0) * view.unit * 3
    clamp(L)
    return true
  end

  -- a tap or a drag, in the window's units: true when it was the log's. The button takes the whole of a
  -- press begun on it; open, a drag scrolls, the cross or a tap off the drawer shuts it
  function Lg.pointer(L, ev, shown)
    local x, y = tonumber(ev.x), tonumber(ev.y)
    if not (x and y) then return L.open end
    if not L.open then
      if not shown then L.onBtn = nil; return false end
      local on = within(btn, x, y, btn.w * 0.2)
      if ev.phase == "pressed" then L.onBtn = on or nil; return on end
      if not L.onBtn then return false end
      if ev.phase == "released" or ev.phase == "cancelled" then
        L.onBtn = nil
        if on and ev.phase == "released" then Lg.toggle(L, true) end
      end
      return true
    end
    if ev.phase == "pressed" then
      L.drag = { y = y, from = L.want, inside = within(box, x, y), moved = false }
    elseif ev.phase == "moved" and L.drag then
      if abs(y - L.drag.y) > view.unit * 0.4 then L.drag.moved = true end
      if L.drag.inside and L.drag.moved then
        L.want = L.drag.from - (y - L.drag.y)
        clamp(L)
        L.y = L.want
      end
    elseif ev.phase == "released" or ev.phase == "cancelled" then
      local d = L.drag
      L.drag = nil
      if d and not d.moved and ev.phase == "released" and (not d.inside or within(close, x, y, close.w * 0.25)) then
        Lg.toggle(L, false)
      end
    end
    return true
  end

  -- ------- the drawing

  -- every row's place for a drawer `w` wide: its words wrapped, its height (only when a row came or the
  -- size changed)
  local function layout(L, w, uh)
    if L.n == #L.rows and L.lw == w and L.lh == uh and not L.dirty then return end
    L.n, L.lw, L.lh, L.dirty = #L.rows, w, uh, nil
    local K = Lg.LOOK
    local fBold, fText, fSmall = UI.font(uh * K.TEXT, true), UI.font(uh * K.TEXT, false), UI.font(uh * K.SMALL, false)
    local unit = fText:getHeight()
    view.unit = unit
    local y = 0
    local indent = unit * 0.9
    for i, row in ipairs(L.rows) do
      local f = (row.kind == "use" or row.kind == "head") and fBold or fText
      row.px, row.bold = uh * K.TEXT, f == fBold
      row.x = (row.kind == "turn" and 0) or (row.kind == "head" and unit * 1.7) or indent
      local right = 0
      if row.value or row.hp then
        row.hpW = row.hp and fSmall:getWidth(row.hp) or 0
        row.valueW = row.value and fBold:getWidth(row.value) or 0
        right = max(row.hpW, unit * 3.2) + row.valueW + unit * 1.1
      elseif row.type then
        row.typeW = fSmall:getWidth(row.type) + unit * 0.7
        right = row.typeW + unit * 0.5
      elseif row.kind == "barrier" then
        right = unit * 3
      end
      local lines
      row.wide, lines = f:getWrap(row.text, max(unit * 4, w - row.x - right))
      row.words = table.concat(lines, "\n")
      local h = unit * max(1, #lines)
      row.tagLine = nil
      if row.tags then
        local tw = 0
        for _, t in ipairs(row.tags) do t.w = fSmall:getWidth(t.word) + unit * 0.6; tw = tw + t.w end
        -- (after the name where they fit, else on a line under it)
        if #lines > 1 or row.x + row.wide + unit * 0.6 + tw > w - right then
          row.tagLine = h
          h = h + unit * 0.95
        end
      end
      if row.kind == "turn" then
        y = y + (i > 1 and unit * 0.7 or 0)
        h = unit * 1.45
      elseif row.kind == "head" then
        y = y + unit * 0.45
        h = max(h, unit * 1.45)
      end
      row.y, row.h = y, h
      y = y + h + unit * 0.14
    end
    view.total = y + unit * 0.4
  end

  local function drawRow(G, L, row, x, y, w, uh, o, a)
    local unit = view.unit
    local K = Lg.LOOK
    local small = uh * K.SMALL
    if row.kind == "turn" then
      G.setColor(1, 1, 1, 0.1 * a)
      G.rectangle("fill", x, y, w, row.h, row.h * 0.3, row.h * 0.3)
      UI.plain(G, row.text, x + unit * 0.5, floor(y + (row.h - unit) / 2), row.px, true, 1, 1, 1, a)
      return
    end
    if row.kind == "head" then
      local c = row.who and (row.who.boss and BOSS or TEAM) or NONE
      G.setColor(c[1], c[2], c[3], 0.9 * a)
      G.rectangle("fill", x, y + row.h * 0.12, max(2, unit * 0.14), row.h * 0.76)
      local ic = row.who and o.icons and o.icons(row.who)
      local tx = x + unit * 0.4
      if ic and deps.icon then
        G.setColor(1, 1, 1, a)
        deps.icon(G, ic, x + unit * 0.2, y - unit * 0.12, unit * 1.6, 0)
        tx = x + unit * 1.95
      end
      UI.plain(G, row.words, tx, floor(y + (row.h - unit) / 2), row.px, true, c[1], c[2], c[3], a)
      return
    end
    local soft = row.kind == "use" and 1 or 0.86
    UI.plain(G, row.words, x + row.x, y, row.px, row.bold, soft, soft, soft, a)
    if row.kind == "barrier" then
      -- (the barrier's pills left)
      local pw, ph = unit * 0.5, unit * 0.32
      for k = 1, row.max do
        if k <= row.left then G.setColor(0.95, 0.2, 0.45, a) else G.setColor(0.45, 0.45, 0.5, a) end
        local px, py = x + row.x + row.wide + unit * 0.5 + (k - 1) * (pw + unit * 0.12), y + (unit - ph) / 2
        G.polygon("fill", px + ph * 0.35, py, px + pw, py, px + pw - ph * 0.35, py + ph, px, py + ph)
      end
    end
    if row.tags then
      local tx = row.tagLine and x + row.x or x + row.x + row.wide + unit * 0.6
      local ty = y + (row.tagLine or 0)
      for _, t in ipairs(row.tags) do
        UI.plain(G, t.word, tx, floor(ty + unit * 0.08), small, false, t.rgb[1], t.rgb[2], t.rgb[3], a)
        tx = tx + t.w
      end
    end
    local rx = x + w
    if row.hp then
      UI.plain(G, row.hp, rx - row.hpW, floor(y + unit * 0.08), small, false, 0.72, 0.7, 0.8, a)
    end
    if row.value then
      local c = row.gain and HEAL or HURT
      UI.plain(G, row.value, rx - max(row.hpW or 0, unit * 3.2) - unit * 0.5 - row.valueW, y, row.px, true, c[1], c[2], c[3], a)
    elseif row.type then
      local c = deps.typeRGB and deps.typeRGB[row.type] or NONE
      if row.gmax then
        G.setColor(1, 0.2, 0.4, a)
        G.rectangle("line", rx - row.typeW - 1.5, y + unit * 0.04, row.typeW + 3, unit * 0.92, unit * 0.46, unit * 0.46)
      end
      G.setColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, a)
      G.rectangle("fill", rx - row.typeW, y + unit * 0.08, row.typeW, unit * 0.84, unit * 0.42, unit * 0.42)
      UI.plain(G, row.type, rx - row.typeW + unit * 0.35, floor(y + unit * 0.1), small, false, 1, 1, 1, a)
    end
  end

  local HINTS = { { key = "DPAD", words = "" }, { key = "B", words = "" } }

  -- the button: a small glass disc with a list's three lines, its key under it while the commands are up
  local function drawButton(G, w, uh, L, o)
    local K = Lg.LOOK
    local s = floor(uh * K.BTN)
    btn.x, btn.y, btn.w, btn.h = floor(w - s - uh * K.BTN_GAP), floor(uh * K.BTN_GAP), s, s
    local a = (o.dim and 0.6 or 0.95) * (1 - L.a)
    if a <= 0 then return end
    local look = UI.look(0.08, 0.05, 0.2, (L.onBtn and 0.95 or 0.66) * a)
    look.rim, look.shadow, look.blur, look.drop = 0.4 * a, 0.3 * a, 6, 2
    UI.glass(G, btn.x, btn.y, s, s, s / 2, look)
    local lw, lh = s * 0.32, max(1.5, s * 0.055)
    local lx, cy = btn.x + s * 0.4, btn.y + s / 2
    G.setColor(1, 1, 1, a)
    for k = -1, 1 do
      local ly = cy + k * s * 0.15 - lh / 2
      G.rectangle("fill", lx, ly, k == 1 and lw * 0.65 or lw, lh, lh / 2, lh / 2)
      G.circle("fill", lx - s * 0.12, ly + lh / 2, lh * 0.75, 10)
    end
    if not o.dim then
      local kh = s * 0.5
      local kw = UI.font(kh * 0.56, true):getWidth("START") + kh * 0.62
      UI.keyCap(G, "START", btn.x - kw - s * 0.14, cy, kh, 0.85 * a)
    end
  end

  function Lg.draw(G, w, h, uh, L, o)
    btn.w = 0
    if #L.rows == 0 then return end
    if o.shown then drawButton(G, w, uh, L, o) end
    if L.a <= 0 then return end
    local K = Lg.LOOK
    local e = UI.outCubic(L.a)
    local gap = floor(uh * K.GAP)
    local tall = w < h * 1.1
    local bw = floor(tall and w - 2 * gap or min(w - 2 * gap, max(w * K.W, uh * K.W_MIN)))
    local bh = floor(h - 2 * gap)
    box.x, box.y, box.w, box.h = floor(w - gap - bw + (1 - e) * bw * 0.25), gap, bw, bh
    local look = UI.look(0.07, 0.045, 0.16, 0.93 * e)
    look.rim, look.shadow, look.blur, look.drop = 0.35 * e, 0.45 * e, 14, 4
    UI.glass(G, box.x, box.y, bw, bh, uh * 0.025, look)
    local pad = floor(uh * 0.026)
    local headH, footH = uh * K.HEAD, uh * K.FOOT
    local f = UI.font(uh * 0.036, true)
    UI.text(G, T("Battle Log"), box.x + pad, floor(box.y + (headH - f:getHeight()) / 2), uh * 0.036, true, 1, 1, 1, e)
    local cs = uh * 0.05
    close.x, close.y, close.w, close.h = box.x + bw - pad - cs, box.y + (headH - cs) / 2, cs, cs
    G.setColor(1, 1, 1, 0.12 * e)
    G.circle("fill", close.x + cs / 2, close.y + cs / 2, cs / 2, 32)
    G.setColor(1, 1, 1, 0.95 * e)
    G.setLineWidth(max(1.5, cs * 0.07))
    local q = cs * 0.17
    local cx, cy = close.x + cs / 2, close.y + cs / 2
    G.line(cx - q, cy - q, cx + q, cy + q)
    G.line(cx - q, cy + q, cx + q, cy - q)
    G.setLineWidth(1)
    -- the rows, clipped to the drawer's middle
    view.x, view.y, view.w, view.h = box.x + pad, floor(box.y + headH), bw - 2 * pad - uh * 0.014, floor(bh - headH - footH)
    layout(L, view.w, uh)
    if L.toEnd then
      L.toEnd = nil
      L.want = view.total
    end
    clamp(L)
    if L.a < 1 and L.open and not L.drag then L.y = L.want end
    G.setScissor(max(0, floor(box.x)), view.y, bw, view.h)
    for _, row in ipairs(L.rows) do
      local y = view.y + row.y - L.y
      if y > view.y + view.h then break end
      if y + row.h >= view.y then drawRow(G, L, row, view.x, floor(y + 0.5), view.w, uh, o, e) end
    end
    G.setScissor()
    -- the scroll's bar
    if view.total > view.h then
      local bx, th = box.x + bw - pad * 0.62, view.h * view.h / view.total
      G.setColor(1, 1, 1, 0.1 * e)
      G.rectangle("fill", bx, view.y, uh * 0.006, view.h, uh * 0.003, uh * 0.003)
      G.setColor(1, 1, 1, 0.55 * e)
      G.rectangle("fill", bx, view.y + (view.h - th) * (L.y / (view.total - view.h)), uh * 0.006, th, uh * 0.003, uh * 0.003)
    end
    HINTS[1].words, HINTS[2].words = T("Scroll / turn"), T("Close")
    UI.hints(G, HINTS, 2, box.x + bw - pad, box.y + bh - footH / 2, uh * 0.034, e, true)
  end

  return Lg
end
