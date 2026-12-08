--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	LinkService: standalone CFrame-tracking service. Links arbitrary BaseParts / Models / Attachments
	to any target Instance (BasePart / Model / Attachment / Bone / Camera) with the particle runtime's
	LinkMode dispatch, without spawning particles.

	API:
	  LinkService:Activate()                              start the per-frame tracking loop (idempotent)
	  LinkService:Deactivate()                            stop and clear every link, restoring Anchored
	  LinkService:Link(part1, target, mode, duration)     pin part1's CFrame to target every frame
	  LinkService:Clear(part1)                            stop tracking part1, restore its Anchored
	  LinkService:IsLinked(part1) -> boolean              whether part1 has an active link

	mode: "Weld" | "Follow" | "Pivot" | "WeldWithoutRotation" (unknown -> "Weld").
	duration: optional seconds; nil = infinite. A link auto-clears on expiry or when the target or
	part1 is destroyed.

	Anchored is snapshotted at :Link and forced true so physics does not fight the per-frame CFrame
	writes; it is restored on :Clear or expiry.
]]

local RunService = game:GetService("RunService")
local Constants = require(script.Parent.PartConstants)
local Log = require(script.Parent.Log)

local TICK_EVENT = RunService:IsClient() and RunService.PreRender or RunService.Heartbeat

local LinkService = {}

LinkService._active = false
LinkService._connection = nil
LinkService._links = {}
LinkService._anchorSnapshot = {}
LinkService._warnedNotActive = false

local VALID_MODES = {
	Weld = true,
	Follow = true,
	Pivot = true,
	WeldWithoutRotation = true,
}

local function _readPart1CF(part1)
	if part1:IsA("Model") then
		local ok, cf = pcall(part1.GetPivot, part1)
		if ok and cf then return cf end
		return CFrame.new()
	end
	if part1:IsA("Attachment") then return part1.WorldCFrame end
	return part1.CFrame
end

local function _classifyPart1(part1)
	if part1:IsA("Model") then return "Model" end
	if part1:IsA("Attachment") then return "Attachment" end
	return "Part"
end

function LinkService:_captureAndAnchor(part1)
	if part1:IsA("BasePart") then
		local prior = part1.Anchored
		part1.Anchored = true
		return prior
	end
	if part1:IsA("Model") then
		local snapshot = {}
		for _, desc in ipairs(part1:GetDescendants()) do
			if desc:IsA("BasePart") then
				snapshot[desc] = desc.Anchored
				desc.Anchored = true
			end
		end
		return snapshot
	end
	return nil
end

function LinkService:_restoreAnchor(part1)
	local prior = self._anchorSnapshot[part1]
	self._anchorSnapshot[part1] = nil
	if prior == nil then return end
	if part1:IsA("BasePart") and part1.Parent then
		part1.Anchored = prior
		return
	end
	if part1:IsA("Model") and type(prior) == "table" then
		for desc, priorAnchored in pairs(prior) do
			if desc.Parent then desc.Anchored = priorAnchored end
		end
	end
end

function LinkService:Activate()
	if self._active then return end
	self._active = true
	self._connection = TICK_EVENT:Connect(function(dt)
		self:_tick(dt)
	end)
end

function LinkService:Deactivate()
	if not self._active then return end
	self._active = false
	if self._connection then
		self._connection:Disconnect()
		self._connection = nil
	end
	for part1 in pairs(self._links) do
		self._links[part1] = nil
		self:_restoreAnchor(part1)
	end
end

function LinkService:Link(part1, target, mode, duration)
	if not part1 or not target then return end
	if part1 == target then return end
	if not (part1:IsA("BasePart") or part1:IsA("Model") or part1:IsA("Attachment")) then return end
	if not part1.Parent or not target.Parent then return end
	if not VALID_MODES[mode] then mode = "Weld" end
	if not self._active and not self._warnedNotActive then
		self._warnedNotActive = true
		Log.warn("[Part-Icles LinkService] Link called before Activate(); the link won't update until you call LinkService:Activate(). This warning fires once.")
	end

	local targetCF = Constants.resolveLinkCFrame(target)
	local part1CF = _readPart1CF(part1)

	if self._anchorSnapshot[part1] == nil and not self._links[part1] then
		self._anchorSnapshot[part1] = self:_captureAndAnchor(part1)
	else
		self:_captureAndAnchor(part1)
	end

	self._links[part1] = {
		target = target,
		mode = mode,
		offsetCF = targetCF:ToObjectSpace(part1CF),
		rotation = part1CF.Rotation,
		expiresAt = duration and (os.clock() + duration) or nil,
		partKind = _classifyPart1(part1),
	}
end

function LinkService:Clear(part1)
	if not self._links[part1] then return end
	self._links[part1] = nil
	self:_restoreAnchor(part1)
end

function LinkService:IsLinked(part1)
	return self._links[part1] ~= nil
end

function LinkService:_tick(dt)
	local now = os.clock()
	for part1, entry in pairs(self._links) do
		if not part1.Parent or not entry.target.Parent then
			self:Clear(part1)
		elseif entry.expiresAt and now >= entry.expiresAt then
			self:Clear(part1)
		else
			local targetCF = Constants.resolveLinkCFrame(entry.target)
			local newCF
			if entry.mode == "Weld" then
				newCF = targetCF * entry.offsetCF
			else
				newCF = CFrame.new((targetCF * entry.offsetCF).Position) * entry.rotation
			end
			if entry.partKind == "Model" then
				pcall(function() part1:PivotTo(newCF) end)
			elseif entry.partKind == "Attachment" then
				local parent = part1.Parent
				if parent and parent:IsA("BasePart") then
					part1.CFrame = parent.CFrame:ToObjectSpace(newCF)
				end
			else
				part1.CFrame = newCF
			end
		end
	end
end

return LinkService
