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

local function pickRandomTemplate(rarity: string): (Instance?, string?)
	local pool = templates[rarity]
	if not pool or #pool == 0 then return nil, nil end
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

-- ── Tool creation ─────────────────────────────────────────────────────────────────
local function giveToolToPlayer(player: Player, itemName: string, rarity: string)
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

	local tool = Instance.new("Tool")
	tool.Name              = itemName
	tool.CanBeDropped      = false
	tool.RequiresHandle    = true

	local clone = template:Clone()

	for _, d in clone:GetDescendants() do
		if d:IsA("ProximityPrompt") or d:IsA("BaseScript") then d:Destroy() end
	end

	local handle: BasePart?
	if clone:IsA("BasePart") then
		clone.Name       = "Handle"
		clone.Anchored   = false
		clone.CanCollide = false
		clone.Massless   = true
		clone.Parent     = tool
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

	for _, p in tool:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored   = false
			p.CanCollide = false
			p.Massless   = true
		end
	end

	tool:SetAttribute("Rarity", rarity)
	tool:SetAttribute("BrainrotName", itemName)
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
end

local function attachCarriedVisual(player: Player, templateObj: Instance, name: string, rarity: string)
	local char = player.Character
	if not char then return end
	local head = char:FindFirstChild("Head")
	if not head then return end

	removeCarriedVisual(player)

	local clone = templateObj:Clone()
	clone.Name = "CarriedBrainrot"

	for _, d in clone:GetDescendants() do
		if d:IsA("ProximityPrompt") or d:IsA("BaseScript") then 
			d:Destroy() 
		end
	end

	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone
	
	local root = clone:FindFirstChild("Root") or innerModel:FindFirstChild("Root")
	if root and root:FindFirstChild("TimerGui") then
		root.TimerGui.Enabled = false
	end

	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		extents.StatsGui.Enabled = true
		local frame = extents.StatsGui:FindFirstChild("Frame")
		if frame then
			if frame:FindFirstChild("BrainrotName") then frame.BrainrotName.Text = name end
			if frame:FindFirstChild("Class") then frame.Class.Text = rarity end
			if frame:FindFirstChild("Level") then frame.Level.Text = "Lv.1" end
			if frame:FindFirstChild("Rate") then frame.Rate.Text = "Carried" end
		end
	end

	local function prepPart(p: BasePart)
		p.Anchored   = false
		p.CanCollide = false
		p.CanTouch   = false
		p.CanQuery   = false
		p.Massless   = true
	end

	clone.Parent = char
	if clone:IsA("Model") then
		clone:PivotTo(head.CFrame * CFrame.new(0, head.Size.Y + 1, 0))
	else
		clone.CFrame = head.CFrame * CFrame.new(0, head.Size.Y + 1, 0)
	end

	for _, p in clone:GetDescendants() do
		if p:IsA("BasePart") then 
			prepPart(p) 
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

	local carried = playerCarried[player]
	if not carried or #carried == 0 then return end

	local now = tick()
	if depositCooldowns[player] and (now - depositCooldowns[player]) < 1 then return end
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

-- ── Public API ─────────────────────────────────────────────────────────────────

function CollectionManager.init(config, remotes)
	GameConfig = config
	CollectionManager._remotes = remotes
	loadTemplates()
	CollectionManager.connectSafezone()
end

function CollectionManager.initPlayer(player: Player)
	playerBackpacks[player] = {}
	playerCarried[player]   = {}
end

function CollectionManager.clearPlayer(player: Player)
	removeCarriedVisual(player)
	clearAllTools(player)
	playerBackpacks[player]  = nil
	playerCarried[player]    = nil
	carriedVisuals[player]   = nil
	playerTools[player]      = nil
	depositCooldowns[player] = nil
end

function CollectionManager.clearBackpack(player: Player)
	CollectionManager.clearPlayer(player)
end

function CollectionManager.getBackpack(player: Player) return playerBackpacks[player] end
function CollectionManager.setBackpack(player: Player, bp) playerBackpacks[player] = bp end

function CollectionManager.addToBackpack(player: Player, name: string, rarity: string): boolean
	local bp = playerBackpacks[player]
	if not bp then return false end
	table.insert(bp, { Name = name, Rarity = rarity })
	giveToolToPlayer(player, name, rarity)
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

function CollectionManager.removeHighestRarity(player: Player): ({ Name: string, Rarity: string })?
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
	removeToolFromPlayer(player, item.Name, item.Rarity)
	table.remove(bp, bestIdx)
	CollectionManager.sendBackpackUpdate(player)
	return item
end

function CollectionManager.sendBackpackUpdate(player: Player)
	local remote = CollectionManager._remotes.UpdateBackpack
	if remote then remote:FireClient(player, playerBackpacks[player] or {}) end
end

function CollectionManager.removeToolByName(player: Player, itemName: string, rarity: string)
	removeToolFromPlayer(player, itemName, rarity)
end

function CollectionManager.getCarried(player: Player) return playerCarried[player] end

function CollectionManager.clearCarried(player: Player)
	local carried = playerCarried[player]
	if carried then table.clear(carried) end
	removeCarriedVisual(player)
	CollectionManager.sendCarriedUpdate(player)
end

function CollectionManager.addToCarried(player, name, rarity, templateObj): boolean
	local carried = playerCarried[player]
	if not carried then return false end
	if #carried >= GameConfig.MAX_BACKPACK then return false end
	table.insert(carried, { Name = name, Rarity = rarity })
	attachCarriedVisual(player, templateObj, name, rarity)
	CollectionManager.sendCarriedUpdate(player)
	return true
end

function CollectionManager.depositCarried(player: Player)
	local carried = playerCarried[player]
	if not carried or #carried == 0 then return end

	local bp = playerBackpacks[player]
	if not bp then
		playerBackpacks[player] = {}
		bp = playerBackpacks[player]
	end

	local count = #carried
	for _, item in carried do
		table.insert(bp, item)
		giveToolToPlayer(player, item.Name, item.Rarity)
	end
	table.clear(carried)

	removeCarriedVisual(player)
	CollectionManager.sendBackpackUpdate(player)
	CollectionManager.sendCarriedUpdate(player)

	local n = CollectionManager._remotes.NotifyPlayer
	if n then n:FireClient(player, "Deposited " .. count .. " brainrot(s) into your backpack!") end
end

function CollectionManager.sendCarriedUpdate(player: Player)
	local remote = CollectionManager._remotes.UpdateCarried
	if remote then remote:FireClient(player, playerCarried[player] or {}) end
end

-- ── Spawning with TimerGui ─────────────────────────────────────────────────────

function CollectionManager.spawnAllPickups()
	local map = workspace:WaitForChild("Map", 10)
	if not map then warn("[CollectionManager] Map not found!") return end
	
	-- Handles both "floors" and "Floors" just in case of typos
	local floorsFolder = map:FindFirstChild("floors") or map:FindFirstChild("Floors")
	if not floorsFolder then warn("[CollectionManager] floors folder not found in Map!") return end

	CollectionManager._floorParts = {}
	local totalSpawned = 0
	
	for _, rarity in GameConfig.RARITIES do
		if not GameConfig.SPAWN_COUNTS[rarity] then continue end

		local floorPart = floorsFolder:FindFirstChild(rarity)
		if not floorPart or not floorPart:IsA("BasePart") then continue end
		CollectionManager._floorParts[rarity] = floorPart

		local count = GameConfig.SPAWN_COUNTS[rarity] or 1
		for _ = 1, count do
			CollectionManager.spawnSinglePickup(rarity, floorPart)
			totalSpawned += 1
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
	local template, templateName = pickRandomTemplate(rarity)
	if not template then return end

	local clone = template:Clone()
	clone.Name = "Pickup_" .. rarity .. "_" .. templateName

	local pos = randomPointOnPart(floorPart)
	if clone:IsA("Model") then clone:PivotTo(CFrame.new(pos)) else clone.CFrame = CFrame.new(pos) end

	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone

	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then
		extents.StatsGui.Enabled = false
	end

	-- Massive Safety Net: Always finds a part to attach the Prompt to
	local promptParent = clone:FindFirstChild("Root") 
		or innerModel:FindFirstChild("Root") 
		or (clone:IsA("BasePart") and clone)
		or clone.PrimaryPart 
		or clone:FindFirstChildWhichIsA("BasePart", true)
		
	if not promptParent then 
		warn("[CollectionManager] Failed to find a BasePart to attach prompt for: " .. templateName)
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
	prompt.ObjectText = templateName .. " (" .. rarity .. ")"
	prompt.HoldDuration = 0.1
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptParent

	local timerGui = promptParent:FindFirstChild("TimerGui")
	local timeLabel = timerGui and timerGui:FindFirstChild("TimeLeft") and timerGui.TimeLeft:FindFirstChild("TimeLeft")
	if timerGui then timerGui.Enabled = true end

	clone.Parent = getOrCreateContainer()

	local duration = 30
	local spawnTime = os.time()

	task.spawn(function()
		while clone and clone.Parent do
			local elapsed = os.time() - spawnTime
			local remaining = duration - elapsed
			
			if remaining <= 0 then
				if not clone:GetAttribute("PickedUp") then
					clone:Destroy()
					task.delay(GameConfig.BRAINROT_RESPAWN_DELAY, function()
						CollectionManager.spawnSinglePickup(rarity, floorPart)
					end)
				end
				break
			end
			
			if timeLabel then timeLabel.Text = tostring(remaining) .. "s" end
			task.wait(1)
		end
	end)

	prompt.Triggered:Connect(function(player)
		local carried = playerCarried[player]
		if not carried then return end
		if #carried >= GameConfig.MAX_BACKPACK then
			local n = CollectionManager._remotes.NotifyPlayer
			if n then n:FireClient(player, "Hands full! Deposit at the Safezone first.") end
			return
		end

		local added = CollectionManager.addToCarried(player, templateName, rarity, template)
		if not added then return end

		clone:SetAttribute("PickedUp", true) 
		clone:Destroy()

		local n = CollectionManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "Carrying " .. templateName .. " — return to Safezone! [" .. #carried .. "/" .. GameConfig.MAX_BACKPACK .. "]") end

		task.delay(GameConfig.BRAINROT_RESPAWN_DELAY, function()
			CollectionManager.spawnSinglePickup(rarity, floorPart)
		end)
	end)
end

function CollectionManager.spawnDivinePickup(floorPart: BasePart)
	local template, templateName = pickRandomTemplate("Divine")
	if not template then return end
	CollectionManager._divineSpawned = true

	local clone = template:Clone()
	clone.Name = "Pickup_Divine_" .. templateName

	local pos = randomPointOnPart(floorPart)
	if clone:IsA("Model") then clone:PivotTo(CFrame.new(pos)) else clone.CFrame = CFrame.new(pos) end

	local innerModel = clone:FindFirstChildWhichIsA("Model") or clone

	local extents = innerModel:FindFirstChild("ModelExtents")
	if extents and extents:FindFirstChild("StatsGui") then extents.StatsGui.Enabled = false end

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
	prompt.ObjectText = templateName .. " (Divine)"
	prompt.HoldDuration = 0.1
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptParent

	local timerGui = promptParent:FindFirstChild("TimerGui")
	local timeLabel = timerGui and timerGui:FindFirstChild("TimeLeft") and timerGui.TimeLeft:FindFirstChild("TimeLeft")
	if timerGui then timerGui.Enabled = true end

	clone.Parent = getOrCreateContainer()

	local duration = 30
	local spawnTime = os.time()

	task.spawn(function()
		while clone and clone.Parent do
			local elapsed = os.time() - spawnTime
			local remaining = duration - elapsed
			
			if remaining <= 0 then
				if not clone:GetAttribute("PickedUp") then
					clone:Destroy()
					CollectionManager._divineSpawned = false
				end
				break
			end
			
			if timeLabel then timeLabel.Text = tostring(remaining) .. "s" end
			task.wait(1)
		end
	end)

	prompt.Triggered:Connect(function(player)
		local carried = playerCarried[player]
		if not carried then return end
		if #carried >= GameConfig.MAX_BACKPACK then
			local n = CollectionManager._remotes.NotifyPlayer
			if n then n:FireClient(player, "Hands full! Deposit at the Safezone first.") end
			return
		end

		local added = CollectionManager.addToCarried(player, templateName, "Divine", template)
		if not added then return end

		clone:SetAttribute("PickedUp", true)
		clone:Destroy()
		CollectionManager._divineSpawned = false

		local n = CollectionManager._remotes.NotifyPlayer
		if n then n:FireClient(player, "CARRYING DIVINE " .. templateName .. "! GET TO SAFETY! [" .. #carried .. "/" .. GameConfig.MAX_BACKPACK .. "]") end
	end)
end

return CollectionManager