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
local player = Players.LocalPlayer
local playerGui

-- ── 🎵 UI SOUND SYSTEM ─────────────────────────────────────────────────────────
local SoundService = game:GetService("SoundService")

local UI_SOUNDS = {
	Hover = "rbxassetid://139719503904449",
	Click = "rbxassetid://87437544236708",
	Close = "rbxassetid://71159461717880",
	Claim = "rbxassetid://113890702074571"
}

-- Create the sound objects once and store them
local cachedSounds = {}
for name, id in pairs(UI_SOUNDS) do
	local sfx = Instance.new("Sound")
	sfx.Name = "UI_" .. name
	sfx.SoundId = id
	
	-- 🔊 VOLUME CONTROLS
	if name == "Claim" then
		sfx.Volume = 8.0 -- 💥 BOOSTED: Make the claim sound massive! (Max is 10)
	else
		sfx.Volume = 2.0 -- Normal volume for standard clicks and hovers
	end
	
	sfx.Parent = SoundService
	cachedSounds[name] = sfx
end

-- Create the sound objects once and store them
local cachedSounds = {}
for name, id in pairs(UI_SOUNDS) do
	local sfx = Instance.new("Sound")
	sfx.Name = "UI_" .. name
	sfx.SoundId = id
	sfx.Volume = 2.0 -- 🔊 INCREASED VOLUME (You can turn this up to 10!)
	sfx.Parent = SoundService
	cachedSounds[name] = sfx
end

function HUDClient.playSound(soundType)
	local sfx = cachedSounds[soundType]
	if sfx then
		-- Create a temporary clone so multiple fast clicks don't cut each other off
		local clone = sfx:Clone()
		clone.Parent = SoundService
		clone:Play()
		game:GetService("Debris"):AddItem(clone, 2)
	end
end

-- A powerful helper to automatically bind sounds to ANY button
local function bindButtonSounds(button)
	if not button or not button:IsA("GuiButton") then return end
	
	-- Prevent double-binding if we call this multiple times
	if button:GetAttribute("SoundsBound") then return end
	button:SetAttribute("SoundsBound", true)

	button.MouseEnter:Connect(function() HUDClient.playSound("Hover") end)
	button.MouseButton1Down:Connect(function() HUDClient.playSound("Click") end)
end

-- ── State Mirrors ──────────────────────────────────────────────────────────────
local localBackpack   = {} 
local localCarried    = {}
local currentMaxCarry = 1 -- Default memory

local YOINK_PRODUCT_ID = 3541085654

-- ── UI References (Cached for speed) ───────────────────────────────────────────
local tabsGui         = nil
local notificationGui = nil
local globalNotifGui  = nil
local flashOfferUI    = nil -- 🎯 ADD THIS
local flashRunConnection = nil -- 🎯 ADD THIS

-- ── Time Reward State ──────────────────────────────────────────────────────────
local currentElapsed = 0 -- 🎯 Replaces timeRemaining
local clientClaimed = {} -- 🎯 Replaces canClaimReward
local giftIcon = nil 
local currentTierIndex = 1

-- ── 🎁 NEW: TIMELINE DATA FOR UI ──
local REWARD_TIERS_CLIENT = {
	{Label = "1 MIN",  Money = "$5k",   Rarity = "Uncommon",    Mut = ""},
	{Label = "5 MINS", Money = "$25k",  Rarity = "Rare",  Mut = ""},
	{Label = "10 MINS",Money = "$75k",  Rarity = "Epic",      Mut = ""},
	{Label = "30 MINS",Money = "$250k",   Rarity = "Legendary",      Mut = "EMERALD"},
	{Label = "1 HOUR", Money = "$600k",   Rarity = "Mythical", Mut = "EMERALD"},
	{Label = "3 HOURS",Money = "$2.5M",  Rarity = "Secret",  Mut = "EMERALD (JACKPOT)"}
}

local REWARD_TIERS = {
	{Time = 60},
	{Time = 300},
	{Time = 600},
	{Time = 1800},
	{Time = 3600},
	{Time = 10800}
}

-- ── Rarity Colors ──────────────────────────────────────────────────────────────
local RARITY_COLORS = {
	Common = Color3.fromRGB(206, 206, 206),
	Uncommon = Color3.fromRGB(103, 171, 15),
	Rare = Color3.fromRGB(53, 221, 255),
	Epic = Color3.fromRGB(174, 73, 187),
	Legendary = Color3.fromRGB(255, 208, 67),
	Mythical = Color3.fromRGB(255, 0, 255),
	Cosmic = Color3.fromRGB(85, 0, 127),
	Secret = Color3.fromRGB(255, 0, 0),
	Divine = Color3.fromRGB(255, 255, 255), -- Glowing White
}

-- ── 🗺️ ZONE TRACKING UI ──
local zoneGui = nil
local zoneLabel = nil
local currentZone = nil

local function buildZoneUI()
	if zoneGui then return end
	
	local sg = Instance.new("ScreenGui")
	sg.Name = "ZoneDisplayUI"
	sg.ResetOnSpawn = false
	sg.Parent = playerGui
	zoneGui = sg

	local label = Instance.new("TextLabel")
	label.Name = "ZoneLabel"
	label.Size = UDim2.new(0, 400, 0, 50)
	-- Start it hidden above the screen
	label.Position = UDim2.new(0.5, -200, 0, -60) 
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 28
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0 -- Strong black outline
	label.Text = "AREA"
	label.Parent = sg
	
	-- Add a subtle gradient for that premium look
	local uiGradient = Instance.new("UIGradient", label)
	uiGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 200, 200))
	})
	uiGradient.Rotation = 90

	zoneLabel = label
end
function HUDClient.hideZonePopup()
	if not zoneLabel then return end
	currentZone = nil -- Clear the memory
	
	-- Slide it back off the top of the screen
	local tOut = TweenService:Create(zoneLabel, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Position = UDim2.new(0.5, -200, 0, -60) 
	})
	tOut:Play()
end

function HUDClient.showZonePopup(zoneName)
	if not zoneLabel then buildZoneUI() end
	if not zoneLabel then return end
	
	local color = RARITY_COLORS[zoneName] or Color3.fromRGB(255, 255, 255)
	zoneLabel.Text = zoneName:upper() .. " AREA"
	zoneLabel.TextColor3 = color
	
	local tIn = TweenService:Create(zoneLabel, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, -200, 0, 50) 
	})
	tIn:Play()
	
	task.delay(3, function()
		-- Only auto-hide if they are STILL in this exact zone AND it hasn't been cleared by dying
		if currentZone == zoneName then 
			HUDClient.hideZonePopup()
		end
	end)
end

local function startZoneTracking(char)
	local hrp = char:WaitForChild("HumanoidRootPart", 5)
	local hum = char:WaitForChild("Humanoid", 5)
	if not hrp or not hum then return end
	
	-- 💀 THE FIX: Reset memory immediately on death
	hum.Died:Connect(function()
		currentZone = nil -- 🎯 This ensures the next zone check is "new"
		HUDClient.hideZonePopup()
	end)
	
	task.spawn(function()
		while char and char.Parent and hrp and hrp.Parent and hum.Health > 0 do
			task.wait(0.2) 
			
			local params = RaycastParams.new()
			params.FilterDescendantsInstances = {char, workspace:FindFirstChild("BrainrotPickups")}
			params.FilterType = Enum.RaycastFilterType.Exclude
			
			local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -15, 0), params)
			
			if hit and hit.Instance then
				local part = hit.Instance
				-- Are they standing on a loot zone?
				if part.Parent and (part.Parent.Name == "floors" or part.Parent.Name == "Floors") then
					local newZone = part.Name
					if newZone ~= currentZone then
						currentZone = newZone
						HUDClient.showZonePopup(newZone)
					end
				else
					-- 🛡️ They stepped into the Base/Safezone
					if currentZone ~= nil then
						currentZone = nil -- 🎯 MUST BE NIL
						HUDClient.hideZonePopup()
					end
				end
			else
				-- 🕳️ They jumped off the map or are mid-air
				if currentZone ~= nil then
					currentZone = nil
					HUDClient.hideZonePopup()
				end
			end
		end
	end)
end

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
			-- ✅ THE COLOR FIX:
			label.TextColor3 = (typeof(color) == "Color3") and color or Color3.new(1, 1, 1)
			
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

	task.spawn(function()
		while true do
			task.wait(1)
			
			-- 1. Increment the local clock
			currentElapsed += 1
			
			-- 2. Target the ACTIVE button in the UI
			local activeBtn = nil
			if rewardWindow and rewardWindow:FindFirstChild("MainFrame") then
				local list = rewardWindow.MainFrame:FindFirstChild("CardList")
				local activeCard = list and list:FindFirstChild("Card_" .. currentTierIndex)
				if activeCard then activeBtn = activeCard:FindFirstChild("ActionBtn") end
			end
			
			-- 3. Update the UI Text
			local activeTierData = REWARD_TIERS[currentTierIndex]
			if activeTierData then
				local remaining = math.max(0, activeTierData.Time - currentElapsed)
				
				if remaining > 0 then
					local timeStr = string.format("%02d:%02d", math.floor(remaining / 60), remaining % 60)
					if timerLabel then timerLabel.Text = timeStr end
					-- Only update the button if it isn't currently saying "VERIFYING..."
					if activeBtn and activeBtn.Text ~= "VERIFYING..." then 
						activeBtn.Text = timeStr 
					end
				else
					if timerLabel then timerLabel.Text = "CLAIM!" end
					if activeBtn and activeBtn.Text ~= "VERIFYING..." then 
						activeBtn.Text = "CLAIM NOW!" 
						activeBtn.BackgroundColor3 = Color3.fromRGB(50, 180, 50)
					end
				end
			end
			
			-- 4. Periodically refresh the whole panel to catch "READY" states for future buttons
			if rewardWindow and rewardWindow.Enabled then
				HUDClient.refreshRewardPanel()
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
	
	-- 2. Update HUD (The Tabs menu)
	if tabsGui then
		local label = tabsGui:FindFirstChild("Carrying", true) and tabsGui.Carrying:FindFirstChild("CarryingAmount", true)
		if label then label.Text = #carried .. "/" .. currentMaxCarry end
	end
	
	-- 3. Update Shop Limits
	updateCarryDisplays(currentMaxCarry)

    -- 🎯 4. NEW FIX: Safely update the Overhead Name Tag locally!
    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if root then
        local display = root:FindFirstChild("ActiveBrainrotDisplay")
        if display then
            -- Pull the data we safely stored as attributes on the server!
            local name = display:GetAttribute("ItemName") or "Unknown"
            local rarity = display:GetAttribute("Rarity") or "Common"
            local mutation = display:GetAttribute("Mutation") or "None"
            local isBig = display:GetAttribute("IsBig") or false
            local isShiny = display:GetAttribute("IsShiny") or false

            local nameLabel = display:FindFirstChild("NameLabel", true)
            local rarityLabel = display:FindFirstChild("RarityLabel", true)

            if nameLabel then
                local shinyTag = isShiny and "✨ " or ""
                local bigTag = isBig and "BIG " or ""
                local mutTag = (mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
                
                nameLabel.Text = shinyTag .. bigTag .. mutTag .. name
                
                local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
                if mutation ~= "None" and BrainrotData.MutationColors[mutation] then
                    nameLabel.TextColor3 = BrainrotData.MutationColors[mutation]
                else
                    nameLabel.TextColor3 = Color3.new(1, 1, 1)
                end
            end

            if rarityLabel then
                rarityLabel.Text = rarity:upper()
                rarityLabel.TextColor3 = RARITY_COLORS[rarity] or Color3.fromRGB(255, 215, 0)
            end
        end
    end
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
		
		bindButtonSounds(close) -- 🎵 SOUND HOOK

		-- Wire it up immediately
		close.Activated:Connect(function()
			HUDClient.playSound("Close") -- 🎵 CLOSE SOUND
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
			if close then 
				bindButtonSounds(close) -- 🎵 SOUND HOOK
				close.Activated:Connect(function() 
					HUDClient.playSound("Close") -- 🎵 CLOSE SOUND
					carryShop.Visible = false 
				end) 
			end
			
			local carryFrame = carryShop:FindFirstChild("Carry")
			if carryFrame then
				local buyBtn = carryFrame:FindFirstChild("Buy") and carryFrame.Buy:FindFirstChildWhichIsA("TextButton", true)
				if buyBtn then
					bindButtonSounds(buyBtn) -- 🎵 SOUND HOOK
					buyBtn.Activated:Connect(function() remotes.BuyCarry:FireServer() end)
				end

				local buyRobux = carryFrame:FindFirstChild("BuyRobux")
				local robuxBtn = buyRobux and buyRobux:FindFirstChild("TextButton")
				if robuxBtn then
					bindButtonSounds(robuxBtn) -- 🎵 SOUND HOOK
					robuxBtn.Activated:Connect(function()
						MarketplaceService:PromptProductPurchase(player, 3541102018)
					end)
				end
			end
		end

		local speedShop = tabsGui:WaitForChild("SpeedShop", 5)
		if speedShop then
			local close = speedShop:FindFirstChild("Close")
			if close then 
				bindButtonSounds(close) -- 🎵 SOUND HOOK
				close.Activated:Connect(function() 
					HUDClient.playSound("Close") -- 🎵 CLOSE SOUND
					speedShop.Visible = false 
				end) 
			end
			
			local function link(tierName)
				local f = speedShop:FindFirstChild(tierName)
				local b = f and f:FindFirstChild("Buy") and f.Buy:FindFirstChildWhichIsA("TextButton", true)
				if b then 
					bindButtonSounds(b) -- 🎵 SOUND HOOK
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
	-- 📱 MOBILE FIX: 90% Screen Space
	frame.Size = UDim2.new(0.9, 0, 0.9, 0)
	frame.AnchorPoint = Vector2.new(0.5, 0.5) 
	-- 📱 FIX: Changed Y from 0.5 (middle) to 0.45 (slightly higher up) to reclaim top space!
	frame.Position = UDim2.new(0.5, 0, 0.45, 0) 
	frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
	Instance.new("UICorner", frame)

	-- 🖥️ PC PRESERVER: Caps at 600x450
	local sizeConstraint = Instance.new("UISizeConstraint", frame)
	sizeConstraint.MaxSize = Vector2.new(600, 450)

    -- 🎯 NEW: Size Constraint
    local tradeConstraint = Instance.new("UISizeConstraint", frame)
    tradeConstraint.MaxSize = Vector2.new(650, 500)
    tradeConstraint.MinSize = Vector2.new(300, 300)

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

	bindButtonSounds(close) -- 🎵 SOUND HOOK

	close.Activated:Connect(function() 
		HUDClient.playSound("Close") -- 🎵 CLOSE SOUND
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

	bindButtonSounds(readyBtn) -- 🎵 SOUND HOOK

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

		bindButtonSounds(btn) -- 🎵 SOUND HOOK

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

function HUDClient.refreshRewardPanel()
	if not rewardWindow or not rewardWindow:FindFirstChild("MainFrame") then return end
	local list = rewardWindow.MainFrame:FindFirstChild("CardList")
	if not list then return end

	for i = 1, #REWARD_TIERS_CLIENT do
		local card = list:FindFirstChild("Card_" .. i)
		if not card then continue end
		
		local btn = card:FindFirstChild("ActionBtn")
		local mutLabel = card:FindFirstChild("MutLabel")
		local data = REWARD_TIERS_CLIENT[i]
		if not btn then continue end

		-- Update the item name/mutation text from server data
		if mutLabel then mutLabel.Text = data.Mut end

		if clientClaimed[i] then
			-- 🎯 State 1: Already Claimed
			btn.Text = "CLAIMED ✔"
			btn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
			btn.TextColor3 = Color3.fromRGB(100, 100, 100)
		elseif currentElapsed >= REWARD_TIERS[i].Time then
			-- 🎯 State 2: Unlocked (Ready to claim)
			btn.Text = (i == currentTierIndex) and "CLAIM NOW!" or "READY!"
			btn.BackgroundColor3 = Color3.fromRGB(50, 180, 50)
			btn.TextColor3 = Color3.new(1, 1, 1)
		else
			-- 🎯 State 3: Locked or Counting Down
			if i == currentTierIndex then
				local rem = REWARD_TIERS[i].Time - currentElapsed
				btn.Text = string.format("%02d:%02d", math.floor(rem / 60), rem % 60)
				btn.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
			else
				btn.Text = "LOCKED 🔒"
				btn.BackgroundColor3 = Color3.fromRGB(30, 10, 10)
			end
			btn.TextColor3 = Color3.new(1, 1, 1)
		end
	end
end

function HUDClient.renderRewardPanel()
	if not rewardWindow or not rewardWindow.Parent then
		local sg = Instance.new("ScreenGui")
		sg.Name = "RewardPopupUI"
		sg.ResetOnSpawn = false
		sg.DisplayOrder = 100000 -- Ensures popups are ALWAYS on top
		sg.IgnoreGuiInset = true 
		sg.Parent = playerGui
		rewardWindow = sg

		local mainFrame = Instance.new("Frame", sg)
		mainFrame.Name = "MainFrame"
		mainFrame.Active = true 
		mainFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		mainFrame.Position = UDim2.new(0.5, 0, 0.5, 0)
		
		-- 🎯 FIX 1: Use Scale (95% of screen width) instead of 1020 pixels
		mainFrame.Size = UDim2.new(0.95, 0, 0.75, 0) 
        
        -- 🎯 NEW: Add a Constraint so it doesn't get MASSIVE on a PC monitor
        local sizeConstraint = Instance.new("UISizeConstraint", mainFrame)
        sizeConstraint.MaxSize = Vector2.new(1020, 400) -- Caps the size to your original design for PC players
		
		mainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 25) 
		Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 15)

		-- Premium Panel Stroke
		local mainStroke = Instance.new("UIStroke", mainFrame)
		mainStroke.Thickness = 4
		mainStroke.Color = Color3.fromRGB(255, 255, 255)
		local mainGradient = Instance.new("UIGradient", mainStroke)
		mainGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(80, 80, 80)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 80, 80))
		})

		local title = Instance.new("TextLabel", mainFrame)
		title.Text = "✨ PLAYTIME REWARDS ✨"
		title.Size = UDim2.new(1, 0, 0, 65)
		title.BackgroundTransparency = 1; title.TextColor3 = Color3.new(1, 1, 1)
		title.Font = Enum.Font.GothamBlack; title.TextSize = 32
		Instance.new("UIStroke", title).Thickness = 2

		local close = Instance.new("TextButton", mainFrame)
		close.Text = "×"; close.Size = UDim2.new(0, 40, 0, 40)
		close.Position = UDim2.new(1, -45, 0, 5); close.BackgroundTransparency = 1
		close.TextColor3 = Color3.fromRGB(255, 100, 100); close.Font = Enum.Font.GothamBold; close.TextSize = 40
		
		bindButtonSounds(close)
		close.Activated:Connect(function() 
			HUDClient.playSound("Close")
			sg.Enabled = false 
		end)

		local list = Instance.new("ScrollingFrame", mainFrame)
		list.Name = "CardList"
		-- 📱 MOBILE FIX: Push it down slightly from the header, but let it fill to the bottom
		list.Position = UDim2.new(0, 0, 0, 70) 
		list.Size = UDim2.new(1, 0, 1, -70) -- Gives the maximum possible vertical space inside the MainFrame
		list.BackgroundTransparency = 1
		list.ScrollBarThickness = 0
		list.ClipsDescendants = true
		
		-- 🎯 FIX 2: Better internal padding for the list
		local listPadding = Instance.new("UIPadding", list)
		listPadding.PaddingLeft = UDim.new(0, 40)
		listPadding.PaddingRight = UDim.new(0, 40)

		-- 🎯 FIX 3: Generous CanvasSize to ensure the right side padding shows
		list.CanvasSize = UDim2.new(0, (#REWARD_TIERS_CLIENT * 155) + 80, 0, 0)
		
		local layout = Instance.new("UIListLayout", list)
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.Padding = UDim.new(0, 15)
		layout.VerticalAlignment = Enum.VerticalAlignment.Center

		for i, data in ipairs(REWARD_TIERS_CLIENT) do
			local card = Instance.new("Frame", list)
			card.Name = "Card_" .. i
			-- 📱 MOBILE FIX: Use Scale for Height. It will now be exactly 90% as tall as the ScrollingFrame!
			-- The Width is still fixed at 140 pixels so the scrolling works horizontally.
			card.Size = UDim2.new(0, 140, 0.9, 0) 
			card.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
			Instance.new("UICorner", card).CornerRadius = UDim.new(0, 12)

			local rarityCol = RARITY_COLORS[data.Rarity] or Color3.new(1,1,1)
			
			-- Card Border
			local cStroke = Instance.new("UIStroke", card)
			cStroke.Color = rarityCol; cStroke.Thickness = 2.5

			-- Glass Glow Effect
			local innerGlow = Instance.new("UIStroke", card)
			innerGlow.Color = rarityCol; innerGlow.Transparency = 0.8; innerGlow.Thickness = 8

			local bgGradient = Instance.new("UIGradient", card)
			bgGradient.Rotation = 45
			bgGradient.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(60, 60, 70)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(20, 20, 25))
			})

			-- 🎯 FIX 4: Removed the duplicate 'cTime' definition here
			local cTime = Instance.new("TextLabel", card)
			cTime.Size = UDim2.new(1, 0, 0, 40); cTime.BackgroundTransparency = 1
			cTime.Text = data.Label; cTime.TextColor3 = Color3.new(1,1,1)
			cTime.Font = Enum.Font.GothamBlack; cTime.TextSize = 20

			local cInfo = Instance.new("TextLabel", card)
			cInfo.Size = UDim2.new(1, 0, 0, 50); cInfo.Position = UDim2.new(0, 0, 0, 40)
			cInfo.BackgroundTransparency = 1; cInfo.TextColor3 = rarityCol
			cInfo.Text = "<b>" .. data.Money .. "</b>\n" .. data.Rarity:upper()
			cInfo.Font = Enum.Font.GothamBold; cInfo.TextSize = 14; cInfo.RichText = true

			local cMut = Instance.new("TextLabel", card)
			cMut.Name = "MutLabel"
			-- 📱 MOBILE FIX: Dynamically subtracts top & bottom space so it never overlaps!
			cMut.Size = UDim2.new(0.9, 0, 1, -145) 
			cMut.Position = UDim2.new(0.05, 0, 0, 90) 
			cMut.BackgroundTransparency = 1
			cMut.TextColor3 = Color3.new(1,1,1); cMut.Text = data.Mut 
			cMut.Font = Enum.Font.GothamBold; cMut.TextSize = 12; cMut.TextWrapped = true; cMut.RichText = true

			local btn = Instance.new("TextButton", card)
			btn.Name = "ActionBtn"
			btn.Size = UDim2.new(0.85, 0, 0, 40)
			-- 📱 MOBILE FIX: Anchor bottom-center and push 10 pixels up from the floor
			btn.AnchorPoint = Vector2.new(0.5, 1)
			btn.Position = UDim2.new(0.5, 0, 1, -10)
			btn.Font = Enum.Font.GothamBlack; btn.TextSize = 14; btn.TextColor3 = Color3.new(1,1,1)
			Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
			
			local glow = Instance.new("UIStroke", btn)
			glow.Name = "Glow"; glow.Thickness = 0; glow.Color = Color3.fromRGB(100, 255, 100)

			-- Hover Scaling Logic (MOBILE FIXED)
			btn.MouseEnter:Connect(function()
				-- Tweens to slightly wider (145px) and slightly taller (93% height)
				TweenService:Create(card, TweenInfo.new(0.2), {Size = UDim2.new(0, 145, 0.93, 0)}):Play()
			end)
			btn.MouseLeave:Connect(function()
				-- Tweens back to our responsive mobile size (140px width, 90% height)
				TweenService:Create(card, TweenInfo.new(0.2), {Size = UDim2.new(0, 140, 0.9, 0)}):Play()
			end)

			bindButtonSounds(btn)
			btn.Activated:Connect(function()
				if i == currentTierIndex then
					local remaining = REWARD_TIERS[i].Time - currentElapsed
					if remaining <= 0 then
						-- 🌟 PLAY THE AWESOME SOUND HERE
						HUDClient.playSound("Claim") 
						
						btn.Text = "VERIFYING..."
						btn.BackgroundColor3 = Color3.fromRGB(180, 180, 50)
						remotes.ClaimTimeReward:FireServer()
					else
						-- Play regular error click if they click too early
						HUDClient.playSound("Click") 
						HUDClient.showNotification("Wait for the timer!", Color3.fromRGB(255, 100, 100))
					end
				elseif clientClaimed[i] then
					HUDClient.playSound("Click")
					HUDClient.showNotification("Already claimed!", Color3.fromRGB(255, 100, 100))
				else
					HUDClient.playSound("Click")
					HUDClient.showNotification("Claim previous rewards first!", Color3.fromRGB(255, 100, 100))
				end
			end)
		end
	end

	HUDClient.refreshRewardPanel()
	rewardWindow.Enabled = true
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
	-- This searches the entire PlayerGui for the Money label, so it doesn't matter where it is!
	local moneyLabel = player.PlayerGui:FindFirstChild("Money", true)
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

function HUDClient.showFlashOffer()
	local RunService = game:GetService("RunService")
	local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
	
	-- 1. Grab a random Secret item from ReplicatedStorage
	local secretFolder = game.ReplicatedStorage:WaitForChild("Brainrots"):WaitForChild("Secret")
	local secrets = secretFolder:GetChildren()
	if #secrets == 0 then return end
	local randomSecret = secrets[math.random(1, #secrets)]
	
	-- 2. Generate GUARANTEED Modifiers & Random Mutation
	local isShiny = true -- 🎯 Always Shiny
	local isBig = true   -- 🎯 Always Big
	
	local mutationsList = {"Emerald", "Gold", "Blood", "Diamond", "Nuclear", "Galaxy"}
	local randomMut = mutationsList[math.random(1, #mutationsList)]
	
	local shinyTag = "✨ "
	local bigTag = "BIG "
	local mutTag = "[" .. string.upper(randomMut) .. "] "
	local fullName = shinyTag .. bigTag .. mutTag .. randomSecret.Name
	
	-- 3. Cleanup old UI if it exists
	if flashOfferUI then flashOfferUI:Destroy() end
	if flashRunConnection then flashRunConnection:Disconnect() end

	-- 4. Build the Premium UI
	local sg = Instance.new("ScreenGui")
	sg.Name = "FlashOfferUI"
	sg.DisplayOrder = 10005 -- Highest priority
	sg.Parent = playerGui
	flashOfferUI = sg

	local frame = Instance.new("Frame", sg)
    -- 🎯 FIX 2: Responsive Sizing
	frame.Size = UDim2.new(0.5, 0, 0.9, 0)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.new(0.5, 0, 0.5, 0)
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 15)

    -- 🎯 NEW: Constraints to maintain the shape on all devices
    local sizeConstraint = Instance.new("UISizeConstraint", frame)
    sizeConstraint.MaxSize = Vector2.new(350, 450) -- PC maximum
    sizeConstraint.MinSize = Vector2.new(280, 350) -- Mobile minimum readability

	-- 🎨 Match the panel glow to the Mutation Color!
	local themeColor = BrainrotData.MutationColors[randomMut] or RARITY_COLORS["Secret"]

	local stroke = Instance.new("UIStroke", frame)
	stroke.Color = themeColor
	stroke.Thickness = 4
	local innerGlow = Instance.new("UIStroke", frame)
	innerGlow.Color = themeColor
	innerGlow.Transparency = 0.7
	innerGlow.Thickness = 12

	-- Header
	local title = Instance.new("TextLabel", frame)
	title.Text = "🚨 GOD ROLL OFFER 🚨"
	title.Size = UDim2.new(1, 0, 0, 50)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Font = Enum.Font.GothamBlack
	title.TextSize = 24

	-- Item Name
	local nameLabel = Instance.new("TextLabel", frame)
	nameLabel.Text = fullName
	nameLabel.Size = UDim2.new(0.9, 0, 0, 30)
	nameLabel.Position = UDim2.new(0.05, 0, 0, 45)
	nameLabel.BackgroundTransparency = 1
	nameLabel.TextColor3 = themeColor
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextScaled = true -- 🎯 Prevents long tags from clipping!

	-- 5. The 3D ViewportFrame
	local vpFrame = Instance.new("ViewportFrame", frame)
	vpFrame.Size = UDim2.new(0.9, 0, 0.45, 0) -- 📉 Shrunk slightly from 0.5 to make room for discount text
	vpFrame.Position = UDim2.new(0.05, 0, 0.18, 0)
	vpFrame.BackgroundTransparency = 1
	vpFrame.Ambient = Color3.fromRGB(200, 200, 200)
	vpFrame.LightColor = Color3.new(1, 1, 1)

	local wm = Instance.new("WorldModel", vpFrame)
	local clone = randomSecret:Clone()
	
	-- 🎯 Force "Big" visually in the UI
	clone:ScaleTo(clone:GetScale() * 2)
	
	-- 🎯 Apply the visual Mutation material/color!
	if BrainrotData.MutationApplyFunctions[randomMut] then
		BrainrotData.MutationApplyFunctions[randomMut](clone)
	end
	
	clone.Parent = wm

	local cam = Instance.new("Camera", vpFrame)
	vpFrame.CurrentCamera = cam
	
	-- Center the camera on the model perfectly
	local cf, size = clone:GetBoundingBox()
	local maxDim = math.max(size.X, size.Y, size.Z)
	cam.CFrame = CFrame.new(cf.Position + Vector3.new(0, maxDim * 0.5, maxDim * 1.5), cf.Position)

	-- 6. Buttons & Discount Tags
	local discountTag = Instance.new("TextLabel", frame)
	discountTag.Size = UDim2.new(0.8, 0, 0, 20)
	discountTag.Position = UDim2.new(0.1, 0, 0.65, 0) -- Sits perfectly above the Buy button
	discountTag.BackgroundTransparency = 1
	discountTag.RichText = true
	-- Uses HTML tags for Strikethrough <s> and Colors
	discountTag.Text = "<s>USUAL: R$ 399</s>  <font color='#55FF55'><b>75% OFF!</b></font>"
	discountTag.TextColor3 = Color3.fromRGB(255, 100, 100) -- Red for the old price
	discountTag.Font = Enum.Font.GothamBold
	discountTag.TextSize = 14
	discountTag.TextStrokeTransparency = 0 -- Black outline makes it pop

	local buyBtn = Instance.new("TextButton", frame)
	buyBtn.Size = UDim2.new(0.8, 0, 0, 50)
	buyBtn.Position = UDim2.new(0.1, 0, 0.71, 0)
	buyBtn.BackgroundColor3 = Color3.fromRGB(50, 180, 50)
	buyBtn.TextColor3 = Color3.new(1, 1, 1)
	buyBtn.Font = Enum.Font.GothamBlack
	buyBtn.TextSize = 22
	buyBtn.Text = "BUY FOR R$ 99"
	Instance.new("UICorner", buyBtn).CornerRadius = UDim.new(0, 8)
	
	local closeBtn = Instance.new("TextButton", frame)
	closeBtn.Size = UDim2.new(0.8, 0, 0, 35) -- Slightly thinner
	closeBtn.Position = UDim2.new(0.1, 0, 0.86, 0)
	closeBtn.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
	closeBtn.BackgroundTransparency = 1
	closeBtn.TextColor3 = Color3.fromRGB(150, 150, 150)
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 16
	closeBtn.Text = "No Thanks"

	bindButtonSounds(buyBtn)
	bindButtonSounds(closeBtn)

	-- 7. Logic
	closeBtn.Activated:Connect(function()
		HUDClient.playSound("Close")
		if flashRunConnection then flashRunConnection:Disconnect() end
		sg:Destroy()
	end)

	buyBtn.Activated:Connect(function()
		HUDClient.playSound("Click")
		print("🛒 [FlashOffer] Buy clicked! Looking for RemoteEvent...")
		
		-- 🎯 ADDED A 3-SECOND TIMEOUT SO IT DOESN'T FREEZE FOREVER
		local remotesFolder = game.ReplicatedStorage:FindFirstChild("Remotes")
		local setOfferRemote = remotesFolder and remotesFolder:WaitForChild("SetFlashOfferData", 3)

		if setOfferRemote then
			print("🛒 [FlashOffer] Remote found! Sending God Roll data to server...")
			setOfferRemote:FireServer(randomSecret.Name, "Secret", 1, isShiny, isBig, randomMut)
			
			print("🛒 [FlashOffer] Prompting Robux Purchase...")
			MarketplaceService:PromptProductPurchase(player, 3543315877) 
		else
			warn("🚨 ERROR: Could not find 'SetFlashOfferData' in ReplicatedStorage.Remotes!")
			HUDClient.showNotification("Error: Missing RemoteEvent!", Color3.fromRGB(255, 100, 100))
		end
		
		-- Close the window
		if flashRunConnection then flashRunConnection:Disconnect() end
		sg:Destroy()
	end)

	-- 8. Spin the model in the Viewport
	flashRunConnection = RunService.RenderStepped:Connect(function(deltaTime)
		if clone and clone.Parent then
			clone:PivotTo(clone:GetPivot() * CFrame.Angles(0, math.rad(45 * deltaTime), 0))
		end
	end)

	-- 💥 Juicy Pop-in Bounce Animation
	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0
	uiScale.Parent = frame

	-- Step 1: Explode past 100% up to 115%
	local popUp = TweenService:Create(uiScale, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Scale = 1.15})
	-- Step 2: Squish back down to 95%
	local shrinkBack = TweenService:Create(uiScale, TweenInfo.new(0.15, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {Scale = 0.95})
	-- Step 3: Settle perfectly at 100%
	local settle = TweenService:Create(uiScale, TweenInfo.new(0.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {Scale = 1})

	-- Play them in order!
	popUp:Play()
	popUp.Completed:Connect(function() shrinkBack:Play() end)
	shrinkBack.Completed:Connect(function() settle:Play() end)
	
	-- 🌟 PLAY THE MASSIVE CLAIM SOUND
	HUDClient.playSound("Claim")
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

-- ── 🍀 AUTO-BUILD LUCKY BLOCK TIMER UI (BANNER VERSION) ──
local function buildLuckyBlockTimerUI()
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	
	-- ⏳ TOP FIX: Wait up to 30 seconds here! If the server is slow to boot, we don't want the UI to break forever.
	local timerValue = ReplicatedStorage:WaitForChild("LuckyBlockTimer", 30)
	local activeValue = ReplicatedStorage:WaitForChild("LuckyBlockActive", 30)
	
	if not timerValue or not activeValue then 
		warn("⚠️ [HUDClient] LuckyBlock Timer Values not found! UI will not build.")
		return 
	end

	local sg = Instance.new("ScreenGui")
	sg.Name = "EventTimerUI"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = true 
	-- 🛡️ Z-INDEX FIX: Forces the banner to render in front of Zone Popups
	sg.DisplayOrder = 50 
	sg.Parent = playerGui -- Make sure 'playerGui' is defined earlier in your script!

	-- 🎯 BANNER SHAPE & POSITION
	local frame = Instance.new("Frame", sg)
	frame.AnchorPoint = Vector2.new(0.5, 0) -- Centered X, Top Y
	frame.Position = UDim2.new(0.5, 0, 0, 0)
	
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	frame.BackgroundTransparency = 0.2 -- Sleek glass-like look
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)
	
	local uiStroke = Instance.new("UIStroke", frame)
	uiStroke.Thickness = 2

	local titleLabel = Instance.new("TextLabel", frame)
	titleLabel.Size = UDim2.new(0.95, 0, 0.35, 0)
	titleLabel.Position = UDim2.new(0.025, 0, 0.1, 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
	titleLabel.TextScaled = true 

	local timeLabel = Instance.new("TextLabel", frame)
	timeLabel.Size = UDim2.new(1, 0, 0.45, 0)
	timeLabel.Position = UDim2.new(0, 0, 0.45, 0)
	timeLabel.BackgroundTransparency = 1
	timeLabel.Font = Enum.Font.GothamBlack
	timeLabel.TextSize = 22 

	-- 2. Update Logic
	local function updateDisplay()
		-- We can just use the timerValue & activeValue we already established at the top!
		local timeSecs = timerValue.Value
		local mins = math.floor(timeSecs / 60)
		local secs = timeSecs % 60
		local timeString = string.format("%02d:%02d", mins, secs)

		local sizeConstraint = frame:FindFirstChildWhichIsA("UISizeConstraint") 
		if not sizeConstraint then
			sizeConstraint = Instance.new("UISizeConstraint", frame)
		end

		if activeValue.Value == true then
			-- Event is RUNNING
			frame.Size = UDim2.new(0.35, 0, 0, 40) 
			sizeConstraint.MaxSize = Vector2.new(150, 40) 
			
			titleLabel.Text = "🍀 LUCKY BLOCKS"
			timeLabel.TextColor3 = Color3.fromRGB(50, 255, 50)
			uiStroke.Color = Color3.fromRGB(50, 255, 50)
		else
			-- Event is on COOLDOWN
			frame.Size = UDim2.new(0.42, 0, 0, 40) 
			sizeConstraint.MaxSize = Vector2.new(170, 40) 
			
			titleLabel.Text = "NEXT LUCKY BLOCKS IN"
			
			-- Optional: Change these to Gray/Red if you want it to look inactive!
			timeLabel.TextColor3 = Color3.fromRGB(50, 255, 50) 
			uiStroke.Color = Color3.fromRGB(50, 255, 50) 
		end
		
		-- 🎯 THE MISSING LINK: The clock will now update regardless of if the event is active or not!
		timeLabel.Text = timeString
	end

	-- 3. Connect and Run
	timerValue.Changed:Connect(updateDisplay)
	activeValue.Changed:Connect(updateDisplay)
	updateDisplay() -- Run once immediately to set the initial size/text
end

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
			
			-- ✅ We tween LightEmission because it's a single number (Safe!)
			local fade = TweenService:Create(beam, TweenInfo.new(1), {LightEmission = 0})
			fade:Play()
			
			fade.Completed:Once(function()
				if beam then beam:Destroy() end
				if att0 then att0:Destroy() end
			end)
		end
	end)
end

-- ── 🏆 HELPER: COMMAS FOR NUMBERS ──
local function formatNumber(n)
	return tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

function HUDClient.renderCollectionLog()
	if collectionLogUI then collectionLogUI:Destroy() end
	
	local sg = Instance.new("ScreenGui")
	sg.Name = "CollectionLogUI"
	-- 🛡️ Z-INDEX FIX: Renders above the Sticky Button (which is 99998)
	sg.DisplayOrder = 100000 
	sg.Parent = playerGui
	collectionLogUI = sg

	local frame = Instance.new("Frame", sg)
	frame.Name = "MainFrame"
    -- 🎯 FIX 4: Responsive Collection Log
	frame.Size = UDim2.new(0.9, 0, 0.85, 0) -- 90% wide, 85% tall
	frame.AnchorPoint = Vector2.new(0.5, 0.5) 
	frame.Position = UDim2.new(0.5, 0, 0.5, 0) 
	frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
	Instance.new("UICorner", frame)

    local logConstraint = Instance.new("UISizeConstraint", frame)
    logConstraint.MaxSize = Vector2.new(700, 550)
	
	-- 🎨 1. TOP TITLE STYLING
	local title = Instance.new("TextLabel", frame)
	-- 📱 FIX: Shrunk height from 60 down to 40
	title.Size = UDim2.new(1, 0, 0, 40) 
	title.BackgroundTransparency = 1
	title.RichText = true
	title.Text = "<b><font color='#FFFFFF'>🧬 BRAINROT</font> <font color='#FFD700'>COLLECTION</font></b>"
	title.Font = Enum.Font.GothamBlack
	title.TextSize = 22 -- Slightly smaller text to fit
	title.Parent = frame
	Instance.new("UIStroke", title).Thickness = 2
	
	-- ── 🔄 ANIMATION STATE ──
	local animatedModels = {} -- Stores models we want to spin
	local runConnection = nil
	local RunService = game:GetService("RunService")

	local close = Instance.new("TextButton", frame)
	-- 📱 FIX: Shrunk close button slightly and moved it up to match the thinner header
	close.Text = "X"; close.Size = UDim2.new(0, 30, 0, 30)
	close.Position = UDim2.new(1, -35, 0, 5)
	close.BackgroundColor3 = Color3.fromRGB(200, 50, 50); close.TextColor3 = Color3.new(1, 1, 1)
	Instance.new("UICorner", close)
	bindButtonSounds(close)
	
	-- 🧹 CLEANUP ON CLOSE
	close.Activated:Connect(function() 
		HUDClient.playSound("Close")
		if runConnection then runConnection:Disconnect() end -- Stop spinning to save memory!
		sg:Destroy() 
	end)

	-- ── 🧭 2. SIDE NAVIGATION (The Tabs) ──
	local navBar = Instance.new("Frame", frame)
	navBar.Name = "SideNav"
	-- 📱 FIX: Increased height (from -85 to -55) and moved UP (from Y:75 to Y:45)
	navBar.Size = UDim2.new(0, 100, 1, -55)
	navBar.Position = UDim2.new(0, 15, 0, 45)
	navBar.BackgroundTransparency = 1
	Instance.new("UIListLayout", navBar).Padding = UDim.new(0, 8)

	-- ── 📜 3. THE MAIN SCROLLING CONTENT ──
	local scroll = Instance.new("ScrollingFrame", frame)
	-- 📱 FIX: Increased height (from -85 to -55) and moved UP (from Y:75 to Y:45)
	scroll.Size = UDim2.new(1, -135, 1, -55) 
	scroll.Position = UDim2.new(0, 125, 0, 45)
	scroll.BackgroundTransparency = 1; scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	
	local layout = Instance.new("UIListLayout", scroll)
	layout.Padding = UDim.new(0, 15)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	
	-- 🎯 THE FIX: Force it to obey our orderCounter!
	layout.SortOrder = Enum.SortOrder.LayoutOrder

	-- ── 🛠️ 4. DRAWING FUNCTIONS (Tabs) ──
	local function clearScroll()
		for _, child in pairs(scroll:GetChildren()) do
			if not child:IsA("UIListLayout") then child:Destroy() end
		end
		table.clear(animatedModels) -- Clear the animation list when switching tabs
	end

	local function drawItemsTab()
		clearScroll()
		local orderCounter = 0
		
		-- 📊 STATS PANEL (Rates + Rarest Find)
		local statsFrame = Instance.new("Frame", scroll)
		statsFrame.Size = UDim2.new(0.95, 0, 0, 140)
		statsFrame.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
		statsFrame.LayoutOrder = orderCounter; orderCounter += 1
		Instance.new("UICorner", statsFrame)
		Instance.new("UIStroke", statsFrame).Color = Color3.fromRGB(80, 80, 80)

		local ratesLabel = Instance.new("TextLabel", statsFrame)
		ratesLabel.Size = UDim2.new(0.5, -10, 1, -10); ratesLabel.Position = UDim2.new(0, 10, 0, 5)
		ratesLabel.BackgroundTransparency = 1; ratesLabel.RichText = true
		ratesLabel.Font = Enum.Font.GothamBold; ratesLabel.TextSize = 14; ratesLabel.TextColor3 = Color3.new(0.9,0.9,0.9)
		ratesLabel.TextXAlignment = Enum.TextXAlignment.Left
		ratesLabel.Text = "<b><font color='#FFA500'>🛠 VARIANTS:</font></b>\nBig (25%) | ✨ Shiny (10%)\n\n<b><font color='#00FFFF'>🧬 MUTATIONS:</font></b>\nEmerald (20%) | Gold (15%) | Blood (8%)\nDiamond (4%) | Nuclear (2%) | <font color='#AA00FF'>Galaxy (1%)</font>"

		local rarestSubFrame = Instance.new("Frame", statsFrame)
		rarestSubFrame.Size = UDim2.new(0.45, 0, 0.8, 0); rarestSubFrame.Position = UDim2.new(0.52, 0, 0.1, 0)
		rarestSubFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
		Instance.new("UICorner", rarestSubFrame)
		Instance.new("UIStroke", rarestSubFrame).Color = Color3.fromRGB(255, 215, 0)

		local trophyIcon = Instance.new("TextLabel", rarestSubFrame)
		trophyIcon.Text = "🏆"; trophyIcon.Size = UDim2.new(1, 0, 0.4, 0); trophyIcon.TextSize = 25
		trophyIcon.BackgroundTransparency = 1; trophyIcon.Font = Enum.Font.GothamBlack

		local bestLabel = Instance.new("TextLabel", rarestSubFrame)
		bestLabel.Size = UDim2.new(0.9, 0, 0.5, 0); bestLabel.Position = UDim2.new(0.05, 0, 0.45, 0)
		bestLabel.BackgroundTransparency = 1; bestLabel.RichText = true; bestLabel.TextScaled = true
		bestLabel.Font = Enum.Font.GothamBlack

		local function updateBest()
			local name = player:GetAttribute("RarestFindName") or "None Yet"
			local val = player:GetAttribute("RarestFindValue") or 0
			
			if val > 0 then
				-- If they have a valid record:
				bestLabel.Text = "<b><font color='#FFD700'>" .. name .. "</font></b>\n<font color='#FFFFFF'>1 in " .. formatNumber(val) .. "</font>"
			else
				-- If no record is found yet:
				bestLabel.Text = "<b><font color='#888888'>No Record</font></b>\n<font color='#FFFFFF'>Keep hunting!</font>"
			end
		end
		
		updateBest()
		player:GetAttributeChangedSignal("RarestFindValue"):Connect(updateBest)

		-- 📦 DISCOVERY GRID LOOP
		local brainrotFolder = game.ReplicatedStorage:WaitForChild("Brainrots") 
		local discovered = player:GetAttribute("DiscoveredItems") or ""
		local rarityOrder = {"Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythical", "Cosmic", "Secret", "Divine"}

		for _, rarityName in ipairs(rarityOrder) do
			local rarityFolder = brainrotFolder:FindFirstChild(rarityName)
			if not rarityFolder then continue end

			-- 🧮 PRE-CALCULATE PROGRESS (e.g., 5/10)
			local totalInTier = #rarityFolder:GetChildren()
			local foundInTier = 0
			for _, itemModel in pairs(rarityFolder:GetChildren()) do
				if string.find(discovered, itemModel.Name .. ",") then foundInTier += 1 end
			end

			-- 🏷️ HEADER WITH PROGRESS
			local header = Instance.new("TextLabel", scroll)
			header.Size = UDim2.new(0.95, 0, 0, 40); header.RichText = true; header.LayoutOrder = orderCounter; orderCounter += 1
			
			-- Turns gold if 100% complete!
			local progColor = (foundInTier == totalInTier) and "#FFD700" or "#FFFFFF"
			header.Text = "<b>" .. rarityName:upper() .. " <font color='"..progColor.."'>("..foundInTier.."/"..totalInTier..")</font></b>"
			
			header.Font = Enum.Font.GothamBlack; header.TextSize = 20
			header.BackgroundColor3 = RARITY_COLORS[rarityName] or Color3.fromRGB(40, 40, 40)
			Instance.new("UICorner", header)
			Instance.new("UIStroke", header).Thickness = 1.5

			local gridFrame = Instance.new("Frame", scroll)
			gridFrame.Size = UDim2.new(0.95, 0, 0, 0); gridFrame.LayoutOrder = orderCounter; orderCounter += 1
			gridFrame.AutomaticSize = Enum.AutomaticSize.Y; gridFrame.BackgroundTransparency = 1
			Instance.new("UIGridLayout", gridFrame).CellSize = UDim2.new(0, 115, 0, 115)

			-- Inside HUDClient.drawItemsTab() loop:
			for _, itemModel in pairs(rarityFolder:GetChildren()) do
				local isFound = string.find(discovered, itemModel.Name .. ",")
				local slot = Instance.new("Frame", gridFrame)
				slot.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
				Instance.new("UICorner", slot)

				local vp = Instance.new("ViewportFrame", slot)
				vp.Size = UDim2.new(0.9, 0, 0.55, 0) -- Shrink VP slightly to make room for 2 labels
				vp.Position = UDim2.new(0.05, 0, 0.05, 0)
				vp.BackgroundTransparency = 1
				local wm = Instance.new("WorldModel", vp)
				
				local clone = itemModel:Clone()
				clone.Parent = wm
				
				local cam = Instance.new("Camera", vp)
				vp.CurrentCamera = cam
				local cf, size = clone:GetBoundingBox()
				cam.CFrame = CFrame.new(cf.Position + (cf.LookVector * (size.Magnitude * 0.8)), cf.Position)
				
				-- 🏷️ 1. THE ITEM NAME
				local nl = Instance.new("TextLabel", slot)
				nl.Size = UDim2.new(1, 0, 0, 18)
				nl.Position = UDim2.new(0, 0, 0.62, 0)
				nl.BackgroundTransparency = 1
				nl.TextScaled = true
				nl.Font = Enum.Font.GothamBold
				nl.Text = isFound and itemModel.Name or "???"
				nl.TextColor3 = isFound and (RARITY_COLORS[rarityName] or Color3.new(1,1,1)) or Color3.fromRGB(80,80,80)

				-- 🎲 2. THE ODDS LABEL (1 in X)
				local oddsLabel = Instance.new("TextLabel", slot)
				oddsLabel.Size = UDim2.new(1, 0, 0, 14)
				oddsLabel.Position = UDim2.new(0, 0, 0.82, 0)
				oddsLabel.BackgroundTransparency = 1
				oddsLabel.Font = Enum.Font.GothamBold
				oddsLabel.TextSize = 12
				
				-- Calculate the odds based on your RarityDropChances
				-- We assume standard Mutation=None, Big=False, Shiny=False for the base log
				local rarityChances = GameConfig.RarityDropChances or {
					Common = 0.35, Uncommon = 0.25, Rare = 0.15, Epic = 0.10, 
					Legendary = 0.07, Mythical = 0.04, Cosmic = 0.03, Secret = 0.01, Divine = 0.001
				}
				
				local baseProb = rarityChances[rarityName] or 0.1
				local pool = rarityFolder:GetChildren()
				-- Calculate total probability of THIS specific item (Chance of Rarity / Items in that Rarity)
				local itemProb = baseProb / #pool
				local oneInX = math.floor(1 / itemProb)

				oddsLabel.Text = "1 in " .. formatNumber(oneInX)
				oddsLabel.TextColor3 = isFound and Color3.fromRGB(180, 180, 180) or Color3.fromRGB(60, 60, 60)

				if isFound then
					table.insert(animatedModels, clone)
				else
					vp.ImageTransparency = 0.6
					vp.ImageColor3 = Color3.new(0,0,0)
				end
			end
		end
	end

	local function drawMutationsTab()
		clearScroll()
		local orderCounter = 0
		local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
		local discovered = player:GetAttribute("DiscoveredItems") or ""
		local brainrotFolder = game.ReplicatedStorage:WaitForChild(GameConfig.BRAINROT_FOLDER)
		local mutations = {"Emerald", "Gold", "Blood", "Diamond", "Nuclear", "Galaxy"}
		
		for _, mutName in ipairs(mutations) do
			-- 🧮 PRE-CALCULATE PROGRESS FOR MUTATIONS
			local foundInTier = 0
			for _, rarFolder in pairs(brainrotFolder:GetChildren()) do
				for _, itemModel in pairs(rarFolder:GetChildren()) do
					if string.find(discovered, itemModel.Name .. "_" .. mutName .. ",") then
						foundInTier += 1
					end
				end
			end

			if foundInTier > 0 then -- Only show mutation headers if they have at least 1 found
				local header = Instance.new("TextLabel", scroll)
				header.Size = UDim2.new(0.95, 0, 0, 40); header.LayoutOrder = orderCounter; orderCounter += 1; header.RichText = true
				header.Text = "<b>🧬 " .. mutName:upper() .. " COLLECTION ("..foundInTier..")</b>"
				header.TextColor3 = BrainrotData.MutationColors[mutName] or Color3.new(1,1,1)
				header.BackgroundColor3 = Color3.fromRGB(35,35,35); header.Font = Enum.Font.GothamBlack; header.TextSize = 18
				Instance.new("UICorner", header)
				Instance.new("UIStroke", header).Color = header.TextColor3

				local gridFrame = Instance.new("Frame", scroll)
				gridFrame.Size = UDim2.new(0.95, 0, 0, 0); gridFrame.LayoutOrder = orderCounter; orderCounter += 1
				gridFrame.AutomaticSize = Enum.AutomaticSize.Y; gridFrame.BackgroundTransparency = 1
				Instance.new("UIGridLayout", gridFrame).CellSize = UDim2.new(0, 95, 0, 95)

				for _, rarFolder in pairs(brainrotFolder:GetChildren()) do
					for _, itemModel in pairs(rarFolder:GetChildren()) do
						local discoveryKey = itemModel.Name .. "_" .. mutName
						if string.find(discovered, discoveryKey .. ",") then
							local slot = Instance.new("Frame", gridFrame); slot.BackgroundColor3 = Color3.fromRGB(35, 35, 35); Instance.new("UICorner", slot)
							local vp = Instance.new("ViewportFrame", slot); vp.Size = UDim2.new(1, 0, 1, 0); vp.BackgroundTransparency = 1
							local wm = Instance.new("WorldModel", vp)
							
							local clone = itemModel:Clone()
							clone.Parent = wm
							if BrainrotData.MutationApplyFunctions[mutName] then BrainrotData.MutationApplyFunctions[mutName](clone) end
							
							local cam = Instance.new("Camera", vp); vp.CurrentCamera = cam
							local cf, size = clone:GetBoundingBox()
							cam.CFrame = CFrame.new(cf.Position + (cf.LookVector * (size.Magnitude * 0.8)), cf.Position)

							-- ✨ ADD TO SPIN LIST
							table.insert(animatedModels, clone)
						end
					end
				end
			end
		end
		
		-- If they have 0 mutations
		if #animatedModels == 0 then
			local empty = Instance.new("TextLabel", scroll)
			empty.Size = UDim2.new(0.9, 0, 0, 50); empty.BackgroundTransparency = 1
			empty.Text = "No mutations discovered yet! Keep grinding."
			empty.TextColor3 = Color3.fromRGB(150, 150, 150); empty.Font = Enum.Font.GothamBold
		end
	end

	-- ── 🔘 5. BUTTONS AND DEFAULTS ──
	local function createTabBtn(name, text, func)
		local btn = Instance.new("TextButton", navBar)
		btn.Name = name .. "Tab"; btn.Size = UDim2.new(1, 0, 0, 45); btn.RichText = true
		btn.Text = "<b>" .. text .. "</b>"; btn.BackgroundColor3 = Color3.fromRGB(40, 40, 40); btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.GothamBold; Instance.new("UICorner", btn)
		bindButtonSounds(btn)
		btn.Activated:Connect(func) 
		return btn
	end

	createTabBtn("Items", "📦 ITEMS", drawItemsTab)
	createTabBtn("Mutations", "🧬 MUTS", drawMutationsTab)

	-- Initialize default view
	drawItemsTab()

	-- ── 🔄 6. 3D ROTATION LOOP ──
	if runConnection then runConnection:Disconnect() end
	runConnection = RunService.RenderStepped:Connect(function(deltaTime)
		for _, model in ipairs(animatedModels) do
			if model and model.Parent then
				-- Slowly rotate the model on its Y axis (approx 30 degrees per second)
				model:PivotTo(model:GetPivot() * CFrame.Angles(0, math.rad(30 * deltaTime), 0))
			end
		end
	end)
end

local MarketplaceService = game:GetService("MarketplaceService")

-- ── 👥 AUTOMATIC GROUP JOIN LOOP ──
local function startGroupPromptLoop()
	local GROUP_ID = 374382709 -- ⚠️ REPLACE WITH YOUR ACTUAL GROUP ID
	local GroupService = game:GetService("GroupService")
	
	task.spawn(function()
		-- Wait 30 seconds before asking the first time
		task.wait(30) 
		
		while true do
			-- 1. Check if they are already in the group
			local inGroup = false
			local success, err = pcall(function()
				inGroup = player:IsInGroup(GROUP_ID)
			end)
			
			if success and inGroup then
				print("👥 [HUDClient] Player is in the group. Stopping popups.")
				break -- Kills the loop forever for this session!
			end
			
			-- 2. 🛑 THE SAFEZONE CHECK: Only prompt if currentZone is nil!
			if currentZone == nil then
				pcall(function()
					GroupService:PromptJoinAsync(GROUP_ID)
				end)
				-- Wait 10 minutes before asking again
				task.wait(600) 
			else
				-- If they are out hunting, wait 30 seconds and check again
				task.wait(30)
			end
		end
	end)
end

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

	-- ── 3. REGISTER REWARD LISTENER (Updated to stop forced popups) ──
	-- ── TIMER SYNC LISTENER ──
	-- ── TIMER SYNC LISTENER ──
	claimRemote.OnClientEvent:Connect(function(elapsed, claimedTable, incomingTimeline, serverTier)
		currentElapsed = elapsed or 0
		clientClaimed = claimedTable or {}
		currentTierIndex = serverTier or 1
		
		-- 🎯 RESTORE ITEM NAMES & MUTATIONS
		if type(incomingTimeline) == "table" then
			local hexColors = {
				Emerald = "#55FF7F", Gold = "#FFD700", Blood = "#FF0000",
				Diamond = "#00FFFF", Nuclear = "#39FF14", Galaxy = "#AA00FF"
			}
			
			for i = 1, 6 do
				local rollData = incomingTimeline[i]
				if type(rollData) == "table" then
					local tags = {}
					local itemHex = "#DDDDDD" 
					if rollData.IsShiny then table.insert(tags, '<font color="#FFFF00">✨ SHINY</font>') end
					if rollData.IsBig then table.insert(tags, '<font color="#FFFF00">BIG</font>') end
					if rollData.Mutation and rollData.Mutation ~= "None" then 
						itemHex = hexColors[rollData.Mutation] or "#FFFFFF"
						table.insert(tags, '<font color="' .. itemHex .. '">[' .. string.upper(rollData.Mutation) .. ']</font>') 
					end
					if i == 6 then table.insert(tags, '<font color="#FFD700">(JACKPOT)</font>') end
					if rollData.ItemName then table.insert(tags, '<font color="' .. itemHex .. '">' .. rollData.ItemName .. '</font>') end
					
					REWARD_TIERS_CLIENT[i].Mut = table.concat(tags, "\n")
				end
			end
		end

		if rewardWindow and rewardWindow.Enabled then
			HUDClient.refreshRewardPanel()
		end
		
		-- Update HUD Timer Icon
		local tLabel = giftIcon and giftIcon:FindFirstChild("Timer", true)
		if tLabel and REWARD_TIERS[currentTierIndex] then
			local rem = math.max(0, REWARD_TIERS[currentTierIndex].Time - currentElapsed)
			tLabel.Text = string.format("%02d:%02d", math.floor(rem / 60), rem % 60)
		end
	end)

	-- ── 4. UI & INTERACTION SETUP ───────────────────────────────────────────
	findGuis()
	setupStatHooks()

	startGroupPromptLoop()
	buildLuckyBlockTimerUI()
	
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
		task.spawn(startZoneTracking, player.Character)
	end
	
	player.CharacterAdded:Connect(function(char)
		-- 🧹 THE HARD RESET: Force all memory and UI off-screen immediately
		currentZone = nil 
		if zoneLabel then
			-- Physically snap the label back to hidden position (skips tween wait)
			zoneLabel.Position = UDim2.new(0.5, -200, 0, -60)
		end

		-- Small delay to let the engine set your physical spawn position
		task.wait(0.1)

		checkSpeedAndGuide(char)
		startZoneTracking(char) 
	end)

	setupInteractions()

	task.spawn(startTimeRewardLoop)
	
	-- ── 🎁 1R$ WELCOME OFFER LOOP ──
	task.spawn(function()
		-- Wait 60 seconds after the player joins before trying to show it
		task.wait(60) 
		
		while true do
			-- 1. If they already bought it, kill this loop forever!
			if player:GetAttribute("BoughtWelcomeBlock") then 
				break 
			end
			
			-- 2. 🛑 SAFEZONE CHECK: Are they at base? Are they trading?
			if currentZone == nil and not (liveTradeUI and liveTradeUI.Enabled) then
				local welcomeUI = playerGui:FindFirstChild("WelcomeOfferUI")
				if welcomeUI and not welcomeUI.Enabled then
					welcomeUI.Enabled = true
					break -- We successfully showed it, so stop the loop!
				end
			end
			
			-- 3. If they are out hunting or trading, politely wait 5 seconds and check again
			task.wait(5)
		end
	end)

	-- ── 🚨 ESCALATING FLASH OFFER LOOP ──
	task.spawn(function()
		local popupCount = 0
		
		while true do
			local waitTime = 1800 -- 30 mins (The permanent repeating timer)
			
			if popupCount == 0 then waitTime = 600 -- 10 mins (First popup)
			elseif popupCount == 1 then waitTime = 1200 -- 20 mins (Second popup)
			end
			
			task.wait(waitTime)
			
			local welcomeUI = playerGui:FindFirstChild("WelcomeOfferUI")
			local isWelcomeOpen = welcomeUI and welcomeUI.Enabled
			
			-- 🛑 STRICT SAFEZONE CHECK
			if not (liveTradeUI and liveTradeUI.Enabled) and not isWelcomeOpen and isStrictlyInSafezone() then
				HUDClient.showFlashOffer()
				popupCount += 1
			else
				-- If they are out hunting or busy, check again in 30 seconds
				task.wait(30) 
			end
		end
	end)
	-- ──────────────────────────────────
	
	-- buildPromoCounterUI()

	-- 📖 COLLECTION LOG OPEN BUTTON
	local screenGui = playerGui:WaitForChild("ScreenGui")
	local logBtn = Instance.new("TextButton", screenGui)
	logBtn.Name = "CollectionLogBtn"
	logBtn.Size = UDim2.new(0, 50, 0, 50)

	-- 🛠️ THE FIX: Set AnchorPoint to the Middle-Right edge of the button
	logBtn.AnchorPoint = Vector2.new(1, 0.5)

	-- 📱 MOBILE FIX: Moved lower to 0.65 (65% down the screen) to clear the sticky button!
	logBtn.Position = UDim2.new(1, -10, 0.65, 0)

	logBtn.Text = "📖"
	logBtn.TextSize = 30
	logBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
	logBtn.ZIndex = 10
	Instance.new("UICorner", logBtn)

	bindButtonSounds(logBtn) -- 🎵 SOUND HOOK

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
				local container = frame:FindFirstChild("BuyRobux")
				local robuxBtn = container and container:FindFirstChild("TextButton")

				if robuxBtn and productId ~= 0 then
					print("🔗 [HUDClient] Successfully linked Robux button for " .. tierName)
					
					bindButtonSounds(robuxBtn) -- 🎵 SOUND HOOK
					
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

	-- ── 6. FINAL BUTTON & SAFETY NET (BRUTE FORCE) ────────────────────────
	if giftIcon then
		print("🔗 [HUDClient] Wiring Gift Icon...")
		
		-- 🎯 HOVER SOUND
		if giftIcon:IsA("GuiButton") then
			bindButtonSounds(giftIcon)
		end

		giftIcon.MouseButton1Down:Connect(function()
			HUDClient.playSound("Click") -- 🎯 CLICK SOUND

			if not rewardWindow then
				HUDClient.renderRewardPanel()
			else
				rewardWindow.Enabled = not rewardWindow.Enabled
				if rewardWindow.Enabled then
					HUDClient.refreshRewardPanel()
				end
			end
		end)
	else
		warn("🚨 [HUDClient] COULD NOT FIND THE GIFT ICON!")
	end

	-- 🎹 SANITY CHECK: Press "R"
	game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.R then
			if not rewardWindow then
				HUDClient.renderRewardPanel()
			else
				rewardWindow.Enabled = true 
			end
		end
	end)

	task.delay(5, function()
		-- Always poke once on join to get the initial time and item names from the server
		print("📢 [HUDClient] Initial Sync: Poking Server...")
		claimRemote:FireServer()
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