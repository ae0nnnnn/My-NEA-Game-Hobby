--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	ZOffset Mixin  -  per-frame position shift along the particle-to-camera line for Part / Model /
	Attachment. Positive = closer to camera. Runs after Orientation. Moves the visual and never turns
	it: the rotation it writes is the one the visual has (ApplyOrientation wrote it this frame,
	Orientation.luau, or the update's own).
]]

return function(Particle)

local EPS = 1e-3

function Particle:ApplyZOffset(pData, camPos)
	local zo = pData.ZOffset
	if not zo or zo == 0 then return end
	if not camPos then return end
	if not pData.VisualPart or not pData.VisualPart.Parent then return end
	local t = pData.Type
	if t ~= "Part" and t ~= "Model" and t ~= "Attachment" then return end

	local isModel = t == "Model"
	local isAttachment = t == "Attachment"
	local liveCF = isModel and pData.VisualPart:GetPivot() or pData.VisualPart.CFrame
	local baseCF = pData._postUpdateCF or liveCF

	local parentPart
	if isAttachment then
		parentPart = pData.VisualPart.Parent
		if parentPart and parentPart:IsA("BasePart") then
			baseCF = parentPart.CFrame * baseCF
			liveCF = parentPart.CFrame * liveCF
		else
			parentPart = nil
		end
	end

	local pos = baseCF.Position
	local toCam = camPos - pos
	local mag = toCam.Magnitude
	if mag < EPS then return end
	local newPos = pos + (toCam / mag) * zo
	local newCF = CFrame.new(newPos) * liveCF.Rotation

	if parentPart then
		newCF = parentPart.CFrame:ToObjectSpace(newCF)
	end

	if isModel then
		pData.VisualPart:PivotTo(newCF)
	else
		pData.VisualPart.CFrame = newCF
	end
end

end
