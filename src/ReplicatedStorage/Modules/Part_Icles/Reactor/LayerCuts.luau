--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	LayerCuts: the engine's cut of a patch of a stacked ground (Reactor/Layers). Every layer is cut
	around the same points and the fragments of one point are joined into one shard. Called by
	Reactor/Shards, which passes `fragment` (the engine's cut of one part around world points, or nil)
	and `shardOf` (a fragment as a shard record).

	A patch's template is first cut into layer slabs (a plane a border), so every slab has the patch's
	own frame, the frame a cut's points are given in. The layers' cuts of one step are asked of the
	engine at once. Yields wherever the engine cuts; mutates nothing of the place.

	LayerCuts.cut(job, whole, frame, points, split) -> shards | false
	  For a job with more than one share (job.layers): `whole` the patch's template, `frame` its frame,
	  `points` the cut's world points, `split` Sites.cracks' crust and base points or nil. A shard of
	  several layers has `parts`: for each fragment { template, layer, standOffset, offset, size }, the
	  last two its box in the shard's. Every shard has `layer`, that of its first fragment. The base
	  under the crust is one shard of every layer's share of it.
	LayerCuts.carve(job, frame, carve) -> shards | false
	  A blade through such a patch: each layer is carved by itself (Reactor/Carve.cut, passed in).
	LayerCuts.cutAgain(job) -> shards | false
	  Reactor/Shards.recut for a piece of several fragments (job.layered): each is cut around the
	  job's points and the results joined by point again.
	LayerCuts.stamp(shards, share)   marks the shards of a patch that lies in one layer
	LayerCuts.use(fragment, shardOf, clip)   gives the Reactor/Shards functions once. clip(template,
	  part, into) is what of the template's box lies inside a part, `into` taking the part to where the
	  template stands (job.place is where the patch stands). A skin's share (share.skin) is its slab
	  clipped to the skin; a patch the skin does not reach has no such layer.
]]

local AXES = { "X", "Y", "Z" }
local THIN = 0.01

local LayerCuts = {}

local fragment = nil
local shardOf = nil
local clip = nil

function LayerCuts.use(fragmentOf, shardFrom, clipTo)
	fragment = fragmentOf
	shardOf = shardFrom
	clip = clipTo
end

local function along(axis, value)
	if axis == "X" then
		return Vector3.new(value, 0, 0)
	elseif axis == "Y" then
		return Vector3.new(0, value, 0)
	end
	return Vector3.new(0, 0, value)
end

function LayerCuts.stamp(shards, share)
	for _, shard in ipairs(shards) do
		shard.layer = share.index
	end
end

local function joined(frame, group, fixed, siteIndex)
	local first = group[1]
	if #group == 1 then
		local shard = shardOf(first.instance, frame, fixed, siteIndex)
		shard.layer = first.layer
		return shard
	end
	local low, high = nil, nil
	for _, member in ipairs(group) do
		local middle = frame:PointToObjectSpace(member.instance.ExtentsCFrame.Position)
		local half = member.instance.ExtentsSize / 2
		local from = middle - half
		local to = middle + half
		if low then
			low = Vector3.new(math.min(low.X, from.X), math.min(low.Y, from.Y), math.min(low.Z, from.Z))
			high = Vector3.new(math.max(high.X, to.X), math.max(high.Y, to.Y), math.max(high.Z, to.Z))
		else
			low, high = from, to
		end
	end
	local box = CFrame.new((low + high) / 2)
	local world = frame * box
	local parts = table.create(#group)
	for position, member in ipairs(group) do
		local template = member.instance
		parts[position] = {
			template = template,
			layer = member.layer,
			standOffset = world:ToObjectSpace(template.CFrame),
			offset = world:ToObjectSpace(template.ExtentsCFrame),
			size = template.ExtentsSize,
		}
	end
	return {
		template = first.instance,
		box = box,
		size = high - low,
		standOffset = parts[1].standOffset,
		fixed = fixed,
		siteIndex = siteIndex,
		layer = first.layer,
		parts = parts,
	}
end

local function gather(bySite, order, entries, layer)
	for _, entry in ipairs(entries) do
		local group = bySite[entry.Index]
		if not group then
			group = {}
			bySite[entry.Index] = group
			table.insert(order, entry.Index)
		end
		table.insert(group, { instance = entry.Instance, layer = layer })
	end
end

local function destroyGroups(bySite, bases)
	for _, group in pairs(bySite) do
		for _, member in ipairs(group) do
			member.instance:Destroy()
		end
	end
	for _, member in ipairs(bases or {}) do
		member.instance:Destroy()
	end
end

local function shardsOf(frame, bySite, order, bases)
	if #order < 2 then
		destroyGroups(bySite, bases)
		return false
	end
	table.sort(order)
	local shards = table.create(#order + 1)
	for _, site in ipairs(order) do
		table.insert(shards, joined(frame, bySite[site], false, site))
	end
	if bases and #bases > 0 then
		table.insert(shards, joined(frame, bases, true, nil))
	end
	return shards
end

local function axisOf(shares)
	local offset = shares[2].offset - shares[1].offset
	for _, axis in ipairs(AXES) do
		if math.abs(offset[axis]) > THIN then
			return axis
		end
	end
	return "Y"
end

local function slabsOf(whole, frame, shares, place)
	local axis = axisOf(shares)
	local slabs = table.create(#shares, false)
	local rest = whole
	for position = 1, #shares - 1 do
		local share = shares[position]
		local border = share.offset[axis] + share.size[axis] / 2
		local halves = fragment(rest, {
			frame:PointToWorldSpace(along(axis, border - 1)),
			frame:PointToWorldSpace(along(axis, border + 1)),
		})
		if rest ~= whole then
			rest:Destroy()
		end
		rest = nil
		if not halves then
			for _, slab in ipairs(slabs) do
				if slab then
					slab:Destroy()
				end
			end
			return nil
		end
		for _, entry in ipairs(halves) do
			entry.Instance.Color = Color3.new(1, 1, 1)
			if entry.Index == 1 then
				slabs[position] = entry.Instance
			else
				rest = entry.Instance
			end
		end
		if not rest then
			break
		end
	end
	if rest then
		slabs[#shares] = rest
	end
	local into = place and frame * place:Inverse() or nil
	for position, share in ipairs(shares) do
		local slab = slabs[position]
		if slab and share.skin then
			slabs[position] = clip(whole, share.skin, into) or false
			slab:Destroy()
		end
	end
	return slabs
end

local function together(sources, points)
	local results = table.create(#sources, false)
	local waiting = coroutine.running()
	local pending = #sources
	local parked = false
	for position, source in ipairs(sources) do
		task.spawn(function()
			if source then
				results[position] = fragment(source, points) or false
			end
			pending -= 1
			if pending == 0 and parked then
				task.spawn(waiting)
			end
		end)
	end
	if pending > 0 then
		parked = true
		coroutine.yield()
	end
	return results
end

function LayerCuts.cut(job, whole, frame, points, split)
	local shares = job.layers
	local slabs = slabsOf(whole, frame, shares, job.place)
	if not slabs then
		return false
	end
	local crustPoint, basePoint = nil, nil
	if split then
		crustPoint = frame:PointToWorldSpace(split.inCrust)
		basePoint = frame:PointToWorldSpace(split.inBase)
	end
	local bySite, order, bases = {}, {}, {}
	local crusts = slabs
	if split then
		local halves = together(slabs, { crustPoint, basePoint })
		crusts = table.create(#shares, false)
		for position, share in ipairs(shares) do
			local slab = slabs[position]
			local halved = halves[position]
			if halved then
				for _, entry in ipairs(halved) do
					if entry.Index == 1 then
						crusts[position] = entry.Instance
					else
						table.insert(bases, { instance = entry.Instance, layer = share.index })
					end
				end
				slab:Destroy()
			else
				crusts[position] = slab
			end
		end
	end
	local rings = together(crusts, points)
	for position, share in ipairs(shares) do
		local crust = crusts[position]
		local fragments = rings[position]
		if fragments and #fragments > 0 then
			gather(bySite, order, fragments, share.index)
			crust:Destroy()
		elseif crust then
			table.insert(bases, { instance = crust, layer = share.index })
		end
	end
	return shardsOf(frame, bySite, order, bases)
end

function LayerCuts.carve(job, frame, carve)
	local shares = job.layers
	local slabs = slabsOf(job.part, frame, shares, job.place)
	if not slabs then
		return false
	end
	local shards = {}
	for position, share in ipairs(shares) do
		local slab = slabs[position]
		if slab then
			local own = table.clone(job)
			own.template = slab
			own.frame = frame
			own.layers = nil
			local carved = carve(own, fragment, shardOf)
			if carved then
				for _, shard in ipairs(carved) do
					shard.layer = share.index
					table.insert(shards, shard)
				end
				slab:Destroy()
			else
				local shard = shardOf(slab, frame, true, nil)
				shard.layer = share.index
				table.insert(shards, shard)
			end
		end
	end
	if #shards == 0 then
		return false
	end
	shards.slash = job.slash
	return shards
end

function LayerCuts.cutAgain(job)
	local frame = job.template.CFrame
	local points = table.create(#job.points)
	for index, offset in ipairs(job.points) do
		points[index] = frame:PointToWorldSpace(offset)
	end
	local templates = table.create(#job.layered)
	for position, part in ipairs(job.layered) do
		templates[position] = part.shard
	end
	local cuts = together(templates, points)
	local bySite, order = {}, {}
	for position, part in ipairs(job.layered) do
		if cuts[position] then
			gather(bySite, order, cuts[position], part.layer)
		end
	end
	return shardsOf(frame, bySite, order, nil)
end

return LayerCuts
