local RS = game:GetService("ReplicatedStorage")

local SkillMaster = require(RS.Modules.Skills.ClientSkillMasterController)




local Combat  = require(RS.Modules.Net.Combat)


Combat.InformClientSkill.listen(function(Data)
	local char = Data.Caster
	if not char then return end 
	if typeof(Data.MovesetName) ~= "string" or  Data.MovesetName ==  ""  or Data.MovesetName == nil then
		task.spawn(SkillMaster.Dispatch, char, Data.SkillName, Data.Info.Phase, Data.Info)
	elseif Data.MovesetName ~= nil and typeof(Data.MovesetName) == "string"  then 
		task.spawn(SkillMaster.DispatchMoveset, char, Data.MovesetName, Data.SkillName, Data.Info)
	end
end)

