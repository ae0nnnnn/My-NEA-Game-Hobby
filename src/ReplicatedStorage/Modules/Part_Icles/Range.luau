--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

-- Range  -  pick a random value from a NumberRange.
local Range = {}

function Range.RandomValueFromRange(range: NumberRange)
	if range.Min == range.Max then return range.Min end
	return range.Min + ((range.Max - range.Min) * math.random())
end

return Range
