--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	PartConstants  -  lookup tables and helpers shared by Emit / Update / Transform.
	  DirectionVectors[NormalId] → (axis, multiplier) for CFrame component reads.
	  shapeFunctions[ParticleEmitterShape] → (offset, rotation, direction) per shape.
	  resolveLinkCFrame, composeRotation, applyPositionOffset  -  see per-function comments.
	  placeOnLink, playOrigin, getParentScaleFactor, applyContactAccel  -  likewise.
	  resolveDisplacement, TURNING_DISPLACEMENT, midRotation  -  the frames of the PosOffset graphs.
]]

local PartConstants = {}

function PartConstants.resolveLinkCFrame(link)
	if link:IsA("Bone") then return link.TransformedWorldCFrame end
	if link:IsA("Attachment") then return link.WorldCFrame end
	if link:IsA("Model") then return link:GetPivot() end
	return link.CFrame
end

function PartConstants.placeOnLink(link, place)
	local frame = PartConstants.resolveLinkCFrame(link)
	if place then
		return frame:PointToWorldSpace(place)
	end
	return frame.Position
end

function PartConstants.playOrigin(sourceCFrame, emitCtx)
	local origin = nil
	if emitCtx then
		if emitCtx.EventOriginResolver then
			origin = emitCtx.EventOriginResolver()
		end
		origin = origin or emitCtx.EventOriginCF
	end
	if not origin then
		return sourceCFrame, true
	end
	if emitCtx.UseFullOrigin then
		return origin, false
	end
	return CFrame.new(origin.Position) * sourceCFrame.Rotation, false
end

function PartConstants.getParentScaleFactor(parentScale, currentTime, GraphMod, gate)
	local factor = 1
	local ps = parentScale
	while ps do
		local include = true
		if gate == "motion" then include = ps.ScaleMotion ~= false
		elseif gate == "rotation" then include = ps.ScaleRotation == true end
		if include then
			local owner = ps.Owner
			local levelF = owner and owner._ownScale
			if not levelF then
				if owner and owner._staticScale then
					levelF = owner._staticScale
				elseif owner and owner.Graphs and owner.Graphs.Scale then
					local pI = math.clamp((currentTime - owner.StartTime) / owner.LifeTime, 0, 1)
					levelF = GraphMod.QueryPointsWithTime(pI, owner.Graphs.Scale, owner.Seeds.Scale)
				else
					levelF = 1
				end
			end
			factor = factor * math.max(0.001, levelF)
		end
		ps = ps.Parent
	end
	return factor
end

function PartConstants.composeRotation(order, rotXdeg, rotYdeg, rotZdeg)
	local rxCF = CFrame.Angles(math.rad(rotXdeg), 0, 0)
	local ryCF = CFrame.Angles(0, math.rad(rotYdeg), 0)
	local rzCF = CFrame.Angles(0, 0, math.rad(rotZdeg))
	if order == "LocalXYZ" then return rxCF * ryCF * rzCF end
	if order == "LocalXZY" then return rxCF * rzCF * ryCF end
	if order == "LocalYXZ" then return ryCF * rxCF * rzCF end
	if order == "LocalYZX" then return ryCF * rzCF * rxCF end
	if order == "LocalZXY" then return rzCF * rxCF * ryCF end
	if order == "LocalZYX" then return rzCF * ryCF * rxCF end
	return ryCF * rxCF * rzCF
end

PartConstants.DirectionVectors = {
	[Enum.NormalId.Top]    = {vector = "UpVector",    multiplier = 1},
	[Enum.NormalId.Bottom] = {vector = "UpVector",    multiplier = -1},
	[Enum.NormalId.Front]  = {vector = "LookVector",  multiplier = 1},
	[Enum.NormalId.Back]   = {vector = "LookVector",  multiplier = -1},
	[Enum.NormalId.Left]   = {vector = "RightVector", multiplier = -1},
	[Enum.NormalId.Right]  = {vector = "RightVector", multiplier = 1},
}

PartConstants.shapeFunctions = {
	[Enum.ParticleEmitterShape.Box] = function(p, emitter)
		local Px = (math.random() * 2 - 1) * p.Size.X / 2
		local Py = (math.random() * 2 - 1) * p.Size.Y / 2
		local Pz = (math.random() * 2 - 1) * p.Size.Z / 2
		local offset = Vector3.new(Px, Py, Pz)
		local dir = offset.Magnitude > 1e-4 and offset.Unit or Vector3.yAxis
		local sRot = offset.Magnitude > 1e-4 and CFrame.lookAt(Vector3.new(), -dir) or CFrame.new()
		return offset, sRot, dir
	end,
	[Enum.ParticleEmitterShape.Sphere] = function(p, emitter)
		local outerRadius = p.Size.X / 2
		local innerRadius = outerRadius * emitter.ShapePartial
		local randomRadius = (math.random() * (outerRadius^3 - innerRadius^3) + innerRadius^3)^(1/3)
		local theta = math.random() * 2 * math.pi
		local phi = math.acos((math.random() * 2) - 1)
		local direction = Vector3.new(
			math.sin(phi) * math.cos(theta),
			math.sin(phi) * math.sin(theta),
			math.cos(phi)
		)
		return direction * randomRadius, CFrame.lookAt(Vector3.new(), -direction), direction
	end,
	[Enum.ParticleEmitterShape.Cylinder] = function(p, emitter)
		local radius = p.Size.X / 2
		local height = p.Size.Y
		local h = math.clamp(emitter.ShapePartial, 0, 1)
		local randomRadius = math.sqrt(math.random() * (1 - h * h) + h * h)
		local angle = math.random() * 2 * math.pi
		local x = randomRadius * radius * math.cos(angle)
		local y = (math.random() * 2 - 1) * (height / 2)
		local z = randomRadius * radius * math.sin(angle)
		local localOffset = Vector3.new(x, y, z)
		local direction
		if math.abs(y) > (height / 2) - 0.01 then
			direction = Vector3.new(0, math.sign(y), 0)
		else
			local lateral = Vector3.new(x, 0, z)
			if lateral.Magnitude < 0.0001 then
				direction = Vector3.new(0, 1, 0)
			else
				direction = lateral.Unit
			end
		end
		return localOffset, CFrame.lookAt(Vector3.new(), -direction), direction
	end,
	[Enum.ParticleEmitterShape.Disc] = function(p, emitter)
		local radius = p.Size.X / 2
		local h = math.clamp(emitter.ShapePartial, 0, 1)
		local randomRadiusRatio = math.sqrt(math.random() * (1 - h * h) + h * h)
		local angle = math.random() * 2 * math.pi
		local x = randomRadiusRatio * radius * math.cos(angle)
		local z = randomRadiusRatio * radius * math.sin(angle)
		local localOffset = Vector3.new(x, 0, z)
		if localOffset.Magnitude < 0.0001 then
			return localOffset, CFrame.new(), Vector3.yAxis
		end
		local direction = localOffset.Unit
		return localOffset, CFrame.lookAt(Vector3.new(), -direction), direction
	end,
}

function PartConstants.applyPositionOffset(simCF, data, link, item, RangeMod, AxisLinksMod, emitCtx, simFrameCF, scaleFactor)
	local pxS, pyS, pzS
	if AxisLinksMod and data.AxisLinks then
		local s = AxisLinksMod.sampleRangeAxes(data, data.AxisLinks, {"PosX","PosY","PosZ"}, RangeMod, emitCtx)
		pxS, pyS, pzS = s.PosX, s.PosY, s.PosZ
	else
		pxS = RangeMod.RandomValueFromRange(data.PosX or NumberRange.new(0))
		pyS = RangeMod.RandomValueFromRange(data.PosY or NumberRange.new(0))
		pzS = RangeMod.RandomValueFromRange(data.PosZ or NumberRange.new(0))
	end
	local px, py, pz = pxS, pyS, pzS
	if scaleFactor and scaleFactor ~= 1 then
		px, py, pz = px * scaleFactor, py * scaleFactor, pz * scaleFactor
	end
	if px == 0 and py == 0 and pz == 0 then return simCF end
	local posMode = data.PosMode or "Local"

	if posMode == "Local" then
		return simCF * CFrame.new(px, py, pz)
	end

	local offset = Vector3.new(px, py, pz)
	local worldOffset
	if posMode == "Global" then
		worldOffset = offset
	else
		local rotCF
		if link then
			rotCF = PartConstants.resolveLinkCFrame(link)
		elseif item:IsA("Attachment") then
			rotCF = item.WorldCFrame
		elseif item:IsA("Model") then
			rotCF = item:GetPivot()
		else
			rotCF = item.CFrame
		end
		worldOffset = rotCF:VectorToWorldSpace(offset)
	end

	local applyOffset = simFrameCF and simFrameCF:VectorToObjectSpace(worldOffset) or worldOffset
	return CFrame.new(simCF.Position + applyOffset) * simCF.Rotation
end

function PartConstants.resolveDisplacement(rawOff, mode, spawnRot, emitterRot, mirrorX, mirrorY, mirrorZ)
	local frameOff
	if mode == "Global" then
		frameOff = rawOff
	elseif mode == "RigidLocal" then
		frameOff = emitterRot:VectorToWorldSpace(rawOff)
	else
		frameOff = spawnRot:VectorToWorldSpace(rawOff)
	end
	if mirrorX then
		return mirrorX * frameOff.X + mirrorY * frameOff.Y + mirrorZ * frameOff.Z
	end
	return frameOff
end

PartConstants.TURNING_DISPLACEMENT = "Rotating"

function PartConstants.midRotation(order, beforeX, beforeY, beforeZ, afterX, afterY, afterZ)
	return PartConstants.composeRotation(order, (beforeX + afterX) * 0.5, (beforeY + afterY) * 0.5, (beforeZ + afterZ) * 0.5)
end

local FREEFALL_THRESHOLD = 10

function PartConstants.applyContactAccel(accel, pData, dt)
	if not (pData._settleEngaged and pData._lastHitNormal) then return accel end
	local n = pData._lastHitNormal
	if n.Magnitude < 1e-4 then return accel end
	local aN_dot = accel:Dot(n)
	if aN_dot >= 0 then return accel end
	if math.abs(aN_dot) < FREEFALL_THRESHOLD then return accel end
	local aN = aN_dot * n
	local aT = accel - aN
	local mu = (pData.Events and pData.Events.OnHit and pData.Events.OnHit.Friction) or 0.2
	local vT = Vector3.zero
	if pData._accelVel then
		local av = pData._accelVel
		vT = av - av:Dot(n) * n
	end
	local vT_mag = vT.Magnitude
	local maxFrictionAccel = mu * math.abs(aN_dot)
	if vT_mag > 1e-4 then
		local frictionAccel = (-vT.Unit) * maxFrictionAccel
		if maxFrictionAccel * (dt or 1/60) > vT_mag then
			frictionAccel = -vT / (dt or 1/60)
		end
		return aT + frictionAccel
	end
	local aT_mag = aT.Magnitude
	if aT_mag <= maxFrictionAccel then return Vector3.zero end
	return aT - aT.Unit * maxFrictionAccel
end

return PartConstants
