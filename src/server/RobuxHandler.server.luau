local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local BaseManager = require(game.ServerScriptService.Server.BaseManager)
local CollectionManager = require(game.ServerScriptService.Server.CollectionManager)

-- ── 🆔 CONFIGURATION ──
local PRODUCT_MAP = {
	[3541076890] = {Type = "Speed", Amount = 1},  
	[3541077011] = {Type = "Speed", Amount = 5},  
	[3541077007] = {Type = "Speed", Amount = 10}, 
	[3541102018] = {Type = "Carry", Amount = 1},

	[3541085654] = {Type = "Yoink"}, 
	[3541106974] = {Type = "Yoink"},
	[3541107147] = {Type = "Yoink"},
	[3541107288] = {Type = "Yoink"},
	[3541107934] = {Type = "Yoink"},
	[3541108146] = {Type = "Yoink"},
	[3541108629] = {Type = "Yoink"},
	[3541108839] = {Type = "Yoink"},
	[3541108971] = {Type = "Yoink"},
	[3541109071] = {Type = "Yoink"},
	
	-- 🎁 ADD YOUR 1 ROBUX ID HERE!
	[3543452351] = {Type = "WelcomeBlock"}, 
}

-- 🎁 THE WELCOME BLOCK SPAWN LOGIC
local function spawnWelcomeBlock(player)
	print("🚀 Attempting to drop Welcome Block for " .. player.Name)


	local baseNum = BaseManager.getAssignment(player)
	if not baseNum then 
		warn("❌ Spawning Failed: Player does not have a base assigned yet!")
		return false 
	end 

	local baseModel = workspace.Map.Bases:FindFirstChild("Base" .. baseNum)
	if not baseModel then return false end

	-- 🎯 TARGET THE FRONT DOOR ON THE GROUND
	local frontSign = baseModel:FindFirstChild("Sign", true)
	local dropCenter

	if frontSign then
		local floorLevel = frontSign.Position.Y - 2 
		dropCenter = (frontSign.CFrame * CFrame.new(0, 0, 10)).Position
		dropCenter = Vector3.new(dropCenter.X, floorLevel, dropCenter.Z)
	else
		local cf, size = baseModel:GetBoundingBox()
		dropCenter = cf.Position - Vector3.new(0, (size.Y / 2) - 2, -15)
	end

	local hoverCenter = dropCenter + Vector3.new(0, 10, 0) 
	local spawnPos = hoverCenter + Vector3.new(0, 30, 0) 

	local blockModel = ReplicatedStorage:FindFirstChild("PremiumLuckyBlock")
	if not blockModel then return false end
	
	blockModel = blockModel:Clone()
	blockModel.Name = player.Name .. "_WelcomeBlock"
	
	for _, d in pairs(blockModel:GetDescendants()) do
		if d:IsA("ProximityPrompt") then d:Destroy() end
	end

	blockModel:PivotTo(CFrame.new(spawnPos))
	blockModel.Parent = workspace

	local hoverBaseCFrame = CFrame.new(hoverCenter) * CFrame.Angles(0, math.rad(180), 0)
	local dropTween = TweenService:Create(blockModel.PrimaryPart or blockModel, TweenInfo.new(1.2, Enum.EasingStyle.Bounce), {
		CFrame = hoverBaseCFrame
	})
	
	dropTween:Play()
	dropTween.Completed:Wait()

	local groundAnchor = Instance.new("Part")
	groundAnchor.Size = Vector3.new(2, 2, 2)
	groundAnchor.Position = dropCenter
	groundAnchor.Anchored = true
	groundAnchor.CanCollide = false
	groundAnchor.Transparency = 1
	groundAnchor.Parent = workspace

	local prompt = Instance.new("ProximityPrompt", groundAnchor)
	prompt.ActionText = "Open Premium Block!"
	prompt.ObjectText = "Guaranteed Mythical+"
	prompt.HoldDuration = 1
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 20

	local topAtt = Instance.new("Attachment", blockModel.PrimaryPart or blockModel:FindFirstChildWhichIsA("BasePart"))
	local bottomAtt = Instance.new("Attachment", groundAnchor)

	local beam = Instance.new("Beam", groundAnchor)
	beam.Attachment0 = topAtt
	beam.Attachment1 = bottomAtt
	beam.Width0 = 4 
	beam.Width1 = 1.5 
	beam.FaceCamera = true
	beam.LightEmission = 1

	beam.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), 
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 215, 0)), 
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 150, 0))    
	})

	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5), 
		NumberSequenceKeypoint.new(0.2, 0), 
		NumberSequenceKeypoint.new(0.8, 0), 
		NumberSequenceKeypoint.new(1, 1)    
	})

	local impactLight = Instance.new("PointLight")
	impactLight.Color = Color3.fromRGB(255, 215, 0)
	impactLight.Range = 12
	impactLight.Brightness = 3
	impactLight.Parent = groundAnchor

	task.spawn(function()
		local startTime = tick()
		while blockModel.Parent do
			task.wait()
			local elapsed = tick() - startTime
			local bobOffset = math.sin(elapsed * 2) * 2 
			local rotation = elapsed * 1.5
			blockModel:PivotTo(hoverBaseCFrame * CFrame.new(0, bobOffset, 0) * CFrame.Angles(0, rotation, 0))
		end
		if groundAnchor then groundAnchor:Destroy() end
	end)

	prompt.Triggered:Connect(function(triggerPlayer)
		if triggerPlayer ~= player then return end
		prompt.Enabled = false 

		local template, templateName = CollectionManager.pickRandomTemplate("Mythical")
		if not templateName then
			local folder = ReplicatedStorage.Brainrots.Mythical:GetChildren()
			if #folder > 0 then templateName = folder[math.random(1, #folder)].Name end
		end

		if templateName then
			local success = CollectionManager.addToBackpack(player, templateName, "Mythical", 1, "None", false, false)
			if success then
				local remotes = ReplicatedStorage:FindFirstChild("Remotes")
				local unboxRemote = remotes and remotes:FindFirstChild("ShowUnboxPopup")
				if unboxRemote then
					unboxRemote:FireClient(player, templateName, "Mythical", false, false)
				end

				for _, v in pairs(blockModel:GetDescendants()) do 
					if v:IsA("BasePart") then v.Transparency = 1 end 
				end
				task.wait(1)
				blockModel:Destroy()
			else
				warn("🎒 Backpack full! Loot preserved.")
				prompt.Enabled = true
			end
		end
	end)

	print("✅ Welcome Block successfully dropped!")
	return true
end

-- ── 🛒 THE CASHIER ──
MarketplaceService.ProcessReceipt = function(receiptInfo)
	local player = game.Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end
	
	local data = PRODUCT_MAP[receiptInfo.ProductId]
	if not data then return Enum.ProductPurchaseDecision.NotProcessedYet end

	if data.Type == "Speed" then
		local BaseManager = require(game.ServerScriptService.Server.BaseManager)
		local ShopManager = require(game.ServerScriptService.Server.ShopManager)
		local pd = BaseManager.getData(player)
		if pd and pd.Upgrades then
			pd.Upgrades.SpeedLevel = (pd.Upgrades.SpeedLevel or 0) + data.Amount
			ShopManager.applySpeed(player)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

	elseif data.Type == "Yoink" then
		local itemName   = player:GetAttribute("PendingYoinkName")
		local itemRarity = player:GetAttribute("PendingYoinkRarity") or "Common"
		local itemLevel  = player:GetAttribute("PendingYoinkLevel") or 1
		local itemShiny  = player:GetAttribute("PendingYoinkIsShiny") or false
		local itemBig    = player:GetAttribute("PendingYoinkIsBig") or false
		local itemMut    = player:GetAttribute("PendingYoinkMutation") or "None"
		
		local CollectionManager = require(game.ServerScriptService.Server.CollectionManager)
		if itemName and CollectionManager then
			CollectionManager.addToBackpack(player, itemName, itemRarity, itemLevel, itemMut, itemShiny, itemBig)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

	elseif data.Type == "Carry" then
		local BaseManager = require(game.ServerScriptService.Server.BaseManager)
		local CollectionManager = require(game.ServerScriptService.Server.CollectionManager)
		local pd = BaseManager.getData(player)
		if pd and pd.OtherData then
			pd.OtherData.Carry = (pd.OtherData.Carry or 1) + data.Amount
			CollectionManager.sendCarriedUpdate(player)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		
	-- 🎁 CASE 4: THE 1 ROBUX WELCOME BLOCK (MAX 10)
	elseif data.Type == "WelcomeBlock" then
		local pd = BaseManager.getData(player)
		local boughtCount = 0
		if pd and pd.OtherData then
			boughtCount = pd.OtherData.WelcomeBlocksBought or 0
		end
		
		if boughtCount >= 10 then
			player:SetAttribute("BoughtWelcomeBlock", true)
			return Enum.ProductPurchaseDecision.PurchaseGranted 
		end

		if pd and pd.OtherData then
			-- 1️⃣ UPDATE DATA IMMEDIATELY
			pd.OtherData.WelcomeBlocksBought = boughtCount + 1
			player:SetAttribute("WelcomeBlocksBought", pd.OtherData.WelcomeBlocksBought)
			
			if pd.OtherData.WelcomeBlocksBought >= 10 then
				player:SetAttribute("BoughtWelcomeBlock", true)
			end

			-- 2️⃣ SPAWN VISUALS IN THE BACKGROUND (Stops the script from freezing!)
			task.spawn(function()
				local success = spawnWelcomeBlock(player)
				
				-- 🛡️ FAILSAFE: If the physical block fails to drop (e.g., no base found), give the loot directly!
				if not success then
					warn("⚠️ [RobuxHandler] Failsafe triggered: Could not drop block for " .. player.Name .. ". Giving item directly.")
					local template, templateName = CollectionManager.pickRandomTemplate("Mythical")
					if not templateName then
						local folder = ReplicatedStorage.Brainrots.Mythical:GetChildren()
						if #folder > 0 then templateName = folder[math.random(1, #folder)].Name end
					end
					
					if templateName then
						CollectionManager.addToBackpack(player, templateName, "Mythical", 1, "None", false, false)
						local remotes = ReplicatedStorage:FindFirstChild("Remotes")
						if remotes and remotes:FindFirstChild("NotifyPlayer") then
							remotes.NotifyPlayer:FireClient(player, "🎁 Mythical added directly to your inventory!", Color3.fromRGB(255, 215, 0), 5)
						end
					end
				end
			end)

			-- 3️⃣ TELL ROBLOX THE TRANSACTION IS COMPLETE
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end

	-- 🛡️ FALLBACK: If the script makes it here without granting, tell Roblox we didn't process it!
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- ── 🆔 FINAL CONFIGURATION ──
local MAX_WELCOME_BLOCKS = 10

local function syncWelcomeData(player)
	local pd = nil
	local retries = 0
	
	-- ⏳ Wait for data to exist (Prevents the 0/10 glitch)
	while not pd and retries < 15 do
		pd = BaseManager.getData(player)
		if not pd then
			task.wait(1)
			retries += 1
		end
	end

	if pd and pd.OtherData then
		local boughtCount = pd.OtherData.WelcomeBlocksBought or 0
		
		-- 🎯 Sync attributes to the Client
		player:SetAttribute("WelcomeBlocksBought", boughtCount)
		
		if boughtCount >= MAX_WELCOME_BLOCKS then
			player:SetAttribute("BoughtWelcomeBlock", true)
			print("🚫 " .. player.Name .. " limit reached (10/10).")
		else
			player:SetAttribute("BoughtWelcomeBlock", false)
			print("✅ " .. player.Name .. " synced at " .. boughtCount .. "/10. UI should show.")
		end
	else
		warn("⚠️ syncWelcomeData: Data for " .. player.Name .. " failed to load after 15s.")
	end
end

-- 🏃 Listen for new players joining
game.Players.PlayerAdded:Connect(function(player)
	-- First try after 5 seconds (standard load)
	task.delay(5, function() syncWelcomeData(player) end)
	
	-- Second try after 12 seconds (safety backup for slow servers)
	task.delay(12, function() syncWelcomeData(player) end)
end)

-- 🔄 Safety check for players who joined while the script was starting
for _, player in pairs(game.Players:GetPlayers()) do
	task.spawn(function() syncWelcomeData(player) end)
end