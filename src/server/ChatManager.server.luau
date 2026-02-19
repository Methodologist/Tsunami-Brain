local TextChatService = game:GetService("TextChatService")
local Players = game:GetService("Players")

TextChatService.OnIncomingMessage = function(message: TextChatMessage)
	local properties = Instance.new("TextChatMessageProperties")
	
	if message.TextSource then
		local player = Players:GetPlayerByUserId(message.TextSource.UserId)
		-- We use the attribute we set in your VIPManager!
		if player and player:GetAttribute("IsVIP") then
			properties.PrefixText = "<font color='#FFD700'>[VIP]</font> " .. message.PrefixText
		end
	end
	
	return properties
end