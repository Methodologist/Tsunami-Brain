local CombatService = {}

function CombatService.applyKnockback(attackerRoot, victimChar, power)
	local victimRoot = victimChar:FindFirstChild("HumanoidRootPart")
	local hum = victimChar:FindFirstChild("Humanoid")
	
	if victimRoot and hum and hum.Health > 0 then
		-- 1. Take Physics Control (Ensures the hit registers instantly)
		local player = game.Players:GetPlayerFromCharacter(victimChar)
		if player then
			victimRoot:SetNetworkOwner(nil) -- Server takes control
		end

		-- 2. Calculate Yeet Vector
		local direction = (victimRoot.Position - attackerRoot.Position).Unit
		local launchVector = (direction + Vector3.new(0, 0.7, 0)).Unit -- Slightly more lift (0.7)
		
		-- 3. Apply the Physics
		victimRoot:ApplyImpulse(launchVector * victimRoot.AssemblyMass * power)
		
		-- 4. Ragdoll/Trip
		hum.PlatformStand = true
		
		task.delay(1.2, function()
			if hum then hum.PlatformStand = false end
			-- Give control back to the player
			if player and victimRoot:IsDescendantOf(workspace) then
				victimRoot:SetNetworkOwner(player)
			end
		end)
	end
end

return CombatService