--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Reach: whether a Force reaches a part-icle that may react (Reactor/HandOver). Numbers only. These
	are a Reactor piece's own rules (Reactor/Follow, Reactor/Driven) asked of something that is not a
	piece yet: inside the field's shape, behind its front, and moved by it more than the Hold. Nothing
	here makes a table. Reactor/HandOver asks only inside a ball round the shape.

	  Reach.moved(record, position, extent, hold, age) -> whether the record's Force moves it now
	    extent  the part-icle's Size; a Force's Size Response goes by the cube of its volume
	    hold    the throw in studs it shrugs off (an Impulse), or the speed (a Continuous Force)
	    age     seconds since the part-icle was emitted
	  Reach.inBlade(record, position, radius, age) -> whether the box of a Linear record, grown by the
	    radius, holds the place and its front has come that far: the first test for a blade
	    (Reactor/Blade.touches decides)

	A part-icle emitted where an Impulse's front has already passed is left alone: the blast went by
	before it was there. A Force that is itself on its way (record.moving, Force/init) reaches whatever
	it comes to.
	Cross-file: the two formulas are Follow's (throw against Hold) and Driven's (speed against Hold),
	without a kick's Variation: a part-icle is asked every frame, and a per-frame roll would let it through.
]]

local Fields = require(script.Parent.Parent.Force.Fields)

local Reach = {}

local function passedBefore(record, distance, age)
	if record.actsAs ~= "Impulse" or record.moving then
		return false
	end
	local ageThen = record.age - age
	if ageThen <= 0 then
		return false
	end
	if record.travelSpeed <= 0 then
		return true
	end
	return record.travelSpeed * ageThen >= distance
end

function Reach.moved(record, position, extent, hold, age)
	local strength = record.strength
	local direction, distance, distance01 = Fields.sample(record.field, position, strength < 0)
	if not direction or distance > record.front then
		return false
	end
	if passedBefore(record, distance, age) then
		return false
	end
	local size = (extent.X * extent.Y * extent.Z) ^ (1 / 3)
	local moves = math.abs(strength) * Fields.kept(record.falloff, distance01) * Fields.sizeShare(size, record.sizeResponse)
	return moves > hold
end

function Reach.inBlade(record, position, radius, age)
	local field = record.field
	local point = field.origin:PointToObjectSpace(position)
	local forward = -point.Z
	if forward > field.range + radius or forward < field.inner - radius then
		return false
	end
	if math.abs(point.X) > field.halfWidth + radius or math.abs(point.Y) > field.halfHeight + radius then
		return false
	end
	if forward - radius > record.front then
		return false
	end
	return not passedBefore(record, forward, age)
end

return Reach
