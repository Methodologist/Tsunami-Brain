--------------------------------------------------------------------------------
--  HUDClient  –  Notifications & alerts into EXISTING StarterGui elements
--  Does NOT create any ScreenGui — the game already has:
--      • PlayerGui.CentreNotification or PlayerGui.Notification  (toast messages)
--      • PlayerGui.GlobalNotifications  (rare find popups)
--      • PlayerGui.ScreenGui.Cash       (money and speed display)
--
--  Inventory display uses the default Roblox backpack bar — no custom bar.
--  Tracks backpack + carried state locally so other client modules can query.
--------------------------------------------------------------------------------

local Players                = game:GetService("Players")
local TweenService           = game:GetService("TweenService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local HUDClient = {}

local GameConfig
local remotes
local player    = Players.LocalPlayer
local playerGui: PlayerGui

-- Local state mirrors (updated by server remotes)
local localBackpack: { { Name: string, Rarity: string } } = {}
local localCarried:  { { Name: string, Rarity: string } } = {}

-- ── Rarity colours ─────────────────────────────────────────────────────────────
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
--  Existing GUI references  (notifications)
-- ═══════════════════════════════════════════════════════════════════════════════

local notificationGui: ScreenGui?
local globalNotifGui:  ScreenGui?

local function findGuis()
	playerGui = player:WaitForChild("PlayerGui", 10)
	if not playerGui then
		warn("[HUDClient] PlayerGui not found!")
		return
	end

	notificationGui = playerGui:WaitForChild("CentreNotification", 15)
		or playerGui:FindFirstChild("Notification")
	globalNotifGui  = playerGui:WaitForChild("GlobalNotifications", 15)

	if not notificationGui then warn("[HUDClient] No notification GUI found") end
	if not globalNotifGui  then warn("[HUDClient] PlayerGui.GlobalNotifications not found") end
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Notifications  →  existing StarterGui elements
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.showNotification(text: string, color: Color3?, duration: number?)
	if notificationGui then
		local label = notificationGui:FindFirstChildWhichIsA("TextLabel", true)
		if label then
			label.Text       = text
			label.TextColor3 = color or Color3.fromRGB(255, 255, 255)
			label.Visible    = true

			if label.Parent and label.Parent:IsA("GuiObject") then
				label.Parent.Visible = true
			end
			notificationGui.Enabled = true

			task.delay(duration or 3, function()
				if label and label.Text == text then
					label.Visible = false
					if label.Parent and label.Parent:IsA("GuiObject") then
						label.Parent.Visible = false
					end
				end
			end)
			return
		end
	end

	print("[Notification] " .. text)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Global Alert  →  existing "GlobalNotifications" ScreenGui
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.showGlobalAlert(playerName: string, brainrotName: string, rarity: string)
	local message = playerName .. " FOUND A " .. string.upper(rarity)
		.. " " .. string.upper(brainrotName) .. "!"
	local col = RARITY_COLORS[rarity] or Color3.fromRGB(255, 255, 255)

	if globalNotifGui then
		local label = globalNotifGui:FindFirstChildWhichIsA("TextLabel", true)
		if label then
			label.Text            = message
			label.TextColor3      = col
			label.Visible         = true
			globalNotifGui.Enabled = true

			if label.Parent and label.Parent:IsA("GuiObject") then
				label.Parent.Visible = true
			end

			TweenService:Create(label, TweenInfo.new(0.3, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, 2, true), {
				TextTransparency = 0.3,
			}):Play()

			task.delay(5, function()
				if label then
					label.Visible         = false
					label.TextTransparency = 0
					if label.Parent and label.Parent:IsA("GuiObject") then
						label.Parent.Visible = false
					end
				end
			end)
			return
		end
	end

	print("[GLOBAL ALERT] " .. message)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Backpack & Carried sync  (data only)
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.updateBackpack(backpack: { { Name: string, Rarity: string } })
	localBackpack = backpack
end

function HUDClient.getBackpack(): { { Name: string, Rarity: string } }
	return localBackpack
end

function HUDClient.getBackpackCount(): number
	return #localBackpack
end

function HUDClient.updateCarried(carried, maxCarry)
	localCarried = carried
	
	-- 1. Update the Main HUD (the 0/1 display)
	if playerGui then
		local tabs = playerGui:FindFirstChild("Tabs", true)
		local label = tabs and tabs:FindFirstChild("Carrying", true) and tabs.Carrying:FindFirstChild("CarryingAmount", true)
			
		if label and label:IsA("TextLabel") then
			-- WE MUST USE maxCarry HERE! If it's nil, we use 1 as a last resort.
			label.Text = #carried .. "/" .. (maxCarry or 1)
			print("📊 [HUDClient] Final HUD Sync: " .. label.Text)
		end
	end
	
	-- 2. Update the Shop UI (the "1 Items" -> "2 Items" text)
	if updateCarryDisplays then
		updateCarryDisplays(maxCarry or 1)
	end
end

function HUDClient.getCarried(): { { Name: string, Rarity: string } }
	return localCarried
end

function HUDClient.getCarriedCount(): number
	return #localCarried
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Stats UI Sync (Money, Speed, & Shop Buttons)
-- ═══════════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════════
--  Stats UI Sync (Money, Speed, & Shop Buttons)
-- ═══════════════════════════════════════════════════════════════════════════════

-- Number Formatter (e.g., 15000 -> 15k, 2500000 -> 2.5M)
local SUFFIXES = {"", "k", "M", "B", "T", "Qd", "Qn", "Sx", "Sp", "Oc", "No", "Dc"}
local function formatMoney(n)
	if n < 1000 then return tostring(math.floor(n)) end
	local i = math.floor(math.log10(n) / 3)
	if i > #SUFFIXES - 1 then i = #SUFFIXES - 1 end
	return string.format("%.2f %s", n / (10^(i*3)), SUFFIXES[i+1])
end

-- 2. DYNAMIC SHOP UI UPDATER
local function updateShopDisplays(currentSpeedLevel)
	-- FIX: Find the frame inside the function
	local tabs = playerGui:FindFirstChild("Tabs", true)
	local shopFrame = tabs and tabs:FindFirstChild("SpeedShop")
	if not shopFrame then return end
	
	local level = currentSpeedLevel or 0
    -- ... rest of your function logic is perfect
	
	local function updateTier(frameName, amount)
		local frame = shopFrame:FindFirstChild(frameName)
		if not frame then return end
		
		local currSpeedLabel = frame:FindFirstChild("CurrentSpeed")
		local nextSpeedLabel = frame:FindFirstChild("NextSpeed")
		local buyFrame = frame:FindFirstChild("Buy")
		local priceText = buyFrame and (buyFrame:FindFirstChildWhichIsA("TextLabel", true) or buyFrame:FindFirstChildWhichIsA("TextButton", true))
		
		if currSpeedLabel then 
			currSpeedLabel.Text = tostring(GameConfig.BASE_WALK_SPEED + level) .. " Speed" 
		end
		if nextSpeedLabel then 
			nextSpeedLabel.Text = tostring(GameConfig.BASE_WALK_SPEED + level + amount) .. " Speed" 
		end
		
		if priceText then
			if level + amount > GameConfig.MAX_SPEED_LEVEL then
				priceText.Text = "MAX"
			else
				-- ── DOUBLING FORMULA ──
				local baseCost = GameConfig.SPEED_BASE_COST or 800
				local totalCost = 0

				-- If level is 0, we want level 1, 2, 3...
				-- We use 'i' to offset from the current level
				for i = 0, (amount - 1) do
					local power = level + i
					totalCost += baseCost * math.pow(2, power)
				end

				priceText.Text = "$" .. formatMoney(totalCost)
			end
		end
	end

	updateTier("Speed1", 1)
	updateTier("Speed2", 5)
	updateTier("Speed3", 10)
end

local function updateCarryDisplays(currentCarry)
    local tabs = playerGui:FindFirstChild("Tabs", true)
    local shop = tabs and tabs:FindFirstChild("CarryShop")
    if not shop then return end
    
    local frame = shop:FindFirstChild("Carry")
    local priceText = frame and frame:FindFirstChild("Buy") and frame.Buy:FindFirstChildWhichIsA("TextLabel", true)
    
    if frame then
        if frame:FindFirstChild("CurrentCarry") then frame.CurrentCarry.Text = currentCarry .. " Items" end
        if frame:FindFirstChild("NextCarry") then frame.NextCarry.Text = (currentCarry + 1) .. " Items" end
        if priceText then
            local cost = (GameConfig.CARRY_BASE_COST or 2000) * math.pow(2, currentCarry - 1)
            priceText.Text = "$" .. formatMoney(cost)
        end
    end
end

local function setupStatsUI()
	local screenGui = playerGui and playerGui:WaitForChild("ScreenGui", 10)
	local tabsGui = playerGui and playerGui:WaitForChild("Tabs", 10)
	local shopFrame = tabsGui and tabsGui:WaitForChild("SpeedShop", 10)
	
	-- 1. MONEY DISPLAY
	if screenGui then
		local cashFrame = screenGui:WaitForChild("Cash", 10)
		local moneyLabel = cashFrame and cashFrame:FindFirstChild("Money")
		
		if moneyLabel then
			task.spawn(function()
				local leaderstats = player:WaitForChild("leaderstats", 15)
				local moneyValue = leaderstats and leaderstats:WaitForChild("Money", 10)
				if not moneyValue then return end

				moneyLabel.Text = "$" .. formatMoney(moneyValue.Value)
				moneyValue.Changed:Connect(function(newValue)
					moneyLabel.Text = "$" .. formatMoney(newValue)
				end)
			end)
		end
	end

	-- 3. SPEED & SHOP HOOKS
	if screenGui then
		local cashFrame = screenGui:WaitForChild("Cash", 10)
		local speedLabel = cashFrame and cashFrame:FindFirstChild("Speed")

		if speedLabel then
			local function hookCharacterSpeed(character)
				local humanoid = character:WaitForChild("Humanoid", 5)
				if not humanoid then return end

				local function onSpeedChanged()
					local currentSpeed = humanoid.WalkSpeed
					speedLabel.Text = "⚡ " .. tostring(math.floor(currentSpeed))
					
					-- FIX: Use 18 as the true floor if that's your starting speed
					local base = GameConfig.BASE_WALK_SPEED or 18
					local calculatedLevel = math.floor(currentSpeed - base)
					
					if calculatedLevel < 0 then calculatedLevel = 0 end
					
					updateShopDisplays(calculatedLevel)
				end

				onSpeedChanged()
				humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(onSpeedChanged)
			end

			if player.Character then hookCharacterSpeed(player.Character) end
			player.CharacterAdded:Connect(hookCharacterSpeed)
		end
	end

	-- ── 4. PROMPT HANDLING (GLOBAL) ──
	-- This sits OUTSIDE all IF blocks so it always works!
	ProximityPromptService.PromptTriggered:Connect(function(prompt, tp)
		if tp ~= player then return end
		
		if prompt.Name == "SpeedPrompt" then
			local sShop = tabsGui:FindFirstChild("SpeedShop")
			if sShop then sShop.Visible = true end
		elseif prompt.Name == "CarryPrompt" then 
			local cShop = tabsGui:FindFirstChild("CarryShop")
			if cShop then 
				cShop.Visible = true 
				-- Forces a refresh so prices are accurate immediately
				remotes.UpdateCarried:FireServer() 
			end
		end
	end)

	-- ── 5. SPEED SHOP WIRING ──
	if shopFrame then
		local function wireBuyButton(tierName)
			local tierFrame = shopFrame:FindFirstChild(tierName)
			local buyFrame = tierFrame and tierFrame:FindFirstChild("Buy")
			local btn = buyFrame and buyFrame:FindFirstChildWhichIsA("TextButton", true)
			
			if btn then
				btn.Activated:Connect(function()
					remotes.BuySpeed:FireServer(tierName)
				end)
			end
		end

		wireBuyButton("Speed1")
		wireBuyButton("Speed2")
		wireBuyButton("Speed3")
		
		local closeBtn = shopFrame:FindFirstChild("Close")
		if closeBtn then
			closeBtn.Activated:Connect(function() shopFrame.Visible = false end)
		end
	end

	-- ── 6. CARRY SHOP WIRING ──
	local carryShop = tabsGui:FindFirstChild("CarryShop")
	if carryShop then
		local carryFrame = carryShop:FindFirstChild("Carry")
		local buyBtn = carryFrame and carryFrame:FindFirstChild("Buy") and carryFrame.Buy:FindFirstChildWhichIsA("TextButton", true)
		
		if buyBtn then
			buyBtn.Activated:Connect(function()
				remotes.BuyCarry:FireServer()
			end)
		end
		
		local cClose = carryShop:FindFirstChild("Close")
		if cClose then
			cClose.Activated:Connect(function() carryShop.Visible = false end)
		end
	end
end -- This ends setupStatsUI

-- ═══════════════════════════════════════════════════════════════════════════════
--  Init
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.init(config, remotesTable)
	GameConfig = config
	remotes    = remotesTable
	findGuis()
	
	-- Start real-time stat tracking and Shop UI wiring
	setupStatsUI()
end

return HUDClient