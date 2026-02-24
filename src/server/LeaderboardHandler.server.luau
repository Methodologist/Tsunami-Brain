local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local MoneyStore = DataStoreService:GetOrderedDataStore("GlobalMoneyLeaderboard")
local SpeedStore = DataStoreService:GetOrderedDataStore("GlobalSpeedLeaderboard")

-- 🎯 Locate the boards
local MoneyBoard = workspace.Map.Leaderboards:WaitForChild("MoneyLeaderboard")
local SpeedBoard = workspace.Map.Leaderboards:WaitForChild("SpeedLeaderboard")

local function formatNumber(amount)
	if amount >= 1000000 then return string.format("%.1fM", amount / 1000000)
	elseif amount >= 1000 then return string.format("%.1fK", amount / 1000)
	else return tostring(amount) end
end

local function updateBoard(boardModel, dataStore, prefix, suffix)
	-- 🔍 DEEP FIND: This looks through the whole model for the ScrollingFrame
	local scrollingFrame = boardModel:FindFirstChild("ScrollingFrame", true)
	
	if not scrollingFrame then
		warn("❌ CRITICAL: Could not find 'ScrollingFrame' anywhere inside " .. boardModel.Name)
		return
	end
	
	print("🎯 Found ScrollingFrame for " .. boardModel.Name .. ". Cleaning dummy data...")

	-- 1. HIDE DUMMY TEMPLATES (Forces 'crisjandro10' to invisible)
	for _, child in pairs(scrollingFrame:GetChildren()) do
		if child:IsA("Frame") and string.find(child.Name:lower(), "template") then
			child.Visible = false
		end
	end
	
	-- 2. FETCH DATA
	local success, pages = pcall(function()
		return dataStore:GetSortedAsync(false, 25)
	end)
	
	if not success then return end
	local topPlayers = pages:GetCurrentPage()
	
	-- 3. CLEAR OLD ENTRIES (Leave templates hidden)
	for _, child in pairs(scrollingFrame:GetChildren()) do
		if child:IsA("Frame") and not string.find(child.Name:lower(), "template") then
			child:Destroy()
		end
	end
	
	-- 4. BUILD REAL ENTRIES
	for rank, data in ipairs(topPlayers) do
		local userId = data.key
		local value = data.value
		local name = "Unknown"
		
		pcall(function()
			name = Players:GetNameFromUserIdAsync(tonumber(userId))
		end)
		
		local templateName = "DefaultTemplate"
		if rank == 1 then templateName = "Top1Template"
		elseif rank == 2 then templateName = "Top2Template"
		elseif rank == 3 then templateName = "Top3Template" end
		
		local template = scrollingFrame:FindFirstChild(templateName) or scrollingFrame:FindFirstChild("DefaultTemplate")
		
		if template then
			local entry = template:Clone()
			entry.Name = "RealEntry_Rank_" .. rank
			entry.Visible = true
			entry.Parent = scrollingFrame
			
			if entry:FindFirstChild("Rank") then entry.Rank.Text = "#" .. rank end
			if entry:FindFirstChild("PlayerName") then entry.PlayerName.Text = name end
			if entry:FindFirstChild("Money") then 
				entry.Money.Text = (prefix or "") .. formatNumber(value) .. (suffix or "") 
			end
		end
	end
end

-- 🔄 THE REFRESH LOOP
task.spawn(function()
	while true do
		local ok, err = pcall(function()
			updateBoard(MoneyBoard, MoneyStore, "$", "")
			updateBoard(SpeedBoard, SpeedStore, "", " Spd")
		end)
		if not ok then warn("🚨 Error: " .. err) end
		task.wait(60)
	end
end)

-- 🚀 FORCE REFRESH ON JOIN
Players.PlayerAdded:Connect(function()
	task.wait(3)
	updateBoard(MoneyBoard, MoneyStore, "$", "")
	updateBoard(SpeedBoard, SpeedStore, "", " Spd")
end)