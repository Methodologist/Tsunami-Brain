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
	
	if #divines == 0 then warn("❌ No Divine items found in data!") return end
	local chosenName = divines[math.random(1, #divines)]
	
	-- 2. Look in the Divine folder
	local folder = ReplicatedStorage:FindFirstChild("Brainrots")
	local divineFolder = folder and folder:FindFirstChild("Divine")
	local template = divineFolder and divineFolder:FindFirstChild(chosenName)
	
	if not template then warn("❌ Could not find model for: " .. chosenName) return end
	
	local divineModel = template:Clone()
	divineModel.Name = "Active_Divine"

	-- 🎲 3. THE DICE ROLLS: Roll for Traits and Mutations!
	local isBig = math.random() <= 0.25 -- 25% chance for BIG
	local isShiny = math.random() <= 0.10 -- 10% chance for SHINY
	
	local rand = math.random()
	local cumulative = 0
	local chosenMutation = "None"

	for mutation, chance in pairs(BrainrotData.MutationDropChances) do
		cumulative += chance
		if rand <= cumulative then
			chosenMutation = mutation
			break
		end
	end

	-- ✨ 4. APPLY THE VISUALS TO THE HOVERING MODEL
	if isBig then
		if divineModel:IsA("Model") then divineModel:ScaleTo(divineModel:GetScale() * 1.5) else divineModel.Size *= 1.5 end
	end

	if isShiny then
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 255, 255)
		local p = divineModel:FindFirstChild("Handle") or divineModel.PrimaryPart or divineModel:FindFirstChildWhichIsA("BasePart", true)
		if p then sparkles.Parent = p end
	end

	if chosenMutation ~= "None" and BrainrotData.MutationApplyFunctions[chosenMutation] then
		BrainrotData.MutationApplyFunctions[chosenMutation](divineModel)
	end
	
	-- 🛑 THE FAILSAFE: Freeze all parts in place so it can't fall
	local anchorPart = divineModel:FindFirstChild("HumanoidRootPart") or divineModel.PrimaryPart or divineModel:FindFirstChildWhichIsA("BasePart")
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
	
	-- Add a glowing beacon
	local highlight = Instance.new("Highlight")
	highlight.FillColor = Color3.fromRGB(255, 255, 255)
	highlight.OutlineColor = Color3.new(1, 1, 1)
	highlight.Parent = divineModel

	-- 🏷️ GENERATE THE DISPLAY NAME
	local shinyTag = isShiny and "✨ " or ""
	local bigTag = isBig and "BIG " or ""
	local mutTag = (chosenMutation ~= "None") and ("[" .. string.upper(chosenMutation) .. "] ") or ""
	local fullDisplayName = shinyTag .. bigTag .. mutTag .. chosenName

	-- 📡 5. NEW: THE GLOBAL BEACON NAMETAG
	if anchorPart then
		local billboard = Instance.new("BillboardGui")
		billboard.Name = "GlobalDivineTag"
		billboard.Adornee = anchorPart
		billboard.Size = UDim2.new(0, 600, 0, 150) -- Massive size so the text doesn't squish
		billboard.StudsOffset = Vector3.new(0, 8, 0) -- Hover high above the item
		
		-- THE MAGIC SETTINGS:
		billboard.MaxDistance = math.huge -- Never fades away based on distance
		billboard.AlwaysOnTop = true -- Renders THROUGH walls, bases, and terrain!
		
		local nameLabel = Instance.new("TextLabel")
		nameLabel.Size = UDim2.new(1, 0, 1, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Text = "🌟 " .. fullDisplayName .. " 🌟\n(DIVINE)"
		nameLabel.Font = Enum.Font.GothamBlack
		nameLabel.TextScaled = true
		
		-- Color it based on mutation, otherwise default to bright gold
		if chosenMutation ~= "None" and BrainrotData.MutationColors[chosenMutation] then
			nameLabel.TextColor3 = BrainrotData.MutationColors[chosenMutation]
		else
			nameLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
		end
		
		-- Thick black outline makes it readable against the bright sky
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 4
		stroke.Color = Color3.new(0, 0, 0)
		stroke.Parent = nameLabel

		nameLabel.Parent = billboard
		billboard.Parent = divineModel
	end

	-- 6. Create the Claim Prompt
	if anchorPart then
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Claim Divine!"
		prompt.ObjectText = fullDisplayName
		prompt.HoldDuration = 1.5
		prompt.MaxActivationDistance = 10
		prompt.Parent = anchorPart
		
		isSpawned = true
		
		prompt.Triggered:Connect(function(player)
			-- 🚀 Give to player with ALL the rolled stats applied!
			local success = CollectionManager.addToCarried(
				player, 
				chosenName, 
				"Divine", 
				template, 
				chosenMutation, 
				isBig, 
				isShiny
			)
			
			if success then
				if notifyRemote then
					notifyRemote:FireAllClients("🌟 " .. string.upper(player.Name) .. " CLAIMED THE " .. string.upper(fullDisplayName) .. "! 🌟")
				end
				divineModel:Destroy()
				isSpawned = false
			else
				if notifyRemote then
					notifyRemote:FireClient(player, "✋ Your hands are full! Deposit your current item at the Safezone!")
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
				updateAllBoards("DIVINE SPAWNED!")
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