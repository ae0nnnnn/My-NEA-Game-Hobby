--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	VisualHost  -  the one place that decides where runtime visuals live.
	Root = workspace.CurrentCamera: Team Create never replicates Camera descendants, so emitted
	clones, pooled clones, previews, screen effects and the distortion canvas stay local to the
	emitting user. A game server has a camera too and nothing under it reaches any player, so
	on a server the root is workspace.Terrain, which replicates; the same without a camera.
	Folders are re-parented, never recreated, when Studio swaps the camera, so live pData
	references stay valid. Anything parented elsewhere is user intent (EmitParent) or an engine
	constraint (Atmosphere renders only under Lighting).
	Carriers: invisible anchored Parts that mirror a user BasePart's CFrame every frame, so
	Attachment / Light visuals keep parent-relative motion without replicating.
	Engine.step calls VisualHost.tick() before any particle update.
	World carrier: one such Part at the world origin, for an Attachment visual whose source has
	no part above it. An Attachment is placed from its nearest ancestor with a place of its own,
	and the Camera is one: an Attachment put straight into a folder under the Camera rides the
	camera. No Attachment visual is ever parented to a runtime folder itself.
	Edit audio host: Studio plays a plugin's Sounds in edit mode only under a DockWidgetPluginGui.
	The plugin registers one (init.server.lua); games never do, so their Sounds stay positional.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local VisualHost = {}

local LEGACY_ROOT = workspace.Terrain
local FOLDER_NAMES = { live = "EmittedPartsUsingPart_icle", pool = "Part_IclesPooled", preview = "MotionPreview" }

local _folders = {}
local _cameraConn = nil
local _carriers = {}
local _worldCarrier = nil
local _editAudioHost = nil

local function isServerOnly()
	return RunService:IsServer() and not RunService:IsClient()
end

function VisualHost.root()
	if isServerOnly() then return LEGACY_ROOT end
	local cam = workspace.CurrentCamera
	if cam then return cam end
	return LEGACY_ROOT
end

function VisualHost.screenEffectParent(kind)
	if kind == "Atmosphere" or isServerOnly() then return Lighting end
	return workspace.CurrentCamera or Lighting
end

local function watchCamera()
	if _cameraConn then return end
	_cameraConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		VisualHost.rehome()
	end)
end

function VisualHost.rehome()
	local root = VisualHost.root()
	for key, folder in pairs(_folders) do
		if folder.Parent == nil then
			_folders[key] = nil
		elseif folder.Parent ~= root then
			pcall(function() folder.Parent = root end)
		end
	end
end

local function ensureFolder(key)
	local folder = _folders[key]
	if folder and folder.Parent then return folder end
	local name = FOLDER_NAMES[key]
	local root = VisualHost.root()
	folder = root:FindFirstChild(name) or LEGACY_ROOT:FindFirstChild(name)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = name
		folder.Archivable = false
	end
	if folder.Parent ~= root then
		pcall(function() folder.Parent = root end)
	end
	_folders[key] = folder
	watchCamera()
	return folder
end

function VisualHost.getFolder()
	return ensureFolder("live")
end

function VisualHost.getPoolFolder()
	return ensureFolder("pool")
end

function VisualHost.getPreviewFolder()
	return ensureFolder("preview")
end

function VisualHost.getCanvasParent()
	watchCamera()
	return VisualHost.root()
end

function VisualHost.setEditAudioHost(host)
	_editAudioHost = host
end

function VisualHost.getEditAudioHost()
	if _editAudioHost and _editAudioHost.Parent then
		return _editAudioHost
	end
	return nil
end

local function anchorCFrame(anchor)
	if anchor:IsA("Attachment") then return anchor.WorldCFrame end
	return anchor.CFrame
end

function VisualHost.newCarrier(name, size, frame, folder)
	local carrier = Instance.new("Part")
	carrier.Name = name
	carrier.Anchored = true
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.CanTouch = false
	carrier.CastShadow = false
	carrier.Transparency = 1
	carrier.Size = size
	carrier.CFrame = frame
	carrier.Archivable = false
	carrier:SetAttribute("_PartIcleEmit", true)
	carrier.Parent = folder
	return carrier
end

function VisualHost.acquireCarrier(anchor, frame)
	local size = anchor:IsA("BasePart") and anchor.Size or Vector3.new(1, 1, 1)
	local carrier = VisualHost.newCarrier("_Carrier", size, frame or anchorCFrame(anchor), VisualHost.getFolder())
	if not frame then
		_carriers[carrier] = anchor
	end
	return carrier
end

function VisualHost.worldCarrier()
	local folder = VisualHost.getFolder()
	if _worldCarrier and _worldCarrier.Parent == folder then
		return _worldCarrier
	end
	_worldCarrier = VisualHost.newCarrier("_WorldCarrier", Vector3.new(1, 1, 1), CFrame.new(), folder)
	return _worldCarrier
end

function VisualHost.releaseCarrier(carrier)
	if not carrier then return end
	_carriers[carrier] = nil
	pcall(function() carrier:Destroy() end)
end

function VisualHost.tick()
	if next(_carriers) == nil then return end
	for carrier, anchor in pairs(_carriers) do
		if carrier.Parent == nil then
			_carriers[carrier] = nil
		elseif anchor.Parent ~= nil then
			carrier.CFrame = anchorCFrame(anchor)
		end
	end
end

function VisualHost.reset()
	if _cameraConn then
		_cameraConn:Disconnect()
		_cameraConn = nil
	end
	for carrier in pairs(_carriers) do
		pcall(function() carrier:Destroy() end)
	end
	table.clear(_carriers)
	_worldCarrier = nil
	for key, folder in pairs(_folders) do
		if folder.Parent then pcall(function() folder:Destroy() end) end
		_folders[key] = nil
	end
	for _, name in pairs(FOLDER_NAMES) do
		local stale = LEGACY_ROOT:FindFirstChild(name)
		if stale then pcall(function() stale:Destroy() end) end
	end
end

return VisualHost
