local WeaponModule = {}
local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules
local ServerTypes = require(SSModules.ServerTypes)
local WeaponFolder = script.Weapons





function WeaponModule.Resolve(name: string)
	local specificModule = require(WeaponFolder[name])

	if specificModule and specificModule.new then
		return specificModule
	end
	return specificModule
end

function WeaponModule.ApplyConfig(self, Config)
	for key, value in Config do
		if type(value) == "table" then
			self[key] = table.clone(value)
		else
			self[key] = value
		end
	end
	return self
end



function WeaponModule.WeaponGet(obj: ServerTypes.NPC | ServerTypes.PLR, name: string, entry: ServerTypes.WeaponEntry?)
	if not obj or not name or name == "" or name == "..." then return nil end

	local resolvedEntry = entry or WeaponModule.DefaultEntry(obj, name)
	if not resolvedEntry then return nil end

	local TargetModule = WeaponModule.Resolve(name)
	if not TargetModule then return nil end

	return TargetModule.new(resolvedEntry)
end

function WeaponModule.DefaultEntry(obj: ServerTypes.NPC | ServerTypes.PLR, name: string): ServerTypes.WeaponEntry?
	local plrData = (obj :: ServerTypes.PLR).Data
	if not plrData then
		return { Name = name, WeaponLevel = 1 }
	end

	local liveEntry = plrData.Resonator
	if liveEntry and liveEntry.Name == name then
		return liveEntry
	end

	local vessel = plrData.VesselInfo
	if vessel then
		local element = (obj :: ServerTypes.PLR).Element
		local elementData = element and element.Data
		if elementData then
			local mode1Name = vessel.WeaponMod or elementData.Mode1Weapon
			if name == mode1Name or name == elementData.Mode2Weapon then
				return { Name = name, WeaponLevel = vessel.WeaponLevel or 1 }
			end
		end
	end

	return { Name = name, WeaponLevel = 1 }
end


return WeaponModule