-- Dynamax in Black and White's own battles: what src/gen4/dynamax.lua is on HeartGold, on Unova's
-- engine (src/core/game5/battle). A battle there is one script that stops at each message and choice, so
-- ours is said and shown from inside it:
--   the choice   the DYNAMAX button (src/gen5/dynamax_look.lua) or R in the move list: X.toggle
--   the start    BattleEvents.turnStarted: both sides have chosen, no one has moved yet
--   a Max Move   Rules.prepare hands the engine a move of ours made from the one chosen (its number, for
--                its pictures; its class; its own name, power and target), the base move's PP spent
--   its effect   Rules.afterHit ; the G-Max fields' hurt Rules.fieldResidual ; the count of three turns
--                BattleEvents.turnEnded
-- The Pokemon on the field are the party's own records: a giant's HP are set back as it leaves, falls or
-- the battle ends, and the game does not save in a battle.
-- Gen 5 has no terrain and no Fairy type: Max Overgrowth, Lightning and Mindstorm only strike.
-- Every engine function replaced here is put back at the session's end (H.atEnd).
return function(mod, H, deps)
  local D, R, Bt, Gmax = deps.data, deps.rules, deps.battle, deps.gmax
  local floor, max, min = math.floor, math.max, math.min
  local X = { turns = D.TURNS }
  local weak = { __mode = "k" }
  local states = setmetatable({}, weak)   -- [battle] = what this fight keeps
  local on = setmetatable({}, weak)       -- [Pokemon] = its Dynamax
  local made = setmetatable({}, weak)     -- [Pokemon] = { [move number] = its Max Move }
  X.on = on

  local function eng(name) return H.g5("battle." .. name) end
  local T = { game = function(...) return (deps.T.game(...):gsub("'", "\226\128\153")) end }
  local function patch(tbl, name, make)
    local orig = tbl[name]
    if type(orig) ~= "function" then error("no " .. name .. " to work through", 0) end
    local mine = make(orig)
    tbl[name] = mine
    H.atEnd(function() if tbl[name] == mine then tbl[name] = orig end end)
  end
  -- (a record as the marks and the species' facts ask for one)
  local shapes = setmetatable({}, weak)
  local function shape(mon)
    local s = shapes[mon]
    if not s then s = {}; shapes[mon] = s end
    s.species, s.personality, s.otId = mon.id, mon.pid or 0, mon.otId
    return s
  end

  -- ------- who may

  local function own(b, mon) return b.used[mon] == true end
  function X.nameOf(b, mon)
    local name = b:label(mon)
    if own(b, mon) then return name end
    if not b.trainer then return T.game("The wild %s", name) end
    return T.game("The foe's %s", name)
  end

  -- the League (Leaders, the Elite Four, the Champion, Cynthia) and who count as one: Cheren, Bianca, N,
  -- Ghetsis
  X.LEAGUE = { [10] = true, [11] = true, [12] = true, [19] = true, [20] = true, [21] = true, [22] = true, [23] = true,
    [54] = true, [55] = true, [56] = true, [78] = true, [79] = true, [80] = true, [81] = true, [89] = true, [100] = true,
    [37] = true, [38] = true, [40] = true, [47] = true, [82] = true, [101] = true }

  -- whether a battle offers Dynamax: to the player, to the foe
  local function offers(b)
    if not deps.awake() then return false, false end
    local league = false
    for _, t in ipairs({ b.opponent or {}, b.partner or {} }) do if X.LEAGUE[t.class or -1] then league = true end end
    local facts = { wild = b.kind == "wild", classes = { league and "LEADER" or "" }, kinds = {},
      flags = { link = (b.duel or b.tape) and true or nil, oldManTutorial = b.kind == "tutorial" or nil,
        battleTower = b.facility and true or nil }, spot = deps.spot and deps.spot() or false }
    local mode = deps.mode()
    return R.battleAllows(mode, facts) or false, R.foeAllows(mode, facts) or false
  end
  function X.allowed(b)
    local s = states[b]
    if s and s.script == b.fightId then return s.allowed end
    return (offers(b))
  end
  function X.state(b)
    local s = states[b]
    if s and s.script == b.fightId then return s end
    local mine, foes = offers(b)
    s = { script = b.fightId, used = {}, picked = setmetatable({}, weak), fields = {}, coins = 0,
      allowed = mine, foe = foes }
    if s.foe then
      local party = b.foes or {}
      local i = R.aceIndex(party, function(m) return type(m) == "table" and (m.hp or 0) > 0 and not m.egg end)
      s.ace = i and party[i] or nil
    end
    states[b] = s
    return s
  end
  local function sideOf(b, mon) return own(b, mon) and 1 or 2 end
  -- the player's places are the field's lanes in a double or triple battle, one otherwise (a rotation
  -- battle has one fighting at a time); the foe's side is one
  local function placeOf(b, mon)
    if not own(b, mon) then return "foe" end
    return (b.format == 1 or b.format == 2) and b.lanes and b.lanes[mon] or 1
  end
  local function spent(b, mon)
    return R.spent(X.state(b).used, placeOf(b, mon), own(b, mon) and mon or nil)
  end
  -- a League trainer's last Pokemon, the turn it first uses a move
  local function aceGrows(b, mon)
    local s = X.state(b)
    return s.foe and mon == s.ace and not own(b, mon) and not spent(b, mon) and not on[mon] and deps.formOk(mon.id) or false
  end
  -- whether its moves are Max Moves this turn
  function X.going(b, mon)
    if not mon or not b.used then return false end
    return on[mon] ~= nil or X.state(b).picked[mon] == true or aceGrows(b, mon)
  end

  -- ------- the Max Moves

  function X.gmaxOf(b, mon)
    if on[mon] then return on[mon].gmax end
    if not own(b, mon) then return deps.formOf(mon.id) end
    local ok, can = pcall(deps.marks.canGigantamax, shape(mon))
    return ok and can and deps.formOf(mon.id) or nil
  end
  function X.maxOf(b, mon, id)
    local list = made[mon]
    if not list then list = {}; made[mon] = list end
    if list[id] ~= nil then return list[id] or nil end
    local mv = Bt.move(id)
    local mx = mv and Bt.maxOf(mv, X.gmaxOf(b, mon))
    if not mx then list[id] = false return nil end
    local base = b.data:move(id)
    local m = {}
    for k, v in pairs(base) do m[k] = v end
    m.mrMax, m.mrBase, m.name = mx, base, mx.name
    m.accuracy, m.chance, m.priority, m.flinch, m.ailment, m.heal, m.drain, m.hits = 0, 0, 0, 0, 0, 0, 0, 0
    m.changes, m.distant = {}, true
    if mx.guard then
      -- (Protect's number: its pictures)
      m.id, m.effect, m.category, m.power, m.kind, m.target, m.priority, m.mrGuard = 182, 111, 0, 0, 0, 7, 4, true
    else
      m.effect, m.power, m.target, m.kind = 0, max(1, floor(mx.power or 100)), 3, H.kindOf(mx.type) or base.kind
      -- (Fairy, and a move of no type: neither is one of this game's)
      if m.kind > 16 then m.kind = base.kind end
      if mx.key and Gmax.MOVES[mx.key] and not mx.isMax then
        m.mrGmax, m.mrEffect = mx.key, Gmax.MOVES[mx.key].effect or {}
        m.mrPierce = Gmax.MOVES[mx.key].pierce or nil
      else m.mrEffect = mx.gmaxEffect or {} end
    end
    list[id] = m
    return m
  end

  -- whether one of the player's own on the field may grow, whatever else is picked for it
  function X.can(b, mon)
    if type(b) ~= "table" or type(mon) ~= "table" or not b.used or not own(b, mon) then return false end
    if b.allyTrainer and b.lanes and b.lanes[mon] == 2 then return false end
    if not X.state(b).allowed or on[mon] or (mon.hp or 0) <= 0 or b.tape and b.tape.playing then return false end
    if spent(b, mon) or deps.changed and deps.changed(b, mon) then return false end
    local ok, can = pcall(deps.marks.canDynamax, shape(mon))
    return not ok or can ~= false
  end
  function X.offered(b)
    if not b or b.mode ~= "moves" or not b.hero or not b.used then return false end
    return X.can(b, b.hero)
  end
  function X.picked(b, mon) return X.state(b).picked[mon or b.hero] == true end
  function X.pick(b, mon, want)
    if want and not X.can(b, mon) then return false end
    X.state(b).picked[mon] = want and true or nil
    made[mon] = nil
    return true
  end
  function X.toggle(b)
    if not X.offered(b) then return false end
    local s = X.state(b)
    s.picked[b.hero] = not s.picked[b.hero] or nil
    made[b.hero] = nil
    if b.audio then b.audio:effect(1352) end
    return true
  end

  -- ------- growing and shrinking

  function X.grow(b, mon)
    local s, side = X.state(b), sideOf(b, mon)
    local level = D.FOE_LEVEL
    if side == 1 then
      local ok, n = pcall(deps.marks.level, shape(mon))
      level = ok and tonumber(n) or 0
    end
    local mult = 1.5 + 0.05 * level
    local d = { base = mon.maxHp, mult = mult, left = X.turns, gmax = X.gmaxOf(b, mon), side = side }
    mon.hp, mon.maxHp = R.up(mon.hp, mon.maxHp, mult)
    d.max, d.hp = mon.maxHp, mon.hp
    on[mon], s.picked[mon], made[mon] = d, nil, nil
    R.spend(s.used, placeOf(b, mon), side == 1 and mon or nil)
    local v = b.stages[mon] or {}
    for _, key in ipairs({ "encore", "encored", "disable", "disabled", "torment", "boundBy", "bind", "charge", "recharge" }) do v[key] = nil end
    if deps.look then deps.look.grown(b, mon, d) end
    return d
  end
  function X.shrink(mon, quiet)
    local d = on[mon]
    if not d then return end
    X.keep(mon)
    on[mon], made[mon] = nil, nil
    mon.hp = R.down(mon.hp, mon.maxHp, d.base)
    mon.maxHp = d.base
    if deps.look then deps.look.shrunk(mon, d, quiet) end
  end
  -- (a level gained writes the Pokemon's own numbers: grown again from the new ones)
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
  function X.keepAll() for mon in pairs(on) do X.keep(mon) end end
  local function tidy(b)
    if b.mode ~= "done" then return end
    for mon in pairs(on) do X.shrink(mon, false) end
  end

  -- ------- what the Max Moves do besides their damage

  local STAT = { attack = 1, defense = 2, spAtk = 3, spDef = 4, speed = 5, accuracy = 6, evasion = 7 }
  local ORDER = { "attack", "defense", "spAtk", "spDef", "speed", "evasion", "accuracy" }
  local SICK = { PAR = 1, SLP = 2, FRZ = 3, BRN = 4, PSN = 5 }
  local WEATHER = { SUN = { 137, "sun" }, RAIN = { 136, "rain" }, SAND = { 115, "sand" }, HAIL = { 164, "hail" } }
  local KIND = { FIRE = 9, WATER = 10, GRASS = 11, ROCK = 5 }
  local function apply(b, user, target, m)
    local fx, gid = m.mrEffect or {}, m.mrGmax
    local Rules, s = eng("Rules"), X.state(b)
    local dice = eng("Random").dice
    local function tell(text) if text then b:say(text) end end
    -- (one of the game's own status moves' effects on someone else; a failure is not said)
    local function engine(number, mon) return Rules.effects(b, user, mon, { effect = number, category = 1, target = 0, changes = {} }) end
    if s.through == target then
      s.through = nil
      tell(T.game("%s couldn't fully protect\nitself and got hurt!", X.nameOf(b, target)))
    end
    local foes, friends = {}, {}
    local ours = own(b, user)
    for _, mon in ipairs(ours and (b.enemies or { b.foe }) or b.allies or { b.hero }) do if mon.hp > 0 then foes[#foes + 1] = mon end end
    for _, mon in ipairs(ours and (b.allies or { b.hero }) or b.enemies or { b.foe }) do if mon.hp > 0 then friends[#friends + 1] = mon end end
    local struck = target.hp > 0 and target or nil
    local function stages(list, by)
      for _, mon in ipairs(list) do
        for _, stat in ipairs(ORDER) do
          if by[stat] and Rules.room(b, mon, STAT[stat], by[stat]) then Rules.change(b, user, mon, STAT[stat], by[stat], true) end
        end
      end
    end
    local kind = fx.kind
    if kind == "weather" then
      local w = WEATHER[fx.weather]
      if engine(w[1], target) then
        tell(w[2] == "sun" and T.game("The sunlight turned harsh!") or w[2] == "rain" and T.game("It started to rain!")
          or w[2] == "sand" and T.game("A sandstorm kicked up!") or T.game("It started to hail!"))
      end
    elseif kind == "boost" then stages(friends, fx.self or {})
    elseif kind == "stages" then stages((fx.scope == "foes" or not gid) and foes or { struck }, fx.foe or {})
    elseif kind == "field" then
      local side = ours and 2 or 1
      if not s.fields[side] then
        local g = Gmax.MOVES[gid]
        s.fields[side] = { type = g.type, turns = fx.turns or 4, frac = fx.frac or 6, spare = KIND[fx.spare] }
        local name = X.nameOf(b, struck or target)
        tell(g.type == "FIRE" and T.game("%s was surrounded by fire!", name)
          or g.type == "WATER" and T.game("%s got caught in a vortex of water!", name)
          or g.type == "GRASS" and T.game("%s got trapped with vines!", name)
          or T.game("%s was surrounded by rocks!", name))
      end
    elseif kind == "trap" then
      local v = struck and b.stages[struck]
      if v and not v.bind then
        v.boundBy, v.bind = user, (fx.turns or 4) + 1
        tell(T.game("%s became trapped!", X.nameOf(b, struck)))
      end
    elseif kind == "status" then
      for _, mon in ipairs(fx.scope == "foes" and foes or { struck }) do
        if not Rules.guarded(b, mon) then Rules.afflict(b, mon, SICK[fx.list[dice(#fx.list)]], { minTurns = 0 }, user) end
      end
    elseif kind == "drowsy" then
      if struck and dice(100) <= (fx.chance or 50) and engine(187, struck) then
        tell(T.game("%s grew drowsy!", X.nameOf(b, struck)))
      end
    elseif kind == "pp" then
      local last = struck and b.stages[struck].last
      for _, slot in ipairs(struck and last and struck.moves or {}) do
        if slot.id == last.id and slot.pp > 0 then
          slot.pp = max(0, slot.pp - (fx.n or 2))
          tell(T.game("%s's PP was\nreduced!", X.nameOf(b, struck)))
        end
      end
    elseif kind == "veil" then
      -- (Aurora Veil: both of the game's screens, which it counts and ends itself)
      local f = Rules.side(b, user)
      if not f.reflect and not f.light then
        f.reflect, f.light = fx.turns or 5, fx.turns or 5
        if ours then tell(T.game("Aurora Veil made your team\nstronger against attacks!")) end
      end
    elseif kind == "heal" then
      for _, mon in ipairs(friends) do Rules.heal(b, mon, mon.maxHp / (fx.frac or 6)) end
    elseif kind == "cure" then
      for _, mon in ipairs(friends) do
        if mon.status then
          Rules.cure(b, mon)
          tell(T.game("%s's status returned\nto normal!", X.nameOf(b, mon)))
        end
      end
    elseif kind == "crit" then
      local any = false
      for _, mon in ipairs(friends) do if not b.stages[mon].focus then b.stages[mon].focus, any = true, true end end
      if any and ours then tell(T.game("Your team is getting\npumped!")) end
    elseif kind == "defog" then
      local any, mine = false, Rules.side(b, user)
      for _, f in ipairs(b.sides) do
        for _, k in ipairs({ "reflect", "light", "mist", "safeguard", "toxic", "rocks", "spikes" }) do
          local barrier = k == "reflect" or k == "light" or k == "mist" or k == "safeguard"
          if f[k] and (not barrier or f ~= mine) then f[k], any = nil, true end
        end
      end
      if any then tell(T.game("The opposing side's barriers\nwere blown away!")) end
    elseif kind == "coins" and ours then
      s.coins = min(3, s.coins + 1)
      b.p.money = min(H.moneyCap, (b.p.money or 0) + user.level * 100 * s.coins)
      tell(T.game("Coins were scattered\neverywhere!"))
    end
    if gid == "STONESURGE" or gid == "STEELSURGE" then
      -- (no steel to lay in this game: Stealth Rock for both)
      if engine(266, target) then tell(T.game("Pointed stones float in the air!")) end
    elseif gid == "TERROR" then for _, mon in ipairs(foes) do engine(106, mon) end end
    if fx.confuse then for _, mon in ipairs(foes) do Rules.afflict(b, mon, 6, { minTurns = 0 }, user) end end
    if fx.torment then for _, mon in ipairs(foes) do if not on[mon] then engine(165, mon) end end end
  end

  -- ------- in the battle engine

  -- effects that fail on a Dynamaxed Pokemon: Roar, one-hit knock-outs, Disable, Encore, Torment, Low Kick
  local FAILS = { [28] = true, [38] = true, [86] = true, [90] = true, [165] = true, [196] = true }

  local function words(b, f, mon)
    local name = X.nameOf(b, mon)
    return f.type == "FIRE" and T.game("%s is burning up within G-Max Wildfire's flames!", name)
      or f.type == "WATER" and T.game("%s is hurt by G-Max Cannonade's vortex!", name)
      or f.type == "GRASS" and T.game("%s is hurt by G-Max Vine Lash's ferocious beating!", name)
      or T.game("%s is hurt by the rocks thrown out by G-Max Volcalith!", name)
  end

  function X.install()
    local Battle, Events = H.g5("Battle"), H.g5("BattleEvents")
    local Rules, Gear, DSHooks = eng("Rules"), eng("Gear"), H.engine("src.mods.DSHooks")
    if X.installed or not (Battle and Events and Rules and Gear and DSHooks and eng("Random")) then return X.installed == true end
    X.installed = true

    patch(Battle, "begin", function(orig) return function(self, ...)
      -- (one battle object serves every fight: each its own)
      self.fightId = (self.fightId or 0) + 1
      for mon in pairs(on) do X.shrink(mon, true) end
      states[self] = nil
      return orig(self, ...)
    end end)

    -- With two or three on a side the move chosen is asked for once more, for whom it reaches: the Max Move
    patch(Battle, "choose", function(orig) return function(self, mode, ...)
      if mode ~= "target" then self.mrAim = nil end
      local answer, hero = orig(self, mode, ...), self.hero
      if mode == "moves" and answer and hero and answer <= #hero.moves and X.going(self, hero) then self.mrAim = hero end
      return answer
    end end)
    patch(Battle, "move", function(orig) return function(self, id)
      local mon = self.mrAim
      return mon and X.maxOf(self, mon, id) or orig(self, id)
    end end)
    patch(Rules, "priority", function(orig) return function(b, mon, move)
      b.mrAim = nil
      if X.going(b, mon) then
        return orig(b, mon, { priority = (move.mrGuard or move.category == 0) and 4 or 0, category = 1 })
      end
      return orig(b, mon, move)
    end end)

    patch(Events, "turnStarted", function(orig) return function(b, queue)
      b.mrAim = nil
      local r = orig(b, queue)
      local s = X.state(b)
      if not (s.allowed or s.foe) then return r end
      for pass = 1, 2 do
        for _, action in ipairs(queue) do
          local mon = action.source
          if mon and mon.hp > 0 and action.slot and sideOf(b, mon) == pass and not on[mon] and not spent(b, mon)
            and (s.picked[mon] or aceGrows(b, mon)) then
            deps.look.begin(b, mon, function() X.grow(b, mon) end, T.game("%s is Dynamaxing!", X.nameOf(b, mon)))
          end
          if mon and on[mon] and action.move and action.slot then
            local M = X.maxOf(b, mon, action.slot.id)
            if M then
              action.move = M
              -- (a base move meant for its own side: the Max Move goes to the other)
              if not M.mrGuard then action.same = nil end
            end
          end
        end
      end
      s.picked = setmetatable({}, weak)
      return r
    end end)

    patch(Rules, "canUse", function(orig) return function(b, mon, slot)
      if on[mon] and slot then return (slot.pp or 0) > 0 end
      return orig(b, mon, slot)
    end end)
    patch(Rules, "forced", function(orig) return function(b, mon)
      if on[mon] then return nil end
      return orig(b, mon)
    end end)

    patch(Rules, "prepare", function(orig) return function(b, source, target, slot, extra, called)
      if extra then return orig(b, source, target, slot, extra, called) end
      b.mrUse = nil
      local s = X.state(b)
      if s.shielded then b.stages[s.shielded].protect, s.shielded, s.through = true, nil, nil end
      local M = on[source] and slot and not called and X.maxOf(b, source, slot.id) or nil
      if not M then
        local move = orig(b, source, target, slot, extra, called)
        if move and FAILS[move.effect] and on[target] then
          b:say(b:msg(15, 71))
          return nil
        end
        return move
      end
      local v = b.stages[source]
      v.gemMove, v.action, v.charge, v.hidden, v.recharge, v.acted = nil, nil, nil, nil, nil, true
      if not Rules.canAct(b, source) then return nil end
      slot.pp = max(0, slot.pp - 1)
      v.slot, v.last, b.lastMove, v.action = slot, M.mrBase, M.mrBase, M
      -- (through Protect at a quarter, whole for the piercing ones; not through Max Guard)
      local aim = b.stages[target]
      if not M.mrGuard and target ~= source and aim.protect and aim.mrGuard ~= b.turn then
        aim.protect, s.shielded, s.through = nil, target, not M.mrPierce and target or nil
      end
      if M.mrGuard then v.mrGuard = b.turn end
      b.mrUse = M
      deps.look.strike(source)
      return M
    end end)
    -- ("X used Y!" goes by the move's number: the Max Move's name in its place)
    patch(Battle, "msg", function(orig) return function(self, bank, id, ...)
      local line = orig(self, bank, id, ...)
      local M = bank == 13 and self.mrUse
      if M and floor(id / 3) == M.id then
        local name = self.data:move(M.id).name
        local i, j = line:find(name, 1, true)
        if i then line = line:sub(1, i - 1) .. M.name .. line:sub(j + 1) end
      end
      return line
    end end)
    patch(DSHooks, "damage", function(orig) return function(b, source, target, move, roll, ...)
      local amount, critical, factor = orig(b, source, target, move, roll, ...)
      if move.mrMax and X.state(b).through == target and amount > 0 then amount = max(1, floor(amount / 4)) end
      return amount, critical, factor
    end end)
    patch(Rules, "afterHit", function(orig) return function(b, source, target, move, damage)
      orig(b, source, target, move, damage)
      -- (a giant never flinches)
      if on[target] then b.stages[target].subHit = b.stages[target].subHit or 0 end
      if move.mrMax then apply(b, source, target, move) end
    end end)
    patch(Rules, "finishMove", function(orig) return function(b, source, move)
      local s = X.state(b)
      if s.shielded then b.stages[s.shielded].protect, s.shielded, s.through = true, nil, nil end
      return orig(b, source, move)
    end end)
    -- the Choice items: nothing for a giant
    local CHOICE = { [55] = true, [115] = true, [125] = true }
    patch(Rules, "held", function(orig) return function(b, mon)
      local effect, amount = orig(b, mon)
      if on[mon] and CHOICE[effect] then return 0, 0 end
      return effect, amount
    end end)

    patch(Rules, "fieldResidual", function(orig) return function(b, members)
      orig(b, members)
      local s = states[b]
      if not s then return end
      for _, mon in ipairs(members) do
        local f = s.fields[sideOf(b, mon)]
        local species = f and b.data:personal(mon.id, mon.form)
        if f and mon.hp > 0 and not (f.spare and (species.kind == f.spare or species.secondary == f.spare)) then
          mon.hp = max(0, mon.hp - max(1, floor(mon.maxHp / f.frac)))
          b:say(words(b, f, mon))
          Rules.berry(b, mon)
        end
      end
    end end)
    patch(Events, "turnEnded", function(orig) return function(b)
      local r = orig(b)
      local s = states[b]
      if not s then return r end
      for side = 1, 2 do
        local f = s.fields[side]
        if f then
          f.turns = f.turns - 1
          if f.turns <= 0 then s.fields[side] = nil end
        end
      end
      local giants = {}
      for mon in pairs(on) do giants[#giants + 1] = mon end
      table.sort(giants, function(x, y) return on[x].side < on[y].side end)
      for _, mon in ipairs(giants) do
        local d = on[mon]
        if d and mon.hp > 0 then
          d.left = d.left - 1
          if d.left <= 0 then
            X.shrink(mon)
            b:say(T.game("%s's Dynamax\nended!", X.nameOf(b, mon)))
          end
        end
      end
      return r
    end end)
    patch(Events, "leaving", function(orig) return function(b, mon, ...)
      if mon then X.shrink(mon, true) end
      return orig(b, mon, ...)
    end end)

    deps.look.install(patch, Battle)
    for _, name in ipairs({ "update", "press", "tap", "advance", "halt" }) do
      patch(Battle, name, function(orig) return function(self, ...)
        local r = orig(self, ...)
        X.keepAll()
        -- (the move list left without a move: Dynamax picked no more)
        if self.mode == "commands" and self.hero and states[self] then states[self].picked[self.hero] = nil end
        tidy(self)
        return r
      end end)
    end
    H.dynamaxOnly(Battle, X.allowed)
    return true
  end

  return X
end
