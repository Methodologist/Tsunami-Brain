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
		prompt.ActionText           = "Sell All"
		prompt.ObjectText           = "Sell Brainrots"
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
	local bp = collectionMgr.getBackpack(player)
	if not bp or #bp == 0 then
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "Nothing to sell!") end
		return
	end

	local total = 0
	for _, item in bp do 
		total += GameConfig.SELL_VALUES[item.Rarity] or 0 
	end

	local count = #bp
	for _, item in bp do 
		collectionMgr.removeToolByName(player, item.Name, item.Rarity) 
	end
	table.clear(bp)
	collectionMgr.sendBackpackUpdate(player)
	baseMgr.addMoney(player, total)

	local n = ShopManager._remotes.NotifyPlayer
	if n then n:FireClient(player, "Sold " .. count .. " brainrot(s) for $" .. total .. "!") end
end

-- ── UI Shop Purchases (SCALABLE MATH) ──────────────────────────────────────────
function ShopManager.processUpgrade(player: Player, upgradeType: string)
	local pd = baseMgr.getData(player)
	if not pd then 
		warn("❌ [ShopManager] Player data is nil for " .. player.Name)
		return 
	end

	local currentLevel = pd.OtherData.SpeedLevel or 0
	
	-- Determine how many levels the button grants
	local amount = 0
	if upgradeType == "Speed1" then amount = 1
	elseif upgradeType == "Speed2" then amount = 5
	elseif upgradeType == "Speed3" then amount = 10
	else 
		warn("❌ [ShopManager] Unknown upgrade type: " .. tostring(upgradeType))
		return 
	end

	if currentLevel + amount > GameConfig.MAX_SPEED_LEVEL then
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "Max speed reached!") end
		return
	end

	-- The Geometric Sequence Formula for Cost Calculation
	local cost = GameConfig.SPEED_BASE_COST * math.pow(2, currentLevel) * (math.pow(2, amount) - 1)
	
	print("💰 [ShopManager] Attempting to charge $" .. cost .. " for +" .. amount .. " speed.")

	if baseMgr.spendMoney(player, cost) then
		pd.OtherData.SpeedLevel = currentLevel + amount
		ShopManager.applySpeed(player)
		
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "+" .. amount .. " Speed Purchased!") end
		print("✅ [ShopManager] Purchase successful! New Speed Level: " .. pd.OtherData.SpeedLevel)
	else
		local n = ShopManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "Not enough money!") end
		warn("❌ [ShopManager] Purchase failed: Not enough money.")
	end
end

function ShopManager.applySpeed(player: Player)
	local pd = baseMgr.getData(player)
	if not pd then return end
	
	local char = player.Character
	if not char then return end
	local humanoid = char:FindFirstChildWhichIsA("Humanoid")
	
	if humanoid then
		-- Apply baseline + their purchased upgrade levels
		local extraSpeed = pd.OtherData.SpeedLevel or 0
		humanoid.WalkSpeed = GameConfig.BASE_WALK_SPEED + extraSpeed
	end
end

return ShopManager