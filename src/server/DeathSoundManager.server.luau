local Players = game:GetService("Players")

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(char)
		local humanoid = char:WaitForChild("Humanoid", 10)
		
		if humanoid then
			humanoid.Died:Connect(function()
				local hrp = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head")
				
				if hrp then
					local deathSound = Instance.new("Sound")
					deathSound.SoundId = "rbxassetid://6752876575" -- 🛑 Replace with your Audio ID!
					deathSound.Volume = 1.5
					
					-- 🌍 Make it 3D! 
					deathSound.RollOffMaxDistance = 500 -- How many studs away players can hear it
					deathSound.RollOffMinDistance = 15  -- It stays at max volume if you are within 15 studs
					
					deathSound.Parent = hrp -- Parenting it to the body part makes it 3D
					deathSound:Play()
					
					-- Clean up the audio file after 5 seconds
					game:GetService("Debris"):AddItem(deathSound, 5)
				end
			end)
		end
	end)
end)