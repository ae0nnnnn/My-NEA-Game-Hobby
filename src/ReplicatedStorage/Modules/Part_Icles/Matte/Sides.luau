--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte/Sides: the other side of a Matte's shape.

	A Glass part shows the field only on faces that look at the camera: a DoubleSided mesh draws its
	back faces as faint glass, which shows nothing. A part whose CFrame is a mirror image (determinant
	-1) is drawn inside out, so a twin of the shape mirrored along one of its own axes shows what the
	shape cannot. The twin is the shape's other side only where the mesh is the same on both sides of
	that axis (ring, tube, dome, flat blade); any other mesh shows its mirror image from behind.

	Sides.CHOICES                    what a Matte's Back Faces may be
	Sides.axis(choice, size) -> "X" | "Y" | "Z" | nil   Auto mirrors a flat shape along its thin axis, any other along X
	Sides.wanted(part) -> boolean    a DoubleSided MeshPart
	Sides.twin(shape, axis) -> twin, mirror   the mirrored twin of a shape's Glass twin (a CLONE without
	  children, not parented) and the frame that mirrors: the twin stands at the shape's frame times it

	Cross-file: Matte/Twins makes the mirrored twin beside a shape's own, keeps both on their part and destroys both.
]]

local Sides = {}

Sides.CHOICES = { "Auto", "Off", "X", "Y", "Z" }

local MIRRORS = {
	X = CFrame.new(0, 0, 0, -1, 0, 0, 0, 1, 0, 0, 0, 1),
	Y = CFrame.new(0, 0, 0, 1, 0, 0, 0, -1, 0, 0, 0, 1),
	Z = CFrame.new(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, -1),
}
local FLAT = 0.1

function Sides.axis(choice, size)
	if MIRRORS[choice] then
		return choice
	end
	if choice ~= "Auto" then
		return nil
	end
	local longest = math.max(size.X, size.Y, size.Z)
	local thinnest, axis = size.X, "X"
	if size.Y < thinnest then
		thinnest, axis = size.Y, "Y"
	end
	if size.Z < thinnest then
		thinnest, axis = size.Z, "Z"
	end
	if thinnest <= longest * FLAT then
		return axis
	end
	return "X"
end

function Sides.wanted(part)
	return part:IsA("MeshPart") and part.DoubleSided
end

function Sides.twin(shape, axis)
	local mirror = MIRRORS[axis]
	local twin = Instance.fromExisting(shape)
	twin.Name = "OtherSide"
	twin.Archivable = false
	twin.DoubleSided = false
	twin.CFrame = shape.CFrame * mirror
	return twin, mirror
end

return Sides
