--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Crack  -  cracked ground: what a part cut with the "Cracks" pattern does when struck. Part of
	Reactor/Play (its functions read and write a play's tables). Maths only.
	A crust of pieces in rings around the hit over a fixed base. A crust piece carries piece.strike =
	{ origin, normal, reach, crust } (world; one table per crack), with .path for a Linear Force's
	split (measured from the path, narrowing to its ends) and .by, the Force it was made for.
	By distance from the hit over the reach: in the crater (under CRATER) a piece is thrown if the Force
	beats its Hold, else sunk and tipped toward the hit; on the rim (under RIM) heaved a little; beyond,
	moved by a hair so the crack shows. Each rolls its own sink, tip and twist. A joined piece wider
	than the crater counts as beyond the rim.
	  Crack.share(piece), Crack.shareAt(strike, position), Crack.outsizes(piece, strike)
	  Crack.reached(piece, record, pulls) -> direction, distance, distance01, or nil
	  Crack.holds(piece), Crack.buried(piece, position) -> studs under its struck face (floors only)
	  Crack.power(strike, strength) -> 0..1 (a crater sinks STRENGTH_DEPTH of the Strength at most)
	  Crack.pose(piece, random, from, power) -> CFrame (within its crust, tilted at most MOST_TILT)
	  Crack.strike(play, index, strength), Crack.settle(play, count) -> count,
	  Crack.returning(play, progress, count) -> count
	A cracked piece stays RESTING: play.cracked, play.crackPower, play.crackFrame (a later throw
	starts from that pose, Play:_surfaced).
]]

local Fissure = require(script.Parent.Fissure)
local Fields = require(script.Parent.Parent.Force.Fields)

local RESTING = 0

local CRATER = Fissure.CRATER
local RIM = Fissure.RIM
local DEPTH_SHARE = 0.7
local STRENGTH_DEPTH = 0.2
local EDGE_SINK = 0.19
local EDGE_TIP = 8
local HIT_TIP = 24
local CRATER_TWIST = 26
local RIM_LIFT = 0.17
local RIM_TIP = 9
local RIM_TWIST = 9
local HAIR_LIFT = 0.027
local HAIR_TIP = 1.2
local MOST_SINK = 0.95
local MOST_LIFT = 0.6
local MOST_TILT = 40
local FLOOR_LIKE = 0.7
local TINY = 1e-4

local Crack = {}

local function between(first, second)
	return math.deg(math.acos(math.clamp(first:Dot(second), -1, 1)))
end

local function fromStrike(strike, position)
	if strike.path then
		local away, along, outward = Fissure.from(strike.path, position)
		return away / (strike.reach * Fissure.leaf(along)), outward, along
	end
	local normal = strike.normal
	local offset = position - strike.origin
	local flat = offset - normal * offset:Dot(normal)
	local distance = flat.Magnitude
	if distance > TINY then
		return distance / strike.reach, flat / distance
	end
	local along = normal:Cross(Vector3.new(1, 0, 0))
	if along.Magnitude < TINY then
		along = normal:Cross(Vector3.new(0, 0, 1))
	end
	return 0, along.Unit
end

local function widerThanCrater(piece, strike, outward, along)
	local own = piece.rest:VectorToObjectSpace(outward)
	local half = piece.halfExt
	local reaches = math.abs(own.X) * half.X + math.abs(own.Y) * half.Y + math.abs(own.Z) * half.Z
	local crater = strike.reach * CRATER
	if along then
		crater *= Fissure.leaf(along)
	end
	return reaches > crater
end

local function fromHit(piece)
	local strike = piece.strike
	local share, outward, along = fromStrike(strike, piece.rest.Position)
	if piece.joined and share < RIM and widerThanCrater(piece, strike, outward, along) then
		share = RIM
	end
	return share, outward, along
end

function Crack.share(piece)
	local share = fromHit(piece)
	return share
end

function Crack.shareAt(strike, position)
	local share = fromStrike(strike, position)
	return share
end

function Crack.outsizes(piece, strike)
	local _, outward, along = fromStrike(strike, piece.rest.Position)
	return widerThanCrater(piece, strike, outward, along)
end

function Crack.holds(piece)
	return piece.strike ~= nil and Crack.share(piece) >= CRATER
end

function Crack.buried(piece, position)
	local strike = piece.strike
	if not strike or strike.normal.Y < FLOOR_LIKE then
		return 0
	end
	local under = (strike.origin - (position or piece.rest.Position)):Dot(strike.normal)
	return math.max(under, 0) / strike.normal.Y
end

function Crack.reached(piece, record, pulls)
	local strike = piece.strike
	if not strike or not strike.path or strike.by ~= record then
		return nil
	end
	local share, _, along = fromHit(piece)
	if share > 1 then
		return nil
	end
	local field = record.field
	local distance = field.inner + along * (field.range - field.inner)
	return Fields.heading(field, pulls), distance, distance / field.range
end

function Crack.power(strike, strength)
	return math.clamp(math.abs(strength) * STRENGTH_DEPTH / (strike.crust * DEPTH_SHARE), 0, 1)
end

function Crack.pose(piece, random, from, power)
	local strike = piece.strike
	local normal = strike.normal
	local share, outward = fromHit(piece)
	local depth = strike.crust * DEPTH_SHARE
	local felt = 1
	if power ~= nil then
		felt = power
	end
	local lift, tip, twist
	if share < CRATER then
		local near = 1 - share / CRATER
		lift = -depth * (EDGE_SINK + (1 - EDGE_SINK) * near ^ 1.3) * (0.7 + 0.6 * random()) * felt
		tip = (EDGE_TIP + (HIT_TIP - EDGE_TIP) * near) * (0.5 + random()) * felt
		twist = (random() - 0.5) * CRATER_TWIST * felt
	elseif share < RIM then
		local rim = 1 - (share - CRATER) / (RIM - CRATER)
		lift = depth * RIM_LIFT * rim * (0.5 + random()) * felt
		tip = -RIM_TIP * rim * (0.4 + random()) * felt
		twist = (random() - 0.5) * RIM_TWIST * rim * felt
	else
		lift = depth * HAIR_LIFT * (random() - 0.5)
		tip = (random() - 0.5) * HAIR_TIP
		twist = 0
	end
	local axis = outward:Cross(normal)
	local turn = CFrame.fromAxisAngle(axis, math.rad(tip)) * CFrame.fromAxisAngle(outward, math.rad(twist))
	local rest = from or piece.rest
	local moved = (rest.Position - piece.rest.Position):Dot(normal)
	local facing = rest.Rotation
	if share < CRATER then
		facing = piece.rest.Rotation
		lift += math.min(moved, 0) - moved
	end
	lift = math.clamp(lift, -strike.crust * MOST_SINK - moved, strike.crust * MOST_LIFT - moved)
	local turned = turn * facing
	local faceOut = piece.rest:VectorToObjectSpace(normal)
	local leans = between(facing:VectorToWorldSpace(faceOut), normal)
	local wouldLean = between(turned:VectorToWorldSpace(faceOut), normal)
	if wouldLean > MOST_TILT and wouldLean > leans then
		local share = math.clamp((MOST_TILT - leans) / (wouldLean - leans), 0, 1)
		turned = facing:Lerp(turned, share)
	end
	return CFrame.new(rest.Position + normal * lift) * turned
end

function Crack.strike(play, index, strength)
	if play.cracked[index] or play.state[index] ~= RESTING or play.pendingPush[index] then
		return
	end
	local piece = play.pieces[index]
	if piece.atEdge and Crack.share(piece) >= RIM then
		return
	end
	play.cracked[index] = true
	play.crackPower[index] = Crack.power(piece.strike, strength)
	table.insert(play.pendingCrack, index)
end

function Crack.settle(play, count)
	local pending = play.pendingCrack
	if #pending == 0 then
		return count
	end
	local budget = play.settings.wakeBudget
	local taken = 0
	local made = 0
	while taken < #pending and made < budget do
		taken += 1
		local index = pending[taken]
		if play.state[index] == RESTING and not play.pendingPush[index] then
			made += play.display.wake(index) or 1
			play.hidden += 1
			local frame = Crack.pose(play.pieces[index], play.settings.random, play.crackFrame[index], play.crackPower[index])
			play.crackFrame[index] = frame
			count += 1
			play.moveIndices[count] = index
			play.moveFrames[count] = frame
		end
	end
	local remaining = {}
	for position = taken + 1, #pending do
		table.insert(remaining, pending[position])
	end
	play.pendingCrack = remaining
	return count
end

function Crack.returning(play, progress, count)
	for index, frame in pairs(play.crackFrame) do
		if play.state[index] == RESTING then
			count += 1
			play.moveIndices[count] = index
			play.moveFrames[count] = frame:Lerp(play.pieces[index].rest, progress)
		end
	end
	return count
end

return Crack
