local TimeReward = {}
local Players = game:GetService("Players")

local REWARD_TIERS = {
	{Time = 60,    Amount = 500,    Rarity = "Uncommon"},
	{Time = 300,   Amount = 2500,   Rarity = "Rare"},
	{Time = 600,   Amount = 7500,   Rarity = "Epic"},
	{Time = 1800,  Amount = 25000,  Rarity = "Legendary"},
	{Time = 3600,  Amount = 60000,  Rarity = "Mythical"},
	{Time = 10800, Amount = 250000, Rarity = "Cosmic", IsJackpot = true}
}

local playerTiers = {} 
local playerStartTimes = {} 
local playerTimelines = {} 

-- 🎲 THE PRE-ROLLER: Now includes the specific Item Name!
local function generateRandomTimeline(collectionMgr)
	local timeline = {}
	for i = 1, #REWARD_TIERS do
		local tierData = REWARD_TIERS[i]
		local mut = "None"
		local mRoll = math.random(1, 100)
		local bonus = (i - 1) * 8 
		
		if mRoll + bonus > 98 then mut = "Galaxy"
		elseif mRoll + bonus > 90 then mut = "Nuclear"
		elseif mRoll + bonus > 75 then mut = "Diamond"
		elseif mRoll + bonus > 55 then mut = "Blood"
		elseif mRoll + bonus > 35 then mut = "Gold"
		elseif mRoll + bonus > 15 then mut = "Emerald"
		end
		
		local isShiny = (math.random(1, 100) <= 10) or (i == 6)
		local isBig = (math.random(1, 100) <= 25) or (i == 6)
		
		-- 🎯 Pre-roll the physical item from your CollectionManager!
		local template, itemName = collectionMgr.pickRandomTemplate(tierData.Rarity)
		itemName = itemName or "Mystery Item" -- Fallback just in case
		
		-- Store everything
		timeline[i] = {ItemName = itemName, Mutation = mut, IsShiny = isShiny, IsBig = isBig}
	end
	return timeline
end

function TimeReward.init(remotes, baseMgr, collectionMgr)
	print("💎 [TimeReward] Randomized Timeline Initialized!")

	remotes.ClaimTimeReward.OnServerEvent:Connect(function(player)
		-- 🎯 Pass collectionMgr so it can pick the items
		if not playerTimelines[player] then
			playerTimelines[player] = generateRandomTimeline(collectionMgr)
		end
		
		local tierIndex = playerTiers[player] or 1
		local data = REWARD_TIERS[tierIndex]
		local now = tick()
		
		if not playerStartTimes[player] then
			playerStartTimes[player] = now
			remotes.ClaimTimeReward:FireClient(player, data.Time, tierIndex, playerTimelines[player])
			return
		end

		local elapsed = now - playerStartTimes[player]
		local remaining = data.Time - elapsed

		if elapsed < (data.Time - 5) then
			remotes.ClaimTimeReward:FireClient(player, math.max(1, remaining), tierIndex, playerTimelines[player])
			return
		end

		-- 3. SUCCESS! Give the PRE-ROLLED item!
		print("✅ [Server] Rewarding " .. player.Name .. " for Tier " .. tierIndex)
		baseMgr.addMoney(player, data.Amount)
		
		-- 🎯 Extract the pre-rolled data
		local rolledData = playerTimelines[player][tierIndex]
		local itemName = rolledData.ItemName
		local mutation = rolledData.Mutation
		
		-- Send the exact pre-rolled item to the backpack
		collectionMgr.addToBackpack(player, itemName, data.Rarity, 1, mutation, data.IsJackpot, rolledData.IsShiny, rolledData.IsBig)

		-- 4. Advance Tier
		local nextTier = tierIndex + 1
		if nextTier > #REWARD_TIERS then
			nextTier = 1
			playerTimelines[player] = generateRandomTimeline(collectionMgr) 
			playerStartTimes[player] = tick() -- 🎯 ONLY reset time if they finish the full 3-hour loop
		end
		
		playerTiers[player] = nextTier
		-- 🎯 REMOVED the old playerStartTimes reset from here so it remains continuous!
		
		local nextData = REWARD_TIERS[nextTier]
		local newRemaining = nextData.Time - (tick() - playerStartTimes[player])
		
		remotes.ClaimTimeReward:FireClient(player, math.max(0, newRemaining), nextTier, playerTimelines[player])
	end)
	
	Players.PlayerRemoving:Connect(function(player)
		playerTiers[player] = nil
		playerStartTimes[player] = nil
		playerTimelines[player] = nil
	end)
end

return TimeReward