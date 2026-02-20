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

-- ── 🤝 TRUE TRADE TABLES & PROMPT ────────────────────────
local pendingTradeRequests = {}
local activeTrades = {}

local function applyTradePrompt(player, char)
	local head = char:WaitForChild("Head", 10)
	if not head then return end

	if head:FindFirstChild("GiftPrompt") then head.GiftPrompt:Destroy() end

	local tradePrompt = Instance.new("ProximityPrompt")
	tradePrompt.Name = "GiftPrompt" 
	tradePrompt.ActionText = "Trade"
	tradePrompt.ObjectText = player.DisplayName
	tradePrompt.HoldDuration = 0.5
	tradePrompt.MaxActivationDistance = 15
	tradePrompt.RequiresLineOfSight = false -- 👈 THIS BRINGS IT BACK!
	tradePrompt.Parent = head
	
	tradePrompt.Triggered:Connect(function(initiator)
		if initiator == player then return end
		
		-- Store the request 
		pendingTradeRequests[player.UserId] = initiator
		
		-- Ask the target if they want to trade
		if remotes.NotifyGiftIncoming then
			remotes.NotifyGiftIncoming:FireClient(player, initiator.Name, "Trade", initiator.UserId)
			remotes.NotifyPlayer:FireClient(initiator, "Trade request sent to " .. player.Name)
		end
	end)
end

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
		CollectionManager.rebuildPhysicalBackpack(player)
		createNameTag(player, char)

		-- ── 🎁 THE ONLY LINE YOU NEED HERE ──
		applyTradePrompt(player, char) 
		-- ───────────────────────────────────

		hum.Died:Connect(function()
            -- ... (rest of your death logic)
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
	
	-- 🧹 Clean up any pending trades they were involved in
	pendingTradeRequests[player.UserId] = nil 
	activeTrades[player.UserId] = nil
end)

-- ── 🎁 STRICT TRADE HANDSHAKE LOGIC ───────────────────────────
local pendingRequests = {} 


-- ── 🤝 TRUE TRADE BRAIN ───────────────────────────

-- ── 🤝 TRUE TRADE BRAIN ───────────────────────────

-- 1. THE RESPONSE (Accepting the Trade Request)
if remotes.HandleGiftResponse then
	remotes.HandleGiftResponse.OnServerEvent:Connect(function(player, accepted)
		local initiator = pendingTradeRequests[player.UserId]
		pendingTradeRequests[player.UserId] = nil
		if not initiator then return end
		
		if accepted then
			-- Open the inventory picker for BOTH players!
			remotes.OpenGiftUI:FireClient(initiator, player)
			remotes.OpenGiftUI:FireClient(player, initiator)
			
			-- Create a Live Trade Session
			local session = {
				PlayerA = initiator, ItemA = nil, ReadyA = false,
				PlayerB = player,    ItemB = nil, ReadyB = false
			}
			activeTrades[initiator.UserId] = session
			activeTrades[player.UserId] = session
		else
			remotes.NotifyPlayer:FireClient(initiator, player.Name .. " declined the trade.")
		end
	end)
end

-- 2. LOCK IN & SWAP (Both players pick their items)
if remotes.SendGift then
	remotes.SendGift.OnServerEvent:Connect(function(player, targetPlayer, itemIndex)
		local session = activeTrades[player.UserId]
		if not session then return end
		
		local bp = CollectionManager.getBackpack(player)
		if not bp or not bp[itemIndex] then return end
		
		-- Lock in the item
		if session.PlayerA == player then
			session.ItemA = itemIndex
			session.ReadyA = true
			remotes.NotifyPlayer:FireClient(session.PlayerB, player.Name .. " locked in an item!")
		elseif session.PlayerB == player then
			session.ItemB = itemIndex
			session.ReadyB = true
			remotes.NotifyPlayer:FireClient(session.PlayerA, player.Name .. " locked in an item!")
		end
		
		remotes.NotifyPlayer:FireClient(player, "Locked in! Waiting for partner...")
		
		-- ARE BOTH READY? SWAP!
		if session.ReadyA and session.ReadyB then
			local pA = session.PlayerA
			local pB = session.PlayerB
			local bpA = CollectionManager.getBackpack(pA)
			local bpB = CollectionManager.getBackpack(pB)
			
			local itemA = bpA[session.ItemA]
			local itemB = bpB[session.ItemB]
			
			if itemA and itemB then
				if CollectionManager.addToBackpack(pB, itemA.Name, itemA.Rarity, itemA.Level) and
				   CollectionManager.addToBackpack(pA, itemB.Name, itemB.Rarity, itemB.Level) then
					
					CollectionManager.removeFromBackpack(pA, session.ItemA)
					CollectionManager.removeFromBackpack(pB, session.ItemB)
					
					remotes.NotifyPlayer:FireClient(pA, "Trade Successful!")
					remotes.NotifyPlayer:FireClient(pB, "Trade Successful!")
				end
			end
			activeTrades[pA.UserId] = nil
			activeTrades[pB.UserId] = nil
		end
	end)
end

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
