local DataStoreService = game:GetService("DataStoreService")
local MoneyStore = DataStoreService:GetOrderedDataStore("GlobalMoneyLeaderboard")
local SpeedStore = DataStoreService:GetOrderedDataStore("GlobalSpeedLeaderboard")

local MoneyBoard = workspace:WaitForChild("MoneyLeaderboard")
local SpeedBoard = workspace:WaitForChild("SpeedLeaderboard")

local function updateBoard(boardModel, dataStore, suffix)
	local scrollingFrame = boardModel.Leaderboard.SurfaceGui.Frame.ScrollingFrame
	local template = boardModel.Leaderboard.SurfaceGui.Frame.DefaultTemplate
	
	-- 1. Fetch Top 10
	local pages = dataStore:GetSortedAsync(false, 10)
	local topTen = pages:GetCurrentPage()
	
	-- 2. Clear old entries (but keep the template!)
	for _, child in pairs(scrollingFrame:GetChildren()) do
		if child:IsA("Frame") and child.Name ~= "DefaultTemplate" then
			child:Destroy()
		end
	end
	
	-- 3. Build new entries
	for rank, data in ipairs(topTen) do
		local userId = data.key
		local value = data.value
		local name = "Unknown"
		
		-- Try to get the player's name from their ID
		pcall(function()
			name = game.Players:GetNameFromUserIdAsync(userId)
		end)
		
		local entry = template:Clone()
		entry.Name = "Rank_" .. rank
		entry.Visible = true
		entry.Parent = scrollingFrame
		
		-- Match your explorer names: Rank, PlayerName, Money/Speed
		entry:FindFirstChild("Rank").Text = tostring(rank)
		entry:FindFirstChild("PlayerName").Text = name
		entry:FindFirstChild("Money").Text = tostring(value) .. (suffix or "")
	end
end

-- Update loop (runs every 60 seconds)
task.spawn(function()
	while true do
		pcall(function()
			updateBoard(MoneyBoard, MoneyStore, "$")
			updateBoard(SpeedBoard, SpeedStore, " Spd")
		end)
		task.wait(60)
	end
end)