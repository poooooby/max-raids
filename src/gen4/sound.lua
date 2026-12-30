-- The sounds on HeartGold, in the shapes the raid reads (the Gen 3 engine's audio and se_ids modules):
-- the game's own player (src/core/game4/Audio.lua), its sounds by number (data/gen4_sounds.lua). The
-- field's song is faded to nothing while the raid's music plays, never stopped, and faded back after.
return function(mod, H, loadSibling)
  local stand = H.stand
  local Table = loadSibling(mod, "data/gen4_sounds.lua") or {}
  local function audio() local g = H.game(); return g and g.audio end

  stand["src.core.game3.se_ids"] = {
    resolve = function(name) return tonumber(name) or Table[name] end,
  }

  -- (values that live on the game's player are read there each time)
  local LIVE = {
    _sfxVolume = function(a) return a.sfxGain or 1 end,
    _bgmVolume = function(a) return a.musicGain or 1 end,
    _duck = function(a) return a.duck or 1 end,
    _mono = function(a) return a.mono == true end,
    _suspended = function(a) return a.paused == true end,
    _mapSong = function(a) return a.id end,
    _crySource = function(a) return a.lastCry end,
  }
  local Audio = setmetatable({}, { __index = function(_, key)
    local read, a = LIVE[key], audio()
    if read and a then return read(a) end
    return nil
  end })
  stand["src.core.game3.audio"] = Audio

  function Audio.playSe(name)
    local a, id = audio(), tonumber(name) or Table[name]
    if not (a and id) then return false end
    return a:effect(id) ~= false
  end
  function Audio.playCry(species)
    local a = audio()
    return a ~= nil and a:cry(tonumber(species)) ~= false
  end
  -- frames: the game's own at 60 a second; its player counts 30
  local function fade(target, frames)
    local a = audio()
    if a and a.fadeMusic then pcall(a.fadeMusic, a, target, frames) end
  end
  function Audio.fadeOutBgm() fade(0, 20) end
  function Audio.fadeOutAndPlay() fade(127, 40) end
  function Audio.restoreMapSong() fade(127, 40) end
  Audio.changeMusicToDefault = Audio.restoreMapSong

  -- the jingle of a catch (its number in the cartridge)
  local CAUGHT = 1187
  function Audio.caught()
    local a = audio()
    if a and a.fanfare then pcall(a.fanfare, a, CAUGHT) end
  end
end
