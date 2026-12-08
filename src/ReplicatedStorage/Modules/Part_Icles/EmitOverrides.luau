--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EmitOverrides: Particle:GetEmitData is GetData plus the play's overrides (emitCtx.Overrides from
	EmitAt options). LinkMode and EmitParent replace the authored values on the fresh data table, so
	nothing is written to the source. Emit paths that read Link / LinkMode / EmitParent call this; types
	without link semantics keep GetData. EnableEmit applies Count / Delay / Duration itself.
	A leaf its parent emits has its Emit Into resolved to the parent's copy (NestedEmit.copyOf);
	data.EmitIntoCopy marks it, so a play that dies with its parent's copy dies too (NestedEmit.parentAliveFor).
]]

local NestedEmit = require(script.Parent.NestedEmit)

return function(Particle)

function Particle:GetEmitData(item, emitCtx)
	local data = self:GetData(item)
	if not data or not emitCtx then return data end
	local overrides = emitCtx.Overrides
	if overrides then
		if overrides.LinkMode ~= nil then data.LinkMode = overrides.LinkMode end
		if overrides.EmitParent ~= nil then data.EmitParent = overrides.EmitParent end
	end
	local copy = NestedEmit.copyOf(data.EmitParent, emitCtx)
	if copy then
		data.EmitParent = copy
		data.EmitIntoCopy = true
	end
	return data
end

end
