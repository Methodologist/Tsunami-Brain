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
local assignments:   { [Player]: number }   = {}  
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
	local baseCost = math.max(50, rate)
	return math.floor(baseCost * math.pow(1.5, currentLevel))
end

local function calculateIncome(rate: number, currentLevel: number): number
	local baseIncome = math.max(1, rate * 0.1)
	return math.floor(baseIncome * currentLevel)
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

	local root = innerModel:FindFirstChild("Root")
	if root and root:FindFirstChild("TimerGui") then
		root.TimerGui.Enabled = false
	end

	clone.Parent = slotBase
	return clone
end

-- ── Save / Load ────────────────────────────────────────────────────────────────

function BaseManager.loadData(player: Player)
	local key = "PlayerData_" .. player.UserId
	local success, data = false, nil
	
	if dataStore then
		success, data = pcall(function() return dataStore:GetAsync(key) end)
	end

	if success and data then
		local fresh = deepCopy(DefaultData)
		for k, v in pairs(data) do fresh[k] = v end
		playerData[player] = fresh
	else
		playerData[player] = deepCopy(DefaultData)
	end
	
	if not playerData[player].OtherData.FloorsUnlocked then
		playerData[player].OtherData.FloorsUnlocked = 1
	end
	
	return playerData[player]
end

function BaseManager.saveData(player: Player)
	local pd = playerData[player]
	if not pd or not dataStore then return end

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

	local money   = Instance.new("IntValue")
	money.Name    = "Money"
	money.Value   = pd.leaderstats.Money
	money.Parent  = ls
end

function BaseManager.addMoney(player: Player, amount: number)
	local pd = playerData[player]
	if not pd then return end
	pd.leaderstats.Money += amount
	local m = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Money")
	if m then m.Value = pd.leaderstats.Money end
end

function BaseManager.spendMoney(player: Player, amount: number): boolean
	local pd = playerData[player]
	if not pd or pd.leaderstats.Money < amount then return false end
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

		local locked = floorNum > unlockedFloors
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

	BaseManager.applyFloorState(baseModel, pd.OtherData.FloorsUnlocked)

	local slots = getSlotParts(baseModel)
	for slotKey, info in pd.Brainrots.BrainrotsSlots do
		if info.Level > 0 and info.Brainrot ~= "" and slots[slotKey] then
			cloneBrainrotToSlot(info.Brainrot, info.Level, slots[slotKey].Base)
		end
	end

	if pd.Brainrots.BrainrotTools then
		for _, item in pd.Brainrots.BrainrotTools do
			collectionMgr.addToBackpack(player, item.Name, item.Rarity)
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
	for slotKey, slotInfo in slots do
		local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
		local isOccupied = slotData and slotData.Level > 0 and slotData.Brainrot ~= ""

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
			
			-- Real-time MoneyGui visual update!
			local moneyGui = slotInfo.Collect:FindFirstChild("MoneyGui")
			if moneyGui and moneyGui:FindFirstChild("Frame") and moneyGui.Frame:FindFirstChild("Money") then
				moneyGui.Enabled = isOccupied
				if isOccupied then
					moneyGui.Frame.Money.Text = "$" .. math.floor(slotData.Money or 0)
				end
			end
		end

		-- Upgrade (Text only update)
		if slotInfo.Upgrade then
			local upgP = getOrCreatePrompt(slotInfo.Upgrade, "UpgradePrompt", "Upgrade Level")
			upgP.Enabled = isOccupied
			if isOccupied then
				local rate = BrainrotData.GetRate(slotData.Brainrot, "None")
				local cost = calculateUpgradeCost(rate, slotData.Level)
				upgP.ObjectText = "Lvl " .. slotData.Level .. " -> $" .. cost
			end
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
		for slotKey, slotInfo in slots do
			
			-- 1. PLACE
			local placeP = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
			placeP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				
				local floor = slotFloor(slotInfo.Num)
				if floor > pd.OtherData.FloorsUnlocked then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Unlock Floor " .. floor .. " first!")
					return
				end

				local item = collectionMgr.removeHighestRarity(player)
				if not item then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "No brainrots in backpack!")
					return
				end

                local isReal = BrainrotData.GetCollectibleRarity(item.Name)
                if not isReal then
                    warn("[BaseManager] Blocked invalid item from being placed: " .. tostring(item.Name))
                    BaseManager._remotes.NotifyPlayer:FireClient(player, "Error: Invalid Item Name (" .. item.Name .. ")")
                    return
                end

				clearSlotVisual(slotInfo.Base)
				cloneBrainrotToSlot(item.Name, 1, slotInfo.Base)
				
				pd.Brainrots.BrainrotsSlots[slotKey] = { 
					Brainrot = item.Name, 
					Level = 1, 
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

				if collectionMgr.addToBackpack(player, slotData.Brainrot, rarity or "Common") then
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
					
					if slotData.Money > 0 then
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
					local cost = calculateUpgradeCost(rate, slotData.Level)
					
					if BaseManager.spendMoney(player, cost) then
						slotData.Level += 1
						
						local placed = slotInfo.Base:FindFirstChild("Placed_" .. slotData.Brainrot)
						local innerModel = placed and (placed:FindFirstChildWhichIsA("Model") or placed)
						local extents = innerModel and innerModel:FindFirstChild("ModelExtents")
						if extents and extents:FindFirstChild("StatsGui") and extents.StatsGui:FindFirstChild("Frame") then
							local frame = extents.StatsGui.Frame
							local newIncome = calculateIncome(rate, slotData.Level)
							
							if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. slotData.Level end
							if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. newIncome .. "/s" end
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

-- ── Overhead GUI ───────────────────────────────────────────────────────────────
local function updateOverhead(player: Player, incomePerSec: number)
	local char = player.Character
	if not char then return end
	local head = char:FindFirstChild("Head")
	if not head then return end

	local bgui = head:FindFirstChild("OverheadGui")
	if not bgui then
		bgui = Instance.new("BillboardGui")
		bgui.Name = "OverheadGui"
		bgui.Size = UDim2.new(5, 0, 2.5, 0)
		bgui.StudsOffset = Vector3.new(0, 3, 0)
		bgui.AlwaysOnTop = true

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Size = UDim2.new(1, 0, 0.4, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Text = player.DisplayName
		nameLabel.TextColor3 = Color3.new(1, 1, 1)
		nameLabel.TextScaled = true
		nameLabel.Font = Enum.Font.LuckiestGuy
		nameLabel.TextStrokeTransparency = 0
		nameLabel.Parent = bgui

		local incomeLabel = Instance.new("TextLabel")
		incomeLabel.Name = "Income"
		incomeLabel.Size = UDim2.new(1, 0, 0.5, 0)
		incomeLabel.Position = UDim2.new(0, 0, 0.4, 0)
		incomeLabel.BackgroundTransparency = 1
		incomeLabel.TextColor3 = Color3.fromRGB(85, 255, 85)
		incomeLabel.TextScaled = true
		incomeLabel.Font = Enum.Font.LuckiestGuy
		incomeLabel.TextStrokeTransparency = 0
		incomeLabel.Parent = bgui

		bgui.Parent = head
	end

	local incLabel = bgui:FindFirstChild("Income")
	if incLabel then
		if incomePerSec > 0 then
			incLabel.Text = "+$" .. tostring(math.floor(incomePerSec)) .. "/s"
		else
			incLabel.Text = ""
		end
	end
end

-- ── Passive Income Background Loop ─────────────────────────────────────────────
local function startIncomeLoop()
	task.spawn(function()
		while true do
			task.wait(3) -- Ticks every 3 seconds
			for _, player in Players:GetPlayers() do
				local pd = playerData[player]
				if not pd or not pd.Brainrots then continue end
				
				local baseNum = assignments[player]
				local baseModel = baseNum and getBaseModel(baseNum)
				local needsPromptUpdate = false
				local totalIncomePerSec = 0 -- Track total overhead display

				for slotKey, slotData in pairs(pd.Brainrots.BrainrotsSlots) do
					if slotData.Level > 0 and slotData.Brainrot ~= "" then
						if not BrainrotData.GetCollectibleRarity(slotData.Brainrot) then
							pd.Brainrots.BrainrotsSlots[slotKey] = { Brainrot = "", Level = 0, Money = 0 }
							if baseModel then
								local slotInfo = getSlotParts(baseModel)[slotKey]
								if slotInfo then clearSlotVisual(slotInfo.Base) end
							end
							needsPromptUpdate = true
							continue
						end

						local rate = BrainrotData.GetRate(slotData.Brainrot, "None")
						local incomePerSec = calculateIncome(rate, slotData.Level)
						
						totalIncomePerSec += incomePerSec
						slotData.Money += (incomePerSec * 3) -- Add 3 seconds worth of cash
						needsPromptUpdate = true
					end
				end

				-- Update the floating text above their head!
				updateOverhead(player, totalIncomePerSec)

				if needsPromptUpdate and baseModel then
					BaseManager.updateAllPrompts(baseModel, player)
				end
			end
		end
	end)
end

-- ── Init ───────────────────────────────────────────────────────────────────────

function BaseManager.init(config, remotes, collectionManager)
	GameConfig    = config
	collectionMgr = collectionManager
	BaseManager._remotes = remotes

	local ok, store = pcall(function() return DataStoreService:GetDataStore("HallwayData_V2") end)
	if ok then dataStore = store end

	startIncomeLoop()
end

function BaseManager.getAssignment(player) return assignments[player] end

return BaseManager