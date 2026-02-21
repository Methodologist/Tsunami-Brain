--------------------------------------------------------------------------------
--  VIPClient  –  Client-side VIP wall collision handler
--  Runs every Heartbeat:  if the local player is Premium or has "VIP" attribute,
--  every BasePart inside workspace.VIPWalls is set to CanCollide = false.
--------------------------------------------------------------------------------

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")

local VIPClient = {}

local player     = Players.LocalPlayer
local wallParts: { BasePart } = {}
local isVIP      = false

local function refreshVIPStatus()
    isVIP = (player.MembershipType == Enum.MembershipType.Premium)
        or (player:GetAttribute("IsVIP") == true) -- 💎 Changed "VIP" to "IsVIP"
end

local function collectWalls()
	local folder = workspace:WaitForChild("VIPWalls", 30)
	if not folder then
		warn("[VIPClient] workspace.VIPWalls not found!")
		return
	end
	for _, desc in folder:GetDescendants() do
		if desc:IsA("BasePart") then
			table.insert(wallParts, desc)
		end
	end
	folder.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			table.insert(wallParts, desc)
		end
	end)
end

function VIPClient.init()
	refreshVIPStatus()
	collectWalls()

	player:GetAttributeChangedSignal("IsVIP"):Connect(refreshVIPStatus) -- 💎 Changed "VIP" to "IsVIP"

	RunService.Heartbeat:Connect(function()
		for _, wall in wallParts do
			if wall and wall.Parent then
				wall.CanCollide = not isVIP
			end
		end
	end)
end

function VIPClient.getStatus(): boolean
	return isVIP
end

return VIPClient
