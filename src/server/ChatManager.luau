local ChatManager = {}

function ChatManager.init()
	local TextChatService = game:GetService("TextChatService")
	local Players = game:GetService("Players")

	print("💬 ChatManager Initialized")

	TextChatService.OnIncomingMessage = function(message: TextChatMessage)
		local properties = Instance.new("TextChatMessageProperties")
		
		if message.TextSource then
			local player = Players:GetPlayerByUserId(message.TextSource.UserId)
			-- Uses the Attribute set in VIPManager
			if player and player:GetAttribute("IsVIP") then
				properties.PrefixText = "<font color='#FFD700'>[VIP]</font> " .. message.PrefixText
			end
		end
		
		return properties
	end
end

return ChatManager