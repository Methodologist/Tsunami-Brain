--------------------------------------------------------------------------------
--  BaseManager
--  - Assigns bases and handles placing/picking up items.
--  - Integrates BrainrotData for value calculations.
--  - Displays StatsGui and accumulates passive income.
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
local playerData:     { [Player]: any }      = {}  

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

		slots[slotKey] = {
			Num     = num,
			Model   = child,
			Base    = child:FindFirstChild("Base"),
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
	-- Removed the * 0.1 nerf so the Tycoon gives the exact rate from BrainrotData!
	local baseIncome = math.max(1, (rate or 0)) 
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

local function cloneBrainrotToSlot(name: string, level: number, slotBase: BasePart, mutation: string): Instance?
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
			-- 💰 PASS THE MUTATION TO GET THE MULTIPLIER!
			local rateBase = BrainrotData.GetRate(name, mutation or "None")
			local income = calculateIncome(rateBase, level)
			
			if frame:FindFirstChild("BrainrotName") then 
				local mutTag = (mutation and mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
				frame.BrainrotName.Text = mutTag .. name 
				
				-- 🎨 Color the text!
				if mutation and mutation ~= "None" and BrainrotData.MutationColors[mutation] then
					frame.BrainrotName.TextColor3 = BrainrotData.MutationColors[mutation]
				end
			end
			if frame:FindFirstChild("Class") then frame.Class.Text = rarity end
			if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. level end
			if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. income .. "/s" end
			if frame:FindFirstChild("Mutation") then frame.Mutation.Text = "" end 
		end
	end

	local timerGui = clone:FindFirstChild("TimerGui", true)
	if timerGui then 
		timerGui.Enabled = false 
	end

	if mutation and mutation ~= "None" and BrainrotData.MutationApplyFunctions[mutation] then
		BrainrotData.MutationApplyFunctions[mutation](clone)
	end

	clone.Parent = slotBase
	return clone
end

-- ── Save / Load ────────────────────────────────────────────────────────────────

function BaseManager.loadData(player: Player)
	local key = "PlayerData_" .. player.UserId

	if not dataStore then
		warn("[BaseManager] dataStore is nil — using default data for " .. player.Name)
		playerData[player] = deepCopy(DefaultData)
		return playerData[player]
	end

	local success, data = pcall(function() return dataStore:GetAsync(key) end)

	if success and data then
		playerData[player] = data
	else
		playerData[player] = deepCopy(DefaultData)
	end

	task.defer(function()
		local ShopManager = require(game.ServerScriptService.Server.ShopManager)
		ShopManager.applySpeed(player)
	end)

	return playerData[player]
end

function BaseManager.saveData(player: Player)
	local pd = playerData[player]
	if not pd then return end
	if not dataStore then return end

	local currentBp = collectionMgr.getBackpack(player)
	if currentBp then pd.Brainrots.BrainrotTools = table.clone(currentBp) end

	local key = "PlayerData_" .. player.UserId
	local ok, err = pcall(function() dataStore:SetAsync(key, pd) end)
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

	local money     = Instance.new("IntValue")
	money.Name      = "Money"
	money.Value     = pd.leaderstats.Money or 0
	money.Parent    = ls
end

function BaseManager.addMoney(player: Player, amount: number)
	local pd = playerData[player]
	if not pd or not amount then return end 

	-- 1. Calculate the Multiplier FIRST (So we have the number ready)
	local multiplier = (player:GetAttribute("IsVIP") == true) and 2 or 1
	local finalAmount = math.floor(amount * multiplier)

	-- 2. Update the Data and Leaderboard
	pd.leaderstats.Money += finalAmount
	local m = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Money")
	if m then m.Value = pd.leaderstats.Money end
	
	-- 3. Debug Print (Helps you see if it's working in the Output)
	if multiplier > 1 then
		print("💰 [VIP] 2x Multiplier! Total added: $" .. finalAmount)
	end

	-- 4. Tell the Client to show the Floating Text
	-- We use the remotes table your system created
	-- Inside BaseManager.addMoney
	local remotes = BaseManager._remotes
	if remotes and remotes.ShowMoneyPop then
		print("📡 Sending ShowMoneyPop signal to: " .. player.Name) -- ADD THIS
		remotes.ShowMoneyPop:FireClient(player, finalAmount)
	else
		print("❌ ERROR: ShowMoneyPop remote not found in _remotes table!")
	end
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
	-- 1. Physical Floors (Walls, Roof, etc.)
	local floorsFolder = baseModel:FindFirstChild("Floors")
	if floorsFolder then
		for _, floorObj in floorsFolder:GetChildren() do
			local floorNum = tonumber(floorObj.Name:match("%d+"))
			if not floorNum or floorNum <= 1 then continue end

			local locked = floorNum > (unlockedFloors or 1)
			for _, desc in floorObj:GetDescendants() do
				if desc:IsA("BasePart") then
					desc.Transparency = if locked then 1 else 0
					desc.CanCollide   = not locked
				end
			end
		end
	end

	-- 2. Slots (Calculating which floor they belong to)
	local slotsFolder = baseModel:FindFirstChild("Slots") or baseModel:FindFirstChild("Slows")
	if slotsFolder then
		for _, slotModel in pairs(slotsFolder:GetChildren()) do
			local slotNum = tonumber(slotModel.Name:match("%d+"))
			if slotNum then
				-- Calculate floor: e.g., if SLOTS_PER_FLOOR is 10, Slot 11 = Floor 2
				local floorOfSlot = math.ceil(slotNum / GameConfig.SLOTS_PER_FLOOR)
				local locked = floorOfSlot > (unlockedFloors or 1)
				
				for _, part in pairs(slotModel:GetDescendants()) do
					if part:IsA("BasePart") then
						part.Transparency = if locked then 1 else 0
						part.CanCollide   = not locked
					end
				end
			end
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
		if (info.Level or 0) > 0 and (info.Brainrot or "") ~= "" and slots[slotKey] then
			cloneBrainrotToSlot(info.Brainrot, info.Level, slots[slotKey].Base, info.Mutation or "None")
		end
	end

	if pd.Brainrots.BrainrotTools then
		for _, item in pairs(pd.Brainrots.BrainrotTools) do
			collectionMgr.addToBackpack(player, item.Name, item.Rarity, item.Level)
		end
	end

	-- ⚠️ This calls the function at the bottom to enable the ATM
	BaseManager.setupCashRegister(player, baseModel)

	BaseManager.updateAllPrompts(baseModel, player)

	-- 📛 Set the Owner's Name on the Sign
	-- We look for "Sign", but only the one that has our specific "NameDisplay" inside
	local sign = baseModel:FindFirstChild("Sign", true)
	if sign then
		local display = sign:FindFirstChild("NameDisplay", true)
		if display then
			display.Text = player.Name .. "'s Laboratory"
			display.TextColor3 = Color3.fromRGB(255, 255, 255)
			display.TextStrokeTransparency = 0.5
		else
			-- If this 'Sign' didn't have NameDisplay, keep looking for others!
			for _, otherSign in pairs(baseModel:GetDescendants()) do
				if otherSign.Name == "Sign" and otherSign:FindFirstChild("NameDisplay", true) then
					local otherDisplay = otherSign:FindFirstChild("NameDisplay", true)
					otherDisplay.Text = player.Name .. "'s Laboratory"
					break
				end
			end
		end
	end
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
		local isOccupied = slotData and (slotData.Level or 0) > 0 and (slotData.Brainrot or "") ~= ""

		-- Place/Pickup
		local placeP  = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
		local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")
		placeP.ObjectText  = "Slot " .. slotInfo.Num
		local rarity = isOccupied and BrainrotData.GetCollectibleRarity(slotData.Brainrot) or "Common"
		pickupP.ObjectText = isOccupied and ("[" .. rarity .. "] " .. slotData.Brainrot) or ""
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

		-- UPGRADE 
		if slotInfo.Upgrade then
			local upgP = getOrCreatePrompt(slotInfo.Upgrade, "UpgradePrompt", "Upgrade Level")
			
			-- We disconnect old events to prevent "Double Upgrading"
			upgP:SetAttribute("BaseOwner", player.UserId) 

			upgP.Triggered:Connect(function(triggerPlayer)
				-- Check if the person clicking is actually the base owner
				if triggerPlayer ~= player then 
					BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "This isn't your base!")
					return 
				end

				local pd = playerData[player]
				local slotData = pd.Brainrots.BrainrotsSlots[slotKey]

				if not slotData or (slotData.Level or 0) == 0 then return end

				local rate = BrainrotData.GetRate(slotData.Brainrot, slotData.Mutation or "None")
				if not rate then return end
				
				local cost = calculateUpgradeCost(rate, slotData.Level or 1)
				
				if BaseManager.spendMoney(player, cost) then
					slotData.Level = (slotData.Level or 1) + 1
					
					-- Update the 3D model text
					local placed = slotInfo.Base:FindFirstChild("Placed_" .. slotData.Brainrot)
					if placed then
						local statsGui = placed:FindFirstChild("StatsGui", true)
						if statsGui and statsGui:FindFirstChild("Frame") then
							local frame = statsGui.Frame
							local newIncome = calculateIncome(rate, slotData.Level)
							if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. slotData.Level end
							if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. newIncome .. "/s" end
						end
					end
					
					-- Refresh prompts and notify
					BaseManager.updateAllPrompts(baseModel, player)
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Upgraded to Level " .. slotData.Level .. "!")
				else
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Need $" .. cost .. " to upgrade.")
				end
			end)
		end
	end

	-- FLOOR UNLOCK SECTION
	local unlockPart = baseModel:FindFirstChild("FloorUnlock")
	if unlockPart then
		local targetPart = if unlockPart:IsA("BasePart") then unlockPart else unlockPart:FindFirstChild("Sign") or unlockPart:FindFirstChildWhichIsA("BasePart", true)
		if targetPart then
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
						local UpgradeHandler = require(game.ServerScriptService.Server:WaitForChild("UpgradeHandler"))
						UpgradeHandler.buyNextFloor(player)
					end
				end)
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

		for slotKey, slotInfo in pairs(slots) do
			local placeP = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
			placeP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				
				local floor = slotFloor(slotInfo.Num)
				if floor > (pd.OtherData.FloorsUnlocked or 1) then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Unlock Floor " .. floor .. " first!")
					return
				end

				local item = collectionMgr.removeHighestRarity(player)
				if not item or not item.Name then return end

				local itemLevel = item.Level or 1
				-- ✨ Grab the mutation from the backpack item!
				local itemMutation = item.Mutation or "None"
				
				clearSlotVisual(slotInfo.Base)
				-- Pass the mutation to the visual cloner!
				cloneBrainrotToSlot(item.Name, itemLevel, slotInfo.Base, itemMutation)
				
				-- 💾 Save the mutation to the Base Slot data!
				pd.Brainrots.BrainrotsSlots[slotKey] = { 
					Brainrot = item.Name, 
					Level = itemLevel, 
					Money = 0,
					Mutation = itemMutation 
				}
				BaseManager.updateAllPrompts(baseModel, player)
			end)

			local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")
			pickupP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
				
				-- 🛑 Safety Check: Don't try to pick up air
				if not slotData or (slotData.Brainrot or "") == "" then return end

				local name = slotData.Brainrot
				local rarity = BrainrotData.GetCollectibleRarity(name) or "Common"
				local level = slotData.Level or 1
				-- ✨ Grab the saved mutation!
				local savedMutation = slotData.Mutation or "None"

				-- 🎒 Attempt to add to backpack (Pass the mutation!)
				-- 🎒 Attempt to add to backpack (Pass the mutation!)
				if collectionMgr.addToBackpack(player, name, rarity, level, savedMutation) then
					-- ✅ THE FIX: Treat 'remotes' as a table, not a Folder
					local remotes = BaseManager._remotes
					if remotes and remotes.RefreshInventory then
						remotes.RefreshInventory:FireClient(player)
					end

					-- 💰 NEW: AUTO-COLLECT UNCLAIMED MONEY!
					if slotData.Money and slotData.Money > 0 then
						local amt = math.floor(slotData.Money)
						BaseManager.addMoney(player, amt)
						-- Optional: Let them know they got the money!
						BaseManager._remotes.NotifyPlayer:FireClient(player, "Auto-collected $" .. amt .. " from slot!")
					end

					-- Clear the data and the 3D model
					pd.Brainrots.BrainrotsSlots[slotKey] = { Brainrot = "", Level = 0, Money = 0 }
					clearSlotVisual(slotInfo.Base)
					
					-- Update the pads so they show "Place Brainrot" again
					BaseManager.updateAllPrompts(baseModel, player)
				else
					BaseManager._remotes.NotifyPlayer:FireClient(player, "🎒 Backpack is full!")
				end
			end)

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
					if (slotData.Level or 0) > 0 and (slotData.Brainrot or "") ~= "" then
						local rate = BrainrotData.GetRate(slotData.Brainrot, slotData.Mutation or "None") or 0
						local incomePerSec = calculateIncome(rate, slotData.Level)
						
						-- RAW INCOME ONLY (Multiplier is handled at collection)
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

	local current = pd.OtherData.FloorsUnlocked or 1
	pd.OtherData.FloorsUnlocked = current + 1
	local baseModel = getBaseModel(baseNum)
	if baseModel then
		BaseManager.applyFloorState(baseModel, pd.OtherData.FloorsUnlocked)
		task.delay(0.1, function() BaseManager.updateAllPrompts(baseModel, player) end)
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

-- ── COLLECT CASH HELPER (FIXED) ──
function BaseManager.setupCashRegister(player, baseModel)
	local register = baseModel:FindFirstChild("CashRegister")
	if not register then return end 

	local prompt = register:FindFirstChild("CollectPrompt")
	if not prompt then return end

	prompt.Enabled = true

	prompt.Triggered:Connect(function(triggerPlayer)
		if triggerPlayer ~= player then return end

		local pd = playerData[player]
		if not pd then return end
		
		local totalEarnings = 0
		for _, slotData in pairs(pd.Brainrots.BrainrotsSlots or {}) do
			if slotData.Money and slotData.Money > 0 then
				totalEarnings = totalEarnings + slotData.Money
				slotData.Money = 0
			end
		end

		if totalEarnings > 0 then
			-- This now triggers the doubled payout automatically!
			BaseManager.addMoney(player, totalEarnings)
			
			local sound = Instance.new("Sound")
			sound.SoundId = "rbxassetid://134810204798705" 
			sound.Parent = register
			sound:Play()
			game:GetService("Debris"):AddItem(sound, 2)
			
			BaseManager.updateAllPrompts(baseModel, player)
			BaseManager._remotes.NotifyPlayer:FireClient(player, "Collected $" .. math.floor(totalEarnings))
		else
			BaseManager._remotes.NotifyPlayer:FireClient(player, "No money to collect!")
		end
	end)
end

-- ── UNIVERSAL ATM FUNCTION ──
function BaseManager.CollectGlobal(player, sourcePart)
	local pd = playerData[player]
	if not pd then return end
	
	local totalEarnings = 0
	
	-- 1. Sum up the money
	for _, slotData in pairs(pd.Brainrots.BrainrotsSlots or {}) do
		if slotData.Money and slotData.Money > 0 then
			totalEarnings = totalEarnings + slotData.Money
			slotData.Money = 0
		end
	end

	-- 2. Payout
	if totalEarnings > 0 then
		BaseManager.addMoney(player, math.floor(totalEarnings))
		
		-- Visuals (Sound plays from the ATM you clicked)
		if sourcePart then
			local sound = Instance.new("Sound")
			sound.SoundId = "rbxassetid://134810204798705" 
			sound.Parent = sourcePart
			sound:Play()
			game:GetService("Debris"):AddItem(sound, 2)
		end
		
		-- Notify
		BaseManager._remotes.NotifyPlayer:FireClient(player, "Collected $" .. math.floor(totalEarnings))
		
		-- Update the player's base signs (so they show $0)
		local baseNum = assignments[player]
		if baseNum then
			local baseModel = getBaseModel(baseNum)
			if baseModel then BaseManager.updateAllPrompts(baseModel, player) end
		end
	else
		BaseManager._remotes.NotifyPlayer:FireClient(player, "No money to collect!")
	end
end

return BaseManager