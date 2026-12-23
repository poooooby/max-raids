-- Driver: the den screen (src/den_screen.lua) and its PC (src/pc_pick.lua). A party of six and two
-- Pokemon in the PC; the den screen opened on a 4★ den: the slots, the cursor on START, a slot's menu
-- (PARTY / PC / BACK), the party list, a party Pokemon put in a slot (and one another slot holds:
-- swapped), the PC (the game's boxes) with our SELECT / SUMMARY / BACK, the summary, BACK, SELECT
-- (the boxed one in the slot), START (the raid begins with it); then a quiet den. Shots p*.png.
--   SHOT_DIR=<dir> POKEPORT_GAME=emerald POKEPORT_VERSION=emerald \
--   POKEPORT_DRIVER=mods/max_raids/tests/drivers/den_screen_probe.lua love .

local function body(game, log)
  -- (PROBE_OMNI=0 / 1: OmniUI's overlay off / on for this run only - the loader's option, read live)
  local omniWant = os.getenv("PROBE_OMNI")
  if (omniWant == "0" or omniWant == "1") and game.mods and game.mods.modOptions then
    game.mods.modOptions.omni_ui = game.mods.modOptions.omni_ui or {}
    game.mods.modOptions.omni_ui.overlay = omniWant == "1"
  end
  local U = require("tests.drivers.util")
  require("mods.max_raids.tests.drivers.no_companion")()
  local dir = os.getenv("SHOT_DIR") or "/tmp/max_raids"
  local function waitFor(pred, limit)
    for _ = 1, limit or 600 do
      if pred() then return true end
      U.wait(1)
    end
    return pred() and true or false
  end
  local fails = 0
  local function check(ok, what) if not ok then fails = fails + 1 end; log((ok and "ok   " or "FAIL ") .. what) end
  love.window.setMode(1280, 720, { resizable = true, highdpi = true, vsync = 0 })
  U.wait(2)
  if not waitFor(function() return game.phase == "boot" and game.boot end, 900) then log("FAIL boot"); return end
  game:_handleBootAction({ action = "new_game", name = "DS", gender = 0 })
  U.wait(60)
  local Runtime = require("src.core.game3.runtime")
  local Party = require("src.core.game3.party")
  local Storage = require("src.core.game3.storage")
  local C = require("src.core.game3.constants").of(os.getenv("POKEPORT_VERSION") or "emerald")
  local s0 = Runtime.getSession()
  s0.party = {}
  for _, sp in ipairs({ "SPECIES_BLAZIKEN", "SPECIES_SWAMPERT", "SPECIES_SCEPTILE", "SPECIES_GARDEVOIR",
    "SPECIES_AGGRON", "SPECIES_SALAMENCE" }) do
    Party.giveMon(s0, C:require("species", sp), 60)
  end
  -- two in the PC (a full party sends them there)
  for _, sp in ipairs({ "SPECIES_METAGROSS", "SPECIES_MILOTIC" }) do
    Party.giveMonToPlayer(s0, C:require("species", sp), 62)
  end
  local storage = Storage.ensure(s0)
  local boxed = {}
  for s = 1, 30 do local m = storage.boxes[storage.currentBox or 1].mons[s]; if m then boxed[#boxed + 1] = m end end
  log("party", #s0.party, "boxed", #boxed)
  U.wait(30)
  local X = game.mods and game.mods.exports and game.mods.exports.max_raids
  if not X then log("FAIL max_raids not loaded"); return end
  local R, Pick = X.raid, X._test.pick
  local Den = R.Den
  local function shot(name) log("shot", name, U.shot(game, dir .. "/" .. name .. ".png") and "ok" or "MISSING") end
  local function press(key) U.tap(game, key); U.wait(4) end

  -- (the engine's touch pad: given back after the raid as it was before, whatever the PC's screens
  -- did with it meanwhile - WoobOS's Boxes put it away and back in their own way)
  local TC = package.loaded["src.core.TouchControls"] or require("src.core.TouchControls")
  local padWas = TC.enabled
  TC.enabled = true
  local padBefore = TC.enabled
  log("engine touch pad before the den: enabled", tostring(padBefore))
  check(R.openDen({ active = true, boss = os.getenv("PROBE_BOSS") or "CHARIZARD_4", stars = 4 }), "the den screen opens")
  local r = R.current()
  waitFor(function() return r.t > 0.5 end, 300)
  check(#Den.members(r) == 4, "the first four of the party in the slots")
  shot("p01_den")
  press("down"); press("down")
  check(r.cursor == 5, "down twice: the cursor on START")
  shot("p02_cursor_start")
  press("up"); press("right")
  check(r.cursor == 4, "up, right: slot 4")
  press("a")
  check(r.denMenu and r.denMenu.slot == 4, "A on a slot: its menu")
  shot("p03_slot_menu")
  press("a")
  check(r.denParty ~= nil, "PARTY: the party list")
  shot("p04_party_list")
  -- Salamander (6th) into slot 4
  for _ = 1, 6 do if r.denParty.cursor ~= 6 then press("down") end end
  press("a")
  check(r.slots[4] and r.slots[4].mon == s0.party[6], "the sixth into slot 4")
  -- Blaziken (in slot 1) into slot 2: swapped
  Den.openMenu(r, 2); Den.menuChoose(r, "party"); Den.pickParty(r, 1)
  check(r.slots[2].mon == s0.party[1] and r.slots[1].mon == s0.party[2], "one another slot holds: swapped")
  U.wait(4)
  shot("p05_after_party")

  -- (WoobOS's Desktop option: off for the game's PC, on for its own Boxes; the loader's option, read live)
  local woob = game.mods.exports.woob_os
  local woobWas = game.mods.modOptions and game.mods.modOptions.woob_os and game.mods.modOptions.woob_os.desktop
  local function woobDesktop(on)
    if not (woob and game.mods.modOptions) then return end
    game.mods.modOptions.woob_os = game.mods.modOptions.woob_os or {}
    game.mods.modOptions.woob_os.desktop = on
  end
  woobDesktop(false)

  -- the PC
  if Pick and Pick.available() and #boxed > 0 then
    Den.openMenu(r, 3)
    U.wait(2)
    r.denMenu.cursor = 2
    press("a")
    check(Pick.isOpen() and r.aside, "PC: the game's boxes, the den screen aside")
    waitFor(function() local B = require("src.ui.game3.box_storage_ui"); return B.open and not B.isPresentationBusy() end, 300)
    U.wait(20)
    shot("p06_pc")
    -- (the D-pad as the player presses it: where the game's cursor goes, and OmniUI's when it draws
    -- the boxes itself; put back on slot 1 after)
    do
      local B = require("src.ui.game3.box_storage_ui")
      local function where(label)
        local ctrl = B.__storageController
        log(("  PC %s: the game's cursor %s; OmniUI's %s"):format(label, tostring(B.cursorSlot),
          ctrl and ("%s %s"):format(tostring(ctrl.zone), tostring(ctrl.boxSlot)) or "none"))
      end
      where("opened")
      U.tap(game, "right"); U.wait(6)
      where("after right")
      -- (A where the player sees the cursor: the second boxed one, with OmniUI or without)
      where("before A")
      U.tap(game, "a")
      waitFor(function() return Pick.state() and Pick.state().menu ~= nil end, 60)
      where("after A")
      U.wait(4)
      local m = Pick.state() and Pick.state().menu
      log(("  PC: A's menu for slot %s, %s"):format(tostring(m and m.slot), tostring(m and m.mon and m.mon.species)))
      check(m ~= nil and m.mon == boxed[2], "A on the second boxed Pokemon: its menu, for it")
      shot("p06b_pc_second")
      log("  PC: our menu drawn on OmniUI's screen " .. tostring(Pick.omniDraws) .. " times")
      U.tap(game, "b"); U.wait(6)
      check(Pick.state() and Pick.state().menu == nil, "B: its menu closes, the PC stays")
      U.tap(game, "left"); U.wait(6)
      where("back")
    end
    -- (the cursor starts on slot 1, where the first boxed one is)
    Pick.press("a"); U.wait(4)
    check(Pick.state() and Pick.state().menu ~= nil, "A on a boxed Pokemon: SELECT / SUMMARY / BACK")
    shot("p07_pc_menu")
    Pick.press("down"); U.wait(2)
    Pick.press("a")
    local Summary = require("src.ui.game3.summary_menu")
    waitFor(function() return Pick.state() and Pick.state().summary end, 120)
    U.wait(40)
    check(Pick.state() and Pick.state().summary, "SUMMARY: the game's summary")
    do
      local sm = nil
      for _, name in ipairs({ "src.ui.game3.summary_menu", "src.ui.game3.rse.summary_menu" }) do
        local S = package.loaded[name]
        if not sm and type(S) == "table" and S._party then sm = S._party[S._cursor or 1] end
      end
      check(sm ~= nil and sm ~= boxed[1] and sm.species == boxed[1].species,
        "the summary shows a copy of the boxed Pokemon (a move swap there cannot reach the box)")
    end
    shot("p08_pc_summary")
    U.tap(game, "b")
    waitFor(function() return Pick.state() and not Pick.state().summary end, 300)
    U.wait(20)
    check(Pick.state() and Pick.state().menu ~= nil, "back from the summary: the menu again")
    Pick.press("down"); U.wait(2)
    Pick.press("a"); U.wait(4)
    check(Pick.state() and Pick.state().menu == nil, "BACK: the menu closes")
    shot("p09_pc_back")
    -- B and the game's own blocked: A on the box name does nothing
    Pick.press("a"); U.wait(2)
    Pick.press("a"); U.wait(4)   -- SELECT
    waitFor(function() return not Pick.isOpen() end, 300)
    check(not Pick.isOpen() and not r.aside, "SELECT: the PC closes, the den screen back")
    check(r.slots[3] and r.slots[3].mon == boxed[1], "the boxed one in slot 3")
    U.wait(10)
    shot("p10_after_pc")
    local _ = Summary
    -- WoobOS's Boxes in its place: its pick, the slot's words over the box, the second boxed one
    -- chosen (right, A: Choose / Summary, A: Choose) into slot 4
    if woob and woob.boxes then
      woobDesktop(true)
      Den.openMenu(r, 4)
      U.wait(2)
      r.denMenu.cursor = 2
      press("a")
      check(Pick.isOpen() and Pick.state().woob and woob.boxes.isOpen() and r.aside,
        "PC with WoobOS: its Boxes, the den screen aside")
      U.wait(40)
      shot("p13_woob_boxes")
      press("right"); U.wait(6)
      press("a"); U.wait(20)
      shot("p14_woob_sheet")
      press("a")
      waitFor(function() return not Pick.isOpen() end, 300)
      U.wait(10)
      check(not Pick.isOpen() and not woob.boxes.isOpen() and not r.aside, "WoobOS: Choose closes it, the den screen back")
      check(r.slots[4] and r.slots[4].mon == boxed[2], "WoobOS: the second boxed one in slot 4")
      shot("p15_after_woob")
    else
      log("  (no WoobOS: its Boxes not checked)")
    end
  else
    log("FAIL no PC (or nothing boxed)")
    fails = fails + 1
  end

  if woob and game.mods.modOptions and game.mods.modOptions.woob_os then
    game.mods.modOptions.woob_os.desktop = woobWas
  end

  -- START: the raid with them
  r.cursor = 5
  check(R.denStart(), "START goes in")
  U.wait(15); shot("p10b_start_fading")
  -- (START fades to black first: the raid begins behind it)
  waitFor(function() return X.state().phase == "intro" end, 600)
  U.wait(10); shot("p10c_fading_in")
  local ms = R.current().members
  check(ms and ms[3] and ms[3].orig == boxed[1], "the boxed one fights in slot 3")
  if woob and woob.boxes then check(ms and ms[4] and ms[4].orig == boxed[2], "WoobOS's pick fights in slot 4") end
  waitFor(function() return (X.state().t or 0) >= 6 end, 3000)
  shot("p11_raid")
  X.close()
  U.wait(10)
  log("engine touch pad after the raid: enabled", tostring(TC.enabled))
  check(TC.enabled == padBefore, "the engine's touch pad is back as it was after the raid")
  TC.enabled = padWas
  -- a quiet den
  R.openDen({ active = false })
  U.wait(20)
  shot("p12_quiet")
  X.close()
  log(("%d failures"):format(fails))
end

return function(game)
  local dir = os.getenv("SHOT_DIR") or "/tmp/max_raids"
  local logFile = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    print("[driver]", line)
    if logFile then logFile:write(line, "\n"); logFile:flush() end
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  log("DONE")
  if logFile then logFile:close() end
  love.event.quit()
end
