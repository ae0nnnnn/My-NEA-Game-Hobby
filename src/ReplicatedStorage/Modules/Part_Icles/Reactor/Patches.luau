--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Patches  -  the engine's cut of the patches of a ground (Reactor/Wounds). A patch is a
	rectangle of a ground's face, through the ground, not a part of the place. Each is cut from a
	template, a plain block of the patch's size that is never put into the world, by the cut
	cracked ground always gets (Reactor/Shards: the crust off its base, the crust in rings
	around the hit).

	A shard's box is its place in the template's own space, so it does not matter where the
	template stands: Reactor/Wounds stands the pieces where the patch is.

	A whole square (job.whole) is the same cut every time for one size, Range and variant, so
	its shards are kept and the next such crack is answered at once. Kept shards are templates
	only: every wound copies its own stand-ins from them (Reactor/Display). The least recently
	used go when more than KEPT are held; a wound that still uses them holds on to them.

	Patches.cut(jobs, done)
	    jobs: { { size, hit, reach, count, seed, face, line, whole, variant }, ... }, or for a
	    rectangle a blade carves { size, count, seed, face, bladeFrame, bladeSize, slash, mode,
	    stands }, which Reactor/Shards hands to Reactor/Carve
	    (Reactor/Footprint.job: hit and line in the template's space, face = { axis, side }; a
	    job with a line is split along it, Reactor/Fissure). done(sets) is called when every
	    job is answered, sets[position] the shards of that job (Reactor/Shards) or false when
	    it asks for fewer than two pieces or the engine gave none. With every job kept, done is
	    called before cut returns; otherwise a few frames later.
	Patches.kept() -> how many cuts are held
	Patches.forget()  drops them all
]]

local Shards = require(script.Parent.Shards)

local KEPT = 12

local Patches = {}

local kept = {}
local held = 0
local uses = 0

local function keyOf(job)
	local size = job.size
	local key = string.format("%.2f,%.2f,%.2f|%d|%.2f|%s%d|%d", size.X, size.Y, size.Z, job.count, job.reach, job.face.axis, job.face.side, job.variant)
	for _, share in ipairs(job.layers or {}) do
		key ..= string.format("|%d:%.2f,%.2f,%.2f:%.2f,%.2f,%.2f", share.index, share.offset.X, share.offset.Y, share.offset.Z, share.size.X, share.size.Y, share.size.Z)
	end
	return key
end

local function remember(key, shards)
	uses += 1
	if not kept[key] then
		held += 1
	end
	kept[key] = { shards = shards, used = uses }
	while held > KEPT do
		local oldest, least = nil, math.huge
		for name, entry in pairs(kept) do
			if entry.used < least then
				oldest, least = name, entry.used
			end
		end
		kept[oldest] = nil
		held -= 1
	end
end

function Patches.cut(jobs, done)
	local sets = table.create(#jobs, false)
	local cuts = {}
	for position, job in ipairs(jobs) do
		local key = nil
		if job.whole then
			key = keyOf(job)
		end
		local known = key and kept[key]
		if known then
			uses += 1
			known.used = uses
			sets[position] = known.shards
		elseif job.count >= 2 then
			local template = Instance.new("Part")
			template.Anchored = true
			template.Size = job.size
			local seed = job.seed
			if key then
				seed = (job.variant + 1) * 104729
			end
			table.insert(cuts, {
				part = template,
				key = Shards.key(template, job.count, seed, job.hit, job.reach, false),
				count = job.count,
				seed = seed,
				hit = job.hit,
				reach = job.reach,
				face = job.face,
				line = job.line,
				bladeFrame = job.bladeFrame,
				bladeSize = job.bladeSize,
				ribbon = job.ribbon,
				ribbonFrame = job.ribbonFrame,
				always = job.always,
				slash = job.slash,
				mode = job.mode,
				stands = job.stands,
				layers = job.layers,
				place = job.frame,
				loose = true,
				position = position,
				keep = key,
			})
		end
	end
	Shards.prepare(cuts, function()
		for _, cut in ipairs(cuts) do
			local shards = Shards.get(cut.part, cut.key) or false
			sets[cut.position] = shards
			if cut.keep and shards then
				remember(cut.keep, shards)
			end
			cut.part:Destroy()
		end
		done(sets)
	end)
end

function Patches.kept()
	return held
end

function Patches.forget()
	kept = {}
	held = 0
end

return Patches
