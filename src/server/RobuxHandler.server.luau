local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ── 🆔 CONFIGURATION ──
local PRODUCT_MAP = {
	[3541076890] = {Type = "Speed", Amount = 1},  
	[3541077011] = {Type = "Speed", Amount = 5},  
	[3541077007] = {Type = "Speed", Amount = 10}, 
	[3541102018] = {Type = "Carry", Amount = 1},

	[3541085654] = {Type = "Yoink"}, 
    [3541106974] = {Type = "Yoink"},
    [3541107147] = {Type = "Yoink"},
    [3541107288] = {Type = "Yoink"},
    [3541107934] = {Type = "Yoink"},
    [3541108146] = {Type = "Yoink"},
    [3541108629] = {Type = "Yoink"},
    [3541108839] = {Type = "Yoink"},
    [3541108971] = {Type = "Yoink"},
    [3541109071] = {Type = "Yoink"},
}

-- ── 🛒 THE CASHIER (Corrected Structure) ──
MarketplaceService.ProcessReceipt = function(receiptInfo)
	local player = game.Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end
	
	local data = PRODUCT_MAP[receiptInfo.ProductId]
	if not data then return Enum.ProductPurchaseDecision.NotProcessedYet end

	-- 🏃 CASE 1: SPEED
	if data.Type == "Speed" then
		local BaseManager = require(game.ServerScriptService.Server.BaseManager)
		local ShopManager = require(game.ServerScriptService.Server.ShopManager)
		
		local pd = BaseManager.getData(player)
		if pd and pd.Upgrades then
			pd.Upgrades.SpeedLevel = (pd.Upgrades.SpeedLevel or 0) + data.Amount
			ShopManager.applySpeed(player)
			
			print("💾 [RobuxHandler] Permanent Speed granted to " .. player.Name)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

	-- 🌀 CASE 2: YOINK (Now using Dynamic Data)
	elseif data.Type == "Yoink" then
		local itemName   = player:GetAttribute("PendingYoinkName")
		local itemRarity = player:GetAttribute("PendingYoinkRarity") or "Common"
		local itemLevel  = player:GetAttribute("PendingYoinkLevel") or 1
		local CollectionManager = require(game.ServerScriptService.Server.CollectionManager)
		
		if itemName and CollectionManager then
			-- Gives the player the EXACT item they clicked on
			CollectionManager.addToBackpack(player, itemName, itemRarity, itemLevel)
			
			print("🌀 [RobuxHandler] " .. player.Name .. " yoinked a " .. itemRarity .. " " .. itemName)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

	-- 🎒 CASE 3: CARRY CAPACITY
	elseif data.Type == "Carry" then
		local BaseManager = require(game.ServerScriptService.Server.BaseManager)
		local CollectionManager = require(game.ServerScriptService.Server.CollectionManager)
		
		local pd = BaseManager.getData(player)
		if pd and pd.OtherData then
			pd.OtherData.Carry = (pd.OtherData.Carry or 1) + data.Amount
			CollectionManager.sendCarriedUpdate(player)
			
			print("💾 [RobuxHandler] Carry upgraded for " .. player.Name)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end -- This single 'end' now correctly closes the entire if/elseif logic

	return Enum.ProductPurchaseDecision.NotProcessedYet
end