-- PartyService.lua
-- Session-only parties (never persisted to DataManager profiles).
--
-- Storage is Teams-backed: one Team instance per party ("Party_<shortid>"),
-- membership = Player.Team. Clients read party membership for free
-- (replicates automatically) -- the future party UI needs no remotes for it.
-- Invites, ownership, and transfer stay in a small meta table: the engine
-- has no concept of pending invites or owners.
--
-- Cross-player state lives here, not on PLR: PLR.Party is a data-only
-- mirror ({ ID, IsOwner }) for cheap if-statement reads. Party members
-- never combat-tag each other (see CombatTagService) but damage flows
-- untouched.

local PartyService = {}

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local HttpService = game:GetService("HttpService")
local SS = game:GetService("ServerStorage")

local ServerTypes = require(SS.Modules.ServerTypes)

export type PartyInfo = ServerTypes.PartyInfo
export type Party = {
	Team: Team,
	OwnerUserId: number,
	JoinOrder: { number }, -- userIds, oldest first (owner inheritance)
	Invites: { [number]: { FromUserId: number, Expire: number } },
}

PartyService.Config = {
	InviteTTL = 60, -- seconds before a pending invite lapses
}

local PARTY_PREFIX = "Party_"

-- teamName -> meta. The Team instance itself is the membership store.
local PartyMeta: { [string]: Party } = {}

-- Lazy plr lookup (top-level would risk cycles through plr's deps).
local function GetPLR(userId: number): any
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return nil
	end
	local ok, plrModule = pcall(require, SS.Modules.Objects.plr)
	if not ok or not plrModule or not plrModule.GetPLRFromPlayer then
		return nil
	end
	local ok2, plrObj = pcall(plrModule.GetPLRFromPlayer, player)
	if not ok2 then
		return nil
	end
	return plrObj
end

-- A Team only counts as a party if we track it (never ally players over
-- some unrelated future team that happens to match).
local function GetPartyTeam(player: Player): Team?
	if not player then
		return nil
	end
	local team = player.Team
	if team and typeof(team) == "Instance" and team:IsA("Team") and PartyMeta[team.Name] then
		return team
	end
	return nil
end

-- Fallback for PlayerRemoving (Player.Team may already be cleared there).
local function FindPartyNameOf(userId: number): string?
	for name, meta in pairs(PartyMeta) do
		for _, memberId in ipairs(meta.JoinOrder) do
			if memberId == userId then
				return name
			end
		end
	end
	return nil
end

local function RefreshMirrors(party: Party)
	for _, player in ipairs(party.Team:GetPlayers()) do
		local plrObj = GetPLR(player.UserId)
		if plrObj then
			plrObj.Party = {
				ID = party.Team.Name,
				IsOwner = player.UserId == party.OwnerUserId,
			}
		end
	end
end

local function ClearMirror(userId: number)
	local plrObj = GetPLR(userId)
	if plrObj then
		plrObj.Party = nil
	end
end

local function PruneInvites(party: Party)
	local now = os.clock()
	for targetId, invite in pairs(party.Invites) do
		if now >= invite.Expire then
			party.Invites[targetId] = nil
		end
	end
end

local function RemoveFromJoinOrder(party: Party, userId: number)
	for i, memberId in ipairs(party.JoinOrder) do
		if memberId == userId then
			table.remove(party.JoinOrder, i)
			return
		end
	end
end

function PartyService.GetPartyId(player: Player): string?
	local team = GetPartyTeam(player)
	return team and team.Name or nil
end

function PartyService.GetParty(player: Player): Party?
	local id = PartyService.GetPartyId(player)
	if not id then
		return nil
	end
	return PartyMeta[id]
end

function PartyService.IsOwner(player: Player): boolean
	local party = PartyService.GetParty(player)
	return party ~= nil and party.OwnerUserId == player.UserId
end

function PartyService.GetMembers(player: Player): { Player }
	local team = GetPartyTeam(player)
	if not team then
		return {}
	end
	return team:GetPlayers()
end

function PartyService.AreAllied(charA: Model, charB: Model): boolean
	if not charA or not charB then
		return false
	end
	local playerA = Players:GetPlayerFromCharacter(charA)
	local playerB = Players:GetPlayerFromCharacter(charB)
	if not playerA or not playerB then
		return false
	end
	if playerA == playerB then
		return true
	end
	local teamA = GetPartyTeam(playerA)
	if not teamA then
		return false
	end
	return teamA == GetPartyTeam(playerB)
end

function PartyService.CreateParty(player: Player): string?
	if not player or GetPartyTeam(player) then
		return nil
	end
	local name = nil
	for _ = 1, 8 do
		local candidate = PARTY_PREFIX .. string.gsub(HttpService:GenerateGUID(false), "-", ""):sub(1, 8)
		if not Teams:FindFirstChild(candidate) and not PartyMeta[candidate] then
			name = candidate
			break
		end
	end
	if not name then
		return nil
	end
	local team = Instance.new("Team")
	team.Name = name
	team.AutoAssignable = false -- nobody self-joins through spawn UI
	team.Parent = Teams
	local party: Party = {
		Team = team,
		OwnerUserId = player.UserId,
		JoinOrder = { player.UserId },
		Invites = {},
	}
	PartyMeta[name] = party
	player.Team = team
	RefreshMirrors(party)
	return name
end

function PartyService.SendRequest(fromPlayer: Player, toPlayer: Player): boolean
	if not fromPlayer or not toPlayer or fromPlayer == toPlayer then
		return false
	end
	-- Target must be partyless; invites never poach.
	if GetPartyTeam(toPlayer) then
		return false
	end
	-- Sender partyless: inviting auto-creates their party.
	if not GetPartyTeam(fromPlayer) then
		if not PartyService.CreateParty(fromPlayer) then
			return false
		end
	end
	local party = PartyService.GetParty(fromPlayer)
	if not party then
		return false
	end
	PruneInvites(party)
	if party.Invites[toPlayer.UserId] then
		return false
	end
	party.Invites[toPlayer.UserId] = {
		FromUserId = fromPlayer.UserId,
		Expire = os.clock() + PartyService.Config.InviteTTL,
	}
	return true
end

function PartyService.AcceptRequest(player: Player, partyId: string): boolean
	if not player or not partyId or GetPartyTeam(player) then
		return false
	end
	local party = PartyMeta[partyId]
	if not party or not party.Team.Parent then
		return false
	end
	PruneInvites(party)
	local invite = party.Invites[player.UserId]
	if not invite then
		return false
	end
	party.Invites[player.UserId] = nil
	table.insert(party.JoinOrder, player.UserId)
	player.Team = party.Team
	RefreshMirrors(party)
	return true
end

function PartyService.DeclineRequest(player: Player, partyId: string): boolean
	if not player or not partyId then
		return false
	end
	local party = PartyMeta[partyId]
	if not party then
		return false
	end
	if not party.Invites[player.UserId] then
		return false
	end
	party.Invites[player.UserId] = nil
	return true
end

function PartyService.Kick(ownerPlayer: Player, targetPlayer: Player): boolean
	if not ownerPlayer or not targetPlayer or ownerPlayer == targetPlayer then
		return false
	end
	local party = PartyService.GetParty(ownerPlayer)
	if not party or party.OwnerUserId ~= ownerPlayer.UserId then
		return false
	end
	if GetPartyTeam(targetPlayer) ~= party.Team then
		return false
	end
	RemoveFromJoinOrder(party, targetPlayer.UserId)
	targetPlayer.Team = nil
	ClearMirror(targetPlayer.UserId)
	return true
end

function PartyService.Leave(player: Player): boolean
	if not player then
		return false
	end
	local party = PartyService.GetParty(player)
	if not party then
		return false
	end
	RemoveFromJoinOrder(party, player.UserId)
	if player.Team == party.Team then
		player.Team = nil
	end
	ClearMirror(player.UserId)
	if #party.JoinOrder == 0 then
		PartyMeta[party.Team.Name] = nil
		party.Team:Destroy()
		return true
	end
	-- Owner left: longest-standing member inherits (JoinOrder[1] = oldest).
	if party.OwnerUserId == player.UserId then
		party.OwnerUserId = party.JoinOrder[1]
	end
	RefreshMirrors(party)
	return true
end

function PartyService.Disband(ownerPlayer: Player): boolean
	if not ownerPlayer then
		return false
	end
	local party = PartyService.GetParty(ownerPlayer)
	if not party or party.OwnerUserId ~= ownerPlayer.UserId then
		return false
	end
	for _, member in ipairs(party.Team:GetPlayers()) do
		if member.Team == party.Team then
			member.Team = nil
		end
		ClearMirror(member.UserId)
	end
	PartyMeta[party.Team.Name] = nil
	party.Team:Destroy()
	return true
end

Players.PlayerRemoving:Connect(function(player: Player)
	pcall(function()
		if PartyService.GetParty(player) then
			PartyService.Leave(player)
			return
		end
		-- Team already cleared: fall back to meta search.
		local name = FindPartyNameOf(player.UserId)
		if name then
			local party = PartyMeta[name]
			if party then
				RemoveFromJoinOrder(party, player.UserId)
				ClearMirror(player.UserId)
				if #party.JoinOrder == 0 then
					PartyMeta[name] = nil
					party.Team:Destroy()
				elseif party.OwnerUserId == player.UserId then
					party.OwnerUserId = party.JoinOrder[1]
					RefreshMirrors(party)
				end
			end
		end
	end)
end)

return PartyService
