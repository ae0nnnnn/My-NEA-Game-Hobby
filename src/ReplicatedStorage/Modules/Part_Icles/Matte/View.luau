--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte/View  -  where a shape's layer stands for a camera. Maths only.
	A layer is a picture (a ViewportFrame) on a quad where its shape is, so the engine hides it
	behind nearer things; inside, the field (the texture) fills the view from behind the shape,
	laid from square planes (Matte/Field) side by side when one would outgrow a part.
	  View.along(cameraFrame, position) -> studs along the view (negative behind)
	  View.farthest(fieldOfView, aspect), View.depth(wanted, fieldOfView, aspect) -> distances
	  View.quad(cameraFrame, fieldOfView, aspect, depth) -> CFrame, Vector3 (Back face to the camera)
	  View.behind(reach) -> how far behind the farthest shape the field stands
	  View.fit(fieldOfView, aspect, distance, scale, spans) -> index, side, columns, rows
	  View.tile(distance, side, column, columns, row, rows) -> CFrame in the camera's frame
	  View.sheet(out, cameraFrame, fieldOfView, aspect, screenHigh, shapeFrame, shapeSize, share) -> out?
	      One shape's sheet: in the face of its box that looks largest from the eye, so nothing
	      it stands on cuts the picture; the quad is the box's shadow on that plane, cut to the
	      view. The layer's camera stands at the eye with a skewed frame (axes at most length 1:
	      the engine refuses larger) so the picture lines up from any angle. nil when out of view.
	      out: face, quadFrame, quadSize, eyeFrame, eyeFov, canvasX, canvasY
	  View.MODES: Tilted (a sheet per shape) or one sheet for all: Semi Tilt (View.sheet for the
	      box around them, from groupStart / groupAdd / groupBox, or groupWorld / groupAlong for
	      an emit's pieces), Middle, Front or On Top (facing the camera at sharedDepth)
	  View.sharedDepth(mode, nearest, middle), View.facing(out, cameraFrame, fieldOfView, aspect,
	      screenHigh, depth, share) -> out
	  View.glow(brightness, edge) -> layerBrightness, pictureTint, edgeTint: one brightness per
	      layer, the dimmer of picture and edge tinted down to match
]]

local View = {}

View.MODES = { Tilted = "Tilted", SemiTilt = "Semi Tilt", Middle = "Middle", Front = "Front", OnTop = "On Top" }

View.NEAREST = 0.5
local ON_TOP = 1
local MAX_PART = 2048
View.THICKNESS = 0.05
local FIELD_SHARE = 0.5
local SCENE_REACH = 300
local SPAN_STEP = 4
local SCENE_SLACK = 0.9
local FIELD_BEYOND = 40
local MOST_ACROSS = 5
local SMALLEST_SCALE = 1e-4
local FLATTEST = 0.002
local KEEPS = 1.2
local NARROWEST_VIEW = 1
local WIDEST_VIEW = 120
local SHEET_MARGIN = 1.02
local MOST_PIXELS = 2048
local SHORTEST_LINE = 0.05
local UPRIGHT = 0.9

local LEAST_SIDE = 32
local STEPS_A_DOUBLING = 2
local ROOMY = 2.2
local SHRINK_AFTER = 45
local PIXEL_BUDGET = 3
local LEAST_SHARE = 0.125
local MANY_LAYERS = 48
local FEWEST_SHARE = 1 / 32

local function stepOf(pixels)
	local steps = math.ceil(math.log(math.max(pixels, LEAST_SIDE) / LEAST_SIDE, 2) * STEPS_A_DOUBLING - 1e-9)
	return math.min(math.floor(LEAST_SIDE * 2 ^ (steps / STEPS_A_DOUBLING) + 0.5), MOST_PIXELS)
end

local function picture(out, wantedX, wantedY, most)
	local stepX = stepOf(wantedX)
	local stepY = stepOf(wantedY)
	local keptX = out.keptX
	local keptY = out.keptY
	if not keptX or keptX < stepX or keptY < stepY then
		keptX = math.max(keptX or 0, stepX)
		keptY = math.max(keptY or 0, stepY)
		out.roomy = 0
	elseif keptX * keptY > ROOMY * stepX * stepY then
		out.roomy = (out.roomy or 0) + 1
		if out.roomy > SHRINK_AFTER then
			keptX = stepX
			keptY = stepY
			out.roomy = 0
		end
	else
		out.roomy = 0
	end
	out.keptX = keptX
	out.keptY = keptY
	if keptX * keptY <= most then
		return keptX, keptY
	end
	local fit = math.sqrt(most / (keptX * keptY))
	return math.max(math.floor(keptX * fit), 1), math.max(math.floor(keptY * fit), 1)
end

function View.shareOf(count)
	if count <= PIXEL_BUDGET then
		return 1
	end
	if count > MANY_LAYERS then
		local crowded = math.ceil(math.log(count / MANY_LAYERS, 2) * STEPS_A_DOUBLING - 1e-9)
		return math.max(LEAST_SHARE * 2 ^ (-crowded / STEPS_A_DOUBLING), FEWEST_SHARE)
	end
	local steps = math.ceil(math.log(count / PIXEL_BUDGET, 2) * STEPS_A_DOUBLING - 1e-9)
	return math.max(2 ^ (-steps / STEPS_A_DOUBLING), LEAST_SHARE)
end

local function heightAt(fieldOfView, distance)
	return 2 * distance * math.tan(math.rad(fieldOfView / 2))
end

local function across(extent, side)
	if side >= extent - 1e-6 then
		return 1
	end
	return 1 + 2 * math.ceil((extent - side) / (2 * side) - 1e-6)
end

local function whole(spans)
	for index, span in ipairs(spans) do
		if span >= 1 then
			return index
		end
	end
	return #spans
end

function View.along(cameraFrame, position)
	return (position - cameraFrame.Position):Dot(cameraFrame.LookVector)
end

function View.farthest(fieldOfView, aspect)
	return MAX_PART / (heightAt(fieldOfView, 1) * math.max(aspect, 1))
end

function View.depth(wanted, fieldOfView, aspect)
	return math.clamp(wanted, View.NEAREST, View.farthest(fieldOfView, aspect))
end

function View.quad(cameraFrame, fieldOfView, aspect, depth)
	local height = heightAt(fieldOfView, depth)
	return cameraFrame * CFrame.new(0, 0, -depth), Vector3.new(height * aspect, height, View.THICKNESS)
end

function View.shrinkFor(reach, nearest, sceneReach)
	sceneReach = sceneReach or SCENE_REACH
	local behind = View.behind(reach)
	if behind <= sceneReach then
		return 1
	end
	local least = 1
	if nearest > 1 then
		least = 1 / nearest
	end
	return math.clamp(sceneReach / behind, least, 1)
end

function View.sceneReach(fieldOfView, aspect)
	local fits = MAX_PART * SCENE_SLACK / (SPAN_STEP * heightAt(fieldOfView, 1) * math.max(aspect, 1))
	return math.min(SCENE_REACH, fits)
end

function View.behind(reach)
	local wanted = math.max(reach, View.NEAREST)
	return wanted + math.max(wanted * FIELD_SHARE, FIELD_BEYOND)
end

function View.fit(fieldOfView, aspect, distance, scale, spans)
	local high = heightAt(fieldOfView, distance)
	local wide = high * aspect
	local cover = math.max(wide, high)
	local picture = math.max(scale, SMALLEST_SCALE) * high

	local index = #spans
	for candidate, span in ipairs(spans) do
		if span * picture >= cover then
			index = candidate
			break
		end
	end
	local side = spans[index] * picture

	while side > MAX_PART and index > 1 and spans[index - 1] >= 1 do
		index -= 1
		side = spans[index] * picture
	end
	side = math.min(side, MAX_PART)
	if side < cover and spans[index] < 1 then
		index = whole(spans)
		side = math.min(spans[index] * picture, MAX_PART)
	end

	local columns = across(wide, side)
	local rows = across(high, side)
	if columns > MOST_ACROSS or rows > MOST_ACROSS then
		side = cover / MOST_ACROSS
		columns = across(wide, side)
		rows = across(high, side)
	end
	return index, side, columns, rows
end

function View.tile(distance, side, column, columns, row, rows)
	return CFrame.new((column - (columns + 1) / 2) * side, ((rows + 1) / 2 - row) * side, -distance)
end

local cornersX = table.create(12, 0)
local cornersY = table.create(12, 0)
local cutX = table.create(12, 0)
local cutY = table.create(12, 0)

local function cut(count, a, b, c)
	if count == 0 then
		return 0
	end
	local kept = 0
	local lastX = cornersX[count]
	local lastY = cornersY[count]
	local lastSide = a * lastX + b * lastY + c
	for index = 1, count do
		local x = cornersX[index]
		local y = cornersY[index]
		local side = a * x + b * y + c
		if (side >= 0) ~= (lastSide >= 0) then
			local share = lastSide / (lastSide - side)
			kept += 1
			cutX[kept] = lastX + (x - lastX) * share
			cutY[kept] = lastY + (y - lastY) * share
		end
		if side >= 0 then
			kept += 1
			cutX[kept] = x
			cutY[kept] = y
		end
		lastX = x
		lastY = y
		lastSide = side
	end
	cornersX, cutX = cutX, cornersX
	cornersY, cutY = cutY, cornersY
	return kept
end

local function looks(along, half, acrossFirst, acrossSecond, area)
	local height = math.abs(along) - half
	if height <= 0 then
		return nil
	end
	local distance = math.sqrt(height * height + acrossFirst * acrossFirst + acrossSecond * acrossSecond)
	if height < distance * FLATTEST then
		return nil
	end
	return area * height / (distance * distance * distance)
end

local function largestFace(offset, size, kept)
	local best = 0
	local bestScore = 0
	local scoreX = looks(offset.X, size.X / 2, offset.Y, offset.Z, size.Y * size.Z)
	local scoreY = looks(offset.Y, size.Y / 2, offset.Z, offset.X, size.Z * size.X)
	local scoreZ = looks(offset.Z, size.Z / 2, offset.X, offset.Y, size.X * size.Y)
	if scoreX then
		best = offset.X > 0 and 1 or -1
		bestScore = best == kept and scoreX * KEEPS or scoreX
	end
	if scoreY then
		local face = offset.Y > 0 and 2 or -2
		local score = face == kept and scoreY * KEEPS or scoreY
		if score > bestScore then
			best = face
			bestScore = score
		end
	end
	if scoreZ then
		local face = offset.Z > 0 and 3 or -3
		local score = face == kept and scoreZ * KEEPS or scoreZ
		if score > bestScore then
			best = face
		end
	end
	return best
end

local function groupReset(group, origin, axisX, axisY, axisZ)
	group.origin = origin
	group.axisX = axisX
	group.axisY = axisY
	group.axisZ = axisZ
	group.lowX = math.huge
	group.lowY = math.huge
	group.lowZ = math.huge
	group.highX = -math.huge
	group.highY = -math.huge
	group.highZ = -math.huge
end

function View.groupStart(group, leadFrame)
	groupReset(group, leadFrame.Position, leadFrame.XVector, leadFrame.YVector, leadFrame.ZVector)
end

function View.groupWorld(group)
	groupReset(group, Vector3.zero, Vector3.xAxis, Vector3.yAxis, Vector3.zAxis)
end

function View.groupAlong(group, from, to)
	local line = to - from
	local length = line.Magnitude
	if length < SHORTEST_LINE then
		View.groupWorld(group)
		return
	end
	local axisZ = line / length
	local helper = math.abs(axisZ.Y) < UPRIGHT and Vector3.yAxis or Vector3.xAxis
	local axisX = helper:Cross(axisZ).Unit
	groupReset(group, from, axisX, axisZ:Cross(axisX), axisZ)
end

local function halfAlong(direction, frame, size)
	return (math.abs(direction:Dot(frame.XVector)) * size.X + math.abs(direction:Dot(frame.YVector)) * size.Y + math.abs(direction:Dot(frame.ZVector)) * size.Z) / 2
end

function View.groupAdd(group, shapeFrame, shapeSize)
	local offset = shapeFrame.Position - group.origin
	local middle = offset:Dot(group.axisX)
	local half = halfAlong(group.axisX, shapeFrame, shapeSize)
	group.lowX = math.min(group.lowX, middle - half)
	group.highX = math.max(group.highX, middle + half)
	middle = offset:Dot(group.axisY)
	half = halfAlong(group.axisY, shapeFrame, shapeSize)
	group.lowY = math.min(group.lowY, middle - half)
	group.highY = math.max(group.highY, middle + half)
	middle = offset:Dot(group.axisZ)
	half = halfAlong(group.axisZ, shapeFrame, shapeSize)
	group.lowZ = math.min(group.lowZ, middle - half)
	group.highZ = math.max(group.highZ, middle + half)
end

function View.groupBox(group)
	local centre = group.origin + group.axisX * ((group.lowX + group.highX) / 2) + group.axisY * ((group.lowY + group.highY) / 2) + group.axisZ * ((group.lowZ + group.highZ) / 2)
	return CFrame.fromMatrix(centre, group.axisX, group.axisY, group.axisZ), Vector3.new(group.highX - group.lowX, group.highY - group.lowY, group.highZ - group.lowZ)
end

local MOST_GLOW = 8
local TINT_POWER = 1.8

function View.glow(brightness, edge)
	local held = math.min(edge, MOST_GLOW)
	local most = math.max(held, 1)
	return brightness * most, (1 / most) ^ (1 / TINT_POWER), (held / most) ^ (1 / TINT_POWER)
end

function View.sharedDepth(mode, nearest, middle)
	if mode == View.MODES.OnTop then
		return ON_TOP
	elseif mode == View.MODES.Front then
		return nearest
	end
	return middle
end

function View.facing(out, cameraFrame, fieldOfView, aspect, screenHigh, depth, share)
	local quadFrame, quadSize = View.quad(cameraFrame, fieldOfView, aspect, View.depth(depth, fieldOfView, aspect))
	local scale = math.sqrt(share or 1)
	out.face = 0
	out.quadFrame = quadFrame
	out.quadSize = quadSize
	out.eyeFrame = cameraFrame
	out.eyeFov = fieldOfView
	out.canvasX = math.max(math.floor(screenHigh * aspect * scale), 1)
	out.canvasY = math.max(math.floor(screenHigh * scale), 1)
	return out
end

local function leaves(offset, heading, size)
	local nearest = math.huge
	if math.abs(heading.X) > 1e-6 then
		nearest = math.min(nearest, (math.sign(heading.X) * size.X / 2 - offset.X) / heading.X)
	end
	if math.abs(heading.Y) > 1e-6 then
		nearest = math.min(nearest, (math.sign(heading.Y) * size.Y / 2 - offset.Y) / heading.Y)
	end
	if math.abs(heading.Z) > 1e-6 then
		nearest = math.min(nearest, (math.sign(heading.Z) * size.Z / 2 - offset.Z) / heading.Z)
	end
	return nearest
end

function View.sheet(out, cameraFrame, fieldOfView, aspect, screenHigh, shapeFrame, shapeSize, share)
	local eye = cameraFrame.Position
	local offset = shapeFrame:PointToObjectSpace(eye)
	local face = largestFace(offset, shapeSize, out.face)
	if face == 0 then
		local inside = math.abs(offset.X) <= shapeSize.X / 2 and math.abs(offset.Y) <= shapeSize.Y / 2 and math.abs(offset.Z) <= shapeSize.Z / 2
		local depth = View.along(cameraFrame, shapeFrame.Position)
		if inside then
			depth = leaves(offset, shapeFrame:VectorToObjectSpace(cameraFrame.LookVector), shapeSize)
		elseif depth < View.NEAREST then
			return nil
		end
		return View.facing(out, cameraFrame, fieldOfView, aspect, screenHigh, depth, share)
	end

	local axisX = shapeFrame.XVector
	local axisY = shapeFrame.YVector
	local axisZ = shapeFrame.ZVector
	local toward, right, up, halfWide, halfHigh, deep, eyeAcross, eyeUp, height
	if face == 1 or face == -1 then
		toward, right, up = axisX, axisY, axisZ
		halfWide, halfHigh, deep = shapeSize.Y / 2, shapeSize.Z / 2, shapeSize.X
		eyeAcross, eyeUp, height = offset.Y, offset.Z, math.abs(offset.X) - shapeSize.X / 2
	elseif face == 2 or face == -2 then
		toward, right, up = axisY, axisZ, axisX
		halfWide, halfHigh, deep = shapeSize.Z / 2, shapeSize.X / 2, shapeSize.Y
		eyeAcross, eyeUp, height = offset.Z, offset.X, math.abs(offset.Y) - shapeSize.Y / 2
	else
		toward, right, up = axisZ, axisX, axisY
		halfWide, halfHigh, deep = shapeSize.X / 2, shapeSize.Y / 2, shapeSize.Z
		eyeAcross, eyeUp, height = offset.X, offset.Y, math.abs(offset.Z) - shapeSize.Z / 2
	end
	if face < 0 then
		toward = -toward
		right, up = up, right
		halfWide, halfHigh = halfHigh, halfWide
		eyeAcross, eyeUp = eyeUp, eyeAcross
	end
	local faceCentre = shapeFrame.Position + toward * (deep / 2)

	local drawn = height / (height + deep)
	local left = math.min(-halfWide, eyeAcross + (-halfWide - eyeAcross) * drawn)
	local rightmost = math.max(halfWide, eyeAcross + (halfWide - eyeAcross) * drawn)
	local bottom = math.min(-halfHigh, eyeUp + (-halfHigh - eyeUp) * drawn)
	local top = math.max(halfHigh, eyeUp + (halfHigh - eyeUp) * drawn)
	local grow = (SHEET_MARGIN - 1) / 2
	local growAcross = (rightmost - left) * grow
	local growUp = (top - bottom) * grow
	cornersX[1], cornersY[1] = left - growAcross, bottom - growUp
	cornersX[2], cornersY[2] = rightmost + growAcross, bottom - growUp
	cornersX[3], cornersY[3] = rightmost + growAcross, top + growUp
	cornersX[4], cornersY[4] = left - growAcross, top + growUp

	local look = cameraFrame.LookVector
	local tangentHigh = math.tan(math.rad(fieldOfView / 2)) * SHEET_MARGIN
	local tangentWide = tangentHigh * aspect
	local count = 4
	for side = 1, 4 do
		local inward
		if side == 1 then
			inward = look * tangentWide - cameraFrame.RightVector
		elseif side == 2 then
			inward = look * tangentWide + cameraFrame.RightVector
		elseif side == 3 then
			inward = look * tangentHigh - cameraFrame.UpVector
		else
			inward = look * tangentHigh + cameraFrame.UpVector
		end
		local a = inward:Dot(right)
		local b = inward:Dot(up)
		count = cut(count, a, b, -a * eyeAcross - b * eyeUp - height * inward:Dot(toward))
	end
	if count < 3 then
		return nil
	end
	left, rightmost, bottom, top = math.huge, -math.huge, math.huge, -math.huge
	for index = 1, count do
		left = math.min(left, cornersX[index])
		rightmost = math.max(rightmost, cornersX[index])
		bottom = math.min(bottom, cornersY[index])
		top = math.max(top, cornersY[index])
	end
	local wide = rightmost - left
	local high = top - bottom
	if wide < 1e-3 or high < 1e-3 then
		return nil
	end

	local aside = math.max(left - eyeAcross, eyeAcross - rightmost, 0)
	local above = math.max(bottom - eyeUp, eyeUp - top, 0)
	local nearest = math.sqrt(height * height + aside * aside + above * above)
	local most = screenHigh * screenHigh * aspect * (share or 1)
	local pixels = math.min(screenHigh / heightAt(fieldOfView, nearest), MOST_PIXELS / wide, MOST_PIXELS / high, math.sqrt(most / (wide * high)))
	local canvasX, canvasY = picture(out, wide * pixels, high * pixels, most)
	local density = math.min(canvasX / wide, canvasY / high)
	wide = canvasX / density
	high = canvasY / density

	local middleAcross = (left + rightmost) / 2
	local middleUp = (bottom + top) / 2
	local across = eyeAcross - middleAcross
	local upward = eyeUp - middleUp
	local reach = math.sqrt(height * height + across * across + upward * upward)
	local hang = math.clamp(reach, high / (2 * math.tan(math.rad(WIDEST_VIEW / 2))), high / (2 * math.tan(math.rad(NARROWEST_VIEW / 2))))
	local skewRight = right - toward * (across / height)
	local skewUp = up - toward * (upward / height)
	local skewBack = toward * (hang / height)
	local longest = math.max(skewRight.Magnitude, skewUp.Magnitude, skewBack.Magnitude)

	out.face = face
	out.eyeFrame = CFrame.fromMatrix(eye, skewRight / longest, skewUp / longest, skewBack / longest)
	out.eyeFov = 2 * math.deg(math.atan(high / (2 * hang)))
	out.quadFrame = CFrame.fromMatrix(faceCentre + right * middleAcross + up * middleUp - toward * (View.THICKNESS / 2), right, up, toward)
	out.quadSize = Vector3.new(wide, high, View.THICKNESS)
	out.canvasX = canvasX
	out.canvasY = canvasY
	return out
end

return View
