-- Kanto Gear's battle view, with its battleUi API (api 1): in GEAR and FULL
-- GEAR the Gear draws the move menu on its own screen, so Dynamax goes through that API instead of
-- our Max Move pad (src/dmax_pad.lua) standing in for the Gear:
--   registerActionButton  DYNAMAX (order 10: before any other mod's), shown as the game's own
--                         button is (U.buttonShown), lit while picked; a press is R (U.toggleDynamax)
--   registerMoveCardProvider  the Max / G-Max Moves on its cards while Dynamax is picked or on
--                         (U.gearCard: name, power, accuracy, words; Max Guard a Normal status move;
--                         the class the base move's)
--   registerBattlerTypesProvider  a Dynamaxed battler's mark only (DYNAMAX): another mod's
--                         types stand
--   registerInputHold     the Dynamax scene: the Gear's taps wait until it is over
-- U.gearHost is the Gear's hosting(): while it has the move menu the game's own DYNAMAX button, its
-- taps and the pad stand down. Raids are untouched: the Gear still stands down for one (main.lua).
-- The words are the game's own, translated (T: data/lang).
--   GB = gearBattle(mod, { api, dmax, ui, T }) ; GB.installed
return function(mod, deps)
  local api, Dm, U = deps.api, deps.dmax, deps.ui
  local T = deps.T or setmetatable({}, { __call = function(_, s) return s end })
  local GB = { ID = "max_raids", ORDER = 10, installed = false }
  if not (type(api) == "table" and api.api == 1 and type(api.registerActionButton) == "function"
      and type(Dm) == "table" and type(U) == "table") then
    return GB
  end

  local markOut = {}
  local function mark(b)
    local rec = type(b) == "table" and b.__mrDmax
    if type(rec) ~= "table" then return nil end
    markOut.label, markOut.type = T("DYNAMAX"), nil
    return { mark = markOut }
  end

  local buttonOut = {}
  local function buttonState()
    -- (WoobleDex's button has Dynamax among its own: the Gear shows one button, and that is it)
    if U.dexDrives and U.dexDrives() then return nil end
    if not U.buttonShown() then return nil end
    buttonOut.label, buttonOut.armed, buttonOut.type = T("DYNAMAX"), U.dynamaxPicked(), nil
    return buttonOut
  end

  api.unregister(GB.ID)
  local ok = api.registerActionButton({ id = GB.ID, order = GB.ORDER, state = buttonState,
    press = function() return U.toggleDynamax() end })
  ok = api.registerMoveCardProvider(GB.ID, function(slot) return U.gearCard(slot) end) and ok
  ok = api.registerBattlerTypesProvider(GB.ID, mark) and ok
  ok = api.registerInputHold(GB.ID, function() return U.sceneOn() end) and ok
  U.gearHost = function() return api.hosting() == true end
  GB.installed = ok and true or false
  return GB
end
