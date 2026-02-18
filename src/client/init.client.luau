--------------------------------------------------------------------------------
--  Hallway Tsunami  –  Client Init
--  Bootstraps every client-side module and wires RemoteEvent listeners.
--------------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ── Shared config ──────────────────────────────────────────────────────────────
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

-- ── Client modules ─────────────────────────────────────────────────────────────
local VIPClient   = require(script:WaitForChild("VIPClient"))
local HUDClient   = require(script:WaitForChild("HUDClient"))
local MusicClient = require(script:WaitForChild("MusicClient")) -- ADDED

-- ── Wait for remotes folder ────────────────────────────────────────────────────
local remoteFolder = ReplicatedStorage:WaitForChild("Remotes", 30)
if not remoteFolder then
	warn("[HallwayTsunami Client] ReplicatedStorage.Remotes folder not found!")
end

local remotes = {}
if remoteFolder then
	for key, remoteName in GameConfig.REMOTES do
		local r = remoteFolder:WaitForChild(remoteName, 10)
		if r then
			remotes[key] = r
		else
			warn("[HallwayTsunami Client] Remote '" .. remoteName .. "' not found in Remotes folder")
		end
	end
end

-- ── Init modules ───────────────────────────────────────────────────────────────
VIPClient.init()
HUDClient.init(GameConfig, remotes)
MusicClient.init(GameConfig, remotes) -- ADDED

-- ── Remote Listeners ───────────────────────────────────────────────────────────

-- Notifications
if remotes.NotifyPlayer then
    remotes.NotifyPlayer.OnClientEvent:Connect(function(msg)
        HUDClient.showNotification(msg)
    end)
end

-- Global rarity alert
if remotes.GlobalAlert then
	remotes.GlobalAlert.OnClientEvent:Connect(function(playerName: string, brainrotName: string, rarity: string)
		HUDClient.showGlobalAlert(playerName, brainrotName, rarity)
	end)
end

-- Backpack sync
if remotes.UpdateBackpack then
	remotes.UpdateBackpack.OnClientEvent:Connect(function(backpack)
		HUDClient.updateBackpack(backpack)
	end)
end

-- Carried sync
if remotes.UpdateCarried then
	remotes.UpdateCarried.OnClientEvent:Connect(function(carried, maxCarry)
		HUDClient.updateCarried(carried, maxCarry)
	end)
end

print("[HallwayTsunami] Client loaded – VIP / HUD / Alerts / Music ready.")