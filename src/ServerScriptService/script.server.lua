
-- Pack debug: flank orbit blue parts + leader path spheres (SmallFry.Visualize=true) — disabled for solo debugging
_G.DEBUG_PACK_VISUALIZE = false

local ServerStorage = game:GetService("ServerStorage")
local npc = require(ServerStorage.Modules.Objects.npc)


local pain = npc.new("TestNPC") -- SmallFry (solo for regen/casting tests; uncomment tier lineup below when done)
-- local elite = npc.new("TestNPC2") -- Elite
-- local boss = npc.new("Asmondaios") -- Boss

-- Spread them so they don't stack on the same spawn point.
-- pcall(function()
-- 	if elite and elite.Character then
-- 		elite.Character.HumanoidRootPart.CFrame += Vector3.new(10, 0, 0)
-- 	end
-- 	if boss and boss.Character then
-- 		boss.Character.HumanoidRootPart.CFrame += Vector3.new(20, 0, 0)
-- 	end
-- end)
-- DEBUG solo: pack disabled for debugging so you don't get jumped (re-enable below when done)
-- local HRP = pain.Character.HumanoidRootPart
-- local debugSpawnCFrame = HRP.CFrame + Vector3.new(15, 0, 0)
-- local debugBanditPackMembers = npc.newGroup("BanditGroup", debugSpawnCFrame)
-- local packGroupNameForDebug = debugBanditPackMembers[1]:GetGroupName()
-- if packGroupNameForDebug then
-- 	pain:AssignGroup(packGroupNameForDebug, "Subordinate")
-- 	print("DEBUG added pain to pack", packGroupNameForDebug)
-- end
-- print("DEBUG spawned BanditGroup pack with", #debugBanditPackMembers + 1, "members (pain included) at", debugSpawnCFrame)
-- for _, packMemberNpc in ipairs(debugBanditPackMembers) do
-- 	packMemberNpc:Start()
-- end
if pain then pain:Start() end
local hum = pain.Character:FindFirstChild("Humanoid") :: Humanoid
hum.Health = 2600
-- if elite then elite:Start() end
-- if boss then boss:Start() end
print("DEBUG solo SmallFry spawned (tier lineup commented out for regen tests)")





