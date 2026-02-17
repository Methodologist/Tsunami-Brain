--------------------------------------------------------------------------------
--  GameConfig  –  Shared configuration for Hallway Tsunami
--  Lives in ReplicatedStorage.Shared so both server and client can require it.
--  Wave movement is handled by a separate package — this file only covers
--  collection, bases, shops, VIP, and engagement systems.
--------------------------------------------------------------------------------

local GameConfig = {}

--------------------------------------------------------------------------------
--  Rarity tiers  (ascending order – index = power level)
--------------------------------------------------------------------------------
GameConfig.RARITIES = {
	"Common",
	"Rare",
	"Epic",
	"Legendary",
	"Mythical",
	"Secret",
	"Divine",
}

-- Quick-lookup: name → tier index
GameConfig.RARITY_INDEX = {}
for i, name in GameConfig.RARITIES do
	GameConfig.RARITY_INDEX[name] = i
end

--------------------------------------------------------------------------------
--  Sell values per rarity
--------------------------------------------------------------------------------
GameConfig.SELL_VALUES = {
	Common    = 10,
	Rare      = 25,
	Epic      = 75,
	Legendary = 200,
	Mythical  = 500,
	Secret    = 1500,
	Divine    = 5000,
}

--------------------------------------------------------------------------------
--  Brainrot spawns  (per-rarity zone in workspace.Map.floors)
--------------------------------------------------------------------------------
GameConfig.BRAINROT_FOLDER = "Brainrots"   -- ReplicatedStorage.Brainrots

GameConfig.SPAWN_COUNTS = {
	Common    = 10,
	Rare      = 8,
	Epic      = 6,
	Legendary = 4,
	Mythical  = 3,
	Secret    = 2,
	-- Divine has NO dedicated floor — it spawns on the Secret floor on a timer
}

GameConfig.BRAINROT_RESPAWN_DELAY = 8   -- seconds after pickup before a new one spawns
GameConfig.DIVINE_SPAWN_INTERVAL  = 900 -- 15 minutes between Divine spawns (on Secret floor)
GameConfig.MAX_BACKPACK           = 10 -- max brainrots a player can carry at once

--------------------------------------------------------------------------------
--  Bases
--------------------------------------------------------------------------------
GameConfig.MAX_PLAYERS     = 5
GameConfig.SLOTS_PER_BASE  = 30
GameConfig.SLOTS_PER_FLOOR = 10

-- In-game money cost to unlock each floor (floor 1 is always free)
GameConfig.FLOOR_COSTS = {
	[2] = 500,
	[3] = 2000,
}

--------------------------------------------------------------------------------
--  Speed Shop
--------------------------------------------------------------------------------
GameConfig.BASE_WALK_SPEED = 16  -- Roblox default

GameConfig.SPEED_LEVELS = {
	{ Cost = 100,  Boost = 2  },
	{ Cost = 250,  Boost = 4  },
	{ Cost = 500,  Boost = 6  },
	{ Cost = 1000, Boost = 10 },
	{ Cost = 2500, Boost = 16 },
}

--------------------------------------------------------------------------------
--  VIP
--------------------------------------------------------------------------------
GameConfig.VIP_SPEED_BOOST = 0.15  -- +15 % WalkSpeed while inside a safe zone
GameConfig.VIP_ZONE_RADIUS = 20    -- studs from each VIPWall centre

--------------------------------------------------------------------------------
--  Engagement
--------------------------------------------------------------------------------
GameConfig.TRENCH_CROWD_LIMIT = 3   -- players in one zone before pushing starts
GameConfig.TRENCH_PUSH_FORCE  = 50  -- magnitude of the anti-crowd impulse

-- Rarities that trigger a global server-wide popup
GameConfig.ALERT_RARITIES = { Secret = true, Divine = true }

--------------------------------------------------------------------------------
--  RemoteEvent names  (created at runtime by the server)
--------------------------------------------------------------------------------
GameConfig.REMOTES = {
	GlobalAlert    = "GlobalAlert",
	UpdateBackpack = "UpdateBackpack",
	UpdateCarried  = "UpdateCarried",
	FillAll        = "FillAll",
	SellAll        = "SellAll",
	BuySpeed       = "BuySpeed",
	NotifyPlayer   = "NotifyPlayer",
}

--------------------------------------------------------------------------------
--  DataStore
--------------------------------------------------------------------------------
GameConfig.DATA_STORE_NAME = "HallwayTsunami_v1"

return GameConfig
