--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

-- TexturePin: keeps texture assets resident in GPU memory so they do not redecode on first use.
-- A 1x1 ImageLabel at ImageTransparency=0.99 in a hidden ScreenGui keeps the asset decoded (fully
-- transparent images get evicted). Owner-counted: a pin survives until its last owner releases.

local ContentProvider = game:GetService("ContentProvider")
local GuiHost = require(script.Parent.GuiHost)
local TextureProps = require(script.Parent.TextureProps)

local TexturePin = {}

local _gui = nil
local _pinned = {}
local _ownersOf = {}
local _assetsByOwner = {}
local _ANON = newproxy()

local function ensureGui()
	if _gui and _gui.Parent then return _gui end
	local host = GuiHost.resolveContainer()
	if not host then return nil end
	_gui = Instance.new("ScreenGui")
	_gui.Name = "PartIclesTexturePin"
	_gui.Archivable = false
	_gui.DisplayOrder = -999
	_gui.IgnoreGuiInset = true
	_gui.ResetOnSpawn = false
	_gui.Parent = host
	return _gui
end

local function _resolveAssetId(entry)
	if typeof(entry) == "string" then return entry ~= "" and entry or nil end
	if typeof(entry) ~= "Instance" or entry:IsA("SurfaceAppearance") then return nil end
	local textures = TextureProps.of(entry)
	return textures[1] and textures[1].content or nil
end

local function _appendAssetIds(entry, list)
	for _, texture in ipairs(TextureProps.of(entry)) do
		table.insert(list, texture.content)
	end
end

function TexturePin.pin(input, owner)
	if not input then return end
	owner = owner or _ANON
	local items = (type(input) == "table") and input or { input }
	local newPins = {}
	for _, entry in ipairs(items) do
		local assetId = _resolveAssetId(entry)
		if assetId then
			if not _pinned[assetId] then
				local gui = ensureGui()
				if not gui then break end
				local img = Instance.new("ImageLabel")
				img.Name = "Pin"; img.Image = assetId
				img.Size = UDim2.fromOffset(1, 1); img.Position = UDim2.fromOffset(0, 0)
				img.BackgroundTransparency = 1; img.ImageTransparency = 0.99
				img.BorderSizePixel = 0; img.ZIndex = 1
				img.Parent = gui
				_pinned[assetId] = img
				table.insert(newPins, img)
			end
			local owners = _ownersOf[assetId]; if not owners then owners = {}; _ownersOf[assetId] = owners end
			owners[owner] = true
			local assets = _assetsByOwner[owner]; if not assets then assets = {}; _assetsByOwner[owner] = assets end
			assets[assetId] = true
		end
	end
	if #newPins > 0 then task.spawn(function() pcall(ContentProvider.PreloadAsync, ContentProvider, newPins) end) end
end

function TexturePin.pinSubtree(root)
	if not root then return end
	local ids = {}
	_appendAssetIds(root, ids)
	local ok, descendants = pcall(root.GetDescendants, root)
	if ok then
		for _, d in ipairs(descendants) do _appendAssetIds(d, ids) end
	end
	if #ids > 0 then TexturePin.pin(ids, root) end
end

function TexturePin.isPinned(assetId) return _pinned[assetId] ~= nil end

function TexturePin.count()
	local n = 0; for _ in pairs(_pinned) do n += 1 end; return n
end

function TexturePin.unpin(input, owner)
	if not input then return end
	owner = owner or _ANON
	local items = (type(input) == "table") and input or { input }
	for _, entry in ipairs(items) do
		local assetId = _resolveAssetId(entry)
		if assetId and _pinned[assetId] then
			local owners = _ownersOf[assetId]
			if owners then owners[owner] = nil end
			local assets = _assetsByOwner[owner]
			if assets then assets[assetId] = nil end
			local anyOwner = false; if owners then for _ in pairs(owners) do anyOwner = true; break end end
			if not anyOwner then
				pcall(_pinned[assetId].Destroy, _pinned[assetId])
				_pinned[assetId] = nil; _ownersOf[assetId] = nil
			end
		end
	end
end

function TexturePin.releaseOwner(owner)
	if not owner then return end
	local assets = _assetsByOwner[owner]; if not assets then return end
	for assetId in pairs(assets) do
		local owners = _ownersOf[assetId]
		if owners then owners[owner] = nil end
		local anyOwner = false; if owners then for _ in pairs(owners) do anyOwner = true; break end end
		if not anyOwner and _pinned[assetId] then
			pcall(_pinned[assetId].Destroy, _pinned[assetId])
			_pinned[assetId] = nil; _ownersOf[assetId] = nil
		end
	end
	_assetsByOwner[owner] = nil
end

function TexturePin.unpinSubtree(root)
	if not root then return end
	local ids = {}
	_appendAssetIds(root, ids)
	local ok, descendants = pcall(root.GetDescendants, root)
	if ok then
		for _, d in ipairs(descendants) do _appendAssetIds(d, ids) end
	end
	if #ids > 0 then TexturePin.unpin(ids, root) end
end

function TexturePin.clear()
	_pinned = {}; _ownersOf = {}; _assetsByOwner = {}
	if _gui then pcall(_gui.Destroy, _gui); _gui = nil end
end

return TexturePin
