--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Pool: emission-driven object pool for emitted particle visuals.
	Per-source LIFO with a hard cap (rate*TTL*1.25 + 8), oldest-first eviction when full, and TTL eviction.
	Entries are invalidated by generation (`_PoolGen`, bumped by TypeRegistry.write). Animate mode
	skips pooling (the visual is the live source).
]]

local PoolHide = require(script.Parent.PoolHide)
local VisualHost = require(script.Parent.VisualHost)
local AtRest = require(script.Parent.AtRest)
local Log = require(script.Parent.Log)
local InstanceMap = require(script.Parent.InstanceMap)

local Pool = {}

local function _getPoolFolder()
	return VisualHost.getPoolFolder()
end

Pool._pools = {}
Pool._totalSize = 0
Pool._lastSweepAt = 0
Pool._lastReportAt = 0
Pool._releaseGen = setmetatable({}, {__mode = "k"})

Pool.MAX_POOL_TOTAL = 2048
Pool.TTL = 5
Pool.SWEEP_INTERVAL = 2
Pool.REPORT_INTERVAL = 0
Pool.MIN_CAP = 8
Pool.CAP_SAFETY = 1.25

local function estimateCap(rate)
	local r = math.max(rate or 0, 0)
	return math.ceil(r * Pool.TTL * Pool.CAP_SAFETY) + Pool.MIN_CAP
end

local function getOrInitPool(source)
	local p = Pool._pools[source]
	if p then return p end
	p = {
		entries = {},
		gen = source:GetAttribute("_PoolGen") or 0,
		cap = Pool.MIN_CAP,
		peakSize = 0,
		hits = 0, misses = 0, evictions = 0,
	}
	Pool._pools[source] = p
	return p
end

function Pool.dropCloneMap(instance)
	if instance then Pool._cloneMaps:set(instance, nil) end
end

function Pool.cloneMapOf(copy)
	return Pool._cloneMaps:get(copy)
end

local function destroyEntry(entry)
	if entry and entry.instance then
		Pool.dropCloneMap(entry.instance)
		pcall(function() entry.instance:Destroy() end)
	end
end

local function discardAllEntries(pool)
	for i = 1, #pool.entries do destroyEntry(pool.entries[i]) end
	Pool._totalSize = math.max(0, Pool._totalSize - #pool.entries)
	pool.entries = {}
end

function Pool.acquire(source, kind)
	if not source then return nil end
	local pool = getOrInitPool(source)
	local sourceGen = source:GetAttribute("_PoolGen") or 0
	if sourceGen ~= pool.gen then
		discardAllEntries(pool)
		pool.gen = sourceGen
	end
	while #pool.entries > 0 do
		local entry = table.remove(pool.entries)
		Pool._totalSize = math.max(0, Pool._totalSize - 1)
		local inst = entry.instance
		if inst and inst.Parent then
			PoolHide.show(inst, kind)
			pool.hits += 1
			return inst
		end
	end
	pool.misses += 1
	return nil
end

function Pool.release(instance, source, kind, rate)
	if not instance or not source then return end
	if not instance.Parent then return end
	local pool = getOrInitPool(source)
	if rate then pool.cap = estimateCap(rate) end
	if Pool._totalSize >= Pool.MAX_POOL_TOTAL then
		Pool.dropCloneMap(instance)
		pcall(function() instance:Destroy() end)
		return
	end
	while #pool.entries >= pool.cap do
		local oldest = table.remove(pool.entries, 1)
		Pool._totalSize = math.max(0, Pool._totalSize - 1)
		destroyEntry(oldest)
		pool.evictions += 1
	end
	PoolHide.hide(instance, kind)
	Pool._releaseGen[instance] = (Pool._releaseGen[instance] or 0) + 1
	pcall(function() instance.Parent = _getPoolFolder() end)
	pool.entries[#pool.entries + 1] = { instance = instance, pooledAt = os.clock() }
	Pool._totalSize += 1
	if #pool.entries > pool.peakSize then pool.peakSize = #pool.entries end
end

function Pool.linkGen(instance)
	return Pool._releaseGen[instance] or 0
end

function Pool.tickSweep(now)
	if (now - Pool._lastSweepAt) < Pool.SWEEP_INTERVAL then return end
	Pool._lastSweepAt = now
	local budget = 64
	local toDrop = nil
	for source, pool in pairs(Pool._pools) do
		local i = 1
		while i <= #pool.entries and budget > 0 do
			local entry = pool.entries[i]
			local inst = entry.instance
			local stale = (now - entry.pooledAt) > Pool.TTL or not inst or not inst.Parent
			if stale then
				destroyEntry(entry)
				local n = #pool.entries
				if i < n then pool.entries[i] = pool.entries[n] end
				pool.entries[n] = nil
				Pool._totalSize = math.max(0, Pool._totalSize - 1)
				pool.evictions += 1
				budget -= 1
			else
				i += 1
			end
		end
		if #pool.entries == 0 and (not source or not source.Parent) then
			toDrop = toDrop or {}
			toDrop[#toDrop + 1] = source
		end
	end
	if toDrop then
		for _, source in ipairs(toDrop) do
			Pool._pools[source] = nil
		end
	end
end

function Pool.bumpGen(source)
	if not source then return end
	local cur = source:GetAttribute("_PoolGen") or 0
	pcall(function() source:SetAttribute("_PoolGen", cur + 1) end)
end

function Pool.flushSource(source)
	local pool = Pool._pools[source]
	if not pool then return end
	discardAllEntries(pool)
	Pool._pools[source] = nil
end

function Pool.flushAll()
	for _, pool in pairs(Pool._pools) do
		discardAllEntries(pool)
	end
	Pool._pools = {}
	Pool._totalSize = 0
	Pool._cloneMaps:clear()
end

function Pool.tickReport(now)
	if Pool.REPORT_INTERVAL <= 0 then return end
	if (now - Pool._lastReportAt) < Pool.REPORT_INTERVAL then return end
	Pool._lastReportAt = now
	local poolCount, totalEntries, totalHits, totalMisses, totalEvictions, peakAcross = 0, 0, 0, 0, 0, 0
	for _ in pairs(Pool._pools) do poolCount += 1 end
	for _, pool in pairs(Pool._pools) do
		totalEntries += #pool.entries
		totalHits += pool.hits
		totalMisses += pool.misses
		totalEvictions += pool.evictions
		if pool.peakSize > peakAcross then peakAcross = pool.peakSize end
	end
	local hitRate = (totalHits + totalMisses) > 0 and (totalHits / (totalHits + totalMisses) * 100) or 0
	Log.print(string.format(
		"[Part-Icles Pool] sources=%d entries=%d/%d peak=%d hits=%d misses=%d (%.1f%% hit) evictions=%d",
		poolCount, totalEntries, Pool.MAX_POOL_TOTAL, peakAcross, totalHits, totalMisses, hitRate, totalEvictions
	))
end

function Pool.acquireOrClone(rt, kind, pooled)
	local inst
	if pooled == false then
		inst = rt:Clone()
	else
		inst = Pool.acquire(rt, kind) or rt:Clone()
	end
	inst:SetAttribute("_PartIcleEmit", true)
	return inst
end

local END_PROPERTIES = { "Attachment0", "Attachment1" }

local lateEnds = setmetatable({}, { __mode = "k" })

local function copyBare(source, map, isRoot)
	map = map or {}
	local bare = Instance.fromExisting(source)
	AtRest.wakeCopy(bare)
	map[source] = bare
	for _, child in ipairs(source:GetChildren()) do
		if not child:GetAttribute("Transformed") and not child:GetAttribute("_PartIcleEmit") then
			copyBare(child, map, false).Parent = bare
		end
	end
	if isRoot == nil or isRoot then
		local late = nil
		for src, clone in pairs(map) do
			if src:IsA("Trail") or src:IsA("Beam") then
				for _, property in ipairs(END_PROPERTIES) do
					local authored = src[property]
					if authored and map[authored] then
						clone[property] = map[authored]
					elseif authored and authored:GetAttribute("Transformed") then
						late = late or {}
						table.insert(late, { clone = clone, property = property, source = authored })
					end
				end
			elseif src:IsA("Model") and src.PrimaryPart then
				clone.PrimaryPart = map[src.PrimaryPart]
			end
		end
		lateEnds[map] = late
	end
	return bare, map
end
Pool.copyBare = copyBare

function Pool.registerEmitted(map, source, visual)
	rawset(map, source, visual)
	local late = lateEnds[map]
	if not late then return end
	for _, entry in ipairs(late) do
		if entry.source == source then entry.clone[entry.property] = visual end
	end
end

local function resetLateEnds(map)
	local late = lateEnds[map]
	if not late then return end
	for _, entry in ipairs(late) do
		entry.clone[entry.property] = entry.source
		rawset(map, entry.source, nil)
	end
end

Pool._cloneMaps = InstanceMap.new()

function Pool.acquireOrCopyBare(rt, kind, pooled)
	local inst, map
	if pooled == false then
		inst, map = copyBare(rt)
	else
		inst = Pool.acquire(rt, kind)
		if inst then
			map = Pool._cloneMaps:get(inst)
			if map then resetLateEnds(map) end
		else
			inst, map = copyBare(rt)
		end
	end
	if map then Pool._cloneMaps:set(inst, map) end
	inst:SetAttribute("_PartIcleEmit", true)
	return inst
end

function Pool.restoreTrails(instance, kind)
	task.delay(0, function()
		if not instance or not instance.Parent then return end
		PoolHide.restoreTrails(instance, kind)
	end)
end

function Pool.tick(now)
	Pool.tickSweep(now)
	Pool.tickReport(now)
end

function Pool.stats()
	local out = { totalSize = Pool._totalSize, sources = {} }
	for source, pool in pairs(Pool._pools) do
		out.sources[source] = {
			size = #pool.entries, peakSize = pool.peakSize, cap = pool.cap, gen = pool.gen,
			hits = pool.hits, misses = pool.misses, evictions = pool.evictions,
		}
	end
	return out
end

return Pool
