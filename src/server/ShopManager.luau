--------------------------------------------------------------------------------
--  ShopManager
--  - SellPoint  → sell every brainrot in the player's backpack for Money
--  - Handles Shop UI Upgrade purchases (Scalable Math System)
--------------------------------------------------------------------------------

local GameConfig 
local ShopManager = {}
local baseMgr       
local collectionMgr 

function ShopManager.init(config, remotes, baseManager, collectionManager)
	GameConfig    = config
	baseMgr       = baseManager
	collectionMgr = collectionManager
	ShopManager._remotes = remotes

	ShopManager.connectSellPoint()
	ShopManager.connectSpeedShop()
	ShopManager.connectCarryShop()

	if remotes.SellAll then
		remotes.SellAll.OnServerEvent:Connect(function(player) 
			ShopManager.sellAll(player) 
		end)
	end
	
	-- Listens for the Client clicking a "Buy" button in the UI
	if remotes.BuySpeed then
		remotes.BuySpeed.OnServerEvent:Connect(function(player, upgradeType)
			print("📡 [ShopManager] Received purchase request from " .. player.Name .. " for " .. tostring(upgradeType))
			ShopManager.processUpgrade(player, upgradeType)
		end)
	else
		warn("❌ [ShopManager] BuySpeed remote NOT FOUND in Remotes table!")
	end

	-- ── CARRY UPGRADE LOGIC ──
	-- ── CARRY UPGRADE LOGIC ──
	if remotes.BuyCarry then
		remotes.BuyCarry.OnServerEvent:Connect(function(player)
			-- 1. Get Data
			local pd = baseMgr.getData(player)
			if not pd then return end

			local currentCarry = pd.OtherData.Carry or 1
			local maxCarry = GameConfig.MAX_CARRY_LEVEL or 10

			-- 2. Check if Maxed
			if currentCarry >= maxCarry then
				local n = remotes.NotifyPlayer
				if n then n:FireClient(player, "Carry Capacity is MAXED OUT!") end
				return
			end

			-- 3. Calculate Cost (Base * 2^(Level-1))
			local baseCost = GameConfig.CARRY_BASE_COST or 2000
			local cost = baseCost * math.pow(3, currentCarry - 1) 
			-- Ensure you floor it so you don't get decimals like $1,250,000.50
			cost = math.floor(cost)

			-- 4. Attempt Purchase
			if baseMgr.spendMoney(player, cost) then
				pd.OtherData.Carry = currentCarry + 1
				
				-- Notify
				local n = remotes.NotifyPlayer
				if n then n:FireClient(player, "✅ Upgraded Carry to " .. pd.OtherData.Carry .. "!") end
				
				-- 5. CRITICAL FIX: Use the 'collectionMgr' variable we defined in init!
				if collectionMgr then
					collectionMgr.sendCarriedUpdate(player)
				else
					warn("⚠️ [ShopManager] collectionMgr is nil! Cannot sync HUD.")
				end
				
				print("✅ [ShopManager] " .. player.Name .. " upgraded carry to " .. pd.OtherData.Carry)
			else
				-- Failed
				local n = remotes.NotifyPlayer
				if n then n:FireClient(player, "Need $" .. cost .. " to upgrade!") end
			end
		end)
	else
		warn("❌ [ShopManager] BuyCarry remote NOT FOUND in Remotes table!")
	end
end

-- ── Speed Shop Prompt Generator ────────────────────────────────────────────────
function ShopManager.connectSpeedShop()
	local map = workspace:FindFirstChild("Map")
	local shop = map and map:FindFirstChild("SpeedShop")
	if not shop then return end

	local zone = shop:FindFirstChild("PromptZone")
	if not zone then return end

	local prompt = zone:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name                 = "SpeedPrompt"
		prompt.ActionText           = "Open Shop"
		prompt.ObjectText           = "Speed Shop"
		prompt.HoldDuration         = 0.5
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight  = false
		prompt.Parent = if zone:IsA("BasePart") then zone else zone:FindFirstChildWhichIsA("BasePart", true)
	end
end

-- ── Carry Shop Prompt Generator ────────────────────────────────────────────────
function ShopManager.connectCarryShop()
	local map = workspace:FindFirstChild("Map")
	local shop = map and map:FindFirstChild("CarryShop") -- Matches your Screenshot_223
	if not shop then return end

	local zone = shop:FindFirstChild("PromptZone")
	if not zone then 
		warn("⚠️ [ShopManager] CarryShop needs a part named 'PromptZone' inside it!")
		return 
	end

	local prompt = zone:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name                  = "CarryPrompt" -- 👈 Matches your HUDClient code!
		prompt.ActionText            = "Open Shop"
		prompt.ObjectText            = "Carry Upgrades"
		prompt.HoldDuration          = 0.5
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight   = false
		prompt.Parent = if zone:IsA("BasePart") then zone else zone:FindFirstChildWhichIsA("BasePart", true)
		print("✅ [ShopManager] CarryPrompt generated successfully!")
	end
end

-- ── Sell Point ─────────────────────────────────────────────────────────────────
function ShopManager.connectSellPoint()
	local map = workspace:FindFirstChild("Map")
	local sellPoint = workspace:FindFirstChild("SellPoint") or (map and map:FindFirstChild("SellPoint"))
	
	if not sellPoint then
		warn("[ShopManager] SellPoint not found!")
		return
	end

	local zone = sellPoint:FindFirstChild("PromptZone")
	if not zone then return end

	local prompt = zone:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name                 = "SellPrompt"
		prompt.ActionText            = "Sell Held" -- 👈 Changed from "Sell All"
        prompt.ObjectText            = "Quick Sell" -- 👈 Changed from "Sell Brainrots"
		prompt.HoldDuration         = 0.5
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight  = false
		prompt.Parent = if zone:IsA("BasePart") then zone else zone:FindFirstChildWhichIsA("BasePart", true)
	end

	prompt.Triggered:Connect(function(player) 
		ShopManager.sellAll(player) 
	end)
end

function ShopManager.sellAll(player: Player)
	local char = player.Character
	if not char then return end

	-- 1. Find the tool currently being held (parented to the Character)
	local heldTool = char:FindFirstChildWhichIsA("Tool")
	
	if not heldTool then
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "⚠️ Equip an item to sell it!") end
		return
	end

	-- 2. Identify the item and its rarity
	local itemName = heldTool.Name
	-- We assume your CollectionManager tags tools with a "Rarity" attribute
	local itemRarity = heldTool:GetAttribute("Rarity") or "Common"
	
	-- 3. Calculate value from GameConfig
	local price = GameConfig.SELL_VALUES[itemRarity] or 0

	if heldTool:GetAttribute("IsBig") then price *= 2 end
	if heldTool:GetAttribute("IsShiny") then price = math.floor(price * 1.5) end
	if heldTool:GetAttribute("Mutation") and heldTool:GetAttribute("Mutation") ~= "None" then
		price *= 2 -- Double price for Mutants!
	end
	
	-- 4. Remove from data and game
	if collectionMgr then
		-- Remove from the player's backpack data table
		collectionMgr.removeToolByName(player, itemName, itemRarity)
		
		-- Delete the physical tool
		heldTool:Destroy()
		
		-- Add money and update UI
		baseMgr.addMoney(player, price)
		collectionMgr.sendBackpackUpdate(player)
		
		-- Success notification
		local n = ShopManager._remotes.NotifyPlayer
		if n then 
			n:FireClient(player, "💰 Sold " .. itemName .. " for $" .. price .. "!") 
		end
		
		print("💸 [ShopManager] " .. player.Name .. " sold equipped " .. itemName)
	end
end

-- ── UI Shop Purchases (EXPONENTIAL DOUBLING) ──────────────────────────────────────────
function ShopManager.processUpgrade(player: Player, upgradeType: string)
	local pd = baseMgr.getData(player)
	if not pd then 
		warn("❌ [ShopManager] Player data is nil for " .. player.Name)
		return 
	end

	-- Ensure SpeedLevel exists in data
	if not pd.OtherData.SpeedLevel then
		pd.OtherData.SpeedLevel = 0
	end

	local currentLevel = pd.OtherData.SpeedLevel
	
	-- Determine how many levels the button adds
	local amount = 0
	if upgradeType == "Speed1" then amount = 1
	elseif upgradeType == "Speed2" then amount = 5
	elseif upgradeType == "Speed3" then amount = 10
	else 
		return 
	end

	-- Check for Max Level
	if currentLevel + amount > GameConfig.MAX_SPEED_LEVEL then
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "Max speed reached!") end
		return
	end

	-- ── DOUBLING FORMULA ──
	-- baseCost * (2 ^ currentLevel)
	-- If buying multiple levels at once, we sum the doubling costs
	local baseCost = 800
	local cost = 0
	
	for i = 0, (amount - 1) do
		cost += baseCost * math.pow(1.25, currentLevel + i)
	end
	
	-- 🧹 Clean up the decimals so the price is a whole number!
	cost = math.floor(cost)
	
	print("💰 [ShopManager] Doubling Price: Charging $" .. cost .. " for Level " .. (currentLevel + 1) .. " to " .. (currentLevel + amount))

	if baseMgr.spendMoney(player, cost) then
		pd.OtherData.SpeedLevel = currentLevel + amount
		
		-- Immediately update the player's speed
		ShopManager.applySpeed(player)
		
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "Purchased +" .. amount .. " Speed for $" .. cost) end
		print("✅ [ShopManager] Success! New Speed Level: " .. pd.OtherData.SpeedLevel)
	else
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "You need $" .. cost .. " for this upgrade!") end
		warn("❌ [ShopManager] Purchase failed: Need $" .. cost)
	end
end

function ShopManager.applySpeed(player: Player)
	local pd = baseMgr.getData(player)
	if not pd then return end
	
	-- 1. Function to actually apply the math
	local function apply(char)
		local humanoid = char:WaitForChild("Humanoid", 10)
		if humanoid then
			local base = 18 -- Your starting speed
			local purchasedLevels = pd.OtherData.SpeedLevel or 0
			humanoid.WalkSpeed = base + purchasedLevels
			print("⚡ [ShopManager] Applied Speed " .. humanoid.WalkSpeed .. " to " .. player.Name)
		end
	end

	-- 2. Apply to current character if it exists
	if player.Character then
		apply(player.Character)
	end

	-- 3. FIX: Ensure it applies EVERY time they respawn
	if not player:GetAttribute("SpeedConnected") then
		player:SetAttribute("SpeedConnected", true)
		player.CharacterAdded:Connect(apply)
	end
end

return ShopManager