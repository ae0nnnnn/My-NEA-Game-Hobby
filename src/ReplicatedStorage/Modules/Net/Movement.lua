local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Packages = RS.Modules.Packages
local ByteNet = require(Packages.ByteNet)

if RunService:IsClient() then
    RS:WaitForChild("BytenetStorage"):WaitForChild("Movement")
end

return ByteNet.defineNamespace("Movement", function()

end)
