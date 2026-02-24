local TimeReward = {}
local Players = game:GetService("Players")

local REWARD_TIERS = {
	{Time = 60,    Amount = 5000,    Rarity = "Uncommon"},
	{Time = 300,   Amount = 25000,   Rarity = "Rare"},
	{Time = 600,   Amount = 75000,   Rarity = "Epic"},
	{Time = 1800,  Amount = 250000,  Rarity = "Legendary"},
	{Time = 3600,  Amount = 600000,  Rarity = "Mythical"},
	{Time = 10800, Amount = 2500000, Rarity = "Secret", IsJackpot = true}
}

local playerClaimed = {}    -- 🎯 NEW: Tracks individual claims { [1]=true, [2]=false... }
local playerStartTimes = {} 
local playerTimelines = {}  

-- 🎲 THE PRE-ROLLER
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
		
		local template, itemName = collectionMgr.pickRandomTemplate(tierData.Rarity)
		itemName = itemName or "Mystery Item"
		
		timeline[i] = {ItemName = itemName, Mutation = mut, IsShiny = isShiny, IsBig = isBig}
	end
	return timeline
end

function TimeReward.init(remotes, baseMgr, collectionMgr)
	print("💎 [TimeReward] Independent Timeline Initialized!")

	remotes.ClaimTimeReward.OnServerEvent:Connect(function(player)
		-- Initialize if first time
		if not playerTimelines[player] then
			playerTimelines[player] = generateRandomTimeline(collectionMgr)
			playerClaimed[player] = {}
			playerStartTimes[player] = tick()
		end
		
		local now = tick()
		local elapsed = now - playerStartTimes[player]
		
		-- 1. Find the tier they are CURRENTLY waiting for
		local tierToClaim = 1
		for i = 1, #REWARD_TIERS do
			if not playerClaimed[player][i] then
				tierToClaim = i
				break
			end
		end

		local data = REWARD_TIERS[tierToClaim]
		
		-- 2. Logic: Process the claim if the time is met
		if elapsed >= (data.Time - 2) then
			print("✅ [Server] Rewarding " .. player.Name .. " for Tier " .. tierToClaim)
			
			playerClaimed[player][tierToClaim] = true
			baseMgr.addMoney(player, data.Amount)
			
			local rolledData = playerTimelines[player][tierToClaim]
			
			-- 🎯 FIX: Pass the Mutation, IsBig, and IsShiny traits to the Backpack!
			collectionMgr.addToBackpack(
				player, 
				rolledData.ItemName, 
				data.Rarity, 
				1, 
				rolledData.Mutation, 
				rolledData.IsBig, 
				rolledData.IsShiny
			)

			-- If all 6 are done, reset the whole 3-hour cycle
			if tierToClaim == 6 then
				playerClaimed[player] = {}
				playerStartTimes[player] = tick()
				playerTimelines[player] = generateRandomTimeline(collectionMgr)
				elapsed = 0
			end
		end

		-- 🎯 THE FIX: Re-calculate the NEXT tier to send back to the client
		-- This ensures the Client knows to start the NEXT countdown immediately.
		local nextTier = 1
		for i = 1, #REWARD_TIERS do
			if not playerClaimed[player][i] then
				nextTier = i
				break
			end
		end

		-- Sync back with the UPDATED nextTier
		remotes.ClaimTimeReward:FireClient(player, elapsed, playerClaimed[player], playerTimelines[player], nextTier)
	end)
	
	Players.PlayerRemoving:Connect(function(player)
		playerClaimed[player] = nil
		playerStartTimes[player] = nil
		playerTimelines[player] = nil
	end)
end

return TimeReward