--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Ribbon  -  the cutter of a jagged blade (Reactor/Blade.ribbon): a thin box swept through the
	ribbon's frames (GeometryService:SweepPartAsync joins every two of them up), which is the blade's
	own box bent along a zig-zag. It is made ONCE for a Force and a way of the blade and kept out of
	the world; Reactor/Carve sets a copy of it where the blade stands for each thing it cuts. So
	everything one Force cuts is cut along the very same surface, and a jagged cut costs one engine
	call more than a clean one, whatever it cuts.

	A sweep costs about a millisecond a joint while the box is short, and six times that for a box
	500 studs long. So the box is swept short and the ribbon stretched along its straight way
	afterwards (a MeshPart's Size scales its shape, and the ribbon stands square to the space it was
	made in).

	Ribbon.cutter(ribbon) -> the cutter (a MeshPart, never parented), or nil when the engine
	    refuses. Yields the first time a Force's ribbon is asked for. The cutter is made in
	    the blade's own space: at blade.frame * cutter.CFrame it lies where the blade stands.
]]

local GeometryService = game:GetService("GeometryService")
local RunService = game:GetService("RunService")

local Ribbon = {}

local made = setmetatable({}, { __mode = "k" })

local function sweep(ribbon)
	local tool = Instance.new("Part")
	tool.Anchored = true
	tool.Size = ribbon.tool
	local ok, swept = pcall(function()
		return GeometryService:SweepPartAsync(tool, ribbon.frames)
	end)
	tool:Destroy()
	if not ok or typeof(swept) ~= "Instance" then
		return nil
	end
	local size = swept.Size
	local stretched = { X = size.X, Y = size.Y, Z = size.Z }
	stretched[ribbon.straight] = ribbon.length
	swept.Size = Vector3.new(stretched.X, stretched.Y, stretched.Z)
	return swept
end

function Ribbon.cutter(ribbon)
	local ofForce = made[ribbon.key]
	if not ofForce then
		ofForce = {}
		made[ribbon.key] = ofForce
	end
	local entry = ofForce[ribbon.lengthwise]
	if not entry then
		entry = { making = true }
		ofForce[ribbon.lengthwise] = entry
		entry.cutter = sweep(ribbon)
		entry.making = false
	end
	while entry.making do
		RunService.Heartbeat:Wait()
	end
	return entry.cutter
end

return Ribbon
