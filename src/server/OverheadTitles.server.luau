local Players = game:GetService("Players")

-- Helper to format the numbers with commas
local function formatNumber(n)
	return tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

local function updateOverhead(player, char)
	local head = char:FindFirstChild("Head")
	if not head then return end

	local guiName = "RarestFindTitle"
	local billboard = head:FindFirstChild(guiName)

	-- Create the UI if it doesn't exist yet
	-- Create the UI if it doesn't exist yet
	if not billboard then
		billboard = Instance.new("BillboardGui")
		billboard.Name = guiName
		billboard.Adornee = head
		
		-- 📏 SIZE: Shrunk from 300x50 down to 200x35 for a sleeker look
		billboard.Size = UDim2.new(0, 200, 0, 35) 
		
		-- 📏 HEIGHT PLACEMENT: 
		-- Default Roblox names float around 2.5 studs above the head.
		-- Setting this to 1.2 tucks it neatly UNDER the default name, resting just above the head.
		billboard.StudsOffset = Vector3.new(0, 8, 0) 
		
		billboard.MaxDistance = 100 -- Shrunk slightly so it fades out sooner
		billboard.AlwaysOnTop = false 
		billboard.ResetOnSpawn = false
		
		local textLabel = Instance.new("TextLabel")
		textLabel.Size = UDim2.new(1, 0, 1, 0)
		textLabel.BackgroundTransparency = 1
		textLabel.Font = Enum.Font.GothamBlack
		textLabel.TextScaled = true
		textLabel.RichText = true
		textLabel.Parent = billboard
		
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 1.5 -- Slightly thinner stroke for smaller text
		stroke.Color = Color3.new(0, 0, 0)
		stroke.Parent = textLabel
		
		billboard.Parent = head
	end

	-- Grab the data from the player's attributes
	local val = player:GetAttribute("RarestFindValue") or 0
	local name = player:GetAttribute("RarestFindName") or ""
	local textLabel = billboard:FindFirstChildWhichIsA("TextLabel")
	
	-- Update the text
	if val > 0 then
		textLabel.Text = "🏆 <font color='#FFD700'>" .. name .. "</font>\n<font color='#FFFFFF' size='14'>1 in " .. formatNumber(val) .. "</font>"
	else
		textLabel.Text = "" -- Keep it invisible if they have no record yet
	end
end

-- Hook it up to players joining and respawning
Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(char)
		task.wait(1) -- Wait a second for the character to fully load into the world
		updateOverhead(player, char)
	end)
	
	-- 🔔 LIVE UPDATE: If they find a new record while playing, update the text instantly!
	player:GetAttributeChangedSignal("RarestFindValue"):Connect(function()
		if player.Character then
			updateOverhead(player, player.Character)
		end
	end)
end)