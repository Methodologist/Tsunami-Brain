--------------------------------------------------------------------------------
--  MusicClient  –  Background music with UI toggle & volume slider
--  Creates a small ScreenGui anchored to the bottom-right with:
--      • A mute / unmute button  (🔊 / 🔇)
--      • A horizontal volume slider (0 → 1)
--  Plays a shuffled playlist from GameConfig.MUSIC_IDS.
--  Persists mute state and volume to the local player's PlayerData
--  (via SetAttribute so it survives respawns but not rejoins).
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
--  MusicClient logic
--------------------------------------------------------------------------------

local Players      = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player    = Players.LocalPlayer
local playerGui -- assigned in createUI / init

-- Correcting the References:
-- 1. Get the HUDClient which is a SIBLING (parent of this script)
local HUDClient
task.spawn(function()
    HUDClient = require(script.Parent:WaitForChild("HUDClient"))
end)

local MusicClient = {}

-- State
local GameConfig -- Config / remotes injected via .init()
local remotes

-- Sound objects
local currentSound: Sound?
local nextSound: Sound?

-- State
local isMuted  = false
local volume   = 0.25   -- 0‑1
local playlist: { string } = {}
local trackIndex = 0

-- UI references
local muteBtn: TextButton
local sliderFill: Frame
local sliderKnob: Frame
local sliderBg: Frame

-- ═══════════════════════════════════════════════════════════════════════════════
--  Playlist helpers
-- ═══════════════════════════════════════════════════════════════════════════════

local function shufflePlaylist()
	playlist = {}
	if GameConfig.MUSIC_IDS then
		for _, id in GameConfig.MUSIC_IDS do
			table.insert(playlist, id)
		end
	end
	-- Fisher-Yates shuffle
	for i = #playlist, 2, -1 do
		local j = math.random(1, i)
		playlist[i], playlist[j] = playlist[j], playlist[i]
	end
	trackIndex = 0
end

local function nextTrackId(): string
	trackIndex += 1
	if trackIndex > #playlist then
		shufflePlaylist()
		trackIndex = 1
	end
	return playlist[trackIndex]
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Sound playback
-- ═══════════════════════════════════════════════════════════════════════════════

local FADE_TIME = 1.5 -- seconds for crossfade

local function makeSound(assetId: string): Sound
	local s   = Instance.new("Sound")
	s.SoundId = assetId
	s.Volume  = 0
	s.Looped  = false
	s.Parent  = SoundService
	return s
end

local function fadeIn(s: Sound)
	s.Volume = 0
	s:Play()
	TweenService:Create(s, TweenInfo.new(FADE_TIME), { Volume = isMuted and 0 or volume }):Play()
end

local function fadeOut(s: Sound)
	local tween = TweenService:Create(s, TweenInfo.new(FADE_TIME), { Volume = 0 })
	tween:Play()
	tween.Completed:Connect(function()
		s:Stop()
		s:Destroy()
	end)
end

local function playNextTrack()
	if #playlist == 0 then return end

	local id = nextTrackId()
	local newSound = makeSound(id)

	-- fade out old
	if currentSound then
		fadeOut(currentSound)
	end

	currentSound = newSound
	fadeIn(currentSound)

	-- When track ends naturally, start next
	currentSound.Ended:Connect(function()
		if currentSound == newSound then
			playNextTrack()
		end
	end)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Apply volume / mute instantly
-- ═══════════════════════════════════════════════════════════════════════════════

local function applyVolume()
	if currentSound then
		currentSound.Volume = isMuted and 0 or volume
	end
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  UI Construction
-- ═══════════════════════════════════════════════════════════════════════════════

local function createUI()
	-- ── FIX: Ensure we actually have the player before looking for PlayerGui ──
	local localPlayer = Players.LocalPlayer or Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	playerGui = localPlayer:WaitForChild("PlayerGui", 20)
	
	if not playerGui then
		warn("[MusicClient] PlayerGui not found after 20 seconds!")
		return
	end

	-- ScreenGui
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name                = "MusicUI"
	screenGui.ResetOnSpawn        = false
	screenGui.IgnoreGuiInset      = true
	screenGui.DisplayOrder        = 5
	screenGui.ZIndexBehavior      = Enum.ZIndexBehavior.Sibling
	screenGui.Parent              = playerGui

	-- Container frame (Top-Right)
	local container = Instance.new("Frame")
	container.Name             = "MusicPanel"
	container.Size             = UDim2.new(0, 200, 0, 44)
	container.AnchorPoint      = Vector2.new(1, 0) 
	-- 🚀 ABSOLUTE TOP: Changed the last number to 0!
	container.Position         = UDim2.new(1, -15, 0, 0)
	container.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	container.BackgroundTransparency = 0.3
	container.BorderSizePixel = 0
	container.Parent           = screenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent       = container

	-- ── Mute button ────────────────────────────────────────────────────────────
	muteBtn = Instance.new("TextButton")
	muteBtn.Name               = "MuteButton"
	muteBtn.Size               = UDim2.new(0, 36, 0, 36)
	muteBtn.Position           = UDim2.new(0, 4, 0.5, 0)
	muteBtn.AnchorPoint        = Vector2.new(0, 0.5)
	muteBtn.BackgroundColor3   = Color3.fromRGB(50, 50, 50)
	muteBtn.BackgroundTransparency = 0.5
	muteBtn.Text               = "🔊"
	muteBtn.TextSize           = 20
	muteBtn.TextColor3         = Color3.fromRGB(255, 255, 255)
	muteBtn.Font               = Enum.Font.GothamBold
	muteBtn.BorderSizePixel    = 0
	muteBtn.Parent             = container

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 6)
	btnCorner.Parent       = muteBtn

	-- ── Volume slider ──────────────────────────────────────────────────────────
	sliderBg = Instance.new("Frame")
	sliderBg.Name               = "SliderBg"
	sliderBg.Size               = UDim2.new(0, 140, 0, 10)
	sliderBg.Position           = UDim2.new(0, 48, 0.5, 0)
	sliderBg.AnchorPoint        = Vector2.new(0, 0.5)
	sliderBg.BackgroundColor3   = Color3.fromRGB(60, 60, 60)
	sliderBg.BorderSizePixel    = 0
	sliderBg.Parent             = container

	local sliderBgCorner = Instance.new("UICorner")
	sliderBgCorner.CornerRadius = UDim.new(0, 5)
	sliderBgCorner.Parent       = sliderBg

	sliderFill = Instance.new("Frame")
	sliderFill.Name               = "Fill"
	sliderFill.Size               = UDim2.new(volume, 0, 1, 0)
	sliderFill.BackgroundColor3   = Color3.fromRGB(0, 170, 255)
	sliderFill.BorderSizePixel    = 0
	sliderFill.Parent             = sliderBg

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 5)
	fillCorner.Parent       = sliderFill

	sliderKnob = Instance.new("Frame")
	sliderKnob.Name               = "Knob"
	sliderKnob.Size               = UDim2.new(0, 16, 0, 16)
	sliderKnob.Position           = UDim2.new(volume, 0, 0.5, 0)
	sliderKnob.AnchorPoint        = Vector2.new(0.5, 0.5)
	sliderKnob.BackgroundColor3   = Color3.fromRGB(255, 255, 255)
	sliderKnob.BorderSizePixel    = 0
	sliderKnob.ZIndex             = 2
	sliderKnob.Parent             = sliderBg

	local knobCorner = Instance.new("UICorner")
	knobCorner.CornerRadius = UDim.new(1, 0)
	knobCorner.Parent       = sliderKnob

	-- ── Interactions ───────────────────────────────────────────────────────────

	-- Mute toggle
	muteBtn.Activated:Connect(function()
		isMuted = not isMuted
		muteBtn.Text = isMuted and "🔇" or "🔊"
		applyVolume()
	end)

	-- Slider drag
	local UserInputService = game:GetService("UserInputService")
	local dragging = false

	local function updateSliderFromInput(inputPos: Vector3)
		local abs = sliderBg.AbsolutePosition
		local w   = sliderBg.AbsoluteSize.X
		local rel = math.clamp((inputPos.X - abs.X) / w, 0, 1)
		volume = rel
		sliderFill.Size     = UDim2.new(volume, 0, 1, 0)
		sliderKnob.Position = UDim2.new(volume, 0, 0.5, 0)
		applyVolume()
	end

	sliderBg.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			updateSliderFromInput(input.Position)
		end
	end)

	sliderKnob.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			updateSliderFromInput(input.Position)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

-- ═══════════════════════════════════════════════════════════════════════════════
--  Public API
-- ═══════════════════════════════════════════════════════════════════════════════

function MusicClient.init(config, remotesTable)
	GameConfig = config
	remotes    = remotesTable

	-- Apply default volume from config
	if GameConfig.MUSIC_DEFAULT_VOLUME then
		volume = math.clamp(GameConfig.MUSIC_DEFAULT_VOLUME, 0, 1)
	end

	-- Build playlist & shuffle
	shufflePlaylist()

	-- Build UI
	createUI()

	-- Start playing
	task.defer(playNextTrack)

	print("[MusicClient] Background music initialised (" .. #playlist .. " tracks)")
end

--- Skip to the next track manually.
function MusicClient.skip()
	playNextTrack()
end

--- Programmatic mute control.
function MusicClient.setMuted(muted: boolean)
	isMuted = muted
	if muteBtn then muteBtn.Text = isMuted and "🔇" or "🔊" end
	applyVolume()
end

--- Programmatic volume control (0‑1).
function MusicClient.setVolume(v: number)
	volume = math.clamp(v, 0, 1)
	if sliderFill then sliderFill.Size = UDim2.new(volume, 0, 1, 0) end
	if sliderKnob then sliderKnob.Position = UDim2.new(volume, 0, 0.5, 0) end
	applyVolume()
end

function MusicClient.isMuted(): boolean
	return isMuted
end

function MusicClient.getVolume(): number
	return volume
end

return MusicClient
