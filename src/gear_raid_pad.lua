-- The raid's pad in Kanto Gear's look on the main window: with the Gear's DISPLAY MODE combined (its
-- own split), phone / browser, fullscreen swap or separate screens with no second display found
-- (its default split, LAYOUT auto), the window is split as the Gear splits it - the raid in the
-- game's rect (main.lua's render.viewport wrap), the Gear's battle view (src/gear_raid_view.lua) in
-- the Gear's rect. Its frame is drawn into a 240 x 216 canvas in the update (never in a draw) and
-- placed in the draw (render.window), whole pixels where the rect allows; taps in it are read by
-- the view's hit tests and pressed as the second screen's (Rd.secondPress).
--   GP = makeGearRaidPad(mod, { GV, layout, option = gearOption, on = function() -> bool, raid })
--   GP.viewport(available, context) -> the game's rect or nil ; GP.update() ; GP.drawWindow()
--   GP.pointer(ev) -> true when it took the tap ; GP.split ; GP.rect (where its frame went)

return function(mod, deps)
  local GP = {}
  local GV = deps.GV
  local floor, max, min = math.floor, math.max, math.min
  local split = { game = { x = 0, y = 0, w = 0, h = 0 }, gear = { x = 0, y = 0, w = 0, h = 0 }, on = false }
  GP.split = split
  local rect = { x = 0, y = 0, w = 0, h = 0, k = 1, on = false }
  GP.rect = rect
  local canvas = nil
  local held, heldPt = nil, { x = 0, y = 0 }

  local function current()
    local raid = deps.raid
    return raid and raid.current and raid.current()
  end

  -- up: wanted, a raid on past its den screen and the warp ride (both fill the window)
  local function up()
    if not (deps.on and deps.on()) then return false end
    local raid = deps.raid
    if not (raid and raid.active and raid.active()) then return false end
    local r = current()
    if not r or r.phase == "den" or r.phase == "ride" then return false end
    return true
  end
  GP.up = up

  local vpOut = { x = 0, y = 0, width = 1, height = 1, capture = true }
  function GP.viewport(available, context)
    split.on = false
    if not up() then return nil end
    local bx = type(available) == "table" and tonumber(available.x) or 0
    local by = type(available) == "table" and tonumber(available.y) or 0
    local bw = type(available) == "table" and tonumber(available.width) or (context and context.width) or 0
    local bh = type(available) == "table" and tonumber(available.height) or (context and context.height) or 0
    if bw < 8 or bh < 8 then return nil end
    local own = deps.option("display_mode") == "combined"
    if not deps.layout(split, own, bx, by, bw, bh) then return nil end
    split.on = true
    local g = split.game
    vpOut.x, vpOut.y, vpOut.width, vpOut.height = g.x, g.y, g.w, g.h
    return vpOut
  end

  -- the frame, made outside any draw
  function GP.update()
    if not (split.on and up()) then
      held = nil
      return false
    end
    local G = love.graphics
    if not canvas then
      local ok, c = pcall(G.newCanvas, GV.W, GV.H, { dpiscale = 1 })
      if not ok then return false end
      canvas = c
      canvas:setFilter("nearest", "nearest")
    end
    G.push("all")
    G.origin()
    G.setCanvas(canvas)
    G.clear(0, 0, 0, 1)
    local ok, err = pcall(GV.draw, G, current(), held and heldPt or nil)
    G.setCanvas()
    G.pop()
    if not ok then mod.log:warn("the Gear pad failed to draw: %s", tostring(err)) end
    return ok
  end

  -- placed in the Gear's rect: its ground over the rect, the frame fitted, whole pixels when it fits
  function GP.drawWindow()
    rect.on = false
    if not (split.on and canvas and up()) then return end
    local r = split.gear
    if r.w < 8 or r.h < 8 then return end
    local k = min(r.w / GV.W, r.h / GV.H)
    if k >= 1 then k = floor(k * 2) / 2 end
    local w, h = GV.W * k, GV.H * k
    rect.x, rect.y, rect.w, rect.h, rect.k = floor(r.x + (r.w - w) / 2), floor(r.y + (r.h - h) / 2), w, h, k
    local G = love.graphics
    G.push("all")
    G.origin()
    local H = GV.ready()
    local c = H and H.colors and H.colors.partyBg or { 0.1, 0.1, 0.12, 1 }
    G.setColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, 1)
    G.rectangle("fill", r.x, r.y, r.w, r.h)
    G.setColor(1, 1, 1, 1)
    G.draw(canvas, rect.x, rect.y, 0, k, k)
    G.pop()
    rect.on = true
  end

  -- a tap or click (input.pointer, window units): down holds a button, up on it presses it
  function GP.pointer(ev)
    if type(ev) ~= "table" or not rect.on or not up() then return false end
    local x, y = tonumber(ev.x), tonumber(ev.y)
    if not (x and y) then return false end
    local g = split.gear
    if not (x >= g.x and y >= g.y and x < g.x + g.w and y < g.y + g.h) then
      if ev.phase == "released" then held = nil end
      return false
    end
    local cx, cy = (x - rect.x) / rect.k, (y - rect.y) / rect.k
    local r = current()
    local hit = (cx >= 0 and cy >= 0 and cx < GV.W and cy < GV.H) and GV.hit(r, cx, cy) or nil
    local press = deps.raid and deps.raid.secondPress
    if ev.phase == "pressed" then
      held = hit
      heldPt.x, heldPt.y = cx, cy
      if hit and press then press(hit, false) end
    elseif ev.phase == "moved" then
      heldPt.x, heldPt.y = cx, cy
      if held and hit ~= held then held = nil end
    elseif ev.phase == "released" then
      local was = held
      held = nil
      if was and hit == was and press then press(was, true) end
    end
    return true
  end

  return GP
end
