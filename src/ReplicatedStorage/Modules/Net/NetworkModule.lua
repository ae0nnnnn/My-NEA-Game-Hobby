local Net = {}
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local Combat = require(RSModules.Net.Combat)
local VFX = require(RSModules.Net.VFX)

local DEFAULT_RANGE = 25

-- Packet types (mirror ByteNet struct definitions in Combat.lua / VFX.lua)
export type CombatEffectsPacket = { effect: BasePart, cframe: CFrame, destroytime: number }
export type AfterImagePacket = { char: Model, anim: Animation? }
export type SwingEffectPacket = { effect: BasePart, char: Model }
export type DestroyVFXPacket = { char: Model, effect: BasePart }
export type TrailPacket = { char: Model, duration: number? }
export type TrailStopPacket = { char: Model }
export type HyprParryPacket = { char: Model, echar: Model }
export type HighlightPacket = { char: Model, duration: number, fill: Color3, outline: Color3 }
export type HighlightBlinkPacket = { target: Model, fill: Color3, duration: number, blinkSpeed: number }
export type HyprIndicatorPacket = { char: Model, cframe: CFrame }
export type WindupPacket = { char: Model, weaponTarget: string }
export type FlickerPacket = { char: Model }
export type CustomShakePacket = { magnitude: number, roughness: number, fadeIn: number, fadeOut: number }
export type SkillPacket = { skillName: string, phase: string, char: Model, part: number? }
export type ExSprintPacket = { char: Model }
export type InformClientSkillPacket = {
	Caster: Model,
	MovesetName: string?,
	SkillName: string,
	Info: { Phase: string?, EnemyChar: Model?, Kind: string?, Extras: { [string]: any }? },
}
export type RequestSkillPacket = { Name: string }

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
-- ============================================================

function Net.CombatEffects(packet: CombatEffectsPacket, origin: CFrame, range: number?)
	VFX.CombatEffects.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.AfterImage(packet: AfterImagePacket, origin: CFrame, range: number?)
	VFX.AfterImage.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.SwingEffect(packet: SwingEffectPacket, origin: CFrame, range: number?)
	VFX.SwingEffect.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.DestroyVFX(packet: DestroyVFXPacket, origin: CFrame, range: number?)
	VFX.DestroyVFX.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.Trail(packet: TrailPacket, origin: CFrame, range: number?)
	VFX.Trail.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.TrailStop(packet: TrailStopPacket, origin: CFrame, range: number?)
	VFX.TrailStop.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.HyprParry(packet: HyprParryPacket, origin: CFrame, range: number?)
	VFX.HyprParry.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.Highlight(packet: HighlightPacket, origin: CFrame, range: number?)
	VFX.Highlight.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.HighlightBlink(packet: HighlightBlinkPacket, origin: CFrame, range: number?)
	VFX.HighlightBlink.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.HyprIndicator(packet: HyprIndicatorPacket, origin: CFrame, range: number?)
	VFX.HyprIndicator.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.Windup(packet: WindupPacket, origin: CFrame, range: number?)
	VFX.Windup.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.Flicker(packet: FlickerPacket, origin: CFrame, range: number?)
	VFX.Flicker.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.Skill(packet: SkillPacket, origin: CFrame, range: number?)
	VFX.Skill.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.ExSprint(packet: ExSprintPacket, origin: CFrame, range: number?)
	VFX.Ex_Sprint.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.RequestClientSkill(packet: InformClientSkillPacket, origin: CFrame, range: number?)
	Combat.InformClientSkill.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

function Net.RequestSkill(packet: RequestSkillPacket, origin: CFrame, range: number?)
	Combat.RequestSkill.sendToList(packet, filterReceivers(range or DEFAULT_RANGE, origin))
end

-- ============================================================
-- CustomShake — single-target, no range filter.
-- ============================================================

function Net.CustomShake(packet: CustomShakePacket, plr: Player)
	VFX.CustomShake.sendTo(packet, plr)
end

return Net
