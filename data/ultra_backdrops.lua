-- The Ultra Beasts' worlds' backdrops, made by Wooble (Midjourney), baked by
-- tools/ultra_backdrops.py: per world the sky picture (its horizon `horizon` of the way
-- down), the floor's tile, the haze the floor fades into, the floor's light. A world
-- without one is painted (src/ultra_worlds.lua).
local B = {}
B.deep_sea = { sky = "assets/ultra/worlds/deep_sea_sky.jpg", ground = "assets/ultra/worlds/deep_sea_ground.jpg", haze = { 0.597, 0.390, 0.742 }, light = { 1, 1, 1 }, horizon = 0.4 }
B.forest = { sky = "assets/ultra/worlds/forest_sky.jpg", ground = "assets/ultra/worlds/forest_ground.jpg", haze = { 0.308, 0.446, 0.371 }, light = { 1, 1, 1 }, horizon = 0.4 }
B.jungle = { sky = "assets/ultra/worlds/jungle_sky.jpg", ground = "assets/ultra/worlds/jungle_ground.jpg", haze = { 0.377, 0.729, 0.850 }, light = { 1, 1, 1 }, horizon = 0.4 }
B.plant = { sky = "assets/ultra/worlds/plant_sky.jpg", ground = "assets/ultra/worlds/plant_ground.jpg", haze = { 0.172, 0.386, 0.602 }, light = { 1, 1, 1 }, horizon = 0.4 }
B.ruin = { sky = "assets/ultra/worlds/ruin_sky.jpg", ground = "assets/ultra/worlds/ruin_ground.jpg", haze = { 0.938, 0.714, 0.317 }, light = { 1, 1, 1 }, horizon = 0.4 }
return B
