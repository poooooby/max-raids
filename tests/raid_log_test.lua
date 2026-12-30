-- src/raid_log.lua: the battle log's rows from a turn's events (groups by whose action, HP followed
-- from the events, a hit's words on the hit), its open / shut, keys, taps and scroll; and
-- Sim:turn's marks on its list (starts, endsAt).
--   luajit tests/raid_log_test.lua   (from the repo root)

local fails, checks = 0, 0
local function check(ok, what)
  checks = checks + 1
  if not ok then fails = fails + 1; print("FAIL " .. what) end
end
local T = setmetatable({}, { __call = function(_, s, ...) return select("#", ...) > 0 and s:format(...) or s end })
local font = { getHeight = function() return 10 end, getWidth = function(_, s) return #s * 5 end,
  getWrap = function(_, s, w)
    local n, out = math.max(1, math.floor(w / 5)), {}
    for k = 1, math.max(1, #s), n do out[#out + 1] = s:sub(k, k + n - 1) end
    return math.min(w, #s * 5), out
  end }
local none = function() end
local printed = {}
local UI = { num = function(n) return tostring(n) end, font = function() return font end, outCubic = function(t) return t end,
  look = function() return {} end, glass = none, text = none, hints = none, keyCap = none,
  plain = function(_, s) printed[#printed + 1] = s end }
local G = setmetatable({}, { __index = function() return none end })
local Lg = assert(loadfile("src/raid_log.lua"))()({}, { T = T, UI = UI })

local boss = { name = "Charizard", boss = true, mon = { hp = 1000, maxHp = 1000 } }
local a = { name = "Torchic", mon = { hp = 74, maxHp = 74 } }
local b = { name = "Ralts", mon = { hp = 60, maxHp = 60 } }
local L = Lg.new()
check(Lg.toggle(L, true) == false and not L.open, "nothing to read: it stays shut")
Lg.sync(L, { boss, a, b })
Lg.turn(L, 1, 10)
local ev = {
  { kind = "use", who = a, text = "Torchic used Ember!", move = { typeName = "FIRE" } },
  { kind = "shield", step = "hit", who = boss, left = 2, max = 3 },
  { kind = "damage", who = a, target = boss, hp = 900 },
  { kind = "crit", target = boss, text = "A critical hit!" },
  { kind = "effect", eff = 0.5, target = boss, text = "It's not very effective..." },
  { kind = "status", who = b, text = "Ralts woke up!" },
  { kind = "use", who = b, text = "Ralts used Double Slap!", move = { typeName = "NORMAL" } },
  { kind = "damage", who = b, target = boss, hp = 890 },
  { kind = "damage", who = b, target = boss, hp = 880 },
  { kind = "hits", target = boss, n = 2, text = "Hit 2 times!" },
  { kind = "crit", target = boss, text = "A critical hit!" },
  { kind = "residual", who = a, hp = 65, text = "Torchic is hurt by poison!" },
  { kind = "damage", who = boss, target = a, hp = 65 },
  { kind = "over", text = "You defeated Charizard!" },
  { kind = "dynamaxEnd", who = a, hp = 40, maxHp = 50, text = "Torchic returned to its normal size!" },
}
for i, e in ipairs(ev) do Lg.add(L, e, { [1] = a, [6] = b }, 12, i) end
local R = L.rows
local function kinds() local t = {} for _, r in ipairs(R) do t[#t + 1] = r.kind end return table.concat(t, " ") end
check(kinds() == "turn head use barrier hit head line use hit hit line line head line head line line", "the rows: " .. kinds())
check(R[5].value == "-100" and R[5].hp == "90%", "a hit on the boss: its loss, a share left")
check(R[5].tags and #R[5].tags == 2 and R[5].tags[1].word == "Critical hit", "a hit's words are on the hit")
check(R[6].who == b and R[7].text == "Ralts woke up!", "waking up is told under the one who woke")
check(R[10].again == true and not R[10].tags and R[12].text == "A critical hit!", "after several blows the words keep a line")
check(R[13].ends and R[14].value == "-9" and R[14].hp == "65/74", "the turn's end: poison, HP left")
check(R[15].over and R[17].hp == "40/50" and R[17].value == nil, "the result; shrinking back is no loss of HP")

-- open, shut, keys
local down, held = {}, {}
local input = { wasPressed = function(_, k) local v = down[k]; return v end, isDown = function(_, k) return held[k] or false end }
local o = { shown = true, t = 0 }
Lg.draw(G, 1280, 720, 720, L, o)
check(Lg.where.button.w > 0 and Lg.where.button.x > 1200, "the button at the top right")
local bx, by = Lg.where.button.x + 5, Lg.where.button.y + 5
check(Lg.pointer(L, { x = 100, y = 300, phase = "pressed" }, true) == false, "a tap elsewhere is not the log's")
check(Lg.pointer(L, { x = bx, y = by, phase = "pressed" }, false) == false, "no button, no tap")
Lg.pointer(L, { x = bx, y = by, phase = "pressed" }, true)
Lg.pointer(L, { x = bx, y = by, phase = "released" }, true)
check(L.open, "a tap on the button opens it")
for i = 2, 12 do Lg.turn(L, i, 10); for k = 1, 5 do Lg.add(L, ev[1], { [1] = a }, nil, k) end end
for _ = 1, 30 do Lg.update(L, 1 / 60); printed = {}; Lg.draw(G, 1280, 720, 720, L, o) end
local V = Lg.where.view
check(V.total > V.h and math.abs(L.y - (V.total - V.h)) < 1, "opened on the latest")
local drawn = #printed
check(drawn > 0 and drawn < #L.rows, "only the rows in view are drawn: " .. drawn .. " of " .. #L.rows)
down = { left = true }
Lg.input(L, input)
check(L.want < V.total - V.h, "left: the turn before")
for _ = 1, 20 do Lg.input(L, input) end
check(L.want == 0, "left to the first turn")
down = { right = true }
Lg.input(L, input)
check(L.want > 0, "right: the next turn")
down, held = { down = true }, { down = true }
local w0 = L.want
Lg.input(L, input)
down = {}
for _ = 1, 40 do Lg.input(L, input); Lg.update(L, 1 / 60) end
check(L.want > w0 + V.unit * 5, "down held scrolls on")
held = {}
Lg.input(L, input)
w0 = L.want
Lg.wheel(L, 1)
check(L.want < w0, "the wheel up scrolls back")
w0 = L.want
Lg.pointer(L, { x = V.x + 50, y = 300, phase = "pressed" }, true)
Lg.pointer(L, { x = V.x + 50, y = 340, phase = "moved" }, true)
Lg.pointer(L, { x = V.x + 50, y = 340, phase = "released" }, true)
check(L.open and L.want < w0, "a drag scrolls and leaves it open")
Lg.pointer(L, { x = 50, y = 340, phase = "pressed" }, true)
check(Lg.pointer(L, { x = 50, y = 340, phase = "released" }, true) and not L.open, "a tap off it shuts it")
Lg.toggle(L, true)
down = { b = true }
Lg.input(L, input)
check(not L.open, "B shuts it")
print(("%d/%d checks passed  (max_raids battle log)"):format(checks - fails, checks))
if fails > 0 then os.exit(1) end
