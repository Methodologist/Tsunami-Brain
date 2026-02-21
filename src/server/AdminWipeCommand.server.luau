local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")

-- Your specific Developer ID
local DEV_ID = 10161795740 

-- Make sure this perfectly matches the name in your GameConfig
local DATA_STORE_NAME = "HallwayTsunami_v11" 

Players.PlayerAdded:Connect(function(player)
	-- Only connect the chat listener if the person joining is YOU
	if player.UserId == DEV_ID then
		
		player.Chatted:Connect(function(message)
			-- The secret command you will type in the live chat
			-- ... (keep the top part of your script the same)
            if message == "/wipe me" then
                local ds = DataStoreService:GetDataStore(DATA_STORE_NAME)
                local key = "PlayerData_" .. player.UserId
                
                -- 1. 🔥 THE KEY FIX: Clear local server memory FIRST
                -- This stops BaseManager.saveData from having anything to save when you leave.
                local BaseManager = require(game.ServerScriptService.Server.BaseManager)
                if BaseManager then
                    -- This effectively "empties" your profile in the server's mind
                    BaseManager.releaseBase(player) 
                end

                local success, err = pcall(function()
                    -- 2. Wipe the actual DataStore
                    ds:RemoveAsync(key)
                    
                    -- 3. Wipe the leaderboards
                    DataStoreService:GetOrderedDataStore("GlobalMoneyLeaderboard"):RemoveAsync(player.UserId)
                    DataStoreService:GetOrderedDataStore("GlobalSpeedLeaderboard"):RemoveAsync(player.UserId)
                end)
                
                if success then
                    player:Kick("✅ Live data and local memory wiped! Rejoin now.")
                else
                    warn("❌ Wipe failed: " .. tostring(err))
                end
            end
		end)
	end
end)