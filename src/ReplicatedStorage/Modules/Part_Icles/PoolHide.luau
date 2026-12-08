--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	PoolHide: type-dispatched hide/show for pooled visuals.

	hide: Part / Model / Lightning / Rocks / Rope teleport far away (Trails disabled first to avoid a
	      streak); Beam / PointLight / Highlight / TrailEmitter Enabled=false; ImageLabel Visible=false;
	      Attachment stays put with its Trails and native emitters stopped.
	show: switches Enabled / Visible back on; the caller writes the new spawn CFrame, then
	      PoolHide.restoreTrails restores the Trails.

	The caller's emit setup rewrites Size / CFrame / Color / Transparency on acquire; PoolHide restores
	only a Beam's Color and Transparency.
]]

local FAR_AWAY = Vector3.new(1e9, 1e9, 1e9)
local FAR_CFRAME = CFrame.new(FAR_AWAY)

local PoolHide = {}

local function disableTrails(root)
	if root:IsA("Trail") then
		pcall(function()
			if root:GetAttribute("_pooledTrailEnabled") == nil then
				root:SetAttribute("_pooledTrailEnabled", root.Enabled)
			end
			if root:GetAttribute("_pooledTrailLifetime") == nil then
				root:SetAttribute("_pooledTrailLifetime", root.Lifetime)
			end
			root.Lifetime = 0
			root.Enabled = false
		end)
		return
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("Trail") then
			pcall(function()
				if desc:GetAttribute("_pooledTrailEnabled") == nil then
					desc:SetAttribute("_pooledTrailEnabled", desc.Enabled)
				end
				if desc:GetAttribute("_pooledTrailLifetime") == nil then
					desc:SetAttribute("_pooledTrailLifetime", desc.Lifetime)
				end
				desc.Lifetime = 0
				desc.Enabled = false
			end)
		end
	end
end

local function restoreTrails(root)
	if root:IsA("Trail") then
		pcall(function()
			local priorLife = root:GetAttribute("_pooledTrailLifetime")
			if priorLife ~= nil then root.Lifetime = priorLife end
			root:SetAttribute("_pooledTrailLifetime", nil)
			local prior = root:GetAttribute("_pooledTrailEnabled")
			if prior ~= nil then root.Enabled = prior == true end
			root:SetAttribute("_pooledTrailEnabled", nil)
		end)
		return
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("Trail") then
			pcall(function()
				local priorLife = desc:GetAttribute("_pooledTrailLifetime")
				if priorLife ~= nil then desc.Lifetime = priorLife end
				desc:SetAttribute("_pooledTrailLifetime", nil)
				local prior = desc:GetAttribute("_pooledTrailEnabled")
				if prior ~= nil then desc.Enabled = prior == true end
				desc:SetAttribute("_pooledTrailEnabled", nil)
			end)
		end
	end
end

local CANCEL_GEN_ATTR = "_PartIcleNativeEmitGen"
local DURATION_GEN_ATTR = "_PartIcleNativeDurationGen"
local function cancelNativeDescendants(root)
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("ParticleEmitter") or desc:IsA("Trail") then
			pcall(function()
				local cancelCur = desc:GetAttribute(CANCEL_GEN_ATTR) or 0
				desc:SetAttribute(CANCEL_GEN_ATTR, cancelCur + 1)
				local durCur = desc:GetAttribute(DURATION_GEN_ATTR) or 0
				desc:SetAttribute(DURATION_GEN_ATTR, durCur + 1)
				desc.Enabled = false
			end)
		end
	end
end

function PoolHide.hide(instance, kind)
	if not instance or not instance.Parent then return end

	if kind == "Part" then
		disableTrails(instance)
		cancelNativeDescendants(instance)
		if instance:IsA("BasePart") then
			pcall(function() instance.CFrame = FAR_CFRAME end)
		end

	elseif kind == "Model" or kind == "Lightning" then
		disableTrails(instance)
		cancelNativeDescendants(instance)
		pcall(function() instance:PivotTo(FAR_CFRAME) end)

	elseif kind == "Rocks" or kind == "Rope" then
		disableTrails(instance)
		cancelNativeDescendants(instance)
		for _, chunk in ipairs(instance:GetChildren()) do
			if chunk:IsA("BasePart") then
				pcall(function()
					chunk.Anchored = true
					chunk.CanCollide = false
					chunk.CanTouch = false
					chunk.CFrame = FAR_CFRAME
				end)
			end
		end

	elseif kind == "Beam" then
		pcall(function()
			if instance:GetAttribute("_pooledBeamColor") == nil then
				instance:SetAttribute("_pooledBeamColor", instance.Color)
			end
			if instance:GetAttribute("_pooledBeamTransparency") == nil then
				instance:SetAttribute("_pooledBeamTransparency", instance.Transparency)
			end
			instance.Enabled = false
		end)

	elseif kind == "PointLight" then
		pcall(function() instance.Enabled = false end)

	elseif kind == "Highlight" then
		pcall(function() instance.Enabled = false end)

	elseif kind == "TrailEmitter" then
		pcall(function() instance.Enabled = false end)

	elseif kind == "ImageLabel" then
		pcall(function() instance.Visible = false end)

	elseif kind == "Attachment" then
		disableTrails(instance)
		cancelNativeDescendants(instance)
	end
end

function PoolHide.show(instance, kind)
	if not instance or not instance.Parent then return end
	if kind == "Beam" then
		pcall(function()
			local priorColor = instance:GetAttribute("_pooledBeamColor")
			if priorColor ~= nil then instance.Color = priorColor end
			instance:SetAttribute("_pooledBeamColor", nil)
			local priorTrans = instance:GetAttribute("_pooledBeamTransparency")
			if priorTrans ~= nil then instance.Transparency = priorTrans end
			instance:SetAttribute("_pooledBeamTransparency", nil)
			instance.Enabled = true
		end)
	elseif kind == "PointLight" or kind == "Highlight" or kind == "TrailEmitter" then
		pcall(function() instance.Enabled = true end)
	elseif kind == "ImageLabel" then
		pcall(function() instance.Visible = true end)
	end
end

function PoolHide.restoreTrails(instance, kind)
	if not instance or not instance.Parent then return end
	if kind == "Part" or kind == "Model" or kind == "Attachment" or kind == "Lightning" or kind == "Rocks" or kind == "Rope" then
		restoreTrails(instance)
	end
end

return PoolHide
