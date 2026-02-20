local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")

-- 🔗 Connect to your data
local BrainrotData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
local CollectionManager = require(ServerScriptService.Server.CollectionManager) 

local notifyRemote = ReplicatedStorage:FindFirstChild("NotifyPlayer", true)

-- ⚙️ Settings
local SPAWN_TIME = 15 * 60 -- Testing time! Change to 900 (15 mins) when done.
local isSpawned = false

-- 🗺️ Map Objects
local spawnPad = workspace:WaitForChild("DivineSpawnPad", 10)

-- 📡 NEW: This finds every CountdownBoard in the game
local allBoardLabels = {}
for _, item in pairs(workspace:GetDescendants()) do
	if item.Name == "CountdownBoard" then
		local label = item:FindFirstChild("TimeDisplay", true)
		if label then
			table.insert(allBoardLabels, label)
		end
	end
end

-- 🪄 Helper function to update all boards at the same time
local function updateAllBoards(text)
	for _, label in pairs(allBoardLabels) do
		label.Text = text
	end
end

local function formatTime(seconds)
	local m = math.floor(seconds / 60)
	local s = seconds % 60
	return string.format("%02d:%02d", m, s)
end

local function spawnDivine()
	if not spawnPad or isSpawned then return end

	-- 1. Grab all Divine names from data
	local divines = {}
	for name, _ in pairs(BrainrotData.DropWeights.Divine) do
		table.insert(divines, name)
	end
	
	-- 🎯 THIS WAS MISSING: Pick a random item from the list!
	if #divines == 0 then warn("❌ No Divine items found in data!") return end
	local chosenName = divines[math.random(1, #divines)]
	
	-- 2. Look in the Divine folder
	local folder = ReplicatedStorage:FindFirstChild("Brainrots")
	local divineFolder = folder and folder:FindFirstChild("Divine")
	local template = divineFolder and divineFolder:FindFirstChild(chosenName)
	
	if not template then warn("❌ Could not find model for: " .. chosenName) return end
	
	local divineModel = template:Clone()
	divineModel.Name = "Active_Divine"
	
	-- 🛑 THE FAILSAFE: Freeze all parts in place so it can't fall
	for _, part in pairs(divineModel:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
		end
	end
	
	-- Position it hovering above the pad
	if divineModel:IsA("Model") then
		divineModel:PivotTo(spawnPad.CFrame * CFrame.new(0, 3, 0))
	else
		divineModel.CFrame = spawnPad.CFrame * CFrame.new(0, 3, 0)
	end
	divineModel.Parent = workspace
	
	-- 3. Add a glowing beacon
	local highlight = Instance.new("Highlight")
	highlight.FillColor = Color3.fromRGB(255, 255, 255) -- Glowing White for Divine
	highlight.OutlineColor = Color3.new(1, 1, 1)
	highlight.Parent = divineModel

	-- 4. Create the Claim Prompt
	local promptPart = divineModel:FindFirstChild("HumanoidRootPart") or divineModel.PrimaryPart or divineModel:FindFirstChildWhichIsA("BasePart")
	if promptPart then
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Claim Divine!"
		prompt.ObjectText = chosenName
		prompt.HoldDuration = 1.5
		prompt.MaxActivationDistance = 10
		prompt.Parent = promptPart
		
		isSpawned = true
		
		prompt.Triggered:Connect(function(player)
			-- 🎒 Give to player as a "Divine" tier
			local success = CollectionManager.addToBackpack(player, chosenName, "Divine", 1)
			
			if success then
				if notifyRemote then
					notifyRemote:FireAllClients("🌟 " .. player.Name .. " claimed the Divine " .. chosenName .. "! 🌟")
				end
				divineModel:Destroy()
				isSpawned = false
			else
				if notifyRemote then
					notifyRemote:FireClient(player, "🎒 Backpack is full! Make space!")
				end
			end
		end)
	end
end

-- ⏳ The Main Loop
task.spawn(function()
	while true do
		-- Countdown phase
		for timeLeft = SPAWN_TIME, 0, -1 do
			-- Pause the timer if the item is currently waiting to be picked up
			while isSpawned do
				updateAllBoards("WAITING FOR CLAIM!")
				task.wait(1)
			end
			
			updateAllBoards("NEXT DIVINE IN: " .. formatTime(timeLeft))
			task.wait(1)
		end
		
		-- ... (Look for the Spawn phase section near the bottom)
		updateAllBoards("DIVINE SPAWNED!")
		
		-- 🔊 THE ALARM: Play the global sound
		local alarm = game:GetService("SoundService"):FindFirstChild("DivineAlarm")
		if alarm then alarm:Play() end
		
		if notifyRemote then
			notifyRemote:FireAllClients("⚠️ A DIVINE BRAINROT HAS SPAWNED BY THE WAVES! ⚠️")
		end
		
		spawnDivine()
	end
end)

return DivineSpawner