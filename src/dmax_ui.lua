-- Dynamax in the game's own battles, what shows (src/dmax.lua runs it): the move menu, the
-- DYNAMAX button, the giant on the field. Through wraps of the engine's battle screen:
--   Ui.handleInput    R (START too) in the move menu picks Dynamax (or puts it back); the menu then
--                     works on the Max Moves, SELECT's move swap left alone
--   Help.update       FireRed / LeafGreen's Help System leaves R alone while the button shows
--   Anim.launchGeneral  a G-Max field's / binding's vortex look as the cart move of its kind
--   Ui.draw           the move menu showing the Max Moves (their short names); the giant drawn
--                     bigger and red under the scrolling Dynamax pattern, a Gigantamax one as its
--                     form's animated back
--   Ui.sidePic        that form's picture in the Pokemon's place
--   Anim.launchMove   the Dynamax's look plays the Dynamax scene (U.drawScene, main.lua's render.hud;
--                     else the growth and the giant's cry), its end's the shrink
--   Anim.scriptForMove  the two looks: Growth's and Minimize's
--   Anim.tweenHp      the size follows the HP bar's max (so it holds with the animations off)
--   Anim.faintMon     a faint puts it back to its size
--   battle.overlay    the button and the HP box's mark, at the game's 240 x 160
local floor, max, min = math.floor, math.max, math.min
local bottomSeen, bottomFrame = nil, -1  -- (Ui.bottomUIVisible's answer in Ui.draw, and its frame)

return function(mod, deps)
  local Dm = deps.dmax
  local Bosses, Sprites = deps.bosses or {}, deps.sprites or {}
  local T = deps.T or setmetatable({ game = function(s) return s end }, { __call = function(_, s) return s end })
  local U = {
    GROW_S = 0.6,          -- the growth and the shrink
    K = 1.5,               -- how much bigger
    TINT_RGB = { 1, 0.15, 0.35 },   -- the red over a Dynamax Pokemon
    -- its red breathing: from MIN to MAX and back every S seconds, never off (Gigantamax too)
    BREATH = { MIN = 0.14, MAX = 0.42, S = 2.4 },
    GMAX_H = 92,           -- a Gigantamax form's height in the game's pixels
    -- a foe's giant: less bigger (its place near the top of the field), its Gigantamax form lower
    -- (its head kept TOP_MARGIN of the game's pixels under the field's top: grown less when it would
    -- pass it, v.capK from where it was drawn the frame before)
    FOE_K = 1.35, FOE_GMAX_H = 74, TOP_MARGIN = 2,
    ANIM_UNIT_S = 1 / 20,  -- the pack's frame unit (as the raid's)
    BUTTON = { x = 2, y = 98, w = 54, h = 13 },
    TEXT_Y = -1,           -- the word's draw row from the card's top (the small font's glyphs sit low)
    -- the R key beside it (the touch pad's picture, its key cap: 0..1 of the image)
    RKEY = { x = 59, y = 98, w = 22, h = 13 },
    -- a Max Move's red flash: the giant pulsing red, a red wash over the field (FLASH_S long)
    FLASH_S = 0.45, FLASH_COEFF = 0.7, WASH = { 1, 0.12, 0.3, 0.32 },
    -- the red energy shed off a giant (window px, drawn after the frame): RATE motes a second from
    -- points on its outline, each rising RISE of the body's height a second (pushed OUT of its
    -- width outward), swaying SWAY, for LIFE seconds, SIZE of the body's height across (MIN_PX at
    -- least), in one of COLORS; at most MAX at once
    ENERGY = { RATE = 30, RISE = { 0.16, 0.38 }, OUT = 0.06, SWAY = 0.025, LIFE = { 0.7, 1.3 },
      SIZE = { 0.012, 0.028 }, MIN_PX = 1.5, MAX = 240,
      -- (drawn over the battle's light grounds as they are, not added: added light goes white there)
      COLORS = { { 0.95, 0.08, 0.22 }, { 1, 0.3, 0.42 }, { 0.75, 0.02, 0.14 }, { 1, 0.5, 0.6 } } },
    -- red electricity crackling off it: a bolt every EVERY seconds from a point on its outline,
    -- outward LEN of the body's height in SEGS jagged steps (JAG of a step aside), lasting LIFE,
    -- flickering; a red GLOW line under a hot CORE one, WIDTH of the body's height (1 px at least)
    SPARK = { EVERY = { 0.05, 0.18 }, LIFE = { 0.09, 0.18 }, LEN = { 0.14, 0.3 }, SEGS = 6, JAG = 1.0,
      WIDTH = 0.01, MAX = 24, GLOW = { 0.9, 0.02, 0.14 }, GLOW_A = 0.75, CORE = { 1, 0.38, 0.52 } },
    RKEY_SRC = { 0, 0.30, 1, 0.40 },
    -- the button and its R key when the battle draws no bar of its own (Kanto Gear's GEAR views):
    -- across the middle of where the bar would be (its rows TOP..BOTTOM of the 160), drawn at the
    -- window's resolution one screen pixel bigger a pixel than the game's (nearest, every pixel whole)
    BAR = { TOP = 112, BOTTOM = 160 },
    -- with OmniUI's battle deck (src/dmax_ui.lua's OmniUI section): the button's pixel in window
    -- pixels (its deck is laid out in window pixels, not the game's), the mark round a giant's card
    OMNI_N = 2, OMNI_RIM = { 0.93, 0.2, 0.42, 1 }, OMNI_ICON = 18,
    -- the HP box's mark, inside the box: its top level with the HP bar's outline (barTop rows into the
    -- bar's tiles), midway across between the box's left edge (frameLeft into its picture: the
    -- same on every cart, singles and doubles) and the bar's; x / y the bar's place when none is drawn
    MARK = { frameLeft = 9, barTop = 1, x = 24, y = 16, s = 7 },
    DOUBLES_K = 0.8,       -- a giant in a double battle this much smaller (the foes' boxes above it)
    LOOK = { DYNAMAX = 74, UNDYNAMAX = 107 },   -- Growth, Minimize
    -- the Dynamax pattern over a giant (assets/dmax/pattern.png): K pattern texels to a battle
    -- pixel, scrolling left SPEED texels a second, its opacity breathing from MIN to MAX with the
    -- red; the red tint under it TINT_K of its own while it shows
    PATTERN = { ON = true, K = 2.6, SPEED = 34, MIN = 0.32, MAX = 0.55, TINT_K = 0.5 },
    -- the Dynamax scene: each part's length (seconds), in order; BACK the black lifting off the
    -- battle after it; presses before SKIP_AFTER are not a skip
    SCENE = { ON = true, IN = 0.2, SHOW = 0.2, TINT = 0.18, RECALL = 0.24, SLIDE = 0.4, BAND = 0.45,
      SWELL = 0.32, BURST = 0.24, DROP = 0.62, OPEN = 0.2, GROW = 0.6, ROAR = 0.8, HOLD = 0.2, OUT = 0.3,
      BACK = 0.3, SKIP_AFTER = 0.25,
      DROP_HIT = 0.36,     -- the giant ball's landing, this far into the drop
      MON_H = 56, GIANT_H = 132, BASE_Y = 132, -- the stage's sizes, in a 240 x 160 stage
      BG = { 0.16, 0.02, 0.09 }, BG_PINK = { 0.62, 0.07, 0.3 }, PINK = { 1, 0.2, 0.6 },
      OUTLINE = { 0.98, 0.22, 0.38 } },
  }
  Dm.ui = U

  local function req(name)
    local ok, m = pcall(require, name)
    return ok and type(m) == "table" and m or nil
  end
  local E = {}
  local function engine()
    if E.Ui then return E end
    E.Ui = req("src.core.game3.battle.ui")
    E.Anim = req("src.core.game3.battle.anim")
    E.Moves = req("src.core.game3.battle.moves")
    E.Naming = req("src.ui.game3.naming")
    E.Stack = req("src.ui.game3.stack")
    E.State = req("src.core.game3.battle.state")
    E.Battle = req("src.core.game3.battle")
    E.Font = req("src.ui.game3.frlg_font")
    E.Audio = req("src.core.game3.audio")
    E.Pokemon = req("src.core.game3.pokemon")
    E.Se = req("src.core.game3.se_ids")
    E.PartyMenu = req("src.ui.game3.party_menu")
    E.BagMenu = req("src.ui.game3.bag_menu")
    E.Summary = req("src.ui.game3.summary_menu")
    return E
  end

  -- ------- pictures

  local function imageData(path)
    if not (love and love.image and mod.read) then return nil end
    local ok, d = pcall(function()
      local bytes = mod:read(path)
      return bytes and love.image.newImageData(love.filesystem.newFileData(bytes, path:match("[^/]+$")))
    end)
    return ok and d or nil
  end
  local function image(path)
    local d = imageData(path)
    if not d then return nil end
    local ok, img = pcall(love.graphics.newImage, d)
    if not ok then return nil end
    img:setFilter("nearest", "nearest")
    return img
  end
  local icon, iconTried = nil, false
  local function iconImage()
    if not iconTried then iconTried = true icon = image("assets/dmax/icon_dynamax.png") end
    return icon
  end
  -- the engine's own R key cap (its touch pad's picture: the key across the middle of a 256 square)
  local rKey, rKeyTried, rKeyQuad = nil, false, nil
  local function rKeyImage()
    if rKeyTried then return rKey end
    rKeyTried = true
    local ok, img = pcall(love.graphics.newImage, "assets/touch/r.png")
    if not ok or not img then return nil end
    img:setFilter("linear", "linear")
    local w, h = img:getDimensions()
    local K = U.RKEY_SRC
    rKeyQuad = love.graphics.newQuad(K[1] * w, K[2] * h, K[3] * w, K[4] * h, w, h)
    rKey = img
    return rKey
  end

  -- ------- the R key's label: what the player presses for R on what they last pressed with. The
  -- engine's Input (one shared table, the game's `input`) is watched for its presses - a key, a
  -- controller's button / stick / trigger, the touch pad's buttons -, its own work untouched. Before
  -- any press: a phone's touch, a controller when one is plugged in, else the keyboard. The keyboard
  -- shows the key bound to R (a player's own first, then E, then right Ctrl: the engine's keyBindings,
  -- defaults and rebinds together) on a key cap; a controller R for its right shoulder, else the
  -- button bound to R; touch the touch pad's R
  local KEY_SHORT = { escape = "ESC", backspace = "BKSP", ["return"] = "ENTER", kpenter = "ENTER",
    space = "SPACE", rctrl = "RCTRL", lctrl = "LCTRL", rshift = "RSHFT", lshift = "LSHFT",
    ralt = "RALT", lalt = "LALT", tab = "TAB", up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT" }
  local PAD_SHORT = { rightshoulder = "R", leftshoulder = "L", triggerleft = "L2", triggerright = "R2",
    lefttrigger = "L2", righttrigger = "R2", leftstick = "LS", rightstick = "RS", back = "BACK",
    start = "START", guide = "GUIDE", a = "A", b = "B", x = "X", y = "Y",
    dpup = "UP", dpdown = "DOWN", dpleft = "LEFT", dpright = "RIGHT" }
  local DEFAULT_R_KEYS = { e = true, rctrl = true }
  local inputDev, devWatched = nil, false
  local function watchDevices()
    if devWatched then return end
    devWatched = true
    local ok, I = pcall(require, "src.core.Input")
    if not ok or type(I) ~= "table" then return end
    local function wrap(name, dev)
      local f = I[name]
      if type(f) ~= "function" then return end
      I[name] = function(...)
        inputDev = dev
        return f(...)
      end
    end
    wrap("keypressed", "key")
    wrap("gamepadpressed", "pad")
    wrap("joystickpressed", "pad")
    wrap("overlayPressed", "touch")
  end
  U.watchDevices = watchDevices
  local function deviceNow()
    if inputDev then return inputDev end
    if love.system and love.system.getOS then
      local okO, os = pcall(love.system.getOS)
      if okO and (os == "Android" or os == "iOS") then return "touch" end
    end
    if love.joystick and love.joystick.getJoystickCount and love.joystick.getJoystickCount() > 0 then
      return "pad"
    end
    return "key"
  end
  -- (a touch on the screen: the touch pad's R, as a press of its buttons; from U.pointer)
  local function noteTouch(ev)
    if ev.source == "touch" then inputDev = "touch" end
  end
  local function shortName(name, shorts)
    local s = shorts[name]
    if s then return s end
    s = tostring(name):upper()
    return #s > 5 and s:sub(1, 5) or s
  end
  -- the label and whether it is a key cap, kept until the device or the engine's binding tables change
  local rLabel = { dev = nil, keys = nil, pads = nil, text = "R", cap = false, w = 0 }
  local function bindingFor(map, firsts, skip)
    for i = 1, #firsts do
      if map[firsts[i]] == "r" then return firsts[i] end
    end
    local best
    for k, v in pairs(map) do
      if v == "r" and not (skip and skip[k]) and (best == nil or tostring(k) < tostring(best)) then best = k end
    end
    return best
  end
  local R_KEY_ORDER, R_PAD_ORDER = { "e", "rctrl" }, { "rightshoulder" }
  function U.rKeyLabel()
    watchDevices()
    engine()
    local dev = deviceNow()
    local ok, I = pcall(require, "src.core.Input")
    local keys = ok and type(I) == "table" and I.keyBindings or nil
    local pads = ok and type(I) == "table" and I.padBindings or nil
    local L = rLabel
    if L.dev == dev and L.keys == keys and L.pads == pads then return L end
    L.dev, L.keys, L.pads = dev, keys, pads
    L.text, L.cap = "R", false
    if dev == "key" and type(keys) == "table" then
      -- (a key of the player's own bound to R first: a rebind adds to the defaults)
      local k = bindingFor(keys, {}, DEFAULT_R_KEYS) or bindingFor(keys, R_KEY_ORDER)
      if k then L.text, L.cap = shortName(k, KEY_SHORT), true end
    elseif dev == "pad" and type(pads) == "table" then
      local p = bindingFor(pads, R_PAD_ORDER)
      if p then L.text = shortName(p, PAD_SHORT) end
    end
    -- (the cap's width: the R key's own at least, the label and a margin either side)
    local lw = 5 * #L.text
    if E.Font and E.Font.measure then
      local okW, w = pcall(E.Font.measure, L.text, { small = true })
      if okW and tonumber(w) then lw = tonumber(w) end
    end
    L.lw = lw
    L.w = max(U.RKEY.w, lw + (L.cap and 8 or 10))
    return L
  end
  function U.rKeyWidth() return U.rKeyLabel().w end
  -- drivers: the device as if last pressed with ("key" | "pad" | "touch" | nil: none yet)
  function U.setInputDevice(dev) inputDev = dev end

  -- a picture's opaque box (x0, y0, x1, y1, its right and bottom edges past the last pixel) and up
  -- to EDGE_N points on its outline (opaque, a side open), each { u, v } across / down that box
  -- (0..1): where the energy sheds from. From image data over a w x h region at (rx, ry)
  local EDGE_N = 120
  local function opaqueAt(data, rx, ry, w, h, xx, yy)
    if xx < 0 or yy < 0 or xx >= w or yy >= h then return false end
    local _, _, _, al = data:getPixel(rx + xx, ry + yy)
    return al > 0.05
  end
  local function boxAndEdges(data, rx, ry, w, h)
    local x0, y0, x1, y1 = w, h, -1, -1
    local all = {}
    for yy = 0, h - 1 do
      for xx = 0, w - 1 do
        if opaqueAt(data, rx, ry, w, h, xx, yy) then
          if xx < x0 then x0 = xx end
          if yy < y0 then y0 = yy end
          if xx > x1 then x1 = xx end
          if yy > y1 then y1 = yy end
          if not (opaqueAt(data, rx, ry, w, h, xx - 1, yy) and opaqueAt(data, rx, ry, w, h, xx + 1, yy)
              and opaqueAt(data, rx, ry, w, h, xx, yy - 1) and opaqueAt(data, rx, ry, w, h, xx, yy + 1)) then
            all[#all + 1] = xx
            all[#all + 1] = yy
          end
        end
      end
    end
    if x1 < 0 then return 0, 0, w, h, nil end
    local bw, bh = x1 + 1 - x0, y1 + 1 - y0
    local n = #all / 2
    local edges = {}
    local step = math.max(1, n / EDGE_N)
    local i = 1
    while i <= n and #edges < EDGE_N do
      local j = floor(i)
      edges[#edges + 1] = { (all[2 * j - 1] + 0.5 - x0) / bw, (all[2 * j] + 0.5 - y0) / bh }
      i = i + step
    end
    return x0, y0, x1 + 1, y1 + 1, #edges > 0 and edges or nil
  end
  U.imageData, U.image, U.iconImage, U.boxAndEdges = imageData, image, iconImage, boxAndEdges
  -- the same for a picture the game hands out (no image data of its own: drawn once to a canvas
  -- and read back - the update step only, never a draw); kept by picture
  local measured = setmetatable({}, { __mode = "k" })
  function U.measure(img)
    local m = measured[img]
    if m ~= nil then return m or nil end
    local ok, r = pcall(function()
      -- (a picture WoobleView draws from a texture of its own - a sprite mod's full-resolution
      -- frame - is measured on that frame: the low-res stand-in is not what shows)
      local okW, W = pcall(mod.find, mod, "gen3-hd-sprites")
      local wx = okW and type(W) == "table" and W.exports or nil
      local spec = wx and type(wx.tagOf) == "function" and wx.tagOf(img) or nil
      local src, quad = img, nil
      if type(spec) == "table" and spec.texture then src, quad = spec.texture, spec.quad end
      local w, h = src:getDimensions()
      if quad and quad.getViewport then
        local _, _, qw, qh = quad:getViewport()
        w, h = qw, qh
      end
      local c = love.graphics.newCanvas(w, h, { dpiscale = 1 })
      love.graphics.push("all")
      love.graphics.setCanvas(c)
      love.graphics.clear(0, 0, 0, 0)
      love.graphics.setShader()
      love.graphics.setBlendMode("alpha")
      love.graphics.origin()
      love.graphics.setColor(1, 1, 1, 1)
      if quad then love.graphics.draw(src, quad, 0, 0) else love.graphics.draw(src, 0, 0) end
      love.graphics.pop()
      local d = c:newImageData()
      c:release()
      local x0, y0, x1, y1, edges = boxAndEdges(d, 0, 0, w, h)
      d:release()
      -- (onTexture: the box is the full-resolution frame's, not the low-res picture's)
      return { x0, y0, x1, y1, edges = edges, onTexture = src ~= img }
    end)
    measured[img] = ok and r or false
    return ok and r or nil
  end

  -- the pack key of a G-Max move's form (data/raid_bosses.lua gmax; the species' own first)
  local function packKeyOf(gid, species, front)
    local nat = nil
    if E.Pokemon and E.Pokemon.national then
      local ok, n = pcall(E.Pokemon.national, species)
      if ok then nat = n end
    end
    local pick
    for _, key in ipairs(Bosses.ORDER or {}) do
      local rec, sp = Bosses[key], Sprites[key]
      if rec and sp and (front or sp.back) and rec.gmax == gid and (not pick or rec.national == nat) then pick = key end
    end
    return pick
  end

  -- a Gigantamax form's back sheet (the player's) or front sheet (a foe's: the raid boss's own) as
  -- one Image a frame (the engine draws a whole picture), made a frame or two at a time as they are
  -- first wanted; its opaque box from frame 1
  local arts = {}
  function U.artFor(gid, species, shiny, front)
    local id = tostring(gid) .. (shiny and ":s" or "") .. (front and ":f" or "")
    local a = arts[id]
    if a ~= nil then return a or nil end
    engine()
    local key = packKeyOf(gid, species, front)
    local sp = key and Sprites[key]
    local B = sp and (front and sp.cell and { cell = sp.cell, cols = sp.cols or sp.frames, frames = sp.frames } or sp.back)
    if not B then arts[id] = false return nil end
    local path = front and ("assets/bosses/" .. key .. ((shiny and sp.shiny) and "_shiny" or "") .. ".png")
      or ("assets/bosses/backs/" .. key .. ((shiny and sp.shiny) and "_shiny" or "") .. ".png")
    local data = imageData(path)
    if not data then arts[id] = false return nil end
    local x0, y0, x1, y1, edges = boxAndEdges(data, 0, 0, B.cell, B.cell)
    a = { data = data, B = B, key = key, frames = {}, box = { x0, y0, x1, y1 }, edges = edges,
      speed = (sp.speed and sp.speed[1]) or 2, entry = {}, front = front and true or false }
    arts[id] = a
    return a
  end
  local function frameOf(a, i)
    local f = a.frames[i]
    if f then return f end
    local B = a.B
    local c, r = (i - 1) % B.cols, floor((i - 1) / B.cols)
    local ok, img = pcall(function()
      local d = love.image.newImageData(B.cell, B.cell)
      d:paste(a.data, 0, 0, c * B.cell, r * B.cell, B.cell, B.cell)
      local im = love.graphics.newImage(d)
      im:setFilter("nearest", "nearest")
      d:release()
      return im
    end)
    if not ok then return nil end
    a.frames[i] = img
    -- (WoobleView: the frame drawn as the player's battler - at the window's resolution, fitted and
    -- sized as it fits a sprite mod's, its body box reported for the energy it sheds)
    local okW, W = pcall(mod.find, mod, "gen3-hd-sprites")
    local wx = okW and type(W) == "table" and W.exports or nil
    if wx and type(wx.tag) == "function" then
      a.spec = a.spec or { side = a.front and "enemy" or "player", body = { a.box[1], a.box[2], a.box[3], a.box[4] },
        top = a.box[2],
        lowPivot = { (a.box[1] + a.box[3]) / 2, a.box[4] } }
      pcall(wx.tag, img, a.spec)
    end
    return img
  end
  -- the frame to show now: made in order, at most two a call
  local function frameNow(a, now)
    local n = a.B.frames
    local want = floor(now / (a.speed * U.ANIM_UNIT_S)) % n + 1
    if a.frames[want] then return a.frames[want] end
    local made = 0
    for i = 1, n do
      if not a.frames[i] and made < 2 then frameOf(a, i) made = made + 1 end
      if a.frames[want] then return a.frames[want] end
    end
    for i = want, 1, -1 do if a.frames[i] then return a.frames[i] end end
    return a.frames[1]
  end

  -- ------- the giant: its size eased toward what it wants

  local function vis(id) return Dm.vis[id] end
  local function grow(v, want, now)
    if v.want == want then return end
    v.from, v.want, v.t0 = v.k or 1, want, now
  end
  local function stepK(v, now)
    if not v.t0 then v.k = v.want or 1 return v.k end
    local u = min(1, (now - v.t0) / U.GROW_S)
    u = u * u * (3 - 2 * u)
    v.k = (v.from or 1) + ((v.want or 1) - (v.from or 1)) * u
    if u >= 1 then v.t0 = nil end
    return v.k
  end

  -- ------- the Dynamax pattern over a giant (the DBK plugin's): a second pass of its sprite through
  -- PATTERN_SRC, the pattern where the sprite is opaque. Its uniforms are named as the battle's
  -- stat-change pattern's (origin, size, flip, maskTex: the picture's place in the draw's own
  -- pixels), so WoobleView carries it onto the full-resolution frame as it carries that one

  local PATTERN_SRC = [[
extern Image maskTex;
extern vec2 origin;
extern vec2 size;
extern float flip;
extern vec2 scroll;
extern vec2 maskSize;
extern float k;
extern float eva;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
  float a = Texel(tex, tc).a;
  if (a < 0.01) discard;
  vec2 t = tc;
  if (flip > 0.5) t.x = 1.0 - t.x;
  vec2 pos = origin + t * size;
  vec4 p = Texel(maskTex, (pos * k + scroll) / maskSize);
  return vec4(p.rgb, eva * a * p.a * color.a);
}
]]
  local pat = { tried = false, sh = nil, img = nil, sent = false, o = { 0, 0 }, s = { 0, 0 }, sc = { 0, 0 },
    ms = { 1, 1 } }
  local function patternReady()
    if not pat.tried then
      pat.tried = true
      pat.img = image("assets/dmax/pattern.png")
      if pat.img then
        pat.img:setFilter("linear", "linear")
        pat.img:setWrap("repeat", "repeat")
        pat.ms[1], pat.ms[2] = pat.img:getDimensions()
        local ok, sh = pcall(love.graphics.newShader, PATTERN_SRC)
        pat.sh = ok and sh or nil
        if not ok and mod.log then
          mod.log:warn("dynamax: the pattern's shader failed (%s); the giants are tinted red alone", tostring(sh))
        end
      end
    end
    return pat.sh ~= nil and pat.img ~= nil
  end
  U.patternReady = patternReady
  function U.patternImage() return patternReady() and pat.img or nil end
  local function sendPattern(sh, flip, k, eva)
    if not pat.sent then
      pat.sent = true
      sh:send("maskTex", pat.img)
      sh:send("maskSize", pat.ms)
    end
    sh:send("origin", pat.o)
    sh:send("size", pat.s)
    sh:send("flip", flip)
    sh:send("scroll", pat.sc)
    sh:send("k", k)
    sh:send("eva", eva)
  end
  -- the pattern over a picture just drawn by `draw` at (x, y), scaled (sx, sy) about (ox, oy) (a
  -- quad's part of it, when one is given): k pattern texels to one of the draw's pixels, eva its
  -- opacity
  local function patternOver(draw, img, quad, x, y, sx, sy, ox, oy, k, eva, now)
    if eva <= 0.004 or not patternReady() then return end
    local G = love.graphics
    local iw, ih = img:getDimensions()
    local fw, fh, u0, v0 = iw, ih, 0, 0
    if quad then
      local qx, qy, qw, qh = quad:getViewport()
      fw, fh, u0, v0 = qw, qh, qx / iw, qy / ih
    end
    local ax, ay = math.abs(sx), math.abs(sy)
    local left = sx >= 0 and (x - ox * sx) or (x + (fw - ox) * sx)
    local top = sy >= 0 and (y - oy * sy) or (y + (fh - oy) * sy)
    -- (the texture's coordinates run over the quad's part only: the place widened to the whole)
    local w, h = fw * ax, fh * ay
    local tw, th = w * iw / fw, h * ih / fh
    local sh, P = pat.sh, U.PATTERN
    pat.o[1], pat.o[2] = left - u0 * tw, top - v0 * th
    pat.s[1], pat.s[2] = tw, th
    pat.sc[1], pat.sc[2] = (now * P.SPEED) % pat.ms[1], 0
    if not pcall(sendPattern, sh, sx < 0 and 1 or 0, k, eva) then return end
    U.patternDraws = (U.patternDraws or 0) + 1
    local sh0 = G.getShader()
    local r, g, b, a = G.getColor()
    G.setShader(sh)
    G.setColor(1, 1, 1, a)
    if quad then draw(img, quad, x, y, 0, sx, sy, ox, oy) else draw(img, x, y, 0, sx, sy, ox, oy) end
    G.setShader(sh0)
    G.setColor(r, g, b, a)
  end

  -- ------- the move menu on the Max Moves

  local cache = { mon = nil, base = {}, max = {}, saved = {}, power = {} }
  local function activeBattler(st)
    if not st then return nil end
    if st.double then return E.State.battler(st, E.Ui._active or 0) end
    return st.player
  end
  -- the battler whose move menu shows Max Moves now, and those moves (cached by its four)
  local function maxView(st)
    local b = activeBattler(st)
    if not (b and b.mon and b.mon.moves) then return nil end
    local id = E.State.idOf(b)
    if not (b.__mrDmax or Dm.sel[id]) then return nil end
    local mon = b.mon
    local same = cache.mon == mon
    for i = 1, 4 do if cache.base[i] ~= mon.moves[i] then same = false end end
    if not same then
      cache.mon = mon
      for i = 1, 4 do cache.base[i] = mon.moves[i] end
      Dm.maxMovesOf(b, cache.max)
      for i = 1, 4 do
        local mv = mon.moves[i]
        local p = nil
        if mv and mv ~= 0 and mv ~= "" then p = select(2, Dm.maxOf(b, mv)) end
        cache.power[i] = p or false
      end
    end
    return b, cache.max
  end
  local labels = false
  local function swapIn(mon, list)
    for i = 1, 4 do cache.saved[i] = mon.moves[i]; mon.moves[i] = list[i] end
  end
  local function swapOut(mon)
    for i = 1, 4 do mon.moves[i] = cache.saved[i] end
  end
  -- (the move menu, and a doubles move's target after it: both on the Max Moves - one target)
  local function moveMode() return E.Ui._mode == "moves" or E.Ui._mode == "target" end

  -- ------- the Dynamax scene (after the DBK plugin's Dynamax animation, drawn anew): the battle cut
  -- away to the Pokemon on a base, drawn into its ball; the trainer sliding in, the band raised;
  -- the ball swelling pink, a burst, the giant ball slammed down; the giant out of it, a pulse, the
  -- roar. At the window's resolution over the game (main.lua's render.hud), holding the battle's
  -- turn as the engine's own stage tweens do, until it is over or skipped (A, B, a tap)

  local SM = {}   -- each part's start (seconds into the scene); END its last
  do
    local S, t = U.SCENE, 0
    for _, k in ipairs({ "IN", "SHOW", "TINT", "RECALL", "SLIDE", "BAND", "SWELL", "BURST", "DROP", "OPEN", "GROW",
        "ROAR", "HOLD", "OUT" }) do
      SM[k] = t
      t = t + S[k]
    end
    SM.END = t
    SM.LAND = SM.DROP + S.DROP * S.DROP_HIT
  end
  -- its sounds, at a part's start: the game's own (se), and the giant's cry at the roar
  local CUES = {
    { at = "RECALL", se = "SE_BALL_OPEN" },
    { at = "BAND", se = "SE_M_DETECT" },
    { at = "SWELL", se = "SE_M_CHARGE" },
    { at = "BURST", se = "SE_BALL_THROW" },
    { at = "LAND", se = "SE_M_STRENGTH" },
    { at = "OPEN", se = "SE_BALL_OPEN" },
    { at = "GROW", se = "SE_M_MEGA_KICK" },
    { at = "ROAR", se = "SE_M_EXPLOSION", cry = true },
  }
  -- a ball's top colour by its item (Gen 3's numbers: Master 1 .. Premier 12)
  local BALL_RGB = {
    [1] = { 0.55, 0.25, 0.75 }, [2] = { 0.95, 0.8, 0.15 }, [3] = { 0.2, 0.45, 0.95 }, [4] = { 0.9, 0.15, 0.15 },
    [5] = { 0.45, 0.6, 0.25 }, [6] = { 0.2, 0.75, 0.75 }, [7] = { 0.3, 0.6, 0.95 }, [8] = { 0.55, 0.8, 0.2 },
    [9] = { 0.95, 0.5, 0.15 }, [10] = { 0.95, 0.95, 0.95 }, [11] = { 0.15, 0.15, 0.18 }, [12] = { 0.95, 0.95, 0.95 },
  }

  local BOUNCES = { 16, 7, 2.5 }
  local AROUND4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  local AROUND8 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7, 0.7 }, { -0.7, -0.7 }, { 0.7, -0.7 }, { -0.7, 0.7 } }
  local scene = nil
  U.SM, U.CUES, U.BALL_RGB = SM, CUES, BALL_RGB
  U.scenes = 0   -- (drivers: scenes played)
  U.patternDraws = 0   -- (drivers: the pattern's passes)
  function U.sceneOn() return scene ~= nil end
  function U.sceneT() return scene and scene.t or nil end
  function U.sceneFoe() return scene and scene.foe or nil end
  -- (drivers: skip the scene playing)
  function U.skipScene() if scene and not scene.ended then scene.skip = true end end

  local SIL_SRC = [[
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) { return vec4(color.rgb, Texel(tex, tc).a * color.a); }
]]
  local res = { tried = false }
  local function sceneRes()
    if res.tried then return res end
    res.tried = true
    local G = love.graphics
    local ok, sh = pcall(G.newShader, SIL_SRC)
    res.sil = ok and sh or nil
    res.band = image("assets/dmax/dynamax_band.png")
    if res.band then res.band:setFilter("linear", "linear") end
    res.grad = G.newMesh({ { 0, 0, 0, 0, 0, 0, 0, 0.75 }, { 1, 0, 0, 0, 0, 0, 0, 0.75 }, { 1, 1, 0, 0, 0, 0, 0, 0 },
      { 0, 1, 0, 0, 0, 0, 0, 0 } }, "fan", "static")
    patternReady()
    if pat.img then res.bgQuad = G.newQuad(0, 0, 1, 1, pat.ms[1], pat.ms[2]) end
    return res
  end

  -- the pictures, in the update step (a sprite mod's frame is made there, never in a draw): the
  -- Pokemon's own (WoobleView's full-resolution frame when it has one), its giant (a Gigantamax
  -- form's frame), the trainer's back
  local function picOf(img)
    if not img then return nil end
    local P = { img = img, quad = nil, box = nil }
    local okW, W = pcall(mod.find, mod, "gen3-hd-sprites")
    local wx = okW and type(W) == "table" and W.exports or nil
    local spec = wx and type(wx.tagOf) == "function" and wx.tagOf(img) or nil
    if type(spec) == "table" and spec.texture then P.img, P.quad = spec.texture, spec.quad end
    local m = U.measure(img)
    if m and m[3] > m[1] and m[4] > m[2] then
      P.box = { m[1], m[2], m[3], m[4] }
      -- (a stand-in measured on itself while the texture is drawn: its box in the texture's pixels)
      if P.img ~= img and not m.onTexture then
        local fw, fh = P.img:getDimensions()
        if P.quad then local _ _, _, fw, fh = P.quad:getViewport() end
        local iw, ih = img:getDimensions()
        local kx, ky = fw / iw, fh / ih
        P.box[1], P.box[2], P.box[3], P.box[4] = m[1] * kx, m[2] * ky, m[3] * kx, m[4] * ky
      end
    else
      local w, h = P.img:getDimensions()
      if P.quad then local _ _, _, w, h = P.quad:getViewport() end
      P.box = { 0, 0, w, h }
    end
    return P
  end
  local function prepScene(sc)
    local v = sc.v
    if not sc.pic and v.basePic then sc.pic = picOf(v.basePic) end
    if v.art then
      local img = frameNow(v.art, love.timer and love.timer.getTime() or 0)
      if img then
        sc.gpic = sc.gpic or { quad = nil, box = v.art.box }
        sc.gpic.img = img
      end
    end
    -- (a foe's: its trainer's front picture)
    if sc.trainer == nil and sc.foe then
      sc.trainer = false
      local okT, TrainerPic = pcall(require, "src.core.game3.trainer_pic")
      local okF, pic = false, nil
      if okT and TrainerPic and TrainerPic.front and sc.picId ~= nil then okF, pic = pcall(TrainerPic.front, sc.picId) end
      if okF and type(pic) == "table" and pic.image then
        local iw, ih = pic.image:getDimensions()
        sc.trainer = { img = pic.image, quads = { love.graphics.newQuad(0, 0, min(64, iw), min(64, ih), iw, ih) }, n = 1 }
      end
    end
    if sc.trainer == nil then
      sc.trainer = false
      local okT, TrainerPic = pcall(require, "src.core.game3.trainer_pic")
      local okB, strip = false, nil
      if okT and TrainerPic and TrainerPic.back then okB, strip = pcall(TrainerPic.back, sc.gender) end
      if okB and type(strip) == "table" and strip.image then
        local n = tonumber(strip.frames) or 1
        local quads = {}
        for i = 1, n do quads[i] = love.graphics.newQuad(0, (i - 1) * 64, 64, 64, 64, 64 * n) end
        sc.trainer = { img = strip.image, quads = quads, n = n }
      end
    end
  end

  local function playSe(name)
    if E.Audio and E.Audio.playSe and E.Se and E.Se[name] then pcall(E.Audio.playSe, E.Se[name]) end
  end

  U.sceneSes, U.lastSe = 0, nil   -- (drivers: the scene's sounds played, the last one)

  -- (the game's own clock however fast the game runs: its speed-up runs several steps a frame - main's
  -- core.logic_speed wrap holds it at 1x while the scene plays, and a held fast-forward, which no
  -- mod is asked about, is divided out here)
  local gameRef = nil
  local function realDt(dt)
    local fs = gameRef and tonumber(gameRef._frameSpeed) or 1
    return dt / max(1, fs)
  end
  local function stepScene(sc, dt)
    if scene ~= sc then return true end
    sc.t = sc.t + realDt(dt)
    -- (skipped: on to the black at its end, its sounds left unplayed)
    if sc.skip and sc.t < SM.OUT then
      sc.t = SM.OUT
      for i = 1, #CUES do sc.fired[i] = true end
    end
    pcall(prepScene, sc)
    for i, c in ipairs(CUES) do
      if not sc.fired[i] and sc.t >= SM[c.at] then
        sc.fired[i] = true
        playSe(c.se)
        U.sceneSes, U.lastSe = U.sceneSes + 1, c.se
        if c.cry and deps.bigCry and sc.v.species then pcall(deps.bigCry, sc.v.species) end
      end
    end
    return sc.t >= SM.END
  end
  local function endScene(sc)
    sc.ended, sc.back = true, 0
    -- (the giant at its size under the black, the battle going on)
    local v = sc.v
    v.from, v.want, v.k, v.t0 = U.K, U.K, U.K, nil
    if sc.onEnd then pcall(sc.onEnd) end
  end
  -- begun from the Dynamax's look (Anim.launchMove): false when the engine's tasks are not there
  local function startScene(id, v, opts)
    local Anim = E.Anim
    local okT, Task = pcall(require, "src.core.game3.task")
    if not (okT and type(Task) == "table" and Task.spawn and Anim and type(Anim._stageTasks) == "table") then
      return false
    end
    local st = E.Ui and E.Ui._st
    local mon = v.mon
    local sc = { id = id, v = v, t = 0, fired = {}, onEnd = opts.onEnd, foe = v.foe and true or false,
      gender = st and tonumber(st.playerGender) or 0, picId = st and st.trainerPicId,
      ball = BALL_RGB[tonumber(mon and (mon.pokeball or mon.ball)) or 4] or BALL_RGB[4] }
    scene = sc
    U.scenes = U.scenes + 1
    pcall(sceneRes)
    pcall(prepScene, sc)
    Anim._introTweening = (Anim._introTweening or 0) + 1
    local task
    task = Task.spawn(function(_, dt) return stepScene(sc, tonumber(dt) or 1 / 60) end, { onDone = function()
      Anim._stageTasks[task.id] = nil
      Anim._introTweening = max(0, (Anim._introTweening or 1) - 1)
      endScene(sc)
    end })
    Anim._stageTasks[task.id] = true
    sc.taskId = task.id
    return true
  end

  -- a soft glow: rings of light, brightest in the middle (added)
  local function glow(G, x, y, r, cr, cg, cb, a)
    G.setBlendMode("add")
    for i = 8, 1, -1 do
      G.setColor(cr, cg, cb, a * 0.16)
      G.circle("fill", x, y, r * i / 8, 28)
    end
    G.setBlendMode("alpha")
  end
  local function part(t, k) return max(0, min(1, (t - SM[k]) / U.SCENE[k])) end
  local function smooth(u) return u * u * (3 - 2 * u) end
  local function lerp(a, b, u) return a + (b - a) * u end
  -- a picture stood with its opaque box's foot at (cx, foot), h tall: its draw's scale and pivot
  local function standOf(P, h)
    local b = P.box
    local s = h / max(1, b[4] - b[2])
    return s, (b[1] + b[3]) / 2, b[4]
  end
  local function drawPic(P, x, y, s, ox, oy)
    if P.quad then love.graphics.draw(P.img, P.quad, x, y, 0, s, s, ox, oy)
    else love.graphics.draw(P.img, x, y, 0, s, s, ox, oy) end
  end
  -- the picture as one colour (its outline, a flash)
  local function drawSil(P, x, y, s, ox, oy, r, g, b, a)
    if not res.sil or a <= 0 then return end
    local G = love.graphics
    G.setShader(res.sil)
    G.setColor(r, g, b, a)
    drawPic(P, x, y, s, ox, oy)
    G.setShader()
  end

  -- the scene's backdrop: its colour (pink once the giant comes), the dark above, the pattern
  -- drifting faintly, the rays behind the giant
  local function drawBackdrop(G, t, vw, vh, S, X0, Y0)
    local SC = U.SCENE
    local pk = smooth(part(t, "GROW"))
    G.setColor(lerp(SC.BG[1], SC.BG_PINK[1], pk), lerp(SC.BG[2], SC.BG_PINK[2], pk), lerp(SC.BG[3], SC.BG_PINK[3], pk), 1)
    G.rectangle("fill", 0, 0, vw, vh)
    if res.bgQuad and pat.img then
      local k = 1.6 / S
      res.bgQuad:setViewport((t * 60) % pat.ms[1], 0, vw * k, vh * k, pat.ms[1], pat.ms[2])
      G.setColor(1, 1, 1, 0.16 + 0.1 * pk)
      G.draw(pat.img, res.bgQuad, 0, 0, 0, 1 / k, 1 / k)
    end
    if pk > 0 then
      G.setBlendMode("add")
      local cx, cy = X0 + 120 * S, Y0 + 86 * S
      local R = max(vw, vh) * 1.2
      local spin = t * 0.35
      for i = 0, 13 do
        local a0 = spin + i * (2 * math.pi / 14)
        local a1 = a0 + 0.11
        G.setColor(1, 0.35, 0.7, 0.16 * pk)
        G.polygon("fill", cx, cy, cx + math.cos(a0) * R, cy + math.sin(a0) * R, cx + math.cos(a1) * R, cy + math.sin(a1) * R)
      end
      G.setBlendMode("alpha")
    end
    if res.grad then
      G.setColor(1, 1, 1, 1)
      G.draw(res.grad, 0, 0, 0, vw, vh * 0.55)
    end
  end

  function U.drawScene(viewport)
    local sc = scene
    if not sc then return end
    engine()
    if not (E.Battle and E.Battle.isActive and E.Battle.isActive()) then scene = nil return end
    -- (its task gone with the battle's animations reset, unfinished: nothing more of it)
    if not sc.ended and not (E.Anim and E.Anim._stageTasks and E.Anim._stageTasks[sc.taskId]) then
      scene = nil
      return
    end
    local G = love.graphics
    local vw = type(viewport) == "table" and viewport.width or G.getWidth()
    local vh = type(viewport) == "table" and viewport.height or G.getHeight()
    local okV, Viewport = pcall(require, "src.render.GameViewport")
    if okV and type(Viewport) == "table" and Viewport.dimensions then vw, vh = Viewport.dimensions() end
    local SC = U.SCENE
    -- (over: the black lifting off the battle)
    if sc.ended then
      local u = sc.back / SC.BACK
      if u >= 1 then scene = nil return end
      G.setColor(0, 0, 0, 1 - u)
      G.rectangle("fill", 0, 0, vw, vh)
      G.setColor(1, 1, 1, 1)
      return
    end
    U.paintScene(sc, vw, vh)
  end

  -- the scene's picture at sc.t over a window vw x vh (HeartGold's battles draw it too:
  -- src/gen4/dynamax_look.lua): sc = { t, foe, ball = { r, g, b }, pic, gpic = { img, quad, box },
  -- trainer = { img, quads, n, ox, oy } }
  function U.paintScene(sc, vw, vh)
    local G = love.graphics
    local SC = U.SCENE
    sceneRes()
    local t = sc.t
    -- (the black coming down over the battle)
    if t < SM.SHOW then
      G.setColor(0, 0, 0, min(1, t / SC.IN))
      G.rectangle("fill", 0, 0, vw, vh)
      G.setColor(1, 1, 1, 1)
      return
    end
    local S = min(vw / 240, vh / 160)
    local X0, Y0 = (vw - 240 * S) / 2, (vh - 160 * S) / 2
    drawBackdrop(G, t, vw, vh, S, X0, Y0)
    -- (the shakes: the landing's, then the roar's six)
    local shx, shy = 0, 0
    local lu = (t - SM.LAND) / 0.3
    if lu >= 0 and lu < 1 then shy = math.sin(lu * 40) * 4 * (1 - lu) end
    local ru = part(t, "ROAR")
    if ru > 0 and ru < 1 then
      shy = shy + math.sin(ru * 6 * 2 * math.pi) * 5 * (1 - ru)
      shx = math.sin(ru * 6 * 2 * math.pi + 1.3) * 2 * (1 - ru)
    end
    G.push()
    G.translate(X0 + shx * S, Y0 + shy * S)
    G.scale(S)
    local by = SC.BASE_Y
    -- (a foe's scene mirrored: its trainer in from the right, the ball held on its left)
    local side = sc.foe and -1 or 1
    local function mx(x) return sc.foe and (240 - x) or x end
    local bu = part(t, "BURST")
    local du, ou, gu = part(t, "DROP"), part(t, "OPEN"), part(t, "GROW")
    -- the base: there from the start, rushing past at the burst, back for the ball's landing, gone
    -- as the giant comes
    local baseA, baseK, baseDx, baseDy = 1, 1, 0, 0
    if t >= SM.BURST and t < SM.DROP then
      local e = bu * bu
      baseK, baseDx, baseDy, baseA = 1 + 5 * e, -150 * e * side, 140 * e, 1 - bu
    elseif t >= SM.DROP then
      baseA = min(1, du * 3) * (1 - ou)
    end
    if baseA > 0 then
      G.push()
      G.translate(120 + baseDx, by + baseDy)
      G.scale(baseK)
      G.setColor(0.08, 0.02, 0.06, 0.85 * baseA)
      G.ellipse("fill", 0, 0, 58, 12, 40)
      G.setLineWidth(1.5)
      G.setColor(1, 0.3, 0.6, 0.8 * baseA)
      G.ellipse("line", 0, 0, 58, 12, 40)
      G.setColor(1, 0.5, 0.75, 0.25 * baseA)
      G.ellipse("fill", 0, -1, 40, 7, 32)
      G.setLineWidth(1)
      G.pop()
    end
    -- the Pokemon on the base, turning pink, drawn into its ball
    local P = sc.pic
    local ballX, ballY, ballR, ballOpen, ballD, ballA, ballBright = 120, by - 8, 6, 0, 0, 0, 0
    if P and t < SM.SLIDE then
      local s, ox, oy = standOf(P, SC.MON_H)
      local rc = smooth(part(t, "RECALL"))
      local k = 1 - rc
      local x, y = lerp(120, ballX, rc), lerp(by, ballY + 4, rc)
      if k > 0.02 then
        G.setColor(1, 1, 1, 1 - rc * 0.5)
        drawPic(P, x, y, s * k, ox, oy)
        drawSil(P, x, y, s * k, ox, oy, SC.PINK[1], 0.55, 0.85, 0.75 * part(t, "TINT"))
      end
      if rc > 0 and rc < 1 then glow(G, ballX, ballY - 3, 22 * (1 - rc) + 6, 1, 0.3, 0.6, 0.5 * (1 - rc * rc)) end
    end
    -- the trainer: in from the left, the band raised over the head
    local tr = sc.trainer
    if tr and t >= SM.SLIDE and t < SM.DROP then
      local su = smooth(part(t, "SLIDE"))
      local tx, ty, tk, ta = mx(lerp(-40, 92, su)), by + 8, 1, 1
      if t >= SM.BURST then
        local e = bu * bu
        tx, ty, tk, ta = mx(92 - 170 * e), by + 8 + 120 * e, 1 + 4 * e, 1 - bu
      end
      local f = (t >= SM.BAND) and min(tr.n, 2) or 1
      G.setColor(1, 1, 1, ta)
      G.draw(tr.img, tr.quads[f], tx, ty, 0, tk, tk, tr.ox or 32, tr.oy or 64)
      -- the band over the head, outlined white, a glow behind it
      local bdu = part(t, "BAND")
      if res.band and bdu > 0 and t < SM.BURST then
        local bh = 22
        local bs = bh / res.band:getHeight()
        local bx, byy = tx, ty - 62 - 14 * smooth(bdu)
        local a = min(1, bdu * 2.5)
        glow(G, bx, byy, 20, 1, 0.35, 0.7, 0.45 * a)
        if res.sil then
          G.setShader(res.sil)
          G.setColor(1, 1, 1, a)
          for _, d in ipairs(AROUND4) do
            G.draw(res.band, bx + d[1], byy + d[2], 0, bs, bs, res.band:getWidth() / 2, res.band:getHeight() / 2)
          end
          G.setShader()
        end
        G.setColor(1, 1, 1, a)
        G.draw(res.band, bx, byy, 0, bs, bs, res.band:getWidth() / 2, res.band:getHeight() / 2)
      end
    end
    -- the ball: opened for the recall, held up by the trainer, swelling pink; the giant ball dropped
    -- onto the base, bouncing, opened
    if t >= SM.RECALL and t < SM.BURST then
      ballA = 1
      local rc = part(t, "RECALL")
      ballOpen = rc < 0.8 and 0.55 or 0.55 * (1 - (rc - 0.8) / 0.2)
      local su = smooth(part(t, "SLIDE"))
      ballX, ballY = lerp(ballX, mx(150), su), lerp(ballY, by - 40, su) + math.sin(t * 6) * 1.5 * su
      local sw = smooth(part(t, "SWELL"))
      ballR = lerp(6, 10, sw)
      ballD, ballBright = sw, 0.25 * sw
    elseif t >= SM.DROP and t < SM.GROW + U.SCENE.GROW * 0.45 then
      local hit = SC.DROP_HIT
      ballR, ballD, ballA = 15, 1, 1
      ballX = 120
      local ground = by - 15
      if du < hit then
        local u = du / hit
        ballY = lerp(-30, ground, u * u)
      else
        -- (three bounces, each lower)
        local u = (du - hit) / (1 - hit)
        local seg = u * 3
        local i = math.floor(seg)
        local f = seg - i
        local hgt = BOUNCES[min(3, i + 1)]
        ballY = ground - hgt * 4 * f * (1 - f)
        if du >= 1 then ballY = ground end
      end
      ballOpen = smooth(ou)
      ballBright = 0.12 * ou
      if gu > 0 then ballA = 1 - gu / 0.45 end
    end
    -- (the giant's shadow under all of it)
    local gpic = sc.gpic or P
    if gu > 0 and gpic then
      G.setColor(0, 0, 0, 0.4 * gu)
      G.ellipse("fill", 120, 152, 72 * smooth(gu), 12 * smooth(gu), 40)
    end
    if ballA > 0 then
      local Fx = deps.fx and deps.fx()
      local wx, wy = G.transformPoint(ballX, ballY)
      local wr = ballR * S
      G.push()
      G.origin()
      if Fx and Fx.drawBall then
        sc.o = sc.o or {}
        local o = sc.o
        o.dyna, o.open, o.rgb, o.now, o.bright, o.alpha = ballD, ballOpen, sc.ball, t, ballBright, ballA
        o.lean, o.phi, o.spin, o.button = 0, 0, 0, ballD
        o.inner = t >= SM.OPEN and 1 or 0
        pcall(Fx.drawBall, G, wx, wy, wr, o)
      else
        G.setColor(lerp(sc.ball[1], 1, ballD), lerp(sc.ball[2], 0.35, ballD), lerp(sc.ball[3], 0.75, ballD), ballA)
        G.circle("fill", wx, wy, wr, 24)
      end
      -- (the recall: its open mouth filled with the light drawing the Pokemon in - layers of it,
      -- brightest at the middle - so the inside never shows dark)
      if ballOpen > 0.05 and t < SM.SLIDE then
        local a = min(1, ballOpen / 0.55) * ballA
        local mx0, my0 = wx, wy - wr * 0.32
        G.setBlendMode("add")
        for i = 4, 1, -1 do
          local f = i / 4
          G.setColor(1, 0.35 + 0.3 * (1 - f), 0.65 + 0.2 * (1 - f), 0.38 * a)
          G.ellipse("fill", mx0, my0, wr * 0.9 * f, wr * 0.52 * f, 28)
        end
        G.setBlendMode("alpha")
        glow(G, mx0, my0, wr * 1.6, 1, 0.3, 0.6, 0.35 * a)
      end
      -- (the light out of it as it opens)
      if ballOpen > 0.05 and t >= SM.OPEN then
        G.setBlendMode("add")
        local light = Fx and Fx.glow
        if light then
          light(G, wx, wy - wr * 0.4, wr * (2 + 2.4 * ballOpen), 1, 0.45, 0.75, 0.9 * ballOpen * ballA)
        end
        G.setBlendMode("alpha")
      end
      G.pop()
    end
    -- the burst's flash
    if bu > 0 and t < SM.DROP then
      G.setColor(SC.PINK[1], SC.PINK[2], SC.PINK[3], 0.85 * (1 - bu))
      G.rectangle("fill", -X0 / S - 4, -Y0 / S - 4, vw / S + 8, vh / S + 8)
    end
    -- the giant: up out of the ball, outlined red at the roar, a white flash, the pattern over it
    if gu > 0 and gpic then
      local e = 1 - (1 - gu) * (1 - gu)
      local s0, ox, oy = standOf(gpic, SC.GIANT_H)
      local s = s0 * lerp(0.06, 1, e)
      local x, y = 120, lerp(by - 15, 158, e)
      local ol = min(1, ru / 0.15)
      if ol > 0 then
        local O = SC.OUTLINE
        for _, d in ipairs(AROUND8) do
          drawSil(gpic, x + d[1], y + d[2], s, ox, oy, O[1], O[2], O[3], ol)
        end
      end
      G.setColor(1, 1, 1, min(1, gu * 4))
      drawPic(gpic, x, y, s, ox, oy)
      drawSil(gpic, x, y, s, ox, oy, 1, 0.45, 0.65, 0.35)
      pcall(patternOver, G.draw, gpic.img, gpic.quad, x, y, s, s, ox, oy, U.PATTERN.K, 0.5 * min(1, gu * 2), t)
      if ru > 0 then drawSil(gpic, x, y, s, ox, oy, 1, 1, 1, max(0, 1 - ru / 0.25)) end
    end
    -- the roar: a pulse racing out, the field flickering pink
    if ru > 0 and ru < 1 then
      local pu = min(1, ru / 0.45)
      G.setLineWidth(lerp(8, 1, pu))
      G.setColor(1, 0.5, 0.8, 0.9 * (1 - pu))
      G.circle("line", 120, 90, lerp(12, 230, pu), 64)
      G.setLineWidth(1)
      G.setColor(SC.PINK[1], SC.PINK[2], SC.PINK[3], 0.22 * (1 - ru) * (0.5 + 0.5 * math.sin(ru * 40)))
      G.rectangle("fill", -X0 / S - 4, -Y0 / S - 4, vw / S + 8, vh / S + 8)
    end
    G.pop()
    -- (the black lifting off the scene, and coming down again at its end)
    local black = 0
    if t < SM.TINT then black = 1 - (t - SM.SHOW) / SC.SHOW end
    if t >= SM.OUT then black = (t - SM.OUT) / SC.OUT end
    if black > 0 then
      G.setColor(0, 0, 0, min(1, black))
      G.rectangle("fill", 0, 0, vw, vh)
    end
    G.setColor(1, 1, 1, 1)
  end

  -- ------- the wraps

  function U.install()
    for k in pairs(E) do E[k] = nil end
    engine()
    watchDevices()
    local Ui, Anim, Moves = E.Ui, E.Anim, E.Moves
    if not (Ui and Anim and Moves) then return false end
    if Ui.__mrDmax then return true end
    Ui.__mrDmax = true

    -- the short names in the move menu
    local displayName = Moves.displayName
    Moves.displayName = function(mv, ...)
      if labels then
        local row = Dm.byNum[tonumber(mv) or -1]
        if row then return row.label end
      end
      return displayName(mv, ...)
    end

    -- R (or START) picks Dynamax in the move menu; the menu then works on the Max Moves
    local handleInput = Ui.handleInput
    Ui.handleInput = function(input, ...)
      local st = Ui._st
      if not (st and st.__mr and st.__mr.allowed and input and moveMode()) then return handleInput(input, ...) end
      local b = activeBattler(st)
      local id = b and E.State.idOf(b)
      if b and not b.__mrDmax and E.Ui._mode == "moves" and not U.dexDrives() and (input:wasPressed("start") or input:wasPressed("r")) then
        if U.toggleDynamax() then return true end
        return handleInput(input, ...)
      end
      local vb, list = maxView(st)
      if not vb then return handleInput(input, ...) end
      if input:wasPressed("select") then return true end
      swapIn(vb.mon, list)
      local ok, r = pcall(handleInput, input, ...)
      swapOut(vb.mon)
      if not ok then error(r, 0) end
      -- (backed out of the move menu: Dynamax picked no more)
      if not vb.__mrDmax and E.Ui._mode == "menu" then Dm.sel[id] = nil end
      return r
    end

    -- the move menu on the Max Moves; the giant's size, colour and form
    local draw = Ui.draw
    local drawing = false
    local sidePic = Ui.sidePic
    local now = 0
    -- (the picture each giant is drawn with this frame: its form's, or its own - noted so the draw
    -- that places it is known, for the energy it sheds)
    Ui.sidePic = function(back, ign, picSp, form, shiny, personality, mon, ...)
      if drawing and mon then
        for _, v in pairs(Dm.vis) do
          if v.mon == mon and (v.k or 1) > 1.01 then
            if v.art and (v.art.front == not back) and v.k > 1 + (U.K - 1) * 0.5 then
              local img = frameNow(v.art, now)
              if img then
                v.art.entry.image = img
                v.picImg, v.picArt = img, true
                return v.art.entry
              end
            end
            local entry = sidePic(back, ign, picSp, form, shiny, personality, mon, ...)
            v.picImg, v.picArt = entry and entry.image or nil, false
            v.basePic = v.picImg
            return entry
          end
        end
        -- (its own picture before it grows: the Dynamax scene's)
        for _, v in pairs(Dm.vis) do
          if v.mon == mon then
            local entry = sidePic(back, ign, picSp, form, shiny, personality, mon, ...)
            v.basePic = entry and entry.image or v.basePic
            return entry
          end
        end
      end
      return sidePic(back, ign, picSp, form, shiny, personality, mon, ...)
    end
    -- the draw that places a giant's picture: its box on the battle's canvas, through the transform
    -- (a shake, a lunge) - where the energy sheds from when WoobleView doesn't say where it drew it
    local catching, frameNo = false, 0
    local realDraw = nil
    local function noteDraw(v, img, x, y, sx, sy, ox, oy)
      local iw, ih = img:getDimensions()
      local bx0, by0, bx1, by1 = 0, 0, iw, ih
      if v.picArt and v.art then
        bx0, by0, bx1, by1 = v.art.box[1], v.art.box[2], v.art.box[3], v.art.box[4]
      elseif v.picBox and v.picBoxOf == img and not v.picBox.onTexture then
        bx0, by0, bx1, by1 = v.picBox[1], v.picBox[2], v.picBox[3], v.picBox[4]
      end
      local G = love.graphics
      local ax, ay = G.transformPoint(x + (bx0 - ox) * sx, y + (by0 - oy) * sy)
      local bx, by = G.transformPoint(x + (bx1 - ox) * sx, y + (by1 - oy) * sy)
      local r = v.nat or {}
      v.nat = r
      r[1], r[2], r[3], r[4] = min(ax, bx), min(ay, by), max(ax, bx), max(ay, by)
      v.natFrame = frameNo
    end
    local function catcher(img, x, y, rot, sx, sy, ox, oy, ...)
      realDraw(img, x, y, rot, sx, sy, ox, oy, ...)
      if catching and type(x) == "number" then
        for _, v in pairs(Dm.vis) do
          if v.picImg ~= nil and v.picImg == img then
            local nsx, nox, noy = tonumber(sx) or 1, tonumber(ox) or 0, tonumber(oy) or 0
            local nsy = tonumber(sy) or nsx
            pcall(noteDraw, v, img, x, y, nsx, nsy, nox, noy)
            -- (the Dynamax pattern over it, as drawn; not turned)
            if (v.patA or 0) > 0 and (tonumber(rot) or 0) == 0 then
              pcall(patternOver, realDraw, img, nil, x, y, nsx, nsy, nox, noy, U.PATTERN.K, v.patA, now)
            end
          end
        end
      end
    end
    function U.frameNo() return frameNo end
    -- (whether the battle draws its bar: Ui.draw asks it once a frame - each ask runs every mod's
    -- battle.bottom_ui_visible hook, ~1 KB of garbage -, so its answer is kept for the button's
    -- place that frame: U.bottomShown)
    local bottomAsk = Ui.bottomUIVisible
    if type(bottomAsk) == "function" then
      Ui.bottomUIVisible = function(...)
        local v = bottomAsk(...)
        if select("#", ...) == 0 then bottomSeen, bottomFrame = v, frameNo end
        return v
      end
    end
    local saved = {}
    -- (WoobleView told how each giant is drawn - exports.giant: its camera fits it at that size,
    -- its feet where its own picture's stand)
    local wvGiant = nil
    local function giantTo(id, info)
      if wvGiant == nil then
        local okW, W = pcall(mod.find, mod, "gen3-hd-sprites")
        local wx = okW and type(W) == "table" and W.exports or nil
        wvGiant = wx and type(wx.giant) == "function" and wx.giant or false
      end
      if wvGiant then pcall(wvGiant, id, info) end
    end
    -- (the battle's records going: every giant WoobleView was told of let go)
    function U.dropGiants()
      for id, v in pairs(Dm.vis) do
        if v.wv and v.wv.on then
          v.wv.on = false
          giantTo(id, nil)
        end
      end
    end
    Ui.draw = function(w, h, ...)
      local st = Ui._st
      if not (st and st.__mr and st.__mr.allowed) then return draw(w, h, ...) end
      now = love.timer and love.timer.getTime() or 0
      frameNo = frameNo + 1
      -- (the giants: size, red, the form's offsets; put back after the draw)
      local n = 0
      local dk = st.double and U.DOUBLES_K or 1
      local any = false
      for id, v in pairs(Dm.vis) do
        -- (its look only while its own Pokemon holds that place: another sent in there is its own size)
        local hb = v.mon and E.State and E.State.battler(st, id)
        if hb and hb.mon and hb.mon ~= v.mon and (v.want or 1) > 1 then v.want, v.k, v.t0 = 1, 1, nil end
        local k0 = stepK(v, now)
        v.patA = 0
        if k0 > 1.01 then any = true end
        local kmax = v.foe and U.FOE_K or U.K
        local cap = v.foe and (v.capK or 1) or 1
        local k = max(1, (1 + (k0 - 1) / (U.K - 1) * (kmax - 1) * dk) * cap)
        local p = k0 ~= 1 and Anim.present(id)
        if not p and v.wv and v.wv.on then
          v.wv.on = false
          giantTo(id, nil)
        end
        if p then
          local gi = v.wv or { on = false }
          v.wv = gi
          n = n + 1
          local s = saved[n] or {}
          saved[n] = s
          s.p, s.sx, s.sy, s.ox, s.oy, s.bc, s.bcol = p, p.sx, p.sy, p.ox, p.oy, p.blendCoeff, p.blendColor
          local gm = v.art and k0 > 1 + (U.K - 1) * 0.5
          if gm then
            local A = v.art
            local hgt = max(1, A.box[4] - A.box[2])
            local sc = (v.foe and U.FOE_GMAX_H or U.GMAX_H) * dk / hgt * (k0 / U.K) * cap
            local bx = (A.box[1] + A.box[3]) / 2
            p.sx, p.sy = (p.sx or 1) * sc, (p.sy or 1) * sc
            p.ox = (p.ox or 0) - (bx - 32) * sc
            p.oy = (p.oy or 0) + 32 - (A.box[4] - 32) * sc
            gi.scale, gi.dx, gi.dy, gi.image = sc, -(bx - 32) * sc, 32 - (A.box[4] - 32) * sc, frameNow(A, now)
          else
            p.sx, p.sy = (p.sx or 1) * k, (p.sy or 1) * k
            p.oy = (p.oy or 0) - 32 * (k - 1)
            gi.scale, gi.dx, gi.dy, gi.image = k, 0, -32 * (k - 1), nil
          end
          gi.grow = max(0, min(1, (k0 - 1) / (U.K - 1)))
          gi.on = true
          giantTo(id, gi)
          -- (red that breathes, never off, as it grows; a blend the battle itself set - a hit's
          -- flash, a status - is left alone)
          -- (with the Dynamax pattern over it, breathing with the red, the red under it lighter)
          if (tonumber(p.blendCoeff) or 0) <= 0 then
            local B, P = U.BREATH, U.PATTERN
            local wave = 0.5 + 0.5 * math.sin(now * 2 * math.pi / B.S)
            local grown = min(1, (k0 - 1) / (U.K - 1))
            local patOn = P.ON and pat.sh ~= nil and pat.img ~= nil
            p.blendCoeff = (B.MIN + (B.MAX - B.MIN) * wave) * grown * (patOn and P.TINT_K or 1)
            p.blendColor = U.TINT_RGB
            if patOn then v.patA = (P.MIN + (P.MAX - P.MIN) * wave) * grown end
          end
          -- (a Max Move: the giant pulses red as it strikes, its form too, the pattern giving way)
          local fu = v.flashT and (now - v.flashT) / U.FLASH_S
          if fu and fu < 1 then
            p.blendCoeff = U.FLASH_COEFF * (1 - fu) * (0.6 + 0.4 * math.cos(fu * 18))
            p.blendColor = U.TINT_RGB
            v.patA = v.patA * fu
          end
        end
      end
      local vb, list = nil, nil
      if moveMode() then vb, list = maxView(st) end
      drawing = true
      if vb then swapIn(vb.mon, list) labels = true end
      local G = love.graphics
      if any then
        realDraw = G.draw
        catching = true
        G.draw = catcher
      end
      local ok, r = pcall(draw, w, h, ...)
      if any then
        G.draw = realDraw
        catching = false
      end
      if vb then swapOut(vb.mon) labels = false end
      drawing = false
      -- (a foe's giant past the field's top: its growth held to fit, from this frame's draw)
      if any then
        for _, v in pairs(Dm.vis) do
          if v.foe and v.natFrame == frameNo and v.nat and (v.k or 1) > 1.01 then
            local top, foot = v.nat[2], v.nat[4]
            local h = foot - top
            if h > 4 then
              local M = U.TOP_MARGIN
              local want = (v.capK or 1) * (foot - M) / h
              if top < M or ((v.capK or 1) < 1 and top > M + 1) then v.capK = max(0.3, min(1, want)) end
            end
          end
        end
      end
      for i = n, 1, -1 do
        local s = saved[i]
        local p = s.p
        p.sx, p.sy, p.ox, p.oy, p.blendCoeff, p.blendColor = s.sx, s.sy, s.ox, s.oy, s.bc, s.bcol
        s.p = nil
      end
      if not ok then error(r, 0) end
      return r
    end

    -- the two looks: Growth's for the Dynamax, Minimize's for its end
    local scriptFor = Anim.scriptForMove
    Anim.scriptForMove = function(moveId, ...)
      local row = Dm.byNum[tonumber(moveId) or -1]
      if row and row.internal then return scriptFor(U.LOOK[row.key] or 74, ...) end
      return scriptFor(moveId, ...)
    end
    -- the Dynamax's look starts the growth and the giant's cry; its end's look the shrink
    local launch = Anim.launchMove
    Anim.launchMove = function(moveId, opts, ...)
      local row = Dm.byNum[tonumber(moveId) or -1]
      if row and row.internal and type(opts) == "table" then
        local id = opts.attackerId
        local v = id ~= nil and Dm.vis[id]
        local t = love.timer and love.timer.getTime() or 0
        if v and row.key == "DYNAMAX" then
          -- (the Dynamax scene, holding the battle until it is over; else Growth's look)
          if U.SCENE.ON and not scene then
            local okS, began = pcall(startScene, id, v, opts)
            if okS and began then return nil end
          end
          grow(v, U.K, t)
          if deps.bigCry and v.species then pcall(deps.bigCry, v.species) end
        elseif v and row.key == "UNDYNAMAX" then
          grow(v, 1, t)
        end
      elseif type(opts) == "table" and opts.attackerId ~= nil and not opts.miss then
        -- (a Dynamaxed Pokemon's move - a Max Move, drawn as its base move: the red flash with it)
        local v = Dm.vis[opts.attackerId]
        if v and (v.want or 1) > 1 then
          local t = love.timer and love.timer.getTime() or 0
          v.flashT, U.washT = t, t
        end
      end
      return launch(moveId, opts, ...)
    end
    -- the size follows the HP bar's max: the Dynamax max, or the base one
    local tween = Anim.tweenHp
    Anim.tweenHp = function(id, from, to, maxHp, ...)
      local v = Dm.vis[id]
      if v and maxHp then
        local t = love.timer and love.timer.getTime() or 0
        if maxHp == v.dynMax then grow(v, U.K, t) elseif maxHp == v.baseMax then grow(v, 1, t) end
      end
      return tween(id, from, to, maxHp, ...)
    end
    -- the trapped-in-a-vortex look takes the trapping move's number: a G-Max one's (Centiferno,
    -- Sandblast: their binding is the engine's) shown as the cart move of its kind
    local launchGeneral = Anim.launchGeneral
    if launchGeneral then
      Anim.launchGeneral = function(name, opts, ...)
        if name == "TURN_TRAP" and type(opts) == "table" then
          local row = Dm.byNum[tonumber(opts.animArg) or -1]
          local look = row and Dm.data and Dm.data.TRAP_LOOK[row.key]
          if look then
            opts.animArg = look
            if type(opts.ctx) == "table" then opts.ctx.animArg = look end
          end
        end
        return launchGeneral(name, opts, ...)
      end
    end
    -- FireRed / LeafGreen open their Help System on L or R: while the DYNAMAX button shows, R is its
    -- (L still opens the Help)
    local okH, Help = pcall(require, "src.ui.game3.help_system")
    if okH and type(Help) == "table" and type(Help.update) == "function" and not Help.__mrDmax then
      Help.__mrDmax = true
      local helpUpdate = Help.update
      Help.update = function(game, ...)
        local input = type(game) == "table" and game.input or nil
        if not Help.open and input and input.wasPressed and input:wasPressed("r") and not input:wasPressed("l")
            and U.buttonShown() then
          return false
        end
        return helpUpdate(game, ...)
      end
    end

    -- (the update step: a giant's own picture measured, once a picture: its box and outline)
    local Battle = E.Battle
    if Battle and type(Battle.update) == "function" and not Battle.__mrDmaxUi then
      Battle.__mrDmaxUi = true
      local update = Battle.update
      -- (a press made for the battle - src/dmax_pad.lua's taps: the button reads as pressed for
      -- this one update, every other read the real input's)
      local proxyKey, proxyReal = nil, nil
      local proxy = setmetatable({}, { __index = function(_, k)
        local v = proxyReal and proxyReal[k]
        if k == "wasPressed" then
          return function(_, key) return key == proxyKey or (v ~= nil and v(proxyReal, key)) or false end
        end
        if type(v) == "function" then return function(_, ...) return v(proxyReal, ...) end end
        return v
      end })
      Battle.update = function(dt, game, ...)
        local key = U.pending
        U.pending = nil
        if key and type(game) == "table" and type(game.input) == "table" then
          proxyKey, proxyReal = key, game.input
          game.input = proxy
          local ok, a, b = pcall(Battle.update, dt, game, ...)
          game.input = proxyReal
          proxyKey, proxyReal = nil, nil
          if not ok then error(a, 0) end
          return a, b
        end
        local sc = scene
        -- (the black lifting off after it, on the game's clock)
        gameRef = type(game) == "table" and game or gameRef
        if sc and sc.ended then sc.back = sc.back + realDt(tonumber(dt) or 1 / 60) end
        if sc and not sc.ended and sc.t > U.SCENE.SKIP_AFTER then
          local input = type(game) == "table" and game.input or nil
          if input and input.wasPressed and (input:wasPressed("a") or input:wasPressed("b")) then sc.skip = true end
        end
        local a, b = update(dt, game, ...)
        for _, v in pairs(Dm.vis) do
          local img = v.picImg
          if img and not v.picArt and v.picBoxOf ~= img then
            v.picBox, v.picBoxOf = U.measure(img), img
          end
        end
        -- (the Max Move pad in Kanto Gear's place: its state, its second screen)
        if U.padStep then pcall(U.padStep) end
        return a, b
      end
    end

    local faint = Anim.faintMon
    if faint then
      Anim.faintMon = function(id, ...)
        local v = Dm.vis[id]
        if v then v.want, v.k, v.t0 = 1, 1, nil end
        return faint(id, ...)
      end
    end

    -- the giant's mark on its HP box: the box's top left noted as the engine draws it (only inside
    -- Healthbox.draw, as the National Dex's type badges), the mark drawn at its top right after it
    local Chrome = req("src.ui.game3.battle_chrome")
    local Healthbox = req("src.core.game3.battle.healthbox")
    if Chrome and Healthbox and type(Healthbox.draw) == "function" then
      local inside, boxX, boxY, barX, barY = 0, nil, nil, nil, nil
      local function note(x, y) if inside > 0 then boxX, boxY = x, y end end
      -- (and its HP bar: the mark sits beside it)
      local dbar = Chrome.drawHpBar
      if type(dbar) == "function" then
        Chrome.drawHpBar = function(x, y, ...)
          if inside > 0 and barX == nil then barX, barY = x, y end
          return dbar(x, y, ...)
        end
      end
      local dp, dd = Chrome.drawPlayerBox, Chrome.drawDoublesBox
      local de = Chrome.drawEnemyBox
      if type(dp) == "function" then
        Chrome.drawPlayerBox = function(x, y, ...) note(x, y) return dp(x, y, ...) end
      end
      if type(de) == "function" then
        Chrome.drawEnemyBox = function(x, y, ...) note(x, y) return de(x, y, ...) end
      end
      if type(dd) == "function" then
        Chrome.drawDoublesBox = function(isPlayer, x, y, ...)
          note(x, y)
          return dd(isPlayer, x, y, ...)
        end
      end
      -- (the mark while it is drawn giant: the battle may already have ended its Dynamax - a faint
      -- worked out before its blow plays - while it still shows)
      local function shownGiant(b)
        if b.__mrDmax then return true end
        local okI, id = pcall(E.State.idOf, b)
        local v = okI and id ~= nil and Dm.vis[id]
        return v and (v.k or 1) > 1.01 or false
      end
      U.shownGiant = shownGiant
      local hdraw = Healthbox.draw
      Healthbox.draw = function(side, battler, o, ...)
        inside = inside + 1
        boxX, barX, barY = nil, nil, nil
        local ok, a, b2 = pcall(hdraw, side, battler, o, ...)
        inside = inside - 1
        if not ok then error(a, 0) end
        if inside == 0 and boxX and type(battler) == "table" and shownGiant(battler) then
          local img = iconImage()
          if img then
            love.graphics.setColor(1, 1, 1, 1)
            local M = U.MARK
            -- (its top level with the HP bar's; across, midway between the box's left edge and the
            -- bar's; without a bar drawn - HP as text - where the bar would be)
            local left = boxX + M.frameLeft
            local bx, by = barX or (boxX + M.x), barY or (boxY + M.y)
            local mx = floor((left + bx) / 2 - M.s / 2 + 0.5)
            local my = by + M.barTop
            U.lastMark = U.lastMark or {}
            U.lastMark[1], U.lastMark[2], U.lastMark[3], U.lastMark[4], U.lastMark[5], U.lastMark[6] =
              boxX, boxY, barX, barY, mx, my
            love.graphics.draw(img, mx, my, 0, M.s / img:getWidth(), M.s / img:getHeight())
          end
        end
        return a, b2
      end
    end

    -- the button and its R key (in the move menu, while Dynamax may be picked)
    if mod.hooks and mod.hooks.wrap then
      mod.hooks:wrap("battle.overlay", function(next, st, ...)
        local r = next(st, ...)
        if st and st.__mr and st.__mr.allowed then
          pcall(U.drawWash)
          pcall(U.drawOverlay, st)
        end
        return r
      end)
    end
    return true
  end

  -- a Max Move's red wash over the field (above the text box), fading over FLASH_S
  function U.drawWash()
    if not U.washT then return end
    local u = ((love.timer and love.timer.getTime() or 0) - U.washT) / U.FLASH_S
    if u >= 1 or u < 0 then U.washT = nil return end
    local W = U.WASH
    local G = love.graphics
    G.setColor(W[1], W[2], W[3], W[4] * (1 - u) * (1 - u))
    G.rectangle("fill", 0, 0, 240, 112)
    G.setColor(1, 1, 1, 1)
  end

  -- WoobleView, when it is there and reports where it drew each battler (exports.battlerRect -
  -- whatever its fit, 3D Sizing or 3D world made of it)
  local wv = nil
  local function woobleView()
    if wv == nil then
      local ok, m = pcall(mod.find, mod, "gen3-hd-sprites")
      wv = ok and type(m) == "table" and m.exports and type(m.exports.battlerRect) == "function" and m.exports or false
    end
    return wv or nil
  end
  -- WoobleView's HUD held while a giant is out (or shrinking back): its camera pulls back for the
  -- giant, the foe's HP box stays put (exports.holdHud); let go once none is, or the battle is over
  local holding = false
  local function holdHud(on)
    if on == holding then return end
    holding = on
    local okW, W = pcall(mod.find, mod, "gen3-hd-sprites")
    local wx = okW and type(W) == "table" and W.exports or nil
    if wx and type(wx.holdHud) == "function" then pcall(wx.holdHud, "max_raids", on) end
  end

  -- the energy's motes: one pool, its records kept (no tables a frame); `live` the first n
  local motes, live = {}, 0
  for i = 1, U.ENERGY.MAX do motes[i] = { x = 0, y = 0, vx = 0, vy = 0, t = 0, life = 1, size = 1, c = 1, ph = 0 } end
  local spawnAcc = {}
  local function rnd(a, b) return a + (b - a) * math.random() end
  local function spawn(v, x0, y0, x1, y1, strength)
    if live >= #motes then return end
    local E2 = U.ENERGY
    local w, h = x1 - x0, y1 - y0
    local u, vv
    local edges = (v.picArt and v.art and v.art.edges) or (v.picBox and v.picBox.edges)
    if edges then
      local e = edges[math.random(#edges)]
      u, vv = e[1], e[2]
    else
      u, vv = math.random(), rnd(0, 0.7)
    end
    live = live + 1
    local m = motes[live]
    m.x, m.y = x0 + u * w, y0 + vv * h
    m.vx = (u - 0.5) * 2 * E2.OUT * w
    m.vy = -rnd(E2.RISE[1], E2.RISE[2]) * h
    m.t, m.life = 0, rnd(E2.LIFE[1], E2.LIFE[2])
    m.size = max(E2.MIN_PX, rnd(E2.SIZE[1], E2.SIZE[2]) * h) * (0.6 + 0.4 * strength)
    m.c, m.ph, m.sway = math.random(#E2.COLORS), math.random() * 6.28, E2.SWAY * w
  end
  function U.energyCount() return live end

  -- the electricity's bolts: one pool, each its points kept (SEGS + 1 of them)
  local bolts, boltsLive = {}, 0
  for i = 1, U.SPARK.MAX do
    local b = { t = 0, life = 1, xs = {}, ys = {} }
    for j = 1, U.SPARK.SEGS + 1 do b.xs[j], b.ys[j] = 0, 0 end
    bolts[i] = b
  end
  local sparkT = {}
  local function bolt(v, x0, y0, x1, y1)
    if boltsLive >= #bolts then return end
    local S = U.SPARK
    local w, h = x1 - x0, y1 - y0
    local u, vv
    local edges = (v.picArt and v.art and v.art.edges) or (v.picBox and v.picBox.edges)
    if edges then
      local e = edges[math.random(#edges)]
      u, vv = e[1], e[2]
    else
      u, vv = math.random(), rnd(0, 0.8)
    end
    boltsLive = boltsLive + 1
    local b = bolts[boltsLive]
    b.t, b.life = 0, rnd(S.LIFE[1], S.LIFE[2])
    -- (outward from the body's middle, give or take)
    local ang = math.atan2(vv - 0.5, u - 0.5) + rnd(-0.7, 0.7)
    local len = rnd(S.LEN[1], S.LEN[2]) * h
    local dx, dy = math.cos(ang), math.sin(ang)
    local sx, sy = x0 + u * w, y0 + vv * h
    local step = len / S.SEGS
    for j = 0, S.SEGS do
      local off = (j == 0) and 0 or rnd(-1, 1) * S.JAG * step
      b.xs[j + 1] = sx + dx * step * j - dy * off
      b.ys[j + 1] = sy + dy * step * j + dx * off
    end
    b.width = max(1, S.WIDTH * h)
  end
  function U.boltCount() return boltsLive end
  -- (drivers: the first live bolt's points and width)
  function U._bolt(i) local b = bolts[i or 1] return b and i ~= nil and i <= boltsLive and b or (boltsLive > 0 and b or nil) end

  local lastFrame = -1   -- (the battle's draw count at the last frame the energy drew)

  -- a screen of the game's over the battle: the party (from POKeMON, a faint's or a shift's switch,
  -- an item's target), the Bag, a summary - by the battle's mode, and by each screen itself, as the
  -- battle opens some without its mode
  local function isOpen(m)
    if not (m and m.isOpen) then return false end
    local ok, open = pcall(m.isOpen)
    return ok and open == true
  end
  -- a screen over the battle: the Bag, the party, a summary; a catch's Pokedex page and nickname
  -- screen (the game's own, or WoobOS's in their place - its scene is a layer on the game's UI
  -- stack, as every screen over a battle is: any layer there counts)
  local function screenOver()
    local Ui = E.Ui
    local mode = Ui and Ui._mode
    if mode == "bag" or mode == "party" then return true end
    if U.helpOpen() then return true end   -- (FireRed / LeafGreen's Help)
    if Ui and Ui._caughtDexScene ~= nil then return true end
    if isOpen(E.PartyMenu) or isOpen(E.BagMenu) or isOpen(E.Summary) or isOpen(E.Naming) then return true end
    local Stack = E.Stack
    if Stack and type(Stack._layers) == "table" and #Stack._layers > 0 then return true end
    return false
  end
  U.screenOver = screenOver

  -- a giant's body on the window this frame: WoobleView's report, else the battle's own draw
  local function bodyNow(st, id, v, viewport)
    -- (drawn by the battle this frame at all: else nothing - hidden, fainted, a screen over it)
    if v.natFrame ~= U.frameNo() then return nil end
    local W = woobleView()
    if W then
      local x0, y0, x1, y1 = W.battlerRect(st.double and id or (id % 2 == 0 and "player" or "enemy"))
      if x0 then return x0, y0, x1, y1, "woobleview" end
    end
    if not v.nat then return nil end
    local okV, Viewport = pcall(require, "src.render.GameViewport")
    local okD, Display = pcall(require, "src.core.game3.display")
    local G = love.graphics
    local vw = type(viewport) == "table" and viewport.width or G.getWidth()
    local vh = type(viewport) == "table" and viewport.height or G.getHeight()
    if okV and Viewport.dimensions then vw, vh = Viewport.dimensions() end
    if not (okD and Display.fit) then return nil end
    local sx, ox, oy, _, _, sy = Display.fit(vw, vh)
    sy = sy or sx
    local n = v.nat
    return ox + n[1] * sx, oy + n[2] * sy, ox + n[3] * sx, oy + n[4] * sy, "battle"
  end

  -- each frame, after it (main.lua's render.hud): the HUD's hold, then the energy - motes shed from
  -- each giant's outline, rising, swaying and fading, and red electricity crackling off it, at the
  -- window's resolution
  function U.drawEnergy(viewport)
    engine()
    local st = E.Ui and E.Ui._st
    local active = st and st.__mr and st.__mr.allowed and E.Battle and E.Battle.isActive and E.Battle.isActive()
    local giant = false
    if active then
      for _, v in pairs(Dm.vis) do
        if (v.want or 1) > 1 or (v.k or 1) > 1.001 then giant = true end
      end
    end
    holdHud(giant and true or false)
    -- (only over the battle as it shows: not while the bag or the party - or any screen the
    -- battle's own draw gave way to - is over it; what was in the air then is gone)
    local fresh = U.frameNo() ~= lastFrame
    lastFrame = U.frameNo()
    if not (active and fresh) or screenOver() or (scene and not scene.ended) then
      live, boltsLive = 0, 0
      return
    end
    local dt = min(0.1, love.timer and love.timer.getDelta() or 1 / 60)
    local E2 = U.ENERGY
    -- (new motes off each giant drawn this frame)
    for id, v in pairs(Dm.vis) do
      local k = v.k or 1
      if k > 1.01 then
        local x0, y0, x1, y1, from = bodyNow(st, id, v, viewport)
        if x0 then
          U.lastEnergy = from
          local strength = min(1, (k - 1) / (U.K - 1))
          local acc = (spawnAcc[id] or 0) + E2.RATE * strength * dt
          while acc >= 1 do
            spawn(v, x0, y0, x1, y1, strength)
            acc = acc - 1
          end
          spawnAcc[id] = acc
          -- (and now and then a bolt of red electricity)
          local tleft = (sparkT[id] or 0) - dt
          if tleft <= 0 then
            bolt(v, x0, y0, x1, y1)
            local S = U.SPARK
            tleft = rnd(S.EVERY[1], S.EVERY[2]) / max(0.2, strength)
          end
          sparkT[id] = tleft
        end
      end
    end
    -- (the bolts age; one gone is swapped with the last live one)
    local bi = 1
    while bi <= boltsLive do
      local b = bolts[bi]
      b.t = b.t + dt
      if b.t >= b.life then
        bolts[bi], bolts[boltsLive] = bolts[boltsLive], b
        boltsLive = boltsLive - 1
      else
        bi = bi + 1
      end
    end
    -- (the motes move and fade; one gone is swapped with the last live one)
    local i = 1
    while i <= live do
      local m = motes[i]
      m.t = m.t + dt
      if m.t >= m.life then
        motes[i], motes[live] = motes[live], m
        live = live - 1
      else
        m.x = m.x + (m.vx + math.cos(m.ph + m.t * 5) * m.sway) * dt
        m.y = m.y + m.vy * dt
        m.vx = m.vx * (1 - 0.8 * dt)
        i = i + 1
      end
    end
    if live == 0 and boltsLive == 0 then return end
    local G = love.graphics
    G.setBlendMode("alpha")
    for j = 1, live do
      local m = motes[j]
      local u = m.t / m.life
      local a = (u < 0.15 and u / 0.15 or (1 - (u - 0.15) / 0.85)) * 0.9
      local c = E2.COLORS[m.c]
      local r = m.size * (1 - 0.4 * u)
      G.setColor(c[1], c[2], c[3], a * 0.25)
      G.circle("fill", m.x, m.y, r * 2.2, 10)
      G.setColor(c[1], c[2], c[3], a)
      G.circle("fill", m.x, m.y, r, 8)
    end
    -- (the bolts: a red glow under a hot core, flickering as they go)
    local S = U.SPARK
    G.setLineJoin("miter")
    for j = 1, boltsLive do
      local b = bolts[j]
      -- (whole for most of its life, fading at the end; flickering throughout)
      local u = b.t / b.life
      local a = (u < 0.6 and 1 or (1 - u) / 0.4) * (0.75 + 0.25 * math.random())
      local xs, ys = b.xs, b.ys
      G.setLineWidth(b.width * 3)
      G.setColor(S.GLOW[1], S.GLOW[2], S.GLOW[3], a * S.GLOW_A)
      for q = 1, S.SEGS do G.line(xs[q], ys[q], xs[q + 1], ys[q + 1]) end
      G.setLineWidth(b.width)
      G.setColor(S.CORE[1], S.CORE[2], S.CORE[3], a)
      for q = 1, S.SEGS do G.line(xs[q], ys[q], xs[q + 1], ys[q + 1]) end
    end
    G.setLineWidth(1)
    G.setColor(1, 1, 1, 1)
  end

  -- Kanto Gear's battle view (src/gear_battle.lua sets U.gearHost to its battleUi hosting()):
  -- whether it has the move menu now - its button, cards and taps then stand in for ours
  U.gearHost = nil
  function U.gearHosted()
    local f = U.gearHost
    if type(f) ~= "function" then return false end
    local ok, on = pcall(f)
    return ok and on == true
  end
  -- another mod drawing the DYNAMAX button in its own look (main.lua's exports.dynamaxButton.host:
  -- WoobleDex's battle gimmick card): while its fn() says so, ours is not drawn nor tapped (R and
  -- START stay ours, but with a WoobleDex whose button takes Dynamax among its own: U.dexDrives)
  U.cardHost = nil
  function U.dexDrives() return deps.dexDrives ~= nil and deps.dexDrives() == true and U.cardHosted() end
  function U.cardHosted()
    local f = U.cardHost
    if type(f) ~= "function" then return false end
    local ok, on = pcall(f)
    return ok and on == true
  end

  -- Dynamax picked or put back for the one choosing (R or START, a tap on the button, Kanto Gear's
  -- button): -> whether it changed (false: nothing to pick here, the key goes on to the game)
  function U.toggleDynamax()
    engine()
    local Ui = E.Ui
    local st = Ui and Ui._st
    if not (st and st.__mr and st.__mr.allowed and Ui._mode == "moves") then return false end
    local b = activeBattler(st)
    if not b or b.__mrDmax then return false end
    local id = E.State.idOf(b)
    if Dm.sel[id] then
      Dm.sel[id] = nil
    elseif Dm.can(st, b) then
      Dm.sel[id] = true
    else
      return false
    end
    if E.Audio and E.Audio.playSe and E.Se then pcall(E.Audio.playSe, E.Se.SE_SELECT) end
    return true
  end
  -- the same for a battler named: picked, put back, whether it is (WoobleDex's button)
  function U.pickDynamax(st, b, on)
    if type(st) ~= "table" or type(b) ~= "table" then return false end
    engine()
    local id = E.State.idOf(b)
    if on and not (Dm.can(st, b)) then return false end
    Dm.sel[id] = on and true or nil
    return true
  end
  -- whether Dynamax is picked for the one choosing now, or for b
  function U.dynamaxPicked(b0)
    engine()
    if type(b0) == "table" then return Dm.sel[E.State.idOf(b0)] == true end
    local st = E.Ui and E.Ui._st
    local b = st and activeBattler(st)
    return b ~= nil and Dm.sel[E.State.idOf(b)] == true
  end

  -- a button pressed for the battle at its next update (A, B, R: src/dmax_pad.lua's taps)
  function U.press(key)
    if type(key) ~= "string" then return false end
    U.pending = key
    return true
  end

  -- FireRed / LeafGreen's Help System, open over the battle
  local HelpSys = nil
  function U.helpOpen()
    if HelpSys == nil then
      local ok, h = pcall(require, "src.ui.game3.help_system")
      HelpSys = ok and type(h) == "table" and h or false
    end
    return HelpSys and HelpSys.open and true or false
  end

  -- whether the DYNAMAX button shows now: a battle that allows it, the move menu, the one choosing
  -- not yet Dynamaxed and able (or already picked)
  function U.buttonShown()
    if U.helpOpen() then return false end
    local Ui = E.Ui
    local st = Ui and Ui._st
    if not (st and st.__mr and st.__mr.allowed and Ui._mode == "moves") then return false end
    if not (E.Battle and E.Battle.isActive and E.Battle.isActive()) then return false end
    local b = activeBattler(st)
    if not b or b.__mrDmax then return false end
    return Dm.sel[E.State.idOf(b)] == true or (Dm.can(st, b)) == true
  end

  -- where the button and its R key stand, in the game's 240 x 160: their own place over the move
  -- menu; when the battle draws no bar of its own (Ui.bottomUIVisible false: Kanto Gear's GEAR views
  -- take its menus elsewhere), across the middle of where that bar would be, a pixel of theirs `n`
  -- screen pixels where the game's are `s` (n = the next whole number past s: k = n / s bigger). The
  -- pair's corner and scale; its pieces stand at BUTTON / RKEY's places from BUTTON's corner
  local place = { x = 0, y = 0, k = 1, bar = false, n = 1, s = 1, ox = 0, oy = 0, w = 0, h = 0, omni = false }

  -- ------- OmniUI (1Jamie's omni_ui, optional): with its overlay on it hides the battle's bar and HP
  -- boxes and draws its own deck and cards over the battle, after every other mod's render.hud. So,
  -- while it is on (U.omniInstall at game.ready, from main):
  --   its move cards: our card provider (its registerMoveCardProvider) gives each card its Max Move
  --     (name, power, accuracy, words) and its category provider the base move's class (the
  --     National Dex's Move Split). An OmniUI without the provider reads the Pokemon's own moves as
  --     its draw runs, so main's render.hud wrap outside its own (U.omniSwapIn / U.omniSwapOut) puts
  --     the Max Moves in their place for that draw, each with its own Max power on the move's row
  --     for the while (the chosen one last)
  --   the DYNAMAX button and the Dynamax scene: drawn after it, from that same wrap (U.buttonPlace's
  --     omni place: in its move details card, from the layout it hands its battle widgets); its
  --     battle chrome paused while the scene plays (U.omniPause)
  --   a giant's card: framed red with the Dynamax icon, through its public registerBattlerBadge
  local omni = { api = nil, isOn = nil, cards = false, layout = nil, layoutFrame = -1, paused = false,
    vp = { gameX = 0, gameY = 0, gameWidth = 240, gameHeight = 160, width = 240, height = 160 } }
  function U.omniOn()
    return omni.api ~= nil and omni.isOn ~= nil and omni.isOn() == true
  end
  -- (its deck laid out from this HUD pass's viewport: copied, as taps come between frames)
  function U.noteViewport(viewport)
    if type(viewport) ~= "table" then return end
    local vp = omni.vp
    vp.width = tonumber(viewport.width) or vp.width
    vp.height = tonumber(viewport.height) or vp.height
    vp.gameX = tonumber(viewport.gameX) or 0
    vp.gameY = tonumber(viewport.gameY) or 0
    vp.gameWidth = tonumber(viewport.gameWidth) or vp.width
    vp.gameHeight = tonumber(viewport.gameHeight) or vp.height
  end
  local oSaved, oRows, oOld = {}, {}, {}
  local oMon, oN = nil, 0
  local function setPower(rom, n, p)
    local row = n and rom[n]
    if not (row and p) then return end
    oN = oN + 1
    oRows[oN], oOld[oN] = row, row.power
    row.power = p
  end
  function U.omniSwapIn()
    engine()
    oMon, oN = nil, 0
    if omni.cards then return false end
    local st = E.Ui and E.Ui._st
    if not (st and st.__mr and st.__mr.allowed and moveMode()) then return false end
    local vb, list = maxView(st)
    if not vb then return false end
    local mon = vb.mon
    for i = 1, 4 do oSaved[i] = mon.moves[i]; mon.moves[i] = list[i] end
    oMon = mon
    local rom = E.Moves and E.Moves._rom
    if type(rom) == "table" then
      local sel = tonumber(E.Ui._moveIndex) or 1
      for i = 1, 4 do
        if i ~= sel then setPower(rom, tonumber(list[i]), cache.power[i]) end
      end
      setPower(rom, tonumber(list[sel]), cache.power[sel])
    end
    return true
  end
  function U.omniSwapOut()
    for i = oN, 1, -1 do
      oRows[i].power = oOld[i]
      oRows[i] = nil
    end
    oN = 0
    if oMon then
      for i = 1, 4 do oMon.moves[i] = oSaved[i] end
      oMon = nil
    end
  end
  -- its move card for slot i while the Max Moves are up: laid over the card it made from the base
  -- move (the PP stays the slot's); worked out again only when the slot's move changes
  local oCards = { {}, {}, {}, {} }
  local SummaryData = false
  local function cardText(num, name)
    if SummaryData == false then SummaryData = req("src.core.game3.summary_data") or nil end
    if not (SummaryData and SummaryData.moveDescription) then return nil end
    local ok, s = pcall(SummaryData.moveDescription, num, name)
    if not ok or type(s) ~= "string" then return nil end
    s = s:gsub("\n", " "):gsub("%s+", " ")
    return s
  end
  local function fillCard(c, i, b)
    local num, base = tonumber(cache.max[i]), cache.base[i]
    c.num, c.base, c.mon = cache.max[i], base, cache.mon
    local row
    if num and E.Moves and E.Moves.get then
      local ok, r = pcall(E.Moves.get, num)
      if ok and type(r) == "table" then row = r end
    end
    local name
    if num and E.Pokemon and E.Pokemon.moveName then
      local ok, s = pcall(E.Pokemon.moveName, num)
      if ok and type(s) == "string" and s ~= "" and s ~= "-------" and not s:find("^MOVE ") then name = s end
    end
    name = name or (row and type(row.name) == "string" and row.name) or tostring(cache.max[i])
    local power = cache.power[i] or 0
    c.name = name
    c.id = (name:upper():gsub("%s+", "_"):gsub("[^%w_]", ""))
    c.power = power
    c.accuracy = row and tonumber(row.accuracy) or 0
    c.effect = row and row.effect or nil
    -- (a text the game has for it, else "---": OmniUI's own words then, never the base move's)
    local text = num and cardText(num, name) or nil
    if not text or text == "" or text == "--" then text = "---" end
    c.desc, c.description = text, text
    -- (Max Guard: a Normal status move; the rest the base move's type, physical or special as it is)
    c.type = power == 0 and "NORMAL" or nil
    c.mrClass = power == 0 and "STATUS" or Dm.baseClass(base)
    return c
  end
  -- slot i's Max Move card from `cards` (one set a reader: OmniUI's, Kanto Gear's), or nil
  local function maxCard(cards, i)
    engine()
    local st = E.Ui and E.Ui._st
    if not (st and st.__mr and st.__mr.allowed and moveMode()) then return nil end
    i = tonumber(i)
    local c = i and cards[i]
    if not c then return nil end
    local vb, list = maxView(st)
    if not vb then return nil end
    local mv = list[i]
    if not mv or mv == 0 or mv == "" then return nil end
    if c.num ~= mv or c.base ~= cache.base[i] or c.mon ~= cache.mon then fillCard(c, i, vb) end
    return c
  end
  -- Kanto Gear's move cards (src/gear_battle.lua): the same card, its class named as the Gear reads it
  local gCards = { {}, {}, {}, {} }
  function U.gearCard(i)
    local c = maxCard(gCards, i)
    if c then c.category = c.mrClass end
    return c
  end
  local function omniCard(_, i)
    if not U.omniOn() then return nil end
    local c = maxCard(oCards, i)
    if not c then return nil end
    return c
  end
  -- (its details card's category: the class our card carries)
  local function omniCategory(_, moveDef)
    if type(moveDef) == "table" and moveDef.mrClass then return moveDef.mrClass end
    return nil
  end
  -- its battle chrome put away while the Dynamax scene plays (each HUD pass; told on a change only)
  function U.omniPause()
    local api = omni.api
    if not (api and api.setBattleChromePaused) then return end
    local want = scene ~= nil and U.omniOn()
    if want ~= omni.paused then
      omni.paused = want
      pcall(api.setBattleChromePaused, want)
    end
  end
  -- (its battle widgets are drawn with the deck's layout of that draw: kept with the battle's frame)
  local function omniWidget(_, layout)
    if type(layout) == "table" then omni.layout, omni.layoutFrame = layout, U.frameNo and U.frameNo() or -1 end
  end
  -- (drivers)
  U.omniCard = omniCard
  function U.omniState() return omni end
  -- a card's mark: the giant on that side drawn giant - its battler's own Pokemon when OmniUI passes
  -- the battler (raw), else the first of its species (an older OmniUI names no battler)
  local function giantFor(side, species, raw)
    local foe = side == "enemy"
    local mon = type(raw) == "table" and (raw.mon or raw.pokemon) or nil
    for _, v in pairs(Dm.vis) do
      if (v.foe == true) == foe and (v.k or 1) > 1.01 then
        if mon then
          if v.mon == mon then return v end
        elseif v.species == species then
          return v
        end
      end
    end
    return nil
  end
  U.omniMarks = 0
  local function omniBadge(side, slot, x, y, theme, cw, ch, raw)
    if type(slot) ~= "table" or slot.active == false or not (tonumber(x) and tonumber(y)) then return end
    if not giantFor(side, slot.species, raw ~= slot and raw or slot.raw) then return end
    local G = love.graphics
    -- (its card's size as OmniUI passes it; an older one passes none: as its BattleRenderer makes it)
    local w, h = tonumber(cw), tonumber(ch)
    if not (w and h) then
      local vw, vh = G.getDimensions()
      w = min(260, max(160, floor(vw * 0.44)))
      local compact = vw < 480 or vh < 380
      h = side == "enemy" and (compact and 52 or 62) or (compact and 64 or 76)
    end
    local rad = 12
    if type(theme) == "table" and type(theme.metrics) == "table" and type(theme.metrics.radius) == "table" then
      rad = tonumber(theme.metrics.radius.card) or rad
    end
    local lw = G.getLineWidth()
    G.setLineWidth(2)
    G.setColor(U.OMNI_RIM)
    G.rectangle("line", x - 1, y - 1, w + 2, h + 2, rad, rad)
    G.setLineWidth(lw)
    local img = iconImage()
    if img then
      local s = U.OMNI_ICON
      G.setColor(1, 1, 1, 1)
      G.draw(img, x + w - s * 0.6, y - s * 0.4, 0, s / img:getWidth(), s / img:getHeight())
    end
    G.setColor(1, 1, 1, 1)
    U.omniMarks = U.omniMarks + 1
  end
  function U.omniInstall(api, isOn)
    if type(api) ~= "table" then return false end
    omni.api, omni.isOn = api, isOn
    if type(api.registerBattlerBadge) == "function" and not omni.badges then
      omni.badges = true
      api.registerBattlerBadge({ id = "max_raids_dynamax_enemy", side = "enemy",
        render = function(slot, x, y, theme, w, h, raw) omniBadge("enemy", slot, x, y, theme, w, h, raw) end })
      api.registerBattlerBadge({ id = "max_raids_dynamax_player", side = "player",
        render = function(slot, x, y, theme, w, h, raw) omniBadge("player", slot, x, y, theme, w, h, raw) end })
    end
    if type(api.registerMoveCardProvider) == "function" and not omni.cards then
      omni.cards = api.registerMoveCardProvider(omniCard) ~= false
      if omni.cards and type(api.registerMoveCategoryProvider) == "function" then
        api.registerMoveCategoryProvider(omniCategory)
      end
    end
    if type(api.registerBattleWidget) == "function" and not omni.widget then
      omni.widget = api.registerBattleWidget({ id = "max_raids_layout", render = omniWidget }) ~= false
    end
    return true
  end
  -- where the game's UI went on the screen: WoobleView's uiMap (Fill Screen docks it at its own scale)
  -- copied each HUD pass (taps come between frames, when its own is no longer good), else the
  -- engine's own fit. A UI pixel (x, y) at screen (x0 + x * sx, Y + y * sy), Y the top band's
  -- (topY) above `split` when banded, else y0
  local ui = { live = false, x0 = 0, y0 = 0, sx = 1, sy = 1, topY = 0, split = 0, banded = false }
  local function wvUiMap()
    local okW, W = pcall(mod.find, mod, "gen3-hd-sprites")
    local wx = okW and type(W) == "table" and W.exports or nil
    if not (wx and type(wx.uiMap) == "function") then return nil end
    local ok, m = pcall(wx.uiMap)
    return ok and type(m) == "table" and m or nil
  end
  function U.noteUiMap()
    local m = wvUiMap()
    if m and tonumber(m.sx) and m.sx > 0 then
      ui.live, ui.x0, ui.y0, ui.sx, ui.sy = true, m.x or 0, m.y or 0, m.sx, m.sy or m.sx
      ui.topY, ui.split, ui.banded = m.topY or ui.y0, m.split or 0, m.banded == true
    else
      ui.live = false
    end
  end
  -- the UI's mapping now: its scale and a UI row's screen y; false without one
  local function uiMapping()
    if ui.live then return true end
    local okV, Viewport = pcall(require, "src.render.GameViewport")
    local okD, Display = pcall(require, "src.core.game3.display")
    if not (okV and okD and Viewport.dimensions and Display.fit) then return false end
    local vw, vh = Viewport.dimensions()
    local a, b2, c, _, _, f = Display.fit(vw, vh)
    if not (a and a > 0) then return false end
    ui.x0, ui.y0, ui.sx, ui.sy, ui.topY, ui.split, ui.banded = b2 or 0, c or 0, a, f or a, c or 0, 0, false
    return true
  end
  local function uiRowY(y) return ((ui.banded and y < ui.split) and ui.topY or ui.y0) + y * ui.sy end
  -- a screen point back to the UI's pixels (the lower band first: the button's rows)
  local function screenToUi(x, y)
    local ux = (x - ui.x0) / ui.sx
    local uy = (y - ui.y0) / ui.sy
    if ui.banded and uy < ui.split then uy = (y - ui.topY) / ui.sy end
    return ux, uy
  end
  U.uiNow = ui
  local cardAt, keyAt = { x = 0, y = 0, w = 0, h = 0 }, { x = 0, y = 0, w = 0, h = 0 }
  -- the display's scale (window units to its own pixels: 1.25 at 125%), and a place in window units
  -- put on a whole pixel of the display
  local function dpiScale()
    local d = love.graphics.getDPIScale and love.graphics.getDPIScale() or 1
    return (d and d > 0) and d or 1
  end
  local function toPixel(v, d) return floor(v * d + 0.5) / d end
  function U.buttonPlace()
    engine()
    local Ui = E.Ui
    local hidden = false
    if U.frameNo and bottomFrame == U.frameNo() then
      hidden = bottomSeen == false
    elseif Ui and Ui.bottomUIVisible then
      local ok, v = pcall(Ui.bottomUIVisible)
      hidden = ok and v == false
    end
    local B, R, A = U.BUTTON, U.RKEY, U.BAR
    place.omni = false
    if U.omniOn() then
      -- (OmniUI's battle deck: on the field just over the deck's top left, where the game's own UI has
      -- it over its bar - the deck as OmniUI drew it this frame when it hands its widgets the layout,
      -- else its band over the game's bottom 48 rows; in from the deck's edge as OmniUI pads its cards;
      -- a pixel of the pair OMNI_N window units - grown with the display's scale as OmniUI's deck is -,
      -- held to whole screen pixels, nearest)
      local vp = omni.vp
      local d = dpiScale()
      local n = max(1, floor(U.OMNI_N * d + 0.5)) / d
      local pw, ph = (R.x + U.rKeyWidth() - B.x) * n, B.h * n
      local L = omni.layout
      local deck = L and (not U.frameNo or U.frameNo() - omni.layoutFrame <= 1) and L.deck or nil
      local dx, dy
      if deck and tonumber(deck.x) and tonumber(deck.y) then
        dx, dy = deck.x, deck.y
      else
        dx, dy = vp.gameX, vp.gameY + floor(vp.gameHeight * 112 / 160)
      end
      local ox, oy = dx + 10, dy - ph - 6
      place.x, place.y, place.k, place.bar, place.n, place.s = 0, 0, 1, true, n, n
      place.ox, place.oy, place.w, place.h, place.omni = toPixel(ox, d), toPixel(oy, d), pw, ph, true
      return place
    end
    if hidden and uiMapping() then
      -- (n: one screen pixel more a pixel than the game's, counted in the display's own pixels so each
      -- is whole at any scale - 125%, 150% - as well)
      local sx = ui.sx
      local d = dpiScale()
      local n = (floor(sx * d + 1e-6) + 1) / d
      local k = n / sx
      local w, h = (R.x + U.rKeyWidth() - B.x) * k, B.h * k
      -- (its corner on a whole screen pixel, where the UI's bar rows went)
      place.x, place.y = 120 - w / 2, (A.TOP + A.BOTTOM) / 2 - h / 2
      local wx = toPixel(ui.x0 + place.x * sx, d)
      local wy = toPixel(uiRowY(place.y), d)
      place.k, place.bar, place.n, place.s, place.ox, place.oy = k, true, n, sx, wx, wy
    else
      -- (just over the battle's bar, as far over it as BUTTON is over the cart's at row BAR.TOP:
      -- WoobleView's own bar starts lower, where its exports.barTop says)
      local y = B.y
      local W = woobleView()
      if W and type(W.barTop) == "function" then
        local ok, row = pcall(W.barTop)
        row = ok and tonumber(row) or nil
        if row and row > A.TOP and row <= 160 then y = B.y + (row - A.TOP) end
      end
      place.x, place.y, place.k, place.bar = B.x, y, 1, false
    end
    return place
  end

  -- a point of the game's UI (240 x 160) on the screen now (WoobleView's uiMap, else the engine's
  -- fit) and the screen pixels to one of its pixels; nil without a mapping
  function U.uiPoint(x, y)
    if not uiMapping() then return nil end
    return ui.x0 + x * ui.sx, uiRowY(y), ui.sx
  end

  -- whether the battle draws its bar now (Ui.bottomUIVisible: false under Kanto Gear's GEAR views,
  -- OmniUI, our Max Move pad): its answer this frame from Ui.draw, else asked
  function U.bottomShown()
    if U.frameNo and bottomFrame == U.frameNo() then return bottomSeen ~= false end
    engine()
    if not (E.Ui and E.Ui.bottomUIVisible) then return true end
    local ok, v = pcall(E.Ui.bottomUIVisible)
    return not ok or v ~= false
  end

  -- (drivers) the middle of the DYNAMAX card on the screen, wherever it is drawn now
  function U.buttonScreen()
    local P0 = U.buttonPlace()
    local B = U.BUTTON
    if P0.bar then return P0.ox + B.w / 2 * P0.n, P0.oy + B.h / 2 * P0.n end
    if not uiMapping() then return nil end
    return ui.x0 + (P0.x + B.w / 2) * ui.sx, uiRowY(P0.y + B.h / 2)
  end

  -- whether the button shows for the one choosing (and whether it is picked): nil when it does not
  local function buttonOn(st)
    if U.helpOpen() then return nil end
    if not (st and E.Ui and E.Ui._mode == "moves") then return nil end
    local b = activeBattler(st)
    if not b or b.__mrDmax then return nil end
    local id = E.State.idOf(b)
    local on = Dm.sel[id] and true or false
    if not on and not Dm.can(st, b) then return nil end
    return on
  end
  local paintButton
  function U.drawOverlay(st)
    -- (Kanto Gear's battle view has the move menu: its own button stands in - src/gear_battle.lua)
    if U.gearHosted() or U.cardHosted() then return end
    local on = buttonOn(st)
    if on == nil then return end
    local P0 = U.buttonPlace()
    -- (no bar: drawn at the window's resolution instead - U.drawButtonHud)
    if P0.bar then return end
    local G = love.graphics
    G.push()
    G.translate(P0.x, P0.y)
    paintButton(G, on)
    G.pop()
    G.setColor(1, 1, 1, 1)
  end
  -- render.hud (main.lua): the bar's place, at the window's resolution - a pixel of it n screen
  -- pixels, nearest
  function U.drawButtonHud()
    engine()
    U.noteUiMap()
    local Ui = E.Ui
    local st = Ui and Ui._st
    if not (st and st.__mr and st.__mr.allowed and E.Battle and E.Battle.isActive and E.Battle.isActive()) then return end
    if scene and not scene.ended then return end
    if U.gearHosted() or U.cardHosted() then return end
    local on = buttonOn(st)
    if on == nil then return end
    local P0 = U.buttonPlace()
    if not P0.bar then return end
    local G = love.graphics
    G.push("all")
    G.origin()
    G.setScissor()
    G.setShader()
    G.translate(P0.ox, P0.oy)
    G.scale(P0.n)
    paintButton(G, on)
    G.pop()
  end
  paintButton = function(G, on)
    local B0 = U.BUTTON
    local B = cardAt
    B.x, B.y, B.w, B.h = 0, 0, B0.w, B0.h
    G.setColor(0, 0, 0, 0.55)
    G.rectangle("fill", B.x + 1, B.y + 1, B.w, B.h, 3, 3)
    if on then G.setColor(0.93, 0.2, 0.42, 1) else G.setColor(0.55, 0.08, 0.16, 1) end
    G.rectangle("fill", B.x, B.y, B.w, B.h, 3, 3)
    G.setColor(1, 1, 1, on and 1 or 0.55)
    G.rectangle("line", B.x + 0.5, B.y + 0.5, B.w - 1, B.h - 1, 3, 3)
    local img = iconImage()
    local iconR = B.x + 2
    if img then
      G.setColor(1, 1, 1, 1)
      G.draw(img, B.x + 2, B.y + 1, 0, 11 / img:getWidth(), 11 / img:getHeight())
      iconR = B.x + 14
    end
    -- (the word centred on the card; clear of the icon when it would reach it)
    if E.Font and E.Font.draw then
      local text = T.game("DYNAMAX")
      local tw = 40
      if E.Font.measure then
        local okW, w = pcall(E.Font.measure, text, { small = true })
        if okW and tonumber(w) then tw = tonumber(w) end
      end
      local tx = B.x + (B.w - tw) / 2
      if tx < iconR then tx = iconR + (B.x + B.w - iconR - tw) / 2 end
      E.Font.draw(text, floor(tx + 0.5), B.y + U.TEXT_Y, { small = true, colors = E.Font.COLOR.WHITE })
    end
    -- what the player presses for R beside it (U.rKeyLabel): a keyboard's key cap with the key bound
    -- to R; a controller's or the touch pad's R as the touch pad draws its own, a soft pill and its R
    -- key cap; a controller's other button as a pill of the same look with its name
    local R0 = U.RKEY
    local R = keyAt
    local L = U.rKeyLabel()
    R.x, R.y, R.w, R.h = R0.x - B0.x, R0.y - B0.y, L.w, R0.h
    local key = (not L.cap and L.text == "R") and rKeyImage() or nil
    local drawn = false
    if L.cap then
      -- (a key cap: its dark sides and the lighter top face inset, even all round so the label sits
      -- in its middle)
      G.setColor(0, 0, 0, 0.55)
      G.rectangle("fill", R.x + 1, R.y + 1, R.w, R.h, 2, 2)
      G.setColor(0.16, 0.16, 0.19, 1)
      G.rectangle("fill", R.x, R.y, R.w, R.h, 2, 2)
      G.setColor(on and 0.42 or 0.33, on and 0.42 or 0.33, on and 0.46 or 0.37, 1)
      G.rectangle("fill", R.x + 1, R.y + 1, R.w - 2, R.h - 2, 2, 2)
      G.setColor(1, 1, 1, on and 0.9 or 0.6)
      G.rectangle("line", R.x + 0.5, R.y + 0.5, R.w - 1, R.h - 1, 2, 2)
      drawn = true
    elseif key then
      local rh = R.h * 1.08
      local rw = R.w * 1.08
      G.setColor(1, 1, 1, on and 0.45 or 0.3)
      G.rectangle("fill", R.x + (R.w - rw) / 2, R.y + (R.h - rh) / 2, rw, rh, rh * 0.32, rh * 0.32)
      G.setColor(1, 1, 1, 1)
      local _, _, qw, qh = rKeyQuad:getViewport()
      G.draw(key, rKeyQuad, R.x, R.y, 0, R.w / qw, R.h / qh)
      drawn = true
    else
      -- (a pill of the touch pad's look: its soft rim and a dark face)
      local rh = R.h * 1.08
      local rw = R.w + (rh - R.h)
      G.setColor(1, 1, 1, on and 0.45 or 0.3)
      G.rectangle("fill", R.x + (R.w - rw) / 2, R.y + (R.h - rh) / 2, rw, rh, rh * 0.5, rh * 0.5)
      G.setColor(0.2, 0.2, 0.23, 1)
      G.rectangle("fill", R.x + 1, R.y + 1, R.w - 2, R.h - 2, (R.h - 2) * 0.5, (R.h - 2) * 0.5)
      drawn = true
    end
    -- (its label white, centred; over the touch pad's cap, white over its own grey R so it reads)
    if drawn and E.Font and E.Font.draw then
      E.Font.draw(L.text, floor(R.x + (R.w - L.lw) / 2 + 0.5), R.y + U.TEXT_Y,
        { small = true, colors = E.Font.COLOR.WHITE })
    end
    G.setColor(1, 1, 1, 1)
  end

  -- a tap (input.pointer, main.lua): on the DYNAMAX button or its R key while they show, as R. The tap's
  -- place in the game's picture (window units) taken to the battle's 240 x 160 as the game fits it
  function U.pointer(ev)
    if type(ev) ~= "table" or ev.phase ~= "pressed" then return false end
    noteTouch(ev)
    -- (the Dynamax scene: a tap skips it, past its first moment)
    if scene and not scene.ended then
      if scene.t > U.SCENE.SKIP_AFTER then scene.skip = true end
      return true
    end
    if not ev.insideGame then return false end
    -- (Kanto Gear's battle view has the move menu: a tap there is the Gear's)
    if U.gearHosted() or U.cardHosted() or U.helpOpen() then return false end
    engine()
    local Ui = E.Ui
    local st = Ui and Ui._st
    if not (st and st.__mr and st.__mr.allowed and Ui._mode == "moves") then return false end
    if not (E.Battle and E.Battle.isActive and E.Battle.isActive()) then return false end
    local P0 = U.buttonPlace()
    local lx, ly
    if P0.omni then
      -- (OmniUI's deck: the pair in window pixels, OMNI_N to one of its own)
      lx, ly = ((tonumber(ev.x) or -1) - P0.ox) / P0.n, ((tonumber(ev.y) or -1) - P0.oy) / P0.n
    else
      if not uiMapping() then return false end
      local nx, ny = screenToUi(ev.gameX, ev.gameY)
      -- (in the pair's own units: its place and scale this frame)
      P0 = U.buttonPlace()
      lx, ly = (nx - P0.x) / P0.k, (ny - P0.y) / P0.k
    end
    local B, R = U.BUTTON, U.RKEY
    local kx, ky = R.x - B.x, R.y - B.y
    local onCard = lx >= 0 and ly >= 0 and lx <= B.w and ly <= B.h
    local onKey = lx >= kx and ly >= ky and lx <= kx + U.rKeyWidth() and ly <= ky + R.h
    if not (onCard or onKey) then return false end
    return U.toggleDynamax()
  end

  -- the Dynamax Band's Bag icon: its picture (48 x 48, the art's double size) halved to the Bag's
  -- 24 x 24 once, on the CPU; drawn through both Bags' icon calls (FireRed / LeafGreen's, Ruby /
  -- Sapphire / Emerald's) for its number, as the National Dex draws its own items'
  local bandIcon, bandTried = nil, false
  local function bandImage()
    if bandTried then return bandIcon end
    bandTried = true
    local d = imageData("assets/dmax/dynamax_band.png")
    if not d then return nil end
    local w, h = d:getDimensions()
    local k = max(1, floor(w / 24))
    local ok, img = pcall(function()
      local out = love.image.newImageData(24, 24)
      for y = 0, 23 do
        for x = 0, 23 do
          if x * k < w and y * k < h then out:setPixel(x, y, d:getPixel(x * k, y * k)) end
        end
      end
      local im = love.graphics.newImage(out)
      im:setFilter("nearest", "nearest")
      return im
    end)
    d:release()
    bandIcon = ok and img or nil
    return bandIcon
  end
  function U.installBagIcon(index)
    local okF, Frlg = pcall(require, "src.ui.game3.bag_chrome")
    if okF and type(Frlg) == "table" and type(Frlg.drawItemIcon) == "function" and not Frlg.__mrBand then
      Frlg.__mrBand = true
      local orig = Frlg.drawItemIcon
      Frlg.drawItemIcon = function(itemId, px, py, scale, ...)
        if tonumber(itemId) == index then
          local img = bandImage()
          if img then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, px or 0, py or 0, 0, scale or 1, scale or 1)
            return true
          end
        end
        return orig(itemId, px, py, scale, ...)
      end
    end
    local okR, Rse = pcall(require, "src.ui.game3.rse.bag_chrome")
    if okR and type(Rse) == "table" and type(Rse.drawItemIcon) == "function" and not Rse.__mrBand then
      Rse.__mrBand = true
      local orig = Rse.drawItemIcon
      Rse.drawItemIcon = function(idx, x, y, rotation, ox, oy, ...)
        if tonumber(idx) == index then
          local img = bandImage()
          if img then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, x, y, rotation or 0, 1, 1, ox or 0, oy or 0)
            return
          end
        end
        return orig(idx, x, y, rotation, ox, oy, ...)
      end
    end
  end

  -- a Dynamax begun (src/dmax.lua): the form's art ready for the growth
  function U.onDynamax(rec, b)
    engine()
    pcall(patternReady)
    local v = Dm.vis[rec.id]
    if not v then return end
    v.mon = rec.mon
    v.species = E.Pokemon and E.Pokemon.speciesOf and select(2, pcall(E.Pokemon.speciesOf, rec.mon)) or rec.mon.species
    v.foe = rec.foe and true or false
    if rec.gmax then
      local shiny = E.Pokemon and E.Pokemon.isShiny and select(2, pcall(E.Pokemon.isShiny, rec.mon)) == true
      v.art = U.artFor(rec.gmax, v.species, shiny, v.foe)
      if v.art then frameOf(v.art, 1) end
    end
  end

  return U
end
