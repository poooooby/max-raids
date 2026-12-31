-- A Max Raid (Sword / Shield's Max Raid Battles, on the Gen 3 games): a giant Gigantamax boss from
-- the Giga Megas pack (data/raid_bosses.lua over data/raid_sprites.lua, baked by tools/raid_pack.py)
-- against four of the party, in the 3D den (src/raid_scene.lua) on a layer of its own over the
-- field (src/layer.lua), drawn at the window's resolution.
--
-- This file is the raid's controller: the boss's pictures and cry (one boss in memory at a time,
-- released when the raid closes), the four who fight (copies of the party's Pokemon; their back
-- pictures fetched in the update step - an animated sprite mod redraws them into a canvas, which
-- must never happen inside a draw), the intro, the HUD and the battle pad.
--   Rd = raid(mod, { N, Bosses, Sprites, Scene, Pad, HD, padOnSecond, onOpen, onClose })
--   Rd.open(key) ; Rd.close() ; Rd.active() ; Rd.update(dt) ; Rd.input(input) ; Rd.pointer(ev)
--   Rd.draw(G, w, h) ; Rd.state()

return function(mod, deps)
  local N, Bosses, Sprites, Scene, Pad = deps.N, deps.Bosses, deps.Sprites, deps.Scene, deps.Pad
  local BattlerHud = deps.BattlerHud
  local Rewards = deps.Rewards
  local Fx, MoveFx = deps.Fx, deps.MoveFx
  local Sounds = deps.Sounds
  local Music, MusicData = deps.Music, deps.MusicData
  local Battle, Sim = deps.Battle, deps.Sim
  local R = N.RAID
  local floor, max, min = math.floor, math.max, math.min
  local sin, cos, pi, sqrt, abs = math.sin, math.cos, math.pi, math.sqrt, math.abs
  -- the words' language (src/i18n.lua; deps.T): English as it is without it
  local function plainWords(s, ...) if select("#", ...) > 0 then return s:format(...) end return s end
  local T = deps.T or setmetatable({ mark = function(s) return s end, c = function(_, s, ...) return plainWords(s, ...) end,
    game = plainWords, t = plainWords }, { __call = function(_, s, ...) return plainWords(s, ...) end })

  local Rd = { N = N, Bosses = Bosses, Sprites = Sprites, Scene = Scene, Fx = Fx, MoveFx = MoveFx }
  Rd.music_ = Music
  Rd.T = T
  -- an animation frame lasts AnimationSpeed of these (the pack's metrics, Essentials' units)
  Rd.ANIM_UNIT_S = 1 / 20

  -- an engine module (found ones kept: a mod's require makes garbage each call, and some are
  -- looked up while drawing)
  local engineMods = {}
  local function engine(name)
    local m = engineMods[name]
    if m then return m end
    local ok
    ok, m = pcall(require, name)
    m = ok and type(m) == "table" and m or nil
    engineMods[name] = m
    return m
  end
  -- the battle log (src/raid_log.lua), in Ultra Space's look: none without either
  local Lg = deps.makeRaidLog and deps.UltraUI and deps.makeRaidLog(mod, { T = T, UI = deps.UltraUI,
    icon = BattlerHud and BattlerHud.icon, typeRGB = Battle and Battle.TYPE_RGB }) or nil
  Rd.Log = Lg
  -- a moment for the achievements (deps.note; nothing without them), never an error in the raid
  local function note(what, ...)
    if deps.note then pcall(deps.note, what, ...) end
  end
  local Pokemon = engine("src.core.game3.pokemon")
  local Runtime = engine("src.core.game3.runtime")
  local Audio = engine("src.core.game3.audio")
  local SeIds = engine("src.core.game3.se_ids")
  local Warm = engine("src.core.game3.warm")
  local Summary = engine("src.core.game3.summary_data")

  local function drawPixel(...)
    local HD = deps.HD
    if HD then return HD.drawPixel(...) end
    return love.graphics.draw(...)
  end
  Rd.drawPixel = drawPixel

  -- ------- the bosses

  function Rd.boss(key)
    local b, sp = Bosses[key], Sprites[key]
    if type(b) ~= "table" or type(sp) ~= "table" then return nil end
    return b, sp
  end

  -- the boss's size against a member's: by its height (data/raid_rules.lua SIZE)
  function Rd.sizeOf(key)
    local sp = Sprites[key]
    local S = R.SIZE
    local u = ((sp and sp.height or S.H0) - S.H0) / (S.H1 - S.H0)
    return S.MIN + (S.MAX - S.MIN) * max(0, min(1, u))
  end

  -- a picture of the mod's: the Image, and (keep = true) its ImageData too, for measuring
  -- (read: another mod's reader for its own files - src/raid_api.lua's art)
  local function imageOf(path, keep, read)
    if not (love and love.graphics and mod.read) then return nil end
    local data
    local ok, img = pcall(function()
      local bytes
      if read then bytes = read(path) else bytes = mod:read(path) end
      if not bytes then return nil end
      data = love.image.newImageData(love.filesystem.newFileData(bytes, path:match("[^/]+$")))
      local i = love.graphics.newImage(data)
      i:setFilter("nearest", "nearest")
      return i
    end)
    if not ok then mod.log:warn("raid picture %s failed to load: %s", path, tostring(img)) end
    if not keep and data then pcall(data.release, data) end
    return ok and img or nil, keep and data or nil
  end
  Rd.imageOf = imageOf

  -- the opaque part of a w x h region of image data at (x, y): x0, y0, x1, y1 in the region
  local function boxOf(data, x, y, w, h)
    local x0, y0, x1, y1 = w, h, -1, -1
    for yy = 0, h - 1 do
      for xx = 0, w - 1 do
        local _, _, _, a = data:getPixel(x + xx, y + yy)
        if a > 0.1 then
          if xx < x0 then x0 = xx end
          if xx > x1 then x1 = xx end
          if yy < y0 then y0 = yy end
          if yy > y1 then y1 = yy end
        end
      end
    end
    if x1 < x0 then return { 0, 0, w, h } end
    return { x0, y0, x1 + 1, y1 + 1 }
  end
  Rd.boxOf = boxOf

  -- the loaded boss: { key, sheet, quads, cell, box, sp, b, cry }
  local loaded = nil
  function Rd.release()
    if not loaded then return end
    -- (a Dynamax boss's picture is the engine's / its sprite mod's: theirs to keep)
    if loaded.sheet and loaded.sheet.release and not loaded.dyna then pcall(loaded.sheet.release, loaded.sheet) end
    if loaded.cry and loaded.cry.release then pcall(loaded.cry.release, loaded.cry) end
    loaded = nil
  end
  -- (shiny: the shiny sheet; left out, the raid's own roll - Rd.shinyKey, the shiny boss's key)
  function Rd.load(key, shiny)
    if shiny == nil then shiny = Rd.shinyKey ~= nil and Rd.shinyKey == key end
    if loaded and loaded.key == key and loaded.shiny == (shiny == true) then return loaded end
    Rd.release()
    local b, sp = Rd.boss(key)
    if not b then return nil end
    if sp.dyna then
      -- a Dynamax boss: the game's front picture (its sprite mod's, animated), fetched in the
      -- update step (Rd.stepBossPic) - a sprite mod redraws it into a canvas at each ask
      loaded = { key = key, shiny = shiny == true, dyna = true, slot = sp.slot, quads = {}, cell = 64, sp = sp, b = b,
        box = { 0, 0, 64, 64 } }
      Rd.stepBossPic()
      return loaded.sheet and loaded or nil
    end
    -- (another mod's own sheet, read from its files; one of the pack's forms under its own key)
    local sheet, data
    if sp.art then
      sheet, data = imageOf((shiny and sp.shinySheet) or sp.sheet, true, sp.read)
    else
      sheet, data = imageOf("assets/bosses/" .. (b.form or key) .. ((shiny and sp.shiny) and "_shiny" or "") .. ".png", true)
    end
    if not sheet then return nil end
    -- its feet and width from the first frame (the pad stands it there)
    local box = data and boxOf(data, 0, 0, sp.cell, sp.cell) or { 0, 0, sp.cell, sp.cell }
    if data then pcall(data.release, data) end
    local quads = {}
    local sw, sh = sheet:getDimensions()
    for i = 1, sp.frames do
      local c, r0 = (i - 1) % sp.cols, floor((i - 1) / sp.cols)
      quads[i] = love.graphics.newQuad(c * sp.cell, r0 * sp.cell, sp.cell, sp.cell, sw, sh)
    end
    loaded = { key = key, shiny = shiny == true, sheet = sheet, quads = quads, cell = sp.cell, sp = sp, b = b, box = box,
      redCloud = sp.redCloud }
    return loaded
  end
  function Rd.loadedKey() return loaded and loaded.key or nil end

  -- the frame shown at time t (seconds): image, quad, cell
  function Rd.frameAt(key, t)
    local L = Rd.load(key)
    if not L then return nil end
    local unit = (L.sp.speed and L.sp.speed[1] or 2) * Rd.ANIM_UNIT_S
    local i = floor((t or 0) / unit) % #L.quads + 1
    return L.sheet, L.quads[i], L.cell
  end

  -- the effects volume the game is set to (0..1)
  local function sfxGain()
    if Audio and type(Audio._sfxVolume) == "number" then return Audio._sfxVolume end
    return 1
  end

  -- the boss's cry: the pack's .ogg, at the game's effects volume; a Dynamax boss's the game's own
  -- a shiny Pokemon's sparkle (the games' as one appears): stars bursting round it, a flash, SE_SHINY
  function Rd.shinySparkle(b)
    local A = b and Rd.placeOf and Rd.placeOf(b)
    if Sounds and Sounds.CATCH.shiny then Rd.se(Sounds.CATCH.shiny) end
    if not (Fx and A) then return end
    for j = 1, 14 do
      local th = j / 14 * 2 * math.pi
      local p = Fx.emit("twinkle", A.X + math.cos(th) * A.h * 0.35, A.Y + math.sin(th) * A.h * 0.35, A.Z + 0.3,
        math.cos(th) * 1.2, math.sin(th) * 1.2, 0, 1.1, A.h * 0.03, 1, 0.95, 0.55, 1)
      if p then p.grow = 0 end
    end
    for j = 1, 4 do
      Fx.emit("twinkle", A.X + (j - 2.5) * A.h * 0.2, A.Y + A.h * 0.15 * ((j % 2) * 2 - 1), A.Z + 0.35, 0, 0.2, 0,
        0.9, A.h * 0.07, 1, 1, 0.8, 1)
    end
    Fx.emit("light", A.X, A.Y, A.Z + 0.3, 0, 0, 0, 0.6, A.h * 1.8, 1, 0.95, 0.6, 0.5)
  end

  -- a Dynamax Pokemon's cry (a route one's boss, one of the four grown giant): its own cry played
  -- lower and slower, as the much bigger creature - the engine's cry (or a cry mod's) then its voice
  -- pitched to GIANT_CRY (a Source's pitch slows it with it: 0.8 is ~4 semitones down, 25% longer).
  -- Every boss's cry is this: a Gigantamax one's is its species' own, deepened the same way.
  Rd.GIANT_CRY = 0.8
  function Rd.bigCry(species)
    if not (species and Audio and Audio.playCry) then return false end
    local ok = pcall(Audio.playCry, species)
    local src = ok and Audio._crySource
    if src and src.setPitch then pcall(src.setPitch, src, Rd.GIANT_CRY) end
    return ok
  end

  function Rd.cry(key)
    local L = Rd.load(key)
    if not L then return false end
    if L.dyna then return Rd.bigCry(L.slot) end
    -- (a Gigantamax boss, or another mod's art without a cry of its own: its species' cry deepened -
    -- the species as its battle and its catch take it)
    if not (L.sp.art and L.sp.cryPath) then
      local b = L.b or {}
      local sp = L.sp.slot or b.slot
      if not sp and b.national and Pokemon and Pokemon.speciesFromNational then
        local ok, s = pcall(Pokemon.speciesFromNational, b.national)
        sp = ok and s or nil
      end
      return Rd.bigCry(sp)
    end
    if not (love and love.audio and love.sound) then return false end
    if not L.cry then
      local ok, sd = pcall(function()
        local bytes = L.sp.read(L.sp.cryPath)
        return bytes and love.sound.newSoundData(love.filesystem.newFileData(bytes, key .. ".ogg"))
      end)
      if not (ok and sd) then return false end
      L.cry = sd
    end
    local g = sfxGain()
    if g <= 0 then return true end
    local ok, src = pcall(love.audio.newSource, L.cry, "static")
    if not ok then return false end
    pcall(src.setVolume, src, min(1, g))
    pcall(src.play, src)
    return true
  end

  -- ------- the four who fight

  local function party()
    local s = Runtime and Runtime.getSession and Runtime.getSession()
    return s and s.party or {}
  end
  local function isEgg(mon)
    if Pokemon and Pokemon.isEgg then
      local ok, egg = pcall(Pokemon.isEgg, mon)
      if ok then return egg == true end
    end
    return type(mon) == "table" and mon.isEgg == true
  end

  -- the first four of the party that are not eggs (the den screen will let the player pick)
  function Rd.lineup()
    local out = {}
    for _, mon in ipairs(party()) do
      if #out >= 4 then break end
      if not isEgg(mon) then out[#out + 1] = { mon = mon } end
    end
    return out
  end

  -- a member's back picture now (an animated sprite mod answers each call with the moment's
  -- frame, redrawing it into a canvas: so only from the update step)
  local function backPicOf(mon)
    if not Pokemon then return nil end
    local fn = Pokemon.monBackPic or Pokemon.backPic
    local ok, pic = pcall(fn, mon)
    if ok and type(pic) == "table" and pic.image then return pic end
    ok, pic = pcall(Pokemon.monFrontPic or Pokemon.frontPic, mon)
    if ok and type(pic) == "table" and pic.image then return pic end
    return nil
  end

  -- the opaque box of a picture, read back through a canvas (update step only), in its own units
  local function opaqueBox(image, quad)
    local G = love.graphics
    local iw, ih = image:getDimensions()
    local qx, qy, qw, qh = 0, 0, iw, ih
    if quad then qx, qy, qw, qh = quad:getViewport() end
    local ok, data = pcall(function()
      local c = G.newCanvas(qw, qh, { dpiscale = 1 })
      G.push("all")
      G.setCanvas(c)
      G.origin()
      G.setShader()
      G.setBlendMode("alpha")
      G.clear(0, 0, 0, 0)
      G.setColor(1, 1, 1, 1)
      if quad then G.draw(image, quad, 0, 0) else G.draw(image, 0, 0) end
      G.pop()
      local d = c:newImageData()
      c:release()
      return d
    end)
    if not (ok and data) then return { 0, 0, qw, qh } end
    local pw, ph = data:getDimensions()
    local b = boxOf(data, 0, 0, pw, ph)
    data:release()
    local kx, ky = qw / pw, qh / ph
    return { b[1] * kx, b[2] * ky, b[3] * kx, b[4] * ky }
  end

  -- each member's picture as the den draws it, refreshed in the update step:
  -- { image, quad, box, cell } (box in the quad's units; cell the pic's height, 64)
  -- what the HUD shows of a member (the update step): name, level, HP, gender, EXP share, icon
  local function memberInfo(m)
    local mon = m.mon
    local info = m.info or {}
    m.info = info
    if not info.name then
      local name = "?"
      if Pokemon and Pokemon.displayName then
        local ok, n = pcall(Pokemon.displayName, mon)
        if ok and type(n) == "string" then name = n end
      end
      info.name = name
      if Summary and Summary.gender then
        local ok, g = pcall(Summary.gender, mon)
        info.gender = ok and g or ""
      end
      if Pokemon and Pokemon.monIcon then
        local ok, ic = pcall(Pokemon.monIcon, mon)
        if ok and type(ic) == "table" then info.icon = ic end
      end
    end
    info.level = tonumber(mon.level) or 1
    info.maxHp = tonumber(mon.maxHp) or 0
    info.hp = m.b and floor((m.b.dispHp or 0) + 0.5) or (tonumber(mon.hp) or 0)
    -- (the EXP bar, worked out once: a raid's copies gain none, and its look-up made a table and a
    -- closure every frame)
    if info.exp == nil then
      info.exp = 0
      if Summary and Summary.expProgress then
        local okG, gr = pcall(function() return Pokemon.growthRate(Pokemon.speciesOf(mon)) end)
        local ok, e = pcall(Summary.expProgress, mon, okG and gr or nil)
        if ok and type(e) == "table" then info.exp = tonumber(e.progressPercent) or 0 end
      end
    end
  end
  Rd.memberInfo = memberInfo

  -- gen3-hd-sprites hands out a 64 x 64 stand-in cropped for the battle's own framing, and tags it
  -- with the whole frame at its full resolution: { texture, quad, scale (the frame's px to the
  -- stand-in's) } (its exports.tagOf), drawn here instead - the stand-in cut big Pokemon off
  -- (its tagOf found once: the look-up and a closure each call were garbage every frame)
  local hdTag = nil
  local function hdTagOf(image)
    if hdTag == nil then
      local okL, lib = pcall(function() return mod.find and mod:find("gen3-hd-sprites") end)
      local ex = okL and lib and lib.exports
      hdTag = type(ex) == "table" and type(ex.tagOf) == "function" and ex.tagOf or false
    end
    if not hdTag then return nil end
    local ok, spec = pcall(hdTag, image)
    if ok and type(spec) == "table" and spec.texture then return spec end
    return nil
  end
  Rd.hdTagOf = hdTagOf

  -- the boss's icon for the target pills, as a party icon { image, quads, frames, w }: the pack's
  -- own (assets/bosses/icons/<KEY>.png, two 64 x 64 frames; its shiny one for a shiny boss), else
  -- the game's icon of its species; false when there is none
  local function bossIconOf(r)
    local sp = r.key and Sprites[r.key]
    local art = type(sp) == "table" and sp.art
    if not (r.key and Bosses and Bosses[r.key]) or (Bosses[r.key] and Bosses[r.key].dyna) or (art and not sp.iconPath) then
      if Pokemon and Pokemon.monIcon and r.boss and r.boss.mon then
        local ok, ic = pcall(Pokemon.monIcon, r.boss.mon)
        if ok and type(ic) == "table" then return ic end
      end
      return false
    end
    local ok, ic = pcall(function()
      -- (another mod's art its own icon; one of the pack's forms under its own key)
      local form = Bosses[r.key].form or r.key
      local bytes = art and sp.read(sp.iconPath)
        or mod:read("assets/bosses/icons/" .. form .. (r.shiny and "_shiny" or "") .. ".png")
        or mod:read("assets/bosses/icons/" .. form .. ".png")
      if not bytes then return nil end
      local img = love.graphics.newImage(love.image.newImageData(love.filesystem.newFileData(bytes, "icon.png")))
      img:setFilter("nearest", "nearest")
      local s = img:getHeight()
      local n = max(1, floor(img:getWidth() / s))
      local quads = {}
      for f = 0, n - 1 do quads[f] = love.graphics.newQuad(f * s, 0, s, s, img:getWidth(), s) end
      return { image = img, quads = quads, frames = n, w = s }
    end)
    return ok and ic or false
  end

  local function memberPics(r)
    if r.boss and r.bossIcon == nil then r.bossIcon = bossIconOf(r) end
    for _, m in ipairs(r.members) do
      memberInfo(m)
      local pic = backPicOf(m.mon)
      if pic then
        local img = pic.image
        -- its whole picture: gen3-hd-sprites' full frame when the pic is its cropped stand-in; else
        -- the provider's own crop when it gives one, else the whole image - a sprite mod may paint a
        -- big Pokemon on a canvas larger than the 64 x 64 it reports (g9-battle-sprites-gen3:
        -- Rapidash 76 x 78), and a 64 x 64 corner of it cut the head off
        local tag = hdTagOf(img)
        local tagScale = 1
        local srcQuad = pic.quad
        if tag then
          img, srcQuad, tagScale = tag.texture, tag.quad, tonumber(tag.scale) or 1
        end
        local iw, ih = img:getDimensions()
        local qx, qy, w, h = 0, 0, iw, ih
        if srcQuad and srcQuad.getViewport then qx, qy, w, h = srcQuad:getViewport() end
        m.draw = m.draw or {}
        local d = m.draw
        d.image = img
        local fresh = false
        if not d.quad or d.qw ~= w or d.qh ~= h or d.qx ~= qx or d.qy ~= qy or d.src ~= img then
          d.quad = love.graphics.newQuad(qx, qy, w, h, iw, ih)
          fresh = d.qw ~= w or d.qh ~= h
          d.qx, d.qy, d.qw, d.qh, d.src = qx, qy, w, h, img
        end
        -- (one scale for every member: the size the provider reports, so a big one is drawn bigger)
        d.cell = (pic.h or 64) / tagScale
        d.hd = tag ~= nil
        if not d.box or fresh then d.box = opaqueBox(img, d.quad) end
      end
    end
  end

  -- a Gigantamaxed member's own form: the pack's back sheet for its G-Max Move's species
  -- (assets/bosses/backs/<KEY>.png, data/raid_sprites.lua `back`), loaded at its Gigantamax (the update
  -- step) - { image, quads, cell, box (frame 1's opaque box), speed } or false
  Rd.GMAX_BACK_K = 1.0    -- its form this much taller than its own picture, before the giant's scale
  function Rd.gmaxBackFor(m)
    local b = m.b
    if not (b and b.gmaxId) then return false end
    local nat = Pokemon and Pokemon.national and select(2, pcall(Pokemon.national, b.species)) or nil
    local pick
    for _, key in ipairs(Bosses.ORDER or {}) do
      local rec, sp = Bosses[key], Sprites[key]
      if rec and sp and sp.back and rec.gmax == b.gmaxId and (not pick or rec.national == nat) then pick = key end
    end
    if not pick then return false end
    local sp, B = Sprites[pick], Sprites[pick].back
    local shiny = Pokemon and Pokemon.isShiny and select(2, pcall(Pokemon.isShiny, m.orig or m.mon)) == true
    local path = "assets/bosses/backs/" .. pick .. ((shiny and sp.shiny) and "_shiny" or "") .. ".png"
    local img, data = imageOf(path, true)
    if not img then return false end
    local box = data and boxOf(data, 0, 0, B.cell, B.cell) or { 0, 0, B.cell, B.cell }
    if data then pcall(data.release, data) end
    local quads = {}
    local sw, sh = img:getDimensions()
    for i = 1, B.frames do
      local c, r0 = (i - 1) % B.cols, floor((i - 1) / B.cols)
      quads[i] = love.graphics.newQuad(c * B.cell, r0 * B.cell, B.cell, B.cell, sw, sh)
    end
    return { image = img, quads = quads, cell = B.cell, box = box, speed = sp.speed and sp.speed[1] or 2, key = pick }
  end

  -- what a member is drawn as: its own picture, or - Gigantamaxed, grown past halfway - its form's
  -- animated back sheet, sized against its own picture (Rd.GMAX_BACK_K)
  function Rd.memberPicNow(m, now)
    local d = m.draw
    local G = m.gmaxSheet
    if not (d and G and (m.giant or 0) > 0.5 and d.box) then return d end
    local gd = m.gdraw or {}
    m.gdraw = gd
    local unit = G.speed * Rd.ANIM_UNIT_S
    gd.image, gd.quad, gd.box = G.image, G.quads[floor((now or 0) / unit) % #G.quads + 1], G.box
    local ownH = max(1, d.box[4] - d.box[2])
    local formH = max(1, G.box[4] - G.box[2])
    gd.cell = d.cell * formH / (ownH * Rd.GMAX_BACK_K)
    gd.hd, gd.shrink, gd.giant, gd.gmax = false, d.shrink, d.giant, false
    return gd
  end

  -- a Dynamax boss's picture now (the update step, and once at its load): its front picture, whole
  -- (gen3-hd-sprites' full frame, a provider's own crop), its opaque box measured when the frame's
  -- size changes; frameAt then hands it out as the pack's sheets are
  function Rd.stepBossPic()
    local L = loaded
    if not (L and L.dyna and Pokemon) then return end
    local fn = Pokemon.frontPic
    if not fn then return end
    local ok, pic = pcall(fn, L.slot, 0, L.shiny, 0)
    if not (ok and type(pic) == "table" and pic.image) then return end
    local img, srcQuad, tagScale = pic.image, pic.quad, 1
    local tag = hdTagOf(img)
    if tag then img, srcQuad, tagScale = tag.texture, tag.quad, tonumber(tag.scale) or 1 end
    local iw, ih = img:getDimensions()
    local qx, qy, w, h = 0, 0, iw, ih
    if srcQuad and srcQuad.getViewport then qx, qy, w, h = srcQuad:getViewport() end
    local fresh = false
    if not L.quads[1] or L.qw ~= w or L.qh ~= h or L.qx ~= qx or L.qy ~= qy or L.sheet ~= img then
      L.quads[1] = love.graphics.newQuad(qx, qy, w, h, iw, ih)
      fresh = L.qw ~= w or L.qh ~= h or L.sheet ~= img
      L.qx, L.qy, L.qw, L.qh = qx, qy, w, h
    end
    L.sheet = img
    L.cell = (pic.h or 64) / tagScale
    if fresh or not L.measured then
      L.box = opaqueBox(img, L.quads[1])
      L.measured = true
    end
  end

  -- ------- open and close

  local r = nil
  function Rd.active() return r ~= nil end
  function Rd.current() return r end

  -- ------- the raid's phases and menus (data/raid_phases.lua): Rd.go and Rd.setMenu are the only
  -- ways either changes; each change is checked against the data's `to` (a move it does not list is
  -- logged, never refused) and kept in r.trail, the last TRAIL_N changes, for Rd.state() and drivers

  local Phases = deps.Phases or { PHASES = {}, MENUS = {} }
  Rd.PHASES, Rd.MENUS = Phases.PHASES, Phases.MENUS
  Rd.TRAIL_N = 16
  local NO_ROW = {}
  -- the current phase's row (an empty one between raids or for a phase the data lacks)
  local function phaseRow() return r and Rd.PHASES[r.phase or ""] or NO_ROW end
  Rd.phaseRow = phaseRow
  local function remember(kind, from, to)
    local tr = r.trail
    if not tr then tr = {}; r.trail = tr end
    if #tr >= Rd.TRAIL_N then table.remove(tr, 1) end
    tr[#tr + 1] = { t = r.t or 0, kind = kind, from = from, to = to }
  end
  function Rd.go(to)
    if not r then return false end
    local from = r.phase
    if from == to then return true end
    local row = from and Rd.PHASES[from]
    if not Rd.PHASES[to] then
      mod.log:warn("raid phase %q is not in data/raid_phases.lua; add it there", tostring(to))
    elseif row and not (row.to and row.to[to]) then
      mod.log:warn("raid phase %s -> %s is not listed in data/raid_phases.lua; add it to %s.to if it is meant",
        tostring(from), tostring(to), tostring(from))
    end
    r.phase, r.phaseT = to, r.t or 0
    remember("phase", from, to)
    -- (the catch's menu is done with once it is left: nothing after it reads a stale one)
    if from == "catch" and r.cmd and (r.cmd.menu == "catchq" or r.cmd.menu == "ballbox") then r.cmd = nil end
    return true
  end
  -- the command menu (r.cmd.menu) set, its cursor with it; the menu it came from kept for Back
  function Rd.setMenu(menu, cursor)
    local c = r and r.cmd
    if not c then return false end
    if not Rd.MENUS[menu] then
      mod.log:warn("raid menu %q is not in data/raid_phases.lua; add it there", tostring(menu))
    end
    if c.menu ~= menu then
      c.from = c.menu
      remember("menu", c.menu, menu)
    end
    c.menu = menu
    if cursor then c.cursor = cursor end
    return true
  end

  -- the boss's music: the first of these the game has
  Rd.SONGS = { "MUS_VS_RAYQUAZA", "MUS_VS_MEWTWO", "MUS_VS_REGI", "MUS_VS_LEGEND", "MUS_RG_VS_LEGEND", "MUS_VS_CHAMPION" }
  local function playSong(names)
    if not (Audio and Audio.songs) then return nil end
    local ok, songs = pcall(Audio.songs)
    if not (ok and type(songs) == "table") then return nil end
    for _, name in ipairs(names) do
      local id = songs[name]
      if id then
        if Audio.fadeOutAndPlay then pcall(Audio.fadeOutAndPlay, id) elseif Audio.playSong then pcall(Audio.playSong, id) end
        return name
      end
    end
    return nil
  end

  -- the battle: the four as copies (src/battle.lua), the boss at its tier, the turns (src/raid_sim.lua);
  -- each member's `b` is its battler and its `mon` the copy from then on (the HUD and the summary
  -- show the raid's HP, never the save's)
  local function setupBattle(members)
    if not (Battle and Sim) then return end
    local gen = love and love.math and love.math.newRandomGenerator(os.time())
    local rng = function(lo, hi) return gen and gen:random(lo, hi) or math.random(lo, hi) end
    r.rng = rng
    r.boss = Battle.boss(r.key, rng)
    local rec = Bosses[r.key] or {}
    -- (a legendary key opened without the den screen is one all the same)
    r.legend = r.legend or rec.legend or nil
    -- shiny? 1 in 4096, a Dynamax Crystal's legendary raid 1 in 300 (shown from the start: its shiny
    -- sheet, sparkling as it appears); another mod's boss may fix it or give its own odds
    local SH = R.SHINY or { ODDS = 4096, ADVENTURE = 300 }
    local odds = r.legend and SH.ADVENTURE or SH.ODDS
    if type(rec.shiny) == "number" and rec.shiny >= 1 then odds = floor(rec.shiny) end
    if Rd.FORCE_SHINY ~= nil then r.shiny = Rd.FORCE_SHINY
    elseif type(rec.shiny) == "boolean" then r.shiny = rec.shiny
    else r.shiny = rng(1, odds) == 1 end
    -- (a warp ride's hole: its own shiny chance, in percent, on top)
    Rd.shinyKey = r.shiny and r.key or nil
    if r.boss then r.boss.shiny = r.shiny end
    local list = {}
    for i, m in ipairs(members) do
      m.orig = m.mon
      m.b = Battle.member(m.mon)
      m.mon = m.b.mon
      m.b.dispHp, m.b.dispTarget = tonumber(m.mon.hp) or 0, tonumber(m.mon.hp) or 0
      list[i] = m.b
    end
    if not r.boss then return end
    r.boss.dispHp, r.boss.dispTarget = r.boss.mon.hp, r.boss.mon.hp
    r.adapter = Battle.adapter(rng)
    -- (another mod's boss may set its own turns and knock-outs)
    local rules = R
    if tonumber(rec.turns) or tonumber(rec.faints) then
      rules = setmetatable({ TURNS = tonumber(rec.turns) or R.TURNS, FAINTS = tonumber(rec.faints) or R.FAINTS }, { __index = R })
    end
    r.sim = Sim.new{ boss = r.boss, members = list, adapter = r.adapter, rng = rng, rules = rules,
      words = deps.Gmax and deps.Gmax.WORDS or nil, teamWords = deps.TeamMoves }
    r.log = Lg and Lg.new() or nil
  end

  -- the raid itself begins: the intro from the close-up on the party
  local function begin(members)
    if Scene and Scene.resetEffects then Scene.resetEffects() end
    r.t, r.members, r.cues, r.hud = 0, members, {}, 0
    -- (another mod's raid: its rewards and its ending, unless a Dynamax Crystal put a legend in its
    -- boss's place)
    if r.ext and r.denKey and r.key ~= r.denKey then r.ext = nil end
    r.rewardsSpec = r.ext and r.ext.rewards or nil
    Rd.go("intro")
    r.say = nil
    setupBattle(members)
    if deps.onRaidStart then pcall(deps.onRaidStart, Rd.endInfo(), r.ext) end
    -- (the sounds to bake ahead: the list grows by the four who went in, Rd.stepWarm)
    if Scene then
      Scene.setTime(0)
      Scene.shot("close", 0)
    end
    -- (the raid's own track; the game's legendary battle music without it)
    r.song = Rd.music("battle") or playSong(Rd.SONGS)
  end

  -- straight into a raid (drivers, tests): no den screen
  function Rd.open(key, opts)
    if r then return false, "busy" end
    if not Rd.boss(key) then return false, "unknown boss" end
    if not Rd.load(key) then return false, "no pictures" end
    r = { key = key, den = opts and opts.den }
    r.ext = opts and (opts.ext or (opts.den and opts.den.ext)) or nil
    if Fx then Fx.clear() end
    begin((opts and opts.members) or Rd.lineup())
    if deps.onOpen then deps.onOpen(r) end
    return true
  end

  -- ------- the den screen: what a den holds today, and the four who go in

  -- the den screen (src/den_screen.lua): the four slots, PARTY / PC, START / EXIT
  -- (a game without the Ultra Beasts: HeartGold, unless another mod brings them)
  function Rd.noBeasts()
    return deps.gen4 ~= nil and not (deps.gen4.hasNational and deps.gen4.hasNational(793))
  end
  local Den = deps.makeDen and deps.makeDen(mod, { Rd = Rd, Bosses = Bosses, Battle = Battle, Pick = deps.Pick, Pad = Pad, T = T, cjk = deps.cjk,
    UI = deps.UltraUI, makeUltraScreen = deps.makeUltraScreen, makeDenLobby = deps.makeDenLobby,
    boxes = deps.gen4 and deps.gen4.boxes }) or nil
  Rd.Den = Den

  -- the den screen takes no presses for this long after it opens
  Rd.DEN_ARM_S = 0.25

  -- ------- the music (src/raid_music.lua, data/raid_music.lua): the Basic set for a red den (a Pokemon
  -- of the route, Dynamaxed), the Max set for a purple one (Gigantamax) and a legendary raid; `what`
  -- "den" (its adventure track), "battle" (a legendary raid's own, Eternatus' own) or "capture"
  function Rd.musicFor(what, key, legend)
    key = key or (r and r.key)
    legend = legend == nil and r and r.legend or legend
    local basic = type(key) ~= "string" or (key:match("^DYNA:") ~= nil and not legend)
    -- (another mod's boss names its set: "basic", "max", or "legend" - the Max set, the legend's battle)
    local own = type(key) == "string" and Bosses[key] and Bosses[key].music or nil
    if own then
      basic = own == "basic"
      if own == "legend" then legend = true end
    end
    local set = basic and "basic" or "max"
    if what == "den" then return set .. "_adventure" end
    if what == "capture" then return set .. "_capture" end
    local b = key and Bosses[key]
    if b and MusicData and tonumber(b.national) == MusicData.ETERNATUS then return "max_battle_eternatus" end
    if legend then return "max_battle_legend" end
    return set .. "_battle"
  end
  function Rd.music(what)
    if not Music then return false end
    local name = Rd.musicFor(what)
    local ok, played = pcall(Music.play, name)
    return ok and played and name or false
  end

  function Rd.openDen(den)
    if r then return false, "busy" end
    if type(den) ~= "table" then return false, "no den" end
    if not Den then return false, "no den screen" end
    r = { den = den, key = den.active and not den.done and den.boss or nil, t = 0, cues = {}, hud = 0, ext = den.ext }
    Rd.go("den")
    Den.open(r)
    if r.key and not Rd.load(r.key) then r.key = nil end
    -- (what the den holds of itself, for putting a Dynamax Crystal away again)
    r.denKey = r.key
    if deps.onOpen then deps.onOpen(r) end
    Rd.music("den")
    note("den")
    return true
  end

  -- from the den screen into the raid with the slots' Pokemon (slot order): the screen fades to
  -- black (OUT), holds (BLACK, and longer until the battlefield and the effects are made), the raid
  -- begins and fades in (IN) with its intro held until it has, so the camera's pull-back starts on a
  -- clear screen. In the black the making runs a step a frame for up to WARM_S of each, so a slow
  -- device's frames stay short; the sounds warm with WARM_SE_S more.
  Rd.DEN_FADE = { OUT = 0.45, BLACK = 0.25, IN = 0.7, WARM_S = 0.012, WARM_SE_S = 0.008 }
  -- ------- the Dynamax Crystal (National Dex's item): at any den, a legendary Pokemon's raid instead
  -- (the den itself left as it is); spent only when the raid starts
  local function crystalId()
    local dx = Rewards and Rewards.dynamax and Rewards.dynamax()
    return dx and dx.ids and dx.ids.DYNAMAX_CRYSTAL or nil
  end
  function Rd.crystals()
    local id = crystalId()
    local s = Runtime and Runtime.getSession and Runtime.getSession()
    local Bag = engine("src.core.game3.bag")
    if not (id and s and Bag and Bag.get) then return 0 end
    local ok, n = pcall(Bag.get, s.bag, id)
    return ok and tonumber(n) or 0
  end
  function Rd.useCrystal()
    if not (r and r.phase == "den" and Den) or r.starting or r.legend or Rd.crystals() < 1 then return false end
    local Dy = deps.Dyna
    local key = Dy and Dy.pickLegend(function(lo, hi) return love.math.random(lo, hi) end)
    if not (key and Rd.load(key)) then
      if r.key then Rd.load(r.key) end
      return false
    end
    r.key, r.legend, r.warm = key, true, nil
    r.cursor = 5
    if Sounds then Rd.se(Sounds.EVENT.dmaxOn) end
    Rd.music("den")
    return true
  end
  function Rd.putCrystalAway()
    if not (r and r.phase == "den" and r.legend) or r.starting then return false end
    r.key, r.legend, r.warm = r.denKey, nil, nil
    if r.key and not Rd.load(r.key) then r.key = nil end
    r.cursor = r.key and 7 or 6
    Rd.music("den")
    return true
  end

  function Rd.denStart()
    if not (r and r.phase == "den" and (r.key or r.ultra) and Den) or r.starting then return false end
    -- (an Ultra Wormhole: into the warp ride, and at its end a battle of the game's own - one of the
    -- party able to battle is all it needs)
    if r.ultra then
      if not (Rd.Ride and Den.ultraReady and Den.ultraReady(r)) then return false end
      r.starting = { t0 = r.t, ride = true }
      r.denMenu, r.denParty, r.denBox = nil, nil, nil
      return true
    end
    local members = Den.members(r)
    if #members == 0 then return false end
    -- (a legendary Pokemon's raid spends its Dynamax Crystal)
    if r.legend then
      local id, s = crystalId(), Runtime and Runtime.getSession and Runtime.getSession()
      local Bag = engine("src.core.game3.bag")
      if not (id and s and Bag and Rd.crystals() > 0 and pcall(Bag.remove, s.bag, id, 1)) then return false end
    end
    r.starting = { t0 = r.t, members = members }
    r.denMenu, r.denParty, r.denBox = nil, nil, nil
    return true
  end
  -- (each den-screen frame: once the screen is black the battlefield is made a step at a time - its
  -- textures, meshes and the sky's shaders -, then the effects' shaders, unseen; into the raid once
  -- the black has held and all is made)
  local function stepStarting()
    local st = r.starting
    if not st then return end
    if st.ride then return Rd.stepRideStart(st) end
    if not st.made and r.t - st.t0 >= Rd.DEN_FADE.OUT then
      local t0 = love.timer.getTime()
      repeat
        local ok, done = true, true
        if Scene and Scene.warm then ok, done = pcall(Scene.warm) end
        if not ok or done then
          if Fx and Fx.warm and not st.icons then pcall(Fx.warm) end
          if Rd.prepIcons and not st.icons then pcall(Rd.prepIcons) end
          st.icons = true
          -- (the look's shaders, fonts and pictures, a few a step)
          local okL, doneL = true, true
          if Rd.Look then okL, doneL = pcall(Rd.Look.warm, love.graphics.getDimensions()) end
          st.made = not okL or doneL
        end
      until st.made or love.timer.getTime() - t0 >= Rd.DEN_FADE.WARM_S
    end
    if not st.made or r.t - st.t0 < Rd.DEN_FADE.OUT + Rd.DEN_FADE.BLACK then return end
    r.starting = nil
    begin(st.members)
    r.fadeIn = Rd.DEN_FADE.IN
  end

  -- ------- Ultra Space (src/ultra_ride.lua, data/ultra_ride.lua): an Ultra Wormhole's screen (the
  -- rider), the warp ride in its own phase, and at the hole's end the game's own wild battle with a
  -- Pokemon of the world behind it (main's deps.ultraBattle, on src/ultra_world.lua's terrain)

  Rd.Ride, Rd.Ultra = deps.Ride, deps.Ultra
  -- the ride's start: its black held until it is made; its end: the world's white card (WORLD_S, held
  -- up to MAKE_MAX_S more while its battle's world is made), then the battle; the rider's preview
  -- from PREVIEW_AT
  Rd.RIDE = { WORLD_S = 2.6, MAKE_MAX_S = 4, PREVIEW_AT = 0.6 }
  Rd.UltraUI = deps.UltraUI
  -- the best ride so far (save "ultra": { best = light-years, rides }), read at the wormhole's screen
  local function ultraSave()
    local ok, v = pcall(mod.save.get, mod.save, "ultra")
    return ok and type(v) == "table" and v or {}
  end
  function Rd.ultraRecord() return r and r.ultraBest or nil end
  local function noteUltraRide(ly)
    local v = ultraSave()
    v.rides = (tonumber(v.rides) or 0) + 1
    if ly > (tonumber(v.best) or 0) then v.best, r.ultraNewBest = floor(ly), true end
    pcall(mod.save.set, mod.save, "ultra", v)
  end
  -- the rider a wormhole first offers: by the game's version, Emerald by the trainer id
  function Rd.defaultRider()
    local U = Rd.Ultra
    if not U then return "solgaleo" end
    local s = Runtime and Runtime.getSession and Runtime.getSession()
    local v = s and (s.version or (s.profile and s.profile.id)) or nil
    local game = engine("src.core.game3.profile")
    if not v and game and game.forSession then
      local ok, prof = pcall(game.forSession, nil)
      v = ok and prof and prof.id or nil
    end
    v = type(v) == "string" and v:lower() or ""
    for name, key in pairs(U.RIDER_BY_VERSION) do
      if v:find(name, 1, true) then return key end
    end
    local id = s and tonumber(s.trainerId or (s.player and s.player.trainerId)) or 0
    return U.RIDERS[(id % 2) + 1]
  end
  function Rd.switchRider()
    if not (r and r.ultra and Rd.Ultra) or r.starting then return false end
    local list = Rd.Ultra.RIDERS
    for i, key in ipairs(list) do
      if key == r.rider then r.rider = list[i % #list + 1]; break end
    end
    return true
  end
  function Rd.openUltra(den)
    if r then return false, "busy" end
    if type(den) ~= "table" or not den.ultra then return false, "no wormhole" end
    if not (Den and Rd.Ride) then return false, "no warp ride" end
    r = { den = den, ultra = den.ultra, t = 0, cues = {}, hud = 0 }
    r.rider = Rd.defaultRider()
    r.ultraBest = tonumber(ultraSave().best)
    Rd.go("den")
    Den.open(r)
    if deps.onOpen then deps.onOpen(r) end
    Rd.music("den")
    note("den")
    return true
  end

  -- a legendary Pokemon left to catch (the flower's holes hold one only then)
  -- the legendaries behind a hole of `color` still to be met (data/ultra_ride.lua LEGENDS): the
  -- game knows them, they are not caught, and the ones LEGEND_NEEDS names are; species slots
  local function legendsLeft(color, into)
    into = into or {}
    local U = Rd.Ultra
    local list = U and U.LEGENDS and U.LEGENDS[color]
    if not list then return into end
    local s = Runtime and Runtime.getSession and Runtime.getSession()
    local Dex = engine("src.core.game3.dex")
    local Pk = engine("src.core.game3.pokemon")
    local function slotOf(nat)
      local ok, slot = pcall(Pk.speciesFromNational, nat)
      return ok and tonumber(slot) and slot > 0 and slot or nil
    end
    local function caught(slot)
      if not (s and s.dex and Dex and Dex.isCaught) then return false end
      local ok, yes = pcall(Dex.isCaught, s.dex, slot)
      return ok and yes == true
    end
    for _, nat in ipairs(list) do
      local slot = Pk and slotOf(nat)
      if slot and not caught(slot) then
        local ready = true
        for _, need in ipairs(U.LEGEND_NEEDS and U.LEGEND_NEEDS[nat] or {}) do
          local ns = slotOf(need)
          if ns and not caught(ns) then ready = false end
        end
        if ready then into[#into + 1] = slot end
      end
    end
    return into
  end
  Rd.legendsLeft = legendsLeft
  local function legendLeft(color) return #legendsLeft(color) > 0 end
  Rd.legendLeft = legendLeft

  -- the Pokemon at the end of a hole (its record's key): one of its world's (data/ultra_ride.lua BOSSES, the first
  -- of them in a random order the game knows), a legendary of its colour's left uncaught when the hole held one; nil when
  -- none resolves
  function Rd.ultraBoss(done, rnd)
    local U, Dy = Rd.Ultra, deps.Dyna
    if not (U and Dy and done) then return nil end
    rnd = rnd or function(lo, hi) return love.math.random(lo, hi) end
    local stars = done.stars or 3
    if done.color == "white" then stars = max(stars, 4) end
    if done.legend then
      local left = legendsLeft(done.color)
      while #left > 0 do
        local i = rnd(1, #left)
        local id = Dy.idOf(left[i])
        local key = id and Dy.key(id, 5, true)
        if key and Rd.boss(key) then return key end
        table.remove(left, i)
      end
    end
    local function oneOf(list)
      local pool = {}
      for _, id in ipairs(list or {}) do pool[#pool + 1] = id end
      while #pool > 0 do
        local i = rnd(1, #pool)
        local key = Dy.key(pool[i], stars)
        if Rd.boss(key) then return key end
        table.remove(pool, i)
      end
      return nil
    end
    return oneOf(U.BOSSES[done.world]) or oneOf(U.NO_BEASTS and U.NO_BEASTS[done.world])
  end

  -- the wild Pokemon at a hole's end (`key` from Rd.ultraBoss): its species, a level in its tier's
  -- band (RAID.STARS), the player's ids, and a personality made shiny - or kept from it - by the
  -- hole's odds on top of the game's own (RAID.SHINY)
  local function ultraFoe(key, done, rnd)
    rnd = rnd or function(lo, hi) return love.math.random(lo, hi) end
    local rec = Bosses and Bosses[key]
    if not (rec and rec.slot) then return nil end
    local stars = tonumber(rec.stars) or done.stars or 3
    local band = N.RAID.STARS[stars] or N.RAID.STARS[3]
    local s = Runtime and Runtime.getSession and Runtime.getSession() or {}
    local Pokemon = engine("src.core.game3.pokemon")
    local otId = tonumber(s.trainerId or s.id or s.playerId) or 0
    local otSecret = Pokemon and Pokemon.playerSecretId and tonumber(select(2, pcall(Pokemon.playerSecretId, s))) or nil
    -- (the lower half of the id the trainer's own, the upper half the secret one: as the game's)
    local tid = otId % 65536
    local sid = otSecret and otSecret % 65536 or floor(otId / 65536) % 65536
    local odds = Rd.FORCE_SHINY and 1 or (N.RAID.SHINY and N.RAID.SHINY.ODDS or 4096)
    local shiny = rnd(1, odds) == 1 or (done.shiny or 0) > 0 and rnd(1, 10000) <= floor((done.shiny or 0) * 100)
    local bit = rawget(_G, "bit") or (pcall(require, "bit") and require("bit")) or nil
    local lo, hi = rnd(0, 65535), rnd(0, 65535)
    if bit then
      local v = bit.bxor(bit.bxor(tid, sid), bit.bxor(hi, lo))
      if shiny then hi = bit.bxor(bit.bxor(bit.bxor(tid, sid), lo), rnd(0, 7)) % 65536
      elseif v < 8 then hi = bit.bxor(hi, 8) end
    end
    return {
      species = rec.slot, level = rnd(band.lv[1], band.lv[2]),
      personality = hi * 65536 + lo, otId = otId, otSecretId = otSecret,
      legendary = done.legend or nil, shiny = shiny, key = key,
    }
  end
  Rd.ultraFoe = function(...) return ultraFoe(...) end

  -- (each frame of the black after ENTER: the ride made a step at a time, then off it goes)
  function Rd.stepRideStart(st)
    local Ride = Rd.Ride
    if not st.made and r.t - st.t0 >= Rd.DEN_FADE.OUT then
      local t0 = love.timer.getTime()
      repeat
        local ok, done = pcall(Ride.warm)
        if not ok or done then st.made = true end
      until st.made or love.timer.getTime() - t0 >= Rd.DEN_FADE.WARM_S
    end
    if not st.made or r.t - st.t0 < Rd.DEN_FADE.OUT + Rd.DEN_FADE.BLACK then return end
    r.starting = nil
    local gen = love.math.newRandomGenerator(os.time())
    Ride.start{ rider = r.rider, den = r.ultra, legendLeft = legendLeft, rng = function() return gen:random() end }
    r.steerX, r.steerY = 0, 0
    Rd.go("ride")
    r.fadeIn = Rd.DEN_FADE.IN
  end

  -- the ride's frames: stepped once the black has lifted; its end made into the raid under white
  local function stepRide(dt)
    local Ride = Rd.Ride
    if (r.fadeIn or 0) > 0 then
      r.fadeIn = max(0, r.fadeIn - dt)
      if r.fadeIn > 0 then dt = 0 end
    end
    local sx, sy = r.steerX or 0, r.steerY or 0
    if r.touchSteer then sx, sy = r.touchSteer.x, r.touchSteer.y end
    Ride.update(dt, sx, sy)
    local done = Ride.finished()
    if not done then return end
    local e = r.rideEnd
    if not e then
      local key = Rd.ultraBoss(done)
      local foe = key and ultraFoe(key, done)
      if not foe then
        mod.log:warn("Ultra Space: no Pokemon for %s (%s); the wormhole closes", tostring(done.world), tostring(key))
        Rd.close()
        return
      end
      r.ultraFoe, r.legend = foe, done.legend or nil
      r.ultraWorld, r.ultraTier, r.ultraLy, r.ultraColor = done.world, done.tier, done.ly, done.color
      r.ultraShiny = done.shiny
      noteUltraRide(done.ly or 0)
      r.ultraLyStr = Rd.UltraUI and T("%s light-years", Rd.UltraUI.num(done.ly or 0)) or nil
      e = { t0 = r.t }
      r.rideEnd = e
    end
    -- (the battle's world made while the card shows, a step a frame: an Ultra Beast's painted,
    -- else its terrain sheet in the hole's colour; the card held for it up to MAKE_MAX_S more)
    local UW = deps.UltraWorld
    if not e.made then
      local okP, sheet = true, false
      if UW and UW.prepStep then okP, sheet = pcall(UW.prepStep, r.ultraColor, r.ultraWorld)
      elseif UW and UW.prep then okP, sheet = pcall(UW.prep, r.ultraColor, r.ultraWorld) end
      if not okP then
        mod.log:warn("Ultra Space: the battle's world failed: %s", tostring(sheet))
        sheet = false
      end
      if sheet ~= nil then e.made = true end
    end
    if r.t - e.t0 < Rd.RIDE.WORLD_S then return end
    if not e.made and r.t - e.t0 < Rd.RIDE.WORLD_S + Rd.RIDE.MAKE_MAX_S then return end
    -- the world's card shown: the wormhole's screen closed, the game's own battle begun
    local foe = r.ultraFoe
    local info = { color = r.ultraColor, world = r.ultraWorld, den = r.den, legendary = r.legend }
    Ride.stop()
    Rd.close()
    local ok, why = false, "no battle"
    if deps.ultraBattle then ok, why = deps.ultraBattle(foe, info) end
    if not ok then mod.log:warn("Ultra Space: the battle could not begin (%s); the wormhole stays", tostring(why)) end
  end
  Rd.stepRide = stepRide
  -- the ride's last white: the world's card over it - the light's colour washing in from the
  -- corners, rings spreading from the middle, what kind of world (the wilds, an Ultra Beast's, a
  -- legendary's) over its name, a rule opening under it, how far the ride came (a best one marked)
  -- and the hole's shiny chance
  local function drawRideEnd(G, w, h)
    G.setColor(1, 1, 1, 1)
    G.rectangle("fill", 0, 0, w, h)
    local U, UI = Rd.Ultra, Rd.UltraUI
    local name = U and r.ultraWorld and U.WORLD_NAMES[r.ultraWorld]
    if not (name and UI) then
      if name then
        G.setFont(Rd.font(30 * h / 360))
        G.setColor(0.12, 0.1, 0.25, min(1, (r.t - r.rideEnd.t0) / 0.4))
        G.printf(T(name), 0, h * 0.44, w, "center")
      end
      return
    end
    local u = h / 360
    local age = r.t - r.rideEnd.t0
    local c = UI.LIGHT[r.ultraColor] or UI.LIGHT.white
    local deep = UI.DEEP[r.ultraColor] or UI.DEEP.white
    local ink1, ink2, ink3 = deep[1] * 0.6 + 0.06, deep[2] * 0.6 + 0.05, deep[3] * 0.6 + 0.14
    local cx, cy = w / 2, h * 0.47
    -- (the colour from the corners, the rings from the middle)
    local wash = UI.smooth(age / 0.8)
    UI.glow(G, 0, 0, h * 0.9, c[1], c[2], c[3], 0.35 * wash)
    UI.glow(G, w, h, h * 0.9, c[1], c[2], c[3], 0.35 * wash)
    UI.glow(G, w, 0, h * 0.6, c[1], c[2], c[3], 0.18 * wash)
    UI.glow(G, 0, h, h * 0.6, c[1], c[2], c[3], 0.18 * wash)
    for k = 0, 3 do
      local q = (age * 0.35 + k / 4) % 1
      UI.ring(G, cx, cy, h * (0.12 + 0.9 * q), c[1] * 0.6, c[2] * 0.6, c[3] * 0.6, 0.22 * (1 - q) * wash, nil, 0, 2 * u)
    end
    -- (the kind of world, the name rising in, the rule opening)
    local kick
    if r.legend then kick = T("A LEGENDARY PRESENCE")
    elseif r.ultraColor == "white" then kick = T("ULTRA SPACE")
    else kick = T("ULTRA SPACE WILDS") end
    local e1, e2, e3 = UI.outCubic((age - 0.05) / 0.5), UI.outCubic((age - 0.2) / 0.55), UI.outCubic((age - 0.45) / 0.5)
    UI.plain(G, kick, 0, cy - 46 * u - (1 - e1) * 8 * u, 12 * u, true, c[1] * 0.5 + deep[1] * 0.5, c[2] * 0.5 + deep[2] * 0.5, c[3] * 0.5 + deep[3] * 0.5, e1, "center", w)
    local nf = UI.font(40 * u, true)
    UI.plain(G, T(name), 0, cy - 30 * u + (1 - e2) * 14 * u, 40 * u, true, ink1, ink2, ink3, e2, "center", w)
    local ry = cy - 30 * u + nf:getHeight() + 8 * u
    local half = min(w * 0.3, 160 * u) * e3
    G.setColor(ink1, ink2, ink3, 0.55 * e3)
    G.rectangle("fill", cx - half, ry, half * 2, max(1, 1.5 * u))
    G.push()
    G.translate(cx, ry + 0.75 * u)
    G.rotate(pi / 4)
    G.setColor(c[1] * 0.7, c[2] * 0.7, c[3] * 0.7, e3)
    G.rectangle("fill", -4 * u, -4 * u, 8 * u, 8 * u)
    G.pop()
    -- (the distance, a best ride, the shiny odds)
    local sy = ry + 12 * u
    local e4 = UI.outCubic((age - 0.7) / 0.5)
    UI.plain(G, r.ultraLyStr or "", 0, sy, 13 * u, false, ink1, ink2, ink3, 0.85 * e4, "center", w)
    local line = sy + 20 * u
    if r.ultraNewBest then
      UI.plain(G, T("A new best ride!"), 0, line, 11 * u, true, 0.85, 0.55, 0.05, e4, "center", w)
      line = line + 16 * u
    end
    if (r.ultraShiny or 0) > 0 then
      local sw = T("Shiny chance: %d%%", floor(r.ultraShiny + 0.5))
      local f = UI.font(11 * u, true)
      local tx = cx - f:getWidth(sw) / 2 + 8 * u
      UI.sparkle(G, tx - 12 * u, line + f:getHeight() / 2, 6 * u, 0.95, 0.6, 0.9, e4, age)
      UI.plain(G, sw, tx, line, 11 * u, true, 0.75, 0.3, 0.65, e4)
    end
  end

  -- what a raid came to, for another mod (src/raid_api.lua's onEnd, the raid_start / raid_end
  -- events): outcome "win" | "faints" | "storm" | "fled" (nil while it runs; "closed" when it ended
  -- otherwise), whether the boss was caught and the Pokemon given, the rewards' rows
  function Rd.endInfo()
    if not r then return nil end
    local th = r.throw
    local ext = r.ext
    local items = {}
    for i, it in ipairs(r.rewards and r.rewards.items or (r.given and r.given.items) or {}) do
      items[i] = { id = it.id, n = it.n, name = it.name, money = it.money }
    end
    return {
      key = r.key, outcome = r.outcome, caught = th and th.caught == true or false,
      mon = th and th.caught and th.info and th.info.mon or nil, shiny = r.shiny == true,
      turns = r.sim and r.sim.turnNo or nil, faints = r.sim and r.sim.faints or nil, items = items,
      mod = ext and ext.mod or nil, den = ext and ext.den or nil,
    }
  end

  function Rd.close()
    if not r then return false end
    if deps.onRaidEnd and r.members then
      -- (a raid that began: its ending told, once)
      if r.outcome == nil then r.outcome = "closed" end
      local ok, info = pcall(Rd.endInfo)
      if ok and info then pcall(deps.onRaidEnd, info, r.ext) end
    end
    r = nil
    Rd.shinyKey = nil
    if Rd.Ride and Rd.Ride.stop then Rd.Ride.stop() end
    if Fx then Fx.clear() end
    Rd.release()
    if Music then pcall(Music.stop) end
    -- the field's song back, the raid's faded out under it (not cut, not over it)
    if Audio then
      local okM, mapSong = pcall(function() return Audio.specialMapSong and Audio.specialMapSong() or Audio._mapSong end)
      if okM and mapSong and Audio.fadeOutAndPlay then pcall(Audio.fadeOutAndPlay, mapSong)
      elseif Audio.restoreMapSong then pcall(Audio.restoreMapSong)
      elseif Audio.changeMusicToDefault then pcall(Audio.changeMusicToDefault) end
    end
    if deps.onClose then deps.onClose() end
    return true
  end

  function Rd.flee() return Rd.close() end

  -- Run: asked first (Yes / No as the pad's own pills, No to start); Yes and the team is blown out
  -- of the den - a gust, the words, white - and the den is spent for the day (deps.onEnd "fled");
  -- No and the commands are back as they were
  Rd.BLOWN = { S = 1.8, SHAKE = 0.35 }
  function Rd.askLeave()
    if not (r and r.phase == "command") then return false end
    local back = r.cmd
    Rd.go("leaveq")
    Rd.ask({ kind = "yesno", text = T("Leave the den? It will be spent for the day."), cb = function(yes)
      if not (r and r.phase == "leaveq") then return end
      if yes then return Rd.blowOut() end
      r.cmd, r.say = back, nil
      Rd.go("command")
    end })
    r.cmd.cursor = 2
    return true
  end
  function Rd.blowOut()
    if not r then return false end
    r.blownT = r.t
    Rd.go("blown")
    Rd.say(T("You were blown out of the den!"))
    if Scene then
      Scene.shake(Rd.BLOWN.SHAKE, Rd.BLOWN.S)
      if Scene.kick then Scene.kick(6, 0.6) end
    end
    if Sounds then Rd.se(Sounds.SHAPE.wind) end
    r.outcome = "fled"
    if deps.onEnd then pcall(deps.onEnd, r.den, "fled", r) end
    return true
  end
  -- the gust: white streaks racing across, the den going white behind the words
  local gustPts = {}
  function Rd.drawGust(G, w, h)
    local u = min(1, (r.t - (r.blownT or r.t)) / Rd.BLOWN.S)
    G.setBlendMode("add")
    for i = 1, 26 do
      local seed = (i * 0.6180339887) % 1
      local y = h * ((seed * 0.9 + 0.05))
      local len = w * (0.25 + 0.35 * ((i * 0.37) % 1))
      local x = ((r.t * (1.6 + seed) * w * 0.9 + i * w * 0.31) % (w + len)) - len
      G.setColor(1, 1, 1, (0.15 + 0.35 * u) * (0.5 + 0.5 * seed))
      G.setLineWidth(max(1, h * (0.004 + 0.006 * seed)))
      gustPts[1], gustPts[2], gustPts[3], gustPts[4] = x, y, x + len, y - len * 0.08
      G.line(gustPts)
    end
    G.setBlendMode("alpha")
    G.setColor(1, 1, 1, u * u * 0.92)
    G.rectangle("fill", 0, 0, w, h)
  end

  -- ------- the intro (Sword / Shield's raid opening, with the party where the trainers stand):
  -- close on the party, then the camera pulls back and down to the ground and tilts up the boss's
  -- whole height; it roars (its cry, a burst of energy, a shake), "X appeared!", the HUD comes in,
  -- and the camera swings over the first member's shoulder for its command (seconds from opening)

  -- (SHINY_AT: a shiny boss's sparkle, once the roar's burst - Scene.BURST_S - has played out)
  Rd.INTRO = { REVEAL_AT = 1.3, REVEAL_S = 2.4, ROAR_AT = 3.6, SAY_AT = 4.0, HUD_S = 0.5,
    SHINY_AT = 5.2, MEMBER_AT = 6.0, MEMBER_S = 1.2, DONE = 7.2 }
  local function once(name, at)
    if r.cues[name] or r.t < at then return false end
    r.cues[name] = true
    return true
  end
  function Rd.say(text) if r then r.say, r.sayT = text, r.t end end
  -- the phases with the glow at the boss's feet put away (the catch on: the boss going, or gone), and
  -- its fade's length
  Rd.FEET_OFF = { catch = true, throw = true, rewards = true, outro = true, after = true }
  Rd.FEET_S = 0.4

  function Rd.update(dt)
    if not r then return end
    -- (drivers: Rd.SPEED runs the raid's clock faster; 1 in play)
    dt = min(0.1, (dt or 0) * (Rd.SPEED or 1))
    -- the battle log: the turn being played waits while it is open
    if r.log then
      Lg.update(r.log, dt)
      if r.log.open and r.phase == "battle" then dt = 0 end
    end
    -- a blow's hit-stop: the raid's clock all but held for a moment (real time)
    if (r.hitStop or 0) > 0 then
      r.hitStop = r.hitStop - dt
      dt = dt * 0.06
    end
    -- the throw's slow motion: the raid's clock slowed while the ball flies over the party into the boss
    if r.phase == "throw" and r.throw and Rd.throwScale then dt = dt * Rd.throwScale(r.t - r.throw.t0) end
    -- (the raid fading in: its clock held at the intro's start until the black has gone)
    if r.phase == "intro" and (r.fadeIn or 0) > 0 then
      r.fadeIn = max(0, r.fadeIn - dt)
      dt = 0
    end
    r.t = r.t + dt
    Rd.stepWarm()
    Rd.stepBossPic()
    -- the den screen: no den in 3D yet
    if r.phase == "den" then
      -- (a wormhole's screen: the chosen rider made and turned for its card, once the screen is in)
      if r.ultra and Rd.Ride and Rd.Ride.previewStep and not r.starting and r.t >= Rd.RIDE.PREVIEW_AT then
        pcall(Rd.Ride.previewStep, r.rider, r.t - Rd.RIDE.PREVIEW_AT)
      end
      stepStarting()
      if r.phase == "den" or r.phase == "ride" then return end
    end
    -- the warp ride: its own world until the raid begins at its end
    if r.phase == "ride" then
      stepRide(dt)
      if not r or r.phase == "ride" then return end
    end
    if Scene then
      Scene.setTime(r.t)
      -- the glow at the boss's feet put away from the catch on (it showed through the ball)
      local want = Rd.FEET_OFF[r.phase] and 0 or 1
      local fg = Scene.feetGlow or 1
      local step = dt / Rd.FEET_S
      Scene.feetGlow = fg + max(-step, min(step, want - fg))
    end
    if r.phase == "intro" then
      local I = Rd.INTRO
      if once("reveal", I.REVEAL_AT) and Scene then Scene.shot("reveal", I.REVEAL_S) end
      if once("roar", I.ROAR_AT) then
        Rd.cry(r.key)
        if Scene then Scene.burst(); Scene.shake(0.22, 1.0) end
      end
      -- a shiny one sparkles once its explosive entrance is over
      if r.shiny and once("shiny", I.SHINY_AT) then Rd.shinySparkle(r.boss) end
      if once("say", I.SAY_AT) then
        local b = Bosses[r.key]
        Rd.say(b and T("%s appeared!", b.name) or T("The boss appeared!"))
      end
      if r.cues.say then r.hud = min(1, r.hud + dt / I.HUD_S) end
      if once("member", I.MEMBER_AT) and Scene then Scene.shot("member", I.MEMBER_S, 1) end
      if r.t >= I.DONE then
        r.say = nil
        Rd.startCommand(true)
      end
    end
    if r.phase == "battle" then
      Rd.playEvents()
      -- (a lost raid's last words close it)
      if not r then return end
    end
    if r.phase == "blown" and r.t - (r.blownT or r.t) >= Rd.BLOWN.S then
      Rd.close()
      return
    end
    if r.phase == "outro" then
      local O = Rd.OUTRO
      if r.t >= r.outroT + O.HOLD + O.CLOSE + O.BLACK then
        r.irisDone = true
        Rd.startAfter()
        if not r then return end
      end
    end
    if r and r.phase == "throw" and Rd.stepThrow then Rd.stepThrow() end
    if r and r.cardPrep and Rd.stepCardPrep then Rd.stepCardPrep() end
    if r and Rd.stepMove then Rd.stepMove() end
    if r and Fx then Fx.update(r.t) end
    if not r then return end
    -- the HP bars drain (or fill) toward what the events have shown so far
    local function ease(b)
      if not (b and b.dispHp) then return end
      local step = max(1, tonumber(b.mon.maxHp) or 1) * dt / Rd.EVENT.HP_S
      local d = (b.dispTarget or 0) - b.dispHp
      if math.abs(d) <= step then b.dispHp = b.dispTarget else b.dispHp = b.dispHp + (d > 0 and step or -step) end
    end
    ease(r.boss)
    for _, m in ipairs(r.members) do ease(m.b) end
    if r.boss and r.boss.dispHp then r.hpShown = r.boss.dispHp / max(1, r.boss.mon.maxHp) end
    -- the boss's block: always outside the turn; in it, while the words are about the boss
    local want = (r.phase ~= "battle" or r.bossShow) and 1 or 0
    local cur = r.bossA or 1
    r.bossA = cur + max(-1, min(1, (want - cur) * 1)) * min(1, dt * Rd.EVENT.FADE)
    if r.phase == "command" and r.cmd then
      if r.cmd.menu ~= "main" then Rd.moveList() elseif Rd.bagEmpty then r.cmd.bagEmpty = Rd.bagEmpty() end
    end
    -- the members' pictures and the den's render: here, outside any draw
    memberPics(r)
    -- a Dynamaxed member's size, eased (Rd.DMAX.GROW_S), and the camera's room for it
    for i, m in ipairs(r.members) do
      if m.giantT then
        local u = min(1, max(0, (r.t - m.giantT - (m.giantDelay or 0)) / Rd.DMAX.GROW_S))
        u = u * u * (3 - 2 * u)
        m.giant = (m.giantFrom or 0) + ((m.giantTo or 0) - (m.giantFrom or 0)) * u
      end
      if Scene and Scene.giant then Scene.giant[i] = m.giant or 0 end
      if m.draw then m.draw.giant, m.draw.gmax = m.giant or 0, m.gmaxLook end
      -- (the HUD: Dynamaxed and its turns left; holding the Dynamax Energy while choosing)
      if m.info then
        m.info.dmax = m.b and m.b.dmax and m.b.dmax.turns or nil
        m.info.energy = r.phase == "command" and Rd.mayDynamax(i) or nil
      end
    end
    if Scene and Scene.prepare then Scene.prepare(r.t) end
  end

  -- ------- the commands: each member in turn (the order list down the top left) picks from the pad;
  -- once all have, the turn is fought. B steps back to the one before, undoing its pick.

  Rd.SWAP_S = 0.6     -- the camera to the next member's shoulder
  local function canAct(i)
    if r.sim then return r.sim:canAct(i) end
    local m = r.members[i]
    return m ~= nil and (tonumber(m.mon and m.mon.hp) or 1) > 0
  end
  local function nextActor(from)
    for i = from, #r.members do
      if canAct(i) and r.cmd.chosen[i] == nil then return i end
    end
    return nil
  end
  local function toMember(i, cut)
    if Scene and i then Scene.shot("member", cut and 0 or Rd.SWAP_S, i) end
  end

  -- a new turn's commands (fresh: the intro has the camera there already)
  function Rd.startCommand(fresh)
    if Fx and Fx.settle and r then Fx.settle(r.t) end
    if not r then return false end
    r.turn = (r.turn or 0) + 1
    Rd.go("command")
    r.cmd = { chosen = {}, cursor = 1, menu = "main" }
    if r.sim and not r.sim.field then r.fieldShown = nil end
    -- (the turn's guards and protections are down: the turn is over)
    r.turnFx, r.protectFx = {}, {}
    -- (a member off the field that is no longer: back, whatever kept it from striking)
    for _, m in ipairs(r.members or {}) do
      if m.away and not m.awayBack and not (m.b and m.b.semi) then m.awayBack = r.t end
    end
    if r.boss then
      local sh = r.boss.shield
      r.boss.shieldShown = sh and sh.left > 0 and { left = sh.left, max = sh.max } or nil
    end
    r.cmd.actor = nextActor(1)
    r.say = nil
    -- (no one able to choose - all sitting out: the boss's turn alone)
    if not r.cmd.actor then return Rd.fight() end
    if not fresh then toMember(r.cmd.actor) end
    return true
  end

  function Rd.cursorTo(i)
    if not (r and r.phase == "command" and Pad and Pad.ITEMS[i]) then return false end
    r.cmd.cursor = i
    return true
  end

  -- the game's own summary of the member choosing (L / R through the four), over the raid; read
  -- only (context "factory": no moves swapped). The raid stands aside until it closes.
  function Rd.summary()
    if not (r and r.phase == "command" and r.cmd.actor) or r.summary then return false end
    local SummaryMenu = engine("src.ui.game3.summary_menu")
    if not (SummaryMenu and SummaryMenu.openMenu) then return false end
    local mons = {}
    for i, m in ipairs(r.members) do mons[i] = m.mon end
    local raid = r
    raid.summary = true
    local ok, err = pcall(SummaryMenu.openMenu, mons, r.cmd.actor, {
      context = "factory",
      -- (the press that closed it is not the raid's: one input step skipped)
      onClose = function() raid.summary, raid.skipInput = false, true end,
    })
    if not ok then
      raid.summary = false
      mod.log:warn("the summary could not open: %s", tostring(err))
      return false
    end
    return true
  end
  function Rd.summaryUp() return r ~= nil and (r.summary == true or r.aside == true) end

  -- the pouch's items in the Bag's order, and how many of each are left once this turn's picks
  -- are taken out
  Rd.POUCH_ORDER = { "potion", "full_heal", "revive" }
  local function pouchFree(id)
    local n = r.sim and r.sim:pouchLeft(id) or 0
    for _, c in pairs(r.cmd and r.cmd.chosen or {}) do if c.item == id then n = n - 1 end end
    return n
  end
  -- the bag's item id of a pouch item, for its picture (false: none found)
  local pouchIds = {}
  local function pouchItemId(id)
    if pouchIds[id] == nil then
      local ok, n = pcall(function() return Rewards and Rewards.itemId("ITEM_" .. id:upper()) end)
      pouchIds[id] = ok and n or false
    end
    return pouchIds[id] or nil
  end
  local function bagEmpty()
    for _, id in ipairs(Rd.POUCH_ORDER) do if pouchFree(id) > 0 then return false end end
    return true
  end

  Rd.bagEmpty = bagEmpty

  -- whether a pouch item can go on member j now: a Revive on one sitting out, the others on one on
  -- the field
  local function canTake(id, j)
    local m = r.members[j]
    if not (m and m.b and r.sim) then return false end
    if id == "revive" then return (m.b.down or 0) > 0 end
    return r.sim:present(j)
  end

  -- the next member's turn, or the fight
  local function nextOrFight()
    local c = r.cmd
    local nxt = nextActor(c.actor + 1)
    c.item, c.dmax, c.moveSlot, c.allPick = nil, nil, nil, nil
    Rd.setMenu("main", 1)
    if nxt then
      c.actor = nxt
      toMember(nxt)
    else
      c.actor = nil
      Rd.fight()
    end
  end

  -- the member choosing now picks: Run leaves; Pokemon shows its summary; Fight its moves; Bag the
  -- pouch, then whom to use it on. In a list menu "moveN" is its N-th row.
  function Rd.choose(id)
    if not (r and r.phase == "command" and r.cmd.actor) or r.summary then return false end
    -- (only what the menu shown offers: data/raid_phases.lua MENUS)
    local M = Rd.MENUS[r.cmd.menu]
    if M and not (M.ids[id] or (M.slots and type(id) == "string" and id:match("^move%d$"))) then return false end
    if id == "run" then return Rd.askLeave() end
    if id == "pokemon" then return Rd.summary() end
    local c = r.cmd
    if id == "fight" then
      Rd.setMenu("moves", 1)
      Rd.moveList()
      return true
    end
    if id == "bag" then
      if bagEmpty() then return false end
      Rd.setMenu("items", 1)
      Rd.moveList()
      return true
    end
    if id == "back" then return Rd.back() end
    -- DYNAMAX on the move list: toggled while this member holds the Dynamax Energy
    if id == "dynamax" then
      if c.menu ~= "moves" or not (r.sim and r.sim:canDynamax(c.actor)) then return false end
      c.dmax = not c.dmax or nil
      Rd.moveList()
      if Sounds and c.dmax then Rd.se(Sounds.EVENT.dmaxOn) end
      return true
    end
    local slot = type(id) == "string" and tonumber(id:match("^move(%d)$"))
    if not slot then return false end
    local row = c.moveList and c.moveList[slot]
    if not row or row.live == false then return false end
    if c.menu == "items" then
      c.item = row.id
      Rd.setMenu("target", 1)
      Rd.moveList()
      -- (on the first it can be used on)
      for i, row2 in ipairs(c.moveList) do
        if row2.live ~= false then c.cursor = i; break end
      end
      return true
    elseif c.menu == "target" then
      if c.moveSlot and c.allPick then
        -- (a move reaching several: a press on any it reaches confirms it)
        c.chosen[c.actor] = { move = c.moveSlot }
      elseif c.moveSlot then
        -- (an ally move's pick: a member, or Pollen Puff's boss)
        c.chosen[c.actor] = { move = c.moveSlot, target = row.boss and "boss" or row.member }
      else
        c.chosen[c.actor] = { item = c.item, target = row.member }
      end
      nextOrFight()
      return true
    end
    local b = r.members[c.actor] and r.members[c.actor].b
    local mv = b and b.moves[slot]
    if not mv or (mv.pp or 0) <= 0 then return false end
    -- an ally move (Helping Hand, Heal Pulse, Decorate, Pollen Puff ...): whom it goes to first
    -- (Dynamaxed it is Max Guard)
    -- a move reaching several (Surf, Earthquake on the boss and the allies; Light Screen, Wide Guard,
    -- Life Dew on the team): the four shown, the arrow on each it reaches, a press confirms
    local area = Rd.areaOf(mv)
    if (area or (mv.team and mv.team.ally)) and not Rd.maxShown() then
      c.moveSlot, c.allPick = slot, area
      Rd.setMenu("target", 1)
      Rd.moveList()
      for i, row2 in ipairs(c.moveList) do
        if row2.live ~= false then c.cursor = i; break end
      end
      return true
    end
    c.chosen[c.actor] = { move = slot, dmax = c.dmax or nil }
    nextOrFight()
    return true
  end

  -- what a move reaches besides its target, for the target screen: "spread" (it hits the boss and the
  -- user's allies - MOVE_TARGET_FOES_AND_ALLY), "team" (the user and its allies: a screen, Safeguard,
  -- a guard, a team heal or boost), "allies" (Coaching), else nil
  local TEAM_KINDS = { screen = true, side = true, guard = true, cure = true }
  function Rd.areaOf(mv)
    if not mv then return nil end
    if mv.friendly and not mv.status then return "spread" end
    local T = mv.team
    if not T then return mv.friendly and "spread" or nil end
    if TEAM_KINDS[T.kind] or (T.kind == "heal" and T.team) or (T.kind == "boost" and (T.team or T.grass)) then return "team" end
    if T.kind == "boost" and T.allies then return "allies" end
    return nil
  end

  -- whether the member choosing shows its moves' Max forms: Dynamaxed, or about to
  function Rd.maxShown()
    local c = r and r.cmd
    local m = c and c.actor and r.members[c.actor]
    return m ~= nil and m.b ~= nil and (m.b.dmax ~= nil or c.dmax == true)
  end

  -- the list menu's rows for the member choosing (the update step: effectiveness asks the engine):
  -- its moves, the pouch's items, or the four to use one on
  local function effOf(m)
    if m == 0 then return "none" elseif m > 1 then return "super" elseif m < 1 then return "weak" end
    return nil
  end
  -- a multiplier as the move buttons show it: 2x, 4x, 1/2x, 1/4x, 0x (kept, made once each)
  local multWords = {}
  local function multWord(m)
    local s = multWords[m]
    if not s then
      if m == 0 then s = "0x"
      elseif m >= 1 then s = ("%gx"):format(m)
      else s = ("1/%gx"):format(1 / m) end
      multWords[m] = s
    end
    return s
  end
  local function hpRgb(share)
    if share > 0.5 then return { 0.2, 0.75, 0.3 } elseif share > 0.2 then return { 0.9, 0.7, 0.1 } end
    return { 0.9, 0.25, 0.2 }
  end
  local function effOn(mv, target)
    if not (mv and not mv.status and r.adapter and target) then return nil end
    return effOf(r.adapter.effectiveness(mv.type, target)) or "normal"
  end
  -- whether member i may Dynamax this turn: the sim allows it (any member not yet Dynamaxed, while
  -- no one is giant) and no other member has already chosen to this turn (one at a time)
  function Rd.mayDynamax(i)
    if not (r and r.sim and r.sim:canDynamax(i)) then return false end
    local chosen = r.cmd and r.cmd.chosen
    if chosen then
      for j, ch in pairs(chosen) do if j ~= i and ch.dmax then return false end end
    end
    return true
  end
  function Rd.moveList()
    local c = r and r.cmd
    local b = c and c.actor and r.members[c.actor] and r.members[c.actor].b
    if not b then return end
    c.bagEmpty = bagEmpty()
    -- (the DYNAMAX button: shown while this member holds the Energy, lit while toggled on)
    c.canDmax = c.menu == "moves" and Rd.mayDynamax(c.actor) or false
    if not c.canDmax then c.dmax = nil end
    local maxForms = b.dmax ~= nil or c.dmax == true
    c.maxShown = maxForms
    c.moveList = c.moveList or {}
    local list = c.moveList
    -- (the target pills: how the move does on the boss and on each it hits - "normal" for a plain
    -- hit, shown as Sword / Shield's "Effective")
    local tmv = c.menu == "target" and c.moveSlot and b.moves[c.moveSlot] or nil
    c.bossEff = (c.allPick == "spread" or (tmv and tmv.team and tmv.team.orFoe)) and effOn(tmv, r.boss) or nil
    for i = 1, 4 do
      local row = list[i] or {}
      for k in pairs(row) do row[k] = nil end
      list[i] = row
      if c.menu == "items" then
        local id = Rd.POUCH_ORDER[i]
        if id then
          local n = pouchFree(id)
          row.id, row.name, row.chip, row.right = id, Sim and Sim.ITEM_NAME[id] and T(Sim.ITEM_NAME[id]) or id, T("Item"), "x" .. n
          row.itemId = pouchItemId(id)
          row.rgb, row.live = { 0.35, 0.6, 0.85 }, n > 0
        else
          list[i] = nil
        end
      elseif c.menu == "target" and c.moveSlot and c.allPick then
        -- (a move reaching several: `hit` on each it reaches - its user immune to a spread move)
        local m = r.members[i]
        if m and m.b then
          local hp, mhp = tonumber(m.b.mon.hp) or 0, max(1, tonumber(m.b.mon.maxHp) or 1)
          local here = r.sim ~= nil and r.sim:present(i)
          local hit = here and (c.allPick == "team" or i ~= c.actor)
          row.member, row.name, row.hit = i, m.b.name, hit or nil
          row.eff = hit and c.allPick == "spread" and effOn(tmv, m.b) or nil
          -- (the second screen's cell has no chip: the word under its name)
          row.note = here and not hit and T("Immune") or nil
          row.chip = not here and T("Out") or (not hit and T("Immune")) or T("HP")
          row.right = ("%d/%d"):format(hp, mhp)
          row.rgb, row.live = hpRgb(hp / mhp), hit and true or false
        else
          list[i] = nil
        end
      elseif c.menu == "target" and c.moveSlot then
        -- (an ally move: the others on the field; Pollen Puff's own row is the boss)
        local m = r.members[i]
        local TM = b.moves[c.moveSlot] and b.moves[c.moveSlot].team or {}
        if i == c.actor and TM.orFoe and r.boss then
          local hp, mhp = tonumber(r.boss.mon.hp) or 0, max(1, tonumber(r.boss.mon.maxHp) or 1)
          row.boss, row.name, row.chip, row.right = true, r.boss.name, T("Foe"), ("%d%%"):format(math.ceil(100 * hp / mhp))
          row.eff = c.bossEff
          row.rgb, row.live = { 0.85, 0.25, 0.35 }, true
        elseif m and m.b then
          local hp, mhp = tonumber(m.b.mon.hp) or 0, max(1, tonumber(m.b.mon.maxHp) or 1)
          row.member, row.name = i, m.b.name
          row.chip, row.right = (m.b.down or 0) > 0 and T("Out") or T("HP"), ("%d/%d"):format(hp, mhp)
          row.rgb, row.live = hpRgb(hp / mhp), i ~= c.actor and r.sim ~= nil and r.sim:present(i)
        else
          list[i] = nil
        end
      elseif c.menu == "target" then
        local m = r.members[i]
        if m and m.b then
          local hp, mhp = tonumber(m.b.mon.hp) or 0, max(1, tonumber(m.b.mon.maxHp) or 1)
          row.member, row.name = i, m.b.name
          row.chip, row.right = (m.b.down or 0) > 0 and T("Out") or T("HP"), ("%d/%d"):format(hp, mhp)
          row.rgb, row.live = hpRgb(hp / mhp), canTake(c.item, i)
        else
          list[i] = nil
        end
      else
        local mv = b.moves[i]
        if mv then
          -- (the Max form's name and type, the base move's PP)
          local shown = maxForms and b.maxMoves and b.maxMoves[i] or mv
          row.name, row.typeName, row.pp, row.maxPp = shown.name, shown.typeName, mv.pp, mv.maxPp
          row.power, row.accuracy = shown.power, (not shown.isMax and not shown.isGmax) and shown.accuracy or nil
          row.max = maxForms or nil
          -- (barred: Torment's last move, a disabled one, a status move under Taunt, an imprisoned one)
          local why = not maxForms and r.sim and r.sim.barredWhy and r.sim:barredWhy(b, mv)
          if why then row.live = false; row.right = why end
          row.rgb = Battle and Battle.TYPE_RGB[shown.typeName] or nil
          local show = deps.moveInfo and deps.moveInfo() or "basic"
          if show ~= "off" and not shown.status and r.adapter and r.boss then
            local m = r.adapter.effectiveness(shown.type, r.boss)
            row.eff, row.mult = effOf(m), m
            if row.eff and show == "full" then row.effWord = multWord(m) end
          end
        else
          list[i] = nil
        end
      end
    end
  end

  -- ------- the turn: the simulation runs it at once; its events then play one by one - the words
  -- typed in the band, the camera on whoever moves, the bars draining as each hit lands

  Rd.EVENT = { HOLD_S = 0.7, DAMAGE_S = 0.65, QUICK_S = 0.05, HP_S = 0.6, CAM_S = 0.5, FADE = 10 }
  local function memberIndex(b)
    for i, m in ipairs(r.members) do if m.b == b then return i end end
    return nil
  end

  -- the status shown over a battler's card (b.codeShown: BRN .. FRZ, CNF): its own at the commands;
  -- in the turn it follows the events, as the battlers already hold the turn's end
  local function statusNow(b) b.codeShown = b.status or (b.confused and "CNF") or nil end
  local function statusTold(e)
    local b = e.who or e.target
    if not b then return end
    if e.kind == "faint" then b.codeShown = nil
    elseif e.kind == "status" then
      if e.status then b.codeShown = e.status
      elseif e.confused then b.codeShown = b.codeShown or "CNF"
      elseif b.codeShown and not (b.status or b.confused) then b.codeShown = nil
      elseif b.codeShown == "CNF" and not b.confused then b.codeShown = nil end
    end
  end
  function Rd.statusOf(b)
    if not b then return nil end
    if not (r and r.phase == "battle") then statusNow(b) end
    return b.codeShown
  end

  function Rd.fight()
    if not (r and r.sim) then return false end
    local choices = {}
    for i, c in pairs(r.cmd and r.cmd.chosen or {}) do choices[i] = c end
    r.actions = {}
    for i, c in pairs(choices) do
      r.actions[i] = BattlerHud and BattlerHud.actionOf(r.members[i], c) or "fight"
    end
    if r.log then
      Lg.sync(r.log, r.sim:everyone())
      Lg.turn(r.log, r.sim.turnNo, r.sim.rules.TURNS or 10)
    end
    for i = 1, 4 do local m = r.members[i]; if m and m.b then statusNow(m.b) end end
    if r.boss then statusNow(r.boss) end
    r.events = r.sim:turn(choices)
    r.evI, r.evT, r.evDur = 0, r.t, 0
    r.bossShow, r.rows = false, {}
    Rd.go("battle")
    return true
  end

  -- what the words are about, as the game shows it: the boss's block for the boss (its moves, a hit
  -- on it, its status), else the member's row at the top left (its action, its HP); a member's move
  -- at the boss is about the boss, one on itself about the member. "fail" keeps what was shown.
  local function aboutOf(e)
    if e.kind == "fail" then return nil end
    if e.kind == "over" then return r.boss end
    if e.kind == "use" then
      if e.who.boss then return r.boss end
      local mv = e.move
      if mv and mv.status and mv.side and mv.side.self then return e.who end
      return r.boss
    end
    return e.target or e.who
  end
  local function showFor(e)
    local about = aboutOf(e)
    if not about then return end
    if about.boss then
      r.bossShow, r.rows = true, {}
    else
      local i = memberIndex(about)
      if e.kind == "damage" and not r.bossShow and r.rows then
        for _, row in ipairs(r.rows) do if row[1] == i then return end end
      end
      r.bossShow = false
      r.rows = i and { { i, r.members[i], kind = r.actions and r.actions[i] or "fight" } } or {}
    end
  end

  -- ------- a move acted out (src/fx.lua, data/raid_move_fx.lua): after its words, the band steps aside
  -- and its look plays from the user to whoever it falls on; its hit lands at the impact. A G-Max
  -- move charges first (the boss's cry, the roar's burst, red energy streaking in). The boss lunges
  -- for its strikes.

  Rd.GMAX_CHARGE_S = 1.5
  local LUNGE = { slam = true, multi = true, slash = true }
  -- Dynamax on the team: the red energy gathering (CHARGE_S), then the member growing (GROW_S); back to
  -- its size over GROW_S too
  Rd.DMAX = { CHARGE_S = 0.9, GROW_S = 0.8 }

  -- a battler's place in the den (src/fx.lua's anchor): its middle, height and ground, in metres
  -- (into: a table of the caller's to fill - reused each frame by Rd.teamState -, else a new one,
  -- which an effect may keep)
  local function placeOf(b, into)
    if not (Scene and Scene.PAD) then return nil end
    if b.boss then
      local P = Scene.PAD
      local h = Scene.MEMBER_H * (Rd.sizeOf(r.key) or 3.5)
      local A = into or {}
      A.X, A.Y, A.Z, A.h, A.foot, A.boss, A.i = P.x, P.h + h * 0.5, P.z, h, P.h, true, nil
      return A
    end
    local i = memberIndex(b)
    local m = i and Scene.MEMBERS[i] and (Scene.memberPos and Scene.memberPos(i) or Scene.MEMBERS[i])
    if not m then return nil end
    -- (a Dynamaxed member is that much taller)
    local g = r.members[i] and r.members[i].giant or 0
    local h = Scene.MEMBER_H * (1 + ((Scene.GIANT or 1) - 1) * g)
    local A = into or {}
    A.X, A.Y, A.Z, A.h, A.foot, A.boss, A.i = m.x, h * 0.5, m.z, h, 0, nil, i
    return A
  end
  Rd.placeOf = placeOf

  -- what the team moves leave on the field now (Fx.setTeam): the members on it and the boss where they
  -- stand, each side's lasting effects, the turn's guards, Protect's bubbles, waiting wishes; nil in
  -- the catch and the rewards
  local teamState = { team = {}, sides = nil, turn = {}, protect = {}, wishes = {} }
  local turnRows = {}
  -- (the places and rows filled each frame, reused: a table each was garbage every frame)
  local teamPlaces, bossPlace, protectRows, wishRows = {}, {}, {}, {}
  local function pooled(pool, k)
    local t = pool[k]
    if not t then t = {}; pool[k] = t end
    return t
  end
  function Rd.teamState()
    if not r or not phaseRow().team or r.throw then return nil end
    local T = teamState
    for k = #T.team, 1, -1 do T.team[k] = nil end
    for k = #T.protect, 1, -1 do T.protect[k] = nil end
    for k = #T.wishes, 1, -1 do T.wishes[k] = nil end
    for i, m in ipairs(r.members or {}) do
      if m.b and not (m.faintT and not m.backT) then
        local A = placeOf(m.b, pooled(teamPlaces, i))
        if A then T.team[#T.team + 1] = A end
      end
    end
    T.boss = r.boss and not r.bossGone and placeOf(r.boss, bossPlace) or nil
    r.sideFx = r.sideFx or { team = {}, boss = {}, field = {} }
    r.sideFx.field = r.sideFx.field or {}
    T.sides = r.sideFx
    -- (the turn's guards; Follow Me's where its user stands)
    T.turn = T.turn or {}
    for k = #T.turn, 1, -1 do T.turn[k] = nil end
    for k, g in ipairs(r.turnFx or {}) do
      local row = turnRows[k] or {}
      turnRows[k] = row
      row.what, row.side, row.t0 = g.what, g.side, g.t0
      row.A = g.who and placeOf(g.who, pooled(row, "place")) or nil
      T.turn[#T.turn + 1] = row
    end
    for who, p in pairs(r.protectFx or {}) do
      local row = pooled(protectRows, #T.protect + 1)
      local A = placeOf(who, pooled(row, "place"))
      if A and (who.boss or memberIndex(who)) then
        row.A, row.t0, row.max, row.hitT = A, p.t0, p.max, p.hitT
        T.protect[#T.protect + 1] = row
      end
    end
    for i, t0 in pairs(r.wishFx or {}) do
      local m = r.members[i]
      local row = pooled(wishRows, #T.wishes + 1)
      local A = m and m.b and placeOf(m.b, pooled(row, "place"))
      if A then
        row.A, row.t0 = A, t0
        T.wishes[#T.wishes + 1] = row
      end
    end
    return T
  end

  -- a sound's SE name as this game has it: a list (data/raid_sounds.lua) gives the first the game
  -- has (FireRed's SE_BALL_CLICK is SE_RG_BALL_CLICK in Emerald)
  local function seName(id)
    if type(id) ~= "table" then return id end
    for _, name in ipairs(id) do
      if not (SeIds and SeIds.resolve) or SeIds.resolve(name) then return name end
    end
    return nil
  end

  -- ------- the sounds, baked ahead and kept
  -- A sound's first play has the engine bake it (its synth: 2-20 ms here) and the bake's samples
  -- (~1 MB of Lua heap a second of sound) often set off the engine's full collection - 50-110 ms lost
  -- at the blow it lands with. The engine keeps those samples (to rebuild a sound at another pan or
  -- volume) in a cache of 34 s, least recently used out, which one raid's sounds overrun. So the
  -- raid's sounds are baked ahead, one at a time through the engine's warm-up (Audio.prewarmSe), the
  -- likeliest first, while little moves - the den screen, the intro and the command menus - and each
  -- is kept here as a sound of its own (16-bit, outside the Lua heap), played through the engine's
  -- book-keeping as its fanfares are (its player slot, stopSe, isSePlaying, waitSe, suspension).
  -- Keeping one is a job on the same warm-up, its copy made a piece a frame (the engine's 2 ms
  -- budget): made at once it took 5-22 ms of a frame with the JIT off.
  -- EXTRA_S: the warm-up's time a frame added to the engine's own (Warm.BUDGET, 2 ms) in those
  -- phases, so the list is through by the first turn; none in a frame after one over SLOW_FRAME_S,
  -- nor for REST_S after an extra that ran over twice its time (a piece of a bake took longer).
  -- (the phases it runs in: data/raid_phases.lua `warm`)
  Rd.WARM = { EXTRA_S = 0.004,
    SLOW_FRAME_S = 1 / 50, REST_S = 0.5, DROP_FRAMES = 22050 }
  local kept = {}   -- the SE's number -> { src, mono }
  local ModAudio = engine("src.core.game3.mod_audio")

  -- the sound kept for an SE's number, if it is
  local function keptNow(num)
    local e = kept[num]
    if e and e.mono == (Audio._mono and true or false) then return e.src end
    return nil
  end

  -- a kept sound's samples let go from the engine's cache (Lua number arrays, ~0.7 MB a second of
  -- sound, which every collection walks; the cache holds 34 s and a raid fills it): only one of
  -- DROP_FRAMES or more - a menu's tick stays, so the field does not bake it again -, and the
  -- engine's own cached Sources made from them with it (theirs hold the arrays too). The engine
  -- bakes it again if it plays it itself.
  local function dropRaw(num, hit)
    if not (hit and (hit.frames or 0) >= Rd.WARM.DROP_FRAMES and Audio._seRaw and Audio._seRaw[num] == hit) then return end
    Audio._seRaw[num] = nil
    Audio._seRawFrames = max(0, (Audio._seRawFrames or 0) - (hit.frames or 0))
    local cache = Audio._seSrcCache
    if cache then
      for k, e in pairs(cache) do
        if e.rawL == hit.rawL then
          cache[k] = nil
          if Audio._seSrcCount then Audio._seSrcCount = max(0, Audio._seSrcCount - 1) end
        end
      end
    end
  end

  -- the sound kept for an SE's number, made from the engine's bake while it still holds it (run as
  -- a warm-up job: _buildSeSoundData yields every 4096 samples)
  local function keptSource(num)
    local mono = Audio._mono and true or false
    local e = kept[num]
    if e and e.mono == mono then return e.src end
    local hit = Audio._seRaw and Audio._seRaw[num]
    if not (hit and not hit.loop and Audio._buildSeSoundData and love and love.audio) then return nil end
    local ok, sd = pcall(Audio._buildSeSoundData, hit.rawL, hit.rawR, 1, 0, mono)
    if not (ok and sd) then return nil end
    local okS, src = pcall(love.audio.newSource, sd, "static")
    if not (okS and src) then return nil end
    kept[num] = { src = src, mono = mono }
    dropRaw(num, hit)
    return src
  end

  -- a sound's keeping queued on the warm-up; its job's key (nil: kept already, or no warm-up)
  local function keepLater(num)
    if keptNow(num) or not (Warm and Warm.add) then return nil end
    local key = "max_raids:keep:" .. tostring(num)
    Warm.add(key, function() keptSource(num) end, 1)
    return key
  end

  -- a kept sound played as the engine plays an SE: the one on its player stopped, tracked, at the
  -- game's effects volume
  local function playKept(num)
    -- (a sound pack's own effect for it: the engine's player plays that)
    if ModAudio and ModAudio.sfxKey and ModAudio.sfxKey(num) then return false end
    local src = keptNow(num)
    if not src then return false end
    local info = Audio.songInfo and Audio.songInfo(num) or {}
    local mplay = tonumber(info.player) or 1
    if Audio._stopSePlayer then Audio._stopSePlayer(mplay) end
    local playing = false
    pcall(function() playing = src:isPlaying() end)
    if playing then
      local okC, copy = pcall(src.clone, src)
      if not (okC and copy) then return false end
      src = copy
    end
    pcall(src.stop, src)
    pcall(src.setVolume, src, min(1, Audio._sfxVolume or 1))
    pcall(src.play, src)
    local list = Audio._seSources
    if list and Audio._seMeta and Audio._seByPlayer then
      list[#list + 1] = src
      Audio._seByPlayer[mplay] = src
      Audio._seMeta[src] = { id = num, player = mplay }
      while #list > 8 do
        local idx = (list[1] == Audio._fanfareSource) and 2 or 1
        local old = table.remove(list, idx)
        if not old then break end
        if Audio._forgetSeSource then Audio._forgetSeSource(old) end
        pcall(old.stop, old)
      end
    end
    return true
  end

  -- a sound by its SE name (data/raid_sounds.lua): kept, else through the game's own player (and
  -- kept from its bake for the next time)
  function Rd.se(id)
    id = seName(id)
    if not (id and Audio and Audio.playSe) then return false end
    if r then r.lastSe = id end
    local num = SeIds and SeIds.resolve and SeIds.resolve(id)
    if num and playKept(num) then return true end
    local ok, played = pcall(Audio.playSe, id)
    if num then keepLater(num) end
    return ok and played
  end

  -- the version's caught songs (the engine's battle profile, as its catch plays them): intro, song
  local function caughtSongs()
    local Profile = engine("src.core.game3.battle.profile")
    local ok, prof = pcall(function() return Profile.get(nil) end)
    local snd = ok and prof and prof.sounds
    if not (snd and Audio and Audio.resolveSong) then return nil, nil end
    return Audio.resolveSong(snd.caughtIntro), Audio.resolveSong(snd.caught)
  end

  -- the raid's sounds, the likeliest first - the turn's: the four's moves (on the den screen those in
  -- its slots, then the rest of the party: the four can still change), the boss's moves (and how
  -- they land), how a blow lands, the battle's events (statuses, G-Max fields); then the four's Max Moves, the catch (its
  -- fanfare too), Run's gust. Into `w` (its list and seen) when given: the list grown once the four
  -- fight (their Max Moves).
  local function warmList(w)
    w = w or { list = {}, seen = {} }
    if not Sounds then return w end
    local out, seen = w.list, w.seen
    local function add(id)
      id = seName(id)
      if id and not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
    local function moveSounds(mv)
      if not mv then return end
      local spec = Rd.specOf(mv)
      add(Sounds.moveSe(spec, mv.typeName))
      add(Sounds.LAND[spec.shape or ""] or Sounds.LAND[spec[1] or ""])
    end
    -- (an Ultra Wormhole's ride first: it plays before the raid does)
    if r.ultra and Rd.Ride and Rd.Ride.SOUNDS then
      for _, se in ipairs(Rd.Ride.SOUNDS) do add(se) end
      w.rideN = #out
    end
    local mons = {}
    if r.members then
      for _, m in ipairs(r.members) do mons[#mons + 1] = m end
    else
      for i = 1, 4 do if r.slots and r.slots[i] then mons[#mons + 1] = r.slots[i] end end
      for _, p in ipairs(r.party or {}) do mons[#mons + 1] = p end
    end
    for _, m in ipairs(mons) do
      if m.b and m.b.moves then
        for _, mv in ipairs(m.b.moves) do moveSounds(mv) end
      elseif m.mon and Battle and Battle.move then
        for i = 1, 4 do
          local ref = m.mon.moves and m.mon.moves[i]
          if ref and ref ~= 0 then
            local ok, mv = pcall(Battle.move, ref)
            if ok then moveSounds(mv) end
          end
        end
      end
    end
    local boss = r.boss or (Battle and Battle.boss and r.key and select(2, pcall(Battle.boss, r.key)))
    if type(boss) == "table" then
      if boss.gmax then add(Sounds.GMAX_CHARGE); moveSounds(boss.gmax) end
      for _, mv in ipairs(boss.moves or {}) do moveSounds(mv) end
    end
    add(Sounds.HIT.plain); add(Sounds.HIT.super); add(Sounds.HIT.weak)
    local E = Sounds.EVENT
    for _, k in ipairs({ "shieldUp", "shieldHit", "shieldBreak", "faint", "back", "up", "down", "cheer",
      "dmaxOn", "dmaxGrow", "dmaxEnd", "guard" }) do add(E[k]) end
    for _, se in pairs(Sounds.SIDE or {}) do add(se) end
    -- (a status taking hold, a G-Max field's turn)
    for _, se in pairs(Sounds.STATUS or {}) do add(se) end
    for _, se in pairs(Sounds.FIELD or {}) do add(se) end
    for _, se in pairs(Sounds.WEATHER or {}) do add(se) end
    for _, se in pairs(Sounds.TERRAIN or {}) do add(se) end
    -- (the four's Max forms, for a Dynamax)
    for _, m in ipairs(mons) do
      for _, mv in ipairs(m.b and m.b.maxMoves or {}) do moveSounds(mv) end
    end
    local C = Sounds.CATCH
    for _, k in ipairs({ "throw", "open", "suck", "close", "land", "bounce", "wobble", "click", "burst", "gone" }) do add(C[k]) end
    -- (the caught fanfare, where the version plays it as a sound: Emerald's; a fanfare proper is
    -- baked on the engine's own thread)
    add((caughtSongs()))
    -- (Run's gust out of the den)
    add(Sounds.SHAPE.wind)
    w.members = r.members ~= nil
    return w
  end

  -- each frame: the next sound baked (the engine's warm-up runs it, a piece a frame), then kept (a
  -- job on the same warm-up), one at a time
  function Rd.stepWarm()
    if not (r and Audio and Audio.prewarmSe and Warm and SeIds and SeIds.resolve) then return end
    if not phaseRow().warm then return end
    local w = r.warm
    if not w then
      w = warmList()
      w.i, w.kept = 0, 0
      r.warm = w
    elseif not w.members and r.members then
      -- (the four fight now: their Max Moves added, and anything their battlers have that the den
      -- screen's party did not)
      warmList(w)
      w.done = nil
    end
    if w.done then return end
    -- (on the warp ride only its own sounds: a bake's samples are ~1 MB of heap a second of sound,
    -- and the rest of the list would set the collector off every two seconds of the flight; they
    -- are baked under the world's white card, with the black's budget)
    local riding = r.phase == "ride" and not r.rideEnd
    if riding and w.rideN and w.i >= w.rideN and not w.busy then return end
    -- (the extra: more while the screen is black between the den screen and the raid; none while
    -- frames already run long or the last extra ran far over - a slow device's frames kept short)
    local extra = Rd.WARM.EXTRA_S
    if (r.starting and r.starting.t0 and r.t - r.starting.t0 >= Rd.DEN_FADE.OUT)
      or (r.phase == "ride" and r.rideEnd) then
      extra = Rd.DEN_FADE.WARM_SE_S
    elseif (love.timer.getDelta() or 0) > Rd.WARM.SLOW_FRAME_S or (w.overUntil and r.t < w.overUntil)
      or (r.fadeIn or 0) > 0 then
      -- (nor while the raid fades in: its first frames are the heaviest)
      extra = 0
    end
    if Warm.step and extra > 0 then
      local t0 = love.timer.getTime()
      Warm.step(extra)
      if love.timer.getTime() - t0 > extra * 2 then w.overUntil = r.t + Rd.WARM.REST_S end
    end
    if w.busy then
      if Warm.pending(w.busy.key) then return end
      local num, keeping = w.busy.num, w.busy.keeping
      w.busy = nil
      if keptNow(num) then w.kept = w.kept + 1; return end
      -- (baked: its keeping next; a keeping that made nothing - a looped sound - is let go)
      local key = not keeping and keepLater(num)
      if key then w.busy = { key = key, num = num, keeping = true } end
      return
    end
    while w.i < #w.list do
      w.i = w.i + 1
      local num = SeIds.resolve(w.list[w.i])
      if num and not keptNow(num) then
        -- (still in the engine's cache: kept from it)
        if Audio._seRaw and Audio._seRaw[num] then
          local key = keepLater(num)
          if key then w.busy = { key = key, num = num, keeping = true }; return end
        end
        local ok, queued = pcall(Audio.prewarmSe, num, 1)
        -- (queued now, or still queued from before - a list begun again for a Dynamax Crystal)
        local key = "se:" .. tostring(num)
        if ok and (queued or Warm.pending(key)) then
          w.busy = { key = key, num = num }
          return
        end
      end
    end
    w.done = true
  end
  -- what the raid is doing, for the engine's slow-frame log (its F3 overlay): the phase, the event
  -- playing and its move, the last sound
  function Rd.perfLabel()
    if not r then return nil end
    local e = r.events and r.evI and r.events[r.evI]
    local mv = e and e.move
    -- (a change of phase or menu in the last second: what it came from)
    local last = r.trail and r.trail[#r.trail]
    local moved = last and (r.t or 0) - last.t < 1 and (" from " .. tostring(last.from)) or ""
    return ("raid %s%s%s%s%s"):format(tostring(r.phase), moved,
      e and (" " .. tostring(e.kind)) or "",
      type(mv) == "table" and mv.name and (" " .. tostring(mv.name)) or "",
      r.lastSe and (" se " .. tostring(r.lastSe)) or "")
  end

  -- (drivers) the sounds baked ahead: { list, i, kept, done }; Rd.keptSound(name) whether one is kept
  function Rd.warmState() return r and r.warm end
  function Rd.keptSound(name)
    local num = SeIds and SeIds.resolve and SeIds.resolve(seName(name))
    return num ~= nil and kept[num] ~= nil
  end

  -- a blow felt (Fx.onImpact): the raid's clock held a moment, the camera jabbed and shaken, the one
  -- struck flashing white and thrown back - all by the blow's power (0..1+, from the HP it takes)
  Rd.IMPACT = { STOP_S = 0.045, STOP_PER = 0.09, KICK = 1.5, KICK_PER = 4.5, SHAKE = 0.04, SHAKE_PER = 0.2 }
  -- a barrier event seen: its pills, its look, its sound and shake (at its own event, or at the blow
  -- that brought it, when the move's look carries it)
  local function shieldLook(e)
    if not r.boss then return end
    r.boss.shieldShown = e.step ~= "break" and { left = e.left, max = e.max } or nil
    if e.step == "hit" and Scene then Scene.shake(0.06, 0.25) end
    if Fx then
      if e.step == "up" then Fx.barrierUp(r.t)
      elseif e.step == "hit" then Fx.barrierHit(r.t)
      elseif e.step == "break" then
        Fx.barrierBreak(placeOf(r.boss), r.t)
        if Scene then Scene.shake(0.25, 0.6); if Scene.kick then Scene.kick(4, 0.4) end end
      end
    end
    if Sounds then
      local E2 = Sounds.EVENT
      Rd.se(e.step == "up" and E2.shieldUp or e.step == "break" and E2.shieldBreak or E2.shieldHit)
    end
  end
  function Rd.impact(T, power, key)
    if not r then return end
    local I = Rd.IMPACT
    local p = power or 0.5
    r.lastImpact = r.t
    -- its sound: what lands hard, once a move; the hit by how it does, once a moment (a spread move
    -- lands on all four together)
    if Sounds then
      if key and Sounds.LAND[key] and r.landSeAt ~= r.anim then
        r.landSeAt = r.anim
        Rd.se(Sounds.LAND[key])
      end
      if T.frac and (r.hitSeT or -1) + 0.05 < r.t then
        r.hitSeT = r.t
        local eff = T.eff or 1
        Rd.se(eff > 1 and Sounds.HIT.super or eff < 1 and Sounds.HIT.weak or Sounds.HIT.plain)
      end
    end
    -- its bar drains now, as the blow lands: the boss's block, or the members' cards at the top left
    -- (all the move hits, together)
    -- (the barrier as this blow left it: a segment off, broken, risen)
    if T.sh then
      for _, e in ipairs(T.sh) do
        shieldLook(e)
        e.shown = true
      end
      T.sh = nil
    end
    if T.b and T.hp then
      T.b.dispTarget = T.hp
      if T.b.boss then
        r.bossShow = true
      else
        local i = memberIndex(T.b)
        if i then
          if r.bossShow then r.bossShow, r.rows = false, {} end
          r.rows = r.rows or {}
          local have = false
          for _, row in ipairs(r.rows) do if row[1] == i then have = true end end
          if not have then r.rows[#r.rows + 1] = { i, r.members[i], kind = r.actions and r.actions[i] or "fight" } end
          table.sort(r.rows, function(x, y) return x[1] < y[1] end)
        end
      end
    end
    if not T.frac then
      -- (it missed, or did no harm: a small jolt only)
      if Scene then Scene.shake(I.SHAKE * 0.5, 0.2) end
      return
    end
    r.hitStop = max(r.hitStop or 0, I.STOP_S + I.STOP_PER * min(1, p))
    if Scene then
      if Scene.kick then Scene.kick(I.KICK + I.KICK_PER * min(1, p), 0.25 + 0.2 * p) end
      Scene.shake(I.SHAKE + I.SHAKE_PER * p, 0.3 + 0.35 * p)
      if Scene.hit then Scene.hit(T.boss and "boss" or T.i, min(1, p)) end
    end
  end
  if Fx then Fx.onImpact = function(T, power, _, _, key) Rd.impact(T, power, key) end end
  -- an earthquake: the camera shaking hard the whole while, and the party shaking with the ground
  if Fx then
    Fx.onQuake = function(seconds, big)
      if not Scene then return end
      Scene.shake(big and 0.32 or 0.24, seconds)
      if Scene.quake then Scene.quake(big and 1.3 or 1, seconds) end
    end
  end
  if Fx and Scene then
    Scene.onBack = function(G2) if r and phaseRow().fx then Fx.drawLayer(G2, "back", r.t) end end
    Scene.onMid = function(G2) if r and phaseRow().fx then Fx.drawLayer(G2, "mid", r.t) end end
  end

  -- a look made for the whole party, for a move with one target (a Max Move): a wave of water / fire /
  -- light -> a big beam, of the ground -> spikes under it, of sound -> rings, of wind -> blades
  Rd.ONE_TARGET = { ground = { "spikes", shape = "rock", big = true }, sound = { "rings", shape = "sound", big = true },
    wind = { "shot", shape = "blade", n = 4, big = true } }
  function Rd.oneTarget(spec)
    if spec[1] ~= "wave" then return spec end
    return Rd.ONE_TARGET[spec.shape or ""] or { "beam", big = true }
  end

  function Rd.specOf(mv, asTeam)
    if not (MoveFx and mv) then return { "slam" } end
    if mv.guard then return { "self", shape = "light" } end
    -- (a team move - a screen, a guard, a heal: its own look is drawn by its event)
    if mv.team and (mv.status or asTeam) then return { "self", shape = "light" } end
    if mv.isGmax then
      -- (a plain Max Move: the look of the move it comes from - on its one target: a wave over the
      -- whole party becomes its single-target kin)
      if mv.isMax then
        return Rd.oneTarget(MoveFx.MOVES[mv.baseKey or ""] or MoveFx.DEFAULT[mv.typeName or "NORMAL"] or { "beam" })
      end
      return Rd.oneTarget(MoveFx.GMAX[mv.key or ""] or { "beam", big = true })
    end
    return MoveFx.MOVES[mv.key or ""] or Rd.lookOf(mv) or MoveFx.DEFAULT[mv.typeName or "NORMAL"] or { "slam" }
  end

  -- a move with no look of its own takes one from what it does: a status move on its user (a stat
  -- raised, a heal) an aura round it; one giving a status a cloud of spores or gas, a jolt, a
  -- will-o'-wisp, or rings; one lowering the foe's stats rings; a drain its orbs coming back
  Rd.STATUS_LOOK = { GRASS = { "powder", shape = "spore" }, BUG = { "powder", shape = "spore" },
    POISON = { "powder", shape = "gas" }, ELECTRIC = { "bolt" }, FIRE = { "shot", shape = "ball" },
    GHOST = { "rings", shape = "dark" }, DARK = { "rings", shape = "dark" }, NORMAL = { "rings", shape = "eye" } }
  function Rd.lookOf(mv)
    local s = mv.side
    if not s then return nil end
    if mv.status then
      if s.self or s.selfStages or s.heal or s.boost then return { "self" } end
      if s.status then return Rd.STATUS_LOOK[mv.typeName or ""] or { "rings", shape = "psychic" } end
      if s.stages or s.foeStages then return { "rings", shape = "eye" } end
      return { "rings", shape = "psychic" }
    end
    if (tonumber(s.drain) or 0) > 0 then return { "drain" } end
    return nil
  end

  -- the pixel art an event plays on its battler (Fx.sheet): a status taking hold, a turn lost to it,
  -- poison or a burn hurting, a heal, a critical hit
  Rd.STATUS_SHEET = { SLP = "sleep", PSN = "acid", TOX = "acid", BRN = "burn", FRZ = "freeze", PAR = "stunned" }
  Rd.SHEET_S = 1.8
  function Rd.eventSheet(e)
    if not (Fx and Fx.sheet) then return end
    local key, who = nil, e.who
    if e.kind == "status" then
      key = Rd.STATUS_SHEET[e.status or ""] or (e.confused and "confused") or (e.attract and "charmed") or nil
    elseif e.kind == "cant" then
      key = Rd.STATUS_SHEET[e.ail or ""] or (e.confused and "confused") or (e.attract and "charmed") or nil
    elseif e.kind == "residual" and e.ail then key = Rd.STATUS_SHEET[e.ail]
    elseif e.kind == "heal" then key = "heal"
    elseif e.kind == "crit" then key, who = "crit", e.target end
    local A = key and who and placeOf(who)
    if A then Fx.sheet(key, A, r.t, Rd.SHEET_S) end
  end

  -- a multi-hit move's look made to land each hit: a volley of n shots, or n strikes in a row
  local STRIKES = { slam = true, slash = true, bite = true, multi = true, spikes = true }
  function Rd.manyHits(spec, n)
    if n <= 1 then return spec end
    if spec[1] == "shot" then return { "shot", shape = spec.shape, n = n, big = spec.big } end
    if STRIKES[spec[1]] then return { "multi", shape = spec.shape, n = n, big = spec.big } end
    return { "shot", shape = (spec[1] == "drop" and spec.shape) or "ball", n = n, big = spec.big }
  end

  -- at a use: whom it falls on (the events up to the next move), when its look starts
  function Rd.scheduleMove(e)
    if not Fx then return end
    local mv = e.move
    -- (Pollen Puff on an ally: no hit follows, it heals)
    local asTeam = false
    if mv and mv.team and not mv.status then
      asTeam = true
      for j = r.evI + 1, #(r.events or {}) do
        local x = r.events[j]
        if x.kind == "use" or x.kind == "over" then break end
        if x.kind == "damage" or x.kind == "miss" or x.kind == "guard" then asTeam = false; break end
      end
    end
    local spec = Rd.specOf(mv, asTeam)
    local targets = {}
    if spec[1] ~= "self" then
      local list = r.events or {}
      local seen = {}
      local shStop = false
      for j = r.evI + 1, #list do
        local x = list[j]
        if x.kind == "use" or x.kind == "over" or x.kind == "cheer" or x.kind == "item" then break end
        -- (a Max / G-Max Move strikes one: its effect on the others - Volt Crash paralysing them all -
        -- is not where its look lands)
        local who = x.target or (not (mv and mv.isGmax) and (x.kind == "status" or x.kind == "stage") and x.who ~= e.who
          and x.who) or nil
        if who and not seen[who] then seen[who] = { b = who }; targets[#targets + 1] = seen[who] end
        -- (how hard it lands on each: the share of its HP the move takes)
        -- (its hits are felt in its look: their own events make no second sound or shake)
        if x.kind == "damage" and spec[1] ~= "self" then x.looked = true end
        if who and x.kind == "damage" and x.amount then
          local most = max(1, tonumber(who.mon and who.mon.maxHp) or 1)
          local s = seen[who]
          s.frac = (s.frac or 0) + x.amount / most
          s.hp = x.hp
          -- (each hit's HP after it, for a multi-hit move's bar to step down blow by blow)
          s.hps = s.hps or {}
          s.hps[#s.hps + 1] = x.hp
        end
        if who and x.kind == "effect" and x.eff then seen[who].eff = x.eff end
        -- (the barrier's events go with the blow that brought them: a segment off before its hit's
        -- damage event, broken or risen after it - played as that blow lands, `shs[k]`)
        -- (not past the turn's end on it - poison, a field, Future Sight - which plays on its own)
        if (x.kind == "residual" or (x.kind == "damage" and x.text)) and (x.who and x.who.boss or x.target and x.target.boss) then
          shStop = true
        end
        if x.kind == "shield" and x.who and x.who.boss and not shStop then
          local s = seen[x.who]
          local k = (s and s.hps and #s.hps or 0) + (x.step == "hit" and 1 or 0)
          if k > 0 then
            if not s then s = { b = x.who }; seen[x.who] = s; targets[#targets + 1] = s end
            s.shs = s.shs or {}
            s.shs[k] = s.shs[k] or {}
            local list = s.shs[k]
            list[#list + 1] = x
            x.looked = true
            if not x.text then x.quick = true end
          end
        end
      end
    end
    -- (a status move reaching no one - Splash, a move on the user or its field: an aura round it)
    if mv and mv.status and #targets == 0 and spec[1] ~= "self" then spec = { "self" } end
    -- (a multi-hit move: as many blows as landed)
    local most = 0
    for _, t in ipairs(targets) do most = max(most, t.hps and #t.hps or 0) end
    spec = Rd.manyHits(spec, most)
    -- (its bar stepped down blow by blow in the look: each hit's own event then passes at once, so
    -- "Hit n times!" follows the last blow)
    if most > 1 then
      for j = r.evI + 1, #(r.events or {}) do
        local x = r.events[j]
        if x.kind == "use" or x.kind == "over" then break end
        if x.kind == "damage" and x.looked then x.quick = true end
      end
    end
    local words = Rd.chars(e.text) / Rd.MSG.CPS + 0.25
    local gmax = mv and mv.isGmax and not mv.guard
    local at = r.t + words + (gmax and Rd.GMAX_CHARGE_S or 0)
    local K = Fx.KIND[(spec[1] == "drop" and spec.shape == "slab") and "slab" or spec[1]] or Fx.KIND.slam
    local len = K[1] * (gmax and Fx.GMAX_K or 1)
    -- (a multi-hit move: its blows one at a time, a pause between: the look lasts to the last)
    if Fx.lengthOf and (spec[1] == "multi" or (spec[1] == "shot" and (spec.n or 1) > 1)) then
      len = Fx.lengthOf(spec, gmax)
    end
    r.anim = { at = at, spec = spec, user = e.who, targets = targets, type = mv and mv.typeName or "NORMAL",
      gmax = gmax, chargeAt = gmax and (r.t + words) or nil, len = len,
      impact = K[2] and K[2] * (gmax and Fx.GMAX_K or 1) or len,
      last = most > 1 and Fx.lastHit and Fx.lastHit(spec, gmax) or nil }
  end

  -- each frame: the G-Max charge, the look's start, the boss's lunge
  function Rd.stepMove()
    local a = r.anim
    if not a then r.lunge, r.jump = 0, 0; return end
    if a.chargeAt and not a.charged and r.t >= a.chargeAt then
      a.charged = true
      r.say = nil
      if a.user.boss then
        if Scene then Scene.shot("boss", 0.5); Scene.burst(); Scene.shake(0.2, 1.0) end
        Rd.cry(r.key)
      else
        -- (one of the team's Max Moves: the giant gathering itself, its own cry)
        local i = memberIndex(a.user)
        if Scene and i then Scene.shot("member", 0.5, i); Scene.shake(0.12, 0.8) end
        local sp = a.user.species or (a.user.mon and a.user.mon.species)
        if sp then Rd.bigCry(sp) end
      end
      if Sounds then Rd.se(Sounds.GMAX_CHARGE) end
      Fx.charge(placeOf(a.user), r.t, Rd.GMAX_CHARGE_S)
    end
    if not a.started and r.t >= a.at then
      a.started = true
      r.say = nil
      -- (a G-Max move: back to whom it falls on for the blow - the boss, pulled back, for the team's)
      if a.gmax and Scene then
        if #a.targets > 1 then Scene.shot("spread", 0.3)
        elseif a.targets[1] and memberIndex(a.targets[1].b) then Scene.shot("target", 0.3, memberIndex(a.targets[1].b))
        elseif not a.user.boss then Scene.shot("spread", 0.3) end
      end
      local from = placeOf(a.user)
      local tg = {}
      for _, t in ipairs(a.targets) do
        local p = placeOf(t.b)
        if p then
          p.frac, p.hp, p.b, p.eff, p.hps, p.shs = t.frac, t.hp, t.b, t.eff, t.hps, t.shs
          -- (a look of one blow carries every barrier event at it; a multi-hit's take theirs blow by blow)
          p.sh = nil
          if t.shs then
            local all = {}
            for k = 1, #(t.hps or {}) + 1 do for _, x in ipairs(t.shs[k] or {}) do all[#all + 1] = x end end
            p.sh = all
          end
          tg[#tg + 1] = p
        end
      end
      if from then Fx.move(a.spec, a.type, from, tg, r.t, a.gmax) end
      if Sounds then Rd.se(Sounds.moveSe(a.spec, a.type)) end
      a.blow = 1
    end
    -- a multi-hit move's next blows: each sets off with its own sound
    if a.started and Fx.blowsOf and a.blow and a.blow < Fx.blowsOf(a.spec)
        and r.t >= a.at + Fx.launchAt(a.spec, a.blow + 1, a.gmax) then
      a.blow = a.blow + 1
      if Sounds then Rd.se(Sounds.moveSe(a.spec, a.type)) end
    end
    -- the boss rears and lunges into its strikes
    r.lunge, r.jump = 0, 0
    -- its bite: it crouches, leaps and comes down as the jaws snap shut
    if a.started and a.user.boss and a.spec[1] == "bite" then
      local u = (r.t - a.at) / math.max(0.1, a.impact)
      if u >= 0 and u < 0.2 then r.jump = -0.35 * math.sin(u / 0.2 * math.pi)
      elseif u >= 0.2 and u <= 1 then r.jump = math.sin((u - 0.2) / 0.8 * math.pi)
      elseif u > 1 and u < 1.25 then r.jump = -0.25 * math.sin((u - 1) / 0.25 * math.pi) end
    end
    if a.started and a.user.boss and LUNGE[a.spec[1]] then
      local u = (r.t - a.at) / math.max(0.1, a.impact)
      if u >= 0 and u <= 1.4 then r.lunge = math.sin(math.min(1, u) * math.pi) end
    end
    if r.t > a.at + a.len + 0.2 then r.anim = nil end
  end

  -- (drivers) a look played now, outside any turn: spec (a table, or a move's key), the user (the boss,
  -- or a member's place), whom it falls on (members' places, or "boss"), frac (the HP each loses)
  function Rd.testLook(spec, typeName, user, onto, gmax, frac)
    if not (r and Fx) then return nil end
    if type(spec) == "string" then spec = (gmax and MoveFx.GMAX[spec]) or MoveFx.MOVES[spec] or { "slam" } end
    local function battler(w) if w == "boss" then return r.boss end return r.members[w] and r.members[w].b end
    local targets = {}
    for _, w in ipairs(onto or {}) do
      local b = battler(w)
      if b then targets[#targets + 1] = { b = b, frac = frac } end
    end
    local K = Fx.KIND[(spec[1] == "drop" and spec.shape == "slab") and "slab" or spec[1]] or Fx.KIND.slam
    local len = K[1] * (gmax and Fx.GMAX_K or 1)
    -- (a multi-hit move: its blows one at a time, a pause between: the look lasts to the last)
    if Fx.lengthOf and (spec[1] == "multi" or (spec[1] == "shot" and (spec.n or 1) > 1)) then
      len = Fx.lengthOf(spec, gmax)
    end
    r.anim = { at = r.t + (gmax and Rd.GMAX_CHARGE_S or 0), spec = spec, user = battler(user), targets = targets,
      type = typeName or "NORMAL", gmax = gmax, chargeAt = gmax and r.t or nil, len = len,
      impact = K[2] and K[2] * (gmax and Fx.GMAX_K or 1) or len }
    return r.anim
  end

  -- the members a boss's move at events[k] falls on: those hit, missed or touched by it, up to the
  -- next move
  function Rd.targetsAhead(k)
    local out, seen = {}, {}
    local list = r.events or {}
    for j = k + 1, #list do
      local e = list[j]
      if e.kind == "use" or e.kind == "over" or e.kind == "cheer" or e.kind == "item" then break end
      local who = e.target or ((e.kind == "status" or e.kind == "stage") and e.who) or nil
      local i = who and not who.boss and memberIndex(who)
      if i and not seen[i] then seen[i] = true; out[#out + 1] = i end
    end
    table.sort(out)
    return out
  end

  -- ------- the team moves' looks (src/raid_sim.lua `side` events): what lasts on a side - its screens,
  -- Safeguard, mist, Tailwind - is kept from the event that raised it to the one that ends it (the sim
  -- has run the whole turn already, so its own state is the turn's end); a turn's guards, Follow Me
  -- and Protect last until the next turn's commands; a wish waits over its place until it comes true
  Rd.SIDE_LASTING = { reflect = true, light = true, veil = true, safeguard = true, mist = true, tailwind = true,
    gravity = true }
  Rd.SIDE_TURN = { wide = true, quick = true, mat = true, crafty = true, redirect = true }
  local function sideFx()
    r.sideFx = r.sideFx or { team = {}, boss = {}, field = {} }
    r.sideFx.field = r.sideFx.field or {}
    return r.sideFx
  end
  function Rd.sideEvent(e)
    local sf = sideFx()[e.side or "team"]
    local what = e.what
    local i = e.who and memberIndex(e.who)
    if what == "blown" then
      for k in pairs(Rd.SIDE_LASTING) do
        if k ~= "tailwind" and sf[k] then sf[k] = nil; sf[k .. "Off"] = r.t end
      end
    elseif Rd.SIDE_LASTING[what] then
      if e.up then sf[what], sf[what .. "Off"] = r.t, nil
      elseif sf[what] then sf[what] = nil; sf[what .. "Off"] = r.t end
    elseif Rd.SIDE_TURN[what] then
      r.turnFx = r.turnFx or {}
      r.turnFx[#r.turnFx + 1] = { what = what, side = e.side or "team", t0 = r.t, who = e.who }
    elseif what == "wish" and i then
      r.wishFx = r.wishFx or {}
      r.wishFx[i] = r.t
    end
    if Sounds and Sounds.SIDE and e.up ~= false then Rd.se(Sounds.SIDE[what]) end
    -- the camera: the whole team for what covers it; the one it is about
    if Scene then
      if (Rd.SIDE_LASTING[what] or Rd.SIDE_TURN[what] or what == "cure" or what == "blown") and what ~= "redirect" then
        if e.up ~= false and Scene.shotName() ~= "spread" then Scene.shot("spread", Rd.EVENT.CAM_S) end
      elseif e.target and memberIndex(e.target) then Scene.shot("target", Rd.EVENT.CAM_S, memberIndex(e.target))
      elseif i then Scene.shot("target", Rd.EVENT.CAM_S, i) end
    end
    if Fx and Fx.teamCast and e.up ~= false then
      Fx.teamCast(what, e.side or "team", e.who and placeOf(e.who) or nil, e.target and placeOf(e.target) or nil, r.t)
    end
  end
  -- a heal: green sparkles rising round whoever it reaches (a wish come true: its star falls first)
  function Rd.healSparkle(who, wish)
    if wish and r.wishFx then
      local i = who and memberIndex(who)
      if i then r.wishFx[i] = nil end
    end
    local A = who and placeOf(who)
    if Fx and Fx.healSparkle and A then Fx.healSparkle(A, wish, r.t) end
  end

  local function startEvent(e)
    local E = Rd.EVENT
    r.evT = r.t
    showFor(e)
    statusTold(e)
    if e.fieldType then r.fieldShown = e.fieldType end
    -- the weather / terrain shown (Fx draws them from the field's record): from this event on, the
    -- last one fading
    if e.kind == "field" and (e.weather ~= nil or e.terrain ~= nil) then
      local f = sideFx().field
      local what = e.weather ~= nil and "weather" or "terrain"
      local kind = e[what]
      if f[what] and f[what] ~= kind then f[what .. "Was"], f[what .. "Off"] = f[what], r.t end
      if kind then f[what], f[what .. "T"] = kind, r.t else f[what] = nil end
    end
    -- the barrier's pills follow the events (gone once broken); one shown at the blow that brought it
    -- is left as it is (setting it again would bring back pills a later break took away)
    if e.kind == "shield" and r.boss and not e.shown then shieldLook(e) end
    if e.kind == "faint" and not e.who.boss then r.shownFaints = (r.shownFaints or 0) + 1 end
    if Sounds then
      local E2 = Sounds.EVENT
      if e.kind == "faint" then Rd.se(E2.faint)
      elseif e.kind == "back" then Rd.se(E2.back)
      elseif e.kind == "item" then Rd.se(E2.item)
      elseif e.kind == "heal" then Rd.se(E2.heal)
      elseif e.kind == "cheer" then Rd.se(E2.cheer)
      elseif e.kind == "stage" then Rd.se((e.n or 0) >= 0 and E2.up or E2.down)
      elseif e.kind == "status" and e.status then Rd.se(Sounds.STATUS[e.status])
      elseif (e.kind == "status" or e.kind == "cant") and e.confused then Rd.se(Sounds.SHAPE.eye)
      elseif (e.kind == "status" or e.kind == "cant") and e.attract then Rd.se(Sounds.SHAPE.heart)
      elseif (e.kind == "status" or e.kind == "cant") and e.torment then Rd.se(Sounds.SIDE.torment)
      elseif e.kind == "field" and (e.fieldType or e.foeField) then Rd.se(Sounds.FIELD[e.fieldType or e.foeField])
      elseif e.kind == "field" and e.weather then Rd.se(Sounds.WEATHER and Sounds.WEATHER[e.weather])
      elseif e.kind == "field" and e.terrain then Rd.se(Sounds.TERRAIN and Sounds.TERRAIN[e.terrain])
      elseif e.kind == "shield" then
        -- (its sound played with its look)
      elseif (e.kind == "damage" or e.kind == "residual") and not e.looked then
        -- (a hit with no look of its own: poison, a trap, the field)
        Rd.se(Sounds.HIT.plain)
      end
    end
    -- a member fainting is taken off the field (it shrinks away, red); one coming back grows in
    if (e.kind == "faint" or e.kind == "back") and not e.who.boss then
      local i = memberIndex(e.who)
      local m = i and r.members[i]
      if m then
        if e.kind == "faint" then m.faintT, m.backT, m.away = r.t, nil, nil else m.backT = r.t end
        local A = placeOf(e.who)
        if Fx and A then
          if e.kind == "faint" then
            Fx.emit("light", A.X, A.Y, A.Z + 0.3, 0, 0, 0, 0.5, A.h * 2.5, 1, 0.2, 0.25, 0.45)
          else
            Fx.emit("light", A.X, A.Y, A.Z + 0.3, 0, 0, 0, 0.5, A.h * 2.5, 1, 1, 1, 0.45)
          end
        end
      end
    end
    -- Dynamax on the team: the camera back on the member, red energy gathering into it, a flash, and
    -- it grows giant with its cry; back to its size, the energy bursting off it as it shrinks
    if e.kind == "dynamax" or e.kind == "dynamaxEnd" then
      local i = memberIndex(e.who)
      local m = i and r.members[i]
      if m then
        local up = e.kind == "dynamax"
        m.giantFrom, m.giantTo, m.giantT = m.giant or (up and 0 or 1), up and 1 or 0, r.t
        m.giantDelay = up and Rd.DMAX.CHARGE_S or 0
        if up then
          note("dynamax", e.gmax == true)
          m.gmaxLook = e.gmax or nil
          -- (its Gigantamax form's back sheet, loaded once a raid)
          if e.gmax and m.gmaxSheet == nil then m.gmaxSheet = Rd.gmaxBackFor(m) end
        end
        local A = placeOf(e.who)
        if Scene then
          Scene.giant[i] = up and 1 or 0
          -- (pulled back: the whole giant beside the boss)
          Scene.shot("spread", E.CAM_S)
          Scene.shake(up and 0.18 or 0.1, up and 1.2 or 0.5)
        end
        if Fx and A then
          if up then
            Fx.charge(A, r.t, Rd.DMAX.CHARGE_S)
            Fx.emit("light", A.X, A.Y, A.Z + 0.3, 0, 0, 0, 0.6, A.h * 3, 1, 0.2, 0.35, 0.6)
          else
            Fx.emit("light", A.X, A.Y, A.Z + 0.3, 0, 0, 0, 0.5, A.h * 2, 1, 0.3, 0.4, 0.5)
          end
        end
        if Sounds then Rd.se(up and Sounds.EVENT.dmaxGrow or Sounds.EVENT.dmaxEnd) end
        if up then Rd.bigCry(e.who.species or (e.who.mon and e.who.mon.species)) end
        if e.hp then e.who.dispTarget = e.hp end
        if e.text then
          Rd.say(e.text)
          r.evDur = max(Rd.chars(e.text) / Rd.MSG.CPS + E.HOLD_S, (up and Rd.DMAX.CHARGE_S or 0) + Rd.DMAX.GROW_S + 0.3)
        else
          r.say = nil
          r.evDur = Rd.DMAX.GROW_S
        end
        return
      end
    end
    -- a charging turn: Fly, Bounce, Dig, Dive, Phantom Force take the member off the field (up out of
    -- sight, into the ground or the water, gone) until it strikes, or held from striking; any other
    -- (Solar Beam, Skull Bash) gathers its energy round it
    if e.kind == "status" and e.charge and e.who and not e.who.boss then
      local m = r.members[memberIndex(e.who) or 0]
      local A = placeOf(e.who)
      if m and e.semi then
        m.away = e.semi == true and "vanish" or e.semi
        m.awayT, m.awayBack = r.t, nil
        if Fx and A then Fx.hit(Rd.AWAY_HIT[m.away] or "NORMAL", A, 0.4, r.t) end
      elseif Fx and A then
        Fx.move({ "self" }, e.move and e.move.typeName or "NORMAL", A, {}, r.t)
      end
    end
    if (e.kind == "use" or e.kind == "cant") and e.who and not e.who.boss then
      local m = r.members[memberIndex(e.who) or 0]
      if m and m.away and not m.awayBack then m.awayBack = r.t end
    end
    Rd.eventSheet(e)
    if e.kind == "side" then Rd.sideEvent(e) end
    if e.kind == "heal" then Rd.healSparkle(e.who, e.wish) end
    if e.kind == "guard" and (e.protect or e.max) and not (e.blocked or e.pierced) then
      -- (Protect / Max Guard up: its bubble stays round it for the turn)
      r.protectFx = r.protectFx or {}
      r.protectFx[e.who] = { t0 = r.t, max = e.max or nil }
    end
    if e.kind == "guard" and (e.blocked or e.pierced) then
      r.protectFx = r.protectFx or {}
      local p = r.protectFx[e.who]
      if p then p.hitT = r.t end
      if Fx and Fx.teamHit then Fx.teamHit(e.what or "protect", r.t) end
    end
    if e.kind == "guard" then
      local i = memberIndex(e.who)
      local A = placeOf(e.who)
      if Fx and A then Fx.emit("light", A.X, A.Y, A.Z + 0.4, 0, 0, 0, 0.5, A.h * 1.6, 0.4, 0.9, 1, 0.55) end
      if Sounds then Rd.se(Sounds.EVENT.guard) end
      if Scene and i and not e.blocked then Scene.shot("member", E.CAM_S, i) end
    end
    if (e.kind == "use" or e.kind == "over") and Fx and Fx.settle then Fx.settle(r.t) end
    if e.kind == "use" then Rd.scheduleMove(e) end
    if e.kind == "use" then
      local i = memberIndex(e.who)
      if Scene then
        if i then Scene.shot("attack", E.CAM_S, i)
        else
          -- the boss's move: the camera on it and whom it falls on - one member, or all of them
          local hit = Rd.targetsAhead(r.evI)
          if #hit > 1 then Scene.shot("spread", E.CAM_S)
          elseif #hit == 1 then Scene.shot("target", E.CAM_S, hit[1])
          else Scene.shot("boss", E.CAM_S) end
        end
      end
      if i then r.focus = i end
    end
    -- an effect resolving on one member - a G-Max field or a status hurting it at the turn's end, a
    -- G-Max move's status or stat change landing on each - the camera on that member, one after
    -- another (not while a move's look is still playing: it is left to finish)
    -- the boss acting on itself or the field - its aura flaring and its stats rising, wiping the
    -- team's stat changes, its veil - pulled back as for its spread attacks
    -- (and its barrier rising or breaking: Wooble 2026-10-27, it went by unseen behind a member's
    -- shoulder while the round's other blows chipped on through it)
    local barrier = e.kind == "shield" and (e.step == "up" or e.step == "break")
    if Scene and (e.kind == "residual" or e.kind == "status" or e.kind == "stage" or e.kind == "field" or barrier) then
      local who = e.target or e.who
      local a = r.anim
      local looking = a and a.started and r.t < a.at + (a.impact or a.len or 0)
      if not looking and not (a and not a.started) then
        if who and who.boss then
          if (e.kind == "field" or e.kind == "stage" or barrier) and Scene.shotName() ~= "spread" then Scene.shot("spread", E.CAM_S) end
        else
          local i = who and memberIndex(who)
          if i then Scene.shot("target", E.CAM_S, i) end
        end
      end
    end
    local hit = e.target or e.who
    if e.hp and hit then
      hit.dispTarget = e.hp
      local i = memberIndex(hit)
      if i then r.focus = i end
      if (e.kind == "damage" or e.kind == "residual") and Scene and not e.looked then
        Scene.shake(hit.boss and 0.08 or 0.14, 0.4)
      end
    end
    if e.text then
      Rd.say(e.text)
      r.evDur = Rd.chars(e.text) / Rd.MSG.CPS + E.HOLD_S
      -- (a move's use lasts until its look has landed)
      if e.kind == "use" and r.anim then
        r.evDur = max(r.evDur, r.anim.at - r.t + (r.anim.last or r.anim.impact or r.anim.len) + 0.15)
      end
    else
      -- (a hit lands with no words: the band steps aside while the bar drains)
      r.say = nil
      r.evDur = e.quick and E.QUICK_S or E.DAMAGE_S
    end
  end

  -- the end of the raid's last words: the den's outcome (deps.onEnd), then back to the field
  local function finish()
    local outcome = r.sim and r.sim.over
    r.outcome = outcome
    if deps.onEnd then pcall(deps.onEnd, r.den, outcome, r) end
    if outcome == "win" and Rewards then return Rd.startCatch() end
    Rd.close()
  end

  -- ------- the catch (Sword / Shield's: one throw after the win, a ball the player picks) and the
  -- rewards card (src/rewards.lua does the giving)

  -- the throw, in one motion: the giant ball comes out (APPEAR), is tossed up spinning and turns its
  -- front to the boss as it falls back (TOSS), is cocked back (COCK) and lobbed (LOB) - over the party
  -- the raid's clock slows to SLOW (Rd.throwScale), the camera following the ball (CHASE); still flying it opens (OPEN_S of the
  -- lob), the boss is pulled in on streams of light (SUCK_S on); at the lob's end the clock is back,
  -- it snaps shut (CLOSE), turns its front to the camera with a hop and slams into the ground
  -- (SLAM), into a crater of thrown-up rocks (SETTLE), then three checks: each a slow wobble round a
  -- cone with its button lit (CHECK each). Caught: the button flares, a flash, and the giant ball
  -- shrinks into the real one (SHRINK), whose button lights green with sparkles (GOTCHA). Broken
  -- free: it bursts. BALL_M its diameter in metres (a member stands 1.1), SMALL_M the real ball's.
  -- Lengths in the raid's seconds (the slow stretch runs longer in real time); the _S marks are
  -- shares of the lob's length.
  Rd.THROW = { APPEAR = 0.2, TOSS = 0.55, TOSS_H = 0.8, TOSS_SPINS = 1, COCK = 0.24,
    COCK_BACK = { 0.35, -0.35, 0.7 }, LOB = 1.25, LOB_ARC = 1.1, LOB_EASE = 2.4,
    SLOW_S = 0.3, OPEN_S = 0.36, SUCK_S = 0.42, OPEN = 0.16, CLOSE = 0.08, SLAM = 0.36, SLAM_HOP = 0.25,
    SLOW = 0.5, SLOW_IN = 0.3,
    AIM_BIAS = 0.5, AIM_PITCH = 0.3, STREAMS = 16,
    CHASE = { BACK = 6.0, UP = 1.8, SIDE = 2.0, LOOK_K = 0.5, FOV = 54, IN0 = 0.08, IN1 = 0.32 },
    SETTLE = 0.35, CHECK = 0.72, CHECKS = 3, LEAN = 0.34, FLARE = 0.25, SHRINK = 0.45, GOTCHA = 1.0,
    BALL_M = 2.2, SMALL_M = 0.4 }
  local BALL_RGB = {
    ITEM_POKE_BALL = { 0.9, 0.15, 0.15 }, ITEM_GREAT_BALL = { 0.2, 0.45, 0.95 }, ITEM_ULTRA_BALL = { 0.95, 0.8, 0.15 },
    ITEM_MASTER_BALL = { 0.55, 0.25, 0.75 }, ITEM_PREMIER_BALL = { 0.95, 0.95, 0.95 }, ITEM_LUXURY_BALL = { 0.15, 0.15, 0.18 },
    ITEM_NET_BALL = { 0.2, 0.75, 0.75 }, ITEM_DIVE_BALL = { 0.3, 0.6, 0.95 }, ITEM_NEST_BALL = { 0.55, 0.8, 0.2 },
    ITEM_REPEAT_BALL = { 0.95, 0.5, 0.15 }, ITEM_TIMER_BALL = { 0.95, 0.95, 0.95 },
  }

  -- the ball's markings (fx.lua drawBall `kind`), and the wobbles' marks
  local PUSH = { "push1", "push2", "push3", "push4" }
  local BALL_KIND = { ITEM_GREAT_BALL = 1, ITEM_ULTRA_BALL = 2, ITEM_MASTER_BALL = 3 }

  -- the choice, as Sword / Shield's (Wooble's screenshots): two pills at the lower right, Catch and
  -- Don't Catch; Catch opens the ball box - the ball's name, how many, left / right through every ball
  -- the bag holds, its description, Use. No chance is shown.
  function Rd.startCatch()
    Rd.go("catch")
    -- (the battle's last words have had their time: the choice comes up at once, its taps taken)
    r.say = nil
    r.events, r.rows, r.bossShow = nil, {}, true
    if r.boss then r.boss.shieldShown = nil end
    local balls = Rewards.balls()
    for _, bl in ipairs(balls) do
      bl.desc = Rewards.itemDesc and Rewards.itemDesc(bl.item) or ""
      bl.rgb = BALL_RGB[bl.key]
    end
    r.cmd = { menu = "catchq", cursor = 1, balls = balls, ball = 1, chosen = {}, moveList = {} }
    -- (the rewards given now - they hang on nothing in the catch - so the card's fonts and the
    -- items' pictures are made during it, a step a frame: made as the card came up they took ~90 ms
    -- of its first frame on a slow device)
    local okG, given = pcall(Rewards.give, r, r.rng)
    if okG then
      r.given, r.cardPrep = given, 0
      note("won", r)
    else
      mod.log:warn("raid rewards failed: %s", tostring(given))
    end
    -- (another mod's boss that cannot be caught: on to the rewards card)
    local rec = Bosses[r.key]
    if rec and rec.catch == false then return Rd.startRewards() end
    if Scene then Scene.shot("field", 0.8) end
    Rd.music("capture")
    if #balls == 0 then r.cmd.cursor = 2 end
    return true
  end

  -- Catch (the ball box), Don't Catch (on to the rewards)
  function Rd.catchChoose(which)
    if not (r and r.phase == "catch") then return false end
    if which == "catch" then
      if #r.cmd.balls == 0 then
        Rd.say(T("You don't have any Poké Balls..."))
        return false
      end
      r.say = nil
      Rd.setMenu("ballbox")
      return true
    end
    return Rd.startRewards()
  end
  -- the catch's words ("You don't have any Poke Balls...") put away: back to the choice, on Don't
  -- Catch - by A, B or a tap anywhere, on either screen (the choice is hidden under them)
  function Rd.catchSayDone()
    if not (r and r.phase == "catch" and r.say) then return false end
    r.say = nil
    if r.cmd and r.cmd.menu == "catchq" then r.cmd.cursor = 2 end
    return true
  end
  function Rd.catchBack()
    if r and r.phase == "catch" and r.cmd.menu == "ballbox" then return Rd.setMenu("catchq") end
    return false
  end
  function Rd.catchBall(d)
    if not (r and r.phase == "catch") then return end
    local n = #r.cmd.balls
    if n > 0 then r.cmd.ball = (r.cmd.ball - 1 + d) % n + 1 end
  end

  -- a ball thrown (i: its place in the box; the one shown when nil)
  function Rd.pickBall(i)
    if not (r and r.phase == "catch") then return false end
    local ball = r.cmd.balls[i or r.cmd.ball]
    if not ball then return false end
    local level = r.boss and r.boss.mon.level or 20
    -- (a raid on RAID DIFFICULTY Solo: the catch is sure)
    local caught, info = Rewards.throw(r.key, level, ball, r.rng, r.boss and r.boss.mon.ivs or nil, r.boss and r.boss.gender,
      r.shiny, r.boss and r.boss.solo == true)
    r.throw = { t0 = r.t, caught = caught, info = type(info) == "table" and info or nil, ball = ball,
      rgb = BALL_RGB[ball.key] or BALL_RGB.ITEM_POKE_BALL, said = {}, cues = {}, acc = 0 }
    Rd.go("throw")
    r.say = nil
    -- (behind the party, the ball held up toward the boss)
    if Scene then Scene.shot("field", 0.5) end
    return true
  end

  local catchWhere = { catch = {}, leave = {}, left = {}, right = {}, use = {}, back = {}, panel = {} }
  Rd.catchWhere = catchWhere
  local function rsetC(t, x, y, w, h) t.x, t.y, t.w, t.h = x, y, w, h; return t end

  -- the choices as the battle pad's pills (each its emblem), the chevron at the selected one
  local CATCH_ITEMS = {
    catch = { id = "catch", word = T.mark("Catch"), rgb = { 0.93, 0.18, 0.42 } },
    leave = { id = "leave", word = T.mark("Don't Catch"), rgb = { 0.6, 0.6, 0.66 } },
    use = { id = "use", word = T.mark("Use"), rgb = { 0.93, 0.18, 0.42 } },
  }
  local function catchPill(G, t, item, sel, live, alone)
    if Pad and Pad.commandPill then return Pad.commandPill(G, t, item, sel, live, alone) end
    local rad = t.h / 2
    if sel then G.setColor(0.04, 0.04, 0.05, 1) else G.setColor(1, 1, 1, 1) end
    G.rectangle("fill", t.x, t.y, t.w, t.h, rad, rad)
    local f = Rd.font(t.h * 0.5)
    G.setFont(f)
    if sel then G.setColor(1, 1, 1, 1) elseif live then G.setColor(0.08, 0.08, 0.1, 1) else G.setColor(0.6, 0.6, 0.62, 1) end
    G.printf(T(item.word), t.x, t.y + (t.h - f:getHeight()) / 2, t.w, "center")
  end

  -- a round arrow button, d across at (x, y) top left: the face as the pad's, a dark triangle
  local function arrowButton(G, x, y, d, dir)
    G.setColor(0, 0, 0, 0.3)
    G.circle("fill", x + d / 2 + d * 0.03, y + d / 2 + d * 0.06, d / 2, 32)
    if Pad and Pad.face then Pad.face(G, x, y, d, d, d / 2, Pad.faceOpts(false, false, nil, false, 0))
    else G.setColor(1, 1, 1, 1); G.circle("fill", x + d / 2, y + d / 2, d / 2, 32) end
    local cx, cy, s = x + d / 2 + dir * d * 0.04, y + d / 2, d * 0.2
    G.setColor(0.1, 0.1, 0.12, 1)
    G.polygon("fill", cx + dir * s, cy, cx - dir * s * 0.7, cy - s * 1.05, cx - dir * s * 0.7, cy + s * 1.05)
  end

  function Rd.drawCatch(G, w, h)
    local c = r.cmd
    if not c then return end
    G.push("all")
    local L = Pad and Pad.LOOK
    if c.menu == "catchq" then
      -- (as the commands' stack: its sizes, its corner)
      local pw, ph, pitch = h * (L and L.W or 0.326), h * (L and L.H or 0.092), h * (L and L.PITCH or 0.108)
      local right, bottom = w - h * (L and L.EDGE or 0.012), h - h * (L and L.EDGE or 0.012)
      local t1 = rsetC(catchWhere.catch, right - pw, bottom - ph - pitch, pw, ph)
      local t2 = rsetC(catchWhere.leave, right - pw, bottom - ph, pw, ph)
      rsetC(catchWhere.panel, t1.x - ph * 0.5, t1.y, pw + ph * 0.5, bottom - t1.y)
      catchPill(G, t1, CATCH_ITEMS.catch, c.cursor == 1, #c.balls > 0)
      catchPill(G, t2, CATCH_ITEMS.leave, c.cursor == 2, true)
    else
      -- the ball box: a card textured as the pad's buttons - a dark bar with round arrows round the
      -- ball (its icon, name and how many), its words, Use
      local bl = c.balls[c.ball]
      local pw = min(w * 0.6, h * 0.74)
      local px, py, pb = w - pw - h * 0.014, h * 0.56, h - h * 0.014
      local rad = h * 0.03
      local pad = h * 0.016
      local hh = h * 0.085
      rsetC(catchWhere.panel, px, py, pw, pb - py)
      G.setColor(0, 0, 0, 0.3)
      G.rectangle("fill", px + h * 0.004, py + h * 0.007, pw, pb - py, rad, rad)
      if Pad and Pad.face then Pad.face(G, px, py, pw, pb - py, rad, Pad.faceOpts(false, false, CATCH_ITEMS.catch.rgb, false, 0.04))
      else G.setColor(1, 1, 1, 1); G.rectangle("fill", px, py, pw, pb - py, rad, rad) end
      -- the bar
      local bx, by, bw = px + pad, py + pad, pw - pad * 2
      if Pad and Pad.face then Pad.face(G, bx, by, bw, hh, hh / 2, Pad.faceOpts(true, false, nil, false, 0))
      else G.setColor(0.05, 0.05, 0.06, 1); G.rectangle("fill", bx, by, bw, hh, hh / 2, hh / 2) end
      local d = hh * 0.78
      local inset = (hh - d) / 2
      arrowButton(G, bx + inset, by + inset, d, -1)
      arrowButton(G, bx + bw - inset - d, by + inset, d, 1)
      rsetC(catchWhere.left, bx, by, d + inset * 2, hh)
      rsetC(catchWhere.right, bx + bw - d - inset * 2, by, d + inset * 2, hh)
      if bl then
        -- its icon, name (plural, as the box says), how many
        local fN = Rd.font(hh * 0.42)
        G.setFont(fN)
        local nm = bl.name or "?"
        if (bl.n or 1) > 1 and not nm:match("s$") then nm = T.c("plural", "%ss", nm) end
        local is = hh * 0.62
        local nw = fN:getWidth(nm)
        local gx = bx + (bw - nw - is - hh * 0.15) / 2
        Rd.itemIcon(G, bl.item, gx, by + (hh - is) / 2, is, BALL_RGB[bl.key])
        G.setColor(1, 1, 1, 1)
        G.print(nm, gx + is + hh * 0.15, by + (hh - fN:getHeight()) / 2)
        local fC = Rd.font(hh * 0.34)
        G.setFont(fC)
        G.setColor(0.82, 0.82, 0.86, 1)
        G.printf("\195\151" .. tostring(bl.n or 0), bx, by + (hh - fC:getHeight()) / 2, bw - d - inset * 2 - hh * 0.25, "right")
        -- the description
        local fD = Rd.font(h * 0.036)
        G.setFont(fD)
        G.setColor(0.12, 0.12, 0.14, 1)
        G.printf(bl.desc or "", px + h * 0.035, by + hh + h * 0.02, pw - h * 0.07, "left")
      end
      -- Use, as a command pill
      local uh = h * 0.07
      local uw = pw * 0.5
      local u = rsetC(catchWhere.use, px + (pw - uw) / 2 + uh * 0.3, pb - uh - pad * 1.2, uw, uh)
      -- (the box's one button: lit, no chevron)
      catchPill(G, u, CATCH_ITEMS.use, true, bl ~= nil, true)
    end
    G.pop()
  end

  -- a pointer on the choice (true when it took it)
  function Rd.catchPointer(ev)
    local c = r and r.cmd
    if not (c and r.phase == "catch") then return false end
    if r.say then
      if ev.phase == "released" then Rd.catchSayDone() end
      return true
    end
    local W = catchWhere
    local function hit(t) return t.w and ev.x >= t.x and ev.x <= t.x + t.w and ev.y >= t.y and ev.y <= t.y + t.h end
    if c.menu == "catchq" then
      if hit(W.catch) then
        c.cursor = 1
        if ev.phase == "released" then Rd.catchChoose("catch") end
        return true
      elseif hit(W.leave) then
        c.cursor = 2
        if ev.phase == "released" then Rd.catchChoose("leave") end
        return true
      end
      return false
    end
    if ev.phase == "released" then
      if hit(W.left) then Rd.catchBall(-1)
      elseif hit(W.right) then Rd.catchBall(1)
      elseif hit(W.use) then Rd.pickBall()
      elseif hit(W.back) then Rd.catchBack()
      elseif not hit(W.panel) then Rd.catchBack() end
    end
    return true
  end

  -- caught: the version's own fanfare (the engine's battle profile, as its catch plays it), then its
  -- caught song under the words and the card
  function Rd.caughtFanfare()
    if deps.gen4 and Audio and Audio.caught then return Audio.caught() end
    local intro, song = caughtSongs()
    if not (intro or song) then return end
    -- (kept ahead when the version plays it as a sound; else the engine's player)
    if intro then Rd.se(intro) end
    -- the caught song once the fanfare has played (as the engine's catch: battle/catch_seq.lua); the
    -- battle's music has already faded out (at the click), so nothing comes back under either
    local raid = r
    if song and Audio.waitSe and Audio.playSong then
      pcall(Audio.waitSe, intro, function() if r == raid then pcall(Audio.playSong, song) end end)
    end
  end

  -- the throw's marks (seconds from its start, the raid's clock; one table, filled again each call)
  local throwM = {}
  local function throwTimes()
    local T, m = Rd.THROW, throwM
    m.appear = 0
    m.toss = T.APPEAR
    m.cock = m.toss + T.TOSS
    m.lob = m.cock + T.COCK
    m.slow = m.lob + T.LOB * T.SLOW_S
    m.open = m.lob + T.LOB * T.OPEN_S
    m.suck = m.lob + T.LOB * T.SUCK_S
    m.close = m.lob + T.LOB
    m.slam = m.close
    m.land = m.slam + T.SLAM
    m.check = m.land + T.SETTLE
    m.done = m.check + T.CHECK * T.CHECKS
    m.shrink = m.done + T.FLARE
    m.small = m.shrink + T.SHRINK
    m.gotcha = m.small + 0.08
    return m
  end
  Rd.throwTimes = throwTimes

  -- the den's places for it (metres): H held near the eye, E off the boss's left at its chest (where
  -- the lob ends: the camera following from its right keeps the boss in view beside it), Gr on the ground in front of its pad; R the ball's radius, bh the boss's height, BM the
  -- boss's middle (one table each, filled again each call)
  local placeH, placeE, placeGr, placeBM = {}, {}, {}, {}
  local function throwPlaces()
    local P = Scene and Scene.PAD or { x = 0, z = -9.2, h = 0.2 }
    local bh = (Scene and Scene.MEMBER_H or 1.1) * Rd.sizeOf(r.key)
    local R = Rd.THROW.BALL_M / 2
    placeH.X, placeH.Y, placeH.Z = -1.7, 1.9, 2.4
    placeE.X, placeE.Y, placeE.Z = P.x - bh * 0.38, P.h + bh * 0.42, P.z + 3.0
    placeGr.X, placeGr.Y, placeGr.Z = P.x, R, P.z + 2.2
    placeBM.X, placeBM.Y, placeBM.Z = P.x, P.h + bh * 0.45, P.z
    return placeH, placeE, placeGr, R, bh, placeBM
  end

  local function smoothstep(e0, e1, x)
    local t = max(0, min(1, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)
  end

  -- the raid's clock while the ball flies (eased down to SLOW over the slow stretch, full speed again
  -- the moment it snaps shut)
  function Rd.throwScale(u)
    local T, M = Rd.THROW, throwTimes()
    if u < M.slow or u >= M.close then return 1 end
    return 1 - (1 - T.SLOW) * smoothstep(M.slow, M.slow + T.SLOW_IN, u)
  end

  -- the ball's front turned on the boss from (X, Y, Z), as the camera sees it: its spin (a little
  -- toward the eye, AIM_BIAS, so the opening reads), and the lean / phi that tip its mouth up at it
  local function aimAt(X, Y, Z, BM)
    local T = Rd.THROW
    if not (Scene and Scene.viewDir) then return pi - T.AIM_BIAS, 0, 0 end
    local vx, vy, vz = Scene.viewDir(BM.X - X, BM.Y - Y, BM.Z - Z)
    -- (0 .. 2 pi: the boss is ahead of it, so its angle stays near pi and never wraps; the bias always
    -- the same way round, so the ball keeps to one side)
    local s = math.atan2(vx, vz)
    if s < 0 then s = s + 2 * pi end
    s = s - T.AIM_BIAS
    local pitch = min(T.AIM_PITCH, max(0, math.atan2(vy, sqrt(vx * vx + vz * vz))))
    local cs = cos(s)
    return s, pitch * abs(cs), cs < 0 and pi / 2 or -pi / 2
  end

  local function easeOutBack(v)
    local c1 = 1.70158
    local c3 = c1 + 1
    return 1 + c3 * (v - 1) ^ 3 + c1 * (v - 1) ^ 2
  end

  -- where the ball is now and how it stands: X, Y, Z (its middle), radius (m), and its pose (one table,
  -- filled again each call)
  local ballPose = {}
  local GOTCHA_RGB = { 0.35, 1, 0.45 }
  function Rd.ballNow(u)
    local T, M = Rd.THROW, throwTimes()
    local H, E, Gr, R, _, BM = throwPlaces()
    local o = ballPose
    o.dyna, o.open, o.lean, o.phi, o.spin, o.button, o.bright, o.inner = 1, 0, 0, 0, 0, 0, 0, 0
    o.anchor, o.buttonRGB, o.alpha, o.now, o.rgb = nil, nil, nil, nil, nil
    local X, Y, Z, rad = H.X, H.Y, H.Z, R
    local CB = T.COCK_BACK
    if u < M.lob then
      local aim, al, ap = aimAt(X, Y, Z, BM)
      if u < M.toss then
        -- out: it pops into being, a flash on it
        local v = max(0, u / T.APPEAR)
        rad = R * (0.4 + 0.6 * easeOutBack(v))
        o.bright = 0.6 * (1 - v)
        o.spin = aim + T.TOSS_SPINS * 2 * pi
        o.lean, o.phi = 0.35, 0
      elseif u < M.cock then
        -- tossed up, tumbling, coming round to face the boss as it falls back into the hand
        local v = (u - M.toss) / T.TOSS
        local w = 1 - v
        Y = H.Y + T.TOSS_H * 16 * v * v * w * w
        o.spin = aim + T.TOSS_SPINS * 2 * pi * w * w
        local settle = smoothstep(0.45, 1, v)
        o.lean = 0.35 * w * w * (1 - settle) + al * settle
        o.phi = v * 9 * (1 - settle) + ap * settle
      else
        -- cocked back, its front held on the boss
        local e = smoothstep(0, 1, (u - M.cock) / T.COCK)
        X, Y, Z = H.X + CB[1] * e, H.Y + CB[2] * e, H.Z + CB[3] * e
        aim, al, ap = aimAt(X, Y, Z, BM)
        o.spin = aim + 0.25 * sin(pi * e)
        o.lean, o.phi = al, ap
      end
    elseif u < M.close then
      -- the lob: an arc from the hand to the boss's chest, high over the party (its top a third of the
      -- way along, level at its end), fast out of the hand and easing; its front on the boss all along
      local f = (u - M.lob) / T.LOB
      local s = 1 - (1 - f) ^ T.LOB_EASE
      local CX, CY, CZ = H.X + CB[1], H.Y + CB[2], H.Z + CB[3]
      local bump = 6.75 * s * (1 - s) * (1 - s)
      X, Y, Z = CX + (E.X - CX) * s, CY + (E.Y - CY) * s + T.LOB_ARC * bump, CZ + (E.Z - CZ) * s
      o.spin, o.lean, o.phi = aimAt(X, Y, Z, BM)
      -- open, the boss's light filling it
      o.open = smoothstep(M.open, M.open + T.OPEN, u)
      o.inner = smoothstep(M.open, M.suck, u)
    elseif u < M.land then
      -- snapped shut, a hop as its front comes round to the camera, then down onto the ground
      local v = (u - M.slam) / T.SLAM
      local sh = min(1, (u - M.slam) / T.CLOSE)
      o.open = 1 - sh * sh
      o.inner = 1 - sh
      o.bright = 2 * (1 - sh) * sh
      local aim, al, ap = aimAt(E.X, E.Y, E.Z, BM)
      local turn = smoothstep(0.08, 0.55, v)
      -- (the short way round to 0)
      while aim > pi do aim = aim - 2 * pi end
      while aim < -pi do aim = aim + 2 * pi end
      o.spin = aim * (1 - turn)
      o.lean, o.phi = al * (1 - turn), ap
      local m = smoothstep(0, 1, v)
      X, Z = E.X + (Gr.X - E.X) * m, E.Z + (Gr.Z - E.Z) * m
      local top = E.Y + T.SLAM_HOP
      if v < 0.3 then Y = E.Y + T.SLAM_HOP * sin(pi / 2 * v / 0.3)
      else Y = top - (top - Gr.Y) * ((v - 0.3) / 0.7) ^ 2.6 end
    else
      -- (on the ground: its foot stays put, the ball turns about it - an inverted cone)
      o.anchor = true
      X, Y, Z = Gr.X, Gr.Y, Gr.Z
      if u < M.check then
        -- settling: a jolt as it bites into the ground
        local v = (u - M.land) / T.SETTLE
        o.lean = 0.12 * sin(v * pi * 3) * (1 - v)
        o.phi = 0
      elseif u < M.done then
        -- the checks: a slow wobble round a cone, its button lit through each
        local c = (u - M.check) / T.CHECK
        local f = c - floor(c)
        local ease = sin(min(1, f * 1.2) * pi)
        o.lean = T.LEAN * ease
        o.phi = f * 2 * pi + floor(c) * 0.7
        o.button = sin(f * pi)
      end
      if r.throw and r.throw.caught and u >= M.done then
        o.button = 1
        if u < M.shrink then
          o.bright = (u - M.done) / T.FLARE * 0.7
        elseif u < M.small then
          local s = (u - M.shrink) / T.SHRINK
          local e = s * s * (3 - 2 * s)
          rad = R + (T.SMALL_M / 2 - R) * e
          Y = rad
          o.dyna = 1 - e
          o.bright = 0.7 * (1 - e)
          o.button = 1 - e
        else
          rad = T.SMALL_M / 2
          Y = rad
          o.dyna = 0
          -- caught: the real ball's button glowing green
          local g = (u - M.gotcha) / T.GOTCHA
          o.button = (g > 0 and g < 1) and sin(g * pi) or 0
          o.buttonRGB = GOTCHA_RGB
        end
      end
    end
    return X, Y, Z, rad, o
  end

  -- the camera following the ball through the lob: from the field shot onto a pose behind it and to
  -- its side, looking past it to the boss (one table, the scene copies it)
  local chasePose = { eye = { 0, 0, 0 }, look = { 0, 0, 0 }, fov = 50 }
  local function chaseShot(u, X, Y, Z, BM)
    local T, M = Rd.THROW, throwTimes()
    local C = T.CHASE
    local F = Scene.SHOTS.field
    local w = smoothstep(C.IN0, C.IN1, (u - M.lob) / T.LOB)
    local e, l = chasePose.eye, chasePose.look
    e[1] = F.eye[1] + (X + C.SIDE - F.eye[1]) * w
    e[2] = F.eye[2] + (Y + C.UP - F.eye[2]) * w
    e[3] = F.eye[3] + (Z + C.BACK - F.eye[3]) * w
    local lx, ly, lz = X + (BM.X - X) * C.LOOK_K, Y + (BM.Y - Y) * C.LOOK_K, Z + (BM.Z - Z) * C.LOOK_K
    l[1] = F.look[1] + (lx - F.look[1]) * w
    l[2] = F.look[2] + (ly - F.look[2]) * w
    l[3] = F.look[3] + (lz - F.look[3]) * w
    chasePose.fov = F.fov + (C.FOV - F.fov) * w
    Scene.shot(chasePose, 0)
  end

  -- the throw's timeline (update step): cues for the camera, effects and words; the outcome
  local function stepThrow()
    local TH, th = Rd.THROW, r.throw
    local u = r.t - th.t0
    local M = throwTimes()
    local _, _, Gr, R, bh, BM = throwPlaces()
    local function once(k, at)
      if th.cues[k] or u < at then return false end
      th.cues[k] = true
      return true
    end
    -- the boss: drawn in through the open ball, all in by the time it shuts
    local inBy = M.close - 0.05 * TH.LOB
    if u < M.suck then r.shrink = 1
    elseif u < inBy then
      -- (it holds against the pull, shuddering, then goes all at once)
      local v = (u - M.suck) / (inBy - M.suck)
      r.shrink = max(0, min(1, 1 - v ^ 2.4 - 0.05 * sin(v * pi * 7) * (1 - v)))
    else r.shrink = 0 end
    local b = Bosses[r.key]
    local name = b and b.name or T("It")
    local X, Y, Z = Rd.ballNow(u)
    if Sounds then
      local C = Sounds.CATCH
      if once("seThrow", M.lob) then Rd.se(C.throw) end
      if once("seOpen", M.open) then Rd.se(C.open) end
      if once("seSuck", M.suck) then Rd.se(C.suck) end
      if once("seClose", M.close) then Rd.se(C.close) end
      if once("seLand", M.land) then Rd.se(C.land) end
      for k = 1, TH.CHECKS do
        if once("seWob" .. k, M.check + (k - 1) * TH.CHECK) then Rd.se(C.wobble) end
      end
      if th.caught and once("seClick", M.done) then
        Rd.se(C.click)
        -- the battle's music fades out under the shrink, before the fanfare (else the fanfare holds
        -- it and it comes back after)
        if Audio and Audio.fadeOutBgm then pcall(Audio.fadeOutBgm, 4) end
        if Music then pcall(Music.stop) end
      end
      if not th.caught and once("seBurst", M.done) then Rd.se(C.burst) end
      if th.caught and once("seFanfare", M.gotcha) then Rd.caughtFanfare() end
    end
    if once("appear", 0) and Fx then
      -- out it comes: a burst of light where it pops into being
      Fx.emit("light", X, Y, Z + 0.3, 0, 0, 0, 0.35, R * 3, 1, 0.35, 0.75, 0.7)
    end
    -- the camera with the ball through the lob; at the snap, down to the ground in front of the pad
    if Scene and u >= M.lob and u < M.close then chaseShot(u, X, Y, Z, BM) end
    if once("snap", M.close) and Scene then Scene.shot("catch", TH.SLAM) end
    if once("open", M.open) and Fx then
      Fx.emit("light", X, Y, Z + 0.3, 0, 0, 0, 0.4, R * 3.5, 1, 0.45, 0.85, 0.6)
      if Scene then Scene.shake(0.06, 0.5) end
    end
    if once("closed", M.close + TH.CLOSE) and Fx then
      Fx.flash({ 1, 0.6, 0.2 }, 0.45, 0.3, r.t)
      if Scene then Scene.shake(0.1, 0.3) end
    end
    if once("land", M.land) then
      -- it lands: the ground thrown up round it
      if Fx then
        Fx.emit("light", Gr.X, 0.5, Gr.Z + R, 0, 0, 0, 0.35, R * 5, 1, 0.85, 0.5, 0.5)
        for k = 1, 3 do
          local p = Fx.emit("gring", Gr.X, 0.03, Gr.Z, 0, 0, 0, 0.7 + k * 0.15, R * (2.2 + k), 1, 0.8, 0.5, 0.6)
          if p then p.w = 0.6 end
        end
        for j = 1, 26 do
          local a = j / 26 * 2 * pi
          Fx.emit("dust", Gr.X + cos(a) * R, 0.2, Gr.Z + sin(a) * R * 0.7, cos(a) * 4, 0.6 + (j % 3) * 0.4,
            sin(a) * 3, 1.6, 0.5, 0.95, 0.78, 0.45, 0.6)
        end
        for j = 1, 18 do
          local a = j / 18 * 2 * pi + 0.3
          local p = Fx.emit("chunk", Gr.X + cos(a) * R * 0.9, 0.3, Gr.Z + sin(a) * R * 0.6, cos(a) * 3.5,
            3 + (j % 4), sin(a) * 2.5, 1.4, 0.12 + 0.06 * (j % 3), 0.5, 0.4, 0.3, 1)
          if p then p.floor = 0 end
        end
        Fx.decal("crack", Gr.X, 0, Gr.Z, R * 2.2, r.t, 30)
      end
      if Scene then
        Scene.shake(0.35, 0.6)
        if Scene.kick then Scene.kick(5, 0.4) end
      end
      -- the crater's rocks, round where it lies
      th.rocks = {}
      for j = 1, 9 do
        local a = (j / 9) * 2 * pi + 0.35 * sin(j * 2.3)
        local d = R * (1.05 + 0.25 * ((j * 7) % 3) / 2)
        th.rocks[j] = { X = Gr.X + cos(a) * d * 1.15, Z = Gr.Z + sin(a) * d * 0.75, size = 0.55 + 0.35 * ((j * 5) % 4) / 3,
          seed = j * 3.7 }
      end
    end
    -- the light drawn in from the boss while it goes in
    if Fx then
      th.acc = th.acc + max(0, r.t - (th.lastT or r.t)) * 40
      th.lastT = r.t
      while th.acc >= 1 do
        th.acc = th.acc - 1
        if u >= M.suck and u < M.close then
          -- sparks of light from the boss into the ball
          local bx = BM.X + (math.random() - 0.5) * bh * 0.8 * r.shrink
          local by = BM.Y + (math.random() - 0.5) * bh * 0.9 * r.shrink
          local p = Fx.emit("inspark", bx, by, BM.Z + 0.8, 0, 0, 0, 1.2, 0.06, 1, 0.45, 0.75, 1)
          if p then p.home = { X = X, Y = Y, Z = Z + 0.2 } end
        end
      end
    end
    -- each wobble a step nearer
    for k = 1, TH.CHECKS do
      if once(PUSH[k] or "push", M.check + (k - 1) * TH.CHECK) and Scene then
        Scene.shot({ eye = { Gr.X, 1.5 - 0.12 * k, Gr.Z + 4.75 - 0.6 * k }, look = { Gr.X, 1.45 - 0.1 * k, Gr.Z }, fov = 56 - 2 * k }, TH.CHECK * 0.55)
      end
    end
    if th.caught then
      if once("flare", M.shrink) and Fx then
        Fx.flash({ 1, 1, 1 }, 0.75, 0.4, r.t)
        Fx.emit("light", Gr.X, Gr.Y, Gr.Z + R, 0, 0, 0, 0.5, R * 6, 1, 0.5, 0.85, 0.7)
      end
      if once("small", M.small) and Scene then
        Scene.shot({ eye = { Gr.X + 0.5, 0.9, Gr.Z + 3.8 }, look = { Gr.X, 0.25, Gr.Z }, fov = 42 }, 0.9)
      end
      if once("gotcha", M.gotcha) and Fx then
        for j = 1, 10 do
          local p = Fx.emit("twinkle", Gr.X + (j - 5.5) * 0.04, 0.4, Gr.Z + 0.25, (j - 5.5) * 0.08, 0.6 + (j % 3) * 0.2, 0,
            1.4, 0.04, 1, 0.95, 0.4, 1)
          if p then p.grow = 0 end
        end
      end
      if once("say", M.gotcha + 0.1) then Rd.say(T("Gotcha! %s was caught!", name)) end
    elseif once("burst", M.done) then
      Rd.say(T("Oh no! %s broke free!", name))
      th.burstAt = r.t
      if Fx then
        Fx.barrierBreak({ X = Gr.X, Y = Gr.Y, Z = Gr.Z, h = R * 2, foot = 0 }, r.t)
        Fx.flash({ 1, 0.5, 0.8 }, 0.28, 0.3, r.t)
      end
      if Scene then
        Scene.shot("field", 0.6)
        Scene.shake(0.25, 0.5)
      end
    end
    -- broken free: out of the ball at full size, then fading away
    if th.burstAt then
      local v = r.t - th.burstAt
      r.shrink = min(1, v / 0.4)
      r.bossFade = v < 1.6 and 1 or max(0, 1 - (v - 1.6) / 0.6)
    end
    local endAt = th.caught and (M.gotcha + 0.1) or M.done
    th.said.out = u >= endAt
    local holdUntil = endAt + (Rd.chars(r.say) / Rd.MSG.CPS) + (th.caught and 0.7 or 3.4)
    if th.caught and th.info and th.info.toPC and u >= holdUntil and not th.said.pc then
      th.said.pc = true
      th.pcAt = u
      Rd.say(T("%s was sent to the PC.", name))
    end
    if not th.caught and u >= M.done + 2.0 and not th.said.gone then
      th.said.gone = true
      Rd.say(T("%s disappeared...", name))
      if Sounds then Rd.se(Sounds.CATCH.gone) end
    end
    local doneAt = holdUntil + (th.pcAt and 1.6 or 0)
    if u >= doneAt then Rd.startRewards() end
  end
  Rd.stepThrow = stepThrow

  -- the rewards, given (src/rewards.lua), then shown on a card until A or a tap
  function Rd.startRewards()
    Rd.go("rewards")
    r.say = nil
    r.shrink = r.throw and r.throw.caught and 0 or r.shrink
    local ok, out = true, r.given
    if not out then
      ok, out = pcall(Rewards.give, r, r.rng)
      if ok then note("won", r) end
    end
    if not ok then mod.log:warn("raid rewards failed: %s", tostring(out)); out = { items = {}, team = {} } end
    if r.throw and r.throw.caught then note("caught", r.shiny == true) end
    r.given, r.cardPrep = nil, nil
    r.rewards = out
    r.rewardsT = r.t
    return true
  end

  -- Next on the card: the end card (the den once more, the circle closing), then what follows
  function Rd.endRewards()
    if not (r and r.phase == "rewards") or r.t - (r.rewardsT or 0) < 0.5 then return false end
    Rd.go("outro")
    r.outroT = r.t
    r.say = nil
    r.bossGone = true
    if Scene and r.throw and r.throw.caught then
      -- (on the ball where it lies, easing in)
      local _, _, Gr = throwPlaces()
      Scene.shot({ eye = { Gr.X + 0.5, 1.0, Gr.Z + 4.6 }, look = { Gr.X, 0.5, Gr.Z }, fov = 42 }, 0)
      Scene.shot({ eye = { Gr.X + 0.5, 0.9, Gr.Z + 3.9 }, look = { Gr.X, 0.4, Gr.Z }, fov = 42 }, 1.3)
    elseif Scene then Scene.shot("wide", 0) end
    return true
  end

  -- ------- after the raid: in party order, each of the four that levelled - its evolution (the
  -- engine's scene, the raid standing aside), then its new moves (the engine's LearnMove: its words
  -- in the band, Yes / No on the pad, which to forget in the game's summary), one by one

  local function partyIndex(mon)
    local s = Runtime and Runtime.getSession and Runtime.getSession()
    for i, p in ipairs(s and s.party or {}) do if p == mon then return i end end
    return 99
  end

  -- the words in the band, then (A / a tap once typed) cb; or Yes / No on the pad
  function Rd.ask(t)
    r.ask = t
    Rd.say(t.text or "")
    if t.kind == "yesno" then
      r.cmd = { menu = "yesno", cursor = 1, chosen = {}, moveList = {
        { name = T("Yes"), chip = "", right = "", rgb = { 0.2, 0.75, 0.35 }, live = true, yes = true },
        { name = T("No"), chip = "", right = "", rgb = { 0.85, 0.3, 0.3 }, live = true, yes = false },
      } }
    end
  end
  function Rd.answer(yes)
    local t = r and r.ask
    if not t then return false end
    if t.kind == "msg" and r.say and (r.t - (r.sayT or 0)) * Rd.MSG.CPS < Rd.chars(r.say) then return false end
    r.ask, r.say = nil, nil
    if t.cb then t.cb(yes) end
    return true
  end

  function Rd.startAfter()
    Rd.go("after")
    r.say = nil
    local q = {}
    for _, m in ipairs(r.members) do
      if m.orig and (m.levelTo or 0) > (m.levelFrom or 0) then q[#q + 1] = m end
    end
    table.sort(q, function(a, b) return partyIndex(a.orig) < partyIndex(b.orig) end)
    r.afterQ = q
    Rd.afterStep(1)
    return true
  end

  function Rd.afterStep(i)
    if not r then return end
    local m = r.afterQ and r.afterQ[i]
    if not m then return Rd.close() end
    local s = Runtime and Runtime.getSession and Runtime.getSession()
    local Evolution = engine("src.core.game3.evolution")
    local target = Evolution and Evolution.levelTarget and select(2, pcall(Evolution.levelTarget, m.orig, s)) or nil
    local Scene3 = engine("src.ui.game3.evolution_scene")
    if tonumber(target) and Scene3 and Scene3.start then
      r.aside = true
      local raid = r
      local ok = pcall(Scene3.start, m.orig, target, { session = s, bag = s and s.bag, canStop = true,
        savedSong = Audio and Audio._mapSong,
        onDone = function(result)
          raid.aside, raid.skipInput = false, true
          -- (evolved, the scene taught the new form its moves at this level)
          if r == raid then Rd.afterMoves(i, result == "evolved") end
        end })
      if ok then return end
      r.aside = false
    end
    Rd.afterMoves(i, false)
  end

  function Rd.afterMoves(i, evolved)
    local m = r.afterQ[i]
    local levels = {}
    for lv = (m.levelFrom or 0) + 1, (m.levelTo or 0) - (evolved and 1 or 0) do levels[#levels + 1] = lv end
    local LearnMove = engine("src.core.game3.battle.learn_move")
    if #levels == 0 or not (LearnMove and LearnMove.beginQueue) then return Rd.afterStep(i + 1) end
    local name = m.b and m.b.name or "?"
    local raid = r
    local function nextOne() if r == raid then Rd.afterStep(i + 1) end end
    local ok = pcall(LearnMove.beginQueue, m.orig, levels, {
      displayName = name,
      pushMsg = function(text, cb) Rd.ask({ kind = "msg", text = text, cb = cb }) end,
      askYesNo = function(a, b)
        local cb = (type(a) == "function") and a or b
        local prompt = (type(a) == "string") and a or (r and r.say) or ""
        Rd.ask({ kind = "yesno", text = prompt, cb = function(yes) if cb then cb(yes == true) end end })
      end,
      askForget = function(a, b, c)
        local cb = (type(b) == "function") and b or c
        local SummaryMenu = engine("src.ui.game3.summary_menu")
        if not (SummaryMenu and SummaryMenu.openMenu) then if cb then cb(nil) end return end
        raid.aside = true
        SummaryMenu.openMenu({ m.orig }, 1, { mode = "select_move", moveToLearn = LearnMove._moveId,
          onSelectMove = function(slot)
            raid.aside, raid.skipInput = false, true
            if cb then cb(slot) end
          end })
      end,
      onDone = nextOne,
    })
    if not ok then nextOne() end
  end

  function Rd.playEvents(skip)
    if not (r and r.phase == "battle" and r.events) then return end
    -- (a hurried press waits for a move's look to have begun: its sound, blow and drain then play)
    if skip and r.anim and not r.anim.started then return end
    if not skip and r.t - r.evT < r.evDur then return end
    r.evI = r.evI + 1
    local e = r.events[r.evI]
    if e then
      if r.log then Lg.add(r.log, e, r.events.starts, r.events.endsAt, r.evI) end
      return startEvent(e)
    end
    r.events = nil
    if r.sim and r.sim.over then return finish() end
    for _, m in ipairs(r.members) do if m.b then m.b.dispTarget = m.b.mon.hp end end
    if r.boss then r.boss.dispTarget = r.boss.mon.hp end
    Rd.startCommand()
  end

  -- back: from the moves to the commands, else to the member before, its pick undone
  function Rd.back()
    if not (r and r.phase == "command" and r.cmd.actor) then return false end
    local c = r.cmd
    local M = Rd.MENUS[c.menu]
    local to = M and M.back
    -- (the target screen: back to the moves or the pouch it was opened from)
    if to == "from" then
      to = (c.from == "moves" or c.from == "items") and c.from or (c.moveSlot and "moves" or "items")
    end
    if to == "moves" then
      local slot = c.moveSlot
      c.moveSlot, c.allPick = nil, nil
      Rd.setMenu("moves", slot or 1)
      Rd.moveList()
      return true
    elseif to == "items" then
      c.item = nil
      Rd.setMenu("items", 1)
      Rd.moveList()
      return true
    elseif to == "main" then
      c.dmax = nil
      return Rd.setMenu("main", 1)
    elseif to == "member" then
      -- (the member before: its pick undone)
      for i = c.actor - 1, 1, -1 do
        if canAct(i) then
          c.chosen[i] = nil
          c.actor = i
          Rd.setMenu("main", 1)
          toMember(i)
          return true
        end
      end
    end
    return false
  end

  -- ------- input

  local function uiKey()
    if not r then return "" end
    local c = r.cmd or {}
    return table.concat({ r.phase or "", tostring(c.menu), tostring(c.cursor), tostring(c.ball), tostring(c.actor),
      tostring(r.rw and r.rw.cursor), tostring(r.cursor), tostring(r.ask), tostring(c.dmax),
      tostring(r.log and r.log.open) }, "|")
  end
  local function uiTick(before)
    if Sounds and r and uiKey() ~= before then Rd.se(Sounds.UI.move) end
  end
  local inputInner
  function Rd.input(input)
    local before = uiKey()
    local res = inputInner(input)
    uiTick(before)
    return res
  end
  -- what holds presses back: for any source, the game's own screen over the raid (its summary, an
  -- evolution, the PC: r.summary / r.aside); for the buttons also the press that closed one
  -- (r.skipInput, taken by the buttons' next frame - only they clear it, so only they wait on it)
  function Rd.blocked(source)
    if not r then return true end
    if r.summary or r.aside then return true end
    if source == "input" and r.skipInput then
      r.skipInput = nil
      return true
    end
    return false
  end

  -- a press: the D-pad's direction, if any
  local function dirOf(input)
    return (input:wasPressed("up") and "up") or (input:wasPressed("down") and "down")
      or (input:wasPressed("left") and "left") or (input:wasPressed("right") and "right") or nil
  end
  -- the words in the band typed out (A / a tap goes on only then)
  local function sayTyped() return r.say and (r.t - (r.sayT or 0)) * Rd.MSG.CPS >= Rd.chars(r.say) end

  -- ------- the buttons, by phase (data/raid_phases.lua `input`)
  local INPUT = {}
  function INPUT.den(input)
    -- (the press that opened the den is still down on its first frames: not a choice)
    if r.t < Rd.DEN_ARM_S or not Den or r.starting then return end
    Den.input(r, input)
  end
  function INPUT.command(input)
    if not Pad then return end
    local moves = r.cmd.menu ~= "main"
    local n = moves and max(1, #(r.cmd.moveList or {})) or #Pad.ITEMS
    -- (on the second screen the D-pad moves by where the buttons are: Pad.secondMove)
    -- (and so on an upright screen's pad, laid out the same)
    local second = deps.padOnSecond()
    local spatial = (second or r.tall) and Pad.secondMove
    local dir = dirOf(input)
    -- (whom: the four across, or two by two on the second screen, the boss above them)
    -- (the D-pad on the second screen shows the cursor there from then on)
    if dir and second then r.padHi = true end
    if dir and r.cmd.menu == "target" and Pad.targetMove then
      r.cmd.cursor = Pad.targetMove(r.cmd.moveList, r.cmd.cursor, dir, spatial and true or false)
    elseif dir and spatial then r.cmd.cursor = Pad.secondMove(r.cmd.menu, r.cmd.cursor, n, dir)
    elseif dir == "up" then r.cmd.cursor = (r.cmd.cursor - 2) % n + 1
    elseif dir == "down" then r.cmd.cursor = r.cmd.cursor % n + 1
    -- (SELECT or R on the move list: DYNAMAX)
    elseif moves and (input:wasPressed("select") or input:wasPressed("r")) then Rd.choose("dynamax")
    elseif input:wasPressed("a") then Rd.choose(moves and ("move" .. r.cmd.cursor) or Pad.ITEMS[r.cmd.cursor].id)
    elseif input:wasPressed("b") then Rd.back() end
  end
  function INPUT.catch(input)
    if r.say then
      if input:wasPressed("a") or input:wasPressed("b") then Rd.catchSayDone() end
      return
    end
    if deps.padOnSecond() and dirOf(input) then r.padHi = true end
    if r.cmd.menu == "catchq" then
      if input:wasPressed("up") or input:wasPressed("down") then r.cmd.cursor = 3 - r.cmd.cursor
      elseif input:wasPressed("a") then Rd.catchChoose(r.cmd.cursor == 1 and "catch" or "leave")
      elseif input:wasPressed("b") then r.cmd.cursor = 2 end
    else
      if input:wasPressed("left") then Rd.catchBall(-1)
      elseif input:wasPressed("right") then Rd.catchBall(1)
      elseif input:wasPressed("a") then Rd.pickBall()
      elseif input:wasPressed("b") then Rd.catchBack() end
    end
  end
  function INPUT.rewards(input)
    local onNext = r.rw and r.rewards and r.rw.cursor > #(r.rewards.items or {})
    if input:wasPressed("up") then Rd.cardMove(-1)
    elseif input:wasPressed("down") then Rd.cardMove(1)
    elseif input:wasPressed("a") then
      if onNext or not r.rw then Rd.endRewards() else Rd.cardMove(1) end
    elseif input:wasPressed("b") then Rd.cardMove(99) end
  end
  -- a question in the band (Leave the den?, the after-raid steps' words and Yes / No)
  function INPUT.ask(input)
    if not r.ask then return end
    if r.ask.kind == "yesno" then
      -- (Yes / No side by side on the second screen and an upright one: left / right there)
      local across = (deps.padOnSecond() or r.tall) and (input:wasPressed("left") or input:wasPressed("right"))
      if deps.padOnSecond() and (across or input:wasPressed("up") or input:wasPressed("down")) then r.padHi = true end
      if input:wasPressed("up") or input:wasPressed("down") or across then r.cmd.cursor = 3 - r.cmd.cursor
      elseif input:wasPressed("a") then Rd.answer(r.cmd.cursor == 1)
      elseif input:wasPressed("b") then Rd.answer(false) end
    elseif input:wasPressed("a") or input:wasPressed("b") then
      Rd.answer()
    end
  end
  INPUT.leaveq, INPUT.after = INPUT.ask, INPUT.ask
  -- the warp ride: the D-pad (or the stick) steers while held
  function INPUT.ride(input)
    local function down(k) return input.isDown and input:isDown(k) or false end
    r.steerX = (down("right") and 1 or 0) - (down("left") and 1 or 0)
    r.steerY = (down("up") and 1 or 0) - (down("down") and 1 or 0)
  end
  function INPUT.battle(input)
    -- A hurries the words: once typed, on to the next
    if input:wasPressed("a") and sayTyped() then Rd.playEvents(true) end
  end
  Rd.INPUT = INPUT

  local inputInner
  function Rd.input(input)
    local before = uiKey()
    local res = inputInner(input)
    uiTick(before)
    return res
  end
  function inputInner(input)
    if Rd.blocked("input") then return end
    -- the battle log: START opens it; open, every button is its own
    if r.log and r.log.open then return Lg.input(r.log, input) end
    if Rd.logShown() and input:wasPressed("start") and Lg.toggle(r.log, true) then return end
    local h = INPUT[r.phase]
    if h then h(input) end
  end

  local function inRect(x, y, t) return t and t.w and x >= t.x and x <= t.x + t.w and y >= t.y and y <= t.y + t.h end
  -- a pointer event moved into a UI piece's own space (dy down: a portrait screen's, Rd.uiBox)
  local function evAt(ev, dy)
    if not dy or dy == 0 then return ev end
    return { x = ev.x, y = ev.y - dy, phase = ev.phase, id = ev.id, source = ev.source }
  end

  -- ------- taps and clicks on the main screen, by phase (data/raid_phases.lua `pointer`); each gets
  -- the event in its UI's own space and returns true when the raid took it
  local POINTER = {}
  function POINTER.den(ev)
    if r.t >= Rd.DEN_ARM_S and Den and not r.starting then Den.pointer(r, ev) end
    return true
  end
  function POINTER.rewards(ev)
    local W = Rd.cardWhere
    if inRect(ev.x, ev.y, W.next) then
      Rd.cardMove(99)
      if ev.phase == "released" then Rd.endRewards() end
    else
      for _, row in ipairs(W.rows) do
        if inRect(ev.x, ev.y, row) and r.rw then r.rw.cursor = row.i end
      end
    end
    return true
  end
  -- the warp ride: a finger held steers toward it from the rider (RIDE_TOUCH of the screen's
  -- height away is a full turn)
  Rd.RIDE_TOUCH = 0.22
  function POINTER.ride(ev)
    if ev.phase == "released" or ev.phase == "cancelled" then r.touchSteer = nil; return true end
    local rx, ry = 0, 0
    if Rd.Ride and Rd.Ride.riderAt then rx, ry = Rd.Ride.riderAt() end
    local h = love.graphics.getHeight() * Rd.RIDE_TOUCH
    local ts = r.touchSteer or {}
    ts.x = max(-1, min(1, (ev.x - rx) / h))
    ts.y = max(-1, min(1, (ry - ev.y) / h))
    r.touchSteer = ts
    return true
  end
  -- (taken and let be: nothing to press while the raid ends)
  function POINTER.outro() return true end
  POINTER.blown = POINTER.outro
  function POINTER.ask(ev)
    if r.ask and r.ask.kind == "yesno" and Pad then
      local hit = Pad.hit(ev.x, ev.y, "yesno")
      local slot = hit and tonumber(hit:match("^move(%d)$") or "")
      if slot then r.cmd.cursor = slot end
      if ev.phase == "released" then
        if slot then Rd.answer(slot == 1) elseif hit == "back" then Rd.answer(false) end
      end
    elseif ev.phase == "released" then
      Rd.answer()
    end
    return true
  end
  POINTER.leaveq, POINTER.after = POINTER.ask, POINTER.ask
  function POINTER.catch(ev)
    -- (the pad on the second screen: the main screen's taps only put the catch's words away)
    if deps.padOnSecond() and not r.say then return false end
    return Rd.catchPointer(ev)
  end
  -- a tap hurries the words as A does: once typed, on to the next
  function POINTER.battle(ev)
    if ev.phase == "released" and sayTyped() then Rd.playEvents(true) end
    return true
  end
  function POINTER.command(ev)
    if not Pad or deps.padOnSecond() or r.say then return false end
    local hit = Pad.hit(ev.x, ev.y, r.cmd.menu)
    if hit and hit ~= "panel" then
      -- a press moves the selection onto the pill; letting go picks it
      local slot = hit:match("^move(%d)$")
      if slot then r.cmd.cursor = tonumber(slot) end
      if r.cmd.menu == "main" then
        for i, item in ipairs(Pad.ITEMS) do
          if item.id == hit then r.cmd.cursor = i end
        end
      end
      if ev.phase == "released" then Rd.choose(hit) end
    end
    return hit ~= nil
  end
  Rd.POINTER = POINTER

  -- a pointer on the window (input.pointer): true when the den screen or the pad took it
  local pointerInner
  function Rd.pointer(ev)
    local before = uiKey()
    local res = pointerInner(ev)
    uiTick(before)
    return res
  end
  function pointerInner(ev)
    if not r then return false end
    -- (a screen of the game's over the raid has the taps)
    if Rd.blocked("pointer") then return false end
    -- (the battle log's button and drawer: in the window's own space, over everything)
    if r.log and Lg.pointer(r.log, ev, Rd.logShown()) then return true end
    local h = POINTER[r.phase]
    if not h then return false end
    -- (on a portrait screen the UI's pieces are shifted down: the event moved back into their
    -- space - the den screen's and the card's box in the middle, the rest at the foot)
    local card = r.phase == "den" or r.phase == "rewards"
    return h(evAt(ev, card and r.uiCard or r.uiBand)) and true or false
  end

  -- ------- presses on the second screen's pad (src/screen2.lua), by phase (data/raid_phases.lua
  -- `second`): down puts the selection on a button, up picks it; "panel" is a press off the buttons
  local SECOND = {}
  function SECOND.command(id, released, slot)
    if r.say or not r.cmd then return end
    if slot then r.cmd.cursor = slot end
    if r.cmd.menu == "main" then
      for i, item in ipairs(Pad.ITEMS) do if item.id == id then r.cmd.cursor = i end end
    end
    if released and id ~= "panel" then Rd.choose(id) end
  end
  function SECOND.ask(id, released, slot)
    if not r.ask then return end
    if r.ask.kind == "yesno" then
      if slot then r.cmd.cursor = slot end
      if released then
        if slot then Rd.answer(slot == 1) elseif id == "back" then Rd.answer(false) end
      end
    elseif released then
      -- (words to read: a press anywhere goes on)
      Rd.answer()
    end
  end
  SECOND.leaveq, SECOND.after = SECOND.ask, SECOND.ask
  function SECOND.catch(id, released)
    if r.say then
      if released then Rd.catchSayDone() end
      return
    end
    if not r.cmd then return end
    -- the catch on the second screen: Catch / Don't Catch, then the ball box
    if r.cmd.menu == "catchq" then
      if id == "catch" then r.cmd.cursor = 1 elseif id == "leave" then r.cmd.cursor = 2 end
      if released and (id == "catch" or id == "leave") then Rd.catchChoose(id) end
    elseif released then
      if id == "left" then Rd.catchBall(-1)
      elseif id == "right" then Rd.catchBall(1)
      elseif id == "use" then Rd.pickBall()
      elseif id:match("^ball%d+$") and r.cmd.balls[tonumber(id:sub(5))] then
        r.cmd.ball = tonumber(id:sub(5))
        Rd.pickBall()
      elseif id == "back" then Rd.catchBack() end
    end
  end
  -- a press hurries the words as A does
  function SECOND.battle(_, released)
    if released and sayTyped() then Rd.playEvents(true) end
  end
  -- a press goes on from the rewards card as A on Next does
  function SECOND.rewards(_, released)
    if released then Rd.endRewards() end
  end
  Rd.SECOND = SECOND

  -- the handlers against data/raid_phases.lua: a phase handled here and not marked there (or the
  -- other way) is logged at load
  for name, row in pairs(Rd.PHASES) do
    for _, k in ipairs({ "input", "pointer", "second" }) do
      local have = ({ input = INPUT, pointer = POINTER, second = SECOND })[k][name] ~= nil
      if have ~= (row[k] == true) then
        mod.log:warn("raid phase %s: %s is %s in data/raid_phases.lua but %s in src/raid.lua", name, k,
          tostring(row[k] == true), have and "handled" or "not handled")
      end
    end
  end

  -- the battle log's button is up: a phase that has it, and something to read
  function Rd.logShown()
    return r ~= nil and r.log ~= nil and #r.log.rows > 0 and phaseRow().log == true
  end
  -- the mouse wheel: true when the open log took it
  function Rd.wheel(dy)
    return r ~= nil and r.log ~= nil and not Rd.blocked("wheel") and Lg.wheel(r.log, dy)
  end

  function Rd.secondPress(id, released)
    if not (r and id) or Rd.blocked("second") then return end
    -- (the battle log open on the main screen: a press here puts it away)
    if r.log and r.log.open then
      if released then Lg.toggle(r.log, false) end
      return
    end
    local h = SECOND[r.phase]
    if not h then return end
    local before = uiKey()
    h(id, released, tonumber(id:match("^move(%d)$") or ""))
    uiTick(before)
  end

  -- ------- drawing (window pixels)

  local fonts = {}
  local function font(px)
    px = max(6, floor(px + 0.5))
    local f = fonts[px]
    if not f then
      local ok, made = pcall(love.graphics.newFont, px)
      f = ok and made or love.graphics.getFont()
      if ok and deps.cjk then deps.cjk(made, px) end
      fonts[px] = f
    end
    return f
  end
  Rd.font = font

  -- n stars drawn as shapes (the default font has no star glyph), right-aligned at x, centred on y
  local starPts = {}
  local function drawStars(G, n, x, y, size)
    for k = 1, n do
      local cx = x - (k - 0.5) * size * 1.1
      for i = 0, 9 do
        local a = -math.pi / 2 + i * math.pi / 5
        local rr = (i % 2 == 0) and size * 0.5 or size * 0.21
        starPts[i * 2 + 1], starPts[i * 2 + 2] = cx + rr * math.cos(a), y + rr * math.sin(a)
      end
      -- (a concave shape: drawn as ten triangles from its middle, not one polygon)
      for i = 0, 9 do
        local j = (i + 1) % 10
        G.polygon("fill", cx, y, starPts[i * 2 + 1], starPts[i * 2 + 2], starPts[j * 2 + 1], starPts[j * 2 + 2])
      end
    end
  end
  Rd.drawStars = drawStars

  local bossPic, memberPicsShown = {}, {}

  -- words counted in characters (UTF-8: continuation bytes not counted), the last one's count
  -- kept, as the band asks every frame
  local charsOf, charsN = nil, 0
  function Rd.chars(s)
    if not s then return 0 end
    if s ~= charsOf then
      local n = 0
      for k = 1, #s do
        local b = s:byte(k)
        if b < 128 or b >= 192 then n = n + 1 end
      end
      charsOf, charsN = s, n
    end
    return charsN
  end
  -- the byte where the first n characters of s end
  function Rd.charsEnd(s, n)
    if n <= 0 then return 0 end
    local seen = 0
    for k = 1, #s do
      local b = s:byte(k)
      if b < 128 or b >= 192 then
        seen = seen + 1
        if seen > n then return k - 1 end
      end
    end
    return #s
  end

  -- the message band (Sword / Shield's): dark gray across the whole width near the foot, the words
  -- white, typed out at CPS characters a second. Sizes in the screen's height (`h`), the margin in its
  -- width, measured off a 1784 x 998 capture: the band 172 tall with 23 under it, the words' left
  -- edge 160 in, about 48 px type in the band's upper part
  Rd.MSG = { BAND_H = 0.172, GAP = 0.023, TEXT = 0.048, LEFT = 0.09, TOP = 0.16, CPS = 40,
    RGBA = { 0.2, 0.2, 0.2, 0.93 } }

  -- the HUD over the den: the boss's name, stars and HP bar at the top (fading in with r.hud) and
  -- the message band
  -- the boss's block (Sword / Shield's, sizes in the window's height off a 1782 x 998 capture): the
  -- name large and white with a pink glow, its status in a tag beside it, the HP bar under it on a
  -- dark track. It shows while the words are about the boss (r.bossShow, eased into r.bossA).
  Rd.BOSS_HUD = { NAME = 0.058, NAME_Y = 0.028, BAR_Y = 0.116, BAR_W = 0.513, BAR_H = 0.008 }
  local STATUS_TAG = {
    BRN = { T.mark("BURNED"), { 0.95, 0.45, 0.15 } }, PAR = { T.mark("PARALYZED"), { 0.85, 0.7, 0.1 } },
    PSN = { T.mark("POISONED"), { 0.6, 0.3, 0.75 } }, TOX = { T.mark("POISONED"), { 0.6, 0.3, 0.75 } },
    SLP = { T.mark("ASLEEP"), { 0.55, 0.55, 0.6 } }, FRZ = { T.mark("FROZEN"), { 0.35, 0.75, 0.9 } },
  }
  local glowOff = { { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 }, { -1.5, -1.5 }, { 1.5, -1.5 }, { -1.5, 1.5 }, { 1.5, 1.5 } }
  -- part: "top" (the boss's name and bar) or "say" (the words' band at the foot); nil both
  local function drawHud(G, w, h, part)
    local b = Bosses[r.key]
    if not b then return end
    local a = (r.hud or 0) * (r.bossA or 1)
    if part == "say" then a = 0 end
    -- (no boss block once it is in the ball or gone, nor over the rewards and what follows)
    if not phaseRow().hud then a = 0 end
    if a > 0.01 and Rd.Look then
      Rd.Look.boss(G, w, h, r, a)
    elseif a > 0.01 then
      local B = Rd.BOSS_HUD
      local f = font(h * B.NAME)
      G.setFont(f)
      local name = b.name
      local nw = f:getWidth(name)
      local nx, ny = (w - nw) / 2, h * B.NAME_Y
      local k = h / 998
      G.setColor(1, 0.15, 0.45, 0.28 * a)
      for _, d in ipairs(glowOff) do G.print(name, nx + d[1] * 2 * k, ny + d[2] * 2 * k) end
      G.setColor(1, 1, 1, a)
      G.print(name, nx, ny)
      G.print(name, nx + max(1, k), ny)
      -- its status in a tag after the name
      local st = r.boss and r.boss.status and STATUS_TAG[r.boss.status]
      if st then
        local tf = font(h * 0.02)
        local word = T(st[1])
        local tw, th = tf:getWidth(word) + h * 0.03, h * 0.026
        local tx, ty = nx + nw + h * 0.008, ny + f:getHeight() * 0.62 - th / 2
        local c = st[2]
        G.setColor(c[1], c[2], c[3], a)
        G.rectangle("fill", tx, ty, tw, th, th * 0.3, th * 0.3)
        -- its sign, drawn: a flame, a bolt, a drop, a "z", a flake
        G.setColor(1, 1, 1, a)
        local sx, sy, ss = tx + h * 0.012, ty + th / 2, th * 0.32
        local code = r.boss.status
        if code == "BRN" then
          G.polygon("fill", sx, sy - ss, sx + ss * 0.7, sy + ss * 0.2, sx + ss * 0.45, sy + ss * 0.85,
            sx - ss * 0.45, sy + ss * 0.85, sx - ss * 0.7, sy + ss * 0.2)
        elseif code == "PAR" then
          G.polygon("fill", sx + ss * 0.2, sy - ss, sx - ss * 0.6, sy + ss * 0.15, sx, sy + ss * 0.15,
            sx - ss * 0.2, sy + ss, sx + ss * 0.6, sy - ss * 0.15, sx, sy - ss * 0.15)
        elseif code == "PSN" or code == "TOX" then
          G.circle("fill", sx, sy + ss * 0.25, ss * 0.6, 12)
          G.polygon("fill", sx, sy - ss, sx + ss * 0.52, sy + ss * 0.05, sx - ss * 0.52, sy + ss * 0.05)
        elseif code == "SLP" then
          G.setLineWidth(max(1, ss * 0.3))
          G.line(sx - ss * 0.6, sy - ss * 0.7, sx + ss * 0.6, sy - ss * 0.7, sx - ss * 0.6, sy + ss * 0.7, sx + ss * 0.6, sy + ss * 0.7)
          G.setLineWidth(1)
        else
          G.setLineWidth(max(1, ss * 0.25))
          for q = 0, 2 do
            local ang = q * math.pi / 3
            G.line(sx - math.cos(ang) * ss, sy - math.sin(ang) * ss, sx + math.cos(ang) * ss, sy + math.sin(ang) * ss)
          end
          G.setLineWidth(1)
        end
        G.setFont(tf)
        G.print(word, tx + h * 0.024, ty + (th - tf:getHeight()) / 2)
      end
      -- the bar: green / yellow / red over a dark track
      local bw, bh = h * B.BAR_W, h * B.BAR_H
      local bx, by = (w - bw) / 2, h * B.BAR_Y
      local share = max(0, min(1, r.hpShown or 1))
      G.setColor(0.3, 0.3, 0.33, 0.9 * a)
      G.rectangle("fill", bx, by, bw, bh)
      if share > 0.5 then G.setColor(0.2, 0.9, 0.3, a)
      elseif share > 0.2 then G.setColor(0.98, 0.78, 0.15, a)
      else G.setColor(0.95, 0.25, 0.2, a) end
      G.rectangle("fill", bx, by, bw * share, bh)
      -- the barrier: slanted pills under the bar, red while they stand, grey once broken (from the
      -- right); none at all once every one is broken
      local sh = r.boss and r.boss.shieldShown
      if sh and sh.left > 0 and sh.max > 0 then
        local pw, gap, ph = bw * 0.078, bw * 0.009, bh * 1.6
        local total = sh.max * pw + (sh.max - 1) * gap
        local px, py = (w - total) / 2, by + bh + h * 0.007
        local slant = ph * 0.35
        for k = 1, sh.max do
          local x0 = px + (k - 1) * (pw + gap)
          if k <= sh.left then G.setColor(0.95, 0.2, 0.45, a) else G.setColor(0.45, 0.45, 0.48, a) end
          G.polygon("fill", x0 + slant, py, x0 + pw, py, x0 + pw - slant, py + ph, x0, py + ph)
        end
      end
    end
    if r.say and part ~= "top" and Rd.Look then
      Rd.Look.say(G, w, h, r, floor((r.t - (r.sayT or 0)) * Rd.MSG.CPS))
    elseif r.say and part ~= "top" then
      local M = Rd.MSG
      local bh = h * M.BAND_H
      local by = h - bh - h * M.GAP
      local c = M.RGBA
      G.setColor(c[1], c[2], c[3], c[4])
      G.rectangle("fill", 0, by, w, bh)
      -- its ends: slanted, a shade lighter
      G.setColor(1, 1, 1, 0.05)
      G.polygon("fill", 0, by, h * 0.055, by, h * 0.022, by + bh, 0, by + bh)
      G.polygon("fill", w - h * 0.05, by, w, by, w, by + bh, w - h * 0.085, by + bh)
      -- (typed by characters, never cut inside one: Japanese at the same pace as English)
      local n = floor((r.t - (r.sayT or 0)) * M.CPS)
      local str = n >= Rd.chars(r.say) and r.say or r.say:sub(1, Rd.charsEnd(r.say, n))
      local lx = w * M.LEFT
      G.setFont(font(h * M.TEXT))
      G.setColor(1, 1, 1, 1)
      G.printf(str, lx, by + bh * M.TOP, w - 2 * lx, "left")
    end
  end

  -- the boss picture's opaque box (the den screen's silhouette)
  function Rd.bossBox() return loaded and loaded.box or nil end

  -- a member's size on the field (1 standing, 0 gone): fainted, it shrinks away over FAINT_S; back,
  -- it grows in over BACK_S
  Rd.FAINT_S, Rd.BACK_S = 0.7, 0.5
  function Rd.memberShrink(m)
    if m.backT and r.t >= m.backT then return min(1, (r.t - m.backT) / Rd.BACK_S) end
    if m.faintT and r.t >= m.faintT then return max(0, 1 - (r.t - m.faintT) / Rd.FAINT_S) end
    return 1
  end

  -- a member off the field for a charging turn (m.away "air" | "ground" | "water" | "vanish"): 0
  -- standing .. 1 gone, over AWAY_S each way; the type of the hit it leaves with
  Rd.AWAY_S = 0.45
  Rd.AWAY_HIT = { air = "FLYING", ground = "GROUND", water = "WATER", vanish = "GHOST" }
  function Rd.memberAway(m)
    if not m.away then return 0, nil end
    if m.awayBack then
      local u = 1 - (r.t - m.awayBack) / Rd.AWAY_S
      if u <= 0 then m.away, m.awayBack = nil, nil; return 0, nil end
      return u, m.away
    end
    return min(1, (r.t - m.awayT) / Rd.AWAY_S), m.away
  end

  -- ------- a portrait screen (a phone held upright): the UI is laid out for a landscape box, w wide
  -- and w / UI_ASPECT tall (square: the UI sized as large as the width allows) - the boss's block and
  -- the order at the screen's top, the words, the panel, the pad and the catch at its foot (translated
  -- `band` down), the den screen and the rewards card centred (`card` down) with their ground filling
  -- the rest. Taps are moved back by the same. A landscape screen keeps its whole height.
  -- (the den screen and the rewards card, laid out wide, keep a CARD_ASPECT box)
  Rd.UI_ASPECT, Rd.CARD_ASPECT = 1.0, 1.5
  -- -> the battle UI's height, its foot's shift; the cards' height, their shift
  function Rd.uiBox(w, h)
    local uh, ch = h, h
    if h > 0 and w / h < Rd.UI_ASPECT then uh = floor(w / Rd.UI_ASPECT) end
    if h > 0 and w / h < Rd.CARD_ASPECT then ch = floor(w / Rd.CARD_ASPECT) end
    return uh, h - uh, ch, floor((h - ch) / 2)
  end
  local function shifted(G, dy, fn)
    if dy and dy ~= 0 then
      G.push()
      G.translate(0, dy)
      fn()
      G.pop()
    else
      fn()
    end
  end
  function Rd.draw(G, w, h)
    if not r or r.summary or r.aside then return end
    local _, band, ch, card = Rd.uiBox(w, h)
    r.uiBand, r.uiCard = band, card
    if r.phase == "den" then
      if Den then
        -- (the screen's ground past the den screen's box)
        if card > 0 and Den.ground then Den.ground(G, w, h, card, ch, r) end
        shifted(G, card, function() Den.draw(G, w, ch, r) end)
      end
      -- START: the screen fading to black
      if r.starting then
        G.setColor(0, 0, 0, min(1, (r.t - r.starting.t0) / Rd.DEN_FADE.OUT))
        G.rectangle("fill", 0, 0, w, h)
      end
      return
    end
    if r.phase == "ride" then
      if r.rideEnd then drawRideEnd(G, w, h) elseif Rd.Ride then Rd.Ride.draw(G, w, h) end
      if (r.fadeIn or 0) > 0 then
        G.setColor(0, 0, 0, min(1, r.fadeIn / Rd.DEN_FADE.IN))
        G.rectangle("fill", 0, 0, w, h)
      end
      return
    end
    Rd.drawMain(G, w, h)
    -- the raid fading in from the black (its intro held until it has); white after a warp ride
    if (r.fadeIn or 0) > 0 then
      G.setColor(0, 0, 0, min(1, r.fadeIn / Rd.DEN_FADE.IN))
      G.rectangle("fill", 0, 0, w, h)
    end
  end
  -- the den itself: the boss's and the members' pictures as they are now, what lasts on the field,
  -- and the scene (the sky, the 3D, the boss, the four)
  local function drawWorld(G, w, h)
    local img, q = Rd.frameAt(r.key, r.t)
    if img and loaded then
      bossPic.image, bossPic.quad, bossPic.box, bossPic.size = img, q, loaded.box, Rd.sizeOf(r.key)
      -- (drawn into the ball once thrown at: caught, or broken free and gone - pulled toward it)
      bossPic.shrink = r.throw and (r.shrink or 1) or 1
      bossPic.suckX, bossPic.suckY, bossPic.suckZ = nil, nil, nil
      if r.throw and bossPic.shrink < 1 then
        bossPic.suckX, bossPic.suckY, bossPic.suckZ = Rd.ballNow(r.t - r.throw.t0)
      end
      bossPic.alpha = r.bossFade or 1
      bossPic.lunge = r.lunge or 0
      bossPic.jump = r.jump or 0
      -- (a Gigantamax boss: its cloud lit pinker; another mod's art may ask for the red one)
      bossPic.gmax = not (loaded.dyna or loaded.redCloud) or nil
    end
    for i = 1, 4 do
      local m = r.members[i]
      if m and m.draw then
        m.draw.shrink, m.draw.giant, m.draw.gmax = Rd.memberShrink(m), m.giant or 0, m.gmaxLook
        m.draw.away, m.draw.awayKind = Rd.memberAway(m)
      end
      memberPicsShown[i] = m and Rd.memberPicNow(m, r.t) or nil
    end
    if Fx then
      local b = r.boss
      Fx.setLasting(phaseRow().fx and r.fieldShown or nil, b and placeOf(b) or nil,
        b and (b.veil or 0) > 0 and not r.throw, b and not r.throw and b.shieldShown or nil, r.t)
      if Fx.setTeam then Fx.setTeam(Rd.teamState(), r.t) end
    end
    if Scene then Scene.draw(G, 0, 0, w, h, r.t, img and not r.bossGone and bossPic or nil, memberPicsShown) end
  end

  -- a battler's icon for the battle log
  local function logIcon(b)
    if b.boss then return r.bossIcon or nil end
    local i = memberIndex(b)
    return i and r.members[i].info and r.members[i].info.icon or nil
  end
  local logOpts = { icons = logIcon }
  function Rd.drawMain(G, w, h)
    drawWorld(G, w, h)
    if Fx and phaseRow().fx then
      Fx.drawMoves(G, r.t)
      Fx.draw(G, w, h, r.t)
    end
    -- (the throw under the band, so the words stay clear of the ball and its crater)
    -- (caught, the ball lies there while the card comes in and again on the end card)
    if r.phase == "throw" or (r.throw and r.throw.caught
      and (r.phase == "outro" or (r.phase == "rewards" and r.t - (r.rewardsT or r.t) < 0.4))) then
      Rd.drawThrow(G, w, h)
    end
    if r.phase == "outro" then
      local O = Rd.OUTRO
      Rd.drawIris(G, w, h, min(1, max(0, (r.t - r.outroT - O.HOLD) / O.CLOSE)))
    elseif r.phase == "after" and r.irisDone then
      G.setColor(0, 0, 0, 1)
      G.rectangle("fill", 0, 0, w, h)
    elseif r.phase == "blown" then
      Rd.drawGust(G, w, h)
    end
    -- (the UI in its landscape box: the top's at the top, the foot's at the foot - Rd.uiBox)
    local uh, band, ch, card = Rd.uiBox(w, h)
    r.uiBand, r.uiCard, r.cardH = band, card, ch
    r.tall = Rd.Look ~= nil and Rd.Look.isTall(w, uh)
    drawHud(G, w, uh, "top")
    shifted(G, band, function() drawHud(G, w, uh, "say") end)
    -- the commands: the order down the top left, the one choosing in the lower left, the pad (only
    -- once a message has gone, as the game)
    if r.phase == "command" and not r.say then
      if BattlerHud then
        BattlerHud.drawOrder(G, w, uh, r.members, r.cmd, r.t)
        shifted(G, band, function() BattlerHud.drawPanel(G, w, uh, r.cmd.actor and r.members[r.cmd.actor]) end)
      end
      -- (put away under the open battle log)
      if Pad and not deps.padOnSecond() and not (r.log and r.log.open) then shifted(G, band, function() Pad.draw(G, w, uh, r) end) end
    elseif r.phase == "battle" and BattlerHud and r.rows and #r.rows > 0 then
      BattlerHud.drawRows(G, w, uh, r.rows, r.t)
    elseif r.phase == "catch" then
      -- (on the second screen when the pad is there)
      if not r.say and not deps.padOnSecond() and not (r.log and r.log.open) then shifted(G, band, function() Rd.drawCatch(G, w, uh) end) end
    elseif r.phase == "rewards" then
      if Rd.Look then
        -- (laid out for the whole window, upright or wide)
        r.uiCard = 0
        Rd.drawRewards(G, w, h)
      elseif card > 0 then
        -- (the card's amber past its box, its purple foot carried down; fading in with it)
        local a = min(1, (r.t - (r.rewardsT or r.t)) / Rd.CARD.IN_S)
        G.setColor(0.97, 0.66, 0.1, a)
        G.rectangle("fill", 0, 0, w, card)
        G.setColor(0.6, 0.26, 0.62, a)
        G.rectangle("fill", 0, card + ch, w, h - card - ch)
      end
      if not Rd.Look then shifted(G, card, function() Rd.drawRewards(G, w, ch) end) end
    elseif r.phase == "after" or r.phase == "leaveq" then
      if r.ask and r.ask.kind == "yesno" and Pad and not deps.padOnSecond() then
        shifted(G, band, function() Pad.draw(G, w, uh, r) end)
      end
    end
    if r.log then
      logOpts.shown, logOpts.dim = Rd.logShown(), r.phase == "battle"
      Lg.draw(G, w, h, uh, r.log, logOpts)
    end
  end

  -- the throw drawn: the crater's rocks behind it, the ball (src/fx.lua's, in 3D), the rocks before it;
  -- while the boss goes in, streaks of light from it into the open ball; a magenta cast over the den
  function Rd.drawThrow(G, w, h)
    local th = r.throw
    if not (th and Fx and Fx.P) then return end
    local u = r.t - th.t0
    local M = throwTimes()
    G.push("all")
    G.setBlendMode("add")
    G.setColor(0.35, 0.02, 0.22, 0.25)
    G.rectangle("fill", 0, 0, w, h)
    G.setBlendMode("alpha")
    local X, Y, Z, rad, o = Rd.ballNow(u)
    local x, y, k = Fx.P(X, Y, Z)
    local ux, uy = sin(o.lean or 0) * cos(o.phi or 0), cos(o.lean or 0)
    if o.anchor then
      -- its foot on the ground, the middle leaning out over it
      local fx, fy, fk = Fx.P(X, 0, Z)
      if fx then x, y, k = fx + ux * rad * fk, fy - uy * rad * fk, fk end
    end
    -- (broken free: the crater's rocks fade with the ball, so none is left over the party)
    local bv = th.burstAt and (r.t - th.burstAt) or nil
    local rockA = bv and max(0, 1 - bv / 0.3) or (th.caught and u > M.shrink and max(0, 1 - (u - M.shrink) / 0.4)) or 1
    if rockA <= 0 then th.rocks = nil end
    if th.rocks then
      for _, rk in ipairs(th.rocks) do if rk.Z < Z then Fx.rock(G, rk.X, 0, rk.Z, rk.size, rk.seed, rockA) end end
    end
    if u >= M.suck and u < M.close + 0.1 and x then
      -- the boss drawn in: streams of light curving from its body (where it is drawn now, pulled
      -- toward the ball) into the open ball's mouth, flowing along; a swirl round the mouth
      local LB = Scene and Scene.lastBoss
      local mx, my = Fx.ballMouth(x, y, rad * k, o)
      local fade = min(1, (u - M.suck) / 0.06) * (u < M.close and 1 or max(0, 1 - (u - M.close) / 0.1))
      local f = (u - M.suck) / max(0.01, M.close - M.suck)
      local lw = rad * k * 0.07
      G.setBlendMode("add")
      if LB and LB.x and fade > 0 then
        local N, SEG = Rd.THROW.STREAMS, 8
        for j = 1, N do
          local sx = LB.x + (((j * 37) % 11) / 10 - 0.5) * LB.h * 0.75
          local sy = LB.y + (((j * 53) % 13) / 12 - 0.5) * LB.h * 0.85
          local dx, dy = mx - sx, my - sy
          local len = sqrt(dx * dx + dy * dy) + 1e-3
          local bow = ((j % 2 == 0) and 1 or -1) * len * (0.16 + 0.12 * ((j * 7) % 5) / 4)
          local qx, qy = (sx + mx) / 2 - dy / len * bow, (sy + my) / 2 + dx / len * bow
          local head = (f * 3.2 + j * 0.137) % 1
          local t0 = max(0, head - 0.42)
          local px, py
          local cg = 0.35 + 0.45 * ((j % 3) / 2)
          for sg = 0, SEG do
            local t = t0 + (head - t0) * sg / SEG
            local a, b, c = (1 - t) * (1 - t), 2 * (1 - t) * t, t * t
            local nx, ny = a * sx + b * qx + c * mx, a * sy + b * qy + c * my
            if px then
              local along = sg / SEG
              G.setLineWidth(max(1, lw * (1 - t * 0.6) * (0.35 + 0.65 * along)))
              G.setColor(1, cg, 0.8, 0.8 * along * fade)
              G.line(px, py, nx, ny)
            end
            px, py = nx, ny
          end
          G.setColor(1, 0.9, 0.97, 0.9 * fade)
          G.circle("fill", px, py, max(1, lw * 0.55), 8)
        end
      end
      -- the swirl at its mouth, turning in
      G.setLineWidth(max(1, lw * 0.7))
      for j = 0, 2 do
        local rr = rad * k * (0.45 + 0.2 * ((f * 4 + j / 3) % 1))
        local a0 = -r.t * 6 + j * 2.1
        G.setColor(1, 0.55, 0.9, 0.55 * fade)
        G.arc("line", "open", mx, my, rr, a0, a0 + 1.7, 14)
      end
      G.setBlendMode("alpha")
      G.setLineWidth(1)
    end
    if x and not (bv and bv > 0.3) then
      o.now = r.t
      o.rgb = th.rgb
      o.kind = BALL_KIND[th.ball and th.ball.key] or 0
      -- (its shadow on the ground, tighter as it nears)
      local gx, gy, gk = Fx.P(X, 0, Z)
      if gx then
        local up = max(0, Y - rad)
        G.setColor(0, 0, 0, 0.42 / (1 + up * 0.7) * (o.alpha or 1))
        G.ellipse("fill", gx, gy, rad * gk * (0.92 + up * 0.12), rad * gk * 0.2, 32)
      end
      if bv then
        -- broken free: it bursts open, flaring, and is gone
        o.open = min(1, bv / 0.15)
        o.bright = 0.6
        o.alpha = 1 - bv / 0.3
        o.lean, o.button = 0, 0
      end
      Fx.drawBall(G, x, y, rad * k, o)
    end
    if th.rocks then
      for _, rk in ipairs(th.rocks) do if rk.Z >= Z then Fx.rock(G, rk.X, 0, rk.Z, rk.size, rk.seed, rockA) end end
    end
    G.pop()
  end

  -- ------- the rewards card (Sword / Shield's): "You caught X!" in a black bar, the boss's stars, the
  -- boss on the left, the items down the right (icon, name, x count) with a cursor and a scroll bar,
  -- Next at the foot; then the end card: the den once more, a circle closing to black

  Rd.CARD = { ROWS = 6, ROW_H = 0.081, LIST_X = 0.53, LIST_W = 0.4, LIST_Y = 0.3, IN_S = 0.35, STAR_S = 0.12 }
  local cardWhere = { rows = {}, next = {} }
  local cardRowBoxes = {}
  Rd.cardWhere = cardWhere

  -- an item's bag icon (24 px), size px across: the FireRed bag's pictures (then its own drawing of
  -- one, which a mod's items may go through), else Emerald's, else a dot. alpha: 1 when not given.
  -- (the bags' drawing sets its own whole colour: faded by a shader)
  local fadeShader
  local ICON_DOT = { 0.35, 0.55, 0.9 }
  local function bagDraw(G, draw, id, x, y, size, alpha, ...)
    if alpha < 1 then
      if fadeShader == nil then
        local ok, sh = pcall(G.newShader, [[
uniform mediump float fade;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) { return Texel(tex, tc) * color * vec4(1.0, 1.0, 1.0, fade); }
]])
        fadeShader = ok and sh or false
      end
      -- (without it: nothing until the rest is whole)
      if not fadeShader then return true end
      fadeShader:send("fade", alpha)
      G.setShader(fadeShader)
    end
    G.push()
    G.translate(x, y)
    G.scale(size / 24, size / 24)
    local ok, drew = pcall(draw, id, 0, 0, ...)
    G.pop()
    if alpha < 1 then G.setShader() end
    return ok and drew ~= false
  end
  local function itemIcon(G, id, x, y, size, rgb, alpha)
    alpha = alpha or 1
    if alpha <= 0 then return end
    local BC = engine("src.ui.game3.bag_chrome")
    local img = BC and BC.iconImage and select(2, pcall(BC.iconImage, id)) or nil
    if type(img) == "userdata" then
      G.setColor(1, 1, 1, alpha)
      G.draw(img, x, y, 0, size / 24, size / 24)
      return
    end
    local RB = engine("src.ui.game3.rse.bag_chrome")
    if RB and RB.drawItemIcon and RB.manifest and select(2, pcall(RB.manifest)) then
      if bagDraw(G, RB.drawItemIcon, id, x, y, size, alpha) then return end
    elseif BC and BC.drawItemIcon and bagDraw(G, BC.drawItemIcon, id, x, y, size, alpha, 1) then
      return
    end
    local c = rgb or ICON_DOT
    G.setColor(c[1], c[2], c[3], alpha)
    G.circle("fill", x + size / 2, y + size / 2, size * 0.38, 16)
  end
  Rd.itemIcon = itemIcon

  -- the bag pictures the raid's menus show, loaded ahead (in the black before the raid): the balls
  -- the catch offers and the pouch's items (the first draw of the catch's choice loaded them, 37 ms
  -- on the desktop with the JIT off)
  function Rd.prepIcons()
    local BC = engine("src.ui.game3.bag_chrome")
    if not (BC and BC.iconImage) then return end
    for _, bl in ipairs(Rewards and Rewards.balls and Rewards.balls() or {}) do pcall(BC.iconImage, bl.item) end
    for _, id in ipairs(Rd.POUCH_ORDER or {}) do
      local item = pouchItemId(id)
      if item then pcall(BC.iconImage, item) end
    end
  end

  -- the rewards card made ahead during the catch (r.given, r.cardPrep a step): its two fonts, then
  -- each item's bag picture, one a frame
  function Rd.stepCardPrep()
    local i = r.cardPrep
    if i == 0 then
      local h = r.cardH or love.graphics.getHeight()
      if Rd.Look then
        Rd.Look.warmCard(love.graphics.getDimensions())
      else
        font(h * 0.042)
        font(h * 0.03)
      end
    else
      local it = r.given and r.given.items and r.given.items[i]
      if not it then r.cardPrep = nil; return end
      if not it.money then
        local BC = engine("src.ui.game3.bag_chrome")
        if BC and BC.iconImage then pcall(BC.iconImage, it.id) end
        local RB = engine("src.ui.game3.rse.bag_chrome")
        if RB and RB.manifest then pcall(RB.manifest) end
      end
    end
    r.cardPrep = i + 1
  end
  if Pad then Pad.itemIcon, Pad.drawPixel = itemIcon, drawPixel end

  local function chevron(G, x, y, s)
    if Pad and Pad.chevronAt then return Pad.chevronAt(G, x, y, s * 0.42) end
    G.setColor(1, 1, 1, 1)
    G.setLineWidth(max(1, s * 0.14))
    G.line(x - s * 0.45, y - s * 0.55, x + s * 0.2, y, x - s * 0.45, y + s * 0.55)
    G.setLineWidth(1)
  end

  local NEXT_RGB = { 0.93, 0.18, 0.42 }
  function Rd.drawRewards(G, w, h)
    local out = r.rewards
    if not out then return end
    local C = Rd.CARD
    local v = r.t - (r.rewardsT or r.t)
    local a = min(1, v / C.IN_S)
    G.push("all")
    -- the background: amber, lighter toward the top, broad slanted bands
    G.setColor(0.97, 0.66, 0.1, a)
    G.rectangle("fill", 0, 0, w, h)
    G.setColor(1, 0.8, 0.25, 0.35 * a)
    G.rectangle("fill", 0, 0, w, h * 0.45)
    for s = 0, 5 do
      local x0 = w * (0.12 + s * 0.2)
      G.setColor(1, 0.85, 0.35, (s % 2 == 0 and 0.18 or 0.1) * a)
      G.polygon("fill", x0, 0, x0 + w * 0.09, 0, x0 - w * 0.12, h, x0 - w * 0.21, h)
    end
    -- the purple strip along the foot
    G.setColor(0.6, 0.26, 0.62, a)
    G.rectangle("fill", 0, h * 0.92, w, h * 0.08)
    -- the black bar and the title tab
    local b = Bosses[r.key]
    local name = b and b.name or T("It")
    local th = r.throw
    local title = (th and th.caught) and T("You caught %s!", name) or T("You defeated %s!", name)
    G.setColor(0, 0, 0, a)
    G.rectangle("fill", 0, 0, w, h * 0.06)
    G.polygon("fill", w * 0.43, h * 0.06, w, h * 0.06, w, h * 0.125, w * 0.46, h * 0.125)
    local fT = font(h * 0.042)
    G.setFont(fT)
    G.setColor(1, 1, 1, a)
    G.printf(title, w * 0.47, h * 0.093 - fT:getHeight() / 2, w * 0.52, "center")
    -- the boss's stars, popping in one by one
    local stars = b and b.stars or 1
    local ss = h * 0.058
    for i = 1, stars do
      local pop = min(1, max(0, (v - C.IN_S - (i - 1) * C.STAR_S) / 0.15))
      if pop > 0 then
        local sz = ss * (pop < 1 and (1.4 - 0.4 * pop) or 1)
        local cx = w * (C.LIST_X + C.LIST_W * 0.5) + (i - (stars + 1) / 2) * ss * 1.1
        G.setColor(1, 1, 1, a * pop)
        Rd.drawStars(G, 1, cx + sz * 0.55, h * 0.19, sz)
      end
    end
    -- the boss on the left, large, still moving
    local img, q = Rd.frameAt(r.key, r.t)
    if img and loaded and loaded.box then
      local box = loaded.box
      local bw, bh2 = box[3] - box[1], box[4] - box[2]
      local k = min(h * 0.62 / bh2, w * 0.4 / bw)
      local bob = h * 0.008 * sin(r.t * 2)
      G.setColor(1, 1, 1, a)
      local HD = mod.hd
      local draw = HD and HD.drawPixel or G.draw
      draw(img, q, w * 0.24, h * 0.56 + bob, 0, k, k, (box[1] + box[3]) / 2, (box[2] + box[4]) / 2)
    end
    -- the items
    local items = out.items or {}
    r.rw = r.rw or { cursor = 1, top = 1 }
    local rw = r.rw
    local n = #items
    local rows = C.ROWS
    if rw.cursor <= n then
      if rw.cursor < rw.top then rw.top = rw.cursor end
      if rw.cursor > rw.top + rows - 1 then rw.top = rw.cursor - rows + 1 end
    end
    local lx, lw, rh = w * C.LIST_X, w * C.LIST_W, h * C.ROW_H
    local fR = font(h * 0.03)
    G.setFont(fR)
    for i = 1, #cardWhere.rows do cardWhere.rows[i] = nil end
    for j = 0, rows - 1 do
      local i = rw.top + j
      local it = items[i]
      if not it then break end
      local ry = h * C.LIST_Y + j * rh
      local sel = rw.cursor == i
      local cy = ry + rh * 0.5
      if sel then
        G.setColor(0, 0, 0, a)
        G.rectangle("fill", lx, cy - rh * 0.36, lw, rh * 0.72, rh * 0.36, rh * 0.36)
        if a >= 1 then chevron(G, lx - rh * 0.3, cy, rh * 0.4) end
      end
      if it.money then
        -- (Gold Rush's coins: a coin, the amount)
        local cx, r0 = lx + rh * 0.65, rh * 0.24
        G.setColor(0.55, 0.38, 0.05, a)
        G.circle("fill", cx, cy, r0 * 1.12, 20)
        G.setColor(1, 0.82, 0.2, a)
        G.circle("fill", cx, cy, r0, 20)
        G.setColor(1, 0.95, 0.6, a)
        G.circle("fill", cx - r0 * 0.3, cy - r0 * 0.3, r0 * 0.3, 12)
      else
        itemIcon(G, it.id, lx + rh * 0.35, cy - rh * 0.3, rh * 0.6, nil, a)
      end
      G.setColor(1, 1, 1, a)
      G.print(it.name or "?", lx + rh * 1.05, cy - fR:getHeight() / 2)
      if not it.money then G.print("\195\151", lx + lw * 0.78, cy - fR:getHeight() / 2) end
      G.printf(tostring(it.n or 1), lx + lw * (it.money and 0.6 or 0.8), cy - fR:getHeight() / 2,
        lw * (it.money and 0.36 or 0.16), "right")
      -- (each row's hit box reused: a table each a frame was garbage)
      local hb = cardRowBoxes[j + 1]
      if not hb then hb = {}; cardRowBoxes[j + 1] = hb end
      hb.x, hb.y, hb.w, hb.h, hb.i = lx, ry, lw, rh, i
      cardWhere.rows[j + 1] = hb
    end
    -- the scroll bar
    if n > rows then
      local sx, sy, sh = lx + lw + w * 0.012, h * C.LIST_Y + rh * 0.15, rh * rows - rh * 0.3
      G.setColor(0, 0, 0, 0.25 * a)
      G.rectangle("fill", sx, sy, w * 0.004, sh)
      local tH = sh * rows / n
      local tY = sy + (sh - tH) * (rw.top - 1) / max(1, n - rows)
      G.setColor(0.1, 0.1, 0.1, a)
      G.rectangle("fill", sx - w * 0.001, tY, w * 0.006, tH)
    end
    -- Next
    local nx, ny, nw, nh = lx + lw * 0.12, h * 0.845, lw * 0.76, h * 0.058
    local onNext = rw.cursor > n
    -- (textured as the pad's buttons: dark with a rim while selected, a soft shadow under it; the
    -- card's one button, so no chevron)
    G.setColor(0, 0, 0, 0.22 * a)
    G.rectangle("fill", nx + nh * 0.04, ny + nh * 0.09, nw, nh, nh / 2, nh / 2)
    if Pad and Pad.face then
      local o = Pad.faceOpts(onNext, false, NEXT_RGB, false, onNext and 0.22 or 0.06)
      o.alpha = a
      Pad.face(G, nx, ny, nw, nh, nh / 2, o)
    else
      G.setColor(onNext and 0 or 1, onNext and 0 or 1, onNext and 0 or 1, a)
      G.rectangle("fill", nx, ny, nw, nh, nh / 2, nh / 2)
    end
    if onNext then
      G.setColor(NEXT_RGB[1], NEXT_RGB[2], NEXT_RGB[3], 0.9 * a)
      G.setLineWidth(max(1.5, nh * 0.04))
      G.rectangle("line", nx, ny, nw, nh, nh / 2, nh / 2)
      G.setLineWidth(1)
    end
    G.setColor(onNext and 1 or 0, onNext and 1 or 0, onNext and 1 or 0, a)
    G.printf(T("Next"), nx, ny + nh / 2 - fR:getHeight() / 2, nw, "center")
    cardWhere.next.x, cardWhere.next.y, cardWhere.next.w, cardWhere.next.h = nx, ny, nw, nh
    G.pop()
  end

  -- the card's cursor: up / down over the items and Next
  function Rd.cardMove(d)
    if not (r and r.rewards) then return end
    r.rw = r.rw or { cursor = 1, top = 1 }
    local n = #(r.rewards.items or {}) + 1
    r.rw.cursor = max(1, min(n, r.rw.cursor + d))
  end

  -- the end card: back to the den, then a circle closing on the middle to black
  Rd.OUTRO = { HOLD = 0.3, CLOSE = 0.8, BLACK = 0.25 }
  function Rd.drawIris(G, w, h, f)
    if f <= 0 then return end
    G.push("all")
    G.setColor(0, 0, 0, 1)
    if f >= 1 then G.rectangle("fill", 0, 0, w, h); G.pop(); return end
    local R0 = sqrt(w * w + h * h) / 2 + 2
    local ri = R0 * (1 - f) * (1 - f * 0.15)
    local cx, cy = w / 2, h / 2
    if r and r.throw and r.throw.caught and Fx and Fx.P then
      local _, _, Gr = throwPlaces()
      local px, py = Fx.P(Gr.X, 0.19, Gr.Z)
      if px then cx, cy, R0 = px, py, R0 * 1.35 end
      -- (it stops round the ball a moment, then shuts)
      local hold = h * 0.11
      local q = f < 0.55 and 1 - (1 - f / 0.55) ^ 3 or 1
      ri = f < 0.55 and R0 + (hold - R0) * q or f < 0.78 and hold or hold * (1 - ((f - 0.78) / 0.22) ^ 2)
    end
    local N = 72
    for i = 0, N - 1 do
      local a0, a1 = i / N * 2 * pi, (i + 1) / N * 2 * pi
      G.polygon("fill", cx + cos(a0) * ri, cy + sin(a0) * ri, cx + cos(a0) * R0 * 1.2, cy + sin(a0) * R0 * 1.2,
        cx + cos(a1) * R0 * 1.2, cy + sin(a1) * R0 * 1.2, cx + cos(a1) * ri, cy + sin(a1) * ri)
    end
    G.pop()
  end


  -- ------- for drivers

  local view = {}
  function Rd.state()
    view.active = r ~= nil
    view.key = r and r.key or nil
    view.t = r and r.t or nil
    view.phase = r and r.phase or nil
    view.loaded = Rd.loadedKey()
    view.song = r and r.song or nil
    view.summary = r and r.summary == true or false
    view.turn = r and r.turn or nil
    view.actor = r and r.cmd and r.cmd.actor or nil
    view.cursor = r and r.cmd and r.cmd.cursor or nil
    local n = 0
    if r and r.cmd then for _ in pairs(r.cmd.chosen) do n = n + 1 end end
    view.chosen = n
    view.menu = r and r.cmd and r.cmd.menu or nil
    view.caught = r and r.throw and r.throw.caught or nil
    view.rewards = r and r.rewards or nil
    view.cardCursor = r and r.rw and r.rw.cursor or nil
    view.ask = r and r.ask and r.ask.kind or nil
    view.aside = r and r.aside or nil
    -- (when the phase began, on the raid's clock; the last Rd.TRAIL_N phase and menu changes,
    -- { t, kind = "phase" | "menu", from, to }, oldest first - the raid's own list: read it, never change it)
    view.phaseT = r and r.phaseT or nil
    view.trail = r and r.trail or nil
    return view
  end
  -- the raid's screens in the den screen's look (src/raid_look.lua): it draws in place of the pad's,
  -- the battler HUD's, the boss's block, the words, the catch's and the card's own drawing, which
  -- stand in without it
  if deps.makeLook and deps.UltraUI and Pad and BattlerHud then
    Rd.pixel = drawPixel
    Rd.Look = deps.makeLook(mod, { makeTouchPad = deps.makeTouchPad, glass = deps.padGlass, cjk = deps.cjk,
      Rd = Rd, Pad = Pad, Bh = BattlerHud, UI = deps.UltraUI, T = T, Bosses = Bosses, catchWhere = catchWhere,
      padAway = deps.padOnSecond, frameBox = function() return loaded and loaded.box end })
  end

  return Rd
end
