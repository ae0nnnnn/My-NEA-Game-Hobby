-- Template for per-skill client VFX modules (client skill master, plan A0).
-- Copy to Skills/Stats/<STAT>/<Skill>Client.lua and delete the unused phases.
-- This file lives at the Skills root, OUTSIDE Stats/ and Movesets/ on
-- purpose: the dispatcher only scans those two trees, so the template is
-- never dispatched.
--
-- Server wire format (SkillMasterController.FireSkillPhase):
--   Net/VFX.Skill.sendToAll { skillName, phase, char, part }
-- phase = "Windup" | "Fire" | "End"  (multi-part: part = index)
--
-- Rule: NO raw TweenService / Debris here -- compose shared primitives
-- from EffectsModule (EmitEffect, GlassPulse, Flicker, Highlight, ...).

local TemplateClient = {}

-- Windup marker reached: telegraph / indicator / swell.
function TemplateClient.Windup(char: Model, part: number?)
end

-- HitStart marker reached (multi-part: per part): the hit moment VFX.
function TemplateClient.Fire(char: Model, part: number?, hitInfo: any?)
end

-- HitEnd marker reached: cleanup / release.
function TemplateClient.End(char: Model, part: number?)
end

return TemplateClient
