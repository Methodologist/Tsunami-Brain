--------------------------------------------------------------------------------
--  VIPManager  (Server)
--  - Collects every BasePart inside workspace.VIPWalls.
--  - Applies a +15 % WalkSpeed boost while a VIP player touches a safe zone
--    (within VIP_ZONE_RADIUS studs of any VIPWall).
--  - CanCollide toggling is handled entirely on the client (VIPClient).
--------------------------------------------------------------------------------

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")

local GameConfig -- set in .init()

local VIPManager = {}

local vipWalls:   { BasePart }           = {}
local inSafeZone: { [Player]: boolean }  = {}

-- ── Helpers ────────────────────────────────────────────────────────────────────

function VIPManager.isVIP(player: Player): boolean
	if player.MembershipType == Enum.MembershipType.Premium then
		return true
	end
	if player:GetAttribute("VIP") then
		return true
	end
	return false
end

-- ── Init ───────────────────────────────────────────────────────────────────────

function VIPManager.init(config, remotes, shopMgr)
	GameConfig = config
	VIPManager._remotes = remotes
	VIPManager._shopMgr = shopMgr

	local folder = workspace:WaitForChild("VIPWalls", 30)
	if not folder then
		warn("[VIPManager] workspace.VIPWalls not found!")
		return
	end

	for _, child in folder:GetDescendants() do
		if child:IsA("BasePart") then
			table.insert(vipWalls, child)
		end
	end

	print("[VIPManager] Tracking " .. #vipWalls .. " VIP wall parts")

	RunService.Heartbeat:Connect(function()
		for _, player in Players:GetPlayers() do
			if not VIPManager.isVIP(player) then continue end

			local char = player.Character
			if not char then continue end
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if not hrp then continue end

			local nearWall = false
			for _, wall in vipWalls do
				if (hrp.Position - wall.Position).Magnitude <= GameConfig.VIP_ZONE_RADIUS then
					nearWall = true
					break
				end
			end

			if nearWall and not inSafeZone[player] then
				inSafeZone[player] = true
				VIPManager.applyBoost(player, true)
			elseif not nearWall and inSafeZone[player] then
				inSafeZone[player] = false
				VIPManager.applyBoost(player, false)
			end
		end
	end)
end

function VIPManager.applyBoost(player: Player, active: boolean)
	local char = player.Character
	if not char then return end
	local humanoid = char:FindFirstChildWhichIsA("Humanoid")
	if not humanoid then return end

	if active then
		humanoid.WalkSpeed = humanoid.WalkSpeed * (1 + GameConfig.VIP_SPEED_BOOST)
		player:SetAttribute("VIPBoosted", true)
	else
		if player:GetAttribute("VIPBoosted") then
			humanoid.WalkSpeed = humanoid.WalkSpeed / (1 + GameConfig.VIP_SPEED_BOOST)
			player:SetAttribute("VIPBoosted", nil)
		end
	end
end

function VIPManager.cleanup(player: Player)
	inSafeZone[player] = nil
end

return VIPManager
