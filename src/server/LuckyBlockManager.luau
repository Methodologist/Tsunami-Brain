--------------------------------------------------------------------------------
--  LuckyBlockManager
--  - Handles the 30min ON / 30min OFF hourly event.
--  - Spawns rarity-specific blocks in the designated floor zones.
--  - Gives players random items using the CollectionManager.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local LuckyBlockManager = {}

local GameConfig
local remotes
local collectionMgr

-- ── EVENT STATE ──
local EVENT_DURATION = 3 * 60  -- 3 minutes active
local COOLDOWN_DURATION = 17 * 60 -- 17 minutes waiting
local isEventActive = false
local activeBlocks = {}

-- ── ENCOURAGING MESSAGES ──
local ANNOUNCEMENTS = {
	"🍀 Lucky Blocks are still out there! Keep exploring!",
	"✨ Someone is going to find something amazing! Will it be you?",
	"🎁 The clock is ticking! Grab those Lucky Blocks!",
	"👀 Have you checked the highest tier zones yet? Good luck!",
	"🏃 Better be quick! The Lucky Block event ends soon!"
}

local RARITY_COLORS = {
	Common    = Color3.fromRGB(180, 180, 180),
	Uncommon  = Color3.fromRGB(85, 255, 127),
	Rare      = Color3.fromRGB(50, 150, 255),
	Epic      = Color3.fromRGB(180, 60, 255),
	Legendary = Color3.fromRGB(255, 170, 0),
	Mythical  = Color3.fromRGB(255, 50, 100),
	Secret    = Color3.fromRGB(255, 0, 0),
	Divine    = Color3.fromRGB(255, 215, 0),
}

-- ── HELPER: GET RANDOM ITEM BY RARITY ──
local function getRandomItemByRarity(rarityName)
	local folder = ReplicatedStorage:FindFirstChild("Brainrots") or ReplicatedStorage:FindFirstChild(GameConfig.BRAINROT_FOLDER)
	if not folder then return nil end
	
	local rarityFolder = folder:FindFirstChild(rarityName)
	if not rarityFolder then return nil end
	
	local items = rarityFolder:GetChildren()
	if #items == 0 then return nil end
	
	-- Pick a random item from the folder
	local randomChoice = items[math.random(1, #items)]
	return randomChoice.Name
end

-- ── SPAWN LOGIC ──
local function spawnBlockInZone(zonePart)
	local rarityName = zonePart.Name -- Assuming zone parts are named "Common", "Rare", etc.
	local color = RARITY_COLORS[rarityName] or Color3.fromRGB(255, 215, 0)
	
	-- 1. Create the physical block
	local block = Instance.new("Part")
	block.Name = "LuckyBlock_" .. rarityName
	block.Size = Vector3.new(5, 5, 5)
	block.Anchored = true
	block.CanCollide = false
	block.Material = Enum.Material.Neon
	block.Color = color
	
	-- Add a nice spinning effect
	local att = Instance.new("Attachment", block)
	local angularVelocity = Instance.new("AngularVelocity", block)
	angularVelocity.Attachment0 = att
	angularVelocity.AngularVelocity = Vector3.new(0, 2, 0)
	angularVelocity.MaxTorque = math.huge

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "RarityTag"
	billboard.Adornee = block
	billboard.Size = UDim2.new(7, 0, 2.5, 0) -- Scales nicely from a distance
	billboard.StudsOffset = Vector3.new(0, 6.0, 0) -- Floats right above the block
	billboard.MaxDistance = 150 -- They can see it from pretty far away!
	billboard.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Optional: Set AlwaysOnTop = true if you want them to see the text through walls!
	billboard.AlwaysOnTop = false 
	
	local rarityText = Instance.new("TextLabel")
	rarityText.Size = UDim2.new(2, 0, 2, 0)
	rarityText.BackgroundTransparency = 1
	rarityText.Text = "✨ " .. string.upper(rarityName) .. " LUCKY BOX ✨"
	rarityText.Font = Enum.Font.GothamBlack
	rarityText.TextScaled = true
	rarityText.TextColor3 = color -- Matches the block's rarity color perfectly
	
	-- Add a thick black outline so it pops against bright skies or walls
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Parent = rarityText
	
	rarityText.Parent = billboard
	billboard.Parent = block
	
	-- Calculate random position on the floor part
	local size = zonePart.Size
	local cf = zonePart.CFrame
	local rx = (math.random() - 0.5) * (size.X * 0.8) 
	local rz = (math.random() - 0.5) * (size.Z * 0.8)
	block.CFrame = cf * CFrame.new(rx, (size.Y / 2) + 2.5, rz) -- 🎯 CHANGED +2 TO +2.5
	
	-- Create Prompt
	local prompt = Instance.new("ProximityPrompt", block)
	prompt.ActionText = "Open Lucky Block"
	prompt.ObjectText = rarityName .. " Tier"
	prompt.HoldDuration = 1
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	
	-- 2. Open Logic with VFX!
	prompt.Triggered:Connect(function(player)
		prompt.Enabled = false

		local itemName = getRandomItemByRarity(rarityName)
		if itemName then
			local isShiny = math.random(1, 100) <= 10
			local isBig = math.random(1, 100) <= 50
			
			-- 🎯 GET THE TEMPLATE MODEL (Required for the Carry visual)
			local template = collectionMgr.getTemplate(rarityName, itemName)
			
			if not template then
				warn("🚨 [LuckyBlocks] Could not find template for " .. itemName)
				prompt.Enabled = true
				return
			end

			-- 🚀 CARRY SYSTEM: Put the item over the player's head
			-- Args: (player, name, rarity, model, mutation, isBig, isShiny)
			local success = collectionMgr.addToCarried(player, itemName, rarityName, template, "None", isBig, isShiny)

			if success then
				remotes.NotifyPlayer:FireClient(player, "📦 YOU ARE CARRYING: " .. itemName .. "!", color, 4)
				remotes.NotifyPlayer:FireClient(player, "🏃 Get to the Safezone to deposit it!", Color3.new(1,1,1), 3)

				-- 📢 GLOBAL BROADCAST FOR ULTRA RARES
				if rarityName == "Mythical" or rarityName == "Cosmic" or rarityName == "Secret" or rarityName == "Divine" then
					local variantText = ""
					if isShiny and isBig then variantText = "BIG ✨ SHINY "
					elseif isShiny then variantText = "✨ SHINY "
					elseif isBig then variantText = "BIG " end
					
					local hypeMsg = "🌟 " .. string.upper(player.Name) .. " IS CARRYING A " .. variantText .. string.upper(rarityName) .. " " .. string.upper(itemName) .. "!"
					remotes.NotifyPlayer:FireAllClients(hypeMsg, color, 6)
				end

				-- Remove from list so cleanup loop ignores it
				local idx = table.find(activeBlocks, block)
				if idx then table.remove(activeBlocks, idx) end
				prompt:Destroy()

				-- 💥 VFX LOGIC
				local particle = Instance.new("ParticleEmitter")
				particle.Color = ColorSequence.new(color)
				particle.Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 0)})
				particle.Texture = "rbxassetid://243660364"
				particle.Speed = NumberRange.new(25, 50)
				particle.Drag = 3
				particle.Lifetime = NumberRange.new(0.5, 1)
				particle.SpreadAngle = Vector2.new(180, 180)
				particle.Rate = 0
				particle.Parent = block

				-- 🎵 SOUNDS
				local popSound = Instance.new("Sound", workspace)
				popSound.SoundId = "rbxassetid://110001365430514"
				popSound.Volume = 1.5
				popSound:Play()
				game:GetService("Debris"):AddItem(popSound, 2)

				-- 🚀 ANIMATIONS
				local tJump = TweenService:Create(block, TweenInfo.new(0.15, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
					CFrame = block.CFrame * CFrame.new(0, 2, 0) * CFrame.Angles(0, math.rad(90), 0),
					Size = Vector3.new(3.5, 3.5, 3.5)
				})

				local tShrink = TweenService:Create(block, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
					CFrame = block.CFrame * CFrame.new(0, 3, 0) * CFrame.Angles(0, math.rad(360), 0),
					Size = Vector3.new(0, 0, 0)
				})

				tJump:Play()
				tJump.Completed:Wait()
				tShrink:Play()
				tShrink.Completed:Wait()

				particle:Emit(60)
				game:GetService("Debris"):AddItem(block, 2)
			else
				-- If Carry is full
				prompt.Enabled = true
				remotes.NotifyPlayer:FireClient(player, "✋ Your hands are full! Go to the Safezone!", Color3.fromRGB(255, 50, 50), 3)
			end
		end
	end)
	
	-- Store for cleanup later
	block.Parent = workspace
	table.insert(activeBlocks, block)
end

local function spawnLuckyBlocksGlobally()
	-- Clean up old blocks just in case
	for _, block in pairs(activeBlocks) do
		if block and block.Parent then block:Destroy() end
	end
	table.clear(activeBlocks)

	-- Find your floor zones (Update this path if your map structure is different!)
	local map = workspace:FindFirstChild("Map")
	local floors = map and (map:FindFirstChild("Floors") or map:FindFirstChild("floors"))
	
	if floors then
		for _, zonePart in pairs(floors:GetChildren()) do
			if zonePart:IsA("BasePart") then
				-- Spawn 3 blocks per zone (You can change this number!)
				for i = 1, 3 do
					spawnBlockInZone(zonePart)
				end
			end
		end
	end
end

local function replenishLuckyBlocks()
	local map = workspace:FindFirstChild("Map")
	local floors = map and (map:FindFirstChild("Floors") or map:FindFirstChild("floors"))
	
	if floors then
		for _, zonePart in pairs(floors:GetChildren()) do
			if zonePart:IsA("BasePart") then
				-- 1. Count how many blocks are currently alive in this specific zone
				local blocksInZone = 0
				for _, b in pairs(activeBlocks) do
					if b.Name == "LuckyBlock_" .. zonePart.Name then
						blocksInZone += 1
					end
				end

				-- 2. If players have opened some, spawn new ones to fill it back up to 3!
				if blocksInZone < 3 then
					for i = 1, (3 - blocksInZone) do
						spawnBlockInZone(zonePart)
					end
				end
			end
		end
	end
end

-- ── MAIN LOOP ──
local function startEventLoop()
	-- 📡 1. ROBUST VALUE CHECK: Don't create duplicates if they already exist
	local timerValue = ReplicatedStorage:FindFirstChild("LuckyBlockTimer")
	if not timerValue then
		timerValue = Instance.new("IntValue")
		timerValue.Name = "LuckyBlockTimer"
		timerValue.Parent = ReplicatedStorage
	end

	local activeValue = ReplicatedStorage:FindFirstChild("LuckyBlockActive")
	if not activeValue then
		activeValue = Instance.new("BoolValue")
		activeValue.Name = "LuckyBlockActive"
		activeValue.Parent = ReplicatedStorage
	end

	task.spawn(function()
		while true do
			-- 🟢 EVENT START
			isEventActive = true
			activeValue.Value = true
			
			-- 🛡️ PROTECTED CALL: If spawning blocks errors, the timer won't get stuck at 00:00
			local spawnSuccess, spawnErr = pcall(function()
				spawnLuckyBlocksGlobally()
			end)
			if not spawnSuccess then warn("🚨 LuckyBlock Spawn Error: " .. tostring(spawnErr)) end
			
			remotes.NotifyPlayer:FireAllClients("🌟 A LUCKY BLOCK EVENT HAS STARTED! Search the zones!", Color3.fromRGB(255, 215, 0), 6)
			
			-- ⏳ Active Countdown
			for timeLeft = EVENT_DURATION, 0, -1 do
				timerValue.Value = timeLeft
				
				-- 🔄 REPLENISH (Wrapped in pcall for safety)
				if timeLeft % 30 == 0 and timeLeft < EVENT_DURATION then
					pcall(replenishLuckyBlocks)
				end
				
				if timeLeft % 60 == 0 and timeLeft > 0 and timeLeft ~= EVENT_DURATION then
					local randomMsg = ANNOUNCEMENTS[math.random(1, #ANNOUNCEMENTS)]
					remotes.NotifyPlayer:FireAllClients(randomMsg, Color3.fromRGB(150, 255, 150), 4)
				end
				task.wait(1)
			end
			
			-- 🔴 EVENT END
			isEventActive = false
			activeValue.Value = false
			remotes.NotifyPlayer:FireAllClients(string.format("⏳ The Lucky Block event has ended! Next event in %d minutes.", math.floor(COOLDOWN_DURATION / 60)), Color3.fromRGB(255, 100, 100), 5)
			
			-- Cleanup
			for _, block in pairs(activeBlocks) do
				if block and block.Parent then block:Destroy() end
			end
			table.clear(activeBlocks)
			
			-- ⏳ Cooldown Countdown
			for timeLeft = COOLDOWN_DURATION, 0, -1 do
				timerValue.Value = timeLeft
				task.wait(1)
			end
		end
	end)
end

function LuckyBlockManager.init(config, remotesTable, collectionManager)
	GameConfig = config
	remotes = remotesTable
	collectionMgr = collectionManager
	
	startEventLoop()
end

return LuckyBlockManager