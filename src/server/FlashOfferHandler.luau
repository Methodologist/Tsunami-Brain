-- FlashOfferHandler (Inside ServerScriptService)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Listens for the client generating a Flash Offer
ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SetFlashOfferData").OnServerEvent:Connect(function(player, itemName, rarity, level, isShiny, isBig, mutationName)
	-- Save the God Roll attributes!
	player:SetAttribute("PendingYoinkName", itemName)
	player:SetAttribute("PendingYoinkRarity", rarity)
	player:SetAttribute("PendingYoinkLevel", level)
	player:SetAttribute("PendingYoinkIsShiny", isShiny)
	player:SetAttribute("PendingYoinkIsBig", isBig)
	player:SetAttribute("PendingYoinkMutation", mutationName) -- 🎯 Added Mutation
	
	print("🛒 [Server] Flash Offer Locked In! " .. mutationName .. " " .. itemName)
end)