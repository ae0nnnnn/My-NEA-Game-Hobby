-- SlashStorm skill entry point (skill-master restructure, astral-zigzag-dodge
-- plan A0). Folder triple: init.meta.json + init.lua + Ultils.lua -- internals
-- (constants, OnHit, SpawnHitbox, ActiveStates) live in Ultils; this file is
-- the public API: start / stop.
local SlashStorm = {}
local Ut = require(script.Ultils)

local Players = game:GetService("Players")
local SS = game:GetService("ServerStorage")

local SSModules = SS.Modules
local Helpful = require(SSModules.Other.Helpful)
local IntentService = require(SSModules.Combat.IntentService)
local CooldownManager = require(SSModules.Combat.CooldownManager)

-- Shared references into Ultils (same tables/functions, not copies).
local SKILL_NAME = Ut.SKILL_NAME
local DURATION_CAP = Ut.DURATION_CAP
local WINDUP_FALLBACK = Ut.WINDUP_FALLBACK
local SlashStormAnim = Ut.SlashStormAnim
local ActiveStates = Ut.ActiveStates

function SlashStorm.start(char, npc)
	if not char or not char:FindFirstChildOfClass("Humanoid") then
		return
	end

	local plr = Players:GetPlayerFromCharacter(char)
	local identifier = plr or npc
	if not identifier then
		return
	end

	if not CooldownManager.CanUse(identifier, SKILL_NAME) then
		return
	end

	-- 11th arg (casting): a held Casting window blocks re-entry. SlashStorm
	-- sets Casting=true AFTER these gates, so this never self-blocks.
	if Helpful.CheckForAttributes(char, true, true, true, true, true, true, true, nil, true, true) then
		return
	end

	if Helpful.ManageCosts(char, SKILL_NAME) then
		return
	end

	local HRP = char:FindFirstChild("HumanoidRootPart")
	if not HRP then
		return
	end

	CooldownManager.Set(identifier, SKILL_NAME)

	local hum = char.Humanoid
	local state = {
		active = true,
		cleaned = false,
		hitbox = nil,
		animTrack = nil,
		targetCooldowns = {},
	}

	ActiveStates[identifier] = state

	IntentService.SetIntent(char, npc, SKILL_NAME)
	char:SetAttribute("Attacking", true)
	-- Held-skill window: uninterruptable (damage still lands) + regen/MF
	-- frozen until cleanup. Set after the ManageCosts gate above so rejected
	-- casts never grant a free window.
	char:SetAttribute("Casting", true)
	char:SetAttribute("HyprArmour", true)

	local function cleanup()
		if state.cleaned then
			return
		end
		state.cleaned = true
		state.active = false

		if state.hitbox then
			pcall(function()
				state.hitbox:Stop()
			end)
			state.hitbox = nil
		end

		if state.animTrack then
			pcall(function()
				state.animTrack:Stop()
			end)
			state.animTrack = nil
		end

		if char.Parent then
			IntentService.SetIntent(char, npc, "None")
			char:SetAttribute("Attacking", false)
			char:SetAttribute("Casting", false)
			char:SetAttribute("HyprArmour", false)
		end

		ActiveStates[identifier] = nil
	end

	state.cleanup = cleanup

	local function play()
		if SlashStormAnim and char.Parent then
			local track = hum.Animator:LoadAnimation(SlashStormAnim)
			state.animTrack = track

			local hitStartConn = track:GetMarkerReachedSignal("HitboxStart"):Connect(function()
				Ut.SpawnHitbox(char, npc, state)
			end)
			local hitEndConn = track:GetMarkerReachedSignal("HitboxEnd"):Connect(cleanup)

			track.Stopped:Connect(function()
				hitStartConn:Disconnect()
				hitEndConn:Disconnect()
				cleanup()
			end)

			track:Play()
		else
			task.delay(WINDUP_FALLBACK, function()
				if state.active then
					Ut.SpawnHitbox(char, npc, state)
				end
			end)
		end

		task.delay(DURATION_CAP, function()
			cleanup()
		end)
	end

	play()

	return function()
		cleanup()
	end
end

function SlashStorm.stop(char, npc)
	if not char then
		return
	end

	local plr = Players:GetPlayerFromCharacter(char)
	local identifier = plr or npc
	local state = ActiveStates[identifier]

	if state and state.cleanup then
		state.cleanup()
	end
end

return SlashStorm
