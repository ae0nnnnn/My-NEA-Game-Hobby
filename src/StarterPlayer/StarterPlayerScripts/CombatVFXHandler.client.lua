print([[


▀███▄   ▀███▀████▀████▀  ▀████▀▀████▀████▀     ▄▄█▀▀██▄ ▀████▄     ▄███▀███▄   ▀███▀████▀     ██      
  ███▄    █   ██   ██      ██    ██   ██     ▄██▀    ▀██▄ ████    ████   ███▄    █   ██      ▄██▄     
  █ ███   █   ██   ██      ██    ██   ██     ██▀      ▀██ █ ██   ▄█ ██   █ ███   █   ██     ▄█▀██▄    
  █  ▀██▄ █   ██   ██████████    ██   ██     ██        ██ █  ██  █▀ ██   █  ▀██▄ █   ██    ▄█  ▀██    
  █   ▀██▄█   ██   ██      ██    ██   ██     ▄█▄      ▄██ █  ██▄█▀  ██   █   ▀██▄█   ██    ████████   
  █     ███   ██   ██      ██    ██   ██    ▄███▄    ▄██▀ █  ▀██▀   ██   █     ███   ██   █▀      ██  
▄███▄    ██ ▄████▄████▄  ▄████▄▄████▄█████████ ▀▀████▀▀ ▄███▄ ▀▀  ▄████▄███▄    ██ ▄████▄███▄   ▄████▄
]])










local RS = game:GetService("ReplicatedStorage")

local Modules = RS.Modules

local Part_Icles = require(RS.Modules.Part_Icles)
local CombatEffectsModule = require(Modules.Combat.EffectsModule)

-- Stage 1 ByteNet migration: one listener per packet replaces the old
-- Events.VFX string-action if-chain. Named fields; Color3 passes through
-- natively (color3 dataType wired in Net/VFX).
local VFX = require(Modules.Net.VFX)
Part_Icles:Activate()


VFX.CombatEffects.listen(function(d)
	CombatEffectsModule.EmitEffect(d.effect, d.cframe, d.destroytime)
end)

VFX.AfterImage.listen(function(d)
	-- Neutral afterimages only (skill-event refactor step 6): the
	-- Astral dodge kind wire moved to Net/Combat.InformClientSkill ->
	-- Astral.Dodge;
	-- every remaining sender (HitService/BlockModule/PassiveManger
	-- generic ghosts) sends (char, anim). The legacy 3rd wire value
	-- (type) was always nil -> dropped at migration; overrideCF is not
	-- carried on the wire (nobody sends it) -> explicit nil.
	CombatEffectsModule.AfterImage(d.char, d.anim, nil, nil)
end)


VFX.Ex_Sprint.listen(function(d)
    local VFX = RS.Effects.Movement["EX-Sprint"]
    local HRP = d.char.HumanoidRootPart :: BasePart
    local location = HRP.CFrame * CFrame.Angles(math.rad(90), 0, 0)
    Part_Icles:AbsoluteEmitAt(VFX, location)
end)


VFX.SwingEffect.listen(function(d)
	CombatEffectsModule.triggerEffects(d.effect, d.char)
end)

VFX.DestroyVFX.listen(function(d)
	CombatEffectsModule.DestroyEffects(d.char, d.effect)
end)

VFX.Trail.listen(function(d)
	CombatEffectsModule.Trail(d.char, d.duration)
end)

VFX.TrailStop.listen(function(d)
	CombatEffectsModule.StopTrails(d.char)
end)

VFX.HyprParry.listen(function(d)
	-- char = attacker (got parried), echar = defender (parrier / revenge holder)
	-- defender gets full cam+bars (isMainSource=true), attacker gets highlight only so they can hypr-parry the revenge
	CombatEffectsModule.HyprVfx(d.echar, d.char, true)
	CombatEffectsModule.HyprVfx(d.char, d.echar, false)
end)

VFX.Highlight.listen(function(d)
	CombatEffectsModule.Highlight(d.char, d.duration, d.fill, d.outline)
end)

VFX.HighlightBlink.listen(function(d)
	CombatEffectsModule.HighlightBlink(d.target, d.fill, d.duration, d.blinkSpeed)
end)

VFX.HyprIndicator.listen(function(d)
	local effect = RS.Effects.Combat.HyprIndicator
	CombatEffectsModule.Highlight(d.char, 0.5, Color3.new(0.980392, 0.572549, 0.003922), Color3.new(0.980392, 0.572549, 0.003922), true)
	CombatEffectsModule.EmitEffect(effect, d.cframe)
end)

VFX.Windup.listen(function(d)
	CombatEffectsModule.WindupVFX(d.char, d.weaponTarget)
end)

VFX.Flicker.listen(function(d)
	CombatEffectsModule.Flicker(d.char)
end)

-- NOTE (skill-event refactor step 6): the Skill branch lives in
-- ClientSkillManager.client, now listening on Net/Combat.InformClientSkill
-- (Net/VFX.Skill's phase listener is still pending there).