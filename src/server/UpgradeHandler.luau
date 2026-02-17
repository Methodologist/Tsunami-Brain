--------------------------------------------------------------------------------
--  UpgradeHandler
--  Wires the UpgradeBase model inside each Base1-5 to let players spend
--  in-game money to unlock Floor 2 and Floor 3.
--------------------------------------------------------------------------------

local GameConfig -- assigned in .init()

local UpgradeHandler = {}

local baseMgr -- BaseManager reference

function UpgradeHandler.init(config, remotes, baseManager)
	GameConfig = config
	baseMgr    = baseManager
	UpgradeHandler._remotes = remotes
	UpgradeHandler.connectPrompts()
end

-- Replace the top of your connectPrompts function:
function UpgradeHandler.connectPrompts()
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("Bases")
	if not bases then return end

	for i = 1, GameConfig.MAX_PLAYERS do
	-- ... Keep the rest the same ...
		local baseModel = bases:FindFirstChild("Base" .. i)
		if not baseModel then continue end

		local upgradeModel = baseModel:FindFirstChild("UpgradeBase")
		if not upgradeModel then continue end

		local prompt = upgradeModel:FindFirstChildWhichIsA("ProximityPrompt", true)
		if not prompt then
			prompt = Instance.new("ProximityPrompt")
			prompt.Name                 = "UpgradePrompt"
			prompt.ActionText           = "Upgrade Base"
			prompt.ObjectText           = "Unlock Next Floor"
			prompt.HoldDuration         = 1
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight  = false

			local target = if upgradeModel:IsA("BasePart")
				then upgradeModel
				else upgradeModel:FindFirstChildWhichIsA("BasePart")
			prompt.Parent = target or upgradeModel
		end

		local initialCost = GameConfig.FLOOR_COSTS[2] or 0
		prompt.ObjectText = "Floor 2 ($" .. initialCost .. ")"

		prompt.Triggered:Connect(function(player)
			if baseMgr.getAssignment(player) ~= i then
				local n = UpgradeHandler._remotes.NotifyPlayer
				if n then n:FireClient(player, "This is not your base!") end
				return
			end

			local pd = baseMgr.getData(player)
			if not pd then return end

			local nextFloor = pd.FloorsUnlocked + 1
			if nextFloor > 3 then
				local n = UpgradeHandler._remotes.NotifyPlayer
				if n then n:FireClient(player, "All floors already unlocked!") end
				return
			end

			local cost = GameConfig.FLOOR_COSTS[nextFloor]
			if not cost then return end

			if not baseMgr.spendMoney(player, cost) then
				local n = UpgradeHandler._remotes.NotifyPlayer
				if n then n:FireClient(player, "Not enough money! Need $" .. cost) end
				return
			end

			pd.FloorsUnlocked = nextFloor
			baseMgr.applyFloorState(baseModel, nextFloor)

			if nextFloor >= 3 then
				prompt.ActionText = "Fully Upgraded"
				prompt.ObjectText = "All Floors Unlocked"
				prompt.Enabled    = false
			else
				local nextCost = GameConfig.FLOOR_COSTS[nextFloor + 1] or 0
				prompt.ObjectText = "Floor " .. (nextFloor + 1) .. " ($" .. nextCost .. ")"
			end

			local n = UpgradeHandler._remotes.NotifyPlayer
			if n then n:FireClient(player, "Floor " .. nextFloor .. " unlocked!") end
		end)
	end
end

return UpgradeHandler
