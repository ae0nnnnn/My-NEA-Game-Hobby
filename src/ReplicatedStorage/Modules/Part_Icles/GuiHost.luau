--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

-- GuiHost  -  resolve correct container for plugin-internal singleton ScreenGuis
-- (ScreenHost, TexturePin). Plugin = CoreGui.
-- Client LocalScript = LocalPlayer.PlayerGui (CoreGui write-blocked outside plugin).
-- Server = nil (no GUI rendering; caller no-ops).

local CoreGui = game:GetService("CoreGui")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Selection = game:GetService("Selection")

local IS_PLUGIN = pcall(function() return Selection:Get() end)

local GuiHost = {}

function GuiHost.resolveContainer()
	if IS_PLUGIN then return CoreGui end
	if RunService:IsClient() then
		local lp = Players.LocalPlayer
		if lp then
			return lp:FindFirstChildOfClass("PlayerGui") or lp:WaitForChild("PlayerGui", 5)
		end
	end
	return nil
end

return GuiHost
