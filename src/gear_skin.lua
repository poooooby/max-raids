-- Kanto Gear's own look for the raid's pad: its UI kit (MIT, vendor/kanto_gear/ui: the Pokégear and
-- C-Gear skins, light and dark, and its image fonts) loaded with a context of ours, as the Gear's
-- bootstrap builds its own. The skin draws in a 240 x 216 space (the Gear's 160 x 144 screen at
-- its 1.5 pixels a pixel); the raid's adapter (src/gear_raid_view.lua) hands it models of the raid.
--   GS = makeGearSkin(mod, { T, option = function(key) -> the Gear's stored option })
--   GS.skin() -> H or nil (made once, ~40 ms; nil when it could not be made, logged once); GS.made()
--   GS.theme() -> "pokegear" | "cgear" | nil (no Gear, or its THEME not one of its two skins), dark
--   GS.apply() sets the skin and its variant from the Gear's options (only on a change)

return function(mod, deps)
  local GS = { W = 240, H = 216, SCALE = 1.5, CJK_FONT = "assets/fonts/plainpixel/PlainPixel-Regular.ttf" }
  local VENDOR = "vendor/kanto_gear/"
  local T = deps.T
  local state = { H = nil, failed = false, key = nil }

  local function read(name)
    local ok, s = pcall(mod.read, mod, VENDOR .. name)
    if ok and type(s) == "string" then return s end
    return nil
  end

  local function glyphList(value)
    local out, index = {}, 1
    value = tostring(value or "")
    while index <= #value do
      local first = value:byte(index)
      local size = first < 0x80 and 1 or first < 0xE0 and 2 or first < 0xF0 and 3 or 4
      out[#out + 1] = value:sub(index, index + size - 1)
      index = index + size
    end
    return out
  end

  local function color(c) love.graphics.setColor(c[1], c[2], c[3], c[4] or 1) end
  local function box(mode, x, y, w, h, c)
    color(c)
    love.graphics.rectangle(mode, x, y, w, h)
  end

  local fonts = {}
  local function imageFont(name, glyphs, metricsOf)
    local data = love.filesystem.newFileData(assert(read(name)), name)
    local image = love.image.newImageData(data)
    local metrics = metricsOf and metricsOf(image, glyphList(glyphs)) or nil
    local font = love.graphics.newImageFont(image, glyphs)
    font:setFilter("nearest", "nearest")
    return font, metrics
  end

  -- the Gear's text: its image font at whole pixels
  local function text(value, x, y, c, scale)
    scale = scale or 1
    local G = love.graphics
    color(c)
    local prev = G.getFont()
    if fonts.main then G.setFont(fonts.main) end
    G.print(tostring(value or ""), x, y, 0, scale, scale)
    if prev then G.setFont(prev) end
  end

  -- cut to `chars` of the Gear's 6 px cells, "." for what was cut (ellipsis false: nothing)
  local function fit(value, chars, ellipsis)
    value = tostring(value or "")
    local glyphs = glyphList(value)
    local most = math.max(0, chars or 0)
    if #glyphs <= most then return value end
    local suffix = ellipsis == false and "" or "."
    local keep = math.max(0, most - #suffix)
    return table.concat(glyphs, "", 1, keep) .. suffix
  end

  local function translate(value)
    if T then
      local ok, s = pcall(T, tostring(value or ""))
      if ok and type(s) == "string" then return s end
    end
    return tostring(value or "")
  end

  local function format(value, ...)
    local ok, s = pcall(string.format, translate(value), ...)
    return ok and s or tostring(value or "")
  end

  local function build()
    local G = love.graphics
    local glyphs = assert(load(assert(read("ui/fonts/glyphs.lua")), "@kanto_gear/ui/fonts/glyphs.lua"))()
    local metricsOf = assert(load(assert(read("ui/fonts/metrics.lua")), "@kanto_gear/ui/fonts/metrics.lua"))()
    local mainMetrics, smallMetrics
    fonts.main, mainMetrics = imageFont("ui/fonts/hgss_font.png", glyphs, metricsOf)
    fonts.small, smallMetrics = imageFont("ui/fonts/hgss_small_font.png", glyphs, metricsOf)
    fonts.large = imageFont("ui/fonts/hgss_large_font.png", glyphs, nil)
    local function page(name)
      return assert(load(assert(read("ui/pages/" .. name .. ".lua")), "@kanto_gear/ui/pages/" .. name .. ".lua"))()
    end
    local ui = {
      graphics = G, box = box, text = text, fit = fit, glyphs = glyphList, color = color,
      font = fonts.main, fontMetrics = mainMetrics,
      smallFont = fonts.small, smallFontMetrics = smallMetrics, largeFont = fonts.large,
      nativeFocus = true,
      partyPage = page("party"), itemPage = page("item"), safariPage = page("safari"),
      pokedexPage = page("pokedex"),
      translate = translate, format = format,
      typeShortName = function() return nil end,
      dimBackground = function() end,
    }
    -- (words the image fonts cannot draw - Japanese - in the engine's Plain Pixel, at its 15 px em, as
    -- the Gear binds the game's own font; the Gear's bundled fallbacks are not copied)
    local okF, Fonts = pcall(function()
      return assert(load(assert(read("i18n/fonts.lua")), "@kanto_gear/i18n/fonts.lua"))()
    end)
    if okF and type(Fonts) == "table" then
      local tf = Fonts.new(G, function(m) mod.log:warn("Kanto Gear look: %s", tostring(m)) end, nil)
      tf:bind({ file = GS.CJK_FONT, size = 15 })
      ui.translationFonts = tf
    end
    GS.pages = { choice = page("choice"), party = ui.partyPage }
    GS.ui = ui
    local init = assert(load(assert(read("ui/init.lua")), "@kanto_gear/ui/init.lua"))()
    -- (the skin's optional parts missing from the copy are skipped: read answers nil)
    return init(ui, read)
  end

  -- made (or given up on): nothing left to warm
  function GS.made() return state.H ~= nil or state.failed end

  function GS.skin()
    if state.H then return state.H end
    if state.failed then return nil end
    if not (love and love.graphics and love.graphics.newImageFont and love.image) then
      state.failed = true
      return nil
    end
    local ok, H = pcall(build)
    if not ok or type(H) ~= "table" then
      state.failed = true
      mod.log:warn("Kanto Gear's look for the raid pad could not be made (%s); the raid's own pad is used",
        tostring(H))
      return nil
    end
    state.H = H
    return H
  end

  local function night()
    local now = os.date("*t")
    local hour = now and tonumber(now.hour)
    return hour ~= nil and not (hour >= 4 and hour < 18)
  end

  -- the Gear's THEME option as the skin and its variant
  function GS.theme()
    -- (nil: no Gear - its options answer nothing - or its look turned off here)
    local theme = deps.option and deps.option("theme_v3")
    if theme == nil then return nil end
    local cgear = theme == "cgear" or theme == "cgear_dark" or theme == "cgear_auto"
    local hgss = cgear or theme == "hgss" or theme == "hgss_dark" or theme == "hgss_auto"
    if not hgss then return nil end
    local auto = theme == "hgss_auto" or theme == "cgear_auto"
    local dark = theme == "hgss_dark" or theme == "cgear_dark" or (auto and night())
    return cgear and "cgear" or "pokegear", dark
  end

  function GS.motion()
    if not deps.option then return true end
    return deps.option("ui_motion") ~= false and deps.option("map_motion") ~= "performance"
  end

  -- the skin set to the Gear's theme; nil when the Gear's theme is not one of its skins
  function GS.apply()
    local H = GS.skin()
    if not H then return nil end
    local name, dark = GS.theme()
    if not name then return nil end
    local motion = GS.motion()
    local key = name .. (dark and ":dark" or ":light") .. (motion and "" or ":still")
    if key ~= state.key then
      H.skinName = name
      H.dark = dark and true or false
      H:setVariant(H.dark)
      H.motionEnabled = motion
      state.key = key
    end
    return H
  end

  return GS
end
