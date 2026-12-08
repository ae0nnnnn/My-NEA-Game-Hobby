--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	TextureProps: which property of a class holds a texture (a content id). TexturePin pins them and
	the plugin's Import Selected reads them (TextureImport). Requires nothing.
	  TextureProps.SELECTOR                       a QueryDescendants selector naming every holder class
	  TextureProps.holds(instance) -> bool        whether its class holds a texture
	  TextureProps.of(instance) -> { { property, content, primary } }   the textures it holds, empty ones
	                                              left out; `primary` for its class's main one (a
	                                              SurfaceAppearance's ColorMap)
	A class is matched by its exact ClassName (one lookup, no IsA chain): a Texture is listed beside
	the Decal it derives from.
]]

local TextureProps = {}

local BY_CLASS = {
	Decal = { "Texture" },
	Texture = { "Texture" },
	ParticleEmitter = { "Texture" },
	Beam = { "Texture" },
	Trail = { "Texture" },
	ImageLabel = { "Image" },
	ImageButton = { "Image" },
	SpecialMesh = { "TextureId" },
	MeshPart = { "TextureID" },
	SurfaceAppearance = { "ColorMap", "NormalMap", "MetalnessMap", "RoughnessMap" },
}
local GUARDED = { SurfaceAppearance = true }

local classes = {}
for className in pairs(BY_CLASS) do
	table.insert(classes, className)
end
table.sort(classes)
TextureProps.SELECTOR = table.concat(classes, ", ")

function TextureProps.holds(instance)
	return BY_CLASS[instance.ClassName] ~= nil
end

function TextureProps.of(instance)
	local properties = BY_CLASS[instance.ClassName]
	local out = {}
	if not properties then
		return out
	end
	local guarded = GUARDED[instance.ClassName]
	for index, property in ipairs(properties) do
		local content
		if guarded then
			local ok, value = pcall(function()
				return instance[property]
			end)
			content = if ok then value else nil
		else
			content = instance[property]
		end
		if type(content) == "string" and content ~= "" then
			table.insert(out, { property = property, content = content, primary = index == 1 })
		end
	end
	return out
end

return TextureProps
