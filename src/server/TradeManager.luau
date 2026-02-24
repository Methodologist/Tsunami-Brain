--------------------------------------------------------------------------------
--  TradeManager
--  Handles live, two-player synced trading for Brainrots.
--  INCLUDES ROBLOX GLOBAL COMPLIANCE POLICY CHECKS
--------------------------------------------------------------------------------

local TradeManager = {}
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")

local GameConfig
local remotes
local CollectionManager

-- Active sessions: [Player.UserId] = SessionData
local activeTrades = {}

-- 🛡️ POLICY CHECK HELPER
local function canPlayerTrade(player)
	local success, result = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)

	if success and result then
		-- This is the specific check for "Paid Item Trading"
		return result.IsPaidItemTradingAllowed
	end
	return false -- Default to restricted if the check fails
end

function TradeManager.init(config, remotesTable, collectionMgr)
	GameConfig = config
	remotes = remotesTable
	CollectionManager = collectionMgr

	-- ── 1. HANDLE INCOMING INVITATION RESPONSES ──
	if remotes.RespondToGift then
		remotes.RespondToGift.OnServerEvent:Connect(function(receiver, senderId, accepted)
			local initiator = Players:GetPlayerByUserId(senderId)
			
			-- 🛑 SAFETY CHECK: If initiator left, tell the receiver and ABORT
			if not initiator then 
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(receiver, "The player who invited you has left the game.", Color3.fromRGB(255, 100, 100))
				end
				-- Force the UI to close on the client even if it was stuck
				remotes.UpdateTrade:FireClient(receiver, "Cancel") 
				return 
			end
			
			if accepted then
				-- 🛡️ NEW ROBLOX POLICY CHECK
				-- We must check BOTH players to ensure neither is in a restricted region
				if not canPlayerTrade(initiator) or not canPlayerTrade(receiver) then
					local restrictedPlayer = not canPlayerTrade(initiator) and initiator.Name or receiver.Name
					
					if remotes.NotifyPlayer then
						remotes.NotifyPlayer:FireClient(receiver, "Trading is restricted in " .. restrictedPlayer .. "'s region.", Color3.fromRGB(255, 100, 100))
						remotes.NotifyPlayer:FireClient(initiator, "Trade cancelled: Regional policy restriction.", Color3.fromRGB(255, 100, 100))
					end
					
					remotes.UpdateTrade:FireClient(receiver, "Cancel")
					return
				end

				-- Check if they are already in a trade (prevents double-trading bugs)
				if activeTrades[initiator.UserId] or activeTrades[receiver.UserId] then
					if remotes.NotifyPlayer then
						remotes.NotifyPlayer:FireClient(receiver, "One of you is already in a trade!")
					end
					return
				end

				-- Start a live session
				local session = {
					P1 = initiator,
					P2 = receiver,
					P1Offer = {}, 
					P2Offer = {}, 
					P1Ready = false,
					P2Ready = false
				}
				
				activeTrades[initiator.UserId] = session
				activeTrades[receiver.UserId] = session
				
				-- Tell both clients to open the Live Trade UI
				remotes.OpenGiftUI:FireClient(initiator, receiver.Name)
				remotes.OpenGiftUI:FireClient(receiver, initiator.Name)
			else
				-- Declined logic
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(initiator, receiver.Name .. " declined the trade.")
				end
			end
		end)
	end

	-- ── 2. HANDLE LIVE UI UPDATES ──
	if remotes.UpdateTrade then
		remotes.UpdateTrade.OnServerEvent:Connect(function(player, action, itemIndex)
			local session = activeTrades[player.UserId]
			if not session then return end

			local isP1 = (session.P1 == player)
			local myOffer = isP1 and session.P1Offer or session.P2Offer
			local otherPlayer = isP1 and session.P2 or session.P1

			if action == "AddItem" then
				local idx = tonumber(itemIndex)
				if not idx then return end
				
				local bp = CollectionManager.getBackpack(player)
				if not bp or not bp[idx] then return end
				
				-- Prevent adding the same item twice
				if table.find(myOffer, idx) then return end
				
				-- Max 4 items per trade
				if #myOffer >= 4 then return end

				table.insert(myOffer, idx)
				session.P1Ready = false
				session.P2Ready = false
				
				-- Convert indexes to actual item data for the clients to render
				local p1Data = TradeManager.getOfferData(session.P1, session.P1Offer)
				local p2Data = TradeManager.getOfferData(session.P2, session.P2Offer)
				
				-- 🚩 FIX: Player 2 gets p2Data first!
				remotes.UpdateTrade:FireClient(session.P1, "Refresh", p1Data, p2Data)
				remotes.UpdateTrade:FireClient(session.P2, "Refresh", p2Data, p1Data) 

			elseif action == "RemoveItem" then
				local idx = tonumber(itemIndex)
				local pos = table.find(myOffer, idx)
				if pos then
					table.remove(myOffer, pos)
					session.P1Ready = false
					session.P2Ready = false
					
					local p1Data = TradeManager.getOfferData(session.P1, session.P1Offer)
					local p2Data = TradeManager.getOfferData(session.P2, session.P2Offer)
					
					-- 🚩 FIX: Player 2 gets p2Data first!
					remotes.UpdateTrade:FireClient(session.P1, "Refresh", p1Data, p2Data)
					remotes.UpdateTrade:FireClient(session.P2, "Refresh", p2Data, p1Data)
				end

			elseif action == "Ready" then
				if isP1 then session.P1Ready = true else session.P2Ready = true end
				
				-- 🚩 FIX: Tell clients who is ready, flipping the order for P2
				remotes.UpdateTrade:FireClient(session.P1, "ReadyState", session.P1Ready, session.P2Ready)
				remotes.UpdateTrade:FireClient(session.P2, "ReadyState", session.P2Ready, session.P1Ready)

				-- If both ready, execute!
				if session.P1Ready and session.P2Ready then
					TradeManager.executeTrade(session)
				end
				
			elseif action == "Cancel" then
				activeTrades[session.P1.UserId] = nil
				activeTrades[session.P2.UserId] = nil
				remotes.UpdateTrade:FireClient(session.P1, "Cancel")
				remotes.UpdateTrade:FireClient(session.P2, "Cancel")
			end
		end)
	end
	
	-- ── 3. EMERGENCY CLEANUP ──
	Players.PlayerRemoving:Connect(function(player)
		-- 1. Clean up active live trade sessions
		local session = activeTrades[player.UserId]
		if session then
			local otherPlayer = (session.P1 == player) and session.P2 or session.P1
			activeTrades[session.P1.UserId] = nil
			activeTrades[session.P2.UserId] = nil
			if otherPlayer and remotes.UpdateTrade then
				remotes.UpdateTrade:FireClient(otherPlayer, "Cancel")
			end
		end

		-- 2. 🧹 THE INVITATION PURGE
		for _, receiver in pairs(Players:GetPlayers()) do
			local gui = receiver:FindFirstChild("PlayerGui")
			local requestUI = gui and gui:FindFirstChild("GiftRequest")
			
			if requestUI and requestUI:GetAttribute("SenderId") == player.UserId then
				requestUI.Enabled = false
				-- Clear the ID so a late click doesn't try to trigger anything
				requestUI:SetAttribute("SenderId", nil) 
				
				if remotes.NotifyPlayer then
					remotes.NotifyPlayer:FireClient(receiver, player.Name .. " left. Trade cancelled.", Color3.fromRGB(255, 100, 100))
				end
			end
		end
	end)
end

-- Helper to convert array of indexes into array of item tables for the UI
function TradeManager.getOfferData(player, offerIndexes)
	local bp = CollectionManager.getBackpack(player)
	local data = {}
	if not bp then return data end
	
	for _, idx in pairs(offerIndexes) do
		local item = bp[idx]
		if item then
			-- Ensure we capture ALL traits for the UI to display correctly
			table.insert(data, {
				Index = idx, 
				Item = {
					Name = item.Name,
					Rarity = item.Rarity,
					Level = item.Level or 1,
					Mutation = item.Mutation or "None",
					IsBig = item.IsBig or false,
					IsShiny = item.IsShiny or false
				}
			})
		end
	end
	return data
end

-- 🤝 THE ATOMIC SWAP
function TradeManager.executeTrade(session)
	local p1 = session.P1
	local p2 = session.P2
	
	local p1OfferData = TradeManager.getOfferData(p1, session.P1Offer)
	local p2OfferData = TradeManager.getOfferData(p2, session.P2Offer)
	
	-- 1. Verify capacity (Can they hold the new items?)
	local p1BP = CollectionManager.getBackpack(p1) or {}
	local p2BP = CollectionManager.getBackpack(p2) or {}
	local maxInv = GameConfig.MAX_INVENTORY or 50
	
	local p1FutureCount = #p1BP - #session.P1Offer + #session.P2Offer
	local p2FutureCount = #p2BP - #session.P2Offer + #session.P1Offer
	
	if p1FutureCount > maxInv or p2FutureCount > maxInv then
		remotes.UpdateTrade:FireClient(p1, "Cancel", "Backpack Full!")
		remotes.UpdateTrade:FireClient(p2, "Cancel", "Backpack Full!")
		activeTrades[p1.UserId] = nil
		activeTrades[p2.UserId] = nil
		return
	end
	
	-- Execute Swap (Now with BIG and SHINY support!)
	for _, data in pairs(p1OfferData) do
		CollectionManager.addToBackpack(p2, data.Item.Name, data.Item.Rarity, data.Item.Level, data.Item.Mutation, data.Item.IsBig, data.Item.IsShiny)
	end
	for _, data in pairs(p2OfferData) do
		CollectionManager.addToBackpack(p1, data.Item.Name, data.Item.Rarity, data.Item.Level, data.Item.Mutation, data.Item.IsBig, data.Item.IsShiny)
	end
	
	-- 3. Remove Originals (Must be done in reverse order so indexes don't shift!)
	table.sort(session.P1Offer, function(a, b) return a > b end)
	for _, idx in pairs(session.P1Offer) do CollectionManager.removeFromBackpack(p1, idx) end
	
	table.sort(session.P2Offer, function(a, b) return a > b end)
	for _, idx in pairs(session.P2Offer) do CollectionManager.removeFromBackpack(p2, idx) end
	
	-- 4. Clean up
	activeTrades[p1.UserId] = nil
	activeTrades[p2.UserId] = nil
	remotes.UpdateTrade:FireClient(p1, "Success")
	remotes.UpdateTrade:FireClient(p2, "Success")
end

return TradeManager