local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local MarketplaceService = game:GetService("MarketplaceService")

local BaseManager = require(game.ServerScriptService.Server.BaseManager)

local GameConfig -- injected in init
local VIPManager = {}

local VIP_GAMEPASS_ID = 1721528571 -- ⚠️ REPLACE THIS
local GROUP_WALLS = "VIP_Walls"
local GROUP_PLAYERS = "VIP_Players"

-- ── 1. Setup Physics Groups ────────────────────────────────────────────────────
local function setupPhysics()
	-- Create the groups if they don't exist
	pcall(function() PhysicsService:RegisterCollisionGroup(GROUP_WALLS) end)
	pcall(function() PhysicsService:RegisterCollisionGroup(GROUP_PLAYERS) end)

	-- The Magic Rule: VIP Players DO NOT collide with VIP Walls
	PhysicsService:CollisionGroupSetCollidable(GROUP_WALLS, GROUP_PLAYERS, false)
	
	-- Ensure normal players (Default) DO collide with walls
	PhysicsService:CollisionGroupSetCollidable(GROUP_WALLS, "Default", true)
end

-- ── 2. Assign Walls to the Group ───────────────────────────────────────────────
local function setupWalls()
	local folder = workspace:WaitForChild("VIPWalls", 10)
	if not folder then return end
	
	for _, part in folder:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = GROUP_WALLS
			part.Color = Color3.fromRGB(255, 0, 0) -- Default Red (Closed)
		end
	end
end

function VIPManager.checkVIP(player: Player)
	local isVIP = player:GetAttribute("IsVIP") == true

	-- 1. Check Premium
	if player.MembershipType == Enum.MembershipType.Premium then 
		isVIP = true 
	end
	
	-- 2. Check GamePass (Only if they aren't already VIP)
	if not isVIP then
		local success, hasPass = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, VIP_GAMEPASS_ID)
		end)
		if success and hasPass then isVIP = true end
	end

	-- 🛡️ 3. RACE CONDITION FIX: 
	-- BaseManager might have granted them the Free Promo while we were waiting for the GamePass check! 
	-- We must re-check the attribute right now to be 100% sure.
	if player:GetAttribute("IsVIP") == true then
		isVIP = true
	end

	-- 4. Set the final approved status
	player:SetAttribute("IsVIP", isVIP)
	
	-- 5. Give them the "VIP_Players" physics group
	if player.Character then
		for _, part in player.Character:GetDescendants() do
			if part:IsA("BasePart") then
				part.CollisionGroup = isVIP and GROUP_PLAYERS or "Default"
			end
		end
	end

	-- 👑 CROWN LOGIC STARTS HERE ──
	if isVIP and player.Character then
		local head = player.Character:FindFirstChild("Head")
		if head and not head:FindFirstChild("VIPCrown") then
			local crownTemplate = game.ServerStorage:FindFirstChild("VIPCrown")
			if crownTemplate then
				local crown = crownTemplate:Clone()
				crown.Name = "VIPCrown"
				crown.Adornee = head

				crown.StudsOffset = Vector3.new(0, -0.5, 0) -- Lower the 1.5 to move it further down

				crown.Parent = head
			end
		end
	end
end

-- ── Init ───────────────────────────────────────────────────────────────────────

function VIPManager.init(config, remotes, shopMgr)
	GameConfig = config
	VIPManager._shopMgr = shopMgr
	
	setupPhysics()
	setupWalls()
	
	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function()
			task.wait(0.5)
			VIPManager.checkVIP(player)
		end)
		VIPManager.checkVIP(player)

		-- 🛡️ SAFETY NET: Listen for BaseManager's delayed attribute change!
		player:GetAttributeChangedSignal("IsVIP"):Connect(function()
			if player:GetAttribute("IsVIP") == true then
				VIPManager.checkVIP(player)
			end
		end)
	end)

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		if passId == VIP_GAMEPASS_ID and wasPurchased then
			VIPManager.checkVIP(player)
		end
	end)

	-- ── ADD THE GIVER LOGIC (WITH COOLDOWN) ──
	local folder = workspace:WaitForChild("VIPWalls", 10)
	local giver = folder and folder:FindFirstChild("VIPGiver", true)
	local recentClaims = {} -- Temporary list to track who already touched it

	if giver and giver:IsA("BasePart") then
		giver.Touched:Connect(function(hit)
			local char = hit.Parent
			local player = Players:GetPlayerFromCharacter(char)
			
			-- Check VIP AND ensure they haven't claimed it in the last 60 seconds
			if player and player:GetAttribute("IsVIP") == true and not recentClaims[player] then
				recentClaims[player] = true
				
				-- ── THE FIX: Use BaseManager for Multiplier & UI ──
				local BaseManager = require(game.ServerScriptService.Server.BaseManager)
				if BaseManager then
					BaseManager.addMoney(player, 500) -- This becomes $1,000 for VIPs!
				end
				
				-- Give Tool (The Sigma Coil)
				local tool = game.ServerStorage:FindFirstChild("SigmaCoil")
				if tool and not player.Backpack:FindFirstChild(tool.Name) then
					tool:Clone().Parent = player.Backpack
				end

				-- Wait 60 seconds before they can claim again
				task.spawn(function()
					task.wait(60)
					recentClaims[player] = nil
				end)
			end
		end)
	end
end

-- ── Cleanup ────────────────────────────────────────────────────────────────────
function VIPManager.cleanup(player)
	-- The VIPManager doesn't store permanent server memory for players,
	-- so we just need this empty function to stop the Main Server script from crashing!
end

return VIPManager