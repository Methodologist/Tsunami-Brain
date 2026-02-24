--------------------------------------------------------------------------------
--  CollectionManager
--  Spawns brainrot pickups on rarity-zone floor parts.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local GameConfig 

local CollectionManager = {}

-- ── State ──────────────────────────────────────────────────────────────────────
local playerBackpacks: { [Player]: { { Name: string, Rarity: string } } } = {}
local playerCarried:   { [Player]: { { Name: string, Rarity: string } } } = {}
local carriedVisuals:  { [Player]: Instance? } = {}
local playerTools:     { [Player]: { Tool } } = {} 
local templates:       { [string]: { { Template: Instance, Name: string } } } = {}
local hasSoldThisSession: { [Player]: boolean } = {}

-- ── Template loading ───────────────────────────────────────────────────────────
local function loadTemplates()
	local root = ReplicatedStorage:WaitForChild(GameConfig.BRAINROT_FOLDER, 30)
	if not root then
		warn("[CollectionManager] ReplicatedStorage." .. GameConfig.BRAINROT_FOLDER .. " not found!")
		return
	end

	local totalLoaded = 0
	for _, rarity in GameConfig.RARITIES do
		local sub = root:FindFirstChild(rarity)
		if sub then
			templates[rarity] = {}
			for _, obj in sub:GetChildren() do
				if obj:IsA("Model") or obj:IsA("BasePart") then
					
					local realName = obj.Name
					local innerModel = obj:FindFirstChildWhichIsA("Model")
					if innerModel and (realName == "RenderedBrainrot" or realName == innerModel.Name) then
						realName = innerModel.Name
					end

					table.insert(templates[rarity], { Template = obj, Name = realName })
					totalLoaded += 1
				end
			end
			print("[CollectionManager] Loaded " .. rarity .. ": " .. #templates[rarity] .. " template(s)")
		else
			if rarity ~= "Divine" then
				warn("[CollectionManager] Rarity folder '" .. rarity .. "' not found in " .. GameConfig.BRAINROT_FOLDER)
			end
		end
	end
	print("[CollectionManager] Total brainrot templates loaded: " .. totalLoaded)
end

-- ── Helpers ────────────────────────────────────────────────────────────────────
local function randomPointOnPart(part: BasePart): Vector3
	local size = part.Size
	local cf   = part.CFrame
	local rx   = (math.random() - 0.5) * size.X
	local rz   = (math.random() - 0.5) * size.Z
	return (cf * CFrame.new(rx, size.Y / 2 + 2, rz)).Position
end

function CollectionManager.pickRandomTemplate(rarity: string): (Instance?, string?)
	local pool = templates[rarity]
	
	-- 🛠️ SMART CHECK: If the pool is empty, try one last time to look at the folder directly
	if not pool or #pool == 0 then
		warn("[CollectionManager] Pool for " .. rarity .. " is empty. Checking folders...")
		
		local root = ReplicatedStorage:FindFirstChild("Brainrots") -- Change to your folder name
		local sub = root and root:FindFirstChild(rarity)
		
		if sub and #sub:GetChildren() > 0 then
			-- Emergency reload of this specific rarity
			templates[rarity] = {}
			for _, obj in sub:GetChildren() do
				if obj:IsA("Model") or obj:IsA("BasePart") then
					table.insert(templates[rarity], { Template = obj, Name = obj.Name })
				end
			end
			pool = templates[rarity]
		end
	end

	-- Final check
	if not pool or #pool == 0 then 
		warn("[CollectionManager] CRITICAL: No templates found for rarity: " .. rarity)
		return nil, nil 
	end
	
	local entry = pool[math.random(1, #pool)]
	return entry.Template, entry.Name
end

local function getOrCreateContainer(): Folder
	local c = workspace:FindFirstChild("BrainrotPickups")
	if not c then
		c = Instance.new("Folder")
		c.Name   = "BrainrotPickups"
		c.Parent = workspace
	end
	return c
end

local function applyExtraTraits(targetClone)
	-- ROLL FOR "BIG" (10% chance)
	if math.random() <= 0.25 then
		targetClone:SetAttribute("IsBig", true)
		if targetClone:IsA("Model") then
			targetClone:ScaleTo(targetClone:GetScale() * 1.5)
		else
			targetClone.Size *= 1.5
		end
	end

	-- ROLL FOR "SHINY" (5% chance)
	if math.random() <= 0.10 then
		targetClone:SetAttribute("IsShiny", true)
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 255, 255)
		local p = targetClone:FindFirstChild("Handle") or targetClone.PrimaryPart or targetClone:FindFirstChildWhichIsA("BasePart", true)
		if p then sparkles.Parent = p end
	end
end

local function attachDynamicTimer(parentPart, duration)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "DynamicDespawnTimer"
	billboard.Adornee = parentPart
	billboard.Size = UDim2.new(0, 100, 0, 30)
	billboard.StudsOffset = Vector3.new(0, 15, 0) -- Pushed up to float above the StatsGui
	billboard.MaxDistance = 40 -- Hides from far away so it doesn't clutter the screen
	billboard.AlwaysOnTop = true
	billboard.ResetOnSpawn = false

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.2
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Text = tostring(duration) .. "s"
	label.Parent = billboard

	billboard.Parent = parentPart
	return label
end

local function calculateOneInX(rarity, mutation, isBig, isShiny)
	-- 🛡️ DEFENSIVE CHECK: Use a local variable to ensure we have the config
	local config = GameConfig 
	
	-- 🔍 FALLBACK DATA: If config is missing, use your standard rates to prevent crashing
	local rarityChances = (config and config.RarityDropChances) or {
		Common = 0.35, Uncommon = 0.25, Rare = 0.15, Epic = 0.10, 
		Legendary = 0.07, Mythical = 0.04, Cosmic = 0.03, Secret = 0.01, Divine = 0.001
	}

	local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
	local mutationChances = (BrainrotData and BrainrotData.MutationDropChances) or { None = 0.50 }

	-- 1. Get Base Rarity Chance (Look up 'Common', 'Uncommon', etc.)
	local rarityProb = rarityChances[rarity] or 0.35
	if rarityProb <= 0 then rarityProb = 0.0001 end -- Divine safety (1 in 10,000)

	-- 2. Get Mutation Chance
	local mutationProb = mutationChances[mutation] or 0.50
	
	-- 3. Trait Chances
	local bigProb = isBig and 0.25 or 1.0
	local shinyProb = isShiny and 0.10 or 1.0
	
	-- 4. Calculate Final Probability
	local totalProb = rarityProb * mutationProb * bigProb * shinyProb
	
	-- Prevent division by zero errors
	if totalProb <= 0 then return 1 end
	
	return math.floor(1 / totalProb)
end

-- ── Tool creation ─────────────────────────────────────────────────────────────────
local function giveToolToPlayer(player: Player, itemName: string, rarity: string, explicitLevel: number, mutation: string, isBig: boolean, isShiny: boolean)
	local robloxBP = player:FindFirstChild("Backpack")
	if not robloxBP then return end

	local root = ReplicatedStorage:FindFirstChild(GameConfig.BRAINROT_FOLDER)
	if not root then return end
	local rarFolder = root:FindFirstChild(rarity)
	if not rarFolder then return end
	
	local template = rarFolder:FindFirstChild(itemName)
	if not template then 
		for _, child in rarFolder:GetChildren() do
			local inner = child:FindFirstChildWhichIsA("Model")
			if child.Name == "RenderedBrainrot" and inner and inner.Name == itemName then
				template = child
				break
			elseif inner and inner.Name == itemName then
				template = child
				break
			end
		end
	end
	
	if not template then return end

	local shinyStr = isShiny and "✨ " or ""
	local bigStr = isBig and "BIG " or ""
	local mutStr = (mutation and mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
	local fullDisplayName = shinyStr .. bigStr .. mutStr .. itemName

	local tool = Instance.new("Tool")
	tool.Name              = fullDisplayName
	tool.CanBeDropped      = false
	tool.RequiresHandle    = true

	local clone = template:Clone()

	-- 📏 1. APPLY BIG/SHINY VISUALS TO THE TOOL
	if isBig then
		if clone:IsA("Model") then
			-- We scale slightly less for tools (1.2x) so they don't block the screen
			clone:ScaleTo(clone:GetScale() * 1.2) 
		else
			clone.Size *= 1.2
		end
	end

	if isShiny then
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 255, 255)
		local p = clone:FindFirstChild("Handle") or clone:FindFirstChildWhichIsA("BasePart", true)
		if p then sparkles.Parent = p end
	end

	-- 2. Clean up logic (your existing code)
	for _, d in clone:GetDescendants() do
		if d:IsA("ProximityPrompt") or d:IsA("BaseScript") then d:Destroy() end
	end

	local handle: BasePart?
	if clone:IsA("BasePart") then
		clone.Name        = "Handle"
		clone.Anchored    = false
		clone.CanCollide = false
		clone.Massless    = true
		clone.Parent      = tool
		handle = clone
	elseif clone:IsA("Model") then
		handle = clone:FindFirstChild("Handle") :: BasePart?
			or clone:FindFirstChild("Root") :: BasePart?
			or clone.PrimaryPart
			or clone:FindFirstChildWhichIsA("BasePart", true)

		if not handle then
			clone:Destroy()
			tool:Destroy()
			return
		end

		handle.Name = "Handle"
		for _, child in clone:GetChildren() do child.Parent = tool end
		clone:Destroy()
	end

	local actualHandle = tool:FindFirstChild("Handle")
	for _, p in tool:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored    = false
			p.CanCollide  = false
			p.Massless    = true
			
			-- 🎯 THE FIX: Weld every extra layout part (like ModelExtents) to the Handle!
			if actualHandle and p ~= actualHandle then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = actualHandle
				weld.Part1 = p
				weld.Parent = p
			end
		end
	end

	tool:SetAttribute("Rarity", rarity)
	tool:SetAttribute("BrainrotName", itemName)
	
	local savedLevel = explicitLevel or 1
	tool:SetAttribute("Level", savedLevel)
	tool:SetAttribute("Mutation", mutation or "None")
	
	-- 🛡️ THE FIX: Add the missing trait attributes so BaseManager can read them!
	tool:SetAttribute("IsBig", isBig or false)
	tool:SetAttribute("IsShiny", isShiny or false)

	local BrainrotData = require(game.ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))

	-- ✨ 1. APPLY VISUAL MUTATION TO THE PHYSICAL EQUIPPED TOOL!
	if mutation and mutation ~= "None" and BrainrotData.MutationApplyFunctions[mutation] then
		BrainrotData.MutationApplyFunctions[mutation](tool)
	end

	-- 📛 2. UPDATE THE TOOL'S OVERHEAD UI
	local statsGui = tool:FindFirstChild("StatsGui", true)
	if statsGui then
		statsGui.Enabled = true
		-- Ensure the UI is stuck to the Handle so it follows the player's hand
		statsGui.Adornee = tool:FindFirstChild("Handle")
		
		local frame = statsGui:FindFirstChild("Frame")
		if frame then
			-- Use the mutation so the tool shows the massive jackpot numbers!
			local baseRate = BrainrotData.GetRate(itemName, mutation or "None") or 0
			local income = math.floor(baseRate * savedLevel)
			
			if frame:FindFirstChild("BrainrotName") then 
				-- ✅ 1. Check for the traits
				local shinyTag = isShiny and "✨ " or ""
				local bigTag = isBig and "BIG " or ""
				local mutTag = (mutation and mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
				
				-- ✅ 2. Stitch them all together in the name
				frame.BrainrotName.Text = shinyTag .. bigTag .. mutTag .. itemName 
				
				-- 🎨 3. Color the text!
				if mutation and mutation ~= "None" and BrainrotData.MutationColors[mutation] then
					frame.BrainrotName.TextColor3 = BrainrotData.MutationColors[mutation]
				end
			end
			
			if frame:FindFirstChild("Class") then frame.Class.Text = rarity:upper() end
			if frame:FindFirstChild("Level") then frame.Level.Text = "Lv." .. savedLevel end
			if frame:FindFirstChild("Rate") then frame.Rate.Text = "$" .. income .. "/s" end
		end
	end

	tool.Parent = robloxBP

	if not playerTools[player] then playerTools[player] = {} end
	table.insert(playerTools[player], tool)
end

local function removeToolFromPlayer(player: Player, itemName: string, rarity: string)
	local tools = playerTools[player]
	if not tools then return end

	for i, tool in tools do
		if tool and tool.Parent
			and tool:GetAttribute("BrainrotName") == itemName
			and tool:GetAttribute("Rarity") == rarity then
			tool:Destroy()
			table.remove(tools, i)
			return
		end
	end

	for _, loc in { player:FindFirstChild("Backpack"), player.Character } do
		if not loc then continue end
		for _, child in loc:GetChildren() do
			if child:IsA("Tool") and child.Name == itemName
				and child:GetAttribute("Rarity") == rarity then
				child:Destroy()
				return
			end
		end
	end
end

local function clearAllTools(player: Player)
	local tools = playerTools[player]
	if tools then
		for _, tool in tools do
			if tool and tool.Parent then tool:Destroy() end
		end
		table.clear(tools)
	end

	for _, loc in { player:FindFirstChild("Backpack"), player.Character } do
		if not loc then continue end
		for _, child in loc:GetChildren() do
			if child:IsA("Tool") and child:GetAttribute("Rarity") then
				child:Destroy()
			end
		end
	end
end

-- ── Carried Visual ─────────────────────────────────────────────────────────────

local function removeCarriedVisual(player: Player)
	local v = carriedVisuals[player]
	if v then
		v:Destroy()
		carriedVisuals[player] = nil
	end

	-- 📛 CLEANUP: Search the whole character for the tag just in case
	local char = player.Character
	if char then
		for _, desc in pairs(char:GetDescendants()) do
			if desc.Name == "ActiveBrainrotDisplay" then
				desc:Destroy()
			end
		end
	end
end

local function attachCarriedVisual(player: Player, templateObj: Instance, name: string, rarity: string, mutation: string, isBig: boolean, isShiny: boolean)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not head then return end

	-- 1. Clean up any existing display first
	removeCarriedVisual(player)

	-- 2. 🏗️ BUILD A FRESH UI (Attached firmly to the HEAD)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ActiveBrainrotDisplay"
	billboard.Adornee = head
	billboard.Parent = head
	billboard.Size = UDim2.new(0, 250, 0, 100) 
	billboard.AlwaysOnTop = true
	
	-- 🎯 HEIGHT FIX: Locks the text in 3D space above the player
	local textHeight = isBig and 6.5 or 5.0
	billboard.StudsOffset = Vector3.new(0, textHeight, 0) 
	billboard.ResetOnSpawn = false

	local frame = Instance.new("Frame", billboard)
	frame.Size = UDim2.new(1, 0, 1, 0)
	frame.BackgroundTransparency = 1

	local nameLabel = Instance.new("TextLabel", frame)
	nameLabel.Size = UDim2.new(1, 0, 0.4, 0)
	
	-- ✨ UPDATE NAME TEXT WITH TRAITS
	local shinyTag = isShiny and "✨ " or ""
	local bigTag = isBig and "BIG " or ""
	local mutTag = (mutation and mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
	nameLabel.Text = shinyTag .. bigTag .. mutTag .. name
	
	local BrainrotData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
	if mutation and mutation ~= "None" and BrainrotData.MutationColors[mutation] then
		nameLabel.TextColor3 = BrainrotData.MutationColors[mutation]
	else
		nameLabel.TextColor3 = Color3.new(1, 1, 1)
	end

	nameLabel.BackgroundTransparency = 1
	nameLabel.TextStrokeTransparency = 0
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextScaled = true

	local rarityLabel = Instance.new("TextLabel", frame)
	rarityLabel.Position = UDim2.new(0, 0, 0.4, 0)
	rarityLabel.Size = UDim2.new(1, 0, 0.3, 0)
	rarityLabel.Text = rarity:upper()
	rarityLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
	rarityLabel.BackgroundTransparency = 1
	rarityLabel.TextStrokeTransparency = 0
	rarityLabel.Font = Enum.Font.GothamBold
	rarityLabel.TextScaled = true

	-- 3. 📦 Attach the physical model
	local clone = templateObj:Clone()
	clone.Name = "CarriedBrainrot"

	if isBig then
		if clone:IsA("Model") then
			clone:ScaleTo(clone:GetScale() * 1.5)
		else
			clone.Size *= 1.5
		end
	end

	if isShiny then
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 255, 255)
		local effectParent = clone:FindFirstChild("Handle") or (clone:IsA("Model") and clone.PrimaryPart) or clone:FindFirstChildWhichIsA("BasePart", true)
		if effectParent then sparkles.Parent = effectParent end
	end
	
	if mutation and BrainrotData.MutationApplyFunctions[mutation] then
		BrainrotData.MutationApplyFunctions[mutation](clone)
	end
	
	-- 🚨 THE ULTIMATE FIX: SANITIZE THE MODEL! 🚨
	-- Destroys rogue Scripts, Humanoids, and old GUIs that break UI rendering!
	for _, d in pairs(clone:GetDescendants()) do
		if d:IsA("BillboardGui") or d:IsA("SurfaceGui") or d:IsA("BaseScript") or d:IsA("Humanoid") then 
			d:Destroy() 
		end
	end

	clone.Parent = char
	
	local yOffset = isBig and 4 or 2.5
	
	if clone:IsA("Model") then
		clone:PivotTo(head.CFrame * CFrame.new(0, yOffset, 0))
	else
		clone.CFrame = head.CFrame * CFrame.new(0, yOffset, 0)
	end

	for _, p in clone:GetDescendants() do
		if p:IsA("BasePart") then 
			p.Anchored = false
			p.CanCollide = false
			p.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = head
			weld.Part1 = p
			weld.Parent = p
		end
	end

	carriedVisuals[player] = clone
end

-- ── Safezone deposit ───────────────────────────────────────────────────────────
local depositCooldowns: { [Player]: number } = {}

local function onSafezoneTouched(hit: BasePart)
	local char = hit.Parent
	if not char then return end
	local player = Players:GetPlayerFromCharacter(char)
	if not player then return end

	-- ── FIX 1: THE LIFE CHECK ──
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return end

	-- ── FIX 2: THE SPEED/TELEPORT CHECK ──
	-- If the player just "snapped" from the hallway to the safezone (death teleport), 
	-- their velocity or position change will be huge. 
	-- We only allow deposit if they are actually standing in the safezone.
	local root = char:FindFirstChild("HumanoidRootPart")
	if root then
		-- Check if the player is actually "Low" enough to be on the floor
		-- (Dead players often float for a second during respawn)
		if root.Position.Y > 50 then -- Adjust 50 to be slightly above your floor height
			return 
		end
	end

	local carried = playerCarried[player]
	if not carried or #carried == 0 then return end

	-- ── FIX 3: THE COOLDOWN ──
	local now = tick()
	if depositCooldowns[player] and (now - depositCooldowns[player]) < 1.5 then return end
	depositCooldowns[player] = now

	CollectionManager.depositCarried(player)
end

function CollectionManager.connectSafezone()
	local map = workspace:WaitForChild("Map", 30)
	if not map then return end
	local misc = map:FindFirstChild("Misc")
	if not misc then return end
	local ground = misc:FindFirstChild("Ground")
	if not ground then return end

	if ground:IsA("BasePart") then
		ground.Touched:Connect(onSafezoneTouched)
	else
		for _, part in ground:GetDescendants() do
			if part:IsA("BasePart") then part.Touched:Connect(onSafezoneTouched) end
		end
	end
end

-- ── Public API (RELOG FIXES APPLIED HERE) ──────────────────────────────────────

local baseMgr -- Local scope variable for cleaner access

function CollectionManager.init(config, remotes, baseManager)
	GameConfig = config
	CollectionManager._remotes = remotes
	CollectionManager._baseMgr = baseManager
	baseMgr = baseManager -- Assign it here!
	
	loadTemplates()
	CollectionManager.connectSafezone()

	-- ── Listen for the Client's "Force Refresh" request ──
	if remotes.UpdateCarried then
		remotes.UpdateCarried.OnServerEvent:Connect(function(player)
			-- The client just asked "What are my stats?"
			-- We send them back immediately.
			CollectionManager.sendCarriedUpdate(player)
		end)
	end

	if remotes.DropItem then
		remotes.DropItem.OnServerEvent:Connect(function(player)
			CollectionManager.dropLastCarried(player)
		end)
	end

	-- 🛡️ THE FAIL-SAFE SYNC LOOP 
	-- This ensures the UI attributes ALWAYS match the database, no matter what!
	task.spawn(function()
		while task.wait(3) do
			for _, p in pairs(game:GetService("Players"):GetPlayers()) do
				local pd = baseMgr and baseMgr.getData(p)
				if pd and pd.OtherData then
					local savedValue = pd.OtherData.RarestFindRarity or 0
					local savedName = pd.OtherData.RarestFindName or "None Yet"
					
					-- If the player's attribute doesn't match the database, force a sync!
					if p:GetAttribute("RarestFindValue") ~= savedValue then
						p:SetAttribute("RarestFindName", savedName)
						p:SetAttribute("RarestFindValue", savedValue)
					end
				end
			end
		end
	end)
end

function CollectionManager.initPlayer(player: Player)
	playerBackpacks[player] = {}
	playerCarried[player]   = {}
end

-- [FIXED] This function now correctly restores mutations on relog
function CollectionManager.rebuildPhysicalBackpack(player: Player)
	local bp = playerBackpacks[player]
	if not bp then return end

	-- 1. Clear any 'ghost' tools left over
	clearAllTools(player)

	-- 2. Loop through saved data and spawn the physical tools
	for _, item in pairs(bp) do
        if item.Name and item.Rarity then
            -- ✅ PASS THE SAVED TRAITS BACK!
            giveToolToPlayer(player, item.Name, item.Rarity, item.Level or 1, item.Mutation or "None", item.IsBig or false, item.IsShiny or false)
        end
    end
	
	CollectionManager.sendBackpackUpdate(player)
	print("🎒 [CollectionManager] Restored " .. #bp .. " items (with mutations) to " .. player.Name .. "'s bar.")
end

function CollectionManager.clearPlayer(player: Player)
	removeCarriedVisual(player)
	clearAllTools(player)
	
	-- 🛡️ We no longer set playerBackpacks or playerCarried to nil here.
	-- This allows BaseManager.saveData to actually find the items to save them.
	
	carriedVisuals[player]   = nil
	playerTools[player]      = nil
	depositCooldowns[player] = nil
end

-- 🎯 THE DATA WIPE: Call this when selling to ensure items don't return on relog
function CollectionManager.clearBackpack(player: Player)
	local bp = playerBackpacks[player]
	if bp then
		local savedBat = nil
		for _, item in ipairs(bp) do
			if item.Name == "Basic Bat" then
				savedBat = item
				break
			end
		end

		table.clear(bp) -- 🧹 Clear everything locally

		if savedBat then
			table.insert(bp, savedBat) -- 🛡️ Only the Bat remains
		end
	end
	
	clearAllTools(player)
	CollectionManager.rebuildPhysicalBackpack(player) 
	CollectionManager.sendBackpackUpdate(player)
	
	-- 💾 CRITICAL: Immediately update the BaseManager's data table
	local pd = CollectionManager._baseMgr.getData(player)
	if pd then
		pd.Brainrots.BrainrotTools = table.clone(playerBackpacks[player])
	end
end

function CollectionManager.getBackpack(player: Player) return playerBackpacks[player] end

-- [UPDATED] setBackpack now syncs your high score to the UI when you join
function CollectionManager.setBackpack(player: Player, bp) 
	playerBackpacks[player] = bp 
	
	-- 🎯 THE HANDSHAKE: Tell the UI what your saved record is!
	if baseMgr then
		local pd = baseMgr.getData(player)
		if pd and pd.OtherData then
			local bestName = pd.OtherData.RarestFindName or "None Yet"
			local bestValue = pd.OtherData.RarestFindRarity or 0
			
			-- This sends the saved data to your HUD instantly
			player:SetAttribute("RarestFindName", bestName)
			player:SetAttribute("RarestFindValue", bestValue)
		end
	end
	
	task.defer(function()
		CollectionManager.rebuildPhysicalBackpack(player)
	end)
end

function CollectionManager.addToBackpack(player, itemName, rarity, level, mutation, isBig, isShiny)
	local bp = CollectionManager.getBackpack(player) 
	
	if not bp then return false end
	
	local maxInv = GameConfig.MAX_INVENTORY or 50
	if #bp >= maxInv then return false end

	-- 🎯 FIX 1: Changed 'name' to 'itemName' to match the function header
	table.insert(bp, {
		Name = itemName,
		Rarity = rarity,
		Level = level or 1,
		Mutation = mutation or "None",
		IsBig = isBig or false,
		IsShiny = isShiny or false
	})

	-- 🎯 FIX 2: Changed 'name' to 'itemName'
	giveToolToPlayer(player, itemName, rarity, level, mutation, isBig, isShiny)

	-- 🧬 COLLECTION LOG & DISCOVERY LOGIC
	local pd = baseMgr and baseMgr.getData(player)
	if pd then
		pd.OtherData.CollectionLog = pd.OtherData.CollectionLog or {}
		
		-- ✨ Key includes mutation for unique discoveries
		local discoveryKey = (mutation and mutation ~= "None") and (itemName .. "_" .. mutation) or itemName
		
		if not pd.OtherData.CollectionLog[discoveryKey] then
			pd.OtherData.CollectionLog[discoveryKey] = true
			
			local discoveredString = ""
			for discName, _ in pairs(pd.OtherData.CollectionLog) do
				discoveredString = discoveredString .. discName .. ","
			end
			player:SetAttribute("DiscoveredItems", discoveredString)
			
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local notify = remotes and remotes:FindFirstChild("NotifyPlayer")
			if notify then
				local displayName = (mutation and mutation ~= "None") and (mutation .. " " .. itemName) or itemName
				notify:FireClient(player, "📖 NEW DISCOVERY: " .. displayName, Color3.fromRGB(255, 215, 0), 5)
			end
		end

		-- 🏆 RAREST FIND CALCULATION
		local currentRollRarity = calculateOneInX(rarity, mutation, isBig, isShiny)
		pd.OtherData.RarestFindRarity = pd.OtherData.RarestFindRarity or 0
		
		if currentRollRarity > pd.OtherData.RarestFindRarity then
			local shinyTag = isShiny and "✨ " or ""
			local bigTag = isBig and "BIG " or ""
			local mutTag = (mutation and mutation ~= "None") and (mutation .. " ") or ""
			
			pd.OtherData.RarestFindRarity = currentRollRarity
			-- 🎯 FIX 3: Changed 'name' to 'itemName'
			pd.OtherData.RarestFindName = shinyTag .. bigTag .. mutTag .. itemName
			
			player:SetAttribute("RarestFindName", pd.OtherData.RarestFindName)
			player:SetAttribute("RarestFindValue", currentRollRarity)
		end
	end
	
	CollectionManager.sendBackpackUpdate(player)
	return true 
end

function CollectionManager.removeFromBackpack(player: Player, index: number)
	local bp = playerBackpacks[player]
	if bp and bp[index] then
		local item = bp[index]
		removeToolFromPlayer(player, item.Name, item.Rarity)
		table.remove(bp, index)
		CollectionManager.sendBackpackUpdate(player)
	end
end

function CollectionManager.removeHighestRarity(player: Player): ({ Name: string, Rarity: string, Level: number })?
	local bp = playerBackpacks[player]
	if not bp or #bp == 0 then return nil end

	local bestIdx, bestTier = 1, 0
	for i, item in bp do
		local tier = GameConfig.RARITY_INDEX[item.Rarity] or 0
		if tier > bestTier then
			bestTier = tier
			bestIdx  = i
		end
	end

	local item = bp[bestIdx]
	
	local returnItem = {
		Name = item.Name,
		Rarity = item.Rarity,
		Level = item.Level or 1,
		Mutation = item.Mutation or "None",
		IsBig = item.IsBig or false,    -- ✅ ADD THIS
		IsShiny = item.IsShiny or false -- ✅ ADD THIS
	}

	removeToolFromPlayer(player, item.Name, item.Rarity)
	table.remove(bp, bestIdx)
	CollectionManager.sendBackpackUpdate(player)
	
	return returnItem
end

local HttpService = game:GetService("HttpService")

function CollectionManager.sendBackpackUpdate(player: Player)
	local backpack = playerBackpacks[player] or {}
	local remote = CollectionManager._remotes.UpdateBackpack
	
	-- 1. Send the standard update for the hotbar/inventory UI
	if remote then 
		remote:FireClient(player, backpack) 
	end

	-- 2. 💾 NEW: Save the data as an Attribute for the Gift/Trade GUIs
	-- We turn the table into a String (JSON) so the Attribute can hold it
	player:SetAttribute("BackpackData", HttpService:JSONEncode(backpack))
end

function CollectionManager.removeToolByName(player: Player, itemName: string, rarity: string)
	-- 🧹 1. Remove the item from the player's internal data table!
	local bp = playerBackpacks[player]
	if bp then
		for i, item in ipairs(bp) do
			if item.Name == itemName and item.Rarity == rarity then
				table.remove(bp, i)
				break -- Only remove ONE copy so we don't accidentally delete duplicates
			end
		end
	end
	
	-- 🔥 2. Destroy the physical tool from their character/backpack
	removeToolFromPlayer(player, itemName, rarity)
end

-- [UPDATED] Uses the correct baseMgr check for capacity
-- [UPDATED] Uses the correct baseMgr check for capacity
-- ⚠️ Notice the new 'mutation' parameter at the end!
function CollectionManager.addToCarried(player: Player, name: string, rarity: string, templateObj: Instance, mutation: string, isBig: boolean, isShiny: boolean): boolean
	local carried = playerCarried[player]
	if not carried then return false end

	local maxCarry = 1 
	if baseMgr then
		local pd = baseMgr.getData(player)
		if pd and pd.OtherData and pd.OtherData.Carry then
			maxCarry = pd.OtherData.Carry
		end
	end

	if #carried >= maxCarry then return false end

	-- 💾 NEW: Save ALL the traits into the carried table!
	table.insert(carried, { 
		Name = name, 
		Rarity = rarity, 
		Mutation = mutation or "None",
		IsBig = isBig or false,
		IsShiny = isShiny or false
	})
	
	-- Pass them to the visual function so the player sees the sparkles/size
	attachCarriedVisual(player, templateObj, name, rarity, mutation, isBig, isShiny)
	
	CollectionManager.sendCarriedUpdate(player)

	-- 🎵 NEW: SATISFYING PICKUP SOUND
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if head then
		local sfx = Instance.new("Sound")
		-- A crisp, satisfying "Pop!" sound (Feel free to change the ID if you find a better one!)
		sfx.SoundId = "rbxassetid://136993031050456" 
		sfx.Volume = 1.5
		sfx.RollOffMaxDistance = 100 -- Ensures players across the map don't hear your pops
		sfx.Parent = head
		sfx:Play()
		game:GetService("Debris"):AddItem(sfx, 2)
	end

	return true
end

function CollectionManager.getCarried(player: Player) return playerCarried[player] end

-- MUST have "CollectionManager." at the front
function CollectionManager.clearCarried(player: Player)
	local carried = playerCarried[player]
	if carried then 
		table.clear(carried) 
	end
	
	-- These two lines are also important for the visual reset
	removeCarriedVisual(player)
	CollectionManager.sendCarriedUpdate(player)
	
	print("🧹 [CollectionManager] Successfully cleared carried items for " .. player.Name)
end

function CollectionManager.depositCarried(player: Player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")

	-- ── THE IRONCLAD LOCK ──
	-- If the player is dead, ABORT the deposit immediately.
	if not hum or hum.Health <= 0 then 
		warn("🚫 [CollectionManager] Blocked deposit attempt from dead player: " .. player.Name)
		return 
	end
	-- ───────────────────────

	local carried = playerCarried[player]
	if not carried or #carried == 0 then return end

	local count = 0
	for _, item in carried do
		if CollectionManager.addToBackpack(player, item.Name, item.Rarity, 1, item.Mutation, item.IsBig, item.IsShiny) then
			count += 1
		end
	end
	
	table.clear(carried)
	removeCarriedVisual(player)
	CollectionManager.sendCarriedUpdate(player)

	local n = CollectionManager._remotes.NotifyPlayer
	if n then 
		if count > 0 then
			n:FireClient(player, "Deposited " .. count .. " brainrot(s) into your backpack!") 
			
			local head = char:FindFirstChild("Head")
			if head then
				-- 🎵 1. SATISFYING SECURE SOUND
				local sfx = Instance.new("Sound")
				sfx.SoundId = "rbxassetid://135329036031873" -- Cash Register 'Cha-Ching!'
				sfx.Volume = 1.2
				sfx.RollOffMaxDistance = 100
				sfx.Parent = head
				sfx:Play()
				game:GetService("Debris"):AddItem(sfx, 3)

				-- ✨ 2. VISUAL SPARKLE BURST (JUICED UP)
				local burstAtt = Instance.new("Attachment")
				-- Raised slightly higher so it clears tall hats
				burstAtt.Position = Vector3.new(0, 2.5, 0) 
				burstAtt.Parent = head

				local emitter = Instance.new("ParticleEmitter")
				emitter.Texture = "rbxassetid://730599293" 
				emitter.Color = ColorSequence.new(Color3.fromRGB(255, 215, 0)) 
				
				-- 🌟 UPGRADE 1: LightEmission makes them glow neon bright and ignore shadows!
				emitter.LightEmission = 1 
				
				-- 🌟 UPGRADE 2: ZOffset forces particles to render ON TOP of the player's hair/accessories
				emitter.ZOffset = 1 
				
				-- 🌟 UPGRADE 3: Doubled the physical size of the stars
				emitter.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1.5), -- Started at 0.8
					NumberSequenceKeypoint.new(1, 0)
				})
				
				-- 🌟 UPGRADE 4: Shoot them out faster and wider (like fireworks)
				emitter.Speed = NumberRange.new(25, 45) 
				emitter.SpreadAngle = Vector2.new(90, 90) -- Changed from 45 to 90 for a huge dome burst
				emitter.EmissionDirection = Enum.NormalId.Top
				
				-- 🌟 UPGRADE 5: High drag makes them explode fast, then suddenly hang in the air
				emitter.Lifetime = NumberRange.new(0.8, 1.5) 
				emitter.Drag = 4 
				
				emitter.Rate = 0 
				emitter.Parent = burstAtt
				
				-- 🌟 UPGRADE 6: Massive increase to particle count!
				-- Base of 40 stars, plus 15 more for EVERY item! (10 items = 190 stars!)
				local emitAmount = 40 + (count * 15)
				emitter:Emit(emitAmount)
				
				game:GetService("Debris"):AddItem(burstAtt, 3)
			end
		else
			n:FireClient(player, "Backpack full! Couldn't deposit.")
		end
	end
end

function CollectionManager.sendCarriedUpdate(player: Player)
	local remote = CollectionManager._remotes.UpdateCarried
	if not remote then return end

	local maxCarry = 1
	local bMgr = CollectionManager._baseMgr
	if bMgr then
		local pd = bMgr.getData(player)
		if pd and pd.OtherData and pd.OtherData.Carry then
			maxCarry = pd.OtherData.Carry
		end
	end

	remote:FireClient(player, playerCarried[player] or {}, maxCarry)

	-- Update the overhead carried display
	CollectionManager.updateOverheadCarry(player, #(playerCarried[player] or {}), maxCarry)
end

-- ── Overhead Carried Display ───────────────────────────────────────────────────
-- Shows "X/Y" above the player's name tag when carrying at least 1 item.
-- Hidden when carried count is 0.

function CollectionManager.updateOverheadCarry(player: Player, count: number, maxCarry: number)
	local char = player.Character
	if not char then return end
	local head = char:FindFirstChild("Head")
	if not head then return end

	local guiName = "CarriedOverhead"
	local billboard = head:FindFirstChild(guiName)

	-- Hide (or don't create) when carrying nothing
	if count < 1 then
		if billboard then billboard.Enabled = false end
		return
	end

	-- Create the BillboardGui if it doesn't exist yet
	if not billboard then
		billboard = Instance.new("BillboardGui")
		billboard.Name            = guiName
		billboard.Adornee         = head
		billboard.Size            = UDim2.new(0, 120, 0, 30)
		-- 🎯 PUSHED UP: Sits cleanly at 8.5 studs so it doesn't overlap the name!
		billboard.StudsOffset     = Vector3.new(0, 8.5, 0) 
		billboard.MaxDistance     = 150
		billboard.ResetOnSpawn    = false
		billboard.AlwaysOnTop     = true
		billboard.ZIndexBehavior  = Enum.ZIndexBehavior.Sibling

		local label = Instance.new("TextLabel")
		label.Name                   = "CarryLabel"
		label.Size                   = UDim2.new(1, 0, 1, 0)
		label.BackgroundTransparency = 1
		label.TextColor3             = Color3.fromRGB(255, 200, 60)
		label.TextStrokeTransparency = 0.15
		label.TextStrokeColor3       = Color3.fromRGB(0, 0, 0)
		label.TextScaled             = true
		label.Font                   = Enum.Font.GothamBold
		label.Text                   = ""
		label.Parent                 = billboard

		billboard.Parent = head
	end

	-- Update text and show
	local label = billboard:FindFirstChild("CarryLabel")
	if label then
		label.Text = count .. "/" .. maxCarry
	end
	billboard.Enabled = true
end

-- ── Spawning with TimerGui ─────────────────────────────────────────────────────

function CollectionManager.spawnAllPickups()
	local map = workspace:WaitForChild("Map", 10)
	if not map then warn("[CollectionManager] Map not found!") return end
	
	local floorsFolder = map:FindFirstChild("floors") or map:FindFirstChild("Floors")
	if not floorsFolder then warn("[CollectionManager] floors folder not found in Map!") return end

	CollectionManager._floorParts = {}
	
	for _, rarity in GameConfig.RARITIES do
		if not GameConfig.SPAWN_COUNTS[rarity] then continue end

		local floorPart = floorsFolder:FindFirstChild(rarity)
		if not floorPart or not floorPart:IsA("BasePart") then continue end
		CollectionManager._floorParts[rarity] = floorPart

		local count = GameConfig.SPAWN_COUNTS[rarity] or 1
		for _ = 1, count do
			CollectionManager.spawnSinglePickup(rarity, floorPart)
		end
	end

	local secretFloor = CollectionManager._floorParts["Secret"]
	if secretFloor then
		CollectionManager._divineSpawned = false
		task.spawn(function()
			while true do
				if not CollectionManager._divineSpawned then
					CollectionManager.spawnDivinePickup(secretFloor)
				end
				task.wait(GameConfig.DIVINE_SPAWN_INTERVAL)
			end
		end)
	end
end

function CollectionManager.spawnSinglePickup(rarity: string, floorPart: BasePart)
	-- Use the module name prefix
	local template, templateName = CollectionManager.pickRandomTemplate(rarity)
	if not template then return end

	local clone = template:Clone()
	clone.Name = "Pickup_" .. rarity .. "_" .. templateName

	-- ✅ CALL THE FUNCTION HERE!
	applyExtraTraits(clone)

	-- 🎲 1. ROLL THE MUTATION DICE
	local BrainrotData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
	local rand = math.random()
	local cumulative = 0
	local chosenMutation = "None"

	for mutation, chance in pairs(BrainrotData.MutationDropChances) do
		cumulative += chance
		if rand <= cumulative then
			chosenMutation = mutation
			break
		end
	end

	-- ✨ 2. APPLY THE VISUALS
	if BrainrotData.MutationApplyFunctions[chosenMutation] then
		BrainrotData.MutationApplyFunctions[chosenMutation](clone)
	end

	-- 💾 3. SAVE IT SO THE PLAYER CAN PICK IT UP
	clone:SetAttribute("Mutation", chosenMutation)

	local pos = randomPointOnPart(floorPart)
	if clone:IsA("Model") then clone:PivotTo(CFrame.new(pos)) else clone.CFrame = CFrame.new(pos) end

	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone

	-- UI Setup
	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		local statsGui = extents.StatsGui
		statsGui.Enabled = true
		local frame = statsGui:FindFirstChild("Frame")
		
		if frame then
			local RARITY_COLORS = {
				["Common"]    = Color3.fromRGB(200, 200, 200),
				["Uncommon"]  = Color3.fromRGB(85, 255, 127),
				["Rare"]      = Color3.fromRGB(0, 170, 255),
				["Epic"]      = Color3.fromRGB(170, 85, 255),
				["Legendary"] = Color3.fromRGB(255, 170, 0),
			}

			if frame:FindFirstChild("BrainrotName") then 
				-- Add the new trait tags here!
				local shinyTag = clone:GetAttribute("IsShiny") and "✨ " or ""
				local bigTag = clone:GetAttribute("IsBig") and "BIG " or ""
				local mutTag = (chosenMutation and chosenMutation ~= "None") and ("[" .. string.upper(chosenMutation) .. "] ") or ""
				
				-- Include them in the text
				frame.BrainrotName.Text = shinyTag .. bigTag .. mutTag .. templateName 
				
				-- ✨ MATCH THE MUTATION COLOR!
				if chosenMutation and chosenMutation ~= "None" and BrainrotData.MutationColors[chosenMutation] then
					frame.BrainrotName.TextColor3 = BrainrotData.MutationColors[chosenMutation]
				end
			end
			
			if frame:FindFirstChild("Class") then 
				frame.Class.Text = rarity:upper()
				frame.Class.TextColor3 = RARITY_COLORS[rarity] or Color3.new(1, 1, 1)
			end
			
			if frame:FindFirstChild("Rate") then
				-- 💰 Gets the REAL rate, and applies the mutation multiplier!
				local baseRate = require(ReplicatedStorage.Data.BrainrotData).GetRate(templateName, chosenMutation)
				frame.Rate.Text = "$" .. math.floor(baseRate) .. "/s"
				frame.Rate.Visible = true
			end

			if frame:FindFirstChild("Level") then frame.Level.Text = "WILD" end
		end
	end

	-- Prompt Parenting
	local promptParent = clone:FindFirstChild("Root") 
		or innerModel:FindFirstChild("Root") 
		or (clone:IsA("BasePart") and clone)
		or clone.PrimaryPart 
		or clone:FindFirstChildWhichIsA("BasePart", true)
		
	if not promptParent then 
		warn("[CollectionManager] Failed to find a BasePart for: " .. templateName)
		clone:Destroy() 
		return 
	end

	for _, existing in clone:GetDescendants() do
		if existing:IsA("ProximityPrompt") or existing:IsA("BaseScript") then existing:Destroy() end
	end

	for _, p in clone:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			if p ~= promptParent then p.CanCollide = false; p.CanTouch = false end
		end
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick Up"
	
	local mutTag = (chosenMutation and chosenMutation ~= "None") and ("[" .. string.upper(chosenMutation) .. "] ") or ""
	prompt.ObjectText = mutTag .. templateName .. " (" .. rarity .. ")"
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptParent

	clone.Parent = getOrCreateContainer()

	local duration = math.random(30, 60)
	local spawnTime = os.time()

	-- 🎯 ATTACH OUR NEW DYNAMIC TIMER
	local timeLabel = attachDynamicTimer(promptParent, duration)

	task.spawn(function()
		while clone and clone.Parent do
			local elapsed = os.time() - spawnTime
			local remaining = duration - elapsed
			
			if remaining <= 0 then
				if not clone:GetAttribute("PickedUp") then
					clone:Destroy()
					-- THIS IS THE NORMAL ITEM RESPAWN
					task.delay(GameConfig.BRAINROT_RESPAWN_DELAY, function()
						CollectionManager.spawnSinglePickup(rarity, floorPart)
					end)
				end
				break
			end
			
			if timeLabel then 
				timeLabel.Text = tostring(remaining) .. "s" 
				if remaining <= 10 then 
					timeLabel.TextColor3 = Color3.fromRGB(255, 60, 60) -- Turns Red!
				end
			end
			task.wait(1)
		end
	end)

	prompt.Triggered:Connect(function(player)
		local carried = playerCarried[player]
		if not carried then return end
		
		-- ✅ We now pull the new attributes from the 'clone' on the ground
		local success = CollectionManager.addToCarried(
			player, 
			templateName, 
			rarity, 
			template, 
			clone:GetAttribute("Mutation"),
			clone:GetAttribute("IsBig"),   -- NEW
			clone:GetAttribute("IsShiny") -- NEW
		)
		
		if success then
			clone:SetAttribute("PickedUp", true)
			clone:Destroy()
			
			task.delay(GameConfig.BRAINROT_RESPAWN_DELAY, function()
				CollectionManager.spawnSinglePickup(rarity, floorPart)
			end)
		else
			local n = CollectionManager._remotes.NotifyPlayer
			if n then 
				n:FireClient(player, "Hands full! Deposit at Safezone.") 
			end
		end
	end)
end

function CollectionManager.spawnDivinePickup(floorPart: BasePart)
	-- Use the module name prefix
	local template, templateName = CollectionManager.pickRandomTemplate("Divine")
	if not template then return end
	CollectionManager._divineSpawned = true

	local clone = template:Clone()
	clone.Name = "Pickup_Divine_" .. templateName

	applyExtraTraits(clone)

	local isBig = clone:GetAttribute("IsBig")

	-- 🎲 ROLL THE MUTATION DICE FOR DIVINE
	local BrainrotData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
	local rand = math.random()
	local cumulative = 0
	local chosenMutation = "None"

	for mutation, chance in pairs(BrainrotData.MutationDropChances) do
		cumulative += chance
		if rand <= cumulative then
			chosenMutation = mutation
			break
		end
	end

	-- ✨ APPLY THE VISUALS
	if BrainrotData.MutationApplyFunctions[chosenMutation] then
		BrainrotData.MutationApplyFunctions[chosenMutation](clone)
	end
	clone:SetAttribute("Mutation", chosenMutation)

	local pos = randomPointOnPart(floorPart)
	if clone:IsA("Model") then clone:PivotTo(CFrame.new(pos)) else clone.CFrame = CFrame.new(pos) end

	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone

	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		local statsGui = extents.StatsGui
		statsGui.Enabled = true
		local frame = statsGui:FindFirstChild("Frame")
		if frame then
			-- 1. Determine the tags based on Attributes
			local shinyTag = clone:GetAttribute("IsShiny") and "✨ " or ""
			local bigTag = isBig and "BIG " or "" -- Check the variable or clone:GetAttribute("IsBig")
			local mutTag = (chosenMutation and chosenMutation ~= "None") and ("[" .. string.upper(chosenMutation) .. "] ") or ""

			-- 2. Update the Name Label (Includes Traits + Mutation + Name)
			if frame:FindFirstChild("BrainrotName") then 
				frame.BrainrotName.Text = shinyTag .. bigTag .. mutTag .. templateName 
				
				-- ✨ Apply the Mutation Color
				if chosenMutation and chosenMutation ~= "None" and BrainrotData.MutationColors[chosenMutation] then
					frame.BrainrotName.TextColor3 = BrainrotData.MutationColors[chosenMutation]
				end
			end

			-- 3. Keep the Divine-specific labels
			if frame:FindFirstChild("Class") then frame.Class.Text = "DIVINE" end
			if frame:FindFirstChild("Level") then frame.Level.Text = "???" end
			if frame:FindFirstChild("Rate") then frame.Rate.Text = "ULTRA RARE" end
		end
	end

	local promptParent = clone:FindFirstChild("Root") 
		or innerModel:FindFirstChild("Root") 
		or (clone:IsA("BasePart") and clone)
		or clone.PrimaryPart 
		or clone:FindFirstChildWhichIsA("BasePart", true)
		
	if not promptParent then 
		clone:Destroy()
		CollectionManager._divineSpawned = false
		return 
	end

	for _, existing in clone:GetDescendants() do
		if existing:IsA("ProximityPrompt") or existing:IsA("BaseScript") then existing:Destroy() end
	end

	for _, p in clone:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			if p ~= promptParent then p.CanCollide = false; p.CanTouch = false end
		end
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick Up"
	
	local mutTag = (chosenMutation and chosenMutation ~= "None") and ("[" .. string.upper(chosenMutation) .. "] ") or ""
	prompt.ObjectText = mutTag .. templateName .. " (Divine)"

	local rarityTimes = {
		Common = 1.0,
		Uncommon = 1.0,
		Rare = 1.5,
		Epic = 1.5,
		Legendary = 2.0,
		Secret = 1.5, -- Safety buff for being far away
		Divine = 1  -- High stakes, but needs to be physically possible
	}

	prompt.HoldDuration = rarityTimes["Divine"] or 3.0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptParent

	clone.Parent = getOrCreateContainer()

	local duration = math.random(30, 60)
	local spawnTime = os.time()

	-- 🎯 ATTACH OUR NEW DYNAMIC TIMER
	local timeLabel = attachDynamicTimer(promptParent, duration)

	task.spawn(function()
		while clone and clone.Parent do
			local elapsed = os.time() - spawnTime
			local remaining = duration - elapsed
			
			if remaining <= 0 then
				if not clone:GetAttribute("PickedUp") then
					clone:Destroy()
					-- THIS IS THE DIVINE ITEM RESPAWN
					CollectionManager._divineSpawned = false
				end
				break
			end
			
			if timeLabel then 
				timeLabel.Text = tostring(remaining) .. "s" 
				if remaining <= 10 then 
					timeLabel.TextColor3 = Color3.fromRGB(255, 60, 60) -- Turns Red!
				end
			end
			task.wait(1)
		end
	end)

	prompt.Triggered:Connect(function(player)
		local carried = playerCarried[player]
		if not carried then return end
		
		-- FIX for Divine Check: Use the dynamic check here too
		local maxCarry = 1
		if baseMgr then
			local pd = baseMgr.getData(player)
			if pd and pd.OtherData and pd.OtherData.Carry then
				maxCarry = pd.OtherData.Carry
			end
		end

		if #carried >= maxCarry then
			local n = CollectionManager._remotes.NotifyPlayer
			if n then n:FireClient(player, "Hands full! Deposit at the Safezone first.") end
			return
		end

		-- 💾 This grabs the mutation off the physical model and saves it to your hands
		local added = CollectionManager.addToCarried(
			player, 
			templateName, 
			"Divine", 
			template, 
			clone:GetAttribute("Mutation"),
			clone:GetAttribute("IsBig"), -- NEW
			clone:GetAttribute("IsShiny") -- NEW
		)
		
		if not added then return end

		clone:SetAttribute("PickedUp", true)
		clone:Destroy()
		CollectionManager._divineSpawned = false

		local n = CollectionManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "CARRYING DIVINE " .. templateName .. "! GET TO SAFETY! [" .. #carried .. "/" .. maxCarry .. "]") end
	end)
end

function CollectionManager.dropLastCarried(player: Player)
	local carried = playerCarried[player]
	if not carried or #carried == 0 then return end

	-- 1. Remove item and grab ALL its data
	local itemData = table.remove(carried, #carried)
	
	-- 2. Position logic
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	
	local spawnPos = (root.CFrame * CFrame.new(0, 0, -5)).Position

	-- 3. Spawn (Now passing all traits back to the physical world)
	CollectionManager.spawnDroppedItem(
		itemData.Rarity, 
		itemData.Name, 
		spawnPos, 
		itemData.Mutation, 
		itemData.IsBig, -- NEW
		itemData.IsShiny -- NEW
	)

	-- 4. Visuals & Update for the next item in your stack
	if #carried > 0 then
		local nextItem = carried[#carried]
		local templateObj = CollectionManager.getTemplate(nextItem.Rarity, nextItem.Name)
		if templateObj then
			-- Update the head visual with the next item's traits
			attachCarriedVisual(
				player, 
				templateObj, 
				nextItem.Name, 
				nextItem.Rarity, 
				nextItem.Mutation, 
				nextItem.IsBig, 
				nextItem.IsShiny
			)
		end
	else
		removeCarriedVisual(player)
	end

	CollectionManager.sendCarriedUpdate(player)
end

function CollectionManager.dropAllCarried(player: Player)
	local carried = playerCarried[player]
	if not carried or #carried == 0 then return end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end

	for _, itemData in pairs(carried) do
		local randomOffset = Vector3.new(math.random(-5, 5), 0, math.random(-5, 5))
		local startPos = root.Position + randomOffset
		
		-- 📏 RAYCAST: Look down from the air to find the floor
		local rayParams = RaycastParams.new()
		rayParams.FilterDescendantsInstances = {char, workspace:FindFirstChild("BrainrotPickups")}
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		
		local rayResult = workspace:Raycast(startPos + Vector3.new(0, 5, 0), Vector3.new(0, -20, 0), rayParams)
		
		-- If we hit the floor, use that Y level. If not, just use the player's Y minus 3.
		local finalY = rayResult and rayResult.Position.Y or (root.Position.Y - 3)
		local spawnPos = Vector3.new(startPos.X, finalY + 0.5, startPos.Z)

		CollectionManager.spawnDroppedItem(
			itemData.Rarity, 
			itemData.Name, 
			spawnPos, 
			itemData.Mutation, 
			itemData.IsBig, 
			itemData.IsShiny
		)
	end

	table.clear(carried)
	removeCarriedVisual(player)
	CollectionManager.sendCarriedUpdate(player)
end

-- Helper to find a specific template by name and rarity
function CollectionManager.getTemplate(rarity: string, name: string): Instance?
	local pool = templates[rarity]
	if not pool then return nil end
	for _, entry in ipairs(pool) do
		if entry.Name == name then
			return entry.Template
		end
	end
	return nil
end

-- Function to spawn the item at a specific spot (Updated for Mutations)
-- Function to spawn the item at a specific spot (Full Logic)
function CollectionManager.spawnDroppedItem(rarity: string, templateName: string, pos: Vector3, mutation: string, isBig: boolean, isShiny: boolean)
	local template = CollectionManager.getTemplate(rarity, templateName)
	if not template then return end

	local clone = template:Clone()
	clone.Name = "Dropped_" .. rarity .. "_" .. templateName
	
	-- 📏 1. APPLY TRAITS
	if isBig then
		if clone:IsA("Model") then 
			clone:ScaleTo(clone:GetScale() * 1.5) 
		else 
			clone.Size *= 1.5 
		end
		clone:SetAttribute("IsBig", true)
	end
	
	if isShiny then
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 255, 255)
		sparkles.Parent = clone:FindFirstChild("Handle") or clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true)
		clone:SetAttribute("IsShiny", true)
	end

	-- 2. POSITION & PHYSICAL SETUP
	if clone:IsA("Model") then 
		clone:PivotTo(CFrame.new(pos)) 
	else 
		clone.CFrame = CFrame.new(pos) 
	end

	-- ⚙️ HITBOX LOGIC: Ensure the item can be picked up and doesn't fall through floor
	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone
	for _, p in pairs(clone:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false -- Stop items from tripping players
			p.CanTouch = true
		end
	end

	-- 3. ✨ APPLY MUTATION
	local BrainrotData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("BrainrotData"))
	if mutation and mutation ~= "None" and BrainrotData.MutationApplyFunctions[mutation] then
		BrainrotData.MutationApplyFunctions[mutation](clone)
	end
	clone:SetAttribute("Mutation", mutation or "None")

	-- 📛 4. UPDATE OVERHEAD UI
	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		local frame = extents.StatsGui:FindFirstChild("Frame")
		if frame then
			local shinyTag = isShiny and "✨ " or ""
			local bigTag = isBig and "BIG " or ""
			local mutTag = (mutation and mutation ~= "None") and ("[" .. string.upper(mutation) .. "] ") or ""
			
			if frame:FindFirstChild("BrainrotName") then
				frame.BrainrotName.Text = shinyTag .. bigTag .. mutTag .. templateName
				if mutation and mutation ~= "None" and BrainrotData.MutationColors[mutation] then
					frame.BrainrotName.TextColor3 = BrainrotData.MutationColors[mutation]
				end
			end
			
			if frame:FindFirstChild("Rate") then
				local rate = BrainrotData.GetRate(templateName, mutation)
				if isBig then rate *= 2 end
				if isShiny then rate *= 1.5 end
				frame.Rate.Text = "$" .. math.floor(rate) .. "/s"
			end
			extents.StatsGui.Enabled = true
		end
	end

	-- 🎯 5. PROMPT SETUP
	local promptParent = clone:FindFirstChild("Root") or clone:FindFirstChild("Handle") or clone:FindFirstChildWhichIsA("BasePart", true)
	if promptParent then
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Pick Up"
		prompt.ObjectText = (isShiny and "✨ " or "") .. templateName .. " (" .. rarity .. ")"
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = 10
		prompt.Parent = promptParent

		prompt.Triggered:Connect(function(player)
			if CollectionManager.addToCarried(player, templateName, rarity, template, clone:GetAttribute("Mutation"), clone:GetAttribute("IsBig"), clone:GetAttribute("IsShiny")) then
				clone:Destroy()
			else
				local n = CollectionManager._remotes.NotifyPlayer
				if n then n:FireClient(player, "Hands full!") end
			end
		end)
	end

	clone.Parent = getOrCreateContainer()

	-- 🎯 THE DROPPED TIMER FIX:
	local duration = 60
	local spawnTime = os.time()
	local timeLabel = nil
	if promptParent then
		timeLabel = attachDynamicTimer(promptParent, duration)
	end

	-- 🧹 Visible Cleanup Loop
	task.spawn(function()
		while clone and clone.Parent do
			local elapsed = os.time() - spawnTime
			local remaining = duration - elapsed
			
			if remaining <= 0 then
				clone:Destroy()
				break
			end
			
			if timeLabel then 
				timeLabel.Text = tostring(remaining) .. "s"
				if remaining <= 10 then 
					timeLabel.TextColor3 = Color3.fromRGB(255, 60, 60) 
				end
			end
			task.wait(1)
		end
	end)
end

function CollectionManager.didPlayerSell(player: Player)
	return hasSoldThisSession[player] or false
end

return CollectionManager