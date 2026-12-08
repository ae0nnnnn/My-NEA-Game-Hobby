--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Rocks/Trajectory  -  debris paths worked out whole at emit: arcs raycast in slices to find each
	impact, bounces reflected (restitution above BOUNCE_MIN, friction on the tangent), a closed-form
	roll-out and an exact rest pose. evaluate(traj, t) is a pure function of time, so playback never
	jitters and reversed or scaled time replays exactly. The raycast is injected
	(raycastFn(origin, displacement)).
]]

local BOUNCE_MIN = 6
local MAX_BOUNCES = 3
local ROLL_RESIST = 0.5
local FIRST_ARC_SLICES = 6
local BOUNCE_ARC_SLICES = 4
local MAX_ARC_TIME = 6
local WALL_PUSH = 4
local MAX_WALL_HITS = 4
local SEEK_SLICE = 0.5
local EDGE_DROP = 0.5
local EDGE_STEP = 0.1
local EDGE_STEPS = 8
local MAX_EDGE_DROPS = 2

local Trajectory = {}

local function support(rot, halfExt, dir, scale)
	return (math.abs(rot.XVector:Dot(dir)) * halfExt.X
		+ math.abs(rot.YVector:Dot(dir)) * halfExt.Y
		+ math.abs(rot.ZVector:Dot(dir)) * halfExt.Z) * scale
end

local function spinCF(rot, w, dt)
	local mag = w.Magnitude
	if mag * dt < 1e-4 then return rot end
	return CFrame.fromAxisAngle(w * (1 / mag), mag * dt) * rot
end

local function planeCrossTime(p, v, gVec, n, target, tMax, closing)
	local a = 0.5 * gVec:Dot(n)
	local b = v:Dot(n)
	local c = p:Dot(n) - target
	if math.abs(a) < 1e-6 then
		if math.abs(b) < 1e-9 then return nil end
		if closing and b > 0 then return nil end
		local t = -c / b
		if t >= 0 and t <= tMax then return t end
		return nil
	end
	local disc = b * b - 4 * a * c
	if disc < 0 then return nil end
	local sq = math.sqrt(disc)
	if closing then
		local t = (-b - sq) / (2 * a)
		if t >= 0 and t <= tMax then return t end
		return nil
	end
	local t1 = (-b - sq) / (2 * a)
	local t2 = (-b + sq) / (2 * a)
	if t1 > t2 then
		t1, t2 = t2, t1
	end
	if t1 >= 0 and t1 <= tMax then return t1 end
	if t2 >= 0 and t2 <= tMax then return t2 end
	return nil
end

local function restPose(rot, halfExt, n)
	local dx, dy, dz = rot.XVector:Dot(n), rot.YVector:Dot(n), rot.ZVector:Dot(n)
	local sx = math.abs(dx) / math.max(halfExt.X, 0.05)
	local sy = math.abs(dy) / math.max(halfExt.Y, 0.05)
	local sz = math.abs(dz) / math.max(halfExt.Z, 0.05)
	local axisVec, faceHalf
	if sx >= sy and sx >= sz then
		axisVec = rot.XVector * (dx >= 0 and 1 or -1)
		faceHalf = halfExt.X
	elseif sy >= sz then
		axisVec = rot.YVector * (dy >= 0 and 1 or -1)
		faceHalf = halfExt.Y
	else
		axisVec = rot.ZVector * (dz >= 0 and 1 or -1)
		faceHalf = halfExt.Z
	end
	local d = math.clamp(axisVec:Dot(n), -1, 1)
	local arc = axisVec:Cross(n)
	if arc.Magnitude > 1e-5 and d < 0.9999 then
		return CFrame.fromAxisAngle(arc.Unit, math.acos(d)) * rot, faceHalf
	end
	return rot, faceHalf
end

local function edgeOf(roll, n, d, raycastFn)
	local function carried(share)
		local centre = roll.p0:Lerp(roll.p1, share)
		local height = centre:Dot(n) - d
		return raycastFn(centre, n * -(height + EDGE_DROP)) ~= nil
	end
	if carried(1) then
		return nil
	end
	local length = (roll.p1 - roll.p0).Magnitude
	local low, high = 0, 1
	for _ = 1, EDGE_STEPS do
		if (high - low) * length < EDGE_STEP then
			break
		end
		local middle = (low + high) / 2
		if carried(middle) then
			low = middle
		else
			high = middle
		end
	end
	return high
end

local function overEdge(roll, edge, n, sup)
	local s = 1 - math.sqrt(1 - edge)
	local velocity = (roll.p1 - roll.p0) * (2 * (1 - s) / roll.dur)
	local axis = n:Cross(velocity)
	local spin = Vector3.zero
	if axis.Magnitude > 1e-4 then
		spin = axis.Unit * (velocity.Magnitude / math.max(sup, 0.1))
	end
	return roll.t0 + roll.dur * s, roll.p0:Lerp(roll.p1, edge), velocity, roll.rot0:Lerp(roll.rotF, edge), spin
end

local function seekGround(p, v, gVec, rot, w, halfExt, scale, raycastFn, from, to)
	local prevT = from
	local prevP = p + v * from + gVec * (0.5 * from * from)
	while prevT < to do
		local nextT = math.min(prevT + SEEK_SLICE, to)
		local nextP = p + v * nextT + gVec * (0.5 * nextT * nextT)
		local seg = nextP - prevP
		if seg.Magnitude > 1e-4 then
			local dirU = seg.Unit
			local reach = support(rot, halfExt, dirU, scale)
			local h = raycastFn(prevP, seg + dirU * reach)
			if h then
				local frac = math.clamp((h.Position - prevP).Magnitude / (seg.Magnitude + reach), 0, 1)
				local approxT = prevT + (nextT - prevT) * frac
				local supEst = support(spinCF(rot, w, approxT), halfExt, h.Normal, scale)
				local target = h.Position:Dot(h.Normal) + supEst
				return h, planeCrossTime(p, v, gVec, h.Normal, target, to, true) or approxT
			end
		end
		prevT = nextT
		prevP = nextP
	end
	return nil, nil
end

function Trajectory.ballistic(p0, v0, rot0, w0)
	return { segs = { { kind = 1, t0 = 0, p0 = p0, v0 = v0, rot0 = rot0, w = w0 } }, impactT = nil, hit = nil, restT = math.huge }
end

function Trajectory.slide(p0, v0, rot0, accel, dur, settle, settleTime)
	return { kind = 4, t0 = 0, p0 = p0, v0 = v0, rot0 = rot0, accel = accel, dur = dur, settle = settle, settleTime = settleTime }
end

function Trajectory.led(lead, traj)
	local segs = { lead }
	for _, seg in ipairs(traj.segs) do
		seg.t0 += lead.dur
		table.insert(segs, seg)
	end
	traj.segs = segs
	if traj.impactT then
		traj.impactT += lead.dur
	end
	traj.restT += lead.dur
	traj.lead = lead
	return traj
end

function Trajectory.lying(cf, normal)
	return { segs = { { kind = 3, t0 = 0, cf = cf } }, impactT = nil, hit = nil, restT = 0, restNormal = normal }
end

function Trajectory.settled(lead, normal)
	local finish = lead.p0 + lead.v0 * lead.dur + lead.accel * (0.5 * lead.dur * lead.dur)
	if lead.settle then
		finish += lead.settle
	end
	return { segs = { lead, { kind = 3, t0 = lead.dur, cf = lead.rot0 + finish } }, impactT = nil, hit = nil, restT = lead.dur, restNormal = normal, lead = lead }
end

function Trajectory.build(p0, v0, rot0, w0, halfExt, scale, gravity, bounciness, friction, raycastFn, rules)
	local offWalls = rules ~= nil and rules.offWalls == true
	local offEdges = rules ~= nil and rules.offEdges == true
	local fromRest = rules ~= nil and rules.fromRest == true
	local airTime = rules ~= nil and rules.airTime or nil
	local segs = {}
	local traj = { segs = segs, impactT = nil, hit = nil, restT = math.huge }
	local t, p, v, rot, w = 0, p0, v0, rot0, w0
	local gVec = Vector3.new(0, -gravity, 0)

	local bounce = 0
	local wallHits = 0
	local edgeDrops = 0
	while bounce <= MAX_BOUNCES do
		local slices = bounce == 0 and FIRST_ARC_SLICES or BOUNCE_ARC_SLICES
		local upTime = math.max(v.Y, 0) / math.max(gravity, 1)
		local window = math.min(upTime * 2 + 1.5, MAX_ARC_TIME)
		local sliceDt = window / slices
		local hit, hitT = nil, nil
		local prevP = p
		for s = 1, slices do
			local st = s * sliceDt
			local sp = p + v * st + gVec * (0.5 * st * st)
			local seg = sp - prevP
			if seg.Magnitude > 1e-4 then
				local dirU = seg.Unit
				local reach = support(rot, halfExt, dirU, scale)
				local h = raycastFn(prevP, seg + dirU * reach)
				if h then
					hit = h
					local frac = math.clamp((h.Position - prevP).Magnitude / (seg.Magnitude + reach), 0, 1)
					local approxT = (s - 1) * sliceDt + sliceDt * frac
					local supEst = support(spinCF(rot, w, approxT), halfExt, h.Normal, scale)
					local target = h.Position:Dot(h.Normal) + supEst
					hitT = planeCrossTime(p, v, gVec, h.Normal, target, window, fromRest) or approxT
					break
				end
			end
			prevP = sp
		end

		if not hit and airTime and airTime - t > window then
			hit, hitT = seekGround(p, v, gVec, rot, w, halfExt, scale, raycastFn, window, airTime - t)
		end

		if not hit then
			segs[#segs + 1] = { kind = 1, t0 = t, p0 = p, v0 = v, rot0 = rot, w = w }
			return traj
		end

		local n = hit.Normal
		local vImp = v + gVec * hitT
		local rotImp = spinCF(rot, w, hitT)
		local sup = support(rotImp, halfExt, n, scale)
		local pImp = p + v * hitT + gVec * (0.5 * hitT * hitT)

		segs[#segs + 1] = { kind = 1, t0 = t, p0 = p, v0 = v, rot0 = rot, w = w }
		t += hitT
		if not traj.impactT then
			traj.impactT = t
			traj.hit = hit
		end

		local vn = vImp:Dot(n)
		local vt = vImp - n * vn
		if offWalls and n.Y <= 0.3 and wallHits < MAX_WALL_HITS then
			wallHits += 1
			v = vt * (1 - friction) + n * math.max(-vn * bounciness, WALL_PUSH)
			p = pImp
			rot = rotImp
		elseif (-vn * bounciness) > BOUNCE_MIN and n.Y > 0.3 and bounce < MAX_BOUNCES then
			bounce += 1
			v = vt * (1 - friction) + n * (-vn * bounciness)
			local axis = n:Cross(vt)
			if axis.Magnitude > 1e-4 and vt.Magnitude > 0.5 then
				w = axis.Unit * (vt.Magnitude / math.max(sup, 0.1))
			end
			p = pImp
			rot = rotImp
		else
			local speed = vt.Magnitude
			local decel = math.max(friction * gravity * ROLL_RESIST, 10)
			local dur = math.min(speed / decel, 2)
			local dir = speed > 1e-3 and vt.Unit or Vector3.xAxis
			local rotF, faceHalf = restPose(rotImp, halfExt, n)
			local d = hit.Position:Dot(n)
			local function planeSeat(pt, height)
				return pt + n * ((d + height) - pt:Dot(n))
			end
			local rollP0 = planeSeat(pImp, sup)
			local rollP1 = planeSeat(rollP0 + dir * (speed * dur - 0.5 * decel * dur * dur), faceHalf * scale)
			local roll = { kind = 2, t0 = t, dur = math.max(dur, 0.15), p0 = rollP0, p1 = rollP1, rot0 = rotImp, rotF = rotF }
			segs[#segs + 1] = roll
			local edge = offEdges and edgeDrops < MAX_EDGE_DROPS and edgeOf(roll, n, d, raycastFn)
			if not edge then
				t += roll.dur
				segs[#segs + 1] = { kind = 3, t0 = t, cf = rotF + rollP1 }
				traj.restT = t
				traj.restNormal = n
				return traj
			end
			edgeDrops += 1
			t, p, v, rot, w = overEdge(roll, edge, n, sup)
		end
	end
	return traj
end

function Trajectory.evaluate(traj, t, gravity)
	local segs = traj.segs
	local seg = segs[1]
	for s = 2, #segs do
		if segs[s].t0 <= t then seg = segs[s] else break end
	end
	if seg.kind == 1 then
		local dt = math.max(t - seg.t0, 0)
		local p = seg.p0 + seg.v0 * dt + Vector3.new(0, -0.5 * gravity * dt * dt, 0)
		return spinCF(seg.rot0, seg.w, dt) + p
	elseif seg.kind == 2 then
		local s = math.clamp((t - seg.t0) / seg.dur, 0, 1)
		local e = 1 - (1 - s) * (1 - s)
		return seg.rot0:Lerp(seg.rotF, e) + seg.p0:Lerp(seg.p1, e)
	elseif seg.kind == 4 then
		local dt = math.clamp(t - seg.t0, 0, seg.dur)
		local p = seg.p0 + seg.v0 * dt + seg.accel * (0.5 * dt * dt)
		if seg.settle then
			local share = math.min(dt / seg.settleTime, 1)
			p += seg.settle * (share * share)
		end
		return seg.rot0 + p
	end
	return seg.cf
end

function Trajectory.velocity(traj, t, gravity)
	local segs = traj.segs
	local seg = segs[1]
	for s = 2, #segs do
		if segs[s].t0 <= t then seg = segs[s] else break end
	end
	if seg.kind == 1 then
		local dt = math.max(t - seg.t0, 0)
		return seg.v0 + Vector3.new(0, -gravity * dt, 0), seg.w
	elseif seg.kind == 2 then
		local s = math.clamp((t - seg.t0) / seg.dur, 0, 1)
		return (seg.p1 - seg.p0) * (2 * (1 - s) / seg.dur), Vector3.zero
	elseif seg.kind == 4 then
		local dt = math.clamp(t - seg.t0, 0, seg.dur)
		return seg.v0 + seg.accel * dt, Vector3.zero
	end
	return Vector3.zero, Vector3.zero
end

return Trajectory
