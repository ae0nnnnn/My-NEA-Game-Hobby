--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	LinkTrack mixin: per-frame link transform reapply for Part / Model / Attachment.
	Runs every engine frame after Update, even when Update did not advance a keyframe, so linked
	particles track their link every frame. `pData._localWorldCF` is the link-relative composed CFrame
	stashed by UpdatePart/Model/Attachment; an Attachment composes in its parent's local space.
]]

local LinkCF = require(script.Parent.LinkCF)

return function(Particle)

function Particle:ReapplyLink(pData)
	local link = pData.Link
	if not link then return end
	if not LinkCF.isValid(pData, link) then
		LinkCF.freeze(pData)
		return
	end
	local lcf = pData._localWorldCF
	if not lcf then return end
	if not pData.VisualPart or not pData.VisualPart.Parent then return end
	local t = pData.Type
	if t ~= "Part" and t ~= "Model" and t ~= "Attachment" then return end

	if t == "Attachment" then
		local visualParent = pData.VisualPart.Parent
		if not visualParent then return end
		local linkLocalCF = LinkCF.toParentSpace(LinkCF.worldFrame(pData, link), visualParent)
		pData.VisualPart.CFrame = LinkCF.applyPositionRule(pData.LinkMode, linkLocalCF) * lcf
		return
	end

	local newCF = LinkCF.reapplyFrame(pData.LinkMode, LinkCF.worldFrame(pData, link), lcf)

	if t == "Model" then
		pData.VisualPart:PivotTo(newCF)
	else
		pData.VisualPart.CFrame = newCF
	end
end

end
