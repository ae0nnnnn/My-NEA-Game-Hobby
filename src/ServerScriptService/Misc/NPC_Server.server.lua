local SS = game:GetService("ServerStorage")

local SSModules = SS.Modules
local npc = require(SSModules.Objects.npc)

task.wait()
local NPC_Folder = workspace.NPC
for _, NPC in NPC_Folder:GetChildren() do
    if NPC:IsA("Model") and NPC:FindFirstChildOfClass("Humanoid") then
        if not npc.GetNpcFromCharacter(NPC) then
            npc.new(NPC.Name, NPC)
            print("Successfully initialized NPC:", NPC.Name)
        end
    end
end