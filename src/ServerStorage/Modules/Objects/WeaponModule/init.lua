local WeaponModule = {}
local WeaponFolder = script.Weapons

function WeaponModule.WeaponGet(obj,name)
    if not obj or not name or name == "" or name =="..."then return end 
    local TargetModule = require(WeaponFolder[name])
    if not TargetModule then return nil end 
    local WeaponObj = TargetModule.new()
end



return