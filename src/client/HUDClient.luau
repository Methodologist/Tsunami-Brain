--------------------------------------------------------------------------------
--  HUDClient – Notifications, Inventory Sync, & Shop UI Logic
--  ROBUST VERSION: Separates UI Display from Input Logic to prevent freezing.
--------------------------------------------------------------------------------

local Players                = game:GetService("Players")
local TweenService           = game:GetService("TweenService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local HUDClient = {}

local GameConfig
local remotes
local player    = Players.LocalPlayer
local playerGui

-- ── State Mirrors ──────────────────────────────────────────────────────────────
local localBackpack   = {} 
local localCarried    = {}
local currentMaxCarry = 1 -- Default memory

-- ── UI References (Cached for speed) ───────────────────────────────────────────
local tabsGui         = nil
local notificationGui = nil
local globalNotifGui  = nil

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

	-- Find the main containers
	tabsGui = playerGui:WaitForChild("Tabs", 5)
	notificationGui = playerGui:WaitForChild("CentreNotification", 5) or playerGui:FindFirstChild("Notification")
	globalNotifGui  = playerGui:WaitForChild("GlobalNotifications", 5)
	
	if not tabsGui then warn("[HUDClient] 'Tabs' ScreenGui not found!") end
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
	
	local function updateTier(frameName, amount)
		local frame = shopFrame:FindFirstChild(frameName)
		if not frame then return end
		
		local currL = frame:FindFirstChild("CurrentSpeed")
		local nextL = frame:FindFirstChild("NextSpeed")
		local buyF  = frame:FindFirstChild("Buy")
		local pText = buyF and (buyF:FindFirstChildWhichIsA("TextLabel", true) or buyF:FindFirstChildWhichIsA("TextButton", true))
		
		local baseSpd = GameConfig.BASE_WALK_SPEED or 18
		
		if currL then currL.Text = tostring(baseSpd + level) .. " Speed" end
		if nextL then nextL.Text = tostring(baseSpd + level + amount) .. " Speed" end
		
		if pText then
			if level + amount > (GameConfig.MAX_SPEED_LEVEL or 100) then
				pText.Text = "MAX"
			else
				local baseCost = GameConfig.SPEED_BASE_COST or 800
				local totalCost = 0
				for i = 0, (amount - 1) do
					totalCost += baseCost * math.pow(2, level + i)
				end
				pText.Text = "$" .. formatMoney(totalCost)
			end
		end
	end

	updateTier("Speed1", 1)
	updateTier("Speed2", 5)
	updateTier("Speed3", 10)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  4. DATA SYNC (The "Radio Receiver")
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.updateBackpack(backpack)
	localBackpack = backpack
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

-- ═══════════════════════════════════════════════════════════════════════════════
--  5. PROMPT & BUTTON WIRING (Guaranteed Connection)
-- ═══════════════════════════════════════════════════════════════════════════════

local function setupInteractions()

	-- ── 1. WIRE THE DROP BUTTON (Do this ONCE) ──
	local dropGui = playerGui:WaitForChild("DropGui", 10)
	if dropGui then
		local frame = dropGui:FindFirstChild("Frame")
		local dropBtn = frame and frame:FindFirstChild("ImageButton")
		
		if dropBtn then
			dropBtn.Activated:Connect(function()
				print("🖱️ [HUDClient] Drop button clicked!") -- ADD THIS
				if remotes.DropItem then
					print("📡 [HUDClient] Firing DropItem Remote...") -- ADD THIS
					remotes.DropItem:FireServer()
				else
					warn("❌ [HUDClient] DropItem Remote NOT FOUND!") -- ADD THIS
				end
			end)
			print("✅ [HUDClient] Drop button connected.")
		end
	end
	-- ── 2. PROXIMITY PROMPTS ──
	ProximityPromptService.PromptTriggered:Connect(function(prompt, tp)
		if tp ~= player then return end
		
		print("🔘 [HUDClient] Prompt Triggered: " .. prompt.Name)
		
		if not tabsGui then 
			warn("⚠️ TabsGui not found yet!") 
			return 
		end
		
		if prompt.Name == "SpeedPrompt" then
			local sShop = tabsGui:FindFirstChild("SpeedShop")
			if sShop then sShop.Visible = true end
			
		elseif prompt.Name == "CarryPrompt" then 
			local cShop = tabsGui:FindFirstChild("CarryShop")
			if cShop then 
				cShop.Visible = true 
				
				-- 1. Show whatever we currently remember
				updateCarryDisplays(currentMaxCarry)
				
				-- 2. Ask the server for the absolute latest numbers
				if remotes.UpdateCarried then
					remotes.UpdateCarried:FireServer()
				end
			end
			
		elseif prompt.Name == "SellPrompt" then
			-- Optional: Trigger sell animation?
		end
	end)

	if tabsGui then
		local carryShop = tabsGui:WaitForChild("CarryShop", 5)
		if carryShop then
			local close = carryShop:FindFirstChild("Close")
			if close then close.Activated:Connect(function() carryShop.Visible = false end) end
			
			local buyBtn = carryShop:FindFirstChild("Carry") and carryShop.Carry:FindFirstChild("Buy") and carryShop.Carry.Buy:FindFirstChildWhichIsA("TextButton", true)
			if buyBtn then
				buyBtn.Activated:Connect(function() remotes.BuyCarry:FireServer() end)
			end
		end
	end

	if tabsGui then
		local speedShop = tabsGui:WaitForChild("SpeedShop", 5)
		if speedShop then
			local close = speedShop:FindFirstChild("Close")
			if close then close.Activated:Connect(function() speedShop.Visible = false end) end
			
			local function link(tierName)
				local f = speedShop:FindFirstChild(tierName)
				local b = f and f:FindFirstChild("Buy") and f.Buy:FindFirstChildWhichIsA("TextButton", true)
				if b then b.Activated:Connect(function() remotes.BuySpeed:FireServer(tierName) end) end
			end
			link("Speed1"); link("Speed2"); link("Speed3")
		end
	end
end

local function setupStatHooks()
	if not playerGui then return end
	local screenGui = playerGui:WaitForChild("ScreenGui", 5)
	if not screenGui then return end
	
	local cashFrame = screenGui:FindFirstChild("Cash")
	local speedLabel = cashFrame and cashFrame:FindFirstChild("Speed")
	
	if speedLabel then
		local function hook(char)
			local hum = char:WaitForChild("Humanoid", 10)
			if not hum then return end
			
			local function update()
				local s = hum.WalkSpeed
				speedLabel.Text = "⚡ " .. math.floor(s)
				
				local base = GameConfig.BASE_WALK_SPEED or 18
				local lvl = math.floor(s - base)
				if lvl < 0 then lvl = 0 end
				updateShopDisplays(lvl)
			end
			
			update()
			hum:GetPropertyChangedSignal("WalkSpeed"):Connect(update)
		end
		
		if player.Character then hook(player.Character) end
		player.CharacterAdded:Connect(hook)
	end
	
	local moneyLabel = cashFrame and cashFrame:FindFirstChild("Money")
	if moneyLabel then
		task.spawn(function()
			local ls = player:WaitForChild("leaderstats", 10)
			local m = ls and ls:WaitForChild("Money", 10)
			if m then
				moneyLabel.Text = "$" .. formatMoney(m.Value)
				m.Changed:Connect(function(v) moneyLabel.Text = "$" .. formatMoney(v) end)
			end
		end)
	end
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  INIT
-- ═══════════════════════════════════════════════════════════════════════════════

function HUDClient.init(config, remotesTable)
	GameConfig = config
	remotes    = remotesTable
	
	findGuis()
	setupInteractions()
	setupStatHooks()
	
	if remotes.UpdateCarried then
		remotes.UpdateCarried.OnClientEvent:Connect(function(carriedList, maxCarry)
			-- 1. Standard counter updates
			local count = #carriedList
			currentMaxCarry = maxCarry
			updateCarryDisplays(maxCarry) 

			-- 2. THE DROP BUTTON LOGIC (Paste here!)
			local dropGui = playerGui:FindFirstChild("DropGui")
			if dropGui then
				local isCarrying = count > 0
				
				if isCarrying and not dropGui.Enabled then
					-- Start the frame small so it "pops" in
					dropGui.Frame.Size = UDim2.new(0, 0, 0, 0) 
					dropGui.Enabled = true
					
					-- Pop animation: Change {0, 100, 0, 100} to your actual button size!
					dropGui.Frame:TweenSize(UDim2.new(0, 100, 0, 100), "Out", "Back", 0.3, true)
					
				elseif not isCarrying then
					dropGui.Enabled = false
				end
			end
			
			print("🎒 Inventory Updated: " .. count .. "/" .. maxCarry)
		end)
	end
	if remotes.UpdateBackpack then
		remotes.UpdateBackpack.OnClientEvent:Connect(HUDClient.updateBackpack)
	end
	if remotes.NotifyPlayer then
		remotes.NotifyPlayer.OnClientEvent:Connect(HUDClient.showNotification)
	end
	
	print("✅ [HUDClient] Initialized (Robust Mode)")
end

return HUDClient