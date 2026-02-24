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

-- 🛡️ UNIVERSAL SAFE NOTIFY
function BaseManager.notify(player, text, color)
	local rems = BaseManager._remotes
	if rems and rems.NotifyPlayer then
		rems.NotifyPlayer:FireClient(player, text, color or Color3.new(1,1,1))
	else
		warn("📢 Notification suppressed (Remote missing): " .. text)
	end
end

-- ── State ──────────────────────────────────────────────────────────────────────
local assignments:    { [Player]: number }   = {}  
local occupiedBases: { [number]: Player? }  = {}  
local playerData:     { [Player]: any }      = {}  

local VIP_GAMEPASS_ID = 1721528571 -- 🚨 CHANGE THIS TO YOUR REAL ID

-- ── 🖼️ NEW: Setup Owner Portrait ───────────────────────────────────────────
-- This fetches the player's headshot and puts it on the base sign!
local function setupOwnerPortrait(baseFolder, player)
	local portraitPart = baseFolder:FindFirstChild("OwnerPortraitPart", true)
	if not portraitPart then return end

	local surfaceGui = portraitPart:FindFirstChildWhichIsA("SurfaceGui")
	if not surfaceGui then return end

	-- 🏃 IF NO PLAYER (VACATING BASE)
	if not player then
		surfaceGui.Enabled = false -- 🎯 THIS HIDES THE ENTIRE BLACK BOX
		
		local face = surfaceGui:FindFirstChild("Face", true)
		local nameLabel = surfaceGui:FindFirstChild("PlayerName", true)
		if face then face.Image = "" end
		if nameLabel then nameLabel.Text = "" end
		return
	end

	-- 🟢 IF PLAYER EXISTS, ENABLE IT
	surfaceGui.Enabled = true
	
	local face = surfaceGui:FindFirstChild("Face", true)
	local nameLabel = surfaceGui:FindFirstChild("PlayerName", true)

	if face and nameLabel then
		-- 📏 Setup the Stacking
		local layout = surfaceGui:FindFirstChildWhichIsA("UIListLayout") or Instance.new("UIListLayout", surfaceGui)
		layout.FillDirection = Enum.FillDirection.Vertical
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 5)

		-- 🖼️ Configure Image
		face.LayoutOrder = 1
		face.Size = UDim2.new(1, 0, 0.75, 0)
		face.BackgroundTransparency = 1 -- 🎯 ENSURE TRANSPARENT
		face.ScaleType = Enum.ScaleType.Fit 

		-- 📝 Configure Name Label
		nameLabel.LayoutOrder = 2
		nameLabel.Size = UDim2.new(1, 0, 0.20, 0)
		nameLabel.BackgroundTransparency = 1 -- 🎯 ENSURE TRANSPARENT
		nameLabel.Text = "OWNER: " .. player.Name
		nameLabel.TextScaled = true 
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextColor3 = Color3.new(1, 1, 1)
		
		nameLabel.TextStrokeTransparency = 0
		nameLabel.TextStrokeColor3 = Color3.new(0, 0, 0)

		-- 📸 Fetch Thumbnail
		task.spawn(function()
			local success, content, isReady = pcall(function()
				return game:GetService("Players"):GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size420x420)
			end)
			if success then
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
			["Common"] = 9, ["Uncommon"] = 15, ["Rare"] = 29, ["Epic"] = 49,
			["Legendary"] = 99, ["Mythical"] = 149, ["Cosmic"] = 249, 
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
					BaseManager.notify(player, "Not enough money!", Color3.fromRGB(255, 100, 100))
				end
			end)
		end
	end -- <== THIS IS THE END OF THE VIP LOGIC

	-- 👇 DROP THE NEW WELCOME BLOCK CHECK RIGHT HERE 👇
	if pd.OtherData.BoughtWelcomeBlock then 
		player:SetAttribute("BoughtWelcomeBlock", true) 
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

	-- 1. Sync internal data with current backpack state
	local currentBp = collectionMgr.getBackpack(player)
	pd.Brainrots.BrainrotTools = currentBp and table.clone(currentBp) or {}
	pd.OtherData.IsVIP = player:GetAttribute("IsVIP") or false

	-- 2. Save Standard Player Data (Level, Inventory, etc.)
	local key = "PlayerData_" .. player.UserId
	local ok, err = pcall(function() dataStore:SetAsync(key, pd) end)

	-- 3. 🏆 LEADERBOARD SYNC (OrderedDataStores)
	-- These must be OrderedDataStores to work with GetSortedAsync
	local MoneyStore = DataStoreService:GetOrderedDataStore("GlobalMoneyLeaderboard")
	local SpeedStore = DataStoreService:GetOrderedDataStore("GlobalSpeedLeaderboard")

	pcall(function()
		-- Save Money
		local currentMoney = pd.leaderstats.Money or 0
		MoneyStore:SetAsync(tostring(player.UserId), currentMoney)
		
		-- Save Speed (Check the actual WalkSpeed of the character)
		local char = player.Character
		local hum = char and char:FindFirstChild("Humanoid")
		if hum then
			-- WalkSpeed is usually a float (e.g., 16.5), OrderedDataStore requires Integers
			local currentSpeed = math.floor(hum.WalkSpeed)
			SpeedStore:SetAsync(tostring(player.UserId), currentSpeed)
		end
	end)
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
	-- 1. Reset Text Displays
	for _, descendant in pairs(baseModel:GetDescendants()) do
		if descendant.Name == "NameDisplay" and (descendant:IsA("TextLabel") or descendant:IsA("TextBox")) then
			descendant.Text = "Available Base"
			descendant.TextColor3 = Color3.fromRGB(150, 150, 150)
			
			local bgui = descendant:FindFirstAncestorOfClass("BillboardGui")
			if bgui then bgui.Enabled = true end
		end
	end

	-- 2. Hide ATM Prompt
	local register = baseModel:FindFirstChild("CashRegister")
	if register then
		local prompt = register:FindFirstChild("CollectPrompt")
		if prompt then prompt.Enabled = false end
	end

	-- 3. Reset Floors FIRST so we don't accidentally un-hide hitboxes later
	BaseManager.applyFloorState(baseModel, 1)

	-- 4. Deep Clean Every Slot
	local slots = getSlotParts(baseModel)
	for _, slotInfo in pairs(slots) do
		
		-- Reset Neon Pads & Prompts
		if slotInfo.Base then
			slotInfo.Base.Transparency = 0 
			if slotInfo.Base:IsA("BasePart") then
				slotInfo.Base.CanTouch = true
			end
			if slotInfo.Base:FindFirstChild("PickupPrompt") then slotInfo.Base.PickupPrompt.Enabled = false end
			if slotInfo.Base:FindFirstChild("PlacePrompt") then slotInfo.Base.PlacePrompt.Enabled = false end
		end
		
		-- Hide Collect Hitboxes
		if slotInfo.Collect then
			local cp = slotInfo.Collect:FindFirstChild("CollectPrompt")
			if cp then cp.Enabled = false end
			
			local moneyGui = slotInfo.Collect:FindFirstChild("MoneyGui")
			if moneyGui then 
				moneyGui.Enabled = false 
				local label = moneyGui:FindFirstChild("Money", true)
				if label then label.Text = "$0" end
			end
			
			if slotInfo.Collect:IsA("BasePart") then
				slotInfo.Collect.Transparency = 1 
				slotInfo.Collect.CanCollide = false
			end
		end
		
		-- Hide Slot Upgrades (Fixes Floating Price Tags & Gray Blocks)
		if slotInfo.Upgrade then
			local upp = slotInfo.Upgrade:FindFirstChild("UpgradePrompt")
			if upp then upp.Enabled = false end
			
			for _, desc in pairs(slotInfo.Upgrade:GetDescendants()) do
				if desc:IsA("SurfaceGui") or desc:IsA("BillboardGui") then
					desc.Enabled = false
				end
				if desc:IsA("BasePart") then
					desc.Transparency = 1
					desc.CanCollide = false
				end
			end
			
			if slotInfo.Upgrade:IsA("BasePart") then
				slotInfo.Upgrade.Transparency = 1
				slotInfo.Upgrade.CanCollide = false
			end
		end
	end

	-- 5. Hide Portrait Box Safely
	setupOwnerPortrait(baseModel, nil)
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
						-- 🛑 THE FIX: Ignore parts that belong to your loaded items!
						if not string.find(part:GetFullName(), "Placed_") then
							part.Transparency = if locked then 1 else 0
							part.CanCollide   = not locked
						end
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

	setupOwnerPortrait(baseModel, player)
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

		-- ── 1. PLACE & PICKUP (Keep as Prompts) ──
		local placeP  = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
		local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")

		placeP:SetAttribute("OwnerId", player.UserId)
		pickupP:SetAttribute("OwnerId", player.UserId)

		placeP.ObjectText  = "Slot " .. slotInfo.Num
		local rarity = isOccupied and BrainrotData.GetCollectibleRarity(slotData.Brainrot) or "Common"
		pickupP.ObjectText = isOccupied and ("[" .. rarity .. "] " .. slotData.Brainrot) or ""
		placeP.Enabled  = not isOccupied
		pickupP.Enabled = isOccupied

		-- ── 2. COLLECT (Prompt REMOVED - Touch Only) ──
		if slotInfo.Collect then
			-- 🎯 KILL THE PROMPT
			local colP = slotInfo.Collect:FindFirstChild("CollectPrompt")
			if colP then colP:Destroy() end
			
			local moneyGui = slotInfo.Collect:FindFirstChild("MoneyGui")
			if moneyGui and moneyGui:FindFirstChild("Frame") and moneyGui.Frame:FindFirstChild("Money") then
				moneyGui.Enabled = isOccupied
				if isOccupied then
					moneyGui.Frame.Money.Text = "$" .. math.floor(slotData.Money or 0)
				end
			end
		end

		-- ── 3. UPGRADE (Prompt REMOVED - Click Only) ──
		if slotInfo.Upgrade then
			local upgPart = slotInfo.Upgrade
			
			-- 🎯 THE VISUAL FIX: Make the physical pad invisible and walk-through
			upgPart.Transparency = 1
			upgPart.CanCollide = false
			
			-- 🎯 KILL THE PROMPT
			local oldP = upgPart:FindFirstChild("UpgradePrompt")
			if oldP then oldP:Destroy() end

			local sGui = upgPart:FindFirstChild("SurfaceGui")
			local frame = sGui and sGui:FindFirstChild("Frame")
			local buyBtn = frame and frame:FindFirstChild("ImageButton")
			local costLabel = frame and frame:FindFirstChild("Cost")
			local levelLabel = frame and frame:FindFirstChild("LevelChange")

			if isOccupied and slotData then
				local rate = BrainrotData.GetRate(slotData.Brainrot, slotData.Mutation or "None") or 0
				local cost = calculateUpgradeCost(rate, slotData.Level or 1)
				local nextLv = (slotData.Level or 1) + 1
				
				if costLabel then costLabel.Text = "$" .. formatMoney(cost) end
				if levelLabel then levelLabel.Text = "Lv." .. (slotData.Level or 1) .. " > " .. nextLv end
				if sGui then sGui.Enabled = true end
			else
				if sGui then sGui.Enabled = false end
			end

			if buyBtn and not buyBtn:GetAttribute("Connected") then
				buyBtn:SetAttribute("Connected", true)
				buyBtn.MouseButton1Click:Connect(function()
					local freshPd = playerData[player]
					local freshSlot = freshPd.Brainrots.BrainrotsSlots[slotKey]
					if not freshSlot or (freshSlot.Level or 0) == 0 then return end

					local rate = BrainrotData.GetRate(freshSlot.Brainrot, freshSlot.Mutation or "None")
					local cost = calculateUpgradeCost(rate, freshSlot.Level or 1)

					if BaseManager.spendMoney(player, cost) then
						local sound = Instance.new("Sound")
						sound.SoundId = "rbxassetid://2865227271"
						sound.Parent = upgPart
						sound:Play()
						game:GetService("Debris"):AddItem(sound, 2)

						freshSlot.Level += 1
						
						-- Real-time visual update for model
						local placed = slotInfo.Base:FindFirstChild("Placed_" .. freshSlot.Brainrot)
						if placed then
							local statsGui = placed:FindFirstChild("StatsGui", true)
							local f = statsGui and statsGui:FindFirstChild("Frame")
							if f then
								local income = calculateIncome(rate, freshSlot.Level, freshSlot.IsBig, freshSlot.IsShiny)
								if f:FindFirstChild("Level") then f.Level.Text = "Lv." .. freshSlot.Level end
								if f:FindFirstChild("Rate") then f.Rate.Text = "$" .. income .. "/s" end
							end
						end
						
						BaseManager.updateAllPrompts(baseModel, player)
					else
						BaseManager.notify(player, "Not enough money!", Color3.fromRGB(255, 100, 100))
					end
				end)
			end
		end
	end

	-- ── 4. FLOOR UNLOCK (Pure Tap-to-Upgrade) ──
	-- ── 4. FLOOR UNLOCK (Visual & Click Face Sync) ──
	local unlockPart = baseModel:FindFirstChild("FloorUnlock")
	if unlockPart then
		local sign = unlockPart:FindFirstChild("Sign", true)
		local sGui = sign and sign:FindFirstChildWhichIsA("SurfaceGui")
		local sFrame = sGui and sGui:FindFirstChild("Frame")
		local buyBtn = sFrame and sFrame:FindFirstChild("ImageButton")
		
		-- 🎯 THE FIX: Force UI and Clickable area to the SAME FACE
		if sGui then
			sGui.Face = Enum.NormalId.Left
			sGui.Adornee = sign 
		end

		-- 🎯 DESTROY OLD PROMPT
		local oldP = unlockPart:FindFirstChild("FloorPrompt") or (sign and sign:FindFirstChild("FloorPrompt"))
		if oldP then oldP:Destroy() end

		if sign and sFrame then
			local currentFloors = pd.OtherData.FloorsUnlocked or 1
			local nextFloor = currentFloors + 1
			local cost = GameConfig.FLOOR_COSTS[nextFloor]

			-- Update labels
			local costLabel = sFrame:FindFirstChild("Cost")
			local countLabel = sFrame:FindFirstChild("SlotCount")
			if costLabel then costLabel.Text = if cost then "$" .. formatMoney(cost) else "MAXED" end
			if countLabel then countLabel.Text = currentFloors .. "/" .. (maxFloors or 4) end

			-- 🖱️ THE CLICK ENGINE (Synced to the UI)
			if buyBtn and not buyBtn:GetAttribute("Connected") then
				buyBtn:SetAttribute("Connected", true)
				
				buyBtn.MouseButton1Click:Connect(function()
					local freshPd = playerData[player]
					local currentLv = freshPd.OtherData.FloorsUnlocked or 1
					local nextPrice = GameConfig.FLOOR_COSTS[currentLv + 1]

					if nextPrice and BaseManager.spendMoney(player, nextPrice) then
						-- 🔊 Play Sound
						local sound = Instance.new("Sound")
						sound.SoundId = "rbxassetid://2865227271"
						sound.Parent = sign
						sound:Play()
						game:GetService("Debris"):AddItem(sound, 2)

						-- 🆙 Upgrade Instant
						BaseManager.unlockNextFloor(player)
						
						-- 🔄 Refresh UI
						BaseManager.updateAllPrompts(baseModel, player)
						
						-- ✅ Success Message
						BaseManager.notify(player, "🚀 Floor " .. (currentLv + 1) .. " Unlocked!", Color3.fromRGB(0, 255, 255))
					else
						-- ✅ Safe Error Message
						BaseManager.notify(player, "Not enough money!", Color3.fromRGB(255, 100, 100))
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
			
			-- ── 📥 PLACE LOGIC (Dupe & Ghost Proofed) ──
			local placeP = getOrCreatePrompt(slotInfo.Base, "PlacePrompt", "Place Brainrot")
			placeP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				
				-- 1. Check Floor
				local floor = slotFloor(slotInfo.Num)
				if floor > (pd.OtherData.FloorsUnlocked or 1) then
					BaseManager._remotes.NotifyPlayer:FireClient(player, "Unlock Floor " .. floor .. " first!")
					return
				end

				-- 2. Anti-Dupe Lock (If slot is already full, abort)
				if pd.Brainrots.BrainrotsSlots[slotKey] and pd.Brainrots.BrainrotsSlots[slotKey].Brainrot ~= "" then return end

				-- 3. Identify and DESTROY Tool immediately
				local char = player.Character
				local equippedTool = char and char:FindFirstChildOfClass("Tool")
				local itemData
				
				if equippedTool and equippedTool:GetAttribute("Rarity") then
					itemData = {
						Name = equippedTool:GetAttribute("BrainrotName") or equippedTool.Name,
						Rarity = equippedTool:GetAttribute("Rarity"),
						Level = equippedTool:GetAttribute("Level") or 1,
						Mutation = equippedTool:GetAttribute("Mutation") or "None",
						IsBig = equippedTool:GetAttribute("IsBig") or false,
						IsShiny = equippedTool:GetAttribute("IsShiny") or false
					}
					
					-- 🛡️ Destroy physical tool and remove from internal data
					collectionMgr.removeToolByName(player, itemData.Name, itemData.Rarity)
					equippedTool:Destroy() 
					
					-- 👻 GHOST FIX: Force the UI to update so the hotbar clears the item!
					if BaseManager._remotes.RefreshInventory then
						BaseManager._remotes.RefreshInventory:FireClient(player)
					end
				else
					itemData = collectionMgr.removeHighestRarity(player)
				end

				if not itemData or not itemData.Name then return end

				-- 4. Fill Data First (Atomic)
				pd.Brainrots.BrainrotsSlots[slotKey] = { 
					Brainrot = itemData.Name, 
					Level = itemData.Level or 1, 
					Money = 0,
					Mutation = itemData.Mutation or "None",
					IsBig = itemData.IsBig or false,     
					IsShiny = itemData.IsShiny or false  
				}

				-- 5. Update Visuals
				clearSlotVisual(slotInfo.Base)
				cloneBrainrotToSlot(itemData.Name, itemData.Level or 1, slotInfo.Base, itemData.Mutation or "None", player, itemData.IsBig, itemData.IsShiny)
				
				BaseManager.updateAllPrompts(baseModel, player)
			end)

			-- ── 📤 PICKUP LOGIC (Dupe-Proofed) ──
			local pickupP = getOrCreatePrompt(slotInfo.Base, "PickupPrompt", "Pick Up")
			pickupP.Triggered:Connect(function(player)
				if assignments[player] ~= i then return end
				local pd = playerData[player]
				local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
				
				-- 1. CHECK & LOCK (Atomic Wipe)
				if not slotData or (slotData.Brainrot or "") == "" then return end
				
				-- Copy data to local memory
				local itemToGive = {
					Name = slotData.Brainrot,
					Rarity = BrainrotData.GetCollectibleRarity(slotData.Brainrot) or "Common",
					Level = slotData.Level or 1,
					Mutation = slotData.Mutation or "None",
					IsBig = slotData.IsBig or false,
					IsShiny = slotData.IsShiny or false,
					Money = slotData.Money or 0
				}
				
				-- 🛡️ Wipe the slot data BEFORE giving the item to prevent double-clicks
				pd.Brainrots.BrainrotsSlots[slotKey] = { Brainrot = "", Level = 0, Money = 0 }
				clearSlotVisual(slotInfo.Base) 
				BaseManager.updateAllPrompts(baseModel, player)

				-- 2. Try to give item to backpack
				if collectionMgr.addToBackpack(player, itemToGive.Name, itemToGive.Rarity, itemToGive.Level, itemToGive.Mutation, itemToGive.IsBig, itemToGive.IsShiny) then
					if itemToGive.Money > 0 then
						BaseManager.addMoney(player, math.floor(itemToGive.Money))
					end
					
					if BaseManager._remotes.RefreshInventory then
						BaseManager._remotes.RefreshInventory:FireClient(player)
					end
				else
					-- 🔄 ROLLBACK: Backpack was full, put the item back in the slot
					pd.Brainrots.BrainrotsSlots[slotKey] = {
						Brainrot = itemToGive.Name,
						Level = itemToGive.Level,
						Money = itemToGive.Money,
						Mutation = itemToGive.Mutation,
						IsBig = itemToGive.IsBig,
						IsShiny = itemToGive.IsShiny
					}
					cloneBrainrotToSlot(itemToGive.Name, itemToGive.Level, slotInfo.Base, itemToGive.Mutation, player, itemToGive.IsBig, itemToGive.IsShiny)
					BaseManager.updateAllPrompts(baseModel, player)
					BaseManager._remotes.NotifyPlayer:FireClient(player, "🎒 Backpack is full!")
				end
			end)

			-- ── 💰 SMART COLLECT LOGIC (Touch) ──
			if slotInfo.Collect then
				local collectPad = slotInfo.Collect
				
				local colP = getOrCreatePrompt(collectPad, "CollectPrompt", "Collect Money")
				colP.Enabled = false 

				collectPad.Touched:Connect(function(hit)
					local char = hit.Parent
					local player = Players:GetPlayerFromCharacter(char)
					
					if player and assignments[player] == i then
						local pd = playerData[player]
						local slotData = pd.Brainrots.BrainrotsSlots[slotKey]
						
						if slotData and slotData.Money and slotData.Money > 0 then
							local amt = math.floor(slotData.Money)
							BaseManager.addMoney(player, amt)
							slotData.Money = 0
							
							local sound = Instance.new("Sound")
							sound.SoundId = "rbxassetid://134810204798705"
							sound.Volume = 0.6
							sound.Parent = collectPad
							sound:Play()
							game:GetService("Debris"):AddItem(sound, 2)
							
							BaseManager.updateAllPrompts(baseModel, player)
							BaseManager._remotes.NotifyPlayer:FireClient(player, "Collected $" .. amt)
						end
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


function BaseManager.init(config, remotes, collectionManager)
	GameConfig    = config
	collectionMgr = collectionManager
	BaseManager._remotes = remotes 

	local ok, store = pcall(function() return DataStoreService:GetDataStore(GameConfig.DATA_STORE_NAME) end)
	if ok then dataStore = store end

	startIncomeLoop()

	function BaseManager.notify(player, text, color)
		local rems = BaseManager._remotes
		if rems and rems.NotifyPlayer then
			rems.NotifyPlayer:FireClient(player, text, color or Color3.new(1,1,1))
		else
			warn("📢 Notification suppressed (Remote missing): " .. text)
		end
	end

	-- ── 🏰 BASE UPGRADE HANDLER ──
	if remotes.UpgradeBase then
		remotes.UpgradeBase.OnServerEvent:Connect(function(player)
			local pd = BaseManager.getData(player)
			if not pd then return end

			local currentLevel = pd.BaseLevel or 1
			local cost = GameConfig.GET_UPGRADE_COST(currentLevel)

			if BaseManager.spendMoney(player, cost) then
				pd.BaseLevel = currentLevel + 1
				BaseManager.updateBaseVisuals(player)
				
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(player, "✅ Base Upgraded to Level " .. pd.BaseLevel .. "!", Color3.fromRGB(0, 255, 100))
				end
			else
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(player, "Need $" .. math.floor(cost) .. " to upgrade!", Color3.fromRGB(255, 100, 100))
				end
			end
		end)
	end

	-- ── 🪜 FLOOR UPGRADE HANDLER ──
	if remotes.BuyFloor then
		remotes.BuyFloor.OnServerEvent:Connect(function(player)
			local pd = BaseManager.getData(player)
			if not pd then return end

			local currentFloors = pd.OtherData.FloorsUnlocked or 1
			local nextFloor = currentFloors + 1
			local cost = GameConfig.FLOOR_COSTS[nextFloor]

			if not cost then 
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(player, "Max Floors Reached!", Color3.fromRGB(200, 200, 200))
				end
				return 
			end

			if BaseManager.spendMoney(player, cost) then
				BaseManager.unlockNextFloor(player)
				
				local bNum = assignments[player]
				local bModel = bNum and getBaseModel(bNum)
				if bModel then
					BaseManager.updateAllPrompts(bModel, player)
				end
				
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(player, "🚀 Floor " .. nextFloor .. " Unlocked!", Color3.fromRGB(0, 255, 255))
				end
			else
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(player, "Need $" .. formatMoney(cost) .. " for next floor!", Color3.fromRGB(255, 100, 100))
				end
			end
		end)
	end

	-- ── 👥 VIP GAMEPASS LISTENER ──
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(purchasingPlayer, passId, wasPurchased)
		if wasPurchased and passId == VIP_GAMEPASS_ID then
			purchasingPlayer:SetAttribute("IsVIP", true)
			local pd = BaseManager.getData(purchasingPlayer)
			if pd then pd.OtherData.IsVIP = true end
		end
	end)

	-- 🏃 PLAYER LEAVE HANDLER
	Players.PlayerRemoving:Connect(function(player)
		BaseManager.saveData(player)
		BaseManager.releaseBase(player)
		print("🧹 Cleaned up base for " .. player.Name)
	end)
end

function BaseManager.getAssignment(player) return assignments[player] end

-- ── COLLECT CASH HELPER (FIXED) ──
function BaseManager.setupCashRegister(player, baseModel)
	local register = baseModel:FindFirstChild("CashRegister")
	if not register then return end 

	-- 🎯 The part the player physically walks into (usually the base or a hitbox)
	local hitbox = register:FindFirstChild("Hitbox") or register:FindFirstChild("CollectPart") or register

	-- Disable the old "E" prompt
	local prompt = register:FindFirstChild("CollectPrompt")
	if prompt then prompt.Enabled = false end

	-- Prevent duplicate touch events
	if not register:GetAttribute("TouchConnected") then
		register:SetAttribute("TouchConnected", true)

		hitbox.Touched:Connect(function(hit)
			local char = hit.Parent
			local triggerPlayer = Players:GetPlayerFromCharacter(char)
			if not triggerPlayer then return end

			-- 🛡️ Only the owner of THIS specific base can use this ATM
			local assignedBaseNum = BaseManager.getAssignment(triggerPlayer)
			local thisBaseNum = tonumber(baseModel.Name:match("%d+"))
			
			if assignedBaseNum ~= thisBaseNum then return end

			local pd = playerData[triggerPlayer]
			if not pd then return end
			
			-- 💰 Loop through every slot and sum up all the money
			local totalEarnings = 0
			for _, slotData in pairs(pd.Brainrots.BrainrotsSlots or {}) do
				if slotData.Money and slotData.Money > 0 then
					totalEarnings = totalEarnings + slotData.Money
					slotData.Money = 0
				end
			end

			if totalEarnings > 0 then
				-- Add the final sum to their leaderstats
				BaseManager.addMoney(triggerPlayer, totalEarnings)
				
				-- 🔊 PLAY THE ATM SOUND
				local sound = Instance.new("Sound")
				sound.SoundId = "rbxassetid://134810204798705" 
				sound.Parent = register
				sound:Play()
				game:GetService("Debris"):AddItem(sound, 2)
				
				-- Update the text on all pads/Guis to show $0
				BaseManager.updateAllPrompts(baseModel, triggerPlayer)
				-- Change this:
				BaseManager.notify(triggerPlayer, "Total Collected: $" .. math.floor(totalEarnings), Color3.fromRGB(0, 255, 0))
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
		
		BaseManager.notify(player, "Collected $" .. math.floor(totalEarnings), Color3.fromRGB(0, 255, 100))
		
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