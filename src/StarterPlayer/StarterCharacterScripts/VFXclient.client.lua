

local RS = game:GetService("ReplicatedStorage")


local cam = workspace.CurrentCamera

local CameraShakerModule  = require(RS.Modules.CameraShaker)
local camShake = CameraShakerModule.new(Enum.RenderPriority.Camera.Value, function(shakecf)
	cam.CFrame = cam.CFrame * shakecf
end)

camShake:Start()

-- Stage 1 ByteNet migration: Events.VFX "CustomShake" action → Net/VFX.CustomShake.
local VFX = require(RS.Modules.Net.VFX)

VFX.CustomShake.listen(function(d)
	camShake:ShakeOnce(d.magnitude, d.roughness, d.fadeIn, d.fadeOut)
end)