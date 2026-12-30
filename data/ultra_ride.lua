-- Ultra Space's warp ride (src/ultra_ride_sim.lua runs it, src/ultra_ride.lua draws it): Ultra Sun /
-- Moon's rules, our numbers. Lengths in metres along the tunnel, speeds in metres a second; the
-- distance shown is in light-years (LY_PER_M of them a metre). Every number is ours (EVIDENCE).
local U = {}

U.LY_PER_M = 0.5

-- the tunnel round the rider: R its radius (the rider kept inside ROOM of it), AHEAD how far ahead
-- things appear
U.TUNNEL = { R = 7, ROOM = 0.72, AHEAD = 170 }

-- the rider's speed: off from rest to START over LAUNCH_S, losing DRAG a second, between MIN and MAX;
-- steered at STEER m/s across (eased by STEER_EASE a second)
U.SPEED = { START = 46, MIN = 14, MAX = 96, DRAG = 1.9, LAUNCH_S = 1.6, STEER = 9, STEER_EASE = 7 }

-- energy: a gold ring every GAP metres (a trail: each NEAR of the last one's place), taken through
-- its middle (within R); BOOST m/s each, CHAIN more for each taken in a row (to CHAIN_MAX); there
-- while the distance is under FADE_FROM light-years, then thinning to none at END
U.ENERGY = { GAP = 26, R = 1.7, NEAR = 2.6, BOOST = 6, CHAIN = 0.8, CHAIN_MAX = 6,
  FADE_FROM = 1500, END = 4200 }

-- the obstacles: electrified orbs every GAP metres, CHANCE of a gap holding one rising with the
-- distance (FROM .. TO light-years, CHANCE_LO .. CHANCE_HI); one touched (within R) costs SLOW m/s
-- and stuns the rider for STUN_S (no second hit meanwhile)
U.OBSTACLE = { GAP = 34, R = 1.5, SLOW = 16, STUN_S = 0.8,
  FROM = 0, TO = 4000, CHANCE_LO = 0.25, CHANCE_HI = 0.7 }

-- the warp holes: one every GAP metres (none before FIRST metres); flown into (within R plus a
-- tier's RK more) and the ride ends there. Below PULL m/s the nearest hole ahead pulls the rider in
-- (one made at PULL_AT metres if none is near); after MAX_S seconds it pulls whatever the speed
U.HOLE = { GAP = 220, FIRST = 260, R = 2.0, RK = 0.35, PULL = 24, PULL_AT = 70, MAX_S = 150 }

-- the holes' four types (Ultra Sun / Moon's, Serebii's Ultra Wormholes page): 1 no ring, 2 one ring
-- yellow to purple, 3 two (yellow, green), 4 two purple with energy swirling. WEIGHTS (percent) by
-- the distance (light-years) the hole appears at, each row from its distance to the next; STARS
-- the level band's (RAID.STARS). SHINY percent = BASE + PER x min(CAP, floor(light-years / STEP) - 1)
-- (never under 0): 1 / 10 / 19 / 36 at most, reached at 5000. LEGEND the percent chance its
-- Pokemon is a legendary of its colour's (LEGENDS) left uncaught - the page: higher types raise the
-- chance, never a sure one; the rates are ours
U.TIERS = {
  WEIGHTS = {
    { from = 0, w = { 100, 0, 0, 0 } },
    { from = 1000, w = { 78, 20, 2, 0 } },
    { from = 1500, w = { 66, 30, 4, 0 } },
    { from = 2000, w = { 52, 40, 8, 0 } },
    { from = 2500, w = { 33, 50, 16, 1 } },
    { from = 3000, w = { 32, 50, 16, 2 } },
    { from = 3500, w = { 31, 50, 16, 3 } },
    { from = 4000, w = { 30, 50, 16, 4 } },
    { from = 4500, w = { 29, 50, 16, 5 } },
  },
  STARS = { 3, 4, 5, 5 },
  SHINY = { BASE = { 1, 1, 1, 0 }, PER = { 0, 1, 2, 4 }, STEP = 500, CAP = 9 },
  LEGEND = { 0, 2, 10, 40 },
}

-- the legendaries behind each colour (national dex numbers; Serebii's tables, both versions'), each
-- only until caught; `needs` the ones caught first (Suicune after Entei and Raikou ...)
U.LEGENDS = {
  blue = { 245, 249, 380, 381, 382, 480, 481, 482, 646 },
  red = { 144, 145, 146, 250, 384, 488, 641, 642, 645, 717 },
  green = { 150, 243, 244, 483, 638, 639, 640, 643, 644, 716 },
  yellow = { 377, 378, 379, 383, 484, 485, 486, 487 },
  white = {},
}
U.LEGEND_NEEDS = {
  [245] = { 243, 244 }, [646] = { 643, 644 }, [384] = { 382, 383 }, [645] = { 641, 642 },
  [487] = { 483, 484 },
}

-- the holes' colours and the worlds behind them; a colour's weight, white's rising by WHITE_PER
-- light-years; the overworld wormhole's own colour DEN_K times as likely
U.COLORS = { "red", "blue", "green", "yellow", "white" }
U.COLOR_W = { red = 1, blue = 1, green = 1, yellow = 1, white = 1 }
U.WHITE_PER = 1500
U.DEN_K = 3

U.WORLDS = {
  red = { "cliff" }, blue = { "water" }, green = { "rocky" }, yellow = { "cave" },
  white = { "deep_sea", "jungle", "desert", "plant", "forest", "crater", "ruin" },
}
U.WORLD_NAMES = {
  cliff = "Cliff World", water = "Water World", rocky = "Rocky World", cave = "Cave World",
  deep_sea = "Ultra Deep Sea", jungle = "Ultra Jungle", desert = "Ultra Desert", plant = "Ultra Plant",
  forest = "Ultra Forest", crater = "Ultra Crater", ruin = "Ultra Ruin",
}

-- who waits in each world (National Dex Gen 3's species ids): the Ultra Beasts in theirs, the
-- Ultra Space Wilds a few of their kind each
U.BOSSES = {
  cliff = { "SKARMORY", "AERODACTYL", "ALTARIA", "PIDGEOT", "BRAVIARY", "NOIVERN" },
  water = { "LAPRAS", "GYARADOS", "WAILORD", "MILOTIC", "KINGDRA", "DRAGALGE" },
  rocky = { "GOLEM", "STEELIX", "AGGRON", "TYRANITAR", "RHYPERIOR", "GIGALITH" },
  cave = { "EXCADRILL", "SABLEYE", "MAWILE", "CROBAT", "DUSKNOIR", "CARBINK" },
  deep_sea = { "NIHILEGO" },
  jungle = { "BUZZWOLE" },
  desert = { "PHEROMOSA" },
  plant = { "XURKITREE" },
  forest = { "KARTANA" },
  crater = { "CELESTEELA" },
  ruin = { "GUZZLORD" },
}
-- how often each world is behind a hole of its colour (Serebii: its Ultra Beast common 3, uncommon
-- 2, rare 1; a world not listed 1)
-- who lives there in a game that ends before the Ultra Beasts (HeartGold, SoulSilver)
U.NO_BEASTS = {
  deep_sea = { "TENTACRUEL", "LANTURN", "HUNTAIL", "RELICANTH" },
  jungle = { "HERACROSS", "YANMEGA", "TANGROWTH", "TOXICROAK" },
  desert = { "FLYGON", "CACTURNE", "HIPPOWDON", "GLISCOR" },
  plant = { "ELECTIVIRE", "MAGNEZONE", "LUXRAY", "AMPHAROS" },
  forest = { "LEAFEON", "BRELOOM", "SHIFTRY", "SCIZOR" },
  crater = { "MAGMORTAR", "CLAYDOL", "METAGROSS", "HOUNDOOM" },
  ruin = { "SNORLAX", "HONCHKROW", "SPIRITOMB", "ABSOL" },
}
U.WORLD_W = { deep_sea = 3, jungle = 3, desert = 3, plant = 2, forest = 2, crater = 2, ruin = 1 }

-- the rider: by the game's version (Ruby / FireRed Solgaleo, Sapphire / LeafGreen Lunala, Emerald
-- by the trainer id's last bit); the den screen can switch it
U.RIDERS = { "solgaleo", "lunala" }
U.RIDER_BY_VERSION = { ruby = "solgaleo", firered = "solgaleo", sapphire = "lunala", leafgreen = "lunala",
  heartgold = "solgaleo", soulsilver = "lunala" }
-- each rider while riding: its animation (played faster the faster it goes, ANIM_K), its size
-- (metres across its largest side), the camera BACK behind it and UP over it, looking ahead at LOOK x
-- UP over the rider's line (Lunala from higher and looking further down: its wings are flat, seen
-- edge-on from low behind)
U.RIDER = {
  solgaleo = { anim = "run", size = 2.4, back = 5.4, up = 1.9, look = 0.35 },
  lunala = { anim = "fly", size = 3.4, back = 5.6, up = 3.0, look = -1.2 },
}
U.ANIM_K = 0.9

U.EVIDENCE = { class = "ours",
  note = "Ultra Sun / Moon's warp ride rules (energy rings, electrified obstacles, holes by distance "
    .. "in four tiers, a pull when slow, shiny odds rising with distance). Verified (Serebii, Ultra "
    .. "Wormholes): TIERS.WEIGHTS, TIERS.SHINY, LEGENDS / LEGEND_NEEDS, the Ultra Beasts' worlds and "
    .. "WORLD_W's rarities. Ours: every other number, TIERS.LEGEND's rates, the worlds' other Pokemon" }

return U
