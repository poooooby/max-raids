-- The Ultra Beasts' worlds' backdrops, made by Wooble (Midjourney), baked by
-- tools/ultra_backdrops.py: per world the sky picture (its horizon `horizon` of the way
-- down), the floor's tile, the haze the floor fades into, the floor's light. A world
-- without one is painted (src/ultra_worlds.lua).
local B = {}
B.deep_sea = { sky = "assets/ultra/worlds/deep_sea_sky.jpg", ground = "assets/ultra/worlds/deep_sea_ground.jpg", haze = { 0.597, 0.390, 0.742 }, light = { 1, 1, 1 }, horizon = 0.4 }
return B
