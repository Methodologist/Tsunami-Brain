--------------------------------------------------------------------------------
--  HUDClient – Notifications, Inventory Sync, & Shop UI Logic
--  ROBUST VERSION: Separates UI Display from Input Logic to prevent freezing.
--------------------------------------------------------------------------------

local Players                = game:GetService("Players")
local TweenService           = game:GetService("TweenService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local MarketplaceService = game:GetService("MarketplaceService")

local HUDClient = {}
local giftSelector    = nil -- The sender's inventory picker
local giftRequest     = nil -- The receiver's Accept/Decline popup
local rewardWindow    = nil
local rewardTimerActive = false -- 🎯 ADD THIS HERE

local GameConfig
local remotes
local player    = Players.LocalPlayer
local playerGui

-- ── State Mirrors ──────────────────────────────────────────────────────────────
local localBackpack   = {} 
local localCarried    = {}
local currentMaxCarry = 1 -- Default memory

local YOINK_PRODUCT_ID = 3541085654

-- ── UI References (Cached for speed) ───────────────────────────────────────────
local tabsGui         = nil
local notificationGui = nil
local globalNotifGui  = nil

-- ── Time Reward State ──────────────────────────────────────────────────────────
local timeRemaining = 0
local canClaimReward = false
local giftIcon = nil -- Will be cached in findGuis

-- ── Rarity Colors ──────────────────────────────────────────────────────────────
local RARITY_COLORS = {
	Common    = Color3.fromRGB(180, 180, 180),
	Uncommon  = Color3.fromRGB(85, 255, 127),
	Rare      = Color3.fromRGB(50, 150, 255),
	Epic      = Color3.fromRGB(180, 60, 255),
	Legendary = Color3.fromRGB(255, 170, 0),
	Mythical  = Color3.fromRGB(255, 50, 100),
	Secret    = Color3.fromRGB(255, 0, 0),
	Divine    = Color3.fromRGB(255, 215, 0),
}

-- ═══════════════════════════════════════════════════════════════════════════════
--  1. UI FINDER (Runs once at startup)
-- ═══════════════════════════════════════════════════════════════════════════════
local function findGuis()
	playerGui = player:WaitForChild("PlayerGui", 10)
	if not playerGui then warn("[HUDClient] PlayerGui missing!") return end

	-- ── YOUR ACTUAL CONTAINERS ──
	tabsGui         = playerGui:WaitForChild("Tabs", 5)
	notificationGui = playerGui:WaitForChild("Notification", 5)
	globalNotifGui  = playerGui:WaitForChild("GlobalNotifications", 5)
	
	-- ── 🎁 GIFTING & TRADING UI ──
	-- These are separate ScreenGuis in your Explorer
	giftRequest  = playerGui:WaitForChild("GiftRequest", 5)
	tradeRequest = playerGui:WaitForChild("TradeRequest", 5)
    
	-- ⚠️ This is the one we still need to create for the SENDER
	giftSelector = playerGui:FindFirstChild("GiftSelector") 

	if not giftRequest then warn("[HUDClient] 'GiftRequest' ScreenGui not found!") end
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  2. NOTIFICATIONS & ALERTS
-- ═══════════════════════════════════════════════════════════════════════════════
function HUDClient.showNotification(text, color, duration)
	if notificationGui then
		local label = notificationGui:FindFirstChildWhichIsA("TextLabel", true)
		if label then
			label.Text = text
			label.TextColor3 = color or Color3.new(1,1,1)
			label.Visible = true
			if label.Parent and label.Parent:IsA("GuiObject") then label.Parent.Visible = true end
			notificationGui.Enabled = true

			task.delay(duration or 3, function()
				if label.Text == text then
					label.Visible = false
					if label.Parent and label.Parent:IsA("GuiObject") then label.Parent.Visible = false end
				end
			end)
		end
	end
end

function HUDClient.showGlobalAlert(pName, bName, rarity)
	HUDClient.showNotification(pName .. " found " .. bName .. " (" .. rarity .. ")!", RARITY_COLORS[rarity])
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  3. SHOP DISPLAY LOGIC (Carry & Speed)
-- ═══════════════════════════════════════════════════════════════════════════════

local SUFFIXES = {"", "k", "M", "B", "T"}
local function formatMoney(n)
	if n < 1000 then return tostring(math.floor(n)) end
	local i = math.floor(math.log10(n) / 3)
	return string.format("%.2f %s", n / (10^(i*3)), SUFFIXES[i+1] or "")
end

local function updateCarryDisplays(capacityLimit)
	if not tabsGui then return end
	local shop = tabsGui:FindFirstChild("CarryShop")
	if not shop then return end
	
	local frame = shop:FindFirstChild("Carry")
	if not frame then return end
	
	-- 1. Find the Text Object (Label OR Button)
	local buyFrame = frame:FindFirstChild("Buy")
	local priceText = nil
	
	if buyFrame then
		-- Try to find a Label first, otherwise use the Button itself
		priceText = buyFrame:FindFirstChildWhichIsA("TextLabel", true) 
			or buyFrame:FindFirstChildWhichIsA("TextButton", true)
	end
	
	-- Default to 1 if nil
	local currentLimit = capacityLimit or currentMaxCarry or 1
	local maxLevel = GameConfig.MAX_CARRY_LEVEL or 10
	
	if frame then
		-- Update Capacity Text
		if frame:FindFirstChild("CurrentCarry") then 
			frame.CurrentCarry.Text = currentLimit .. " Items" 
		end
		
		if frame:FindFirstChild("NextCarry") then 
			if currentLimit >= maxLevel then
				frame.NextCarry.Text = "MAX"
			else
				frame.NextCarry.Text = (currentLimit + 1) .. " Items" 
			end
		end
		
		-- Update Price Text
		if priceText then
			if currentLimit >= maxLevel then
				priceText.Text = "SOLD OUT"
			else
				-- Formula: 500k * 2^(Level - 1)
				-- Level 1: 500k
				-- Level 2: 1M
				-- Level 3: 2M
				local base = GameConfig.CARRY_BASE_COST or 500000
				local cost = base * math.pow(3, currentLimit - 1)
				priceText.Text = "$" .. formatMoney(cost)
			end
		end
	end
end

local function updateShopDisplays(currentSpeedLevel)
	if not tabsGui then return end
	local shopFrame = tabsGui:FindFirstChild("SpeedShop")
	if not shopFrame then return end
	
	local level = currentSpeedLevel or 0
	local baseSpd = GameConfig.BASE_WALK_SPEED or 18
	
	local function updateTier(frameName, amount)
		local frame = shopFrame:FindFirstChild(frameName)
		if not frame then return end
		
		-- 1. Find the Text Labels for Speed Levels
		local currL = frame:FindFirstChild("CurrentSpeed", true)
		local nextL = frame:FindFirstChild("NextSpeed", true)
		
		-- 2. Find the Price Text (recursive search to be safe)
		local buyF  = frame:FindFirstChild("Buy")
		local pText = buyF and (buyF:FindFirstChildWhichIsA("TextLabel", true) or buyF:FindFirstChildWhichIsA("TextButton", true))
		
		-- 3. Update the Speed Texts (HUD format)
		if currL then currL.Text = tostring(baseSpd + level) .. " Speed" end
		if nextL then 
			if level + amount > (GameConfig.MAX_SPEED_LEVEL or 100) then
				nextL.Text = "MAX"
			else
				nextL.Text = tostring(baseSpd + level + amount) .. " Speed" 
			end
		end
		
		-- 4. Update the Price
		if pText then
			if level + amount > (GameConfig.MAX_SPEED_LEVEL or 100) then
				pText.Text = "MAX"
			else
				local baseCost = GameConfig.SPEED_BASE_COST or 800
				local totalCost = 0
				for i = 0, (amount - 1) do
					totalCost += baseCost * math.pow(1.25, level + i)
				end
				pText.Text = "$" .. formatMoney(math.floor(totalCost))
			end
		end
	end

	-- Update all three tiers
	updateTier("Speed1", 1)
	updateTier("Speed2", 5)
	updateTier("Speed3", 10)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  3.5 TIME REWARDS DISPLAY
-- ═══════════════════════════════════════════════════════════════════════════════
local function startTimeRewardLoop()
	while not giftIcon do task.wait(0.5) end
	local timerLabel = giftIcon:FindFirstChild("Timer", true)
	local uiScale = giftIcon:FindFirstChildWhichIsA("UIScale") or Instance.new("UIScale", giftIcon)

	task.spawn(function()
		while true do
			task.wait(1)
			local popupBtn = rewardWindow and rewardWindow.MainFrame:FindFirstChild("ClaimButton")
			
			if timeRemaining > 0 then
				canClaimReward = false
				timeRemaining -= 1
				local timeStr = string.format("%02d:%02d", math.floor(timeRemaining / 60), timeRemaining % 60)

				if timerLabel then timerLabel.Text = timeStr end
				if popupBtn then 
					popupBtn.Text = timeStr 
					popupBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
				end
			else
				canClaimReward = true
				if timerLabel then timerLabel.Text = "CLAIM!" end
				if popupBtn then 
					popupBtn.Text = "CLAIM NOW!" 
					popupBtn.BackgroundColor3 = Color3.fromRGB(50, 180, 50) 
				end
				uiScale.Scale = 1.1 + (math.sin(tick() * 5) * 0.1)
			end
		end
	end)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  4. DATA SYNC (The "Radio Receiver")
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.updateBackpack(backpack)
	localBackpack = backpack or {}
	print("🎒 [HUDClient] Backpack Mirror Updated! Total items: " .. #localBackpack)
	
	-- 🔄 If the Gift Selector is open, update the buttons immediately
	if giftSelector and giftSelector.Enabled then
		local targetId = giftSelector:GetAttribute("TargetPlayerId")
		if targetId then
			local target = Players:GetPlayerByUserId(targetId)
			if target then
				HUDClient.renderGiftSelector(target)
			end
		end
	end
end

function HUDClient.updateCarried(carried, maxCarry)
	localCarried = carried
	
	-- 1. SAVE TO MEMORY
	if maxCarry then currentMaxCarry = maxCarry end
	
	-- 2. Update HUD
	if tabsGui then
		local label = tabsGui:FindFirstChild("Carrying", true) and tabsGui.Carrying:FindFirstChild("CarryingAmount", true)
		if label then label.Text = #carried .. "/" .. currentMaxCarry end
	end
	
	-- 3. Update Shop
	updateCarryDisplays(currentMaxCarry)
end

local function buildInventoryUI()
	if not tabsGui then return end
	
	local inv = tabsGui:FindFirstChild("Inventory")
	if not inv then
		-- 1. Create the Main Frame
		inv = Instance.new("Frame")
		inv.Name = "Inventory"
		inv.Size = UDim2.new(0, 300, 0, 400)
		inv.Position = UDim2.new(0.5, -150, 0.5, -200)
		inv.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
		inv.BorderSizePixel = 0
		inv.Visible = false
		inv.Parent = tabsGui
		
		-- Add a Corner for style
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = inv

		-- 2. Create the Title
		local title = Instance.new("TextLabel")
		title.Name = "Title"
		title.Text = "INVENTORY"
		title.Size = UDim2.new(1, 0, 0, 40)
		title.BackgroundTransparency = 1
		title.TextColor3 = Color3.new(1, 1, 1)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 18
		title.Parent = inv

		-- ❌ Create a Close Button
		local close = Instance.new("TextButton")
		close.Name = "Close"
		close.Text = "X"
		close.Size = UDim2.new(0, 30, 0, 30)
		close.Position = UDim2.new(1, -35, 0, 5)
		close.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
		close.TextColor3 = Color3.new(1, 1, 1)
		close.Font = Enum.Font.GothamBold
		close.Parent = inv
		
		-- Wire it up immediately
		close.Activated:Connect(function()
			inv.Visible = false
		end)

		-- 3. Create the Scrolling List (CRITICAL)
		local list = Instance.new("ScrollingFrame")
		list.Name = "ItemList"
		list.Size = UDim2.new(1, -20, 1, -60)
		list.Position = UDim2.new(0, 10, 0, 50)
		list.BackgroundTransparency = 1
		list.ScrollBarThickness = 4
		list.AutomaticCanvasSize = Enum.AutomaticSize.Y
		list.CanvasSize = UDim2.new(0, 0, 0, 0)
		list.Parent = inv

		-- Add Layout so items stack
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 5)
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.Parent = list
		
		print("🔨 [HUDClient] Inventory UI Auto-Built!")
	end
	return inv
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  5. PROMPT & BUTTON WIRING (Guaranteed Connection)
-- ═══════════════════════════════════════════════════════════════════════════════

local function setupInteractions()
	-- ── 1. WIRE THE DROP BUTTON (Do this ONCE) ──
	local dropGui = playerGui:WaitForChild("DropGui", 10)
	if dropGui then
		local frame = dropGui:FindFirstChild("Frame")
		-- Find the button (could be an ImageButton or TextButton)
		local dropBtn = frame and (frame:FindFirstChildWhichIsA("ImageButton") or frame:FindFirstChildWhichIsA("TextButton"))
		
		if dropBtn then
			dropBtn.Activated:Connect(function()
				if remotes.DropItem then
					remotes.DropItem:FireServer()
				end
			end)
		end
	end
    -- ... (Keep the rest of setupInteractions exactly as it is)

	-- ── 1.5 WIRE THE TRADE ACCEPT/DECLINE BUTTONS ──
	if giftRequest then
		-- Search for GuiButtons (TextButton or ImageButton) inside the UI
		local acceptBtn = giftRequest:FindFirstChildWhichIsA("GuiButton", true)
		-- If the first button found is named Decline, we need to specifically search for Accept
		if acceptBtn and acceptBtn.Name ~= "Accept" and acceptBtn.Name ~= "Yes" then
			local acceptFrame = giftRequest:FindFirstChild("Accept", true)
			if acceptFrame then acceptBtn = acceptFrame:FindFirstChildWhichIsA("GuiButton", true) end
		end

		local declineBtn = nil
		local declineFrame = giftRequest:FindFirstChild("Decline", true)
		if declineFrame then 
			declineBtn = declineFrame:IsA("GuiButton") and declineFrame or declineFrame:FindFirstChildWhichIsA("GuiButton", true)
		end
		
		-- Fallback if exact names aren't used
		if not declineBtn then
			for _, obj in pairs(giftRequest:GetDescendants()) do
				if obj:IsA("GuiButton") and obj ~= acceptBtn then
					declineBtn = obj
					break
				end
			end
		end

		-- Find this inside your HUDClient setupInteractions()
		if acceptBtn then
			acceptBtn.Activated:Connect(function()
				local senderId = giftRequest:GetAttribute("SenderId")
				if senderId and remotes.RespondToGift then
					remotes.RespondToGift:FireServer(senderId, true)
				end
				-- 🛑 CLOSE IMMEDIATELY
				giftRequest.Enabled = false 
			end)
		end

		if declineBtn then
			declineBtn.Activated:Connect(function()
				local senderId = giftRequest:GetAttribute("SenderId")
				if senderId and remotes.RespondToGift then
					remotes.RespondToGift:FireServer(senderId, false)
				end
				giftRequest.Enabled = false
			end)
		end
	end

	-- ── 2. PROXIMITY PROMPTS ──
	ProximityPromptService.PromptTriggered:Connect(function(prompt, tp)
		if tp ~= player then return end
		
		if not tabsGui or not tabsGui.Parent then findGuis() end
		if not tabsGui then return end
		
		if prompt.Name == "SpeedPrompt" then
			local sShop = tabsGui:FindFirstChild("SpeedShop")
			if sShop then sShop.Visible = true end
			
		elseif prompt.Name == "CarryPrompt" then 
			local cShop = tabsGui:FindFirstChild("CarryShop")
			if cShop then 
				cShop.Visible = true
				updateCarryDisplays(currentMaxCarry)
				if remotes.UpdateCarried then remotes.UpdateCarried:FireServer() end
			end
		end
	end)

	-- ── 3. HIDE TRADE PROMPT ON SELF ──
	ProximityPromptService.PromptShown:Connect(function(prompt)
		if prompt.Name == "GiftPrompt" then
			local promptParent = prompt:GetAttribute("OwnerId") or (prompt.Parent and prompt.Parent.Parent and prompt.Parent.Parent:IsA("Player") and prompt.Parent.Parent.UserId)
			if promptParent == player.UserId then
				prompt.Enabled = false
			end
		end
	end)

	-- ── 4. SHOP BUY BUTTONS ──
	if tabsGui then
		local carryShop = tabsGui:WaitForChild("CarryShop", 5)
		if carryShop then
			local close = carryShop:FindFirstChild("Close")
			if close then close.Activated:Connect(function() carryShop.Visible = false end) end
			
			local carryFrame = carryShop:FindFirstChild("Carry")
			if carryFrame then
				local buyBtn = carryFrame:FindFirstChild("Buy") and carryFrame.Buy:FindFirstChildWhichIsA("TextButton", true)
				if buyBtn then
					buyBtn.Activated:Connect(function() remotes.BuyCarry:FireServer() end)
				end

				local buyRobux = carryFrame:FindFirstChild("BuyRobux")
				local robuxBtn = buyRobux and buyRobux:FindFirstChild("TextButton")
				if robuxBtn then
					robuxBtn.Activated:Connect(function()
						MarketplaceService:PromptProductPurchase(player, 3541102018)
					end)
				end
			end
		end

		local speedShop = tabsGui:WaitForChild("SpeedShop", 5)
		if speedShop then
			local close = speedShop:FindFirstChild("Close")
			if close then close.Activated:Connect(function() speedShop.Visible = false end) end
			
			local function link(tierName)
				local f = speedShop:FindFirstChild(tierName)
				local b = f and f:FindFirstChild("Buy") and f.Buy:FindFirstChildWhichIsA("TextButton", true)
				if b then 
					b.Activated:Connect(function() 
						if remotes and remotes.BuySpeed then remotes.BuySpeed:FireServer(tierName) end
					end) 
				end
			end
			link("Speed1") link("Speed2") link("Speed3")
		end
	end
end

local function setupStatHooks()
	if not playerGui then return end
	
	-- 1. Find the Main Screen
	local screenGui = playerGui:WaitForChild("ScreenGui", 10)
	
	-- 🎯 FIX: Explicitly find and set giftIcon for the countdown loop
	giftIcon = screenGui:FindFirstChild("Gift", true)
	if giftIcon then
		print("✅ [HUDClient] Gift Icon found and hooked.")
	end

	-- 2. THE SPEED & SHOP HEARTBEAT
	local function hook(char)
		local humanoid = char:WaitForChild("Humanoid", 10)
		if not humanoid then return end
		
		local function update()
			local currentSpeed = humanoid.WalkSpeed
			
			-- Update Outside HUD
			local speedLabel = screenGui:FindFirstChild("Speed", true)
			if speedLabel then
				speedLabel.Text = "⚡ " .. math.floor(currentSpeed)
			end
			
			-- Update Shop Levels
			local base = GameConfig.BASE_WALK_SPEED or 18
			local lvl = math.floor(currentSpeed - base)
			if lvl < 0 then lvl = 0 end
			
			pcall(function()
				updateShopDisplays(lvl)
			end)
		end
		
		humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(update)
		update() 
	end
	
	if player.Character then task.spawn(hook, player.Character) end
	player.CharacterAdded:Connect(hook)

	-- 3. MONEY SYNC
	task.spawn(function()
		local ls = player:WaitForChild("leaderstats", 10)
		local m = ls and ls:WaitForChild("Money", 10)
		local moneyLabel = screenGui:FindFirstChild("Money", true)
		if m and moneyLabel then
			moneyLabel.Text = "$" .. formatMoney(m.Value)
			m.Changed:Connect(function(v) moneyLabel.Text = "$" .. formatMoney(v) end)
		end
	end)
end

-- ── 🤝 LIVE TRADE UI BUILDER ──
-- ── 🤝 LIVE TRADE UI BUILDER ──
local liveTradeUI = nil

function HUDClient.renderGiftSelector(targetPlayerRaw)
	print("🖥️ [HUDClient] Signal received to open Trade UI!")
	
	-- 🛡️ SAFETY NET: Check if the server sent a Player Object or a String Name
	local targetPlayerName = typeof(targetPlayerRaw) == "Instance" and targetPlayerRaw.Name or tostring(targetPlayerRaw)
	
	-- 🗑️ TRASH COMPACTOR: Destroy old UIs
	if liveTradeUI then liveTradeUI:Destroy() end
	local stuckGui = playerGui:FindFirstChild("LiveTradeUI")
	if stuckGui then stuckGui:Destroy() end

	-- 🛠️ 1. AUTO-BUILD THE WINDOW
	local sg = Instance.new("ScreenGui")
	sg.Name = "LiveTradeUI"
	sg.ResetOnSpawn = true
	sg.Enabled = false
	sg.Parent = playerGui
	liveTradeUI = sg

	local frame = Instance.new("Frame", sg)
	frame.Name = "MainFrame"
	frame.Size = UDim2.new(0, 600, 0, 450)
	frame.Position = UDim2.new(0.5, -300, 0.5, -225)
	frame.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

	-- 🌈 STYLING
	local gradient = Instance.new("UIGradient", frame)
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(45, 45, 45)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(25, 25, 25))
	})
	gradient.Rotation = 45

	local frameStroke = Instance.new("UIStroke", frame)
	frameStroke.Thickness = 3
	frameStroke.Color = Color3.fromRGB(150, 150, 150)
	frameStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

	-- 📋 2. INVENTORY LIST
	local invList = Instance.new("ScrollingFrame")
	invList.Name = "InventoryList" 
	invList.Size = UDim2.new(0.95, 0, 0.25, 0)
	invList.Position = UDim2.new(0.025, 0, 0.72, 0)
	invList.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	invList.ScrollBarThickness = 6
	invList.Parent = frame -- Attached to the only frame we have!
	
	local l3 = Instance.new("UIGridLayout", invList)
	l3.CellSize = UDim2.new(0, 130, 0, 40)
	l3.CellPadding = UDim2.new(0, 5, 0, 5)

	-- 📝 3. TITLES & BUTTONS
	local title = Instance.new("TextLabel", frame)
	title.Text = "TRADING WITH " .. string.upper(targetPlayerName)
	title.Size = UDim2.new(1, 0, 0, 40)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 20

	local close = Instance.new("TextButton", frame)
	close.Name = "CancelBtn"
	close.Text = "CANCEL"
	close.Size = UDim2.new(0, 80, 0, 30)
	close.Position = UDim2.new(1, -90, 0, 5)
	close.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
	close.TextColor3 = Color3.new(1, 1, 1)
	close.Font = Enum.Font.GothamBold
	Instance.new("UICorner", close)
	close.Activated:Connect(function() 
		if remotes.UpdateTrade then remotes.UpdateTrade:FireServer("Cancel") end
	end)

	-- Offer Panels
	local p1Frame = Instance.new("Frame", frame)
	p1Frame.Name = "MyOfferFrame"
	p1Frame.Size = UDim2.new(0.45, 0, 0.4, 0)
	p1Frame.Position = UDim2.new(0.025, 0, 0.1, 0)
	p1Frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
	Instance.new("UICorner", p1Frame)
	
	local p1List = Instance.new("ScrollingFrame", p1Frame)
	p1List.Name = "OfferList"
	p1List.Size = UDim2.new(1, -10, 1, -30)
	p1List.Position = UDim2.new(0, 5, 0, 25)
	p1List.BackgroundTransparency = 1
	Instance.new("UIListLayout", p1List).Padding = UDim.new(0, 2)

	local p2Frame = Instance.new("Frame", frame)
	p2Frame.Name = "TheirOfferFrame"
	p2Frame.Size = UDim2.new(0.45, 0, 0.4, 0)
	p2Frame.Position = UDim2.new(0.525, 0, 0.1, 0)
	p2Frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
	Instance.new("UICorner", p2Frame)

	local p2List = Instance.new("ScrollingFrame", p2Frame)
	p2List.Name = "OfferList"
	p2List.Size = UDim2.new(1, -10, 1, -30)
	p2List.Position = UDim2.new(0, 5, 0, 25)
	p2List.BackgroundTransparency = 1
	Instance.new("UIListLayout", p2List).Padding = UDim.new(0, 2)

	local readyBtn = Instance.new("TextButton", frame)
	readyBtn.Name = "ReadyBtn"
	readyBtn.Text = "READY"
	readyBtn.Size = UDim2.new(0.9, 0, 0.1, 0)
	readyBtn.Position = UDim2.new(0.05, 0, 0.52, 0)
	readyBtn.BackgroundColor3 = Color3.fromRGB(50, 150, 50)
	readyBtn.TextColor3 = Color3.new(1, 1, 1)
	readyBtn.Font = Enum.Font.GothamBold
	Instance.new("UICorner", readyBtn)
	readyBtn.Activated:Connect(function()
		if remotes.UpdateTrade then remotes.UpdateTrade:FireServer("Ready") end
	end)

	-- 🔓 4. SHOW & REFRESH
	sg.Enabled = true
	
	task.spawn(function()
		local list = frame:WaitForChild("InventoryList", 2)
		if list then
			HUDClient.refreshTradeInventory()
		end
	end)
end

function HUDClient.refreshTradeInventory()
	-- 🛡️ 1. Make sure the ScreenGui exists
	if not liveTradeUI then return end
	
	-- 🛡️ 2. Wait up to 1 second for the MainFrame and List to exist
	local frame = liveTradeUI:WaitForChild("MainFrame", 1)
	if not frame then return end
	
	local list = frame:WaitForChild("InventoryList", 1)
	if not list then 
		warn("⚠️ [HUDClient] InventoryList failed to build in time!")
		return 
	end
	
	-- 🧹 3. Clear old buttons
	for _, child in pairs(list:GetChildren()) do
		if child:IsA("GuiButton") then child:Destroy() end
	end

	-- 🎁 4. Build the list from your local mirrored backpack
	for index, item in pairs(localBackpack) do
		local btn = Instance.new("TextButton")
		btn.Name = "Inv_" .. index
		
		-- ── ✨ NEW: STITCH VARIANT TAGS ──
		local shinyTag = item.IsShiny and "✨ " or ""
		local bigTag = item.IsBig and "BIG " or ""
		local mut = item.Mutation or "None"
		local mutTag = (mut ~= "None") and ("[" .. string.upper(mut) .. "] ") or ""
		
		-- Apply the full name with all tags to the button
		btn.Text = shinyTag .. bigTag .. mutTag .. item.Name .. " (Lv.".. (item.Level or 1) ..")"
		-- ────────────────────────────────
		
		btn.BackgroundColor3 = RARITY_COLORS[item.Rarity] or Color3.new(0.3, 0.3, 0.3)
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.GothamBold
		btn.TextScaled = true
		btn.Parent = list
		Instance.new("UICorner", btn)
		
		-- Black outline for visibility
		local stroke = Instance.new("UIStroke", btn)
		stroke.Thickness = 1.5
		stroke.Color = Color3.new(0, 0, 0)

		btn.Activated:Connect(function()
			if remotes.UpdateTrade then remotes.UpdateTrade:FireServer("AddItem", index) end
		end)
	end
end

-- Helper to draw the offers in the top boxes
local function drawOffer(listFrame, offerData, isMine)
	for _, child in pairs(listFrame:GetChildren()) do
		if child:IsA("GuiButton") or child:IsA("TextLabel") then child:Destroy() end
	end
	
	local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))

	for _, data in pairs(offerData) do
		local btn = Instance.new(isMine and "TextButton" or "TextLabel")
		
		-- ✨ STITCH VARIANT TAGS FOR OFFERS
		local item = data.Item
		local shinyTag = item.IsShiny and "✨ " or ""
		local bigTag = item.IsBig and "BIG " or ""
		local mut = item.Mutation or "None"
		local mutTag = (mut ~= "None") and ("[" .. string.upper(mut) .. "] ") or ""
		
		-- ✅ FIX: Added shinyTag and bigTag to the text line below
		btn.Text = shinyTag .. bigTag .. mutTag .. data.Item.Name .. " (Lv."..(data.Item.Level or 1)..")"
		
		btn.Size = UDim2.new(1, 0, 0, 30)
		btn.BackgroundColor3 = RARITY_COLORS[data.Item.Rarity] or Color3.new(0.3, 0.3, 0.3)
		
		-- Mutation Colors
		if mut ~= "None" and BrainrotData.MutationColors[mut] then
			btn.TextColor3 = BrainrotData.MutationColors[mut]
		else
			btn.TextColor3 = Color3.new(1, 1, 1)
		end
		
		-- 🌑 THE FIX: Black Text Outline
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 1.5
		stroke.Color = Color3.new(0, 0, 0) -- Pure Black
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		stroke.Parent = btn

		btn.Font = Enum.Font.GothamBold
		btn.TextScaled = true
		btn.Parent = listFrame
		Instance.new("UICorner", btn)
		
		if isMine then
			btn.Activated:Connect(function()
				if remotes.UpdateTrade then remotes.UpdateTrade:FireServer("RemoveItem", data.Index) end
			end)
		end
	end
end

-- ── 🎁 DYNAMIC REWARD POPUP BUILDER ──
local rewardWindow = nil

function HUDClient.renderRewardPopup(tierTime, tierAmount)
	if not rewardWindow or not rewardWindow.Parent then
		local sg = Instance.new("ScreenGui")
		sg.Name = "RewardPopupUI"
		sg.ResetOnSpawn = false
		sg.Enabled = false
		sg.Parent = playerGui
		rewardWindow = sg

		local frame = Instance.new("Frame", sg)
		frame.Name = "MainFrame"
		frame.Size = UDim2.new(0, 350, 0, 250)
		frame.Position = UDim2.new(0.5, -175, 0.5, -125)
		frame.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
		Instance.new("UICorner", frame)

		-- 🌈 Styling (Metallic Look)
		local grad = Instance.new("UIGradient", frame)
		grad.Color = ColorSequence.new(Color3.fromRGB(50, 50, 50), Color3.fromRGB(20, 20, 20))
		grad.Rotation = 45
		local stroke = Instance.new("UIStroke", frame)
		stroke.Thickness = 3
		stroke.Color = Color3.fromRGB(180, 180, 180)

		local title = Instance.new("TextLabel", frame)
		title.Name = "Title"
		title.Text = "TIME REWARD"
		title.Size = UDim2.new(1, 0, 0, 50)
		title.BackgroundTransparency = 1
		title.TextColor3 = Color3.new(1, 1, 1)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 24

		local info = Instance.new("TextLabel", frame)
		info.Name = "Info"
		info.Position = UDim2.new(0, 0, 0.25, 0)
		info.Size = UDim2.new(1, 0, 0, 60)
		info.BackgroundTransparency = 1
		info.TextColor3 = Color3.fromRGB(200, 200, 200)
		info.Font = Enum.Font.Gotham
		info.TextSize = 18
		info.Text = "Reward: $" .. tierAmount .. "\n+ Random Item"

		local btn = Instance.new("TextButton", frame)
		btn.Name = "ClaimButton"
		btn.Size = UDim2.new(0.8, 0, 0.25, 0)
		btn.Position = UDim2.new(0.1, 0, 0.55, 0)
		btn.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
		btn.Text = "00:00"
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 22
		Instance.new("UICorner", btn)

		local close = Instance.new("TextButton", frame)
		close.Text = "CLOSE"
		close.Size = UDim2.new(0, 80, 0, 30)
		close.Position = UDim2.new(0.5, -40, 0.85, 0)
		close.BackgroundTransparency = 1
		close.TextColor3 = Color3.fromRGB(200, 80, 80)
		close.Font = Enum.Font.GothamBold
		close.Activated:Connect(function() sg.Enabled = false end)

		btn.Activated:Connect(function()
			if canClaimReward then
				btn.Text = "CLAIMING..."
				btn.BackgroundColor3 = Color3.fromRGB(100, 100, 50)
				remotes.ClaimTimeReward:FireServer()
			end
		end)
	end

	-- Update labels for the specific tier
	local frame = rewardWindow.MainFrame
	frame.Info.Text = "Reward: $" .. tierAmount .. "\n+ Random Item"
	
	-- ✨ Tier-Based Border Color (Gold for Jackpot, Silver for others)
	if tierAmount >= 75000 then 
		frame.UIStroke.Color = Color3.fromRGB(255, 215, 0) -- Gold
	else
		frame.UIStroke.Color = Color3.fromRGB(180, 180, 180) -- Silver
	end
	
	-- 🎬 Smooth Opening Animation
	frame.Position = UDim2.new(0.5, -175, 0, -300) -- Start off-screen at the top
	rewardWindow.Enabled = true
	
	local goal = {Position = UDim2.new(0.5, -175, 0.5, -125)} -- Slide to center
	local info = TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(frame, info, goal):Play()
end

local function playClaimEffect()
	if not giftIcon then return end
	
	-- Create a temporary "Coin" icon at the Gift's position
	local coin = Instance.new("ImageLabel")
	coin.Size = UDim2.new(0, 40, 0, 40)
	coin.Position = giftIcon.Position
	coin.Image = "rbxassetid://16124119842" -- Use a gold coin ID
	coin.BackgroundTransparency = 1
	coin.Parent = giftIcon.Parent -- Parent it to the same frame as the Gift
	
	-- Tween it toward the "Money" label
	local moneyLabel = giftIcon.Parent:FindFirstChild("Money")
	if moneyLabel then
		local goal = {
			Position = moneyLabel.Position,
			ImageTransparency = 1
		}
		local info = TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		local tween = TweenService:Create(coin, info, goal)
		tween:Play()
		tween.Completed:Connect(function() coin:Destroy() end)
	end
end

function HUDClient.stopGuiding()
    local char = player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hrp then
        if hrp:FindFirstChild("ShopGuideBeam") then hrp.ShopGuideBeam:Destroy() end
        if hrp:FindFirstChild("ShopGuideAtt") then hrp.ShopGuideAtt:Destroy() end
    end
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  INIT
-- ═══════════════════════════════════════════════════════════════════════════════

-- ── 🎁 AUTO-BUILD VIP PROMO COUNTER ──
local function buildPromoCounterUI()
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	
	-- Wait for the server to broadcast the counter
	local counterValue = ReplicatedStorage:WaitForChild("First100Counter", 10)
	if not counterValue then 
		warn("⚠️ [HUDClient] Promo counter not found in ReplicatedStorage!")
		return 
	end

	-- 1. Create the ScreenGui
	local sg = Instance.new("ScreenGui")
	sg.Name = "PromoCounterUI"
	sg.ResetOnSpawn = false
	sg.Parent = playerGui

	-- 2. Create the Text Box (Top Center of Screen)
	local label = Instance.new("TextLabel")
	label.Name = "CounterLabel"
	label.Size = UDim2.new(0, 350, 0, 40)
	label.Position = UDim2.new(0.5, -175, 0, 15) -- Top middle
	label.BackgroundTransparency = 0.3
	label.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 20
	label.TextStrokeTransparency = 0 -- Black outline for readability
	Instance.new("UICorner", label).CornerRadius = UDim.new(0, 8)
	label.Parent = sg

	-- 3. The Math & Update Logic
	local function updateSpots()
		local claimed = counterValue.Value
		local remaining = math.max(0, 150 - claimed) -- 💎 Math updated to 150
		
		if remaining > 0 then
			label.Text = "🎁 " .. remaining .. "/150 FREE VIP SPOTS LEFT!"
			label.TextColor3 = Color3.fromRGB(255, 215, 0) -- Gold
		else
			label.Text = "VIP PROMOTION ENDED!"
			label.TextColor3 = Color3.fromRGB(200, 200, 200) -- Gray
		end
	end

	-- 4. Hook it up to update live
	counterValue.Changed:Connect(updateSpots)
	updateSpots() -- Run once immediately
end

-- ── 🧭 HOLOGRAPHIC GUIDING ARROWS ──
function HUDClient.guideToShop(shopName)
	local map = workspace:WaitForChild("Map", 5)
	local shop = map and map:FindFirstChild(shopName)
	local promptZone = shop and shop:FindFirstChild("PromptZone")
	
	if not promptZone then return end
	
	local char = player.Character or player.CharacterAdded:Wait()
	local hrp = char:WaitForChild("HumanoidRootPart", 5)
	if not hrp then return end

	-- 1. Remove old trail if it exists
	if hrp:FindFirstChild("ShopGuideBeam") then hrp.ShopGuideBeam:Destroy() end
	if hrp:FindFirstChild("ShopGuideAtt") then hrp.ShopGuideAtt:Destroy() end

	-- 2. Create attachment at player's feet
	local att0 = Instance.new("Attachment", hrp)
	att0.Name = "ShopGuideAtt"
	att0.Position = Vector3.new(0, -2.5, 0) -- Low to the ground

	-- 3. Ensure shop has a target attachment
	local att1 = promptZone:FindFirstChild("DestinationAtt")
	if not att1 then
		att1 = Instance.new("Attachment", promptZone)
		att1.Name = "DestinationAtt"
		-- Puts the target slightly above the prompt
		att1.Position = Vector3.new(0, 2, 0) 
	end

	-- 4. Create the glowing animated trail
	local beam = Instance.new("Beam", hrp)
	beam.Name = "ShopGuideBeam"
	beam.Attachment0 = att0
	beam.Attachment1 = att1
	beam.Texture = "rbxassetid://73737620" -- Classic repeating chevron arrows
	beam.TextureMode = Enum.TextureMode.Wrap
	beam.TextureLength = 4
	beam.TextureSpeed = 2 -- Makes the arrows "flow" forward
	beam.Width0 = 2.5
	beam.Width1 = 2.5
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 255, 0)) -- Neon Yellow
	beam.LightEmission = 1
	beam.FaceCamera = true
	
	-- 5. Fade it out and destroy it after 15 seconds so it isn't annoying
	task.delay(15, function()
		if beam and beam.Parent then 
			local TweenService = game:GetService("TweenService")
			local fade = TweenService:Create(beam, TweenInfo.new(1), {Transparency = NumberSequence.new(1)})
			fade:Play()
			fade.Completed:Once(function()
				beam:Destroy()
				if att0 then att0:Destroy() end
			end)
		end
	end)
end

function HUDClient.renderCollectionLog()
	if collectionLogUI then collectionLogUI:Destroy() end
	
	local sg = Instance.new("ScreenGui")
	sg.Name = "CollectionLogUI"
	sg.Parent = playerGui
	collectionLogUI = sg

	local frame = Instance.new("Frame", sg)
	frame.Name = "MainFrame"
	frame.Size = UDim2.new(0, 650, 0, 500)

	-- 🛠️ THE FIX: Set AnchorPoint to the center of the UI element
	frame.AnchorPoint = Vector2.new(0.5, 0.5) 

	-- ➡️ CENTER ON SCREEN (Replaces the 1, -670 line)
	frame.Position = UDim2.new(0.5, 0, 0.5, 0) 
	
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	Instance.new("UICorner", frame)
	
	local title = Instance.new("TextLabel", frame)
	title.Text = "🧬 BRAINROT COLLECTION"
	title.Size = UDim2.new(1, 0, 0, 50)
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 24
	title.BackgroundTransparency = 1

	local close = Instance.new("TextButton", frame)
	close.Text = "X"
	close.Size = UDim2.new(0, 35, 0, 35)
	close.Position = UDim2.new(1, -40, 0, 7)
	close.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
	close.TextColor3 = Color3.new(1, 1, 1)
	close.Activated:Connect(function() sg:Destroy() end)
	Instance.new("UICorner", close)

	-- ── 🧭 SIDE NAVIGATION ──
	local navBar = Instance.new("Frame", frame)
	navBar.Name = "SideNav"
	navBar.Size = UDim2.new(0, 100, 1, -100)
	navBar.Position = UDim2.new(0, -105, 0, 50)
	navBar.BackgroundTransparency = 1

	local navLayout = Instance.new("UIListLayout", navBar)
	navLayout.Padding = UDim.new(0, 8)

	local scroll = Instance.new("ScrollingFrame", frame)
	scroll.Size = UDim2.new(1, -20, 1, -80)
	scroll.Position = UDim2.new(0, 10, 0, 65)
	scroll.BackgroundTransparency = 1
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)

	local layout = Instance.new("UIListLayout", scroll)
	layout.Padding = UDim.new(0, 15)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder 

	-- ── 🛠️ DRAWING LOGIC ──
	local function clearScroll()
		for _, child in pairs(scroll:GetChildren()) do
			if not child:IsA("UIListLayout") then child:Destroy() end
		end
	end

	local function drawItemsTab()
		clearScroll()
		local orderCounter = 0
		
		-- Rarity Guide
		local guideHeader = Instance.new("TextLabel", scroll)
		guideHeader.Size = UDim2.new(0.95, 0, 0, 35)
		guideHeader.Text = "📊 DROP RATES & VARIANTS"; guideHeader.LayoutOrder = orderCounter; orderCounter += 1
		guideHeader.BackgroundColor3 = Color3.fromRGB(60, 60, 60); guideHeader.TextColor3 = Color3.new(1,1,1)
		guideHeader.Font = Enum.Font.GothamBold; Instance.new("UICorner", guideHeader)

		local guideContent = Instance.new("TextLabel", scroll)
		guideContent.Size = UDim2.new(0.95, 0, 0, 100)
		-- Rates updated to your 1 in 100 Galaxy request
		guideContent.Text = "🛠 VARIANTS:\nBig (25%) | ✨ Shiny (10%)\n\n🧬 MUTATIONS:\nEmerald (20%) | Gold (15%) | Blood (8%)\nDiamond (4%) | Nuclear (2%) | Galaxy (1%)"
		guideContent.LayoutOrder = orderCounter; orderCounter += 1
		guideContent.BackgroundColor3 = Color3.fromRGB(30,30,30); guideContent.TextColor3 = Color3.fromRGB(200,200,200)
		Instance.new("UICorner", guideContent)

		-- Rarity Loop
		local brainrotFolder = game.ReplicatedStorage:WaitForChild("Brainrots") 
		local discovered = player:GetAttribute("DiscoveredItems") or ""
		local rarityOrder = {"Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythical", "Cosmic", "Secret", "Divine"}

		for _, rarityName in ipairs(rarityOrder) do
			local rarityFolder = brainrotFolder:FindFirstChild(rarityName)
			if not rarityFolder then continue end

			local header = Instance.new("TextLabel", scroll)
			header.Size = UDim2.new(0.95, 0, 0, 35); header.LayoutOrder = orderCounter; orderCounter += 1
			header.Text = rarityName:upper(); header.Font = Enum.Font.GothamBold
			header.BackgroundColor3 = RARITY_COLORS[rarityName] or Color3.fromRGB(40, 40, 40)
			Instance.new("UICorner", header)

			local gridFrame = Instance.new("Frame", scroll)
			gridFrame.Size = UDim2.new(0.95, 0, 0, 0); gridFrame.LayoutOrder = orderCounter; orderCounter += 1
			gridFrame.AutomaticSize = Enum.AutomaticSize.Y; gridFrame.BackgroundTransparency = 1
			local grid = Instance.new("UIGridLayout", gridFrame); grid.CellSize = UDim2.new(0, 110, 0, 110)

			for _, itemModel in pairs(rarityFolder:GetChildren()) do
				local isFound = string.find(discovered, itemModel.Name .. ",")
				local slot = Instance.new("Frame", gridFrame); slot.BackgroundColor3 = Color3.fromRGB(45, 45, 45); Instance.new("UICorner", slot)
				local vp = Instance.new("ViewportFrame", slot); vp.Size = UDim2.new(0.9, 0, 0.75, 0); vp.BackgroundTransparency = 1
				local wm = Instance.new("WorldModel", vp); itemModel:Clone().Parent = wm
				local cam = Instance.new("Camera", vp); vp.CurrentCamera = cam
				local cf, size = itemModel:GetBoundingBox(); cam.CFrame = CFrame.new(cf.Position + (cf.LookVector * (size.Magnitude * 0.75)), cf.Position)
				local nl = Instance.new("TextLabel", slot); nl.Size = UDim2.new(1, 0, 0, 20); nl.Position = UDim2.new(0, 0, 0.8, 0)
				nl.BackgroundTransparency = 1; nl.TextScaled = true; nl.Text = isFound and itemModel.Name or "???"
				nl.TextColor3 = isFound and (RARITY_COLORS[rarityName] or Color3.new(1,1,1)) or Color3.fromRGB(100,100,100)
				vp.ImageTransparency = isFound and 0 or 0.6; vp.ImageColor3 = isFound and Color3.new(1,1,1) or Color3.new(0,0,0)
			end
		end
	end

	local function drawMutationsTab()
		clearScroll()
		local orderCounter = 0
		local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
		local discovered = player:GetAttribute("DiscoveredItems") or ""
		local brainrotFolder = game.ReplicatedStorage:WaitForChild(GameConfig.BRAINROT_FOLDER)
		
		-- Mutation tiers from your BrainrotData
		local mutations = {"Emerald", "Gold", "Blood", "Diamond", "Nuclear", "Galaxy"}
		
		for _, mutName in ipairs(mutations) do
			-- 🏷️ Mutation Header
			local header = Instance.new("TextLabel", scroll)
			header.Size = UDim2.new(0.95, 0, 0, 40); header.LayoutOrder = orderCounter; orderCounter += 1
			header.Text = "🧬 " .. mutName:upper() .. " COLLECTION"
			header.TextColor3 = BrainrotData.MutationColors[mutName] or Color3.new(1,1,1)
			header.BackgroundColor3 = Color3.fromRGB(40,40,40); header.Font = Enum.Font.GothamBold
			Instance.new("UICorner", header)

			-- 🔲 Grid for items with THIS mutation
			local gridFrame = Instance.new("Frame", scroll)
			gridFrame.Size = UDim2.new(0.95, 0, 0, 0); gridFrame.LayoutOrder = orderCounter; orderCounter += 1
			gridFrame.AutomaticSize = Enum.AutomaticSize.Y; gridFrame.BackgroundTransparency = 1
			local grid = Instance.new("UIGridLayout", gridFrame); grid.CellSize = UDim2.new(0, 90, 0, 90)

			-- Loop through ALL rarities to find items discovered with this mutation
			for _, rarFolder in pairs(brainrotFolder:GetChildren()) do
				for _, itemModel in pairs(rarFolder:GetChildren()) do
					-- Check for the new "Name_Mutation" format
					local discoveryKey = itemModel.Name .. "_" .. mutName
					local isFound = string.find(discovered, discoveryKey .. ",")
					
					if isFound then
						local slot = Instance.new("Frame", gridFrame); slot.BackgroundColor3 = Color3.fromRGB(45, 45, 45); Instance.new("UICorner", slot)
						local vp = Instance.new("ViewportFrame", slot); vp.Size = UDim2.new(1, 0, 1, 0); vp.BackgroundTransparency = 1
						local wm = Instance.new("WorldModel", vp)
						
						local clone = itemModel:Clone()
						clone.Parent = wm
						
						-- ✨ APPLY THE MUTATION VISUAL TO THE PREVIEW!
						if BrainrotData.MutationApplyFunctions[mutName] then
							BrainrotData.MutationApplyFunctions[mutName](clone)
						end
						
						local cam = Instance.new("Camera", vp); vp.CurrentCamera = cam
						local cf, size = clone:GetBoundingBox(); cam.CFrame = CFrame.new(cf.Position + (cf.LookVector * (size.Magnitude * 0.8)), cf.Position)
					end
				end
			end
		end
	end

	-- ── 🔘 TAB BUTTONS ──
	local function createTabBtn(name, text, func)
		local btn = Instance.new("TextButton", navBar)
		btn.Name = name .. "Tab"; btn.Size = UDim2.new(1, 0, 0, 45)
		btn.Text = text; btn.BackgroundColor3 = Color3.fromRGB(40, 40, 40); btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.GothamBold; Instance.new("UICorner", btn)
		btn.Activated:Connect(func) -- This is what was missing!
		return btn
	end

	createTabBtn("Items", "📦 ITEMS", drawItemsTab)
	createTabBtn("Mutations", "🧬 MUTS", drawMutationsTab)

	-- Default view
	drawItemsTab()
end

local MarketplaceService = game:GetService("MarketplaceService")

function HUDClient.init(config, remotesTable)
	print("🚀 [HUDClient] BOOTING UP...") 
	
	GameConfig = config
	remotes    = remotesTable
	
	-- ── 1. DIRECT REMOTE ACCESS (The Timer Fix) ─────────────────────────────
	local folder = game.ReplicatedStorage:WaitForChild("Remotes")
	local claimRemote = folder:WaitForChild("ClaimTimeReward")

	-- ── 2. HIDE PROMPT ON SELF (Fixes the "Trade" icon on yourself) ─────────
	local function manageOwnPrompt(char)
		local head = char:WaitForChild("Head", 10)
		local prompt = head:WaitForChild("GiftPrompt", 5) -- This is the 'Trade' prompt
		if prompt then
			prompt.Enabled = false -- Disable it locally so YOU don't see it
		end
	end

	player.CharacterAdded:Connect(manageOwnPrompt)
	if player.Character then manageOwnPrompt(player.Character) end

	-- ── 3. REGISTER REWARD LISTENER (THE REPLACEMENT) ───────────────────────────
	claimRemote.OnClientEvent:Connect(function(nextTime, nextAmount)
		print("📡 [HUDClient] SIGNAL RECEIVED! New Time: " .. nextTime)
		
		-- If we just successfully claimed, play effect and close popup
		if timeRemaining <= 0 and nextTime > 0 then
			playClaimEffect() 
			if rewardWindow then rewardWindow.Enabled = false end 
		end
		
		timeRemaining = nextTime
		canClaimReward = false
		
		-- 🎯 This builds the coded window automatically
		HUDClient.renderRewardPopup(nextTime, nextAmount)
		
		-- Keep the tiny HUD icon timer synced
		local tLabel = giftIcon and giftIcon:FindFirstChild("Timer", true)
		if tLabel then
			local mins = math.floor(timeRemaining / 60)
			local secs = timeRemaining % 60
			tLabel.Text = string.format("%02d:%02d", mins, secs)
		end
	end)

	-- ── 4. UI & INTERACTION SETUP ───────────────────────────────────────────
	findGuis()
	setupStatHooks()
	
	-- 🧭 SPUR THE PLAYER TO THE SPEED SHOP (WITH LIVE UPDATES)
	local function checkSpeedAndGuide(char)
		local hum = char:WaitForChild("Humanoid")
		
		-- 1. Helper function to toggle the arrow on/off
		local function toggleGuide()
			if hum.WalkSpeed <= 18 then
				print("🧭 [HUDClient] Player at base speed. Drawing arrows...")
				HUDClient.guideToShop("SpeedShop")
			else
				print("✅ [HUDClient] Player upgraded! Cleaning up arrows.")
				-- 🛑 This ensures the arrow disappears INSTANTLY upon purchase
				if HUDClient.stopGuiding then
					HUDClient.stopGuiding()
				end
			end
		end

		-- 2. Initial check after 2 seconds (allows data to load)
		task.wait(2)
		toggleGuide()
		if hum.WalkSpeed <= 18 then
			HUDClient.showNotification("Follow the arrows to upgrade your Speed!", Color3.fromRGB(0, 255, 255), 5)
		end

		-- 3. ⚡ LIVE LISTENER: Watch for the exact moment they buy speed
		hum:GetPropertyChangedSignal("WalkSpeed"):Connect(toggleGuide)
	end

	-- Run on spawn and respawn
	if player.Character then
		task.spawn(checkSpeedAndGuide, player.Character)
	end
	player.CharacterAdded:Connect(checkSpeedAndGuide)

	setupInteractions()
	startTimeRewardLoop() 

	buildPromoCounterUI()

	-- 📖 COLLECTION LOG OPEN BUTTON
	local screenGui = playerGui:WaitForChild("ScreenGui")
	local logBtn = Instance.new("TextButton", screenGui)
	logBtn.Name = "CollectionLogBtn"
	logBtn.Size = UDim2.new(0, 50, 0, 50)

	-- 🛠️ THE FIX: Set AnchorPoint to Top-Right
	logBtn.AnchorPoint = Vector2.new(1, 0)

	-- ➡️ MOVE TO UPPER RIGHT
	-- This pins it 10 pixels from the right edge and 110 pixels down 
	-- (so it doesn't overlap the Roblox top-bar or your Money display)
	logBtn.Position = UDim2.new(1, -10, 0, 110)

	logBtn.Text = "📖"
	logBtn.TextSize = 30
	logBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
	logBtn.ZIndex = 10
	Instance.new("UICorner", logBtn)

	logBtn.Activated:Connect(function()
		HUDClient.renderCollectionLog()
	end)

	if tabsGui then
		local speedShop = tabsGui:FindFirstChild("SpeedShop")
		if speedShop then
			local function linkRobux(tierName, productId)
				local frame = speedShop:FindFirstChild(tierName)
				if not frame then return end

				-- 🎯 MATCHING YOUR EXPLORER:
				-- Frame: Speed1 -> Folder: BuyRobux -> Button: TextButton
				local container = frame:FindFirstChild("BuyRobux")
				local robuxBtn = container and container:FindFirstChild("TextButton")

				if robuxBtn and productId ~= 0 then
					print("🔗 [HUDClient] Successfully linked Robux button for " .. tierName)
					
					robuxBtn.Activated:Connect(function()
						print("💸 [HUDClient] Prompting Robux Purchase for " .. tierName .. " (ID: " .. productId .. ")")
						MarketplaceService:PromptProductPurchase(player, productId)
					end)
				else
					warn("⚠️ [HUDClient] MISSING: Could not find BuyRobux.TextButton inside " .. tierName)
				end
			end
			
			-- 🛑 REPLACE THESE WITH YOUR ACTUAL PRODUCT IDs FROM THE DASHBOARD
			linkRobux("Speed1", 3541076890) -- +1 Speed
			linkRobux("Speed2", 3541077011) -- +5 Speed
			linkRobux("Speed3", 3541077007) -- +10 Speed
		end
	end

	-- ── 🌀 UPDATED YOINK HANDLER (9-Tier Rarity) ──────────────────────────
	local promptYoinkRemote = folder:WaitForChild("PromptYoink", 5)
	if promptYoinkRemote then
		-- Update: Receive name, rarity, and level from server
		promptYoinkRemote.OnClientEvent:Connect(function(itemName, rarity, level)
			print("💰 [HUDClient] Yoink Request: " .. itemName .. " [" .. rarity .. "]")
			
			-- 1. Create the Price Mapping (Match these to your Developer Products)
			local productIDs = {
				["Common"]    = 3541106974, -- Your current ID
				["Uncommon"]  = 3541107147, -- Insert actual ID
				["Rare"]      = 3541107288, -- Insert actual ID
				["Epic"]      = 3541107934, -- Insert actual ID
				["Legendary"] = 3541108146, -- Insert actual ID
				["Mythical"]  = 3541108629, -- Insert actual ID
				["Cosmic"]    = 3541108839, -- Insert actual ID
				["Secret"]    = 3541108971, -- Insert actual ID
				["Divine"]    = 3541109071, -- Insert actual ID
			}

			local chosenID = productIDs[rarity] or productIDs["Common"]
			
			-- 2. "Tag" the player so the server knows exactly what to deliver
			player:SetAttribute("PendingYoinkName", itemName)
			player:SetAttribute("PendingYoinkRarity", rarity)
			player:SetAttribute("PendingYoinkLevel", level)
			
			-- 3. Trigger the purchase window with the correct price
			print("💸 [HUDClient] Prompting ID: " .. chosenID .. " for rarity: " .. rarity)
			MarketplaceService:PromptProductPurchase(player, chosenID)
		end)
	end

	-- ── 5. RESTORE ALL OTHER SYSTEMS (Gifting, Backpack, Notifications) ─────
	if remotes.UpdateCarried then
		remotes.UpdateCarried.OnClientEvent:Connect(function(carriedList, maxCarry)
			currentMaxCarry = maxCarry
			updateCarryDisplays(maxCarry) 
			
			local dropGui = playerGui:FindFirstChild("DropGui")
			if dropGui then
				local isCarrying = #carriedList > 0
				dropGui.Enabled = isCarrying
				if isCarrying then
					dropGui.Frame:TweenSize(UDim2.new(0, 100, 0, 100), "Out", "Back", 0.3, true)
				end
			end
		end)
	end

	if remotes.UpdateBackpack then
		remotes.UpdateBackpack.OnClientEvent:Connect(HUDClient.updateBackpack)
	end
	
	if remotes.NotifyPlayer then
		remotes.NotifyPlayer.OnClientEvent:Connect(HUDClient.showNotification)
	end

	if remotes.OpenGiftUI then
		remotes.OpenGiftUI.OnClientEvent:Connect(function(targetPlayer)
			HUDClient.renderGiftSelector(targetPlayer)
		end)
	end

	-- ── 📡 NEW: LIVE TRADE SYNC ──
	if remotes.UpdateTrade then
		remotes.UpdateTrade.OnClientEvent:Connect(function(action, data1, data2)
			if not liveTradeUI then return end

			if action == "Refresh" then
				-- data1 is My Offer, data2 is Their Offer
				local myFrame = liveTradeUI.MainFrame:FindFirstChild("MyOfferFrame")
				local theirFrame = liveTradeUI.MainFrame:FindFirstChild("TheirOfferFrame")
				
				if myFrame then drawOffer(myFrame.OfferList, data1, true) end
				if theirFrame then drawOffer(theirFrame.OfferList, data2, false) end
				
				-- Reset the Ready button visually since the trade changed
				local readyBtn = liveTradeUI.MainFrame:FindFirstChild("ReadyBtn")
				if readyBtn then
					readyBtn.Text = "READY"
					readyBtn.BackgroundColor3 = Color3.fromRGB(50, 150, 50)
				end

			elseif action == "ReadyState" then
				-- data1 is My Ready State, data2 is Their Ready State
				local readyBtn = liveTradeUI.MainFrame:FindFirstChild("ReadyBtn")
				if readyBtn then
					if data1 then
						readyBtn.Text = "WAITING FOR PARTNER..."
						readyBtn.BackgroundColor3 = Color3.fromRGB(150, 150, 50)
					else
						readyBtn.Text = "READY"
						readyBtn.BackgroundColor3 = Color3.fromRGB(50, 150, 50)
					end
				end
				
				-- 🟢 NEW: Change "THEIR OFFER" text to green when they lock in!
				local theirFrame = liveTradeUI.MainFrame:FindFirstChild("TheirOfferFrame")
				if theirFrame then
					local theirTitle = theirFrame:FindFirstChildWhichIsA("TextLabel")
					if theirTitle then
						if data2 then
							theirTitle.Text = "THEIR OFFER (READY)"
							theirTitle.TextColor3 = Color3.fromRGB(50, 255, 50) -- Green
						else
							theirTitle.Text = "THEIR OFFER"
							theirTitle.TextColor3 = Color3.fromRGB(255, 100, 100) -- Red
						end
					end
				end

			elseif action == "Cancel" or action == "Success" then
				-- 🧹 COMPLETELY DESTROY the UI so it can't stay stuck
				if liveTradeUI then
					liveTradeUI:Destroy()
					liveTradeUI = nil
				end
				
				-- Also check for any "stuck" versions by name just in case
				local stuck = playerGui:FindFirstChild("LiveTradeUI")
				if stuck then stuck:Destroy() end

				local msg = (action == "Success") and "Trade Successful!" or ("Trade Cancelled: " .. tostring(data1 or ""))
				local color = (action == "Success") and Color3.fromRGB(50, 255, 50) or Color3.fromRGB(255, 50, 50)
				HUDClient.showNotification(msg, color, 3)
			end
		end)
	end

	if remotes.NotifyGiftIncoming then
		remotes.NotifyGiftIncoming.OnClientEvent:Connect(function(senderName, itemName, senderId)
			if giftRequest then
				giftRequest:SetAttribute("SenderId", senderId) 
				local msg = giftRequest:FindFirstChild("Message", true)
				if msg then msg.Text = senderName .. " wants to trade!" end
				giftRequest.Enabled = true
			end
		end)
	end

	-- ── 6. FINAL BUTTON & SAFETY NET ────────────────────────────────────────
	if giftIcon then
		giftIcon.Activated:Connect(function()
			if rewardWindow then
				rewardWindow.Enabled = not rewardWindow.Enabled
			else
				-- Window hasn't built yet? Ask server for tier data
				remotes.ClaimTimeReward:FireServer()
			end
		end)
	end

	task.delay(5, function()
		if timeRemaining == 0 then
			print("📢 [HUDClient] Safety Net: Poking Server...")
			claimRemote:FireServer()
		end
	end)

	-- ── 7. PROMPT VISIBILITY FILTER ────────────────────────────────────────
	-- This hides 'Yoink' on your own base and 'Management' on others.
	local ProximityPromptService = game:GetService("ProximityPromptService")

	ProximityPromptService.PromptShown:Connect(function(prompt)
		local ownerId = prompt:GetAttribute("OwnerId")
		if not ownerId then return end -- Skip if it doesn't have an OwnerId tag

		local isMe = (player.UserId == ownerId)

		-- List of buttons only the base owner should see
		local managementPrompts = {
			["PickupPrompt"] = true, 
			["PlacePrompt"] = true, 
			["UpgradePrompt"] = true, 
			["CollectPrompt"] = true,
			["FloorPrompt"] = true
		}

		if managementPrompts[prompt.Name] and not isMe then
			-- Hide "Pick Up", "Upgrade", etc. if this isn't my base
			prompt.Enabled = false 
		elseif prompt.Name == "YoinkPrompt" and isMe then
			-- Hide "Yoink Copy" if this IS my base
			prompt.Enabled = false
		end
	end)

	print("✅ [HUDClient] BOOT COMPLETE.")
end

return HUDClient