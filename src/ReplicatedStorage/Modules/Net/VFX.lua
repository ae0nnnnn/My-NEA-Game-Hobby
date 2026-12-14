local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Packages = RS.Modules.Packages
local ByteNet = require(Packages.ByteNet)

if RunService:IsClient() then
	RS:WaitForChild("BytenetStorage"):WaitForChild("VFX")
end



local color3 = require(Packages._Index["ffrostflame_bytenet@0.4.6"].bytenet.dataTypes.color3)() -- //color3 ships in the package (dataTypes/color3.luau) but init.luau does

return ByteNet.defineNamespace("VFX", function()
	return {

		CombatEffects = ByteNet.definePacket({
			value = ByteNet.struct({
				effect = ByteNet.inst,
				cframe = ByteNet.cframe,
				destroytime = ByteNet.float32,
			}),
		}),

		Ex_Sprint = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
			}),
		}),


		-- Legacy 3rd wire arg (type) dropped: every sender passes nil.
		AfterImage = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				anim = ByteNet.optional(ByteNet.inst),
			}),
		}),

		SwingEffect = ByteNet.definePacket({
			value = ByteNet.struct({
				effect = ByteNet.inst,
				char = ByteNet.inst,
			}),
		}),

		-- Field order reversed vs SwingEffect on the old wire (char first
		-- here) — named fields make the swap impossible to get wrong.
		DestroyVFX = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				effect = ByteNet.inst,
			}),
		}),

		-- duration omitted by 2 of 5 MovementServer sites.
		Trail = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				duration = ByteNet.optional(ByteNet.float32),
			}),
		}),

		TrailStop = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
			}),
		}),

		HyprParry = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				echar = ByteNet.inst,
			}),
		}),

		Highlight = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				duration = ByteNet.float32,
				fill = color3,
				outline = color3,
			}),
		}),

		-- The motivating-bug action (extra positional arg silently dropped
		-- by the old listener destructure) — named fields end that class.
		HighlightBlink = ByteNet.definePacket({
			value = ByteNet.struct({
				target = ByteNet.inst,
				fill = color3,
				duration = ByteNet.float32,
				blinkSpeed = ByteNet.float32,
			}),
		}),

		HyprIndicator = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				cframe = ByteNet.cframe,
			}),
		}),

		-- weaponTarget is a STRING (animation-marker value, falls back to
		-- currentWeapon) — not an Instance.
		Windup = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
				weaponTarget = ByteNet.string,
			}),
		}),

		Flicker = ByteNet.definePacket({
			value = ByteNet.struct({
				char = ByteNet.inst,
			}),
		}),

		-- FireClient-only action (BlockModule/CombatHelper shakes) → sendTo.
		CustomShake = ByteNet.definePacket({
			value = ByteNet.struct({
				magnitude = ByteNet.float32,
				roughness = ByteNet.float32,
				fadeIn = ByteNet.float32,
				fadeOut = ByteNet.float32,
			}),
		}),

		-- FireSkillPhase's trailing vararg dropped: zero callers today, so
		-- nothing loses data; future extras become typed fields here.
		-- part = multi-part index (number? in FireSkillPhase's signature).
		Skill = ByteNet.definePacket({
			value = ByteNet.struct({
				skillName = ByteNet.string,
				phase = ByteNet.string,
				char = ByteNet.inst,
				part = ByteNet.optional(ByteNet.uint32),
			}),
		}),
	}
end)
