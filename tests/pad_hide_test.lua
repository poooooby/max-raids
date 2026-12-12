-- luajit tests/pad_hide_test.lua
-- The engine's touch pad hidden through a raid and given back as it was, while another mod's screen
-- (WoobOS's boxes, the game's summary) hides and restores it in its own way over the raid.
package.path = "./?.lua;" .. package.path

local TC = { enabled = true, resets = 0 }
function TC.reset(self) self.resets = self.resets + 1 end
package.loaded["src.core.TouchControls"] = TC

local mod = { log = { warn = function() end } }
local makePadHide = dofile("src/pad_hide.lua")

local fails, passes = 0, 0
local function check(ok, what)
  if ok then passes = passes + 1 else fails = fails + 1; print("FAIL " .. what) end
end

-- WoobOS's own hider (woob_os/src/shell.lua `pad`)
local function otherHider()
  local prev, hidden = nil, false
  return function(hide)
    if hide then
      if not hidden then prev, hidden = TC.enabled, true end
      if TC.enabled ~= false then TC.enabled = false end
    elseif hidden then
      hidden = false
      TC.enabled = prev
    end
  end
end

-- one frame: the other mod's step, then ours (main's render.hud: active, paused)
local function frame(H, other, otherHides, raidUp, aside, otherFirst)
  local function ours() H:apply(raidUp and not aside, nil, raidUp) end
  if otherFirst then other(otherHides); ours() else ours(); other(otherHides) end
end

for _, otherFirst in ipairs({ true, false }) do
  local label = otherFirst and "(the other mod first)" or "(ours first)"
  TC.enabled = true
  local H = makePadHide(mod)
  local other = otherHider()
  frame(H, other, false, true, false, otherFirst)            -- the den screen
  check(TC.enabled == false, "hidden in the raid " .. label)
  frame(H, other, true, true, true, otherFirst)              -- the PC's boxes over the den
  frame(H, other, true, true, true, otherFirst)
  check(TC.enabled == false, "the boxes keep it put away " .. label)
  frame(H, other, false, true, false, otherFirst)            -- the boxes closed: the den again
  frame(H, other, false, true, false, otherFirst)
  check(TC.enabled == false, "hidden again in the raid " .. label)
  frame(H, other, false, false, false, otherFirst)           -- the raid over
  check(TC.enabled == true, "back after the raid " .. label)
end

-- a pad that was off before the raid stays off
do
  TC.enabled = false
  local H = makePadHide(mod)
  H:apply(true, nil, true)
  H:apply(false, nil, true)
  H:apply(true, nil, true)
  H:apply(false, nil, false)
  check(TC.enabled == false, "off before the raid, off after")
  -- the next raid takes the value afresh
  TC.enabled = true
  H:apply(true, nil, true)
  H:apply(false, nil, false)
  check(TC.enabled == true, "the next raid takes the pad's value afresh")
end

print(("pad_hide_test: %d passed, %d failed"):format(passes, fails))
os.exit(fails == 0 and 0 or 1)
