--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	TypeDataReactor: Reactor type definition, a transformed Model or Part whose parts are pieces that
	Forces push (runtime in Modules/Part/Reactor/). Merged into TypeData.Types at the bottom of
	TypeData.luau. A Reactor has no RenderTemplate and emits nothing: a play moves unsaved stand-ins
	of its parts.

	giveTo(typeDef) hands a part-icle type the settings its emitted copy reacts by
	(Modules/Part/Reactor/HandOver); TypeData.luau calls it for the Part type at the merge.
]]

local Reactor = {}

Reactor.AFTER = { "Stay", "Fade", "Return" }
Reactor.BREAK = { "None", "Blocks", "Shards" }
Reactor.SHARD_PATTERNS = { "Even", "Around hit", "Cracks" }
Reactor.SCATTER_TURN = { "Upright", "Any way" }
Reactor.SCATTER_SHAPES = { "Box", "Circle", "Region shape" }

Reactor.PARTICLE_KEYS = {
	"Hold", "HoldSpread", "Group", "MaxPieces", "Break", "Pieces", "ShardPattern",
	"Gravity", "Bounciness", "Friction", "TumbleSpeed", "MaxAirTime", "After", "AfterDelay", "AfterTime",
}
Reactor.PARTICLE_PATTERNS = { "Even", "Around hit" }

Reactor.ReactorProperties = {
	Hold = { type = "number", default = 0, nonNegative = true },
	HoldSpread = { type = "number", default = 0.3, nonNegative = true },
	Break = { type = "string", default = "None" },
	Pieces = { type = "number", default = 50, nonNegative = true },
	ShardPattern = { type = "string", default = "Even" },
	Collapse = { type = "boolean", default = true },
	Group = { type = "string", default = "" },

	Gravity = { type = "NumberRange", default = NumberRange.new(196.2) },
	Bounciness = { type = "NumberRange", default = NumberRange.new(0.3, 0.5), nonNegative = true },
	Friction = { type = "NumberRange", default = NumberRange.new(0.5, 0.7), nonNegative = true },
	TumbleSpeed = { type = "NumberRange", default = NumberRange.new(90, 360) },
	MaxAirTime = { type = "number", default = 15, nonNegative = true },

	After = { type = "string", default = "Stay" },
	AfterDelay = { type = "number", default = 2, nonNegative = true },
	AfterTime = { type = "number", default = 1.5, nonNegative = true },

	ScatterCount = { type = "number", default = 40, nonNegative = true },
	ScatterSpacing = { type = "number", default = 1, nonNegative = true },
	ScatterTurn = { type = "string", default = "Upright" },
	ScatterSize = { type = "NumberRange", default = NumberRange.new(0.8, 1.2), nonNegative = true },
	ScatterSeed = { type = "number", default = 1 },
	ScatterShape = { type = "string", default = "Box" },
	ScatterHollow = { type = "number", default = 0, nonNegative = true },

	MaxPieces = { type = "number", default = 800, nonNegative = true },
}

Reactor.Types = {
	Reactor = {
		classCheck = function(item)
			return (item:IsA("Model") or item:IsA("BasePart")) and item:GetAttribute("IsReactor") == true
				and item:FindFirstChild("PartIcleProperties") ~= nil
		end,
		pDataType = "Reactor",
		uiSection = "Reactors",
		properties = Reactor.ReactorProperties,

		resize = {
			scaleNumbers = { "Hold", "ScatterSpacing" },
			scaleRanges = { "Gravity" },
		},
		retime = {
			multiplyRanges = { "TumbleSpeed" },
			squareRanges = { "Gravity" },
			divideNumbers = { "AfterDelay", "AfterTime", "MaxAirTime" },
		},
		clipboard = {
			{name = "Response", props = {"Hold", "HoldSpread", "Group", "MaxPieces"}},
			{name = "Break", props = {"Break", "Pieces", "ShardPattern", "Collapse"}},
			{name = "Motion", props = {"Gravity", "Bounciness", "Friction", "TumbleSpeed", "MaxAirTime"}},
			{name = "After", props = {"After", "AfterDelay", "AfterTime"}},
			{name = "Scatter", props = {"ScatterShape", "ScatterHollow", "ScatterCount", "ScatterSpacing", "ScatterTurn", "ScatterSize", "ScatterSeed"}},
		},
	},
}

function Reactor.giveTo(typeDef)
	local taken = {}
	local group = { name = "Reactor", props = { "Reacts" }, borrowed = true }
	typeDef.properties.Reacts = { type = "boolean", default = false, optional = true }
	for _, key in ipairs(Reactor.PARTICLE_KEYS) do
		local definition = table.clone(Reactor.ReactorProperties[key])
		definition.optional = true
		typeDef.properties[key] = definition
		taken[key] = true
		table.insert(group.props, key)
	end

	local own = Reactor.Types.Reactor
	for _, tool in ipairs({ "resize", "retime" }) do
		typeDef[tool] = typeDef[tool] or {}
		for listName, keys in pairs(own[tool]) do
			for _, key in ipairs(keys) do
				if taken[key] then
					typeDef[tool][listName] = typeDef[tool][listName] or {}
					table.insert(typeDef[tool][listName], key)
				end
			end
		end
	end

	typeDef.clipboard = typeDef.clipboard or {}
	table.insert(typeDef.clipboard, group)
end

return Reactor
