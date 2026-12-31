-- Dynamax in HeartGold / SoulSilver's own battles: what src/dmax.lua is to the Gen 3 games, on the DS
-- battle engine (src/core/game4/battle). It has no registry for new moves, but its moves are plain
-- records on the Pokemon, so a Max Move is a record of ours made from the base move's: its key (the PP
-- are the base's), its number (its pictures and sounds), its class; its own name, power, one target,
-- not stopped by Protect. While Dynamax is picked, or on, the move list on the screen is those records.
--   the choice   the DYNAMAX button (src/gen4/dynamax_look.lua) or R in the move list: X.toggle
--   the start    Lifecycle.turnStarted: an action of ours before the first move, run by Battle._useMove
--   the foe      Battle._decide: a League trainer's last Pokemon, the turn it first uses a move
--   its length   Battle._endTurn: three turns, the G-Max fields' hurt before the count
--   its HP       grown on the field only: the party's record is written in the Pokemon's own numbers
--                (Roster.store), so a save, a switch or the battle's end never keeps the grown ones
-- Every engine function replaced here is put back at the session's end (H.atEnd).
-- Gen 4 has no terrain and no Fairy type: Max Overgrowth, Lightning and Mindstorm only strike.
return function(mod, H, deps)
  local D, R, Bt, Gmax = deps.data, deps.rules, deps.battle, deps.gmax
  local floor, max, min = math.floor, math.max, math.min
  local X = { turns = D.TURNS }
  local weak = { __mode = "k" }
  local states = setmetatable({}, weak)   -- [battle] = what the battle keeps
  local on = setmetatable({}, weak)       -- [Pokemon on the field] = its Dynamax
  local made = setmetatable({}, weak)     -- [Pokemon] = { [base move record] = its Max Move }
  X.on = on

  local function eng(name) return H.g4("battle." .. name) end
  -- (the words in this game's font, whose apostrophe is the curled one)
  local T = { game = function(...) return (deps.T.game(...):gsub("'", "\226\128\153")) end }
  local function patch(tbl, name, make)
    local orig = tbl[name]
    if type(orig) ~= "function" then error("no " .. name .. " to work through", 0) end
    local mine = make(orig)
    tbl[name] = mine
    H.atEnd(function() if tbl[name] == mine then tbl[name] = orig end end)
  end

  -- ------- who may

  function X.nameOf(b, mon)
    local side = b:side(mon)
    if side == 0 then return mon.name end
    if side == 1 then return T.game("The wild %s", mon.name) end
    return T.game("The foe's %s", mon.name)
  end

  local function factsOf(b)
    local Trainer = eng("Trainer")
    local tr = b.trainer or nil
    local league = false
    for _, t in ipairs({ tr or {}, b.trainerB or {}, tr and tr.partnerTrainer or {} }) do
      if t.class and (Trainer.league(t.class) or X.RIVALS[t.class]) then league = true end
    end
    return { wild = not tr, classes = { league and "LEADER" or "" }, kinds = {},
      flags = { link = b.link and true or nil, safari = (b.safari or b.contest) and true or nil,
        oldManTutorial = b.tutorialMode or nil, battleTower = b.frontier and true or nil },
      spot = deps.spot and deps.spot() or false }
  end
  -- (the trainer classes that are no League's and count as one: the rival, Red)
  X.RIVALS = { [23] = true, [109] = true }

  -- whether a battle offers Dynamax: to the player, to the foe
  local function offers(b)
    if not deps.awake() then return false, false end
    local facts, mode = factsOf(b), deps.mode()
    return R.battleAllows(mode, facts) or false, R.foeAllows(mode, facts) or false
  end
  function X.allowed(b)
    local s = states[b]
    if s then return s.allowed end
    return (offers(b))
  end
  function X.state(b)
    local s = states[b]
    if s then return s end
    local mine, foes = offers(b)
    s = { used = {}, picked = setmetatable({}, weak), fields = {}, coins = 0,
      allowed = mine, foe = foes }
    if s.foe then
      local party = b.trainer.party or {}
      local i = R.aceIndex(party, function(m) return type(m) == "table" and (m.hp or 0) > 0 and not m.egg end)
      s.ace = i and party[i] or nil
    end
    states[b] = s
    return s
  end

  -- ------- the Max Moves

  function X.gmaxOf(b, mon)
    if on[mon] then return on[mon].gmax end
    if not b:isAlly(mon) then return deps.formOf(mon.species) end
    local ok, can = pcall(deps.marks.canGigantamax, mon)
    return ok and can and deps.formOf(mon.species) or nil
  end

  local function effectFor(mx)
    if mx.guard then return nil end
    if mx.key and Gmax.MOVES[mx.key] and not mx.isMax then return Gmax.MOVES[mx.key].effect or {}, mx.key end
    return mx.gmaxEffect or {}, nil
  end

  -- the Max Move of one of its moves; nil for one with none (Struggle)
  function X.maxOf(b, mon, base)
    if not (base and base.key) or base.mrMax then return base and base.mrMax and base or nil end
    local list = made[mon]
    if not list then list = {}; made[mon] = list end
    if list[base] ~= nil then return list[base] or nil end
    local mv = Bt.move(base.id)
    local mx = mv and Bt.maxOf(mv, X.gmaxOf(b, mon))
    if not mx then list[base] = false return nil end
    local m = {}
    for k, v in pairs(base) do m[k] = v end
    m.mrMax, m.mrBase, m.name = mx, base, mx.name
    m.accuracy, m.chance, m.flags, m.contact, m.protectable, m.priority = 0, 0, 0, false, false, 0
    if mx.guard then
      -- (Protect's number: its pictures, its words with the name changed)
      m.id, m.effect, m.category, m.power, m.type, m.target, m.priority, m.mrGuard = 182, 111, 2, 0, 0, 16, 4, true
    else
      m.effect, m.power, m.target = 0, max(1, floor(mx.power or 100)), 0
      m.mrEffect, m.mrGmax = effectFor(mx)
      m.mrPierce = m.mrGmax and Gmax.MOVES[m.mrGmax].pierce or nil
    end
    list[base] = m
    return m
  end

  -- the move list on the screen: the Max Moves while Dynamax is picked or on
  function X.sync(b)
    if b.phase ~= "choose" or not b.ally or b.panel then return end
    local s = X.state(b)
    local want = on[b.ally] ~= nil or s.picked[b.ally] == true
    if want and b.moves ~= s.list then
      if not (b.moves[1] and b.moves[1].key) then return end
      local list = {}
      for i, m in ipairs(b.moves) do list[i] = X.maxOf(b, b.ally, m) or m end
      s.normal, s.list = b.moves, list
      b.moves = list
    elseif not want and s.list and b.moves == s.list then
      b.moves = s.normal
    end
  end

  -- whether the DYNAMAX button is there: the move list of one of the player's own that may grow
  -- (a battle's Pokemon is made anew each time it comes in: known by its number in the party)
  local function spent(b, mon)
    local side, slot = b:position(mon)
    if side ~= 1 then return R.spent(X.state(b).used, "foe") end
    return R.spent(X.state(b).used, slot, "party" .. tostring(select(2, b:partyOf(mon))))
  end
  -- whether one of the player's own on the field may grow, whatever else is picked for it
  function X.can(b, mon)
    if type(b) ~= "table" or type(mon) ~= "table" or not b.position then return false end
    local side, slot = b:position(mon)
    if side ~= 1 or b:trainerAt(1, slot) then return false end
    if not X.state(b).allowed or on[mon] or (mon.hp or 0) <= 0 or mon.volatile and mon.volatile.rolling then return false end
    if spent(b, mon) or deps.changed and deps.changed(b, mon) then return false end
    local ok, can = pcall(deps.marks.canDynamax, mon)
    return not ok or can ~= false
  end
  function X.offered(b)
    if not b or b.phase ~= "choose" or b.menu ~= "moves" or b.panel or not b.ally then return false end
    if not (b.moves[1] and b.moves[1].key) then return false end
    return X.can(b, b.ally)
  end
  function X.picked(b, mon) return X.state(b).picked[mon or b.ally] == true end
  function X.pick(b, mon, want)
    if want and not X.can(b, mon) then return false end
    X.state(b).picked[mon] = want and true or nil
    X.sync(b)
    return true
  end
  function X.toggle(b)
    if not X.offered(b) then return false end
    local s = X.state(b)
    s.picked[b.ally] = not s.picked[b.ally] or nil
    b.emptyPP, b.blockedNotice = nil, nil
    X.sync(b)
    if b.audio then b.audio:effect(1501) end
    return true
  end

  -- ------- growing and shrinking

  function X.grow(b, mon)
    local s = X.state(b)
    local side, slot = b:position(mon)
    local own = side == 1
    local level = D.FOE_LEVEL
    if own then
      local ok, n = pcall(deps.marks.level, mon)
      level = ok and tonumber(n) or 0
    end
    local mult = 1.5 + 0.05 * level
    local d = { base = mon.maxHp, mult = mult, left = X.turns, gmax = X.gmaxOf(b, mon), side = side }
    mon.hp, mon.maxHp = R.up(mon.hp, mon.maxHp, mult)
    d.max, d.hp = mon.maxHp, mon.hp
    on[mon] = d
    if own then R.spend(s.used, slot, "party" .. tostring(select(2, b:partyOf(mon)))) else R.spend(s.used, "foe") end
    s.picked[mon] = nil
    local v = mon.volatile
    v.encore, v.disabled, v.tormented, v.bound, v.flinch = nil, nil, nil, nil, nil
    if deps.look then deps.look.grown(b, mon, d) end
    return d
  end
  function X.shrink(mon, quiet)
    local d = on[mon]
    if not d then return end
    on[mon], made[mon] = nil, nil
    mon.hp = R.down(mon.hp, mon.maxHp, d.base)
    mon.maxHp = d.base
    if deps.look then deps.look.shrunk(mon, d, quiet) end
  end
  -- (a level gained copies the record's numbers onto the one on the field: grown again from the new ones)
  function X.keep(mon)
    local d = on[mon]
    if not d then return end
    if mon.maxHp ~= d.max then
      local grown = floor(mon.maxHp * d.mult)
      d.base, mon.maxHp = mon.maxHp, grown
      mon.hp = d.hp > 0 and max(1, min(grown, d.hp + grown - d.max)) or 0
      d.max = grown
    end
    d.hp = mon.hp
  end
  function X.keepAll(b) for _, place in ipairs(b:places()) do X.keep(place.mon) end end

  -- ------- what the Max Moves do besides their damage

  local STAT = { attack = "attack", defense = "defense", speed = "speed", spAtk = "specialAttack",
    spDef = "specialDefense", evasion = "evasion", accuracy = "accuracy" }
  local ORDER = { "attack", "defense", "spAtk", "spDef", "speed", "evasion", "accuracy" }
  local SICK = { PAR = "paralyze", SLP = "sleep", PSN = "poison", BRN = "burn", FRZ = "freeze" }
  local WEATHER = { SUN = 137, RAIN = 136, SAND = 115, HAIL = 164 }
  local TYPE = { FIRE = 10, WATER = 11, GRASS = 12, ROCK = 5 }

  -- (one of the game's own status moves' effects, by its number, on someone else; "it failed" is not said)
  local function engine(a, number, target)
    local entry = eng("Effects").of({ effect = number })
    if not (entry and entry.status) then return end
    local as = target == a.target and a or setmetatable({ target = target }, { __index = a })
    local words, id, mon, value = entry.status(as)
    if id ~= 796 and words then a.say(words, id, mon, value) end
  end
  local function tell(a, text) if text then a.say(text, { text = text }) end end

  local function apply(a)
    local b, user, m = a.battle, a.user, a.move
    local fx, gid = m.mrEffect or {}, m.mrGmax
    if not b then return end
    local target = a.target
    if target.volatile.protected and not m.mrPierce then
      tell(a, T.game("%s couldn't fully protect\nitself and got hurt!", X.nameOf(b, target)))
    end
    local foes, friends = {}, {}
    for _, p in ipairs(b:opponents(user)) do if p.mon.hp > 0 then foes[#foes + 1] = p.mon end end
    for _, p in ipairs(b:living(b:isAlly(user) and 1 or 2)) do if p.mon.hp > 0 then friends[#friends + 1] = p.mon end end
    local struck = target.hp > 0 and target or nil
    local Change, Ailments = eng("Change"), eng("Ailments")
    local function stages(list, by)
      for _, mon in ipairs(list) do
        for _, stat in ipairs(ORDER) do
          local n = by[stat]
          if n then
            local line, moved = Change(a, mon, STAT[stat], n)
            if moved then a.say(line[1], line[2], line[3], line[4]) end
          end
        end
      end
    end
    local kind = fx.kind
    if kind == "weather" then engine(a, WEATHER[fx.weather], target)
    elseif kind == "boost" then stages(friends, fx.self or {})
    elseif kind == "stages" then stages((fx.scope == "foes" or not gid) and foes or { struck }, fx.foe or {})
    elseif kind == "field" then
      local side = b:isAlly(user) and 2 or 1
      local s = X.state(b)
      if not s.fields[side] then
        local g = Gmax.MOVES[gid]
        s.fields[side] = { type = g.type, turns = fx.turns or 4, frac = fx.frac or 6, spare = TYPE[fx.spare] }
        local name = X.nameOf(b, struck or target)
        tell(a, g.type == "FIRE" and T.game("%s was surrounded by fire!", name)
          or g.type == "WATER" and T.game("%s got caught in a vortex of water!", name)
          or g.type == "GRASS" and T.game("%s got trapped with vines!", name)
          or T.game("%s was surrounded by rocks!", name))
      end
    elseif kind == "trap" then
      if struck and not struck.volatile.wrap then
        -- (Fire Spin's and Sand Tomb's, as the game's own binding moves)
        struck.volatile.wrap, struck.volatile.wrapMove, struck.volatile.wrapper = (fx.turns or 4) + 1,
          gid == "CENTIFERNO" and 83 or 328, user
        tell(a, T.game("%s became trapped!", X.nameOf(b, struck)))
      end
    elseif kind == "status" then
      for _, mon in ipairs(fx.scope == "foes" and foes or { struck }) do
        local as = mon == a.target and a or setmetatable({ target = mon }, { __index = a })
        a.say(Ailments.give(as, SICK[fx.list[a.random(#fx.list)]]))
      end
    elseif kind == "drowsy" then
      if struck and a.random(100) <= (fx.chance or 50) then engine(a, 187, struck) end
    elseif kind == "pp" then
      local v = struck and struck.volatile
      if v and v.lastMove and (struck.pp[v.lastMove] or 0) > 0 then
        struck.pp[v.lastMove] = max(0, struck.pp[v.lastMove] - (fx.n or 2))
        tell(a, T.game("%s's PP was\nreduced!", X.nameOf(b, struck)))
      end
    elseif kind == "gravity" then engine(a, 215, target)
    elseif kind == "veil" then
      -- (Aurora Veil: both of the game's screens, which it counts and ends itself)
      local st = b:sideOf(user).state
      if (st.reflect or 0) <= 0 and (st.lightScreen or 0) <= 0 then
        st.reflect, st.lightScreen = fx.turns or 5, fx.turns or 5
        if b:isAlly(user) then tell(a, T.game("Aurora Veil made your team\nstronger against attacks!")) end
      end
    elseif kind == "heal" then
      for _, mon in ipairs(friends) do
        if mon.hp < mon.maxHp then
          mon.hp = min(mon.maxHp, mon.hp + max(1, floor(mon.maxHp / (fx.frac or 6))))
          tell(a, T.game("%s's HP\nwas restored!", X.nameOf(b, mon)))
        end
      end
    elseif kind == "cure" then
      for _, mon in ipairs(friends) do
        if Ailments.shown(mon) then
          Ailments.cure(mon)
          tell(a, T.game("%s's status returned\nto normal!", X.nameOf(b, mon)))
        end
      end
    elseif kind == "crit" then
      local any = false
      for _, mon in ipairs(friends) do if not mon.volatile.focus then mon.volatile.focus, any = true, true end end
      if any and b:isAlly(user) then tell(a, T.game("Your team is getting\npumped!")) end
    elseif kind == "defog" then
      local any = false
      for i, side in ipairs(b.sides) do
        local st = side.state
        for _, k in ipairs({ "reflect", "lightScreen", "mist", "safeguard", "toxicSpikes", "stealthRock", "spikes" }) do
          local barrier = k == "reflect" or k == "lightScreen" or k == "mist" or k == "safeguard"
          if (tonumber(st[k]) or 0) > 0 and (not barrier or side ~= b:sideOf(user)) then
            st[k] = k == "spikes" and 0 or nil
            any = true
          end
        end
      end
      if any then tell(a, T.game("The opposing side's barriers\nwere blown away!")) end
    elseif kind == "coins" then
      local s = X.state(b)
      s.coins = min(3, s.coins + 1)
      a.opts.payDay = (a.opts.payDay or 0) + user.level * 100 * s.coins
      tell(a, T.game("Coins were scattered\neverywhere!"))
    end
    if gid == "STONESURGE" or gid == "STEELSURGE" then
      -- (no steel to lay in this game: Stealth Rock for both)
      engine(a, 266, target)
    elseif gid == "TERROR" then
      for _, mon in ipairs(foes) do engine(a, 106, mon) end
    elseif gid == "REPLENISH" and a.random(2) == 1 then
      engine(a, 184, target)
    end
    if fx.confuse then
      for _, mon in ipairs(foes) do
        local words, id, who = Ailments.confuse(a, mon)
        if id == 156 then a.say(words, id, who) end
      end
    end
    if fx.attract then for _, mon in ipairs(foes) do engine(a, 120, mon) end end
    if fx.torment then for _, mon in ipairs(foes) do if not on[mon] then engine(a, 165, mon) end end end
  end

  -- ------- in the battle engine

  -- effects that fail on a Dynamaxed Pokemon: Roar, one-hit knock-outs, Disable, Encore, Torment,
  -- Skill Swap, Low Kick / Grass Knot
  local FAILS = { [28] = true, [38] = true, [86] = true, [90] = true, [165] = true, [191] = true, [196] = true }
  local CHOICE = { [55] = true, [115] = true, [125] = true }

  -- the action that Dynamaxes: a move of nothing, before every other
  local function startAction(user)
    return { user = user, move = { id = 0, name = "", power = 0, type = 0, category = 2, target = 16, priority = 0,
      accuracy = 0, effect = 0, flags = 0, chance = 0 }, mrDynamax = true, priority = 100,
      skipStatus = true, skipDisobey = true, hurried = true, alreadySpent = true }
  end

  -- the turn's end, a step at a time: the G-Max fields' hurt, then the count of each Dynamax
  local function endSteps(b, s)
    local steps = {}
    for side = 1, 2 do
      local f = s.fields[side]
      if f then
        for _, place in ipairs(b:living(side)) do
          local mon = place.mon
          steps[#steps + 1] = function()
            local Types, Animation = eng("Types"), eng("Animation")
            if mon.hp <= 0 or not b:position(mon) or (f.spare and Types.is(mon, f.spare)) then return false end
            local old = mon.hp
            mon.hp = max(0, old - max(1, floor(mon.maxHp / f.frac)))
            if mon.hp == 0 then H.g4("Lifecycle").fainted(b, mon) end
            b:_save()
            local name = X.nameOf(b, mon)
            b:_display(f.type == "FIRE" and T.game("%s is burning up within G-Max Wildfire's flames!", name)
              or f.type == "WATER" and T.game("%s is hurt by G-Max Cannonade's vortex!", name)
              or f.type == "GRASS" and T.game("%s is hurt by G-Max Vine Lash's ferocious beating!", name)
              or T.game("%s is hurt by the rocks thrown out by G-Max Volcalith!", name),
              function() b:_advance() end)
            Animation.action(b, mon, nil, nil, false, old, nil)
            return true
          end
        end
        steps[#steps + 1] = function()
          f.turns = f.turns - 1
          if f.turns <= 0 then s.fields[side] = nil end
          return false
        end
      end
    end
    for _, place in ipairs(b:places()) do
      local mon = place.mon
      steps[#steps + 1] = function()
        local d = on[mon]
        if not d or mon.hp <= 0 then return false end
        d.left = d.left - 1
        if d.left > 0 then return false end
        X.shrink(mon)
        b:_save()
        b:_display(T.game("%s's Dynamax\nended!", X.nameOf(b, mon)), function() b:_advance() end)
        return true
      end
    end
    return steps
  end

  function X.install()
    local Battle, Lifecycle = H.engine("src.core.game4.battle.Battle"), H.g4("Lifecycle")
    local Roster, Rules, Effects, Holding = eng("Roster"), eng("Rules"), eng("Effects"), eng("Holding")
    local DSHooks, Widgets = H.engine("src.mods.DSHooks"), eng("Widgets")
    if X.installed or not (Battle and Lifecycle and Roster and Rules and Effects and Holding and DSHooks and Widgets) then
      return X.installed == true
    end
    X.installed = true

    patch(Battle, "_choose", function(orig) return function(self, ...)
      local r = orig(self, ...)
      if self.ally then X.state(self).picked[self.ally] = nil end
      X.sync(self)
      return r
    end end)
    -- (backed out of the move list: Dynamax picked no more)
    local function backed(self)
      if self.phase == "choose" and self.menu ~= "moves" and self.menu ~= "target" and self.ally and not self.panel then
        local s = X.state(self)
        if s.picked[self.ally] then s.picked[self.ally] = nil; X.sync(self) end
      end
    end
    patch(Battle, "keypressed", function(orig) return function(self, ...)
      local r = orig(self, ...)
      backed(self)
      return r
    end end)
    patch(Battle, "mousepressed", function(orig) return function(self, x, y, button)
      if deps.look and button == 1 and not self.anim and deps.look.hit(self, x / 2, y / 2) then
        self.touch = true
        X.toggle(self)
        return
      end
      local r = orig(self, x, y, button)
      backed(self)
      return r
    end end)

    -- a trainer's last Pokemon grows the turn it first uses a move; from then on its moves are Max Moves
    patch(Battle, "_decide", function(orig) return function(self, mon, ...)
      local action = orig(self, mon, ...)
      if action.kind or not action.move or mon.volatile.rolling or self:position(mon) ~= 2 then return action end
      local s = X.state(self)
      if on[mon] or (s.foe and mon == s.ace and not R.spent(s.used, "foe") and deps.formOk(mon.species)) then
        local mx = X.maxOf(self, mon, action.move)
        if mx then
          action.move = mx
          if mx.target == 0 and action.target and self:position(action.target) ~= 1 then action.target = nil end
        end
      end
      return action
    end end)

    patch(Lifecycle, "turnStarted", function(orig) return function(b, ...)
      local r = orig(b, ...)
      local grows, at = {}, nil
      for i, action in ipairs(b.actions or {}) do
        if action.move and not action.mrDynamax then
          at = at or i
          if action.move.mrMax and not on[action.user] then grows[#grows + 1] = action.user end
        end
      end
      for i = #grows, 1, -1 do table.insert(b.actions, at, startAction(grows[i])) end
      return r
    end end)

    patch(Battle, "_useMove", function(orig) return function(self, action)
      local user, move = action.user, action.move
      if action.mrDynamax then
        if on[user] or spent(self, user) then return self:_advance() end
        local name = X.nameOf(self, user)
        return deps.look.begin(self, user, function() X.grow(self, user); self:_save() end,
          T.game("%s is Dynamaxing!", name))
      end
      if move.mrMax then
        action.moveSlot = nil
        if on[user] and deps.look then deps.look.strike(user) end
      end
      return orig(self, action)
    end end)

    -- (the cartridge's "X used Y!" goes by the move's number: the Max Move's name in its place)
    patch(Battle, "_attack", function(orig) return function(self, user, target, move, action)
      local text, detail = orig(self, user, target, move, action)
      if move.mrMax and type(text) == "string" then
        local base = Rules.message(self.cart, 750, move.id)
        local i, j = nil, nil
        if base and base ~= "" then i, j = text:find(base, 1, true) end
        if i then text = text:sub(1, i - 1) .. move.name .. text:sub(j + 1) end
      end
      return text, detail
    end end)
    patch(Widgets, "move", function(orig) return function(self, move)
      if move.mrMax then return move.name end
      return orig(self, move)
    end end)

    local ofMax, ofFail = setmetatable({}, weak), {}
    patch(Effects, "of", function(orig) return function(move)
      if move and move.mrMax then
        local entry = ofMax[move]
        if not entry then
          if move.mrGuard then
            local guard = orig({ effect = 111 })
            entry = setmetatable({ status = function(a)
              local w, id, mon, value = guard.status(a)
              if a.user.volatile.protected and a.battle then a.user.volatile.mrGuard = a.battle.turns end
              return w, id, mon, value
            end }, { __index = guard })
          else
            entry = { own = apply, before = function(a)
              local v = a.target.volatile
              if v.protected and a.battle and v.mrGuard == a.battle.turns and not move.mrPierce then
                a.failed = true
                return a.target.name .. " protected itself!", 15, a.target
              end
            end }
          end
          ofMax[move] = entry
        end
        return entry
      end
      local entry = orig(move)
      if not (move and FAILS[move.effect]) then return entry end
      local own = entry or ofFail
      local e = ofFail[own]
      if not e then
        e = setmetatable({ fails = function(a)
          if on[a.target] then return true end
          return own.fails and own.fails(a)
        end }, { __index = entry })
        ofFail[own] = e
      end
      return e
    end end)

    -- a quarter through Protect
    patch(DSHooks, "damage", function(orig) return function(b, user, target, move, roll)
      if not (move.mrMax and target.volatile and target.volatile.protected and not move.mrPierce) then
        return orig(b, user, target, move, roll)
      end
      local amount, critical, factor = orig(b, user, target, move, roll)
      return amount > 0 and max(1, floor(amount / 4)) or 0, critical, factor
    end end)

    patch(Rules, "statusCheck", function(orig) return function(user, ...)
      if on[user] then user.volatile.flinch = nil end
      return orig(user, ...)
    end end)
    patch(Battle, "_avenge", function(orig) return function(self, user, target, move)
      if on[user] then target.volatile.bond = nil end
      return orig(self, user, target, move)
    end end)

    -- the Choice items: nothing for a Dynamaxed Pokemon, nor while it is about to be one
    local function free(mon)
      if on[mon] then return true end
      for _, s in pairs(states) do if s.picked[mon] then return true end end
      return false
    end
    patch(Holding, "held", function(orig) return function(mon)
      local held = orig(mon)
      if held and CHOICE[held.effect] and on[mon] then return nil end
      return held
    end end)
    patch(Holding, "has", function(orig) return function(mon, effect)
      if CHOICE[effect] and on[mon] then return nil end
      return orig(mon, effect)
    end end)
    patch(Holding, "locked", function(orig) return function(mon)
      if free(mon) then return nil end
      return orig(mon)
    end end)

    -- the party's record: always the Pokemon's own numbers
    patch(Roster, "store", function(orig) return function(record, mon)
      local d = on[mon]
      if not d then return orig(record, mon) end
      X.keep(mon)
      local hp, most = mon.hp, mon.maxHp
      mon.hp, mon.maxHp = R.down(hp, most, d.base), d.base
      local ok, err = pcall(orig, record, mon)
      mon.hp, mon.maxHp = hp, most
      if not ok then error(err, 0) end
    end end)
    -- (an item on it heals the grown one: the record lent its numbers for the while)
    for _, name in ipairs({ "_tellItem", "_ownItem" }) do
      patch(Battle, name, function(orig) return function(self, id, second, ...)
        local lent = {}
        for _, place in ipairs(self:places(1)) do
          local record = on[place.mon] and self:recordAt(1, place.slot)
          if record then
            record.hp, record.maxHp = place.mon.hp, place.mon.maxHp
            lent[record] = place.mon
          end
        end
        local r = orig(self, id, second, ...)
        for record, mon in pairs(lent) do
          if on[mon] then on[mon].hp = mon.hp end
          Roster.store(record, mon)
        end
        return r
      end end)
    end

    -- leaving the field, or fallen: its own size again
    patch(Battle, "_leave", function(orig) return function(self, mon, ...)
      X.shrink(mon, true)
      return orig(self, mon, ...)
    end end)
    patch(Battle, "_forget", function(orig) return function(self, mon, ...)
      if mon then X.shrink(mon, true) end
      return orig(self, mon, ...)
    end end)

    patch(Battle, "_endTurn", function(orig) return function(self, ...)
      local s = states[self]
      if s and s.closed ~= self.turns then
        s.closed = self.turns
        s.steps = endSteps(self, s)
      end
      while s and s.steps and s.steps[1] do
        if table.remove(s.steps, 1)() then return end
      end
      return orig(self, ...)
    end end)
    patch(Battle, "_finish", function(orig) return function(self, ...)
      local r = orig(self, ...)
      for _, place in ipairs(self:places()) do X.shrink(place.mon) end
      return r
    end end)

    if deps.look then deps.look.install(patch, Battle) end
    H.dynamaxOnly(Battle, X.allowed)
    return true
  end

  return X
end
