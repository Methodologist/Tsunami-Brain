--------------------------------------------------------------------------------
--  EngagementManager
--  - Trench Struggle: when > TRENCH_CROWD_LIMIT players occupy the same
--    rarity zone (workspace.Map.floors.*), a push impulse scatters them.
--------------------------------------------------------------------------------

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")

local GameConfig -- set in .init()

local EngagementManager = {}

local floorZones: { { Part: BasePart, Rarity: string } } = {}

local function isPointInPart(point: Vector3, part: BasePart): boolean
	local local_ = part.CFrame:PointToObjectSpace(point)
	local half   = part.Size / 2
	return math.abs(local_.X) <= half.X
	   and math.abs(local_.Y) <= half.Y + 10
	   and math.abs(local_.Z) <= half.Z
end

local function applyPush(players: { Player })
	local centre = Vector3.zero
	local count  = 0
	for _, plr in players do
		local c = plr.Character
		if not c then continue end
		local hrp = c:FindFirstChild("HumanoidRootPart")
		if hrp then
			centre += hrp.Position
			count  += 1
		end
	end
	if count == 0 then return end
	centre /= count

	for _, plr in players do
		local c = plr.Character
		if not c then continue end
		local hrp = c:FindFirstChild("HumanoidRootPart")
		if not hrp then continue end

		if hrp:FindFirstChild("CrowdPush") then continue end

		local dir = hrp.Position - centre
		if dir.Magnitude < 0.1 then
			dir = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5)
		end
		dir = dir.Unit

		local bv = Instance.new("BodyVelocity")
		bv.Name     = "CrowdPush"
		bv.MaxForce = Vector3.new(1, 0, 1) * GameConfig.TRENCH_PUSH_FORCE * 100
		bv.Velocity = dir * GameConfig.TRENCH_PUSH_FORCE
		bv.P        = 5000
		bv.Parent   = hrp

		task.delay(0.2, function()
			if bv and bv.Parent then bv:Destroy() end
		end)
	end
end

function EngagementManager.init(config)
	GameConfig = config

	local floorsFolder = workspace:FindFirstChild("Map")
		and workspace.Map:FindFirstChild("floors")
	if not floorsFolder then
		warn("[EngagementManager] workspace.Map.floors not found!")
		return
	end

	for _, child in floorsFolder:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(floorZones, { Part = child, Rarity = child.Name })
		end
	end

	RunService.Heartbeat:Connect(function()
		if #floorZones == 0 then return end

		local zonePlayers: { [number]: { Player } } = {}
		for i in floorZones do
			zonePlayers[i] = {}
		end

		for _, plr in Players:GetPlayers() do
			local c = plr.Character
			if not c then continue end
			local hrp = c:FindFirstChild("HumanoidRootPart")
			if not hrp then continue end

			for i, zone in floorZones do
				if isPointInPart(hrp.Position, zone.Part) then
					table.insert(zonePlayers[i], plr)
					break
				end
			end
		end

		for _, pList in zonePlayers do
			if #pList > GameConfig.TRENCH_CROWD_LIMIT then
				applyPush(pList)
			end
		end
	end)
end

return EngagementManager
