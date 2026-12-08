--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

-- StaticPass  -  detect constant-valued NumberSequence graphs at emit / AnimateLoop replay time.
-- Constant graphs nil out of pData.Graphs and their value stamps onto pData._static<Name>, so
-- per-frame Update sites read the static value and skip QueryPointsWithTime. Idempotent: stale
-- static fields are cleared before re-detecting, so a graph switched from static to dynamic
-- mid-cycle re-arms the per-frame sample path. ColorSequence is not handled (Graph.IsStatic is
-- NumberSequence-only).
local Graph = require(script.Parent.Graph)

local StaticPass = {}

local FIELDS = {
	Part = {
		{ "Speed",         "_staticSpeed",         0 },
		{ "Brightness",    "_staticBrightness",    1 },
		{ "Transparency",  "_staticTransparency",  0 },
		{ "SizeX",         "_staticSizeX",         1 },
		{ "SizeY",         "_staticSizeY",         1 },
		{ "SizeZ",         "_staticSizeZ",         1 },
		{ "RotSpeedX",     "_staticRotSpeedX",     0 },
		{ "RotSpeedY",     "_staticRotSpeedY",     0 },
		{ "RotSpeedZ",     "_staticRotSpeedZ",     0 },
		{ "PosOffsetX",    "_staticPosOffsetX",    0 },
		{ "PosOffsetY",    "_staticPosOffsetY",    0 },
		{ "PosOffsetZ",    "_staticPosOffsetZ",    0 },
		{ "AccelStrength", "_staticAccelStrength", 0 },
	},
	Attachment = {
		{ "Speed",         "_staticSpeed",         0 },
		{ "RotSpeedX",     "_staticRotSpeedX",     0 },
		{ "RotSpeedY",     "_staticRotSpeedY",     0 },
		{ "RotSpeedZ",     "_staticRotSpeedZ",     0 },
		{ "PosOffsetX",    "_staticPosOffsetX",    0 },
		{ "PosOffsetY",    "_staticPosOffsetY",    0 },
		{ "PosOffsetZ",    "_staticPosOffsetZ",    0 },
	},
	Model = {
		{ "Speed",         "_staticSpeed",         0 },
		{ "Scale",         "_staticScale",         1 },
		{ "RotSpeedX",     "_staticRotSpeedX",     0 },
		{ "RotSpeedY",     "_staticRotSpeedY",     0 },
		{ "RotSpeedZ",     "_staticRotSpeedZ",     0 },
		{ "PosOffsetX",    "_staticPosOffsetX",    0 },
		{ "PosOffsetY",    "_staticPosOffsetY",    0 },
		{ "PosOffsetZ",    "_staticPosOffsetZ",    0 },
	},
	ImageLabel = {
		{ "ImageTransparency",      "_staticImageTransparency",      0 },
		{ "BackgroundTransparency", "_staticBackgroundTransparency", 0 },
		{ "ImgSpeed",               "_staticImgSpeed",               0 },
		{ "ImgRotSpeed",            "_staticImgRotSpeed",            0 },
		{ "SizeScaleX",             "_staticSizeScaleX",             1 },
		{ "SizeScaleY",             "_staticSizeScaleY",             1 },
	},
}

function StaticPass.apply(pData)
	if not pData or not pData.Type then return end
	local list = FIELDS[pData.Type]
	if not list then return end
	local g = pData.Graphs
	if not g then return end
	for _, entry in ipairs(list) do
		local graphName, staticField, default = entry[1], entry[2], entry[3]
		local seq = g[graphName]
		if seq and Graph.IsStatic(seq) then
			pData[staticField] = Graph.GetStaticValue(seq, default)
			g[graphName] = nil
		else
			pData[staticField] = nil
		end
	end
end

function StaticPass.restoreFromFreshData(pData, freshData)
	if not pData or not freshData or not pData.Type then return end
	local list = FIELDS[pData.Type]
	if not list then return end
	local g = pData.Graphs
	if not g then return end
	for _, entry in ipairs(list) do
		local graphName = entry[1]
		if g[graphName] == nil and freshData[graphName] then
			g[graphName] = freshData[graphName]
		end
	end
end

return StaticPass
