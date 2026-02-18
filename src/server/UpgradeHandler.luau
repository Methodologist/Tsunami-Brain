--------------------------------------------------------------------------------
--  UpgradeHandler
--  Handles purchasing new floors and major base expansions.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UpgradeHandler = {}

local GameConfig
local remotes
local baseMgr

function UpgradeHandler.init(config, remotesTable, baseManager)
	GameConfig = config
	remotes    = remotesTable
	baseMgr    = baseManager

	-- Listen for a floor purchase request (UI or Part)
	if remotes.BuyUpgrade then
		remotes.BuyUpgrade.OnServerEvent:Connect(function(player, upgradeType)
			if upgradeType == "NextFloor" then
				UpgradeHandler.buyNextFloor(player)
			end
		end)
	end
end

function UpgradeHandler.buyNextFloor(player: Player)
	local pd = baseMgr.getData(player)
	if not pd then return end

	local currentFloors = pd.OtherData.FloorsUnlocked or 1
	local nextFloor = currentFloors + 1
	local cost = GameConfig.FLOOR_COSTS[nextFloor]

	-- 1. Check if there even IS a next floor in the config
	if not cost then
		if remotes.NotifyPlayer then
			remotes.NotifyPlayer:FireClient(player, "All floors already unlocked!")
		end
		return
	end

	-- 2. Check Money
	if baseMgr.spendMoney(player, cost) then
		-- 3. Update Data and Physical Base
		local newTotal = baseMgr.unlockNextFloor(player)
		
		if remotes.NotifyPlayer then
			remotes.NotifyPlayer:FireClient(player, "Floor " .. newTotal .. " Unlocked!")
		end
		
		print("🏗️ [UpgradeHandler] " .. player.Name .. " purchased Floor " .. newTotal)
	else
		if remotes.NotifyPlayer then
			remotes.NotifyPlayer:FireClient(player, "Need $" .. cost .. " for the next floor!")
		end
	end
end

return UpgradeHandler