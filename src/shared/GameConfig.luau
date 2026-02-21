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
	"Uncommon",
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
--  Background Music  (asset IDs played in shuffled order on the client)
--------------------------------------------------------------------------------
GameConfig.MUSIC_IDS = {
	"rbxassetid://140461535677127",  -- Track 1

	"rbxassetid://134155913202459",  -- Track 3
	"rbxassetid://133054925243074",  -- Track 4
	"rbxassetid://126889157130640",  -- Track 5
}

GameConfig.MUSIC_DEFAULT_VOLUME = 0.5   -- 0‑1, starting volume

--------------------------------------------------------------------------------
--  Sell values per rarity
--------------------------------------------------------------------------------
GameConfig.SELL_VALUES = {
	Common    = 100,
	Uncommon  = 150,
	Rare      = 250,
	Epic      = 750,
	Legendary = 2000,
	Mythical  = 5000,
	Secret    = 15000,
	Divine    = 50000,
}

--------------------------------------------------------------------------------
--  Brainrot spawns  (per-rarity zone in workspace.Map.floors)
--------------------------------------------------------------------------------
GameConfig.BRAINROT_FOLDER = "Brainrots"   -- ReplicatedStorage.Brainrots

GameConfig.SPAWN_COUNTS = {
	Common    = 10,
	Uncommon  = 9,
	Rare      = 8,
	Epic      = 7,
	Legendary = 6,
	Mythical  = 5,
	Secret    = 4,
	-- Divine has NO dedicated floor — it spawns on the Secret floor on a timer
}

-- Inside GameConfig.luau
GameConfig.BRAINROT_RESPAWN_DELAY = 8   -- Missing!
GameConfig.DIVINE_SPAWN_INTERVAL  = 900 -- Missing!

GameConfig.MAX_INVENTORY = 50 -- Backpack limit (from base pickups & safezone drops)
GameConfig.MAX_BACKPACK  = 50 -- Safety fallback for older scripts
GameConfig.MAX_CARRY     = 1  -- Hands limit (wild pickups in the tsunami zone)

--------------------------------------------------------------------------------
--  Bases
--------------------------------------------------------------------------------
GameConfig.MAX_PLAYERS     = 10
GameConfig.SLOTS_PER_BASE  = 30
GameConfig.SLOTS_PER_FLOOR = 10

-- In-game money cost to unlock each floor (floor 1 is always free)
GameConfig.FLOOR_COSTS = {
    [2] = 50000,  -- Cost to unlock Floor 2
    [3] = 100000, -- Cost to unlock Floor 3
}

--------------------------------------------------------------------------------
--  Carry Shop
--------------------------------------------------------------------------------
GameConfig.CARRY_BASE_COST = 2000 
GameConfig.CARRY_BASE_COST = 500000
GameConfig.MAX_CARRY_LEVEL = 10 -- Prevents them from carrying 999 and lagging the server

--------------------------------------------------------------------------------
--  Speed Shop (Scalable Math System)
--------------------------------------------------------------------------------
GameConfig.BASE_WALK_SPEED = 18  -- Changed from 16 to match BaseManager
GameConfig.SPEED_BASE_COST = 800 -- Changed from 200 to match your UI
GameConfig.MAX_SPEED_LEVEL = 200 -- The absolute cap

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
	DropItem       = "DropItem",
	FillAll        = "FillAll",
	SellAll        = "SellAll",
	BuySpeed       = "BuySpeed",
	BuyCarry       = "BuyCarry",
	NotifyPlayer   = "NotifyPlayer",
    ShowMoneyPop   = "ShowMoneyPop", -- 👈 ADD THIS LINE
	SendNotification = "SendNotification",
	PromptYoink = "PromptYoink",

	OpenGiftUI     = "OpenGiftUI",   -- Opens the selector for the sender
    SendGift       = "SendGift",     -- Tells server to move the item
    TradeRequest   = "TradeRequest", -- Sends a "Player X wants to trade" popup
    HandleTrade    = "HandleTrade",  -- When a player clicks Accept/Decline on a request
    UpdateTrade    = "UpdateTrade",  -- Syncs the items shown in the trade window
    ConfirmTrade   = "ConfirmTrade", -- The final "Lock In" button
	NotifyGiftIncoming = "NotifyGiftIncoming",
	HandleGiftResponse = "HandleGiftResponse",
	RespondToGift = "RespondToGift",
	UpdateTrade = "UpdateTrade",
    
	BatSwingRemote = "BatSwingRemote",
    BatHitConfirm  = "BatHitConfirm",
    BatHitBindable = "BatHitBindable",
}

--------------------------------------------------------------------------------
--  DataStore
--------------------------------------------------------------------------------
GameConfig.DATA_STORE_NAME = "HallwayTsunami_v1"

return GameConfig

