--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte/Field: the picture a Matte's shapes show: planes whose vertex alpha is 0. A ViewportFrame
	draws such a mesh only when a Glass part stands in front of it (the plane itself must be at
	Transparency 0).

	PLANES are unit squares in their own XY plane facing +Z that differ in texture coordinates alone:
	each repeats the picture `span` times (or shows that share of it when span is under 1), centred.
	Matte/View picks one by the size the picture is asked at.

	A game script may not write SurfaceAppearance.ColorMap (Plugin capability), so the texture is
	STORED: a SurfaceAppearance in the Matte item's Folder child MatteField, copied onto a play's
	planes. Without one the planes show their Color. Flipbook frames are SurfaceAppearances named
	1..N in MatteField's child Frames; the user edits the item's folder MatteFlipbooks of numbered
	Decals.

	The MASK is a plane of the same kind in FRONT of the shapes, in AlphaMode Transparency: where its
	texture is opaque the plane is drawn, hiding the shape and leaving the layer empty so the world
	shows; where it is see-through the shape shows. Its still and frames are stored in MatteField's
	child Mask (Still, 1..N); its frames are the item's folder MatteMaskFlipbooks. The texture lies
	over the plane's own colour (AlphaMode Overlay), the BACKING, so transparent image areas show that.

	  Field.NAME, Field.SPANS      stored child's name; every plane's span, ascending (a plane is named by its place)
	  Field.plane(index) -> MeshPart or nil        the loaded plane (never parented); nil while it loads
	  Field.bare(index, name) -> MeshPart or nil   a new untextured plane for a play
	  Field.still(item) -> SurfaceAppearance or nil   the stored still picture
	  Field.BACKING                the colour of a plane that wears a texture
	  Field.frames(item) -> { SurfaceAppearance }  the stored frames, in order
	  Field.flipbookTextures(item, folderName?) -> { string }   texture ids of MatteFlipbooks or that folder, in order
	  Field.store(item, texture) -> boolean        plugin only; "" removes; false when the engine refuses it
	  Field.inStep(item, texture) -> boolean       plugin only: the stored child holds `texture`
	  Field.storeFrames(item, textures) -> boolean / Field.framesInStep(item, textures) -> boolean   plugin only
	  Field.maskStill(item), Field.maskFrames(item)   the stored mask
	  Field.storeMask / maskInStep / storeMaskFrames / maskFramesInStep   as for the picture

	The store functions mutate the LIVE item (its MatteField child); everything else works on copies.
]]

local AssetService = game:GetService("AssetService")

local Field = {}

Field.NAME = "MatteField"
Field.FLIPBOOK = "MatteFlipbooks"
Field.MASK_FLIPBOOK = "MatteMaskFlipbooks"
local FRAMES = "Frames"
local MASK = "Mask"
local STILL = "Still"

local PLANES = {
	{ span = 1 / 16, mesh = "rbxassetid://109697954021705" },
	{ span = 1 / 8, mesh = "rbxassetid://105515425430393" },
	{ span = 1 / 4, mesh = "rbxassetid://133204333374156" },
	{ span = 1 / 2, mesh = "rbxassetid://110201460857748" },
	{ span = 1, mesh = "rbxassetid://95616810785060" },
	{ span = 4, mesh = "rbxassetid://72910309858637" },
	{ span = 16, mesh = "rbxassetid://74445454192363" },
	{ span = 64, mesh = "rbxassetid://92190435164571" },
}
local RETRY_SECONDS = 5
local BACKING = Color3.new(0, 0, 0)
Field.BACKING = BACKING

Field.SPANS = {}
for index, entry in ipairs(PLANES) do
	Field.SPANS[index] = entry.span
end

local function quiet(part)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
end

local function load(entry)
	entry.loading = true
	task.spawn(function()
		local ok, loaded = pcall(function()
			return AssetService:CreateMeshPartAsync(Content.fromUri(entry.mesh))
		end)
		entry.loading = false
		if ok and loaded then
			quiet(loaded)
			entry.plane = loaded
		else
			entry.failedAt = os.clock()
		end
	end)
end

function Field.plane(index)
	local entry = PLANES[index]
	if not entry then
		return nil
	end
	if entry.plane then
		return entry.plane
	end
	if not entry.loading and not (entry.failedAt and os.clock() - entry.failedAt < RETRY_SECONDS) then
		load(entry)
	end
	return nil
end

local function storedAppearance(item)
	local stored = item and item:FindFirstChild(Field.NAME)
	return stored and stored:FindFirstChildOfClass("SurfaceAppearance")
end

function Field.still(item)
	return storedAppearance(item)
end

function Field.bare(index, name)
	local template = Field.plane(index)
	if not template then
		return nil
	end
	local field = template:Clone()
	field.Name = name
	field.Archivable = false
	return field
end

local function numbered(holder, className)
	local found = {}
	for _, child in ipairs(holder:GetChildren()) do
		if child:IsA(className) and tonumber(child.Name) then
			table.insert(found, child)
		end
	end
	table.sort(found, function(first, second)
		return tonumber(first.Name) < tonumber(second.Name)
	end)
	return found
end

function Field.frames(item)
	local stored = item and item:FindFirstChild(Field.NAME)
	local holder = stored and stored:FindFirstChild(FRAMES)
	if not holder then
		return {}
	end
	return numbered(holder, "SurfaceAppearance")
end

local function maskHolder(item)
	local stored = item and item:FindFirstChild(Field.NAME)
	return stored and stored:FindFirstChild(MASK)
end

function Field.maskStill(item)
	local holder = maskHolder(item)
	return holder and holder:FindFirstChild(STILL)
end

function Field.maskFrames(item)
	local holder = maskHolder(item)
	if not holder then
		return {}
	end
	return numbered(holder, "SurfaceAppearance")
end

function Field.flipbookTextures(item, folderName)
	local folder = item:FindFirstChild(folderName or Field.FLIPBOOK)
	local textures = {}
	if folder then
		for _, decal in ipairs(numbered(folder, "Decal")) do
			local texture = decal.Texture
			if string.match(texture, "^%d+$") then
				texture = "rbxassetid://" .. texture
			end
			if texture ~= "" then
				table.insert(textures, texture)
			end
		end
	end
	return textures
end

local function sameTextures(frames, textures)
	if #frames ~= #textures then
		return false
	end
	for index, frame in ipairs(frames) do
		if frame.ColorMap ~= textures[index] then
			return false
		end
	end
	return true
end

function Field.framesInStep(item, textures)
	return sameTextures(Field.frames(item), textures)
end

function Field.maskFramesInStep(item, textures)
	return sameTextures(Field.maskFrames(item), textures)
end

function Field.maskInStep(item, texture)
	local still = Field.maskStill(item)
	if texture == "" then
		return still == nil
	end
	return still ~= nil and still.ColorMap == texture
end

function Field.inStep(item, texture)
	local stored = item:FindFirstChild(Field.NAME)
	if stored and not stored:IsA("Folder") then
		return false
	end
	local appearance = stored and stored:FindFirstChildOfClass("SurfaceAppearance")
	if texture == "" then
		return appearance == nil
	end
	return appearance ~= nil and appearance.ColorMap == texture
end

local function holderOf(item, wanted)
	local stored = item:FindFirstChild(Field.NAME)
	if stored and not stored:IsA("Folder") then
		stored.Parent = nil
		stored = nil
	end
	if not stored and wanted then
		stored = Instance.new("Folder")
		stored.Name = Field.NAME
		stored.Parent = item
	end
	return stored
end

local function tidy(stored)
	if stored and #stored:GetChildren() == 0 then
		stored.Parent = nil
	end
end

local function appearanceOf(texture, existing, masks)
	local appearance = existing or Instance.new("SurfaceAppearance")
	appearance.AlphaMode = masks and Enum.AlphaMode.Transparency or Enum.AlphaMode.Overlay
	local ok = pcall(function()
		appearance.ColorMap = texture
	end)
	if not ok then
		return nil
	end
	return appearance
end

function Field.store(item, texture)
	local stored = holderOf(item, false)
	local existing = stored and stored:FindFirstChildOfClass("SurfaceAppearance")
	if texture == "" then
		if existing then
			existing.Parent = nil
		end
		tidy(stored)
		return true
	end
	local appearance = appearanceOf(texture, existing)
	if not appearance then
		return false
	end
	appearance.Parent = holderOf(item, true)
	return true
end

function Field.storeFrames(item, textures)
	local stored = holderOf(item, false)
	local holder = stored and stored:FindFirstChild(FRAMES)
	if holder then
		holder.Parent = nil
	end
	if #textures == 0 then
		tidy(stored)
		return true
	end
	holder = Instance.new("Folder")
	holder.Name = FRAMES
	for index, texture in ipairs(textures) do
		local appearance = appearanceOf(texture, nil)
		if not appearance then
			holder:Destroy()
			tidy(stored)
			return false
		end
		appearance.Name = tostring(index)
		appearance.Parent = holder
	end
	holder.Parent = holderOf(item, true)
	return true
end

local function maskHolderOf(item, wanted)
	local stored = holderOf(item, wanted)
	local holder = stored and stored:FindFirstChild(MASK)
	if not holder and wanted then
		holder = Instance.new("Folder")
		holder.Name = MASK
		holder.Parent = stored
	end
	return holder
end

local function tidyMask(item)
	local stored = holderOf(item, false)
	local holder = stored and stored:FindFirstChild(MASK)
	tidy(holder)
	tidy(stored)
end

function Field.storeMask(item, texture)
	local existing = Field.maskStill(item)
	if texture == "" then
		if existing then
			existing.Parent = nil
		end
		tidyMask(item)
		return true
	end
	local appearance = appearanceOf(texture, existing, true)
	if not appearance then
		return false
	end
	appearance.Name = STILL
	appearance.Parent = maskHolderOf(item, true)
	return true
end

function Field.storeMaskFrames(item, textures)
	for _, frame in ipairs(Field.maskFrames(item)) do
		frame.Parent = nil
	end
	local made = {}
	for index, texture in ipairs(textures) do
		local appearance = appearanceOf(texture, nil, true)
		if not appearance then
			for _, frame in ipairs(made) do
				frame:Destroy()
			end
			tidyMask(item)
			return false
		end
		appearance.Name = tostring(index)
		table.insert(made, appearance)
	end
	if #made > 0 then
		local holder = maskHolderOf(item, true)
		for _, frame in ipairs(made) do
			frame.Parent = holder
		end
	end
	tidyMask(item)
	return true
end

return Field
