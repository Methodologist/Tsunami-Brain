--------------------------------------------------------------------------------
--  BaseManager
--  - Assigns bases and handles placing/picking up items.
--  - Integrates BrainrotData for value calculations.
--  - Displays StatsGui and accumulates passive income.
--------------------------------------------------------------------------------

local DataStoreService  = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local PromoStore = DataStoreService:GetDataStore("Promotion_First100VIP")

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

-- ── 🖼️ NEW: Setup Owner Portrait ───────────────────────────────────────────
-- This fetches the player's headshot and puts it on the base sign!
local function setupOwnerPortrait(baseFolder, player)
	-- Look for the part we named in Studio
	local portraitPart = baseFolder:FindFirstChild("OwnerPortraitPart", true)
	if not portraitPart then return end

	local surfaceGui = portraitPart:WaitForChild("SurfaceGui", 5)
	local face = surfaceGui and surfaceGui:FindFirstChild("Face", true)
	local nameLabel = surfaceGui and surfaceGui:FindFirstChild("PlayerName", true)

	if face and nameLabel then
		-- 1. Set the Name
		nameLabel.Text = "OWNER: " .. player.Name

		-- 2. Fetch the Headshot Thumbnail
		task.spawn(function()
			local userId = player.UserId
			local thumbType = Enum.ThumbnailType.HeadShot
			local thumbSize = Enum.ThumbnailSize.Size420x420
			
			local success, content, isReady = pcall(function()
				return game:GetService("Players"):GetUserThumbnailAsync(userId, thumbType, thumbSize)
			end)

			if success and isReady then
				face.Image = content
			end
		end)
	end
end

-- ── Workspace helpers ──────────────────────────────────────────────────────────

local function getBaseModel(baseNum: number): Model?
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("Bases")
	return bases and bases:FindFirstChild("Base" .. baseNum)
end

local function getSlotParts(baseModel: Model)
	local folder = baseModel:FindFirstChild("Slots") or baseModel:FindFirstChild("Slots")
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

-- ── Formatting Helper ──────────────────────────────────────────────────────────
local function formatMoney(amount: number): string
	if amount >= 1000000 then
		return string.format("%.1fM", amount / 1000000)
	elseif amount >= 1000 then
		return string.format("%.1fK", amount / 1000)
	else
		return tostring(math.floor(amount))
	end
end

-- ── Economy Math Helpers ───────────────────────────────────────────────────────
local function calculateUpgradeCost(rate: number, currentLevel: number): number
	local baseCost = math.max(50, rate or 0)
	return math.floor(baseCost * math.pow(1.5, currentLevel or 1))
end

local function calculateIncome(rate: number, currentLevel: number, isBig: boolean, isShiny: boolean): number
	local baseIncome = math.max(1, (rate or 0)) 
	local income = baseIncome * (currentLevel or 1)
	
	-- 💰 APPLY THE MULTIPLIERS!
	if isBig then income *= 2 end
	if isShiny then income *= 1.5 end
	
	return math.floor(income)
end

-- ── Visual helpers ─────────────────────────────────────────────────────────────

local function clearSlotVisual(slotBase: BasePart)
	for _, child in slotBase:GetChildren() do
		if child.Name:sub(1, 7) == "Placed_" then
			child:Destroy()
		end
	end
end

local function cloneBrainrotToSlot(name: string, level: number, slotBase: BasePart, mutation: string, owner: Player, isBig: boolean, isShiny: boolean): Instance?
	
	-- 🧹 SANITIZE: Strip out the visual tags so we can find the actual model in ReplicatedStorage
	local cleanName = name:gsub("✨ ", ""):gsub("BIG ", ""):gsub("%[.-%] ", "")
	
	-- Use cleanName for the Rarity lookup
	local rarity = BrainrotData.GetCollectibleRarity(cleanName)
	if not rarity then 
		-- Fallback just in case the lookup needs the raw name
		rarity = BrainrotData.GetCollectibleRarity(name)
		if not rarity then
			warn("[BaseManager] Could not find rarity for: " .. cleanName)
			return nil 
		end
	end

	local folder = ReplicatedStorage:FindFirstChild(GameConfig.BRAINROT_FOLDER)
	local rarFolder = folder and folder:FindFirstChild(rarity)
	local template = rarFolder and rarFolder:FindFirstChild(cleanName)
	
	if not template then 
		warn("[BaseManager] Template not found for: " .. cleanName .. " in " .. rarity)
		return nil 
	end

	local clone = template:Clone()
	-- Keep the name clean so we don't stack tags in the data hierarchy
	clone.Name = "Placed_" .. cleanName

	-- 📏 APPLY SCALE IF BIG
	if isBig then
		if clone:IsA("Model") then clone:ScaleTo(clone:GetScale() * 1.5) else clone.Size *= 1.5 end
	end

	-- ✨ APPLY SHINY EFFECT
	if isShiny then
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 255, 255)
		local p = clone:FindFirstChild("Handle") or clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true)
		if p then sparkles.Parent = p end
	end

	local pos = slotBase.CFrame * CFrame.new(0, slotBase.Size.Y / 2 + 1, 0)
	if clone:IsA("Model") then clone:PivotTo(pos) else clone.CFrame = pos end

	for _, p in clone:GetDescendants() do
		if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false end
	end
	if clone:IsA("BasePart") then clone.Anchored = true; clone.CanCollide = false end

	-- ── ✨ YOINK PROMPT LOGIC ✨ ──
	local handle = clone:FindFirstChild("Handle") or (clone:IsA("BasePart") and clone) or clone:FindFirstChildWhichIsA("BasePart", true)
	if handle then
		local yoinkP = Instance.new("ProximityPrompt")
		yoinkP.Name = "YoinkPrompt"
		yoinkP.ActionText = "Yoink Copy"

		local yoinkPrices = {
			["Common"] = 15, ["Uncommon"] = 29, ["Rare"] = 49, ["Epic"] = 79,
			["Legendary"] = 129, ["Mythical"] = 199, ["Cosmic"] = 299, 
			["Secret"] = 399, ["Divine"] = 499
		}
		local displayPrice = yoinkPrices[rarity] or 15
		
		if isBig then displayPrice *= 2 end
		if isShiny then displayPrice = math.floor(displayPrice * 1.5) end
		
		-- Use cleanName for the display so it doesn't look like "✨ BIG ✨ BIG Brainrot"
		yoinkP.ObjectText = string.format("%s (%s) [%d R$]", cleanName, rarity, displayPrice)
		
		yoinkP.KeyboardKeyCode = Enum.KeyCode.Y
		yoinkP.HoldDuration = 1
		yoinkP.MaxActivationDistance = 12
		yoinkP:SetAttribute("OwnerId", owner.UserId)
		yoinkP.Parent = handle

		yoinkP.Triggered:Connect(function(buyer)
			if buyer == owner then 
				local rems = BaseManager._remotes
				if rems and rems.NotifyPlayer then rems.NotifyPlayer:FireClient(buyer, "You already own this!") end
				return 
			end
			local promptRemote = BaseManager._remotes and BaseManager._remotes.PromptYoink
			-- Pass cleanName to the remote
			if promptRemote then promptRemote:FireClient(buyer, cleanName, rarity, level) end
		end)
	end

	-- ── 💰 STATS GUI & MUTATION LOGIC ──
	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone
	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		local statsGui = extents.StatsGui
		statsGui.Enabled = true
		
		local frame = statsGui:FindFirstChild("Frame")
		if frame then
			-- Calculate income using cleanName
			local rateBase = BrainrotData.GetRate(cleanName, mutation or "None")
			local income = calculateIncome(rateBase, level, isBig, isShiny)
			
			if frame:FindFirstChild("BrainrotName") then 
				local shinyTag = isShiny and "✨ " or ""
				local bigTag = isBig and "BIG " or ""
				local mutTag = (mutation and mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
				
				-- Reconstruct display name properly
				frame.BrainrotName.Text = shinyTag .. bigTag .. mutTag .. cleanName 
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
	if timerGui then timerGui.Enabled = false end

	if mutation and mutation ~= "None" and BrainrotData.MutationApplyFunctions[mutation] then
		BrainrotData.MutationApplyFunctions[mutation](clone)
	end

	clone.Parent = slotBase
	return clone
end

-- ── Save / Load ────────────────────────────────────────────────────────────────

function BaseManager.loadData(player: Player)
	local key = "PlayerData_" .. player.UserId

	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, 1, "Joined Game")
	end)

	if not dataStore then
		playerData[player] = deepCopy(DefaultData)
	else
		local success, data = pcall(function() return dataStore:GetAsync(key) end)
		playerData[player] = (success and data) and data or deepCopy(DefaultData)
	end

	local pd = playerData[player]
	if not pd.OtherData then pd.OtherData = {} end
	
	if pd.OtherData.IsVIP == true then
		player:SetAttribute("IsVIP", true)
	else
		local claimedSpot = false
		local promoSuccess, currentCount = pcall(function()
			-- 🎯 Change "ClaimCount" to "Count_v4"
			return PromoStore:UpdateAsync("Count_v4", function(oldValue)
				oldValue = oldValue or 0
				if oldValue < 150 then
					claimedSpot = true
					return oldValue + 1
				else
					claimedSpot = false
					return nil
				end
			end)
		end)

		if promoSuccess and claimedSpot then
			pd.OtherData.IsVIP = true
			player:SetAttribute("IsVIP", true) 
			
			task.delay(5, function()
				if BaseManager._remotes and BaseManager._remotes.NotifyPlayer then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "🎁 YOU CLAIMED A FREE VIP SLOT!")
				end
			end)
		end
	end

	task.defer(function()
		local ShopManager = require(game.ServerScriptService.Server.ShopManager)
		ShopManager.applySpeed(player)
	end)

	if pd.OtherData and pd.OtherData.CollectionLog then
		local discStr = ""
		for name, _ in pairs(pd.OtherData.CollectionLog) do 
			discStr = discStr .. name .. "," 
		end
		player:SetAttribute("DiscoveredItems", discStr)
	end

	return playerData[player]
end

function BaseManager.saveData(player: Player)
	local pd = playerData[player]
	if not pd then return end
	if not dataStore then return end

	-- 🎯 THE HARD SYNC: Forces the internal player data to match the backpack state
	local currentBp = collectionMgr.getBackpack(player)
	if currentBp then
		pd.Brainrots.BrainrotTools = table.clone(currentBp)
	else
		pd.Brainrots.BrainrotTools = {}
	end

	pd.OtherData.IsVIP = player:GetAttribute("IsVIP") or false

	local key = "PlayerData_" .. player.UserId
	local ok, err = pcall(function() dataStore:SetAsync(key, pd) end)

	-- 👇 PASTE THE LEADERBOARD LOGIC RIGHT HERE 👇
	local MoneyStore = DataStoreService:GetOrderedDataStore("GlobalMoneyLeaderboard")
	local SpeedStore = DataStoreService:GetOrderedDataStore("GlobalSpeedLeaderboard")

	pcall(function()
		-- Save current money
		MoneyStore:SetAsync(player.UserId, pd.leaderstats.Money)
		
		-- Save current speed (Checking the Humanoid)
		local char = player.Character
		local hum = char and char:FindFirstChild("Humanoid")
		if hum then
			SpeedStore:SetAsync(player.UserId, math.floor(hum.WalkSpeed))
		end
	end)
	-- 👆 END OF LEADERBOARD LOGIC 👆
end -- This end closes the saveData function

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

	local isVip = player:GetAttribute("IsVIP") == true
	local multiplier = isVip and 2 or 1
	local finalAmount = math.floor(amount * multiplier)

	pd.leaderstats.Money += finalAmount
	local m = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Money")
	if m then m.Value = pd.leaderstats.Money end
	
	if multiplier > 1 then
		print("💰 [VIP] 2x Multiplier applied! Base: $" .. amount .. " | Total added: $" .. finalAmount)
	end

	local remotes = BaseManager._remotes
	if remotes and remotes.ShowMoneyPop then
		remotes.ShowMoneyPop:FireClient(player, finalAmount)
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

local AnalyticsService = game:GetService("AnalyticsService")

-- ── Base assignment & Rebuilding ───────────────────────────────────────────────
function BaseManager.assignBase(player: Player): number?
	for i = 1, GameConfig.MAX_PLAYERS do
		if not occupiedBases[i] then
			occupiedBases[i] = player
			assignments[player] = i
			
			local baseModel = getBaseModel(i)
			if baseModel then
				-- 🎯 This is the critical "Stamp" for the LocalScript
				baseModel:SetAttribute("OwnerId", player.UserId)

				-- 🖼️ NEW: Update the portrait sign for the new owner!
				setupOwnerPortrait(baseModel, player)
			end
			
			pcall(function()
				AnalyticsService:LogOnboardingFunnelStepEvent(player, 2, "Claimed Base")
			end)
			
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
			-- 🧹 CLEAR THE TAG so the path hides immediately
			baseModel:SetAttribute("OwnerId", nil) 

			for _, slot in pairs(getSlotParts(baseModel)) do 
				clearSlotVisual(slot.Base) 
			end
			BaseManager.vacateBaseVisuals(baseModel)
		end
		
		occupiedBases[num] = nil
		assignments[player] = nil
	end
	playerData[player] = nil
end

function BaseManager.vacateBaseVisuals(baseModel: Model)
	for _, descendant in pairs(baseModel:GetDescendants()) do
		if descendant.Name == "NameDisplay" and (descendant:IsA("TextLabel") or descendant:IsA("TextBox")) then
			descendant.Text = "Available Base"
			descendant.TextColor3 = Color3.fromRGB(150, 150, 150)
		end
	end

	local register = baseModel:FindFirstChild("CashRegister")
	if register then
		local prompt = register:FindFirstChild("CollectPrompt")
		if prompt then prompt.Enabled = false end
	end

	local slots = getSlotParts(baseModel)
	for _, slotInfo in pairs(slots) do
		if slotInfo.Base:FindFirstChild("PickupPrompt") then slotInfo.Base.PickupPrompt.Enabled = false end
		if slotInfo.Base:FindFirstChild("PlacePrompt") then slotInfo.Base.PlacePrompt.Enabled = false end
		
		if slotInfo.Collect then
			local cp = slotInfo.Collect:FindFirstChild("CollectPrompt")
			if cp then cp.Enabled = false end
			
			local moneyGui = slotInfo.Collect:FindFirstChild("MoneyGui")
			if moneyGui then 
				moneyGui.Enabled = false 
				local label = moneyGui:FindFirstChild("Money", true)
				if label then label.Text = "$0" end
			end
		end
		
		if slotInfo.Upgrade then
			local upp = slotInfo.Upgrade:FindFirstChild("UpgradePrompt")
			if upp then upp.Enabled = false end
		end
	end
	
	BaseManager.applyFloorState(baseModel, 1)
end

function BaseManager.applyFloorState(baseModel: Model, unlockedFloors: number)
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

	local slotsFolder = baseModel:FindFirstChild("Slots") or baseModel:FindFirstChild("Slows")
	if slotsFolder then
		for _, slotModel in pairs(slotsFolder:GetChildren()) do
			local slotNum = tonumber(slotModel.Name:match("%d+"))
			if slotNum then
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

function BaseManager.updateBaseVisuals(player: Player)
	local pd = playerData[player]
	local baseNum = assignments[player]
	if not pd or not baseNum then return end

	local baseModel = getBaseModel(baseNum)
	local purchases = baseModel and baseModel:FindFirstChild("Purchases")
	
	-- 🛡️ SILENT CHECK: No folder? No problem. Just stop here.
	if not purchases then return end

	local currentLevel = pd.BaseLevel or 1

	for _, item in pairs(purchases:GetChildren()) do
		local req = tonumber(item.Name)
		if req then
			local unlocked = currentLevel >= req
			for _, desc in pairs(item:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.Transparency = unlocked and 0 or 1
					desc.CanCollide = unlocked
					desc.CanTouch = unlocked
				elseif desc:IsA("ProximityPrompt") or desc:IsA("BillboardGui") then
					desc.Enabled = unlocked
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

	-- 🏗️ WIRE UP THE YELLOW BASE UPGRADE BUTTON
	local upgradePart = baseModel:FindFirstChild("BaseUpgradeButton", true)
	if upgradePart then
		local prompt = getOrCreatePrompt(upgradePart, "UpgradeBasePrompt", "Upgrade Base")
		prompt:SetAttribute("OwnerId", player.UserId)
		
		-- Update the text based on current level
		local currentLevel = pd.BaseLevel or 1
		local cost = GameConfig.GET_UPGRADE_COST(currentLevel)
		prompt.ObjectText = "Base Level " .. currentLevel .. " -> " .. (currentLevel + 1)
		prompt.ActionText = "Upgrade ($" .. formatMoney(cost) .. ")"
		
		if not upgradePart:GetAttribute("Connected") then
			upgradePart:SetAttribute("Connected", true)
			prompt.Triggered:Connect(function(triggerPlayer)
				if triggerPlayer.UserId == prompt:GetAttribute("OwnerId") then
					-- This triggers the 'remotes.UpgradeBase' logic you have in init!
					if BaseManager._remotes and BaseManager._remotes.UpgradeBase then
						BaseManager._remotes.UpgradeBase:FireServer()
						-- Small delay to let the server update data before we refresh the UI
						task.wait(0.2)
						BaseManager.updateAllPrompts(baseModel, triggerPlayer)
					end
				end
			end)
		end
	end

	BaseManager.applyFloorState(baseModel, pd.OtherData.FloorsUnlocked or 1)
	local slots = getSlotParts(baseModel)
	for slotKey, info in pairs(pd.Brainrots.BrainrotsSlots or {}) do
		if (info.Level or 0) > 0 and (info.Brainrot or "") ~= "" and slots[slotKey] then
			cloneBrainrotToSlot(info.Brainrot, info.Level, slots[slotKey].Base, info.Mutation or "None", player, info.IsBig, info.IsShiny)
		end
	end

	if pd.Brainrots.BrainrotTools then
		for _, item in pairs(pd.Brainrots.BrainrotTools) do
			collectionMgr.addToBackpack(player, item.Name, item.Rarity, item.Level or 1, item.Mutation or "None", item.IsBig, item.IsShiny)
		end
	end

	BaseManager.setupCashRegister(player, baseModel)
	BaseManager.updateAllPrompts(baseModel, player)

	for _, descendant in pairs(baseModel:GetDescendants()) do
		if descendant.Name == "NameDisplay" and (descendant:IsA("TextLabel") or descendant:IsA("TextBox")) then
			local vipTag = player:GetAttribute("IsVIP") and "[VIP] " or ""
			descendant.Text = vipTag .. player.Name .. "'s Laboratory"
			
			descendant.TextColor3 = Color3.fromRGB(255, 255, 100) -- Bright Gold
			descendant.TextStrokeTransparency = 0 -- Strong outline
			descendant.TextStrokeColor3 = Color3.fromRGB(255, 0, 0) -- Red Glow outline
			
			local parentGui = descendant:FindFirstAncestorOfClass("BillboardGui")
			if parentGui then parentGui.Enabled = true end
		end
	end
    
    BaseManager.updateBaseVisuals(player)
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

		local placeP  = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
		local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")

		placeP:SetAttribute("OwnerId", player.UserId)
		pickupP:SetAttribute("OwnerId", player.UserId)

		placeP.ObjectText  = "Slot " .. slotInfo.Num
		local rarity = isOccupied and BrainrotData.GetCollectibleRarity(slotData.Brainrot) or "Common"
		pickupP.ObjectText = isOccupied and ("[" .. rarity .. "] " .. slotData.Brainrot) or ""
		placeP.Enabled  = not isOccupied
		pickupP.Enabled = isOccupied

		if slotInfo.Collect then
			local colP = getOrCreatePrompt(slotInfo.Collect, "CollectPrompt", "Collect Money")
			colP:SetAttribute("OwnerId", player.UserId)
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

		if slotInfo.Upgrade then
			local upgP = getOrCreatePrompt(slotInfo.Upgrade, "UpgradePrompt", "Upgrade Level")
			upgP:SetAttribute("OwnerId", player.UserId)
			
			if not upgP:GetAttribute("Connected") then
				upgP:SetAttribute("Connected", true)

				upgP.Triggered:Connect(function(triggerPlayer)
					
					-- Verify ownership safely
					if triggerPlayer.UserId ~= upgP:GetAttribute("OwnerId") then 
						BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "This isn't your base!")
						return 
					end

					-- Use triggerPlayer everywhere inside this block!
					local pd = playerData[triggerPlayer]
					local slotData = pd.Brainrots.BrainrotsSlots[slotKey]

					if not slotData or (slotData.Level or 0) == 0 then return end

					local rate = BrainrotData.GetRate(slotData.Brainrot, slotData.Mutation or "None")
					if not rate then return end
					
					local cost = calculateUpgradeCost(rate, slotData.Level or 1)
					
					if BaseManager.spendMoney(triggerPlayer, cost) then
						slotData.Level = (slotData.Level or 1) + 1
						
						local placed = slotInfo.Base:FindFirstChild("Placed_" .. slotData.Brainrot)
						if placed then
							local statsGui = placed:FindFirstChild("StatsGui", true)
							if statsGui and statsGui:FindFirstChild("Frame") then
								local frame = statsGui.Frame
								local newIncome = calculateIncome(rate, slotData.Level, slotData.IsBig, slotData.IsShiny)
								if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. slotData.Level end
								if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. newIncome .. "/s" end
							end
						end
						
						BaseManager.updateAllPrompts(baseModel, triggerPlayer)
						BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "Upgraded to Level " .. slotData.Level .. "!")
					else
						BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "Need $" .. cost .. " to upgrade.")
					end
				end)
			end
		end
	end

	-- 🏗️ LIVE-FIXED: FLOOR UNLOCK SECTION
	local unlockPart = baseModel:FindFirstChild("FloorUnlock")
	if unlockPart then
		local targetPart = if unlockPart:IsA("BasePart") then unlockPart else unlockPart:FindFirstChild("Sign") or unlockPart:FindFirstChildWhichIsA("BasePart", true)
		
		if targetPart then
			-- 🛡️ LIVE SERVER SAFETY: If data isn't ready, retry in 1 second instead of crashing
			if not pd or not pd.OtherData then
				task.delay(1, function() BaseManager.updateAllPrompts(baseModel, player) end)
				return
			end

			local currentFloors = pd.OtherData.FloorsUnlocked or 1
			local nextFloor = currentFloors + 1
			
			-- 🛡️ DYNAMIC MAX FLOOR DETECTION
			local maxFloors = 0
			if GameConfig and GameConfig.FLOOR_COSTS then
				for floorNum, _ in pairs(GameConfig.FLOOR_COSTS) do 
					if floorNum > maxFloors then maxFloors = floorNum end
				end
			end
			
			-- If the config loop failed, manually count the physical folders
			if maxFloors <= 1 then
				local floorFolder = baseModel:FindFirstChild("Floors")
				maxFloors = floorFolder and #floorFolder:GetChildren() or 4
			end

			local cost = GameConfig.FLOOR_COSTS[nextFloor]

			-- 📝 1. Update the Physical Sign
			local sign = unlockPart:FindFirstChild("Sign", true)
			local frame = sign and sign:FindFirstChild("SurfaceGui", true) and sign.SurfaceGui:FindFirstChild("Frame")
			
			if frame then
				local costLabel = frame:FindFirstChild("Cost")
				local countLabel = frame:FindFirstChild("SlotCount")
				if costLabel then costLabel.Text = if cost then "$" .. formatMoney(cost) else "MAXED" end
				if countLabel then countLabel.Text = currentFloors .. "/" .. maxFloors end
			end

			-- 🎯 2. Update the ProximityPrompt
			local prompt = getOrCreatePrompt(targetPart, "FloorPrompt", "Unlock Next Floor")
			prompt:SetAttribute("OwnerId", player.UserId)
			
			if cost then
				prompt.Enabled = true
				prompt.ObjectText = "Floor " .. nextFloor .. " ($" .. formatMoney(cost) .. ")"
			else
				prompt.Enabled = false 
				prompt.ObjectText = "Fully Upgraded"
			end
			
			-- 🛠️ 3. Connect the Event (Only once)
			if not unlockPart:GetAttribute("Connected") then
				unlockPart:SetAttribute("Connected", true)
				prompt.Triggered:Connect(function(triggerPlayer)
					
					-- Verify ownership using the person who clicked and the prompt's OwnerId
					if triggerPlayer.UserId == prompt:GetAttribute("OwnerId") then
						
						-- Use triggerPlayer instead of the original 'player'
						local freshData = BaseManager.getData(triggerPlayer)
						if not freshData then return end

						local currentLv = freshData.OtherData.FloorsUnlocked or 1
						local nextPrice = GameConfig.FLOOR_COSTS[currentLv + 1]

						if nextPrice and BaseManager.spendMoney(triggerPlayer, nextPrice) then
							BaseManager.unlockNextFloor(triggerPlayer)
							BaseManager.updateAllPrompts(baseModel, triggerPlayer)
							BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "🚀 Floor Unlocked!")
						elseif not nextPrice then
							BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "Maxed Out!")
						else
							BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "Need $" .. formatMoney(nextPrice) .. "!")
						end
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
			
			-- ── PLACE LOGIC ──
			local placeP = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
			placeP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				
				local floor = slotFloor(slotInfo.Num)
				if floor > (pd.OtherData.FloorsUnlocked or 1) then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Unlock Floor " .. floor .. " first!")
					return
				end

				-- 🛡️ GHOST HAND FIX: Check exactly what the player is holding physically
				local char = player.Character
				local equippedTool = char and char:FindFirstChildOfClass("Tool")
				local item
				
				if equippedTool and equippedTool:GetAttribute("Rarity") then
					-- They are holding a valid brainrot, use its exact data
					item = {
						Name = equippedTool:GetAttribute("BrainrotName") or equippedTool.Name,
						Rarity = equippedTool:GetAttribute("Rarity"),
						Level = equippedTool:GetAttribute("Level") or 1,
						Mutation = equippedTool:GetAttribute("Mutation") or "None",
						IsBig = equippedTool:GetAttribute("IsBig") or false,
						IsShiny = equippedTool:GetAttribute("IsShiny") or false
					}
					-- Specifically remove THIS tool to prevent desync
					collectionMgr.removeToolByName(player, item.Name, item.Rarity)
				else
					-- Fallback: If nothing is equipped, pull their highest rarity item from the backpack
					item = collectionMgr.removeHighestRarity(player)
				end

				if not item or not item.Name then return end

				local itemLevel = item.Level or 1
				local itemMutation = item.Mutation or "None"
				local isBig = item.IsBig or false     
				local isShiny = item.IsShiny or false 
				
				clearSlotVisual(slotInfo.Base)
				cloneBrainrotToSlot(item.Name, itemLevel, slotInfo.Base, itemMutation, player, isBig, isShiny)
				
				pd.Brainrots.BrainrotsSlots[slotKey] = { 
					Brainrot = item.Name, 
					Level = itemLevel, 
					Money = 0,
					Mutation = itemMutation,
					IsBig = isBig,     
					IsShiny = isShiny  
				}
				BaseManager.updateAllPrompts(baseModel, player)
			end)

			-- ── PICKUP LOGIC ──
			local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")
			pickupP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
				
				if not slotData or (slotData.Brainrot or "") == "" then return end

				local name = slotData.Brainrot
				local rarity = BrainrotData.GetCollectibleRarity(name) or "Common"
				local level = slotData.Level or 1
				local savedMutation = slotData.Mutation or "None"
				local isBig = slotData.IsBig or false     
				local isShiny = slotData.IsShiny or false 

				-- ✅ PASS ALL 7 ARGUMENTS BACK TO YOUR BACKPACK
				if collectionMgr.addToBackpack(player, name, rarity, level, savedMutation, isBig, isShiny) then
					local remotes = BaseManager._remotes
					if remotes and remotes.RefreshInventory then
						remotes.RefreshInventory:FireClient(player)
					end

					if slotData.Money and slotData.Money > 0 then
						local amt = math.floor(slotData.Money)
						BaseManager.addMoney(player, amt)
						BaseManager._remotes.NotifyPlayer:FireClient(player, "Auto-collected $" .. amt .. " from slot!")
					end

					pd.Brainrots.BrainrotsSlots[slotKey] = { Brainrot = "", Level = 0, Money = 0 }
					clearSlotVisual(slotInfo.Base)
					
					BaseManager.updateAllPrompts(baseModel, player)
				else
					BaseManager._remotes.NotifyPlayer:FireClient(player, "🎒 Backpack is full!")
				end
			end)

			-- ── COLLECT LOGIC ──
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
						local incomePerSec = calculateIncome(rate, slotData.Level, slotData.IsBig, slotData.IsShiny)
						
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

local MarketplaceService = game:GetService("MarketplaceService")
local VIP_GAMEPASS_ID = 1721528571 -- 🚨 CHANGE THIS TO YOUR REAL ID

function BaseManager.init(config, remotes, collectionManager)
	GameConfig    = config
	collectionMgr = collectionManager
	BaseManager._remotes = remotes

	local ok, store = pcall(function() return DataStoreService:GetDataStore(GameConfig.DATA_STORE_NAME) end)
	if ok then dataStore = store end

	startIncomeLoop()

	if remotes.UpgradeBase then
		remotes.UpgradeBase.OnServerEvent:Connect(function(player)
			local pd = BaseManager.getData(player)
			if not pd then return end

			local currentLevel = pd.BaseLevel or 1
			local cost = GameConfig.GET_UPGRADE_COST(currentLevel)

			if BaseManager.spendMoney(player, cost) then
				pd.BaseLevel = currentLevel + 1
				BaseManager.updateBaseVisuals(player)
				
				remotes.NotifyPlayer:FireClient(player, "✅ Base Upgraded to Level " .. pd.BaseLevel .. "!")
			else
				remotes.NotifyPlayer:FireClient(player, "Need $" .. math.floor(cost) .. " to upgrade!")
			end
		end)
	end

	if remotes.BuyFloor then
		remotes.BuyFloor.OnServerEvent:Connect(function(player) -- 🎯 FIXED THIS LINE
			local pd = BaseManager.getData(player)
			if not pd then return end

			local currentFloors = pd.OtherData.FloorsUnlocked or 1
			local nextFloor = currentFloors + 1
			
			-- 🛡️ IMPROVED MAX FLOOR DETECTION
			local maxFloors = 0
			if GameConfig and GameConfig.FLOOR_COSTS then
				for floorNum, _ in pairs(GameConfig.FLOOR_COSTS) do
					if floorNum > maxFloors then maxFloors = floorNum end
				end
			end
			
			-- 🎯 DYNAMIC FALLBACK: Find the base model so we can count folders
			if maxFloors <= 1 then 
				local bNum = assignments[player]
				local bModel = bNum and getBaseModel(bNum)
				local baseFolders = bModel and bModel:FindFirstChild("Floors")
				maxFloors = baseFolders and #baseFolders:GetChildren() or 4
			end

			local cost = GameConfig.FLOOR_COSTS[nextFloor]

			if not cost then 
				remotes.NotifyPlayer:FireClient(player, "Max Floors Reached!")
				return 
			end

			if BaseManager.spendMoney(player, cost) then
				BaseManager.unlockNextFloor(player)
				
				-- 🔄 REFRESH IMMEDIATELY
				local bNum = assignments[player]
				local bModel = bNum and getBaseModel(bNum)
				if bModel then
					BaseManager.updateAllPrompts(bModel, player)
				end
				
				remotes.NotifyPlayer:FireClient(player, "🚀 Floor " .. nextFloor .. " Unlocked!")
			else
				remotes.NotifyPlayer:FireClient(player, "Need $" .. formatMoney(cost) .. " for next floor!")
			end
		end)
	end

	task.spawn(function()
		local counterValue = ReplicatedStorage:FindFirstChild("First100Counter")
		if not counterValue then
			counterValue = Instance.new("IntValue"); counterValue.Name = "First100Counter"; counterValue.Parent = ReplicatedStorage
		end
		while true do
			-- 🎯 Change "ClaimCount" to "Count_v4"
			local success, count = pcall(function() return PromoStore:GetAsync("Count_v4") end)
			if success then counterValue.Value = count or 0 end
			task.wait(30)
		end
	end)

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(purchasingPlayer, passId, wasPurchased)
		if wasPurchased and passId == VIP_GAMEPASS_ID then
			purchasingPlayer:SetAttribute("IsVIP", true)
			local pd = BaseManager.getData(purchasingPlayer)
			if pd then pd.OtherData.IsVIP = true end
		end
	end)
end

function BaseManager.getAssignment(player) return assignments[player] end

-- ── COLLECT CASH HELPER (FIXED) ──
-- ── COLLECT CASH HELPER (FIXED) ──
function BaseManager.setupCashRegister(player, baseModel)
	local register = baseModel:FindFirstChild("CashRegister")
	if not register then return end 

	local prompt = register:FindFirstChild("CollectPrompt")
	if not prompt then return end

	prompt.Enabled = true

	-- Prevent duplicate events from stacking when a new player claims the base
	if not prompt:GetAttribute("Connected") then
		prompt:SetAttribute("Connected", true)

		prompt.Triggered:Connect(function(triggerPlayer)
			
			-- Make sure the person clicking actually owns this specific base
			local assignedBaseNum = BaseManager.getAssignment(triggerPlayer)
			local thisBaseNum = tonumber(baseModel.Name:match("%d+"))
			
			if assignedBaseNum ~= thisBaseNum then 
				return 
			end

			local pd = playerData[triggerPlayer]
			if not pd then return end
			
			local totalEarnings = 0
			for _, slotData in pairs(pd.Brainrots.BrainrotsSlots or {}) do
				if slotData.Money and slotData.Money > 0 then
					totalEarnings = totalEarnings + slotData.Money
					slotData.Money = 0
				end
			end

			if totalEarnings > 0 then
				BaseManager.addMoney(triggerPlayer, totalEarnings)
				
				local sound = Instance.new("Sound")
				sound.SoundId = "rbxassetid://134810204798705" 
				sound.Parent = register
				sound:Play()
				game:GetService("Debris"):AddItem(sound, 2)
				
				BaseManager.updateAllPrompts(baseModel, triggerPlayer)
				BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "Collected $" .. math.floor(totalEarnings))
			else
				BaseManager._remotes.NotifyPlayer:FireClient(triggerPlayer, "No money to collect!")
			end
		end)
	end
end

-- ── UNIVERSAL ATM FUNCTION ──
function BaseManager.CollectGlobal(player, sourcePart)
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
		BaseManager.addMoney(player, math.floor(totalEarnings))
		
		if sourcePart then
			local sound = Instance.new("Sound")
			sound.SoundId = "rbxassetid://134810204798705" 
			sound.Parent = sourcePart
			sound:Play()
			game:GetService("Debris"):AddItem(sound, 2)
		end
		
		BaseManager._remotes.NotifyPlayer:FireClient(player, "Collected $" .. math.floor(totalEarnings))
		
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