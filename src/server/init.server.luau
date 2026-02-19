--------------------------------------------------------------------------------
--  Hallway Tsunami  –  Main Server Script
--  Bootstraps every server-side module.
--  Wave movement is handled by a separate package and is NOT touched here.
--
--  Rojo:  init.server.luau  makes the "Server" folder itself a Script.
--         Sibling  .luau  files become child ModuleScripts of this script.
--------------------------------------------------------------------------------

-- In the main Server script (usually near the top)
local VIPManager = require(game.ServerScriptService.Server.VIPManager)

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ── Shared config ──────────────────────────────────────────────────────────────
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

-- ── Create RemoteEvents FIRST (Safely check for existing) ──────────────────────
local remoteFolder = ReplicatedStorage:FindFirstChild("Remotes")
if not remoteFolder then
	remoteFolder = Instance.new("Folder")
	remoteFolder.Name  = "Remotes"
	remoteFolder.Parent = ReplicatedStorage
end

local remotes = {}

for key, remoteName in pairs(GameConfig.REMOTES) do
	local r = remoteFolder:FindFirstChild(remoteName)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name   = remoteName
		r.Parent = remoteFolder
	end
	remotes[remoteName] = r
	remotes[key] = r
end

print("[HallwayTsunami] " .. #(remoteFolder:GetChildren()) .. " RemoteEvents mapped in ReplicatedStorage.Remotes")

-- ── Overhead Name Tag Function ─────────────────────────────────────────────────
local function createNameTag(player: Player, char: Model)
	local head = char:WaitForChild("Head", 5)
	if not head then return end

	-- Prevent duplicates
	if head:FindFirstChild("PlayerNameTag") then return end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "PlayerNameTag"
	billboard.Adornee = head
	billboard.Size = UDim2.new(0, 200, 0, 40)
	billboard.StudsOffset = Vector3.new(0, 2.5, 0) -- Floats nicely above the head
	billboard.MaxDistance = 150 -- Hides if you are too far away
	billboard.ResetOnSpawn = false
	billboard.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local textLabel = Instance.new("TextLabel")
	textLabel.Size = UDim2.new(1, 0, 1, 0)
	textLabel.BackgroundTransparency = 1
	textLabel.Text = player.DisplayName -- Uses their Display Name instead of Username
	textLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	textLabel.TextStrokeTransparency = 0.2 -- Gives it a nice dark outline to read against bright skies
	textLabel.TextScaled = true
	textLabel.Font = Enum.Font.GothamBold
	textLabel.Parent = billboard

	billboard.Parent = head
end
-- ───────────────────────────────────────────────────────────────────────────────

-- ── Server modules (children of this Script because of init.server.luau) ───────
-- ... (Keep the rest of your script exactly the same from here down!)

-- ── Server modules (children of this Script because of init.server.luau) ───────
local CollectionManager = require(script:WaitForChild("CollectionManager"))
local BaseManager       = require(script:WaitForChild("BaseManager"))
local UpgradeHandler    = require(script:WaitForChild("UpgradeHandler"))
local ShopManager       = require(script:WaitForChild("ShopManager"))
local VIPManager        = require(script:WaitForChild("VIPManager"))
local EngagementManager = require(script:WaitForChild("EngagementManager"))

-- ── Init modules (order matters: dependencies first) ───────────────────────────
CollectionManager.init(GameConfig, remotes, BaseManager)
BaseManager.init(GameConfig, remotes, CollectionManager)
UpgradeHandler.init(GameConfig, remotes, BaseManager)
ShopManager.init(GameConfig, remotes, BaseManager, CollectionManager)
VIPManager.init(GameConfig, remotes, ShopManager)
EngagementManager.init(GameConfig)

-- Connect slot prompts AFTER all modules are initialised
BaseManager.connectSlotPrompts()

-- Spawn brainrot pickups across the rarity floor zones
CollectionManager.spawnAllPickups()

-- ── Player lifecycle ───────────────────────────────────────────────────────────
local AUTO_SAVE_INTERVAL = 60

Players.PlayerAdded:Connect(function(player)
	-- 1. Load persisted data & assign a base (pcall-protected so initPlayer always runs)
	local baseNum
	local loadOk, loadErr = pcall(function()
		BaseManager.loadData(player)
		baseNum = BaseManager.assignBase(player)
	end)
	if not loadOk then
		warn("[HallwayTsunami] loadData/assignBase failed for " .. player.Name .. ": " .. tostring(loadErr))
	end

	-- 2. Leaderstats (uses saved Money value)
	pcall(BaseManager.setupLeaderstats, player)

	-- 3. Collection backpack (empty on join — carried items don't persist)
	-- MUST run even if steps above fail, otherwise pickups silently break
	CollectionManager.initPlayer(player)

	-- 4. Rebuild base slots / floor state from save
	if baseNum then
		BaseManager.rebuildBase(player)
	end

	-- 5. Every (re)spawn → apply speed + hook death
	player.CharacterAdded:Connect(function(char)
		local hum = char:WaitForChild("Humanoid", 5)
		if not hum then return end
		
		task.wait(0.1)
		ShopManager.applySpeed(player)
		
		-- Re-give physical tools (Roblox destroys Backpack on respawn)
		CollectionManager.rebuildPhysicalBackpack(player)

		-- ── NEW: Apply the name tag ──
		createNameTag(player, char)
		-- ─────────────────────────────

		hum.Died:Connect(function()
			-- 1. Get the items
			local carried = CollectionManager.getCarried(player)
			
			if carried and #carried > 0 then
				local lost = #carried
				
				-- 2. Check if the function exists before calling it
				if CollectionManager.clearCarried then
					CollectionManager.clearCarried(player)
					warn("💀 [Server] " .. player.Name .. " died. Carried items wiped.")
				else
					warn("🚨 [ERROR] CollectionManager.clearCarried is MISSING from the module!")
					-- Emergency manual wipe if the function is missing
					CollectionManager.getCarried(player) -- Accessing to clear
					-- (We'd need a direct reference to the table to do a manual wipe here)
				end
				
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(
						player,
						"You died! Lost " .. lost .. " brainrot(s)!"
					)
				end
			end
		end)
	end)

	-- 6. Send initial backpack state to client
	CollectionManager.sendBackpackUpdate(player)

	-- 7. Welcome message
	if baseNum and remotes.NotifyPlayer then
		remotes.NotifyPlayer:FireClient(player, "Welcome! You've been assigned to Base " .. baseNum)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	BaseManager.saveData(player)
	BaseManager.releaseBase(player)
	CollectionManager.clearBackpack(player)
	VIPManager.cleanup(player)
end)

-- ── Auto-save loop ─────────────────────────────────────────────────────────────
task.spawn(function()
	while true do
		task.wait(AUTO_SAVE_INTERVAL)
		for _, player in Players:GetPlayers() do
			task.spawn(function()
				BaseManager.saveData(player)
			end)
		end
	end
end)

-- Save all on server shutdown
game:BindToClose(function()
	for _, player in Players:GetPlayers() do
		BaseManager.saveData(player)
	end
end)

print("[HallwayTsunami] Server loaded – all modules initialised.")
