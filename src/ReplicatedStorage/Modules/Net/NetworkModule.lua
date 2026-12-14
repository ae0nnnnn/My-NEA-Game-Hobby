local Net = {}
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local Combat = require(RSModules.Net.Combat)
local VFX = require(RSModules.Net.VFX)
local Movement = require(RSModules.Net.Movement)

-- Packet types (mirror ByteNet struct definitions in Combat.lua / VFX.lua)
export type SwingPacket = { char: Model, weaponTarget: string? }
export type AttackIndicatorPacket = { char: Model, cframe: CFrame, weaponTarget: string?, type: string }
export type InformClientSkillPacket = {
	Caster: Model,
	MovesetName: string?,
	SkillName: string,
	Info: {
		Phase: string?,
		EnemyChar: Model?,
		Kind: string?,
		Extras: { [string]: any }?,
	},
}
export type RequestSkillPacket = { Name: string }
export type HyprParryPacket = { char: Model, echar: Model }
export type CombatEffectsPacket = { effect: BasePart, cframe: CFrame, destroytime: number }
export type AfterImagePacket = { char: Model, anim: Animation? }
export type DestroyVFXPacket = { char: Model, effect: BasePart }
export type TrailPacket = { char: Model, duration: number? }
export type TrailStopPacket = { char: Model }
export type HighlightPacket = { char: Model, duration: number, fill: Color3, outline: Color3 }
export type HighlightBlinkPacket = { target: Model, fill: Color3, duration: number, blinkSpeed: number }
export type FlickerPacket = { char: Model }
export type CustomShakePacket = { magnitude: number, roughness: number, fadeIn: number, fadeOut: number }
export type SkillPacket = { skillName: string, phase: string, char: Model, part: number? }
export type ExSprintPacket = { char: Model }

-- Internal routing: action name -> ByteNet packet object.
local ActionTable: { [string]: any } = {
	-- Combat
	["RequestClientSkill"] = Combat.InformClientSkill,
	["RequestSkill"] = Combat.RequestSkill,
	["Swing"] = Combat.Swing,
	["AttackIndicator"] = Combat.AttackIndicator,

	-- VFX
	["HyprParry"] = VFX.HyprParry,
	["CombatEffects"] = VFX.CombatEffects,
	["AfterImage"] = VFX.AfterImage,
	["DestroyVFX"] = VFX.DestroyVFX,
	["Trail"] = VFX.Trail,
	["TrailEnd"] = VFX.TrailStop,
	["Highlight"] = VFX.Highlight,
	["HighlightBlink"] = VFX.HighlightBlink,
	["Flicker"] = VFX.Flicker,
	["CustomShake"] = VFX.CustomShake,
	["Skill"] = VFX.Skill,
	["Ex_Sprint"] = VFX.Ex_Sprint,
}

local function filterReceivers(range: number, origin: CFrame): { Player }
	local receivers: { Player } = {}

	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if not char then
			continue
		end

		local HRP = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not HRP then
			continue
		end

		if (origin.Position - HRP.CFrame.Position).Magnitude <= range then
			table.insert(receivers, plr)
		end
	end

	return receivers
end

-- ============================================================
-- Typed wrappers — one per action, full compile-time checking.
-- Each takes the packet shape directly, no Action/Packet table.
-- ============================================================

function Net.Swing(packet: SwingPacket, range: number, origin: CFrame)
	ActionTable["Swing"].sendToList(packet, filterReceivers(range, origin))
end

function Net.AttackIndicator(packet: AttackIndicatorPacket, range: number, origin: CFrame)
	ActionTable["AttackIndicator"].sendToList(packet, filterReceivers(range, origin))
end

function Net.RequestClientSkill(packet: InformClientSkillPacket, range: number, origin: CFrame)
	ActionTable["RequestClientSkill"].sendToList(packet, filterReceivers(range, origin))
end

function Net.RequestSkill(packet: RequestSkillPacket, range: number, origin: CFrame)
	ActionTable["RequestSkill"].sendToList(packet, filterReceivers(range, origin))
end

function Net.HyprParry(packet: HyprParryPacket, range: number, origin: CFrame)
	ActionTable["HyprParry"].sendToList(packet, filterReceivers(range, origin))
end

function Net.CombatEffects(packet: CombatEffectsPacket, range: number, origin: CFrame)
	ActionTable["CombatEffects"].sendToList(packet, filterReceivers(range, origin))
end

function Net.AfterImage(packet: AfterImagePacket, range: number, origin: CFrame)
	ActionTable["AfterImage"].sendToList(packet, filterReceivers(range, origin))
end

function Net.DestroyVFX(packet: DestroyVFXPacket, range: number, origin: CFrame)
	ActionTable["DestroyVFX"].sendToList(packet, filterReceivers(range, origin))
end

function Net.Trail(packet: TrailPacket, range: number, origin: CFrame)
	ActionTable["Trail"].sendToList(packet, filterReceivers(range, origin))
end

function Net.TrailEnd(packet: TrailStopPacket, range: number, origin: CFrame)
	ActionTable["TrailEnd"].sendToList(packet, filterReceivers(range, origin))
end

function Net.Highlight(packet: HighlightPacket, range: number, origin: CFrame)
	ActionTable["Highlight"].sendToList(packet, filterReceivers(range, origin))
end

function Net.HighlightBlink(packet: HighlightBlinkPacket, range: number, origin: CFrame)
	ActionTable["HighlightBlink"].sendToList(packet, filterReceivers(range, origin))
end

function Net.Flicker(packet: FlickerPacket, range: number, origin: CFrame)
	ActionTable["Flicker"].sendToList(packet, filterReceivers(range, origin))
end

function Net.CustomShake(packet: CustomShakePacket, range: number, origin: CFrame)
	ActionTable["CustomShake"].sendToList(packet, filterReceivers(range, origin))
end

function Net.Skill(packet: SkillPacket, range: number, origin: CFrame)
	ActionTable["Skill"].sendToList(packet, filterReceivers(range, origin))
end

function Net.ExSprint(packet: ExSprintPacket, range: number, origin: CFrame)
	ActionTable["Ex_Sprint"].sendToList(packet, filterReceivers(range, origin))
end

-- ============================================================
-- Generic escape hatches — single target or broadcast to all,
-- for callers that don't need range filtering.
-- ============================================================

function Net.SendTo(plr: Player, action: string, packet: { [string]: any })
	local p = ActionTable[action]
	if not p then
		warn(`[Net] Unknown action: {action}`)
		return
	end
	p.sendTo(packet, plr)
end

function Net.SendToAll(action: string, packet: { [string]: any })
	local p = ActionTable[action]
	if not p then
		warn(`[Net] Unknown action: {action}`)
		return
	end
	p.sendToAll(packet)
end

return Net
