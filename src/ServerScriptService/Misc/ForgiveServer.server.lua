-- ForgiveServer.server.lua
-- Sorry-all family: "mb all" / "my bad all" / "soz all" / "sorry all"
-- clears everyone the speaker currently has tagged (CombatTagService
-- only releases victims whose window the speaker still owns).
-- Single-target ("mb <name>") waits on the FirstName system.

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local SS = game:GetService("ServerStorage")

local CombatTagService = require(SS.Modules.Combat.CombatTagService)

local PHRASES = {
	["mb all"] = true,
	["my bad all"] = true,
	["soz all"] = true,
	["sorry all"] = true,
}

-- Per-player debounce: the announce is server-wide, so the trigger must
-- cost the spammer, not the server. Silent on cooldown (any reply is
-- itself server-wide spam). Keyed by Player, cleared on leave below.
local LastForgive: { [Player]: number } = {}
local FORGIVE_COOLDOWN = 30

local function GetGeneralChannel(): TextChannel?
	local ok, channel = pcall(function()
		return TextChatService:FindFirstChild("RBXGeneral", true)
	end)
	if ok and channel and channel:IsA("TextChannel") then
		return channel
	end
	return nil
end

local function Announce(text: string)
	local channel = GetGeneralChannel()
	if channel then
		pcall(function()
			channel:DisplaySystemMessage(text)
		end)
	else
		print("[Forgive] " .. text)
	end
end

local function HandleSpeaker(player: Player, rawText: string)
	if typeof(rawText) ~= "string" then
		return
	end
	local msg = string.lower(string.gsub(rawText, "^%s*(.-)%s*$", "%1"))
	if not PHRASES[msg] then
		return
	end
	local now = os.clock()
	if LastForgive[player] and now - LastForgive[player] < FORGIVE_COOLDOWN then
		return
	end
	LastForgive[player] = now
	local cleared = CombatTagService.ForgiveAll(player)
	if cleared > 0 then
		Announce(string.format(
			"%s apologised to everyone (%d player(s) released from combat).",
			player.DisplayName, cleared
		))
	else
		Announce(string.format(
			"%s apologised, but nobody was holding their tag.",
			player.DisplayName
		))
	end
end

-- Primary path: TextChatService (default chat). Fires server-side for
-- every message with its TextSource, so plain phrases (no slash) work.
TextChatService.MessageReceived:Connect(function(message: TextChatMessage)
	local source = message.TextSource
	if not source then
		return
	end
	local player = Players:GetPlayerByUserId(source.UserId)
	if player then
		HandleSpeaker(player, message.Text)
	end
end)

-- Fallback path: legacy ClassicChat, if ever re-enabled.
local function HookChatted(player: Player)
	player.Chatted:Connect(function(message: string)
		HandleSpeaker(player, message)
	end)
end
for _, player in ipairs(Players:GetPlayers()) do
	HookChatted(player)
end
Players.PlayerAdded:Connect(HookChatted)
Players.PlayerRemoving:Connect(function(player: Player)
	LastForgive[player] = nil
end)
