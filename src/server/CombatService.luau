local CollectionManager = require(game:GetService("ServerScriptService"):WaitForChild("Server"):WaitForChild("CollectionManager"))

local CombatService = {}

function CombatService.applyKnockback(attackerRoot, victimChar, power)
	local victimRoot = victimChar:FindFirstChild("HumanoidRootPart")
	local hum = victimChar:FindFirstChild("Humanoid")
	
	if victimRoot and hum and hum.Health > 0 then
		local player = game.Players:GetPlayerFromCharacter(victimChar)
		
		-- 💰 NEW: Drop items if the victim is a player
		if player then
			CollectionManager.dropAllCarried(player)
			victimRoot:SetNetworkOwner(nil) 
		end

		-- Apply Physics
		local direction = (victimRoot.Position - attackerRoot.Position).Unit
		local launchVector = (direction + Vector3.new(0, 0.7, 0)).Unit 
		victimRoot:ApplyImpulse(launchVector * victimRoot.AssemblyMass * power)
		
		-- Ragdoll
		hum.PlatformStand = true
		
		task.delay(1.2, function()
			if hum then hum.PlatformStand = false end
			if player and victimRoot:IsDescendantOf(workspace) then
				victimRoot:SetNetworkOwner(player)
			end
		end)
	end
end

return CombatService