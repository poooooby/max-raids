-- luajit tests/gear_battle_test.lua
-- Kanto Gear's battle view with its battleUi API (src/gear_battle.lua), against a stand-in Gear and
-- a stand-in Dynamax screen: the DYNAMAX button (order 10, shown as the game's own, lit while picked,
-- a press is R), the Max Move cards, a Dynamaxed battler's mark (another mod's types left alone),
-- the Dynamax scene holding the Gear's taps, the Gear's hosting() handed to the screen, and a
-- second install leaving one of each. A Gear without the API, or an older api, is left alone.
package.path = "./?.lua;" .. package.path

local makeGearBattle = dofile("src/gear_battle.lua")

local fails, passes = 0, 0
local function check(ok, what)
  if ok then passes = passes + 1 else fails = fails + 1; print("FAIL " .. what) end
end

-- ------- a stand-in Gear (it refuses a second provider of a kind, as the Gear does)
local providers, buttons, unregistered, hosting = {}, {}, 0, true
local function add(kind)
  return function(id, fn)
    providers[kind] = providers[kind] or {}
    if providers[kind][id] then return nil, "already registered" end
    providers[kind][id] = fn
    return true
  end
end
local api = { api = 1,
  registerMoveCardProvider = add("card"), registerBattlerTypesProvider = add("types"),
  registerInputHold = add("hold"), registerMoveCategoryProvider = add("category"),
  registerActionButton = function(spec)
    if buttons[spec.id] then return nil, "already registered" end
    buttons[spec.id] = spec
    return true
  end,
  unregister = function(id)
    unregistered = unregistered + 1
    for _, list in pairs(providers) do list[id] = nil end
    buttons[id] = nil
    return true
  end,
  hosting = function() return hosting end,
}

-- ------- a stand-in Dynamax screen (src/dmax_ui.lua's U, the parts the bridge asks)
local shown, picked, scene = true, false, false
local card = { name = "G-Max Wildfire", power = 160, accuracy = 0, category = "special", mrClass = "special" }
local U = {
  buttonShown = function() return shown end,
  dynamaxPicked = function() return picked end,
  toggleDynamax = function() if not shown then return false end picked = not picked return true end,
  gearCard = function(i) if picked and i == 1 then return card end end,
  sceneOn = function() return scene end,
}
local mod = { log = { warn = function() end, info = function() end } }

check(not makeGearBattle(mod, { api = { api = 2 }, dmax = {}, ui = U }).installed, "an older api is left alone")
check(not makeGearBattle(mod, { api = nil, dmax = {}, ui = U }).installed, "no Gear, nothing")
check(U.gearHost == nil, "(and the screen keeps its own pad)")

local GB = makeGearBattle(mod, { api = api, dmax = {}, ui = U })
check(GB.installed, "installs")
check(makeGearBattle(mod, { api = api, dmax = {}, ui = U }).installed, "a second install takes back what it had first")
check(unregistered == 2, "(each install unregistered first)")
local ID = GB.ID
local b = buttons[ID]
check(b and b.order == 10, "the DYNAMAX button comes first (order 10)")
check(providers.card and providers.card[ID] and providers.types and providers.types[ID]
  and providers.hold and providers.hold[ID], "its card, mark and hold providers are in")
check(type(U.gearHost) == "function" and U.gearHost() == true, "the screen asks the Gear's hosting()")
hosting = false
check(U.gearHost() == false, "(and follows it)")

-- the button
local s = b.state({})
check(s and s.label == "DYNAMAX" and s.armed == false, "the button shows, unlit")
U.dexDrives = function() return true end
check(b.state({}) == nil, "WoobleDex's button has it: none of ours")
U.dexDrives = nil
check(providers.card[ID](1, {}) == nil, "no Max Move cards before Dynamax is picked")
check(b.press({}) == true and picked, "a press picks Dynamax")
check(b.state({}).armed == true, "the button is lit")
local c = providers.card[ID](1, {})
check(c and c.name == "G-Max Wildfire" and c.power == 160, "the first card is its Max Move")
check(providers.card[ID](2, {}) == nil, "(a slot the screen has no card for keeps its move)")
b.press({})
check(not picked, "a press again puts it back")
shown = false
check(b.state({}) == nil, "no button where the game would show none")
check(b.press({}) == false, "(and a press does nothing)")
shown = true

-- a Dynamaxed battler's mark; nothing else of it
local types = providers.types[ID]
check(types({}, {}) == nil, "a battler not Dynamaxed: no answer (another mod's types stand)")
local m = types({ __mrDmax = { turns = 3 } }, {})
check(m and m.types == nil and m.mark and m.mark.label == "DYNAMAX", "Dynamaxed: its DYNAMAX mark")
m = types({ __mrDmax = { turns = 1, gmax = 840 } }, {})
check(m and m.mark.label == "DYNAMAX", "(Gigantamaxed too)")

-- the scene holds the Gear's taps
check(providers.hold[ID]({}) == false, "no scene, no hold")
scene = true
check(providers.hold[ID]({}) == true, "the Dynamax scene holds the Gear's taps")

print(("gear_battle_test: %d passed, %d failed"):format(passes, fails))
os.exit(fails == 0 and 0 or 1)
