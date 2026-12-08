--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Refusals: what the engine has said, this session, of the meshes it was asked to cut.

	A mesh that is not a closed solid is refused by every engine solid-modelling call (Fragment,
	Subtract, Intersect, Union: "Non-manifold mesh part"). The refusal takes about half a second
	unless the engine was asked about that mesh in the previous two seconds. So a refusal is kept by
	mesh for the session, and a mesh is asked about ahead of the Force that would cut it
	(Refusals.judge): a part of a refused mesh moves whole at once. A mesh is named by its MeshId or,
	for an EditableMesh part, by that mesh (its copies share it). A plugin cannot read a mesh it does
	not own, so it cannot close one either.

	  Refusals.refused(part) -> boolean     a mesh part whose mesh the engine refused as not solid
	  Refusals.notSolid(reason) -> boolean  whether an engine reason is that refusal
	  Refusals.cut(part)                    the engine cut a part: its mesh is one it cuts
	  Refusals.refuse(part, reason)         a refused cut; kept when the mesh is the reason, and told
	  Refusals.explain(part)                tells why a part to be cut moves whole, if its mesh was refused
	  Refusals.judge(part, fragment, done)
	    Asks the engine, once per mesh a session, whether it cuts a mesh part at all: a cut in two of
	    a copy kept out of the world, by fragment(part, points) -> fragments | nil, reason
	    (Reactor/Shards'). Calls done() when the answer is in, at once for a mesh already asked about
	    or a part that is no mesh part. Returns at once.

	Told: one Log.warn line per mesh (or part without one) a session.
]]

local Log = require(script.Parent.Parent.Log)

local JUDGES = 2
local NOT_SOLID = "manifold"

local Refusals = {}

local verdicts = {}
local cutMeshes = setmetatable({}, { __mode = "k" })
local told = {}
local waiting = {}
local judges = 0

local function contentObject(part)
	return part.MeshContent.Object
end

local function meshOf(part)
	if not part:IsA("MeshPart") then
		return nil
	end
	local id = part.MeshId
	if id ~= nil and id ~= "" then
		return id
	end
	local ok, object = pcall(contentObject, part)
	if ok then
		return object
	end
	return nil
end

local function notSolid(reason)
	return string.find(reason, NOT_SOLID, 1, true) ~= nil
end
Refusals.notSolid = notSolid

local function verdictOf(mesh)
	return verdicts[mesh] or (cutMeshes[mesh] and true) or nil
end

local function tell(part, reason)
	local key = meshOf(part) or ("part:" .. part:GetFullName())
	if told[key] then
		return
	end
	told[key] = true
	local hint = ""
	if notSolid(reason) then
		hint = " A mesh must be a closed solid to be cut."
	end
	Log.warn(string.format("[Part-Icles] Reactor: the engine will not cut %s (%s), so it moves whole.%s", part:GetFullName(), reason, hint))
end

local function settle(mesh, verdict)
	local before = verdictOf(mesh)
	if type(before) == "string" then
		return
	end
	if verdict == true and type(mesh) ~= "string" then
		verdicts[mesh] = nil
		cutMeshes[mesh] = true
	else
		verdicts[mesh] = verdict
	end
	if type(before) == "table" then
		for _, done in ipairs(before) do
			done()
		end
	end
end

function Refusals.refused(part)
	local mesh = meshOf(part)
	return mesh ~= nil and type(verdictOf(mesh)) == "string"
end

function Refusals.cut(part)
	local mesh = meshOf(part)
	if mesh then
		settle(mesh, true)
	end
end

function Refusals.refuse(part, reason)
	local mesh = meshOf(part)
	if mesh and notSolid(reason) then
		settle(mesh, reason)
	end
	tell(part, reason)
end

function Refusals.explain(part)
	local mesh = meshOf(part)
	local reason = mesh and verdictOf(mesh)
	if type(reason) == "string" then
		tell(part, reason)
	end
end

local function judgeWaiting(fragment)
	while #waiting > 0 do
		local part = table.remove(waiting, 1)
		local mesh = meshOf(part)
		local copy = Instance.fromExisting(part)
		copy.Archivable = true
		copy.Anchored = true
		local frame = copy.CFrame
		local reach = copy.Size / 4
		local fragments, reason = fragment(copy, { frame:PointToWorldSpace(reach), frame:PointToWorldSpace(-reach) })
		copy:Destroy()
		for _, entry in ipairs(fragments or {}) do
			entry.Instance:Destroy()
		end
		if mesh then
			if reason and notSolid(reason) then
				settle(mesh, reason)
			else
				settle(mesh, true)
			end
		end
	end
	judges -= 1
end

function Refusals.judge(part, fragment, done)
	local mesh = meshOf(part)
	local verdict = nil
	if mesh then
		verdict = verdictOf(mesh)
	end
	if type(verdict) == "table" then
		if done then
			table.insert(verdict, done)
		end
		return
	end
	if not mesh or verdict ~= nil then
		if done then
			done()
		end
		return
	end
	verdicts[mesh] = { done }
	table.insert(waiting, part)
	if judges < JUDGES then
		judges += 1
		task.spawn(judgeWaiting, fragment)
	end
end

return Refusals
