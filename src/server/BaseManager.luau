--------------------------------------------------------------------------------
--  BaseManager
--  - Assigns bases and handles placing/picking up items.
--  - Integrates BrainrotData for value calculations.
--  - Displays StatsGui and accumulates passive income visually on the Collect part.
--------------------------------------------------------------------------------

local DataStoreService  = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local GameConfig      
local collectionMgr   
local dataStore       

-- Require your custom modules
local DefaultData  = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("Data"))
local BrainrotData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))

local BaseManager = {}

-- ── State ──────────────────────────────────────────────────────────────────────
local assignments:    { [Player]: number }   = {}  
local occupiedBases: { [number]: Player? }  = {}  
local playerData:    { [Player]: any }      = {}  

-- ── Workspace helpers ──────────────────────────────────────────────────────────

local function getBaseModel(baseNum: number): Model?
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("Bases")
	return bases and bases:FindFirstChild("Base" .. baseNum)
end

local function getSlotParts(baseModel: Model)
	local folder = baseModel:FindFirstChild("Slots") or baseModel:FindFirstChild("Slows")
	if not folder then return {} end

	local slots = {}
	for _, child in folder:GetChildren() do
		local num = tonumber(child.Name:match("%d+"))
		if not num then continue end
		
		local slotKey = "Slot" .. num 

		local basePart = child:FindFirstChild("Base")
		if not basePart then continue end

		slots[slotKey] = {
			Num     = num,
			Model   = child,
			Base    = basePart,
			Collect = child:FindFirstChild("Collect"),
			Upgrade = child:FindFirstChild("Upgrade"),
		}
	end
	return slots
end

local function slotFloor(slotNum: number): number
	return math.ceil(slotNum / GameConfig.SLOTS_PER_FLOOR)
end

-- ── Deep Copy Helper for Data ──────────────────────────────────────────────────
local function deepCopy(original)
	local copy = {}
	for k, v in pairs(original) do
		if type(v) == "table" then
			copy[k] = deepCopy(v)
		else
			copy[k] = v
		end
	end
	return copy
end

-- ── Economy Math Helpers ───────────────────────────────────────────────────────
local function calculateUpgradeCost(rate: number, currentLevel: number): number
	local baseCost = math.max(50, rate or 0)
	return math.floor(baseCost * math.pow(1.5, currentLevel or 1))
end

local function calculateIncome(rate: number, currentLevel: number): number
	local baseIncome = math.max(1, (rate or 0) * 0.1)
	return math.floor(baseIncome * (currentLevel or 1))
end

-- ── Visual helpers ─────────────────────────────────────────────────────────────

local function clearSlotVisual(slotBase: BasePart)
	for _, child in slotBase:GetChildren() do
		if child.Name:sub(1, 7) == "Placed_" then
			child:Destroy()
		end
	end
end

local function cloneBrainrotToSlot(name: string, level: number, slotBase: BasePart): Instance?
	local rarity = BrainrotData.GetCollectibleRarity(name)
	if not rarity then return nil end

	local folder = ReplicatedStorage:FindFirstChild(GameConfig.BRAINROT_FOLDER)
	local rarFolder = folder and folder:FindFirstChild(rarity)
	local template = rarFolder and rarFolder:FindFirstChild(name)
	if not template then return nil end

	local clone = template:Clone()
	clone.Name = "Placed_" .. name

	local pos = slotBase.CFrame * CFrame.new(0, slotBase.Size.Y / 2 + 1, 0)
	if clone:IsA("Model") then clone:PivotTo(pos) else clone.CFrame = pos end

	for _, p in clone:GetDescendants() do
		if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false end
	end
	if clone:IsA("BasePart") then clone.Anchored = true; clone.CanCollide = false end

	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone
	
	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		local statsGui = extents.StatsGui
		statsGui.Enabled = true
		
		local frame = statsGui:FindFirstChild("Frame")
		if frame then
			local rateBase = BrainrotData.GetRate(name, "None")
			local income = calculateIncome(rateBase, level)
			
			if frame:FindFirstChild("BrainrotName") then frame.BrainrotName.Text = name end
			if frame:FindFirstChild("Class") then frame.Class.Text = rarity end
			if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. level end
			if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. income .. "/s" end
			if frame:FindFirstChild("Mutation") then frame.Mutation.Text = "" end 
		end
	end

	-- Replace it with this bulletproof version:
	local timerGui = clone:FindFirstChild("TimerGui", true)
	if timerGui then 
		timerGui.Enabled = false 
	end

	clone.Parent = slotBase
	return clone
end

-- ── Save / Load ────────────────────────────────────────────────────────────────

function BaseManager.loadData(player: Player)
	local key = "PlayerData_" .. player.UserId

	if not dataStore then
		warn("[BaseManager] dataStore is nil — using default data for " .. player.Name .. ". Enable API Services in Game Settings!")
		playerData[player] = deepCopy(DefaultData)
		return playerData[player]
	end

	local success, data = pcall(function() return dataStore:GetAsync(key) end)

	if success and data then
		playerData[player] = data
	else
		if not success then
			warn("[BaseManager] GetAsync failed for " .. player.Name .. ": " .. tostring(data))
		end
		playerData[player] = deepCopy(DefaultData)
	end

	-- FORCE APPLY SPEED IMMEDIATELY AFTER LOAD
	task.defer(function()
		local ShopManager = require(game.ServerScriptService.Server.ShopManager)
		ShopManager.applySpeed(player)
	end)

	return playerData[player]
end

function BaseManager.saveData(player: Player)
	local pd = playerData[player]
	if not pd then return end
	if not dataStore then
		warn("[BaseManager] dataStore is nil — save skipped for " .. player.Name .. ". Enable API Services in Game Settings!")
		return
	end

	local currentBp = collectionMgr.getBackpack(player)
	if currentBp then pd.Brainrots.BrainrotTools = table.clone(currentBp) end

	local key = "PlayerData_" .. player.UserId
	local ok, err = pcall(function() dataStore:SetAsync(key, pd) end)
	if not ok then warn("[BaseManager] Save failed: " .. tostring(err)) end
end

function BaseManager.getData(player: Player)
	return playerData[player]
end

-- ── Money & Leaderstats ────────────────────────────────────────────────────────
function BaseManager.setupLeaderstats(player: Player)
	local pd = playerData[player]
	if not pd then return end

	local ls = Instance.new("Folder")
	ls.Name   = "leaderstats"
	ls.Parent = player

	local money    = Instance.new("IntValue")
	money.Name     = "Money"
	money.Value    = pd.leaderstats.Money or 0
	money.Parent   = ls
end

function BaseManager.addMoney(player: Player, amount: number)
	local pd = playerData[player]
	if not pd or not amount then return end 
	
	pd.leaderstats.Money += amount
	local m = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Money")
	if m then m.Value = pd.leaderstats.Money end
end

function BaseManager.spendMoney(player: Player, amount: number): boolean
	local pd = playerData[player]
	if not pd or not amount or not pd.leaderstats or not pd.leaderstats.Money then 
		return false 
	end
	
	if pd.leaderstats.Money < amount then return false end
	
	pd.leaderstats.Money -= amount
	local m = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Money")
	if m then m.Value = pd.leaderstats.Money end
	return true
end

-- ── Base assignment & Rebuilding ───────────────────────────────────────────────

function BaseManager.assignBase(player: Player): number?
	for i = 1, GameConfig.MAX_PLAYERS do
		if not occupiedBases[i] then
			occupiedBases[i] = player
			assignments[player] = i
			return i
		end
	end
	return nil
end

function BaseManager.releaseBase(player: Player)
	local num = assignments[player]
	if num then
		local baseModel = getBaseModel(num)
		if baseModel then
			for _, slot in getSlotParts(baseModel) do clearSlotVisual(slot.Base) end
		end
		occupiedBases[num] = nil
		assignments[player] = nil
	end
	playerData[player] = nil
end

function BaseManager.applyFloorState(baseModel: Model, unlockedFloors: number)
	local floorsFolder = baseModel:FindFirstChild("Floors")
	if not floorsFolder then return end

	for _, floorObj in floorsFolder:GetChildren() do
		local floorNum = tonumber(floorObj.Name:match("%d+"))
		if not floorNum or floorNum <= 1 then continue end

		-- FIX: Protect against nil floors
		local locked = floorNum > (unlockedFloors or 1)
		local function toggle(part: BasePart)
			part.Transparency = if locked then 1 else 0
			part.CanCollide   = not locked
		end

		if floorObj:IsA("BasePart") then toggle(floorObj) end
		for _, desc in floorObj:GetDescendants() do
			if desc:IsA("BasePart") then toggle(desc) end
		end
	end
end

function BaseManager.rebuildBase(player: Player)
	local num = assignments[player]
	local pd = playerData[player]
	if not num or not pd then return end
	
	local baseModel = getBaseModel(num)
	if not baseModel then return end

	BaseManager.applyFloorState(baseModel, pd.OtherData.FloorsUnlocked or 1)

	local slots = getSlotParts(baseModel)
	for slotKey, info in pairs(pd.Brainrots.BrainrotsSlots or {}) do
		-- FIX: Protect against nil levels
		if (info.Level or 0) > 0 and (info.Brainrot or "") ~= "" and slots[slotKey] then
			cloneBrainrotToSlot(info.Brainrot, info.Level, slots[slotKey].Base)
		end
	end

	if pd.Brainrots.BrainrotTools then
		for _, item in pairs(pd.Brainrots.BrainrotTools) do
			collectionMgr.addToBackpack(player, item.Name, item.Rarity, item.Level)
		end
	end

	BaseManager.updateAllPrompts(baseModel, player)
end

-- ── Slot prompt wiring & Mechanics ─────────────────────────────────────────────

local function getOrCreatePrompt(parent: BasePart, name: string, action: string): ProximityPrompt
	local p = parent:FindFirstChild(name)
	if not p then
		p = Instance.new("ProximityPrompt")
		p.Name = name
		p.ActionText = action
		p.HoldDuration = 0.5
		p.MaxActivationDistance = 8
		p.RequiresLineOfSight = false
		p.Parent = parent
	end
	return p
end

function BaseManager.updateAllPrompts(baseModel: Model, player: Player)
	local pd = playerData[player]
	if not pd then return end

	local slots = getSlotParts(baseModel)
	for slotKey, slotInfo in pairs(slots) do
		local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
		
		-- FIX: Protect against nil levels crashing the server
		local isOccupied = slotData and (slotData.Level or 0) > 0 and (slotData.Brainrot or "") ~= ""

		-- Place/Pickup
		local placeP  = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
		local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")
		placeP.ObjectText  = "Slot " .. slotInfo.Num
		pickupP.ObjectText = isOccupied and slotData.Brainrot or ""
		placeP.Enabled  = not isOccupied
		pickupP.Enabled = isOccupied

		-- Collect 
		if slotInfo.Collect then
			local colP = getOrCreatePrompt(slotInfo.Collect, "CollectPrompt", "Collect Money")
			colP.Enabled = isOccupied
			if isOccupied then colP.ObjectText = "Collect" end
			
			local moneyGui = slotInfo.Collect:FindFirstChild("MoneyGui")
			if moneyGui and moneyGui:FindFirstChild("Frame") and moneyGui.Frame:FindFirstChild("Money") then
				moneyGui.Enabled = isOccupied
				if isOccupied then
					moneyGui.Frame.Money.Text = "$" .. math.floor(slotData.Money or 0)
				end
			end
		end

		-- 4. UPGRADE 
		if slotInfo.Upgrade then
			local upgP = getOrCreatePrompt(slotInfo.Upgrade, "UpgradePrompt", "Upgrade Level")
			
			upgP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				local slotData = pd.Brainrots.BrainrotsSlots[slotKey]

				local rate = BrainrotData.GetRate(slotData.Brainrot, "None")
				if not rate then return end

				local cost = calculateUpgradeCost(rate, slotData.Level or 1)
				
				if not cost or type(cost) ~= "number" then return end
				
				if BaseManager.spendMoney(player, cost) then
					slotData.Level = (slotData.Level or 1) + 1
					
					-- ── FIX: RECURSIVE SEARCH FOR OVERHEAD UI ──
					local placed = slotInfo.Base:FindFirstChild("Placed_" .. slotData.Brainrot)
					if placed then
						-- The 'true' argument makes it search every layer inside the model!
						local statsGui = placed:FindFirstChild("StatsGui", true)
						
						if statsGui and statsGui:FindFirstChild("Frame") then
							local frame = statsGui.Frame
							local newIncome = calculateIncome(rate, slotData.Level)
							
							-- Update the TextLabels
							if frame:FindFirstChild("Level") then 
								frame.Level.Text = "Lv." .. slotData.Level 
							end
							if frame:FindFirstChild("Rate") then 
								frame.Rate.Text = "$" .. newIncome .. "/s" 
							end
							print("✅ [BaseManager] Overhead UI updated to " .. newIncome .. "/s")
						else
							warn("⚠️ [BaseManager] StatsGui not found in " .. placed.Name)
						end
					end
					-- ───────────────────────────────────────────

					BaseManager.updateAllPrompts(baseModel, player)
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Upgraded to Level " .. slotData.Level .. "!")
				else
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Need $" .. cost .. " to upgrade.")
				end
			end)
		end
	end

	-- ── FLOOR UNLOCK SECTION ──
	local unlockPart = baseModel:FindFirstChild("FloorUnlock")
	if unlockPart then
		local targetPart = if unlockPart:IsA("BasePart") then unlockPart else unlockPart:FindFirstChild("Sign") or unlockPart:FindFirstChildWhichIsA("BasePart", true)
		
		if not targetPart then return end

		local currentFloors = pd.OtherData.FloorsUnlocked or 1
		local nextFloor = currentFloors + 1
		local cost = GameConfig.FLOOR_COSTS[nextFloor]
		
		local prompt = getOrCreatePrompt(targetPart, "FloorPrompt", "Unlock Next Floor")
		if cost then
			prompt.Enabled = true
			prompt.ObjectText = "Floor " .. nextFloor .. " ($" .. cost .. ")"
		else
			prompt.Enabled = false 
			prompt.ObjectText = "Fully Upgraded"
		end
		
		if not unlockPart:GetAttribute("Connected") then
			unlockPart:SetAttribute("Connected", true)
			prompt.Triggered:Connect(function(p)
				if p == player then
					local SSS = game:GetService("ServerScriptService")
					local ServerFolder = SSS:WaitForChild("Server", 5)
					
					if ServerFolder then
						local UpgradeHandler = require(ServerFolder:WaitForChild("UpgradeHandler"))
						UpgradeHandler.buyNextFloor(player)
					end
				end
			end)
		end
	end
end

function BaseManager.connectSlotPrompts()
	local map = workspace:WaitForChild("Map", 10)
	local bases = map and map:WaitForChild("Bases", 10)
	if not bases then return end

	for i = 1, GameConfig.MAX_PLAYERS do
		local baseModel = bases:FindFirstChild("Base" .. i)
		if not baseModel then continue end

		local slots = getSlotParts(baseModel)
		for slotKey, slotInfo in pairs(slots) do
			
			-- 1. PLACE
			local placeP = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
			placeP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				
				local floor = slotFloor(slotInfo.Num)
				-- FIX: Safely check floors unlocked
				if floor > (pd.OtherData.FloorsUnlocked or 1) then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Unlock Floor " .. floor .. " first!")
					return
				end

				local item = collectionMgr.removeHighestRarity(player)

				if not item or item.Name == "" or item.Name == nil then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Error: Item has no name!")
					return
				end

				local rateCheck = BrainrotData.GetRate(item.Name, "None")
				if not rateCheck then
					warn("⚠️ [CRITICAL] Item '" .. tostring(item.Name) .. "' missing from BrainrotData.lua!")
					collectionMgr.addToBackpack(player, item.Name, item.Rarity)
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Error: Data missing. Item returned.")
					return
				end

				-- ... inside your PLACE trigger ...
				local isReal = BrainrotData.GetCollectibleRarity(item.Name)
				if not isReal then
					collectionMgr.addToBackpack(player, item.Name, item.Rarity, item.Level)
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Error: Invalid Item Rarity.")
					return
				end

				-- ── FIX: Read the saved level from the item ──
				local itemLevel = item.Level or 1

				clearSlotVisual(slotInfo.Base)
				cloneBrainrotToSlot(item.Name, itemLevel, slotInfo.Base)
				
				pd.Brainrots.BrainrotsSlots[slotKey] = { 
					Brainrot = item.Name, 
					Level = itemLevel, -- It now remembers!
					Money = 0 
				}
				BaseManager.updateAllPrompts(baseModel, player)
			end)

			-- 2. PICKUP
			local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")
			pickupP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
				
				local rarity = BrainrotData.GetCollectibleRarity(slotData.Brainrot)

				-- ── FIX: Pass the slotData.Level to the backpack ──
				if collectionMgr.addToBackpack(player, slotData.Brainrot, rarity or "Common", slotData.Level) then
					pd.Brainrots.BrainrotsSlots[slotKey] = { Brainrot = "", Level = 0, Money = 0 }
					clearSlotVisual(slotInfo.Base)
					BaseManager.updateAllPrompts(baseModel, player)
				else
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Backpack full!")
				end
			end)

			-- 3. COLLECT
			if slotInfo.Collect then
				local colP = getOrCreatePrompt(slotInfo.Collect, "CollectPrompt", "Collect Money")
				colP.Triggered:Connect(function(player)
					if assignments[player] ~= i then return end
					local pd = playerData[player]
					local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
					
					if slotData.Money and slotData.Money > 0 then
						local amt = math.floor(slotData.Money)
						BaseManager.addMoney(player, amt)
						slotData.Money = 0
						BaseManager.updateAllPrompts(baseModel, player)
						BaseManager._remotes.NotifyPlayer:FireClient(player, "Collected $" .. amt .. "!")
					end
				end)
			end

			-- 4. UPGRADE 
			if slotInfo.Upgrade then
				local upgP = getOrCreatePrompt(slotInfo.Upgrade, "UpgradePrompt", "Upgrade Level")
				
				upgP.Triggered:Connect(function(player)
					if assignments[player] ~= i then return end
					local pd = playerData[player]
					local slotData = pd.Brainrots.BrainrotsSlots[slotKey]

					local rate = BrainrotData.GetRate(slotData.Brainrot, "None")
					if not rate then return end

					local cost = calculateUpgradeCost(rate, slotData.Level or 1)
					
					if not cost or type(cost) ~= "number" then return end
					
					if BaseManager.spendMoney(player, cost) then
						slotData.Level = (slotData.Level or 1) + 1
						
						local placed = slotInfo.Base:FindFirstChild("Placed_" .. slotData.Brainrot)
						local innerModel = placed and (placed:FindFirstChildWhichIsA("Model") or placed)
						if innerModel then
							local extents = innerModel:FindFirstChild("ModelExtents")
							if extents and extents:FindFirstChild("StatsGui") then
								local frame = extents.StatsGui:FindFirstChild("Frame")
								local newIncome = calculateIncome(rate, slotData.Level)
								if frame then
									if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. slotData.Level end
									if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. newIncome .. "/s" end
								end
							end
						end

						BaseManager.updateAllPrompts(baseModel, player)
						BaseManager._remotes.NotifyPlayer:FireClient(player, "Upgraded to Level " .. slotData.Level .. "!")
					else
						BaseManager._remotes.NotifyPlayer:FireClient(player, "Need $" .. cost .. " to upgrade.")
					end
				end)
			end
		end
	end
end

-- ── Passive Income Background Loop ─────────────────────────────────────────────
local function startIncomeLoop()
	task.spawn(function()
		while true do
			task.wait(3)
			for _, player in pairs(Players:GetPlayers()) do
				local pd = playerData[player]
				if not pd or not pd.Brainrots then continue end
				
				local baseNum = assignments[player]
				local baseModel = baseNum and getBaseModel(baseNum)
				local needsPromptUpdate = false

				for slotKey, slotData in pairs(pd.Brainrots.BrainrotsSlots or {}) do
					-- FIX: Protect against nil levels in the income loop
					if (slotData.Level or 0) > 0 and (slotData.Brainrot or "") ~= "" then
						local rate = BrainrotData.GetRate(slotData.Brainrot, "None") or 0
						local incomePerSec = calculateIncome(rate, slotData.Level)
						slotData.Money = (slotData.Money or 0) + (incomePerSec * 3)
						needsPromptUpdate = true
					end
				end

				if needsPromptUpdate and baseModel then
					BaseManager.updateAllPrompts(baseModel, player)
				end
			end
		end
	end)
end

function BaseManager.unlockNextFloor(player: Player)
	local pd = playerData[player]
	local baseNum = assignments[player]
	if not pd or not baseNum then return 1 end

	-- Safely increment
	local current = pd.OtherData.FloorsUnlocked or 1
	pd.OtherData.FloorsUnlocked = current + 1
	
	local baseModel = getBaseModel(baseNum)
	if baseModel then
		BaseManager.applyFloorState(baseModel, pd.OtherData.FloorsUnlocked)
		
		-- RE-WIRE THE PROMPTS SO THE PRICE UPDATES
		-- We use a small delay so the visual changes finish first
		task.delay(0.1, function()
			BaseManager.updateAllPrompts(baseModel, player)
		end)
	end
	
	return pd.OtherData.FloorsUnlocked
end

-- ── Init ───────────────────────────────────────────────────────────────────────

function BaseManager.init(config, remotes, collectionManager)
	GameConfig    = config
	collectionMgr = collectionManager
	BaseManager._remotes = remotes

	local ok, store = pcall(function() return DataStoreService:GetDataStore(GameConfig.DATA_STORE_NAME) end)
	if ok then dataStore = store end

	startIncomeLoop()
end

function BaseManager.getAssignment(player) return assignments[player] end

return BaseManager