-- ── 🎁 DYNAMIC REWARD POPUP BUILDER ──
local rewardWindow = nil
local rewardTimerActive = false

function HUDClient.renderRewardPopup(tierTime, tierAmount)
	-- 1. Create the UI if it doesn't exist
	if not rewardWindow or not rewardWindow.Parent then
		local sg = Instance.new("ScreenGui")
		sg.Name = "RewardPopupUI"
		sg.ResetOnSpawn = false
		sg.Enabled = false
		sg.Parent = playerGui
		rewardWindow = sg

		-- Main Background
		local frame = Instance.new("Frame", sg)
		frame.Name = "MainFrame"
		frame.Size = UDim2.new(0, 350, 0, 250)
		frame.Position = UDim2.new(0.5, -175, 0.5, -125)
		frame.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
		Instance.new("UICorner", frame)

		-- 🌈 Styling (Match Trade UI)
		local grad = Instance.new("UIGradient", frame)
		grad.Color = ColorSequence.new(Color3.fromRGB(50, 50, 50), Color3.fromRGB(20, 20, 20))
		grad.Rotation = 45

		local stroke = Instance.new("UIStroke", frame)
		stroke.Thickness = 3
		stroke.Color = Color3.fromRGB(180, 180, 180)

		-- Title
		local title = Instance.new("TextLabel", frame)
		title.Name = "Title"
		title.Text = "TIME REWARD"
		title.Size = UDim2.new(1, 0, 0, 50)
		title.BackgroundTransparency = 1
		title.TextColor3 = Color3.new(1, 1, 1)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 24

		-- Info Label (Shows Amount)
		local info = Instance.new("TextLabel", frame)
		info.Name = "Info"
		info.Text = "You will receive $" .. tierAmount
		info.Position = UDim2.new(0, 0, 0.25, 0)
		info.Size = UDim2.new(1, 0, 0, 40)
		info.BackgroundTransparency = 1
		info.TextColor3 = Color3.fromRGB(200, 200, 200)
		info.Font = Enum.Font.Gotham
		info.TextSize = 18

		-- The Claim Button
		local btn = Instance.new("TextButton", frame)
		btn.Name = "ClaimButton"
		btn.Size = UDim2.new(0.8, 0, 0.25, 0)
		btn.Position = UDim2.new(0.1, 0, 0.6, 0)
		btn.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
		btn.Text = "00:00"
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 22
		Instance.new("UICorner", btn)
		
		-- Button Stroke for feedback
		local btnStroke = Instance.new("UIStroke", btn)
		btnStroke.Thickness = 2
		btnStroke.Color = Color3.new(0,0,0)

		-- Close Button
		local close = Instance.new("TextButton", frame)
		close.Text = "CLOSE"
		close.Size = UDim2.new(0, 80, 0, 30)
		close.Position = UDim2.new(0.5, -40, 0.9, -15)
		close.BackgroundTransparency = 1
		close.TextColor3 = Color3.fromRGB(150, 50, 50)
		close.Font = Enum.Font.GothamBold
		close.Activated:Connect(function() sg.Enabled = false end)

		-- 📡 Wire Button to Server
		btn.Activated:Connect(function()
			if canClaimReward then
				btn.Text = "CLAIMING..."
				btn.BackgroundColor3 = Color3.fromRGB(100, 100, 50)
				remotes.ClaimTimeReward:FireServer()
			end
		end)
	end

	-- Update labels for the specific tier
	local frame = rewardWindow.MainFrame
	frame.Info.Text = "Reward: $" .. tierAmount .. "\n+ Random Item"
	rewardWindow.Enabled = true
end