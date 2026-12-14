local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Packages = RS.Modules.Packages
local ByteNet = require(Packages.ByteNet)

if RunService:IsClient() then
    RS:WaitForChild("BytenetStorage"):WaitForChild("Combat")
end

return ByteNet.defineNamespace("Combat", function()
    return { 
        InformClientSkill = ByteNet.definePacket({ -- THe strcuture of this could be chnaged once more skills require more things
            value = ByteNet.struct({
                Caster = ByteNet.inst,
                MovesetName = ByteNet.optional(ByteNet.string),
                SkillName = ByteNet.string,
                Info = ByteNet.struct({
                    Phase = ByteNet.optional(ByteNet.string),
                    EnemyChar = ByteNet.optional(ByteNet.inst),
                    Kind = ByteNet.optional(ByteNet.string),
                    Extras = ByteNet.optional(ByteNet.map(ByteNet.string, ByteNet.unknown)),
                })


            }),
        }),

        RequestSkill = ByteNet.definePacket({
            value = ByteNet.struct({
                Name  = ByteNet.string
            }),
        }),

        Swing = ByteNet.definePacket({
            value = ByteNet.struct({
                char = ByteNet.inst,
                weaponTarget = ByteNet.optional(ByteNet.string),
            }),
        }),

        AttackIndicator = ByteNet.definePacket({
            value = ByteNet.struct({
                char = ByteNet.inst,
                cframe = ByteNet.cframe,
                weaponTarget = ByteNet.optional(ByteNet.string),
                type = ByteNet.string,
            }),
        }),
    }
end)