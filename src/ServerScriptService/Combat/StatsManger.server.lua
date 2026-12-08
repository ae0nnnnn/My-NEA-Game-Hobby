local RS = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local PLRModule = require(ServerStorage.Modules.Objects.plr)
local StatFormulas = require(RS.Modules.Other.StatFormulas)

local Events = RS.Events
local StatsEvent = Events.StatsEvent


--- Player stats initialization has been moved to the my custom PLR object .new function

StatsEvent.OnServerEvent:Connect(function(plr, action, Stat)
	local char = plr.Character
	local PLR = PLRModule.GetPLRFromPlayer(plr)
	if not PLR then return end

	local Stat_EXP = PLR.Data.AttributeExp[Stat]
	local StatPoints = PLR.Data.STAT_POINTS[Stat]
	local Totalpoints = 0

	for _, v in pairs(PLR.Data.STAT_POINTS) do
		Totalpoints += v
	end

	if StatPoints >= 99 or Totalpoints >= 350 then
		return
	end

	if action == "Train_Item" then
		local EXP = PLR.Data.GeneralExp
		local EXP_Cost = EXP * 0.15
		Stat_EXP = Stat_EXP + EXP_Cost
		PLR.Data.GeneralExp = EXP - EXP_Cost
		PLR.Data.AttributeExp[Stat] = Stat_EXP

		local Required_EXP = StatFormulas.RequiredEXP(StatPoints)

		if Stat_EXP >= Required_EXP then
			PLR.Data.AttributeExp[Stat] = Stat_EXP - Required_EXP
			PLR:IncreaseStat(Stat, 1)
		end
	end

	if action == "Train_Free" and PLR.Data.FreePoints > 0 then
		PLR:IncreaseStat(Stat, 1)
		PLR.Data.FreePoints -= 1
	end
end)
