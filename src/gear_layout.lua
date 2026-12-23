-- Kanto Gear's combined split of the window (kanto_gear core/theme.lua THEME:windowLayout, from its
-- own options: LAYOUT, SECONDARY SIZE, BOTTOM SAFE AREA, PRIMARY VIEW, OVERLAY CORNER), for a pad of
-- ours standing in the Gear's place: the game's rect and the Gear's rect.
--   layout = makeGearLayout(gearOption)
--   layout(split, own, bx, by, width, height) -> true, `split.game` / `split.gear` set ({ x, y, w, h }
--   in the window, offset by bx / by); false when the Gear's layout is none of its splits.
--   `own` true: the Gear's COMBINED options; false: its defaults (LAYOUT auto, no safe area, no swap)

return function(gearOption)
  local floor, max, min = math.floor, math.max, math.min
  local function share(size, fallback)
    local n = tonumber(size)
    return max(20, min(80, n or fallback)) / 100
  end
  return function(split, own, bx, by, width, height)
    local mode = own and gearOption("combined_layout") or "auto"
    if mode == "auto" then mode = width >= height and "side" or "stacked" elseif mode == "large" then mode = "overlay" end
    local safe = own and max(0, min(50, tonumber(gearOption("bottom_safe_area")) or 0)) or 0
    height = max(1, height - floor(height * safe / 100))
    local gap = max(2, floor(min(width, height) * 0.01))
    local size = own and gearOption("secondary_size") or nil
    local g, r = split.game, split.gear
    if mode == "stacked" then
      local gh = floor((height - gap) * share(size, 36))
      g.x, g.y, g.w, g.h = 0, 0, width, height - gh - gap
      r.x, r.y, r.w, r.h = 0, g.h + gap, width, gh
    elseif mode == "side" then
      local gw = floor((width - gap) * share(size, 34))
      g.x, g.y, g.w, g.h = 0, 0, width - gw - gap, height
      r.x, r.y, r.w, r.h = g.w + gap, 0, gw, height
    elseif mode == "overlay" then
      local gh = floor(height * share(size, 42))
      local gw = min(floor(width * (tonumber(size) and share(size, 42) or 0.38)), floor(gh * 160 / 144))
      local corner = gearOption("overlay_corner")
      local left = corner == "top_left" or corner == "bottom_left"
      local top = corner == "top_left" or corner == "top_right"
      g.x, g.y, g.w, g.h = 0, 0, width, height
      r.x, r.y, r.w, r.h = left and gap or width - gw - gap, top and gap or height - gh - gap, gw, gh
    else
      return false
    end
    -- (PRIMARY VIEW on the Gear: the two swapped, as the Gear swaps them)
    if own and gearOption("combined_primary") == "gear" and mode ~= "overlay" then
      g.x, g.y, g.w, g.h, r.x, r.y, r.w, r.h = r.x, r.y, r.w, r.h, g.x, g.y, g.w, g.h
    end
    g.x, g.y, r.x, r.y = g.x + bx, g.y + by, r.x + bx, r.y + by
    return true
  end
end
