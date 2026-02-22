local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ⚙️ CONFIGURATION
local MAX_HEIGHT = 45 -- 📏 Just above your wall height (41.6)
local LOBBY_POSITION = Vector3.new(-853, 10, -191) -- 📍 Your Lobby X/Z, lowered Y to the ground

local function monitorHeight(player)
	player.CharacterAdded:Connect(function(character)
		local root = character:WaitForChild("HumanoidRootPart")
		
		-- Run the check in the background
		task.spawn(function()
			while character.Parent and root.Parent do
				task.wait(1) -- Check once per second
				
				if root.Position.Y > MAX_HEIGHT then
					-- 🚨 Teleport back to lobby
					root.CFrame = CFrame.new(LOBBY_POSITION)
					
					-- 📢 Notify the player
					local remotes = ReplicatedStorage:FindFirstChild("Remotes")
					if remotes and remotes:FindFirstChild("NotifyPlayer") then
						remotes.NotifyPlayer:FireClient(player, "⚠️ Stay off the walls! Returning to Lobby.")
					end
				end
			end
		end)
	end)
end

-- Initialize for all players
Players.PlayerAdded:Connect(monitorHeight)
for _, player in pairs(Players:GetPlayers()) do
	monitorHeight(player)
end