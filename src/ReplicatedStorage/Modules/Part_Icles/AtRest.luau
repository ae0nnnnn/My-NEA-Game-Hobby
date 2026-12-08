--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	AtRest: the native Beams and Lights of a RenderTemplate are off while nothing plays.

	A Beam and a Light ignore the Transparency of the part they sit on, so left on in a hidden
	RenderTemplate they would draw and shine at the source. Transform, and the plugin's Fix for older
	items, turn each off and mark it with ATTRIBUTE; a copy of the RenderTemplate has the marked ones
	on again, and so has the RenderTemplate itself while an Animate play shows it.

	  silence(template)   Transform, Fix: the ones that are on and unmarked go off and are marked
	  silenceHeld(node)   the same for something about to be put into a RenderTemplate
	  needs(template)     true while one is on and unmarked (Migrate/Natives)
	  wakeCopy(copy)      one copied instance: on again when marked (Pool.copyBare)
	  wake(template)      an Animate play starts on the live RenderTemplate: the marked ones on
	  rest(template)      that play is over: the marked ones off
	  applies(template)   true for a BasePart's or Attachment's RenderTemplate

	A marked Beam or Light that is on is left alone by silence and needs (a play or its author turned it
	on). Without a mark a Beam or Light keeps its own Enabled in every copy. A nested transformed item's
	contents are never entered. Only a BasePart's or Attachment's RenderTemplate is silenced; a Model's
	shows its parts at rest, Beams and Lights included.
]]

local EngineAttr = require(script.Parent.EngineAttr)

local AtRest = {}

AtRest.ATTRIBUTE = "_authoredEnabled"

local function isNative(instance)
	return instance:IsA("Beam") or instance:IsA("Light")
end

local function isMarked(instance)
	return instance:GetAttribute(AtRest.ATTRIBUTE) == true
end

local function silenceTree(node)
	if node:GetAttribute("Transformed") then
		return false
	end
	local changed = false
	if isNative(node) and node.Enabled and not isMarked(node) then
		node:SetAttribute(AtRest.ATTRIBUTE, true)
		node.Enabled = false
		changed = true
	end
	for _, child in ipairs(node:GetChildren()) do
		if silenceTree(child) then
			changed = true
		end
	end
	return changed
end

local function treeNeeds(node)
	if node:GetAttribute("Transformed") then
		return false
	end
	if isNative(node) and node.Enabled and not isMarked(node) then
		return true
	end
	for _, child in ipairs(node:GetChildren()) do
		if treeNeeds(child) then
			return true
		end
	end
	return false
end

local function setMarked(node, enabled)
	for _, child in ipairs(node:GetChildren()) do
		if not child:GetAttribute("Transformed") then
			if isNative(child) and isMarked(child) and child.Enabled ~= enabled then
				EngineAttr.writeProp(child, "Enabled", enabled)
			end
			setMarked(child, enabled)
		end
	end
end

function AtRest.applies(template)
	return template ~= nil and (template:IsA("BasePart") or template:IsA("Attachment"))
end

function AtRest.silence(template)
	if not AtRest.applies(template) then
		return false
	end
	local changed = false
	for _, child in ipairs(template:GetChildren()) do
		if silenceTree(child) then
			changed = true
		end
	end
	return changed
end

function AtRest.silenceHeld(node)
	return silenceTree(node)
end

function AtRest.needs(template)
	if not AtRest.applies(template) then
		return false
	end
	for _, child in ipairs(template:GetChildren()) do
		if treeNeeds(child) then
			return true
		end
	end
	return false
end

function AtRest.wakeCopy(copy)
	if isNative(copy) and isMarked(copy) then
		copy.Enabled = true
	end
end

function AtRest.wake(template)
	setMarked(template, true)
end

function AtRest.rest(template)
	setMarked(template, false)
end

return AtRest
